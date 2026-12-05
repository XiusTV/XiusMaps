-- Xius Instances: The Hall of Thanes route override (path rebuilt along the real doorways/corridors).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated path and survives a regeneration.
--
-- Order: Entrance -> west doorway into Anvilmar's Rest -> west corridor north -> east along the north
-- gap -> Faldrim Anvilmar -> main cross-hall east -> eastern doorway -> east wing -> north passage ->
-- Dark Iron Ingress (Infurnus) -> west tunnel -> Plunder -> central causeway north -> Durgen Dirgehammer.
-- Pins, translations, notes and encounter ids are copied unchanged from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["hallofthanes"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" then
        route[k] = v
    end
end

route.paths = {
    {kind="main", floor=1030651, t0=0.0000, t1=0.2994, pts={0.5170,0.9581,0.5190,0.9162,0.4990,0.8952,0.4960,0.8234,0.4870,0.8174,0.4691,0.8174,0.4351,0.8174,0.4351,0.6347,0.4790,0.6347,0.5020,0.6347,0.5020,0.6602}},
    {kind="main", floor=1030651, t0=0.2994, t1=0.6245, pts={0.5020,0.6662,0.5020,0.6347,0.6018,0.6347,0.6038,0.6871,0.6307,0.6871,0.7026,0.6871,0.7026,0.6213,0.7046,0.5913,0.7086,0.5689,0.7146,0.5269,0.7206,0.4940,0.7206,0.4731}},
    {kind="main", floor=1030651, t0=0.6245, t1=0.8045, pts={0.7206,0.4731,0.7106,0.4910,0.6886,0.5000,0.6487,0.5015,0.6088,0.4985,0.5838,0.5030,0.5669,0.5090,0.5469,0.5210,0.5190,0.5240,0.5090,0.5180}},
    {kind="main", floor=1030651, t0=0.8045, t1=1.0000, pts={0.5090,0.5180,0.5190,0.5000,0.5190,0.4491,0.5190,0.2994,0.5190,0.2096,0.5110,0.1737,0.5070,0.1677}},
}

ns.DefaultRoutes["hallofthanes"] = route
