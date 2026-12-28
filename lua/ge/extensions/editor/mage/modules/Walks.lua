-- =============================================================================
-- MaGE - sidewalks along roads
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local S     = require("editor/mage/config/Settings")
local C     = require("editor/mage/core/Common")
local P     = require("editor/mage/core/Drops")
local T     = require("editor/mage/modules/Structs")
local Store = require("editor/mage/modules/Store")
local RL    = require("editor/mage/core/RoadLink")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local marker    = "WarningMaterial"
local sample    = 1.0
local nodeGap   = 3.0
local fineGap   = 0.25
local nodeMin   = 0.5
local shapeTol  = 0.03
local smoothN   = 2
local reachPad  = 5.0
local minLen    = 1.0
local handTol   = 0.01
local keyStep   = 1000
local handProbe = {-1.0, -0.5, 0.0, 0.5, 1.0}
local groundTol = 6.0
local deckTol   = 1.5
local deckSnap  = 2.0
local deckMin   = 0.2
local cellSize  = 8.0
local loopTol   = S.paths.loopTol
local joinTol   = 2.0
local joinCos   = math.cos(math.rad(35.0))
local onTol     = 1.0
local sideStep  = 10.0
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

local linkTol                       = 0.03
local linkZ                         = 1.0
local linkRun                       = 3
local cornerTol                     = 0.02
local bendStep                      = 2.0
local linkGap                       = 0.5
local keepSame                      = 0.05
local keepSnap                      = 2.0
local linkWin                       = 24
local linkPause                     = 64
local cornerFit                     = 0.35
local cornerWide                    = 1.5
local cornerSpan                    = 4.0
local miterStep, miterMin, miterMax = math.rad(1.0), math.rad(25.0), math.rad(130.0)
local miterGap, miterFar, miterIn   = 2.5, 15.0, 0.15
local bendCos                       = math.cos(math.rad(0.5))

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
    return x == y or (x ~= nil and y ~= nil and math.abs(x.width - y.width) < 1e-6 and math.abs(x.gap - y.gap) < 1e-6 and x.ends == y.ends and x.bend == y.bend)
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
    local raw, m = fine, #fine
    fine         = {}
    for k = 1, m do
        if k <= smoothN or k > m - smoothN then
            fine[k] = raw[k]
        else
            local sum = vec3(0, 0, 0)
            for q = k - smoothN, k + smoothN do sum = sum + raw[q] end
            fine[k] = sum / (2 * smoothN + 1)
        end
    end
    local keep = {[1] = true, [#fine] = true}
    local function simplify(a0, b0)
        local best, at = shapeTol, nil
        local pa, pb   = fine[a0], fine[b0]
        local ab       = pb - pa
        local l2       = ab:dot(ab)
        for k = a0 + 1, b0 - 1 do
            local t = (l2 > 1e-12) and math.max(0.0, math.min(1.0, (fine[k] - pa):dot(ab) / l2)) or 0.0
            local d = (fine[k] - (pa + ab * t)):length()
            if d > best then best, at = d, k end
        end
        if at then
            keep[at] = true
            simplify(a0, at)
            simplify(at, b0)
        end
    end
    simplify(1, #fine)
    local out = {fine[1]}
    for k = 2, #fine do
        if keep[k] then
            local last = out[#out]
            local d    = C.flat(fine[k] - last):length()
            local m    = math.ceil(d / nodeGap - 1e-9)
            for q = 1, m - 1 do out[#out + 1] = last + (fine[k] - last) * (q / m) end
            out[#out + 1] = fine[k]
        end
    end
    local thin = {out[1]}
    for k = 2, #out - 1 do
        local a, b = thin[#thin], out[k + 1]
        local ab   = C.flat(b - a)
        local l    = ab:length()
        local off  = (l > 1e-9) and math.abs(ab.x * (out[k].y - a.y) - ab.y * (out[k].x - a.x)) / l or 0.0
        local ends = C.flat(out[k] - out[1]):length() < nodeMin or C.flat(out[k] - out[#out]):length() < nodeMin
        if not ends and (C.flat(out[k] - a):length() >= nodeMin or off > shapeTol) then thin[#thin + 1] = out[k] end
    end
    if #thin > 1 and C.flat(out[#out] - thin[#thin]):length() < nodeMin then thin[#thin] = nil end
    thin[#thin + 1] = out[#out]
    return thin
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

local pause = C.jobPause

local function chains(roads)
    local order = {}
    for r, L in ipairs(roads) do
        L.pids            = {L.pid or ""}
        order[#order + 1] = r
    end
    table.sort(order, function(a, b)
        if (roads[a].fake == true) ~= (roads[b].fake == true) then return roads[b].fake == true end
        return roads[a].pids[1] < roads[b].pids[1]
    end)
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
            cur.fake          = L.fake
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

local function offDeck(h, p)
    if not h then return true end
    local g = h.kind == "bridge" and core_terrain.getTerrainHeight(vec3(p.x, p.y, 0))
    return g and g > h.drive + 0.05 or false
end

local function segsOf(roads)
    local g, reach = C.newGrid(cellSize), 0.0
    for r, L in ipairs(roads) do
        pause()
        local ow    = L.o
        L.iso       = ow.gap + ow.width / 2.0
        local lines = L.parts
        local all   = {}
        local lone  = L.over == true
        local apart = false
        for _, line in ipairs(lines) do
            local pts, hw, segs = line.pts, line.hw, {}
            line.deckAt         = {}
            for i = 1, #pts - 1 do
                local a, b = pts[i], pts[i + 1]
                local abx  = b.x - a.x
                local aby  = b.y - a.y
                local l2   = abx * abx + aby * aby
                local mid  = (a + b) / 2.0
                local deck = not offDeck(T.onDeck(mid, true), mid)
                line.deckAt[i] = deck
                lone           = lone and not deck
                if l2 > 1e-6 then
                    local h = math.max(hw[i], hw[i + 1])
                    reach   = math.max(reach, h + L.iso)
                    segs[#segs + 1] = {road = r, line = line, i = i, closed = line.closed, over = L.over == true or deck, iso = L.iso, l2 = l2, len = math.sqrt(l2),
                                       deck = deck, under = not deck and (T.clearance(a, nil, true) or T.clearance((a + b) / 2.0, nil, true) or T.clearance(b, nil, true)) ~= nil,
                                       ax  = a.x, ay = a.y, az = a.z, abx = abx, aby = aby, abz = b.z - a.z, h0 = hw[i], dh = hw[i + 1] - hw[i],
                                       box = {math.min(a.x, b.x) - h, math.min(a.y, b.y) - h, math.max(a.x, b.x) + h, math.max(a.y, b.y) + h}}
                end
            end
            for k, e in ipairs(segs) do
                e.first = k == 1 and not line.closed
                e.last  = k == #segs and not line.closed
                apart   = apart or e.under
                all[#all + 1] = e
                C.gridAdd(g, e, e.box[1], e.box[2], e.box[3], e.box[4])
            end
        end
        L.tier = (lone and apart) and 2 or nil
        for _, e in ipairs(L.tier and all or {}) do e.over = L.tier end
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
        local r = g.reach
        list    = C.gridNear(g, ix * s - r, iy * s - r, (ix + 1) * s + r, (iy + 1) * s + r)
        g.near[k] = list
    end
    return list
end

local function field(g, roads, x, y, skip)
    local list             = candidates(g, x, y)
    local zRef, zAny, near = nil, nil, math.huge
    local eRef, eAny       = nil, nil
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
            local z = e.az + e.abz * t
            n       = n + 1
            hitE[n], hitEdge[n], hitZ[n], hitRaw[n] = e, edge, z, raw
            if edge < near then near, zAny, eAny = edge, z, e end
            if e.over == g.layer and edge < mine then mine, zRef, eRef = edge, z, e end
        end
    end
    if not eRef and eAny and eAny.deck and g.layer ~= true then return g.reach, nil, near end
    zRef, eRef     = zRef or zAny, eRef or eAny
    local best, at = math.huge, 0
    for k = 1, n do
        local e = hitE[k]
        if level(hitZ[k], zRef) and not (((e.deck and eRef.under) or (e.under and eRef.deck)) and math.abs(hitZ[k] - zRef) > deckTol) then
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
        local own = L.tier or (L.over == true)
        local any = own == layer
        for _, line in ipairs(L.parts) do
            for i = 1, #line.pts - 1 do any = any or ((own or line.deckAt[i]) == layer) end
        end
        if any then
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
                local f = q / st
                local g = 1.0 - f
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
            cur.deck                = cur.deck or p.at.e.deck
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

local function handAt(hands, p, nrm, hw)
    for _, h in ipairs(hands) do
        if boxNear(h.box, p, hw + h.wide) then
            for _, t in ipairs(handProbe) do
                local q             = p + nrm * (t * (hw - handTol))
                local at, dist, len = P.project(h.pts, q, h.closed)
                if h.closed or (at > 1e-4 and at < len - 1e-4) then
                    local k = 1
                    while k < #h.cum - 1 and h.cum[k + 1] < at do k = k + 1 end
                    local span = h.cum[k + 1] - h.cum[k]
                    local u    = (span > 1e-9) and math.max(0.0, math.min(1.0, (at - h.cum[k]) / span)) or 0.0
                    local w    = h.ws[k] + (h.ws[k + 1] - h.ws[k]) * u
                    if dist < w / 2.0 - handTol then return true end
                end
            end
        end
    end
    return false
end

local function handEdge(hands, free, hit, hw)
    local d = C.flat(hit - free)
    if d:length() < 1e-6 then return nil end
    local nrm    = vec3(-d.y, d.x, 0.0):normalized()
    local lo, hi = 0.0, 1.0
    for _ = 1, 14 do
        local mid = (lo + hi) / 2.0
        if handAt(hands, free + (hit - free) * mid, nrm, hw) then hi = mid else lo = mid end
    end
    if lo * d:length() < handTol then return nil end
    return free + (hit - free) * lo
end

local function outside(pts, loop, hw, hands, deck)
    local runs, cur, cut = {}, {}, false
    local was, prev      = nil, nil
    local cutHere        = false
    for i, p in ipairs(pts) do
        local dir = dirAt(pts, i, loop)
        local now = (not deck and T.inTunnel(p, true)) and "tunnel" or ((hands and handAt(hands, p, vec3(-dir.y, dir.x, 0.0), hw)) and "hand" or nil)
        if now then
            cut = true
            if now == "hand" and prev and not was then
                local e = handEdge(hands, prev, p, hw)
                if e then cur[#cur + 1] = e end
            end
            if #cur >= 2 then runs[#runs + 1] = {pts = cur, hand = cutHere or now == "hand"} end
            cur, cutHere = {}, false
        else
            if was == "hand" then
                cutHere = true
                local e = handEdge(hands, p, prev, hw)
                if e then cur[#cur + 1] = e end
            end
            cur[#cur + 1] = p
        end
        was, prev = now, p
    end
    if not cut then return {{pts = pts, loop = loop}} end
    if #cur >= 2 then runs[#runs + 1] = {pts = cur, hand = cutHere} end
    local out = {}
    for _, r in ipairs(runs) do
        if lengths(r.pts)[#r.pts] >= (r.hand and math.max(minLen, 2.0 * hw) or minLen) then out[#out + 1] = r end
    end
    return out
end

local function plan(roadsIn, o, hands)
    for _, L in ipairs(roadsIn) do L.o = L.o or o end
    local roads  = chains(roadsIn)
    local out, k = {}, {}
    local g      = segsOf(roads)
    freeEnds(g, roads)
    local layers       = {false, true, 2}
    local cells, total = {}, 0
    for _, layer in ipairs(layers) do
        cells[layer] = markCells(roads, layer)
        total        = total + #cells[layer]
    end
    local done = 0
    for _, layer in ipairs(layers) do
        g.layer = layer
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
                    for _, part in ipairs(outside(stretch(pts, cum, 0.0, len, run.loop), run.loop, L.o.width / 2.0, hands, run.deck)) do
                        k[owner]      = (k[owner] or 0) + 1
                        out[#out + 1] = {road = owner, side = 1, k = k[owner], loop = part.loop, pts = part.pts, deck = run.deck}
                    end
                end
            end
        end
        done = done + #cells[layer]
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

local function onDeck(n)
    local p, best = n.pos, nil
    for _, h in ipairs(T.at(p.x, p.y, n.width / 2.0)) do
        if h.drive and math.abs(h.drive - p.z) <= deckSnap and math.sqrt(h.d2) - n.width / 2.0 < h.hw and (not best or math.abs(h.drive - p.z) < math.abs(best.drive - p.z)) then best = h end
    end
    if offDeck(best, p) then return end
    local dx, dy = p.x - best.cx, p.y - best.cy
    local r      = math.sqrt(dx * dx + dy * dy)
    local inner  = r - n.width / 2.0
    local edge   = best.inset or T.config().bridge.edge
    local w      = math.max(deckMin, best.hw - edge - inner)
    local m      = inner + w / 2.0
    local k      = (r > 1e-6) and (m - r) / r or 0.0
    local q      = vec3(p.x + dx * k, p.y + dy * k, best.drive)
    for _, h in ipairs(T.at(q.x, q.y, w / 2.0)) do
        if h.id == best.id then q.z = h.drive end
    end
    n.pos   = q
    n.width = C.roundTo(w, 1000)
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
    T.refresh()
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

local function uneven(nodes)
    local w = nodes[1] and (nodes[1].width or nodes[1][4])
    for _, n in ipairs(nodes) do
        if math.abs((n.width or n[4]) - w) > 1e-3 then return true end
    end
    return false
end

local function widen(n, w, L)
    n.width = w
    local r = n.l and L and L[n.l[2]]
    local E = r and RL.edges(r)
    if E then n.pos = RL.point(E, r.side, n.l[1], n.l[3] + w / 2.0) end
end

local function spotOn(new, r, at, w0, f)
    for _, e in ipairs(new) do
        if e.link and P.parse(e.dyn[f.props]).width == w0 then
            for k = 1, #e.nodes - 1 do
                local a, b = e.nodes[k], e.nodes[k + 1]
                local s    = a.l and b.l and a.l[2] == b.l[2] and e.link[a.l[2]]
                if s and s.pid == r.pid and s.side == r.side and at >= math.min(a.l[1], b.l[1]) - keepSame and at <= math.max(a.l[1], b.l[1]) + keepSame then return e, k, a, b end
            end
        end
    end
end

local function keepWidth(new, n, r, w0, f)
    if r then
        local e, k, a, b = spotOn(new, r, n[10], w0, f)
        if e then
            local hit = math.abs(a.l[1] - n[10]) <= keepSame and a or (math.abs(b.l[1] - n[10]) <= keepSame and b)
            if not hit then
                hit = {pos = vec3(a.pos), width = w0, l = {n[10], a.l[2], a.l[3]}}
                table.insert(e.nodes, k + 1, hit)
            end
            widen(hit, n[4], e.link)
            return
        end
    end
    local best, hit, link = keepSnap, nil, nil
    for _, e in ipairs(math.abs(n[4] - w0) > 1e-3 and new or {}) do
        for _, m in ipairs(P.parse(e.dyn[f.props]).width == w0 and e.nodes or {}) do
            local far = C.flat(m.pos - vec3(n[1], n[2], n[3])):length()
            if far < best then best, hit, link = far, m, e.link end
        end
    end
    if hit then widen(hit, n[4], link) end
end

local function keepWidths(old, new, f)
    for _, d in ipairs(old) do
        local u  = uneven(d.nodes) and Store.isGhost(d.id) and Store.unit(d.id)
        local w0 = u and P.parse(d.dyn[f.props]).width
        local function own(i) local n = u.nodes[i] return n ~= nil and math.abs(n[4] - w0) > 1e-3 end
        for i, n in ipairs(w0 and u.nodes or {}) do
            if own(i) or own(i - 1) or own(i + 1) then keepWidth(new, n, n[10] and u.link and u.link.roads[n[11]], w0, f) end
        end
    end
    for _, e in ipairs(new) do
        local a, z = e.nodes[1], e.nodes[#e.nodes]
        if #e.nodes > 2 and a.width ~= z.width and C.flat(a.pos - z.pos):length() < math.abs(a.width - z.width) then
            local w = math.max(a.width, z.width)
            widen(a, w, e.link)
            widen(z, w, e.link)
        end
    end
end

local function readWalk(obj, f)
    local key = C.objDyn(obj, f.from)
    local pid = C.keyRoad(key)
    if not pid then return nil end
    local d = {id = obj:getID(), key = key, pid = pid, uid = C.pidOf(obj), over = overOf(obj), nodes = {}, pts = {}, dyn = {[f.from] = key}}
    for i = 0, obj:getNodeCount() - 1 do
        local q               = obj:getNodePosition(i)
        d.pts[#d.pts + 1]     = vec3(q.x, q.y, q.z)
        d.nodes[#d.nodes + 1] = {pos = vec3(q.x, q.y, q.z), width = obj:getNodeWidth(i)}
    end
    local u = Store.isGhost(d.id) and Store.unit(d.id)
    d.tied  = {}
    if u and u.link then
        d.pts = obj:dense() or d.pts
        for _, r in ipairs(u.link.roads) do d.tied[#d.tied + 1] = r.pid end
    end
    for _, name in ipairs(f.tags) do d.dyn[name] = C.objDyn(obj, name) end
    d.dyn[f.props] = C.objDyn(obj, f.props)
    return d
end

local walkMemo = {seq = nil, from = nil, recs = {}}

local function edgeKey(u)
    if not u.link then return "" end
    local parts = {}
    for _, r in ipairs(u.link.roads) do parts[#parts + 1] = tostring(RL.edges(r)) end
    return table.concat(parts, "|")
end

local function scan(f)
    local objs, walks  = {}, {}
    local hands, taken = {}, {}
    local ch           = walkMemo.seq and walkMemo.from == f.from and Store.since(walkMemo.seq)
    local recs         = {}
    local from         = Store.changes()
    for _, obj in ipairs(C.roads("DecalRoad")) do
        pause()
        if C.objField(obj, "material") == marker then
            local id = obj:getID()
            local d
            if Store.isGhost(id) then
                local ek  = edgeKey(Store.unit(id))
                local rec = walkMemo.recs[id]
                if not (ch and rec and not ch[id] and rec.ek == ek) then rec = {d = readWalk(obj, f), ek = ek} end
                recs[id] = rec
                if rec.d then
                    d = {}
                    for k, v in pairs(rec.d) do d[k] = v end
                end
            else
                d = readWalk(obj, f)
            end
            if d then walks[#walks + 1] = d else hands[#hands + 1] = obj end
        elseif obj then
            local pid = C.objField(obj, "persistentId")
            if pid then objs[pid] = obj end
        end
    end
    walkMemo.seq, walkMemo.from, walkMemo.recs = from, f.from, recs
    table.sort(walks, function(a, b) return a.key < b.key end)
    return objs, walks, hands, taken
end

local function handsOf(list)
    local out = {}
    for _, obj in ipairs(list) do
        local id         = obj:getID()
        local pts, ws    = {}, {}
        local dp, _, src = nil, nil, nil
        if Store.isGhost(id) and Store.unit(id).link then dp, _, src = obj:dense() end
        if dp and src and #dp >= 2 then
            local last = 0
            for k, p in ipairs(dp) do
                pts[k] = p
                if src[k] then
                    ws[k] = obj:getNodeWidth(src[k] - 1)
                    for j = last + 1, k - 1 do ws[j] = (last > 0) and (ws[last] + (ws[k] - ws[last]) * (j - last) / (k - last)) or ws[k] end
                    last = k
                end
            end
            for j = last + 1, #dp do ws[j] = ws[last] or obj:getNodeWidth(0) end
        else
            for i = 0, obj:getNodeCount() - 1 do pts[i + 1], ws[i + 1] = obj:getNodePosition(i), obj:getNodeWidth(i) end
        end
        if #pts >= 2 then
            local wide = 0.0
            for _, w in ipairs(ws) do wide = math.max(wide, w) end
            out[#out + 1] = {pts = pts, ws = ws, cum = lengths(pts), box = boxOf(pts), wide = wide / 2.0, closed = #pts >= 3 and C.flat(pts[1] - pts[#pts]):length() < 1e-3}
        end
    end
    return out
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
    return {width = math.max(limits.width[1], math.min(limits.width[2], w)), gap = math.max(limits.gap[1], math.min(limits.gap[2], g)), cross = pr.cross, park = pr.park, ends = pr.ends, bend = pr.bend}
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
    local pr = P.parse(C.encode({width = m.width, gap = m.gap, cross = m.cross, park = m.park, ends = m.ends, bend = m.bend}))
    return {lead = m.lead, o = {width = pr.width or defaults.width, gap = pr.gap or defaults.gap, cross = pr.cross, park = pr.park, ends = pr.ends, bend = pr.bend}}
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

local function beside(L, all, props)
    local reach = 0.0
    for _, hw in ipairs(L.hw) do reach = math.max(reach, hw) end
    local list = {}
    for _, d in ipairs(all) do
        local pr  = P.parse(d.dyn[props])
        local off = (pr.gap or defaults.gap) + (pr.width or defaults.width) / 2.0
        if #d.pts >= 2 and boxMeet(boxOf(d.pts), L.box, reach + off + onTol) then list[#list + 1] = {d = d, line = {pts = d.pts}, off = off} end
    end
    local n, hits, found = 0, 0, nil
    for s = sideStep / 2.0, L.len, sideStep do
        local i = 1
        while i < #L.pts - 1 and L.cum[i + 1] < s do i = i + 1 end
        local t  = (s - L.cum[i]) / math.max(1e-9, L.cum[i + 1] - L.cum[i])
        local q  = L.pts[i] + (L.pts[i + 1] - L.pts[i]) * t
        local hw = L.hw[i] + (L.hw[i + 1] - L.hw[i]) * t
        n        = n + 1
        for _, e in ipairs(list) do
            if math.abs(nearest(e.line, q) - hw - e.off) < onTol then
                hits, found = hits + 1, found or e.d
                break
            end
        end
    end
    return (n > 0 and hits * 2 >= n) and found or nil
end

local function context(sel, objs, all, o, f)
    local mine, byPid, boxes, tied = {}, {}, {}, {}
    for _, L in ipairs(sel) do mine[L.pid] = true end
    local wg    = C.newGrid(cellSize)
    local reach = 0.0
    for _, d in ipairs(all) do
        local own = #d.tied == 0
        for _, pid in ipairs(d.tied) do
            tied[pid] = tied[pid] or d
            own       = own or pid == d.pid
        end
        if own then byPid[d.pid] = byPid[d.pid] or d end
        local b = boxOf(d.pts)
        local w = boxes[d.pid]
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
    local geo   = {}
    for _, L in ipairs(sel) do area[#area + 1] = L end
    while added do
        added = false
        for _, pid in ipairs(pids) do
            pause()
            local obj = objs[pid]
            if not mine[pid] and not done[pid] and obj:getNodeCount() >= 2 then
                local gp = geo[pid]
                if not gp then
                    gp     = {pts = nodesOf(obj)}
                    gp.box = boxOf(gp.pts)
                    geo[pid] = gp
                end
                if gp.mark == nil then gp.mark = markOf(obj, f.along) or false end
                local pts, box = gp.pts, gp.box
                local mark     = gp.mark or nil
                local near     = false
                for _, L in ipairs(area) do near = near or boxMeet(box, L.box, pad) or (boxes[pid] ~= nil and boxMeet(boxes[pid], L.box, pad)) end
                done[pid]  = near
                local walk = near and (mark and byPid[mark.lead] or byPid[pid] or tied[pid])
                local L    = near and roadOf(obj)
                if L and mark and not walk then walk = beside(L, all, f.props) end
                if mark and not walk then L = nil end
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

local pieceBox = setmetatable({}, {__mode = "k"})

local function nearestPiece(list, q, closedOf)
    local best, bd, bs = nil, math.huge, 0.0
    for _, d in ipairs(list) do
        local b = pieceBox[d.pts]
        if not b then
            b               = boxOf(d.pts)
            pieceBox[d.pts] = b
        end
        local dx = math.max(b[1] - q.x, q.x - b[3], 0.0)
        local dy = math.max(b[2] - q.y, q.y - b[4], 0.0)
        if dx * dx + dy * dy <= bd * bd + 1e-6 then
            local s, dist = P.project(d.pts, q, closedOf and closedOf(d))
            if dist < bd then best, bd, bs = d, dist, s end
        end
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

local thinTol = 0.001

local function straight(a, m, b)
    if math.abs(m[4] - a[4]) > 1e-4 or math.abs(b[4] - a[4]) > 1e-4 then return false end
    local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local l2         = dx * dx + dy * dy + dz * dz
    if l2 < 1e-12 then return false end
    local t = ((m[1] - a[1]) * dx + (m[2] - a[2]) * dy + (m[3] - a[3]) * dz) / l2
    if t <= 0 or t >= 1 then return false end
    local x, y, z = a[1] + dx * t - m[1], a[2] + dy * t - m[2], a[3] + dz * t - m[3]
    return x * x + y * y + z * z <= thinTol * thinTol
end

local function thin(nodes)
    local n = #nodes
    if n < 5 then return nodes end
    local bend = {}
    for i = 2, n - 1 do bend[i] = not straight(nodes[i - 1], nodes[i], nodes[i + 1]) end
    local a, z = nodes[1], nodes[n]
    if math.abs(a[1] - z[1]) + math.abs(a[2] - z[2]) + math.abs(a[3] - z[3]) < 0.01 then bend[1], bend[n] = true, true end
    local out, from = {nodes[1]}, 1
    for i = 2, n - 1 do
        local keep = bend[i] or bend[i - 1] or bend[i + 1] or bend[i - 2] or bend[i + 2]
        if not keep then
            for k = from + 1, i do
                if not straight(nodes[from], nodes[k], nodes[i + 1]) then
                    keep = true
                    break
                end
            end
        end
        if keep then
            out[#out + 1] = nodes[i]
            from          = i
        end
    end
    out[#out + 1] = nodes[n]
    if #out == 2 then table.insert(out, 2, nodes[math.ceil(n / 2)]) end
    return out
end

local function dpKeep(list, a, b, keep)
    local best, bi = -1.0, nil
    local A, B     = list[a].pos, list[b].pos
    local ab       = B - A
    local l2       = ab:dot(ab)
    for k = a + 1, b - 1 do
        local q = list[k].pos
        local t = (l2 > 1e-12) and math.max(0.0, math.min(1.0, (q - A):dot(ab) / l2)) or 0.0
        local d = (A + ab * t - q):length()
        if d > best then best, bi = d, k end
    end
    if bi and best > cornerTol then
        keep[bi] = true
        dpKeep(list, a, bi, keep)
        dpKeep(list, bi, b, keep)
    end
end

local function bentAt(E, side, f, off)
    local a, m, b = RL.point(E, side, f - bendStep, off), RL.point(E, side, f, off), RL.point(E, side, f + bendStep, off)
    local u, v    = C.flat(m - a), C.flat(b - m)
    if u:length() < 1e-6 or v:length() < 1e-6 then return false end
    return u:normalized():dot(v:normalized()) < bendCos
end

local function twin(q)
    return {pos = vec3(q.pos), width = q.width, l = q.l}
end

local function seamed(out, fixed, middle)
    local n    = #out
    local a, z = out[1], out[n]
    if z.l and not a.l then
        out[1], fixed[1] = twin(z), true
    elseif a.l and z.l and a.l[2] ~= z.l[2] and out[2].l and out[2].l[2] == a.l[2] then
        local m         = middle(a, out[2])
        local list, set = {m}, {true}
        for i = 2, n do list[i], set[i] = out[i], fixed[i] end
        list[n + 1], set[n + 1] = a, true
        list[n + 2], set[n + 2] = twin(m), true
        return list, set
    else
        out[n], fixed[n] = twin(a), fixed[1]
    end
    return out, fixed
end

local function turned(out, fixed)
    local n, best, far = #out, 1, 0.0
    for i = 1, n - 1 do
        local l = C.flat(out[i + 1].pos - out[i].pos):length()
        if l > far and (fixed[i] or i == 1 or not fixed[i + 1]) then best, far = i, l end
    end
    if best == 1 then return out, fixed end
    local list, set = {}, {}
    for k = 0, n - 1 do
        local i = (best - 1 + k) % (n - 1) + 1
        list[k + 1] = (k == n - 1) and twin(out[i]) or out[i]
        set[k + 1] = fixed[i]
    end
    return list, set
end

local function miters(out, fixed, es, w)
    if #out > 3 and C.flat(out[1].pos - out[#out].pos):length() < 1e-3 then out, fixed = turned(out, fixed) end
    local n = #out
    local function dir(i)
        local d = C.flat(out[i + 1].pos - out[i].pos)
        return (d:length() > 1e-6) and d:normalized() or nil
    end
    local function turnAt(i)
        local a, b = dir(i - 1), dir(i)
        return a and b and math.atan2(a.x * b.y - a.y * b.x, a:dot(b)) or 0.0
    end
    local function curve(i, j)
        while i > 1 and not (fixed[i] and out[i].l) do i = i - 1 end
        while j < n and not (fixed[j] and out[j].l) do j = j + 1 end
        local a, b = out[i].l, out[j].l
        return a ~= nil and b ~= nil and a[2] == b[2]
    end
    local function onRoad(X, a, b)
        local tip = RL.tipOf(X, a.x, a.y, b.x, b.y, w / 2.0)
        for _, e in ipairs(es) do
            if RL.inside(e.E, X, w / 2.0) > miterIn or RL.inside(e.E, tip) > miterIn then return true end
        end
        return false
    end
    local list, set = {}, {}
    local function add(q, f)
        list[#list + 1] = q
        if f then set[#list] = true end
    end
    local function met(i)
        local j = i
        while j < n and not fixed[j] do j = j + 1 end
        local a, b = out[i - 1], out[j]
        return a.l and b.l and a.l[2] ~= b.l[2] and C.flat(b.pos - a.pos):length() < 2.0 * w and j or nil
    end
    local i = 1
    while i <= n do
        i       = (i > 1 and i < n and not fixed[i] and fixed[i - 1]) and met(i) or i
        local t = (i > 1 and i < n and not fixed[i]) and turnAt(i) or 0.0
        local X = nil
        if math.abs(t) > miterStep then
            local j, sum = i, t
            while j + 1 < n and not fixed[j + 1] and C.flat(out[j + 1].pos - out[j].pos):length() < miterGap do
                local more = turnAt(j + 1)
                if more * t <= 0.0 or math.abs(more) < miterStep then break end
                j, sum = j + 1, sum + more
            end
            if math.abs(sum) > miterMin and math.abs(sum) < miterMax and not curve(i, j) then
                local a, b = dir(i - 1), dir(j)
                local c    = C.flat(out[j].pos - out[i].pos)
                local den  = a.x * b.y - a.y * b.x
                local s    = (c.x * b.y - c.y * b.x) / den
                if s >= -1e-6 and s < miterFar then
                    X   = out[i].pos + a * s
                    X.z = (out[i].pos.z + out[j].pos.z) / 2.0
                    if onRoad(X, a, b) then
                        X = nil
                    else
                        add({pos = X, width = out[i].width, s = true}, true)
                        i = j + 1
                    end
                end
            end
        end
        if not X then
            add(out[i], fixed[i])
            i = i + 1
        end
    end
    return list, set
end

local function linkPiece(pts, w, gap, cands, sharp, loop)
    local box = boxOf(pts)
    local es  = {}
    for _, R in ipairs(cands) do
        if R.id and R.pid and boxMeet(info(R).box, box, w + gap + reachPad) then
            local r = {id = R.id, pid = R.pid}
            local E = RL.edges(r)
            if E then es[#es + 1] = {r = r, E = E} end
        end
    end
    if #es == 0 then return nil end
    local off  = gap + w / 2.0
    local tags = {}
    for i, p in ipairs(pts) do
        if i % linkPause == 0 then pause() end
        local last = tags[i - 1]
        if last then
            local f, d, dz = RL.near(es[last.k].E, last.side, p, off, math.floor(last.f) - linkWin, math.floor(last.f) + linkWin)
            if f and d < linkTol and math.abs(dz) < linkZ then tags[i] = {k = last.k, side = last.side, f = f} end
        end
        for k, e in ipairs(es) do
            if tags[i] then break end
            for _, side in ipairs({1, 3}) do
                local f, d, dz = RL.near(e.E, side, p, off)
                if f and d < linkTol and math.abs(dz) < linkZ then
                    tags[i] = {k = k, side = side, f = f}
                    break
                end
            end
        end
    end
    local spans, i = {}, 1
    while i <= #pts do
        local t = tags[i]
        if t then
            local j, dir = i, nil
            while tags[j + 1] and tags[j + 1].k == t.k and tags[j + 1].side == t.side do
                local step = tags[j + 1].f - tags[j].f
                local sg   = (step > 0) and 1 or -1
                if dir and sg ~= dir then break end
                dir, j = sg, j + 1
            end
            if j - i + 1 >= linkRun then spans[#spans + 1] = {a = i, b = j} end
            i = j + 1
        else
            i = i + 1
        end
    end
    if #spans == 0 then return nil end
    local lastOf, legs = {}, 0
    for _, sp in ipairs(spans) do
        local ta, tb = tags[sp.a], tags[sp.b]
        local key    = ta.k .. "|" .. ta.side
        local was    = lastOf[key]
        local f0     = was and tags[was.b].f
        if was and RL.leads(es[ta.k].E, ta.side, f0, ta.f, off, off, pts[was.b], pts[sp.a]) then
            sp.leg = was.leg
        else
            legs   = legs + 1
            sp.leg = legs
        end
        ta.leg, tb.leg = sp.leg, sp.leg
        lastOf[key]    = sp
    end
    local s1, s2 = spans[1], spans[#spans]
    local t1, t2 = tags[s1.a], tags[s2.b]
    if loop and s1.leg ~= s2.leg and t1.k == t2.k and t1.side == t2.side and RL.leads(es[t1.k].E, t1.side, t2.f, t1.f, off, off, pts[s2.b], pts[s1.a]) then
        local from = s2.leg
        for _, sp in ipairs(spans) do
            if sp.leg == from then sp.leg, tags[sp.a].leg, tags[sp.b].leg = s1.leg, s1.leg, s1.leg end
        end
    end
    local slots, slotOf = {}, {}
    local function slot(t)
        local key = t.k .. "|" .. t.side .. "|" .. t.leg
        if not slotOf[key] then
            slots[#slots + 1] = {id = es[t.k].r.id, pid = es[t.k].r.pid, side = t.side}
            slotOf[key]       = #slots
        end
        return slotOf[key]
    end
    local out, fixed = {}, {}
    local function linked(t, f)
        local E = es[t.k].E
        out[#out + 1] = {pos = RL.point(E, t.side, f, off), width = w, l = {f, slot(t), gap}}
        fixed[#out] = true
    end
    local function fits(sp, nx)
        local ta, tb = tags[sp.b], tags[nx.a]
        if ta.k == tb.k and ta.side == tb.side and sp.leg == nx.leg then return false end
        local pa, nb                  = tags[sp.b - 1], tags[nx.a + 1]
        local wayA                    = (ta.f ~= pa.f) and ((ta.f > pa.f) and 1 or -1) or nil
        local wayB                    = (nb.f ~= tb.f) and ((nb.f > tb.f) and 1 or -1) or nil
        local arc, _, _, _, _, p1, p2 = RL.corner(es[ta.k].E, ta.side, ta.f, off, es[tb.k].E, tb.side, tb.f, off, fineGap, nil, nil, wayA, wayB)
        if not arc then return false end
        local tol  = (ta.k ~= tb.k and C.flat(p2 - p1):length() <= cornerSpan * (w + gap)) and cornerWide or cornerFit
        local line = {p1}
        for _, q in ipairs(arc) do line[#line + 1] = q.p end
        line[#line + 1] = p2
        for i = sp.b + 1, nx.a - 1 do
            local best = math.huge
            for j = 1, #line - 1 do
                local a, b = line[j], line[j + 1]
                local ab   = C.flat(b - a)
                local l2   = ab:dot(ab)
                local t    = (l2 > 1e-12) and math.max(0.0, math.min(1.0, C.flat(pts[i] - a):dot(ab) / l2)) or 0.0
                best       = math.min(best, C.flat(pts[i] - (a + (b - a) * t)):length())
            end
            if best > tol then return false end
        end
        return true
    end
    local s, k = 1, 1
    while k <= #pts do
        local sp = spans[s]
        if sp and k == sp.a then
            local ta, tb = tags[sp.a], tags[sp.b]
            local E      = es[ta.k].E
            linked(ta, ta.f)
            local lo, hi = math.min(ta.f, tb.f), math.max(ta.f, tb.f)
            local inner  = {}
            for _, nf in ipairs(E.nodeF) do
                if nf > lo + 1e-3 and nf < hi - 1e-3 and bentAt(E, ta.side, nf, off) then inner[#inner + 1] = nf end
            end
            if #inner == 0 and sp.a == 1 and sp.b == #pts then inner[1] = (ta.f + tb.f) / 2.0 end
            table.sort(inner, function(x, y) if tb.f >= ta.f then return x < y end return x > y end)
            for _, nf in ipairs(inner) do linked(ta, nf) end
            linked(tb, tb.f)
            k, s     = sp.b + 1, s + 1
            local nx = spans[s]
            if nx and nx.a > sp.b and fits(sp, nx) then k = nx.a end
        else
            out[#out + 1] = {pos = vec3(pts[k]), width = w}
            k             = k + 1
        end
    end
    if loop then out, fixed = seamed(out, fixed, function(a, b)
        local t = tags[s1.a]
        local f = (a.l[1] + b.l[1]) / 2.0
        return {pos = RL.point(es[t.k].E, t.side, f, off), width = w, l = {f, a.l[2], gap}}
    end) end
    if sharp then out, fixed = miters(out, fixed, es, w) end
    local keep, a = {}, 1
    for i2 = 1, #out do
        if fixed[i2] or i2 == 1 or i2 == #out then
            keep[i2] = true
            if i2 > a + 1 then dpKeep(out, a, i2, keep) end
            a = i2
        end
    end
    local final = {}
    for i2, n in ipairs(out) do
        if keep[i2] then
            local last = final[#final]
            if last and not n.s and not last.s and (n.l or last.l) and not (n.l and last.l and n.l[2] ~= last.l[2]) and (n.pos - last.pos):length() < linkGap then
                if i2 < #out and (not n.l or last.l) then n = nil elseif #final > 1 and not last.l then final[#final] = nil end
            end
            if n then final[#final + 1] = n end
        end
    end
    local has = {}
    for _, r in ipairs(slots) do has[r.id] = true end
    for _, e in ipairs(es) do
        for i2 = 2, has[e.r.id] and 1 or #final do
            local p, q = final[i2 - 1], final[i2]
            if p.l and q.l and p.l[2] ~= q.l[2] and RL.inside(e.E, (p.pos + q.pos) / 2.0, 2.0 * w) > 0.0 then
                slots[#slots + 1] = {id = e.r.id, pid = e.r.pid, side = 1}
                break
            end
        end
    end
    return final, slots
end

local function unitOf(d)
    local nodes, dyn = {}, {}
    for _, n in ipairs(d.nodes) do
        if n.l then
            nodes[#nodes + 1] = {n.pos.x, n.pos.y, n.pos.z, n.width, 0.0, 0.0, 0.0, 1.0, n.s and 1 or 0, n.l[1], n.l[2], n.l[3]}
        else
            nodes[#nodes + 1] = {n.pos.x, n.pos.y, n.pos.z, n.width, 0.0, 0.0, 0.0, 1.0, n.s and 1 or nil}
        end
    end
    if not d.link then nodes = thin(nodes) end
    for name, value in pairs(d.dyn) do
        if value ~= "" then dyn[name] = value end
    end
    return nodes, dyn
end

local function sameUnit(d, u, skip)
    if not u or (u.fields and u.fields.overObjects) ~= (d.over and "1" or "0") then return false end
    local nodes, dyn = unitOf(d)
    if #nodes ~= #u.nodes then return false end
    for i, n in ipairs(nodes) do
        local m = u.nodes[i]
        for k = 1, 12 do
            local a, b = n[k], m[k]
            if (a == nil) ~= (b == nil) or (a and math.abs(a - b) > 1e-9) then return false end
        end
    end
    for k, v in pairs(dyn) do if k ~= skip and u.dyn[k] ~= v then return false end end
    for k in pairs(u.dyn) do if k ~= skip and dyn[k] == nil then return false end end
    local L, R = d.link or {}, u.link and u.link.roads or {}
    if (d.link == nil) ~= (u.link == nil) or #L ~= #R then return false end
    for i, r in ipairs(L) do
        if r.pid ~= R[i].pid or r.side ~= R[i].side then return false end
    end
    return true
end

local function spawn(d)
    if d.unit then
        Store.restore(d.id, d.unit)
        d.unit = nil
        return
    end
    local nodes, dyn = unitOf(d)
    local link       = nil
    if d.link then
        link = {roads = {}}
        for i, r in ipairs(d.link) do link.roads[i] = {id = r.id, pid = r.pid, side = r.side} end
    end
    d.id  = Store.putLine({nodes = nodes, dyn = dyn, pid = d.uid, cls = "DecalRoad", fields = {material = marker, overObjects = d.over and "1" or "0"}, link = link}, d.id)
    d.uid = Store.find(d.id):getOrCreatePersistentID()
end

local function unspawn(d)
    if Store.isGhost(d.id) then
        d.unit = Store.take(d.id)
    elseif d.id > 0 and scenetree.findObjectById(d.id) then
        editor.deleteRoad(d.id)
    end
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
        C.wrote()
        if scenetree.findObjectById(m.id) then editor.setDynamicFieldValue(m.id, data.field, m[to] or "", 0) end
    end
    for _, g in ipairs(data.sigs or {}) do
        if Store.isGhost(g.id) then Store.setDyn(g.id, data.sig, g[to]) end
    end
end

local hashMemo = {map = {}, n = 0, most = 2000}

local function deckObjs()
    local out = {}
    for _, d in ipairs(T.decks()) do
        if d.pid then out[d.pid] = d.obj end
    end
    return out
end

local function shapeOf(objs, pids, rows, decks)
    local list = {}
    for _, pid in ipairs(pids) do list[#list + 1] = pid end
    table.sort(list)
    local parts = {}
    for _, pid in ipairs(list) do
        local obj = objs[pid] or (decks and decks[pid])
        if not obj then return nil, list end
        local row = rows and rows[pid]
        if not row then
            local n = {pid}
            for i = 0, obj:getNodeCount() - 1 do
                local q = obj:getNodePosition(i)
                n[#n + 1] = string.format("%.2f,%.2f,%.2f", q.x, q.y, obj:getNodeWidth(i))
            end
            row = table.concat(n, ";")
            if rows then rows[pid] = row end
        end
        parts[#parts + 1] = row
    end
    local text = table.concat(parts, "|")
    local h    = hashMemo.map[text]
    if not h then
        if hashMemo.n >= hashMemo.most then hashMemo.map, hashMemo.n = {}, 0 end
        h = hashStringSHA256(text):sub(1, 16)
        hashMemo.map[text], hashMemo.n = h, hashMemo.n + 1
    end
    return h, list
end

local function drivable()
    local objs = {}
    for _, obj in ipairs(C.roads("DecalRoad")) do
        if C.objField(obj, "material") ~= marker then
            local pid = C.objField(obj, "persistentId")
            if pid then objs[pid] = obj end
        end
    end
    return objs
end

local function usedPids(u, f)
    local out = {}
    if u.link then
        for _, n in ipairs(u.nodes) do
            local r = n[10] and u.link.roads[n[11]]
            if r then out[r.pid] = true end
        end
        return out
    end
    local key = u.dyn[f.from]
    local pid = C.keyRoad(key)
    if pid then out[pid] = true end
    return out
end

local function changed(f)
    if not f.sig then return {} end
    local objs, out, seen, has, todo, rows = nil, {}, {}, {}, {}, {}
    local decks                            = nil
    for _, id in ipairs(Store.lines("DecalRoad")) do
        local u = Store.unit(id)
        for pid in pairs(usedPids(u, f)) do has[pid] = true end
        local v       = u.dyn[f.sig]
        local h, pids = nil, nil
        if type(v) == "string" then h, pids = v:match("^(%x+)|(.+)$") end
        if h and type(u.dyn[f.from]) == "string" then todo[#todo + 1] = {h = h, pids = pids} end
    end
    for _, t in ipairs(todo) do
        local list = {}
        for pid in t.pids:gmatch("[^,]+") do list[#list + 1] = pid end
        if not objs then
            T.refresh()
            objs, decks = drivable(), deckObjs()
        end
        if shapeOf(objs, list, rows, decks) ~= t.h then
            for _, pid in ipairs(list) do
                local obj = objs[pid]
                if obj and has[pid] and not seen[pid] then
                    seen[pid]     = true
                    out[#out + 1] = obj:getID()
                end
            end
        end
    end
    table.sort(out)
    return out
end

local function orphans(f)
    local objs, out = nil, {}
    for _, id in ipairs(Store.lines("DecalRoad")) do
        local u = Store.unit(id)
        if u.link and type(u.dyn[f.from]) == "string" then
            objs = objs or drivable()
            if not next(objs) then return {} end
            local any = false
            for _, r in ipairs(u.link.roads) do any = any or objs[r.pid] ~= nil end
            local pid = C.keyRoad(u.dyn[f.from])
            if not any and not (pid and objs[pid]) then out[#out + 1] = id end
        end
    end
    return out
end

local function cutRuns(u, sel, cnt, loop)
    local tied, gone = {}, {}
    for i = 1, cnt do
        local nd = u.nodes[i]
        local r  = nd[10] and u.link.roads[nd[11]]
        if r then tied[i] = sel[r.pid] == true end
    end
    local function near(i, step)
        for s = 1, cnt - 1 do
            local j = i + s * step
            if loop then j = (j - 1) % cnt + 1 elseif j < 1 or j > cnt then return nil end
            if tied[j] ~= nil then return tied[j] end
        end
        return nil
    end
    local any, all = false, true
    for i = 1, cnt do
        if tied[i] ~= nil then
            gone[i] = tied[i]
        else
            local a, b = near(i, -1), near(i, 1)
            gone[i]    = (a ~= nil or b ~= nil) and a ~= false and b ~= false
        end
        any, all = any or gone[i], all and gone[i]
    end
    if not any then return nil end
    if all then return {} end
    local start = 1
    if loop then
        for i = 1, cnt do
            if gone[i] then start = i % cnt + 1 break end
        end
    end
    local runs, cur = {}, nil
    for s = 0, cnt - 1 do
        local i = (start - 1 + s) % cnt + 1
        if gone[i] then
            if cur and #cur >= 2 then runs[#runs + 1] = cur end
            cur = nil
        else
            cur = cur or {}
            cur[#cur + 1] = i
        end
    end
    if cur and #cur >= 2 then runs[#runs + 1] = cur end
    return runs
end

local function cut(ids, sel, f)
    local n, top = 0, {}
    for _, lid in ipairs(Store.lines("DecalRoad")) do
        local key     = Store.unit(lid).dyn[f.from]
        local side, k = nil, nil
        if type(key) == "string" then side, k = key:match("^(.+|[lr])|(%d+)$") end
        if side then top[side] = math.max(top[side] or 0, tonumber(k)) end
    end
    for _, id in ipairs(ids) do
        local u = Store.isGhost(id) and Store.unit(id)
        if u and not u.link then
            C.deleteWithUndo(id)
            n = n + 1
        elseif u then
            local g    = Store.find(id)
            local N    = #u.nodes
            local a, z = g:getNodePosition(0), g:getNodePosition(N - 1)
            local loop = N >= 3 and C.flat(a - z):length() < 1e-3
            local cnt  = loop and N - 1 or N
            local runs = cutRuns(u, sel, cnt, loop)
            if runs then
                n                = n + 1
                local dp, _, src = g:dense()
                local at         = {}
                for k, i in ipairs(src) do
                    if i and not at[i] then at[i] = k end
                end
                if loop then at[N] = #dp end
                local made = {}
                for r, run in ipairs(runs) do
                    local pts = {}
                    for q = 1, #run - 1 do
                        local i, j = run[q], run[q + 1]
                        local hi   = (loop and j < i) and at[N] or at[j]
                        for k = at[i], hi do
                            if q == 1 or k > at[i] then pts[#pts + 1] = dp[k] end
                        end
                    end
                    local slots, map, nodes = {}, {}, {}
                    for q, i in ipairs(run) do
                        local nd = {}
                        for k, v in pairs(u.nodes[i]) do nd[k] = v end
                        if nd[10] then
                            if not map[nd[11]] then
                                local rr          = u.link.roads[nd[11]]
                                slots[#slots + 1] = {id = rr.id, pid = rr.pid, side = rr.side}
                                map[nd[11]]       = #slots
                            end
                            nd[11] = map[nd[11]]
                        end
                        nodes[q] = nd
                    end
                    local dyn = {}
                    for k, v in pairs(u.dyn) do dyn[k] = v end
                    if r > 1 then
                        local side = u.dyn[f.from]:match("^(.+|[lr])|%d+$")
                        top[side]  = (top[side] or 0) + 1
                        dyn[f.from] = side .. "|" .. top[side]
                    end
                    local fields = {}
                    for k, v in pairs(u.fields or {}) do fields[k] = v end
                    if slots[1] then made[#made + 1] = {pts = pts, dyn = dyn, nodes = {{width = u.nodes[1][4]}}, unit = {nodes = nodes, dyn = dyn, cls = u.cls, fields = fields, link = {roads = slots}}} end
                end
                carry({{pts = dp, dyn = u.dyn}}, made, f)
                C.deleteWithUndo(id)
                for _, m in ipairs(made) do
                    for k, v in pairs(m.dyn) do if v == "" then m.dyn[k] = nil end end
                    local nid = Store.putLine(m.unit)
                    editor.history:commitAction("MageWalkCut", {id = nid, u = Store.unit(nid)}, function(d) Store.take(d.id) end, function(d) Store.restore(d.id, d.u) end, true)
                end
            end
        end
    end
    return n
end

local deckReach = 3.0

local function deckRoads(roads)
    local out = {}
    for _, d in ipairs(T.decks()) do
        local n    = #d.pts
        local ends = {}
        for k, tip in ipairs({d.pts[1], d.pts[n]}) do
            local core = d.pts[(k == 1) and d.lo or d.hi]
            local lead = C.flat(tip - core)
            local best = deckReach
            for _, h in ipairs(T.at(core.x, core.y)) do
                if h.id ~= d.obj:getID() and h.drive and math.abs(h.drive - core.z) < deckTol then ends[k] = {p = core, L = h} end
            end
            for _, L in ipairs(roads) do
                if not L.closed and not L.fake then
                    for _, i in ipairs({1, #L.pts}) do
                        local q    = L.pts[i]
                        local p    = core + (tip - core) * math.max(0.0, math.min(1.0, C.flat(q - core):dot(lead) / math.max(1e-9, lead:dot(lead))))
                        local dist = C.flat(q - p):length()
                        if dist < best and math.abs(q.z - p.z) < deckTol then best, ends[k] = dist, {p = q, hw = L.hw[i], o = L.o, L = L} end
                    end
                end
            end
        end
        local a, b = ends[1], ends[2]
        local mid  = (d.pts[math.floor((n + 1) / 2)] + d.pts[math.floor(n / 2) + 1]) / 2.0
        local used = false
        for _, L in ipairs(roads) do
            if not L.fake and not used and boxNear(info(L).box, mid, onTol) then
                local dist, at = nearest(L, mid)
                used           = at ~= nil and dist < L.hw[at.i] + (L.hw[at.i + 1] - L.hw[at.i]) * at.t
            end
        end
        if a and b and a.L ~= b.L and not used and d.pid and (a.o or b.o) and (not (a.o and b.o) or sameOpts(a, b)) then
            local hw       = math.min(a.hw or b.hw, b.hw or a.hw)
            local pts, hws = {}, {}
            if C.flat(a.p - d.pts[d.lo]):length() > 0.05 then pts[1], hws[1] = vec3(a.p), hw end
            for i = d.lo, d.hi do pts[#pts + 1], hws[#hws + 1] = vec3(d.pts[i]), hw end
            if C.flat(b.p - d.pts[d.hi]):length() > 0.05 then pts[#pts + 1], hws[#hws + 1] = vec3(b.p), hw end
            local L = info({pts = pts, hw = hws, closed = false, pid = d.pid, over = false, fake = true, o = a.o or b.o})
            if L.len >= tinyLen then out[#out + 1] = L end
        end
    end
    return out
end

local function make(ids, o, f)
    RL.tick()
    local sel = roadsOf(ids)
    if #sel == 0 then return nil end
    for _, L in ipairs(sel) do
        local mark = (not o) and markOf(scenetree.findObjectById(L.id), f.along)
        L.o        = o or (mark and mark.o) or nil
    end
    local objs, all, byHand, taken = scan(f)
    if not o then
        for _, L in ipairs(sel) do
            if not L.o then
                local walk = nil
                for _, d in ipairs(all) do
                    for _, pid in ipairs(d.tied) do if pid == L.pid then walk = walk or d end end
                    if d.pid == L.pid then walk = walk or d end
                end
                L.o = walk and optsOf(L, walk, f.props) or defaults
            end
        end
        o = {width = defaults.width, gap = defaults.gap}
        for _, L in ipairs(sel) do o.width, o.gap = math.max(o.width, L.o.width), math.max(math.abs(o.gap), math.abs(L.o.gap)) end
    end
    local more, mine = context(sel, objs, all, o, f)
    local roads      = {}
    for _, L in ipairs(sel) do roads[#roads + 1] = L end
    for _, L in ipairs(more) do roads[#roads + 1] = L end
    local old, byKey, oldSide = {}, {}, {}
    for _, d in ipairs(all) do
        local hit, all2 = false, #d.tied > 0
        for _, pid in ipairs(d.tied) do
            hit  = hit or mine[pid] == true
            all2 = all2 and (mine[pid] == true or objs[pid] == nil)
        end
        local lost = hit and all2
        if mine[d.pid] or lost then
            old[#old + 1] = d
            byKey[d.key]  = d
            local k       = sideKey(d.key)
            oldSide[k]    = oldSide[k] or {}
            table.insert(oldSide[k], d)
        end
    end
    local new, chosen = {}, {}
    for _, L in ipairs(sel) do chosen[L.pid] = true end
    local ramps = false
    for _, d in ipairs(old) do
        ramps = ramps or (d.dyn[f.drops] or "") ~= "" or (f.fixes ~= nil and (d.dyn[f.fixes] or "") ~= "")
    end
    local decks = deckObjs()
    for _, L in ipairs(deckRoads(roads)) do roads[#roads + 1] = L end
    local pieces, joined = plan(roads, o, handsOf(byHand))
    for _, pc in ipairs(pieces) do
        pause()
        local L = joined[pc.road]
        if not L.fake then
        local ow      = L.o or o
        local key, kk = keyOf(L.pid, pc.side, pc.k), pc.k
        while taken[key] do
            kk  = kk + keyStep
            key = keyOf(L.pid, pc.side, kk)
        end
        local mid        = pc.pts[math.max(1, math.ceil(#pc.pts / 2))]
        local near, dist = nearestPiece(old, mid)
        local here       = near ~= nil and dist < ow.width
        local like       = here and near or nearestPiece(oldSide[sideKey(key)] or {}, mid) or byKey[key]
        local had        = true
        local d          = {key = key, over = like and like.over or L.over, nodes = {}, pts = pc.pts, loop = pc.loop, dyn = {[f.from] = key}}
        for _, p in ipairs(pc.pts) do d.nodes[#d.nodes + 1] = {pos = p, width = ow.width, from = p} end
        if pc.loop then d.nodes[#d.nodes].pos = vec3(d.nodes[1].pos) end
        for _, name in ipairs(f.tags) do
            if like and name ~= f.drops and name ~= f.fixes then d.dyn[name] = like.dyn[name] end
        end
        local ov = f.over and d.dyn[f.over] or ""
        if pc.deck and f.over and ov == "on" and like and not (T.onDeck(like.pts[math.max(1, math.floor(#like.pts * 0.1 + 0.5))], true) and T.onDeck(like.pts[math.max(1, math.floor(#like.pts * 0.9 + 0.5))], true)) then ov = "" end
        if pc.deck and ov ~= "on" then had = false end
        if had and pc.deck then
            for _, n in ipairs(d.nodes) do onDeck(n) end
        end
        taken[key] = true
        if not pc.deck and ov == "" then
            local nodes, slots = linkPiece(pc.pts, ow.width, ow.gap or 0.0, roads, ow.bend == "sharp", pc.loop)
            if nodes and #nodes >= 2 then
                for i = 2, (ow.bend == "sharp") and #nodes or 1 do
                    local p, n = nodes[i - 1], nodes[i]
                    if p.l and n.l and p.l[2] ~= n.l[2] then p.s, n.s = true, true end
                end
                if pc.loop then
                    local s                     = nodes[1].s or nodes[#nodes].s
                    nodes[1].s, nodes[#nodes].s = s, s
                end
                d.nodes, d.link = nodes, slots
                local link      = {roads = {}}
                for i, r in ipairs(slots) do link.roads[i] = {id = r.id, pid = r.pid, side = r.side} end
                if ramps then d.pts = Store.denseOf({nodes = (unitOf(d)), link = link}) or d.pts end
            end
        end
        if f.sig then
            local pids, has, at = {}, {}, {}
            for _, R in ipairs(L.parts) do pids[#pids + 1], has[R.pid] = R.pid, true end
            for i, n in ipairs(d.nodes) do at[i] = n.pos end
            local box = boxOf(at)
            for _, R in ipairs(roads) do
                if not has[R.pid] and boxMeet(info(R).box, box, ow.width + math.abs(ow.gap) + reachPad) then pids[#pids + 1], has[R.pid] = R.pid, true end
            end
            local h, list = shapeOf(objs, pids, nil, decks)
            d.dyn[f.sig] = h and (h .. "|" .. table.concat(list, ",")) or nil
        end
        for _, R in ipairs(L.parts) do d.mine = d.mine or chosen[R.pid] end
        for _, r in ipairs(d.link or {}) do d.mine = d.mine or chosen[r.pid] end
        local was      = P.parse(like and like.dyn[f.props])
        d.dyn[f.props] = P.encode({road = (pc.side == 1) and "right" or "left", flip = was.flip, cross = ow.cross, park = ow.park, width = ow.width, gap = ow.gap, ends = ow.ends, bend = ow.bend})
        if had then new[#new + 1] = d end
        end
    end
    keepWidths(old, new, f)
    carry(old, new, f)
    local marks = {}
    for _, L in ipairs(f.along and roads or {}) do
        local ow  = L.o or o
        local obj = L.id and scenetree.findObjectById(L.id)
        local now = C.encode({lead = L.lead or L.pid, width = C.roundTo(ow.width, 1000), gap = C.roundTo(ow.gap, 1000), cross = ow.cross or nil, park = ow.park or nil, ends = ow.ends, bend = ow.bend})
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
    local same, kept = {}, {}
    for _, d in ipairs(old) do
        if Store.isGhost(d.id) then same[d.key] = d end
    end
    local fresh, gone, sigs = {}, {}, {}
    for _, d in ipairs(new) do
        local o = same[d.key]
        local u = o and Store.unit(o.id)
        if o and sameUnit(d, u, f.sig) then
            d.id, kept[o] = o.id, true
            same[d.key]   = nil
            if f.sig and u.dyn[f.sig] ~= d.dyn[f.sig] then sigs[#sigs + 1] = {id = o.id, old = u.dyn[f.sig], new = d.dyn[f.sig]} end
        else
            fresh[#fresh + 1] = d
        end
    end
    for _, d in ipairs(old) do
        if not kept[d] then gone[#gone + 1] = d end
    end
    if #fresh > 0 or #gone > 0 or #marks > 0 or #sigs > 0 then
        local data = {old = gone, new = fresh, marks = marks, field = f.along, sigs = sigs, sig = f.sig}
        swap(data, "old", "new")
        editor.history:commitAction("MageWalksAlong", data, function(d) swap(d, "new", "old") end, function(d) swap(d, "old", "new") end, true)
        P.reset()
    end
    local out, ids = {}, {}
    for _, d in ipairs(new) do
        if picked[d] then out[#out + 1] = d.id end
        ids[#ids + 1] = d.id
    end
    M.lastAll   = ids
    M.lastMoved = #fresh + #gone
    M.lastFresh = {}
    for i, d in ipairs(fresh) do M.lastFresh[i] = d.id end
    return out, #sel, #more
end

local function start(ids, o, f)
    M.lastAll, M.lastFresh, M.lastMoved = nil, nil, 0
    job                                 = C.jobStart(make, ids, o, f)
end

local function step(budget)
    local fin, ok, made, roads, more = C.jobStep(job, budget)
    if not fin then return false end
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

M.draw = function(pts, width, dyn, over)
    local d = {nodes = {}, dyn = dyn, over = over}
    for _, p in ipairs(pts) do d.nodes[#d.nodes + 1] = {pos = vec3(p.x, p.y, p.z), width = width} end
    C.transaction("MageWalkDraw", function() editor.history:commitAction("MageWalkDraw", d, unspawn, spawn) end)
    return d.id
end
M.changed  = changed
M.orphans  = orphans
M.cut      = cut
M.centre   = centre
M.defaults = defaults
M.limits   = limits
M.plan     = plan
M.make     = run
M.start    = start
M.step     = step
M.progress = progress
M.abort    = abort
M.budget   = 0.25
M.thin     = thin
return M
