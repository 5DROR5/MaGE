-- =============================================================================
-- MaGE - sidewalks tied to a road: points beside the road's own edges, read live from the road
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local cache  = {}
local shapes = {}
local misses = {}
local retry  = 1.0

local epoch = 0

local function sigOf(obj)
    local n = obj:getNodeCount()
    local s = n
    for i = 0, n - 1 do
        local p = obj:getNodePosition(i)
        s       = s + (p.x * 1.31 + p.y * 1.73 + p.z * 2.17 + obj:getNodeWidth(i) * 3.11) * (i + 1)
    end
    return s
end

local function pidOk(obj, r)
    return obj and obj:getClassName() == "DecalRoad" and tostring(obj:getOrCreatePersistentID()) == r.pid
end

local function roadOf(r)
    if not r then return nil end
    local obj = scenetree.findObjectById(r.id or 0)
    if pidOk(obj, r) then return obj end
    local now = os.clock()
    if misses[r.pid] and now - misses[r.pid] < retry then return nil end
    for _, name in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local o = scenetree.findObject(name)
        if pidOk(o, r) then
            r.id = o:getID()
            misses[r.pid] = nil
            return o
        end
    end
    misses[r.pid] = now
    return nil
end

local function project(E, p)
    local m           = E.m
    local best, f, at = math.huge, nil, nil
    for i = 1, #m - 1 do
        local a, b   = m[i], m[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local l2     = dx * dx + dy * dy
        if l2 > 1e-12 then
            local t      = math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
            local qx, qy = a.x + dx * t - p.x, a.y + dy * t - p.y
            local d      = qx * qx + qy * qy
            if d < best then best, f, at = d, i + t, t end
        end
    end
    return f, math.sqrt(best), at
end

local function edges(r)
    local E = cache[r.id]
    if E and E.epoch == epoch and E.pid == r.pid then return E end
    local obj = roadOf(r)
    if not obj then return nil end
    local sig = sigOf(obj)
    E         = cache[r.id]
    if E and E.sig == sig and E.pid == r.pid then
        E.epoch = epoch
        return E
    end
    local t = obj:getEdgesTable()
    if not t or #t < 2 then return nil end
    E = {sig = sig, epoch = epoch, pid = r.pid, m = {}, s = {[1] = {}, [3] = {}}}
    for i, e in ipairs(t) do
        E.m[i]    = vec3(e[2].x, e[2].y, e[2].z)
        E.s[1][i] = vec3(e[1].x, e[1].y, e[1].z)
        E.s[3][i] = vec3(e[3].x, e[3].y, e[3].z)
    end
    E.nodeF = {}
    for i = 0, obj:getNodeCount() - 1 do E.nodeF[#E.nodeF + 1] = (project(E, obj:getNodePosition(i))) end
    local sum = 0
    for i, f in ipairs(E.nodeF) do sum = sum + math.floor(f + 0.5) * i end
    E.key                = #E.m .. "|" .. #E.nodeF .. "|" .. sum
    shapes[r.pid]        = shapes[r.pid] or {}
    shapes[r.pid][E.key] = E.nodeF
    cache[r.id]          = E
    return E
end

local function follow(E, r)
    local a, b = shapes[r.pid] and shapes[r.pid][r.key], E.nodeF
    if not a or #a ~= #b then return nil end
    for i = 2, #a do
        if a[i] - a[i - 1] < 1e-3 or b[i] - b[i - 1] < 1e-3 then return nil end
    end
    return function(f)
        local i = 1
        while i < #a - 1 and f > a[i + 1] do i = i + 1 end
        return math.max(1.0, math.min(#E.m, b[i] + (b[i + 1] - b[i]) * (f - a[i]) / (a[i + 1] - a[i])))
    end
end

local function outAt(E, side, i, off)
    local m, e   = E.m[i], E.s[side][i]
    local dx, dy = e.x - m.x, e.y - m.y
    local l      = math.sqrt(dx * dx + dy * dy)
    if l < 1e-9 then return m.x, m.y, m.z end
    return e.x + dx / l * off, e.y + dy / l * off, m.z
end

local function point(E, side, f, off)
    local n          = #E.m
    f                = math.max(1.0, math.min(n, f))
    local i          = math.min(n - 1, math.floor(f))
    local t          = f - i
    local ax, ay, az = outAt(E, side, i, off)
    local bx, by, bz = outAt(E, side, i + 1, off)
    local q          = vec3(ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t)
    return q
end

local function near(E, side, p, off, from, to)
    local best, f, z = math.huge, nil, nil
    local lo, hi     = math.max(1, from or 1), math.min(#E.m - 1, to or (#E.m - 1))
    local px, py, pz = outAt(E, side, lo, off)
    for i = lo, hi do
        local qx, qy, qz = outAt(E, side, i + 1, off)
        local dx, dy     = qx - px, qy - py
        local l2         = dx * dx + dy * dy
        if l2 > 1e-12 then
            local t      = math.max(0.0, math.min(1.0, ((p.x - px) * dx + (p.y - py) * dy) / l2))
            local ex, ey = px + dx * t - p.x, py + dy * t - p.y
            local d      = ex * ex + ey * ey
            if d < best then best, f, z = d, i + t, pz + (qz - pz) * t end
        end
        px, py, pz = qx, qy, qz
    end
    if not f then return nil end
    return f, math.sqrt(best), p.z - z
end

local detour = 1.5

local function between(E, side, fa, fb, offA, offB)
    local out = {}
    if math.abs(fb - fa) < 1e-9 then return out end
    local step = (fb > fa) and 1 or -1
    local i    = (step > 0) and (math.floor(fa) + 1) or (math.ceil(fa) - 1)
    while (step > 0 and i < fb - 1e-6) or (step < 0 and i > fb + 1e-6) do
        local t = (i - fa) / (fb - fa)
        out[#out + 1] = {p = point(E, side, i, offA + (offB - offA) * t), t = t}
        i = i + step
    end
    return out
end

local function leads(E, side, fa, fb, offA, offB, pa, pb)
    local mid        = between(E, side, fa, fb, offA, offB)
    local path, prev = 0.0, pa
    for _, q in ipairs(mid) do
        path = path + (q.p - prev):length()
        prev = q.p
    end
    path = path + (pb - prev):length()
    return (path <= (pb - pa):length() * detour + 1.0) and mid or nil
end

local function dirAt(E, side, f, off)
    local a, b   = point(E, side, f - 0.5, off), point(E, side, f + 0.5, off)
    local dx, dy = b.x - a.x, b.y - a.y
    local l      = math.sqrt(dx * dx + dy * dy)
    if l < 1e-9 then return nil end
    return dx / l, dy / l
end

local turnMax = math.rad(170.0)

local turnMin  = math.rad(10.0)
local reachK   = 2.5
local nudge    = 0.05
local sharpFar = 15.0
local sharpMax = math.rad(130.0)

local function tipOf(X, ax, ay, bx, by, half)
    local ox, oy = ax - bx, ay - by
    local l      = math.sqrt(ox * ox + oy * oy)
    if l < 1e-6 then return vec3(X) end
    local reach = half / math.max(0.1, math.sqrt(math.max(0.0, (1.0 + ax * bx + ay * by) / 2.0))) / l
    return vec3(X.x + ox * reach, X.y + oy * reach, X.z)
end

local function corner(EA, sideA, fA, offA, EB, sideB, fB, offB, step, minR, fan, wayA, wayB, roomA, roomB, sharp)
    local p1, p2 = point(EA, sideA, fA, offA), point(EB, sideB, fB, offB)
    local cx, cy = p2.x - p1.x, p2.y - p1.y
    local d      = math.sqrt(cx * cx + cy * cy)
    local ux, uy = dirAt(EA, sideA, fA, offA)
    local vx, vy = dirAt(EB, sideB, fB, offB)
    if (d < 1e-6 and not (wayA and wayB)) or not ux or not vx then return nil end
    if wayA then
        if wayA < 0 then ux, uy = -ux, -uy end
    elseif ux * cx + uy * cy < 0.0 then
        ux, uy = -ux, -uy
    end
    if wayB then
        if wayB < 0 then vx, vy = -vx, -vy end
    elseif vx * cx + vy * cy < 0.0 then
        vx, vy = -vx, -vy
    end
    local turn = math.abs(math.atan2(ux * vy - uy * vx, ux * vx + uy * vy))
    if turn > turnMax then return nil end
    if turn < turnMin then return {}, p1, p2, 0.0, 0.0, p1, p2 end
    local a1, a2 = p1, p2
    local dA, dB = 0.0, 0.0
    local den    = ux * vy - uy * vx
    local out    = {}
    if sharp then
        if turn > sharpMax or math.abs(den) < 1e-6 then return nil end
        local s = (cx * vy - cy * vx) / den
        local r = (ux * cy - uy * cx) / den
        local m = reachK * minR
        if s < -math.min(roomA, m) or r < -math.min(roomB, m) or s > sharpFar or r > sharpFar then return nil end
        local X = vec3(p1.x + ux * s, p1.y + uy * s, (p1.z + p2.z) / 2.0)
        dA, dB  = math.max(0.0, -s), math.max(0.0, -r)
        if dA == 0.0 then out[1] = {p = X, t = 0.5} end
        return out, (dA > 0.0) and X or p1, (dB > 0.0) and vec3(X.x + vx * nudge, X.y + vy * nudge, X.z) or p2, dA, dB, p1, p2, X, {ux, uy, vx, vy}
    end
    if minR and math.abs(den) > 1e-6 then
        local s = (cx * vy - cy * vx) / den
        local r = (ux * cy - uy * cx) / den
        if s > -math.min(roomA or minR, reachK * minR) and r > -math.min(roomB or minR, reachK * minR) then
            local n0     = #EA.m
            local fa     = math.max(1.0, math.min(n0, fA))
            local i0     = math.min(n0 - 1, math.floor(fa))
            local ma, mb = EA.m[i0], EA.m[i0 + 1]
            local mx, my = ma.x + (mb.x - ma.x) * (fa - i0) - p1.x, ma.y + (mb.y - ma.y) * (fa - i0) - p1.y
            local inside = fan or (ux * my - uy * mx) * den > 0.0
            local t
            if inside then
                t = math.min(math.min(math.abs(offA), math.abs(offB)) * math.tan(turn / 2.0), reachK * minR)
            else
                t = math.min(math.max(minR * math.tan(turn / 2.0), math.min(s, r)), reachK * minR)
            end
            t       = math.max(0.0, math.min(t, s + (roomA or math.huge), r + (roomB or math.huge)))
            local X = vec3(p1.x + ux * s, p1.y + uy * s, 0)
            a1      = vec3(X.x - ux * t, X.y - uy * t, p1.z)
            a2      = vec3(X.x + vx * t, X.y + vy * t, p2.z)
            dA, dB  = math.max(0.0, t - s), math.max(0.0, t - r)
        end
    end
    local line = {}
    if dA == 0.0 and (a1.x - p1.x) ^ 2 + (a1.y - p1.y) ^ 2 > 1e-6 then line[#line + 1] = a1 end
    local ex, ey = a2.x - a1.x, a2.y - a1.y
    local e      = math.sqrt(ex * ex + ey * ey)
    local sn     = math.sin(turn / 2.0)
    local k      = (sn > 1e-4) and 4.0 / 3.0 * math.tan(turn / 4.0) * e / (2.0 * sn) or e / 3.0
    local ax, ay = a1.x + ux * k, a1.y + uy * k
    local bx, by = a2.x - vx * k, a2.y - vy * k
    local n      = math.max(2, math.ceil(e / step))
    for q = 1, n - 1 do
        local t              = q / n
        local g              = 1.0 - t
        local w0, w1, w2, w3 = g * g * g, 3.0 * g * g * t, 3.0 * g * t * t, t * t * t
        line[#line + 1] = vec3(a1.x * w0 + ax * w1 + bx * w2 + a2.x * w3, a1.y * w0 + ay * w1 + by * w2 + a2.y * w3, 0)
    end
    if dB == 0.0 and (a2.x - p2.x) ^ 2 + (a2.y - p2.y) ^ 2 > 1e-6 then line[#line + 1] = a2 end
    local from, to         = (dA > 0.0) and a1 or p1, (dB > 0.0) and a2 or p2
    local total, cum, prev = 0.0, {}, from
    for i, q in ipairs(line) do
        total  = total + math.sqrt((q.x - prev.x) ^ 2 + (q.y - prev.y) ^ 2)
        cum[i] = total
        prev   = q
    end
    total = total + math.sqrt((to.x - prev.x) ^ 2 + (to.y - prev.y) ^ 2)
    for i, q in ipairs(line) do
        local t = (total > 1e-9) and cum[i] / total or 0.5
        q.z     = p1.z + (p2.z - p1.z) * t
        out[i]  = {p = q, t = t}
    end
    return out, from, to, dA, dB, p1, p2
end

local function clear(E, q, half)
    local f, d = project(E, q)
    if not f then return false end
    local i      = math.min(#E.m - 1, math.floor(f))
    local t      = f - i
    local a, b   = E.m[i], E.m[i + 1]
    local mx, my = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
    local along  = (q.x - mx) * (b.x - a.x) + (q.y - my) * (b.y - a.y)
    if (f <= 1.0 + 1e-9 and along < 0.0) or (f >= #E.m - 1e-9 and along > 0.0) then return false end
    local hw = 0.0
    for _, side in ipairs({1, 3}) do
        local ea, eb = E.s[side][i], E.s[side][i + 1]
        local ex, ey = ea.x + (eb.x - ea.x) * t - mx, ea.y + (eb.y - ea.y) * t - my
        hw           = math.max(hw, math.sqrt(ex * ex + ey * ey))
    end
    local need = hw + half
    if d >= need - 1e-3 or d < 1e-6 then return false end
    q.x, q.y = mx + (q.x - mx) * need / d, my + (q.y - my) * need / d
    return true
end

local function inside(E, p, half)
    local q = vec3(p)
    if not clear(E, q, half or 0.0) then return 0.0 end
    return math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2)
end

M.inside  = inside
M.tipOf   = tipOf
M.corner  = corner
M.dirAt   = dirAt
M.nudge   = nudge
M.clear   = clear
M.edges   = edges
M.follow  = follow
M.point   = point
M.near    = near
M.between = between
M.leads   = leads
M.project = project
M.reset   = function() cache, misses, shapes = {}, {}, {} end
M.tick    = function() epoch = epoch + 1 end
M.epoch   = function() return epoch end

return M
