-- =============================================================================
-- MaGE - sidewalks along roads
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local S = require("editor/mage/config/Settings")
local C = require("editor/mage/core/Common")
local P = require("editor/mage/core/Drops")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local marker    = "WarningMaterial"
local sample    = 1.0
local nodeGap   = 3.0
local fineGap   = 0.25
local nodeTurn  = math.rad(8.0)
local reachPad  = 5.0
local minLen    = 1.0
local groundTol = 6.0
local cellSize  = 8.0
local loopTol   = S.paths.loopTol
local joinTol   = 2.0
local joinCos   = math.cos(math.rad(35.0))
local onTol     = 1.0
local overTol   = 0.25
local laneMin   = 2.5
local tinyLen   = 2.0
local roadMin   = 8.0
local res       = 0.5
local band      = 1.5
local probe     = 0.5
local loopMin   = 0.75
local bendSpan  = 4.0
local bendPad   = 1.0
local bendMin   = math.rad(30.0)
local keyBias   = 2 ^ 20
local keySpan   = 2 ^ 21

local defaults = {width = 3.0, gap = 0.0}
local limits   = P.alongLim

-- =============================================================================
-- LINES
-- =============================================================================

local function dirAt(pts, i, closed)
    local n = #pts
    local a = pts[(i > 1) and (i - 1) or (closed and (n - 1) or 1)]
    local b = pts[(i < n) and (i + 1) or (closed and 2 or n)]
    local d = C.flat(b - a)
    if d:length() < 1e-9 then return vec3(1, 0, 0) end
    return d:normalized()
end

local function lengths(pts)
    local cum = {0.0}
    for i = 2, #pts do cum[i] = cum[i - 1] + C.flat(pts[i] - pts[i - 1]):length() end
    return cum
end

local function level(za, zb)
    return math.abs(za - zb) < groundTol
end

local function sameOpts(a, b)
    local x, y = a.o, b.o
    return x == y or (x ~= nil and y ~= nil and math.abs(x.width - y.width) < 1e-6 and math.abs(x.gap - y.gap) < 1e-6)
end

local function boxOf(pts)
    local b = {math.huge, math.huge, -math.huge, -math.huge}
    for _, p in ipairs(pts) do
        b[1], b[2], b[3], b[4] = math.min(b[1], p.x), math.min(b[2], p.y), math.max(b[3], p.x), math.max(b[4], p.y)
    end
    return b
end

local function boxNear(b, p, pad)
    return p.x >= b[1] - pad and p.x <= b[3] + pad and p.y >= b[2] - pad and p.y <= b[4] + pad
end

local function boxMeet(a, b, pad)
    return a[1] <= b[3] + pad and b[1] <= a[3] + pad and a[2] <= b[4] + pad and b[2] <= a[4] + pad
end

local function info(L)
    if not L.len then
        L.cum = L.cum or lengths(L.pts)
        L.len = L.cum[#L.pts]
        L.box = boxOf(L.pts)
    end
    return L
end

local function centre(obj)
    local n = obj:getNodeCount()
    if n < 2 then return nil end
    local closed = n >= 3 and C.flat(obj:getNodePosition(0) - obj:getNodePosition(n - 1)):length() < loopTol
    local dp, hw = {}, {}
    local run    = 0.0
    local edges  = obj:getEdgesTable()
    for i, e in ipairs(edges) do
        local m = e[2]
        if i > 1 then run = run + C.flat(m - edges[i - 1][2]):length() end
        if i == 1 or i == #edges or run >= sample then
            dp[#dp + 1] = vec3(m.x, m.y, m.z)
            hw[#hw + 1] = math.max(0.05, C.flat(e[1] - e[3]):length() / 2.0)
            run         = 0.0
        end
    end
    if #dp >= 2 and C.flat(dp[#dp] - dp[#dp - 1]):length() < sample * 0.25 then
        table.remove(dp, #dp - 1)
        table.remove(hw, #hw - 1)
    end
    if #dp < (closed and 4 or 2) then return nil end
    if closed then dp[#dp] = vec3(dp[1]) end
    return {pts = dp, hw = hw, closed = closed}
end

-- =============================================================================
-- GRID
-- =============================================================================

-- =============================================================================
-- PIECES
-- =============================================================================

local function pointAt(pts, cum, s)
    local n = #pts
    if s <= 0.0 then return vec3(pts[1]), 1 end
    if s >= cum[n] then return vec3(pts[n]), n - 1 end
    local lo, hi = 1, n
    while hi - lo > 1 do
        local mid = math.floor((lo + hi) / 2)
        if cum[mid] <= s then lo = mid else hi = mid end
    end
    local l = cum[hi] - cum[lo]
    local u = (l > 1e-9) and (s - cum[lo]) / l or 0.0
    return pts[lo] + (pts[hi] - pts[lo]) * u, lo
end

local function stretch(pts, cum, a, b, closed)
    local total = cum[#pts]
    local len   = b - a
    local n     = math.max(1, math.ceil(len / fineGap))
    local fine  = {}
    for k = 0, n do
        local s = a + len * k / n
        if s > total then s = closed and (s - total) or total end
        fine[#fine + 1] = pointAt(pts, cum, s)
    end
    local out       = {fine[1]}
    local run, turn = 0.0, 0.0
    for k = 2, #fine - 1 do
        local d0 = C.flat(fine[k] - fine[k - 1])
        local d1 = C.flat(fine[k + 1] - fine[k])
        run      = run + d0:length()
        if d0:length() > 1e-9 and d1:length() > 1e-9 then turn = turn + math.acos(math.max(-1.0, math.min(1.0, d0:normalized():dot(d1:normalized())))) end
        if run >= nodeGap or turn >= nodeTurn then
            out[#out + 1] = fine[k]
            run, turn     = 0.0, 0.0
        end
    end
    if #out > 1 and C.flat(fine[#fine] - out[#out]):length() < nodeGap * 0.5 then out[#out] = nil end
    out[#out + 1] = fine[#fine]
    return out
end

local function endOf(L, atEnd)
    local n = #L.pts
    local p = atEnd and L.pts[n] or L.pts[1]
    local d = dirAt(L.pts, atEnd and n or 1, false)
    return p, atEnd and d or (d * -1.0)
end

local function flipped(L)
    local pts, hw = {}, {}
    for i = #L.pts, 1, -1 do pts[#pts + 1], hw[#hw + 1] = L.pts[i], L.hw[i] end
    return {pts = pts, hw = hw, closed = L.closed, pid = L.pid, over = L.over, pids = L.pids, has = L.has, o = L.o}
end

local function nearest(L, p)
    L.cum          = L.cum or lengths(L.pts)
    local best, at = math.huge, nil
    for i = 1, #L.pts - 1 do
        local a, b = L.pts[i], L.pts[i + 1]
        local ab   = C.flat(b - a)
        local l2   = ab:dot(ab)
        if l2 > 1e-12 then
            local t = math.max(0.0, math.min(1.0, C.flat(p - a):dot(ab) / l2))
            local d = C.flat(p - (a + (b - a) * t)):length()
            if d < best then best, at = d, {i = i, t = t, s = L.cum[i] + (L.cum[i + 1] - L.cum[i]) * t, dir = ab:normalized()} end
        end
    end
    return best, at
end

local function onward(L, at, forward)
    local i, t = at.i, at.t
    local pts  = {L.pts[i] + (L.pts[i + 1] - L.pts[i]) * t}
    local hw   = {L.hw[i] + (L.hw[i + 1] - L.hw[i]) * t}
    if forward then
        for k = i + 1, #L.pts do pts[#pts + 1], hw[#hw + 1] = L.pts[k], L.hw[k] end
    else
        for k = i, 1, -1 do pts[#pts + 1], hw[#hw + 1] = L.pts[k], L.hw[k] end
    end
    return {pts = pts, hw = hw, pids = L.pids}
end

local function covered(B, A)
    info(A)
    info(B)
    if B.len > A.len or not boxMeet(B.box, A.box, 0.0) then return false end
    if B.box[1] < A.box[1] - onTol or B.box[2] < A.box[2] - onTol or B.box[3] > A.box[3] + onTol or B.box[4] > A.box[4] + onTol then return false end
    for i = 1, #B.pts - 1 do
        local a, b = B.pts[i], B.pts[i + 1]
        local n    = math.max(1, math.ceil(C.flat(b - a):length() / sample))
        for k = 0, n do
            if nearest(A, a + (b - a) * (k / n)) > onTol * 0.5 then return false end
        end
    end
    return true
end

local function within(B, A)
    info(A)
    info(B)
    local pad = 0.0
    for _, h in ipairs(A.hw) do pad = math.max(pad, h) end
    if B.len > A.len or not boxMeet(B.box, A.box, 0.0) then return false end
    if B.box[1] < A.box[1] - pad or B.box[2] < A.box[2] - pad or B.box[3] > A.box[3] + pad or B.box[4] > A.box[4] + pad then return false end
    for _, p in ipairs(B.pts) do
        local d, at = nearest(A, p)
        if not at or d > A.hw[at.i] + (A.hw[at.i + 1] - A.hw[at.i]) * at.t + overTol then return false end
    end
    return true
end

local function partnerOf(roads, cur, used)
    local p, d           = endOf(cur, true)
    d                    = C.flat(d)
    local ends, hit, ons = 0, nil, {}
    for q, L in ipairs(roads) do
        if not L.closed and not cur.has[q] and sameOpts(L, cur) and boxNear(info(L).box, p, joinTol + onTol) then
            for _, e in ipairs({false, true}) do
                local pq, dq = endOf(L, e)
                if C.flat(pq - p):length() < joinTol and level(pq.z, p.z) and math.abs(d.x * (pq.y - p.y) - d.y * (pq.x - p.x)) < onTol * 0.5 then
                    ends = ends + 1
                    if -C.flat(dq):dot(d) > joinCos and not used[q] then hit = {q, e and flipped(L) or L} end
                end
            end
            if not used[q] then
                local dist, at = nearest(L, p)
                local z        = at and (L.pts[at.i].z + (L.pts[at.i + 1].z - L.pts[at.i].z) * at.t)
                if dist < onTol and level(z, p.z) and math.abs(at.dir:dot(d)) > joinCos then
                    local ahead = at.dir:dot(d) > 0.0
                    local part  = onward(L, at, ahead)
                    local back  = onward(L, at, not ahead)
                    if #part.pts >= 2 and lengths(part.pts)[#part.pts] > minLen and covered(back, cur) then ons[#ons + 1] = {q, part} end
                end
            end
        end
    end
    if hit and ends == 1 then return hit end
    return (#ons == 1) and ons[1] or nil
end

local function closeOn(cur)
    local n      = #cur.pts
    local cum    = lengths(cur.pts)
    local p, d   = endOf(cur, true)
    local p0, d0 = endOf(cur, false)
    if n >= 3 and C.flat(p - p0):length() < joinTol and -C.flat(d0):dot(C.flat(d)) > joinCos then
        cur.closed            = true
        cur.pts[#cur.pts + 1] = vec3(cur.pts[1])
        cur.hw[#cur.hw + 1]   = cur.hw[1]
        return cur
    end
    local head = {pts = {}, hw = {}}
    for i = 1, n do
        if cum[i] > cum[n] * 0.6 then break end
        head.pts[i], head.hw[i] = cur.pts[i], cur.hw[i]
    end
    if #head.pts < 2 then return cur end
    local dist, at = nearest(head, p)
    if dist >= onTol or at.dir:dot(C.flat(d)) < joinCos then return cur end
    local loop    = onward(cur, at, true)
    local pts, hw = {loop.pts[1]}, {loop.hw[1]}
    for i = 2, #loop.pts - 1 do
        if C.flat(loop.pts[i] - pts[#pts]):length() > sample * 0.5 and C.flat(loop.pts[i] - loop.pts[1]):length() > sample * 0.5 then
            pts[#pts + 1], hw[#hw + 1] = loop.pts[i], loop.hw[i]
        end
    end
    if #pts < 3 then return cur end
    pts[#pts + 1], hw[#hw + 1] = vec3(pts[1]), hw[1]
    loop.pts, loop.hw          = pts, hw
    return {pts = loop.pts, hw = loop.hw, pids = cur.pids, has = cur.has, closed = true, o = cur.o, over = cur.over}
end

local function glued(a, b)
    local n       = #a.pts
    local tip, d  = a.pts[n], dirAt(a.pts, n, false)
    local pts, hw = {}, {}
    for i = 1, n do pts[i], hw[i] = a.pts[i], a.hw[i] end
    local ahead = false
    for i, p in ipairs(b.pts) do
        ahead = ahead or C.flat(p - tip):dot(d) > sample * 0.5
        if ahead then pts[#pts + 1], hw[#hw + 1] = p, b.hw[i] end
    end
    local pids = {}
    for _, x in ipairs(a.pids) do pids[#pids + 1] = x end
    for _, x in ipairs(b.pids) do pids[#pids + 1] = x end
    return {pts = pts, hw = hw, closed = false, pids = pids, has = a.has, o = a.o, over = a.over}
end

local job = nil

local function pause(k, n)
    if not (job and coroutine.running() == job.co) then return end
    job.k, job.n = k or job.k, n or job.n
    if os.clock() > job.stop then coroutine.yield() end
end

local function chains(roads)
    local order = {}
    for r, L in ipairs(roads) do
        L.pids            = {L.pid or ""}
        order[#order + 1] = r
    end
    table.sort(order, function(a, b) return roads[a].pids[1] < roads[b].pids[1] end)
    local used, out, by = {}, {}, {}
    for _, r in ipairs(order) do
        pause()
        for q, A in ipairs(roads) do
            if q ~= r and not used[q] and not used[r] and not roads[r].closed and (covered(roads[r], A) or within(roads[r], A)) then used[r], by[r] = true, q end
        end
    end
    for _, r in ipairs(order) do
        local L = roads[r]
        if not used[r] then
            used[r]   = true
            local cur = {pts = L.pts, hw = L.hw, closed = L.closed, pids = L.pids, has = {[r] = true}, o = L.o, over = L.over}
            if not L.closed then
                for _, back in ipairs({false, true}) do
                    if back then cur = flipped(cur) end
                    local nx = partnerOf(roads, cur, used)
                    while nx do
                        used[nx[1]], cur.has[nx[1]] = true, true
                        cur = glued(cur, nx[2])
                        nx  = partnerOf(roads, cur, used)
                    end
                    if back then cur = flipped(cur) end
                end
                cur = closeOn(cur)
                if not cur.closed then cur = closeOn(flipped(cur)) if cur.closed then cur = flipped(cur) end end
            end
            cur.pid, cur.over = L.pid, L.over
            cur.covers        = {}
            for q in pairs(cur.has) do roads[q].lead = cur.pid end
            for b, q in pairs(by) do
                while by[q] do q = by[q] end
                if cur.has[q] then
                    cur.covers[#cur.covers + 1] = roads[b]
                    roads[b].lead               = cur.pid
                end
            end
            cur.parts = {}
            for q = 1, #roads do
                if cur.has[q] then cur.parts[#cur.parts + 1] = roads[q] end
            end
            for _, B in ipairs(cur.covers) do cur.parts[#cur.parts + 1] = B end
            if #cur.pts >= 2 then out[#out + 1] = cur end
        end
    end
    return out
end


-- =============================================================================
-- AREA
-- =============================================================================

local function cornerKey(ix, iy)
    return (ix + keyBias) * keySpan + (iy + keyBias)
end

local function segsOf(roads)
    local g, reach = C.newGrid(cellSize), 0.0
    for r, L in ipairs(roads) do
        pause()
        local ow    = L.o
        L.iso       = ow.gap + ow.width / 2.0
        local lines = L.parts
        for _, line in ipairs(lines) do
            local pts, hw, segs = line.pts, line.hw, {}
            for i = 1, #pts - 1 do
                local a, b = pts[i], pts[i + 1]
                local abx  = b.x - a.x
                local aby  = b.y - a.y
                local l2   = abx * abx + aby * aby
                if l2 > 1e-6 then
                    local h         = math.max(hw[i], hw[i + 1])
                    reach           = math.max(reach, h + L.iso)
                    segs[#segs + 1] = {road = r, line = line, i = i, closed = line.closed, over = L.over == true, iso = L.iso, l2 = l2, len = math.sqrt(l2),
                                       ax  = a.x, ay = a.y, az = a.z, abx = abx, aby = aby, abz = b.z - a.z, h0 = hw[i], dh = hw[i + 1] - hw[i],
                                       box = {math.min(a.x, b.x) - h, math.min(a.y, b.y) - h, math.max(a.x, b.x) + h, math.max(a.y, b.y) + h}}
                end
            end
            for k, e in ipairs(segs) do
                e.first = k == 1 and not line.closed
                e.last  = k == #segs and not line.closed
                C.gridAdd(g, e, e.box[1], e.box[2], e.box[3], e.box[4])
            end
        end
    end
    g.reach = reach + band
    g.near  = {}
    return g
end

local hitE, hitEdge, hitZ, hitRaw = {}, {}, {}, {}

local function candidates(g, x, y)
    local s      = g.size
    local ix, iy = math.floor(x / s), math.floor(y / s)
    local k      = cornerKey(ix, iy)
    local list   = g.near[k]
    if not list then
        local r   = g.reach
        list      = C.gridNear(g, ix * s - r, iy * s - r, (ix + 1) * s + r, (iy + 1) * s + r)
        g.near[k] = list
    end
    return list
end

local function field(g, roads, x, y, skip)
    local list             = candidates(g, x, y)
    local zRef, zAny, near = nil, nil, math.huge
    local mine, n          = math.huge, 0
    for _, e in ipairs(list) do
        if e.line ~= skip then
            local px, py = x - e.ax, y - e.ay
            local raw    = (px * e.abx + py * e.aby) / e.l2
            local t      = (raw < 0.0) and 0.0 or ((raw > 1.0) and 1.0 or raw)
            local edge
            if raw < 0.0 or raw > 1.0 then
                local lat  = math.abs(px * e.aby - py * e.abx) / e.len - e.h0 - e.dh * t
                local past = ((raw < 0.0) and -raw or (raw - 1.0)) * e.len
                lat        = math.max(lat, 0.0)
                edge       = math.sqrt(lat * lat + past * past)
            else
                local dx = px - e.abx * t
                local dy = py - e.aby * t
                edge     = math.sqrt(dx * dx + dy * dy) - e.h0 - e.dh * t
            end
            local z                                 = e.az + e.abz * t
            n                                       = n + 1
            hitE[n], hitEdge[n], hitZ[n], hitRaw[n] = e, edge, z, raw
            if edge < near then near, zAny = edge, z end
            if e.over == g.layer and edge < mine then mine, zRef = edge, z end
        end
    end
    zRef           = zRef or zAny
    local best, at = math.huge, 0
    for k = 1, n do
        local e = hitE[k]
        if level(hitZ[k], zRef) then
            local v = hitEdge[k] - e.iso
            if v < best then best, at = v, k end
        end
    end
    if at == 0 then return best, nil, near end
    return best, {e = hitE[at], raw = hitRaw[at], z = hitZ[at]}, near
end

local function inMiddle(g, line0, p)
    local x, y = p.x, p.y
    for _, e in ipairs(C.gridNear(g, x, y, x, y)) do
        local line = e.line
        if line ~= line0 then
            local a, b = line.pts[e.i], line.pts[e.i + 1]
            local abx  = b.x - a.x
            local aby  = b.y - a.y
            local l2   = abx * abx + aby * aby
            local t    = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((x - a.x) * abx + (y - a.y) * aby) / l2)) or 0.0
            local dx   = x - a.x - abx * t
            local dy   = y - a.y - aby * t
            local hw   = line.hw[e.i] + (line.hw[e.i + 1] - line.hw[e.i]) * t
            if dx * dx + dy * dy < hw * hw then
                if line.closed then return true end
                info(line)
                local at = line.cum[e.i] + (line.cum[e.i + 1] - line.cum[e.i]) * t
                if math.min(at, line.len - at) > hw + joinTol then return true end
            end
        end
    end
    return false
end

local function freeEnds(g, roads)
    for _, L in ipairs(roads) do
        pause()
        for _, line in ipairs(L.parts) do
            line.free = {false, false}
            if not line.closed then
                local n = #line.pts
                for k, i in ipairs({1, n}) do
                    local p          = line.pts[i]
                    local q          = p + dirAt(line.pts, i) * ((k == 1) and -1.0 or 1.0) * (line.hw[i] + probe)
                    local _, _, near = field(g, roads, q.x, q.y, line)
                    line.free[k]     = near > 0.0 and not inMiddle(g, line, p)
                end
            end
        end
    end
end

local function capped(at)
    local e = at and at.e
    if not e or e.closed then return false end
    local free = e.line.free
    return (e.first and at.raw < 0.0 and free[1]) or (e.last and at.raw > 1.0 and free[2])
end

local function markCells(roads, layer)
    local cells, list = {}, {}
    local function mark(x, y)
        local ix, iy = math.floor(x / res), math.floor(y / res)
        for dx = -1, 1 do
            for dy = -1, 1 do
                local k = cornerKey(ix + dx, iy + dy)
                if not cells[k] then
                    cells[k]        = true
                    list[#list + 1] = {ix + dx, iy + dy}
                end
            end
        end
    end
    local function ring(p, off)
        local steps = math.max(8, math.ceil(2.0 * math.pi * (off + band) / res))
        for k = 0, steps - 1 do
            local a = 2.0 * math.pi * k / steps
            for s = math.max(0.0, off - band), off + band, res do mark(p.x + math.cos(a) * s, p.y + math.sin(a) * s) end
        end
    end
    for _, L in ipairs(roads) do
        pause()
        if (L.over == true) == layer then
            local lines = L.parts
            for _, line in ipairs(lines) do
                local pts, hw = line.pts, line.hw
                local first, prev
                for i = 1, #pts - 1 do
                    local a, b = pts[i], pts[i + 1]
                    local d    = C.flat(b - a)
                    local len  = d:length()
                    if len > 1e-9 then
                        d = d / len
                        if prev and math.acos(math.max(-1.0, math.min(1.0, prev:dot(d)))) * (hw[i] + L.iso + band) > res then ring(a, hw[i] + L.iso) end
                        first, prev = first or d, d
                        local n     = math.max(1, math.ceil(len / res))
                        for k = 0, n do
                            local t   = k / n
                            local px  = a.x + (b.x - a.x) * t
                            local py  = a.y + (b.y - a.y) * t
                            local off = hw[i] + (hw[i + 1] - hw[i]) * t + L.iso
                            for s = off - band, off + band, res do
                                mark(px - d.y * s, py + d.x * s)
                                mark(px + d.y * s, py - d.x * s)
                            end
                        end
                    end
                end
                if not line.closed then
                    for _, i in ipairs({1, #pts}) do
                        ring(pts[i], hw[i] + L.iso)
                        ring(pts[i], L.iso)
                    end
                elseif first and math.acos(math.max(-1.0, math.min(1.0, prev:dot(first)))) * (hw[1] + L.iso + band) > res then
                    ring(pts[1], hw[1] + L.iso)
                end
            end
        end
    end
    return list
end

local caseEdges = {[1] = {{3, 0}}, [2] = {{0, 1}}, [3] = {{3, 1}}, [4] = {{1, 2}}, [6] = {{0, 2}}, [7] = {{3, 2}}, [8] = {{2, 3}}, [9] = {{0, 2}},
                   [11] = {{1, 2}}, [12] = {{1, 3}}, [13] = {{0, 1}}, [14] = {{3, 0}}}

local function contours(g, roads, cells, done, total)
    local vals = {}
    local function value(ix, iy)
        local k = cornerKey(ix, iy)
        local v = vals[k]
        if not v then
            v       = field(g, roads, ix * res, iy * res)
            vals[k] = v
        end
        return v
    end
    local points, links = {}, {}
    local function point(key, ix0, iy0, ix1, iy1)
        if points[key] then return key end
        local a, b  = value(ix0, iy0), value(ix1, iy1)
        local t     = (a == b) and 0.5 or math.max(0.0, math.min(1.0, a / (a - b)))
        local x     = (ix0 + (ix1 - ix0) * t) * res
        local y     = (iy0 + (iy1 - iy0) * t) * res
        local _, at = field(g, roads, x, y)
        points[key] = {x = x, y = y, at = at}
        return key
    end
    local function edge(ix, iy, k)
        if k == 0 then return point(cornerKey(ix, iy) * 2, ix, iy, ix + 1, iy) end
        if k == 2 then return point(cornerKey(ix, iy + 1) * 2, ix, iy + 1, ix + 1, iy + 1) end
        if k == 3 then return point(cornerKey(ix, iy) * 2 + 1, ix, iy, ix, iy + 1) end
        return point(cornerKey(ix + 1, iy) * 2 + 1, ix + 1, iy, ix + 1, iy + 1)
    end
    local function link(a, b)
        if a == b then return end
        links[a] = links[a] or {}
        links[b] = links[b] or {}
        table.insert(links[a], b)
        table.insert(links[b], a)
    end
    for i, c in ipairs(cells) do
        if i % 256 == 0 then pause(done + i, total) end
        local ix, iy  = c[1], c[2]
        local v       = {value(ix, iy), value(ix + 1, iy), value(ix + 1, iy + 1), value(ix, iy + 1)}
        local case    = ((v[1] < 0.0) and 1 or 0) + ((v[2] < 0.0) and 2 or 0) + ((v[3] < 0.0) and 4 or 0) + ((v[4] < 0.0) and 8 or 0)
        local pairsOf = caseEdges[case]
        if case == 5 or case == 10 then
            local mid  = field(g, roads, (ix + 0.5) * res, (iy + 0.5) * res)
            local into = mid < 0.0
            if (case == 5) == into then pairsOf = {{0, 1}, {2, 3}} else pairsOf = {{3, 0}, {1, 2}} end
        end
        for _, pr in ipairs(pairsOf or {}) do link(edge(ix, iy, pr[1]), edge(ix, iy, pr[2])) end
    end
    local seen, out = {}, {}
    local function walk(start)
        local line, cur, prev = {start}, start, nil
        seen[start]           = true
        while true do
            local nx = nil
            for _, k in ipairs(links[cur] or {}) do
                if k ~= prev and not seen[k] then nx = k break end
            end
            if not nx then break end
            seen[nx], prev, cur = true, cur, nx
            line[#line + 1]     = nx
        end
        return line
    end
    local keys = {}
    for k in pairs(links) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        if not seen[k] and #links[k] == 1 then out[#out + 1] = {keys = walk(k), closed = false} end
    end
    for _, k in ipairs(keys) do
        if not seen[k] then
            local line   = walk(k)
            local closed = false
            for _, n in ipairs(links[line[#line]] or {}) do closed = closed or (n == k and #line > 2) end
            out[#out + 1] = {keys = line, closed = closed}
        end
    end
    for _, c in ipairs(out) do
        c.pts = {}
        for _, k in ipairs(c.keys) do
            local p, q = points[k], c.pts[#c.pts]
            if not q or math.abs(p.x - q.x) + math.abs(p.y - q.y) > 1e-6 then c.pts[#c.pts + 1] = p end
        end
        local a, b = c.pts[1], c.pts[#c.pts]
        if c.closed and #c.pts > 1 and math.abs(a.x - b.x) + math.abs(a.y - b.y) <= 1e-6 then c.pts[#c.pts] = nil end
    end
    return out
end

local function oriented(g, roads, pts)
    local n, vote = #pts, 0.0
    for i = 1, n - 1, math.max(1, math.floor(n / 8)) do
        local a, b   = pts[i], pts[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l      = math.sqrt(dx * dx + dy * dy)
        if l > 1e-6 then
            local mx, my = (a.x + b.x) / 2.0, (a.y + b.y) / 2.0
            vote         = vote + field(g, roads, mx + dy / l * probe, my - dx / l * probe) - field(g, roads, mx - dy / l * probe, my + dx / l * probe)
        end
    end
    if vote <= 0.0 then return pts end
    local out = {}
    for k = n, 1, -1 do out[#out + 1] = pts[k] end
    return out
end

local function turnAt(pts, cum, i)
    local a  = pointAt(pts, cum, cum[i] - bendSpan / 2.0)
    local b  = pointAt(pts, cum, cum[i] + bendSpan / 2.0)
    local p  = pts[i]
    local ux = p.x - a.x
    local uy = p.y - a.y
    local vx = b.x - p.x
    local vy = b.y - p.y
    return math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
end

local function rounded(pts, closed, width)
    local n = #pts
    if n < 4 then return pts end
    if closed then
        local ring = {}
        for i = 1, n - 1 do ring[i] = pts[i] end
        local cum0, best, at = lengths(pts), math.huge, 1
        for i = 1, n - 1 do
            local t = math.abs(turnAt(pts, cum0, i))
            if t < best then best, at = t, i end
        end
        pts = {}
        for k = 0, #ring - 1 do pts[#pts + 1] = ring[(at - 1 + k) % #ring + 1] end
        pts[#pts + 1] = vec3(pts[1])
        n             = #pts
    end
    local cum, total = lengths(pts), nil
    total            = cum[n]
    local corners    = {}
    local i          = 1
    while i <= n do
        local t = (cum[i] > bendSpan and cum[i] < total - bendSpan) and turnAt(pts, cum, i) or 0.0
        if t > bendMin then
            local top, ang = i, t
            local j        = i + 1
            while j <= n and cum[j] < total - bendSpan do
                local tj = turnAt(pts, cum, j)
                if tj <= bendMin then break end
                if tj > ang then top, ang = j, tj end
                j = j + 1
            end
            corners[#corners + 1] = {i = top, ang = ang}
            i                     = j
        else
            i = i + 1
        end
    end
    if #corners == 0 then return pts end
    local out, from = {}, 0.0
    for k, c in ipairs(corners) do
        local s    = cum[c.i]
        local prev = (k > 1) and cum[corners[k - 1].i] or 0.0
        local nxt  = (k < #corners) and cum[corners[k + 1].i] or total
        local ang  = math.min(c.ang, math.rad(150.0))
        local rr   = width * bendPad
        local t    = math.min(rr * math.tan(ang / 2.0), (s - prev) * 0.45, (nxt - s) * 0.45)
        local a    = s - t
        for q = 1, n do
            if cum[q] >= from and cum[q] < a then out[#out + 1] = pts[q] end
        end
        local p1 = pointAt(pts, cum, a)
        local p2 = pointAt(pts, cum, s + t)
        local u  = C.flat(p1 - pointAt(pts, cum, a - res))
        local v  = C.flat(pointAt(pts, cum, s + t + res) - p2)
        if u:length() > 1e-9 and v:length() > 1e-9 then
            u          = u / u:length()
            v          = v / v:length()
            local turn = math.abs(math.atan2(u.x * v.y - u.y * v.x, u:dot(v)))
            local k    = 4.0 / 3.0 * math.tan(turn / 4.0) * C.flat(p2 - p1):length() / math.max(1e-6, 2.0 * math.sin(turn / 2.0))
            local c1   = p1 + u * k
            local c2   = p2 - v * k
            local st   = math.max(2, math.ceil(2.0 * t / res))
            for q = 0, st do
                local f       = q / st
                local g       = 1.0 - f
                out[#out + 1] = p1 * (g * g * g) + c1 * (3.0 * g * g * f) + c2 * (3.0 * g * f * f) + p2 * (f * f * f)
            end
        end
        from = s + t
    end
    for q = 1, n do
        if cum[q] > from then out[#out + 1] = pts[q] end
    end
    return out
end

local function areaOf(pts)
    local a = 0.0
    for i = 1, #pts - 1 do a = a + pts[i].x * pts[i + 1].y - pts[i + 1].x * pts[i].y end
    return a / 2.0
end

local function roomy(g, roads, pts, width)
    local yes, all = 0, 0
    for i = 1, #pts - 1, 2 do
        local a, b = pts[i], pts[i + 1]
        local dx   = b.x - a.x
        local dy   = b.y - a.y
        local l    = math.sqrt(dx * dx + dy * dy)
        if l > 1e-9 then
            local h = width / 2.0 / l
            all     = all + 1
            if field(g, roads, a.x - dy * h, a.y + dx * h) > 0.0 then yes = yes + 1 end
        end
    end
    return yes * 2 >= all
end

local function optKey(L)
    return string.format("%.3f|%.3f", L.o.width, L.o.gap)
end

local function meet(pts, j, i, closed)
    local n = #pts
    local function at(k)
        if closed then return pts[(k - 1) % n + 1] end
        return pts[math.max(1, math.min(n, k))]
    end
    local p, q   = at(j), at(i)
    local mx, my = (p.x + q.x) / 2.0, (p.y + q.y) / 2.0
    local mz     = ((p.at and p.at.z or 0.0) + (q.at and q.at.z or 0.0)) / 2.0
    local a      = at(j - 2)
    local b      = at(i + 2)
    local ux, uy = p.x - a.x, p.y - a.y
    local vx, vy = q.x - b.x, q.y - b.y
    local den    = ux * vy - uy * vx
    if math.abs(den) > 1e-6 then
        local t      = ((b.x - a.x) * vy - (b.y - a.y) * vx) / den
        local x, y   = a.x + ux * t, a.y + uy * t
        local dx, dy = x - mx, y - my
        if dx * dx + dy * dy < res * res * 4.0 then mx, my = x, y end
    end
    return vec3(mx, my, mz)
end

local function split(roads, c, layer)
    local pts, n = c.pts, #c.pts
    local tags   = {}
    local other  = {}
    for i, p in ipairs(pts) do
        local mine = p.at and p.at.e.over == layer
        other[i]   = p.at ~= nil and not mine
        tags[i]    = (mine and not capped(p.at)) and optKey(roads[p.at.e.road]) or false
    end
    local start = 1
    if c.closed then
        for i = 1, n do
            local prev = tags[(i == 1) and n or (i - 1)]
            if not tags[i] or tags[i] ~= prev then
                start = i
                break
            end
        end
    end
    local runs, cur = {}, nil
    local last      = c.closed and ((start - 2) % n + 1) or nil
    local function close()
        if cur and #cur.pts >= 2 then runs[#runs + 1] = cur end
        cur = nil
    end
    local whole = c.closed
    for s = 0, n - 1 do
        local i  = (start - 1 + s) % n + 1
        local p  = pts[i]
        local tg = tags[i]
        if not tg then
            if cur and other[i] then cur.pts[#cur.pts + 1] = meet(pts, last, i, c.closed) end
            close()
            whole = false
        else
            local v = vec3(p.x, p.y, p.at.z)
            if cur and cur.opt ~= tg then
                cur.pts[#cur.pts + 1] = v
                close()
                whole = false
            end
            if not cur then
                cur = {opt = tg, pts = {}, owners = {}}
                if last and other[last] then cur.pts[1] = meet(pts, last, i, c.closed) end
            end
            cur.pts[#cur.pts + 1]   = v
            cur.owners[p.at.e.road] = (cur.owners[p.at.e.road] or 0) + 1
        end
        last = i
    end
    if cur and c.closed and other[start] and not whole then cur.pts[#cur.pts + 1] = meet(pts, last, start, true) end
    close()
    if whole and #runs == 1 then
        runs[1].pts[#runs[1].pts + 1] = vec3(runs[1].pts[1])
        runs[1].loop                  = true
    end
    return runs
end

local function plan(roadsIn, o)
    for _, L in ipairs(roadsIn) do L.o = L.o or o end
    local roads  = chains(roadsIn)
    local out, k = {}, {}
    local g      = segsOf(roads)
    freeEnds(g, roads)
    local cells = {[false] = markCells(roads, false), [true] = markCells(roads, true)}
    local total = #cells[false] + #cells[true]
    for _, layer in ipairs({false, true}) do
        g.layer    = layer
        local done = layer and #cells[false] or 0
        for _, c in ipairs(contours(g, roads, cells[layer], done, total)) do
            pause()
            for _, run in ipairs(split(roads, c, layer)) do
                local owner, most = nil, -1
                for r, n in pairs(run.owners) do
                    if n > most or (n == most and r < owner) then owner, most = r, n end
                end
                local L   = roads[owner]
                local raw = oriented(g, roads, run.pts)
                local pts = rounded(raw, run.loop, L.o.width)
                local cum = lengths(pts)
                local len = cum[#pts]
                if len >= math.max(minLen, L.o.width) and roomy(g, roads, raw, L.o.width) and not (run.loop and 2.0 * math.abs(areaOf(pts)) / len < loopMin * L.o.width) then
                    k[owner]      = (k[owner] or 0) + 1
                    out[#out + 1] = {road = owner, side = 1, k = k[owner], loop = run.loop, pts = stretch(pts, cum, 0.0, len, run.loop)}
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.road ~= b.road then return a.road < b.road end
        return a.k < b.k
    end)
    return out, roads
end

-- =============================================================================
-- OBJECTS
-- =============================================================================

local function overOf(obj)
    local v = C.objField(obj, "overObjects")
    return v == "1" or v == "true"
end

local function roadOf(obj)
    local L   = centre(obj)
    local pid = C.pidOf(obj)
    if not (L and pid) then return nil end
    L.pid, L.over, L.id = pid, overOf(obj), obj:getID()
    info(L)
    return (L.len >= tinyLen) and L or nil
end

local function roadsOf(ids)
    local out = {}
    for _, id in ipairs(ids) do
        pause()
        local obj = scenetree.findObjectById(id)
        if obj and obj:getClassName() == "DecalRoad" and C.objField(obj, "material") ~= marker then out[#out + 1] = roadOf(obj) end
    end
    return out
end

local function keyOf(pid, side, k)
    return pid .. "|" .. ((side == 1) and "l" or "r") .. "|" .. k
end

local function sideKey(key)
    return key:match("^(.+|[lr])|")
end

local function scan(f)
    local objs, walks = {}, {}
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        pause()
        local obj = scenetree.findObject(nm)
        if obj and C.objField(obj, "material") == marker then
            local key = C.objDyn(obj, f.from)
            local pid = key and key:match("^(.+)|[lr]|%d+$")
            if pid then
                local d = {id = obj:getID(), key = key, pid = pid, over = overOf(obj), nodes = {}, pts = {}, dyn = {[f.from] = key}}
                for i = 0, obj:getNodeCount() - 1 do
                    local q               = obj:getNodePosition(i)
                    d.pts[#d.pts + 1]     = vec3(q.x, q.y, q.z)
                    d.nodes[#d.nodes + 1] = {pos = vec3(q.x, q.y, q.z), width = obj:getNodeWidth(i)}
                end
                for _, name in ipairs(f.tags) do d.dyn[name] = C.objDyn(obj, name) end
                d.dyn[f.props]    = C.objDyn(obj, f.props)
                walks[#walks + 1] = d
            end
        elseif obj then
            local pid = C.objField(obj, "persistentId")
            if pid then objs[pid] = obj end
        end
    end
    table.sort(walks, function(a, b) return a.key < b.key end)
    return objs, walks
end

local function optsOf(L, d, props)
    local pr = P.parse(d.dyn[props])
    local w  = pr.width or (d.nodes[1] and d.nodes[1].width) or defaults.width
    local g  = pr.gap
    if not g then
        local q        = d.pts[math.max(1, math.ceil(#d.pts / 2))]
        local dist, at = nearest(L, q)
        local hw       = at and (L.hw[at.i] + (L.hw[at.i + 1] - L.hw[at.i]) * at.t) or 0.0
        g              = dist - hw - w / 2.0
    end
    return {width = math.max(limits.width[1], math.min(limits.width[2], w)), gap = math.max(limits.gap[1], math.min(limits.gap[2], g)), cross = pr.cross, park = pr.park}
end

local function nodesOf(obj)
    local pts = {}
    for i = 0, obj:getNodeCount() - 1 do
        local q       = obj:getNodePosition(i)
        pts[#pts + 1] = vec3(q.x, q.y, q.z)
    end
    return pts
end

local function markOf(obj, field)
    local v = field and C.objDyn(obj, field)
    if type(v) ~= "string" or v == "" then return nil end
    local ok, m = pcall(jsonDecode, v)
    if not ok or type(m) ~= "table" or type(m.lead) ~= "string" then return nil end
    local pr = P.parse(jsonEncode({width = m.width, gap = m.gap, cross = m.cross, park = m.park}))
    return {lead = m.lead, o = {width = pr.width or defaults.width, gap = pr.gap or defaults.gap, cross = pr.cross, park = pr.park}}
end

local function alongOf(d, objs, f, seen)
    if seen[d] == nil and objs[d.pid] and markOf(objs[d.pid], f.along) then seen[d] = false end
    if seen[d] == nil then
        local props = f.props
        local pr    = P.parse(d.dyn[props])
        local own   = (not pr.gap) and objs[d.pid] and roadOf(objs[d.pid])
        local g     = pr.gap or (own and optsOf(own, d, props).gap)
        seen[d]     = g and {w = pr.width or (d.nodes[1] and d.nodes[1].width) or defaults.width, g = g} or false
    end
    return seen[d]
end

local function context(sel, objs, all, o, f)
    local mine, byPid, boxes = {}, {}, {}
    for _, L in ipairs(sel) do mine[L.pid] = true end
    local wg    = C.newGrid(cellSize)
    local reach = 0.0
    for _, d in ipairs(all) do
        byPid[d.pid] = byPid[d.pid] or d
        local b      = boxOf(d.pts)
        local w      = boxes[d.pid]
        boxes[d.pid] = w and {math.min(w[1], b[1]), math.min(w[2], b[2]), math.max(w[3], b[3]), math.max(w[4], b[4])} or b
        for _, q in ipairs(d.pts) do C.gridAdd(wg, {q = q, d = d}, q.x, q.y, q.x, q.y) end
        reach = math.max(reach, (d.nodes[1] and d.nodes[1].width or 0.0))
    end
    local pids  = tableKeysSorted(objs)
    local pad   = 2.0 * (o.width + math.abs(o.gap)) + reachPad
    local seen  = {}
    local out   = {}
    local area  = {}
    local done  = {}
    local added = true
    for _, L in ipairs(sel) do area[#area + 1] = L end
    while added do
        added = false
        for _, pid in ipairs(pids) do
            pause()
            local obj = objs[pid]
            if not mine[pid] and not done[pid] and obj:getNodeCount() >= 2 then
                local pts  = nodesOf(obj)
                local box  = boxOf(pts)
                local mark = markOf(obj, f.along)
                local near = false
                for _, L in ipairs(area) do near = near or boxMeet(box, L.box, pad) or (boxes[pid] ~= nil and boxMeet(boxes[pid], L.box, pad)) end
                done[pid]  = near
                local walk = near and (mark and byPid[mark.lead] or byPid[pid])
                local L    = near and (mark == nil or walk) and roadOf(obj)
                if L and not walk and obj:getNodeWidth(0) >= laneMin and L.len >= roadMin then
                    local hits, r = 0, obj:getNodeWidth(0) / 2.0 + reach + math.abs(limits.gap[2])
                    for _, q in ipairs(pts) do
                        for _, e in ipairs(C.gridNear(wg, q.x - r, q.y - r, q.x + r, q.y + r)) do
                            local a        = C.flat(e.q - q):length() < r and alongOf(e.d, objs, f, seen)
                            local dist, at = math.huge, nil
                            if a then dist, at = nearest(L, e.q) end
                            if at and math.abs(dist - (L.hw[at.i] + (L.hw[at.i + 1] - L.hw[at.i]) * at.t) - a.w / 2.0 - a.g) < onTol then
                                hits = hits + 1
                                walk = walk or e.d
                                break
                            end
                        end
                    end
                    if hits * 2 < #pts then walk = nil end
                end
                if walk and L then
                    L.o             = mark and mark.o or optsOf(L, walk, f.props)
                    mine[pid]       = true
                    out[#out + 1]   = L
                    area[#area + 1] = L
                    added           = true
                end
            end
        end
    end
    return out, mine
end

local function nearestPiece(list, q, closedOf)
    local best, bd, bs = nil, math.huge, 0.0
    for _, d in ipairs(list) do
        local s, dist = P.project(d.pts, q, closedOf and closedOf(d))
        if dist < bd then best, bd, bs = d, dist, s end
    end
    return best, bd, bs
end

local function carry(old, new, f)
    for _, d in ipairs(new) do d.drops, d.fixes = {}, {} end
    local function closedOf(d) return d.loop end
    local list = new
    for _, d in ipairs(old) do
        for _, e in ipairs(P.parseDrops(d.dyn[f.drops])) do
            local q           = P.pointAt(d.pts, e.at + P.dropValue(e, "shift"))
            local to, dist, s = nearestPiece(list, q, closedOf)
            if to and dist < to.nodes[1].width then
                e.at, e.shift           = s, nil
                to.drops[#to.drops + 1] = e
            end
        end
        for _, e in ipairs(f.fixes and P.parseFixes(d.dyn[f.fixes]) or {}) do
            local to, dist = nearestPiece(list, vec3(e.x, e.y, d.pts[1].z), closedOf)
            if to and dist < to.nodes[1].width + 3.0 then to.fixes[#to.fixes + 1] = e end
        end
    end
    for _, d in ipairs(new) do
        d.dyn[f.drops] = P.encodeDrops(d.drops)
        if f.fixes then d.dyn[f.fixes] = P.encodeFixes(d.fixes) end
        d.drops, d.fixes = nil, nil
    end
end

local function spawn(d)
    if d.id then SimObject.setForcedId(d.id) end
    d.id      = editor.createRoad(d.nodes, {overObjects = d.over})
    local obj = scenetree.findObjectById(d.id)
    obj:setField("material", 0, marker)
    for name, value in pairs(d.dyn) do editor.setDynamicFieldValue(d.id, name, value, 0) end
end

local function unspawn(d)
    editor.deleteRoad(d.id)
end

local function swap(data, from, to)
    for _, d in ipairs(data[from]) do
        pause()
        unspawn(d)
    end
    for _, d in ipairs(data[to]) do
        pause()
        spawn(d)
    end
    for _, m in ipairs(data.marks or {}) do
        if scenetree.findObjectById(m.id) then editor.setDynamicFieldValue(m.id, data.field, m[to] or "", 0) end
    end
end

local function make(ids, o, f)
    local sel = roadsOf(ids)
    if #sel == 0 then return nil end
    for _, L in ipairs(sel) do L.o = o end
    local objs, all  = scan(f)
    local more, mine = context(sel, objs, all, o, f)
    local roads      = {}
    for _, L in ipairs(sel) do roads[#roads + 1] = L end
    for _, L in ipairs(more) do roads[#roads + 1] = L end
    local old, byKey, oldSide = {}, {}, {}
    for _, d in ipairs(all) do
        if mine[d.pid] then
            old[#old + 1] = d
            byKey[d.key]  = d
            local k       = sideKey(d.key)
            oldSide[k]    = oldSide[k] or {}
            table.insert(oldSide[k], d)
        end
    end
    local new, chosen    = {}, {}
    for _, L in ipairs(sel) do chosen[L.pid] = true end
    local pieces, joined = plan(roads, o)
    for _, pc in ipairs(pieces) do
        pause()
        local L          = joined[pc.road]
        local ow         = L.o or o
        local key        = keyOf(L.pid, pc.side, pc.k)
        local mid        = pc.pts[math.max(1, math.ceil(#pc.pts / 2))]
        local near, dist = nearestPiece(old, mid)
        local like       = (near and dist < ow.width) and near or nearestPiece(oldSide[sideKey(key)] or {}, mid) or byKey[key]
        local d          = {key = key, over = like and like.over or L.over, nodes = {}, pts = pc.pts, loop = pc.loop, dyn = {[f.from] = key}}
        for _, R in ipairs(L.parts) do d.mine = d.mine or chosen[R.pid] end
        for _, p in ipairs(pc.pts) do d.nodes[#d.nodes + 1] = {pos = p, width = ow.width} end
        if pc.loop then d.nodes[#d.nodes].pos = vec3(d.nodes[1].pos) end
        for _, name in ipairs(f.tags) do
            if like and name ~= f.drops and name ~= f.fixes then d.dyn[name] = like.dyn[name] end
        end
        local was      = P.parse(like and like.dyn[f.props])
        d.dyn[f.props] = P.encode({road = (pc.side == 1) and "right" or "left", flip = was.flip, cross = ow.cross, park = ow.park, width = ow.width, gap = ow.gap})
        new[#new + 1]  = d
    end
    carry(old, new, f)
    local marks = {}
    for _, L in ipairs(f.along and roads or {}) do
        local ow  = L.o or o
        local obj = scenetree.findObjectById(L.id)
        local now = jsonEncode({lead = L.lead or L.pid, width = C.roundTo(ow.width, 1000), gap = C.roundTo(ow.gap, 1000), cross = ow.cross or nil, park = ow.park or nil})
        local was = obj and C.objDyn(obj, f.along) or ""
        if obj and was ~= now then marks[#marks + 1] = {id = L.id, old = was, new = now} end
    end
    local picked = {}
    for _, d in ipairs(new) do
        if d.mine then picked[d] = true end
        d.pts, d.loop, d.mine = nil, nil, nil
    end
    for _, d in ipairs(old) do d.pts, d.pid = nil, nil end
    if #new == 0 and #old == 0 and #marks == 0 then return {}, #sel, 0 end
    local data = {old = old, new = new, marks = marks, field = f.along}
    swap(data, "old", "new")
    editor.history:commitAction("MageWalksAlong", data, function(d) swap(d, "new", "old") end, function(d) swap(d, "old", "new") end, true)
    P.reset()
    local out = {}
    for _, d in ipairs(new) do
        if picked[d] then out[#out + 1] = d.id end
    end
    return out, #sel, #more
end

local function start(ids, o, f)
    job    = {k = 0, n = 0, stop = 0.0}
    job.co = coroutine.create(function() return xpcall(make, debug.traceback, ids, o, f) end)
end

local function step(budget)
    job.stop                       = os.clock() + budget
    local _, ok, made, roads, more = coroutine.resume(job.co)
    if coroutine.status(job.co) ~= "dead" then return false end
    job = nil
    if not ok then error(made, 0) end
    return true, made, roads, more
end

local function run(ids, o, f)
    start(ids, o, f)
    while true do
        local fin, made, roads, more = step(math.huge)
        if fin then return made, roads, more end
    end
end

local function progress()
    if not job then return nil end
    return job.k, job.n
end

local function abort()
    job = nil
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults = defaults
M.limits   = limits
M.plan     = plan
M.make     = run
M.start    = start
M.step     = step
M.progress = progress
M.abort    = abort
M.budget   = 0.25

return M
