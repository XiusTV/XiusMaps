--[[
    XiusMaps — Unified Dungeon Map Compatibility Bridge
    All dungeon/raid maps, multi-floor switching, floor portal icons, boss pins,
    loot tables, and default/custom routes render natively inside WorldMapFrame
    via Map\Dungeons.lua and Map\DungeonRoutes.lua.

    This lightweight shim preserves shared stop styling helpers (WING_STYLE,
    StyleForStop, BadgeLabel) and delegates Show/Hide/Toggle/Refresh calls
    directly to WorldMapFrame.
]]

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

local type = type
local tostring = tostring

local UI = ns.UI
local View = {}
UI.DungeonMap = View

-- High-contrast Required / Optional / Completed pin color palette:
--   Required Bosses:  #B91C1C fill, #FFD100 gold border, bright white/gold number
--   Optional Bosses:  #0E7490 fill, #67E8F9 cyan border, white number
--   Completed Stops:  #14532D fill, #4ADE80 green border, soft mint number
View.KIND_STYLE = {
    boss     = { ring = { 1.000, 0.820, 0.000 }, fill = { 0.725, 0.110, 0.110 }, text = { 1.000, 0.960, 0.800 } },
    rare     = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    optional = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    done     = { ring = { 0.290, 0.871, 0.502 }, fill = { 0.078, 0.325, 0.176 }, text = { 0.720, 0.960, 0.780 } },
    waypoint = { ring = { 0.450, 0.950, 0.780 }, fill = { 0.050, 0.170, 0.140 }, text = { 0.850, 1.000, 0.920 } },
    escort   = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    event    = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    puzzle   = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    pylon    = { ring = { 0.404, 0.910, 0.976 }, fill = { 0.055, 0.455, 0.565 }, text = { 1.000, 1.000, 1.000 } },
    entrance = { ring = { 0.300, 1.000, 0.450 }, fill = { 0.040, 0.220, 0.080 }, text = { 1.000, 1.000, 1.000 } },
}

-- Optional wing styling for stops with stop.wing ("orange" / "purple", e.g. Maraudon).
View.WING_STYLE = {
    orange = { ring = { 1.00, 0.62, 0.18 }, fill = { 0.725, 0.110, 0.110 }, text = { 1.0, 0.96, 0.80 } },
    purple = { ring = { 0.78, 0.52, 1.00 }, fill = { 0.725, 0.110, 0.110 }, text = { 1.0, 0.96, 0.80 } },
}

function View.StyleForStop(stop)
    local md = ns.MapData
    if stop and md and md.IsStopOptional and stop.kind ~= "waypoint" then
        if md.IsStopOptional(stop) then
            return View.KIND_STYLE.optional
        end
        return View.KIND_STYLE.boss
    end
    local wing = stop and stop.wing and View.WING_STYLE[stop.wing]
    if wing then
        return wing
    end
    return View.KIND_STYLE[stop and stop.kind] or View.KIND_STYLE.boss
end

function View.BadgeLabel(stop, order)
    local text = stop and stop.badgeText
    if type(text) == "string" and text ~= "" then
        return text
    end
    return order and tostring(order) or ""
end

local function UnifiedWorldMap()
    return _root and _root.WorldMap
end

function View.RenderDungeonMap(key, floor)
    local wm = UnifiedWorldMap()
    if wm and wm.OpenInstanceByKey then
        return wm.OpenInstanceByKey(key, floor)
    end
    return false
end

function View:SetDungeon(key, floor)
    return View.RenderDungeonMap(key, floor)
end

function View.Show(key, floor)
    return View.RenderDungeonMap(key, floor)
end

function View.Hide()
    local wm = UnifiedWorldMap()
    if wm and wm.CloseDungeonView then
        wm.CloseDungeonView()
        return true
    end
    return false
end

function View.Toggle(key)
    local wm = UnifiedWorldMap()
    if wm and wm.ToggleUnifiedInstanceMap then
        return wm.ToggleUnifiedInstanceMap(key)
    end
    return false
end

function View.Refresh()
    local wm = UnifiedWorldMap()
    if wm and wm.RefreshDungeonRoutes then
        wm.RefreshDungeonRoutes()
    end
end

function View.HighlightPin()
    View.Refresh()
end

function View.ResetWindow()
    local wm = UnifiedWorldMap()
    if wm and wm.ResetWindow then
        wm:ResetWindow()
    end
end

function View.InstallWorldMapHooks()
    -- Unified WorldMapFrame owns all dungeon/raid views natively; no floating popup hooks needed.
end
