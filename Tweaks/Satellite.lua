--------------------------------------------------------------------------------
-- XiusMaps Tweaks: Satellite view (true-colour minimap terrain overlay).
-- Controlled via XiusCore -> Maps -> World Map settings (ns.Tweaks.SetSatellite).
--------------------------------------------------------------------------------
local _, ns = ...

local SAT = ns.Media.tweaks .. "Satellite\\"
local MINI_DESAT = 0.35

local db
local on = false
local restore = false
local hooked = false

local function Mod()
	return ns.GetModule and ns:GetModule("worldmap")
end

local function Layers()
	local S = ns.MapStitch
	return S and S.closeLayers
end

local function Record(tex, file)
	tex.xmSatFile = file
end

local function Watch(layer)
	if not layer or layer.xmSatWatched then return end
	layer.xmSatWatched = true
	for _, r in ipairs({ layer:GetRegions() }) do
		if r.SetTexture and not r.xmSatHooked then
			r.xmSatHooked = true
			r.xmSatFile = r:GetTexture()
			hooksecurefunc(r, "SetTexture", Record)
		end
	end
	local create = layer.CreateTexture
	layer.CreateTexture = function(self, ...)
		local tex = create(self, ...)
		if tex and not tex.xmSatHooked then
			tex.xmSatHooked = true
			hooksecurefunc(tex, "SetTexture", Record)
		end
		return tex
	end
end

local function LODName(file)
	if type(file) ~= "string" then return end
	return file:match("[Mm]ap[Mm]ini[Ll][Oo][Dd][\\/]([%d_]+)")
end

-- Zero-allocation region iterator for L.minimap (avoids creating `{}` per pan/zoom frame).
local function ForEachRegion(fn, ...)
	local n = select("#", ...)
	for i = 1, n do
		local r = select(i, ...)
		if r then fn(r) end
	end
end

local function ApplyTrueColourOne(r)
	if r.SetSnapToPixelGrid then r:SetSnapToPixelGrid(false) end
	if r.SetTexelSnappingBias then r:SetTexelSnappingBias(0) end
	if r.SetDesaturation then r:SetDesaturation(0) end
	if r.SetVertexColor then r:SetVertexColor(1, 1, 1) end
	local S = ns.MapStitch
	if S and S.softIn and S.softIn.list then S.softIn.list[r] = nil end
	if r.IsShown and r:IsShown() then
		local file = r.xmSatFile
		if type(file) == "number" and ns.satBlack and ns.satBlack[file] then
			r:SetAlpha(0)
		else
			r:SetAlpha(1)
			local name = LODName(file)
			if name and ns.satFixed and ns.satFixed[name] then
				r.xmSatOrig = file
				r:SetTexture(SAT .. name, nil, nil, "LINEAR")
			end
		end
	end
end

local function ApplyParchmentOne(r)
	if r.SetDesaturation then r:SetDesaturation(MINI_DESAT) end
	local file = r.xmSatFile
	if r.xmSatOrig and type(file) == "string" and file:find(SAT, 1, true) then
		r:SetTexture(r.xmSatOrig, nil, nil, "LINEAR")
	end
	r.xmSatOrig = nil
end

local function TrueColour()
	local L = Layers()
	if not L then return end
	if L.minimap then
		ForEachRegion(ApplyTrueColourOne, L.minimap:GetRegions())
	end
	if L.grain then L.grain:SetAlpha(0) end
	local mod = Mod()
	if mod and mod.OnDetailTilesRefreshed then mod.OnDetailTilesRefreshed() end
end

local function Parchment()
	local L = Layers()
	if not L then return end
	if L.minimap then
		ForEachRegion(ApplyParchmentOne, L.minimap:GetRegions())
	end
	if L.grain then L.grain:SetAlpha(1) end
end

local function HookView()
	local S, mod = ns.MapStitch, Mod()
	if hooked or not (S and S.SetView and mod) then return end
	hooked = true
	local original = S.SetView
	S.SetView = function(...)
		local L = S.closeLayers
		if L and L.minimap and not L.minimap.xmSatWatched then Watch(L.minimap) end
		local d = mod.db
		if not d then return original(...) end
		if restore then
			restore = false
			Parchment()
			local was = d.minimap
			d.minimap = false
			pcall(original, ...)
			d.minimap = was
		end
		if not on then
			local was = d.minimap
			d.minimap = false
			local ok, err = pcall(original, ...)
			d.minimap = was
			if not ok then geterrorhandler()(err) end
			return
		end
		local m, mix, deep, from = d.minimap, d.minimapMix, d.minimapDeep, d.minimapFrom
		d.minimap, d.minimapMix, d.minimapDeep, d.minimapFrom = true, 1, 1, 1
		-- Satellite overrides the parchment wash: the world map's own terrain view (zone art, its tint and
		-- desaturation, softening and gap fills all put away under the imagery, from the whole world in) for
		-- as long as it is on; the player's own Terrain view settings come back as it goes off
		local tv, ta = d.terrainView, d.terrainAll
		if ns.MapMinimapLOD then d.terrainView, d.terrainAll = true, true end
		local ok, err = pcall(original, ...)
		d.terrainView, d.terrainAll = tv, ta
		d.minimap, d.minimapMix, d.minimapDeep, d.minimapFrom = m, mix, deep, from
		TrueColour()
		if not ok then geterrorhandler()(err) end
	end
end

local function Redraw()
	local mod = Mod()
	if mod and mod.SyncDetailTileSuppression then mod.SyncDetailTileSuppression() end
	if mod and mod.RefreshView then mod.RefreshView() end
	if ns.Flight and ns.Flight.RefreshParchmentMode then pcall(ns.Flight.RefreshParchmentMode) end
end

ns.Tweaks.IsSatelliteOn = function()
	return on and true or false
end

ns.Tweaks.SetSatellite = function(value)
	value = value and true or false
	if value == on then return end
	on = value
	if db then db.satellite = on end
	if not on then restore = true end
	Redraw()
end

ns.Tweaks.InitSatellite = function()
	db = ns.db.tweaks
	on = db.satellite and true or false
	HookView()
	if on then Redraw() end
end
