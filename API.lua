--------------------------------------------------------------------------------
-- XiusMapsAPI: lightweight read-only & callback API (no LibStub/Ace required).
-- Also provides an internal callback dispatcher for XiusMaps subsystems.
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")

local API = { major = 1, version = 6 }
ns.API = API
_G.XiusMapsAPI = API

local callbacks = {}

function API.RegisterCallback(owner, event, fn)
	if not owner or type(event) ~= "string" or type(fn) ~= "function" then return end
	callbacks[event] = callbacks[event] or {}
	callbacks[event][owner] = fn
end

function API.UnregisterCallback(owner, event)
	if callbacks[event] then callbacks[event][owner] = nil end
end

local function Fire(event, ...)
	local list = callbacks[event]
	if not list then return end
	for owner, fn in pairs(list) do
		local ok, err = pcall(fn, owner, event, ...)
		if not ok then geterrorhandler()(err) end
	end
end

local VIEW_GAP = 0.15

function API.IsStitched()
	return mod.IsStitched and mod.IsStitched() or false
end

function API.WorldFromMap(uiMapID, x, y)
	if type(uiMapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" or not S.Rect(uiMapID) then return end
	return mod.ToWorld(uiMapID, x, y)
end

function API.MapFromWorld(uiMapID, u, v)
	if type(uiMapID) ~= "number" or type(u) ~= "number" or type(v) ~= "number" or not S.Rect(uiMapID) then return end
	return mod.FromWorld(uiMapID, u, v)
end

function API.CanvasFromWorldPos(continent, x, y)
	if type(continent) ~= "number" or type(x) ~= "number" or type(y) ~= "number" or not API.IsStitched() then return end
	if ns.Safe.IsSecret(continent) or ns.Safe.IsSecret(x) or ns.Safe.IsSecret(y) then return end
	local u, v = S.FromYards(continent, x, y)
	local host = mod.HostMap and mod.HostMap()
	if not u or not host then return end
	return mod.FromWorld(host, u, v)
end

function API.ArtTopLevel() return S.artTop end

function API.MapAt(u, v)
	if type(u) ~= "number" or type(v) ~= "number" or not S.IsBuilt() then return end
	local chain = S.ChainAt(u, v)
	return chain[#chain]
end

function API.CursorPosition()
	if not API.IsStitched() or not mod.CursorWorld then return end
	local map = _G.WorldMapFrame
	if not (map and map:IsShown() and map.ScrollContainer and map.ScrollContainer:IsMouseOver()) then return end
	local u, v = mod.CursorWorld()
	return u, v
end

function API.GetView()
	if not API.IsStitched() then return end
	return mod.ViewNow()
end

function API.ShowWorld(u, v, zoom)
	if not API.IsStitched() or type(u) ~= "number" or type(v) ~= "number" then return false end
	local _, _, now = mod.ViewNow()
	mod.Glide(u, v, type(zoom) == "number" and zoom or now or 1)
	return true
end

function API.FireStitched(on) Fire("XiusMaps_StitchedChanged", on) end
function API.FireDungeonShown(info) Fire("XiusMaps_DungeonMapShown", info) end
function API.FireDungeonHidden() Fire("XiusMaps_DungeonMapHidden") end
function API.FireShowing(kind) Fire("XiusMaps_Showing", kind) end

local viewState = { at = 0, pending = false }
function API.FireView(u, v, zoom)
	local now = GetTime()
	viewState.u, viewState.v, viewState.zoom = u, v, zoom
	if now - viewState.at >= VIEW_GAP then
		viewState.at = now
		Fire("XiusMaps_ViewChanged", u, v, zoom)
	elseif not viewState.pending then
		viewState.pending = true
		C_Timer.After(VIEW_GAP, function()
			viewState.pending = false
			viewState.at = GetTime()
			Fire("XiusMaps_ViewChanged", viewState.u, viewState.v, viewState.zoom)
		end)
	end
end

-- Bridge hooks used by WorldMap.lua / Dungeons.lua
ns.ApiStitched = API.FireStitched
ns.ApiView = API.FireView
ns.ApiDungeonShown = API.FireDungeonShown
ns.ApiDungeonHidden = API.FireDungeonHidden
ns.ApiShowing = API.FireShowing

function API.RegisterTownsfolkProvider(owner, provider)
	if type(owner) ~= "string" or type(provider) ~= "table" then return false end
	if mod.RegisterTownsfolkProvider then
		return mod.RegisterTownsfolkProvider(owner, provider)
	end
	ns.State.townsfolkProvider = provider
	return true
end

function API.HoldWindow(owner, hold)
	if mod.HoldWindow then return mod.HoldWindow(owner, hold) end
end
