-- =============================================================================
-- MaGE - bridges and tunnels linked at one node: one continuous driving surface where they meet, the railings and walls open, one deck or two
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local G     = require("editor/mage/core/Geometry")
local Store = require("editor/mage/modules/Store")

local spacing   = 2.0
local band      = 1.5
local reach     = 3.0
local goreGap   = 4.0
local goreMax   = 40.0
local goreRise  = 0.25
local goreStep  = 1.0
local gorePiece = 0.5
local zoneCell  = 1.0
local pieceMax  = 4.0
local bendTol   = 0.0015
local behindGap = 0.05
local oneAngle  = 30.0
local flatNz    = 0.7
local cellSize  = 8.0
local near      = 100.0
local piece     = 1.0
local seamTol   = 2e-3
local lineBand  = 0.5
local blendMin  = 10.0
local blendMax  = 40.0
local slopeStep = 1.0
local slopeRun  = 6
local slopeWide = 8
local filletR   = 2.5
local curveRun  = 6.0
local filletMax = 5.0
local filletArc = 12

local smooth = C.smooth

local function field()
    return C.fieldName("mage_kind") .. "joints"
end

local function entries(u)
    local out   = {}
    local ok, d = pcall(jsonDecode, u.dyn[field()] or "")
    if not (ok and type(d) == "table") then return out end
    for _, q in ipairs(d) do
        if type(q) == "table" and tonumber(q[1]) and tonumber(q[2]) and type(q[3]) == "string" then
            out[#out + 1] = {tonumber(q[1]), tonumber(q[2]), q[3], (q[4] == "one" or q[4] == "two") and q[4] or nil}
        end
    end
    return out
end

local function unitOf(pid)
    local id, u = Store.byPid(pid)
    if id then return u, id end
    return nil
end

local function path(u)
    local rp, rw = {}, {}
    for i, n in ipairs(u.nodes) do rp[i], rw[i] = vec3(n[1], n[2], n[3]), n[4] end
    if #rp < 2 then return nil end
    return G.smoothWidths(rp, rw, spacing)
end

local function frame(ps, i)
    local a, b = ps[math.max(1, i - 1)], ps[math.min(#ps, i + 1)]
    local t    = C.flat(b - a)
    t          = (t:length() > 1e-9) and t:normalized() or vec3(1, 0, 0)
    return vec3(-t.y, t.x, 0), t
end

local function nearest(ps, q)
    local best, bi, bt, foot = math.huge, 1, 0.0, ps[1]
    for i = 1, #ps - 1 do
        local a, b = ps[i], ps[i + 1]
        local ab   = C.flat(b - a)
        local l2   = ab:dot(ab)
        local t    = (l2 > 1e-12) and math.max(0.0, math.min(1.0, C.flat(q - a):dot(ab) / l2)) or 0.0
        local f    = a + (b - a) * t
        local d    = C.flat(q - f):length()
        if d < best then best, bi, bt, foot = d, i, t, f end
    end
    local _, tan = frame(ps, (bt < 0.5) and bi or bi + 1)
    return bi, foot, best, tan, bt
end

local function passOf(u)
    local dims       = require("editor/mage/modules/Structs").config().tunnel
    local minW, minD = math.huge, math.huge
    for _, n in ipairs(u.nodes) do minW, minD = math.min(minW, n[4]), math.min(minD, n[5]) end
    return minW - 2.0 * math.min(dims.wall, minW / 4.0, minD / 4.0)
end

local function rolls(u)
    local k = C.fieldName("mage_kind")
    local f = tostring(u.dyn[C.fieldName("mage_roll")] or ""):lower()
    return f == "on" or f == "true" or f == "1" or f == "yes" or u.dyn[k .. "bank"] == "on" or (u.dyn[k .. "bankoff"] or "") ~= ""
end

local function plane(q, m, roll)
    local a, b = q[math.max(1, m - 1)], q[math.min(#q, m + 1)]
    local t    = vec3(b[1] - a[1], b[2] - a[2], b[3] - a[3])
    if t:length() < 1e-6 then return nil end
    t       = t:normalized()
    local n = roll and vec3(q[m][6] or 0, q[m][7] or 0, q[m][8] or 1) or vec3(0, 0, 1)
    if n:length() < 1e-6 then n = vec3(0, 0, 1) end
    local side = t:cross(n)
    if side:length() < 1e-6 then side = t:cross(vec3(0, 0, 1)) end
    local up = side:normalized():cross(t)
    if up.z < 0 then up = -up end
    if up.z < 0.2 then return nil end
    local o = vec3(q[m][1], q[m][2], q[m][3])
    return {o = o, up = up,
            zAt   = function(p) return o.z - (up.x * (p.x - o.x) + up.y * (p.y - o.y)) / up.z end,
            slope = function(d) return -(up.x * d.x + up.y * d.y) / up.z end}
end

local function surfaceAt(u, e)
    local n = u.nodes[e]
    if not n or (e ~= 1 and e ~= #u.nodes) then return nil end
    for _, j in ipairs(entries(u)) do
        if math.abs(n[1] - j[1]) < 0.01 and math.abs(n[2] - j[2]) < 0.01 then
            local pu = unitOf(j[3])
            local q  = pu and pu.nodes
            for m = 2, q and #q - 1 or 0 do
                if math.abs(q[m][1] - j[1]) < 0.01 and math.abs(q[m][2] - j[2]) < 0.01 then return plane(q, m, rolls(pu)), pu end
            end
        end
    end
    return nil
end

-- =============================================================================
-- AREAS
-- =============================================================================

local function areaOf(quads)
    local out = {quads = {}, box = {lx = math.huge, ly = math.huge, hx = -math.huge, hy = -math.huge}}
    for _, q in ipairs(quads) do
        local s = 0.0
        for j = 1, #q do
            local a, b = q[j], q[j % #q + 1]
            s          = s + a.x * b.y - b.x * a.y
        end
        if math.abs(s) > 1e-6 then
            if s < 0 then
                local r = {}
                for j = #q, 1, -1 do r[#r + 1] = q[j] end
                q = r
            end
            local es, box = {}, {lx = math.huge, ly = math.huge, hx = -math.huge, hy = -math.huge}
            for j = 1, #q do
                local a, b   = q[j], q[j % #q + 1]
                local dx, dy = b.x - a.x, b.y - a.y
                local l      = math.sqrt(dx * dx + dy * dy)
                if l > 1e-9 then es[#es + 1] = {x = a.x, y = a.y, dx = dx / l, dy = dy / l} end
                box.lx, box.ly, box.hx, box.hy = math.min(box.lx, a.x), math.min(box.ly, a.y), math.max(box.hx, a.x), math.max(box.hy, a.y)
            end
            out.quads[#out.quads + 1] = {e = es, box = box}
            local B                = out.box
            B.lx, B.ly, B.hx, B.hy = math.min(B.lx, box.lx), math.min(B.ly, box.ly), math.max(B.hx, box.hx), math.max(B.hy, box.hy)
        end
    end
    return (#out.quads > 0) and out or nil
end

local function inside(area, x, y)
    if not area or x < area.box.lx or x > area.box.hx or y < area.box.ly or y > area.box.hy then return false end
    for _, q in ipairs(area.quads) do
        if x >= q.box.lx - 1e-6 and x <= q.box.hx + 1e-6 and y >= q.box.ly - 1e-6 and y <= q.box.hy + 1e-6 then
            local inn = true
            for _, e in ipairs(q.e) do
                if e.dx * (y - e.y) - e.dy * (x - e.x) < -1e-6 then
                    inn = false
                    break
                end
            end
            if inn then return true end
        end
    end
    return false
end

local function span(ps, J, r)
    local best, bi = math.huge, 1
    for i, p in ipairs(ps) do
        local d = C.flat(p - J):length()
        if d < best then best, bi = d, i end
    end
    local lo, hi = bi, bi
    while lo > 1 and C.flat(ps[lo - 1] - J):length() <= r do lo = lo - 1 end
    while hi < #ps and C.flat(ps[hi + 1] - J):length() <= r do hi = hi + 1 end
    if hi == lo then
        if hi < #ps then hi = hi + 1 elseif lo > 1 then lo = lo - 1 end
    end
    return lo, hi
end

local function ribbon(ps, ws, J, r)
    local lo, hi = span(ps, J, r)
    local quads  = {}
    for i = lo, hi - 1 do
        local na, nb = frame(ps, i), frame(ps, i + 1)
        local a, b   = ps[i], ps[i + 1]
        local ha, hb = ws[i] / 2.0, ws[i + 1] / 2.0
        quads[#quads + 1] = {a + na * ha, a - na * ha, b - nb * hb, b + nb * hb}
    end
    return quads
end

local function bands(ps, ws, J, r)
    local quads  = {}
    local lo, hi = span(ps, J, r)
    for _, side in ipairs({1, -1}) do
        for i = lo, hi - 1 do
            local na, nb = frame(ps, i), frame(ps, i + 1)
            na, nb       = na * side, nb * side
            local a, b   = ps[i], ps[i + 1]
            local ia, ib = math.max(0.0, ws[i] / 2.0 - band), math.max(0.0, ws[i + 1] / 2.0 - band)
            quads[#quads + 1] = {a + na * ia, a + na * (ws[i] / 2.0 + 2.0), b + nb * (ws[i + 1] / 2.0 + 2.0), b + nb * ib}
        end
    end
    return quads
end

local function ccw(q)
    local s = 0.0
    for j = 1, #q do
        local a, b = q[j], q[j % #q + 1]
        s          = s + a.x * b.y - b.x * a.y
    end
    if s >= 0 then return q end
    local r = {}
    for j = #q, 1, -1 do r[#r + 1] = q[j] end
    return r
end

local function clip(a, b)
    local out = ccw(a)
    b         = ccw(b)
    for j = 1, #b do
        if #out == 0 then return out end
        local e1, e2 = b[j], b[j % #b + 1]
        local function side(p) return (e2.x - e1.x) * (p.y - e1.y) - (e2.y - e1.y) * (p.x - e1.x) end
        local src = out
        out       = {}
        for k = 1, #src do
            local p, q   = src[k], src[k % #src + 1]
            local sp, sq = side(p), side(q)
            if sp >= 0 then out[#out + 1] = p end
            if (sp >= 0) ~= (sq >= 0) then
                local t = sp / (sp - sq)
                out[#out + 1] = vec3(p.x + (q.x - p.x) * t, p.y + (q.y - p.y) * t, 0)
            end
        end
    end
    return out
end

local function dirAt(ps, J)
    local i, _, _, t, bt = nearest(ps, J)
    if i == 1 and bt < 1e-3 then return C.flat(ps[2] - ps[1]):normalized(), "end" end
    if i == #ps - 1 and bt > 1 - 1e-3 then return C.flat(ps[#ps - 1] - ps[#ps]):normalized(), "end" end
    return t, "mid"
end

local function styleOf(j, own, other)
    if j[4] then return j[4] end
    if own == "end" and other == "end" then return "two" end
    return nil
end

local function angled(d1, d2)
    return math.deg(math.acos(math.min(1.0, math.abs(d1:dot(d2))))) >= oneAngle
end

local function deckAt(u, j)
    local ps = path(u)
    local pu = unitOf(j[3])
    local qs = pu and path(pu)
    if not (ps and qs) then return "two" end
    local J      = vec3(j[1], j[2], 0)
    local d1, r1 = dirAt(ps, J)
    local d2, r2 = dirAt(qs, J)
    if r1 == "end" and r2 == "end" then return nil end
    local s = styleOf(j, r1, r2)
    if s then return s end
    return angled(d1, d2) and "two" or "one"
end

-- =============================================================================
-- DRIVING SURFACE
-- =============================================================================

local edgeCache = {}
local bare      = false

local function keyOf(u)
    return C.encode(u.nodes) .. "|" .. C.encode(u.dyn)
end

local function cellKey(gx, gy)
    return gx * 1000003 + gy
end

local function addBox(grid, x0, y0, x1, y1, v)
    for gx = math.floor(x0 / cellSize), math.floor(x1 / cellSize) do
        for gy = math.floor(y0 / cellSize), math.floor(y1 / cellSize) do
            local k = cellKey(gx, gy)
            grid[k] = grid[k] or {}
            local g = grid[k]
            g[#g + 1] = v
        end
    end
end

local function around(grid, p, rings, fn)
    local cx, cy = math.floor(p.x / cellSize), math.floor(p.y / cellSize)
    local seen   = {}
    for ring = 0, rings do
        for gx = cx - ring, cx + ring do
            for gy = cy - ring, cy + ring do
                if math.max(math.abs(gx - cx), math.abs(gy - cy)) == ring then
                    for _, v in ipairs(grid[cellKey(gx, gy)] or {}) do
                        if not seen[v] then
                            seen[v] = true
                            fn(v)
                        end
                    end
                end
            end
        end
    end
end

local ring1 = {{0, 0}, {-1, -1}, {-1, 0}, {-1, 1}, {0, -1}, {0, 1}, {1, -1}, {1, 0}, {1, 1}}

local function surface(e)
    local n = #e.c
    if n < 2 then return nil end
    local S = {c = e.c, s = e.s, h = e.h, w = e.w, up = e.up or 0.0, n = n, L = {}, R = {}, segs = {}, edges = {}, seen = {}, mark = 0}
    for i = 1, n do S.L[i], S.R[i] = e.c[i] - e.s[i] * e.h[i], e.c[i] + e.s[i] * e.h[i] end
    for i = 1, n - 1 do
        local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
        for _, p in ipairs({S.L[i], S.R[i], S.L[i + 1], S.R[i + 1]}) do
            x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y)
        end
        addBox(S.segs, x0, y0, x1, y1, i)
        for side, line in pairs({[1] = S.L, [-1] = S.R}) do
            local a, b = line[i], line[i + 1]
            addBox(S.edges, math.min(a.x, b.x), math.min(a.y, b.y), math.max(a.x, b.x), math.max(a.y, b.y), side * i)
        end
    end
    return S
end

local function solve(S, i, p)
    local c0, c1, s0, s1 = S.c[i], S.c[i + 1], S.s[i], S.s[i + 1]
    local dx, dy         = c1.x - c0.x, c1.y - c0.y
    local l2             = dx * dx + dy * dy
    local t              = (l2 > 1e-12) and ((p.x - c0.x) * dx + (p.y - c0.y) * dy) / l2 or 0.0
    local x              = 0.0
    for _ = 1, 12 do
        local sx, sy = s0.x + (s1.x - s0.x) * t, s0.y + (s1.y - s0.y) * t
        local rx     = c0.x + dx * t + x * sx - p.x
        local ry     = c0.y + dy * t + x * sy - p.y
        local a11    = dx + x * (s1.x - s0.x)
        local a21    = dy + x * (s1.y - s0.y)
        local det    = a11 * sy - sx * a21
        if math.abs(det) < 1e-12 then break end
        local dt, dxx = (rx * sy - sx * ry) / det, (a11 * ry - a21 * rx) / det
        t, x          = t - dt, x - dxx
        if math.abs(dt) < 1e-10 and math.abs(dxx) < 1e-8 then break end
    end
    return t, x
end

local function heightAt(S, p)
    local bi, bt, bx, bo = nil, 0.0, 0.0, math.huge
    local last           = S.n - 1
    local function try(i)
        local t, x = solve(S, i, p)
        local o    = math.max(0.0, -t, t - 1.0)
        if (i == 1 and t < 0) or (i == last and t > 1) then o = 0.0 end
        if o < bo - 1e-9 or (math.abs(o - bo) <= 1e-9 and math.abs(x) < math.abs(bx)) then bi, bt, bx, bo = i, t, x, o end
    end
    local cx, cy = math.floor(p.x / cellSize), math.floor(p.y / cellSize)
    local seen   = S.seen
    local mark   = S.mark + 1
    S.mark       = mark
    for k = 1, 9 do
        local d  = ring1[k]
        local gs = S.segs[(cx + d[1]) * 1000003 + cy + d[2]]
        if gs then
            for q = 1, #gs do
                local i = gs[q]
                if seen[i] ~= mark then
                    seen[i] = mark
                    try(i)
                end
            end
        end
    end
    if not bi or bo > 1e-6 then
        for i = 1, last do try(i) end
    end
    local c0, c1, s0, s1 = S.c[bi], S.c[bi + 1], S.s[bi], S.s[bi + 1]
    return c0.z + (c1.z - c0.z) * bt + bx * (s0.z + (s1.z - s0.z) * bt), bx, bi, bt
end

local function edgeNear(S, p, rings)
    local best, bz, fx, fy = math.huge, nil, nil, nil
    around(S.edges, p, rings or 2, function(k)
        local i      = math.abs(k)
        local line   = (k > 0) and S.L or S.R
        local a, b   = line[i], line[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l2     = dx * dx + dy * dy
        local t      = (l2 > 1e-14) and math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) or 0.0
        local x, y   = a.x + dx * t, a.y + dy * t
        local d      = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
        if d < best then best, bz, fx, fy = d, a.z + (b.z - a.z) * t, x, y end
    end)
    return best, bz, fx and vec3(fx, fy, 0)
end

local function quadsNear(S, J, r)
    local out = {}
    for i = 1, S.n - 1 do
        if C.flat(S.c[i] - J):length() <= r or C.flat(S.c[i + 1] - J):length() <= r then
            out[#out + 1] = {S.L[i], S.R[i], S.R[i + 1]}
            out[#out + 1] = {S.L[i], S.R[i + 1], S.L[i + 1]}
        end
    end
    return out
end

local function edgesOf(id)
    local u = Store.unit(id)
    if not u then return nil end
    local key = keyOf(u)
    local hit = edgeCache[id]
    if hit and hit.key == key then return hit.S end
    local P   = require("editor/mage/modules/Preview")
    local was = bare
    bare      = true
    C.bgHold(true)
    local ok, e = pcall(function()
        local road = P.collectUnits({id}).paths[1]
        if not road then return nil end
        G.mr.deckEdges[road.id], G.mr.decks[road.id] = nil, nil
        road.light = true
        P.buildUnit(road)
        local d = G.mr.decks[road.id]
        local r = G.mr.deckEdges[road.id]
        if r and d and d.lanes and #d.lanes > 0 then r.x0, r.x1 = d.lanes[1].x0, d.lanes[#d.lanes].x1 end
        return r
    end)
    bare = was
    C.bgHold(false)
    local S = ok and e and surface(e) or nil
    if S then S.x0, S.x1 = e.x0, e.x1 end
    edgeCache[id] = {key = key, S = S}
    return S
end

-- =============================================================================
-- ONE LINK
-- =============================================================================

local linkCache = {}

local function goreOf(mS, bS, J, mArea, zb)
    local first = C.flat(bS.c[1] - J):length() < C.flat(bS.c[bS.n] - J):length()
    local order = {}
    for k = 1, bS.n do order[k] = first and k or (bS.n - k + 1) end
    local outer = nil
    for _, i in ipairs(order) do
        if not inside(mArea, bS.c[i].x, bS.c[i].y) and edgeNear(mS, bS.c[i], 4) > 1.0 then
            outer = (edgeNear(mS, bS.L[i], 4) < edgeNear(mS, bS.R[i], 4)) and bS.L or bS.R
            break
        end
    end
    if not outer then return nil end
    local k0 = nil
    for k = 2, #order do
        local p, q = outer[order[k - 1]], outer[order[k]]
        if inside(mArea, p.x, p.y) and not inside(mArea, q.x, q.y) then
            k0 = k
            break
        end
    end
    if not k0 then return nil end
    local a, b = outer[order[k0 - 1]], outer[order[k0]]
    for _ = 1, 40 do
        local m = (a + b) * 0.5
        if inside(mArea, m.x, m.y) then a = m else b = m end
    end
    local X     = vec3((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, 0)
    local list  = {{e = X, a = X}}
    local along = 0.0
    local prev  = X
    local done  = false
    for k = k0, #order do
        local q  = vec3(outer[order[k]].x, outer[order[k]].y, 0)
        local nk = math.max(1, math.ceil(C.flat(q - prev):length() / goreStep))
        local p0 = prev
        for j = 1, nk do
            local e        = p0 + (q - p0) * (j / nk)
            along          = along + C.flat(e - list[#list].e):length()
            local d, za, f = edgeNear(mS, e, 4)
            if not f then
                done = true
                break
            end
            list[#list + 1] = {e = e, a = f}
            if d >= goreGap or along > goreMax or math.abs(zb(e) - za) > goreRise then
                done = true
                break
            end
        end
        prev = q
        if done then break end
    end
    if #list < 3 then return nil end
    local cut = {}
    for k = 1, #list - 1 do
        local p, q = list[k], list[k + 1]
        cut[#cut + 1] = {p.a, p.e, q.e}
        cut[#cut + 1] = {p.a, q.e, q.a}
    end
    return {pairs = list, area = areaOf(cut)}
end

local function seamOf(mS, bS, J, mArea)
    local n   = bS.n
    local cum = {0.0}
    for i = 2, n do cum[i] = cum[i - 1] + C.flat(bS.c[i] - bS.c[i - 1]):length() end
    local atEnd = C.flat(bS.c[n] - J):length() < C.flat(bS.c[1] - J):length()
    local function sOf(i, t)
        local v = cum[i] + (cum[i + 1] - cum[i]) * t
        return atEnd and (cum[n] - v) or v
    end
    local function pt(i, t, x)
        local c0, c1, s0, s1 = bS.c[i], bS.c[i + 1], bS.s[i], bS.s[i + 1]
        return vec3(c0.x + (c1.x - c0.x) * t + x * (s0.x + (s1.x - s0.x) * t), c0.y + (c1.y - c0.y) * t + x * (s0.y + (s1.y - s0.y) * t), 0)
    end
    local hmax = 0.0
    for i = 1, n do hmax = math.max(hmax, bS.h[i]) end
    local X   = hmax + goreGap + 3.0
    local tab = {}
    for k = 0, math.floor(2.0 * X / 0.25) do
        local x     = -X + k * 0.25
        local found = nil
        for q = 1, n - 1 do
            local i      = atEnd and (n - q) or q
            local ta, tb = atEnd and 1.0 or 0.0, atEnd and 0.0 or 1.0
            local pa, pb = pt(i, ta, x), pt(i, tb, x)
            if inside(mArea, pa.x, pa.y) and not inside(mArea, pb.x, pb.y) then
                for _ = 1, 40 do
                    local tm = (ta + tb) * 0.5
                    local pm = pt(i, tm, x)
                    if inside(mArea, pm.x, pm.y) then ta = tm else tb = tm end
                end
                found = {i = i, t = (ta + tb) * 0.5}
                break
            end
            if sOf(i, tb) > near then break end
        end
        if found then
            local sp  = pt(found.i, found.t, x)
            local dt  = atEnd and -1e-3 or 1e-3
            local dir = C.flat(pt(found.i, found.t + dt, x) - sp)
            dir       = (dir:length() > 1e-9) and dir:normalized() or vec3(1, 0, 0)
            local D   = heightAt(mS, sp) - heightAt(bS, sp)
            local Gd  = 0.0
            for k = 1, slopeRun do
                local q = sp + dir * (k * slopeStep)
                Gd      = Gd + (heightAt(mS, q) - heightAt(bS, q) - D) / (k * slopeStep) / slopeRun
            end
            tab[#tab + 1] = {x = x, s = sOf(found.i, found.t), D = D, G = Gd, p = sp, back = -dir}
        end
    end
    local even = {}
    for k, e in ipairs(tab) do
        local sum, cnt = 0.0, 0
        for q = math.max(1, k - slopeWide), math.min(#tab, k + slopeWide) do
            if math.abs(tab[q].x - e.x) <= slopeWide * 0.25 + 1e-6 then sum, cnt = sum + tab[q].G, cnt + 1 end
        end
        even[k] = sum / cnt
    end
    for k, e in ipairs(tab) do e.G = even[k] end
    local s0 = 0.0
    for _, e in ipairs(tab) do
        if math.abs(e.x) <= hmax then s0 = math.max(s0, e.s) end
    end
    local function atS(sv)
        for q = 1, n - 1 do
            local i = atEnd and (n - q) or q
            local a = sOf(i, atEnd and 1.0 or 0.0)
            local b = sOf(i, atEnd and 0.0 or 1.0)
            if sv <= b or q == n - 1 then
                local f = (b - a > 1e-9) and (sv - a) / (b - a) or 0.0
                return i, atEnd and (1.0 - f) or f
            end
        end
    end
    for k, e in ipairs(tab) do
        local sum, cnt = 0.0, 0
        for q = math.max(1, k - slopeWide), math.min(#tab, k + slopeWide) do
            if math.abs(tab[q].x - e.x) <= slopeWide * 0.25 + 1e-6 then sum, cnt = sum + tab[q].s, cnt + 1 end
        end
        even[k] = sum / cnt
    end
    for k, e in ipairs(tab) do
        local i, t   = atS(even[k])
        local q      = pt(i, t, e.x)
        local dt     = atEnd and -1e-3 or 1e-3
        local dir    = C.flat(pt(i, t + dt, e.x) - q)
        dir          = (dir:length() > 1e-9) and dir:normalized() or vec3(1, 0, 0)
        local m0, m1 = heightAt(mS, q), heightAt(mS, q - dir * curveRun)
        local m2     = heightAt(mS, q - dir * 2.0 * curveRun)
        e.sm, e.mz   = even[k], m0
        e.gm, e.cm   = (3.0 * m0 - 4.0 * m1 + m2) / (2.0 * curveRun), (m0 - 2.0 * m1 + m2) / (curveRun * curveRun)
    end
    for _, key in ipairs({"gm", "cm"}) do
        for k, e in ipairs(tab) do
            local sum, cnt = 0.0, 0
            for q = math.max(1, k - slopeWide), math.min(#tab, k + slopeWide) do
                if math.abs(tab[q].x - e.x) <= slopeWide * 0.25 + 1e-6 then sum, cnt = sum + tab[q][key], cnt + 1 end
            end
            even[k] = sum / cnt
        end
        for k, e in ipairs(tab) do e[key] = even[k] end
    end
    local i0, t0 = atS(s0)
    for _, e in ipairs(tab) do
        local q   = pt(i0, t0, e.x)
        local dt  = atEnd and -1e-3 or 1e-3
        local dir = C.flat(pt(i0, t0 + dt, e.x) - q)
        dir       = (dir:length() > 1e-9) and dir:normalized() or vec3(1, 0, 0)
        local a   = q - dir * 2.0
        local c   = q + dir * 2.0
        local r   = s0 - e.sm
        e.D0      = e.mz + e.gm * r + 0.5 * e.cm * r * r - heightAt(bS, q)
        e.G0      = e.gm + e.cm * r - (heightAt(bS, c) - heightAt(bS, a)) / 4.0
    end
    for k, e in ipairs(tab) do
        local sum, cnt = 0.0, 0
        for q = math.max(1, k - slopeWide), math.min(#tab, k + slopeWide) do
            if math.abs(tab[q].x - e.x) <= slopeWide * 0.25 + 1e-6 then sum, cnt = sum + tab[q].G0, cnt + 1 end
        end
        even[k] = sum / cnt
    end
    for k, e in ipairs(tab) do e.G0 = even[k] end
    local ie, te = atEnd and (n - 1) or 1, atEnd and 1.0 or 0.0
    local back   = C.flat(pt(ie, te, 0.0) - pt(ie, atEnd and 0.0 or 1.0, 0.0))
    back         = (back:length() > 1e-9) and back:normalized() or vec3(0, 0, 0)
    local quads  = {}
    for k = 1, #tab - 1 do
        local a, b = tab[k], tab[k + 1]
        if b.x - a.x < 0.3 then
            local pa, pb = pt(ie, te, a.x) + back, pt(ie, te, b.x) + back
            local qa, qb = a.p + a.back * behindGap, b.p + b.back * behindGap
            quads[#quads + 1] = {pa, qa, qb}
            quads[#quads + 1] = {pa, qb, pb}
        end
    end
    return tab, sOf, hmax, areaOf(quads), s0
end

local function seamPick(tab, x)
    local n = #tab
    if n == 0 then return nil end
    if n == 1 then return tab[1], tab[1], 0.0 end
    if x <= tab[1].x then
        local b = tab[math.min(n, 5)]
        return tab[1], b, (x - tab[1].x) / (b.x - tab[1].x)
    end
    if x >= tab[n].x then
        local a = tab[math.max(1, n - 4)]
        return a, tab[n], (x - a.x) / (tab[n].x - a.x)
    end
    local lo, hi = 1, n
    while hi - lo > 1 do
        local m = math.floor((lo + hi) / 2)
        if tab[m].x <= x then lo = m else hi = m end
    end
    return tab[lo], tab[hi], (x - tab[lo].x) / (tab[hi].x - tab[lo].x)
end

local function zoneOf(lk)
    if lk.zone then return lk.zone end
    local cells, box = {}, {lx = math.huge, ly = math.huge, hx = -math.huge, hy = -math.huge}
    local bS, reachX = lk.bS, 0.0
    for i = 1, bS.n do reachX = math.max(reachX, (bS.w and bS.w[i] or bS.h[i]) + goreGap + 3.0) end
    for i = 1, bS.n - 1 do
        C.bgPause()
        local s0 = lk.sOf(i, 0.0)
        local s1 = lk.sOf(i, 1.0)
        if math.min(s0, s1) <= lk.L + near and math.max(s0, s1) >= -1.0 then
            local c0, c1, q0, q1 = bS.c[i], bS.c[i + 1], bS.s[i], bS.s[i + 1]
            for t = 0.0, 1.0, 0.25 do
                local st = lk.sOf(i, t)
                for x = -reachX, reachX, zoneCell * 0.5 do
                    local px      = c0.x + (c1.x - c0.x) * t + x * (q0.x + (q1.x - q0.x) * t)
                    local py      = c0.y + (c1.y - c0.y) * t + x * (q0.y + (q1.y - q0.y) * t)
                    local a, b, f = seamPick(lk.tab, x)
                    if a and st - ((lk.level and lk.s0) or (a.s + (b.s - a.s) * f)) <= lk.L + piece then
                        for dx = -1, 1 do
                            for dy = -1, 1 do cells[(math.floor(px / zoneCell) + dx) * 1000003 + math.floor(py / zoneCell) + dy] = true end
                        end
                        box.lx, box.ly = math.min(box.lx, px - 2 * zoneCell), math.min(box.ly, py - 2 * zoneCell)
                        box.hx, box.hy = math.max(box.hx, px + 2 * zoneCell), math.max(box.hy, py + 2 * zoneCell)
                    end
                end
            end
        end
    end
    lk.zone = {cells = cells, box = box}
    return lk.zone
end

local function lifter(lk)
    local memo = {}
    return function(x, y)
        local key = math.floor(x * 1000 + 0.5) * 1000003 + math.floor(y * 1000 + 0.5)
        local m   = memo[key]
        if m then return m end
        local v           = 0.0
        local z, xb, i, t = heightAt(lk.bS, vec3(x, y, 0))
        local a, b, f     = seamPick(lk.tab, xb)
        if a then
            local s = lk.sOf(i, t)
            if not lk.level then
                local d = math.max(0.0, s - (a.s + (b.s - a.s) * f))
                if d < lk.L then v = (1.0 - smooth(d / lk.L)) * ((a.D + (b.D - a.D) * f) + (a.G + (b.G - a.G) * f) * d) end
            elseif s < lk.s0 then
                local r = s - (a.sm + (b.sm - a.sm) * f)
                v       = (a.mz + (b.mz - a.mz) * f) + (a.gm + (b.gm - a.gm) * f) * r + 0.5 * (a.cm + (b.cm - a.cm) * f) * r * r - z
            elseif s - lk.s0 < lk.L then
                local d = s - lk.s0
                v       = (1.0 - smooth(d / lk.L)) * ((a.D0 + (b.D0 - a.D0) * f) + (a.G0 + (b.G0 - a.G0) * f) * d)
            end
        end
        memo[key] = v
        return v
    end
end

local function onDeck(S, p, J)
    local _, x, i, t = heightAt(S, p)
    local f          = math.max(0.0, math.min(1.0, t))
    if math.abs(x) > S.w[i] + (S.w[i + 1] - S.w[i]) * f then return false end
    if not J then return true end
    if C.flat(S.c[1] - J):length() <= C.flat(S.c[S.n] - J):length() then return not (i == 1 and t < 0.0) end
    return not (i == S.n - 1 and t > 1.0)
end

local function outerOf(S, side)
    local l = {}
    for i = 1, S.n do l[i] = S.c[i] + S.s[i] * (side * S.w[i]) end
    return l
end

local function crossOf(l1, l2)
    for i = 1, #l1 - 1 do
        for j = 1, #l2 - 1 do
            local a, b, c, d     = l1[i], l1[i + 1], l2[j], l2[j + 1]
            local rx, ry, sx, sy = b.x - a.x, b.y - a.y, d.x - c.x, d.y - c.y
            local den            = rx * sy - ry * sx
            if math.abs(den) > 1e-12 then
                local t = ((c.x - a.x) * sy - (c.y - a.y) * sx) / den
                local u = ((c.x - a.x) * ry - (c.y - a.y) * rx) / den
                if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0 then
                    return vec3(a.x + rx * t, a.y + ry * t, 0), C.flat(b - a):normalized(), C.flat(d - c):normalized()
                end
            end
        end
    end
    return nil
end

local function cornersOf(lk)
    local out = {}
    for _, bs in ipairs({-1, 1}) do
        local best = nil
        for _, ms in ipairs({-1, 1}) do
            local X, dm, db = crossOf(outerOf(lk.mS, ms), outerOf(lk.bS, bs))
            if X and (not best or C.flat(X - lk.J):length() < C.flat(best.X - lk.J):length()) then best = {X = X, dm = dm, db = db} end
        end
        if best and not (lk.gore and inside(lk.gore.area, best.X.x, best.X.y)) then
            local X, dm, db = best.X, best.dm, best.db
            if onDeck(lk.bS, X + dm, lk.J) then dm = -dm end
            if onDeck(lk.mS, X + db) then db = -db end
            local th = math.acos(math.max(-1.0, math.min(1.0, dm:dot(db))))
            if th > math.rad(5.0) and th < math.rad(175.0) then
                local t = filletR / math.tan(th / 2.0)
                local R = filletR
                if t > filletMax then t, R = filletMax, filletMax * math.tan(th / 2.0) end
                local bis = (dm + db):normalized()
                out[#out + 1] = {X = X, t = t, R = R, T1 = X + dm * t, T2 = X + db * t, c = X + bis * (R / math.sin(th / 2.0)), dm = dm, db = db}
            end
        end
    end
    return out
end

local function linkOf(mainId, branchId, J, style, kind)
    local mS = edgesOf(mainId)
    C.bgPause()
    local bS = edgesOf(branchId)
    C.bgPause()
    if not (mS and bS) then return nil end
    local key = table.concat({tostring(mS), tostring(bS), string.format("%.3f,%.3f", J.x, J.y), tostring(style), tostring(kind)}, "|")
    local hit = linkCache[key]
    if hit then return hit end
    local mArea = areaOf(quadsNear(mS, J, near))
    local bArea = areaOf(quadsNear(bS, J, near))
    if not (mArea and bArea) then return nil end
    local tab, sOf, hmax, behind, s0 = seamOf(mS, bS, J, mArea)
    C.bgPause()
    if #tab == 0 then return nil end
    local far = 0.0
    for _, e in ipairs(tab) do far = math.max(far, C.flat(e.p - J):length()) end
    mArea             = areaOf(quadsNear(mS, J, far + 15.0)) or mArea
    local level       = not (kind == "bridge" and style == "one")
    local D0, G0, len = 0.0, 0.0, 0.0
    for _, e in ipairs(tab) do
        if math.abs(e.x) <= hmax and level then D0, G0 = math.max(D0, math.abs(e.D0)), math.max(G0, math.abs(e.G0)) end
        if math.abs(e.x) <= hmax and not level then D0, G0 = math.max(D0, math.abs(e.D)), math.max(G0, math.abs(e.G)) end
    end
    for i = 2, bS.n do len = len + C.flat(bS.c[i] - bS.c[i - 1]):length() end
    local L = math.max(blendMin, math.min(blendMax, blendMin + 30.0 * D0 + 100.0 * G0))
    L       = math.max(5.0, math.min(L, len * 0.8))
    hit     = {mS = mS, bS = bS, mArea = mArea, bArea = bArea, L = L, J = J, tab = tab, sOf = sOf, behind = behind, s0 = s0, level = level}
    if kind == "bridge" and style == "one" then
        local lift = lifter(hit)
        hit.gore   = goreOf(mS, bS, J, mArea, function(p) return heightAt(bS, p) + lift(p.x, p.y) end)
    end
    if kind == "bridge" then hit.corners = cornersOf(hit) end
    linkCache[key] = hit
    return hit
end

-- =============================================================================
-- BENDS
-- =============================================================================

local function mid(a, b)
    local nx, ny, nz = a.nx + b.nx, a.ny + b.ny, a.nz + b.nz
    local l          = math.sqrt(nx * nx + ny * ny + nz * nz)
    if l < 1e-9 then nx, ny, nz, l = a.nx, a.ny, a.nz, 1.0 end
    return {x = (a.x + b.x) * 0.5, y = (a.y + b.y) * 0.5, z = (a.z + b.z) * 0.5, nx = nx / l, ny = ny / l, nz = nz / l, u = (a.u + b.u) * 0.5, v = (a.v + b.v) * 0.5}
end

local function finer(tris, want)
    local ids, next = {}, 0
    for ti, t in ipairs(tris) do
        if ti % 256 == 0 then C.bgPause() end
        for _, p in ipairs(t) do
            if not p.pid then
                local k = string.format("%.5f,%.5f,%.5f", p.x, p.y, p.z)
                local v = ids[k]
                if not v then
                    next = next + 1
                    v    = next
                    ids[k] = v
                end
                p.pid = v
            end
        end
    end
    local cut = {}
    local function split(a, b)
        local k = (a.pid < b.pid) and (a.pid * 16777216 + b.pid) or (b.pid * 16777216 + a.pid)
        local m = cut[k]
        if m == nil then
            if b.x < a.x or (b.x == a.x and (b.y < a.y or (b.y == a.y and b.z < a.z))) then a, b = b, a end
            m = want(a, b) and mid(a, b) or false
            if m then
                next  = next + 1
                m.pid = next
            end
            cut[k] = m
        end
        return m or nil
    end
    for _ = 1, 14 do
        local any = false
        local out = {}
        for ti, t in ipairs(tris) do
            if ti % 256 == 0 then C.bgPause() end
            local A, B, Cc   = t[1], t[2], t[3]
            local m1, m2, m3 = split(A, B), split(B, Cc), split(Cc, A)
            if not (m1 or m2 or m3) then
                out[#out + 1] = t
            else
                any     = true
                local o = #out
                if m1 and m2 and m3 then
                    out[o + 1], out[o + 2], out[o + 3], out[o + 4] = {A, m1, m3}, {m1, B, m2}, {m3, m2, Cc}, {m1, m2, m3}
                elseif m1 and m2 then
                    out[o + 1], out[o + 2], out[o + 3] = {m1, B, m2}, {A, m1, m2}, {A, m2, Cc}
                elseif m2 and m3 then
                    out[o + 1], out[o + 2], out[o + 3] = {m2, Cc, m3}, {B, m2, m3}, {B, m3, A}
                elseif m3 and m1 then
                    out[o + 1], out[o + 2], out[o + 3] = {m3, A, m1}, {Cc, m3, m1}, {Cc, m1, B}
                elseif m1 then
                    out[o + 1], out[o + 2] = {A, m1, Cc}, {m1, B, Cc}
                elseif m2 then
                    out[o + 1], out[o + 2] = {B, m2, A}, {m2, Cc, A}
                else
                    out[o + 1], out[o + 2] = {Cc, m3, B}, {m3, A, B}
                end
            end
        end
        tris = out
        if not any then break end
    end
    return tris
end

local function closeUp(soups)
    local grid = {}
    local function key(x, y) return math.floor(x / 2.0) * 1000003 + math.floor(y / 2.0) end
    for _, tris in ipairs(soups) do
        for _, t in ipairs(tris) do
            for _, p in ipairs(t) do
                local k = key(p.x, p.y)
                grid[k] = grid[k] or {}
                local g = grid[k]
                g[#g + 1] = p
            end
        end
    end
    local function on(a, b)
        local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
        local l2         = dx * dx + dy * dy + dz * dz
        local out        = {}
        if l2 < 1e-10 then return out end
        for gx = math.floor(math.min(a.x, b.x) / 2.0), math.floor(math.max(a.x, b.x) / 2.0) do
            for gy = math.floor(math.min(a.y, b.y) / 2.0), math.floor(math.max(a.y, b.y) / 2.0) do
                for _, p in ipairs(grid[gx * 1000003 + gy] or {}) do
                    local t = ((p.x - a.x) * dx + (p.y - a.y) * dy + (p.z - a.z) * dz) / l2
                    if t > 1e-6 and t < 1 - 1e-6 then
                        local fx, fy, fz = a.x + dx * t - p.x, a.y + dy * t - p.y, a.z + dz * t - p.z
                        if fx * fx + fy * fy + fz * fz < 1e-10 then
                            local dup = false
                            for _, q in ipairs(out) do
                                if math.abs(q.t - t) < 1e-7 then dup = true end
                            end
                            if not dup then out[#out + 1] = {t = t, p = p} end
                        end
                    end
                end
            end
        end
        table.sort(out, function(u, v) return u.t < v.t end)
        return out
    end
    for si, tris in ipairs(soups) do
        local list = {}
        for ti, t in ipairs(tris) do
            if ti % 256 == 0 then C.bgPause() end
            local ring, extra = {}, false
            for k = 1, 3 do
                local a, b = t[k], t[k % 3 + 1]
                ring[#ring + 1] = a
                for _, q in ipairs(on(a, b)) do
                    local f = q.t
                    ring[#ring + 1] = {x = q.p.x, y = q.p.y, z = q.p.z, nx = a.nx + (b.nx - a.nx) * f, ny = a.ny + (b.ny - a.ny) * f, nz = a.nz + (b.nz - a.nz) * f,
                                       u = a.u + (b.u - a.u) * f, v = a.v + (b.v - a.v) * f}
                    extra = true
                end
            end
            if extra then
                local c = {x = 0, y = 0, z = 0, nx = 0, ny = 0, nz = 0, u = 0, v = 0}
                for _, p in ipairs({t[1], t[2], t[3]}) do
                    for _, f in ipairs({"x", "y", "z", "nx", "ny", "nz", "u", "v"}) do c[f] = c[f] + p[f] / 3.0 end
                end
                for k = 1, #ring do list[#list + 1] = {ring[k], ring[k % #ring + 1], c} end
            else
                list[#list + 1] = t
            end
        end
        soups[si] = list
    end
    return soups
end

local function soupOf(sm)
    local tris   = {}
    local corner = require("editor/mage/modules/Overlap").corner
    for k = 1, #sm.faces - 2, 3 do tris[#tris + 1] = {corner(sm, sm.faces[k]), corner(sm, sm.faces[k + 1]), corner(sm, sm.faces[k + 2])} end
    return tris
end

local function meshOf(sm, tris)
    local out = {verts = {}, faces = {}, normals = {}, uvs = {}}
    if sm.gore or sm.fillet then
        for _, t in ipairs(tris) do
            local a, b, c = t[1], t[2], t[3]
            local cx      = (b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y)
            local cy      = (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)
            local cz      = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            if cx * a.nx + cy * a.ny + cz * a.nz > 0 then t[2], t[3] = c, b end
        end
    end
    for k, v in pairs(sm) do
        if out[k] == nil and k ~= "_nv" and k ~= "_nn" and k ~= "_nu" then out[k] = v end
    end
    for ti, t in ipairs(tris) do
        if ti % 512 == 0 then C.bgPause() end
        for _, p in ipairs(t) do
            local i = #out.verts
            out.verts[i + 1]   = {x = p.x, y = p.y, z = p.z}
            out.normals[i + 1] = {x = p.nx, y = p.ny, z = p.nz}
            out.uvs[i + 1]     = {u = p.u, v = p.v}
            out.faces[#out.faces + 1] = {v = i, n = i, u = i}
        end
    end
    out._nv, out._nn, out._nu = #out.verts, #out.normals, #out.uvs
    return out
end

local function seamZ(lk, x, y)
    local d, ez = edgeNear(lk.mS, vec3(x, y, 0), 1)
    if d < seamTol then return ez end
    return nil
end

local function bend(p, lift, lk, drive)
    local h  = 0.05
    local l0 = lift(p.x, p.y)
    local gx = (lift(p.x + h, p.y) - l0) / h
    local gy = (lift(p.x, p.y + h) - l0) / h
    local z  = p.z + l0
    if drive then z = seamZ(lk, p.x, p.y) or z end
    local nx, ny, nz = p.nx - gx * p.nz, p.ny - gy * p.nz, p.nz
    local l          = math.sqrt(nx * nx + ny * ny + nz * nz)
    if l > 1e-9 then nx, ny, nz = nx / l, ny / l, nz / l end
    return {x = p.x, y = p.y, z = z, nx = nx, ny = ny, nz = nz, u = p.u, v = p.v}
end

local function keepFields(c, sm)
    for k, v in pairs(sm) do
        if c[k] == nil then c[k] = v end
    end
    return c
end

local function part(sm, pred)
    local a, b = {}, {}
    local f    = sm.faces
    for k = 1, #f - 2, 3 do
        local p1, p2, p3 = sm.verts[f[k].v + 1], sm.verts[f[k + 1].v + 1], sm.verts[f[k + 2].v + 1]
        local dst        = pred(p1, p2, p3) and a or b
        dst[#dst + 1], dst[#dst + 2], dst[#dst + 3] = f[k], f[k + 1], f[k + 2]
    end
    if #a == 0 then return nil end
    local function make(fs)
        local o = {}
        for k, v in pairs(sm) do o[k] = v end
        o.faces = fs
        return o
    end
    return make(a), make(b)
end

local function compact(sm)
    local o = {}
    for k, v in pairs(sm) do o[k] = v end
    local vm, nm, um                   = {}, {}, {}
    o.verts, o.normals, o.uvs, o.faces = {}, {}, {}, {}
    for _, f in ipairs(sm.faces) do
        local v, n, u = vm[f.v], nm[f.n], um[f.u]
        if not v then
            o.verts[#o.verts + 1] = sm.verts[f.v + 1]
            v, vm[f.v] = #o.verts - 1, #o.verts - 1
        end
        if not n then
            o.normals[#o.normals + 1] = sm.normals[f.n + 1]
            n, nm[f.n] = #o.normals - 1, #o.normals - 1
        end
        if not u then
            o.uvs[#o.uvs + 1] = sm.uvs[f.u + 1]
            u, um[f.u] = #o.uvs - 1, #o.uvs - 1
        end
        o.faces[#o.faces + 1] = {v = v, n = n, u = u}
    end
    o._nv, o._nn, o._nu = #o.verts, #o.normals, #o.uvs
    return o
end

local function cutWhere(meshes, area, which, pred)
    if not area then return meshes end
    local O   = require("editor/mage/modules/Overlap")
    local out = {}
    for _, sm in ipairs(meshes) do
        local w, rest = nil, nil
        if not sm.module and which(sm) then
            if pred then
                w, rest = part(sm, pred)
            else
                w, rest = sm, {faces = {}}
            end
        end
        if w then
            if #rest.faces > 0 then out[#out + 1] = rest end
            local c = keepFields(O.cutArea(w, area, 0.0), sm)
            if #c.faces > 0 then out[#out + 1] = c end
            C.bgPause()
        else
            out[#out + 1] = sm
        end
    end
    return out
end

local function any() return true end
local function solid(sm) return not sm.drive end

-- =============================================================================
-- READING
-- =============================================================================

local function prepareNow(road)
    local u    = road.id and Store.unit(road.id)
    local list = u and entries(u)
    if not list or #list == 0 then return end
    local ps, ws = path(u)
    if not ps then return end
    local quads, sig  = {}, {}
    local mouth, open = {}, {}
    local edges       = {}
    local tunnel      = road.kind == "tunnel"
    road.jointWins    = {}
    road.jointLinks   = {}
    for _, j in ipairs(list) do
        local pu, pid = unitOf(j[3])
        local qs, qw  = nil, nil
        if pu then qs, qw = path(pu) end
        if qs then
            local J      = vec3(j[1], j[2], 0)
            local fi     = nearest(ps, J)
            local qi     = nearest(qs, J)
            local d1, r1 = dirAt(ps, J)
            local d2, r2 = dirAt(qs, J)
            local sin    = math.max(0.2, math.sqrt(math.max(0.0, 1.0 - d1:dot(d2) ^ 2)))
            local reachR = (ws[fi] / 2.0 + qw[qi] / 2.0) / sin + reach
            local style  = styleOf(j, r1, r2) or (angled(d1, d2) and "two" or "one")
            if r1 == "end" and r2 == "mid" then
                road.jointLinks[#road.jointLinks + 1] = {role = "branch", other = pid, J = J, style = style, reach = reachR}
            else
                for _, q in ipairs(ribbon(qs, qw, J, reachR)) do
                    quads[#quads + 1] = q
                    if r1 == "mid" then mouth[#mouth + 1] = q end
                end
                if r1 == "mid" then
                    road.jointWins[j[3]] = true
                    for _, q in ipairs(bands(ps, ws, J, reachR)) do edges[#edges + 1] = q end
                    road.jointLinks[#road.jointLinks + 1] = {role = "main", other = pid, J = J, style = style, reach = reachR}
                else
                    road.jointLoose = true
                end
                if r1 ~= "mid" and tunnel then
                    local pw = {}
                    for i = 1, #qw do pw[i] = passOf(pu) end
                    for _, q in ipairs(ribbon(qs, pw, J, reachR)) do open[#open + 1] = q end
                end
            end
            if tunnel and r1 == "end" then
                road.portalEnds = road.portalEnds or {}
                road.portalEnds[(nearest(ps, J) == 1) and "start" or "end"] = true
            end
            sig[#sig + 1] = string.format("%.3f,%.3f,%s,%s", j[1], j[2], j[3], style)
            for i, p in ipairs(qs) do
                if C.flat(p - J):length() < 80.0 then sig[#sig + 1] = string.format("%.2f,%.2f,%.2f,%.2f", p.x, p.y, p.z, qw[i]) end
            end
            sig[#sig + 1] = keyOf(pu)
        end
    end
    road.jointPath = {ps = ps, ws = ws}
    road.jointArea = areaOf(quads)
    local lips     = {}
    for _, m in ipairs(mouth) do
        for _, e in ipairs(edges) do
            local c = clip(m, e)
            if #c >= 3 then lips[#lips + 1] = c end
        end
    end
    road.jointMouth = areaOf(lips)
    road.mouthQuads = mouth
    if tunnel then road.tunnelOpen, road.tunnelPass = areaOf(open), passOf(u) / 2.0 end
    road.jointSig = table.concat(sig, ";")
    if #road.jointLinks > 0 then road.jointRefine = true else road.jointLinks = nil end
    local depth = 0.0
    for _, n in ipairs(u.nodes) do depth = depth + n[5] / #u.nodes end
    road.jointDepth = depth
    if road.jointArea then
        local A        = road.jointArea
        road.jointRail = function(p) return inside(A, p.x, p.y) end
    end
end

local prepared   = {}
local jointField = {"jointWins", "jointPath", "jointArea", "jointMouth", "mouthQuads", "tunnelOpen", "tunnelPass", "jointSig", "jointRefine", "jointLoose", "jointDepth", "jointRail"}

local function sigOf(kind, u)
    local sig = {tostring(kind), keyOf(u)}
    for _, j in ipairs(entries(u)) do
        local pu = unitOf(j[3])
        sig[#sig + 1] = pu and keyOf(pu) or "-"
    end
    return table.concat(sig, "\n")
end

local function prepare(road)
    if bare or not road.id then return end
    local u = Store.unit(road.id)
    if not u then return end
    local sig = sigOf(road.kind, u)
    local hit = prepared[road.id]
    if not (hit and hit.sig == sig) then
        local out = {id = road.id, kind = road.kind}
        prepareNow(out)
        hit = {sig = sig, out = out}
        prepared[road.id] = hit
    end
    local out = hit.out
    for _, f in ipairs(jointField) do
        if out[f] ~= nil then road[f] = out[f] end
    end
    if out.jointWins then
        road.jointWins = {}
        for k, v in pairs(out.jointWins) do road.jointWins[k] = v end
    end
    if out.jointLinks then
        road.jointLinks = {}
        for i, l in ipairs(out.jointLinks) do road.jointLinks[i] = {role = l.role, other = l.other, J = l.J, style = l.style, reach = l.reach} end
    end
    if out.portalEnds and road.windows then
        road.windows.portalOff = road.windows.portalOff or {}
        for k in pairs(out.portalEnds) do road.windows.portalOff[k] = true end
    end
end

-- =============================================================================
-- BUILDING IT
-- =============================================================================

local function refine(road)
    if bare or road.light or not road.jointLinks then return end
    local areas = {}
    for _, l in ipairs(road.jointLinks) do
        local mainId   = (l.role == "main") and road.id or l.other
        local branchId = (l.role == "main") and l.other or road.id
        l.link         = mainId and branchId and linkOf(mainId, branchId, l.J, l.style, road.kind) or nil
        if l.link then
            if l.role == "branch" then areas[#areas + 1], areas[#areas + 2] = l.link.mArea, l.link.behind end
            if l.link.gore then areas[#areas + 1] = l.link.gore.area end
        else
            road.jointLoose = true
        end
    end
    if road.jointLoose then areas[#areas + 1] = road.jointArea end
    road.jointRail = function(p)
        for _, a in pairs(areas) do
            if inside(a, p.x, p.y) then return true end
        end
        for _, l in ipairs(road.jointLinks) do
            local lk = l.link
            if lk and C.flat(p - lk.J):length() <= l.reach then
                if l.role == "main" and onDeck(lk.bS, p, lk.J) then return true end
            end
            for _, k in ipairs(lk and lk.corners or {}) do
                if C.flat(p - k.X):length() < k.t then return true end
            end
        end
        return false
    end
end

local function goreLook(road)
    local d     = road.deck
    local looks = d and d.looks
    local surf  = looks and ((d.surface == "concrete") and looks.concrete or looks.asphalt)
    local ws    = G.mr.styleFor(road.wall, "wall")
    local ts    = G.mr.styleFor(road.walk, "wall")
    local tm    = (surf and surf.mat) or (ts and ts.material) or (ws and ws.material)
    if not tm then return nil end
    return {top = tm, side = (ws and ws.material) or tm, u = surf and surf.u or 4.0, v = surf and surf.v or 4.0}
end

local function goreSoups(lk, look)
    local P = lk.gore.pairs
    local function base(p)
        local db, bz = edgeNear(lk.bS, p, 1)
        if db < 1e-3 and bz then return bz end
        local dm, mz = edgeNear(lk.mS, p, 1)
        if dm < 1e-3 and mz then return mz end
        return heightAt(lk.bS, p)
    end
    local function at(p, under)
        return {x = p.x, y = p.y, z = base(p), nx = 0, ny = 0, nz = under and -1 or 1, u = p.x / look.u, v = p.y / look.v}
    end
    local up, down = {}, {}
    for k = 1, #P - 1 do
        local a, b = P[k], P[k + 1]
        for _, t in ipairs({{a.a, a.e, b.e}, {a.a, b.e, b.a}}) do
            local sv = (t[2].x - t[1].x) * (t[3].y - t[1].y) - (t[2].y - t[1].y) * (t[3].x - t[1].x)
            if math.abs(sv) > 1e-9 then
                local q = (sv > 0) and t or {t[1], t[3], t[2]}
                up[#up + 1]     = {at(q[1]), at(q[2]), at(q[3])}
                down[#down + 1] = {at(q[1], true), at(q[3], true), at(q[2], true)}
            end
        end
    end
    return up, down
end

local function goreTop(lk, lift)
    return function(x, y)
        local sz = seamZ(lk, x, y)
        if sz then return sz end
        local p  = vec3(x, y, 0)
        local dm = edgeNear(lk.mS, p, 2)
        local db = edgeNear(lk.bS, p, 2)
        local w  = smooth(dm / math.max(1e-6, dm + db))
        return (1.0 - w) * heightAt(lk.mS, p) + w * (heightAt(lk.bS, p) + lift(x, y))
    end
end

local function goreSet(lk, lift, tris, under, depth)
    local top = goreTop(lk, lift)
    local h   = 0.05
    for _, t in ipairs(tris) do
        for k, p in ipairs(t) do
            local z
            if (edgeNear(lk.mS, vec3(p.x, p.y, 0), 1)) < seamTol then
                z = seamZ(lk, p.x, p.y)
            elseif (edgeNear(lk.bS, vec3(p.x, p.y, 0), 1)) < 1e-3 then
                z = p.z + lift(p.x, p.y)
            else
                z = top(p.x, p.y)
            end
            local gx = (top(p.x + h, p.y) - top(p.x - h, p.y)) / (2.0 * h)
            local gy = (top(p.x, p.y + h) - top(p.x, p.y - h)) / (2.0 * h)
            local n  = vec3(-gx, -gy, 1.0):normalized()
            if under then n = -n end
            t[k] = {x = p.x, y = p.y, z = z - (under and depth or 0.0), nx = n.x, ny = n.y, nz = n.z, u = p.u, v = p.v}
        end
    end
    return tris
end

local function goreEnd(lk, lift, look, depth)
    local P   = lk.gore.pairs
    local top = goreTop(lk, lift)
    local z   = P[#P]
    local o   = C.flat(z.e - P[#P - 1].e)
    if o:length() < 1e-9 then return nil end
    o            = o:normalized()
    local ta, te = top(z.a.x, z.a.y), top(z.e.x, z.e.y)
    local function F(p, hz) return {x = p.x, y = p.y, z = hz, nx = o.x, ny = o.y, nz = 0, u = (p.x + p.y) / 4.0, v = hz / 4.0} end
    local q = {F(z.e, te), F(z.a, ta), F(z.a, ta - depth), F(z.e, te - depth)}
    local n = vec3(q[2].x - q[1].x, q[2].y - q[1].y, q[2].z - q[1].z):cross(vec3(q[3].x - q[1].x, q[3].y - q[1].y, q[3].z - q[1].z))
    if n:dot(o) < 0 then q = {q[2], q[1], q[4], q[3]} end
    return meshOf({material = look.side, gore = true}, {{q[1], q[2], q[3]}, {q[1], q[3], q[4]}})
end

local function filletSide(k, p)
    local rx, ry = p.x - k.X.x, p.y - k.X.y
    return math.abs(rx * k.dm.y - ry * k.dm.x), math.abs(rx * k.db.y - ry * k.db.x), rx * k.dm.x + ry * k.dm.y, rx * k.db.x + ry * k.db.y
end

local function filletSoup(lk, k, soups, look)
    local own = {}
    for _, tris in ipairs(soups) do
        for _, t in ipairs(tris) do
            for _, p in ipairs(t) do
                local _, dB, _, tb = filletSide(k, p)
                if dB < 1e-3 and tb > 1e-3 and tb < k.t - 1e-3 then
                    local key = math.floor(tb * 1e4 + 0.5)
                    if not own[key] or p.z > own[key].z then own[key] = {x = p.x, y = p.y, z = p.z, t = tb} end
                end
            end
        end
    end
    local bs = {}
    for _, q in pairs(own) do bs[#bs + 1] = q end
    table.sort(bs, function(a, b) return a.t < b.t end)
    local function edgeZ(t)
        if #bs == 0 then return heightAt(lk.bS, k.X + k.db * t) - lk.bS.up end
        if #bs == 1 then return bs[1].z end
        local a, b = bs[1], bs[2]
        for q = 2, #bs do
            a, b = bs[q - 1], bs[q]
            if t <= b.t then break end
        end
        return a.z + (b.z - a.z) * (t - a.t) / math.max(1e-9, b.t - a.t)
    end
    local function V(p, z, mark) return {x = p.x, y = p.y, z = z or 0.0, nx = 0, ny = 0, nz = 1, u = p.x / look.u, v = p.y / look.v, own = mark} end
    local ms = {}
    for _, side in ipairs({-1, 1}) do
        for i = 1, lk.mS.n do
            local q         = lk.mS.c[i] + lk.mS.s[i] * (side * lk.mS.w[i])
            local dM, _, tm = filletSide(k, q)
            if dM < 1e-3 and tm > 1e-3 and tm < k.t - 1e-3 then ms[#ms + 1] = {p = q, t = tm} end
        end
    end
    table.sort(ms, function(a, b) return a.t < b.t end)
    local a1 = math.atan2(k.T1.y - k.c.y, k.T1.x - k.c.x)
    local a2 = math.atan2(k.T2.y - k.c.y, k.T2.x - k.c.x)
    local da = a2 - a1
    if da > math.pi then da = da - 2.0 * math.pi elseif da < -math.pi then da = da + 2.0 * math.pi end
    local arc = {V(k.T1)}
    for i = 1, filletArc - 1 do
        local a = a1 + da * i / filletArc
        arc[#arc + 1] = V(vec3(k.c.x + k.R * math.cos(a), k.c.y + k.R * math.sin(a), 0))
    end
    arc[#arc + 1] = V(k.T2, edgeZ(k.t), true)
    k.arc, k.edgeZ = arc, edgeZ
    local X        = V(k.X)
    local tris     = {}
    local first    = {X}
    for _, m in ipairs(ms) do first[#first + 1] = V(m.p) end
    first[#first + 1] = arc[1]
    for q = 1, #first - 1 do tris[#tris + 1] = {arc[2], first[q], first[q + 1]} end
    for i = 2, #arc - 2 do tris[#tris + 1] = {X, arc[i], arc[i + 1]} end
    local last = {arc[#arc]}
    for q = #bs, 1, -1 do last[#last + 1] = V(bs[q], bs[q].z, true) end
    last[#last + 1] = X
    for q = 1, #last - 1 do tris[#tris + 1] = {arc[#arc - 1], last[q], last[q + 1]} end
    return tris
end

local function filletZ(lk, lift, k)
    return function(p)
        local dM, dB, _, tb = filletSide(k, p)
        local q             = vec3(p.x, p.y, 0)
        local zM            = heightAt(lk.mS, q) - lk.mS.up
        if dM < 1e-3 then return zM end
        if dB < 1e-3 then return k.edgeZ(tb) + lift(p.x, p.y) end
        local zB = heightAt(lk.bS, q) - lk.bS.up + lift(p.x, p.y)
        local w  = dM / math.max(1e-9, dM + dB)
        return (1.0 - w) * zM + w * zB
    end
end

local function filletDone(road, lk, lift, k, look, depth, tris)
    local top = filletZ(lk, lift, k)
    local h   = 0.05
    local function plain(x, y) return top({x = x, y = y}) end
    for _, t in ipairs(tris) do
        for q, p in ipairs(t) do
            local z  = top(p)
            local gx = (plain(p.x + h, p.y) - plain(p.x - h, p.y)) / (2.0 * h)
            local gy = (plain(p.x, p.y + h) - plain(p.x, p.y - h)) / (2.0 * h)
            local n  = vec3(-gx, -gy, 1.0):normalized()
            t[q]     = {x = p.x, y = p.y, z = z, nx = n.x, ny = n.y, nz = n.z, u = p.u, v = p.v}
        end
    end
    local bots, sides, seen = {}, {}, {}
    local function key(a, b)
        local ka = math.floor(a.x * 1e3 + 0.5) * 4194304 + math.floor(a.y * 1e3 + 0.5)
        local kb = math.floor(b.x * 1e3 + 0.5) * 4194304 + math.floor(b.y * 1e3 + 0.5)
        return (ka < kb) and (ka .. "|" .. kb) or (kb .. "|" .. ka)
    end
    for _, t in ipairs(tris) do
        for q = 1, 3 do
            local e = key(t[q], t[q % 3 + 1])
            seen[e] = (seen[e] or 0) + 1
        end
    end
    local function low(p, n) return {x = p.x, y = p.y, z = p.z - depth, nx = n.x, ny = n.y, nz = n.z, u = p.u, v = p.v} end
    local function hi(p, n) return {x = p.x, y = p.y, z = p.z, nx = n.x, ny = n.y, nz = n.z, u = p.u, v = p.v} end
    for _, t in ipairs(tris) do
        local d = vec3(0, 0, -1)
        bots[#bots + 1] = {low(t[1], d), low(t[3], d), low(t[2], d)}
        for q = 1, 3 do
            local a, b = t[q], t[q % 3 + 1]
            if seen[key(a, b)] == 1 then
                local mid    = {x = (a.x + b.x) * 0.5, y = (a.y + b.y) * 0.5}
                local dM, dB = filletSide(k, mid)
                if dM > 1e-3 and dB > 1e-3 then
                    local n = C.flat(k.c - vec3(mid.x, mid.y, 0)):normalized()
                    sides[#sides + 1], sides[#sides + 2] = {hi(a, n), hi(b, n), low(b, n)}, {hi(a, n), low(b, n), low(a, n)}
                end
            end
        end
    end
    local out  = {meshOf({material = look.side, fillet = true}, tris), meshOf({material = look.side, fillet = true}, bots), meshOf({material = look.side, fillet = true}, sides)}
    local feat = nil
    for _, f in ipairs(G.features) do
        if f.key == "bridge" then feat = f end
    end
    if not (feat and road.bridge == true) then return out end
    local dims = {}
    for key2, v in pairs(G.featureDims(feat, road.bridgeDims) or {}) do dims[key2] = v end
    dims.sides                      = 1
    local stations, dists, tangents = {}, {}, {}
    local a1                        = math.atan2(k.T1.y - k.c.y, k.T1.x - k.c.x)
    local a2                        = math.atan2(k.T2.y - k.c.y, k.T2.x - k.c.x)
    local da                        = a2 - a1
    if da > math.pi then da = da - 2.0 * math.pi elseif da < -math.pi then da = da + 2.0 * math.pi end
    local arc = {}
    for i, q in ipairs(k.arc) do arc[i] = vec3(q.x, q.y, top(q)) end
    for i, p in ipairs(arc) do
        local o     = C.flat(p - k.c):normalized()
        stations[i] = {top = {p, p}, side = o, down = vec3(0, 0, -1), chamfer = 0.0, s = 0.0}
        tangents[i] = vec3(-o.y, o.x, 0) * ((da > 0) and 1.0 or -1.0)
        dists[i]    = (i == 1) and 0.0 or dists[i - 1] + (p - arc[i - 1]):length()
        stations[i].s = dists[i]
    end
    local wall = G.newSubmesh(look.side)
    for _, sm in ipairs(feat.build(stations, dists, tangents, wall, #arc, dims, setmetatable({jointRail = false}, {__index = road})) or {}) do out[#out + 1] = sm end
    if #wall.faces > 0 then out[#out + 1] = wall end
    return out
end

local function asBranch(road, meshes, lk)
    meshes = cutWhere(cutWhere(meshes, lk.mArea, any), lk.behind, any)
    if lk.gore then meshes = cutWhere(meshes, lk.gore.area, solid) end
    local lift = lifter(lk)
    local zg   = zoneOf(lk)
    local function zone(x, y) return zg.cells[math.floor(x / zoneCell) * 1000003 + math.floor(y / zoneCell)] == true end
    local function want(a, b)
        local l2 = (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2
        if l2 <= piece * piece then return false end
        if not (zone((a.x + b.x) * 0.5, (a.y + b.y) * 0.5) or zone(a.x, a.y) or zone(b.x, b.y)) then return false end
        if l2 > pieceMax * pieceMax then return true end
        local la, lb = lift(a.x, a.y), lift(b.x, b.y)
        for _, t in ipairs({0.25, 0.5, 0.75}) do
            if math.abs(lift(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t) - (la + (lb - la) * t)) > bendTol then return true end
        end
        return false
    end
    local function near(t)
        local B = zg.box
        return not (math.max(t[1].x, t[2].x, t[3].x) < B.lx or math.min(t[1].x, t[2].x, t[3].x) > B.hx
                    or math.max(t[1].y, t[2].y, t[3].y) < B.ly or math.min(t[1].y, t[2].y, t[3].y) > B.hy)
    end
    local out, work, soups = {}, {}, {}
    for _, sm in ipairs(meshes) do
        if not sm.module then
            local w, rest = part(sm, function(p1, p2, p3) return near({p1, p2, p3}) end)
            if w then
                if #rest.faces > 0 then out[#out + 1] = compact(rest) end
                work[#work + 1]   = sm
                soups[#soups + 1] = soupOf(w)
            else
                out[#out + 1] = sm
            end
        end
    end
    local look  = lk.gore and goreLook(road)
    local depth = road.jointDepth or 1.0
    if look then
        local up, down = goreSoups(lk, look)
        work[#work + 1], soups[#soups + 1] = {material = look.top, drive = true, gore = "top"}, up
        work[#work + 1], soups[#soups + 1] = {material = look.side, gore = "under"}, down
    end
    local fl = lk.corners and #lk.corners > 0 and goreLook(road)
    for _, c in ipairs(fl and lk.corners or {}) do
        local tris = filletSoup(lk, c, soups, fl)
        work[#work + 1], soups[#soups + 1] = {material = fl.side, fillet = c}, tris
    end
    C.bgPause()
    closeUp(soups)
    for k, sm in ipairs(work) do
        C.bgPause()
        local tris = finer(soups[k], sm.gore and function(a, b) return want(a, b) or gorePiece * gorePiece < (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 and not ((edgeNear(lk.bS, vec3(a.x, a.y, 0), 1)) < 1e-3 and (edgeNear(lk.bS, vec3(b.x, b.y, 0), 1)) < 1e-3) end or want)
        if sm.fillet then
            for _, m in ipairs(filletDone(road, lk, lift, sm.fillet, fl, depth, tris)) do out[#out + 1] = m end
            tris = {}
        elseif sm.gore then
            goreSet(lk, lift, tris, sm.gore == "under", depth)
            sm.gore = true
        else
            local drive = sm.drive and not sm.lines
            for ti, t in ipairs(tris) do
                if ti % 256 == 0 then C.bgPause() end
                for q = 1, 3 do t[q] = bend(t[q], lift, lk, drive) end
            end
        end
        C.bgPause()
        if #tris > 0 then out[#out + 1] = meshOf(sm, tris) end
        C.bgPause()
    end
    if look then
        local e = goreEnd(lk, lift, look, depth)
        if e then out[#out + 1] = e end
    end
    for _, sm in ipairs(meshes) do
        if sm.module then
            local nv, moved = {}, false
            for i, v in ipairs(sm.verts) do
                local dz = lift(v.x, v.y)
                if dz ~= 0.0 then moved = true end
                nv[i] = {x = v.x, y = v.y, z = v.z + dz}
            end
            if moved then
                local o = {}
                for k, v in pairs(sm) do o[k] = v end
                o.verts       = nv
                out[#out + 1] = o
            else
                out[#out + 1] = sm
            end
        end
    end
    return out
end

local function asMain(meshes, lk)
    if lk.gore then meshes = cutWhere(meshes, lk.gore.area, solid) end
    local S = lk.mS
    if not (S.x0 and S.x1) then return meshes end
    return cutWhere(meshes, lk.bArea, function(sm) return sm.lines end, function(p1, p2, p3)
        local _, x = heightAt(S, vec3((p1.x + p2.x + p3.x) / 3.0, (p1.y + p2.y + p3.y) / 3.0, 0))
        return x <= S.x0 + lineBand or x >= S.x1 - lineBand
    end)
end

local function finishTunnel(road, meshes)
    local J    = road.jointPath
    local half = road.tunnelPass
    local function wallsOf(area)
        return cutWhere(meshes, area, any, function(p1, p2, p3)
            if not area or math.max(p1.x, p2.x, p3.x) < area.box.lx or math.min(p1.x, p2.x, p3.x) > area.box.hx
               or math.max(p1.y, p2.y, p3.y) < area.box.ly or math.min(p1.y, p2.y, p3.y) > area.box.hy then return false end
            local n = vec3(p2.x - p1.x, p2.y - p1.y, p2.z - p1.z):cross(vec3(p3.x - p1.x, p3.y - p1.y, p3.z - p1.z))
            if n:length() < 1e-12 then return false end
            local _, _, dist = nearest(J.ps, vec3((p1.x + p2.x + p3.x) / 3.0, (p1.y + p2.y + p3.y) / 3.0, 0))
            if math.abs(n.z) / n:length() >= flatNz then return dist >= half + 0.05 end
            return dist >= half - 0.3
        end)
    end
    meshes = wallsOf(road.tunnelOpen)
    for _, l in ipairs(road.jointLinks or {}) do
        if l.link and l.role == "main" then meshes = wallsOf(l.link.bArea) end
    end
    for _, l in ipairs(road.jointLinks or {}) do
        if l.link and l.role == "branch" then meshes = asBranch(road, meshes, l.link) end
    end
    return meshes
end

local function lipsOf(road, S, B, J)
    local bandQ = {}
    for i = 1, S.n - 1 do
        for _, side in ipairs({-1, 1}) do
            local line   = (side < 0) and S.L or S.R
            local oa, ob = C.flat(S.s[i]) * side, C.flat(S.s[i + 1]) * side
            oa, ob       = oa:normalized() * 3.0, ob:normalized() * 3.0
            bandQ[#bandQ + 1] = {line[i], line[i] + oa, line[i + 1] + ob, line[i + 1]}
        end
    end
    local mouth = road.mouthQuads or {}
    if B then
        mouth = {}
        for i = 1, B.n - 1 do
            if C.flat(B.c[i] - J):length() <= near or C.flat(B.c[i + 1] - J):length() <= near then
                local a0, a1 = B.c[i] - B.s[i] * B.w[i], B.c[i] + B.s[i] * B.w[i]
                local b0, b1 = B.c[i + 1] - B.s[i + 1] * B.w[i + 1], B.c[i + 1] + B.s[i + 1] * B.w[i + 1]
                mouth[#mouth + 1] = {a0, a1, b1}
                mouth[#mouth + 1] = {a0, b1, b0}
            end
        end
    end
    local lips = {}
    for _, m in ipairs(mouth) do
        local mb = {lx = math.huge, ly = math.huge, hx = -math.huge, hy = -math.huge}
        for _, p in ipairs(m) do mb.lx, mb.ly, mb.hx, mb.hy = math.min(mb.lx, p.x), math.min(mb.ly, p.y), math.max(mb.hx, p.x), math.max(mb.hy, p.y) end
        for _, e in ipairs(bandQ) do
            local x0, x1 = math.min(e[1].x, e[2].x, e[3].x, e[4].x), math.max(e[1].x, e[2].x, e[3].x, e[4].x)
            local y0, y1 = math.min(e[1].y, e[2].y, e[3].y, e[4].y), math.max(e[1].y, e[2].y, e[3].y, e[4].y)
            if x1 >= mb.lx and x0 <= mb.hx and y1 >= mb.ly and y0 <= mb.hy then
                local c = clip(m, e)
                if #c >= 3 then lips[#lips + 1] = c end
            end
        end
    end
    return areaOf(lips)
end

local function finish(road, meshes)
    if not meshes or not (road.jointArea or road.jointLinks) then return meshes end
    if road.kind == "tunnel" then return finishTunnel(road, meshes) end
    local A      = road.jointArea
    local J      = road.jointPath
    local own    = false
    local mouths = {}
    for _, l in ipairs(road.jointLinks or {}) do
        if l.link and l.role == "main" then
            own                 = true
            mouths[#mouths + 1] = lipsOf(road, l.link.mS, l.link.bS, l.link.J)
        end
    end
    if not own then mouths = {road.jointMouth} end
    for _, M2 in pairs(mouths) do
        meshes = cutWhere(meshes, M2, solid, function(p1, p2, p3)
            return not (math.max(p1.x, p2.x, p3.x) < M2.box.lx or math.min(p1.x, p2.x, p3.x) > M2.box.hx
                        or math.max(p1.y, p2.y, p3.y) < M2.box.ly or math.min(p1.y, p2.y, p3.y) > M2.box.hy)
        end)
    end
    if A and not own then
        meshes = cutWhere(meshes, A, solid, function(p1, p2, p3)
            if math.max(p1.x, p2.x, p3.x) < A.box.lx or math.min(p1.x, p2.x, p3.x) > A.box.hx
               or math.max(p1.y, p2.y, p3.y) < A.box.ly or math.min(p1.y, p2.y, p3.y) > A.box.hy then return false end
            local n = vec3(p2.x - p1.x, p2.y - p1.y, p2.z - p1.z):cross(vec3(p3.x - p1.x, p3.y - p1.y, p3.z - p1.z))
            if n:length() < 1e-12 then return false end
            local fi, foot, dist = nearest(J.ps, vec3((p1.x + p2.x + p3.x) / 3.0, (p1.y + p2.y + p3.y) / 3.0, 0))
            if math.abs(n.z) / n:length() >= flatNz and (p1.z + p2.z + p3.z) / 3.0 <= foot.z + 0.05 then return false end
            return dist >= J.ws[fi] / 2.0 - band
        end)
    end
    for _, l in ipairs(road.jointLinks or {}) do
        if l.link and l.role == "main" then meshes = asMain(meshes, l.link) end
    end
    for _, l in ipairs(road.jointLinks or {}) do
        if l.link and l.role == "branch" then meshes = asBranch(road, meshes, l.link) end
    end
    return meshes
end

M.field   = field
M.entries = entries
M.deckAt  = deckAt
M.prepare = prepare
M.finish  = finish
M.refine  = refine
M.inside  = inside
local function liftOf(id, kind)
    local road = {id = id, kind = kind}
    prepare(road)
    local fs = {}
    for _, l in ipairs(road.jointLinks or {}) do
        local lk = (l.role == "branch") and linkOf(l.other, id, l.J, l.style, kind) or nil
        if lk then fs[#fs + 1] = lifter(lk) end
    end
    if #fs == 0 then return nil end
    return function(p)
        local v = 0.0
        for _, f in ipairs(fs) do v = v + f(p.x, p.y) end
        return v
    end
end

M.surfaceAt = surfaceAt
M.liftOf    = liftOf
M.rowsOf    = function(id)
    local S = edgesOf(id)
    if not S then return nil end
    local pts, ws = {}, {}
    for i = 1, S.n do pts[i], ws[i] = vec3(S.c[i].x, S.c[i].y, S.c[i].z - S.up), S.w[i] * 2.0 end
    return pts, ws
end

return M
