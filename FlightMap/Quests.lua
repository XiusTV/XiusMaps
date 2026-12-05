local _, ns = ...
ns.Flight = ns.Flight or {}
local Addon = ns.Flight
Addon.Quests = {}
local Quests = Addon.Quests
local E = Addon.MapEngine

local floor, min, max, log = math.floor, math.min, math.max, math.log
local ipairs, pcall, unpack = ipairs, pcall, unpack
local tremove, wipe = table.remove, wipe

local WORLD = 947
local SAME = 0.002

local BADGE = {
    atlas = "UI-QuestPoi-QuestNumber",
    texture = "Interface\\GossipFrame\\ActiveQuestIcon",
    size = 22,
}
local IN_PROGRESS = {
    atlas = "Quest-In-Progress-Icon-yellow",
    texture = "Interface\\GossipFrame\\IncompleteQuestIcon",
}
local TURN_IN = {
    atlas = "UI-QuestPoi-QuestBangTurnIn",
    texture = "Interface\\GossipFrame\\ActiveQuestIcon",
}

local NONE = {}
local stitchedZoneIDs
local activeQuests = {}
local activePins = {}
local pinPool = {}

local currentPinRoot
local zoomCallback, resetZoomCallback, layoutCallback
local refreshPending = false

local function L(key)
    return (Addon.L and Addon.L[key]) or key
end

local function Clamp(x, lo, hi)
    return max(lo, min(hi, x))
end

local function ApplyLook(tex, spec)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetVertexColor(1, 1, 1, 1)
    if spec.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(spec.atlas) then
        tex:SetAtlas(spec.atlas)
    else
        tex:SetTexture(spec.texture or "Interface\\GossipFrame\\ActiveQuestIcon")
        if spec.coords then
            tex:SetTexCoord(unpack(spec.coords))
        end
    end
end

local function GetStitchedZones()
    if stitchedZoneIDs then return stitchedZoneIDs end
    if not C_Map or not C_Map.GetMapChildrenInfo then return NONE end
    local mapType = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
    local children = C_Map.GetMapChildrenInfo(WORLD, mapType, true)
    if not children then return NONE end

    local list = {}
    for _, info in ipairs(children) do
        if info and info.mapID and E.Rect(info.mapID) then
            list[#list + 1] = info.mapID
        end
    end
    if #list > 0 then
        stitchedZoneIDs = list
    end
    return stitchedZoneIDs or NONE
end

local function GetQuestTitle(questID, logIndex)
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local title = C_QuestLog.GetTitleForQuestID(questID)
        if title and title ~= "" then return title end
    end
    if logIndex and _G.GetQuestLogTitle then
        local title = _G.GetQuestLogTitle(logIndex)
        if title and title ~= "" then return title end
    end
    if C_QuestLog and C_QuestLog.GetInfo and logIndex then
        local info = C_QuestLog.GetInfo(logIndex)
        if info and info.title and info.title ~= "" then return info.title end
    end
    return "?"
end

local function IsQuestComplete(questID, logIndex)
    if C_QuestLog and C_QuestLog.IsComplete then
        local ok, res = pcall(C_QuestLog.IsComplete, questID)
        if ok and res ~= nil then return res and true or false end
    end
    if logIndex and _G.GetQuestLogTitle then
        local _, _, _, _, _, isComplete = _G.GetQuestLogTitle(logIndex)
        if isComplete and isComplete ~= 0 then
            return isComplete > 0
        end
    end
    return false
end

local function ShowQuestTooltip(pin)
    local q = pin.data
    if not q then return end

    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q.id)
    local title = GetQuestTitle(q.id, index)

    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT", 4, 0)
    GameTooltip:ClearLines()
    GameTooltip:SetText(title, 1, 0.82, 0)

    if q.complete then
        GameTooltip:AddLine(_G.QUEST_WATCH_QUEST_READY or L("QUEST_COMPLETED"), 0.5, 0.95, 0.4)
    else
        local addedObjectives = false
        local getNum = _G.GetNumQuestLeaderBoards
        local getBoard = _G.GetQuestLogLeaderBoard
        if index and getNum and getBoard then
            local count = getNum(index) or 0
            for i = 1, count do
                local text, _, finished = getBoard(i, index)
                if text and not finished then
                    GameTooltip:AddLine((_G.QUEST_DASH or "- ") .. text, 1, 1, 1, true)
                    addedObjectives = true
                end
            end
        end
        if not addedObjectives and C_QuestLog and C_QuestLog.GetQuestObjectives then
            local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q.id)
            if ok and objs then
                for _, obj in ipairs(objs) do
                    if obj.text and not obj.finished then
                        GameTooltip:AddLine((_G.QUEST_DASH or "- ") .. obj.text, 1, 1, 1, true)
                    end
                end
            end
        end
    end

    GameTooltip:AddLine(L("QUEST_HINT_CLICK"), 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function TrackQuest(questID)
    if C_QuestLog and C_QuestLog.AddQuestWatch then
        local watched = C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(questID)
        if not watched then
            pcall(C_QuestLog.AddQuestWatch, questID)
        end
    elseif _G.AddQuestWatch and C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local index = C_QuestLog.GetLogIndexForQuestID(questID)
        if index and index > 0 then
            pcall(_G.AddQuestWatch, index)
        end
    end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
        pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
    end
end

local function AcquirePin(pinRoot)
    local pin = tremove(pinPool)
    if not pin then
        pin = CreateFrame("Button", nil, pinRoot)
        pin:SetSize(BADGE.size, BADGE.size)
        pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local icon = pin:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        pin.Icon = icon

        local mark = pin:CreateTexture(nil, "OVERLAY")
        mark:SetPoint("CENTER")
        pin.questMark = mark

        local hl = pin:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.3)
        pin.Highlight = hl

        pin:SetScript("OnEnter", ShowQuestTooltip)
        pin:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        pin:SetScript("OnClick", function(self, button)
            local q = self.data
            if not q then return end
            if button == "RightButton" then
                if resetZoomCallback then resetZoomCallback() end
                return
            end
            TrackQuest(q.id)
            if zoomCallback then
                zoomCallback(q.u, q.v)
            end
        end)
    end
    pin:SetParent(pinRoot)
    pin:SetFrameLevel(max(1, pinRoot:GetFrameLevel() + 5))
    pin:Show()
    return pin
end

function Quests.Release()
    for i = #activePins, 1, -1 do
        local p = activePins[i]
        p.data = nil
        p:Hide()
        pinPool[#pinPool + 1] = p
        activePins[i] = nil
    end
    wipe(activeQuests)
end

local function CollectQuests()
    wipe(activeQuests)
    if not Addon.Config.Get("showQuests") then return end
    if not C_QuestLog or not C_QuestLog.GetQuestsOnMap then return end

    local zones = GetStitchedZones()
    if #zones == 0 then return end

    local haveQuestData = _G.HaveQuestData
    local seen = {}

    for _, mapID in ipairs(zones) do
        local l, r, t, b = E.Rect(mapID)
        if l then
            local ok, quests = pcall(C_QuestLog.GetQuestsOnMap, mapID)
            if ok and quests then
                for _, q in ipairs(quests) do
                    local id = q.questID
                    if id and q.x and q.y and not q.isMapIndicatorQuest and (not haveQuestData or haveQuestData(id)) then
                        local u = l + q.x * (r - l)
                        local v = t + q.y * (b - t)
                        local key = id .. ":" .. floor(u / SAME) .. ":" .. floor(v / SAME)
                        if not seen[key] then
                            seen[key] = true
                            local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
                            local complete = IsQuestComplete(id, index)
                            activeQuests[#activeQuests + 1] = {
                                id = id,
                                mapID = mapID,
                                u = u,
                                v = v,
                                complete = complete,
                            }
                        end
                    end
                end
            end
        end
    end
end

function Quests.Rebuild(pinRoot, onZoomTo, onResetZoom, onLayout)
    currentPinRoot = pinRoot or currentPinRoot
    zoomCallback = onZoomTo or zoomCallback
    resetZoomCallback = onResetZoom or resetZoomCallback
    layoutCallback = onLayout or layoutCallback

    Quests.Release()
    if not currentPinRoot or not Addon.Config.Get("showQuests") then return end

    CollectQuests()

    for _, q in ipairs(activeQuests) do
        local pin = AcquirePin(currentPinRoot)
        pin.data = q
        ApplyLook(pin.Icon, BADGE)
        ApplyLook(pin.Highlight, BADGE)
        ApplyLook(pin.questMark, q.complete and TURN_IN or IN_PROGRESS)
        activePins[#activePins + 1] = pin
    end
end

function Quests.Layout(view, camZoom, worldToViewPx, searchFilter)
    if not view or #activePins == 0 then return end

    if not Addon.Config.Get("showQuests") then
        for _, pin in ipairs(activePins) do
            pin:Hide()
        end
        return
    end

    local vw, vh = view:GetSize()
    if vw <= 0 or vh <= 0 then return end

    local pinSize = Clamp(18 + log(max(1, camZoom)) * 2.2, 18, 24)
    local markSize = pinSize * 0.6
    local alpha = (searchFilter and searchFilter ~= "") and 0.35 or 1.0

    for _, pin in ipairs(activePins) do
        local q = pin.data
        if q then
            local x, y = worldToViewPx(q.u, q.v)
            if x >= -24 and x <= vw + 24 and y >= -24 and y <= vh + 24 then
                pin:SetSize(pinSize, pinSize)
                pin.questMark:SetSize(markSize, markSize)
                pin:SetAlpha(alpha)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", view, "TOPLEFT", x, -y)
                pin:Show()
            else
                pin:Hide()
            end
        end
    end
end

local eventFrame = CreateFrame("Frame")
for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_WATCH_LIST_CHANGED" }) do
    pcall(eventFrame.RegisterEvent, eventFrame, ev)
end
eventFrame:SetScript("OnEvent", function()
    if not TaxiFrame or not TaxiFrame:IsShown() or not currentPinRoot then return end
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.4, function()
        refreshPending = false
        if TaxiFrame and TaxiFrame:IsShown() and currentPinRoot and Addon.Config.Get("enabled") then
            Quests.Rebuild(currentPinRoot)
            if layoutCallback then layoutCallback() end
        end
    end)
end)
