-- Xius Instances: Blackrock Depths route presets (four built-in routes).
-- Loaded after Data\DefaultRoutes.lua so it replaces the generated entry and survives a regeneration.
--
-- Floor 1 = Detention Block (242), Floor 2 = Shadowforge City (243).
-- Presets (the Route tab shows a Route Preset dropdown, the first one is the default):
--   completionist  Full clear of everything, Emperor last.
--   emperor        Skips the Detention Block, Black Anvil and Hall of Crafting.
--   lavajump       Black Anvil, then the lava jump to the Molten Core attunement.
--   jailbreak      Marshal Windsor escort (Jail Break!) and the way back out.
-- Every preset has its own stop list, so step numbers run 1..N for that preset only.
-- Pin names, portraits, translations and encounter ids are copied from the generated route.

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

ns.DefaultRoutes = ns.DefaultRoutes or {}

-- Stop templates taken from the generated Blackrock Depths route (by English name).
local templates = {}
do
    local old = ns.DefaultRoutes["blackrockdepths"]
    local list = {}
    if old then
        if old.stops then
            list = { old }
        else
            list = old.routes or old
        end
    end
    for _, route in ipairs(list) do
        for _, stop in ipairs(route.stops or {}) do
            if stop.name and not templates[stop.name] then
                templates[stop.name] = stop
            end
        end
    end
end

-- Copy a template stop and apply the changes for this preset (position, floor, kind, note).
local function Pin(name, over)
    local stop = {}
    local template = templates[name]
    if template then
        for k, v in pairs(template) do
            stop[k] = v
        end
    end
    stop.name = name
    if over then
        if over.note then
            for _, suffix in ipairs(ns.LOCALE_SUFFIXES or { "DE", "FR", "ES", "PT", "RU", "KO", "CN", "TW" }) do
                stop["note" .. suffix] = nil
            end
        end
        for k, v in pairs(over) do
            stop[k] = v
        end
    end
    return stop
end

ns.DefaultRoutes["blackrockdepths"] = {
  id = "default",
  builtin = true,
  source = "Xius Maps Blackrock Depths presets",
  routes = {
    {
      id = "completionist",
      name = "Completionist (Default)",
      builtin = true,
      source = "Xius Maps Blackrock Depths presets",
      summary = "Full clear: Detention Block, Ring of Law, Shadowforge City, the Black Anvil and Hall of Crafting, then the Emperor.",
      paths = {
      {kind="main", floor=242, t0=0.0000, t1=0.1256, pts={0.3333,0.7889,0.3543,0.7665,0.3583,0.7560,0.3583,0.7410,0.3553,0.7051,0.3543,0.6722,0.3503,0.6422,0.3613,0.6437,0.3723,0.6572,0.3922,0.6751,0.4012,0.6856,0.4182,0.7171,0.4371,0.7455,0.4611,0.7305,0.4870,0.7156,0.5110,0.7036,0.5279,0.6991,0.5429,0.6931,0.5579,0.6692}},
      {kind="main", floor=242, t0=0.1256, t1=0.2146, pts={0.5599,0.6722,0.5449,0.6961,0.5289,0.7036,0.5120,0.7081,0.4880,0.7201,0.4621,0.7350,0.4401,0.7470,0.4501,0.7799,0.4551,0.8219,0.4631,0.8533,0.4721,0.9012,0.4790,0.9177}},
      {kind="main", floor=242, t0=0.2146, t1=0.3309, pts={0.4790,0.9177,0.4721,0.9012,0.4631,0.8533,0.4551,0.8219,0.4501,0.7799,0.4401,0.7470,0.4621,0.7350,0.4880,0.7201,0.5120,0.7081,0.5289,0.7036,0.5449,0.6961,0.5609,0.6707,0.5589,0.6093,0.5409,0.5868,0.5309,0.5763}},
      {kind="main", floor=242, t0=0.3309, t1=0.3752, pts={0.5289,0.5808,0.5150,0.5599,0.4970,0.5614,0.4810,0.5749,0.4701,0.5913,0.4691,0.6287,0.4711,0.6407,0.4501,0.6362}},
      {kind="main", floor=243, t0=0.3752, t1=0.3938, pts={0.4531,0.9042,0.4711,0.8952,0.4890,0.8952,0.5050,0.8952}},
      {kind="main", floor=243, t0=0.3938, t1=0.4526, pts={0.5050,0.8952,0.4890,0.8952,0.4711,0.8952,0.4531,0.9042,0.4311,0.9012,0.4132,0.8892,0.3962,0.8892,0.3892,0.8578,0.3762,0.8518,0.3673,0.8293,0.3653,0.8323}},
      {kind="main", floor=243, t0=0.4526, t1=0.4964, pts={0.3653,0.8323,0.3653,0.7859,0.3643,0.6557,0.3633,0.6452}},
      {kind="main", floor=243, t0=0.4964, t1=0.5446, pts={0.3633,0.6452,0.3683,0.6722,0.3822,0.6901,0.3942,0.6871,0.4291,0.6722,0.4621,0.6587,0.4790,0.6527}},
      {kind="main", floor=243, t0=0.5446, t1=0.5550, pts={0.4790,0.6527,0.4711,0.6347,0.4651,0.6138}},
      {kind="main", floor=243, t0=0.5550, t1=0.5656, pts={0.4651,0.6138,0.4790,0.6048,0.4940,0.6033}},
      {kind="main", floor=243, t0=0.5656, t1=0.5775, pts={0.4940,0.6033,0.5100,0.6048,0.5259,0.5928}},
      {kind="main", floor=243, t0=0.5775, t1=0.6121, pts={0.5259,0.5928,0.5369,0.6048,0.5539,0.6168,0.5739,0.6198,0.5908,0.6138,0.5958,0.6362,0.5958,0.6557}},
      {kind="main", floor=243, t0=0.6121, t1=0.6395, pts={0.5958,0.6557,0.5948,0.6287,0.5988,0.6108,0.6238,0.6018,0.6427,0.5853}},
      {kind="main", floor=242, t0=0.6395, t1=0.6745, pts={0.5639,0.3099,0.5788,0.2844,0.5968,0.2545,0.6108,0.2275,0.6248,0.2111,0.6337,0.2066}},
      {kind="main", floor=242, t0=0.6745, t1=0.7004, pts={0.6337,0.2066,0.6487,0.2275,0.6607,0.2485,0.6537,0.2844,0.6497,0.2979}},
      {kind="main", floor=243, t0=0.7004, t1=0.7728, pts={0.6427,0.5853,0.6238,0.6018,0.5988,0.6108,0.5739,0.6183,0.5539,0.6153,0.5389,0.5958,0.5389,0.5763,0.5379,0.5689,0.5160,0.5299,0.5200,0.5135,0.5369,0.4895,0.5419,0.4835}},
      {kind="main", floor=243, t0=0.7728, t1=0.8516, pts={0.5419,0.4835,0.5379,0.4805,0.5160,0.4491,0.5030,0.4296,0.4691,0.3713,0.4651,0.3638,0.4611,0.3503,0.4990,0.2919,0.5359,0.2440}},
      {kind="main", floor=243, t0=0.8516, t1=0.9036, pts={0.5359,0.2440,0.5479,0.2335,0.5669,0.2171,0.5948,0.2111,0.6188,0.1766,0.6407,0.1587,0.6667,0.1587}},
      {kind="main", floor=243, t0=0.9036, t1=0.9590, pts={0.6667,0.1587,0.7176,0.1572,0.7246,0.1168,0.7814,0.1183,0.8034,0.1153}},
      {kind="main", floor=243, t0=0.9590, t1=1.0000, pts={0.8034,0.1153,0.8483,0.1168,0.9202,0.1153}},
      {kind="side", floor=242, title="Optional: Bael'Gar (west highway)", pts={0.3812,0.5719,0.3443,0.5883,0.3343,0.5853,0.3174,0.5719,0.2854,0.5404,0.2715,0.5314,0.2595,0.5284,0.2525,0.5254}},
      {kind="side", floor=243, title="Optional: Pyromancer Loregrain", pts={0.5050,0.8952,0.5389,0.8952,0.5649,0.8922,0.5549,0.9072,0.5469,0.9281,0.5409,0.9671}},
      {kind="side", floor=243, title="Optional: The Vault", pts={0.5958,0.6557,0.6108,0.6766,0.6228,0.7036}},
      {kind="side", floor=243, title="Optional: Panzor the Invincible", pts={0.4651,0.3638,0.4760,0.3443}},
      {kind="side", floor=243, title="Optional: Princess Moira", pts={0.8982,0.1168,0.8952,0.1482}},
      },
      stops = {
      Pin("Lord Roccor", {floor=242, x=0.5579, y=0.6692, kind="boss"}),
      Pin("High Interrogator Gerstahn", {floor=242, x=0.476, y=0.9207, kind="boss"}),
      Pin("Houndmaster Grebmar", {floor=242, x=0.5289, y=0.5808, kind="boss"}),
      Pin("Bael'Gar", {floor=242, x=0.2525, y=0.5254, kind="optional"}),
      Pin("Ring of Law", {floor=243, x=0.505, y=0.8952, kind="boss"}),
      Pin("Pyromancer Loregrain", {floor=243, x=0.5409, y=0.9671, kind="optional"}),
      Pin("General Angerforge", {floor=243, x=0.3653, y=0.8323, kind="boss"}),
      Pin("Golem Lord Argelmach", {floor=243, x=0.3633, y=0.6452, kind="boss"}),
      Pin("Hurley Blackbreath", {floor=243, x=0.479, y=0.6527, kind="boss"}),
      Pin("Ribbly Screwspigot", {floor=243, x=0.4651, y=0.6138, kind="boss"}),
      Pin("Plugger Spazzring", {floor=243, x=0.494, y=0.6033, kind="boss"}),
      Pin("Phalanx", {floor=243, x=0.5259, y=0.5928, kind="boss"}),
      Pin("Warder Stilgiss & Verek", {floor=243, x=0.5958, y=0.6557, kind="boss"}),
      Pin("The Vault", {floor=243, x=0.6228, y=0.7036, kind="optional"}),
      Pin("Lord Incendius", {floor=242, x=0.5639, y=0.3099, kind="boss"}),
      Pin("Fineous Darkvire", {floor=242, x=0.6337, y=0.2066, kind="boss"}),
      Pin("Ambassador Flamelash", {floor=243, x=0.5419, y=0.4835, kind="boss"}),
      Pin("Panzor the Invincible", {floor=243, x=0.476, y=0.3443, kind="optional", note="Optional rare in the Mold Foundry, on the way up to the Summoners' Tomb."}),
      Pin("The Seven", {floor=243, x=0.5359, y=0.244, kind="boss"}),
      Pin("The Lyceum", {floor=243, x=0.6667, y=0.1587, kind="waypoint", note="Cross the Lyceum hall to its east exit toward Magmus and the Imperial Seat."}),
      Pin("Magmus", {floor=243, x=0.8034, y=0.1153, kind="boss"}),
      Pin("Emperor Dagran Thaurissan", {floor=243, x=0.9202, y=0.1153, kind="boss"}),
      Pin("Princess Moira Bronzebeard", {floor=243, x=0.8952, y=0.1482, kind="optional"}),
      },
      notes = {
      {floor=242, x=0.4501, y=0.6362, text="East Garrison stairs: go up into Shadowforge City after the Detention Block."},
      {floor=242, x=0.5639, y=0.3099, text="Black Anvil: reached from the Dark Iron Highway or by dropping from the Shadowforge City bridge."},
      {floor=243, x=0.4202, y=0.8997, text="Use the Shadowforge Lock here: it opens the way to the West Garrison."},
      {floor=243, x=0.489, y=0.6198, text="The Grim Guzzler tavern (middle-left of Shadowforge City) - Hurley, Ribbly, Plugger, and Phalanx."},
      {floor=243, x=0.6617, y=0.1048, text="Light the braziers with torches dropped by Shadowforge Flame Keepers."},
      {floor=243, x=0.6747, y=0.256, text="Black Forge."},
      {floor=242, x=0.512, y=0.8234, text="Kharan Mighthammer (quest)."},
      {floor=242, x=0.496, y=0.8743, text="Gor'shak (quest)."},
      {floor=243, x=0.6427, y=0.5853, text="Shadowforge City bridge: jump down here to reach the Black Anvil on the Detention Block level."},
      },
      links = {
      {floor=242, x=0.4501, y=0.6362, to=243, forward=true, label="East Garrison stairs to Shadowforge City"},
      {floor=243, x=0.4531, y=0.9042, to=242, forward=false, label="Return to Detention Block"},
      {floor=243, x=0.6427, y=0.5853, to=242, forward=true, label="Drop to Black Anvil (Incendius)"},
      {floor=242, x=0.6497, y=0.2979, to=243, forward=true, label="Stairs up to Shadowforge City"},
      {floor=242, x=0.5439, y=0.3299, to=243, forward=false, label="Return to Shadowforge City"},
      },
    },
    {
      id = "emperor",
      name = "Emperor Run",
      builtin = true,
      source = "Xius Maps Blackrock Depths presets",
      summary = "Fast run to the Emperor: skips the Detention Block, Black Anvil and Hall of Crafting. Straight up to the Ring of Law, then Angerforge, Argelmach, the Grim Guzzler, Flamelash, the Seven and the Lyceum.",
      paths = {
      {kind="main", floor=242, t0=0.0000, t1=0.1535, pts={0.3333,0.7889,0.3543,0.7665,0.3583,0.7560,0.3583,0.7410,0.3553,0.7051,0.3543,0.6722,0.3503,0.6422,0.3673,0.6018,0.3832,0.5868,0.4042,0.6018,0.4271,0.6183,0.4501,0.6362}},
      {kind="main", floor=243, t0=0.1535, t1=0.1880, pts={0.4531,0.9042,0.4711,0.8952,0.4890,0.8952,0.5050,0.8952}},
      {kind="main", floor=243, t0=0.1880, t1=0.2971, pts={0.5050,0.8952,0.4890,0.8952,0.4711,0.8952,0.4531,0.9042,0.4311,0.9012,0.4132,0.8892,0.3962,0.8892,0.3892,0.8578,0.3762,0.8518,0.3673,0.8293,0.3653,0.8323}},
      {kind="main", floor=243, t0=0.2971, t1=0.3785, pts={0.3653,0.8323,0.3653,0.7859,0.3643,0.6557,0.3633,0.6452}},
      {kind="main", floor=243, t0=0.3785, t1=0.4822, pts={0.3633,0.6452,0.3683,0.6722,0.3822,0.6901,0.3942,0.6871,0.4291,0.6722,0.4621,0.6587,0.4790,0.6527,0.4960,0.6317}},
      {kind="main", floor=243, t0=0.4822, t1=0.5784, pts={0.4960,0.6317,0.5110,0.6138,0.5259,0.5928,0.5369,0.5988,0.5389,0.5958,0.5389,0.5763,0.5379,0.5689,0.5160,0.5299,0.5200,0.5135,0.5369,0.4895,0.5419,0.4835}},
      {kind="main", floor=243, t0=0.5784, t1=0.7245, pts={0.5419,0.4835,0.5379,0.4805,0.5160,0.4491,0.5030,0.4296,0.4691,0.3713,0.4651,0.3638,0.4611,0.3503,0.4990,0.2919,0.5359,0.2440}},
      {kind="main", floor=243, t0=0.7245, t1=0.8211, pts={0.5359,0.2440,0.5479,0.2335,0.5669,0.2171,0.5948,0.2111,0.6188,0.1766,0.6407,0.1587,0.6667,0.1587}},
      {kind="main", floor=243, t0=0.8211, t1=0.9239, pts={0.6667,0.1587,0.7176,0.1572,0.7246,0.1168,0.7814,0.1183,0.8034,0.1153}},
      {kind="main", floor=243, t0=0.9239, t1=1.0000, pts={0.8034,0.1153,0.8483,0.1168,0.9202,0.1153}},
      },
      stops = {
      Pin("East Garrison Stairs", {floor=242, x=0.4501, y=0.6362, kind="waypoint", note="Take the stairs up into Shadowforge City (East Garrison)."}),
      Pin("Ring of Law", {floor=243, x=0.505, y=0.8952, kind="boss"}),
      Pin("General Angerforge", {floor=243, x=0.3653, y=0.8323, kind="boss"}),
      Pin("Golem Lord Argelmach", {floor=243, x=0.3633, y=0.6452, kind="boss"}),
      Pin("The Grim Guzzler", {floor=243, x=0.496, y=0.6317, kind="waypoint", note="Walk through the tavern (middle-left of Shadowforge City). The four bar bosses are skipped on this run; do not attack anyone or the whole bar turns hostile."}),
      Pin("Ambassador Flamelash", {floor=243, x=0.5419, y=0.4835, kind="boss"}),
      Pin("The Seven", {floor=243, x=0.5359, y=0.244, kind="boss"}),
      Pin("The Lyceum", {floor=243, x=0.6667, y=0.1587, kind="waypoint", note="Cross the Lyceum hall to its east exit toward Magmus and the Imperial Seat."}),
      Pin("Magmus", {floor=243, x=0.8034, y=0.1153, kind="boss"}),
      Pin("Emperor Dagran Thaurissan", {floor=243, x=0.9202, y=0.1153, kind="boss"}),
      },
      notes = {
      {floor=242, x=0.4501, y=0.6362, text="East Garrison stairs: go up into Shadowforge City after the Detention Block."},
      {floor=243, x=0.4202, y=0.8997, text="Use the Shadowforge Lock here: it opens the way to the West Garrison."},
      {floor=243, x=0.489, y=0.6198, text="The Grim Guzzler tavern (middle-left of Shadowforge City) - Hurley, Ribbly, Plugger, and Phalanx."},
      {floor=243, x=0.6617, y=0.1048, text="Light the braziers with torches dropped by Shadowforge Flame Keepers."},
      },
      links = {
      {floor=242, x=0.4691, y=0.6552, to=243, forward=true, label="East Garrison stairs to Shadowforge City"},
      {floor=243, x=0.4531, y=0.9042, to=242, forward=false, label="Return to Detention Block"},
      },
    },
    {
      id = "lavajump",
      name = "Lava Jump & MC Attunement",
      builtin = true,
      source = "Xius Maps Blackrock Depths presets",
      summary = "Highway to the Black Anvil (Lord Incendius), up to the Shadowforge City bridge, then the dashed lava jump to the Molten Core attunement (Core Fragment). Optional: continue into the Lyceum, Magmus and the Emperor.",
      paths = {
      {kind="main", floor=242, t0=0.0000, t1=0.8824, pts={0.3333,0.7889,0.3543,0.7665,0.3583,0.7560,0.3583,0.7410,0.3553,0.7051,0.3543,0.6722,0.3503,0.6422,0.3812,0.5719,0.4072,0.5195,0.4331,0.4925,0.4581,0.4686,0.4860,0.4266,0.5140,0.3817,0.5389,0.3413,0.5549,0.3204,0.5639,0.3099}},
      {kind="main", floor=243, t0=0.8824, t1=1.0000, pts={0.6427,0.5853,0.6437,0.5389,0.6467,0.5015}},
      {kind="main", floor=243, t0=1.0000, t1=1.0000, color={1.0,0.42,0.12,0.95}, dashed=true, pts={0.6467,0.5015,0.6487,0.4491,0.6587,0.4042,0.6667,0.3743,0.6707,0.3593}},
      {kind="side", floor=243, title="Optional: up to The Lyceum", pts={0.6707,0.3593,0.6537,0.3219,0.6387,0.2844,0.6208,0.2395,0.6088,0.2021,0.6048,0.1826,0.6188,0.1766,0.6407,0.1587,0.6667,0.1587}},
      {kind="side", floor=243, title="Optional: Lyceum to Magmus", pts={0.6667,0.1587,0.7176,0.1572,0.7246,0.1168,0.7814,0.1183,0.8034,0.1153}},
      {kind="side", floor=243, title="Optional: Magmus to the Emperor", pts={0.8034,0.1153,0.8483,0.1168,0.9202,0.1153}},
      },
      stops = {
      Pin("Lord Incendius", {floor=242, x=0.5639, y=0.3099, kind="boss", note="Black Anvil. Reached here by the Dark Iron Highway; afterwards take the stairs back up into Shadowforge City and walk to the bridge for the lava jump."}),
      Pin("Molten Core Attunement (Core Fragment)", {floor=243, x=0.6707, y=0.3593, kind="waypoint", note="Attunement to Molten Core: touch the Core Fragment here. From the Shadowforge City bridge jump into the lava channel and swim north to the shore (bring Fire Protection / Fire Immunity; lava is deadly)."}),
      Pin("The Lyceum", {floor=243, x=0.6667, y=0.1587, kind="waypoint", note="Cross the Lyceum hall to its east exit toward Magmus and the Imperial Seat."}),
      Pin("Magmus", {floor=243, x=0.8034, y=0.1153, kind="optional", note="Optional continuation: beyond The Lyceum. Light the braziers with Shadowforge Flame Keeper torches."}),
      Pin("Emperor Dagran Thaurissan", {floor=243, x=0.9202, y=0.1153, kind="optional", note="Optional continuation: The Imperial Seat, with Princess Moira (leave her alive for the kingdom quests)."}),
      },
      notes = {
      {floor=242, x=0.5639, y=0.3099, text="Black Anvil: reached from the Dark Iron Highway or by dropping from the Shadowforge City bridge."},
      {floor=243, x=0.6617, y=0.1048, text="Light the braziers with torches dropped by Shadowforge Flame Keepers."},
      {floor=243, x=0.6747, y=0.256, text="Black Forge."},
      {floor=243, x=0.6427, y=0.5853, text="Shadowforge City bridge: jump down here to reach the Black Anvil on the Detention Block level."},
      },
      links = {
      {floor=243, x=0.6427, y=0.5853, to=242, forward=true, label="Drop to Black Anvil (Incendius)"},
      {floor=242, x=0.5439, y=0.3299, to=243, forward=false, label="Return to Shadowforge City"},
      },
    },
    {
      id = "jailbreak",
      name = "Jailbreak (Marshal Windsor)",
      builtin = true,
      source = "Xius Maps Blackrock Depths presets",
      summary = "Marshal Windsor escort (Jail Break!): Gerstahn for the Prison Cell Key, free Windsor, clear Grebmar (and optional Bael'Gar), then the Ring of Law and Stilgiss. The dashed gold line is the escort path back to the dungeon entrance.",
      paths = {
      {kind="main", floor=242, t0=0.0000, t1=0.3020, pts={0.3333,0.7889,0.3543,0.7665,0.3583,0.7560,0.3583,0.7410,0.3553,0.7051,0.3543,0.6722,0.3503,0.6422,0.3613,0.6437,0.3723,0.6572,0.3922,0.6751,0.4012,0.6856,0.4182,0.7171,0.4371,0.7455,0.4471,0.7814,0.4521,0.8234,0.4601,0.8548,0.4691,0.9027,0.4760,0.9207}},
      {kind="main", floor=242, t0=0.3020, t1=0.3328, pts={0.4760,0.9207,0.4940,0.9237,0.5110,0.9177}},
      {kind="main", floor=242, t0=0.3328, t1=0.6480, pts={0.5100,0.9132,0.4940,0.9192,0.4770,0.9162,0.4721,0.9012,0.4631,0.8533,0.4551,0.8219,0.4501,0.7799,0.4401,0.7470,0.4621,0.7350,0.4880,0.7201,0.5120,0.7081,0.5289,0.7036,0.5449,0.6961,0.5609,0.6707,0.5589,0.6093,0.5409,0.5868,0.5309,0.5763}},
      {kind="main", floor=242, t0=0.6480, t1=0.7574, pts={0.5289,0.5808,0.5150,0.5599,0.4970,0.5614,0.4810,0.5749,0.4701,0.5913,0.4691,0.6287,0.4711,0.6407,0.4501,0.6362}},
      {kind="main", floor=243, t0=0.7574, t1=0.8033, pts={0.4531,0.9042,0.4711,0.8952,0.4890,0.8952,0.5050,0.8952}},
      {kind="main", floor=243, t0=0.8033, t1=1.0000, pts={0.5050,0.8952,0.5389,0.8952,0.5649,0.8922,0.5669,0.8383,0.5649,0.7784,0.5649,0.7335,0.5719,0.7156,0.5818,0.6916,0.5888,0.6692,0.5958,0.6557}},
      {kind="side", floor=242, title="Optional: Bael'Gar (west highway)", pts={0.3812,0.5719,0.3443,0.5883,0.3343,0.5853,0.3174,0.5719,0.2854,0.5404,0.2715,0.5314,0.2595,0.5284,0.2525,0.5254}},
      {kind="escort", floor=243, color={1.0,0.82,0.25,0.9}, pts={0.5958,0.6557,0.5888,0.6692,0.5818,0.6916,0.5719,0.7156,0.5649,0.7335,0.5649,0.7560,0.5649,0.7784,0.5659,0.7979,0.5659,0.8189,0.5669,0.8383,0.5659,0.8563,0.5659,0.8743,0.5649,0.8922,0.5519,0.8937,0.5389,0.8952,0.5220,0.8952,0.5050,0.8952,0.4890,0.8952,0.4711,0.8952,0.4531,0.9042}},
      {kind="escort", floor=242, color={1.0,0.82,0.25,0.9}, pts={0.4501,0.6362,0.4391,0.6272,0.4271,0.6183,0.4152,0.6108,0.4042,0.6018,0.3832,0.5868,0.3673,0.6018,0.3593,0.6228,0.3503,0.6422,0.3543,0.6722,0.3553,0.7051,0.3573,0.7231,0.3583,0.7410,0.3583,0.7560,0.3543,0.7665,0.3433,0.7784,0.3333,0.7889}},
      },
      stops = {
      Pin("High Interrogator Gerstahn", {floor=242, x=0.476, y=0.9207, kind="boss", note="Kill him for the Prison Cell Key (needed to free Marshal Windsor), then open the cell next door."}),
      Pin("Marshal Windsor's Cell", {floor=242, x=0.511, y=0.9177, kind="waypoint", note="Free Marshal Windsor with the Prison Cell Key from High Interrogator Gerstahn (quest: Jail Break!). He then follows you through the Detention Block and Ring of Law."}),
      Pin("Houndmaster Grebmar", {floor=242, x=0.5289, y=0.5808, kind="boss", note="Detention Block. Marshal Windsor follows you through the Detention Block, so clear the ring before moving on."}),
      Pin("Bael'Gar", {floor=242, x=0.2525, y=0.5254, kind="optional"}),
      Pin("Ring of Law", {floor=243, x=0.505, y=0.8952, kind="boss"}),
      Pin("Warder Stilgiss & Verek", {floor=243, x=0.5958, y=0.6557, kind="boss", note="Escort Marshal Windsor here and clear Warder Stilgiss & Verek, then lead him back to the dungeon entrance."}),
      Pin("Dungeon Entrance", {floor=242, x=0.3333, y=0.7889, kind="waypoint", note="Escort finished: walk Marshal Windsor back to the dungeon entrance."}),
      },
      notes = {
      {floor=242, x=0.4501, y=0.6362, text="East Garrison stairs: go up into Shadowforge City after the Detention Block."},
      {floor=242, x=0.512, y=0.8234, text="Kharan Mighthammer (quest)."},
      {floor=242, x=0.496, y=0.8743, text="Gor'shak (quest)."},
      },
      links = {
      {floor=242, x=0.4501, y=0.6362, to=243, forward=true, label="East Garrison stairs to Shadowforge City"},
      {floor=243, x=0.4531, y=0.9042, to=242, forward=false, label="Return to Detention Block"},
      },
    },
  },
}
