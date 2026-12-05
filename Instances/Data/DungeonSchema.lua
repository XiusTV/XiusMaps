--[[
    Xius Instances — DungeonSchema
    Guide registration for Forever dungeon data.
    Numeric entries live in ns.Dungeons; guides use string keys
    and ns.DungeonGuides so ipairs(ns.Dungeons) stays valid.
]]

local _, _root = ...
local ns = _root.Inst

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring

ns.Dungeons = ns.Dungeons or {}
ns.DungeonGuides = ns.DungeonGuides or {}
ns.DungeonSchema = ns.DungeonSchema or {}

local Schema = ns.DungeonSchema
local Guides = ns.DungeonGuides

local function CopyList(src)
    if type(src) ~= "table" then
        return {}
    end
    local out = {}
    for i, v in ipairs(src) do
        out[i] = v
    end
    return out
end

local function NormalizeLoot(loot)
    local out = {}
    if type(loot) ~= "table" then
        return out
    end
    for i, entry in ipairs(loot) do
        if type(entry) == "string" then
            out[i] = { name = entry }
        elseif type(entry) == "table" then
            out[i] = {
                name = entry.name or entry[1],
                id = entry.id or entry[2],
                dropRate = entry.dropRate or entry.droprate,
                tag = entry.tag,
            }
        end
    end
    return out
end

local function NormalizeBoss(boss, index)
    boss = type(boss) == "table" and boss or {}
    local id = boss.id
    if id == nil or id == "" then
        id = "boss" .. tostring(index or 1)
    end
    return {
        id = tostring(id),
        name = boss.name or ("Boss " .. tostring(index or 1)),
        floor = boss.floor or 1,
        x = boss.x,
        y = boss.y,
        tag = boss.tag,
        summonNote = boss.summonNote,
        mechanics = CopyList(boss.mechanics),
        loot = NormalizeLoot(boss.loot),
        encounters = boss.encounters,
        -- Optional hints for the AtlasLoot bridge (Loot.lua); all of them may stay empty.
        atlasLootKey = boss.atlasLootKey,
        npcID = boss.npcID,
        encounterID = boss.encounterID,
        journalEncounterID = boss.journalEncounterID,
        displayID = boss.displayID,
    }
end

local function NormalizeQuest(quest)
    quest = type(quest) == "table" and quest or {}
    local faction = quest.faction or "Both"
    if faction ~= "Alliance" and faction ~= "Horde" and faction ~= "Both" then
        faction = "Both"
    end
    return {
        name = quest.name or "Quest",
        faction = faction,
        starter = quest.starter or quest.giver,
        coords = quest.coords,
        minLevel = quest.minLevel or quest.level,
        notes = quest.notes,
    }
end

--- Register a dungeon guide under slug (and optional key).
--- data fields: name, zone, entrance {x,y}, levelRange, recommendedLevel,
--- routeSummary {}, bosses {}, quests {}, key (atlas key), sourceUrl
function ns:RegisterDungeon(slug, data)
    if type(slug) ~= "string" or slug == "" then
        return nil
    end
    data = type(data) == "table" and data or {}
    local bosses = {}
    if type(data.bosses) == "table" then
        for i, boss in ipairs(data.bosses) do
            bosses[i] = NormalizeBoss(boss, i)
        end
    end
    local quests = {}
    if type(data.quests) == "table" then
        for i, quest in ipairs(data.quests) do
            quests[i] = NormalizeQuest(quest)
        end
    end
    local guide = {
        slug = slug,
        key = data.key or slug,
        name = data.name or slug,
        zone = data.zone,
        entrance = type(data.entrance) == "table" and {
            x = data.entrance.x,
            y = data.entrance.y,
        } or nil,
        levelRange = data.levelRange,
        recommendedLevel = data.recommendedLevel,
        routeSummary = CopyList(data.routeSummary),
        bosses = bosses,
        quests = quests,
        sourceUrl = data.sourceUrl,
        source = data.source or "xius",
    }
    Guides[slug] = guide
    -- String-key mirror on ns.Dungeons (ipairs ignores these).
    ns.Dungeons[slug] = guide
    if guide.key and guide.key ~= slug then
        Guides[guide.key] = guide
        ns.Dungeons[guide.key] = guide
    end
    return guide
end

function Schema.GetGuide(keyOrSlug)
    if not keyOrSlug then
        return nil
    end
    local guide = Guides[keyOrSlug]
    if guide then
        return guide
    end
    local entry = ns.Dungeons[keyOrSlug]
    if type(entry) == "table" and entry.bosses then
        return entry
    end
    for _, g in pairs(Guides) do
        if g.key == keyOrSlug or g.slug == keyOrSlug then
            return g
        end
    end
    return nil
end

function Schema.FindBoss(guide, nameOrId)
    if not guide or type(guide.bosses) ~= "table" then
        return nil
    end
    local needle = tostring(nameOrId or ""):lower()
    if needle == "" then
        return nil
    end
    for _, boss in ipairs(guide.bosses) do
        if tostring(boss.id):lower() == needle then
            return boss
        end
        if tostring(boss.name):lower() == needle then
            return boss
        end
    end
    -- Soft match: guide name contained in stop name or vice versa.
    for _, boss in ipairs(guide.bosses) do
        local bn = tostring(boss.name):lower()
        if bn:find(needle, 1, true) or needle:find(bn, 1, true) then
            return boss
        end
    end
    return nil
end

function Schema.ListGuides()
    local seen, list = {}, {}
    for _, guide in pairs(Guides) do
        local id = guide.slug or guide.key
        if id and not seen[id] then
            seen[id] = true
            list[#list + 1] = guide
        end
    end
    return list
end

ns.GetDungeonGuide = function(keyOrSlug)
    return Schema.GetGuide(keyOrSlug)
end
