--[[
    Xius Maps — Options (XiusCore Integration)
    World, dungeon, flight, and GPS settings live on the Xius Core Maps page,
    each in its own sub-tab.
]]

local addonName, ns = ...

local pcall = pcall
local pairs = pairs
local type = type
local CreateFrame = CreateFrame
local math_floor = math.floor
local tonumber = tonumber

local Options = ns.Options

local SUB_TABS = {
    { id = "world", text = "World Map" },
    { id = "dungeon", text = "Dungeon Maps" },
    { id = "flight", text = "Flight Map" },
    { id = "gps", text = "GPS" },
}

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function CoreLoaded()
    if _G.XiusCore and _G.XiusCore.isCore then
        return true
    end
    if SettingsLib() then
        return true
    end
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusCore")
        if ok and loaded then
            return true
        end
    end
    return false
end

local function ApplyFlight()
    ns.ApplyFlightSettings()
end

local function BuildWorld(api, w)
    api:AddSection("World Map")
    api:AddDropdown("Map style", {
        { value = "satellite", text = "Satellite mode" },
        { value = "classic", text = "Blizzard classic map" },
    }, function()
        return (w.enabled ~= false) and "satellite" or "classic"
    end, function(v)
        w.enabled = v ~= "classic"
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Square Minimap", function()
        local sm = _G.XiusCore and _G.XiusCore.SquareMinimap
        if sm and type(sm.IsEnabled) == "function" then
            return sm.IsEnabled()
        end
        return (type(_G.XiusCoreDB) == "table" and type(_G.XiusCoreDB.qol) == "table" and _G.XiusCoreDB.qol.squareMinimap == true) and true or false
    end, function(v)
        local sm = _G.XiusCore and _G.XiusCore.SquareMinimap
        if sm and type(sm.SetEnabled) == "function" then
            sm.SetEnabled(v and true or false)
        elseif type(_G.XiusCoreDB) == "table" then
            _G.XiusCoreDB.qol = _G.XiusCoreDB.qol or {}
            _G.XiusCoreDB.qol.squareMinimap = v and true or false
        end
    end, "Replaces the round minimap mask and ring with a crisp square border matching the active UI Style, and reports SQUARE to minimap button addons.")
    api:AddCheckbox("Flight points", function() return w.showFlights ~= false end, function(v)
        w.showFlights = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Flight lines", function() return w.showFlightPaths ~= false end, function(v)
        w.showFlightPaths = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Boats & zeppelins", function() return w.showTransit ~= false end, function(v)
        w.showTransit = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Always show boat & zeppelin lines", function() return w.showTransitPaths and true or false end, function(v)
        w.showTransitPaths = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Dungeon & raid entrances", function() return w.showPortals ~= false end, function(v)
        w.showPortals = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Town services", function() return w.showTowns ~= false end, function(v)
        w.showTowns = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Cave interior overlays", function() return w.showCaves ~= false end, function(v)
        w.showCaves = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Reveal unexplored map (no fog)", function() return w.revealFog ~= false end, function(v)
        w.revealFog = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Unexplored discovery pins", function() return w.showExplorePins == true end, function(v)
        w.showExplorePins = v and true or false
        ns.ApplyWorldSettings()
    end)
    api:AddCheckbox("Use Classic Quest Log (decoupled)", function() return w.classicQuestLog == true end, function(v)
        w.classicQuestLog = v and true or false
        ns.ApplyWorldSettings()
    end, "Open a standalone Classic two-pane Quest Log window with L instead of attaching the Quest Log to the World Map. Applies immediately out of combat.")
    api:AddSection("Rares & Treasures")
    api:AddCheckbox("Rare NPCs", function() return w.showRares ~= false end, function(v)
        w.showRares = v and true or false
        if ns.WorldMap then ns.WorldMap.pinsDirty = true end
        ns.ApplyWorldSettings()
    end, "Show WoW Forever rare NPC spawn badges with loot and respawn tooltips on zone maps.")
    api:AddCheckbox("Treasures & containers", function() return w.showTreasures ~= false end, function(v)
        w.showTreasures = v and true or false
        if ns.WorldMap then ns.WorldMap.pinsDirty = true end
        ns.ApplyWorldSettings()
    end, "Show treasure chest and collectible spawn badges on zone maps.")
    api:AddCheckbox("Events", function() return w.showEvents ~= false end, function(v)
        w.showEvents = v and true or false
        if ns.WorldMap then ns.WorldMap.pinsDirty = true end
        ns.ApplyWorldSettings()
    end, "Show world event spawn badges on zone maps when available.")
    api:AddCheckbox("Nearby rare alerts", function() return w.rareAlerts ~= false end, function(v)
        w.rareAlerts = v and true or false
    end, "Show a compact alert toast and sound when a tracked rare NPC or treasure is detected nearby.")
    api:AddDropdown("Rare & treasure pin size", {
        { value = 0.8, text = "80%" },
        { value = 1.0, text = "100%" },
        { value = 1.25, text = "125%" },
        { value = 1.5, text = "150%" },
    }, function()
        return w.rarePinScale or 1.0
    end, function(v)
        w.rarePinScale = tonumber(v) or 1.0
        if ns.WorldMap then ns.WorldMap.pinsDirty = true end
        ns.ApplyWorldSettings()
    end)
    api:AddSection("Shops & Trainers")
    api:AddCheckbox("Shops, trainers, and vendors", function() return w.showServices ~= false end, function(v)
        w.showServices = v and true or false
        if not v and ns.WorldMap then
            ns.WorldMap.serviceMark = nil
        end
        ns.ApplyWorldSettings()
    end)
    local groupChoices = {
        { value = "zone", text = "By zone" },
        { value = "type", text = "By type" },
        { value = "typezone", text = "By type, then zone" },
        { value = "zonetype", text = "By zone, then type" },
    }
    api:AddDropdown("Shop list", groupChoices, function()
        return w.shopGroup or "typezone"
    end, function(v)
        w.shopGroup = v or "typezone"
        if ns.WorldMap and ns.WorldMap.RefreshQuestPane then
            ns.WorldMap.RefreshQuestPane()
        end
    end)
    api:AddDropdown("Trainer list", groupChoices, function()
        return w.trainerGroup or "typezone"
    end, function(v)
        w.trainerGroup = v or "typezone"
        if ns.WorldMap and ns.WorldMap.RefreshQuestPane then
            ns.WorldMap.RefreshQuestPane()
        end
    end)
    api:AddSection("Actions")
    api:AddButtonGroup({
        { text = "Reset Map Size", width = 120, onClick = function()
            if ns.WorldMap and ns.WorldMap.ResetWindowSize then ns.WorldMap.ResetWindowSize() end
        end },
    })
end

local function BuildDungeon(api, d)
    api:AddSection("Dungeon Maps")
    api:AddCheckbox("Enable Dungeon Maps", function() return d.enabled ~= false end, function(v)
        d.enabled = v and true or false
        ns.ApplyDungeonSettings()
    end)
    api:AddCheckbox("Show boss pins", function() return d.showBosses ~= false end, function(v)
        d.showBosses = v and true or false
        ns.ApplyDungeonSettings()
    end)
    api:AddCheckbox("Show corridor routes", function() return d.showRoutes ~= false end, function(v)
        d.showRoutes = v and true or false
        ns.ApplyDungeonSettings()
    end)
    api:AddSection("Actions")
    api:AddButtonGroup({
        { text = "Open Dungeon Map", width = 135, onClick = function()
            if ns.Dungeon and ns.Dungeon.Toggle then ns.Dungeon.Toggle() end
        end },
    })
end

local function BuildFlight(api, f)
    api:AddSection("Flight Map")
    api:AddCheckbox("Enable Flight Map", function() return f.enabled ~= false end, function(v)
        f.enabled = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("Sea", {
        { value = "painted", text = "Painted" },
        { value = "parchment", text = "Parchment" },
    }, function()
        return f.seaStyle == "parchment" and "parchment" or "painted"
    end, function(v)
        f.seaStyle = (v == "parchment") and "parchment" or "painted"
        ApplyFlight()
    end)
    api:AddCheckbox("Sea decorations", function() return f.showSeaDecor == true end, function(v)
        f.showSeaDecor = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Flight point names", function() return f.showLabels ~= false end, function(v)
        f.showLabels = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Flight routes", function() return f.showRoutes ~= false end, function(v)
        f.showRoutes = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Boats, zeppelins, and tram", function() return f.showTransit ~= false end, function(v)
        f.showTransit = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Quest markers", function() return f.showQuests ~= false end, function(v)
        f.showQuests = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Shops and trainers", function() return f.showNPCs == true end, function(v)
        f.showNPCs = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Dungeon & raid entrances", function() return f.showDungeons ~= false end, function(v)
        f.showDungeons = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Unknown flight points", function() return f.showUnknownNodes ~= false end, function(v)
        f.showUnknownNodes = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("In-flight timer", function() return f.showFlightTimer ~= false end, function(v)
        f.showFlightTimer = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Flash taskbar before landing", function() return f.flightFlash ~= false end, function(v)
        f.flightFlash = v and true or false
    end)
    api:AddCheckbox("Player arrow", function() return f.showPlayerArrow ~= false end, function(v)
        f.showPlayerArrow = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("Player arrow size", {
        { value = 1, text = "100%" },
        { value = 1.5, text = "150%" },
        { value = 2, text = "200%" },
        { value = 2.5, text = "250%" },
        { value = 3, text = "300%" },
    }, function()
        return f.playerArrowScale or 1
    end, function(v)
        f.playerArrowScale = tonumber(v) or 1
        ApplyFlight()
    end)
    api:AddCheckbox("Coordinates", function() return f.showCoords ~= false end, function(v)
        f.showCoords = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Follow player", function() return f.followPlayer == true end, function(v)
        f.followPlayer = v and true or false
        if ns.State then
            ns.State.followUnit = f.followPlayer and "player" or nil
        end
        ApplyFlight()
    end)
    api:AddCheckbox("Click the arrow or a group member to follow", function() return f.followOnClick ~= false end, function(v)
        f.followOnClick = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Open centered on you", function() return f.openOnPlayer == true end, function(v)
        f.openOnPlayer = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Place names", function() return f.showPlaceNames ~= false end, function(v)
        f.showPlaceNames = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Zoom readout", function() return f.showZoom ~= false end, function(v)
        f.showZoom = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("Wheel zoom step", {
        { value = 1.15, text = "Small" },
        { value = 1.25, text = "Normal" },
        { value = 1.4, text = "Large" },
    }, function()
        return f.zoomStep or 1.25
    end, function(v)
        f.zoomStep = tonumber(v) or 1.25
        ApplyFlight()
    end)
    api:AddCheckbox("Zoom to current flight master on open", function() return f.centerOnCurrent == true end, function(v)
        f.centerOnCurrent = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("Opacity in combat", {
        { value = 1, text = "100%" },
        { value = 0.7, text = "70%" },
        { value = 0.4, text = "40%" },
    }, function()
        return f.combatOpacity or 1
    end, function(v)
        f.combatOpacity = tonumber(v) or 1
        ApplyFlight()
    end)
    api:AddSection("Actions")
    api:AddButtonGroup({
        { text = "Preview Flight Map", width = 135, onClick = function()
            if ns.Flight and ns.Flight.HandleSlash then ns.Flight.HandleSlash("") end
        end },
    })
end

local function BuildGPS(api, f)
    api:AddSection("GPS")
    api:AddCheckbox("Enable GPS", function() return f.gpsEnabled ~= false end, function(v)
        f.gpsEnabled = v and true or false
        if not f.gpsEnabled and ns.GPS and ns.GPS.Clear then
            ns.GPS.Clear()
        end
        ApplyFlight()
    end)
    api:AddCheckbox("Show GPS window", function() return f.gpsArrow ~= false end, function(v)
        f.gpsArrow = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("GPS window size", {
        { value = 0.85, text = "Small" },
        { value = 1, text = "Normal" },
        { value = 1.25, text = "Large" },
    }, function()
        return f.gpsArrowScale or 1
    end, function(v)
        f.gpsArrowScale = tonumber(v) or 1
        ApplyFlight()
    end)
    api:AddCheckbox("Lock GPS window", function() return f.gpsLockArrow == true end, function(v)
        f.gpsLockArrow = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Path dots on World Map & Minimap", function() return f.gpsPathDots ~= false end, function(v)
        f.gpsPathDots = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Route line on the map", function() return f.gpsRouteLine ~= false end, function(v)
        f.gpsRouteLine = v and true or false
        ApplyFlight()
    end)
    api:AddCheckbox("Clear GPS on arrival", function() return f.gpsAutoClear ~= false end, function(v)
        f.gpsAutoClear = v and true or false
        ApplyFlight()
    end)
    api:AddDropdown("Arrive within", {
        { value = 8, text = "8 yd" },
        { value = 12, text = "12 yd" },
        { value = 20, text = "20 yd" },
        { value = 30, text = "30 yd" },
    }, function()
        return f.gpsArriveYards or 12
    end, function(v)
        f.gpsArriveYards = math_floor((tonumber(v) or 12) + 0.5)
        ApplyFlight()
    end)
    api:AddSection("Actions")
    api:AddButtonGroup({
        { text = "Reset GPS position", width = 135, onClick = function()
            if ns.GPS and ns.GPS.ResetArrow then ns.GPS.ResetArrow() end
        end },
    })
end

local function BuildOptions(api, db, tabId)
    local w, d, f = db.world, db.dungeon, db.flight
    if tabId == "dungeon" then
        BuildDungeon(api, d)
    elseif tabId == "flight" then
        BuildFlight(api, f)
    elseif tabId == "gps" then
        BuildGPS(api, f)
    else
        BuildWorld(api, w)
    end
end

function Options.Setup()
    if Options.ready then
        return
    end
    local Lib = SettingsLib()
    if not Lib or not Lib.RegisterModule then
        return
    end
    Lib:RegisterModule({
        id = "Maps",
        title = "Xius Maps",
        menuTitle = "Maps",
        group = "Utilities & System",
        order = 44,
        slashCommands = { "/xmaps", "/xdmap", "/xfm" },
        hidePageTitle = true,
        activeSubTab = "world",
        subTabs = SUB_TABS,
        defaults = ns.Data and ns.Data.DEFAULTS,
        getDB = function()
            return ns.GetDB()
        end,
        resetLabel = "Defaults",
        resetTip = "Restore world, dungeon, flight, and GPS options. Learned flight times and service caches are kept.",
        onResetDefaults = function()
            local db = ns.GetDB()
            local defaults = ns.Data and ns.Data.DEFAULTS
            if type(db) ~= "table" or type(defaults) ~= "table" then
                return
            end
            local keepFlight = db.flight
            local keepTimes = type(keepFlight) == "table" and keepFlight.flightTimes or nil
            local keepServices = type(keepFlight) == "table" and keepFlight.services or nil
            local keepGathering = type(keepFlight) == "table" and keepFlight.gathering or nil
            local keepTrainers = type(keepFlight) == "table" and keepFlight.trainerOpen or nil
            local function CopyReset(dst, src)
                for key, value in pairs(src) do
                    if type(value) == "table" then
                        dst[key] = {}
                        CopyReset(dst[key], value)
                    else
                        dst[key] = value
                    end
                end
            end
            CopyReset(db, defaults)
            if type(db.flight) == "table" then
                if type(keepTimes) == "table" then db.flight.flightTimes = keepTimes end
                if type(keepServices) == "table" then db.flight.services = keepServices end
                if type(keepGathering) == "table" then db.flight.gathering = keepGathering end
                if type(keepTrainers) == "table" then db.flight.trainerOpen = keepTrainers end
            end
            if ns.InitDB then
                ns.InitDB()
            end
            if ns.ApplyWorldSettings then ns.ApplyWorldSettings() end
            if ns.ApplyDungeonSettings then ns.ApplyDungeonSettings() end
            if ns.ApplyFlightSettings then ns.ApplyFlightSettings() end
        end,
        buildContent = function(_, api, spec, tabId)
            local subTab = tabId or (spec and spec.activeSubTab) or "world"
            BuildOptions(api, ns.GetDB(), subTab)
        end,
    })
    Options.ready = true
end

function Options.Open()
    if CoreLoaded() then
        if not Options.ready then
            Options.Setup()
        end
        local core = _G.XiusCore or _G.XiusUI
        if core and core.OpenOptions then
            core:OpenOptions("Maps")
            return
        end
        local Lib = SettingsLib()
        if Lib and Lib.OpenModule then
            Lib:OpenModule("Maps")
            return
        end
        if core and core.OpenPage then
            core:OpenPage("Maps")
            return
        end
    end
    ns.Print("Enable XiusCore to open Xius Maps settings.")
end

if CoreLoaded() then
    Options.Setup()
end
if not Options.ready then
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("ADDON_LOADED")
    waiter:SetScript("OnEvent", function(self, _, name)
        if name == "XiusCore" or name == addonName then
            if CoreLoaded() then
                Options.Setup()
                if Options.ready then
                    self:UnregisterEvent("ADDON_LOADED")
                end
            end
        end
    end)
end
