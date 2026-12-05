-- Xius Instances: Sunken Temple route override (stairway split, statue order, balcony trolls, wings).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Floor 1 (The Temple of Atal'Hakkar): entrance corridor south to the junction above the Pit of Sacrifice, then
--   two separate stairways side by side: WEST (x 0.477) down to the Pit of Refuse, EAST (x 0.523) up to the Upper Sanctum.
-- Floor 2 (The Pit of Refuse): one transition only (north stairs, back up to Floor 1). The 6 statues are walked in
--   activation order South -> North -> Southwest -> Southeast -> Northwest -> Northeast, then Atal'alarion.
-- Floor 3 (The Upper Sanctum): the 6 trolls stand on the inner balconies round the central pit
--   (NE Zul'Lor, E Mijan, SE Zolo, SW Gasher, W Loro, NW Hukku), the route circles them, drops into the pit
--   (Dreamscythe, Weaver), visits the east wing (Jammal'an & Ogom), the optional west wing (Avatar of Hakkar, cyan
--   side path) and ends in the southern corridor (Morphaz, Hazzas, Shade of Eranikus).
-- Coordinates are in the addon's map space (centre of every floor is x = 0.5). Pins, translations and encounter ids
-- are copied from the generated route; only positions, order and notes change.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["sunkentemple"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

-- name plus optional position override (x, y) and balcony label
local ORDER = {
    { name = "Atal'alarion" },
    { name = "Zul'Lor", x = 0.5737, y = 0.4062, balcony = "NE balcony" },
    { name = "Mijan", x = 0.59, y = 0.455, balcony = "East balcony" },
    { name = "Zolo", x = 0.5737, y = 0.5038, balcony = "SE balcony" },
    { name = "Gasher", x = 0.4263, y = 0.5038, balcony = "SW balcony" },
    { name = "Loro", x = 0.41, y = 0.455, balcony = "West balcony" },
    { name = "Hukku", x = 0.4263, y = 0.4062, balcony = "NW balcony" },
    { name = "Dreamscythe", x = 0.485, y = 0.465 },
    { name = "Weaver", x = 0.515, y = 0.445 },
    { name = "Jammal'an the Prophet" },
    { name = "Avatar of Hakkar" },
    { name = "Morphaz" },
    { name = "Hazzas" },
    { name = "Shade of Eranikus" },
}

local stops = {}
for _, spec in ipairs(ORDER) do
    local template = byName[spec.name]
    if template then
        local stop = {}
        for k, v in pairs(template) do
            stop[k] = v
        end
        if spec.x and spec.y then
            stop.x, stop.y = spec.x, spec.y
        end
        if spec.balcony then
            stop.note = "Atal'ai troll mini-boss on the " .. spec.balcony .. " of the central ring. Kill all 6 trolls (Zul'Lor NE, Mijan E, Zolo SE, Gasher SW, Loro W, Hukku NW) to drop Jammal'an's barrier. Balcony assignments can rotate between runs."
        elseif spec.name == "Dreamscythe" or spec.name == "Weaver" then
            stop.note = "Drop down from the balcony ring into the central pit; Dreamscythe and Weaver patrol it together. Fight away from the hole in the middle (Wing Flap)."
        end
        stops[#stops + 1] = stop
    end
end
if #stops ~= #old.stops then
    return -- the generated data changed; keep it untouched rather than drop stops
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "notes" and k ~= "links" then
        route[k] = v -- header, the 6 statue events (steps 1-6 in activation order), ...
    end
end
route.stops = stops

route.paths = {
    -- Floor 1: entrance corridor south to the junction, then west along the Pit of Sacrifice rim to the WEST stairway (down)
    {kind="main", floor=220, t0=0.0000, t1=0.0646, pts={0.5,0.1171,0.4998,0.1217,0.4951,0.1294,0.4951,0.1371,0.4971,0.1411,0.498,0.1693,0.501,0.1777,0.501,0.2,0.5,0.222,0.5,0.255,0.5,0.275,0.5,0.345,0.477,0.345}},
    -- Floor 2: down the north stairs, ring walk in activation order S -> N -> SW -> SE -> NW -> NE, jump to Atal'alarion, back up
    {kind="main", floor=1022202, t0=0.0646, t1=0.4939, pts={0.5,0.275,0.5,0.32,0.5011,0.3554,0.465,0.37,0.4412,0.4072,0.43,0.46,0.4414,0.5098,0.465,0.55,0.5,0.562,0.535,0.55,0.5601,0.51,0.57,0.46,0.5596,0.4063,0.54,0.37,0.5011,0.3554,0.465,0.37,0.4412,0.4072,0.43,0.46,0.4414,0.5098,0.465,0.55,0.5,0.562,0.535,0.55,0.5601,0.51,0.57,0.46,0.5596,0.4063,0.54,0.37,0.5011,0.3554,0.465,0.37,0.4412,0.4072,0.465,0.37,0.5011,0.3554,0.54,0.37,0.5596,0.4063,0.52,0.42,0.5001,0.4561,0.5,0.38,0.5,0.34,0.5,0.32,0.5,0.275}},
    -- Floor 1: back at the west stairway, across the junction to the EAST stairway (up)
    {kind="main", floor=220, t0=0.4939, t1=0.5057, pts={0.477,0.345,0.5,0.345,0.523,0.345}},
    -- Floor 3: six balcony trolls round the ring, drop into the pit, east wing, then the southern corridor
    {kind="main", floor=1022203, t0=0.5057, t1=1.0000, pts={0.5176,0.1391,0.5,0.18,0.5,0.24,0.5,0.3,0.54,0.345,0.5737,0.4062,0.59,0.455,0.5737,0.5038,0.545,0.5286,0.5,0.54,0.455,0.5286,0.4263,0.5038,0.41,0.455,0.4263,0.4062,0.462,0.435,0.485,0.465,0.515,0.445,0.5297,0.4427,0.6,0.42,0.7,0.45,0.7588,0.4568,0.7,0.455,0.6,0.425,0.5297,0.4477,0.5,0.468,0.4785,0.4925,0.4785,0.5412,0.494,0.584,0.5,0.6323,0.5,0.7194,0.4932,0.8463,0.4932,0.8873,0.5231,0.8653,0.5856,0.8682,0.6112,0.8872,0.6273,0.8697,0.6588,0.8741,0.6641,0.8741}},
    -- Optional west wing (Sanctum of the Fallen God): Avatar of Hakkar, from the central pit.
    {kind="side", floor=1022203, title="Avatar of Hakkar", pts={0.5,0.4392,0.4948,0.4398,0.4652,0.4841,0.4567,0.4866,0.4308,0.5239,0.4213,0.5242,0.4169,0.5299,0.3998,0.5485,0.3693,0.5898,0.347,0.6056,0.3358,0.6178,0.2924,0.6208,0.2645,0.6278,0.2335,0.5811,0.2334,0.5437,0.243,0.5244,0.2518,0.5185,0.2559,0.4826,0.2482,0.4628,0.2393,0.451}},
}

route.notes = {
    {floor=220, x=0.5, y=0.2, text="Entrance corridor: south to the junction above the Pit of Sacrifice. West stairway (left) goes down to The Pit of Refuse (statues + Atal'alarion) first; then the east stairway (right) goes up to The Upper Sanctum."},
    {floor=1022202, x=0.5, y=0.48, text="Light the statues S -> N -> SW -> SE -> NW -> NE, then Atal'alarion spawns at the altar. Jump into the pit from the north rim, not the center hole, then take the north stairs back up."},
    {floor=1022203, x=0.5176, y=0.1391, text="Arrival from the east stairway. Kill all 6 Atal'ai trolls on the inner balconies (Zul'Lor, Mijan, Zolo, Gasher, Loro, Hukku) to drop Jammal'an's barrier."},
    {floor=1022203, x=0.7588, y=0.4268, text="East wing (Lair of the Chosen, pink room): Jammal'an the Prophet and Ogom the Wretched."},
    {floor=1022203, x=0.2393, y=0.421, text="West wing (Sanctum of the Fallen God, blue room): Avatar of Hakkar, optional summon."},
    {floor=1022203, x=0.6641, y=0.8441, text="Southern corridor (Chamber of the Dreamer, green room): Morphaz & Hazzas, then Shade of Eranikus."},
    {floor=1022203, x=0.6953, y=0.9078, text="The Essence Font appears after the Shade of Eranikus (quest)."},
}

-- Two separate stairways on Floor 1 (side by side) and a single way back on Floors 2 and 3.
route.links = {
    {floor=220, x=0.477, y=0.345, to=1022202, forward=true, label="West stairway: down to The Pit of Refuse"},
    {floor=220, x=0.523, y=0.345, to=1022203, forward=true, label="East stairway: up to The Upper Sanctum"},
    {floor=1022202, x=0.5, y=0.275, to=220, forward=false, label="Up to The Temple of Atal'Hakkar"},
    {floor=1022203, x=0.5176, y=0.1391, to=220, forward=false, label="Back to The Temple of Atal'Hakkar"},
}

ns.DefaultRoutes["sunkentemple"] = route
