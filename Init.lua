--------------------------------------------------------------------------------
-- XiusMaps Init: loaded last. Initializes SavedVariables at ADDON_LOADED,
-- starts World Map, Tweaks, Flight Map, and XiusCore Settings at PLAYER_LOGIN,
-- and registers /xmap and /xmaps to open XiusCore directly to the Maps tab.
--------------------------------------------------------------------------------

local ADDON, ns = ...
if ns.loadMs and ns.loadMs.start then
	ns.loadMs.files = debugprofilestop() - ns.loadMs.start
end

local function XiusMapsSettings(subTab)
	if ns.OpenOptions then
		ns.OpenOptions(subTab)
	end
end

local function HandleSlash(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	local cmd = raw:lower()
	local mod = ns:GetModule("worldmap")
	if cmd == "reset" then
		if mod and mod.ResetWindow then mod:ResetWindow() end
		if ns.Flight and ns.Flight.TaxiMap and ns.Flight.TaxiMap.ResetWindow then
			ns.Flight.TaxiMap.ResetWindow()
		end
		ns:Print("Map and Flight Map window positions reset.")
	elseif cmd == "flight" or cmd == "flightmap" then
		XiusMapsSettings("flightmap")
	elseif cmd == "gather" or cmd == "gathering" then
		XiusMapsSettings("gathering")
	elseif cmd == "pins" or cmd == "poi" then
		XiusMapsSettings("pins")
	elseif cmd == "dungeons" or cmd == "ui" then
		XiusMapsSettings("dungeons")
	elseif cmd == "inst" or cmd == "instance" or cmd == "instances" then
		if ns.Inst and ns.Inst.ToggleMap then ns.Inst:ToggleMap() else XiusMapsSettings("dungeons") end
	elseif cmd == "quests" then
		if ns.Tweaks and ns.Tweaks.QuestReport then ns.Tweaks.QuestReport() end
	elseif cmd == "satellite" or cmd == "sat" then
		if ns.Tweaks and ns.Tweaks.SetSatellite then ns.Tweaks.SetSatellite(not ns.Tweaks.IsSatelliteOn()) end
	elseif cmd == "explore" or cmd == "fog" then
		if ns.Tweaks and ns.Tweaks.SetExploreHidden then ns.Tweaks.SetExploreHidden(not ns.Tweaks.IsExploreHidden()) end
	elseif cmd == "status" then
		if mod and mod.Diag then mod:Diag() end
	else
		XiusMapsSettings()
	end
end

-- Keybinding helper (search & quest log only; deferred cleanly if triggered in combat)
function _G.XiusMaps_Binding(action)
	local mod = ns:GetModule("worldmap")
	if action == "settings" then
		XiusMapsSettings()
	elseif action == "search" then
		if WorldMapFrame and not WorldMapFrame:IsShown() then
			if InCombatLockdown() then
				ns._pendingBinding = "search"
				ns:Print("Map search will open after combat.")
				return
			end
			ToggleWorldMap()
		end
		C_Timer.After(0, function()
			if not InCombatLockdown() and mod and mod.FocusSearch then mod.FocusSearch() end
		end)
	elseif action == "questlog" then
		if InCombatLockdown() then
			ns._pendingBinding = "questlog"
			ns:Print("Quest log will toggle after combat.")
			return
		end
		if WorldMapFrame and not WorldMapFrame:IsShown() then ToggleWorldMap() end
		C_Timer.After(0, function()
			if not InCombatLockdown() and WorldMapFrame and WorldMapFrame.HandleUserActionToggleQuestLog then
				WorldMapFrame:HandleUserActionToggleQuestLog()
			end
		end)
	end
end

_G.BINDING_HEADER_XIUSMAPS = "Xius Maps"
_G.BINDING_NAME_XIUSMAPS_SEARCH = "Xius Maps: Find a place"
_G.BINDING_NAME_XIUSMAPS_QUESTLOG = "Xius Maps: Toggle Quest Log"
_G.BINDING_NAME_XIUSMAPS_SETTINGS = "Xius Maps: Open Settings"

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_REGEN_ENABLED")
boot:SetScript("OnEvent", function(self, event, name)
	if event == "PLAYER_REGEN_ENABLED" then
		local pending = ns._pendingBinding
		if pending then
			ns._pendingBinding = nil
			_G.XiusMaps_Binding(pending)
		end
		return
	end
	if event == "ADDON_LOADED" and name == ADDON then
		ns:InitDB()
		if ns.Flight and ns.Flight.Config and ns.Flight.Config.Init then
			ns.Flight.Config.Init()
		end
		if ns.Flight and ns.Flight.RefreshLocale then ns.Flight:RefreshLocale() end
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_LOGIN" then
		local t0 = debugprofilestop and debugprofilestop()
		_G.SLASH_XIUSMAPS1 = "/xmap"
		_G.SLASH_XIUSMAPS2 = "/xmaps"
		_G.SlashCmdList.XIUSMAPS = HandleSlash
		ns:EnableModules()
		if ns.Tweaks and ns.Tweaks.Init then
			local ok, err = pcall(ns.Tweaks.Init)
			if not ok then geterrorhandler()(err) end
		end
		if ns.Flight and ns.Flight.RefreshLocale then ns.Flight:RefreshLocale() end
		if ns.Flight and ns.Flight.TaxiMap and ns.Flight.TaxiMap.Init then
			ns.Flight.TaxiMap.Init()
		end
		if ns.RegisterXiusCoreOptions then
			ns.RegisterXiusCoreOptions()
		end
		if t0 and ns.loadMs then ns.loadMs.login = debugprofilestop() - t0 end
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)
