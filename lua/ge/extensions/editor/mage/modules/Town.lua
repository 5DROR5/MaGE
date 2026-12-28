-- =============================================================================
-- MaGE - buildings placed along roads
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Window = require("editor/mage/core/Window")
local B      = require("editor/mage/modules/Building")
local C      = require("editor/mage/core/Common")
local Store  = require("editor/mage/modules/Store")
local S      = require("editor/mage/config/Settings")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local atan2     = math.atan2 or math.atan
local quarter   = math.pi / 2.0
local stepOn    = 1.0
local piece     = 2.0
local probe     = 1.0
local cellSize  = 32.0
local lift      = 20.0
local skipMax   = 8
local skipStep  = 0.05
local reach     = 60.0
local raised    = 0.6
local roadGap   = 3.0
local sideReach = 2.0
local endReach  = 0.3
local doorDrop  = 0.5
local snapReach = 40.0
local tol       = 0.05
local shrink    = 0.05
local maxPush   = 3.0
local marker    = "WarningMaterial"
local modulus   = 2147483647
local parallel  = 0.9
local foldRatio = 2.0
local fitMin    = 4.0
local fitMax    = 40.0
local fitDeep   = 30.0
local fitStep   = 1.0
local fitTries  = 3
local fitShrink = 0.6

local defaults = {setback = 3.0, gapMin = 3.0, gapMax = 5.0, sides = "front", snap = false, source = "gen", straight = false, kinks = false, alleyShare = 0.0, alleyMin = 2.0, alleyMax = 3.0, between = "gaps"}

-- =============================================================================
-- RANDOM
-- =============================================================================

local function rng(seed)
    local x = math.floor(math.abs(seed or 1)) % (modulus - 1) + 1
    return function()
        x = (x * 16807) % modulus
        return (x - 1) / (modulus - 1)
    end
end

local function pick(r, n)
    return math.min(n, math.floor(r() * n) + 1)
end

-- =============================================================================
-- SHAPES
-- =============================================================================

local function polyOf(nodes)
    local right, left = {}, {}
    for i, n in ipairs(nodes) do
        local sx, sy = C.sideAt(nodes, i)
        local h      = n[4] / 2.0
        right[#right + 1] = {n[1] + sx * h, n[2] + sy * h}
        left[#nodes - i + 1] = {n[1] - sx * h, n[2] - sy * h}
    end
    for _, p in ipairs(left) do right[#right + 1] = p end
    return right
end

local function frontOf(p)
    local cfg  = Window.parse(p.dyn.windows)
    local face = "right"
    for _, f in ipairs(cfg and cfg.floors or {}) do
        if f.at and f.face then
            face = f.face
            break
        end
    end
    local ns = p.nodes
    if face == "start" or face == "end" then
        local a, b = ns[2], ns[1]
        if face == "end" then a, b = ns[#ns - 1], ns[#ns] end
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local l      = math.max(1e-9, math.sqrt(dx * dx + dy * dy))
        return dx / l, dy / l
    end
    local total, at = 0.0, 0.0
    for i = 2, #ns do total = total + math.sqrt((ns[i][1] - ns[i - 1][1]) ^ 2 + (ns[i][2] - ns[i - 1][2]) ^ 2) end
    local sx, sy = 0.0, 0.0
    for i = 2, #ns do
        local dx, dy = ns[i][1] - ns[i - 1][1], ns[i][2] - ns[i - 1][2]
        local l      = math.sqrt(dx * dx + dy * dy)
        if l > 1e-9 and (at + l >= total / 2.0 - 1e-9 or i == #ns) then
            sx, sy = dy / l, -dx / l
            break
        end
        at = at + l
    end
    if face == "left" then return -sx, -sy end
    return sx, sy
end

local function shapeOf(t)
    local polys, hi, home = {}, 0.0, nil
    local rise            = type(t) == "table" and t.rise or 0.0
    for _, p in ipairs(type(t) == "table" and type(t.parts) == "table" and t.parts or {}) do
        if type(p) == "table" and type(p.nodes) == "table" and #p.nodes >= 2 and type(p.dyn) == "table" then
            local data = B.parse(p.dyn.building)
            if data and data.ring then
                local poly = {}
                for i, n in ipairs(p.nodes) do poly[i] = {n[1], n[2]} end
                polys[#polys + 1] = poly
            else
                polys[#polys + 1] = polyOf(p.nodes)
            end
            for _, n in ipairs(p.nodes) do hi = math.max(hi, n[3]) end
            if not home and data and not data.below and not data.host then home = p end
        end
    end
    if #polys == 0 then return nil end
    local door, doors = B.templateDoor(t)
    local fx, fy      = frontOf(home or t.parts[1])
    if t.ends and door then fx, fy = door.out.x, door.out.y end
    local hn  = (home or t.parts[1]).nodes
    local cfg = home and Window.parse(home.dyn.windows)
    for _, e in ipairs(cfg and cfg.stairs or {}) do rise = math.max(rise, e.rise or 0.0) end
    return {polys = polys, front = atan2(fy, fx), hi = hi, ends = t.ends or {{hn[1][1], hn[1][2]}, {hn[#hn][1], hn[#hn][2]}}, door = door, doors = doors, rise = rise, back = t.back}
end

local function extents(shape, yaw, tx, ty)
    local aLo, aHi, dLo, dHi = math.huge, -math.huge, math.huge, -math.huge
    for _, poly in ipairs(shape.polys) do
        for _, q in ipairs(poly) do
            local x, y = C.turn(q[1], q[2], yaw)
            local a, d = x * tx + y * ty, x * ty - y * tx
            aLo, aHi   = math.min(aLo, a), math.max(aHi, a)
            dLo, dHi   = math.min(dLo, d), math.max(dHi, d)
        end
    end
    return aLo, aHi, dLo, dHi
end

local function outline(shape, at, yaw)
    local out = {}
    for _, poly in ipairs(shape.polys) do
        local w = {}
        for _, q in ipairs(poly) do
            local x, y = C.turn(q[1], q[2], yaw)
            w[#w + 1]  = {at.x + x, at.y + y}
        end
        out[#out + 1] = w
    end
    return out
end

local function spotAt(d, at, yaw)
    local x, y   = C.turn(d.x, d.y, yaw)
    local ox, oy = C.turn(d.out.x, d.out.y, yaw)
    return {x = at.x + x, y = at.y + y, out = vec3(ox, oy, 0), w = d.w}
end

local function doorAt(shape, at, yaw)
    return shape and shape.door and spotAt(shape.door, at, yaw) or nil
end

local function facing(shape, nx, ny, k)
    return atan2(-ny, -nx) - (shape.front + (k or 0) * quarter)
end

-- =============================================================================
-- ROADS
-- =============================================================================

local function spline(p0, p1, p2, p3, u)
    local u2, u3 = u * u, u * u * u
    local function at(a, b, c, d)
        return 0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u2 + (3 * b - a - 3 * c + d) * u3)
    end
    return {at(p0[1], p1[1], p2[1], p3[1]), at(p0[2], p1[2], p2[2], p3[2]), at(p0[3], p1[3], p2[3], p3[3]), p1[4] + (p2[4] - p1[4]) * u}
end

local function smooth(nodes)
    if #nodes < 3 then return nodes end
    local out = {}
    for i = 1, #nodes - 1 do
        local p0, p1, p2, p3 = nodes[math.max(1, i - 1)], nodes[i], nodes[i + 1], nodes[math.min(#nodes, i + 2)]
        local l              = math.sqrt((p2[1] - p1[1]) ^ 2 + (p2[2] - p1[2]) ^ 2)
        local n              = math.max(1, math.ceil(l / piece))
        for k = 0, n - 1 do out[#out + 1] = spline(p0, p1, p2, p3, k / n) end
    end
    out[#out + 1] = nodes[#nodes]
    return out
end

local function lineOf(pts, id)
    local cum = {0.0}
    for i = 2, #pts do cum[i] = cum[i - 1] + math.sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2) end
    return {id = id, pts = pts, cum = cum, len = cum[#cum]}
end

local function reversed(line)
    local pts = {}
    for i = #line.pts, 1, -1 do pts[#pts + 1] = line.pts[i] end
    return lineOf(pts, line.id)
end

local function roadOf(id)
    local obj = Store.find(id)
    local cls = obj and obj:getClassName()
    if (cls ~= "DecalRoad" and cls ~= "MeshRoad") or obj:getNodeCount() < 2 then return nil end
    local nodes  = {}
    local dp, dw = nil, nil
    if obj.dense then dp, dw = obj:dense() end
    if dp then
        for i, p in ipairs(dp) do nodes[i] = {p.x, p.y, p.z, (dw[i] > 0) and dw[i] / 2.0 or 1.0} end
    else
        for i = 0, obj:getNodeCount() - 1 do
            local p = obj:getNodePosition(i)
            local w = obj:getNodeWidth(i)
            nodes[#nodes + 1] = {p.x, p.y, p.z, (w and w > 0) and w / 2.0 or 1.0}
        end
    end
    local line = lineOf(dp and nodes or smooth(nodes), id)
    if line.len < 1e-6 then return nil end
    line.walk = cls == "DecalRoad" and C.objField(obj, "material") == marker
    return line
end

local function pointAt(line, s)
    local pts, cum = line.pts, line.cum
    s              = math.max(0.0, math.min(line.len, s))
    local lo, hi   = 1, #pts
    while hi - lo > 1 do
        local mid = math.floor((lo + hi) / 2)
        if cum[mid] <= s then lo = mid else hi = mid end
    end
    local l    = cum[hi] - cum[lo]
    local u    = (l > 1e-9) and (s - cum[lo]) / l or 0.0
    local a, b = pts[lo], pts[hi]
    return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, a[3] + (b[3] - a[3]) * u, a[4] + (b[4] - a[4]) * u, lo
end

local function widest(line, s0, s1)
    local _, _, _, w0, i0 = pointAt(line, s0)
    local _, _, _, w1, i1 = pointAt(line, s1)
    local w               = math.max(w0, w1)
    for i = i0, i1 do w = math.max(w, line.pts[i][4]) end
    return w
end

local function drivable()
    local out = {}
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local obj = scenetree.findObject(nm)
        local v   = obj and tonumber(C.objField(obj, "drivability"))
        if v and v > 0 and C.objField(obj, "material") ~= marker then out[#out + 1] = obj:getID() end
    end
    table.sort(out)
    return out
end

local function obstacles()
    local out = drivable()
    for _, obj in ipairs(C.roads("DecalRoad")) do
        if obj and C.objField(obj, "material") == marker then out[#out + 1] = obj:getID() end
    end
    for _, obj in ipairs(C.roads("MeshRoad")) do
        if obj and not B.peek(obj:getID()) then out[#out + 1] = obj:getID() end
    end
    table.sort(out)
    return out
end

-- =============================================================================
-- GRID
-- =============================================================================

local function addRoad(g, line, need)
    for i = 2, #line.pts do
        local a, b = line.pts[i - 1], line.pts[i]
        local h    = math.max(a[4], b[4])
        C.gridAdd(g, {ax = a[1], ay = a[2], az = a[3], bx = b[1], by = b[2], bz = b[3], half = h, need = need, id = line.id, walk = line.walk},
                math.min(a[1], b[1]) - h, math.min(a[2], b[2]) - h, math.max(a[1], b[1]) + h, math.max(a[2], b[2]) + h)
    end
end

local function segDist(px, py, s)
    local dx, dy = s.bx - s.ax, s.by - s.ay
    local l2     = dx * dx + dy * dy
    local u      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((px - s.ax) * dx + (py - s.ay) * dy) / l2)) or 0.0
    local qx, qy = s.ax + dx * u - px, s.ay + dy * u - py
    return math.sqrt(qx * qx + qy * qy)
end

local function boxOf(poly)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(poly) do
        lx, ly = math.min(lx, p[1]), math.min(ly, p[2])
        hx, hy = math.max(hx, p[1]), math.max(hy, p[2])
    end
    return lx, ly, hx, hy
end

-- =============================================================================
-- OVERLAP
-- =============================================================================

local function shrunk(poly)
    local cx, cy = 0.0, 0.0
    for _, v in ipairs(poly) do cx, cy = cx + v[1] / #poly, cy + v[2] / #poly end
    local out = {}
    for _, v in ipairs(poly) do
        local dx, dy = v[1] - cx, v[2] - cy
        local l      = math.sqrt(dx * dx + dy * dy)
        local f      = (l > shrink) and (l - shrink) / l or 0.0
        out[#out + 1] = {cx + dx * f, cy + dy * f}
    end
    return out
end

local function samples(poly)
    local out = {}
    for i = 1, #poly do
        local a, b = poly[i], poly[i % #poly + 1]
        local l    = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        local n    = math.max(1, math.ceil(l / probe))
        for k = 0, n - 1 do out[#out + 1] = {a[1] + (b[1] - a[1]) * k / n, a[2] + (b[2] - a[2]) * k / n} end
    end
    return out
end

-- =============================================================================
-- GROUND
-- =============================================================================

local function terrainAt(x, y)
    local h = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if h and h > -1e6 then return h end
    return nil
end

local function castPast(pos, dir, len, skip)
    local from = 0.0
    for _ = 1, skipMax do
        local d = castRayStatic(pos + dir * from, dir, len - from)
        if not d or from + d >= len then return nil end
        if not (skip and skip(pos + dir * (from + d))) then return from + d end
        from = from + d + skipStep
        if from >= len then return nil end
    end
    return nil
end

local doorOut  = -0.05
local walkOut  = 0.35
local walkSide = 0.05
local outMost  = 8.0
local outStep  = 0.05

local walkGrid = nil

local function walks()
    local w = walkGrid
    if w and w.seq == Store.changes() then return w end
    local ch = w and Store.since(w.seq)
    if not ch then
        w, ch    = {grid = C.newGrid(16.0), ver = {}}, {}
        walkGrid = w
        for _, id in ipairs(Store.lines("DecalRoad")) do ch[id] = true end
    end
    w.seq = Store.changes()
    for id in pairs(ch) do
        local u    = Store.unit(id)
        local line = u and u.line and u.cls == "DecalRoad" and roadOf(id)
        if line or w.ver[id] then w.ver[id] = (w.ver[id] or 0) + 1 end
        if line then addRoad(w.grid, line, w.ver[id]) end
    end
    return w
end

local function walkTop(x, y)
    local w = walks()
    if not next(w.ver) then return nil end
    for _, sg in ipairs(C.gridNear(w.grid, x, y, x, y)) do
        if sg.need == w.ver[sg.id] and segDist(x, y, sg) <= sg.half + walkSide then
            local z = terrainAt(x, y)
            return z and z + S.decal.lift
        end
    end
    return nil
end

local function groundAt(x, y, zref, skip)
    local top = zref + lift
    local d   = castPast(vec3(x, y, top), vec3(0, 0, -1), lift + reach, skip)
    local z   = d and top - d or terrainAt(x, y)
    local w   = z and walkTop(x, y)
    return w and math.max(z, w) or z
end

local function standOn(polys, zref, skip)
    local lo  = math.huge
    local pts = {}
    for _, poly in ipairs(polys) do
        local cx, cy = 0.0, 0.0
        for _, v in ipairs(poly) do
            pts[#pts + 1] = v
            cx, cy        = cx + v[1] / #poly, cy + v[2] / #poly
        end
        pts[#pts + 1] = {cx, cy}
    end
    for _, v in ipairs(pts) do
        local z = groundAt(v[1], v[2], zref, skip)
        if z then lo = math.min(lo, z) end
    end
    if lo == math.huge then return zref end
    return lo
end

local function builtOn(polys, zref)
    for _, poly in ipairs(polys) do
        local cx, cy = 0.0, 0.0
        for _, v in ipairs(poly) do
            local z, t = groundAt(v[1], v[2], zref), terrainAt(v[1], v[2])
            if z and t and z - t > raised then return true end
            cx, cy = cx + v[1] / #poly, cy + v[2] / #poly
        end
        local z, t = groundAt(cx, cy, zref), terrainAt(cx, cy)
        if z and t and z - t > raised then return true end
    end
    return false
end

local function sideBase(job, polys, id)
    local lo, reach = math.huge, job.opts.setback + sideReach
    for _, poly in ipairs(polys) do
        local lx, ly, hx, hy = boxOf(poly)
        local m              = job.reachOut + sideReach
        local near           = {}
        for _, sg in ipairs(C.gridNear(job.roads, lx - m, ly - m, hx + m, hy + m)) do
            if sg.id ~= id and not sg.walk then near[#near + 1] = sg end
        end
        if #near > 0 then
            for _, v in ipairs(samples(poly)) do
                for _, sg in ipairs(near) do
                    if segDist(v[1], v[2], sg) - sg.half <= reach then
                        local dx, dy = sg.bx - sg.ax, sg.by - sg.ay
                        local l2     = dx * dx + dy * dy
                        local u      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((v[1] - sg.ax) * dx + (v[2] - sg.ay) * dy) / l2)) or 0.0
                        local zr     = sg.az + (sg.bz - sg.az) * u
                        local z      = groundAt(v[1], v[2], zr)
                        if z and math.abs(z - zr) <= roadGap then lo = math.min(lo, z) end
                    end
                end
            end
        end
    end
    return lo
end

local function cornerOf(job, lot, shape, id, front)
    local best = nil
    for k, face in ipairs({"start", "end"}) do
        local x, y = C.turn(shape.ends[k][1], shape.ends[k][2], lot.yaw)
        x, y       = lot.at.x + x, lot.at.y + y
        local m    = job.reachOut + sideReach
        for _, sg in ipairs(C.gridNear(job.roads, x - m, y - m, x + m, y + m)) do
            local d = segDist(x, y, sg) - sg.half
            if sg.id ~= id and not sg.walk and d <= job.opts.setback + sideReach and (not best or d < best.d) then
                local dx, dy = sg.bx - sg.ax, sg.by - sg.ay
                local l2     = dx * dx + dy * dy
                local u      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((x - sg.ax) * dx + (y - sg.ay) * dy) / l2)) or 0.0
                local zr     = sg.az + (sg.bz - sg.az) * u
                local z      = groundAt(x, y, zr)
                best         = {d = d, face = face, door = z ~= nil and z < front - doorDrop}
            end
        end
    end
    return best and {face = best.face, door = best.door} or nil
end

local function frontBase(line, f, s0, front)
    local n        = math.max(1, math.ceil(f.span / probe))
    local lo       = math.huge
    local rlo, rhi = math.huge, -math.huge
    for k = 0, n do
        local t        = f.span * k / n
        local _, _, zr = pointAt(line, s0 + t)
        rlo, rhi       = math.min(rlo, zr), math.max(rhi, zr)
        local u        = t - f.span / 2.0
        local z        = groundAt(f.mx + f.tx * u + f.nx * front, f.my + f.ty * u + f.ny * front, zr)
        if z then lo = math.min(lo, z) end
    end
    if lo == math.huge or lo < rlo - roadGap or lo > rhi + roadGap then return nil end
    return lo, rlo, rhi
end

-- =============================================================================
-- PLACING
-- =============================================================================

local function clearance(job, polys)
    local best, who, walk = math.huge, nil, false
    for _, poly in ipairs(polys) do
        local lx, ly, hx, hy = boxOf(poly)
        local m              = job.reachOut
        local near           = C.gridNear(job.roads, lx - m, ly - m, hx + m, hy + m)
        if #near > 0 then
            for _, v in ipairs(samples(poly)) do
                for _, sg in ipairs(near) do
                    local c = segDist(v[1], v[2], sg) - sg.half - sg.need
                    if c < best then best, who, walk = c, sg.id, sg.walk end
                end
            end
        end
    end
    return best, who, walk
end

local function taken(job, polys)
    local g = job.gapNow or job.opts.gapMin
    for _, poly in ipairs(polys) do
        local small          = shrunk(poly)
        local lx, ly, hx, hy = boxOf(poly)
        for _, o in ipairs(C.gridNear(job.built, lx - g, ly - g, hx + g, hy + g)) do
            if g <= tol then
                if C.ringsMeet(small, o) then return true end
            elseif C.ringGap(poly, o) < g - tol then
                return true
            end
        end
    end
    return false
end

local function remember(job, polys)
    for _, poly in ipairs(polys) do
        local lx, ly, hx, hy = boxOf(poly)
        C.gridAdd(job.built, poly, lx, ly, hx, hy)
    end
end

local function spanAt(line, s0, shape, k)
    local x0, y0 = pointAt(line, s0)
    local x1, y1 = pointAt(line, s0 + 1.0)
    local tx, ty = 1.0, 0.0
    local l      = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
    if l > 1e-9 then tx, ty = (x1 - x0) / l, (y1 - y0) / l end
    local aLo, aHi = extents(shape, facing(shape, ty, -tx, k), tx, ty)
    return aHi - aLo
end

local function frameOn(line, s0, span, shape, k)
    local xa, ya = pointAt(line, s0)
    local xb, yb = pointAt(line, s0 + span)
    local f      = {tx = 1.0, ty = 0.0, mx = (xa + xb) / 2.0, my = (ya + yb) / 2.0, s0 = s0, span = span}
    local cl     = math.sqrt((xb - xa) ^ 2 + (yb - ya) ^ 2)
    if cl > 1e-9 then f.tx, f.ty = (xb - xa) / cl, (yb - ya) / cl end
    f.nx, f.ny          = f.ty, -f.tx
    f.yaw               = facing(shape, f.nx, f.ny, k)
    f.bLo, f.bHi, f.dLo = extents(shape, f.yaw, f.tx, f.ty)
    f.half              = widest(line, s0, s0 + span)
    return f
end

local function normalAt(line, s)
    local x0, y0 = pointAt(line, s - 0.5)
    local x1, y1 = pointAt(line, s + 0.5)
    local dx, dy = x1 - x0, y1 - y0
    local l      = math.max(1e-9, math.sqrt(dx * dx + dy * dy))
    return dy / l, -dx / l
end

local function radius(line, s0, s1)
    local xa, ya = pointAt(line, s0)
    local xm, ym = pointAt(line, (s0 + s1) / 2.0)
    local xb, yb = pointAt(line, s1)
    local cross  = (xm - xa) * (yb - ym) - (ym - ya) * (xb - xm)
    if math.abs(cross) < 1e-9 then return math.huge, 0.0 end
    local a = math.sqrt((xm - xa) ^ 2 + (ym - ya) ^ 2)
    local b = math.sqrt((xb - xm) ^ 2 + (yb - ym) ^ 2)
    local c = math.sqrt((xb - xa) ^ 2 + (yb - ya) ^ 2)
    return a * b * c / (2.0 * math.abs(cross)), cross
end

local function placeOn(f, entry, setback, push)
    local off = f.half + setback - f.dLo + push + (entry.shape.back or 0.0)
    local at  = {x = f.mx - f.tx * (f.bLo + f.bHi) / 2.0 + f.nx * off, y = f.my - f.ty * (f.bLo + f.bHi) / 2.0 + f.ny * off}
    return {at = at, yaw = f.yaw, polys = outline(entry.shape, at, f.yaw)}
end

local function lotAt(job, line, s0, entry, k, probe)
    local span = spanAt(line, s0, entry.shape, k)
    if s0 + span > line.len then return nil, span end
    local _, _, z0 = pointAt(line, s0)
    local f        = frameOn(line, s0, span, entry.shape, k)
    local push     = 0.0
    local most     = maxPush + job.walkWide
    for _ = 1, 4 do
        local lot          = placeOn(f, entry, job.opts.setback, push)
        local c, who, walk = clearance(job, lot.polys)
        if c >= -tol then
            if taken(job, lot.polys) then return nil, span end
            if probe then return lot, span end
            local rlo, rhi
            lot.base, rlo, rhi = frontBase(line, f, s0, f.half + job.opts.setback + push)
            if not lot.base or builtOn(lot.polys, z0) then return nil, span end
            local front = lot.base
            local door  = M.doorGround(doorAt(entry.shape, lot.at, lot.yaw), z0)
            local top   = M.baseAt(entry.shape, lot.at, lot.yaw, z0)
            if door and (door < rlo - roadGap or top - entry.shape.rise > rhi + roadGap) then return nil, span end
            lot.base   = top or math.min(lot.base, sideBase(job, lot.polys, line.id))
            lot.corner = cornerOf(job, lot, entry.shape, line.id, front)
            return lot, span
        end
        local cap = walk and most or maxPush
        if (who ~= line.id and not walk) or push >= cap then return nil, span end
        push = math.min(cap, push - c + 0.01)
    end
    return nil, span
end

local function existing()
    local out = {}
    for _, e in ipairs(B.index(true).list) do
        local f = B.footprint(e.id)
        if f then
            local poly = {}
            for _, p in ipairs(f.poly) do poly[#poly + 1] = {p.x, p.y} end
            out[#out + 1] = poly
        end
    end
    return out
end

local function builtGrid()
    local g = C.newGrid(cellSize)
    for _, poly in ipairs(existing()) do
        local lx, ly, hx, hy = boxOf(poly)
        C.gridAdd(g, poly, lx, ly, hx, hy)
    end
    return g
end

local function freeEnds(t, at, yaw, top, grid, own, lower)
    local out = {}
    for k, key in ipairs(t.ends and t.endKeys or {}) do
        local x, y = C.turn(t.ends[k][1], t.ends[k][2], yaw)
        x, y       = at.x + x, at.y + y
        local shut = false
        for _, poly in ipairs(key and C.gridNear(grid, x - endReach, y - endReach, x + endReach, y + endReach) or {}) do
            if not (own and own[poly]) and not (poly.top and poly.top < top - lower) then
                for i = 1, #poly do
                    local a, b = poly[i], poly[i % #poly + 1]
                    if segDist(x, y, {ax = a[1], ay = a[2], bx = b[1], by = b[2]}) <= endReach then shut = true end
                end
            end
        end
        if key and not shut then out[#out + 1] = key end
    end
    return out
end

local function newJob(targets, obstacles, pool, opts)
    local o = {}
    for k, v in pairs(defaults) do o[k] = v end
    for k, v in pairs(opts or {}) do o[k] = v end
    o.gapMax  = math.max(o.gapMin, o.gapMax)
    local job = {opts = o, pool = {}, roads = C.newGrid(cellSize), built = builtGrid(), lines = {}, k = 0, out = {}, reachOut = 0.0, walkWide = 0.0, seed = o.seed or 1}
    for _, e in ipairs(pool) do
        local shape = e.t and shapeOf(e.t)
        if shape then
            job.pool[#job.pool + 1] = {name = e.name, t = e.t, shape = shape}
        elseif e.make then
            job.pool[#job.pool + 1] = {name = e.name, make = e.make}
        end
    end
    local seen, wide = {}, 0.0
    local function add(id, target)
        if seen[id] then
            if target and not seen[id].target then
                seen[id].target = true
                job.lines[#job.lines + 1] = seen[id].line
            end
            return
        end
        local line = roadOf(id)
        if not line then return end
        if line.walk then target = false end
        seen[id] = {line = line, target = target}
        addRoad(job.roads, line, line.walk and 0.0 or o.setback)
        for _, p in ipairs(line.pts) do
            wide = math.max(wide, p[4])
            if line.walk then job.walkWide = math.max(job.walkWide, p[4] * 2.0) end
        end
        if target then job.lines[#job.lines + 1] = line end
    end
    for _, id in ipairs(targets) do add(id, true) end
    for _, id in ipairs(obstacles) do add(id, false) end
    job.reachOut = wide + o.setback + 1.0
    job.length   = 0.0
    for _, l in ipairs(job.lines) do job.length = job.length + l.len end
    job.total = #job.lines * 2
    return job
end

local function sameShape(a, b)
    if #a.polys ~= #b.polys then return false end
    for i, pa in ipairs(a.polys) do
        local pb = b.polys[i]
        if #pa ~= #pb then return false end
        for j, q in ipairs(pa) do
            if math.abs(q[1] - pb[j][1]) > 1e-6 or math.abs(q[2] - pb[j][2]) > 1e-6 then return false end
        end
    end
    return true
end

local function fresh(entry, r, fit)
    if not entry.make then return entry end
    local t     = entry.make(r, fit)
    local shape = t and shapeOf(t)
    return shape and {name = entry.name, t = t, shape = shape} or nil
end

local function box(a, d)
    return {shape = {polys = {{{-a / 2.0, -d / 2.0}, {a / 2.0, -d / 2.0}, {a / 2.0, d / 2.0}, {-a / 2.0, d / 2.0}}}, front = -quarter, hi = 0.0}}
end

local function widen(ok, lo, hi)
    if ok(hi) then return hi end
    while hi - lo > fitStep do
        local m = (lo + hi) / 2.0
        if ok(m) then lo = m else hi = m end
    end
    return lo
end

local function deepAt(job, line, s, along)
    return widen(function(d) return lotAt(job, line, s, box(along, d), 0, true) ~= nil end, fitMin, fitDeep)
end

local function roomAt(job, line, s)
    local most = math.min(fitMax, line.len - s)
    if most < fitMin or not lotAt(job, line, s, box(fitMin, fitMin), 0, true) then return nil end
    local along = widen(function(a) return lotAt(job, line, s, box(a, fitMin), 0, true) ~= nil end, fitMin, most)
    return along, deepAt(job, line, s, along)
end

local function fitsIn(entry, along, deep, k)
    local m = entry.least
    if not m then return true end
    if k % 2 == 1 then along, deep = deep, along end
    return m[1] <= along + tol and m[2] <= deep + tol
end

local function sideRun(job, line, r)
    local s, tight = 0.0, false
    local n        = #job.pool
    while s < line.len do
        local k           = (job.opts.sides == "all") and (pick(r, 4) - 1) or 0
        local first       = pick(r, n)
        local seed        = math.floor(r() * modulus)
        local gap         = job.opts.gapMin + (job.opts.gapMax - job.opts.gapMin) * r()
        job.gapNow        = tight and 0.0 or nil
        local along, deep = roomAt(job, line, s)
        local lot, span, entry
        local at = first
        for t = 1, fitTries do
            if not along then break end
            local e = nil
            for i = 0, n - 1 do
                local c = job.pool[(at + i - 1) % n + 1]
                if fitsIn(c, along, deep, k) then e, at = c, (at + i) % n + 1 break end
            end
            if e then
                entry      = fresh(e, rng(seed + t * 7919), {along = along, deep = deep, k = k})
                job.gapNow = (entry and tight and entry.t.street == true) and 0.0 or nil
                if entry then lot, span = lotAt(job, line, s, entry, k) end
                if lot and lot.corner then
                    local again = fresh(e, rng(seed + t * 7919), {along = along, deep = deep, k = k, corner = lot.corner})
                    if again and sameShape(again.shape, entry.shape) then
                        entry    = again
                        lot.base = M.baseAt(entry.shape, lot.at, lot.yaw, lot.base) or lot.base
                    end
                end
            end
            if lot then break end
            along = (along * fitShrink >= fitMin) and along * fitShrink or nil
            if along then
                job.gapNow = tight and 0.0 or nil
                deep       = deepAt(job, line, s, along)
            end
        end
        job.gapNow = nil
        if lot then
            lot.name, lot.t = entry.name, entry.t
            lot.top         = lot.base + entry.shape.hi
            for _, poly in ipairs(lot.polys) do poly.top = lot.top end
            job.out[#job.out + 1] = lot
            remember(job, lot.polys)
            tight = entry.t.street == true or gap == 0.0
            s     = s + span + (tight and 0.0 or gap)
        elseif tight then
            tight = false
            s     = s + job.opts.gapMin
        elseif s + fitMin > line.len then
            return
        else
            s = s + stepOn
        end
    end
end

local function stepJob(job, budget)
    if #job.pool == 0 then return true end
    local t0 = os.clock()
    while job.k < job.total do
        local n     = job.k + 1
        local line  = job.lines[math.floor((n - 1) / 2) + 1]
        local right = (n % 2) == 1
        sideRun(job, right and line or reversed(line), rng(job.seed * 7919 + n * 104729))
        job.k = n
        if budget and os.clock() - t0 > budget then return job.k >= job.total end
    end
    return true
end

-- =============================================================================
-- SNAP
-- =============================================================================

local function snapAt(lines, p, entry, k, setback)
    local best, bestD = nil, snapReach
    for _, line in ipairs(lines) do
        for i = 2, #line.pts do
            local a, b = line.pts[i - 1], line.pts[i]
            local sg   = {ax = a[1], ay = a[2], bx = b[1], by = b[2]}
            local d    = segDist(p.x, p.y, sg)
            if d < bestD then best, bestD = {line = line, i = i}, d end
        end
    end
    if not best then return nil end
    local line   = best.line
    local a, b   = line.pts[best.i - 1], line.pts[best.i]
    local tx, ty = b[1] - a[1], b[2] - a[2]
    local l      = math.max(1e-9, math.sqrt(tx * tx + ty * ty))
    tx, ty       = tx / l, ty / l
    local u      = math.max(0.0, math.min(l, (p.x - a[1]) * tx + (p.y - a[2]) * ty))
    local s      = line.cum[best.i - 1] + u
    if (p.x - a[1] - tx * u) * ty - (p.y - a[2] - ty * u) * tx < 0 then
        line, s = reversed(line), line.len - s
    end
    local span = spanAt(line, math.max(0.0, s - 0.5), entry.shape, k)
    local s0   = math.max(0.0, math.min(line.len - span, s - span / 2.0))
    if span >= line.len then s0, span = 0.0, line.len end
    local f   = frameOn(line, s0, span, entry.shape, k)
    local lot = placeOn(f, entry, setback, 0.0)
    lot.z     = a[3] + (b[3] - a[3]) * u / l
    return lot
end

-- =============================================================================
-- BENDING
-- =============================================================================

local function nearestRoad(x, y)
    local best, bestD = nil, snapReach
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local obj = scenetree.findObject(nm)
        if obj and C.objField(obj, "material") ~= marker and obj:getNodeCount() >= 2 then
            local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
            for i = 0, obj:getNodeCount() - 1 do
                local p        = obj:getNodePosition(i)
                local w        = (obj:getNodeWidth(i) or 0) / 2.0
                lx, ly, hx, hy = math.min(lx, p.x - w), math.min(ly, p.y - w), math.max(hx, p.x + w), math.max(hy, p.y + w)
            end
            if x > lx - bestD and x < hx + bestD and y > ly - bestD and y < hy + bestD then
                local line = roadOf(obj:getID())
                for i = 2, #(line and line.pts or {}) do
                    local a, b = line.pts[i - 1], line.pts[i]
                    local d    = segDist(x, y, {ax = a[1], ay = a[2], bx = b[1], by = b[2]})
                    if d < bestD then best, bestD = {line = line, i = i}, d end
                end
            end
        end
    end
    if not best then return nil end
    local line   = best.line
    local a, b   = line.pts[best.i - 1], line.pts[best.i]
    local tx, ty = b[1] - a[1], b[2] - a[2]
    local l      = math.max(1e-9, math.sqrt(tx * tx + ty * ty))
    local u      = math.max(0.0, math.min(l, ((x - a[1]) * tx + (y - a[2]) * ty) / l))
    local s      = line.cum[best.i - 1] + u
    if ((x - a[1]) * ty - (y - a[2]) * tx) < 0 then line, s = reversed(line), line.len - s end
    return line, s
end

local function along(line, s)
    local c      = math.max(0.0, math.min(line.len, s))
    local px, py = pointAt(line, c)
    local nx, ny = normalAt(line, math.max(0.5, math.min(line.len - 0.5, c)))
    local over   = s - c
    return px - ny * over, py + nx * over, nx, ny
end

local function bent(id)
    for _, fid in ipairs(B.group(id)) do
        local d = B.peek(fid)
        if d and d.straight then return true end
    end
    return false
end

local function bendBuilding(id)
    if bent(id) then return true end
    local floors, cx, cy, n = {}, 0.0, 0.0, 0
    for _, fid in ipairs(B.group(id)) do
        local raw = B.rawNodes(fid)
        floors[#floors + 1] = {id = fid, raw = raw}
        for _, q in ipairs(raw) do cx, cy, n = cx + q[1], cy + q[2], n + 1 end
    end
    if n == 0 then return nil, "no building" end
    cx, cy        = cx / n, cy / n
    local line, s = nearestRoad(cx, cy)
    if not line then return nil, "no road near this building" end
    local qx, qy        = pointAt(line, s)
    local nx, ny        = normalAt(line, s)
    local tx, ty        = -ny, nx
    local aLo, aHi, far = math.huge, -math.huge, 0.0
    for _, f in ipairs(floors) do
        for _, q in ipairs(f.raw) do
            local a, d = (q[1] - qx) * tx + (q[2] - qy) * ty, (q[1] - qx) * nx + (q[2] - qy) * ny
            aLo, aHi   = math.min(aLo, a), math.max(aHi, a)
            far        = math.max(far, d + q[4] / 2.0)
        end
    end
    local r, cross = radius(line, s + aLo, s + aHi)
    if cross < 0 and r < foldRatio * far then return nil, "the road bends too tightly for this building" end
    local changes = {}
    local function place(x, y)
        local a, d           = (x - qx) * tx + (y - qy) * ty, (x - qx) * nx + (y - qy) * ny
        local px, py, mx, my = along(line, s + a)
        return px + mx * d, py + my * d
    end
    local function follows(ax, ay)
        local l = math.sqrt(ax * ax + ay * ay)
        return l > 1e-9 and math.abs((ax * tx + ay * ty) / l) > parallel
    end
    for _, f in ipairs(floors) do
        changes[#changes + 1] = B.ringBend(f.id, place, follows, piece)
    end
    B.reform(changes, "MageBend")
    return true
end

local function straighten(id)
    local changes = {}
    for _, fid in ipairs(B.group(id)) do
        local data = B.peek(fid)
        if data and data.straight then
            changes[#changes + 1] = B.ringBack(fid)
        end
    end
    B.reform(changes, "MageStraighten")
    return #changes > 0
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults  = defaults
M.rng       = rng
M.shapeOf   = shapeOf
M.outline   = outline
M.facing    = facing
M.extents   = extents
M.roadOf    = roadOf
M.edgeLines = {world = nil, list = {}}
M.lines = function()
    local E = M.edgeLines
    if E.world ~= C.world() then
        E.world, E.list = C.world(), {}
        for _, id in ipairs(drivable()) do
            local line = roadOf(id)
            if line then
                local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
                for _, q in ipairs(line.pts) do lx, ly, hx, hy = math.min(lx, q[1] - q[4]), math.min(ly, q[2] - q[4]), math.max(hx, q[1] + q[4]), math.max(hy, q[2] + q[4]) end
                line.box            = {lx, ly, hx, hy}
                E.list[#E.list + 1] = line
            end
        end
    end
    return E.list, E.world
end
M.roadEdge = function(x, y, reach)
    local E           = {list = M.lines()}
    local best, bestD = nil, reach
    for _, line in ipairs(E.list) do
        local bx = line.box
        if x > bx[1] - reach and x < bx[3] + reach and y > bx[2] - reach and y < bx[4] + reach then
            for i = 2, #line.pts do
                local a, b = line.pts[i - 1], line.pts[i]
                local d    = math.abs(segDist(x, y, {ax = a[1], ay = a[2], bx = b[1], by = b[2]}) - math.max(a[4], b[4]))
                if d < bestD then best, bestD = {a = a, b = b}, d end
            end
        end
    end
    if not best then return nil end
    local a, b   = best.a, best.b
    local tx, ty = b[1] - a[1], b[2] - a[2]
    local l      = math.max(1e-9, math.sqrt(tx * tx + ty * ty))
    tx, ty       = tx / l, ty / l
    local u      = math.max(0.0, math.min(l, (x - a[1]) * tx + (y - a[2]) * ty))
    local f      = u / l
    local cx, cy = a[1] + tx * u, a[2] + ty * u
    local hw     = a[4] + (b[4] - a[4]) * f
    local sgn    = ((x - cx) * -ty + (y - cy) * tx >= 0) and 1.0 or -1.0
    local nx, ny = -ty * sgn, tx * sgn
    return {x = cx + nx * hw, y = cy + ny * hw, z = a[3] + (b[3] - a[3]) * f, nx = nx, ny = ny}
end
M.inRoad = function(p, skip)
    for _, line in ipairs(M.lines()) do
        local bx = line.box
        if line.id ~= skip and p.x > bx[1] and p.x < bx[3] and p.y > bx[2] and p.y < bx[4] then
            for i = 2, #line.pts do
                local a, b   = line.pts[i - 1], line.pts[i]
                local dx, dy = b[1] - a[1], b[2] - a[2]
                local l2     = dx * dx + dy * dy
                local t      = (l2 > 1e-12) and ((p.x - a[1]) * dx + (p.y - a[2]) * dy) / l2 or -1.0
                if t >= 0.0 and t <= 1.0 and math.abs(a[3] + (b[3] - a[3]) * t - p.z) < M.roadGap then
                    local ex, ey = a[1] + dx * t - p.x, a[2] + dy * t - p.y
                    if math.sqrt(ex * ex + ey * ey) < a[4] + (b[4] - a[4]) * t then return true end
                end
            end
        end
    end
    return false
end
M.roadGap   = 3.0
M.drivable  = drivable
M.obstacles = obstacles
M.standOn   = standOn
M.builtOn   = builtOn
M.doorAt    = doorAt
M.groundAt  = groundAt
M.terrainAt = terrainAt
M.walkTop   = walkTop
M.reachAt   = function(x, y, out)
    local list = {}
    local w    = walks()
    local ex   = x + out.x * outMost
    local ey   = y + out.y * outMost
    for _, sg in ipairs(C.gridNear(w.grid, math.min(x, ex), math.min(y, ey), math.max(x, ex), math.max(y, ey))) do
        if sg.need == w.ver[sg.id] then list[#list + 1] = sg end
    end
    local from, to = nil, nil
    for k = 0, math.floor(outMost / outStep) do
        local px, py, on = x + out.x * k * outStep, y + out.y * k * outStep, false
        for _, sg in ipairs(list) do on = on or segDist(px, py, sg) <= sg.half end
        if on then
            from, to = from or k * outStep, k * outStep
        elseif from then
            break
        end
    end
    if from then return (from + to) / 2.0 end
    local z = terrainAt(x, y)
    for k = 1, z and math.floor(outMost / outStep) or 0 do
        if M.inRoad(vec3(x + out.x * k * outStep, y + out.y * k * outStep, z)) then return k * outStep / 2.0 end
    end
    return nil
end
M.doorGround = function(spot, zref, skip)
    if not spot then return nil end
    local tx, ty = -spot.out.y, spot.out.x
    local best   = nil
    for _, d in ipairs({-0.5, 0.0, 0.5}) do
        local x = spot.x + spot.out.x * doorOut + tx * d * spot.w
        local y = spot.y + spot.out.y * doorOut + ty * d * spot.w
        local z = groundAt(x, y, zref, skip)
        local w = z and walkTop(x + spot.out.x * walkOut, y + spot.out.y * walkOut)
        z       = w and math.max(z, w) or z
        if z then best = best and math.max(best, z) or z end
    end
    return best
end
M.baseAt = function(shape, at, yaw, zref, skip)
    local best = nil
    for _, d in ipairs(shape and (shape.doors or {shape.door}) or {}) do
        local z = M.doorGround(spotAt(d, at, yaw), zref, skip)
        if z then best = best and math.max(best, z) or z end
    end
    return best and best + (shape.rise or 0.0)
end
M.castPast   = castPast
M.newJob     = newJob
M.stepJob    = stepJob
M.snapAt     = snapAt
M.bent       = bent
M.bend       = bendBuilding
M.straighten = straighten
M.fresh      = fresh
M.freeEnds   = function(job, lot, lower)
    local own = {}
    for _, poly in ipairs(lot.polys) do own[poly] = true end
    return freeEnds(lot.t, lot.at, lot.yaw, lot.top, job.built, own, lower)
end
M.freeAlone = function(t, at, yaw, top, lower) return freeEnds(t, at, yaw, top, t.endKeys and builtGrid(), nil, lower) end

return M
