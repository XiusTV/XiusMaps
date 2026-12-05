-- Xius Instances: The Shaper's Terrace route override (reordered stops, rebuilt road paths).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stop order (old list number in brackets), chosen so the group never has to backtrack:
--   1 Cinder [2] -> 2 Titanosaur [1] -> 3 Snowtalon [8] -> 4 Venomridge [6] -> 5 Bolt [7] -> 6 Vitrix [9]
--   -> 7 Ravasaur Hunters [3] -> 8 Nanaya [10] -> 9 Direhorn Matriarch [4]
--   -> 10 King Op [11, optional, short cyan spur] -> 11 Thunderhoof [5]
-- Pin names, translations, notes and encounter ids are copied from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["shapersterrace"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local ORDER = {
    "Cinder", "Titanosaur", "Snowtalon", "Venomridge", "Bolt", "Vitrix",
    "Ravasaur Hunters", "Nanaya", "Direhorn Matriarch", "King Op", "Thunderhoof",
}

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

local stops = {}
for _, name in ipairs(ORDER) do
    local template = byName[name]
    if template then
        local stop = {}
        for k, v in pairs(template) do
            stop[k] = v
        end
        if name == "King Op" then
            stop.kind = "optional" -- light-blue ring: skipped on most runs
        end
        stops[#stops + 1] = stop
    end
end

-- Keep the route header (id, builtin, source, translated route name) and the notes.
local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" then
        route[k] = v
    end
end
route.stops = stops
route.paths = {
    {kind="main", floor=1030011, t0=0.0000, t1=0.1264, pts={0.0240,0.3952,0.0739,0.3922,0.0938,0.3952,0.1138,0.4012,0.1337,0.4102,0.1537,0.4237,0.1717,0.4326,0.1836,0.4416,0.2156,0.4476,0.2246,0.4521,0.2315,0.4611,0.2355,0.4716,0.2345,0.5000,0.2335,0.5150,0.2255,0.5509,0.2166,0.5808,0.2106,0.5928,0.1587,0.6751}},
    {kind="main", floor=1030011, t0=0.1264, t1=0.1963, pts={0.1567,0.6722,0.2086,0.5898,0.2136,0.5793,0.2226,0.5494,0.2305,0.5135,0.2315,0.5000,0.2325,0.4716,0.2295,0.4641,0.2236,0.4566,0.2146,0.4521,0.1836,0.4461}},
    {kind="main", floor=1030011, t0=0.1963, t1=0.2954, pts={0.1836,0.4416,0.2046,0.4416,0.2455,0.4371,0.2655,0.4281,0.2784,0.4147,0.2695,0.3952,0.2345,0.3593,0.2066,0.3234,0.1707,0.2680,0.1487,0.2275,0.1347,0.2006}},
    {kind="main", floor=1030011, t0=0.2954, t1=0.5043, pts={0.1487,0.2275,0.1707,0.2680,0.2066,0.3234,0.1347,0.2006,0.2675,0.3922,0.2814,0.4087,0.2924,0.4222,0.3004,0.4371,0.3273,0.5150,0.3353,0.5314,0.3453,0.5479,0.3573,0.5644,0.3703,0.5778,0.4222,0.6302,0.4301,0.6512,0.4291,0.6647,0.4222,0.6692}},
    {kind="main", floor=1030011, t0=0.5043, t1=0.5131, pts={0.4222,0.6692,0.4301,0.6692,0.4361,0.6587,0.4411,0.6467}},
    {kind="main", floor=1030011, t0=0.5131, t1=0.6897, pts={0.4411,0.6467,0.4341,0.6482,0.4311,0.6392,0.4222,0.6302,0.3703,0.5778,0.3573,0.5644,0.3453,0.5479,0.3353,0.5314,0.3273,0.5150,0.3004,0.4371,0.2924,0.4222,0.2814,0.4087,0.2784,0.4147,0.3184,0.3877,0.3593,0.3638,0.4012,0.3548,0.4281,0.3533,0.4601,0.3548,0.5369,0.3593,0.5399,0.3398,0.5329,0.3219,0.5279,0.3114}},
    {kind="main", floor=1030011, t0=0.6897, t1=0.7301, pts={0.5279,0.3114,0.5319,0.3219,0.5499,0.3293,0.5639,0.3413,0.5968,0.3623,0.6397,0.3817}},
    {kind="main", floor=1030011, t0=0.7301, t1=0.7907, pts={0.6397,0.3817,0.7036,0.4132,0.7166,0.4222,0.7255,0.4356,0.7315,0.4491,0.7335,0.4656,0.7355,0.5015,0.7335,0.5689}},
    {kind="main", floor=1030011, t0=0.7907, t1=0.8866, pts={0.7335,0.5689,0.7355,0.5015,0.7335,0.4656,0.7315,0.4491,0.7295,0.4266,0.7325,0.4042,0.7715,0.4237,0.7884,0.4356,0.8034,0.4506,0.8164,0.4671,0.8263,0.4850,0.8333,0.5030,0.8383,0.5225,0.8403,0.5404,0.8383,0.5599,0.8373,0.5883}},
    {kind="main", floor=1030011, t0=0.8866, t1=1.0000, pts={0.8373,0.5883,0.8393,0.6003,0.8433,0.6437,0.8443,0.6647,0.8423,0.6856,0.8393,0.7051,0.8333,0.7246,0.8263,0.7425,0.8184,0.7575,0.8084,0.7725,0.7974,0.7844,0.7864,0.7934,0.7735,0.8009,0.7615,0.8069,0.7475,0.8099,0.7206,0.8114,0.6936,0.8069,0.6816,0.8009,0.6707,0.7934,0.6607,0.7844,0.6457,0.7605,0.6407,0.7500,0.6377,0.7410,0.6357,0.7305,0.6317,0.7216,0.6337,0.7171}},
    {kind="side", floor=1030011, title="Prismatic Talus (King Op, optional)", pts={0.8084,0.7725,0.8703,0.8249,0.9321,0.8787}},
}

ns.DefaultRoutes["shapersterrace"] = route
