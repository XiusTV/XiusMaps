--------------------------------------------------------------------------------
-- Dungeon routes on XiusMaps' own dungeon maps (Map\Dungeons.lua), driven by the Instances engine
-- (ns.Inst: Instances\MapData.lua, Loot.lua, Core.lua).
--
--  * Every dungeon map that opens (an entrance on the World Map or the Flight Map, the Instances menu, M or
--    zoning in inside an instance) tells the engine which dungeon and floor it is showing, and the engine's
--    active route (Default or Custom) is drawn on it: path lines, numbered stops, boss pins, floor links.
--  * The side drawer's Route, Bosses and Loot tabs: the stop checklist, Edit Route, Export / Import, Reset
--    Route Progress, boss details and loot.
--  * The "Instances v" menu on the World Map's top bar.
--  * mod.OpenInstanceByKey / ToggleUnifiedInstanceMap: what /xinst and the Flight Map call.
--
-- Dungeons.lua calls these hooks: ExtendDungeonFloors, PreferredDungeonFloor, OnDungeonViewOpen,
-- OnDungeonFloorShown, OnPlaceDungeonPins, OnDungeonBossPinClick, FillRouteSide, FillBossesSide,
-- FillLootSide. This file keeps its state in the R table (few file-level locals).
--------------------------------------------------------------------------------

local _, ns = ...
local mod = ns:GetModule("worldmap")
local S = ns.MapStitch
if not mod or not S then return end
ns.WorldMap = mod

local C_Timer, CreateFrame, GameTooltip, GameTooltip_Hide = C_Timer, CreateFrame, GameTooltip, GameTooltip_Hide
local GetCursorPosition, InCombatLockdown = GetCursorPosition, InCombatLockdown
local IsControlKeyDown, IsShiftKeyDown = IsControlKeyDown, IsShiftKeyDown
local ipairs, pairs, pcall, tostring, type, math, table = ipairs, pairs, pcall, tostring, type, math, table

local R = {
	editMode = false,        -- Edit Route is on
	selected = nil,          -- the boss shown on the Loot tab: { key, index }
	catalog = nil,           -- { dungeons = {}, raids = {}, all = {} } (built from Places.lua)
	byName = {},             -- normalized name -> catalog entry
	byInstanceID = {},       -- instance id -> first catalog entry
	lastInst = nil,          -- the dungeon record last opened
	lines = {}, pins = {}, links = {}, events = {}, roomBoxes = {},   -- pools drawn on the picture
	playerPin = nil, roomBadge = nil,
	sig = nil, dirty = true, -- what the picture last drew, and whether data changed since
	menu = nil, worldBtn = nil, transfer = nil,
	hooked = false, refreshQueued = false,
}

local NUMBERED = { boss = true, optional = true, rare = true, waypoint = true }
local KIND_LABEL = { boss = "Boss", optional = "Optional boss", rare = "Rare", waypoint = "Waypoint" }

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function Inst() return ns.Inst end
local function MD() local i = ns.Inst return i and i.MapData end
local function InstDB() local i = ns.Inst return i and ((i.State and i.State.db) or i.db) end

local function Norm(s)
	local md = MD()
	if md and md.NormName then return md.NormName(s) end
	s = tostring(s or ""):lower()
	s = s:gsub("%b()", "")
	s = s:gsub("^the%s+", "")
	s = s:gsub("[^%w\128-\255]", "")
	return s
end

local function Click() if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end end

local function View() return mod.GetDungeonView and mod.GetDungeonView() or nil end
local function ViewShown() return mod.DungeonViewShown and mod.DungeonViewShown() or false end

-- the engine's map of the picture list shown: { keys = { [floor index] = dungeon key }, ids = { [index] = floor id } }
local function ViewMap(view) return view and view.floors and view.floors.xiusMap or nil end
local function CurrentKey(view)
	view = view or View()
	local map = ViewMap(view)
	return map and view.floor and map.keys[view.floor] or nil
end
local function CurrentFloorID(view)
	view = view or View()
	local map = ViewMap(view)
	return map and view.floor and map.ids[view.floor] or nil
end

local function StopName(md, stop)
	return (md and md.LocText and md.LocText(stop, "name")) or stop.name or stop.label or "Stop"
end

-- refresh everything drawn: the picture's route and the drawer
local function Refresh()
	R.dirty = true
	if not ViewShown() then return end
	if R.refreshQueued then return end
	R.refreshQueued = true
	C_Timer.After(0, function()
		R.refreshQueued = false
		if not ViewShown() then return end
		if mod.RedrawBossPins then mod.RedrawBossPins() end
		if mod.FillDungeonSide then mod.FillDungeonSide() end
	end)
end
mod.RefreshDungeonRoutes = Refresh

-- tell the engine which dungeon and floor is on screen. `manual`: the player picked the floor (the engine then
-- keeps it for the visit); else it only follows what the map shows
local function SyncSelected(key, floor, manual)
	local inst, md = Inst(), MD()
	if not (inst and md and key and md.GetDungeon(key)) then return end
	if manual then
		md.SetSelected(key, floor)
		return
	end
	local state = inst.State
	local ctx = state.context or {}
	state.context = ctx
	ctx.key = key
	if floor then ctx.floor = floor end
	ctx.category = md.GetCategory(key)
	local session = md.FloorSession()
	if session.key ~= key then
		session.key, session.manualOverride = key, false
	end
	if floor then session.floor = floor end
	inst.Fn.Fire("SELECT", key, ctx.floor)
end

local function EnsureCustom(key)
	local md = MD()
	if not (md and key) then return false end
	if md.IsCustomActive(key) then return true end
	if (md.GetCustomCount(key) or 0) == 0 then
		md.CopyDefaultToCustom(key)
	end
	if (md.GetCustomCount(key) or 0) > 0 then
		md.SetRouteSource(key, "custom")
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- The catalog: every dungeon and raid Places.lua lists, and how to find one by key or name
--------------------------------------------------------------------------------

-- Maps classic WoW engine continent IDs (0 = EK, 1 = Kalimdor) to UIMapIDs
R.CONT_INSTANCE_TO_MAP = { [0] = 1415, [1] = 1414 }
-- Related zone pairs so capital cities & Blackrock Mountain group cleanly with parent/adjacent zones
R.ZONE_ALIASES = {
	[1427] = { [1428] = true }, -- Searing Gorge <-> Burning Steppes (Blackrock Mountain)
	[1428] = { [1427] = true },
	[1429] = { [1453] = true }, -- Elwynn Forest <-> Stormwind City
	[1453] = { [1429] = true },
	[1426] = { [1455] = true }, -- Dun Morogh <-> Ironforge
	[1455] = { [1426] = true },
	[1420] = { [1458] = true }, -- Tirisfal Glades <-> Undercity
	[1458] = { [1420] = true },
	[1411] = { [1454] = true }, -- Durotar <-> Orgrimmar
	[1454] = { [1411] = true },
}
R.BRM_INSTANCES = { [229] = true, [230] = true, [409] = true, [469] = true }

function R.ResolveMapHierarchyIDs(mapID)
	if type(mapID) ~= "number" or not (C_Map and C_Map.GetMapInfo) then return nil, nil, nil, nil end
	local contID, contName, zoneID, zoneName
	local cur, steps = mapID, 0
	while cur and cur > 0 and steps < 8 do
		local info = C_Map.GetMapInfo(cur)
		if not info then break end
		if info.mapType == Enum.UIMapType.Zone and not zoneID then
			zoneID, zoneName = info.mapID, info.name
		elseif info.mapType == Enum.UIMapType.Continent and not contID then
			contID, contName = info.mapID, info.name
		end
		if cur == S.WORLD then break end
		cur, steps = info.parentMapID, steps + 1
	end
	return contID, contName, zoneID, zoneName
end

function R.ResolvePinLocation(pin)
	if type(pin) ~= "table" then return nil, nil, nil, nil end
	local contID, contName, zoneID, zoneName
	if pin.u and pin.v and S.ChainAt then
		local chain = S.ChainAt(pin.u, pin.v)
		if chain then
			for _, cid in ipairs(chain) do
				local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(cid)
				if info then
					if info.mapType == Enum.UIMapType.Continent and not contID then
						contID, contName = info.mapID, info.name
					elseif info.mapType == Enum.UIMapType.Zone and not zoneID then
						zoneID, zoneName = info.mapID, info.name
					end
				end
			end
		end
	end
	if (not contID or not zoneID) and pin.mapID then
		local cID, cName, zID, zName = R.ResolveMapHierarchyIDs(pin.mapID)
		if not contID then contID, contName = cID, cName end
		if not zoneID then zoneID, zoneName = zID, zName end
	end
	if not contID and pin.cont ~= nil then
		local mapped = R.CONT_INSTANCE_TO_MAP[pin.cont]
		if mapped then
			local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapped)
			contID = mapped
			contName = info and info.name or nil
		end
	end
	if not contID and pin.u and pin.v and mod.ContinentAtWorld then
		local info = mod.ContinentAtWorld(pin.u, pin.v)
		if info then
			contID, contName = info.mapID, info.name
		end
	end
	return contID, contName, zoneID, zoneName
end

function R.EntryInZone(entry, zoneID)
	if not (entry and zoneID) then return false end
	if entry.zoneID == zoneID then return true end
	local aliases = R.ZONE_ALIASES[zoneID]
	if aliases and entry.zoneID and aliases[entry.zoneID] then return true end
	if (zoneID == 1427 or zoneID == 1428) and entry.instanceID and R.BRM_INSTANCES[entry.instanceID] then
		return true
	end
	return false
end

local function BuildCatalog()
	if R.catalog then return R.catalog end
	local md = MD()
	local dungeons, raids, all = {}, {}, {}
	local function Add(inst, pin)
		local name = S.InstanceName(inst)
		local contID, contName, zoneID, zoneName = R.ResolvePinLocation(pin)
		local entry = {
			inst = inst, pin = pin, name = name,
			instanceID = inst[1] or 0, isRaid = inst[3] and true or false,
			minLvl = inst[4] or 0, maxLvl = inst[5] or inst[4] or 0,
			key = md and md.ResolveNativeKey and md.ResolveNativeKey(inst[1], inst[2], nil, nil) or nil,
			continentID = contID, continentName = contName,
			zoneID = zoneID, zoneName = zoneName,
		}
		all[#all + 1] = entry
		if entry.isRaid then raids[#raids + 1] = entry else dungeons[#dungeons + 1] = entry end
		for _, label in ipairs({ name, inst[2] }) do
			local n = Norm(label)
			if n ~= "" and not R.byName[n] then R.byName[n] = entry end
		end
		for _, alt in ipairs((mod.DungeonNameAliases or {})[inst[2]] or {}) do
			local n = Norm(alt)
			if n ~= "" and not R.byName[n] then R.byName[n] = entry end
		end
		if entry.instanceID > 0 and not R.byInstanceID[entry.instanceID] then R.byInstanceID[entry.instanceID] = entry end
	end
	for _, g in ipairs(mod.AllDungeonGroups and mod.AllDungeonGroups() or {}) do
		local u, v
		if mod.DungeonEntranceAt then
			local ok, a, b = pcall(mod.DungeonEntranceAt, g)
			if ok then u, v = a, b end
		end
		local pin = { u = u, v = v, cont = g.map and nil or g[1], mapID = g.map, x = g.map and nil or g[2], y = g.map and nil or g[3] }
		for _, inst in ipairs(g[4] or {}) do Add(inst, pin) end
	end
	for _, inst in ipairs(mod.AllDungeonUnplaced and mod.AllDungeonUnplaced() or {}) do Add(inst, nil) end
	local function Order(a, b)
		if a.minLvl ~= b.minLvl then return a.minLvl < b.minLvl end
		return a.name < b.name
	end
	table.sort(dungeons, Order)
	table.sort(raids, Order)
	R.catalog = { dungeons = dungeons, raids = raids, all = all }
	return R.catalog
end

-- the catalog entry that shows an engine dungeon (its own key first, else any of its instance)
local function EntryForDungeon(dungeon)
	local cat = BuildCatalog()
	local best
	for _, e in ipairs(cat.all) do
		if dungeon.instanceID and dungeon.instanceID ~= 0 and e.instanceID == dungeon.instanceID then
			if e.key == dungeon.key then return e end
			best = best or e
		end
	end
	if best then return best end
	local want = Norm(dungeon.name)
	for _, e in ipairs(cat.all) do
		if Norm(e.name) == want or Norm(e.inst[2]) == want then return e end
	end
end

-- keyOrName: an engine key ("deadmines"), a name (any spelling the tables or the Flight Map use), or an instance id.
-- Returns the entry and the engine key it names (nil when the text is a plain name)
local function ResolveEntry(v)
	local cat = BuildCatalog()
	if type(v) == "number" then return R.byInstanceID[v] end
	local text = tostring(v or "")
	if text == "" then return nil end
	local md = MD()
	local dungeon = md and (md.GetDungeon(text) or md.FindDungeonByName(text))
	if dungeon then
		local e = EntryForDungeon(dungeon)
		if e then return e, dungeon.key end
	end
	local n = Norm(text)
	if R.byName[n] then return R.byName[n], nil end
	-- partial: a shorter spelling of the name, either way round ("Dire Maul", "Blackrock Depths / Spire")
	local first = text:match("^([^/]+)") or text
	local nf = Norm(first)
	for _, list in ipairs({ cat.dungeons, cat.raids }) do
		for _, e in ipairs(list) do
			local en = Norm(e.name)
			if en ~= "" and n ~= "" and (en:find(n, 1, true) or n:find(en, 1, true)) then return e, nil end
		end
	end
	if nf ~= "" and nf ~= n then
		for _, list in ipairs({ cat.dungeons, cat.raids }) do
			for _, e in ipairs(list) do
				local en = Norm(e.name)
				if en ~= "" and (en:find(nf, 1, true) or nf:find(en, 1, true)) then return e, nil end
			end
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Opening a dungeon (/xinst, the Flight Map, Core's auto-open, the Instances menu)
--------------------------------------------------------------------------------

local function EnsureWorldMapShown()
	local wmf = _G.WorldMapFrame
	if not wmf then return false end
	if not wmf:IsShown() then
		if InCombatLockdown() then
			ns:Print("Cannot open the World Map while in combat.")
			return false
		end
		if _G.ToggleWorldMap then _G.ToggleWorldMap() elseif wmf.Show then wmf:Show() end
	end
	if wmf:IsShown() and not InCombatLockdown() and wmf.Raise then pcall(wmf.Raise, wmf) end
	return wmf:IsShown() and true or false
end

-- floor argument: an engine floor id, or a 1-based floor number
local function FloorIndexFor(view, key, floorArg)
	if type(floorArg) ~= "number" then return nil end
	local md, map = MD(), ViewMap(view)
	if md and map then
		local idx = md.NativeFloorIndex(map, key, floorArg)
		if idx then return idx end
	end
	if floorArg >= 1 and floorArg <= #(view.floors or {}) then return math.floor(floorArg) end
end

function mod.OpenInstanceByKey(keyOrName, floorArg)
	local named = keyOrName ~= nil and keyOrName ~= ""
	local entry, wantKey
	if named then
		entry, wantKey = ResolveEntry(keyOrName)
		if not entry then return false end          -- (never opens some other dungeon for a name it can't place)
	else
		local here = mod.InstanceHere and mod.InstanceHere()
		if here then
			entry = { inst = here }
			for _, e in ipairs(BuildCatalog().all) do
				if e.inst == here then entry = e break end
			end
		elseif R.lastInst then
			entry = { inst = R.lastInst }
			for _, e in ipairs(BuildCatalog().all) do
				if e.inst == R.lastInst then entry = e break end
			end
		else
			local cat = BuildCatalog()
			entry = cat.dungeons[1] or cat.raids[1]
		end
	end
	if not (entry and entry.inst and mod.OpenDungeonInst) then return false end
	if not EnsureWorldMapShown() then return false end
	R.lastInst = entry.inst
	if not mod.OpenDungeonInst(entry.inst, entry.pin) then return false end
	local view = View()
	if view and view.floors then
		-- the floor asked for (a key like "stratholme_undead" means its own floors; a number means that floor)
		local idx = FloorIndexFor(view, wantKey, floorArg)
		local map = ViewMap(view)
		if not idx and wantKey and map then
			for i = 1, #view.floors do
				if map.keys[i] == wantKey then idx = i break end
			end
		end
		if idx and idx ~= view.floor and mod.ShowDungeonFloor then mod.ShowDungeonFloor(idx, true) end
	end
	return true
end

function mod.ToggleUnifiedInstanceMap(keyOrName)
	local wmf = _G.WorldMapFrame
	if (keyOrName == nil or keyOrName == "") and wmf and wmf:IsShown() and ViewShown() then
		if mod.CloseDungeonView then mod.CloseDungeonView() end
		return true
	end
	return mod.OpenInstanceByKey(keyOrName)
end

--------------------------------------------------------------------------------
-- Picture list <-> engine floors (called from Dungeons.lua as a map opens)
--------------------------------------------------------------------------------

-- A copy of the game's floor list with the engine's own floors added where the game's art has none
-- (Alcaz Prison, Drowned City Ataal'Byzal, Sunken Temple's lower levels, Upper Blackrock Spire's halls),
-- plus `xiusMap`: which engine dungeon and floor id each picture is.
function mod.ExtendDungeonFloors(inst, floors, _)
	local md, instNS = MD(), Inst()
	if not (md and md.BuildNativeMap and instNS and inst) then return floors end
	local list = {}
	for i, rec in ipairs(floors or {}) do list[i] = rec end
	local ok, map = pcall(md.BuildNativeMap, inst, list)
	if not ok or type(map) ~= "table" then return floors end
	local dungeon = map.primary and md.GetDungeon(map.primary)
	if dungeon then
		local taken = {}
		for _, id in pairs(map.ids) do taken[id] = true end
		for _, id in ipairs(dungeon.floors or {}) do
			if not taken[id] then
				local info = instNS.Floors and instNS.Floors[id]
				local rec = { name = md.GetFloorName(id), virtual = true }
				if info and info.tiles and #info.tiles == 12 then
					rec.tiles = info.tiles
				elseif info and info.image and info.image.file then
					local right, bottom = md.NormalizePictureCrop(info.image)
					rec.image = { file = md.GetPicturePath(info.image), right = right, bottom = bottom }
				else
					rec.blank = true
				end
				list[#list + 1] = rec
				map.keys[#list], map.ids[#list] = map.primary, id
				taken[id] = true
			end
		end
	end
	if #list == 0 then return floors end
	list.xiusMap = map
	return list
end

-- the drawer always defaults to Route on instance open so the boss/waypoint checklist,
-- Edit Route toggle, Default/Custom switcher, Reset Progress, and Export/Import are immediately accessible
local function PickTab(view, first)
	mod.db.dungeonTab = "route"
end

-- the floor to open on: inside this dungeon, the one the engine has selected (it follows the map and the sub-zone);
-- from an entrance, the wing's starting floor (e.g., Dragonspire Hall for UBRS, Hordemar City for LBRS)
function mod.PreferredDungeonFloor(view, inst, first)
	local md, map = MD(), ViewMap(view)
	local result = first
	if md and map then
		if mod.InsideThisDungeon and mod.InsideThisDungeon(inst) then
			local ctx = md.RefreshInstanceContext and md.RefreshInstanceContext()
			if ctx and ctx.inInstance and ctx.key and ctx.floor then
				local idx = md.NativeFloorIndex(map, ctx.key, ctx.floor)
				if idx then result = idx end
			end
		elseif map.primary then
			local dungeon = md.GetDungeon(map.primary)
			local startFloor = dungeon and dungeon.floors and dungeon.floors[1]
			if startFloor then
				local idx = md.NativeFloorIndex(map, map.primary, startFloor)
				if idx then result = idx end
			end
		end
	end
	PickTab(view, result)
	return result
end

--------------------------------------------------------------------------------
-- The route on the picture: path lines, numbered stops, boss pins, floor links
--------------------------------------------------------------------------------

local function ZoomScale(view)
	return math.max(0.8, math.min(1.5, (view.zoom or 1) ^ 0.5))
end

local function HideOverlay()
	for _, pool in ipairs({ R.lines, R.pins, R.links, R.events, R.roomBoxes }) do
		for i = 1, #pool do pool[i]:Hide() end
	end
	if R.playerPin then R.playerPin:Hide() end
	if R.pulsePin then R.pulsePin:Hide() end
	if R.roomBadge then R.roomBadge:Hide() end
end

local function AcquireRoomBox(page, i)
	local tex = R.roomBoxes[i]
	if not tex then
		tex = page:CreateTexture(nil, "OVERLAY", nil, 1)
		tex:SetColorTexture(0.22, 0.78, 1.0, 0.22)
		R.roomBoxes[i] = tex
	end
	return tex
end

local function AcquirePlayerPin(page)
	if R.playerPin then return R.playerPin end
	local p = CreateFrame("Button", nil, page)
	p:SetFrameLevel(page:GetFrameLevel() + 12)
	p:SetSize(24, 24)
	p.pulseRing = p:CreateTexture(nil, "BACKGROUND", nil, -1)
	p.pulseRing:SetPoint("CENTER")
	p.pulseRing:SetSize(24, 24)
	p.pulseRing:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	p.pulseRing:SetVertexColor(0.30, 0.88, 1.0, 0.55)
	p.pulse = p.pulseRing:CreateAnimationGroup()
	p.pulse:SetLooping("REPEAT")
	local sc = p.pulse:CreateAnimation("Scale")
	sc:SetOrder(1)
	sc:SetDuration(1.25)
	sc:SetScaleFrom(0.85, 0.85)
	sc:SetScaleTo(1.75, 1.75)
	local al = p.pulse:CreateAnimation("Alpha")
	al:SetOrder(1)
	al:SetDuration(1.25)
	al:SetFromAlpha(0.65)
	al:SetToAlpha(0.0)
	p.glow = p:CreateTexture(nil, "BACKGROUND")
	p.glow:SetAllPoints()
	p.glow:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	p.glow:SetVertexColor(0.22, 0.78, 1.0, 0.50)
	p.dot = p:CreateTexture(nil, "OVERLAY")
	p.dot:SetPoint("CENTER")
	p.dot:SetSize(12, 12)
	p.dot:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	p.dot:SetVertexColor(0.35, 0.90, 1.0, 1)
	p.estTag = CreateFrame("Frame", nil, p)
	p.estTag:SetSize(30, 13)
	p.estTag:SetPoint("TOP", p, "BOTTOM", 0, -2)
	if ns.Look and ns.Look.PaintBox then
		ns.Look:PaintBox(p.estTag, ns.Look.COLORS.BG, ns.Look.COLORS.GOLD, 0.94)
	end
	p.estTag.text = p.estTag:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	p.estTag.text:SetPoint("CENTER", 0, 0)
	p.estTag.text:SetText("|cff38bdf8EST|r")
	p.estTag:Hide()
	p:SetScript("OnShow", function(self) if self.pulse and not self.pulse:IsPlaying() then self.pulse:Play() end end)
	p:SetScript("OnHide", function(self) if self.pulse and self.pulse:IsPlaying() then self.pulse:Stop() end end)
	p:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.label or "Estimated Position", 0.35, 0.92, 1.0)
		if self.sub and self.sub ~= "" then GameTooltip:AddLine(self.sub, 1.0, 0.88, 0.35, true) end
		if self.detail and self.detail ~= "" then GameTooltip:AddLine(self.detail, 0.82, 0.85, 0.90, true) end
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", GameTooltip_Hide)
	R.playerPin = p
	return p
end

local function AcquireRoomBadge(view)
	if R.roomBadge then return R.roomBadge end
	local b = CreateFrame("Frame", nil, view, "BackdropTemplate")
	b:SetFrameLevel(view:GetFrameLevel() + 22)
	b:SetPoint("TOPLEFT", view.port, "TOPLEFT", 10, -10)
	b:SetHeight(22)
	b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	b:SetBackdropColor(0.06, 0.08, 0.12, 0.88)
	b:SetBackdropBorderColor(0.22, 0.78, 1.0, 0.75)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("CENTER", 0, 0)
	b:Hide()
	R.roomBadge = b
	return b
end

local function AcquireEventPin(page, i)
	local ev = R.events[i]
	if ev then return ev end
	ev = CreateFrame("Button", nil, page)
	ev:SetFrameLevel(page:GetFrameLevel() + 6)
	ev:SetSize(18, 18)
	ev.bg = ev:CreateTexture(nil, "BACKGROUND")
	ev.bg:SetAllPoints()
	ev.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	ev.bg:SetVertexColor(0.95, 0.75, 0.15, 0.95)
	ev.star = ev:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	ev.star:SetPoint("CENTER", 0, 0)
	ev.star:SetText("!")
	ev.star:SetTextColor(0.08, 0.06, 0.02)
	ev:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.title or "Event", 1, 0.82, 0)
		if self.note and self.note ~= "" then GameTooltip:AddLine(self.note, 0.9, 0.9, 0.9, true) end
		GameTooltip:Show()
	end)
	ev:SetScript("OnLeave", GameTooltip_Hide)
	R.events[i] = ev
	return ev
end

local function AcquireLine(page, i)
	local line = R.lines[i]
	if not line then
		line = page:CreateLine(nil, "OVERLAY", nil, 2)
		R.lines[i] = line
	end
	return line
end

-- Distinct Required / Optional / Completed palette helpers for pins & drawer rows
R.SWATCH_REQ  = "|TInterface\\Buttons\\WHITE8X8:9:9:0:0:8:8:0:8:0:8:185:28:28|t"
R.SWATCH_OPT  = "|TInterface\\Buttons\\WHITE8X8:9:9:0:0:8:8:0:8:0:8:14:116:144|t"
R.SWATCH_DONE = "|TInterface\\Buttons\\WHITE8X8:9:9:0:0:8:8:0:8:0:8:20:83:45|t"
R.LEGEND_LINE = R.SWATCH_REQ .. " |cffffd100Required|r    " .. R.SWATCH_OPT .. " |cff67e8f9Optional|r"

function R.IsOptionalStop(md, stop)
	if not stop then return false end
	if md and md.IsStopOptional then return md.IsStopOptional(stop) end
	return stop.optional == true or stop.required == false or stop.kind == "optional" or stop.kind == "rare" or stop.kind == "event"
end

function R.StopColors(md, stop, isDone, isActive)
	if isDone then
		-- Completed: muted green/slate (#14532D fill / #4ADE80 border)
		return 0.290, 0.871, 0.502, 0.078, 0.325, 0.176, 0.720, 0.960, 0.780
	end
	if stop and stop.kind == "waypoint" then
		return 0.450, 0.950, 0.780, 0.050, 0.170, 0.140, 0.850, 1.000, 0.920
	end
	if R.IsOptionalStop(md, stop) then
		-- Optional Boss: cool slate-teal/cyan (#0E7490 fill / #67E8F9 border / white number)
		local rr, rg, rb = isActive and 1.0 or 0.404, isActive and 0.90 or 0.910, isActive and 0.35 or 0.976
		return rr, rg, rb, 0.055, 0.455, 0.565, 1.000, 1.000, 1.000
	end
	-- Required Boss: rich crimson/gold (#B91C1C fill / #FFD100 border / bright white-gold number)
	local rr, rg, rb = 1.000, isActive and 0.920 or 0.820, isActive and 0.250 or 0.000
	return rr, rg, rb, 0.725, 0.110, 0.110, 1.000, 0.970, 0.820
end

local function ShowStopTip(pin)
	local md = MD()
	local stop = pin.stop
	if not (md and stop) then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	local name = StopName(md, stop)
	local isOpt = R.IsOptionalStop(md, stop)
	local tierLabel = (stop.kind == "waypoint" and "Waypoint")
		or (isOpt and "|cff67e8f9Optional Boss|r")
		or "|cffffd100Required Boss|r"
	GameTooltip:AddLine(pin.order and ("%d. %s"):format(pin.order, name) or name, 1, 0.82, 0)
	GameTooltip:AddLine(tierLabel .. (pin.state and ("  |cff4ade80(" .. pin.state .. ")|r") or ""), 0.85, 0.85, 0.85)
	local note = md.LocText(stop, "note")
	if note and note ~= "" then GameTooltip:AddLine(note, 0.9, 0.9, 0.9, true) end
	if R.editMode then
		if pin.candidate then
			GameTooltip:AddLine(pin.inCustom and "Click: remove from your custom route" or "Click: add to your custom route", 0.6, 0.85, 1)
		else
			GameTooltip:AddLine("Right-click: remove this stop", 1, 0.45, 0.45)
		end
	else
		GameTooltip:AddLine("Click: details and loot", 0.6, 0.85, 1)
		GameTooltip:AddLine("Shift-click or right-click: mark defeated / not defeated", 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function SelectStop(key, index)
	R.selected = { key = key, index = index }
	mod.db.dungeonTab = "loot"
	Refresh()
end

local function OnPinClick(pin, btn)
	local md = MD()
	local view = View()
	local key = pin.key
	if not (md and view and key and pin.stop) then return end
	if R.editMode then
		if pin.candidate and btn == "LeftButton" then
			EnsureCustom(key)
			md.ToggleCustomBoss(key, pin.stop)
			Click()
		elseif not pin.candidate and btn == "RightButton" and pin.stop.customRef then
			md.RemoveCustomStop(key, pin.stop.customRef.entry)
			Click()
		end
		Refresh()
		return
	end
	if pin.index and (btn == "RightButton" or IsShiftKeyDown()) then
		md.ToggleStopDone(key, pin.index)
		Click()
		return
	end
	if pin.index then SelectStop(key, pin.index) end
end

local function AcquirePin(page, i)
	local pin = R.pins[i]
	if pin then return pin end
	pin = CreateFrame("Button", nil, page)
	pin:SetFrameLevel(page:GetFrameLevel() + 7)
	pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	pin.targetHalo = pin:CreateTexture(nil, "BACKGROUND", nil, -1)
	pin.targetHalo:SetPoint("CENTER")
	pin.targetHalo:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	pin.targetHalo:SetVertexColor(1, 0.85, 0.12, 0.42)
	pin.targetHalo:Hide()
	pin.ring = pin:CreateTexture(nil, "BACKGROUND")
	pin.ring:SetAllPoints()
	pin.ring:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	pin.disc = pin:CreateTexture(nil, "BORDER")
	pin.disc:SetPoint("TOPLEFT", 2, -2)
	pin.disc:SetPoint("BOTTOMRIGHT", -2, 2)
	pin.disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	pin.disc:SetVertexColor(0.07, 0.06, 0.05, 0.95)
	pin.portrait = pin:CreateTexture(nil, "ARTWORK")
	pin.portrait:SetPoint("TOPLEFT", 3, -3)
	pin.portrait:SetPoint("BOTTOMRIGHT", -3, 3)
	pin.mask = pin:CreateMaskTexture()
	pin.mask:SetAllPoints(pin.portrait)
	pin.mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	pin.portrait:AddMaskTexture(pin.mask)
	pin.portrait:Hide()
	pin.numBg = pin:CreateTexture(nil, "OVERLAY", nil, 1)
	pin.numBg:SetPoint("BOTTOMRIGHT", 2, -2)
	pin.numBg:SetSize(14, 14)
	pin.numBg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	pin.numBg:SetVertexColor(0.06, 0.05, 0.04, 0.95)
	pin.numBg:Hide()
	pin.num = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pin.num:SetPoint("CENTER", 0, 0)
	pin.targetTag = CreateFrame("Frame", nil, pin)
	pin.targetTag:SetSize(38, 14)
	pin.targetTag:SetPoint("BOTTOM", pin, "TOP", 0, 2)
	if ns.Look and ns.Look.PaintBox then
		ns.Look:PaintBox(pin.targetTag, ns.Look.COLORS.BG, ns.Look.COLORS.GOLD, 0.96)
	end
	pin.targetTag.text = pin.targetTag:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pin.targetTag.text:SetPoint("CENTER", 0, 0)
	pin.targetTag.text:SetText("|cffffd100NEXT|r")
	pin.targetTag:Hide()
	pin:SetScript("OnEnter", ShowStopTip)
	pin:SetScript("OnLeave", GameTooltip_Hide)
	pin:SetScript("OnClick", OnPinClick)
	R.pins[i] = pin
	return pin
end

local function AcquireLink(page, i)
	local link = R.links[i]
	if link then return link end
	link = CreateFrame("Button", nil, page)
	link:SetFrameLevel(page:GetFrameLevel() + 6)
	link:SetSize(20, 20)
	link.bg = link:CreateTexture(nil, "BACKGROUND")
	link.bg:SetAllPoints()
	link.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	link.bg:SetVertexColor(0.1, 0.45, 0.65, 0.95)
	link.icon = link:CreateTexture(nil, "ARTWORK")
	link.icon:SetPoint("CENTER")
	link.icon:SetSize(14, 14)
	link:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.label or "Change floor", 0.6, 0.85, 1)
		GameTooltip:AddLine("Click: go to that floor", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	link:SetScript("OnLeave", GameTooltip_Hide)
	link:SetScript("OnClick", function(self)
		local view = View()
		local md = MD()
		local map = ViewMap(view)
		if not (view and md and map and self.to) then return end
		local idx = md.NativeFloorIndex(map, self.key, self.to)
		if idx and mod.ShowDungeonFloor then mod.ShowDungeonFloor(idx) end
	end)
	R.links[i] = link
	return link
end

-- the stops to pin on this floor: { stop, index (in the active route), order, key, state, candidate, inCustom }
local function CollectPins(md, key, floorID, route)
	local list = {}
	local activeStep = md.GetRouteStep(key)
	local waypoints = md.GetOrderedWaypoints(key)
	local activeIndex = waypoints[activeStep] and waypoints[activeStep].index or nil
	if R.editMode then
		local def = md.GetDefaultRoute(key)
		local order = {}
		for _, ref in ipairs(md.GetCustomOrdered(key)) do order[ref.entry] = ref.order end
		for i, stop in ipairs(def and def.stops or {}) do
			if NUMBERED[stop.kind] and stop.kind ~= "waypoint" and stop.floor == floorID and stop.x and stop.y then
				local entry = md.FindCustomRef(key, stop)
				list[#list + 1] = { stop = stop, order = entry and order[entry] or nil, candidate = true, inCustom = entry ~= nil }
			end
		end
		for i, stop in ipairs(route.stops or {}) do
			if stop.customRef and not stop.customRef.entry.ref and stop.floor == floorID and stop.x and stop.y then
				list[#list + 1] = { stop = stop, index = i, order = md.GetStopOrder(key, i) }
			end
		end
		return list
	end
	for i, stop in ipairs(route.stops or {}) do
		if NUMBERED[stop.kind] and stop.floor == floorID and stop.x and stop.y then
			local done = md.IsStopDone(key, i)
			list[#list + 1] = {
				stop = stop, index = i, order = md.GetStopOrder(key, i),
				state = done and "Defeated" or (i == activeIndex and "Next stop" or nil),
				done = done, active = (i == activeIndex),
			}
		end
	end
	return list
end

local function DrawRoute(view, pw, ph)
	HideOverlay()
	local md, instNS = MD(), Inst()
	local key, floorID = CurrentKey(view), CurrentFloorID(view)
	if not (md and key and floorID and pw > 0 and ph > 0) then return end
	local route = md.GetActiveRoute(key)
	if not route then return end
	local idb = InstDB()
	local showLines = not idb or idb.showRouteLines ~= false
	local z = ZoomScale(view)
	local page = view.page
	local dmView = instNS and instNS.UI and instNS.UI.DungeonMap
	local inside = mod.InsideThisDungeon and view.inst and mod.InsideThisDungeon(view.inst)

	-- Smart Landmark & Route-Interpolated Position Overlay (16001 compliant)
	local lineCount = 0
	local stops = route.stops or {}
	local waypoints = md.GetOrderedWaypoints and md.GetOrderedWaypoints(key) or {}
	local activeStep = md.GetRouteStep and md.GetRouteStep(key) or 1
	local activeWP = waypoints[activeStep]
	local prevWP = activeStep > 1 and waypoints[activeStep - 1] or nil
	local activeStop = activeWP and stops[activeWP.index] or nil
	local prevStop = prevWP and stops[prevWP.index] or nil
	local allDone = (#waypoints > 0) and (activeWP == nil or md.IsStopDone(key, activeWP.index))

	if inside then
		local room, _, sub = md.GetCurrentRoom and md.GetCurrentRoom(key)
		if room and type(room.boxes) == "table" then
			local nb = 0
			local sx, sy = pw / 1002, ph / 668
			for _, box in ipairs(room.boxes) do
				if box[1] == floorID and box[2] and box[3] and box[4] and box[5] then
					nb = nb + 1
					local tex = AcquireRoomBox(page, nb)
					tex:SetSize(math.max(10, box[4] * sx), math.max(10, box[5] * sy))
					tex:ClearAllPoints()
					tex:SetPoint("CENTER", page, "TOPLEFT", box[2] * pw, -box[3] * ph)
					if tex.SetRotation and box[6] then pcall(tex.SetRotation, tex, -box[6]) end
					tex:Show()
				end
			end
		end
		local roomLabel = (room and (md.LocText(room, "name") or room.name)) or (type(sub) == "string" and sub ~= "" and sub) or nil
		local nav = md.GetPlayerNav and md.GetPlayerNav(key, floorID) or nil
		local nextName = activeStop and StopName(md, activeStop) or nil

		-- Top-left status badge: Estimated Position progress or Confirmed Room/Landmark
		local badgeText
		if nav and nav.mode == "estimated" then
			local pct = math.floor((nav.frac or 0) * 100 + 0.5)
			local fromTxt = nav.anchorName or roomLabel or "Landmark"
			badgeText = nextName
				and ("|cffffd100Est. Position:|r  |cffffffff%s|r  |cff999999->|r  |cff38bdf8%s|r |cffaaaaaa(%d%%)|r"):format(fromTxt, nextName, pct)
				or ("|cffffd100Est. Position:|r  |cffffffff%s|r |cffaaaaaa(%d%%)|r"):format(fromTxt, pct)
		elseif nav and nav.mode == "landmark" and nav.anchorName then
			badgeText = "|cff38bdf8Landmark:|r  |cffffffff" .. nav.anchorName .. "|r"
		elseif roomLabel then
			badgeText = "|cff38bdf8Room / Wing:|r  |cffffffff" .. roomLabel .. "|r"
		end
		if badgeText then
			local badge = AcquireRoomBadge(view)
			badge.text:SetText(badgeText)
			badge:SetWidth(math.max(115, (badge.text:GetStringWidth() or 96) + 20))
			badge:Show()
		end

		-- Pulsing Estimated Position / Confirmed Landmark marker + subtle dashed connector to next target pin
		if nav and nav.u and nav.v and nav.floor == floorID and (nav.mode == "estimated" or nav.mode == "landmark" or nav.mode == "room") then
			local isEst = (nav.mode == "estimated")
			local p = AcquirePlayerPin(page)
			p:SetSize((isEst and 26 or 24) * z, (isEst and 26 or 24) * z)
			p.pulseRing:SetSize((isEst and 26 or 24) * z, (isEst and 26 or 24) * z)
			p.dot:SetSize((isEst and 11 or 12) * z, (isEst and 11 or 12) * z)
			if isEst then
				p.pulseRing:SetVertexColor(1.0, 0.82, 0.15, 0.65)
				p.glow:SetVertexColor(0.22, 0.82, 1.0, 0.52)
				p.dot:SetVertexColor(1.0, 0.90, 0.28, 1.0)
				p.estTag:Show()
				p.label = "Estimated Position"
				local pct = math.floor((nav.frac or 0) * 100 + 0.5)
				p.sub = nextName
					and ("%s -> %s (%d%%)"):format(nav.anchorName or "Landmark", nextName, pct)
					or ("Moving from %s (%d%%)"):format(nav.anchorName or "Landmark", pct)
				p.detail = ("Movement-timed along active route (%.1f yd/s). Snaps on boss kill, target/mouseover, or room change."):format(nav.speed or 7.0)
			else
				p.pulseRing:SetVertexColor(0.28, 0.85, 1.0, 0.50)
				p.glow:SetVertexColor(0.22, 0.78, 1.0, 0.48)
				p.dot:SetVertexColor(0.35, 0.90, 1.0, 1.0)
				p.estTag:Hide()
				p.label = nav.mode == "room" and "Current Room / Wing" or "Confirmed Landmark"
				p.sub = nav.anchorName or roomLabel or "Current location"
				p.detail = nav.anchorSource and ("Anchored via: " .. tostring(nav.anchorSource):gsub("_", " ")) or "Subzone tracking active"
			end
			p:ClearAllPoints()
			p:SetPoint("CENTER", page, "TOPLEFT", nav.u * pw, -nav.v * ph)
			p:Show()

			-- Subtle dashed connector from marker straight to the next target pin on this floor
			if activeStop and not allDone and not R.editMode and activeStop.floor == floorID and activeStop.x and activeStop.y then
				local x0, y0 = nav.u * pw, nav.v * ph
				local x1, y1 = activeStop.x * pw, activeStop.y * ph
				local dx, dy = x1 - x0, y1 - y0
				local distPx = math.sqrt(dx * dx + dy * dy)
				if distPx > 12 * z then
					local dash = 7 * z
					local stepPx = 13 * z
					local ux, uy = dx / distPx, dy / distPx
					local drawn, d = 0, 8 * z
					while d < distPx - 10 * z and drawn < 60 do
						local dEnd = math.min(d + dash, distPx - 8 * z)
						lineCount = lineCount + 1
						local seg = AcquireLine(page, lineCount)
						seg:SetThickness(1.8 * z)
						seg:SetColorTexture(0.38, 0.88, 1.0, 0.72)
						seg:SetStartPoint("TOPLEFT", page, x0 + ux * d, -(y0 + uy * d))
						seg:SetEndPoint("TOPLEFT", page, x0 + ux * dEnd, -(y0 + uy * dEnd))
						seg:Show()
						d = d + stepPx
						drawn = drawn + 1
					end
				end
			end
		end
	end

	-- Route progression: highlight completed segments (green), the active route segment to the next
	-- boss (glowing gold), and upcoming segments (muted gold/wing color) based on BOSS_KILL/ENCOUNTER_END/UNIT_DIED
	if showLines then
		local n = lineCount

		local function ClosestVertex(pts, sx, sy)
			local bestI, bestD = 1, math.huge
			for vi = 1, #pts - 1, 2 do
				local dx, dy = pts[vi] - sx, pts[vi + 1] - sy
				local d2 = dx * dx + dy * dy
				if d2 < bestD then bestD, bestI = d2, vi end
			end
			return bestI, bestD
		end

		local denom = math.max(1, #stops - 1)
		for _, path in ipairs(route.paths or {}) do
			local pts = path.pts
			if path.floor == floorID and pts and #pts >= 4 and (path.kind == "main" or path.kind == "side") then
				-- Resolve vertex range for completed vs active vs upcoming on this polyline
				local completedEndV, activeStartV, activeEndV = 0, -1, -1
				if path.kind == "main" and not R.editMode then
					if allDone then
						completedEndV = #pts
					elseif route.custom and path.t0 then
						local segFrom = math.floor(path.t0 * denom + 0.5) + 1
						local segTo = path.t1 and (math.floor(path.t1 * denom + 0.5) + 1) or (segFrom + 1)
						if activeWP and segTo == activeWP.index then
							activeStartV, activeEndV = 1, #pts
						elseif md.IsStopDone(key, segFrom) and md.IsStopDone(key, segTo) then
							completedEndV = #pts
						end
					elseif activeStop then
						-- Project prevStop and activeStop onto this main polyline when on this floor
						local aFloor, pFloor = activeStop.floor, prevStop and prevStop.floor
						local activeOrder = activeWP and activeWP.index or 1
						local lastDoneOnFloor
						for wi = 1, activeStep - 1 do
							local w = waypoints[wi]
							local st = w and stops[w.index]
							if st and st.floor == floorID and md.IsStopDone(key, w.index) then
								lastDoneOnFloor = st
							end
						end
						if aFloor == floorID and activeStop.x and activeStop.y then
							local ai, ad = ClosestVertex(pts, activeStop.x, activeStop.y)
							if ad < 0.03 then
								local pi = 1
								if lastDoneOnFloor and lastDoneOnFloor.x and lastDoneOnFloor.y then
									local pvi, pd = ClosestVertex(pts, lastDoneOnFloor.x, lastDoneOnFloor.y)
									if pd < 0.04 and pvi <= ai then pi = pvi end
								end
								completedEndV = pi > 1 and pi or 0
								activeStartV, activeEndV = pi, ai
							elseif pFloor == floorID and lastDoneOnFloor then
								completedEndV = #pts
							end
						elseif activeOrder > 1 and lastDoneOnFloor then
							-- All stops on this earlier floor have been cleared; mark floor path completed
							local anyRemainingOnFloor = false
							for wi = activeStep, #waypoints do
								local w = waypoints[wi]
								local st = w and stops[w.index]
								if st and st.floor == floorID and not md.IsStopDone(key, w.index) then
									anyRemainingOnFloor = true
									break
								end
							end
							if not anyRemainingOnFloor then completedEndV = #pts end
						end
					end
				end

				local baseR, baseG, baseB, baseA = 0.85, 0.70, 0.22, 0.56
				if path.wing == "orange" then baseR, baseG, baseB, baseA = 1.0, 0.60, 0.16, 0.70
				elseif path.wing == "purple" then baseR, baseG, baseB, baseA = 0.78, 0.50, 1.0, 0.70
				elseif path.kind == "side" then baseR, baseG, baseB, baseA = 0.45, 0.8, 1, 0.55 end

				local px, py = pts[1] * pw, pts[2] * ph
				local count = #pts
				for i = 3, count - 1, 2 do
					local x, y = pts[i] * pw, pts[i + 1] * ph
					local dx, dy = x - px, y - py
					if dx * dx + dy * dy >= 4 or i >= count - 1 then
						local isActiveSeg = (activeStartV > 0 and i >= activeStartV and i <= activeEndV + 1)
						local isDoneSeg = (not isActiveSeg) and (completedEndV > 0 and i <= completedEndV + 1)
						if isActiveSeg then
							-- Outer gold glow + crisp bright active-segment core
							n = n + 1
							local glowLine = AcquireLine(page, n)
							glowLine:SetThickness(6.0 * z)
							glowLine:SetColorTexture(1.0, 0.84, 0.12, 0.34)
							glowLine:SetStartPoint("TOPLEFT", page, px, -py)
							glowLine:SetEndPoint("TOPLEFT", page, x, -y)
							glowLine:Show()
							n = n + 1
							local coreLine = AcquireLine(page, n)
							coreLine:SetThickness(3.4 * z)
							coreLine:SetColorTexture(1.0, 0.94, 0.32, 1.0)
							coreLine:SetStartPoint("TOPLEFT", page, px, -py)
							coreLine:SetEndPoint("TOPLEFT", page, x, -y)
							coreLine:Show()
						else
							n = n + 1
							local line = AcquireLine(page, n)
							line:SetThickness((isDoneSeg and 2.4 or 2.0) * z)
							if isDoneSeg then
								line:SetColorTexture(0.26, 0.88, 0.42, 0.80)
							else
								line:SetColorTexture(baseR, baseG, baseB, baseA)
							end
							line:SetStartPoint("TOPLEFT", page, px, -py)
							line:SetEndPoint("TOPLEFT", page, x, -y)
							line:Show()
						end
						px, py = x, y
					end
				end
			end
		end
	end

	-- floor links (stairs, portals): a click goes to the other floor
	local nl = 0
	for _, t in ipairs(md.GetTransitions(key, floorID) or {}) do
		if t.x and t.y and t.to then
			nl = nl + 1
			local link = AcquireLink(page, nl)
			link.key, link.to, link.label = key, t.to, t.label
			link:SetSize(22 * z, 22 * z)
			link.icon:SetSize(14 * z, 14 * z)
			link.icon:SetTexture(t.forward == false and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
			link:ClearAllPoints()
			link:SetPoint("CENTER", page, "TOPLEFT", t.x * pw, -t.y * ph)
			link:Show()
		end
	end

	-- quest / escort event pins
	local ne = 0
	for _, ev in ipairs(md.GetEventsOnFloor and md.GetEventsOnFloor(key, floorID) or {}) do
		if ev.x and ev.y then
			ne = ne + 1
			local ep = AcquireEventPin(page, ne)
			ep:SetSize(18 * z, 18 * z)
			ep.title = md.LocText(ev, "name") or ev.name or "Event"
			ep.note = md.LocText(ev, "note") or ev.note
			ep:ClearAllPoints()
			ep:SetPoint("CENTER", page, "TOPLEFT", ev.x * pw, -ev.y * ph)
			ep:Show()
		end
	end

	-- numbered stops and boss pins (with portraits when available and wing badge styling)
	local np = 0
	for _, e in ipairs(CollectPins(md, key, floorID, route)) do
		np = np + 1
		local pin = AcquirePin(page, np)
		local stop = e.stop
		local base = (stop.kind == "boss" and 28) or (stop.kind == "waypoint" and 20) or 24
		if e.active then base = base + 5 end
		pin:SetSize(base * z, base * z)
		pin:SetFrameLevel(page:GetFrameLevel() + (e.active and 10 or 7))
		if pin.targetHalo then
			pin.targetHalo:SetSize(base * 1.55 * z, base * 1.55 * z)
			pin.targetHalo:SetShown(e.active and not R.editMode and true or false)
		end
		if pin.targetTag then
			pin.targetTag:SetShown(e.active and not R.editMode and true or false)
		end
		pin.key, pin.stop, pin.index, pin.order, pin.state = key, stop, e.index, e.order, e.state
		pin.candidate, pin.inCustom = e.candidate, e.inCustom
		local rr, rg, rb, fr, fg, fb, tr, tg, tb = R.StopColors(md, stop, e.done, e.active)
		local pinAlpha = (e.candidate and not e.inCustom) and 0.45 or 1
		pin.ring:SetVertexColor(rr, rg, rb, pinAlpha)
		pin.disc:SetVertexColor(fr, fg, fb, e.done and 0.82 or 0.96)
		pin.numBg:SetVertexColor(fr, fg, fb, 0.96)
		local badgeText = e.order and (dmView and dmView.BadgeLabel and dmView.BadgeLabel(stop, e.order) or tostring(e.order)) or (e.candidate and "+" or "")
		local hasPortrait = false
		if not R.editMode and stop.kind ~= "waypoint" and md.Portrait and md.Portrait.Apply then
			hasPortrait = md.Portrait.Apply(pin.portrait, stop, key) and true or false
		else
			pin.portrait:Hide()
		end
		pin.num:ClearAllPoints()
		if hasPortrait then
			pin.portrait:SetDesaturated(e.done and true or false)
			pin.portrait:SetAlpha(e.done and 0.50 or 1)
			pin.numBg:SetSize(14 * z, 14 * z)
			pin.numBg:Show()
			pin.num:SetPoint("CENTER", pin.numBg, "CENTER", 0, 0)
		else
			pin.numBg:Hide()
			pin.num:SetPoint("CENTER", 0, 0)
		end
		pin.num:SetText(badgeText)
		pin.num:SetTextColor(tr, tg, tb, 1)
		pin:ClearAllPoints()
		pin:SetPoint("CENTER", page, "TOPLEFT", stop.x * pw, -stop.y * ph)
		pin:SetAlpha((e.candidate and not e.inCustom) and 0.7 or (e.done and 0.88 or 1))
		pin:Show()
	end
end

-- the game's own boss pins (Data/DungeonBosses.lua) that the route has a stop for are hidden: the route's
-- numbered pins stand in for them (same bosses, numbered in route order, ticked off as you go)
local function HideDuplicatePins(view)
	local md = MD()
	local key, floorID = CurrentKey(view), CurrentFloorID(view)
	if not (md and key and floorID and view.bossPins) then return end
	local names = {}
	local route = md.GetActiveRoute(key)
	for _, stop in ipairs(route and route.stops or {}) do
		if stop.floor == floorID and NUMBERED[stop.kind] and stop.kind ~= "waypoint" then names[Norm(StopName(md, stop))] = true end
	end
	local def = R.editMode and md.GetDefaultRoute(key)
	for _, stop in ipairs(def and def.stops or {}) do
		if stop.floor == floorID and stop.kind ~= "waypoint" then names[Norm(StopName(md, stop))] = true end
	end
	for _, pin in ipairs(view.bossPins) do
		if pin:IsShown() and pin.name and names[Norm(pin.name)] then pin:Hide() end
	end
end

function mod.OnPlaceDungeonPins(view, pw, ph)
	if not (view and view.page and pw and ph) then return end
	local sig = table.concat({ tostring(CurrentKey(view)), tostring(CurrentFloorID(view)), tostring(R.editMode),
		("%.1f"):format(pw), ("%.1f"):format(ph) }, "|")
	if sig ~= R.sig or R.dirty then
		R.sig, R.dirty = sig, false
		DrawRoute(view, pw, ph)
	end
	HideDuplicatePins(view)
end

--------------------------------------------------------------------------------
-- Edit Route: a click on the picture adds a waypoint; a boss pin of the game's adds that boss
--------------------------------------------------------------------------------

local function HookCanvasForEdit(view)
	if R.hooked or not (view and view.page) then return end
	R.hooked = true
	local downX, downY
	view:HookScript("OnMouseDown", function(_, btn)
		if btn == "LeftButton" then downX, downY = ns.Safe.CursorPosition() end
	end)
	view:HookScript("OnMouseUp", function(_, btn)
		if not R.editMode or btn ~= "LeftButton" or view.placer or view.markup then return end
		local x, y = ns.Safe.CursorPosition()
		if not (x and y and downX and downY) or math.abs(x - downX) + math.abs(y - downY) > 6 then return end   -- (a drag: it panned)
		local md = MD()
		local key, floorID = CurrentKey(view), CurrentFloorID(view)
		if not (md and key and floorID) then return end
		local es = ns.Safe.EffectiveScale(view.page, 1)
		local l, t, w, h = ns.Safe.Left(view.page), ns.Safe.Top(view.page), ns.Safe.Width(view.page), ns.Safe.Height(view.page)
		if not (l and t and w and h and w > 0 and h > 0 and es > 0) then return end
		local u, v = (x / es - l) / w, (t - y / es) / h
		if u < 0 or u > 1 or v < 0 or v > 1 then return end
		if not EnsureCustom(key) then return end
		local room = md.FindRoomAt and md.FindRoomAt(key, floorID, u, v) or nil
		local roomName = room and (md.LocText(room, "name") or room.name) or nil
		local entry, reason = md.AddCustomStop(key, floorID, {
			kind = "waypoint", x = u, y = v,
			name = roomName or ("Waypoint %d"):format((md.GetCustomCount(key) or 0) + 1),
			room = roomName,
		})
		if not entry then
			ns:Print(reason == "full" and "Your custom route is full." or "That spot can't be added to the route.")
			return
		end
		Click()
		Refresh()
	end)
	view:HookScript("OnHide", function() R.editMode = false R.dirty = true end)
end

-- one of the game's boss pins clicked while editing a route that has no stop for it
function mod.OnDungeonBossPinClick(pin, btn)
	if not R.editMode or btn ~= "LeftButton" then return false end
	local view, md = View(), MD()
	local key, floorID = CurrentKey(view), CurrentFloorID(view)
	if not (view and md and key and floorID and pin and pin.name and pin.u and pin.v) then return false end
	if not EnsureCustom(key) then return false end
	md.AddCustomStop(key, floorID, { kind = "boss", x = pin.u, y = pin.v, name = pin.name })
	Click()
	Refresh()
	return true
end

--------------------------------------------------------------------------------
-- Opening and floor changes: the engine is told what the map shows
--------------------------------------------------------------------------------

function mod.OnDungeonViewOpen(view, inst)
	R.lastInst = inst
	R.selected = nil
	R.dirty = true
	HookCanvasForEdit(view)
	if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
	if mod.RefreshTitleSearch then mod.RefreshTitleSearch() end
end

function mod.OnDungeonFloorShown(view, index, quiet)
	local map = ViewMap(view)
	R.dirty = true
	if map and index then
		local key, floorID = map.keys[index], map.ids[index]
		if key then SyncSelected(key, floorID, not quiet) end
	end
	if not quiet and mod.FillDungeonSide then mod.FillDungeonSide() end
	if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
end

-- Temporary pulsing gold highlight ring on a dungeon/raid boss or stop pin (triggered by Find a place search)
function mod.PulseDungeonPin(x, y, floorID)
	local view = View()
	if not (view and view:IsShown() and view.page and x and y) then return end
	if not R.pulsePin then
		local f = CreateFrame("Frame", nil, view.page)
		f:SetFrameLevel(view.page:GetFrameLevel() + 14)
		f:SetSize(44, 44)
		f.ring = f:CreateTexture(nil, "OVERLAY")
		f.ring:SetAllPoints()
		f.ring:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		f.ring:SetVertexColor(1.0, 0.82, 0.0, 0.85)
		f.anim = f.ring:CreateAnimationGroup()
		f.anim:SetLooping("REPEAT")
		local sc = f.anim:CreateAnimation("Scale")
		sc:SetOrder(1) sc:SetDuration(0.95) sc:SetScaleFrom(0.75, 0.75) sc:SetScaleTo(1.85, 1.85)
		local al = f.anim:CreateAnimation("Alpha")
		al:SetOrder(1) al:SetDuration(0.95) al:SetFromAlpha(0.92) al:SetToAlpha(0.0)
		f:SetScript("OnShow", function(self) if self.anim and not self.anim:IsPlaying() then self.anim:Play() end end)
		f:SetScript("OnHide", function(self) if self.anim and self.anim:IsPlaying() then self.anim:Stop() end end)
		f:Hide()
		R.pulsePin = f
	end
	local pw = ns.Safe.Width(view.page) or 1002
	local ph = ns.Safe.Height(view.page) or 668
	local z = ZoomScale(view)
	R.pulsePin:SetParent(view.page)
	R.pulsePin:SetSize(42 * z, 42 * z)
	R.pulsePin:ClearAllPoints()
	R.pulsePin:SetPoint("CENTER", view.page, "TOPLEFT", x * pw, -y * ph)
	R.pulsePin:Show()
	if R.pulseTimer then R.pulseTimer:Cancel() end
	R.pulseTimer = C_Timer.NewTimer(5, function()
		if R.pulsePin then R.pulsePin:Hide() end
	end)
end

--------------------------------------------------------------------------------
-- Export / Import dialog
--------------------------------------------------------------------------------

local function ShowTransferDialog(mode, key)
	local md = MD()
	if not (md and key) then return end
	if not R.transfer then
		local f = CreateFrame("Frame", "XiusMapsRouteTransferFrame", UIParent, "BackdropTemplate")
		f:SetSize(460, 240)
		f:SetPoint("CENTER")
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetMovable(true)
		f:SetResizable(true)
		if f.SetResizeBounds then f:SetResizeBounds(360, 200, 900, 600) end
		f:SetClampedToScreen(true)
		f:EnableMouse(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
		f:SetBackdropColor(0.067, 0.075, 0.094, 0.97)
		f:SetBackdropBorderColor(0.165, 0.184, 0.239, 1)
		f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		f.title:SetPoint("TOPLEFT", 14, -12)
		f.title:SetTextColor(1, 0.82, 0)
		f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.hint:SetPoint("TOPLEFT", 14, -34)
		f.hint:SetPoint("TOPRIGHT", -14, -34)
		f.hint:SetJustifyH("LEFT")
		f.hint:SetTextColor(0.75, 0.78, 0.84)
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -4, -4)
		close:SetScript("OnClick", function() f:Hide() end)
		local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 14, -56)
		scroll:SetPoint("BOTTOMRIGHT", -32, 44)
		local eb = CreateFrame("EditBox", nil, scroll)
		eb:SetMultiLine(true)
		eb:SetFontObject(ChatFontNormal)
		eb:SetWidth(400)
		eb:SetAutoFocus(true)
		eb:SetScript("OnEscapePressed", function() f:Hide() end)
		scroll:SetScrollChild(eb)
		scroll:SetScript("OnSizeChanged", function(_, w) if w and w > 20 then eb:SetWidth(w - 4) end end)
		f.editBox = eb
		local boxBg = f:CreateTexture(nil, "BACKGROUND")
		boxBg:SetPoint("TOPLEFT", scroll, -4, 4)
		boxBg:SetPoint("BOTTOMRIGHT", scroll, 4, -4)
		boxBg:SetColorTexture(0.03, 0.035, 0.045, 0.95)
		f.action = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		f.action:SetSize(120, 24)
		f.action:SetPoint("BOTTOMRIGHT", -14, 12)
		f.cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		f.cancel:SetSize(90, 24)
		f.cancel:SetPoint("RIGHT", f.action, "LEFT", -8, 0)
		f.cancel:SetText("Close")
		f.cancel:SetScript("OnClick", function() f:Hide() end)
		-- (a grip at the bottom left: this dialog's resizable too; the buttons keep the right)
		local grip = CreateFrame("Button", nil, f)
		grip:SetSize(16, 16)
		grip:SetPoint("BOTTOMLEFT", 2, 2)
		grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
		grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
		grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
		grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing() end)
		R.transfer = f
	end
	local f = R.transfer
	f.key = key
	if mode == "export" then
		local str, err = md.ExportCustom(key)
		if not str then
			ns:Print(err or "There is no custom route to export yet. Use Edit Route and add some stops first.")
			return
		end
		f.title:SetText("Export Route")
		f.hint:SetText("Press Ctrl+C to copy this route string and share it.")
		f.editBox:SetText(str)
		f.editBox:HighlightText()
		f.action:SetText("Select All")
		f.action:SetScript("OnClick", function() f.editBox:SetFocus() f.editBox:HighlightText() end)
	else
		f.title:SetText("Import Route")
		f.hint:SetText("Paste a Xius Maps / Xius Instances route string below, then click Import.")
		f.editBox:SetText("")
		f.action:SetText("Import")
		f.action:SetScript("OnClick", function()
			local ok, importedKey = md.ImportCustom(f.editBox:GetText())
			if ok then
				ns:Print("Route imported.")
				f:Hide()
				if importedKey and importedKey ~= CurrentKey() then mod.OpenInstanceByKey(importedKey) end
				Refresh()
			else
				ns:Print("Import failed: " .. tostring(importedKey or "invalid route string"))
			end
		end)
	end
	f:Show()
	f.editBox:SetFocus()
end

--------------------------------------------------------------------------------
-- The drawer: Route tab (checklist and tools)
--------------------------------------------------------------------------------

local function FloorTag(md, stop, currentID)
	if not stop.floor or stop.floor == currentID then return "" end
	return "|cff998866" .. (md.GetFloorName(stop.floor) or "") .. "|r"
end

local function JumpToFloor(key, floorID)
	local view, md = View(), MD()
	local map = ViewMap(view)
	if not (view and md and map and floorID) then return end
	local idx = md.NativeFloorIndex(map, key, floorID)
	if idx and idx ~= view.floor and mod.ShowDungeonFloor then mod.ShowDungeonFloor(idx) end
end

function mod.FillRouteSide(_, inst, items, Text)
	local md = MD()
	local view = View()
	if not md then
		Text("|cff998866The route engine is not loaded.|r")
		return
	end
	local key = CurrentKey(view)
	if not key then
		Text("|cff998866No route data is registered for " .. S.InstanceName(inst) .. " yet.|r")
		return
	end
	local currentID = CurrentFloorID(view)
	local isCustom = md.IsCustomActive(key)
	local route = md.GetActiveRoute(key) or {}
	local stops = route.stops or {}
	local total, done = 0, 0
	for i, stop in ipairs(stops) do
		if NUMBERED[stop.kind] then
			total = total + 1
			if md.IsStopDone(key, i) then done = done + 1 end
		end
	end
	local routeName = isCustom and "Custom route" or (md.LocText(route, "name") or md.GetPresetName(route) or "Default route")
	Text(("|cffffd100%s|r\n|cff998866%s  -  %d / %d done|r"):format(md.GetDungeonName(key), routeName, done, total))
	if view and view.floor and not currentID then
		Text("|cff998866This floor has no stops in the route.|r")
	end

	-- built-in route presets (several run styles for one dungeon): one button cycles them
	if md.HasRoutePresets(key) and not isCustom then
		local presets = md.GetRoutePresets(key)
		local active = md.GetActivePresetId(key)
		local at = 1
		for i, p in ipairs(presets) do if p.id == active then at = i end end
		items[#items + 1] = { kind = "button", wide = true, "Route: " .. (presets[at] and presets[at].name or "Default"),
			click = function()
				local nextPreset = presets[at % #presets + 1]
				if nextPreset then md.SetActivePreset(key, nextPreset.id) end
				Refresh()
			end }
	end

	items[#items + 1] = { kind = "button", half = true,
		R.editMode and "|cff55ff55Edit Route: ON|r" or "Edit Route: OFF",
		click = function()
			R.editMode = not R.editMode
			if R.editMode then EnsureCustom(key) end
			Refresh()
		end }
	items[#items + 1] = { kind = "button", half = true,
		isCustom and "Use Default Route" or "Use Custom Route",
		click = function()
			if isCustom then
				R.editMode = false
				md.SetRouteSource(key, "default")
			else
				EnsureCustom(key)
			end
			Refresh()
		end }
	if R.editMode then
		Text("|cffe6c27aEditing:|r click a boss pin to add or remove it, click the map to drop a waypoint, right-click a waypoint to delete it. In the list below: click removes a stop, Shift-click moves it earlier, Ctrl-click later.")
		items[#items + 1] = { kind = "button", half = true, "Copy Default Route",
			click = function() md.CopyDefaultToCustom(key) EnsureCustom(key) Refresh() end }
		items[#items + 1] = { kind = "button", half = true, "Clear Custom Route",
			click = function() md.ClearCustom(key) R.editMode = false Refresh() end }
	end
	items[#items + 1] = { kind = "button", half = true, "Export Route", click = function() ShowTransferDialog("export", key) end }
	items[#items + 1] = { kind = "button", half = true, "Import Route", click = function() ShowTransferDialog("import", key) end }
	items[#items + 1] = { kind = "button", wide = true, "Reset Route Progress",
		click = function() md.ResetProgress(key) Refresh() end }

	Text(" ")
	Text("|cffe6c27aRoute stops|r  " .. R.LEGEND_LINE)
	if total == 0 then
		Text("|cff998866No stops in this route yet.|r")
		return
	end
	local step, _, current = md.GetRouteStep(key)
	local activeIndex = current and current.index
	for i, stop in ipairs(stops) do
		if NUMBERED[stop.kind] then
			local isDone = md.IsStopDone(key, i)
			local isOpt = R.IsOptionalStop(md, stop)
			local box = isDone and "|TInterface\\Buttons\\UI-CheckBox-Check:14|t" or "|TInterface\\Buttons\\UI-CheckBox-Up:14|t"
			local dot = isDone and R.SWATCH_DONE or (isOpt and R.SWATCH_OPT or R.SWATCH_REQ)
			local color = isDone and "|cff4ade80" or (i == activeIndex and "|cffffd100" or (isOpt and "|cff67e8f9" or "|cffffffff"))
			local order = md.GetStopOrder(key, i) or i
			local name = StopName(md, stop)
			local floorTag = FloorTag(md, stop, currentID)
			local rightTag = isDone and "|cff4ade80Done|r" or (isOpt and "|cff67e8f9Optional|r" or floorTag)
			if not isDone and isOpt and floorTag ~= "" then
				rightTag = "|cff67e8f9Opt|r " .. floorTag
			end
			items[#items + 1] = {
				kind = "row",
				("%s %s %s%d. %s|r"):format(box, dot, color, order, name),
				right = rightTag,
				click = function()
					if R.editMode and stop.customRef then
						local entry = stop.customRef.entry
						if IsShiftKeyDown() then md.MoveCustomStop(key, entry, -1)
						elseif IsControlKeyDown() then md.MoveCustomStop(key, entry, 1)
						else md.RemoveCustomStop(key, entry) end
					elseif IsShiftKeyDown() then
						JumpToFloor(key, stop.floor)
						return
					else
						md.ToggleStopDone(key, i)
					end
					Refresh()
				end,
				tip = function(owner)
					GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
					GameTooltip:AddLine(("%d. %s"):format(order, name), 1, 0.82, 0)
					GameTooltip:AddLine(isOpt and "|cff67e8f9Optional Boss|r" or "|cffffd100Required Boss|r", 0.85, 0.85, 0.85)
					local note = md.LocText(stop, "note")
					if note and note ~= "" then GameTooltip:AddLine(note, 0.9, 0.9, 0.9, true) end
					if stop.floor then GameTooltip:AddLine(md.GetFloorName(stop.floor), 0.6, 0.6, 0.6) end
					GameTooltip:Show()
				end,
			}
		end
	end
end

--------------------------------------------------------------------------------
-- The drawer: Bosses tab and Loot tab
--------------------------------------------------------------------------------

local function BossList(md, key)
	local list = {}
	for _, e in ipairs(md.GetBossStops(key) or {}) do
		if e.stop.kind ~= "waypoint" then list[#list + 1] = e end
	end
	return list
end

function mod.FillBossesSide(_, inst, items, Text)
	local md, view = MD(), View()
	local key = CurrentKey(view)
	if not (md and key) then return false end
	local bosses = BossList(md, key)
	if #bosses == 0 then return false end
	Text(R.LEGEND_LINE)
	local currentID = CurrentFloorID(view)
	for n, e in ipairs(bosses) do
		local stop = e.stop
		local isDone = md.IsStopDone(key, e.index)
		local isOpt = R.IsOptionalStop(md, stop)
		local dot = isDone and R.SWATCH_DONE or (isOpt and R.SWATCH_OPT or R.SWATCH_REQ)
		local nameColor = isDone and "|cff4ade80" or (isOpt and "|cff67e8f9" or "|cffffffff")
		local name = StopName(md, stop)
		local rightTag = isDone and "|cff4ade80Defeated|r" or (isOpt and "|cff67e8f9Optional|r" or FloorTag(md, stop, currentID))
		items[#items + 1] = {
			kind = "row",
			("%s |cff998866%d.|r %s%s|r"):format(dot, md.GetStopOrder(key, e.index) or n, nameColor, name),
			right = rightTag,
			click = function()
				JumpToFloor(key, stop.floor)
				SelectStop(key, e.index)
			end,
			tip = function(owner)
				GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
				GameTooltip:AddLine(name, 1, 0.82, 0)
				GameTooltip:AddLine(isOpt and "|cff67e8f9Optional Boss|r" or "|cffffd100Required Boss|r", 0.85, 0.85, 0.85)
				GameTooltip:AddLine("Click: details and loot", 0.6, 0.85, 1)
				GameTooltip:Show()
			end,
		}
	end
	if mod.DungeonJournalPage and mod.DungeonJournalPage(inst) then
		items[#items + 1] = { kind = "button", wide = true, "Open in Dungeon Journal",
			click = function() mod.OpenDungeonJournal(inst) end }
	end
	return true
end

local function ItemRow(loot, it)
	local display = loot.GetItemDisplay(it.itemID, it.name)
	local r, g, b = loot.QualityColor(display.quality)
	local icon = display.icon and ("|T%s:14|t "):format(tostring(display.icon)) or ""
	local color = ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
	local right = loot.FormatDrop(it.dropRate) or ""
	if it.tag and it.tag ~= "" then right = right ~= "" and (right .. " " .. it.tag) or it.tag end
	return {
		kind = "row",
		icon .. color .. (display.name or it.name or "?") .. "|r",
		right = right ~= "" and ("|cffbbbbbb" .. right .. "|r") or nil,
		click = function()
			if IsShiftKeyDown() and _G.ChatEdit_InsertLink then
				local link = loot.GetItemLink(it.itemID, it.name)
				if link then _G.ChatEdit_InsertLink(link) end
			end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
			if it.itemID then GameTooltip:SetHyperlink("item:" .. it.itemID) else GameTooltip:AddLine(it.name or "?") end
			GameTooltip:AddLine("Shift-click: link in chat", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end,
	}
end

function mod.FillLootSide(_, inst, items, Text)
	local instNS, md, view = Inst(), MD(), View()
	local loot = instNS and instNS.Loot
	local key = CurrentKey(view)
	if not (loot and md and key) then return false end
	-- (the loot window refreshes once item data arrives from the server)
	if loot.onRefresh ~= R.lootRefresh then
		local previous = loot.onRefresh
		R.lootRefresh = function()
			if previous then pcall(previous) end
			if ViewShown() and mod.db.dungeonTab == "loot" and mod.FillDungeonSide then mod.FillDungeonSide() end
		end
		loot.onRefresh = R.lootRefresh
	end
	local bosses = BossList(md, key)
	if #bosses == 0 then return false end
	local sel = R.selected
	local picked
	if sel and sel.key == key then
		for _, e in ipairs(bosses) do if e.index == sel.index then picked = e end end
	end
	if not picked then
		Text("|cffe6c27aPick a boss to see its details and loot:|r")
		for n, e in ipairs(bosses) do
			local name = StopName(md, e.stop)
			items[#items + 1] = {
				kind = "row",
				("|cff998866%d.|r  %s"):format(md.GetStopOrder(key, e.index) or n, name),
				right = md.IsStopDone(key, e.index) and "|cff66cc66Defeated|r" or nil,
				click = function() SelectStop(key, e.index) end,
			}
		end
		return true
	end
	local stop = picked.stop
	local name = StopName(md, stop)
	local isDone = md.IsStopDone(key, picked.index)
	items[#items + 1] = { kind = "button", half = true, "< All Bosses", click = function() R.selected = nil Refresh() end }
	items[#items + 1] = { kind = "button", half = true, "Show on Map", click = function() JumpToFloor(key, stop.floor) end }
	Text(("|cffffd100%s|r\n|cff998866%s  -  %s|r"):format(name, KIND_LABEL[stop.kind] or "Boss", stop.floor and md.GetFloorName(stop.floor) or ""))
	local note = md.LocText(stop, "note")
	if note and note ~= "" then Text(note) end
	-- Include Forever dungeon guide tactics & fallback loot when available.
	local guideBoss
	local guide = instNS and instNS.DungeonGuides and instNS.DungeonGuides[key]
	if guide and type(guide.bosses) == "table" then
		local want = Norm(stop.name or name)
		for _, gb in ipairs(guide.bosses) do
			if Norm(gb.name) == want then guideBoss = gb break end
		end
	end
	if guideBoss then
		if guideBoss.summonNote and guideBoss.summonNote ~= "" then
			Text("|cff66ccffSummon:|r " .. guideBoss.summonNote)
		end
		if type(guideBoss.mechanics) == "table" and #guideBoss.mechanics > 0 then
			Text("|cffe6c27aTactics|r")
			for _, m in ipairs(guideBoss.mechanics) do Text("|cffcccccc• " .. m .. "|r") end
		end
	end
	items[#items + 1] = { kind = "button", wide = true, isDone and "Mark as Not Defeated" or "Mark as Defeated",
		click = function() md.ToggleStopDone(key, picked.index) Refresh() end }
	Text(" ")
	Text("|cffe6c27aLoot|r")
	local res = loot.Resolve({ dungeonKey = key, stop = stop, boss = guideBoss })
	if not res or not res.items or #res.items == 0 then
		Text("|cff998866" .. (loot.EMPTY or "No loot data found for this boss.") .. "|r")
		if not (loot.IsAvailable and loot.IsAvailable()) then
			Text("|cff998866" .. (loot.HELP or "Install AtlasLoot for live loot tables.") .. "|r")
		end
		return true
	end
	for _, it in ipairs(res.items) do items[#items + 1] = ItemRow(loot, it) end
	return true
end

--------------------------------------------------------------------------------
-- Standardized Second-Row Navigation Bar (#111318 / #FFD100, x >= 56)
-- Shared across Exterior World/Zone view and Interior Dungeon/Raid view:
--   [World] -> [Continent v] -> [Zone / Instance v] -> [< Floor 1/2 >] + [Back to <Parent Zone>]
--------------------------------------------------------------------------------

local function LevelTag(entry)
	if entry.minLvl and entry.minLvl > 0 then
		if entry.maxLvl and entry.maxLvl > entry.minLvl then return ("|cff998866%d-%d|r"):format(entry.minLvl, entry.maxLvl) end
		return ("|cff998866%d|r"):format(entry.minLvl)
	end
	return ""
end

local function HideNavMenus()
	if R.contMenu then R.contMenu:Hide() end
	if R.zoneMenu then R.zoneMenu:Hide() end
	if R.floorMenu then R.floorMenu:Hide() end
end

local function MuteBlizzardNavBar(worldMap, mute)
	local native = worldMap and worldMap.NavBar
	if not native then return end
	local curAlpha = native.GetAlpha and ns.Safe.Number(ns.Safe.Call(native.GetAlpha, native))
	if mute then
		if curAlpha ~= 0 then pcall(native.SetAlpha, native, 0) end
		if native.EnableMouse then pcall(native.EnableMouse, native, false) end
	else
		if curAlpha ~= 1 then pcall(native.SetAlpha, native, 1) end
		if native.EnableMouse then pcall(native.EnableMouse, native, true) end
	end
end

local function NormalizeMapHierarchy()
	if not mod.CurrentMapHierarchy then
		return nil, nil, nil, nil, true
	end
	local a, b, c = mod.CurrentMapHierarchy()
	if type(a) == "table" then
		return a.continentID, a.continentName, a.zoneID, a.zoneName, a.isWorld and true or false
	end
	local mapID = ns.Safe.Number(a)
	local contInfo = type(b) == "table" and b or nil
	local zoneInfo = type(c) == "table" and c or nil
	local contID = contInfo and contInfo.mapID or nil
	local contName = contInfo and contInfo.name or nil
	local zoneID = zoneInfo and zoneInfo.mapID or nil
	local zoneName = zoneInfo and zoneInfo.name or nil
	local isWorld = (mapID == S.WORLD) or (not contID and not zoneID)
	return contID, contName, zoneID, zoneName, isWorld
end

local function CurrentHierarchy()
	local view = View()
	if ViewShown() and view and view.inst then
		local contID, contName, zoneID, zoneName
		if view.fromU and view.fromV and S.ChainAt then
			local chain = S.ChainAt(view.fromU, view.fromV)
			if chain then
				for _, id in ipairs(chain) do
					local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
					if info then
						if info.mapType == Enum.UIMapType.Continent then contID, contName = id, info.name
						elseif info.mapType == Enum.UIMapType.Zone then zoneID, zoneName = id, info.name end
					end
				end
			end
		end
		if not contID then
			local instName = S.InstanceName(view.inst)
			local catEntry = ResolveEntry(instName) or (view.inst[1] and view.inst[1] > 0 and ResolveEntry(view.inst[1]))
			if catEntry then
				contID = catEntry.continentID
				contName = catEntry.continentName
				if not zoneID then zoneID, zoneName = catEntry.zoneID, catEntry.zoneName end
			end
		end
		if not contID and mod.CurrentMapHierarchy then
			local cID, cName, zID, zName = NormalizeMapHierarchy()
			contID, contName = cID, cName
			if not zoneName then zoneID, zoneName = zID, zName end
		end
		if contID and not contName and C_Map and C_Map.GetMapInfo then
			local info = C_Map.GetMapInfo(contID)
			if info then contName = info.name end
		end
		if contID then
			mod._navContID = contID
			if zoneID then mod._navZoneID = zoneID end
		end
		return {
			inDungeon = true,
			isWorld = false,
			continentID = contID,
			continentName = contName or "Continent",
			zoneID = zoneID,
			zoneName = zoneName,
			instanceName = S.InstanceName(view.inst),
		}
	end
	if mod.CurrentMapHierarchy then
		local contID, contName, zoneID, zoneName, isWorld = NormalizeMapHierarchy()
		return {
			inDungeon = false,
			isWorld = isWorld,
			continentID = contID,
			continentName = (not isWorld and contName) or "Continent",
			zoneID = zoneID,
			zoneName = zoneName,
		}
	end
	return { inDungeon = false, isWorld = true, continentName = "Continent", zoneName = "Zone / Instance" }
end

local function OpenContinentMenu(anchor)
	if not (R.worldMap and ns.Look and ns.Look.CreateDropdownMenu) then return end
	HideNavMenus()
	if not R.contMenu then
		R.contMenu = ns.Look:CreateDropdownMenu(R.worldMap, "XiusMapsNavContinentMenu", 210, 300)
	end
	local hier = CurrentHierarchy()
	-- Only list continents here; standalone [World] button on the left handles Azeroth World view.
	local items = {}
	local list = mod.ListContinents and mod.ListContinents() or {}
	for _, c in ipairs(list) do
		items[#items + 1] = {
			kind = "entry",
			text = c.name,
			active = (hier.continentID == c.mapID),
			click = function()
				if ViewShown() and mod.CloseDungeonView then mod.CloseDungeonView() end
				if mod.NavigateToMap then mod.NavigateToMap(c.mapID) end
				if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
			end,
		}
	end
	R.contMenu:OpenFor(anchor, items)
end

local function OpenZoneInstanceMenu(anchor)
	if not (R.worldMap and ns.Look and ns.Look.CreateDropdownMenu) then return end
	HideNavMenus()
	if not R.zoneMenu then
		R.zoneMenu = ns.Look:CreateDropdownMenu(R.worldMap, "XiusMapsNavZoneMenu", 270, 390)
	end
	local hier = CurrentHierarchy()
	local cat = BuildCatalog()
	local items = {}
	if ViewShown() then
		items[#items + 1] = {
			kind = "action",
			text = "|cffffd100< Back to World Map|r",
			click = function()
				if mod.CloseDungeonView then mod.CloseDungeonView() end
			end,
		}
	end
	local here = mod.InstanceHere and mod.InstanceHere()
	if here then
		items[#items + 1] = {
			kind = "action",
			text = "|cff55ff55Current: " .. S.InstanceName(here) .. "|r",
			click = function() mod.OpenInstanceByKey() end,
		}
	end
	-- Zones strictly filtered by selected continent (or all continents when zoomed out to Azeroth World view)
	local filterCont = hier.continentID
	local zones = mod.ListZonesForContinent and mod.ListZonesForContinent(filterCont) or {}
	if #zones > 0 then
		items[#items + 1] = { kind = "header", text = filterCont and ("ZONES - " .. (hier.continentName or ""):upper()) or "ZONES" }
		for _, z in ipairs(zones) do
			items[#items + 1] = {
				kind = "entry",
				text = z.name,
				active = (not hier.inDungeon and hier.zoneID == z.mapID),
				click = function()
					if ViewShown() and mod.CloseDungeonView then mod.CloseDungeonView() end
					if mod.NavigateToMap then mod.NavigateToMap(z.mapID) end
					if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
				end,
			}
		end
	end

	-- Filter dungeons & raids strictly to the selected continent when one is active
	local zoneInsts, contDungeons, contRaids, shownInZone = {}, {}, {}, {}
	local activeZoneID = hier.zoneID
	for _, e in ipairs(cat.dungeons) do
		if not filterCont or e.continentID == filterCont then
			if activeZoneID and R.EntryInZone(e, activeZoneID) then
				zoneInsts[#zoneInsts + 1] = e
				shownInZone[e] = true
			else
				contDungeons[#contDungeons + 1] = e
			end
		end
	end
	for _, e in ipairs(cat.raids) do
		if not filterCont or e.continentID == filterCont then
			if activeZoneID and R.EntryInZone(e, activeZoneID) then
				zoneInsts[#zoneInsts + 1] = e
				shownInZone[e] = true
			else
				contRaids[#contRaids + 1] = e
			end
		end
	end

	-- Prioritize active zone's dungeons/raids at the top of the instance section
	if #zoneInsts > 0 then
		local zHeader = hier.zoneName and ("INSTANCES - " .. hier.zoneName:upper()) or "INSTANCES IN ZONE"
		items[#items + 1] = { kind = "header", text = zHeader }
		for _, e in ipairs(zoneInsts) do
			items[#items + 1] = {
				kind = "entry",
				text = e.name,
				right = LevelTag(e),
				active = (hier.inDungeon and hier.instanceName == e.name),
				click = function()
					R.lastInst = e.inst
					if e.continentID then mod._navContID = e.continentID end
					if e.zoneID then mod._navZoneID = e.zoneID end
					if mod.OpenDungeonInst then mod.OpenDungeonInst(e.inst, e.pin) end
					if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
				end,
			}
		end
	end

	if #contDungeons > 0 then
		items[#items + 1] = { kind = "header", text = filterCont and ("DUNGEONS - " .. (hier.continentName or ""):upper()) or "DUNGEONS" }
		for _, e in ipairs(contDungeons) do
			items[#items + 1] = {
				kind = "entry",
				text = e.name,
				right = LevelTag(e),
				active = (hier.inDungeon and hier.instanceName == e.name),
				click = function()
					R.lastInst = e.inst
					if e.continentID then mod._navContID = e.continentID end
					if e.zoneID then mod._navZoneID = e.zoneID end
					if mod.OpenDungeonInst then mod.OpenDungeonInst(e.inst, e.pin) end
					if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
				end,
			}
		end
	end

	if #contRaids > 0 then
		items[#items + 1] = { kind = "header", text = filterCont and ("RAIDS - " .. (hier.continentName or ""):upper()) or "RAIDS" }
		for _, e in ipairs(contRaids) do
			items[#items + 1] = {
				kind = "entry",
				text = e.name,
				right = LevelTag(e),
				active = (hier.inDungeon and hier.instanceName == e.name),
				click = function()
					R.lastInst = e.inst
					if e.continentID then mod._navContID = e.continentID end
					if e.zoneID then mod._navZoneID = e.zoneID end
					if mod.OpenDungeonInst then mod.OpenDungeonInst(e.inst, e.pin) end
					if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
				end,
			}
		end
	end
	R.zoneMenu:OpenFor(anchor, items)
end

local function OpenFloorMenu(anchor)
	local view = View()
	if not (R.worldMap and view and view.floors and #view.floors > 1 and ns.Look and ns.Look.CreateDropdownMenu) then return end
	HideNavMenus()
	if not R.floorMenu then
		R.floorMenu = ns.Look:CreateDropdownMenu(R.worldMap, "XiusMapsNavFloorMenu", 220, 300)
	end
	local items = { { kind = "header", text = "FLOORS" } }
	for i = 1, #view.floors do
		local fname = view.FloorName and view.FloorName(i) or ("Floor " .. i)
		items[#items + 1] = {
			kind = "entry",
			text = fname,
			right = ("|cff998866%d/%d|r"):format(i, #view.floors),
			active = (i == view.floor),
			click = function()
				if mod.ShowDungeonFloor then mod.ShowDungeonFloor(i) end
			end,
		}
	end
	R.floorMenu:OpenFor(anchor, items)
end

local function LayoutUnifiedNavBar()
	local nav = R.nav
	local worldMap = R.worldMap
	if not (nav and nav.bar and worldMap) then return end
	local bar = nav.bar
	local padOn = mod.PadViewOn and mod.PadViewOn()
	local show = worldMap:IsShown() and mod.enabled and not padOn
	bar:SetShown(show)
	MuteBlizzardNavBar(worldMap, show)
	if not show then HideNavMenus() return end

	-- Keep bar cleanly layered over Blizzard's NavBar without covering the portrait ring (x >= 56)
	local native = worldMap.NavBar
	local border = worldMap.BorderFrame
	local strata = (native and native.GetFrameStrata and ns.Safe.String(ns.Safe.Call(native.GetFrameStrata, native)))
		or (border and border.GetFrameStrata and ns.Safe.String(ns.Safe.Call(border.GetFrameStrata, border)))
		or (worldMap.GetFrameStrata and ns.Safe.String(ns.Safe.Call(worldMap.GetFrameStrata, worldMap)))
	local natLvl = (native and native.GetFrameLevel and ns.Safe.Number(ns.Safe.Call(native.GetFrameLevel, native), 0)) or 0
	local mapLvl = (worldMap.GetFrameLevel and ns.Safe.Number(ns.Safe.Call(worldMap.GetFrameLevel, worldMap), 0)) or 0
	local baseLvl = math.max(natLvl + 25, mapLvl + 40)
	if strata and bar:GetFrameStrata() ~= strata then bar:SetFrameStrata(strata) end
	if bar:GetFrameLevel() ~= baseLvl then bar:SetFrameLevel(baseLvl) end

	-- Anchor bar strictly clear of portrait ring (x = 60 >= 56) and spanning to ScrollContainer right edge (or frame right)
	local CH = ns.Look.CHROME
	bar:ClearAllPoints()
	local scRight = worldMap.ScrollContainer
	if scRight and scRight.IsShown and scRight:IsShown() then
		bar:SetPoint("TOPLEFT", worldMap, "TOPLEFT", CH.NAV_LEFT, CH.NAV_TOP)
		bar:SetPoint("RIGHT", scRight, "RIGHT", -4, 0)
	else
		bar:SetPoint("TOPLEFT", worldMap, "TOPLEFT", CH.NAV_LEFT, CH.NAV_TOP)
		bar:SetPoint("TOPRIGHT", worldMap, "TOPRIGHT", CH.NAV_RIGHT, CH.NAV_TOP)
	end

	local barW = ns.Safe.Width(bar)
	if not barW or barW < 160 then return end

	local inDungeon = ViewShown()
	local view = View()
	local hier = CurrentHierarchy()

	-- Update labels and active states: keep active continent name displayed whenever
	-- viewing that continent OR any zone/dungeon belonging to it ("Continent" only at World view).
	local contLabel = (not hier.isWorld and hier.continentName) or "Continent"
	nav.worldBtn:SetActive(not inDungeon and hier.isWorld)
	nav.contBtn:SetLabel(contLabel, 88, 175)
	nav.contBtn:SetActive(hier.continentID ~= nil)
	local zoneLabel = inDungeon and (hier.instanceName or "Instance") or (hier.zoneName or "Zone / Instance")
	nav.zoneBtn:SetLabel(zoneLabel, 110, 220)
	nav.zoneBtn:SetActive(inDungeon or (hier.zoneID ~= nil))

	local numFloors = (inDungeon and view and view.floors) and #view.floors or 0
	local multiFloor = inDungeon and numFloors > 1
	-- Only display the Floor selector when the instance actually has multiple floors;
	-- single-floor instances already show their name in nav.zoneBtn (avoiding a duplicate dropdown).
	local showFloor = multiFloor

	if showFloor then
		local cur = view.floor or 1
		local fName = view.FloorName and view.FloorName(cur) or ("Floor " .. cur)
		local floorText = multiFloor and ("%s  %d/%d"):format(fName, cur, numFloors) or fName
		nav.floorBtn:SetLabel(floorText, 92, 210)
		nav.floorBtn:SetActive(true)
	end

	if inDungeon then
		local parentZone = (view and view.backZoneName) or hier.zoneName
		local backText = parentZone and ("Back to " .. parentZone) or "Back to World"
		nav.backBtn:SetLabel(backText, 86, 195)
	end

	-- Optional Drawer toggle when not docked inside visible QuestLog
	local log = worldMap.QuestLog
	local dockedInLog = (not padOn) and log and log:IsVisible() and true or false
	local showDrawerBtn = inDungeon and (not dockedInLog)
	if showDrawerBtn then
		local open = mod.db.dungeonDrawer ~= false
		nav.drawerBtn:SetLabel(open and "Panel >" or "< Panel", 64, 86)
		nav.drawerBtn:SetActive(open)
	end

	nav.prevFloor:SetShown(multiFloor)
	nav.floorBtn:SetShown(showFloor)
	nav.nextFloor:SetShown(multiFloor)
	nav.backBtn:SetShown(inDungeon)
	nav.drawerBtn:SetShown(showDrawerBtn)

	-- Compute non-overlapping widths cleanly inside barW
	local gap = 5
	local padL, padR = 6, 6
	local worldW = 54
	nav.worldBtn:SetWidth(worldW)
	local drawerW = showDrawerBtn and (ns.Safe.Width(nav.drawerBtn, 70) or 70) or 0
	local rightReserve = showDrawerBtn and (drawerW + gap) or 0
	local avail = barW - padL - padR - worldW - gap - rightReserve

	local contW = ns.Safe.Width(nav.contBtn, 110) or 110
	local zoneW = ns.Safe.Width(nav.zoneBtn, 140) or 140
	local prevW = multiFloor and 24 or 0
	local nextW = multiFloor and 24 or 0
	local floorW = showFloor and (ns.Safe.Width(nav.floorBtn, 130) or 130) or 0
	local backW = inDungeon and (ns.Safe.Width(nav.backBtn, 120) or 120) or 0

	if inDungeon then
		local fixedGaps = gap * (2 + (showFloor and 1 or 0) + (multiFloor and 2 or 0))
		local fixedArrows = prevW + nextW
		local flexBudget = math.max(240, avail - fixedGaps - fixedArrows)
		local totalFlex = contW + zoneW + floorW + backW
		if totalFlex > flexBudget and totalFlex > 0 then
			local scale = flexBudget / totalFlex
			contW = math.max(66, math.floor(contW * scale))
			zoneW = math.max(82, math.floor(zoneW * scale))
			if showFloor then floorW = math.max(76, math.floor(floorW * scale)) end
			backW = math.max(74, math.floor(backW * scale))
			-- Second-pass clamp if minimums still exceed flexBudget
			local sum = contW + zoneW + (showFloor and floorW or 0) + backW
			if sum > flexBudget then
				local trim = sum - flexBudget
				local cutBack = math.min(math.max(0, backW - 60), math.ceil(trim * 0.4))
				backW = backW - cutBack
				trim = trim - cutBack
				local cutCont = math.min(math.max(0, contW - 56), math.ceil(trim * 0.5))
				contW = contW - cutCont
				trim = trim - cutCont
				if trim > 0 and showFloor then
					local cutFloor = math.min(math.max(0, floorW - 64), trim)
					floorW = floorW - cutFloor
					trim = trim - cutFloor
				end
				if trim > 0 then zoneW = math.max(64, zoneW - trim) end
			end
		end
	else
		local flexBudget = math.max(160, avail - gap)
		if contW + zoneW > flexBudget then
			local scale = flexBudget / (contW + zoneW)
			contW = math.max(78, math.floor(contW * scale))
			zoneW = math.max(96, math.floor(zoneW * scale))
		end
	end

	nav.contBtn:SetWidth(contW)
	nav.zoneBtn:SetWidth(zoneW)
	if showFloor then nav.floorBtn:SetWidth(floorW) end
	if inDungeon then nav.backBtn:SetWidth(backW) end

	-- Anchor left-to-right with zero overlap
	local prev = nav.worldBtn
	prev:ClearAllPoints()
	prev:SetPoint("LEFT", bar, "LEFT", padL, 0)

	nav.contBtn:ClearAllPoints()
	nav.contBtn:SetPoint("LEFT", prev, "RIGHT", gap, 0)
	prev = nav.contBtn

	nav.zoneBtn:ClearAllPoints()
	nav.zoneBtn:SetPoint("LEFT", prev, "RIGHT", gap, 0)
	prev = nav.zoneBtn

	if multiFloor then
		nav.prevFloor:ClearAllPoints()
		nav.prevFloor:SetPoint("LEFT", prev, "RIGHT", gap, 0)
		prev = nav.prevFloor
	end
	if showFloor then
		nav.floorBtn:ClearAllPoints()
		nav.floorBtn:SetPoint("LEFT", prev, "RIGHT", multiFloor and 2 or gap, 0)
		prev = nav.floorBtn
	end
	if multiFloor then
		nav.nextFloor:ClearAllPoints()
		nav.nextFloor:SetPoint("LEFT", prev, "RIGHT", 2, 0)
		prev = nav.nextFloor
	end
	if inDungeon then
		nav.backBtn:ClearAllPoints()
		nav.backBtn:SetPoint("LEFT", prev, "RIGHT", gap, 0)
	end
	if showDrawerBtn then
		nav.drawerBtn:ClearAllPoints()
		nav.drawerBtn:SetPoint("RIGHT", bar, "RIGHT", -padR, 0)
	end
end

local function CreateUnifiedNavBar(worldMap)
	if R.nav or not (worldMap and ns.Look and ns.Look.CreateNavBar) then return end
	R.worldMap = worldMap
	local Look = ns.Look
	local bar = Look:CreateNavBar(worldMap, "XiusMapsUnifiedNavBar")

	local worldBtn = Look:CreateNavButton(bar, "World", {
		name = "XiusMapsNavWorldButton",
		onClick = function()
			HideNavMenus()
			if ViewShown() and mod.CloseDungeonView then mod.CloseDungeonView() end
			if mod.NavigateToMap then mod.NavigateToMap(S.WORLD) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
			GameTooltip:SetText("World Map", 1, 0.82, 0)
			GameTooltip:AddLine("Return to the full Azeroth world map.", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	local contBtn = Look:CreateNavButton(bar, "Continent", {
		name = "XiusMapsNavContinentButton",
		dropdown = true,
		onClick = function(self)
			if R.contMenu and R.contMenu:IsShown() then R.contMenu:Hide() else OpenContinentMenu(self) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
			GameTooltip:SetText("Continent", 1, 0.82, 0)
			GameTooltip:AddLine("Switch to another continent.", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	local zoneBtn = Look:CreateNavButton(bar, "Zone / Instance", {
		name = "XiusMapsNavZoneButton",
		dropdown = true,
		onClick = function(self)
			if R.zoneMenu and R.zoneMenu:IsShown() then R.zoneMenu:Hide() else OpenZoneInstanceMenu(self) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
			GameTooltip:SetText("Zones, Dungeons & Raids", 1, 0.82, 0)
			GameTooltip:AddLine("Jump to any zone or open any dungeon/raid map with its route, boss pins, and loot.", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	local prevFloor = Look:CreateNavButton(bar, "<", {
		name = "XiusMapsNavPrevFloorButton",
		height = 22,
		fontSize = 13,
		align = "CENTER",
		onClick = function()
			local view = View()
			if view and view.floor and mod.ShowDungeonFloor then mod.ShowDungeonFloor(view.floor - 1) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
			GameTooltip:SetText("Previous Floor", 1, 0.82, 0)
			GameTooltip:Show()
		end,
	})
	prevFloor:SetSize(24, 22)
	if prevFloor.Label then
		prevFloor.Label:ClearAllPoints()
		prevFloor.Label:SetPoint("CENTER", prevFloor, "CENTER", 0, 0)
		prevFloor.Label:SetText("<")
	end

	local floorBtn = Look:CreateNavButton(bar, "Floor 1/1", {
		name = "XiusMapsNavFloorButton",
		dropdown = true,
		onClick = function(self)
			if R.floorMenu and R.floorMenu:IsShown() then R.floorMenu:Hide() else OpenFloorMenu(self) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
			GameTooltip:SetText("Switch Dungeon Floor", 1, 0.82, 0)
			GameTooltip:AddLine("Select any floor of this dungeon or raid.", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	local nextFloor = Look:CreateNavButton(bar, ">", {
		name = "XiusMapsNavNextFloorButton",
		height = 22,
		fontSize = 13,
		align = "CENTER",
		onClick = function()
			local view = View()
			if view and view.floor and mod.ShowDungeonFloor then mod.ShowDungeonFloor(view.floor + 1) end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
			GameTooltip:SetText("Next Floor", 1, 0.82, 0)
			GameTooltip:Show()
		end,
	})
	nextFloor:SetSize(24, 22)
	if nextFloor.Label then
		nextFloor.Label:ClearAllPoints()
		nextFloor.Label:SetPoint("CENTER", nextFloor, "CENTER", 0, 0)
		nextFloor.Label:SetText(">")
	end

	local backBtn = Look:CreateNavButton(bar, "Back to World", {
		name = "XiusMapsNavBackButton",
		onClick = function()
			HideNavMenus()
			if mod.CloseDungeonView then mod.CloseDungeonView() end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
			GameTooltip:SetText("Back to Exterior Map", 1, 0.82, 0)
			GameTooltip:AddLine("Return to the parent zone on the World Map (or right-click / press Escape).", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	local drawerBtn = Look:CreateNavButton(bar, "Panel >", {
		name = "XiusMapsNavDrawerButton",
		onClick = function()
			mod.db.dungeonDrawer = mod.db.dungeonDrawer == false
			Click()
			if mod.RefreshDungeonDock then mod.RefreshDungeonDock() end
			LayoutUnifiedNavBar()
			if ns.NotifyOptions then ns.NotifyOptions() end
		end,
		tip = function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
			GameTooltip:SetText("Toggle Side Drawer", 1, 0.82, 0)
			GameTooltip:AddLine("Show or hide the Bosses, Route, and Loot drawer.", 0.85, 0.85, 0.85, true)
			GameTooltip:Show()
		end,
	})

	R.nav = {
		bar = bar,
		worldBtn = worldBtn,
		contBtn = contBtn,
		zoneBtn = zoneBtn,
		prevFloor = prevFloor,
		floorBtn = floorBtn,
		nextFloor = nextFloor,
		backBtn = backBtn,
		drawerBtn = drawerBtn,
	}
	R.worldBtn = zoneBtn
	R.placeButton = LayoutUnifiedNavBar
	mod.UpdateUnifiedNavBar = LayoutUnifiedNavBar

	local function SafeLayout()
		pcall(LayoutUnifiedNavBar)
	end
	local function Later()
		SafeLayout()
		if C_Timer and C_Timer.After then C_Timer.After(0, SafeLayout) end
	end
	worldMap:HookScript("OnShow", Later)
	worldMap:HookScript("OnHide", function()
		HideNavMenus()
		if R.nav and R.nav.bar then R.nav.bar:Hide() end
	end)
	worldMap:HookScript("OnSizeChanged", SafeLayout)
	if worldMap.ScrollContainer and worldMap.ScrollContainer.HookScript then
		worldMap.ScrollContainer:HookScript("OnSizeChanged", SafeLayout)
	end
	if worldMap.NavBar and worldMap.NavBar.HookScript then
		worldMap.NavBar:HookScript("OnSizeChanged", SafeLayout)
	end
	if worldMap.OnMapChanged then hooksecurefunc(worldMap, "OnMapChanged", Later) end
	if worldMap.Maximize then hooksecurefunc(worldMap, "Maximize", Later) end
	if worldMap.Minimize then hooksecurefunc(worldMap, "Minimize", Later) end
	if worldMap.SynchronizeDisplayState then hooksecurefunc(worldMap, "SynchronizeDisplayState", Later) end
	if worldMap.SetDisplayState then hooksecurefunc(worldMap, "SetDisplayState", Later) end
	if ns.API and ns.API.RegisterCallback then
		ns.API.RegisterCallback("XiusMaps_UnifiedNavBar", "XiusMaps_ViewChanged", function()
			if not (worldMap and worldMap:IsShown()) or ViewShown() then return end
			local h = CurrentHierarchy()
			local sig = (h.isWorld and "W" or "") .. ":" .. tostring(h.continentID or 0) .. ":" .. tostring(h.zoneID or 0)
			if R._lastNavSig ~= sig then
				R._lastNavSig = sig
				SafeLayout()
			end
		end)
	end
	SafeLayout()
end

--------------------------------------------------------------------------------
-- Following the game: floor changes, boss kills, route edits, Blizzard's own dungeon maps
--------------------------------------------------------------------------------

local function InstanceIDNow()
	local fn = Inst() and Inst().Fn
	if fn and fn.CurrentInstance then
		local inside, _, id = fn.CurrentInstance()
		return inside and id or nil
	end
end

local function WireEvents(worldMap)
	local instNS = Inst()
	if instNS and instNS.Fn and instNS.Fn.OnEvent then
		local function OnProgressOrRoute()
			local tracker = instNS.UI and instNS.UI.MinimapTracker
			if tracker and tracker.OnRouteProgressChanged then tracker.OnRouteProgressChanged() end
			Refresh()
		end
		instNS.Fn.OnEvent("ROUTE", OnProgressOrRoute)
		instNS.Fn.OnEvent("PROGRESS", OnProgressOrRoute)
		instNS.Fn.OnEvent("BOSS_KILL", OnProgressOrRoute)
		instNS.Fn.OnEvent("PORTRAIT", Refresh)
		instNS.Fn.OnEvent("ROOM", function()
			local view, md = View(), MD()
			if not (md and ViewShown() and view and view.inst and mod.InsideThisDungeon and mod.InsideThisDungeon(view.inst)) then return end
			local key = CurrentKey(view)
			local _, roomFloor = md.GetCurrentRoom and md.GetCurrentRoom(key)
			local map = ViewMap(view)
			if roomFloor and map and not md.IsManualFloor(key) then
				local idx = md.NativeFloorIndex(map, key, roomFloor)
				if idx and idx ~= view.floor and mod.ShowDungeonFloor then
					mod.ShowDungeonFloor(idx, true)
					return
				end
			end
			Refresh()
		end)
		instNS.Fn.OnEvent("PLAYER_POS", function()
			if ViewShown() then Refresh() end
		end)
		-- zoning or a new sub-zone inside the dungeon shown: the map follows the engine's floor (a floor the player
		-- picked by hand is kept: the engine holds it)
		instNS.Fn.OnEvent("ZONE", function()
			local view, md = View(), MD()
			if not (md and ViewShown() and view and view.inst and mod.InsideThisDungeon and mod.InsideThisDungeon(view.inst)) then return end
			local ctx = md.RefreshInstanceContext()
			local map = ViewMap(view)
			if ctx and ctx.inInstance and ctx.key and ctx.floor and map then
				local idx = md.NativeFloorIndex(map, ctx.key, ctx.floor)
				if idx and idx ~= view.floor and mod.ShowDungeonFloor then mod.ShowDungeonFloor(idx, true) end
			end
		end)
	end
	-- Blizzard's own dungeon map put up (a client that has them): the engine is told its dungeon and floor
	if worldMap and worldMap.OnMapChanged then
		hooksecurefunc(worldMap, "OnMapChanged", function()
			local md = MD()
			if not md or ViewShown() then return end
			local ok, rawId = pcall(worldMap.GetMapID, worldMap)
			local id = ok and ns.Safe.Number(rawId) or nil
			if not id then return end
			local key, floor = md.KeyForMapID(id, InstanceIDNow())
			if key then SyncSelected(key, floor, false) end
		end)
	end
end

function mod:SetupDungeonRoutes(worldMap)
	CreateUnifiedNavBar(worldMap)
	WireEvents(worldMap)
end
