--------------------------------------------------------------------------------
-- XiusMaps Tweaks: MapOpen — smooth staggered pin reveal on World Map open,
-- deferred close work, and ElvUI WorldMap scale compatibility.
--------------------------------------------------------------------------------
local _, ns = ...

local BUDGET = 300
local patched = false
local large = false
local held, isHeld, touched, hooked = {}, {}, {}, {}
local busy = false
local nextIndex = 1
local closing = {}
local closePatched = false
local earlyWait, earlyBuilt, earlyTries = 0, 0, 0

local driver = CreateFrame("Frame")
driver:Hide()
local closeDriver = CreateFrame("Frame")
closeDriver:Hide()
local early = CreateFrame("Frame")
early:Hide()

local function ElvModule()
	local elv = rawget(_G, "ElvUI")
	local E = type(elv) == "table" and elv[1]
	if type(E) ~= "table" or type(E.GetModule) ~= "function" then return end
	local ok, M = pcall(E.GetModule, E, "WorldMap", true)
	if ok and type(M) == "table" then return M, E end
end

local function LargeApplied(E)
	local map = _G.WorldMapFrame
	if not (map and large) then return false end
	if map:GetParent() ~= E.UIParent then return false end
	if math.abs((map:GetScale() or 1) - 1) > 0.001 then return false end
	return true
end

local function PatchElv()
	if patched then return end
	local M, E = ElvModule()
	if not M then return end
	local setLarge, setSmall = M.SetLargeWorldMap, M.SetSmallWorldMap
	if type(setLarge) ~= "function" or type(setSmall) ~= "function" then return end
	patched = true
	M.SetLargeWorldMap = function(self, ...)
		local map = _G.WorldMapFrame
		local S = ns.MapStitch
		local stitched = S and S.IsBuilt and S.IsBuilt()
		if stitched and LargeApplied(E) and map:IsShown() then
			if not InCombatLockdown() and not (map.IsForbidden and map:IsForbidden())
				and map.GetFrameStrata and map:GetFrameStrata() ~= "HIGH" and map:GetFrameStrata() ~= "FULLSCREEN" then
				map:SetFrameStrata("HIGH")
			end
			return
		end
		large = true
		return setLarge(self, ...)
	end
	M.SetSmallWorldMap = function(self, ...)
		large = false
		return setSmall(self, ...)
	end
end

local function PinRoot()
	local S = ns.MapStitch
	if not (S and S.IsBuilt and S.IsBuilt() and S.PinSet) then return end
	local ok, set = pcall(S.PinSet, "dungeons")
	local frame = ok and type(set) == "table" and set.frame
	return frame and frame.GetParent and frame:GetParent()
end

local function Watch(item)
	if hooked[item] then return end
	hooked[item] = true
	local function mark() if not busy and isHeld[item] then touched[item] = true end end
	for _, m in ipairs({ "Show", "Hide", "SetShown" }) do
		if item[m] then hooksecurefunc(item, m, mark) end
	end
end

local function Weight(item)
	local w = 1
	if item.GetNumRegions then w = w + item:GetNumRegions() end
	if item.GetChildren then
		for _, c in ipairs({ item:GetChildren() }) do
			w = w + 1 + (c.GetNumRegions and c:GetNumRegions() or 0)
		end
	end
	return w
end

local function Hold(item)
	if isHeld[item] or not item:IsShown() then return end
	Watch(item)
	busy = true
	item:Hide()
	busy = false
	isHeld[item] = true
	touched[item] = nil
	held[#held + 1] = item
end

local function HoldAll()
	local root = PinRoot()
	if not root then return end
	local S = ns.MapStitch
	local fl = S and type(S.GetPinSet) == "function" and S.GetPinSet("flight")
	local skip = type(fl) == "table" and fl.frame
	for _, setFrame in ipairs({ root:GetChildren() }) do
		if setFrame:IsShown() and setFrame ~= skip then
			for _, r in ipairs({ setFrame:GetRegions() }) do Hold(r) end
			for _, c in ipairs({ setFrame:GetChildren() }) do Hold(c) end
		end
	end
end

local function Order()
	local api = ns.API
	local ok, u, v = false, nil, nil
	if api and api.GetView then ok, u, v = pcall(api.GetView) end
	if not (ok and type(u) == "number" and type(v) == "number") then return end
	local far = {}
	for _, item in ipairs(held) do
		local cu, cv = rawget(item, "u0"), rawget(item, "v0")
		if type(cu) == "number" and type(cv) == "number" then
			far[item] = (cu + 0.02 - u) ^ 2 + (cv + 0.02 - v) ^ 2
		else
			far[item] = 10
		end
	end
	table.sort(held, function(a, b) return far[a] < far[b] end)
end

local function Release(item)
	isHeld[item] = nil
	if touched[item] then
		touched[item] = nil
		return 0
	end
	busy = true
	item:Show()
	busy = false
	return Weight(item)
end

driver:SetScript("OnUpdate", function(self)
	local spent = 0
	while nextIndex <= #held and spent < BUDGET do
		spent = spent + Release(held[nextIndex])
		nextIndex = nextIndex + 1
	end
	if nextIndex > #held then
		wipe(held)
		nextIndex = 1
		self:Hide()
	end
end)

local function OnMapShow()
	for i = nextIndex - 1, 1, -1 do table.remove(held, i) end
	HoldAll()
	if #held == 0 then return end
	nextIndex = 1
	Order()
	driver:Show()
end

local function RunClosing()
	closeDriver:Hide()
	if #closing == 0 then return end
	local list = closing
	closing = {}
	local map = _G.WorldMapFrame
	if map and map:IsShown() then return end
	for _, job in ipairs(list) do
		local ok, err = pcall(job.orig, job.name, job.fn, unpack(job.args, 1, job.n))
		if not ok then geterrorhandler()(err) end
	end
end
closeDriver:SetScript("OnUpdate", RunClosing)

local function PatchClose()
	if closePatched then return end
	local mod = ns.GetModule and ns:GetModule("worldmap")
	if type(mod) ~= "table" or type(mod.TimeClose) ~= "function" then return end
	closePatched = true
	local orig = mod.TimeClose
	mod.TimeClose = function(name, fn, ...)
		local map = _G.WorldMapFrame
		if type(fn) ~= "function" or not map or map:IsShown() then return orig(name, fn, ...) end
		closing[#closing + 1] = { orig = orig, name = name, fn = fn, args = { ... }, n = select("#", ...) }
		closeDriver:Show()
	end
end

local function OnMapHide()
	RunClosing()
	driver:Hide()
	for i = nextIndex - 1, 1, -1 do table.remove(held, i) end
	nextIndex = 1
	HoldAll()
end

early:SetScript("OnUpdate", function(self, elapsed)
	local map = _G.WorldMapFrame
	if not map or map:IsShown() then self:Hide() return end
	earlyWait = earlyWait + elapsed
	if earlyWait < 1 then return end
	earlyWait = 0
	earlyTries = earlyTries + 1
	if not PinRoot() then
		if earlyTries > 180 then self:Hide() end
		return
	end
	earlyBuilt = earlyBuilt + 1
	if earlyBuilt < 3 then return end
	self:Hide()
	HoldAll()
end)

ns.Tweaks.InitMapOpen = function()
	PatchElv()
	PatchClose()
	local map = _G.WorldMapFrame
	if map then
		map:HookScript("OnShow", OnMapShow)
		local watch = CreateFrame("Frame", nil, map)
		watch:SetScript("OnHide", OnMapHide)
		early:Show()
	end
end
