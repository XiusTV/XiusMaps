--[[
    Xius Maps — Instances Module Core
    Unified dungeon/raid route engine, boss pins, loot bridge, room registry,
    and 16001-compliant progression tracker consolidated inside XiusMaps (ns.Inst).
    Target: World of Warcraft: Forever 16001.
]]

local addonName, _root = ...
_root.Inst = _root.Inst or {}
local ns = _root.Inst

if type(_G.XiusCore) ~= "table" then
    ns.disabled = true
    return
end

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local select = select
local pcall = pcall
local next = next
local wipe = wipe
local CreateFrame = CreateFrame
local GetTime = GetTime
local IsInInstance = IsInInstance
local GetInstanceInfo = GetInstanceInfo
local UnitLevel = UnitLevel
local C_Map = C_Map
local C_Timer = C_Timer
local DEFAULT_CHAT_FRAME = DEFAULT_CHAT_FRAME

ns.State = ns.State or {}
ns.UI = ns.UI or {}
ns.Data = ns.Data or {}
ns.Fn = ns.Fn or {}
ns.State.isHandlingMapKey = false
ns.State.forceWorldMap = false

-- Populated by Data/*.lua tables using the shared ns.Inst namespace.
ns.Dungeons = ns.Dungeons or {}
ns.Floors = ns.Floors or {}
ns.Rooms = ns.Rooms or {}
ns.Encounters = ns.Encounters or {}
ns.DefaultRoutes = ns.DefaultRoutes or {}
ns.Entrances = ns.Entrances or {}
ns.WingPortals = ns.WingPortals or {}

ns.ADDON = addonName
ns.ADDON_PATH = "Interface\\AddOns\\XiusMaps\\Instances\\"
ns.TILE_PATH = ns.ADDON_PATH .. "tiles\\"
ns.MEDIA_PATH = ns.ADDON_PATH .. "media\\"
-- Classic dungeon map atlas is 1024x1024; pins/routes use the top-left crop only.
ns.MAP_W = 1002
ns.MAP_H = 668
ns.MAP_TEX_RIGHT = 1002 / 1024
ns.MAP_TEX_BOTTOM = 668 / 1024

local State = ns.State
local Fn = ns.Fn

local GOLD = "|cffffd100"
local CYAN = "|cff38bdf8"
local RESET = "|r"

ns.DEFAULTS = {
    enabled = true,
    autoAdvance = true,
    showRouteLines = true,
    autoOpenMap = false,
    openOnMapKey = true,
    approachYards = 18,
    active = {},
    progress = {},
    defeated = {},
    -- Player-made routes: customRoutes[instanceKey][floor] = { stop, ... }
    customRoutes = {},
    -- routeSource[instanceKey] = "custom" (absent = default route)
    routeSource = {},
}

-- Merge defaults without clobbering existing SavedVariables (nil-only fill).
local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then
                target[k] = {}
                ApplyDefaults(target[k], v)
            else
                target[k] = v
            end
        elseif type(v) == "table" and type(target[k]) == "table" then
            ApplyDefaults(target[k], v)
        end
    end
end

----------------------------------------------------------------------
-- Secret-value / restricted-API guards (16001 Midnight rules)
----------------------------------------------------------------------

function Fn.SecretService()
    if State.secrets == nil then
        local core = _G.XiusCore
        if core and core.UseService then
            State.secrets = core:UseService("SecretValue") or false
        else
            State.secrets = false
        end
    end
    if State.secrets then
        return State.secrets
    end
end

function Fn.Safe(value)
    if value == nil then
        return nil
    end
    local svc = Fn.SecretService()
    if svc and svc.IsSecret and svc:IsSecret(value) then
        return nil
    end
    -- Fallback when XiusCore / SecretValue is unavailable.
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then
            return nil
        end
    end
    if issecrettable then
        local ok, secret = pcall(issecrettable, value)
        if ok and secret then
            return nil
        end
    end
    if canaccessvalue then
        local ok, allowed = pcall(canaccessvalue, value)
        if not ok or not allowed then
            return nil
        end
    end
    return value
end

function Fn.SafeNum(value, fallback)
    local v = Fn.Safe(value)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
        return fallback
    end
    return v
end

function Fn.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Maps]|r " .. tostring(msg))
end

function ns.OpenOptions()
    if _root and _root.OpenOptions then
        _root.OpenOptions("dungeons")
        return
    end
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if Lib and Lib.Open then
        pcall(Lib.Open, Lib, "Maps", "dungeons")
    end
end

function Fn.DB()
    return State.db
end

function Fn.On(db, key)
    return db[key] ~= false
end

----------------------------------------------------------------------
-- Instance / map helpers (thin wrappers used everywhere)
----------------------------------------------------------------------

function Fn.CurrentInstance()
    local inInstance, instanceType = IsInInstance()
    inInstance = Fn.Safe(inInstance)
    instanceType = Fn.Safe(instanceType)
    local instanceID = Fn.Safe(select(8, GetInstanceInfo()))
    return inInstance and true or false, instanceType, instanceID
end

function Fn.IsDungeonOrRaid()
    local inInstance, instanceType = Fn.CurrentInstance()
    if not inInstance then
        return false
    end
    return instanceType == "party" or instanceType == "raid" or instanceType == "scenario"
end

-- True when Forever has a party/raid instance and we ship route/map data for its instanceID.
function Fn.HasInstanceMapData()
    local inInstance, instanceType, instanceID = Fn.CurrentInstance()
    if not inInstance then
        return false
    end
    if instanceType ~= "party" and instanceType ~= "raid" then
        return false
    end
    if not instanceID or not ns.MapData or not ns.MapData.GetDungeonsForInstance then
        return false
    end
    local list = ns.MapData.GetDungeonsForInstance(instanceID)
    return list and #list > 0
end

-- Allow the next World Map open to bypass the M-key intercept (Shift+M / World Map button).
function Fn.AllowNextWorldMap()
    State.forceWorldMap = true
end

function Fn.ConsumeForceWorldMap()
    if State.forceWorldMap then
        State.forceWorldMap = nil
        return true
    end
    return false
end

function Fn.ShouldReplaceWorldMapKey()
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    local db = Fn.DB()
    if not db or not Fn.On(db, "enabled") or not Fn.On(db, "openOnMapKey") then
        return false
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        return false
    end
    if State.forceWorldMap then
        return false
    end
    return Fn.HasInstanceMapData()
end

function Fn.OpenBlizzardWorldMap()
    if InCombatLockdown and InCombatLockdown() then
        Fn.Print("Leave combat to open the Blizzard World Map.")
        return false
    end
    Fn.AllowNextWorldMap()
    local wmf = _G.WorldMapFrame
    if wmf and ShowUIPanel then
        pcall(ShowUIPanel, wmf)
        if wmf:IsShown() then
            return true
        end
    end
    if ToggleWorldMap then
        pcall(ToggleWorldMap)
        return true
    end
    return false
end

----------------------------------------------------------------------
-- Combat gate: window resize / collapse work waits until combat ends.
-- Uses XiusCore's CombatGate service; a tiny built-in fallback keeps
-- things working if the service is unavailable.
----------------------------------------------------------------------

function Fn.CombatGate()
    if State.gate == nil then
        local core = _G.XiusCore
        if type(core) == "table" and type(core.UseService) == "function" then
            State.gate = core:UseService("CombatGate") or false
        end
    end
    return State.gate or nil
end

function Fn.InCombat()
    local gate = Fn.CombatGate()
    if gate and gate.InCombat then
        local ok, result = pcall(gate.InCombat, gate)
        if ok then
            return result and true or false
        end
    end
    if InCombatLockdown then
        return InCombatLockdown() and true or false
    end
    return false
end

-- Runs fn now when out of combat, otherwise once combat ends.
-- A repeated key replaces the queued function (so rapid clicks collapse into one update).
function Fn.RunOutOfCombat(key, fn)
    if type(fn) ~= "function" then
        return false
    end
    local function guarded()
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end
    local gate = Fn.CombatGate()
    if gate and gate.Defer then
        return gate:Defer(key, guarded) and true or false
    end
    if not Fn.InCombat() then
        guarded()
        return true
    end
    local q = State.deferred
    if not q then
        q = { order = {}, map = {}, frame = CreateFrame("Frame") }
        q.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        q.frame:SetScript("OnEvent", function()
            local order, map = q.order, q.map
            q.order, q.map = {}, {}
            for i = 1, #order do
                local queued = map[order[i]]
                if queued then
                    queued()
                end
            end
        end)
        State.deferred = q
    end
    if q.map[key] == nil then
        q.order[#q.order + 1] = key
    end
    q.map[key] = guarded
    return true
end

function Fn.PlayerLevel()
    local level = Fn.Safe(UnitLevel("player"))
    return type(level) == "number" and level or nil
end

-- Guarded 16001-compliant map position via C_Map.GetPlayerMapPosition (or legacy GetPlayerMapPosition).
-- Always verifies px and py are non-nil, finite numbers, not issecretvalue(), and not (0, 0).
function Fn.GetPlayerMapPosition(mapID)
    if mapID and C_Map and C_Map.GetPlayerMapPosition then
        local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        pos = ok and Fn.Safe(pos) or nil
        if type(pos) == "table" then
            local x, y
            if pos.GetXY then
                local ok2, gx, gy = pcall(pos.GetXY, pos)
                if ok2 then
                    x, y = Fn.SafeNum(gx), Fn.SafeNum(gy)
                end
            end
            if not x or not y then
                x, y = Fn.SafeNum(pos.x), Fn.SafeNum(pos.y)
            end
            if x and y and not (x == 0 and y == 0) then
                return x, y
            end
        end
    end
    if not (C_Map and C_Map.GetPlayerMapPosition) and type(_G.GetPlayerMapPosition) == "function" then
        local ok, gx, gy = pcall(_G.GetPlayerMapPosition, "player")
        if ok then
            local x, y = Fn.SafeNum(gx), Fn.SafeNum(gy)
            if x and y and not (x == 0 and y == 0) then
                return x, y
            end
        end
    end
    return nil
end

-- World yards derived exclusively from guarded map coordinates (never calls restricted UnitPosition).
function Fn.GetPlayerWorldPositionRaw()
    local mapID = Fn.BestMapForPlayer and Fn.BestMapForPlayer() or nil
    if not mapID then
        return nil
    end
    local u, v = Fn.GetPlayerMapPosition(mapID)
    if not u or not v then
        return nil
    end
    local md = ns.MapData
    local wx, wy = md and md.FloorToWorld and md.FloorToWorld(mapID, u, v) or nil
    if type(wx) == "number" and type(wy) == "number" then
        local _, _, iid = Fn.CurrentInstance()
        return wx, wy, iid
    end
    return nil
end

function Fn.GetPlayerWorldPosition()
    local x, y, iid = Fn.GetPlayerWorldPositionRaw()
    if x and y then
        return x, y, iid, "cmap"
    end
    return nil
end

-- Optional world yards helper for a normalized map point via C_Map.
function Fn.GetWorldPosFromMapPos(mapID, u, v)
    if not mapID or not C_Map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then
        return nil
    end
    if type(u) ~= "number" or type(v) ~= "number" then
        return nil
    end
    local ok, _, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(u, v))
    pos = ok and Fn.Safe(pos) or nil
    if type(pos) ~= "table" then
        return nil
    end
    if pos.GetXY then
        local ok2, px, py = pcall(pos.GetXY, pos)
        if ok2 then
            px, py = Fn.SafeNum(px), Fn.SafeNum(py)
            if px and py then
                return px, py
            end
        end
    end
    local px, py = Fn.SafeNum(pos.x), Fn.SafeNum(pos.y)
    if px and py then
        return px, py
    end
    return nil
end

function Fn.BestMapForPlayer()
    if not C_Map or not C_Map.GetBestMapForUnit then
        return nil
    end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok then
        return nil
    end
    return Fn.Safe(mapID)
end

----------------------------------------------------------------------
-- Init / events
----------------------------------------------------------------------

local listeners = {}

function Fn.OnEvent(event, fn)
    listeners[event] = listeners[event] or {}
    listeners[event][#listeners[event] + 1] = fn
end

function Fn.Fire(event, ...)
    local list = listeners[event]
    if not list then
        return
    end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end
end

local function DeepCopy(src)
    if type(src) ~= "table" then
        return src
    end
    local out = {}
    for k, v in pairs(src) do
        out[k] = DeepCopy(v)
    end
    return out
end

local function InitDB()
    if type(XiusMapsDB) ~= "table" then
        XiusMapsDB = {}
    end
    if type(XiusMapsDB.instances) ~= "table" then
        XiusMapsDB.instances = {}
    end
    local idb = XiusMapsDB.instances
    -- Seamless one-time migration from legacy XiusInstancesDB into XiusMapsDB.instances.
    if type(XiusInstancesDB) == "table" and next(XiusInstancesDB) ~= nil and not idb._migratedFromXiusInstancesDB then
        for k, v in pairs(XiusInstancesDB) do
            if idb[k] == nil then
                idb[k] = DeepCopy(v)
            end
        end
        idb._migratedFromXiusInstancesDB = true
    end
    ApplyDefaults(idb, ns.DEFAULTS)
    -- Drop corrupt full-screen map window sizes from earlier builds.
    local mp = idb.mapPoint
    if type(mp) == "table" and (tonumber(mp.w) or 0) > 1000 then
        idb.mapPoint = nil
    end
    -- Saved window size must be two sane numbers; anything else falls back to the default size.
    local ms = idb.mapSize
    if ms ~= nil and not (type(ms) == "table" and tonumber(ms.w) and tonumber(ms.h)) then
        idb.mapSize = nil
    end
    if type(idb.drawerCollapsed) ~= "boolean" then
        idb.drawerCollapsed = false
    end
    State.db = idb
    ns.db = State.db
end

function ns.ResetDefaults()
    if type(XiusMapsDB) ~= "table" then
        XiusMapsDB = {}
    end
    local idb = type(XiusMapsDB.instances) == "table" and XiusMapsDB.instances or {}
    local keepRoutes = idb.customRoutes
    local keepSource = idb.routeSource
    local keepMigrated = idb._migratedFromXiusInstancesDB
    wipe(idb)
    ApplyDefaults(idb, ns.DEFAULTS)
    if type(keepRoutes) == "table" then
        idb.customRoutes = keepRoutes
    end
    if type(keepSource) == "table" then
        idb.routeSource = keepSource
    end
    if keepMigrated then
        idb._migratedFromXiusInstancesDB = true
    end
    XiusMapsDB.instances = idb
    State.db = idb
    ns.db = idb
    if ns.UI and ns.UI.DungeonMap and ns.UI.DungeonMap.ResetWindow then
        ns.UI.DungeonMap.ResetWindow()
    end
    if ns.UI and ns.UI.DungeonMap and ns.UI.DungeonMap.frame and ns.UI.DungeonMap.frame:IsShown() and ns.UI.DungeonMap.Refresh then
        ns.UI.DungeonMap:Refresh()
    end
end

local function OnZoneChanged()
    State.navCache = nil
    State.lastEnsure = nil
    if ns.MapData and ns.MapData.RefreshInstanceContext then
        ns.MapData.RefreshInstanceContext()
    end
    Fn.Fire("ZONE")
    local inDungeon = Fn.IsDungeonOrRaid()
    local tracker = ns.UI and ns.UI.MinimapTracker
    if inDungeon then
        if tracker and tracker.Ensure then
            tracker.Ensure()
        end
        -- Auto-open once per visit (not on every sub-zone change), a moment after the loading screen so
        -- the World Map is ready; if it could not open (combat, map not ready) the next event tries again.
        local _, _, instanceID = Fn.CurrentInstance()
        local visit = tostring(instanceID or "?")
        if State.db and State.db.autoOpenMap and State.autoOpenedFor ~= visit then
            State.autoOpenedFor = visit
            C_Timer.After(1, function()
                if not Fn.IsDungeonOrRaid() then
                    return
                end
                local wm = _root and _root.WorldMap
                if wm and wm.DungeonViewShown and wm.DungeonViewShown() then
                    return
                end
                if not ns:ShowMap() then
                    State.autoOpenedFor = nil
                end
            end)
        end
    else
        State.autoOpenedFor = nil
        if tracker and tracker.Stop then
            tracker.Stop()
        end
    end
end

-- ZoneBus covers PLAYER_ENTERING_WORLD + ZONE_CHANGED_NEW_AREA.
local function WireCoreServices()
    if State.coreWired then
        return
    end
    local core = _G.XiusCore
    if type(core) ~= "table" or type(core.UseService) ~= "function" then
        return
    end
    State.coreWired = true
    State.secrets = core:UseService("SecretValue") or false
    State.zone = core:UseService("ZoneBus") or false
    if core.RegisterCallback and core.Callback and core.Callback.Zone then
        core:RegisterCallback(core.Callback.Zone, "XiusMapsInstances", function()
            OnZoneChanged()
        end)
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
-- Fine-grained subzone moves (ZoneBus only coalesces PEW + NEW_AREA).
boot:RegisterEvent("ZONE_CHANGED")
boot:RegisterEvent("ZONE_CHANGED_INDOORS")
boot:RegisterEvent("BOSS_KILL")
boot:RegisterEvent("ENCOUNTER_END")

boot:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        InitDB()
        if ns.MapData and ns.MapData.BuildIndex then
            ns.MapData.BuildIndex()
        end
        WireCoreServices()
        State.loaded = true
        Fn.Fire("LOADED")
        return
    end

    if not State.loaded then
        return
    end

    if event == "PLAYER_LOGIN" then
        WireCoreServices()
        if not State.coreWired then
            boot:RegisterEvent("PLAYER_ENTERING_WORLD")
            boot:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        end
        OnZoneChanged()
        return
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        OnZoneChanged()
        return
    end

    if event == "BOSS_KILL" then
        local encounterID = Fn.SafeNum(arg1)
        local name = Fn.Safe(arg2)
        if type(name) ~= "string" then name = nil end
        if ns.MapData and ns.MapData.OnBossKill then
            ns.MapData.OnBossKill(encounterID, name, nil)
        end
        Fn.Fire("BOSS_KILL", encounterID, name)
        return
    end

    if event == "ENCOUNTER_END" then
        local encounterID = Fn.SafeNum(arg1)
        local encounterName = Fn.Safe(arg2)
        if type(encounterName) ~= "string" then encounterName = nil end
        local success = Fn.Safe(arg5)
        if success == 1 or success == true then
            if ns.MapData and ns.MapData.OnBossKill then
                ns.MapData.OnBossKill(encounterID, encounterName, nil)
            end
            Fn.Fire("BOSS_KILL", encounterID, encounterName)
        end
    end
end)

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------

local function SlashHandler(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$") or ""
    if msg == "options" or msg == "config" or msg == "settings" then
        if ns.OpenOptions then
            ns.OpenOptions()
        else
            Fn.Print("Open Xius Core and choose Instances.")
        end
        return
    end
    local resetArg = msg:match("^reset%s*(.-)$")
    if resetArg then
        local doProgress = (resetArg == "" or resetArg == "all" or resetArg == "progress" or resetArg == "route")
        local doWindow = (resetArg == "" or resetArg == "all" or resetArg == "window" or resetArg == "size")
        if not doProgress and not doWindow then
            Fn.Print("Use /xinst reset, /xinst reset window, or /xinst reset progress")
            return
        end
        if doProgress then
            if ns.MapData and ns.MapData.ResetProgress then
                ns.MapData.ResetProgress()
            end
            Fn.Print("Route progress reset.")
        end
        if doWindow then
            local map = ns.UI and ns.UI.DungeonMap
            if map and map.ResetWindow then
                map.ResetWindow()
            elseif State.db then
                State.db.mapPoint = nil
                State.db.mapSize = nil
                State.db.drawerCollapsed = false
            end
            Fn.Print("Map window size and position reset.")
        end
        return
    end
    if msg == "pin" or msg == "calibrate" or msg == "pinmode" then
        local wm = _root and _root.WorldMap
        if wm and wm.ToggleBossPlacer then
            wm:ToggleBossPlacer()
        else
            Fn.Print("Open a dungeon map in WorldMapFrame first, then run /xmap bosses.")
        end
        return
    end
    if msg == "help" then
        Fn.Print("/xinst — open World Map directly to the current or selected instance map")
        Fn.Print("/xinst reset — reset route progress")
        Fn.Print("/xinst reset progress — only reset route progress")
        Fn.Print("Route tab on the World Map — build, edit, export and import your own custom route")
        Fn.Print("/xinst options — open settings")
        return
    end
    if msg ~= "" then
        if ns:RenderDungeonMap(msg) then
            return
        end
    end
    ns:ToggleMap()
end

SLASH_XIUSINSTANCES1 = "/xinst"
-- Legacy aliases stay bound silently so old macros keep working.
SLASH_XIUSINSTANCES2 = "/xi"
SLASH_XIUSINSTANCES3 = "/xiusinstances"
SlashCmdList.XIUSINSTANCES = SlashHandler

-- Alias helpers expected by Instances\Data\*.lua tables.
ns.Safe = Fn.Safe
ns.LocText = function(entry, field)
    if ns.MapData and ns.MapData.LocText then
        return ns.MapData.LocText(entry, field)
    end
    return entry and entry[field]
end

----------------------------------------------------------------------
-- Public API for slash commands and unified WorldMapFrame integration.
-- Prefer colon calls: XiusInstances:ToggleMap() / XiusInstances:ShowMap()
----------------------------------------------------------------------

local function UnifiedMod()
    return _root and _root.WorldMap
end

local function MapAPI()
    return ns.UI and ns.UI.DungeonMap
end

function ns:ShowMap(keyOrName, floorArg)
    local wm = UnifiedMod()
    if wm and wm.OpenInstanceByKey then
        return wm.OpenInstanceByKey(keyOrName, floorArg)
    end
    return false
end

function ns:HideMap()
    local wm = UnifiedMod()
    if wm and wm.DungeonViewShown and wm.DungeonViewShown() and wm.CloseDungeonView then
        wm.CloseDungeonView()
        return true
    end
    return false
end

function ns:ToggleMap(keyOrName)
    local wm = UnifiedMod()
    if wm and wm.ToggleUnifiedInstanceMap then
        return wm.ToggleUnifiedInstanceMap(keyOrName)
    end
    return false
end

function ns:IsMapShown()
    local wm = UnifiedMod()
    if wm and wm.DungeonViewShown then
        return wm.DungeonViewShown() and true or false
    end
    return false
end

function ns:RenderDungeonMap(key, floor)
    local wm = UnifiedMod()
    if wm and wm.OpenInstanceByKey then
        return wm.OpenInstanceByKey(key, floor)
    end
    return false
end

function ns:OpenWorldMap()
    return Fn.OpenBlizzardWorldMap()
end

-- Global fallbacks kept for older Core hooks.
_G.XiusInstances_ToggleMap = function()
    return ns:ToggleMap()
end
_G.XiusInstances_ShowMap = function()
    return ns:ShowMap()
end

_G.XiusInstances = ns
