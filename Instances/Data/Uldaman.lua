-- Xius Instances: Uldaman route override (stop order, Revelosh -> Lost Dwarves legs, vault marker).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stop order:
--   Floor 1 (Hall of the Keepers): 1 Revelosh -> 2 The Lost Dwarves -> 3 Ironaya -> 4 Obsidian Sentinel
--                                  -> 5 Ancient Stone Keeper -> 6 Galgann Firehammer -> 7 Grimlok
--   Floor 2 (Khaz'goroth's Seat):  8 Archaedas -> 9 Ancient Treasure & Discs of Norgannon (optional, light-blue ring)
--
-- Every path point below is taken from the generated route (which follows the game's own corridors), so the
-- lines only run along real hallways. Revelosh is reached first from the entrance, the group then walks back
-- out of his hall and down the Dig Two corridor to the Lost Dwarves, and returns up the same corridor to
-- carry on west to Ironaya. The retrace legs are drawn a hair apart so the out-and-back stays readable.
-- Pins, translations, notes and encounter ids are copied unchanged from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["uldaman"]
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
    "Revelosh", "The Lost Dwarves", "Ironaya", "Obsidian Sentinel",
    "Ancient Stone Keeper", "Galgann Firehammer", "Grimlok", "Archaedas",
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

-- 9: optional vault marker at the end of the orange path in the rear vault chamber of Khaz'goroth's Seat.
stops[#stops + 1] = {
    kind = "optional", floor = 231, x = 0.5037, y = 0.3307,
    name = "Ancient Treasure & Discs of Norgannon",
    note = "Optional, after Archaedas: loot the Ancient Treasure chest in the rear vault chamber and click the Discs of Norgannon",
}

-- Keep the route header (id, builtin, source, ...), notes and links; the old Discs note is replaced by stop 9.
local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "notes" then
        route[k] = v
    end
end
route.stops = stops

local notes = {}
for _, n in ipairs(old.notes or {}) do
    if not (n.floor == 231 and n.text == "Disks of Norgannon") then
        notes[#notes + 1] = n
    end
end
route.notes = notes

route.paths = {
    -- Floor 1: entrance -> out and back to 1 Revelosh -> down the Dig Two corridor to 2 Lost Dwarves
    -- -> back up the corridor, past Revelosh's hall and west along the cross-hall to Ironaya and the rest.
    {kind="main", floor=230, t0=0, t1=0.9039, pts={
        0.6757,0.7242,0.665,0.729,0.6613,0.7337,0.6582,0.7418,0.6547,0.7613,0.6536,0.8127,0.651,0.8148,0.6295,0.8179,0.6254,0.8162,0.6224,0.8129,0.6201,0.8034,0.6194,0.7656,0.6186,0.7587,0.616,0.7524,0.6022,0.7496,0.5833,0.7505,0.5761,0.7537,0.5715,0.7596,
        -- into Revelosh's hall (stop 1)
        0.5677,0.7601,0.5558,0.7551,0.5372,0.7304,0.5339,0.7242,
        -- back out of the hall, drawn slightly beside the way in
        0.5402,0.7274,0.5588,0.7521,0.5707,0.7571,
        -- down the Dig Two corridor to the Lost Dwarves (stop 2)
        0.5696,0.7657,0.5689,0.796,0.5692,0.828,0.5707,0.8443,0.5739,0.8489,0.5866,0.8593,0.5922,0.866,0.5961,0.8734,0.5978,0.8804,0.5959,0.8963,0.5864,0.9176,0.5838,0.9217,
        -- back up the corridor, past Revelosh's hall and west along the cross-hall
        0.5932,0.906,0.5963,0.8904,0.5968,0.8772,0.5959,0.8722,0.5916,0.8632,0.5849,0.8558,0.5753,0.85,0.5714,0.8452,0.5701,0.8308,0.5693,0.7815,0.5674,0.7741,0.5689,0.7635,0.5677,0.7601,0.5558,0.7551,0.5372,0.7304,0.5287,0.7242,0.5223,0.7245,0.5121,0.7279,0.4417,0.7304,0.441,0.7324,0.4376,0.7307,0.4266,0.731,0.4217,0.7287,0.4127,0.7343,0.4018,0.7352,0.3874,0.7397,0.3787,0.7351,0.373,0.7343,0.3847,0.7292,0.4245,0.7197,0.4365,0.7154,0.4406,0.7114,0.4434,0.7033,0.4425,0.699,0.4366,0.6864,0.4267,0.6712,0.4123,0.6575,0.3716,0.6397,0.3624,0.6341,0.3611,0.6318,0.3602,0.622,0.361,0.5895,0.3565,0.5711,0.3447,0.5565,0.3349,0.548,0.3306,0.547,0.325,0.549,0.3141,0.563,0.2935,0.5939,0.2914,0.5948,0.2963,0.5799,0.3039,0.5664,0.3159,0.5493,0.3261,0.5389,0.3313,0.5372,0.3375,0.5386,0.3441,0.544,0.3559,0.5578,0.3593,0.5585,0.3621,0.5563,0.3651,0.5431,0.3673,0.508,0.37,0.5007,0.3733,0.4979,0.3941,0.4884,0.4162,0.4828,0.4591,0.4839,0.4677,0.4826,0.4709,0.4793,0.4739,0.4723,0.4758,0.4588,0.476,0.4469,0.4729,0.4384,0.4662,0.432,0.4628,0.4309,0.449,0.4124,0.4245,0.414,0.4178,0.4117,0.4149,0.4058,0.4137,0.3893,0.4098,0.3717,0.408,0.367,0.4042,0.3627,0.3965,0.3683,0.3807,0.3883,0.3735,0.3919,0.3696,0.3918,0.3558,0.3842,0.325,0.353,0.3089,0.3466,0.287,0.3441,0.2808,0.3401,0.2687,0.3244,0.2753,0.3315,0.2846,0.3379,0.2959,0.341,0.3009,0.3407,0.3084,0.336,0.3125,0.3266,0.3135,0.3209,0.3123,0.3014,0.3039,0.278,0.3015,0.2621,0.2978,0.252,0.2912,0.2437,0.28,0.2401,0.2658,0.2416,0.2595,0.2445,0.243,0.2589,0.2379,0.2615,0.2244,0.2611,0.2351,0.2626,0.242,0.2597,0.2557,0.2441,0.2618,0.2338,0.2702,0.2232,0.276,0.218,0.2804,0.217,0.2921,0.2254,0.326,0.2655,0.3377,0.2742,0.3764,0.2953,0.3875,0.3028,0.3979,0.3143,0.4081,0.3285,0.4135,0.3333,0.4158,0.3341,0.4244,0.3308,0.45,0.3119,0.4563,0.3053,0.4594,0.2998,0.4594,0.2915,0.4501,0.2613,0.4181,0.171,0.4001,0.112,0.3966,0.0948,0.3974,0.0861,0.4063,0.0773,0.4267,0.0649,0.4406,0.0599,0.4461,0.0603,0.4512,0.0645,0.493,0.1988,0.4927,0.2026,0.4886,0.2098,0.483,0.214}},
    -- Floor 2: from the stairs up to 8 Archaedas, then on to the vault chamber and 9 Ancient Treasure & Discs.
    {kind="main", floor=231, t0=0.9039, t1=1, pts={0.6738,0.59,0.6395,0.6089,0.6087,0.6226,0.5944,0.6264,0.589,0.6242,0.5543,0.5116,0.5219,0.4133,0.51,0.3702,0.5037,0.3307}},
}

ns.DefaultRoutes["uldaman"] = route
