--------------------------------------------------------------------------------
-- XiusMaps Config/Options.lua
-- Registers the "Maps" (Xius Maps) settings page directly inside XiusCore's
-- dark-mode (#111318 / #FFD100) settings hub via XiusCoreSettingsLib.
--------------------------------------------------------------------------------
local _, ns = ...

local registered = false

local function GetWorldMod()
	return ns.GetModule and ns:GetModule("worldmap")
end

-- A visual option changed: the world map's pins, icons, art and overlays are redrawn at once if the map is
-- (or will next be) up, no /reload; the close-up layers (minimap, grain, culling) follow on the next frame.
local function RefreshWorld()
	local mod = GetWorldMod()
	if mod and mod.Refresh then pcall(mod.Refresh, mod) end
	if mod and mod.RefreshView then pcall(mod.RefreshView) end
end

local function RefreshTweaks(forceWidth)
	if ns.Tweaks and ns.Tweaks.ApplyAll then pcall(ns.Tweaks.ApplyAll, forceWidth) end
end

local function RefreshGather()
	if ns.Tweaks and ns.Tweaks.RefreshGather then pcall(ns.Tweaks.RefreshGather) end
end

local function RefreshFlight()
	if ns.Flight and ns.Flight.OnConfigChanged then pcall(ns.Flight.OnConfigChanged) end
	if ns.Flight and ns.Flight.RefreshParchmentMode then pcall(ns.Flight.RefreshParchmentMode) end
end

-- Page padding: an empty row of `height` px in the page's own row list (XiusCore lays rows out in order), so
-- every tab has breathing room above its first section and below its last control when scrolled to the end
local function Pad(api, height)
	if not (api and api.rows and api.parent) then return end
	local row = CreateFrame("Frame", nil, api.parent)
	row:SetHeight(height)
	row.rowHeight = height
	row.searchText = ""
	row.subTab = api.currentSubTab
	row.subTabTitle = api.currentSubTabTitle
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", api.parent, "TOPLEFT", 0, api.y or 0)
	row:SetPoint("RIGHT", api.parent, "RIGHT", 0, 0)
	api.y = (api.y or 0) - height
	api.rows[#api.rows + 1] = row
end

-- two buttons side by side: the first at x = 16, the second 14px right of it, each sized cleanly
-- to its text with vertical breathing room so labels never clip or collide
local function ButtonPair(api, first, second)
	local spec = { first, second }
	local row = api:AddButtonGroup({ buttons = spec, gap = 14, align = "RIGHT" })
	if not row or not row.GetChildren then return end
	if row.SetHeight and (row:GetHeight() or 0) < 30 then row:SetHeight(30) end
	local buttons = { row:GetChildren() }
	local previous
	for i, button in ipairs(buttons) do
		local font = button.GetFontString and button:GetFontString()
		local want = spec[i] and spec[i].width or 100
		if font and font.GetStringWidth then want = math.max(want, math.ceil(font:GetStringWidth() + 26)) end
		button:SetWidth(want)
		button:ClearAllPoints()
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", 14, 0)
		else
			button:SetPoint("LEFT", row, "LEFT", 16, 0)
		end
		previous = button
	end
end

local function BuildWorldMapTab(api, mod, wdb, tdb)
	api:AddSection("Map Style & Aesthetic")
	api:AddNote("Xius Maps applies a unified parchment aesthetic across both the World Map and Flight Map. Capital city auto-zooms remain active while outdoors Stratholme Service Gate auto-zoom is disabled.")

	api:AddCheckbox("Parchment map at all zoom levels", function()
		return tdb.zoneArtAllZooms == true
	end, function(v)
		if ns.Tweaks and ns.Tweaks.SetPainted then
			ns.Tweaks.SetPainted(not v)
		else
			tdb.zoneArtAllZooms = v and true or false
		end
		RefreshWorld()
		RefreshFlight()
	end, "Off (default): the painted continent artwork shows crisp when zoomed out and fades into the detailed zone artwork as you zoom in, on both the World Map and Flight Map. On: zone artwork is drawn at every zoom level (its blank parchment base stays hidden until you zoom in, so no milky layer covers the continent).")

	api:AddCheckbox("Satellite view (true-colour terrain)", function()
		return ns.Tweaks and ns.Tweaks.IsSatelliteOn and ns.Tweaks.IsSatelliteOn() or false
	end, function(v)
		if ns.Tweaks and ns.Tweaks.SetSatellite then ns.Tweaks.SetSatellite(v) end
		RefreshWorld()
		RefreshFlight()
	end, "Shows the game's true-colour terrain tiles at full strength and natural colour across both the World Map and Flight Map. Turning it on overrides the parchment wash; turn it off to bring the parchment look back.")

	api:AddCheckbox("Hide undiscovered areas", function()
		return ns.Tweaks and ns.Tweaks.IsExploreHidden and ns.Tweaks.IsExploreHidden() or false
	end, function(v)
		if ns.Tweaks and ns.Tweaks.SetExploreHidden then ns.Tweaks.SetExploreHidden(v) end
		RefreshWorld()
	end, "Hides unexplored territory until you discover it (standard fog-of-war style).")

	api:AddCheckbox("High-resolution live zone art", function()
		return tdb.liveZoneArt ~= false
	end, function(v)
		tdb.liveZoneArt = v and true or false
		RefreshTweaks(false)
	end, "Renders sharp full-resolution zone artwork instead of pre-baked low-res tiles.")

	api:AddCheckbox("Performance mode", function()
		return tdb.performance ~= false
	end, function(v)
		tdb.performance = v and true or false
		RefreshTweaks(false)
	end, "Uses baked tiles while zoomed out and hides third-party HBD pins below the pin zoom threshold for smoother frame rates.")

	api:AddSection("Window & Navigation")
	api:AddCheckbox("Keep Blizzard maximized map size", function()
		return tdb.keepBlizzardSize ~= false
	end, function(v)
		tdb.keepBlizzardSize = v and true or false
		RefreshTweaks(true)
	end, "Keeps Blizzard's standard maximized map width instead of stretching edge-to-edge.")

	api:AddCheckbox("Keep World Map on top of overlapping frames", function()
		return tdb.onTop ~= false
	end, function(v)
		tdb.onTop = v and true or false
		RefreshTweaks(false)
	end, "Automatically lowers overlapping non-protected Blizzard frames while the World Map is open.")

	api:AddCheckbox("Show coordinates readout", function()
		return wdb.coords ~= false
	end, function(v)
		wdb.coords = v and true or false
		RefreshWorld()
	end, "Displays player and cursor map coordinates on the World Map.")

	api:AddCheckbox("Show zone level ranges", function()
		return wdb.zoneLevels ~= false
	end, function(v)
		wdb.zoneLevels = v and true or false
		RefreshWorld()
	end, "Displays zone level ranges under zone labels.")

	-- (one setting, wdb.moveFade: how much the map fades while you move, 0 = off; Map/Extras.lua's fader runs on it)
	api:AddCheckbox("Fade map while moving", function()
		return (wdb.moveFade or 0) > 0
	end, function(v)
		if v then
			if (wdb.moveFade or 0) <= 0 then wdb.moveFade = wdb.moveFadeLast or 0.65 end   -- (0.65 fade = 35% opaque)
		else
			if (wdb.moveFade or 0) > 0 then wdb.moveFadeLast = wdb.moveFade end
			wdb.moveFade = 0
		end
		wdb.fadeWhileMoving = nil
		RefreshWorld()
	end, "While your character is moving and the mouse is off the map, the World Map fades to see-through (35% opaque by default; set the strength below). It returns to solid when you stop, or while the mouse is over the map, so you can still click pins.")

	api:AddSlider("Fade strength while moving (%)", 10, 90, 5, function()
		return math.floor(((wdb.moveFade or 0) > 0 and wdb.moveFade or wdb.moveFadeLast or 0.65) * 100 + 0.5)
	end, function(v)
		local amount = math.max(0.1, math.min(0.9, (tonumber(v) or 65) / 100))
		if (wdb.moveFade or 0) > 0 then wdb.moveFade = amount else wdb.moveFadeLast = amount end
		RefreshWorld()
	end)

	api:AddCheckbox("Show player arrow", function()
		return wdb.playerArrow ~= false
	end, function(v)
		wdb.playerArrow = v and true or false
		RefreshWorld()
	end)

	api:AddSlider("Max zoom level", 16, 192, 8, function()
		return wdb.maxZoom or 48
	end, function(v)
		wdb.maxZoom = v
		RefreshWorld()
	end)

	api:AddButton("Reset World Map Window", function()
		if mod and mod.ResetWindow then mod:ResetWindow() end
		ns:Print("World Map window position and size reset.")
	end)
end

local function BuildPinsTab(api, mod, wdb, tdb)
	api:AddSection("World Map Pins & POIs")
	api:AddCheckbox("Dungeon & raid entrances", function()
		return wdb.icons ~= false
	end, function(v)
		wdb.icons = v and true or false
		RefreshWorld()
	end)

	api:AddCheckbox("Flight masters", function()
		return wdb.flight ~= false
	end, function(v)
		wdb.flight = v and true or false
		RefreshWorld()
	end)

	api:AddCheckbox("Only discovered flight masters", function()
		return wdb.foundOnly == true
	end, function(v)
		wdb.foundOnly = v and true or false
		RefreshWorld()
	end)

	api:AddCheckbox("Boat dock icons", function()
		return wdb.boats ~= false
	end, function(v)
		wdb.boats = v and true or false
		RefreshWorld()
	end, "Shows boat dock markers on the map (cluttered route lines are removed).")

	api:AddCheckbox("Zeppelin tower icons", function()
		return wdb.zeppelins ~= false
	end, function(v)
		wdb.zeppelins = v and true or false
		RefreshWorld()
	end, "Shows zeppelin tower markers on the map (cluttered route lines are removed).")

	api:AddCheckbox("Party & raid members", function()
		return wdb.group ~= false
	end, function(v)
		wdb.group = v and true or false
		RefreshWorld()
	end)

	api:AddCheckbox("Quest markers across all zones", function()
		return wdb.allQuests ~= false
	end, function(v)
		wdb.allQuests = v and true or false
		RefreshWorld()
	end)

	api:AddSection("Townsfolk & Sizing")
	api:AddCheckbox("Hide generic vendor icons", function()
		return tdb.hideVendors ~= false
	end, function(v)
		tdb.hideVendors = v and true or false
		RefreshTweaks(false)
	end)

	api:AddSlider("Icon scale", 0.6, 2.0, 0.05, function()
		return wdb.iconScale or 1.0
	end, function(v)
		wdb.iconScale = v
		RefreshWorld()
	end)

	api:AddSlider("Player arrow scale", 0.6, 2.5, 0.05, function()
		return wdb.playerArrowScale or 1.0
	end, function(v)
		wdb.playerArrowScale = v
		RefreshWorld()
	end)

	api:AddSlider("Performance mode pin zoom threshold", 2, 20, 1, function()
		return tdb.pinZoom or 8
	end, function(v)
		tdb.pinZoom = v
		RefreshTweaks(false)
	end)
end

local function BuildGatheringTab(api, tdb)
	api:AddSection("Herbalism & Mining Nodes")
	api:AddNote("Profession skill ranks are read from XiusCore's shared ProfessionCache so Xius Maps never runs duplicate spellbook or skill scans.")

	api:AddCheckbox("Show gathering nodes on World Map", function()
		return tdb.gather ~= false
	end, function(v)
		tdb.gather = v and true or false
		RefreshGather()
	end)

	api:AddCheckbox("Show gathering node rings on Minimap", function()
		return tdb.gatherMinimap ~= false
	end, function(v)
		tdb.gatherMinimap = v and true or false
		RefreshGather()
	end)

	api:AddCheckbox("Only show learned professions", function()
		return tdb.gatherOnlyKnown ~= false
	end, function(v)
		tdb.gatherOnlyKnown = v and true or false
		RefreshGather()
	end, "Filters nodes to Herbalism and/or Mining based on your character's learned professions.")

	api:AddCheckbox("Hide nodes above my skill level", function()
		return tdb.gatherHideLow == true
	end, function(v)
		tdb.gatherHideLow = v and true or false
		RefreshGather()
	end)

	api:AddCheckbox("Fade nodes near player arrow", function()
		return tdb.gatherFadePlayer ~= false
	end, function(v)
		tdb.gatherFadePlayer = v and true or false
		RefreshGather()
	end)

	api:AddCheckbox("Record newly gathered node locations", function()
		return tdb.gatherRecord ~= false
	end, function(v)
		tdb.gatherRecord = v and true or false
	end)

	api:AddSlider("World Map node icon size", 8, 24, 1, function()
		return tdb.gatherIconSize or 12
	end, function(v)
		tdb.gatherIconSize = v
		RefreshGather()
	end)

	api:AddSlider("Minimap node ring size", 6, 18, 1, function()
		return tdb.gatherMinimapSize or 8
	end, function(v)
		tdb.gatherMinimapSize = v
		RefreshGather()
	end)
end

local function BuildFlightMapTab(api, fdb)
	api:AddSection("Unified Flight Map")
	api:AddNote("Replaces Blizzard's standard TaxiFrame with Xius Maps' zoomable full-continent overview map, matching WorldMapFrame's chrome, Satellite/Parchment terrain rendering, bottom-right coordinate readout, curved flight paths, flight timers, quests, and dungeon pins.")

	api:AddCheckbox("Enable unified Flight Map", function()
		return fdb.enabled ~= false
	end, function(v)
		fdb.enabled = v and true or false
		RefreshFlight()
	end)

	api:AddCheckbox("Show unknown / unreachable flight masters", function()
		return fdb.showUnlearned ~= false
	end, function(v)
		fdb.showUnlearned = v and true or false
		RefreshFlight()
	end)

	api:AddCheckbox("Show high-res minimap terrain when zoomed in", function()
		return fdb.showMinimap ~= false
	end, function(v)
		fdb.showMinimap = v and true or false
		RefreshFlight()
	end)

	api:AddCheckbox("Show quest markers on Flight Map", function()
		return fdb.showQuests ~= false
	end, function(v)
		fdb.showQuests = v and true or false
		RefreshFlight()
	end)

	api:AddCheckbox("Show dungeon & raid entrances on Flight Map", function()
		return fdb.showDungeons ~= false
	end, function(v)
		fdb.showDungeons = v and true or false
		RefreshFlight()
	end)

	api:AddSlider("Zoom for the \"Here\" button", 1.5, 10.0, 0.1, function()
		return fdb.defaultZoom or 4.2
	end, function(v)
		fdb.defaultZoom = v
	end)

	api:AddButton("Reset Flight Map Position", function()
		if ns.Flight and ns.Flight.TaxiMap and ns.Flight.TaxiMap.ResetWindow then
			ns.Flight.TaxiMap.ResetWindow()
			ns:Print("Flight Map window position reset.")
		elseif ns.Flight and ns.Flight.Config and ns.Flight.Config.ResetWindow then
			ns.Flight.Config.ResetWindow()
			ns:Print("Flight Map window position reset.")
		end
	end)
end

local function BuildDungeonsTab(api, wdb)
	local inst = ns.Inst
	local idb = inst and (inst.State and inst.State.db or inst.db)
	local function RefreshInst()
		local wm = ns.WorldMap
		if wm and wm.DungeonViewShown and wm.DungeonViewShown() then
			if wm.RedrawBossPins then pcall(wm.RedrawBossPins) end
			if wm.FillDungeonSide then pcall(wm.FillDungeonSide) end
		end
	end

	api:AddSection("Dungeons, Raids & Battlegrounds")
	api:AddCheckbox("Enable dungeon & raid interior maps", function()
		return wdb.dungeonMaps ~= false
	end, function(v)
		wdb.dungeonMaps = v and true or false
		RefreshWorld()
	end, "Renders multi-floor dungeon and raid maps, boss pins, routes, quests, and loot natively inside WorldMapFrame.")

	api:AddCheckbox("Open instance map on Map Key (M) inside dungeons", function()
		return wdb.dungeonInside ~= false
	end, function(v)
		wdb.dungeonInside = v and true or false
		if idb then idb.openOnMapKey = v and true or false end
		RefreshWorld()
	end, "Pressing M inside a dungeon or raid opens WorldMapFrame straight to your current instance and floor. Hold Shift+M to open the exterior World Map.")

	api:AddCheckbox("Auto-open instance map on dungeon/raid entry", function()
		return idb and idb.autoOpenMap == true or false
	end, function(v)
		if idb then idb.autoOpenMap = v and true or false end
	end, "Automatically opens WorldMapFrame to the instance map and active route when you zone into a dungeon or raid.")

	api:AddCheckbox("Show boss locations & route path lines on map", function()
		return wdb.dungeonBosses ~= false and (not idb or idb.showRouteLines ~= false)
	end, function(v)
		local on = v and true or false
		wdb.dungeonBosses = on
		if idb then idb.showRouteLines = on end
		RefreshWorld()
		RefreshInst()
	end, "Draws numbered boss pins, floor-transition portals, and default or custom route paths directly on the dungeon/raid map.")

	api:AddCheckbox("Auto-advance route on boss kill or room entry", function()
		return not idb or idb.autoAdvance ~= false
	end, function(v)
		if idb then idb.autoAdvance = v and true or false end
		RefreshInst()
	end, "Automatically advances stops via encounter/boss kills, guarded coordinate proximity, and subzone room matching (16001 compliant).")

	api:AddSlider("Approach Distance (yd)", 5, 40, 1, function()
		return (idb and idb.approachYards) or 18
	end, function(v)
		if idb then
			idb.approachYards = math.max(5, math.min(40, math.floor((tonumber(v) or 18) + 0.5)))
		end
	end, "Yard proximity threshold for auto-advancing custom route waypoints when map coordinates are available.")

	api:AddCheckbox("Show dungeon loot tab", function()
		return wdb.dungeonLoot ~= false
	end, function(v)
		wdb.dungeonLoot = v and true or false
		RefreshWorld()
		RefreshInst()
	end, "Displays the Loot tab alongside Bosses and Route in the right-hand docked drawer.")

	api:AddCheckbox("Show dungeon level ranges under entrance icons", function()
		return wdb.dungeonLevels ~= false
	end, function(v)
		wdb.dungeonLevels = v and true or false
		RefreshWorld()
	end)

	api:AddCheckbox("Enable battleground maps", function()
		return wdb.battlegrounds ~= false
	end, function(v)
		wdb.battlegrounds = v and true or false
		RefreshWorld()
	end)

	-- Two non-overlapping side-by-side action buttons
	ButtonPair(api, {
		text = "Open Current / Instance Map",
		width = 215,
		onClick = function()
			if ns.WorldMap and ns.WorldMap.ToggleUnifiedInstanceMap then
				ns.WorldMap.ToggleUnifiedInstanceMap()
			elseif inst and inst.ToggleMap then
				inst:ToggleMap()
			end
		end,
	}, {
		text = "Reset Route Progress",
		width = 185,
		onClick = function()
			if inst and inst.MapData and inst.MapData.ResetProgress then
				inst.MapData.ResetProgress()
			end
			RefreshInst()
			ns:Print("Route progress reset.")
		end,
	})
	api:AddNote("Use the Zone / Instance dropdown on the World Map's navigation bar, click any entrance pin on the World Map or Flight Map, press M inside an instance (Shift+M for exterior World Map), or run /xinst. The right-hand docked drawer opens to Route by default for checklist tracking, Edit Route, Default / Custom switching, and Export / Import.")
end

function ns.RegisterXiusCoreOptions()
	if registered then return end
	local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
	if not (Lib and Lib.RegisterModule) then return end
	registered = true

	Lib:RegisterModule({
		id = "Maps",
		title = "Xius Maps",
		menuTitle = "Maps",
		group = "Utilities & System",
		order = 38,
		subTabs = {
			{ id = "worldmap", text = "World Map" },
			{ id = "pins", text = "Pins & POIs" },
			{ id = "gathering", text = "Gathering" },
			{ id = "flightmap", text = "Flight Map" },
			{ id = "dungeons", text = "Dungeons" },
		},
		getDB = function()
			return ns.db
		end,
		onResetDefaults = function()
			local mod = GetWorldMod()
			if mod and mod.ResetSliders then pcall(mod.ResetSliders, mod) end
			if ns.Flight and ns.Flight.Config and ns.Flight.Config.ResetWindow then
				pcall(ns.Flight.Config.ResetWindow, ns.Flight.Config)
				if ns.db and ns.db.flightmap then ns.db.flightmap.defaultZoom = 4.2 end
			end
			if ns.Inst and ns.Inst.ResetDefaults then
				pcall(ns.Inst.ResetDefaults)
			end
			RefreshTweaks(true)
			RefreshWorld()
			RefreshGather()
			ns:Print("Xius Maps settings reset to defaults.")
		end,
		buildContent = function(_, api, spec, subTab)
			local activeTab = subTab or (spec and spec.activeSubTab) or "worldmap"
			local mod = GetWorldMod()
			local wdb = (mod and mod.db) or (ns.db and ns.db.modules and ns.db.modules.worldmap) or {}
			local tdb = (ns.db and ns.db.tweaks) or {}
			local fdb = (ns.db and ns.db.flightmap) or {}

			Pad(api, 10)   -- (10px above the first section)
			if activeTab == "worldmap" then
				BuildWorldMapTab(api, mod, wdb, tdb)
			elseif activeTab == "pins" then
				BuildPinsTab(api, mod, wdb, tdb)
			elseif activeTab == "gathering" then
				BuildGatheringTab(api, tdb)
			elseif activeTab == "flightmap" then
				BuildFlightMapTab(api, fdb)
			elseif activeTab == "dungeons" then
				BuildDungeonsTab(api, wdb)
			end
			Pad(api, 18)   -- (18px below the last control: room above the bottom border when scrolled to the end)
		end,
	})
end
