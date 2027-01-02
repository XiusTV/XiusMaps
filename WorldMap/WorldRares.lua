--[[
    Xius Maps — Rare NPC, Treasure & Event Pins + Lightweight Forever 1.60.1 Nearby Alerts
    Uses pre-indexed ns.RareData (extracted read-only from RareScanner Forever 1.60.1).
    Compact XiusMaps-styled circular badges, pooled frames, O(1) zone lookup,
    and combat-safe / secret-value-guarded nearby detection.
]]

local _, ns = ...

local type = type
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local string_format = string.format
local strsplit = strsplit
local select = select

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local GetTime = GetTime
local UnitGUID = UnitGUID
local UnitName = UnitName
local UnitLevel = UnitLevel
local UnitClassification = UnitClassification
local UnitIsDead = UnitIsDead
local UnitCanAttack = UnitCanAttack
local IsInInstance = IsInInstance
local GetInstanceInfo = GetInstanceInfo
local PlaySound = PlaySound
local SOUNDKIT = SOUNDKIT
local C_Map = C_Map
local C_Timer = C_Timer

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local PIN_BASE_SIZE = 16
local ALERT_COOLDOWN = 180
local ALERT_DURATION = 6.0

local DISC_TEX = "Interface\\COMMON\\Indicator-White"
local SKULL_TEX = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local CHEST_TEX = "Interface\\Icons\\INV_Box_01"
local EVENT_TEX = "Interface\\COMMON\\Indicator-Yellow"

local CAT_STYLE = {
    npc = {
        label = "Rare NPC",
        r = 0.78, g = 0.56, b = 1.00,
        hex = "|cffC88FFF",
        icon = SKULL_TEX,
        crop = false,
    },
    container = {
        label = "Treasure",
        r = 1.00, g = 0.74, b = 0.22,
        hex = "|cffFFBD38",
        icon = CHEST_TEX,
        crop = true,
    },
    event = {
        label = "Event",
        r = 0.30, g = 0.88, b = 1.00,
        hex = "|cff4CE0FF",
        icon = EVENT_TEX,
        crop = false,
    },
}

local QUALITY_HEX = {
    [0] = "|cff9D9D9D",
    [1] = "|cffFFFFFF",
    [2] = "|cff1EFF00",
    [3] = "|cff0070DD",
    [4] = "|cffA335EE",
    [5] = "|cffFF8000",
}

local rarePool = {}
local hoveredPin = nil
local seenAlertAt = {}
local toastFrame = nil
local toastToken = 0

---------------------------------------------------------------------------
-- Formatting & Tooltip Helpers
---------------------------------------------------------------------------

local function FormatDuration(sec)
    if not sec or sec <= 0 then
        return nil
    end
    if sec < 60 then
        return string_format("%ds", sec)
    end
    local mins = math_floor(sec / 60 + 0.5)
    if mins < 60 then
        return string_format("%dm", mins)
    end
    local hrs = math_floor(mins / 60)
    local rem = mins % 60
    if rem == 0 then
        return string_format("%dh", hrs)
    end
    return string_format("%dh %dm", hrs, rem)
end

local function FormatRespawn(spawn)
    if spawn == "event" then
        return "Event / Summoned"
    end
    if type(spawn) == "table" and spawn[1] and spawn[2] then
        local a = FormatDuration(spawn[1])
        local b = FormatDuration(spawn[2])
        if a and b then
            if a == b then
                return a
            end
            return a .. " – " .. b
        end
    end
    return nil
end

local function ResolveItemLine(itemID)
    local name, quality
    local cItem = _G.C_Item
    if cItem and type(cItem.GetItemInfo) == "function" then
        local ok, n, _, q = pcall(cItem.GetItemInfo, itemID)
        if ok then
            name = Safe.String(n)
            quality = Safe.Number(q)
        end
    elseif type(_G.GetItemInfo) == "function" then
        local ok, n, _, q = pcall(_G.GetItemInfo, itemID)
        if ok then
            name = Safe.String(n)
            quality = Safe.Number(q)
        end
    end
    if name and name ~= "" then
        local qHex = QUALITY_HEX[quality or 1] or "|cffFFFFFF"
        return qHex .. name .. "|r"
    end
    return "|cffAAAAAAItem #" .. tostring(itemID) .. "|r"
end

local function ShowPinTooltip(btn)
    if not (GameTooltip and btn and btn._info and btn._cat) then
        return
    end
    local info = btn._info
    local st = CAT_STYLE[btn._cat] or CAT_STYLE.npc
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine(info.n or st.label, st.r, st.g, st.b)

    local sub = st.label
    if info.l and info.l > 0 then
        sub = sub .. " • Level " .. tostring(info.l)
    elseif info.r then
        sub = sub .. " • Repeatable"
    end
    local coordStr = (btn._rx and btn._ry) and string_format("%.1f, %.1f", btn._rx * 100, btn._ry * 100) or ""
    if coordStr ~= "" then
        GameTooltip:AddDoubleLine(sub, coordStr, 0.85, 0.82, 0.72, 0.72, 0.72, 0.72)
    else
        GameTooltip:AddLine(sub, 0.85, 0.82, 0.72)
    end

    local respawnStr = FormatRespawn(info.s)
    if respawnStr then
        GameTooltip:AddLine("Respawn: " .. respawnStr, 0.68, 0.86, 1.00)
    end

    local drops = info.d
    if type(drops) == "table" and #drops > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Notable Loot:", 1.00, 0.82, 0.00)
        local cap = math_min(#drops, 6)
        for i = 1, cap do
            local entry = drops[i]
            local iid = entry and entry[1]
            local ch = entry and entry[2]
            if iid then
                local itemStr = ResolveItemLine(iid)
                if ch and ch > 0 then
                    GameTooltip:AddDoubleLine("  " .. itemStr, string_format("%.1f%%", ch), 1, 1, 1, 0.78, 0.78, 0.78)
                else
                    GameTooltip:AddLine("  " .. itemStr, 1, 1, 1)
                end
            end
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to set waypoint", 0.55, 0.90, 0.55)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Pooled Pin Rendering (O(1) per-map lookup)
---------------------------------------------------------------------------

local function OnPinEnter(self)
    hoveredPin = self
    ShowPinTooltip(self)
end

local function OnPinLeave(self)
    if hoveredPin == self then
        hoveredPin = nil
    end
    if GameTooltip and GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function OnPinClick(self)
    if not (self._mapID and self._rx and self._ry) then
        return
    end
    if ns.GPS and ns.GPS.SetWaypoint then
        local name = (self._info and self._info.n) or "Rare"
        ns.GPS.SetWaypoint(self._mapID, self._rx, self._ry, name)
    end
end

local function AcquireRarePin(idx, parent)
    local btn = rarePool[idx]
    if btn then
        if btn:GetParent() ~= parent then
            btn:SetParent(parent)
        end
        return btn
    end
    btn = CreateFrame("Button", nil, parent)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")

    local outer = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    outer:SetAllPoints()
    outer:SetTexture(DISC_TEX)
    outer:SetVertexColor(0.06, 0.05, 0.04, 0.92)
    btn.outer = outer

    local rim = btn:CreateTexture(nil, "BORDER", nil, 1)
    rim:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    rim:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    rim:SetTexture(DISC_TEX)
    btn.rim = rim

    local inner = btn:CreateTexture(nil, "ARTWORK", nil, 0)
    inner:SetPoint("TOPLEFT", btn, "TOPLEFT", 2.5, -2.5)
    inner:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2.5, 2.5)
    inner:SetTexture(DISC_TEX)
    inner:SetVertexColor(0.10, 0.08, 0.07, 0.95)
    btn.inner = inner

    local ico = btn:CreateTexture(nil, "ARTWORK", nil, 2)
    ico:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn.ico = ico

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(DISC_TEX)
    hl:SetBlendMode("ADD")
    hl:SetVertexColor(1.0, 0.88, 0.45, 0.35)

    btn:SetScript("OnEnter", OnPinEnter)
    btn:SetScript("OnLeave", OnPinLeave)
    btn:SetScript("OnClick", OnPinClick)
    rarePool[idx] = btn
    return btn
end

function WM.HideRares()
    hoveredPin = nil
    for i = 1, #rarePool do
        rarePool[i]:Hide()
    end
end

function WM.DrawRares(parent, host, cw, ch, invScale)
    local RareData = ns.RareData
    local db = ns.GetDB and ns.GetDB()
    local w = db and db.world
    if not (RareData and w and parent and host and cw and ch and cw > 0 and ch > 0) then
        WM.HideRares()
        return
    end
    -- Show on zone maps only (keeps World/Continent views clean & fast).
    if not Geometry.IsZoneHost(host) then
        WM.HideRares()
        return
    end
    local showNpcs = w.showRares ~= false
    local showTreasures = w.showTreasures ~= false
    local showEvents = w.showEvents ~= false
    if not (showNpcs or showTreasures or showEvents) then
        WM.HideRares()
        return
    end
    local bucket = RareData.byMap and RareData.byMap[host]
    if not bucket then
        WM.HideRares()
        return
    end

    local userScale = Safe.Number(w.rarePinScale, 1.0) or 1.0
    if userScale < 0.6 then userScale = 0.6 elseif userScale > 2.0 then userScale = 2.0 end
    local sz = math_max(8, math_min(34, PIN_BASE_SIZE * userScale * (invScale or 1)))
    local icoSz = math_max(6, sz * 0.56)
    local lvl = ((parent.GetFrameLevel and parent:GetFrameLevel()) or 10) + 6
    local used = 0

    local function PlaceList(list, lookup, cat)
        if type(list) ~= "table" or #list == 0 then
            return
        end
        local st = CAT_STYLE[cat] or CAT_STYLE.npc
        for i = 1, #list do
            local entry = list[i]
            local eid = entry[1]
            local rx = entry[2]
            local ry = entry[3]
            local info = lookup and lookup[eid]
            if info and rx and ry and rx > 0 and ry > 0 then
                used = used + 1
                local btn = AcquireRarePin(used, parent)
                btn:SetSize(sz, sz)
                btn:SetFrameLevel(lvl)
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", parent, "TOPLEFT", rx * cw, -ry * ch)
                btn.rim:SetVertexColor(st.r, st.g, st.b, 0.95)
                btn.ico:SetSize(icoSz, icoSz)
                btn.ico:SetTexture(st.icon)
                if st.crop then
                    btn.ico:SetTexCoord(0.10, 0.90, 0.10, 0.90)
                else
                    btn.ico:SetTexCoord(0, 1, 0, 1)
                end
                btn._cat = cat
                btn._id = eid
                btn._info = info
                btn._mapID = host
                btn._rx = rx
                btn._ry = ry
                btn:Show()
            end
        end
    end

    if showNpcs then
        PlaceList(bucket.n, RareData.npcs, "npc")
    end
    if showTreasures then
        PlaceList(bucket.c, RareData.containers, "container")
    end
    if showEvents then
        PlaceList(bucket.e, RareData.events, "event")
    end

    for i = used + 1, #rarePool do
        rarePool[i]:Hide()
    end
end

---------------------------------------------------------------------------
-- Lightweight Combat-Safe Nearby Rare Alert (Forever 1.60.1)
---------------------------------------------------------------------------

local function EnsureToast()
    if toastFrame then
        return toastFrame
    end
    local tpl = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Button", "XiusMapsRareAlertToast", UIParent, tpl)
    f:SetSize(256, 48)
    f:SetPoint("TOP", UIParent, "TOP", 0, -148)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0.08, 0.06, 0.05, 0.93)
        f:SetBackdropBorderColor(0.78, 0.56, 1.00, 0.95)
    end

    local icoBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    icoBg:SetSize(30, 30)
    icoBg:SetPoint("LEFT", f, "LEFT", 10, 0)
    icoBg:SetTexture(DISC_TEX)
    icoBg:SetVertexColor(0.14, 0.11, 0.16, 0.95)
    f.icoBg = icoBg

    local ico = f:CreateTexture(nil, "ARTWORK", nil, 2)
    ico:SetSize(18, 18)
    ico:SetPoint("CENTER", icoBg, "CENTER", 0, 0)
    f.ico = ico

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", icoBg, "TOPRIGHT", 8, -1)
    title:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    title:SetJustifyH("LEFT")
    if title.SetWordWrap then title:SetWordWrap(false) end
    f.title = title

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    sub:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    sub:SetJustifyH("LEFT")
    sub:SetTextColor(0.82, 0.80, 0.72)
    if sub.SetWordWrap then sub:SetWordWrap(false) end
    f.sub = sub

    f:SetScript("OnClick", function(self, button)
        if button == "LeftButton" and self._mapID and self._rx and self._ry and ns.GPS and ns.GPS.SetWaypoint then
            ns.GPS.SetWaypoint(self._mapID, self._rx, self._ry, self._name or "Rare")
        end
        self:Hide()
    end)
    f:Hide()
    toastFrame = f
    return f
end

local function TriggerAlert(key, cat, name, subtitle, mapID, rx, ry)
    local db = ns.GetDB and ns.GetDB()
    if not (db and db.world and db.world.rareAlerts ~= false) then
        return
    end
    local now = GetTime and GetTime() or 0
    if seenAlertAt[key] and (now - seenAlertAt[key]) < ALERT_COOLDOWN then
        return
    end
    seenAlertAt[key] = now

    local f = EnsureToast()
    local st = CAT_STYLE[cat] or CAT_STYLE.npc
    if f.SetBackdropBorderColor then
        f:SetBackdropBorderColor(st.r, st.g, st.b, 0.95)
    end
    f.ico:SetTexture(st.icon)
    if st.crop then
        f.ico:SetTexCoord(0.10, 0.90, 0.10, 0.90)
    else
        f.ico:SetTexCoord(0, 1, 0, 1)
    end
    f.title:SetText(st.hex .. (name or st.label) .. "|r")
    f.sub:SetText(subtitle or st.label)
    f._name = name
    f._mapID = mapID
    f._rx = rx
    f._ry = ry
    f:Show()

    if PlaySound then
        local sid = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
        pcall(PlaySound, sid, "Master")
    end

    toastToken = toastToken + 1
    local myToken = toastToken
    if C_Timer and C_Timer.After then
        C_Timer.After(ALERT_DURATION, function()
            if toastToken == myToken and toastFrame then
                toastFrame:Hide()
            end
        end)
    end
end

local function FindEntityCoords(cat, eid, mapID)
    local RareData = ns.RareData
    local bucket = RareData and mapID and RareData.byMap and RareData.byMap[mapID]
    local list = bucket and (cat == "npc" and bucket.n or (cat == "container" and bucket.c or bucket.e))
    if type(list) == "table" then
        for i = 1, #list do
            if list[i][1] == eid then
                return list[i][2], list[i][3]
            end
        end
    end
    return nil, nil
end

local function CheckSecretDungeonRare(unitID)
    local RareData = ns.RareData
    if not (RareData and RareData.byInstance and IsInInstance and GetInstanceInfo) then
        return
    end
    local okIn, inInst = pcall(IsInInstance)
    if not (okIn and Safe.Flag(inInst)) then
        return
    end
    local okCls, cls = pcall(UnitClassification, unitID)
    cls = okCls and Safe.String(cls) or nil
    if cls ~= "rare" and cls ~= "rareelite" then
        return
    end
    local okDead, dead = pcall(UnitIsDead, unitID)
    if okDead and Safe.Flag(dead) then
        return
    end
    local okAtk, canAtk = pcall(UnitCanAttack, "player", unitID)
    if not (okAtk and Safe.Flag(canAtk)) then
        return
    end
    local okInst, instID = pcall(function() return select(8, GetInstanceInfo()) end)
    instID = okInst and Safe.Number(instID) or nil
    local candidates = instID and RareData.byInstance[instID]
    if not candidates or type(candidates) ~= "table" or #candidates == 0 then
        return
    end
    local okLvl, uLvl = pcall(UnitLevel, unitID)
    uLvl = okLvl and Safe.Number(uLvl) or nil
    local matched = nil
    for i = 1, #candidates do
        local c = candidates[i]
        if not uLvl or uLvl <= 0 or c[2] == 0 or c[2] == uLvl then
            matched = c
            break
        end
    end
    if not matched then
        matched = candidates[1]
    end
    local info = RareData.npcs and RareData.npcs[matched[1]]
    local name = (info and info.n) or "Dungeon Rare"
    local sub = "Dungeon Rare" .. (uLvl and uLvl > 0 and (" • Level " .. tostring(uLvl)) or "")
    TriggerAlert("inst:" .. tostring(instID) .. ":" .. tostring(matched[1]), "npc", name, sub, nil, nil, nil)
end

local function CheckUnit(unitID)
    local RareData = ns.RareData
    if not (RareData and unitID and UnitGUID) then
        return
    end
    local okG, guid = pcall(UnitGUID, unitID)
    if not okG or guid == nil then
        return
    end
    if Safe.IsSecret(guid) then
        CheckSecretDungeonRare(unitID)
        return
    end
    local guidStr = Safe.String(guid)
    if not guidStr then
        return
    end
    local unitType, _, _, _, _, entityStr = strsplit("-", guidStr)
    local eid = tonumber(entityStr)
    if not eid then
        return
    end
    if unitType == "Creature" or unitType == "Vehicle" then
        local info = RareData.npcs and RareData.npcs[eid]
        if not info then
            return
        end
        local okDead, dead = pcall(UnitIsDead, unitID)
        if okDead and Safe.Flag(dead) then
            return
        end
        local mapID = C_Map and C_Map.GetBestMapForUnit and Safe.Number(select(2, pcall(C_Map.GetBestMapForUnit, "player"))) or nil
        local rx, ry = FindEntityCoords("npc", eid, mapID)
        local okN, uName = pcall(UnitName, unitID)
        local name = (okN and Safe.String(uName)) or info.n or "Rare NPC"
        local sub = "Rare NPC" .. (info.l and (" • Level " .. tostring(info.l)) or "")
        if rx and ry then
            sub = sub .. string_format(" (%.1f, %.1f)", rx * 100, ry * 100)
        end
        TriggerAlert("npc:" .. tostring(eid), "npc", name, sub, mapID, rx, ry)
    elseif unitType == "GameObject" or unitType == "Object" then
        local info = RareData.containers and RareData.containers[eid]
        if not info then
            return
        end
        local mapID = C_Map and C_Map.GetBestMapForUnit and Safe.Number(select(2, pcall(C_Map.GetBestMapForUnit, "player"))) or nil
        local rx, ry = FindEntityCoords("container", eid, mapID)
        local name = info.n or "Treasure"
        local sub = "Nearby Treasure"
        if rx and ry then
            sub = sub .. string_format(" (%.1f, %.1f)", rx * 100, ry * 100)
        end
        TriggerAlert("cnt:" .. tostring(eid), "container", name, sub, mapID, rx, ry)
    end
end

local function CheckVignette(vignetteGUID)
    local vigAPI = _G.C_VignetteInfo
    if not (vigAPI and vigAPI.GetVignetteInfo and vignetteGUID) then
        return
    end
    local ok, vinfo = pcall(vigAPI.GetVignetteInfo, vignetteGUID)
    if not (ok and vinfo and type(vinfo) == "table" and not Safe.IsSecret(vinfo)) then
        return
    end
    local rawGUID = vinfo and vinfo.objectGUID or nil
    local objGUID = Safe.String(rawGUID)
    if not objGUID then
        return
    end
    local unitType, _, _, _, _, entityStr = strsplit("-", objGUID)
    local eid = tonumber(entityStr)
    local RareData = ns.RareData
    if not (eid and RareData) then
        return
    end
    local rawName = vinfo and vinfo.name or nil
    local mapID = C_Map and C_Map.GetBestMapForUnit and Safe.Number(select(2, pcall(C_Map.GetBestMapForUnit, "player"))) or nil
    if unitType == "Creature" or unitType == "Vehicle" then
        local info = RareData.npcs and RareData.npcs[eid]
        if info then
            local rx, ry = FindEntityCoords("npc", eid, mapID)
            local name = Safe.String(rawName) or info.n or "Rare NPC"
            local sub = "Rare NPC" .. (info.l and (" • Level " .. tostring(info.l)) or "")
            TriggerAlert("npc:" .. tostring(eid), "npc", name, sub, mapID, rx, ry)
        end
    elseif unitType == "GameObject" or unitType == "Object" then
        local info = RareData.containers and RareData.containers[eid]
        if info then
            local rx, ry = FindEntityCoords("container", eid, mapID)
            local name = Safe.String(rawName) or info.n or "Treasure"
            TriggerAlert("cnt:" .. tostring(eid), "container", name, "Nearby Treasure", mapID, rx, ry)
        end
    end
end

local alertFrame = CreateFrame("Frame")
alertFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
alertFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
alertFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
alertFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
pcall(alertFrame.RegisterEvent, alertFrame, "VIGNETTE_MINIMAP_UPDATED")
pcall(alertFrame.RegisterEvent, alertFrame, "PLAYER_SOFT_ENEMY_CHANGED")
pcall(alertFrame.RegisterEvent, alertFrame, "PLAYER_SOFT_INTERACT_CHANGED")
alertFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "GET_ITEM_INFO_RECEIVED" then
        if hoveredPin and hoveredPin:IsShown() and GameTooltip and GameTooltip:IsOwned(hoveredPin) then
            ShowPinTooltip(hoveredPin)
        end
        return
    end
    if event == "VIGNETTE_MINIMAP_UPDATED" then
        CheckVignette(arg1)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CheckUnit(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        CheckUnit("mouseover")
    elseif event == "PLAYER_SOFT_ENEMY_CHANGED" then
        CheckUnit("softenemy")
    elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
        CheckUnit("softinteract")
    end
end)
