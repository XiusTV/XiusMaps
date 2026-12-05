--------------------------------------------------------------------------------
-- XiusMaps FlightMap Config: backed by XiusMapsDB.flightmap (ns.db.flightmap).
-- All UI controls live inside XiusCore -> Maps -> Flight Map.
-- Config.Get / Config.Set / Config.ResetWindow are called with a dot by the
-- Flight Map files (TaxiMap, Quests, Dungeons, MapEngine).
--------------------------------------------------------------------------------
local _, ns = ...

ns.Flight = ns.Flight or {}
local Addon = ns.Flight

Addon.Config = {}
local Config = Addon.Config

Config.DEFAULTS = {
	enabled = true,
	language = "AUTO",
	showUnlearned = true,
	showMinimap = true,
	showQuests = true,
	showDungeons = true,
	defaultZoom = 4.2,
	maxZoom = 48,
	windowPos = nil, -- where the fixed-size window sits: { point, relPoint, x, y }
	headerLogo = nil, -- nil = Auto (player faction), "Alliance" or "Horde"
}

local fallback

-- the saved table (XiusMapsDB.flightmap); a throwaway one only if called before InitDB
function Addon:GetDB()
	if ns.db and ns.db.flightmap then return ns.db.flightmap end
	fallback = fallback or {}
	return fallback
end

function Config.Init()
	local db = Addon:GetDB()
	for k, v in pairs(Config.DEFAULTS) do
		if db[k] == nil then
			if type(v) == "table" then
				local copy = {}
				for tk, tv in pairs(v) do copy[tk] = tv end
				db[k] = copy
			else
				db[k] = v
			end
		end
	end
	Config.db = db
end

function Config.Get(key)
	if not Config.db or Config.db ~= Addon:GetDB() then Config.Init() end
	return Config.db[key]
end

function Config.Set(key, value)
	if not Config.db or Config.db ~= Addon:GetDB() then Config.Init() end
	Config.db[key] = value
end

function Config.ResetWindow()
	if not Config.db or Config.db ~= Addon:GetDB() then Config.Init() end
	-- the window has one fixed size; only its saved position is cleared
	Config.db.windowPos = nil
end

-- called by Tweaks.SetPainted so the Flight Map matches the World Map's parchment mode
function Addon.RefreshParchmentMode()
	if Addon.MapEngine and Addon.MapEngine.RefreshParchmentMode then
		Addon.MapEngine.RefreshParchmentMode()
	end
end

-- called by the XiusCore Maps -> Flight Map settings page after a change
function Addon.OnConfigChanged()
	local TM = Addon.TaxiMap
	if TM and TM.ApplyWindowGeometry and TaxiFrame and TaxiFrame:IsShown() then
		pcall(TM.ApplyWindowGeometry)
	end
end

function Addon.Init()
	Config.Init()
end
