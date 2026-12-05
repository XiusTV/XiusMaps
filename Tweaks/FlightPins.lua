--------------------------------------------------------------------------------
-- XiusMaps Tweaks: FlightPins — keeps flight master pins reliably visible at
-- all zoom levels on the stitched world map when enabled.
--------------------------------------------------------------------------------
local _, ns = ...

local applying = false

local function Parts()
	local mod = ns.GetModule and ns:GetModule("worldmap")
	if type(mod) ~= "table" or type(mod.db) ~= "table" then return end
	local S = ns.MapStitch
	local set = S and type(S.GetPinSet) == "function" and S.GetPinSet("flight")
	return mod, S, type(set) == "table" and set or nil
end

local function Apply()
	if applying then return end
	local mod, S, set = Parts()
	if not mod then return end
	applying = true
	if mod.db.flight == false then
		applying = false
		return
	end
	if not set and type(S) == "table" and type(S.IsBuilt) == "function" and S.IsBuilt() and type(mod.BuildFlights) == "function" then
		pcall(mod.BuildFlights, mod)
		mod, S, set = Parts()
	end
	if set then
		local changed = false
		if set.minZoom ~= 1 then
			set.minZoom = 1
			changed = true
		end
		if not set.on then
			changed = true
		end
		if changed and type(S.SetPinSetOn) == "function" then pcall(S.SetPinSetOn, set, true) end
		local map = _G.WorldMapFrame
		local hiddenHere = type(S.WorldPinsHidden) == "function" and S.WorldPinsHidden("flight")
		if map and map:IsShown() and not hiddenHere then
			if not set.frame:IsShown() then
				set.shownNow = true
				set.frame:Show()
			end
			if set.frame:GetAlpha() < 0.99 then
				set.frame:SetAlpha(1)
			end
			for _, cell in pairs(set.cells or {}) do
				if cell.here ~= false and not cell:IsShown() then
					cell:Show()
				end
			end
			if not mod.db.foundOnly then
				for _, pin in ipairs(set.pins or {}) do
					if pin.node and not pin:IsShown() then
						pin:Show()
					end
				end
			end
		end
	end
	applying = false
end

local function ApplySoon()
	Apply()
	C_Timer.After(0, Apply)
	C_Timer.After(0.5, Apply)
	C_Timer.After(2, Apply)
end

ns.Tweaks.InitFlightPins = function()
	Apply()
	local map = _G.WorldMapFrame
	if map then map:HookScript("OnShow", ApplySoon) end
	local api = ns.API
	if api and type(api.RegisterCallback) == "function" then
		pcall(api.RegisterCallback, "XiusMaps_FlightPins", "XiusMaps_ViewChanged", Apply)
		pcall(api.RegisterCallback, "XiusMaps_FlightPins", "XiusMaps_StitchedChanged", ApplySoon)
	end
	local mod = ns.GetModule and ns:GetModule("worldmap")
	if type(mod) == "table" then
		for _, name in ipairs({ "OwnViewStop", "Refresh", "RefreshFlightsFound" }) do
			if type(mod[name]) == "function" then hooksecurefunc(mod, name, ApplySoon) end
		end
	end
	ns.RegisterEvent("TweaksFlightPins", "PLAYER_REGEN_ENABLED", ApplySoon)
	ns.RegisterEvent("TweaksFlightPins", "TAXIMAP_OPENED", ApplySoon)
end
