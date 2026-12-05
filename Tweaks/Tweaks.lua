--------------------------------------------------------------------------------
-- XiusMaps Tweaks: Unified parchment-at-all-zooms aesthetic, live zone art,
-- performance mode, Blizzard full-screen size lock, keep-on-top strata guard,
-- and vendor hiding. Backed by XiusMapsDB.tweaks and exposed via ns.Tweaks.
--------------------------------------------------------------------------------
local _, ns = ...
local Safe = ns.Safe

local ALL_ZOOMS = 1000000
local db
local bakedMatch
local closeArt = false

local paint = { layers = {}, base = {}, shown = {}, busy = false, zoom = nil, scanAt = 0, hooked = false, done = false }
local pinLibs = {}
local pinsHidden = false

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local NAMES = {}
for name, rank in pairs(STRATA) do NAMES[rank] = name end

local SPARE = {
	SettingsPanel = true, InterfaceOptionsFrame = true, VideoOptionsFrame = true,
	AudioOptionsFrame = true, GameMenuFrame = true, GeneralDockManager = true,
	ChatFrameMenuButton = true, ChatFrameChannelButton = true, QuickJoinToastButton = true,
	ChatAlertFrame = true, ChatFrameToggleVoiceDeafenButton = true, ChatFrameToggleVoiceMuteButton = true,
	XiusCoreSettingsFrame = true,
}

local keep = {}
local guarding = false
local rareFrame
local rareRaised = {}
local rareHooked = {}
local rareBusy = false
local lowered = {}
local initialized = false

local function Mod()
	return ns.GetModule and ns:GetModule("worldmap")
end

local function Built()
	local S = ns.MapStitch
	return S and S.IsBuilt and S.IsBuilt() or false
end

local function ApplyAllZooms()
	if Built() then return end
	ns.ClientMaps = ns.ClientMaps or {}
	ns.ClientMaps.detailDensity = ALL_ZOOMS
end

local function PaintedOn()
	return db and not db.zoneArtAllZooms
end

local function Smooth(zoom, from, to)
	local t = math.max(0, math.min(1, (zoom - from) / (to - from)))
	return t * t * (3 - 2 * t)
end

local function DetailFade()
	local zoom = paint.zoom
	if type(zoom) ~= "number" then return 1, 0 end
	local cm = ns.ClientMaps
	local fade = cm and cm.detailFade or { 3, 4.5 }
	return Smooth(zoom, fade[1], fade[2]), 0
end

local function PaintFactor(kind)
	local f, hint = DetailFade()
	if kind == "core" then return math.max(0, (f - hint) / (1 - hint)) end
	if kind == "baked" then return 1 - (1 - f) ^ 2 end
	return f
end

local function PaintApply(frame)
	local kind = paint.layers[frame]
	if not kind then return end
	if (frame.IsForbidden and frame:IsForbidden()) or (InCombatLockdown() and frame.IsProtected and frame:IsProtected()) then return end
	local a, shown = paint.base[frame] or 1, paint.shown[frame]
	if shown == nil then shown = true end
	if PaintedOn() then
		a = a * PaintFactor(kind)
		shown = shown and a > 0.003
	elseif kind == "tiles" then
		-- parchment at every zoom: the explored overlays still show at every zoom, but the zones' blank
		-- parchment base (a milky veil over the painted continent) only comes in as you zoom in
		a = a * PaintFactor(kind)
		shown = shown and a > 0.003
	end
	paint.busy = true
	if frame:GetAlpha() ~= a then frame:SetAlpha(a) end
	if frame:IsShown() ~= shown then frame:SetShown(shown) end
	paint.busy = false
end

local function PaintWatch(frame, kind)
	if paint.layers[frame] then return end
	paint.layers[frame] = kind
	paint.base[frame] = frame.omFade or frame:GetAlpha()
	paint.shown[frame] = frame:IsShown()
	hooksecurefunc(frame, "SetAlpha", function(self, a)
		if paint.busy then return end
		paint.base[self] = a
		PaintApply(self)
	end)
	hooksecurefunc(frame, "SetShown", function(self, v)
		if paint.busy then return end
		paint.shown[self] = v and true or false
		PaintApply(self)
	end)
	hooksecurefunc(frame, "Show", function(self)
		if paint.busy then return end
		paint.shown[self] = true
		PaintApply(self)
	end)
	hooksecurefunc(frame, "Hide", function(self)
		if paint.busy then return end
		paint.shown[self] = false
		PaintApply(self)
	end)
end

local function PaintScan()
	local S = ns.MapStitch
	local root = S and S.Root and S.Root()
	local top = S and S.artTop
	if not (root and top) then return end
	if S.fillRoot and S.fillRoot:GetParent() then PaintWatch(S.fillRoot:GetParent(), "tiles") end
	local core = 0
	for _, c in ipairs({ root:GetChildren() }) do
		local level = c:GetFrameLevel()
		if level == top - 16 and not c:GetName() then
			PaintWatch(c, "overlay")
		elseif level == top - 15 then
			core = core + 1
			if core == 1 then PaintWatch(c, "core") elseif core == 2 then PaintWatch(c, "baked") end
		end
	end
	paint.done = core >= 2
end

local function PaintRefresh()
	if not paint.done and GetTime() - paint.scanAt > 1 then
		paint.scanAt = GetTime()
		pcall(PaintScan)
	end
	for frame in pairs(paint.layers) do PaintApply(frame) end
end

local function HookPaint()
	local S = ns.MapStitch
	if paint.hooked or not (S and S.SetZoom) then return end
	paint.hooked = true
	local original = S.SetZoom
	S.SetZoom = function(zoom, ...)
		paint.zoom = zoom
		local a, b, c = original(zoom, ...)
		pcall(PaintRefresh)
		return a, b, c
	end
end

local function ApplyArt(redraw)
	local art = ns.MapZoneArt
	if not art then return end
	if bakedMatch == nil then bakedMatch = art.colorMatch end
	local live = (db.liveZoneArt and not db.performance) or (db.performance and closeArt)
	art.colorMatch = live and -1 or bakedMatch
	if not redraw then return end
	local mod, S = Mod(), ns.MapStitch
	if mod and mod.enabled and mod.db and S and S.ApplyGrade and Built() then
		local unexplored = mod.Unexplored and mod.Unexplored() or mod.db.unexplored
		S.ApplyGrade(mod.db.colorMatch, mod.db.desaturate, unexplored)
	end
end

local function Stretch()
	local S = ns.MapStitch
	local art = ns.MapZoneArt
	local root = S and S.Root and S.Root()
	if not (root and art and type(art.px) == "number" and art.px > 0) then return end
	local _, ph = GetPhysicalScreenSize()
	local es = Safe.EffectiveScale(root)
	return es * (Safe.Number(ph, 768) or 768) / 768 / art.px
end

local function CheckArt()
	if not db then return end
	local want = false
	if db.performance then
		local r = Stretch()
		if not r then return end
		want = r >= (closeArt and 0.75 or 0.9)
	end
	if want ~= closeArt then
		closeArt = want
		ApplyArt(true)
	end
end

local function ApplyWidth(force)
	local mod = Mod()
	if not (mod and mod.db) then return end
	if db.keepBlizzardSize then
		mod.db.fullWidth = false
	elseif force then
		mod.db.fullWidth = true
	end
	local map = _G.WorldMapFrame
	if map and map:IsShown() and map.IsMaximized and map:IsMaximized() and map.UpdateMaximizedSize and not InCombatLockdown() then
		map:UpdateMaximizedSize()
	end
end

local function ApplyVendors()
	if not db.hideVendors then return end
	local mod = Mod()
	local folk = mod and mod.db and mod.db.townsfolk
	if type(folk) ~= "table" or not folk.vendor then return end
	folk.vendor = false
	if mod.RefreshTownsfolk then pcall(mod.RefreshTownsfolk, mod) end
end

local function ZoomNow()
	local api = ns.API
	if not api or not api.GetView then return end
	local _, _, zoom = api.GetView()
	return zoom
end

local function WantPinsHidden()
	if not db or not db.performance then return false end
	local zoom = ZoomNow()
	return zoom ~= nil and zoom < (db.pinZoom or 8)
end

local function RefreshPins()
	local map = _G.WorldMapFrame
	if not map or not map:IsShown() then return end
	for provider in pairs(pinLibs) do
		if provider.GetMap and provider:GetMap() and provider.RefreshAllData then provider:RefreshAllData() end
	end
end

local function WrapProvider(provider)
	if not provider or pinLibs[provider] then return end
	local refresh, handle = provider.RefreshAllData, provider.HandlePin
	if type(refresh) ~= "function" then return end
	pinLibs[provider] = true
	provider.RefreshAllData = function(self, ...)
		if pinsHidden then
			if self.RemoveAllData then self:RemoveAllData() end
			return
		end
		return refresh(self, ...)
	end
	if type(handle) == "function" then
		provider.HandlePin = function(self, icon, data, ...)
			if pinsHidden then return end
			return handle(self, icon, data, ...)
		end
	end
end

local function FindPinLibs()
	if not LibStub or not LibStub.IterateLibraries then return end
	for name, lib in LibStub:IterateLibraries() do
		if type(name) == "string" and type(lib) == "table" and (name:match("^HereBeDragons.*%-Pins%-2%.0$") or name == "HereBeDragons-Pins-ZGV") then
			WrapProvider(lib.worldmapProvider)
		end
	end
end

local function CheckPins()
	local want = WantPinsHidden()
	if want == pinsHidden then return end
	pinsHidden = want
	RefreshPins()
end

local function QuestLog(map)
	local log = map and map.QuestLog or _G.QuestMapFrame
	if type(log) == "table" and log.GetFrameStrata and log.SetFrameStrata and log.GetFrameLevel and log.SetFrameLevel then return log end
end

local function Layer(f)
	if type(f) == "table" and f.GetFrameStrata and f.SetFrameStrata and f.GetFrameLevel then return f end
end

local function Layers(map)
	local list, exact = {}, {}
	local function add(f, snug)
		f = Layer(f)
		if f and f ~= map then
			list[#list + 1] = f
			if snug then exact[f] = true end
		end
	end
	add(map.backdrop, true)
	add(map.omBackdrop, true)
	add(map.BlackoutFrame)
	local border = map.BorderFrame
	if type(border) == "table" then add(border.backdrop) add(border.omBackdrop) end
	local mini = map.MiniBorderFrame
	if type(mini) == "table" then add(mini.backdrop) add(mini.omBackdrop) end
	return list, exact
end

local function IsProtectedOrForbidden(frame)
	if type(frame) ~= "table" then return true end
	if frame.IsForbidden then
		local ok, forb = pcall(frame.IsForbidden, frame)
		if not ok or forb then return true end
	end
	if frame.IsProtected then
		local ok, prot = pcall(frame.IsProtected, frame)
		if not ok or prot then return true end
	end
	local name = frame.GetName and frame:GetName()
	if type(name) == "string" then
		if name == "TargetFrame" or name == "PlayerFrame" or name == "FocusFrame"
			or name == "PartyFrame" or name == "CompactRaidFrameContainer"
			or name == "CompactPartyFrame" or name == "MainMenuBar"
			or name == "OverrideActionBar" or name == "PetActionBar"
			or name == "StanceBar" or name == "StatusTrackingBarManager"
			or name:find("^PartyMemberFrame") or name:find("^MultiBar")
			or name:find("^ActionBar") or name:find("^CompactRaid") then
			return true
		end
	end
	return false
end

local function Settable(frame)
	if InCombatLockdown() then return false end
	return not IsProtectedOrForbidden(frame)
end

local function PutStrata(frame, rank)
	local name = NAMES[rank]
	if not name or frame:GetFrameStrata() == name or not Settable(frame) then return end
	frame:SetFrameStrata(name)
end

local function GuardLog()
	local map = _G.WorldMapFrame
	if not map or not map.GetFrameStrata then return end
	local log = QuestLog(map)
	if not log then return end
	local mapRank = STRATA[map:GetFrameStrata()]
	if not mapRank then return end
	local layers, exact = Layers(map)
	for _, f in ipairs(layers) do
		local rank = STRATA[f:GetFrameStrata()]
		if rank and (rank > mapRank or (exact[f] and rank ~= mapRank)) then PutStrata(f, mapRank) end
	end
	PutStrata(log, math.min(math.max(mapRank, STRATA.HIGH), STRATA.FULLSCREEN_DIALOG))
	local strata = log:GetFrameStrata()
	local need = 0
	for _, f in ipairs(layers) do
		if f:GetFrameStrata() == strata and f:IsShown() then need = math.max(need, f:GetFrameLevel() + 1) end
	end
	if need > log:GetFrameLevel() and Settable(log) then log:SetFrameLevel(math.min(need, 10000)) end
end

local function KeepOwn()
	local map = _G.WorldMapFrame
	if not map or not map.GetChildren then return end
	for _, c in ipairs({ map:GetChildren() }) do
		if keep[c] == nil then
			local rank = c.GetFrameStrata and STRATA[c:GetFrameStrata()]
			keep[c] = rank and rank >= STRATA.DIALOG and rank or false
		end
		local want = keep[c]
		local rank = want and STRATA[c:GetFrameStrata()]
		if rank and rank < want and Settable(c) then
			local level = c:GetFrameLevel()
			c:SetFrameStrata(NAMES[want])
			if c:GetFrameLevel() ~= level then c:SetFrameLevel(level) end
		end
	end
end

local function Guard()
	if guarding then return end
	guarding = true
	pcall(GuardLog)
	pcall(KeepOwn)
	guarding = false
end

local function RareFrame(map)
	if rareFrame then return rareFrame end
	local player = rawget(_G, "RSPlayerPin")
	if type(player) == "table" and player.GetParent and player:GetParent() then
		rareFrame = player:GetParent()
		return rareFrame
	end
	local mixin = rawget(_G, "RSPinMixin")
	local get = type(mixin) == "table" and mixin.GetMap
	local sc = map.ScrollContainer
	local canvas = sc and sc.Child
	if not (get and canvas and canvas.GetChildren) then return end
	for _, f in ipairs({ canvas:GetChildren() }) do
		if not f:GetName() then
			for _, c in ipairs({ f:GetChildren() }) do
				if c.GetMap == get then
					rareFrame = f
					return f
				end
			end
		end
	end
end

local function RaiseOne(c, want, rank)
	if InCombatLockdown() or IsProtectedOrForbidden(c) then return end
	local cur = c:GetFrameStrata()
	local r = STRATA[cur]
	if not r or r >= rank then return end
	if rareRaised[c] == nil then rareRaised[c] = cur end
	local level = c:GetFrameLevel()
	rareBusy = true
	c:SetFrameStrata(want)
	if c:GetFrameLevel() ~= level then c:SetFrameLevel(level) end
	rareBusy = false
end

local function RareStrataSet(c)
	if rareBusy or InCombatLockdown() or not db or not db.onTop then return end
	local map = _G.WorldMapFrame
	if not map or not map:IsShown() then return end
	local want = map:GetFrameStrata()
	local rank = STRATA[want]
	if rank then
		rareRaised[c] = nil
		pcall(RaiseOne, c, want, rank)
	end
end

local function RaiseRare(map)
	if InCombatLockdown() then return end
	local f = RareFrame(map)
	if not f then return end
	local want = map:GetFrameStrata()
	local rank = STRATA[want]
	if not rank then return end
	for _, c in ipairs({ f:GetChildren() }) do
		if not IsProtectedOrForbidden(c) then
			if not rareHooked[c] and c.SetFrameStrata then
				rareHooked[c] = true
				hooksecurefunc(c, "SetFrameStrata", RareStrataSet)
			end
			RaiseOne(c, want, rank)
		end
	end
end

local function LowerRare()
	if InCombatLockdown() then return end
	rareBusy = true
	for c, strata in pairs(rareRaised) do
		if not IsProtectedOrForbidden(c) then
			local level = c:GetFrameLevel()
			c:SetFrameStrata(strata)
			if c:GetFrameLevel() ~= level then c:SetFrameLevel(level) end
		end
	end
	rareBusy = false
	wipe(rareRaised)
end

local function Blizzard(f)
	local name = f.GetName and f:GetName()
	if type(name) ~= "string" or SPARE[name] or name:find("^ChatFrame") or name:find("^StaticPopup") then return false end
	if rawget(_G, name) ~= f then return false end
	return issecurevariable(name) and true or false
end

local function Overlaps(a, b)
	local al, ab, aw, ah = Safe.Rect(a)
	local bl, bb, bw, bh = Safe.Rect(b)
	if not (al and ab and aw and ah and bl and bb and bw and bh) then return false end
	local as, bs = Safe.EffectiveScale(a), Safe.EffectiveScale(b)
	al, ab, aw, ah = al * as, ab * as, aw * as, ah * as
	bl, bb, bw, bh = bl * bs, bb * bs, bw * bs, bh * bs
	return al < bl + bw and bl < al + aw and ab < bb + bh and bb < ab + ah
end

local function Under(f, map, mapRank, level)
	if f == map or lowered[f] or IsProtectedOrForbidden(f) or not f:IsShown() or not f.GetFrameStrata then return end
	local rank = STRATA[f:GetFrameStrata()]
	if not rank or rank >= STRATA.DIALOG then return end
	if rank < mapRank or (rank == mapRank and f:GetFrameLevel() <= level) then return end
	if not Blizzard(f) or not Overlaps(f, map) then return end
	lowered[f] = { f:GetFrameStrata(), f:GetFrameLevel() }
	f:SetFrameStrata(NAMES[mapRank - 1])
end

local function Lift()
	local map = _G.WorldMapFrame
	if not map or not db or not db.onTop or not map:IsShown() or InCombatLockdown() then return Guard() end
	local mapRank = STRATA[map:GetFrameStrata()]
	if mapRank and mapRank > STRATA.BACKGROUND and UIParent then
		local level = map:GetFrameLevel()
		for _, f in ipairs({ UIParent:GetChildren() }) do pcall(Under, f, map, mapRank, level) end
	end
	pcall(RaiseRare, map)
	Guard()
end

local function Lower()
	if InCombatLockdown() then return end
	for f, was in pairs(lowered) do
		if not IsProtectedOrForbidden(f) then
			pcall(f.SetFrameStrata, f, was[1])
			if f:GetFrameLevel() ~= was[2] then pcall(f.SetFrameLevel, f, was[2]) end
		end
		lowered[f] = nil
	end
	pcall(LowerRare)
	Guard()
end

-- Public ns.Tweaks API
ns.Tweaks.PaintedOn = function() return PaintedOn() and true or false end

ns.Tweaks.SetPainted = function(value)
	if not db then return end
	db.zoneArtAllZooms = not (value and true or false)
	paint.done = false
	paint.scanAt = 0
	pcall(PaintRefresh)
	if ns.Flight and ns.Flight.RefreshParchmentMode then
		pcall(ns.Flight.RefreshParchmentMode)
	end
end

ns.Tweaks.ApplyAll = function(forceWidth)
	if not db then return end
	ApplyAllZooms()
	ApplyArt(true)
	ApplyWidth(forceWidth)
	ApplyVendors()
	CheckPins()
	if db.onTop then Lift() else Lower() end
	pcall(PaintRefresh)
end

ns.Tweaks.Init = function()
	if initialized then return end
	initialized = true
	db = ns.db.tweaks
	ApplyAllZooms()
	HookPaint()
	ApplyArt(false)
	ApplyWidth(false)
	ApplyVendors()
	FindPinLibs()
	CheckPins()

	local map = _G.WorldMapFrame
	if map then
		map:HookScript("OnShow", function()
			ApplyWidth(false)
			ApplyVendors()
			FindPinLibs()
			CheckPins()
			CheckArt()
			Lift()
		end)
		map:HookScript("OnHide", Lower)
	end

	local api = ns.API
	if api and api.RegisterCallback then
		api.RegisterCallback("XiusMaps_Tweaks", "XiusMaps_ViewChanged", function()
			CheckPins()
			CheckArt()
		end)
		api.RegisterCallback("XiusMaps_Tweaks", "XiusMaps_StitchedChanged", function()
			paint.done = false
			paint.scanAt = 0
			pcall(PaintRefresh)
			CheckArt()
		end)
	end

	ns.RegisterEvent("TweaksCore", "PLAYER_REGEN_ENABLED", function()
		if map and map:IsShown() then Lift() else Lower() end
	end)

	if ns.Tweaks.InitSatellite then pcall(ns.Tweaks.InitSatellite) end
	if ns.Tweaks.InitGather then pcall(ns.Tweaks.InitGather) end
	if ns.Tweaks.InitQuestGuard then pcall(ns.Tweaks.InitQuestGuard) end
	if ns.Tweaks.InitSpiritHealers then pcall(ns.Tweaks.InitSpiritHealers) end
	if ns.Tweaks.InitMapOpen then pcall(ns.Tweaks.InitMapOpen) end
	if ns.Tweaks.InitFlightPins then pcall(ns.Tweaks.InitFlightPins) end
	if ns.Tweaks.InitStrayIcons then pcall(ns.Tweaks.InitStrayIcons) end
end

-- Apply detailDensity before Stitch builds
ApplyAllZooms()
