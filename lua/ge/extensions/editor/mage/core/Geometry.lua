-- =============================================================================
-- MaGE - geometry builder
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local S         = require("editor/mage/config/Settings")
local smoothing = S.smoothing
local cr        = S.cr
local roundEnd  = S.roundEnd
local paths     = S.paths
local decal     = S.decal
local meshRoad  = S.meshRoad

local C           = require("editor/mage/core/Common")
local Gate        = require("editor/mage/core/Gate")
local Window      = require("editor/mage/core/Window")
local Modules     = require("editor/mage/core/Modules")
local Ornament    = require("editor/mage/core/Ornament")
local Roof        = require("editor/mage/core/Roof")
local Texture     = require("editor/mage/core/Texture")
local Drops       = require("editor/mage/core/Drops")
local Lanes       = require("editor/mage/core/Lanes")
local levelDir    = C.levelDir
local md5Prefix32 = C.md5Prefix32

-- =============================================================================
-- CURB SIZES
-- =============================================================================

local curb = {height = S.height, strip = S.curbStrip, tip = roundEnd.tipWidth}

local function setCurb(d)
    d            = d or {}
    curb.height  = d.height or S.height
    curb.strip   = d.strip or S.curbStrip
    curb.tip     = d.tip or roundEnd.tipWidth
    curb.angle   = d.angle
    curb.exposed = d.exposed
end

local curbLimits = {height = {0.02, 2.0}, strip = {0.02, 2.0}, angle = {0.0, 80.0}, exposed = {0.0, 2.0}, corner = {0.0, 10.0}, tip = {0.05, 5.0}}

local function curbDimsOf(str)
    if type(str) ~= "string" or str == "" then return nil end
    local ok, d = pcall(jsonDecode, str)
    if not ok or type(d) ~= "table" then return nil end
    local out = {}
    for k, l in pairs(curbLimits) do
        local v = tonumber(d[k])
        if v then out[k] = clamp(v, l[1], l[2]) end
    end
    return next(out) and out or nil
end

local function profileOf(name, fallback)
    local p = S.curbProfiles[name] or S.curbProfiles[fallback]
    if not (curb.angle or curb.exposed) or name == "flat" then return p end
    return {angle = curb.angle or p.angle, exposed = curb.exposed or p.exposed}
end

-- =============================================================================
-- STATE
-- =============================================================================

local styleFile = C.styleFile

local faceTurn = math.cos(math.rad(30.0))
local capGap   = 0.02
local legSink  = 0.03
local legTol   = 0.003
local doorTrim = 0.12
local doorDeep = 0.3
local doorBody = 0.45
local framePad = 0.06
local mrState  = {turnScale = 1.0, up = nil, curbMat = nil, wallStyle = nil,
                  curbBand0 = false, orient = false, vBase = 0.0, bkey = nil, level = nil}

local mr       = {}
local features = {}

local parkReach = 3.0
local parkGrade = 0.15
local parkProbe = 0.5
local holeIn    = 0.002
local parkBury  = 0.3
mr.parks        = {}
mr.entryList    = {}
mr.dropLog      = {}

local stylePath = ""
local styleCfg  = nil
local styleErr  = nil

local curbKey, walkKey = nil, nil

-- =============================================================================
-- STYLES
-- =============================================================================

local function loadStyles()
    styleCfg, styleErr = nil, nil
    local dir          = levelDir()
    if not dir then styleErr = "no level loaded" return end
    stylePath  = C.stylePathIn(dir)
    local data = C.readStyles(stylePath)
    if not data then
        styleErr = "no styles config in this level"
        return
    end
    if data.version ~= 1 then styleErr = "styles config version must be 1" return end
    styleCfg = data

end

local function orderedStyleNames(axis)
    local styles = styleCfg and styleCfg[axis] and styleCfg[axis].styles
    return tableKeysSorted(styles or {})
end

local function weightedPick(axis, weights, names, key)
    local total = 0
    for _, nm in ipairs(names) do total = total + (weights[nm] or 0) end
    if total <= 0 then
        local pin = styleCfg and styleCfg[axis] and styleCfg[axis].default
        if pin and weights[pin] then return pin end
        return names[1]
    end
    local seed = (styleCfg and styleCfg.seed) or 20260812
    local raw  = tostring(seed) .. "|" .. axis .. "|" .. tostring(key)
    local r    = md5Prefix32(raw) % total
    for _, nm in ipairs(names) do
        r = r - (weights[nm] or 0)
        if r < 0 then return nm end
    end
    return names[#names]
end

local function resolveStyle(road)
    local key        = road.styleKey or road.seed or road.persistentId or road.name or tostring(road.id)
    local curb, walk = road.curb or road.groupCurb, road.walk or road.groupWalk

    if not curb then
        local names, weights = {}, {}
        for _, nm in ipairs(orderedStyleNames("curb")) do
            local st = styleCfg.curb.styles[nm]
            if st.sequence == nil then
                names[#names + 1] = nm
                weights[nm] = st.weight or 0
            end
        end
        if #names > 0 then curb = weightedPick("curb", weights, names, key) end
    end

    if not walk then

        local names, weights = {}, {}
        for _, nm in ipairs(orderedStyleNames("walk")) do
            local st = styleCfg.walk.styles[nm]
            if st.material then
                names[#names + 1] = nm
                weights[nm] = st.weight or 0
            end
        end
        if #names > 0 then walk = weightedPick("walk", weights, names, key) end
    end

    return curb, walk
end

local rawStyles = {map = {}, n = 0}

function mr.rawStyle(key)
    if not key then return nil end
    local hit = rawStyles.map[key]
    if hit == nil then
        hit = Texture.raw(key, S.buildingArchitect.tile) or false
        if hit and mr.batMat then
            local mat = mr.batMat(hit.material)
            if not mat then hit = false else hit.material = mat end
        end
        if hit and hit.tint then hit.base, hit.material = hit.material, Texture.tintName(hit.tint, hit.material) end
        if rawStyles.n >= 512 then rawStyles.map, rawStyles.n = {}, 0 end
        rawStyles.map[key], rawStyles.n = hit, rawStyles.n + 1
    end
    return hit or nil
end

function mr.styleFor(key, axis)
    if not key then return nil end
    local raw = mr.rawStyle(key)
    if raw then return raw end
    local own = styleCfg and styleCfg[axis] and styleCfg[axis].styles
    if own and own[key] then return own[key] end
    for _, ax in ipairs(Texture.kinds) do
        local styles = styleCfg and styleCfg[ax] and styleCfg[ax].styles
        local st     = styles and styles[key]
        if ax ~= axis and st and st.material then return st end
    end
    return nil
end

local function curbStyle()
    return mr.styleFor(curbKey, "curb")
end

local function curbMaterialName()
    if mrState.curbMat then return mrState.curbMat end
    local st = curbStyle()
    if st and st.material then return st.material end
    return styleCfg and styleCfg.curb and styleCfg.curb.material or nil
end

function mr.wallMaterialFor(key)
    local st = mr.styleFor(key, "wall")
    if st and st.material then return st.material end
    return nil
end

function mr.meshCurb(road)
    local tagged = mr.wallMaterialFor(road and road.wall)
    if tagged then return tagged end
    local curb = styleCfg and styleCfg.curb
    return (curb and (curb.meshroadMaterial or curb.material)) or nil
end

local function heaviestStyle(axis)
    local styles      = styleCfg and styleCfg[axis] and styleCfg[axis].styles
    local best, bestW = nil, -1
    for k, st in pairs(styles or {}) do
        if st.sequence == nil then
            local w = st.weight or 0
            if w > bestW or (w == bestW and best and k < best) then
                best, bestW = k, w
            end
        end
    end
    return best
end

function mr.walkStyle()
    local st = mr.styleFor(walkKey, "walk")
    if st and st.material then return st end
    local styles = styleCfg and styleCfg.walk and styleCfg.walk.styles
    local fb     = heaviestStyle("walk")
    local fbSt   = fb and styles and styles[fb]
    if fbSt and fbSt.material then return fbSt end
    return nil
end

local function walkMaterialName()
    local st = mr.walkStyle()
    return st and st.material or nil
end

local function matScale(name)
    local def = styleCfg and styleCfg.defaultScale or 2.5
    local m   = name and styleCfg and styleCfg.materials and styleCfg.materials[name]
    local sc  = m and m.scale
    if sc then return sc[1], sc[2] end
    return def, def
end

function mr.styleScale(st, matName)
    local sc = st and st.scale
    if sc then return sc[1], sc[2] end
    return matScale(matName)
end

function mr.walkScale()
    return mr.styleScale(mr.walkStyle(), walkMaterialName())
end

function mr.curbScale()
    if mrState.curbMat then
        return mr.styleScale(mrState.wallStyle, mrState.curbMat)
    end
    return mr.styleScale(curbStyle(), curbMaterialName())
end

local function curbBottomUV(uvx, sVal)
    local su, sv = mr.curbScale()
    return uvx / su + 0.5, sVal / sv + 0.5
end

local function curbAtlas()
    local name = curbMaterialName()
    local m    = name and styleCfg and styleCfg.materials and styleCfg.materials[name]
    local key  = m and m.atlas
    if not key then return nil end
    return (styleCfg.atlases or {})[key] or S.defaultAtlas
end

local function curbBand()
    if mrState.curbBand0 then return 0 end
    local styles = styleCfg and styleCfg.curb and styleCfg.curb.styles
    local st     = styles and curbKey and styles[curbKey]
    if st and st.band then return st.band end
    local fb   = heaviestStyle("curb")
    local fbSt = fb and styles and styles[fb]
    if fbSt and fbSt.band then return fbSt.band end
    return 0
end

local function rowSpan(rows, k)
    return rows[1] + clamp(k, 0.0, 1.0) * (rows[2] - rows[1])
end

local function curbBandV(atlas, row)
    local band = curbBand() % atlas.bands
    local v    = (band * atlas.bandPx + row) / (atlas.bands * atlas.bandPx)
    if atlas.originTop ~= false then return 1.0 - v end
    return v
end

local function curbU(s)
    local atlas  = curbAtlas()
    local su, sv = mr.curbScale()
    if not atlas then return s / su + 0.5 end
    local sc = atlas.uScale or sv
    return s / sc + 0.5
end

local function curbTopV(w)
    local atlas = curbAtlas()
    if not atlas then
        local _, sv = mr.curbScale()
        return (w - curb.strip) / sv + 0.5
    end
    local k = (curb.strip > 1e-9) and (w / curb.strip) or 0.0
    if atlas.paintOn == "top" then
        return curbBandV(atlas, rowSpan(atlas.paintRows, k))
    end
    return curbBandV(atlas, rowSpan(atlas.plainSlice or atlas.plainRows, k))
end

local function curbFaceV(depth)
    local atlas = curbAtlas()
    if not atlas then
        local _, sv = mr.curbScale()
        return 0.5 - (depth + mrState.vBase) / sv
    end
    local k = (curb.height > 1e-9) and (depth / curb.height) or 0.0
    if atlas.paintOn == "top" then
        return curbBandV(atlas, rowSpan(atlas.plainRows, k))
    end
    return curbBandV(atlas, rowSpan({atlas.paintRows[1], atlas.plainRows[2]}, k))
end

local function walkUV(localX, s)
    local su, sv = mr.walkScale()
    return localX / su + 0.5, s / sv + 0.5
end

-- =============================================================================
-- SMOOTHING
-- =============================================================================

local function crKnots(p0, p1, p2, p3)
    if cr.alpha <= 0.0 then return nil end
    local lens  = {(p1 - p0):length(), (p2 - p1):length(), (p3 - p2):length()}
    local ref   = math.max(lens[1], lens[2], lens[3])
    local floor = cr.minSpan
    if ref > 0.0 then floor = math.max(cr.minSpan, ref * cr.dupFrac) end
    local t = {0.0}
    for i = 1, 3 do
        local L = lens[i]
        if L <= cr.dupEps then L = floor end
        t[#t + 1] = t[#t] + L ^ cr.alpha
    end
    return t
end

local function knotF(ta, tb, u)
    if tb - ta < 1e-12 then return 1.0 end
    return (u - ta) / (tb - ta)
end

local function knotMix(c0, c1, c2, c3, f1, f2, f3, g1, g2)
    local a1 = c0 * (1.0 - f1) + c1 * f1
    local a2 = c1 * (1.0 - f2) + c2 * f2
    local a3 = c2 * (1.0 - f3) + c3 * f3
    local b1 = a1 * (1.0 - g1) + a2 * g1
    local b2 = a2 * (1.0 - g2) + a3 * g2
    return b1 * (1.0 - f2) + b2 * f2
end

local function crPoint(p0, p1, p2, p3, t, kn)
    if not kn then
        local t2 = t * t
        local t3 = t2 * t
        return (p1 * 2.0
                + (p2 - p0) * t
                + (p0 * 2.0 - p1 * 5.0 + p2 * 4.0 - p3) * t2
                + (p1 * 3.0 - p0 - p2 * 3.0 + p3) * t3) * 0.5
    end
    local k0, k1, k2, k3 = kn[1], kn[2], kn[3], kn[4]
    local u              = k1 + (k2 - k1) * t
    local f1             = knotF(k0, k1, u)
    local f2             = knotF(k1, k2, u)
    local f3             = knotF(k2, k3, u)
    local g1             = knotF(k0, k2, u)
    local g2             = knotF(k1, k3, u)
    if type(p0) == "number" then return knotMix(p0, p1, p2, p3, f1, f2, f3, g1, g2) end
    return vec3(knotMix(p0.x, p1.x, p2.x, p3.x, f1, f2, f3, g1, g2), knotMix(p0.y, p1.y, p2.y, p3.y, f1, f2, f3, g1, g2),
                knotMix(p0.z, p1.z, p2.z, p3.z, f1, f2, f3, g1, g2))
end

local function sampleTs(p0, p1, p2, p3, spacing, kn, limit)
    local segLen = (p2 - p1):length()

    local dense = math.max(16, math.min(256, math.floor(segLen / 0.05)))
    local pts   = {}
    for i = 0, dense do
        pts[i + 1] = crPoint(p0, p1, p2, p3, i / dense, kn)
    end

    local ts, accD, accA, prevDir = {}, 0.0, 0.0, nil
    for i = 1, dense do
        local d   = pts[i + 1] - pts[i]
        local dl  = d:length()
        accD      = accD + dl
        local cur = (dl > 1e-9) and (d / dl) or nil
        if prevDir and cur then
            accA = accA + math.deg(math.acos(clamp(prevDir:dot(cur), -1.0, 1.0)))
        end
        if cur then prevDir = cur end
        if i == dense or accD >= spacing or accA >= limit * mrState.turnScale then
            if i == dense and #ts > 0 and accD < spacing * smoothing.minTail then ts[#ts] = nil end
            ts[#ts + 1] = i / dense
            accD, accA = 0.0, 0.0
        end
    end
    return ts
end

local tsMemo = {map = {}, n = 0, most = 20000}

local function segmentTValues(p0, p1, p2, p3, spacing, kn, maxTurnDeg)
    local limit  = maxTurnDeg or smoothing.maxTurnDeg
    local segLen = (p2 - p1):length()
    if limit >= 180.0 then
        local steps = math.max(1, round(segLen / spacing))
        local ts    = {}
        for s = 1, steps do ts[s] = s / steps end
        return ts
    end
    local key = string.format("%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g|%.17g,%.17g,%.17g",
                              p0.x, p0.y, p0.z, p1.x, p1.y, p1.z, p2.x, p2.y, p2.z, p3.x, p3.y, p3.z,
                              spacing, limit * mrState.turnScale, smoothing.minTail)
    if kn then key = key .. string.format("|%.17g,%.17g,%.17g,%.17g", kn[1], kn[2], kn[3], kn[4]) end
    local hit = tsMemo.map[key]
    if hit then return hit end
    if tsMemo.n >= tsMemo.most then tsMemo.map, tsMemo.n = {}, 0 end
    local ts                  = sampleTs(p0, p1, p2, p3, spacing, kn, limit)
    tsMemo.map[key], tsMemo.n = ts, tsMemo.n + 1
    return ts
end

function mr.pinch(stations, tangents, nc, closed)
    local n    = #stations
    local last = closed and 2 * n or n
    local cols = stations[1].cols
    local side = {}
    for k = 1, nc do side[k] = (cols[k].x < 0.0) and -1 or ((cols[k].x > 0.0) and 1 or 0) end
    for _, key in ipairs({"top", "bot"}) do
        local prev = {}
        for k = 1, nc do prev[k] = stations[1][key][k] end
        for j = 2, last do
            local i, h = (j - 1) % n + 1, (j - 2) % n + 1
            local t    = tangents[i] + tangents[h]
            local back = {}
            for k = 1, nc do
                local q = stations[i][key][k]
                if q and prev[k] and (q.x - prev[k].x) * t.x + (q.y - prev[k].y) * t.y < -1e-6 then back[side[k]] = true end
            end
            for k = 1, nc do
                local q = stations[i][key][k]
                if q and prev[k] and back[side[k]] then
                    q                   = vec3(prev[k].x, prev[k].y, q.z)
                    stations[i][key][k] = q
                end
                prev[k] = q
            end
            if j > n + 1 and not next(back) then break end
        end
    end
end

function mr.cross2(a, b, c, d)
    local rx, ry = b.x - a.x, b.y - a.y
    local sx, sy = d.x - c.x, d.y - c.y
    local den    = rx * sy - ry * sx
    if math.abs(den) < 1e-12 then return nil end
    local t = ((c.x - a.x) * sy - (c.y - a.y) * sx) / den
    local u = ((c.x - a.x) * ry - (c.y - a.y) * rx) / den
    if t < -1e-6 or t > 1.0 + 1e-6 or u < -1e-6 or u > 1.0 + 1e-6 then return nil end
    return a.x + rx * t, a.y + ry * t
end

function mr.unfold(stations, nc, closed)
    local n = #stations
    local function at(i)
        if closed then return (i - 1) % n + 1 end
        return (i >= 1 and i <= n) and i or nil
    end
    local function turned(ax, ay, bx, by)
        local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
        return la > 1e-6 and lb > 1e-6 and (ax * bx + ay * by) / (la * lb) < smoothing.unfoldCos
    end
    for _, key in ipairs({"top", "bot"}) do
        for k = 1, nc do
            local function pos(i)
                local j = at(i)
                return j and stations[j][key][k] or nil
            end
            local function same(p, q) return p and q and math.abs(p.x - q.x) + math.abs(p.y - q.y) < 1e-6 end
            local function put(i, x, y)
                local q = pos(i)
                if q then stations[at(i)][key][k] = vec3(x, y, q.z) end
            end
            local a = closed and 1 or 2
            while a <= n do
                local b = a
                if same(pos(a), pos(a + 1)) and not same(pos(a), pos(a - 1)) then
                    while b - a < n - 2 and same(pos(b), pos(b + 1)) do b = b + 1 end
                    local P, q1, q2 = pos(a), pos(b + 1), pos(b + 2)
                    local c         = b + 2
                    while q2 and same(q1, q2) and c - b < n - 2 do c, q2 = c + 1, pos(c + 1) end
                    local reach = stations[at(a)].hw * smoothing.unfoldReach
                    if P and q1 and pos(a - 1) then
                        local A, B = {P}, {}
                        local len  = 0.0
                        local head = false
                        for i = a - 1, a - n + 2, -1 do
                            local q = pos(i)
                            if not q then head = true break end
                            if len > reach then break end
                            if not same(q, A[#A]) then
                                len       = len + math.sqrt((q.x - A[#A].x) ^ 2 + (q.y - A[#A].y) ^ 2)
                                A[#A + 1] = q
                            end
                        end
                        head = head and len < stations[at(a)].hw
                        local hit
                        local steps = {0}
                        if q2 then
                            local dx, dy = q1.x - q2.x, q1.y - q2.y
                            local dl     = math.sqrt(dx * dx + dy * dy)
                            local ext    = 2.0 * math.sqrt((P.x - q1.x) ^ 2 + (P.y - q1.y) ^ 2) + 1.0
                            B[1]         = {x = q1.x + dx / dl * ext, y = q1.y + dy / dl * ext}
                            len          = 0.0
                            for i = b + 1, b + n - 2 do
                                local q = pos(i)
                                if not q or len > reach then break end
                                if #B == 1 or not same(q, B[#B]) then
                                    if #B > 1 then len = len + math.sqrt((q.x - B[#B].x) ^ 2 + (q.y - B[#B].y) ^ 2) end
                                    B[#B + 1], steps[#steps + 1] = q, i
                                end
                            end
                            for jb = 1, #B - 1 do
                                for ja = 1, #A - 1 do
                                    local x, y = mr.cross2(A[ja], A[ja + 1], B[jb], B[jb + 1])
                                    if x and (not hit or ja + jb < hit.ja + hit.jb) then hit = {x = x, y = y, ja = ja, jb = jb} end
                                end
                            end
                        end
                        if hit and math.abs(hit.x - P.x) + math.abs(hit.y - P.y) > smoothing.unfoldMin then
                            local m, i, last = 1, a, P
                            while a - i <= n - 2 do
                                local q = pos(i)
                                if not q then break end
                                if not same(q, last) then m, last = m + 1, q end
                                if m > hit.ja then break end
                                put(i, hit.x, hit.y)
                                i = i - 1
                            end
                            for j = a + 1, (hit.jb >= 2) and steps[hit.jb] or b do put(j, hit.x, hit.y) end
                        elseif not hit and head and q2 and turned(q1.x - P.x, q1.y - P.y, q2.x - q1.x, q2.y - q1.y) then
                            for j = 1, b do put(j, q1.x, q1.y) end
                        end
                    end
                end
                a = b + 1
            end
        end
    end
end

local function smoothPath(points, spacing)
    local n = #points
    if n < 3 or spacing <= 0 then
        local out = {}
        for i = 1, n do out[i] = vec3(points[i]) end
        return out
    end

    local padded = {points[1] * 2.0 - points[2]}
    for i = 1, n do padded[#padded + 1] = points[i] end
    padded[#padded + 1] = points[n] * 2.0 - points[n - 1]

    local result = {vec3(points[1])}
    for i = 2, #padded - 2 do
        local p0, p1, p2, p3 = padded[i - 1], padded[i], padded[i + 1], padded[i + 2]
        if (p2 - p1):length() >= 1e-6 then
            local kn = crKnots(p0, p1, p2, p3)
            for _, t in ipairs(segmentTValues(p0, p1, p2, p3, spacing, kn)) do
                result[#result + 1] = crPoint(p0, p1, p2, p3, t, kn)
            end
        end
    end
    return result
end

local function resampleTangents(points, sec, spacing)
    if not sec or #sec ~= #points or #points < 3 or spacing <= 0 then return nil end
    local n      = #points
    local padded = {points[1] * 2.0 - points[2]}
    for i = 1, n do padded[#padded + 1] = points[i] end
    padded[#padded + 1] = points[n] * 2.0 - points[n - 1]

    local out = {sec[1]}
    for i = 2, #padded - 2 do
        local p0, p1, p2, p3 = padded[i - 1], padded[i], padded[i + 1], padded[i + 2]
        if (p2 - p1):length() >= 1e-6 then
            local ta, tb = sec[i - 1], sec[i]
            local kn     = crKnots(p0, p1, p2, p3)
            for _, t in ipairs(segmentTValues(p0, p1, p2, p3, spacing, kn)) do
                if not ta or not tb then
                    out[#out + 1] = (t > 0.999) and tb or false
                else
                    local v = ta * (1.0 - t) + tb * t
                    out[#out + 1] = (v:length() > 1e-9) and v:normalized() or tb
                end
            end
        end
    end
    return out
end

mr.depthRingKeys = {}

function mr.ringKey(v)
    return string.format("%.4f,%.4f,%.4f", v.x, v.y, v.z)
end

function mr.pchipSlope(h0, h1, d0, d1, d2)
    if h0 <= 1e-9 or h1 <= 1e-9 then return 0.0 end
    local s0, s1 = (d1 - d0) / h0, (d2 - d1) / h1
    if s0 * s1 <= 0.0 then return 0.0 end
    local w0, w1 = 2.0 * h1 + h0, h1 + 2.0 * h0
    return (w0 + w1) / (w0 / s0 + w1 / s1)
end

function mr.depthHermite(d1, d2, m1, m2, span, f)
    local f2 = f * f
    local f3 = f2 * f
    return (2.0 * f3 - 3.0 * f2 + 1.0) * d1 + (f3 - 2.0 * f2 + f) * span * m1
              + (3.0 * f2 - 2.0 * f3) * d2 + (f3 - f2) * span * m2
end

local function smoothWidths(points, widths, spacing, depths, maxTurnDeg, depthStep, cyclic)
    local n = #points
    if n < 3 or spacing <= 0 then
        local op, ow, od = {}, {}, (depths and {} or nil)
        for i = 1, n do
            op[i] = vec3(points[i]); ow[i] = widths[i]
            if od then od[i] = depths[i] end
        end
        return op, ow, od
    end

    local pp = {cyclic and points[n - 1] or (points[1] * 2.0 - points[2])}
    local pw = {cyclic and widths[n - 1] or widths[1]}
    local pd = depths and {depths[1]} or nil
    for i = 1, n do
        pp[#pp + 1] = points[i]
        pw[#pw + 1] = widths[i]
        if pd then pd[#pd + 1] = depths[i] end
    end
    pp[#pp + 1] = cyclic and points[2] or (points[n] * 2.0 - points[n - 1])
    pw[#pw + 1] = cyclic and widths[2] or widths[n]
    if pd then pd[#pd + 1] = depths[n] end

    local rp, rw = {vec3(points[1])}, {widths[1]}
    local rd     = depths and {depths[1]} or nil
    for i = 2, #pp - 2 do
        local p0, p1, p2, p3 = pp[i - 1], pp[i], pp[i + 1], pp[i + 2]
        local w0, w1, w2, w3 = pw[i - 1], pw[i], pw[i + 1], pw[i + 2]
        if (p2 - p1):length() >= 1e-6 then
            local kn   = crKnots(p0, p1, p2, p3)
            local ts   = segmentTValues(p0, p1, p2, p3, spacing, kn, maxTurnDeg)
            local segP = {}
            if rd then
                local d0, d1, d2, d3 = pd[i - 1], pd[i], pd[i + 1], pd[i + 2]
                local h1             = (p2 - p1):length()
                local m1             = mr.pchipSlope((p1 - p0):length(), h1, d0, d1, d2)
                local m2             = mr.pchipSlope(h1, (p3 - p2):length(), d1, d2, d3)
                local function segDepths(tl)
                    local ps, acc, run, prev = {}, {}, 0.0, p1
                    for k, t in ipairs(tl) do
                        ps[k]  = crPoint(p0, p1, p2, p3, t, kn)
                        run    = run + (ps[k] - prev):length()
                        acc[k] = run
                        prev   = ps[k]
                    end
                    local dv = {}
                    for k, t in ipairs(tl) do
                        dv[k] = mr.depthHermite(d1, d2, m1, m2, run, (run > 1e-12) and (acc[k] / run) or t)
                    end
                    return ps, dv
                end
                local segD
                segP, segD = segDepths(ts)
                if depthStep and math.abs(d2 - d1) > depthStep then
                    local baseT = {}
                    for _, t in ipairs(ts) do baseT[t] = true end
                    for _ = 1, 10 do
                        local grown, tPrev, vPrev = {}, 0.0, d1
                        for k, t in ipairs(ts) do
                            if math.abs(segD[k] - vPrev) > depthStep and t - tPrev > 1e-4 then
                                grown[#grown + 1] = (tPrev + t) * 0.5
                            end
                            grown[#grown + 1] = t
                            tPrev, vPrev = t, segD[k]
                        end
                        if #grown == #ts then break end
                        ts         = grown
                        segP, segD = segDepths(ts)
                    end
                    for k, t in ipairs(ts) do
                        if not baseT[t] then mr.depthRingKeys[mr.ringKey(segP[k])] = true end
                    end
                end
                for k = 1, #segD do rd[#rd + 1] = segD[k] end
            else
                for k, t in ipairs(ts) do segP[k] = crPoint(p0, p1, p2, p3, t, kn) end
            end
            for k, t in ipairs(ts) do
                rp[#rp + 1] = segP[k]
                rw[#rw + 1] = crPoint(w0, w1, w2, w3, t, kn)
            end
        end
    end
    return rp, rw, rd
end

-- =============================================================================
-- TANGENTS
-- =============================================================================

local function terrainZ(x, y, fallback)
    local h = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if h then return h end
    return fallback or 0.0
end

local surf = {on = false, cache = {}, off = {}}
local land = {most = 16, same = 0.001, near = 0.05, step = 0.01, under = 0.5}

mr.prefabSeen = {rev = -1, ok = {}}

function mr.prefabOk(o)
    local file = tostring(o:getField("filename", 0) or "")
    if file == "" then return false end
    local seen = mr.prefabSeen
    if seen.rev ~= C.fileRev then seen.rev, seen.ok = C.fileRev, {} end
    if seen.ok[file] then return true end
    local ok = C.exists(C.lead(file)) and not C.late(file)
    if ok then seen.ok[file] = true end
    return ok
end

function mr.prefabKids(o)
    return mr.prefabOk(o) and o:getChildrenObjectIds() or {}
end

function mr.surfaceBegin()
    if surf.on then return end
    surf.on, surf.cache, surf.off = true, {}, {}
    if mr.deckAt then mr.deckAt() end
    local function off(o)
        o:disableCollision()
        surf.off[#surf.off + 1] = o
    end
    local forest = core_forest.getForestObject()
    if forest then off(forest) end
    local prefixes = {mr.daePrefix}
    for _, pre in ipairs(mr.legacyPrefixes or {}) do prefixes[#prefixes + 1] = pre end
    for _, nm in ipairs(scenetree.findClassObjects("TSStatic") or {}) do
        for _, pre in ipairs(prefixes) do
            if nm:startswith(pre) then
                local o = scenetree.findObject(nm)
                if o then off(o) end
                break
            end
        end
    end
    for _, nm in ipairs(scenetree.findClassObjects("Prefab") or {}) do
        local o = nm:startswith(mr.daePrefix) and scenetree.findObject(nm)
        for _, id in ipairs(o and mr.prefabKids(o) or {}) do
            local c = scenetree.findObjectById(id)
            if c then off(c) end
        end
    end
end

function mr.surfaceEnd()
    if not surf.on then return end
    for _, o in ipairs(surf.off) do o:enableCollision() end
    surf.on, surf.cache, surf.off = false, {}, {}
end

local function surfaceHit(x, y, z)
    local key = string.format("%.2f,%.2f,%.2f", x, y, z)
    local hit = surf.cache[key]
    if hit == nil then
        local res  = castRay(vec3(x, y, z + decal.surfUp), vec3(x, y, z - decal.surfDown), true, false)
        hit        = (res and res.norm.z >= decal.surfMinNz) and res.pt.z or false
        local deck = mr.deckAt and mr.deckAt(x, y, z + decal.surfUp, z - decal.surfDown)
        if deck and (not hit or deck > hit) then hit = deck end
        surf.cache[key] = hit
    end
    return hit
end

mr.surfaceHit = surfaceHit

function mr.ownLand(hit, walk)
    local o = hit.obj and scenetree.findObjectById(hit.obj:getID())
    if not o then return false end
    local name = o:getName() or ""
    if name:startswith(mr.partPrefix) then return true end
    local kind = require("editor/mage/modules/Preview").landKind(name) or mr.kindOf(name)
    return kind == "buildings" or (walk and kind == "sidewalks")
end

function mr.landAt(x, y, top, seen, low, walk)
    local from = top
    for k = 1, land.most do
        local hit = castRay(vec3(x, y, from), vec3(x, y, low - land.under), true, false)
        if not hit then return k == 1 and seen or low end
        local z = hit.pt.z
        if z <= low + land.same then return low end
        if z <= seen + land.near and not mr.ownLand(hit, walk) then return z end
        from = z - land.step
        if from <= low then return low end
    end
    return low
end

function mr.surfaceSection(pts, hint, ring)
    local n, hit, w, total = #pts, {}, {}, 0.0
    for i = 1, n do
        local a = (i > 1) and pts[i - 1] or (ring and pts[n]) or pts[i]
        local b = (i < n) and pts[i + 1] or (ring and pts[1]) or pts[i]
        w[i]    = (math.sqrt((pts[i].x - a.x) ^ 2 + (pts[i].y - a.y) ^ 2) + math.sqrt((b.x - pts[i].x) ^ 2 + (b.y - pts[i].y) ^ 2)) / 2.0
        total   = total + w[i]
        hit[i]  = surfaceHit(pts[i].x, pts[i].y, pts[i].z or hint)
    end
    local function joined(i, j) return hit[i] and hit[j] and math.abs(hit[i] - hit[j]) <= decal.surfGap end
    local start = 1
    if ring then
        start = nil
        for i = 1, n do
            local j = (i - 2) % n + 1
            while not hit[j] and j ~= i do j = (j - 2) % n + 1 end
            if hit[i] and not joined(j, i) then start = i break end
        end
        if not start then
            if not hit[1] then return nil end
            local out = {}
            for i = 1, n do out[i] = hit[i] end
            return out
        end
    end
    local best, run = nil, nil
    for k = 0, n - 1 do
        local i = (start + k - 1) % n + 1
        if hit[i] then
            if run and joined(run.last, i) then
                run.last, run.wt, run.sum = i, run.wt + w[i], run.sum + hit[i] * w[i]
            else
                run = {last = i, wt = w[i], sum = hit[i] * w[i], members = {}}
            end
            run.members[i] = true
            local off = math.abs(run.sum / run.wt - hint)
            if not best or run.wt > best.wt or (run.wt == best.wt and off < best.off) then best = run best.off = off end
        end
    end
    if not best or best.wt * 2 < total then return nil end
    local zs = {}
    for i in pairs(best.members) do zs[i] = hit[i] end
    local function step(i, d) return ring and ((i + d - 1) % n + 1) or (i + d) end
    local function flat(a, b) return math.sqrt((pts[a].x - pts[b].x) ^ 2 + (pts[a].y - pts[b].y) ^ 2) end
    local out = {}
    for i = 1, n do
        if zs[i] then
            out[i] = zs[i]
        else
            local near, d = nil, math.huge
            for j in pairs(zs) do
                local dj = math.abs(j - i)
                if ring then dj = math.min(dj, n - dj) end
                if dj < d or (dj == d and j < near) then near, d = j, dj end
            end
            local dir  = (ring and (i - near) % n <= n / 2 or (not ring and i > near)) and -1 or 1
            local back = step(near, dir)
            out[i]     = zs[near]
            if back >= 1 and back <= n and zs[back] and flat(near, back) > 1e-6 then
                local slope = (zs[near] - zs[back]) / flat(near, back)
                slope       = math.max(-decal.surfSlope, math.min(decal.surfSlope, slope))
                out[i]      = zs[near] + slope * flat(i, near)
            end
        end
    end
    return out
end

function mr.computeTangents(points)
    local n   = #points
    local out = {}
    for i = 1, n do
        local a, b
        if i > 1 then
            local d = points[i] - points[i - 1]
            d       = vec3(d.x, d.y, 0)
            if d:length() > 1e-9 then a = d:normalized() end
        end
        if i < n then
            local d = points[i + 1] - points[i]
            d       = vec3(d.x, d.y, 0)
            if d:length() > 1e-9 then b = d:normalized() end
        end
        local d
        if a and b then
            d = a + b
            if d:length() < 1e-9 then d = b end
        else
            d = a or b
        end
        if not d or d:length() < 1e-9 then d = vec3(1, 0, 0) end
        out[i] = d:normalized()
    end
    return out
end

function mr.cumulativeDistances(points)
    local out = {0.0}
    for i = 2, #points do
        out[i] = out[i - 1] + (points[i] - points[i - 1]):length()
    end
    return out
end

function mr.ringTangents(points, tangents)
    if next(mr.depthRingKeys) == nil or #points ~= #tangents then return tangents end
    local n          = #points
    local added, any = {}, false
    for i = 1, n do
        added[i] = mr.depthRingKeys[mr.ringKey(points[i])] == true
        any      = any or added[i]
    end
    if not any then return tangents end
    local dists = mr.cumulativeDistances(points)
    local out   = {}
    for i = 1, n do out[i] = tangents[i] end
    for i = 1, n do
        if added[i] then
            local a, b = i - 1, i + 1
            while a >= 1 and added[a] do a = a - 1 end
            while b <= n and added[b] do b = b + 1 end
            if a >= 1 and b <= n then
                local span = dists[b] - dists[a]
                local f    = (span > 1e-12) and ((dists[i] - dists[a]) / span) or 0.0
                local t    = tangents[a] * (1.0 - f) + tangents[b] * f
                if t:length() > 1e-9 then out[i] = t:normalized() end
            end
        end
    end
    return out
end

function mr.tangents3d(points, closed)
    local out = {}
    for i = 1, #points do out[i] = mr.tangent3d(points, i, closed) end
    return mr.ringTangents(points, out)
end

function mr.tangent3d(points, i, closed)
    local n = #points
    if n < 2 then return vec3(1, 0, 0) end
    local d
    if closed then
        d = points[(i % n) + 1] - points[((i - 2) % n) + 1]
    elseif i == 1 then d = points[2] - points[1]
    elseif i == n then d = points[n] - points[n - 1]
    else d = points[i + 1] - points[i - 1] end
    if d:length() > 1e-9 then return d:normalized() end
    return vec3(1, 0, 0)
end

function mr.upAt(ups, dists, s)
    if not ups or #ups == 0 then return vec3(0, 0, 1) end
    if #ups == 1 or not dists or #dists == 0 then return ups[1] end
    if s <= dists[1] then return ups[1] end
    local lim = math.min(#dists, #ups)
    for i = 2, lim do
        if s <= dists[i] then
            local span = dists[i] - dists[i - 1]
            local f    = (span <= 1e-9) and 0.0 or ((s - dists[i - 1]) / span)
            local v    = ups[i - 1] * (1.0 - f) + ups[i] * f
            if v:length() > 1e-6 then return v:normalized() end
            return ups[i]
        end
    end
    return ups[lim]
end

-- =============================================================================
-- CORNERS
-- =============================================================================

function mr.xyRadius(a, b, c)
    local ar      = math.abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2.0
    local A, B, C = (b - a):length(), (c - b):length(), (c - a):length()
    if ar < 1e-12 or A < 1e-9 or B < 1e-9 then return math.huge end
    return A * B * C / (4.0 * ar)
end

function mr.dedupe(points, widths, depths)
    local op = {points[1]}
    local ow = {widths[1]}
    local od = depths and {depths[1]} or nil
    for i = 2, #points do
        if (points[i] - op[#op]):length() > 1e-6 then
            op[#op + 1] = points[i]
            ow[#ow + 1] = widths[i]
            if od then od[#od + 1] = depths[i] end
        end
    end
    return op, ow, od
end

function mr.sharpPath(pts, ws, step, loop)
    local n = #pts
    local function dir(a, b)
        local d = vec3(b.x - a.x, b.y - a.y, 0)
        return (d:length() > 1e-9) and d:normalized() or nil
    end
    local out, ow, ot, om, cut = {}, {}, {}, {}, {}
    for i = 1, n do
        local prev   = (i > 1) and pts[i - 1] or (loop and pts[n - 1]) or nil
        local nxt    = (i < n) and pts[i + 1] or (loop and pts[2]) or nil
        local d1, d2 = prev and dir(prev, pts[i]), nxt and dir(pts[i], nxt)
        cut[i]       = (d1 and d2) and ws[i] / 2.0 * math.sqrt(math.max(0.0, 1.0 - d1:dot(d2)) / math.max(1e-6, 1.0 + d1:dot(d2))) or 0.0
    end
    for i = 1, n do
        local prev   = (i > 1) and pts[i - 1] or (loop and pts[n - 1]) or nil
        local nxt    = (i < n) and pts[i + 1] or (loop and pts[2]) or nil
        local d1, d2 = prev and dir(prev, pts[i]), nxt and dir(pts[i], nxt)
        local t      = (d1 and d2) and (d1 + d2) or d1 or d2 or vec3(1, 0, 0)
        if t:length() < 1e-6 then t = d2 or d1 end
        local m = (d1 and d2) and 1.0 / math.max(math.sqrt(math.max(0.0, (1.0 + d1:dot(d2)) / 2.0)), S.island.miterMinCos) or 1.0
        out[#out + 1], ow[#ow + 1], ot[#ot + 1], om[#om + 1] = vec3(pts[i]), ws[i], t:normalized(), m
        if i < n then
            local l = (pts[i + 1] - pts[i]):length()
            local k = math.max(1, math.ceil(l / step))
            for j = 1, k - 1 do
                local f = j / k
                if f * l > cut[i] and (1.0 - f) * l > cut[i + 1] then
                    out[#out + 1], ow[#ow + 1], ot[#ot + 1], om[#om + 1] = pts[i] + (pts[i + 1] - pts[i]) * f, ws[i] + (ws[i + 1] - ws[i]) * f, d2 or vec3(1, 0, 0), 1.0
                end
            end
        end
    end
    return out, ow, ot, om
end

function mr.mixedPath(pts, ws, sharpAt, step, loop)
    local n       = #pts
    local P, W, F = {}, {}, {}
    if loop then
        local m, s0 = n - 1, 1
        for i = 1, m do
            if sharpAt[i] then
                s0 = i
                break
            end
        end
        for k = 0, m do
            local i = (s0 - 1 + k) % m + 1
            P[k + 1], W[k + 1], F[k + 1] = pts[i], ws[i], sharpAt[i] == true
        end
    else
        for i = 1, n do P[i], W[i], F[i] = pts[i], ws[i], sharpAt[i] == true end
    end
    local np                 = #P
    local out, ow, corner, a = {}, {}, {}, 1
    for b = 2, np do
        if F[b] or b == np then
            local dp, dw = {}, {}
            if b - a == 1 then
                local l = (P[b] - P[a]):length()
                local k = math.max(1, math.ceil(l / step))
                for j = 0, k do
                    dp[#dp + 1], dw[#dw + 1] = P[a] + (P[b] - P[a]) * (j / k), W[a] + (W[b] - W[a]) * (j / k)
                end
            else
                local rp, rw = {}, {}
                for i = a, b do rp[#rp + 1], rw[#rw + 1] = P[i], W[i] end
                dp, dw = smoothWidths(rp, rw, step)
                dp[1], dp[#dp] = vec3(P[a]), vec3(P[b])
            end
            for j = (#out == 0) and 1 or 2, #dp do out[#out + 1], ow[#ow + 1] = vec3(dp[j]), dw[j] end
            corner[#out] = (b < np or loop) and F[b] or nil
            a            = b
        end
    end
    if loop then corner[1] = F[1] end
    local function dir(p, q)
        local d = vec3(q.x - p.x, q.y - p.y, 0)
        return (d:length() > 1e-9) and d:normalized() or nil
    end
    local no  = #out
    local cut = {}
    for j = 1, no do
        if corner[j] then
            local prev   = out[j - 1] or (loop and out[no - 1])
            local nxt    = out[j + 1] or (loop and out[2])
            local d1, d2 = prev and dir(prev, out[j]), nxt and dir(out[j], nxt)
            cut[j]       = (d1 and d2) and ow[j] / 2.0 * math.sqrt(math.max(0.0, 1.0 - d1:dot(d2)) / math.max(1e-6, 1.0 + d1:dot(d2))) or 0.0
        end
    end
    local keep = {}
    for j = 1, no do
        local ok = true
        if not corner[j] then
            for k, c in pairs(cut) do
                if c > 0 and (out[j] - out[k]):length() < c and math.abs(j - k) <= math.max(2, math.ceil(c / step) + 1) then ok = false end
            end
            if loop and j == no and corner[1] then ok = true end
        end
        keep[j] = ok
    end
    local rp, rw, rt, rm = {}, {}, {}, {}
    for j = 1, no do
        if keep[j] then
            local prev   = out[j - 1] or (loop and out[no - 1]) or nil
            local nxt    = out[j + 1] or (loop and out[2]) or nil
            local d1, d2 = prev and dir(prev, out[j]), nxt and dir(out[j], nxt)
            local t      = (d1 and d2) and (d1 + d2) or d1 or d2 or vec3(1, 0, 0)
            if t:length() < 1e-6 then t = d2 or d1 end
            local m = (corner[j] and d1 and d2) and 1.0 / math.max(math.sqrt(math.max(0.0, (1.0 + d1:dot(d2)) / 2.0)), S.island.miterMinCos) or 1.0
            rp[#rp + 1], rw[#rw + 1], rt[#rt + 1], rm[#rm + 1] = out[j], ow[j], t:normalized(), m
        end
    end
    return rp, rw, rt, rm
end

function mr.lifted(zones, q, ground)
    local best, to = 0.0, ground
    for _, z in ipairs(zones) do
        local dx, dy = q.x - z.at.x, q.y - z.at.y
        local s      = math.abs(dx * z.dir.x + dy * z.dir.y)
        local f      = 1.0 - s / z.reach
        if f > best and dx * dx + dy * dy < (z.reach + decal.flareMax) ^ 2 then best, to = f, z.z end
    end
    return ground + (to - ground) * best
end

function mr.followGround(path, widths, secT, bent, closed)
    local n              = #path
    local p2, w2, s2, m2 = {}, {}, (secT and {} or nil), (bent and {} or nil)
    local function put(p, w, t, m)
        local k = #p2 + 1
        p2[k], w2[k] = p, w
        if s2 then s2[k] = t or false end
        if m2 then m2[k] = m end
    end
    local function split(a, b, wa, wb, ma, mb, depth, ta, tb)
        local dx, dy = b.x - a.x, b.y - a.y
        local len    = math.sqrt(dx * dx + dy * dy)
        local steps  = math.floor(len / smoothing.groundStep)
        if steps < 2 or depth > smoothing.groundDepth then return end
        local za, zb    = terrainZ(a.x, a.y, a.z), terrainZ(b.x, b.y, b.z)
        local worst, at = smoothing.groundTol, nil
        for k = 1, steps - 1 do
            local t   = k / steps
            local off = math.abs(terrainZ(a.x + dx * t, a.y + dy * t, a.z) - (za + (zb - za) * t))
            if off > worst then worst, at = off, t end
        end
        if not at then return end
        local mid = vec3(a.x + dx * at, a.y + dy * at, a.z + (b.z - a.z) * at)
        local wm  = wa + (wb - wa) * at
        local mm  = ma and (ma + (mb - ma) * at)
        local tm  = false
        if ta and tb and ma then
            local s = ta * (ma * (1.0 - at)) + tb * (mb * at)
            local l = math.sqrt(s.x * s.x + s.y * s.y)
            if l > 1e-6 then tm, mm = vec3(s.x / l, s.y / l, 0), l end
        end
        split(a, mid, wa, wm, ma, mm, depth + 1, ta, tm)
        put(mid, wm, tm, mm)
        split(mid, b, wm, wb, mm, mb, depth + 1, tm, tb)
    end
    for i = 1, n do
        put(path[i], widths[i], secT and secT[i], bent and bent[i])
        local j = (i < n) and i + 1 or (closed and 1 or nil)
        if j then split(path[i], path[j], widths[i], widths[j], bent and bent[i], bent and bent[j], 1, secT and secT[i], secT and secT[j]) end
    end
    return p2, w2, s2, m2
end

function mr.notUnder(q, z)
    local t = terrainZ(q.x, q.y, z)
    if t > z and t - z <= decal.groundUp then return t end
    return z
end

function mr.outlineOf(spl)
    if not spl then return nil end
    if spl.ring then return spl.ring, nil end
    local pts, ws = spl.points, spl.widths
    if not pts or #pts < 2 then return nil end
    if spl.source == "meshroad" then
        local keep, rings = {}, mr.depthRingKeys
        for k, v in pairs(mrState) do keep[k] = v end
        local ok, p, w, h = pcall(mr.prepareMeshRoad, spl)
        for k in pairs(mrState) do mrState[k] = nil end
        for k, v in pairs(keep) do mrState[k] = v end
        mr.depthRingKeys = rings
        if ok and p and #p >= 2 then return p, w, h end
        return pts, ws, spl.depths
    end
    local loop = spl.closed or (spl.closed == nil and #pts >= 3 and (pts[1] - pts[#pts]):length() < paths.loopTol)
    if spl.corner == "sharp" then
        local p, w = mr.sharpPath(pts, ws, smoothing.segLen, loop)
        return p, w
    end
    if spl.sharpAt then
        local p, w = mr.mixedPath(pts, ws, spl.sharpAt, smoothing.segLen, loop)
        return p, w
    end
    local p, w = smoothWidths(pts, ws, smoothing.segLen, nil, nil, nil, loop and #pts >= 4)
    return p, w
end

function mr.curve(pts, ws, loop)
    return smoothWidths(pts, ws, smoothing.segLen, nil, nil, nil, loop)
end

function mr.deckPath(pts, ws, ds)
    if not meshRoad.smoothCorners then return pts, ws, ds end
    return smoothWidths(pts, ws, meshRoad.segLen, ds, meshRoad.maxTurnDeg, meshRoad.depthStep)
end

function mr.miterV(path, i, closed, side, cols)
    local n              = #path
    local a, b           = path[i - 1] or (closed and path[n]), path[i + 1] or (closed and path[1])
    local vIn, vOut, any = {}, {}, false
    for k, d in ipairs({a and C.flat(path[i] - a), b and C.flat(b - path[i])}) do
        local l = d and d:length() or 0.0
        local f = l > 1e-9 and side:dot(d) / l or 0.0
        if math.abs(f) > 1e-6 then
            any = true
            for j, col in ipairs(cols) do (k == 1 and vIn or vOut)[j] = f * col.x end
        end
    end
    if any then return vIn, vOut end
end

function mr.vAt(st, c, out, s)
    local off = out and st.vOut or st.vIn
    return s + (off and off[c] or 0.0)
end

function mr.densify(points, widths, depths, spacing, maxTurnDeg)
    local dn, dw = smoothWidths(points, widths, spacing, depths, maxTurnDeg)
    dn, dw       = mr.dedupe(dn, dw, nil)
    return dn, dw
end

function mr.dupSharp(points, widths, depths, sharp)
    local cp, cw, cd = {}, {}, (depths and {} or nil)
    local n          = #points
    for i = 1, n do
        local reps = (i > 1 and i < n and sharp[i]) and 2 or 1
        for _ = 1, reps do
            cp[#cp + 1] = points[i]
            cw[#cw + 1] = widths[i]
            if cd then cd[#cd + 1] = depths[i] end
        end
    end
    return cp, cw, cd
end

function mr.minRadiusRatio(points, widths)
    local worst, at = math.huge, nil
    for i = 2, #points - 1 do
        local hw = ((widths and widths[i]) or 0.0) / 2.0
        if hw > 1e-6 then
            local r = mr.xyRadius(points[i - 1], points[i], points[i + 1]) / hw
            if r < worst then worst, at = r, points[i] end
        end
    end
    return worst, at
end

function mr.sweptRatio(points, widths, depths, spacing, maxTurnDeg)
    if #points < 3 then return math.huge, nil end
    local dense, dwid = smoothWidths(points, widths, spacing, depths, maxTurnDeg)
    return mr.minRadiusRatio(dense, dwid)
end

function mr.relaxTightCorners(points, widths, margin, maxIter)
    local n = #points
    if n < 3 or not widths or #widths == 0 then return points, 0.0, 0 end
    margin          = margin or meshRoad.minRadiusMargin
    maxIter         = maxIter or meshRoad.relaxIters
    local pts, orig = {}, {}
    for i = 1, n do
        pts[i]  = vec3(points[i].x, points[i].y, points[i].z)
        orig[i] = vec3(points[i].x, points[i].y, points[i].z)
    end

    local used = 0
    for _ = 1, maxIter do
        local bad, nbad = {}, 0
        for i = 2, n - 1 do
            local hw = ((i <= #widths) and widths[i] or widths[#widths]) / 2.0
            if hw > 1e-6 and mr.xyRadius(pts[i - 1], pts[i], pts[i + 1]) < hw * margin then
                nbad      = nbad + 1
                bad[nbad] = i
            end
        end
        if nbad == 0 then break end
        local mark = {}
        for _, i in ipairs(bad) do
            for _, j in ipairs({i - 1, i, i + 1}) do
                if j > 1 and j < n then mark[j] = true end
            end
        end
        local upd = {}
        for j in pairs(mark) do
            local mid = (pts[j - 1] + pts[j + 1]) * 0.5
            upd[j]    = vec3(pts[j].x + (mid.x - pts[j].x) * 0.25,
                          pts[j].y + (mid.y - pts[j].y) * 0.25,
                          pts[j].z)
        end
        for j, v in pairs(upd) do pts[j] = v end
        used = used + 1
    end
    local disp = 0.0
    for i = 1, n do
        local d = (pts[i] - orig[i]):length()
        if d > disp then disp = d end
    end
    return pts, disp, used
end

function mr.reparamVertical(orig, moved, widths, depths)
    local function cum(p)
        local s = {0.0}
        for i = 2, #p do
            local dx, dy = p[i].x - p[i - 1].x, p[i].y - p[i - 1].y
            s[i]         = s[i - 1] + math.sqrt(dx * dx + dy * dy)
        end
        return s
    end
    local n = #orig
    if n ~= #moved or n < 2 then return moved, widths, depths end
    local so, sn = cum(orig), cum(moved)
    if so[n] < 1e-9 or sn[n] < 1e-9 then return moved, widths, depths end
    local hasW                = widths ~= nil and #widths == n
    local hasD                = depths ~= nil and #depths == n
    local outP, outW, outD, j = {}, {}, {}, 2
    for i = 1, n do
        local t = sn[i] / sn[n] * so[n]
        while j < n and so[j] < t do j = j + 1 end
        local a, b = j - 1, j
        local span = so[b] - so[a]
        local f    = (span < 1e-12) and 0.0 or ((t - so[a]) / span)
        outP[i]    = vec3(moved[i].x, moved[i].y, orig[a].z + (orig[b].z - orig[a].z) * f)
        if hasW then outW[i] = widths[a] + (widths[b] - widths[a]) * f end
        if hasD then outD[i] = depths[a] + (depths[b] - depths[a]) * f end
    end
    return outP, (hasW and outW or widths), (hasD and outD or depths)
end

function mr.relaxForSweptPath(points, widths, depths, spacing, maxTurnDeg)
    if #points < 3 or not widths or #widths == 0 then
        return points, widths, depths, 0.0, 0, math.huge, nil
    end
    local ratio, at                 = mr.sweptRatio(points, widths, depths, spacing, maxTurnDeg)
    local bP, bW, bD, bDisp, bIters = points, widths, depths, 0.0, 0
    if ratio >= meshRoad.sweptMinRatio then
        return bP, bW, bD, bDisp, bIters, ratio, at
    end
    local wmax = widths[1]
    for _, w in ipairs(widths) do if w > wmax then wmax = w end end
    local dispCap = meshRoad.maxRelaxDisp * (wmax / 2.0)
    local margin  = meshRoad.minRadiusMargin
    for _ = 1, math.max(1, meshRoad.relaxRounds) do
        local relaxed, disp, iters = mr.relaxTightCorners(points, widths, margin)
        if disp > dispCap then break end
        local moved, w, d = mr.reparamVertical(points, relaxed, widths, depths)
        local r, a        = mr.sweptRatio(moved, w, d, spacing, maxTurnDeg)
        if r > ratio then
            bP, bW, bD, bDisp, bIters = moved, w, d, disp, iters
            ratio, at                 = r, a
        end
        if r >= meshRoad.sweptMinRatio then break end
        margin = margin * meshRoad.marginGrowth
    end
    return bP, bW, bD, bDisp, bIters, ratio, at
end

function mr.mitreRun(points, widths, i)
    local n = #points
    if i <= 1 or i >= n then return 0.0 end
    local a      = points[i] - points[i - 1]
    local b      = points[i + 1] - points[i]
    local la, lb = a:length(), b:length()
    if la < 1e-9 or lb < 1e-9 then return 0.0 end
    local cosT = clamp((a.x * b.x + a.y * b.y) / (la * lb), -1.0, 1.0)
    local half = math.min(math.acos(cosT) / 2.0, math.rad(meshRoad.sharpMaxHalfDeg))
    local hw   = ((widths and widths[i]) or 0.0) / 2.0
    return hw * math.tan(half)
end

function mr.mitreFits(points, widths, i)
    local n = #points
    if i <= 1 or i >= n then return false end
    local need = mr.mitreRun(points, widths, i)
    if need <= 0.0 then return true end
    local legs = {{i - 1, (points[i] - points[i - 1]):length()},
                  {i + 1, (points[i + 1] - points[i]):length()}}
    for k = 1, 2 do
        local j, leg = legs[k][1], legs[k][2]
        local other  = 0.0
        if j > 1 and j < n then other = mr.mitreRun(points, widths, j) end
        if need + other > leg * meshRoad.sharpFitHeadroom then return false end
    end
    return true
end

function mr.stripMitreTail(points, widths, heights, mitres, frac)
    local f = frac or meshRoad.miterStripFrac
    local n = #points
    if n < 3 or not mitres or #mitres == 0 or f <= 0.0 then
        return points, widths, heights, 0
    end
    local protect = {}
    for k = 1, #mitres do
        local mp          = mitres[k][1]
        local best, bestD = nil, math.huge
        for i = 1, n do
            local dx, dy = points[i].x - mp.x, points[i].y - mp.y
            local d      = math.sqrt(dx * dx + dy * dy)
            if d < bestD then best, bestD = i, d end
        end
        if best then protect[best] = true end
    end
    local keep = {}
    for i = 1, n do
        local drop = false
        if not protect[i] and i > 1 and i < n then
            for k = 1, #mitres do
                local mp, run = mitres[k][1], mitres[k][2]
                local r       = run * f
                if r > 1e-6 then
                    local dx, dy = points[i].x - mp.x, points[i].y - mp.y
                    if math.sqrt(dx * dx + dy * dy) < r then drop = true; break end
                end
            end
        end
        if not drop then keep[#keep + 1] = i end
    end
    if #keep < 3 or #keep == n then return points, widths, heights, 0 end
    local np, nw, nh = {}, {}, nil
    if heights then nh = {} end
    for k = 1, #keep do
        np[k] = points[keep[k]]
        nw[k] = widths[keep[k]]
        if nh then nh[k] = heights[keep[k]] end
    end
    return np, nw, nh, n - #keep
end

function mr.sharpenCorners(points, widths, depths, spacing, maxTurnDeg, ratio, forced)
    local n     = #points
    local sharp = {}
    for i = 1, n do sharp[i] = (forced and forced[i]) == true end
    if n < 3 then return points, widths, depths, 0, nil end

    local blocked = {}
    for i = 1, n do blocked[i] = false end
    if meshRoad.sharpMiterFit then
        for i = 2, n - 1 do
            if not mr.mitreFits(points, widths, i) then blocked[i] = true end
        end
    end

    local baseDense = #(mr.densify(points, widths, depths, spacing, maxTurnDeg))
    local capDense  = baseDense * meshRoad.sharpMaxGrowth

    for _ = 1, n do
        local cp, cw, cd = mr.dupSharp(points, widths, depths, sharp)
        local dn, dw     = smoothWidths(cp, cw, spacing, cd, maxTurnDeg)
        dn, dw           = mr.dedupe(dn, dw, nil)

        local anyFree = false
        for m = 2, n - 1 do
            if not sharp[m] and not blocked[m] then anyFree = true; break end
        end

        local worst, at = math.huge, nil
        if anyFree then
            for k = 2, #dn - 1 do
                local hw = ((dw and dw[k]) or 0.0) / 2.0
                if hw > 1e-6 then
                    local bestD, near = math.huge, nil
                    for m = 2, n - 1 do
                        if not sharp[m] and not blocked[m] then
                            local d   = dn[k] - points[m]
                            local man = math.abs(d.x) + math.abs(d.y)
                            if man < bestD then bestD, near = man, m end
                        end
                    end
                    if near and (dn[k] - points[near]):length() <= spacing * 3.0 then
                        local r = mr.xyRadius(dn[k - 1], dn[k], dn[k + 1]) / hw
                        if r < worst then worst, at = r, near end
                    end
                end
            end
        end

        if not at or worst >= ratio then break end
        sharp[at] = true
        if baseDense > 0 and #dn > capDense then
            return points, widths, depths, 0, {}
        end
    end

    local count = 0
    for i = 1, n do if sharp[i] then count = count + 1 end end
    if count == 0 then return points, widths, depths, 0, nil end

    local cp, cw, cd = mr.dupSharp(points, widths, depths, sharp)
    local grown      = #(mr.densify(cp, cw, cd, spacing, maxTurnDeg))
    if baseDense > 0 and grown > capDense then
        return points, widths, depths, 0, {}
    end
    local mitres = {}
    for i = 1, n do
        if sharp[i] then
            mitres[#mitres + 1] = {points[i], mr.mitreRun(points, widths, i)}
        end
    end
    return cp, cw, cd, count, nil, mitres
end

-- =============================================================================
-- SIMPLIFY
-- =============================================================================

function mr.ptLineDist(p, a, b)
    local ab = b - a
    local l2 = ab:dot(ab)
    if l2 < 1e-12 then return (p - a):length() end
    local s = clamp((p - a):dot(ab) / l2, 0.0, 1.0)
    return (p - (a + ab * s)):length()
end

function mr.simplifyIndices(points, widths, heights, tol, forced, maxSpan, maxTurnDeg)
    local n = #points
    if n < 3 or tol <= 0 then
        local all = {}
        for i = 1, n do all[i] = i end
        return all
    end

    local turnPrefix = {0.0}
    for k = 2, n - 1 do
        local d0     = points[k] - points[k - 1]
        local d1     = points[k + 1] - points[k]
        local ang    = 0.0
        local l0, l1 = d0:length(), d1:length()
        if l0 > 1e-9 and l1 > 1e-9 then
            ang = math.deg(math.acos(clamp(d0:dot(d1) / (l0 * l1), -1.0, 1.0)))
        end
        turnPrefix[k] = turnPrefix[k - 1] + ang
    end
    turnPrefix[n] = turnPrefix[n - 1] or 0.0

    local function ok(i, j)
        local a, b = points[i], points[j]
        if (b - a):length() > maxSpan then return false end
        if maxTurnDeg < 180.0 and (turnPrefix[j - 1] - turnPrefix[i]) > maxTurnDeg then
            return false
        end
        local span = j - i
        for k = i + 1, j - 1 do
            if forced and forced[k] then return false end
            if mr.ptLineDist(points[k], a, b) > tol then return false end
            local f = (k - i) / span
            if widths then
                if math.abs(widths[k] - (widths[i] + (widths[j] - widths[i]) * f)) > tol then
                    return false
                end
            end
            if heights then
                if math.abs(heights[k] - (heights[i] + (heights[j] - heights[i]) * f)) > tol then
                    return false
                end
            end
        end
        return true
    end

    local keep = {1}
    local i    = 1
    while i < n do
        local best = i + 1
        local j    = i + 2
        while j <= n and ok(i, j) do
            best = j
            j    = j + 1
        end
        keep[#keep + 1] = best
        i = best
    end
    return keep
end

function mr.applySimplify(points, widths, heights, forced)
    if not meshRoad.simplify or #points < 3 then return points, widths, heights end
    local w    = (widths and #widths == #points) and widths or nil
    local h    = (heights and #heights == #points) and heights or nil
    local keep = mr.simplifyIndices(points, w, h, meshRoad.simplifyTol * mrState.turnScale,
                                 forced, meshRoad.simplifyMaxSpan,
                                 meshRoad.simplifyMaxTurnDeg * mrState.turnScale)
    if #keep == #points then return points, widths, heights end
    local np, nw, nh = {}, (w and {} or widths), (h and {} or heights)
    for k, i in ipairs(keep) do
        np[k] = points[i]
        if w then nw[k] = widths[i] end
        if h then nh[k] = heights[i] end
    end
    return np, nw, nh
end

function mr.widthClampRatio()
    local frac  = clamp(meshRoad.minEdgeAdvanceFrac, 0.0, 0.9)
    local guard = meshRoad.widthClampHeadroom / math.max(1e-6, 1.0 - frac)
    return math.max(meshRoad.sweptMinRatio, guard)
end

function mr.clampWidthsToRadius(points, widths, closed, ratio, slope, floorHw)
    local n = #points
    if n < 3 or not widths or #widths ~= n then return widths, 0.0 end
    ratio   = ratio or mr.widthClampRatio()
    slope   = slope or meshRoad.widthLipschitz
    floorHw = floorHw or meshRoad.minHalfWidth

    local hw = {}
    for i = 1, n do
        local a, b, c
        if closed then
            a = points[((i - 2) % n) + 1]; b = points[i]; c = points[(i % n) + 1]
        elseif i == 1 then
            a, b, c = points[1], points[2], points[3]
        elseif i == n then
            a, b, c = points[n - 2], points[n - 1], points[n]
        else
            a, b, c = points[i - 1], points[i], points[i + 1]
        end
        local cap = (ratio > 0) and (mr.xyRadius(a, b, c) / ratio) or math.huge
        hw[i]     = math.max(floorHw, math.min(widths[i] / 2.0, cap))
    end

    local seg = {0.0}
    for i = 2, n do
        local dx, dy = points[i].x - points[i - 1].x, points[i].y - points[i - 1].y
        seg[i]       = math.sqrt(dx * dx + dy * dy)
    end
    local wrap = 0.0
    if closed then
        local dx, dy = points[1].x - points[n].x, points[1].y - points[n].y
        wrap         = math.sqrt(dx * dx + dy * dy)
    end

    for _ = 1, (closed and 3 or 1) do
        for i = 2, n do hw[i] = math.min(hw[i], hw[i - 1] + slope * seg[i]) end
        for i = n - 1, 1, -1 do hw[i] = math.min(hw[i], hw[i + 1] + slope * seg[i + 1]) end
        if closed then
            hw[1] = math.min(hw[1], hw[n] + slope * wrap)
            hw[n] = math.min(hw[n], hw[1] + slope * wrap)
        end
    end

    local out, worst = {}, -math.huge
    for i = 1, n do
        out[i]  = 2.0 * hw[i]
        local d = (widths[i] - out[i]) / 2.0
        if d > worst then worst = d end
    end
    return out, worst
end

function mr.offsetAdvances(points, tangents, offsets, j, i, minFrac)
    local tj, ti = tangents[j], tangents[i]
    local need   = meshRoad.foldGuardEps
    if minFrac and minFrac > 0.0 then
        local dx, dy = points[i].x - points[j].x, points[i].y - points[j].y
        need         = math.max(need, minFrac * math.sqrt(dx * dx + dy * dy))
    end
    for _, s in ipairs({-1.0, 1.0}) do
        local oj, oi = s * offsets[j], s * offsets[i]
        local dx     = (points[i].x - ti.y * oi) - (points[j].x - tj.y * oj)
        local dy     = (points[i].y + ti.x * oi) - (points[j].y + tj.x * oj)
        if dx * tj.x + dy * tj.y <= need then return false end
        if dx * ti.x + dy * ti.y <= need then return false end
    end
    return true
end

function mr.nonFoldingKeep(points, tangents, offsets, closed, forced, minFrac)
    local n = #points
    if n < 3 or not offsets or #offsets ~= n then
        local all = {}
        for i = 1, n do all[i] = i end
        return all
    end
    local keep = {1}
    for i = 2, n do
        local j = keep[#keep]
        if forced and forced[i] then
            while #keep > 1 and not forced[keep[#keep]] and not mr.offsetAdvances(points, tangents, offsets, keep[#keep], i, nil) do
                keep[#keep] = nil
            end
            keep[#keep + 1] = i
        elseif mr.offsetAdvances(points, tangents, offsets, j, i, minFrac) then
            keep[#keep + 1] = i
        elseif i == n and not closed then
            if #keep > 1 and not (forced and forced[j]) then
                keep[#keep] = i
            else
                keep[#keep + 1] = i
            end
        end
    end
    if closed then
        while #keep > 3 and not mr.offsetAdvances(points, tangents, offsets, keep[#keep], keep[1], minFrac) do
            if forced and forced[keep[#keep]] then break end
            keep[#keep] = nil
        end
    end
    return keep
end

function mr.miterScales(points, tangents, closed, radial)
    local n   = #points
    local out = {}
    for i = 1, n do out[i] = 1.0 end
    if not meshRoad.miterComp or n < 3 then return out end
    for i = 1, n do
        if not (radial and radial[i]) then
            local j = closed and ((i % n) + 1) or math.min(i + 1, n)
            if j ~= i then
                local d = points[j] - points[i]
                local L = math.sqrt(d.x * d.x + d.y * d.y)
                if L >= 1e-9 then
                    local cosHalf = (d.x * tangents[i].x + d.y * tangents[i].y) / L
                    if cosHalf > 1e-3 then
                        out[i] = math.min(meshRoad.miterLimit, 1.0 / cosHalf)
                    end
                end
            end
        end
    end
    if not closed then
        out[1] = 1.0
        out[n] = 1.0
    end
    return out
end

function mr.edgeAdvance(points, tangents, i, j, off)
    local ti, tj = tangents[i], tangents[j]
    local ax     = points[i].x - ti.y * off
    local ay     = points[i].y + ti.x * off
    local bx     = points[j].x - tj.y * off
    local by     = points[j].y + tj.x * off
    local dx, dy = bx - ax, by - ay
    return math.min(dx * ti.x + dy * ti.y, dx * tj.x + dy * tj.y)
end

function mr.spanGeometry(points, tangents, widths, i, j)
    local hw = math.max(0.0, math.min(widths[i], widths[j]) / 2.0 - curb.strip)
    if hw <= 1e-6 then return 0.0, 0.0, 0.0, 0.0 end
    local a  = mr.edgeAdvance(points, tangents, i, j, -hw)
    local b  = mr.edgeAdvance(points, tangents, i, j, hw)
    local dz = math.abs(points[j].z - points[i].z)
    return a, b, dz, hw
end

function mr.spanFoldDeg(a, b, dz)
    local lo, hi = a, b
    if lo > hi then lo, hi = b, a end
    if dz < 1e-9 or lo <= 1e-9 or hi <= 1e-9 then return 0.0 end
    return math.deg(math.atan(dz / lo) - math.atan(dz / hi))
end

function mr.walkSplitFracs(n, a, b, dz, hw)
    if n < 2 then return {} end
    local lo, hi = a, b
    if lo > hi then lo, hi = b, a end
    local out = {}
    if hw <= 1e-6 or dz < 1e-9 or lo <= 1e-9 or (hi - lo) <= 1e-9 then
        for i = 1, n - 1 do out[i] = 2.0 * i / n - 1.0 end
        return out
    end
    local R      = hw * (hi + lo) / (hi - lo)
    local K      = dz * R * 2.0 / (hi + lo)
    local phiIn  = math.atan(K / math.max(1e-9, R - hw))
    local phiOut = math.atan(K / (R + hw))
    if math.abs(phiIn - phiOut) < 1e-9 then
        for i = 1, n - 1 do out[i] = 2.0 * i / n - 1.0 end
        return out
    end
    for k = 1, n - 1 do
        local phi = phiIn + (phiOut - phiIn) * k / n
        local x   = K / math.tan(phi) - R
        out[k]    = clamp(x / hw, -0.999, 0.999)
    end
    if a > b then
        for k = 1, #out do out[k] = -out[k] end
    end
    table.sort(out)
    return out
end

-- =============================================================================
-- CROSS SECTION
-- =============================================================================

local function sectionLayout(width, profile, insetOverride, capShrink, height, uvHw, walkFracs, want)
    local hw = width * 0.5
    height   = height or curb.height
    local inset
    if insetOverride == nil then
        inset = math.max(0.0, hw - curb.strip)
    else
        inset = math.max(0.0, math.min(insetOverride, hw))
    end

    local prof    = profileOf(profile, "walk")
    local chamfer = math.min(prof.exposed, height)
    local slopeH  = math.min(math.tan(math.rad(prof.angle)) * chamfer,
                            math.max(0.0, (hw - inset) * 0.9))

    local chX = nil
    if slopeH > 1e-6 and chamfer > 1e-6 then
        chX = hw - slopeH
        if capShrink then
            chX = math.max(inset, math.min(capShrink(slopeH), hw))
        end
    else
        chamfer, slopeH = 0.0, 0.0
    end
    if want then
        local plain = 4 + (walkFracs and #walkFracs or 0)
        if want > plain and not chX then
            chX = hw
        elseif want == plain and chX then
            chX, chamfer, slopeH = nil, 0.0, 0.0
        end
    end

    local useUv   = uvHw ~= nil
    local uvh     = uvHw or hw
    local uvInset = math.max(0.0, uvh - curb.strip)

    local cols = {}

    local function add(x, ux, drop, kind, hasBottom, role)
        cols[#cols + 1] = {x = x, uvx = (useUv and ux or x),
                           drop = drop, kind = kind, bottom = hasBottom, role = role}
    end

    if chX then
        add(-hw, -uvh, chamfer, "chamfer", true, "outer_near")
        add(-chX, -uvh + slopeH, 0.0, "curbtop", false, "outer_near_chamfer")
    else
        add(-hw, -uvh, chamfer, "curbtop", true, "outer_near")
    end
    add(-inset, -uvInset, 0.0, "walk", true, "inner_near")
    if walkFracs then
        for k, f in ipairs(walkFracs) do
            add(inset * f, uvInset * f, 0.0, "walk", false, "walk_" .. k)
        end
    end
    add(inset, uvInset, 0.0, "curbtop", true, "inner_far")
    if chX then
        add(chX, uvh - slopeH, 0.0, "chamfer", false, "outer_far_chamfer")
    end
    add(hw, uvh, chamfer, nil, true, "outer_far")
    return cols, hw, chamfer
end

-- =============================================================================
-- CAPS
-- =============================================================================

local function capEllipseShrink(aOut, bOut, adv)
    return function(sv)
        local aS, bS = aOut - sv, bOut - sv
        if aS <= 1e-6 or bS <= 0.0 or adv >= aS then return 0.0 end
        local r = adv / aS
        return bS * math.sqrt(math.max(0.0, 1.0 - r * r))
    end
end

local function addRoundedEnds(points, tangents, dists, widths, closed,
                              noCapStart, noCapEnd, forceStart, forceEnd)
    local n    = #points
    local caps = {}
    for i = 1, n do caps[i] = false end
    if closed or not (roundEnd.on or forceStart or forceEnd) or n < 2 then
        return points, tangents, dists, widths, caps
    end

    local function fan(idx, direction, force)
        if not (roundEnd.on or force) then return {} end
        local w0 = widths[idx]
        local hw = w0 / 2.0
        if hw <= 1e-6 then return {} end
        if not force and roundEnd.maxWidth and w0 >= roundEnd.maxWidth then return {} end

        local tip      = math.max(curb.tip, 2.0 * curb.strip + 0.01)
        tip            = math.max(1e-4, math.min(tip, w0 * 0.9))
        local thetaMax = math.acos(clamp(tip / w0, -1.0, 1.0))
        local steps    = math.max(1, math.ceil(math.deg(thetaMax)
                                            / math.max(0.5, roundEnd.maxTurnDeg)))

        local aOut = hw * roundEnd.radiusScale
        local bOut = hw
        local aIn  = aOut - curb.strip
        local bIn  = bOut - curb.strip

        local thetas = {}
        for k = 1, steps do thetas[#thetas + 1] = thetaMax * k / steps end
        if aIn > 0.0 and aIn < aOut then
            local thClose = math.asin(clamp(aIn / aOut, -1.0, 1.0))
            if thClose > 1e-4 and thClose < thetaMax - 1e-4 then
                thetas[#thetas + 1] = thClose

                local seen, uniq = {}, {}
                for _, x in ipairs(thetas) do
                    local r = C.roundTo(x, 1e9)
                    if not seen[r] then seen[r] = true; uniq[#uniq + 1] = r end
                end
                table.sort(uniq)
                thetas = uniq
            end
        end

        local minStep     = math.max(2e-3, 0.01 * hw)
        local keep        = {}
        local pAdv, pHalf = 0.0, hw
        for _, th in ipairs(thetas) do
            local adv, half = aOut * math.sin(th), bOut * math.cos(th)
            local dx, dy    = adv - pAdv, half - pHalf
            if math.sqrt(dx * dx + dy * dy) >= minStep then
                keep[#keep + 1] = th
                pAdv, pHalf = adv, half
            end
        end
        if #thetas > 0 and (#keep == 0 or keep[#keep] ~= thetas[#thetas]) then
            if #keep > 0 then keep[#keep] = thetas[#thetas] else keep = {thetas[#thetas]} end
        end
        thetas = keep

        local tan               = tangents[idx]
        local out               = {}
        local arc               = 0.0
        local prevAdv, prevHalf = 0.0, hw
        for _, th in ipairs(thetas) do
            local adv  = aOut * math.sin(th)
            local half = bOut * math.cos(th)

            local inset = 0.0
            if aIn > 1e-6 and bIn > 0.0 and adv < aIn then
                local r = adv / aIn
                inset   = bIn * math.sqrt(math.max(0.0, 1.0 - r * r))
            end
            inset = math.min(half * 0.999, math.max(inset, half * 0.005))

            local dx, dy      = adv - prevAdv, half - prevHalf
            arc               = arc + math.sqrt(dx * dx + dy * dy)
            prevAdv, prevHalf = adv, half

            out[#out + 1] = {
                p   = points[idx] + tan * (direction * adv),
                t   = tan,
                d   = dists[idx] + direction * adv,
                w   = 2.0 * half,
                cap = {inset = inset,
                       uvS    = dists[idx] + direction * arc,
                       shrink = capEllipseShrink(aOut, bOut, adv)},
            }
        end
        return out
    end

    local head = {}
    if not noCapStart then
        local f = fan(1, -1, forceStart)
        for i = #f, 1, -1 do head[#head + 1] = f[i] end
    end
    local tail = noCapEnd and {} or fan(n, 1, forceEnd)
    if #head == 0 and #tail == 0 then
        return points, tangents, dists, widths, caps
    end

    local op, ot, od, ow, oc = {}, {}, {}, {}, {}
    local function push(p, t, d, w, c)
        op[#op + 1] = p; ot[#ot + 1] = t; od[#od + 1] = d; ow[#ow + 1] = w
        oc[#oc + 1] = c
    end
    for _, r in ipairs(head) do push(r.p, r.t, r.d, r.w, r.cap) end
    for i = 1, n do push(points[i], tangents[i], dists[i], widths[i], false) end
    for _, r in ipairs(tail) do push(r.p, r.t, r.d, r.w, r.cap) end
    return op, ot, od, ow, oc
end

-- =============================================================================
-- MESH
-- =============================================================================

local function newSubmesh(material)
    return {verts = {}, faces = {}, normals = {}, uvs = {}, material = material,
            _nv = 0, _nn = 0, _nu = 0}
end

local function pushVert(sm, p)
    sm.verts[sm._nv + 1] = {x = p.x, y = p.y, z = p.z}
    sm._nv = sm._nv + 1
    return sm._nv - 1
end

local function pushNormal(sm, n)
    sm.normals[sm._nn + 1] = {x = n.x, y = n.y, z = n.z}
    sm._nn = sm._nn + 1
    return sm._nn - 1
end

local uvFlipV = true
local spotOut = 0.02
local spotMat = "mage_spot"

local function pushUV(sm, u, v)
    if uvFlipV then v = 1.0 - v end
    sm.uvs[sm._nu + 1] = {u = u, v = v}
    sm._nu = sm._nu + 1
    return sm._nu - 1
end

function mr.tag(sm, st, su, sv)
    if Texture.moved(st) then sm.tex = {st = st, su = su, sv = sv} end
    return sm
end

function mr.tagWalk(sm)
    local su, sv = mr.walkScale()
    return mr.tag(sm, mr.walkStyle(), su, sv)
end

function mr.tagCurb(sm)
    local st = mrState.curbMat and mrState.wallStyle or curbStyle()
    if not mrState.curbMat and curbAtlas() then return sm end
    local su, sv = mr.curbScale()
    return mr.tag(sm, st, su, sv)
end

function mr.bayOf(key, level, n)
    local seed = 7
    for i = 1, #key do seed = (seed * 31 + key:byte(i)) % 2147483647 end
    local perm = {}
    for i = 1, n do perm[i] = i - 1 end
    for i = n, 2, -1 do
        seed    = (seed * 48271) % 2147483647
        local j = seed % i + 1
        perm[i], perm[j] = perm[j], perm[i]
    end
    return perm[level % n + 1]
end

function mr.floorShift(st)
    local n = st.bays
    if not (n and st.cell and mrState.bkey and mrState.level) then return st end
    local su, sv = st.scale[1], st.scale[2]
    local off    = st.off or {}
    if math.abs((off[1] or 0) + su / 2.0) > 1e-4 or math.abs((off[2] or 0) - sv / 2.0) > 1e-4 then return st end
    local k = mr.bayOf(mrState.bkey, mrState.level, n)
    if k == 0 then return st end
    local out = shallowcopy(st)
    out.off   = {off[1] + k * su / n, off[2]}
    return out
end

function mr.placeAll(list)
    for _, sm in ipairs(list) do
        if sm.tex then
            Texture.apply(sm, sm.tex.su, sm.tex.sv, mr.floorShift(sm.tex.st), uvFlipV)
            sm.tex = nil
        end
    end
    return list
end

local function pushTri(sm, a, b, c, n, ua, ub, uc)
    local f = sm.faces
    f[#f + 1] = {v = a, n = n, u = ua}
    f[#f + 1] = {v = b, n = n, u = ub}
    f[#f + 1] = {v = c, n = n, u = uc}
end

function mr.spotOf(pl)
    local u    = pl.along:normalized() * ((pl.width or 1.0) / 2.0)
    local n    = pl.inward:length() > 1e-9 and pl.inward:normalized() or vec3(-u.y, u.x, 0):normalized()
    local o    = pl.origin - n * spotOut
    local up   = vec3(0, 0, pl.height)
    local sm   = newSubmesh(spotMat)
    local nk   = pushNormal(sm, n * -1.0)
    local uv   = pushUV(sm, 0.0, 0.0)
    local a, b = pushVert(sm, o - u), pushVert(sm, o + u)
    local c, d = pushVert(sm, o + u + up), pushVert(sm, o - u + up)
    pushTri(sm, a, b, c, nk, uv, uv, uv)
    pushTri(sm, a, c, d, nk, uv, uv, uv)
    sm.kind, sm.slot, sm.fi, sm.spot = "doors", pl.slot, pl.fi, true
    sm.read, sm.legacy               = pl.read, pl.legacy
    sm.along, sm.out                 = pl.along, n * -1.0
    return sm
end

function mr.slopeLegs(placed, pl)
    local low = math.huge
    for _, sm in ipairs(placed) do
        for _, v in ipairs(sm.verts) do low = math.min(low, v.z) end
    end
    local L, u, out = (Window.bayEnds(pl)), pl.along:normalized(), {}
    for _, sm in ipairs(placed) do
        local leg = newSubmesh(sm.material)
        leg.tint  = sm.tint
        leg.uvs2  = sm.uvs2 and {}
        local function push(v, n, uv, uv2)
            local i            = #leg.verts
            leg.verts[i + 1]   = v
            leg.normals[i + 1] = n
            leg.uvs[i + 1]     = uv

            leg.faces[#leg.faces + 1] = {v = i, n = i, u = i}
            if leg.uvs2 then leg.uvs2[i + 1] = uv2 end
        end
        for k = 1, #sm.faces, 3 do
            for q = 0, 2 do
                local fa, fb, fc = sm.faces[k + q], sm.faces[k + (q + 1) % 3], sm.faces[k + (q + 2) % 3]
                local a, b, c    = sm.verts[fa.v + 1], sm.verts[fb.v + 1], sm.verts[fc.v + 1]
                local e          = C.flat(b - a)
                local za         = Window.bayFloor(pl, math.max(0.0, math.min(pl.width, C.flat(a - L):dot(u)))) - legSink
                local zb         = Window.bayFloor(pl, math.max(0.0, math.min(pl.width, C.flat(b - L):dot(u)))) - legSink
                if a.z < low + legTol and b.z < low + legTol and c.z > low + 0.1 and e:length() > 1e-4 and math.max(a.z - za, b.z - zb) > legSink + 0.01 then
                    local t = math.max(0.0, math.min(1.0, C.flat(c - a):dot(e) / e:dot(e)))
                    local function down(uvs, f, z)
                        if not uvs then return nil end
                        local ua, ub, uc = uvs[fa.u + 1], uvs[fb.u + 1], uvs[fc.u + 1]
                        local w          = (f == fa) and ua or ub
                        local r          = z / (c.z - low)
                        return {u = w.u - (uc.u - ua.u - (ub.u - ua.u) * t) * r, v = w.v - (uc.v - ua.v - (ub.v - ua.v) * t) * r}
                    end
                    local at = {}
                    for i, w in ipairs({{fb, b, 0.0}, {fa, a, 0.0}, {fa, a, a.z - za}, {fb, b, b.z - zb}}) do
                        at[i] = {vec3(w[2].x, w[2].y, w[2].z - w[3]), sm.normals[w[1].n + 1], down(sm.uvs, w[1], w[3]), down(sm.uvs2, w[1], w[3])}
                    end
                    for _, i in ipairs({1, 2, 3, 1, 3, 4}) do push(at[i][1], at[i][2], at[i][3], at[i][4]) end
                end
            end
        end
        if #leg.faces > 0 then
            leg.module    = true
            out[#out + 1] = leg
        end
    end
    return out
end

local function windingNormal(vs)
    local x, y, z = 0.0, 0.0, 0.0
    local m       = #vs
    for i = 1, m do
        local a, b = vs[i], vs[(i % m) + 1]
        x          = x + a.y * b.z - a.z * b.y
        y          = y + a.z * b.x - a.x * b.z
        z          = z + a.x * b.y - a.y * b.x
    end
    return vec3(x, y, z)
end

local function emitFace(sm, vs, uvs, want)
    local m = #vs
    if m < 3 then return end
    local n = windingNormal(vs)
    if n:length() < 1e-9 then return end
    if want and (n:dot(want) * S.faceSign) < 0 then
        local rv, ru = {}, {}
        for i = m, 1, -1 do
            rv[#rv + 1] = vs[i]
            ru[#ru + 1] = uvs[i]
        end
        vs, uvs = rv, ru
        n       = n * -1
    end
    local shade  = n:normalized() * S.faceSign
    local nIdx   = pushNormal(sm, shade)
    local vi, ui = {}, {}
    for i = 1, m do
        vi[i] = pushVert(sm, vs[i])
        ui[i] = pushUV(sm, uvs[i][1], uvs[i][2])
    end
    for i = 2, m - 1 do
        pushTri(sm, vi[1], vi[i], vi[i + 1], nIdx, ui[1], ui[i], ui[i + 1])
    end
end

local function quad(sm, pA1, pA2, pB2, pB1, uvA1, uvA2, uvB2, uvB1, want, flip)
    if mrState.orient then
        emitFace(sm, {pA1, pA2, pB2, pB1}, {uvA1, uvA2, uvB2, uvB1}, want)
        return
    end
    local wn = windingNormal({pA1, pA2, pB2, pB1})
    local n  = wn
    if n:length() < 1e-9 then n = (pA2 - pA1):cross(pB1 - pA1) end
    if n:length() < 1e-9 then n = (pB2 - pA1):cross(pB1 - pA1) end
    if n:length() < 1e-9 then return end
    n = n:normalized()
    if flip and n:dot(flip) < 0 then n = n * -1 end

    local nIdx = pushNormal(sm, n)
    local i1   = pushVert(sm, pA1)
    local i2   = pushVert(sm, pA2)
    local i3   = pushVert(sm, pB2)
    local i4   = pushVert(sm, pB1)
    local t1   = pushUV(sm, uvA1[1], uvA1[2])
    local t2   = pushUV(sm, uvA2[1], uvA2[2])
    local t3   = pushUV(sm, uvB2[1], uvB2[2])
    local t4   = pushUV(sm, uvB1[1], uvB1[2])

    local function keep(a, b, c) return (b - a):cross(c - a):dot(wn) >= 0.0 end
    if wn:dot(n) * S.faceSign < 0 then
        if keep(pA1, pA2, pB2) then pushTri(sm, i1, i3, i2, nIdx, t1, t3, t2) end
        if keep(pA1, pB2, pB1) then pushTri(sm, i1, i4, i3, nIdx, t1, t4, t3) end
        return
    end
    if keep(pA1, pA2, pB2) then pushTri(sm, i1, i2, i3, nIdx, t1, t2, t3) end
    if keep(pA1, pB2, pB1) then pushTri(sm, i1, i3, i4, nIdx, t1, t3, t4) end
end

local upAxis = vec3(0, 0, 1)

local function pushQuad(sm, pA1, pA2, pB2, pB1, uvA1, uvA2, uvB2, uvB1, want)
    quad(sm, pA1, pA2, pB2, pB1, uvA1, uvA2, uvB2, uvB1, want or upAxis, upAxis)
end

function mr.deckPlan(d, half)
    local p = Lanes.plan(d, half, d.set)
    return p.n, (p.lanes[p.n].x1 - p.lanes[1].x0) / 2.0, p
end

mr.decks     = {}
mr.deckEdges = {}

function mr.deckRow(d, st, nc)
    local row  = (d.at == "floor") and st.bot or st.top
    local a, b = row[1], row[nc]
    if not (a and b) or (b - a):length() < 1e-6 then return nil end
    if (a - b):dot(st.side) < 0 then a, b = b, a end
    local c  = (a + b) * 0.5
    local z  = (d.at == "floor") and c.z or -math.huge
    local ab = b - a
    for k = 1, nc do
        if d.at ~= "floor" and row[k] then z = math.max(z, row[k].z - (a.z + ab.z * (row[k] - a):dot(ab) / ab:dot(ab)) + c.z) end
    end
    return vec3(c.x, c.y, z), ab:normalized(), ab:length() / 2.0
end

function mr.deckEdge(spl, stations, nc)
    local d = spl.deck or spl.surface
    if not (d and spl.id) or #stations < 2 then return end
    local e = {c = {}, s = {}, h = {}, w = {}, up = (d.raise or 0.0) + ((spl.deck and not d.own) and d.lift or 0.0)}
    for i, st in ipairs(stations) do
        local c, s, half = mr.deckRow(d, st, nc)
        if not c then return end
        e.c[i] = vec3(c.x, c.y, c.z + (d.raise or 0.0) + ((spl.deck and not d.own) and d.lift or 0.0))
        e.s[i], e.h[i], e.w[i] = s, half - d.inset, half
    end
    mr.deckEdges[spl.id] = e
end

function mr.deckMarks(spl, stations, nc)
    local d, out = spl.deck, {}
    local np     = #stations
    if not d or np < 2 then return out end
    local cs, hs, ss, along = {}, {}, {}, {0.0}
    local hmin              = math.huge
    for i, st in ipairs(stations) do
        local c, s, half = mr.deckRow(d, st, nc)
        if not c then return out end
        cs[i] = vec3(c.x, c.y, c.z + d.raise + d.lift)
        ss[i] = s
        hs[i] = half - d.inset
        hmin = math.min(hmin, hs[i])
        if i > 1 then along[i] = along[i - 1] + C.flat(cs[i] - cs[i - 1]):length() end
    end
    if hmin < 1.0 then return out end
    local da, db = cs[1] - cs[2], cs[np] - cs[np - 1]
    local fa, fb = C.flat(da):length(), C.flat(db):length()
    local off    = spl.windows and spl.windows.portalOff or {}
    if (d.over or 0.0) > 0.0 and fa > 1e-6 and fb > 1e-6 then
        if not off.start then
            table.insert(cs, 1, cs[1] + da * (d.over / fa))
            table.insert(ss, 1, ss[1])
            table.insert(hs, 1, hs[1])
        end
        if not off["end"] then cs[#cs + 1], ss[#ss + 1], hs[#hs + 1] = cs[#cs] + db * (d.over / fb), ss[#ss], hs[#hs] end
        np    = #cs
        along = {0.0}
        for i = 2, np do along[i] = along[i - 1] + C.flat(cs[i] - cs[i - 1]):length() end
    end
    local n, _, p = mr.deckPlan(d, hmin)
    if spl.id then mr.decks[spl.id] = p end
    local subs = {}
    local function strip(key, mat, x0f, x1f, uvf, up)
        local sm = subs[key]
        if not sm then
            sm       = newSubmesh(mat)
            sm.drive = true
            subs[key] = sm
            out[#out + 1] = sm
        end
        for i = 1, np - 1 do
            local a0, a1, b0, b1 = x0f(i), x1f(i), x0f(i + 1), x1f(i + 1)
            if a1 - a0 > 1e-4 and b1 - b0 > 1e-4 then
                local lift = vec3(0, 0, up)
                pushQuad(sm, cs[i] + ss[i] * a0 + lift, cs[i] + ss[i] * a1 + lift, cs[i + 1] + ss[i + 1] * b1 + lift, cs[i + 1] + ss[i + 1] * b0 + lift,
                         uvf(a0, along[i], 0.0), uvf(a1, along[i], 1.0), uvf(b1, along[i + 1], 1.0), uvf(b0, along[i + 1], 0.0), upAxis)
            end
        end
    end
    local function fixed(x) return function() return x end end
    local x0, x1 = p.lanes[1].x0, p.lanes[n].x1
    if not d.own then
        local function tile(t) return function(x, s) return {(x + hmin) / t.u, s / t.v} end end
        local conc = d.surface == "concrete"
        local base = conc and d.looks.concrete or d.looks.asphalt
        local sh   = d.looks.asphalt
        local pair = 2.0 * d.lane
        for _, l in ipairs(p.lanes) do
            local key = (l.tex == "concrete" and "concrete") or (l.tex == "asphalt" and "asphalt") or nil
            local own = not key and l.tex and d.texOf(l.tex)
            local lk  = (key and d.looks[key]) or own or base
            local cc  = (key == "concrete") or (not key and not own and conc)
            local uvf = cc and function(x, s) return {(x - x0) / pair, s / pair} end or tile(lk)
            strip("lanes_" .. lk.mat, lk.mat, fixed(l.x0), fixed(l.x1), uvf, 0.0)
        end
        strip("shoulders", sh.mat, function(i) return -hs[i] end, fixed(x0), tile(sh), 0.0)
        strip("shoulders", sh.mat, fixed(x1), function(i) return hs[i] end, tile(sh), 0.0)
    end
    if not d.marks then return out end
    for _, ln in ipairs(p.lines) do
        local lk = ln.look
        if lk then
            local uvf
            if lk.band then
                local b = lk.band
                uvf     = function(_, s, t) return {s / lk.rep, b[1] + t * (b[2] - b[1])} end
            else
                uvf = function(_, s, t) return {t, s / lk.rep} end
            end
            strip("lines_" .. lk.mat, lk.mat, fixed(ln.x0), fixed(ln.x1), uvf, d.lift)
            subs["lines_" .. lk.mat].lines = true
        end
    end
    return out
end

local function pushWall(sm, pA1, pA2, pB2, pB1, uvA1, uvA2, uvB2, uvB1, outward)
    quad(sm, pA1, pA2, pB2, pB1, uvA1, uvA2, uvB2, uvB1, outward, outward)
end

function mr.pushCapRing(sm, st, ring, uvFor, want)
    local n   = #ring
    local out = {}
    for k = 1, n do
        local e, nx = ring[k], ring[k % n + 1]
        out[#out + 1] = e
        if e.bottom == nx.bottom and math.abs(nx.ci - e.ci) > 1 then
            local step = (nx.ci > e.ci) and 1 or -1
            for ci = e.ci + step, nx.ci - step, step do
                local v = e.bottom and st.bot[ci] or (not e.bottom and st.top[ci]) or nil
                if v then out[#out + 1] = {v = v, uv = uvFor(ci, e.bottom), bottom = e.bottom, ci = ci} end
            end
        end
    end
    local nx, ny, nz = 0.0, 0.0, 0.0
    for k = 1, #out do
        local a, b = out[k].v, out[k % #out + 1].v
        nx         = nx + (a.y - b.y) * (a.z + b.z)
        ny         = ny + (a.z - b.z) * (a.x + b.x)
        nz         = nz + (a.x - b.x) * (a.y + b.y)
    end
    local ax, ay, az = math.abs(nx), math.abs(ny), math.abs(nz)
    local function p2(v)
        if az >= ax and az >= ay then return v.x, v.y, nz end
        if ax >= ay then return v.y, v.z, nx end
        return v.z, v.x, ny
    end
    local idx = {}
    for k = 1, #out do idx[k] = k end
    local function cross(a, b, c)
        local x1, y1, sg = p2(out[a].v)
        local x2, y2     = p2(out[b].v)
        local x3, y3     = p2(out[c].v)
        return ((x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1)) * ((sg >= 0) and 1 or -1)
    end
    local guard = 0
    while #idx > 3 and guard < 1000 do
        guard     = guard + 1
        local cut = false
        for k = 1, #idx do
            local a, b, c = idx[(k - 2) % #idx + 1], idx[k], idx[k % #idx + 1]
            if cross(a, b, c) > 1e-10 then
                local clean = true
                for _, o in ipairs(idx) do
                    if o ~= a and o ~= b and o ~= c and cross(a, b, o) >= -1e-10 and cross(b, c, o) >= -1e-10 and cross(c, a, o) >= -1e-10 then
                        clean = false
                        break
                    end
                end
                if clean then
                    emitFace(sm, {out[a].v, out[b].v, out[c].v}, {out[a].uv, out[b].uv, out[c].uv}, want)
                    table.remove(idx, k)
                    cut = true
                    break
                end
            end
        end
        if not cut then break end
    end
    if #idx == 3 then
        emitFace(sm, {out[idx[1]].v, out[idx[2]].v, out[idx[3]].v}, {out[idx[1]].uv, out[idx[2]].uv, out[idx[3]].uv}, want)
    elseif #idx > 3 then
        local vs, uvs = {}, {}
        for k, i in ipairs(idx) do vs[k], uvs[k] = out[i].v, out[i].uv end
        emitFace(sm, vs, uvs, want)
    end
end

function mr.capCurbUV(localX, htLocal, zLocal)
    return {curbU(localX), curbFaceV(math.max(0.0, htLocal - zLocal))}
end

function mr.capWalkUV(edgeDist, sign, localX, htLocal, zLocal)
    local wrap   = edgeDist + sign * (htLocal - zLocal)
    local su, sv = mr.walkScale()
    return {localX / su + 0.5, wrap / sv + 0.5}
end

-- =============================================================================
-- END CURBS
-- =============================================================================

function mr.isClosedLoop(points)
    return #points >= 3 and (points[1] - points[#points]):length() < paths.loopTol
end

mr.endFrameMinBody = 0.10

function mr.endFrameSlope(width, height, profile)
    local hw      = width * 0.5
    local strip   = hw - math.max(0.0, hw - curb.strip)
    local prof    = profileOf(profile, "walk")
    local chamfer = math.min(prof.exposed, height)
    local slopeH  = math.min(math.tan(math.rad(prof.angle)) * chamfer, math.max(0.0, strip * 0.9))
    if slopeH <= 1e-6 or chamfer <= 1e-6 or slopeH >= curb.strip - 1e-3 then return 0.0 end
    return slopeH
end

function mr.endFrameRings(path, pathW, pathH, tangents, dists, profile)
    local n = #path
    if n < 2 then return nil end
    if dists[n] - dists[1] < 2.0 * curb.strip + mr.endFrameMinBody then return nil end

    local function sample(d)
        local j = 1
        while j < n - 1 and dists[j + 1] < d do j = j + 1 end
        local span = dists[j + 1] - dists[j]
        local f    = 0.0
        if span > 1e-12 then f = math.max(0.0, math.min(1.0, (d - dists[j]) / span)) end
        local t = tangents[j] * (1.0 - f) + tangents[j + 1] * f
        t       = (t:length() > 1e-9) and t:normalized() or tangents[j]
        return {path[j] + (path[j + 1] - path[j]) * f, t, d,
                pathW[j] + (pathW[j + 1] - pathW[j]) * f,
                pathH[j] + (pathH[j + 1] - pathH[j]) * f}
    end
    local function row(i) return {path[i], tangents[i], dists[i], pathW[i], pathH[i]} end

    local sh0 = mr.endFrameSlope(pathW[1], pathH[1], profile)
    local sh1 = mr.endFrameSlope(pathW[n], pathH[n], profile)
    local lo  = dists[1] + curb.strip + 1e-4
    local hi  = dists[n] - curb.strip - 1e-4

    local rows = {row(1)}
    if sh0 > 0.0 then rows[#rows + 1] = sample(dists[1] + sh0) end
    rows[#rows + 1] = sample(dists[1] + curb.strip)
    for i = 2, n - 1 do
        if dists[i] > lo and dists[i] < hi then rows[#rows + 1] = row(i) end
    end
    rows[#rows + 1] = sample(dists[n] - curb.strip)
    if sh1 > 0.0 then rows[#rows + 1] = sample(dists[n] - sh1) end
    rows[#rows + 1] = row(n)

    local p, t, d, w, h = {}, {}, {}, {}, {}
    for k, r in ipairs(rows) do
        p[k], t[k], d[k], w[k], h[k] = r[1], r[2], r[3], r[4], r[5]
    end
    return p, w, h, t, d
end

function mr.frameTris(e)
    local a, b, c = e, (e % 4) + 1, ((e + 1) % 4) + 1
    local d       = ((e + 2) % 4) + 1
    return {{a, b, c}, {a, c, d}}
end

-- =============================================================================
-- MESHROAD
-- =============================================================================

function mr.prepareMeshRoad(spl)
    mr.depthRingKeys      = {}
    local raw, rawW, rawH = spl.points, spl.widths, spl.depths
    local closed          = mr.isClosedLoop(raw)

    local p, w, h = {}, {}, {}
    local last    = closed and (#raw - 1) or #raw
    for i = 1, last do
        p[i] = raw[i]
        w[i] = rawW[i]
        h[i] = rawH and rawH[i] or curb.height
    end
    if #p < 2 then return nil end

    mrState.up, mrState.turnScale, mrState.mitres = nil, 1.0, nil
    local ups                                     = spl.ups
    local tilted                                  = false
    if ups then
        for _, u in ipairs(ups) do
            if math.sqrt(u.x * u.x + u.y * u.y) > 1e-6 then tilted = true break end
        end
    end
    if meshRoad.roll and spl.roll and tilted then
        local nodeD      = mr.cumulativeDistances(raw)
        mrState.up       = function(s) return mr.upAt(ups, nodeD, s) end
        local lever, hw0 = 0.0, (rawW[1] or 2.0) / 2.0
        for k, u in ipairs(ups) do
            local hw  = (rawW[k] or rawW[1] or 2.0) / 2.0
            local dep = (rawH and rawH[k]) or 0.0
            local lv  = hw + math.abs(dep) * math.sqrt(u.x * u.x + u.y * u.y)
            if lv > lever then lever = lv end
        end
        mrState.turnScale = (lever > 1e-6) and clamp(hw0 / lever, 0.12, 1.0) or 1.0
    end

    local smooth  = meshRoad.smoothCorners and not spl.sharp
    local spacing = smooth and meshRoad.segLen or 0.0
    local turn    = meshRoad.maxTurnDeg

    local forced = nil
    if spl.joints then
        forced = {}
        for i in pairs(spl.joints) do
            if i > 1 and i < #p then forced[i] = true end
        end
    end

    if meshRoad.minRadiusMargin > 0 and not closed and not forced and not spl.sharp then
        p, w, h = mr.relaxForSweptPath(p, w, h, spacing, turn)
    end

    if smooth then
        if meshRoad.sharpCorners then
            local _, mitres
            p, w, h, _, _, mitres = mr.sharpenCorners(
                p, w, h, meshRoad.segLen, turn, meshRoad.sharpRatio, forced)
            mrState.mitres = mitres
        end
        p, w, h = smoothWidths(p, w, meshRoad.segLen, h, turn,
                                       meshRoad.depthStep)
        p, w, h = mr.dedupe(p, w, h)
        if meshRoad.miterStrip and mrState.mitres then
            p, w, h = mr.stripMitreTail(p, w, h, mrState.mitres)
        end
    end

    if not spl.sharp then p, w, h = mr.applySimplify(p, w, h, nil) end

    if meshRoad.widthClamp and not closed and not spl.sharp then w = mr.clampWidthsToRadius(p, w, closed) end

    local tangents = mr.ringTangents(p, mr.computeTangents(p))
    local dists    = mr.cumulativeDistances(p)
    if closed and #p >= 3 then
        local n = #p
        for _, i in ipairs({1, n}) do
            local a, b = p[(i == 1) and n or (i - 1)], p[(i == n) and 1 or (i + 1)]
            local d1   = vec3(p[i].x - a.x, p[i].y - a.y, 0)
            local d2   = vec3(b.x - p[i].x, b.y - p[i].y, 0)
            if d1:length() > 1e-9 and d2:length() > 1e-9 then
                local t = d1:normalized() + d2:normalized()
                if t:length() > 1e-9 then tangents[i] = t:normalized() end
            end
        end
    end

    if meshRoad.foldGuard and #p > 2 and not spl.sharp then
        local offsets = {}
        for i = 1, #p do offsets[i] = w[i] / 2.0 end
        local forced = nil
        if meshRoad.forceMiterRings and mrState.mitres and #mrState.mitres > 0 then
            forced = {}
            for i = 1, #p do forced[i] = false end
            for k = 1, #mrState.mitres do
                local mp          = mrState.mitres[k][1]
                local best, bestD = nil, meshRoad.miterMatchDist
                for i = 1, #p do
                    local dx, dy = p[i].x - mp.x, p[i].y - mp.y
                    local d      = math.sqrt(dx * dx + dy * dy)
                    if d < bestD then best, bestD = i, d end
                end
                if best then forced[best] = true end
            end
        end
        if forced then
            local scale = mr.miterScales(p, tangents, closed, nil)
            for i = 1, #p do
                if forced[i] then offsets[i] = offsets[i] * scale[i] end
            end
        end
        local keep = mr.nonFoldingKeep(p, tangents, offsets, closed, forced,
                                    meshRoad.minEdgeAdvanceFrac)
        if #keep > 2 and #keep < #p then
            local np, nw, nh, nt, nd = {}, {}, {}, {}, {}
            for k, i in ipairs(keep) do
                np[k], nw[k], nh[k], nt[k], nd[k] = p[i], w[i], h[i], tangents[i], dists[i]
            end
            p, w, h, tangents, dists = np, nw, nh, nt, nd
        end
    end

    return p, w, h, tangents, dists, closed
end

-- =============================================================================
-- BUILD
-- =============================================================================

mr.touchProbe, mr.touchTol, mr.touchStep, mr.touchWhole = 0.1, 0.02, 0.25, 0.9

function mr.touches(others, p, z)
    for _, o in ipairs(others) do
        if z > o.lo and z < o.hi and (C.inPoly(o.poly, p) or C.polyDist(o.poly, p) <= mr.touchTol) then return true end
    end
    return false
end

function mr.ringSkip(others, path, w, h, tan, s, edges)
    local out = {}
    for _, e in ipairs(edges or {{0.0, s[#s]}}) do
        local len  = e[2] - e[1]
        local flip = e.name == "left" or e.name == "start"
        local n    = math.max(2, math.ceil(len / mr.touchStep))
        local open = nil
        local function at(u) return flip and (e[2] - u) or (e[1] + u) end
        local function close(u)
            local a, b = at(open), at(u)
            out[#out + 1], open = {math.min(a, b), math.max(a, b)}, nil
        end
        for k = 0, n do
            local u             = len * k / n
            local q, wd, hd, tv = Gate.sampleAt(path, w, h, tan, s, at(u))
            local off           = wd / 2.0 + mr.touchProbe
            local on            = mr.touches(others, vec3(q.x + tv.y * off, q.y - tv.x * off, 0), q.z - hd / 2.0)
            if on and not open then open = u end
            if not on and open then close(u) end
        end
        if open then close(len) end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

function mr.ringCuts(others, outline, z, back)
    local n, out = #outline, {}
    for i = 1, n do
        local a, b = outline[i], outline[i % n + 1]
        if back and back[i] then a, b = b, a end
        local d   = C.flat(b - a)
        local len = d:length()
        if len > 1e-6 then
            local nx, ny = d.y / len, -d.x / len
            if back and back[i] then nx, ny = -nx, -ny end
            local m                = math.max(2, math.ceil(len / mr.touchStep))
            local list, open, hits = {}, nil, 0
            for k = 0, m do
                local t  = k / m
                local on = mr.touches(others, vec3(a.x + d.x * t + nx * mr.touchProbe, a.y + d.y * t + ny * mr.touchProbe, 0), z)
                if on then hits = hits + 1 end
                if on and not open then open = t end
                if not on and open then list[#list + 1], open = {open, t}, nil end
            end
            if open then list[#list + 1] = {open, 1.0} end
            for _, c in ipairs(list) do c.p0, c.p1 = a + d * c[1], a + d * c[2] end
            if back and back[i] then
                local flip = {}
                for k = #list, 1, -1 do
                    local c = list[k]
                    flip[#flip + 1] = {1.0 - c[2], 1.0 - c[1], p0 = c.p1, p1 = c.p0}
                end
                list = flip
            end
            if #list > 0 then out[i] = {list = list, whole = hits / (m + 1) >= mr.touchWhole} end
        end
    end
    return out
end

function mr.outerLengths(spl)
    if not (spl.outline and spl.outlineCorner) then return nil end
    local n, out, cur, len = #spl.outline, {}, nil, 0.0
    local first            = nil
    for i = 1, n do
        if spl.outlineCorner[i] then
            first = first or i
        end
    end
    if not first then return nil end
    for k = 0, n do
        local i = (first + k - 1) % n + 1
        if spl.outlineCorner[i] and k > 0 then out[cur], len = len, 0.0 end
        if k == n then break end
        cur = spl.outlineCorner[i] or cur
        len = len + C.flat(spl.outline[i % n + 1] - spl.outline[i]):length()
    end
    out[cur] = out[cur] or len
    return out
end

function mr.ringEdges(corners, dists, wallOf, ids, outer)
    local out, at = {}, {}
    for k, c in ipairs(corners) do
        local nx = corners[k + 1]
        out[k]   = {dists[c.at], dists[nx and nx.at or #dists], id = c.node or k, name = C.wallName(ids and ids[c.node or k]), key = ids and ids[c.node or k], outer = outer and outer[c.node or k]}
        at[c.node or k] = k
    end
    for node, wall in pairs(wallOf or {}) do at[node] = at[wall] end
    return out, at
end

function mr.openRing(path, w, h, tan)
    local n        = #path
    local best, at = -1.0, 1
    for k = 1, n do
        local a, b = path[k], path[(k % n) + 1]
        local d    = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        if d > best then best, at = d, k end
    end
    local j              = (at % n) + 1
    local mid            = (path[at] + path[j]) * 0.5
    local dir            = vec3(path[j].x - path[at].x, path[j].y - path[at].y, 0)
    dir                  = (dir:length() > 1e-9) and dir:normalized() or tan[at]
    local mw, mh         = (w[at] + w[j]) / 2.0, (h[at] + h[j]) / 2.0
    local p2, w2, h2, t2 = {mid}, {mw}, {mh}, {dir}
    for k = 1, n do
        local i     = ((at + k - 1) % n) + 1
        p2[#p2 + 1] = path[i]
        w2[#w2 + 1] = w[i]
        h2[#h2 + 1] = h[i]
        t2[#t2 + 1] = tan[i]
    end
    p2[#p2 + 1], w2[#w2 + 1], h2[#h2 + 1], t2[#t2 + 1] = mid, mw, mh, dir
    local skip = mr.cumulativeDistances(path)[at] + best / 2.0
    return p2, w2, h2, t2, skip
end

local function hasFeature(spl)
    for _, f in ipairs(features) do
        if spl[f.key] == true then return true end
    end
    return false
end

local function tileOf(v)
    local st  = mr.styleFor(v, "roof")
    local mat = st and st.material
    if not mat then return nil end
    local su, sv = mr.styleScale(st, mat)
    return mat, su, sv, st
end

function mr.dropStations(path, pathW, pathH, tangents, dists, caps, drops, total)
    local edges = Drops.dropEdges(drops)
    if total then
        for k, s in ipairs(edges) do edges[k] = s % total end
        table.sort(edges)
    end
    for _, s in ipairs(edges) do
        local n    = #path
        local done = false
        for i = 1, n - 1 do
            if dists[i] + 0.02 < s and s < dists[i + 1] - 0.02 and not caps[i] and not caps[i + 1] then
                local t = (s - dists[i]) / (dists[i + 1] - dists[i])
                table.insert(path, i + 1, path[i] + (path[i + 1] - path[i]) * t)
                table.insert(pathW, i + 1, pathW[i] + (pathW[i + 1] - pathW[i]) * t)
                table.insert(pathH, i + 1, pathH[i] + (pathH[i + 1] - pathH[i]) * t)
                table.insert(tangents, i + 1, (tangents[i] + (tangents[i + 1] - tangents[i]) * t):normalized())
                table.insert(dists, i + 1, s)
                table.insert(caps, i + 1, false)
                done = true
                break
            end
        end
        if not done and total and dists[n] + 0.02 < s and s < total - 0.02 then
            local t         = (s - dists[n]) / (total - dists[n])
            path[n + 1]     = path[n] + (path[1] - path[n]) * t
            pathW[n + 1]    = pathW[n] + (pathW[1] - pathW[n]) * t
            pathH[n + 1]    = pathH[n] + (pathH[1] - pathH[n]) * t
            tangents[n + 1] = (tangents[n] + (tangents[1] - tangents[n]) * t):normalized()
            dists[n + 1]    = s
            caps[n + 1]     = false
        end
    end
end

local capMerge = 0.01
local capSpike = 0.26

local function capLoop(pts)
    local out = {}
    for _, q in ipairs(pts) do
        if #out == 0 or C.flat(q - out[#out]):length() > capMerge then out[#out + 1] = q end
    end
    while #out > 3 and C.flat(out[1] - out[#out]):length() <= capMerge do out[#out] = nil end
    local changed = true
    while changed and #out > 3 do
        changed = false
        for i = 1, #out do
            local a, b, c = out[(i - 2) % #out + 1], out[i], out[i % #out + 1]
            local u, v    = C.flat(b - a), C.flat(c - b)
            local lu, lv  = u:length(), v:length()
            local cross   = u.x * v.y - u.y * v.x
            local dot     = u.x * v.x + u.y * v.y
            if lu < 1e-9 or lv < 1e-9 or math.abs(cross) <= 1e-3 * lu * lv or (dot < 0 and math.abs(cross) <= capSpike * lu * lv) then
                table.remove(out, i)
                changed = true
                break
            end
        end
    end
    return out
end

function mr.insideWalls(spl, cfg, ctx, sm)
    if not (spl.inside and next(spl.inside) and ctx) then return nil end
    local In = require("editor/mage/modules/Inside")
    local function frameFit(m)
        if m.fit ~= nil then return m.fit and m.fit[1], m.fit and m.fit[2] end
        local cx   = m.cx or 0.0
        local tris = {}
        for _, sm in ipairs(m.meshes) do
            for k = 1, #sm.faces - 2, 3 do
                local p, q, r = sm.verts[sm.faces[k].v + 1], sm.verts[sm.faces[k + 1].v + 1], sm.verts[sm.faces[k + 2].v + 1]
                local a, b, c = vec3(p.x, p.y, p.z), vec3(q.x, q.y, q.z), vec3(r.x, r.y, r.z)
                local n       = vec3(0, 0, 0)
                for j = 0, 2 do
                    local v = sm.normals[sm.faces[k + j].n + 1]
                    if v then n = n + vec3(v.x, v.y, v.z) end
                end
                if n:length() > 1e-9 then tris[#tris + 1] = {a, b, c, n:normalized()} end
            end
        end
        local open = math.huge
        for _, t in ipairs(tris) do
            local mx, mz = (t[1].x + t[2].x + t[3].x) / 3.0 - cx, (t[1].z + t[2].z + t[3].z) / 3.0
            if math.abs(t[4].x) > 0.9 and mz > 0.3 and mz < 1.7 and math.abs(mx) > 0.3 and t[4].x * mx < 0.0 then open = math.min(open, math.abs(mx)) end
        end
        if open == math.huge then
            m.fit = false
            return nil
        end
        local half = open + 0.01
        local soff = -math.huge
        for _, t in ipairs(tris) do
            local inside = true
            for i = 1, 3 do inside = inside and math.abs(t[i].x - cx) <= half end
            if inside and t[4].z < -0.5 and (t[1].z + t[2].z + t[3].z) / 3.0 > 1.2 then
                for i = 1, 3 do soff = math.max(soff, t[i].z) end
            end
        end
        local corner = math.huge
        for _, sg in ipairs({1, -1}) do
            local X, best = cx + sg * half, -math.huge
            for _, t in ipairs(tris) do
                if t[1].y < 0.01 and t[2].y < 0.01 and t[3].y < 0.01 then
                    for i = 1, 3 do
                        local p, q = t[i], t[i % 3 + 1]
                        if (p.x - X) * (q.x - X) <= 0.0 and math.abs(q.x - p.x) > 1e-9 then
                            best = math.max(best, p.z + (q.z - p.z) * (X - p.x) / (q.x - p.x))
                        end
                    end
                end
            end
            corner = math.min(corner, best)
        end
        if soff == -math.huge or corner == -math.huge then
            m.fit = false
            return nil
        end
        local top = (corner > soff + 0.02) and (soff + corner) / 2.0 or soff + 0.005
        m.fit     = {half, top}
        return half, top
    end
    local top    = spl.points[1].z
    local z0, z1 = top - spl.depths[1] + capGap, top - Window.hollowSlab
    local mods   = {}
    for _, r0 in pairs(spl.inside) do
        local r = {}
        for k, v in pairs(r0) do r[k] = v end
        r.ops = {}
        for k, o in ipairs(r0.ops or {}) do
            local m = o.dae and o.sill <= 0.01 and Modules.model(o.dae)
            if m and m.hi.y > doorDeep then
                local c = {}
                for kk, vv in pairs(o) do c[kk] = vv end
                local w, t = frameFit(m)
                if w then
                    c.w, c.h = 2.0 * w, t - In.sink - capGap
                else
                    c.h = math.min(o.h, m.hi.z - In.sink - framePad)
                end
                o = c
            end
            r.ops[k] = o
        end
        local tex = r.tex or Window.faceVal(cfg.inner or {}, r.key or "right")
        local own = tex and tex:match("^@([^;]+)")
        local dim = cfg.baseGlass and own == nil and not r.tex
        for _, f in ipairs(Modules.frameMats) do dim = dim or f == own end
        if dim then tex = require("editor/mage/modules/Building").plainWall() end
        local holes, u, nrm
        local function emit()
            local into = tex and ctx.smFor(tex) or sm
            local fs
            fs, holes, u, nrm = In.faces(r, z0, z1, In.thick)
            for _, f in ipairs(fs) do
                local uv = {}
                for k = 1, #f.vs do uv[k] = {curbU(f.s[k]), curbFaceV(top - f.z[k])} end
                emitFace(into, f.vs, uv, f.n)
            end
        end
        if tex then ctx.withStyle(tex, emit) else emit() end
        for _, h in ipairs(holes) do
            local o = h[5]
            local m = o.dae and Modules.model(o.dae)
            if m then
                local at   = (h[1] + h[2]) / 2.0
                local T    = In.thick
                local foot = h[3] - Modules.sill(o.dae)
                local function put(part, Y, off, kind)
                    local spot = vec3(r.a.x + u.x * at + nrm.x * off, r.a.y + u.y * at + nrm.y * off, foot)
                    for _, x in ipairs(Modules.place(part, spot, Y)) do
                        x.kind          = kind
                        mods[#mods + 1] = x
                    end
                end
                local function sunk(p)
                    local c = {}
                    for k, v in pairs(p) do c[k] = v end
                    c.pz = In.sink
                    return c
                end
                if m.hi.y > doorDeep then
                    foot       = foot - capGap
                    local lo   = math.max(m.lo.y, -doorTrim)
                    local cut  = In.sink + 0.002
                    local half = sunk(Modules.keep(Modules.keep(m, "y", lo, T / 2.0), "z", cut, m.hi.z))
                    put(half, nrm, -T / 2.0, "doors")
                    put(half, nrm * -1.0, T / 2.0, "doors")
                    if m.hi.y > doorBody + doorTrim then put(sunk(Modules.keep(Modules.keep(m, "y", doorBody, m.hi.y), "z", cut, m.hi.z)), nrm, -T / 2.0, "doors") end
                else
                    for _, side in ipairs({1, -1}) do
                        local lo   = (side == 1) and m.lo.y or math.max(m.lo.y, -doorTrim)
                        local part = (lo > m.lo.y + 1e-6 or m.hi.y > T + 1e-6) and Modules.keep(m, "y", lo, T) or m
                        put(part, nrm * -side, side * T / 2.0, (o.sill > 0.01) and "windows" or "doors")
                    end
                end
            end
        end
    end
    return mods
end

function mr.entryWalls(list, sm)
    for _, e in ipairs(list) do
        if e.ok then
            local z0, z1 = e.foot, e.floor
            for _, side in ipairs({{e.box[1], e.box[4], e.u * 1.0}, {e.box[2], e.box[3], e.u * -1.0}}) do
                local a, b = side[1], side[2]
                local L    = C.flat(b - a):length()
                local vs   = {vec3(a.x, a.y, z0), vec3(b.x, b.y, z0), vec3(b.x, b.y, z1), vec3(a.x, a.y, z1)}
                emitFace(sm, vs, {{0, 0}, {L / 3.0, 0}, {L / 3.0, (z1 - z0) / 3.0}, {0, (z1 - z0) / 3.0}}, side[3])
            end
        end
    end
end

function mr.stairsMeshes(spl)
    local Sh     = require("editor/mage/modules/Shapes")
    local pieces = {}
    for _, e in ipairs(spl.entries or {}) do
        if e.ok and e.piece then pieces[#pieces + 1] = e.piece end
    end
    for _, sp in ipairs(spl.stairs or {}) do
        pieces[#pieces + 1] = sp.piece
        for _, w in ipairs(sp.walls or {}) do pieces[#pieces + 1] = w end
        for g, run in ipairs(sp.guards or {}) do
            local z, path = sp.zb + sp.H, {}
            for k, q in ipairs(run) do path[k] = {x = q.x, y = q.y, z = z} end
            pieces[#pieces + 1] = {kind = "bar", id = "gd" .. sp.e.sid .. "_" .. g, path = path, r = 0.025, railing = {h = 1.0, rf = sp.piece.light and {form = "square"} or nil}, look = true, tex = {rail = sp.railTex or (not sp.e.land and sp.e.tex.body) or nil}}
        end
    end
    local obj = Sh.cleanObject({name = "mage_stairs", pieces = pieces})
    if not obj or #obj.pieces == 0 then return nil end
    local out = Sh.build(obj)
    for _, sm in ipairs(out or {}) do sm.module = true end
    return out
end

function mr.slabSides(holes, top, sm)
    local z0, z1 = top - Window.hollowSlab, top + capGap
    for _, h in ipairs(holes) do
        local c = vec3(0, 0, 0)
        for _, q in ipairs(h) do c = c + vec3(q.x, q.y, 0) end
        c         = c / #h
        local run = 0.0
        for k = 1, #h do
            local a, b = vec3(h[k].x, h[k].y, 0), vec3(h[k % #h + 1].x, h[k % #h + 1].y, 0)
            local L    = (b - a):length()
            if L > 1e-4 then
                local n = vec3(-(b - a).y, (b - a).x, 0) / L
                if n:dot(c - (a + b) * 0.5) < 0 then n = n * -1.0 end
                emitFace(sm, {vec3(a.x, a.y, z0), vec3(b.x, b.y, z0), vec3(b.x, b.y, z1), vec3(a.x, a.y, z1)},
                         {{curbU(run), curbFaceV(0.0)}, {curbU(run + L), curbFaceV(0.0)}, {curbU(run + L), curbFaceV(z1 - z0)}, {curbU(run), curbFaceV(z1 - z0)}}, n)
                run = run + L
            end
        end
    end
end

function mr.holesAt(spl, at)
    local out = {}
    for _, h in ipairs(spl.holes or {}) do
        if h.at == at then out[#out + 1] = h.pts end
    end
    return out
end

function mr.innerAlong(spl, placed)
    local u, best = nil, 0.0
    for _, park in ipairs({true, false}) do
        for _, pl in ipairs(placed or {}) do
            if not u and pl.row.at and (pl.row.park ~= nil) == park and not pl.gone and pl.inward and pl.inward:length() > 1e-6 then
                local n = pl.inward:normalized()
                u       = vec3(-n.y, n.x, 0)
            end
        end
    end
    local pts = spl.points
    for i = 1, u and 0 or #pts do
        local d = C.flat(pts[i % #pts + 1] - pts[i])
        if d:length() > best + 1e-6 then u, best = d:normalized(), d:length() end
    end
    if not u then return nil end
    if u.x < -1e-9 or (math.abs(u.x) <= 1e-9 and u.y < 0) then u = u * -1.0 end
    return u
end

function mr.outerAt(stations, lens, a, b)
    local d, m    = C.horiz(b - a), (a + b) * 0.5
    local best, u = math.huge, 0.0
    for i = 1, #lens - 1 do
        local A, B = stations[i].bot[1], stations[i % #stations + 1].bot[1]
        local e    = A and B and C.flat(B - A)
        local len  = e and e:length() or 0.0
        if len > 1e-6 and e:dot(d) > 0.5 * len then
            local t    = C.flat(m - A):dot(e) / len
            local on   = math.max(0.0, math.min(len, t))
            local away = C.flat(m - A - e * (on / len)):length()
            if away < best then best, u = away, lens[i] + on end
        end
    end
    return u - C.flat(m - a):length()
end

function mr.holeInside(loop, h)
    local out, mid = {}, vec3(0, 0, 0)
    for k, q in ipairs(h) do
        out[k] = vec3(q.x, q.y, 0)
        mid    = mid + out[k] / #h
    end
    for k = 1, #out do
        local j = k % #out + 1
        local d = out[j] - out[k]
        local n = d:length() > 1e-6 and vec3(-d.y, d.x, 0):normalized() or vec3(0, 0, 0)
        if n:dot(mid - out[k]) < 0 then n = n * -1.0 end
        local function clear()
            for i = 0, 8 do
                if not C.inPoly(loop, out[k] + d * ((i + 0.02) / 8.04) - n * holeIn) then return false end
            end
            return true
        end
        for _ = 1, 40 do
            if clear() then break end
            out[k], out[j] = out[k] + n * holeIn, out[j] + n * holeIn
        end
    end
    return out
end

function mr.ringCap(stations, np, nc, sm, lift, only, holes, own, along)
    local su, sv = mr.walkScale()
    if own then su, sv = mr.curbScale() end
    local ux, uy = along and along.x or 1.0, along and along.y or 0.0
    local loops  = {}
    for k, c in ipairs({1, nc}) do
        local pts, area = {}, 0.0
        for i = 1, np do
            local q = (lift and lift < 0) and stations[i].top[c] or (lift and stations[i].bot[c]) or stations[i].top[c]
            if q and lift then q = vec3(q.x, q.y, q.z + lift) end
            if q and (#pts == 0 or C.flat(q - pts[#pts]):length() > 1e-3) then pts[#pts + 1] = q end
        end
        if #pts > 3 and C.flat(pts[1] - pts[#pts]):length() < 1e-3 then pts[#pts] = nil end
        pts = capLoop(pts)
        for i = 1, #pts do
            local a, b = pts[i], pts[i % #pts + 1]
            area       = area + a.x * b.y - b.x * a.y
        end
        loops[k] = {pts = pts, area = area}
    end
    local ring = (math.abs(loops[1].area) < math.abs(loops[2].area)) and loops[1] or loops[2]
    local pts  = ring.pts
    if #pts < 3 then return end
    if ring.area < 0 then
        local rev = {}
        for i = #pts, 1, -1 do rev[#rev + 1] = pts[i] end
        pts = rev
    end
    local P, idx = {}, {}
    for i, q in ipairs(pts) do
        P[i], idx[i] = {x = q.x, z = q.y}, i
    end
    local hs, z, loop = {}, pts[1].z, {}
    for i, q in ipairs(pts) do loop[i] = q end
    for _, h in ipairs(holes or {}) do
        h                     = mr.holeInside(loop, h)
        local list, area, mid = {}, 0.0, vec3(0, 0, 0)
        for k = 1, #h do
            area = area + h[k].x * h[k % #h + 1].y - h[k % #h + 1].x * h[k].y
            mid  = mid + vec3(h[k].x, h[k].y, 0) / #h
        end
        for k = 1, #h do
            local q = h[(area < 0) and (#h - k + 1) or k]
            local d = vec3(q.x - mid.x, q.y - mid.y, 0)
            if d:length() > holeIn * 4 then q = vec3(q.x, q.y, 0) - d:normalized() * holeIn end
            pts[#pts + 1] = vec3(q.x, q.y, z)
            P[#pts]       = {x = q.x, z = q.y}
            list[k]       = #pts
        end
        hs[#hs + 1] = list
    end
    local up, down = vec3(0, 0, 1), vec3(0, 0, -1)
    Window.triFill(P, idx, hs, function(a, b, c)
        local vs = {pts[a], pts[b], pts[c]}
        local uv = {}
        for k, v in ipairs(vs) do uv[k] = {(v.x * ux + v.y * uy) / su + 0.5, (v.y * ux - v.x * uy) / sv + 0.5} end
        if only ~= "down" then emitFace(sm, vs, uv, up) end
        if only ~= "up" then emitFace(sm, {vs[3], vs[2], vs[1]}, {uv[3], uv[2], uv[1]}, down) end
    end)
end

function mr.projectS(path, dists, closed, total, q)
    local n                = #path
    local best, bs, bi, bt = math.huge, 0.0, 1, 0.0
    local f                = C.flat(q)
    for i = 1, closed and n or (n - 1) do
        local j     = (i % n) + 1
        local dd, t = C.segNear(path[i], path[j], f)
        if dd < best then
            local s1     = (j == 1) and total or dists[j]
            best, bi, bt = dd, i, t
            bs           = dists[i] + (s1 - dists[i]) * t
        end
    end
    return bs, bi, bt, best
end

function mr.parkFit(path, pathW, tangents, dists, closed, total, d, sign)
    local s, i, t = mr.projectS(path, dists, closed, total, d.parkO)
    local j       = (i % #path) + 1
    local p       = path[i] + (path[j] - path[i]) * t
    local tn      = tangents[i] + (tangents[j] - tangents[i]) * t
    if tn:length() < 1e-9 then tn = tangents[i] end
    local fd  = vec3(-tn.y, tn.x, 0):normalized() * sign
    local x   = C.flat(d.parkO - p):dot(fd)
    local hw  = (pathW[i] + (pathW[j] - pathW[i]) * t) / 2.0
    local gap = x - hw
    if x <= 0.0 or gap > parkReach or (d.inward and d.inward:dot(fd) < 0.3) then return false end
    local wide = Drops.dropValue(d, "len")
    if d.slant then
        d.farZ = (d.slant.l + d.slant.r) / 2.0
        d.farK = (d.slant.r - d.slant.l) / d.slant.w * ((d.slant.u:dot(tn) < 0) and -1.0 or 1.0)
    end
    local edge = p.z - Drops.dropValue(d, "depth")
    if math.abs(d.farZ - edge) > parkGrade * (2.0 * hw + math.max(0.0, gap)) then return false end
    local along = vec3(-fd.y, fd.x, 0)
    for _, f in ipairs({-0.45, 0.0, 0.45}) do
        local q = d.parkO + along * (f * wide) - fd * parkProbe
        local z = d.slant and d.slant.l + (d.slant.r - d.slant.l) * (0.5 + f * along:dot(d.slant.u) * wide / d.slant.w) or d.farZ
        if terrainZ(q.x, q.y, z) > z + parkBury then return false end
    end
    d.at, d.shift, d.gap, d.side = s, 0.0, math.max(0.0, gap), "both"
    return true
end

function mr.placeDrops(path, pathW, tangents, dists, closed, drops, sign)
    local n     = #path
    local total = dists[n] + (closed and (path[1] - path[n]):length() or 0.0)
    local out   = {}
    for _, e in ipairs(drops) do
        local d = {}
        for k, v in pairs(e) do d[k] = v end
        if closed then d.total = total end
        if e.pt then d.at, d.shift = (mr.projectS(path, dists, closed, total, e.pt)), e.fixShift or 0.0 end
        if not e.park or mr.parkFit(path, pathW, tangents, dists, closed, total, d, sign) then out[#out + 1] = d end
    end
    return out, total
end

function mr.parkWiden(path, pathW, tangents, dists, drops, sign)
    for i = 1, #path do
        local g = 0.0
        for _, e in ipairs(drops) do
            if e.gap and e.gap > 0.0 then g = math.max(g, e.gap * Drops.dropAlong(e, dists[i])) end
        end
        if g > 0.0 then
            local tn = tangents[i]
            path[i]  = path[i] + vec3(-tn.y, tn.x, 0) * (sign * g / 2.0)
            pathW[i] = pathW[i] + g
        end
    end
end

function mr.farAt(e, s)
    if not e.farK then return e.farZ end
    local d, half = s - e.at, e.slant.w / 2.0
    if e.total and math.abs(d) > e.total / 2.0 then d = d - ((d > 0.0) and e.total or -e.total) end
    return e.farZ + e.farK * math.max(-half, math.min(half, d))
end

function mr.dropLow(drops, sign, s, x, hw, ref)
    local best, park, pw = 0.0, nil, 0.0
    for _, e in ipairs(drops) do
        local w = Drops.dropAlong(e, s)
        if w > 0.0 then
            if e.farZ then
                local a = (hw > 1e-9) and math.max(0.0, math.min(1.0, (x * sign + hw) / (2.0 * hw))) or 0.0
                local v = (1.0 - a) * Drops.dropValue(e, "depth") + a * (ref - mr.farAt(e, s))
                if w > pw then park, pw = v * w, w end
            else
                local d = Drops.dropValue(e, "depth") * w * Drops.dropAcross(e, x, hw, sign)
                if d > best then best = d end
            end
        end
    end
    return park or best
end

function mr.dropSub(subs, tex)
    local hit = subs[tex]
    if hit == nil then
        local st = mr.styleFor(tex, "walk")
        if st and st.material then
            local su, sv = mr.styleScale(st, st.material)
            hit          = {sm = mr.tag(newSubmesh(st.material), st, su, sv), su = su, sv = sv}
        else
            hit = false
        end
        subs[tex] = hit
    end
    if not hit then return nil end
    return hit.sm, hit.su, hit.sv
end

function mr.dropMid(drops, s)
    for _, e in ipairs(drops) do
        if e.mid and Drops.dropIn(e, s) then return e.mid end
    end
    return nil
end

function mr.dropAt(drops, sign, s, x, hw)
    local best, tex = 0.0, nil
    for _, e in ipairs(drops) do
        local w = Drops.dropAlong(e, s) * Drops.dropAcross(e, x, hw, sign)
        if w > 0.0 then
            local d = Drops.dropValue(e, "depth") * w
            if d > best then best = d end
            tex = tex or e.tex
        end
    end
    return best, tex
end

function mr.faceLine(stations, c, origin, u, n, reach)
    local all = {}
    for _, st in ipairs(stations) do
        if st.bot[c] and st.top[c] then all[#all + 1] = st end
    end
    local near, nd = nil, math.huge
    for k, st in ipairs(all) do
        local p = Window.faceP(st, c, origin.z)
        local d = vec3(p.x - origin.x, p.y - origin.y, 0):length()
        if d < nd then near, nd = k, d end
    end
    if not near then return nil end
    local function within(k)
        local p = Window.faceP(all[k], c, origin.z)
        return vec3(p.x - origin.x, p.y - origin.y, 0):length() <= reach
    end
    local function runs(i, j)
        if not mrState.sharp then return true end
        local d = C.horiz(Window.faceP(all[j], c, origin.z) - Window.faceP(all[i], c, origin.z))
        return d:length() < 1e-6 or d:normalized():dot(u) > faceTurn
    end
    local a, b = near, near
    while a > 1 and within(a - 1) and runs(a - 1, a) do a = a - 1 end
    while b < #all and within(b + 1) and runs(b, b + 1) do b = b + 1 end
    if mrState.sharp then
        if a > 1 and runs(a - 1, a) then a = a - 1 end
        if b < #all and runs(b, b + 1) then b = b + 1 end
    else
        a, b = math.max(1, a - 1), math.min(#all, b + 1)
    end
    local seg, xs = {}, {}
    for k = a, b do
        seg[#seg + 1] = all[k]
        xs[#xs + 1]   = (Window.faceP(all[k], c, origin.z) - origin):dot(u)
    end
    if #seg < 2 then return nil end
    local ss = {}
    for k, st in ipairs(seg) do
        local p, q = st.bot[c], st.top[c]
        ss[k]      = {p.x, p.y, p.z, q.x - p.x, q.y - p.y, q.z - p.z}
    end
    local ox, oy, oz = origin.x, origin.y, origin.z
    local ux, uy, uz = u.x, u.y, u.z
    return function(x, z)
        local best, bt                     = math.huge, 0.0
        local ax0, ay0, az0, bx0, by0, bz0 = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
        for k = 1, #ss - 1 do
            local s1, s2     = ss[k], ss[k + 1]
            local f1         = (math.abs(s1[6]) > 1e-9) and ((z - s1[3]) / s1[6]) or 0.0
            local f2         = (math.abs(s2[6]) > 1e-9) and ((z - s2[3]) / s2[6]) or 0.0
            local ax, ay, az = s1[1] + s1[4] * f1, s1[2] + s1[5] * f1, s1[3] + s1[6] * f1
            local bx, by, bz = s2[1] + s2[4] * f2, s2[2] + s2[5] * f2, s2[3] + s2[6] * f2
            local a          = (ax - ox) * ux + (ay - oy) * uy + (az - oz) * uz
            local b          = (bx - ox) * ux + (by - oy) * uy + (bz - oz) * uz
            local t          = (math.abs(b - a) > 1e-9) and (x - a) / (b - a) or 0.0
            local miss       = (t < 0.0) and -t * math.abs(b - a) or (t > 1.0) and (t - 1.0) * math.abs(b - a) or 0.0
            if miss < best then
                best, bt                     = miss, t
                ax0, ay0, az0, bx0, by0, bz0 = ax, ay, az, bx, by, bz
            end
        end
        local tc     = math.max(0.0, math.min(1.0, bt))
        local q      = vec3(ax0 + (bx0 - ax0) * tc, ay0 + (by0 - ay0) * tc, az0 + (bz0 - az0) * tc)
        local dx, dy = bx0 - ax0, by0 - ay0
        local dl     = math.sqrt(dx * dx + dy * dy)
        local m      = n
        if dl > 1e-9 then m = vec3(-dy / dl, dx / dl, 0) end
        if m:dot(n) < 0 then m = m * -1.0 end
        return q, m
    end, xs
end

function mr.pushOut(line, origin, n, x0, x1, z0, z1, xs)
    local at = {}
    for i = 0, 8 do at[#at + 1] = x0 + (x1 - x0) * i / 8 end
    for _, x in ipairs(xs or {}) do
        if x > x0 and x < x1 then at[#at + 1] = x end
    end
    local push = 0.0
    for _, x in ipairs(at) do
        for _, z in ipairs({z0, z1}) do
            local q = line(x, z)
            if q then push = math.max(push, (vec3(origin.x, origin.y, q.z) - q):dot(n)) end
        end
    end
    return push
end

function mr.bend(sms, line, origin, u, n)
    for _, sm in ipairs(sms) do
        for i, v in ipairs(sm.verts) do
            local x     = (v - origin):dot(u)
            local off   = -(v - origin):dot(n)
            local q, qn = line(x, v.z)
            if q then
                sm.verts[i]   = vec3(q.x, q.y, v.z) - qn * off
                sm.normals[i] = qn * -1.0
            end
        end
    end
end

local function buildRoadMesh(spl)
    local up0, turn0 = mrState.up, mrState.turnScale
    mr.lastBuild     = nil
    local pts, ws    = spl.points, spl.widths
    if #pts < 2 then return nil end
    mrState.vBase = (spl.building and spl.home) and (spl.home.z - pts[1].z) or 0.0
    mrState.bkey  = spl.building
    mrState.level = spl.level
    mrState.sharp = spl.sharp

    local isMesh = (spl.source == "meshroad")
    local path, pathW, pathH, tangents, dists, isClosed, caps
    local placed, dSign0, bent

    local framed  = false
    local seam    = false
    local gateAt  = nil
    local winPlan = nil
    if isMesh then
        local gates, gateDepths                       = Gate.resolve(spl)
        local rawDepths                               = spl.depths
        spl.depths                                    = gateDepths
        path, pathW, pathH, tangents, dists, isClosed = mr.prepareMeshRoad(spl)
        spl.depths                                    = rawDepths
        if not path or #path < 2 then return nil end
        if isClosed and (gates or spl.windows or hasFeature(spl)) then
            local skip
            if spl.sharp then
                skip = 0.0
                path[#path + 1], pathW[#pathW + 1], pathH[#pathH + 1] = path[1], pathW[1], pathH[1]
                tangents[#tangents + 1] = tangents[1]
            else
                path, pathW, pathH, tangents, skip = mr.openRing(path, pathW, pathH, tangents)
            end
            dists       = mr.cumulativeDistances(path)
            local total = dists[#dists]
            if mrState.up then
                local up   = mrState.up
                mrState.up = function(d) return up((d + skip) % total) end
            end
            isClosed, seam = false, true
        end
        if spl.ends == true and not isClosed and not seam then
            local fp, fw, fh, ft, fd = mr.endFrameRings(path, pathW, pathH, tangents, dists,
                                                        spl.profile or "walk")
            if fp then
                path, pathW, pathH, tangents, dists = fp, fw, fh, ft, fd
                framed                              = true
            end
        end
        if gates and not isClosed then
            path, pathW, pathH, tangents, gateAt = Gate.apply(gates, spl, path, pathW, pathH, tangents)
            if gateAt then dists = mr.cumulativeDistances(path) end
        end
        if spl.windows and not isClosed then
            local cfg = spl.windows
            local w   = spl.walls
            if spl.covered and (spl.covered.right or spl.covered.left or spl.covered.start or spl.covered["end"] or #w.right > 0 or #w.left > 0
                                or #w.start > 0 or #w["end"] > 0) then
                cfg = {}
                for k, v in pairs(spl.windows) do cfg[k] = v end
                cfg.faces = {}
                for k, v in pairs(spl.windows.faces) do cfg.faces[k] = v and not spl.covered[k] end
                cfg.skip = w
            end
            if cfg.hollow and spl.passes then
                local was, rows = cfg, {}
                cfg             = {}
                for k, v in pairs(was) do cfg[k] = v end
                for _, r in ipairs(was.floors) do rows[#rows + 1] = r end
                local h = math.huge
                for _, v in ipairs(pathH) do h = math.min(h, v) end
                local t = was.hollow.wall
                for face, list in pairs(spl.passes) do
                    for _, c in ipairs(list) do
                        if c[2] - c[1] > 2.0 * t + 0.8 and h > 2.0 then
                            rows[#rows + 1] = {style = "rect", face = face, span = {c[1] + t, c[2] - t}, width = c[2] - c[1] - 2.0 * t, height = h - 0.6,
                                               sill = 0.02, gap = 0.0, pass = true}
                        end
                    end
                end
                cfg.floors = rows
                cfg.faces  = {}
                for k, v in pairs(was.faces) do cfg.faces[k] = v end
                for face, list in pairs(spl.passes) do
                    if #list > 0 then cfg.faces[face] = true end
                end
            end
            if seam then
                local was = cfg
                cfg       = {}
                for k, v in pairs(was) do cfg[k] = v end
                cfg.faces  = spl.sharp and was.faces or {right = was.faces.right, left = was.faces.left}
                cfg.ground = spl.sharp and spl.ground ~= false and not spl.noFoot or nil
                cfg.steps  = spl.stairs
                if spl.sharp then cfg.edges, cfg.edgeAt = mr.ringEdges(spl.corners, dists, spl.wallOf, spl.ring and C.wallIds(#spl.ring, spl.ring.soft, spl.ring.ids), mr.outerLengths(spl)) end
                if spl.sharp and spl.others then cfg.skip = {right = mr.ringSkip(spl.others, path, pathW, pathH, tangents, dists, cfg.edges)} end
            end
            local base = not cfg.plain and curbMaterialName()
            if base and Modules.isGlass(base) then
                local was = cfg
                cfg       = {}
                for k, v in pairs(was) do cfg[k] = v end
                cfg.baseGlass = base
            end
            if spl.dropAt then
                local was = cfg
                cfg       = {}
                for k, v in pairs(was) do cfg[k] = v end
                cfg.dropAt = spl.dropAt
            end
            path, pathW, pathH, tangents, gateAt, winPlan = Window.plan(cfg, path, pathW, pathH, tangents, gateAt)
            dists                                         = mr.cumulativeDistances(path)
        end
        caps = {}
        for i = 1, #path do caps[i] = false end
    else
        mrState.up, mrState.turnScale = nil, 1.0
        local loop                    = spl.closed or (spl.closed == nil and #pts >= 3 and (pts[1] - pts[#pts]):length() < paths.loopTol)
        local sp, spW, sharpT, sharpM = nil, nil, nil, nil
        if spl.corner == "sharp" then
            sp, spW, sharpT, sharpM = mr.sharpPath(pts, ws, smoothing.segLen, loop)
        elseif spl.sharpAt then
            sp, spW, sharpT, sharpM = mr.mixedPath(pts, ws, spl.sharpAt, smoothing.segLen, loop)
        else
            sp, spW = smoothWidths(pts, ws, smoothing.segLen, nil, nil, nil, loop and #pts >= 4)
        end
        path, pathW = sp, spW
        if #path < 2 then return nil end

        isClosed = spl.closed
        if isClosed == nil then
            isClosed = #path >= 3
                              and (path[1] - path[#path]):length() < paths.loopTol
        end
        if isClosed and (path[1] - path[#path]):length() < paths.loopTol then
            path[#path], pathW[#pathW] = nil, nil
            while #path > 3 and (path[1] - path[#path]):length() < smoothing.segLen * 0.5 do path[#path], pathW[#pathW] = nil, nil end
        end

        local np   = #path
        local secT = nil
        if spl.sectionTangents then
            secT = resampleTangents(pts, spl.sectionTangents, smoothing.segLen)
            while secT and isClosed and #secT > np do table.remove(secT) end
            if secT and #secT ~= np then secT = nil end
        end
        if sharpT then
            while #sharpT > np do table.remove(sharpT) end
            while #sharpM > np do table.remove(sharpM) end
            secT, bent = sharpT, sharpM
        end

        if meshRoad.simplify and np >= 3 then
            local forced = nil
            if secT then
                forced = {}
                for i = 1, np do forced[i] = secT[i] and true or false end
                for i = 1, sharpT and np or 0 do
                    forced[i] = bent[i] ~= 1.0 or (bent[i - 1] or 1.0) ~= 1.0 or (bent[i + 1] or 1.0) ~= 1.0
                end
            end
            local w    = (pathW and #pathW == np) and pathW or nil
            local keep = mr.simplifyIndices(path, w, nil, meshRoad.simplifyTol * mrState.turnScale, forced,
                                            meshRoad.simplifyMaxSpan, meshRoad.simplifyMaxTurnDeg * mrState.turnScale)
            if #keep < np then
                local p2, w2, s2, m2 = {}, {}, (secT and {} or nil), (bent and {} or nil)
                for k, i in ipairs(keep) do
                    p2[k] = path[i]
                    w2[k] = pathW[i]
                    if secT then s2[k] = secT[i] end
                    if bent then m2[k] = bent[i] end
                end
                path, pathW, secT, bent = p2, w2, s2, m2
                np                      = #path
            end
        end

        if not spl.overObjects and not spl.overSurface then
            path, pathW, secT, bent = mr.followGround(path, pathW, secT, bent, isClosed)
            np                      = #path
        end

        tangents, dists = {}, {}
        local acc       = 0.0
        for i = 1, np do
            local tn
            if isClosed then
                tn = path[(i % np) + 1] - path[((i - 2) % np) + 1]
            elseif i == 1 then tn = path[2] - path[1]
            elseif i == np then tn = path[np] - path[np - 1]
            else tn = path[i + 1] - path[i - 1] end
            tn = vec3(tn.x, tn.y, 0)
            if tn:length() < 1e-9 then tn = vec3(1, 0, 0) end
            tangents[i] = (secT and secT[i]) or tn:normalized()
            if i > 1 then acc = acc + (path[i] - path[i - 1]):length() end
            dists[i] = acc
        end

        if spl.roundEnds ~= false and spl.cap ~= "flat" then
            local capA, capB = spl.cap, spl.cap
            if spl.capEnds then capA, capB = spl.capEnds[1], spl.capEnds[2] end
            local ownA, ownB = capA == "round", capB == "round"
            path, tangents, dists, pathW, caps =
              addRoundedEnds(path, tangents, dists, pathW, isClosed,
                             capA == "flat" or (not ownA and spl.noCapStart), capB == "flat" or (not ownB and spl.noCapEnd), ownA, ownB)
            if bent then
                local m2, j = {}, 0
                for i = 1, #path do
                    if not caps[i] then j = j + 1 end
                    m2[i] = (not caps[i]) and bent[j] or 1.0
                end
                bent = m2
            end
        else
            caps = {}
            for i = 1, np do caps[i] = false end
        end
        pathH = {}
        for i = 1, #path do pathH[i] = curb.height end
        if spl.cap == "flat" and not isClosed then
            local mOf = {}
            for i, p in ipairs(path) do mOf[p] = bent and bent[i] end
            local fp, fw, fh, ft, fd = mr.endFrameRings(path, pathW, pathH, tangents, dists, spl.profile or "walk")
            if fp then
                path, pathW, pathH, tangents, dists, framed = fp, fw, fh, ft, fd, true
                if bent then
                    local m2 = {}
                    for i, p in ipairs(path) do m2[i] = mOf[p] or 1.0 end
                    bent = m2
                end
                caps = {}
                for i = 1, #path do caps[i] = false end
            end
        end
        if spl.drops and #spl.drops > 0 then
            local total
            dSign0        = Drops.roadSign(spl, spl.props or {road = "auto"})
            placed, total = mr.placeDrops(path, pathW, tangents, dists, isClosed, spl.drops, dSign0)
            mr.dropStations(path, pathW, pathH, tangents, dists, caps, placed, isClosed and total or nil)
            mr.parkWiden(path, pathW, tangents, dists, placed, dSign0)
        end
        mr.dropLog[spl.id] = placed or {}
    end

    local np    = #path
    local drops = (not isMesh) and placed and #placed > 0 and placed or nil
    local dSign = drops and dSign0 or 1

    local bodyW = {}
    for i = 1, np do
        if not caps[i] then bodyW[#bodyW + 1] = pathW[i] end
    end
    if #bodyW == 0 then for i = 1, np do bodyW[i] = pathW[i] end end
    table.sort(bodyW)
    local uvHw = bodyW[math.floor(#bodyW / 2) + 1] / 2.0

    local prof        = spl.profile or "walk"
    local overObjects = spl.overObjects and true or false
    local overSurface = spl.overSurface and true or false
    local keepBottom  = isMesh and (spl.bottom == true)
    local uvRef       = (isMesh or meshRoad.uvxFromMedianDecal) and uvHw or nil

    local miter = nil
    if isMesh then miter = mr.miterScales(path, tangents, isClosed, nil) elseif bent then miter = bent end
    if miter and seam and spl.sharp then
        local d = path[2] - path[1]
        local c = (d.x * tangents[1].x + d.y * tangents[1].y) / math.max(1e-9, math.sqrt(d.x * d.x + d.y * d.y))
        if c > 1e-3 then miter[1], miter[#path] = math.min(meshRoad.miterLimit, 1.0 / c), math.min(meshRoad.miterLimit, 1.0 / c) end
    end

    local walkFracs, walkBands
    if isMesh and meshRoad.walkSplit and np >= 3 then
        local spans = {}
        for i = 1, np do
            local j = isClosed and ((i % np) + 1) or math.min(i + 1, np)
            if j ~= i then
                spans[i] = {mr.spanGeometry(path, tangents, pathW, i, j)}
            else
                spans[i] = {0.0, 0.0, 0.0, 0.0}
            end
        end
        if not isClosed and np >= 2 then spans[np] = spans[np - 1] end
        local worst, worstAt = 0.0, 1
        for i = 1, np do
            local f = mr.spanFoldDeg(spans[i][1], spans[i][2], spans[i][3])
            if f > worst then worst, worstAt = f, i end
        end
        if worst > meshRoad.walkSplitFoldDeg then
            walkBands = math.min(meshRoad.walkSplitMax,
                                 math.ceil(worst / meshRoad.walkSplitFoldDeg))
            local s   = spans[worstAt]
            walkFracs = mr.walkSplitFracs(walkBands, s[1], s[2], s[3], s[4])
        end
    end

    local cols0 = sectionLayout(pathW[1], prof, caps[1] and caps[1].inset or nil,
                                caps[1] and caps[1].shrink or nil,
                                pathH[1], uvRef, walkFracs)
    local nc = #cols0

    local walkMat = walkMaterialName()
    local curbMat = curbMaterialName()
    if not curbMat then return nil, "curb.material is not set in the styles config" end
    if winPlan and winPlan.cfg.baseGlass then
        local keys = {}
        for k in pairs(winPlan.cfg.frames or {}) do keys[#keys + 1] = k end
        table.sort(keys)
        curbMat = keys[1] and winPlan.cfg.frames[keys[1]]:match("^@([^;]+)") or Modules.frameMat
    end

    local smWalk = newSubmesh(walkMat or curbMat)
    local smCurb = newSubmesh(curbMat)
    mr.tagWalk(smWalk)
    mr.tagCurb(smCurb)
    local smBot, botUV = smCurb, curbBottomUV
    if isMesh and mrState.bottomStyle then
        local bs     = mrState.bottomStyle
        local bu, bv = mr.styleScale(bs, bs.material)
        smBot        = mr.tag(newSubmesh(bs.material), bs, bu, bv)
        botUV        = function(x, sv) return x / bu + 0.5, sv / bv + 0.5 end
    end

    local stations = {}
    local tan3s    = nil
    for i = 1, np do
        local p       = path[i]
        local tn      = tangents[i]
        local m       = miter and miter[i] or 1.0
        local side    = vec3(-tn.y, tn.x, 0) * m
        local downDir = vec3(0, 0, -1)

        if isMesh and mrState.up then
            local upw  = mrState.up(dists[i])
            tan3s      = tan3s or mr.tangents3d(path, isClosed)
            local tan3 = tan3s[i]
            local u    = upw - tan3 * upw:dot(tan3)
            if u:length() > 1e-6 then
                u        = u:normalized()
                local sd = u:cross(tan3)
                if sd:length() > 1e-9 then
                    side    = sd:normalized()
                    downDir = u * -1.0
                end
            end
        end

        local c                 = caps[i]
        local hgt               = pathH[i]
        local cols, hw, chamfer = sectionLayout(pathW[i], prof,
                                                c and c.inset or nil,
                                                c and c.shrink or nil,
                                                hgt, uvRef, walkFracs)
        if #cols ~= nc then
            cols, hw, chamfer = sectionLayout(pathW[i], prof, nil, nil,
                                              hgt, uvRef, walkFracs)
        end
        if #cols ~= nc then
            cols, hw, chamfer = sectionLayout(pathW[i], prof, nil, nil,
                                              hgt, uvRef, walkFracs, nc)
        end

        local top, bot = {}, {}
        local endDrop  = (framed and (i == 1 or i == np)) and chamfer or 0.0
        local surfZ    = nil
        if overSurface and not isMesh then
            local xs = {}
            for k = 1, nc do xs[#xs + 1] = cols[k].x end
            local a, b = cols[1].x, cols[nc].x
            if a > b then a, b = b, a end
            for k = 1, math.floor((b - a) / decal.surfStep) do xs[#xs + 1] = a + k * decal.surfStep end
            table.sort(xs)
            local qs = {}
            for _, x in ipairs(xs) do
                if #qs == 0 or x - qs[#qs] > 1e-6 then qs[#qs + 1] = x end
            end
            xs, qs = qs, {}
            for j, x in ipairs(xs) do
                qs[j] = p + side * x
            end
            local zs = mr.surfaceSection(qs, p.z, false)
            if zs then
                surfZ = {}
                for k = 1, nc do
                    local best, d = nil, math.huge
                    for j, x in ipairs(xs) do
                        if math.abs(x - cols[k].x) < d then best, d = j, math.abs(x - cols[k].x) end
                    end
                    surfZ[k] = zs[best]
                end
            end
        end
        for k = 1, nc do
            if isMesh then
                local q    = p + side * cols[k].x
                local lift = vec3(0, 0, S.zOffset)
                top[k]     = q + lift + downDir * math.max(cols[k].drop, endDrop)
                if cols[k].bottom or keepBottom or (gateAt and gateAt[i]) then
                    bot[k] = q + lift + downDir * hgt
                end
            else
                local q      = p + side * cols[k].x
                local ground = (surfZ and surfZ[k]) or (overObjects and mr.notUnder(q, p.z)) or terrainZ(q.x, q.y, p.z)
                if spl.lifts and not overObjects then ground = mr.lifted(spl.lifts, q, ground) end
                local base = ground + S.zOffset + decal.lift
                local low  = drops and math.min(mr.dropLow(drops, dSign, dists[i], cols[k].x, hw, base - cols[k].drop), hgt - 0.02) or 0.0
                top[k] = vec3(q.x, q.y, base - math.max(cols[k].drop, endDrop) - low)
                if cols[k].bottom then bot[k] = vec3(q.x, q.y, base - hgt) end
            end
        end

        local uvS   = (c and c.uvS) or dists[i]
        stations[i] = {top = top, bot = bot, s = uvS, side = side, down = downDir,
                       cols = cols, hw = hw, chamfer = chamfer, height = hgt,
                       gate = gateAt and gateAt[i] or nil}
        if bent and not c then stations[i].vIn, stations[i].vOut = mr.miterV(path, i, isClosed, side, cols) end
    end

    if not isMesh and smoothing.pinch then
        mr.pinch(stations, tangents, nc, isClosed)
        mr.unfold(stations, nc, isClosed)
    end
    mr.lastBuild = {stations = stations, closed = isClosed, isMesh = isMesh, seam = seam, nc = nc, id = spl.id, plan = winPlan, walk = smWalk}

    local segCount = isClosed and np or (np - 1)
    local wrapS    = isClosed
                            and (stations[np].s + (path[1] - path[np]):length()) or 0.0
    local zoneLo  = dists[1] + curb.strip + 1e-4
    local zoneHi  = dists[np] - curb.strip - 1e-4
    local role    = {ground = spl.ground ~= false, roof = spl.roof ~= false}
    local roofM   = winPlan and Window.roofOf(winPlan.cfg, role)
    local openTop = winPlan and winPlan.cfg.hollow and winPlan.cfg.hollow.open and role.roof or nil
    local topSegs = (isMesh and (spl.noTop or openTop or (roofM and not roofM.part))) and 0 or segCount

    local dropSubs = {}
    for i = 1, topSegs do
        local A, B       = stations[i], stations[(i % np) + 1]
        local sA         = A.s
        local sB         = (i == np) and wrapS or B.s
        local inZone     = framed and (dists[i + 1] <= zoneLo or dists[i] >= zoneHi)
        local endA, endB = framed and i == 1, framed and i + 1 == np
        local slopeSeg   = (endA or endB) and A.chamfer > 1e-6 and B.chamfer > 1e-6
        for c = 1, nc - 1 do
            local kind      = A.cols[c].kind or "curbtop"
            local frameWalk = inZone and kind == "walk"
            local inner     = spl.ring and not (winPlan and winPlan.cfg.hollow) and c > nc / 2
            local sm        = ((kind == "walk" or inner) and not frameWalk) and smWalk or smCurb
            local dropTex   = nil
            if drops then
                local la, ta = mr.dropAt(drops, dSign, dists[i], A.cols[c].x, A.hw)
                local lb, tb = mr.dropAt(drops, dSign, dists[i], A.cols[c + 1].x, A.hw)
                local lc, tc = mr.dropAt(drops, dSign, dists[(i % np) + 1], B.cols[c].x, B.hw)
                local ld, td = mr.dropAt(drops, dSign, dists[(i % np) + 1], B.cols[c + 1].x, B.hw)
                if la > 0 and lb > 0 and lc > 0 and ld > 0 then dropTex = ta or tb or tc or td end
                local ma = kind == "walk" and mr.dropMid(drops, dists[i])
                if ma and mr.dropMid(drops, dists[(i % np) + 1]) == ma then dropTex = ma end
            end
            local xa, xb   = A.cols[c].x, A.cols[c + 1].x
            local xa2, xb2 = B.cols[c].x, B.cols[c + 1].x

            local uvA1, uvA2, uvB2, uvB1
            if frameWalk then
                local ua, ub   = A.cols[c].uvx, A.cols[c + 1].uvx
                local ua2, ub2 = B.cols[c].uvx, B.cols[c + 1].uvx
                if slopeSeg then
                    local da   = endA and A.chamfer or 0.0
                    local db   = endB and B.chamfer or 0.0
                    uvA1, uvA2 = {curbU(ua), curbFaceV(da)}, {curbU(ub), curbFaceV(da)}
                    uvB2, uvB1 = {curbU(ub2), curbFaceV(db)}, {curbU(ua2), curbFaceV(db)}
                else
                    local wa   = curb.strip - math.max(0.0, math.min(sA - dists[1], dists[np] - sA))
                    local wb   = curb.strip - math.max(0.0, math.min(sB - dists[1], dists[np] - sB))
                    uvA1, uvA2 = {curbU(ua), curbTopV(wa)}, {curbU(ub), curbTopV(wa)}
                    uvB2, uvB1 = {curbU(ub2), curbTopV(wb)}, {curbU(ua2), curbTopV(wb)}
                end
            elseif kind == "walk" then
                local ua1, va1         = walkUV(xa, mr.vAt(A, c, true, sA))
                local ua2, va2         = walkUV(xb, mr.vAt(A, c + 1, true, sA))
                local ub2, vb2         = walkUV(xb2, mr.vAt(B, c + 1, false, sB))
                local ub1, vb1         = walkUV(xa2, mr.vAt(B, c, false, sB))
                uvA1, uvA2, uvB2, uvB1 = {ua1, va1}, {ua2, va2}, {ub2, vb2}, {ub1, vb1}
            elseif kind == "chamfer" then
                local da, db = A.cols[c].drop, A.cols[c + 1].drop
                uvA1         = {curbU(mr.vAt(A, c, true, sA)), curbFaceV(da)}
                uvA2         = {curbU(mr.vAt(A, c + 1, true, sA)), curbFaceV(db)}
                uvB2         = {curbU(mr.vAt(B, c + 1, false, sB)), curbFaceV(db)}
                uvB1         = {curbU(mr.vAt(B, c, false, sB)), curbFaceV(da)}
            else
                local ua, ub     = A.cols[c].uvx, A.cols[c + 1].uvx
                local ua2c, ub2c = B.cols[c].uvx, B.cols[c + 1].uvx
                local wa         = curb.strip - (uvHw - math.abs(ua))
                local wb         = curb.strip - (uvHw - math.abs(ub))
                local wa2        = curb.strip - (uvHw - math.abs(ua2c))
                local wb2        = curb.strip - (uvHw - math.abs(ub2c))
                uvA1             = {curbU(mr.vAt(A, c, true, sA)), curbTopV(wa)}
                uvA2             = {curbU(mr.vAt(A, c + 1, true, sA)), curbTopV(wb)}
                uvB2             = {curbU(mr.vAt(B, c + 1, false, sB)), curbTopV(wb2)}
                uvB1             = {curbU(mr.vAt(B, c, false, sB)), curbTopV(wa2)}
            end

            local want
            if isMesh then
                local up = A.down * -1
                if kind == "chamfer" then
                    local mid  = (A.cols[c].x + A.cols[c + 1].x) * 0.5
                    local outv = A.side:normalized() * ((mid < 0) and -1.0 or 1.0)
                    want       = (outv + up):normalized()
                else
                    want = up
                end
            end

            if slopeSeg and kind == "chamfer" then
                local outerFirst = (A.cols[c].role == "outer_near" or A.cols[c].role == "outer_far")
                local e
                if endA then e = outerFirst and 1 or 2 else e = outerFirst and 4 or 3 end
                local vq = {A.top[c], A.top[c + 1], B.top[c + 1], B.top[c]}
                local uq = {uvA1, uvA2, uvB2, uvB1}
                for _, t in ipairs(mr.frameTris(e)) do
                    emitFace(sm, {vq[t[1]], vq[t[2]], vq[t[3]]}, {uq[t[1]], uq[t[2]], uq[t[3]]}, want)
                end
            elseif dropTex and mr.dropSub(dropSubs, dropTex) then
                local dm, du, dv = mr.dropSub(dropSubs, dropTex)
                pushQuad(dm, A.top[c], A.top[c + 1], B.top[c + 1], B.top[c], {sA / du, A.cols[c].x / dv}, {sA / du, A.cols[c + 1].x / dv},
                         {sB / du, B.cols[c + 1].x / dv}, {sB / du, B.cols[c].x / dv}, want)
            else
                pushQuad(sm, A.top[c], A.top[c + 1], B.top[c + 1], B.top[c],
                         uvA1, uvA2, uvB2, uvB1, want)
            end
        end
    end

    local winSubs = {}
    local winCtx  = winPlan and {nc = nc, np = np, gateAt = gateAt, tangents = tangents, emitFace = emitFace, seam = seam, openTop = openTop, apron = heaviestStyle("walk") or walkKey,
                                 uv = {curbU = curbU, curbFaceV = curbFaceV, capCurbUV = mr.capCurbUV}}
    if winCtx then
        local function styleOf(key)
            local st = mr.styleFor(key, "wall")
            if st and st.material then return st end
            return nil
        end
        local curbSig = Texture.sig(smCurb.tex and smCurb.tex.st)
        winCtx.smFor = function(key)
            local st = styleOf(key)
            if not st or (st.material == smCurb.material and Texture.sig(st) == curbSig) then return smCurb end
            local k = st.material .. Texture.sig(st)
            if not winSubs[k] then winSubs[k] = mr.tag(newSubmesh(st.material), st, mr.styleScale(st, st.material)) end
            return winSubs[k]
        end
        winCtx.colFor = function(key)
            local st = styleOf(key)
            local m  = st and st.material or smCurb.material
            local k  = "#col" .. m .. (st and Texture.sig(st) or "")
            if not winSubs[k] then
                winSubs[k]      = st and mr.tag(newSubmesh(m), st, mr.styleScale(st, m)) or newSubmesh(m)
                winSubs[k].kind = "collision"
            end
            return winSubs[k]
        end
        winCtx.withStyle = function(key, fn)
            local st = styleOf(key)
            if not st then return fn() end
            local pm, ps      = mrState.curbMat, mrState.wallStyle
            mrState.curbMat   = st.material
            mrState.wallStyle = st
            fn()
            mrState.curbMat, mrState.wallStyle = pm, ps
        end
    end
    local winTaken = winCtx and Window.sides(winPlan, stations, winCtx) or nil
    if winTaken and not spl.dropAt and winPlan.miss then
        local drop, glass = {}, false
        for _, fl in ipairs(winPlan.cfg.floors) do glass = glass or (fl.fill and fl.glass ~= nil) end
        for fi, why in pairs(winPlan.miss) do
            local fl = winPlan.cfg.floors[fi]
            if glass and fl and fl.at and (why == "below the ground" or why == "too high for the wall") then drop[fi] = true end
        end
        if next(drop) then
            mrState.up, mrState.turnScale = up0, turn0
            spl.dropAt                    = drop
            local out                     = buildRoadMesh(spl)
            spl.dropAt                    = nil
            if mr.lastBuild and mr.lastBuild.plan then
                mr.lastBuild.plan.miss = mr.lastBuild.plan.miss or {}
                for fi in pairs(drop) do mr.lastBuild.plan.miss[fi] = winPlan.miss[fi] end
            end
            return out
        end
    end
    local solidRing = spl.ring ~= nil and not (winPlan and winPlan.cfg.hollow)
    local winEnds   = winCtx and not seam and {[1] = Window.endFace(winPlan, stations, winCtx, 1, -1),
                                  [np] = Window.endFace(winPlan, stations, winCtx, np, 1)} or {}
    if winCtx and not seam then Window.voids(winPlan, stations, winCtx) end
    if winCtx and seam and spl.ring then
        Window.panes(winPlan, stations, winCtx)
        Window.rim(winPlan, stations, winCtx)
        if winPlan.cfg.hollow and role.ground then
            spl.entries     = require("editor/mage/modules/Inside").entries(spl, winPlan.placed, spl.points[1].z - spl.depths[1] + capGap, winPlan.cfg.hollow.wall, winPlan.cfg.entries)
            winPlan.entryOk = {}
            for _, e in ipairs(spl.entries) do winPlan.entryOk[e.key] = e.ok and {L = e.L, z = e.floor} or nil end
        end
        Window.ringParks(winPlan, winCtx, spl.outline, pathW[1])
        Window.closeBays(winPlan, stations, winCtx)
        if spl.ground ~= false and not spl.noFoot then Window.foundation(winPlan, stations, winCtx) end
    end
    if winPlan and not spl.windows.lod then Window.report(spl.srcIds or {spl.id}, winPlan, Window.encode(spl.windows)) end

    local function at(st, c, depth)
        if not depth then return st.bot[c] end
        return st.bot[c] + st.down * (depth - st.height)
    end
    local function sillCut(i, j)
        local gA, gB = gateAt and gateAt[i], gateAt and gateAt[j]
        if not (gA and gB and (gA.open or gB.open)) then return nil, nil, false end
        return (not gA.open and gB.open) and gA.sill or nil, (not gB.open and gA.open) and gB.sill or nil, true
    end

    local function splitAt(k)
        local g = gateAt and gateAt[k]
        if not (g and not g.open and g.sill) then return nil end
        local p = gateAt[k - 1]
        local n = gateAt[k + 1]
        if (p and p.open) or (n and n.open) then return g.sill end
        return nil
    end

    local outerS = nil
    if spl.ring and spl.sharp then
        outerS = {0.0}
        for i = 1, segCount do
            local A, B    = stations[i].bot[1], stations[(i % np) + 1].bot[1]
            outerS[i + 1] = outerS[i] + ((A and B) and C.flat(B - A):length() or 0.0)
        end
    end
    for i = 1, segCount do
        local j      = (i % np) + 1
        local A, B   = stations[i], stations[j]
        local sA     = outerS and outerS[i] or A.s
        local sB     = outerS and outerS[i + 1] or ((i == np) and wrapS or B.s)
        local dA, dB = sillCut(i, j)
        local kA     = not dA and splitAt(i)
        local kB     = not dB and splitAt(j)
        for _, c in ipairs(solidRing and {1} or {1, nc}) do
            if A.bot[c] and B.bot[c] and not (winTaken and winTaken[c] and winTaken[c][i]) then
                local outward = A.side * ((c == 1) and -1 or 1)
                if (kA or kB) and mrState.orient then
                    local tA, tB = {A.top[c], {curbU(sA), curbFaceV(A.chamfer)}}, {B.top[c], {curbU(sB), curbFaceV(B.chamfer)}}
                    local bA, bB = {A.bot[c], {curbU(sA), curbFaceV(A.height)}}, {B.bot[c], {curbU(sB), curbFaceV(B.height)}}
                    local mA     = kA and {at(A, c, kA), {curbU(sA), curbFaceV(kA)}}
                    local mB     = kB and {at(B, c, kB), {curbU(sB), curbFaceV(kB)}}
                    local polys
                    if mA and mB then
                        polys = {{tA, mA, mB}, {tA, mB, tB}, {mA, bA, bB}, {mA, bB, mB}}
                    elseif mA then
                        polys = {{tB, tA, mA}, {tB, mA, bA}, {tB, bA, bB}}
                    else
                        polys = {{tA, bA, bB}, {tA, bB, mB}, {tA, mB, tB}}
                    end
                    for _, poly in ipairs(polys) do
                        local vs, uvs = {}, {}
                        for k, e in ipairs(poly) do vs[k], uvs[k] = e[1], e[2] end
                        emitFace(smCurb, vs, uvs, outward)
                    end
                else
                    local ua, ub = curbU(mr.vAt(A, c, true, sA)), curbU(mr.vAt(B, c, false, sB))
                    pushWall(smCurb, A.top[c], at(A, c, dA), at(B, c, dB), B.top[c],
                             {ua, curbFaceV(A.chamfer)},
                             {ua, curbFaceV(dA or A.height)},
                             {ub, curbFaceV(dB or B.height)},
                             {ub, curbFaceV(B.chamfer)},
                             outward)
                end
            end
        end
    end

    if keepBottom or gateAt then
        local run = stations[1].s
        for i = 1, segCount do
            local j              = (i % np) + 1
            local A, B           = stations[i], stations[j]
            local dA, dB, inGate = sillCut(i, j)
            local ds             = ((i == np) and wrapS or B.s) - A.s
            local dh             = (dB or B.height) - (dA or A.height)
            local sA             = run
            local sB             = run + math.sqrt(ds * ds + dh * dh)
            run                  = sB
            local want           = A.down
            if inGate then
                local up  = A.down * -1.0
                local fwd = A.side:cross(up)
                if fwd:dot(B.top[1] - A.top[1]) < 0 then fwd = fwd * -1.0 end
                local e = at(B, 1, dB) - at(A, 1, dA)
                local a = e:dot(fwd)
                local b = e:dot(up)
                local n = fwd * b - up * a
                if n:length() > 1e-9 then want = n end
            end
            for c = 1, nc - 1 do
                if (keepBottom or inGate) and A.bot[c] and A.bot[c + 1] and B.bot[c] and B.bot[c + 1] then
                    local sm, uv   = inGate and smCurb or smBot, inGate and curbBottomUV or botUV
                    local ua1, va1 = uv(A.cols[c].uvx, sA)
                    local ua2, va2 = uv(A.cols[c + 1].uvx, sA)
                    local ub2, vb2 = uv(B.cols[c + 1].uvx, sB)
                    local ub1, vb1 = uv(B.cols[c].uvx, sB)
                    pushQuad(sm, at(A, c, dA), at(A, c + 1, dA), at(B, c + 1, dB), at(B, c, dB),
                             {ua1, va1}, {ua2, va2}, {ub2, vb2}, {ub1, vb1}, want)
                end
            end
        end
        if gateAt then
            local function sillSeg(k)
                local gA, gB = gateAt[k], gateAt[k + 1]
                return gA and gB and gA.sill and gB.sill and (gA.open or gB.open)
                       and stations[k].bot[1] and stations[k + 1].bot[1] and true or false
            end
            local function straight(a, b)
                for m = a + 1, b - 1 do
                    local t = (stations[m].s - stations[a].s) / math.max(1e-9, stations[b].s - stations[a].s)
                    for _, c in ipairs({1, nc}) do
                        for _, key in ipairs({"sill", "floor"}) do
                            local pa = at(stations[a], c, gateAt[a][key])
                            local pb = at(stations[b], c, gateAt[b][key])
                            local pm = at(stations[m], c, gateAt[m][key])
                            if (pa + (pb - pa) * t - pm):length() > 1e-3 then return false end
                        end
                    end
                end
                return true
            end
            local k = 1
            while k < np do
                if sillSeg(k) then
                    local e = k + 1
                    while e < np and sillSeg(e) and straight(k, e + 1) do e = e + 1 end
                    local A, B   = stations[k], stations[e]
                    local gA, gB = gateAt[k], gateAt[e]
                    local sA, sB = A.s, B.s
                    for c = 1, nc - 1 do
                        if A.bot[c + 1] and B.bot[c + 1] then
                            local ua1, va1 = curbBottomUV(A.cols[c].uvx, sA)
                            local ua2, va2 = curbBottomUV(A.cols[c + 1].uvx, sA)
                            local ub2, vb2 = curbBottomUV(B.cols[c + 1].uvx, sB)
                            local ub1, vb1 = curbBottomUV(B.cols[c].uvx, sB)
                            pushQuad(smCurb, at(A, c, gA.sill), at(A, c + 1, gA.sill), at(B, c + 1, gB.sill), at(B, c, gB.sill),
                                     {ua1, va1}, {ua2, va2}, {ub2, vb2}, {ub1, vb1}, A.down * -1.0)
                            if keepBottom then
                                pushQuad(smCurb, at(A, c, gA.floor), at(A, c + 1, gA.floor), at(B, c + 1, gB.floor), at(B, c, gB.floor),
                                         {ua1, va1}, {ua2, va2}, {ub2, vb2}, {ub1, vb1}, A.down)
                            end
                        end
                    end
                    for _, c in ipairs({1, nc}) do
                        local outward = A.side * ((c == 1) and -1 or 1)
                        pushWall(smCurb, at(A, c, gA.sill), at(A, c, gA.floor), at(B, c, gB.floor), at(B, c, gB.sill),
                                 {curbU(sA), curbFaceV(gA.sill)},
                                 {curbU(sA), curbFaceV(gA.floor)},
                                 {curbU(sB), curbFaceV(gB.floor)},
                                 {curbU(sB), curbFaceV(gB.sill)},
                                 outward)
                    end
                    k = e
                else
                    k = k + 1
                end
            end
        end
    end

    if (isMesh or framed) and meshRoad.endCaps and not isClosed and not seam then
        local roleIdx = {}
        for k = 1, nc do
            if cols0[k].role then roleIdx[cols0[k].role] = k end
        end
        local defs = {
            {"outer_near", "inner_near", true},
            {"inner_near", "inner_far", false},
            {"inner_far", "outer_far", true},
        }
        if framed then
            local mid = {"inner_near"}
            for k = 1, nc do
                local r = cols0[k].role
                if r and r:sub(1, 5) == "walk_" then mid[#mid + 1] = r end
            end
            mid[#mid + 1] = "inner_far"
            for _, endSpec in ipairs({{1, -1.0}, {np, 1.0}}) do
                local idx, sign = endSpec[1], endSpec[2]
                local st        = stations[idx]
                local drop, hgt = st.chamfer, st.height
                local want      = tangents[idx] * sign
                for _, d in ipairs(winEnds[idx] and {} or defs) do
                    local roleA, roleB, outerSide = d[1], d[2], d[3]
                    local ring                    = {{roleA, false}}
                    if outerSide then
                        ring[#ring + 1] = {roleA, true}
                        if drop > 1e-6 then
                            local outerRole = (roleA == "outer_near" or roleA == "outer_far") and roleA or roleB
                            ring[#ring + 1] = {outerRole .. "_chamfer", true}
                        end
                        ring[#ring + 1] = {roleB, true}
                    else
                        for _, r in ipairs(mid) do ring[#ring + 1] = {r, true} end
                    end
                    ring[#ring + 1] = {roleB, false}
                    local pts, okRing = {}, true
                    for _, e in ipairs(ring) do
                        local ci = roleIdx[e[1]]
                        local v  = ci and (e[2] and st.top[ci] or st.bot[ci]) or nil
                        if not v then okRing = false break end
                        pts[#pts + 1] = {v = v, uv = mr.capCurbUV(st.cols[ci].uvx, 0.0, e[2] and -drop or -hgt),
                                         bottom = not e[2], ci = ci}
                    end
                    if okRing then
                        mr.pushCapRing(smCurb, st, pts, function(ci, bottom)
                            return mr.capCurbUV(st.cols[ci].uvx, 0.0, bottom and -hgt or -drop)
                        end, want)
                    end
                end
            end
            defs = {}
        end
        for _, endSpec in ipairs({{1, -1.0}, {np, 1.0}}) do
            local idx, sign = endSpec[1], endSpec[2]
            local st        = stations[idx]
            local edgeDist  = st.s
            local hgt       = st.height
            local hasCh     = st.chamfer > 1e-6
            local want      = tangents[idx] * sign
            for _, d in ipairs(winEnds[idx] and {} or defs) do
                local roleA, roleB, outerSide = d[1], d[2], d[3]
                local sm                      = outerSide and smCurb or smWalk
                local outerRole               = (roleA == "outer_near" or roleA == "outer_far") and roleA or roleB
                local ring
                if hasCh and outerSide and roleIdx[outerRole .. "_chamfer"] then
                    local ch = outerRole .. "_chamfer"
                    if roleA == outerRole then
                        ring = {{roleB, -hgt}, {roleB, 0.0}, {ch, 0.0},
                                {roleA, -st.chamfer}, {roleA, -hgt}}
                    else
                        ring = {{roleB, -hgt}, {roleB, -st.chamfer}, {ch, 0.0},
                                {roleA, 0.0}, {roleA, -hgt}}
                    end
                else
                    if sign < 0 then
                        ring = {{roleB, -hgt}, {roleB, 0.0}, {roleA, 0.0}, {roleA, -hgt}}
                    else
                        ring = {{roleA, -hgt}, {roleA, 0.0}, {roleB, 0.0}, {roleB, -hgt}}
                    end
                end
                if #ring == 5 and sign < 0 then
                    local r = {}
                    for k = #ring, 1, -1 do r[#r + 1] = ring[k] end
                    ring = r
                end
                local function uvOf(ci, z)
                    local lx = outerSide and st.cols[ci].uvx or st.cols[ci].x
                    return outerSide and mr.capCurbUV(lx, 0.0, z) or mr.capWalkUV(edgeDist, sign, lx, 0.0, z)
                end
                local pts, okRing = {}, true
                for _, e in ipairs(ring) do
                    local ci = roleIdx[e[1]]
                    local v  = ci and ((e[2] == -hgt) and st.bot[ci] or st.top[ci]) or nil
                    if not v then okRing = false break end
                    pts[#pts + 1] = {v = v, uv = uvOf(ci, e[2]), bottom = (e[2] == -hgt), ci = ci}
                end
                if okRing then
                    mr.pushCapRing(sm, st, pts, function(ci, bottom)
                        return uvOf(ci, bottom and -hgt or -(st.cols[ci].drop or 0.0))
                    end, want)
                end
            end
        end
    end

    if not isMesh and not isClosed then
        for _, e in ipairs({{1, -1.0, spl.noCapStart}, {np, 1.0, spl.noCapEnd}}) do
            local st = stations[e[1]]
            if not e[3] and st.bot[1] and st.bot[nc] then
                local function uvOf(ci, bottom)
                    return mr.capCurbUV(st.cols[ci].uvx, 0.0, bottom and -st.height or -(st.cols[ci].drop or 0.0))
                end
                local ring = {}
                for _, c in ipairs({{1, true}, {1, false}, {nc, false}, {nc, true}}) do
                    ring[#ring + 1] = {v = c[2] and st.bot[c[1]] or st.top[c[1]], uv = uvOf(c[1], c[2]), bottom = c[2], ci = c[1]}
                end
                mr.pushCapRing(smCurb, st, ring, uvOf, tangents[e[1]] * e[2])
            end
        end
    end

    local extras = {}
    if isMesh and not isClosed then
        for _, f in ipairs(features) do
            if spl[f.key] == true and not spl.light then
                for _, sm in ipairs(f.build(stations, dists, tangents, smCurb, np, M.featureDims(f, spl[f.key .. "Dims"]), spl) or {}) do extras[#extras + 1] = sm end
            end
        end
    end

    local roofMat, roofTile = nil, nil
    local eave              = nil
    if roofM then
        local want = Window.roofMat(roofM, roofM.shape == "flat" or not spl.ring)
        if want == Window.roofTiles and not scenetree.findObject("italy_bld_roof_tiles") then want = nil end
        local st         = mr.styleFor(want, "roof")
        local mat        = st and st.material
        roofMat          = mat or smWalk.material
        roofTile         = mat and {mr.styleScale(st, mat)} or {mr.walkScale()}
        local tex        = Window.modValue(roofM, "tex")
        roofTile         = {roofTile[1] * tex, roofTile[2] * tex, roofM.turn, mat and st or mr.walkStyle()}
        local grow, lift = Ornament.border(winPlan.cfg, role)
        local gutter     = {}
        for _, f in ipairs(Window.faceKeys) do gutter[f] = Window.modAt(winPlan.cfg, "gutter", f, role) or nil end
        if next(gutter) == nil then gutter = nil end
        local onRing = nil
        if spl.ring then
            local at, gables = {}, {}
            local after      = {}
            for i, k in pairs(spl.outlineCorner) do at[k] = i end
            for c, e in ipairs(spl.corners) do
                after[e.node] = spl.corners[c % #spl.corners + 1].node
            end
            for _, k in ipairs(roofM.gables or {}) do
                local i, j = at[k], after[k] and at[after[k]]
                if i and j and (j == i + 1 or (j == 1 and i == #spl.outline)) then gables[i] = k end
            end
            local back, capAt = {}, {}
            local sides       = nil
            if spl.others or roofM.gable or roofM.ridge then
                local ids, cur = C.wallIds(#spl.ring, spl.ring.soft, spl.ring.ids), nil
                sides          = {}
                for i = 1, #spl.outline do
                    cur      = spl.outlineCorner[i] or cur
                    sides[i] = cur and ids[cur] and ids[cur]:match("^(%a+)") or nil
                    if spl.others then
                        local w  = cur and C.wallName(ids[cur])
                        back[i]  = w == "left" or w == "start"
                        capAt[i] = (w == "start" or w == "end") and cur or nil
                    end
                end
            end
            local cuts = spl.others and mr.ringCuts(spl.others, spl.outline, stations[1].top[1].z - mr.touchProbe, back) or {}
            for i, k in pairs(capAt) do
                if cuts[i] and not cuts[i].whole then cuts[i] = nil end
                if cuts[i] and (roofM.shape == "hip" or roofM.shape == "mansard") and spl.outlineCorner[i] then gables[i] = k end
            end
            onRing = {wall = C.ringInset(spl.outline, -grow), gables = gables, top = stations[1].top[1].z + lift, cuts = cuts, sides = sides}
            if roofM.ring and spl.frame then
                onRing.slices = Roof.slicePlan(roofM, onRing.wall, spl.frame, gables)
                local unders  = {}
                for k, sl in ipairs(onRing.slices) do
                    sl.cuts = {}
                    for i, src in ipairs(sl.src) do sl.cuts[i] = src and cuts[src] or nil end
                    sl.m      = (sl.shape == "flat") and Roof.flatOf(roofM, sl.own and sl.own.plain) or ((sl.shape ~= (roofM.shape or "gable")) and setmetatable({shape = sl.shape}, {__index = roofM})) or roofM
                    unders[k] = Roof.outlineUnder(sl.m, sl.pts, sl.gables, onRing.top, sl.cuts, sl.noOver)
                end
                eave = function(q)
                    local best = nil
                    for _, f in ipairs(unders) do
                        local z = f(q)
                        if z then best = best and math.max(best, z) or z end
                    end
                    return best
                end
            else
                eave = Roof.outlineUnder(roofM, onRing.wall, gables, onRing.top, cuts, nil, sides)
            end
        else
            eave = Roof.under(roofM, stations, {nc = nc, np = np, tangents = tangents, grow = grow, lift = lift, cut = spl.cut})
        end
        local roofS = outerS
        if not roofS then
            roofS = {}
            for i = 1, segCount do roofS[i] = stations[i].s end
            roofS[segCount + 1] = (segCount == np) and wrapS or stations[segCount + 1].s
        end
        local roofCtx = {nc = nc, np = np, tangents = tangents, emit = emitFace, curbU = curbU, curbFaceV = curbFaceV, grow = grow, lift = lift, cut = spl.cut,
            edgeS = function(g)
                return mr.outerAt(stations, roofS, onRing.wall[g], onRing.wall[g % #onRing.wall + 1])
            end,
            gutter = gutter,
            gutterOn = spl.ring and gutter and (function()
                local ids, wallAt, cur = C.wallIds(#spl.ring, spl.ring.soft, spl.ring.ids), {}, nil
                local m                = Window.modOf(winPlan.cfg, "gutter")
                local set              = nil
                if m and m.walls then
                    set = {}
                    for _, k in ipairs(m.walls) do set[spl.wallOf and spl.wallOf[k] or k] = true end
                end
                for i = 1, #spl.outline do
                    cur       = spl.outlineCorner[i] or cur
                    wallAt[i] = cur
                end
                return function(i)
                    local k = wallAt[i]
                    if not k or (set and not set[k]) or not Window.modAt(winPlan.cfg, "gutter", ids[k], role) then return nil end
                    return ids[k]
                end
            end)() or nil,
            gutterSm = function()
                local want   = winPlan.cfg.mods.gutter.mat
                local gst    = want and mr.styleFor(want, "roof")
                local gm     = gst and gst.material or smWalk.material
                local gs     = (gst and gst.material) and gst or mr.walkStyle()
                local su, sv = mr.styleScale(gs, gm)
                local k      = "gutter|" .. tostring(gm) .. Texture.sig(gs)
                if not winSubs[k] then
                    winSubs[k]      = mr.tag(newSubmesh(gm), gs, su, sv)
                    winSubs[k].kind = "gutter"
                end
                return winSubs[k], su, sv
            end,
            wallSm = function(face) return winCtx.smFor(roofM.gwall or (face and winPlan.cfg.walls[face])) end,
            roofSm = function()
                local walkSig = Texture.sig(smWalk.tex and smWalk.tex.st)
                if not mat or (mat == smWalk.material and Texture.sig(st) == walkSig) then
                    local su, sv = mr.walkScale()
                    return smWalk, su, sv
                end
                local su, sv = mr.styleScale(st, mat)
                local k      = mat .. Texture.sig(st)
                if not winSubs[k] then winSubs[k] = mr.tag(newSubmesh(mat), st, su * tex, sv * tex) end
                return winSubs[k], su, sv
            end}
        if onRing then
            local P = {}
            for _, st in ipairs(stations) do
                if st.top[1] then P[#P + 1] = st.top[1] end
            end
            local plane = C.planeFit(P)
            if plane then
                local ref = plane(stations[1].top[1])
                roofCtx.emit = function(sm, vs, ...)
                    local out = {}
                    for k, v in ipairs(vs) do out[k] = vec3(v.x, v.y, v.z + plane(v) - ref) end
                    return emitFace(sm, out, ...)
                end
            end
            if onRing.slices then
                for _, sl in ipairs(onRing.slices) do
                    local own = setmetatable({}, {__index = roofCtx})
                    own.edgeS = function(g)
                        return sl.src[g] and mr.outerAt(stations, roofS, sl.pts[g], sl.pts[g % #sl.pts + 1]) or 0.0
                    end
                    own.gutterOn = roofCtx.gutterOn and function(i) return sl.src[i] and roofCtx.gutterOn(sl.src[i]) or nil end or nil
                    if sl.shape == "flat" then
                        own.roofSm = function()
                            local su, sv = mr.walkScale()
                            return smWalk, su, sv
                        end
                    end
                    winCtx.withStyle(roofM.gwall, function() Roof.outline(sl.m, sl.pts, sl.gables, onRing.top, own, sl.cuts, sl.noOver) end)
                end
            else
                winCtx.withStyle(roofM.gwall, function() Roof.outline(roofM, onRing.wall, onRing.gables, onRing.top, roofCtx, onRing.cuts, nil, onRing.sides) end)
            end
        else
            winCtx.withStyle(roofM.gwall, function() Roof.build(roofM, stations, roofCtx) end)
        end
    end

    if isMesh and (isClosed or seam) and spl.building and (role.roof or spl.ring) and not spl.noTop and not roofM and not openTop then
        mr.ringCap(stations, np, nc, smWalk, nil, spl.ring and "up" or nil, spl.ring and mr.holesAt(spl, "top") or nil)
    end
    if spl.ring and keepBottom then mr.ringCap(stations, np, nc, smCurb, 0.0, "down") end
    if spl.ring and winPlan and winPlan.cfg.hollow then
        local hl         = winPlan.cfg.hollow
        local floorHoles = mr.holesAt(spl, "floor")
        if role.ground then
            spl.entries          = spl.entries or {}
            mr.entryList[spl.id] = spl.entries
            for _, e in ipairs(spl.entries) do
                if e.ok then floorHoles[#floorHoles + 1] = e.box end
            end
            mr.entryWalls(spl.entries, (hl.floor and winCtx and winCtx.smFor(hl.floor)) or smCurb)
        end
        local along = mr.innerAlong(spl, winPlan.placed)
        local function cap(key, lift, only, holes)
            if not (key and winCtx) then return mr.ringCap(stations, np, nc, smWalk, lift, only, holes, nil, along) end
            winCtx.withStyle(key, function() mr.ringCap(stations, np, nc, winCtx.smFor(key), lift, only, holes, true, along) end)
        end
        cap(hl.floor, capGap, "up", floorHoles)
        if not openTop then
            local tops = mr.holesAt(spl, "top")
            cap(hl.top, -Window.hollowSlab, "down", tops)
            mr.slabSides(tops, spl.points[1].z, (hl.top and winCtx and winCtx.smFor(hl.top)) or smWalk)
        end
        spl.insideMods = mr.insideWalls(spl, winPlan.cfg, winCtx, smCurb)
    end
    if winPlan and spl.stairs then require("editor/mage/modules/Inside").toDoor(spl.stairs, winPlan.placed) end
    if spl.ring and (spl.stairs or spl.entries) then spl.stairMeshes = mr.stairsMeshes(spl) end

    local out = {}
    if #smCurb.faces > 0 then out[#out + 1] = smCurb end
    if #smWalk.faces > 0 then out[#out + 1] = smWalk end
    if smBot ~= smCurb and #smBot.faces > 0 then out[#out + 1] = smBot end
    for _, sm in ipairs(extras) do
        if #sm.faces > 0 then out[#out + 1] = sm end
    end
    for _, sm in ipairs(spl.insideMods or {}) do out[#out + 1] = sm end
    for _, sm in ipairs(spl.stairMeshes or {}) do out[#out + 1] = sm end
    local dropKeys = tableKeysSorted(dropSubs)
    for _, k in ipairs(dropKeys) do
        if #dropSubs[k].sm.faces > 0 then out[#out + 1] = dropSubs[k].sm end
    end
    local mats = tableKeysSorted(winSubs or {})
    for _, mat in ipairs(mats) do
        if winSubs[mat] ~= smCurb and winSubs[mat] ~= smWalk and #winSubs[mat].faces > 0 then out[#out + 1] = winSubs[mat] end
    end
    if isMesh and spl.parkSig and spl.parkProbe then
        local list = {}
        for _, pl in ipairs(winPlan and winPlan.placed or {}) do
            if pl.row and pl.row.park and not pl.gone and not pl.exit and pl.width and pl.inward and pl.inward:length() > 1e-9 then
                list[#list + 1] = {o = vec3(pl.origin.x, pl.origin.y, pl.origin.z), w = pl.width, inward = pl.inward:normalized(),
                                   slant = pl.slant and {l = pl.slant.l, r = pl.slant.r, w = pl.width, u = pl.along:normalized()} or nil}
            end
        end
        mr.parks[spl.id] = {sig = spl.parkSig, list = list, land = Window.parkLand(list)}
    end
    if winPlan then
        local ctx = {id = spl.id, nc = nc, np = np, tangents = tangents, role = role, under = spl.under, base = spl.home and spl.home.z, noFoot = spl.noFoot, roofMat = roofM and not roofM.part and roofMat or nil,
                     roofTile = roofTile, tileOf = tileOf, eave = eave, feet = {}}
        if spl.ring then
            local spot = {}
            for i, k in pairs(spl.outlineCorner) do spot[k] = spl.outline[i] end
            local ids             = C.wallIds(#spl.ring, spl.ring.soft, spl.ring.ids)
            ctx.walls, ctx.wallOf = {}, spl.wallOf
            for c, e in ipairs(spl.corners) do ctx.walls[c] = {node = e.node, key = ids[e.node], name = C.wallName(ids[e.node]), p = spot[e.node]} end
        end
        for _, pl in ipairs(winPlan.placed or {}) do pl.push, pl.front, pl.facing = nil, nil, nil end
        local trims = Ornament.build(winPlan, stations, ctx)
        if winCtx and not spl.noFoot then Window.footings(winPlan, winCtx, ctx.feet) end
        for _, pl in ipairs(winPlan.placed or {}) do
            local on   = Window.modAt(winPlan.cfg, pl.row.at and "doors" or "windows", pl.wall or pl.face)
            local dae  = pl.dae or pl.row.dae
            local back = spl.ring and pl.row.park and pl.face == "left" and not winPlan.cfg.hollow
            local m    = on and dae and not pl.gone and not back and not (pl.exit and pl.face ~= "right") and Modules.model(dae)
            if m then
                local c    = (pl.face == "right" and 1) or (pl.face == "left" and nc) or nil
                local side = c and not pl.facing and pl.along and pl.along:length() > 1e-9
                local dir  = pl.inward
                if side then
                    local u = pl.along:normalized()
                    dir     = vec3(-u.y, u.x, 0)
                    if dir:dot(pl.inward) < 0 then dir = dir * -1.0 end
                end
                local inward   = pl.facing and pl.facing * -1.0 or dir
                local line, xs = nil, nil
                if side then line, xs = mr.faceLine(stations, c, pl.origin, pl.along:normalized(), dir, math.max(m.hi.x - m.lo.x, m.hi.z - m.lo.z) + 1.0) end
                local bend = line and Modules.onFace(dae)
                if bend then
                    local sgn  = pl.along:normalized():dot(dir:normalized():cross(vec3(0, 0, 1)))
                    local cuts = {}
                    for _, x in ipairs(xs) do cuts[#cuts + 1] = (m.cx or 0.0) + x * sgn end
                    local cm     = Modules.cutAt(m, "x", cuts)
                    cm.cx, cm.pz = m.cx, m.pz
                    m            = cm
                end
                local sink = (pl.flat or Modules.onFace(dae)) and 0.0 or pl.sink or winPlan.sink[pl.face]
                local fit  = 0.0
                if pl.bay then
                    fit = pl.bay.out
                elseif line and not bend then
                    local x0, x1 = m.lo.x - (m.cx or 0.0), m.hi.x - (m.cx or 0.0)
                    fit          = mr.pushOut(line, pl.origin, dir, math.min(x0, -x1), math.max(x1, -x0), pl.origin.z, pl.origin.z + (pl.height or 0.0), xs)
                end
                local spot   = pl.facing and (pl.front + inward * sink) or (pl.origin + dir * (sink - (pl.push or 0.0) - fit))
                spot         = spot - vec3(0, 0, Modules.sill(dae))
                local placed = Modules.place(m, spot, inward)
                if bend then mr.bend(placed, line, pl.origin, pl.along:normalized(), dir) end
                for _, sm in ipairs(pl.slant and pl.face == "right" and mr.slopeLegs(placed, pl) or {}) do placed[#placed + 1] = sm end
                for _, sm in ipairs(placed) do
                    sm.kind, sm.slot, sm.fi = pl.row.at and "doors" or "windows", pl.slot, pl.fi
                    sm.read, sm.legacy      = pl.read, pl.legacy
                    sm.along, sm.out        = pl.along, inward * -1.0
                    out[#out + 1]           = sm
                end
            elseif spl.ring and pl.row.at and not pl.gone and not back and not (pl.exit and pl.face ~= "right") and pl.along and pl.along:length() > 1e-9 and (pl.height or 0.0) > 0.0 then
                out[#out + 1] = mr.spotOf(pl)
            end
        end
        for _, sm in ipairs(trims) do out[#out + 1] = sm end
    end
    if spl.kind then mr.deckEdge(spl, stations, nc) end
    for _, sm in ipairs(spl.deck and mr.deckMarks(spl, stations, nc) or {}) do out[#out + 1] = sm end
    if #out == 0 then return nil end
    return mr.placeAll(out)
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.buildRoadMesh = function(spl)
    local up, turn                = mrState.up, mrState.turnScale
    local out                     = buildRoadMesh(spl)
    mrState.up, mrState.turnScale = up, turn
    return out
end
M.curbFaceV        = curbFaceV
M.curbMaterialName = curbMaterialName
M.curbTopV         = curbTopV
M.curbU            = curbU
M.emitFace         = emitFace
M.loadStyles       = loadStyles
M.mrState          = mrState
M.newSubmesh       = newSubmesh
M.pushNormal       = pushNormal
M.pushQuad         = pushQuad
M.pushTri          = pushTri
M.pushUV           = pushUV
M.pushVert         = pushVert
M.pushWall         = pushWall
M.resolveStyle     = resolveStyle
M.smoothPath       = smoothPath
M.smoothWidths     = smoothWidths
M.terrainZ         = terrainZ
M.walkMaterialName = walkMaterialName
M.mr               = mr
M.features         = features

M.styleFile        = styleFile
M.getStyleCfg      = function() return styleCfg end
M.getStyleErr      = function() return styleErr end
M.setStyleKeys     = function(curb, walk) curbKey, walkKey = curb, walk end
M.featureOverrides = function(f, raw)
    if type(raw) == "string" and raw ~= "" then
        local ok, v = pcall(jsonDecode, raw)
        raw         = ok and v or nil
    end
    if type(raw) ~= "table" then return nil end
    local out, any = {}, false
    for _, fd in ipairs(f.fields or {}) do
        local v = raw[fd.key]
        if type(v) == "number" then
            out[fd.key] = clamp(v, fd.min, fd.max)
            any         = true
        end
    end
    return any and out or nil
end
M.settings   = S
M.curb       = curb
M.curbLimits = curbLimits
M.curbDimsOf = curbDimsOf
M.setCurb    = setCurb
M.profileOf  = profileOf

M.featureDims = function(f, over)
    local out = {}
    if f.defaults then
        for k, v in pairs(f.defaults()) do out[k] = v end
    end
    for k, v in pairs(M.featureOverrides(f, over) or {}) do out[k] = v end
    return out
end
M.registerFeature = function(f)
    for i, g in ipairs(features) do
        if g.key == f.key then features[i] = f return end
    end
    features[#features + 1] = f
end

return M
