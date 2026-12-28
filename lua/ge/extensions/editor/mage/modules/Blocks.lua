-- =============================================================================
-- MaGE - drawing building blocks in the world
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local snapTol   = 0.75
local cornerTol = 0.3
local wallFar   = 0.02
local cornerFar = 0.015
local step      = 0.1
local least     = 1.0
local pxFloor   = 24
local maxFloors = 40
local below     = 2.0
local thin      = 0.05
local cutStep   = 0.25
local endSnap   = 0.3
local turnLeast = 0.2
local hardLeast = 2

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function snap(v)
    return C.roundTo(v / step, 1) * step
end

local function area(poly)
    local a = 0.0
    for i = 1, #poly do
        local p, q = poly[i], poly[i % #poly + 1]
        a          = a + p.x * q.y - q.x * p.y
    end
    return a
end

local function tols(far)
    return math.max(snapTol, far * wallFar), math.max(cornerTol, far * cornerFar)
end

local function onEdge(u, len, tol)
    if u < tol then return 0.0, true end
    if len - u < tol then return len, true end
    if math.abs(u - len / 2.0) < tol then return len / 2.0, false, true end
    return math.max(0.0, math.min(len, snap(u))), false
end

-- =============================================================================
-- WALLS
-- =============================================================================

local function faceOf(i, count)
    local n = count / 2
    if i < n then return "right" end
    if i == n then return "end" end
    if i < count then return "left" end
    return "start"
end

local function nearWall(list, p, tol)
    local best, bestD = nil, tol
    for _, blk in ipairs(list) do
        if p.z > blk.lo - below and p.z < blk.hi and not C.inPoly(blk.poly, p) then
            local out = (area(blk.poly) >= 0.0) and 1.0 or -1.0
            for i = 1, #blk.poly do
                local a, b = blk.poly[i], blk.poly[i % #blk.poly + 1]
                local d    = vec3(b.x - a.x, b.y - a.y, 0)
                local len  = d:length()
                if len > 1e-6 then
                    d       = d / len
                    local u = math.max(0.0, math.min(len, (p.x - a.x) * d.x + (p.y - a.y) * d.y))
                    local g = math.sqrt((a.x + d.x * u - p.x) ^ 2 + (a.y + d.y * u - p.y) ^ 2)
                    if g < bestD then
                        best, bestD = {blk = blk, a = vec3(a.x, a.y, p.z), d = d, n = vec3(d.y, -d.x, 0) * out, len = len, u = u, face = faceOf(i, #blk.poly), k = i}, g
                    end
                end
            end
        end
    end
    return best
end

-- =============================================================================
-- DRAWING
-- =============================================================================

local function start(list, p, far)
    local wall, corner = tols(far)
    local e            = nearWall(list, p, wall)
    if not e then return {p = vec3(p.x, p.y, p.z)} end
    local at, mid
    e.u, at, mid = onEdge(e.u, e.len, corner)
    return {p = e.a + e.d * e.u, edge = e, corner = at, mid = mid}
end

local function anchors(list, p, r)
    local out = {}
    for _, blk in ipairs(list) do
        if p.z > blk.lo - below and p.z < blk.hi then
            for i = 1, #blk.poly do
                local a, b = blk.poly[i], blk.poly[i % #blk.poly + 1]
                for _, q in ipairs({{a.x, a.y, true}, {(a.x + b.x) / 2.0, (a.y + b.y) / 2.0, false}}) do
                    if (q[1] - p.x) ^ 2 + (q[2] - p.y) ^ 2 < r * r then out[#out + 1] = {p = vec3(q[1], q[2], p.z), corner = q[3]} end
                end
            end
        end
    end
    return out
end

local function second(first, cur, far)
    local e = first.edge
    if e then
        local _, corner = tols(far)
        local t         = e.u + (cur.x - first.p.x) * e.d.x + (cur.y - first.p.y) * e.d.y
        local u, at     = 0.0, true
        if math.abs(t) < corner then
            u = -e.u
        elseif math.abs(t - e.len) < corner then
            u = e.len - e.u
        else
            u, at = snap(t - e.u), false
        end
        return first.p + e.d * u, math.abs(u), at
    end
    local v   = vec3(cur.x - first.p.x, cur.y - first.p.y, 0)
    local len = v:length()
    if len < 1e-6 then return vec3(first.p.x, first.p.y, first.p.z), 0.0 end
    len = snap(len)
    return first.p + v / v:length() * len, len
end

local function third(first, c1, cur)
    local c0 = first.p
    local t  = vec3(c1.x - c0.x, c1.y - c0.y, 0)
    local l  = t:length()
    if l < 1e-6 then return nil end
    t       = t / l
    local n = first.edge and first.edge.n or vec3(t.y, -t.x, 0)
    local s = (cur.x - c0.x) * n.x + (cur.y - c0.y) * n.y
    if not first.edge and s < 0 then n, s = n * -1.0, -s end
    local w = math.max(least, snap(math.max(s, 0.0)))
    local h = n * w
    return {corners = {c0, c1, c1 + h, c0 + h}, a = c0 + h * 0.5, b = c1 + h * 0.5, width = w, length = l}
end

local function floorAt(blk, z)
    local k = math.floor((z - blk.lo) / math.max(blk.floor, 0.1)) + 1
    return blk.ids[math.max(1, math.min(#blk.ids, k))], math.max(1, math.min(#blk.ids, k))
end

local function sideAt(raw, i)
    local a, b = raw[math.max(1, i - 1)], raw[math.min(#raw, i + 1)]
    local t    = vec3(b[1] - a[1], b[2] - a[2], 0)
    if t:length() > 1e-9 then t = t:normalized() end
    return vec3(t.y, -t.x, 0), t
end

local function outline(raw, z)
    local right, left = {}, {}
    for i, n in ipairs(raw) do
        local s  = sideAt(raw, i)
        right[i] = vec3(n[1] + s.x * n[4] / 2.0, n[2] + s.y * n[4] / 2.0, z)
        left[i]  = vec3(n[1] - s.x * n[4] / 2.0, n[2] - s.y * n[4] / 2.0, z)
    end
    local poly = {}
    for i = 1, #right do poly[#poly + 1] = right[i] end
    for i = #left, 1, -1 do poly[#poly + 1] = left[i] end
    return poly
end

-- =============================================================================
-- CUTTING
-- =============================================================================

local function frame(raw)
    local S = {0.0}
    for i = 2, #raw do S[i] = S[i - 1] + math.sqrt((raw[i][1] - raw[i - 1][1]) ^ 2 + (raw[i][2] - raw[i - 1][2]) ^ 2) end
    return S
end

local function segAt(S, s)
    local j = 1
    while j < #S - 1 and S[j + 1] < s do j = j + 1 end
    local l = S[j + 1] - S[j]
    return j, (l > 1e-9) and math.max(0.0, math.min(1.0, (s - S[j]) / l)) or 0.0
end

local function pointAt(raw, S, s, t)
    local j, u   = segAt(S, s)
    local a, b   = raw[j], raw[j + 1]
    local sa, sb = sideAt(raw, j), sideAt(raw, j + 1)
    local pa     = vec3(a[1] + sa.x * a[4] * t, a[2] + sa.y * a[4] * t, a[3])
    local pb     = vec3(b[1] + sb.x * b[4] * t, b[2] + sb.y * b[4] * t, b[3])
    return pa + (pb - pa) * u
end

local function project(raw, S, q)
    local best, bestD, bs = nil, math.huge, 0.0
    for j = 1, #raw - 1 do
        local a, b   = raw[j], raw[j + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local L2     = dx * dx + dy * dy
        local u      = (L2 > 1e-12) and math.max(0.0, math.min(1.0, ((q.x - a[1]) * dx + (q.y - a[2]) * dy) / L2)) or 0.0
        local g      = (a[1] + dx * u - q.x) ^ 2 + (a[2] + dy * u - q.y) ^ 2
        if g < bestD then best, bestD, bs = j, g, S[j] + (S[j + 1] - S[j]) * u end
    end
    if not best then return 0.0, 0.0 end
    local c = pointAt(raw, S, bs, 0.0)
    local r = pointAt(raw, S, bs, 0.5)
    local d = vec3(r.x - c.x, r.y - c.y, 0)
    local w = d:length()
    if w < 1e-9 then return bs, 0.0 end
    return bs, ((q.x - c.x) * d.x + (q.y - c.y) * d.y) / (w * w) * 0.5
end

local function faceLen(raw, face)
    local S = frame(raw)
    if face == "start" then return raw[1][4] end
    if face == "end" then return raw[#raw][4] end
    return S[#S]
end

local function facePoint(raw, face, u)
    local S = frame(raw)
    local L = S[#S]
    if face == "right" or face == "left" then
        local t = (face == "right") and 0.5 or -0.5
        local p = pointAt(raw, S, math.max(0.0, math.min(L, u)), t)
        local c = pointAt(raw, S, math.max(0.0, math.min(L, u)), 0.0)
        local n = vec3(p.x - c.x, p.y - c.y, 0)
        return p, (n:length() > 1e-9) and n:normalized() or vec3(1, 0, 0)
    end
    local s      = (face == "start") and 0.0 or L
    local w      = (face == "start") and raw[1][4] or raw[#raw][4]
    local p      = pointAt(raw, S, s, 0.5 - math.max(0.0, math.min(w, u)) / math.max(w, 1e-6))
    local _, tan = sideAt(raw, (face == "start") and 1 or #raw)
    return p, (face == "start") and tan * -1.0 or tan
end

local function faceU(raw, face, q)
    local S    = frame(raw)
    local s, t = project(raw, S, q)
    if face == "right" or face == "left" then return s end
    local w = (face == "start") and raw[1][4] or raw[#raw][4]
    return (0.5 - t) * w
end

-- =============================================================================
-- OUTLINES
-- =============================================================================

local function ringPts(raw)
    local out = {}
    for i, n in ipairs(raw) do out[i] = vec3(n[1], n[2], 0) end
    return out
end

local function ringMid(pts, bulges, i)
    local a, b = pts[i], pts[i % #pts + 1]
    local d    = b - a
    local len  = d:length()
    local n    = vec3(d.y, -d.x, 0) / math.max(len, 1e-9)
    return (a + b) / 2.0 + n * ((bulges[i] or 0.0) * len), n, len
end

local function ringCopy(bulges, n)
    local out = {}
    for i = 1, n do out[i] = bulges and bulges[i] or 0.0 end
    if bulges and bulges.soft then
        out.soft = {}
        for i = 1, n do out.soft[i] = bulges.soft[i] == true end
    end
    return out
end

local function ringBent(pts, bulges, i)
    local soft = bulges and bulges.soft
    return math.abs(bulges and bulges[i] or 0.0) > 1e-4 or (soft ~= nil and (soft[i] == true or soft[i % #pts + 1] == true))
end

local function ringSeg(pts, bulges, i)
    local line = {pts[i]}
    for _, p in ipairs(C.ringLine(pts, bulges, i)) do line[#line + 1] = vec3(p.x, p.y, 0) end
    line[#line + 1] = pts[i % #pts + 1]
    return line
end

local lineLen = C.lineLen

local function lineAt(line, u)
    for k = 1, #line - 1 do
        local d = (line[k + 1] - line[k]):length()
        if u <= d or k == #line - 1 then return line[k] + (line[k + 1] - line[k]) * ((d > 1e-9) and math.max(0.0, math.min(1.0, u / d)) or 0.0) end
        u = u - d
    end
    return line[1]
end

local function lineHit(line, q)
    local best, bestU, from = math.huge, 0.0, 0.0
    q                       = vec3(q.x, q.y, 0)
    for k = 1, #line - 1 do
        local e = line[k + 1] - line[k]
        local l = e:length()
        local t = (l > 1e-9) and math.max(0.0, math.min(1.0, (q - line[k]):dot(e) / (l * l))) or 0.0
        local d = (line[k] + e * t - q):length()
        if d < best then best, bestU = d, from + l * t end
        from = from + l
    end
    return bestU, best
end

local function ringLen(pts, bulges, i) return lineLen(ringSeg(pts, bulges, i)) end

local function ringAt(pts, bulges, i, u) return lineAt(ringSeg(pts, bulges, i), u) end

local function ringHit(pts, bulges, q)
    local best, bestD, bestU = nil, math.huge, 0.0
    for i = 1, #pts do
        local u, d = lineHit(ringSeg(pts, bulges, i), q)
        if d < bestD then best, bestD, bestU = i, d, u end
    end
    return best, bestU, bestD
end

local function ringWall(pts, bulges, i)
    local of   = C.ringWalls(#pts, bulges and bulges.soft)
    local k    = of[i] or i
    local from = 0.0
    local j    = k
    while j ~= i do
        from = from + ringLen(pts, bulges, j)
        j    = j % #pts + 1
    end
    return k, from
end

local function ringWallLine(pts, bulges, i)
    local of   = C.ringWalls(#pts, bulges and bulges.soft)
    local k    = of[i] or i
    local line = {}
    local j    = k
    repeat
        local seg = ringSeg(pts, bulges, j)
        for m = (#line == 0) and 1 or 2, #seg do line[#line + 1] = seg[m] end
        j = j % #pts + 1
    until (of[j] or j) ~= k or j == k
    return line, k
end

local function ringPutter(np, nb, from, soft)
    return function(p, bulge, k, s)
        np[#np + 1] = p
        nb[#np]     = bulge
        from[#np]   = k
        if soft then
            nb.soft      = nb.soft or {}
            nb.soft[#np] = s == true
        end
    end
end

local function ringBreak(pts, bulges, i, u0, u1)
    local n    = #pts
    local a, b = pts[i], pts[i % n + 1]
    local len  = (b - a):length()
    if ringBent(pts, bulges, i) or u1 - u0 < least / 2.0 then return nil end
    local d            = (b - a) / len
    local np, nb, from = {}, ringCopy(nil, 0), {}
    local mid          = nil
    local soft         = bulges.soft
    local put          = ringPutter(np, nb, from, soft)
    for k = 1, n do
        put(pts[k], bulges[k] or 0.0, k, soft and soft[k])
        if k == i then
            if u0 > 1e-3 then put(a + d * u0, 0.0, k) end
            mid = #np
            if u1 < len - 1e-3 then put(a + d * u1, 0.0, k) end
        end
    end
    return np, nb, from, mid
end

local function ringBay(pts, bulges, i, u0, u1, d, s)
    local len = (pts[i % #pts + 1] - pts[i]):length()
    if ringBent(pts, bulges, i) then return nil end
    local np, nb, from, k = pts, bulges, {}, i
    if u0 > 1e-3 or u1 < len - 1e-3 then
        np, nb, from, k = ringBreak(pts, bulges, i, u0, u1)
        if not np then return nil end
    else
        for j = 1, #pts do from[j] = j end
    end
    local n      = #np
    local p1, p2 = C.bayPoints(np[k], np[k % n + 1], d, s)
    if not p1 then return nil end
    local qp, qb, qf = {}, ringCopy(nil, 0), {}
    local soft       = nb.soft
    local function put(p, bulge, f, sf)
        qp[#qp + 1] = p
        qb[#qp]     = bulge
        qf[#qp]     = f
        if soft then
            qb.soft      = qb.soft or {}
            qb.soft[#qp] = sf == true
        end
    end
    for j = 1, n do
        put(np[j], nb[j] or 0.0, from[j], soft and soft[j])
        if j == k then
            put(p1, 0.0, from[k])
            if p2 then put(p2, 0.0, from[k]) end
        end
    end
    return qp, qb, qf, k, p2 and 3 or 2
end

local function ringPush(pts, bulges, i, dist)
    local n    = #pts
    local j    = i % n + 1
    local a, b = pts[i], pts[j]
    local e    = (b - a):normalized()
    local out  = vec3(e.y, -e.x, 0)
    local h    = (i - 2) % n + 1
    local soft = bulges.soft
    local function slide(corner, other, bulge, s)
        local t = corner - other
        if t:length() < 1e-6 or math.abs(bulge) > 1e-4 or s then return nil end
        t       = t:normalized()
        local c = t:dot(out)
        if math.abs(c) < turnLeast then return nil end
        return corner + t * (dist / c)
    end
    local na           = slide(a, pts[h], bulges[h] or 0.0, soft and (soft[i] or soft[h]))
    local nz           = slide(b, pts[j % n + 1], bulges[j] or 0.0, soft and (soft[j] or soft[j % n + 1]))
    local np, nb, from = {}, {}, {}
    local at           = nil
    local put          = ringPutter(np, nb, from, soft)
    for k = 1, n do
        if k == i then
            if not na then put(a, 0.0, k, soft and soft[k]) end
            put(na or (a + out * dist), bulges[k] or 0.0, k, na and soft and soft[k])
            at = #np
            if not nz then put(b + out * dist, 0.0, k) end
        end
        if k == j then
            put(nz or b, bulges[k] or 0.0, k, soft and soft[k])
        elseif k ~= i then
            put(pts[k], bulges[k] or 0.0, k, soft and soft[k])
        end
    end
    return np, nb, from, at
end

local function ringTidy(pts, bulges, from, at)
    local np, nb, nf = {}, {}, {}
    local keep       = nil
    for k = 1, #pts do
        if (pts[k % #pts + 1] - pts[k]):length() > thin then
            np[#np + 1] = pts[k]
            nb[#np]     = bulges[k]
            nf[#np]     = from[k]
            if bulges.soft then
                nb.soft      = nb.soft or {}
                nb.soft[#np] = bulges.soft[k] == true
            end
            if k == at then keep = #np end
        end
    end
    if #np < 3 then return pts, bulges, from, at end
    return np, nb, nf, keep
end

local function ringSoften(pts, bulges, i)
    local n    = #pts
    local nb   = ringCopy(bulges, n)
    local of   = C.ringWalls(n, nb.soft)
    local from = {}
    for k = 1, n do from[k] = k end
    nb.soft = nb.soft or {}
    for k = 1, n do nb.soft[k] = nb.soft[k] == true end
    if nb.soft[i] then
        nb.soft[i] = false
        from[i]    = of[i] or i
    else
        local hard = 0
        for k = 1, n do
            if not nb.soft[k] then hard = hard + 1 end
        end
        if hard <= hardLeast then return nil end
        nb.soft[i]                 = true
        nb[i], nb[(i - 2) % n + 1] = 0.0, 0.0
    end
    return nb, from
end

local function ringInsert(pts, bulges, i, u)
    local n   = #pts
    local len = ringLen(pts, bulges, i)
    if math.abs(bulges[i] or 0.0) > 1e-4 or u < endSnap or u > len - endSnap then return nil end
    local p            = ringAt(pts, bulges, i, u)
    local np, nb, from = {}, {soft = {}}, {}
    local at           = nil
    for k = 1, n do
        np[#np + 1] = pts[k]
        nb[#np]     = bulges[k] or 0.0
        nb.soft[#np] = bulges.soft ~= nil and bulges.soft[k] == true
        from[#np] = k
        if k == i then
            np[#np + 1]  = vec3(p.x, p.y, 0)
            nb[#np]      = 0.0
            nb.soft[#np] = true
            from[#np]    = k
            at           = #np
        end
    end
    return np, nb, from, at
end

local function meet(a, b, c, d)
    local r, s = b - a, d - c
    local den  = r.x * s.y - r.y * s.x
    if math.abs(den) < 1e-12 then return false end
    local t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / den
    local u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / den
    return t > 1e-6 and t < 1.0 - 1e-6 and u > 1e-6 and u < 1.0 - 1e-6
end

local function ringValid(pts, bulges)
    if #pts < 3 then return false end
    local path = C.ringPath(pts, bulges)
    local n    = #path
    if C.ringArea(path) < least then return false end
    for i = 1, n do
        if (path[i % n + 1] - path[i]):length() < thin then return false end
        for j = i + 2, n do
            if not (i == 1 and j == n) and meet(path[i], path[i % n + 1], path[j], path[j % n + 1]) then return false end
        end
    end
    return true
end

-- =============================================================================
-- ROOFS AND FLOORS
-- =============================================================================

local function prism(poly, lo, hi, ray, far)
    local o, d      = ray.pos, ray.dir
    local best, top = far, false
    if d.z < -1e-9 then
        local t = (hi - o.z) / d.z
        if t > 0 and t < best and C.inPoly(poly, o + d * t) then best, top = t, true end
    end
    for i = 1, #poly do
        local a, b   = poly[i], poly[i % #poly + 1]
        local sx, sy = b.x - a.x, b.y - a.y
        local den    = d.x * sy - d.y * sx
        if math.abs(den) > 1e-12 then
            local ax, ay = a.x - o.x, a.y - o.y
            local t      = (ax * sy - ay * sx) / den
            local u      = (ax * d.y - ay * d.x) / den
            if t > 0 and t < best and u >= 0.0 and u <= 1.0 then
                local z = o.z + d.z * t
                if z >= lo and z <= hi then best, top = t, false end
            end
        end
    end
    if best < far then return best, top end
    return nil
end

local function boxHit(bx, ray, far)
    local o, d   = ray.pos, ray.dir
    local t0, t1 = 0.0, far
    for _, ax in ipairs({"x", "y", "z"}) do
        local lo, hi = bx.lo[ax], bx.hi[ax]
        if math.abs(d[ax]) < 1e-12 then
            if o[ax] < lo or o[ax] > hi then return false end
        else
            local a, b = (lo - o[ax]) / d[ax], (hi - o[ax]) / d[ax]
            if a > b then a, b = b, a end
            t0, t1 = math.max(t0, a), math.min(t1, b)
            if t0 > t1 then return false end
        end
    end
    return true
end

local boxes = setmetatable({}, {__mode = "k"})

local function boxOf(blk, footOf)
    local bx = boxes[blk]
    if bx then return bx end
    bx = {lo = vec3(math.huge, math.huge, blk.lo), hi = vec3(-math.huge, -math.huge, blk.hi)}
    for _, fid in ipairs(blk.ids) do
        local f = footOf(fid)
        for _, p in ipairs(f.poly) do
            bx.lo.x, bx.lo.y = math.min(bx.lo.x, p.x), math.min(bx.lo.y, p.y)
            bx.hi.x, bx.hi.y = math.max(bx.hi.x, p.x), math.max(bx.hi.y, p.y)
        end
        bx.lo.z, bx.hi.z = math.min(bx.lo.z, f.base), math.max(bx.hi.z, f.top)
    end
    boxes[blk] = bx
    return bx
end

local grids = setmetatable({}, {__mode = "k"})

local function pick(list, ray, footOf, far)
    local best = nil
    far        = far or math.huge
    local g    = grids[list]
    if not g then
        g = C.newGrid(32)
        for k, blk in ipairs(list) do
            local bx = boxOf(blk, footOf)
            if bx.lo.x <= bx.hi.x then C.gridAdd(g, k, bx.lo.x, bx.lo.y, bx.hi.x, bx.hi.y) end
        end
        grids[list] = g
    end
    local near = C.gridRay(g, ray.pos, ray.dir, far)
    table.sort(near)
    for _, k in ipairs(near) do
        local blk = list[k]
        if boxHit(boxOf(blk, footOf), ray, best and best.t or far) then
            for k, fid in ipairs(blk.ids) do
                local f      = footOf(fid)
                local t, top = prism(f.poly, f.base, f.top, ray, best and best.t or far)
                if t then best = {blk = blk, fid = fid, k = k, t = t, top = top, p = ray.pos + ray.dir * t} end
            end
        end
    end
    return best
end

-- =============================================================================
-- NEIGHBOURS AND PROPORTIONS
-- =============================================================================

local function axes(pts, bulges)
    local n = #pts
    for i = 1, n do
        local d = vec3(pts[i % n + 1].x - pts[i].x, pts[i % n + 1].y - pts[i].y, 0)
        if not ringBent(pts, bulges, i) and d:length() > 1e-6 then
            d = d:normalized()
            return d, vec3(-d.y, d.x, 0)
        end
    end
    return vec3(1, 0, 0), vec3(0, 1, 0)
end

local function reach(p, dir, far, list, footOf, own, cast)
    local best = cast(p, dir, far) or far
    local ray  = {pos = p, dir = dir}
    for _, blk in ipairs(list) do
        if blk.home ~= own and boxHit(boxOf(blk, footOf), ray, best) then
            for _, fid in ipairs(blk.ids) do
                local f = footOf(fid)
                if p.z >= f.base and p.z <= f.top then best = prism(f.poly, f.base, f.top, ray, best) or best end
            end
        end
    end
    if best < far then return best end
    return nil
end

local function neighbours(p, u, v, far, list, footOf, own, cast, inside)
    local out = {}
    for _, ax in ipairs({u, v}) do
        local best = nil
        for _, s in ipairs({1.0, -1.0}) do
            local dir = ax * s
            if not (inside and inside(p + dir * 0.3)) then
                local d = reach(p, dir, far, list, footOf, own, cast)
                if d and (not best or d < best.d) then best = {d = d, dir = dir, from = p, to = p + dir * d} end
            end
        end
        if best then out[#out + 1] = best end
    end
    return out
end

local function wallDir(p, far, list, footOf, own, cast)
    local best = nil
    for k = 0, 7 do
        local a   = k * math.pi / 4.0
        local dir = vec3(math.cos(a), math.sin(a), 0)
        local d   = reach(p, dir, far, list, footOf, own, cast)
        if d and (not best or d < best.d) then best = {d = d, dir = dir} end
    end
    if not best then return nil end
    local side = vec3(-best.dir.y, best.dir.x, 0) * 0.5
    local d1   = reach(p + side, best.dir, far, list, footOf, own, cast)
    local d2   = reach(p - side, best.dir, far, list, footOf, own, cast)
    if not (d1 and d2) or math.abs(d1 - d2) > 0.9 then return nil end
    local w = (p + side + best.dir * d1) - (p - side + best.dir * d2)
    w.z     = 0
    if w:length() < 1e-6 then return nil end
    w = w:normalized()
    return w, vec3(-w.y, w.x, 0)
end

local function mirrors(pts, i, u, v)
    local function A(q) return q.x * u.x + q.y * u.y end
    local function B(q) return q.x * v.x + q.y * v.y end
    local la, lb, ha, hb = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(pts) do
        la, lb = math.min(la, A(q)), math.min(lb, B(q))
        ha, hb = math.max(ha, A(q)), math.max(hb, B(q))
    end
    local ca, cb = (la + ha) / 2.0, (lb + hb) / 2.0
    local a, b   = A(pts[i]), B(pts[i])
    local out    = {}
    for _, f in ipairs({{true, false}, {false, true}, {true, true}}) do
        local ma, mb = f[1] and (2.0 * ca - a) or a, f[2] and (2.0 * cb - b) or b
        if math.abs(ma - a) + math.abs(mb - b) > 1e-3 then
            for j, q in ipairs(pts) do
                if j ~= i and math.abs(A(q) - ma) + math.abs(B(q) - mb) < 0.05 then out[#out + 1] = {j = j, fa = f[1], fb = f[2]} end
            end
        end
    end
    local function place(m, q)
        local qa, qb = A(q), B(q)
        qa, qb       = m.fa and (2.0 * ca - qa) or qa, m.fb and (2.0 * cb - qb) or qb
        return vec3(u.x * qa + v.x * qb, u.y * qa + v.y * qb, 0)
    end
    return out, place
end

local function square(from, p, u, v, tol)
    local d = vec3(p.x - from.x, p.y - from.y, 0)
    local l = d:length()
    if l < 1e-6 then return p, false end
    for _, ax in ipairs({u, v, u * -1.0, v * -1.0}) do
        if (d / l):dot(ax) > math.cos(tol) then return vec3(from.x + ax.x * l, from.y + ax.y * l, p.z), true end
    end
    return p, false
end

local function gridAt(p, anchor, u, v, n)
    local a0  = C.roundTo((p - anchor):dot(u), 1)
    local b0  = C.roundTo((p - anchor):dot(v), 1)
    local out = {}
    for i = -n, n do
        for j = -n, n do
            local a, b = a0 + i, b0 + j
            local q    = anchor + u * a + v * b
            out[#out + 1] = {p = vec3(q.x, q.y, p.z), five = (a % 5 == 0) and (b % 5 == 0)}
        end
    end
    return out
end

local function flat(corners)
    local out = {}
    for i, p in ipairs(corners) do out[i] = {p.x, p.y} end
    return out
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.least      = least
M.maxFloors  = maxFloors
M.pxFloor    = pxFloor
M.start      = start
M.second     = second
M.third      = third
M.pick       = pick
M.axes       = axes
M.reach      = reach
M.neighbours = neighbours
M.wallDir    = wallDir
M.mirrors    = mirrors
M.square     = square
M.gridAt     = gridAt
M.floorAt    = floorAt
M.outline    = outline
M.anchors    = anchors
M.flat       = flat
M.frame      = frame
M.project    = project
M.guideReach = 0.15
M.guide = function(p, pts, i, reach)
    local n = #pts
    if n < 3 then return p, {} end
    local u = nil
    for j = 1, n do
        local k = j % n + 1
        if j ~= i and k ~= i then
            local d = vec3(pts[k].x - pts[j].x, pts[k].y - pts[j].y, 0)
            if d:length() > 1e-6 then u = d:normalized() break end
        end
    end
    if not u then return p, {} end
    local v = vec3(-u.y, u.x, 0)
    reach   = reach or M.guideReach
    local function A(q) return q.x * u.x + q.y * u.y end
    local function B(q) return q.x * v.x + q.y * v.y end
    local function at(a, b) local w = u * a + v * b return vec3(w.x, w.y, p.z) end
    local a, b   = A(p), B(p)
    local lines  = {}
    local lo, hi = vec3(math.huge, math.huge, 0), vec3(-math.huge, -math.huge, 0)
    for j = 1, n do
        if j ~= i then
            lo.x, lo.y = math.min(lo.x, A(pts[j])), math.min(lo.y, B(pts[j]))
            hi.x, hi.y = math.max(hi.x, A(pts[j])), math.max(hi.y, B(pts[j]))
        end
    end
    local ca, cb      = (lo.x + hi.x) / 2.0, (lo.y + hi.y) / 2.0
    local best, bestD = nil, reach
    for j = 1, n do
        if j ~= i then
            for _, m in ipairs({{2.0 * ca - A(pts[j]), B(pts[j])}, {A(pts[j]), 2.0 * cb - B(pts[j])}}) do
                local d = math.sqrt((m[1] - a) ^ 2 + (m[2] - b) ^ 2)
                if d < bestD and math.abs(m[1] - A(pts[j])) + math.abs(m[2] - B(pts[j])) > 1e-3 then best, bestD = {m = m, j = j}, d end
            end
        end
    end
    if best then
        local q = at(best.m[1], best.m[2])
        lines[#lines + 1] = {a = vec3(pts[best.j].x, pts[best.j].y, p.z), b = q, kind = "mirror"}
        return q, lines
    end
    local da, db, ja, jb = reach, reach, nil, nil
    for j = 1, n do
        if j ~= i then
            local ea, eb = math.abs(A(pts[j]) - a), math.abs(B(pts[j]) - b)
            if ea < da then da, ja = ea, j end
            if eb < db then db, jb = eb, j end
        end
    end
    if ja then a = A(pts[ja]) end
    if jb then b = B(pts[jb]) end
    local q = at(a, b)
    if ja then lines[#lines + 1] = {a = vec3(pts[ja].x, pts[ja].y, p.z), b = q, kind = "line"} end
    if jb then lines[#lines + 1] = {a = vec3(pts[jb].x, pts[jb].y, p.z), b = q, kind = "line"} end
    local lens = {}
    for j = 1, n do
        local k = j % n + 1
        if j ~= i and k ~= i then lens[#lens + 1] = {l = vec3(pts[k].x - pts[j].x, pts[k].y - pts[j].y, 0):length(), j = j, k = k} end
    end
    for _, nb in ipairs({(i - 2) % n + 1, i % n + 1}) do
        local o      = pts[nb]
        local oa, ob = A(o), B(o)
        local alongU = math.abs(B(q) - ob) < 1e-6 and not ja
        local alongV = math.abs(A(q) - oa) < 1e-6 and not jb
        if alongU or alongV then
            local cur       = alongU and (A(q) - oa) or (B(q) - ob)
            local pick, gap = nil, reach
            for _, e in ipairs(lens) do
                local g = math.abs(math.abs(cur) - e.l)
                if g < gap then pick, gap = e, g end
            end
            if pick then
                local s = (cur >= 0) and pick.l or -pick.l
                q       = alongU and at(oa + s, B(q)) or at(A(q), ob + s)
                lines[#lines + 1] = {a = vec3(pts[pick.j].x, pts[pick.j].y, p.z), b = vec3(pts[pick.k].x, pts[pick.k].y, p.z), kind = "length"}
                lines[#lines + 1] = {a = vec3(o.x, o.y, p.z), b = q, kind = "length"}
                break
            end
        end
    end
    return q, lines
end

M.faceLen      = faceLen
M.facePoint    = facePoint
M.faceU        = faceU
M.ringPts      = ringPts
M.ringMid      = ringMid
M.ringHit      = ringHit
M.ringCopy     = ringCopy
M.ringBent     = ringBent
M.ringLen      = ringLen
M.ringAt       = ringAt
M.ringWall     = ringWall
M.ringWallLine = ringWallLine
M.lineLen      = lineLen
M.lineAt       = lineAt
M.ringSoften   = ringSoften
M.ringInsert   = ringInsert
M.ringBreak    = ringBreak
M.ringPush     = ringPush
M.ringBay      = ringBay
M.ringTidy     = ringTidy
M.ringValid    = ringValid
M.cutStep      = cutStep

return M
