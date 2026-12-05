--[[
    Xius Instances - Loot
    Boss loot bridge. Resolves a boss's loot table live from AtlasLoot / AtlasLootClassic when one of them
    is loaded, and falls back to any static list on the boss. No loot table is ever copied into this addon.

    HOW A BOSS IS FOUND
      The boss name (this client's language, English and every stored translation) is compared with the
      AtlasLoot dungeon/raid data. Optional hints can be added to a boss in Data\Dungeons\*.lua (guide boss)
      or to a route stop in Data\*.lua. Nothing is required, they only make the match exact:
          atlasLootKey = "Deadmines"            -- the AtlasLoot instance key
          atlasLootKey = "Deadmines:VanCleef"   -- instance key and boss name / key
          npcID        = 639                    -- creature id (matches AtlasLoot's npcID)
          encounterID  = 593                    -- Encounter Journal encounter id (AtlasLoot's EncounterJournalID)
      A dungeon entry in Data\Dungeons.lua may carry atlasLootKey too (instance key for all its bosses).

    STATIC FALLBACK
      boss.loot = { { id = 5196, name = "Smite's Reaver" }, { id = 5201, dropRate = "25%" }, ... }
      (also read from a route stop's loot field). Used when AtlasLoot is missing or has no entry.

    Everything is stored on the ns.Loot table (this file keeps only a handful of file-scope locals).
]]

local _, _root = ...
local ns = _root.Inst
if ns.disabled then
    return
end

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local string_format = string.format
local table_sort = table.sort
local math_floor = math.floor

local Loot = {}
ns.Loot = Loot

Loot.EMPTY = "No AtlasLoot data found for this encounter."
Loot.HELP = "Install or enable AtlasLoot / AtlasLootClassic for live loot tables."
Loot.itemCache = {}   -- itemID -> finished display table (only complete ones)
Loot.pending = {}     -- itemID -> true while the client is still loading it
Loot.resolved = {}    -- cache of successful AtlasLoot lookups
Loot.moduleState = {} -- AtlasLoot module name -> true once a load was requested

local INSTANCE_ID_FIELDS = { "InstanceID", "instanceID" }
local NPC_FIELDS = { "npcID", "npcIDs", "NpcID" }
local JOURNAL_FIELDS = { "EncounterJournalID", "encounterJournalID", "JournalEncounterID" }

----------------------------------------------------------------------
-- Small helpers
----------------------------------------------------------------------

--- Lower-case text without spaces / punctuation / a leading "the", so names compare loosely.
function Loot.Norm(s)
    if type(s) ~= "string" then
        return ""
    end
    local t = s:lower()
    t = t:gsub("^the%s+", "")
    local stripped = t:gsub("[^%w]", "")
    if stripped == "" then
        return t
    end
    return stripped
end

function Loot.GetAtlasLoot()
    local AL = _G.AtlasLoot
    if type(AL) == "table" then
        return AL
    end
    return nil
end

function Loot.IsAvailable()
    return Loot.GetAtlasLoot() ~= nil
end

-- Every spelling of a name table's "name" (this client's language first, then stored translations).
local function CollectNames(entries, out, seen)
    local MD = ns.MapData
    local function add(text)
        local n = Loot.Norm(text)
        if n ~= "" and not seen[n] then
            seen[n] = true
            out[#out + 1] = n
        end
    end
    for _, entry in ipairs(entries) do
        if type(entry) == "table" then
            if MD and MD.LocText then
                local ok, text = pcall(MD.LocText, entry, "name")
                if ok then
                    add(text)
                end
            end
            add(entry.name)
            for _, suffix in ipairs(ns.LOCALE_SUFFIXES or {}) do
                add(entry["name" .. suffix])
            end
        end
    end
    return out
end

local function Entries(...)
    local list = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "table" then
            list[#list + 1] = v
        end
    end
    return list
end

----------------------------------------------------------------------
-- AtlasLoot modules (loaded on demand)
----------------------------------------------------------------------

local function AddonAPI()
    local ca = _G.C_AddOns
    return {
        count = (ca and ca.GetNumAddOns) or _G.GetNumAddOns,
        info = (ca and ca.GetAddOnInfo) or _G.GetAddOnInfo,
        loaded = (ca and ca.IsAddOnLoaded) or _G.IsAddOnLoaded,
        load = (ca and ca.LoadAddOn) or _G.LoadAddOn,
    }
end

--- Names of installed AtlasLoot dungeon / raid data modules that are not loaded yet.
function Loot.ModuleCandidates()
    local api = AddonAPI()
    local list = {}
    if not (api.count and api.info) then
        return list
    end
    local ok, total = pcall(api.count)
    if not ok or type(total) ~= "number" then
        return list
    end
    for i = 1, total do
        local ok2, a = pcall(api.info, i)
        local name = ok2 and ((type(a) == "table" and a.name) or a) or nil
        if type(name) == "string" and name:find("^AtlasLoot") then
            local low = name:lower()
            if (low:find("dungeon", 1, true) or low:find("raid", 1, true)) and not low:find("option", 1, true) then
                local isLoaded = false
                if api.loaded then
                    local ok3, v = pcall(api.loaded, name)
                    isLoaded = ok3 and v and true or false
                end
                if not isLoaded then
                    list[#list + 1] = name
                end
            end
        end
    end
    return list
end

--- Loads the AtlasLoot dungeon / raid modules once (AtlasLoot.Loader:LoadModule when it exists).
function Loot.LoadModules()
    local AL = Loot.GetAtlasLoot()
    if not AL then
        return
    end
    local api = AddonAPI()
    for _, name in ipairs(Loot.ModuleCandidates()) do
        if not Loot.moduleState[name] then
            Loot.moduleState[name] = true
            local function done()
                Loot.resolved = {}
                Loot.Schedule()
            end
            local loader = AL.Loader
            if type(loader) == "table" and type(loader.LoadModule) == "function" then
                pcall(loader.LoadModule, loader, name, done)
            elseif api.load then
                pcall(api.load, name)
                done()
            end
        end
    end
end

--- Every AtlasLoot data table that holds instances (addon name -> table).
function Loot.Storages()
    local out = {}
    local AL = Loot.GetAtlasLoot()
    local db = AL and AL.ItemDB
    local store = type(db) == "table" and db.Storage
    if type(store) == "table" then
        for _, data in pairs(store) do
            if type(data) == "table" then
                out[#out + 1] = data
            end
        end
    end
    return out
end

----------------------------------------------------------------------
-- Finding the boss inside AtlasLoot
----------------------------------------------------------------------

local function HasId(value, id)
    if tonumber(value) == id then
        return true
    end
    if type(value) == "table" then
        for _, v in pairs(value) do
            if tonumber(v) == id then
                return true
            end
        end
    end
    return false
end

local function InstanceMatches(key, inst, ctx)
    local nk = Loot.Norm(tostring(key))
    local nn = type(inst.name) == "string" and Loot.Norm(inst.name) or ""
    if ctx.hintInstance and (nk == ctx.hintInstance or (nn ~= "" and nn == ctx.hintInstance)) then
        return true
    end
    if ctx.instanceID then
        for _, field in ipairs(INSTANCE_ID_FIELDS) do
            if tonumber(inst[field]) == ctx.instanceID then
                return true
            end
        end
    end
    for _, n in ipairs(ctx.instNames) do
        if n == nk or (nn ~= "" and n == nn) then
            return true
        end
    end
    return false
end

-- 3 = exact id / hint match, 2 = exact name, 1 = partial name, 0 = no match.
local function BossScore(b, ctx)
    if ctx.npcID then
        for _, field in ipairs(NPC_FIELDS) do
            if b[field] ~= nil and HasId(b[field], ctx.npcID) then
                return 3
            end
        end
    end
    if ctx.encounterID then
        for _, field in ipairs(JOURNAL_FIELDS) do
            if b[field] ~= nil and tonumber(b[field]) == ctx.encounterID then
                return 3
            end
        end
    end
    local nb = type(b.name) == "string" and Loot.Norm(b.name) or ""
    if ctx.hintBoss and nb ~= "" and nb == ctx.hintBoss then
        return 3
    end
    if nb == "" then
        return 0
    end
    local best = 0
    for _, n in ipairs(ctx.names) do
        if n == nb then
            return 2
        end
        if #n >= 5 and #nb >= 5 and (n:find(nb, 1, true) or nb:find(n, 1, true)) then
            best = 1
        end
    end
    return best
end

-- Returns { boss = <AtlasLoot boss table>, instance = <key> } or nil.
local function FindBossEntry(ctx)
    local storages = Loot.Storages()
    local bestScore, best = 0, nil
    for pass = 1, 2 do
        for _, data in ipairs(storages) do
            for key, inst in pairs(data) do
                if type(inst) == "table" and type(inst.items) == "table" then
                    local inScope = (pass == 2) or InstanceMatches(key, inst, ctx)
                    if inScope then
                        for _, b in pairs(inst.items) do
                            if type(b) == "table" then
                                local score = BossScore(b, ctx)
                                -- The wide second pass only trusts exact matches.
                                if pass == 2 and score < 2 then
                                    score = 0
                                end
                                if score > bestScore then
                                    bestScore, best = score, { boss = b, instance = key }
                                end
                            end
                        end
                    end
                end
            end
        end
        if best then
            return best
        end
    end
    return nil
end

----------------------------------------------------------------------
-- Pulling the item list out of an AtlasLoot boss table
----------------------------------------------------------------------

local function IsItemEntry(e)
    return type(e) == "table" and type(e[1]) == "number" and (type(e[2]) == "number" or type(e[2]) == "string")
end

local function LooksLikeList(t)
    if type(t) ~= "table" then
        return false
    end
    local n = 0
    for _, e in pairs(t) do
        n = n + 1
        if IsItemEntry(e) then
            return true
        end
        if n >= 6 then
            break
        end
    end
    return false
end

local function DifficultyName(AL, key)
    local data = type(AL) == "table" and AL.Data
    local diff = type(data) == "table" and data.Difficulty
    if type(diff) == "table" then
        for _, fname in ipairs({ "GetDifficultyName", "GetDiffName", "GetName" }) do
            local f = diff[fname]
            if type(f) == "function" then
                local ok, v = pcall(f, diff, key)
                if ok and type(v) == "string" and v ~= "" then
                    return v
                end
                ok, v = pcall(f, key)
                if ok and type(v) == "string" and v ~= "" then
                    return v
                end
            end
        end
    end
    return nil
end

local function DropRateFor(AL, e, itemID, npcID)
    local v = e.droprate or e.dropRate or e.DropRate or e.drop
    if v == nil then
        local data = type(AL) == "table" and AL.Data
        local dr = type(data) == "table" and data.DropRate
        if type(dr) == "table" and type(dr.GetDropRate) == "function" then
            local ok, r = pcall(dr.GetDropRate, itemID, npcID)
            if ok and (type(r) == "number" or type(r) == "string") then
                v = r
            end
        end
    end
    if type(v) == "number" or type(v) == "string" then
        return v
    end
    return nil
end

local function PhaseTag(e)
    local p = e.Phase or e.phase
    if type(p) == "number" then
        return "Phase " .. p
    elseif type(p) == "string" and p ~= "" then
        return p
    end
    return nil
end

local function CollectItems(AL, b, npcID)
    local lists = {}
    for k, v in pairs(b) do
        if type(k) == "number" and LooksLikeList(v) then
            lists[#lists + 1] = { diff = k, list = v }
        end
    end
    if #lists == 0 and type(b.items) == "table" and LooksLikeList(b.items) then
        lists[1] = { diff = 1, list = b.items }
    end
    if #lists == 0 and LooksLikeList(b) then
        lists[1] = { diff = 1, list = b }
    end
    table_sort(lists, function(a, c)
        return a.diff < c.diff
    end)
    local items, seen = {}, {}
    for li, L in ipairs(lists) do
        local entries = {}
        for _, e in pairs(L.list) do
            if IsItemEntry(e) and type(e[2]) == "number" and e[2] > 0 then
                entries[#entries + 1] = e
            end
        end
        table_sort(entries, function(a, c)
            if a[1] == c[1] then
                return a[2] < c[2]
            end
            return a[1] < c[1]
        end)
        local diffTag
        if #lists > 1 then
            diffTag = DifficultyName(AL, L.diff) or ("Mode " .. li)
        end
        for _, e in ipairs(entries) do
            local id = e[2]
            if not seen[id] then
                seen[id] = true
                local tag = PhaseTag(e)
                if diffTag and tag then
                    tag = diffTag .. ", " .. tag
                else
                    tag = tag or diffTag
                end
                items[#items + 1] = { itemID = id, dropRate = DropRateFor(AL, e, id, npcID), tag = tag }
            end
        end
    end
    return items
end

----------------------------------------------------------------------
-- Static fallback (loot lists written on the boss / route stop)
----------------------------------------------------------------------

local function ItemsFromStatic(list)
    local items = {}
    if type(list) ~= "table" then
        return items
    end
    for _, entry in ipairs(list) do
        if type(entry) == "number" then
            items[#items + 1] = { itemID = entry }
        elseif type(entry) == "string" then
            items[#items + 1] = { name = entry }
        elseif type(entry) == "table" then
            local id = tonumber(entry.itemID or entry.id or entry[2])
            local name = entry.name or (type(entry[1]) == "string" and entry[1]) or nil
            if id or name then
                items[#items + 1] = {
                    itemID = id, name = name, dropRate = entry.dropRate or entry.droprate,
                    tag = entry.tag or entry.phase,
                }
            end
        end
    end
    return items
end

----------------------------------------------------------------------
-- Public lookup
----------------------------------------------------------------------

local function FindStopFor(dungeonKey, names)
    local MD = ns.MapData
    if not (MD and MD.GetDefaultRoute and dungeonKey) then
        return nil
    end
    local ok, route = pcall(MD.GetDefaultRoute, dungeonKey)
    if not ok or type(route) ~= "table" or type(route.stops) ~= "table" then
        return nil
    end
    for _, stop in ipairs(route.stops) do
        if stop.kind ~= "waypoint" then
            local mine = CollectNames({ stop }, {}, {})
            for _, a in ipairs(mine) do
                for _, b in ipairs(names) do
                    if a == b then
                        return stop
                    end
                end
            end
        end
    end
    return nil
end

--- ctx = { dungeonKey = "deadmines", boss = <guide boss or nil>, stop = <route stop or nil> }
--- Returns { source = "atlasloot" | "static" | "none", items = { {itemID, name, dropRate, tag}... }, instance = key }.
function Loot.Resolve(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local boss = type(ctx.boss) == "table" and ctx.boss or nil
    local stop = type(ctx.stop) == "table" and ctx.stop or nil
    local MD = ns.MapData
    local dungeon = ctx.dungeonKey and MD and MD.GetDungeon and MD.GetDungeon(ctx.dungeonKey) or nil

    local names = CollectNames(Entries(stop, boss), {}, {})
    if #names == 0 and type(ctx.name) == "string" then
        names = { Loot.Norm(ctx.name) }
    end
    if not stop and #names > 0 then
        stop = FindStopFor(ctx.dungeonKey, names)
    end

    -- Hints: the route stop wins over the guide boss, then the dungeon entry.
    local function hint(field)
        local v = stop and stop[field]
        if v == nil and boss then
            v = boss[field]
        end
        return v
    end
    local hintKey = hint("atlasLootKey")
    if hintKey == nil and dungeon then
        hintKey = dungeon.atlasLootKey
    end
    local hintInstance, hintBoss
    if type(hintKey) == "string" and hintKey ~= "" then
        local inst, bossPart = hintKey:match("^([^:/]+)[:/](.+)$")
        hintInstance = Loot.Norm(inst or hintKey)
        hintBoss = bossPart and Loot.Norm(bossPart) or nil
    end

    local scx = {
        names = names,
        instNames = dungeon and CollectNames({ dungeon }, {}, {}) or {},
        instanceID = dungeon and tonumber(dungeon.instanceID) or nil,
        hintInstance = hintInstance,
        hintBoss = hintBoss,
        npcID = tonumber(hint("npcID")),
        encounterID = tonumber(hint("encounterID")) or tonumber(hint("journalEncounterID")),
    }

    local cacheKey = tostring(ctx.dungeonKey) .. "|" .. (names[1] or "?") .. "|" .. tostring(hintKey)
        .. "|" .. tostring(scx.npcID) .. "|" .. tostring(scx.encounterID)
    local cached = Loot.resolved[cacheKey]
    if cached then
        return cached
    end

    local AL = Loot.GetAtlasLoot()
    if AL then
        Loot.LoadModules()
        local ok, found = pcall(FindBossEntry, scx)
        if ok and found then
            local okItems, items = pcall(CollectItems, AL, found.boss, scx.npcID)
            if okItems and #items > 0 then
                local res = { source = "atlasloot", items = items, instance = found.instance }
                Loot.resolved[cacheKey] = res
                return res
            end
        end
    end

    local static = boss and boss.loot
    if (type(static) ~= "table" or #static == 0) and stop then
        static = stop.loot
    end
    local items = ItemsFromStatic(static)
    if #items > 0 then
        return { source = "static", items = items }
    end
    return { source = "none", items = {} }
end

----------------------------------------------------------------------
-- Item display (icon, quality colour, slot text) with clean cache refresh
----------------------------------------------------------------------

function Loot.QualityColor(quality)
    local c = _G.ITEM_QUALITY_COLORS and quality and _G.ITEM_QUALITY_COLORS[quality]
    if c then
        return c.r or 1, c.g or 1, c.b or 1
    end
    return 0.62, 0.62, 0.62
end

local function SlotText(equipLoc, itemType, itemSubType)
    local slot = equipLoc and equipLoc ~= "" and (_G[equipLoc] or equipLoc) or nil
    local sub = itemSubType and itemSubType ~= "" and itemSubType or nil
    if slot then
        if sub and sub ~= slot then
            return slot .. " \226\128\162 " .. sub
        end
        return slot
    end
    if itemType and itemType ~= "" then
        if sub and sub ~= itemType then
            return itemType .. " \226\128\162 " .. sub
        end
        return itemType
    end
    return sub or ""
end

--- Returns { id, name, link, quality, icon, slotText, loaded } for an item id (name may be a fallback while loading).
function Loot.GetItemDisplay(itemID, fallbackName)
    if not itemID then
        return { name = fallbackName or "?", quality = nil, icon = nil, slotText = "", loaded = true }
    end
    local cached = Loot.itemCache[itemID]
    if cached then
        return cached
    end
    local ci = _G.C_Item
    local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
    local instant = (ci and ci.GetItemInfoInstant) or _G.GetItemInfoInstant
    local name, link, quality, _, _, itemType, itemSubType, _, equipLoc, icon
    if getInfo then
        name, link, quality, _, _, itemType, itemSubType, _, equipLoc, icon = getInfo(itemID)
    end
    if instant then
        local _, iType, iSub, iLoc, iIcon = instant(itemID)
        itemType = itemType or iType
        itemSubType = itemSubType or iSub
        equipLoc = equipLoc or iLoc
        icon = icon or iIcon
    end
    local d = {
        id = itemID,
        name = name or fallbackName or ("Item " .. itemID),
        link = link,
        quality = quality,
        icon = icon,
        slotText = SlotText(equipLoc, itemType, itemSubType),
        loaded = name ~= nil,
    }
    if d.loaded then
        Loot.itemCache[itemID] = d
        Loot.pending[itemID] = nil
    else
        Loot.pending[itemID] = true
        if ci and ci.RequestLoadItemDataByID then
            pcall(ci.RequestLoadItemDataByID, itemID)
        end
    end
    return d
end

--- A usable item link for chat (the real one when cached, otherwise a plain hyperlink).
function Loot.GetItemLink(itemID, fallbackName)
    if not itemID then
        return nil
    end
    local d = Loot.GetItemDisplay(itemID, fallbackName)
    if d.link then
        return d.link
    end
    return string_format("|cffffffff|Hitem:%d::::::::::::|h[%s]|h|r", itemID, d.name or ("Item " .. itemID))
end

--- "12%" / "12.5%" from a number or text; nil when there is nothing to show.
function Loot.FormatDrop(v)
    if type(v) == "string" then
        local n = tonumber(v)
        if not n then
            return v ~= "" and v or nil
        end
        v = n
    end
    if type(v) ~= "number" or v <= 0 then
        return nil
    end
    if v == math_floor(v) then
        return string_format("%d%%", v)
    end
    return string_format("%.1f%%", v)
end

----------------------------------------------------------------------
-- Refresh plumbing (GET_ITEM_INFO_RECEIVED, late AtlasLoot modules)
----------------------------------------------------------------------

--- Coalesces many events into one UI refresh (Loot.onRefresh is set by MapUI).
function Loot.Schedule()
    if Loot.refreshQueued then
        return
    end
    Loot.refreshQueued = true
    local function run()
        Loot.refreshQueued = false
        if Loot.onRefresh then
            pcall(Loot.onRefresh)
        end
    end
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.1, run)
    else
        run()
    end
end

Loot.frame = CreateFrame("Frame")
Loot.frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
Loot.frame:RegisterEvent("ADDON_LOADED")
Loot.frame:SetScript("OnEvent", function(_, event, a1)
    if event == "GET_ITEM_INFO_RECEIVED" then
        if a1 and Loot.pending[a1] then
            Loot.pending[a1] = nil
            Loot.itemCache[a1] = nil
            Loot.Schedule()
        end
    elseif event == "ADDON_LOADED" then
        if type(a1) == "string" and a1:find("^AtlasLoot") then
            Loot.resolved = {}
            Loot.Schedule()
        end
    end
end)
