-- =============================================================================
-- MaGE - bridges and tunnels fitted by themselves: ends on the road or the ground, grades and bends by the rules the game's own maps keep
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local RoadLink = require("editor/mage/core/RoadLink")

local limits    = {grade = 0.12, radius = 40.0}
local curveK    = 8.0
local roadNear  = 3.0
local across    = 5
local fixTol    = 0.01
local sameWay   = math.cos(math.rad(45.0))
local leadMax   = 10.0
local leadPart  = 0.4
local leadBase  = 8.0
local leadLeast = 2.0
local onGround  = 0.3
local knotMax   = 20.0
local knotPart  = 0.3
local bank      = {deg = 6.0, radius = 80.0}

local function flat(v)
    return vec3(v.x, v.y, 0)
end

local function boxOf(E)
    if E.box then return E.box end
    local x0, y0, x1, y1, w = math.huge, math.huge, -math.huge, -math.huge, 0.0
    for i, m in ipairs(E.m) do
        x0, y0, x1, y1 = math.min(x0, m.x), math.min(y0, m.y), math.max(x1, m.x), math.max(y1, m.y)
        w              = math.max(w, (E.s[1][i] - E.s[3][i]):length() / 2.0)
    end
    E.box = {x0 - w, y0 - w, x1 + w, y1 + w}
    return E.box
end

local function draped(E, p, height)
    local best, on = math.huge, false
    for _, m in ipairs(E.m) do
        local d = flat(p - m):length()
        if d < best then
            local now, was = core_terrain.getTerrainHeight(m), height(m)
            if now and was and math.abs(now - was) < 1e-3 then best, on = d, math.abs(now - m.z) <= onGround end
        end
    end
    return on
end

local function roadZ(q, height)
    local h = height and height(q)
    return (h and h > -1e6) and h or q.z
end

local driven = {epoch = -1, list = {}}

local function drivable()
    local names = scenetree.findClassObjects("DecalRoad") or {}
    local epoch = RoadLink.epoch()
    if driven.epoch == epoch and driven.n == #names and driven.first == names[1] and driven.last == names[#names] then return driven.list end
    local list = {}
    for _, nm in ipairs(names) do
        local obj = scenetree.findObject(nm)
        local dv  = obj and tonumber(obj:getField("drivability", 0))
        if dv and dv > 0 then list[#list + 1] = {id = obj:getID(), pid = tostring(obj:getOrCreatePersistentID())} end
    end
    driven = {epoch = epoch, n = #names, first = names[1], last = names[#names], list = list}
    return list
end

local function roadAt(p, height)
    local best, hit = roadNear, nil
    for _, r in ipairs(drivable()) do
        local E   = RoadLink.edges(r)
        local box = E and boxOf(E)
        if box and p.x > box[1] - roadNear and p.x < box[3] + roadNear and p.y > box[2] - roadNear and p.y < box[4] + roadNear then
            local m   = E.m
            local was = height and draped(E, p, height) and height or nil
            for i = 1, #m - 1 do
                local a, b = m[i], m[i + 1]
                local ab   = flat(b - a)
                local l2   = ab:dot(ab)
                if l2 > 1e-12 then
                    local t  = math.max(0.0, math.min(1.0, flat(p - a):dot(ab) / l2))
                    local q  = a + (b - a) * t
                    local hw = (E.s[1][i] - E.s[3][i]):length() / 2.0
                    local d  = flat(p - q):length() - hw
                    if d < best then
                        local L      = math.sqrt(l2)
                        local za, zb = roadZ(a, was), roadZ(b, was)
                        local z      = za + (zb - za) * t
                        best, hit    = d, {z = z, dir = ab / L, at = vec3(q.x, q.y, z), m = m, i = i, was = was}
                    end
                end
            end
        end
    end
    return hit
end

local function groundAt(p, side, width, height)
    local top = nil
    for k = 0, across - 1 do
        local q = p + side * (width * (k / (across - 1) - 0.5))
        local h = height(q)
        if h and h > -1e6 then top = math.max(top or -math.huge, h) end
    end
    return top
end

local function inwardOf(pts, atEnd)
    local n = #pts
    local d = atEnd and flat(pts[n - 1] - pts[n]) or flat(pts[2] - pts[1])
    if d:length() < 1e-9 then return nil end
    return d:normalized()
end

local function endHeight(pts, ws, atEnd, tunnel, road, height)
    height  = height or core_terrain.getTerrainHeight
    local n = #pts
    local p = atEnd and pts[n] or pts[1]
    local d = inwardOf(pts, atEnd)
    if not d then return nil end
    local side = vec3(-d.y, d.x, 0)
    road       = road or roadAt(p, height)
    if road then return road.z, "road" end
    if tunnel then
        local h = height(p)
        if h and h > -1e6 then return h, "ground" end
        return nil
    end
    local g = groundAt(p, side, atEnd and ws[n] or ws[1], height)
    if g then return g, "ground" end
    return nil
end

local function yawDir(deg)
    local r = math.rad(deg)
    return vec3(math.cos(r), math.sin(r), 0)
end

local function yawOf(d)
    return math.deg(math.atan2(d.y, d.x))
end

local function cumulative(pts)
    local s = {0.0}
    for i = 2, #pts do s[i] = s[i - 1] + flat(pts[i] - pts[i - 1]):length() end
    return s
end

local function profile(s, anchors)
    local z = {}
    for i = 1, #s do
        for k = 1, #anchors - 1 do
            local a, b = anchors[k], anchors[k + 1]
            if s[i] >= a.s - 1e-9 and s[i] <= b.s + 1e-9 then
                local t = (b.s - a.s > 1e-9) and (s[i] - a.s) / (b.s - a.s) or 0.0
                z[i]    = a.z + (b.z - a.z) * t
                break
            end
        end
    end
    for k = 2, #anchors - 1 do
        local a, m, b = anchors[k - 1], anchors[k], anchors[k + 1]
        local g1      = (m.z - a.z) / math.max(1e-9, m.s - a.s)
        local g2      = (b.z - m.z) / math.max(1e-9, b.s - m.s)
        local L       = math.min(curveK * math.abs(g2 - g1) * 100.0, (m.s - a.s), (b.s - m.s))
        if L > 1e-3 then
            local s0   = m.s - L / 2.0
            local lift = -(g2 - g1) * L / 8.0
            for i = 1, #s do
                local x = s[i] - s0
                if x > 0 and x < L then
                    local w = 0.5 + 0.5 * math.cos(math.pi * (x - L / 2.0) / (L / 2.0))
                    z[i]    = m.z - g1 * L / 2.0 + g1 * x + (g2 - g1) * x * x / (2.0 * L) + lift * w
                end
            end
        end
    end
    return z
end

local function radiusAt(a, b, c)
    local ab, bc, ca = flat(b - a):length(), flat(c - b):length(), flat(a - c):length()
    local cross      = math.abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
    if cross < 1e-9 then return math.huge end
    return ab * bc * ca / (2.0 * cross)
end

local function approach(road, sign)
    local m, step = road.m, (sign > 0) and -1 or 1
    local j       = (sign > 0) and road.i or road.i + 1
    local prev    = road.at
    local zp, far = road.z, 0.0
    while m[j] and far < leadBase do
        local d = flat(m[j] - prev):length()
        local z = roadZ(m[j], road.was)
        if far + d >= leadBase then
            zp, far = zp + (z - zp) * (leadBase - far) / d, leadBase
            break
        end
        prev, zp, far, j = m[j], z, far + d, j + step
    end
    if far < leadLeast then return nil end
    return math.max(-limits.grade, math.min(limits.grade, (road.z - zp) / far))
end

local function leadOf(pts, atEnd, road, user, join)
    local inward = inwardOf(pts, atEnd)
    if not inward then return nil end
    local l = nil
    if road then
        local along = road.dir:dot(inward)
        if math.abs(along) >= sameWay then
            local sign = (along > 0) and 1.0 or -1.0
            l          = {dir = road.dir * sign, grade = approach(road, sign)}
        end
    end
    if not l and join then l = {dir = inward, grade = join} end
    if user and user.yaw then return {dir = yawDir(user.yaw), grade = l and l.grade} end
    return l
end

local function fit(line)
    local pts, ws, ds = line.pts, line.ws, line.ds
    local n           = #pts
    local out, issues = {}, {}
    if n < 2 then return out, issues, {} end
    local floor = {}
    for i = 1, n do floor[i] = line.tunnel and (pts[i].z - ds[i]) or pts[i].z end
    local s       = cumulative(pts)
    local fixed   = line.fixed or {}
    local user    = line.ends or {}
    local roads   = {[1] = roadAt(pts[1], line.height), [n] = roadAt(pts[n], line.height)}
    local joins   = line.joins or {}
    local leads   = {leadOf(pts, false, roads[1], user[1], joins[1]), leadOf(pts, true, roads[n], user[2], joins[2])}
    local anchors = {}
    for i = 1, n do
        local z = nil
        if fixed[i] then
            z = floor[i]
        elseif i == 1 or i == n then
            z = endHeight(pts, ws, i == n, line.tunnel, roads[i], line.height) or floor[i]
        end
        if z then anchors[#anchors + 1] = {s = s[i], z = z, i = i, fixed = fixed[i]} end
    end
    local function lead(k, a, span)
        local l = leads[k]
        if not (l and l.grade) then return nil end
        local L = math.min(leadMax, span * leadPart)
        if L < 0.5 then return nil end
        return {s = a.s + ((k == 1) and L or -L), z = a.z + l.grade * L, lead = true}
    end
    if #anchors >= 2 then
        local first, last = anchors[1], anchors[#anchors]
        if first.i == 1 and not first.fixed then
            local v = lead(1, first, anchors[2].s - first.s)
            if v then table.insert(anchors, 2, v) end
        end
        if last.i == n and not last.fixed then
            local v = lead(2, last, last.s - anchors[#anchors - 1].s)
            if v then table.insert(anchors, #anchors, v) end
        end
    end
    local z = profile(s, anchors)
    for i = 1, n do out[i] = line.tunnel and (z[i] + ds[i]) or z[i] end
    for k = 2, #anchors do
        local a, b = anchors[k - 1], anchors[k]
        local g    = math.abs(b.z - a.z) / math.max(1e-9, b.s - a.s)
        if g > limits.grade + 1e-6 and not (a.lead or b.lead) then
            local pa, pb = pts[a.i], pts[b.i]
            local mid    = pa + (pb - pa) * 0.5
            issues[#issues + 1] = {p = vec3(mid.x, mid.y, (a.z + b.z) / 2.0), why = "grade", value = g}
        end
    end
    for i = 2, n - 1 do
        local r = radiusAt(pts[i - 1], pts[i], pts[i + 1])
        if r < limits.radius then issues[#issues + 1] = {p = vec3(pts[i].x, pts[i].y, out[i]), why = "bend", value = r} end
    end
    local moved = {}
    for _, i in ipairs({1, n}) do
        if roads[i] and not fixed[i] then moved[i] = roads[i].at end
    end
    local res = {}
    for k = 1, 2 do
        local l = leads[k]
        if l then
            local i, j = (k == 1) and 1 or n, (k == 1) and 2 or n - 1
            local g    = l.grade
            if not g then
                local span = flat(pts[j] - pts[i]):length()
                g          = (span > 1e-9) and (z[j] - z[i]) / span or 0.0
            end
            res[k] = {l.dir.x, l.dir.y, g}
        end
    end
    return out, issues, res, moved
end

local function userLead(pts, atEnd, raw)
    local user = type(raw) == "table" and {yaw = tonumber(raw.yaw), grade = tonumber(raw.grade)} or nil
    if not user or not (user.yaw or user.grade) then return nil end
    local n      = #pts
    local i, j   = atEnd and n or 1, atEnd and n - 1 or 2
    local inward = inwardOf(pts, atEnd)
    if not inward then return nil end
    local d    = user.yaw and yawDir(user.yaw) or inward
    local span = flat(pts[j] - pts[i]):length()
    local g    = user.grade and (user.grade / 100.0) or ((span > 1e-9) and (pts[j].z - pts[i].z) / span or 0.0)
    return {d.x, d.y, g}
end

local function leadsOf(pts, auto, str)
    local ok, d = pcall(jsonDecode, str or "")
    if not ok or type(d) ~= "table" then return nil end
    if auto then return {d.s, d.e} end
    return {userLead(pts, false, d.s), userLead(pts, true, d.e)}
end

local function knots(pts, leads)
    local n = #pts
    if n < 2 or type(leads) ~= "table" then return nil end
    local out = {}
    for k = 1, 2 do
        local l = leads[k]
        if type(l) == "table" and tonumber(l[1]) and tonumber(l[2]) and tonumber(l[3]) then
            local i, j = (k == 1) and 1 or n, (k == 1) and 2 or n - 1
            local d    = vec3(tonumber(l[1]), tonumber(l[2]), 0)
            local span = flat(pts[j] - pts[i]):length()
            if d:length() > 1e-6 and span > 1e-6 then
                d       = d:normalized()
                local a = math.min(knotMax, span * knotPart)
                local p = pts[i]
                out[k] = vec3(p.x + d.x * a, p.y + d.y * a, p.z + tonumber(l[3]) * a)
            end
        end
    end
    if not (out[1] or out[2]) then return nil end
    return out
end

local function banks(pts, off)
    local n   = #pts
    local out = {}
    for i = 2, n - 1 do
        if not (off and off[i]) then
            local a, b, c = pts[i - 1], pts[i], pts[i + 1]
            local t       = flat(c - a)
            local up      = vec3(0, 0, 1)
            if t:length() > 1e-9 then
                t          = t:normalized()
                local r    = radiusAt(a, b, c)
                local turn = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
                if r < math.huge and math.abs(turn) > 1e-9 then
                    local ang  = math.rad(bank.deg) * math.min(1.0, bank.radius / r)
                    local left = vec3(-t.y, t.x, 0) * ((turn > 0) and 1.0 or -1.0)
                    up         = vec3(0, 0, math.cos(ang)) + left * math.sin(ang)
                end
            end
            out[i] = up
        end
    end
    return out
end

local function samePlace(a, b)
    return math.abs(a[1] - b[1]) < fixTol and math.abs(a[2] - b[2]) < fixTol
end

M.limits    = limits
M.fit       = fit
M.samePlace = samePlace
M.userLead  = userLead
M.leadsOf   = leadsOf
M.knots     = knots
M.banks     = banks
M.yawOf     = yawOf
M.yawDir    = yawDir
M.bank      = bank

return M
