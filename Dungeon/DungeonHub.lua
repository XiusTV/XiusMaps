--[[
    Xius Maps — Xius Dungeons tab
    Unified dungeon/raid maps and loot browser hosted inside WorldMapFrame.
    PvP, Reputation, and Crafting stay as loot-only sub-tabs.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_max = math.max
local math_min = math.min
local string_lower = string.lower
local string_find = string.find

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local C_Item = C_Item
local C_Spell = C_Spell
local UIParent = UIParent
local GetItemInfo = GetItemInfo
local IsShiftKeyDown = IsShiftKeyDown
local IsControlKeyDown = IsControlKeyDown
local DressUpItemLink = DressUpItemLink
local ChatEdit_InsertLink = ChatEdit_InsertLink
local SetPortraitTextureFromCreatureDisplayID = SetPortraitTextureFromCreatureDisplayID
local ITEM_QUALITY_COLORS = ITEM_QUALITY_COLORS
local UnitFactionGroup = UnitFactionGroup

local Safe = ns.Safe
local Hub = {}
ns.DungeonHub = Hub

local host = nil
local root = nil
local eventFrame = CreateFrame("Frame")
local listRows = {}
local bossRows = {}
local itemRows = {}
local filterMenu = nil
local continentMenu = nil
local syncingBoss = false

local state = {
    category = "dungeons",
    instanceID = nil,
    bossID = nil,
    bossIndex = nil,
    search = "",
    armorFilter = "ALL",
    view = "map", -- "map" or "loot" for instance categories
    bossTab = "loot", -- "loot" or "abilities"
    continentFilter = nil,
}

local portraitAge = 0
local portraitCache = setmetatable({}, { __mode = "k" })
local spellRequested = {}

local function EncounterEntryForBoss(instanceID, bossID)
    local enc = instanceID and ns.DungeonEncounters and ns.DungeonEncounters[instanceID]
    local list = enc and enc.list
    if not list or not bossID then
        return nil
    end
    for i = 1, #list do
        if list[i] and list[i].id == bossID then
            return list[i]
        end
    end
    return nil
end

local function ApplyBossPortrait(tex, displayID, isRare)
    if not tex then
        return
    end
    local key = displayID or (isRare and "rare" or "boss")
    local cached = portraitCache[tex]
    if cached and cached.key == key and cached.age == portraitAge then
        return
    end
    portraitCache[tex] = { key = key, age = portraitAge }
    if displayID and SetPortraitTextureFromCreatureDisplayID then
        pcall(SetPortraitTextureFromCreatureDisplayID, tex, displayID)
        tex:SetTexCoord(0, 1, 0, 1)
    else
        tex:SetTexture(isRare and "Interface\\Icons\\INV_Misc_Head_Dragon_01" or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

local function InsertChatLink(link)
    if not link then
        return
    end
    local util = _G.ChatFrameUtil
    if type(util) == "table" and type(util.InsertLink) == "function" then
        pcall(util.InsertLink, link)
    elseif ChatEdit_InsertLink then
        pcall(ChatEdit_InsertLink, link)
    end
end

local CONTINENT_FILTERS = {
    { id = "all", label = "All Continents", short = "All", tip = "Show every dungeon" },
    { id = "ek", label = "Eastern Kingdoms", short = "EK", tip = "Eastern Kingdoms" },
    { id = "kalimdor", label = "Kalimdor", short = "Kalimdor", tip = "Kalimdor" },
}

local ARMOR_FILTERS = {
    { value = "ALL", text = "All Items" },
    { value = "CLOTH", text = "Cloth" },
    { value = "LEATHER", text = "Leather" },
    { value = "MAIL", text = "Mail" },
    { value = "PLATE", text = "Plate" },
    { value = "WEAPON", text = "Weapons" },
    { value = "ACCESSORY", text = "Rings / Neck / Trinket" },
}

local EQUIP_LABELS = {
    INVTYPE_HEAD = "Head",
    INVTYPE_NECK = "Neck",
    INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_CHEST = "Chest",
    INVTYPE_ROBE = "Chest",
    INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs",
    INVTYPE_FEET = "Feet",
    INVTYPE_WRIST = "Wrist",
    INVTYPE_HAND = "Hands",
    INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket",
    INVTYPE_CLOAK = "Back",
    INVTYPE_WEAPON = "One-Hand",
    INVTYPE_SHIELD = "Shield",
    INVTYPE_2HWEAPON = "Two-Hand",
    INVTYPE_WEAPONMAINHAND = "Main Hand",
    INVTYPE_WEAPONOFFHAND = "Off Hand",
    INVTYPE_HOLDABLE = "Held In Off-Hand",
    INVTYPE_RANGED = "Ranged",
    INVTYPE_RANGEDRIGHT = "Ranged",
}

local function BackdropTemplate()
    return _G.BackdropTemplateMixin and "BackdropTemplate" or nil
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function EncounterBossID(instanceID, encIdx)
    local enc = instanceID and ns.DungeonEncounters and ns.DungeonEncounters[instanceID]
    local entry = enc and enc.list and encIdx and enc.list[encIdx]
    return entry and entry.id or nil
end

local function EncounterIndexForBoss(instanceID, bossID)
    local enc = instanceID and ns.DungeonEncounters and ns.DungeonEncounters[instanceID]
    local list = enc and enc.list
    if not list or not bossID then
        return nil
    end
    for i = 1, #list do
        if list[i] and list[i].id == bossID then
            return i
        end
    end
    return nil
end

local function ApplyTheme(frame, role, opts)
    local lib = SettingsLib()
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(frame, role or "inset", opts)
        return
    end
    if frame and frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(0.06, 0.06, 0.08, (opts and opts.alpha) or 0.86)
        frame:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    end
end

local function IsInstanceCategory(cat)
    return cat == "dungeons" or cat == "raids"
end

local function NormalizeContinentFilter(value)
    if value == "ek" or value == "kalimdor" or value == "all" then
        return value
    end
    return "all"
end

local function CurrentContinentFilter()
    if state.continentFilter then
        return NormalizeContinentFilter(state.continentFilter)
    end
    local db = ns.GetDB and ns.GetDB()
    local saved = db and db.dungeon and db.dungeon.continentFilter
    state.continentFilter = NormalizeContinentFilter(saved)
    return state.continentFilter
end

local function SaveContinentFilter(value)
    value = NormalizeContinentFilter(value)
    state.continentFilter = value
    local db = ns.GetDB and ns.GetDB()
    if db then
        db.dungeon = db.dungeon or {}
        db.dungeon.continentFilter = value
    end
    return value
end

local function InstanceContinent(ins)
    if not ins then
        return nil
    end
    if ins.continent ~= nil then
        return ins.continent
    end
    local meta = ns.DungeonData and ns.DungeonData[ins.id]
    if meta and meta.continent ~= nil then
        return meta.continent
    end
    local ent = ns.DungeonEntrances and ns.DungeonEntrances[ins.id]
    return ent and ent.c or nil
end

local function InstanceMatchesContinent(ins, filter)
    if filter ~= "ek" and filter ~= "kalimdor" then
        return true
    end
    local continent = InstanceContinent(ins)
    if filter == "ek" then
        return continent == 0
    end
    return continent == 1
end

local function ContinentLabel(filterId)
    for i = 1, #CONTINENT_FILTERS do
        if CONTINENT_FILTERS[i].id == filterId then
            return CONTINENT_FILTERS[i].label
        end
    end
    return "All Continents"
end

local function RefreshContinentDropdown()
    if not (root and root.continentDropBtn and root.continentDropBtn.caption) then
        return
    end
    root.continentDropBtn.caption:SetText(ContinentLabel(CurrentContinentFilter()))
end

local function HideDropdownMenus()
    if filterMenu and filterMenu:IsShown() then
        filterMenu:Hide()
    end
    if continentMenu and continentMenu:IsShown() then
        continentMenu:Hide()
    end
end

local itemRequested = {}
local itemFailed = {}
local itemRefreshQueued = false
local QueueItemRefresh

local function ReadItemInfo(itemID)
    local name, link, quality, itemType, itemSubType, equipLoc, icon
    if C_Item and C_Item.GetItemInfo then
        local ok, n, l, q, _, _, iType, iSub, _, eLoc, tx = pcall(C_Item.GetItemInfo, itemID)
        if ok then
            name, link, quality = Safe.String(n), Safe.String(l), Safe.Number(q)
            itemType, itemSubType, equipLoc, icon = Safe.String(iType), Safe.String(iSub), Safe.String(eLoc), tx
        end
    end
    if not name and GetItemInfo then
        local ok, n, l, q, _, _, iType, iSub, _, eLoc, tx = pcall(GetItemInfo, itemID)
        if ok then
            name, link, quality = Safe.String(n), Safe.String(l), Safe.Number(q)
            itemType, itemSubType, equipLoc, icon = Safe.String(iType), Safe.String(iSub), Safe.String(eLoc), tx
        end
    end
    return name, link, quality, itemType, itemSubType, equipLoc, icon
end

local function ReadItemInstant(itemID)
    if not (C_Item and C_Item.GetItemInfoInstant) then
        return nil, nil, nil, nil, nil
    end
    local ok, _, iType, iSub, eLoc, tx, classID = pcall(C_Item.GetItemInfoInstant, itemID)
    if not ok then
        return nil, nil, nil, nil, nil
    end
    if Safe.IsSecret(tx) then
        tx = nil
    end
    return Safe.String(iType), Safe.String(iSub), Safe.String(eLoc), tx, Safe.Number(classID)
end

local function ItemSortTier(itemID, itemType, equipLoc, classID)
    if classID == 9 or string_lower(tostring(itemType or "")) == "recipe" then
        return 3
    end
    if itemID >= 251340 and itemID <= 254500 then
        return 3
    end
    if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
        return 1
    end
    return 2
end

local function RequestItem(itemID)
    if itemRequested[itemID] or itemFailed[itemID] then
        return
    end
    itemRequested[itemID] = true
    if C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    -- ContinueOnItemLoad covers clients that finish the load without the
    -- event the loot browser is waiting on.
    if Item and Item.CreateFromItemID then
        local ok, item = pcall(Item.CreateFromItemID, Item, itemID)
        if ok and item and item.ContinueOnItemLoad then
            item:ContinueOnItemLoad(function()
                if QueueItemRefresh then
                    QueueItemRefresh()
                end
            end)
        end
    end
end

local function QueryItem(itemID)
    local name, link, quality, itemType, itemSubType, equipLoc, icon = ReadItemInfo(itemID)
    local classID
    if not icon or not equipLoc or not itemType then
        local iType, iSub, eLoc, tx, cID = ReadItemInstant(itemID)
        itemType = itemType or iType
        itemSubType = itemSubType or iSub
        equipLoc = equipLoc or eLoc
        icon = icon or tx
        classID = cID
    else
        local _, _, _, _, cID = ReadItemInstant(itemID)
        classID = cID
    end
    if not quality and C_Item and C_Item.GetItemQualityByID then
        local ok, q = pcall(C_Item.GetItemQualityByID, itemID)
        if ok then
            quality = Safe.Number(q)
        end
    end
    if not name then
        RequestItem(itemID)
    end
    return name, link, quality or 1, itemType, itemSubType, equipLoc, icon, classID
end

local function MatchesArmor(itemType, itemSubType, equipLoc, filterVal)
    if filterVal == "ALL" then
        return true
    end
    local subLow = string_lower(tostring(itemSubType or ""))
    local typeLow = string_lower(tostring(itemType or ""))
    if filterVal == "CLOTH" then
        return subLow == "cloth"
    elseif filterVal == "LEATHER" then
        return subLow == "leather"
    elseif filterVal == "MAIL" then
        return subLow == "mail"
    elseif filterVal == "PLATE" then
        return subLow == "plate"
    elseif filterVal == "WEAPON" then
        return typeLow == "weapon" or equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE"
    elseif filterVal == "ACCESSORY" then
        return equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_NECK" or equipLoc == "INVTYPE_TRINKET" or equipLoc == "INVTYPE_CLOAK"
    end
    return true
end

local function HidePool(pool)
    for i = 1, #pool do
        pool[i]:Hide()
    end
end

local function AcquireListRow(idx, parent)
    local row = listRows[idx]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, parent)
    row:SetHeight(20)
    local sel = row:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    sel:SetColorTexture(0.90, 0.65, 0.12, 0.24)
    sel:Hide()
    row.sel = sel
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.25, 0.14)
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", 6, 0)
    text:SetPoint("RIGHT", -4, 0)
    text:SetJustifyH("LEFT")
    if text.SetWordWrap then
        text:SetWordWrap(false)
    end
    row.text = text
    row._id = nil
    row:SetScript("OnClick", function(self)
        if not self._id then
            return
        end
        state.instanceID = self._id
        state.bossID = nil
        state.bossIndex = nil
        if IsInstanceCategory(state.category) then
            state.view = "map"
        end
        Hub.Refresh()
    end)
    listRows[idx] = row
    return row
end

local function AcquireBossRow(idx, parent)
    local row = bossRows[idx]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, parent)
    row:SetHeight(22)
    local sel = row:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    sel:SetColorTexture(0.90, 0.65, 0.12, 0.24)
    sel:Hide()
    row.sel = sel
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.25, 0.14)
    local portrait = row:CreateTexture(nil, "ARTWORK")
    portrait:SetSize(18, 18)
    portrait:SetPoint("LEFT", 4, 0)
    row.portrait = portrait
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", portrait, "RIGHT", 5, 0)
    text:SetPoint("RIGHT", -4, 0)
    text:SetJustifyH("LEFT")
    if text.SetWordWrap then
        text:SetWordWrap(false)
    end
    row.text = text
    row._bossID = nil
    row:SetScript("OnClick", function(self)
        state.bossID = self._bossID
        local encIdx = EncounterIndexForBoss(state.instanceID, self._bossID)
        state.bossIndex = encIdx
        if IsInstanceCategory(state.category) and ns.Dungeon and ns.Dungeon.SelectBoss and encIdx then
            syncingBoss = true
            ns.Dungeon.SelectBoss(encIdx)
            syncingBoss = false
        end
        Hub.Refresh()
    end)
    bossRows[idx] = row
    return row
end

local function AcquireItemRow(idx, parent)
    local row = itemRows[idx]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, parent)
    row:SetHeight(32)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("LEFT", 6, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon
    local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameFS:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    nameFS:SetPoint("RIGHT", row, "RIGHT", -64, 0)
    nameFS:SetJustifyH("LEFT")
    row.nameFS = nameFS
    local subFS = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    subFS:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 1)
    subFS:SetPoint("RIGHT", row, "RIGHT", -64, 0)
    subFS:SetJustifyH("LEFT")
    row.subFS = subFS
    local rateFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rateFS:SetPoint("RIGHT", -6, 0)
    rateFS:SetTextColor(1, 0.82, 0)
    row.rateFS = rateFS
    row._itemID = nil
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        if self._spellID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetSpellByID then
                pcall(GameTooltip.SetSpellByID, GameTooltip, self._spellID)
            else
                GameTooltip:SetText(self._spellName or ("Spell #" .. tostring(self._spellID)), 1, 0.82, 0)
            end
            GameTooltip:Show()
            return
        end
        if not self._itemID then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, self._link or ("item:" .. tostring(self._itemID)))
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    row:SetScript("OnClick", function(self)
        if self._spellID and IsShiftKeyDown and IsShiftKeyDown() then
            local link = C_Spell and C_Spell.GetSpellLink and Safe.String(select(2, pcall(C_Spell.GetSpellLink, self._spellID))) or nil
            if not link then
                link = "|cff71d5ff|Hspell:" .. tostring(self._spellID) .. "|h[" .. (self._spellName or ("Spell #" .. tostring(self._spellID))) .. "]|h|r"
            end
            InsertChatLink(link)
            return
        end
        if self._link and IsShiftKeyDown and IsShiftKeyDown() then
            InsertChatLink(self._link)
        elseif self._link and IsControlKeyDown and IsControlKeyDown() and DressUpItemLink then
            pcall(DressUpItemLink, self._link)
        end
    end)
    itemRows[idx] = row
    return row
end

local function ShowFilterMenu(anchor)
    if continentMenu and continentMenu:IsShown() then
        continentMenu:Hide()
    end
    if filterMenu and filterMenu:IsShown() then
        filterMenu:Hide()
        return
    end
    if not filterMenu then
        filterMenu = CreateFrame("Frame", nil, UIParent, BackdropTemplate())
        filterMenu:SetFrameStrata("TOOLTIP")
        filterMenu:SetClampedToScreen(true)
        ApplyTheme(filterMenu, "compact", { alpha = 0.96 })
    end
    local n = #ARMOR_FILTERS
    filterMenu:SetSize(168, 8 + n * 18)
    filterMenu:ClearAllPoints()
    filterMenu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
    for i = 1, n do
        local entry = ARMOR_FILTERS[i]
        local btn = filterMenu["btn" .. i]
        if not btn then
            btn = CreateFrame("Button", nil, filterMenu)
            btn:SetHeight(18)
            btn:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 18)
            btn:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 18)
            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 0.82, 0.25, 0.16)
            local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", 4, 0)
            btn.text = fs
            filterMenu["btn" .. i] = btn
        end
        btn.text:SetText(entry.text)
        btn.text:SetTextColor(state.armorFilter == entry.value and 1 or 0.92, state.armorFilter == entry.value and 0.82 or 0.92, state.armorFilter == entry.value and 0 or 0.92)
        btn:SetScript("OnClick", function()
            state.armorFilter = entry.value
            filterMenu:Hide()
            Hub.RefreshItems()
        end)
        btn:Show()
    end
    filterMenu:Show()
end

local function ShowContinentMenu(anchor)
    if filterMenu and filterMenu:IsShown() then
        filterMenu:Hide()
    end
    if continentMenu and continentMenu:IsShown() then
        continentMenu:Hide()
        return
    end
    if not continentMenu then
        continentMenu = CreateFrame("Frame", nil, UIParent, BackdropTemplate())
        continentMenu:SetFrameStrata("TOOLTIP")
        continentMenu:SetClampedToScreen(true)
        ApplyTheme(continentMenu, "compact", { alpha = 0.96 })
    end
    local n = #CONTINENT_FILTERS
    local menuW = math_max(150, math.floor((Safe.Width(anchor, 160) or 160) + 0.5))
    continentMenu:SetSize(menuW, 8 + n * 20)
    continentMenu:ClearAllPoints()
    continentMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    local curFilter = CurrentContinentFilter()
    for i = 1, n do
        local spec = CONTINENT_FILTERS[i]
        local btn = continentMenu["btn" .. i]
        if not btn then
            btn = CreateFrame("Button", nil, continentMenu)
            btn:SetHeight(20)
            btn:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
            btn:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 20)
            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 0.82, 0.25, 0.16)
            local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", 6, 0)
            fs:SetPoint("RIGHT", -4, 0)
            fs:SetJustifyH("LEFT")
            if fs.SetWordWrap then
                fs:SetWordWrap(false)
            end
            btn.text = fs
            continentMenu["btn" .. i] = btn
        end
        btn.text:SetText(spec.label)
        if curFilter == spec.id then
            btn.text:SetTextColor(1, 0.82, 0)
        else
            btn.text:SetTextColor(0.92, 0.92, 0.92)
        end
        btn:SetScript("OnClick", function()
            SaveContinentFilter(spec.id)
            continentMenu:Hide()
            if root and root.listScroll then
                root.listScroll:SetVerticalScroll(0)
            end
            Hub.Refresh()
        end)
        btn:Show()
    end
    continentMenu:Show()
end

local function LayoutRoot()
    if not root then
        return
    end
    local w = Safe.Width(root, 0) or 0
    local h = Safe.Height(root, 0) or 0
    if w < 80 or h < 80 then
        return
    end
    local pad = 8
    local catLeft = 56
    local btnH = 22
    local gap = 4
    local catCount = root.catBtns and #root.catBtns or 0
    local instanceView = IsInstanceCategory(state.category)
    local rightReserve = instanceView and 128 or pad
    local catArea = math_max(180, w - catLeft - rightReserve - pad)
    local btnW = 88
    if catCount > 0 then
        btnW = math_max(60, math_min(88, math.floor((catArea - gap * (catCount - 1)) / catCount)))
    end
    for i = 1, catCount do
        local btn = root.catBtns[i]
        btn:SetSize(btnW, btnH)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", root, "TOPLEFT", catLeft + (i - 1) * (btnW + gap), -pad)
    end
    if root.lootBtn and root.mapBtn then
        root.lootBtn:ClearAllPoints()
        root.lootBtn:SetPoint("TOPRIGHT", root, "TOPRIGHT", -pad, -pad)
        root.mapBtn:ClearAllPoints()
        root.mapBtn:SetPoint("RIGHT", root.lootBtn, "LEFT", -gap, 0)
    end
    local bodyTop = -(pad + btnH + pad)
    local showContinent = state.category == "dungeons"
    local listW = math_max(168, math_min(196, math.floor(w * 0.21)))
    local maxList = math_max(160, w - pad * 2 - 260)
    if listW > maxList then
        listW = maxList
    end
    if root.left then
        root.left:ClearAllPoints()
        root.left:SetPoint("TOPLEFT", root, "TOPLEFT", pad, bodyTop)
        root.left:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", pad, pad)
        root.left:SetWidth(listW)
    end
    if root.listChild then
        root.listChild:SetWidth(math_max(80, listW - 30))
    end
    if root.continentDropBtn then
        root.continentDropBtn:SetShown(showContinent)
        RefreshContinentDropdown()
    end
    if root.listScroll and root.left then
        root.listScroll:ClearAllPoints()
        root.listScroll:SetPoint("TOPLEFT", root.left, "TOPLEFT", 4, showContinent and -30 or -4)
        root.listScroll:SetPoint("BOTTOMRIGHT", root.left, "BOTTOMRIGHT", -24, 4)
    end
    if root.mapPane then
        root.mapPane:ClearAllPoints()
        root.mapPane:SetPoint("TOPLEFT", root.left, "TOPRIGHT", pad, 0)
        root.mapPane:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -pad, pad)
    end
    if root.lootPane then
        root.lootPane:ClearAllPoints()
        root.lootPane:SetPoint("TOPLEFT", root.left, "TOPRIGHT", pad, 0)
        root.lootPane:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -pad, pad)
    end
    local rightW = math_max(220, w - listW - pad * 3)
    local bossW = math_max(148, math_min(192, math.floor(rightW * 0.30)))
    if root.bossBox then
        root.bossBox:ClearAllPoints()
        root.bossBox:SetPoint("TOPLEFT", root.lootPane, "TOPLEFT", 0, 0)
        root.bossBox:SetPoint("BOTTOMLEFT", root.lootPane, "BOTTOMLEFT", 0, 0)
        root.bossBox:SetWidth(bossW)
    end
    if root.bossChild then
        root.bossChild:SetWidth(math_max(80, bossW - 30))
    end
    if root.itemBox then
        root.itemBox:ClearAllPoints()
        root.itemBox:SetPoint("TOPLEFT", root.bossBox, "TOPRIGHT", pad, 0)
        root.itemBox:SetPoint("BOTTOMRIGHT", root.lootPane, "BOTTOMRIGHT", 0, 0)
    end
    local itemPaneW = math_max(180, rightW - bossW - pad)
    if root.searchBox and root.filterBtn and root.itemBox then
        root.filterBtn:ClearAllPoints()
        root.filterBtn:SetPoint("TOPRIGHT", root.itemBox, "TOPRIGHT", -6, -26)
        root.searchBox:ClearAllPoints()
        root.searchBox:SetPoint("TOPLEFT", root.itemBox, "TOPLEFT", 12, -27)
        root.searchBox:SetPoint("RIGHT", root.filterBtn, "LEFT", -8, 0)
    end
    if root.itemChild then
        root.itemChild:SetWidth(math_max(120, itemPaneW - 32))
    end
end

function Hub.Layout()
    LayoutRoot()
end

local function LayoutPanes()
    if not root then
        return
    end
    LayoutRoot()
    local instanceView = IsInstanceCategory(state.category)
    local showMap = instanceView and state.view == "map"
    root.mapBtn:SetShown(instanceView)
    root.lootBtn:SetShown(instanceView)
    root.mapPane:SetShown(showMap)
    root.lootPane:SetShown(not showMap)
    if root.continentDropBtn then
        root.continentDropBtn:SetShown(state.category == "dungeons")
    end
    if showMap and state.instanceID and ns.Dungeon and ns.Dungeon.AttachMap then
        ns.Dungeon.AttachMap(root.mapPane, state.instanceID, nil)
    elseif ns.Dungeon and ns.Dungeon.HideMap then
        ns.Dungeon.HideMap()
    end
end

local function EnsureRoot(parent)
    if root then
        if parent and root:GetParent() ~= parent then
            root:SetParent(parent)
            root:ClearAllPoints()
            root:SetAllPoints(parent)
        end
        return root
    end
    root = CreateFrame("Frame", "XiusMapsDungeonHub", parent)
    root:SetAllPoints(parent)
    root:SetFrameLevel(((parent and parent.GetFrameLevel and parent:GetFrameLevel()) or 1) + 4)
    local hubBg = root:CreateTexture(nil, "BACKGROUND", nil, -8)
    hubBg:SetAllPoints(root)
    hubBg:SetColorTexture(0.04, 0.04, 0.05, 1)
    root._hubBg = hubBg
    root:SetScript("OnSizeChanged", function()
        LayoutRoot()
    end)

    local cats = ns.LootData.GetCategories()
    root.catBtns = {}
    for i = 1, #cats do
        local c = cats[i]
        local btn = CreateFrame("Button", nil, root, "UIPanelButtonTemplate")
        btn:SetSize(88, 22)
        btn:SetPoint("TOPLEFT", root, "TOPLEFT", 56 + (i - 1) * 92, -8)
        btn:SetText(c.label)
        btn._catId = c.id
        btn:SetScript("OnClick", function()
            state.category = c.id
            state.instanceID = nil
            state.bossID = nil
            state.bossIndex = nil
            state.view = IsInstanceCategory(c.id) and "map" or "loot"
            Hub.Refresh()
        end)
        root.catBtns[i] = btn
    end

    local mapBtn = CreateFrame("Button", nil, root, "UIPanelButtonTemplate")
    mapBtn:SetSize(56, 22)
    mapBtn:SetPoint("TOPRIGHT", root, "TOPRIGHT", -72, -8)
    mapBtn:SetText("Map")
    mapBtn:SetScript("OnClick", function()
        state.view = "map"
        Hub.Refresh()
    end)
    root.mapBtn = mapBtn

    local lootBtn = CreateFrame("Button", nil, root, "UIPanelButtonTemplate")
    lootBtn:SetSize(56, 22)
    lootBtn:SetPoint("LEFT", mapBtn, "RIGHT", 4, 0)
    lootBtn:SetText("Loot")
    lootBtn:SetScript("OnClick", function()
        state.view = "loot"
        Hub.Refresh()
    end)
    root.lootBtn = lootBtn

    local left = CreateFrame("Frame", nil, root, BackdropTemplate())
    left:SetPoint("TOPLEFT", root, "TOPLEFT", 8, -38)
    left:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 8, 8)
    left:SetWidth(184)
    ApplyTheme(left, "inset", { alpha = 0.78 })
    root.left = left

    local listScroll = CreateFrame("ScrollFrame", "XiusMapsDungeonHubList", left, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 4, -30)
    listScroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local listChild = CreateFrame("Frame", nil, listScroll)
    listChild:SetSize(154, 40)
    listScroll:SetScrollChild(listChild)
    root.listScroll = listScroll
    root.listChild = listChild

    local continentDropBtn = CreateFrame("Button", nil, left, BackdropTemplate())
    continentDropBtn:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -4)
    continentDropBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -4, -4)
    continentDropBtn:SetHeight(22)
    ApplyTheme(continentDropBtn, "compact", { alpha = 0.90 })
    local cHl = continentDropBtn:CreateTexture(nil, "HIGHLIGHT")
    cHl:SetAllPoints()
    cHl:SetColorTexture(1, 0.82, 0.25, 0.14)
    local cCaption = continentDropBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cCaption:SetPoint("LEFT", continentDropBtn, "LEFT", 7, 0)
    cCaption:SetPoint("RIGHT", continentDropBtn, "RIGHT", -20, 0)
    cCaption:SetJustifyH("LEFT")
    if cCaption.SetWordWrap then
        cCaption:SetWordWrap(false)
    end
    cCaption:SetTextColor(1, 0.88, 0.45)
    cCaption:SetText(ContinentLabel(CurrentContinentFilter()))
    continentDropBtn.caption = cCaption
    local cChevron = continentDropBtn:CreateTexture(nil, "ARTWORK")
    cChevron:SetSize(14, 14)
    cChevron:SetPoint("RIGHT", continentDropBtn, "RIGHT", -4, 0)
    cChevron:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    continentDropBtn:SetScript("OnClick", function(self)
        ShowContinentMenu(self)
    end)
    continentDropBtn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Filter Dungeons by Continent", 1, 0.82, 0)
            GameTooltip:Show()
        end
    end)
    continentDropBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    root.continentDropBtn = continentDropBtn

    local mapPane = CreateFrame("Frame", nil, root)
    mapPane:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
    mapPane:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -8, 8)
    root.mapPane = mapPane

    local lootPane = CreateFrame("Frame", nil, root)
    lootPane:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
    lootPane:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -8, 8)
    root.lootPane = lootPane

    local bossBox = CreateFrame("Frame", nil, lootPane, BackdropTemplate())
    bossBox:SetPoint("TOPLEFT", lootPane, "TOPLEFT", 0, 0)
    bossBox:SetPoint("BOTTOMLEFT", lootPane, "BOTTOMLEFT", 0, 0)
    bossBox:SetWidth(172)
    root.bossBox = bossBox
    ApplyTheme(bossBox, "inset", { alpha = 0.78 })
    local bossScroll = CreateFrame("ScrollFrame", "XiusMapsDungeonHubBosses", bossBox, "UIPanelScrollFrameTemplate")
    bossScroll:SetPoint("TOPLEFT", 4, -4)
    bossScroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local bossChild = CreateFrame("Frame", nil, bossScroll)
    bossChild:SetSize(142, 40)
    bossScroll:SetScrollChild(bossChild)
    root.bossChild = bossChild

    local itemBox = CreateFrame("Frame", nil, lootPane, BackdropTemplate())
    itemBox:SetPoint("TOPLEFT", bossBox, "TOPRIGHT", 8, 0)
    itemBox:SetPoint("BOTTOMRIGHT", lootPane, "BOTTOMRIGHT", 0, 0)
    root.itemBox = itemBox
    ApplyTheme(itemBox, "inset", { alpha = 0.78 })
    local headerPortrait = itemBox:CreateTexture(nil, "ARTWORK")
    headerPortrait:SetSize(20, 20)
    headerPortrait:SetPoint("TOPLEFT", itemBox, "TOPLEFT", 6, -4)
    headerPortrait:Hide()
    root.headerPortrait = headerPortrait

    local abilitiesTabBtn = CreateFrame("Button", nil, itemBox, "UIPanelButtonTemplate")
    abilitiesTabBtn:SetSize(64, 18)
    abilitiesTabBtn:SetPoint("TOPRIGHT", itemBox, "TOPRIGHT", -6, -4)
    abilitiesTabBtn:SetText("Abilities")
    abilitiesTabBtn:SetScript("OnClick", function()
        state.bossTab = "abilities"
        Hub.RefreshItems()
    end)
    abilitiesTabBtn:Hide()
    root.abilitiesTabBtn = abilitiesTabBtn

    local lootTabBtn = CreateFrame("Button", nil, itemBox, "UIPanelButtonTemplate")
    lootTabBtn:SetSize(48, 18)
    lootTabBtn:SetPoint("RIGHT", abilitiesTabBtn, "LEFT", -4, 0)
    lootTabBtn:SetText("Loot")
    lootTabBtn:SetScript("OnClick", function()
        state.bossTab = "loot"
        Hub.RefreshItems()
    end)
    lootTabBtn:Hide()
    root.lootTabBtn = lootTabBtn

    local header = itemBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetPoint("TOPLEFT", itemBox, "TOPLEFT", 8, -6)
    header:SetPoint("RIGHT", lootTabBtn, "LEFT", -6, 0)
    header:SetJustifyH("LEFT")
    if header.SetWordWrap then
        header:SetWordWrap(false)
    end
    header:SetTextColor(1, 0.82, 0)
    root.lootHeader = header

    local filterBtn = CreateFrame("Button", nil, itemBox, "UIPanelButtonTemplate")
    filterBtn:SetSize(96, 20)
    filterBtn:SetPoint("TOPRIGHT", itemBox, "TOPRIGHT", -6, -26)
    filterBtn:SetText("All Items")
    filterBtn:SetScript("OnClick", function(self)
        ShowFilterMenu(self)
    end)
    root.filterBtn = filterBtn

    local searchBox = CreateFrame("EditBox", "XiusMapsDungeonHubSearch", itemBox, "InputBoxTemplate")
    searchBox:SetHeight(18)
    searchBox:SetPoint("TOPLEFT", itemBox, "TOPLEFT", 12, -27)
    searchBox:SetPoint("RIGHT", filterBtn, "LEFT", -8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(self)
        state.search = self:GetText() or ""
        Hub.RefreshItems()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    root.searchBox = searchBox

    local itemScroll = CreateFrame("ScrollFrame", "XiusMapsDungeonHubItems", itemBox, "UIPanelScrollFrameTemplate")
    itemScroll:SetPoint("TOPLEFT", 4, -52)
    itemScroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local itemChild = CreateFrame("Frame", nil, itemScroll)
    itemChild:SetSize(320, 40)
    itemScroll:SetScrollChild(itemChild)
    root.itemChild = itemChild
    local empty = itemBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER")
    empty:SetText("No loot data yet")
    empty:Hide()
    root.emptyNote = empty

    root:SetScript("OnShow", function()
        eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        eventFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        eventFrame:RegisterEvent("SPELL_DATA_LOAD_RESULT")
        eventFrame:RegisterEvent("SPELL_TEXT_UPDATE")
        eventFrame:RegisterEvent("PORTRAITS_UPDATED")
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        if Hub._combatItemDirty and not (_G.InCombatLockdown and _G.InCombatLockdown()) then
            Hub._combatItemDirty = nil
            QueueItemRefresh()
        end
    end)
    root:SetScript("OnHide", function()
        eventFrame:UnregisterAllEvents()
        HideDropdownMenus()
        if ns.Dungeon and ns.Dungeon.HideMap then
            ns.Dungeon.HideMap()
        end
    end)

    local lib = SettingsLib()
    if lib and lib.RegisterThemeCallback then
        lib:RegisterThemeCallback("XiusMapsDungeonHub", function()
            ApplyTheme(left, "inset", { alpha = 0.78 })
            ApplyTheme(bossBox, "inset", { alpha = 0.78 })
            ApplyTheme(itemBox, "inset", { alpha = 0.78 })
            if root and root.continentDropBtn then
                ApplyTheme(root.continentDropBtn, "compact", { alpha = 0.90 })
            end
            if continentMenu then
                ApplyTheme(continentMenu, "compact", { alpha = 0.96 })
            end
            if filterMenu then
                ApplyTheme(filterMenu, "compact", { alpha = 0.96 })
            end
        end)
    end
    return root
end

QueueItemRefresh = function()
    if itemRefreshQueued then
        return
    end
    itemRefreshQueued = true
    local function Run()
        itemRefreshQueued = false
        if root and root:IsVisible() then
            Hub.RefreshItems()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, Run)
    else
        Run()
    end
end

eventFrame:SetScript("OnEvent", function(_, event, itemID, success)
    if event == "PORTRAITS_UPDATED" then
        portraitAge = portraitAge + 1
        if root and root:IsVisible() then
            for i = 1, #bossRows do
                local r = bossRows[i]
                if r and r:IsShown() and r.portrait then
                    ApplyBossPortrait(r.portrait, r._displayID, r._isRare)
                end
            end
            if root.headerPortrait and root.headerPortrait:IsShown() then
                ApplyBossPortrait(root.headerPortrait, root.headerPortrait._displayID, root.headerPortrait._isRare)
            end
        end
        return
    end
    if event == "SPELL_DATA_LOAD_RESULT" or event == "SPELL_TEXT_UPDATE" then
        local sid = Safe.Number(itemID)
        if sid and spellRequested[sid] and state.bossTab == "abilities" and root and root:IsVisible() then
            QueueItemRefresh()
        end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if Hub._combatItemDirty and root and root:IsVisible() then
            Hub._combatItemDirty = nil
            QueueItemRefresh()
        end
        return
    end
    if event ~= "GET_ITEM_INFO_RECEIVED" and event ~= "ITEM_DATA_LOAD_RESULT" then
        return
    end
    local id = Safe.Number(itemID)
    if id and not Safe.IsSecret(success) and success ~= true then
        itemFailed[id] = true
    elseif id and success == true then
        itemFailed[id] = nil
    end
    if root and root:IsVisible() then
        if _G.InCombatLockdown then
            local ok, locked = pcall(_G.InCombatLockdown)
            if ok and locked then
                Hub._combatItemDirty = true
                return
            end
        end
        QueueItemRefresh()
    end
end)

local function FactionVisible(entry)
    local tag = entry and entry.faction
    if not tag or tag == "" or tag == "BOTH" then
        return true
    end
    local side = UnitFactionGroup and UnitFactionGroup("player")
    if side == "Alliance" then
        return tag == "ALLIANCE"
    end
    if side == "Horde" then
        return tag == "HORDE"
    end
    return true
end

function Hub.RefreshItems()
    if not root or not root.itemChild then
        return
    end
    for i = 1, #ARMOR_FILTERS do
        if ARMOR_FILTERS[i].value == state.armorFilter then
            root.filterBtn:SetText(ARMOR_FILTERS[i].text)
            break
        end
    end
    HidePool(itemRows)
    local payload = ns.LootData.GetBossLoot(state.instanceID, state.bossID) or {}
    local inst = ns.LootData.GetInstance(state.category, state.instanceID)
    local encEntry = IsInstanceCategory(state.category) and EncounterEntryForBoss(state.instanceID, state.bossID) or nil
    local abilities = encEntry and type(encEntry.abilities) == "table" and #encEntry.abilities > 0 and encEntry.abilities or nil

    if not abilities and state.bossTab == "abilities" then
        state.bossTab = "loot"
    end
    if root.lootTabBtn and root.abilitiesTabBtn then
        local showTabs = abilities ~= nil
        root.lootTabBtn:SetShown(showTabs)
        root.abilitiesTabBtn:SetShown(showTabs)
        if showTabs then
            root.lootTabBtn:SetAlpha(state.bossTab == "loot" and 1 or 0.65)
            root.abilitiesTabBtn:SetAlpha(state.bossTab == "abilities" and 1 or 0.65)
        end
    end
    if root.headerPortrait then
        if encEntry and encEntry.display then
            root.headerPortrait._displayID = encEntry.display
            root.headerPortrait._isRare = encEntry.rare
            ApplyBossPortrait(root.headerPortrait, encEntry.display, encEntry.rare)
            root.headerPortrait:Show()
            root.lootHeader:ClearAllPoints()
            root.lootHeader:SetPoint("TOPLEFT", root.headerPortrait, "TOPRIGHT", 6, -2)
            root.lootHeader:SetPoint("RIGHT", (abilities and root.lootTabBtn) or root.lootHeader:GetParent(), abilities and "LEFT" or "RIGHT", -6, 0)
        else
            root.headerPortrait:Hide()
            root.lootHeader:ClearAllPoints()
            root.lootHeader:SetPoint("TOPLEFT", root.lootHeader:GetParent(), "TOPLEFT", 8, -6)
            root.lootHeader:SetPoint("RIGHT", (abilities and root.lootTabBtn) or root.lootHeader:GetParent(), abilities and "LEFT" or "RIGHT", -6, 0)
        end
    end

    local header = (payload.instanceName or "") .. (payload.bossName and (" — " .. payload.bossName) or "")
    if inst and inst.phase == "future" then
        header = header .. " — Future phase"
    end
    root.lootHeader:SetText(header ~= "" and header or "Select a boss")
    local q = string_lower(state.search or "")
    local shown, y = 0, 0

    if state.bossTab == "abilities" and abilities then
        for i = 1, #abilities do
            local sid = abilities[i]
            if type(sid) == "number" then
                local sName = C_Spell and C_Spell.GetSpellName and Safe.String(select(2, pcall(C_Spell.GetSpellName, sid))) or nil
                local sIcon = C_Spell and C_Spell.GetSpellTexture and select(2, pcall(C_Spell.GetSpellTexture, sid)) or nil
                if Safe.IsSecret(sIcon) then
                    sIcon = nil
                end
                local sDesc = C_Spell and C_Spell.GetSpellDescription and Safe.String(select(2, pcall(C_Spell.GetSpellDescription, sid))) or ""
                if (not sName or sDesc == "") and C_Spell and C_Spell.RequestLoadSpellData then
                    local cached = C_Spell.IsSpellDataCached and select(2, pcall(C_Spell.IsSpellDataCached, sid))
                    if not cached then
                        spellRequested[sid] = true
                        pcall(C_Spell.RequestLoadSpellData, sid)
                    end
                end
                local display = sName or ("Spell #" .. tostring(sid))
                local cleanDesc = (sDesc or ""):gsub("[\r\n]+", " ")
                local passSearch = q == ""
                    or string_find(string_lower(display), q, 1, true)
                    or string_find(string_lower(cleanDesc), q, 1, true)
                if passSearch then
                    shown = shown + 1
                    local row = AcquireItemRow(shown, root.itemChild)
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", root.itemChild, "TOPLEFT", 0, -y)
                    row:SetPoint("TOPRIGHT", root.itemChild, "TOPRIGHT", 0, -y)
                    row._itemID = nil
                    row._link = nil
                    row._spellID = sid
                    row._spellName = display
                    row.icon:SetTexture(sIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
                    row.nameFS:SetText(display)
                    row.nameFS:SetTextColor(1, 0.92, 0.65)
                    row.subFS:SetText(cleanDesc ~= "" and cleanDesc or "Hover for spell details")
                    row.rateFS:SetText("")
                    row:Show()
                    y = y + 32
                end
            end
        end
        root.itemChild:SetHeight(math_max(32, y))
        root.emptyNote:SetText("No abilities listed")
        root.emptyNote:SetShown(shown == 0)
        return
    end

    root.emptyNote:SetText("No loot data yet")
    local items = payload.items or {}
    local ordered = {}
    for i = 1, #items do
        local entry = items[i]
        local itemID = entry.itemID or entry
        if type(itemID) == "number" then
            local name, link, quality, itemType, itemSubType, equipLoc, icon, classID = QueryItem(itemID)
            ordered[#ordered + 1] = {
                entry = entry,
                itemID = itemID,
                name = name,
                link = link,
                quality = quality,
                itemType = itemType,
                itemSubType = itemSubType,
                equipLoc = equipLoc,
                icon = icon,
                tier = ItemSortTier(itemID, itemType, equipLoc, classID),
                origIdx = i,
            }
        end
    end
    table.sort(ordered, function(a, b)
        if a.tier ~= b.tier then
            return a.tier < b.tier
        end
        return a.origIdx < b.origIdx
    end)
    for i = 1, #ordered do
        local rec = ordered[i]
        local entry = rec.entry
        local itemID = rec.itemID
        local name, link, quality, itemType, itemSubType, equipLoc, icon = rec.name, rec.link, rec.quality, rec.itemType, rec.itemSubType, rec.equipLoc, rec.icon
        local display = name or (itemFailed[itemID] and ("Item #" .. tostring(itemID)) or ("Loading Item #" .. tostring(itemID)))
        local slot = (equipLoc and EQUIP_LABELS[equipLoc]) or itemSubType or itemType or ""
        if entry.note and entry.note ~= "" then
            slot = (slot ~= "" and (slot .. " — ") or "") .. entry.note
        end
        local passSearch = q == "" or string_find(string_lower(display), q, 1, true) or string_find(string_lower(slot), q, 1, true)
        local passArmor = (not name) or MatchesArmor(itemType, itemSubType, equipLoc, state.armorFilter)
        local passFaction = FactionVisible(entry)
        if passSearch and passArmor and passFaction then
            shown = shown + 1
            local row = AcquireItemRow(shown, root.itemChild)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", root.itemChild, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", root.itemChild, "TOPRIGHT", 0, -y)
            row._itemID = itemID
            row._link = link
            row._spellID = nil
            row._spellName = nil
            row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            local r, g, b = 1, 1, 1
            if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
                local c = ITEM_QUALITY_COLORS[quality]
                r, g, b = c.r or 1, c.g or 1, c.b or 1
            end
            row.nameFS:SetText(display)
            row.nameFS:SetTextColor(r, g, b)
            row.subFS:SetText(slot)
            row.rateFS:SetText(entry.dropChance or "")
            row:Show()
            y = y + 32
        end
    end
    root.itemChild:SetHeight(math_max(32, y))
    root.emptyNote:SetShown(shown == 0)
end

function Hub.Refresh()
    if not root then
        return
    end
    for i = 1, #root.catBtns do
        local btn = root.catBtns[i]
        btn:SetAlpha(btn._catId == state.category and 1 or 0.65)
    end
    local insts = ns.LootData.GetInstances(state.category)
    local filter = "all"
    if state.category == "dungeons" then
        filter = CurrentContinentFilter()
    end
    RefreshContinentDropdown()
    local active
    for i = 1, #insts do
        if insts[i].id == state.instanceID then
            active = insts[i]
            break
        end
    end
    if not active and #insts > 0 then
        for i = 1, #insts do
            if InstanceMatchesContinent(insts[i], filter) then
                active = insts[i]
                break
            end
        end
        if not active then
            active = insts[1]
        end
        state.instanceID = active.id
    end
    HidePool(listRows)
    local y = 0
    local shown = 0
    for i = 1, #insts do
        local ins = insts[i]
        if InstanceMatchesContinent(ins, filter) then
            shown = shown + 1
            local row = AcquireListRow(shown, root.listChild)
            row._id = ins.id
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", root.listChild, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", root.listChild, "TOPRIGHT", 0, -y)
            local label = ins.name or "Instance"
            if ins.levelRange and ins.levelRange ~= "" then
                label = label .. " |cff9a9a9a" .. ins.levelRange .. "|r"
            end
            row.text:SetText(label)
            row.sel:SetShown(state.instanceID == ins.id)
            row:Show()
            y = y + 20
        end
    end
    root.listChild:SetHeight(math_max(40, y))
    if root.listScroll then
        local viewH = Safe.Height(root.listScroll, 0) or 0
        local maxScroll = math_max(0, (root.listChild:GetHeight() or 0) - viewH)
        local cur = root.listScroll:GetVerticalScroll() or 0
        if cur > maxScroll then
            root.listScroll:SetVerticalScroll(maxScroll)
        end
    end

    local bosses = active and active.bosses or {}
    if not state.bossID and bosses[1] then
        state.bossID = bosses[1].id
        state.bossIndex = EncounterIndexForBoss(state.instanceID, state.bossID)
    end
    HidePool(bossRows)
    y = 0
    for i = 1, #bosses do
        local b = bosses[i]
        local row = AcquireBossRow(i, root.bossChild)
        local encEntry = IsInstanceCategory(state.category) and EncounterEntryForBoss(state.instanceID, b.id) or nil
        local displayID = encEntry and encEntry.display or nil
        row._bossID = b.id
        row._displayID = displayID
        row._isRare = b.rare or (encEntry and encEntry.rare) or false
        if row.portrait then
            ApplyBossPortrait(row.portrait, displayID, row._isRare)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", root.bossChild, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", root.bossChild, "TOPRIGHT", 0, -y)
        row.text:SetText((b.rare and "|cff88D8FF[Rare]|r " or "") .. (b.name or "Boss"))
        row.sel:SetShown(state.bossID == b.id)
        row:Show()
        y = y + 22
    end
    root.bossChild:SetHeight(math_max(40, y))
    LayoutPanes()
    if IsInstanceCategory(state.category) and state.bossID and ns.Dungeon and ns.Dungeon.SelectBoss then
        local encIdx = EncounterIndexForBoss(state.instanceID, state.bossID)
        if encIdx then
            syncingBoss = true
            ns.Dungeon.SelectBoss(encIdx)
            syncingBoss = false
        end
    end
    if not (IsInstanceCategory(state.category) and state.view == "map") then
        Hub.RefreshItems()
    end
end

local function CategoryForInstance(instanceID)
    if not instanceID then
        return nil
    end
    local cat = ns.LootData and ns.LootData.FindInstanceCategory and ns.LootData.FindInstanceCategory(instanceID)
    if cat then
        return cat
    end
    local ent = ns.DungeonEntrances and ns.DungeonEntrances[instanceID]
    local meta = ns.DungeonData and ns.DungeonData[instanceID]
    if (ent and ent.raid) or (meta and meta.raid) then
        return "raids"
    end
    return "dungeons"
end

function Hub.Mount(parent)
    if type(parent) ~= "table" then
        return false
    end
    host = parent
    local frame = EnsureRoot(parent)
    local liveID = ns.Dungeon and ns.Dungeon.PlayerInstanceID and ns.Dungeon.PlayerInstanceID() or nil
    if liveID and not state.instanceID then
        local cat = CategoryForInstance(liveID)
        if cat then
            state.category = cat
        end
        state.instanceID = liveID
        if state.category == "dungeons" then
            local filter = CurrentContinentFilter()
            if not InstanceMatchesContinent({ id = liveID }, filter) then
                SaveContinentFilter("all")
            end
        end
        state.view = IsInstanceCategory(state.category) and "map" or "loot"
    end
    frame:Show()
    LayoutRoot()
    Hub.Refresh()
    return true
end

function Hub.Unmount()
    HideDropdownMenus()
    if ns.Dungeon and ns.Dungeon.HideMap then
        ns.Dungeon.HideMap()
    end
    if root then
        root:Hide()
    end
    host = nil
end

function Hub.IsMounted()
    return host ~= nil and root and root:IsShown() and true or false
end

function Hub.MouseOverChrome()
    local frames = { root, filterMenu, continentMenu }
    for i = 1, #frames do
        local frame = frames[i]
        if frame and frame.IsShown then
            local okShown, shown = pcall(frame.IsShown, frame)
            if okShown and shown and not Safe.IsSecret(shown) then
                local over = false
                if type(MouseIsOver) == "function" then
                    local okOver, hit = pcall(MouseIsOver, frame)
                    over = okOver and hit and not Safe.IsSecret(hit)
                elseif frame.IsMouseOver then
                    local okOver, hit = pcall(frame.IsMouseOver, frame)
                    over = okOver and hit and not Safe.IsSecret(hit)
                end
                if over then
                    return true
                end
            end
        end
    end
    return false
end

function Hub.OpenInstance(instanceID, floor, bossIndex)
    local cat = (instanceID and CategoryForInstance(instanceID)) or state.category
    if cat then
        state.category = cat
    end
    if instanceID then
        state.instanceID = instanceID
        if state.category == "dungeons" then
            local filter = CurrentContinentFilter()
            local meta = { id = instanceID }
            if not InstanceMatchesContinent(meta, filter) then
                SaveContinentFilter("all")
            end
        end
    end
    state.bossIndex = bossIndex
    state.bossID = EncounterBossID(instanceID, bossIndex)
    if bossIndex and not state.bossID and instanceID and ns.LootData.GetBosses then
        local bosses = ns.LootData.GetBosses(state.category, instanceID)
        if bosses[bossIndex] then
            state.bossID = bosses[bossIndex].id
        end
    end
    state.view = IsInstanceCategory(state.category) and "map" or "loot"
    if host then
        Hub.Refresh()
    end
    if floor and ns.Dungeon and ns.Dungeon.SetFloor then
        ns.Dungeon.SetFloor(floor)
    end
end

function Hub.OpenCategory(category)
    category = category and string_lower(tostring(category)) or nil
    if category == "dungeon" then
        category = "dungeons"
    elseif category == "raid" then
        category = "raids"
    end
    if category ~= "dungeons" and category ~= "raids" and category ~= "pvp" and category ~= "reputation" and category ~= "crafting" then
        return
    end
    state.category = category
    state.instanceID = nil
    state.bossID = nil
    state.bossIndex = nil
    state.view = IsInstanceCategory(category) and "map" or "loot"
    if host then
        Hub.Refresh()
    end
end

function Hub.OnMapBoss(instanceID, bossIndex)
    if syncingBoss then
        return
    end
    state.instanceID = instanceID or state.instanceID
    local cat = state.instanceID and ns.LootData.FindInstanceCategory(state.instanceID)
    if cat then
        state.category = cat
    end
    state.bossIndex = bossIndex
    state.bossID = EncounterBossID(state.instanceID, bossIndex)
    state.view = "loot"
    if root and root:IsShown() then
        Hub.Refresh()
    end
end
