-- =============================================================================
-- MaGE - the shape of a deck's top: corners, arcs, whole edges, round corners, the height of its faces
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local tiny = 1e-6

local function n(p) return #p.pts end

local function centre(p)
    local x, y = 0.0, 0.0
    for _, q in ipairs(p.pts) do x, y = x + q[1], y + q[2] end
    return x / math.max(1, n(p)), y / math.max(1, n(p))
end

local function turning(p)
    local a = 0.0
    for i, q in ipairs(p.pts) do
        local r = p.pts[i % n(p) + 1]
        a       = a + q[1] * r[2] - r[1] * q[2]
    end
    return (a >= 0) and 1.0 or -1.0
end

local function top(p) return p.rings[#p.rings] end

local function shiftKeys(t, from, d, count)
    if not t then return t end
    local out = {}
    for k, v in pairs(t) do
        local i = tonumber(k)
        if i and i == math.floor(i) then
            if d < 0 and i == from then
                v = nil
            elseif i > from then
                i = i + d
            end
            if v ~= nil and i >= 1 and i <= count then out[tostring(i)] = v end
        else
            out[k] = v
        end
    end
    return out
end

local function shiftTex(tex, from, d, count)
    local out = {}
    for k, v in pairs(tex or {}) do
        local i = type(k) == "string" and tonumber(k:match("^s(%d+)$"))
        if i then
            if d < 0 and i == from then
                v = nil
            elseif i > from then
                i = i + d
            end
            if v ~= nil and i >= 1 and i <= count then out["s" .. i] = v end
        else
            out[k] = v
        end
    end
    return out
end

M.edgeOf = function(p, i)
    local a, b   = p.pts[i], p.pts[i % n(p) + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local c      = math.sqrt(dx * dx + dy * dy)
    if c < tiny then return a, b, c, 0, 0 end
    local s = turning(p)
    return a, b, c, dy / c * s, -dx / c * s
end

M.sagOf = function(p, i)
    local _, _, c = M.edgeOf(p, i)
    return (p.bulge[i] or 0.0) * c * turning(p)
end

M.setSag = function(p, i, sag)
    local _, _, c = M.edgeOf(p, i)
    if c < tiny then return false end
    local b = sag / c * turning(p)
    p.bulge[i] = (math.abs(b) > 1e-4) and math.max(-4.0, math.min(4.0, b)) or 0.0
    return true
end

M.arcMid = function(p, i)
    local a, b, _, nx, ny = M.edgeOf(p, i)
    local s               = M.sagOf(p, i)
    return {(a[1] + b[1]) / 2.0 + nx * s, (a[2] + b[2]) / 2.0 + ny * s}
end

M.moveCorner = function(p, i, x, y)
    p.pts[i] = {x, y}
    return true
end

M.addCorner = function(p, i, x, y)
    local count = n(p)
    if count >= 256 then return false, "a deck has 256 corners at most" end
    local sag = M.sagOf(p, i)
    table.insert(p.pts, i + 1, {x, y})
    table.insert(p.bulge, i + 1, 0.0)
    p.bulge[i] = 0.0
    if math.abs(sag) > 1e-4 then
        M.setSag(p, i, sag / 4.0)
        M.setSag(p, i + 1, sag / 4.0)
    end
    p.rounds = shiftKeys(p.rounds, i, 1, count + 1)
    if p.railing and p.railing.sides then
        local s = shiftKeys(p.railing.sides, i, 1, count + 1)
        if p.railing.sides[tostring(i)] then s[tostring(i + 1)] = true end
        p.railing.sides = s
    end
    p.tex = shiftTex(p.tex, i, 1, count + 1)
    return true
end

M.dropCorner = function(p, i)
    local count = n(p)
    if count <= 3 then return false, "a deck needs three corners at least" end
    table.remove(p.pts, i)
    table.remove(p.bulge, i)
    local prev = (i - 2) % (count - 1) + 1
    p.bulge[prev] = 0.0
    p.rounds = shiftKeys(p.rounds, i, -1, count - 1)
    if p.rounds and next(p.rounds) == nil then p.rounds = nil end
    if p.railing and p.railing.sides then p.railing.sides = shiftKeys(p.railing.sides, i, -1, count - 1) end
    p.tex = shiftTex(p.tex, i, -1, count - 1)
    return true
end

M.pushEdge = function(p, i, d)
    local _, _, c, nx, ny = M.edgeOf(p, i)
    if c < tiny then return false end
    local j = i % n(p) + 1
    for _, k in ipairs({i, j}) do p.pts[k] = {p.pts[k][1] + nx * d, p.pts[k][2] + ny * d} end
    return true
end

M.canRound = function(p, i)
    local prev = (i - 2) % n(p) + 1
    return math.abs(p.bulge[prev] or 0.0) < tiny and math.abs(p.bulge[i] or 0.0) < tiny
end

M.roundOf = function(p, i)
    return p.rounds and tonumber(p.rounds[tostring(i)]) or 0.0
end

M.setRound = function(p, i, r)
    if not M.canRound(p, i) then return false, "a corner next to an arc can not be round: straighten the arc first" end
    p.rounds = p.rounds or {}
    p.rounds[tostring(i)] = (r > 0.001) and math.min(r, 100.0) or nil
    if next(p.rounds) == nil then p.rounds = nil end
    return true
end

M.thick = function(p)
    return top(p).h - p.rings[1].h
end

local function legsFollow(p)
    if p.legs then p.legs.len = math.max(0.05, p.o.z) end
end

M.raiseTop = function(p, d)
    local h0 = M.thick(p)
    local h1 = h0 + d
    if h1 < 0.02 then return false, "too thin" end
    local k = h1 / h0
    for idx, r in ipairs(p.rings) do
        if idx > 1 then
            r.h  = p.rings[1].h + (r.h - p.rings[1].h) * k
            r.su = 1.0 + (r.su - 1.0) * k
            r.sv = 1.0 + (r.sv - 1.0) * k
            if r.ox then r.ox = r.ox * k end
            if r.oy then r.oy = r.oy * k end
        end
    end
    return true
end

M.lowerBottom = function(p, d)
    local h0 = M.thick(p)
    local h1 = h0 + d
    if h1 < 0.02 then return false, "too thin" end
    if p.o.z - d < 0.0 then return false, "the bottom can not go under the ground" end
    local k      = h1 / h0
    local t      = top(p)
    local fu, fv = t.su - (t.su - 1.0) * k, t.sv - (t.sv - 1.0) * k
    if fu < 0.05 or fv < 0.05 then return false, "the sides would cross: the bottom can not go lower" end
    local cx, cy = centre(p)
    local ox, oy = (t.ox or 0.0) * (1.0 - k), (t.oy or 0.0) * (1.0 - k)
    for idx, q in ipairs(p.pts) do p.pts[idx] = {cx + ox + (q[1] - cx) * fu, cy + oy + (q[2] - cy) * fv} end
    t.su, t.sv   = t.su / fu, t.sv / fv
    local nx, ny = centre(p)
    local tx, ty = cx + (t.ox or 0.0), cy + (t.oy or 0.0)
    t.ox, t.oy   = tx - nx, ty - ny
    if math.abs(t.ox) < tiny then t.ox = nil end
    if math.abs(t.oy) < tiny then t.oy = nil end
    p.o.z = p.o.z - d
    for idx, r in ipairs(p.rings) do
        if idx > 1 then r.h = r.h + d end
    end
    legsFollow(p)
    return true
end

M.axisOf = function(p, i)
    local _, _, _, nx, ny = M.edgeOf(p, i)
    if math.abs(nx) >= math.abs(ny) then return 1, (nx >= 0) and 1 or -1 end
    return 2, (ny >= 0) and 1 or -1
end

local function span(p, ax)
    local lo, hi = math.huge, -math.huge
    for _, q in ipairs(p.pts) do lo, hi = math.min(lo, q[ax]), math.max(hi, q[ax]) end
    return lo, hi
end

M.topSpan = function(p, ax)
    local t      = top(p)
    local cx, cy = centre(p)
    local c      = (ax == 1) and cx or cy
    local s      = (ax == 1) and t.su or t.sv
    local o      = (ax == 1) and (t.ox or 0.0) or (t.oy or 0.0)
    local lo, hi = span(p, ax)
    return c + o + (lo - c) * s, c + o + (hi - c) * s
end

local function setTop(p, ax, L, H)
    local t      = top(p)
    local cx, cy = centre(p)
    local c      = (ax == 1) and cx or cy
    local lo, hi = span(p, ax)
    if hi - lo < tiny or H - L < 0.05 then return false end
    local s = (H - L) / (hi - lo)
    local o = L - c - (lo - c) * s
    if ax == 1 then t.su, t.ox = s, (math.abs(o) > tiny) and o or nil else t.sv, t.oy = s, (math.abs(o) > tiny) and o or nil end
    return true
end

M.pushTop = function(p, i, d)
    local ax, sg = M.axisOf(p, i)
    local L, H   = M.topSpan(p, ax)
    if sg > 0 then H = H + d else L = L - d end
    if H - L < 0.05 then return false, "the top would be gone" end
    return setTop(p, ax, L, H)
end

M.pushBottom = function(p, i, d)
    local ax, sg   = M.axisOf(p, i)
    local L, H     = M.topSpan(p, ax)
    local lo, hi   = span(p, ax)
    local nlo, nhi = lo, hi
    if sg > 0 then nhi = hi + d else nlo = lo - d end
    if nhi - nlo < 0.05 then return false, "the bottom would be gone" end
    local k = (nhi - nlo) / (hi - lo)
    for idx, q in ipairs(p.pts) do
        local v = nlo + (q[ax] - lo) * k
        p.pts[idx] = (ax == 1) and {v, q[2]} or {q[1], v}
    end
    return setTop(p, ax, L, H)
end

M.centre = centre
M.top    = top

return M
