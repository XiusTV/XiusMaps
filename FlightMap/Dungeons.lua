local _, ns = ...
ns.Flight = ns.Flight or {}
local Addon = ns.Flight
Addon.Dungeons = {}
local Dungeons = Addon.Dungeons
local E = Addon.MapEngine

local floor, min, max, log, sqrt = math.floor, math.min, math.max, math.log, math.sqrt
local ipairs, pairs, pcall, type, tostring = ipairs, pairs, pcall, type, tostring
local tremove, tinsert, wipe, format = table.remove, table.insert, wipe, string.format

local ALJ_ICON_TEX = ns.Media.flight .. "ALJ_Icon"
local ALJ_MODULE_KEY = "AtlasLootJournal_DungeonsAndRaids"

local QUALITY_HEX = {
    [0] = "ff9d9d9d",
    [1] = "ffffffff",
    [2] = "ff1eff00",
    [3] = "ff0070dd",
    [4] = "ffa335ee",
    [5] = "ffff8000",
}

-- Entrance definitions for Classic & Warcraft Forever Dungeons and Raids.
local ENTRANCES = {
    -- Warcraft Forever Custom Dungeons
    {
        id = "TheHallOfThanes",
        name = "Hall of Thanes",
        minLvl = 14, maxLvl = 20, isForever = true,
        mapID = 1455, x = 0.435, y = 0.520,
        fallbackMapID = 1426, fx = 0.535, fy = 0.350,
        keys = { "TheHallOfThanes" },
    },
    {
        id = "TheRuinsOfLordaeron",
        name = "Ruins of Lordaeron",
        minLvl = 24, maxLvl = 32, isForever = true,
        mapID = 1420, x = 0.634, y = 0.674,
        keys = { "TheRuinsOfLordaeron" },
    },
    {
        id = "ExcavationSiteWetlands",
        name = "Excavation Site: Wetlands",
        minLvl = 27, maxLvl = 35, isForever = true,
        mapID = 1437, x = 0.477, y = 0.562,
        keys = { "ExcavationSiteWetlands" },
    },
    {
        id = "TheCityOfDalaran",
        name = "City of Dalaran",
        minLvl = 35, maxLvl = 43, isForever = true,
        mapID = 1416, x = 0.085, y = 0.593,
        keys = { "TheCityOfDalaran" },
    },
    {
        id = "TheDrownedCity",
        name = "The Drowned City",
        minLvl = 40, maxLvl = 48, isForever = true,
        mapID = 1434, x = 0.214, y = 0.279,
        keys = { "TheDrownedCity" },
    },
    {
        id = "KroldokStronghold",
        name = "Krol'dok Stronghold",
        minLvl = 45, maxLvl = 53, isForever = true,
        mapID = 2548, x = 0.450, y = 0.260,
        keys = { "KroldokStronghold" },
    },
    {
        id = "AlcazPrison",
        name = "Alcaz Prison",
        minLvl = 50, maxLvl = 58, isForever = true,
        mapID = 1445, x = 0.760, y = 0.175,
        keys = { "AlcazPrison" },
    },
    {
        id = "BlackmawHold",
        name = "Blackmaw Hold",
        minLvl = 52, maxLvl = 60, isForever = true,
        mapID = 1447, x = 0.392, y = 0.320,
        keys = { "BlackmawHold" },
    },
    {
        id = "ShapersTerrace",
        name = "Shaper's Terrace",
        minLvl = 55, maxLvl = 60, isForever = true,
        mapID = 1449, x = 0.505, y = 0.085,
        keys = { "ShapersTerrace" },
    },

    -- Classic Dungeons
    {
        id = "Ragefire",
        name = "Ragefire Chasm",
        minLvl = 13, maxLvl = 18,
        mapID = 1454, x = 0.526, y = 0.490,
        fallbackMapID = 1411, fx = 0.455, fy = 0.115,
        keys = { "Ragefire" },
    },
    {
        id = "WailingCaverns",
        name = "Wailing Caverns",
        minLvl = 15, maxLvl = 25,
        mapID = 1413, x = 0.460, y = 0.364,
        keys = { "WailingCaverns" },
    },
    {
        id = "TheDeadmines",
        name = "The Deadmines",
        minLvl = 17, maxLvl = 26,
        mapID = 1436, x = 0.425, y = 0.717,
        keys = { "TheDeadmines" },
    },
    {
        id = "ShadowfangKeep",
        name = "Shadowfang Keep",
        minLvl = 22, maxLvl = 30,
        mapID = 1421, x = 0.448, y = 0.678,
        keys = { "ShadowfangKeep" },
    },
    {
        id = "TheStockade",
        name = "The Stockade",
        minLvl = 22, maxLvl = 30,
        mapID = 1453, x = 0.524, y = 0.700,
        fallbackMapID = 1429, fx = 0.320, fy = 0.495,
        keys = { "TheStockade" },
    },
    {
        id = "BlackfathomDeeps",
        name = "Blackfathom Deeps",
        minLvl = 24, maxLvl = 32,
        mapID = 1440, x = 0.145, y = 0.142,
        keys = { "BlackfathomDeeps" },
    },
    {
        id = "Gnomeregan",
        name = "Gnomeregan",
        minLvl = 29, maxLvl = 38,
        mapID = 1426, x = 0.243, y = 0.398,
        keys = { "Gnomeregan" },
    },
    {
        id = "RazorfenKraul",
        name = "Razorfen Kraul",
        minLvl = 29, maxLvl = 38,
        mapID = 1413, x = 0.429, y = 0.902,
        keys = { "RazorfenKraul" },
    },
    {
        id = "ScarletMonastery",
        name = "Scarlet Monastery",
        minLvl = 26, maxLvl = 45,
        mapID = 1420, x = 0.826, y = 0.338,
        keys = {
            "ScarletMonasteryGraveyard",
            "ScarletMonasteryLibrary",
            "ScarletMonasteryArmory",
            "ScarletMonasteryCathedral",
        },
    },
    {
        id = "RazorfenDowns",
        name = "Razorfen Downs",
        minLvl = 37, maxLvl = 46,
        mapID = 1413, x = 0.500, y = 0.920,
        keys = { "RazorfenDowns" },
    },
    {
        id = "Uldaman",
        name = "Uldaman",
        minLvl = 41, maxLvl = 51,
        mapID = 1418, x = 0.443, y = 0.120,
        keys = { "Uldaman" },
    },
    {
        id = "Zul'Farrak",
        name = "Zul'Farrak",
        minLvl = 44, maxLvl = 54,
        mapID = 1446, x = 0.387, y = 0.200,
        keys = { "Zul'Farrak" },
    },
    {
        id = "Maraudon",
        name = "Maraudon",
        minLvl = 46, maxLvl = 55,
        mapID = 1443, x = 0.291, y = 0.625,
        keys = { "Maraudon" },
    },
    {
        id = "TheTempleOfAtal'Hakkar",
        name = "Sunken Temple",
        minLvl = 50, maxLvl = 56,
        mapID = 1435, x = 0.695, y = 0.535,
        keys = { "TheTempleOfAtal'Hakkar" },
    },
    {
        id = "BlackrockDungeons",
        name = "Blackrock Depths / Spire",
        minLvl = 52, maxLvl = 60,
        mapID = 1427, x = 0.348, y = 0.840,
        keys = { "BlackrockDepths", "LowerBlackrockSpire", "UpperBlackrockSpire" },
    },
    {
        id = "DireMaul",
        name = "Dire Maul",
        minLvl = 55, maxLvl = 60,
        mapID = 1444, x = 0.590, y = 0.450,
        keys = { "DireMaulEast", "DireMaulWest", "DireMaulNorth" },
    },
    {
        id = "Scholomance",
        name = "Scholomance",
        minLvl = 58, maxLvl = 60,
        mapID = 1422, x = 0.697, y = 0.732,
        keys = { "Scholomance" },
    },
    {
        id = "Stratholme",
        name = "Stratholme",
        minLvl = 58, maxLvl = 60,
        mapID = 1423, x = 0.300, y = 0.150,
        keys = { "Stratholme" },
    },

    -- Raids (Classic & Forever)
    {
        id = "BlackrockRaids",
        name = "Molten Core / Blackwing Lair",
        minLvl = 60, maxLvl = 60, isRaid = true,
        mapID = 1428, x = 0.290, y = 0.375,
        keys = { "MoltenCore", "BlackwingLair" },
    },
    {
        id = "Onyxia",
        name = "Onyxia's Lair",
        minLvl = 60, maxLvl = 60, isRaid = true,
        mapID = 1445, x = 0.526, y = 0.762,
        keys = { "Onyxia", "OnyxiasLairNew" },
    },
    {
        id = "Zul'Gurub",
        name = "Zul'Gurub",
        minLvl = 60, maxLvl = 60, isRaid = true,
        mapID = 1434, x = 0.538, y = 0.176,
        keys = { "Zul'Gurub" },
    },
    {
        id = "AhnQiraj",
        name = "Ahn'Qiraj (AQ20 / AQ40)",
        minLvl = 60, maxLvl = 60, isRaid = true,
        mapID = 1451, x = 0.290, y = 0.925,
        keys = { "TheRuinsofAhnQiraj", "TheTempleofAhnQiraj" },
    },
    {
        id = "Naxxramas",
        name = "Naxxramas",
        minLvl = 60, maxLvl = 60, isRaid = true,
        mapID = 1423, x = 0.395, y = 0.258,
        keys = { "Naxxramas" },
    },
    {
        id = "BarrowDeepsRaid",
        name = "Barrow Deeps",
        minLvl = 60, maxLvl = 60, isRaid = true, isForever = true,
        mapID = 1450, x = 0.520, y = 0.660,
        keys = { "BarrowDeepsRaid" },
    },
}

local activeEntries = {}
local activePins = {}
local pinPool = {}
local wishlistByInstance = {}
local promoDialog

local currentPinRoot
local zoomCallback, resetZoomCallback, hoverFlightCallback

local function L(key)
    return (Addon.L and Addon.L[key]) or key
end

local function Clamp(x, lo, hi)
    return max(lo, min(hi, x))
end

local function NormalizeName(str)
    if not str then return "" end
    return tostring(str):lower()
end

--------------------------------------------------------------------------------
-- AtlasLoot Prettier Journal Detection & Data Bridge
--------------------------------------------------------------------------------
function Dungeons.IsALJInstalled()
    return (_G.AtlasLootJournal ~= nil) and (_G.AtlasLoot_Prettier_Standalone ~= nil)
end

local function GetPrettier()
    return _G.AtlasLoot_Prettier_Standalone
end

local function GetAtlasLoot()
    return _G.AtlasLootJournal
end

local function GetLocalizedInstanceName(entry)
    local al = GetAtlasLoot()
    if al and al.ItemDB and al.ItemDB.Get and entry.keys and #entry.keys == 1 then
        local ok, modData = pcall(al.ItemDB.Get, al.ItemDB, ALJ_MODULE_KEY)
        if ok and type(modData) == "table" then
            local inst = modData[entry.keys[1]]
            if inst and inst.GetName then
                local okName, locName = pcall(inst.GetName, inst)
                if okName and type(locName) == "string" and locName ~= "" then
                    return locName
                end
            elseif inst and type(inst.name) == "string" and inst.name ~= "" then
                return inst.name
            end
        end
    end
    return entry.name
end

local function RebuildWishlistCache()
    wipe(wishlistByInstance)
    local prettier = GetPrettier()
    if not prettier or not prettier.Wishlist or not prettier.Wishlist.GetItems then return end

    local ok, items = pcall(prettier.Wishlist.GetItems, prettier.Wishlist)
    if not ok or type(items) ~= "table" then return end

    for _, item in ipairs(items) do
        if type(item) == "table" and item.itemID then
            local owned = false
            if prettier.Wishlist.GetItemOwnership then
                local okOwn, ownRes = pcall(prettier.Wishlist.GetItemOwnership, prettier.Wishlist, item.itemID)
                if okOwn and ownRes then
                    owned = true
                end
            end
            if not owned then
                local instKey = item.instance or item.subCat
                if instKey and instKey ~= "" then
                    wishlistByInstance[instKey] = wishlistByInstance[instKey] or {}
                    tinsert(wishlistByInstance[instKey], item)
                end
            end
        end
    end
end

local function CollectEntryWishlist(entry)
    local list = {}
    local firstKeyWithWish
    for _, key in ipairs(entry.keys) do
        local items = wishlistByInstance[key]
        if items and #items > 0 then
            if not firstKeyWithWish then firstKeyWithWish = key end
            for _, it in ipairs(items) do
                tinsert(list, it)
            end
        end
    end
    return list, firstKeyWithWish
end

local function CollectEntryQuests(entry)
    local prettier = GetPrettier()
    if not prettier or not prettier.QuestData or not prettier.QuestData.GetInstanceQuests then
        return nil
    end

    local playerFaction = UnitFactionGroup and UnitFactionGroup("player")
    local ready, inLog, available, completed, total = 0, 0, 0, 0, 0
    local seen = {}

    for _, key in ipairs(entry.keys) do
        local ok, quests = pcall(prettier.QuestData.GetInstanceQuests, prettier.QuestData, key)
        if ok and type(quests) == "table" then
            for _, q in ipairs(quests) do
                if type(q) == "table" and q.id and not seen[q.id] then
                    local fac = q.faction
                    if not fac or fac == "Neutral" or fac == "Both" or fac == playerFaction then
                        seen[q.id] = true
                        total = total + 1
                        local okSt, st = pcall(prettier.QuestData.GetQuestStatus, prettier.QuestData, q)
                        local state = (okSt and type(st) == "table" and st.state) or "AVAILABLE"
                        if state == "READY" then
                            ready = ready + 1
                        elseif state == "IN_LOG" then
                            inLog = inLog + 1
                        elseif state == "COMPLETED" then
                            completed = completed + 1
                        else
                            available = available + 1
                        end
                    end
                end
            end
        end
    end

    if total == 0 then return nil end
    return {
        ready = ready,
        inLog = inLog,
        available = available,
        completed = completed,
        total = total,
    }
end

local function CollectEntryBossKills(entry)
    local prettier = GetPrettier()
    local al = GetAtlasLoot()
    if not prettier or not prettier.GetBossKillCount or not al or not al.ItemDB or not al.ItemDB.Get then
        return 0, 0, 0
    end

    local okMod, modData = pcall(al.ItemDB.Get, al.ItemDB, ALJ_MODULE_KEY)
    if not okMod or type(modData) ~= "table" then return 0, 0, 0 end

    local defeatedBosses, totalBosses, totalKills = 0, 0, 0
    for _, key in ipairs(entry.keys) do
        local inst = modData[key]
        if inst and type(inst.items) == "table" then
            for idx, boss in ipairs(inst.items) do
                if type(boss) == "table" and not boss.ExtraList then
                    totalBosses = totalBosses + 1
                    local okK, kills = pcall(prettier.GetBossKillCount, prettier, key, idx)
                    if okK and type(kills) == "number" and kills > 0 then
                        defeatedBosses = defeatedBosses + 1
                        totalKills = totalKills + kills
                    end
                end
            end
        end
    end

    return defeatedBosses, totalBosses, totalKills
end

function Dungeons.OpenInJournal(instanceKey)
    local al = GetAtlasLoot()
    local prettier = GetPrettier()
    if not al or not al.GUI then return false end

    if not al.GUI.frame then
        if al.GUI.Create then
            pcall(al.GUI.Create, al.GUI)
        elseif al.GUI.Toggle then
            pcall(al.GUI.Toggle, al.GUI)
        end
    end

    local frame = al.GUI.frame
    if not frame then return false end

    if not frame:IsShown() then
        frame:Show()
    end
    if frame.Raise then
        pcall(frame.Raise, frame)
    end

    if prettier then
        if prettier.MapFrame and prettier.MapFrame:IsShown() then
            prettier.MapFrame:Hide()
        end
        if prettier.QuestFrame and prettier.QuestFrame:IsShown() then
            prettier.QuestFrame:Hide()
        end
    end
    if al.GUI.ItemFrame and al.GUI.ItemFrame.Show then
        pcall(al.GUI.ItemFrame.Show, al.GUI.ItemFrame, true)
    end

    if instanceKey then
        local sel = al.db and al.db.GUI and al.db.GUI.selected
        if sel then
            sel[2] = instanceKey
            sel[3] = 1
            sel[5] = 0
        end

        if frame.moduleSelect and frame.moduleSelect.SetSelected then
            if (sel and sel[1] ~= ALJ_MODULE_KEY) or frame.moduleSelect.selectedId ~= ALJ_MODULE_KEY then
                pcall(frame.moduleSelect.SetSelected, frame.moduleSelect, ALJ_MODULE_KEY)
            end
        end

        if frame.subCatSelect and frame.subCatSelect.SetSelected then
            pcall(frame.subCatSelect.SetSelected, frame.subCatSelect, instanceKey)
        end

        if al.GUI.ItemFrame and al.GUI.ItemFrame.Refresh then
            pcall(al.GUI.ItemFrame.Refresh, al.GUI.ItemFrame, true)
        end

        if prettier then
            if prettier.ApplySkin then pcall(prettier.ApplySkin, prettier) end
            if prettier.SkinDropDowns then pcall(prettier.SkinDropDowns, prettier) end
            if prettier.RefreshItemButtonIndicators then pcall(prettier.RefreshItemButtonIndicators, prettier) end
        end
    end

    return true
end

--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Pin Visuals, Tooltips & Interactions
--------------------------------------------------------------------------------
local function ApplyDungeonIcon(tex, isRaid)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetVertexColor(1, 1, 1, 1)
    local atlas = isRaid and "Raid" or "Dungeon"
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        tex:SetAtlas(atlas)
    else
        tex:SetTexture(isRaid and "Interface\\Minimap\\Raid" or "Interface\\Minimap\\Dungeon")
    end
end

local function FormatItemLine(item)
    local itemName = item.name
    local quality = item.quality
    if item.itemID and GetItemInfo then
        local name, _, q = GetItemInfo(item.itemID)
        if name and name ~= "" then itemName = name end
        if q ~= nil then quality = q end
    end
    local hex = QUALITY_HEX[quality or 3] or "ff0070dd"
    local label = format("|c%s%s|r", hex, itemName or ("Item #" .. tostring(item.itemID)))
    if item.bossName and item.bossName ~= "" then
        label = label .. format(" |cff999999(%s)|r", item.bossName)
    end
    return label
end

local function ShowDungeonTooltip(pin)
    local entry = pin.data
    if not entry then return end

    local TM = Addon.TaxiMap
    local nearestNode = TM and TM.FindNearestFlightNode and TM.FindNearestFlightNode(entry.u, entry.v)
    if hoverFlightCallback then
        hoverFlightCallback(nearestNode)
    end

    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT", 6, 0)
    GameTooltip:ClearLines()

    local title = entry.displayName or entry.name
    if entry.isForever then
        title = title .. " |cff2ecc71[Forever]|r"
    end
    GameTooltip:SetText(title, entry.isRaid and 0.35 or 0.45, entry.isRaid and 1.0 or 0.85, entry.isRaid and 0.45 or 1.0)

    local kindLabel = entry.isRaid and L("DUNGEON_TYPE_RAID") or L("DUNGEON_TYPE_DUNGEON")
    local lvlStr = (entry.minLvl == entry.maxLvl)
        and format(L("DUNGEON_LVL_SINGLE"), entry.minLvl)
        or format(L("DUNGEON_LVL_RANGE"), entry.minLvl, entry.maxLvl)
    GameTooltip:AddLine(kindLabel .. "  |cff999999•|r  " .. lvlStr, 0.9, 0.9, 0.9)

    -- Nearest reachable flight point + travel time
    if nearestNode and TM and TM.GetNodeRouteSummary then
        local dur, measured, timeStr = TM.GetNodeRouteSummary(nearestNode)
        local fpName = nearestNode.shortName or nearestNode.name
        if nearestNode.state == "CURRENT" then
            GameTooltip:AddLine(format(L("DUNGEON_NEAREST_CURRENT"), fpName), 0.3, 1.0, 0.4)
        elseif dur and timeStr then
            local prefix = measured and "" or L("TIME_APPROX_PREFIX")
            GameTooltip:AddLine(format(L("DUNGEON_NEAREST_FP_TIME"), fpName, prefix .. timeStr), 1.0, 0.84, 0.25)
        else
            GameTooltip:AddLine(format(L("DUNGEON_NEAREST_FP"), fpName), 1.0, 0.84, 0.25)
        end
    end

    if Dungeons.IsALJInstalled() then
        -- Boss Kill Progress
        local defeated, totalBosses, totalKills = CollectEntryBossKills(entry)
        if totalBosses > 0 and totalKills > 0 then
            GameTooltip:AddLine(format(L("DUNGEON_BOSS_KILLS"), defeated, totalBosses, totalKills), 0.82, 0.88, 0.96)
        end

        -- Open / Ready Dungeon Quests
        local qInfo = CollectEntryQuests(entry)
        if qInfo and (qInfo.ready > 0 or qInfo.inLog > 0 or qInfo.available > 0) then
            local parts = {}
            if qInfo.ready > 0 then
                tinsert(parts, format("|cff4cff4c%d %s|r", qInfo.ready, L("DUNGEON_QUEST_READY")))
            end
            if qInfo.inLog > 0 then
                tinsert(parts, format("|cffffd100%d %s|r", qInfo.inLog, L("DUNGEON_QUEST_ACTIVE")))
            end
            if qInfo.available > 0 then
                tinsert(parts, format("|cffffffff%d %s|r", qInfo.available, L("DUNGEON_QUEST_OPEN")))
            end
            GameTooltip:AddLine(L("DUNGEON_QUESTS_LABEL") .. " " .. table.concat(parts, " |cff888888•|r "), 0.9, 0.9, 0.9, true)
        end

        -- Wishlist Items
        if entry.wishlistItems and #entry.wishlistItems > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(format(L("DUNGEON_WISHLIST_HEADER"), #entry.wishlistItems), 1.0, 0.82, 0.0)
            local limit = min(#entry.wishlistItems, 6)
            for i = 1, limit do
                GameTooltip:AddLine("  " .. FormatItemLine(entry.wishlistItems[i]), 1, 1, 1)
            end
            if #entry.wishlistItems > limit then
                GameTooltip:AddLine(format(L("DUNGEON_WISHLIST_MORE"), #entry.wishlistItems - limit), 0.7, 0.7, 0.7)
            end
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L("DUNGEON_HINT_OPEN_ALJ"), 0.25, 1.0, 0.35)
        GameTooltip:AddLine(L("DUNGEON_HINT_ZOOM"), 0.55, 0.8, 1.0)
        GameTooltip:AddLine(L("DUNGEON_POWERED_BY_ALJ"), 0.65, 0.65, 0.65)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L("DUNGEON_HINT_ZOOM"), 0.55, 0.8, 1.0)
    end

    GameTooltip:Show()
end

local WING_OPEN_MAP = {
    ScarletMonastery = {
        { label = "Scarlet Monastery: Graveyard", target = "sm_graveyard" },
        { label = "Scarlet Monastery: Library", target = "sm_library" },
        { label = "Scarlet Monastery: Armory", target = "sm_armory" },
        { label = "Scarlet Monastery: Cathedral", target = "sm_cathedral" },
    },
    BlackrockDungeons = {
        { label = "Blackrock Depths", target = "blackrockdepths" },
        { label = "Lower Blackrock Spire", target = "lowerblackrock" },
        { label = "Upper Blackrock Spire", target = "upperblackrock" },
    },
    DireMaul = {
        { label = "Dire Maul: East", target = "diremaul_east" },
        { label = "Dire Maul: West", target = "diremaul_west" },
        { label = "Dire Maul: North", target = "diremaul_north" },
    },
    Stratholme = {
        { label = "Stratholme: Live (Main Gate)", target = "stratholme_live" },
        { label = "Stratholme: Undead (Service Gate)", target = "stratholme_undead" },
    },
    BlackrockRaids = {
        { label = "Molten Core", target = "moltencore" },
        { label = "Blackwing Lair", target = "blackwinglair" },
    },
    AhnQiraj = {
        { label = "Ruins of Ahn'Qiraj (AQ20)", target = "ruinsofahnqiraj" },
        { label = "Ahn'Qiraj Temple (AQ40)", target = "templeofahnqiraj" },
    },
}

local function ShowWingPicker(pin, wings)
    local picker = Dungeons._wingPicker
    if not picker then
        picker = CreateFrame("Frame", "XiusFlightDungeonPicker", UIParent, "BackdropTemplate")
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:SetFrameLevel(220)
        picker:EnableMouse(true)
        picker:SetClampedToScreen(true)
        picker:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        picker:SetBackdropColor(0.067, 0.075, 0.094, 0.98)
        picker:SetBackdropBorderColor(0.83, 0.66, 0.24, 0.9)
        picker.rows = {}
        picker:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
        picker:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
        picker:SetScript("OnEvent", function(self) if not self:IsMouseOver() then self:Hide() end end)
        Dungeons._wingPicker = picker
    end
    local w = 210
    for i, opt in ipairs(wings) do
        local row = picker.rows[i]
        if not row then
            row = CreateFrame("Button", nil, picker)
            row:SetHeight(22)
            row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.text:SetPoint("LEFT", 8, 0)
            row.text:SetJustifyH("LEFT")
            picker.rows[i] = row
        end
        row.text:SetText("|cffffd100" .. opt.label .. "|r")
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
        row:SetPoint("TOPRIGHT", -6, -6 - (i - 1) * 22)
        row:SetScript("OnClick", function()
            picker:Hide()
            local wm = ns and ns.WorldMap
            if wm and wm.OpenInstanceByKey then wm.OpenInstanceByKey(opt.target) end
        end)
        row:Show()
        w = max(w, (row.text:GetStringWidth() or 160) + 28)
    end
    for i = #wings + 1, #picker.rows do picker.rows[i]:Hide() end
    picker:SetSize(w, #wings * 22 + 12)
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", pin, "BOTTOMRIGHT", 4, 2)
    picker:Show()
end

local function AcquirePin(pinRoot)
    local pin = tremove(pinPool)
    if not pin then
        pin = CreateFrame("Button", nil, pinRoot)
        pin:SetSize(22, 22)
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local shadow = pin:CreateTexture(nil, "BACKGROUND", nil, 0)
        shadow:SetPoint("TOPLEFT", -2, 2)
        shadow:SetPoint("BOTTOMRIGHT", 2, -2)
        shadow:SetVertexColor(0, 0, 0, 0.85)
        pin.shadow = shadow

        local icon = pin:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        pin.icon = icon

        local hl = pin:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.4)
        pin.hl = hl

        -- Golden Wishlist badge (top-right corner)
        local badge = CreateFrame("Frame", nil, pin, "BackdropTemplate")
        badge:SetSize(24, 14)
        badge:SetPoint("CENTER", pin, "TOPRIGHT", 2, -1)
        badge:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        badge:SetBackdropColor(0.12, 0.08, 0.02, 0.95)
        badge:SetBackdropBorderColor(1.0, 0.82, 0.15, 1.0)
        badge:Hide()
        pin.wishBadge = badge

        local badgeText = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        badgeText:SetPoint("CENTER", badge, "CENTER", 0, 0)
        badgeText:SetFont(badgeText:GetFont(), 9, "OUTLINE")
        badgeText:SetTextColor(1.0, 0.86, 0.15, 1)
        pin.wishText = badgeText

        local label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("TOP", pin, "BOTTOM", 0, -1)
        label:SetFont(label:GetFont(), 10, "OUTLINE")
        label:SetShadowOffset(1, -1)
        label:SetShadowColor(0, 0, 0, 1)
        pin.label = label

        pin:SetScript("OnEnter", ShowDungeonTooltip)
        pin:SetScript("OnLeave", function()
            if hoverFlightCallback then
                hoverFlightCallback(nil)
            end
            GameTooltip:Hide()
        end)
        pin:SetScript("OnClick", function(self, button)
            local entry = self.data
            if not entry then return end
            if button == "RightButton" then
                if resetZoomCallback then resetZoomCallback() end
                return
            end
            if IsShiftKeyDown() then
                if zoomCallback then zoomCallback(entry.u, entry.v) end
                return
            end
            local wm = ns and ns.WorldMap
            local wings = WING_OPEN_MAP[entry.id]
            if wings and wm and wm.OpenInstanceByKey then
                GameTooltip:Hide()
                ShowWingPicker(self, wings)
                return
            end
            if wm and wm.OpenInstanceByKey and wm.OpenInstanceByKey(entry.name or entry.id) then
                GameTooltip:Hide()
                return
            end
            if Dungeons.IsALJInstalled() then
                local targetKey = entry.primaryWishKey or (entry.keys and entry.keys[1])
                Dungeons.OpenInJournal(targetKey)
            elseif zoomCallback then
                zoomCallback(entry.u, entry.v)
            end
        end)
    end
    pin:SetParent(pinRoot)
    pin:SetFrameLevel(max(1, pinRoot:GetFrameLevel() + 8))
    pin:Show()
    return pin
end

function Dungeons.Release()
    for i = #activePins, 1, -1 do
        local p = activePins[i]
        p.data = nil
        p:Hide()
        pinPool[#pinPool + 1] = p
        activePins[i] = nil
    end
    wipe(activeEntries)
end

local function ResolveEntryCoords(def)
    local l, r, t, b = E.Rect(def.mapID)
    if l then
        return l + def.x * (r - l), t + def.y * (b - t)
    end
    if def.fallbackMapID then
        l, r, t, b = E.Rect(def.fallbackMapID)
        if l then
            return l + def.fx * (r - l), t + def.fy * (b - t)
        end
    end
    return nil, nil
end

function Dungeons.Rebuild(pinRoot, onZoomTo, onResetZoom, onHoverFlightNode)
    currentPinRoot = pinRoot or currentPinRoot
    zoomCallback = onZoomTo or zoomCallback
    resetZoomCallback = onResetZoom or resetZoomCallback
    hoverFlightCallback = onHoverFlightNode or hoverFlightCallback

    Dungeons.Release()
    if not currentPinRoot or not Addon.Config.Get("showDungeons") then return end

    local aljActive = Dungeons.IsALJInstalled()
    if aljActive then
        RebuildWishlistCache()
    else
        wipe(wishlistByInstance)
    end

    for _, def in ipairs(ENTRANCES) do
        local u, v = ResolveEntryCoords(def)
        if u and v then
            local entry = {
                id = def.id,
                name = def.name,
                displayName = aljActive and GetLocalizedInstanceName(def) or def.name,
                isRaid = def.isRaid and true or false,
                isForever = def.isForever and true or false,
                minLvl = def.minLvl,
                maxLvl = def.maxLvl,
                keys = def.keys,
                u = u,
                v = v,
            }

            if aljActive then
                local wItems, firstWishKey = CollectEntryWishlist(def)
                entry.wishlistItems = wItems
                entry.wishlistCount = #wItems
                entry.primaryWishKey = firstWishKey
            else
                entry.wishlistItems = nil
                entry.wishlistCount = 0
            end

            activeEntries[#activeEntries + 1] = entry

            local pin = AcquirePin(currentPinRoot)
            pin.data = entry
            ApplyDungeonIcon(pin.icon, entry.isRaid)
            ApplyDungeonIcon(pin.shadow, entry.isRaid)
            ApplyDungeonIcon(pin.hl, entry.isRaid)
            pin.shadow:SetVertexColor(0, 0, 0, 0.85)

            pin.label:SetText(entry.displayName)
            if entry.isRaid then
                pin.label:SetTextColor(0.45, 1.0, 0.55, 1)
            elseif entry.isForever then
                pin.label:SetTextColor(0.35, 0.92, 0.82, 1)
            else
                pin.label:SetTextColor(0.55, 0.85, 1.0, 1)
            end

            if entry.wishlistCount and entry.wishlistCount > 0 then
                pin.wishText:SetText("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:9:9:0:0|t" .. entry.wishlistCount)
                local bw = max(22, pin.wishText:GetStringWidth() + 8)
                pin.wishBadge:SetSize(bw, 14)
                pin.wishBadge:Show()
            else
                pin.wishBadge:Hide()
            end

            activePins[#activePins + 1] = pin
        end
    end
end

function Dungeons.Layout(view, camZoom, worldToViewPx, searchFilter)
    if not view or #activePins == 0 then return end

    if not Addon.Config.Get("showDungeons") then
        for _, pin in ipairs(activePins) do
            pin:Hide()
        end
        return
    end

    local vw, vh = view:GetSize()
    if vw <= 0 or vh <= 0 then return end

    local pinSize = Clamp(18 + log(max(1, camZoom)) * 3.2, 18, 28)
    local showLabels = camZoom >= 3.2
    local hasSearch = (searchFilter and searchFilter ~= "")

    for _, pin in ipairs(activePins) do
        local entry = pin.data
        if entry then
            local x, y = worldToViewPx(entry.u, entry.v)
            if x >= -30 and x <= vw + 30 and y >= -30 and y <= vh + 30 then
                local isMatch = hasSearch and (
                    NormalizeName(entry.displayName):find(searchFilter, 1, true) ~= nil
                    or NormalizeName(entry.name):find(searchFilter, 1, true) ~= nil
                )

                pin:SetSize(pinSize, pinSize)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", view, "TOPLEFT", x, -y)

                if hasSearch then
                    pin:SetAlpha(isMatch and 1.0 or 0.22)
                else
                    pin:SetAlpha(1.0)
                end

                pin.label:SetShown(isMatch or showLabels or (entry.wishlistCount and entry.wishlistCount > 0 and camZoom >= 1.8))
                pin:Show()
            else
                pin:Hide()
            end
        end
    end
end

function Dungeons.FindFirstMatch(searchFilter)
    if not searchFilter or searchFilter == "" or not Addon.Config.Get("showDungeons") then
        return nil
    end
    for _, entry in ipairs(activeEntries) do
        if NormalizeName(entry.displayName):find(searchFilter, 1, true)
            or NormalizeName(entry.name):find(searchFilter, 1, true)
        then
            return entry
        end
    end
    return nil
end

function Dungeons.GetNearbyWishlistSummary(u, v, maxDist)
    if not Dungeons.IsALJInstalled() or not u or not v or #activeEntries == 0 then
        return nil
    end
    maxDist = maxDist or 0.065
    local maxDistSq = maxDist * maxDist
    local results = {}

    for _, entry in ipairs(activeEntries) do
        if entry.wishlistCount and entry.wishlistCount > 0 then
            local du = entry.u - u
            local dv = entry.v - v
            local dSq = du * du + dv * dv
            if dSq <= maxDistSq then
                tinsert(results, {
                    name = entry.displayName or entry.name,
                    count = entry.wishlistCount,
                    distSq = dSq,
                })
            end
        end
    end

    if #results == 0 then return nil end
    table.sort(results, function(a, b) return a.distSq < b.distSq end)
    return results
end
