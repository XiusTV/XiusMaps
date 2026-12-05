-- Xius Instances: Lower Blackrock Spire route override (stop order, entrance marker, linear lower floors).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stop numbers in route order (pins keep their real positions on the floor art):
--   Floor 1 Hordemar City : 1 Warosh (optional), 2 Highlord Omokk, 3 Spirestone Battle Lord / Butcher (rare),
--                           down diamond to Tazz'Alor.
--   Tazz'Alor             : 4 Shadow Hunter Vosh'gajin
--   Skitterweb Tunnels    : 5 War Master Voone (optional Mor Grayhoof summon), 6 Mother Smolderweb, 7 Crystal Fang (rare)
--   Hall of Blackhand     : 8 Urok Doomhowl (Tribute Pile / Roughshod Pike event)
--   Halycon's Lair        : 9 Quartermaster Zigris, 10 Halycon, 11 Gizrul the Slavener, 12 Bannok Grimaxe (rare, optional)
--   Chamber of Battle     : 13 Overlord Wyrmthalak (final boss, on its own floor so the return never merges with Floor 1)
-- Event pins on Floor 1: the green Instance Entrance marker and the Roughshod Pike (eastern ogre mound).
-- Pins, translations and encounter ids are copied from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["lowerblackrock"]
if type(old) ~= "table" or type(old.stops) ~= "table" then
    return
end

local byName = {}
for _, stop in ipairs(old.stops) do
    if stop.name then
        byName[stop.name] = stop
    end
end

-- Spirestone rares share one pin so nothing stacks on Omokk; it sits clear of his platform.
local RARES = "Spirestone Battle Lord / Spirestone Butcher"

local ORDER = {
    { name = "Warosh", new = { kind = "optional", floor = 252, x = 0.6101, y = 0.429,
        note = "Optional patrol on the northern Hordemar balcony, just after the entrance ramp." } },
    { name = "Highlord Omokk" },
    { name = RARES, new = { kind = "rare", floor = 252, x = 0.4966, y = 0.5771,
        note = "Optional rares between Omokk and the stairs down: Spirestone Butcher and Spirestone Battle Lord (Spirestone Lord Magus patrols here too). One shared pin so nothing stacks on Omokk." } },
    { name = "Shadow Hunter Vosh'gajin" },
    { name = "War Master Voone", note = "Skitterweb Tunnels, first boss after the stairs down from Tazz'Alor. Optional: Mor Grayhoof can be summoned on Tazz'Alor (see the map note) before you descend." },
    { name = "Mother Smolderweb" },
    { name = "Crystal Fang", x = 0.6545, y = 0.7163, note = "Optional rare: patrols the spider cave next to Mother Smolderweb." },
    { name = "Urok Doomhowl", note = "Hall of Blackhand, at the Tribute Pile. The Roughshod Pike event (pin on Floor 1) belongs to this summon." },
    { name = "Quartermaster Zigris", note = "The Storehouse (Rookery lower barracks) on the way to Halycon's Lair. Required for a full LBRS clear." },
    { name = "Halycon" },
    { name = "Gizrul the Slavener" },
    { name = "Bannok Grimaxe", note = "Optional rare in the Hall of Blackhand, near the stairs down. Skip him if you only want the main route." },
    { name = "Overlord Wyrmthalak", note = "Final boss. Take the ramp up from Halycon's Lair into the Chamber of Battle." },
    { name = "Ghok Bashguud" },
    { name = "Bijou" },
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
    elseif spec.name == "Crystal Fang" or spec.name == RARES then
        stop = nil
    else
        stop = nil
    end
    if stop then
        if spec.x and spec.y then
            stop.x, stop.y = spec.x, spec.y
        end
        if spec.note then
            stop.note = spec.note
        end
        if spec.alt then
            stop.alt = spec.alt
        end
        stops[#stops + 1] = stop
    end
end
-- Old stops that were merged into the shared Spirestone pin (Butcher and the Battle Lord / Lord Magus pin) are dropped on purpose.
if #stops ~= 15 then
    return -- the generated data changed; keep it untouched
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "notes" and k ~= "links" and k ~= "events" then
        route[k] = v
    end
end
route.stops = stops

route.paths = {
    -- Floor 1 Hordemar City: entrance ramp -> 1 Warosh -> Roughshod Pike -> 2 Omokk -> 3 Spirestone rares -> down diamond to Tazz'Alor
    {kind="main", floor=252, t0=0.0000, t1=0.2729, pts={0.5352,0.3895,0.54,0.415,0.5455,0.4235,0.5532,0.4275,0.5729,0.4312,0.6101,0.429,0.631,0.4298,0.6622,0.4345,0.6659,0.4409,0.6664,0.4464,0.6653,0.4694,0.6663,0.5054,0.673,0.5755,0.672,0.6085,0.668,0.6442,0.6601,0.6387,0.6574,0.635,0.6554,0.6299,0.6512,0.6091,0.6489,0.6049,0.6459,0.6027,0.633,0.6005,0.5655,0.5813,0.5395,0.5783,0.4983,0.5773,0.428,0.5836,0.4027,0.588,0.3857,0.5886,0.414,0.5842,0.4727,0.5827,0.4912,0.5794,0.4961,0.5761,0.5063,0.5488,0.5123,0.537,0.5193,0.5276,0.5266,0.5208,0.5345,0.5164,0.5418,0.5148,0.5693,0.5154}},
    -- Tazz'Alor: ring walk to 4 Shadow Hunter Vosh'gajin, then east to the Skitterweb stairs
    {kind="main", floor=250, t0=0.2729, t1=0.3733, pts={0.5693,0.5154,0.585,0.5959,0.6016,0.6285,0.602,0.6336,0.5868,0.6405,0.5804,0.6413,0.5574,0.6381,0.5471,0.6329,0.5412,0.6318,0.5365,0.6351,0.531,0.6428,0.5289,0.6494,0.5292,0.6538,0.5322,0.6647,0.5419,0.6873,0.5482,0.6944,0.5556,0.6964,0.555,0.6977,0.5707,0.6955,0.579,0.706,0.5822,0.7082,0.5987,0.7125,0.6094,0.7174}},
    -- Skitterweb Tunnels: 5 War Master Voone (out and back) -> 6 Mother Smolderweb / 7 Crystal Fang -> west exit
    {kind="main", floor=251, t0=0.3733, t1=0.5884, pts={0.6094,0.7174,0.585,0.5959,0.5787,0.5915,0.5721,0.594,0.5658,0.6032,0.5608,0.6148,0.5582,0.6274,0.5518,0.6274,0.5499,0.6116,0.5459,0.5995,0.526,0.5544,0.5234,0.549,0.53,0.5574,0.5499,0.6025,0.5539,0.6146,0.5558,0.6304,0.5622,0.6304,0.5648,0.6178,0.5698,0.6062,0.5761,0.597,0.5827,0.5945,0.589,0.5989,0.6134,0.7204,0.6094,0.7174,0.6224,0.725,0.6287,0.7308,0.6272,0.7362,0.622,0.7391,0.6211,0.7408,0.6153,0.7386,0.5978,0.7326,0.5755,0.7326,0.567,0.735,0.5542,0.7454,0.536,0.7492,0.5161,0.7431,0.505,0.7415,0.498,0.7379}},
    -- Hordemar City: up from Skitterweb to the Hall of Blackhand ramp
    {kind="main", floor=252, t0=0.5884, t1=0.6203, pts={0.498,0.7379,0.492,0.7265,0.4812,0.7101,0.4762,0.6991,0.4663,0.6712,0.459,0.6413}},
    -- Hall of Blackhand: 8 Urok Doomhowl (Tribute Pile) -> stairs down to Halycon's Lair
    {kind="main", floor=253, t0=0.6203, t1=0.7117, pts={0.459,0.6413,0.455,0.611,0.4552,0.6083,0.449,0.5949,0.4488,0.5767,0.4512,0.5447,0.4508,0.5452,0.434,0.5904,0.4296,0.6102,0.4263,0.6562,0.4294,0.7118,0.4268,0.7438}},
    -- Halycon's Lair / Rookery: 9 Zigris -> 10 Halycon -> 11 Gizrul -> up the ramp to the Chamber of Battle
    {kind="main", floor=254, t0=0.7117, t1=0.9381, pts={0.4268,0.7438,0.4252,0.7732,0.4229,0.7819,0.4304,0.8067,0.4647,0.8067,0.4858,0.8024,0.4988,0.8063,0.5118,0.8073,0.5187,0.8106,0.5256,0.8199,0.5316,0.8362,0.5394,0.8432,0.5201,0.8053,0.4938,0.7969,0.4487,0.798,0.4202,0.7952,0.4071,0.7956,0.3947,0.7978,0.3866,0.8033,0.3833,0.8087,0.3815,0.8159,0.3782,0.8392,0.3831,0.8234,0.3918,0.8077,0.4073,0.7815,0.414,0.7761,0.4026,0.7722,0.3957,0.7541,0.3882,0.7407,0.3814,0.7344,0.3649,0.7289,0.3562,0.7211,0.3496,0.7107,0.346,0.698,0.3462,0.6865,0.3531,0.6738,0.3628,0.6682,0.3699,0.6491,0.3801,0.6087,0.3905,0.6023,0.4044,0.6053,0.4132,0.6034,0.4297,0.6032}},
    -- Chamber of Battle: 13 Overlord Wyrmthalak (final boss, its own floor so it never merges with the opening loop)
    {kind="main", floor=255, t0=0.9381, t1=1.0000, pts={0.4297,0.6032,0.4499,0.6059,0.4993,0.6064,0.5217,0.6103,0.546,0.6169,0.5595,0.6229,0.5753,0.6387,0.5806,0.6415,0.5832,0.6406,0.5881,0.6341,0.5896,0.6301,0.5896,0.6221,0.5844,0.6125,0.5758,0.6093}},
    -- How you walk in from the Hall of Blackhand to the entrance ramp.
    {kind="side", floor=253, title="Entrance approach (Hall of Blackhand)", pts={0.3683,0.4224,0.3777,0.427,0.3795,0.4296,0.3855,0.4781,0.3972,0.4803,0.4036,0.4754,0.4077,0.4639,0.413,0.4576,0.434,0.4461,0.4634,0.4351,0.4836,0.4219,0.5018,0.3985,0.5146,0.3746,0.5221,0.3675,0.5308,0.3684,0.5352,0.3895}},
}

-- Floor 1 event pins: the green entrance marker (where the dungeon starts) and the Roughshod Pike.
route.events = {
    {id="lbrs_entrance", floor=252, x=0.5352, y=0.3895, kind="entrance", name="Instance Entrance",
      note="You arrive here from the Hall of Blackhand entry bridge. Hordemar City is straight ahead."},
    {id="lbrs_pike", floor=252, x=0.6901, y=0.5755, kind="event", name="Roughshod Pike",
      note="Eastern side of Floor 1. Part of the Urok Doomhowl summon event (Tribute Pile, Hall of Blackhand)."},
}

route.notes = {
    {floor=253, x=0.5238, y=0.3401, text="Vaelan (quest)."},
    {floor=250, x=0.5137, y=0.5857, text="Mor Grayhoof (summonable)."},
    {floor=250, x=0.6379, y=0.4293, text="Bijou's Belongings (quest)."},
}

-- Floor transitions: one clear diamond per hop, with explicit tooltips.
route.links = {
    {floor=252, x=0.5693, y=0.5154, to=250, forward=true, label="Down to Shadow Hunter Vosh'gajin & Tazz'Alor (Floor 2)"},
    {floor=250, x=0.5693, y=0.5154, to=252, forward=false, label="Return to Hordemar City"},
    {floor=250, x=0.6094, y=0.7174, to=251, forward=true, label="Down into Skitterweb Tunnels"},
    {floor=251, x=0.5944, y=0.7074, to=250, forward=false, label="Return to Tazz'Alor"},
    {floor=251, x=0.498, y=0.7379, to=252, forward=true, label="Up to Hordemar City (on to the Hall of Blackhand)"},
    {floor=252, x=0.498, y=0.7379, to=251, forward=false, label="Down to Skitterweb Tunnels"},
    {floor=252, x=0.459, y=0.6413, to=253, forward=true, label="Into Hall of Blackhand"},
    {floor=253, x=0.459, y=0.6413, to=252, forward=false, label="Return to Hordemar City"},
    {floor=253, x=0.4268, y=0.7438, to=254, forward=true, label="Into Halycon's Lair / Rookery"},
    {floor=254, x=0.4268, y=0.7438, to=253, forward=false, label="Return to Hall of Blackhand"},
    {floor=254, x=0.4297, y=0.6032, to=255, forward=true, label="Up to Overlord Wyrmthalak (Chamber of Battle)"},
    {floor=255, x=0.4297, y=0.6032, to=254, forward=false, label="Return to Halycon's Lair"},
}

ns.DefaultRoutes["lowerblackrock"] = route
