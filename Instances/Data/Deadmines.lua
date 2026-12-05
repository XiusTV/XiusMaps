-- Xius Instances: Deadmines route override (Ironclad Cove stop order and path legs).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Ironclad Cove order: 5 Mr. Smite -> 6 Cookie (optional, east dock) -> 7 Captain Greenskin -> 8 Edwin VanCleef.
-- Smite walks the long outer cove walkway (west side, round the south, back up the east side) to the
-- dock, Cookie is the optional dock stop, then the group boards the ship (Greenskin) and finishes at VanCleef.
-- Pins, translations, notes and encounter ids are copied unchanged from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["deadmines"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

-- Floor 1 stops keep their order; Ironclad Cove is re-ordered.
local ORDER = {
    "Rhahk'Zor", "Miner Johnson", "Sneed's Shredder", "Gilnid",
    "Mr. Smite", "Cookie", "Captain Greenskin", "Edwin VanCleef",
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
    {kind="main", floor=291, t0=0.017, t1=0.5431, pts={0.2894,0.1004,0.2885,0.1189,0.2849,0.1296,0.2822,0.1317,0.2671,0.1338,0.2556,0.1385,0.2498,0.1450,0.2471,0.1518,0.2506,0.2184,0.2578,0.2587,0.2582,0.2698,0.2423,0.3487,0.2452,0.3579,0.2529,0.3717,0.2821,0.4104,0.2976,0.4279,0.3026,0.4374,0.3039,0.4510,0.3024,0.4640,0.2966,0.4891,0.2887,0.5132,0.2871,0.5275,0.2916,0.5417,0.3063,0.5615,0.3477,0.6010,0.3667,0.6132,0.3739,0.6146,0.4534,0.5891,0.4633,0.5889,0.4682,0.5930,0.4728,0.6112,0.4766,0.6390,0.4765,0.6519,0.4745,0.6629,0.4674,0.6796,0.4396,0.7258,0.4348,0.7415,0.4339,0.7581,0.4348,0.7882,0.4369,0.8043,0.4418,0.8133,0.4626,0.8348,0.5070,0.8671,0.5712,0.8737,0.5926,0.8820,0.6315,0.9037,0.6459,0.9071,0.6509,0.9057,0.6512,0.8919,0.6457,0.8692,0.6398,0.8539,0.6259,0.8309,0.6193,0.8128,0.6151,0.7891,0.6118,0.7435,0.6091,0.7310,0.6042,0.7190,0.5973,0.7076,0.5752,0.6772,0.5687,0.6602,0.5651,0.6413,0.5651,0.6368,0.5681,0.6267,0.5832,0.6050,0.5963,0.5937,0.6002,0.5924,0.6100,0.5935,0.6144,0.5883,0.6168,0.5741,0.6127,0.5475,0.6099,0.5080}},
    {kind="main", floor=292, t0=0.5431, t1=0.9163, pts={0.1194,0.6804,0.1181,0.6413,0.1196,0.6190,0.1235,0.6062,0.1381,0.5931,0.1523,0.5882,0.1922,0.5829,0.2285,0.5669,0.2510,0.5522,0.2752,0.5328,0.3443,0.4834,0.3688,0.4760,0.3975,0.4764,0.4076,0.4731,0.4149,0.4589,0.4215,0.4275,0.4299,0.3020,0.4332,0.2810,0.4374,0.2653,0.4479,0.2453,0.4653,0.2202,0.4856,0.2013,0.5057,0.1894,0.5149,0.1866,0.5245,0.1895,0.5422,0.2066,0.5432,0.2089,0.5424,0.2191,0.5542,0.2547,0.5560,0.2676,0.5551,0.2807,0.5515,0.2940,0.5451,0.3075,0.5359,0.3339,0.5330,0.3467,0.5287,0.3823,0.5276,0.4113,0.5295,0.4455,0.5327,0.4652,0.5397,0.4886,0.5483,0.5062,0.5578,0.5209,0.5631,0.5006,0.5616,0.4746,0.5488,0.4231,0.5465,0.4038,0.5476,0.3744,0.5518,0.3440,0.5552,0.3314,0.5606,0.3233,0.5643,0.3224,0.5674,0.3252}},
    {kind="main", floor=292, t0=0.9163, t1=0.9562, pts={0.5674,0.3252,0.6019,0.3731,0.6055,0.3763,0.6758,0.4012}},
    {kind="main", floor=292, t0=0.9562, t1=1.0000, pts={0.6758,0.4012,0.6450,0.4040,0.6180,0.3900,0.6055,0.3765,0.6051,0.3895,0.6067,0.4487}},
    {kind="side", floor=291, title="Miner Johnson", pts={0.4652,0.5885,0.4637,0.5827,0.4694,0.5693,0.4764,0.5357,0.4801,0.5238,0.4862,0.5120,0.4961,0.5039,0.5069,0.4991,0.5266,0.5019}},
}

ns.DefaultRoutes["deadmines"] = route
