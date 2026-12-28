-- =============================================================================
-- MaGE - lowered curbs of a sidewalk and which side its road is on
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local roadReach = 30.0
local roads     = {auto = true, right = true, left = true}
local alongLim  = {width = {0.5, 20.0}, gap = {-10.0, 10.0}}
local fixMax    = 32
local fixKinds  = {cross = true, park = true}

local dropMax    = 16
local dropSides  = {road = true, both = true, far = true}
local dropLimits = {
    at    = {0.0, 100000.0, 0.0},
    shift = {-50.0, 50.0, 0.0},
    len   = {0.2, 50.0, 3.0},
    ramp  = {0.0, 20.0, 1.0},
    depth = {0.0, 0.5, 0.08},
    band  = {0.2, 20.0, 1.0},
}

-- =============================================================================
-- STATE
-- =============================================================================

local sideCache = {}

-- =============================================================================
-- VALUE
-- =============================================================================

local function num(v, lim)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then return nil end
    return math.max(lim[1], math.min(lim[2], v))
end

local function parse(str)
    local cfg = {road = "auto"}
    if type(str) ~= "string" or str == "" then return cfg end
    local ok, d = pcall(jsonDecode, str)
    if not ok or type(d) ~= "table" then return cfg end
    cfg.road  = roads[d.road] and d.road or "auto"
    cfg.flip  = d.flip == true or nil
    cfg.cross = d.cross == true or nil
    cfg.park  = d.park == true or nil
    cfg.ends  = (d.ends == "round" or d.ends == "flat") and d.ends or nil
    cfg.bend  = (d.bend == "sharp") and d.bend or nil
    cfg.width = num(d.width, alongLim.width)
    cfg.gap   = num(d.gap, alongLim.gap)
    return cfg
end

local function encode(cfg)
    if not cfg or (not cfg.flip and not cfg.cross and not cfg.park and not cfg.ends and not cfg.bend and not cfg.width and not cfg.gap and (cfg.road or "auto") == "auto") then return "" end
    return C.encode({road = (cfg.road ~= "auto") and cfg.road or nil, flip = cfg.flip or nil, cross = cfg.cross or nil, park = cfg.park or nil, ends = cfg.ends, bend = cfg.bend,
                       width = cfg.width and C.roundTo(cfg.width, 1000) or nil, gap = cfg.gap and C.roundTo(cfg.gap, 1000) or nil})
end

-- =============================================================================
-- LINES
-- =============================================================================

local function rightAt(pts, i)
    local a, b = pts[math.max(1, i - 1)], pts[math.min(#pts, i + 1)]
    local d    = C.flat(b - a)
    if d:length() < 1e-9 then return vec3(1, 0, 0) end
    d = d:normalized()
    return vec3(d.y, -d.x, 0)
end

-- =============================================================================
-- ROAD SIDE
-- =============================================================================

local function foundSign(road, cfg)
    if cfg.road == "right" then return 1 end
    if cfg.road == "left" then return -1 end
    local pts = road.points
    local key = tostring(road.id) .. string.format("|%.1f,%.1f|%.1f,%.1f", pts[1].x, pts[1].y, pts[#pts].x, pts[#pts].y)
    local hit = sideCache[key]
    if hit then return hit end
    local mid        = math.max(1, math.floor((#pts + 1) / 2))
    local p, r       = pts[mid], rightAt(pts, mid)
    local best, sign = roadReach, 1
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local obj = scenetree.findObject(nm)
        local dv  = obj and tonumber(C.objField(obj, "drivability"))
        if dv and dv > 0 and obj:getID() ~= road.id then
            for i = 0, obj:getNodeCount() - 1 do
                local q = obj:getNodePosition(i)
                local d = C.flat(vec3(q.x, q.y, q.z) - p)
                if d:length() < best then best, sign = d:length(), (d:dot(r) >= 0) and 1 or -1 end
            end
        end
    end
    sideCache[key] = sign
    return sign
end

local function roadSign(road, cfg)
    local sign = foundSign(road, cfg)
    return cfg.flip and -sign or sign
end

-- =============================================================================
-- LOWERED CURBS
-- =============================================================================

local function parseDrops(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local ok, d = pcall(jsonDecode, str)
    if not ok or type(d) ~= "table" then return out end
    for _, e in ipairs(d) do
        if type(e) == "table" and #out < dropMax and tonumber(e.at) then
            local o = {side = dropSides[e.side] and e.side or "road"}
            for k, lim in pairs(dropLimits) do o[k] = num(e[k], lim) end
            if type(e.tex) == "string" and e.tex ~= "" then o.tex = e.tex end
            if type(e.mid) == "string" and e.mid ~= "" then o.mid = e.mid end
            out[#out + 1] = o
        end
    end
    return out
end

local function encodeDrops(list)
    if #list == 0 then return "" end
    local out = {}
    for i, e in ipairs(list) do
        local o = {at = C.roundTo(e.at, 1000), side = (e.side ~= "road") and e.side or nil, tex = e.tex, mid = e.mid}
        for k in pairs(dropLimits) do
            if k ~= "at" and e[k] ~= nil then o[k] = C.roundTo(e[k], 1000) end
        end
        out[i] = o
    end
    return C.encode(out)
end

local function parseFixes(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local ok, d = pcall(jsonDecode, str)
    if not ok or type(d) ~= "table" then return out end
    for _, e in ipairs(d) do
        local x, y = type(e) == "table" and tonumber(e.x), type(e) == "table" and tonumber(e.y)
        if x and y and fixKinds[e.kind] and #out < fixMax then
            local o = {kind = e.kind, x = x, y = y, off = e.off == true or nil, side = dropSides[e.side] and e.side or nil}
            for k, lim in pairs(dropLimits) do
                if k ~= "at" then o[k] = num(e[k], lim) end
            end
            if type(e.tex) == "string" and e.tex ~= "" then o.tex = e.tex end
            if type(e.mid) == "string" and e.mid ~= "" then o.mid = e.mid end
            out[#out + 1] = o
        end
    end
    return out
end

local function encodeFixes(list)
    if #list == 0 then return "" end
    local out = {}
    for i, e in ipairs(list) do
        local o = {kind = e.kind, x = C.roundTo(e.x, 1000), y = C.roundTo(e.y, 1000), off = e.off or nil, side = e.side, tex = e.tex, mid = e.mid}
        for k in pairs(dropLimits) do
            if k ~= "at" and e[k] ~= nil then o[k] = C.roundTo(e[k], 1000) end
        end
        out[i] = o
    end
    return C.encode(out)
end

local function fixFor(list, kind, p, tol)
    local best, bd = nil, tol
    for i, e in ipairs(list or {}) do
        local d = math.sqrt((e.x - p.x) ^ 2 + (e.y - p.y) ^ 2)
        if e.kind == kind and d <= bd then best, bd = i, d end
    end
    return best and list[best] or nil, best
end

local function dropValue(e, k)
    if e[k] ~= nil then return e[k] end
    return dropLimits[k][3]
end

local function dropEdges(list)
    local out = {}
    for _, e in ipairs(list) do
        local c, h, r = e.at + dropValue(e, "shift"), dropValue(e, "len") / 2.0, dropValue(e, "ramp")
        for _, s in ipairs({c - h - r, c - h, c + h, c + h + r}) do out[#out + 1] = s end
    end
    table.sort(out)
    return out
end

local function gapOf(e, s)
    local d = math.abs(s - e.at - dropValue(e, "shift"))
    if e.total then d = math.min(d % e.total, e.total - d % e.total) end
    return d
end

local function dropAlong(e, s)
    local d    = gapOf(e, s)
    local h, r = dropValue(e, "len") / 2.0, dropValue(e, "ramp")
    if d <= h + 1e-9 then return 1.0 end
    if r > 1e-9 and d < h + r then return 1.0 - (d - h) / r end
    return 0.0
end

local function dropIn(e, s)
    return gapOf(e, s) <= dropValue(e, "len") / 2.0 + dropValue(e, "ramp") + 1e-6
end

local function dropAcross(e, x, hw, sign)
    if e.side == "both" then return 1.0 end
    local edge = (e.side == "far" and sign or -sign) * hw
    return math.max(0.0, math.min(1.0, 1.0 - math.abs(x - edge) / dropValue(e, "band")))
end

local function project(pts, q, closed)
    local best, bs, acc = math.huge, 0.0, 0.0
    local n, qx, qy     = #pts, q.x, q.y
    for i = 1, closed and n or (n - 1) do
        local a, b   = pts[i], pts[(i % n) + 1]
        local ax, ay = a.x, a.y
        local dx, dy = b.x - ax, b.y - ay
        local l2     = dx * dx + dy * dy
        local t      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((qx - ax) * dx + (qy - ay) * dy) / l2)) or 0.0
        local ex, ey = ax + dx * t - qx, ay + dy * t - qy
        local dd     = math.sqrt(ex * ex + ey * ey)
        local len    = math.sqrt(l2)
        if dd < best then best, bs = dd, acc + len * t end
        acc = acc + len
    end
    return bs, best, acc
end

local function pointAt(pts, s)
    local acc = 0.0
    for i = 1, #pts - 1 do
        local l = C.flat(pts[i + 1] - pts[i]):length()
        if acc + l >= s or i == #pts - 1 then
            local t = (l > 1e-9) and math.max(0.0, math.min(1.0, (s - acc) / l)) or 0.0
            return pts[i] + (pts[i + 1] - pts[i]) * t
        end
        acc = acc + l
    end
    return pts[1]
end

local function reset()
    sideCache = {}
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.parse       = parse
M.encode      = encode
M.roadSign    = roadSign
M.reset       = reset
M.dropLimits  = dropLimits
M.parseDrops  = parseDrops
M.encodeDrops = encodeDrops
M.dropValue   = dropValue
M.parseFixes  = parseFixes
M.encodeFixes = encodeFixes
M.fixFor      = fixFor
M.alongLim    = alongLim
M.dropEdges   = dropEdges
M.dropAlong   = dropAlong
M.dropIn      = dropIn
M.dropAcross  = dropAcross
M.project     = project
M.pointAt     = pointAt

return M
