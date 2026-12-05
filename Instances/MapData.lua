--[[
    Xius Instances — MapData
    Indexes dungeon, floor, room, encounter, and route tables.
    Provides position conversion, route progress, and encounter tracking.
]]

local addonName, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local string_format = string.format
local string_char = string.char
local math_sqrt = math.sqrt
local math_abs = math.abs
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local math_cos = math.cos
local math_sin = math.sin
local math_atan2 = math.atan2 or function(y, x)
    return math.atan(y / x)
end
local table_insert = table.insert
local table_sort = table.sort
local pcall = pcall
local GetLocale = GetLocale
local GetTime = GetTime
local GetSubZoneText = GetSubZoneText
local GetMinimapZoneText = GetMinimapZoneText

local Fn = ns.Fn
local State = ns.State
local MD = {}
ns.MapData = MD
ns.Data.Map = MD
-- Public data aliases used by the window and other Xius modules.
ns.Data.Dungeons = ns.Dungeons
ns.Data.Floors = ns.Floors
ns.Data.Routes = ns.DefaultRoutes
ns.Data.Encounters = ns.Encounters

-- Continent / raid filter buckets for the toolbar Region dropdown.
MD.CATEGORIES = { "Eastern Kingdoms", "Kalimdor", "Raids" }
ns.Data.Categories = MD.CATEGORIES

local MAP_W = ns.MAP_W
local MAP_H = ns.MAP_H
local ASPECT = MAP_H / MAP_W
local MARGIN = 0.02
local NEAR = 0.04
local SWITCH_GAP = 0.05

ns.LOCALE_SUFFIXES = { "DE", "FR", "ES", "PT", "RU", "KO", "CN", "TW" }
local SUFFIX = ({
    deDE = "DE", frFR = "FR", esES = "ES", esMX = "ES", ptBR = "PT",
    ruRU = "RU", koKR = "KO", zhCN = "CN", zhTW = "TW",
})[GetLocale()]

function MD.LocText(entry, field)
    if not entry then
        return nil
    end
    if SUFFIX then
        local text = entry[field .. SUFFIX]
        if text and text ~= "" then
            return text
        end
    end
    return entry[field]
end

function MD.OnFloor(entry, floor)
    if not entry then
        return false
    end
    if entry.floor == floor then
        return true
    end
    if entry.alt then
        for _, other in ipairs(entry.alt) do
            if other == floor then
                return true
            end
        end
    end
    return false
end

-- Strict floor match for map pins (no alt bleed across layers).
function MD.StopOnFloor(stop, floor)
    return stop ~= nil and floor ~= nil and stop.floor == floor
end

-- 1-based index of a floor id within dungeon.floors (nil if unknown).
function MD.GetFloorIndex(key, floor)
    local dungeon = MD.GetDungeon(key)
    if not dungeon or not dungeon.floors or not floor then
        return nil
    end
    for i, f in ipairs(dungeon.floors) do
        if f == floor then
            return i
        end
    end
    return nil
end

-- Stop kinds that get a numbered pin (custom routes add "waypoint").
local NUMBERED_KIND = { boss = true, optional = true, rare = true, waypoint = true }

function MD.IsNumberedKind(kind)
    return NUMBERED_KIND[kind] == true
end

-- Global numbered-stop order (1..N) for a stop index in the active route.
function MD.GetStopOrder(key, stopIndex)
    local route = MD.GetActiveRoute(key)
    if not route or not route.stops or not stopIndex then
        return nil
    end
    local order = 0
    for i, stop in ipairs(route.stops) do
        if NUMBERED_KIND[stop.kind] then
            order = order + 1
            if i == stopIndex then
                return order
            end
        end
    end
    return nil
end

-- Ensure City of Dalaran lists Underbelly first (default map), Upper City second.
function MD.NormalizeDungeonFloorOrder(dungeon)
    if not dungeon or not dungeon.floors then
        return
    end
    -- City of Dalaran: Underbelly first (default map), Upper City second.
    if dungeon.key == "dalaran" then
        local underbelly, upper = 1029592, 1029591
        local hasUnder, hasUpper = false, false
        for _, f in ipairs(dungeon.floors) do
            if f == underbelly then
                hasUnder = true
            elseif f == upper then
                hasUpper = true
            end
        end
        if hasUnder and hasUpper then
            dungeon.floors = { underbelly, upper }
        end
        return
    end
    -- Lower Blackrock Spire: Hordemar City is the entrance / default starting floor.
    if dungeon.key == "lowerblackrock" then
        local order = { 252, 250, 251, 253, 254, 255 }
        local have = {}
        for _, f in ipairs(dungeon.floors) do
            have[f] = true
        end
        local out = {}
        for i = 1, #order do
            if have[order[i]] then
                out[#out + 1] = order[i]
            end
        end
        if #out == #order then
            dungeon.floors = out
        end
    end
end

function MD.FloorHasArt(floor)
    local info = floor and ns.Floors[floor]
    return info ~= nil and ((info.tiles ~= nil and #info.tiles == 12) or info.image ~= nil)
end

-- World-to-pixel affine (w2p): mapX = a*x + b*y + c, mapY = d*x + e*y + f
-- Derived from floor world rect / picture frame so UV = (mapX/MAP_W, mapY/MAP_H).
function MD.DeriveW2P(floor)
    local info = floor and ns.Floors[floor]
    if not info then
        return nil
    end
    local f = info.frame
    if f then
        return {
            MAP_W * f[1], MAP_W * f[2], MAP_W * f[3],
            MAP_H * f[4], MAP_H * f[5], MAP_H * f[6],
        }
    end
    local rect = info.world
    if not rect then
        return nil
    end
    local minX, minY, maxX, maxY = rect[1], rect[2], rect[3], rect[4]
    if maxY == minY or maxX == minX then
        return nil
    end
    local sx = MAP_W / (maxY - minY)
    local sy = MAP_H / (maxX - minX)
    -- World coordinates: x=north, y=west.
    return { 0, -sx, maxY * sx, -sy, 0, maxX * sy }
end

-- Compute calibrated yard dimensions (width along u, height along v) for a floor.
function MD.GetFloorYardDimensions(floor)
    local info = floor and ns.Floors[floor]
    if info and info.yardW and info.yardH then
        return info.yardW, info.yardH
    end
    local yardW, yardH
    if info and info.world then
        local r = info.world
        local dx = math_abs((r[3] or 0) - (r[1] or 0))
        local dy = math_abs((r[4] or 0) - (r[2] or 0))
        if dy > 1 and dx > 1 then
            yardW, yardH = dy, dx
        end
    end
    if (not yardW or not yardH) and info and info.frame then
        local f = info.frame
        local det = (f[1] or 0) * (f[5] or 0) - (f[2] or 0) * (f[4] or 0)
        if det and math_abs(det) > 1e-12 then
            local absDet = math_abs(det)
            yardW = math_sqrt((f[5] or 0) ^ 2 + (f[4] or 0) ^ 2) / absDet
            yardH = math_sqrt((f[2] or 0) ^ 2 + (f[1] or 0) ^ 2) / absDet
        end
    end
    if (not yardW or not yardH) and floor and floor < 1000000 and C_Map and C_Map.GetMapWorldSize then
        local ok, w, h = pcall(C_Map.GetMapWorldSize, floor)
        w, h = ok and Fn.SafeNum(w), ok and Fn.SafeNum(h)
        if w and h and w > 1 and h > 1 then
            yardW, yardH = w, h
        end
    end
    if info and yardW and yardH then
        info.yardW, info.yardH = yardW, yardH
    end
    return yardW, yardH
end

-- Cache / expose per-floor world bounds + yard dimensions + ordered floorInfo for multi-layer maps.
function MD.AttachDungeonBounds(dungeon)
    if not dungeon then
        return
    end
    MD.NormalizeDungeonFloorOrder(dungeon)
    dungeon.bounds = dungeon.bounds or {}
    dungeon.floorInfo = {}
    for i, floor in ipairs(dungeon.floors or {}) do
        local info = ns.Floors[floor]
        local yardW, yardH = MD.GetFloorYardDimensions(floor)
        local entry = {
            id = floor,
            index = i,
            name = info and MD.LocText(info, "name") or tostring(floor),
            texture = info and info.image and info.image.file or nil,
            tiles = info and info.tiles or nil,
            world = info and info.world or nil,
            frame = info and info.frame or nil,
            yardW = yardW,
            yardH = yardH,
            transitions = {},
        }
        if info then
            if info.image then
                MD.NormalizePictureCrop(info.image)
            end
            local w2p = MD.DeriveW2P(floor)
            dungeon.bounds[floor] = {
                world = info.world,
                frame = info.frame,
                w2p = w2p,
                image = info.image,
                yardW = yardW,
                yardH = yardH,
            }
            if w2p and not info.w2p then
                info.w2p = w2p
            end
            entry.bounds = dungeon.bounds[floor]
        end
        dungeon.floorInfo[i] = entry
    end
end

----------------------------------------------------------------------
-- Multi-floor transitions (route.links + path floor-change synthesis)
----------------------------------------------------------------------

local NEAR_LINK = 0.03

local function ExplicitNear(route, floor, x, y, to)
    for _, link in ipairs(route.links or {}) do
        if link.floor == floor and link.to == to
            and math_abs((link.x or 0) - x) <= NEAR_LINK
            and math_abs((link.y or 0) - y) <= NEAR_LINK then
            return link
        end
    end
end

-- Collect explicit route links and synthesize floor transitions where main path segments hop floors.
function MD.CollectLinks(route)
    if not route then
        return {}
    end
    local links, shown = {}, {}
    for _, link in ipairs(route.links or {}) do
        local copy = {}
        for k, v in pairs(link) do
            copy[k] = v
        end
        shown[link] = copy
        links[#links + 1] = copy
    end
    -- Custom routes carry their own explicit links; do not guess more from path hops.
    if route.noAutoLinks then
        return links
    end
    local previous
    for _, path in ipairs(route.paths or {}) do
        if path.kind == "main" and path.pts and #path.pts >= 4 then
            local continues = not previous or not path.t0 or not previous.t1 or path.t0 >= previous.t1 - 0.01
            if previous and previous.floor ~= path.floor and continues then
                local pts = previous.pts
                local x, y = pts[#pts - 1], pts[#pts]
                local own = ExplicitNear(route, previous.floor, x, y, path.floor)
                if own and shown[own] then
                    shown[own].forward = true
                else
                    links[#links + 1] = {
                        floor = previous.floor, x = x, y = y,
                        to = path.floor, forward = true,
                        label = "Enter next floor",
                    }
                end
                if not ExplicitNear(route, path.floor, path.pts[1], path.pts[2], previous.floor) then
                    links[#links + 1] = {
                        floor = path.floor, x = path.pts[1], y = path.pts[2],
                        to = previous.floor, forward = false,
                        label = "Return to previous floor",
                    }
                end
            end
            previous = path
        end
    end
    return links
end

function MD.GetTransitions(key, floor)
    local route = MD.GetActiveRoute(key)
    if not route or not floor then
        return {}
    end
    local out = {}
    for _, link in ipairs(MD.CollectLinks(route)) do
        if link.floor == floor and link.to then
            local dest = MD.GetFloorName(link.to) or "floor"
            local label = link.label
            -- Never keep 1–2 char markers (A/B/[]/v/^) — they paint tofu under transition diamonds.
            if not label or label == "" or label == "[]" or #label <= 2 then
                if link.forward == false then
                    label = "Return to " .. dest
                else
                    label = "Enter " .. dest
                end
            elseif label == "v" or label == "P" or (link.forward and #label <= 2) then
                label = "Enter " .. dest
            elseif label == "^" then
                label = "Return to " .. dest
            end
            out[#out + 1] = {
                floor = link.floor,
                x = link.x,
                y = link.y,
                to = link.to,
                label = label,
                forward = link.forward,
            }
        end
    end
    return out
end

function MD.GetTransitionToFloor(key, fromFloor, toFloor)
    if not key or not fromFloor or not toFloor or fromFloor == toFloor then
        return nil
    end
    local fromLinks = MD.GetTransitions(key, fromFloor)
    for _, link in ipairs(fromLinks) do
        if link.to == toFloor then
            return link
        end
    end
    -- One intermediate hop: return the first exit that can reach toFloor next.
    for _, link in ipairs(fromLinks) do
        for _, nextLink in ipairs(MD.GetTransitions(key, link.to)) do
            if nextLink.to == toFloor then
                return link
            end
        end
    end
    return fromLinks[1]
end

-- Fill dungeon.floorInfo[].transitions from the active route (call after routes exist).
function MD.SyncFloorTransitions(key)
    local dungeon = MD.GetDungeon(key)
    if not dungeon or not dungeon.floorInfo then
        return
    end
    for _, entry in ipairs(dungeon.floorInfo) do
        entry.transitions = MD.GetTransitions(key, entry.id)
        entry.name = MD.GetFloorName(entry.id) or entry.name
    end
end

----------------------------------------------------------------------
-- Per-dungeon floor session (selected floor + manual override)
----------------------------------------------------------------------

function MD.FloorSession()
    local session = State.floorSession
    if type(session) ~= "table" then
        session = {}
        State.floorSession = session
    end
    return session
end

-- True when the player locked a floor (dropdown / boss click) for this dungeon.
function MD.IsManualFloor(key)
    local session = State.floorSession
    return session and session.key == key and session.manualOverride and true or false
end

-- Lock selectedFloor for the rest of this dungeon visit.
function MD.MarkManualFloor(key, floor)
    if not key then
        return
    end
    local session = MD.FloorSession()
    session.key = key
    if floor then
        session.floor = floor
    end
    session.manualOverride = true
end

function MD.ClearFloorSession()
    local session = State.floorSession
    if session then
        session.key = nil
        session.floor = nil
        session.manualOverride = nil
    end
end

-- Bind session to a dungeon key; initialize floor only on first entry.
function MD.BindFloorSession(key, floor)
    local session = MD.FloorSession()
    if session.key ~= key then
        session.key = key
        session.floor = floor
        session.manualOverride = false
        return session
    end
    if floor and not session.floor then
        session.floor = floor
    end
    return session
end

-- Does this mapID belong to one of the dungeon's logical floors?
function MD.FloorFromMapID(key, mapID)
    if not key or type(mapID) ~= "number" then
        return nil
    end
    local dungeon = MD.GetDungeon(key)
    if not dungeon or not dungeon.floors then
        return nil
    end
    for _, floor in ipairs(dungeon.floors) do
        if floor == mapID then
            return floor
        end
    end
    return nil
end

----------------------------------------------------------------------
-- Tier 3: Subzone Room Fallback & Room Geometry Helpers
----------------------------------------------------------------------

-- Shared passage rooms that should not flip a confirmed wing mid-run (e.g. BRS entrance/bridge).
MD.PASSAGE_ROOMS = {
    [229] = { ["Blackrock Spire"] = true, ["Hordemar City"] = true },
}

function MD.RoomOnFloor(room, floor)
    if not room or not floor or type(room.boxes) ~= "table" then
        return false
    end
    for _, box in ipairs(room.boxes) do
        if box[1] == floor then
            return true
        end
    end
    return false
end

function MD.RoomMainFloor(room)
    if not room or type(room.boxes) ~= "table" then
        return nil
    end
    local area, best, bestArea = {}, nil, nil
    for _, box in ipairs(room.boxes) do
        local fl = box[1]
        if fl then
            area[fl] = (area[fl] or 0) + (box[4] or 0) * (box[5] or 0)
        end
    end
    for fl, a in pairs(area) do
        if not bestArea or a > bestArea or (a == bestArea and fl < best) then
            best, bestArea = fl, a
        end
    end
    return best
end

function MD.RoomCenter(room, floor)
    if not room or type(room.boxes) ~= "table" then
        return nil
    end
    floor = floor or MD.RoomMainFloor(room)
    local su, sv, sum = 0, 0, 0
    for _, box in ipairs(room.boxes) do
        if box[1] == floor then
            local a = (box[4] or 0) * (box[5] or 0)
            if a > 0 then
                su = su + (box[2] or 0) * a
                sv = sv + (box[3] or 0) * a
                sum = sum + a
            end
        end
    end
    if sum <= 0 then
        return nil
    end
    return su / sum, sv / sum, floor
end

function MD.PointInRoom(room, floor, u, v)
    if not (room and floor and u and v and type(room.boxes) == "table") then
        return false
    end
    for _, box in ipairs(room.boxes) do
        if box[1] == floor then
            local dx = (u - (box[2] or 0)) * MAP_W
            local dy = (v - (box[3] or 0)) * MAP_H
            local angle = box[6] or 0
            local c, s = math_cos(angle), math_sin(angle)
            local rx = dx * c + dy * s
            local ry = -dx * s + dy * c
            if math_abs(rx) <= (box[4] or 0) * 0.5 + 8 and math_abs(ry) <= (box[5] or 0) * 0.5 + 8 then
                return true
            end
        end
    end
    return false
end

function MD.FindRoomAt(key, floor, u, v)
    local rooms = key and ns.Rooms and ns.Rooms[key]
    if not rooms or not floor or not u or not v then
        return nil
    end
    for _, room in ipairs(rooms) do
        if MD.PointInRoom(room, floor, u, v) then
            return room
        end
    end
    return nil
end

function MD.FindRoomBySubZone(key, sub, mini)
    sub = Fn.Safe(sub or (GetSubZoneText and GetSubZoneText()))
    mini = Fn.Safe(mini or (GetMinimapZoneText and GetMinimapZoneText()))
    sub = type(sub) == "string" and sub or ""
    mini = type(mini) == "string" and mini or ""
    if sub == "" and mini == "" then
        return nil, nil
    end
    local normSub = MD.NormName and MD.NormName(sub) or sub:lower()
    local normMini = MD.NormName and MD.NormName(mini) or mini:lower()
    local rooms = key and ns.Rooms and ns.Rooms[key]
    if not rooms then
        return nil, nil
    end
    local partialMatch
    for _, room in ipairs(rooms) do
        local loc = MD.LocText(room, "name") or room.name
        local eng = room.name
        for _, cand in ipairs({ loc, eng }) do
            if type(cand) == "string" and cand ~= "" then
                if cand == sub or cand == mini then
                    return room, MD.RoomMainFloor(room)
                end
                local nc = MD.NormName and MD.NormName(cand) or cand:lower()
                if nc ~= "" then
                    if (normSub ~= "" and nc == normSub) or (normMini ~= "" and nc == normMini) then
                        return room, MD.RoomMainFloor(room)
                    end
                    if not partialMatch and ((normSub ~= "" and (normSub:find(nc, 1, true) or nc:find(normSub, 1, true)))
                        or (normMini ~= "" and (normMini:find(nc, 1, true) or nc:find(normMini, 1, true)))) then
                        partialMatch = room
                    end
                end
            end
        end
    end
    if partialMatch then
        return partialMatch, MD.RoomMainFloor(partialMatch)
    end
    return nil, nil
end

function MD.ConfirmWing(key)
    local ctx = State.context
    if ctx and ctx.inInstance and key then
        State.confirmedWing = { instanceID = ctx.instanceID, key = key }
    end
end

function MD.UpdateCurrentRoom(key, sub, mini)
    local ctx = State.context
    if not key or not (ctx and ctx.inInstance) then
        State.currentRoom = nil
        return nil
    end
    sub = Fn.Safe(sub or (GetSubZoneText and GetSubZoneText()))
    mini = Fn.Safe(mini or (GetMinimapZoneText and GetMinimapZoneText()))
    sub = type(sub) == "string" and sub or ""
    mini = type(mini) == "string" and mini or ""

    local room, roomFloor = MD.FindRoomBySubZone(key, sub, mini)
    local roomKey = key

    -- Check sibling wings of the same instance when current wing has no match.
    if not room and ctx.instanceID then
        local siblings = MD.GetDungeonsForInstance(ctx.instanceID)
        if #siblings > 1 then
            local confirmed = State.confirmedWing and State.confirmedWing.instanceID == ctx.instanceID and State.confirmedWing.key == key
            local passages = MD.PASSAGE_ROOMS[ctx.instanceID]
            local foundRoom, foundFloor, foundKey, hits = nil, nil, nil, 0
            for _, d in ipairs(siblings) do
                if d.key ~= key then
                    local r, fl = MD.FindRoomBySubZone(d.key, sub, mini)
                    if r and not (confirmed and passages and passages[r.name]) then
                        foundRoom, foundFloor, foundKey, hits = r, fl, d.key, hits + 1
                    end
                end
            end
            if hits == 1 then
                room, roomFloor, roomKey = foundRoom, foundFloor, foundKey
                ctx.key = foundKey
                ctx.category = MD.GetCategory(foundKey)
            end
        end
    end

    if room and ctx.instanceID then
        local passages = MD.PASSAGE_ROOMS[ctx.instanceID]
        if not (passages and passages[room.name]) then
            MD.ConfirmWing(roomKey)
        end
    end

    local prev = State.currentRoom
    local changed = (not prev) or (prev.key ~= roomKey) or (prev.room ~= room) or (prev.sub ~= sub)
    State.currentRoom = {
        key = roomKey,
        room = room,
        floor = roomFloor,
        sub = sub,
        mini = mini,
    }
    if roomFloor and not MD.IsManualFloor(roomKey) then
        local session = MD.FloorSession()
        if session.key == roomKey then
            session.floor = roomFloor
        end
        ctx.floor = roomFloor
    end
    if changed then
        Fn.Fire("ROOM", roomKey, room, roomFloor)
    end
    return room, roomFloor
end

function MD.GetCurrentRoom(key)
    local ctx = State.context
    if not (ctx and ctx.inInstance) then
        return nil, nil
    end
    key = key or ctx.key
    local cur = State.currentRoom
    if cur and cur.key == key then
        return cur.room, cur.floor, cur.sub, cur.mini
    end
    local room, fl = MD.UpdateCurrentRoom(key)
    cur = State.currentRoom
    return room, fl, cur and cur.sub, cur and cur.mini
end

-- Detect which floor the player is on (mapID / rooms / subzone first).
-- Prefer keeping `preferred` when C_Map returns nil/parent or coordinates are restricted.
function MD.DetectPlayerFloor(key, preferred)
    local dungeon = MD.GetDungeon(key)
    if not dungeon then
        return preferred
    end

    -- Exact uiMap match against our floor IDs.
    local mapID = Fn.BestMapForPlayer and Fn.BestMapForPlayer() or nil
    local fromMap = MD.FloorFromMapID(key, mapID)
    if fromMap then
        return fromMap
    end

    local sub = Fn.Safe(GetSubZoneText and GetSubZoneText())
    local mini = Fn.Safe(GetMinimapZoneText and GetMinimapZoneText())
    sub = type(sub) == "string" and sub or ""
    mini = type(mini) == "string" and mini or ""

    -- Room names are more specific than parent dungeon floor names.
    local room, roomFloor = MD.FindRoomBySubZone(key, sub, mini)
    if room and roomFloor then
        return roomFloor
    end

    -- Floor display names (e.g. "Depths of the Burrow" in Blackmaw Hold).
    if sub ~= "" or mini ~= "" then
        local bestFloor, bestLen
        for _, floor in ipairs(dungeon.floors) do
            local name = MD.GetFloorName(floor)
            if name and name ~= "" then
                local hit = (sub ~= "" and sub:find(name, 1, true)) or (mini ~= "" and mini:find(name, 1, true))
                if hit and (not bestLen or #name > bestLen) then
                    bestFloor, bestLen = floor, #name
                end
            end
        end
        if bestFloor then
            return bestFloor
        end
    end

    -- Parent / unmatched mapID or restricted coordinates: keep preferred.
    return preferred
end

function MD.NormalizeCategory(dungeon)
    if not dungeon then
        return "Eastern Kingdoms"
    end
    if dungeon.category == "Eastern Kingdoms" or dungeon.category == "Kalimdor" or dungeon.category == "Raids" then
        return dungeon.category
    end
    if dungeon.raid then
        dungeon.category = "Raids"
        return "Raids"
    end
    dungeon.category = dungeon.category or "Eastern Kingdoms"
    return dungeon.category
end

function MD.GetCategory(key)
    local dungeon = MD.GetDungeon(key)
    return MD.NormalizeCategory(dungeon)
end

function MD.ListCategories()
    return MD.CATEGORIES
end

function MD.GetSelectedCategory()
    local ctx = State.context
    if ctx and ctx.category then
        return ctx.category
    end
    if ctx and ctx.key then
        return MD.GetCategory(ctx.key)
    end
    return MD.CATEGORIES[1]
end

function MD.SetSelectedCategory(category)
    State.context = State.context or {}
    if category ~= "Eastern Kingdoms" and category ~= "Kalimdor" and category ~= "Raids" then
        category = MD.CATEGORIES[1]
    end
    State.context.category = category
    return category
end

function MD.BuildIndex()
    MD.byKey, MD.byFloor, MD.byInstance, MD.byMapID = {}, {}, {}, {}
    MD.encounterNames = {}
    MD.byCategory = {
        ["Eastern Kingdoms"] = {},
        ["Kalimdor"] = {},
        ["Raids"] = {},
    }
    ns.Data.Dungeons = ns.Dungeons
    ns.Data.Floors = ns.Floors
    ns.Data.Routes = ns.DefaultRoutes
    ns.Data.Encounters = ns.Encounters
    for _, dungeon in ipairs(ns.Dungeons or {}) do
        local cat = MD.NormalizeCategory(dungeon)
        MD.AttachDungeonBounds(dungeon)
        MD.byKey[dungeon.key] = dungeon
        local catList = MD.byCategory[cat]
        if catList then
            catList[#catList + 1] = dungeon
        end
        local list = MD.byInstance[dungeon.instanceID]
        if not list then
            list = {}
            MD.byInstance[dungeon.instanceID] = list
        end
        list[#list + 1] = dungeon
        -- Primary floor (floors[1]) always owns byFloor; secondary shared floors
        -- (e.g. Stratholme Live/Undead both list 317+318) keep the first owner.
        for i, floor in ipairs(dungeon.floors) do
            if i == 1 then
                MD.byFloor[floor] = dungeon
            elseif not MD.byFloor[floor] then
                MD.byFloor[floor] = dungeon
            end
            local mapBucket = MD.byMapID[floor]
            if not mapBucket then
                mapBucket = { primary = dungeon.key, keys = {} }
                MD.byMapID[floor] = mapBucket
            end
            mapBucket.keys[#mapBucket.keys + 1] = dungeon.key
        end
    end
    -- Build encounterID -> normalized name list from ns.Encounters for reliable Tier 1 matching.
    for _, encList in pairs(ns.Encounters or {}) do
        for _, enc in ipairs(encList) do
            if type(enc.ids) == "table" then
                local names = {}
                local function addN(s)
                    local n = s and MD.NormName and MD.NormName(s)
                    if n and n ~= "" then
                        names[#names + 1] = n
                    end
                end
                addN(enc.name)
                addN(MD.LocText(enc, "name"))
                for _, suffix in ipairs(ns.LOCALE_SUFFIXES) do
                    addN(enc["name" .. suffix])
                end
                for _, eid in ipairs(enc.ids) do
                    MD.encounterNames[eid] = names
                end
            end
        end
    end
    for _, cat in ipairs(MD.CATEGORIES) do
        table_sort(MD.byCategory[cat], function(a, b)
            local al = a.levels and a.levels[1] or 0
            local bl = b.levels and b.levels[1] or 0
            if al ~= bl then
                return al < bl
            end
            local an = MD.LocText(a, "name") or a.key
            local bn = MD.LocText(b, "name") or b.key
            return an < bn
        end)
    end
    MD.encounterToStop = {}
end

-- Prefer current instance; otherwise first dungeon with map art (Ragefire / Deadmines / …).
function MD.EnsureSelection()
    local ctx = MD.RefreshInstanceContext()
    if ctx and ctx.key and ctx.floor then
        ctx.category = MD.GetCategory(ctx.key)
        return ctx
    end
    ctx = State.context or {}
    State.context = ctx
    if ctx.key and MD.GetDungeon(ctx.key) then
        if not ctx.floor then
            local d = MD.GetDungeon(ctx.key)
            ctx.floor = d and d.floors[1]
        end
        ctx.category = MD.GetCategory(ctx.key)
        return ctx
    end
    local preferred = { "ragefire", "deadmines", "shadowfang", "wailingcaverns", "stockade" }
    for i = 1, #preferred do
        local d = MD.GetDungeon(preferred[i])
        if d and d.floors and d.floors[1] and MD.FloorHasArt(d.floors[1]) then
            ctx.key = d.key
            ctx.floor = d.floors[1]
            ctx.category = MD.GetCategory(d.key)
            return ctx
        end
    end
    local first = ns.Dungeons and ns.Dungeons[1]
    if first then
        ctx.key = first.key
        ctx.floor = first.floors[1]
        ctx.category = MD.GetCategory(first.key)
    end
    return ctx
end

function MD.GetDungeon(key)
    return key and MD.byKey and MD.byKey[key]
end

function MD.GetDungeonForFloor(floor)
    return floor and MD.byFloor and MD.byFloor[floor]
end

function MD.GetDungeonsForInstance(instanceID)
    return (MD.byInstance and MD.byInstance[instanceID]) or {}
end

----------------------------------------------------------------------
-- Native dungeon-map bridge
-- XiusMaps' own dungeon maps (Map/Dungeons.lua) know a dungeon by its Places.lua record
-- ({ instanceID, name, raid, minLevel, maxLevel }) and its floors by position in a picture list.
-- This engine knows a dungeon by key ("stratholme_live") and a floor by id (a uiMapID, or a
-- synthetic 1000000+ picture id). The helpers below translate in both directions.
----------------------------------------------------------------------

-- "Dire Maul - East", "Dire Maul: East" and "dire maul east" all become "diremauleast".
function MD.NormName(s)
    s = tostring(s or ""):lower()
    s = s:gsub("%b()", "")
    s = s:gsub("^the%s+", "")
    s = s:gsub("[^%w\128-\255]", "")
    return s
end
local NormName = MD.NormName

-- Wing / gate names the native tables use that differ from this engine's dungeon names.
local WING_ALIAS = {
    stratholmemaingate = "stratholme_live",
    stratholmelive = "stratholme_live",
    stratholmeservicegate = "stratholme_undead",
    stratholmeserviceentrance = "stratholme_undead",
    stratholmeundead = "stratholme_undead",
    lowerblackrockspire = "lowerblackrock",
    upperblackrockspire = "upperblackrock",
    blackrockspirelower = "lowerblackrock",
    blackrockspireupper = "upperblackrock",
}

-- A dungeon by its display name (any language), key, or a WING_ALIAS spelling.
function MD.FindDungeonByName(name)
    local n = NormName(name)
    if n == "" then
        return nil
    end
    local alias = WING_ALIAS[n]
    if alias and MD.GetDungeon(alias) then
        return MD.GetDungeon(alias)
    end
    MD.nameIndex = MD.nameIndex or {}
    local hit = MD.nameIndex[n]
    if hit ~= nil then
        return hit or nil
    end
    for _, dungeon in ipairs(ns.Dungeons or {}) do
        if NormName(dungeon.key) == n or NormName(dungeon.name) == n or NormName(MD.LocText(dungeon, "name")) == n then
            MD.nameIndex[n] = dungeon
            return dungeon
        end
    end
    MD.nameIndex[n] = false
    return nil
end

local function InCandidates(list, dungeon)
    if not list or #list == 0 then
        return true
    end
    for _, d in ipairs(list) do
        if d == dungeon then
            return true
        end
    end
    return false
end

-- The engine key for one native dungeon floor.
--   instanceID  the native record's instance id (0 / nil for a dungeon the tables have no id for)
--   instName    the native record's name ("Dire Maul - East")
--   wing        the native floor's wing ("Stratholme - Main Gate"), may be nil
--   floorName   the native floor's own name, may be nil
function MD.ResolveNativeKey(instanceID, instName, wing, floorName)
    local candidates = (instanceID and instanceID ~= 0) and MD.GetDungeonsForInstance(instanceID) or {}
    -- 1. the floor's wing, by alias or by name.
    if wing and wing ~= "" then
        local dungeon = MD.FindDungeonByName(wing)
        if dungeon and InCandidates(candidates, dungeon) then
            return dungeon.key
        end
    end
    -- 2. several dungeons share the instance: the one (and only one) that has a floor of that name
    --    (Scarlet Monastery's Graveyard / Library / Armory / Cathedral).
    if floorName and floorName ~= "" and #candidates > 1 then
        local want, hit, count = NormName(floorName), nil, 0
        for _, dungeon in ipairs(candidates) do
            for _, floor in ipairs(dungeon.floors or {}) do
                if NormName(MD.GetFloorName(floor)) == want then
                    hit, count = dungeon.key, count + 1
                    break
                end
            end
        end
        if count == 1 then
            return hit
        end
    end
    -- 3. the native record's own name ("Dire Maul - East", "Upper Blackrock Spire").
    if instName and instName ~= "" then
        local dungeon = MD.FindDungeonByName(instName)
        if dungeon and InCandidates(candidates, dungeon) then
            return dungeon.key
        end
    end
    -- 4. only one dungeon uses that instance.
    if #candidates == 1 then
        return candidates[1].key
    end
    -- 5. the dungeon whose name the native name starts with (no instance id).
    if #candidates == 0 and instName and instName ~= "" then
        local want = NormName(instName)
        for _, dungeon in ipairs(ns.Dungeons or {}) do
            local have = NormName(MD.LocText(dungeon, "name"))
            if have ~= "" and (want:find(have, 1, true) == 1 or have:find(want, 1, true) == 1) then
                return dungeon.key
            end
        end
    end
    return candidates[1] and candidates[1].key or nil
end

-- The engine floor id of a native floor record ({ tiles, name }) inside dungeon `key`: same map
-- tiles first (Blizzard's art), then the same floor name. nil when neither matches.
function MD.MatchNativeFloor(key, rec)
    local dungeon = MD.GetDungeon(key)
    if not (dungeon and dungeon.floors and rec) then
        return nil
    end
    local tile = rec.tiles and rec.tiles[1]
    if tile ~= nil then
        for _, id in ipairs(dungeon.floors) do
            local info = ns.Floors[id]
            if info and info.tiles and info.tiles[1] == tile then
                return id
            end
        end
    end
    local want = rec.name and NormName(rec.name) or ""
    if want ~= "" then
        for _, id in ipairs(dungeon.floors) do
            if NormName(MD.GetFloorName(id)) == want then
                return id
            end
        end
    end
    return nil
end

-- Keys and floor ids for every floor of a native dungeon's picture list.
-- Returns { keys = { [i] = key }, ids = { [i] = floorId }, primary = key }.
function MD.BuildNativeMap(inst, floors)
    local map = { keys = {}, ids = {}, primary = nil }
    if type(inst) ~= "table" or type(floors) ~= "table" then
        return map
    end
    map.primary = MD.ResolveNativeKey(inst[1], inst[2], nil, nil)
    local claimed = {}                       -- [key][floorId] = true
    for i, rec in ipairs(floors) do
        local key = MD.ResolveNativeKey(inst[1], inst[2], rec.wing, rec.name) or map.primary
        map.keys[i] = key
        if key and not rec.blank then
            local id = MD.MatchNativeFloor(key, rec)
            if id then
                map.ids[i] = id
                claimed[key] = claimed[key] or {}
                claimed[key][id] = true
            end
        end
    end
    -- Floors the art could not place by tiles or name: pair them with the dungeon's unclaimed floors
    -- in order (names missing on one side, picture dungeons, reordered lists).
    local byKey = {}
    for i, key in pairs(map.keys) do
        if key and not map.ids[i] then
            byKey[key] = byKey[key] or {}
            byKey[key][#byKey[key] + 1] = i
        end
    end
    for key, indices in pairs(byKey) do
        table_sort(indices)
        local dungeon = MD.GetDungeon(key)
        local free = {}
        for _, id in ipairs(dungeon and dungeon.floors or {}) do
            if not (claimed[key] and claimed[key][id]) then
                free[#free + 1] = id
            end
        end
        for n, i in ipairs(indices) do
            local id = free[n]
            if not id then
                break
            end
            map.ids[i] = id
            claimed[key] = claimed[key] or {}
            claimed[key][id] = true
        end
    end
    map.claimed = claimed
    return map
end

-- Index (1-based) of floor id `floorId` in a native map, preferring a floor of `key`.
function MD.NativeFloorIndex(map, key, floorId)
    if not (map and map.ids and floorId) then
        return nil
    end
    local loose
    for i, id in pairs(map.ids) do
        if id == floorId then
            if not key or map.keys[i] == key then
                return i
            end
            if not loose or i < loose then
                loose = i
            end
        end
    end
    return loose
end

-- uiMapID -> dungeon key (and the floor id, which is the uiMapID for Blizzard's floors).
-- `instanceID` narrows a shared floor to the dungeon being visited; the sub-zone breaks ties
-- between wings that share a floor (Stratholme).
function MD.KeyForMapID(mapID, instanceID)
    if type(mapID) ~= "number" then
        return nil
    end
    local found
    for _, dungeon in ipairs(ns.Dungeons or {}) do
        if (not instanceID or dungeon.instanceID == instanceID) then
            for _, floor in ipairs(dungeon.floors or {}) do
                if floor == mapID then
                    if found and found ~= dungeon.key then
                        local wing = instanceID and (MD.WingFromSubZone(instanceID) or MD.WingFromMap(instanceID))
                        if wing then
                            return wing, mapID
                        end
                        return found, mapID
                    end
                    found = dungeon.key
                end
            end
        end
    end
    if not found and instanceID then
        return MD.KeyForMapID(mapID, nil)
    end
    return found, found and mapID or nil
end

-- dungeon key + floor id -> uiMapID Blizzard's map would use (nil for synthetic picture floors).
function MD.GetFloorMapID(key, floor)
    local dungeon = MD.GetDungeon(key)
    if not (dungeon and floor) or floor >= 1000000 then
        return nil
    end
    return MD.GetFloorIndex(key, floor) and floor or nil
end

-- Unified registry helpers: instanceKey <-> mapID / floorID / instanceID / floor descriptor.
function MD.MapIDForKey(key, floorArg)
    local dungeon = MD.GetDungeon(key)
    if not (dungeon and dungeon.floors and #dungeon.floors > 0) then
        return nil
    end
    if type(floorArg) == "number" then
        if MD.GetFloorIndex(key, floorArg) then
            return floorArg
        end
        if floorArg >= 1 and floorArg <= #dungeon.floors then
            return dungeon.floors[floorArg]
        end
    end
    return dungeon.floors[1]
end

function MD.InstanceIDForKey(key)
    local dungeon = MD.GetDungeon(key)
    return dungeon and dungeon.instanceID or nil
end

function MD.FloorInfo(floor)
    local info = floor and ns.Floors[floor]
    if not info then
        return nil
    end
    local yardW, yardH = MD.GetFloorYardDimensions(floor)
    return {
        id = floor,
        name = MD.LocText(info, "name") or tostring(floor),
        tiles = info.tiles,
        image = info.image,
        world = info.world,
        frame = info.frame,
        yardW = yardW,
        yardH = yardH,
    }
end

function MD.GetFloorName(floor)
    local info = ns.Floors[floor]
    if info then
        return MD.LocText(info, "name") or tostring(floor)
    end
    return tostring(floor)
end

function MD.GetDungeonName(key)
    local dungeon = MD.GetDungeon(key)
    return dungeon and MD.LocText(dungeon, "name") or key or ""
end

function MD.GetLevelRange(key)
    local dungeon = MD.GetDungeon(key)
    if not dungeon or not dungeon.levels then
        return nil
    end
    local lo, hi = dungeon.levels[1], dungeon.levels[2]
    return lo == hi and tostring(lo) or (lo .. "-" .. hi)
end

----------------------------------------------------------------------
-- World <-> map conversion
-- Per-floor world rect / frame / w2p affine maps world (north, west) to 0..1 UV.
-- C_Map.GetWorldPosFromMapPos is used when a real uiMapID supports it.
----------------------------------------------------------------------

local function VectorXY(vec)
    if type(vec) ~= "table" then
        return nil
    end
    if vec.GetXY then
        local ok, gx, gy = pcall(vec.GetXY, vec)
        if ok then
            gx, gy = Fn.Safe(gx), Fn.Safe(gy)
            if type(gx) == "number" and type(gy) == "number" then
                return gx, gy
            end
        end
    end
    local x, y = Fn.Safe(vec.x), Fn.Safe(vec.y)
    if type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil
end

-- Calibrate missing world rect from C_Map corner samples (Retail / Forever).
function MD.EnsureWorldBounds(floor)
    local info = floor and ns.Floors[floor]
    if not info then
        return nil
    end
    if info.world or info.frame then
        return info.world
    end
    if floor >= 1000000 then
        return nil
    end
    if not C_Map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then
        return nil
    end
    local ok0, _, p0 = pcall(C_Map.GetWorldPosFromMapPos, floor, CreateVector2D(0, 0))
    local ok1, _, p1 = pcall(C_Map.GetWorldPosFromMapPos, floor, CreateVector2D(1, 1))
    if not (ok0 and ok1) then
        return nil
    end
    local x0, y0 = VectorXY(p0)
    local x1, y1 = VectorXY(p1)
    if not (x0 and x1) then
        return nil
    end
    -- Store as { minNorth, minWest, maxNorth, maxWest } matching FDR world tables.
    local minX, maxX = math_min(x0, x1), math_max(x0, x1)
    local minY, maxY = math_min(y0, y1), math_max(y0, y1)
    if maxX == minX or maxY == minY then
        return nil
    end
    info.world = { minX, minY, maxX, maxY }
    info.w2p = MD.DeriveW2P(floor)
    return info.world
end

function MD.WorldToFloor(floor, x, y)
    local info = ns.Floors[floor]
    if not info then
        return nil
    end
    MD.EnsureWorldBounds(floor)
    -- Picture affine (Ruins of Lordaeron and other Forever custom maps).
    local f = info.frame
    if f then
        return f[1] * x + f[2] * y + f[3], f[4] * x + f[5] * y + f[6]
    end
    -- World-to-pixel affine -> normalized UV.
    local t = info.w2p
    if t then
        return (t[1] * x + t[2] * y + t[3]) / MAP_W, (t[4] * x + t[5] * y + t[6]) / MAP_H
    end
    local rect = info.world
    if not rect then
        return nil
    end
    local minX, minY, maxX, maxY = rect[1], rect[2], rect[3], rect[4]
    if maxY == minY or maxX == minX then
        return nil
    end
    -- Map UV from world coords: u from west (y), v from north (x).
    return (maxY - y) / (maxY - minY), (maxX - x) / (maxX - minX)
end

function MD.FloorToWorld(floor, u, v)
    local info = ns.Floors[floor]
    if not info then
        return nil
    end
    MD.EnsureWorldBounds(floor)
    local f = info.frame
    if f then
        -- Invert 2x2 affine: [u;v] = M*[x;y] + b
        local a, b, c, d, e, g = f[1], f[2], f[3], f[4], f[5], f[6]
        local det = a * e - b * d
        if not det or math_abs(det) < 1e-12 then
            return nil
        end
        local ur, vr = u - c, v - g
        local x = (e * ur - b * vr) / det
        local y = (-d * ur + a * vr) / det
        return x, y
    end
    local rect = info.world
    if rect then
        local minX, minY, maxX, maxY = rect[1], rect[2], rect[3], rect[4]
        local x = maxX - v * (maxX - minX)
        local y = maxY - u * (maxY - minY)
        return x, y
    end
    -- Retail: sample world yards from the uiMap when calibrated data is missing.
    if floor < 1000000 and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, _, pos = pcall(C_Map.GetWorldPosFromMapPos, floor, CreateVector2D(u, v))
        if ok then
            return VectorXY(pos)
        end
    end
    return nil
end

-- Exact yard distance in world space (north, west).
function MD.WorldDistanceYards(x1, y1, x2, y2)
    if not (x1 and y1 and x2 and y2) then
        return nil
    end
    local dx, dy = x2 - x1, y2 - y1
    return math_sqrt(dx * dx + dy * dy)
end

-- Absolute heading toward (x2,y2) from (x1,y1), matching GetPlayerFacing (0=north, CCW).
function MD.WorldBearing(x1, y1, x2, y2)
    if not (x1 and y1 and x2 and y2) then
        return nil
    end
    return math_atan2(y2 - y1, x2 - x1)
end

local function Inside(u, v)
    return u >= -MARGIN and u <= 1 + MARGIN and v >= -MARGIN and v <= 1 + MARGIN
end

local function RouteDistance(key, floor, u, v)
    -- Floor detection always follows the built-in route (it has real walking paths).
    local route = MD.GetDefaultRoute(key)
    if not route then
        return 1e9
    end
    local best = 1e9
    local py = v * ASPECT
    if route.paths then
        for _, path in ipairs(route.paths) do
            if path.floor == floor then
                local pts = path.pts
                for j = 1, #pts - 3, 2 do
                    local ax, ay = pts[j], pts[j + 1] * ASPECT
                    local dx, dy = pts[j + 2] - ax, pts[j + 3] * ASPECT - ay
                    local len2 = dx * dx + dy * dy
                    local t = 0
                    if len2 > 0 then
                        t = ((u - ax) * dx + (py - ay) * dy) / len2
                        if t < 0 then t = 0 elseif t > 1 then t = 1 end
                    end
                    local qx, qy = ax + dx * t - u, ay + dy * t - py
                    local d = qx * qx + qy * qy
                    if d < best then
                        best = d
                    end
                end
            end
        end
    end
    if route.stops then
        for _, stop in ipairs(route.stops) do
            if MD.OnFloor(stop, floor) then
                local qx, qy = stop.x - u, stop.y * ASPECT - py
                local d = qx * qx + qy * qy
                if d < best then
                    best = d
                end
            end
        end
    end
    return math_sqrt(best)
end

function MD.ChooseFloor(key, x, y, preferred)
    local dungeon = MD.GetDungeon(key)
    if not dungeon then
        return nil
    end
    local candidates = {}
    for _, floor in ipairs(dungeon.floors) do
        local u, v = MD.WorldToFloor(floor, x, y)
        if u and Inside(u, v) then
            candidates[#candidates + 1] = { floor = floor, u = u, v = v }
        end
    end
    if #candidates == 0 then
        return nil
    end
    if #candidates == 1 then
        local only = candidates[1]
        return only.floor, only.u, only.v
    end
    local best, keep
    for _, c in ipairs(candidates) do
        c.dist = RouteDistance(key, c.floor, c.u, c.v)
        if not best or c.dist < best.dist then
            best = c
        end
        if c.floor == preferred then
            keep = c
        end
    end
    if keep and (keep.dist <= NEAR or keep.dist <= best.dist + SWITCH_GAP) then
        return keep.floor, keep.u, keep.v
    end
    return best.floor, best.u, best.v
end

-- Yards between two normalized map points on the same floor using calibrated floor yard dimensions.
function MD.MapDistanceYards(floor, u1, v1, u2, v2)
    if not (u1 and v1 and u2 and v2) then
        return nil
    end
    local yardW, yardH = MD.GetFloorYardDimensions(floor)
    if yardW and yardH then
        local dx = (u1 - u2) * yardW
        local dy = (v1 - v2) * yardH
        return math_sqrt(dx * dx + dy * dy)
    end
    local du = (u1 - u2) * MAP_W
    local dv = (v1 - v2) * MAP_H
    return math_sqrt(du * du + dv * dv) * 0.5
end

----------------------------------------------------------------------
-- Routes
----------------------------------------------------------------------

-- Fields a route preset may leave out; it then shares the instance's own value.
local PRESET_INHERIT = { "source", "events", "notes", "links" }

-- Built-in routes of an instance, in dropdown order. An instance entry in ns.DefaultRoutes can be:
--   * one route table                          { id, paths, stops, ... }
--   * a plain list of route tables             { {id, paths, stops}, {id, paths, stops} }
--   * a route table with a presets list        { id, paths, stops, routes = { {id, name, paths, stops}, ... } }
-- Presets inherit source / events / notes / links from the entry when they do not define their own.
function MD.GetBuiltInRoutes(key)
    local builtIn = key and ns.DefaultRoutes[key]
    if not builtIn then
        return {}
    end
    if type(builtIn.routes) == "table" and #builtIn.routes > 0 then
        if not builtIn.presetsReady then
            builtIn.presetsReady = true
            for index, preset in ipairs(builtIn.routes) do
                if preset ~= builtIn then
                    for _, field in ipairs(PRESET_INHERIT) do
                        if preset[field] == nil then
                            preset[field] = builtIn[field]
                        end
                    end
                end
                preset.id = preset.id or ("preset" .. index)
                preset.builtin = true
            end
        end
        return builtIn.routes
    end
    if builtIn.paths then
        return { builtIn }
    end
    return builtIn
end

-- Which built-in route is the starting one when the player has not picked a preset.
function MD.GetFallbackRoute(key)
    local routes = MD.GetBuiltInRoutes(key)
    if #routes == 0 then
        return nil
    end
    -- Prefer full "both sides" routes (e.g. Maraudon orange+purple) over single-wing defaults.
    for _, route in ipairs(routes) do
        if route.id and type(route.id) == "string" and route.id:find(":both", 1, true) then
            return route
        end
    end
    return routes[1]
end

-- The built-in route (honours the saved Route Preset choice for multi-route instances).
function MD.GetDefaultRoute(key)
    if not key then
        return nil
    end
    local routes = MD.GetBuiltInRoutes(key)
    if #routes == 0 then
        return nil
    end
    local db = Fn.DB()
    local want = db and type(db.active) == "table" and db.active[key]
    if want then
        for _, route in ipairs(routes) do
            if route.id == want then
                return route
            end
        end
    end
    return MD.GetFallbackRoute(key)
end

----------------------------------------------------------------------
-- Route presets (several built-in run styles per instance)
----------------------------------------------------------------------

-- Display name of a built-in route (falls back to a tidied id).
function MD.GetPresetName(route, index)
    if type(route) ~= "table" then
        return "Route"
    end
    if type(route.name) == "string" and route.name ~= "" then
        return route.name
    end
    local id = tostring(route.id or "")
    id = id:gsub("^default:?", "")
    if id == "" then
        return index and ("Route " .. index) or "Default"
    end
    return (id:gsub("^%l", string.upper))
end

-- List of { id, name, route, index } when the instance has more than one preset (else empty).
function MD.GetRoutePresets(key)
    local routes = MD.GetBuiltInRoutes(key)
    local list = {}
    if #routes < 2 then
        return list
    end
    for index, route in ipairs(routes) do
        list[#list + 1] = { id = route.id, name = MD.GetPresetName(route, index), route = route, index = index }
    end
    return list
end

function MD.HasRoutePresets(key)
    return key ~= nil and #MD.GetBuiltInRoutes(key) > 1
end

function MD.GetActivePresetId(key)
    local route = MD.GetDefaultRoute(key)
    return route and route.id or nil
end

-- Pick a preset. Pins, step numbers, polylines and progress all follow the new route.
function MD.SetActivePreset(key, presetId)
    local db = Fn.DB()
    if not db or not key or not presetId then
        return false
    end
    local found
    for _, route in ipairs(MD.GetBuiltInRoutes(key)) do
        if route.id == presetId then
            found = route
            break
        end
    end
    if not found then
        return false
    end
    if type(db.active) ~= "table" then
        db.active = {}
    end
    db.active[key] = presetId
    State.navCache = nil
    if State.customCache then
        State.customCache[key] = nil
    end
    Fn.Fire("ROUTE", key)
    return true
end

----------------------------------------------------------------------
-- Custom routes (player-made)
--   XiusInstancesDB.customRoutes[instanceKey][floor] = { entry, ... }
--   XiusInstancesDB.routeSource[instanceKey] = "custom"   (absent = default)
-- entry = { kind = "boss"|"optional"|"rare"|"waypoint", x, y (0..1 on that
--           floor), name, note, ref (built-in stop name), seq (step order) }
-- "seq" keeps one global step order even when the route hops between floors.
----------------------------------------------------------------------

local KIND_CODE = { boss = "b", optional = "o", rare = "r", waypoint = "w" }
local CODE_KIND = { b = "boss", o = "optional", r = "rare", w = "waypoint" }
local EXPORT_TAG = "XIR1"
MD.MAX_CUSTOM_STOPS = 60
MD.MAX_LABEL = 40
MD.MAX_NOTE = 120

local function Clamp01(n)
    n = tonumber(n) or 0
    if n < 0 then
        return 0
    elseif n > 1 then
        return 1
    end
    return n
end

local function CleanText(s, maxLen)
    s = tostring(s or "")
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    s = s:gsub("[%c|]", "")
    if maxLen and #s > maxLen then
        s = s:sub(1, maxLen)
    end
    if s == "" then
        return nil
    end
    return s
end

local function CustomCache(key)
    State.customCache = State.customCache or {}
    local cache = State.customCache[key]
    if not cache then
        cache = {}
        State.customCache[key] = cache
    end
    return cache
end

local function CustomRoot()
    local db = Fn.DB()
    if not db then
        return nil
    end
    if type(db.customRoutes) ~= "table" then
        db.customRoutes = {}
    end
    return db.customRoutes
end

-- keepProgress = true for pure text edits (label / note).
local function CustomChanged(key, keepProgress)
    if State.customCache then
        State.customCache[key] = nil
    end
    State.navCache = nil
    local db = Fn.DB()
    if db and not keepProgress then
        db.progress = db.progress or {}
        db.progress[key .. "#custom"] = nil
    end
    Fn.Fire("ROUTE", key)
end

function MD.GetRouteSource(key)
    local db = Fn.DB()
    local map = db and db.routeSource
    if key and type(map) == "table" and map[key] == "custom" then
        return "custom"
    end
    return "default"
end

function MD.IsCustomActive(key)
    return key ~= nil and MD.GetRouteSource(key) == "custom"
end

function MD.SetRouteSource(key, source)
    local db = Fn.DB()
    if not db or not key then
        return
    end
    if type(db.routeSource) ~= "table" then
        db.routeSource = {}
    end
    db.routeSource[key] = (source == "custom") and "custom" or nil
    if State.customCache then
        State.customCache[key] = nil
    end
    State.navCache = nil
    Fn.Fire("ROUTE", key)
end

-- Custom steps in walking order: { { floor, entry, list, floorIndex, listIndex, order }, ... }
function MD.GetCustomOrdered(key)
    local cache = CustomCache(key)
    if cache.ordered then
        return cache.ordered
    end
    local ordered = {}
    local root = CustomRoot()
    local perKey = root and root[key]
    local dungeon = MD.GetDungeon(key)
    if type(perKey) == "table" and dungeon and dungeon.floors then
        for floorIndex, floor in ipairs(dungeon.floors) do
            local list = perKey[floor]
            if type(list) == "table" then
                for listIndex, entry in ipairs(list) do
                    if type(entry) == "table" and entry.x and entry.y then
                        ordered[#ordered + 1] = {
                            floor = floor, entry = entry, list = list,
                            floorIndex = floorIndex, listIndex = listIndex,
                        }
                    end
                end
            end
        end
    end
    table_sort(ordered, function(a, b)
        local sa, sb = a.entry.seq or 0, b.entry.seq or 0
        if sa ~= sb then
            return sa < sb
        end
        if a.floorIndex ~= b.floorIndex then
            return a.floorIndex < b.floorIndex
        end
        return a.listIndex < b.listIndex
    end)
    for i, ref in ipairs(ordered) do
        ref.order = i
    end
    cache.ordered = ordered
    return ordered
end

function MD.GetCustomCount(key)
    if not key then
        return 0
    end
    return #MD.GetCustomOrdered(key)
end

local function FindBuiltInStop(key, name, floor)
    if not name then
        return nil
    end
    for _, route in ipairs(MD.GetBuiltInRoutes(key)) do
        for _, stop in ipairs(route.stops or {}) do
            if stop.name == name and stop.floor == floor then
                return stop
            end
        end
    end
    return nil
end

-- The route table the map and list actually use for a custom route.
function MD.GetCustomRoute(key)
    local cache = CustomCache(key)
    if cache.route then
        return cache.route
    end
    local def = MD.GetDefaultRoute(key)
    local ordered = MD.GetCustomOrdered(key)
    local stops, paths = {}, {}
    local count = #ordered
    for i = 1, count do
        local ref = ordered[i]
        local entry = ref.entry
        local builtIn = entry.ref and FindBuiltInStop(key, entry.ref, ref.floor)
        local stop = {}
        if builtIn then
            for k, v in pairs(builtIn) do
                stop[k] = v
            end
        else
            stop.x, stop.y = entry.x, entry.y
            stop.name = entry.name or (entry.kind == "waypoint" and "Waypoint" or "Stop")
        end
        if entry.room and entry.room ~= "" then
            stop.room = entry.room
        end
        stop.kind = entry.kind or "waypoint"
        stop.floor = ref.floor
        if entry.note and entry.note ~= "" then
            stop.note = entry.note
            for _, suffix in ipairs(ns.LOCALE_SUFFIXES) do
                stop["note" .. suffix] = nil
            end
        end
        stop.custom = true
        stop.customRef = ref
        stops[i] = stop
    end
    local denom = math_max(1, count - 1)
    for i = 1, count - 1 do
        local a, b = stops[i], stops[i + 1]
        if a.floor == b.floor and a.x and a.y and b.x and b.y then
            paths[#paths + 1] = {
                kind = "main",
                floor = a.floor,
                pts = { a.x, a.y, b.x, b.y },
                t0 = (i - 1) / denom,
                t1 = i / denom,
            }
        end
    end
    local route = {
        id = "custom",
        custom = true,
        stops = stops,
        paths = paths,
        events = def and def.events or nil,
        links = def and MD.CollectLinks(def) or {},
        noAutoLinks = true,
    }
    cache.route = route
    return route
end

function MD.GetActiveRoute(key)
    if not key then
        return nil
    end
    if MD.IsCustomActive(key) then
        return MD.GetCustomRoute(key)
    end
    return MD.GetDefaultRoute(key)
end

-- The custom entry (if any) that came from this built-in stop.
function MD.FindCustomRef(key, builtInStop)
    if not builtInStop then
        return nil
    end
    for _, ref in ipairs(MD.GetCustomOrdered(key)) do
        if ref.entry.ref and ref.entry.ref == builtInStop.name and ref.floor == builtInStop.floor then
            return ref.entry
        end
    end
    return nil
end

local function FloorBelongs(key, floor)
    return floor ~= nil and MD.GetFloorIndex(key, floor) ~= nil
end

-- spec = { kind, x, y, name, note, ref }. Returns entry, or nil + reason.
function MD.AddCustomStop(key, floor, spec)
    if not key or type(spec) ~= "table" or not FloorBelongs(key, floor) then
        return nil, "invalid"
    end
    local root = CustomRoot()
    if not root then
        return nil, "invalid"
    end
    local ordered = MD.GetCustomOrdered(key)
    if #ordered >= MD.MAX_CUSTOM_STOPS then
        return nil, "full"
    end
    local maxSeq = 0
    for i = 1, #ordered do
        local seq = ordered[i].entry.seq or 0
        if seq > maxSeq then
            maxSeq = seq
        end
    end
    if type(root[key]) ~= "table" then
        root[key] = {}
    end
    local list = root[key][floor]
    if type(list) ~= "table" then
        list = {}
        root[key][floor] = list
    end
    local kind = KIND_CODE[spec.kind] and spec.kind or "waypoint"
    local cx, cy = Clamp01(spec.x), Clamp01(spec.y)
    local roomName = CleanText(spec.room or spec.subzone, MD.MAX_LABEL)
    if not roomName then
        local atRoom = MD.FindRoomAt(key, floor, cx, cy)
        if atRoom then
            roomName = CleanText(MD.LocText(atRoom, "name") or atRoom.name, MD.MAX_LABEL)
        end
    end
    local entry = {
        kind = kind,
        x = cx,
        y = cy,
        name = CleanText(spec.name, MD.MAX_LABEL),
        note = CleanText(spec.note, MD.MAX_NOTE),
        room = roomName,
        ref = spec.ref,
        seq = maxSeq + 1,
    }
    list[#list + 1] = entry
    CustomChanged(key)
    return entry
end

function MD.RemoveCustomStop(key, entry)
    for _, ref in ipairs(MD.GetCustomOrdered(key)) do
        if ref.entry == entry then
            table.remove(ref.list, ref.listIndex)
            local root = CustomRoot()
            local perKey = root and root[key]
            if type(perKey) == "table" then
                if #ref.list == 0 then
                    perKey[ref.floor] = nil
                end
                if next(perKey) == nil then
                    root[key] = nil
                end
            end
            CustomChanged(key)
            return true
        end
    end
    return false
end

-- delta = -1 (earlier) or +1 (later).
function MD.MoveCustomStop(key, entry, delta)
    local ordered = MD.GetCustomOrdered(key)
    local index
    for i, ref in ipairs(ordered) do
        ref.entry.seq = i -- make step numbers unique before swapping
        if ref.entry == entry then
            index = i
        end
    end
    local other = index and ordered[index + delta]
    if not other then
        return false
    end
    ordered[index].entry.seq, other.entry.seq = other.entry.seq, ordered[index].entry.seq
    CustomChanged(key)
    return true
end

-- label only applies to waypoints; pass nil to leave a field untouched.
function MD.SetCustomText(key, entry, label, note)
    if type(entry) ~= "table" then
        return false
    end
    if label ~= nil and entry.kind == "waypoint" then
        entry.name = CleanText(label, MD.MAX_LABEL) or "Waypoint"
    end
    if note ~= nil then
        entry.note = CleanText(note, MD.MAX_NOTE)
    end
    CustomChanged(key, true)
    return true
end

-- Click on a built-in pin while editing: adds it, or removes it if already used.
function MD.ToggleCustomBoss(key, builtInStop)
    local existing = MD.FindCustomRef(key, builtInStop)
    if existing then
        MD.RemoveCustomStop(key, existing)
        return "removed"
    end
    local entry, reason = MD.AddCustomStop(key, builtInStop.floor, {
        kind = builtInStop.kind,
        x = builtInStop.x,
        y = builtInStop.y,
        name = builtInStop.name,
        ref = builtInStop.name,
    })
    if entry then
        return "added"
    end
    return nil, reason
end

function MD.CopyDefaultToCustom(key)
    local def = MD.GetDefaultRoute(key)
    local root = CustomRoot()
    if not def or not def.stops or not root then
        return false, 0
    end
    local perKey, seq = {}, 0
    for _, stop in ipairs(def.stops) do
        local kind = stop.kind
        if (kind == "boss" or kind == "optional" or kind == "rare" or kind == "waypoint")
            and stop.x and stop.y and FloorBelongs(key, stop.floor)
            and seq < MD.MAX_CUSTOM_STOPS then
            seq = seq + 1
            local list = perKey[stop.floor]
            if not list then
                list = {}
                perKey[stop.floor] = list
            end
            list[#list + 1] = {
                kind = kind, x = stop.x, y = stop.y,
                name = stop.name, ref = stop.name, seq = seq,
            }
        end
    end
    if seq == 0 then
        return false, 0
    end
    root[key] = perKey
    CustomChanged(key)
    return true, seq
end

function MD.ClearCustom(key)
    local root = CustomRoot()
    if root then
        root[key] = nil
    end
    local db = Fn.DB()
    if db and type(db.routeSource) == "table" then
        db.routeSource[key] = nil
    end
    CustomChanged(key)
end

----------------------------------------------------------------------
-- Export / import (lightweight text string, safe to paste into chat or mail)
--   XIR1:<instanceKey>:floor,k,x,y,label,note,ref;floor,k,x,y,...
--   k = b/o/r/w, x/y = 0..10000, text fields percent-encoded.
----------------------------------------------------------------------

local function Enc(s)
    s = tostring(s or "")
    return (s:gsub("[^%w_%-%.]", function(c)
        return string_format("%%%02X", c:byte())
    end))
end

local function Dec(s)
    return (tostring(s or ""):gsub("%%(%x%x)", function(h)
        return string_char(tonumber(h, 16))
    end))
end

local function SplitCommas(rec)
    local out, pos = {}, 1
    while true do
        local at = rec:find(",", pos, true)
        if not at then
            out[#out + 1] = rec:sub(pos)
            break
        end
        out[#out + 1] = rec:sub(pos, at - 1)
        pos = at + 1
    end
    return out
end

function MD.ExportCustom(key)
    local ordered = MD.GetCustomOrdered(key)
    if #ordered == 0 then
        return nil
    end
    local parts = {}
    for i, ref in ipairs(ordered) do
        local e = ref.entry
        parts[i] = table.concat({
            tostring(ref.floor),
            KIND_CODE[e.kind] or "w",
            tostring(math_floor(Clamp01(e.x) * 10000 + 0.5)),
            tostring(math_floor(Clamp01(e.y) * 10000 + 0.5)),
            Enc(e.name),
            Enc(e.note),
            Enc(e.ref),
        }, ",")
    end
    return EXPORT_TAG .. ":" .. key .. ":" .. table.concat(parts, ";")
end

-- Returns true, instanceKey, stopCount  or  false, errorMessage.
function MD.ImportCustom(text)
    if type(text) ~= "string" then
        return false, "Paste a route string first."
    end
    text = text:gsub("%s+", "")
    if text == "" then
        return false, "Paste a route string first."
    end
    local key, body = text:match("^" .. EXPORT_TAG .. ":([%w_]+):(.*)$")
    if not key then
        return false, "That is not a Xius route string."
    end
    local dungeon = MD.GetDungeon(key)
    if not dungeon or not dungeon.floors then
        return false, "That route is for an instance this version does not include."
    end
    local valid = {}
    for _, floor in ipairs(dungeon.floors) do
        valid[floor] = true
    end
    local perKey, seq = {}, 0
    for rec in body:gmatch("[^;]+") do
        local f = SplitCommas(rec)
        local floor = tonumber(f[1])
        local kind = CODE_KIND[f[2] or ""]
        local x, y = tonumber(f[3]), tonumber(f[4])
        if not (floor and valid[floor] and kind and x and y) then
            return false, "The route string is damaged or from a different version."
        end
        seq = seq + 1
        if seq > MD.MAX_CUSTOM_STOPS then
            return false, "That route has too many stops."
        end
        local list = perKey[floor]
        if not list then
            list = {}
            perKey[floor] = list
        end
        list[#list + 1] = {
            kind = kind,
            x = Clamp01(x / 10000),
            y = Clamp01(y / 10000),
            name = CleanText(Dec(f[5]), MD.MAX_LABEL),
            note = CleanText(Dec(f[6]), MD.MAX_NOTE),
            ref = CleanText(Dec(f[7]), 80),
            seq = seq,
        }
    end
    if seq == 0 then
        return false, "That route string has no stops."
    end
    local root = CustomRoot()
    if not root then
        return false, "Settings are not ready yet."
    end
    root[key] = perKey
    local db = Fn.DB()
    if type(db.routeSource) ~= "table" then
        db.routeSource = {}
    end
    db.routeSource[key] = "custom"
    CustomChanged(key)
    return true, key, seq
end

-- Auto-advance custom waypoints on named room/subzone entry (16001 compliant: inside dungeons/raids
-- GetPlayerMapPosition and GetDistance are blocked, so progression uses GetSubZoneText / GetMinimapZoneText).
function MD.CheckWaypointProximity(key)
    if not key then
        return false
    end
    local db = Fn.DB()
    if not db or not Fn.On(db, "autoAdvance") then
        return false
    end
    local ctx = State.context
    if not (ctx and ctx.inInstance and ctx.key == key) then
        return false
    end
    local step, total, wp = MD.GetRouteStep(key)
    if not wp or wp.kind ~= "waypoint" or MD.IsStopDone(key, wp.index) then
        return false
    end

    -- Named room / subzone matching via GetSubZoneText() / GetMinimapZoneText()
    local room, _, sub, mini = MD.GetCurrentRoom(key)
    local normSub = NormName(sub)
    local normMini = NormName(mini)

    -- 1. Match current named room bounding box against waypoint (u, v) on wp.floor.
    if room and wp.floor and wp.x and wp.y and MD.PointInRoom(room, wp.floor, wp.x, wp.y) then
        MD.SetStopDone(key, wp.index, true)
        MD.SetRouteStep(key, math_min(step + 1, total))
        return true
    end

    -- 3b. Match subzone / minimap zone text against stop.room / stop.subzone / non-generic stop name.
    if normSub ~= "" or normMini ~= "" then
        local stop = wp.stop or wp
        local targets = { stop.room, stop.subzone }
        local wpName = wp.name
        if type(wpName) == "string" and not wpName:match("^Waypoint%s*%d*$") then
            targets[#targets + 1] = wpName
            targets[#targets + 1] = stop.name
        end
        for _, label in ipairs(targets) do
            local nl = NormName(label)
            if nl ~= "" then
                local hit = (normSub ~= "" and (normSub == nl or normSub:find(nl, 1, true) or nl:find(normSub, 1, true)))
                    or (normMini ~= "" and (normMini == nl or normMini:find(nl, 1, true) or nl:find(normMini, 1, true)))
                if hit then
                    MD.SetStopDone(key, wp.index, true)
                    MD.SetRouteStep(key, math_min(step + 1, total))
                    return true
                end
            end
        end
    end
    return false
end

local OPTIONAL_KINDS = {
    optional = true,
    rare = true,
    event = true,
    escort = true,
    summon = true,
    side = true,
}

-- Returns true if an encounter/route stop is optional/skippable (side, rare, event,
-- summoned, or explicitly marked optional); main progression & final bosses return false.
function MD.IsStopOptional(stop)
    if type(stop) ~= "table" then
        return false
    end
    if stop.required == true then
        return false
    end
    if stop.optional == true or stop.required == false then
        return true
    end
    if stop.kind and OPTIONAL_KINDS[stop.kind] then
        return true
    end
    local note = stop.note
    if type(note) == "string" and (note:find("^[Oo]ptional") or note:find("[Ss]ummon") or note:find("[Rr]are")) then
        return true
    end
    return false
end

function MD.StopTier(stop)
    if type(stop) ~= "table" then
        return "required"
    end
    if stop.kind == "waypoint" then
        return "waypoint"
    end
    return MD.IsStopOptional(stop) and "optional" or "required"
end

function MD.GetBossStops(key)
    local route = MD.GetActiveRoute(key)
    if not route or not route.stops then
        return {}
    end
    local list = {}
    for i, stop in ipairs(route.stops) do
        if NUMBERED_KIND[stop.kind] then
            local opt = MD.IsStopOptional(stop)
            list[#list + 1] = { index = i, stop = stop, isOptional = opt, required = not opt }
        end
    end
    return list
end

function MD.GetOrderedWaypoints(key)
    local route = MD.GetActiveRoute(key)
    if not route or not route.stops then
        return {}
    end
    local list = {}
    for i, stop in ipairs(route.stops) do
        -- Include rares so the route visits every numbered pin (e.g. Stockade Bruegal).
        if NUMBERED_KIND[stop.kind] then
            local opt = MD.IsStopOptional(stop)
            list[#list + 1] = {
                index = i,
                stop = stop,
                name = MD.LocText(stop, "name") or ("Stop " .. i),
                floor = stop.floor,
                x = stop.x,
                y = stop.y,
                kind = stop.kind,
                isOptional = opt,
                required = not opt,
                encounters = stop.encounters,
                note = MD.LocText(stop, "note"),
            }
        end
    end
    return list
end

----------------------------------------------------------------------
-- Quest / escort events (separate from numbered boss pins)
----------------------------------------------------------------------

function MD.GetEvents(key)
    local route = MD.GetActiveRoute(key)
    if not route or not route.events then
        return {}
    end
    return route.events
end

function MD.GetEventsOnFloor(key, floor)
    local list = {}
    for _, ev in ipairs(MD.GetEvents(key)) do
        if MD.StopOnFloor(ev, floor) then
            list[#list + 1] = ev
        end
    end
    return list
end

function MD.GetEventById(key, eventId)
    if not eventId then
        return nil
    end
    for _, ev in ipairs(MD.GetEvents(key)) do
        if ev.id == eventId then
            return ev
        end
    end
    return nil
end

----------------------------------------------------------------------
-- Progress / defeated tracking
----------------------------------------------------------------------

local function ProgressBucket(key)
    local db = Fn.DB()
    if not db or not key then
        return nil
    end
    -- Custom routes keep their own progress so they never clash with the default route.
    local bucketKey = key
    if MD.IsCustomActive(key) then
        bucketKey = key .. "#custom"
    else
        -- Every Route Preset has its own step numbers, so each keeps its own progress.
        -- The starting preset keeps the plain instance key (existing saved progress stays valid).
        local active, fallback = MD.GetDefaultRoute(key), MD.GetFallbackRoute(key)
        if active and fallback and active ~= fallback and active.id then
            bucketKey = key .. "@" .. tostring(active.id)
        end
    end
    db.progress = db.progress or {}
    db.progress[bucketKey] = db.progress[bucketKey] or { done = {}, step = 1 }
    return db.progress[bucketKey]
end

function MD.IsStopDone(key, index)
    local bucket = ProgressBucket(key)
    return bucket and bucket.done and bucket.done[index] and true or false
end

function MD.SetStopDone(key, index, done)
    local bucket = ProgressBucket(key)
    if not bucket then
        return
    end
    bucket.done[index] = done and true or nil
    Fn.Fire("PROGRESS", key)
end

function MD.ToggleStopDone(key, index)
    MD.SetStopDone(key, index, not MD.IsStopDone(key, index))
end

function MD.GetRouteStep(key)
    local bucket = ProgressBucket(key)
    local waypoints = MD.GetOrderedWaypoints(key)
    if #waypoints == 0 then
        return 1, 0, nil
    end
    local step = bucket and bucket.step or 1
    if step < 1 then
        step = 1
    end
    if step > #waypoints then
        step = #waypoints
    end
    -- Skip defeated bosses when auto-finding current step
    for i = step, #waypoints do
        if not MD.IsStopDone(key, waypoints[i].index) then
            return i, #waypoints, waypoints[i]
        end
    end
    return #waypoints, #waypoints, waypoints[#waypoints]
end

function MD.SetRouteStep(key, step)
    local bucket = ProgressBucket(key)
    local waypoints = MD.GetOrderedWaypoints(key)
    if not bucket or #waypoints == 0 then
        return
    end
    if step < 1 then
        step = 1
    elseif step > #waypoints then
        step = #waypoints
    end
    bucket.step = step
    Fn.Fire("PROGRESS", key)
end

-- Focus a boss/optional stop natively inside WorldMapFrame.
function MD.FocusStop(key, stopIndex)
    if not key or not stopIndex then
        return false
    end
    local waypoints = MD.GetOrderedWaypoints(key)
    local wp
    for i = 1, #waypoints do
        if waypoints[i].index == stopIndex then
            MD.SetRouteStep(key, i)
            wp = waypoints[i]
            break
        end
    end
    if not wp then
        return false
    end
    if wp.floor then
        MD.MarkManualFloor(key, wp.floor)
    end
    local wm = _root and _root.WorldMap
    if wm and wm.OpenInstanceByKey then
        wm.OpenInstanceByKey(key, wp.floor)
        if wm.RefreshDungeonRoutes then
            wm.RefreshDungeonRoutes()
        end
    end
    if Fn.Print then
        Fn.Print("Focused: " .. (wp.name or ("Step " .. tostring(stopIndex))))
    end
    return true
end

-- Focus a quest/escort event pin natively inside WorldMapFrame.
function MD.FocusEvent(key, event)
    if not key or not event or not event.x or not event.y then
        return false
    end
    if event.floor then
        MD.MarkManualFloor(key, event.floor)
    end
    local wm = _root and _root.WorldMap
    if wm and wm.OpenInstanceByKey then
        wm.OpenInstanceByKey(key, event.floor)
        if wm.RefreshDungeonRoutes then
            wm.RefreshDungeonRoutes()
        end
    end
    if Fn.Print then
        local name = MD.LocText(event, "name") or event.name or "Event"
        Fn.Print("Focused: " .. name)
    end
    return true
end

function MD.AdvanceRouteStep(key)
    local step, total = MD.GetRouteStep(key)
    if step < total then
        MD.SetRouteStep(key, step + 1)
        return true
    end
    return false
end

function MD.ResetProgress(key)
    local db = Fn.DB()
    if not db then
        return
    end
    db.progress = db.progress or {}
    local function ResetKey(instanceKey)
        db.progress[instanceKey] = { done = {}, step = 1 }
        db.progress[instanceKey .. "#custom"] = { done = {}, step = 1 }
        for _, route in ipairs(MD.GetBuiltInRoutes(instanceKey)) do
            if route.id then
                db.progress[instanceKey .. "@" .. tostring(route.id)] = { done = {}, step = 1 }
            end
        end
    end
    if key then
        ResetKey(key)
        Fn.Fire("PROGRESS", key)
    else
        local ctx = State.context
        if ctx and ctx.key then
            ResetKey(ctx.key)
            Fn.Fire("PROGRESS", ctx.key)
        else
            db.progress = {}
            Fn.Fire("PROGRESS", nil)
        end
    end
end

-- Resolve a landmark pin (x, y, floor, name) for a targeted/moused-over/killed unit by
-- encounterID, NPC ID, or localized/English boss/event/room name across the current dungeon & sibling wings.
function MD.FindLandmarkForUnit(key, name, npcID, encounterID)
    encounterID = Fn.SafeNum(encounterID)
    npcID = Fn.SafeNum(npcID)
    name = Fn.Safe(name)
    if type(name) ~= "string" or name == "" then
        name = nil
    end
    if not encounterID and not name and not npcID then
        return nil
    end

    local ctx = State.context
    local primaryKey = key or (ctx and ctx.key)
    if not primaryKey then
        ctx = MD.RefreshInstanceContext and MD.RefreshInstanceContext() or nil
        primaryKey = ctx and ctx.key
    end
    if not primaryKey then
        return nil
    end

    local wantNames = {}
    local function addWant(s)
        local n = s and NormName(s)
        if n and n ~= "" then
            wantNames[n] = true
        end
    end
    addWant(name)
    if npcID and ns.BossNPCs and ns.BossNPCs[npcID] then
        addWant(ns.BossNPCs[npcID].name)
    end
    if encounterID and MD.encounterNames and MD.encounterNames[encounterID] then
        for _, n in ipairs(MD.encounterNames[encounterID]) do
            wantNames[n] = true
        end
    end

    local keysToTry = { primaryKey }
    if ctx and ctx.instanceID then
        for _, d in ipairs(MD.GetDungeonsForInstance(ctx.instanceID)) do
            if d.key ~= primaryKey then
                keysToTry[#keysToTry + 1] = d.key
            end
        end
    end

    local function MatchList(tryKey, list, kind)
        for i, stop in ipairs(list or {}) do
            local hit = false
            if encounterID and type(stop.encounters) == "table" then
                for _, eid in ipairs(stop.encounters) do
                    if eid == encounterID then hit = true break end
                end
            end
            if not hit and npcID then
                if tonumber(stop.npcID) == npcID then
                    hit = true
                elseif type(stop.npcIDs) == "table" then
                    for _, id in ipairs(stop.npcIDs) do
                        if tonumber(id) == npcID then hit = true break end
                    end
                end
            end
            if not hit and next(wantNames) ~= nil then
                local candidates = { stop.name, MD.LocText(stop, "name") }
                for _, suffix in ipairs(ns.LOCALE_SUFFIXES) do
                    candidates[#candidates + 1] = stop["name" .. suffix]
                end
                for _, cname in ipairs(candidates) do
                    local nc = cname and NormName(cname)
                    if nc and wantNames[nc] then hit = true break end
                end
            end
            if hit and stop.x and stop.y and stop.floor then
                return {
                    key = tryKey,
                    index = i,
                    stop = stop,
                    x = stop.x,
                    y = stop.y,
                    floor = stop.floor,
                    name = MD.LocText(stop, "name") or stop.name or name or "Landmark",
                    kind = kind or stop.kind or "encounter",
                }
            end
        end
    end

    for _, tryKey in ipairs(keysToTry) do
        local route = MD.GetActiveRoute(tryKey)
        local hit = MatchList(tryKey, route and route.stops, "encounter")
        if hit then return hit end
        local def = MD.GetDefaultRoute and MD.GetDefaultRoute(tryKey)
        if def and def ~= route then
            hit = MatchList(tryKey, def.stops, "encounter")
            if hit then return hit end
        end
        hit = MatchList(tryKey, route and route.events, "event")
        if hit then return hit end
        local customLandmarks = ns.Anchors and ns.Anchors.landmarks and ns.Anchors.landmarks[tryKey]
        hit = MatchList(tryKey, customLandmarks, "anchor")
        if hit then return hit end
    end
    return nil
end

-- Build the active route polyline segment from a confirmed landmark (anchorX, anchorY, anchorFloor)
-- to targetStop, along with its calibrated yard length for movement-timed interpolation.
function MD.GetRouteLegGeometry(key, anchorFloor, anchorX, anchorY, targetStop)
    if not (key and anchorFloor and anchorX and anchorY and targetStop and targetStop.x and targetStop.y) then
        return nil
    end
    if targetStop.floor ~= anchorFloor then
        return nil
    end

    local pts
    local route = MD.GetActiveRoute(key)
    local bestPath, bestScore, bestAI, bestTI = nil, math.huge, nil, nil
    for _, path in ipairs(route and route.paths or {}) do
        local p = path.pts
        if path.floor == anchorFloor and path.kind == "main" and p and #p >= 4 then
            local ai, ad = 1, math.huge
            local ti, td = 1, math.huge
            for vi = 1, #p - 1, 2 do
                local dx1, dy1 = p[vi] - anchorX, p[vi + 1] - anchorY
                local d1 = dx1 * dx1 + dy1 * dy1
                if d1 < ad then ad, ai = d1, vi end
                local dx2, dy2 = p[vi] - targetStop.x, p[vi + 1] - targetStop.y
                local d2 = dx2 * dx2 + dy2 * dy2
                if d2 < td then td, ti = d2, vi end
            end
            if ad < 0.04 and td < 0.04 and (ad + td) < bestScore then
                bestPath, bestScore, bestAI, bestTI = p, ad + td, ai, ti
            end
        end
    end

    if bestPath and bestAI and bestTI then
        pts = { anchorX, anchorY }
        local step = bestAI <= bestTI and 2 or -2
        for vi = bestAI, bestTI, step do
            local vx, vy = bestPath[vi], bestPath[vi + 1]
            local lx, ly = pts[#pts - 1], pts[#pts]
            if (vx - lx) * (vx - lx) + (vy - ly) * (vy - ly) > 1e-6 then
                pts[#pts + 1] = vx
                pts[#pts + 1] = vy
            end
        end
        local lx, ly = pts[#pts - 1], pts[#pts]
        if (targetStop.x - lx) * (targetStop.x - lx) + (targetStop.y - ly) * (targetStop.y - ly) > 1e-6 then
            pts[#pts + 1] = targetStop.x
            pts[#pts + 1] = targetStop.y
        end
    else
        pts = { anchorX, anchorY, targetStop.x, targetStop.y }
    end

    local totalYards = 0
    for vi = 1, #pts - 3, 2 do
        local seg = MD.MapDistanceYards(anchorFloor, pts[vi], pts[vi + 1], pts[vi + 2], pts[vi + 3])
        if seg then
            totalYards = totalYards + seg
        else
            local dx, dy = pts[vi + 2] - pts[vi], pts[vi + 3] - pts[vi + 1]
            totalYards = totalYards + math_sqrt(dx * dx + dy * dy) * 320
        end
    end
    if totalYards < 12 then
        totalYards = 12
    end
    return {
        floor = anchorFloor,
        pts = pts,
        lengthYards = totalYards,
        target = targetStop,
    }
end

-- Sample a normalized (u, v) point at fraction frac in [0, 1] along a polyline pts = { u1, v1, ... }.
function MD.SamplePolyline(pts, frac)
    if type(pts) ~= "table" or #pts < 4 then
        return nil
    end
    if frac <= 0 then
        return pts[1], pts[2]
    end
    if frac >= 1 then
        return pts[#pts - 1], pts[#pts]
    end
    local total = 0
    local lens = {}
    for vi = 1, #pts - 3, 2 do
        local dx, dy = pts[vi + 2] - pts[vi], pts[vi + 3] - pts[vi + 1]
        local d = math_sqrt(dx * dx + dy * dy)
        lens[#lens + 1] = d
        total = total + d
    end
    if total <= 1e-6 then
        return pts[1], pts[2]
    end
    local target = total * frac
    local acc = 0
    for idx, d in ipairs(lens) do
        local vi = (idx - 1) * 2 + 1
        if acc + d >= target and d > 1e-6 then
            local localF = (target - acc) / d
            return pts[vi] + (pts[vi + 2] - pts[vi]) * localF,
                   pts[vi + 1] + (pts[vi + 3] - pts[vi + 1]) * localF
        end
        acc = acc + d
    end
    return pts[#pts - 1], pts[#pts]
end

-- Tier 1: Encounter / Kill Auto-Advance (BOSS_KILL, ENCOUNTER_END, UNIT_DIED by NPC ID or boss name).
function MD.OnBossKill(encounterID, name, npcID)
    encounterID = Fn.SafeNum(encounterID)
    npcID = Fn.SafeNum(npcID)
    name = Fn.Safe(name)
    if type(name) ~= "string" or name == "" then
        name = nil
    end
    if not encounterID and not name and not npcID then
        return false
    end

    local ctx = State.context
    if not (ctx and ctx.key) then
        ctx = MD.RefreshInstanceContext()
    end
    local primaryKey = ctx and ctx.key
    if not primaryKey then
        return false
    end

    -- Collect candidate normalized names from raw name, BossNPCs lookup, and Encounters table.
    local wantNames = {}
    local function addWant(s)
        local n = s and NormName(s)
        if n and n ~= "" then
            wantNames[n] = true
        end
    end
    addWant(name)
    if npcID and ns.BossNPCs and ns.BossNPCs[npcID] then
        addWant(ns.BossNPCs[npcID].name)
    end
    if encounterID and MD.encounterNames and MD.encounterNames[encounterID] then
        for _, n in ipairs(MD.encounterNames[encounterID]) do
            wantNames[n] = true
        end
    end

    -- Check active wing first, then sibling wings of the same instanceID (e.g., UBRS vs LBRS, Strat Live vs Undead).
    local keysToTry = { primaryKey }
    if ctx and ctx.instanceID then
        for _, d in ipairs(MD.GetDungeonsForInstance(ctx.instanceID)) do
            if d.key ~= primaryKey then
                keysToTry[#keysToTry + 1] = d.key
            end
        end
    end

    local matchedKey, matchedIndex
    for _, tryKey in ipairs(keysToTry) do
        local route = MD.GetActiveRoute(tryKey)
        for i, stop in ipairs(route and route.stops or {}) do
            local hit = false
            if encounterID and type(stop.encounters) == "table" then
                for _, eid in ipairs(stop.encounters) do
                    if eid == encounterID then
                        hit = true
                        break
                    end
                end
            end
            if not hit and npcID then
                if tonumber(stop.npcID) == npcID then
                    hit = true
                elseif type(stop.npcIDs) == "table" then
                    for _, id in ipairs(stop.npcIDs) do
                        if tonumber(id) == npcID then
                            hit = true
                            break
                        end
                    end
                end
            end
            if not hit and next(wantNames) ~= nil then
                local candidates = { stop.name, MD.LocText(stop, "name") }
                for _, suffix in ipairs(ns.LOCALE_SUFFIXES) do
                    candidates[#candidates + 1] = stop["name" .. suffix]
                end
                for _, cname in ipairs(candidates) do
                    local nc = cname and NormName(cname)
                    if nc and wantNames[nc] then
                        hit = true
                        break
                    end
                end
            end
            if hit then
                matchedKey, matchedIndex = tryKey, i
                break
            end
        end
        if matchedIndex then
            break
        end
    end

    if not matchedIndex then
        return false
    end

    if matchedKey ~= primaryKey and ctx then
        ctx.key = matchedKey
        ctx.category = MD.GetCategory(matchedKey)
    end
    MD.ConfirmWing(matchedKey)

    local db = Fn.DB()
    MD.SetStopDone(matchedKey, matchedIndex, true)
    if db and Fn.On(db, "autoAdvance") then
        local waypoints = MD.GetOrderedWaypoints(matchedKey)
        for i, wp in ipairs(waypoints) do
            if wp.index == matchedIndex then
                -- Advance to next undefeated numbered stop.
                local nextStep = math_min(i + 1, #waypoints)
                for j = i + 1, #waypoints do
                    if not MD.IsStopDone(matchedKey, waypoints[j].index) then
                        nextStep = j
                        break
                    end
                end
                MD.SetRouteStep(matchedKey, nextStep)
                break
            end
        end
    end
    local matchedRoute = MD.GetActiveRoute(matchedKey)
    local matchedStop = matchedRoute and matchedRoute.stops and matchedRoute.stops[matchedIndex] or nil
    local wm = _root and _root.WorldMap
    if wm and wm.RefreshDungeonRoutes then
        wm.RefreshDungeonRoutes()
    end
    return true, matchedKey, matchedIndex, matchedStop
end

----------------------------------------------------------------------
-- Instance context (auto-select dungeon + floor)
----------------------------------------------------------------------

function MD.WingFromMap(instanceID)
    local mapID = Fn.BestMapForPlayer()
    if type(mapID) ~= "number" then
        return nil
    end
    local found
    for _, dungeon in ipairs(MD.GetDungeonsForInstance(instanceID)) do
        for _, floor in ipairs(dungeon.floors) do
            if floor == mapID then
                if found and found ~= dungeon.key then
                    return nil
                end
                found = dungeon.key
            end
        end
    end
    return found
end

-- Stratholme shares floors 317/318 across both wings — pick Live vs Undead from subzone text.
function MD.WingFromSubZone(instanceID)
    if instanceID ~= 329 then
        return nil
    end
    local sub = Fn.Safe((GetSubZoneText and GetSubZoneText()) or "") or ""
    local mini = Fn.Safe((GetMinimapZoneText and GetMinimapZoneText()) or "") or ""
    local text = (sub .. " " .. mini)
    local lower = text:lower()
    -- Undead / Service Gate side.
    if lower:find("elder", 1, true) or lower:find("gauntlet", 1, true)
        or lower:find("slaughter", 1, true) or lower:find("spießruten", 1, true)
        or lower:find("spiessruten", 1, true) or lower:find("schlächter", 1, true)
        or lower:find("schlachter", 1, true) or lower:find("défi", 1, true)
        or lower:find("massacre", 1, true) or lower:find("forquilha", 1, true)
        or lower:find("испытан", 1, true) or lower:find("투쟁", 1, true) then
        return "stratholme_undead"
    end
    -- Live / Main Gate / Scarlet Bastion side.
    if lower:find("king", 1, true) or lower:find("festival", 1, true)
        or lower:find("market", 1, true) or lower:find("crusader", 1, true)
        or lower:find("scarlet", 1, true) or lower:find("hoard", 1, true)
        or lower:find("archive", 1, true) or lower:find("crimson", 1, true)
        or lower:find("kreuzzügler", 1, true) or lower:find("kreuzzugler", 1, true)
        or lower:find("croisé", 1, true) or lower:find("cruzad", 1, true) then
        return "stratholme_live"
    end
    -- Fallback: uiMap 318 = Gauntlet (Undead default), 317 = Crusader's Square (Live default).
    local mapID = Fn.BestMapForPlayer()
    if mapID == 318 then
        return "stratholme_undead"
    end
    if mapID == 317 then
        return "stratholme_live"
    end
    return nil
end

function MD.RefreshInstanceContext()
    local inInstance, instanceType, instanceID = Fn.CurrentInstance()
    local ctx = State.context or {}
    State.context = ctx

    if not inInstance or (instanceType ~= "party" and instanceType ~= "raid" and instanceType ~= "scenario") then
        ctx.inInstance = false
        ctx.instanceID = nil
        ctx.instanceType = nil
        -- Leaving an instance ends the floor session so the next visit starts fresh.
        MD.ClearFloorSession()
        -- Keep selected key/floor for browsing outside.
        return ctx
    end

    ctx.inInstance = true
    ctx.instanceID = instanceID
    ctx.instanceType = instanceType

    local dungeons = MD.GetDungeonsForInstance(instanceID)
    local key = ctx.key
    if #dungeons == 1 then
        key = dungeons[1].key
    elseif #dungeons > 1 then
        key = MD.WingFromSubZone(instanceID) or MD.WingFromMap(instanceID) or key
        if not key then
            key = dungeons[1].key
        end
    end

    if key then
        ctx.key = key
        ctx.category = MD.GetCategory(key)
        local dungeon = MD.GetDungeon(key)
        local session = MD.BindFloorSession(key, nil)
        local floor = session.floor or ctx.floor

        if dungeon then
            -- Manual floor lock: never yank back to floors[1] on subzone / map ticks.
            if session.manualOverride and session.floor then
                ctx.floor = session.floor
                return ctx
            end

            local preferred = floor
            if not preferred then
                preferred = dungeon.floors[1]
            end

            local detected = MD.DetectPlayerFloor(key, preferred)
            if detected then
                floor = detected
            else
                floor = preferred
            end

            -- First entry into this dungeon only: seed floor 1 when nothing else resolved.
            if not floor then
                floor = dungeon.floors[1]
            end
            session.floor = floor
        end
        ctx.floor = floor
    end
    return ctx
end

function MD.SetSelected(key, floor)
    local ctx = State.context or {}
    State.context = ctx
    ctx.key = key
    if key then
        ctx.category = MD.GetCategory(key)
    end
    if floor then
        ctx.floor = floor
        MD.MarkManualFloor(key, floor)
    elseif key then
        local dungeon = MD.GetDungeon(key)
        local session = MD.BindFloorSession(key, nil)
        ctx.floor = session.floor or (dungeon and dungeon.floors[1]) or nil
        if session.floor then
            -- keep prior floor for this dungeon
        elseif ctx.floor then
            session.floor = ctx.floor
        end
    end
    Fn.Fire("SELECT", key, ctx.floor)
end

function MD.GetSelected()
    local ctx = State.context
    if not ctx or not ctx.key then
        ctx = MD.EnsureSelection()
    end
    return ctx
end

-- Texture path helpers for the map window (addon tiles first, then game file IDs).
function MD.GetTilePath(fileID)
    if not fileID then
        return nil
    end
    return (ns.TILE_PATH or "Interface\\AddOns\\XiusMaps\\Instances\\tiles\\") .. tostring(fileID)
end

-- Normalize picture crop to the shared 1002x668 map surface (matches pin 0..1 coords).
function MD.NormalizePictureCrop(image)
    if not image then
        return MAP_W / 1024, MAP_H / 1024
    end
    local right = image.right
    local bottom = image.bottom
    if not right or right >= 0.999 then
        right = MAP_W / 1024
    end
    if not bottom or bottom > 0.66 then
        bottom = MAP_H / 1024
    end
    image.right, image.bottom = right, bottom
    return right, bottom
end

function MD.GetPicturePath(image)
    if not image or not image.file then
        return nil
    end
    return (ns.ADDON_PATH or "Interface\\AddOns\\XiusMaps\\Instances\\") .. image.file
end

-- Reused result table — avoids {} allocation every tick.
local navResult = {
    x = nil, y = nil, u = nil, v = nil,
    floor = nil, mode = "none", instanceID = nil, room = nil, subzone = nil,
}

local function FillNav(x, y, u, v, floor, mode, instanceID, room, subzone)
    navResult.x, navResult.y = x, y
    navResult.u, navResult.v = u, v
    navResult.floor = floor
    navResult.mode = mode
    navResult.instanceID = instanceID
    navResult.room = room
    navResult.subzone = subzone
    return navResult
end

-- Safe 16001 Smart Landmark & Route-Interpolated Position Resolver:
-- Inside dungeons and raids on 16001, GetPlayerMapPosition and GetDistance are blocked
-- (nil/secret). Resolves the player's position from:
--   1. MinimapTracker's Smart Landmark + Movement-Timed Route Estimate (when active),
--   2. Named room/wing center from GetSubZoneText() / GetMinimapZoneText() matched against ns.Rooms[key].
function MD.GetPlayerNav(key, floor)
    floor = floor or (State.context and State.context.floor)
    key = key or (State.context and State.context.key)

    local now = GetTime and GetTime() or 0
    local cache = State.navCache
    if cache and cache.t and (now - cache.t) < 0.05
        and cache.key == key and cache.floor == floor and cache.result then
        return cache.result
    end

    local _, _, instanceID = Fn.CurrentInstance()
    local room, roomFloor, sub = MD.GetCurrentRoom(key)

    local result
    local tracker = ns.UI and ns.UI.MinimapTracker
    local est = tracker and tracker.GetEstimate and tracker.GetEstimate(key, floor) or nil
    if est and est.u and est.v then
        local tx, ty = est.floor and MD.FloorToWorld(est.floor, est.u, est.v) or nil
        result = FillNav(tx, ty, est.u, est.v, est.floor or floor, est.mode or "estimated", instanceID, room, sub)
        result.anchorName = est.anchorName
        result.anchorSource = est.anchorSource
        result.targetStop = est.targetStop
        result.frac = est.frac
        result.moving = est.moving
        result.speed = est.speed
    elseif room then
        local targetFloor = (floor and MD.RoomOnFloor(room, floor)) and floor or roomFloor
        local ru, rv, rf = MD.RoomCenter(room, targetFloor)
        local tx, ty = (ru and rv and rf) and MD.FloorToWorld(rf, ru, rv) or nil
        result = FillNav(tx, ty, ru, rv, rf or floor, "room", instanceID, room, sub)
        result.anchorName = MD.LocText(room, "name") or room.name
        result.anchorSource = "room"
    else
        result = FillNav(nil, nil, nil, nil, floor, "none", instanceID, nil, sub)
    end

    if not cache then
        cache = {}
        State.navCache = cache
    end
    cache.t, cache.key, cache.floor, cache.result = now, key, floor, result
    return result
end

-- Resolve player map coords for the selected floor. Returns u, v, mode, floor, room.
function MD.GetPlayerMapCoords(key, floor)
    local nav = MD.GetPlayerNav(key, floor)
    if not nav or nav.mode == "none" or not nav.u then
        return nil, nil, "none", floor, nav and nav.room or nil
    end
    return nav.u, nav.v, nav.mode, nav.floor, nav.room
end

-- Target boss/waypoint world yards from normalized map UV.
function MD.GetStopWorldPos(stop)
    if not stop then
        return nil
    end
    return MD.FloorToWorld(stop.floor, stop.x, stop.y)
end

function MD.ListDungeons(category)
    category = category or MD.GetSelectedCategory()
    if MD.byCategory and MD.byCategory[category] then
        return MD.byCategory[category]
    end
    -- Fallback before BuildIndex: filter raw table and sort by level.
    local out = {}
    for _, dungeon in ipairs(ns.Dungeons or {}) do
        if MD.NormalizeCategory(dungeon) == category then
            out[#out + 1] = dungeon
        end
    end
    table_sort(out, function(a, b)
        local al = a.levels and a.levels[1] or 0
        local bl = b.levels and b.levels[1] or 0
        if al ~= bl then
            return al < bl
        end
        return (MD.LocText(a, "name") or a.key) < (MD.LocText(b, "name") or b.key)
    end)
    return out
end

-- First dungeon in a category (level-sorted), or nil.
function MD.GetFirstDungeonInCategory(category)
    local list = MD.ListDungeons(category)
    return list and list[1]
end

-- Keep category context aligned with the selected / current instance.
function MD.SyncCategoryFromKey(key)
    local cat = MD.GetCategory(key)
    MD.SetSelectedCategory(cat)
    return cat
end

----------------------------------------------------------------------
-- Boss portraits (no bundled art; everything comes from the game client)
--
-- A boss / rare entry (a route stop or a guide boss) gets its picture from, in order:
--   1. entry.displayID                  -> SetPortraitTextureFromCreatureDisplayID
--   2. the Encounter Journal            -> EJ_GetCreatureInfo(1, encounterID).iconImage
--        The journal encounter id is entry.encounterID (or entry.journalEncounterID) if given,
--        otherwise it is found from the dungeon encounter id (entry.encounters) or from the boss
--        name inside the journal (EJ_GetInstanceByIndex / EJ_GetEncounterInfoByIndex).
--   3. a display id remembered earlier  -> saved in XiusInstancesDB.portraitDisplays
--   4. the boss seen as your target / mouseover -> SetPortraitTexture, cached for the session
--   5. nothing: the caller keeps its numbered gold / silver / blue badge.
-- entry.npcID is optional and only helps step 4 recognise the right unit.
-- Everything lives in one table (MD.Portrait) so the file stays far below the local-variable limit.
----------------------------------------------------------------------

local P = { resolved = {}, live = {}, tries = 0 }
MD.Portrait = P

-- Standard round alpha mask used for every portrait in the addon (a game file, nothing bundled).
P.MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- The journal encounter id an entry names explicitly (entry.encounterID or entry.journalEncounterID).
function P.GivenJournalID(entry)
    return tonumber(entry.journalEncounterID) or tonumber(entry.encounterID)
end

-- Lower-case name without spaces / punctuation, so "Lord Cobrahn" == "lord cobrahn".
function P.NormName(s)
    if type(s) ~= "string" then
        return nil
    end
    s = s:lower():gsub("[%s%p%c]+", "")
    if s == "" then
        return nil
    end
    return s
end

-- Every spelling of an entry's name (this client's language first, then all stored translations).
function P.Names(entry)
    local out, seen = {}, {}
    local function add(text)
        local n = P.NormName(text)
        if n and not seen[n] then
            seen[n] = true
            out[#out + 1] = n
        end
    end
    add(MD.LocText(entry, "name"))
    add(entry.name)
    for _, suffix in ipairs(ns.LOCALE_SUFFIXES) do
        add(entry["name" .. suffix])
    end
    return out
end

-- Cache key for one boss: journal id, dungeon encounter id, or normalised name.
function P.Key(entry)
    if type(entry) ~= "table" then
        return nil
    end
    if P.GivenJournalID(entry) then
        return "j" .. P.GivenJournalID(entry)
    end
    if type(entry.encounters) == "table" and tonumber(entry.encounters[1]) then
        return "e" .. tonumber(entry.encounters[1])
    end
    local n = P.NormName(entry.name)
    return n and ("n:" .. n) or nil
end

-- Reads the whole Encounter Journal once: dungeon encounter id -> journal encounter id, and name -> journal id.
-- Selecting a tier is how the journal API lists its instances, so the player's own tier is put back afterwards.
function P.EnsureScan()
    if P.scanDone then
        return true
    end
    if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex and EJ_GetEncounterInfoByIndex) then
        P.scanDone = true
        return false
    end
    P.tries = P.tries + 1
    local byEncounter, byName, count = {}, {}, 0
    local previousTier = EJ_GetCurrentTier and EJ_GetCurrentTier() or nil
    pcall(function()
        for tier = 1, (EJ_GetNumTiers() or 0) do
            EJ_SelectTier(tier)
            for pass = 1, 2 do
                local isRaid = (pass == 2)
                for i = 1, 300 do
                    local instanceID = EJ_GetInstanceByIndex(i, isRaid)
                    if not instanceID then
                        break
                    end
                    for e = 1, 40 do
                        local name, _, journalID, _, _, _, dungeonEncounterID, mapInstanceID =
                            EJ_GetEncounterInfoByIndex(e, instanceID)
                        if not journalID then
                            break
                        end
                        count = count + 1
                        if dungeonEncounterID then
                            byEncounter[dungeonEncounterID] = journalID
                        end
                        local norm = P.NormName(name)
                        if norm then
                            local list = byName[norm]
                            if not list then
                                list = {}
                                byName[norm] = list
                            end
                            list[#list + 1] = { j = journalID, inst = mapInstanceID }
                        end
                    end
                end
            end
        end
    end)
    if previousTier then
        pcall(EJ_SelectTier, previousTier)
    end
    if count == 0 and P.tries < 3 then
        return false -- journal data may not be ready yet; try again on the next draw
    end
    P.byEncounter, P.byName, P.scanDone = byEncounter, byName, true
    return count > 0
end

-- Journal icon (or journal creature display id) for one entry, or nil.
function P.FromJournal(entry, dungeonKey)
    if not EJ_GetCreatureInfo then
        return nil
    end
    local journalID = P.GivenJournalID(entry)
    if not journalID then
        P.EnsureScan()
        if P.byEncounter and type(entry.encounters) == "table" then
            for _, dungeonEncounterID in ipairs(entry.encounters) do
                journalID = P.byEncounter[dungeonEncounterID]
                if journalID then
                    break
                end
            end
        end
        if not journalID and P.byName then
            local dungeon = dungeonKey and MD.GetDungeon(dungeonKey)
            local instanceID = dungeon and dungeon.instanceID
            for _, norm in ipairs(P.Names(entry)) do
                local list = P.byName[norm]
                if list then
                    for _, rec in ipairs(list) do
                        if instanceID and rec.inst == instanceID then
                            journalID = rec.j
                            break
                        end
                    end
                    if not journalID and #list == 1 then
                        journalID = list[1].j
                    end
                    if journalID then
                        break
                    end
                end
            end
        end
    end
    if not journalID then
        return nil
    end
    local ok, _, _, _, displayInfo, iconImage = pcall(EJ_GetCreatureInfo, 1, journalID)
    if not ok then
        return nil
    end
    if tonumber(iconImage) and tonumber(iconImage) > 0 then
        return { kind = "file", id = tonumber(iconImage) }
    end
    if tonumber(displayInfo) and tonumber(displayInfo) > 0 then
        return { kind = "display", id = tonumber(displayInfo) }
    end
    return nil
end

-- Steps 1-3: everything that does not need the boss to be in front of you.
function P.Static(entry, dungeonKey)
    local did = tonumber(entry.displayID)
    if did and did > 0 then
        return { kind = "display", id = did }
    end
    local pkey = P.Key(entry)
    if not pkey then
        return nil
    end
    local hit = P.resolved[pkey]
    if hit == nil then
        hit = P.FromJournal(entry, dungeonKey) or false
        if hit or P.scanDone then
            P.resolved[pkey] = hit
        end
    end
    if hit then
        return hit
    end
    local db = Fn.DB()
    local learned = db and type(db.portraitDisplays) == "table" and tonumber(db.portraitDisplays[pkey])
    if learned and learned > 0 then
        return { kind = "display", id = learned }
    end
    return nil
end

-- What a portrait for this entry would be right now ({kind, id}) or nil.
function P.Resolve(entry, dungeonKey)
    if type(entry) ~= "table" or entry.kind == "waypoint" then
        return nil
    end
    local info = P.Static(entry, dungeonKey)
    if info then
        return info
    end
    local pkey = P.Key(entry)
    if pkey and P.live[pkey] then
        return P.live[pkey]
    end
    -- A guide boss (no stop kind) borrows the picture of the route stop that has the same name.
    if not entry.kind then
        local route = dungeonKey and MD.GetDefaultRoute(dungeonKey)
        if route and route.stops then
            local mine = P.Names(entry)
            for _, stop in ipairs(route.stops) do
                if stop.kind ~= "waypoint" then
                    for _, norm in ipairs(P.Names(stop)) do
                        for _, wanted in ipairs(mine) do
                            if norm == wanted then
                                return P.Resolve(stop, dungeonKey)
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

function P.Clear(tex)
    if tex then
        tex:SetTexture(nil)
        tex:Hide()
    end
end

-- Paints the portrait into a texture. Returns true when a portrait was drawn,
-- false when the caller should show its numbered badge instead.
function P.Apply(tex, entry, dungeonKey)
    if not tex then
        return false
    end
    local info = P.Resolve(entry, dungeonKey)
    local drawn = false
    if info and info.kind == "display" then
        if SetPortraitTextureFromCreatureDisplayID then
            drawn = pcall(SetPortraitTextureFromCreatureDisplayID, tex, info.id) and true or false
        end
        if drawn then
            tex:SetTexCoord(0, 1, 0, 1)
        end
    elseif info and info.kind == "file" then
        tex:SetTexture(info.id)
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        drawn = true
    elseif info and info.kind == "live" then
        drawn = P.ApplyLive(tex, info)
    end
    if drawn then
        tex:Show()
    else
        P.Clear(tex)
    end
    return drawn
end

-- The live portrait: drawn straight from the unit while it is targeted / under the mouse,
-- otherwise copied from the picture cached the last time the boss was seen.
function P.ApplyLive(tex, info)
    if P.seenKey == info.key and P.seenUnit and SetPortraitTexture then
        if pcall(SetPortraitTexture, tex, P.seenUnit) then
            tex:SetTexCoord(0, 1, 0, 1)
            return true
        end
    end
    local snap = info.snap
    if snap and snap.GetTexture then
        local ok, file = pcall(snap.GetTexture, snap)
        if ok and file then
            tex:SetTexture(file)
            tex:SetTexCoord(0, 1, 0, 1)
            return true
        end
    end
    return false
end

-- Asks a hidden model for the display id of the unit so the portrait can be rebuilt without the boss
-- being targeted (and kept across sessions). Quietly does nothing if the client has no such call.
function P.LearnDisplay(pkey, unit)
    if not (CreateFrame and UIParent) then
        return
    end
    local db = Fn.DB()
    if not db or (type(db.portraitDisplays) == "table" and db.portraitDisplays[pkey]) then
        return
    end
    if not P.model then
        local ok, model = pcall(CreateFrame, "PlayerModel", nil, UIParent)
        if not ok or not model then
            P.model = false
            return
        end
        model:SetSize(2, 2)
        model:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -20, -20)
        model:SetAlpha(0)
        model:SetScript("OnModelLoaded", function(self)
            local want = self.wantKey
            if not want or not self.GetDisplayInfo then
                return
            end
            local okInfo, id = pcall(self.GetDisplayInfo, self)
            id = okInfo and tonumber(id) or nil
            local store = Fn.DB()
            if id and id > 0 and store then
                store.portraitDisplays = type(store.portraitDisplays) == "table" and store.portraitDisplays or {}
                store.portraitDisplays[want] = id
                self.wantKey = nil
                Fn.Fire("PORTRAIT", want)
            end
        end)
        P.model = model
    end
    if P.model then
        P.model.wantKey = pkey
        pcall(P.model.SetUnit, P.model, unit)
    end
end

-- Creature id of a unit (UnitCreatureID where the client has it, otherwise read from the GUID).
function P.UnitNpcID(unit)
    if UnitCreatureID then
        local ok, id = pcall(UnitCreatureID, unit)
        id = ok and Fn.Safe(id) or nil
        if tonumber(id) then
            return tonumber(id)
        end
    end
    local guid = Fn.Safe(UnitGUID and UnitGUID(unit))
    if type(guid) == "string" then
        local kind, _, _, _, _, id = strsplit("-", guid)
        if kind == "Creature" or kind == "Vehicle" then
            return tonumber(id)
        end
    end
    return nil
end

-- Called when you target / mouse over something: if it is a boss of the current route that has no
-- picture of its own yet, remember how it looks.
function P.OnUnit(unit)
    local ctx = State.context
    local key = ctx and ctx.key
    if not key or not UnitExists or not UnitExists(unit) then
        return
    end
    local route = MD.GetDefaultRoute(key)
    if not route or not route.stops then
        return
    end
    local npcID = P.UnitNpcID(unit)
    local unitName = P.NormName(Fn.Safe(UnitName and UnitName(unit)))
    if not npcID and not unitName then
        return
    end
    for _, stop in ipairs(route.stops) do
        if NUMBERED_KIND[stop.kind] and stop.kind ~= "waypoint" then
            local same = (npcID and tonumber(stop.npcID) == npcID) or false
            if not same and unitName then
                for _, norm in ipairs(P.Names(stop)) do
                    if norm == unitName then
                        same = true
                        break
                    end
                end
            end
            if same then
                local pkey = P.Key(stop)
                if pkey and not P.Static(stop, key) then
                    local cached = P.live[pkey]
                    if not cached then
                        P.holder = P.holder or CreateFrame("Frame", nil, UIParent)
                        P.holder:SetSize(1, 1)
                        P.holder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -20, -20)
                        P.holder:SetAlpha(0)
                        local snap = P.holder:CreateTexture(nil, "ARTWORK")
                        snap:SetSize(64, 64)
                        snap:SetPoint("CENTER")
                        cached = { kind = "live", key = pkey, snap = snap }
                        P.live[pkey] = cached
                    end
                    if SetPortraitTexture then
                        pcall(SetPortraitTexture, cached.snap, unit)
                    end
                    P.seenKey, P.seenUnit = pkey, unit
                    P.LearnDisplay(pkey, unit)
                    -- Redraw the map / lists, but not on every mouseover tick.
                    local now = GetTime and GetTime() or 0
                    if now - (cached.stamp or -10) > 3 then
                        cached.stamp = now
                        Fn.Fire("PORTRAIT", pkey)
                    end
                end
                return
            end
        end
    end
end

function P.Init()
    if P.frame or not CreateFrame then
        return
    end
    P.frame = CreateFrame("Frame")
    P.frame:RegisterEvent("PLAYER_TARGET_CHANGED")
    P.frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    P.frame:SetScript("OnEvent", function(_, event)
        local unit = (event == "PLAYER_TARGET_CHANGED") and "target" or "mouseover"
        -- The unit token now points at something else, so it can no longer be painted from directly.
        if P.seenUnit == unit then
            P.seenKey, P.seenUnit = nil, nil
        end
        local ok, err = pcall(P.OnUnit, unit)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end)
end

Fn.OnEvent("LOADED", P.Init)
