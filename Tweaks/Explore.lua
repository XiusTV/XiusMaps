--------------------------------------------------------------------------------
-- XiusMaps Tweaks: Hide undiscovered areas quick toggle helper.
--------------------------------------------------------------------------------
local _, ns = ...

local function Mod()
	return ns.GetModule and ns:GetModule("worldmap")
end

local function Mode()
	local mod = Mod()
	if not (mod and mod.db) then return end
	if mod.Unexplored then return mod.Unexplored() end
	return mod.db.unexplored
end

ns.Tweaks.IsExploreHidden = function()
	return Mode() == "hide"
end

ns.Tweaks.SetExploreHidden = function(value)
	local mod = Mod()
	if not (mod and mod.db) then return end
	local db = ns.db.tweaks
	value = value and true or false
	if value == (Mode() == "hide") then return end
	local target
	if value then
		local now = Mode()
		if now and now ~= "hide" then db.exploreWas = now end
		target = "hide"
	else
		target = db.exploreWas
		if target ~= "show" and target ~= "dim" then target = "show" end
		if target == "dim" and not ns.MapGrade then target = "show" end
	end
	if mod.SetUnexplored then
		mod.SetUnexplored(target)
	else
		mod.db.unexplored = target
		if mod.Refresh then mod:Refresh() end
	end
end
