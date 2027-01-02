--[[
    Xius Maps - Forever 1.60.1 Instance & Wing Watch (zoneUID Reset Detection)
    Keys WoW Forever dungeons by numeric instanceID (independent of client locale),
    parses Creature GUID server+zoneUID to detect silent instance resets and
    shared-instanceID wings (UBRS/LBRS, Dire Maul, Scarlet Monastery, Stratholme)
    without CLEU, and registers unit listeners ONLY while inside an instance.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local match = string.match

local CreateFrame = CreateFrame
local GetInstanceInfo = GetInstanceInfo
local IsInInstance = IsInInstance
local UnitGUID = UnitGUID
local C_Map = C_Map

local IW = {}
ns.InstanceWatch = IW

local function IsSecret(v)
    local fn = _G.issecretvalue
    if type(fn) == "function" then
        local ok, res = pcall(fn, v)
        if ok and res then
            return true
        end
    end
    return false
end

local function SafeStr(v)
    if type(v) ~= "string" or IsSecret(v) then
        return nil
    end
    return v
end

local function SafeNum(v)
    if type(v) ~= "number" or IsSecret(v) then
        return nil
    end
    return v
end

-- Authoritative WoW Forever 1.60.1 numeric instanceID -> key table
-- (includes Forever dungeons: Dalaran, Drowned City, Blackmaw Hold, Alcaz Prison,
-- Excavation Site: Wetlands, Shaper's Terrace, Krol'dok Stronghold).
IW.FOREVER_INSTANCE_IDS = {
    [33] = "sfk",
    [34] = "stockade",
    [36] = "deadmines",
    [43] = "wc",
    [47] = "rfk",
    [48] = "bfd",
    [70] = "uldaman",
    [90] = "gnomeregan",
    [109] = "st",
    [129] = "rfd",
    [189] = "sm",        -- shared wings (GY / Lib / Arm / Cath)
    [209] = "zf",
    [229] = "brs",       -- shared wings (LBRS / UBRS)
    [230] = "brd",
    [249] = "onyxia",
    [289] = "scholo",
    [329] = "strat",     -- shared wings (Living / Undead)
    [349] = "maraudon",
    [389] = "rfc",
    [429] = "dm",        -- shared wings (East / West / North)
    [2959] = "dalaran",
    [2970] = "drowned",
    [2974] = "blackmaw",
    [2994] = "alcaz",
    [2998] = "excavation",
    [3001] = "shapers",
    [3039] = "kroldok",
}

-- Shared-instanceID wings resolved by uiMapID when available
IW.WING_BY_UIMAP = {
    [302] = "smgy",
    [303] = "smlib",
    [304] = "smarm",
    [305] = "smcath",
    [317] = "stratlive",
    [318] = "stratud",
}

-- Signature boss/mob NPC IDs for shared-instanceID wings without distinct uiMapIDs
IW.WING_BY_NPC = {
    -- Upper Blackrock Spire vs Lower Blackrock Spire (instanceID 229)
    [9816] = "ubrs",  -- Pyroguard Emberseer
    [10429] = "ubrs", -- Warchief Rend Blackhand
    [10363] = "ubrs", -- General Drakkisath
    [9196] = "lbrs",  -- Highlord Omokk
    [9236] = "lbrs",  -- Shadow Hunter Vosh'gajin
    [9568] = "lbrs",  -- Overlord Wyrmthalak
    -- Dire Maul East / West / North (instanceID 429)
    [11490] = "dme",  -- Zevrim Thornhoof
    [11492] = "dme",  -- Alzzin the Wildshaper
    [11489] = "dmw",  -- Tendris Warpwood
    [11486] = "dmw",  -- Prince Tortheldrin
    [14326] = "dmn",  -- Guard Mol'dar
    [11501] = "dmn",  -- King Gordok
}

IW.state = {
    inInstance = false,
    instanceID = nil,
    copyKey = nil,
    wingKey = nil,
    resetCount = 0,
    unitEventsRegistered = false,
}

function IW.IsOptionalOrRareBoss(boss)
    if type(boss) ~= "table" then
        return false, nil
    end
    if boss.optional then
        return true, "optional"
    end
    if boss.rare then
        return true, "rare"
    end
    return false, nil
end

function IW.ParseCreatureGUID(guid)
    guid = SafeStr(guid)
    if not guid then
        return nil
    end
    -- Format: Creature-0-<serverID>-<instanceID>-<zoneUID>-<npcID>-<spawnUID>
    local kind, _, serverID, instID, zoneUID, npcID =
        match(guid, "^([^-]+)%-(%d+)%-(%d+)%-(%d+)%-(%d+)%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then
        return nil
    end
    return serverID, tonumber(instID), zoneUID, tonumber(npcID)
end

local eventFrame = CreateFrame("Frame")

local function SetUnitListeners(active)
    local st = IW.state
    if active == st.unitEventsRegistered then
        return
    end
    st.unitEventsRegistered = active
    if active then
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_TARGET_CHANGED")
        pcall(eventFrame.RegisterEvent, eventFrame, "UPDATE_MOUSEOVER_UNIT")
        pcall(eventFrame.RegisterEvent, eventFrame, "NAME_PLATE_UNIT_ADDED")
    else
        pcall(eventFrame.UnregisterEvent, eventFrame, "PLAYER_TARGET_CHANGED")
        pcall(eventFrame.UnregisterEvent, eventFrame, "UPDATE_MOUSEOVER_UNIT")
        pcall(eventFrame.UnregisterEvent, eventFrame, "NAME_PLATE_UNIT_ADDED")
    end
end

local function InspectUnitGUID(unit)
    local st = IW.state
    if not st.inInstance or not st.instanceID or not UnitGUID then
        return
    end
    local ok, rawGUID = pcall(UnitGUID, unit)
    if not ok then
        return
    end
    local serverID, instID, zoneUID, npcID = IW.ParseCreatureGUID(rawGUID)
    if not serverID or not zoneUID then
        return
    end
    if instID and instID ~= st.instanceID then
        return
    end
    local copyKey = serverID .. ":" .. zoneUID
    if st.copyKey and st.copyKey ~= copyKey then
        st.copyKey = copyKey
        st.wingKey = nil
        st.resetCount = (st.resetCount or 0) + 1
        if type(ns.OnInstanceReset) == "function" then
            pcall(ns.OnInstanceReset, st.instanceID, copyKey, st.wingKey)
        end
    elseif not st.copyKey then
        st.copyKey = copyKey
    end
    if npcID and IW.WING_BY_NPC[npcID] and st.wingKey ~= IW.WING_BY_NPC[npcID] then
        st.wingKey = IW.WING_BY_NPC[npcID]
        if type(ns.OnInstanceWingDetected) == "function" then
            pcall(ns.OnInstanceWingDetected, st.instanceID, st.wingKey)
        end
    end
end

function IW.RefreshZone()
    local st = IW.state
    local inside, kind = false, nil
    if IsInInstance then
        local ok, a, b = pcall(IsInInstance)
        if ok then
            inside = a and true or false
            kind = SafeStr(b)
        end
    end
    local isDungeonOrRaid = inside and (kind == "party" or kind == "raid")
    if not isDungeonOrRaid then
        st.inInstance = false
        st.instanceID = nil
        st.copyKey = nil
        st.wingKey = nil
        SetUnitListeners(false)
        return
    end
    local instID
    if GetInstanceInfo then
        local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        instID = ok and SafeNum(id) or nil
    end
    if not instID or instID <= 0 then
        SetUnitListeners(false)
        return
    end
    if st.instanceID ~= instID then
        st.instanceID = instID
        st.copyKey = nil
        st.wingKey = nil
    end
    st.inInstance = true
    if C_Map and C_Map.GetBestMapForUnit then
        local okM, uiMapID = pcall(C_Map.GetBestMapForUnit, "player")
        uiMapID = okM and SafeNum(uiMapID) or nil
        if uiMapID and IW.WING_BY_UIMAP[uiMapID] then
            st.wingKey = IW.WING_BY_UIMAP[uiMapID]
        end
    end
    SetUnitListeners(true)
end

function IW.GetCurrentInstance()
    local st = IW.state
    if not st.inInstance or not st.instanceID then
        return nil
    end
    return st.instanceID, st.wingKey or IW.FOREVER_INSTANCE_IDS[st.instanceID], st.copyKey
end

eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        IW.RefreshZone()
    elseif event == "PLAYER_TARGET_CHANGED" then
        InspectUnitGUID("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        InspectUnitGUID("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = SafeStr(arg1)
        if unit then
            InspectUnitGUID(unit)
        end
    end
end)
