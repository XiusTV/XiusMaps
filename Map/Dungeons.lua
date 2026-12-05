--------------------------------------------------------------------------------
-- Dungeons: their entrances on the map (ns.MapPlaces, from the game's tables), each with its level
-- range in the game's quest colours for you. Click one for its map (Blizzard's dungeon map, in the
-- same window; with several at one entrance, pick which), and back out the way you came: right-click,
-- the wheel past all the way out, or the card's Back puts the world back where you were.
-- On a dungeon's map, a card of what's in it: its bosses (the game's list, in its order) and, with
-- Questie, the quests for it. Questie knows no places inside dungeons, so they're listed, not pinned;
-- the bosses are pinned where Data/DungeonBosses.lua (or the placer, /xmap bosses) has them.
-- /xmap entrance <name>, standing in a portal: the line for tools/map-data/build.py's ENTRANCES.
--------------------------------------------------------------------------------

local _, ns = ...
local function Gold(line) return ns.GoldKeys and ns.GoldKeys(line) or line end   -- (a tooltip's keys in gold: Panel.lua)
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")
local Look, Safe, L = ns.Look, ns.Safe, ns.L
ns.WorldMap = mod               -- (the Instances engine, the Flight Map and Options reach the map module here)

local d = mod.defaults
d.dungeonDrawer = true          -- the dungeon map's side drawer (Bosses, Route, Loot) open beside the picture
d.dungeonMaps = true            -- the maps of dungeons and raids (off: the world map, and an entrance's card)
d.dungeonBosses = true          -- the card lists a dungeon's bosses
d.dungeonMinimap = false        -- dungeons' maps from the game's minimap pictures, where there are (else only where there's no other)
d.dungeonLoot = true            -- show the Loot tab alongside Bosses and Route in the docked drawer
d.entranceClick = "map"         -- clicking an entrance: "map" (its map here) or "journal" (its Dungeon Journal page, where it has one)
d.dungeonCard = true            -- the card open (false: folded to its title)
d.dungeonLevels = true          -- each entrance's level range under its icon
d.dungeonHints = 0              -- dungeon maps opened with the how-to-leave hint (it shows for the first few)
d.dungeonTab = "route"          -- the dungeon map's side panel: route (default), bosses, or loot
d.dungeonInside = true          -- the map opened inside a dungeon shows its map (off: as the game would)
d.entrances = {}                -- lines /xmap entrance recorded, to paste into build.py
d.bossPlaced = {}               -- bosses placed with /xmap bosses: [instance key][boss] = { floor, x, y }

local LOOK = {
	dungeon = { atlas = "dungeon", texture = "Interface\\Minimap\\ObjectIcons", size = 26 },
	raid = { atlas = "raid", texture = "Interface\\Minimap\\ObjectIcons", size = 26 },
}
-- the floor a wing opens on: its part of the dungeon's map (the game's names for the floors)
local WING_FLOORS = {
	["Dire Maul - East"] = "Warpwood Quarter", ["Dire Maul - West"] = "Capital Gardens", ["Dire Maul - North"] = "Gordok Commons",
	["Scarlet Monastery - Graveyard"] = "Graveyard", ["Scarlet Monastery - Library"] = "Library",
	["Scarlet Monastery - Armory"] = "Armory", ["Scarlet Monastery - Cathedral"] = "Cathedral",
}
-- client/journal names that differ from Places.lua's instance names (#289)
local NAME_ALIASES = {
	["Stormwind Stockade"] = { "The Stockade", "The Stockades", "Stockade" },
}
local CARD_W = 270

local map, sc, chooser, card
local entrancePins = {}
local byMap                     -- a dungeon's map (each floor) -> { insts = { ... }, u, v (its entrance) }
local returnTo                  -- the world as it was when a dungeon's map was opened: { u, v, zoom, maps = { [mapID] = true } }
local away = {}                 -- maps off the stitched world a dock has opened (Zephras Isle): [mapID] = true
local shownMap, lastMap         -- the map the window shows, and the one before it
local hiddenAt, hiddenWith      -- when the map last closed, and the view that was up then: { inst, its entrance's u, v, the floor }

local function MapsOn() return mod.db.dungeonMaps ~= false end   -- (Options' Dungeon maps)
mod.DungeonMapsOn = MapsOn

-- PadView.lua's controller view on: Blizzard's map is never changed from here then (that's Xius Maps' code
-- changing it, which taints the Gamepad UI), so a dungeon opens in Xius Maps' own view of it (its floors'
-- pictures, ns.MapDungeonMaps), not on Blizzard's map; and the side panel stays out of the quest log
-- (opening or docking into it would be Xius Maps' doing too)
local function PadView() return mod.PadViewOn and mod.PadViewOn() or false end

local function Places() return ns.MapPlaces or {} end

-- every entrance record Places.lua lists: { continent, x, y, { instance, ... } }
local function Groups() return Places().instances or {} end

local InstanceHere                -- (the dungeon you're in, as Places.lua has it: defined below)

-- an entrance's place on Azeroth's map (normalized): from world yards on its continent, or a spot on
-- a zone's map (Data/Places.lua's `map =`)
function S.EntranceAt(g)
	if g.map then
		if not S.Rect(g.map) then return end
		return mod.ToWorld(g.map, g[2], g[3])
	end
	return S.FromYards(g[1], g[2], g[3])
end

local function Range(inst)
	if not inst[4] or not mod.LevelColor then return end
	local code, range = mod.LevelColor(inst[4], inst[5] or inst[4])
	return code .. range .. "|r"
end

local Index

-- a dungeon's map: the game's kind, or one an entrance opens (a dungeon whose map is a micro map)
local function IsDungeonMap(mapID)
	local info = mapID and C_Map.GetMapInfo(mapID)
	if not info then return false end
	return info.mapType == Enum.UIMapType.Dungeon or (Index and Index()[mapID] ~= nil) or false
end

-- a dungeon's map in this client (Blizzard's, found by its name), every floor of it
local function BaseMap(inst)
	local real = GetRealZoneText and inst[1] > 0 and Safe.Call(GetRealZoneText, inst[1])
	local id = (real and real ~= "" and S.InstanceMap(real)) or S.InstanceMap(inst[2])
	if id then return id end
	for _, alt in ipairs(NAME_ALIASES[inst[2]] or {}) do
		id = S.InstanceMap(alt)
		if id then return id end
	end
end

local function Floors(id)
	local group = C_Map.GetMapGroupID and Safe.Call(C_Map.GetMapGroupID, id)
	if not group then return {} end
	local ok, floors = pcall(C_Map.GetMapGroupMembersInfo, group)
	return ok and type(floors) == "table" and floors or {}
end

local function MapsOf(id)
	local maps = { [id] = true }
	for _, f in ipairs(Floors(id)) do maps[f.mapID] = true end
	return maps
end

-- the map an instance opens on: its wing's floor where it has one
local function DungeonMap(inst)
	local id = BaseMap(inst)
	local floor = id and WING_FLOORS[inst[2]]
	if floor then
		for _, f in ipairs(Floors(id)) do
			if f.name == floor then return f.mapID end
		end
	end
	return id
end

-- which instances each dungeon map (and floor) is, and where it's entered
Index = function()
	if byMap then return byMap end
	byMap = {}
	local function add(inst, u, v)
		local id = BaseMap(inst)
		if not id then return end
		for m in pairs(MapsOf(id)) do
			local e = byMap[m] or { insts = {} }
			byMap[m] = e
			local known = false
			for _, other in ipairs(e.insts) do known = known or other == inst end
			if not known then e.insts[#e.insts + 1] = inst end
			if u and not e.u then e.u, e.v = u, v end
		end
	end
	for _, g in ipairs(Places().instances or {}) do
		local u, v = S.EntranceAt(g)
		for _, inst in ipairs(g[4]) do add(inst, u, v) end
	end
	for _, inst in ipairs(Places().unplaced or {}) do add(inst) end
	return byMap
end

--------------------------------------------------------------------------------
-- Opening a dungeon's map, and back out to the world
--------------------------------------------------------------------------------

local portalCard                -- the dungeon whose card shows over the world map (no map of it in this client): { inst }
local RefreshCard

--------------------------------------------------------------------------------
-- The dungeon's own map, drawn here: WoW Forever's client has no dungeon maps for Blizzard's map to
-- show, but it has their art (Data/DungeonMaps.lua, each floor's 12 tiles). Over the world map in the
-- same window, fitted, at once; the wheel zooms about the cursor (out past its fit too) and dragging
-- pans; floors with the arrows, the list or the side panel's Floors. Out again (the world as it was,
-- never moved): right-click, Escape, Back.
--------------------------------------------------------------------------------

local DC = {
	PIC_W = 1002, PIC_H = 668,
	HEAD_H = 0,                 -- unified XiusMapsUnifiedNavBar replaces the duplicate internal dungeon bar
	TITLE_LEFT = 76,
	HINTS = 3,
	ZOOM_OUT = 0.5,
	SIDE_W = 320,
	LOG_TOP = 30, LOG_BAR = 20,
	INNER_TABS = 30,
	TAB_W = 40, TAB_H = 42,
}
local view
local FillSide, Dock, PlaceTabs, PlaceMarks, PlacePins, EndMarkup   -- (below)

local function Sound(name) if PlaySound and SOUNDKIT and SOUNDKIT[name] then PlaySound(SOUNDKIT[name]) end end

-- one of the game's atlases on a texture, if the client has it: mirrored (left for right), at its own size
-- `mirrored` true or false: turned or not from the corners the texture was first given for that atlas,
-- kept (SetAtlas again with the atlas it has changes nothing, even after SetTexture(nil), so turning
-- what it showed turned a mirrored tab back at every click; and the atlas table's own corners are
-- the 1x file's, the wrong part of the double-size one a high-resolution screen gets)
-- `turn` (true: "right", false: "left"): the side its art's flat edge goes to (the art's own is its
-- left), for a tab on that edge: "left" as it is, "right" mirrored, "top" / "bottom" turned a
-- quarter round
-- the art's l, r, t, b corners on `tex`, turned so its left (flat) side is on `turn`'s side
local function Turned(tex, l, r, t, b, turn)
	-- (corners: upper left, lower left, upper right, lower right, each from the art's)
	if turn == "right" then tex:SetTexCoord(r, l, t, b)
	elseif turn == "bottom" then tex:SetTexCoord(r, t, l, t, r, b, l, b)   -- (a quarter round anticlockwise)
	elseif turn == "top" then tex:SetTexCoord(l, b, r, b, l, t, r, t)      -- (clockwise)
	else tex:SetTexCoord(l, r, t, b) end
end

local function Atlas(tex, name, turn, ownSize)
	if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)) then return false end
	tex:SetAtlas(name, ownSize and true or false)
	if turn == true then turn = "right" elseif turn == false then turn = "left" end
	if turn then
		tex.omCoords = tex.omCoords or {}
		local c = tex.omCoords[name]
		if not c then
			c = { tex:GetTexCoord() }             -- (UL x, y, LL x, y, UR x, y, LR x, y: as first set, never turned)
			tex.omCoords[name] = c
		end
		Turned(tex, c[1], c[5], c[2], c[4], turn)
	end
	return true
end

-- Blizzard's map of it, else one drawn for WoW Forever's own dungeons (Data/DungeonDrawn.lua: by
-- mapID, or by name for one the game's tables have no mapID for yet, Places.lua's 0), else one built
-- from the game's minimap pictures (Data/DungeonMinimap.lua; first, with Options' "from the minimap").
-- Its second return says which: "blizzard", "drawn" or "minimap"
local function FloorsOf(inst)
	local drawn, mini = ns.MapDungeonDrawn, ns.MapDungeonMinimap
	local m = mini and inst[1] ~= 0 and mini[inst[1]]
	if m and mod.db.dungeonMinimap then return m, "minimap" end
	local b = ns.MapDungeonMaps and ns.MapDungeonMaps[inst[1]]
	if b then return b, "blizzard" end
	local d = drawn and (drawn[inst[1]] or inst[1] == 0 and drawn[inst[2]] or nil)
	if d then return d, "drawn" end
	if m then return m, "minimap" end
end
local BLANK = { { blank = true } }    -- (the floors of a dungeon the client has no map of: one blank page)

local function LayoutView()
	-- (no floor shown yet: showing the view can size its port before ShowFloor sets the zoom, and lays it out)
	if not view or not view:IsShown() or not view.zoom then return end
	local w, h = Safe.Width(view.port), Safe.Height(view.port)
	if not w or w <= 0 or not h or h <= 0 then
		if not view._layoutRetry then
			view._layoutRetry = true
			C_Timer.After(0, function()
				if view then view._layoutRetry = nil end
				LayoutView()
			end)
		end
		return
	end
	if not Safe.Finite(view.zoom) or view.zoom <= 0 then view.zoom = 1 end
	if not Safe.Finite(view.ox) then view.ox = 0 end
	if not Safe.Finite(view.oy) then view.oy = 0 end
	local s = math.min(w / DC.PIC_W, h / DC.PIC_H) * view.zoom
	local pw, ph = DC.PIC_W * s, DC.PIC_H * s
	-- (kept over the view when it's bigger; centred when it's not)
	local mx, my = math.max(0, (pw - w) / 2), math.max(0, (ph - h) / 2)
	view.ox = math.max(-mx, math.min(mx, view.ox))
	view.oy = math.max(-my, math.min(my, view.oy))
	view.page:SetSize(pw, ph)
	view.page:ClearAllPoints()
	view.page:SetPoint("CENTER", view.port, "CENTER", view.ox, view.oy)
	for i, t in ipairs(view.tiles) do
		local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
		local tw, th = math.min(256, DC.PIC_W - col * 256), math.min(256, DC.PIC_H - row * 256)
		t:SetSize(tw * s, th * s)
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", view.page, "TOPLEFT", col * 256 * s, -row * 256 * s)
		t:SetTexCoord(0, tw / 256, 0, th / 256)
	end
	if PlaceMarks then PlaceMarks(pw, ph) end
	if PlacePins then PlacePins(pw, ph) end
end

local function ShowFloor(i, quiet)
	local floors = view.floors
	i = ((i - 1) % #floors) + 1
	if not quiet and i ~= view.floor then Sound("IG_ABILITY_PAGE_TURN") end
	view.floor = i
	view.drag = nil
	local f = floors[i]
	local hasTiles = f.tiles and #f.tiles > 0
	local hasImage = (not hasTiles) and f.image and f.image.file
	for k, t in ipairs(view.tiles) do
		if hasTiles then t:SetTexture(f.tiles[k], nil, nil, "TRILINEAR") end
		t:SetShown(hasTiles and true or false)
	end
	if view.picture then
		if hasImage then
			view.picture:SetTexture(f.image.file, nil, nil, "TRILINEAR")
			view.picture:SetTexCoord(0, f.image.right or (DC.PIC_W / 1024), 0, f.image.bottom or (DC.PIC_H / 1024))
			view.picture:Show()
		else
			view.picture:Hide()
		end
	end
	local isBlank = (not hasTiles and not hasImage) or (f.blank and true or false)
	view.blank:SetShown(isBlank)
	view.blankText:SetShown(isBlank)
	view.credit:SetText(f.credit and L["Map by %s"]:format(f.credit) or "")
	view.floorName:SetText(("|cffffd100%s|r%s"):format(view.FloorName(i), #floors > 1 and ("  |cff998866%d / %d|r"):format(i, #floors) or ""))
	view.wing:SetText(f.wing and (f.wing .. "   ") or "")
	view.where:SetText(S.InstanceName(view.inst))
	view.prev:SetShown(#floors > 1)
	view.next:SetShown(#floors > 1)
	view.floorButton:SetWidth(math.min(260, math.max(120, (view.floorName:GetStringWidth() or 120) + 24)))
	view.floorButton:EnableMouse(#floors > 1)
	if view.LayoutHeader then view.LayoutHeader() end
	if view.list then view.list:Hide() end
	if view.side and view.side.LightThumbs then view.side.LightThumbs() end
	view.zoom, view.ox, view.oy = 1, 0, 0
	LayoutView()
	if mod.OnDungeonFloorShown then mod.OnDungeonFloorShown(view, i, quiet) end
end

-- out: back to the world, at once
local function CloseView()
	if not view or not view:IsShown() or view.leaving then return end
	if view.list then view.list:Hide() end
	Sound("IG_QUEST_LOG_CLOSE")
	view:Hide()
	RefreshCard()
	-- (opened as the map opened inside the dungeon: under it is the game's map of the instance, not the
	-- stitched world, and closing the view left you on that: up to the world around its entrance)
	if map and map:IsShown() and not mod.IsStitched() and not PadView() and not (mod.PadWaits and mod.PadWaits()) then
		local u, v, zoom = view.fromU, view.fromV, nil
		if not u and mod.InstanceEntranceView then u, v, zoom = mod.InstanceEntranceView() end
		-- (an entrance the tables don't place: where you last were outdoors, Nav.lua's)
		local last = mod.outsideInstanceView
		if not u and last then u, v = last[1], last[2] end
		local chain = u and S.ChainAt(u, v)
		local zone = chain and chain[#chain]
		if zone then
			S.XiusMaps(zone)
			if mod.IsStitched() then mod.ShowNow(u, v, zoom or math.max(mod.FitZoom(zone) * 2, 6)) end
		elseif map.NavigateToParentMap then
			map:NavigateToParentMap()
		end
	end
end

local function Wheel(delta)
	if not (view and view.zoom and view.zoom > 0) then return end
	-- (out past its fit too, the picture smaller in the middle: the wheel never leaves it)
	local z = math.max(DC.ZOOM_OUT, math.min(4, view.zoom * (delta > 0 and 1.25 or 0.8)))
	if math.abs(z - view.zoom) < 1e-3 then return end
	-- about the cursor: the point under it stays there
	local x, y = Safe.CursorPosition()
	local es = Safe.EffectiveScale(view, 1)
	local okC, cx, cy = pcall(view.port.GetCenter, view.port)
	cx, cy = okC and Safe.Number(cx), okC and Safe.Number(cy)
	if x and y and cx and cy and es > 0 then
		local dx, dy = x / es - cx - (view.ox or 0), y / es - cy - (view.oy or 0)
		view.ox = (view.ox or 0) - dx * (z / view.zoom - 1)
		view.oy = (view.oy or 0) - dy * (z / view.zoom - 1)
	end
	view.zoom = z
	LayoutView()
end

local function BuildView()
	view = CreateFrame("Frame", "XiusMapsDungeonView", sc)
	view:SetAllPoints(sc)
	view:SetFrameLevel(math.min(sc:GetFrameLevel() + 8800, 9800))   -- (over the map and its icons; under Xius Maps' menu and card)
	view:EnableMouse(true)
	view:EnableMouseWheel(true)
	view:SetClipsChildren(true)
	-- (the gamepad's cursor presses its tabs and buttons, and A on it isn't the map's under it: Gamepad.lua)
	mod.padRoots[#mod.padRoots + 1] = view
	if not PadView() then ns.CloseOnEscape("XiusMapsDungeonView") end   -- (the Gamepad UI reads that list)
	local bg = view:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.04, 0.03, 0.96)
	-- the picture's own clipped area: under the bar, left of the side panel (zoomed in, it stays in it)
	view.port = CreateFrame("Frame", nil, view)
	view.port:SetPoint("TOPLEFT", 0, -DC.HEAD_H)
	view.port:SetPoint("BOTTOMRIGHT", -DC.SIDE_W, 0)
	view.port:SetClipsChildren(true)
	view.port:SetScript("OnSizeChanged", function() LayoutView() end)
	view.page = CreateFrame("Frame", nil, view.port)
	view.tiles = {}
	for i = 1, 12 do view.tiles[i] = view.page:CreateTexture(nil, "ARTWORK") end
	view.picture = view.page:CreateTexture(nil, "ARTWORK")
	view.picture:SetAllPoints(view.page)
	view.picture:Hide()
	-- a dungeon the client has no map of: the map's own parchment, blank, and a word on it
	view.blank = view.page:CreateTexture(nil, "ARTWORK")
	view.blank:SetAllPoints()
	view.blank:SetTexture(ns.Media.tex .. "MapPaper", "REPEAT", "REPEAT")
	view.blank:SetTexCoord(0, 3, 0, 2)          -- (the paper's grain at about the zone maps' size)
	view.blank:Hide()
	view.blankText = Look:Font(view.page:CreateFontString(nil, "OVERLAY"), 16)
	view.blankText:SetPoint("CENTER")
	view.blankText:SetTextColor(0.32, 0.22, 0.12)
	view.blankText:SetText(ns.Client == "Forever" and L["WoW Forever has no map of this dungeon yet."]
		or L["There's no map of this dungeon to show here."])
	view.blankText:Hide()
	-- who drew a map we didn't get from the game (Data/DungeonDrawn.lua): small, at the picture's foot,
	-- in the middle (its corners have Xius Maps' edge tabs, or its button)
	local over = CreateFrame("Frame", nil, view)
	over:SetAllPoints(view.port)
	over:SetFrameLevel(view:GetFrameLevel() + 20)   -- (over the picture, however far in)
	view.credit = Look:Font(over:CreateFontString(nil, "OVERLAY"), 11)
	view.credit:SetPoint("BOTTOM", view.port, "BOTTOM", 0, 8)
	view.credit:SetTextColor(0.8, 0.7, 0.5)
	view.credit:SetShadowColor(0, 0, 0, 1)
	view.credit:SetShadowOffset(1, -1)
	-- Retired duplicate internal bar: XiusMapsUnifiedNavBar on WorldMapFrame owns floor/zone/back/drawer controls.
	-- Keep hidden legacy widgets so any internal hooks remain nil-safe without adding extra bars.
	local bar = CreateFrame("Frame", nil, view)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("TOPRIGHT")
	bar:SetHeight(1)
	bar:Hide()
	local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
	close:Hide()
	view.back = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	view.back:Hide()
	view.gameMap = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	view.gameMap:Hide()
	view.bar, view.close = bar, close
	view.drawerBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
	view.drawerBtn:Hide()
	view.where = Look:Font(bar:CreateFontString(nil, "OVERLAY"), 12)
	view.where:Hide()
	view.floorButton = CreateFrame("Button", nil, bar)
	view.floorButton:Hide()
	view.floorName = Look:Font(view.floorButton:CreateFontString(nil, "OVERLAY"), 15)
	view.wing = Look:Font(view.floorButton:CreateFontString(nil, "OVERLAY"), 10)
	function view.FloorName(i)
		local f = view.floors[i]
		return f.name or (#view.floors > 1 and L["Floor %d"]:format(i)) or S.InstanceName(view.inst)
	end
	view.prev = CreateFrame("Button", nil, bar)
	view.prev:Hide()
	view.next = CreateFrame("Button", nil, bar)
	view.next:Hide()
	function view.LayoutHeader()
		if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
	end
	-- how to leave, for the first few dungeon maps opened
	view.hint = CreateFrame("Frame", nil, view)
	view.hint:SetSize(1, 26)
	view.hint:SetPoint("BOTTOM", view.port, "BOTTOM", 0, 14)
	view.hint:SetFrameLevel(view:GetFrameLevel() + 20)
	local hintText = Look:Font(view.hint:CreateFontString(nil, "OVERLAY"), 12)
	hintText:SetPoint("CENTER")
	hintText:SetSpacing(3)
	view.hintText = hintText
	local hintBg = view.hint:CreateTexture(nil, "BACKGROUND")
	hintBg:SetPoint("TOPLEFT", hintText, -12, 6)
	hintBg:SetPoint("BOTTOMRIGHT", hintText, 12, -6)
	hintBg:SetColorTexture(0.06, 0.05, 0.04, 0.85)
	view.hint.fade = view.hint:CreateAnimationGroup()
	local fade = view.hint.fade:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0)
	fade:SetStartDelay(5)
	fade:SetDuration(1.2)
	view.hint.fade:SetScript("OnFinished", function() view.hint:Hide() end)
	view.hint:Hide()
	-- Unified right-hand docked drawer (#111318 / #FFD100): occupies the exact same docked slot as the
	-- exterior Quest Log, with 3 uniform top tabs (Bosses, Route, Loot) defaulting to Route.
	local side = CreateFrame("Frame", nil, view)
	view.side = side
	side:SetWidth(DC.SIDE_W)
	side:EnableMouse(true)
	side:EnableMouseWheel(true)
	Look:PaintBox(side, Look.COLORS.BG, Look.COLORS.GOLD_DIM, 0.98)
	side.title = Look:Font(side:CreateFontString(nil, "OVERLAY"), 14)
	side.title:SetPoint("TOPLEFT", 8, -7)
	side.title:SetJustifyH("LEFT")
	side.title:SetWordWrap(false)
	side.sub = Look:Font(side:CreateFontString(nil, "OVERLAY"), 11)
	side.sub:SetPoint("TOPRIGHT", -8, -9)
	side.sub:SetJustifyH("RIGHT")
	side.title:SetPoint("RIGHT", side.sub, "LEFT", -8, 0)
	local box = CreateFrame("Frame", nil, side)
	side.box = box
	box:SetPoint("TOPLEFT", 2, -DC.LOG_TOP)
	box:SetPoint("BOTTOMRIGHT", -DC.LOG_BAR, 2)
	Look:PaintBox(box, Look.COLORS.BG, Look.COLORS.BORDER, 0.96)
	side.tabs = {}
	for i, t in ipairs({ { "bosses", L["Bosses"] }, { "route", "Route" }, { "loot", L["Loot"] } }) do
		local b = Look:CreateNavButton(box, t[2], {
			height = 24,
			fontSize = 11,
			align = "CENTER",
			onClick = function()
				mod.db.dungeonTab = t[1]
				Sound("IG_CHARACTER_INFO_TAB")
				FillSide()
			end,
		})
		b.key = t[1]
		side.tabs[i] = b
	end
	local tabRule = box:CreateTexture(nil, "ARTWORK")
	tabRule:SetPoint("TOPLEFT", 4, -DC.INNER_TABS)
	tabRule:SetPoint("TOPRIGHT", -4, -DC.INNER_TABS)
	tabRule:SetHeight(1)
	tabRule:SetColorTexture(Look.COLORS.GOLD_DIM[1], Look.COLORS.GOLD_DIM[2], Look.COLORS.GOLD_DIM[3], 0.75)
	side.scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
	side.scroll:SetPoint("TOPLEFT", 6, -DC.INNER_TABS - 5)
	side.scroll:SetPoint("BOTTOMRIGHT", -2, 6)
	side.child = CreateFrame("Frame", nil, side.scroll)
	side.child:SetWidth(DC.SIDE_W - DC.LOG_BAR - 12)
	side.child:SetHeight(1)
	side.scroll:SetScrollChild(side.child)
	side.pool = { row = {}, text = {}, button = {}, link = {}, thumb = {} }
	-- the Floors tab's pictures: the one shown edged in gold (ShowFloor lights them again)
	function side.LightThumbs()
		for _, w in ipairs(side.pool.thumb) do
			local on = w:IsShown() and w.item and w.item.floor == view.floor
			w:SetBackdropBorderColor(on and 1 or 0.66, on and 0.82 or 0.49, on and 0.3 or 0.28, on and 1 or 0.7)
			w.name:SetTextColor(on and 1 or 0.85, on and 0.82 or 0.8, on and 0.3 or 0.7)
		end
	end
	-- (its width follows the log's, docked: laid out again for it)
	side:SetScript("OnSizeChanged", function(self, w)
		if w and math.abs((self.filledW or 0) - w) > 1 then C_Timer.After(0, FillSide) end
	end)
	-- the tabs beside the quest log while the panel's in it: the log's list, or the dungeon (the log's
	-- own tabs' look; WoW Forever's log doesn't show its tabs)
	local tabs = CreateFrame("Frame", nil, map)    -- (the map's: the view clips, and they're past its edge)
	view.sideTabs = tabs
	tabs:SetSize(DC.TAB_W, DC.TAB_H * 2 + 3)
	tabs.list = {}
	for i, t in ipairs({ { "quests", QUESTS_LABEL or L["Quests"], "questlog-tab-icon-quest", "questlog-tab-icon-quest-inactive" },
			{ "dungeon", L["Dungeon"], "questlog-questtypeicon-dungeon" } }) do
		local b = CreateFrame("Button", nil, tabs)
		b:SetSize(DC.TAB_W, DC.TAB_H)
		b:SetPoint("TOPRIGHT", 0, -(i - 1) * (DC.TAB_H + 3))
		b.key, b.tip, b.on, b.off = t[1], t[2], t[3], t[4]
		b.iconSize = 24
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.selected = b:CreateTexture(nil, "OVERLAY")
		b.hover = b:CreateTexture(nil, "HIGHLIGHT")
		for _, tex in ipairs({ b.bg, b.selected, b.hover }) do tex:SetPoint("CENTER") end
		b:SetScript("OnClick", function(self)
			if PadView() then return end
			local log = map.QuestLog
			if log and log:IsVisible() then
				if view.dockTab == self.key then return end
				view.dockTab = self.key
				Sound("IG_CHARACTER_INFO_TAB")
				Dock()
				return
			end
			-- (the log put away: out again, at this tab; as its own button does, never in combat)
			if InCombatLockdown() then
				ns:Print(L["The quest log can't be opened or closed in combat."])
				return
			end
			view.wantTab = self.key
			if mod.MaxQuestLog and mod.MaxQuestLog() then
				if mod.ToggleMaxQuestLog then mod.ToggleMaxQuestLog() end
			elseif map.HandleUserActionToggleSidePanel then
				map:HandleUserActionToggleSidePanel()
			end
			view.wantTab = nil
			Dock()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT", 4, -4)   -- (over the map, not the log)
			GameTooltip:SetText(self.key == "dungeon" and view.inst and S.InstanceName(view.inst) or self.tip)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		tabs.list[i] = b
	end
	tabs:Hide()
	-- the mouse: the wheel zooms, a drag pans, a right-click goes back to the world
	view:SetScript("OnMouseWheel", function(_, delta) Wheel(delta) end)
	-- (drawing on it for a report, the markup: a left-drag draws, a right-drag pans, a right-click stays)
	-- (placing bosses: a click places, a right-click skips, shift-click takes one back; either drag pans)
	view:SetScript("OnMouseDown", function(self, button)
		if self.markup and button == "LeftButton" then self.MarkStart() return end
		if self.placer or button == (self.markup and "RightButton" or "LeftButton") then
			local x, y = Safe.CursorPosition()
			if x and y then
				self.drag = { x, y, self.ox or 0, self.oy or 0, button = button }
			end
		end
	end)
	view:SetScript("OnMouseUp", function(self, button)
		local d = self.drag
		self.drag = nil
		if self.placer then
			local x, y = Safe.CursorPosition()
			if d and x and y and math.abs(x - d[1]) + math.abs(y - d[2]) > 6 then return end   -- (a drag: it panned)
			if button == "RightButton" then mod.BossPlacerNext()
			elseif IsShiftKeyDown() then mod.BossPlacerUndo()
			else mod.BossPlacerClick() end
		elseif self.markup then
			if button == "LeftButton" then self.MarkFinish() end
		elseif button == "RightButton" then
			CloseView()
		end
	end)
	view:SetScript("OnUpdate", function(self)
		if self.markup then self.MarkMove() end
		local d = self.drag
		if not d then return end
		if not IsMouseButtonDown(d.button) then self.drag = nil return end
		local x, y = Safe.CursorPosition()
		local es = Safe.EffectiveScale(self, 1)
		if not (x and y and es > 0) then return end
		self.ox, self.oy = d[3] + (x - d[1]) / es, d[4] + (y - d[2]) / es
		LayoutView()
	end)
	view:SetScript("OnSizeChanged", LayoutView)
	view:SetScript("OnHide", function()
		view.leaving = nil
		view.drag = nil
		EndMarkup(false)                            -- (a report being drawn: no report)
		if view.placer then mod:ToggleBossPlacer() end   -- (placing bosses: done)
		if view.list then view.list:Hide() end
		Dock()                                      -- (out of the quest log, if it was in it)
		if map and map.BorderFrame and map.BorderFrame.SetTitle then
			pcall(map.BorderFrame.SetTitle, map.BorderFrame, (map.IsMaximized and map:IsMaximized()) and WORLD_MAP or MAP_AND_QUEST_LOG)
		end
		if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
		if mod.RefreshTitleSearch then mod.RefreshTitleSearch() end
		if ns.API and ns.API.Fire then pcall(ns.API.Fire, "XiusMaps_InstanceViewChanged", false) end
		if type(_G.XiusCore_RefreshQuestCollapser) == "function" then pcall(_G.XiusCore_RefreshQuestCollapser) end
		if card and card:IsShown() then C_Timer.After(0, RefreshCard) end
	end)
	-- Never call SetPropagateKeyboardInput or intercept OnKeyDown on WorldMapFrame
	-- children: calling SetPropagateKeyboardInput in or around combat lockdown triggers
	-- ADDON_ACTION_FORBIDDEN ("UNKNOWN()") on Forever 16001. Right-click returns to the
	-- world map, and Escape/M close the map cleanly via Blizzard's secure panel path.
	view:EnableKeyboard(false)
	view:Hide()
end

--------------------------------------------------------------------------------
-- Markup: drawing on a dungeon's map for a report (Report.lua). Red pen lines on the floor's
-- picture, in its own measure (0..1 across and down, so they keep their place as it zooms and pans),
-- each on the floor it was drawn on. A left-drag draws, a right-drag pans; its bar: Undo, Next, Cancel.
-- The quill on a dungeon's map (a player's request: what was drawn went on the world map) is the same
-- pen, in the quill's ink, kept: the sketch's dungeons[instance] (shown with Your drawings); its bar:
-- Undo, Clear, Done.
--------------------------------------------------------------------------------

local function ByMapID(all, inst)
	if all and inst and inst[1] ~= 0 and all[inst[2]] ~= nil and all[inst[1]] == nil then
		all[inst[1]], all[inst[2]] = all[inst[2]], nil
	end
end

-- Dungeon quill / report markup stripped in XiusMaps
PlaceMarks = function() end
EndMarkup = function() end
function mod.DungeonMarkupRelease() end
function mod.DungeonDraw() end
function mod.DungeonDrawing() return false end
function mod.DungeonMarkup() end

-- the tabs beside the quest log: on its right, as the log's own are, or (full screen, the log at the
-- screen's edge) on its left, the art mirrored
-- one tab's art (b.bg, b.selected, b.hover; b.artH: its art's height, else the atlas's own), turned
-- or not; `on` (true / false) shows its selected edge, nil leaves that be (Panel.lua's tabs light
-- it themselves). An icon of the game's (b.on / b.off atlases) is set too; any b.icon is placed
local TAB = {
	TOWARD = { left = { -1, 0 }, right = { 1, 0 }, top = { 0, 1 }, bottom = { 0, -1 } },
	ART = { "common-sidetab-c60", "common-sidetab-selected-c60", "common-sidetab-hover-c60" },
	MASK = "common-sidetab-mask-c60",
	ART_OUT = 55, ART_ALONG = 60, SHOW_OUT = 52, SHOW_ALONG = 54,
	FACE_OUT = 43, FACE_ALONG = 44, FACE_IN = 2,
}
local function FaceTab(b, turn, on)
	if turn == true then turn = "right" elseif turn == false then turn = "left" end
	local w, h = Safe.Width(b) or b:GetWidth(), Safe.Height(b) or b:GetHeight()
	local upright = turn == "left" or turn == "right"
	local out, along = upright and w or h, upright and h or w
	local ao, aa = out * TAB.ART_OUT / TAB.SHOW_OUT, along * TAB.ART_ALONG / TAB.SHOW_ALONG
	local aw, ah = upright and ao or aa, upright and aa or ao
	local edge = TAB.TOWARD[turn]
	local shift = (ao - out) / 2
	local cx, cy = -edge[1] * shift, -edge[2] * shift
	local art = { b.bg, b.selected, b.hover }
	for i, tex in ipairs(art) do
		local ok = Atlas(tex, TAB.ART[i], turn, true) or Atlas(tex, (TAB.ART[i]:gsub("%-c60$", "")), turn, true)
		if ok then
			tex:SetSize(aw, ah)
			tex:ClearAllPoints()
			tex:SetPoint("CENTER", cx, cy)
		elseif i == 1 then
			b.bg:SetAllPoints()
			b.bg:SetColorTexture(0.1, 0.08, 0.06, 0.95)
		end
	end
	if on ~= nil then b.selected:SetShown(on) end
	if not b.icon then return end
	if b.fill and b.icon.square ~= false then
		if not b.mask then
			b.mask = b:CreateMaskTexture()
			if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(TAB.MASK) then
				b.mask:SetAtlas(TAB.MASK)
				b.icon:AddMaskTexture(b.mask)
			end
		end
		b.mask:SetSize(aw, ah)
		b.mask:ClearAllPoints()
		b.mask:SetPoint("CENTER", cx, cy)
		pcall(Turned, b.mask, 0, 1, 0, 1, turn)
		local side = math.max(TAB.FACE_OUT * ao / TAB.ART_OUT, TAB.FACE_ALONG * aa / TAB.ART_ALONG)
		local toward = (TAB.ART_OUT / 2 - TAB.FACE_IN - TAB.FACE_OUT / 2) * ao / TAB.ART_OUT
		b.icon:SetSize(side, side)
		b.icon:ClearAllPoints()
		b.icon:SetPoint("CENTER", cx + edge[1] * toward, cy + edge[2] * toward)
		return
	end
	if b.on and Atlas(b.icon, (on or not b.off) and b.on or b.off, false, true) then
		b.icon:SetSize(b.iconSize or 24, b.iconSize or 24)
		if not b.off then
			b.icon:SetDesaturated(not on)
			b.icon:SetAlpha(on and 1 or 0.75)
		end
	end
	local toward = (TAB.ART_OUT / 2 - TAB.FACE_IN - TAB.FACE_OUT / 2) * ao / TAB.ART_OUT
	b.icon:ClearAllPoints()
	b.icon:SetPoint("CENTER", cx + edge[1] * toward, cy + edge[2] * toward)
end
mod.FaceSideTab = FaceTab

local function FaceTabs(mirrored, open)
	for _, b in ipairs(view.sideTabs.list) do
		FaceTab(b, mirrored, open and b.key == view.dockTab or false)   -- (the log put away: neither is the one shown)
	end
end

-- a frame of ours to a level, and everything in it above it as it was laid out (its frame over its list)
local function Lift(f, level)
	f:SetFrameLevel(level)
	for _, child in ipairs({ f:GetChildren() }) do Lift(child, level + (child.levelOver or 1)) end
end

-- the side panel's place: in the quest log while it's open (its own tab beside the log's, picked as
-- the dungeon's map opens), else put away with it. Never Blizzard's log's own state: only frames of ours
local DockNow
local railKnew                  -- whether Xius Maps' tabs last made room for these
Dock = function()
	DockNow()
	-- (Xius Maps' own tabs keep room for these over them while they show, Panel.lua: told when that changes)
	local shown = mod.DungeonTabsShown()
	if shown ~= railKnew and mod.RefreshRail then
		railKnew = shown
		mod.RefreshRail()
	end
end
function mod.DungeonTabsShown() return view and view.sideTabs and view.sideTabs:IsShown() or false end

DockNow = function()
	if not view then return end
	local side, tabs = view.side, view.sideTabs
	if view.leaving then                        -- (going: out of the log at once, not after the view's shrunk)
		tabs:Hide()
		if side:GetParent() ~= view then side:Hide() end
		return
	end
	local log = map.QuestLog
	local open = not PadView() and view:IsShown() and log and log:IsVisible() and true or false
	side:ClearAllPoints()
	view.port:SetPoint("BOTTOMRIGHT", 0, 0)
	if open then
		local anchor = log.ContentsAnchor or log
		side:SetParent(log)
		side:SetPoint("TOPLEFT", anchor, "TOPLEFT")
		side:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT")
		Lift(side, math.min(log:GetFrameLevel() + 600, 9700))   -- (over all of the log: its frames go to 100, its buttons a little past)
		side:SetShown(view.dockTab ~= "quests")
	else
		-- (the log put away: the panel with it, the dungeon's map the whole view)
		side:SetParent(view)
		side:SetPoint("TOPRIGHT", 0, -DC.HEAD_H)
		side:SetPoint("BOTTOMRIGHT")
		side:SetWidth(DC.SIDE_W)
		if view:IsShown() and (PadView() or mod.db.dungeonDrawer ~= false) then
			-- (the controller view never docks in the quest log; and the drawer, on by default, sits beside the
			-- picture in the view itself: Floors, Bosses, Route, Quests and Loot always in reach)
			view.port:SetPoint("BOTTOMRIGHT", -DC.SIDE_W, 0)
			Lift(side, view:GetFrameLevel() + 15)
			side:Show()
			LayoutView()
		else
			side:Hide()
			LayoutView()
		end
	end
	if view.LayoutHeader then view.LayoutHeader() end
	if not view:IsShown() then tabs:Hide() return end
	PlaceTabs(open)
end

-- the tabs, low down inside the map's right edge (the quest log's left while it's open), turned to sit
-- flat to it; past the end of Xius Maps' own tabs when they're on that edge too (Panel.lua). Shown with
-- the log put away too: one brings it back, at that tab
PlaceTabs = function(open)
	local tabs, log = view.sideTabs, map.QuestLog
	if PadView() then tabs:Hide() return end
	-- (the drawer's beside the picture: no tabs at the map's edge, the drawer has its own)
	if not open and mod.db.dungeonDrawer ~= false then tabs:Hide() return end
	if mod.PlaceDungeonTabsFrame then mod.PlaceDungeonTabsFrame(tabs)
	else
		tabs:ClearAllPoints()
		tabs:SetPoint("BOTTOMRIGHT", sc, "BOTTOMRIGHT", 0, 44)
	end
	-- (over the view: it's the map's whole view)
	tabs:SetFrameLevel(math.min(math.max(log and log:GetFrameLevel() + 610 or 0, view:GetFrameLevel() + 40), 9900))
	FaceTabs("right", open)
	tabs:Show()
end
-- (Xius Maps' tabs grew or moved: these go with them)
function mod.PlaceDungeonTabs()
	if view and view:IsShown() and not view.leaving then
		local log = map.QuestLog
		PlaceTabs(log and log:IsVisible() and true or false)
	end
end

-- whether you're inside that very dungeon (its map's "The game's map" button, #371)
function mod.InsideThisDungeon(inst)
	if not inst or not inst[1] or inst[1] == 0 or not (IsInInstance and IsInInstance()) then return false end
	return select(8, GetInstanceInfo()) == inst[1]
end

-- a dungeon's map in the view: its wing's first floor, else its first; grown out of `pin` (the entrance)
local function OpenView(inst, pin)
	local t0 = debugprofilestop and debugprofilestop()
	-- (none in the client, WoW Forever's own dungeons: a blank page, its side panel as any other's)
	local floors, source = FloorsOf(inst)
	-- (DungeonRoutes.lua adds the route engine's own floors the game's picture list leaves out, and says which
	-- engine dungeon and floor each picture is: view.floors.xiusMap)
	if mod.ExtendDungeonFloors then floors = mod.ExtendDungeonFloors(inst, floors, source) or floors end
	if not floors or #floors == 0 then floors = BLANK end
	if not view then BuildView() end
	portalCard = nil
	view.inst, view.floors, view.source = inst, floors, source
	view.bossPortraits = nil
	for _, bossPin in ipairs(view.bossPins or {}) do bossPin.displayID = nil end
	local first = 1
	for i, f in ipairs(floors) do
		if f.wing == inst[2] or (f.name and f.name == WING_FLOORS[inst[2]]) then first = i break end
	end
	-- inside it: the floor of the sub-zone you're in, where a drawn floor names one (Dalaran's Underbelly)
	if IsInInstance and IsInInstance() and inst[1] ~= 0 and select(8, GetInstanceInfo()) == inst[1] then
		local sub = Safe.Call(GetSubZoneText)
		for i, f in ipairs(floors) do
			for _, s in ipairs(f.subzones or {}) do
				if sub and s == sub then first = i break end
			end
		end
	end
	-- the route engine's say, where it knows: the floor it has selected (inside this dungeon), or the one a
	-- wing's entrance opens on; it also picks the drawer's tab (Route, else Bosses)
	if mod.PreferredDungeonFloor then first = mod.PreferredDungeonFloor(view, inst, first) or first end
	-- back to: the zone the entrance is in
	EndMarkup(false)
	view.heldMarks = nil
	view.fromU, view.fromV = pin and pin.u, pin and pin.v   -- (the entrance: where a report from here says it is)
	local zone = pin and pin.u and S.ChainAt(pin.u, pin.v)
	local info = zone and zone[#zone] and C_Map.GetMapInfo(zone[#zone])
	view.backZoneName = info and info.name or nil
	view.back:SetText("|cffffd100<|r  " .. (view.backZoneName and L["Back to %s"]:format(view.backZoneName) or L["Back"]))
	-- (the game's own map instead: only inside this very dungeon, and not on the controller view)
	view.gameMap:SetShown(mod.InsideThisDungeon(inst) and not PadView())
	view.leaving = nil
	view:SetAlpha(1)
	view:Show()
	-- Sync standardized WorldMapFrame top title text to this dungeon/raid
	if map and map.BorderFrame and map.BorderFrame.SetTitle then
		pcall(map.BorderFrame.SetTitle, map.BorderFrame, S.InstanceName(inst))
	end
	-- Open the unified right-hand docked drawer directly to the dungeon panel (defaulting to Route)
	-- in the exact same docked slot as the exterior Quest Log.
	view.dockTab = "dungeon"
	mod.db.dungeonTab = "route"
	Dock()
	view.floor = nil
	ShowFloor(first, true)
	Sound("IG_QUEST_LOG_OPEN")
	if (mod.db.dungeonHints or 0) < DC.HINTS then
		mod.db.dungeonHints = (mod.db.dungeonHints or 0) + 1
		local hint = L["|cffffd100Right-click|r or |cffffd100Esc|r to go back to the world map"]
		if not view.side:IsShown() then hint = hint .. "\n" .. L["Bosses, quests and loot are in the tabs at the map's edge"] end
		view.hintText:SetText(hint)
		view.hint:SetHeight((view.hintText:GetStringHeight() or 14) + 12)
		view.hint:SetAlpha(1)
		view.hint:Show()
		view.hint.fade:Stop()
		view.hint.fade:Play()
	else
		view.hint:Hide()
	end
	RefreshCard()                                 -- (fills the side panel too: once, not twice)
	if mod.OnDungeonViewOpen then mod.OnDungeonViewOpen(view, inst) end
	if mod.UpdateUnifiedNavBar then mod.UpdateUnifiedNavBar() end
	if mod.RefreshTitleSearch then mod.RefreshTitleSearch() end
	if ns.API and ns.API.Fire then pcall(ns.API.Fire, "XiusMaps_InstanceViewChanged", true) end
	if type(_G.XiusCore_RefreshQuestCollapser) == "function" then pcall(_G.XiusCore_RefreshQuestCollapser) end
	if t0 then mod.dungeonOpenMs = debugprofilestop() - t0 end   -- (/xmap status)
	return true
end
function mod.DungeonViewShown() return view and view:IsShown() or false end
ns.Dungeons = ns.Dungeons or {}
function ns.Dungeons:IsInstanceMapActive()
	if view and view:IsShown() then
		return true
	end
	local wm = map or _G.WorldMapFrame
	if not (wm and wm.IsShown and wm:IsShown()) then
		return false
	end
	-- When XiusMaps' stitched World/Continent/Zone map is active and dungeon view is closed, it is exterior.
	if mod.IsStitched and mod.IsStitched() then
		return false
	end
	if wm.GetMapID and C_Map and C_Map.GetMapInfo then
		local ok, rawID = pcall(wm.GetMapID, wm)
		local id = ok and Safe.Number(rawID) or nil
		if id then
			local info = C_Map.GetMapInfo(id)
			if info and Enum and Enum.UIMapType then
				local mt = info.mapType
				if mt == Enum.UIMapType.Dungeon or mt == Enum.UIMapType.Micro then
					return true
				end
				if mt == Enum.UIMapType.Orphan then
					local grp = C_Map.GetMapGroupID and C_Map.GetMapGroupID(id)
					if grp ~= nil then
						return true
					end
				end
				if id == 1459 or id == 1460 or id == 1461 then
					return true
				end
				if IsInInstance then
					local inInst, instType = IsInInstance()
					if inInst and (instType == "pvp" or instType == "arena" or instType == "party" or instType == "raid") then
						local best = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
						if best and best == id then
							return true
						end
					end
				end
			end
		end
	end
	return false
end
function _G.XiusMaps_IsInstanceViewActive()
	return ns.Dungeons:IsInstanceMapActive()
end
function mod.GetDungeonView() return view end
function mod.OpenDungeonInst(inst, pin) return OpenView(inst, pin) end
function mod.ShowDungeonFloor(i, quiet) if view and view.floors then ShowFloor(i, quiet) end end
function mod.FillDungeonSide() if view and view:IsShown() then FillSide() end end
-- the drawer or the header changed from Options: laid out again
function mod.RefreshDungeonDock() if view and view:IsShown() then Dock() FillSide() end end
function mod.InstanceHere() return InstanceHere() end
function mod.AllDungeonGroups() return Groups() end
function mod.AllDungeonUnplaced() return Places().unplaced or {} end
-- an entrance's place on Azeroth's map (S.EntranceAt) for the Instances menu: u, v (nil where it has none)
function mod.DungeonEntranceAt(g) return S.EntranceAt(g) end
function mod.DungeonWorldMap() return map end

local function NeedRoll() return SlashCmdList and SlashCmdList.NEEDROLL end
-- its map laid over the game's inside a dungeon: its "Map in dungeons", not set to Game (its own default is on)
local function NeedRollMap()
	if not NeedRoll() then return false end
	local settings = _G.NeedRollDB
	return not (type(settings) == "table" and settings.dungeonMap == "game")
end
mod.NeedRollMap = NeedRollMap

-- (in combat with the gamepad's UI the game's own map isn't changed by Xius Maps: WorldMap.lua's
-- mod.PadCombat; once a while, said why)
local padSaid = 0
local function PadWaits()
	if not (mod.PadCombat and mod.PadCombat()) then return false end
	if GetTime() - padSaid > 10 then
		padSaid = GetTime()
		ns:Print(L["With a gamepad, that map opens once you're out of combat."])
	end
	return true
end
mod.PadWaits = PadWaits      -- (Quests.lua's quest icons wait too: opening a quest's details sets the pad's buttons)

local function DungeonNameKey(name)
	name = (name or ""):lower():gsub("^the ", ""):gsub("%s*[-:]%s*", ": ")
	return name
end
mod.DungeonNameKey = DungeonNameKey
mod.DungeonNameAliases = NAME_ALIASES   -- (the Stockade's other names, #289: DungeonJournal.lua)

local function Open(inst, pin)
	if chooser then chooser:Hide() end
	if mod.db.entranceClick == "journal" and mod.OpenDungeonJournal(inst) then return end
	if ns.Client ~= "Forever" then
		local id = MapsOn() and not PadView() and DungeonMap(inst)
		if id then
			if PadWaits() then return end
			local u, v, zoom = mod.ViewNow()
			returnTo = u and { u, v, zoom, maps = MapsOf(id) } or nil
			S.XiusMaps(id)
			return
		end
	end
	if MapsOn() and OpenView(inst, pin) then return end
	-- no map of it at all (WoW Forever's own dungeons), or dungeon maps turned off: its card over
	-- the world map, and down into its entrance (Close.lua), or just closer in
	portalCard = { inst }
	RefreshCard()
	local cave, u0, v0, u1, v1
	if S.CaveAt and pin.cont then cave, u0, v0, u1, v1 = S.CaveAt(pin.cont, pin.x, pin.y) end
	if cave and S.GlideToRect then S.GlideToRect(u0, v0, u1, v1, 1.1)
	elseif S.GlideToWorld then
		local _, _, zoom = mod.ViewNow()
		S.GlideToWorld(pin.u, pin.v, math.max(zoom or 1, 12))
	end
end

-- the stitched map is put up again (WorldMap.lua's view reset): out of a dungeon's map, the world as
-- it was when that map was opened, else around the dungeon's entrance
function mod.ReturnView(newMapID)
	local from = (shownMap == newMapID) and lastMap or shownMap
	local r = returnTo
	returnTo = nil
	if not from or not (IsDungeonMap(from) or away[from]) then return end
	-- (only going up out of it: a map it's part of; not the quest log or the dropdown putting up another)
	local up, steps = C_Map.GetMapInfo(from), 0
	local above = false
	while up and up.parentMapID and up.parentMapID > 0 and steps < 8 do
		if up.parentMapID == newMapID then above = true break end
		up, steps = C_Map.GetMapInfo(up.parentMapID), steps + 1
	end
	if not above then return end
	if r and r.maps[from] then return r[1], r[2], r[3] end
	local e = Index()[from]
	if e and e.u then return e.u, e.v, math.max(mod.FitZoom(newMapID) * 2, 6) end
end

-- a map off the stitched world (Zephras Isle, from the Dalaran skydock: Stitch.lua's docks), opened as
-- a dungeon's is: the game's own map of it in the window, the world as it was on the way back out
function mod.OpenAwayMap(mapID)
	if not C_Map.GetMapInfo(mapID) then return false end
	if PadView() then return false end
	if PadWaits() then return true end
	local u, v, zoom = mod.ViewNow()
	away[mapID] = true
	returnTo = u and { u, v, zoom, maps = MapsOf(mapID) } or nil
	S.XiusMaps(mapID)
	return true
end

local function Back()
	if view and view:IsShown() then CloseView() return end
	if map and not mod.IsStitched() and not PadWaits() and not PadView() then map:NavigateToParentMap() end
end

-- for PadView.lua: Blizzard's map known here (its SetupDungeons, the usual map's, isn't run then: nothing of
-- it hooked), an entrance pressed, the view closed
function mod.PadDungeonHost(worldMap)
	if not map then map, sc = worldMap, worldMap.ScrollContainer end
end
function mod.CloseDungeonView() CloseView() end

-- Options' and the menu's Dungeon maps: off, a dungeon's map that's up goes back to the world map
function mod.SetDungeonMaps(on)
	mod.db.dungeonMaps = on
	if not on then
		if view and view:IsShown() then CloseView() end
		if map and map:IsShown() and not mod.IsStitched() and IsDungeonMap(map:GetMapID()) then Back() end
	end
	mod:Refresh()
	if ns.NotifyOptions then ns.NotifyOptions() end
end

--------------------------------------------------------------------------------
-- The entrances
--------------------------------------------------------------------------------

-- a dungeon's first floors' files asked for as the cursor comes onto its entrance, so its map shows
-- at once when it's clicked (not drawn: textures set aside, the client loads their files)
local preload
local function Preload(pin)
	if not MapsOn() then return end
	if not preload then
		preload = CreateFrame("Frame", nil, UIParent)
		preload:Hide()
		preload.tex = {}
	end
	local n = 0
	for _, inst in ipairs(pin.instances) do
		local floors = FloorsOf(inst)
		local f = floors and floors[1]
		for _, file in ipairs(f and f.tiles or {}) do
			n = n + 1
			preload.tex[n] = preload.tex[n] or preload:CreateTexture()
			preload.tex[n]:SetTexture(file)
		end
	end
end

local function Enter(pin)
	Preload(pin)
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	for _, inst in ipairs(pin.instances) do
		GameTooltip:AddDoubleLine(S.InstanceName(inst), (Range(inst) or "") .. (inst[3] and ("  " .. L["Raid"]) or ""), 1, 0.82, 0, 1, 1, 1)
	end
	local one = #pin.instances == 1 and pin.instances[1]
	local bosses = one and (Places().bosses or {})[one[1]]
	if bosses and #bosses > 0 then GameTooltip:AddLine(L["%d bosses"]:format(#bosses), 0.8, 0.8, 0.8) end
	if not MapsOn() then
		GameTooltip:AddLine(Gold(#pin.instances == 1 and L["Click: see what's inside"] or L["Click: pick one"]), 0.6, 0.6, 0.6)
	elseif one then
		GameTooltip:AddLine(Gold((DungeonMap(one) or FloorsOf(one)) and L["Click: open its map"] or L["Click: see what's inside (no map of it yet)"]), 0.6, 0.6, 0.6)
	else
		GameTooltip:AddLine(Gold(L["Click: pick one and open its map"]), 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function Chooser()
	chooser = CreateFrame("Frame", "XiusMapsDungeonChooser", map)
	chooser:SetFrameStrata("DIALOG")
	chooser:EnableMouse(true)
	chooser:SetClampedToScreen(true)
	chooser.pad = { Look:Dropdown(chooser) }      -- (the game's own dropdowns' look)
	if not PadView() then ns.CloseOnEscape("XiusMapsDungeonChooser") end   -- (the Gamepad UI reads that list)
	chooser.rows = {}
	chooser:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	chooser:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
	chooser:SetScript("OnEvent", function(self) if not self:IsMouseOver() then self:Hide() end end)
	mod.padRoots[#mod.padRoots + 1] = chooser    -- (the gamepad's cursor presses its rows: Gamepad.lua)
	chooser:Hide()
end

local function Choose(pin)
	if not chooser then Chooser() end
	local w = 0
	for i, inst in ipairs(pin.instances) do
		local row = chooser.rows[i]
		if not row then
			row = CreateFrame("Button", nil, chooser)
			row:SetHeight(20)
			row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			row.name = Look:Font(row:CreateFontString(nil, "OVERLAY"), 13)
			row.name:SetPoint("LEFT", 6, 0)
			row.level = Look:Font(row:CreateFontString(nil, "OVERLAY"), 13)
			row.level:SetPoint("RIGHT", -6, 0)
			row:SetScript("OnClick", function(self) Open(self.inst, chooser.pin) end)
			chooser.rows[i] = row
		end
		row.inst = inst
		row.name:SetText(("|cffffd100%s|r"):format(S.InstanceName(inst)))
		row.level:SetText((Range(inst) or "") .. (inst[3] and ("  |cffbbbbbb" .. L["Raid"] .. "|r") or ""))
		row:SetHeight(24)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", chooser.pad[1], -chooser.pad[2] - (i - 1) * 24)
		row:SetPoint("TOPRIGHT", -chooser.pad[3], -chooser.pad[2] - (i - 1) * 24)
		row:Show()
		w = math.max(w, (row.name:GetStringWidth() or 100) + (row.level:GetStringWidth() or 40) + 44)
	end
	for i = #pin.instances + 1, #chooser.rows do chooser.rows[i]:Hide() end
	chooser.pin = pin
	chooser:SetSize(math.max(200, w) + chooser.pad[1] + chooser.pad[3], #pin.instances * 24 + chooser.pad[2] + chooser.pad[4])
	chooser:ClearAllPoints()
	chooser:SetPoint("TOPLEFT", pin, "BOTTOMRIGHT", 2, 2)
	chooser:Show()
end

local function Click(pin)
	GameTooltip:Hide()
	if #pin.instances == 1 then Open(pin.instances[1], pin) else Choose(pin) end
end

-- the range of levels under the icon: from its lowest to its highest (several at one entrance)
local function Label(pin)
	local lo, hi
	for _, inst in ipairs(pin.instances) do
		if inst[4] then lo, hi = math.min(lo or 99, inst[4]), math.max(hi or 0, inst[5] or inst[4]) end
	end
	if not pin.levelText then
		pin.levelText = Look:Font(pin:CreateFontString(nil, "OVERLAY"), 10, "OUTLINE")
		pin.levelText:SetPoint("TOP", pin, "BOTTOM", 0, 3)
	end
	local code, range
	if lo and mod.LevelColor then code, range = mod.LevelColor(lo, hi) end
	pin.levelText:SetText(range and mod.db.dungeonLevels and (code .. range .. "|r") or "")
end

local function Pin(set, u, v, insts, cont, x, y)
	local raid = true
	for _, inst in ipairs(insts) do raid = raid and inst[3] end
	local pin = S.AddPin(set, u, v, raid and LOOK.raid or LOOK.dungeon)
	pin.instances, pin.cont, pin.x, pin.y = insts, cont, x, y
	pin:SetScript("OnEnter", Enter)
	pin:SetScript("OnLeave", GameTooltip_Hide)
	pin.OnClick = Click
	Label(pin)
	entrancePins[#entrancePins + 1] = pin
	return pin
end

-- the entrances: the tables' (Stitch.lua's BuildPins asks); then any the client itself knows (its
-- encounter journal's, where it has one) for a dungeon the tables give no entrance
function S.BuildDungeonPins(set)
	wipe(entrancePins)
	for _, g in ipairs(Places().instances or {}) do
		local u, v = S.EntranceAt(g)
		if u then
			if g.map then Pin(set, u, v, g[4]) else Pin(set, u, v, g[4], g[1], g[2], g[3]) end
		end
	end
	local entrances = C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap
	if entrances then
		local known = {}
		for _, g in ipairs(Places().instances or {}) do
			for _, inst in ipairs(g[4]) do known[inst[2]] = true known[S.InstanceName(inst)] = true end
		end
		local unplaced = {}
		for _, inst in ipairs(Places().unplaced or {}) do unplaced[inst[2]] = inst end
		for _, zone in ipairs(C_Map.GetMapChildrenInfo(S.WORLD, Enum.UIMapType.Zone, true) or {}) do
			-- (the stitched zones': a client's world leaves some out, Khaz Algar's underground under the Isle of Dorn)
			local l, r, t, b
			if S.Stitched(zone.mapID) then l, r, t, b = S.Rect(zone.mapID) end
			local ok, list = pcall(entrances, zone.mapID)
			for _, e in ipairs(ok and l and list or {}) do
				local name = Safe.Value(e.name)
				local x, y = Safe.XY(e.position)
				if name and x and not known[name] then
					known[name] = true
					Pin(set, l + x * (r - l), t + y * (b - t), { unplaced[name] or { 0, name, false } })
				end
			end
		end
	end
	byMap = nil
	return entrancePins
end

local function Recolour()
	for _, pin in ipairs(entrancePins) do if pin.instances then Label(pin) end end
end

--------------------------------------------------------------------------------
-- The card on a dungeon's map
--------------------------------------------------------------------------------


local function Card()
	card = CreateFrame("Frame", nil, map)
	card:SetWidth(CARD_W)
	-- (below Blizzard's filter and pin buttons where a client has them in that corner: retail's)
	card:SetPoint("TOPRIGHT", sc, "TOPRIGHT", -8, ns.Client == "Forever" and -8 or -70)
	card:SetFrameLevel(math.min(sc:GetFrameLevel() + 9300, 9950))
	card:EnableMouse(true)
	Look:Panel(card, { alpha = 0.92 })
	mod.padRoots[#mod.padRoots + 1] = card
	local back = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
	back:SetSize(56, 20)
	back:SetPoint("TOPLEFT", 6, -6)
	back:SetText(L["Back"])
	back:SetScript("OnClick", Back)
	back:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Back to the world map, where you were (or right-click the map, or scroll out)"], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	back:SetScript("OnLeave", GameTooltip_Hide)
	card.back = back
	card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
	card.close:SetSize(24, 24)
	card.close:SetPoint("TOPRIGHT", 0, 0)
	card.close:SetScript("OnClick", function() portalCard = nil RefreshCard() end)
	card.fold = CreateFrame("Button", nil, card)
	card.fold:SetSize(18, 18)
	card.fold:SetPoint("TOPRIGHT", -26, -5)
	card.fold.icon = card.fold:CreateTexture(nil, "ARTWORK")
	card.fold.icon:SetAllPoints()
	card.fold:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	card.fold:SetScript("OnClick", function()
		mod.db.dungeonCard = not mod.db.dungeonCard
		RefreshCard()
	end)
	card.title = Look:Font(card:CreateFontString(nil, "OVERLAY"), 13)
	card.title:SetPoint("TOP", 0, -9)
	card.title:SetPoint("LEFT", back, "RIGHT", 8, 0)
	card.title:SetPoint("RIGHT", card.fold, "LEFT", -4, 0)
	card.title:SetJustifyH("LEFT")
	card.title:SetWordWrap(false)
	card.scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
	card.scroll:SetPoint("TOPLEFT", 10, -32)
	card.scroll:SetPoint("BOTTOMRIGHT", -28, 8)
	card.child = CreateFrame("Frame", nil, card.scroll)
	card.child:SetWidth(CARD_W - 40)
	card.text = Look:Font(card.child:CreateFontString(nil, "OVERLAY"), 12)
	card.text:SetPoint("TOPLEFT")
	card.text:SetWidth(CARD_W - 40)
	card.text:SetJustifyH("LEFT")
	card.text:SetSpacing(2)
	card.scroll:SetScrollChild(card.child)
	card:Hide()
end

local cardMap                   -- the dungeon map the card was last filled for (API.lua's callbacks)

-- what a dungeon map is, for other addons (API.lua): { mapID, instances = { { name, minLevel,
-- maxLevel, raid, bosses = { name, ... } }, ... } }
local function Info(mapID, insts)
	local list = {}
	for _, inst in ipairs(insts) do
		local bosses = {}
		for i, b in ipairs((Places().bosses or {})[inst[1]] or {}) do bosses[i] = b end
		list[#list + 1] = { name = S.InstanceName(inst), minLevel = inst[4], maxLevel = inst[5], raid = inst[3] and true or false, bosses = bosses }
	end
	return { mapID = mapID, instances = list }
end

RefreshCard = function()
	if not map then return end
	local mapID = map:GetMapID()
	-- on a dungeon's map; or over the world map, for a dungeon the client has no map of (its portal clicked)
	local onView = map:IsShown() and view and view:IsShown() or false
	local onMap = not onView and map:IsShown() and not mod.IsStitched() and IsDungeonMap(mapID)
	local onWorld = not onView and not onMap and map:IsShown() and mod.IsStitched() and portalCard ~= nil
	if not onMap and cardMap then
		cardMap = nil
		if mod.OnDungeonMap then mod.OnDungeonMap(nil) end
	end
	if onView or (not onMap and not onWorld) then
		if card then card:Hide() end
		if onView then FillSide() end
		return
	end
	if not card then Card() end
	local insts
	if onMap then
		local e = Index()[mapID]
		insts = e and e.insts or {}
	else
		insts = onView and { view.inst } or portalCard
		mapID = nil
	end
	local info = Info(mapID, insts)
	if onMap and cardMap ~= mapID then
		cardMap = mapID
		if mod.OnDungeonMap then mod.OnDungeonMap(info) end
	end
	local back = onMap or onView
	card.back:SetShown(back)
	card.close:SetShown(onWorld)
	card.title:SetPoint("LEFT", back and card.back or card, back and "RIGHT" or "LEFT", back and 8 or 10, 0)
	local head = {}
	for _, inst in ipairs(insts) do head[#head + 1] = S.InstanceName(inst) .. (Range(inst) and ("  " .. Range(inst)) or "") end
	local mapInfo = mapID and C_Map.GetMapInfo(mapID)
	card.title:SetText(#head > 0 and ("|cffffd100" .. table.concat(head, ", ") .. "|r") or ("|cffffd100" .. (mapInfo and mapInfo.name or "") .. "|r"))
	local open = mod.db.dungeonCard
	card.fold.icon:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	local lines = {}
	if open and mod.db.dungeonBosses and insts[1] then
		local bosses = (Places().bosses or {})[insts[1][1]]
		if bosses and #bosses > 0 then
			lines[#lines + 1] = "|cffe6c27a" .. L["Bosses"] .. "|r"
			for i, name in ipairs(bosses) do lines[#lines + 1] = ("|cff998866%d.|r %s"):format(i, name) end
		end
	end
	-- other addons' sections (API.lua): a title and lines of their own, after ours
	if open and mod.CardSections then
		for _, section in ipairs(mod.CardSections()) do
			local ok, title, extra = pcall(section, info)
			if not ok then geterrorhandler()(title)
			elseif type(title) == "string" and type(extra) == "table" and #extra > 0 then
				if #lines > 0 then lines[#lines + 1] = " " end
				lines[#lines + 1] = "|cffe6c27a" .. title .. "|r"
				for i = 1, math.min(#extra, 40) do lines[#lines + 1] = tostring(extra[i]) end
			end
		end
	end
	card.text:SetText(table.concat(lines, "\n"))
	local h = #lines > 0 and math.min((card.text:GetStringHeight() or 0) + 4, math.max(80, sc:GetHeight() - 120)) or 0
	card.child:SetHeight((card.text:GetStringHeight() or 0) + 4)
	card.scroll:SetShown(#lines > 0)
	card:SetHeight(h > 0 and h + 42 or 32)
	card:Show()
end
-- the view's side panel: rows of one tab (bosses, quests, loot), each made as needed and kept
-- NeedRoll's window: at this dungeon's loot (on `boss`), or its map (`what` "map") or a quest (`quest`),
-- through NeedRoll's own calls (NeedRoll_ShowLoot ...: its API.md) where it has them; else just opened
-- (its /nr toggles: an open window is only brought up, not closed). The dungeon by its English name
-- first (a wing's, "Scarlet Monastery - Library", is NeedRoll's "Scarlet Monastery: Library": it reads
-- past punctuation), then its instance map ID (a boss then opens the wing it's in), then a boss alone
local function OpenNeedRoll(boss, what, quest)
	if quest then
		local show = _G.NeedRoll_ShowQuest
		if type(show) == "function" then
			local ok, done = pcall(show, quest)
			if ok and done then return end
		end
	end
	local show = what == "map" and _G.NeedRoll_ShowMap or _G.NeedRoll_ShowLoot
	if type(show) == "function" and view and view.inst then
		local inst = view.inst
		local tries = { { inst[2], boss } }
		if inst[1] > 0 then tries[#tries + 1] = { inst[1], boss } end
		if boss then tries[#tries + 1] = { nil, boss } end
		for _, t in ipairs(tries) do
			local ok, done = pcall(show, t[1], t[2])
			if ok and done then return end
		end
	end
	for _, name in ipairs({ "NeedRollFrame", "NeedRollNativeFrame" }) do
		local f = _G[name]
		if f and f.IsShown and f:IsShown() then
			if f.Raise then f:Raise() end
			return
		end
	end
	local open = NeedRoll()
	if open then pcall(open, "") end
end

FillSide = function()
	if not view or not view.side or not view:IsShown() then return end
	local side, inst = view.side, view.inst
	side.title:SetText("|cffffd100" .. S.InstanceName(inst) .. "|r")
	side.sub:SetText((Range(inst) and (LEVEL or "Level") .. " " .. Range(inst) or "") .. (inst[3] and ("   |cffbbbbbb" .. L["Raid"] .. "|r") or ""))
	-- 3 uniform top tabs inside the docked drawer: Bosses, Route (default), Loot
	local shown = {
		bosses = mod.db.dungeonBosses ~= false,
		route = true,
		loot = mod.db.dungeonLoot ~= false,
	}
	local tab = mod.db.dungeonTab
	if not shown[tab] then tab = shown.route and "route" or shown.bosses and "bosses" or "loot" end
	local visTabs = {}
	for _, b in ipairs(side.tabs) do
		local on = shown[b.key] and true or false
		b:SetShown(on)
		if on then visTabs[#visTabs + 1] = b end
	end
	local boxW = (side.box and Safe.Width(side.box)) or (DC.SIDE_W - DC.LOG_BAR - 2)
	local tabGap = 4
	local tabW = #visTabs > 0 and math.max(52, math.floor((boxW - 8 - (#visTabs - 1) * tabGap) / #visTabs)) or 64
	for i, b in ipairs(visTabs) do
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", side.box, "TOPLEFT", 4 + (i - 1) * (tabW + tabGap), -3)
		b:SetSize(tabW, 24)
		if b.SetActive then b:SetActive(b.key == tab) end
	end
	-- what to show: { kind = "row" | "text" | "button" | "link", ... }
	local items = {}
	local function Text(t) items[#items + 1] = { kind = "text", t } end
	-- (the route engine lists a dungeon's bosses with their floors, kills and loot: DungeonRoutes.lua)
	local engineBosses = tab == "bosses" and mod.FillBossesSide and mod.FillBossesSide(side, inst, items, Text)
	if engineBosses then
		-- (listed above)
	elseif tab == "bosses" then
		local bosses = (Places().bosses or {})[inst[1]] or {}
		for i, name in ipairs(bosses) do
			items[#items + 1] = { kind = "row", ("|cff998866%d.|r  %s"):format(i, name), click = NeedRoll() and function() OpenNeedRoll(name, IsShiftKeyDown() and "map" or nil) end,
				tip = function(owner)
					GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
					GameTooltip:AddLine(name, 1, 0.82, 0)
					GameTooltip:AddLine(Gold(NeedRoll() and L["Click: see its loot in NeedRoll"] or L["See the Loot tab for loot"]), 0.6, 0.6, 0.6)
					if _G.NeedRoll_ShowMap then GameTooltip:AddLine(Gold(L["Shift-click: where it is, on NeedRoll's map"]), 0.6, 0.6, 0.6) end
					GameTooltip:Show()
				end }
		end
		if #bosses == 0 then Text("|cff998866" .. L["The game lists no bosses for it."] .. "|r") end
		if mod.DungeonJournalPage(inst) then
			items[#items + 1] = { kind = "button", L["Open in Dungeon Journal"], click = function() mod.OpenDungeonJournal(inst) end }
		end
		-- other addons' sections (API.lua)
		for _, section in ipairs(mod.CardSections and mod.CardSections() or {}) do
			local ok, title, lines = pcall(section, Info(nil, { inst }))
			if not ok then geterrorhandler()(title)
			elseif type(title) == "string" and type(lines) == "table" and #lines > 0 then
				Text(" ")
				Text("|cffe6c27a" .. title .. "|r")
				for i = 1, math.min(#lines, 40) do Text(tostring(lines[i])) end
			end
		end
	elseif tab == "route" and mod.FillRouteSide then
		mod.FillRouteSide(side, inst, items, Text)
	elseif tab == "floors" then
		for i = 1, #view.floors do items[#items + 1] = { kind = "thumb", floor = i } end
	else
		if mod.FillLootSide and mod.FillLootSide(side, inst, items, Text) then
			-- handled by integrated AtlasLoot / Xius Maps loot bridge
		elseif NeedRoll() then
			Text(L["NeedRoll lists this dungeon's loot: what every boss drops, what you've collected, and a wishlist."])
			items[#items + 1] = { kind = "button", L["Open NeedRoll"], click = function() OpenNeedRoll() end }
		elseif ns.Client ~= "Forever" then
			Text(L["This dungeon's loot is in the game's Adventure Guide."])
		else
			Text(L["Install AtlasLootClassic or a compatible loot addon to browse boss loot tables here."])
		end
	end
	-- lay them out
	for _, pool in pairs(side.pool) do for _, w in ipairs(pool) do w:Hide() end end
	local used = { row = 0, text = 0, button = 0, link = 0, thumb = 0 }
	side.filledW = side:GetWidth()
	local listW = side.scroll:GetWidth()
	local width, y = (listW and listW > 100) and (listW - 4) or (DC.SIDE_W - DC.LOG_BAR - 12), 0
	side.child:SetWidth(width)
	local halfOpen = false                          -- (a half-width button waits for its partner)
	for _, it in ipairs(items) do
		if halfOpen and not (it.kind == "button" and it.half) then y = y + 34 halfOpen = false end
		used[it.kind] = used[it.kind] + 1
		local w = side.pool[it.kind][used[it.kind]]
		if not w then
			if it.kind == "row" then
				w = CreateFrame("Button", nil, side.child)
				w:SetHeight(24)
				local hl = w:CreateTexture(nil, "HIGHLIGHT")
				hl:SetAllPoints()
				hl:SetColorTexture(1, 0.82, 0, 0.14)
				w.left = Look:Font(w:CreateFontString(nil, "OVERLAY"), 12)
				w.left:SetPoint("LEFT", 4, 0)
				w.left:SetJustifyH("LEFT")
				w.left:SetWordWrap(false)
				w.right = Look:Font(w:CreateFontString(nil, "OVERLAY"), 11)
				w.right:SetPoint("RIGHT", -4, 0)
				w.left:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
				w:SetScript("OnEnter", function(self) if self.item.tip then self.item.tip(self) end end)
				w:SetScript("OnLeave", GameTooltip_Hide)
				w:SetScript("OnClick", function(self) if self.item.click then self.item.click() end end)
			elseif it.kind == "text" then
				w = Look:Font(side.child:CreateFontString(nil, "OVERLAY"), 12)
				w:SetJustifyH("LEFT")
				w:SetSpacing(3)
			elseif it.kind == "button" then
				w = Look:CreateNavButton(side.child, "", { height = 24, fontSize = 11, align = "CENTER" })
				w:SetSize(150, 24)
				w:SetScript("OnClick", function(self) if self.item.click then self.item.click() end end)
			elseif it.kind == "thumb" then
				-- a floor's picture, small (its 12 tiles), its name under it; click: that floor
				w = CreateFrame("Button", nil, side.child, "BackdropTemplate")
				w:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
				w:SetBackdropColor(0.05, 0.04, 0.03, 0.9)
				w.tiles = {}
				for k = 1, 12 do w.tiles[k] = w:CreateTexture(nil, "ARTWORK") end
				w.picture = w:CreateTexture(nil, "ARTWORK")
				w.picture:SetPoint("TOPLEFT", 1, -1)
				w.picture:SetPoint("BOTTOMRIGHT", -1, 1)
				w.picture:Hide()
				local hl = w:CreateTexture(nil, "HIGHLIGHT")
				hl:SetPoint("TOPLEFT", 1, -1)
				hl:SetPoint("BOTTOMRIGHT", -1, 1)
				hl:SetColorTexture(1, 0.85, 0.5, 0.15)
				w.name = Look:Font(w:CreateFontString(nil, "OVERLAY"), 11)
				w.name:SetPoint("TOP", w, "BOTTOM", 0, -3)
				w.name:SetWordWrap(false)
				w:SetScript("OnClick", function(self) ShowFloor(self.item.floor) end)
			else
				w = CreateFrame("EditBox", nil, side.child, "InputBoxTemplate")
				w:SetSize(width - 12, 22)
				w:SetAutoFocus(false)
				w:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.item[1]) self:HighlightText() end end)
				w:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
				w:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
			end
			side.pool[it.kind][used[it.kind]] = w
		end
		w.item = it
		w:ClearAllPoints()
		if it.kind == "row" then
			w:SetPoint("TOPLEFT", 0, -y)
			w:SetWidth(width)
			w.left:SetText(it[1])
			w.right:SetText(it.right or "")
			y = y + 24
		elseif it.kind == "text" then
			w:SetPoint("TOPLEFT", 4, -y - 4)
			w:SetWidth(width - 8)
			w:SetText(it[1])
			y = y + (w:GetStringHeight() or 14) + 10
		elseif it.kind == "button" then
			local full = width - 8
			if w.Label then w.Label:SetText(it[1] or "") else w:SetText(it[1]) end
			if it.half then
				-- (two across: the first waits, the second beside it, then on down)
				local bw = math.floor((full - 6) / 2)
				w:SetSize(bw, 24)
				if halfOpen then
					w:SetPoint("TOPLEFT", 4 + bw + 6, -y - 2)
					y = y + 30
					halfOpen = false
				else
					w:SetPoint("TOPLEFT", 4, -y - 2)
					halfOpen = true
				end
			else
				w:SetSize(it.wide and full or it.width or 150, 24)
				w:SetPoint("TOPLEFT", 4, -y - 2)
				y = y + 30
			end
		elseif it.kind == "thumb" then
			-- (two across: the second beside the first, then on down)
			local tw = math.floor((width - 10) / 2)
			local th = math.floor(tw * DC.PIC_H / DC.PIC_W)
			local col = (used.thumb - 1) % 2
			w:SetSize(tw, th)
			w:SetPoint("TOPLEFT", 2 + col * (tw + 6), -y - 2)
			local s = (tw - 2) / DC.PIC_W
			local f = view.floors[it.floor]
			local hasTiles = f and f.tiles and #f.tiles > 0
			local hasImage = (not hasTiles) and f and f.image and f.image.file
			for k, t in ipairs(w.tiles) do
				if hasTiles then
					local c, r = (k - 1) % 4, math.floor((k - 1) / 4)
					local cw, ch = math.min(256, DC.PIC_W - c * 256), math.min(256, DC.PIC_H - r * 256)
					t:SetTexture(f.tiles[k], nil, nil, "TRILINEAR")
					t:SetSize(cw * s, ch * s)
					t:SetPoint("TOPLEFT", 1 + c * 256 * s, -1 - r * 256 * s)
					t:SetTexCoord(0, cw / 256, 0, ch / 256)
					t:Show()
				else
					t:Hide()
				end
			end
			if w.picture then
				if hasImage then
					w.picture:SetTexture(f.image.file, nil, nil, "TRILINEAR")
					w.picture:SetTexCoord(0, f.image.right or (DC.PIC_W / 1024), 0, f.image.bottom or (DC.PIC_H / 1024))
					w.picture:Show()
				else
					w.picture:Hide()
				end
			end
			w.name:SetWidth(tw)
			w.name:SetText(view.FloorName(it.floor))
			if col == 1 or it.floor == #view.floors then y = y + th + 22 end
		else
			w:SetPoint("TOPLEFT", 10, -y - 2)
			w:SetText(it[1])
			w:SetCursorPosition(0)
			y = y + 30
		end
		w:Show()
	end
	if halfOpen then y = y + 34 end
	side.child:SetHeight(math.max(1, y))
	-- (the same tab refreshed, a stop ticked off or a floor changed: the list stays where it was scrolled)
	local keep = side.keepTab == tab and side.keepInst == inst and (side.scroll:GetVerticalScroll() or 0) or 0
	side.keepTab, side.keepInst = tab, inst
	side.scroll:SetVerticalScroll(keep)
	side.LightThumbs()
end

--------------------------------------------------------------------------------
-- Boss pins: where each boss is on the floor shown (Data/DungeonBosses.lua, from the journals and
-- the places set by hand), numbered as the Bosses tab lists them; with "Dungeon maps: bosses".
-- The placer (/xmap bosses, on a dungeon's map): click where the boss named in its bar is, and
-- it goes on to the next; right-click skips one, shift-click takes the last one back. What it places
-- is kept in XiusMapsDB (worldmap, bossPlaced), shown over the shipped places at once, and
-- tools/map-dungeons/bosses.py --import brings it into the data.
--------------------------------------------------------------------------------

local PIN_SIZE = 22

-- (as Kept's; a map built from the minimap pictures has its own floors, so its own places: "minimap:<mapID>")
local function InstKey(inst)
	local key = inst and (inst[1] ~= 0 and inst[1] or inst[2])
	if key and view and view.source == "minimap" and view.inst == inst then return "minimap:" .. key end
	return key
end

-- the game's bosses of the instance shown, in its order, and any placed by hand that it doesn't list
local function BossNames(inst)
	local names, seen = {}, {}
	for _, n in ipairs((Places().bosses or {})[inst[1]] or {}) do
		if not seen[n] then names[#names + 1], seen[n] = n, true end
	end
	local key = InstKey(inst)
	for _, src in ipairs({ ns.MapDungeonBosses and ns.MapDungeonBosses[key], mod.db.bossPlaced and mod.db.bossPlaced[key] }) do
		local extra = {}
		for n in pairs(src or {}) do if not seen[n] then extra[#extra + 1] = n end end
		table.sort(extra)
		for _, n in ipairs(extra) do names[#names + 1], seen[n] = n, true end
	end
	return names
end

-- a boss's place: { floor, x, y }, the placer's over the shipped one; nil where it has none
local function BossAt(inst, name)
	ByMapID(mod.db.bossPlaced, inst)
	local key = InstKey(inst)
	local mine = mod.db.bossPlaced and mod.db.bossPlaced[key]
	if mine and mine[name] then return mine[name], true end
	local shipped = ns.MapDungeonBosses and ns.MapDungeonBosses[key]
	return shipped and shipped[name]
end

local function PinTip(pin)
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:AddLine(("%d. %s"):format(pin.index, pin.name), 1, 0.82, 0)
	if pin.mine then GameTooltip:AddLine(L["Placed by you (/xmap bosses)"], 0.6, 0.6, 0.6) end
	if NeedRoll() then GameTooltip:AddLine(Gold(L["Click: see its loot in NeedRoll"]), 0.6, 0.6, 0.6) end
	GameTooltip:Show()
end

local function BossPortraits(inst)
	if ns.Client ~= "Forever" or type(SetPortraitTextureFromCreatureDisplayID) ~= "function" then return {} end
	local portraits = mod.DungeonJournalBossDisplayIDs(inst) or {}
	local journal = C_EncounterJournal
	if inst[1] == 0 or not journal or type(EJ_GetEncounterInfoByIndex) ~= "function"
		or type(EJ_GetCreatureInfo) ~= "function" then return portraits end
	local journalID = Safe.Call(journal.GetInstanceForGameMap, inst[1])
	if not Safe.Finite(journalID) or journalID <= 0 then return portraits end
	local ids, seen = {}, {}
	-- Pass the instance explicitly so a map visit doesn't change the Journal's selection.
	for i = 1, 100 do
		local ok, name, _, encounter = pcall(EJ_GetEncounterInfoByIndex, i, journalID)
		name = Safe.Value(name)
		if not ok or type(name) ~= "string" or name == "" then break end
		if seen[name] then
			ids[name] = nil
		elseif Safe.Finite(encounter) and encounter > 0 then
			-- Blizzard's own map pin uses the encounter's first creature.
			local got, _, _, _, display = pcall(EJ_GetCreatureInfo, 1, encounter)
			if got and Safe.Finite(display) and display > 0 then ids[name] = display end
		end
		seen[name] = true
	end
	for name, id in pairs(ids) do portraits[name] = id end
	return portraits
end

local function BossPinIcon(pin, displayID)
	if pin.displayID == displayID then return end
	pin.displayID = displayID
	local icon = pin.icon
	icon:SetTexCoord(0, 1, 0, 1)
	if displayID then
		icon:SetTexture(nil)
		local ok = pcall(SetPortraitTextureFromCreatureDisplayID, icon, displayID)
		local texture = ok and Safe.Call(icon.GetTexture, icon)
		if texture and texture ~= 0 and texture ~= "" then return end
	end
	if not Atlas(icon, "DungeonSkull") then icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull") end
end

local function MakePin(i)
	local pin = CreateFrame("Button", nil, view.page)
	pin:SetSize(PIN_SIZE, PIN_SIZE)
	pin:SetFrameLevel(view.page:GetFrameLevel() + 5)
	pin.icon = pin:CreateTexture(nil, "ARTWORK")
	pin.icon:SetAllPoints()
	pin.ring = pin:CreateTexture(nil, "BACKGROUND")
	pin.ring:SetPoint("CENTER")
	pin.ring:SetSize(PIN_SIZE + 6, PIN_SIZE + 6)
	pin.ring:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	pin.ring:SetVertexColor(0, 0, 0, 0.7)
	pin.num = Look:Font(pin:CreateFontString(nil, "OVERLAY"), 11, "OUTLINE")
	pin.num:SetPoint("CENTER", pin, "BOTTOMRIGHT", -2, 3)
	pin.num:SetTextColor(1, 0.82, 0)
	pin:SetScript("OnEnter", PinTip)
	pin:SetScript("OnLeave", GameTooltip_Hide)
	pin:SetScript("OnClick", function(self, btn)
		if mod.OnDungeonBossPinClick and mod.OnDungeonBossPinClick(self, btn) then return end
		if NeedRoll() then OpenNeedRoll(self.name, IsShiftKeyDown() and "map" or nil) end
	end)
	view.bossPins[i] = pin
	return pin
end

PlacePins = function(pw, ph)
	view.bossPins = view.bossPins or {}
	local n = 0
	local inst = view.inst
	if inst and mod.db.dungeonBosses and view.floors and not (view.floors[view.floor] or {}).blank then
		local placing = view.placer
		for i, name in ipairs(BossNames(inst)) do
			local p, mine = BossAt(inst, name)
			if p and p[1] == view.floor then
				n = n + 1
				local pin = view.bossPins[n] or MakePin(n)
				pin.index, pin.name, pin.mine = i, name, mine
				pin.u, pin.v = p[2], p[3]                 -- (where on the picture, 0..1: the route engine reads it)
				view.bossPortraits = view.bossPortraits or BossPortraits(inst)
				BossPinIcon(pin, view.bossPortraits[name] or false)
				pin.num:SetText(i)
				pin:ClearAllPoints()
				pin:SetPoint("CENTER", view.page, "TOPLEFT", p[2] * pw, -p[3] * ph)
				pin:EnableMouse(not placing)
				-- (placing: the one just placed lit, the others dimmed)
				pin:SetAlpha(placing and (placing.last == name and 1 or 0.6) or 1)
				pin:Show()
			end
		end
	end
	for i = n + 1, #view.bossPins do view.bossPins[i]:Hide() end
	if mod.OnPlaceDungeonPins then mod.OnPlaceDungeonPins(view, pw, ph) end
end

local function RedrawPins()
	local pw, ph = view.page:GetSize()
	if pw and pw > 0 then PlacePins(pw, ph) end
end
mod.RedrawBossPins = function() if view and view:IsShown() then RedrawPins() end end

-- the placer's bar, over the picture's top: the boss to place, Skip, Undo, Done
local function PlacerBar()
	if view.placerBar then return view.placerBar end
	local bar = CreateFrame("Frame", nil, view)
	bar:SetPoint("TOP", view.port, "TOP", 0, -6)
	bar:SetSize(660, 38)
	bar:SetFrameLevel(view:GetFrameLevel() + 30)
	bar:EnableMouse(true)
	Look:Panel(bar, { inset = 0, alpha = 0.92 })
	bar.text = Look:Font(bar:CreateFontString(nil, "OVERLAY"), 12)
	bar.text:SetPoint("LEFT", 10, 0)
	bar.text:SetPoint("RIGHT", -240, 0)
	bar.text:SetJustifyH("LEFT")
	bar.text:SetWordWrap(false)
	local function Btn(label, x, fn)
		local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
		b:SetSize(70, 24)
		b:SetPoint("RIGHT", x, 0)
		b:SetText(label)
		b:SetScript("OnClick", fn)
		return b
	end
	Btn(L["Done"], -8, function() mod:ToggleBossPlacer() end)
	Btn(L["Undo"], -82, function() mod.BossPlacerUndo() end)
	Btn(L["Skip"], -156, function() mod.BossPlacerNext() end)
	mod.padRoots[#mod.padRoots + 1] = bar      -- (the gamepad's cursor presses its buttons: Gamepad.lua)
	view.placerBar = bar
	return bar
end

local function PlacerShow()
	local pl = view.placer
	if not pl then return end
	local name = pl.names[pl.at]
	if name then
		local p = BossAt(view.inst, name)
		local where = p and (" |cff998866" .. L["(placed: click to move it)"] .. "|r") or ""
		PlacerBar().text:SetText(("|cffffd100%d / %d|r  %s%s  |cff998866%s|r"):format(pl.at, #pl.names, name, where,
			L["click where it is; right-click skips"]))
	else
		PlacerBar().text:SetText("|cffffd100" .. L["Every boss gone through: Done, or Undo"] .. "|r")
	end
	RedrawPins()
end

-- the cursor on the picture: 0..1 across and down (nil off it; `clamp`: kept to its edge)
local function PageAt(clamp)
	local x, y = Safe.CursorPosition()
	local es = Safe.EffectiveScale(view.page, 1)
	local l, t, w, h = Safe.Left(view.page), Safe.Top(view.page), Safe.Width(view.page), Safe.Height(view.page)
	if not (x and y and l and t and w and h and w > 0 and h > 0 and es > 0) then return end
	local px, py = (x / es - l) / w, (t - y / es) / h
	if clamp then return math.max(0, math.min(1, px)), math.max(0, math.min(1, py)) end
	if px < 0 or px > 1 or py < 0 or py > 1 then return end
	return px, py
end

local function Round4(x) return math.floor(x * 1e4 + 0.5) / 1e4 end

local function Placed(make)
	local key = InstKey(view.inst)
	mod.db.bossPlaced = mod.db.bossPlaced or {}
	if make and not mod.db.bossPlaced[key] then mod.db.bossPlaced[key] = {} end
	return mod.db.bossPlaced[key]
end

local function PlacerClick()
	local pl = view.placer
	local name = pl and pl.names[pl.at]
	local px, py = PageAt()
	if not (name and px) then return end
	local mine = Placed(true)
	pl.undo[#pl.undo + 1] = { at = pl.at, name = name, was = mine[name] }
	mine[name] = { view.floor, Round4(px), Round4(py) }
	pl.last = name
	Sound("U_CHAT_SCROLL_BUTTON")
	pl.at = pl.at + 1
	PlacerShow()
end

function mod.BossPlacerNext()
	local pl = view and view.placer
	if not pl or pl.at > #pl.names then return end
	pl.undo[#pl.undo + 1] = { at = pl.at, skip = true }
	pl.at = pl.at + 1
	PlacerShow()
end

function mod.BossPlacerUndo()
	local pl = view and view.placer
	local u = pl and tremove(pl.undo)
	if not u then return end
	if not u.skip then
		local mine = Placed(true)
		mine[u.name] = u.was
		if not next(mine) then mod.db.bossPlaced[InstKey(view.inst)] = nil end
	end
	pl.at, pl.last = u.at, nil
	PlacerShow()
end

-- /xmap bosses: the placer on the dungeon's map shown, or off
function mod:ToggleBossPlacer()
	if view and view.placer then
		view.placer = nil
		if view.placerBar then view.placerBar:Hide() end
		RedrawPins()
		ns:Print(L["Boss places saved in XiusMapsDB (worldmap, bossPlaced) once you /reload or log out; tools/map-dungeons/bosses.py --import adds them to Xius Maps' data."])
		return
	end
	if not (view and view:IsShown() and view.inst) or (view.floors[view.floor] or {}).blank then
		ns:Print(L["Open a dungeon's map first: /xmap bosses places its bosses on it."])
		return
	end
	EndMarkup(false)
	local names = BossNames(view.inst)
	if #names == 0 then
		ns:Print(L["The game lists no bosses for it."])
		return
	end
	if not mod.db.dungeonBosses then mod.db.dungeonBosses = true end   -- (placing them: shown)
	view.placer = { names = names, at = 1, undo = {} }
	view.hint:Hide()
	PlacerBar():Show()
	PlacerShow()
end
mod.BossPlacing = function() return view and view.placer and true or false end
mod.BossPlacerClick = function() PlacerClick() end

mod.RefreshDungeonCard = function() Recolour() RefreshCard() FillSide() mod.RedrawBossPins() end   -- (settings changed: mod:Refresh)

-- /xmap dungeons: which map each entrance opens (none: the client has no map of it by that name)
function mod:DungeonDiag()
	local found, total = 0, 0
	for _, g in ipairs(Places().instances or {}) do
		for _, inst in ipairs(g[4]) do
			total = total + 1
			local id = DungeonMap(inst)
			local info = id and C_Map.GetMapInfo(id)
			if id then found = found + 1 end
			ns:Print(("%s: %s"):format(S.InstanceName(inst), id and ("map %d, %s"):format(id, info and info.name or "?") or "|cffff6060no map|r"))
		end
	end
	ns:Print(("Dungeon maps: %d of %d entrances open one."):format(found, total))
end

--------------------------------------------------------------------------------
-- /xmap entrance <name>: where you stand, as the line for build.py's ENTRANCES
--------------------------------------------------------------------------------

function mod:Entrance(name)
	name = name and strtrim(name) or ""
	if name == "" then
		ns:Print(L["Stand in the portal and say which: /xmap entrance Dire Maul - East (the name as Xius Maps lists it)."])
		return
	end
	local mapID, x, y, pos = Safe.PlayerPos()
	local ok, cont, world
	if pos then
		ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
	end
	local wx, wy = Safe.XY(world)
	if not (x and ok and wx and S.Rect(mapID)) then
		ns:Print(L["Where you are isn't on the world map here."])
		return
	end
	-- the tables' order of the two (S.FromYards'): the one that lands where you are
	local u, v = mod.ToWorld(mapID, x, y)
	local best, bestD
	for _, try in ipairs({ { wx, wy }, { wy, wx } }) do
		local tu, tv = S.FromYards(cont, try[1], try[2])
		local dist = tu and ((tu - u) ^ 2 + (tv - v) ^ 2)
		if dist and (not bestD or dist < bestD) then best, bestD = try, dist end
	end
	if not best then
		ns:Print(L["Where you are isn't on the world map here."])
		return
	end
	local line = ('"%s": [(%d, %.1f, %.1f)],'):format(name, cont, best[1], best[2])
	tinsert(mod.db.entrances, line)
	ns:Print(line)
	ns:Print(L["Saved too (XiusMapsDB: worldmap, entrances) once you /reload or log out."])
end

--------------------------------------------------------------------------------

function mod:DungeonOptions(opts, get, set, off)
	opts.dungeonMaps = { type = "toggle", name = L["Dungeon maps"], order = 31.02, width = "full", get = get, disabled = off,
		set = function(_, v) mod.SetDungeonMaps(v) end,
		desc = L["Xius Maps' maps of dungeons and raids: Blizzard's where the client has one, the ones drawn for WoW Forever's where it has none. Off: inside a dungeon the map stays the world map, and an entrance's card opens over it instead."] }
	opts.dungeonInside = { type = "toggle", name = L["Dungeon maps inside dungeons"], order = 31.025, width = "full", get = get, set = set, disabled = off,
		desc = L["Opening the map inside a dungeon or raid shows that dungeon's map. Off: the map opens there as the game's own would, and a dungeon's map still opens from its entrance on the world map. With Dungeon Journal installed, its map is left to it inside a dungeon it has a page for."] }
	opts.dungeonBosses = { type = "toggle", name = L["Dungeon maps: bosses"], order = 31.1, width = "full", get = get, set = set, disabled = off,
		desc = L["A dungeon's map lists its bosses, in the game's order, and pins where they are."] }
	opts.dungeonMinimap = { type = "toggle", name = L["Dungeon maps from the minimap"], order = 31.03, width = "full", get = get, disabled = off,
		set = function(info, v) set(info, v) if view and view:IsShown() then CloseView() end end,
		desc = L["Where Xius Maps has one, a dungeon's map built from the game's own minimap pictures (what the minimap draws inside) instead of its drawn map. Dungeons with no other map use it anyway."] }
	opts.dungeonLevels = { type = "toggle", name = L["Dungeon level ranges"], order = 31.05, width = "full", get = get, set = set, disabled = off,
		desc = L["Each dungeon entrance's level range under its icon, coloured for your level."] }
	opts.dungeonLoot = { type = "toggle", name = "Show dungeon loot tab", order = 31.2, width = "full", get = get, set = set, disabled = off,
		desc = "Displays the Loot tab alongside Bosses and Route in the right-hand docked drawer." }
	opts.entranceClick = { type = "select", name = L["Clicking a dungeon entrance opens"], order = 31.3, get = get, set = set, disabled = off,
		values = { map = L["Its map"], journal = L["Its Dungeon Journal page"] }, sorting = { "map", "journal" },
		desc = L["With Dungeon Journal installed, an entrance can open that dungeon's page in it instead of its map (its map still opens where Dungeon Journal has no page for it)."] }
end

-- Forever's LFGDungeons table distinguishes these wings. The Dungeon Finder lists
-- Scarlet Monastery as one dungeon, so its wings use the portal or area name.
local WING_LFG = {
	[189] = {},
	[229] = { [31] = "Lower Blackrock Spire", [43] = "Upper Blackrock Spire" },
	[429] = { [33] = "Dire Maul - East", [35] = "Dire Maul - West", [37] = "Dire Maul - North" },
}
-- Outdoor portal centers in world yards, by world map ID, from Classic Era's AreaTrigger table:
-- Classic dungeon entrance area triggers.
local WING_PORTALS = {
	[0] = { instanceID = 189, radius = 10,  -- Tirisfal Glades
		{ 2924.38, -798.429, "Scarlet Monastery - Graveyard" },
		{ 2925.18, -820.545, "Scarlet Monastery - Cathedral" },
		{ 2877.98, -839.267, "Scarlet Monastery - Armory" },
		{ 2859.73, -824.91, "Scarlet Monastery - Library" },
	},
	-- Forever's East entrance was observed 27 yards from the Era center.
	[1] = { instanceID = 429, radius = 35,  -- Feralas
		{ -3730.48, 933.975, "Dire Maul - East" },
		{ -3981.58, 771.193, "Dire Maul - East" },
		{ -4028.21, 123.966, "Dire Maul - East" },
		{ -3837.79, 1250.23, "Dire Maul - West" },
		{ -3741.96, 1249.18, "Dire Maul - West" },
		{ -3520.65, 1068.72, "Dire Maul - North" },
	},
}
local wingNames = {}
local pendingPortal
local confirmedWing                   -- a wing identified during this visit

local function SavedWing()
	return mod.char and mod.char.dungeonWing or confirmedWing
end

function mod.SampleDungeonPortal()
	pendingPortal = nil
	if Safe.Call(IsInInstance) ~= false then return end
	-- Guarded outdoor position via C_Map (never calls restricted UnitPosition).
	local mapID, mx, my, pos = Safe.PlayerPos()
	if not (mapID and mx and my and pos and C_Map and C_Map.GetWorldPosFromMapPos) then return end
	local ok, worldID, worldVec = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
	if not ok then return end
	worldID = Safe.Number(worldID)
	local x, y = Safe.XY(worldVec)
	if not Safe.Finite(x, y, worldID) or (x == 0 and y == 0) then return end
	local portals = WING_PORTALS[worldID]
	if not portals then return end
	local radiusSquared = portals.radius^2
	for _, portal in ipairs(portals) do
		if (x - portal[1])^2 + (y - portal[2])^2 <= radiusSquared
			or (y - portal[1])^2 + (x - portal[2])^2 <= radiusSquared then
			pendingPortal = { instanceID = portals.instanceID, wing = portal[3] }
			return
		end
	end
end

local function InstanceIDs()
	if not Safe.Call(IsInInstance) then return end
	local _, _, _, _, _, _, _, instID, _, lfgID = GetInstanceInfo()
	instID = Safe.Value(instID)
	if instID and instID ~= 0 then return instID, Safe.Value(lfgID) end
end

local function WingHere(instID, lfgID, portalWing)
	local lfgs = ns.Client == "Forever" and WING_LFG[instID]
	if not lfgs then return end
	local wing = lfgs[lfgID]
	if not wing then
		local names = wingNames[instID]
		if not names then
			names = {}
			for _, floor in ipairs((ns.MapDungeonMaps or {})[instID] or {}) do
				local name = floor.wing or (instID == 189 and floor.name and "Scarlet Monastery - " .. floor.name)
				if name then
					names[DungeonNameKey(name)] = name
					if floor.name then names[DungeonNameKey(floor.name)] = name end
				end
			end
			for id, name in pairs(lfgs) do
				local info = C_LFGInfo and Safe.Call(C_LFGInfo.GetDungeonInfo, id)
				local localized = info and Safe.Value(info.name)
				if localized and localized ~= "" then names[DungeonNameKey(localized)] = name end
			end
			wingNames[instID] = names
		end
		wing = names[DungeonNameKey(Safe.Call(GetSubZoneText))] or names[DungeonNameKey(Safe.Call(GetMinimapZoneText))]
			or names[DungeonNameKey(Safe.Call(GetZoneText))]
	end
	wing = wing or portalWing
	local saved = SavedWing()
	if wing then
		if type(saved) ~= "table" or saved[1] ~= instID or saved[2] ~= wing then
			saved = { instID, wing }
		end
		confirmedWing = saved
		if mod.char then mod.char.dungeonWing = saved end
	end
	if type(saved) == "table" and saved[1] == instID then return saved[2], saved end
end

local function ConfirmPortalWing(event, instID, initialLogin, reloading)
	local portal = pendingPortal
	if not portal then return end
	if event == "PLAYER_ENTERING_WORLD" then
		if initialLogin or reloading then pendingPortal = nil return end
		portal.entered = true
	elseif event == "LOADING_SCREEN_DISABLED" then
		portal.closedAt = GetTime()
	else
		return
	end
	if not portal.entered then return end
	-- The instance ID can catch up as the loading screen closes. Either event can arrive first.
	local matches = instID == portal.instanceID and (not portal.closedAt or GetTime() - portal.closedAt <= 2)
	if matches or portal.closedAt then pendingPortal = nil end
	if matches then return portal.wing end
end

-- the dungeon you're in, as Places.lua has it (nil: not in one, or one it doesn't list); one with no
-- entrance yet (unplaced) too. (WoW Forever's own the tables had no mapID for were never found: The
-- Drowned City's map didn't open inside it; they have their instance's mapID now, #149)
function InstanceHere()
	local instID, lfgID = InstanceIDs()
	if not instID then return end
	local wing, record = WingHere(instID, lfgID)
	local places = Places()
	local first
	for _, g in ipairs(places.instances or {}) do
		for _, inst in ipairs(g[4]) do
			if inst[1] == instID then
				if not wing then return inst end
				if inst[2] == wing then return inst, record end
				first = first or inst
			end
		end
	end
	if first then return first end
	for _, inst in ipairs(places.unplaced or {}) do
		if inst[1] == instID then return inst end
	end
end

function mod.ActiveDungeonWing()
	if not (map and map:IsShown() and MapsOn()) or mod.db.dungeonInside == false or NeedRollMap() then return end
	local record = SavedWing()
	if type(record) == "table" and InstanceIDs() == record[1] then return record, record == confirmedWing end
end

-- Instance and zone events can arrive before Blizzard's world map has loaded.
function mod.NoteDungeonWing(event, initialLogin, reloading)
	if ns.Client ~= "Forever" then return end
	local previous = confirmedWing
	if event == "PLAYER_ENTERING_WORLD" then confirmedWing = nil end
	local instID, lfgID = InstanceIDs()
	local portalWing = ConfirmPortalWing(event, instID, initialLogin, reloading)
	if not instID then return end
	WingHere(instID, lfgID, portalWing)
	if confirmedWing and confirmedWing ~= previous and map and map:IsShown() and not (view and view:IsShown())
		and MapsOn() and mod.db.dungeonInside ~= false and not NeedRollMap() then
		local inst, record = InstanceHere()
		if inst and record then mod.DungeonJournalHandlesMap(inst, record, true) end
	end
end

-- a dungeon you've been inside counts as found ("Only places you've found"), remembered per character:
-- an entrance whose ground the map's explored pieces don't cover (Blackfathom Deeps, under the Zoram
-- Strand's water; or reached by the group finder) never showed, done or not (#256)
local function NoteEntered()
	local inst = InstanceHere()
	if not inst or inst[1] == 0 or not mod.char then return end
	mod.char.entered = mod.char.entered or {}
	if mod.char.entered[inst[1]] then return end
	mod.char.entered[inst[1]] = true
	if S.RefreshFound then S.RefreshFound() end
end
-- the first dungeon you're in, once per account: where Xius Maps' map of it can be turned off (players hunted
-- for the switch). Not where Dungeon Journal's or NeedRoll's map is left to them, nor with it off already
local function NoteDungeonMap()
	local inst = InstanceHere()
	if not inst or mod.db.dungeonMapNoted or not MapsOn() or mod.db.dungeonInside == false then return end
	if mod.DungeonJournalHandlesMap(inst) or NeedRollMap() then return end
	mod.db.dungeonMapNoted = true
	ns:Print(L["Opening the map in a dungeon shows Xius Maps' map of it. To turn that off: Xius Maps' menu > Dungeons > Dungeon maps inside dungeons."])
end
function S.Entered(pin)
	local seen = mod.char and mod.char.entered
	if not seen or not pin.instances then return false end
	for _, inst in ipairs(pin.instances) do
		if seen[inst[1]] then return true end
	end
	return false
end

-- The outdoor entrance is a useful world position while the player's coordinates are indoors.
function mod.InstanceEntranceView()
	local instanceID = Safe.Value(select(8, GetInstanceInfo()))
	if not instanceID or instanceID == 0 then return end
	for _, g in ipairs(Places().instances or {}) do
		for _, inst in ipairs(g[4]) do
			if inst[1] == instanceID then
				local u, v = S.EntranceAt(g)
				if not u then return end
				local chain = S.ChainAt(u, v)
				local zone = chain[#chain]
				return u, v, math.min(mod.FitZoom(zone), mod.db.maxZoom or math.huge)
			end
		end
	end
end

-- The dungeon you're in, kept warm: the game lets go of a closed map's files, so every opening of its
-- map read each floor's 12 tiles again (the floor shown and the Floors tab's pictures of every floor:
-- 84 files in Shadowfang Keep), a second or two each time. Inside a dungeon its floors' files are
-- drawn on a frame that stays shown, a pixel across at almost no alpha (as Extras.lua keeps the world
-- map's art), a few a frame so going in doesn't hitch; let go on the way out. /xmap warm: off too
local hold = { step = 6, frame = nil, tex = {}, files = {}, next = 1 }
local function HoldStep(self)
	local last = math.min(#hold.files, hold.next + hold.step - 1)
	for i = hold.next, last do
		local t = hold.tex[i]
		if not t then
			t = self:CreateTexture(nil, "BACKGROUND")
			t:SetAllPoints(self)
			t:SetAlpha(0.01)
			t:SetBlendMode("ADD")
			t:SetVertexColor(0, 0, 0)
			hold.tex[i] = t
		end
		t:SetTexture(hold.files[i])
		t:Show()
	end
	hold.next = last + 1
	if hold.next > #hold.files then self:SetScript("OnUpdate", nil) end
end
function mod.HoldDungeonHere()
	local files = {}
	local inst = mod.db.keepWarm ~= false and MapsOn() and InstanceHere()
	local floors = inst and not DungeonMap(inst) and FloorsOf(inst)
	for _, f in ipairs(floors or {}) do
		for _, file in ipairs(f.tiles or {}) do files[#files + 1] = file end
	end
	if #files == 0 and not hold.frame then return end
	if not hold.frame then
		hold.frame = CreateFrame("Frame")
		hold.frame:SetFrameStrata("BACKGROUND")
		hold.frame:SetSize(1, 1)
		hold.frame:SetPoint("BOTTOMLEFT", 0, 0)
	end
	for i = #files + 1, #hold.tex do hold.tex[i]:SetTexture(nil) hold.tex[i]:Hide() end
	hold.files, hold.next = files, 1
	if #files == 0 then
		hold.frame:SetScript("OnUpdate", nil)
		hold.frame:Hide()
		return
	end
	hold.frame:Show()
	hold.frame:SetScript("OnUpdate", HoldStep)
end

function mod:SetupDungeons(worldMap)
	map, sc = worldMap, worldMap.ScrollContainer
	-- (the map before this one: the event comes before Blizzard resets the view, so ReturnView knows it)
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("MapCanvas.MapSet", function(_, mapID)
			if sc.mapID == mapID and mapID ~= shownMap then lastMap, shownMap = shownMap, mapID end
		end, mod)
	end
	hooksecurefunc(map, "OnMapChanged", function()
		-- (the stitched map's own switch underneath, a moment after the view stopped: it stays; it closed
		-- a dungeon's map clicked just after zooming in)
		if not (S.Switching and S.Switching()) then
			if chooser then chooser:Hide() end
			if view and view:IsShown() then view:Hide() end   -- (another map put up: the quest log, the dropdown)
		end
		RefreshCard()
	end)
	-- the quest log opened or closed over a dungeon's map: the side panel into it (its tab picked) or out
	local function Redock(pick)
		if not (view and view:IsShown()) then return end
		if pick then
			-- (opened from one of the tabs: that one, kept; else the tab last picked)
			view.dockTab = view.wantTab or view.dockTab or "quests"
		end
		Dock()
		FillSide()
	end
	if map.QuestLog then
		map.QuestLog:HookScript("OnShow", function() Redock(true) end)
		map.QuestLog:HookScript("OnHide", function() Redock(false) end)
	end
	for _, method in ipairs({ "Maximize", "Minimize" }) do
		if map[method] then hooksecurefunc(map, method, function() C_Timer.After(0, function() Redock(false) end) end) end
	end
	map:HookScript("OnShow", RefreshCard)
	-- the map opened inside a dungeon the client has no map of (WoW Forever: none of them): its own
	-- map, as its entrance would open it, not the world with no one on it
	map:HookScript("OnShow", function()
		local shiftOpen = IsShiftKeyDown and IsShiftKeyDown() or false
		-- (shown again a moment after it was hidden: another addon laying the window out again with a
		-- hide and a show (ClassicUI Forever's World map does), not the map opened: it stays as it was,
		-- the dungeon's view back if it was up, the world if you'd gone back to it, never forced back in)
		if hiddenAt and GetTime() - hiddenAt < 0.25 then
			local was = hiddenWith
			hiddenAt, hiddenWith = nil, nil
			if was and not shiftOpen and MapsOn() and not (view and view:IsShown()) then
				OpenView(was[1], was[2] and { u = was[2], v = was[3] } or nil)
				if was[4] and was[4] ~= view.floor then ShowFloor(was[4], true) end
			end
			return
		end
		if shiftOpen then
			if view and view:IsShown() then view:Hide() end
			-- Shift+M inside an instance opens straight to the exterior World Map.
			if Safe.Call(IsInInstance) then
				C_Timer.After(0, function()
					if not map:IsShown() then return end
					if view and view:IsShown() then view:Hide() end
					if not mod.IsStitched() and not PadView() and not (mod.PadWaits and mod.PadWaits()) then
						local u, v, zoom = mod.InstanceEntranceView and mod.InstanceEntranceView()
						local last = mod.outsideInstanceView
						if not u and last then u, v = last[1], last[2] end
						local chain = u and S.ChainAt(u, v)
						local zone = chain and chain[#chain]
						if zone then
							S.XiusMaps(zone)
							if mod.IsStitched() then mod.ShowNow(u, v, zoom or math.max(mod.FitZoom(zone) * 2, 6)) end
						elseif map.NavigateToParentMap then
							map:NavigateToParentMap()
						end
					end
				end)
			end
			return
		end
		C_Timer.After(0, function()
			if not map:IsShown() or (view and view:IsShown()) then return end
			-- on a map off the stitched world (Zephras Isle): its own map, as its airship opens it, not
			-- the world with no one on it
			local here = Safe.Call(C_Map.GetBestMapForUnit, "player")
			for _ = 1, 8 do
				local info = here and C_Map.GetMapInfo(here)
				if not info then break end
				for _, awayID in pairs(S.AWAY_MAP or {}) do
					if here == awayID then
						if map:GetMapID() ~= awayID then mod.OpenAwayMap(awayID) end
						return
					end
				end
				here = info.parentMapID
			end
			local inst, record = InstanceHere()
			if not inst or not MapsOn() or mod.db.dungeonInside == false then return end   -- (Dungeon maps inside dungeons)
			-- (Dungeon Journal shows its own map of the dungeon you're in, its bosses on it: Xius Maps' isn't put
			-- over it as the map opens there, #302. An entrance clicked on the world map still opens Xius Maps')
			local sharedInstance = ns.Client == "Forever" and WING_LFG[inst[1]] ~= nil
			if NeedRollMap() or mod.DungeonJournalHandlesMap(inst, record, sharedInstance) then return end   -- (NeedRoll's own map: #267)
			if ns.Client == "Forever" then
				OpenView(inst, nil)
				return
			end
			local id = DungeonMap(inst)
			if not id then OpenView(inst, nil) elseif map:GetMapID() ~= id then S.XiusMaps(id) end
		end)
	end)
	map:HookScript("OnHide", function()
		hiddenAt, hiddenWith = GetTime(), view and view:IsShown() and { view.inst, view.fromU, view.fromV, view.floor } or nil
		returnTo, shownMap, lastMap, portalCard = nil, nil, nil, nil
		if chooser then chooser:Hide() end
		if view then view:Hide() end
		RefreshCard()                               -- (the map's gone: the card too, and other addons told)
	end)
	-- the wheel past all the way out on a dungeon's map: back to the world
	sc:HookScript("OnMouseWheel", function(_, delta)
		if delta < 0 and not mod.IsStitched() and IsDungeonMap(map:GetMapID()) and sc:IsAtMinZoom() and not sc:IsZoomingOut() then Back() end
	end)
	-- (a resize: the card's height once the drag's frame is done, not on every size change in it)
	local sizing = false
	sc:HookScript("OnSizeChanged", function()
		if sizing or not (card and card:IsShown()) then return end
		sizing = true
		C_Timer.After(0, function() sizing = false RefreshCard() end)
	end)
	local events = {}
	ns.RegisterEvent(events, "PLAYER_LEVEL_UP", function()
		C_Timer.After(0, function() Recolour() RefreshCard() end)   -- (UnitLevel catches up after the event)
	end)
	-- (into a dungeon or out: its floors held, or let go; a moment after the loading screen)
	local function Rehold() C_Timer.After(2, function() mod.HoldDungeonHere() NoteEntered() NoteDungeonMap() end) end
	ns.RegisterEvent(events, "PLAYER_ENTERING_WORLD", Rehold)
	ns.RegisterEvent(events, "ZONE_CHANGED_NEW_AREA", Rehold)
	Rehold()                                      -- (set up already inside one)
	ns.RegisterEvent(events, "QUEST_TURNED_IN", function() if card and card:IsShown() then C_Timer.After(0.5, RefreshCard) end end)
	if mod.SetupDungeonRoutes then mod:SetupDungeonRoutes(worldMap) end
end
