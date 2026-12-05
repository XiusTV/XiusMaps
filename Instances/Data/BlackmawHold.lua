-- Xius Instances: Blackmaw Hold route override (boss order and corridor paths).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Progression (map levels in brackets): Blackmaw Hold [Floor 1] has the Festering Grotto and Blackmaw Groove;
-- the Depths of the Fallen Grove [Floor 2] reach the Depths of the Elders; then the Depths of the Burrow [Floor 3]
-- and the Depths of Forbidden Magic [Floor 4].
--   1 Withermaw (Festering Grotto)  -> 2 Bonesnout the Unbroken (Bonesnout's Thicket, over the eastern bridge)
--   -> 3 Impaan the Imprisoner (Blackmaw Groove) -> back over the bridge into the Fallen Grove diamond
--   -> 4 Unbound Spirit (east tunnel off the 4-way) -> 5 Elder Shaman Bloodmane (north tunnel, Depths of the Elders)
--   -> back down the south-west tunnel to the Burrow diamond -> 6 Blackmaw Behemoth -> drop-down hole
--   -> 7 Varrox Bleakhoof (final, Forbidden Magic).
-- The two rares come last (8, 9) so the boss numbers above stay 1-7.
-- Every path point follows the painted corridors, the log bridge and the cave mouths of the floor art.
-- Pins, translations and encounter ids are copied from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["blackmawhold"]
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
    "Withermaw", "Bonesnout the Unbroken", "Impaan the Imprisoner", "Unbound Spirit",
    "Elder Shaman Bloodmane", "Blackmaw Behemoth", "Varrox Bleakhoof",
    "Moontouched Wanderer", "Gortek the Apprentice",
}

local NOTES = {
    ["Withermaw"] = "First boss, at the west end of the Festering Grotto by the pond. The cave mouth is north of Blackmaw Groove; the grotto is a dead end, so come back out the same way.",
    ["Bonesnout the Unbroken"] = "Patrols Bonesnout's Thicket south of the eastern log bridge; shielded until the four Legashi Ritualists are dead.",
    ["Impaan the Imprisoner"] = "In the middle of the thorn ring in Blackmaw Groove (south-west of the bridge). Afterwards walk back up and over the eastern bridge to the Depths of the Fallen Grove.",
    ["Unbound Spirit"] = "Depths of the Fallen Grove: the east tunnel off the 4-way intersection leads to the big wooden hut. Talk to the friendly furbolg Elder Bramblesnap to start the fight.",
    ["Elder Shaman Bloodmane"] = "In the green glowing hall of the Depths of the Elders, up the north tunnel from the 4-way. Kill the Devotees around him first and interrupt his Chain Lightning. Return down the south-west tunnel to the Burrow afterwards.",
}

local stops = {}
for _, name in ipairs(ORDER) do
    local template = byName[name]
    if template then
        local stop = {}
        for k, v in pairs(template) do
            stop[k] = v
        end
        if NOTES[name] then
            stop.note = NOTES[name]
        end
        if name == "Impaan the Imprisoner" then
            stop.kind = "boss" -- part of the main progression now (was an optional side stop)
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
        route[k] = v -- header, notes and links stay as generated
    end
end
route.stops = stops

route.paths = {
    -- Floor 1: entrance -> Blackmaw Stillwater shore -> Festering Grotto mouth
    {kind="main", floor=1029741, t0=0.0000, t1=0.0610, pts={0.207,0.6706,0.2423,0.6118,0.2661,0.5623,0.2723,0.5515,0.2871,0.5307,0.2972,0.5214,0.3097,0.513,0.369,0.4863,0.3873,0.4744,0.3985,0.4608,0.4128,0.4396,0.4302,0.4107,0.4814,0.3192}},
    -- Festering Grotto: 1 Withermaw and back out
    {kind="main", floor=1029742, t0=0.0610, t1=0.2776, pts={0.5137,0.8009,0.5182,0.8009,0.5199,0.7994,0.5468,0.7993,0.5565,0.785,0.5648,0.7842,0.5736,0.7628,0.5807,0.7628,0.5863,0.7672,0.6151,0.7656,0.6688,0.6854,0.6689,0.6755,0.6708,0.6704,0.671,0.6649,0.6758,0.6568,0.6757,0.6151,0.6449,0.5686,0.6412,0.5675,0.6185,0.5335,0.6161,0.5327,0.6122,0.5272,0.6063,0.5268,0.5956,0.5111,0.5814,0.5095,0.5787,0.5066,0.4222,0.5066,0.411,0.4994,0.4022,0.4975,0.391,0.4808,0.3876,0.4789,0.3636,0.4788,0.36,0.4744,0.3226,0.4744,0.3195,0.4703,0.3156,0.4699,0.3082,0.4627,0.2445,0.4627,0.2346,0.4769,0.2445,0.4627,0.3082,0.4627,0.3156,0.4699,0.3195,0.4703,0.3226,0.4744,0.36,0.4744,0.3636,0.4788,0.3895,0.4789,0.4022,0.4975,0.4091,0.4979,0.4222,0.5066,0.5787,0.5066,0.5804,0.5081,0.6,0.5086,0.6176,0.532,0.6412,0.5675,0.6449,0.5686,0.6756,0.6148,0.6758,0.6568,0.671,0.6649,0.6708,0.6704,0.6689,0.6755,0.6689,0.685,0.6151,0.7656,0.5863,0.7672,0.5807,0.7628,0.5736,0.7628,0.5648,0.7842,0.5565,0.785,0.5468,0.7993,0.5199,0.7994,0.5182,0.8009}},
    -- Floor 1: grotto mouth -> eastern bridge -> 2 Bonesnout -> back over the bridge -> Blackmaw Groove, 3 Impaan -> back up -> bridge -> east entrance diamond
    {kind="main", floor=1029741, t0=0.2776, t1=0.4382, pts={0.4814,0.3192,0.4814,0.36,0.488,0.43,0.5,0.49,0.53,0.525,0.575,0.538,0.66,0.536,0.655,0.56,0.6387,0.5769,0.652,0.563,0.668,0.541,0.575,0.543,0.54,0.563,0.5,0.598,0.47,0.648,0.4307,0.7116,0.4739,0.643,0.5037,0.593,0.5436,0.558,0.575,0.534,0.66,0.532,0.745,0.532,0.7812,0.5095}},
    -- Depths of the Fallen Grove: entrance -> west gate (Burrow diamond on the way) -> 4-way -> east tunnel -> 4 Unbound Spirit -> back -> north tunnel to the Elders diamond
    {kind="main", floor=1029743, t0=0.4382, t1=0.6791, pts={0.3145,0.9605,0.3164,0.957,0.3145,0.9244,0.3172,0.9197,0.3232,0.9014,0.3223,0.8585,0.317,0.8443,0.307,0.8302,0.3024,0.8322,0.2892,0.8504,0.2804,0.8508,0.2755,0.8577,0.2587,0.8681,0.2465,0.8712,0.2408,0.8741,0.2357,0.8741,0.2311,0.877,0.2079,0.8753,0.1859,0.8424,0.1823,0.8325,0.175,0.8216,0.1717,0.8095,0.168,0.8036,0.168,0.7853,0.1631,0.7685,0.162,0.7542,0.1572,0.7344,0.1572,0.7209,0.1531,0.7055,0.151,0.7008,0.1156,0.6492,0.1133,0.6422,0.1136,0.5983,0.1212,0.5872,0.1288,0.587,0.1329,0.5828,0.139,0.5798,0.1549,0.5798,0.1757,0.5901,0.1837,0.5973,0.1906,0.5976,0.2035,0.6126,0.2125,0.6261,0.2181,0.6389,0.2262,0.651,0.2384,0.6617,0.2411,0.6619,0.2472,0.6676,0.2504,0.6691,0.2594,0.6691,0.2628,0.6648,0.2672,0.6647,0.2697,0.6676,0.2755,0.6705,0.2867,0.672,0.2969,0.6574,0.32,0.67,0.342,0.662,0.356,0.64,0.364,0.61,0.366,0.57,0.364,0.54,0.359,0.52,0.3576,0.5082,0.3737,0.5154,0.3839,0.5067,0.3964,0.5006,0.4152,0.4873,0.4288,0.4756,0.4393,0.4644,0.465,0.4448,0.4843,0.4205,0.4901,0.4201,0.4955,0.4153,0.4998,0.4087,0.5004,0.405,0.5062,0.3992,0.5114,0.3915,0.5175,0.3746,0.5215,0.3567,0.5225,0.3256,0.5238,0.3216,0.5297,0.3133,0.538,0.3149,0.5414,0.3192,0.5458,0.3191,0.5477,0.3164,0.5492,0.3098,0.5547,0.3031,0.5532,0.3128,0.5517,0.3194,0.5498,0.3221,0.5454,0.3222,0.542,0.3179,0.5337,0.3163,0.5278,0.3246,0.5265,0.3286,0.5255,0.3597,0.5215,0.3776,0.5154,0.3945,0.5102,0.4022,0.5044,0.408,0.5038,0.4117,0.4995,0.4183,0.4941,0.4231,0.4883,0.4235,0.469,0.4478,0.4433,0.4674,0.4328,0.4786,0.4192,0.4903,0.4004,0.5036,0.3879,0.5097,0.3777,0.5184,0.3576,0.5082,0.3576,0.5082,0.3574,0.4995,0.3477,0.4771,0.3438,0.4533,0.3447,0.4295,0.3525,0.3937,0.3536,0.3779,0.3547,0.3732,0.3594,0.366}},
    -- Depths of the Elders: east diamond -> 5 Elder Shaman Bloodmane -> back to the east diamond
    {kind="main", floor=1029744, t0=0.6791, t1=0.8358, pts={0.7119,0.3411,0.7196,0.3411,0.7264,0.334,0.7265,0.2989,0.7094,0.2729,0.7067,0.2615,0.6887,0.2344,0.6855,0.2161,0.6834,0.1843,0.663,0.1524,0.64,0.1523,0.6324,0.1616,0.6136,0.1898,0.6085,0.2066,0.6055,0.2216,0.6055,0.2571,0.6008,0.2648,0.6005,0.2707,0.5977,0.2754,0.5977,0.2981,0.5948,0.3043,0.5785,0.3045,0.569,0.3075,0.559,0.3075,0.5446,0.3119,0.5326,0.3119,0.5309,0.3133,0.5013,0.3133,0.4938,0.3163,0.4594,0.3163,0.4349,0.3523,0.4307,0.3531,0.4349,0.3573,0.4594,0.3213,0.4938,0.3213,0.5013,0.3183,0.5309,0.3183,0.5326,0.3169,0.5446,0.3169,0.559,0.3125,0.569,0.3125,0.5785,0.3095,0.5948,0.3093,0.5977,0.3031,0.5977,0.2804,0.6005,0.2757,0.6008,0.2698,0.6055,0.2621,0.6055,0.2266,0.6085,0.2116,0.6136,0.1948,0.6324,0.1666,0.64,0.1573,0.663,0.1574,0.6834,0.1893,0.6855,0.2211,0.6887,0.2394,0.7067,0.2665,0.7094,0.2779,0.7265,0.3039,0.7264,0.339,0.7196,0.3461,0.7119,0.3461}},
    -- Depths of the Fallen Grove: Elders diamond -> north tunnel -> 4-way -> south-west tunnel to the Burrow diamond
    {kind="main", floor=1029743, t0=0.8358, t1=0.8843, pts={0.3594,0.366,0.3587,0.3732,0.3576,0.3779,0.3565,0.3937,0.3487,0.4295,0.3478,0.4533,0.3517,0.4771,0.3614,0.4995,0.3616,0.5082,0.3664,0.5153,0.3624,0.5153,0.3596,0.522,0.366,0.54,0.368,0.57,0.366,0.61,0.358,0.64,0.344,0.664,0.32,0.671,0.2969,0.6574}},
    -- Depths of the Burrow: arrival -> 6 Blackmaw Behemoth -> drop-down hole
    {kind="main", floor=1029745, t0=0.8843, t1=0.9629, pts={0.5547,0.7218,0.5528,0.7172,0.5517,0.7059,0.5498,0.7022,0.5499,0.6913,0.5758,0.6521,0.58,0.6396,0.5811,0.6334,0.581,0.5975,0.5787,0.591,0.5521,0.5511,0.538,0.5389,0.5243,0.5312,0.5189,0.5232,0.5186,0.5203,0.5197,0.5137,0.5233,0.5082,0.5244,0.5031,0.5245,0.4833,0.5283,0.4768,0.5284,0.4438,0.5555,0.4043,0.5557,0.397,0.5596,0.3904,0.5596,0.375,0.5644,0.3644,0.5644,0.3443,0.5549,0.3296,0.5547,0.3238,0.5633,0.3106,0.5635,0.2901,0.5695,0.2812,0.5787,0.2811,0.5804,0.2826,0.5946,0.2841,0.6024,0.2955,0.6063,0.2958,0.6107,0.2987,0.6256,0.2987,0.6329,0.2885,0.65,0.2884,0.6523,0.2855}},
    -- Depths of Forbidden Magic: 7 Varrox Bleakhoof (final)
    {kind="main", floor=1029746, t0=0.9629, t1=1.0000, pts={0.4004,0.4378,0.4017,0.4363,0.4615,0.4363,0.4642,0.4392,0.4967,0.4407,0.4984,0.4422,0.5084,0.4422,0.515,0.4392,0.524,0.4392,0.5284,0.445,0.537,0.4452,0.5436,0.4548,0.5451,0.4614,0.5504,0.4694,0.5517,0.4746,0.5519,0.5126,0.5643,0.5313,0.5656,0.5375,0.5693,0.5434,0.5697,0.5525,0.5787,0.5661,0.582,0.5681}},
    -- Rare, not in every run: south of Bonesnout.
    {kind="side", floor=1029741, title="Moontouched Wanderer", pts={0.6387,0.5769,0.668,0.675}},
}

ns.DefaultRoutes["blackmawhold"] = route

-- Bosses tab: list the guide bosses in the same 1-7 order as the route pins.
local guide = ns.DungeonGuides and ns.DungeonGuides["blackmawhold"]
if type(guide) == "table" and type(guide.bosses) == "table" then
    local GUIDE_ORDER = {
        "Withermaw", "Bonesnout the Unbroken", "Impaan the Imprisoner", "Unbound Spirit",
        "Elder Shaman Bloodmane", "Blackmaw Behemoth", "Varrox Bleakhoof",
    }
    local bossByName = {}
    for _, boss in ipairs(guide.bosses) do
        bossByName[boss.name] = boss
    end
    local sorted = {}
    for _, name in ipairs(GUIDE_ORDER) do
        if bossByName[name] then
            sorted[#sorted + 1] = bossByName[name]
        end
    end
    if #sorted == #guide.bosses then
        guide.bosses = sorted
        local summary = {}
        for _, boss in ipairs(sorted) do
            summary[#summary + 1] = "Defeat " .. boss.name
        end
        guide.routeSummary = summary
    end
end
