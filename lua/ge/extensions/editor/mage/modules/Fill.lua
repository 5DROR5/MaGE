-- =============================================================================
-- MaGE - streets divided into lots, a building on each lot
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local res       = 0.5
local band      = 2.0
local ringTol   = 0.05
local sample    = 1.0
local cornerArm = 4.0
local cornerMin = math.rad(45.0)
local narrowMax = 15.0
local rayMax    = 40.0
local tipReach  = 24.0
local frontMin  = 4.0
local lineTol   = 0.4
local softMax   = math.rad(20.0)
local chamfer   = 0.8
local flatTol   = 0.3
local kinkLeast = 5.0
local kinkOdds  = 0.4
local kinkMin   = 0.15
local kinkMax   = 0.4
local areaMin   = 16.0
local bucket    = 8.0
local snapNear  = 1.5
local loopLeast = 10.0
local keyOff    = 2 ^ 20
local keyMul    = 2 ^ 21
local tile      = 16
local ownBand   = 1.5

local backKeep  = 0.5
local sideNear  = 1.0
local wallLeast = 0.5
local tidyGrow  = 0.1
local needle    = math.rad(170.0)
local backTouch = 0.01
local edgeSkip  = 0.75
local frontSkip = 1.5
local ownTol    = 0.75
local cornerFar = 2.5
local tipWide   = 3.0
local wideLeast = 3.5
local pastMost  = 0.2
local endNear   = 6.0
local endSame   = math.cos(math.rad(30.0))

local street, yard = 0, -1

-- =============================================================================
-- UTILITIES
-- =============================================================================

local floor, sqrt, abs, min, max = math.floor, math.sqrt, math.abs, math.min, math.max

local function key(ix, iy)
    return (ix + keyOff) * keyMul + (iy + keyOff)
end

local function unkey(k)
    local ix = floor(k / keyMul)
    return ix - keyOff, k - ix * keyMul - keyOff
end

local function segNear(px, py, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local l2     = dx * dx + dy * dy
    local t      = (l2 > 1e-12) and max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2)) or 0.0
    local qx, qy = ax + dx * t - px, ay + dy * t - py
    return sqrt(qx * qx + qy * qy), t
end

local function newBuckets()
    return {cells = {}, visit = 0}
end

local function bucketAdd(g, it, lx, ly, hx, hy)
    for ix = floor(lx / bucket), floor(hx / bucket) do
        for iy = floor(ly / bucket), floor(hy / bucket) do
            local k = key(ix, iy)
            local l = g.cells[k]
            if not l then
                l          = {}
                g.cells[k] = l
            end
            l[#l + 1] = it
        end
    end
end

local function bucketNear(g, lx, ly, hx, hy)
    g.visit   = g.visit + 1
    local v   = g.visit
    local out = {}
    for ix = floor(lx / bucket), floor(hx / bucket) do
        for iy = floor(ly / bucket), floor(hy / bucket) do
            for _, it in ipairs(g.cells[key(ix, iy)] or {}) do
                if it.seen ~= v then
                    it.seen       = v
                    out[#out + 1] = it
                end
            end
        end
    end
    return out
end

local function area(pts)
    local a = 0.0
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1]
        a          = a + p[1] * q[2] - q[1] * p[2]
    end
    return a / 2.0
end

local function simplify(pts, tol, i0, i1, keep)
    keep   = keep or {}
    i0, i1 = i0 or 1, i1 or #pts
    keep[i0], keep[i1] = true, true
    local a, b    = pts[i0], pts[i1]
    local far, at = -1.0, nil
    for i = i0 + 1, i1 - 1 do
        local d = segNear(pts[i][1], pts[i][2], a[1], a[2], b[1], b[2])
        if d > far then far, at = d, i end
    end
    if at and far > tol then
        simplify(pts, tol, i0, at, keep)
        simplify(pts, tol, at, i1, keep)
    end
    return keep
end

local function thinned(pts, tol)
    if #pts <= 2 then return pts end
    local keep = simplify(pts, tol)
    local out  = {}
    for i, p in ipairs(pts) do
        if keep[i] then out[#out + 1] = p end
    end
    return out
end

local function rng(seed)
    local x = floor(abs(seed or 1)) % 2147483646 + 1
    return function()
        x = (x * 16807) % 2147483647
        return (x - 1) / 2147483646
    end
end

local function wrap(s, L)
    s = s % L
    if s < 0 then s = s + L end
    return s
end

local function ahead(a, b, L)
    return wrap(b - a, L)
end

-- =============================================================================
-- FIELD
-- =============================================================================

local function tileOf(f, ix, iy, make)
    local tk = key(floor(ix / tile), floor(iy / tile))
    local t  = f.tiles[tk]
    if not t and make then
        t = {}
        for j = 1, tile * tile do t[j] = f.empty end
        f.tiles[tk]           = t
        f.order[#f.order + 1] = tk
    end
    return t, (iy % tile) * tile + ix % tile + 1
end

local function newField(empty)
    return {tiles = {}, order = {}, empty = empty}
end

local function splat(job, line)
    local f, rv, ro = job.f, job.rv, job.ro
    local road      = not line.walk
    local pts       = line.pts
    for i = 2, #pts do
        local a, b   = pts[i - 1], pts[i]
        local ha, hb = a[4] + line.reach, b[4] + line.reach
        local R      = max(ha, hb) + band
        local x0, x1 = floor((min(a[1], b[1]) - R) / res), floor((max(a[1], b[1]) + R) / res) + 1
        local y0, y1 = floor((min(a[2], b[2]) - R) / res), floor((max(a[2], b[2]) + R) / res) + 1
        for ix = x0, x1 do
            local px = ix * res
            for iy = y0, y1 do
                local d, u = segNear(px, iy * res, a[1], a[2], b[1], b[2])
                local v    = d - (ha + (hb - ha) * u)
                if v < band then
                    local t, j = tileOf(f, ix, iy, true)
                    if v < t[j] then t[j] = v end
                    if road and v > -ownBand then
                        local tv, k = tileOf(rv, ix, iy, true)
                        if v < tv[k] then
                            tv[k]                       = v
                            tileOf(ro, ix, iy, true)[k] = line
                        end
                    end
                end
            end
        end
    end
end

local function val(f, ix, iy)
    local t, j = tileOf(f, ix, iy)
    return t and t[j] or band
end

local function fieldAt(f, x, y)
    local ix, iy = floor(x / res), floor(y / res)
    local u, v   = x / res - ix, y / res - iy
    local a, b   = val(f, ix, iy), val(f, ix + 1, iy)
    local c, d   = val(f, ix, iy + 1), val(f, ix + 1, iy + 1)
    return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v
end

-- =============================================================================
-- RINGS
-- =============================================================================

local function cross(v0, v1, x0, y0, x1, y1)
    local u = v0 / (v0 - v1)
    return x0 + (x1 - x0) * u, y0 + (y1 - y0) * u
end

local ringOf

local function contour(job, late)
    local f  = job.f
    local ct = job.ct
    if not ct then
        ct     = {nxt = {}, pos = {}, ti = 0}
        job.ct = ct
    end
    local nxt, pos = ct.nxt, ct.pos
    while ct.ti < #f.order do
        ct.ti        = ct.ti + 1
        local tx, ty = unkey(f.order[ct.ti])
        local t      = f.tiles[f.order[ct.ti]]
        for j = 1, tile * tile do
            if t[j] < band then
                local ix, iy = tx * tile + (j - 1) % tile, ty * tile + floor((j - 1) / tile)
                local v      = {t[j], val(f, ix + 1, iy), val(f, ix + 1, iy + 1), val(f, ix, iy + 1)}
                local free   = {v[1] > 0, v[2] > 0, v[3] > 0, v[4] > 0}
                if not (free[1] == free[2] and free[2] == free[3] and free[3] == free[4]) then
                    local x0, y0, x1, y1 = ix * res, iy * res, (ix + 1) * res, (iy + 1) * res
                    local corners        = {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}
                    local ids            = {key(ix, iy) * 2, key(ix + 1, iy) * 2 + 1, key(ix, iy + 1) * 2, key(ix, iy) * 2 + 1}
                    local cs             = {}
                    for e = 1, 4 do
                        local a, b = e, e % 4 + 1
                        if free[a] ~= free[b] then
                            local px, py = cross(v[a], v[b], corners[a][1], corners[a][2], corners[b][1], corners[b][2])
                            pos[ids[e]]  = pos[ids[e]] or {px, py}
                            cs[#cs + 1]  = {id = ids[e], enter = free[b]}
                        end
                    end
                    if #cs == 2 then
                        local x, e = cs[1], cs[2]
                        if x.enter then x, e = e, x end
                        nxt[x.id] = e.id
                    elseif #cs == 4 then
                        local mid = (v[1] + v[2] + v[3] + v[4]) > 0
                        for i, c in ipairs(cs) do
                            if not c.enter then
                                local k = mid and (i % 4 + 1) or ((i - 2) % 4 + 1)
                                nxt[c.id] = cs[k].id
                            end
                        end
                    end
                end
            end
        end
        if late() then return false end
    end
    local seen = {}
    for id in pairs(nxt) do
        if not seen[id] then
            local pts, cur = {}, id
            while cur and not seen[cur] do
                seen[cur]     = true
                pts[#pts + 1] = pos[cur]
                cur           = nxt[cur]
            end
            if cur == id and #pts >= 4 then
                local ring = ringOf(pts)
                if ring.len >= loopLeast and abs(ring.area) >= areaMin then job.rings[#job.rings + 1] = ring end
            end
        end
    end
    job.ct = nil
    return true
end

local function turnOf(a, b, c)
    local ux, uy = b[1] - a[1], b[2] - a[2]
    local vx, vy = c[1] - b[1], c[2] - b[2]
    return math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
end

local function sharpen(pts)
    local changed = true
    while changed and #pts > 4 do
        changed = false
        local n = #pts
        local function len(i)
            local p, q = pts[(i - 1) % n + 1], pts[i % n + 1]
            return sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        end
        for i = 1, n do
            if len(i) > 2.0 * chamfer then
                local j, run = i + 1, 0.0
                while j < i + n - 1 and len(j) <= chamfer and run + len(j) <= 2.0 * chamfer do
                    run = run + len(j)
                    j   = j + 1
                end
                if j > i + 1 and j < i + n - 1 and len(j) > 2.0 * chamfer then
                    local a, b   = pts[(i - 1) % n + 1], pts[i % n + 1]
                    local c, d   = pts[(j - 1) % n + 1], pts[j % n + 1]
                    local ex, ey = b[1] - a[1], b[2] - a[2]
                    local fx, fy = d[1] - c[1], d[2] - c[2]
                    local den    = ex * fy - ey * fx
                    local turn   = math.atan2(ex * fy - ey * fx, ex * fx + ey * fy)
                    if abs(den) > 1e-9 and abs(turn) > cornerMin then
                        local u    = ((c[1] - a[1]) * fy - (c[2] - a[2]) * fx) / den
                        local x, y = a[1] + ex * u, a[2] + ey * u
                        if sqrt((x - b[1]) ^ 2 + (y - b[2]) ^ 2) < chamfer and sqrt((x - c[1]) ^ 2 + (y - c[2]) ^ 2) < chamfer then
                            local out = {}
                            for k = 0, n - (j - i) - 1 do out[#out + 1] = pts[(j + k) % n + 1] end
                            out[#out + 1] = {x, y}
                            pts, changed = out, true
                            break
                        end
                    end
                end
            end
        end
    end
    return pts
end

function ringOf(pts)
    local closed = {}
    for i, p in ipairs(pts) do closed[i] = p end
    closed[#closed + 1] = pts[1]
    local th = thinned(closed, ringTol)
    th[#th]  = nil
    local i  = 1
    while i <= #th and #th > 4 do
        local n = #th
        if abs(turnOf(th[(i - 2) % n + 1], th[i], th[i % n + 1])) < 1e-3 then table.remove(th, i) else i = i + 1 end
    end
    th           = sharpen(th)
    local cum, L = {0.0}, 0.0
    for i = 1, #th do
        local p, q = th[i], th[i % #th + 1]
        L          = L + sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        cum[i + 1] = L
    end
    return {pts = th, cum = cum, len = L, area = area(th)}
end

local function pointAt(ring, s)
    s              = wrap(s, ring.len)
    local cum, pts = ring.cum, ring.pts
    local lo, hi   = 1, #pts + 1
    while hi - lo > 1 do
        local mid = floor((lo + hi) / 2)
        if cum[mid] <= s then lo = mid else hi = mid end
    end
    local a, b = pts[lo], pts[lo % #pts + 1]
    local l    = cum[lo + 1] - cum[lo]
    local u    = (l > 1e-9) and (s - cum[lo]) / l or 0.0
    return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, lo
end

local function dirAt(ring, s, h)
    h            = h or 0.5
    local ax, ay = pointAt(ring, s - h)
    local bx, by = pointAt(ring, s + h)
    local dx, dy = bx - ax, by - ay
    local l      = sqrt(dx * dx + dy * dy)
    if l < 1e-9 then return 1.0, 0.0 end
    return dx / l, dy / l
end

local function turnAt(ring, s, arm)
    local ax, ay = pointAt(ring, s - arm)
    local bx, by = pointAt(ring, s)
    local cx, cy = pointAt(ring, s + arm)
    local ux, uy = bx - ax, by - ay
    local vx, vy = cx - bx, cy - by
    return math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
end

local function between(ring, s0, s1)
    local out  = {}
    local x, y = pointAt(ring, s0)
    out[1]     = {x, y}
    local len  = ahead(s0, s1, ring.len)
    if len < 1e-9 then return out end
    local _, _, i = pointAt(ring, s0)
    local n       = #ring.pts
    local walked  = ring.cum[i + 1] - s0
    if walked < 0 then walked = walked + ring.len end
    local j = i % n + 1
    while walked < len - 1e-6 do
        out[#out + 1] = {ring.pts[j][1], ring.pts[j][2]}
        local nj = j % n + 1
        walked   = walked + ring.cum[j + 1] - ring.cum[j]
        j        = nj
    end
    x, y          = pointAt(ring, s1)
    out[#out + 1] = {x, y}
    return out
end

-- =============================================================================
-- RAYS
-- =============================================================================

local function indexRings(job)
    job.segs = newBuckets()
    for r, ring in ipairs(job.rings) do
        local pts = ring.pts
        for i = 1, #pts do
            local a, b = pts[i], pts[i % #pts + 1]
            local sg   = {r = r, i = i, ax = a[1], ay = a[2], bx = b[1], by = b[2]}
            bucketAdd(job.segs, sg, min(a[1], b[1]), min(a[2], b[2]), max(a[1], b[1]), max(a[2], b[2]))
        end
    end
end

local function cast(job, x, y, dx, dy, len)
    local ex, ey = x + dx * len, y + dy * len
    local best   = nil
    for _, sg in ipairs(bucketNear(job.segs, min(x, ex), min(y, ey), max(x, ex), max(y, ey))) do
        local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
        local den    = dx * sy - dy * sx
        if abs(den) > 1e-12 then
            local wx, wy = sg.ax - x, sg.ay - y
            local t      = (wx * sy - wy * sx) / den
            local u      = (wx * dy - wy * dx) / den
            if t > 0.05 and t <= len and u >= 0.0 and u <= 1.0 and (not best or t < best.t) then
                local ring = job.rings[sg.r]
                best       = {t = t, r = sg.r, s = ring.cum[sg.i] + u * (ring.cum[sg.i + 1] - ring.cum[sg.i])}
            end
        end
    end
    return best
end

local function nearestEdge(job, x, y, most)
    local best, bd = nil, most
    for _, reach in ipairs({2.0, 6.0, most}) do
        local r = min(reach, most)
        for _, sg in ipairs(bucketNear(job.segs, x - r, y - r, x + r, y + r)) do
            local d, t = segNear(x, y, sg.ax, sg.ay, sg.bx, sg.by)
            if d < bd then
                local ring = job.rings[sg.r]
                best, bd   = {r = sg.r, s = ring.cum[sg.i] + t * (ring.cum[sg.i + 1] - ring.cum[sg.i]), d = d}, d
            end
        end
        if best and bd <= r then return best end
        if r >= most then break end
    end
    return best
end

-- =============================================================================
-- ANALYSIS
-- =============================================================================

local function ownerAt(job, x, y)
    local ix, iy = floor(x / res + 0.5), floor(y / res + 0.5)
    local best   = nil
    for dx = -1, 1 do
        for dy = -1, 1 do
            local t, j = tileOf(job.rv, ix + dx, iy + dy)
            local v    = t and t[j]
            if v and v < band and (not best or abs(v) < best.v) then best = {v = abs(v), line = tileOf(job.ro, ix + dx, iy + dy)[j]} end
        end
    end
    return best and best.line
end

local function nearOn(line, x, y)
    local best, z, qx, qy, half = math.huge, nil, nil, nil, 0.0
    local pts                   = line.pts
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        local d, t = segNear(x, y, a[1], a[2], b[1], b[2])
        if d < best then best, z, qx, qy, half = d, a[3] + (b[3] - a[3]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[4] + (b[4] - a[4]) * t end
    end
    local a, b = pts[1], pts[#pts]
    local at   = nil
    if abs(qx - a[1]) + abs(qy - a[2]) < 1e-6 then at = 1 elseif abs(qx - b[1]) + abs(qy - b[2]) < 1e-6 then at = #pts end
    return z, at, best, half
end

local function outward(pts, at)
    local p = pts[at]
    for k = 1, #pts - 1 do
        local q      = pts[(at == 1) and (1 + k) or (at - k)]
        local dx, dy = p[1] - q[1], p[2] - q[2]
        local len    = sqrt(dx * dx + dy * dy)
        if len > 1e-3 then return dx / len, dy / len end
    end
    return nil
end

local function freeEnd(job, line, at)
    job.free, job.box = job.free or {}, job.box or {}
    local memo        = job.free[line] or {}
    job.free[line]    = memo
    if memo[at] ~= nil then return memo[at] end
    local pts    = line.pts
    local p      = pts[at]
    local far    = pts[(at == 1) and #pts or 1]
    local r      = p[4] + line.reach + endNear
    local dx, dy = outward(pts, at)
    memo[at]     = dx ~= nil and sqrt((far[1] - p[1]) ^ 2 + (far[2] - p[2]) ^ 2) >= r
    if not memo[at] then return false end
    for _, other in ipairs(job.lines) do
        local box = job.box[other]
        if not box then
            box = {math.huge, math.huge, -math.huge, -math.huge}
            for _, q in ipairs(other.pts) do
                local m = q[4] + other.reach
                box[1], box[2], box[3], box[4] = min(box[1], q[1] - m), min(box[2], q[2] - m), max(box[3], q[1] + m), max(box[4], q[2] + m)
            end
            job.box[other] = box
        end
        if other ~= line and not other.walk and p[1] >= box[1] - r and p[1] <= box[3] + r and p[2] >= box[2] - r and p[2] <= box[4] + r then
            local _, _, d, half = nearOn(other, p[1], p[2])
            local layer         = false
            for _, e in ipairs({1, #other.pts}) do
                local q      = other.pts[e]
                local ox, oy = outward(other.pts, e)
                if ox and sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < r + q[4] + other.reach and ox * dx + oy * dy > endSame then layer = true end
            end
            if d < r + half + other.reach and not layer then
                memo[at] = false
                return false
            end
        end
    end
    return true
end

local function analyse(job, r)
    local ring = job.rings[r]
    local n    = max(8, math.ceil(ring.len / sample))
    local ds   = ring.len / n
    local smp  = {}
    for k = 1, n do
        local s      = (k - 0.5) * ds
        local x, y   = pointAt(ring, s)
        local tx, ty = dirAt(ring, s)
        local nx, ny = -ty, tx
        local hit    = cast(job, x, y, nx, ny, rayMax)
        local line   = ownerAt(job, x + nx * 0.25, y + ny * 0.25)
        local m      = {s = s, x = x, y = y, nx = nx, ny = ny, w = hit and hit.t or math.huge, hit = hit, turn = turnAt(ring, s, cornerArm), line = line}
        if line then
            local z, at = nearOn(line, x, y)
            m.z, m.past = z, at ~= nil and freeEnd(job, line, at)
        end
        m.target = line ~= nil and not m.past and (line.target == true or (line.inside ~= nil and line.inside(x + nx, y + ny)))
        smp[k]   = m
    end
    ring.smp, ring.ds = smp, ds
    local corners     = {}
    local win         = max(1, floor(cornerArm / ds + 0.5))
    for k = 1, n do
        local t = smp[k].turn
        if abs(t) >= cornerMin then
            local top = true
            for j = -win, win do
                local o = smp[(k + j - 1) % n + 1].turn
                if j ~= 0 and (abs(o) > abs(t) or (abs(o) == abs(t) and j < 0)) and (o > 0) == (t > 0) then top = false end
            end
            if top then corners[#corners + 1] = {s = smp[k].s, convex = t > 0} end
        end
    end
    ring.corners = corners
end

-- =============================================================================
-- PLAN
-- =============================================================================

local function spanList(job, lot)
    local out = {}
    for _, sp in ipairs(lot.spans) do
        local ring = job.rings[sp[1].r]
        local a    = sp[1].s
        local len  = sp.full and ring.len or ahead(a, sp[2].s, ring.len)
        out[#out + 1] = {r = sp[1].r, a = a, len = len}
    end
    return out
end

local function newCut(job, r, s)
    local c = {r = r, s = wrap(s, job.rings[r].len)}
    job.cuts[#job.cuts + 1] = c
    return c
end

local function imageOf(job, r, s)
    local ring = job.rings[r]
    local smp  = ring.smp
    if smp then
        local n    = #smp
        local u    = wrap(s, ring.len) / ring.ds - 0.5
        local k0   = floor(u)
        local f    = u - k0
        local a, b = smp[k0 % n + 1], smp[(k0 + 1) % n + 1]
        if a.hit and b.hit and a.hit.r == r and b.hit.r == r and a.w < narrowMax * 1.5 and b.w < narrowMax * 1.5 then
            local d = b.hit.s - a.hit.s
            if d > ring.len / 2.0 then d = d - ring.len elseif d < -ring.len / 2.0 then d = d + ring.len end
            if abs(d) < 4.0 * ring.ds + 2.0 then return wrap(a.hit.s + d * f, ring.len) end
        end
    end
    local x, y   = pointAt(ring, s)
    local tx, ty = dirAt(ring, s)
    local hit    = cast(job, x, y, -ty, tx, rayMax)
    if not hit or hit.r ~= r or hit.t > narrowMax * 1.5 then return nil end
    return hit.s
end

local function convexIn(ring, a, b)
    for _, c in ipairs(ring.corners) do
        if c.convex and ahead(a, c.s, ring.len) <= ahead(a, b, ring.len) then return c end
    end
    return nil
end

local function cornersIn(ring, a, len)
    local out = {}
    for _, c in ipairs(ring.corners) do
        local d = ahead(a, c.s, ring.len)
        if c.convex and d > 1e-6 and d < len - 1e-6 then out[#out + 1] = d end
    end
    table.sort(out)
    return out
end

local function addLot(job, st, spans, kind)
    local lot = {id = #job.lots + 1, r = spans[1][1].r, st = st, spans = spans, kind = kind, depth = (kind == "regular" or kind == "corner") and st.depth or narrowMax}
    job.lots[#job.lots + 1] = lot
    return lot
end

local stepSlack = 0.05

local function snapped(e)
    local step = e.st.step
    local n    = floor(e.len / step + stepSlack)
    if n < 1 or n * step < frontMin then return false end
    local rest = e.len - n * step
    e.len      = n * step
    if rest <= stepSlack then
        e.len = e.len + rest
        return true
    end
    return true, {len = rest, alley = true, st = {front = rest, depth = e.st.depth, alley = true}}
end

local function split(G, take, through)
    local list, sum = {}, 0.0
    while sum < G - 1e-6 do
        local st = take(through and "through" or nil)
        list[#list + 1] = {len = st.front, st = st}
        sum             = sum + st.front
    end
    if #list > 1 and sum - G > list[#list].len / 2.0 then
        sum         = sum - list[#list].len
        list[#list] = nil
    end
    local flex = 0.0
    for _, e in ipairs(list) do
        if not e.st.step then flex = flex + e.len end
    end
    local extra = G - sum
    if flex > 1e-6 then
        for _, e in ipairs(list) do
            if not e.st.step then e.len = e.len + extra * e.len / flex end
        end
    else
        list[#list].len = list[#list].len + extra
        local e         = list[#list]
        if e.st.step and abs(e.len / e.st.step - floor(e.len / e.st.step + 0.5)) > 1e-6 then
            local ok, gap = false, nil
            if not through then ok, gap = snapped(e) end
            if not ok then
                e.st = take("fit")
            elseif gap then
                list[#list + 1] = gap
            end
        end
    end
    local i = 1
    while i <= #list do
        if list[i].len < frontMin and #list > 1 and not list[i].alley then
            local j = (i > 1) and i - 1 or i + 1
            list[j].len = list[j].len + list[i].len
            table.remove(list, i)
            local k = (j > i) and j - 1 or j
            if list[k].st.step and through then
                list[k].st = take("fit")
            elseif list[k].st.step then
                local ok, gap = snapped(list[k])
                if not ok then
                    list[k].st = take("fit")
                elseif gap then
                    table.insert(list, k + 1, gap)
                end
            end
        else
            i = i + 1
        end
    end
    return list
end

local function alleys(job, list)
    local g = job.opts.gap
    if not (g and g.share > 0 and #list > 1) then return list end
    job.gapR  = job.gapR or rng((job.opts.seed or 1) * 7907 + 13)
    local out = {list[1]}
    for j = 2, #list do
        local a, b = out[#out], list[j]
        local w    = g.lo + (g.hi - g.lo) * job.gapR()
        if job.gapR() < g.share then
            local from = (not a.st.step and a.len - w >= frontMin) and a or ((not b.st.step and b.len - w >= frontMin) and b or nil)
            if from then
                from.len      = from.len - w
                out[#out + 1] = {len = w, alley = true, st = {front = w, depth = max(a.st.depth, b.st.depth), alley = true}}
            end
        end
        out[#out + 1] = b
    end
    return out
end

local function everyGap(job)
    local g = job.opts.gap
    return g ~= nil and g.share >= 1.0
end

local function gapWidth(job)
    local g  = job.opts.gap
    job.gapR = job.gapR or rng((job.opts.seed or 1) * 7907 + 13)
    return g.lo + (g.hi - g.lo) * job.gapR()
end

local function gapped(job, list, lead, trail)
    local lots, free, depth = {}, 0.0, 0.0
    for _, e in ipairs(list) do
        depth = max(depth, e.st.depth)
        if e.alley then free = free + e.len else lots[#lots + 1] = e end
    end
    local ends = (lead and 1 or 0) + (trail and 1 or 0)
    local ws   = {}
    while true do
        local n     = #lots
        local count = (n > 0) and (n - 1 + ends) or min(1, ends)
        local sum   = 0.0
        for j = 1, count do
            ws[j] = gapWidth(job)
            sum   = sum + ws[j]
        end
        for j = count + 1, #ws do ws[j] = nil end
        if n == 0 then
            ws[1] = free
            break
        end
        local need, slack, flex = sum - free, 0.0, 0.0
        for _, e in ipairs(lots) do
            if not e.st.step then slack, flex = slack + max(0.0, e.len - frontMin), flex + e.len end
        end
        if need <= 1e-9 and (flex > 1e-6 or count > 0) then
            for _, e in ipairs(lots) do
                if flex > 1e-6 and not e.st.step then e.len = e.len - need * e.len / flex end
            end
            for j = 1, (flex > 1e-6) and 0 or count do ws[j] = ws[j] - need / count end
            break
        elseif need <= 1e-9 then
            lots[n].len = lots[n].len - need
            break
        elseif slack >= need then
            for _, e in ipairs(lots) do
                if not e.st.step then e.len = e.len - need * max(0.0, e.len - frontMin) / slack end
            end
            break
        end
        local at = 1
        for k = 2, n do
            if lots[k].len < lots[at].len then at = k end
        end
        free = free + lots[at].len
        table.remove(lots, at)
    end
    local out, j = {}, 0
    local function alley()
        j             = j + 1
        out[#out + 1] = {len = ws[j], alley = true, st = {front = ws[j], depth = depth, alley = true}}
    end
    if lead or #lots == 0 and ws[1] then alley() end
    for i, e in ipairs(lots) do
        out[#out + 1] = e
        if i < #lots or trail then alley() end
    end
    return out
end

local function planRing(job, r, take)
    local ring = job.rings[r]
    local smp  = ring.smp
    local n    = #smp
    local L    = ring.len
    local role = {}
    local any  = false
    for k = 1, n do
        if smp[k].w < narrowMax and smp[k].hit and smp[k].hit.r == r then any = true end
    end
    local used = {}
    if any then
        local start = 1
        local best  = -1.0
        for k = 1, n do
            if smp[k].w > best then best, start = smp[k].w, k end
        end
        local function ord(k) return (k - start) % n end
        for k = 1, n do
            local m = smp[k]
            if m.w < narrowMax and m.hit and m.hit.r == r then
                local j = floor(wrap(m.hit.s, L) / ring.ds) % n + 1
                if ord(k) < ord(j) then role[k] = "master" end
            end
        end
        local hole = max(1, floor(2.0 / ring.ds + 0.5))
        for k = 1, n do
            if not role[k] and smp[k].w < narrowMax and role[(k - 2) % n + 1] == "master" then
                for g = 1, hole do
                    if role[(k + g - 1) % n + 1] == "master" then
                        for q = 0, g - 1 do role[(k + q - 1) % n + 1] = "master" end
                        break
                    end
                end
            end
        end
        local runs, k0 = {}, nil
        for step = 0, n - 1 do
            local k = (start + step - 1) % n + 1
            if role[k] == "master" then
                k0       = k0 or k
                local nk = k % n + 1
                if role[nk] ~= "master" or step == n - 1 then
                    if (ord(k) - ord(k0) + 1) * ring.ds >= frontMin then runs[#runs + 1] = {k0, k} end
                    k0 = nil
                end
            end
        end
        for _, run in ipairs(runs) do
            local k0, k1 = run[1], run[2]
            local function bad(k)
                local s0 = smp[k0].s
                return ahead(s0, smp[k].hit.s, L) <= ahead(s0, smp[k1].s, L)
            end
            local function back(k, j) return ahead(smp[k].hit.s, smp[j].hit.s, L) < L / 2.0 end
            while k0 ~= k1 and (bad(k0) or abs(smp[k0].turn) >= cornerMin or not back(k0 % n + 1, k0)) do k0 = k0 % n + 1 end
            while k1 ~= k0 and (bad(k1) or abs(smp[k1].turn) >= cornerMin or not back(k1, (k1 - 2) % n + 1)) do k1 = (k1 - 2) % n + 1 end
            local a  = smp[k0].s
            local G  = ahead(a, smp[k1].s, L)
            local b  = a + G
            local ia = smp[k0].hit.s
            local ib = smp[k1].hit.s
            if G < frontMin or bad(k0) or bad(k1) then ia = nil end
            if ia and ib and G >= frontMin * 0.5 then
                local tipA = ahead(ia, a, L) <= tipReach and convexIn(ring, ia, a) ~= nil
                local tipB = ahead(b, ib, L) <= tipReach and convexIn(ring, b, ib) ~= nil
                local es   = split(max(G, frontMin), take, true)
                if everyGap(job) then es = gapped(job, es, false, false) end
                local cuts = {newCut(job, r, a)}
                local x    = 0.0
                for i = 1, #es - 1 do
                    x = x + es[i].len * G / max(G, frontMin)
                    cuts[#cuts + 1] = newCut(job, r, a + x)
                end
                cuts[#cuts + 1] = newCut(job, r, b)
                local imgs, off = {}, {}
                local lo, most  = 0.0, ahead(ib, ia, L)
                for i = #cuts, 1, -1 do
                    local c  = cuts[i]
                    local im = (i == 1) and ia or (i == #cuts) and ib or imageOf(job, r, c.s) or ib
                    local o  = ahead(ib, im, L)
                    if o < lo or o > most then o = lo end
                    lo     = o
                    off[i] = o
                end
                local lack, slack = 0.0, 0.0
                for i = 1, #es do
                    local w = off[i] - off[i + 1]
                    if es[i].alley then lack = lack + max(0.0, es[i].len - w) else slack = slack + max(0.0, w - frontMin) end
                end
                if lack > 1e-6 and slack >= lack then
                    local at = 0.0
                    for i = #es, 1, -1 do
                        local w = off[i] - off[i + 1]
                        if i < #es then off[i + 1] = at end
                        at = at + (es[i].alley and max(w, es[i].len) or w - lack * max(0.0, w - frontMin) / slack)
                    end
                end
                for i = #cuts, 1, -1 do
                    imgs[i] = newCut(job, r, ib + off[i])
                    cuts[i].twin, imgs[i].twin = imgs[i], cuts[i]
                end
                for i = 1, #es do
                    local spans
                    local fromTip, toTip = (i == 1) and tipA, (i == #es) and tipB
                    if fromTip and toTip then
                        spans = {{cuts[1], cuts[1], full = true}}
                    elseif fromTip then
                        spans = {{imgs[i + 1], cuts[i + 1]}}
                    elseif toTip then
                        spans = {{cuts[i], imgs[i]}}
                    else
                        spans = {{cuts[i], cuts[i + 1]}, {imgs[i + 1], imgs[i]}}
                    end
                    addLot(job, es[i].st, spans, "through").alley = es[i].alley
                end
                local first = #job.lots - #es + 1
                for li = first, #job.lots do
                    for _, sp in ipairs(spanList(job, job.lots[li])) do used[#used + 1] = {sp.a, sp.len} end
                end
                for _, c in ipairs({cuts[1], cuts[#cuts], imgs[1], imgs[#imgs]}) do job.ends[#job.ends + 1] = {r = r, at = c.s, cut = c} end
            end
        end
    end
    return used
end

local function freeParts(L, used)
    if #used == 0 then return nil end
    local marks = {}
    for _, u in ipairs(used) do
        if u[2] >= L - 1e-6 then return {} end
        marks[#marks + 1] = {wrap(u[1], L), u[2]}
    end
    table.sort(marks, function(x, y) return x[1] < y[1] end)
    local base = marks[1][1]
    local segs = {}
    for _, m in ipairs(marks) do segs[#segs + 1] = {ahead(base, m[1], L), ahead(base, m[1], L) + m[2]} end
    local out, x = {}, segs[1][2]
    for i = 2, #segs do
        if segs[i][1] > x + 1e-6 then out[#out + 1] = {base + x, segs[i][1] - x} end
        x = max(x, segs[i][2])
    end
    if L > x + 1e-6 then out[#out + 1] = {base + x, L - x} end
    return out
end

local function cutNear(job, r, s)
    local best, bd = nil, 0.05
    for _, e in ipairs(job.ends) do
        if e.r == r then
            local d = min(ahead(e.at, s, job.rings[r].len), ahead(s, e.at, job.rings[r].len))
            if d < bd then best, bd = e.cut, d end
        end
    end
    return best
end

local function partition(job, r, a, len, c0, c1, take, ends)
    local ring = job.rings[r]
    local ts   = cornersIn(ring, a, len)
    local plan = {}
    local pos  = 0.0
    for _, t in ipairs(ts) do
        local prev = plan[#plan]
        if prev and prev.corner and t - prev.d1 < frontMin then
            prev.d1 = min(len, t + max(prev.st.front / 2.0, prev.st.depth + 0.5))
            if len - prev.d1 < frontMin then prev.d1 = len end
            pos, prev.t1 = prev.d1, t
        elseif t >= pos then
            local st  = take("corner")
            local arm = max(st.front / 2.0, st.depth + 0.5)
            local d0  = max(pos, t - arm)
            if d0 - pos < frontMin then d0 = pos end
            local d1 = min(len, t + arm)
            if len - d1 < frontMin then d1 = len end
            if d0 > pos + 1e-6 then plan[#plan + 1] = {d0 = pos, d1 = d0} end
            plan[#plan + 1] = {d0 = d0, d1 = d1, corner = true, st = st, t0 = t, t1 = t}
            pos             = d1
        end
    end
    if len - pos > 1e-6 then plan[#plan + 1] = {d0 = pos, d1 = len} end
    local cuts = {}
    local function cutAt(d)
        if d <= 1e-6 then return c0 end
        if d >= len - 1e-6 then return c1 end
        local k = floor(d * 1000 + 0.5)
        cuts[k] = cuts[k] or newCut(job, r, a + d)
        return cuts[k]
    end
    local function shrink(A, B, w)
        local fromB = (B and B.corner) and max(0.0, B.t0 - B.d0 - frontMin) or 0.0
        local fromA = (A and A.corner) and max(0.0, A.d1 - A.t1 - frontMin) or 0.0
        if fromA + fromB < w then
            local out = (B and B.corner and not B.open) and B or A
            if out and out.corner then out.open = true end
            return 0.0, 0.0
        end
        local b = min(fromB, w)
        if b > 1e-6 then B.d0 = B.d0 + b end
        if w - b > 1e-6 then A.d1 = A.d1 - (w - b) end
        return w - b, b
    end
    local function between(A, B)
        local wide = function(p) return p and not p.corner and p.d1 - p.d0 >= frontMin end
        if wide(B) then
            B.lead = true
        elseif wide(A) then
            A.trail = true
        else
            local a, b = shrink(A, B, gapWidth(job))
            if b > 1e-6 then addLot(job, {front = b, depth = B.st.depth, alley = true}, {{cutAt(B.d0 - b), cutAt(B.d0)}}, "regular").alley = true end
            if a > 1e-6 then addLot(job, {front = a, depth = A.st.depth, alley = true}, {{cutAt(A.d1), cutAt(A.d1 + a)}}, "regular").alley = true end
        end
    end
    if everyGap(job) then
        for i = 2, #plan do
            if plan[i].d0 - plan[i - 1].d1 < 1e-6 then between(plan[i - 1], plan[i]) end
        end
        if c0 == c1 then
            between(plan[#plan], plan[1])
        elseif ends then
            between(nil, plan[1])
            between(plan[#plan], nil)
        end
        for i, p in ipairs(plan) do
            if not p.corner and p.d1 - p.d0 >= frontMin then
                p.es = gapped(job, split(p.d1 - p.d0, take, false), p.lead, p.trail)
                if #p.es == 1 and p.es[1].alley then
                    local A, B = plan[i - 1] or (c0 == c1 and plan[#plan]) or nil, plan[i + 1] or (c0 == c1 and plan[1]) or nil
                    local a, b = shrink(A ~= p and A or nil, B ~= p and B or nil, max(0.0, gapWidth(job) - p.es[1].len))
                    p.d0, p.d1 = p.d0 - a, p.d1 + b
                    p.es[1].len = p.d1 - p.d0
                end
            end
        end
    end
    for _, p in ipairs(plan) do
        if p.corner then
            addLot(job, p.st, {{cutAt(p.d0), cutAt(p.d1)}}, "corner").alley = p.open
        else
            local G = p.d1 - p.d0
            if G >= frontMin then
                local es = p.es or alleys(job, split(G, take, false))
                local x  = p.d0
                for _, e in ipairs(es) do
                    local x1 = x + e.len
                    addLot(job, e.st, {{cutAt(x), cutAt(x1)}}, "regular").alley = e.alley
                    x = x1
                end
            end
        end
    end
end

local function planFree(job, r, used, take)
    local ring  = job.rings[r]
    local L     = ring.len
    local parts = freeParts(L, used)
    if parts == nil then
        local start = 0.0
        local cs    = {}
        for _, c in ipairs(ring.corners) do
            if c.convex then cs[#cs + 1] = c.s end
        end
        table.sort(cs)
        if #cs > 0 then
            local best, at = -1.0, cs[1]
            for i = 1, #cs do
                local g = ahead(cs[i], cs[i % #cs + 1], L)
                if #cs == 1 then g = L end
                if g > best then best, at = g, cs[i] + g / 2.0 end
            end
            start = at
        end
        local c = newCut(job, r, start)
        partition(job, r, start, L, c, c, take)
        return
    end
    for _, p in ipairs(parts) do
        local c0 = cutNear(job, r, p[1]) or newCut(job, r, p[1])
        local c1 = cutNear(job, r, p[1] + p[2]) or newCut(job, r, p[1] + p[2])
        partition(job, r, p[1], p[2], c0, c1, take, true)
    end
end

local function closeGaps(job, r)
    if everyGap(job) then return end
    local L    = job.rings[r].len
    local list = {}
    for _, lot in ipairs(job.lots) do
        for _, sp in ipairs(lot.spans) do
            if sp[1].r == r then
                if sp.full then return end
                list[#list + 1] = sp
            end
        end
    end
    if #list < 2 then return end
    table.sort(list, function(x, y) return x[1].s < y[1].s end)
    for i, sp in ipairs(list) do
        local nx  = list[i % #list + 1]
        local gap = ahead(sp[2].s, nx[1].s, L)
        if gap > 1e-6 and gap < frontMin and gap < L / 2.0 then sp[2] = nx[1] end
    end
end

-- =============================================================================
-- CELLS
-- =============================================================================

local function lookupOf(job, r)
    local l = {}
    local L = job.rings[r].len
    for _, lot in ipairs(job.byRing[r]) do
        if not lot.gone then
            for _, sp in ipairs(spanList(job, lot)) do
                local a = wrap(sp.a, L)
                if sp.len >= 1e-6 and a + sp.len > L then
                    l[#l + 1] = {a, L, lot}
                    l[#l + 1] = {0.0, a + sp.len - L, lot}
                elseif sp.len >= 1e-6 then
                    l[#l + 1] = {a, a + sp.len, lot}
                end
            end
        end
    end
    table.sort(l, function(x, y) return x[1] < y[1] end)
    return function(s)
        local lo, hi = 1, #l
        local hit    = nil
        while lo <= hi do
            local mid = floor((lo + hi) / 2)
            if l[mid][1] <= s then
                hit, lo = mid, mid + 1
            else
                hi = mid - 1
            end
        end
        if hit and s <= l[hit][2] + 1e-6 then return l[hit][3] end
        return nil
    end
end

local function newCells(job, r)
    local ring           = job.rings[r]
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    local deep           = 0.0
    local pts            = {}
    local reach          = tile * res / 2.0
    for _, lot in ipairs(job.byRing[r]) do
        deep = max(deep, lot.depth)
        for _, sp in ipairs(spanList(job, lot)) do
            for d = 0.0, sp.len, reach do
                local x, y    = pointAt(ring, sp.a + d)
                pts[#pts + 1] = {x, y}
            end
            local x, y    = pointAt(ring, sp.a + sp.len)
            pts[#pts + 1] = {x, y}
        end
    end
    deep = deep + 1.0
    for _, p in ipairs(pts) do lx, ly, hx, hy = min(lx, p[1]), min(ly, p[2]), max(hx, p[1]), max(hy, p[2]) end
    local x0, y0 = floor((lx - deep) / res), floor((ly - deep) / res)
    local c      = {r = r, x0 = x0, y0 = y0, nx = floor((hx + deep) / res) + 2 - x0, ny = floor((hy + deep) / res) + 2 - y0, deep = deep, tiles = {}, order = {}, ti = 0, find = lookupOf(job, r)}
    c.tw         = math.ceil(c.nx / tile)
    local span   = tile * res
    for _, p in ipairs(pts) do
        for tx = floor((p[1] - deep - x0 * res) / span), floor((p[1] + deep - x0 * res) / span) do
            for ty = floor((p[2] - deep - y0 * res) / span), floor((p[2] + deep - y0 * res) / span) do
                local tk = ty * c.tw + tx
                if tx >= 0 and ty >= 0 and tx < c.tw and not c.tiles[tk] then
                    local t = {}
                    for j = 1, tile * tile do t[j] = yard end
                    c.tiles[tk] = t
                    c.order[#c.order + 1] = tk
                end
            end
        end
    end
    return c
end

local function cellAt(c, ix, iy)
    if ix < 0 or iy < 0 or ix >= c.nx or iy >= c.ny then return yard end
    local t = c.tiles[floor(iy / tile) * c.tw + floor(ix / tile)]
    if not t then return yard end
    return t[(iy % tile) * tile + ix % tile + 1]
end

local function each(c, fn)
    for _, tk in ipairs(c.order) do
        local t        = c.tiles[tk]
        local tx0, ty0 = (tk % c.tw) * tile, floor(tk / c.tw) * tile
        for j = 1, tile * tile do fn(tx0 + (j - 1) % tile, ty0 + floor((j - 1) / tile), t[j], t, j) end
    end
end

local function labelCells(job, c, budget)
    local t0   = os.clock()
    local half = tile * res * 0.7072
    while c.ti < #c.order do
        c.ti           = c.ti + 1
        local tk       = c.order[c.ti]
        local t        = c.tiles[tk]
        local tx0, ty0 = (tk % c.tw) * tile, floor(tk / c.tw) * tile
        local mx, my   = (c.x0 + tx0 + tile / 2.0) * res, (c.y0 + ty0 + tile / 2.0) * res
        local reach    = half + c.deep
        local near     = {}
        local least    = math.huge
        for _, sg in ipairs(bucketNear(job.segs, mx - reach, my - reach, mx + reach, my + reach)) do
            local d = segNear(mx, my, sg.ax, sg.ay, sg.bx, sg.by)
            if d <= reach then
                near[#near + 1] = {sg, d}
                least           = min(least, d)
            end
        end
        local segs = {}
        for _, e in ipairs(near) do
            if e[2] <= least + 2.0 * half then segs[#segs + 1] = e[1] end
        end
        for j = 1, tile * tile do
            local ix, iy = tx0 + (j - 1) % tile, ty0 + floor((j - 1) / tile)
            if ix < c.nx and iy < c.ny then
                local x, y = (c.x0 + ix + 0.5) * res, (c.y0 + iy + 0.5) * res
                if fieldAt(job.f, x, y) <= 0 then
                    t[j] = street
                else
                    local bd, bt, bs = c.deep, 0.0, nil
                    for _, sg in ipairs(segs) do
                        local d, u = segNear(x, y, sg.ax, sg.ay, sg.bx, sg.by)
                        if d < bd then bd, bt, bs = d, u, sg end
                    end
                    if bs and bs.r == c.r then
                        local ring = job.rings[c.r]
                        local lot  = c.find(ring.cum[bs.i] + bt * (ring.cum[bs.i + 1] - ring.cum[bs.i]))
                        if lot and bd <= lot.depth then t[j] = lot.id end
                    end
                end
            end
        end
        if budget and os.clock() - t0 > budget then return false end
    end
    return true
end

-- =============================================================================
-- OUTLINES
-- =============================================================================

local dirs = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}

local function aheadCells(x, y, d)
    if d == 1 then return x, y, x, y - 1 end
    if d == 2 then return x - 1, y, x, y end
    if d == 3 then return x - 1, y - 1, x - 1, y end
    return x, y - 1, x - 1, y - 1
end

local function components(c)
    local comp = {}
    local best = {}
    local id   = 0
    each(c, function(ix, iy, lab)
        local i = iy * c.nx + ix
        if lab > 0 and not comp[i] then
            id          = id + 1
            local stack = {i}
            comp[i]     = id
            local count = 0
            local low   = i
            while #stack > 0 do
                local j = stack[#stack]
                stack[#stack] = nil
                count        = count + 1
                low          = min(low, j)
                local jx, jy = j % c.nx, floor(j / c.nx)
                for _, d in ipairs(dirs) do
                    local kx, ky = jx + d[1], jy + d[2]
                    local k      = ky * c.nx + kx
                    if not comp[k] and cellAt(c, kx, ky) == lab then
                        comp[k]           = id
                        stack[#stack + 1] = k
                    end
                end
            end
            local b = best[lab]
            if not b or count > b.count then best[lab] = {id = id, count = count, start = low} end
        end
    end)
    c.comp, c.best = comp, best
end

local function settle(job, c)
    local count = {}
    each(c, function(_, _, lab, t, j)
        if lab > 0 then
            local lot = job.lots[lab]
            if lot.gone or lot.blocked then
                t[j] = yard
            else
                count[lab] = (count[lab] or 0) + 1
            end
        end
    end)
    local small, any = {}, false
    for l, n in pairs(count) do
        if n * res * res < areaMin then small[l], any = {}, true end
    end
    if any then
        each(c, function(ix, iy, lab)
            local votes = small[lab]
            if votes then
                for _, d in ipairs(dirs) do
                    local o = cellAt(c, ix + d[1], iy + d[2])
                    if o > 0 and not small[o] then votes[o] = (votes[o] or 0) + 1 end
                end
            end
        end)
        local into = {}
        for l, votes in pairs(small) do
            local best, bv = yard, 0
            for o, v in pairs(votes) do
                if v > bv or (v == bv and o < best) then best, bv = o, v end
            end
            into[l], job.lots[l].gone = best, true
        end
        each(c, function(_, _, lab, t, j)
            if into[lab] then t[j] = into[lab] end
        end)
    end
    components(c)
    local stray = {}
    each(c, function(ix, iy, lab)
        local cid = lab > 0 and c.comp[iy * c.nx + ix]
        if cid and cid ~= c.best[lab].id then
            stray[cid] = stray[cid] or {cells = {}, votes = {}}
            local st   = stray[cid]
            st.cells[#st.cells + 1] = {ix, iy}
            for _, d in ipairs(dirs) do
                local kx, ky = ix + d[1], iy + d[2]
                local o      = cellAt(c, kx, ky)
                if o > 0 and o ~= lab and c.comp[ky * c.nx + kx] == c.best[o].id then st.votes[o] = (st.votes[o] or 0) + 1 end
            end
        end
    end)
    local again = false
    for _, st in pairs(stray) do
        local best, bv = yard, 0
        for o, v in pairs(st.votes) do
            if v > bv or (v == bv and o < best) then best, bv = o, v end
        end
        for _, q in ipairs(st.cells) do c.tiles[floor(q[2] / tile) * c.tw + floor(q[1] / tile)][(q[2] % tile) * tile + q[1] % tile + 1] = best end
        again = true
    end
    if again then components(c) end
    c.snaps, c.pieces, c.bnds = {}, {}, {}
    for _, lot in ipairs(job.byRing[c.r]) do
        if not lot.gone then
            for _, sp in ipairs(spanList(job, lot)) do
                local L = job.rings[c.r].len
                c.bnds[#c.bnds + 1] = {s = wrap(sp.a, L), lot = lot.id}
                c.bnds[#c.bnds + 1] = {s = wrap(sp.a + sp.len, L), lot = lot.id}
            end
        end
    end
end

local function trace(c, lab)
    local b   = c.best[lab]
    local cid = b.id
    local function inside(ix, iy)
        return ix >= 0 and iy >= 0 and ix < c.nx and iy < c.ny and c.comp[iy * c.nx + ix] == cid
    end
    local sx, sy          = b.start % c.nx, floor(b.start / c.nx)
    local x, y, d         = sx, sy, 1
    local corners, others = {}, {}
    local most            = 4 * c.nx * c.ny
    while #others < most do
        local alx, aly, arx, ary = aheadCells(x, y, d)
        local nd
        if #others == 0 then
            nd = 1
        elseif inside(arx, ary) then
            nd = (d - 2) % 4 + 1
        elseif inside(alx, aly) then
            nd = d
        else
            nd = d % 4 + 1
        end
        if #others > 0 and x == sx and y == sy and nd == 1 then break end
        local _, _, rx, ry    = aheadCells(x, y, nd)
        corners[#corners + 1] = {x, y}
        others[#others + 1]   = cellAt(c, rx, ry)
        x, y, d               = x + dirs[nd][1], y + dirs[nd][2], nd
    end
    return corners, others
end

local function labelsAt(c, x, y)
    local set, n = {}, 0
    for _, q in ipairs({{x - 1, y - 1}, {x, y - 1}, {x - 1, y}, {x, y}}) do
        local l = cellAt(c, q[1], q[2])
        if not set[l] then set[l], n = true, n + 1 end
    end
    local a, b, cc, d = cellAt(c, x - 1, y - 1), cellAt(c, x, y - 1), cellAt(c, x - 1, y), cellAt(c, x, y)
    local saddle      = a == d and b == cc and a ~= b
    return set, n, saddle
end

local function snapOf(job, c, x, y)
    local k   = key(x, y)
    local hit = c.snaps[k]
    if hit then return hit end
    local wx, wy    = (c.x0 + x) * res, (c.y0 + y) * res
    local set, _, _ = labelsAt(c, x, y)
    hit             = {wx, wy}
    if set[street] then
        local e = nearestEdge(job, wx, wy, 4.0)
        if e then
            local ring = job.rings[e.r]
            local s    = e.s
            local lots = {}
            for l in pairs(set) do
                if l > 0 then lots[l] = true end
            end
            local best, bd = nil, snapNear
            for _, bd0 in ipairs(e.r == c.r and c.bnds or {}) do
                local d = min(ahead(bd0.s, s, ring.len), ahead(s, bd0.s, ring.len))
                if lots[bd0.lot] and d < bd then best, bd = bd0.s, d end
            end
            s            = best or s
            local px, py = pointAt(ring, s)
            hit          = {px, py, r = e.r, s = s}
        end
    end
    c.snaps[k] = hit
    return hit
end

local function polish(pts, kinds, others)
    local P, K, O = {}, {}, {}
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1]
        if (q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2 > 1e-4 then
            P[#P + 1], K[#K + 1], O[#O + 1] = p, kinds[i], others[i]
        end
    end
    local changed = true
    while changed and #P > 3 do
        changed = false
        for i = 1, #P do
            local a, b, c = P[(i - 2) % #P + 1], P[i], P[i % #P + 1]
            local cr      = (b[1] - a[1]) * (c[2] - b[2]) - (b[2] - a[2]) * (c[1] - b[1])
            local dt      = (b[1] - a[1]) * (c[1] - b[1]) + (b[2] - a[2]) * (c[2] - b[2])
            local pi      = (i - 2) % #P + 1
            if abs(cr) < 1e-6 and dt < 0 then
                table.remove(P, i)
                table.remove(K, i)
                table.remove(O, i)
                changed = true
                break
            end
            if K[pi] == K[i] and O[pi] == O[i] and abs(cr) < 1e-9 and dt > 0 then
                table.remove(P, i)
                table.remove(K, i)
                table.remove(O, i)
                changed = true
                break
            end
        end
    end
    return P, K, O
end

local function simple(P)
    local n = #P
    for i = 1, n do
        local a, b = P[i], P[i % n + 1]
        for j = i + 2, n do
            if not (i == 1 and j == n) then
                local c, d = P[j], P[j % n + 1]
                local d1   = (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
                local d2   = (b[1] - a[1]) * (d[2] - a[2]) - (b[2] - a[2]) * (d[1] - a[1])
                local d3   = (d[1] - c[1]) * (a[2] - c[2]) - (d[2] - c[2]) * (a[1] - c[1])
                local d4   = (d[1] - c[1]) * (b[2] - c[2]) - (d[2] - c[2]) * (b[1] - c[1])
                if ((d1 > 1e-9 and d2 < -1e-9) or (d1 < -1e-9 and d2 > 1e-9)) and ((d3 > 1e-9 and d4 < -1e-9) or (d3 < -1e-9 and d4 > 1e-9)) then return false end
            end
        end
    end
    return true
end

local function kinked(piece, r)
    local len = 0.0
    for q = 2, #piece do len = len + sqrt((piece[q][1] - piece[q - 1][1]) ^ 2 + (piece[q][2] - piece[q - 1][2]) ^ 2) end
    if len < kinkLeast or r() > kinkOdds then return piece end
    local at = len * (0.3 + 0.4 * r())
    for q = 2, #piece do
        local a, b = piece[q - 1], piece[q]
        local l    = sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        if at <= l and l > 1e-6 then
            local u, d   = at / l, kinkMin + (kinkMax - kinkMin) * r()
            local nx, ny = -(b[2] - a[2]) / l, (b[1] - a[1]) / l
            table.insert(piece, q, {a[1] + (b[1] - a[1]) * u + nx * d, a[2] + (b[2] - a[2]) * u + ny * d})
            return piece
        end
        at = at - l
    end
    return piece
end

local function backAt(job, x, y)
    local e = nearestEdge(job, x, y, 4.0)
    if not e then return false end
    local ring = job.rings[e.r]
    local m    = ring.smp and ring.smp[floor(e.s / ring.ds) % #ring.smp + 1]
    return m ~= nil and m.line ~= nil and m.line.back == true
end

local shape = {}

local function hostOf(job, id)
    local l = id > 0 and job.lots[id]
    return l and l.geo and not l.gone and l.poly or nil
end

local function beside(job, c, corners, others)
    local hosts, m = {}, #others
    for i = 1, m do hosts[others[i]] = hostOf(job, others[i]) end
    if not next(hosts) then return end
    for i = 1, m do
        if others[i] == yard then
            local a, b     = corners[i], corners[i % m + 1]
            local x, y     = (c.x0 + (a[1] + b[1]) / 2.0) * res, (c.y0 + (a[2] + b[2]) / 2.0) * res
            local best, bd = nil, sideNear
            for id, P in pairs(hosts) do
                local d = shape.edgeGap(P, x, y)
                if d < bd or (d == bd and best and id < best) then best, bd = id, d end
            end
            others[i] = best or yard
        end
    end
end

local function outlineOf(job, c, lab, tol)
    local corners, others = trace(c, lab)
    local m               = #others
    local cut             = {}
    beside(job, c, corners, others)
    for i = 1, m do
        local j            = (i - 2) % m + 1
        local _, n, saddle = labelsAt(c, corners[i][1], corners[i][2])
        if others[i] ~= others[j] or ((n >= 3 or saddle) and not hostOf(job, others[i])) then cut[i] = true end
    end
    local first = nil
    for i = 1, m do
        if cut[i] then
            first = i
            break
        end
    end
    if not first then first, cut[1] = 1, true end
    local pts, kinds, outs = {}, {}, {}
    local e                = first
    local walked           = 0
    while walked < m do
        local run   = {corners[e]}
        local other = others[e]
        repeat
            e             = e % m + 1
            run[#run + 1] = corners[e]
            walked        = walked + 1
        until cut[e] or walked >= m
        local a, b  = snapOf(job, c, run[1][1], run[1][2]), snapOf(job, c, run[#run][1], run[#run][2])
        local piece = nil
        if other == street and a.r and b.r and a.r == b.r then
            local ring = job.rings[a.r]
            local fw   = ahead(a.s, b.s, ring.len)
            if walked >= m and #run == m + 1 and fw < 1e-6 then fw = ring.len end
            if fw <= #run * res * 1.6 + 2.0 then
                piece = (fw >= ring.len - 1e-6) and between(ring, a.s, a.s + ring.len - 1e-6) or between(ring, a.s, b.s)
                if fw >= ring.len - 1e-6 then piece[#piece] = piece[1] end
                if job.straight then piece = thinned(piece, flatTol) end
                if job.straight and job.opts.kinks then piece = kinked(piece, rng(lab * 7919 + (job.opts.seed or 1) * 104729 + #pts)) end
            end
        end
        local host = hostOf(job, other)
        if host then
            local pa, pb = shape.spot(host, a), shape.spot(host, b)
            if pa and pb then
                piece = shape.along(host, pa, pb)
                piece[#piece + 1] = piece[#piece]
            end
        end
        if not piece then
            local ck   = key(run[1][1], run[1][2])
            local ek   = key(run[#run][1], run[#run][2])
            local flip = ck > ek
            local tkey = string.format("%.0f:%.0f:%d:%d:%d", min(ck, ek), max(ck, ek), min(lab, other), max(lab, other), #run)
            local done = (other > 0) and c.pieces[tkey] or nil
            if not done then
                local raw = {}
                local src = run
                if flip then
                    src = {}
                    for q = #run, 1, -1 do src[#src + 1] = run[q] end
                end
                local sa, sb = snapOf(job, c, src[1][1], src[1][2]), snapOf(job, c, src[#src][1], src[#src][2])
                raw[1]       = {sa[1], sa[2]}
                for q = 2, #src do raw[q] = {(c.x0 + (src[q - 1][1] + src[q][1]) / 2.0) * res, (c.y0 + (src[q - 1][2] + src[q][2]) / 2.0) * res} end
                raw[#raw + 1] = {sb[1], sb[2]}
                done = (other > 0 and sa.r and sb.r) and {raw[1], raw[#raw]} or thinned(raw, tol)
                if other > 0 then c.pieces[tkey] = done end
            end
            piece = {}
            if flip then
                for q = #done, 1, -1 do piece[#piece + 1] = done[q] end
            else
                for q = 1, #done do piece[q] = done[q] end
            end
        end
        local kind = (other == street and "street") or (other == yard and "back") or (job.lots[other] and job.lots[other].alley and "back") or "party"
        for q = 1, #piece - 1 do
            pts[#pts + 1] = {piece[q][1], piece[q][2]}
            kinds[#kinds + 1] = (kind == "street" and backAt(job, (piece[q][1] + piece[q + 1][1]) / 2.0, (piece[q][2] + piece[q + 1][2]) / 2.0)) and "back" or kind
            outs[#outs + 1] = other
        end
    end
    local P, K, O = polish(pts, kinds, outs)
    if #P < 3 or area(P) <= 1e-3 or not simple(P) then return nil end
    return P, K, O
end

local function turnAt(P, i)
    local a, b, c = P[(i - 2) % #P + 1], P[i], P[i % #P + 1]
    local ux, uy  = b[1] - a[1], b[2] - a[2]
    local vx, vy  = c[1] - b[1], c[2] - b[2]
    return abs(math.atan2(ux * vy - uy * vx, ux * vx + uy * vy))
end

local function isHard(lot, P, K, O, i)
    local pi = (i - 2) % #P + 1
    return lot.straight or K[pi] ~= K[i] or O[pi] ~= O[i] or turnAt(P, i) > softMax
end

function shape.sound(P)
    local n, need = #P, {}
    for i = 1, n do
        local t = turnAt(P, i)
        if t > needle then return false end
        need[i] = C.wallHalf * math.tan(t / 2.0)
    end
    for i = 1, n do
        local a, b = P[i], P[i % n + 1]
        if sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) < max(wallLeast, need[i] + need[i % n + 1]) then return false end
    end
    return true
end

function shape.tidy(lot)
    local P, K, O = lot.poly, lot.kinds, lot.others
    if shape.sound(P) then return end
    local path, mark, half = {}, {}, {}
    for i, p in ipairs(P) do
        path[i], half[i] = vec3(p[1], p[2], 0), C.wallHalf
        mark[i]          = isHard(lot, P, K, O, i) and i or nil
    end
    local out, ids, _, src = C.ringShort(path, mark, half, wallLeast, tidyGrow)
    if #out == #P then return end
    local Q, K2, O2 = {}, {}, {}
    for i, p in ipairs(out) do
        local w            = ids[i] or src[i]
        Q[i], K2[i], O2[i] = {p.x, p.y}, K[w], O[w]
    end
    if abs(area(Q)) < 1e-3 then return end
    lot.poly, lot.kinds, lot.others = polish(Q, K2, O2)
end

function shape.loop(P)
    local cum = {0.0}
    for i = 1, #P do
        local a, b = P[i], P[i % #P + 1]
        cum[i + 1] = cum[i] + sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
    end
    return {pts = P, cum = cum, len = cum[#P + 1]}
end

function shape.across(R, s, t)
    local ax, ay = pointAt(R, s - t)
    local bx, by = pointAt(R, s + t)
    return sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
end

function shape.tip(R)
    local best, bd, t = nil, tipWide - 1e-6, tipWide
    if R.len <= 2.0 * t then return 0.0, R.len / 2.0 end
    local function try(s)
        local d = shape.across(R, s, t)
        if d < bd and area(between(R, wrap(s - t, R.len), wrap(s + t, R.len))) > 0.0 then best, bd = s, d end
    end
    for i = 1, #R.pts do
        try(R.cum[i])
        if R.cum[i + 1] - R.cum[i] < tipWide then try((R.cum[i] + R.cum[i + 1]) / 2.0) end
    end
    if not best then return nil end
    while 2.0 * t < R.len and shape.across(R, best, t) < tipWide do t = t + res / 5.0 end
    return best, t
end

function shape.blunt(lot)
    for _ = 1, #lot.poly do
        local P, K, O = lot.poly, lot.kinds, lot.others
        local R       = shape.loop(P)
        local s, t    = shape.tip(R)
        if not s then return true end
        if 2.0 * t >= R.len - 1e-6 then return false end
        local ax, ay, i = pointAt(R, s + t)
        local bx, by, j = pointAt(R, s - t)
        local Q, K2, O2 = {{ax, ay}}, {K[i]}, {O[i]}
        local k         = i
        while k ~= j do
            k = k % #P + 1
            Q[#Q + 1], K2[#K2 + 1], O2[#O2 + 1] = P[k], K[k], O[k]
        end
        local open                          = K[i] == "street" and K[j] == "street"
        Q[#Q + 1], K2[#K2 + 1], O2[#O2 + 1] = {bx, by}, open and "street" or "back", open and street or yard
        lot.poly, lot.kinds, lot.others     = polish(Q, K2, O2)
        if #lot.poly < 3 or area(lot.poly) < areaMin or not simple(lot.poly) then return false end
    end
    return true
end

function shape.wide(P)
    local b            = shape.box(P)
    local half, x0, y0 = 0.0, nil, nil
    local function try(x, y)
        if not shape.inside(P, x, y) then return end
        local d = shape.edgeGap(P, x, y)
        if d > half then half, x0, y0 = d, x, y end
    end
    try((b[1] + b[3]) / 2.0, (b[2] + b[4]) / 2.0)
    for y = b[2] + res / 2.0, b[4], res do
        if 2.0 * half >= wideLeast then return true end
        for x = b[1] + res / 2.0, b[3], res do try(x, y) end
    end
    local h = res / 2.0
    while x0 and h > 0.01 do
        local x, y = x0, y0
        for _, d in ipairs(dirs) do try(x + d[1] * h, y + d[2] * h) end
        if x0 == x and y0 == y then h = h / 2.0 end
    end
    return 2.0 * half >= wideLeast, 2.0 * half
end

function shape.join(lot, list)
    local one = #lot.spans == 1 and not lot.spans[1].full and lot.spans[1]
    if lot.kind ~= "through" or not one then return end
    for _, o in ipairs(list) do
        local head, tail = nil, nil
        for i, sp in ipairs((o ~= lot and o.kind == "through" and not o.alley and not o.blocked) and o.spans or {}) do
            if sp[2] == one[1] then head = i end
            if sp[1] == one[2] then tail = i end
        end
        if head and tail then
            local a, b = o.spans[head], o.spans[tail]
            o.spans    = {(a == b) and {one[1], one[1], full = true} or {a[1], b[2]}}
            lot.spans  = {}
            return
        end
    end
end

function shape.inward(ring, s)
    local x, y   = pointAt(ring, s)
    local tx, ty = dirAt(ring, s)
    return x, y, -ty, tx
end

function shape.reach(job, c, lot, a, len)
    local ring = job.rings[c.r]
    local D    = lot.depth
    local skip = min(edgeSkip, len / 4.0)
    local n    = max(1, floor((len - 2.0 * skip) / res))
    for k = 0, n do
        local x, y, nx, ny = shape.inward(ring, a + skip + (len - 2.0 * skip) * k / n)
        local t            = res / 2.0
        while t < D do
            local v = cellAt(c, floor((x + nx * t) / res) - c.x0, floor((y + ny * t) / res) - c.y0)
            if v ~= lot.id and not (v == street and t < frontSkip) then
                D = min(D, (v > 0 and not job.lots[v].alley) and t - backKeep or t)
                break
            end
            t = t + res
        end
    end
    return D
end

function shape.front(job, lot, ring, a, len, salt)
    local piece = between(ring, a, a + len)
    if len >= ring.len - 1e-6 then piece[#piece] = piece[1] end
    if job.straight then piece = thinned(piece, flatTol) end
    if job.straight and job.opts.kinks then piece = kinked(piece, rng(lot.id * 7919 + (job.opts.seed or 1) * 104729 + salt)) end
    return piece
end

function shape.streets(job, E, piece)
    for q = 1, #piece - 1 do
        local back = backAt(job, (piece[q][1] + piece[q + 1][1]) / 2.0, (piece[q][2] + piece[q + 1][2]) / 2.0)
        E[#E + 1] = {piece[q][1], piece[q][2], kind = back and "back" or "street"}
    end
end

function shape.quad(job, c, lot, D)
    local ring = job.rings[c.r]
    local sp   = spanList(job, lot)[1]
    local E    = {}
    local f    = shape.front(job, lot, ring, sp.a, sp.len, 0)
    shape.streets(job, E, f)
    local n    = max(1, math.ceil(sp.len / sample))
    local back = {}
    local raw  = between(ring, sp.a, sp.a + sp.len)
    for k = n, 0, -1 do
        local x, y, nx, ny = shape.inward(ring, sp.a + sp.len * k / n)
        local qx, qy       = x + nx * D, y + ny * D
        local near         = math.huge
        for i = 1, #raw - 1 do near = min(near, (segNear(qx, qy, raw[i][1], raw[i][2], raw[i + 1][1], raw[i + 1][2]))) end
        if k == 0 or k == n or near >= D - 0.05 then back[#back + 1] = {qx, qy} end
    end
    back      = thinned(back, job.straight and flatTol or lineTol)
    E[#E + 1] = {f[#f][1], f[#f][2], kind = "side", at = {sp.a + sp.len}, len = D, out = true}
    for q = 1, #back - 1 do E[#E + 1] = {back[q][1], back[q][2], kind = "back"} end
    E[#E + 1] = {back[#back][1], back[#back][2], kind = "side", at = {sp.a}, len = D}
    return E
end

function shape.corner(job, c, lot)
    local ring = job.rings[c.r]
    local sp   = spanList(job, lot)[1]
    if sp.len >= ring.len - 1e-6 then return nil end
    local ax, ay, pax, pay = shape.inward(ring, sp.a)
    local bx, by, pbx, pby = shape.inward(ring, sp.a + sp.len)
    local det              = pbx * pay - pax * pby
    if abs(det) < 0.2 then return nil end
    local t    = ((bx - ax) * (-pby) + pbx * (by - ay)) / det
    local u    = (pax * (by - ay) - pay * (bx - ax)) / det
    local most = cornerFar * lot.depth
    if t < 2.0 or u < 2.0 or t > most or u > most then return nil end
    local E = {}
    local f = shape.front(job, lot, ring, sp.a, sp.len, 0)
    shape.streets(job, E, f)
    E[#E + 1] = {f[#f][1], f[#f][2], kind = "side", at = {sp.a + sp.len}, len = u, out = true}
    E[#E + 1] = {ax + pax * t, ay + pay * t, kind = "side", at = {sp.a}, len = t}
    return E
end

function shape.through(job, c, lot)
    local ring  = job.rings[c.r]
    local spans = spanList(job, lot)
    local E     = {}
    for k, sp in ipairs(spans) do
        if sp.len >= ring.len - 1e-6 then return nil end
        local f  = shape.front(job, lot, ring, sp.a, sp.len, k)
        local nx = spans[k % #spans + 1]
        shape.streets(job, E, f)
        local qx, qy = pointAt(ring, nx.a)
        E[#E + 1]    = {f[#f][1], f[#f][2], kind = "side", at = {sp.a + sp.len, nx.a}, len = sqrt((qx - f[#f][1]) ^ 2 + (qy - f[#f][2]) ^ 2), whole = true}
    end
    return E
end

function shape.points(E)
    local P = {}
    for i, e in ipairs(E) do P[i] = {e[1], e[2]} end
    return P
end

function shape.edgeGap(P, x, y)
    local best = math.huge
    for i = 1, #P do
        local a, b = P[i], P[i % #P + 1]
        best       = min(best, (segNear(x, y, a[1], a[2], b[1], b[2])))
    end
    return best
end

function shape.owns(job, c, lot, P, kin)
    if #P < 3 or abs(area(P)) < areaMin or not simple(P) then return false end
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(P) do lx, ly, hx, hy = min(lx, p[1]), min(ly, p[2]), max(hx, p[1]), max(hy, p[2]) end
    for ix = floor(lx / res), floor(hx / res) do
        for iy = floor(ly / res), floor(hy / res) do
            local x, y = (ix + 0.5) * res, (iy + 0.5) * res
            local v    = cellAt(c, ix - c.x0, iy - c.y0)
            if v ~= lot.id and not (kin and v > 0 and job.lots[v].kind == kin) and shape.inside(P, x, y) and shape.edgeGap(P, x, y) > ownTol then return false end
        end
    end
    return true
end

function shape.inside(poly, x, y)
    local hit, j = false, #poly
    for i = 1, #poly do
        local a, b = poly[i], poly[j]
        if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then hit = not hit end
        j = i
    end
    return hit
end

function shape.crosses(a, b, c, d)
    local d1 = (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
    local d2 = (b[1] - a[1]) * (d[2] - a[2]) - (b[2] - a[2]) * (d[1] - a[1])
    local d3 = (d[1] - c[1]) * (a[2] - c[2]) - (d[2] - c[2]) * (a[1] - c[1])
    local d4 = (d[1] - c[1]) * (b[2] - c[2]) - (d[2] - c[2]) * (b[1] - c[1])
    return ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0))
end

function shape.gap(P, Q)
    for _, v in ipairs(P) do
        if shape.inside(Q, v[1], v[2]) then return 0.0 end
    end
    for _, v in ipairs(Q) do
        if shape.inside(P, v[1], v[2]) then return 0.0 end
    end
    local best = math.huge
    for i = 1, #P do
        for j = 1, #Q do
            if shape.crosses(P[i], P[i % #P + 1], Q[j], Q[j % #Q + 1]) then return 0.0 end
        end
    end
    for _, v in ipairs(P) do best = min(best, shape.edgeGap(Q, v[1], v[2])) end
    for _, v in ipairs(Q) do best = min(best, shape.edgeGap(P, v[1], v[2])) end
    return best
end

function shape.make(job, c, lot)
    if job.plain[c.r] then return nil end
    local one = #lot.spans == 1 and not lot.spans[1].full
    if lot.kind == "corner" and one then
        local E = shape.corner(job, c, lot)
        if E and shape.owns(job, c, lot, shape.points(E)) then return E end
    elseif lot.kind == "through" then
        local E = shape.through(job, c, lot)
        return (E and shape.owns(job, c, lot, shape.points(E), "through")) and E or nil
    end
    if not one or (lot.kind ~= "regular" and lot.kind ~= "corner") then return nil end
    local sp = spanList(job, lot)[1]
    local D  = shape.reach(job, c, lot, sp.a, sp.len)
    while D >= frontMin do
        local E = shape.quad(job, c, lot, D)
        if shape.owns(job, c, lot, shape.points(E)) then
            lot.reach = D
            return E
        end
        D = D - res
    end
    return nil
end

function shape.clear(c, lot)
    local P = lot.poly
    local b = shape.box(P)
    local m = math.ceil(lot.depth / res) + 2
    for ix = floor(b[1] / res) - c.x0 - m, floor(b[3] / res) - c.x0 + m do
        for iy = floor(b[2] / res) - c.y0 - m, floor(b[4] / res) - c.y0 + m do
            local v  = cellAt(c, ix, iy)
            local t  = ix >= 0 and iy >= 0 and ix < c.nx and iy < c.ny and c.tiles[floor(iy / tile) * c.tw + floor(ix / tile)]
            local on = t and v ~= street and shape.inside(P, (c.x0 + ix + 0.5) * res, (c.y0 + iy + 0.5) * res)
            if t and on and v ~= lot.id then
                t[(iy % tile) * tile + ix % tile + 1] = lot.id
            elseif t and not on and v == lot.id then
                t[(iy % tile) * tile + ix % tile + 1] = yard
            end
        end
    end
end

function shape.spot(P, p)
    local at, u, bd = nil, 0.0, 1.5
    for i = 1, #P do
        local q    = P[i % #P + 1]
        local d, t = segNear(p[1], p[2], P[i][1], P[i][2], q[1], q[2])
        if d < bd then at, u, bd = i, t, d end
    end
    if not at then return nil end
    local q = P[at % #P + 1]
    return {P[at][1] + (q[1] - P[at][1]) * u, P[at][2] + (q[2] - P[at][2]) * u, i = at, u = u}
end

function shape.along(P, a, b)
    local n = #P
    local function walk(step)
        local out, len = {{a[1], a[2]}}, 0.0
        if a.i ~= b.i or (b.u - a.u) * step < 0 then
            local i    = (step > 0) and a.i % n + 1 or a.i
            local last = (step > 0) and b.i or b.i % n + 1
            for _ = 1, n do
                out[#out + 1] = {P[i][1], P[i][2]}
                if i == last then break end
                i = (i - 1 + step) % n + 1
            end
        end
        out[#out + 1] = {b[1], b[2]}
        for k = 2, #out do len = len + sqrt((out[k][1] - out[k - 1][1]) ^ 2 + (out[k][2] - out[k - 1][2]) ^ 2) end
        return out, len
    end
    local back, bl = walk(-1)
    local fore, fl = walk(1)
    return (bl <= fl) and back or fore
end

function shape.box(P)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(P) do lx, ly, hx, hy = min(lx, p[1]), min(ly, p[2]), max(hx, p[1]), max(hy, p[2]) end
    return {lx, ly, hx, hy}
end

function shape.settle(job, c, list)
    local need = 2.0 * backKeep - 1e-3
    for _ = 1, 40 do
        local joined = {}
        for _, lot in ipairs(list) do
            for _, sp in ipairs(lot.spans) do
                for _, cut in ipairs({sp[1], sp[2]}) do
                    joined[cut]      = joined[cut] or {}
                    joined[cut][lot] = true
                end
            end
        end
        local function beside(a, b)
            for _, sp in ipairs(a.spans) do
                if (joined[sp[1]] and joined[sp[1]][b]) or (joined[sp[2]] and joined[sp[2]][b]) then return true end
            end
            return false
        end
        local live = {}
        for _, lot in ipairs(list) do
            if not lot.gone and lot.geo then
                lot.box = lot.box or shape.box(lot.poly)
                live[#live + 1] = lot
            end
        end
        local changed = false
        for i = 1, #live do
            for j = i + 1, #live do
                local A, B = live[i], live[j]
                local a, b = A.box, B.box
                if not A.gone and not B.gone and a[1] - b[3] < need and b[1] - a[3] < need and a[2] - b[4] < need and b[2] - a[4] < need and not beside(A, B) then
                    local gap = shape.gap(A.poly, B.poly)
                    if gap < need then
                        local pick = nil
                        for _, l in ipairs({A, B}) do
                            if l.reach and (not pick or l.reach > pick.reach) then pick = l end
                        end
                        if pick and pick.reach - res >= frontMin then
                            pick.reach          = pick.reach - res
                            local E             = shape.quad(job, c, pick, pick.reach)
                            pick.geo, pick.poly = E, shape.points(E)
                            pick.box            = shape.box(pick.poly)
                            changed             = true
                        elseif gap < backTouch then
                            local out          = pick or ((abs(area(A.poly)) < abs(area(B.poly))) and A or B)
                            out.gone, out.poly = true, nil
                            changed            = true
                        end
                    end
                end
            end
        end
        if not changed then return end
    end
end

function shape.kinds(job, c, list)
    local L     = job.rings[c.r].len
    local sides = {}
    for _, lot in ipairs(list) do
        for _, e in ipairs((not lot.gone and lot.geo) or {}) do
            for _, s in ipairs(e.at or {}) do
                local k  = floor(wrap(s, L) * 20.0 + 0.5)
                sides[k] = sides[k] or {}
                sides[k][#sides[k] + 1] = {lot = lot, len = e.len}
            end
        end
    end
    for _, lot in ipairs(list) do
        if not lot.gone and lot.geo then
            local P, K, O = {}, {}, {}
            local E       = lot.geo
            for i, e in ipairs(E) do
                local q = E[i % #E + 1]
                if e.kind ~= "side" then
                    P[#P + 1], K[#K + 1], O[#O + 1] = {e[1], e[2]}, e.kind, (e.kind == "street") and street or yard
                else
                    local nb = nil
                    for _, s in ipairs(e.at) do
                        for _, o in ipairs(sides[floor(wrap(s, L) * 20.0 + 0.5)] or {}) do
                            if o.lot ~= lot and not o.lot.gone and (not nb or o.len > nb.len) then nb = o end
                        end
                    end
                    local share = nb and min(e.len, nb.len) or 0.0
                    if nb and nb.lot.alley then
                        P[#P + 1], K[#K + 1], O[#O + 1] = {e[1], e[2]}, "back", nb.lot.id
                    elseif nb and (e.whole or share >= e.len - 0.5) then
                        P[#P + 1], K[#K + 1], O[#O + 1] = {e[1], e[2]}, "party", nb.lot.id
                    elseif nb and share > 0.5 then
                        local u = e.out and share / e.len or 1.0 - share / e.len
                        local m = {e[1] + (q[1] - e[1]) * u, e[2] + (q[2] - e[2]) * u}
                        P[#P + 1], K[#K + 1], O[#O + 1] = {e[1], e[2]}, e.out and "party" or "back", e.out and nb.lot.id or yard
                        P[#P + 1], K[#K + 1], O[#O + 1] = m, e.out and "back" or "party", e.out and yard or nb.lot.id
                    else
                        P[#P + 1], K[#K + 1], O[#O + 1] = {e[1], e[2]}, "back", yard
                    end
                end
            end
            P, K, O = polish(P, K, O)
            if #P < 3 or abs(area(P)) <= 1e-3 or not simple(P) then
                lot.gone = true
            else
                lot.poly, lot.kinds, lot.others = P, K, O
            end
        end
    end
end

local function outlines(job, c, late)
    local list = job.byRing[c.r]
    c.oi       = c.oi or 0
    while c.oi < #list do
        c.oi                                  = c.oi + 1
        local lot                             = list[c.oi]
        lot.geo, lot.box, lot.reach, lot.poly = nil, nil, nil, nil
        if not lot.gone and c.best[lot.id] then
            local E = shape.make(job, c, lot)
            if E then
                lot.geo, lot.poly = E, shape.points(E)
            else
                lot.poly, c.traced = outlineOf(job, c, lot.id, lineTol), true
            end
            if not lot.poly then lot.gone = true end
        else
            lot.gone = true
        end
        if late() then return false end
    end
    shape.settle(job, c, list)
    if c.traced then
        for _, lot in ipairs(list) do
            if not lot.gone and lot.geo then shape.clear(c, lot) end
        end
        c.snaps, c.pieces = {}, {}
        components(c)
        for _, lot in ipairs(list) do
            if not lot.gone and not lot.geo then
                local P, K, O = nil, nil, nil
                if c.best[lot.id] then P, K, O = outlineOf(job, c, lot.id, lineTol) end
                if not (P and abs(area(P)) >= areaMin) and not job.plain[c.r] then
                    job.plain[c.r], c.redo = true, true
                    return true
                end
                if P then lot.poly, lot.kinds, lot.others = P, K, O else lot.gone, lot.poly = true, nil end
            end
        end
    end
    shape.kinds(job, c, list)
    local slim = {}
    for _, lot in ipairs(list) do
        if not lot.gone and lot.poly then
            lot.straight, lot.fresh = job.straight or nil, true
            if not (lot.alley or lot.reach) and not (shape.blunt(lot) and shape.wide(lot.poly)) then
                lot.blocked, lot.gone, lot.poly, c.found = true, true, nil, true
                slim[#slim + 1]                          = lot
            else
                shape.tidy(lot)
            end
            if not lot.gone and job.opts.clash and job.opts.clash(lot.poly, lot.z) then lot.blocked, lot.gone, c.found = true, true, true end
        end
    end
    for _, lot in ipairs(slim) do shape.join(lot, list) end
    return true
end

-- =============================================================================
-- JOB
-- =============================================================================

local function newJob(lines, opts)
    opts      = opts or {}
    local job = {lines = lines, opts = opts, f = newField(band), rv = newField(band), ro = newField(false), straight = opts.straight, phase = "field", li = 0, rings = {}, plain = {}, cuts = {}, lots = {}, ends = {}, out = {}, byRing = {}, queue = {}, total = 0}
    return job
end

local function defaultTake(r)
    return function()
        return {front = 6.0 + 6.0 * r(), depth = 9.0 + 5.0 * r()}
    end
end

local function step(job, budget)
    local t0 = os.clock()
    local function late() return budget and os.clock() - t0 > budget end
    if job.phase == "field" then
        while job.li < #job.lines do
            job.li = job.li + 1
            splat(job, job.lines[job.li])
            if late() then return false end
        end
        job.phase = "rings"
    end
    if job.phase == "rings" then
        if not contour(job, late) then return false end
        indexRings(job)
        job.phase, job.ri = "analyse", 0
        if late() then return false end
    end
    if job.phase == "analyse" then
        while job.ri < #job.rings do
            job.ri = job.ri + 1
            analyse(job, job.ri)
            if late() then return false end
        end
        job.rv, job.ro, job.phase = nil, nil, "plan"
    end
    if job.phase == "plan" then
        local take = job.opts.take or defaultTake(rng(job.opts.seed or 1))
        job.pi     = job.pi or 0
        while job.pi < #job.rings do
            job.pi     = job.pi + 1
            local r    = job.pi
            local ring = job.rings[r]
            local any  = false
            for _, m in ipairs(ring.smp) do any = any or m.target end
            if any then
                local used = planRing(job, r, take)
                planFree(job, r, used, take)
                closeGaps(job, r)
            end
            if late() then return false end
        end
        for _, lot in ipairs(job.lots) do
            local tot, on, off, z = 0.0, 0.0, 0.0, nil
            for _, sp in ipairs(spanList(job, lot)) do
                local ring = job.rings[sp.r]
                for _, m in ipairs(ring.smp) do
                    local d = ahead(sp.a, m.s, ring.len)
                    if d <= sp.len then
                        tot = tot + 1
                        if m.target then on = on + 1 end
                        if m.past then off = off + 1 end
                        if m.z then z = z and min(z, m.z) or m.z end
                    end
                end
            end
            lot.z = z
            if tot == 0 or on / tot < 0.5 or off / tot > pastMost then lot.gone, lot.dropped = true, true end
        end
        for r in ipairs(job.rings) do job.byRing[r] = {} end
        for _, lot in ipairs(job.lots) do
            local list = job.byRing[lot.r]
            if not lot.dropped then list[#list + 1] = lot end
        end
        for r, list in ipairs(job.byRing) do
            if #list > 0 then job.queue[#job.queue + 1] = r end
        end
        job.total, job.phase = #job.queue, "blocks"
        if late() then return false end
    end
    if job.phase == "blocks" then
        while true do
            local cur = job.cur
            if not cur then
                local r = table.remove(job.queue)
                if not r then break end
                cur     = {r = r, pass = 1}
                job.cur = cur
            end
            if not cur.c then
                for _, lot in ipairs(job.byRing[cur.r]) do
                    lot.poly, lot.kinds, lot.others = nil, nil, nil
                    lot.gone                        = lot.blocked
                end
                cur.c = newCells(job, cur.r)
            end
            if not labelCells(job, cur.c, budget and max(0.0, budget - (os.clock() - t0))) then return false end
            if not cur.c.comp then
                settle(job, cur.c)
                if late() then return false end
            end
            if not outlines(job, cur.c, late) then return false end
            if cur.c.redo then
                cur.c = nil
            elseif cur.c.found and cur.pass == 1 then
                cur.c, cur.pass = nil, 2
            else
                job.cur = nil
            end
            if late() then return false end
        end
        job.out = {}
        for _, lot in ipairs(job.lots) do
            if lot.poly and not lot.gone and not lot.alley then job.out[#job.out + 1] = lot end
        end
        job.room, job.claims, job.phase = nil, {}, "done"
    end
    return job.phase == "done"
end

-- =============================================================================
-- WALLS
-- =============================================================================

local roleBase = {street = "right", back = "left", party = "start"}

local function wallsOf(lot)
    local P, K, O = lot.poly, lot.kinds, lot.others
    local n       = #P
    local hard    = {}
    local turns   = {}
    for i = 1, n do
        turns[i] = turnAt(P, i)
        if isHard(lot, P, K, O, i) then hard[i] = true end
    end
    local count = 0
    for i = 1, n do
        if hard[i] then count = count + 1 end
    end
    while count < 2 do
        local best, at = -1.0, nil
        for i = 1, n do
            if not hard[i] and turns[i] > best then best, at = turns[i], i end
        end
        if not at then break end
        hard[at], count = true, count + 1
    end
    local first = 1
    for i = 1, n do
        if hard[i] then
            first = i
            break
        end
    end
    local walls, ids, soft, used = {}, {}, {}, {}
    local i                      = first
    repeat
        local role = K[i]
        local base = roleBase[role]
        used[base] = (used[base] or 0) + 1
        local key = base .. used[base]
        local w   = {key = key, role = role, at = i, len = 0.0, other = O[i]}
        ids[i] = key
        w.flat = true
        repeat
            local a, b = P[i], P[i % n + 1]
            w.len      = w.len + sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
            i          = i % n + 1
            if not hard[i] then soft[i], w.flat = true, false end
        until hard[i]
        w.to              = i
        walls[#walls + 1] = w
    until i == first
    local prime = nil
    for _, w in ipairs(walls) do
        if w.role == "street" and (not prime or w.len > prime.len) then prime = w end
    end
    return {pts = P, soft = soft, ids = ids, walls = walls, prime = prime}
end

-- =============================================================================
-- EDITING
-- =============================================================================

local function cutsOf(job)
    local out = {}
    for _, lot in ipairs(job.out) do
        for _, sp in ipairs(lot.spans) do
            if not sp.full then
                for _, c in ipairs({sp[1], sp[2]}) do
                    out[c] = out[c] or {}
                    out[c][#out[c] + 1] = lot
                end
            end
        end
    end
    return out
end

local function again(job, r)
    for _, lot in ipairs(job.byRing[r]) do lot.blocked = nil end
    job.plain[r] = nil
    job.queue, job.total, job.cur, job.phase = {r}, 1, nil, "blocks"
end

local function moveCut(job, cut, s)
    local ring = job.rings[cut.r]
    local L    = ring.len
    local by   = cutsOf(job)
    local lots = by[cut] or {}
    if #lots ~= 2 then return false end
    local d = ahead(cut.s, s, L)
    if d > L / 2.0 then d = d - L end
    for _, lot in ipairs(lots) do
        local step = lot.st.step
        if step then d = floor(d / step + 0.5) * step end
    end
    for _, lot in ipairs(lots) do
        for _, sp in ipairs(spanList(job, lot)) do
            local grow = (sp.len + ((wrap(sp.a, L) == wrap(cut.s, L)) and -d or d))
            if sp.r == cut.r and grow < frontMin then return false end
        end
    end
    if abs(d) < 1e-6 then return false end
    cut.s = wrap(cut.s + d, L)
    if cut.twin then
        local im = imageOf(job, cut.r, cut.s)
        if im then cut.twin.s = im end
    end
    again(job, cut.r)
    return true
end

local function restyle(job, lot, st)
    lot.st = st
    if lot.kind == "regular" or lot.kind == "corner" then lot.depth = st.depth end
    again(job, lot.r)
end

local function cutLine(job, cut, s)
    local ring   = job.rings[cut.r]
    s            = s or cut.s
    local x, y   = pointAt(ring, s)
    local tx, ty = dirAt(ring, s)
    return x, y, -ty, tx
end

local function nearCut(job, x, y, reach)
    local best, bd = nil, reach or 2.0
    for c, lots in pairs(cutsOf(job)) do
        if #lots == 2 then
            local cx, cy = pointAt(job.rings[c.r], c.s)
            local d      = sqrt((cx - x) ^ 2 + (cy - y) ^ 2)
            if d < bd then best, bd = c, d end
        end
    end
    return best
end

local function paramOf(job, r, x, y)
    local ring     = job.rings[r]
    local best, bs = math.huge, 0.0
    local pts      = ring.pts
    for i = 1, #pts do
        local a, b = pts[i], pts[i % #pts + 1]
        local d, t = segNear(x, y, a[1], a[2], b[1], b[2])
        if d < best then best, bs = d, ring.cum[i] + t * (ring.cum[i + 1] - ring.cum[i]) end
    end
    return bs, best
end

local function roomFor(job, lot, poly)
    if job.phase ~= "done" then return false end
    local c = job.room
    if not c or c.r ~= lot.r then
        local was = {}
        for _, l in ipairs(job.byRing[lot.r]) do was[l], l.gone = l.gone, l.blocked end
        c = newCells(job, lot.r)
        labelCells(job, c)
        settle(job, c)
        for _, l in ipairs(job.byRing[lot.r]) do l.gone = was[l] end
        job.room = c
    end
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(poly) do lx, ly, hx, hy = min(lx, p[1]), min(ly, p[2]), max(hx, p[1]), max(hy, p[2]) end
    for x = lx + res / 2.0, hx, res do
        for y = ly + res / 2.0, hy, res do
            if shape.inside(poly, x, y) then
                if cellAt(c, floor(x / res) - c.x0, floor(y / res) - c.y0) ~= yard or fieldAt(job.f, x, y) < 1.0 then return false end
                for _, o in ipairs(job.claims) do
                    if shape.inside(o, x, y) then return false end
                end
            end
        end
    end
    job.claims[#job.claims + 1] = poly
    return true
end

local function lotAt(job, x, y)
    for _, lot in ipairs(job.out) do
        if shape.inside(lot.poly, x, y) then return lot end
    end
    return nil
end

local phases = {field = 0.0, rings = 0.25, analyse = 0.3, plan = 0.4, blocks = 0.5, done = 1.0}

local function progress(job)
    local p = phases[job.phase] or 0.0
    if job.phase == "field" and #job.lines > 0 then p = 0.25 * job.li / #job.lines end
    if job.phase == "blocks" and job.total > 0 then p = 0.5 + 0.5 * (job.total - #job.queue - (job.cur and 1 or 0)) / job.total end
    return p
end

local function frontLen(job, lot)
    local len = 0.0
    for _, sp in ipairs(spanList(job, lot)) do len = len + sp.len end
    return len
end

local function fitStep(job, lot, st)
    local step = st.step
    local len  = frontLen(job, lot)
    local n    = floor(len / step + stepSlack)
    if lot.kind ~= "regular" or n < 1 or n * step < frontMin then return false end
    if st.one then return true end
    local d = len - n * step
    if d <= stepSlack then return true end
    local by = cutsOf(job)
    for _, sp in ipairs(lot.spans) do
        for side, c in ipairs(sp.full and {} or {sp[1], sp[2]}) do
            local other = nil
            for _, l in ipairs(by[c] or {}) do
                if l ~= lot then other = l end
            end
            if other and not other.st.step and moveCut(job, c, (side == 1) and (c.s + d) or (c.s - d)) then
                if abs(frontLen(job, lot) - n * step) < 1e-3 then return true end
                moveCut(job, c, (side == 1) and (c.s - d) or (c.s + d))
            end
        end
    end
    return false
end

local function blocksOf(job)
    local seen, n = {}, 0
    for _, lot in ipairs(job.out) do
        local r = lot.spans[1][1].r
        if not seen[r] then seen[r], n = true, n + 1 end
    end
    return n
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.rng      = rng
M.area     = area
M.thinned  = thinned
M.segNear  = segNear
M.simple   = simple
M.newJob   = newJob
M.step     = step
M.cutsOf   = cutsOf
M.moveCut  = moveCut
M.restyle  = restyle
M.fitStep  = fitStep
M.cutLine  = cutLine
M.nearCut  = nearCut
M.paramOf  = paramOf
M.lotAt    = lotAt
M.roomFor  = roomFor
M.within   = shape.inside
M.pointAt  = pointAt
M.wallsOf  = wallsOf
M.progress = progress
M.frontLen = frontLen
M.blocksOf = blocksOf
M.fieldAt = function(job, x, y) return fieldAt(job.f, x, y) end

return M
