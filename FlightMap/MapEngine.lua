local _, ns = ...
ns.Flight = ns.Flight or {}
local Addon = ns.Flight
local Safe = ns.Safe
Addon.MapEngine = {}
local E = Addon.MapEngine

local min, max, floor, ceil, log, sqrt = math.min, math.max, math.floor, math.ceil, math.log, math.sqrt
local ipairs, pairs, unpack, pcall, tonumber, tostring, type = ipairs, pairs, unpack, pcall, tonumber, tostring, type
local tremove, wipe, strsplit = table.remove, wipe, strsplit

local K = {
    WORLD = 947,
    SEA_REACH = 1.5,
    CONT_IN = { 1.3, 1.7 },
    WORLD_OUT = { 1.7, 2.2 },
    WORLD_SEA_OUT = { 4, 7 },
    WORLD_COAST_OUT = { 3, 5 },
    SEA_FADE = { 1.2, 1.9 },
    MUTE_FADE = { 4, 7 },
    DETAIL_HINT = { 1.8, 3, 0.3 },
    DETAIL_FADE = { 3, 4.5 },
    BACK_MUTE = 0.92,
    SEA_TILE = 128,
    HATCH_W = 34, HATCH_H = 84,
    SEA_OCTAVE = 4, HATCH_OCTAVE = 7,
    HATCH_ALPHA = 0.6,
    GRAIN_TILE = 14,
    GRAIN_OCTAVES = { { 1, 0, 0.55 }, { 2.618, 0.37, 0.5 } },
    PAPER_LAYERS = { { 1, 0, 1 }, { 2.618, 0.41, 0.5 } },
    LAND_TINT = { 0.96, 0.92, 0.84 }, LAND_DESAT = 0.25,
    CITY_FADE = { 0.2, 0.4 },
    CITY_FADE_OF = { [1454] = { 0.08, 0.25 }, [1456] = { 0.08, 0.25 } },
    BANNER_OUT = { 0.25, 0.4 },
    UNDERGROUND_CITIES = { [1458] = true, [1455] = true },
    MINI_DESAT = 0.35,
    PAPER_TONE = { 1, 0.93, 0.80 },
    TONE_SHARE = 0.25,
    DEFAULT_TONE = { 0.56, 0.45, 0.17 },
    TILE_YARDS = 1600 / 3,
    NATIVE_FROM = { 64, 36 },
    FINE_FROM = { 40, 24 },
    CONT_OF = { [1415] = { 0 }, [1414] = { 1 } },
    CONT_MAP = { [0] = 1415, [1] = 1414 },
    SAT_TEX = ns.Media.tweaks .. "Satellite\\",
    CULL_ENTER = 1.45,
    CULL_EXIT = 1.85,
    MINI_ENTER_PAD = 1,
    MINI_EXIT_PAD = 2,
}

local built = false
local W, H
local root, contRoot, tilesRoot, overlayRoot, coreRoot, citiesRoot, miniRoot, routeRoot, pinRoot
local bakedFrame, fillRoot
local rects, placed, holeMasks, landMasks = {}, {}, {}, {}
local backdrop, backdropSea, worldArt, worldCoast, landFill, gapFill = {}, {}, {}, {}, {}, {}
local seaPaper, hatches, bakedTiles, cities, zoneTex, inView, culled = {}, {}, {}, {}, {}, {}, {}
local seaView = {}

local zoomNow, detailNow = 1, 0
local muted, seaNow, worldOut, worldSea, worldCoastOut = -1, -1, -1, -1, -1
local bakedLive, bakedWarm, detailLive = 1, false, false
local cullBox = nil
local viewState = { zoomDetail = 0, satOn = false }

local miniTiles, miniPool, wantedTiles = {}, {}, {}
local lodPieces, lodPool, wantedLOD, lodSets = {}, {}, {}, {}

local function IsSatelliteOn()
    if ns.Tweaks and ns.Tweaks.IsSatelliteOn then
        return ns.Tweaks.IsSatelliteOn() and true or false
    end
    return (ns.db and ns.db.tweaks and ns.db.tweaks.satellite == true) or false
end

local function Clamp(x, lo, hi)
    return max(lo, min(hi, x))
end

local function Smooth(x, r1, r2)
    local from, to = r1, r2
    if type(r1) == "table" then from, to = r1[1], r1[2] end
    local t = Clamp((x - from) / (to - from), 0, 1)
    return t * t * (3 - 2 * t)
end

local function Fade(region, a)
    if not region or region.omFade == a then return end
    region.omFade = a
    region:SetAlpha(a)
    region:SetShown(a > 0.003)
end

local function Pow2(n)
    local p = 16
    while p < n do p = p * 2 end
    return p
end

local function GetOM()
    return ns
end

local function GetStitch()
    return ns.MapStitch
end

function E.Size()
    if W and H then return W, H end
    local S = GetStitch()
    if S and S.Size then
        local sw, sh = S.Size()
        if sw and sh then
            W, H = sw, sh
            return W, H
        end
    end
    local layers = C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayers(K.WORLD)
    local layer = layers and layers[1]
    if layer then
        W, H = layer.layerWidth, layer.layerHeight
    else
        W, H = 1002, 668
    end
    return W, H
end

function E.IsSafeNum(v)
    if type(v) ~= "number" then return false end
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, v)
        if not ok or sec then return false end
    end
    return v == v and v > -1e300 and v < 1e300
end

function E.Rect(mapID)
    if not E.IsSafeNum(mapID) then return nil end
    local S = GetStitch()
    if S and S.Rect then
        local l, r, t, b = S.Rect(mapID)
        if E.IsSafeNum(l) and E.IsSafeNum(r) and E.IsSafeNum(t) and E.IsSafeNum(b) and r > l and b > t then
            return l, r, t, b
        end
    end
    local r = rects[mapID]
    if r == nil then
        if mapID == K.WORLD then
            r = { 0, 1, 0, 1 }
        else
            local ok, l, rr, t, b = pcall(C_Map.GetMapRectOnMap, mapID, K.WORLD)
            r = (ok and E.IsSafeNum(l) and E.IsSafeNum(rr) and E.IsSafeNum(t) and E.IsSafeNum(b) and rr > l and b > t)
                and { l, rr, t, b } or false
        end
        rects[mapID] = r
    end
    if r then return r[1], r[2], r[3], r[4] end
end

function E.FromYards(cont, wx, wy)
    local S = GetStitch()
    if S and S.FromYards then
        return S.FromYards(cont, wx, wy)
    end
end

function E.ToYards(cont, u, v)
    local S = GetStitch()
    if S and S.ToYards then
        return S.ToYards(cont, u, v)
    end
end

function E.ChainAt(u, v)
    local S = GetStitch()
    if S and S.ChainAt then
        return S.ChainAt(u, v)
    end
    return { K.WORLD }
end

local function ArtSize(mapID)
    local layers = C_Map.GetMapArtLayers(mapID)
    local layer = layers and layers[1]
    if layer then return layer.layerWidth, layer.layerHeight, layer end
end

local function ArtFiles(mapID)
    local om = GetOM()
    local TEX = ns.Media.tex
    local files = C_Map.GetMapArtLayerTextures(mapID, 1)
    local edits = om and om.MapArtEdits and om.MapArtEdits[mapID]
    if not files or not edits then return files end
    local out = {}
    for i, f in ipairs(files) do out[i] = f end
    for _, i in ipairs(edits) do out[i] = TEX .. "MapArt\\" .. mapID .. "_" .. i end
    return out
end

local function PlaceRecord(rec)
    local region = rec[1]
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", rec.rel or root, "TOPLEFT", rec[2], -rec[3])
    region:SetSize(rec[4], rec[5])
end

local function Record(region, x, y, w, h)
    local rec = { region, x, y, w, h }
    placed[#placed + 1] = rec
    region.omRec = rec
    PlaceRecord(rec)
end

function E.PlaceWorld(region, u0, v0, u1, v1)
    E.Size()
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", root, "TOPLEFT", u0 * W, -v0 * H)
    region:SetSize(max(0.01, (u1 - u0) * W), max(0.01, (v1 - v0) * H))
end

local function Place(mapID)
    local aw, ah, layer = ArtSize(mapID)
    local l, r, t, b = E.Rect(mapID)
    if not aw or not l then return end
    return { left = l * W, top = t * H, sx = (r - l) * W / aw, sy = (b - t) * H / ah, layer = layer, mapID = mapID }
end

local function Feather(parent, p, file)
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    Record(mask, p.left, p.top, p.layer.layerWidth * p.sx, p.layer.layerHeight * p.sy)
    return mask
end

local function BannerHole(parent, p, TEX)
    local om = GetOM()
    if not (p.mapID and om and om.MapBannerHoles and om.MapBannerHoles[p.mapID]) then return end
    local key = tostring(parent) .. p.mapID
    holeMasks[key] = holeMasks[key] or Feather(parent, p, TEX .. "MapBannerHole\\" .. p.mapID)
    return holeMasks[key]
end

local function ZoneMask(parent, p, folder)
    local om = GetOM()
    if om and om.MapGrade and om.MapGrade[p.mapID] then
        return Feather(parent, p, folder .. p.mapID)
    end
end

local function PlaceTiles(parent, p, files, x, y, w, h, drawLayer, sub, overlay, mask, list, band, mask2, TEX)
    local om = GetOM()
    local tw, th = p.layer.tileWidth, p.layer.tileHeight
    local cols, rows = ceil(w / tw), ceil(h / th)
    local isLiveLayer = (parent == tilesRoot or parent == overlayRoot or parent == coreRoot or parent:GetParent() == tilesRoot)
    local grade = om and om.MapGrade and om.MapGrade[p.mapID]

    for j = 1, rows do
        local ph = (j < rows) and th or (h - (rows - 1) * th)
        local fh = (j < rows or not overlay) and th or Pow2(ph)
        for k = 1, cols do
            local f = files[(j - 1) * cols + k]
            local file = tonumber(f) or f
            local pw = (k < cols) and tw or (w - (cols - 1) * tw)
            local fw = (k < cols or not overlay) and tw or Pow2(pw)
            if file and pw > 0 and ph > 0 then
                local tx, ty = p.left + (x + (k - 1) * tw) * p.sx, p.top + (y + (j - 1) * th) * p.sy
                local lazy = band ~= nil or list == zoneTex
                local u0, v0, u1, v1 = tx / W, ty / H, (tx + pw * p.sx) / W, (ty + ph * p.sy) / H

                for copy = 1, band and 2 or 1 do
                    local tex = parent:CreateTexture(nil, drawLayer, nil, sub + (copy - 1) * 2)
                    if lazy then
                        tex.omFile = file
                    else
                        tex:SetTexture(file, nil, nil, "TRILINEAR")
                    end
                    tex:SetTexCoord(0, pw / fw, 0, ph / fh)
                    tex:SetDesaturation(0.08)
                    Record(tex, tx, ty, pw * p.sx, ph * p.sy)
                    if mask then tex:AddMaskTexture(mask) end
                    local hole = overlay and BannerHole(parent, p, TEX)
                    if hole then tex:AddMaskTexture(hole) end

                    if copy == 2 then
                        tex:AddMaskTexture(band)
                        if grade then
                            tex:SetVertexColor(grade[1], grade[2], grade[3], 1)
                        end
                    elseif mask2 then
                        tex:AddMaskTexture(mask2)
                    end

                    if list == zoneTex then
                        local zlist = zoneTex[p.mapID] or {}
                        zoneTex[p.mapID] = zlist
                        zlist[#zlist + 1] = { tex, p.mapID, layer = isLiveLayer, u0 = u0, v0 = v0, u1 = u1, v1 = v1 }
                    elseif list then
                        list[#list + 1] = tex
                    end
                end
            end
        end
    end
end

local function PlaceBase(parent, mapID, drawLayer, list, feather, TEX)
    local p = Place(mapID)
    if not p then return end
    local files = ArtFiles(mapID)
    if not files or #files == 0 then return end
    local territory = list == zoneTex and ZoneMask(parent, p, TEX .. "MapTerritory\\")
    local mask = territory or (feather and Feather(parent, p, feather))
    local band = list == zoneTex and ZoneMask(parent, p, TEX .. "MapBand\\")
    PlaceTiles(parent, p, files, 0, 0, p.layer.layerWidth, p.layer.layerHeight, drawLayer, 0, false, mask, list, band, nil, TEX)
end

local function PlaceBackdrop(parent, mapID, drawLayer, feather, TEX)
    local p = Place(mapID)
    if not p then return end
    local files = ArtFiles(mapID)
    if not files or #files == 0 then return end
    local mask = feather and Feather(parent, p, feather)
    local sea = Feather(parent, p, mapID == K.WORLD and (TEX .. "MapSeaOpen\\947") or (TEX .. "MapSeaMask\\" .. mapID))
    local land = Feather(parent, p, TEX .. "MapBackLand\\" .. mapID)
    PlaceTiles(parent, p, files, 0, 0, p.layer.layerWidth, p.layer.layerHeight, drawLayer, 0, false, mask, backdrop, nil, land, TEX)
    PlaceTiles(parent, p, files, 0, 0, p.layer.layerWidth, p.layer.layerHeight, drawLayer, 0, false, mask, backdropSea, nil, sea, TEX)
    if mapID == K.WORLD then
        PlaceTiles(parent, p, files, 0, 0, p.layer.layerWidth, p.layer.layerHeight, drawLayer, 0, false, mask, worldCoast, nil,
            Feather(parent, p, TEX .. "MapSeaCoast\\947"), TEX)
    end
end

local function PlaceLand(mapID, TEX)
    local om = GetOM()
    local p = Place(mapID)
    if not p then return end
    local w, h = p.layer.layerWidth * p.sx, p.layer.layerHeight * p.sy
    local mask = Feather(contRoot, p, TEX .. "MapFeatherWide")
    local land = Feather(contRoot, p, TEX .. "MapLand\\" .. mapID)

    local field = contRoot:CreateTexture(nil, "ARTWORK", nil, 2)
    field:SetTexture(TEX .. "MapLand\\" .. mapID, nil, nil, "LINEAR")
    field:SetVertexColor(K.LAND_TINT[1], K.LAND_TINT[2], K.LAND_TINT[3])
    field:SetDesaturation(K.LAND_DESAT)
    Record(field, p.left, p.top, w, h)
    field:AddMaskTexture(mask)
    landFill[#landFill + 1] = field

    for _, o in ipairs(K.GRAIN_OCTAVES) do
        local grain = contRoot:CreateTexture(nil, "ARTWORK", nil, 6)
        local size = K.GRAIN_TILE * o[1]
        grain:SetTexture(TEX .. "MapGrain", "REPEAT", "REPEAT")
        grain:SetTexCoord(o[2], o[2] + w / size, o[2] * 1.7, o[2] * 1.7 + h / size)
        grain:SetVertexColor(1, 1, 1, o[3])
        Record(grain, p.left, p.top, w, h)
        grain:AddMaskTexture(mask)
        grain:AddMaskTexture(land)
        landFill[#landFill + 1] = grain
    end

    local gaps = om and om.MapGaps and om.MapGaps[mapID]
    if gaps then
        local size, paper = om.MapGaps.tile, om.MapGaps.paper
        for k = 1, #gaps - 2, 3 do
            local i, j = gaps[k], gaps[k + 1]
            local name = mapID .. "_" .. i .. "_" .. j
            local x, y = p.left + i * size, p.top + j * size
            if paper then
                local gland = contRoot:CreateMaskTexture()
                gland:SetTexture(TEX .. "MapGapLand\\" .. name, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                Record(gland, x, y, size, size)
                for n, o in ipairs(K.PAPER_LAYERS) do
                    local tex = contRoot:CreateTexture(nil, "ARTWORK", nil, 2 + n)
                    local s_ = paper * o[1]
                    tex:SetTexture(TEX .. "MapPaper", "REPEAT", "REPEAT")
                    tex:SetTexCoord(x / s_ + o[2], (x + size) / s_ + o[2], y / s_ + o[2] * 1.7, (y + size) / s_ + o[2] * 1.7)
                    tex:SetVertexColor(1, 1, 1, o[3])
                    Record(tex, x, y, size, size)
                    tex:AddMaskTexture(gland)
                    tex:AddMaskTexture(mask)
                    gapFill[#gapFill + 1] = tex
                    culled[#culled + 1] = { tex, x / W, y / H, (x + size) / W, (y + size) / H }
                end
            end
        end
    end

    local coast = Feather(contRoot, p, TEX .. "MapCoast\\" .. mapID)
    local l, r, t, b = E.Rect(mapID)
    local h_ = { l, r, t, b, k = (r - l) * W / p.layer.layerWidth, mapID = mapID, tex = {} }
    for i = 1, 2 do
        local tex = contRoot:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetTexture(TEX .. "MapHatch", "REPEAT", "REPEAT")
        tex:AddMaskTexture(coast)
        tex:Hide()
        h_.tex[i] = tex
    end
    hatches[#hatches + 1] = h_
end

local function ForEachPiece(mapID, fn)
    local om = GetOM()
    local explored = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures(mapID) or {}
    local reveal = om and om.MapReveal and om.MapReveal[C_Map.GetMapArtID(mapID) or 0]
    local seen = {}
    for _, info in ipairs(explored) do
        local key = info.textureWidth .. ":" .. info.textureHeight .. ":" .. info.offsetX .. ":" .. info.offsetY
        seen[key] = true
        if not info.isShownByMouseOver then
            fn(info.fileDataIDs, info.offsetX, info.offsetY, info.textureWidth, info.textureHeight, 1)
        end
    end
    for key, ids in pairs(reveal or {}) do
        if not seen[key] then
            local w, h, x, y = strsplit(":", key)
            fn({ strsplit(",", ids) }, tonumber(x), tonumber(y), tonumber(w), tonumber(h), 0)
        end
    end
end

local function PlaceOverlays(mapID, TEX)
    local om = GetOM()
    local p = Place(mapID)
    if not p then return 0 end
    local explored = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures(mapID) or {}
    local reveal = om and om.MapReveal and om.MapReveal[C_Map.GetMapArtID(mapID) or 0]
    if #explored == 0 and not reveal then return 0 end

    local mask = ZoneMask(overlayRoot, p, TEX .. "MapEdge\\") or Feather(overlayRoot, p, TEX .. "MapFeatherThin")
    local band = ZoneMask(overlayRoot, p, TEX .. "MapBand\\")
    local core = ZoneMask(coreRoot, p, TEX .. "MapCore\\")
    local coreThin = core and (ZoneMask(coreRoot, p, TEX .. "MapEdge\\") or Feather(coreRoot, p, TEX .. "MapFeatherThin"))
    local territory = not core and ZoneMask(overlayRoot, p, TEX .. "MapTerritory\\") or nil
    local n = 0
    ForEachPiece(mapID, function(files, x, y, w, h, sub)
        PlaceTiles(overlayRoot, p, files, x, y, w, h, "ARTWORK", sub, true, mask, zoneTex, band, territory, TEX)
        if core then
            PlaceTiles(coreRoot, p, files, x, y, w, h, "ARTWORK", sub, true, coreThin, zoneTex, nil, core, TEX)
        end
        n = n + 1
    end)
    return n
end

local function ShowZone(mapID)
    local here = inView[mapID] == true
    local enterBox = cullBox
    local exitBox = viewState.exitBox or enterBox
    for _, e in ipairs(zoneTex[mapID] or {}) do
        local tex = e[1]
        local box = e.shown and exitBox or enterBox
        local near = here and (not box or not e.u0 or (e.u1 > box[1] and e.u0 < box[3] and e.v1 > box[2] and e.v0 < box[4]))
        local drawn = not e.layer or detailLive
        local show = near and drawn
        if show and tex.omFile then
            tex:SetTexture(tex.omFile, nil, nil, "TRILINEAR")
            tex.omFile = nil
        end
        if e.shown ~= show then
            e.shown = show
            if show then
                if not tex:GetPoint() then PlaceRecord(tex.omRec) end
                tex:Show()
            else
                tex:Hide()
                if not here then tex:ClearAllPoints() end
            end
        end
    end
end

local function CullBaked(TEX)
    if not bakedFrame or not bakedFrame:IsShown() then return end
    local enterBox = cullBox
    local exitBox = viewState.exitBox or enterBox
    for _, t in ipairs(bakedTiles) do
        local box = t.shown and exitBox or enterBox
        local near = not box or (t.u1 > box[1] and t.u0 < box[3] and t.v1 > box[2] and t.v0 < box[4])
        if near and not t.tex then
            t.tex = bakedFrame:CreateTexture(nil, "ARTWORK")
            t.tex:SetTexture(TEX .. "MapZones\\" .. t.name, nil, nil, "TRILINEAR")
            t.tex:SetTexCoord(t.inset, 1 - t.inset, t.inset, 1 - t.inset)
            t.tex:SetDesaturation(0.08)
            Record(t.tex, t.x, t.y, t.size, t.size)
            t.shown = true
        end
        if t.tex and t.shown ~= near then
            t.shown = near
            t.tex:SetShown(near)
        end
    end
end

local function ApplyDetail(TEX)
    local sat = viewState.satOn and true or false
    local d = sat and 0 or detailNow
    local baseD = sat and 0 or (viewState.zoomDetail or d)
    local useBaked = bakedFrame ~= nil
    local live = useBaked and bakedLive or 1
    local warm = useBaked and bakedWarm or false
    local on = (not sat) and d > 0.001 and (live > 0 or warm)

    if on ~= detailLive then
        detailLive = on
        for mapID in pairs(zoneTex) do
            if inView[mapID] == true then ShowZone(mapID) end
        end
    end

    -- Under Parchment-at-all-zooms, explored overlays (overlayRoot) stay visible while the blank
    -- parchment base (tilesRoot) still fades in by zoom so no milky veil washes out the continent.
    local showBase = on and baseD > 0.003
    tilesRoot:SetShown(showBase)
    tilesRoot:SetAlpha(showBase and baseD or 0)
    overlayRoot:SetShown(on)
    overlayRoot:SetAlpha(on and d or 0)
    for _, tex in ipairs(gapFill) do tex:SetAlpha(sat and 0 or d) end
    Fade(coreRoot, on and max(0, (d - K.DETAIL_HINT[3]) / (1 - K.DETAIL_HINT[3])) or 0)

    if bakedFrame then
        Fade(bakedFrame, sat and 0 or (floor((1 - (1 - d) ^ 2) * (1 - live) * 100 + 0.5) / 100))
        CullBaked(TEX)
    end
end

local function Octaves(from)
    local o = max(0, log(zoomNow / from) / log(2))
    local n = floor(o)
    return 2 ^ n, o - n
end

local function TileSea(tex, u0, v0, u1, v1, sx, sy, alpha, shift)
    if alpha <= 0.01 or u1 <= u0 or v1 <= v0 then tex:Hide() return end
    local o = shift or 0
    tex:SetTexCoord(u0 * W / sx + o, u1 * W / sx + o, v0 * H / sy + o * 1.6, v1 * H / sy + o * 1.6)
    E.PlaceWorld(tex, u0, v0, u1, v1)
    tex:SetAlpha(alpha)
    tex:Show()
end

local function SetSea(u, v, hu, hv)
    if not root or not seaPaper[1] then return end
    if u then seaView[1], seaView[2], seaView[3], seaView[4] = u, v, hu, hv end
    u, v, hu, hv = seaView[1], seaView[2], seaView[3], seaView[4]
    if not u then return end
    local m = max(0, worldSea, worldCoastOut)
    local u0, u1, v0, v1 = u - hu * 1.6, u + hu * 1.6, v - hv * 1.6, v + hv * 1.6
    local ek = hatches[1] and hatches[1].k or 0.4
    for _, h_ in ipairs(hatches) do
        if h_.mapID == 1415 then ek = h_.k end
    end
    local div, f = Octaves(K.SEA_OCTAVE)
    local size = K.SEA_TILE * ek
    local n = floor(log(div) / log(2) + 0.5)
    for i = 1, 2 do
        TileSea(seaPaper[i], u0, v0, u1, v1, size / div, size / div, m * (1 - f), (n * 0.37) % 1)
        TileSea(seaPaper[i + 2], u0, v0, u1, v1, size / div / 2, size / div / 2, m * f, ((n + 1) * 0.37) % 1)
    end
    div, f = Octaves(K.HATCH_OCTAVE)
    for _, h_ in ipairs(hatches) do
        local a0, a1 = max(u0, h_[1]), min(u1, h_[2])
        local b0, b1 = max(v0, h_[3]), min(v1, h_[4])
        local a = m * K.HATCH_ALPHA
        local sx, sy = K.HATCH_W * h_.k / div, K.HATCH_H * h_.k / div
        TileSea(h_.tex[1], a0, b0, a1, b1, sx, sy, a * sqrt(1 - f))
        TileSea(h_.tex[2], a0, b0, a1, b1, sx / 2, sy / 2, a * sqrt(f))
    end
end

local function LandMask(mapID, TEX)
    if landMasks[mapID] == nil then
        local p = Place(mapID)
        landMasks[mapID] = p and Feather(miniRoot, p, TEX .. "MapMiniLand\\" .. mapID) or false
    end
    return landMasks[mapID] or nil
end

local function TintTone(tone)
    local top = max(tone[1], tone[2], tone[3], 1e-3)
    local r, g, b = tone[1] / top, tone[2] / top, tone[3] / top
    return K.PAPER_TONE[1] + (r - K.PAPER_TONE[1]) * K.TONE_SHARE,
           K.PAPER_TONE[2] + (g - K.PAPER_TONE[2]) * K.TONE_SHARE,
           K.PAPER_TONE[3] + (b - K.PAPER_TONE[3]) * K.TONE_SHARE
end

local function TileTone(u, v)
    local om = GetOM()
    local chain = E.ChainAt(u, v)
    local tone = om and om.MapTones and om.MapTones[chain[#chain]] or K.DEFAULT_TONE
    return TintTone(tone)
end

local function LODSet(cont, level, keys)
    local k = cont * 2 + level
    if not lodSets[k] then
        local set = {}
        for _, key in ipairs(keys) do set[key] = true end
        lodSets[k] = set
    end
    return lodSets[k]
end

local function ShowLOD(cont, level, per, keys, tx0, tx1, ty0, ty1, alpha, TEX, sat)
    local set = LODSet(cont, level, keys)
    local mask = K.CONT_MAP[cont] and LandMask(K.CONT_MAP[cont], TEX)
    local c0, c1 = floor((tx0 - K.MINI_ENTER_PAD) / per), floor((tx1 + K.MINI_ENTER_PAD) / per)
    local r0, r1 = floor((ty0 - K.MINI_ENTER_PAD) / per), floor((ty1 + K.MINI_ENTER_PAD) / per)
    for col = c0, c1 do
        for row = r0, r1 do
            if set[col * 64 + row] then
                local key = ((cont * 2 + level) * 64 + col) * 64 + row
                wantedLOD[key] = true
                local lodName = cont .. "_" .. per .. "_" .. col .. "_" .. row
                local wantSatFile = sat and ns.satFixed and ns.satFixed[lodName]
                local file = wantSatFile and (K.SAT_TEX .. lodName) or (TEX .. "MapMiniLOD\\" .. lodName)
                local t = lodPieces[key]
                if not t then
                    local u0, v0 = E.FromYards(cont, (32 - row * per) * K.TILE_YARDS, (32 - col * per) * K.TILE_YARDS)
                    local u1, v1 = E.FromYards(cont, (32 - (row + 1) * per) * K.TILE_YARDS, (32 - (col + 1) * per) * K.TILE_YARDS)
                    if u0 and u1 then
                        t = tremove(lodPool) or miniRoot:CreateTexture(nil, "ARTWORK")
                        t:SetDrawLayer("ARTWORK", -level)
                        if t.omMask ~= mask then
                            if t.omMask then t:RemoveMaskTexture(t.omMask) end
                            if mask then t:AddMaskTexture(mask) end
                            t.omMask = mask
                        end
                        t.xmFile = file
                        t.xmBounds = { cont, per, col, row }
                        t:SetTexture(file, nil, nil, "LINEAR")
                        lodPieces[key] = t
                        E.PlaceWorld(t, min(u0, u1), min(v0, v1), max(u0, u1), max(v0, v1))
                        t:Show()
                    end
                elseif t.xmFile ~= file then
                    t.xmFile = file
                    t:SetTexture(file, nil, nil, "LINEAR")
                end
                if t then
                    t:SetDesaturation(sat and 0 or K.MINI_DESAT)
                    t:SetVertexColor(1, 1, 1)
                    t:SetAlpha(alpha)
                end
            end
        end
    end
end

local function UpdateMinimap(u, v, hu, hv, zoom, TEX)
    local om = GetOM()
    wipe(wantedTiles)
    wipe(wantedLOD)

    local sat = viewState.satOn and true or false
    local mix = 0
    if sat then
        mix = 1
    elseif Addon.Config.Get("showMinimap") then
        mix = 0.45 * Smooth(zoom, 14, 28) + 0.40 * Smooth(zoom, 26, 44)
    end

    local boundsByCont = {}
    if mix > 0.01 then
        for mapID, conts in pairs(K.CONT_OF) do
            local l, r, t, b = E.Rect(mapID)
            if l and r > u - hu * K.CULL_ENTER and l < u + hu * K.CULL_ENTER and b > v - hv * K.CULL_ENTER and t < v + hv * K.CULL_ENTER then
                for _, cont in ipairs(conts) do
                    local list = om and om.MapMinimap and om.MapMinimap[cont]
                    local xa, ya = E.ToYards(cont, u - hu, v - hv)
                    local xb, yb = E.ToYards(cont, u + hu, v + hv)
                    if list and xa and xb then
                        local tx0, tx1 = floor(32 - max(ya, yb) / K.TILE_YARDS), floor(32 - min(ya, yb) / K.TILE_YARDS)
                        local ty0, ty1 = floor(32 - max(xa, xb) / K.TILE_YARDS), floor(32 - min(xa, xb) / K.TILE_YARDS)
                        boundsByCont[cont] = { tx0, tx1, ty0, ty1 }
                        local count = (tx1 - tx0 + 1) * (ty1 - ty0 + 1)
                        local across = max(tx1 - tx0 + 1, ty1 - ty0 + 1)
                        local lods = om and om.MapMinimapLOD and om.MapMinimapLOD[cont]
                        local wn = count <= 64 and (lods and Smooth(count, K.NATIVE_FROM[1], K.NATIVE_FROM[2]) or 1) or 0
                        local fine = Smooth(across, K.FINE_FROM[1], K.FINE_FROM[2])
                        local a3 = mix * wn
                        local a2 = a3 < 1 and mix * (1 - wn) * fine / (1 - a3) or 0
                        local a1 = mix * (1 - wn) * (1 - fine) / max(1e-3, (1 - a2) * (1 - a3))

                        if lods then
                            for level, lv in ipairs(lods) do
                                local a = level == 1 and a2 or a1
                                if a > 0.005 then ShowLOD(cont, level, lv[1], lv[2], tx0, tx1, ty0, ty1, min(1, a), TEX, sat) end
                            end
                        end

                        if count <= 64 and a3 > 0.005 then
                            local mask = K.CONT_MAP[cont] and LandMask(K.CONT_MAP[cont], TEX)
                            for tx = tx0 - K.MINI_ENTER_PAD, tx1 + K.MINI_ENTER_PAD do
                                for ty = ty0 - K.MINI_ENTER_PAD, ty1 + K.MINI_ENTER_PAD do
                                    local fid = list[tx * 64 + ty]
                                    local key = cont * 4096 + tx * 64 + ty
                                    if fid then
                                        local isBlackSat = sat and type(fid) == "number" and ns.satBlack and ns.satBlack[fid]
                                        local u0, v0 = E.FromYards(cont, (32 - ty) * K.TILE_YARDS, (32 - tx) * K.TILE_YARDS)
                                        local u1, v1 = E.FromYards(cont, (31 - ty) * K.TILE_YARDS, (31 - tx) * K.TILE_YARDS)
                                        if u0 and u1 then
                                            wantedTiles[key] = true
                                            local tile = miniTiles[key]
                                            if not tile then
                                                tile = tremove(miniPool) or miniRoot:CreateTexture(nil, "ARTWORK")
                                                if tile.omMask ~= mask then
                                                    if tile.omMask then tile:RemoveMaskTexture(tile.omMask) end
                                                    if mask then tile:AddMaskTexture(mask) end
                                                    tile.omMask = mask
                                                end
                                                tile:SetTexture(fid, nil, nil, "LINEAR")
                                                tile.xmCenter = { (u0 + u1) / 2, (v0 + v1) / 2 }
                                                tile.xmCoords = { cont, tx, ty }
                                                E.PlaceWorld(tile, min(u0, u1), min(v0, v1), max(u0, u1), max(v0, v1))
                                                tile:Show()
                                                miniTiles[key] = tile
                                            end
                                            if sat then
                                                tile:SetDesaturation(0)
                                                tile:SetVertexColor(1, 1, 1)
                                            else
                                                tile:SetDesaturation(K.MINI_DESAT)
                                                tile:SetVertexColor(TileTone(tile.xmCenter[1], tile.xmCenter[2]))
                                            end
                                            tile:SetAlpha(isBlackSat and 0 or a3)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Hysteresis eviction: keep edge tiles alive inside MINI_EXIT_PAD to eliminate viewport-edge flutter
    for key, tile in pairs(miniTiles) do
        if not wantedTiles[key] then
            local keep = false
            if mix > 0.01 and tile.xmCoords then
                local b = boundsByCont[tile.xmCoords[1]]
                if b and tile.xmCoords[2] >= b[1] - K.MINI_EXIT_PAD and tile.xmCoords[2] <= b[2] + K.MINI_EXIT_PAD
                    and tile.xmCoords[3] >= b[3] - K.MINI_EXIT_PAD and tile.xmCoords[3] <= b[4] + K.MINI_EXIT_PAD then
                    keep = true
                end
            end
            if not keep then
                tile:Hide()
                miniTiles[key] = nil
                miniPool[#miniPool + 1] = tile
            end
        end
    end
    for key, t in pairs(lodPieces) do
        if not wantedLOD[key] then
            local keep = false
            if mix > 0.01 and t.xmBounds then
                local cont, per, col, row = t.xmBounds[1], t.xmBounds[2], t.xmBounds[3], t.xmBounds[4]
                local b = boundsByCont[cont]
                if b then
                    local c0, c1 = floor((b[1] - K.MINI_EXIT_PAD) / per), floor((b[2] + K.MINI_EXIT_PAD) / per)
                    local r0, r1 = floor((b[3] - K.MINI_EXIT_PAD) / per), floor((b[4] + K.MINI_EXIT_PAD) / per)
                    if col >= c0 and col <= c1 and row >= r0 and row <= r1 then keep = true end
                end
            end
            if not keep then
                t:Hide()
                lodPieces[key] = nil
                lodPool[#lodPool + 1] = t
            end
        end
    end
end

function E.Build(canvas, view)
    if built then return true end
    local om = GetOM()
    if not om then return false end

    E.Size()
    if not W or not H then return false end

    local TEX = ns.Media.tex
    local baseLevel = canvas:GetFrameLevel() + 1

    local function Layer(offset)
        local fr = CreateFrame("Frame", nil, root)
        fr:SetAllPoints(root)
        fr:SetFrameLevel(baseLevel + offset)
        return fr
    end

    root = CreateFrame("Frame", nil, canvas)
    root:SetPoint("TOPLEFT", canvas, "TOPLEFT")
    root:SetSize(W, H)
    root:SetFrameLevel(baseLevel)

    contRoot = Layer(1)
    tilesRoot = Layer(2)
    overlayRoot = Layer(40)
    coreRoot = Layer(41)
    citiesRoot = Layer(45)
    miniRoot = Layer(46)

    routeRoot = CreateFrame("Frame", nil, view)
    routeRoot:SetAllPoints(view)
    routeRoot:SetFrameLevel(view:GetFrameLevel() + 55)

    pinRoot = CreateFrame("Frame", nil, view)
    pinRoot:SetAllPoints(view)
    pinRoot:SetFrameLevel(view:GetFrameLevel() + 60)

    local sea = root:CreateTexture(nil, "BACKGROUND", nil, -8)
    sea:SetTexture(TEX .. "MapSeaFieldOut", nil, nil, "LINEAR")
    Record(sea, -K.SEA_REACH * W, -K.SEA_REACH * H, (1 + 2 * K.SEA_REACH) * W, (1 + 2 * K.SEA_REACH) * H)

    local outer = {}
    for i, file in ipairs({ TEX .. "MapSeaDark", TEX .. "MapSeaLight" }) do
        local tex = root:CreateTexture(nil, "BACKGROUND", nil, -7)
        tex:SetTexture(file, "REPEAT", "REPEAT")
        Record(tex, -K.SEA_REACH * W, -K.SEA_REACH * H, (1 + 2 * K.SEA_REACH) * W, (1 + 2 * K.SEA_REACH) * H)
        outer[i] = tex
    end

    for _, mapID in ipairs({ K.WORLD, 1414, 1415 }) do
        local p = Place(mapID)
        if p then
            local w, h = p.layer.layerWidth * p.sx, p.layer.layerHeight * p.sy
            local field = root:CreateTexture(nil, "BACKGROUND", nil, mapID == K.WORLD and -6 or -5)
            field:SetTexture(TEX .. "MapSeaField\\" .. mapID, nil, nil, "LINEAR")
            Record(field, p.left, p.top, w, h)
            field:AddMaskTexture(Feather(root, p, TEX .. "MapFeatherWide"))
        end
    end

    for i = 1, 4 do
        local tex = root:CreateTexture(nil, "BACKGROUND", nil, -5 + i)
        tex:SetTexture(i % 2 == 1 and (TEX .. "MapSeaDark") or (TEX .. "MapSeaLight"), "REPEAT", "REPEAT")
        tex:Hide()
        seaPaper[i] = tex
    end

    local nb, ns_ = #backdrop, #backdropSea
    PlaceBackdrop(root, K.WORLD, "BACKGROUND", TEX .. "MapFeatherWide", TEX)
    for _, info in ipairs(C_Map.GetMapChildrenInfo(K.WORLD, Enum.UIMapType.Continent, true) or {}) do
        local p, files = Place(info.mapID), ArtFiles(info.mapID)
        if p and files and #files > 0 then
            PlaceTiles(root, p, files, 0, 0, p.layer.layerWidth, p.layer.layerHeight, "BACKGROUND", 0, false,
                Feather(root, p, TEX .. "MapSeaOut\\" .. info.mapID), backdropSea, nil, nil, TEX)
        end
    end
    for i = nb + 1, #backdrop do worldArt[backdrop[i]] = true end
    for i = ns_ + 1, #backdropSea do worldArt[backdropSea[i]] = true end

    for _, info in ipairs(C_Map.GetMapChildrenInfo(K.WORLD, Enum.UIMapType.Continent, true) or {}) do
        PlaceBackdrop(contRoot, info.mapID, "ARTWORK", TEX .. "MapFeatherWide", TEX)
        PlaceLand(info.mapID, TEX)
    end

    local seaScaleSize = K.SEA_TILE * 0.4
    for _, h_ in ipairs(hatches) do
        if h_.mapID == 1415 then seaScaleSize = K.SEA_TILE * h_.k end
    end
    for _, tex in ipairs(outer) do
        local x0, y0 = -K.SEA_REACH * W, -K.SEA_REACH * H
        local x1, y1 = (1 + K.SEA_REACH) * W, (1 + K.SEA_REACH) * H
        tex:SetTexCoord(x0 / seaScaleSize, x1 / seaScaleSize, y0 / seaScaleSize, y1 / seaScaleSize)
    end

    local zones = C_Map.GetMapChildrenInfo(K.WORLD, Enum.UIMapType.Zone, true) or {}
    local area = {}
    for _, info in ipairs(zones) do
        local l, r, t, b = E.Rect(info.mapID)
        area[info.mapID] = l and (r - l) * (b - t) or 0
    end
    table.sort(zones, function(a, b) return area[a.mapID] > area[b.mapID] end)

    local zLevel = baseLevel + 2
    for _, info in ipairs(zones) do
        if area[info.mapID] > 0 then
            local n = PlaceOverlays(info.mapID, TEX)
            if n > 0 then
                zLevel = min(zLevel + 1, baseLevel + 38)
                local zf = CreateFrame("Frame", nil, tilesRoot)
                zf:SetAllPoints(root)
                zf:SetFrameLevel(zLevel)
                PlaceBase(zf, info.mapID, "ARTWORK", zoneTex, TEX .. "MapFeather", TEX)
            else
                local cf = CreateFrame("Frame", nil, citiesRoot)
                cf:SetAllPoints(root)
                cf:SetFrameLevel(K.UNDERGROUND_CITIES[info.mapID] and (baseLevel + 48) or citiesRoot:GetFrameLevel())
                local l, r, t, b = E.Rect(info.mapID)
                local cull = { cf, l, t, r, b, city = true }
                cities[#cities + 1] = { cf, 1 / (r - l), mapID = info.mapID, cull = cull }
                culled[#culled + 1] = cull
                local cut = om.MapCityCuts and om.MapCityCuts[info.mapID] and (TEX .. "MapCityMask\\" .. info.mapID)
                PlaceBase(cf, info.mapID, "ARTWORK", zoneTex, cut or (TEX .. "MapFeatherRound"), TEX)
            end
        end
    end

    for _, x in ipairs(om.MapGaps and om.MapGaps.art or {}) do
        local name, _, r, list = unpack(x)
        local files = {}
        for i, f in ipairs(list) do files[i] = f ~= 0 and f or nil end
        local p = { left = r[1] * W, top = r[3] * H, sx = (r[2] - r[1]) * W / 1002, sy = (r[4] - r[3]) * H / 668,
            layer = { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } }
        local f = CreateFrame("Frame", nil, tilesRoot)
        f:SetAllPoints(root)
        f:SetFrameLevel(tilesRoot:GetFrameLevel())
        PlaceTiles(f, p, files, 0, 0, 1002, 668, "ARTWORK", 0, false, Feather(f, p, TEX .. "MapCoastArt\\" .. name), nil, nil, nil, TEX)
        culled[#culled + 1] = { f, r[1], r[3], r[2], r[4] }
    end

    fillRoot = CreateFrame("Frame", nil, tilesRoot)
    fillRoot:SetAllPoints(root)
    fillRoot:SetFrameLevel(tilesRoot:GetFrameLevel())
    for _, x in ipairs(om.MapGapFills or {}) do
        local num, r, fw, fh, cols, list = unpack(x)
        local sx, sy = (r[3] - r[1]) * W / fw, (r[4] - r[2]) * H / fh
        local f = CreateFrame("Frame", nil, fillRoot)
        f:SetAllPoints(root)
        f:SetFrameLevel(tilesRoot:GetFrameLevel())
        f:Hide()
        local texs = {}
        for _, i in ipairs(list) do
            local col, row = (i - 1) % cols, floor((i - 1) / cols)
            local pw, ph = min(256, fw - col * 256), min(256, fh - row * 256)
            local tex = f:CreateTexture(nil, "ARTWORK", nil, 1)
            tex.omFile = TEX .. "MapGapFill\\" .. num .. "_" .. i
            tex:SetTexCoord(0, pw / 256, 0, ph / 256)
            tex:SetDesaturation(0.08)
            Record(tex, r[1] * W + col * 256 * sx, r[2] * H + row * 256 * sy, pw * sx, ph * sy)
            texs[#texs + 1] = tex
        end
        f:SetScript("OnShow", function(self)
            if self.omLoaded then return end
            self.omLoaded = true
            for _, tex in ipairs(texs) do
                if tex.omFile then
                    tex:SetTexture(tex.omFile, nil, nil, "TRILINEAR")
                    tex.omFile = nil
                end
            end
        end)
        culled[#culled + 1] = { f, r[1], r[2], r[3], r[4] }
    end

    for _, c in ipairs(cities) do
        local b = om.MapBanners and om.MapBanners[c.mapID]
        local p = b and Place(b[1])
        if p then
            local f = CreateFrame("Frame", nil, citiesRoot)
            f:SetAllPoints(root)
            f:SetFrameLevel(baseLevel + 49)
            local tex = f:CreateTexture(nil, "ARTWORK")
            tex:SetTexture(TEX .. "MapBanner\\" .. c.mapID, nil, nil, "LINEAR")
            Record(tex, p.left + b[2] * p.sx, p.top + b[3] * p.sy, b[4] * p.sx, b[5] * p.sy)
            f:Hide()
            c.banner = f
        end
    end

    local art = om.MapZoneArt
    if art then
        bakedFrame = CreateFrame("Frame", nil, root)
        bakedFrame:SetAllPoints(root)
        bakedFrame:SetFrameLevel(coreRoot:GetFrameLevel())
        bakedFrame:Hide()
        local size = art.step / art.px
        local inset = (art.size - art.step) / 2 / art.size
        for _, key in ipairs(art.tiles) do
            local i, j = floor(key / 256), key % 256
            local x, y = i * size, j * size
            bakedTiles[#bakedTiles + 1] = {
                name = i .. "_" .. j, x = x, y = y, size = size, inset = inset,
                u0 = x / W, v0 = y / H, u1 = (x + size) / W, v1 = (y + size) / H
            }
        end
    end

    built = true
    return true
end

function E.UpdateView(u, v, hu, hv, zoom, detailZoom)
    if not built then return end
    local om = GetOM()
    local TEX = ns.Media.tex
    zoomNow = detailZoom or zoom
    viewState.lastView = { u, v, hu, hv, zoom, detailZoom }
    viewState.satOn = IsSatelliteOn()

    local u0, v0, u1, v1 = u - hu * K.CULL_ENTER, v - hv * K.CULL_ENTER, u + hu * K.CULL_ENTER, v + hv * K.CULL_ENTER
    local eu0, ev0, eu1, ev1 = u - hu * K.CULL_EXIT, v - hv * K.CULL_EXIT, u + hu * K.CULL_EXIT, v + hv * K.CULL_EXIT
    cullBox = cullBox or {}
    cullBox[1], cullBox[2], cullBox[3], cullBox[4] = u0, v0, u1, v1
    viewState.exitBox = viewState.exitBox or {}
    viewState.exitBox[1], viewState.exitBox[2], viewState.exitBox[3], viewState.exitBox[4] = eu0, ev0, eu1, ev1

    for mapID in pairs(zoneTex) do
        local l, r, t, b = E.Rect(mapID)
        local wasHere = inView[mapID] == true
        local bx0, by0, bx1, by1 = wasHere and eu0 or u0, wasHere and ev0 or v0, wasHere and eu1 or u1, wasHere and ev1 or v1
        local here = (l and r > bx0 and l < bx1 and b > by0 and t < by1) and true or false
        if here or wasHere ~= here then
            inView[mapID] = here
            ShowZone(mapID)
        end
    end

    for _, c in ipairs(culled) do
        local bx0, by0, bx1, by1 = c.here and eu0 or u0, c.here and ev0 or v0, c.here and eu1 or u1, c.here and ev1 or v1
        local here = c[4] > bx0 and c[2] < bx1 and c[5] > by0 and c[3] < by1
        if c.here ~= here then
            c.here = here
            local r = c[1]
            if r.omRec then
                if here then
                    if not r:GetPoint() then PlaceRecord(r.omRec) end
                else
                    r:ClearAllPoints()
                end
            end
            r:SetShown(here and (not c.city or (r:GetAlpha() or 1) > 0.003))
        end
    end

    Fade(contRoot, Smooth(zoomNow, K.CONT_IN))
    local zoomDetail = K.DETAIL_HINT[3] * Smooth(zoomNow, K.DETAIL_HINT[1], K.DETAIL_HINT[2]) + (1 - K.DETAIL_HINT[3]) * Smooth(zoomNow, K.DETAIL_FADE)
    viewState.zoomDetail = zoomDetail
    local parchmentAll = (ns.db and ns.db.tweaks and ns.db.tweaks.zoneArtAllZooms == true)
    detailNow = parchmentAll and 1 or zoomDetail

    if bakedFrame and om and om.MapZoneArt then
        local _, ph = GetPhysicalScreenSize()
        local r = Safe.EffectiveScale(root) * (Safe.Number(ph, 768) or 768) / 768 / om.MapZoneArt.px
        local liveMode = (ns.db and ns.db.tweaks and ns.db.tweaks.liveZoneArt and not ns.db.tweaks.performance)
        if liveMode then
            bakedLive = 1
            bakedWarm = true
        else
            local t = Clamp((r - 1.2) / (1.6 - 1.2), 0, 1)
            bakedLive = floor(t * t * (3 - 2 * t) * 50 + 0.5) / 50
            bakedWarm = r >= 1.2 * 0.85
        end
    end
    ApplyDetail(TEX)

    for _, c in ipairs(cities) do
        local fade = K.CITY_FADE_OF[c.mapID] or K.CITY_FADE
        local a = viewState.satOn and 0 or Smooth(zoomNow, fade[1] * c[2], fade[2] * c[2])
        c[1]:SetAlpha(a)
        c[1]:SetShown(a > 0.003 and c.cull.here ~= false)
        if c.banner then
            local out = om and om.MapCityTitles and om.MapCityTitles[c.mapID] and Smooth(zoomNow, K.BANNER_OUT[1] * c[2], K.BANNER_OUT[2] * c[2]) or 0
            Fade(c.banner, viewState.satOn and 0 or (floor(detailNow * (1 - out) * 50 + 0.5) / 50))
        end
    end

    local m = floor(Smooth(zoomNow, K.MUTE_FADE) * 20) / 20
    local sm = floor(Smooth(zoomNow, K.SEA_FADE) * 20) / 20
    local wo = floor(Smooth(zoomNow, K.WORLD_OUT) * 20) / 20
    local ws = floor(Smooth(zoomNow, K.WORLD_SEA_OUT) * 20) / 20
    local wc = floor(Smooth(zoomNow, K.WORLD_COAST_OUT) * 20) / 20

    if m ~= muted or sm ~= seaNow or wo ~= worldOut or ws ~= worldSea or wc ~= worldCoastOut then
        muted, seaNow, worldOut, worldSea, worldCoastOut = m, sm, wo, ws, wc
        for _, tex in ipairs(worldCoast) do Fade(tex, 1 - wc) end
        local col = 1 - 0.45 * m
        for _, tex in ipairs(backdrop) do
            tex:SetDesaturation(0.8 * m)
            tex:SetVertexColor(col, col * 0.97, col * 0.92)
            Fade(tex, (1 - K.BACK_MUTE * m) * (worldArt[tex] and (1 - wo) or 1))
        end
        for _, tex in ipairs(backdropSea) do
            if worldArt[tex] then
                tex:SetDesaturation(0)
                tex:SetVertexColor(1, 1, 1)
                Fade(tex, 1 - ws)
            else
                tex:SetDesaturation(0.8 * m)
                tex:SetVertexColor(col, col * 0.97, col * 0.92)
                Fade(tex, (1 - K.BACK_MUTE * m) * (1 - sm))
            end
        end
    end
    local landAlpha = viewState.satOn and 0 or m
    for _, tex in ipairs(landFill) do Fade(tex, landAlpha) end

    SetSea(u, v, hu, hv)
    UpdateMinimap(u, v, hu, hv, zoomNow, TEX)
end

function E.RefreshParchmentMode()
    if not built then return end
    muted = -1
    if viewState.lastView then
        E.UpdateView(unpack(viewState.lastView))
        return
    end
    viewState.satOn = IsSatelliteOn()
    local parchmentAll = (ns.db and ns.db.tweaks and ns.db.tweaks.zoneArtAllZooms == true)
    if parchmentAll then
        detailNow = 1
    else
        detailNow = K.DETAIL_HINT[3] * Smooth(zoomNow, K.DETAIL_HINT[1], K.DETAIL_HINT[2]) + (1 - K.DETAIL_HINT[3]) * Smooth(zoomNow, K.DETAIL_FADE)
    end
    ApplyDetail(ns.Media.tex)
end

-- Computes the exact full-continent overview rectangle (union of the continent's zones plus any active
-- flight nodes on that continent) so every flight node, curved flight path, and timer is visible at once.
function E.ContinentOverviewRect(contMapID, extraNodes)
    local cl, cr, ct, cb = E.Rect(contMapID)
    if not (E.IsSafeNum(cl) and E.IsSafeNum(cr) and E.IsSafeNum(ct) and E.IsSafeNum(cb)) then return nil end

    local l, r, t, b
    local kids = C_Map and C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(contMapID, Enum.UIMapType.Zone, true)
    if type(kids) == "table" then
        local slack = 0.015
        for _, info in ipairs(kids) do
            local id = type(info) == "table" and info.mapID
            if E.IsSafeNum(id) then
                local zl, zr, zt, zb = E.Rect(id)
                if E.IsSafeNum(zl) and E.IsSafeNum(zr) and E.IsSafeNum(zt) and E.IsSafeNum(zb)
                    and zl >= cl - slack and zr <= cr + slack and zt >= ct - slack and zb <= cb + slack then
                    l = l and min(l, zl) or zl
                    r = r and max(r, zr) or zr
                    t = t and min(t, zt) or zt
                    b = b and max(b, zb) or zb
                end
            end
        end
    end

    if type(extraNodes) == "table" then
        local pad = 0.03
        for _, node in ipairs(extraNodes) do
            if E.IsSafeNum(node.u) and E.IsSafeNum(node.v)
                and node.u >= cl - pad and node.u <= cr + pad and node.v >= ct - pad and node.v <= cb + pad then
                l = l and min(l, node.u) or node.u
                r = r and max(r, node.u) or node.u
                t = t and min(t, node.v) or node.v
                b = b and max(b, node.v) or node.v
            end
        end
    end

    if not (E.IsSafeNum(l) and E.IsSafeNum(r) and E.IsSafeNum(t) and E.IsSafeNum(b))
        or (r - l) < 0.02 or (b - t) < 0.02 then
        return cl, cr, ct, cb
    end
    local pw, ph = (r - l) * 0.035, (b - t) * 0.035
    return l - pw, r + pw, t - ph, b + ph
end

function E.FreeMinimap()
    for key, tile in pairs(miniTiles) do
        tile:Hide()
        miniTiles[key] = nil
        miniPool[#miniPool + 1] = tile
    end
    for key, t in pairs(lodPieces) do
        t:Hide()
        lodPieces[key] = nil
        lodPool[#lodPool + 1] = t
    end
end

function E.Root() return root end
function E.RouteRoot() return routeRoot end
function E.PinRoot() return pinRoot end

function E.ListZonesForContinent(contMapID)
    local out, seen = {}, {}
    local parent = contMapID or 947
    local kids = C_Map and C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(parent, Enum.UIMapType.Zone, true) or {}
    local cl, cr, ct, cb
    if contMapID then cl, cr, ct, cb = E.Rect(contMapID) end
    local hasCont = E.IsSafeNum(cl) and E.IsSafeNum(cr) and E.IsSafeNum(ct) and E.IsSafeNum(cb)
    for _, info in ipairs(kids) do
        local id = type(info) == "table" and info.mapID
        if E.IsSafeNum(id) and info.name and info.name ~= "" and not seen[id] then
            local zl, zr, zt, zb = E.Rect(id)
            if E.IsSafeNum(zl) and E.IsSafeNum(zr) and E.IsSafeNum(zt) and E.IsSafeNum(zb)
                and (not hasCont or (zl >= cl - 0.015 and zr <= cr + 0.015 and zt >= ct - 0.015 and zb <= cb + 0.015)) then
                seen[id] = true
                out[#out + 1] = { mapID = id, name = info.name, l = zl, r = zr, t = zt, b = zb }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end
