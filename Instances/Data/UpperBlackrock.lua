-- Xius Instances: Upper Blackrock Spire route override (clear Floor 1 / Floor 2 labels, entrance marker, Floor 3 order).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stop numbers in route order (pins keep their real positions on the floor art):
--   Floor 2 Hall of Binding : 1 Pyroguard Emberseer, 2 Solakar Flamewreath (optional)
--   Floor 3 Blackrock Spire : 3 Jed Runewatcher (optional rare), 4 Goraluk Anvilcrack (optional),
--                             5 Warchief Rend Blackhand, 6 The Beast, 7 Lord Valthalak (optional),
--                             8 General Drakkisath
-- Floor 1 (Dragonspire Hall) has no bosses: it only carries the green Instance Entrance marker and the way to Floor 2.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["upperblackrock"]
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
    { name = "Pyroguard Emberseer" },
    { name = "Solakar Flamewreath" },
    { name = "Jed Runewatcher", kind = "optional",
        note = "Optional rare in the Hall of Blackhand, reached by the hallway east of the stairs." },
    { name = "Goraluk Anvilcrack",
        note = "Optional: the forge room just off the hallway. Pull him back toward the hallway before you go on to Blackrock Stadium." },
    { name = "Warchief Rend Blackhand" },
    { name = "The Beast" },
    { name = "Lord Valthalak" },
    { name = "General Drakkisath" },
}

local stops = {}
for _, spec in ipairs(ORDER) do
    local template = byName[spec.name]
    if template then
        local stop = {}
        for k, v in pairs(template) do
            stop[k] = v
        end
        if spec.kind then
            stop.kind = spec.kind
        end
        if spec.note then
            stop.note = spec.note
        end
        stops[#stops + 1] = stop
    end
end
if #stops ~= #old.stops then
    return -- the generated data changed; keep it untouched
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "links" and k ~= "events" then
        route[k] = v
    end
end
route.stops = stops

route.paths = {
    -- Floor 1 Dragonspire Hall: entrance portal -> locked door -> stairs to the Hall of Binding
    {kind="main", floor=1002295, t0=0.0000, t1=0.1017, pts={0.3711,0.2972,0.3666,0.2501,0.3669,0.2387,0.366,0.2308,0.3639,0.2262,0.3538,0.215,0.3522,0.211,0.3428,0.1686,0.3369,0.1522,0.331,0.1402,0.3255,0.1356,0.3141,0.1352,0.3082,0.138,0.3027,0.1435}},
    -- Floor 2 Hall of Binding: 1 Pyroguard Emberseer -> 2 Solakar Flamewreath -> stairs up to the Hall of Blackhand
    {kind="main", floor=1002296, t0=0.1017, t1=0.2839, pts={0.3018,0.1786,0.3015,0.2399,0.2999,0.2739,0.3018,0.2988,0.3098,0.3575,0.3138,0.3613,0.3206,0.3627,0.368,0.3666,0.3753,0.3713,0.376,0.3774,0.3746,0.3869,0.3528,0.3944,0.3407,0.3999,0.333,0.3997,0.3143,0.3895,0.3054,0.3867,0.2984,0.3867,0.291,0.3924}},
    -- Floor 3: hallway east -> 3 Jed Runewatcher -> back to 4 Goraluk Anvilcrack -> Blackrock Stadium 5 Rend Blackhand -> down to The Furnace
    {kind="main", floor=1002297, t0=0.2839, t1=0.7713, pts={0.29,0.3997,0.2862,0.3762,0.2863,0.3586,0.2875,0.3439,0.2888,0.3405,0.2917,0.3377,0.2993,0.3392,0.3019,0.3388,0.303,0.337,0.3048,0.3294,0.3085,0.2906,0.3117,0.2705,0.3157,0.2589,0.3224,0.2534,0.3282,0.2513,0.3353,0.2507,0.3664,0.2523,0.3707,0.2516,0.3664,0.2596,0.3353,0.2584,0.3282,0.2578,0.3282,0.2452,0.3353,0.2446,0.3664,0.2462,0.37,0.248,0.3763,0.2562,0.382,0.2625,0.3881,0.263,0.3997,0.2748,0.4121,0.2825,0.4215,0.2839,0.4354,0.2837,0.4398,0.2826,0.4459,0.2787,0.4611,0.2788,0.4684,0.2818,0.4715,0.285,0.4742,0.2912,0.4768,0.2924,0.4781,0.2919,0.484,0.265,0.484,0.2732,0.4801,0.2742,0.4782,0.2802,0.4761,0.3345,0.4775,0.3513,0.4845,0.3732,0.4877,0.371,0.4925,0.3613,0.5241,0.3591,0.5341,0.3596,0.5378,0.3619,0.5406,0.3661,0.5425,0.3723,0.5443,0.3931,0.5431,0.4113,0.5432,0.4301,0.5441,0.4381,0.5465,0.4473,0.5498,0.4533,0.5634,0.4698,0.5754,0.4714,0.5799,0.4694,0.5844,0.4654,0.589,0.4593,0.6079,0.4244,0.6205,0.3956,0.6313,0.3527,0.6348,0.3104}},
    -- Floor 3: 6 The Beast / 7 Lord Valthalak -> west across the hall -> 8 General Drakkisath
    {kind="main", floor=1002297, t0=0.7713, t1=1.0000, pts={0.6349,0.3102,0.6309,0.3763,0.6264,0.4173,0.6235,0.4319,0.6143,0.4588,0.6093,0.4685,0.6029,0.4763,0.5918,0.4806,0.5753,0.482,0.5619,0.479,0.5383,0.4696,0.5101,0.4641,0.4861,0.4624,0.4664,0.4633,0.4274,0.4609,0.4029,0.4623,0.3922,0.4648,0.3828,0.4704,0.3641,0.4852,0.3462,0.5019}},
}

-- Floor 1 has no boss: mark where you arrive from the dungeon portal.
route.events = {
    {id="ubrs_entrance", floor=1002295, x=0.3711, y=0.2972, kind="entrance", name="Instance Entrance",
      note="Upper Blackrock Spire portal. Dragonspire Hall is only the entry hall: follow the path to the stairs and continue to the Hall of Binding (Floor 2) for Pyroguard Emberseer."},
}

-- Floor transitions: one diamond per hop, each with a clear tooltip.
route.links = {
    {floor=1002295, x=0.3031, y=0.1438, to=1002296, forward=true,
      label="Enter Upper Blackrock Spire -> Continue to Hall of Binding (Floor 2: Pyroguard Emberseer)"},
    {floor=1002296, x=0.3012, y=0.1754, to=1002295, forward=false,
      label="From Dragonspire Hall (Floor 1)"},
    {floor=1002296, x=0.291, y=0.3924, to=1002297, forward=true,
      label="Climb stairs to Hall of Blackhand & Blackrock Stadium (Floor 3)"},
    {floor=1002297, x=0.2895, y=0.403, to=1002296, forward=false,
      label="Return to Hall of Binding (Floor 2)"},
}

ns.DefaultRoutes["upperblackrock"] = route
