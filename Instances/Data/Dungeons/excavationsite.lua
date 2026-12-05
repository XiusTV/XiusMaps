-- Xius Instances dungeon guide.
-- Re-run the importer to refresh; calibrated boss x/y are preserved.
local _, _root = ...
local ns = _root.Inst

ns:RegisterDungeon("excavationsite", {
    key = "excavationsite",
    name = "Excavation Site: Wetlands",
    zone = "Wetlands is short but rewarding",
    entrance = nil,
    levelRange = nil,
    recommendedLevel = nil,
    routeSummary = {
        "Defeat Saltspine",
        "Defeat Shadetooth",
        "Defeat Relic Guardian",
    },
    bosses = {
        {
            id = "saltspine",
            name = "Saltspine",
            floor = 1029981,
            x = 0.5469,
            y = 0.3953,
            tag = nil,
            summonNote = nil,
            mechanics = {
                "tank he just has a simple slow called Tendon Rip, which you don't really need to worry about.",
            },
            loot = {
                { name = "Glinteye Slippers" },
                { name = "Saltscale Girdle" },
            },
        },
        {
            id = "shadetooth",
            name = "Shadetooth",
            floor = 1029981,
            x = 0.3174,
            y = 0.4714,
            tag = nil,
            summonNote = nil,
            mechanics = {
            },
            loot = {
                { name = "Raptorclaw Greaves" },
                { name = "Raptor's Gaze" },
            },
        },
        {
            id = "relic_guardian",
            name = "Relic Guardian",
            floor = 1029981,
            x = 0.3369,
            y = 0.6589,
            tag = "Final",
            summonNote = nil,
            mechanics = {
                "All Quests Locations & Walkthroughs",
            },
            loot = {
                { name = "Ring of Power Regulation" },
                { name = "Golemsight Long Gun" },
                { name = "Reliquary Mantle" },
            },
        },
    },
    quests = {
        {
            name = "Highland Hides",
            faction = "Alliance",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Songblade Search",
            faction = "Alliance",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Horrors in the Highland",
            faction = "Alliance",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Lost in the Lickter Things",
            faction = "Alliance",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Lost Relic Carry",
            faction = "Alliance",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Changing Tastes",
            faction = "Horde",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Elder Knowledge",
            faction = "Horde",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
        {
            name = "Dragonmaw Rumors",
            faction = "Horde",
            starter = nil,
            coords = nil,
            minLevel = nil,
            notes = nil,
        },
    },
})
