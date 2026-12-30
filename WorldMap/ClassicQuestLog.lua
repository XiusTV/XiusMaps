--[[
    Xius Maps — Decoupled Classic Quest Log (Blizzard Classic / Wide Quest Log Plus style)
    Optional standalone double-wide Quest Log decoupled from WorldMapFrame.
    Toggled via Xius Core -> Maps -> World Map -> "Use Classic Quest Log (decoupled)".
    Uses native Blizzard PortraitFrameTemplate chrome, UI-QuestLog-BookIcon portrait,
    QuestBG parchment detail pane with classic dark ink typography, UI-QuestItemNameFrame
    reward cards, and taint-free SetOverrideBindingClick for TOGGLEQUESTLOG (L).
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
local math_floor = math.floor
local string_format = string.format
local string_match = string.match
local table_concat = table.concat

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local C_QuestLog = C_QuestLog
local C_Map = C_Map
local GetBindingKey = GetBindingKey
local SetOverrideBindingClick = SetOverrideBindingClick
local ClearOverrideBindings = ClearOverrideBindings
local GetQuestLogQuestText = GetQuestLogQuestText
local GetQuestLogRewardMoney = GetQuestLogRewardMoney
local GetQuestLogRewardXP = GetQuestLogRewardXP
local GetNumQuestLogChoices = GetNumQuestLogChoices
local GetNumQuestLogRewards = GetNumQuestLogRewards
local GetQuestLogChoiceInfo = GetQuestLogChoiceInfo
local GetQuestLogRewardInfo = GetQuestLogRewardInfo
local GetQuestDifficultyColor = GetQuestDifficultyColor
local GetQuestLogPushable = GetQuestLogPushable
local QuestLogPushQuest = QuestLogPushQuest
local IsShiftKeyDown = IsShiftKeyDown
local IsInGroup = IsInGroup
local GetNumGroupMembers = GetNumGroupMembers
local PlaySound = PlaySound
local SOUNDKIT = SOUNDKIT
local securecallfunction = securecallfunction

local Safe = ns.Safe
ns.WorldMap = ns.WorldMap or {}
local WM = ns.WorldMap

local CQL = {}
WM.ClassicQuestLog = CQL

local ui = {
    frame = nil,
    keyProxy = nil,
    evFrame = nil,
    rows = {},
    rewardBtns = {},
    collapsed = {},
    selectedQuestID = nil,
    pendingBinding = false,
}

local FRAME_W = 714
local FRAME_H = 506
local LEFT_W = 296
local TITLE_HIGHLIGHT_TEX = "Interface\\QuestFrame\\UI-QuestLogTitleHighlight"
local BOOK_ICON_TEX = "Interface\\QuestFrame\\UI-QuestLog-BookIcon"
local PARCHMENT_TEX = "Interface\\QuestFrame\\QuestBG"
local REWARD_NAME_TEX = "Interface\\QuestFrame\\UI-QuestItemNameFrame"

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function IsEnabled()
    local db = ns.GetDB and ns.GetDB()
    return (db and db.world and db.world.classicQuestLog == true) and true or false
end

local function QuestStatusFlags(qid)
    local failed, complete = false, false
    if not qid then
        return false, false
    end
    if C_QuestLog and C_QuestLog.IsFailed then
        local okF, res = pcall(C_QuestLog.IsFailed, qid)
        failed = okF and Safe.Flag(res) or false
    end
    if C_QuestLog and C_QuestLog.IsComplete then
        local okC, res = pcall(C_QuestLog.IsComplete, qid)
        complete = okC and Safe.Flag(res) or false
    end
    return failed, complete
end

local function IsQuestTracked(qid)
    if not qid then
        return false
    end
    if C_QuestLog and C_QuestLog.GetQuestWatchType then
        local ok, wt = pcall(C_QuestLog.GetQuestWatchType, qid)
        if ok and not Safe.IsSecret(wt) and wt ~= nil then
            return true
        end
    end
    return false
end

local function ToggleQuestTrack(qid)
    if not qid or not C_QuestLog then
        return
    end
    if IsQuestTracked(qid) then
        if C_QuestLog.RemoveQuestWatch then
            pcall(C_QuestLog.RemoveQuestWatch, qid)
        end
    else
        if C_QuestLog.AddQuestWatch then
            pcall(C_QuestLog.AddQuestWatch, qid)
        end
    end
end

local function SelectQuestAPI(qid)
    if not qid then
        return
    end
    if C_QuestLog and C_QuestLog.SetSelectedQuest then
        pcall(C_QuestLog.SetSelectedQuest, qid)
    end
end

local function ObjectiveProgressTag(objs)
    if type(objs) ~= "table" or #objs == 0 then
        return ""
    end
    local totalFulfilled, totalRequired = 0, 0
    for i = 1, #objs do
        local o = objs[i]
        if type(o) == "table" then
            local f = Safe.Number(o.numFulfilled)
            local r = Safe.Number(o.numRequired)
            if f and r and r > 0 then
                totalFulfilled = totalFulfilled + math_min(f, r)
                totalRequired = totalRequired + r
            else
                local txt = Safe.String(o.text, "") or ""
                local a, b = string_match(txt, "(%d+)%s*/%s*(%d+)")
                if a and b then
                    totalFulfilled = totalFulfilled + (tonumber(a) or 0)
                    totalRequired = totalRequired + (tonumber(b) or 0)
                end
            end
        end
    end
    if totalRequired > 0 then
        return string_format("%d/%d", totalFulfilled, totalRequired)
    end
    return ""
end

local function ReadQuestLog()
    local entries = {}
    local questCount = 0
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return entries, 0
    end
    local okN, numEntries, numQuests = pcall(C_QuestLog.GetNumQuestLogEntries)
    numEntries = okN and (Safe.Number(numEntries, 0) or 0) or 0
    questCount = okN and (Safe.Number(numQuests, 0) or 0) or 0

    local zone = "Quests"
    local seenQuests = 0
    for i = 1, numEntries do
        local ok, info = pcall(C_QuestLog.GetInfo, i)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            if Safe.Flag(info.isHeader) then
                zone = Safe.String(info.title, "Quests") or "Quests"
                entries[#entries + 1] = {
                    isHeader = true,
                    title = zone,
                    zone = zone,
                }
            else
                local qid = Safe.Number(info.questID)
                if qid and qid > 0 then
                    seenQuests = seenQuests + 1
                    local failed, complete = QuestStatusFlags(qid)
                    local objs = {}
                    if C_QuestLog.GetQuestObjectives then
                        local okO, list = pcall(C_QuestLog.GetQuestObjectives, qid)
                        if okO and type(list) == "table" and not Safe.IsSecret(list) then
                            for j = 1, #list do
                                if type(list[j]) == "table" and not Safe.IsSecret(list[j]) then
                                    objs[#objs + 1] = list[j]
                                end
                            end
                        end
                    end
                    entries[#entries + 1] = {
                        isHeader = false,
                        questID = qid,
                        title = Safe.String(info.title, "Quest") or "Quest",
                        level = Safe.Number(info.level, 1) or 1,
                        zone = zone,
                        failed = failed,
                        complete = complete,
                        tracked = IsQuestTracked(qid),
                        objectives = objs,
                        progressTag = ObjectiveProgressTag(objs),
                    }
                end
            end
        end
    end
    if questCount <= 0 then
        questCount = seenQuests
    end
    return entries, questCount
end

local function FormatMoneyText(copper)
    local c = Safe.Number(copper, 0) or 0
    if c <= 0 then
        return nil
    end
    local g = math_floor(c / 10000)
    local s = math_floor((c % 10000) / 100)
    local b = c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = string_format("|cff996600%dg|r", g) end
    if s > 0 then parts[#parts + 1] = string_format("|cff555555%ds|r", s) end
    if b > 0 or #parts == 0 then parts[#parts + 1] = string_format("|cff8B4513%dc|r", b) end
    return table_concat(parts, " ")
end

---------------------------------------------------------------------------
-- Right Parchment Detail Pane Rendering
---------------------------------------------------------------------------

local function HideRewards()
    for i = 1, #ui.rewardBtns do
        ui.rewardBtns[i]:Hide()
    end
end

local function AcquireRewardBtn(idx, parent)
    local btn = ui.rewardBtns[idx]
    if btn then
        return btn
    end
    btn = CreateFrame("Button", nil, parent)
    btn:SetSize(154, 40)

    local ico = btn:CreateTexture(nil, "ARTWORK")
    ico:SetSize(34, 34)
    ico:SetPoint("LEFT", btn, "LEFT", 0, 0)
    ico:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.ico = ico

    local nameBg = btn:CreateTexture(nil, "BACKGROUND")
    nameBg:SetTexture(REWARD_NAME_TEX)
    nameBg:SetSize(128, 52)
    nameBg:SetPoint("LEFT", btn, "LEFT", 24, 0)
    btn.nameBg = nameBg

    local cnt = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    cnt:SetPoint("BOTTOMRIGHT", ico, "BOTTOMRIGHT", -1, 1)
    btn.cnt = cnt

    local nm = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nm:SetPoint("LEFT", ico, "RIGHT", 6, 0)
    nm:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    nm:SetJustifyH("LEFT")
    nm:SetTextColor(1, 1, 1)
    btn.nm = nm

    btn._link = nil
    btn._itemID = nil
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        if self._link then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self._link)
            GameTooltip:Show()
        elseif self._itemID and GameTooltip.SetItemByID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnClick", function(self)
        if self._link and IsShiftKeyDown and IsShiftKeyDown() then
            local util = _G.ChatFrameUtil
            if type(util) == "table" and type(util.InsertLink) == "function" then
                pcall(util.InsertLink, self._link)
            elseif _G.ChatEdit_InsertLink then
                pcall(_G.ChatEdit_InsertLink, self._link)
            end
        end
    end)
    ui.rewardBtns[idx] = btn
    return btn
end

local function RenderDetail(questEntry)
    local f = ui.frame
    if not f then
        return
    end
    HideRewards()
    if not questEntry or not questEntry.questID then
        f.detailTitle:SetText("Quest Log")
        f.detailObjHeader:SetText("")
        f.detailObjHeader:Hide()
        f.detailBody:ClearAllPoints()
        f.detailBody:SetPoint("TOPLEFT", f.detailTitle, "BOTTOMLEFT", 0, -10)
        f.detailBody:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
        f.detailBody:SetText("Select a quest from the list on the left to view its objectives, description, and rewards.")
        f.detailDescHeader:Hide()
        f.detailDesc:Hide()
        f.detailRewardsHeader:Hide()
        f.detailRewardsFS:Hide()
        f.detailChild:SetHeight(120)
        f.abandonBtn:Disable()
        f.shareBtn:Disable()
        f.trackBtn:Disable()
        f.mapBtn:Disable()
        return
    end

    local qid = questEntry.questID
    SelectQuestAPI(qid)

    local titleText = questEntry.title
    if questEntry.failed then
        titleText = titleText .. " |cffB81818(Failed)|r"
    elseif questEntry.complete then
        titleText = titleText .. " |cff146B14(Complete)|r"
    end
    f.detailTitle:SetText(titleText)

    local desc, objSummary = "", ""
    if GetQuestLogQuestText then
        local okT, d, o = pcall(GetQuestLogQuestText)
        if okT then
            desc = Safe.String(d, "") or ""
            objSummary = Safe.String(o, "") or ""
        end
    end

    local curY = (f.detailTitle:GetStringHeight() or 20) + 12

    -- Objectives section
    local objLines = {}
    if questEntry.failed then
        f.detailObjHeader:SetText("|cffB81818Objectives (Failed)|r")
        f.detailObjHeader:ClearAllPoints()
        f.detailObjHeader:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
        f.detailObjHeader:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
        f.detailObjHeader:Show()
        curY = curY + (f.detailObjHeader:GetStringHeight() or 18) + 4
        objLines[#objLines + 1] = "|cff991111Abandon and re-accept this quest to try again.|r"
    elseif #questEntry.objectives > 0 or objSummary ~= "" then
        f.detailObjHeader:Hide()
    else
        f.detailObjHeader:Hide()
    end

    if objSummary ~= "" then
        objLines[#objLines + 1] = objSummary
    end
    for i = 1, #questEntry.objectives do
        local o = questEntry.objectives[i]
        local txt = Safe.String(o.text, "") or ""
        if txt ~= "" then
            local done = Safe.Flag(o.finished)
            if done then
                objLines[#objLines + 1] = "  |cff1B6E1B- " .. txt .. " (Complete)|r"
            else
                objLines[#objLines + 1] = "  - " .. txt
            end
        end
    end

    f.detailBody:ClearAllPoints()
    f.detailBody:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
    f.detailBody:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
    f.detailBody:SetText(#objLines > 0 and table_concat(objLines, "\n") or "")
    if #objLines > 0 then
        curY = curY + (f.detailBody:GetStringHeight() or 18) + 14
    end

    -- Description section
    if desc ~= "" then
        f.detailDescHeader:ClearAllPoints()
        f.detailDescHeader:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
        f.detailDescHeader:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
        f.detailDescHeader:SetText("Description")
        f.detailDescHeader:Show()
        curY = curY + (f.detailDescHeader:GetStringHeight() or 18) + 6

        f.detailDesc:ClearAllPoints()
        f.detailDesc:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
        f.detailDesc:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
        f.detailDesc:SetText(desc)
        f.detailDesc:Show()
        curY = curY + (f.detailDesc:GetStringHeight() or 24) + 16
    else
        f.detailDescHeader:Hide()
        f.detailDesc:Hide()
    end

    -- Rewards section
    local rewParts = {}
    if GetQuestLogRewardXP then
        local okX, xp = pcall(GetQuestLogRewardXP, qid)
        local xpNum = okX and (Safe.Number(xp, 0) or 0) or 0
        if xpNum > 0 then
            rewParts[#rewParts + 1] = string_format("Experience: %d XP", xpNum)
        end
    end
    if GetQuestLogRewardMoney then
        local okM, money = pcall(GetQuestLogRewardMoney, qid)
        local mStr = okM and FormatMoneyText(money) or nil
        if mStr then
            rewParts[#rewParts + 1] = "You will receive: " .. mStr
        end
    end

    local rewardItems = {}
    if GetNumQuestLogChoices and GetQuestLogChoiceInfo then
        local okC, nChoice = pcall(GetNumQuestLogChoices, qid)
        nChoice = okC and (Safe.Number(nChoice, 0) or 0) or 0
        for i = 1, nChoice do
            local okI, nm, tex, numItems, _, _, itemID = pcall(GetQuestLogChoiceInfo, i)
            if okI and nm then
                local link = _G.GetQuestLogItemLink and select(2, pcall(_G.GetQuestLogItemLink, "choice", i)) or nil
                rewardItems[#rewardItems + 1] = {
                    name = Safe.String(nm, "Reward") or "Reward",
                    icon = tex,
                    count = Safe.Number(numItems, 1) or 1,
                    itemID = Safe.Number(itemID),
                    link = Safe.String(link),
                }
            end
        end
    end
    if GetNumQuestLogRewards and GetQuestLogRewardInfo then
        local okR, nRew = pcall(GetNumQuestLogRewards, qid)
        nRew = okR and (Safe.Number(nRew, 0) or 0) or 0
        for i = 1, nRew do
            local okI, nm, tex, numItems, _, _, itemID = pcall(GetQuestLogRewardInfo, i)
            if okI and nm then
                local link = _G.GetQuestLogItemLink and select(2, pcall(_G.GetQuestLogItemLink, "reward", i)) or nil
                rewardItems[#rewardItems + 1] = {
                    name = Safe.String(nm, "Reward") or "Reward",
                    icon = tex,
                    count = Safe.Number(numItems, 1) or 1,
                    itemID = Safe.Number(itemID),
                    link = Safe.String(link),
                }
            end
        end
    end

    if #rewParts > 0 or #rewardItems > 0 then
        f.detailRewardsHeader:ClearAllPoints()
        f.detailRewardsHeader:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
        f.detailRewardsHeader:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
        f.detailRewardsHeader:SetText("Rewards")
        f.detailRewardsHeader:Show()
        curY = curY + (f.detailRewardsHeader:GetStringHeight() or 18) + 6

        if #rewParts > 0 then
            f.detailRewardsFS:ClearAllPoints()
            f.detailRewardsFS:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6, -curY)
            f.detailRewardsFS:SetPoint("RIGHT", f.detailChild, "RIGHT", -6, 0)
            f.detailRewardsFS:SetText(table_concat(rewParts, "\n"))
            f.detailRewardsFS:Show()
            curY = curY + (f.detailRewardsFS:GetStringHeight() or 18) + 8
        else
            f.detailRewardsFS:Hide()
        end

        for i = 1, #rewardItems do
            local ri = rewardItems[i]
            local btn = AcquireRewardBtn(i, f.detailChild)
            local col = (i - 1) % 2
            local row = math_floor((i - 1) / 2)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", f.detailChild, "TOPLEFT", 6 + col * 160, -(curY + row * 44))
            btn.ico:SetTexture(ri.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            btn.cnt:SetText(ri.count > 1 and tostring(ri.count) or "")
            btn.nm:SetText(ri.name)
            btn._link = ri.link
            btn._itemID = ri.itemID
            btn:Show()
        end
        if #rewardItems > 0 then
            curY = curY + (math_floor((#rewardItems + 1) / 2) * 44) + 8
        end
    else
        f.detailRewardsHeader:Hide()
        f.detailRewardsFS:Hide()
    end

    f.detailChild:SetHeight(math_max(120, curY + 14))
    f.detailScroll:SetVerticalScroll(0)

    f.abandonBtn:Enable()
    f.trackBtn:Enable()
    f.trackBtn:SetText(questEntry.tracked and "Untrack" or "Track")
    f.mapBtn:Enable()

    local pushable = false
    if GetQuestLogPushable then
        local okP, p = pcall(GetQuestLogPushable)
        pushable = okP and Safe.Flag(p) or false
    elseif C_QuestLog and C_QuestLog.IsPushableQuest then
        local okP, p = pcall(C_QuestLog.IsPushableQuest, qid)
        pushable = okP and Safe.Flag(p) or false
    end
    local inGroup = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and (Safe.Number(GetNumGroupMembers(), 0) or 0) > 1)
    if pushable and inGroup then
        f.shareBtn:Enable()
    else
        f.shareBtn:Disable()
    end
end

---------------------------------------------------------------------------
-- Left Quest List Pane Rendering
---------------------------------------------------------------------------

local function AcquireListRow(idx, parent)
    local row = ui.rows[idx]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, parent)
    row:SetHeight(18)

    local sel = row:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    sel:SetTexture(TITLE_HIGHLIGHT_TEX)
    sel:SetBlendMode("ADD")
    sel:SetVertexColor(1, 0.82, 0.25, 0.55)
    sel:Hide()
    row.sel = sel

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(TITLE_HIGHLIGHT_TEX)
    hl:SetBlendMode("ADD")
    hl:SetVertexColor(1, 0.82, 0.25, 0.35)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.icon = icon

    local statusFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusFS:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    statusFS:SetJustifyH("RIGHT")
    row.statusFS = statusFS

    local titleFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    titleFS:SetPoint("RIGHT", statusFS, "LEFT", -4, 0)
    titleFS:SetJustifyH("LEFT")
    if titleFS.SetWordWrap then
        titleFS:SetWordWrap(false)
    end
    row.titleFS = titleFS

    row._entry = nil
    row:SetScript("OnClick", function(self)
        local e = self._entry
        if not e then
            return
        end
        if e.isHeader then
            ui.collapsed[e.zone] = not ui.collapsed[e.zone]
            CQL.Refresh()
            return
        end
        if IsShiftKeyDown and IsShiftKeyDown() then
            local editBox = _G.ChatEdit_GetActiveWindow and _G.ChatEdit_GetActiveWindow()
            if editBox and editBox.Insert then
                local link = string_format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", e.questID, e.level or 1, e.title)
                pcall(editBox.Insert, editBox, link)
            else
                ToggleQuestTrack(e.questID)
                CQL.Refresh()
            end
            return
        end
        ui.selectedQuestID = e.questID
        CQL.Refresh()
    end)
    ui.rows[idx] = row
    return row
end

function CQL.Refresh()
    local f = ui.frame
    if not (f and f:IsShown()) then
        return
    end
    local entries, questCount = ReadQuestLog()
    local maxQuests = 40
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local okM, m = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        local n = okM and Safe.Number(m) or nil
        if n and n > 0 then
            maxQuests = n
        end
    end
    f.countFS:SetText(string_format("Quests: |cffffffff%d / %d|r", questCount, maxQuests))

    local selectedEntry = nil
    for i = 1, #entries do
        local e = entries[i]
        if not e.isHeader and e.questID == ui.selectedQuestID then
            selectedEntry = e
            break
        end
    end
    if not selectedEntry then
        for i = 1, #entries do
            if not entries[i].isHeader then
                selectedEntry = entries[i]
                ui.selectedQuestID = selectedEntry.questID
                break
            end
        end
    end

    for i = 1, #ui.rows do
        ui.rows[i]:Hide()
    end

    local y = 2
    local shown = 0
    local curCollapsed = false
    for i = 1, #entries do
        local e = entries[i]
        if e.isHeader then
            curCollapsed = ui.collapsed[e.zone] and true or false
            shown = shown + 1
            local row = AcquireListRow(shown, f.listChild)
            row._entry = e
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", f.listChild, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", f.listChild, "TOPRIGHT", 0, -y)
            row.sel:Hide()
            row.icon:SetTexture(curCollapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
            row.icon:Show()
            row.titleFS:SetText(e.title)
            row.titleFS:SetTextColor(1, 0.82, 0)
            row.statusFS:SetText("")
            row:Show()
            y = y + 18
        elseif not curCollapsed then
            shown = shown + 1
            local row = AcquireListRow(shown, f.listChild)
            row._entry = e
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", f.listChild, "TOPLEFT", 8, -y)
            row:SetPoint("TOPRIGHT", f.listChild, "TOPRIGHT", 0, -y)
            local isSel = (ui.selectedQuestID == e.questID)
            row.sel:SetShown(isSel)
            if e.tracked then
                row.icon:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                row.icon:Show()
            else
                row.icon:Hide()
            end
            local r, g, b = 1, 0.82, 0
            if GetQuestDifficultyColor then
                local okC, col = pcall(GetQuestDifficultyColor, e.level)
                if okC and type(col) == "table" then
                    r, g, b = col.r or r, col.g or g, col.b or b
                end
            end
            if isSel then
                row.titleFS:SetTextColor(1, 1, 1)
                row.sel:SetVertexColor(r, g, b, 0.55)
            else
                row.titleFS:SetTextColor(r, g, b)
            end
            row.titleFS:SetText(string_format("[%d] %s", e.level or 1, e.title))
            if e.failed then
                row.statusFS:SetText("|cffFF3333(Failed)|r")
            elseif e.complete then
                row.statusFS:SetText("|cff33FF33(Complete)|r")
            elseif e.progressTag ~= "" then
                row.statusFS:SetText("|cffCCCCCC" .. e.progressTag .. "|r")
            else
                row.statusFS:SetText("")
            end
            row:Show()
            y = y + 18
        end
    end
    f.listChild:SetHeight(math_max(40, y + 6))
    f.emptyListFS:SetShown(questCount == 0)
    RenderDetail(selectedEntry)
end

---------------------------------------------------------------------------
-- Window Construction (Authentic Blizzard Classic Portrait Frame + Parchment)
---------------------------------------------------------------------------

local function SetLiveEvents(active)
    if not ui.evFrame then
        return
    end
    if active then
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "QUEST_LOG_UPDATE")
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "QUEST_REMOVED")
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "QUEST_WATCH_UPDATE")
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "QUEST_TURNED_IN")
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "GROUP_ROSTER_UPDATE")
        pcall(ui.evFrame.RegisterEvent, ui.evFrame, "GET_ITEM_INFO_RECEIVED")
        if ui.evFrame.RegisterUnitEvent then
            pcall(ui.evFrame.RegisterUnitEvent, ui.evFrame, "UNIT_QUEST_LOG_CHANGED", "player")
        else
            pcall(ui.evFrame.RegisterEvent, ui.evFrame, "UNIT_QUEST_LOG_CHANGED")
        end
    else
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "QUEST_LOG_UPDATE")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "QUEST_REMOVED")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "QUEST_WATCH_UPDATE")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "QUEST_TURNED_IN")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "GROUP_ROSTER_UPDATE")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "GET_ITEM_INFO_RECEIVED")
        pcall(ui.evFrame.UnregisterEvent, ui.evFrame, "UNIT_QUEST_LOG_CHANGED")
    end
end

local function EnsureFrame()
    if ui.frame then
        return ui.frame
    end
    local f = CreateFrame("Frame", "XiusMapsClassicQuestLogFrame", UIParent, "PortraitFrameTemplate")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not (InCombatLockdown and InCombatLockdown()) then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        local db = ns.GetDB and ns.GetDB()
        if db and p then
            db.world = db.world or {}
            db.world.classicQuestLogPos = { p, rp or p, math_floor((x or 0) + 0.5), math_floor((y or 0) + 0.5) }
        end
    end)

    local db = ns.GetDB and ns.GetDB()
    local pos = db and db.world and db.world.classicQuestLogPos
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0)
    else
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 24, -104)
    end
    f:Hide()

    -- Classic Quest Log Book Portrait + Title
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, BOOK_ICON_TEX)
    elseif f.PortraitContainer and f.PortraitContainer.portrait then
        f.PortraitContainer.portrait:SetTexture(BOOK_ICON_TEX)
    elseif f.portrait then
        f.portrait:SetTexture(BOOK_ICON_TEX)
    end
    if f.SetTitle then
        pcall(f.SetTitle, f, _G.QUEST_LOG or "Quest Log")
    elseif f.TitleText then
        f.TitleText:SetText(_G.QUEST_LOG or "Quest Log")
    end

    -- Top-right Quest Counter Bar (X / 40)
    local countFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    countFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -36)
    countFS:SetText("Quests: |cffffffff0 / 40|r")
    f.countFS = countFS

    local tpl = _G.BackdropTemplateMixin and "BackdropTemplate" or nil

    -- Left Pane: Classic dark warm quest list inset
    local leftPane = CreateFrame("Frame", nil, f, tpl)
    leftPane:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -58)
    leftPane:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 36)
    leftPane:SetWidth(LEFT_W)
    if leftPane.SetBackdrop then
        leftPane:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        leftPane:SetBackdropColor(0.05, 0.04, 0.03, 0.94)
        leftPane:SetBackdropBorderColor(0.68, 0.56, 0.32, 0.90)
    end
    f.leftPane = leftPane

    local listScroll = CreateFrame("ScrollFrame", "XiusMapsClassicQuestLogList", leftPane, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", leftPane, "TOPLEFT", 5, -6)
    listScroll:SetPoint("BOTTOMRIGHT", leftPane, "BOTTOMRIGHT", -26, 6)
    local listChild = CreateFrame("Frame", nil, listScroll)
    listChild:SetSize(LEFT_W - 34, 40)
    listScroll:SetScrollChild(listChild)
    f.listScroll = listScroll
    f.listChild = listChild

    local emptyListFS = leftPane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyListFS:SetPoint("CENTER", leftPane, "CENTER", -10, 0)
    emptyListFS:SetText(_G.QUESTLOG_NO_QUESTS_TEXT or "No Active Quests")
    emptyListFS:Hide()
    f.emptyListFS = emptyListFS

    -- Right Pane: Authentic Blizzard Classic Parchment (NO dark backdrop over it!)
    local rightPane = CreateFrame("Frame", nil, f, tpl)
    rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 8, 0)
    rightPane:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 36)
    if rightPane.SetBackdrop then
        rightPane:SetBackdrop({
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        rightPane:SetBackdropBorderColor(0.68, 0.56, 0.32, 0.92)
    end
    f.rightPane = rightPane

    local parchBase = rightPane:CreateTexture(nil, "BACKGROUND", nil, -2)
    parchBase:SetColorTexture(0.92, 0.84, 0.66, 1)
    parchBase:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 3, -3)
    parchBase:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -3, 3)

    local parchBg = rightPane:CreateTexture(nil, "BACKGROUND", nil, 0)
    parchBg:SetTexture(PARCHMENT_TEX)
    parchBg:SetTexCoord(0.0, 0.585, 0.0, 0.655)
    parchBg:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 3, -3)
    parchBg:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -3, 3)

    local detailScroll = CreateFrame("ScrollFrame", "XiusMapsClassicQuestLogDetail", rightPane, "UIPanelScrollFrameTemplate")
    detailScroll:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 8, -8)
    detailScroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", -26, 8)
    local detailChild = CreateFrame("Frame", nil, detailScroll)
    detailChild:SetSize(FRAME_W - LEFT_W - 68, 120)
    detailScroll:SetScrollChild(detailChild)
    f.detailScroll = detailScroll
    f.detailChild = detailChild

    local detailTitle = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestTitleFont and "QuestTitleFont" or "GameFontNormalLarge")
    detailTitle:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 6, -4)
    detailTitle:SetPoint("RIGHT", detailChild, "RIGHT", -6, 0)
    detailTitle:SetJustifyH("LEFT")
    detailTitle:SetTextColor(0.18, 0.10, 0.02)
    f.detailTitle = detailTitle

    local detailObjHeader = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestTitleFont and "QuestTitleFont" or "GameFontNormal")
    detailObjHeader:SetJustifyH("LEFT")
    detailObjHeader:SetTextColor(0.18, 0.10, 0.02)
    detailObjHeader:Hide()
    f.detailObjHeader = detailObjHeader

    local detailBody = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestFont and "QuestFont" or "GameFontHighlight")
    detailBody:SetJustifyH("LEFT")
    detailBody:SetJustifyV("TOP")
    detailBody:SetTextColor(0.15, 0.09, 0.03)
    f.detailBody = detailBody

    local detailDescHeader = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestTitleFont and "QuestTitleFont" or "GameFontNormal")
    detailDescHeader:SetJustifyH("LEFT")
    detailDescHeader:SetTextColor(0.18, 0.10, 0.02)
    detailDescHeader:Hide()
    f.detailDescHeader = detailDescHeader

    local detailDesc = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestFont and "QuestFont" or "GameFontHighlight")
    detailDesc:SetJustifyH("LEFT")
    detailDesc:SetJustifyV("TOP")
    detailDesc:SetTextColor(0.15, 0.09, 0.03)
    detailDesc:Hide()
    f.detailDesc = detailDesc

    local detailRewardsHeader = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestTitleFont and "QuestTitleFont" or "GameFontNormal")
    detailRewardsHeader:SetJustifyH("LEFT")
    detailRewardsHeader:SetTextColor(0.18, 0.10, 0.02)
    detailRewardsHeader:Hide()
    f.detailRewardsHeader = detailRewardsHeader

    local detailRewardsFS = detailChild:CreateFontString(nil, "ARTWORK", _G.QuestFont and "QuestFont" or "GameFontHighlight")
    detailRewardsFS:SetJustifyH("LEFT")
    detailRewardsFS:SetJustifyV("TOP")
    detailRewardsFS:SetTextColor(0.15, 0.09, 0.03)
    detailRewardsFS:Hide()
    f.detailRewardsFS = detailRewardsFS

    -- Bottom Action Bar (Classic Blizzard buttons)
    local abandonBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    abandonBtn:SetSize(112, 22)
    abandonBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
    abandonBtn:SetText("Abandon")
    abandonBtn:SetScript("OnClick", function()
        if not ui.selectedQuestID or (InCombatLockdown and InCombatLockdown()) then
            return
        end
        SelectQuestAPI(ui.selectedQuestID)
        if C_QuestLog and C_QuestLog.SetAbandonQuest then
            pcall(C_QuestLog.SetAbandonQuest)
        end
        local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and Safe.String(select(2, pcall(C_QuestLog.GetTitleForQuestID, ui.selectedQuestID))) or "this quest"
        if _G.StaticPopup_Show then
            pcall(_G.StaticPopup_Show, "ABANDON_QUEST", title)
        elseif C_QuestLog and C_QuestLog.AbandonQuest then
            pcall(C_QuestLog.AbandonQuest)
        end
    end)
    f.abandonBtn = abandonBtn

    local shareBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    shareBtn:SetSize(96, 22)
    shareBtn:SetPoint("LEFT", abandonBtn, "RIGHT", 4, 0)
    shareBtn:SetText("Share")
    shareBtn:SetScript("OnClick", function()
        if not ui.selectedQuestID then
            return
        end
        SelectQuestAPI(ui.selectedQuestID)
        if QuestLogPushQuest then
            pcall(QuestLogPushQuest)
        end
    end)
    f.shareBtn = shareBtn

    local trackBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    trackBtn:SetSize(96, 22)
    trackBtn:SetPoint("LEFT", shareBtn, "RIGHT", 4, 0)
    trackBtn:SetText("Track")
    trackBtn:SetScript("OnClick", function()
        if not ui.selectedQuestID then
            return
        end
        ToggleQuestTrack(ui.selectedQuestID)
        CQL.Refresh()
    end)
    f.trackBtn = trackBtn

    local mapBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    mapBtn:SetSize(112, 22)
    mapBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 8)
    mapBtn:SetText("Show on Map")
    mapBtn:SetScript("OnClick", function()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local wm = _G.WorldMapFrame
        if not wm then
            return
        end
        if not wm:IsShown() then
            if _G.ShowUIPanel and securecallfunction then
                pcall(securecallfunction, _G.ShowUIPanel, wm)
            elseif _G.ToggleWorldMap then
                pcall(_G.ToggleWorldMap)
            end
        end
        if ui.selectedQuestID and C_Map and C_Map.GetBestMapForUnit and wm.SetMapID and securecallfunction then
            local targetMap
            if _G.GetQuestUiMapID then
                local okM, mid = pcall(_G.GetQuestUiMapID, ui.selectedQuestID)
                targetMap = okM and Safe.Number(mid) or nil
            end
            if not targetMap or targetMap <= 0 then
                local okB, best = pcall(C_Map.GetBestMapForUnit, "player")
                targetMap = okB and Safe.Number(best) or nil
            end
            if targetMap and targetMap > 0 then
                pcall(securecallfunction, wm.SetMapID, wm, targetMap)
            end
        end
    end)
    f.mapBtn = mapBtn

    f:SetScript("OnShow", function()
        SetLiveEvents(true)
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LOG_OPEN then
            pcall(PlaySound, SOUNDKIT.IG_QUEST_LOG_OPEN)
        end
        CQL.Refresh()
    end)
    f:SetScript("OnHide", function()
        SetLiveEvents(false)
        if PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LOG_CLOSE then
            pcall(PlaySound, SOUNDKIT.IG_QUEST_LOG_CLOSE)
        end
    end)

    if _G.UISpecialFrames then
        _G.UISpecialFrames[#_G.UISpecialFrames + 1] = "XiusMapsClassicQuestLogFrame"
    end

    ui.frame = f
    return f
end

---------------------------------------------------------------------------
-- Public API & Taint-Free TOGGLEQUESTLOG (L) Keybind Proxy
---------------------------------------------------------------------------

function CQL.Toggle()
    local f = EnsureFrame()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end

function CQL.ApplySetting()
    if InCombatLockdown and InCombatLockdown() then
        ui.pendingBinding = true
        return
    end
    ui.pendingBinding = false
    if not ui.keyProxy then
        local proxy = CreateFrame("Button", "XiusMapsClassicQuestLogKeyBtn", UIParent)
        proxy:SetScript("OnClick", function()
            CQL.Toggle()
        end)
        ui.keyProxy = proxy
    end
    if ClearOverrideBindings then
        pcall(ClearOverrideBindings, ui.keyProxy)
    end
    if IsEnabled() then
        if GetBindingKey and SetOverrideBindingClick then
            local k1, k2 = GetBindingKey("TOGGLEQUESTLOG")
            if k1 then
                pcall(SetOverrideBindingClick, ui.keyProxy, true, k1, "XiusMapsClassicQuestLogKeyBtn", "LeftButton")
            end
            if k2 then
                pcall(SetOverrideBindingClick, ui.keyProxy, true, k2, "XiusMapsClassicQuestLogKeyBtn", "LeftButton")
            end
        end
    else
        if ui.frame and ui.frame:IsShown() then
            ui.frame:Hide()
        end
    end
end

local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then
        return
    end
    refreshQueued = true
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, function()
            refreshQueued = false
            if ui.frame and ui.frame:IsShown() then
                CQL.Refresh()
            end
        end)
    else
        refreshQueued = false
        if ui.frame and ui.frame:IsShown() then
            CQL.Refresh()
        end
    end
end

local evFrame = CreateFrame("Frame")
ui.evFrame = evFrame
evFrame:RegisterEvent("PLAYER_LOGIN")
evFrame:RegisterEvent("UPDATE_BINDINGS")
evFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
evFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" or event == "UPDATE_BINDINGS" then
        CQL.ApplySetting()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if ui.pendingBinding then
            CQL.ApplySetting()
        end
        return
    end
    if event == "UNIT_QUEST_LOG_CHANGED" and arg1 and arg1 ~= "player" then
        return
    end
    if event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        local removedID = Safe.Number(arg1)
        if removedID and ui.selectedQuestID == removedID then
            ui.selectedQuestID = nil
        end
    end
    if ui.frame and ui.frame:IsShown() then
        QueueRefresh()
    end
end)
