-- Xius Instances: Gnomeregan route override (all four floors).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Stops 1-7 in order: Grubbis, Viscous Fallout, Electrocutioner 6000, Crowd Pummeler 9-60,
-- Dark Iron Ambassador (rare), Techbot (rare, optional), Mekgineer Thermaplugg.
-- Floor 1 now leaves through the Clean Zone to the Dormitory stairs (the old diamond floating in the middle
-- of the Hall of Gears and its matching arrow on floor 2 are gone). Floor 2 enters from those stairs, walks to
-- Viscous Fallout, the long curved tunnel, round the south side of the Launch Bay ring to the Electrocutioner,
-- and back round the outer walkway to the south-east side corridor down to the Launch Bay.
-- Pins, translations, notes and encounter ids are copied unchanged from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

local old = ns.DefaultRoutes["gnomeregan"]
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
    "Grubbis", "Viscous Fallout", "Electrocutioner 6000", "Crowd Pummeler 9-60",
    "Dark Iron Ambassador", "Techbot", "Mekgineer Thermaplugg",
}

-- Techbot is new: a rare/optional pin on the Tinkers' Court path between the Ambassador and Thermaplugg.
byName["Techbot"] = {
    kind = "rare", floor = 229, x = 0.2780, y = 0.5460, name = "Techbot",
    note = "Rare, optional: wanders the Engineering Labs on the way to Thermaplugg; position approximate",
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
if #stops ~= #old.stops + 1 then
    return -- the generated data changed; keep it untouched rather than drop stops
end

local route = {}
for k, v in pairs(old) do
    if k ~= "paths" and k ~= "stops" and k ~= "notes" and k ~= "links" then
        route[k] = v
    end
end
route.stops = stops
route.paths = {
    {kind="main", floor=226, t0=0.0000, t1=0.2358, pts={0.6444,0.2739,0.6356,0.3049,0.6218,0.3437,0.6095,0.3679,0.5919,0.3964,0.5848,0.4134,0.5838,0.4246,0.5850,0.4850,0.5815,0.5246,0.5734,0.5683,0.5717,0.5888,0.5729,0.6075,0.5770,0.6243,0.5913,0.6524,0.6061,0.6728,0.6331,0.6977,0.6448,0.7050,0.6604,0.7064,0.7204,0.6993,0.7379,0.6933,0.7700,0.6735,0.7300,0.6970,0.7110,0.7010,0.6600,0.7060,0.6450,0.7050,0.6380,0.7020,0.6060,0.6730,0.5910,0.6550,0.5850,0.6550,0.5200,0.6550,0.4450,0.6450,0.4320,0.6700,0.4250,0.6950,0.4000,0.7080,0.3750,0.7150,0.4100,0.7650,0.4450,0.8150,0.5000,0.8150,0.5450,0.8150}},
    {kind="main", floor=227, t0=0.2358, t1=0.2765, pts={0.7090,0.6600,0.7350,0.6600,0.7600,0.6600,0.7620,0.6000,0.7620,0.5350,0.7589,0.4900,0.7589,0.4599}},
    {kind="main", floor=227, t0=0.2765, t1=0.4628, pts={0.7589,0.4599,0.7317,0.4677,0.6593,0.4747,0.6194,0.4720,0.5937,0.4733,0.5747,0.4767,0.5637,0.4814,0.5560,0.4900,0.5494,0.5119,0.5397,0.5677,0.5356,0.6096,0.5262,0.6610,0.5187,0.6714,0.5084,0.6799,0.4945,0.6859,0.4820,0.6883,0.4536,0.6878,0.4383,0.6852,0.4050,0.6800,0.3700,0.6900,0.3450,0.7300,0.3250,0.7900,0.3000,0.8220,0.2600,0.8350,0.2200,0.8380,0.1800,0.8350,0.1500,0.8150,0.1320,0.7750,0.1260,0.7350,0.1280,0.6900,0.1380,0.6450,0.1470,0.6490,0.1670,0.6600,0.1960,0.6700,0.2370,0.6800,0.2443,0.6798}},
    {kind="main", floor=227, t0=0.4628, t1=0.5551, pts={0.2443,0.6798,0.2370,0.6800,0.1960,0.6720,0.1670,0.6640,0.1470,0.6600,0.1280,0.6900,0.1200,0.7400,0.1280,0.8000,0.1500,0.8380,0.1900,0.8550,0.2400,0.8580,0.2900,0.8520,0.3200,0.8450,0.3550,0.8650,0.3800,0.8500,0.4050,0.8250}},
    {kind="main", floor=228, t0=0.5551, t1=0.7697, pts={0.3096,0.3206,0.3162,0.3550,0.3295,0.3944,0.3639,0.4740,0.3689,0.4915,0.3688,0.4996,0.3661,0.5090,0.3483,0.5445,0.3441,0.5587,0.3445,0.5675,0.3468,0.5749,0.3728,0.6281,0.3750,0.6402,0.3592,0.8089,0.3586,0.8424,0.3624,0.8611,0.3674,0.8671,0.3815,0.8737,0.4473,0.8819,0.4761,0.8898,0.4938,0.8900,0.5051,0.8840,0.5103,0.8730,0.5131,0.8583,0.5179,0.7723,0.5252,0.7255,0.5258,0.7035,0.5217,0.6905,0.5151,0.6894,0.5060,0.6971,0.4941,0.7130}},
    {kind="main", floor=229, t0=0.7697, t1=1.0000, pts={0.7168,0.7766,0.7135,0.7773,0.7117,0.7877,0.7078,0.7937,0.7003,0.7981,0.6890,0.7995,0.6723,0.8204,0.6632,0.8257,0.6258,0.8660,0.6191,0.8719,0.6106,0.8756,0.5964,0.8594,0.5618,0.8036,0.5485,0.7868,0.5371,0.7906,0.5170,0.8118,0.5081,0.8163,0.4993,0.8154,0.4954,0.8124,0.4871,0.8006,0.4523,0.7292,0.4344,0.7051,0.3979,0.6866,0.3150,0.6500,0.2900,0.6370,0.2821,0.6305,0.2794,0.6263,0.2765,0.6145,0.2761,0.5801,0.2782,0.5465,0.2833,0.5039,0.2993,0.4065,0.3123,0.2962}},
}

-- Notes: drop the "Jump down onto the gear" hint that belonged to the removed diamond.
route.notes = {}
for _, note in ipairs(old.notes or {}) do
    if not (note.floor == 226 and note.x and note.x > 0.55 and note.x < 0.57 and note.y and note.y > 0.49 and note.y < 0.50) then
        route.notes[#route.notes + 1] = note
    end
end

route.links = {
    {floor=226, x=0.5450, y=0.8150, to=227, label="v"},
    {floor=227, x=0.7090, y=0.6600, to=226, label="^"},
    {floor=227, x=0.4050, y=0.8250, to=228, label="v"},
    {floor=228, x=0.3096, y=0.3206, to=227, label="^"},
    {floor=228, x=0.4941, y=0.7130, to=229, label="v"},
}

ns.DefaultRoutes["gnomeregan"] = route
