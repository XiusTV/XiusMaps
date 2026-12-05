-- Xius Instances dungeon guide.
-- Re-run the importer to refresh; calibrated boss x/y are preserved.
local _, _root = ...
local ns = _root.Inst

ns:RegisterDungeon("ruinsoflordaeron", {
    key = "ruinsoflordaeron",
    name = "Dungeon",
    zone = "the south western side of the map",
    entrance = { x = 0.716, y = 0.114 },
    levelRange = "11-24",
    recommendedLevel = 17,
    routeSummary = {
        "Defeat Witherfang",
        "Defeat The Baron",
        "Defeat The Abandoned",
        "Defeat Viktor the Vile",
        "Defeat Rath'mael",
        "Defeat Bjork",
    },
    bosses = {
        {
            id = "witherfang",
            name = "Witherfang",
            floor = 1029991,
            x = 0.7012,
            y = 0.3953,
            tag = "Patrol",
            summonNote = nil,
            mechanics = {
                "Boss Mechanics She has a couple of adds that that always pull with her, and her attacks will sometimes apply a poison debuff. She is a simple TANK AND SPANK boss.",
            },
            loot = {
                { name = "Atrophic Girdle" },
                { name = "Witherbite Bracers" },
            },
        },
        {
            id = "the_baron",
            name = "The Baron",
            floor = 1,
            x = nil,
            y = nil,
            tag = nil,
            summonNote = nil,
            mechanics = {
                "Boss Mechanics He has a strong, AOE CLEAVE attack that deals damage to everyone close to him, so if you are a ranged dps or a healer stay far away from the boss!",
                "tank and if the tank gets pushed too far he will aggro onto another player! Tank him with your back to a wall to avoid your dps getting hit by The Baron.",
            },
            loot = {
                { name = "Abomination Bones" },
                { name = "Leftover Abomination Skin" },
            },
        },
        {
            id = "the_abandoned",
            name = "The Abandoned",
            floor = 1029991,
            x = 0.4082,
            y = 0.5198,
            tag = "Secret",
            summonNote = "summon by walking in front of a statue in the south western corner of the map. Once you walk in front of the statue he will spawn 3 waves of enemies, then you will fight",
            mechanics = {
                "Boss Mechanics He has a Frost Armor that slows the movement speed of melee units when hitting him. He will also occasionally target players with Drain Life , make sure you KICK or STUN . Finally, he has an aoe Frost",
                "Boss Mechanics Rath'mael will continuously try to cast Flamestrike which needs to be KICKED or STUNNED . He also does PULSATING AOE damage around himself throughout the fight, which can't really be avoided if you're",
                "Boss Mechanics He is a TANK AND SPANK boss that deals high single target damage and will occasionally KNOCK BACK the tank, so make sure you're watching behind you!",
            },
            loot = {
                { name = "Grip of Fear" },
                { name = "Wispcloth Leggings" },
            },
        },
        {
            id = "viktor_the_vile",
            name = "Viktor the Vile",
            floor = 1029991,
            x = 0.376,
            y = 0.6442,
            tag = nil,
            summonNote = nil,
            mechanics = {
                "Boss Mechanics While this fight has no real mechanics, the difficulty comes from hordes of enemies spawning in very rapidly back to back to back and ending in a very power Tank and Spank fight. It's very important t",
                "tank has strong, AOE threat generation and that your healer is very intelligent with mana usage.",
                "All Quests Locations & Walkthroughs",
            },
            loot = {
                { name = "Vileblood Scimitar" },
            },
        },
        {
            id = "rath_mael",
            name = "Rath'mael",
            floor = 1029991,
            x = 0.4639,
            y = 0.6223,
            tag = nil,
            summonNote = nil,
            mechanics = {
                "Boss Mechanics He is a TANK AND SPANK boss that deals high single target damage and will occasionally KNOCK BACK the tank, so make sure you're watching behind you!",
            },
            loot = {
                { name = "Coldspire Staff" },
            },
        },
        {
            id = "bjork",
            name = "Bjork",
            floor = 1029991,
            x = 0.4023,
            y = 0.3514,
            tag = "Final",
            summonNote = nil,
            mechanics = {
                "Boss Mechanics He is a TANK AND SPANK boss that deals high single target damage and will occasionally KNOCK BACK the tank, so make sure you're watching behind you!",
            },
            loot = {
                { name = "Bonerust Leggings" },
                { name = "Tuskwrap Belt" },
                { name = "Corpse Chopper" },
            },
        },
    },
    quests = {
        {
            name = "Frightened Request",
            faction = "Both",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Lights Justice",
            faction = "Both",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Unending Torment",
            faction = "Both",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Crest of Lordaeron",
            faction = "Both",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Wrath of Rath'mael",
            faction = "Both",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
    },
})
