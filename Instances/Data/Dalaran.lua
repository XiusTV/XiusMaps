-- Xius Instances: City of Dalaran route override (stop order and street paths on the city floor).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Order: 1 Atrexis, 2 Lyn (optional), 3 Arcane Anomaly (Krasus' Landing), 4 Mana Devourer (Violet Hold courtyard),
-- 5 Mana Elemental (east), 6 Unstable Sentinel (north-east), 7 Fel Ancient (Runeweaver Square, last because the
-- central barrier only drops after the outer bosses), 8 Shade of the Archmage (Violet Citadel).
-- Pins, translations, notes, links and encounter ids are copied unchanged from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["dalaran"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

local ORDER = {
    "Atrexis the Grave Knight", "Lyn the Ignored", "Arcane Anomaly", "Mana Devourer",
    "Mana Elemental", "Unstable Sentinel", "Fel Ancient", "Shade of the Archmage",
}

local stops = {}
for _, name in ipairs(ORDER) do
    local template = byName[name]
    if template then
        local stop = {}
        for k, v in pairs(template) do
            stop[k] = v
        end
        stops[#stops + 1] = stop
    end
end
if #stops ~= #old.stops then
    return -- the generated data changed; keep it untouched rather than drop stops
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" then
        route[k] = v
    end
end
route.stops = stops
route.paths = {
    {kind="main", floor=1029592, t0=0.0, t1=0.4029, pts={0.1875,0.8375,0.3070,0.6404,0.3190,0.6583,0.3229,0.6589,0.3361,0.6428,0.3551,0.6413,0.3607,0.6340,0.4100,0.6339,0.4159,0.6255,0.4193,0.6246,0.4276,0.6123,0.4371,0.6120,0.4403,0.6105,0.4462,0.6020,0.4486,0.6012,0.4502,0.5983,0.4503,0.5844,0.4543,0.5694,0.4757,0.5374,0.4852,0.5374,0.4930,0.5473,0.4972,0.5504,0.5114,0.5505,0.5138,0.5533,0.5175,0.5535,0.5216,0.5577,0.5272,0.5577,0.5331,0.5489,0.5332,0.5189,0.5367,0.5130,0.5664,0.5509,0.5814,0.5622,0.5997,0.5695,0.6213,0.5728,0.6462,0.5721,0.6871,0.5665,0.7030,0.5617,0.7354,0.5461}},
    {kind="main", floor=1029591, t0=0.4029, t1=0.4323, pts={0.5449,0.7545,0.5449,0.7590,0.5509,0.7680,0.5499,0.8039,0.5359,0.8249,0.5349,0.8293,0.5319,0.8338,0.5319,0.8368}},
    {kind="main", floor=1029591, t0=0.4323, t1=0.5551, pts={0.5319,0.8368,0.5319,0.8323,0.5240,0.8204,0.5230,0.8099,0.5090,0.7874,0.5080,0.7769,0.5010,0.7665,0.5010,0.7590,0.5040,0.7545,0.5050,0.7425,0.5020,0.7186,0.4980,0.6916,0.4930,0.6677,0.4880,0.6482,0.4770,0.6407,0.4671,0.6362,0.4541,0.6347,0.4461,0.6467,0.4391,0.6587,0.4331,0.6677,0.4371,0.6856,0.4401,0.7036,0.4361,0.7201,0.4271,0.7320,0.4182,0.7305,0.4142,0.7260}},
    {kind="main", floor=1029591, t0=0.5551, t1=0.7538, pts={0.4142,0.7260,0.4182,0.7305,0.4271,0.7320,0.4361,0.7201,0.4401,0.7036,0.4371,0.6856,0.4331,0.6677,0.4251,0.6587,0.4132,0.6437,0.4092,0.6257,0.4072,0.5988,0.4132,0.5763,0.4242,0.5569,0.4391,0.5329,0.4541,0.5090,0.4691,0.4880,0.4870,0.4701,0.5090,0.4641,0.5339,0.4641,0.5589,0.4656,0.5838,0.4671,0.6048,0.4701,0.6257,0.4686,0.6437,0.4686,0.6557,0.4686,0.6647,0.4835,0.6667,0.4925,0.6737,0.5030}},
    {kind="main", floor=1029591, t0=0.7538, t1=0.7971, pts={0.6737,0.5030,0.6677,0.4955,0.6657,0.4865,0.6567,0.4746,0.6457,0.4746,0.6287,0.4746,0.6208,0.4626,0.6188,0.4491,0.6188,0.4326,0.6158,0.4222,0.6148,0.4192}},
    {kind="main", floor=1029591, t0=0.7971, t1=0.8717, pts={0.6148,0.4192,0.6108,0.4311,0.6108,0.4521,0.6128,0.4656,0.6048,0.4850,0.6058,0.5000,0.5978,0.5045,0.5729,0.5030,0.5599,0.5045,0.5519,0.5045,0.5409,0.5060,0.5379,0.5090,0.5299,0.5225,0.5240,0.5344,0.5230,0.5464,0.5190,0.5539,0.5180,0.5539}},
    {kind="main", floor=1029591, t0=0.8717, t1=1.0000, pts={0.5180,0.5539,0.5230,0.5464,0.5299,0.5225,0.5379,0.5090,0.5519,0.5045,0.5589,0.4820,0.5599,0.4611,0.5569,0.4431,0.5519,0.4401,0.5499,0.4386,0.5389,0.4251,0.5339,0.4251,0.5200,0.4207,0.5050,0.4177,0.5050,0.3802,0.5070,0.2994,0.5130,0.2201}},
    {kind="side", floor=1029592, title="Lyn the Ignored", pts={0.5371,0.5124,0.5358,0.5139,0.5199,0.5139,0.5165,0.5096,0.5084,0.5090,0.5078,0.4793,0.5090,0.4742,0.5370,0.4307,0.5441,0.4302,0.5533,0.4164,0.5575,0.4157,0.5614,0.4103,0.5665,0.4172,0.5704,0.4170,0.5973,0.3768,0.5995,0.3702,0.6006,0.3611,0.6006,0.3227,0.6029,0.3142,0.6083,0.3063,0.6107,0.3045,0.6154,0.3043,0.6207,0.2963,0.6251,0.2929,0.6410,0.2923,0.6715,0.2451,0.6752,0.2322,0.6881,0.2128,0.6945,0.2106,0.7000,0.2022,0.7000,0.1945,0.6918,0.1821,0.6859,0.1801,0.6836,0.1830}},
}

ns.DefaultRoutes["dalaran"] = route
