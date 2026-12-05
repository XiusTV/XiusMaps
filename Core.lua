--------------------------------------------------------------------------------
-- XiusMaps Core: saved settings (XiusMapsDB / XiusMapsCharDB), events,
-- XiusCore shared services (SecretValue, CombatGate, ZoneBus, ProfessionCache,
-- RosterBus), 16001 secret-value guards, and dark-mode look helpers.
--------------------------------------------------------------------------------

local ADDON, ns = ...
_G.XiusMaps = ns

local type, pairs, ipairs, pcall, tostring, tonumber, select = type, pairs, ipairs, pcall, tostring, tonumber, select
local math_huge = math.huge

ns.name = ADDON
ns.title = "Xius Maps"
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "1.0.0"
ns.ACCENT = "FFD100"
ns.Media = { path = "Interface\\AddOns\\" .. ADDON .. "\\Media\\" }
ns.Media.tex = ns.Media.path .. "Textures\\" .. (ns.Client or "Forever") .. "\\"
ns.Media.tweaks = ns.Media.path .. "Tweaks\\"
ns.Media.flight = ns.Media.path .. "FlightMap\\"
ns.loadMs = { start = debugprofilestop and debugprofilestop(), parts = {} }

-- Shared state buckets (used across files so every .lua stays well under 140 file-scope locals)
ns.State = ns.State or {}
ns.Const = ns.Const or {}
-- saved defaults for XiusMapsDB.tweaks (parchment at every zoom, node filters, window rules)
ns.Const.TweakDefaults = {
	keepBlizzardSize = true, liveZoneArt = true, zoneArtAllZooms = false, onTop = true,
	performance = true, pinZoom = 8, hideVendors = true, satellite = false,
	gather = true, gatherMinimap = true, gatherOnlyKnown = true, gatherHideLow = false,
	gatherFadePlayer = true, gatherRecord = true, gatherIconSize = 12, gatherMinimapSize = 8,
	gatherTrackDist = 100, gatherLearned = {}, gatherObjects = {},
}
ns.Fn = ns.Fn or {}
ns.Tweaks = ns.Tweaks or {}
ns.Flight = ns.Flight or {}

ns.L = setmetatable({}, { __index = function(_, k) return k end })

function ns:Print(fmt, ...)
	local msg = select("#", ...) > 0 and fmt:format(...) or tostring(fmt)
	if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
		DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Maps]|r " .. msg)
	end
end

function ns.GoldKeys(line)
	if type(line) ~= "string" then return line end
	return line
end

--------------------------------------------------------------------------------
-- XiusCore shared services (lazy on-demand, zero duplicate scans)
--------------------------------------------------------------------------------

local Svc = {}
ns.Svc = Svc

function Svc.Core()
	return _G.XiusCore or _G.XiusUI
end

function Svc.Use(name)
	if Svc[name] ~= nil then return Svc[name] or nil end
	local core = Svc.Core()
	if core and core.UseService then
		Svc[name] = core:UseService(name) or false
	else
		Svc[name] = false
	end
	return Svc[name] or nil
end

function Svc.Secret() return Svc.Use("SecretValue") end
function Svc.Combat() return Svc.Use("CombatGate") end
function Svc.Zone() return Svc.Use("ZoneBus") end
function Svc.Professions() return Svc.Use("ProfessionCache") end
function Svc.Roster() return Svc.Use("RosterBus") end

--------------------------------------------------------------------------------
-- 16001 Secret-Value & Taint-Safe Helpers (routed through XiusUI / XiusCore)
--------------------------------------------------------------------------------

local Safe = {}
ns.Safe = Safe

function Safe.IsSecret(v)
	if v == nil then return false end
	local ui = _G.XiusUI
	if ui and ui.Hidden then return ui:Hidden(v) end
	if issecretvalue then
		local ok, s = pcall(issecretvalue, v)
		if ok and s then return true end
	end
	if issecrettable then
		local ok, s = pcall(issecrettable, v)
		if ok and s then return true end
	end
	if canaccessvalue then
		local ok, can = pcall(canaccessvalue, v)
		if ok and not can then return true end
	end
	return false
end

function Safe.Table(v)
	if v == nil or Safe.IsSecret(v) then return nil end
	return type(v) == "table" and v or nil
end

function Safe.Value(v)
	if Safe.IsSecret(v) then return nil end
	return v
end

function Safe.Number(v, fallback)
	local ui = _G.XiusUI
	if ui and ui.SafeNumber then
		local n = ui:SafeNumber(v, fallback)
		if type(n) == "number" and n == n and n > -math_huge and n < math_huge then
			return n
		end
		return fallback
	end
	if Safe.IsSecret(v) then return fallback end
	local n = tonumber(v)
	if type(n) == "number" and n == n and n > -math_huge and n < math_huge then
		return n
	end
	return fallback
end

function Safe.String(v, fallback)
	local ui = _G.XiusUI
	if ui and ui.SafeString then
		local s = ui:SafeString(v, fallback or "")
		if s == "" and fallback == nil then return nil end
		return s
	end
	if Safe.IsSecret(v) or type(v) ~= "string" or v == "" then return fallback end
	return v
end

function Safe.Width(frame, fallback)
	local ui = _G.XiusUI
	if ui and ui.SafeWidth then return ui:SafeWidth(frame, fallback) end
	if type(frame) ~= "table" or not frame.GetWidth then return fallback end
	local ok, w = pcall(frame.GetWidth, frame)
	return ok and Safe.Number(w, fallback) or fallback
end

function Safe.Height(frame, fallback)
	local ui = _G.XiusUI
	if ui and ui.SafeHeight then return ui:SafeHeight(frame, fallback) end
	if type(frame) ~= "table" or not frame.GetHeight then return fallback end
	local ok, h = pcall(frame.GetHeight, frame)
	return ok and Safe.Number(h, fallback) or fallback
end

function Safe.Left(frame, fallback)
	if type(frame) ~= "table" or not frame.GetLeft then return fallback end
	local ok, l = pcall(frame.GetLeft, frame)
	return ok and Safe.Number(l, fallback) or fallback
end

function Safe.Top(frame, fallback)
	if type(frame) ~= "table" or not frame.GetTop then return fallback end
	local ok, t = pcall(frame.GetTop, frame)
	return ok and Safe.Number(t, fallback) or fallback
end

function Safe.Rect(frame)
	local ui = _G.XiusUI
	if ui and ui.SafeRect then return ui:SafeRect(frame) end
	if type(frame) ~= "table" or not frame.GetRect then return nil, nil, nil, nil end
	local ok, l, b, w, h = pcall(frame.GetRect, frame)
	if not ok then return nil, nil, nil, nil end
	return Safe.Number(l), Safe.Number(b), Safe.Number(w), Safe.Number(h)
end

function Safe.EffectiveScale(frame, fallback)
	if type(frame) ~= "table" or not frame.GetEffectiveScale then return fallback or 1 end
	local ok, s = pcall(frame.GetEffectiveScale, frame)
	local n = ok and Safe.Number(s)
	if n and n > 0 then return n end
	return fallback or 1
end

function Safe.CursorPosition()
	if not GetCursorPosition then return nil, nil end
	local ok, x, y = pcall(GetCursorPosition)
	if not ok then return nil, nil end
	return Safe.Number(x), Safe.Number(y)
end

function Safe.UnitName(unit)
	if not UnitName then return nil end
	local ok, name, realm = pcall(UnitName, unit)
	if not ok then return nil end
	return Safe.String(name), Safe.String(realm)
end

function Safe.UnitGUID(unit)
	if not UnitGUID then return nil end
	local ok, guid = pcall(UnitGUID, unit)
	if not ok then return nil end
	return Safe.String(guid)
end

function Safe.XY(vec)
	if Safe.IsSecret(vec) or type(vec) ~= "table" then return end
	local x, y
	if vec.GetXY then
		local ok, gx, gy = pcall(vec.GetXY, vec)
		if ok then x, y = gx, gy end
	else
		x, y = vec.x, vec.y
	end
	return Safe.Number(x), Safe.Number(y)
end

function Safe.PlayerPos(mapID)
	local id = mapID or Safe.Call(C_Map.GetBestMapForUnit, "player")
	if not id then return nil end
	local pos = Safe.Call(C_Map.GetPlayerMapPosition, id, "player")
	local x, y = Safe.XY(pos)
	if x and y then return id, x, y, pos end
	return id
end

function Safe.Finite(...)
	for i = 1, select("#", ...) do
		local n = select(i, ...)
		if type(n) ~= "number" or Safe.IsSecret(n) or n ~= n or n == math_huge or n == -math_huge then
			return false
		end
	end
	return true
end

function Safe.Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	return Safe.Value(v)
end

--------------------------------------------------------------------------------
-- Events & Combat-Safe Deferral
--------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}
eventFrame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then return end
	for owner, fn in pairs(list) do
		local ok, err = pcall(fn, owner, event, ...)
		if not ok then geterrorhandler()(err) end
	end
end)

function ns.RegisterEvent(owner, event, fn)
	if not handlers[event] then
		if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return false end
		handlers[event] = {}
	end
	handlers[event][owner] = fn or owner[event]
	return true
end

function ns.UnregisterEvent(owner, event)
	local list = handlers[event]
	if not list then return end
	list[owner] = nil
	if next(list) == nil then
		handlers[event] = nil
		eventFrame:UnregisterEvent(event)
	end
end

function ns.OutOfCombat(key, fn)
	if type(fn) ~= "function" then return end
	local gate = Svc.Combat()
	if gate and gate.Defer then
		return gate:Defer("XiusMaps:" .. tostring(key), fn)
	end
	if not (InCombatLockdown and InCombatLockdown()) then
		return fn()
	end
	local bucket = ns.State.afterFight or {}
	ns.State.afterFight = bucket
	bucket[key] = fn
	ns.RegisterEvent(bucket, "PLAYER_REGEN_ENABLED", function()
		local list = ns.State.afterFight
		ns.State.afterFight = {}
		ns.UnregisterEvent(list, "PLAYER_REGEN_ENABLED")
		for _, f in pairs(list) do
			local ok, err = pcall(f)
			if not ok then geterrorhandler()(err) end
		end
	end)
end

ns.EscapeFrames = {}
function ns.CloseOnEscape(name)
	for _, n in ipairs(ns.EscapeFrames) do if n == name then return end end
	ns.EscapeFrames[#ns.EscapeFrames + 1] = name
	if ns.State.escapeHooked or type(CloseSpecialWindows) ~= "function" then return end
	ns.State.escapeHooked = true
	hooksecurefunc("CloseSpecialWindows", function()
		for _, n in ipairs(ns.EscapeFrames) do
			local f = _G[n]
			if type(f) == "table" and f.IsShown and f:IsShown() and f.Hide then f:Hide() end
		end
	end)
end

function ns.EscapeFrameShown(except)
	for _, n in ipairs(ns.EscapeFrames) do
		local f = _G[n]
		if f and f ~= except and type(f) == "table" and f.IsShown and f:IsShown() then return true end
	end
	return false
end

--------------------------------------------------------------------------------
-- Modules & SavedVariables (XiusMapsDB / XiusMapsCharDB)
--------------------------------------------------------------------------------

ns.modules = {}

function ns:NewModule(key, spec)
	local mod = spec or {}
	mod.key = key
	mod.defaults = mod.defaults or {}
	if mod.defaults.enabled == nil then mod.defaults.enabled = true end
	ns.modules[key] = mod
	return mod
end

function ns:GetModule(key)
	return ns.modules[key]
end

local function Fill(t, defaults)
	for k, v in pairs(defaults) do
		if t[k] == nil then
			t[k] = type(v) == "table" and Fill({}, v) or v
		elseif type(v) == "table" and type(t[k]) == "table" then
			Fill(t[k], v)
		end
	end
	return t
end

function ns.ScrubSaved(t, seen)
	if type(t) ~= "table" then return end
	seen = seen or {}
	if seen[t] then return end
	seen[t] = true
	for k, v in pairs(t) do
		if type(v) == "number" and not Safe.Finite(v) then
			t[k] = nil
		elseif type(v) == "table" then
			ns.ScrubSaved(v, seen)
		end
	end
end

function ns:InitDB()
	XiusMapsDB = XiusMapsDB or {}
	XiusMapsCharDB = XiusMapsCharDB or {}
	for key, mod in pairs(ns.modules) do
		mod.fresh = XiusMapsDB[key] == nil
		if not mod.fresh and mod.Migrate then mod.Migrate(XiusMapsDB[key]) end
		XiusMapsDB[key] = Fill(XiusMapsDB[key] or {}, mod.defaults)
		XiusMapsCharDB[key] = XiusMapsCharDB[key] or {}
		mod.db, mod.char = XiusMapsDB[key], XiusMapsCharDB[key]
	end
	-- the whole saved table, for the Tweaks, Flight Map and XiusCore settings page
	ns.db = XiusMapsDB
	ns.db.tweaks = Fill(type(ns.db.tweaks) == "table" and ns.db.tweaks or {}, ns.Const.TweakDefaults)
	-- "Parchment map at all zoom levels" is off by default now (crisp painted continent art zoomed out): once for
	-- every save, the old default (on, written in by the first version) is turned off; set on again after, it stays
	if not ns.db.tweaks.zoneArtOffV2 then
		ns.db.tweaks.zoneArtOffV2 = true
		ns.db.tweaks.zoneArtAllZooms = false
	end
	if type(ns.db.flightmap) ~= "table" then ns.db.flightmap = {} end
	-- Scrub retired legacy instance-window geometry keys if present from older SavedVariables
	if type(XiusInstancesDB) == "table" then
		XiusInstancesDB.mapPoint = nil
		XiusInstancesDB.mapSize = nil
		XiusInstancesDB.drawerCollapsed = nil
	end
	if not ns.scrubOwner then
		ns.scrubOwner = {}
		ns.RegisterEvent(ns.scrubOwner, "PLAYER_LOGOUT", function()
			ns.ScrubSaved(XiusMapsDB)
			ns.ScrubSaved(XiusMapsCharDB)
		end)
	end
end

function ns:EnableModules()
	for _, mod in pairs(ns.modules) do
		if mod.db and mod.db.enabled and not mod.enabled then
			mod.enabled = true
			if mod.OnEnable then
				local ok, err = pcall(mod.OnEnable, mod)
				if not ok then
					mod.enabled = false
					ns:Print("|cffff6060failed to start|r: %s", tostring(err):sub(1, 300))
					geterrorhandler()(err)
				end
			end
		end
	end
end

function ns.OpenOptions(subTab)
	local tab = subTab or "worldmap"
	local core = Svc.Core()
	if core and core.OpenPage then
		core:OpenPage("Maps", tab)
		return
	end
	local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
	if lib and lib.Open then
		lib:Open("Maps", tab)
	end
end

function ns.NotifyOptions()
	local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
	if lib and lib.frame and lib.frame:IsShown() and lib.RefreshPage then
		lib:RefreshPage()
	end
end

--------------------------------------------------------------------------------
-- Option table helpers (the World Map / Extras / Close option lists are built with these)
--------------------------------------------------------------------------------

-- get / set for options stored in getTable(info)[key]; refresh() after a change
function ns.Bind(getTable, refresh)
	local function get(info)
		local v = getTable(info)[info[#info]]
		if info.type == "color" then
			v = v or { 1, 1, 1, 1 }
			return v[1], v[2], v[3], v[4] or 1
		end
		return v
	end
	local function set(info, a, b, c, d)
		local t = getTable(info)
		if info.type == "color" then
			t[info[#info]] = { a, b, c, d or 1 }
		else
			t[info[#info]] = a
		end
		if refresh then refresh(info) end
	end
	return get, set
end

function ns.Header(name, order)
	return { type = "header", name = name, order = order }
end

function ns.Desc(text, order)
	return { type = "description", name = text, order = order, fontSize = "medium" }
end

--------------------------------------------------------------------------------
-- Look: Xius Core dark-mode (#111318 / #FFD100) styling helpers
--------------------------------------------------------------------------------

local Look = {}
ns.Look = Look

function Look:Font(fs, size, flags)
	if not fs:SetFont(STANDARD_TEXT_FONT, size or 12, flags or "") then
		fs:SetFontObject(GameFontHighlight)
	end
	fs:SetShadowColor(0, 0, 0, 1)
	fs:SetShadowOffset(1, -1)
	return fs
end

function Look:Panel(frame, opts)
	opts = opts or {}
	local bd = frame.omBackdrop
	if not bd then
		bd = CreateFrame("Frame", nil, frame, "BackdropTemplate")
		bd:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
		frame.omBackdrop = bd
	end
	local inset = opts.inset or 0
	bd:ClearAllPoints()
	bd:SetPoint("TOPLEFT", -inset, inset)
	bd:SetPoint("BOTTOMRIGHT", inset, -inset)
	bd:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	bd:SetBackdropColor(0.067, 0.075, 0.094, opts.alpha or 0.94)
	bd:SetBackdropBorderColor(0.24, 0.27, 0.34, 1)
	return bd
end

function Look:Dropdown(frame)
	local bd = Look:Panel(frame, { alpha = 0.97 })
	bd:SetBackdropBorderColor(0.83, 0.66, 0.24, 0.9)
	return 6, 6, 6, 6
end

function Look:Window(frame, title, onClose)
	local top = 26
	local bd = Look:Panel(frame, { alpha = 0.96 })
	bd:SetBackdropBorderColor(0.83, 0.66, 0.24, 0.9)
	local bar = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(top)
	bar:SetColorTexture(0.085, 0.095, 0.125, 1)
	local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	text:SetPoint("TOPLEFT", 12, -6)
	text:SetPoint("TOPRIGHT", -30, -6)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(false)
	text:SetTextColor(1, 0.82, 0)
	text:SetText(title or "")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetFrameLevel(frame:GetFrameLevel() + 20)
	close:SetHitRectInsets(-4, -4, -4, -4)
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", onClose or function() frame:Hide() end)
	return top, text, close
end

--------------------------------------------------------------------------------
-- Standardized Map Chrome Constants & Controls (#111318 / #FFD100)
-- Shared across World Map, Dungeon/Raid Maps, and Flight Map for pixel parity.
--------------------------------------------------------------------------------

Look.CHROME = {
	TITLE_H = 22,
	GEAR_SIZE = 18,
	GEAR_GAP = 6,
	SEARCH_H = 20,
	SEARCH_MIN = 96,
	SEARCH_MAX = 185,
	SEARCH_GAP = 6,
	NAV_LEFT = 60,     -- strictly >= 56, clear of the top-left portrait ring
	NAV_TOP = -28,
	NAV_RIGHT = -8,
	NAV_H = 28,
	BTN_H = 22,
	DRAWER_W = 320,
}

Look.COLORS = {
	BG = { 0.067, 0.075, 0.094 },         -- #111318
	BAR = { 0.067, 0.075, 0.094 },        -- #111318
	BTN = { 0.098, 0.110, 0.141 },
	BTN_HOVER = { 0.145, 0.169, 0.220 },
	BTN_ACTIVE = { 0.196, 0.169, 0.078 },
	BORDER = { 0.24, 0.27, 0.34 },
	GOLD = { 1.0, 0.82, 0.0 },            -- #FFD100
	GOLD_DIM = { 0.68, 0.55, 0.18 },
	TEXT = { 0.92, 0.93, 0.96 },
	MUTED = { 0.68, 0.71, 0.78 },
}

function Look:PaintBox(frame, bg, border, alpha)
	if not frame._xFill then
		frame._xFill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		frame._xFill:SetAllPoints()
	end
	if bg then
		frame._xFill:SetColorTexture(bg[1], bg[2], bg[3], alpha or 0.96)
	end
	if not frame._xEdge then
		local e = {}
		for i = 1, 4 do e[i] = frame:CreateTexture(nil, "BORDER") end
		e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
		e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
		e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
		e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
		frame._xEdge = e
	end
	if border then
		local a = border[4] or 0.9
		for i = 1, 4 do frame._xEdge[i]:SetColorTexture(border[1], border[2], border[3], a) end
	end
end

function Look:CreateGearButton(parent, name, onClick)
	local C = Look.COLORS
	local btn = CreateFrame("Button", name, parent)
	btn:SetSize(Look.CHROME.GEAR_SIZE, Look.CHROME.GEAR_SIZE)
	Look:PaintBox(btn, C.BG, C.GOLD_DIM, 1)
	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetVertexColor(0.85, 0.86, 0.90, 1)
	btn.Icon = icon
	local function paint(hover)
		Look:PaintBox(btn, hover and C.BTN_HOVER or C.BG, hover and C.GOLD or C.GOLD_DIM, 1)
		if hover then icon:SetVertexColor(1, 0.9, 0.45, 1) else icon:SetVertexColor(0.82, 0.84, 0.88, 1) end
	end
	paint(false)
	btn:SetScript("OnEnter", function(self)
		paint(true)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:SetText("Xius Maps Settings", 1, 0.82, 0)
		GameTooltip:AddLine("Open Xius Maps settings in Xius Core.", 0.85, 0.85, 0.85, true)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function()
		paint(false)
		GameTooltip:Hide()
	end)
	btn:SetScript("OnClick", onClick or function()
		if ns.OpenOptions then ns.OpenOptions() end
	end)
	return btn
end

-- Anchors the settings gear button strictly 6px to the right of centered titleText:
--   * auto-sized FontString: Point("LEFT", titleText, "RIGHT", 6, 0) directly
--   * full-width stretched TitleContainer.TitleText: centers a text-sized proxy on titleText
--     and anchors Point("LEFT", proxy, "RIGHT", 6, 0) so the gear hugs the visible title text.
function Look:AnchorGearNextToTitle(gear, titleText, hostFrame)
	if not (gear and titleText) then return nil end
	local strW = Safe.Number(titleText.GetStringWidth and Safe.Call(titleText.GetStringWidth, titleText), 0) or 0
	local boxW = Safe.Number(titleText.GetWidth and Safe.Call(titleText.GetWidth, titleText), 0) or 0
	gear:ClearAllPoints()
	if boxW > 0 and strW > 0 and boxW <= strW + 12 then
		gear:SetPoint("LEFT", titleText, "RIGHT", Look.CHROME.GEAR_GAP, 0)
		return titleText
	end
	if not gear._titleProxy then
		gear._titleProxy = CreateFrame("Frame", nil, hostFrame or gear:GetParent())
		gear._titleProxy:EnableMouse(false)
		gear._titleProxy:SetHeight(Look.CHROME.GEAR_SIZE)
	end
	local proxy = gear._titleProxy
	proxy:SetWidth(math.max(24, math.floor(strW + 0.5)))
	proxy:ClearAllPoints()
	proxy:SetPoint("CENTER", titleText, "CENTER", 0, 0)
	gear:SetPoint("LEFT", proxy, "RIGHT", Look.CHROME.GEAR_GAP, 0)
	return proxy
end

function Look:CreateNavBar(parent, name)
	local C = Look.COLORS
	local CH = Look.CHROME
	local bar = CreateFrame("Frame", name, parent)
	bar:SetPoint("TOPLEFT", parent, "TOPLEFT", CH.NAV_LEFT, CH.NAV_TOP)
	bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", CH.NAV_RIGHT, CH.NAV_TOP)
	bar:SetHeight(CH.NAV_H)
	bar:EnableMouse(true)
	Look:PaintBox(bar, C.BAR, C.GOLD_DIM, 0.97)
	return bar
end

function Look:CreateNavButton(parent, label, opts)
	opts = opts or {}
	local C = Look.COLORS
	local btn = CreateFrame("Button", opts.name, parent)
	btn:SetHeight(opts.height or Look.CHROME.BTN_H)
	btn._isDropdown = opts.dropdown and true or false
	btn._active = false
	btn._hover = false

	local fs = Look:Font(btn:CreateFontString(nil, "OVERLAY"), opts.fontSize or 11)
	fs:SetPoint("LEFT", btn, "LEFT", 8, 0)
	fs:SetPoint("RIGHT", btn, "RIGHT", btn._isDropdown and -18 or -8, 0)
	fs:SetJustifyH(opts.align or (btn._isDropdown and "LEFT" or "CENTER"))
	fs:SetWordWrap(false)
	btn.Label = fs

	if btn._isDropdown then
		local chev = Look:Font(btn:CreateFontString(nil, "OVERLAY"), 10)
		chev:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
		chev:SetText("v")
		chev:SetTextColor(C.GOLD[1], C.GOLD[2], C.GOLD[3], 0.95)
		btn.Chevron = chev
	end

	local function paint()
		local bg = btn._active and C.BTN_ACTIVE or (btn._hover and C.BTN_HOVER or C.BTN)
		local bd = (btn._active or btn._hover) and C.GOLD or C.GOLD_DIM
		Look:PaintBox(btn, bg, bd, 0.98)
		if btn._active then
			fs:SetTextColor(C.GOLD[1], C.GOLD[2], C.GOLD[3], 1)
		elseif btn._hover then
			fs:SetTextColor(1, 0.94, 0.62, 1)
		else
			fs:SetTextColor(C.TEXT[1], C.TEXT[2], C.TEXT[3], 1)
		end
	end
	btn._paint = paint
	paint()

	function btn:SetActive(on)
		self._active = on and true or false
		paint()
	end

	function btn:SetLabel(text, minW, maxW)
		fs:SetText(text or "")
		local pad = self._isDropdown and 28 or 18
		local want = math.floor((fs:GetStringWidth() or 40) + 0.5) + pad
		local lo = minW or opts.minWidth or 54
		local hi = maxW or opts.maxWidth or 220
		self:SetWidth(math.max(lo, math.min(hi, want)))
	end

	btn:SetScript("OnEnter", function(self)
		self._hover = true
		paint()
		if self._tip then
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
			if type(self._tip) == "function" then
				self._tip(self)
			else
				GameTooltip:SetText(tostring(self._tip), 1, 0.82, 0)
				if self._tipDesc then GameTooltip:AddLine(self._tipDesc, 0.85, 0.85, 0.85, true) end
			end
			GameTooltip:Show()
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self._hover = false
		paint()
		GameTooltip:Hide()
	end)
	if opts.tip then btn._tip = opts.tip end
	if opts.tipDesc then btn._tipDesc = opts.tipDesc end
	if opts.onClick then btn:SetScript("OnClick", opts.onClick) end
	btn:SetLabel(label or "")
	return btn
end

function Look:CreateDropdownMenu(parent, name, width, maxHeight)
	local C = Look.COLORS
	local menu = CreateFrame("Frame", name, parent, "BackdropTemplate")
	menu:SetSize(width or 250, maxHeight or 340)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetFrameLevel(220)
	menu:EnableMouse(true)
	menu:SetClampedToScreen(true)
	menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	menu:SetBackdropColor(C.BG[1], C.BG[2], C.BG[3], 0.98)
	menu:SetBackdropBorderColor(C.GOLD[1], C.GOLD[2], C.GOLD[3], 0.9)

	local scroll = CreateFrame("ScrollFrame", nil, menu, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -6)
	scroll:SetPoint("BOTTOMRIGHT", -26, 6)
	local child = CreateFrame("Frame", nil, scroll)
	child:SetWidth((width or 250) - 34)
	child:SetHeight(1)
	scroll:SetScrollChild(child)
	menu.scroll, menu.child, menu.rows = scroll, child, {}
	menu.maxHeight = maxHeight or 340
	menu.menuWidth = width or 250

	menu:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	menu:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
	menu:SetScript("OnEvent", function(self)
		if self:IsMouseOver() then return end
		if self._ownerBtn and self._ownerBtn:IsMouseOver() then return end
		self:Hide()
	end)

	function menu:OpenFor(anchorBtn, items)
		if self:IsShown() and self._ownerBtn == anchorBtn then
			self:Hide()
			return
		end
		self._ownerBtn = anchorBtn
		local rowW = self.menuWidth - 34
		self.child:SetWidth(rowW)
		local y = 0
		for i, item in ipairs(items or {}) do
			local row = self.rows[i]
			if not row then
				row = CreateFrame("Button", nil, self.child)
				row:SetWidth(rowW)
				row.hl = row:CreateTexture(nil, "HIGHLIGHT")
				row.hl:SetAllPoints()
				row.hl:SetColorTexture(1, 0.82, 0, 0.16)
				row.left = Look:Font(row:CreateFontString(nil, "OVERLAY"), 11)
				row.left:SetPoint("LEFT", 6, 0)
				row.left:SetJustifyH("LEFT")
				row.left:SetWordWrap(false)
				row.right = Look:Font(row:CreateFontString(nil, "OVERLAY"), 10)
				row.right:SetPoint("RIGHT", -6, 0)
				row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
				self.rows[i] = row
			end
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			if item.kind == "header" then
				row:SetHeight(18)
				row:EnableMouse(false)
				row.hl:Hide()
				row.left:SetText("|cffffd100" .. (item.text or "") .. "|r")
				row.right:SetText("")
				row:SetScript("OnClick", nil)
				y = y + 20
			else
				row:SetHeight(20)
				row:EnableMouse(true)
				row.hl:Show()
				local txt = item.text or ""
				if item.active then txt = "|cffffd100" .. txt .. "|r" end
				row.left:SetText(txt)
				row.right:SetText(item.right or "")
				row:SetScript("OnClick", function()
					self:Hide()
					if item.click then item.click() end
				end)
				y = y + 21
			end
			row:Show()
		end
		for i = #(items or {}) + 1, #self.rows do self.rows[i]:Hide() end
		self.child:SetHeight(math.max(1, y))
		self:SetHeight(math.min(self.maxHeight, math.max(36, y + 14)))
		self.scroll:SetVerticalScroll(0)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -3)
		self:Show()
	end

	menu:Hide()
	return menu
end
