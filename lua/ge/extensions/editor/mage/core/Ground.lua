-- =============================================================================
-- MaGE - the ground around a bridge or a tunnel: covers the tunnel, meets both ends exactly and cuts the mouths inside the portal
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Holes = require("editor/mage/core/Holes")
local C     = require("editor/mage/core/Common")

local sideK    = 2.25
local alongK   = 15.0
local edgeMin  = 6.0
local edgeMax  = 60.0
local alongMax = 80.0
local front    = 5.0
local deckOut  = 5.0
local deckSide = 0.5
local seam     = 0.03
local clear    = 0.05
local floorPad = 0.2
local above    = 0.3
local eps      = 1e-4
local under    = 0.02
local deckPad  = 1.5
local coarse   = 8
local deckLip  = 0.1
local gapMin   = 1.0

local ctx = Holes.ctx

local smooth = C.smooth

local function flat(v)
    return vec3(v.x, v.y, 0)
end

local function fall(dh, a, x)
    local wa = math.min(alongMax, math.max(edgeMin, math.abs(dh) * alongK))
    local ws = math.min(edgeMax, math.max(edgeMin, math.abs(dh) * sideK))
    return smooth(1.0 - math.sqrt((a / wa) ^ 2 + (x / ws) ^ 2))
end

local function gapOf(line)
    return math.max(line.sq or 1.0, gapMin)
end

local function midOf(line)
    return math.max(0.0, math.min(line.deep / 2.0, line.deep - gapOf(line) - (line.sq or 1.0)))
end

local function frameOf(line, k)
    local n      = #line.pts
    local i, j   = (k == 1) and 1 or n, (k == 1) and 2 or n - 1
    local inward = flat(line.pts[j] - line.pts[i])
    if inward:length() < 1e-9 then return nil end
    local span = inward:length()
    inward     = inward:normalized()
    local l    = line.leads and line.leads[k]
    local g    = (line.pts[j].z - line.pts[i].z) / span
    if l then
        local d = vec3(l[1], l[2], 0)
        if d:length() > 1e-6 then inward = d:normalized() end
        g = l[3] or 0.0
    end
    local o = inward * -1.0
    return {e = line.pts[i], o = o, u = vec3(-o.y, o.x, 0), hw = line.ws[i] / 2.0, d = line.ds[i], g = g}
end

local function along(line, p)
    local pts      = line.pts
    local best, bi = math.huge, nil
    local bc, bs   = 0.0, 0.0
    local run      = 0.0
    local px, py   = p.x, p.y
    for i = 1, #pts - 1 do
        local a, b   = pts[i], pts[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l2     = dx * dx + dy * dy
        local L      = math.sqrt(l2)
        if l2 > 1e-12 then
            local c      = math.max(0.0, math.min(1.0, ((px - a.x) * dx + (py - a.y) * dy) / l2))
            local ex, ey = px - a.x - dx * c, py - a.y - dy * c
            local d2     = ex * ex + ey * ey
            if d2 < best then best, bi, bc, bs = d2, i, c, run + L * c end
        end
        run = run + L
    end
    if not bi then return math.huge, nil, run end
    return math.sqrt(best), {i = bi, t = bc, s = bs}, run
end

local function want(line, p, h0, onBody)
    local best = nil
    local function take(v, w, core)
        if not best or core and not best.core or (core == best.core and w > best.w) then best = {v = v, w = w, core = core} end
    end
    local body         = line.body or line
    local x, at, total = nil, nil, nil
    if onBody == nil then
        x, at, total = along(body, p)
    elseif onBody then
        x, at, total = onBody.x, onBody.at, onBody.total
    end
    if at and at.s > 1e-6 and at.s < total - 1e-6 then
        local a, b = at.i, at.i + 1
        local top  = body.pts[a].z + (body.pts[b].z - body.pts[a].z) * at.t
        local hw   = (body.ws[a] + (body.ws[b] - body.ws[a]) * at.t) / 2.0
        if line.tunnel then
            local T    = top + line.grow
            local core = hw + line.grow
            if T > h0 then
                local w = (x <= core) and 1.0 or fall(T - h0, 0.0, x - core)
                if w > 0 then take(h0 + (T - h0) * w, w, false) end
            end
        else
            if line.lift and x <= hw + line.sq * deckPad then top = top + line.lift(p) end
            local B = top - (body.ds[a] + (body.ds[b] - body.ds[a]) * at.t) - clear
            if x <= hw and h0 > B then
                take(B, 1.0, true)
            elseif x <= hw + line.sq * deckPad and h0 > top - deckLip then
                take(top - deckLip, 1.0, true)
            end
        end
    end
    for k = 1, 2 do
        local f = line.frames[k]
        if f then
            local rx, ry = p.x - f.e.x, p.y - f.e.y
            local a      = rx * f.o.x + ry * f.o.y
            local x      = math.abs(rx * f.u.x + ry * f.u.y)
            if line.tunnel then
                local top, floor = f.e.z, f.e.z - f.d
                local X, mid     = f.hw + line.grow, midOf(line)
                if a >= 0.0 and a < mid then
                    local T = top + line.grow
                    if x <= X then
                        if T > h0 then take(T, 1.0, true) else take(h0, 1.0, true) end
                    elseif T > h0 then
                        local w = fall(T - h0, 0.0, x - X)
                        if w > 0 then take(h0 + (T - h0) * w, w, false) end
                    end
                elseif a >= mid then
                    local reach = line.deep + front
                    local T     = floor - f.g * math.min(a, reach) - ((a <= line.deep) and under or 0.0)
                    if a <= reach and x <= X then
                        take(T, 1.0, true)
                    else
                        local w = fall(T - h0, math.max(0.0, a - reach), math.max(0.0, x - X))
                        if w > 0 then take(h0 + (T - h0) * w, w, false) end
                    end
                end
            else
                local X   = f.hw + deckSide
                local out = math.max(deckOut, line.sq)
                if a >= 0.0 then
                    local T    = f.e.z - f.g * math.min(a, out)
                    local core = a <= out and x <= X
                    local w    = core and 2.0 or fall(T - h0, math.max(0.0, a - out), math.max(0.0, x - X))
                    if w > 0 and not (line.under and line.under(p)) then
                        if core then take(T, 2.0, true) else take(h0 + (T - h0) * w, w, false) end
                    end
                elseif a >= -1.5 * line.sq and x <= f.hw then
                    take(f.e.z - f.g * a - seam, 2.0, true)
                end
            end
        end
    end
    return best and best.v or nil
end

local function mapOf(rec)
    if rec.map and rec.mapped == rec.cells then return rec.map end
    local map = {}
    for _, c in ipairs(rec.cells or {}) do map[c.gx * 65536 + c.gy] = c end
    rec.map, rec.mapped = map, rec.cells
    return map
end

local joint = {sig = nil, at = {}}

local function jointOf()
    local recs, parts = {}, {}
    for _, r in pairs(M.all()) do
        if not r.parked and r.cells then
            recs[#recs + 1]   = r
            parts[#parts + 1] = tostring(r.cells)
        end
    end
    local sig = table.concat(parts, "|")
    if joint.sig == sig then return joint.at end
    local at = {}
    for _, r in ipairs(recs) do
        for k, c in pairs(mapOf(r)) do
            local l = at[k] or {}
            at[k]   = l
            l[#l + 1] = {cells = r.cells, c = c}
        end
    end
    joint.sig, joint.at = sig, at
    return at
end

local function otherAt(k, rec, at)
    for _, e in ipairs((at or jointOf())[k] or {}) do
        if e.cells ~= rec.cells then return e.c end
    end
    return nil
end

local function baseOf(tb, rec)
    local map = rec and not rec.parked and mapOf(rec) or {}
    local at  = jointOf()
    return function(gx, gy)
        local h = tb:getHeightGrid(gx, gy)
        local k = gx * 65536 + gy
        local c = map[k]
        if c and math.abs(h - (c.got or c.new)) < 1e-3 then return c.old end
        for _, e in ipairs(at[k] or {}) do
            if math.abs(h - (e.c.got or e.c.new)) < 1e-3 then return e.c.old end
        end
        return h
    end
end

local function heightAt(rec, p)
    local tb, te = ctx()
    if not tb then return core_terrain.getTerrainHeight(p) end
    local base   = baseOf(tb, rec)
    local sq     = tb:getSquareSize()
    local o      = vec3(te:gridToWorldByPoint2I(Point2I(0, 0), tb))
    local ext    = tb:getWorldBox():getExtents()
    local fx, fy = (p.x - o.x) / sq, (p.y - o.y) / sq
    local gx, gy = math.floor(fx), math.floor(fy)
    if gx < 0 or gy < 0 or gx + 1 > math.floor(ext.x / sq + 0.5) - 1 or gy + 1 > math.floor(ext.y / sq + 0.5) - 1 then return core_terrain.getTerrainHeight(p) end
    fx, fy = fx - gx, fy - gy
    return tb:getPosition().z + (1 - fx) * (1 - fy) * base(gx, gy) + fx * (1 - fy) * base(gx + 1, gy) + (1 - fx) * fy * base(gx, gy + 1) + fx * fy * base(gx + 1, gy + 1)
end

local function plan(line, rec)
    local tb, te = ctx()
    if not tb or #line.pts < 2 then return nil end
    local base  = baseOf(tb, rec)
    local free  = line.free or {}
    line.frames = {not free[1] and frameOf(line, 1) or nil, not free[2] and frameOf(line, 2) or nil}
    if line.rows then
        line.body = line.rows
    elseif #line.pts >= 3 then
        local bp, bw, bd = require("editor/mage/core/Geometry").mr.deckPath(line.pts, line.ws, line.ds)
        line.body        = {pts = bp, ws = bw, ds = bd}
    end
    local sq    = tb:getSquareSize()
    local zMin  = tb:getPosition().z
    line.sq     = sq
    local ext   = tb:getWorldBox():getExtents()
    local gw    = math.floor(ext.x / sq + 0.5) - 1
    local gh    = math.floor(ext.y / sq + 0.5) - 1
    local reach = alongMax + (line.tunnel and (line.grow + line.deep + front) or (deckOut + sq))
    for _, w in ipairs(line.ws) do reach = math.max(reach, w / 2.0 + edgeMax + line.grow) end
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(line.pts) do
        x0, y0, x1, y1 = math.min(x0, p.x - reach), math.min(y0, p.y - reach), math.max(x1, p.x + reach), math.max(y1, p.y + reach)
    end
    local ga, gb = Point2I(0, 0), Point2I(0, 0)
    te:worldToGridByPoint2I(vec3(x0, y0, 0), ga, tb)
    te:worldToGridByPoint2I(vec3(x1, y1, 0), gb, tb)
    local lo         = Point2I(math.max(0, math.min(ga.x, gb.x)), math.max(0, math.min(ga.y, gb.y)))
    local o          = vec3(te:gridToWorldByPoint2I(lo, tb))
    local cells      = {}
    local height     = setmetatable({}, {__index = function(_, k) return base(math.floor(k / 65536), k % 65536) + zMin end})
    local hx, hy     = math.min(gw, math.max(ga.x, gb.x)), math.min(gh, math.max(ga.y, gb.y))
    local near       = {}
    local nd, ni, nc = {}, {}, {}
    local function mark(ax, ay, bx, by, R, tag, seg)
        local i0     = math.max(lo.x, lo.x + math.floor((math.min(ax, bx) - R - o.x) / sq))
        local i1     = math.min(hx, lo.x + math.ceil((math.max(ax, bx) + R - o.x) / sq))
        local j0     = math.max(lo.y, lo.y + math.floor((math.min(ay, by) - R - o.y) / sq))
        local j1     = math.min(hy, lo.y + math.ceil((math.max(ay, by) + R - o.y) / sq))
        local dx, dy = bx - ax, by - ay
        local l2     = dx * dx + dy * dy
        local R2     = R * R
        for gx = i0, i1 do
            local px = o.x + (gx - lo.x) * sq
            for gy = j0, j1 do
                local py     = o.y + (gy - lo.y) * sq
                local c      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2)) or 0.0
                local ex, ey = px - ax - dx * c, py - ay - dy * c
                local d2     = ex * ex + ey * ey
                if d2 <= R2 then
                    local k = gx * 65536 + gy
                    if tag == 1 then
                        if not nd[k] or d2 < nd[k] then nd[k], ni[k], nc[k] = d2, seg, c end
                        near[k] = 1
                    elseif not near[k] then
                        near[k] = tag
                    end
                end
            end
        end
    end
    local body = line.body or line
    local nb   = #body.pts
    local function reachOf(i)
        local hw = math.max(body.ws[i], body.ws[i + 1]) / 2.0
        return line.tunnel and (hw + line.grow + edgeMax) or (hw + sq * (deckPad + 1.0))
    end
    local step = (nb > 3 * coarse) and coarse or 1
    for i = 1, nb - 1, step do
        local j, R, run = math.min(nb, i + step), 0.0, 0.0
        for q = i, j - 1 do
            R   = math.max(R, reachOf(q))
            run = run + flat(body.pts[q + 1] - body.pts[q]):length()
        end
        mark(body.pts[i].x, body.pts[i].y, body.pts[j].x, body.pts[j].y, R + ((step > 1) and run * 0.5 or 0.0), 1, i)
        C.bgPause()
    end
    if step > 1 then
        for k, ci in pairs(ni) do
            local gx, gy       = math.floor(k / 65536), k % 65536
            local px, py       = o.x + (gx - lo.x) * sq, o.y + (gy - lo.y) * sq
            local best, bi, bc = math.huge, nil, 0.0
            for q = math.max(1, ci - step), math.min(nb - 1, ci + 2 * step - 1) do
                local a, b   = body.pts[q], body.pts[q + 1]
                local dx, dy = b.x - a.x, b.y - a.y
                local l2     = dx * dx + dy * dy
                local c      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((px - a.x) * dx + (py - a.y) * dy) / l2)) or 0.0
                local ex, ey = px - a.x - dx * c, py - a.y - dy * c
                local d2     = ex * ex + ey * ey
                if d2 < best then best, bi, bc = d2, q, c end
            end
            if bi and best <= reachOf(bi) ^ 2 then
                nd[k], ni[k], nc[k] = best, bi, bc
            else
                nd[k], ni[k], nc[k], near[k] = nil, nil, nil, nil
            end
        end
    end
    for k = 1, 2 do
        local f = line.frames[k]
        if f then mark(f.e.x, f.e.y, f.e.x, f.e.y, reach, 2) end
        C.bgPause()
    end
    local cum, total = {0.0}, 0.0
    for i = 1, #body.pts - 1 do
        local dx, dy = body.pts[i + 1].x - body.pts[i].x, body.pts[i + 1].y - body.pts[i].y
        total        = total + math.sqrt(dx * dx + dy * dy)
        cum[i + 1]   = total
    end
    for gx = lo.x, hx do
        C.bgPause()
        for gy = lo.y, hy do
            local k   = gx * 65536 + gy
            local tag = near[k]
            if tag then
                local p   = vec3(o.x + (gx - lo.x) * sq, o.y + (gy - lo.y) * sq, 0)
                local h0  = base(gx, gy) + zMin
                local pre = false
                if tag == 1 then pre = {x = math.sqrt(nd[k]), at = {i = ni[k], t = nc[k], s = cum[ni[k]] + (cum[ni[k] + 1] - cum[ni[k]]) * nc[k]}, total = total} end
                local v = want(line, p, h0, pre)
                if v then height[gx * 65536 + gy] = v end
                if v and math.abs(v - h0) > eps then cells[#cells + 1] = {gx = gx, gy = gy, old = h0 - zMin, new = math.max(0.0, v - zMin)} end
            end
        end
    end
    local holes = {}
    if line.tunnel then
        for k = 1, 2 do
            local f = line.frames[k]
            if f then
                local gap    = gapOf(line)
                local side   = line.framed and math.max(f.hw, f.hw + line.grow - gap) or f.hw
                local r      = line.deep + side + sq
                local ha, hb = Point2I(0, 0), Point2I(0, 0)
                te:worldToGridByPoint2I(vec3(f.e.x - r, f.e.y - r, 0), ha, tb)
                te:worldToGridByPoint2I(vec3(f.e.x + r, f.e.y + r, 0), hb, tb)
                for gx = math.max(lo.x, math.min(ha.x, hb.x)), math.min(gw, math.max(ga.x, gb.x), math.max(ha.x, hb.x)) do
                    for gy = math.max(lo.y, math.min(ha.y, hb.y)), math.min(gh, math.max(ga.y, gb.y), math.max(ha.y, hb.y)) do
                        local p         = vec3(o.x + (gx - lo.x) * sq, o.y + (gy - lo.y) * sq, 0)
                        local r         = flat(p - f.e)
                        local a         = r:dot(f.o)
                        local fits, mid = true, false
                        for _, c in ipairs({{0, 0}, {sq, 0}, {0, sq}, {sq, sq}}) do
                            local rc = flat(vec3(p.x + c[1], p.y + c[2], 0) - f.e)
                            local ac = rc:dot(f.o)
                            local xc = math.abs(rc:dot(f.u))
                            if ac < -1.5 * sq or ac > line.deep - gap or xc > ((ac >= 0.0) and side or f.hw) then fits = false end
                            if xc < f.hw then mid = true end
                        end
                        fits = fits and mid
                        a    = math.max(0.0, math.min(line.deep, a))
                        if fits then
                            local floor   = f.e.z - f.d - f.g * a
                            local top     = f.e.z - f.g * a
                            local hi, low = -math.huge, math.huge
                            for _, q in ipairs({{0, 0}, {1, 0}, {0, 1}, {1, 1}}) do
                                local h = height[(gx + q[1]) * 65536 + gy + q[2]]
                                if h then hi, low = math.max(hi, h), math.min(low, h) end
                            end
                            if hi > floor + floorPad and low < top + above then holes[#holes + 1] = {w = vec3(p.x + sq * 0.25, p.y + sq * 0.25, 0), gx = gx, gy = gy} end
                        end
                    end
                end
            end
        end
    end
    return {cells = cells, holes = holes}
end

local stale = {tile = 8, at = {}}

local function staleAt(pts, ws)
    if next(stale.at) == nil or not pts or #pts == 0 then return false end
    local tb, te = ctx()
    if not tb then return false end
    local o    = vec3(te:gridToWorldByPoint2I(Point2I(0, 0), tb))
    local span = stale.tile * tb:getSquareSize()
    for i = 1, #pts do
        local a, b = pts[i], pts[math.min(#pts, i + 1)]
        local r    = (ws and ws[i] or 0.0) / 2.0 + span
        local n    = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) / span))
        for k = 0, n - 1 do
            local x, y = a.x + (b.x - a.x) * k / n, a.y + (b.y - a.y) * k / n
            for tx = math.floor((x - r - o.x) / span), math.floor((x + r - o.x) / span) do
                for ty = math.floor((y - r - o.y) / span), math.floor((y + r - o.y) / span) do
                    if stale.at[tx * 65536 + ty] then return true end
                end
            end
        end
    end
    return false
end

local function refresh(tb, cells)
    C.groundRev              = (C.groundRev or 0) + 1
    local gx0, gy0, gx1, gy1 = math.huge, math.huge, -math.huge, -math.huge
    for _, c in ipairs(cells) do
        gx0, gy0, gx1, gy1 = math.min(gx0, c.gx), math.min(gy0, c.gy), math.max(gx1, c.gx), math.max(gy1, c.gy)
        stale.at[math.floor(c.gx / stale.tile) * 65536 + math.floor(c.gy / stale.tile)] = true
    end
    if gx0 > gx1 then return end
    tb:updateGrid(vec3(gx0, gy0, 0), vec3(gx1, gy1, 0))
    extensions.editor_terrainEditor.setTerrainDirty()
end

local function apply(p)
    local tb = ctx()
    if not tb or not p then return nil end
    for _, c in ipairs(p.cells) do
        tb:setHeightGrid(c.gx, c.gy, c.new)
        c.got = tb:getHeightGrid(c.gx, c.gy)
    end
    refresh(tb, p.cells)
    return {tb = tb:getID(), cells = p.cells, holes = Holes.cut(p.holes)}
end

local function restore(rec)
    local tb = rec and ctx()
    if not tb then return end
    if rec.holes then Holes.restore(rec.holes) end
    local at = jointOf()
    for _, c in ipairs(rec.cells) do
        if math.abs(tb:getHeightGrid(c.gx, c.gy) - (c.got or c.new)) < 1e-3 then
            local o = otherAt(c.gx * 65536 + c.gy, rec, at)
            tb:setHeightGrid(c.gx, c.gy, o and o.new or c.old)
            if o then o.got = tb:getHeightGrid(c.gx, c.gy) end
        end
    end
    refresh(tb, rec.cells)
end

local function recut(rec)
    local tb = rec and ctx()
    if not tb then return end
    for _, c in ipairs(rec.cells) do
        tb:setHeightGrid(c.gx, c.gy, c.new)
        c.got = tb:getHeightGrid(c.gx, c.gy)
    end
    refresh(tb, rec.cells)
    if rec.holes then Holes.recut(rec.holes) end
end

local function swap(from, to)
    local tb = ctx()
    if not tb then return nil end
    local want, order = {}, {}
    local function put(c, v)
        local k = c.gx * 65536 + c.gy
        if want[k] == nil then order[#order + 1] = {gx = c.gx, gy = c.gy, k = k} end
        want[k] = v
    end
    local wrote, back = {}, {}
    local at          = from and jointOf()
    for _, c in ipairs(from and not from.parked and from.cells or {}) do
        if math.abs(tb:getHeightGrid(c.gx, c.gy) - (c.got or c.new)) < 1e-3 then
            local k = c.gx * 65536 + c.gy
            local o = otherAt(k, from, at)
            put(c, o and o.new or c.old)
            wrote[k], back[k] = c.new, o
        end
    end
    for _, c in ipairs(to and to.cells or {}) do
        put(c, c.new)
        back[c.gx * 65536 + c.gy] = nil
    end
    local changed = {}
    for _, c in ipairs(order) do
        local same = wrote[c.k] and math.abs(wrote[c.k] - want[c.k]) < 1e-6
        local was  = tb:getHeightGrid(c.gx, c.gy)
        if not same and math.abs(was - want[c.k]) > 1e-4 then
            tb:setHeightGrid(c.gx, c.gy, want[c.k])
            if tb:getHeightGrid(c.gx, c.gy) ~= was then changed[#changed + 1] = c end
        end
    end
    for _, c in ipairs(to and to.cells or {}) do c.got = tb:getHeightGrid(c.gx, c.gy) end
    for _, o in pairs(back) do o.got = tb:getHeightGrid(o.gx, o.gy) end
    refresh(tb, changed)
    local holes = Holes.swap(from and not from.parked and from.holes or nil, to and to.holes or nil)
    if not to then return nil end
    return {tb = tb:getID(), cells = to.cells, holes = holes}
end

M.all = function() return {} end
local function sigAlong(pts, ws, step)
    if not pts or #pts == 0 then return nil end
    step            = step or 2.0
    local n, s1, s2 = 0, 0, 0
    local function at(x, y)
        local t = core_terrain.getTerrainHeight(vec3(x, y, 0))
        local h = (t and t > -1e6) and math.floor(t * 100 + 0.5) or -1
        n       = n + 1
        s1, s2  = s1 + h * (n % 9973 + 1), s2 + h
    end
    for i = 1, #pts do
        local a, b   = pts[i], pts[math.min(#pts, i + 1)]
        local dx, dy = b.x - a.x, b.y - a.y
        local l      = math.sqrt(dx * dx + dy * dy)
        local r      = (ws and ws[i] or 0.0) / 2.0 + 0.5
        local nx, ny = (l > 1e-9) and -dy / l or 0, (l > 1e-9) and dx / l or 0
        local k      = math.max(1, math.ceil(l / step))
        for j = 0, (i < #pts) and k - 1 or 0 do
            local x, y = a.x + dx * j / k, a.y + dy * j / k
            at(x, y)
            at(x + nx * r, y + ny * r)
            at(x - nx * r, y - ny * r)
        end
    end
    return string.format("%d:%d:%d", n, s1, s2)
end

M.sigAlong = sigAlong
M.stale    = stale
M.coarse = function(ext, was)
    if not ext then return was == nil and {} or #was == 0 end
    local n, out = 32, {}
    for i = 0, n do
        for j = 0, n do
            local x, y = ext[1] + (ext[3] - ext[1]) * i / n, ext[2] + (ext[4] - ext[2]) * j / n
            local t    = core_terrain.getTerrainHeight(vec3(x, y, 0))
            local h    = (t and t > -1e6) and math.floor(t * 100 + 0.5) or -1
            out[#out + 1] = h
            if was and was[#out] ~= h and not staleAt({vec3(x, y, 0)}) then return false end
        end
    end
    if was then return true end
    return out
end
M.staleBoxes = function()
    local out = {}
    if next(stale.at) == nil then return out end
    local tb, te = ctx()
    if not tb then return nil end
    local o    = vec3(te:gridToWorldByPoint2I(Point2I(0, 0), tb))
    local span = stale.tile * tb:getSquareSize()
    for k in pairs(stale.at) do
        local tx, ty  = math.floor(k / 65536), k % 65536
        out[#out + 1] = {o.x + (tx - 1) * span, o.y + (ty - 1) * span, o.x + (tx + 2) * span, o.y + (ty + 2) * span}
    end
    return out
end
M.staleAt  = staleAt
M.touch    = function() end
M.plan     = plan
M.swap     = swap
M.heightAt = heightAt
M.apply    = apply
M.restore  = restore
M.recut    = recut

return M
