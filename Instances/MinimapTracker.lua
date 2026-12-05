--[[
    XiusMaps — Smart Landmark & Route-Interpolated Position Tracker (16001-Compliant)
    Replaces restricted GetDistance / UnitDistanceSquared / GetPlayerMapPosition calls
    inside 16001 dungeons and raids with:
      1. Multi-Signal Landmark Snapping:
           - UNIT_TARGET / PLAYER_TARGET_CHANGED / UPDATE_MOUSEOVER_UNIT:
             Matches UnitName/UnitGUID (NPC ID) against Encounters & Anchors to snap immediately.
           - ZONE_CHANGED_INDOORS / ZONE_CHANGED / ZONE_CHANGED_NEW_AREA / MINIMAP_UPDATE_ZOOM:
             Matches GetSubZoneText() / GetMinimapZoneText() against mapped rooms on the floor.
           - BOSS_KILL / ENCOUNTER_END / COMBAT_LOG_EVENT_UNFILTERED (UNIT_DIED / PARTY_KILL):
             Snaps to the defeated boss's exact pin and auto-advances the active route step.
      2. Movement-Timed Interpolation Along the Active Route Leg:
           - Tracks PLAYER_STARTED_MOVING / PLAYER_STOPPED_MOVING and guarded GetUnitSpeed("player")
             (not issecretvalue, defaulting to 7.0 yd/s while moving).
           - Smoothly advances an Estimated Position marker along the active route leg from the
             last confirmed landmark toward the next stop proportional to
             movedSeconds * speedYardsPerSec / segmentLengthYards, clamped at 90% until the next
             landmark event confirms arrival.
]]

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local pcall = pcall
local math_min = math.min
local math_max = math.max
local strsplit = strsplit
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitGUID = UnitGUID
local UnitName = UnitName
local UnitIsDead = UnitIsDead
local GetUnitSpeed = GetUnitSpeed
local GetSubZoneText = GetSubZoneText
local GetMinimapZoneText = GetMinimapZoneText
local CombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo

local Fn = ns.Fn
local Tracker = {
    running = false,
    instanceID = nil,
    lastSubZone = nil,
    lastMode = "none",
    lastFloor = nil,
    lastRoom = nil,
    seenDead = {},
    -- Confirmed landmark anchor (anchorX, anchorY, floorID)
    anchorKey = nil,
    anchorFloor = nil,
    anchorX = nil,
    anchorY = nil,
    anchorLabel = nil,
    anchorSource = nil,
    anchorTime = 0,
    -- Movement-timed interpolation state
    isMoving = false,
    moveTickAt = nil,
    movedSeconds = 0,
    speedYps = 7.0,
    estFloor = nil,
    estX = nil,
    estY = nil,
    estFrac = 0,
    leg = nil,
    acc = 0,
    TICK_INTERVAL = 0.15,
    MAX_INTERP_FRAC = 0.90,
    DEFAULT_SPEED = 7.0,
}

ns.UI = ns.UI or {}
ns.UI.MinimapTracker = Tracker
ns.Locator = Tracker

local driver = CreateFrame("Frame")
driver:Hide()

----------------------------------------------------------------------
-- Secret-Safe Helpers (16001)
----------------------------------------------------------------------

local function SafeString(v)
    v = Fn.Safe(v)
    if type(v) == "string" and v ~= "" then
        return v
    end
    return nil
end

local function SafeMoveSpeed()
    if type(GetUnitSpeed) == "function" then
        local ok, cur, runSpd = pcall(GetUnitSpeed, "player")
        if ok then
            local v = Fn.SafeNum(cur)
            if v and v > 0.5 then
                return v
            end
            local r = Fn.SafeNum(runSpd)
            if r and r > 0.5 then
                return r
            end
        end
    end
    return Tracker.DEFAULT_SPEED
end

local function ExtractNpcID(guid)
    guid = SafeString(guid)
    if not guid then
        return nil
    end
    local kind, _, _, _, _, npcID = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" then
        return tonumber(npcID)
    end
    return nil
end

local function ActiveKey()
    local md = ns.MapData
    local ctx = ns.State and ns.State.context
    local key = ctx and ctx.inInstance and ctx.key or nil
    if not key and md and md.RefreshInstanceContext then
        ctx = md.RefreshInstanceContext()
        key = ctx and ctx.inInstance and ctx.key or nil
    end
    return key, ctx
end

local function InvalidateNavCache()
    if ns.State and ns.State.navCache then
        ns.State.navCache.t = 0
    end
end

----------------------------------------------------------------------
-- Active Route Leg & Movement-Timed Interpolation
----------------------------------------------------------------------

local function RebuildActiveLeg()
    local md = ns.MapData
    local key = Tracker.anchorKey or ActiveKey()
    Tracker.leg = nil
    if not (md and key and Tracker.anchorFloor and Tracker.anchorX and Tracker.anchorY) then
        return
    end
    local _, _, targetStop = md.GetRouteStep and md.GetRouteStep(key)
    if not (targetStop and targetStop.x and targetStop.y and targetStop.floor == Tracker.anchorFloor) then
        return
    end
    if md.GetRouteLegGeometry then
        Tracker.leg = md.GetRouteLegGeometry(key, Tracker.anchorFloor, Tracker.anchorX, Tracker.anchorY, targetStop)
    end
end

local function RecomputeEstimate(fireEvent)
    local md = ns.MapData
    if not (Tracker.anchorKey and Tracker.anchorFloor and Tracker.anchorX and Tracker.anchorY) then
        Tracker.estFloor, Tracker.estX, Tracker.estY, Tracker.estFrac = nil, nil, nil, 0
        Tracker.lastMode = "none"
        return
    end

    local leg = Tracker.leg
    if leg and leg.pts and leg.lengthYards and leg.lengthYards > 0 and Tracker.movedSeconds > 0 and md and md.SamplePolyline then
        local frac = math_min(Tracker.MAX_INTERP_FRAC, (Tracker.movedSeconds * Tracker.speedYps) / leg.lengthYards)
        local ex, ey = md.SamplePolyline(leg.pts, frac)
        if ex and ey then
            Tracker.estFloor = leg.floor
            Tracker.estX = ex
            Tracker.estY = ey
            Tracker.estFrac = frac
            Tracker.lastFloor = leg.floor
            Tracker.lastMode = frac > 0.015 and "estimated" or "landmark"
            InvalidateNavCache()
            if fireEvent and Fn.Fire then
                Fn.Fire("PLAYER_POS", Tracker.anchorKey, Tracker.GetEstimate(Tracker.anchorKey, leg.floor))
            end
            return
        end
    end

    Tracker.estFloor = Tracker.anchorFloor
    Tracker.estX = Tracker.anchorX
    Tracker.estY = Tracker.anchorY
    Tracker.estFrac = 0
    Tracker.lastFloor = Tracker.anchorFloor
    Tracker.lastMode = "landmark"
    InvalidateNavCache()
    if fireEvent and Fn.Fire then
        Fn.Fire("PLAYER_POS", Tracker.anchorKey, Tracker.GetEstimate(Tracker.anchorKey, Tracker.anchorFloor))
    end
end

local function SnapToLandmark(key, floorID, x, y, label, source)
    if not (key and floorID and x and y) then
        return false
    end
    Tracker.anchorKey = key
    Tracker.anchorFloor = floorID
    Tracker.anchorX = x
    Tracker.anchorY = y
    Tracker.anchorLabel = label or "Landmark"
    Tracker.anchorSource = source or "landmark"
    Tracker.anchorTime = GetTime and GetTime() or 0
    Tracker.movedSeconds = 0
    Tracker.estFrac = 0
    if Tracker.isMoving then
        Tracker.moveTickAt = Tracker.anchorTime
    end
    RebuildActiveLeg()
    RecomputeEstimate(true)
    return true
end

local function SnapToEntranceIfUnset(key)
    if Tracker.anchorKey == key and Tracker.anchorX and Tracker.anchorY then
        return
    end
    local md = ns.MapData
    if not (md and key) then
        return
    end
    local route = md.GetActiveRoute and md.GetActiveRoute(key)
    for _, path in ipairs(route and route.paths or {}) do
        if path.kind == "main" and path.floor and path.pts and #path.pts >= 2 then
            SnapToLandmark(key, path.floor, path.pts[1], path.pts[2], "Instance Entrance", "entrance")
            return
        end
    end
    local firstStop = route and route.stops and route.stops[1]
    if firstStop and firstStop.floor and firstStop.x and firstStop.y then
        SnapToLandmark(key, firstStop.floor, firstStop.x, firstStop.y, md.LocText(firstStop, "name") or firstStop.name or "Route Start", "entrance")
    end
end

----------------------------------------------------------------------
-- Multi-Signal Event Handlers
----------------------------------------------------------------------

local function HandleUnitSignal(unit, sourceTag)
    if not Tracker.running or not unit then
        return
    end
    local md = ns.MapData
    if not md then
        return
    end
    local key = ActiveKey()
    if not key then
        return
    end

    local okGuid, guid = pcall(UnitGUID, unit)
    local npcID = okGuid and ExtractNpcID(guid) or nil
    local okName, uname = pcall(UnitName, unit)
    local name = okName and SafeString(uname) or nil
    if not npcID and not name then
        return
    end

    -- First check if this boss/target is already dead -> auto-advance & snap to defeated boss pin
    local okDead, dead = pcall(UnitIsDead, unit)
    dead = okDead and Fn.Safe(dead) or false
    if dead and md.OnBossKill then
        local stampKey = npcID or name
        if not Tracker.seenDead[stampKey] then
            local killed, mKey, _, mStop = md.OnBossKill(nil, name, npcID)
            if killed then
                Tracker.seenDead[stampKey] = true
                if mStop and mStop.floor and mStop.x and mStop.y then
                    SnapToLandmark(mKey, mStop.floor, mStop.x, mStop.y, md.LocText(mStop, "name") or mStop.name, "boss_kill")
                    return
                end
            end
        end
    end

    -- Snap immediately to any mapped encounter/anchor/event matched by target or mouseover
    if md.FindLandmarkForUnit then
        local lm = md.FindLandmarkForUnit(key, name, npcID)
        if lm and lm.floor and lm.x and lm.y then
            SnapToLandmark(lm.key or key, lm.floor, lm.x, lm.y, lm.name, sourceTag or unit)
        end
    end
end

local function HandleBossKillSignal(encID, encName, npcID)
    local md = ns.MapData
    if not (md and md.OnBossKill) then
        return
    end
    local ok, mKey, _, mStop = md.OnBossKill(encID, encName, npcID)
    if ok and mStop and mStop.floor and mStop.x and mStop.y then
        SnapToLandmark(mKey, mStop.floor, mStop.x, mStop.y, md.LocText(mStop, "name") or mStop.name or encName, "boss_kill")
    else
        RebuildActiveLeg()
        RecomputeEstimate(true)
    end
end

local function HandleCombatLog()
    if not Tracker.running or type(CombatLogGetCurrentEventInfo) ~= "function" then
        return
    end
    local ok, _, subevent, _, _, _, _, _, destGUID, destName = pcall(CombatLogGetCurrentEventInfo)
    if not ok then
        return
    end
    subevent = SafeString(subevent)
    if subevent ~= "UNIT_DIED" and subevent ~= "PARTY_KILL" then
        return
    end
    local npcID = ExtractNpcID(destGUID)
    local name = SafeString(destName)
    if not npcID and not name then
        return
    end
    HandleBossKillSignal(nil, name, npcID)
end

local function UpdateRoomLandmark()
    if not Tracker.running then
        return
    end
    local md = ns.MapData
    if not md then
        return
    end
    local key, ctx = ActiveKey()
    if not key then
        return
    end

    local sub = SafeString(GetSubZoneText and GetSubZoneText()) or ""
    local mini = SafeString(GetMinimapZoneText and GetMinimapZoneText()) or ""
    local subSig = sub .. "\0" .. mini
    if subSig ~= Tracker.lastSubZone then
        Tracker.lastSubZone = subSig
        if md.UpdateCurrentRoom then
            Tracker.lastRoom = md.UpdateCurrentRoom(key, sub, mini)
        end
    end

    local room, roomFloor = md.GetCurrentRoom and md.GetCurrentRoom(key)
    if room then
        local targetFloor = (ctx and ctx.floor and md.RoomOnFloor and md.RoomOnFloor(room, ctx.floor)) and ctx.floor or roomFloor
        local ru, rv, rf = md.RoomCenter and md.RoomCenter(room, targetFloor)
        if ru and rv and rf then
            local roomLabel = md.LocText(room, "name") or room.name or sub
            SnapToLandmark(key, rf, ru, rv, roomLabel, "room")
        end
    else
        SnapToEntranceIfUnset(key)
    end

    if md.CheckWaypointProximity then
        if md.CheckWaypointProximity(key) then
            RebuildActiveLeg()
            RecomputeEstimate(true)
        end
    end
end

local function BankMovementTime()
    if not (Tracker.isMoving and Tracker.moveTickAt) then
        return
    end
    local now = GetTime and GetTime() or Tracker.moveTickAt
    local dt = math_max(0, math_min(2.0, now - Tracker.moveTickAt))
    Tracker.moveTickAt = now
    if dt > 0 then
        Tracker.speedYps = SafeMoveSpeed()
        Tracker.movedSeconds = Tracker.movedSeconds + dt
    end
end

driver:SetScript("OnUpdate", function(_, elapsed)
    if not (Tracker.running and Tracker.isMoving) then
        driver:Hide()
        return
    end
    Tracker.acc = Tracker.acc + (elapsed or 0)
    if Tracker.acc < Tracker.TICK_INTERVAL then
        return
    end
    Tracker.acc = 0
    BankMovementTime()
    if not Tracker.leg then
        RebuildActiveLeg()
    end
    RecomputeEstimate(true)
end)

driver:SetScript("OnEvent", function(_, event, arg1, arg2, _, _, arg5, arg6)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        HandleCombatLog()
        return
    end
    if event == "PLAYER_STARTED_MOVING" then
        Tracker.isMoving = true
        Tracker.speedYps = SafeMoveSpeed()
        Tracker.moveTickAt = GetTime and GetTime() or 0
        Tracker.acc = 0
        local key = ActiveKey()
        if key then
            SnapToEntranceIfUnset(key)
        end
        if not Tracker.leg then
            RebuildActiveLeg()
        end
        driver:Show()
        return
    end
    if event == "PLAYER_STOPPED_MOVING" then
        BankMovementTime()
        Tracker.isMoving = false
        Tracker.moveTickAt = nil
        driver:Hide()
        RecomputeEstimate(true)
        return
    end
    if event == "UNIT_TARGET" then
        if arg1 == "player" then
            HandleUnitSignal("target", "target")
        end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" then
        HandleUnitSignal("target", "target")
        return
    end
    if event == "UPDATE_MOUSEOVER_UNIT" then
        HandleUnitSignal("mouseover", "mouseover")
        return
    end
    if event == "NAME_PLATE_UNIT_ADDED" or event == "UNIT_HEALTH" then
        if arg1 then
            HandleUnitSignal(arg1, "unit")
        end
        return
    end
    if event == "BOSS_KILL" then
        local encID = Fn.SafeNum(arg1)
        local encName = SafeString(arg2)
        if encID or encName then
            HandleBossKillSignal(encID, encName, nil)
        end
        return
    end
    if event == "ENCOUNTER_END" then
        local encID = Fn.SafeNum(arg1)
        local encName = SafeString(arg2)
        local success = Fn.Safe(arg5)
        if success == 1 or success == true then
            if encID or encName then
                HandleBossKillSignal(encID, encName, nil)
            end
            local units = arg6 ~= nil and Fn.Safe(arg6) or nil
            if type(units) == "table" then
                for _, st in ipairs(units) do
                    local cid = type(st) == "table" and Fn.SafeNum(st.creatureID) or nil
                    if cid then
                        HandleBossKillSignal(nil, nil, cid)
                    end
                end
            end
        end
        return
    end
    if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA"
        or event == "MINIMAP_UPDATE_ZOOM" or event == "PLAYER_ENTERING_WORLD" then
        Tracker.lastSubZone = nil
        UpdateRoomLandmark()
    end
end)

local function RegisterTrackerEvents()
    -- Never register COMBAT_LOG_EVENT_UNFILTERED on Forever 16001: calling
    -- RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") fires ADDON_ACTION_FORBIDDEN
    -- ("UNKNOWN()") even inside pcall. Boss kills use BOSS_KILL / ENCOUNTER_END.
    pcall(driver.RegisterEvent, driver, "BOSS_KILL")
    pcall(driver.RegisterEvent, driver, "ENCOUNTER_END")
    pcall(driver.RegisterEvent, driver, "UNIT_TARGET")
    pcall(driver.RegisterEvent, driver, "PLAYER_TARGET_CHANGED")
    pcall(driver.RegisterEvent, driver, "UPDATE_MOUSEOVER_UNIT")
    pcall(driver.RegisterEvent, driver, "NAME_PLATE_UNIT_ADDED")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_HEALTH", "target", "mouseover")
    pcall(driver.RegisterEvent, driver, "ZONE_CHANGED")
    pcall(driver.RegisterEvent, driver, "ZONE_CHANGED_INDOORS")
    pcall(driver.RegisterEvent, driver, "ZONE_CHANGED_NEW_AREA")
    pcall(driver.RegisterEvent, driver, "MINIMAP_UPDATE_ZOOM")
    pcall(driver.RegisterEvent, driver, "PLAYER_ENTERING_WORLD")
    pcall(driver.RegisterEvent, driver, "PLAYER_STARTED_MOVING")
    pcall(driver.RegisterEvent, driver, "PLAYER_STOPPED_MOVING")
end

local function UnregisterTrackerEvents()
    driver:UnregisterAllEvents()
end

----------------------------------------------------------------------
-- Public API
----------------------------------------------------------------------

function Tracker.IsRunning()
    return Tracker.running
end

function Tracker.HasCalibration()
    return false
end

function Tracker.IsCalibratedInstance()
    return false
end

function Tracker.OnRouteProgressChanged()
    if not Tracker.running then
        return
    end
    RebuildActiveLeg()
    RecomputeEstimate(false)
end

function Tracker.GetEstimate(key, floor)
    if not (Tracker.running and Tracker.anchorKey and Tracker.estX and Tracker.estY) then
        return nil
    end
    if key and Tracker.anchorKey ~= key then
        return nil
    end
    if floor and Tracker.estFloor and Tracker.estFloor ~= floor then
        return nil
    end
    return {
        mode = Tracker.lastMode,
        u = Tracker.estX,
        v = Tracker.estY,
        floor = Tracker.estFloor,
        anchorX = Tracker.anchorX,
        anchorY = Tracker.anchorY,
        anchorName = Tracker.anchorLabel,
        anchorSource = Tracker.anchorSource,
        targetStop = Tracker.leg and Tracker.leg.target or nil,
        frac = Tracker.estFrac,
        moving = Tracker.isMoving,
        speed = Tracker.speedYps,
    }
end

function Tracker.Start(instanceID)
    if Tracker.running and Tracker.instanceID == instanceID then
        return true
    end
    Tracker.running = true
    Tracker.instanceID = instanceID
    Tracker.lastSubZone = nil
    Tracker.lastMode = "none"
    Tracker.lastFloor = nil
    Tracker.lastRoom = nil
    Tracker.anchorKey = nil
    Tracker.anchorFloor = nil
    Tracker.anchorX = nil
    Tracker.anchorY = nil
    Tracker.anchorLabel = nil
    Tracker.anchorSource = nil
    Tracker.isMoving = false
    Tracker.moveTickAt = nil
    Tracker.movedSeconds = 0
    Tracker.speedYps = Tracker.DEFAULT_SPEED
    Tracker.estFloor = nil
    Tracker.estX = nil
    Tracker.estY = nil
    Tracker.estFrac = 0
    Tracker.leg = nil
    Tracker.acc = 0
    for k in pairs(Tracker.seenDead) do
        Tracker.seenDead[k] = nil
    end
    RegisterTrackerEvents()
    driver:Hide()
    UpdateRoomLandmark()
    return true
end

function Tracker.Stop()
    if not Tracker.running then
        return
    end
    Tracker.running = false
    Tracker.instanceID = nil
    Tracker.lastSubZone = nil
    Tracker.lastMode = "none"
    Tracker.lastFloor = nil
    Tracker.lastRoom = nil
    Tracker.anchorKey = nil
    Tracker.anchorFloor = nil
    Tracker.anchorX = nil
    Tracker.anchorY = nil
    Tracker.anchorLabel = nil
    Tracker.anchorSource = nil
    Tracker.isMoving = false
    Tracker.moveTickAt = nil
    Tracker.movedSeconds = 0
    Tracker.estFloor = nil
    Tracker.estX = nil
    Tracker.estY = nil
    Tracker.estFrac = 0
    Tracker.leg = nil
    UnregisterTrackerEvents()
    driver:Hide()
end

function Tracker.Ensure()
    if not Fn or not Fn.IsDungeonOrRaid then
        return false
    end
    local now = GetTime and GetTime() or 0
    if Tracker._ensureAt and (now - Tracker._ensureAt) < 0.4 and Tracker.running then
        return true
    end
    Tracker._ensureAt = now
    local inInstance, instanceType, instanceID = Fn.CurrentInstance()
    if not inInstance or (instanceType ~= "party" and instanceType ~= "raid" and instanceType ~= "scenario") then
        Tracker.Stop()
        return false
    end
    return Tracker.Start(instanceID)
end

-- Legacy signature retained so callers never error.
function Tracker.Get()
    return nil
end

function Tracker.GetState()
    return {
        running = Tracker.running,
        mode = Tracker.lastMode,
        floor = Tracker.estFloor or Tracker.lastFloor,
        u = Tracker.estX,
        v = Tracker.estY,
        room = Tracker.lastRoom,
        anchorName = Tracker.anchorLabel,
        anchorSource = Tracker.anchorSource,
        frac = Tracker.estFrac,
        moving = Tracker.isMoving,
    }
end

function Tracker.Stats()
    return {
        running = Tracker.running,
        mode = Tracker.lastMode,
        floor = Tracker.estFloor or Tracker.lastFloor,
    }
end
