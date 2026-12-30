--[[
    Xius Maps — World Map Geometry & Projection (Azeroth / EK / Kalimdor / Zones)
    Secret-safe coordinate transforms with no space/cosmic/multi-world layers.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_max = math.max
local math_min = math.min

local Safe = ns.Safe
local Data = ns.Data
local Geometry = {}
ns.WorldMap.Geometry = Geometry

local WORLD_MAP_ID = 947
local CONTINENTS = {
    [1415] = 0, -- Eastern Kingdoms
    [1414] = 1, -- Kalimdor
}
local CITIES = {
    [1453] = 1429,
    [1454] = 1411,
    [1455] = 1426,
    [1456] = 1412,
    [1457] = 1438,
    [1458] = 1420,
}

local boxes = {}
local worldRects = {}
local zoneContinentCache = {}
local placesCache = {}
-- Zephras Isle is a world-map child. Its satellite view uses the island
-- artwork bounds, not a Kalimdor continent crop.
local SATELLITE_ZONE_CONTINENT = {
    [2521] = 1,
}
local SATELLITE_ZONE_RECT = {
    [2521] = { 0.3422166293810589, 0.38852535421400366, 0.5855390100671141, 0.6727873322147651 },
}

function Geometry.WorldMapID()
    return WORLD_MAP_ID
end

local function ReadWorldPos(mapID, u, v)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(u, v))
    if not ok then
        return nil
    end
    continent = Safe.Number(continent)
    if not continent or not pos or Safe.IsSecret(pos) then
        return nil
    end
    local x, y = pos:GetXY()
    x, y = Safe.Number(x), Safe.Number(y)
    if not (x and y) then
        return nil
    end
    return continent, x, y
end

local function StoreBox(mapID, continent, x0, y0, x1, y1)
    if not (continent and x0 and y0 and x1 and y1 and x1 ~= x0 and y1 ~= y0) then
        return nil
    end
    local b = { continent = continent, x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
    boxes[mapID] = b
    return b
end

function Geometry.GetBox(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return nil
    end
    local b = boxes[mapID]
    if b then
        return b
    end
    local c0, x0, y0 = ReadWorldPos(mapID, 0, 0)
    local c1, x1, y1 = ReadWorldPos(mapID, 1, 1)
    if c0 and c1 and c0 == c1 then
        b = StoreBox(mapID, c0, x0, y0, x1, y1)
        if b then
            return b
        end
    end
    -- Floating-isle corners can miss the world query. Sample inside the map
    -- and stretch those points back to the full 0-1 box.
    local cA, xA, yA = ReadWorldPos(mapID, 0.1, 0.1)
    local cB, xB, yB = ReadWorldPos(mapID, 0.9, 0.9)
    if cA and cB and cA == cB and xA and xB and yA and yB and xB ~= xA and yB ~= yA then
        local dx = (xB - xA) / 0.8
        local dy = (yB - yA) / 0.8
        return StoreBox(mapID, cA, xA - 0.1 * dx, yA - 0.1 * dy, xA + 0.9 * dx, yA + 0.9 * dy)
    end
    return nil
end

function Geometry.WorldToMap(mapID, wx, wy)
    local b = Geometry.GetBox(mapID)
    if not b then
        return nil, nil
    end
    return (wy - b.y0) / (b.y1 - b.y0), (wx - b.x0) / (b.x1 - b.x0)
end

function Geometry.MapToWorld(mapID, u, v)
    local b = Geometry.GetBox(mapID)
    if not b then
        return nil, nil
    end
    return b.x0 + v * (b.x1 - b.x0), b.y0 + u * (b.y1 - b.y0)
end

function Geometry.ContinentMapIDFor(mapIndex)
    for mapID, idx in pairs(CONTINENTS) do
        if idx == mapIndex then
            return mapID
        end
    end
    return nil
end

local function ContinentFromParentChain(mapID)
    if not (C_Map and C_Map.GetMapInfo) then
        return nil
    end
    local seen = {}
    local id = mapID
    for _ = 1, 8 do
        if not id or seen[id] then
            return nil
        end
        seen[id] = true
        if CONTINENTS[id] ~= nil then
            return CONTINENTS[id]
        end
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if not ok or type(info) ~= "table" or Safe.IsSecret(info) then
            return nil
        end
        id = Safe.Number(info.parentMapID)
    end
    return nil
end

local function WorldMapPosFromContinent(contIdx, wx, wy)
    if not (contIdx and wx and wy and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil, nil
    end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, contIdx, CreateVector2D(wx, wy), WORLD_MAP_ID)
    if not ok or not pos or Safe.IsSecret(pos) then
        return nil, nil
    end
    local u, v = pos:GetXY()
    return Safe.Number(u), Safe.Number(v)
end

local function ContinentIndexFromWorldUV(u, v)
    if not (u and v) then
        return nil
    end
    local best, bestArea
    for contMap, idx in pairs(CONTINENTS) do
        local l, r, t, b = Geometry.GetWorldRect(contMap)
        if l and r and t and b and u >= l and u <= r and v >= t and v <= b then
            local area = (r - l) * (b - t)
            if not bestArea or area < bestArea then
                best, bestArea = idx, area
            end
        end
    end
    if best ~= nil then
        return best
    end
    local side = Geometry.Side and Geometry.Side(u)
    return side and CONTINENTS[side] or nil
end

local function ContinentIndexForWorldChild(mapID)
    local box = Geometry.GetBox(mapID)
    if not box then
        return SATELLITE_ZONE_CONTINENT[mapID]
    end
    local wx = (box.x0 + box.x1) * 0.5
    local wy = (box.y0 + box.y1) * 0.5
    local u, v = WorldMapPosFromContinent(box.continent, wx, wy)
    if not (u and v) then
        u, v = WorldMapPosFromContinent(1, wx, wy)
    end
    if not (u and v) then
        u, v = WorldMapPosFromContinent(0, wx, wy)
    end
    return ContinentIndexFromWorldUV(u, v) or SATELLITE_ZONE_CONTINENT[mapID]
end

function Geometry.ContinentIndexForHost(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return nil
    end
    if CONTINENTS[mapID] ~= nil then
        return CONTINENTS[mapID]
    end
    if zoneContinentCache[mapID] ~= nil then
        return zoneContinentCache[mapID] or nil
    end
    local explicit = SATELLITE_ZONE_CONTINENT[mapID]
    if not (C_Map and C_Map.GetMapInfo) then
        return explicit
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or type(info) ~= "table" or Safe.IsSecret(info) then
        return explicit
    end
    local mType = Safe.Number(info.mapType)
    local parentID = Safe.Number(info.parentMapID)
    local chainCont = ContinentFromParentChain(parentID or mapID)
    local contIdx = explicit
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    if not contIdx and (mType == zoneType or chainCont ~= nil or parentID == WORLD_MAP_ID) then
        local b = Geometry.GetBox(mapID)
        if b and (b.continent == 0 or b.continent == 1) then
            if chainCont == nil or chainCont == b.continent then
                contIdx = b.continent
            end
        elseif chainCont ~= nil and b then
            -- Forever zones can report a non-classic continent index.
            contIdx = chainCont
        elseif chainCont ~= nil and parentID and CONTINENTS[parentID] ~= nil then
            contIdx = chainCont
        elseif parentID == WORLD_MAP_ID then
            -- Zephras Isle and any other world-map child never reach EK/Kalimdor.
            contIdx = ContinentIndexForWorldChild(mapID)
        end
    elseif not contIdx and CITIES[mapID] then
        local outerInfo = pcall(C_Map.GetMapInfo, CITIES[mapID])
        if outerInfo then
            local b = Geometry.GetBox(mapID)
            if b and (b.continent == 0 or b.continent == 1) then
                contIdx = b.continent
            end
        end
    end
    if contIdx then
        zoneContinentCache[mapID] = contIdx
        return contIdx
    end
    return explicit
end

function Geometry.IsSupportedHost(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return false
    end
    if mapID == WORLD_MAP_ID or CONTINENTS[mapID] ~= nil then
        return true
    end
    return Geometry.ContinentIndexForHost(mapID) ~= nil
end

function Geometry.GetWorldRect(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return nil
    end
    if mapID == WORLD_MAP_ID then
        return 0, 1, 0, 1
    end
    -- Zephras Isle uses its own island artwork. Do not crop it from Kalimdor.
    local isleRect = SATELLITE_ZONE_RECT[mapID]
    if isleRect then
        return isleRect[1], isleRect[2], isleRect[3], isleRect[4]
    end
    local cached = worldRects[mapID]
    if cached then
        return cached[1], cached[2], cached[3], cached[4]
    end
    local contIdx = CONTINENTS[mapID]
    if contIdx ~= nil then
        if C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
            local x0, y0 = Geometry.MapToWorld(mapID, 0.4, 0.4)
            local x1, y1 = Geometry.MapToWorld(mapID, 0.6, 0.6)
            if x0 and y0 and x1 and y1 then
                local ok0, _, p0 = pcall(C_Map.GetMapPosFromWorldPos, contIdx, CreateVector2D(x0, y0), WORLD_MAP_ID)
                local ok1, _, p1 = pcall(C_Map.GetMapPosFromWorldPos, contIdx, CreateVector2D(x1, y1), WORLD_MAP_ID)
                if ok0 and ok1 and p0 and p1 and not Safe.IsSecret(p0) and not Safe.IsSecret(p1) then
                    local u0, v0 = p0:GetXY()
                    local u1, v1 = p1:GetXY()
                    u0, v0, u1, v1 = Safe.Number(u0), Safe.Number(v0), Safe.Number(u1), Safe.Number(v1)
                    if u0 and v0 and u1 and v1 and u1 > u0 and v1 > v0 then
                        local w = (u1 - u0) / 0.2
                        local h = (v1 - v0) / 0.2
                        cached = { u0 - 0.4 * w, u0 + 0.6 * w, v0 - 0.4 * h, v0 + 0.6 * h }
                        worldRects[mapID] = cached
                        return cached[1], cached[2], cached[3], cached[4]
                    end
                end
            end
        end
        return nil
    end

    local zoneCont = Geometry.ContinentIndexForHost(mapID)
    local contMap = zoneCont and Geometry.ContinentMapIDFor(zoneCont)
    if not contMap then
        return nil
    end

    local parentID
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            parentID = Safe.Number(info.parentMapID)
        end
    end
    local box = Geometry.GetBox(mapID)
    if parentID == WORLD_MAP_ID or SATELLITE_ZONE_CONTINENT[mapID] then
        local x0, y0 = Geometry.MapToWorld(mapID, 0, 0)
        local x1, y1 = Geometry.MapToWorld(mapID, 1, 1)
        if x0 and y0 and x1 and y1 then
            local srcCont = box and box.continent
            local u0, v0 = WorldMapPosFromContinent(srcCont, x0, y0)
            local u1, v1 = WorldMapPosFromContinent(srcCont, x1, y1)
            if not (u0 and v0 and u1 and v1) then
                u0, v0 = WorldMapPosFromContinent(zoneCont, x0, y0)
                u1, v1 = WorldMapPosFromContinent(zoneCont, x1, y1)
            end
            if u0 and v0 and u1 and v1 then
                local left, right = math_min(u0, u1), math_max(u0, u1)
                local top, bottom = math_min(v0, v1), math_max(v0, v1)
                if right > left and bottom > top then
                    cached = { left, right, top, bottom }
                    worldRects[mapID] = cached
                    return cached[1], cached[2], cached[3], cached[4]
                end
            end
        end
        -- A world-map child on a non-classic continent cannot be cropped
        -- through Kalimdor or Eastern Kingdoms world coordinates.
        if box and box.continent ~= 0 and box.continent ~= 1 then
            local fallback = SATELLITE_ZONE_RECT[mapID]
            if fallback then
                return fallback[1], fallback[2], fallback[3], fallback[4]
            end
            return nil
        end
    end

    local cl, cr, ct, cb = Geometry.GetWorldRect(contMap)
    if cl then
        local x0, y0 = Geometry.MapToWorld(mapID, 0, 0)
        local x1, y1 = Geometry.MapToWorld(mapID, 1, 1)
        if x0 and y0 and x1 and y1 then
            local u0, v0 = Geometry.WorldToMap(contMap, x0, y0)
            local u1, v1 = Geometry.WorldToMap(contMap, x1, y1)
            if u0 and v0 and u1 and v1 then
                cached = { cl + u0 * (cr - cl), cl + u1 * (cr - cl), ct + v0 * (cb - ct), ct + v1 * (cb - ct) }
                worldRects[mapID] = cached
                return cached[1], cached[2], cached[3], cached[4]
            end
        end
    end

    local fallback = SATELLITE_ZONE_RECT[mapID]
    if fallback then
        return fallback[1], fallback[2], fallback[3], fallback[4]
    end
    return nil
end

function Geometry.Convert(fromMapID, toMapID, u, v)
    if fromMapID == toMapID then
        return u, v
    end
    local l1, r1, t1, b1 = Geometry.GetWorldRect(fromMapID)
    local l2, r2, t2, b2 = Geometry.GetWorldRect(toMapID)
    if not (l1 and l2) or (r2 == l2) or (b2 == t2) then
        return nil, nil
    end
    return (l1 + u * (r1 - l1) - l2) / (r2 - l2), (t1 + v * (b1 - t1) - t2) / (b2 - t2)
end

function Geometry.WorldCoordsToHost(continentIndex, wx, wy, hostMapID)
    local contMap = Geometry.ContinentMapIDFor(continentIndex)
    if not contMap then
        return nil, nil
    end
    local u, v = Geometry.WorldToMap(contMap, wx, wy)
    if not (u and v) then
        return nil, nil
    end
    return Geometry.Convert(contMap, hostMapID, u, v)
end

function Geometry.GetLandPlaces(mapIndex, hostMapID)
    local lc = Data.LAND_CANVASES and Data.LAND_CANVASES[mapIndex]
    local contMap = Geometry.ContinentMapIDFor(mapIndex)
    if not (lc and contMap) then
        return nil
    end
    placesCache[mapIndex] = placesCache[mapIndex] or {}
    local hl, hr, ht, hb = Geometry.GetWorldRect(hostMapID)
    local sig = hl and (hl .. ":" .. hr .. ":" .. ht .. ":" .. hb) or nil
    local cachedPlaces = placesCache[mapIndex][hostMapID]
    if cachedPlaces and cachedPlaces._sig == sig then
        return cachedPlaces
    end
    local out = {}
    for lvl, lod in pairs(lc.lods) do
        local u0, v0 = Geometry.WorldCoordsToHost(mapIndex, lc.xmax, lc.ymax, hostMapID)
        local u1, v1 = Geometry.WorldCoordsToHost(mapIndex, lc.xmax - lod.height / lod.scale, lc.ymax - lod.width / lod.scale, hostMapID)
        if not (u0 and u1 and v0 and v1) then
            return nil
        end
        out[lvl] = { u0 = u0, v0 = v0, du = (u1 - u0) / lod.width, dv = (v1 - v0) / lod.height }
    end
    out._sig = sig
    placesCache[mapIndex][hostMapID] = out
    return out
end

function Geometry.View(map)
    if not map then
        return 0, 0, 1, 1
    end
    local container = map:GetCanvasContainer()
    local canvas = map:GetCanvas()
    local cw = Safe.Width(canvas, 1002)
    local ch = Safe.Height(canvas, 668)
    local vw = Safe.Width(container, cw)
    local vh = Safe.Height(container, ch)
    local scale = Safe.Number(container and container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    if cw <= 0 or ch <= 0 or scale <= 0 then
        return 0, 0, 1, 1
    end
    local spanW = (vw / scale) / cw
    local spanH = (vh / scale) / ch
    local nx = container and container.GetNormalizedHorizontalScroll and Safe.Number(container:GetNormalizedHorizontalScroll())
    local ny = container and container.GetNormalizedVerticalScroll and Safe.Number(container:GetNormalizedVerticalScroll())
    if nx and ny then
        return nx - spanW * 0.5, ny - spanH * 0.5, nx + spanW * 0.5, ny + spanH * 0.5
    end
    local sx = Safe.Number(container and container.GetHorizontalScroll and container:GetHorizontalScroll(), 0) or 0
    local sy = Safe.Number(container and container.GetVerticalScroll and container:GetVerticalScroll(), 0) or 0
    local left = sx / cw
    local top = sy / ch
    return left, top, left + spanW, top + spanH
end

function Geometry.GetZoom(map)
    local host = Safe.Number(map and map:GetMapID())
    if not host then
        return 1
    end
    local l, t, r, b = Geometry.View(map)
    local wl, wt = Geometry.Convert(host, WORLD_MAP_ID, l, t)
    local wr, wb = Geometry.Convert(host, WORLD_MAP_ID, r, b)
    if wl and wr and wt and wb and wr > wl and wb > wt then
        return math_max(1 / (wr - wl), 1 / (wb - wt))
    end
    if r > l and b > t then
        return math_max(1 / (r - l), 1 / (b - t))
    end
    return 1
end

function Geometry.PixelsPerUnit(frame)
    local eff = Safe.Number(frame and frame.GetEffectiveScale and frame:GetEffectiveScale(), 1) or 1
    local px = (PixelUtil and PixelUtil.GetPixelToUIUnitFactor and Safe.Number(PixelUtil.GetPixelToUIUnitFactor(), 1)) or 1
    if px <= 0 then
        px = 1
    end
    return eff / px
end

function Geometry.ClearCache()
    worldRects = {}
    placesCache = {}
    zoneContinentCache = {}
    boxes = {}
end

function Geometry.Reach()
    local left, right, top, bottom = 0, 1, 0, 1
    for mapID in pairs(CONTINENTS) do
        local l, r, t, b = Geometry.GetWorldRect(mapID)
        if not l then
            return nil
        end
        left = math_min(left, l)
        right = math_max(right, r)
        top = math_min(top, t)
        bottom = math_max(bottom, b)
    end
    return left, right, top, bottom
end

function Geometry.Side(u)
    local bestID, least
    for mapID in pairs(CONTINENTS) do
        local l, r = Geometry.GetWorldRect(mapID)
        if not l then
            return nil
        end
        local off = u - (l + r) / 2
        if off < 0 then
            off = -off
        end
        if not least or off < least then
            bestID, least = mapID, off
        end
    end
    return bestID
end

function Geometry.Fit(mapID, left, top, right, bottom)
    local l, r, t, b = Geometry.GetWorldRect(mapID)
    if not (l and r and t and b and right > left and bottom > top) then
        return nil
    end
    return math_max((r - l) / (right - left), (b - t) / (bottom - top))
end

function Geometry.ViewOnWorld(map)
    local host = Safe.Number(map and map:GetMapID())
    if not host then
        return nil
    end
    local l, t, r, b = Geometry.View(map)
    local wl, wt = Geometry.Convert(host, WORLD_MAP_ID, l, t)
    local wr, wb = Geometry.Convert(host, WORLD_MAP_ID, r, b)
    if wl and wr and wt and wb then
        return wl, wt, wr, wb
    end
    return nil
end

function Geometry.ZoneAt(contMapID, u, v)
    if not (u and v) or u < 0 or u > 1 or v < 0 or v > 1 then
        return nil, nil
    end
    if not (C_Map and C_Map.GetMapInfoAtPosition) then
        return nil, nil
    end
    local ok, info = pcall(C_Map.GetMapInfoAtPosition, contMapID, u, v)
    if not ok or type(info) ~= "table" or Safe.IsSecret(info) then
        return nil, nil
    end
    local hitID = Safe.Number(info.mapID)
    if not hitID then
        return nil, nil
    end
    local city = CITIES[hitID] and hitID or nil
    local zone = CITIES[hitID] or hitID
    local zoneCont = Geometry.ContinentIndexForHost(zone)
    if zoneCont ~= nil and zoneCont == CONTINENTS[contMapID] then
        local validCity = (city and Geometry.ContinentIndexForHost(city) == CONTINENTS[contMapID]) and city or nil
        return zone, validCity
    end
    return nil, nil
end

function Geometry.IsZoneHost(mapID)
    mapID = Safe.Number(mapID)
    if not mapID or mapID == WORLD_MAP_ID or CONTINENTS[mapID] ~= nil then
        return false
    end
    return Geometry.ContinentIndexForHost(mapID) ~= nil
end

function Geometry.IsContinentHost(mapID)
    mapID = Safe.Number(mapID)
    return mapID ~= nil and CONTINENTS[mapID] ~= nil
end
