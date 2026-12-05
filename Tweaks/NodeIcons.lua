local TEMPLATE = "ForeverCompanionNodePinTemplate"
local MAX_ICONS = 4

local pending = false
local mixinHooked = false
local mapHooked = false
local extras = setmetatable({}, { __mode = "k" })
local modified = setmetatable({}, { __mode = "k" })

local function Restore(pin)
	if not modified[pin] then return end
	modified[pin] = nil
	pin.omtStack = nil
	local h = pin:GetHeight()
	if h and h > 0 then pin:SetWidth(h) end
	if pin.Icon then
		pin.Icon:ClearAllPoints()
		pin.Icon:SetAllPoints(pin)
	end
	local list = extras[pin]
	if list then
		for _, t in ipairs(list) do t:Hide() end
	end
	pin:Show()
end

local function Extra(pin, i)
	local list = extras[pin]
	if not list then
		list = {}
		extras[pin] = list
	end
	local t = list[i]
	if not t then
		t = pin:CreateTexture(nil, "ARTWORK")
		list[i] = t
	end
	return t
end

local function Copy(dst, src)
	dst:SetTexture(src:GetTexture())
	dst:SetTexCoord(src:GetTexCoord())
	if dst.SetDesaturated and src.IsDesaturated then dst:SetDesaturated(src:IsDesaturated() and true or false) end
	dst:SetVertexColor(src:GetVertexColor())
	dst:SetAlpha(src:GetAlpha())
end

local function ByLevel(a, b)
	local la, lb = tonumber(a.e.l) or 0, tonumber(b.e.l) or 0
	if la ~= lb then return la < lb end
	return tostring(a.e.n or "") < tostring(b.e.n or "")
end

local function Merge(group)
	table.sort(group, ByLevel)
	local keep = group[1]
	local h = keep:GetHeight()
	if not (keep.Icon and h and h > 0) then return end
	local seen, stack, icons = {}, {}, {}
	for i, pin in ipairs(group) do
		if i > 1 then
			pin:Hide()
			modified[pin] = true
		end
		local name = tostring(pin.e.n or "")
		if not seen[name] then
			seen[name] = true
			stack[#stack + 1] = pin.e
			if #icons < MAX_ICONS and pin.Icon then icons[#icons + 1] = pin end
		end
	end
	modified[keep] = true
	if #stack < 2 then return end
	keep.omtStack = stack
	keep:SetWidth(h * #icons)
	keep.Icon:ClearAllPoints()
	keep.Icon:SetSize(h, h)
	keep.Icon:SetPoint("LEFT", keep, "LEFT", 0, 0)
	for j = 2, #icons do
		local t = Extra(keep, j - 1)
		Copy(t, icons[j].Icon)
		t:ClearAllPoints()
		t:SetSize(h, h)
		t:SetPoint("LEFT", keep, "LEFT", (j - 1) * h, 0)
		t:Show()
	end
end

local function Process()
	local map = _G.WorldMapFrame
	if not (map and map.EnumeratePinsByTemplate) then return end
	local groups, order = {}, {}
	for pin in map:EnumeratePinsByTemplate(TEMPLATE) do
		Restore(pin)
		if type(pin.e) == "table" and type(pin.nx) == "number" and type(pin.ny) == "number" and pin:IsShown() then
			local key = string.format("%.4f:%.4f", pin.nx, pin.ny)
			local g = groups[key]
			if not g then
				g = {}
				groups[key] = g
				order[#order + 1] = g
			end
			g[#g + 1] = pin
		end
	end
	for _, g in ipairs(order) do
		if #g > 1 then Merge(g) end
	end
end

local function Schedule()
	if pending then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		pcall(Process)
	end)
end

local function Tooltip(pin)
	local stack = pin and pin.omtStack
	if type(stack) ~= "table" or #stack < 2 or not GameTooltip or not GameTooltip:IsOwned(pin) then return end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("This spot can also spawn:", 0.6, 0.8, 1)
	for i = 2, #stack do
		local e = stack[i]
		local prof = e.sl == 182 and "Herbalism " or "Mining "
		GameTooltip:AddDoubleLine(tostring(e.n or "?"), prof .. tostring(e.l or 0), 1, 0.82, 0, 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function HookMixin()
	if mixinHooked then return end
	local mixin = _G.ForeverCompanionNodePinMixin
	if type(mixin) ~= "table" or type(mixin.OnMouseEnter) ~= "function" then return end
	mixinHooked = true
	hooksecurefunc(mixin, "OnMouseEnter", function(pin) pcall(Tooltip, pin) end)
end

local function HookMap()
	if mapHooked then return end
	local map = _G.WorldMapFrame
	if not (map and type(map.AcquirePin) == "function" and map.EnumeratePinsByTemplate) then return end
	mapHooked = true
	hooksecurefunc(map, "AcquirePin", function(_, template)
		if template == TEMPLATE then Schedule() end
	end)
end

pcall(HookMixin)

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event)
	pcall(HookMixin)
	pcall(HookMap)
	if event == "PLAYER_LOGIN" then self:UnregisterEvent("PLAYER_LOGIN") end
	if mixinHooked and mapHooked then self:UnregisterAllEvents() end
end)
