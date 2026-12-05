--------------------------------------------------------------------------------
-- XiusMaps Tweaks: StrayIcons — cleans up orphaned HereBeDragons pins parented
-- to UIParent after combat OwnView closes.
--------------------------------------------------------------------------------
local _, ns = ...

local hooked = false

local function Mod()
	return ns.GetModule and ns:GetModule("worldmap")
end

local function Sweep()
	local mod = Mod()
	if not mod or type(mod.OwnPinLibs) ~= "function" then return end
	if type(mod.OwnViewOn) == "function" and mod.OwnViewOn() then return end
	local ok, libs = pcall(mod.OwnPinLibs)
	if not ok or type(libs) ~= "table" then return end
	for _, lib in pairs(libs) do
		local pins = type(lib) == "table" and lib.worldmapPins
		if type(pins) == "table" then
			for icon in pairs(pins) do
				if type(icon) == "table" and icon.GetParent and icon.ClearAllPoints and icon:GetParent() == UIParent then
					icon:Hide()
					icon:ClearAllPoints()
				end
			end
		end
	end
end

local function SweepSoon()
	Sweep()
	C_Timer.After(0, Sweep)
	C_Timer.After(1, Sweep)
end

ns.Tweaks.InitStrayIcons = function()
	if not hooked then
		local mod = Mod()
		if mod and type(mod.OwnViewStop) == "function" then
			hooked = true
			hooksecurefunc(mod, "OwnViewStop", SweepSoon)
		end
	end
	SweepSoon()
	ns.RegisterEvent("TweaksStrayIcons", "PLAYER_REGEN_ENABLED", function()
		C_Timer.After(0.2, Sweep)
	end)
end
