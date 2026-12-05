--------------------------------------------------------------------------------
-- XiusMaps Tweaks: QuestGuard — restores missing Blizzard quest POI pins on
-- stitched maps and deselects stale quest selection when closing the map/log.
--------------------------------------------------------------------------------
local _, ns = ...

local BADGE = { atlas = "UI-QuestPoi-QuestNumber", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 22 }
local IN_PROGRESS = { atlas = "Quest-In-Progress-Icon-yellow", texture = "Interface\\GossipFrame\\IncompleteQuestIcon" }
local TURN_IN = { atlas = "UI-QuestPoi-QuestBangTurnIn", texture = "Interface\\GossipFrame\\ActiveQuestIcon" }
local NONE = {}
local EVERY = 1
local REBUILD_GAP = 3
local EMPTY_WAIT = 27
local UIMAP = Enum and Enum.UIMapType or {}
local SHOWS = { [UIMAP.Zone or 3] = true, [UIMAP.Micro or 5] = true, [UIMAP.Dungeon or 4] = true }
local ABANDON = { ABANDON_QUEST = true, ABANDON_QUEST_WITH_ITEMS = true }

local stats = { blizzard = 0, host = 0, xiusmaps = 0, extra = 0, restored = 0, rebuilt = 0 }
local extraSet, extraSig
local strikes = 0
local lastRebuild = 0
local pendingDeselect = false
local deselectQueued = false
local logHooked = false

local function Map() return _G.WorldMapFrame end

local function Parts()
	local S = ns.MapStitch
	local mod = ns.GetModule and ns:GetModule("worldmap")
	return S, mod
end

local function Stitched(mod)
	if not mod or type(mod.IsStitched) ~= "function" then return false end
	local ok, on = pcall(mod.IsStitched)
	return ok and on and true or false
end

local function PoiOn()
	if not GetCVarBool then return true end
	return GetCVarBool("questPOI") and true or false
end

local function ReadingDetails()
	local map = Map()
	local log = map and map.QuestLog or _G.QuestMapFrame
	if type(log) ~= "table" then return false end
	local d = log.DetailsFrame or (type(log.QuestsFrame) == "table" and log.QuestsFrame.DetailsFrame)
	return type(d) == "table" and d.IsVisible and d:IsVisible() and true or false
end

local function Abandoning()
	for i = 1, _G.STATICPOPUP_NUMDIALOGS or 4 do
		local popup = _G["StaticPopup" .. i]
		if popup and popup:IsShown() and ABANDON[popup.which] then return true end
	end
	return false
end

local Deselect
local function DeselectNow()
	deselectQueued = false
	if InCombatLockdown() then pendingDeselect = true return end
	if Abandoning() then C_Timer.After(1, Deselect) return end
	pendingDeselect = false
	if C_QuestLog and C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, 0) end
end

Deselect = function()
	if deselectQueued then return end
	deselectQueued = true
	C_Timer.After(0, DeselectNow)
end

local function BlizzardQuestPins(map)
	local shown, n = {}, 0
	if type(map.pinPools) ~= "table" then return shown, n end
	for template, pool in pairs(map.pinPools) do
		if type(pool) == "table" and pool.EnumerateActive and not (type(template) == "string" and template:find("Blob", 1, true)) then
			for pin in pool:EnumerateActive() do
				if type(pin) == "table" and pin.questID and pin.IsShown and pin:IsShown() and not shown[pin.questID] then
					shown[pin.questID] = true
					n = n + 1
				end
			end
		end
	end
	return shown, n
end

local function HostQuests(host)
	local list, seen = {}, {}
	local info = host and C_Map.GetMapInfo(host)
	if not info or not SHOWS[info.mapType] or not C_QuestLog.GetQuestsOnMap then return list end
	for _, q in ipairs(C_QuestLog.GetQuestsOnMap(host) or NONE) do
		local id = q.questID
		if id and q.x and q.y and not q.isMapIndicatorQuest and not seen[id] and (not _G.HaveQuestData or _G.HaveQuestData(id)) then
			seen[id] = true
			list[#list + 1] = q
		end
	end
	return list
end

local function Missing(map, host)
	local wanted = HostQuests(host)
	local shown, n = BlizzardQuestPins(map)
	stats.blizzard, stats.host = n, #wanted
	local list = {}
	for _, q in ipairs(wanted) do
		if not shown[q.questID] then list[#list + 1] = q end
	end
	return list
end

local function OffHostQuests(S, host)
	if not (S and S.WORLD and S.Rect) then return false end
	local hostIDs = {}
	for _, q in ipairs(host and C_QuestLog.GetQuestsOnMap(host) or NONE) do hostIDs[q.questID] = true end
	for _, info in ipairs(C_Map.GetMapChildrenInfo(S.WORLD, UIMAP.Zone or 3, true) or NONE) do
		if info.mapID ~= host and S.Rect(info.mapID) then
			for _, q in ipairs(C_QuestLog.GetQuestsOnMap(info.mapID) or NONE) do
				if q.questID and q.x and q.y and not q.isMapIndicatorQuest and not hostIDs[q.questID] then return true end
			end
		end
	end
	return false
end

local function CheckQuestSet(S, mod, host)
	stats.xiusmaps = 0
	if not (S and mod and mod.db and Stitched(mod)) or mod.db.allQuests == false or not PoiOn() then return end
	local set = S.GetPinSet and S.GetPinSet("quests")
	if set then stats.xiusmaps = #set.pins end
	if set and set.on and #set.pins > 0 then return end
	local now = GetTime()
	if now - lastRebuild < REBUILD_GAP or type(mod.RefreshQuests) ~= "function" then return end
	if not OffHostQuests(S, host) then
		lastRebuild = now
		return
	end
	lastRebuild = now
	if pcall(mod.RefreshQuests, mod) then stats.rebuilt = stats.rebuilt + 1 end
	set = S.GetPinSet and S.GetPinSet("quests")
	stats.xiusmaps = set and #set.pins or 0
	if stats.xiusmaps == 0 then lastRebuild = now + EMPTY_WAIT end
end

local function ExtraEnter(pin)
	local q = pin.data
	if not q then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.id)
	GameTooltip:SetText(title or "?", 1, 0.82, 0)
	if q.complete then
		GameTooltip:AddLine(_G.QUEST_WATCH_QUEST_READY or "Ready for turn-in", 0.5, 0.95, 0.4)
	else
		local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q.id)
		if index and _G.GetNumQuestLeaderBoards and _G.GetQuestLogLeaderBoard then
			for i = 1, _G.GetNumQuestLeaderBoards(index) or 0 do
				local text, _, finished = _G.GetQuestLogLeaderBoard(i, index)
				if text and not finished then GameTooltip:AddLine((_G.QUEST_DASH or "- ") .. text, 1, 1, 1, true) end
			end
		end
	end
	GameTooltip:Show()
end

local function ExtraClick(pin)
	local q = pin.data
	if q and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then pcall(C_SuperTrack.SetSuperTrackedQuestID, q.id) end
end

local function Mark(S, pin, complete)
	if not pin.xmQuestMark then
		pin.xmQuestMark = pin:CreateTexture(nil, "OVERLAY")
		pin.xmQuestMark:SetPoint("CENTER")
	end
	local m, size = pin.xmQuestMark, BADGE.size * 0.6
	m:SetSize(size, size)
	S.Look(m, complete and TURN_IN or IN_PROGRESS)
	m:Show()
end

local function DrawExtra(S, mod, host, list)
	if not (S and S.PinSet and S.AddPin and S.ClearPinSet and S.Look) then return end
	if S.IsBuilt and not S.IsBuilt() then return end
	if not Stitched(mod) or type(mod.ToWorld) ~= "function" then list = NONE end
	local parts = { tostring(host) }
	for _, q in ipairs(list) do
		local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(q.questID) or false
		parts[#parts + 1] = q.questID .. (complete and "c" or "") .. ":" .. math.floor(q.x * 1000) .. ":" .. math.floor(q.y * 1000)
	end
	local sig = table.concat(parts, ",")
	if sig == extraSig then return end
	extraSig = sig
	if not extraSet then
		local ok, set = pcall(S.PinSet, "xm_quests", 1, 5)
		if not ok then return end
		extraSet = set
	end
	S.ClearPinSet(extraSet)
	local n = 0
	for _, q in ipairs(list) do
		local ok, u, v = pcall(mod.ToWorld, host, q.x, q.y)
		if ok and u and v then
			local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(q.questID) or false
			local pin = S.AddPin(extraSet, u, v, BADGE, { id = q.questID, complete = complete })
			Mark(S, pin, complete)
			pin:SetScript("OnEnter", ExtraEnter)
			pin:SetScript("OnLeave", GameTooltip_Hide)
			pin.OnClick = ExtraClick
			n = n + 1
		end
	end
	if n > 0 then stats.restored = stats.restored + 1 end
	stats.extra = n
	if S.SetPinSetOn then S.SetPinSetOn(extraSet, true) end
end

local function Check()
	local map = Map()
	if not (map and map:IsShown()) then return end
	local S, mod = Parts()
	local reading = ReadingDetails()
	local host = map.GetMapID and map:GetMapID()
	local missing = NONE
	if host and not reading and PoiOn() then missing = Missing(map, host) end
	if #missing > 0 then strikes = strikes + 1 else strikes = 0 end
	DrawExtra(S, mod, host, strikes >= 2 and missing or NONE)
	pcall(CheckQuestSet, S, mod, host)
end

local driver = CreateFrame("Frame")
driver:Hide()
driver.wait = 0
driver:SetScript("OnUpdate", function(self, elapsed)
	self.wait = self.wait - elapsed
	if self.wait > 0 then return end
	self.wait = EVERY
	local ok = pcall(Check)
	if not ok then self.wait = EVERY * 5 end
end)

local function Setup()
	local map = Map()
	if not map or driver.setup then return end
	driver.setup = true
	map:HookScript("OnShow", function()
		strikes = 0
		extraSig = nil
		driver.wait = 0.2
		driver:Show()
	end)
	local watch = CreateFrame("Frame", nil, map)
	watch:SetScript("OnHide", function()
		driver:Hide()
		Deselect()
	end)
	if map:IsShown() then driver:Show() end
end

local function HookLog()
	local log = _G.QuestLogFrame
	if logHooked or type(log) ~= "table" or not log.HookScript then return end
	logHooked = true
	log:HookScript("OnHide", Deselect)
end

ns.Tweaks.InitQuestGuard = function()
	pcall(Setup)
	pcall(HookLog)
	ns.RegisterEvent("TweaksQuestGuard", "PLAYER_REGEN_ENABLED", function()
		if pendingDeselect then Deselect() end
	end)
	ns.RegisterEvent("TweaksQuestGuard", "ADDON_LOADED", function()
		pcall(Setup)
		pcall(HookLog)
	end)
end
