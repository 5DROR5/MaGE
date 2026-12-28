-- =============================================================================
-- MaGE - a roof worked out from the outline of a building
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local eps     = 1e-7
local thinDot = 1e-9
local nearPt  = 1e-5

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function edgesOf(pts, flat, speed)
    local n, out = #pts, {}
    for i = 1, n do
        local a, b   = pts[i], pts[i % n + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l      = math.sqrt(dx * dx + dy * dy)
        out[i]       = {px = a.x, py = a.y, dx = dx / l, dy = dy / l, nx = -dy / l, ny = dx / l, w = (flat and flat[i]) and 0.0 or (speed and speed[i]) or 1.0}
    end
    return out
end

local function speedOf(E, l, r)
    local a, b = E[l], E[r]
    local det  = a.nx * b.ny - a.ny * b.nx
    if math.abs(det) < thinDot then
        if a.nx * b.nx + a.ny * b.ny > 0 then return a.nx * math.max(a.w, b.w), a.ny * math.max(a.w, b.w) end
        return 0.0, 0.0
    end
    return (a.w * b.ny - b.w * a.ny) / det, (a.nx * b.w - b.nx * a.w) / det
end

local function newVert(E, x, y, t, l, r)
    local vx, vy = speedOf(E, l, r)
    return {x = x, y = y, t = t, l = l, r = r, vx = vx, vy = vy}
end

local function at(v, t)
    return v.x + v.vx * (t - v.t), v.y + v.vy * (t - v.t)
end

local function reflex(E, v)
    local a, b = E[v.l], E[v.r]
    return a.dx * b.dy - a.dy * b.dx < -thinDot
end

-- =============================================================================
-- FACES
-- =============================================================================

local function start(loop, k, t)
    local a, b   = loop[k], loop[k % #loop + 1]
    local ax, ay = at(a, t)
    local bx, by = at(b, t)
    a.seg        = {ax = ax, ay = ay, bx = bx, by = by, t = t}
end

local function flush(out, loop, k, t)
    local a, b = loop[k], loop[k % #loop + 1]
    local s    = a.seg
    a.seg      = nil
    if not s or t - s.t < eps then return end
    local ax, ay = at(a, t)
    local bx, by = at(b, t)
    local raw    = {{s.ax, s.ay, s.t}, {s.bx, s.by, s.t}, {bx, by, t}, {ax, ay, t}}
    local pts    = {}
    for _, q in ipairs(raw) do
        local p = pts[#pts]
        if not p or math.abs(p[1] - q[1]) + math.abs(p[2] - q[2]) + math.abs(p[3] - q[3]) > nearPt then pts[#pts + 1] = q end
    end
    local f, l = pts[1], pts[#pts]
    if #pts > 1 and math.abs(f[1] - l[1]) + math.abs(f[2] - l[2]) + math.abs(f[3] - l[3]) <= nearPt then pts[#pts] = nil end
    if #pts >= 3 then out[#out + 1] = {edge = a.r, pts = pts} end
end

local function close(out, loop, t)
    for k = 1, #loop do flush(out, loop, k, t) end
end

-- =============================================================================
-- EVENTS
-- =============================================================================

local function nextEvent(E, loops, now)
    local best = nil
    for li, loop in ipairs(loops) do
        local n = #loop
        for k = 1, n do
            local a, b   = loop[k], loop[k % n + 1]
            local e      = E[a.r]
            local ax, ay = at(a, now)
            local bx, by = at(b, now)
            local len    = (bx - ax) * e.dx + (by - ay) * e.dy
            local rate   = (b.vx - a.vx) * e.dx + (b.vy - a.vy) * e.dy
            if rate < -thinDot then
                local t = now + math.max(0.0, len) / -rate
                if not best or t < best.t - eps then best = {t = t, loop = li, k = k} end
            end
        end
        for i = 1, n do
            local v = loop[i]
            if reflex(E, v) then
                local vx0, vy0 = at(v, now)
                for j = 1, n do
                    local x, y = loop[j], loop[j % n + 1]
                    if x ~= v and y ~= v and x.r ~= v.l and x.r ~= v.r then
                        local e    = E[x.r]
                        local dist = (vx0 - e.px) * e.nx + (vy0 - e.py) * e.ny - e.w * now
                        local rate = v.vx * e.nx + v.vy * e.ny - e.w
                        if rate < -thinDot and dist > -nearPt then
                            local t      = now + math.max(0.0, dist) / -rate
                            local hx, hy = at(v, t)
                            local xx, xy = at(x, t)
                            local yx, yy = at(y, t)
                            local u0     = (hx - xx) * e.dx + (hy - xy) * e.dy
                            local u1     = (yx - hx) * e.dx + (yy - hy) * e.dy
                            if u0 > -nearPt and u1 > -nearPt and (not best or t < best.t - eps) then best = {t = t, loop = li, k = i, onto = j} end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function collapse(E, out, loops, ev)
    local loop = loops[ev.loop]
    local n, t = #loop, ev.t
    local k    = ev.k
    local j    = k % n + 1
    local h    = (k - 2) % n + 1
    flush(out, loop, h, t)
    flush(out, loop, k, t)
    flush(out, loop, j, t)
    local a, b   = loop[k], loop[j]
    local ax, ay = at(a, t)
    local bx, by = at(b, t)
    local v      = newVert(E, (ax + bx) / 2.0, (ay + by) / 2.0, t, a.l, b.r)
    local kept   = {}
    for i = 1, n do
        if i == k then kept[#kept + 1] = v elseif i ~= j then kept[#kept + 1] = loop[i] end
    end
    if #kept < 3 then
        close(out, kept, t)
        table.remove(loops, ev.loop)
        return
    end
    loops[ev.loop] = kept
    for i, q in ipairs(kept) do
        if q == v then
            start(kept, i, t)
            start(kept, (i - 2) % #kept + 1, t)
        end
    end
end

local function split(E, out, loops, ev)
    local loop = loops[ev.loop]
    local n, t = #loop, ev.t
    local i, j = ev.k, ev.onto
    flush(out, loop, (i - 2) % n + 1, t)
    flush(out, loop, i, t)
    flush(out, loop, j, t)
    local v      = loop[i]
    local px, py = at(v, t)
    local e      = loop[j].r
    local v1     = newVert(E, px, py, t, v.l, e)
    local v2     = newVert(E, px, py, t, e, v.r)
    local one    = {v2}
    local q      = i % n + 1
    while true do
        one[#one + 1] = loop[q]
        if q == j then break end
        q = q % n + 1
    end
    local two = {v1}
    q         = j % n + 1
    while q ~= i do
        two[#two + 1] = loop[q]
        q             = q % n + 1
    end
    table.remove(loops, ev.loop)
    for _, made in ipairs({one, two}) do
        if #made < 3 then
            close(out, made, t)
        else
            loops[#loops + 1] = made
            start(made, 1, t)
            start(made, #made, t)
        end
    end
end

-- =============================================================================
-- ROOF
-- =============================================================================

local function faces(pts, flat, speed)
    local E    = edgesOf(pts, flat, speed)
    local n    = #pts
    local loop = {}
    for i = 1, n do loop[i] = newVert(E, pts[i].x, pts[i].y, 0.0, (i - 2) % n + 1, i) end
    for i = 1, n do start(loop, i, 0.0) end
    local loops, out, now = {loop}, {}, 0.0
    for _ = 1, n * 8 + 16 do
        if #loops == 0 then break end
        local ev = nextEvent(E, loops, now)
        if not ev then break end
        now  = math.max(now, ev.t)
        ev.t = now
        if ev.onto then split(E, out, loops, ev) else collapse(E, out, loops, ev) end
    end
    for _, l in ipairs(loops) do close(out, l, now) end
    return out, E
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.faces = faces

return M
