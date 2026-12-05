-- Xius Instances: Stratholme Live route override (linear Market Row opening, Timmy on the archway, pins moved inside the walls).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stop numbers in route order (Floor 1 Crusader's Square is the only Live floor with bosses):
--   1 Fras Siabi (Market Row shop)     2 Hearthsinger Forresten (Market Row intersection)
--   3 The Unforgiven (north-east alcove)
--   4 Timmy the Cruel (Crusader's Square archway)
--   5 Malor the Zealous                6 Crimson Hammersmith (optional)
--   7 Cannon Master Willey             8 Archivist Galford
--   9 Grand Crusader Dathrohan / Balnazzar
--   Optional extras (numbered last so the main boss numbers stay in walking order):
--   10 Postmaster Malown (street postbox)   11 Ezra Grimm   12 Skul (rare patrol)

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["stratholme_live"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

-- Each entry copies the generated stop of that name (translations, encounters, notes) and applies the listed changes.
-- "new" is used when the generated route has no such stop.
local ORDER = {
    { name = "Fras Siabi", new = { kind = "boss", floor = 317, x = 0.5728, y = 0.6518,
        note = "Fras Siabi's Smoke Shop on Market Row, west of the main street. Optional Ezra Grimm is just south of him." } },
    { name = "Hearthsinger Forresten", kind = "boss", note = "Market Row intersection (also spawns at the north end of Market Row)." },
    { name = "The Unforgiven" },
    { name = "Timmy the Cruel", x = 0.345, y = 0.325,
        note = "Crusader's Square archway (skull icon) between Market Row and the Scarlet Bastion. Spawns after the courtyard Scarlet packs are cleared." },
    { name = "Malor the Zealous" },
    { name = "Crimson Hammersmith", x = 0.11, y = 0.4942,
        note = "Optional: summoned in The Hoard armory via Blacksmithing Plans (quest Sweet Serenity). Pin sits inside the corridor on the way to Cannon Master Willey." },
    { name = "Cannon Master Willey" },
    { name = "Archivist Galford" },
    { name = "Grand Crusader Dathrohan / Balnazzar" },
    { name = "Postmaster Malown", kind = "optional", x = 0.6144, y = 0.4364,
        note = "Optional: summoned at the third postbox you open on the King's Square / Market Row street (needs Postbox Keys from the Stratholme Courier). This pin marks the street postbox on the main street, not the building." },
    { name = "Ezra Grimm", kind = "optional" },
    { name = "Skul", kind = "rare", x = 0.669, y = 0.63,
        note = "Optional rare patrol on Festival Lane / King's Square, between the Main Gate and Market Row." },
}

local stops = {}
for _, spec in ipairs(ORDER) do
    local stop = {}
    local template = byName[spec.name]
    if template then
        for k, v in pairs(template) do
            stop[k] = v
        end
    elseif spec.new then
        for k, v in pairs(spec.new) do
            stop[k] = v
        end
        stop.name = spec.name
    else
        stop = nil
    end
    if stop then
        if spec.kind then
            stop.kind = spec.kind
        end
        if spec.x and spec.y then
            stop.x, stop.y = spec.x, spec.y
        end
        if spec.note then
            stop.note = spec.note
        end
        stops[#stops + 1] = stop
    end
end
if #stops ~= 12 then
    return -- the generated data changed; keep it untouched
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "notes" then
        route[k] = v
    end
end
route.stops = stops

route.paths = {
    -- Main Gate -> up the main street -> west spur to 1 Fras Siabi and back -> 2 Hearthsinger Forresten -> north-east spur to
    -- 3 The Unforgiven and back -> Crusader's Square archway 4 Timmy -> Scarlet Bastion 5 Malor -> 6 Hammersmith -> 7 Willey
    -- -> 8 Galford -> 9 Dathrohan / Balnazzar
    {kind="main", floor=317, t0=0, t1=1, pts={0.6666,0.8662,0.6644,0.862,0.6639,0.8447,0.6683,0.7127,0.6699,0.6303,0.669,0.5985,0.6668,0.5901,0.6592,0.5813,0.6508,0.5756,0.6285,0.5654,0.6184,0.5564,0.5926,0.5847,0.5834,0.6037,0.5791,0.6167,0.5749,0.6361,0.5734,0.6504,0.5749,0.6361,0.5791,0.6167,0.5834,0.6037,0.5926,0.5847,0.6162,0.5534,0.6067,0.5377,0.6013,0.5234,0.5992,0.5016,0.6024,0.4364,0.6048,0.3431,0.6034,0.3192,0.6056,0.3231,0.6805,0.2486,0.731,0.179,0.6805,0.2486,0.6056,0.3231,0.5975,0.304,0.5783,0.3001,0.5696,0.2918,0.5555,0.2843,0.5496,0.285,0.5485,0.2803,0.5434,0.2757,0.5129,0.2617,0.4975,0.2583,0.4805,0.2594,0.4789,0.2668,0.4783,0.2632,0.4759,0.2608,0.4675,0.2609,0.4627,0.2583,0.4531,0.2586,0.4274,0.2651,0.4219,0.2642,0.4205,0.2612,0.4189,0.2673,0.4141,0.2691,0.4099,0.2745,0.3908,0.2769,0.3704,0.27,0.3519,0.2554,0.3505,0.2629,0.3495,0.2946,0.3444,0.317,0.3346,0.3356,0.319,0.351,0.308,0.3576,0.3038,0.3553,0.2949,0.3428,0.2773,0.3428,0.2636,0.3328,0.2568,0.3325,0.2485,0.3437,0.2438,0.3574,0.2456,0.3734,0.2511,0.3904,0.2553,0.3982,0.2669,0.4096,0.2805,0.4154,0.29,0.4154,0.2947,0.4128,0.2947,0.4141,0.2862,0.4263,0.2652,0.4424,0.2618,0.4505,0.2522,0.4613,0.2396,0.4714,0.2155,0.4956,0.2012,0.5052,0.1992,0.5094,0.1862,0.5231,0.1765,0.5365,0.1702,0.539,0.163,0.5482,0.1614,0.5532,0.1588,0.5551,0.1518,0.5555,0.1444,0.5479,0.1385,0.5355,0.1369,0.5247,0.1201,0.4958,0.1148,0.4938,0.1008,0.4943,0.0972,0.4978,0.0935,0.5158,0.1003,0.5481,0.0988,0.559,0.0899,0.574,0.0795,0.5766,0.0735,0.5815,0.0641,0.5614,0.054,0.545,0.0445,0.5124,0.0437,0.5053,0.039,0.4969,0.0413,0.5215,0.0441,0.5362,0.0648,0.5811,0.0703,0.589,0.0762,0.5925,0.0844,0.589,0.0971,0.5771,0.1035,0.5692,0.1072,0.5606,0.1078,0.5521,0.1047,0.5406,0.1054,0.5338,0.102,0.5176,0.1034,0.5101,0.1091,0.5035,0.1122,0.5035,0.1432,0.5582,0.1509,0.5696,0.1565,0.5682,0.1699,0.556,0.2033,0.5208,0.2064,0.5198,0.2138,0.529,0.2149,0.5378,0.2214,0.554,0.2217,0.5615,0.2171,0.5704,0.2084,0.5804,0.2068,0.5869,0.2124,0.6058,0.2143,0.6186,0.2316,0.674,0.2297,0.6826,0.2174,0.6971,0.2189,0.7076,0.2335,0.7396,0.2413,0.7497,0.251,0.752,0.2732,0.7438,0.2179,0.8034,0.2047,0.8205}},
    -- Optional: Ezra Grimm, just south of Fras Siabi.
    {kind="side", floor=317, title="Ezra Grimm", pts={0.5734,0.6504,0.5728,0.7045}},
}

route.notes = {
    {floor=317, x=0.9131, y=0.3119, text="Locked gate to The Gauntlet: needs the Key to the City (from Magistrate Barthilas on the Undead side)."},
    {floor=317, x=0.69, y=0.3741, text="There are 6 postboxes in the city. Opening them gives extra loot and summons Postmaster Malown at the third."},
    {floor=317, x=0.6666, y=0.8662, text="Main Gate entrance — King's Square / Festival Lane / Market Row into Crusader's Square."},
}

ns.DefaultRoutes["stratholme_live"] = route
