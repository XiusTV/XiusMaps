--[[
    Xius Maps — Embedded WorldMapFrame Dungeon Maps, Corridor Routes, Boss Pins & Loot
    Opens built inside WorldMapFrame. Parchment maps only. ZERO player locator logic.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_max = math.max
local math_min = math.min
local math_log = math.log
local math_sqrt = math.sqrt
local string_lower = string.lower
local string_find = string.find
local string_char = string.char
local table_sort = table.sort
local unpack = unpack

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetInstanceInfo = GetInstanceInfo
local GetItemInfo = GetItemInfo
local C_Item = C_Item
local IsModifiedClick = IsModifiedClick
local HandleModifiedItemClick = HandleModifiedItemClick
local hooksecurefunc = hooksecurefunc
local securecallfunction = securecallfunction

local Safe = ns.Safe
local Dungeon = ns.Dungeon

local TOP_BAR_H = 28
local SIDE_W = 195
local LOOT_W = 240
local COLS, ROWS, TILE = 4, 3, 256
local MAP_W, MAP_H = 1002, 668
local FAN_COLS, FAN_ROWS = 3, 2
local ICON_ROOT = (ns.Data and ns.Data.ICON_ROOT) or "Interface\\AddOns\\XiusMaps\\Textures\\Icons\\"
local OCTAGON_TEX = ICON_ROOT .. "badge_octagon.tga"
local CIRCLE_TEX = ICON_ROOT .. "badge_circle.tga"
local RING_HL_TEX = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"

local hostFrame
local hookedWorldMap = false
local holdWorldMap = false
local autoOpenQueued = false
local CurrentDungeonID
local PlayerHyjalRaid
local NormalizePlace
local DungeonIDByZoneNames
local refs = {
    floorBtns = {},
    tilePool = {},
    miniPool = {},
    pinPool = {},
    floorArrowPool = {},
    linePool = {},
    listRows = {},
    bossRows = {},
    lootRows = {},
}
local state = {
    instanceID = nil,
    seenDungeon = nil,
    floorIndex = 1,
    bossIndex = nil,
    badgeByEncIdx = {},
    search = "",
    showSidebar = false,
    showLoot = false,
    zoom = 1.0,
    panX = 0,
    panY = 0,
    canvasScale = 1,
    canvasW = MAP_W,
    canvasH = MAP_H,
    viewW = 640,
    viewH = 480,
    dragging = false,
    switching = false,
}

---------------------------------------------------------------------------
-- Parchment Floor Art & Coordinate Projection
---------------------------------------------------------------------------

local function GetArtEntry(instanceID)
    local fa = ns.FloorArtData and ns.FloorArtData[instanceID]
    if fa and fa.floors and #fa.floors > 0 then
        return fa, false
    end
    local fan = ns.FanArtData and ns.FanArtData[instanceID]
    if fan and fan.floors and #fan.floors > 0 then
        return fan, true
    end
    return nil, false
end

local function BuildFloorFrame(floor, mapMeta)
    if not floor then
        return nil
    end
    if floor.minimap then
        local north, south = floor.north, floor.south
        local west, east = floor.west, floor.east
        return {
            minimap = floor.minimap,
            cols = 0,
            rows = 0,
            w = MAP_W,
            h = MAP_H,
            isFan = false,
            toUV = function(x, y)
                return (west - y) / (west - east), (north - x) / (north - south)
            end,
        }
    end
    if floor.warp then
        local isFan = floor.size ~= nil
        local W = isFan and floor.size[1] or MAP_W
        local H = isFan and floor.size[2] or MAP_H
        local a, b, c, d, e, f = unpack(floor.warp)
        local pts, wts = floor.points, floor.weights
        local function toUV(x, y)
            local u = a * x + b * y + c
            local v = d * x + e * y + f
            if pts and wts then
                for i = 1, #pts, 2 do
                    local dx, dy = x - pts[i], y - pts[i + 1]
                    local r2 = dx * dx + dy * dy
                    if r2 > 0 then
                        local k = 0.5 * r2 * math_log(r2)
                        u = u + wts[i] * k
                        v = v + wts[i + 1] * k
                    end
                end
            end
            return u / W, v / H
        end
        return {
            tiles = floor.tiles,
            cols = isFan and FAN_COLS or COLS,
            rows = isFan and FAN_ROWS or ROWS,
            w = W,
            h = H,
            isFan = isFan,
            toUV = toUV,
        }
    end

    if mapMeta and mapMeta.w2p then
        local t = mapMeta.w2p
        local function toPlan(u, v)
            local x = floor.north - v * (floor.north - floor.south)
            local y = floor.west - u * (floor.west - floor.east)
            return t[1] * x + t[2] * y + t[3], t[4] * x + t[5] * y + t[6]
        end
        local x1, y1 = toPlan(0, 0)
        local x2, y2 = toPlan(1, 1)
        if x2 ~= x1 and y2 ~= y1 then
            return {
                tiles = floor.tiles,
                cols = COLS,
                rows = ROWS,
                w = MAP_W,
                h = MAP_H,
                isFan = false,
                toUV = function(x, y)
                    return (x - x1) / (x2 - x1), (y - y1) / (y2 - y1)
                end,
            }
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Instance List & Layout Helpers
---------------------------------------------------------------------------

local function SortedInstances()
    local dList, rList = {}, {}
    local data = ns.DungeonData or {}
    local ent = ns.DungeonEntrances or {}
    local q = string_lower(state.search or "")
    for id, meta in pairs(data) do
        if GetArtEntry(id) then
            local name = meta.name or ("Instance " .. id)
            if q == "" or string_find(string_lower(name), q, 1, true) then
                local e = ent[id]
                local row = { id = id, name = name, lo = e and e.lo or 0, hi = e and e.hi or 0, raid = e and e.raid or false }
                if row.raid then
                    rList[#rList + 1] = row
                else
                    dList[#dList + 1] = row
                end
            end
        end
    end
    local function cmp(a, b)
        if a.lo ~= b.lo then
            return a.lo < b.lo
        end
        return a.name < b.name
    end
    table_sort(dList, cmp)
    table_sort(rList, cmp)
    return dList, rList
end

local function ResetView()
    state.zoom = 1.0
    state.panX = 0
    state.panY = 0
end

local function OverlayScale()
    local scale = state.canvasScale
    if not scale or scale < 0.12 then
        scale = refs.canvas and refs.canvas.GetScale and Safe.Number(refs.canvas:GetScale(), 1) or 1
    end
    if not scale or scale < 0.12 then
        return 0.12
    end
    return scale
end

local function OverlayPoint(u, v)
    local cw = state.canvasW or MAP_W
    local ch = state.canvasH or MAP_H
    local vw = state.viewW or 640
    local vh = state.viewH or 480
    local scale = OverlayScale()
    local px = vw * 0.5 + state.panX + (u * cw - cw * 0.5) * scale
    local py = vh * 0.5 - state.panY + (v * ch - ch * 0.5) * scale
    return px, py
end

local function PlaceOverlay(frame, u, v)
    if not frame or not u or not v or not refs.pinLayer then
        return
    end
    local px, py = OverlayPoint(u, v)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", refs.pinLayer, "TOPLEFT", px, -py)
end

local function RefreshOverlayScale()
    local inv = 1 / OverlayScale()
    for i = 1, #refs.pinPool do
        local pin = refs.pinPool[i]
        if pin and pin:IsShown() and pin._u then
            PlaceOverlay(pin, pin._u, pin._v)
        end
    end
    for i = 1, #refs.floorArrowPool do
        local arrow = refs.floorArrowPool[i]
        if arrow and arrow:IsShown() and arrow._u then
            PlaceOverlay(arrow, arrow._u, arrow._v)
        end
    end
    for i = 1, #refs.linePool do
        local ln = refs.linePool[i]
        if ln and ln._baseThickness and ln.SetThickness then
            ln:SetThickness(ln._baseThickness * inv)
        end
    end
end

local function ApplyCanvasTransform()
    if not (refs.canvas and refs.viewport) then
        return
    end
    local vw = Safe.Width(refs.viewport, state.viewW or 640)
    local vh = Safe.Height(refs.viewport, state.viewH or 480)
    local cw = state.canvasW or Safe.Width(refs.canvas, MAP_W)
    local ch = state.canvasH or Safe.Height(refs.canvas, MAP_H)
    if not vw or vw < 1 then vw = state.viewW or 640 end
    if not vh or vh < 1 then vh = state.viewH or 480 end
    if not cw or cw < 1 then cw = state.canvasW or MAP_W end
    if not ch or ch < 1 then ch = state.canvasH or MAP_H end
    state.viewW, state.viewH = vw, vh
    state.canvasW, state.canvasH = cw, ch
    local fitScale = math_min(vw / math_max(1, cw), vh / math_max(1, ch))
    local scale = fitScale * state.zoom
    state.canvasScale = scale
    refs.canvas:SetScale(scale)

    local drawW = cw * scale
    local drawH = ch * scale
    local maxX = math_max(0, (drawW - vw) / 2)
    local maxY = math_max(0, (drawH - vh) / 2)
    state.panX = math_max(-maxX, math_min(maxX, state.panX))
    state.panY = math_max(-maxY, math_min(maxY, state.panY))
    refs.canvas:ClearAllPoints()
    refs.canvas:SetPoint("CENTER", refs.viewport, "CENTER", state.panX / math_max(0.01, scale), state.panY / math_max(0.01, scale))
    RefreshOverlayScale()
end

local function UpdatePanelLayout()
    if not (hostFrame and refs.viewport) then
        return
    end
    if refs.sidebar then
        refs.sidebar:SetShown(state.showSidebar)
    end
    if refs.lootPanel then
        refs.lootPanel:Hide()
    end
    local leftOff = state.showSidebar and SIDE_W or 0
    local rightOff = 0
    refs.viewport:ClearAllPoints()
    refs.viewport:SetPoint("TOPLEFT", hostFrame, "TOPLEFT", leftOff, -TOP_BAR_H)
    refs.viewport:SetPoint("BOTTOMRIGHT", hostFrame, "BOTTOMRIGHT", rightOff, 0)
    ApplyCanvasTransform()
end

---------------------------------------------------------------------------
-- Item Info Helper & Quality Color
---------------------------------------------------------------------------

local function QueryItem(itemID)
    local name, link, quality, icon
    if C_Item and C_Item.GetItemInfo then
        local ok, n, l, q, _, _, _, _, _, _, tx = pcall(C_Item.GetItemInfo, itemID)
        if ok then
            name, link, quality, icon = Safe.String(n), Safe.String(l), Safe.Number(q, 1), tx
        end
    elseif GetItemInfo then
        local ok, n, l, q, _, _, _, _, _, _, tx = pcall(GetItemInfo, itemID)
        if ok then
            name, link, quality, icon = Safe.String(n), Safe.String(l), Safe.Number(q, 1), tx
        end
    end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return name, link, quality or 1, icon
end

local function QualityRGB(q)
    if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
        local c = ITEM_QUALITY_COLORS[q]
        return c.r or 1, c.g or 1, c.b or 1
    end
    return 1, 1, 1
end

---------------------------------------------------------------------------
-- Recycling & Rendering
---------------------------------------------------------------------------

local function HideAll(list)
    for _, obj in pairs(list) do
        obj:Hide()
    end
end

local function AcquireRow(pool, parent, h, onClick)
    for i = 1, #pool do
        if not pool[i]:IsShown() then
            return pool[i]
        end
    end
    local btn = CreateFrame("Button", nil, parent)
    btn:SetHeight(h)
    btn:RegisterForClicks("LeftButtonUp")
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(1, 0.82, 0.25, 0.16)
    local sel = btn:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints(btn)
    sel:SetColorTexture(0.9, 0.65, 0.12, 0.24)
    sel:Hide()
    btn.sel = sel
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", btn, "LEFT", 6, 0)
    text:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    text:SetJustifyH("LEFT")
    btn.text = text
    btn:SetScript("OnClick", onClick)
    pool[#pool + 1] = btn
    return btn
end

local function RenderLootList()
    -- Boss loot is not shown on dungeon maps.
    return
end


local function RenderBossList()
    if not refs.bossContent then
        if ns.WorldMap and ns.WorldMap.RefreshQuestPane then
            ns.WorldMap.RefreshQuestPane()
        end
        return
    end
    HideAll(refs.bossRows)
    local enc = ns.DungeonEncounters and ns.DungeonEncounters[state.instanceID]
    local list = enc and enc.list or {}
    local badgeMap = state.badgeByEncIdx or {}
    if not state.bossIndex and #list > 0 then
        state.bossIndex = 1
    end
    local y = 0
    for i = 1, #list do
        local b = list[i]
        local row = AcquireRow(refs.bossRows, refs.bossContent, 20, function(self)
            state.bossIndex = self._idx
            RenderBossList()
            RenderLootList()
        end)
        row._idx = i
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", refs.bossContent, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", refs.bossContent, "TOPRIGHT", 0, -y)
        local bInfo = badgeMap[i]
        local prefix
        if bInfo and bInfo.badge then
            prefix = bInfo.optional
                and ("|cff88D8FF" .. bInfo.badge .. ".|r ")
                or ("|cffFFD100" .. bInfo.badge .. ".|r ")
        else
            prefix = b.rare and "|cff9ec5ff[Rare]|r " or ""
        end
        row.text:SetText(prefix .. (b.name or "Boss"))
        row.sel:SetShown(state.bossIndex == i)
        row:Show()
        y = y + 20
    end
    refs.bossContent:SetHeight(math_max(20, y))
    RenderLootList()
end

local function GradientRGB(t)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    if t < 0.5 then
        local f = t * 2
        return 0.28 + (1.0 - 0.28) * f, 0.92 + (0.84 - 0.92) * f, 0.45 + (0.18 - 0.45) * f
    else
        local f = (t - 0.5) * 2
        return 1.0, 0.84 + (0.42 - 0.84) * f, 0.18 + (0.20 - 0.18) * f
    end
end

local function DrawLineSeg(lineIdx, x1, y1, x2, y2, thickness, r, g, b, a, subLevel)
    lineIdx = lineIdx + 1
    local ln = refs.linePool[lineIdx]
    if not ln then
        ln = refs.canvas:CreateLine(nil, "OVERLAY", nil, subLevel)
        refs.linePool[lineIdx] = ln
    else
        ln:SetDrawLayer("OVERLAY", subLevel)
    end
    ln._baseThickness = thickness
    ln:SetThickness(thickness / OverlayScale())
    ln:SetColorTexture(r, g, b, a)
    ln:SetStartPoint("TOPLEFT", refs.canvas, x1, -y1)
    ln:SetEndPoint("TOPLEFT", refs.canvas, x2, -y2)
    ln:Show()
    return lineIdx
end

local function DrawParchmentRoutes(id, cw, ch)
    local byFloor = ns.ParchmentRoutes and ns.ParchmentRoutes[id]
    local list = byFloor and byFloor[state.floorIndex]
    if not list or #list == 0 then
        return 0
    end
    local lineIdx = 0
    for _, p in ipairs(list) do
        local pts = p.pts
        local n = pts and #pts or 0
        if n >= 4 then
            if p.kind == "side" then
                local inv = 1 / OverlayScale()
                local dashLen, gapLen = 16.0 * inv, 10.0 * inv
                local cycle = dashLen + gapLen
                local acc = 0
                for k = 3, n - 1, 2 do
                    local ax, ay = pts[k - 2] * cw, pts[k - 1] * ch
                    local bx, by = pts[k] * cw, pts[k + 1] * ch
                    local dx, dy = bx - ax, by - ay
                    local segLen = math_sqrt(dx * dx + dy * dy)
                    if segLen >= 0.5 then
                        local pos = 0
                        local steps = 0
                        while pos < segLen and steps < 80 do
                            steps = steps + 1
                            local phase = acc % cycle
                            local take = segLen - pos
                            if phase < dashLen then
                                local rem = dashLen - phase
                                if take > rem then take = rem end
                                if take < 0.25 then take = 0.25 end
                                local t0 = pos / segLen
                                local t1 = math_min(1, (pos + take) / segLen)
                                local x0, y0 = ax + dx * t0, ay + dy * t0
                                local x1, y1 = ax + dx * t1, ay + dy * t1
                                lineIdx = DrawLineSeg(lineIdx, x0, y0, x1, y1, 4.6, 0.05, 0.04, 0.03, 0.92, 0)
                                lineIdx = DrawLineSeg(lineIdx, x0, y0, x1, y1, 2.8, 0.78, 0.88, 1.0, 1, 1)
                            else
                                local rem = cycle - phase
                                if take > rem then take = rem end
                                if take < 0.25 then take = 0.25 end
                            end
                            pos = pos + take
                            acc = acc + take
                        end
                    end
                end
            else
                local total = 0
                local cum = { 0 }
                local numPts = n / 2
                for i = 2, numPts do
                    local ax, ay = pts[2 * i - 3] * cw, pts[2 * i - 2] * ch
                    local bx, by = pts[2 * i - 1] * cw, pts[2 * i] * ch
                    local d = math_sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
                    total = total + d
                    cum[i] = total
                end
                local t0 = p.t0 or 0
                local t1 = p.t1 or 1
                local invTotal = (total > 0) and (1 / total) or 0
                for i = 2, numPts do
                    local ax, ay = pts[2 * i - 3] * cw, pts[2 * i - 2] * ch
                    local bx, by = pts[2 * i - 1] * cw, pts[2 * i] * ch
                    if (bx - ax) * (bx - ax) + (by - ay) * (by - ay) >= 0.25 then
                        local s = ((cum[i - 1] + cum[i]) * 0.5) * invTotal
                        local r, g, b = GradientRGB(t0 + s * (t1 - t0))
                        lineIdx = DrawLineSeg(lineIdx, ax, ay, bx, by, 5.6, 0.05, 0.04, 0.03, 0.94, 0)
                        lineIdx = DrawLineSeg(lineIdx, ax, ay, bx, by, 3.4, r, g, b, 1, 1)
                    end
                end
            end
        end
    end
    return lineIdx
end

local function DrawRoutes(id, frame, cw, ch, numFloors)
    if not refs.canvas.CreateLine then
        return
    end
    DrawParchmentRoutes(id, cw, ch)
end

local function ResolveBossPin(id, isFan, b, frame)
    local paintedPins = (not isFan) and ns.FloorArtBosses and ns.FloorArtBosses[id]
    local pin = paintedPins and b.id and paintedPins[b.id]
    if pin and pin[2] and pin[3] then
        if pin[1] == state.floorIndex then
            return pin[2] / MAP_W, pin[3] / MAP_H, true
        end
        return nil, nil, false
    end

    local onFloor = false
    local forcedFloors = isFan and (ns.FanArtBossFloors and ns.FanArtBossFloors[id])
        or (ns.BossFloors and ns.BossFloors[id])
    local forced = forcedFloors and b.id and forcedFloors[b.id]
    if pin and pin[1] then
        onFloor = (pin[1] == state.floorIndex)
    elseif forced then
        onFloor = (forced == state.floorIndex)
    elseif b.levels and #b.levels > 0 then
        for _, lv in ipairs(b.levels) do
            if lv == state.floorIndex then
                onFloor = true
                break
            end
        end
    else
        onFloor = (state.floorIndex == 1)
    end
    if not (onFloor and b.x and b.y) then
        return nil, nil, false
    end
    local u, v = frame.toUV(b.x, b.y)
    if u and v and u >= 0 and u <= 1 and v >= 0 and v <= 1 then
        return u, v, false
    end
    return nil, nil, false
end

local function BuildBadgeList(id, isFanArt, frame)
    local entries = {}
    local byEncIdx = {}
    local usedEnc = {}
    local enc = ns.DungeonEncounters and ns.DungeonEncounters[id]
    local encList = (enc and enc.list) or {}
    local nameToIdx = {}
    for i = 1, #encList do
        local nm = encList[i].name
        if nm and nm ~= "" then
            nameToIdx[string_lower(nm)] = i
        end
    end

    local function matchEnc(rawName)
        if not rawName or rawName == "" then
            return nil
        end
        local low = string_lower(rawName)
        if nameToIdx[low] then
            return nameToIdx[low]
        end
        for nm, idx in pairs(nameToIdx) do
            if string_find(low, nm, 1, true) or string_find(nm, low, 1, true) then
                return idx
            end
        end
        return nil
    end

    local stops = ns.ParchmentStops and ns.ParchmentStops[id]
    local mainNum, optIdx = 0, 0
    if stops and #stops > 0 then
        local prevWing = nil
        for i = 1, #stops do
            local s = stops[i]
            local w = s.wing or 1
            if w ~= prevWing then
                prevWing = w
                mainNum, optIdx = 0, 0
            end
            local isOpt = (s.kind ~= "boss")
            local badge
            if not isOpt then
                mainNum = mainNum + 1
                optIdx = 0
                badge = tostring(mainNum)
            else
                optIdx = optIdx + 1
                local letter = string_char(96 + ((optIdx - 1) % 26) + 1)
                badge = tostring(mainNum) .. letter
            end
            local encIdx = matchEnc(s.name)
            if encIdx then
                usedEnc[encIdx] = true
                if not byEncIdx[encIdx] then
                    byEncIdx[encIdx] = { badge = badge, optional = isOpt, kind = s.kind }
                end
            end
            entries[#entries + 1] = {
                badge = badge,
                optional = isOpt,
                kind = s.kind or (isOpt and "optional" or "boss"),
                name = s.name or (encIdx and encList[encIdx].name) or "Boss",
                floor = s.floor or 1,
                u = s.x,
                v = s.y,
                encIdx = encIdx,
                boss = encIdx and encList[encIdx] or nil,
            }
        end
    end

    -- Append unmatched encounters (or full list if no ParchmentStops exist for this instance)
    for i = 1, #encList do
        if not usedEnc[i] then
            local b = encList[i]
            local isOpt = b.rare and true or false
            local badge
            if not isOpt then
                mainNum = mainNum + 1
                optIdx = 0
                badge = tostring(mainNum)
            else
                optIdx = optIdx + 1
                local letter = string_char(96 + ((optIdx - 1) % 26) + 1)
                badge = tostring(mainNum) .. letter
            end
            byEncIdx[i] = { badge = badge, optional = isOpt, kind = isOpt and "rare" or "boss" }
            local u, v = nil, nil
            if frame then
                u, v = ResolveBossPin(id, isFanArt, b, frame)
            end
            if u and v then
                entries[#entries + 1] = {
                    badge = badge,
                    optional = isOpt,
                    kind = isOpt and "rare" or "boss",
                    name = b.name or "Boss",
                    floor = state.floorIndex,
                    u = u,
                    v = v,
                    encIdx = i,
                    boss = b,
                }
            end
        end
    end

    return entries, byEncIdx
end

local function SetPinVisual(pin, active)
    local base = pin._optional and 30 or 36
    local sz = active and (base + 4) or base
    pin:SetSize(sz, sz)
    if pin.SetScale then
        pin:SetScale(1)
    end
    local len = #(pin._badge or "")
    local fontSize = (len >= 3) and 13 or ((len == 2) and 15 or 17)
    local fontPath = pin.label:GetFont() or STANDARD_TEXT_FONT
    if fontPath then
        pin.label:SetFont(fontPath, fontSize, "OUTLINE")
    end
end

local function CreateDropdownButton(parent, width, height)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width or 140, height or 20)
    btn:RegisterForClicks("LeftButtonUp")

    local fill = btn:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints(btn)
    fill:SetColorTexture(0.08, 0.06, 0.04, 0.95)
    btn._fill = fill

    local edges = {}
    for _, spec in ipairs({
        { "TOPLEFT", "TOPRIGHT", true },
        { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false },
        { "TOPRIGHT", "BOTTOMRIGHT", false },
    }) do
        local ln = btn:CreateTexture(nil, "BORDER")
        ln:SetPoint(spec[1], btn, spec[1], 0, 0)
        ln:SetPoint(spec[2], btn, spec[2], 0, 0)
        if spec[3] then ln:SetHeight(1) else ln:SetWidth(1) end
        ln:SetColorTexture(0.68, 0.54, 0.26, 0.90)
        edges[#edges + 1] = ln
    end
    btn._edges = edges

    local caption = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    caption:SetPoint("LEFT", btn, "LEFT", 7, 0)
    caption:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
    caption:SetJustifyH("LEFT")
    caption:SetWordWrap(false)
    caption:SetTextColor(0.98, 0.90, 0.72)
    btn.caption = caption

    local arrow = btn:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(16, 16)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    btn.arrow = arrow

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(arrow)
    hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
    hl:SetBlendMode("ADD")

    btn:SetScript("OnEnter", function(self)
        self._fill:SetColorTexture(0.15, 0.11, 0.06, 0.98)
        for i = 1, #self._edges do
            self._edges[i]:SetColorTexture(0.95, 0.78, 0.35, 1.0)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self._fill:SetColorTexture(0.08, 0.06, 0.04, 0.95)
        for i = 1, #self._edges do
            self._edges[i]:SetColorTexture(0.68, 0.54, 0.26, 0.90)
        end
        self.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    end)
    btn:SetScript("OnMouseDown", function(self)
        self.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
    end)
    btn:SetScript("OnMouseUp", function(self)
        self.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    end)

    btn.SetLabel = function(self, txt)
        self.caption:SetText(txt or "")
    end

    return btn
end

local RenderMap

local ARROW_TEX = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up"

local function PathEnds(pts)
    local n = pts and #pts or 0
    if n < 4 then
        return nil
    end
    return pts[1], pts[2], pts[n - 1], pts[n]
end

local function FloorHasMain(list)
    if not list then
        return false
    end
    for i = 1, #list do
        if list[i].kind == "main" then
            return true
        end
    end
    return false
end

local function FirstSidePath(list)
    if not list then
        return nil
    end
    for i = 1, #list do
        local p = list[i]
        if p.kind == "side" and p.pts and #p.pts >= 4 then
            return p
        end
    end
    return nil
end

local function LastSidePath(list)
    if not list then
        return nil
    end
    local found = nil
    for i = 1, #list do
        local p = list[i]
        if p.kind == "side" and p.pts and #p.pts >= 4 then
            found = p
        end
    end
    return found
end

local function AddFloorLink(links, seen, floor, u, v, dest)
    if not (floor and dest and u and v) or floor == dest then
        return
    end
    -- Deduplicate same-floor/same-destination transitions within proximity
    -- (e.g. round-trip stairs whose entry and exit points sit a few pixels apart).
    for i = 1, #links do
        local ex = links[i]
        if ex.floor == floor and ex.to == dest then
            local du = ex.u - u
            local dv = ex.v - v
            if (du * du + dv * dv) < (0.035 * 0.035) then
                return
            end
        end
    end
    local key = floor .. ":" .. dest .. ":" .. math.floor(u * 400 + 0.5) .. ":" .. math.floor(v * 400 + 0.5)
    if seen[key] then
        return
    end
    seen[key] = true
    links[#links + 1] = {
        floor = floor,
        u = u,
        v = v,
        to = dest,
        down = dest > floor,
    }
end

local function CollectFloorLinks(id)
    local byFloor = ns.ParchmentRoutes and ns.ParchmentRoutes[id]
    local links, seen = {}, {}
    if not byFloor then
        return links
    end

    local mains = {}
    local floors = {}
    for floor, list in pairs(byFloor) do
        floors[#floors + 1] = floor
        if list then
            for i = 1, #list do
                local p = list[i]
                if p.kind == "main" and p.pts and #p.pts >= 4 then
                    local su, sv, eu, ev = PathEnds(p.pts)
                    mains[#mains + 1] = {
                        floor = floor,
                        t0 = p.t0 or 0,
                        t1 = p.t1 or 1,
                        su = su,
                        sv = sv,
                        eu = eu,
                        ev = ev,
                    }
                end
            end
        end
    end

    for i = 1, #mains do
        local a = mains[i]
        for j = 1, #mains do
            local b = mains[j]
            if a ~= b and a.floor ~= b.floor and math.abs(b.t0 - a.t1) < 0.0002 then
                AddFloorLink(links, seen, a.floor, a.eu, a.ev, b.floor)
                AddFloorLink(links, seen, b.floor, b.su, b.sv, a.floor)
            end
        end
    end

    table_sort(floors)
    for i = 1, #floors do
        local floor = floors[i]
        local list = byFloor[floor]
        if list and not FloorHasMain(list) then
            local side = FirstSidePath(list)
            if side then
                local host = nil
                for step = 1, #floors do
                    local prev = floor - step
                    local nxt = floor + step
                    if prev >= 1 and byFloor[prev] and FloorHasMain(byFloor[prev]) and LastSidePath(byFloor[prev]) then
                        host = prev
                        break
                    end
                    if byFloor[nxt] and FloorHasMain(byFloor[nxt]) and LastSidePath(byFloor[nxt]) then
                        host = nxt
                        break
                    end
                end
                if host then
                    local hostSide = LastSidePath(byFloor[host])
                    if hostSide and hostSide.pts and side and side.pts then
                        local _, _, eu, ev = PathEnds(hostSide.pts)
                        local su, sv = PathEnds(side.pts)
                        AddFloorLink(links, seen, host, eu, ev, floor)
                        AddFloorLink(links, seen, floor, su, sv, host)
                    end
                end
            end
        end
    end

    return links
end

local function FloorArrowName(art, idx)
    return (art and art.names and art.names[idx]) or ("Floor " .. idx)
end

local function DrawFloorArrows(id, art, cw, ch)
    if not (art and art.floors and #art.floors > 1) then
        return
    end
    local links = CollectFloorLinks(id)
    local baseLvl = (refs.pinLayer or refs.canvas):GetFrameLevel() + 6
    local aIdx = 0
    local placed = {}
    for i = 1, #links do
        local link = links[i]
        if link.floor == state.floorIndex and link.u and link.v
            and link.u >= 0 and link.u <= 1 and link.v >= 0 and link.v <= 1 then
            aIdx = aIdx + 1
            local u, v = link.u, link.v
            for _ = 1, 4 do
                local clash = false
                for p = 1, #placed do
                    local du = (placed[p][1] - u) * (cw or 1002)
                    local dv = (placed[p][2] - v) * (ch or 668)
                    if du * du + dv * dv < 28 * 28 then
                        clash = true
                        break
                    end
                end
                if not clash then
                    break
                end
                u = u + 0.028
            end
            placed[#placed + 1] = { u, v }
            local btn = refs.floorArrowPool[aIdx]
            if not btn then
                btn = CreateFrame("Button", nil, refs.pinLayer or refs.canvas)
                btn:SetSize(34, 34)
                btn:EnableMouse(true)
                btn:RegisterForClicks("LeftButtonUp")
                local back = btn:CreateTexture(nil, "BACKGROUND")
                back:SetAllPoints(btn)
                back:SetTexture(CIRCLE_TEX)
                back:SetVertexColor(0.07, 0.05, 0.03, 0.94)
                btn.back = back
                local rim = btn:CreateTexture(nil, "BORDER")
                rim:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 1)
                rim:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, -1)
                rim:SetTexture(CIRCLE_TEX)
                rim:SetVertexColor(0.86, 0.68, 0.28, 0.95)
                btn.rim = rim
                local icon = btn:CreateTexture(nil, "ARTWORK")
                icon:SetSize(22, 22)
                icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
                btn.icon = icon
                local hl = btn:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints(btn)
                hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
                hl:SetBlendMode("ADD")
                btn:SetScript("OnClick", function(self)
                    if not self._to then
                        return
                    end
                    state.floorIndex = self._to
                    if refs.floorMenu then
                        refs.floorMenu:Hide()
                    end
                    ResetView()
                    RenderMap(false)
                end)
                btn:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    local dest = FloorArrowName(self._art, self._to)
                    if self._down then
                        GameTooltip:SetText("Down to " .. dest, 1.0, 0.82, 0.25)
                    else
                        GameTooltip:SetText("Up to " .. dest, 1.0, 0.82, 0.25)
                    end
                    GameTooltip:AddLine("Click to open this floor", 0.85, 0.85, 0.85)
                    GameTooltip:Show()
                end)
                btn:SetScript("OnLeave", function()
                    GameTooltip:Hide()
                end)
                refs.floorArrowPool[aIdx] = btn
            end
            btn._to = link.to
            btn._down = link.down
            btn._art = art
            btn._u = u
            btn._v = v
            btn.icon:SetTexture(ARROW_TEX)
            if link.down then
                btn.icon:SetTexCoord(0, 1, 0, 1)
            else
                btn.icon:SetTexCoord(0, 1, 1, 0)
            end
            PlaceOverlay(btn, u, v)
            btn:SetFrameLevel(baseLvl)
            btn:Show()
        end
    end
end

RenderMap = function(resetViewFlag)
    HideAll(refs.tilePool)
    HideAll(refs.miniPool)
    HideAll(refs.pinPool)
    HideAll(refs.floorArrowPool)
    HideAll(refs.linePool)
    HideAll(refs.floorBtns)

    local id = state.instanceID
    if not id then
        return
    end
    local meta = ns.DungeonData and ns.DungeonData[id]
    local art, isFanArt = GetArtEntry(id)
    if not art then
        return
    end
    if state.floorIndex < 1 or state.floorIndex > #art.floors then
        state.floorIndex = 1
    end
    local floor = art.floors[state.floorIndex]
    local frame = BuildFloorFrame(floor, meta)
    if not frame then
        return
    end

    if refs.dungeonsBtn then
        local name = (meta and meta.name) or "Dungeons"
        if #name > 20 then
            name = name:sub(1, 18) .. ".."
        end
        refs.dungeonsBtn:SetLabel(name)
    end

    -- Floor selector dropdown (only for multi-floor dungeons)
    if refs.floorMenu then
        refs.floorMenu:Hide()
    end
    if #art.floors > 1 and refs.floorDropBtn then
        local metaLower = meta and meta.name and meta.name:lower() or ""
        local function floorLabel(idx)
            local lbl = (art.names and art.names[idx]) or ("Floor " .. idx)
            if metaLower ~= "" and lbl:lower():find(metaLower, 1, true) then
                return "Floor " .. idx
            end
            return lbl
        end
        local curLabel = floorLabel(state.floorIndex)
        if #curLabel > 18 then
            curLabel = curLabel:sub(1, 16) .. ".."
        end
        refs.floorDropBtn:SetLabel(curLabel)
        refs.floorDropBtn:Show()
        refs.floorDropBtn._labels = {}
        for i = 1, #art.floors do
            refs.floorDropBtn._labels[i] = floorLabel(i)
        end
    elseif refs.floorDropBtn then
        refs.floorDropBtn:Hide()
    end

    -- Parchment tiles
    local cw, ch = frame.w, frame.h
    state.canvasW, state.canvasH = cw, ch
    refs.canvas:SetSize(cw, ch)
    local stepW = frame.isFan and (cw / frame.cols) or (cw * TILE / MAP_W)
    local stepH = frame.isFan and (ch / frame.rows) or (ch * TILE / MAP_H)
    if frame.minimap then
        for i = 1, #frame.minimap do
            local piece = frame.minimap[i]
            local tex = refs.miniPool[i]
            if not tex then
                tex = refs.canvas:CreateTexture(nil, "ARTWORK", nil, 0)
                refs.miniPool[i] = tex
            end
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", refs.canvas, "TOPLEFT", piece[2], -piece[3])
            tex:SetSize(piece[4], piece[5])
            tex:SetTexCoord(piece[6], piece[7], piece[8], piece[9], piece[10], piece[11], piece[12], piece[13])
            tex:SetTexture(piece[1])
            tex:Show()
        end
    end
    for r = 0, frame.rows - 1 do
        for c = 0, frame.cols - 1 do
            local idx = r * frame.cols + c + 1
            local tex = refs.tilePool[idx]
            if not tex then
                tex = refs.canvas:CreateTexture(nil, "ARTWORK", nil, 0)
                refs.tilePool[idx] = tex
            end
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", refs.canvas, "TOPLEFT", c * stepW, -r * stepH)
            tex:SetSize(stepW + 0.5, stepH + 0.5)
            tex:SetTexCoord(0, 1, 0, 1)
            tex:SetTexture(frame.tiles[idx])
            tex:Show()
        end
    end

    local db = ns.GetDB().dungeon
    if refs.routesBtn then
        refs.routesBtn:SetAlpha((db.showRoutes ~= false) and 1.0 or 0.65)
    end
    if db.showRoutes ~= false then
        DrawRoutes(id, frame, cw, ch, #art.floors)
    end

    -- Numbered Boss Pins (Gold Octagon = primary 1, 2...; Cyan Circle = optional/rare 1a, 1b...)
    local badges, badgeByEncIdx = BuildBadgeList(id, isFanArt, frame)
    state.badgeByEncIdx = badgeByEncIdx
    if db.showBosses ~= false and #badges > 0 then
        local baseLvl = (refs.pinLayer or refs.canvas):GetFrameLevel() + 2
        local pIdx = 0
        for i = 1, #badges do
            local entry = badges[i]
            if entry.floor == state.floorIndex and entry.u and entry.v
                and entry.u >= 0 and entry.u <= 1 and entry.v >= 0 and entry.v <= 1 then
                pIdx = pIdx + 1
                local pin = refs.pinPool[pIdx]
                if not pin then
                    pin = CreateFrame("Button", nil, refs.pinLayer or refs.canvas)
                    pin:SetSize(36, 36)
                    pin:EnableMouse(true)
                    pin:RegisterForClicks("LeftButtonUp")
                    local ring = pin:CreateTexture(nil, "OVERLAY", nil, 1)
                    ring:SetPoint("TOPLEFT", pin, "TOPLEFT", -3, 3)
                    ring:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", 3, -3)
                    ring:SetTexture(RING_HL_TEX)
                    ring:SetBlendMode("ADD")
                    pin.ring = ring
                    local icon = pin:CreateTexture(nil, "OVERLAY", nil, 2)
                    icon:SetAllPoints(pin)
                    pin.icon = icon
                    local lbl = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    lbl:SetDrawLayer("OVERLAY", 4)
                    lbl:SetPoint("CENTER", pin, "CENTER", 0, 0.5)
                    lbl:SetJustifyH("CENTER")
                    lbl:SetJustifyV("MIDDLE")
                    lbl:SetShadowOffset(1, -1)
                    lbl:SetShadowColor(0, 0, 0, 1)
                    pin.label = lbl
                    pin:SetScript("OnEnter", function(self)
                        self:SetFrameLevel(baseLvl + 8)
                        SetPinVisual(self, true)
                        self.ring:SetAlpha(0.85)
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        local e = self._entry
                        if e then
                            local tr, tg, tb
                            if e.optional then
                                tr, tg, tb = 0.55, 0.88, 1.0
                            else
                                tr, tg, tb = 1.0, 0.82, 0.15
                            end
                            GameTooltip:SetText((e.badge and (e.badge .. ". ") or "") .. (e.name or "Boss"), tr, tg, tb)
                            if e.kind == "rare" then
                                GameTooltip:AddLine("Rare Boss", 0.65, 0.88, 1.0)
                            elseif e.optional then
                                GameTooltip:AddLine("Optional / Rare Boss", 0.65, 0.88, 1.0)
                            else
                                GameTooltip:AddLine("Primary Boss", 1.0, 0.82, 0.25)
                            end
                            GameTooltip:AddLine("Click: View Loot", 0.85, 0.85, 0.85)
                        end
                        GameTooltip:Show()
                    end)
                    pin:SetScript("OnLeave", function(self)
                        self:SetFrameLevel(baseLvl + (self._selected and 4 or (self._optional and 1 or 2)))
                        SetPinVisual(self, self._selected)
                        self.ring:SetAlpha(self._selected and 0.65 or 0)
                        if GameTooltip:IsOwned(self) then
                            GameTooltip:Hide()
                        end
                    end)
                    pin:SetScript("OnClick", function(self)
                        if not self._encIdx then
                            return
                        end
                        state.bossIndex = self._encIdx
                        RenderBossList()
                        for j = 1, #refs.pinPool do
                            local p = refs.pinPool[j]
                            if p:IsShown() then
                                p._selected = (p._encIdx ~= nil and p._encIdx == state.bossIndex)
                                p:SetFrameLevel(baseLvl + (p._selected and 4 or (p._optional and 1 or 2)))
                                SetPinVisual(p, p._selected)
                                p.ring:SetAlpha(p._selected and 0.65 or 0)
                            end
                        end
                        if ns.DungeonHub and ns.DungeonHub.OnMapBoss then
                            ns.DungeonHub.OnMapBoss(state.instanceID, self._encIdx)
                        elseif Dungeon.OpenBossLoot then
                            Dungeon.OpenBossLoot(self._encIdx)
                        end
                    end)
                    refs.pinPool[pIdx] = pin
                end
                pin._entry = entry
                pin._encIdx = entry.encIdx
                pin._optional = entry.optional
                pin._badge = entry.badge
                pin._selected = (entry.encIdx ~= nil and state.bossIndex == entry.encIdx)
                pin._u = entry.u
                pin._v = entry.v
                PlaceOverlay(pin, entry.u, entry.v)
                pin:SetFrameLevel(baseLvl + (pin._selected and 4 or (entry.optional and 1 or 2)))
                pin.icon:SetTexture(entry.optional and CIRCLE_TEX or OCTAGON_TEX)
                pin.icon:SetTexCoord(0, 1, 0, 1)
                pin.icon:SetVertexColor(1, 1, 1, 1)
                pin.icon:Show()
                pin.label:SetText(entry.badge or "")
                if entry.optional then
                    pin.label:SetTextColor(0.84, 0.96, 1.0, 1)
                else
                    pin.label:SetTextColor(1.0, 0.92, 0.50, 1)
                end
                pin.label:Show()
                SetPinVisual(pin, pin._selected)
                pin.ring:SetAlpha(pin._selected and 0.65 or 0)
                pin:Show()
            end
        end
    end

    if resetViewFlag then
        ResetView()
    end
    UpdatePanelLayout()
    if db.showRoutes ~= false then
        HideAll(refs.linePool)
        DrawRoutes(id, frame, cw, ch, #art.floors)
    end
    DrawFloorArrows(id, art, cw, ch)
    RefreshOverlayScale()
    RenderBossList()
end

local function RenderInstanceList()
    HideAll(refs.listRows)
    local dList, rList = SortedInstances()
    local y = 0

    local function addGroup(label, items)
        if #items == 0 then
            return
        end
        local hdr = AcquireRow(refs.listRows, refs.listContent, 18, function() end)
        hdr:EnableMouse(false)
        hdr:ClearAllPoints()
        hdr:SetPoint("TOPLEFT", refs.listContent, "TOPLEFT", 0, -y)
        hdr:SetPoint("TOPRIGHT", refs.listContent, "TOPRIGHT", 0, -y)
        hdr.text:SetText("|cffFFD100" .. label .. "|r")
        hdr.sel:Hide()
        hdr:Show()
        y = y + 19
        for _, item in ipairs(items) do
            local row = AcquireRow(refs.listRows, refs.listContent, 20, function(self)
                state.instanceID = self._id
                state.floorIndex = 1
                state.bossIndex = nil
                state.showSidebar = false
                RenderInstanceList()
                RenderMap(true)
            end)
            row:EnableMouse(true)
            row._id = item.id
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", refs.listContent, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", refs.listContent, "TOPRIGHT", 0, -y)
            local lvl = (item.lo > 0) and (item.lo == item.hi and (" " .. item.lo) or (" " .. item.lo .. "-" .. item.hi)) or ""
            row.text:SetText(item.name .. "|cff9a9a9a" .. lvl .. "|r")
            row.sel:SetShown(state.instanceID == item.id)
            row:Show()
            y = y + 20
        end
        y = y + 6
    end

    addGroup("DUNGEONS", dList)
    addGroup("RAIDS", rList)
    refs.listContent:SetHeight(math_max(40, y))
end

---------------------------------------------------------------------------
-- Embedded Construction Inside WorldMapFrame
---------------------------------------------------------------------------

local function EnsureEmbedded()
    if hostFrame then
        return hostFrame
    end
    if not (WorldMapFrame and WorldMapFrame.GetCanvasContainer) then
        return nil
    end
    local container = WorldMapFrame:GetCanvasContainer()
    if not container then
        return nil
    end

    local f = CreateFrame("Frame", "XiusMapsDungeonEmbedded", WorldMapFrame)
    f:SetAllPoints(container)
    f:SetFrameLevel(container:GetFrameLevel() + 50)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:Hide()

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0.04, 0.035, 0.03, 0.98)
    refs.bg = bg

    -- Built-in top bar (Blizzard bronze/gold styling)
    local topBar = CreateFrame("Frame", nil, f)
    topBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    topBar:SetHeight(TOP_BAR_H)
    refs.topBar = topBar
    local tbBg = topBar:CreateTexture(nil, "BACKGROUND")
    tbBg:SetAllPoints(topBar)
    tbBg:SetColorTexture(0.14, 0.10, 0.06, 0.96)
    local tbLine = topBar:CreateTexture(nil, "BORDER")
    tbLine:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 0, 0)
    tbLine:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", 0, 0)
    tbLine:SetHeight(1)
    tbLine:SetColorTexture(0.62, 0.48, 0.24, 0.75)

    local backBtn = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
    backBtn:SetSize(62, 20)
    backBtn:SetPoint("LEFT", topBar, "LEFT", 38, 0)
    backBtn:SetText("< Map")
    backBtn:SetScript("OnClick", function()
        holdWorldMap = true
        f:Hide()
        if ns.WorldMap and ns.WorldMap.ShowMapSuiteTab then
            ns.WorldMap.ShowMapSuiteTab("map")
        end
    end)
    refs.backBtn = backBtn

    local dungeonsBtn = CreateDropdownButton(topBar, 144, 20)
    dungeonsBtn:SetPoint("LEFT", backBtn, "RIGHT", 4, 0)
    dungeonsBtn:SetLabel("Dungeons")
    dungeonsBtn:SetScript("OnClick", function()
        state.showSidebar = not state.showSidebar
        UpdatePanelLayout()
    end)
    refs.dungeonsBtn = dungeonsBtn

    local routesBtn = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
    routesBtn:SetSize(58, 20)
    routesBtn:SetPoint("RIGHT", topBar, "RIGHT", -8, 0)
    routesBtn:SetText("Routes")
    routesBtn:SetScript("OnClick", function()
        local db = ns.GetDB().dungeon
        db.showRoutes = not (db.showRoutes ~= false)
        RenderMap(false)
    end)
    refs.routesBtn = routesBtn

    local floorDropBtn = CreateDropdownButton(topBar, 146, 20)
    floorDropBtn:SetPoint("LEFT", dungeonsBtn, "RIGHT", 4, 0)
    floorDropBtn:SetLabel("Floor 1")
    floorDropBtn:Hide()
    refs.floorDropBtn = floorDropBtn

    local floorMenu = CreateFrame("Frame", nil, f)
    floorMenu:SetPoint("TOPLEFT", floorDropBtn, "BOTTOMLEFT", 0, -2)
    floorMenu:SetWidth(160)
    floorMenu:SetFrameLevel(f:GetFrameLevel() + 25)
    floorMenu:EnableMouse(true)
    local fmBg = floorMenu:CreateTexture(nil, "BACKGROUND")
    fmBg:SetAllPoints(floorMenu)
    fmBg:SetColorTexture(0.07, 0.055, 0.04, 0.96)
    for _, edge in ipairs({
        { "TOPLEFT", "TOPRIGHT", true },
        { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false },
        { "TOPRIGHT", "BOTTOMRIGHT", false },
    }) do
        local ln = floorMenu:CreateTexture(nil, "BORDER")
        ln:SetPoint(edge[1], floorMenu, edge[1], 0, 0)
        ln:SetPoint(edge[2], floorMenu, edge[2], 0, 0)
        if edge[3] then ln:SetHeight(1) else ln:SetWidth(1) end
        ln:SetColorTexture(0.72, 0.56, 0.28, 0.90)
    end
    floorMenu:Hide()
    refs.floorMenu = floorMenu

    floorDropBtn:SetScript("OnClick", function(self)
        if floorMenu:IsShown() then
            floorMenu:Hide()
            return
        end
        HideAll(refs.floorBtns)
        local labels = self._labels or {}
        local n = #labels
        if n <= 1 then
            return
        end
        for i = 1, n do
            local row = AcquireRow(refs.floorBtns, floorMenu, 20, function(rbtn)
                state.floorIndex = rbtn._floor
                floorMenu:Hide()
                ResetView()
                RenderMap(false)
            end)
            row._floor = i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", floorMenu, "TOPLEFT", 2, -2 - (i - 1) * 20)
            row:SetPoint("TOPRIGHT", floorMenu, "TOPRIGHT", -2, -2 - (i - 1) * 20)
            row.text:SetText(labels[i] or ("Floor " .. i))
            row.text:SetTextColor(i == state.floorIndex and 1.0 or 0.92, i == state.floorIndex and 0.82 or 0.88, i == state.floorIndex and 0.20 or 0.78)
            row.sel:SetShown(i == state.floorIndex)
            row:Show()
        end
        floorMenu:SetHeight(4 + n * 20)
        floorMenu:Show()
    end)

    -- Collapsible Left Instance Sidebar
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -TOP_BAR_H)
    side:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    side:SetWidth(SIDE_W)
    side:SetFrameLevel(f:GetFrameLevel() + 5)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints(side)
    sideBg:SetColorTexture(0.06, 0.05, 0.04, 0.96)
    side:Hide()
    refs.sidebar = side

    local search = CreateFrame("EditBox", "XiusMapsDungeonSearch", side, "InputBoxTemplate")
    search:SetSize(SIDE_W - 18, 20)
    search:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -6)
    search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function(self)
        state.search = self:GetText() or ""
        RenderInstanceList()
    end)

    local listScroll = CreateFrame("ScrollFrame", nil, side)
    listScroll:SetPoint("TOPLEFT", side, "TOPLEFT", 4, -32)
    listScroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -4, 4)
    listScroll:EnableMouseWheel(true)
    listScroll:SetScript("OnMouseWheel", function(self, delta)
        local maxS = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math_max(0, math_min(maxS, (self:GetVerticalScroll() or 0) - delta * 28)))
    end)
    local listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(SIDE_W - 10, 400)
    listScroll:SetScrollChild(listContent)
    refs.listContent = listContent

    -- Map Viewport (fills WorldMapFrame canvas area)
    local vp = CreateFrame("Frame", nil, f)
    vp:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -TOP_BAR_H)
    vp:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -LOOT_W, 0)
    vp:SetClipsChildren(true)
    vp:EnableMouse(true)
    vp:EnableMouseWheel(true)
    local vpBg = vp:CreateTexture(nil, "BACKGROUND")
    vpBg:SetAllPoints(vp)
    vpBg:SetColorTexture(0.06, 0.05, 0.035, 1)
    refs.viewport = vp

    local canvas = CreateFrame("Frame", nil, vp)
    canvas:SetSize(MAP_W, MAP_H)
    canvas:SetPoint("CENTER", vp, "CENTER", 0, 0)
    refs.canvas = canvas

    local pinLayer = CreateFrame("Frame", nil, vp)
    pinLayer:SetAllPoints(vp)
    pinLayer:SetFrameLevel(vp:GetFrameLevel() + 20)
    pinLayer:EnableMouse(false)
    refs.pinLayer = pinLayer

    local function DragUpdate()
        if not state.dragging then
            vp:SetScript("OnUpdate", nil)
            return
        end
        local cx, cy = Safe.Cursor()
        if cx and cy and state.dragX and state.dragY then
            local eff = Safe.Number(f:GetEffectiveScale(), 1) or 1
            state.panX = state.startPanX + (cx - state.dragX) / eff
            state.panY = state.startPanY + (cy - state.dragY) / eff
            ApplyCanvasTransform()
        end
    end

    vp:SetScript("OnMouseWheel", function(_, delta)
        local nextZoom = math_max(1.0, math_min(3.5, state.zoom * (delta > 0 and 1.18 or (1 / 1.18))))
        state.zoom = nextZoom
        ApplyCanvasTransform()
    end)
    vp:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            ResetView()
            ApplyCanvasTransform()
        elseif button == "LeftButton" then
            state.dragging = true
            state.dragX, state.dragY = Safe.Cursor()
            state.startPanX, state.startPanY = state.panX, state.panY
            vp:SetScript("OnUpdate", DragUpdate)
        end
    end)
    vp:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            state.dragging = false
            vp:SetScript("OnUpdate", nil)
        end
    end)

local dungeonHookedToggles = setmetatable({}, { __mode = "k" })

    f:HookScript("OnShow", function()
        if ns.WorldMap and ns.WorldMap.SyncQuestPane then
            ns.WorldMap.SyncQuestPane()
        end
        local toggle = WorldMapFrame and WorldMapFrame.SidePanelToggle
        if toggle and not (InCombatLockdown and InCombatLockdown()) then
            if not dungeonHookedToggles[toggle] and toggle.Show then
                dungeonHookedToggles[toggle] = true
                hooksecurefunc(toggle, "Show", function(btn)
                    if hostFrame and hostFrame:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
                        if securecallfunction then
                            pcall(securecallfunction, btn.SetAlpha, btn, 0)
                            pcall(securecallfunction, btn.EnableMouse, btn, false)
                            pcall(securecallfunction, btn.Hide, btn)
                        end
                    end
                end)
            end
            state.hidSideToggle = true
            if securecallfunction then
                pcall(securecallfunction, toggle.SetAlpha, toggle, 0)
                pcall(securecallfunction, toggle.EnableMouse, toggle, false)
                pcall(securecallfunction, toggle.Hide, toggle)
            end
        end
        local core = _G.XiusCore or _G.XiusUI
        if core and type(core.RefreshQuestCollapser) == "function" then
            pcall(core.RefreshQuestCollapser, core)
        elseif _G.XiusCore_RefreshQuestCollapser then
            pcall(_G.XiusCore_RefreshQuestCollapser)
        end
    end)
    f:HookScript("OnHide", function()
        if ns.WorldMap and ns.WorldMap.SyncQuestPane then
            ns.WorldMap.SyncQuestPane()
        end
        state.dragging = false
        vp:SetScript("OnUpdate", nil)
        if refs.floorMenu then
            refs.floorMenu:Hide()
        end
        if state.hidSideToggle and WorldMapFrame and WorldMapFrame.SidePanelToggle then
            state.hidSideToggle = false
            -- Xius Maps keeps the stock side toggle hidden; its own arrow replaces it.
            local toggle = WorldMapFrame.SidePanelToggle
            if not (InCombatLockdown and InCombatLockdown()) and securecallfunction then
                pcall(securecallfunction, toggle.SetAlpha, toggle, 0)
                pcall(securecallfunction, toggle.EnableMouse, toggle, false)
                pcall(securecallfunction, toggle.Hide, toggle)
            end
        end
        local core = _G.XiusCore or _G.XiusUI
        if core and type(core.RefreshQuestCollapser) == "function" then
            pcall(core.RefreshQuestCollapser, core)
        elseif _G.XiusCore_RefreshQuestCollapser then
            pcall(_G.XiusCore_RefreshQuestCollapser)
        end
    end)
    f:HookScript("OnSizeChanged", function()
        if f:IsShown() then
            UpdatePanelLayout()
            ApplyCanvasTransform()
        end
    end)

    if not hookedWorldMap then
        hookedWorldMap = true
        ns.AfterWorldMapHide(function()
            if hostFrame and hostFrame:IsShown() then
                hostFrame:Hide()
            end
        end)
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
            if state.switching or not (hostFrame and hostFrame:IsShown()) then
                return
            end
            if state.instanceID and CurrentDungeonID() == state.instanceID then
                return
            end
            if state.instanceID and DungeonIDByZoneNames and DungeonIDByZoneNames() == state.instanceID then
                return
            end
            if state.instanceID == 2981 and PlayerHyjalRaid() then
                return
            end
            hostFrame:Hide()
        end)
    end

    hostFrame = f
    return f
end

local DUNGEON_NAME_ALIAS = {
    thestockade = 34,
    stockade = 34,
    stormwindstockade = 34,
    stockades = 34,
    hyjalsummit = 2981,
    battleformounthyjal = 2981,
    thebattleformounthyjal = 2981,
    onyxia = 249,
    onyxiaslair = 249,
    moltencore = 409,
    blackwinglair = 469,
    zulgurub = 309,
    ruinsofahnqiraj = 509,
    templeofahnqiraj = 531,
    ahnqiraj = 531,
    naxxramas = 533,
    barrowdeeps = 3052,
    thebarrowdeeps = 3052,
    barrowsdeep = 3052,
    vordanarprison = 3052,
    shadowexpanse = 3052,
    theshadowexpanse = 3052,
    scholomance = 289,
    stratholme = 3291,
    stratholmelive = 3291,
    stratholmeundead = 3292,
    deadmines = 36,
    thedeadmines = 36,
    diremaul = 4291,
    diremauleast = 4291,
    diremaulwest = 4292,
    diremaulnorth = 4293,
    scarletmonastery = 1891,
    scarletmonasterygraveyard = 1891,
    scarletmonasterylibrary = 1892,
    scarletmonasteryarmory = 1893,
    scarletmonasterycathedral = 1894,
    blackrockspire = 2291,
    lowerblackrockspire = 2291,
    upperblackrockspire = 2292,
    hallofthanes = 3065,
    thehallofthanes = 3065,
}

local INSTANCE_ALIAS = {
    [534] = 2981,
    [2981] = 2981,
    -- Forever area ids for The Barrow Deeps (instance id 3052) and The Hall of Thanes (3065).
    [17180] = 3052,
    [17181] = 3052,
    [17189] = 3052,
    [16919] = 3065,
}

local function KnownDungeonID(id)
    id = Safe.Number(id)
    if not id or id == 0 then
        return nil
    end
    local mapped = INSTANCE_ALIAS[id] or id
    if GetArtEntry(mapped) then
        return mapped
    end
    return nil
end

local function PlayerInsideInstance()
    if type(IsInInstance) == "function" then
        local ok, inside, kind = pcall(IsInInstance)
        kind = ok and Safe.String(kind) or nil
        local flagged = false
        if ok and not Safe.IsSecret(inside) then
            flagged = inside and true or false
        end
        if flagged and kind ~= "pvp" and kind ~= "arena" and kind ~= "none" then
            return true
        end
    end
    if GetInstanceInfo then
        local ok, _, kind, _, _, _, _, _, instID = pcall(GetInstanceInfo)
        kind = ok and Safe.String(kind) or nil
        if kind == "party" or kind == "raid" or kind == "scenario" then
            return true
        end
        if kind ~= "pvp" and kind ~= "arena" and KnownDungeonID(ok and instID or nil) then
            return true
        end
    end
    return false
end

local UIMAP_INSTANCE = {
    [162] = 533,
    [225] = 34,
    [232] = 409,
    [233] = 309,
    [235] = 4293,
    [236] = 4292,
    [237] = 4292,
    [238] = 4292,
    [239] = 4291,
    [240] = 4291,
    [247] = 509,
    [248] = 249,
    [250] = 2291,
    [251] = 2291,
    [252] = 2291,
    [253] = 2291,
    [254] = 2291,
    [255] = 2291,
    [287] = 469,
    [302] = 1891,
    [303] = 1892,
    [304] = 1893,
    [305] = 1894,
    [317] = 3291,
    [318] = 3292,
    [319] = 531,
}

-- Outdoor Mount Hyjal and the raid can share this map. Only the raid opens Hyjal Summit.
local UIMAP_INSTANCE_INSIDE = {
    [2482] = 2981,
}

local function DungeonIDByName(name)
    name = Safe.String(name)
    if not name or name == "" then
        return nil
    end
    local want = NormalizePlace(name)
    local alias = want and DUNGEON_NAME_ALIAS[want]
    if not alias and want and want:sub(1, 3) == "the" and #want > 5 then
        alias = DUNGEON_NAME_ALIAS[want:sub(4)]
    end
    if not alias and want then
        alias = DUNGEON_NAME_ALIAS["the" .. want]
    end
    if alias and GetArtEntry(alias) then
        return alias
    end
    local data = ns.DungeonData
    if type(data) ~= "table" then
        return nil
    end
    for id, meta in pairs(data) do
        if type(meta) == "table" and GetArtEntry(id) then
            local have = NormalizePlace(meta.name)
            if meta.name == name or (want and have and (have == want or string_find(want, have, 1, true) or string_find(have, want, 1, true))) then
                return id
            end
        end
    end
    return nil
end

-- These names belong to the Hyjal Summit raid. Outdoor Mount Hyjal uses other names.
local HYJAL_RAID_PLACE = {
    hyjalsummit = true,
    theundergrove = true,
    undergrove = true,
    emeraldantechamber = true,
    dreamboundpinnacle = true,
    pinnacleofthedream = true,
    southernpeaks = true,
    verdantlabyrinth = true,
    therootspire = true,
    rootspire = true,
    hyjalcaverns = true,
    thesunkenmonolith = true,
    sunkenmonolith = true,
    burialchamber = true,
}

local function HyjalRaidPlace(name)
    local want = NormalizePlace(name)
    if not want or not GetArtEntry(2981) then
        return nil
    end
    if HYJAL_RAID_PLACE[want] then
        return 2981
    end
    for key in pairs(HYJAL_RAID_PLACE) do
        if string_find(want, key, 1, true) then
            return 2981
        end
    end
    return nil
end

local function ReadPlace(fn)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn)
    return ok and Safe.String(value) or nil
end

-- Hyjal Summit is a separate map. Its floors sit in their own coordinates,
-- while outdoor Mount Hyjal stays on the Kalimdor ground around y -4000.
local function PlayerWorldSample()
    if type(UnitPosition) ~= "function" then
        return nil, nil, nil
    end
    local ok, x, y, _, mapID = pcall(UnitPosition, "player")
    if not ok then
        return nil, nil, nil
    end
    return Safe.Number(x), Safe.Number(y), Safe.Number(mapID)
end

local function InHyjalRaidSpace(x, y)
    if not (x and y) or y < 0 then
        return false
    end
    if x >= 5600 and x <= 9800 and y >= 1500 and y <= 4200 then
        return true
    end
    if x >= 1800 and x <= 3000 and y >= 2700 and y <= 3800 then
        return true
    end
    return false
end

local function HyjalOutdoorContext(mapID)
    if mapID == 2482 then
        return true
    end
    local zone = NormalizePlace(ReadPlace(GetAreaText)) or NormalizePlace(ReadPlace(GetRealZoneText)) or NormalizePlace(ReadPlace(GetZoneText))
    return zone == "mounthyjal" or zone == "hyjalsummit"
end

local function BannerPlace(name)
    local widget = name and _G[name]
    if not (widget and widget.GetText) then
        return nil
    end
    local ok, text = pcall(widget.GetText, widget)
    return ok and Safe.String(text) or nil
end

PlayerHyjalRaid = function()
    if not GetArtEntry(2981) then
        return nil
    end
    -- The on-screen banner says Hyjal Summit. That is GetAreaText and the
    -- zone-text widgets, which can differ from the map instance name.
    if HyjalRaidPlace(ReadPlace(GetAreaText))
        or HyjalRaidPlace(ReadPlace(GetZoneText))
        or HyjalRaidPlace(ReadPlace(GetRealZoneText))
        or HyjalRaidPlace(ReadPlace(GetMinimapZoneText))
        or HyjalRaidPlace(ReadPlace(GetSubZoneText))
        or HyjalRaidPlace(BannerPlace("ZoneTextString"))
        or HyjalRaidPlace(BannerPlace("SubZoneTextString"))
        or HyjalRaidPlace(BannerPlace("MinimapZoneText")) then
        return 2981
    end
    local x, y, unitMap = PlayerWorldSample()
    if unitMap == 2981 or unitMap == 534 then
        return 2981
    end
    if GetInstanceInfo then
        local ok, instName, instKind, _, _, _, _, _, instID = pcall(GetInstanceInfo)
        if ok then
            local id = Safe.Number(instID)
            if id == 2981 or id == 534 then
                return 2981
            end
            if HyjalRaidPlace(Safe.String(instName)) then
                return 2981
            end
            local kind = Safe.String(instKind)
            if kind == "raid" and NormalizePlace(Safe.String(instName)) == "mounthyjal" then
                return 2981
            end
        end
    end
    local mapID
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, best = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and Safe.Number(best) or nil
    end
    -- The client can keep calling this Mount Hyjal and map 2482. Raid
    -- coordinates are the reliable sign that the player is inside the summit.
    if InHyjalRaidSpace(x, y) and (HyjalOutdoorContext(mapID) or unitMap == 2482 or mapID == 2482) then
        return 2981
    end
    if mapID ~= 2482 then
        return nil
    end
    if PlayerInsideInstance() then
        return 2981
    end
    -- A missing outdoor position on map 2482, with no outdoor Hyjal coordinates,
    -- means the player is inside the raid even though the zone still says Mount Hyjal.
    if C_Map.GetPlayerMapPosition and not (x and y and y < 0) then
        local okP, pos = pcall(C_Map.GetPlayerMapPosition, 2482, "player")
        local px, py
        if okP and pos and not Safe.IsSecret(pos) then
            px, py = Safe.XY(pos)
        end
        if not (px and py) and HyjalOutdoorContext(mapID) then
            return 2981
        end
    end
    return nil
end

local function DungeonIDByPlayerMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then
        return nil
    end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = ok and Safe.Number(mapID) or nil
    local known = KnownDungeonID(mapID)
    if known then
        return known
    end
    local mapped = mapID and UIMAP_INSTANCE[mapID]
    if mapped and GetArtEntry(mapped) then
        return mapped
    end
    local insideMap = mapID and UIMAP_INSTANCE_INSIDE[mapID]
    if insideMap and PlayerInsideInstance() and GetArtEntry(insideMap) then
        return insideMap
    end
    if mapID and C_Map.GetMapInfo then
        local infoOK, info = pcall(C_Map.GetMapInfo, mapID)
        local mapName = infoOK and type(info) == "table" and Safe.String(info.name) or nil
        local byName = DungeonIDByName(mapName)
        if byName and (PlayerInsideInstance() or KnownDungeonID(mapID) or UIMAP_INSTANCE[mapID]) then
            return byName
        end
    end
    return nil
end

-- Forever can hide the player map and position inside Hyjal Summit. The last
-- outdoor spot, saved while the player is still outside, tells the raid apart
-- from The Barrow Deeps.
local lastOutdoor = {}

local function MapRestricted()
    if not (C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum and Enum.AddOnRestrictionType) then
        return false
    end
    local kind = Enum.AddOnRestrictionType.Map
    if kind == nil then
        return false
    end
    local ok, active = pcall(C_RestrictedActions.IsAddOnRestrictionActive, kind)
    return ok and Safe.Flag(active) or false
end

local function PlayerMapMissing()
    local mapID
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, best = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and Safe.Number(best) or nil
    end
    local x, y = PlayerWorldSample()
    return not mapID and not (x and y)
end

local function RememberOutdoor()
    local db = ns.GetDB and ns.GetDB()
    if db and type(db.dungeon) == "table" and type(db.dungeon.lastOutdoor) == "table" and not lastOutdoor.x then
        lastOutdoor.x = Safe.Number(db.dungeon.lastOutdoor.x)
        lastOutdoor.y = Safe.Number(db.dungeon.lastOutdoor.y)
        lastOutdoor.map = Safe.Number(db.dungeon.lastOutdoor.map)
        lastOutdoor.zone = Safe.String(db.dungeon.lastOutdoor.zone)
        lastOutdoor.place = Safe.String(db.dungeon.lastOutdoor.place)
        lastOutdoor.instance = Safe.Number(db.dungeon.lastOutdoor.instance)
        lastOutdoor.t = Safe.Number(db.dungeon.lastOutdoor.t)
    end
    local place = ReadPlace(GetAreaText) or ReadPlace(GetZoneText) or ReadPlace(GetRealZoneText) or ReadPlace(GetMinimapZoneText) or BannerPlace("ZoneTextString")
    if HyjalRaidPlace(place) then
        lastOutdoor.place = "hyjalsummit"
    end
    local mapID
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, best = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and Safe.Number(best) or nil
    end
    local x, y = PlayerWorldSample()
    if not (mapID and x and y) or InHyjalRaidSpace(x, y) or PlayerInsideInstance() then
        if db and db.dungeon then
            db.dungeon.lastOutdoor = lastOutdoor
        end
        return
    end
    lastOutdoor.x, lastOutdoor.y, lastOutdoor.map = x, y, mapID
    lastOutdoor.zone = ReadPlace(GetRealZoneText) or ReadPlace(GetZoneText) or ReadPlace(GetAreaText) or lastOutdoor.zone
    lastOutdoor.t = time and time() or 0
    if db then
        db.dungeon = db.dungeon or {}
        db.dungeon.lastOutdoor = {
            x = lastOutdoor.x,
            y = lastOutdoor.y,
            map = lastOutdoor.map,
            zone = lastOutdoor.zone,
            place = lastOutdoor.place,
            instance = lastOutdoor.instance,
            t = lastOutdoor.t,
        }
    end
end

local function RememberInstance(id)
    if not id then
        return
    end
    lastOutdoor.instance = id
    lastOutdoor.t = time and time() or lastOutdoor.t
    local db = ns.GetDB and ns.GetDB()
    if db then
        db.dungeon = db.dungeon or {}
        db.dungeon.lastOutdoor = db.dungeon.lastOutdoor or {}
        db.dungeon.lastOutdoor.instance = id
        db.dungeon.lastOutdoor.t = lastOutdoor.t
        db.dungeon.lastOutdoor.place = lastOutdoor.place
    end
end

local function Dist2(x, y, ex, ey)
    local dx, dy = x - ex, y - ey
    return dx * dx + dy * dy
end

local function DungeonIDFromHiddenInstance()
    RememberOutdoor()
    -- Hyjal Summit is the 20-player raid. This still works after a reload
    -- inside the raid, when the last outdoor spot was never saved.
    if GetInstanceInfo then
        local ok, instName, kind, _, _, maxPlayers = pcall(GetInstanceInfo)
        local normName = ok and NormalizePlace(instName) or nil
        kind = ok and Safe.String(kind) or nil
        maxPlayers = ok and Safe.Number(maxPlayers) or nil
        local hyjalLike = (not normName) or normName == "mounthyjal" or normName == "hyjalsummit" or normName == "thebattleformounthyjal" or normName == "battleformounthyjal"
        local barrowLike = (not normName) or normName == "barrowdeeps" or normName == "thebarrowdeeps" or normName == "barrowsdeep" or normName == "vordanarprison" or normName == "shadowexpanse" or normName == "theshadowexpanse"
        if maxPlayers == 20 and kind == "raid" and hyjalLike and GetArtEntry(2981) then
            return 2981
        end
        if maxPlayers == 10 and kind == "raid" and barrowLike and GetArtEntry(3052) then
            return 3052
        end
        if maxPlayers == 20 and PlayerMapMissing() and hyjalLike and GetArtEntry(2981) then
            return 2981
        end
    end
    if not PlayerMapMissing() and not MapRestricted() then
        return nil
    end
    if lastOutdoor.place == "hyjalsummit" and GetArtEntry(2981) then
        return 2981
    end
    local x, y = lastOutdoor.x, lastOutdoor.y
    local hyjal = ns.DungeonEntrances and ns.DungeonEntrances[2981]
    local barrow = ns.DungeonEntrances and ns.DungeonEntrances[3052]
    if x and y and hyjal and barrow then
        local hyjalD = Dist2(x, y, hyjal.x, hyjal.y)
        local barrowD = Dist2(x, y, barrow.x, barrow.y)
        local limit = 800 * 800
        if hyjalD <= limit and hyjalD <= barrowD and GetArtEntry(2981) then
            return 2981
        end
        if barrowD <= limit and GetArtEntry(3052) then
            return 3052
        end
    end
    local saved = lastOutdoor.instance
    local age = (time and lastOutdoor.t) and (time() - lastOutdoor.t) or nil
    if saved and GetArtEntry(saved) and age and age >= 0 and age <= 21600 and PlayerMapMissing() then
        return saved
    end
    return nil
end

local function DungeonIDByExactName(name)
    local want = NormalizePlace and NormalizePlace(name)
    if not want or want == "mounthyjal" then
        return nil
    end
    local alias = DUNGEON_NAME_ALIAS[want]
    if not alias and want:sub(1, 3) == "the" and #want > 5 then
        alias = DUNGEON_NAME_ALIAS[want:sub(4)]
    end
    if not alias then
        alias = DUNGEON_NAME_ALIAS["the" .. want]
    end
    if alias and GetArtEntry(alias) then
        return alias
    end
    local data = ns.DungeonData
    if type(data) ~= "table" then
        return nil
    end
    for id, meta in pairs(data) do
        if type(meta) == "table" and GetArtEntry(id) then
            local have = NormalizePlace(meta.name)
            if have and (have == want or have == ("the" .. want) or want == ("the" .. have)) then
                return id
            end
        end
    end
    return nil
end

CurrentDungeonID = function()
    local wm = ns.WorldMap
    if wm and wm.PlayerBattlegroundMap and wm.PlayerBattlegroundMap() then
        return nil
    end
    local name, kind, id
    if GetInstanceInfo then
        local ok, instName, instKind, _, _, _, _, _, instID = pcall(GetInstanceInfo)
        if ok then
            name = Safe.String(instName)
            kind = Safe.String(instKind)
            id = Safe.Number(instID)
        end
    end
    if kind == "pvp" or kind == "arena" then
        return nil
    end
    -- Instance id is the reliable Forever key. The Hall of Thanes is 3065.
    local byID = KnownDungeonID(id)
    if byID then
        RememberInstance(byID)
        return byID
    end
    local byName = DungeonIDByExactName(name)
    if byName then
        RememberInstance(byName)
        return byName
    end
    local zoneFns = { GetRealZoneText, GetZoneText, GetAreaText, GetMinimapZoneText, GetSubZoneText }
    for i = 1, #zoneFns do
        if type(zoneFns[i]) == "function" then
            local ok, zone = pcall(zoneFns[i])
            byName = ok and DungeonIDByExactName(zone) or nil
            if byName then
                RememberInstance(byName)
                return byName
            end
        end
    end
    local bannerNames = { "MinimapZoneText", "ZoneTextString", "SubZoneTextString" }
    for i = 1, #bannerNames do
        byName = DungeonIDByExactName(BannerPlace(bannerNames[i]))
        if byName then
            RememberInstance(byName)
            return byName
        end
    end
    local byZone = DungeonIDByZoneNames and DungeonIDByZoneNames()
    if byZone then
        RememberInstance(byZone)
        return byZone
    end
    local hyjalNow = PlayerHyjalRaid and PlayerHyjalRaid()
    if hyjalNow then
        RememberInstance(hyjalNow)
        return hyjalNow
    end
    local _, _, unitMap = PlayerWorldSample()
    local byUnit = KnownDungeonID(unitMap)
    if byUnit and (PlayerInsideInstance() or unitMap == 2981 or unitMap == 534 or INSTANCE_ALIAS[unitMap]) then
        RememberInstance(byUnit)
        return byUnit
    end
    local byMap = DungeonIDByPlayerMap()
    if byMap then
        RememberInstance(byMap)
        return byMap
    end
    local hidden = DungeonIDFromHiddenInstance()
    if hidden then
        RememberInstance(hidden)
        return hidden
    end
    if not PlayerInsideInstance() then
        return nil
    end
    byName = DungeonIDByName(name)
    if byName then
        return byName
    end
    if NormalizePlace(name) == "mounthyjal" and GetArtEntry(2981) then
        return 2981
    end
    return nil
end

local function ProbeValue(fn)
    if type(fn) ~= "function" then
        return "missing"
    end
    local ok, value = pcall(fn)
    if not ok then
        return "error"
    end
    if Safe.IsSecret(value) then
        return "secret"
    end
    if value == nil then
        return "nil"
    end
    return tostring(value)
end

local function SaveHyjalProbe(id)
    local db = ns.GetDB and ns.GetDB()
    if not db then
        return
    end
    local mapID
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, best = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and best or nil
    end
    local x, y, unitMap = PlayerWorldSample()
    db.hyjalProbe = {
        area = ProbeValue(GetAreaText),
        zone = ProbeValue(GetZoneText),
        real = ProbeValue(GetRealZoneText),
        sub = ProbeValue(GetSubZoneText),
        mini = ProbeValue(GetMinimapZoneText),
        banner = BannerPlace("ZoneTextString") or "nil",
        art = GetArtEntry(2981) and true or false,
        id = id or 0,
        map = (mapID ~= nil and not Safe.IsSecret(mapID)) and tostring(mapID) or "nil",
        unitMap = unitMap or 0,
        x = x or 0,
        y = y or 0,
        missing = PlayerMapMissing() and true or false,
        restricted = MapRestricted() and true or false,
        lastX = lastOutdoor.x or 0,
        lastY = lastOutdoor.y or 0,
        lastZone = lastOutdoor.zone or "",
        shown = hostFrame and hostFrame:IsShown() and true or false,
    }
end

function Dungeon.HoldWorldView()
    holdWorldMap = true
end

local function IsDungeonViewShowing(id)
    if ns.DungeonHub and ns.DungeonHub.IsOpen and ns.DungeonHub.IsOpen() and state.instanceID == id then
        return true
    end
    return hostFrame and hostFrame:IsShown() and state.instanceID == id and true or false
end

local function AutoOpenPlayerDungeon()
    autoOpenQueued = false
    if holdWorldMap then
        state.lastAutoReason = "blocked:holdWorldMap"
        return
    end
    if not (WorldMapFrame and (WorldMapFrame:IsShown() or WorldMapFrame:IsVisible())) then
        state.lastAutoReason = "blocked:mapNotShown"
        return
    end
    local db = ns.GetDB and ns.GetDB()
    if not (db and db.dungeon and db.dungeon.enabled ~= false) then
        state.lastAutoReason = "blocked:disabled"
        return
    end
    local id = CurrentDungeonID()
    SaveHyjalProbe(id)
    if not id then
        state.lastAutoReason = "noMatch"
        return
    end
    if IsDungeonViewShowing(id) then
        state.lastAutoReason = "alreadyOpen:" .. tostring(id)
        return
    end
    state.lastAutoReason = "opened:" .. tostring(id)
    Dungeon.Open(id)
end

local function QueueAutoOpen()
    if autoOpenQueued then
        return
    end
    autoOpenQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0, AutoOpenPlayerDungeon)
        C_Timer.After(0.2, function()
            if not holdWorldMap and WorldMapFrame and WorldMapFrame:IsShown() then
                AutoOpenPlayerDungeon()
            end
        end)
        C_Timer.After(0.7, function()
            if not holdWorldMap and WorldMapFrame and WorldMapFrame:IsShown() then
                AutoOpenPlayerDungeon()
            end
        end)
    else
        AutoOpenPlayerDungeon()
    end
end

local UIMAP_FLOOR = {
    [248] = { 249, 1 },
    [250] = { 2291, 1 },
    [251] = { 2291, 2 },
    [252] = { 2291, 3 },
    [253] = { 2291, 4 },
    [254] = { 2291, 5 },
    [255] = { 2291, 6 },
    [302] = { 1891, 1 },
    [303] = { 1892, 1 },
    [304] = { 1893, 1 },
    [305] = { 1894, 1 },
    [317] = { 3291, 1 },
    [318] = { 3292, 1 },
    [235] = { 4293, 1 },
    [236] = { 4292, 1 },
    [237] = { 4292, 2 },
    [238] = { 4292, 3 },
    [239] = { 4291, 1 },
    [240] = { 4291, 2 },
}

local FLOOR_ALIASES = {
    ["tazzalor"] = "tazzalaor",
    ["hallsofbinding"] = "hallofbinding",
    ["thestadium"] = "blackrockstadium",
    ["blackrockspirestadium"] = "blackrockstadium",
}

NormalizePlace = function(name)
    name = Safe.String(name)
    if not name or name == "" then
        return nil
    end
    name = string_lower(name)
    name = name:gsub("\226\128\153", "")
    name = name:gsub("[%s%p]", "")
    return FLOOR_ALIASES[name] or name
end

-- Floor names that also appear outdoors. These only count while the player is inside.
local GENERIC_FLOOR = {
    graveyard = true,
    library = true,
    armory = true,
    cathedral = true,
    dininghall = true,
    thecourtyard = true,
    courtyard = true,
    launchbay = true,
    thewallwalk = true,
    thegauntlet = true,
    gauntlet = true,
}

-- Hyjal Summit areas that are not all listed on the floor art.
local HYJAL_ZONE_NAMES = {
    "Hyjal Summit",
    "The Undergrove",
    "Undergrove",
    "Emerald Antechamber",
    "Dreambound Pinnacle",
    "Southern Peaks",
    "Verdant Labyrinth",
    "Rootspire",
    "The Rootspire",
    "Hyjal Caverns",
    "Sunken Monolith",
    "The Sunken Monolith",
    "Burial Chamber",
}

local placeIndex

local function RememberPlace(index, name, id, floorsOnly)
    local key = NormalizePlace(name)
    if not key or not id or not GetArtEntry(id) then
        return
    end
    if floorsOnly and GENERIC_FLOOR[key] then
        return
    end
    if index[key] and index[key] ~= id then
        index[key] = false
        return
    end
    if index[key] == nil then
        index[key] = id
    end
end

local function BuildPlaceIndex()
    if placeIndex then
        return
    end
    placeIndex = {}
    local data = ns.DungeonData
    if type(data) == "table" then
        for id, meta in pairs(data) do
            if type(meta) == "table" then
                RememberPlace(placeIndex, meta.name, id, false)
            end
        end
    end
    for key, id in pairs(DUNGEON_NAME_ALIAS) do
        RememberPlace(placeIndex, key, id, false)
    end
    local function AddFloors(source)
        if type(source) ~= "table" then
            return
        end
        for id, art in pairs(source) do
            local names = type(art) == "table" and art.names
            if type(names) == "table" then
                for i = 1, #names do
                    RememberPlace(placeIndex, names[i], id, true)
                end
            end
        end
    end
    AddFloors(ns.FloorArtData)
    AddFloors(ns.FanArtData)
    for i = 1, #HYJAL_ZONE_NAMES do
        RememberPlace(placeIndex, HYJAL_ZONE_NAMES[i], 2981, false)
    end
end

local function LookupPlace(index, name)
    local key = NormalizePlace(name)
    if not key or key == "mounthyjal" then
        return nil
    end
    local id = index[key]
    if id then
        return id
    end
    if key:sub(1, 3) == "the" and #key > 5 then
        id = index[key:sub(4)]
        if id then
            return id
        end
    end
    id = index["the" .. key]
    if id then
        return id
    end
    return nil
end

local function PlayerBestMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then
        return nil
    end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    return ok and Safe.Number(mapID) or nil
end

local function MapPlaceName(mapID)
    if not (mapID and C_Map and C_Map.GetMapInfo) then
        return nil
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if ok and type(info) == "table" and not Safe.IsSecret(info) then
        return NormalizePlace(Safe.String(info.name))
    end
    return nil
end

local function PlayerOnOutdoorMap()
    if PlayerInsideInstance() then
        return false
    end
    local mapID = PlayerBestMap()
    if not mapID then
        return false
    end
    local geometry = ns.WorldMap and ns.WorldMap.Geometry
    if geometry and geometry.IsZoneHost and geometry.IsZoneHost(mapID) then
        return true
    end
    if geometry and geometry.IsContinentHost and geometry.IsContinentHost(mapID) then
        return true
    end
    return mapID == 947 or mapID == 1414 or mapID == 1415 or mapID == 2482
end

local function ReadZoneName(fn)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn)
    return ok and Safe.String(value) or nil
end

local function BannerZone(name)
    local widget = name and _G[name]
    if not (widget and widget.GetText) then
        return nil
    end
    local ok, text = pcall(widget.GetText, widget)
    return ok and Safe.String(text) or nil
end

-- Zone and floor names decide the dungeon map. Mount Hyjal stays outdoors.
DungeonIDByZoneNames = function()
    BuildPlaceIndex()
    local texts = {
        ReadZoneName(GetAreaText),
        ReadZoneName(GetZoneText),
        ReadZoneName(GetRealZoneText),
        ReadZoneName(GetMinimapZoneText),
        ReadZoneName(GetSubZoneText),
        BannerZone("ZoneTextString"),
        BannerZone("SubZoneTextString"),
        BannerZone("MinimapZoneText"),
    }
    if GetInstanceInfo then
        local ok, instName = pcall(GetInstanceInfo)
        if ok then
            texts[#texts + 1] = Safe.String(instName)
        end
    end
    local outdoors = PlayerOnOutdoorMap()
    local mapName = outdoors and MapPlaceName(PlayerBestMap()) or nil
    for i = 1, #texts do
        local text = texts[i]
        local key = NormalizePlace(text)
        if key and key ~= "mounthyjal" then
            local id = LookupPlace(placeIndex, text)
            if id then
                local instanceName = ns.DungeonData and ns.DungeonData[id] and NormalizePlace(ns.DungeonData[id].name)
                local aliasHit = DUNGEON_NAME_ALIAS[key] == id
                local isInstanceName = aliasHit or key == instanceName or key == ("the" .. (instanceName or "")) or (instanceName and instanceName == ("the" .. key))
                local hyjalFloor = id == 2981 and HYJAL_RAID_PLACE[key]
                -- Outdoor Mount Hyjal can still report map 2482. Raid area names
                -- and the Hyjal Summit zone name are the signs the player is inside.
                if outdoors and not isInstanceName and not hyjalFloor then
                    id = nil
                elseif outdoors and mapName and mapName == key and not hyjalFloor then
                    id = nil
                end
                if id and GetArtEntry(id) then
                    return id
                end
            end
        end
    end
    return nil
end

local function ReadText(fn)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn)
    return ok and Safe.String(value) or nil
end

local function PlayerPlaceNames()
    return ReadText(GetSubZoneText), ReadText(GetMinimapZoneText), ReadText(GetRealZoneText), ReadText(GetInstanceInfo)
end

local function FloorFromName(instanceID, name)
    local want = NormalizePlace(name)
    if not want then
        return nil
    end
    local art = GetArtEntry(instanceID)
    local names = art and art.names
    if type(names) ~= "table" then
        return nil
    end
    for i = 1, #names do
        local have = NormalizePlace(names[i])
        if have and (have == want or string_find(want, have, 1, true) or string_find(have, want, 1, true)) then
            return i
        end
    end
    return nil
end

local function PlayerZ()
    if type(UnitPosition) ~= "function" then
        return nil
    end
    local ok, _, _, z = pcall(UnitPosition, "player")
    return ok and Safe.Number(z) or nil
end

local function FloorFromCuts(instanceID, z, maxFloor)
    local meta = ns.DungeonData and ns.DungeonData[instanceID]
    local cuts = meta and meta.cuts
    if not z or type(cuts) ~= "table" or #cuts == 0 then
        return nil
    end
    local floor = 1
    for i = 1, #cuts do
        if z >= cuts[i] then
            floor = i + 1
        end
    end
    if maxFloor and floor > maxFloor then
        floor = maxFloor
    end
    return floor
end

local function PlayerDungeonFloor(instanceID)
    local art = GetArtEntry(instanceID)
    local floorCount = art and art.floors and #art.floors or 0
    if floorCount < 1 then
        return 1
    end

    if C_Map and C_Map.GetBestMapForUnit then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and Safe.Number(mapID) or nil
        local mapped = mapID and UIMAP_FLOOR[mapID]
        if mapped and mapped[1] == instanceID and mapped[2] <= floorCount then
            return mapped[2]
        end
    end

    local subZone, miniZone, zone, instanceName = PlayerPlaceNames()
    local named = FloorFromName(instanceID, subZone) or FloorFromName(instanceID, miniZone) or FloorFromName(instanceID, zone)
    if named then
        return named
    end

    local z = PlayerZ()
    local place = NormalizePlace(subZone) or NormalizePlace(miniZone) or NormalizePlace(zone) or NormalizePlace(instanceName) or ""
    local upper = string_find(place, "upperblackrock", 1, true) ~= nil
    local lower = string_find(place, "lowerblackrock", 1, true) ~= nil

    -- Stadium sits above the lower floors. Height separates it even when the
    -- room name is missing, because upper and lower share instance 229.
    if instanceID == 2292 and z then
        if z >= 104.9 then
            return 3
        end
        if z >= 88 then
            return 2
        end
        return 1
    end
    if instanceID == 2291 and z then
        local lowerFloor = FloorFromCuts(instanceID, z, 6)
        if lowerFloor then
            return lowerFloor
        end
    end

    local cutFloor = FloorFromCuts(instanceID, z, floorCount)
    if cutFloor and cutFloor >= 1 and cutFloor <= floorCount then
        return cutFloor
    end

    if type(GetCurrentMapDungeonLevel) == "function" then
        local ok, level = pcall(GetCurrentMapDungeonLevel)
        level = ok and Safe.Number(level) or nil
        if level and level >= 1 and level <= floorCount then
            return level
        end
    end

    if art and art.start and art.start >= 1 and art.start <= floorCount then
        return art.start
    end
    return 1
end

function Dungeon.PlayerInstanceID()
    return CurrentDungeonID and CurrentDungeonID() or nil
end

function Dungeon.Open(instanceID, floor)
    local db = ns.GetDB().dungeon
    if db.enabled == false then
        ns.Print("Dungeon Maps is disabled in /xmaps.")
        return
    end
    holdWorldMap = false
    if WorldMapFrame and not WorldMapFrame:IsShown() then
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        state.switching = true
        if _G.ToggleWorldMap then
            pcall(_G.ToggleWorldMap)
        else
            WorldMapFrame:Show()
        end
        state.switching = false
    end
    local f = EnsureEmbedded()
    if not f then
        ns.Print("Open the World Map first to view Dungeon Maps.")
        return
    end
    if not instanceID then
        instanceID = CurrentDungeonID()
    end
    if instanceID and GetArtEntry(instanceID) then
        state.instanceID = instanceID
        if CurrentDungeonID() == instanceID then
            state.floorIndex = PlayerDungeonFloor(instanceID)
        elseif floor then
            state.floorIndex = floor
        else
            state.floorIndex = 1
        end
        state.bossIndex = nil
    elseif not state.instanceID then
        local dList = SortedInstances()
        state.instanceID = dList[1] and dList[1].id or nil
        state.floorIndex = 1
    end
    state.showSidebar = false
    -- Pre-select the target instance/category before mounting so DungeonHub never flashes Dungeons -> Deadmines.
    if ns.DungeonHub and ns.DungeonHub.OpenInstance and state.instanceID then
        ns.DungeonHub.OpenInstance(state.instanceID, state.floorIndex)
    end
    -- Dungeon maps live on the Xius Dungeons tab, not over the world canvas.
    if ns.WorldMap and ns.WorldMap.ShowMapSuiteTab then
        ns.WorldMap.ShowMapSuiteTab("loot")
    end
    if ns.DungeonHub and ns.DungeonHub.OpenInstance then
        ns.DungeonHub.OpenInstance(state.instanceID, state.floorIndex)
    end
end

function Dungeon.IsOpen()
    return hostFrame and hostFrame:IsShown() and true or false
end

function Dungeon.MouseOverChrome()
    local frames = { hostFrame, refs.floorMenu, refs.topBar, refs.routesBtn, refs.floorDropBtn }
    for i = 1, #frames do
        local frame = frames[i]
        if frame and frame.IsShown then
            local okShown, shown = pcall(frame.IsShown, frame)
            if okShown and shown and not Safe.IsSecret(shown) then
                local over = false
                if type(MouseIsOver) == "function" then
                    local okOver, hit = pcall(MouseIsOver, frame)
                    over = okOver and hit and not Safe.IsSecret(hit)
                elseif frame.IsMouseOver then
                    local okOver, hit = pcall(frame.IsMouseOver, frame)
                    over = okOver and hit and not Safe.IsSecret(hit)
                end
                if over then
                    return true
                end
            end
        end
    end
    return false
end

function Dungeon.SuspendForTab()
    if hostFrame and hostFrame:IsShown() then
        hostFrame:Hide()
        return true
    end
    return false
end

function Dungeon.ResumeFromTab()
    -- Dungeon maps stay on the Xius Dungeons tab. Returning to Map leaves the world canvas clear.
    if hostFrame then
        hostFrame:Hide()
    end
    return false
end

function Dungeon.GetBossList()
    if not Dungeon.IsOpen() then
        return {}, nil, {}
    end
    local enc = ns.DungeonEncounters and ns.DungeonEncounters[state.instanceID]
    return (enc and enc.list) or {}, state.bossIndex, state.badgeByEncIdx or {}
end

function Dungeon.SelectBoss(index)
    index = Safe.Number(index)
    if not index then
        return
    end
    state.bossIndex = index
    if hostFrame and hostFrame:IsShown() then
        RenderMap(false)
    end
end

function Dungeon.GetActiveInstanceID()
    return state.instanceID
end

function Dungeon.OpenBossLoot(encIdx)
    local instID = state.instanceID
    if not instID then
        return false
    end
    local idx = Safe.Number(encIdx) or state.bossIndex or 1
    state.bossIndex = idx
    if ns.WorldMap and ns.WorldMap.ShowMapSuiteTab then
        ns.WorldMap.ShowMapSuiteTab("loot")
    end
    if ns.DungeonHub and ns.DungeonHub.OpenInstance then
        ns.DungeonHub.OpenInstance(instID, state.floorIndex, idx)
        if ns.DungeonHub.OnMapBoss then
            ns.DungeonHub.OnMapBoss(instID, idx)
        end
        return true
    end
    return false
end

local lootSourceRegistered = false
local function RegisterLootSource()
    -- Encounter loot is merged by XiusMaps Dungeon\LootData.lua.
    lootSourceRegistered = true
end

function Dungeon.AttachMap(parent, instanceID, floor)
    if type(parent) ~= "table" then
        return false
    end
    local f = EnsureEmbedded()
    if not f then
        return false
    end
    local alreadyShown = f:GetParent() == parent and f:IsShown()
    local changed = instanceID and state.instanceID ~= instanceID
    f:SetParent(parent)
    f:ClearAllPoints()
    f:SetAllPoints(parent)
    f:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 4)
    if refs.bg then
        refs.bg:ClearAllPoints()
        refs.bg:SetAllPoints(f)
        refs.bg:Show()
    end
    if changed then
        state.instanceID = instanceID
        state.floorIndex = floor or 1
    elseif floor then
        state.floorIndex = floor
    end
    state.showSidebar = false
    if refs.backBtn then
        refs.backBtn:Hide()
    end
    if refs.dungeonsBtn then
        refs.dungeonsBtn:Hide()
    end
    if refs.floorDropBtn and refs.topBar then
        refs.floorDropBtn:ClearAllPoints()
        refs.floorDropBtn:SetPoint("LEFT", refs.topBar, "LEFT", 8, 0)
    end
    f:Show()
    UpdatePanelLayout()
    RenderMap(changed or not alreadyShown)
    return true
end

function Dungeon.HideMap()
    if hostFrame then
        hostFrame:Hide()
    end
end

function Dungeon.SetFloor(floor)
    floor = Safe.Number(floor)
    if not floor then
        return
    end
    state.floorIndex = floor
    if hostFrame and hostFrame:IsShown() then
        RenderMap(false)
    end
end

function Dungeon.Toggle()
    if ns.DungeonHub and ns.DungeonHub.IsMounted and ns.DungeonHub.IsMounted() then
        if ns.WorldMap and ns.WorldMap.ShowMapSuiteTab then
            ns.WorldMap.ShowMapSuiteTab("map")
        end
        return
    end
    Dungeon.Open(nil)
end

function Dungeon.Refresh()
    if hostFrame and hostFrame:IsShown() then
        RenderMap(false)
    end
end

function Dungeon.ResetPosition()
    ResetView()
    if hostFrame and hostFrame:IsShown() then
        ApplyCanvasTransform()
    end
end

local mapWatch = CreateFrame("Frame")
local mapWatchInInstance = false
mapWatch:RegisterEvent("PLAYER_LOGIN")
mapWatch:RegisterEvent("ADDON_LOADED")
mapWatch:RegisterEvent("ZONE_CHANGED_NEW_AREA")
mapWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
mapWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
mapWatch:RegisterEvent("WORLD_MAP_OPEN")

local function SyncMapWatchInstanceEvents()
    local inside, kind = false, nil
    if IsInInstance then
        local ok, a, b = pcall(IsInInstance)
        if ok then
            inside = a and true or false
            kind = (type(b) == "string") and b or nil
        end
    end
    local want = inside and (kind == "party" or kind == "raid")
    if want == mapWatchInInstance then
        return
    end
    mapWatchInInstance = want
    if want then
        pcall(mapWatch.RegisterEvent, mapWatch, "ZONE_CHANGED")
        pcall(mapWatch.RegisterEvent, mapWatch, "ZONE_CHANGED_INDOORS")
    else
        pcall(mapWatch.UnregisterEvent, mapWatch, "ZONE_CHANGED")
        pcall(mapWatch.UnregisterEvent, mapWatch, "ZONE_CHANGED_INDOORS")
    end
end

mapWatch:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_WorldMap" and name ~= "XiusMaps" then
        return
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        SyncMapWatchInstanceEvents()
    end
    if WorldMapFrame and not mapWatch.hooked then
        mapWatch.hooked = true
        ns.AfterWorldMapShow(function()
            holdWorldMap = false
            state.seenDungeon = CurrentDungeonID and CurrentDungeonID() or nil
            AutoOpenPlayerDungeon()
            QueueAutoOpen()
        end, "DungeonUI:AutoOpen")
        ns.AfterWorldMapHide(function()
            holdWorldMap = false
        end)
        if WorldMapFrame:IsShown() then
            QueueAutoOpen()
        end
    end
    if event == "WORLD_MAP_OPEN" then
        holdWorldMap = false
        AutoOpenPlayerDungeon()
        QueueAutoOpen()
        return
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_REGEN_ENABLED" then
        RegisterLootSource()
        RememberOutdoor()
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            holdWorldMap = false
        end
    end
    if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then
        if WorldMapFrame and WorldMapFrame:IsShown() then
            local id = CurrentDungeonID and CurrentDungeonID() or nil
            if id and id ~= state.seenDungeon then
                state.seenDungeon = id
                holdWorldMap = false
                QueueAutoOpen()
            elseif not id then
                state.seenDungeon = nil
            elseif not holdWorldMap then
                QueueAutoOpen()
            end
        end
    end
end)

function Dungeon.PrintDebug()
    local instName, instType, diffID, instID = "nil", "nil", "nil", "nil"
    if GetInstanceInfo then
        local ok, n, t, d, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok then
            instName = tostring(Safe.String(n) or "nil")
            instType = tostring(Safe.String(t) or "nil")
            diffID = tostring(Safe.Number(d) or "nil")
            instID = tostring(Safe.Number(id) or "nil")
        end
    end
    local realZone = ProbeValue(GetRealZoneText)
    local bestMap = "nil"
    if C_Map and C_Map.GetBestMapForUnit then
        local okM, mid = pcall(C_Map.GetBestMapForUnit, "player")
        bestMap = okM and tostring(Safe.Number(mid) or "nil") or "error"
    end
    local resolved = CurrentDungeonID and CurrentDungeonID() or nil
    local resText = "NO MATCH (GetArtEntry/alias/zone lookup returned nil)"
    if resolved then
        local meta = ns.DungeonData and ns.DungeonData[resolved]
        local hasArt = GetArtEntry(resolved) and true or false
        resText = string.format("MATCH id=%s name=%s hasArt=%s", tostring(resolved), tostring(meta and meta.name or "?"), tostring(hasArt))
    end
    local inCombat = (InCombatLockdown and InCombatLockdown()) and true or false
    ns.Print(string.format(
        "xmdebug | GetInstanceInfo: name=%s type=%s diff=%s id=%s | RealZone=%s | BestMap=%s | Resolved=%s | holdWorldMap=%s combat=%s queued=%s lastReason=%s",
        instName, instType, diffID, instID, realZone, bestMap, resText,
        tostring(holdWorldMap), tostring(inCombat), tostring(autoOpenQueued), tostring(state.lastAutoReason or "none")
    ))
end

_G.SLASH_XIUSMAPSDEBUG1 = "/xmdebug"
_G.SLASH_XIUSMAPSDEBUG2 = "/xmapdebug"
_G.SlashCmdList["XIUSMAPSDEBUG"] = function()
    Dungeon.PrintDebug()
end
