--[[
    Xius Instances — MapUI
    Dungeon Guide drawer (Bosses / Route tabs), boss mechanics panel,
    the in-game Custom Route Builder, and /xinst pin calibration mode.
]]

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local string_format = string.format
local string_lower = string.lower
local math_max = math.max
local math_min = math.min
local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local GameTooltip_Hide = GameTooltip_Hide
local GetCursorPosition = GetCursorPosition
local StaticPopup_Show = StaticPopup_Show
local StaticPopupDialogs = StaticPopupDialogs
local UISpecialFrames = UISpecialFrames

local Fn = ns.Fn
local UI = ns.UI
local MD = ns.MapData
local Schema = ns.DungeonSchema
local MEDIA = ns.MEDIA_PATH

ns.MapUIState = ns.MapUIState or {}
local S = ns.MapUIState

S.TAB_BOSSES = "bosses"
S.TAB_ROUTE = "route"
S.EMPTY_BOSSES = "No encounter notes available for this instance yet."
S.tab = (S.tab == "route") and "route" or "bosses"
S.pinMode = S.pinMode or false
S.editing = false
S.selectedBoss = nil
S.rows = S.rows or {}
S.stepRows = S.stepRows or {}
S.notes = S.notes or {}
S.detailLines = S.detailLines or {}
S.rowCount, S.stepCount, S.noteCount, S.y = 0, 0, 0, 0

local MapUI = {}
UI.MapUI = MapUI

local TAG_COLOR = {
    Secret = { 0.72, 0.45, 1.00 },
    Patrol = { 0.45, 0.78, 1.00 },
    Final = { 1.00, 0.55, 0.25 },
    Boss = { 1.00, 0.82, 0.20 },
}

local KIND_COLOR = {
    boss = { 1.00, 0.82, 0.20 },
    optional = { 0.62, 0.78, 0.95 },
    rare = { 0.89, 0.87, 0.82 },
    waypoint = { 0.45, 0.95, 0.78 },
}

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

local function GuideFor(key)
    if Schema and Schema.GetGuide then
        return Schema.GetGuide(key)
    end
    return ns.GetDungeonGuide and ns.GetDungeonGuide(key)
end

local function DungeonView()
    return UI.DungeonMap
end

local function DungeonName(key)
    local dungeon = key and MD.GetDungeon(key)
    return (dungeon and (MD.LocText(dungeon, "name") or dungeon.name)) or key or "this instance"
end

local function Plural(n, word)
    return string_format("%d %s%s", n, word, n == 1 and "" or "s")
end

local function Skin(f, br, bg, bb, ba)
    local back = f:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(br or 0.08, bg or 0.08, bb or 0.10, ba or 0.96)
    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0.85, 0.65, 0.15, 0.7)
end

----------------------------------------------------------------------
-- Flat buttons (used for tabs and the route toolbar)
----------------------------------------------------------------------

local function PaintButton(b)
    local bg, fg
    if not b.usable then
        bg = { 0.10, 0.10, 0.12, 0.60 }
        fg = { 0.45, 0.45, 0.48 }
    elseif b.on then
        bg = { 0.85, 0.65, 0.15, 0.55 }
        fg = { 1.00, 0.92, 0.55 }
    elseif b.hover then
        bg = { 0.22, 0.22, 0.26, 0.95 }
        fg = { 1.00, 1.00, 1.00 }
    else
        bg = { 0.12, 0.12, 0.14, 0.85 }
        fg = { 0.82, 0.82, 0.85 }
    end
    b.Bg:SetColorTexture(bg[1], bg[2], bg[3], bg[4])
    b.Label:SetTextColor(fg[1], fg[2], fg[3])
end

local function MakeFlatButton(parent, text, width, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    if width then
        b:SetWidth(width)
    end
    b:SetHeight(20)
    b.Bg = b:CreateTexture(nil, "BACKGROUND")
    b.Bg:SetAllPoints()
    b.Label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.Label:SetPoint("CENTER", 0, 0)
    b.Label:SetText(text or "")
    b.usable = true
    b.on = false
    b.tip = tip
    b.onClick = onClick
    b.SetOn = function(self, value)
        self.on = value and true or false
        PaintButton(self)
    end
    b.SetUsable = function(self, value)
        self.usable = value and true or false
        PaintButton(self)
    end
    b.SetCaption = function(self, value)
        self.Label:SetText(value or "")
    end
    b:SetScript("OnEnter", function(self)
        self.hover = true
        PaintButton(self)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tip, 1, 0.82, 0)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        PaintButton(self)
        GameTooltip_Hide()
    end)
    b:SetScript("OnClick", function(self)
        if self.usable and self.onClick then
            self.onClick(self)
        end
    end)
    PaintButton(b)
    return b
end

local function SetTabVisual(tabKey)
    if not S.tabButtons then
        return
    end
    for key, btn in pairs(S.tabButtons) do
        btn:SetOn(key == tabKey)
    end
end

----------------------------------------------------------------------
-- Pin calibration popup
----------------------------------------------------------------------

local function ShowCopyPopup(snippet)
    if not S.copyFrame then
        local f = CreateFrame("Frame", "XiusInstancesPinCopy", UIParent)
        f:SetSize(420, 110)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        Skin(f)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -14)
        title:SetText("Pin Calibration — copy into Data/Dungeons/*.lua")
        local edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        edit:SetPoint("TOPLEFT", 20, -40)
        edit:SetPoint("TOPRIGHT", -20, -40)
        edit:SetHeight(24)
        edit:SetAutoFocus(true)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        edit:SetScript("OnEnterPressed", function() f:Hide() end)
        local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        close:SetSize(80, 22)
        close:SetPoint("BOTTOM", 0, 14)
        close:SetText("Close")
        close:SetScript("OnClick", function() f:Hide() end)
        S.copyFrame = f
        S.copyEdit = edit
    end
    S.copyEdit:SetText(snippet or "")
    S.copyEdit:HighlightText()
    S.copyFrame:Show()
    S.copyFrame:Raise()
end

function MapUI.TogglePinMode(force)
    if force == true or force == false then
        S.pinMode = force
    else
        S.pinMode = not S.pinMode
    end
    if S.pinMode and S.editing then
        MapUI.SetEditing(false)
    end
    if S.pinBanner then
        S.pinBanner:SetShown(S.pinMode)
    end
    if S.pinMode then
        Fn.Print("Pin Calibration Mode ON — click the instance map to print { x, y } and floor.")
    else
        Fn.Print("Pin Calibration Mode OFF.")
    end
    return S.pinMode
end

function MapUI.IsPinMode()
    return S.pinMode and true or false
end

function MapUI.IsEditing()
    return S.editing and true or false
end

----------------------------------------------------------------------
-- List rows (generic rows, route step rows, and wrapped note text)
----------------------------------------------------------------------

local function HookRow(row)
    row:SetScript("OnEnter", function(self)
        self.Bg:SetColorTexture(1, 0.82, 0.2, 0.16)
        if self.tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
            if self.tipBody and self.tipBody ~= "" then
                GameTooltip:AddLine(self.tipBody, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.Bg:SetColorTexture(1, 0.82, 0.2, self.baseAlpha or 0)
        GameTooltip_Hide()
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if self.onRightClick then
                self.onRightClick(self)
            end
            return
        end
        if self.onClick then
            self.onClick(self)
        end
    end)
end

-- Slides a list row's name over to make room for the boss portrait (or back when there is none).
function MapUI.PlaceRowIcon(row, hasIcon)
    if not hasIcon then
        row.Icon:Hide()
    end
    row.Label:ClearAllPoints()
    row.Label:SetPoint("LEFT", hasIcon and row.Icon or row.Badge, "RIGHT", hasIcon and 4 or 2, 0)
    row.Label:SetPoint("RIGHT", -4, 0)
end

local function EnsureRow(index)
    local row = S.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, S.list)
    row.Bg = row:CreateTexture(nil, "BACKGROUND")
    row.Bg:SetAllPoints()
    row.Bg:SetColorTexture(1, 0.82, 0.2, 0)
    row.Badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.Badge:SetPoint("LEFT", 4, 0)
    row.Badge:SetWidth(44)
    row.Badge:SetJustifyH("LEFT")
    -- Boss portrait (client art) between the tag / number and the name; hidden when none is known.
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(18, 18)
    row.Icon:SetPoint("LEFT", row.Badge, "RIGHT", 2, 0)
    row.IconMask = row:CreateMaskTexture()
    row.IconMask:SetTexture(MD.Portrait and MD.Portrait.MASK or (MEDIA .. "circle"),
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    row.IconMask:SetAllPoints(row.Icon)
    row.Icon:AddMaskTexture(row.IconMask)
    row.Icon:Hide()
    row.Label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Label:SetJustifyH("LEFT")
    row.Label:SetWordWrap(false)
    MapUI.PlaceRowIcon(row, false)
    HookRow(row)
    S.rows[index] = row
    return row
end

local function EnsureStepRow(index)
    local row = S.stepRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, S.list)
    row.Bg = row:CreateTexture(nil, "BACKGROUND")
    row.Bg:SetAllPoints()
    row.Bg:SetColorTexture(1, 0.82, 0.2, 0)
    row.Badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.Badge:SetPoint("LEFT", 2, 0)
    row.Badge:SetWidth(24)
    row.Badge:SetJustifyH("CENTER")
    -- Boss portrait (client art) between the step number and the name; hidden when none is known.
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(22, 22)
    row.Icon:SetPoint("LEFT", row, "LEFT", 28, 0)
    row.IconMask = row:CreateMaskTexture()
    row.IconMask:SetTexture(MD.Portrait and MD.Portrait.MASK or (MEDIA .. "circle"),
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    row.IconMask:SetAllPoints(row.Icon)
    row.Icon:AddMaskTexture(row.IconMask)
    row.Icon:Hide()
    row.Label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Label:SetJustifyH("LEFT")
    row.Label:SetWordWrap(false)
    row.Sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.Sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 28, 6)
    row.Sub:SetWidth(84)
    row.Sub:SetJustifyH("LEFT")
    row.Sub:SetWordWrap(false)

    row.BtnDel = MakeFlatButton(row, "X", 18, function(b)
        local r = b:GetParent()
        MD.RemoveCustomStop(r.key, r.entry)
    end, "Remove this stop")
    row.BtnDel:SetHeight(16)
    row.BtnDel:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, 3)
    row.BtnNote = MakeFlatButton(row, "Note", 34, function(b)
        local r = b:GetParent()
        MapUI.OpenStopEditor(r.key, r.entry, "note")
    end, "Edit label / note")
    row.BtnNote:SetHeight(16)
    row.BtnNote:SetPoint("RIGHT", row.BtnDel, "LEFT", -2, 0)
    row.BtnDown = MakeFlatButton(row, "v", 18, function(b)
        local r = b:GetParent()
        MD.MoveCustomStop(r.key, r.entry, 1)
    end, "Move down")
    row.BtnDown:SetHeight(16)
    row.BtnDown:SetPoint("RIGHT", row.BtnNote, "LEFT", -2, 0)
    row.BtnUp = MakeFlatButton(row, "^", 18, function(b)
        local r = b:GetParent()
        MD.MoveCustomStop(r.key, r.entry, -1)
    end, "Move up")
    row.BtnUp:SetHeight(16)
    row.BtnUp:SetPoint("RIGHT", row.BtnDown, "LEFT", -2, 0)

    HookRow(row)
    S.stepRows[index] = row
    return row
end

local function HideDetailLines()
    for i = 1, #S.detailLines do
        S.detailLines[i]:Hide()
        S.detailLines[i]:SetText("")
    end
end

local function NewPass()
    for i = 1, #S.rows do
        local r = S.rows[i]
        r:Hide()
        r.onClick, r.onRightClick, r.tipTitle, r.tipBody = nil, nil, nil, nil
    end
    for i = 1, #S.stepRows do
        local r = S.stepRows[i]
        r:Hide()
        r.onClick, r.onRightClick, r.tipTitle, r.tipBody = nil, nil, nil, nil
        r.key, r.entry = nil, nil
    end
    for i = 1, #S.notes do
        S.notes[i]:Hide()
    end
    HideDetailLines()
    S.rowCount, S.stepCount, S.noteCount, S.y = 0, 0, 0, 0
end

local function PlaceAtCursor(frame, height)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", S.list, "TOPLEFT", 0, -S.y)
    frame:SetPoint("TOPRIGHT", S.list, "TOPRIGHT", 0, -S.y)
    frame:SetHeight(height)
    S.y = S.y + height + 2
end

local function NextRow(height)
    S.rowCount = S.rowCount + 1
    local row = EnsureRow(S.rowCount)
    PlaceAtCursor(row, height or 22)
    row.onClick, row.onRightClick, row.tipTitle, row.tipBody = nil, nil, nil, nil
    row.baseAlpha = 0
    row.Bg:SetColorTexture(1, 0.82, 0.2, 0)
    row.Badge:SetText("")
    row.Badge:SetTextColor(1, 0.82, 0)
    row.Label:SetText("")
    row.Label:SetTextColor(0.92, 0.92, 0.92)
    row.Label:SetWordWrap(false)
    MapUI.PlaceRowIcon(row, false)
    row:Show()
    return row
end

local function AddNote(text, r, g, b)
    S.noteCount = S.noteCount + 1
    local fs = S.notes[S.noteCount]
    if not fs then
        fs = S.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(true)
        fs:SetNonSpaceWrap(true)
        S.notes[S.noteCount] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", S.list, "TOPLEFT", 4, -(S.y + 2))
    fs:SetWidth(202)
    fs:SetText(text or "")
    fs:SetTextColor(r or 0.7, g or 0.7, b or 0.74)
    fs:Show()
    S.y = S.y + (fs:GetStringHeight() or 14) + 8
end

local function AddHeader(text)
    local row = NextRow(20)
    row.Label:SetText(text)
    row.Label:SetTextColor(1, 0.82, 0.35)
end

local function FinishList()
    if S.list then
        S.list:SetHeight(math_max(40, S.y + 6))
    end
    if S.scroll and S.scroll.UpdateScrollChildRect then
        S.scroll:UpdateScrollChildRect()
    end
end

----------------------------------------------------------------------
-- Boss detail card
----------------------------------------------------------------------

local function EnsureDetailLine(parent, index)
    local line = S.detailLines[index]
    if line then
        return line
    end
    line = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line:SetJustifyH("LEFT")
    line:SetWordWrap(true)
    line:SetNonSpaceWrap(true)
    S.detailLines[index] = line
    return line
end

local function ShowBossDetail(boss)
    HideDetailLines()
    if not boss or not S.detail then
        if S.detail then
            S.detail:Hide()
        end
        return
    end
    S.detail:Show()
    S.selectedBoss = boss
    local y = -4
    local width = Fn.SafeNum(S.detail:GetWidth(), 200) - 8
    local line = 0

    -- h = minimum row height; pad = extra gap under wrapped text. The row is always at least as
    -- tall as the wrapped text really is (GetStringHeight after width + text are set), so a
    -- multi-line bullet can never run into the next one.
    local function Add(text, r, g, b, h, pad)
        line = line + 1
        local fs = EnsureDetailLine(S.detail, line)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", S.detail, "TOPLEFT", 4, y)
        fs:SetWidth(width)
        fs:SetText(text or "")
        fs:SetTextColor(r or 0.9, g or 0.9, b or 0.9)
        fs:Show()
        local measured = fs:GetStringHeight() or 12
        if measured < 10 then
            measured = 12
        end
        local used = measured + (pad or 2)
        if h and h > used then
            used = h
        end
        y = y - used
    end

    Add(boss.name or "Boss", 1, 0.82, 0, 16)
    if boss.tag then
        local c = TAG_COLOR[boss.tag] or TAG_COLOR.Boss
        Add(boss.tag, c[1], c[2], c[3], 14)
    end
    if boss.summonNote and boss.summonNote ~= "" then
        Add("Summon: " .. boss.summonNote, 0.85, 0.75, 1, 28, 6)
    end
    if type(boss.mechanics) == "table" and #boss.mechanics > 0 then
        Add("Mechanics", 1, 0.82, 0.35, 14)
        for _, m in ipairs(boss.mechanics) do
            Add("- " .. tostring(m), 0.9, 0.9, 0.92, 14, 6)
        end
    end
    if type(boss.loot) == "table" and #boss.loot > 0 then
        Add("Loot", 1, 0.82, 0.35, 14)
        for _, item in ipairs(boss.loot) do
            local name = type(item) == "table" and (item.name or "?") or tostring(item)
            local id = type(item) == "table" and item.id
            if id then
                Add("- " .. name .. " (" .. tostring(id) .. ")", 0.75, 0.9, 1, 16)
            else
                Add("- " .. name, 0.75, 0.9, 1, 16)
            end
        end
    end
    if boss.x and boss.y then
        Add(string_format("Pin  x=%.3f  y=%.3f  floor=%s", boss.x, boss.y, tostring(boss.floor or "?")), 0.55, 0.75, 1, 14)
    end
    S.detail:SetHeight(math_max(60, -y + 8))
end

local function FillBosses(guide, view)
    NewPass()
    local bosses = guide and guide.bosses
    if type(bosses) ~= "table" or #bosses == 0 then
        AddNote(S.EMPTY_BOSSES)
        FinishList()
        if S.selectedBoss then
            ShowBossDetail(S.selectedBoss)
        elseif S.detail then
            S.detail:Hide()
        end
        return
    end
    for i, boss in ipairs(bosses) do
        local btn = NextRow(22)
        local tag = boss.tag or ""
        btn.Badge:SetText(tag ~= "" and tag or tostring(i))
        local c = TAG_COLOR[tag] or TAG_COLOR.Boss
        btn.Badge:SetTextColor(c[1], c[2], c[3])
        btn.Label:SetText(boss.name or ("Boss " .. i))
        local dungeonKey = (view and view.key) or (guide and guide.key)
        local hasIcon = MD.Portrait and MD.Portrait.Apply(btn.Icon, boss, dungeonKey) or false
        MapUI.PlaceRowIcon(btn, hasIcon)
        btn.tipTitle = boss.name
        local tipLine = boss.summonNote or (boss.tag and ("Tag: " .. boss.tag) or nil)
        local hint = "Click: loot table\nRight-click: mechanics"
        btn.tipBody = tipLine and (tipLine .. "\n" .. hint) or hint
        btn.boss = boss
        -- Right-click keeps the old mechanics card; a normal click opens the loot sub-view.
        btn.onRightClick = function(self)
            ShowBossDetail(self.boss)
        end
        btn.onClick = function(self)
            MapUI.OpenLoot({ dungeonKey = dungeonKey, boss = self.boss })
            local v = view or DungeonView()
            if v and self.boss and self.boss.x and self.boss.y and self.boss.floor and v.RenderDungeonMap then
                local key = v.key
                if key then
                    v.RenderDungeonMap(key, self.boss.floor)
                end
            end
        end
    end
    FinishList()
    if S.selectedBoss then
        ShowBossDetail(S.selectedBoss)
    elseif bosses[1] then
        ShowBossDetail(bosses[1])
    end
end

----------------------------------------------------------------------
-- Boss Loot sub-view (live AtlasLoot table, see Loot.lua)
--   [< Back to Bosses] (o) Boss name
--   [icon] Item name            12%
--          Chest * Leather
----------------------------------------------------------------------

S.lootRows = S.lootRows or {}

function MapUI.LootActive()
    return S.lootBoss ~= nil and S.tab == S.TAB_BOSSES
end

function MapUI.SetLootVisible(show)
    show = show and true or false
    if S.lootBar then
        S.lootBar:SetShown(show)
    end
    if S.lootInfo then
        S.lootInfo:SetShown(show)
    end
    if S.lootScroll then
        S.lootScroll:SetShown(show)
    end
end

function MapUI.ShowLootTip(row)
    local it = row.item
    if not it then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    if it.itemID then
        local ok = pcall(function()
            GameTooltip:SetItemByID(it.itemID)
        end)
        if not ok then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. it.itemID)
        end
        -- Shift shows the equipped-item comparison (the client does it itself when it can).
        if IsShiftKeyDown and IsShiftKeyDown() and GameTooltip_ShowCompareItem and not _G.TooltipComparisonManager then
            pcall(GameTooltip_ShowCompareItem, GameTooltip)
        end
    else
        GameTooltip:SetText(it.name or "?", 1, 1, 1)
    end
    GameTooltip:AddLine("Shift-click: link in chat", 0.5, 0.5, 0.55)
    GameTooltip:Show()
end

function MapUI.OnLootRowClick(row, button)
    local it = row.item
    if button ~= "LeftButton" or not it or not it.itemID then
        return
    end
    local link = ns.Loot and ns.Loot.GetItemLink(it.itemID, it.name)
    if not link then
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        local insert = (_G.ChatFrameUtil and _G.ChatFrameUtil.InsertLink) or _G.ChatEdit_InsertLink
        if insert then
            insert(link)
        end
    elseif IsControlKeyDown and IsControlKeyDown() then
        local dress = _G.DressUpItemLink or _G.DressUpLink
        if dress then
            pcall(dress, link)
        end
    end
end

function MapUI.EnsureLootRow(index)
    local row = S.lootRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, S.lootList)
    row:RegisterForClicks("LeftButtonUp")
    row.Bg = row:CreateTexture(nil, "BACKGROUND")
    row.Bg:SetAllPoints()
    row.Bg:SetColorTexture(1, 0.82, 0.2, 0)
    row.Border = row:CreateTexture(nil, "BORDER")
    row.Border:SetSize(30, 30)
    row.Border:SetPoint("LEFT", row, "LEFT", 3, 0)
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(28, 28)
    row.Icon:SetPoint("CENTER", row.Border, "CENTER", 0, 0)
    row.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.Drop = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.Drop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -5)
    row.Drop:SetJustifyH("RIGHT")
    row.Drop:SetTextColor(0.45, 0.9, 0.55)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Name:SetPoint("TOPLEFT", row.Border, "TOPRIGHT", 6, -2)
    row.Name:SetPoint("RIGHT", row.Drop, "LEFT", -4, 0)
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)
    row.Sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.Sub:SetPoint("BOTTOMLEFT", row.Border, "BOTTOMRIGHT", 6, 2)
    row.Sub:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.Sub:SetJustifyH("LEFT")
    row.Sub:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        self.hover = true
        self.Bg:SetColorTexture(1, 0.82, 0.2, 0.16)
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
        MapUI.ShowLootTip(self)
    end)
    row:SetScript("OnLeave", function(self)
        self.hover = false
        self.Bg:SetColorTexture(1, 0.82, 0.2, 0)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        GameTooltip_Hide()
    end)
    row:SetScript("OnEvent", function(self)
        -- Shift went down / up while hovering: rebuild the tooltip so the comparison appears / goes.
        if self.hover then
            MapUI.ShowLootTip(self)
        end
    end)
    row:SetScript("OnClick", function(self, button)
        MapUI.OnLootRowClick(self, button)
    end)
    S.lootRows[index] = row
    return row
end

function MapUI.PaintLootRow(row)
    local it = row.item
    local Loot = ns.Loot
    local d = Loot and Loot.GetItemDisplay(it.itemID, it.name) or { name = it.name or "?", slotText = "" }
    local r, g, b = 0.62, 0.62, 0.62
    if Loot and d.loaded ~= false then
        r, g, b = Loot.QualityColor(d.quality or 1)
    end
    row.Icon:SetTexture(d.icon or 134400)
    row.Border:SetColorTexture(r, g, b, 0.95)
    row.Name:SetText(d.name or "?")
    row.Name:SetTextColor(r, g, b)
    local sub = d.slotText or ""
    if it.tag and it.tag ~= "" then
        sub = (sub ~= "" and (sub .. "  |cff8cb4ff" .. it.tag .. "|r")) or ("|cff8cb4ff" .. it.tag .. "|r")
    end
    row.Sub:SetText(sub)
    local drop = Loot and Loot.FormatDrop(it.dropRate)
    row.Drop:SetText(drop or "")
end

-- Builds / refreshes the loot list for S.lootBoss. keepScroll leaves the scroll position alone.
function MapUI.RenderLoot(keepScroll)
    local ctx = S.lootBoss
    if not ctx or not S.lootList then
        return
    end
    S.lootRendered = ctx
    local Loot = ns.Loot
    local boss = ctx.boss or ctx.stop or {}
    local name = MD.LocText(boss, "name") or boss.name or (ctx.stop and ctx.stop.name) or "Boss"
    S.lootName:SetText(name)

    local portrait = ctx.stop or ctx.boss
    local hasIcon = portrait and MD.Portrait and MD.Portrait.Apply(S.lootPortrait, portrait, ctx.dungeonKey) or false
    if not hasIcon then
        S.lootPortrait:SetTexture(134400)
        S.lootPortrait:Show()
    end

    local res = Loot and Loot.Resolve(ctx) or { source = "none", items = {} }
    S.lootResult = res

    for i = 1, #S.lootRows do
        S.lootRows[i]:Hide()
        S.lootRows[i].item = nil
    end
    local y = 0
    for i, it in ipairs(res.items) do
        local row = MapUI.EnsureLootRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", S.lootList, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", S.lootList, "TOPRIGHT", 0, -y)
        row:SetHeight(36)
        row.item = it
        MapUI.PaintLootRow(row)
        row:Show()
        y = y + 38
    end

    local count = #res.items
    if count == 0 then
        local text = Loot and Loot.EMPTY or "No AtlasLoot data found for this encounter."
        if Loot and not Loot.IsAvailable() then
            text = text .. "\n\n|cff808080" .. Loot.HELP .. "|r"
        end
        S.lootEmpty:SetText(text)
        S.lootEmpty:Show()
        S.lootInfo:SetText("")
        y = 80
    else
        S.lootEmpty:Hide()
        local label = (res.source == "atlasloot") and "AtlasLoot" or "Built-in list"
        S.lootInfo:SetText(string_format("|cff9aa0a6%s  \226\128\162  %s|r", label, Plural(count, "item")))
    end

    local width = S.lootScroll and Fn.SafeNum(S.lootScroll:GetWidth(), 0) or 0
    if width and width > 40 then
        S.lootList:SetWidth(width)
    end
    S.lootList:SetHeight(math_max(40, y + 6))
    if S.lootScroll then
        S.lootScroll:UpdateScrollChildRect()
        if not keepScroll then
            S.lootScroll:SetVerticalScroll(0)
        end
    end
end

-- Opens the loot sub-view for a boss (ctx = { dungeonKey, boss, stop }). Switches to the Bosses tab.
function MapUI.OpenLoot(ctx)
    if not ctx or not (ctx.boss or ctx.stop) then
        return
    end
    local same = S.lootBoss and S.lootBoss.dungeonKey == ctx.dungeonKey
        and (S.lootBoss.boss == ctx.boss or (S.lootBoss.boss and ctx.boss and S.lootBoss.boss.name == ctx.boss.name))
        and S.tab == S.TAB_BOSSES
    if same then
        return
    end
    -- Remember where the boss list was scrolled so < Back to Bosses can put it back.
    if not S.lootBoss then
        S.bossScroll = (S.tab == S.TAB_BOSSES and S.scroll and S.scroll:GetVerticalScroll()) or 0
    end
    S.lootBoss = ctx
    S.lootRendered = nil
    S.selectedBoss = ctx.boss or S.selectedBoss
    S.tab = S.TAB_BOSSES
    SetTabVisual(S.tab)
    MapUI.Refresh()
end

function MapUI.CloseLoot()
    if not S.lootBoss then
        return
    end
    S.lootBoss = nil
    S.lootRendered = nil
    GameTooltip_Hide()
    MapUI.Refresh()
    local pos = S.bossScroll or 0
    local function restore()
        if S.scroll then
            S.scroll:UpdateScrollChildRect()
            local max = S.scroll:GetVerticalScrollRange() or 0
            S.scroll:SetVerticalScroll(math_min(pos, max))
        end
    end
    restore()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, restore)
    end
end

function MapUI.BuildLootView(sidebar, tabBar)
    local bar = CreateFrame("Frame", nil, sidebar)
    bar:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -4)
    bar:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", 0, -4)
    bar:SetHeight(38)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.04, 0.05, 0.9)

    local back = MakeFlatButton(bar, "< Back to Bosses", 100, function()
        MapUI.CloseLoot()
    end, "Return to the boss list")
    back:SetHeight(24)
    back:SetPoint("LEFT", bar, "LEFT", 4, 0)

    local ring = bar:CreateTexture(nil, "BORDER")
    ring:SetTexture(MEDIA .. "circle")
    ring:SetVertexColor(0.85, 0.65, 0.15, 0.95)
    ring:SetSize(32, 32)
    local icon = bar:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", back, "RIGHT", 8, 0)
    ring:SetPoint("CENTER", icon, "CENTER", 0, 0)
    local mask = bar:CreateMaskTexture()
    mask:SetTexture(MD.Portrait and MD.Portrait.MASK or (MEDIA .. "circle"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)

    local name = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    name:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(true)
    name:SetMaxLines(2)
    name:SetTextColor(1, 0.82, 0)

    local info = sidebar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    info:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 6, -3)
    info:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -6, -3)
    info:SetJustifyH("LEFT")
    info:SetWordWrap(false)

    local scroll = CreateFrame("ScrollFrame", "XiusInstancesLootScroll", sidebar, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -18)
    scroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -26, 4)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll() or 0
        local max = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math_max(0, math_min(max, cur - delta * 38)))
    end)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(210, 100)
    scroll:SetScrollChild(list)
    scroll:SetScript("OnSizeChanged", function(_, width)
        if width and width > 40 then
            list:SetWidth(width)
        end
    end)

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    empty:SetPoint("TOPLEFT", list, "TOPLEFT", 6, -8)
    empty:SetPoint("TOPRIGHT", list, "TOPRIGHT", -6, -8)
    empty:SetJustifyH("LEFT")
    empty:SetJustifyV("TOP")
    empty:SetWordWrap(true)
    empty:SetTextColor(0.75, 0.75, 0.78)
    empty:Hide()

    S.lootBar, S.lootBack, S.lootPortrait, S.lootName = bar, back, icon, name
    S.lootInfo, S.lootScroll, S.lootList, S.lootEmpty = info, scroll, list, empty
    bar:Hide()
    info:Hide()
    scroll:Hide()

    -- Late item data (GET_ITEM_INFO_RECEIVED) or a late AtlasLoot module: repaint in place.
    if ns.Loot then
        ns.Loot.onRefresh = function()
            if S.attached and MapUI.LootActive() and S.lootRendered then
                MapUI.RenderLoot(true)
            end
        end
    end
end

----------------------------------------------------------------------
-- Route tab: step rows
----------------------------------------------------------------------

local function AddStepRow(i, ref, stop, key, editing, currentStep)
    S.stepCount = S.stepCount + 1
    local row = EnsureStepRow(S.stepCount)
    PlaceAtCursor(row, editing and 40 or 24)

    row.key = key
    row.entry = ref.entry
    row.stopIndex = i

    local kind = stop.kind or "waypoint"
    local color = KIND_COLOR[kind] or KIND_COLOR.boss
    local name = MD.LocText(stop, "name") or stop.name or ("Stop " .. i)
    local done = MD.IsStopDone(key, i)

    row.Badge:SetText((type(stop.badgeText) == "string" and stop.badgeText ~= "") and stop.badgeText or tostring(i))
    row.Badge:SetTextColor(color[1], color[2], color[3])
    row.Label:SetText(name)
    if done then
        row.Label:SetTextColor(0.5, 0.9, 0.55)
    else
        row.Label:SetTextColor(0.95, 0.95, 0.95)
    end

    row.baseAlpha = (i == currentStep and not done) and 0.14 or 0
    row.Bg:SetColorTexture(1, 0.82, 0.2, row.baseAlpha)

    local floorName = stop.floor and MD.GetFloorName(stop.floor) or nil
    local note = MD.LocText(stop, "note")
    local hasNote = note and note ~= ""
    row.Sub:SetText((hasNote and "* " or "") .. (floorName or ""))

    -- Boss portrait next to the step number (custom waypoints and unmapped rares simply have none).
    local hasIcon = MD.Portrait and MD.Portrait.Apply(row.Icon, stop, key) or false
    local textX = hasIcon and 54 or 28
    row.Sub:ClearAllPoints()
    row.Sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", textX, 6)

    row.Label:ClearAllPoints()
    if editing then
        row.Label:SetPoint("TOPLEFT", row, "TOPLEFT", textX, -6)
        row.Label:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -6)
        row.Sub:Show()
        row.BtnUp:Show()
        row.BtnDown:Show()
        row.BtnNote:Show()
        row.BtnDel:Show()
        row.BtnUp:SetUsable(i > 1)
        row.BtnDown:SetUsable(i < S.stepTotal)
    else
        row.Label:SetPoint("LEFT", row, "LEFT", textX, 0)
        row.Label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.Sub:Hide()
        row.BtnUp:Hide()
        row.BtnDown:Hide()
        row.BtnNote:Hide()
        row.BtnDel:Hide()
    end

    row.tipTitle = name
    local tip = (kind == "waypoint") and "Custom waypoint" or (kind:sub(1, 1):upper() .. kind:sub(2))
    if floorName then
        tip = tip .. "\n" .. floorName
    end
    if hasNote then
        tip = tip .. "\n" .. note
    end
    row.tipBody = tip
    row.onClick = function(self)
        MD.FocusStop(self.key, self.stopIndex)
    end
    row:Show()
end

local function FillCustomRoute(key, editing)
    local ordered = MD.GetCustomOrdered(key)
    local route = MD.GetCustomRoute(key)
    S.stepTotal = #ordered
    if #ordered == 0 then
        if editing then
            AddNote("Click a boss pin (+) or anywhere on the map to add your first stop.")
        else
            AddNote("Your custom route has no stops yet. Press \"Copy Default to Custom\" to start from the built-in route, or turn on Edit Route and click the map.")
        end
        return
    end
    local currentStep = MD.GetRouteStep(key)
    for i, ref in ipairs(ordered) do
        AddStepRow(i, ref, route.stops[i], key, editing, currentStep)
    end
end

local function FillDefaultRoute(key, guide, view)
    local waypoints = MD.GetOrderedWaypoints(key)
    local multi = false
    local dungeon = MD.GetDungeon(key)
    if dungeon and dungeon.floors and #dungeon.floors > 1 then
        multi = true
    end
    local activeRoute = MD.GetDefaultRoute(key)
    if MD.HasRoutePresets(key) and activeRoute and type(activeRoute.summary) == "string" and activeRoute.summary ~= "" then
        AddNote(activeRoute.summary, 0.62, 0.78, 0.95)
    end
    if #waypoints == 0 then
        AddNote("No route is available for this instance yet.")
    else
        local currentStep = MD.GetRouteStep(key)
        for i, wp in ipairs(waypoints) do
            local row = NextRow(22)
            local color = KIND_COLOR[wp.kind] or KIND_COLOR.boss
            local done = MD.IsStopDone(key, wp.index)
            local wpBadge = wp.stop and wp.stop.badgeText
            row.Badge:SetText((type(wpBadge) == "string" and wpBadge ~= "") and wpBadge or tostring(i))
            row.Badge:SetTextColor(color[1], color[2], color[3])
            row.Label:SetText(wp.name)
            MapUI.PlaceRowIcon(row, MD.Portrait and MD.Portrait.Apply(row.Icon, wp.stop, key) or false)
            if done then
                row.Label:SetTextColor(0.5, 0.9, 0.55)
            end
            row.baseAlpha = (i == currentStep and not done) and 0.14 or 0
            row.Bg:SetColorTexture(1, 0.82, 0.2, row.baseAlpha)
            row.stopIndex = wp.index
            row.routeKey = key
            row.tipTitle = wp.name
            local floorName = multi and wp.floor and MD.GetFloorName(wp.floor) or nil
            local tip = floorName or ""
            if wp.note and wp.note ~= "" then
                tip = tip .. ((tip ~= "") and "\n" or "") .. wp.note
            end
            row.tipBody = tip
            row.onClick = function(self)
                MD.FocusStop(self.routeKey, self.stopIndex)
            end
        end
    end
    local steps = guide and guide.routeSummary
    if type(steps) == "table" and #steps > 0 then
        S.y = S.y + 6
        AddHeader("Recommended route")
        for i, step in ipairs(steps) do
            local row = NextRow(36)
            row.Badge:SetText(tostring(i))
            row.Label:SetText(tostring(step))
            row.Label:SetWordWrap(true)
            row.Label:SetTextColor(0.9, 0.9, 0.9)
            row.tipTitle = "Step " .. i
            row.tipBody = tostring(step)
        end
    end
end

local function FillRoute(guide, view)
    NewPass()
    S.stepTotal = 0
    local key = view and view.key
    if not key then
        AddNote("Open an instance map to see its route.")
        FinishList()
        return
    end
    if MD.IsCustomActive(key) then
        FillCustomRoute(key, S.editing)
    else
        FillDefaultRoute(key, guide, view)
    end
    FinishList()
end

----------------------------------------------------------------------
-- Route Builder: toolbar state
----------------------------------------------------------------------

local function UpdateRouteBar(view)
    local bar = S.routeBar
    if not bar then
        return
    end
    local key = view and view.key
    local custom = key and MD.IsCustomActive(key) or false
    local count = key and MD.GetCustomCount(key) or 0
    local hasPresets = key ~= nil and MD.HasRoutePresets(key)
    local activeRoute = key and MD.GetDefaultRoute(key) or nil
    local presetName = activeRoute and MD.GetPresetName(activeRoute) or nil
    MapUI.LayoutRouteBar(hasPresets)
    if hasPresets then
        S.btnPreset:SetCaption("Route: " .. tostring(presetName))
        S.btnPreset.tip = (type(activeRoute.summary) == "string" and activeRoute.summary ~= "")
            and activeRoute.summary or "Choose a built-in route for this instance"
    else
        MapUI.ClosePresetMenu()
    end
    S.btnCopy:SetCaption(hasPresets and "Copy Preset to Custom" or "Copy Default to Custom")
    S.btnDefault:SetCaption(hasPresets and "Preset Route" or "Default Route")
    S.btnDefault:SetOn(not custom)
    S.btnCustom:SetOn(custom)
    S.btnDefault:SetUsable(key ~= nil)
    S.btnCustom:SetUsable(key ~= nil)
    S.btnCopy:SetUsable(key ~= nil and activeRoute ~= nil)
    S.btnClear:SetUsable(count > 0)
    S.btnEdit:SetUsable(key ~= nil)
    S.btnEdit:SetOn(S.editing)
    S.btnEdit:SetCaption(S.editing and "Edit Route: On" or "Edit Route: Off")
    S.btnExport:SetUsable(count > 0)
    S.btnImport:SetUsable(true)

    local text
    if not key then
        text = "Open an instance map to use the route builder."
    elseif S.editing then
        text = "|cff7fffc8Editing|r — " .. Plural(count, "stop") .. ". Click boss pins or the map to add stops."
    elseif custom then
        text = "Custom route — " .. Plural(count, "stop") .. "."
    else
        text = (hasPresets and tostring(presetName) or "Default route") .. " — "
            .. Plural(#MD.GetOrderedWaypoints(key), "stop") .. "."
    end
    S.routeStatus:SetText(text)
end

----------------------------------------------------------------------
-- Route Builder: confirmation dialogs
----------------------------------------------------------------------

local function EnsureDialogs()
    if S.dialogsReady then
        return
    end
    S.dialogsReady = true
    StaticPopupDialogs["XIUSINSTANCES_CLEAR_CUSTOM"] = {
        text = "Clear your custom route for %s?\nThis cannot be undone.",
        button1 = YES,
        button2 = NO,
        OnAccept = function()
            local key = S.confirmKey
            if key then
                if S.editing then
                    S.editing = false
                    MapUI.CloseStopEditor()
                end
                MD.ClearCustom(key)
                Fn.Print("Custom route cleared for " .. DungeonName(key) .. ".")
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopupDialogs["XIUSINSTANCES_COPY_DEFAULT"] = {
        text = "Replace your custom route for %s with a copy of the default route?",
        button1 = YES,
        button2 = NO,
        OnAccept = function()
            if S.confirmKey then
                MapUI.DoCopyDefault(S.confirmKey)
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

function MapUI.DoCopyDefault(key)
    local ok, count = MD.CopyDefaultToCustom(key)
    if ok then
        MD.SetRouteSource(key, "custom")
        Fn.Print(string_format("Copied %s from the default route. Turn on Edit Route to tweak it.", Plural(count, "stop")))
    else
        Fn.Print("This instance has no default route to copy.")
    end
end

----------------------------------------------------------------------
-- Route Builder: stop label / note editor
----------------------------------------------------------------------

local function CommitEditor()
    local f = S.editor
    if f and f.entry then
        local label = (f.entry.kind == "waypoint") and f.LabelEdit:GetText() or nil
        local entry, key = f.entry, f.key
        f.entry = nil
        MD.SetCustomText(key, entry, label, f.NoteEdit:GetText())
    end
    if f then
        f:Hide()
    end
end

local function PlaceNoteRow(f, y)
    f.NoteText:ClearAllPoints()
    f.NoteText:SetPoint("TOPLEFT", f, "TOPLEFT", 12, y - 4)
    f.NoteEdit:ClearAllPoints()
    f.NoteEdit:SetPoint("TOPLEFT", f, "TOPLEFT", 66, y)
    f.NoteEdit:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, y)
end

local function EnsureEditor()
    if S.editor then
        return S.editor
    end
    local parent = (S.view and S.view.frame) or UIParent
    local f = CreateFrame("Frame", "XiusInstancesStopEditor", parent)
    f:SetSize(320, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(200)
    f:EnableMouse(true)
    Skin(f)

    f.Title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.Title:SetPoint("TOPLEFT", 12, -9)
    f.Title:SetPoint("TOPRIGHT", -12, -9)
    f.Title:SetJustifyH("LEFT")
    f.Title:SetWordWrap(false)

    f.LabelText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.LabelText:SetPoint("TOPLEFT", 12, -34)
    f.LabelText:SetText("Label")
    f.LabelEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.LabelEdit:SetPoint("TOPLEFT", 66, -30)
    f.LabelEdit:SetPoint("TOPRIGHT", -14, -30)
    f.LabelEdit:SetHeight(20)
    f.LabelEdit:SetAutoFocus(false)
    f.LabelEdit:SetMaxLetters(MD.MAX_LABEL)

    f.NoteText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.NoteText:SetText("Note")
    f.NoteEdit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.NoteEdit:SetHeight(20)
    f.NoteEdit:SetAutoFocus(false)
    f.NoteEdit:SetMaxLetters(MD.MAX_NOTE)

    local ok = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    ok:SetSize(80, 22)
    ok:SetPoint("BOTTOM", -44, 10)
    ok:SetText("Save")
    ok:SetScript("OnClick", CommitEditor)
    local cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancel:SetSize(80, 22)
    cancel:SetPoint("BOTTOM", 44, 10)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick", function()
        f.entry = nil
        f:Hide()
    end)

    f.LabelEdit:SetScript("OnEnterPressed", CommitEditor)
    f.NoteEdit:SetScript("OnEnterPressed", CommitEditor)
    f.LabelEdit:SetScript("OnTabPressed", function()
        f.NoteEdit:SetFocus()
    end)
    f.NoteEdit:SetScript("OnTabPressed", function()
        if f.entry and f.entry.kind == "waypoint" then
            f.LabelEdit:SetFocus()
        end
    end)
    local function Cancel()
        f.entry = nil
        f:Hide()
    end
    f.LabelEdit:SetScript("OnEscapePressed", Cancel)
    f.NoteEdit:SetScript("OnEscapePressed", Cancel)
    f:SetScript("OnHide", function(self)
        self.entry = nil
        self.LabelEdit:ClearFocus()
        self.NoteEdit:ClearFocus()
    end)
    f:Hide()
    S.editor = f
    return f
end

function MapUI.OpenStopEditor(key, entry, focus)
    if not key or type(entry) ~= "table" then
        return
    end
    local f = EnsureEditor()
    if f:IsShown() and f.entry and f.entry ~= entry then
        CommitEditor()
    end
    f.key, f.entry = key, entry
    local isWaypoint = entry.kind == "waypoint"
    f.Title:SetText(isWaypoint and "Waypoint" or ("Note — " .. (entry.name or "Stop")))
    f.LabelEdit:SetText(entry.name or "")
    f.NoteEdit:SetText(entry.note or "")
    if isWaypoint then
        f.LabelText:Show()
        f.LabelEdit:Show()
        PlaceNoteRow(f, -56)
        f:SetHeight(120)
    else
        f.LabelText:Hide()
        f.LabelEdit:Hide()
        PlaceNoteRow(f, -32)
        f:SetHeight(92)
    end
    f:ClearAllPoints()
    local host = S.view and S.view.mapHost
    if host then
        f:SetPoint("BOTTOM", host, "BOTTOM", 0, 12)
    else
        f:SetPoint("CENTER")
    end
    f:Show()
    f:Raise()
    if isWaypoint and focus ~= "note" then
        f.LabelEdit:SetFocus()
        f.LabelEdit:HighlightText()
    else
        f.NoteEdit:SetFocus()
    end
end

function MapUI.CloseStopEditor()
    if S.editor then
        S.editor.entry = nil
        S.editor:Hide()
    end
end

----------------------------------------------------------------------
-- Route Builder: export / import popup
----------------------------------------------------------------------

local function EnsureTransfer()
    if S.transfer then
        return S.transfer
    end
    local f = CreateFrame("Frame", "XiusInstancesRouteTransfer", UIParent)
    f:SetSize(460, 260)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(300)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Skin(f)

    f.Title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.Title:SetPoint("TOP", 0, -12)
    f.Hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.Hint:SetPoint("TOPLEFT", 18, -38)
    f.Hint:SetWidth(424)
    f.Hint:SetJustifyH("LEFT")
    f.Hint:SetWordWrap(true)
    f.Hint:SetTextColor(0.75, 0.75, 0.8)

    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", 16, -72)
    box:SetPoint("BOTTOMRIGHT", -16, 78)
    Skin(box, 0.03, 0.03, 0.04, 0.95)

    local scroll = CreateFrame("ScrollFrame", "XiusInstancesRouteTransferScroll", box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject("ChatFontNormal")
    edit:SetWidth(390)
    edit:SetMaxLetters(20000)
    edit:SetScript("OnEscapePressed", function()
        f:Hide()
    end)
    scroll:SetScrollChild(edit)
    scroll:SetScript("OnMouseDown", function()
        edit:SetFocus()
    end)
    f.Edit = edit

    f.Status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.Status:SetPoint("BOTTOMLEFT", 18, 48)
    f.Status:SetPoint("BOTTOMRIGHT", -18, 48)
    f.Status:SetJustifyH("LEFT")
    f.Status:SetWordWrap(false)

    f.Primary = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.Primary:SetSize(100, 24)
    f.Primary:SetPoint("BOTTOM", -56, 14)
    f.Secondary = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.Secondary:SetSize(100, 24)
    f.Secondary:SetPoint("BOTTOM", 56, 14)
    f.Secondary:SetText("Cancel")
    f.Secondary:SetScript("OnClick", function()
        f:Hide()
    end)

    f:SetScript("OnHide", function(self)
        self.Edit:ClearFocus()
    end)
    f:Hide()
    S.transfer = f
    UISpecialFrames[#UISpecialFrames + 1] = "XiusInstancesRouteTransfer"
    return f
end

function MapUI.ShowTransfer(mode, text)
    local f = EnsureTransfer()
    f.Status:SetText("")
    if mode == "export" then
        f.Title:SetText("Export Custom Route")
        f.Hint:SetText("Press Ctrl+C to copy the text below, then send it to a friend or guildmate. They can paste it with Import.")
        f.Edit:SetText(text or "")
        f.Primary:SetText("Close")
        f.Primary:SetScript("OnClick", function()
            f:Hide()
        end)
        f.Secondary:Hide()
    else
        f.Title:SetText("Import Custom Route")
        f.Hint:SetText("Paste a route string with Ctrl+V, then press Import. This replaces your custom route for that instance.")
        f.Edit:SetText("")
        f.Primary:SetText("Import")
        f.Primary:SetScript("OnClick", function()
            local ok, a, b = MD.ImportCustom(f.Edit:GetText())
            if ok then
                local key, count = a, b
                f:Hide()
                S.editing = false
                MapUI.CloseStopEditor()
                local view = DungeonView()
                if view and view.RenderDungeonMap and view.key ~= key then
                    view.RenderDungeonMap(key)
                end
                Fn.Print(string_format("Imported a custom route (%s) for %s.", Plural(count, "stop"), DungeonName(key)))
            else
                f.Status:SetText("|cffff6050" .. tostring(a) .. "|r")
            end
        end)
        f.Secondary:Show()
    end
    f:Show()
    f:Raise()
    f.Edit:SetFocus()
    if mode == "export" then
        f.Edit:HighlightText()
    end
end

----------------------------------------------------------------------
-- Route Builder: edit mode
----------------------------------------------------------------------

function MapUI.SetEditing(on)
    local view = DungeonView()
    local key = view and view.key
    on = on and true or false
    if on then
        if not key then
            Fn.Print("Open an instance map first.")
            return false
        end
        if S.pinMode then
            MapUI.TogglePinMode(false)
        end
        if not MD.IsCustomActive(key) then
            MD.SetRouteSource(key, "custom")
        end
        if S.tab ~= S.TAB_ROUTE then
            S.tab = S.TAB_ROUTE
            SetTabVisual(S.tab)
        end
    end
    S.editing = on
    if not on then
        MapUI.CloseStopEditor()
    end
    Fn.Fire("ROUTE", key)
    return on
end

-- A click on a map pin while Edit Route is on.
function MapUI.OnEditPinClick(view, pin, button)
    local key = view and view.key
    local stop = pin and pin.stop
    if not key or not stop then
        return
    end
    if pin.candidate then
        local result, reason = MD.ToggleCustomBoss(key, stop)
        if not result and reason == "full" then
            Fn.Print(string_format("A custom route can have at most %s.", Plural(MD.MAX_CUSTOM_STOPS, "stop")))
        end
        return
    end
    local ref = stop.customRef
    if not ref then
        return
    end
    if button == "RightButton" then
        MD.RemoveCustomStop(key, ref.entry)
        return
    end
    if stop.kind == "waypoint" then
        MapUI.OpenStopEditor(key, ref.entry, "label")
        return
    end
    MD.RemoveCustomStop(key, ref.entry)
end

-- A click on empty map canvas while Edit Route is on: drop a waypoint.
function MapUI.HandleEditMapClick(view, mapHost)
    if not S.editing or not view or not view.key then
        return false
    end
    local x, y = MapUI.ClickToNormalized(view, mapHost)
    if not x then
        return false
    end
    local count = MD.GetCustomCount(view.key)
    local entry, reason = MD.AddCustomStop(view.key, view.floor, {
        kind = "waypoint",
        x = x,
        y = y,
        name = "Waypoint #" .. (count + 1),
    })
    if not entry then
        if reason == "full" then
            Fn.Print(string_format("A custom route can have at most %s.", Plural(MD.MAX_CUSTOM_STOPS, "stop")))
        end
        return false
    end
    MapUI.OpenStopEditor(view.key, entry, "label")
    return true
end

-- The right-hand drawer was folded away or opened (the window resizes itself to match).
function MapUI.OnDrawerChanged(collapsed, initial)
    if collapsed and S.editing then
        -- The Edit Route controls live in the drawer, so editing ends with it.
        MapUI.SetEditing(false)
    elseif S.attached and not initial then
        MapUI.Refresh()
    end
end

-- The map area changed size: keep the "Edit Route" banner inside it.
function MapUI.OnMapResized(view)
    local banner = S.editBanner
    local host = view and view.mapHost
    if not banner or not host then
        return
    end
    local width = Fn.SafeNum(host:GetWidth(), 0)
    if width > 40 then
        banner:SetWidth(math_max(160, math_min(360, width - 16)))
    end
end

function MapUI.OnFrameHidden()
    MapUI.CloseStopEditor()
    if S.editing then
        S.editing = false
        MapUI.Refresh()
    end
end

----------------------------------------------------------------------
-- Refresh / tabs
----------------------------------------------------------------------

function MapUI.SetTab(tabKey)
    local newTab = (tabKey == S.TAB_ROUTE) and S.TAB_ROUTE or S.TAB_BOSSES
    -- Clicking the Bosses tab while a loot table is open goes back to the boss list.
    if newTab == S.TAB_BOSSES and S.tab == S.TAB_BOSSES and S.lootBoss then
        MapUI.CloseLoot()
        return
    end
    local leavingEdit = S.editing and newTab ~= S.TAB_ROUTE
    S.tab = newTab
    SetTabVisual(S.tab)
    if leavingEdit then
        MapUI.SetEditing(false)
    end
    MapUI.Refresh()
end

function MapUI.Refresh()
    if not S.attached then
        return
    end
    local view = DungeonView()
    local key = view and view.key
    local guide = GuideFor(key)
    if S.header then
        if guide and guide.name then
            local lvl = ""
            if guide.levelRange then
                lvl = "  |cff6ec8ff" .. tostring(guide.levelRange) .. "|r"
            end
            S.header:SetText((guide.name or key or "Guide") .. lvl)
        else
            S.header:SetText(key and DungeonName(key) or "Dungeon Guide")
        end
    end
    if S.editBanner then
        S.editBanner:SetShown(S.editing)
    end

    -- Boss Loot sub-view: it replaces the boss card and list until < Back to Bosses is pressed.
    local inLoot = MapUI.LootActive()
    MapUI.SetLootVisible(inLoot)
    if inLoot and S.lootBar then
        if S.routeBar then
            S.routeBar:Hide()
        end
        if S.detail then
            S.detail:Hide()
        end
        if S.scroll then
            S.scroll:Hide()
        end
        if S.lootRendered ~= S.lootBoss then
            MapUI.RenderLoot()
        end
        return
    end
    if S.scroll then
        S.scroll:Show()
    end

    if S.detail and S.scroll and S.tabBar and S.routeBar then
        local sidebar = S.view and S.view.sidebar or S.tabBar
        local hasBosses = guide and type(guide.bosses) == "table" and #guide.bosses > 0
        S.scroll:ClearAllPoints()
        if S.tab == S.TAB_ROUTE then
            S.detail:Hide()
            S.routeBar:Show()
            S.scroll:SetPoint("TOPLEFT", S.routeBar, "BOTTOMLEFT", 0, -4)
        elseif hasBosses or S.selectedBoss then
            S.routeBar:Hide()
            S.detail:Show()
            S.detail:SetHeight(160)
            S.scroll:SetPoint("TOPLEFT", S.detail, "BOTTOMLEFT", 0, -4)
        else
            S.routeBar:Hide()
            S.detail:Hide()
            S.scroll:SetPoint("TOPLEFT", S.tabBar, "BOTTOMLEFT", 0, -18)
        end
        S.scroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -26, 4)
    end

    if S.tab == S.TAB_ROUTE then
        UpdateRouteBar(view)
        FillRoute(guide, view)
    else
        FillBosses(guide, view)
    end
end

----------------------------------------------------------------------
-- Attach to DungeonMap sidebar
----------------------------------------------------------------------

-- col: 1 = left half, 2 = right half, anything else = full width.
function MapUI.PlaceBarItem(bar, btn, y, col)
    btn:ClearAllPoints()
    if col == 1 then
        btn:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, y)
        btn:SetPoint("TOPRIGHT", bar, "TOP", -1, y)
    elseif col == 2 then
        btn:SetPoint("TOPLEFT", bar, "TOP", 1, y)
        btn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, y)
    else
        btn:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, y)
        btn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, y)
    end
    btn:SetHeight(20)
end

-- Slide the toolbar rows down (or back up) depending on whether the preset dropdown is visible.
function MapUI.LayoutRouteBar(hasPresets)
    local bar = S.routeBar
    if not bar then
        return
    end
    local offset = hasPresets and 24 or 0
    if S.barOffset == offset and S.barLaidOut then
        return
    end
    S.barOffset = offset
    S.barLaidOut = true
    for _, item in ipairs(S.barItems or {}) do
        MapUI.PlaceBarItem(bar, item.btn, item.y - offset, item.col)
    end
    if S.routeStatus then
        S.routeStatus:ClearAllPoints()
        S.routeStatus:SetPoint("TOPLEFT", bar, "TOPLEFT", 2, -95 - offset)
        S.routeStatus:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -2, -95 - offset)
    end
    bar:SetHeight(128 + offset)
    if S.btnPreset then
        S.btnPreset:SetShown(hasPresets and true or false)
    end
end

----------------------------------------------------------------------
-- Route Preset dropdown (a small custom menu, so it never touches Blizzard's dropdown code)
----------------------------------------------------------------------

function MapUI.ClosePresetMenu()
    if S.presetMenu then
        S.presetMenu:Hide()
    end
    if S.presetCatcher then
        S.presetCatcher:Hide()
    end
end

function MapUI.PickPreset(key, presetId)
    MapUI.ClosePresetMenu()
    if not key or not presetId then
        return
    end
    if S.editing then
        S.editing = false
        MapUI.CloseStopEditor()
    end
    local view = DungeonView()
    if view then
        view.highlightOrder = nil
    end
    local wasCustom = MD.IsCustomActive(key)
    local changed = MD.GetActivePresetId(key) ~= presetId
    if changed then
        MD.SetActivePreset(key, presetId)
    end
    if wasCustom then
        MD.SetRouteSource(key, "default")
    end
    if changed or wasCustom then
        local list = MD.GetRoutePresets(key)
        for _, preset in ipairs(list) do
            if preset.id == presetId then
                Fn.Print("Route preset: " .. preset.name)
                break
            end
        end
    end
end

function MapUI.TogglePresetMenu()
    if S.presetMenu and S.presetMenu:IsShown() then
        MapUI.ClosePresetMenu()
        return
    end
    local view = DungeonView()
    local key = view and view.key
    local presets = key and MD.GetRoutePresets(key) or {}
    if #presets == 0 or not S.btnPreset then
        return
    end

    if not S.presetCatcher then
        -- Invisible full-screen button: a click anywhere outside the menu closes it.
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(1)
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", function()
            MapUI.ClosePresetMenu()
        end)
        catcher:Hide()
        S.presetCatcher = catcher
    end
    if not S.presetMenu then
        local menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(10)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        Skin(menu, 0.06, 0.06, 0.08, 0.98)
        menu:Hide()
        menu.items = {}
        S.presetMenu = menu
    end

    local menu = S.presetMenu
    local width = math_max(150, Fn.SafeNum(S.btnPreset:GetWidth(), 150))
    local activeId = MD.GetActivePresetId(key)
    for i, preset in ipairs(presets) do
        local item = menu.items[i]
        if not item then
            item = MakeFlatButton(menu, "", nil, function(self)
                MapUI.PickPreset(self.routeKey, self.presetId)
            end)
            item.Label:ClearAllPoints()
            item.Label:SetPoint("LEFT", item, "LEFT", 6, 0)
            item.Label:SetPoint("RIGHT", item, "RIGHT", -6, 0)
            item.Label:SetJustifyH("LEFT")
            item.Label:SetWordWrap(false)
            item:SetFrameLevel(menu:GetFrameLevel() + 2)
            menu.items[i] = item
        end
        item.routeKey, item.presetId = key, preset.id
        item:SetCaption(string_format("%d. %s", i, preset.name))
        item:SetOn(preset.id == activeId)
        item.tip = preset.route.summary
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -2 - (i - 1) * 22)
        item:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -2, -2 - (i - 1) * 22)
        item:SetHeight(20)
        item:Show()
    end
    for i = #presets + 1, #menu.items do
        menu.items[i]:Hide()
    end
    menu:SetSize(width, 4 + #presets * 22)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", S.btnPreset, "BOTTOMLEFT", 0, -2)
    S.presetCatcher:Show()
    menu:Show()
end

local function BuildRouteBar(sidebar, tabBar)
    local bar = CreateFrame("Frame", nil, sidebar)
    bar:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -18)
    bar:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", 0, -18)
    bar:SetHeight(128)
    S.routeBar = bar
    S.barItems = {}

    -- Rows are remembered so the whole toolbar can slide down when the Route Preset dropdown is shown.
    local function Place(btn, y, col)
        S.barItems[#S.barItems + 1] = { btn = btn, y = y, col = col }
        MapUI.PlaceBarItem(bar, btn, y - (S.barOffset or 0), col)
    end

    local function CurrentKey()
        local view = DungeonView()
        return view and view.key
    end

    -- Row 0: Route Preset dropdown (only visible for instances with several built-in routes)
    S.btnPreset = MakeFlatButton(bar, "", nil, function()
        MapUI.TogglePresetMenu()
    end, "Choose a built-in route for this instance")
    MapUI.PlaceBarItem(bar, S.btnPreset, 0, 0)
    S.btnPreset.Label:ClearAllPoints()
    S.btnPreset.Label:SetPoint("LEFT", S.btnPreset, "LEFT", 6, 0)
    S.btnPreset.Label:SetPoint("RIGHT", S.btnPreset, "RIGHT", -18, 0)
    S.btnPreset.Label:SetJustifyH("LEFT")
    S.btnPreset.Label:SetWordWrap(false)
    -- A small "v" chevron drawn with two lines (no font glyph, so it never shows a missing-character box).
    local chevA = S.btnPreset:CreateLine(nil, "OVERLAY")
    chevA:SetThickness(2)
    chevA:SetColorTexture(1, 0.82, 0.2, 1)
    chevA:SetStartPoint("RIGHT", S.btnPreset, -13, 2)
    chevA:SetEndPoint("RIGHT", S.btnPreset, -9, -2)
    local chevB = S.btnPreset:CreateLine(nil, "OVERLAY")
    chevB:SetThickness(2)
    chevB:SetColorTexture(1, 0.82, 0.2, 1)
    chevB:SetStartPoint("RIGHT", S.btnPreset, -9, -2)
    chevB:SetEndPoint("RIGHT", S.btnPreset, -5, 2)
    S.btnPreset:Hide()
    bar:SetScript("OnHide", function()
        MapUI.ClosePresetMenu()
    end)

    -- Row 1: route source
    S.btnDefault = MakeFlatButton(bar, "Default Route", nil, function()
        local key = CurrentKey()
        if not key then
            return
        end
        if S.editing then
            S.editing = false
            MapUI.CloseStopEditor()
        end
        MD.SetRouteSource(key, "default")
    end, "Show the built-in recommended route")
    Place(S.btnDefault, 0, 1)
    S.btnCustom = MakeFlatButton(bar, "Custom Route", nil, function()
        local key = CurrentKey()
        if key then
            MD.SetRouteSource(key, "custom")
        end
    end, "Show your own route for this instance")
    Place(S.btnCustom, 0, 2)

    -- Row 2: copy default
    S.btnCopy = MakeFlatButton(bar, "Copy Default to Custom", nil, function()
        local key = CurrentKey()
        if not key then
            return
        end
        if MD.GetCustomCount(key) > 0 then
            EnsureDialogs()
            S.confirmKey = key
            StaticPopup_Show("XIUSINSTANCES_COPY_DEFAULT", DungeonName(key))
        else
            MapUI.DoCopyDefault(key)
        end
    end, "Start your custom route from the built-in route, then tweak it")
    Place(S.btnCopy, -23, 0)

    -- Row 3: clear + edit toggle
    S.btnClear = MakeFlatButton(bar, "Clear Custom", nil, function()
        local key = CurrentKey()
        if not key or MD.GetCustomCount(key) == 0 then
            return
        end
        EnsureDialogs()
        S.confirmKey = key
        StaticPopup_Show("XIUSINSTANCES_CLEAR_CUSTOM", DungeonName(key))
    end, "Delete your custom route for this instance")
    Place(S.btnClear, -46, 1)
    S.btnEdit = MakeFlatButton(bar, "Edit Route: Off", nil, function()
        MapUI.SetEditing(not S.editing)
    end, "Click boss pins or the map to build your route")
    Place(S.btnEdit, -46, 2)

    -- Row 4: export / import
    S.btnExport = MakeFlatButton(bar, "Export", nil, function()
        local key = CurrentKey()
        local text = key and MD.ExportCustom(key)
        if text then
            MapUI.ShowTransfer("export", text)
        else
            Fn.Print("Your custom route is empty — nothing to export.")
        end
    end, "Copy your custom route as text to share")
    Place(S.btnExport, -69, 1)
    S.btnImport = MakeFlatButton(bar, "Import", nil, function()
        MapUI.ShowTransfer("import")
    end, "Paste a route string from a friend")
    Place(S.btnImport, -69, 2)

    local status = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", bar, "TOPLEFT", 2, -95)
    status:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -2, -95)
    status:SetHeight(30)
    status:SetJustifyH("LEFT")
    status:SetJustifyV("TOP")
    status:SetWordWrap(true)
    status:SetTextColor(0.7, 0.7, 0.74)
    S.routeStatus = status
    bar:Hide()
end

function MapUI.Attach(view)
    if not view or not view.sidebar then
        return
    end
    if S.attached then
        MapUI.Refresh()
        return
    end
    S.attached = true
    S.view = view

    local sidebar = view.sidebar
    -- Hide the original Boss Route title + scroll; MapUI owns the drawer.
    if view.sidebarScroll then
        view.sidebarScroll:Hide()
    end
    local kids = { sidebar:GetRegions() }
    for i = 1, #kids do
        local r = kids[i]
        if r.GetObjectType and r:GetObjectType() == "FontString" then
            local t = r:GetText()
            if t == "Boss Route" then
                r:Hide()
            end
        end
    end

    local header = sidebar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetPoint("TOPLEFT", 8, -6)
    header:SetPoint("TOPRIGHT", -8, -6)
    header:SetJustifyH("LEFT")
    header:SetWordWrap(false)
    header:SetTextColor(1, 0.82, 0)
    header:SetText("Dungeon Guide")
    S.header = header

    -- Two tabs that split the drawer header evenly.
    local tabBar = CreateFrame("Frame", nil, sidebar)
    tabBar:SetPoint("TOPLEFT", 4, -24)
    tabBar:SetPoint("TOPRIGHT", -4, -24)
    tabBar:SetHeight(20)
    S.tabBar = tabBar
    S.tabButtons = {}

    local bossesTab = MakeFlatButton(tabBar, "Bosses", nil, function()
        MapUI.SetTab(S.TAB_BOSSES)
    end)
    bossesTab:SetPoint("TOPLEFT", tabBar, "TOPLEFT", 0, 0)
    bossesTab:SetPoint("BOTTOMRIGHT", tabBar, "BOTTOM", -1, 0)
    S.tabButtons[S.TAB_BOSSES] = bossesTab
    local routeTab = MakeFlatButton(tabBar, "Route", nil, function()
        MapUI.SetTab(S.TAB_ROUTE)
    end)
    routeTab:SetPoint("TOPLEFT", tabBar, "TOP", 1, 0)
    routeTab:SetPoint("BOTTOMRIGHT", tabBar, "BOTTOMRIGHT", 0, 0)
    S.tabButtons[S.TAB_ROUTE] = routeTab
    SetTabVisual(S.tab)

    local pinBanner = sidebar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pinBanner:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 2, -2)
    pinBanner:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", -2, -2)
    pinBanner:SetText("|cffff8040PIN MODE|r click map for coords")
    pinBanner:SetJustifyH("CENTER")
    pinBanner:Hide()
    S.pinBanner = pinBanner

    BuildRouteBar(sidebar, tabBar)

    local detail = CreateFrame("Frame", nil, sidebar)
    detail:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -18)
    detail:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", 0, -18)
    detail:SetHeight(160)
    local dBg = detail:CreateTexture(nil, "BACKGROUND")
    dBg:SetAllPoints()
    dBg:SetColorTexture(0.04, 0.04, 0.05, 0.9)
    S.detail = detail

    local scroll = CreateFrame("ScrollFrame", "XiusInstancesGuideScroll", sidebar, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", detail, "BOTTOMLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -26, 4)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll() or 0
        local max = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math_max(0, math_min(max, cur - delta * 24)))
    end)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(210, 100)
    scroll:SetScrollChild(list)
    S.scroll = scroll
    S.list = list

    MapUI.BuildLootView(sidebar, tabBar)

    -- Banner on the map while Edit Route is on (a child frame so it sits above the map art).
    if view.mapHost then
        local banner = CreateFrame("Frame", nil, view.mapHost)
        banner:SetSize(360, 22)
        banner:SetPoint("TOP", view.mapHost, "TOP", 0, -6)
        banner:SetFrameLevel((view.canvas and view.canvas:GetFrameLevel() or view.mapHost:GetFrameLevel()) + 40)
        local bg = banner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.02, 0.10, 0.08, 0.82)
        local text = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetPoint("CENTER")
        text:SetText("|cff7fffc8EDIT ROUTE|r  click a boss pin (+) or the map to add a stop")
        banner:Hide()
        S.editBanner = banner
    end

    MapUI.Refresh()
end

function MapUI.OnPinsRedrawn(view)
    if not S.attached then
        MapUI.Attach(view)
    end
    -- Rebind pin clicks so boss pins open the detail drawer.
    if not view or not view.pins then
        return
    end
    for _, pin in ipairs(view.pins) do
        if not pin._mapUIHooked then
            pin._mapUIHooked = true
            pin:HookScript("OnClick", function(self, button)
                if S.editing or button ~= "LeftButton" or not self.stop then
                    return
                end
                MapUI.OnBossPinClick(view, self.stop)
            end)
        end
    end
end

function MapUI.OnBossPinClick(view, stop)
    if not stop or S.editing or stop.kind == "waypoint" then
        return
    end
    local key = view and view.key
    local guide = GuideFor(key)
    local boss
    if guide and Schema and Schema.FindBoss then
        boss = Schema.FindBoss(guide, stop.name)
    end
    if not boss then
        -- Synthesize a minimal boss card from the route stop.
        boss = {
            id = stop.name or "stop",
            name = stop.name or "Boss",
            floor = stop.floor,
            x = stop.x,
            y = stop.y,
            tag = stop.kind == "optional" and "Secret" or (stop.kind == "rare" and "Patrol" or nil),
            summonNote = stop.note,
            mechanics = {},
            loot = type(stop.loot) == "table" and stop.loot or {},
            atlasLootKey = stop.atlasLootKey,
            npcID = stop.npcID,
            encounterID = stop.encounterID,
        }
        if guide and type(guide.bosses) == "table" then
            for _, b in ipairs(guide.bosses) do
                local bn = string_lower(tostring(b.name or ""))
                local sn = string_lower(tostring(stop.name or ""))
                if bn ~= "" and sn ~= "" and (bn:find(sn, 1, true) or sn:find(bn, 1, true)) then
                    boss = b
                    break
                end
            end
        end
    end
    S.selectedBoss = boss
    -- A boss pin opens that boss's loot table in the drawer (switching to the Bosses tab if needed).
    MapUI.OpenLoot({ dungeonKey = key, boss = boss, stop = stop })
end

function MapUI.OnDungeonChanged(view)
    local key = view and view.key
    local keyChanged = S.lastKey ~= key
    -- Floor changes (and the map jump a boss click triggers) keep the loot view; another dungeon closes it.
    if keyChanged or not S.lootBoss then
        S.selectedBoss = nil
    end
    if keyChanged then
        S.lootBoss, S.lootRendered, S.bossScroll = nil, nil, nil
    end
    S.lastKey = key
    MapUI.ClosePresetMenu()
    local wasEditing = S.editing
    if keyChanged and S.editing then
        S.editing = false
        MapUI.CloseStopEditor()
    end
    if not S.attached then
        MapUI.Attach(view)
    else
        MapUI.Refresh()
    end
    if wasEditing and not S.editing and view and view.Refresh then
        view:Refresh()
    end
end

--- Convert a cursor click on mapHost into normalized (x,y) on the canvas.
function MapUI.ClickToNormalized(view, mapHost)
    if not view or not view.canvas or not mapHost then
        return nil
    end
    local scale = Fn.SafeNum(mapHost:GetEffectiveScale(), 1)
    if scale <= 0 then
        scale = 1
    end
    local rcx, rcy = GetCursorPosition()
    local cx, cy = Fn.SafeNum(rcx), Fn.SafeNum(rcy)
    if not cx or not cy then
        return nil
    end
    cx, cy = cx / scale, cy / scale
    local rl, rb, rw, rh = view.canvas:GetRect()
    local left, bottom, width, height = Fn.SafeNum(rl), Fn.SafeNum(rb), Fn.SafeNum(rw), Fn.SafeNum(rh)
    if not left or not bottom or not width or not height or width == 0 or height == 0 then
        return nil
    end
    -- GetRect returns bottom-left; canvas y grows up, map v grows down.
    local relX = (cx - left) / width
    local relY = 1 - ((cy - bottom) / height)
    if relX < 0 or relX > 1 or relY < 0 or relY > 1 then
        return nil
    end
    return relX, relY
end

function MapUI.HandleMapClick(view, mapHost, button)
    if not S.pinMode or button ~= "LeftButton" then
        return false
    end
    local x, y = MapUI.ClickToNormalized(view, mapHost)
    if not x then
        return false
    end
    local floor = view.floor or 1
    local snippet = string_format(
        '{ id = "%s", floor = %s, x = %.3f, y = %.3f }',
        "boss_id",
        tostring(floor),
        x,
        y
    )
    Fn.Print(string_format("Pin  x = %.3f, y = %.3f  floor = %s", x, y, tostring(floor)))
    Fn.Print(snippet)
    ShowCopyPopup(snippet)
    return true
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------

local function OnRouteChanged()
    if S.editor and S.editor:IsShown() and S.editor.entry then
        local stillThere = false
        local view = DungeonView()
        for _, ref in ipairs(view and view.key and MD.GetCustomOrdered(view.key) or {}) do
            if ref.entry == S.editor.entry then
                stillThere = true
                break
            end
        end
        if not stillThere then
            MapUI.CloseStopEditor()
        end
    end
    if S.attached then
        MapUI.Refresh()
    end
end

Fn.OnEvent("ROUTE", OnRouteChanged)
Fn.OnEvent("PROGRESS", function()
    if S.attached then
        MapUI.Refresh()
    end
end)
-- A boss portrait became available: redraw the Bosses / Route lists so the new picture shows.
Fn.OnEvent("PORTRAIT", function()
    if S.attached then
        MapUI.Refresh()
    end
end)

-- Wire after DungeonMap loads.
Fn.OnEvent("LOADED", function()
    local view = DungeonView()
    if view and view.frame then
        MapUI.Attach(view)
    end
end)
