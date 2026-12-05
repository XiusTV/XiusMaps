--------------------------------------------------------------------------------
-- XiusMaps Tweaks: Gathering nodes on World Map and Minimap (Herbalism & Mining).
-- Routes profession skill ranks through XiusCore's shared ProfessionCache service
-- and uses 16001 secret-safe geometry/coordinate guards via ns.Safe.
--------------------------------------------------------------------------------
local _, ns = ...
local Safe = ns.Safe

local K = {
	TEMPLATE = "XiusMapsNodePinTemplate",
	RING = ns.Media.tweaks .. "NodeRing",
	HERB = 182,
	MINE = 186,
	ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3,
	MAX_ICONS = 1,
	MAX_MAP_PINS = 3000,
	FADE_PX = 24,
	FADE_ALPHA = 0.2,
	STITCH_CHUNK = 150,
	DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz",
	EXTRA_AREAS = { [1430] = 41, [1450] = 493, [1457] = 1657, [1458] = 1497 },
	OUTDOOR = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 },
	INDOOR = { [0] = 300, 240, 180, 120, 80, 50 },
}

local db
local ranks = {}
local decoded = {}
local byObject, byItem
local areaByKey
local iconCache = {}
local provider
local stitchSet, stitchKey, stitchJob, StitchStep
local omHooked = false
local mm = { pins = {}, used = 0 }
local cand = { pts = {}, n = 0 }
local candAt = {}
local last = {}
local initialized = false

local function Nodes() return ns.gatherNodes or {} end
local function On() return db and db.gather end
local function Learned() return (db and db.gatherLearned) or {} end

local function Decode(p)
	local t = decoded[p]
	if t then return t end
	t = {}
	for i = 1, #p - 3, 4 do
		local x, y = tonumber(p:sub(i, i + 1), 36), tonumber(p:sub(i + 2, i + 3), 36)
		if x and y then
			t[#t + 1] = x / 1000
			t[#t + 1] = y / 1000
		end
	end
	decoded[p] = t
	return t
end

local function Two(v)
	local n = math.max(0, math.min(1000, math.floor(v * 1000 + 0.5)))
	local hi, lo = math.floor(n / 36), n % 36
	return K.DIGITS:sub(hi + 1, hi + 1) .. K.DIGITS:sub(lo + 1, lo + 1)
end
local function Encode(x, y) return Two(x) .. Two(y) end

local function ObjectIndex()
	if byObject then return byObject, byItem end
	byObject, byItem = {}, {}
	for _, list in pairs(Nodes()) do
		for _, e in ipairs(list) do
			for _, o in ipairs(e.o or {}) do byObject[o] = byObject[o] or e end
			if e.it then byItem[e.it] = byItem[e.it] or e end
		end
	end
	for oid, it in pairs((db and db.gatherObjects) or {}) do byObject[oid] = byObject[oid] or byItem[it] end
	return byObject, byItem
end

local function ZoneEntries(area)
	local out = {}
	for _, e in ipairs(Nodes()[area] or {}) do out[#out + 1] = { e = e, p = e.p } end
	local idx = ObjectIndex()
	for oid, p in pairs(Learned()[area] or {}) do
		local e = idx[oid]
		if e and p ~= "" then out[#out + 1] = { e = e, p = p, learned = true } end
	end
	return out
end

-- Routed through XiusCore shared ProfessionCache (zero duplicate profession scans)
local function UpdateRanks()
	local found = {}
	-- ns.Svc.Professions is a function that returns the XiusCore service (or nil)
	local profSvc = ns.Svc and ns.Svc.Professions and ns.Svc.Professions()
	local snap = profSvc and profSvc.Get and profSvc.Get()
	if snap and snap.bySkillLine then
		local h = snap.bySkillLine[K.HERB]
		local m = snap.bySkillLine[K.MINE]
		if h and h.rank and h.rank > 0 then found[K.HERB] = h.rank end
		if m and m.rank and m.rank > 0 then found[K.MINE] = m.rank end
	end
	ranks = found
end

local function NameKey(s)
	s = tostring(s or ""):gsub("%s*%b()", ""):lower()
	return (s:gsub("[^%w]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function AreaForMap(mapID, mapName)
	if not mapID then return nil end
	local known = (ns.gatherAreas and ns.gatherAreas[mapID]) or K.EXTRA_AREAS[mapID]
	if known then return known end
	if not areaByKey then
		areaByKey = {}
		for a in pairs(Nodes()) do
			local n = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(a)
			local k = n and NameKey(n)
			if k and k ~= "" and not areaByKey[k] then areaByKey[k] = a end
		end
	end
	return mapName and areaByKey[NameKey(mapName)] or nil
end

local function State(e)
	if e.sl ~= K.HERB and e.sl ~= K.MINE then return nil end
	local rank = ranks[e.sl]
	if not rank and db.gatherOnlyKnown then return nil end
	if not rank then return "ok" end
	local need = e.l or 0
	if rank < need then
		if db.gatherHideLow then return nil end
		return "low"
	end
	if rank >= need + 100 then return "gray" end
	return "ok"
end

local function ItemIcon(id)
	if not id then return nil end
	local c = iconCache[id]
	if c then return c end
	local icon
	if C_Item and C_Item.GetItemIconByID then
		local ok, v = pcall(C_Item.GetItemIconByID, id)
		if ok and v and v ~= 134400 then icon = v end
	end
	if not icon and GetItemIcon then
		local ok, v = pcall(GetItemIcon, id)
		if ok and v and v ~= 134400 then icon = v end
	end
	if not icon and GetItemInfoInstant then
		local ok, _, _, _, _, v = pcall(GetItemInfoInstant, id)
		if ok and v and v ~= 134400 then icon = v end
	end
	if icon then iconCache[id] = icon end
	return icon
end

local function NodeIcon(e)
	local icon = ns.gatherIcons and ns.gatherIcons[e.n]
	if icon then return "Interface\\Icons\\" .. icon end
	return ItemIcon(e.it) or (e.sl == K.HERB and "Interface\\Icons\\INV_Misc_Flower_02" or "Interface\\Icons\\INV_Ore_Copper_01")
end

local function Paint(tex, e, state)
	tex:SetTexture(NodeIcon(e))
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	if tex.SetDesaturated then tex:SetDesaturated(false) end
	tex:SetVertexColor(1, 1, 1)
	tex:SetAlpha(state == "low" and 0.5 or 1)
end

local function PaintRing(tex, e, state)
	tex:SetTexture(K.RING)
	tex:SetTexCoord(0, 1, 0, 1)
	if tex.SetDesaturated then tex:SetDesaturated(false) end
	if e.sl == K.HERB then tex:SetVertexColor(0.3, 1, 0.3)
	else tex:SetVertexColor(1, 0.6, 0.2) end
	tex:SetAlpha(state == "low" and 0.5 or 1)
end

local function NodeLine(e)
	local rank = ranks[e.sl]
	local need = e.l or 0
	local r, g, b = 0.6, 0.6, 0.6
	if rank then
		if rank < need then r, g, b = 1, 0.3, 0.3
		elseif rank < need + 100 then r, g, b = 0.25, 0.75, 0.25 end
	end
	return (e.sl == K.HERB and "Herbalism " or "Mining ") .. need .. (rank and ("  (you: " .. rank .. ")") or ""), r, g, b
end

local function NodeTooltip(owner, stack, learned)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local first = stack[1]
	GameTooltip:AddLine(first.e.n or "?", 1, 0.82, 0)
	local text, r, g, b = NodeLine(first.e)
	GameTooltip:AddLine(text, r, g, b)
	if #stack > 1 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("This spot can also spawn:", 0.6, 0.8, 1)
		for i = 2, #stack do
			local e = stack[i].e
			local t2, r2, g2, b2 = NodeLine(e)
			GameTooltip:AddDoubleLine(tostring(e.n or "?"), t2, 1, 0.82, 0, r2, g2, b2)
		end
	end
	if learned then GameTooltip:AddLine("Recorded by you", 0.6, 0.8, 1) end
	GameTooltip:Show()
end

local function ByLevel(a, b)
	local la, lb = tonumber(a.e.l) or 0, tonumber(b.e.l) or 0
	if la ~= lb then return la > lb end
	return tostring(a.e.n or "") < tostring(b.e.n or "")
end

local function Spots(area)
	local spots, order = {}, {}
	for _, z in ipairs(ZoneEntries(area)) do
		local state = State(z.e)
		if state then
			local pts = Decode(z.p)
			for i = 1, #pts - 1, 2 do
				local key = pts[i] * 10000 + pts[i + 1]
				local s = spots[key]
				if not s then
					s = { x = pts[i], y = pts[i + 1], list = {}, names = {} }
					spots[key] = s
					order[#order + 1] = s
				end
				local name = tostring(z.e.n or "")
				if not s.names[name] then
					s.names[name] = true
					s.list[#s.list + 1] = { e = z.e, state = state }
				end
				if z.learned then s.learned = true end
			end
		end
	end
	for _, s in ipairs(order) do table.sort(s.list, ByLevel) end
	return order
end

local function StitchedAPI()
	local api = ns.API
	if type(api) ~= "table" or type(api.IsStitched) ~= "function" then return nil end
	local ok, on = pcall(api.IsStitched)
	return (ok and on) and api or nil
end

local function LiftPin(pin)
	local api = StitchedAPI()
	if not api or type(api.ArtTopLevel) ~= "function" or InCombatLockdown() then return end
	local ok, top = pcall(api.ArtTopLevel)
	if ok and type(top) == "number" and pin:GetFrameLevel() <= top then pin:SetFrameLevel(top + 1) end
end

XiusMapsNodePinMixin = (CreateFromMixins and MapCanvasPinMixin) and CreateFromMixins(MapCanvasPinMixin) or {}
local Pin = XiusMapsNodePinMixin
local baseApplyLevel = MapCanvasPinMixin and MapCanvasPinMixin.ApplyFrameLevel
function Pin:ApplyFrameLevel()
	if baseApplyLevel then baseApplyLevel(self) end
	LiftPin(self)
end
function Pin:OnLoad()
	if self.UseFrameLevelType then self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI") end
	if self.SetScalingLimits then self:SetScalingLimits(1, 1.0, 1.25) end
	self.icons = { self.Icon }
end
function Pin:OnAcquired(spot, x, y)
	self.spot, self.nx, self.ny, self.faded = spot, x, y, nil
	self:SetAlpha(1)
	local size = (db and db.gatherIconSize) or 12
	local n = math.min(#spot.list, K.MAX_ICONS)
	self:SetSize(size * n, size)
	for i = 1, n do
		local tex = self.icons[i]
		if not tex then
			tex = self:CreateTexture(nil, "ARTWORK")
			self.icons[i] = tex
		end
		tex:ClearAllPoints()
		tex:SetSize(size, size)
		tex:SetPoint("LEFT", self, "LEFT", (i - 1) * size, 0)
		Paint(tex, spot.list[i].e, spot.list[i].state)
		tex:Show()
	end
	for i = n + 1, #self.icons do self.icons[i]:Hide() end
	self:SetPosition(x, y)
	LiftPin(self)
end
function Pin:OnMouseEnter() NodeTooltip(self, self.spot.list, self.spot.learned) end
function Pin:OnMouseLeave() GameTooltip:Hide() end

local basePassthrough = MapCanvasPinMixin and MapCanvasPinMixin.CheckMouseButtonPassthrough
local pendingPass = setmetatable({}, { __mode = "k" })
function Pin:CheckMouseButtonPassthrough(...)
	if not basePassthrough then return end
	if InCombatLockdown() then
		pendingPass[self] = { n = select("#", ...), ... }
		return
	end
	pendingPass[self] = nil
	return basePassthrough(self, ...)
end
local function FlushPassthrough()
	if not basePassthrough or InCombatLockdown() then return end
	for pin, a in pairs(pendingPass) do
		pendingPass[pin] = nil
		pcall(basePassthrough, pin, unpack(a, 1, a.n))
	end
end

local function ZoneInfo(mapID)
	local info = mapID and C_Map.GetMapInfo(mapID)
	for _ = 1, 6 do
		if not info or info.mapType == K.ZONE_TYPE or not info.parentMapID or info.parentMapID == 0 then break end
		info = C_Map.GetMapInfo(info.parentMapID)
	end
	if info and info.mapType == K.ZONE_TYPE then return info end
end

local function ViewedZone(map)
	local host = map and map.GetMapID and map:GetMapID()
	local api = StitchedAPI()
	local zoneID = host
	if api and api.GetView and api.MapAt then
		local ok, u, v = pcall(api.GetView)
		if ok and type(u) == "number" then
			local ok2, at = pcall(api.MapAt, u, v)
			zoneID = ok2 and at or nil
		end
	end
	local info = ZoneInfo(zoneID)
	if not info then return nil end
	local area = AreaForMap(info.mapID, info.name)
	if not area then return nil end
	return area, info.mapID, host, api
end

local function Placer(zone, host, api)
	if not host or zone == host then return function(x, y) return x, y end end
	if not api then return function() return nil end end
	return function(x, y)
		local u, v = api.WorldFromMap(zone, x, y)
		if not u then return nil end
		return api.MapFromWorld(host, u, v)
	end
end

local function MakeProvider()
	if provider then return provider end
	provider = CreateFromMixins(MapCanvasDataProviderMixin)
	provider.pins = {}
	function provider:RemoveAllData()
		self:GetMap():RemoveAllPinsByTemplate(K.TEMPLATE)
		self.pins = {}
	end
	function provider:RefreshAllData()
		self:RemoveAllData()
		if not On() then return end
		if StitchedAPI() then return end
		local area, zone, host, api = ViewedZone(self:GetMap())
		self.shownKey = area and (zone .. ":" .. tostring(host)) or nil
		if not area then return end
		local place = Placer(zone, host, api)
		local n = 0
		for _, spot in ipairs(Spots(area)) do
			if n >= K.MAX_MAP_PINS then break end
			local x, y = place(spot.x, spot.y)
			if x and y then
				local pin = self:GetMap():AcquirePin(K.TEMPLATE, spot, x, y)
				if pin then self.pins[#self.pins + 1] = pin end
				n = n + 1
			end
		end
	end
	function provider:OnMapChanged() self:RefreshAllData() end
	return provider
end

-- The player's position on a map as two plain numbers, or nil: nothing while the game has no position
-- (instances, loading screens, unmapped areas) or hands back a secret value. (Safe.PlayerPos returns
-- mapID, x, y, so the x and y are the 2nd and 3rd values.)
local function PlayerXY(mapID)
	if not mapID then return nil end
	local _, x, y = Safe.PlayerPos(mapID)
	if type(x) ~= "number" or type(y) ~= "number" or Safe.IsSecret(x) or Safe.IsSecret(y) or not Safe.Finite(x, y) then
		return nil
	end
	return x, y
end

local function FadeNearPlayer()
	if not (provider and provider.pins and WorldMapFrame and WorldMapFrame:IsShown() and provider:GetMap()) then return end
	local map = provider:GetMap()
	local mapID = map.GetMapID and map:GetMapID()
	local px, py = nil, nil
	if mapID and db and db.gatherFadePlayer then
		px, py = PlayerXY(mapID)
	end
	local canvas = px and py and map.GetCanvas and map:GetCanvas()
	local l, b, w, h = nil, nil, nil, nil
	if canvas then l, b, w, h = Safe.Rect(canvas) end
	if not (l and w and w > 0) then
		for _, pin in ipairs(provider.pins) do
			if pin.faded then
				pin.faded = nil
				pin:SetAlpha(1)
			end
		end
		return
	end
	local cs = Safe.EffectiveScale(canvas)
	local sw, sh = w * cs, h * cs
	local r = K.FADE_PX * Safe.EffectiveScale(UIParent)
	local r2 = r * r
	for _, pin in ipairs(provider.pins) do
		local near = false
		if pin.nx then
			local dx, dy = (pin.nx - px) * sw, (pin.ny - py) * sh
			near = dx * dx + dy * dy < r2
		end
		if near ~= (pin.faded or false) then
			pin.faded = near
			pin:SetAlpha(near and K.FADE_ALPHA or 1)
		end
	end
end

local function MapOpen()
	return provider and provider.added and WorldMapFrame and WorldMapFrame:IsShown()
end

local stitchDriver = CreateFrame("Frame")
stitchDriver:Hide()
stitchDriver:SetScript("OnUpdate", function(self)
	local ok, err = pcall(StitchStep)
	if not ok then
		stitchJob = nil
		self:Hide()
		geterrorhandler()(err)
	end
end)

local function StitchSet()
	local S = ns.MapStitch
	if not (S and S.PinSet and S.AddPin and S.ClearPinSet) then return end
	if S.IsBuilt and not S.IsBuilt() then return end
	if not stitchSet then
		local ok, set = pcall(S.PinSet, "xm_gather", 1, 4)
		if not ok then return end
		stitchSet = set
	end
	return S, stitchSet
end

local function StitchPinEnter(self)
	if self.spot then NodeTooltip(self, self.spot.list, self.spot.learned) end
end

local function StylePin(pin, spot, size)
	local n = math.min(#spot.list, K.MAX_ICONS)
	pin.spot = spot
	pin:SetSize(size * n, size)
	pin.xmIcons = pin.xmIcons or { pin.Icon }
	for i = 1, n do
		local tex = pin.xmIcons[i]
		if not tex then
			tex = pin:CreateTexture(nil, "ARTWORK")
			pin.xmIcons[i] = tex
		end
		tex:ClearAllPoints()
		tex:SetSize(size, size)
		tex:SetPoint("LEFT", pin, "LEFT", (i - 1) * size, 0)
		Paint(tex, spot.list[i].e, spot.list[i].state)
		tex:Show()
	end
	for i = n + 1, #pin.xmIcons do pin.xmIcons[i]:Hide() end
	if pin.Highlight then
		pin.Highlight:ClearAllPoints()
		pin.Highlight:SetAllPoints(pin.Icon)
		pin.Highlight:SetTexture(pin.Icon:GetTexture())
		pin.Highlight:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	pin:SetScript("OnEnter", StitchPinEnter)
	pin:SetScript("OnLeave", GameTooltip_Hide)
end

local function RefreshStitched(force)
	local S, set = StitchSet()
	if not set then return end
	local api = StitchedAPI()
	if not On() or not api then
		if stitchKey ~= false then
			stitchJob = nil
			S.ClearPinSet(set)
			stitchKey = false
		end
		return
	end
	local zoneID
	local ok, u, v = pcall(api.GetView)
	if ok and type(u) == "number" then
		local ok2, at = pcall(api.MapAt, u, v)
		if ok2 then zoneID = at end
	end
	local info = ZoneInfo(zoneID)
	local area = info and AreaForMap(info.mapID, info.name)
	local key = area and info.mapID or 0
	if key == stitchKey and not force then return end
	stitchKey = key
	S.ClearPinSet(set)
	stitchJob = nil
	if area then
		stitchJob = { S = S, set = set, api = api, mapID = info.mapID, spots = Spots(area), i = 1, n = 0, size = db.gatherIconSize or 12 }
		stitchDriver:Show()
	end
	if S.SetPinSetOn then S.SetPinSetOn(set, true) end
end

function StitchStep()
	local job = stitchJob
	if not job then return stitchDriver:Hide() end
	local S, set, size = job.S, job.set, job.size
	local stop = math.min(#job.spots, job.i + K.STITCH_CHUNK - 1)
	for k = job.i, stop do
		if job.n >= K.MAX_MAP_PINS then break end
		local spot = job.spots[k]
		local wu, wv = job.api.WorldFromMap(job.mapID, spot.x, spot.y)
		if wu and wv then
			local pin = S.AddPin(set, wu, wv, { texture = NodeIcon(spot.list[1].e), size = size }, spot)
			StylePin(pin, spot, size)
			job.n = job.n + 1
		end
	end
	job.i = stop + 1
	if job.i > #job.spots or job.n >= K.MAX_MAP_PINS then
		stitchJob = nil
		stitchDriver:Hide()
	end
end

local function HookStitched()
	local api = ns.API
	if omHooked or type(api) ~= "table" or type(api.RegisterCallback) ~= "function" then return end
	omHooked = true
	pcall(api.RegisterCallback, "XiusMaps_Gather", "XiusMaps_StitchedChanged", function()
		if MapOpen() then provider:RefreshAllData() end
		pcall(RefreshStitched, true)
	end)
	pcall(api.RegisterCallback, "XiusMaps_Gather", "XiusMaps_ViewChanged", function()
		pcall(RefreshStitched)
	end)
end

local function ZoneMapOfPlayer()
	local m = C_Map.GetBestMapForUnit("player")
	local info = m and C_Map.GetMapInfo(m)
	for _ = 1, 4 do
		if not info or info.mapType == K.ZONE_TYPE or not info.parentMapID or info.parentMapID == 0 then break end
		info = C_Map.GetMapInfo(info.parentMapID)
	end
	if info and info.mapType == K.ZONE_TYPE then return info.mapID, info.name end
end

local function MapSize(mapID)
	if C_Map.GetMapWorldSize then
		local w, h = C_Map.GetMapWorldSize(mapID)
		w, h = Safe.Number(w), Safe.Number(h)
		if w and h and w > 0 then return w, h end
	end
	if C_Map.GetWorldPosFromMapPos and CreateVector2D then
		local _, a = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
		local _, b = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 1))
		if a and b then return math.abs(b.y - a.y), math.abs(b.x - a.x) end
	end
end

local function MinimapPin(i)
	local f = mm.pins[i]
	if f then return f end
	f = CreateFrame("Frame", nil, Minimap)
	f:SetFrameLevel(Minimap:GetFrameLevel() + 5)
	f.Icon = f:CreateTexture(nil, "OVERLAY")
	f.Icon:SetAllPoints()
	f:EnableMouse(true)
	f:SetScript("OnEnter", function(self) NodeTooltip(self, { { e = self.e } }, self.learned) end)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	mm.pins[i] = f
	return f
end

local function MinimapRadius(zoom)
	if Minimap.GetViewRadius then
		local ok, r = pcall(Minimap.GetViewRadius, Minimap)
		r = ok and Safe.Number(r) or nil
		if r and r > 0 then return r end
	end
	return ((IsIndoors() and K.INDOOR or K.OUTDOOR)[zoom] or 466) / 2
end

local function Rebuild(area, px, py, w, h, reach)
	local list, n = cand.pts, 0
	wipe(candAt)
	for _, z in ipairs(ZoneEntries(area)) do
		local state = State(z.e)
		if state then
			local pts = Decode(z.p)
			for i = 1, #pts - 1, 2 do
				local dx, dy = (pts[i] - px) * w, (py - pts[i + 1]) * h
				if dx * dx + dy * dy <= reach * reach then
					local key = pts[i] * 10000 + pts[i + 1]
					local c = candAt[key]
					if c then
						if (tonumber(z.e.l) or 0) > (tonumber(c.e.l) or 0) then c.e, c.state = z.e, state end
						if z.learned then c.learned = true end
					elseif n < 600 then
						n = n + 1
						c = list[n] or {}
						c.x, c.y, c.e, c.state, c.learned = pts[i] * w, pts[i + 1] * h, z.e, state, z.learned
						list[n] = c
						candAt[key] = c
					end
				end
			end
		end
	end
	cand.n, cand.area, cand.cx, cand.cy, cand.reach, cand.w, cand.h = n, area, px * w, py * h, reach, w, h
end

local function UpdateMinimap(force)
	local used = 0
	if On() and db.gatherMinimap and Minimap and Minimap:IsShown() then
		local mapID, mapName = ZoneMapOfPlayer()
		local area = mapID and AreaForMap(mapID, mapName)
		local px, py
		if area then px, py = PlayerXY(mapID) end
		-- no usable position (instance, loading screen, unmapped area): nothing to measure from
		if type(px) ~= "number" or type(py) ~= "number" or Safe.IsSecret(px) or Safe.IsSecret(py) then
			for i = 1, mm.used do mm.pins[i]:Hide() end
			mm.used = 0
			return
		end
		local w, h = MapSize(mapID)
		if w and w > 0 then
			local zoom = Minimap:GetZoom() or 0
			local fac = Safe.Number(GetPlayerFacing and GetPlayerFacing(), 0) or 0
			local radius = MinimapRadius(zoom)
			if not force and last.x == px and last.y == py and last.z == zoom and last.f == fac and last.a == area and last.r == radius then return end
			last.x, last.y, last.z, last.f, last.a, last.r = px, py, zoom, fac, area, radius
			local margin = math.max(150, radius)
			local mx, my = px * w, py * h
			if force or cand.area ~= area or cand.w ~= w or (cand.reach or 0) < radius + margin * 0.5 or (mx - cand.cx) ^ 2 + (my - cand.cy) ^ 2 > (margin * 0.5) ^ 2 then
				Rebuild(area, px, py, w, h, radius + margin)
			end
			local scale = (Safe.Width(Minimap) or 140) / (radius * 2)
			local rotate = GetCVar("rotateMinimap") == "1"
			local facing = rotate and Safe.Number(GetPlayerFacing and GetPlayerFacing()) or nil
			if rotate and not facing then rotate = false end
			local cs, sn = 1, 0
			if rotate then cs, sn = math.cos(facing), math.sin(facing) end
			local size = db.gatherMinimapSize or 8
			local r2 = (radius * 0.95) ^ 2
			for i = 1, cand.n do
				local c = cand.pts[i]
				local dx, dy = c.x - mx, my - c.y
				if dx * dx + dy * dy <= r2 then
					if rotate then dx, dy = dx * cs + dy * sn, -dx * sn + dy * cs end
					used = used + 1
					local f = MinimapPin(used)
					if force or f.e ~= c.e or f.state ~= c.state then
						f.e, f.state = c.e, c.state
						PaintRing(f.Icon, c.e, c.state)
						f:SetSize(size + 4, size + 4)
					end
					f.learned = c.learned
					f:ClearAllPoints()
					f:SetPoint("CENTER", Minimap, "CENTER", dx * scale, dy * scale)
					f:Show()
					if used >= 200 then break end
				end
			end
		end
	end
	for i = used + 1, mm.used do mm.pins[i]:Hide() end
	mm.used = used
end

local function RecordLoot()
	if not On() or not db.gatherRecord or not GetNumLootItems or not GetLootSourceInfo then return end
	local oid
	for i = 1, GetNumLootItems() do
		local guid = Safe.String(GetLootSourceInfo(i))
		if guid and guid:find("^GameObject") then
			oid = tonumber((select(6, strsplit("-", guid))))
			if oid then break end
		end
	end
	if not oid then return end
	local idx, items = ObjectIndex()
	if not idx[oid] and GetLootSlotLink then
		for i = 1, GetNumLootItems() do
			local link = Safe.String(GetLootSlotLink(i))
			local it = link and tonumber(link:match("item:(%d+)"))
			if it and items[it] then
				db.gatherObjects[oid] = it
				byObject = nil
				idx = ObjectIndex()
				break
			end
		end
	end
	local entry = idx[oid]
	if not entry then return end
	local mapID, mapName = ZoneMapOfPlayer()
	local area = mapID and AreaForMap(mapID, mapName)
	local x, y
	if area then x, y = PlayerXY(mapID) end
	if type(x) ~= "number" or type(y) ~= "number" or Safe.IsSecret(x) or Safe.IsSecret(y) then return end
	for _, z in ipairs(ZoneEntries(area)) do
		if z.e.n == entry.n and z.e.sl == entry.sl then
			local pts = Decode(z.p)
			for i = 1, #pts - 1, 2 do
				if (pts[i] - x) ^ 2 + (pts[i + 1] - y) ^ 2 < 0.0001 then return end
			end
		end
	end
	db.gatherLearned[area] = db.gatherLearned[area] or {}
	db.gatherLearned[area][oid] = (db.gatherLearned[area][oid] or "") .. Encode(x, y)
	if MapOpen() then provider:RefreshAllData() end
	pcall(RefreshStitched, true)
	UpdateMinimap(true)
end

ns.Tweaks.RefreshGather = function()
	if not db then return end
	UpdateRanks()
	if MapOpen() then provider:RefreshAllData() end
	pcall(RefreshStitched, true)
	UpdateMinimap(true)
	if ns.Tweaks.SyncGatherTick then ns.Tweaks.SyncGatherTick() end
end

ns.Tweaks.InitGather = function()
	if initialized then return end
	initialized = true
	db = ns.db.tweaks
	db.gatherLearned = db.gatherLearned or {}
	db.gatherObjects = db.gatherObjects or {}

	UpdateRanks()
	HookStitched()

	-- Attach provider to WorldMapFrame
	if WorldMapFrame and WorldMapFrame.AddDataProvider then
		local p = MakeProvider()
		if not p.added then
			p.added = true
			WorldMapFrame:AddDataProvider(p)
		end
	end

	-- Subscribe to XiusCore's shared ProfessionCache updates
	local core = ns.Svc and ns.Svc.Core and ns.Svc.Core()
	if core and core.RegisterCallback then
		-- XiusCore:RegisterCallback(event, owner, fn)
		core:RegisterCallback("XIUS_PROFESSIONS_UPDATED", "XiusMaps_Gather", function()
			ns.Tweaks.RefreshGather()
		end)
	end

	local tick = CreateFrame("Frame")
	tick.wait = 0
	local function SyncGatherTick()
		local inInst = IsInInstance and IsInInstance()
		local need = db and (db.gather ~= false or db.gatherMinimap ~= false) and not inInst
		tick:SetShown(need and true or false)
	end
	ns.Tweaks.SyncGatherTick = SyncGatherTick

	ns.RegisterEvent("TweaksGather", "LOOT_OPENED", RecordLoot)
	ns.RegisterEvent("TweaksGather", "PLAYER_REGEN_ENABLED", FlushPassthrough)
	ns.RegisterEvent("TweaksGather", "ZONE_CHANGED_NEW_AREA", function()
		SyncGatherTick()
		UpdateMinimap(true)
	end)
	ns.RegisterEvent("TweaksGather", "PLAYER_ENTERING_WORLD", SyncGatherTick)

	tick:SetScript("OnUpdate", function(self, elapsed)
		if ns.Safe and ns.Safe.IsSecret(elapsed) then return end
		self.wait = self.wait + (elapsed or 0)
		if self.wait < 0.1 then return end
		self.wait = 0
		if not db or (db.gather == false and db.gatherMinimap == false) or (IsInInstance and IsInInstance()) then
			self:Hide()
			return
		end
		pcall(UpdateMinimap, false)
		pcall(FadeNearPlayer)
	end)
	SyncGatherTick()
end
