local _, ns = ...
ns.Flight = ns.Flight or {}
local Addon = ns.Flight
local Safe = ns.Safe
Addon.TaxiMap = {}
local TM = Addon.TaxiMap
local E = Addon.MapEngine

local min, max, abs, floor, log, exp = math.min, math.max, math.abs, math.floor, math.log, math.exp
local ipairs, pairs, next, unpack, pcall, type = ipairs, pairs, next, unpack, pcall, type
local tinsert, tremove, tconcat, wipe = table.insert, table.remove, table.concat, wipe
local format, strtrim = string.format, strtrim

local K = {
    WORLD = 947,
    CONT_KALIMDOR = 1414,
    CONT_EK = 1415,
    CONT_MAP = { [0] = 1415, [1] = 1414 },
    MAP_CONT = { [1415] = 0, [1414] = 1 },
    WHEEL_STEP = 0.32,
    ZOOM_RATE = 16,
    GLIDE_RATE = 12,
    YARDS_PER_SEC = 30,
    FREQUENT_FLYER_SPELL_ID = 1225490,
    FREQUENT_FLYER_SPEED_MULT = 1.2,
    WIN_W = 620, WIN_H = 760,               -- the one fixed (vertical) window size
    SEARCH_W = 135,                         -- compact search box
    ICON_TEX = "Interface\\TaxiFrame\\UI-Taxi-Icon-",
    MEDIA_DIR = ns.Media.flight,
    TEX_ROUTE_LINE = ns.Media.flight .. "RouteLine",
    TEX_ROUTE_CAP = ns.Media.flight .. "RouteCap",
    TEX_PIN_BACKDROP = ns.Media.flight .. "PinBackdrop",
    TEX_PIN_RING = ns.Media.flight .. "PinRing",
    TEX_PIN_GLOW = ns.Media.flight .. "PinGlow",
    -- Standardized dark-mode gold-trimmed palette (#111318 / #FFD100) matching World Map & Dungeon Maps
    WHITE = "Interface\\Buttons\\WHITE8X8",
    BG = { 0.0667, 0.0745, 0.0941 },        -- #111318 panels
    BAR = { 0.0667, 0.0745, 0.0941 },       -- #111318 standardized bars
    TRIM = { 0.68, 0.55, 0.18 },            -- #FFD100 muted gold 1px trim
    BG_DEEP = { 0.055, 0.063, 0.082 },      -- map well / inputs
    HEADER = { 0.0667, 0.0745, 0.0941 },    -- header bar
    RAISED = { 0.098, 0.110, 0.141 },       -- buttons
    BORDER = { 0.24, 0.27, 0.34 },          -- slate 1px borders
    GOLD = { 1, 0.8196, 0 },                -- #FFD100 accents
    BTN = { 0.098, 0.110, 0.141 },          -- control resting
    BTN_HOVER = { 0.145, 0.169, 0.220 },    -- control hover
    BTN_ACTIVE = { 0.196, 0.169, 0.078 },   -- control active
    SOFT_GOLD = { 1, 0.86, 0.38 },
    TEXT_BRIGHT = { 1, 1, 1 },
    TEXT = { 0.90, 0.91, 0.94 },
    MUTED = { 0.722, 0.753, 0.816 },
    FONT = (_G.XiusUI and _G.XiusUI.Media and _G.XiusUI.Media.font) or "Fonts\\FRIZQT__.TTF",
    LAND_PAD = 1.12,                        -- breathing room round the framed continent for curved paths, labels & corner pills
}
local UI = {}
local container, view, canvas

local camU, camV, camZoom = 0.5, 0.5, 1.0
local targetU, targetV, targetZoom = 0.5, 0.5, 1.0
local isDragging, dragMoved = false, false
local dragStartX, dragStartY, dragStartU, dragStartV = 0, 0, 0, 0

local currentContID, currentContMapID, currentOMNodeID
local currentU, currentV
local activeNodes, taxiByNodeID, taxiBySlot, omEdges, localizedNodeNames = {}, {}, {}, {}, {}
local hoveredNode
local activeRouteStops = {}
local searchFilter = ""
local isHandlingTaxiOpen = false

local pinPool, activePins = {}, {}
local routeLines, routeLinePool = {}, {}
local routeDots, routeDotPool = {}, {}
local hookedBlizzardButtons = {}

local function L(key)
    return (Addon.L and Addon.L[key]) or key
end

local function Clamp(x, lo, hi)
    return max(lo, min(hi, x))
end

local function ShortName(name)
    if not name then return "" end
    local s = name:match("^[^,]+") or name
    local i = s:find("，", 1, true)
    if i then s = s:sub(1, i - 1) end
    return strtrim(s)
end

local function NormalizeName(name)
    if not name then return "" end
    return strtrim(name):lower()
end

local function IsIgnoredNodeName(name)
    if not name or name == "" then return true end
    local lower = strtrim(name):lower()
    return lower:find("zzold", 1, true) ~= nil
        or lower:find("powderfuse", 1, true) ~= nil
        or lower:find("^unused") ~= nil
        or lower:find("^test ") ~= nil
end

local function RefreshLocalizedTaxiNames()
    if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return end
    local om = ns
    local omNodes = om and om.MapFlights and om.MapFlights.nodes
    for _, mapID in ipairs({ K.CONT_KALIMDOR, K.CONT_EK }) do
        local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
        if ok and type(list) == "table" then
            for _, info in ipairs(list) do
                if type(info) == "table" and info.nodeID and type(info.name) == "string" and info.name ~= "" then
                    if not IsIgnoredNodeName(info.name) then
                        localizedNodeNames[info.nodeID] = info.name
                        if omNodes and omNodes[info.nodeID] then
                            omNodes[info.nodeID][1] = info.name
                        end
                    end
                end
            end
        end
    end
end

local function FormatTime(sec)
    sec = max(1, floor(sec + 0.5))
    return format("%02d:%02d", floor(sec / 60), sec % 60)
end

local function FormatMoney(copperAmount)
    copperAmount = floor(tonumber(copperAmount) or 0)
    if copperAmount <= 0 then return "" end
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        local ok, str = pcall(C_CurrencyInfo.GetCoinTextureString, copperAmount)
        if ok and str and str ~= "" then return str end
    end
    if GetCoinTextureString then
        local ok, str = pcall(GetCoinTextureString, copperAmount)
        if ok and str and str ~= "" then return str end
    end
    local g = floor(copperAmount / 10000)
    local s = floor((copperAmount % 10000) / 100)
    local c = copperAmount % 100
    local parts = {}
    if g > 0 then
        parts[#parts + 1] = format("%d|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t", g)
    end
    if s > 0 or g > 0 then
        parts[#parts + 1] = format("%d|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t", s)
    end
    parts[#parts + 1] = format("%d|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t", c)
    return tconcat(parts, " ")
end

local function GetMeasuredLegTime(fromName, toName)
    local om = ns
    if not om or not om.GetModule or not fromName or not toName then return nil end
    local ok, mod = pcall(om.GetModule, om, "worldmap", true)
    local times = ok and mod and mod.db and mod.db.flightTimes
    return times and times[fromName .. "|" .. toName] or nil
end

local function DetectPlayerFactionBit()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction == "Alliance" then return 1 end
    if faction == "Horde" then return 2 end
    return 3
end

local function DetectPlayerClass()
    if UnitClass then
        local _, classFile = UnitClass("player")
        return classFile
    end
    return nil
end

local function IsOMNodeUsable(data, factionBit, playerClass)
    if not data then return false end
    if bit.band(data[5] or 3, factionBit) == 0 then return false end
    return not data[6] or data[6] == playerClass
end

local function CaptureTaxiButtonLook(slot)
    local btn = _G["TaxiButton" .. slot]
    if not btn or not btn.GetNormalTexture then return nil end
    local nt = btn:GetNormalTexture()
    if not nt then return nil end
    local atlas = nt.GetAtlas and nt:GetAtlas()
    if atlas and atlas ~= "" then
        return { atlas = atlas }
    end
    local tex = nt:GetTexture()
    if tex and tex ~= "" and tex ~= 0 then
        local ulx, uly, llx, lly, urx, ury, lrx, lry = nt:GetTexCoord()
        if ulx and urx and abs(urx - ulx) > 0.01 and abs(lly - uly) > 0.01 then
            return { texture = tex, coords8 = { ulx, uly, llx, lly, urx, ury, lrx, lry } }
        end
        return { texture = tex }
    end
    return nil
end

function TM.IsSafeNum(v)
    if type(v) ~= "number" then return false end
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, v)
        if not ok or sec then return false end
    end
    return v == v and v > -1e300 and v < 1e300
end

local function CursorInView()
    if not view or (view.IsForbidden and view:IsForbidden()) then
        return camU, camV, 0, 0, false
    end
    local scale = Safe.EffectiveScale(view)
    if not TM.IsSafeNum(scale) or scale <= 0 then
        return camU, camV, 0, 0, false
    end
    local cx, cy = Safe.CursorPosition()
    if not TM.IsSafeNum(cx) or not TM.IsSafeNum(cy) then
        return camU, camV, 0, 0, false
    end
    cx, cy = cx / scale, cy / scale
    local left, bottom, vw, vh = Safe.Rect(view)
    if not (TM.IsSafeNum(left) and TM.IsSafeNum(bottom) and TM.IsSafeNum(vw) and TM.IsSafeNum(vh) and vw > 0 and vh > 0) then
        return camU, camV, 0, 0, false
    end
    if cx < left or cx > (left + vw) or cy < bottom or cy > (bottom + vh) then
        return camU, camV, 0, 0, false
    end
    local W, H = E.Size()
    if not (TM.IsSafeNum(W) and TM.IsSafeNum(H) and W > 0 and H > 0 and TM.IsSafeNum(camZoom) and camZoom > 0) then
        return camU, camV, 0, 0, false
    end
    local rx = (cx - (left + vw * 0.5)) / vw
    local ry = ((bottom + vh * 0.5) - cy) / vh
    local baseScale = min(vw / W, vh / H) * camZoom
    if not TM.IsSafeNum(baseScale) or baseScale <= 0 then
        return camU, camV, 0, 0, false
    end
    local u = camU + (cx - (left + vw * 0.5)) / (W * baseScale)
    local v = camV + ((bottom + vh * 0.5) - cy) / (H * baseScale)
    if not (TM.IsSafeNum(u) and TM.IsSafeNum(v)) then
        return camU, camV, 0, 0, false
    end
    return u, v, rx, ry, true
end

local function WorldToViewPx(u, v)
    if not view or not (TM.IsSafeNum(u) and TM.IsSafeNum(v)) then return 0, 0 end
    local vw, vh = view:GetSize()
    if not (TM.IsSafeNum(vw) and TM.IsSafeNum(vh) and vw > 0 and vh > 0) then return 0, 0 end
    local W, H = E.Size()
    if not (TM.IsSafeNum(W) and TM.IsSafeNum(H) and W > 0 and H > 0) then return 0, 0 end
    local s = min(vw / W, vh / H) * camZoom
    return vw * 0.5 + (u - camU) * W * s, vh * 0.5 + (v - camV) * H * s
end

local function ClampCamera(u, v, z)
    local maxZ = Addon.Config.Get("maxZoom") or 48
    z = Clamp(z, 0.85, maxZ)
    local margin = 0.5 / max(1, z)
    u = Clamp(u, -0.15 + margin * 0.2, 1.15 - margin * 0.2)
    v = Clamp(v, -0.15 + margin * 0.2, 1.15 - margin * 0.2)
    return u, v, z
end

function TM.SetViewTarget(u, v, z, instant, keepAnchor)
    if not keepAnchor then UI.zoomAnchor = nil end
    u, v, z = ClampCamera(u or targetU, v or targetV, z or targetZoom)
    targetU, targetV, targetZoom = u, v, z
    if instant then
        UI.zoomAnchor = nil
        camU, camV, camZoom = u, v, z
        TM.ApplyCamera()
    end
end

-- Window size (supports normal vs Maximize/Restore toggle)
function TM.WindowSize()
    local screenW = UIParent and UIParent:GetWidth()
    local screenH = UIParent and UIParent:GetHeight()
    if UI.maximized then
        local mw = (TM.IsSafeNum(screenW) and screenW > 0) and min(1240, floor(screenW * 0.88)) or 1100
        local mh = (TM.IsSafeNum(screenH) and screenH > 0) and min(860, floor(screenH * 0.88)) or 780
        return max(K.WIN_W, mw), max(540, mh)
    end
    local h = K.WIN_H
    if TM.IsSafeNum(screenH) and screenH > 0 then h = min(h, floor(screenH * 0.94)) end
    return K.WIN_W, max(480, h)
end

-- size of the map well; before the first layout pass it is worked out from the window size
local function ViewSize()
    local vw, vh = 0, 0
    if view then vw, vh = view:GetSize() end
    if not (TM.IsSafeNum(vw) and vw > 0 and TM.IsSafeNum(vh) and vh > 0) then
        local w, h = TM.WindowSize()
        vw, vh = w - 22, h - 148    -- (minus the title, both bars, status bar and margins)
    end
    return vw, vh
end

function TM.ZoomToRect(l, r, t, b, pad, instant)
    if not (TM.IsSafeNum(l) and TM.IsSafeNum(r) and TM.IsSafeNum(t) and TM.IsSafeNum(b) and view) then return end
    pad = pad or 1.12
    local vw, vh = ViewSize()
    local W, H = E.Size()
    local base = min(vw / W, vh / H)
    local rw = max(0.01, (r - l) * W * pad)
    local rh = max(0.01, (b - t) * H * pad)
    local z = min(vw / rw, vh / rh) / max(0.001, base)
    TM.SetViewTarget((l + r) * 0.5, (t + b) * 0.5, z, instant)
end

function TM.ZoomToHere(instant)
    local defZ = Addon.Config.Get("defaultZoom") or 4.2
    if currentU and currentV then
        TM.SetViewTarget(currentU, currentV, defZ, instant)
    elseif currentContMapID then
        local l, r, t, b = E.Rect(currentContMapID)
        if l then
            TM.ZoomToRect(l, r, t, b, 1.05, instant)
        end
    else
        TM.SetViewTarget(0.5, 0.5, 1.0, instant)
    end
end

-- Full-continent overview rectangle: union of the continent's zones AND every active flight node
-- on that continent so every flight node, curved flight path, and timer is visible at once.
local function ContinentLandRect(contMapID)
    if E.ContinentOverviewRect then
        local l, r, t, b = E.ContinentOverviewRect(contMapID, activeNodes)
        if l then return l, r, t, b end
    end
    return E.Rect(contMapID)
end

-- Continent view, like Blizzard's own flight map: the active continent (Kalimdor or Eastern Kingdoms)
-- centred and sized to fill the map well.
function TM.ZoomToContinent(instant, contMapID)
    local mapID = contMapID or currentContMapID or K.CONT_EK
    UI.selectedContID = mapID
    UI.selectedZoneName = nil
    UI.inWorldView = false
    local l, r, t, b = ContinentLandRect(mapID)
    if l then
        TM.ZoomToRect(l, r, t, b, K.LAND_PAD, instant)
    else
        TM.SetViewTarget(0.5, 0.5, 1.65, instant)
    end
    if UI.UpdateNavBar then UI.UpdateNavBar() end
end

function TM.ZoomToWorld(instant)
    UI.inWorldView = true
    UI.selectedZoneName = nil
    TM.SetViewTarget(0.5, 0.5, 1.0, instant)
    if UI.UpdateNavBar then UI.UpdateNavBar() end
end

-- Opening the map (or resetting the window): the continent framed at once, and once more a frame
-- later when the window has its real size, so the framing is exact whatever the window size.
function TM.FrameContinent()
    TM.ZoomToContinent(true)
    C_Timer.After(0, function()
        if TaxiFrame and TaxiFrame:IsShown() and view and Addon.Config.Get("enabled") and not isDragging then
            TM.ZoomToContinent(true)
        end
    end)
end

-- right-click on the map: back to the framed continent
function TM.ResetZoom()
    TM.ZoomToContinent(false)
end

local function EnsureOMGraph()
    if next(omEdges) then return end
    local om = ns
    local paths = om and om.MapFlights and om.MapFlights.paths
    if not paths then return end
    for _, path in ipairs(paths) do
        local a, b = path[1], path[2]
        if a and b then
            omEdges[a] = omEdges[a] or {}
            omEdges[a][#omEdges[a] + 1] = { b, path }
        end
    end
end

local function FindShortestOMRoute(fromID, toID)
    if not fromID or not toID or fromID == toID then return nil end
    EnsureOMGraph()
    local om = ns
    local omNodes = om and om.MapFlights and om.MapFlights.nodes
    if not omNodes or not omNodes[fromID] or not omNodes[toID] then return nil end
    if omNodes[fromID][2] ~= omNodes[toID][2] then return nil end

    local factionBit = DetectPlayerFactionBit()
    local playerClass = DetectPlayerClass()
    local dist, prev, via, done = { [fromID] = 0 }, {}, {}, {}

    while true do
        local best, bd
        for id, d in pairs(dist) do
            if not done[id] and (not bd or d < bd) then
                best, bd = id, d
            end
        end
        if not best or best == toID then break end
        done[best] = true
        for _, edge in ipairs(omEdges[best] or {}) do
            local nxt, path = edge[1], edge[2]
            local nData = omNodes[nxt]
            if IsOMNodeUsable(nData, factionBit, playerClass) then
                local nd = bd + (path[3] or 1000)
                if not dist[nxt] or nd < dist[nxt] then
                    dist[nxt], prev[nxt], via[nxt] = nd, best, path
                end
            end
        end
    end

    if not via[toID] then return nil end
    local legs = {}
    local cur = toID
    local guard = 0
    while cur ~= fromID and guard < 30 do
        tinsert(legs, 1, via[cur])
        cur = prev[cur]
        guard = guard + 1
    end
    return legs
end

local function BuildFlightNodes()
    RefreshLocalizedTaxiNames()

    wipe(activeNodes)
    wipe(taxiByNodeID)
    wipe(taxiBySlot)
    currentOMNodeID = nil
    currentU, currentV = nil, nil
    currentContID = nil
    currentContMapID = nil

    local om = ns
    local flights = om and om.MapFlights
    local omNodes = flights and flights.nodes or {}
    local factionBit = DetectPlayerFactionBit()
    local playerClass = DetectPlayerClass()
    local showUnlearned = Addon.Config.Get("showUnlearned")

    if C_Map and C_Map.GetBestMapForUnit then
        local mapID = C_Map.GetBestMapForUnit("player")
        local guard = 0
        while mapID and mapID ~= K.WORLD and guard < 10 do
            if mapID == K.CONT_EK or mapID == K.CONT_KALIMDOR then
                currentContMapID = mapID
                currentContID = K.MAP_CONT[mapID]
                break
            end
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
            mapID = info and info.parentMapID
            guard = guard + 1
        end
    end

    local numTaxi = (NumTaxiNodes and NumTaxiNodes()) or 0

    for i = 1, numTaxi do
        local nType = TaxiNodeGetType(i)
        local nName = TaxiNodeName(i)
        if nType == "CURRENT" then
            if not currentContID and nName then
                local norm = NormalizeName(nName)
                local short = NormalizeName(ShortName(nName))
                for id, data in pairs(omNodes) do
                    if IsOMNodeUsable(data, factionBit, playerClass) then
                        local locName = localizedNodeNames[id] or data[1]
                        if NormalizeName(locName) == norm or NormalizeName(ShortName(locName)) == short then
                            currentContID = data[2]
                            currentContMapID = K.CONT_MAP[currentContID]
                            break
                        end
                    end
                end
            end
            break
        end
    end

    if not currentContMapID then
        currentContMapID = K.CONT_EK
        currentContID = 0
    end

    local cl, cr, ct, cb = E.Rect(currentContMapID)
    if not cl then cl, cr, ct, cb = 0.5, 0.95, 0.05, 0.95 end

    local usedOMNodes = {}
    local rawSlots = {}

    for i = 1, numTaxi do
        local name = TaxiNodeName(i) or ("Flight Point " .. i)
        local nType = TaxiNodeGetType(i) or "UNREACHABLE"

        if not IsIgnoredNodeName(name) and nType ~= "NONE" then
            local tx, ty = TaxiNodePosition(i)
            tx, ty = tx or 0.5, ty or 0.5

            local fallbackU = cl + tx * (cr - cl)
            local fallbackV = ct + (1 - ty) * (cb - ct)

            local matchedID, matchedData
            local norm = NormalizeName(name)
            local short = NormalizeName(ShortName(name))
            local bestExactDist = 999999
            local bestShortDist = 999999

            for id, data in pairs(omNodes) do
                if not usedOMNodes[id] and data[2] == currentContID and IsOMNodeUsable(data, factionBit, playerClass) then
                    local locName = localizedNodeNames[id] or data[1]
                    local dNorm = NormalizeName(locName)
                    local dShort = NormalizeName(ShortName(locName))
                    local enNorm = NormalizeName(data[1])
                    local enShort = NormalizeName(ShortName(data[1]))
                    if dNorm == norm or enNorm == norm then
                        local u, v = E.FromYards(data[2], data[3], data[4])
                        local d = u and ((u - fallbackU) ^ 2 + (v - fallbackV) ^ 2) or 0
                        if d < bestExactDist then
                            bestExactDist = d
                            matchedID, matchedData = id, data
                        end
                    elseif bestExactDist == 999999 and (dShort == short or enShort == short) then
                        local u, v = E.FromYards(data[2], data[3], data[4])
                        local d = u and ((u - fallbackU) ^ 2 + (v - fallbackV) ^ 2) or 0
                        if d < bestShortDist then
                            bestShortDist = d
                            matchedID, matchedData = id, data
                        end
                    end
                end
            end

            if matchedID then
                usedOMNodes[matchedID] = true
                localizedNodeNames[matchedID] = name
            end

            rawSlots[#rawSlots + 1] = {
                slot = i,
                name = name,
                nType = nType,
                fallbackU = fallbackU,
                fallbackV = fallbackV,
                matchedID = matchedID,
                matchedData = matchedData,
            }
        end
    end

    for _, entry in ipairs(rawSlots) do
        if not entry.matchedID then
            local bestID, bestData
            local bestDist = 999999
            for id, data in pairs(omNodes) do
                if not usedOMNodes[id] and data[2] == currentContID and IsOMNodeUsable(data, factionBit, playerClass) then
                    local u, v = E.FromYards(data[2], data[3], data[4])
                    if u and v then
                        local d = (u - entry.fallbackU) ^ 2 + (v - entry.fallbackV) ^ 2
                        if d < 0.0035 and d < bestDist then
                            bestDist = d
                            bestID, bestData = id, data
                        end
                    end
                end
            end
            if bestID then
                entry.matchedID = bestID
                entry.matchedData = bestData
                usedOMNodes[bestID] = true
                localizedNodeNames[bestID] = entry.name
            end
        end

        local matchedID = entry.matchedID
        local matchedData = entry.matchedData
        local u, v = entry.fallbackU, entry.fallbackV
        if matchedData then
            local mu, mv = E.FromYards(matchedData[2], matchedData[3], matchedData[4])
            if mu and mv then u, v = mu, mv end
        end

        local btnLook = CaptureTaxiButtonLook(entry.slot)
        if entry.nType == "DISTANT" and btnLook then
            UI.capturedDistantLook = btnLook
        end

        local displayName = (matchedID and localizedNodeNames[matchedID]) or entry.name
        local node = {
            slot = entry.slot,
            omID = matchedID,
            name = displayName,
            omName = matchedData and matchedData[1] or displayName,
            shortName = ShortName(displayName),
            state = entry.nType,
            contID = currentContID,
            u = u,
            v = v,
            cost = 0,
            isTaxiSlot = true,
            btnLook = btnLook,
        }

        if entry.nType == "CURRENT" then
            currentU, currentV = u, v
            currentOMNodeID = matchedID
        end

        taxiBySlot[entry.slot] = node
        if matchedID then
            taxiByNodeID[matchedID] = node
        end

        if entry.nType == "CURRENT" or entry.nType == "REACHABLE" then
            activeNodes[#activeNodes + 1] = node
        elseif showUnlearned and matchedID ~= nil then
            activeNodes[#activeNodes + 1] = node
        end
    end

    if showUnlearned then
        for id, data in pairs(omNodes) do
            if not usedOMNodes[id] and IsOMNodeUsable(data, factionBit, playerClass) then
                local locName = localizedNodeNames[id] or data[1]
                if not IsIgnoredNodeName(locName) then
                    local u, v = E.FromYards(data[2], data[3], data[4])
                    if u and v then
                        local candShort = NormalizeName(ShortName(locName))
                        local duplicate = false
                        for _, existing in ipairs(activeNodes) do
                            if existing.contID == data[2] and NormalizeName(existing.shortName) == candShort then
                                local d2 = (existing.u - u) ^ 2 + (existing.v - v) ^ 2
                                if d2 < 0.00001 then
                                    duplicate = true
                                    break
                                end
                            end
                        end
                        if not duplicate then
                            local node = {
                                slot = nil,
                                omID = id,
                                name = locName,
                                omName = data[1],
                                shortName = ShortName(locName),
                                state = "UNLEARNED",
                                contID = data[2],
                                u = u,
                                v = v,
                                cost = 0,
                                isTaxiSlot = false,
                                btnLook = UI.capturedDistantLook,
                            }
                            activeNodes[#activeNodes + 1] = node
                            taxiByNodeID[id] = node
                        end
                    end
                end
            end
        end
    end
end

local function FindOMPath(idA, idB)
    local om = ns
    local paths = om and om.MapFlights and om.MapFlights.paths
    if not paths or not idA or not idB then return nil end
    for _, p in ipairs(paths) do
        if (p[1] == idA and p[2] == idB) or (p[1] == idB and p[2] == idA) then
            return p
        end
    end
    return nil
end

local function AcquireLine(pool, parent, layer, subLevel)
    local line = tremove(pool)
    if not line then
        line = parent:CreateLine(nil, layer or "ARTWORK", nil, subLevel or 0)
        line:SetTexture(K.TEX_ROUTE_LINE)
    end
    line:SetDrawLayer(layer or "ARTWORK", subLevel or 0)
    line:Show()
    return line
end

local function ReleaseLines(list, pool)
    for i = #list, 1, -1 do
        local l = list[i]
        l:Hide()
        pool[#pool + 1] = l
        list[i] = nil
    end
end

local function AcquireDot(parent, layer, subLevel)
    local dot = tremove(routeDotPool)
    if not dot then
        dot = parent:CreateTexture(nil, layer or "OVERLAY", nil, subLevel or 6)
        dot:SetTexture(K.TEX_ROUTE_CAP)
    end
    dot:SetDrawLayer(layer or "OVERLAY", subLevel or 6)
    dot:Show()
    routeDots[#routeDots + 1] = dot
    return dot
end

local function ReleaseDots()
    for i = #routeDots, 1, -1 do
        local d = routeDots[i]
        d:Hide()
        routeDotPool[#routeDotPool + 1] = d
        routeDots[i] = nil
    end
end

local function ChaikinSmooth(xs, ys, iterations)
    local n = #xs
    if n < 3 then return xs, ys end

    local curX, curY = xs, ys
    for _ = 1, (iterations or 2) do
        local count = #curX
        if count < 3 then break end
        local nextX, nextY = { curX[1] }, { curY[1] }
        local out = 1
        for i = 1, count - 1 do
            local x1, y1 = curX[i], curY[i]
            local x2, y2 = curX[i + 1], curY[i + 1]
            if i > 1 then
                out = out + 1
                nextX[out] = x1 * 0.75 + x2 * 0.25
                nextY[out] = y1 * 0.75 + y2 * 0.25
            end
            if i < count - 1 then
                out = out + 1
                nextX[out] = x1 * 0.25 + x2 * 0.75
                nextY[out] = y1 * 0.25 + y2 * 0.75
            end
        end
        out = out + 1
        nextX[out] = curX[count]
        nextY[out] = curY[count]
        curX, curY = nextX, nextY
    end
    return curX, curY
end

local function BuildSmoothScreenPoints(contID, pts, uStart, vStart, uEnd, vEnd)
    local rawX, rawY = {}, {}
    local count = 0

    if pts and #pts >= 4 then
        local total = #pts
        local minDistSq = 2.5 * 2.5
        for k = 1, total - 1, 2 do
            local u, v = E.FromYards(contID, pts[k], pts[k + 1])
            if u and v then
                local sx, sy = WorldToViewPx(u, v)
                local isLast = (k >= total - 1)
                if count == 0 or isLast then
                    count = count + 1
                    rawX[count], rawY[count] = sx, sy
                else
                    local dx = sx - rawX[count]
                    local dy = sy - rawY[count]
                    if (dx * dx + dy * dy) >= minDistSq then
                        count = count + 1
                        rawX[count], rawY[count] = sx, sy
                    end
                end
            end
        end
    elseif uStart and vStart and uEnd and vEnd then
        local sx1, sy1 = WorldToViewPx(uStart, vStart)
        local sx2, sy2 = WorldToViewPx(uEnd, vEnd)
        rawX[1], rawY[1] = sx1, sy1
        rawX[2], rawY[2] = sx2, sy2
        count = 2
    end

    if count < 2 then return nil, nil end
    if count == 2 then return rawX, rawY end

    local smX, smY = ChaikinSmooth(rawX, rawY, 2)
    local smCount = #smX
    local outX, outY = { smX[1] }, { smY[1] }
    local out = 1
    local decimateSq = 3.0 * 3.0
    for i = 2, smCount - 1 do
        local dx = smX[i] - outX[out]
        local dy = smY[i] - outY[out]
        if (dx * dx + dy * dy) >= decimateSq then
            out = out + 1
            outX[out], outY[out] = smX[i], smY[i]
        end
    end
    out = out + 1
    outX[out], outY[out] = smX[smCount], smY[smCount]
    return outX, outY
end

local function DrawLegPolyline(routeRoot, contID, pts, uStart, vStart, uEnd, vEnd, coreWidth, r, g, b, borderR, borderG, borderB)
    local xs, ys = BuildSmoothScreenPoints(contID, pts, uStart, vStart, uEnd, vEnd)
    if not xs or #xs < 2 then return end

    -- RouteLine.tga and RouteCap.tga have a 68% solid core with 16% smooth AA feather on each side.
    local coreThick = coreWidth / 0.68
    local borderThick = (coreWidth + 2.4) / 0.68
    local br, bg, bb = borderR or 0.09, borderG or 0.05, borderB or 0.02
    local n = #xs

    for i = 1, n - 1 do
        local x1, y1 = xs[i], ys[i]
        local x2, y2 = xs[i + 1], ys[i + 1]

        local border = AcquireLine(routeLinePool, routeRoot, "OVERLAY", 1)
        border:SetThickness(borderThick)
        border:SetVertexColor(br, bg, bb, 1.0)
        border:SetStartPoint("TOPLEFT", view, x1, -y1)
        border:SetEndPoint("TOPLEFT", view, x2, -y2)
        routeLines[#routeLines + 1] = border

        local core = AcquireLine(routeLinePool, routeRoot, "OVERLAY", 3)
        core:SetThickness(coreThick)
        core:SetVertexColor(r, g, b, 1.0)
        core:SetStartPoint("TOPLEFT", view, x1, -y1)
        core:SetEndPoint("TOPLEFT", view, x2, -y2)
        routeLines[#routeLines + 1] = core
    end

    -- Smooth circular caps at every vertex ensure seamless rounded bends and endcaps.
    for i = 1, n do
        local vx, vy = xs[i], ys[i]

        local bCap = AcquireDot(routeRoot, "OVERLAY", 1)
        bCap:SetSize(borderThick, borderThick)
        bCap:SetVertexColor(br, bg, bb, 1.0)
        bCap:ClearAllPoints()
        bCap:SetPoint("CENTER", view, "TOPLEFT", vx, -vy)

        local cCap = AcquireDot(routeRoot, "OVERLAY", 3)
        cCap:SetSize(coreThick, coreThick)
        cCap:SetVertexColor(r, g, b, 1.0)
        cCap:ClearAllPoints()
        cCap:SetPoint("CENTER", view, "TOPLEFT", vx, -vy)
    end
end

function TM.UpdateRoutes()
    local routeRoot = E.RouteRoot()
    if not routeRoot or not view then return end

    ReleaseLines(routeLines, routeLinePool)
    ReleaseDots()
    wipe(activeRouteStops)

    if not hoveredNode or hoveredNode.state == "CURRENT" then
        return
    end

    local coreWidth = Clamp(2.2 + log(max(1, camZoom)) * 0.48, 2.2, 3.6)

    if hoveredNode.isTaxiSlot and hoveredNode.state == "REACHABLE" and GetNumRoutes then
        local slot = hoveredNode.slot
        local hops = GetNumRoutes(slot) or 0
        if hops > 0 and hops < 50 then
            for h = 1, hops do
                local s1 = TaxiGetNodeSlot(slot, h, true)
                local s2 = TaxiGetNodeSlot(slot, h, false)
                local n1, n2 = taxiBySlot[s1], taxiBySlot[s2]
                if n1 and n2 then
                    if h > 1 then
                        activeRouteStops[n1] = h - 1
                        local wx, wy = WorldToViewPx(n1.u, n1.v)
                        local dotBg = AcquireDot(routeRoot, "OVERLAY", 4)
                        dotBg:SetSize(13, 13)
                        dotBg:SetVertexColor(0.067, 0.075, 0.094, 1.0)
                        dotBg:ClearAllPoints()
                        dotBg:SetPoint("CENTER", view, "TOPLEFT", wx, -wy)

                        local dotCore = AcquireDot(routeRoot, "OVERLAY", 5)
                        dotCore:SetSize(8.5, 8.5)
                        dotCore:SetVertexColor(1.0, 0.82, 0.0, 1.0)
                        dotCore:ClearAllPoints()
                        dotCore:SetPoint("CENTER", view, "TOPLEFT", wx, -wy)
                    end
                    local omPath = FindOMPath(n1.omID, n2.omID)
                    DrawLegPolyline(routeRoot, n1.contID, omPath and omPath[5], n1.u, n1.v, n2.u, n2.v, coreWidth, 1.0, 0.82, 0.0, 0.067, 0.075, 0.094)
                end
            end
        end
    elseif currentOMNodeID and hoveredNode.omID and hoveredNode.contID == currentContID then
        local legs = FindShortestOMRoute(currentOMNodeID, hoveredNode.omID)
        if legs and #legs > 0 then
            for idx, path in ipairs(legs) do
                if idx > 1 then
                    local stopNode = taxiByNodeID[path[1]]
                    if stopNode then
                        activeRouteStops[stopNode] = idx - 1
                        local wx, wy = WorldToViewPx(stopNode.u, stopNode.v)
                        local dotBg = AcquireDot(routeRoot, "OVERLAY", 4)
                        dotBg:SetSize(13, 13)
                        dotBg:SetVertexColor(0.067, 0.075, 0.094, 1.0)
                        dotBg:ClearAllPoints()
                        dotBg:SetPoint("CENTER", view, "TOPLEFT", wx, -wy)

                        local dotCore = AcquireDot(routeRoot, "OVERLAY", 5)
                        dotCore:SetSize(8.5, 8.5)
                        dotCore:SetVertexColor(1.0, 0.82, 0.0, 1.0)
                        dotCore:ClearAllPoints()
                        dotCore:SetPoint("CENTER", view, "TOPLEFT", wx, -wy)
                    end
                end
                DrawLegPolyline(routeRoot, hoveredNode.contID, path[5], nil, nil, nil, nil, coreWidth * 0.92, 1.0, 0.82, 0.0, 0.067, 0.075, 0.094)
            end
        end
    end
end

local function HasFrequentFlyerPerk()
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, K.FREQUENT_FLYER_SPELL_ID)
        if ok and known then return true end
    end
    if IsSpellKnownOrOverridesKnown then
        local ok, known = pcall(IsSpellKnownOrOverridesKnown, K.FREQUENT_FLYER_SPELL_ID)
        if ok and known then return true end
    end
    if IsSpellKnown then
        local ok, known = pcall(IsSpellKnown, K.FREQUENT_FLYER_SPELL_ID)
        if ok and known then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, K.FREQUENT_FLYER_SPELL_ID)
        if ok and known then return true end
    end
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, K.FREQUENT_FLYER_SPELL_ID)
        if ok and aura then return true end
    end
    return false
end

local function GetEstimatedFlightSpeed()
    return HasFrequentFlyerPerk() and (K.YARDS_PER_SEC * K.FREQUENT_FLYER_SPEED_MULT) or K.YARDS_PER_SEC
end

local function GetRouteSummary(node)
    if not node or not node.isTaxiSlot or node.state ~= "REACHABLE" or not GetNumRoutes then
        return nil, nil, nil
    end
    local slot = node.slot
    local hops = GetNumRoutes(slot) or 0
    if hops <= 0 or hops >= 50 then return nil, nil, nil end

    local totalSec = 0
    local allMeasured = true
    local hasDuration = false
    local stops = {}
    local estSpeed = GetEstimatedFlightSpeed()

    for h = 1, hops do
        local s1 = TaxiGetNodeSlot(slot, h, true)
        local s2 = TaxiGetNodeSlot(slot, h, false)
        local n1, n2 = taxiBySlot[s1], taxiBySlot[s2]
        if h > 1 and n1 then
            stops[#stops + 1] = {
                name = n1.shortName or n1.name,
                eta = (hasDuration and totalSec > 0) and totalSec or nil,
            }
        end
        if n1 and n2 then
            local measured = GetMeasuredLegTime(n1.omName, n2.omName) or GetMeasuredLegTime(n1.name, n2.name)
            if measured then
                totalSec = totalSec + measured
                hasDuration = true
            else
                allMeasured = false
                local omPath = FindOMPath(n1.omID, n2.omID)
                if omPath and omPath[3] and omPath[3] > 0 then
                    totalSec = totalSec + (omPath[3] / estSpeed)
                    hasDuration = true
                end
            end
        end
    end

    return hasDuration and totalSec or nil, allMeasured, stops
end

function TM.GetNodeRouteSummary(node)
    local dur, measured, stops = GetRouteSummary(node)
    return dur, measured, (dur and dur > 0) and FormatTime(dur) or nil, stops
end

function TM.SetExternalHoveredNode(node)
    if hoveredNode == node then return end
    hoveredNode = node
    TM.UpdateRoutes()
    TM.LayoutPins()
end

function TM.FindNearestFlightNode(u, v)
    if not u or not v or #activeNodes == 0 then return nil end
    local bestPlayable, bestPlayableDistSq
    local bestAny, bestAnyDistSq

    for _, node in ipairs(activeNodes) do
        if node.u and node.v and (not currentContID or not node.contID or node.contID == currentContID) then
            local du = node.u - u
            local dv = node.v - v
            local dSq = du * du + dv * dv
            if node.state == "REACHABLE" or node.state == "CURRENT" then
                if not bestPlayableDistSq or dSq < bestPlayableDistSq then
                    bestPlayable = node
                    bestPlayableDistSq = dSq
                end
            end
            if not bestAnyDistSq or dSq < bestAnyDistSq then
                bestAny = node
                bestAnyDistSq = dSq
            end
        end
    end

    return bestPlayable or bestAny
end

local function IsKnownPlayableNode(node)
    return node and (node.state == "CURRENT" or node.state == "REACHABLE")
end

local function GetNodeCost(node)
    if not node or not node.isTaxiSlot or node.state ~= "REACHABLE" or not node.slot then
        return 0
    end
    if GetNumRoutes then
        GetNumRoutes(node.slot)
    end
    local cost = (TaxiNodeCost and TaxiNodeCost(node.slot)) or 0
    if cost > 0 then
        node.cost = cost
    end
    return cost > 0 and cost or (node.cost or 0)
end

local function ShowNodeTooltip(pin, node)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT", 4, 0)
    GameTooltip:ClearLines()
    GameTooltip:SetText(node.name, 1, 1, 1)

    if node.state == "CURRENT" then
        GameTooltip:AddLine(L("STATUS_CURRENT"), 0.2, 1.0, 0.2)
    elseif node.state == "REACHABLE" then
        local dur, measured, stops = GetRouteSummary(node)
        if stops then
            if #stops == 0 then
                GameTooltip:AddLine("|TInterface\\TaxiFrame\\UI-Taxi-Icon-Yellow:12:12:0:0|t " .. L("ROUTE_DIRECT"), 0.55, 0.88, 1.0)
            else
                local stopHeader = (#stops == 1) and L("ROUTE_STOPS_1") or format(L("ROUTE_STOPS_N"), #stops)
                GameTooltip:AddLine("|TInterface\\TaxiFrame\\UI-Taxi-Icon-Yellow:12:12:0:0|t " .. stopHeader, 0.55, 0.88, 1.0)
                for idx, stop in ipairs(stops) do
                    local leftText = format("  |cffffd100%d.|r |cffebe6d5%s|r", idx, stop.name)
                    if stop.eta and stop.eta > 0 then
                        GameTooltip:AddDoubleLine(leftText, FormatTime(stop.eta), 1, 1, 1, 0.68, 0.72, 0.78)
                    else
                        GameTooltip:AddLine(leftText, 1, 1, 1)
                    end
                end
                GameTooltip:AddLine(" ")
            end
        end
        if dur and dur > 0 then
            local fmt = measured and L("ROUTE_TIME_MEASURED") or L("ROUTE_TIME_ESTIMATED")
            GameTooltip:AddLine(format(fmt, FormatTime(dur)), 1.0, 0.82, 0.0)
        end
        local cost = GetNodeCost(node)
        if cost and cost > 0 then
            local moneyStr = FormatMoney(cost)
            if moneyStr ~= "" then
                GameTooltip:AddLine(format("%s |cffffffff%s|r", L("ROUTE_COST"), moneyStr), 1.0, 0.82, 0.0)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L("STATUS_REACHABLE"), 0.2, 1.0, 0.2)
    elseif node.state == "DISTANT" or node.state == "UNLEARNED" then
        if currentOMNodeID and node.omID and node.contID == currentContID then
            local legs = FindShortestOMRoute(currentOMNodeID, node.omID)
            if legs and #legs > 0 then
                local estSpeed = GetEstimatedFlightSpeed()
                local totalSec = 0
                local hasDur = false
                local stops = {}
                local omNodes = ns.MapFlights and ns.MapFlights.nodes
                for idx, path in ipairs(legs) do
                    if idx > 1 then
                        local sn = taxiByNodeID[path[1]]
                        local sName = (sn and (sn.shortName or sn.name)) or (omNodes and omNodes[path[1]] and ShortName(localizedNodeNames[path[1]] or omNodes[path[1]][1]))
                        if sName then
                            stops[#stops + 1] = { name = sName, eta = (hasDur and totalSec > 0) and totalSec or nil }
                        end
                    end
                    if path[3] and path[3] > 0 then
                        totalSec = totalSec + (path[3] / estSpeed)
                        hasDur = true
                    end
                end
                if #stops == 0 then
                    GameTooltip:AddLine("|TInterface\\TaxiFrame\\UI-Taxi-Icon-Yellow:12:12:0:0|t " .. L("ROUTE_DIRECT"), 0.55, 0.88, 1.0)
                else
                    local stopHeader = (#stops == 1) and L("ROUTE_STOPS_1") or format(L("ROUTE_STOPS_N"), #stops)
                    GameTooltip:AddLine("|TInterface\\TaxiFrame\\UI-Taxi-Icon-Yellow:12:12:0:0|t " .. stopHeader, 0.55, 0.88, 1.0)
                    for idx, stop in ipairs(stops) do
                        local leftText = format("  |cffffd100%d.|r |cffebe6d5%s|r", idx, stop.name)
                        if stop.eta and stop.eta > 0 then
                            GameTooltip:AddDoubleLine(leftText, FormatTime(stop.eta), 1, 1, 1, 0.68, 0.72, 0.78)
                        else
                            GameTooltip:AddLine(leftText, 1, 1, 1)
                        end
                    end
                    GameTooltip:AddLine(" ")
                end
                if hasDur and totalSec > 0 then
                    GameTooltip:AddLine(format(L("ROUTE_TIME_ESTIMATED"), FormatTime(totalSec)), 1.0, 0.82, 0.0)
                end
            end
        end
        GameTooltip:AddLine(node.state == "DISTANT" and L("STATUS_DISTANT") or L("STATUS_UNLEARNED"), 0.85, 0.85, 0.85)
    elseif node.state == "UNREACHABLE" then
        GameTooltip:AddLine(L("STATUS_UNREACHABLE"), 1.0, 0.42, 0.42)
    else
        GameTooltip:AddLine(L("STATUS_UNLEARNED"), 0.85, 0.85, 0.85)
    end

    if Addon.Dungeons and Addon.Dungeons.GetNearbyWishlistSummary then
        local nearby = Addon.Dungeons.GetNearbyWishlistSummary(node.u, node.v, 0.065)
        if nearby and #nearby > 0 then
            GameTooltip:AddLine(" ")
            local limit = min(#nearby, 2)
            for i = 1, limit do
                local info = nearby[i]
                GameTooltip:AddLine(format(L("DUNGEON_NEARBY_WISHLIST"), info.count, info.name), 1.0, 0.84, 0.25)
            end
        end
    end

    GameTooltip:AddLine(L("HINT_PIN_ZOOM"), 0.55, 0.8, 1.0)
    GameTooltip:Show()
end

local function ApplyLookToTexture(tex, look, fallbackTex)
    tex:SetTexCoord(0, 1, 0, 1)
    if look and look.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(look.atlas) then
        tex:SetAtlas(look.atlas)
        return true
    elseif look and look.texture then
        tex:SetTexture(look.texture)
        if look.coords8 then
            tex:SetTexCoord(unpack(look.coords8))
        end
        return true
    elseif fallbackTex then
        tex:SetTexture(fallbackTex)
        return true
    end
    return false
end

local function UpdatePinRingAndGlow(pin, node, isHover, isStop, isMatch)
    local ring = pin.ring
    local glow = pin.glow

    ring:Show()
    if searchFilter ~= "" then
        pin:SetAlpha(isMatch and 1.0 or 0.25)
        if isMatch then
            ring:SetVertexColor(1.0, 0.90, 0.32, 1.0)
            glow:SetVertexColor(1.0, 0.86, 0.25, 0.90)
            glow:Show()
        else
            ring:SetVertexColor(0.55, 0.55, 0.60, 0.75)
            glow:Hide()
        end
        return
    end

    pin:SetAlpha(1.0)
    if node.state == "CURRENT" then
        ring:SetVertexColor(0.30, 0.96, 0.44, 1.0)
        glow:SetVertexColor(0.24, 0.98, 0.38, 0.80)
        glow:Show()
    elseif isHover then
        ring:SetVertexColor(1.0, 0.90, 0.36, 1.0)
        glow:SetVertexColor(1.0, 0.86, 0.28, 0.85)
        glow:Show()
    elseif isStop then
        ring:SetVertexColor(1.0, 0.84, 0.30, 1.0)
        glow:SetVertexColor(1.0, 0.82, 0.25, 0.60)
        glow:Show()
    elseif node.state == "REACHABLE" then
        ring:SetVertexColor(0.84, 0.68, 0.36, 0.92)
        glow:Hide()
    else
        ring:SetVertexColor(0.58, 0.60, 0.66, 0.80)
        glow:Hide()
    end
end

local function StylePin(pin, node, isMatch)
    local tex = pin.icon

    if node.state == "CURRENT" then
        ApplyLookToTexture(tex, nil, K.ICON_TEX .. "Green")
        tex:SetDesaturated(false)
        tex:SetVertexColor(1, 1, 1, 1)
        pin.label:SetText(node.shortName or node.name)
        pin.label:SetTextColor(0.35, 1.0, 0.45, 1)
    elseif node.state == "REACHABLE" then
        ApplyLookToTexture(tex, nil, K.ICON_TEX .. "Yellow")
        tex:SetDesaturated(false)
        tex:SetVertexColor(1, 1, 1, 1)
        pin.label:SetText(node.shortName or node.name)
        pin.label:SetTextColor(1, 0.94, 0.72, 1)
    else
        local look = node.btnLook or UI.capturedDistantLook
        if look and ApplyLookToTexture(tex, look) then
            tex:SetDesaturated(false)
            tex:SetVertexColor(1, 1, 1, 0.95)
        else
            ApplyLookToTexture(tex, nil, K.ICON_TEX .. "White")
            tex:SetDesaturated(true)
            tex:SetVertexColor(0.75, 0.76, 0.80, 0.95)
        end
        pin.label:SetText(node.shortName or node.name)
        pin.label:SetTextColor(0.82, 0.82, 0.85, 0.95)
    end

    UpdatePinRingAndGlow(pin, node, hoveredNode == node, activeRouteStops[node] ~= nil, isMatch)
end

local function AcquirePin(pinRoot)
    local pin = tremove(pinPool)
    if not pin then
        pin = CreateFrame("Button", nil, pinRoot)
        pin:SetSize(22, 22)
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local glow = pin:CreateTexture(nil, "BACKGROUND", nil, 0)
        glow:SetPoint("CENTER")
        glow:SetSize(34, 34)
        glow:SetTexture(K.TEX_PIN_GLOW)
        glow:SetBlendMode("ADD")
        glow:Hide()
        pin.glow = glow

        local backdrop = pin:CreateTexture(nil, "BACKGROUND", nil, 1)
        backdrop:SetPoint("CENTER")
        backdrop:SetSize(29, 29)
        backdrop:SetTexture(K.TEX_PIN_BACKDROP)
        pin.backdrop = backdrop

        local icon = pin:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetPoint("CENTER")
        icon:SetSize(17, 17)
        pin.icon = icon

        local ring = pin:CreateTexture(nil, "OVERLAY", nil, 1)
        ring:SetPoint("CENTER")
        ring:SetSize(29, 29)
        ring:SetTexture(K.TEX_PIN_RING)
        pin.ring = ring

        local hl = pin:CreateTexture(nil, "HIGHLIGHT")
        hl:SetPoint("CENTER")
        hl:SetSize(29, 29)
        hl:SetTexture(K.TEX_PIN_RING)
        hl:SetVertexColor(1.0, 0.94, 0.65, 1.0)
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.35)
        pin.hl = hl

        local label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("TOP", pin, "BOTTOM", 0, -3)
        label:SetFont(label:GetFont(), 11, "OUTLINE")
        label:SetShadowOffset(1, -1)
        label:SetShadowColor(0, 0, 0, 1)
        pin.label = label

        pin:SetScript("OnEnter", function(self)
            if not self.node then return end
            hoveredNode = self.node
            TM.UpdateRoutes()
            TM.LayoutPins()
            ShowNodeTooltip(self, self.node)
        end)

        pin:SetScript("OnLeave", function(self)
            if hoveredNode == self.node then
                hoveredNode = nil
                TM.UpdateRoutes()
                TM.LayoutPins()
            end
            GameTooltip:Hide()
        end)

        pin:SetScript("OnClick", function(self, button)
            local n = self.node
            if not n then return end
            if button == "RightButton" then
                if IsControlKeyDown() then
                    local ok, wm = pcall(ns.GetModule, ns, "worldmap", true)
                    if ok and wm and wm.DropCustomWaypoint then
                        wm.DropCustomWaypoint(n.u, n.v, n.name)
                    end
                    return
                end
                TM.ResetZoom()
                return
            end
            if IsShiftKeyDown() or not n.isTaxiSlot or n.state ~= "REACHABLE" then
                TM.SetViewTarget(n.u, n.v, max(targetZoom, 8.5), false)
                return
            end
            if n.isTaxiSlot and n.state == "REACHABLE" and n.slot then
                TakeTaxiNode(n.slot)
            end
        end)
    end
    pin:SetFrameLevel(max(1, pinRoot:GetFrameLevel() + 10))
    pin:Show()
    return pin
end

local function ReleasePins()
    for i = #activePins, 1, -1 do
        local p = activePins[i]
        p.node = nil
        p:Hide()
        pinPool[#pinPool + 1] = p
        activePins[i] = nil
    end
end

function TM.RebuildPins()
    local pinRoot = E.PinRoot()
    if not pinRoot then return end
    ReleasePins()

    for _, node in ipairs(activeNodes) do
        local pin = AcquirePin(pinRoot)
        pin.node = node
        local isMatch = (searchFilter ~= "") and (NormalizeName(node.name):find(searchFilter, 1, true) ~= nil)
        StylePin(pin, node, isMatch)
        activePins[#activePins + 1] = pin
    end

    if Addon.Quests then
        Addon.Quests.Rebuild(
            pinRoot,
            function(u, v) TM.SetViewTarget(u, v, max(targetZoom, 6.0), false) end,
            function() TM.ResetZoom() end,
            function() TM.LayoutPins() end
        )
    end

    if Addon.Dungeons then
        Addon.Dungeons.Rebuild(
            pinRoot,
            function(u, v) TM.SetViewTarget(u, v, max(targetZoom, 6.5), false) end,
            function() TM.ResetZoom() end,
            TM.SetExternalHoveredNode
        )
    end

    TM.UpdateRoutes()
    TM.LayoutPins()
end

function TM.LayoutPins()
    if not view then return end
    local vw, vh = view:GetSize()
    if vw <= 0 or vh <= 0 then return end

    local pinRoot = E.PinRoot()
    local baseLevel = pinRoot and max(1, pinRoot:GetFrameLevel() + 10) or 10
    local basePinSize = Clamp(17 + log(max(1, camZoom)) * 3.8, 17, 27)
    local showReachableLabels = camZoom >= 2.0
    local showUnknownLabels = camZoom >= 5.5

    for _, pin in ipairs(activePins) do
        local node = pin.node
        if node then
            local x, y = WorldToViewPx(node.u, node.v)
            if x >= -30 and x <= vw + 30 and y >= -30 and y <= vh + 30 then
                local isKnownState = IsKnownPlayableNode(node)
                local pSize = isKnownState and basePinSize or (basePinSize * 0.68)
                local ringSize = pSize * 1.32
                local iconSize = pSize * 0.76
                local glowSize = pSize * 1.56

                pin:SetSize(pSize, pSize)
                pin.backdrop:SetSize(ringSize, ringSize)
                pin.ring:SetSize(ringSize, ringSize)
                pin.hl:SetSize(ringSize, ringSize)
                pin.icon:SetSize(iconSize, iconSize)
                pin.glow:SetSize(glowSize, glowSize)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", view, "TOPLEFT", x, -y)

                local match = (searchFilter ~= "") and (NormalizeName(node.name):find(searchFilter, 1, true) ~= nil)
                local stopIdx = activeRouteStops[node]
                local isStop = stopIdx ~= nil
                local isHover = (hoveredNode == node)

                pin:SetFrameLevel((isHover or node.state == "CURRENT" or isStop) and (baseLevel + 4) or baseLevel)
                local baseLabel = node.shortName or node.name
                if isStop and type(stopIdx) == "number" then
                    pin.label:SetText(format("|cffffd100%d.|r %s", stopIdx, baseLabel))
                else
                    pin.label:SetText(baseLabel)
                end
                pin.label:SetShown(isHover or isStop or match or (showReachableLabels and isKnownState) or showUnknownLabels)
                UpdatePinRingAndGlow(pin, node, isHover, isStop, match)
                pin:Show()
            else
                pin:Hide()
            end
        end
    end

    if Addon.Quests then
        Addon.Quests.Layout(view, camZoom, WorldToViewPx, searchFilter)
    end
    if Addon.Dungeons then
        Addon.Dungeons.Layout(view, camZoom, WorldToViewPx, searchFilter)
    end
    TM.RefreshWaypointPin()
end

function TM.RefreshWaypointPin()
    if not view then return end
    local ok, wm = pcall(ns.GetModule, ns, "worldmap", true)
    local wp = ok and wm and wm.GetCustomWaypoint and wm.GetCustomWaypoint() or nil
    if not (wp and wp.u and wp.v) then
        if UI.wpPin then UI.wpPin:Hide() end
        return
    end
    local pin = UI.wpPin
    if not pin then
        local pinRoot = E.PinRoot()
        if not pinRoot then return end
        pin = CreateFrame("Button", nil, pinRoot)
        pin:SetSize(22, 22)
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local glow = pin:CreateTexture(nil, "BACKGROUND")
        glow:SetPoint("CENTER")
        glow:SetSize(30, 30)
        glow:SetTexture(K.TEX_PIN_GLOW)
        glow:SetVertexColor(1.0, 0.82, 0.0, 0.85)
        local ring = pin:CreateTexture(nil, "BORDER")
        ring:SetPoint("CENTER")
        ring:SetSize(24, 24)
        ring:SetTexture(K.TEX_PIN_RING)
        ring:SetVertexColor(1.0, 0.82, 0.0, 1.0)
        local ico = pin:CreateTexture(nil, "ARTWORK")
        ico:SetPoint("CENTER")
        ico:SetSize(16, 16)
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Waypoint-MapPin-Tracked") then
            ico:SetAtlas("Waypoint-MapPin-Tracked")
        else
            ico:SetTexture("Interface\\Minimap\\MinimapArrow")
        end
        ico:SetVertexColor(1.0, 0.82, 0.0, 1.0)
        pin.ico = ico
        pin:SetScript("OnEnter", function(self)
            local cur = self.wp
            if not cur then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 4, 0)
            GameTooltip:SetText(cur.title or "Xius Waypoint", 1, 0.82, 0)
            if cur.zone and cur.x and cur.y then
                GameTooltip:AddLine(format("%s  %.1f, %.1f", cur.zone, cur.x * 100, cur.y * 100), 1, 1, 1)
            end
            GameTooltip:AddLine("Shift-click: link coordinates in chat", 0.65, 0.85, 1)
            GameTooltip:AddLine("Right-click: clear waypoint", 0.75, 0.75, 0.75)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", GameTooltip_Hide)
        pin:SetScript("OnClick", function(_, button)
            local ok2, wm2 = pcall(ns.GetModule, ns, "worldmap", true)
            if not (ok2 and wm2) then return end
            if IsShiftKeyDown() and wm2.LinkWaypointToChat then
                wm2.LinkWaypointToChat()
            elseif button == "RightButton" and wm2.ClearPin then
                wm2.ClearPin()
            end
        end)
        UI.wpPin = pin
    end
    local vw, vh = view:GetSize()
    local x, y = WorldToViewPx(wp.u, wp.v)
    pin.wp = wp
    if x >= -30 and x <= vw + 30 and y >= -30 and y <= vh + 30 then
        local pinRoot = E.PinRoot()
        pin:SetFrameLevel((pinRoot and pinRoot:GetFrameLevel() or 10) + 18)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", view, "TOPLEFT", x, -y)
        pin:Show()
    else
        pin:Hide()
    end
end

function TM.ApplyCamera()
    if not view or not canvas then return end
    local vw, vh = view:GetSize()
    if vw <= 0 or vh <= 0 then return end
    local W, H = E.Size()
    if not W or not H or W <= 0 or H <= 0 then return end

    local baseScale = min(vw / W, vh / H)
    local effScale = max(0.05, baseScale * camZoom)

    canvas:SetScale(effScale)
    local ox = (vw * 0.5) / effScale - camU * W
    local oy = -((vh * 0.5) / effScale - camV * H)
    canvas:ClearAllPoints()
    canvas:SetPoint("TOPLEFT", view, "TOPLEFT", ox, oy)

    local hu = (vw * 0.5) / (W * effScale)
    local hv = (vh * 0.5) / (H * effScale)
    E.UpdateView(camU, camV, hu, hv, camZoom, camZoom)

    TM.UpdateRoutes()
    TM.LayoutPins()
end

local function OnViewUpdate(_, elapsed)
    if not TM.IsSafeNum(elapsed) or elapsed < 0 then elapsed = 0.016 end
    elapsed = min(elapsed, 0.05)

    -- Throttled bottom-right Cursor / Player coordinate readout pill (identical to WorldMapFrame)
    if UI.UpdateCoords then
        UI.coordThrottle = (UI.coordThrottle or 0) + elapsed
        if UI.coordThrottle >= 0.05 then
            UI.coordThrottle = 0
            UI.UpdateCoords()
        end
    end

    if isDragging then
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
            isDragging = false
            dragMoved = false
            return
        end
        UI.zoomAnchor = nil
        local scale = Safe.EffectiveScale(view)
        local cx, cy = Safe.CursorPosition()
        if not (TM.IsSafeNum(scale) and scale > 0 and TM.IsSafeNum(cx) and TM.IsSafeNum(cy)) then
            return
        end
        cx, cy = cx / scale, cy / scale
        local dx, dy = cx - dragStartX, cy - dragStartY
        if abs(dx) > 3 or abs(dy) > 3 then
            dragMoved = true
        end
        local vw, vh = view:GetSize()
        local W, H = E.Size()
        if not (TM.IsSafeNum(vw) and TM.IsSafeNum(vh) and vw > 0 and vh > 0 and TM.IsSafeNum(W) and TM.IsSafeNum(H) and W > 0 and H > 0) then
            return
        end
        local eff = min(vw / W, vh / H) * camZoom
        if TM.IsSafeNum(eff) and eff > 0 then
            local nu = dragStartU - dx / (W * eff)
            local nv = dragStartV + dy / (H * eff)
            camU, camV, camZoom = ClampCamera(nu, nv, camZoom)
            targetU, targetV = camU, camV
            TM.ApplyCamera()
        end
        return
    end

    local du = targetU - camU
    local dv = targetV - camV
    local dz = targetZoom - camZoom
    if abs(du) > 1e-4 or abs(dv) > 1e-4 or abs(dz) > 1e-3 then
        local kz = 1 - exp(-K.ZOOM_RATE * elapsed)
        local kt = 1 - exp(-K.GLIDE_RATE * elapsed)
        if abs(dz) > 1e-3 then
            local logCur = log(max(0.05, camZoom))
            local logDst = log(max(0.05, targetZoom))
            camZoom = exp(logCur + (logDst - logCur) * kz)
            if abs(targetZoom - camZoom) < 1e-3 then camZoom = targetZoom end
        else
            camZoom = targetZoom
        end
        local anc = UI.zoomAnchor
        if anc and view then
            local vw, vh = view:GetSize()
            local W, H = E.Size()
            local eff = max(0.05, min(vw / W, vh / H) * camZoom)
            local nu = anc.u - (anc.rx * vw) / (W * eff)
            local nv = anc.v - (anc.ry * vh) / (H * eff)
            camU, camV, camZoom = ClampCamera(nu, nv, camZoom)
            if camZoom == targetZoom then
                camU, camV = targetU, targetV
                UI.zoomAnchor = nil
            end
        else
            camU = camU + du * kt
            camV = camV + dv * kt
            if abs(targetU - camU) < 1e-4 then camU = targetU end
            if abs(targetV - camV) < 1e-4 then camV = targetV end
        end
        TM.ApplyCamera()
    else
        UI.zoomAnchor = nil
    end
end

-- ---------------------------------------------------------------------------
-- Xius Core dark-mode widgets: flat textures only (no BackdropTemplate, so nothing to taint)
-- ---------------------------------------------------------------------------

-- fill + 1px border made of plain textures; pass nil to leave a part as it is
local function Paint(frame, fill, border, fillAlpha)
    if not frame.xFill then
        local f = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        f:SetAllPoints(frame)
        frame.xFill = f
        local e = {}
        for i = 1, 4 do
            e[i] = frame:CreateTexture(nil, "BORDER", nil, -7)
            e[i]:SetColorTexture(0, 0, 0, 0)    -- (no border until one is asked for)
        end
        e[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        e[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        e[1]:SetHeight(1)
        e[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        e[2]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        e[2]:SetHeight(1)
        e[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        e[3]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        e[3]:SetWidth(1)
        e[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        e[4]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        e[4]:SetWidth(1)
        frame.xEdges = e
    end
    if fill then frame.xFill:SetColorTexture(fill[1], fill[2], fill[3], fillAlpha or 1) end
    if border then
        for i = 1, 4 do frame.xEdges[i]:SetColorTexture(border[1], border[2], border[3], 1) end
    elseif border == false then
        for i = 1, 4 do frame.xEdges[i]:SetColorTexture(0, 0, 0, 0) end
    end
end

-- Xius font, size and colour on a FontString / EditBox
local function StyleText(fs, size, color, flags)
    local okSet, res = pcall(fs.SetFont, fs, K.FONT, size, flags or "")
    if not okSet or res == false then
        pcall(fs.SetFont, fs, "Fonts\\FRIZQT__.TTF", size, flags or "")
    end
    color = color or K.TEXT
    fs:SetTextColor(color[1], color[2], color[3], 1)
end

-- XiusCore-style control: a recessed dark fill, no outline. Resting #181C24, hover #232936, active
-- #2A3140 with a thin gold bar along the bottom and soft gold text.
local function StyleMasterButton(btn, isActive, isHovered)
    if not btn.xAccent then
        local bar = btn:CreateTexture(nil, "ARTWORK")
        bar:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
        bar:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
        bar:SetHeight(2)
        bar:SetColorTexture(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
        bar:Hide()
        btn.xAccent = bar
    end
    local text
    if isActive then
        Paint(btn, K.BTN_ACTIVE, false)
        text = K.SOFT_GOLD
    elseif isHovered then
        Paint(btn, K.BTN_HOVER, false)
        text = K.TEXT_BRIGHT
    else
        Paint(btn, K.BTN, false)
        text = btn.xNormalText or K.MUTED
    end
    btn.xAccent:SetShown(isActive and true or false)
    if btn.Text then btn.Text:SetTextColor(text[1], text[2], text[3], 1) end
end

local function ResolveHeaderFactionLogo()
    local pref = Addon.Config.Get("headerLogo")
    if pref == "Alliance" or pref == "Horde" then
        return pref, true
    end
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    if fac == "Horde" then
        return "Horde", false
    end
    return "Alliance", false
end

local function UpdateHeaderFactionLogo()
    if not container then return end
    local fac, isManual = ResolveHeaderFactionLogo()
    UI.headerLogoFaction = fac
    UI.headerLogoManual = isManual
    -- the faction emblem sits in the window's round portrait medallion
    local tex = (fac == "Horde") and "Interface\\Timer\\Horde-Logo" or "Interface\\Timer\\Alliance-Logo"
    if container.SetPortraitToAsset then
        pcall(container.SetPortraitToAsset, container, tex)
    elseif container.SetPortraitTextureRaw then
        pcall(container.SetPortraitTextureRaw, container, tex)
    end
end

local function ShowHeaderLogoTooltip(owner)
    if not owner or not GameTooltip then return end
    local fac = UI.headerLogoFaction or "Alliance"
    local isManual = UI.headerLogoManual
    local facName = (fac == "Horde") and L("FACTION_HORDE") or L("FACTION_ALLIANCE")
    local modeTag = isManual and L("HEADER_LOGO_SAVED") or L("HEADER_LOGO_AUTO")

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if fac == "Horde" then
        GameTooltip:SetText(facName .. " |cffaaaaaa(" .. modeTag .. ")|r", 1.0, 0.35, 0.35)
    else
        GameTooltip:SetText(facName .. " |cffaaaaaa(" .. modeTag .. ")|r", 0.40, 0.72, 1.0)
    end
    GameTooltip:AddLine(L("HEADER_LOGO_CLICK"), 1, 0.82, 0)
    if isManual then
        GameTooltip:AddLine(L("HEADER_LOGO_RESET"), 0.72, 0.72, 0.72)
    end
    GameTooltip:Show()
end

local function CreateHeaderActionButton(parent, iconPath, text, tooltipTitle, tooltipText, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetHeight(26)
    btn.xNormalText = K.TEXT

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", btn, "LEFT", 6, 0)
    icon:SetTexture(iconPath)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.Icon = icon

    local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    txt:SetJustifyH("LEFT")
    txt:SetWordWrap(false)
    StyleText(txt, 11, K.TEXT)
    txt:SetText(text)
    btn.Text = txt

    btn:SetWidth(max(60, floor(txt:GetStringWidth() + 0.5) + 36))
    StyleMasterButton(btn, false, false)

    btn:SetScript("OnClick", onClick)
    btn:SetScript("OnEnter", function(self)
        StyleMasterButton(self, false, true)
        if tooltipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(tooltipTitle, K.GOLD[1], K.GOLD[2], K.GOLD[3])
            if tooltipText then
                GameTooltip:AddLine(tooltipText, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        StyleMasterButton(self, false, false)
        GameTooltip:Hide()
    end)
    return btn
end

local function CreateToolbarToggle(parent, labelText, tooltipText, configKey, onChange)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetHeight(22)

    -- compact 14x14 dark check box with a gold check mark
    local checkBox = CreateFrame("Frame", nil, btn)
    checkBox:SetSize(14, 14)
    checkBox:SetPoint("LEFT", btn, "LEFT", 6, 0)
    Paint(checkBox, K.BG_DEEP, K.BORDER)
    btn.CheckBox = checkBox

    local checkMark = checkBox:CreateTexture(nil, "OVERLAY")
    checkMark:SetSize(20, 20)
    checkMark:SetPoint("CENTER", checkBox, "CENTER", 0, 0)
    checkMark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    checkMark:SetVertexColor(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
    btn.CheckMark = checkMark

    local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("LEFT", checkBox, "RIGHT", 4, 0)         -- 4px between the box and its label
    txt:SetJustifyH("LEFT")
    txt:SetWordWrap(false)
    StyleText(txt, 11, K.MUTED)
    txt:SetText(labelText)
    btn.Text = txt

    -- 6px, the 14px box, 4px, the label, 6px: snug, so all four filters fit at the narrowest window
    btn:SetWidth(floor(txt:GetStringWidth() + 0.5) + 30)

    local function RefreshVisual(self)
        local active = self._checked and true or false
        self.CheckMark:SetShown(active)
        StyleMasterButton(self, active, self._hovered)
    end

    function btn:SetChecked(val)
        self._checked = val and true or false
        RefreshVisual(self)
    end

    function btn:GetChecked()
        return self._checked and true or false
    end

    btn:SetChecked(Addon.Config.Get(configKey) and true or false)

    btn:SetScript("OnClick", function(self)
        local val = not self:GetChecked()
        self:SetChecked(val)
        Addon.Config.Set(configKey, val)
        if type(PlaySound) == "function" and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        if onChange then onChange(val) end
    end)

    btn:SetScript("OnEnter", function(self)
        self._hovered = true
        RefreshVisual(self)
        if tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(labelText, K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:AddLine(tooltipText, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)

    btn:SetScript("OnLeave", function(self)
        self._hovered = false
        RefreshVisual(self)
        GameTooltip:Hide()
    end)

    return btn, txt
end

local function ApplySearch(text)
    searchFilter = NormalizeName(text or "")
    if searchFilter == "" then
        TM.RebuildPins()
        return
    end

    local firstMatch
    for _, node in ipairs(activeNodes) do
        if NormalizeName(node.name):find(searchFilter, 1, true) then
            firstMatch = node
            break
        end
    end

    TM.RebuildPins()
    if firstMatch then
        TM.SetViewTarget(firstMatch.u, firstMatch.v, max(targetZoom, 5.5), false)
    elseif Addon.Dungeons and Addon.Dungeons.FindFirstMatch then
        local dMatch = Addon.Dungeons.FindFirstMatch(searchFilter)
        if dMatch then
            TM.SetViewTarget(dMatch.u, dMatch.v, max(targetZoom, 5.5), false)
        end
    end
end

local function SetBlizzardTaxiVisible(visible)
    if not TaxiFrame then return end
    local alpha = visible and 1 or 0

    for _, reg in ipairs({ TaxiFrame:GetRegions() }) do
        if reg then
            reg:SetAlpha(alpha)
            if visible then reg:Show() end
        end
    end

    local children = { TaxiRouteMap, TaxiMap, TaxiFrame.InsetBg, TaxiFrame.Bg }
    for i = 1, 4 do
        local child = children[i]
        if child then
            if child.SetAlpha then child:SetAlpha(alpha) end
            if child.SetShown then child:SetShown(visible) end
        end
    end

    local num = (NumTaxiNodes and NumTaxiNodes()) or 0
    for i = 1, max(num, 100) do
        local btn = _G["TaxiButton" .. i]
        if btn then
            btn:SetAlpha(alpha)
            btn:EnableMouse(visible)
            if visible and i <= num then
                local nType = TaxiNodeGetType and TaxiNodeGetType(i)
                if nType and nType ~= "NONE" and not IsIgnoredNodeName(TaxiNodeName(i)) then
                    btn:Show()
                end
            end
        end
    end
end

local function EnsureBlizzardButtonsKeepDistantVisible()
    local num = (NumTaxiNodes and NumTaxiNodes()) or 0
    for i = 1, num do
        local btn = _G["TaxiButton" .. i]
        if btn and not hookedBlizzardButtons[btn] then
            hookedBlizzardButtons[btn] = true
            btn:HookScript("OnEnter", function()
                if Addon.Config.Get("enabled") then return end
                local total = (NumTaxiNodes and NumTaxiNodes()) or 0
                for j = 1, total do
                    local other = _G["TaxiButton" .. j]
                    local nType = TaxiNodeGetType and TaxiNodeGetType(j)
                    if other and nType == "DISTANT" and not IsIgnoredNodeName(TaxiNodeName(j)) then
                        other:Show()
                        other:SetAlpha(1)
                    end
                end
            end)
        end
    end
end

function TM.ApplyWindowGeometry()
    if not TaxiFrame then return end
    if not UI.origTaxiWidth or not UI.origTaxiHeight then
        UI.origTaxiWidth, UI.origTaxiHeight = TaxiFrame:GetSize()
        if not UI.origTaxiWidth or UI.origTaxiWidth < 100 then
            UI.origTaxiWidth, UI.origTaxiHeight = 384, 512
        end
    end

    local closeBtn = TaxiCloseButton or TaxiFrameCloseButton or TaxiFrame.CloseButton
    if closeBtn and not UI.origCloseBtnPoint then
        UI.origCloseBtnParent = closeBtn:GetParent()
        UI.origCloseBtnW, UI.origCloseBtnH = closeBtn:GetSize()
        local p, rel, rp, x, y = closeBtn:GetPoint(1)
        if p then
            UI.origCloseBtnPoint = { p, rel, rp, x, y }
        end
        closeBtn:SetScript("OnClick", function()
            if CloseTaxiMap then
                CloseTaxiMap()
            end
            if not InCombatLockdown() then
                HideUIPanel(TaxiFrame)
            else
                UI._pendingHideTaxi = true
            end
        end)
    end

    if InCombatLockdown() then
        UI._pendingGeometry = true
        return
    end

    if Addon.Config.Get("enabled") then
        local w, h = TM.WindowSize()
        TaxiFrame:SetSize(w, h)
        if UI.maximized then
            TaxiFrame:ClearAllPoints()
            TaxiFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 12)
        else
            local pos = Addon.Config.Get("windowPos")
            if type(pos) == "table" and pos[1] and pos[3] and pos[4] then
                TaxiFrame:ClearAllPoints()
                TaxiFrame:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3], pos[4])
            end
        end
        if UI.headerBar then
            UI.headerBar:Show()
        end
        if UI.portraitBtn then
            UI.portraitBtn:Show()
            UpdateHeaderFactionLogo()
        end
        -- the window's own gold-trimmed X stands in for the standard map's close button while this window is on
        if closeBtn then closeBtn:Hide() end
        if UI.closeBtn then UI.closeBtn:Show() end
        if UI.maxMinBtn then UI.maxMinBtn:Show() end
        if UI.gearBtn then UI.gearBtn:Show() end
        if UI.searchBox then UI.searchBox:Show() end
        if UI.modeToggleLink then
            UI.modeToggleLink:Hide()
        end
        if UI.LayoutChrome then UI.LayoutChrome() end
    else
        TaxiFrame:SetSize(UI.origTaxiWidth, UI.origTaxiHeight)
        if UI.closeBtn then UI.closeBtn:Hide() end
        if closeBtn and UI.origCloseBtnPoint then
            closeBtn:SetParent(UI.origCloseBtnParent or TaxiFrame)
            if UI.origCloseBtnW and UI.origCloseBtnH and UI.origCloseBtnW > 0 then
                closeBtn:SetSize(UI.origCloseBtnW, UI.origCloseBtnH)
            end
            closeBtn:ClearAllPoints()
            closeBtn:SetPoint(
                UI.origCloseBtnPoint[1],
                UI.origCloseBtnPoint[2] or TaxiFrame,
                UI.origCloseBtnPoint[3],
                UI.origCloseBtnPoint[4],
                UI.origCloseBtnPoint[5]
            )
            closeBtn:SetFrameLevel(TaxiFrame:GetFrameLevel() + 85)
            closeBtn:SetAlpha(1)
            closeBtn:Show()
        end
        if UI.modeToggleLink then
            UI.modeToggleLink:SetParent(TaxiFrame)
            UI.modeToggleLink:ClearAllPoints()
            local titleRegion = TaxiFrameTitleText or TaxiFrame.TitleText or (TaxiFrame.TitleContainer and TaxiFrame.TitleContainer.TitleText)
            if titleRegion then
                UI.modeToggleLink:SetPoint("RIGHT", TaxiFrame, "TOPRIGHT", -32, 0)
                UI.modeToggleLink:SetPoint("TOP", titleRegion, "TOP", 0, 2)
                UI.modeToggleLink:SetPoint("BOTTOM", titleRegion, "BOTTOM", 0, -2)
            else
                UI.modeToggleLink:SetPoint("TOPRIGHT", TaxiFrame, "TOPRIGHT", -32, -5)
            end
            UI.modeToggleLink:SetFrameLevel(TaxiFrame:GetFrameLevel() + 85)
            UI.modeToggleLink:Show()
        end
    end
end

function TM.UpdateModeUI()
    if not TaxiFrame or not container then return end
    local enabled = Addon.Config.Get("enabled")

    TM.ApplyWindowGeometry()

    SetBlizzardTaxiVisible(not enabled)
    container:SetShown(enabled)
    if UI.cbUnlearned then UI.cbUnlearned:SetChecked(Addon.Config.Get("showUnlearned") and true or false) end
    if UI.cbMini then UI.cbMini:SetChecked(Addon.Config.Get("showMinimap") and true or false) end
    if UI.cbQuests then UI.cbQuests:SetChecked(Addon.Config.Get("showQuests") and true or false) end
    if UI.cbDungeons then UI.cbDungeons:SetChecked(Addon.Config.Get("showDungeons") and true or false) end
    if UI.modeToggleLink then
        UI.modeToggleLink.text:SetText(L("TOGGLE_XIUSMAPS"))
        UI.modeToggleLink:SetSize(UI.modeToggleLink.text:GetStringWidth() + 8, 18)
    end

    if enabled then
        UpdateHeaderFactionLogo()
        if TaxiFrame:IsShown() and not UI.openingTaxi then
            BuildFlightNodes()
            TM.RebuildPins()
            TM.FrameContinent()
        end
    else
        if TaxiFrame:IsShown() and not isHandlingTaxiOpen then
            isHandlingTaxiOpen = true
            local onEvent = TaxiFrame:GetScript("OnEvent")
            if onEvent then
                pcall(onEvent, TaxiFrame, "TAXIMAP_OPENED")
            elseif TaxiFrame_OnEvent then
                pcall(TaxiFrame_OnEvent, TaxiFrame, "TAXIMAP_OPENED")
            end
            SetBlizzardTaxiVisible(true)
            EnsureBlizzardButtonsKeepDistantVisible()
            isHandlingTaxiOpen = false
        end
    end
end

local function SaveWindowPosition()
    TaxiFrame:StopMovingOrSizing()
    local p, _, rp, x, y = TaxiFrame:GetPoint(1)
    if p then
        Addon.Config.Set("windowPos", { p, rp, x, y })
    end
end

local function StartWindowDrag()
    if TaxiFrame:IsMovable() then
        TaxiFrame:StartMoving()
    end
end

-- (the footer label reads just Xius Maps; no version lookup needed)

local function BuildUI()
    if container or not TaxiFrame then return end

    if not UI.origTaxiWidth or not UI.origTaxiHeight then
        UI.origTaxiWidth, UI.origTaxiHeight = TaxiFrame:GetSize()
    end

    -- fixed size, never resized; moved by its title bar and kept on screen
    TaxiFrame:SetMovable(true)
    TaxiFrame:SetResizable(false)
    TaxiFrame:SetClampedToScreen(true)

    -- The window frame is Blizzard's own PortraitFrameTemplate, the one the World Map wears: gold-trimmed
    -- metal border, round portrait medallion, centred gold title, gold-trimmed red X. (Should the client lack
    -- it, a plain dark frame with the stock close button stands in.)
    local okFrame, frame = pcall(CreateFrame, "Frame", "XiusMapsFlightContainer", TaxiFrame, "PortraitFrameTemplate")
    if okFrame and frame then
        container = frame
        UI.native = true
    else
        container = CreateFrame("Frame", "XiusMapsFlightContainer", TaxiFrame)
        Paint(container, K.BG, K.BORDER, 0.98)
    end
    container:ClearAllPoints()
    container:SetPoint("TOPLEFT", TaxiFrame, "TOPLEFT", 0, 0)
    container:SetPoint("BOTTOMRIGHT", TaxiFrame, "BOTTOMRIGHT", 0, 0)
    container:SetFrameLevel(TaxiFrame:GetFrameLevel() + 10)
    container:EnableMouse(true)

    -- Standardized Top Header Row (identical screen geometry to World Map & Dungeon/Raid Maps):
    --   [Medallion]   ...   [Centered Title] [Gear (+6px)]   ...   [Find a place] [Maximize/Restore] [X]
    if UI.native and container.SetTitle then
        container:SetTitle("")
    end
    local titleFS = container:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFS:SetPoint("TOP", container, "TOP", 0, -6)
    titleFS:SetText(L("ADDON_TITLE") or "Flight Map")
    titleFS:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
    UI.titleText = titleFS

    -- close button: the template's gold-trimmed X (or the stock one), closing the flight map
    UI.closeBtn = container.CloseButton
    if not UI.closeBtn then
        local okClose, closeFrame = pcall(CreateFrame, "Button", nil, container, "UIPanelCloseButton")
        if okClose and closeFrame then
            closeFrame:SetPoint("TOPRIGHT", container, "TOPRIGHT", 2, 2)
            UI.closeBtn = closeFrame
        end
    end
    if UI.closeBtn then
        UI.closeBtn:SetFrameLevel(container:GetFrameLevel() + 85)
        UI.closeBtn:SetScript("OnClick", function()
            if CloseTaxiMap then
                CloseTaxiMap()
            end
            if not InCombatLockdown() then
                HideUIPanel(TaxiFrame)
            else
                UI._pendingHideTaxi = true
            end
        end)
    end

    -- Maximize / Restore button immediately left of Close (X)
    UI.maxMinBtn = ns.Look:CreateNavButton(container, "+", {
        name = "XiusMapsFlightMaxMinButton",
        height = 18,
        fontSize = 12,
        align = "CENTER",
        onClick = function()
            UI.maximized = not UI.maximized
            if UI.maxMinBtn and UI.maxMinBtn.Label then
                UI.maxMinBtn.Label:SetText(UI.maximized and "-" or "+")
            end
            TM.ApplyWindowGeometry()
            if view then
                if not UI.selectedZoneName and not UI.inWorldView then
                    TM.FrameContinent()
                else
                    TM.ApplyCamera()
                end
                C_Timer.After(0, function()
                    if UI.LayoutChrome then UI.LayoutChrome() end
                    if not UI.selectedZoneName and not UI.inWorldView then
                        TM.ZoomToContinent(true)
                    elseif TM.ApplyCamera then
                        TM.ApplyCamera()
                    end
                end)
            end
        end,
        tip = function(owner)
            GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetText(UI.maximized and "Restore Flight Map Size" or "Maximize Flight Map", K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:Show()
        end,
    })
    UI.maxMinBtn:SetSize(20, 18)
    UI.maxMinBtn:SetFrameLevel(container:GetFrameLevel() + 85)
    UI.maxMinBtn:SetPoint("TOPRIGHT", container, "TOPRIGHT", -28, -3)

    -- Xius Maps Settings gear button strictly at Point("LEFT", titleText, "RIGHT", 6, 0)
    UI.gearBtn = ns.Look:CreateGearButton(container, "XiusMapsFlightSettingsButton")
    UI.gearBtn:SetFrameLevel(container:GetFrameLevel() + 85)
    UI.gearBtn:SetPoint("LEFT", UI.titleText, "RIGHT", 6, 0)

    -- Standardized "Find a place" search box in the top header directly left of Maximize/Restore
    UI.searchBox = CreateFrame("EditBox", "XiusMapsFlightSearchBox", container)
    UI.searchBox:SetSize(130, ns.Look.CHROME.SEARCH_H)
    UI.searchBox:SetPoint("RIGHT", UI.maxMinBtn, "LEFT", -ns.Look.CHROME.SEARCH_GAP, 0)
    UI.searchBox:SetFrameLevel(container:GetFrameLevel() + 85)
    UI.searchBox:SetFontObject("GameFontHighlightSmall")
    StyleText(UI.searchBox, 11, K.TEXT)
    UI.searchBox:SetAutoFocus(false)
    UI.searchBox:SetMaxLetters(60)
    UI.searchBox:SetTextInsets(7, 7, 0, 0)
    ns.Look:PaintBox(UI.searchBox, ns.Look.COLORS.BG, ns.Look.COLORS.GOLD_DIM, 0.98)

    local searchHint = UI.searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchHint:SetPoint("LEFT", UI.searchBox, "LEFT", 7, 0)
    searchHint:SetPoint("RIGHT", UI.searchBox, "RIGHT", -7, 0)
    searchHint:SetJustifyH("LEFT")
    searchHint:SetWordWrap(false)
    StyleText(searchHint, 11, K.MUTED)
    searchHint:SetText((ns.L and ns.L["Find a place"]) or L("SEARCH_PLACEHOLDER") or "Find a place")

    UI.searchBox:SetScript("OnTextChanged", function(self)
        local txt = Safe.String(self:GetText(), "")
        searchHint:SetShown(txt == "")
        ApplySearch(txt)
    end)
    local searchFocus = UI.searchBox:CreateTexture(nil, "OVERLAY")
    searchFocus:SetPoint("BOTTOMLEFT", UI.searchBox, "BOTTOMLEFT", 0, 0)
    searchFocus:SetPoint("BOTTOMRIGHT", UI.searchBox, "BOTTOMRIGHT", 0, 0)
    searchFocus:SetHeight(2)
    searchFocus:SetColorTexture(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
    searchFocus:Hide()
    UI.searchBox:SetScript("OnEditFocusGained", function()
        searchFocus:Show()
    end)
    UI.searchBox:SetScript("OnEditFocusLost", function()
        searchFocus:Hide()
    end)
    UI.searchBox:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    UI.searchBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)

    -- drag the window by its title bar (between the medallion and the controls); the spot is saved
    UI.dragBar = CreateFrame("Frame", nil, container)
    UI.dragBar:SetPoint("TOPLEFT", container, "TOPLEFT", 60, -1)
    UI.dragBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -30, -1)
    UI.dragBar:SetHeight(22)
    UI.dragBar:SetFrameLevel(container:GetFrameLevel() + 60)
    UI.dragBar:EnableMouse(true)
    UI.dragBar:RegisterForDrag("LeftButton")
    UI.dragBar:SetScript("OnDragStart", StartWindowDrag)
    UI.dragBar:SetScript("OnDragStop", SaveWindowPosition)

    -- Faction medallion = the portrait (click: Alliance / Horde, right-click: Auto)
    UI.portraitBtn = CreateFrame("Button", nil, container)
    UI.portraitBtn:SetSize(54, 54)
    UI.portraitBtn:SetPoint("TOPLEFT", container, "TOPLEFT", 3, -3)
    UI.portraitBtn:SetFrameLevel(container:GetFrameLevel() + 90)
    UI.portraitBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    UI.portraitBtn:RegisterForDrag("LeftButton")
    UI.portraitBtn:SetScript("OnDragStart", StartWindowDrag)
    UI.portraitBtn:SetScript("OnDragStop", SaveWindowPosition)
    UI.portraitBtn:SetScript("OnEnter", function(self)
        ShowHeaderLogoTooltip(self)
    end)
    UI.portraitBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    UI.portraitBtn:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            Addon.Config.Set("headerLogo", nil)
        else
            local nextFac = (UI.headerLogoFaction == "Horde") and "Alliance" or "Horde"
            Addon.Config.Set("headerLogo", nextFac)
        end
        if type(PlaySound) == "function" and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        UpdateHeaderFactionLogo()
        ShowHeaderLogoTooltip(self)
    end)

    UpdateHeaderFactionLogo()

    -- Standardized Second-Row Navigation Bar (#111318 / #FFD100, x = 60 >= 56 clear of portrait medallion):
    --   [World] -> [Continent v] -> [Zone / Instance v]
    UI.headerBar = ns.Look:CreateNavBar(container, "XiusMapsFlightNavBar")
    UI.headerBar:SetFrameLevel(container:GetFrameLevel() + 70)
    UI.headerBar:RegisterForDrag("LeftButton")
    UI.headerBar:SetScript("OnDragStart", StartWindowDrag)
    UI.headerBar:SetScript("OnDragStop", SaveWindowPosition)

    UI.HideNavMenus = function()
        if UI.contMenu then UI.contMenu:Hide() end
        if UI.zoneMenu then UI.zoneMenu:Hide() end
    end

    UI.navWorldBtn = ns.Look:CreateNavButton(UI.headerBar, "World", {
        name = "XiusMapsFlightNavWorldButton",
        onClick = function()
            UI.HideNavMenus()
            TM.ZoomToWorld(false)
        end,
        tip = function(owner)
            GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetText(L("BTN_WORLD") or "World", K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:AddLine(L("BTN_WORLD_TIP") or "Zoom out to the full world map.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end,
    })

    UI.navContBtn = ns.Look:CreateNavButton(UI.headerBar, "Continent", {
        name = "XiusMapsFlightNavContinentButton",
        dropdown = true,
        onClick = function(self)
            if UI.contMenu and UI.contMenu:IsShown() then UI.contMenu:Hide() return end
            UI.HideNavMenus()
            if not UI.contMenu then
                UI.contMenu = ns.Look:CreateDropdownMenu(container, "XiusMapsFlightContinentMenu", 200, 240)
            end
            local ekInfo = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(K.CONT_EK)
            local kalInfo = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(K.CONT_KALIMDOR)
            local activeCont = UI.selectedContID or currentContMapID or K.CONT_EK
            local items = {
                {
                    kind = "action",
                    text = "|cffffd100Azeroth (World)|r",
                    active = UI.inWorldView and true or false,
                    onClick = function() TM.ZoomToWorld(false) end,
                },
                { kind = "header", text = "CONTINENTS" },
                {
                    kind = "entry",
                    text = (ekInfo and ekInfo.name) or "Eastern Kingdoms",
                    active = (not UI.inWorldView and activeCont == K.CONT_EK),
                    onClick = function() TM.ZoomToContinent(false, K.CONT_EK) end,
                },
                {
                    kind = "entry",
                    text = (kalInfo and kalInfo.name) or "Kalimdor",
                    active = (not UI.inWorldView and activeCont == K.CONT_KALIMDOR),
                    onClick = function() TM.ZoomToContinent(false, K.CONT_KALIMDOR) end,
                },
            }
            UI.contMenu:OpenFor(self, items)
        end,
        tip = function(owner)
            GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetText("Continent", K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:AddLine("Frame Eastern Kingdoms or Kalimdor on the Flight Map.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end,
    })

    UI.navZoneBtn = ns.Look:CreateNavButton(UI.headerBar, "Zone / Instance", {
        name = "XiusMapsFlightNavZoneButton",
        dropdown = true,
        onClick = function(self)
            if UI.zoneMenu and UI.zoneMenu:IsShown() then UI.zoneMenu:Hide() return end
            UI.HideNavMenus()
            if not UI.zoneMenu then
                UI.zoneMenu = ns.Look:CreateDropdownMenu(container, "XiusMapsFlightZoneMenu", 250, 360)
            end
            local activeCont = UI.inWorldView and nil or (UI.selectedContID or currentContMapID)
            local zones = E.ListZonesForContinent and E.ListZonesForContinent(activeCont) or {}
            local items = {}
            if #zones > 0 then
                items[#items + 1] = { kind = "header", text = "ZONES" }
                for _, z in ipairs(zones) do
                    items[#items + 1] = {
                        kind = "entry",
                        text = z.name,
                        active = (UI.selectedZoneName == z.name),
                        onClick = function()
                            UI.inWorldView = false
                            UI.selectedZoneName = z.name
                            TM.ZoomToRect(z.l, z.r, z.t, z.b, 1.08, false)
                            if UI.UpdateNavBar then UI.UpdateNavBar() end
                        end,
                    }
                end
            end
            -- Dungeons & Raids: open directly inside WorldMapFrame
            local dungeons, raids, seenInst = {}, {}, {}
            local places = ns.MapPlaces and ns.MapPlaces.instances or {}
            for _, g in ipairs(places) do
                for _, inst in ipairs(g[4] or {}) do
                    local iname = ns.MapStitch and ns.MapStitch.InstanceName and ns.MapStitch.InstanceName(inst) or inst[2]
                    if iname and not seenInst[iname] then
                        seenInst[iname] = true
                        local bucket = inst[3] and raids or dungeons
                        bucket[#bucket + 1] = { name = iname, minLvl = inst[4], maxLvl = inst[5] }
                    end
                end
            end
            table.sort(dungeons, function(a, b) return a.name < b.name end)
            table.sort(raids, function(a, b) return a.name < b.name end)
            if #dungeons > 0 then
                items[#items + 1] = { kind = "header", text = "DUNGEONS" }
                for _, d in ipairs(dungeons) do
                    local lvl = (d.minLvl and d.minLvl > 0) and (d.maxLvl and d.maxLvl > d.minLvl and ("|cff998866%d-%d|r"):format(d.minLvl, d.maxLvl) or ("|cff998866%d|r"):format(d.minLvl)) or ""
                    items[#items + 1] = {
                        kind = "entry",
                        text = d.name,
                        right = lvl,
                        onClick = function()
                            if ns.WorldMap and ns.WorldMap.OpenInstanceByKey then
                                ns.WorldMap.OpenInstanceByKey(d.name)
                            end
                        end,
                    }
                end
            end
            if #raids > 0 then
                items[#items + 1] = { kind = "header", text = "RAIDS" }
                for _, r in ipairs(raids) do
                    local lvl = (r.minLvl and r.minLvl > 0) and (r.maxLvl and r.maxLvl > r.minLvl and ("|cff998866%d-%d|r"):format(r.minLvl, r.maxLvl) or ("|cff998866%d|r"):format(r.minLvl)) or ""
                    items[#items + 1] = {
                        kind = "entry",
                        text = r.name,
                        right = lvl,
                        onClick = function()
                            if ns.WorldMap and ns.WorldMap.OpenInstanceByKey then
                                ns.WorldMap.OpenInstanceByKey(r.name)
                            end
                        end,
                    }
                end
            end
            UI.zoneMenu:OpenFor(self, items)
        end,
        tip = function(owner)
            GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetText("Zone / Instance", K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:AddLine("Zoom to a zone on the Flight Map, or open any Dungeon/Raid map.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end,
    })

    -- Compact text link used only on Blizzard's standard TaxiFrame title bar to switch back to Xius Map View
    UI.modeToggleLink = CreateFrame("Button", nil, TaxiFrame)
    UI.modeToggleLink:SetSize(100, 18)
    local linkText = UI.modeToggleLink:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    linkText:SetPoint("RIGHT", UI.modeToggleLink, "RIGHT", 0, 0)
    linkText:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
    UI.modeToggleLink.text = linkText

    UI.modeToggleLink:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1.0, 1.0, 1.0, 1)
    end)
    UI.modeToggleLink:SetScript("OnLeave", function(self)
        self.text:SetTextColor(K.GOLD[1], K.GOLD[2], K.GOLD[3], 1)
    end)
    UI.modeToggleLink:SetScript("OnClick", function()
        Addon.Config.Set("enabled", true)
        TM.UpdateModeUI()
    end)
    UI.modeToggleLink:Hide()

    -- Filter strip under the navigation bar (#111318 / #FFD100): 4 filter toggles left, [Here] + [Blizzard] right
    UI.toolbar = CreateFrame("Frame", nil, container)
    UI.toolbar:SetPoint("TOPLEFT", container, "TOPLEFT", 10, -60)
    UI.toolbar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -10, -60)
    UI.toolbar:SetHeight(28)
    UI.toolbar:SetFrameLevel(container:GetFrameLevel() + 65)
    ns.Look:PaintBox(UI.toolbar, ns.Look.COLORS.BAR, ns.Look.COLORS.GOLD_DIM, 0.97)
    UI.toolbar:EnableMouse(true)
    UI.toolbar:RegisterForDrag("LeftButton")
    UI.toolbar:SetScript("OnDragStart", StartWindowDrag)
    UI.toolbar:SetScript("OnDragStop", SaveWindowPosition)

    UI.cbUnlearned = CreateToolbarToggle(
        UI.toolbar,
        L("BTN_UNLEARNED"),
        L("BTN_UNLEARNED_TIP"),
        "showUnlearned",
        function()
            BuildFlightNodes()
            TM.RebuildPins()
        end
    )

    UI.cbMini = CreateToolbarToggle(
        UI.toolbar,
        L("BTN_MINIMAP"),
        L("BTN_MINIMAP_TIP"),
        "showMinimap",
        function()
            TM.ApplyCamera()
        end
    )

    UI.cbQuests = CreateToolbarToggle(
        UI.toolbar,
        L("BTN_QUESTS"),
        L("BTN_QUESTS_TIP"),
        "showQuests",
        function()
            TM.RebuildPins()
        end
    )

    UI.cbDungeons = CreateToolbarToggle(
        UI.toolbar,
        L("BTN_DUNGEONS"),
        L("BTN_DUNGEONS_TIP"),
        "showDungeons",
        function()
            TM.RebuildPins()
        end
    )

    UI.cbUnlearned:SetPoint("LEFT", UI.toolbar, "LEFT", 6, 0)
    UI.cbMini:SetPoint("LEFT", UI.cbUnlearned, "RIGHT", 6, 0)
    UI.cbQuests:SetPoint("LEFT", UI.cbMini, "RIGHT", 6, 0)
    UI.cbDungeons:SetPoint("LEFT", UI.cbQuests, "RIGHT", 6, 0)

    UI.modeToggleBtn = ns.Look:CreateNavButton(UI.toolbar, L("TOGGLE_BLIZZARD") or "Blizzard", {
        height = 20,
        fontSize = 10,
        onClick = function()
            Addon.Config.Set("enabled", false)
            TM.UpdateModeUI()
        end,
        tip = function(owner)
            GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:SetText(L("TOGGLE_BLIZZARD") or "Blizzard Flight Map", K.GOLD[1], K.GOLD[2], K.GOLD[3])
            GameTooltip:Show()
        end,
    })
    UI.modeToggleBtn:SetPoint("RIGHT", UI.toolbar, "RIGHT", -6, 0)

    UI.UpdateNavBar = function()
        if not (UI.headerBar and UI.navWorldBtn and UI.navContBtn and UI.navZoneBtn) then return end
        local activeCont = UI.selectedContID or currentContMapID or K.CONT_EK
        local cInfo = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(activeCont)
        local cName = (cInfo and cInfo.name) or (activeCont == K.CONT_KALIMDOR and "Kalimdor" or "Eastern Kingdoms")
        UI.navWorldBtn:SetActive(UI.inWorldView and true or false)
        UI.navContBtn:SetLabel(cName, 92, 175)
        UI.navContBtn:SetActive(not UI.inWorldView and not UI.selectedZoneName)
        UI.navZoneBtn:SetLabel(UI.selectedZoneName or "Zone / Instance", 112, 220)
        UI.navZoneBtn:SetActive(UI.selectedZoneName ~= nil)

        local barW = Safe.Width(UI.headerBar) or ((container:GetWidth() or K.WIN_W) - ns.Look.CHROME.NAV_LEFT + ns.Look.CHROME.NAV_RIGHT)
        local worldW = 54
        UI.navWorldBtn:SetWidth(worldW)
        local avail = max(180, barW - 12 - worldW - 10)
        local contW = UI.navContBtn:GetWidth() or 120
        local zoneW = UI.navZoneBtn:GetWidth() or 140
        if contW + zoneW > avail then
            local scale = avail / (contW + zoneW)
            contW = max(78, floor(contW * scale))
            zoneW = max(94, floor(zoneW * scale))
        end
        UI.navContBtn:SetWidth(contW)
        UI.navZoneBtn:SetWidth(zoneW)

        UI.navWorldBtn:ClearAllPoints()
        UI.navWorldBtn:SetPoint("LEFT", UI.headerBar, "LEFT", 6, 0)
        UI.navContBtn:ClearAllPoints()
        UI.navContBtn:SetPoint("LEFT", UI.navWorldBtn, "RIGHT", 5, 0)
        UI.navZoneBtn:ClearAllPoints()
        UI.navZoneBtn:SetPoint("LEFT", UI.navContBtn, "RIGHT", 5, 0)
    end

    UI.LayoutChrome = function()
        if not container then return end
        local CH = ns.Look.CHROME
        -- Keep Settings gear strictly 6px right of centered titleText
        if UI.gearBtn and UI.titleText then
            UI.gearBtn:ClearAllPoints()
            UI.gearBtn:SetPoint("LEFT", UI.titleText, "RIGHT", CH.GEAR_GAP, 0)
        end
        -- Fit search box cleanly between gear's right edge and Maximize/Restore's left edge
        if UI.searchBox and UI.maxMinBtn then
            local rightEdge = Safe.Left(UI.maxMinBtn)
            local gearRight = UI.gearBtn and Safe.Number(Safe.Call(UI.gearBtn.GetRight, UI.gearBtn))
            local sw = 120
            if rightEdge and gearRight then
                local room = rightEdge - gearRight - 2 * CH.SEARCH_GAP - 4
                sw = max(CH.SEARCH_MIN, min(CH.SEARCH_MAX, floor(room)))
            else
                local winW = Safe.Width(container) or K.WIN_W
                sw = max(CH.SEARCH_MIN, min(CH.SEARCH_MAX, floor(winW * 0.22)))
            end
            UI.searchBox:SetWidth(sw)
            UI.searchBox:ClearAllPoints()
            UI.searchBox:SetPoint("RIGHT", UI.maxMinBtn, "LEFT", -CH.SEARCH_GAP, 0)
        end
        if UI.UpdateNavBar then UI.UpdateNavBar() end
    end

    container:HookScript("OnSizeChanged", function()
        if UI.LayoutChrome then UI.LayoutChrome() end
    end)
    UI.LayoutChrome()

    -- Status bar: control hints on the left, "Xius Maps" in gold on the right
    UI.statusBar = CreateFrame("Frame", nil, container)
    UI.statusBar:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 10, 8)
    UI.statusBar:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -10, 8)
    UI.statusBar:SetHeight(22)
    UI.statusBar:SetFrameLevel(container:GetFrameLevel() + 65)
    Paint(UI.statusBar, K.BAR, K.TRIM)

    local brandText = UI.statusBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    brandText:SetPoint("RIGHT", UI.statusBar, "RIGHT", -8, 0)
    StyleText(brandText, 10, K.GOLD)
    brandText:SetText("Xius Maps")

    local hintText = UI.statusBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintText:SetPoint("LEFT", UI.statusBar, "LEFT", 8, 0)
    hintText:SetPoint("RIGHT", brandText, "LEFT", -10, 0)
    hintText:SetJustifyH("LEFT")
    hintText:SetWordWrap(false)
    StyleText(hintText, 10, K.MUTED)
    hintText:SetText(L("HINT_CONTROLS"))

    -- Map well: deep warm charcoal with a 1px trim
    UI.viewFrame = CreateFrame("Frame", nil, container)
    UI.viewFrame:SetPoint("TOPLEFT", UI.toolbar, "BOTTOMLEFT", 0, -6)
    UI.viewFrame:SetPoint("BOTTOMRIGHT", UI.statusBar, "TOPRIGHT", 0, 6)
    Paint(UI.viewFrame, K.BG_DEEP, K.TRIM)

    view = CreateFrame("Frame", "XiusMapsFlightViewport", UI.viewFrame)
    view:SetPoint("TOPLEFT", UI.viewFrame, "TOPLEFT", 1, -1)
    view:SetPoint("BOTTOMRIGHT", UI.viewFrame, "BOTTOMRIGHT", -1, 1)
    view:SetClipsChildren(true)
    view:EnableMouse(true)
    view:EnableMouseWheel(true)

    local W, H = E.Size()
    canvas = CreateFrame("Frame", nil, view)
    canvas:SetSize(W, H)
    canvas:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)

    E.Build(canvas, view)

    -- Corner "Here" button anchored in the exact bottom-left viewport corner (matching WorldMapFrame overlays)
    UI.btnHere = CreateFrame("Button", "XiusMapsFlightHereButton", view)
    UI.btnHere:SetHeight(24)
    UI.btnHere:SetFrameLevel(view:GetFrameLevel() + 90)
    UI.btnHere:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 8, 8)
    ns.Look:PaintBox(UI.btnHere, ns.Look.COLORS.BG, ns.Look.COLORS.GOLD_DIM, 0.94)
    local hereIcon = UI.btnHere:CreateTexture(nil, "ARTWORK")
    hereIcon:SetSize(14, 14)
    hereIcon:SetPoint("LEFT", UI.btnHere, "LEFT", 6, 0)
    hereIcon:SetTexture("Interface\\Icons\\Ability_Mount_Wyvern_01")
    hereIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hereLabel = UI.btnHere:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hereLabel:SetPoint("LEFT", hereIcon, "RIGHT", 5, 0)
    StyleText(hereLabel, 11, K.GOLD)
    hereLabel:SetText(L("BTN_HERE") or "Here")
    UI.btnHere:SetWidth(max(58, floor(hereLabel:GetStringWidth() + 0.5) + 32))
    UI.btnHere:SetScript("OnEnter", function(self)
        ns.Look:PaintBox(self, ns.Look.COLORS.BTN_HOVER, ns.Look.COLORS.GOLD, 0.98)
        GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
        GameTooltip:SetText(L("BTN_HERE") or "Here", K.GOLD[1], K.GOLD[2], K.GOLD[3])
        GameTooltip:AddLine(L("BTN_HERE_TIP") or "Center on your current flight master.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    UI.btnHere:SetScript("OnLeave", function(self)
        ns.Look:PaintBox(self, ns.Look.COLORS.BG, ns.Look.COLORS.GOLD_DIM, 0.94)
        GameTooltip:Hide()
    end)
    UI.btnHere:SetScript("OnClick", function()
        UI.inWorldView = false
        UI.selectedZoneName = nil
        TM.ZoomToHere(false)
        if UI.UpdateNavBar then UI.UpdateNavBar() end
    end)

    -- Bottom-right Cursor / Player coordinate readout pill (exact WorldMapFrame styling from Map\Extras.lua)
    local coordBar = CreateFrame("Frame", "XiusMapsFlightCoordsBar", view)
    coordBar:SetSize(1, 24)
    coordBar:SetFrameLevel(view:GetFrameLevel() + 90)
    coordBar:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -8, 8)
    UI.coordsBar = coordBar

    local function MakeCoordPill(labelText)
        local pill = CreateFrame("Frame", nil, coordBar)
        pill:SetHeight(24)
        ns.Look:PaintBox(pill, { 0.067, 0.075, 0.094 }, { 0.165, 0.184, 0.239, 1 }, 0.94)
        local fs = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", 10, 0)
        StyleText(fs, 12, K.GOLD)
        fs:SetText(labelText or "")
        fs.at = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs.at:SetPoint("RIGHT", -10, 0)
        fs.at:SetWidth(74)
        fs.at:SetJustifyH("RIGHT")
        StyleText(fs.at, 12, K.TEXT_BRIGHT)
        local w = floor((fs:GetStringWidth() or 0) + 74 + 30.5)
        pill.xmWidth = w
        pill:SetWidth(w)
        return pill, fs
    end

    local playerPill, playerFS = MakeCoordPill(PLAYER or "Player")
    playerPill:SetPoint("RIGHT", coordBar, "RIGHT", 0, 0)
    local cursorPill, cursorFS = MakeCoordPill("")
    cursorPill:SetPoint("RIGHT", playerPill, "LEFT", -6, 0)
    cursorPill:Hide()
    UI.coordPlayer, UI.coordCursor, UI.coordCursorPill = playerFS, cursorFS, cursorPill

    UI.UpdateCoords = function()
        if not (UI.coordsBar and UI.coordPlayer and UI.coordCursor and UI.coordCursorPill) then return end
        local function fmtCoord(x, y)
            if not (TM.IsSafeNum(x) and TM.IsSafeNum(y)) or x < 0 or x > 1 or y < 0 or y > 1 then
                return "|cff808080--|r"
            end
            return format("%.1f, %.1f", x * 100, y * 100)
        end
        local _, px, py = Safe.PlayerPos()
        UI.coordPlayer.at:SetText(fmtCoord(px, py))
        if view and view:IsShown() and view:IsMouseOver() then
            local u, v, _, _, validCursor = CursorInView()
            if not validCursor or not (TM.IsSafeNum(u) and TM.IsSafeNum(v)) then
                UI.coordCursorPill:Hide()
                return
            end
            local chain = E.ChainAt(u, v)
            local id = chain and chain[#chain]
            local l, r, t, b
            if id then
                l, r, t, b = E.Rect(id)
            end
            local zx, zy = -1, -1
            if TM.IsSafeNum(l) and TM.IsSafeNum(r) and TM.IsSafeNum(t) and TM.IsSafeNum(b) and r > l and b > t then
                zx, zy = (u - l) / (r - l), (v - t) / (b - t)
            end
            local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
            UI.coordCursor:SetText((info and info.name) or "Cursor")
            UI.coordCursor.at:SetText(fmtCoord(zx, zy))
            local sw = UI.coordCursor:GetStringWidth()
            local w = floor((TM.IsSafeNum(sw) and sw or 0) + 74 + 30.5)
            if UI.coordCursorPill.xmWidth ~= w then
                UI.coordCursorPill.xmWidth = w
                UI.coordCursorPill:SetWidth(w)
            end
            UI.coordCursorPill:Show()
        else
            UI.coordCursorPill:Hide()
        end
    end

    view:SetScript("OnMouseWheel", function(_, delta)
        if not TM.IsSafeNum(delta) or delta == 0 then return end
        local u, v, rx, ry, validCursor = CursorInView()
        if not validCursor then return end
        local factor = 2 ^ ((delta > 0 and 1 or -1) * K.WHEEL_STEP)
        local maxZ = Addon.Config.Get("maxZoom") or 48
        local newZoom = Clamp(targetZoom * factor, 0.85, maxZ)

        local vw, vh = view:GetSize()
        if not (TM.IsSafeNum(vw) and TM.IsSafeNum(vh) and vw > 0 and vh > 0) then return end
        local base = min(vw / W, vh / H)
        local newEff = max(0.05, base * newZoom)

        UI.zoomAnchor = { u = u, v = v, rx = rx, ry = ry }
        local newU = u - (rx * vw) / (W * newEff)
        local newV = v - (ry * vh) / (H * newEff)
        TM.SetViewTarget(newU, newV, newZoom, false, true)
    end)

    view:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            local scale = Safe.EffectiveScale(view)
            local cx, cy = Safe.CursorPosition()
            if not (TM.IsSafeNum(scale) and scale > 0 and TM.IsSafeNum(cx) and TM.IsSafeNum(cy)) then
                return
            end
            UI.zoomAnchor = nil
            isDragging = true
            dragMoved = false
            dragStartX, dragStartY = cx / scale, cy / scale
            dragStartU, dragStartV = camU, camV
        end
    end)

    view:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            local wasMoved = dragMoved
            isDragging = false
            dragMoved = false
            if not wasMoved then
                local u, v, _, _, validCursor = CursorInView()
                if not validCursor then return end
                local chain = E.ChainAt(u, v)
                local zoneID = chain and chain[#chain]
                if zoneID then
                    local l, r, t, b = E.Rect(zoneID)
                    if l then
                        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(zoneID)
                        UI.inWorldView = false
                        UI.selectedZoneName = (info and info.name) or nil
                        TM.ZoomToRect(l, r, t, b, 1.08, false)
                        if UI.UpdateNavBar then UI.UpdateNavBar() end
                    end
                end
            end
        elseif button == "RightButton" then
            if IsControlKeyDown() then
                local u, v, _, _, validCursor = CursorInView()
                if not validCursor then return end
                local ok, wm = pcall(ns.GetModule, ns, "worldmap", true)
                if ok and wm and wm.DropCustomWaypoint then
                    wm.DropCustomWaypoint(u, v)
                end
                return
            end
            TM.ResetZoom()
        elseif button == "MiddleButton" then
            TM.ZoomToHere(false)
        end
    end)

    view:SetScript("OnSizeChanged", function()
        TM.ApplyCamera()
    end)

    view:SetScript("OnUpdate", OnViewUpdate)
end

function TM.OnTaxiOpened()
    if isHandlingTaxiOpen or not TaxiFrame then return end
    BuildUI()
    EnsureBlizzardButtonsKeepDistantVisible()
    UI.openingTaxi = true
    TM.UpdateModeUI()
    UI.openingTaxi = false

    if Addon.Config.Get("enabled") then
        if UI.searchBox then UI.searchBox:SetText("") end
        searchFilter = ""
        UI.selectedContID = nil
        UI.selectedZoneName = nil
        UI.inWorldView = false
        UI.zoomAnchor = nil
        BuildFlightNodes()
        TM.RebuildPins()
        -- Open directly at full-continent overview zoom so every flight node, curved path, and timer is visible at once
        TM.FrameContinent()
        if UI.LayoutChrome then UI.LayoutChrome() end
        if UI.UpdateCoords then UI.UpdateCoords() end
        C_Timer.After(0, function()
            if UI.LayoutChrome then UI.LayoutChrome() end
            if UI.UpdateCoords then UI.UpdateCoords() end
        end)
    end
end

function TM.OnTaxiClosed()
    isDragging = false
    UI.zoomAnchor = nil
    hoveredNode = nil
    if UI.HideNavMenus then UI.HideNavMenus() end
    GameTooltip:Hide()
    if Addon.Quests then
        Addon.Quests.Release()
    end
    if Addon.Dungeons then
        Addon.Dungeons.Release()
    end
    E.FreeMinimap()
end

function TM.ResetWindow()
    -- the window has one fixed size now; only its place on screen can be reset
    Addon.Config.ResetWindow()
    if InCombatLockdown() then
        UI._pendingReset = true
        return
    end
    if TaxiFrame then
        TaxiFrame:ClearAllPoints()
        TaxiFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
        TM.ApplyWindowGeometry()
    end
end

function TM.Init()
    RefreshLocalizedTaxiNames()

    local evFrame = CreateFrame("Frame")
    evFrame:RegisterEvent("TAXIMAP_OPENED")
    evFrame:RegisterEvent("TAXIMAP_CLOSED")
    evFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    evFrame:SetScript("OnEvent", function(_, event)
        if event == "TAXIMAP_OPENED" then
            TM.OnTaxiOpened()
        elseif event == "TAXIMAP_CLOSED" then
            TM.OnTaxiClosed()
        elseif event == "PLAYER_REGEN_ENABLED" then
            if UI._pendingHideTaxi then
                UI._pendingHideTaxi = nil
                if TaxiFrame and TaxiFrame:IsShown() then
                    HideUIPanel(TaxiFrame)
                end
            end
            if UI._pendingReset then
                UI._pendingReset = nil
                TM.ResetWindow()
            elseif UI._pendingGeometry then
                UI._pendingGeometry = nil
                if TaxiFrame and TaxiFrame:IsShown() then
                    TM.ApplyWindowGeometry()
                end
            end
        end
    end)
end
