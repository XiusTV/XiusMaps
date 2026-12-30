--[[
    Xius Maps — Dungeon, raid, and category loot data
    Organizes loot tables by category -> instance/source -> boss/set -> item entries.
    Tables are built strictly on first access per category so login RAM and idle
    Addon Usage delta remain 0.0 KB/s.
    Dungeon and raid tables merge XiusMaps encounter loot so map pins and
    loot rows share the same instance and boss ids.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local insert = table.insert
local sort = table.sort

local LD = {}
ns.LootData = LD

local CATEGORIES = {
    { id = "dungeons", label = "Dungeons" },
    { id = "raids", label = "Raids" },
    { id = "pvp", label = "PvP" },
    { id = "reputation", label = "Reputation" },
    { id = "crafting", label = "Crafting" },
}

-- Lazy cache: empty at login; populated only when a category is first opened.
local loadedCategories = {}
local externalProviders = {}

function LD.GetCategories()
    return CATEGORIES
end

function LD.RegisterExternalSource(providerFn)
    if type(providerFn) == "function" then
        insert(externalProviders, providerFn)
        -- Invalidate cached dungeons/raids only if already loaded so next query merges cleanly
        loadedCategories.dungeons = nil
        loadedCategories.raids = nil
    end
end

local function NormalizeItems(rawItems)
    local out = {}
    if type(rawItems) ~= "table" then
        return out
    end
    for i = 1, #rawItems do
        local entry = rawItems[i]
        if type(entry) == "number" then
            insert(out, { itemID = entry })
        elseif type(entry) == "table" and entry.itemID then
            insert(out, {
                itemID = tonumber(entry.itemID),
                dropChance = entry.dropChance,
                slot = entry.slot,
                note = entry.note,
                faction = entry.faction,
            })
        end
    end
    return out
end

local function InstanceContinent(id)
    local meta = ns.DungeonData and ns.DungeonData[id]
    if meta and meta.continent ~= nil then
        return meta.continent
    end
    local ent = ns.DungeonEntrances and ns.DungeonEntrances[id]
    if ent and ent.c ~= nil then
        return ent.c
    end
    return nil
end

local function StampContinents(instances)
    for i = 1, #instances do
        local inst = instances[i]
        if inst and inst.continent == nil then
            inst.continent = InstanceContinent(inst.id)
        end
    end
end

local function MergeExternalIntoCategory(catId, instances)
    local byId = {}
    for i = 1, #instances do
        byId[instances[i].id] = instances[i]
    end

    for p = 1, #externalProviders do
        local ok, extList = pcall(externalProviders[p], catId)
        if ok and type(extList) == "table" then
            for i = 1, #extList do
                local extInst = extList[i]
                if type(extInst) == "table" and extInst.id then
                    local target = byId[extInst.id]
                    if not target then
                        target = {
                            id = extInst.id,
                            name = extInst.name or ("Instance " .. tostring(extInst.id)),
                            levelRange = extInst.levelRange or "",
                            continent = extInst.continent,
                            bosses = {},
                        }
                        byId[extInst.id] = target
                        insert(instances, target)
                    elseif extInst.name and extInst.name ~= "" then
                        target.name = extInst.name
                    end
                    if target.continent == nil and extInst.continent ~= nil then
                        target.continent = extInst.continent
                    end
                    local bossById = {}
                    for b = 1, #target.bosses do
                        bossById[target.bosses[b].id] = target.bosses[b]
                    end
                    for b = 1, #(extInst.bosses or {}) do
                        local eb = extInst.bosses[b]
                        if type(eb) == "table" and eb.id then
                            local existingBoss = bossById[eb.id]
                            if not existingBoss then
                                local created = {
                                    id = eb.id,
                                    name = eb.name or "Boss",
                                    rare = eb.rare and true or false,
                                    items = NormalizeItems(eb.items),
                                }
                                bossById[eb.id] = created
                                insert(target.bosses, created)
                            else
                                if eb.name and eb.name ~= "" then
                                    existingBoss.name = eb.name
                                end
                                local incoming = NormalizeItems(eb.items)
                                local current = existingBoss.items or {}
                                if #current == 0 and #incoming > 0 then
                                    existingBoss.items = incoming
                                elseif #incoming > #current then
                                    local chanceById = {}
                                    for n = 1, #current do
                                        local row = current[n]
                                        if row and row.itemID and row.dropChance then
                                            chanceById[row.itemID] = row.dropChance
                                        end
                                    end
                                    for n = 1, #incoming do
                                        local row = incoming[n]
                                        if row and row.itemID and chanceById[row.itemID] then
                                            row.dropChance = chanceById[row.itemID]
                                        end
                                    end
                                    existingBoss.items = incoming
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Lazy Category Builders (only executed when first accessed)
---------------------------------------------------------------------------

local function BuildDungeons()
    -- Starter curated Classic/Forever dungeon loot tables matching XiusMaps instanceID/bossID 1:1
    local list = {
        {
            id = 389, name = "Ragefire Chasm", levelRange = "13-18",
            bosses = {
                { id = 11520, name = "Taragaman the Hungerer", items = { { itemID = 14148, dropChance = "33%" }, { itemID = 14149, dropChance = "33%" }, { itemID = 14145, dropChance = "33%" } } },
                { id = 11518, name = "Jergosh the Invoker", items = { { itemID = 14150, dropChance = "33%" }, { itemID = 14151, dropChance = "33%" }, { itemID = 14147, dropChance = "33%" } } },
            },
        },
        {
            id = 36, name = "The Deadmines", levelRange = "17-24",
            bosses = {
                { id = 644, name = "Rhahk'Zor", items = { { itemID = 5187, dropChance = "40%" }, { itemID = 872, dropChance = "60%" } } },
                { id = 643, name = "Sneed", items = { { itemID = 5194, dropChance = "45%" }, { itemID = 5195, dropChance = "55%" } } },
                { id = 646, name = "Mr. Smite", items = { { itemID = 7230, dropChance = "30%" }, { itemID = 5196, dropChance = "35%" }, { itemID = 5192, dropChance = "35%" } } },
                { id = 639, name = "Edwin VanCleef", items = { { itemID = 10399, dropChance = "25%" }, { itemID = 5193, dropChance = "25%" }, { itemID = 5202, dropChance = "25%" }, { itemID = 5191, dropChance = "25%" } } },
            },
        },
        {
            id = 43, name = "Wailing Caverns", levelRange = "17-24",
            bosses = {
                { id = 3671, name = "Lady Anacondra", items = { { itemID = 10412, dropChance = "35%" }, { itemID = 5404, dropChance = "65%" } } },
                { id = 3669, name = "Lord Cobrahn", items = { { itemID = 10410, dropChance = "35%" }, { itemID = 6460, dropChance = "35%" }, { itemID = 6465, dropChance = "30%" } } },
                { id = 3654, name = "Mutanus the Devourer", items = { { itemID = 6463, dropChance = "33%" }, { itemID = 6627, dropChance = "33%" }, { itemID = 6461, dropChance = "33%" } } },
            },
        },
        {
            id = 33, name = "Shadowfang Keep", levelRange = "22-30",
            bosses = {
                { id = 3887, name = "Baron Silverlaine", items = { { itemID = 6323, dropChance = "50%" }, { itemID = 6321, dropChance = "50%" } } },
                { id = 4278, name = "Commander Springvale", items = { { itemID = 6320, dropChance = "40%" }, { itemID = 6341, dropChance = "30%" }, { itemID = 3191, dropChance = "30%" } } },
                { id = 4275, name = "Archmage Arugal", items = { { itemID = 6392, dropChance = "33%" }, { itemID = 6220, dropChance = "33%" }, { itemID = 6324, dropChance = "33%" } } },
            },
        },
        {
            id = 1891, name = "Scarlet Monastery: Graveyard", levelRange = "29-34",
            bosses = {},
        },
        {
            id = 1892, name = "Scarlet Monastery: Library", levelRange = "32-38",
            bosses = {
                { id = 6487, name = "Arcanist Doan", items = { { itemID = 7714, dropChance = "30%" }, { itemID = 7713, dropChance = "30%" }, { itemID = 7711, dropChance = "20%" }, { itemID = 7712, dropChance = "20%" } } },
            },
        },
        {
            id = 1893, name = "Scarlet Monastery: Armory", levelRange = "34-40",
            bosses = {
                { id = 3975, name = "Herod", items = { { itemID = 7717, dropChance = "25%" }, { itemID = 7718, dropChance = "25%" }, { itemID = 7719, dropChance = "25%" }, { itemID = 10330, dropChance = "25%" } } },
            },
        },
        {
            id = 1894, name = "Scarlet Monastery: Cathedral", levelRange = "36-42",
            bosses = {
                { id = 3977, name = "High Inquisitor Whitemane", items = { { itemID = 7720, dropChance = "33%" }, { itemID = 7721, dropChance = "33%" }, { itemID = 7722, dropChance = "33%" } } },
            },
        },
        {
            id = 230, name = "Blackrock Depths", levelRange = "52-60",
            bosses = {
                { id = 9019, name = "Emperor Dagran Thaurissan", items = { { itemID = 11815, dropChance = "20%" }, { itemID = 11684, dropChance = "3%" }, { itemID = 11924, dropChance = "20%" }, { itemID = 11932, dropChance = "20%" } } },
                { id = 9033, name = "General Angerforge", items = { { itemID = 11810, dropChance = "25%" }, { itemID = 11821, dropChance = "25%" }, { itemID = 11820, dropChance = "25%" } } },
            },
        },
        {
            id = 2291, name = "Lower Blackrock Spire", levelRange = "55-60",
            bosses = {},
        },
        {
            id = 2292, name = "Upper Blackrock Spire", levelRange = "55-60",
            bosses = {
                { id = 10363, name = "General Drakkisath", items = { { itemID = 12592, dropChance = "8%" }, { itemID = 13142, dropChance = "15%" }, { itemID = 12602, dropChance = "15%" }, { itemID = 13098, dropChance = "15%" } } },
                { id = 10429, name = "Warchief Rend Blackhand", items = { { itemID = 12940, dropChance = "12%" }, { itemID = 12939, dropChance = "12%" }, { itemID = 12587, dropChance = "15%" }, { itemID = 12936, dropChance = "15%" } } },
            },
        },
        {
            id = 3291, name = "Stratholme: Live", levelRange = "58-60",
            bosses = {},
        },
        {
            id = 3292, name = "Stratholme: Undead", levelRange = "58-60",
            bosses = {
                { id = 10440, name = "Baron Rivendare", items = { { itemID = 13335, dropChance = "1%" }, { itemID = 13505, dropChance = "5%" }, { itemID = 13340, dropChance = "15%" }, { itemID = 13346, dropChance = "15%" } } },
            },
        },
        {
            id = 289, name = "Scholomance", levelRange = "58-60",
            bosses = {
                { id = 1853, name = "Darkmaster Gandling", items = { { itemID = 13937, dropChance = "15%" }, { itemID = 13938, dropChance = "15%" }, { itemID = 13954, dropChance = "15%" }, { itemID = 14514, dropChance = "15%" } } },
            },
        },
    }
    MergeExternalIntoCategory("dungeons", list)
    StampContinents(list)
    return list
end

local function BuildRaids()
    local list = {
        {
            id = 409, name = "Molten Core", levelRange = "Future phase", phase = "future",
            bosses = {
                { id = 12118, name = "Lucifron", items = { { itemID = 18872, dropChance = "15%" }, { itemID = 18875, dropChance = "15%" }, { itemID = 16800, dropChance = "18%" }, { itemID = 16805, dropChance = "18%" } } },
                { id = 11982, name = "Magmadar", items = { { itemID = 18822, dropChance = "15%" }, { itemID = 18823, dropChance = "15%" }, { itemID = 19136, dropChance = "15%" }, { itemID = 18203, dropChance = "12%" } } },
                { id = 12057, name = "Garr", items = { { itemID = 18564, dropChance = "4%" }, { itemID = 18832, dropChance = "14%" }, { itemID = 17066, dropChance = "14%" }, { itemID = 19139, dropChance = "14%" } } },
                { id = 12056, name = "Baron Geddon", items = { { itemID = 18563, dropChance = "4%" }, { itemID = 19140, dropChance = "14%" }, { itemID = 16797, dropChance = "18%" }, { itemID = 16816, dropChance = "18%" } } },
                { id = 11502, name = "Ragnaros", items = { { itemID = 17182, dropChance = "4%", note = "Eye of Sulfuras" }, { itemID = 18816, dropChance = "15%" }, { itemID = 18814, dropChance = "15%" }, { itemID = 18820, dropChance = "15%" }, { itemID = 17103, dropChance = "15%" }, { itemID = 17104, dropChance = "15%" } } },
            },
        },
        {
            id = 249, name = "Onyxia's Lair", levelRange = "60 Raid",
            bosses = {
                { id = 10184, name = "Onyxia", items = { { itemID = 18422, dropChance = "100%", note = "Quest" }, { itemID = 17068, dropChance = "12%" }, { itemID = 17075, dropChance = "12%" }, { itemID = 18813, dropChance = "15%" } } },
            },
        },
        {
            id = 469, name = "Blackwing Lair", levelRange = "Future phase", phase = "future",
            bosses = {
                { id = 12435, name = "Razorgore the Untamed", items = { { itemID = 19334, dropChance = "15%" }, { itemID = 19335, dropChance = "15%" }, { itemID = 19370, dropChance = "15%" } } },
                { id = 13020, name = "Vaelastrasz the Corrupt", items = { { itemID = 19348, dropChance = "15%" }, { itemID = 19346, dropChance = "15%" }, { itemID = 19372, dropChance = "15%" } } },
                { id = 14020, name = "Chromaggus", items = { { itemID = 19361, dropChance = "14%" }, { itemID = 19347, dropChance = "14%" }, { itemID = 19387, dropChance = "14%" }, { itemID = 19352, dropChance = "14%" } } },
                { id = 11583, name = "Nefarian", items = { { itemID = 19364, dropChance = "12%" }, { itemID = 19379, dropChance = "14%" }, { itemID = 19378, dropChance = "14%" }, { itemID = 19375, dropChance = "14%" }, { itemID = 19363, dropChance = "14%" } } },
            },
        },
        {
            id = 309, name = "Zul'Gurub", levelRange = "Future phase", phase = "future",
            bosses = {
                { id = 14834, name = "Hakkar", items = { { itemID = 19854, dropChance = "15%" }, { itemID = 19852, dropChance = "15%" }, { itemID = 19856, dropChance = "15%" }, { itemID = 19857, dropChance = "15%" } } },
                { id = 14509, name = "High Priest Thekal", items = { { itemID = 19902, dropChance = "1%", note = "Swift Zulian Tiger" }, { itemID = 19897, dropChance = "18%" }, { itemID = 19898, dropChance = "18%" } } },
            },
        },
        {
            id = 531, name = "Temple of Ahn'Qiraj", levelRange = "Future phase", phase = "future",
            bosses = {
                { id = 15727, name = "C'Thun", items = { { itemID = 21126, dropChance = "12%" }, { itemID = 21581, dropChance = "14%" }, { itemID = 21583, dropChance = "14%" }, { itemID = 21585, dropChance = "14%" }, { itemID = 22731, dropChance = "14%" } } },
            },
        },
        {
            id = 533, name = "Naxxramas", levelRange = "Future phase", phase = "future",
            bosses = {
                { id = 15990, name = "Kel'Thuzad", items = { { itemID = 22798, dropChance = "12%" }, { itemID = 22799, dropChance = "12%" }, { itemID = 22802, dropChance = "12%" }, { itemID = 23054, dropChance = "12%" }, { itemID = 23056, dropChance = "12%" } } },
            },
        },
    }
    MergeExternalIntoCategory("raids", list)
    return list
end

local function BuildPvP()
    return {
        {
            id = "pvp_av", name = "Alterac Valley", levelRange = "PvP",
            bosses = {
                { id = "av_quest", name = "Quest Rewards", items = { { itemID = 19106, note = "Quest reward", faction = "BOTH" }, { itemID = 19107, note = "Quest reward", faction = "BOTH" } } },
                { id = "av_friendly", name = "Friendly", items = { { itemID = 19032, note = "Friendly", faction = "ALLIANCE" }, { itemID = 19031, note = "Friendly", faction = "HORDE" } } },
                { id = "av_honored", name = "Honored — needs scan", items = { } },
                { id = "av_insignia", name = "Insignia", items = { { itemID = 17691, note = "Insignia Rank 1", faction = "ALLIANCE" }, { itemID = 17900, note = "Insignia Rank 2", faction = "ALLIANCE" }, { itemID = 17901, note = "Insignia Rank 3", faction = "ALLIANCE" }, { itemID = 17902, note = "Insignia Rank 4", faction = "ALLIANCE" }, { itemID = 17903, note = "Insignia Rank 5", faction = "ALLIANCE" }, { itemID = 17904, note = "Insignia Rank 6", faction = "ALLIANCE" }, { itemID = 17690, note = "Insignia Rank 1", faction = "HORDE" }, { itemID = 17905, note = "Insignia Rank 2", faction = "HORDE" }, { itemID = 17906, note = "Insignia Rank 3", faction = "HORDE" }, { itemID = 17907, note = "Insignia Rank 4", faction = "HORDE" }, { itemID = 17908, note = "Insignia Rank 5", faction = "HORDE" }, { itemID = 17909, note = "Insignia Rank 6", faction = "HORDE" } } },
                { id = "av_revered", name = "Revered", items = { { itemID = 19100, note = "Revered", faction = "ALLIANCE" }, { itemID = 19102, note = "Revered", faction = "ALLIANCE" }, { itemID = 19104, note = "Revered", faction = "ALLIANCE" }, { itemID = 19099, note = "Revered", faction = "HORDE" }, { itemID = 19101, note = "Revered", faction = "HORDE" } } },
                { id = "av_exalted", name = "Exalted", items = { { itemID = 19030, note = "Exalted mount", faction = "ALLIANCE" }, { itemID = 19029, note = "Exalted mount", faction = "HORDE" }, { itemID = 19321, note = "Exalted", faction = "BOTH" }, { itemID = 19323, note = "Exalted", faction = "BOTH" }, { itemID = 19324, note = "Exalted", faction = "BOTH" }, { itemID = 19325, note = "Exalted", faction = "BOTH" }, { itemID = 21563, note = "Exalted", faction = "BOTH" }, { itemID = 19308, note = "Exalted tome", faction = "BOTH" }, { itemID = 19309, note = "Exalted tome", faction = "BOTH" }, { itemID = 19310, note = "Exalted tome", faction = "BOTH" }, { itemID = 19311, note = "Exalted tome", faction = "BOTH" }, { itemID = 19315, note = "Exalted off-hand", faction = "BOTH" } } },
            },
        },
        {
            id = "pvp_ab", name = "Arathi Basin", levelRange = "PvP",
            bosses = {
                { id = "ab_friendly", name = "Friendly", items = { { itemID = 20071, note = "Friendly", faction = "ALLIANCE" }, { itemID = 20072, note = "Friendly", faction = "HORDE" } } },
                { id = "ab_honored", name = "Honored — needs scan", items = { } },
                { id = "ab_revered", name = "Revered — needs scan", items = { } },
                { id = "ab_exalted", name = "Exalted", items = { { itemID = 20073, note = "Exalted", faction = "ALLIANCE" }, { itemID = 20068, note = "Exalted", faction = "HORDE" }, { itemID = 20069, note = "Exalted", faction = "BOTH" }, { itemID = 20132, note = "Exalted tabard", faction = "ALLIANCE" }, { itemID = 20131, note = "Exalted tabard", faction = "HORDE" } } },
            },
        },
        {
            id = "pvp_wsg", name = "Warsong Gulch", levelRange = "PvP",
            bosses = {
                { id = "wsg_friendly", name = "Friendly", items = { { itemID = 21565, note = "Friendly", faction = "BOTH" }, { itemID = 21567, note = "Friendly", faction = "BOTH" } } },
                { id = "wsg_honored", name = "Honored", items = { { itemID = 19530, note = "Honored", faction = "ALLIANCE" }, { itemID = 19538, note = "Honored", faction = "ALLIANCE" }, { itemID = 19522, note = "Honored", faction = "ALLIANCE" }, { itemID = 19514, note = "Honored", faction = "ALLIANCE" }, { itemID = 19526, note = "Honored", faction = "HORDE" }, { itemID = 19534, note = "Honored", faction = "HORDE" }, { itemID = 19518, note = "Honored", faction = "HORDE" }, { itemID = 19510, note = "Honored", faction = "HORDE" } } },
                { id = "wsg_revered", name = "Revered", items = { { itemID = 19546, note = "Revered", faction = "ALLIANCE" }, { itemID = 19554, note = "Revered", faction = "ALLIANCE" }, { itemID = 19562, note = "Revered", faction = "ALLIANCE" }, { itemID = 19570, note = "Revered", faction = "ALLIANCE" }, { itemID = 211498, note = "Revered mount", faction = "ALLIANCE" }, { itemID = 19542, note = "Revered", faction = "HORDE" }, { itemID = 19550, note = "Revered", faction = "HORDE" }, { itemID = 19558, note = "Revered", faction = "HORDE" }, { itemID = 19566, note = "Revered", faction = "HORDE" }, { itemID = 211499, note = "Revered mount", faction = "HORDE" } } },
                { id = "wsg_exalted", name = "Exalted", items = { { itemID = 19578, note = "Exalted", faction = "BOTH" }, { itemID = 19580, note = "Exalted", faction = "BOTH" }, { itemID = 19581, note = "Exalted", faction = "BOTH" }, { itemID = 19582, note = "Exalted", faction = "BOTH" }, { itemID = 19583, note = "Exalted", faction = "BOTH" }, { itemID = 19584, note = "Exalted", faction = "BOTH" }, { itemID = 19587, note = "Exalted", faction = "BOTH" }, { itemID = 19589, note = "Exalted", faction = "BOTH" }, { itemID = 19590, note = "Exalted", faction = "BOTH" }, { itemID = 19595, note = "Exalted", faction = "BOTH" }, { itemID = 19596, note = "Exalted", faction = "BOTH" }, { itemID = 19597, note = "Exalted", faction = "BOTH" }, { itemID = 19506, note = "Exalted tabard", faction = "ALLIANCE" }, { itemID = 19505, note = "Exalted tabard", faction = "HORDE" } } },
            },
        },
        {
            id = "pvp_dsi", name = "Darkspear Islands", levelRange = "PvP",
            bosses = {
                { id = "dsi_friendly", name = "Friendly", items = { { itemID = 271903, note = "Friendly", faction = "ALLIANCE" }, { itemID = 271904, note = "Friendly", faction = "ALLIANCE" }, { itemID = 272059, note = "Friendly", faction = "HORDE" }, { itemID = 272060, note = "Friendly", faction = "HORDE" } } },
                { id = "dsi_honored", name = "Honored", items = { { itemID = 271913, note = "Honored", faction = "ALLIANCE" }, { itemID = 271908, note = "Honored", faction = "ALLIANCE" }, { itemID = 271917, note = "Honored", faction = "ALLIANCE" }, { itemID = 271907, note = "Honored", faction = "ALLIANCE" }, { itemID = 272064, note = "Honored", faction = "HORDE" }, { itemID = 272068, note = "Honored", faction = "HORDE" }, { itemID = 272072, note = "Honored", faction = "HORDE" }, { itemID = 272063, note = "Honored", faction = "HORDE" } } },
                { id = "dsi_revered", name = "Revered", items = { { itemID = 271924, note = "Revered", faction = "ALLIANCE" }, { itemID = 271928, note = "Revered", faction = "ALLIANCE" }, { itemID = 271932, note = "Revered", faction = "ALLIANCE" }, { itemID = 272079, note = "Revered", faction = "HORDE" }, { itemID = 272083, note = "Revered", faction = "HORDE" }, { itemID = 272091, note = "Revered", faction = "HORDE" }, { itemID = 272087, note = "Revered", faction = "HORDE" } } },
                { id = "dsi_exalted", name = "Exalted", items = { { itemID = 276504, note = "Exalted tabard", faction = "ALLIANCE" }, { itemID = 276502, note = "Exalted tabard", faction = "HORDE" }, { itemID = 271940, note = "Exalted", faction = "ALLIANCE" }, { itemID = 271955, note = "Exalted", faction = "ALLIANCE" }, { itemID = 272095, note = "Exalted", faction = "HORDE" }, { itemID = 272105, note = "Exalted", faction = "HORDE" } } },
            },
        },
        {
            id = "pvp_ranks", name = "Honor Rank Rewards", levelRange = "Needs scan",
            bosses = {
                { id = "rank_scan", name = "Needs In-Game Scan", items = {  } },
            },
        },
    }
end

local function BuildReputation()
    return {
        {
            id = "rep_ad", name = "Argent Dawn", levelRange = "Reputation",
            bosses = {
                { id = "ad_honored", name = "Honored", items = { { itemID = 19216, note = "Honored or Revered pattern", faction = "BOTH" }, { itemID = 19217, note = "Pattern", faction = "BOTH" }, { itemID = 19328, note = "Pattern", faction = "BOTH" }, { itemID = 19329, note = "Pattern", faction = "BOTH" }, { itemID = 19442, note = "Formula", faction = "BOTH" }, { itemID = 19446, note = "Formula", faction = "BOTH" }, { itemID = 19447, note = "Formula", faction = "BOTH" }, { itemID = 19203, note = "Plans", faction = "BOTH" }, { itemID = 19205, note = "Plans", faction = "BOTH" } } },
                { id = "ad_revered", name = "Revered", items = { { itemID = 18169, note = "Revered", faction = "BOTH" }, { itemID = 18170, note = "Revered", faction = "BOTH" }, { itemID = 18171, note = "Revered", faction = "BOTH" }, { itemID = 18172, note = "Revered", faction = "BOTH" }, { itemID = 18173, note = "Revered", faction = "BOTH" } } },
                { id = "ad_exalted", name = "Exalted", items = { { itemID = 18182, note = "Exalted", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_tm", name = "Timbermaw Hold", levelRange = "Reputation",
            bosses = {
                { id = "tm_friendly", name = "Friendly", items = { { itemID = 13484, note = "Friendly", faction = "BOTH" }, { itemID = 22392, note = "Friendly", faction = "BOTH" }, { itemID = 20253, note = "Friendly", faction = "BOTH" }, { itemID = 20254, note = "Friendly", faction = "BOTH" }, { itemID = 15065, note = "Friendly", faction = "BOTH" } } },
                { id = "tm_honored", name = "Honored", items = { { itemID = 19445, note = "Honored", faction = "BOTH" }, { itemID = 19326, note = "Honored", faction = "BOTH" }, { itemID = 19215, note = "Honored", faction = "BOTH" }, { itemID = 19202, note = "Honored", faction = "BOTH" }, { itemID = 19044, note = "Honored", faction = "BOTH" }, { itemID = 19047, note = "Honored", faction = "BOTH" } } },
                { id = "tm_revered", name = "Revered", items = { { itemID = 19218, note = "Revered", faction = "BOTH" }, { itemID = 19327, note = "Revered", faction = "BOTH" }, { itemID = 19204, note = "Revered", faction = "BOTH" }, { itemID = 251469, note = "Revered", faction = "BOTH" }, { itemID = 251470, note = "Revered", faction = "BOTH" }, { itemID = 19049, note = "Revered", faction = "BOTH" }, { itemID = 19050, note = "Revered", faction = "BOTH" } } },
                { id = "tm_exalted", name = "Exalted", items = { { itemID = 21326, note = "Exalted quest reward", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_tb", name = "Thorium Brotherhood", levelRange = "Reputation",
            bosses = {
                { id = "tb_friendly", name = "Friendly", items = { { itemID = 17051, note = "Friendly plans", faction = "BOTH" } } },
                { id = "tb_honored", name = "Honored — needs scan", items = { } },
                { id = "tb_revered", name = "Revered", items = { { itemID = 19165, note = "Revered", faction = "BOTH" }, { itemID = 19157, note = "Revered", faction = "BOTH" }, { itemID = 19162, note = "Revered", faction = "BOTH" }, { itemID = 19163, note = "Revered", faction = "BOTH" }, { itemID = 17013, note = "Revered", faction = "BOTH" }, { itemID = 19164, note = "Revered", faction = "BOTH" }, { itemID = 16988, note = "Revered", faction = "BOTH" }, { itemID = 19166, note = "Revered", faction = "BOTH" }, { itemID = 273577, note = "Revered", faction = "BOTH" } } },
                { id = "tb_exalted", name = "Exalted", items = { { itemID = 19211, note = "Exalted plans", faction = "BOTH" }, { itemID = 19210, note = "Plans", faction = "BOTH" }, { itemID = 19212, note = "Plans", faction = "BOTH" }, { itemID = 18592, note = "Plans", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_cc", name = "Cenarion Circle", levelRange = "Reputation",
            bosses = {
                { id = "cc_rewards", name = "Verified Rewards", items = { { itemID = 21186, note = "Verified reward", faction = "BOTH" }, { itemID = 21185, note = "Verified reward", faction = "BOTH" }, { itemID = 21189, note = "Verified reward", faction = "BOTH" }, { itemID = 21187, note = "Verified reward", faction = "BOTH" }, { itemID = 22251, note = "Verified reward", faction = "BOTH" }, { itemID = 22252, note = "Verified reward", faction = "BOTH" }, { itemID = 22683, note = "Pattern", faction = "BOTH" }, { itemID = 20732, note = "Formula", faction = "BOTH" }, { itemID = 20733, note = "Formula", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_zt", name = "Zandalar Tribe", levelRange = "Future phase",
            phase = "future",
            bosses = {
                { id = "zt_friendly", name = "Friendly", items = { { itemID = 19766, note = "Friendly", faction = "BOTH" }, { itemID = 19687, note = "Friendly", faction = "BOTH" }, { itemID = 19778, note = "Friendly", faction = "BOTH" }, { itemID = 19695, note = "Friendly", faction = "BOTH" }, { itemID = 20001, note = "Friendly", faction = "BOTH" }, { itemID = 20012, note = "Friendly", faction = "BOTH" }, { itemID = 20757, note = "Friendly", faction = "BOTH" } } },
                { id = "zt_honored", name = "Honored", items = { { itemID = 19683, note = "Honored", faction = "BOTH" }, { itemID = 19686, note = "Honored", faction = "BOTH" }, { itemID = 19689, note = "Honored", faction = "BOTH" }, { itemID = 19691, note = "Honored", faction = "BOTH" }, { itemID = 19694, note = "Honored", faction = "BOTH" }, { itemID = 20004, note = "Honored", faction = "BOTH" }, { itemID = 20000, note = "Honored", faction = "BOTH" }, { itemID = 20756, note = "Honored", faction = "BOTH" }, { itemID = 232611, note = "Honored", faction = "BOTH" } } },
                { id = "zt_revered", name = "Revered", items = { { itemID = 19682, note = "Revered", faction = "BOTH" }, { itemID = 19685, note = "Revered", faction = "BOTH" }, { itemID = 19688, note = "Revered", faction = "BOTH" }, { itemID = 19690, note = "Revered", faction = "BOTH" }, { itemID = 19693, note = "Revered", faction = "BOTH" } } },
                { id = "zt_exalted", name = "Exalted", items = { { itemID = 20013, note = "Exalted", faction = "BOTH" }, { itemID = 20076, note = "Exalted", faction = "BOTH" }, { itemID = 20077, note = "Exalted", faction = "BOTH" }, { itemID = 20078, note = "Exalted", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_hw", name = "Hydraxian Waterlords", levelRange = "Future phase",
            phase = "future",
            bosses = {
                { id = "hw_revered", name = "Revered", items = { { itemID = 22754, note = "Revered; Molten Core not open", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_nz", name = "Brood of Nozdormu", levelRange = "Future phase",
            phase = "future",
            bosses = {
                { id = "nz_rewards", name = "Verified Rewards", items = { { itemID = 21200, note = "Path ring", faction = "BOTH" }, { itemID = 21205, note = "Path ring", faction = "BOTH" }, { itemID = 21210, note = "Path ring", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_sw", name = "Steamwheedle Cartel", levelRange = "Reputation",
            bosses = {
                { id = "sw_friendly", name = "Friendly", items = { { itemID = 274740, note = "Friendly Booty Bay", faction = "BOTH" }, { itemID = 274741, note = "Friendly Booty Bay", faction = "BOTH" }, { itemID = 274742, note = "Friendly Booty Bay", faction = "BOTH" }, { itemID = 274745, note = "Friendly Ratchet", faction = "BOTH" }, { itemID = 274746, note = "Friendly Ratchet", faction = "BOTH" }, { itemID = 274747, note = "Friendly Ratchet", faction = "BOTH" }, { itemID = 274750, note = "Friendly Gadgetzan", faction = "BOTH" }, { itemID = 274751, note = "Friendly Gadgetzan", faction = "BOTH" }, { itemID = 274752, note = "Friendly Gadgetzan", faction = "BOTH" }, { itemID = 274755, note = "Friendly Everlook", faction = "BOTH" }, { itemID = 274756, note = "Friendly Everlook", faction = "BOTH" }, { itemID = 274757, note = "Friendly Everlook", faction = "BOTH" }, { itemID = 274758, note = "Friendly Everlook", faction = "BOTH" }, { itemID = 276200, note = "Friendly Powderfuse", faction = "BOTH" }, { itemID = 276201, note = "Friendly Powderfuse", faction = "BOTH" }, { itemID = 276202, note = "Friendly Powderfuse", faction = "BOTH" } } },
                { id = "sw_honored", name = "Honored", items = { { itemID = 274743, note = "Honored Booty Bay", faction = "BOTH" }, { itemID = 274744, note = "Honored Booty Bay", faction = "BOTH" }, { itemID = 274748, note = "Honored Ratchet", faction = "BOTH" }, { itemID = 274749, note = "Honored Ratchet", faction = "BOTH" }, { itemID = 274753, note = "Honored Gadgetzan", faction = "BOTH" }, { itemID = 274754, note = "Honored Gadgetzan", faction = "BOTH" }, { itemID = 274759, note = "Honored Everlook", faction = "BOTH" }, { itemID = 274760, note = "Honored Everlook", faction = "BOTH" }, { itemID = 274761, note = "Honored Everlook", faction = "BOTH" }, { itemID = 276203, note = "Honored Powderfuse", faction = "BOTH" }, { itemID = 276204, note = "Honored Powderfuse", faction = "BOTH" } } },
                { id = "sw_revered", name = "Revered", items = { { itemID = 274021, note = "Revered Booty Bay", faction = "BOTH" }, { itemID = 274022, note = "Revered Ratchet", faction = "BOTH" }, { itemID = 274023, note = "Revered Gadgetzan", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_watch", name = "The Watchers", levelRange = "Reputation",
            bosses = {
                { id = "watch_friendly", name = "Friendly", items = { { itemID = 275968, note = "Friendly", faction = "BOTH" }, { itemID = 275969, note = "Friendly", faction = "BOTH" }, { itemID = 275970, note = "Friendly", faction = "BOTH" }, { itemID = 275971, note = "Friendly", faction = "BOTH" } } },
                { id = "watch_honored", name = "Honored", items = { { itemID = 275972, note = "Honored", faction = "BOTH" }, { itemID = 275973, note = "Honored", faction = "BOTH" }, { itemID = 275974, note = "Honored", faction = "BOTH" }, { itemID = 275975, note = "Honored", faction = "BOTH" }, { itemID = 277153, note = "Honored", faction = "BOTH" }, { itemID = 277519, note = "Honored", faction = "BOTH" } } },
                { id = "watch_revered", name = "Revered", items = { { itemID = 275976, note = "Revered", faction = "BOTH" }, { itemID = 275977, note = "Revered", faction = "BOTH" }, { itemID = 275979, note = "Revered", faction = "BOTH" }, { itemID = 275980, note = "Revered", faction = "BOTH" } } },
                { id = "watch_exalted", name = "Exalted", items = { { itemID = 275981, note = "Exalted", faction = "BOTH" }, { itemID = 275982, note = "Exalted", faction = "BOTH" }, { itemID = 275983, note = "Exalted", faction = "BOTH" }, { itemID = 275984, note = "Exalted", faction = "BOTH" }, { itemID = 280579, note = "Exalted mount", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_hyjal", name = "Guardians of Hyjal", levelRange = "Reputation",
            bosses = {
                { id = "hyjal_friendly", name = "Friendly", items = { { itemID = 273976, note = "Friendly", faction = "BOTH" }, { itemID = 273980, note = "Friendly", faction = "BOTH" }, { itemID = 273984, note = "Friendly", faction = "BOTH" }, { itemID = 274012, note = "Friendly", faction = "BOTH" }, { itemID = 274016, note = "Friendly", faction = "BOTH" }, { itemID = 273952, note = "Friendly", faction = "BOTH" }, { itemID = 273956, note = "Friendly", faction = "BOTH" }, { itemID = 273960, note = "Friendly", faction = "BOTH" }, { itemID = 273964, note = "Friendly", faction = "BOTH" }, { itemID = 273968, note = "Friendly", faction = "BOTH" }, { itemID = 273996, note = "Friendly", faction = "BOTH" }, { itemID = 274000, note = "Friendly", faction = "BOTH" }, { itemID = 274004, note = "Friendly", faction = "BOTH" }, { itemID = 276542, note = "Friendly", faction = "BOTH" }, { itemID = 273972, note = "Friendly", faction = "BOTH" }, { itemID = 273988, note = "Friendly", faction = "BOTH" }, { itemID = 273992, note = "Friendly", faction = "BOTH" }, { itemID = 274008, note = "Friendly", faction = "BOTH" }, { itemID = 274277, note = "Friendly", faction = "BOTH" }, { itemID = 274278, note = "Friendly", faction = "BOTH" }, { itemID = 274279, note = "Friendly", faction = "BOTH" }, { itemID = 274280, note = "Friendly", faction = "BOTH" }, { itemID = 274389, note = "Friendly", faction = "BOTH" }, { itemID = 274390, note = "Friendly", faction = "BOTH" }, { itemID = 274391, note = "Friendly", faction = "BOTH" }, { itemID = 274392, note = "Friendly", faction = "BOTH" }, { itemID = 274395, note = "Friendly", faction = "BOTH" }, { itemID = 274400, note = "Friendly", faction = "BOTH" } } },
                { id = "hyjal_revered", name = "Revered", items = { { itemID = 274379, note = "Revered", faction = "BOTH" } } },
                { id = "hyjal_exalted", name = "Exalted", items = { { itemID = 274025, note = "Exalted", faction = "BOTH" } } },
                { id = "hyjal_spec", name = "Specialization recipes", items = { { itemID = 273977, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273981, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273985, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274013, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274017, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273978, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273982, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273986, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274014, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274018, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273979, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273983, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273987, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274015, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274019, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273953, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273957, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273961, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273965, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273969, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273997, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274001, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274005, note = "Standing unlisted", faction = "BOTH" }, { itemID = 276543, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273954, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273958, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273962, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273966, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273970, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273998, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274002, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274006, note = "Standing unlisted", faction = "BOTH" }, { itemID = 276544, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273955, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273959, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273963, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273967, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273971, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273999, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274003, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274007, note = "Standing unlisted", faction = "BOTH" }, { itemID = 276545, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273973, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273989, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273993, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274009, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273974, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273990, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273994, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274010, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273975, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273991, note = "Standing unlisted", faction = "BOTH" }, { itemID = 273995, note = "Standing unlisted", faction = "BOTH" }, { itemID = 274011, note = "Standing unlisted", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_horse", name = "Brotherhood of the Horse", levelRange = "Reputation",
            bosses = {
                { id = "horse_rewards", name = "Verified Rewards", items = { { itemID = 275042, note = "Alliance faction reward", faction = "ALLIANCE" } } },
            },
        },
        {
            id = "rep_shen", name = "Shen'dralar", levelRange = "Reputation",
            bosses = {
                { id = "shen_rewards", name = "Quest Rewards", items = { { itemID = 18470, note = "Class trinket", faction = "BOTH" }, { itemID = 18473, note = "Class trinket", faction = "BOTH" }, { itemID = 18468, note = "Class trinket", faction = "BOTH" }, { itemID = 18472, note = "Class trinket", faction = "BOTH" }, { itemID = 18469, note = "Class trinket", faction = "BOTH" }, { itemID = 18465, note = "Class trinket", faction = "BOTH" }, { itemID = 18471, note = "Class trinket", faction = "BOTH" }, { itemID = 18467, note = "Class trinket", faction = "BOTH" }, { itemID = 18466, note = "Class trinket", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_night", name = "Nightclaw Druids", levelRange = "Reputation",
            bosses = {
                { id = "night_revered", name = "Revered", items = { { itemID = 280347, note = "Revered", faction = "BOTH" } } },
                { id = "night_exalted", name = "Exalted", items = { { itemID = 280363, note = "Exalted", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_blood", name = "Bloodsail Buccaneers", levelRange = "Reputation",
            bosses = {
                { id = "blood_friendly", name = "Friendly", items = { { itemID = 12185, note = "Friendly", faction = "BOTH" }, { itemID = 22742, note = "Verified reward", faction = "BOTH" }, { itemID = 22746, note = "Verified reward", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_raven", name = "Ravenholdt", levelRange = "Reputation",
            bosses = {
                { id = "raven_rewards", name = "Verified Rewards", items = { { itemID = 20086, note = "Junkbox turn-in", faction = "BOTH" } } },
            },
        },
        {
            id = "rep_supply", name = "Supply Factions", levelRange = "Reputation",
            bosses = {
                { id = "supply_exalted", name = "Exalted", items = { { itemID = 262764, note = "Horde supply tabard", faction = "HORDE" }, { itemID = 262765, note = "Alliance supply tabard", faction = "ALLIANCE" }, { itemID = 262766, note = "Exalted mount", faction = "BOTH" } } },
            },
        },
    }
end

local function BuildCrafting()
    return {
        {
            id = "craft_alch", name = "Alchemy", levelRange = "Crafting",
            bosses = {
                { id = "alch_notable", name = "Notable recipes and flasks", items = { { itemID = 13444, note = "Major Mana Potion", faction = "BOTH" }, { itemID = 13442, note = "Mighty Rage Potion", faction = "BOTH" }, { itemID = 3928, note = "Superior Healing Potion", faction = "BOTH" }, { itemID = 13482, note = "Argent Dawn recipe", faction = "BOTH" }, { itemID = 13484, note = "Timbermaw recipe", faction = "BOTH" }, { itemID = 20012, note = "Zandalar recipe", faction = "BOTH" }, { itemID = 20013, note = "Zandalar recipe", faction = "BOTH" }, { itemID = 274277, note = "Hyjal flask recipe", faction = "BOTH" }, { itemID = 274278, note = "Hyjal flask recipe", faction = "BOTH" }, { itemID = 274279, note = "Hyjal flask recipe", faction = "BOTH" }, { itemID = 274280, note = "Hyjal flask recipe", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_bs", name = "Blacksmithing", levelRange = "Crafting",
            bosses = {
                { id = "bs_epics", name = "Notable gear and plans", items = { { itemID = 12640, note = "Lionheart Helm", faction = "BOTH" }, { itemID = 22385, note = "Titanic Leggings", faction = "BOTH" }, { itemID = 19148, note = "Dark Iron Helm", faction = "BOTH" }, { itemID = 18592, note = "Plans: Sulfuron Hammer", faction = "BOTH" }, { itemID = 17051, note = "Thorium Brotherhood plans", faction = "BOTH" }, { itemID = 19211, note = "Thorium Brotherhood plans", faction = "BOTH" }, { itemID = 19778, note = "Zandalar plans", faction = "BOTH" }, { itemID = 251469, note = "Timbermaw plans", faction = "BOTH" }, { itemID = 251470, note = "Timbermaw plans", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_ench", name = "Enchanting", levelRange = "Crafting",
            bosses = {
                { id = "ench_formulae", name = "Reputation formulae", items = { { itemID = 19446, note = "Argent Dawn formula", faction = "BOTH" }, { itemID = 19447, note = "Argent Dawn formula", faction = "BOTH" }, { itemID = 19445, note = "Timbermaw formula", faction = "BOTH" }, { itemID = 22392, note = "Timbermaw formula", faction = "BOTH" }, { itemID = 20732, note = "Cenarion formula", faction = "BOTH" }, { itemID = 20733, note = "Cenarion formula", faction = "BOTH" }, { itemID = 20756, note = "Zandalar formula", faction = "BOTH" }, { itemID = 20757, note = "Zandalar formula", faction = "BOTH" }, { itemID = 274391, note = "Hyjal formula", faction = "BOTH" }, { itemID = 274392, note = "Hyjal formula", faction = "BOTH" }, { itemID = 274395, note = "Hyjal formula", faction = "BOTH" }, { itemID = 274400, note = "Hyjal formula", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_eng", name = "Engineering", levelRange = "Crafting",
            bosses = {
                { id = "eng_gadgets", name = "Notable gadgets and gear", items = { { itemID = 10588, note = "Goblin Rocket Helmet", faction = "BOTH" }, { itemID = 10725, note = "Gnomish Battle Chicken", faction = "BOTH" }, { itemID = 18637, note = "Major Recombobulator", faction = "BOTH" }, { itemID = 16040, note = "Arcane Bomb", faction = "BOTH" }, { itemID = 20000, note = "Zandalar schematic", faction = "BOTH" }, { itemID = 20001, note = "Zandalar schematic", faction = "BOTH" }, { itemID = 274389, note = "Hyjal schematic", faction = "BOTH" }, { itemID = 274390, note = "Hyjal schematic", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_lw", name = "Leatherworking", levelRange = "Crafting",
            bosses = {
                { id = "lw_epics", name = "Notable gear and patterns", items = { { itemID = 15062, note = "Devilsaur Leggings", faction = "BOTH" }, { itemID = 15063, note = "Devilsaur Gauntlets", faction = "BOTH" }, { itemID = 18510, note = "Hide of the Wild", faction = "BOTH" }, { itemID = 19163, note = "Molten Belt", faction = "BOTH" }, { itemID = 19216, note = "Argent Dawn pattern", faction = "BOTH" }, { itemID = 20253, note = "Timbermaw pattern", faction = "BOTH" }, { itemID = 20254, note = "Timbermaw pattern", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_tailor", name = "Tailoring", levelRange = "Crafting",
            bosses = {
                { id = "tailor_epics", name = "Notable gear and patterns", items = { { itemID = 14152, note = "Robe of the Archmage", faction = "BOTH" }, { itemID = 14154, note = "Truefaith Vestments", faction = "BOTH" }, { itemID = 19682, note = "Bloodvine Vest", faction = "BOTH" }, { itemID = 19683, note = "Bloodvine Leggings", faction = "BOTH" }, { itemID = 19202, note = "Timbermaw pattern", faction = "BOTH" }, { itemID = 19766, note = "Zandalar pattern", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_cook", name = "Cooking", levelRange = "Crafting",
            bosses = {
                { id = "cook_notable", name = "Notable recipes", items = { { itemID = 20074, note = "Heavy Crocolisk Stew", faction = "BOTH" }, { itemID = 13931, note = "Nightfin Soup", faction = "BOTH" } } },
            },
        },
        {
            id = "craft_fa", name = "First Aid", levelRange = "Crafting",
            bosses = {
                { id = "fa_notable", name = "Notable bandages", items = { { itemID = 8544, note = "Mageweave Bandage", faction = "BOTH" }, { itemID = 14530, note = "Heavy Runecloth Bandage", faction = "BOTH" } } },
            },
        },
    }
end

local BUILDERS = {
    dungeons = BuildDungeons,
    raids = BuildRaids,
    pvp = BuildPvP,
    reputation = BuildReputation,
    crafting = BuildCrafting,
}

---------------------------------------------------------------------------
-- Public Query API
---------------------------------------------------------------------------

local mapsSourceRegistered = false
local function EnsureMapsEncounterSource()
    if mapsSourceRegistered then
        return
    end
    mapsSourceRegistered = true
    LD.RegisterExternalSource(function(catId)
        if catId ~= "dungeons" and catId ~= "raids" then
            return nil
        end
        local wantRaid = (catId == "raids")
        local out = {}
        local encAll = ns.DungeonEncounters or {}
        local dataAll = ns.DungeonData or {}
        local entAll = ns.DungeonEntrances or {}
        for id, enc in pairs(encAll) do
            local ent = entAll[id]
            local isRaid = (ent and ent.raid) and true or false
            if isRaid == wantRaid and type(enc) == "table" and type(enc.list) == "table" then
                local meta = dataAll[id]
                local lo = ent and ent.lo or 0
                local hi = ent and ent.hi or 0
                local lvl = (lo > 0 and hi > 0) and (tostring(lo) .. "-" .. tostring(hi)) or (isRaid and "60 Raid" or "")
                local bosses = {}
                for i = 1, #enc.list do
                    local b = enc.list[i]
                    if b and b.id then
                        bosses[#bosses + 1] = {
                            id = b.id,
                            name = b.name or "Boss",
                            rare = b.rare and true or false,
                            items = b.loot or {},
                        }
                    end
                end
                out[#out + 1] = {
                    id = id,
                    name = (meta and meta.name) or ("Instance " .. tostring(id)),
                    levelRange = lvl,
                    continent = (meta and meta.continent) or (ent and ent.c),
                    bosses = bosses,
                }
            end
        end
        sort(out, function(a, b) return a.name < b.name end)
        return out
    end)
end

function LD.GetInstances(catId)
    EnsureMapsEncounterSource()
    catId = lower(tostring(catId or "dungeons"))
    if not loadedCategories[catId] then
        local fn = BUILDERS[catId]
        loadedCategories[catId] = fn and fn() or {}
    end
    if catId == "dungeons" or catId == "raids" then
        StampContinents(loadedCategories[catId])
    end
    return loadedCategories[catId]
end

function LD.GetInstance(catId, instanceID)
    local instances = LD.GetInstances(catId)
    for i = 1, #instances do
        if instances[i].id == instanceID then
            return instances[i]
        end
    end
    return nil
end

function LD.GetBosses(catId, instanceID)
    local inst = LD.GetInstance(catId, instanceID)
    return (inst and inst.bosses) or {}
end

function LD.FindInstanceCategory(instanceID)
    local checkOrder = { "dungeons", "raids", "pvp", "reputation", "crafting" }
    for i = 1, #checkOrder do
        local catId = checkOrder[i]
        if LD.GetInstance(catId, instanceID) then
            return catId
        end
    end
    return nil
end

function LD.GetBossLoot(instanceID, bossID, fallbackMeta)
    local catId = LD.FindInstanceCategory(instanceID)
    local inst = catId and LD.GetInstance(catId, instanceID) or nil
    local boss
    if inst and inst.bosses then
        for i = 1, #inst.bosses do
            local b = inst.bosses[i]
            if b.id == bossID or (type(bossID) == "string" and lower(b.name or "") == lower(bossID)) then
                boss = b
                break
            end
        end
        if not boss and not bossID then
            boss = inst.bosses[1]
        end
    end

    if boss and inst and #(boss.items or {}) > 0 then
        return {
            category = catId,
            instanceID = inst.id,
            instanceName = inst.name,
            bossID = boss.id,
            bossName = boss.name,
            items = boss.items,
        }
    end

    -- Fallback to caller-provided metadata (e.g. XiusMaps encounter entry)
    if type(fallbackMeta) == "table" then
        local items = NormalizeItems(fallbackMeta.loot or fallbackMeta.items)
        return {
            category = fallbackMeta.isRaid and "raids" or (catId or "dungeons"),
            instanceID = instanceID,
            instanceName = fallbackMeta.instanceName or (inst and inst.name) or ("Instance " .. tostring(instanceID or "")),
            bossID = bossID,
            bossName = fallbackMeta.bossName or (boss and boss.name) or "Boss",
            items = items,
        }
    end

    return {
        category = catId or "dungeons",
        instanceID = instanceID,
        instanceName = (inst and inst.name) or ("Instance " .. tostring(instanceID or "")),
        bossID = bossID,
        bossName = (boss and boss.name) or "Boss",
        items = {},
    }
end
