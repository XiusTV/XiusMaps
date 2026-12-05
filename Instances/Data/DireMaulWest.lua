-- Xius Instances: Dire Maul West route override (stop order, Arcane Pylon events, courtyard tunnel).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Floors: 1 = Capital Gardens, 2 = Court of the Highborne, 3 = Prison of Immol'Thar.
-- Real boss positions are untouched (Illyanna on the SW upper terrace and Tendris in the central courtyard on
-- Floor 1, Kalendris and Tsu'zee in the Court of the Highborne on Floor 2).
--
-- Route:  east entrance -> Pylon (east courtyard) -> 1 Illyanna Ravenoak -> NW stairs up to Floor 2
--         -> 2 Magister Kalendris -> 3 Tsu'zee (rare, on the way back up) -> back down to Floor 1
--         -> Pylon (north terrace) -> Pylon (south terrace) -> 4 Tendris Warpwood
--         -> tunnel in the inner central courtyard (NW, 0.305 / 0.455) down to Floor 3
--         -> Pylon (south ring) -> 5 Immol'thar -> Pylon (NE ring, before the Athenaeum ramp) -> 6 Prince Tortheldrin
--         (7 Lord Hel'nurath is the optional warlock stop.)
-- The five Arcane Pylons are un-numbered event diamonds (3 on Floor 1, none on Floor 2, 2 on Floor 3).
-- Pins, translations and encounter ids are copied from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["diremaul_west"]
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
    "Illyanna Ravenoak", "Magister Kalendris", "Tsu'zee", "Tendris Warpwood",
    "Immol'thar", "Prince Tortheldrin", "Lord Hel'nurath",
}

local NOTES = {
    ["Illyanna Ravenoak"] = "Southwest upper terrace of Capital Gardens. Enter from the east, clear the Arcane Pylon in the east courtyard on the way, kill Illyanna, then follow the west edge north to the stairs up to the Court of the Highborne.",
    ["Magister Kalendris"] = "Court of the Highborne library hall (Floor 2). Walk down the hall to him; optional rare Tsu'zee is on the way back up the west side.",
    ["Tsu'zee"] = "Optional rare in the Court of the Highborne upper library, on the way back to the stairs down to Capital Gardens.",
    ["Tendris Warpwood"] = "Capital Gardens central courtyard. After the north and south terrace Arcane Pylons are cleared, pull him here; he calls nearby ancients. Then take the tunnel in the inner (northwest) courtyard down into the Prison of Immol'Thar.",
    ["Immol'thar"] = "Prison of Immol'Thar center pit. Disable the Arcane Pylons on the outer prison ring (south and north-east) first; the central barrier drops once all five pylons are down.",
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
        stops[#stops + 1] = stop
    end
end
if #stops ~= #old.stops then
    return -- the generated data changed; keep it untouched rather than drop stops
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "events" and k ~= "notes" and k ~= "links" then
        route[k] = v
    end
end
route.stops = stops

route.paths = {
    -- Floor 1: entrance -> Pylon (east courtyard) -> 1 Illyanna (SW upper terrace) -> up the west edge to the NW stairs
    {kind="main", floor=236, t0=0.0000, t1=0.2913, pts={0.9307,0.7174,0.9209,0.745,0.9095,0.7643,0.9047,0.7685,0.8931,0.772,0.8751,0.7681,0.8613,0.7564,0.8517,0.7409,0.8435,0.7195,0.8341,0.6863,0.8229,0.6632,0.81,0.6496,0.7917,0.6384,0.7241,0.6116,0.709,0.6067,0.7,0.64,0.68,0.69,0.64,0.74,0.58,0.79,0.52,0.81,0.4866,0.7756,0.4771,0.8009,0.46,0.8172,0.4285,0.8309,0.3955,0.8397,0.3712,0.8504,0.3644,0.841,0.3284,0.834,0.2801,0.8188,0.249,0.8051,0.2183,0.7864,0.2127,0.7799,0.2087,0.7794,0.2037,0.7617,0.2003,0.7498,0.1952,0.7076,0.1907,0.5742,0.1912,0.3248,0.1931,0.2745,0.199,0.2425,0.212,0.2178,0.2266,0.1977}},
    -- Floor 2: stairs -> down the library hall to 2 Kalendris -> back up past 3 Tsu'zee -> stairs
    {kind="main", floor=237, t0=0.2913, t1=0.4092, pts={0.3848,0.1362,0.3848,0.1435,0.3804,0.2269,0.3716,0.3221,0.3656,0.3572,0.3553,0.3958,0.3473,0.4156,0.3404,0.4228,0.3354,0.4454,0.3346,0.4173,0.3297,0.3991,0.326,0.3683,0.3229,0.3099,0.3258,0.2558,0.3291,0.216,0.335,0.2156,0.3419,0.2019,0.3652,0.173,0.3848,0.1362}},
    -- Floor 1: back down -> Pylon (north terrace) -> Pylon (south terrace) -> 4 Tendris -> inner courtyard tunnel
    {kind="main", floor=236, t0=0.4092, t1=0.6965, pts={0.2266,0.1977,0.2315,0.2141,0.236,0.2193,0.2527,0.2257,0.3076,0.2266,0.3713,0.2044,0.4133,0.2214,0.4356,0.2302,0.4559,0.2423,0.4662,0.2519,0.4725,0.2627,0.4773,0.294,0.4785,0.3724,0.4785,0.45,0.4785,0.55,0.4776,0.6336,0.473,0.6464,0.4906,0.7201,0.4866,0.7756,0.4771,0.8009,0.46,0.8172,0.4285,0.8309,0.3955,0.8397,0.3712,0.8504,0.3955,0.8437,0.4285,0.8349,0.46,0.8212,0.4811,0.8049,0.4906,0.7756,0.4946,0.7201,0.4776,0.6436,0.4785,0.55,0.45,0.51,0.3897,0.5199,0.3502,0.5268,0.3441,0.5295,0.3318,0.531,0.325,0.5,0.315,0.47,0.305,0.455}},
    -- Floor 3: Prison of Immol'Thar -> Pylon (south ring) -> 5 Immol'thar -> Pylon (NE ring) -> 6 Tortheldrin
    {kind="main", floor=238, t0=0.6965, t1=1.0000, pts={0.7672,0.3984,0.7263,0.4011,0.7188,0.4035,0.7068,0.4135,0.7023,0.4212,0.6957,0.4427,0.6841,0.5345,0.6745,0.56,0.6713,0.5641,0.6585,0.5715,0.616,0.5867,0.5985,0.5999,0.5883,0.6111,0.5466,0.6697,0.4738,0.7866,0.4551,0.807,0.4715,0.7859,0.4683,0.7713,0.4683,0.752,0.4868,0.5701,0.4897,0.5083,0.4874,0.485,0.4752,0.4242,0.467,0.4003,0.4584,0.3917,0.4474,0.3923,0.4262,0.4053,0.4091,0.4248,0.3985,0.443,0.3826,0.4785,0.3521,0.5637,0.3477,0.5727,0.3521,0.5681,0.3542,0.5692,0.3749,0.5554,0.4365,0.5272,0.4614,0.5112,0.4876,0.4863,0.5285,0.4304,0.5833,0.3479,0.6115,0.2671,0.616,0.2296}},
}

-- Arcane Pylons: un-numbered event diamonds.
route.events = {
    {id="dmw_pylon_east", floor=236, x=0.709, y=0.6067, name="Arcane Pylon (East Courtyard)", kind="pylon",
      note="Destroy the surrounding mana elementals to disable this Arcane Pylon (east courtyard of Capital Gardens, on the way to Illyanna)."},
    {id="dmw_pylon_north", floor=236, x=0.3713, y=0.2044, name="Arcane Pylon (North Terrace)", kind="pylon",
      note="Destroy the surrounding mana elementals to disable this Arcane Pylon (north terrace of Capital Gardens, after coming back down from the Court of the Highborne)."},
    {id="dmw_pylon_south", floor=236, x=0.3712, y=0.8504, name="Arcane Pylon (South Terrace)", kind="pylon",
      note="Destroy the surrounding mana elementals to disable this Arcane Pylon (south terrace of Capital Gardens)."},
    {id="dmw_pylon_prison_south", floor=238, x=0.4551, y=0.807, name="Arcane Pylon (Prison South Ring)", kind="pylon",
      note="Destroy the surrounding mana elementals to disable this Arcane Pylon (south part of the Prison of Immol'Thar outer ring)."},
    {id="dmw_pylon_prison_ne", floor=238, x=0.5285, y=0.4304, name="Arcane Pylon (Prison Northeast Ring)", kind="pylon",
      note="Destroy the surrounding mana elementals to disable this Arcane Pylon (north-east part of the outer ring, right before the ramp up to the Athenaeum). With all five down, Immol'thar's barrier drops."},
}

route.notes = {
    {floor=236, x=0.4865, y=0.5262, text="Shen'dralar Ancient (quest The Madness Within)."},
    {floor=236, x=0.305, y=0.455, text="Inner courtyard tunnel (northwest): the way down into the Prison of Immol'Thar after Tendris."},
    {floor=236, x=0.2266, y=0.1977, text="Northwest doorway/stairs up to the Court of the Highborne (after Illyanna); come back down here afterwards."},
    {floor=238, x=0.4693, y=0.3645, text="Outer prison ring: clear the remaining arcane elementals before pulling Immol'thar."},
}

route.links = {
    {floor=236, x=0.2266, y=0.1977, to=237, forward=true, label="Stairs to Court of the Highborne"},
    {floor=237, x=0.3848, y=0.1362, to=236, forward=false, label="Return to Capital Gardens"},
    {floor=236, x=0.305, y=0.455, to=238, forward=true, label="Tunnel down to Prison of Immol'Thar"},
    {floor=238, x=0.7672, y=0.3984, to=236, forward=false, label="Return to Capital Gardens"},
}

ns.DefaultRoutes["diremaul_west"] = route
