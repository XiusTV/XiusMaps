--[[
    Xius Maps — Seamless Zone <-> Continent <-> World Zoom & Host Handover
    Clamped strictly to Azeroth World (1.0x) — no space or multiple worlds.
]]

local _, ns = ...

local type = type
local ipairs = ipairs
local pcall = pcall
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local math_log = math.log
local math_exp = math.exp

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local IsMouseButtonDown = IsMouseButtonDown
local IsControlKeyDown = IsControlKeyDown
local hooksecurefunc = hooksecurefunc
local securecallfunction = securecallfunction

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local STEP = 1.28
local ZOOM_RATE = 14
local ZOOM_DONE = 0.003
local MAX_ZOOM = 48.0
local STILL = 0.08
local EDGE_SLACK = 0.2
local CENTRE_UNTIL = 1.6
local CONTINENT_OUT, CONTINENT_IN = 0.85, 0.95
local ZONE_OUT, ZONE_IN = 0.88, 0.94
local SAME = 1e-3

local map, container, grip, wheelCatcher

local function MapIsShown()
    return map and map.IsShown and map:IsShown()
end

local function SecureMapCall(method, ...)
    local frame = map
    if not frame then
        return
    end
    local fn = frame[method]
    if type(fn) ~= "function" then
        return
    end
    if securecallfunction then
        pcall(securecallfunction, fn, frame, ...)
    else
        pcall(fn, frame, ...)
    end
end
local taken, savedWheelMode, shownHost
local anim = { active = false, u = 0.5, v = 0.5, sx = 0, sy = 0, target = 1, down = false }
local scaleSnap, scrollXSnap, scrollYSnap, stillFor = nil, nil, nil, 0
local pending = false
local opened
local draggedFrom
local focusToken = 0
local resizeState = { ours = false, drag = nil, waiting = false, savedDefaultW = nil, savedDefaultH = nil }

local driver = CreateFrame("Frame")
driver:Hide()

local watcher = CreateFrame("Frame")
watcher:Hide()

local dragWatch = CreateFrame("Frame")
dragWatch:Hide()

-- Wheel zoom and map changes stay on for both satellite mode and the classic map.
local function IsEnabled()
    return true
end

-- Forever battleground maps are orphan maps. Darkspear Islands is 2524.
local BATTLEGROUND_MAPS = {
    [1459] = true,
    [1460] = true,
    [1461] = true,
    [2524] = true,
}

local function ReadableFlag(fn)
    if type(fn) ~= "function" then
        return false
    end
    local ok, value = pcall(fn)
    return ok and Safe.Flag(value) or false
end

local function PvPInstanceType()
    if C_PvP and ReadableFlag(C_PvP.IsBattleground) then
        return "pvp"
    end
    if C_PvP and ReadableFlag(C_PvP.IsArena) then
        return "arena"
    end
    local instanceType, instanceID
    if type(GetInstanceInfo) == "function" then
        local ok, _, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok then
            instanceType = Safe.String(kind)
            instanceID = Safe.Number(id)
        end
    end
    if instanceType ~= "pvp" and instanceType ~= "arena" and type(IsInInstance) == "function" then
        local ok, _, kind = pcall(IsInInstance)
        if ok then
            instanceType = Safe.String(kind) or instanceType
        end
    end
    if instanceType == "pvp" or instanceType == "arena" then
        return instanceType
    end
    -- Darkspear Islands, Arathi Basin, Warsong Gulch, Alterac Valley, Battle for Gilneas.
    if instanceID == 2997 or instanceID == 529 or instanceID == 489 or instanceID == 30 or instanceID == 3005 then
        return "pvp"
    end
    return nil
end

function WM.IsBattlegroundMap(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return false
    end
    if BATTLEGROUND_MAPS[mapID] then
        return true
    end
    if not (C_Map and C_Map.GetMapInfo) then
        return false
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or type(info) ~= "table" or Safe.IsSecret(info) then
        return false
    end
    local mapType = Safe.Number(info.mapType)
    local orphan = (Enum and Enum.UIMapType and Enum.UIMapType.Orphan) or 6
    return mapType == orphan and PvPInstanceType() ~= nil
end

-- Battleground and arena maps stay on the instance map while that map is open.
-- Darkspear Islands is an orphan map with a Kalimdor parent, so the painted-zone
-- check alone does not identify it.
function WM.PlayerBattlegroundMap()
    local mapID
    if MapUtil and type(MapUtil.GetDisplayableMapForPlayer) == "function" then
        local okMap, id = pcall(MapUtil.GetDisplayableMapForPlayer)
        mapID = okMap and Safe.Number(id) or nil
    end
    if not mapID and C_Map and C_Map.GetBestMapForUnit then
        local okMap, id = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = okMap and Safe.Number(id) or nil
    end
    if PvPInstanceType() or WM.IsBattlegroundMap(mapID) then
        return mapID
    end
    return nil
end

local function IsActiveHost(host)
    if WM.IsBattlegroundMap(host) then
        return false
    end
    local battleground = WM.PlayerBattlegroundMap()
    if battleground and host == battleground then
        return false
    end
    return IsEnabled() and host ~= nil and Geometry.IsSupportedHost(host) and Geometry.GetWorldRect(host) ~= nil
end

local function Clamp(v, lo, hi)
    return math_max(lo, math_min(hi, v))
end

local function IsFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function WorldSize()
    local canvas = map and map:GetCanvas()
    return Safe.Width(canvas, 1002), Safe.Height(canvas, 668)
end

-- View pixels per world unit when the whole Azeroth world (1.0x) fits the viewport.
local function FitPx()
    local cw, ch = WorldSize()
    local vw = Safe.Width(container, cw)
    local vh = Safe.Height(container, ch)
    if cw <= 0 or ch <= 0 then
        return 1
    end
    return math_min(vw / cw, vh / ch)
end

-- Host canvas pixels per world unit.
local function HostK(host)
    local cw = WorldSize()
    local l, r = Geometry.GetWorldRect(host)
    if not (l and r and r > l and cw > 0) then
        return 1
    end
    return 1 / (r - l)
end

local function ZoomFor(host, scale)
    local fp = FitPx()
    if fp <= 0 then
        return 1
    end
    local z = scale * HostK(host) / fp
    return (IsFinite(z) and z > 0) and z or 1
end

local function ScaleFor(host, zoom)
    local k = HostK(host)
    if k <= 0 then
        return 1
    end
    local s = zoom * FitPx() / k
    return (IsFinite(s) and s > 0) and s or 1
end

local function ToWorld(host, x, y)
    local l, r, t, b = Geometry.GetWorldRect(host)
    if not (l and r and t and b) then
        return x, y
    end
    return l + x * (r - l), t + y * (b - t)
end

local function FromWorld(host, u, v)
    local l, r, t, b = Geometry.GetWorldRect(host)
    if not (l and r and t and b and r > l and b > t) then
        return u, v
    end
    return (u - l) / (r - l), (v - t) / (b - t)
end

local function PerPx(zoom)
    local cw, ch = WorldSize()
    local px = FitPx() * math_max(1e-4, zoom)
    if cw <= 0 or ch <= 0 or px <= 0 then
        return 0, 0
    end
    return 1 / (cw * px), 1 / (ch * px)
end

local function ViewNow()
    local host = Safe.Number(map and map:GetMapID())
    local x = container and container.GetCurrentScrollX and Safe.Number(container:GetCurrentScrollX())
    local y = container and container.GetCurrentScrollY and Safe.Number(container:GetCurrentScrollY())
    if not (x and y) then
        x = container and container.GetNormalizedHorizontalScroll and Safe.Number(container:GetNormalizedHorizontalScroll(), 0.5) or 0.5
        y = container and container.GetNormalizedVerticalScroll and Safe.Number(container:GetNormalizedVerticalScroll(), 0.5) or 0.5
    end
    if not (IsFinite(x) and IsFinite(y)) then
        x, y = 0.5, 0.5
    end
    local scale = Safe.Number(container and container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local u, v = ToWorld(host, x, y)
    local zoom = ZoomFor(host, scale)
    return u, v, zoom, host
end

local function ExtentRange(a0, a1, half, slack, t)
    local lo, hi = a0 + half, a1 - half
    local c = (a0 + a1) * 0.5
    local plainLo, plainHi = lo, hi
    if lo > hi then
        plainLo, plainHi = c, c
    end
    local fullLo, fullHi = math_min(lo, hi) - slack, math_max(lo, hi) + slack
    return plainLo + (fullLo - plainLo) * t, plainHi + (fullHi - plainHi) * t
end

-- World-wide scroll extents (allows smooth panning across Eastern Kingdoms <-> Kalimdor at any zoom).
local function ComputeExtents(self, host, scale)
    local left, right, top, bottom = Geometry.Reach()
    if not (left and right and top and bottom and scale and scale > 0) then
        return nil
    end
    local vw = Safe.Width(self, 1002)
    local vh = Safe.Height(self, 668)
    local hw = self:NormalizeHorizontalSize(vw * 0.5 / scale)
    local hh = self:NormalizeVerticalSize(vh * 0.5 / scale)
    local x0, y0 = FromWorld(host, left, top)
    local x1, y1 = FromWorld(host, right, bottom)
    if not (IsFinite(x0) and IsFinite(x1) and IsFinite(y0) and IsFinite(y1) and IsFinite(hw) and IsFinite(hh)) then
        return nil
    end
    local t = Clamp((ZoomFor(host, scale) - 1) / (CENTRE_UNTIL - 1), 0, 1)
    local minX, maxX = ExtentRange(x0, x1, hw, (x1 - x0) * EDGE_SLACK, t)
    local minY, maxY = ExtentRange(y0, y1, hh, (y1 - y0) * EDGE_SLACK, t)
    return minX, maxX, minY, maxY
end

local function WidenPaintedExtents(overrideScale)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local m, c = map, container
    if not m or not c or not c.NormalizeHorizontalSize then
        return
    end
    local host = Safe.Number(m:GetMapID())
    if not IsActiveHost(host) then
        return
    end
    local scale = overrideScale or Safe.Number(c.GetCanvasScale and c:GetCanvasScale(), 1) or 1
    local x0, x1, y0, y1 = ComputeExtents(c, host, scale)
    if x0 then
        c.scrollXExtentsMin = x0
        c.scrollXExtentsMax = x1
        c.scrollYExtentsMin = y0
        c.scrollYExtentsMax = y1
    end
end

-- Restore Blizzard's clean scroll extents when closing out of combat.
local function CleanScrollExtents()
    if not (container and container.CalculateScrollExtents) then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if securecallfunction then
        pcall(securecallfunction, container.CalculateScrollExtents, container)
    end
end

local function ApplyZoomLevels(self)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local m = map
    if not m or not self then
        return
    end
    local host = Safe.Number(m:GetMapID())
    if not IsActiveHost(host) then
        return
    end
    local fit = FitPx()
    if not (IsFinite(fit) and fit > 0) then
        return
    end
    local levels = {}
    local z = 1.0
    while z < MAX_ZOOM * STEP do
        local s = ScaleFor(host, math_min(z, MAX_ZOOM))
        if IsFinite(s) and s > 0 then
            levels[#levels + 1] = { scale = s, layerIndex = 1 }
        end
        z = z * STEP
    end
    if #levels > 0 then
        self.zoomLevels = levels
        self.baseScale = levels[1].scale
    end
end

-- Directly sets canvas scale and scroll out of combat without InstantPanAndZoom drift;
-- in combat, falls back to securecallfunction(InstantPanAndZoom) without writing container fields.
local function PanPainted(scale, nx, ny)
    if not (container and IsFinite(scale) and IsFinite(nx) and IsFinite(ny) and scale > 0) then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        if container.InstantPanAndZoom then
            if securecallfunction then
                pcall(securecallfunction, container.InstantPanAndZoom, container, scale, nx, ny, true)
            else
                pcall(container.InstantPanAndZoom, container, scale, nx, ny, true)
            end
        end
        return
    end
    local child = container.Child or (map and map.GetCanvas and map:GetCanvas())
    if not child then
        return
    end
    container.currentScale = scale
    container.targetScale = scale
    container.zoomTarget = scale
    child:SetScale(scale)
    if container.CalculateScrollExtents then
        container:CalculateScrollExtents()
    end
    WidenPaintedExtents(scale)
    local minX = Safe.Number(container.scrollXExtentsMin, nx) or nx
    local maxX = Safe.Number(container.scrollXExtentsMax, nx) or nx
    local minY = Safe.Number(container.scrollYExtentsMin, ny) or ny
    local maxY = Safe.Number(container.scrollYExtentsMax, ny) or ny
    if maxX < minX then
        minX, maxX = maxX, minX
    end
    if maxY < minY then
        minY, maxY = maxY, minY
    end
    nx = Clamp(nx, minX, maxX)
    ny = Clamp(ny, minY, maxY)
    container.targetScrollX = nx
    container.targetScrollY = ny
    container.currentScrollX = nx
    container.currentScrollY = ny
    if container.SetNormalizedHorizontalScroll then
        container:SetNormalizedHorizontalScroll(nx)
    end
    if container.SetNormalizedVerticalScroll then
        container:SetNormalizedVerticalScroll(ny)
    end
    if map and map.OnCanvasScaleChanged then
        SecureMapCall("OnCanvasScaleChanged")
    end
    if container.MarkAreaTriggersDirty then
        container:MarkAreaTriggersDirty()
    end
    if container.MarkViewRectDirty then
        container:MarkViewRectDirty()
    end
end

local function ShowWorld(u, v, zoom)
    local host = Safe.Number(map and map:GetMapID())
    if not host then
        return
    end
    local x, y = FromWorld(host, u, v)
    PanPainted(ScaleFor(host, zoom), x, y)
end

function WM.PanPainted(scale, nx, ny)
    PanPainted(scale, nx, ny)
end

local function Limits()
    local host = Safe.Number(map and map:GetMapID())
    local least = ScaleFor(host, 1.0)
    if not IsFinite(least) or least <= 0 then
        least = 1
    end
    return least, least * MAX_ZOOM
end

-- Whole current host map in the window (zone/continent canvas fit).
local function FitCurrentMapScale()
    local cw, ch = WorldSize()
    local vw = Safe.Width(container, cw)
    local vh = Safe.Height(container, ch)
    local fit = math_min(vw / math_max(1, cw), vh / math_max(1, ch))
    local minZoom = fit
    if container and container.GetScaleForMinZoom then
        minZoom = Safe.Number(container:GetScaleForMinZoom(), fit) or fit
    end
    if fit < minZoom then
        return minZoom
    end
    return fit
end

local function StopZoom(settled)
    anim.active = false
    driver:Hide()
    if settled and WM.Refresh then
        WM.Refresh()
    end
end

local function SyncWheelCatcher()
    if not wheelCatcher then
        return
    end
    local dungeonOpen = ns.Dungeon and ns.Dungeon.IsOpen and ns.Dungeon.IsOpen()
    if taken and map and map:IsVisible() and not dungeonOpen then
        local canvas = map.GetCanvas and map:GetCanvas()
        local level = (container and container:GetFrameLevel() or 1) + 80
        if canvas and canvas.GetFrameLevel then
            level = math_max(level, (canvas:GetFrameLevel() or 1) + 60)
        end
        wheelCatcher:SetFrameLevel(level)
        wheelCatcher:Show()
    else
        wheelCatcher:Hide()
    end
end

local function SetWheelMode(mode)
    if not (container and container.SetMouseWheelZoomMode and mode ~= nil) then
        return
    end
    if securecallfunction then
        pcall(securecallfunction, container.SetMouseWheelZoomMode, container, mode)
    else
        pcall(container.SetMouseWheelZoomMode, container, mode)
    end
end

local function CheckWheelMode()
    if not map or not container then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        SyncWheelCatcher()
        return
    end
    if container.SetMouseWheelZoomMode then
        local host = Safe.Number(map:GetMapID())
        local wantTake = IsActiveHost(host)
        local noneMode = _G.MAP_CANVAS_MOUSE_WHEEL_ZOOM_BEHAVIOR_NONE or 3
        if wantTake and not taken then
            savedWheelMode = container.mouseWheelZoomMode
            taken = true
            SetWheelMode(noneMode)
        elseif wantTake and container.mouseWheelZoomMode ~= noneMode then
            SetWheelMode(noneMode)
        elseif not wantTake and taken then
            if savedWheelMode ~= nil then
                SetWheelMode(savedWheelMode)
            end
            taken = false
            StopZoom()
        end
    end
    SyncWheelCatcher()
end

-- Cursor pixel offset from viewport center (y down).
local function CursorOffset()
    if not container then
        return 0, 0
    end
    local cx, cy = Safe.Cursor()
    local es = Safe.Number(container:GetEffectiveScale(), 1) or 1
    local left = Safe.Number(container:GetLeft())
    local top = Safe.Number(container:GetTop())
    local vw = Safe.Width(container, 0)
    local vh = Safe.Height(container, 0)
    if not (cx and cy and left and top and es > 0 and vw > 0 and vh > 0) then
        return 0, 0
    end
    return (cx / es) - (left + vw * 0.5), (top - vh * 0.5) - (cy / es)
end

local function ZoomStep(_, delta)
    delta = Safe.Number(delta)
    if not delta or delta == 0 then
        return
    end
    if not (taken and IsActiveHost(Safe.Number(map and map:GetMapID()))) then
        return
    end
    focusToken = focusToken + 1
    WM.questFocus = nil
    local u, v, zoom = ViewNow()
    local sx, sy = CursorOffset()
    local pu, pv = PerPx(zoom)
    local from = (anim.active and anim.target) or zoom
    if anim.active and ((delta < 0 and anim.target > zoom) or (delta > 0 and anim.target < zoom)) then
        from = zoom
    end
    local factor = (delta > 0) and (STEP ^ delta) or (STEP ^ delta)
    local target = Clamp(from * factor, 1.0, MAX_ZOOM)
    anim.active = true
    anim.u = u + sx * pu
    anim.v = v + sy * pv
    anim.sx = sx
    anim.sy = sy
    anim.target = target
    anim.down = false
    if math_abs(math_log(math_max(1e-4, target / math_max(1e-4, zoom)))) >= ZOOM_DONE then
        driver:Show()
    else
        local tpu, tpv = PerPx(target)
        ShowWorld(anim.u - sx * tpu, anim.v - sy * tpv, target)
        StopZoom(true)
    end
end

local function OnZoomUpdate(_, elapsed)
    if not (taken and anim.active) then
        return StopZoom()
    end
    local _, _, z = ViewNow()
    local zoom = math_exp(math_log(math_max(1e-4, z)) + (math_log(math_max(1e-4, anim.target)) - math_log(math_max(1e-4, z))) * (1 - math_exp(-(elapsed or 0) * ZOOM_RATE)))
    local done = math_abs(math_log(math_max(1e-4, anim.target) / math_max(1e-4, zoom))) < ZOOM_DONE
    if done then
        zoom = anim.target
    end
    local leftBtn = container and container.mouseButtonInfo and container.mouseButtonInfo.LeftButton
    local down = leftBtn and leftBtn.down or false
    if down and not anim.down then
        local u, v = ViewNow()
        local sx, sy = CursorOffset()
        local pu, pv = PerPx(z)
        anim.u = u + sx * pu
        anim.v = v + sy * pv
        anim.sx = sx
        anim.sy = sy
    elseif down then
        anim.sx, anim.sy = CursorOffset()
    end
    anim.down = down
    local pu, pv = PerPx(zoom)
    ShowWorld(anim.u - anim.sx * pu, anim.v - anim.sy * pv, zoom)
    if done then
        StopZoom(true)
    end
end

local function AtOpening()
    local curHost = Safe.Number(map and map:GetMapID())
    if not (opened and opened.map == curHost) then
        return false
    end
    local l, t, r, b = Geometry.View(map)
    local wx = SAME * (r - l)
    local wy = SAME * (b - t)
    return math_abs(l - opened.left) <= wx and math_abs(r - opened.right) <= wx
        and math_abs(t - opened.top) <= wy and math_abs(b - opened.bottom) <= wy
end

-- Blackrock Mountain sits across Searing Gorge and Burning Steppes.
-- A zone map clips the other side, including the Blackrock Depths approach.
local BLACKROCK = { minX = -8200, minY = -1800, maxX = -6700, maxY = -350 }

local function BlackrockRect(host)
    local l, r, t, b
    local corners = {
        { BLACKROCK.minX, BLACKROCK.minY },
        { BLACKROCK.minX, BLACKROCK.maxY },
        { BLACKROCK.maxX, BLACKROCK.minY },
        { BLACKROCK.maxX, BLACKROCK.maxY },
    }
    for i = 1, #corners do
        local u, v = Geometry.WorldCoordsToHost(0, corners[i][1], corners[i][2], host)
        if not (u and v) then
            return nil
        end
        l = (not l or u < l) and u or l
        r = (not r or u > r) and u or r
        t = (not t or v < t) and v or t
        b = (not b or v > b) and v or b
    end
    return l, r, t, b
end

local function ViewShowsBlackrock(host)
    local l, r, t, b = BlackrockRect(host)
    local vl, vt, vr, vb = Geometry.View(map)
    if not (l and vl) then
        return false
    end
    return r >= vl and l <= vr and b >= vt and t <= vb
end

local function ZoneClipsBlackrock(zone)
    local l, r, t, b = BlackrockRect(zone)
    if not l then
        return false
    end
    return l < 0.01 or t < 0.01 or r > 0.99 or b > 0.99
end

local function WantedHost()
    local host = Safe.Number(map and map:GetMapID())
    if not IsActiveHost(host) or AtOpening() then
        return nil
    end
    if Geometry.IsZoneHost(host) and ViewShowsBlackrock(host) and ZoneClipsBlackrock(host) then
        return 1415
    end
    local l, t, r, b = Geometry.ViewOnWorld(map)
    if not l then
        return nil
    end
    local mx, my = (l + r) / 2, (t + b) / 2
    local sideID = Geometry.Side(mx)
    if not sideID then
        return nil
    end
    local refHost = draggedFrom or host
    local fit = Geometry.Fit(sideID, l, t, r, b)
    if not fit then
        return nil
    end
    if fit < CONTINENT_OUT then
        return Geometry.WorldMapID()
    end
    if fit < CONTINENT_IN and refHost == Geometry.WorldMapID() then
        return refHost
    end
    local cu, cv = Geometry.Convert(Geometry.WorldMapID(), sideID, mx, my)
    local zone, city = Geometry.ZoneAt(sideID, cu, cv)
    if not zone and Geometry.IsZoneHost(refHost) then
        local rl, rr, rt, rb = Geometry.GetWorldRect(refHost)
        if rl and mx >= rl and mx <= rr and my >= rt and my <= rb then
            zone = refHost
        end
    end
    if city and IsActiveHost(city) then
        local cFit = Geometry.Fit(city, l, t, r, b)
        if cFit and (cFit >= ZONE_IN or (cFit >= ZONE_OUT and refHost == city)) then
            return city
        end
    end
    if zone and IsActiveHost(zone) then
        local zFit = Geometry.Fit(zone, l, t, r, b)
        if zFit and (zFit >= ZONE_IN or (zFit >= ZONE_OUT and Geometry.IsZoneHost(refHost))) then
            if ViewShowsBlackrock(host) and ZoneClipsBlackrock(zone) then
                return 1415
            end
            return zone
        end
    end
    return sideID
end

local function StepHost(toID)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if not map or not container then
        return
    end
    local fromID = Safe.Number(map:GetMapID())
    if not fromID or not toID or fromID == toID then
        return
    end
    local u, v, zoom = ViewNow()
    if not (IsFinite(u) and IsFinite(v) and IsFinite(zoom) and zoom > 0) then
        return
    end
    if WM.SetHeld then
        WM.SetHeld(true)
    end
    securecallfunction(map.SetMapID, map, toID)
    if Safe.Number(map:GetMapID()) == toID then
        ShowWorld(u, v, zoom)
        scaleSnap = Safe.Number(container:GetCanvasScale(), 1) or 1
        scrollXSnap = Safe.Number(container:GetHorizontalScroll(), 0) or 0
        scrollYSnap = Safe.Number(container:GetVerticalScroll(), 0) or 0
        stillFor = 0
        pending = false
    end
    if WM.SetHeld then
        WM.SetHeld(false)
    end
    shownHost = Safe.Number(map:GetMapID())
    if WM.RefreshMapIcons then
        WM.RefreshMapIcons()
    end
end

local handoverAcc = 0

local function IsSettled()
    if anim.active or driver:IsShown() then
        return false
    end
    local leftBtn = container and container.mouseButtonInfo and container.mouseButtonInfo.LeftButton
    if (leftBtn and leftBtn.down) or (IsMouseButtonDown and IsMouseButtonDown()) then
        return false
    end
    local cs = container.currentScale
    local ts = container.targetScale
    if cs ~= nil and ts ~= nil and cs ~= ts then
        return false
    end
    local cx = container.currentScrollX
    local tx = container.targetScrollX
    if cx ~= nil and tx ~= nil and cx ~= tx then
        return false
    end
    local cy = container.currentScrollY
    local ty = container.targetScrollY
    if cy ~= nil and ty ~= nil and cy ~= ty then
        return false
    end
    return true
end

local function OnHandoverUpdate(_, elapsed)
    if not map or not container or not map:IsVisible() then
        return
    end
    handoverAcc = handoverAcc + (elapsed or 0)
    if handoverAcc < 0.08 then
        return
    end
    local dt = handoverAcc
    handoverAcc = 0
    local newScale = Safe.Number(container:GetCanvasScale(), 1) or 1
    local sx = Safe.Number(container:GetHorizontalScroll(), 0) or 0
    local sy = Safe.Number(container:GetVerticalScroll(), 0) or 0
    if newScale ~= scaleSnap or sx ~= scrollXSnap or sy ~= scrollYSnap then
        scaleSnap, scrollXSnap, scrollYSnap, stillFor, pending = newScale, sx, sy, 0, true
        return
    end
    if not IsSettled() then
        stillFor = 0
        return
    end
    stillFor = stillFor + dt
    if not pending or stillFor < STILL or (InCombatLockdown and InCombatLockdown()) then
        return
    end
    pending = false
    local toID = WantedHost()
    draggedFrom = nil
    if toID and toID ~= Safe.Number(map:GetMapID()) then
        StepHost(toID)
    end
end

local function ParentHostFor(host)
    if Geometry.IsZoneHost(host) then
        local contIdx = Geometry.ContinentIndexForHost(host)
        local contMap = contIdx and Geometry.ContinentMapIDFor(contIdx)
        local l, t, r, b = Geometry.ViewOnWorld(map)
        if contMap and l then
            local fit = Geometry.Fit(contMap, l, t, r, b)
            if fit and fit > 1 then
                return contMap
            end
        end
    end
    return Geometry.WorldMapID()
end

dragWatch:SetScript("OnHide", function(self)
    self._lastCX = nil
    self._lastCY = nil
end)

dragWatch:SetScript("OnUpdate", function(self)
    if not map or not container then
        return self:Hide()
    end
    local leftBtn = container.mouseButtonInfo and container.mouseButtonInfo.LeftButton
    if not (leftBtn and leftBtn.down) or (InCombatLockdown and InCombatLockdown()) then
        return self:Hide()
    end
    if driver:IsShown() then
        return
    end
    if container.WouldCursorPositionBeClick and container.GetCursorPosition then
        if container:WouldCursorPositionBeClick("LeftButton", container:GetCursorPosition()) then
            return
        end
    end
    local cx, cy = Safe.Cursor()
    local canPan = container.CanPan and container:CanPan()
    if canPan then
        local lastX, lastY = self._lastCX, self._lastCY
        self._lastCX, self._lastCY = cx, cy
        if not (cx and cy and lastX and lastY) then
            return
        end
        local dx, dy = cx - lastX, cy - lastY
        local nx = container.GetNormalizedHorizontalScroll and Safe.Number(container:GetNormalizedHorizontalScroll())
        local ny = container.GetNormalizedVerticalScroll and Safe.Number(container:GetNormalizedVerticalScroll())
        local minX = Safe.Number(container.scrollXExtentsMin)
        local maxX = Safe.Number(container.scrollXExtentsMax)
        local minY = Safe.Number(container.scrollYExtentsMin)
        local maxY = Safe.Number(container.scrollYExtentsMax)
        local hitEdge = false
        if nx and minX and maxX then
            if (dx > 2 and nx <= minX + 0.008) or (dx < -2 and nx >= maxX - 0.008) then
                hitEdge = true
            end
        end
        if not hitEdge and ny and minY and maxY then
            if (dy < -2 and ny <= minY + 0.008) or (dy > 2 and ny >= maxY - 0.008) then
                hitEdge = true
            end
        end
        if not hitEdge then
            return
        end
    end
    local host = Safe.Number(map:GetMapID())
    local toID = ParentHostFor(host)
    if not toID or toID == host then
        return self:Hide()
    end
    draggedFrom = draggedFrom or host
    StepHost(toID)
    self._lastCX, self._lastCY = cx, cy
    if toID == Geometry.WorldMapID() or Safe.Number(map:GetMapID()) ~= toID then
        self:Hide()
    end
end)

local function Attach()
    if map or not WorldMapFrame or not WorldMapFrame.GetCanvasContainer then
        return
    end
    map = WorldMapFrame
    if not map then
        return
    end
    container = map:GetCanvasContainer()
    if not container or not container.CalculateScrollExtentsAtScale or not container.InstantPanAndZoom then
        map, container = nil, nil
        return
    end
    -- Shadow the file-scope frame so Attach and its callbacks keep a non-nil map.
    local map = map
    if not map then
        return
    end

    -- Post-hook CreateZoomLevels & CalculateScrollExtents out of combat so panning
    -- works from the first pixel on any zone map and across EK <-> Kalimdor at any zoom.
    if container.CreateZoomLevels then
        hooksecurefunc(container, "CreateZoomLevels", ApplyZoomLevels)
    end
    if container.CalculateScrollExtents then
        hooksecurefunc(container, "CalculateScrollExtents", function(self)
            if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
                return
            end
            local host = Safe.Number(map and map:GetMapID())
            if not IsActiveHost(host) then
                return
            end
            local scale = Safe.Number(self.GetCanvasScale and self:GetCanvasScale(), 1) or 1
            local x0, x1, y0, y1 = ComputeExtents(self, host, scale)
            if x0 then
                self.scrollXExtentsMin = x0
                self.scrollXExtentsMax = x1
                self.scrollYExtentsMin = y0
                self.scrollYExtentsMax = y1
            end
        end)
    end
    ApplyZoomLevels(container)

    if not WM._extentWatch then
        WM._extentWatch = CreateFrame("Frame")
        WM._extentWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
        WM._extentWatch:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        WM._extentWatch:SetScript("OnEvent", function()
            if WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap() and WM.RestoreMapCoordCVars then
                WM.RestoreMapCoordCVars()
            end
        end)
    end

    driver:SetScript("OnUpdate", OnZoomUpdate)
    watcher:SetParent(map)
    watcher:SetScript("OnUpdate", OnHandoverUpdate)
    watcher:Show()

    local userPanned = false
    -- The scroll container runs its mouse scripts from XML. hooksecurefunc on
    -- those methods does not see the wheel, and HookScript taints the container.
    -- A click-through frame of our own receives the wheel without touching it.
    wheelCatcher = CreateFrame("Frame", nil, container)
    wheelCatcher:SetAllPoints(container)
    local catcherLevel = (container:GetFrameLevel() or 1) + 80
    local canvas = map.GetCanvas and map:GetCanvas()
    if canvas and canvas.GetFrameLevel then
        catcherLevel = math_max(catcherLevel, (canvas:GetFrameLevel() or 1) + 60)
    end
    wheelCatcher:SetFrameLevel(catcherLevel)
    wheelCatcher:EnableMouse(true)
    wheelCatcher:EnableMouseWheel(true)
    if wheelCatcher.SetMouseClickEnabled then
        wheelCatcher:SetMouseClickEnabled(false)
    else
        wheelCatcher:EnableMouse(false)
        wheelCatcher:EnableMouseWheel(true)
    end
    if wheelCatcher.SetMouseMotionEnabled then
        wheelCatcher:SetMouseMotionEnabled(false)
    end
    if wheelCatcher.SetPropagateMouseClicks then
        pcall(wheelCatcher.SetPropagateMouseClicks, wheelCatcher, true)
    end
    if wheelCatcher.SetPropagateMouseMotion then
        pcall(wheelCatcher.SetPropagateMouseMotion, wheelCatcher, true)
    end
    wheelCatcher:SetScript("OnMouseWheel", function(_, delta)
        userPanned = true
        ZoomStep(wheelCatcher, delta)
    end)
    wheelCatcher:Hide()
    local pinDownX, pinDownY
    local function CursorMapPoint()
        local x, y
        if container.GetNormalizedCursorPosition then
            x, y = container:GetNormalizedCursorPosition()
            x, y = Safe.Number(x), Safe.Number(y)
        end
        if not (x and y) then
            local canvas = map.GetCanvas and map:GetCanvas()
            local cx, cy = Safe.Cursor()
            if canvas and cx and cy and canvas.GetLeft and canvas.GetTop and canvas.GetWidth and canvas.GetHeight then
                local scale = Safe.Number(canvas:GetEffectiveScale(), 1) or 1
                local left = Safe.Number(canvas:GetLeft())
                local top = Safe.Number(canvas:GetTop())
                local width = Safe.Number(canvas:GetWidth())
                local height = Safe.Number(canvas:GetHeight())
                if left and top and width and height and width > 0 and height > 0 and scale > 0 then
                    x = ((cx / scale) - left) / width
                    y = (top - (cy / scale)) / height
                end
            end
        end
        local mapID = Safe.Number(map:GetMapID())
        if mapID and x and y and (x < 0 or x > 1 or y < 0 or y > 1) then
            local cont = Geometry.ContinentIndexForHost(mapID)
            local contMap = cont and Geometry.ContinentMapIDFor(cont)
            if contMap and contMap ~= mapID then
                local cx, cy = Geometry.Convert(mapID, contMap, x, y)
                if cx and cy and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
                    mapID, x, y = contMap, cx, cy
                end
            end
            if x < 0 or x > 1 or y < 0 or y > 1 then
                local wx, wy = Geometry.Convert(mapID, Geometry.WorldMapID(), x, y)
                if wx and wy and wx >= 0 and wx <= 1 and wy >= 0 and wy <= 1 then
                    mapID, x, y = Geometry.WorldMapID(), wx, wy
                end
            end
        end
        if mapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            return mapID, x, y
        end
        return nil
    end
    local function StartNavigate()
        if not (ns.GPS and ns.GPS.SetWaypoint) then
            return
        end
        local upX, upY = Safe.Cursor()
        if pinDownX and upX then
            local dx, dy = upX - pinDownX, upY - pinDownY
            if (dx * dx + dy * dy) > 36 then
                return
            end
        end
        local mapID, x, y = CursorMapPoint()
        if mapID then
            ns.GPS.SetWaypoint(mapID, x, y, "Map pin")
        end
    end
    local leftWasDown = false
    local mapPress = false
    -- Parented to map so OnUpdate never runs while WorldMapFrame is closed.
    local inputWatch = CreateFrame("Frame", nil, map)
    inputWatch:SetScript("OnUpdate", function()
        if not (map and container and map:IsVisible()) then
            leftWasDown = false
            mapPress = false
            if wheelCatcher then
                wheelCatcher:Hide()
            end
            return
        end
        SyncWheelCatcher()
        local dungeonOpen = ns.Dungeon and ns.Dungeon.IsOpen and ns.Dungeon.IsOpen()
        local down = IsMouseButtonDown and IsMouseButtonDown("LeftButton")
        if down and not leftWasDown then
            local over = false
            if not dungeonOpen and container.IsMouseOver then
                local ok, hit = pcall(container.IsMouseOver, container)
                over = ok and Safe.Flag(hit)
            end
            if over then
                mapPress = true
                userPanned = true
                focusToken = focusToken + 1
                WM.questFocus = nil
                pinDownX, pinDownY = Safe.Cursor()
                StopZoom()
                -- Do not switch hosts mid-drag via dragWatch: CreateZoomLevels +
                -- CalculateScrollExtents already allow smooth world-wide panning
                -- at the current zoom, and OnHandoverUpdate switches host after release.
                dragWatch:Hide()
            end
        elseif (not down) and leftWasDown then
            if mapPress then
                if IsControlKeyDown and IsControlKeyDown() then
                    StartNavigate()
                end
                if WM.RefreshMapIcons then
                    WM.RefreshMapIcons()
                end
            end
            mapPress = false
            pinDownX, pinDownY = nil, nil
        end
        leftWasDown = down and true or false
    end)
    inputWatch:Show()

    hooksecurefunc(container, "ResetZoom", function()
        if WM.held then
            return
        end
        StopZoom()
        draggedFrom = nil
        local host = Safe.Number(map:GetMapID())
        -- ApplyZoomLevels sets zoomLevels[1] to whole-world (zoom 1) so zooming out
        -- and cross-continent panning work freely; re-frame the active host map here.
        if host and IsActiveHost(host) and map:IsShown() then
            local scale = FitCurrentMapScale()
            if IsFinite(scale) and scale > 0 then
                PanPainted(scale, 0.5, 0.5)
                scaleSnap = Safe.Number(container:GetCanvasScale(), scale) or scale
                scrollXSnap = Safe.Number(container:GetHorizontalScroll(), 0) or 0
                scrollYSnap = Safe.Number(container:GetVerticalScroll(), 0) or 0
                stillFor = 0
                pending = false
            end
        end
        local l, t, r, b = Geometry.View(map)
        opened = { map = host, left = l, top = t, right = r, bottom = b }
        -- ResetZoom runs inside map open, before the read emote. Changing the
        -- wheel mode here writes the scroll container on that same open.
        if C_Timer and C_Timer.After then
            C_Timer.After(0, CheckWheelMode)
        else
            CheckWheelMode()
        end
    end)

    hooksecurefunc(map, "OnMapChanged", function()
        local host = Safe.Number(map:GetMapID())
        CheckWheelMode()
        if host ~= shownHost then
            StopZoom()
            shownHost = host
        end
    end)

    ns.AfterWorldMapHide(function()
        focusToken = focusToken + 1
        StopZoom()
        dragWatch:Hide()
        watcher:Hide()
        if grip then
            grip:SetScript("OnUpdate", nil)
        end
        resizeState.drag = nil
        CleanScrollExtents()
    end)

    -- Bottom-right WorldMapFrame scale resize grip (persisted in XiusMapsDB.world.scale)
    local SCALE_MIN, SCALE_MAX = 0.65, 1.50
    local function KeptScale()
        local db = ns.GetDB()
        local s = db.world and Safe.Number(db.world.scale)
        if not s or not IsFinite(s) then
            return 1.0
        end
        return Clamp(s, SCALE_MIN, SCALE_MAX)
    end

    local function ApplyKeptScale()
        if not map then
            return false
        end
        if InCombatLockdown and InCombatLockdown() then
            resizeState.waiting = true
            return false
        end
        local maximized = map.IsMaximized and map:IsMaximized()
        local target = maximized and 1.0 or KeptScale()
        local cur = Safe.Number(map.GetScale and map:GetScale(), 1.0) or 1.0
        if math_abs(cur - target) < 0.002 then
            return false
        end
        resizeState.ours = true
        if securecallfunction then
            pcall(securecallfunction, map.SetScale, map, target)
        else
            pcall(map.SetScale, map, target)
        end
        resizeState.ours = false
        return true
    end

    local function LogWidth()
        local log = map.QuestLog
        if log and log:IsShown() and not (map.IsMaximized and map:IsMaximized()) then
            return Safe.Number(map.questLogWidth, 0) or 0
        end
        return 0
    end

    local function FitWindow(w, h, logW)
        local eff = Safe.Number(map:GetEffectiveScale(), 1) or 1
        local uiEff = Safe.Number(UIParent and UIParent:GetEffectiveScale(), 1) or 1
        local ratio = uiEff / math_max(0.01, eff)
        local sR = Safe.Number(UIParent and UIParent:GetRight(), 1600) or 1600
        local sT = Safe.Number(UIParent and UIParent:GetTop(), 900) or 900
        local sB = Safe.Number(UIParent and UIParent:GetBottom(), 0) or 0
        local mL = Safe.Number(map:GetLeft(), 16) or 16
        local mT = Safe.Number(map:GetTop(), sT * ratio) or (sT * ratio)
        local maxW = (sR * ratio - mL) - logW
        local maxH = math_min(mT - sB * ratio, (sT - sB - 140) * ratio)
        w = Clamp(w, 500, math_max(500, maxW))
        h = Clamp(h, 380, math_max(380, maxH))
        return math.floor(w + 0.5), math.floor(h + 0.5)
    end

    local function ApplyKeptSize(logW)
        local db = ns.GetDB()
        local sz = db.world and db.world.window
        if type(sz) ~= "table" or (map.IsMaximized and map:IsMaximized()) then
            return false
        end
        local w, h = FitWindow(Safe.Number(sz[1], 700) or 700, Safe.Number(sz[2], 460) or 460, logW)
        if math_abs((Safe.Width(map, w) - logW) - w) < 0.5 and math_abs(Safe.Height(map, h) - h) < 0.5 then
            return false
        end
        if InCombatLockdown and InCombatLockdown() then
            resizeState.waiting = true
            return false
        end
        resizeState.ours = true
        securecallfunction(map.SetSize, map, w + logW, h)
        resizeState.ours = false
        return true
    end

    local function LayoutAfterResize(prevScale, prevX, prevY)
        if WM.SetHeld then
            WM.SetHeld(true)
        end
        if map.OnFrameSizeChanged then
            securecallfunction(map.OnFrameSizeChanged, map)
        end
        if map:IsShown() then
            local least = Limits()
            PanPainted(math_max(least, prevScale or least), prevX or 0.5, prevY or 0.5)
        end
        if WM.SetHeld then
            WM.SetHeld(false)
        end
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end

    if not resizeState.savedDefaultW then
        resizeState.savedDefaultW = Safe.Number(map.minimizedWidth, Safe.Width(map, 702)) or 702
        resizeState.savedDefaultH = Safe.Height(map, 534)
    end

    -- Parent directly to WorldMapFrame on DIALOG strata above BorderFrame,
    -- ScrollContainer, and the custom Quests / Shops / Trainers side panel.
    grip = CreateFrame("Button", "XiusMapsWorldResizeGrip", map)
    grip:SetSize(22, 22)
    grip:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", -2, 2)
    if grip.SetFrameStrata then
        grip:SetFrameStrata("DIALOG")
    end
    grip:SetFrameLevel(math_max(90, (Safe.Number(map:GetFrameLevel(), 1) or 1) + 90))
    grip:EnableMouse(true)
    grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

    local function TintGrip()
        if not grip then
            return
        end
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        local classic = lib and lib.IsClassicTheme and lib:IsClassicTheme()
        local r, g, b = 0.86, 0.76, 0.45
        if not classic then
            r, g, b = 0.85, 0.85, 0.90
        end
        local nt = grip.GetNormalTexture and grip:GetNormalTexture()
        if nt and nt.SetVertexColor then
            nt:SetVertexColor(r, g, b, 0.95)
        end
        local pt = grip.GetPushedTexture and grip:GetPushedTexture()
        if pt and pt.SetVertexColor then
            pt:SetVertexColor(1, 0.85, 0.25, 1)
        end
    end
    TintGrip()
    local themeLib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if themeLib and themeLib.RegisterThemeCallback then
        themeLib:RegisterThemeCallback("XiusMapsWorldResizeGrip", TintGrip)
    end

    local function FinishScaleDrag()
        local d = resizeState.drag
        grip:SetScript("OnUpdate", nil)
        resizeState.drag = nil
        if d and d.moved and not (InCombatLockdown and InCombatLockdown()) then
            if WM.RefreshPaintedSea then
                WM.RefreshPaintedSea()
            end
            if WM.RefreshMapIcons then
                WM.RefreshMapIcons()
            end
        end
    end

    local function OnResizeTick()
        local d = resizeState.drag
        if not d or not (IsMouseButtonDown and IsMouseButtonDown("LeftButton")) or (InCombatLockdown and InCombatLockdown()) or (map.IsMaximized and map:IsMaximized()) then
            FinishScaleDrag()
            return
        end
        local cx, cy = Safe.Cursor()
        if not (cx and cy) then
            return
        end
        local uiEff = Safe.Number(UIParent and UIParent:GetEffectiveScale(), 1) or 1
        local dx = (cx - d.cx) / math_max(0.01, uiEff)
        local dy = (d.cy - cy) / math_max(0.01, uiEff)
        local rx = (d.startW + dx) / math_max(1, d.baseW)
        local ry = (d.startH + dy) / math_max(1, d.baseH)
        local newScale = Clamp(math_max(rx, ry), SCALE_MIN, SCALE_MAX)
        if math_abs(newScale - (d.lastScale or d.startScale)) < 0.002 then
            return
        end
        d.lastScale = newScale
        d.moved = true
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.scale = newScale
        ApplyKeptScale()
        if d.screenLeft and d.screenTop then
            local eff = Safe.Number(map:GetEffectiveScale(), 1) or 1
            if eff > 0 then
                local newLeft = d.screenLeft / eff
                local newTop = d.screenTop / eff
                SecureMapCall("ClearAllPoints")
                SecureMapCall("SetPoint", "TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, newTop)
                db.world.pos = { "TOPLEFT", "BOTTOMLEFT", newLeft, newTop }
            end
        end
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
    end

    grip:SetScript("OnMouseDown", function(_, button)
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if map.IsMaximized and map:IsMaximized() then
            return
        end
        if button == "RightButton" then
            local db = ns.GetDB()
            db.world = db.world or {}
            db.world.scale = 1.0
            ApplyKeptScale()
            if WM.RefreshPaintedSea then
                WM.RefreshPaintedSea()
            end
            if WM.RefreshMapIcons then
                WM.RefreshMapIcons()
            end
            return
        end
        if button ~= "LeftButton" then
            return
        end
        local cx, cy = Safe.Cursor()
        local curScale = Safe.Number(map.GetScale and map:GetScale(), 1.0) or 1.0
        local uiEff = Safe.Number(UIParent and UIParent:GetEffectiveScale(), 1) or 1
        local eff = Safe.Number(map:GetEffectiveScale(), 1) or 1
        local baseW = Safe.Width(map, 900)
        local baseH = Safe.Height(map, 620)
        local left = Safe.Number(map.GetLeft and map:GetLeft())
        local top = Safe.Number(map.GetTop and map:GetTop())
        resizeState.drag = {
            cx = cx or 0,
            cy = cy or 0,
            startScale = curScale,
            lastScale = curScale,
            baseW = baseW * (eff / math_max(0.01, uiEff)) / math_max(0.01, curScale),
            baseH = baseH * (eff / math_max(0.01, uiEff)) / math_max(0.01, curScale),
            startW = baseW * (eff / math_max(0.01, uiEff)),
            startH = baseH * (eff / math_max(0.01, uiEff)),
            screenLeft = left and (left * eff) or nil,
            screenTop = top and (top * eff) or nil,
            moved = false,
        }
        grip:SetScript("OnUpdate", OnResizeTick)
    end)
    grip:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            FinishScaleDrag()
        end
    end)
    grip:SetScript("OnHide", function()
        grip:SetScript("OnUpdate", nil)
        resizeState.drag = nil
    end)
    grip:SetScript("OnDoubleClick", function(_, button)
        if button == "LeftButton" and WM.ResetWindowSize then
            WM.ResetWindowSize()
        end
    end)
    grip:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText("Resize World Map", 1, 0.82, 0)
            GameTooltip:AddLine("Drag to resize map\nRight-click to reset scale", 0.85, 0.85, 0.85)
            GameTooltip:Show()
        end
    end)
    grip:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)

    local moveDrag
    local moveState
    local panelPosHooked = false

    local function UpdateGripVisibility()
        local maxd = map.IsMaximized and map:IsMaximized()
        if grip then
            grip:SetShown(not maxd)
            if not maxd and grip.SetFrameStrata then
                grip:SetFrameStrata("DIALOG")
                grip:SetFrameLevel(math_max(90, (Safe.Number(map:GetFrameLevel(), 1) or 1) + 90))
            end
        end
        if moveDrag then
            moveDrag:SetShown(not maxd)
        end
    end
    if map.SynchronizeDisplayState and hooksecurefunc then
        hooksecurefunc(map, "SynchronizeDisplayState", function()
            ApplyKeptScale()
            UpdateGripVisibility()
            if WM.RestoreWorldPos then
                WM.RestoreWorldPos()
            end
        end)
    end
    WM.ApplyPendingScale = function()
        if resizeState.waiting and not (InCombatLockdown and InCombatLockdown()) then
            if not MapIsShown() then
                return
            end
            resizeState.waiting = false
            ApplyKeptScale()
            UpdateGripVisibility()
            if WM.RestoreWorldPos then
                WM.RestoreWorldPos()
            end
        end
    end
    hooksecurefunc(map, "SetSize", function(_, width)
        -- Combat entry resizes UI panels even while the world map is closed.
        -- Touching the map here taints the next pin acquire, and Blizzard
        -- then blocks Button:SetPassThroughButtons.
        if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
            resizeState.waiting = true
            return
        end
        if not resizeState.ours then
            local lw = math_max(0, (Safe.Number(width, 0) or 0) - (Safe.Number(map.minimizedWidth, 702) or 702))
            ApplyKeptSize(lw)
        end
        UpdateGripVisibility()
    end)
    hooksecurefunc(map, "SetWidth", function(_, width)
        if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
            resizeState.waiting = true
            return
        end
        if not resizeState.ours then
            local lw = math_max(0, (Safe.Number(width, 0) or 0) - (Safe.Number(map.minimizedWidth, 702) or 702))
            ApplyKeptSize(lw)
        end
        UpdateGripVisibility()
    end)
    local function PlayerMapID()
        if not (C_Map and C_Map.GetBestMapForUnit) then
            return nil
        end
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        return ok and Safe.Number(mapID) or nil
    end

    local function InKnownCave(mapID)
        return mapID and type(ns.CaveData) == "table" and ns.CaveData[mapID] ~= nil
    end

    local function DisplayMapForPlayer()
        if MapUtil and type(MapUtil.GetDisplayableMapForPlayer) == "function" then
            local ok, mapID = pcall(MapUtil.GetDisplayableMapForPlayer)
            mapID = ok and Safe.Number(mapID) or nil
            if mapID then
                return mapID
            end
        end
        return PlayerMapID()
    end

    local function OutdoorFocusMap(mapID)
        local guard = 0
        while mapID and guard < 8 do
            guard = guard + 1
            if InKnownCave(mapID) then
                local ok, info = pcall(C_Map.GetMapInfo, mapID)
                mapID = ok and type(info) == "table" and not Safe.IsSecret(info) and Safe.Number(info.parentMapID) or nil
            elseif Geometry.IsZoneHost(mapID) and Geometry.GetWorldRect(mapID) then
                return mapID
            else
                return nil
            end
        end
        return nil
    end

    local function RememberOpeningView()
        local l, t, r, b = Geometry.View(map)
        opened = { map = Safe.Number(map:GetMapID()), left = l, top = t, right = r, bottom = b }
        scaleSnap = Safe.Number(container:GetCanvasScale(), 1) or 1
        scrollXSnap = Safe.Number(container:GetHorizontalScroll(), 0) or 0
        scrollYSnap = Safe.Number(container:GetVerticalScroll(), 0) or 0
        pending = false
        stillFor = 0
        draggedFrom = nil
    end

    -- Opening the map returns to the player's zone and fits the whole zone in view.
    local function OpenOnPlayerZone()
        if not map or not map:IsShown() or not map.SetMapID or not container then
            return
        end
        local inCombat = InCombatLockdown and InCombatLockdown()
        local dungeonID = ns.Dungeon and ns.Dungeon.PlayerInstanceID and ns.Dungeon.PlayerInstanceID()
        if dungeonID then
            return
        end
        local battleground = WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap()
        if battleground then
            if not inCombat and Safe.Number(map:GetMapID()) ~= battleground then
                securecallfunction(map.SetMapID, map, battleground)
            end
            if Safe.Number(map:GetMapID()) == battleground then
                local scale = FitCurrentMapScale()
                if container.InstantPanAndZoom then
                    securecallfunction(container.InstantPanAndZoom, container, scale, 0.5, 0.5, true)
                elseif map.ResetZoom then
                    securecallfunction(map.ResetZoom, map)
                elseif container.ResetZoom then
                    securecallfunction(container.ResetZoom, container)
                end
                RememberOpeningView()
                CheckWheelMode()
            end
            if WM.Refresh then
                WM.Refresh()
            end
            return
        end
        if WM.questFocus then
            return
        end
        local target = OutdoorFocusMap(DisplayMapForPlayer())
        if not target then
            return
        end
        StopZoom()
        if WM.SetHeld then
            WM.SetHeld(true)
        end
        if not inCombat and Safe.Number(map:GetMapID()) ~= target then
            securecallfunction(map.SetMapID, map, target)
        end
        if Safe.Number(map:GetMapID()) == target then
            local scale = FitCurrentMapScale()
            if container.InstantPanAndZoom then
                PanPainted(scale, 0.5, 0.5)
            elseif map.ResetZoom then
                securecallfunction(map.ResetZoom, map)
            elseif container.ResetZoom then
                securecallfunction(container.ResetZoom, container)
            end
            RememberOpeningView()
        end
        CheckWheelMode()
        if WM.SetHeld then
            WM.SetHeld(false, true)
        elseif WM.Refresh then
            WM.Refresh()
        end
    end

    WM.FocusPlayerZone = function()
        WM.questFocus = nil
        OpenOnPlayerZone()
    end

    local function ModerateWindowSize()
        return 900, 620
    end

    local function ApplyWorldWindow()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local db = ns.GetDB()
        db.world = db.world or {}
        if not db.world._mapSizeV2 then
            local sz = db.world.window
            local w = type(sz) == "table" and Safe.Number(sz[1]) or nil
            local h = type(sz) == "table" and Safe.Number(sz[2]) or nil
            -- The last default filled most of the screen. Keep a size the player chose.
            if not w or not h or w > 1040 or h > 740 then
                db.world.window = { ModerateWindowSize() }
            end
            db.world._mapSizeV2 = true
            db.world._largeMapV1 = nil
        end
        ApplyKeptSize(LogWidth())
    end

    local function MapMaximized()
        return map.IsMaximized and map:IsMaximized()
    end

    local function MapCorner()
        local okL, left = pcall(map.GetLeft, map)
        local okT, top = pcall(map.GetTop, map)
        return Safe.Number(okL and left), Safe.Number(okT and top)
    end

    local restoringPos = false
    local titleMenu

    local function IsMapLocked()
        local db = ns.GetDB()
        if db.world and db.world.locked ~= nil then
            return db.world.locked == true
        end
        return true
    end

    local function SetMapLocked(locked)
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.locked = locked and true or false
    end

    local function SaveWorldPos()
        local db = ns.GetDB()
        db.world = db.world or {}
        if map and map.GetPoint then
            local ok, point, _, relPoint, x, y = pcall(map.GetPoint, map, 1)
            x = ok and Safe.Number(x) or nil
            y = ok and Safe.Number(y) or nil
            if ok and type(point) == "string" and x and y then
                db.world.pos = { point, (type(relPoint) == "string" and relPoint) or point, x, y }
                return
            end
        end
        local left, top = MapCorner()
        if left and top then
            db.world.pos = { "TOPLEFT", "BOTTOMLEFT", left, top }
        end
    end

    local function RestoreWorldPos()
        if restoringPos or moveState or MapMaximized() then
            return
        end
        local db = ns.GetDB()
        local pos = db.world and db.world.pos
        if type(pos) ~= "table" or not pos[3] or not pos[4] then
            return
        end
        if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
            resizeState.waiting = true
            return
        end
        local x = Safe.Number(pos[3])
        local y = Safe.Number(pos[4])
        if not (x and y) then
            return
        end
        local wantPt = (pos[1] == "TOPLEFT" and (pos[2] == "BOTTOMLEFT" or pos[2] == nil)) and "TOPLEFT" or (pos[1] or "TOPLEFT")
        local wantRel = (pos[1] == "TOPLEFT" and (pos[2] == "BOTTOMLEFT" or pos[2] == nil)) and "BOTTOMLEFT" or (pos[2] or pos[1] or "TOPLEFT")
        if map and map.GetPoint then
            local okP, curPt, curRelFrame, curRelPt, curX, curY = pcall(map.GetPoint, map, 1)
            if okP then
                local sPt = Safe.String(curPt)
                local sRelPt = Safe.String(curRelPt)
                local sX = Safe.Number(curX)
                local sY = Safe.Number(curY)
                if sPt == wantPt and sRelPt == wantRel
                    and curRelFrame ~= nil and not Safe.IsSecret(curRelFrame) and curRelFrame == UIParent
                    and sX and sY and math_abs(sX - x) < 0.5 and math_abs(sY - y) < 0.5 then
                    return
                end
            end
        end
        restoringPos = true
        SecureMapCall("SetMovable", true)
        SecureMapCall("SetClampedToScreen", true)
        if map.SetUserPlaced then
            SecureMapCall("SetUserPlaced", true)
        end
        SecureMapCall("ClearAllPoints")
        SecureMapCall("SetPoint", wantPt, UIParent, wantRel, x, y)
        restoringPos = false
    end
    WM.RestoreWorldPos = RestoreWorldPos

    local function HideTitleMenu()
        if titleMenu then
            titleMenu:Hide()
        end
    end

    local function ResetWorldPosition()
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.pos = nil
        if InCombatLockdown and InCombatLockdown() or MapMaximized() then
            return
        end
        restoringPos = true
        SecureMapCall("ClearAllPoints")
        SecureMapCall("SetPoint", "CENTER", UIParent, "CENTER", 0, 0)
        restoringPos = false
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end

    local function ResetWorldScale()
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.scale = 1.0
        ApplyKeptScale()
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end

    local function ShowTitleMenu()
        if not titleMenu then
            local tpl = BackdropTemplateMixin and "BackdropTemplate" or nil
            local m = CreateFrame("Frame", "XiusMapsWorldTitleMenu", UIParent, tpl)
            m:SetSize(138, 76)
            m:SetFrameStrata("TOOLTIP")
            m:SetFrameLevel(120)
            m:SetClampedToScreen(true)
            m:EnableMouse(true)
            local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
            if lib and lib.ApplyFrameTheme then
                lib:ApplyFrameTheme(m, "compact", { alpha = 0.95 })
            elseif m.SetBackdrop then
                m:SetBackdrop({
                    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true, tileSize = 16, edgeSize = 12,
                    insets = { left = 3, right = 3, top = 3, bottom = 3 },
                })
                m:SetBackdropColor(0.06, 0.06, 0.08, 0.95)
                m:SetBackdropBorderColor(0.55, 0.55, 0.60, 0.95)
            end

            local function AddItem(yOff, text, onClick)
                local b = CreateFrame("Button", nil, m)
                b:SetPoint("TOPLEFT", m, "TOPLEFT", 6, yOff)
                b:SetPoint("TOPRIGHT", m, "TOPRIGHT", -6, yOff)
                b:SetHeight(20)
                local hl = b:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 0.82, 0, 0.22)
                local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                fs:SetPoint("LEFT", b, "LEFT", 6, 0)
                fs:SetText(text)
                b._label = fs
                b:SetScript("OnClick", function()
                    HideTitleMenu()
                    onClick()
                end)
                return b
            end

            m._lockBtn = AddItem(-6, "Unlock Map", function()
                SetMapLocked(not IsMapLocked())
            end)
            AddItem(-28, "Reset Position", ResetWorldPosition)
            AddItem(-50, "Reset Scale", ResetWorldScale)

            m:SetScript("OnLeave", function(self)
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.25, function()
                        if self:IsShown() and not self:IsMouseOver() then
                            self:Hide()
                        end
                    end)
                end
            end)
            m:Hide()
            titleMenu = m
        end
        if titleMenu._lockBtn and titleMenu._lockBtn._label then
            titleMenu._lockBtn._label:SetText(IsMapLocked() and "Unlock Map" or "Lock Map")
        end
        local cx, cy = Safe.Cursor()
        local uiEff = Safe.Number(UIParent and UIParent:GetEffectiveScale(), 1) or 1
        titleMenu:ClearAllPoints()
        if cx and cy and uiEff > 0 then
            titleMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (cx / uiEff) + 10, (cy / uiEff) - 10)
        else
            titleMenu:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        titleMenu:Show()
    end

    local function StopWorldMove()
        if not moveState then
            return
        end
        moveState = nil
        if map and map.StopMovingOrSizing then
            SecureMapCall("StopMovingOrSizing")
        end
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        SaveWorldPos()
        if WM.QueueMapSettle then
            WM.QueueMapSettle()
        end
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end

    local function LayoutMoveDrag()
        if not moveDrag then
            return
        end
        local parent = map.BorderFrame or map
        moveDrag:ClearAllPoints()
        moveDrag:SetPoint("TOPLEFT", parent, "TOPLEFT", 62, -2)
        local rightBtn = _G.XiusMapsWorldSearchBtn or _G.XiusMapsWorldHeaderBtn
        if rightBtn then
            moveDrag:SetPoint("TOPRIGHT", rightBtn, "TOPLEFT", -6, 0)
        else
            moveDrag:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -240, -2)
        end
        moveDrag:SetHeight(22)
        moveDrag:SetShown(not MapMaximized())
    end

    local function EnableWorldMove()
        if not map then
            return
        end
        if not (InCombatLockdown and InCombatLockdown()) and not MapMaximized() then
            SecureMapCall("SetMovable", true)
            SecureMapCall("SetClampedToScreen", true)
        end
        if not moveDrag then
            local parent = map.BorderFrame or map
            moveDrag = CreateFrame("Frame", "XiusMapsWorldMoveDrag", parent)
            moveDrag:EnableMouse(true)
            moveDrag:SetFrameStrata("DIALOG")
            moveDrag:SetFrameLevel(80)
            moveDrag:RegisterForDrag("LeftButton")
            moveDrag:SetScript("OnMouseDown", function(_, button)
                if button == "RightButton" then
                    if GameTooltip and GameTooltip:IsOwned(moveDrag) then
                        GameTooltip:Hide()
                    end
                    ShowTitleMenu()
                    return
                end
                HideTitleMenu()
                if button ~= "LeftButton" or IsMapLocked() or MapMaximized() then
                    return
                end
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                SecureMapCall("SetMovable", true)
                SecureMapCall("SetClampedToScreen", true)
                if map.SetUserPlaced then
                    SecureMapCall("SetUserPlaced", true)
                end
                moveState = true
                if map.StartMoving then
                    SecureMapCall("StartMoving")
                end
            end)
            moveDrag:SetScript("OnMouseUp", function(_, button)
                if button == "LeftButton" then
                    StopWorldMove()
                end
            end)
            moveDrag:SetScript("OnDragStop", function()
                StopWorldMove()
            end)
            moveDrag:SetScript("OnHide", function()
                StopWorldMove()
                HideTitleMenu()
            end)
            moveDrag:SetScript("OnEnter", function(self)
                if GameTooltip then
                    local locked = IsMapLocked()
                    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                    GameTooltip:SetText(locked and "World Map (Locked)" or "World Map (Unlocked)", 1, 0.82, 0)
                    if not locked then
                        GameTooltip:AddLine("Left-drag to move map", 0.85, 0.85, 0.85)
                    end
                    GameTooltip:AddLine("Right-click for Lock / Reset menu", 0.75, 0.75, 0.75)
                    GameTooltip:Show()
                end
            end)
            moveDrag:SetScript("OnLeave", function(self)
                if GameTooltip and GameTooltip:IsOwned(self) then
                    GameTooltip:Hide()
                end
            end)
        end
        LayoutMoveDrag()
        if not panelPosHooked and hooksecurefunc then
            panelPosHooked = true
            if type(UpdateUIPanelPositions) == "function" then
                hooksecurefunc("UpdateUIPanelPositions", function(frame)
                    if frame and frame ~= map then
                        return
                    end
                    -- Entering combat calls UpdateUIPanelPositions with no frame.
                    -- Moving a closed or combat-locked map taints the next pin refresh.
                    if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
                        resizeState.waiting = true
                        return
                    end
                    RestoreWorldPos()
                end)
            end
            if type(RestoreUIPanelArea) == "function" then
                hooksecurefunc("RestoreUIPanelArea", function(frame)
                    if frame ~= map then
                        return
                    end
                    if (InCombatLockdown and InCombatLockdown()) or not MapIsShown() then
                        resizeState.waiting = true
                        return
                    end
                    RestoreWorldPos()
                end)
            end
        end
    end

    ns.AfterWorldMapHide(function()
        StopWorldMove()
        HideTitleMenu()
    end)

    ns.AfterWorldMapShow(function()
        watcher:Show()
        UpdateGripVisibility()
        EnableWorldMove()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        userPanned = false
        focusToken = focusToken + 1
        local openToken = focusToken
        ApplyWorldWindow()
        ApplyKeptScale()
        RestoreWorldPos()
        ApplyZoomLevels(container)
        pending = false
        stillFor = 0
        OpenOnPlayerZone()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                RestoreWorldPos()
                EnableWorldMove()
                if openToken == focusToken and not userPanned and not AtOpening() then
                    OpenOnPlayerZone()
                end
                WidenPaintedExtents()
                CheckWheelMode()
            end)
            C_Timer.After(0.1, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                if openToken == focusToken and not userPanned and not AtOpening() then
                    OpenOnPlayerZone()
                end
            end)
            C_Timer.After(0.25, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                if not userPanned and not (IsMouseButtonDown and IsMouseButtonDown()) and WM.QueueMapSettle then
                    WM.QueueMapSettle()
                end
            end)
        end
    end, "WorldZoom:OnShow")

    WM.ResetWindowSize = function()
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.window = { ModerateWindowSize() }
        db.world.scale = 1.0
        db.world._mapSizeV2 = true
        db.world.pos = nil
        if not map or (InCombatLockdown and InCombatLockdown()) or (map.IsMaximized and map:IsMaximized()) then
            return
        end
        ApplyKeptScale()
        ApplyKeptSize(LogWidth())
        SecureMapCall("ClearAllPoints")
        SecureMapCall("SetPoint", "CENTER", UIParent, "CENTER", 0, 0)
        LayoutAfterResize(nil, 0.5, 0.5)
    end

    ApplyKeptScale()
    UpdateGripVisibility()
    CheckWheelMode()
end

function WM.RefreshZoom()
    if not map then
        Attach()
    else
        CheckWheelMode()
    end
end

local settleToken = 0
local settleScheduled = false
local settleLastToken = 0
local settledScale, settledX, settledY

local function RunMapSettle()
    settleScheduled = false
    if settleLastToken ~= settleToken then
        settleLastToken = settleToken
        settleScheduled = true
        C_Timer.After(0.15, RunMapSettle)
        return
    end
    if not map or not map:IsShown() or not container then
        WM.viewMoving = false
        return
    end
    if (IsMouseButtonDown and IsMouseButtonDown()) or driver:IsShown() or WM.held then
        settleScheduled = true
        C_Timer.After(0.15, RunMapSettle)
        return
    end
    if WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap() then
        WM.viewMoving = false
        return
    end
    local scale = Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local nx = Safe.Number(container.GetNormalizedHorizontalScroll and container:GetNormalizedHorizontalScroll(), 0.5) or 0.5
    local ny = Safe.Number(container.GetNormalizedVerticalScroll and container:GetNormalizedVerticalScroll(), 0.5) or 0.5
    WM.viewMoving = false
    -- Do not pan again here. Reapplying the pan rebuilds the limits and
    -- snaps the map back to where the drag started.
    if settledScale and math_abs(scale - settledScale) < 0.0005
        and math_abs(nx - settledX) < 0.0005 and math_abs(ny - settledY) < 0.0005 then
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
        return
    end
    settledScale, settledX, settledY = scale, nx, ny
    WidenPaintedExtents()
    if WM.RefreshPaintedSea then
        WM.RefreshPaintedSea()
    end
    if WM.Refresh then
        WM.Refresh()
    end
end

function WM.QueueMapSettle()
    settleToken = settleToken + 1
    if settleScheduled or not (C_Timer and C_Timer.After) then
        return
    end
    settleLastToken = settleToken
    settleScheduled = true
    C_Timer.After(0.15, RunMapSettle)
end

function WM.FocusMapPoint(mapID, x, y)
    mapID = Safe.Number(mapID)
    x = Safe.Number(x)
    y = Safe.Number(y)
    if not (mapID and x and y) then
        return
    end
    if not map then
        Attach()
    end
    if not map or not map.SetMapID then
        return
    end
    if not map:IsShown() then
        if ToggleWorldMap then
            pcall(ToggleWorldMap)
        elseif ShowUIPanel then
            pcall(ShowUIPanel, map)
        end
    end
    StopZoom()
    focusToken = focusToken + 1
    local myToken = focusToken
    if WM.SetHeld then
        WM.SetHeld(true)
    end
    if Safe.Number(map:GetMapID()) ~= mapID then
        if not (InCombatLockdown and InCombatLockdown()) then
            securecallfunction(map.SetMapID, map, mapID)
        end
    end
    local function ZoomIn()
        if myToken ~= focusToken or not map or not map:IsShown() then
            if WM.SetHeld then
                WM.SetHeld(false)
            end
            return
        end
        local host = Safe.Number(map:GetMapID())
        local u, v = x, y
        if host and host ~= mapID and Geometry.Convert then
            local cu, cv = Geometry.Convert(mapID, host, x, y)
            if cu and cv then
                u, v = cu, cv
            end
        end
        local canvasContainer = map.GetCanvasContainer and map:GetCanvasContainer() or container
        if not (canvasContainer and canvasContainer.InstantPanAndZoom) then
            return
        end
        local minZ = Safe.Number(canvasContainer.GetScaleForMinZoom and canvasContainer:GetScaleForMinZoom(), 1) or 1
        local maxZ = Safe.Number(canvasContainer.GetScaleForMaxZoom and canvasContainer:GetScaleForMaxZoom(), 8) or 8
        local target = math_min(maxZ, math_max(minZ * 3.4, minZ + 1.6))
        PanPainted(target, u, v)
        scaleSnap = Safe.Number(canvasContainer.GetCanvasScale and canvasContainer:GetCanvasScale(), target) or target
        scrollXSnap = Safe.Number(canvasContainer.GetHorizontalScroll and canvasContainer:GetHorizontalScroll(), 0) or 0
        scrollYSnap = Safe.Number(canvasContainer.GetVerticalScroll and canvasContainer:GetVerticalScroll(), 0) or 0
        stillFor = 0
        pending = false
        if WM.SetHeld then
            WM.SetHeld(false)
        elseif WM.Refresh then
            WM.Refresh()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, ZoomIn)
        C_Timer.After(0.08, ZoomIn)
    else
        ZoomIn()
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_REGEN_ENABLED" then
        if map then
            CheckWheelMode()
        end
        if WM.ApplyPendingScale then
            WM.ApplyPendingScale()
        end
        return
    end
    if event == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" then
        Attach()
        if map then
            self:UnregisterEvent("PLAYER_LOGIN")
            self:UnregisterEvent("ADDON_LOADED")
        end
    end
end)
