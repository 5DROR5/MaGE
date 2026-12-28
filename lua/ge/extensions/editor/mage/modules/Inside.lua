-- =============================================================================
-- MaGE - inner walls of a hollow building
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

M.step  = 0.05
M.least = 0.3
M.into  = 0.02
M.thick = 0.40
M.sink  = 0.015
M.gap   = 0.02
M.ops   = {w = {0.6, 3.0}, h = {1.0, 3.0}, sill = {0.0, 2.0}}
M.door  = {w = 0.9, h = 2.1}
M.cap   = 0.02
M.stair = {gap = 0.1, rise = 0.17, least = 0.6, run = 1.0, treadOut = 0.23, para = {t = 0.14, h = 0.9}, slab = 0.12, post = 0.1, width = 1.0, high = 30.0, pad = 0.35, foot = 0.1, near = 0.6}
M.ups   = {n = true, ["-n"] = true, u = true, ["-u"] = true}
M.lays  = {straight = true, u = true, l = true, ramp = true}
M.ramp  = {slope = 0.15, lane = 3.0, thick = 0.25, width = 4.0, most = 12.0, wall = 0.25, wallH = 1.1}
M.isRamp = function(lay) return lay == "ramp" end
M.looks = {slope = true, solid = true, wood = true, metal = true}
M.rails = {none = true, left = true, right = true, both = true}

-- =============================================================================
-- DATA
-- =============================================================================

local function num(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= v then return nil end
    return math.max(lo, math.min(hi, v))
end

local function cleanAnchor(a)
    if type(a) ~= "table" then return nil end
    local t = num(a.t, 0.0, 1.0)
    if not t then return nil end
    if type(a.w) == "string" and a.w ~= "" then return {w = a.w, t = t} end
    if type(a.g) == "string" and a.g ~= "" then return {g = a.g, t = t, s = (tonumber(a.s) or 1) < 0 and -1 or 1} end
    return nil
end

local function cleanOps(list)
    local out = {}
    for _, o in ipairs(type(list) == "table" and list or {}) do
        local at = type(o) == "table" and tonumber(o.at)
        if at then
            out[#out + 1] = {at = at, w = num(o.w, M.ops.w[1], M.ops.w[2]) or M.door.w, h = num(o.h, M.ops.h[1], M.ops.h[2]) or M.door.h,
                             sill = num(o.sill, M.ops.sill[1], M.ops.sill[2]) or 0.0, dae = type(o.dae) == "string" and o.dae ~= "" and o.dae or nil}
        end
    end
    table.sort(out, function(x, y) return x.at < y.at end)
    return out
end

M.clean = function(list)
    if type(list) ~= "table" then return nil end
    local out, used = {}, {}
    for _, e in ipairs(list) do
        local a   = type(e) == "table" and cleanAnchor(e.a)
        local gid = a and type(e.gid) == "string" and e.gid ~= "" and not used[e.gid] and e.gid
        if gid then
            local b   = cleanAnchor(e.b)
            local len = num(e.len, M.least, 200.0)
            if (b or len) and a.g ~= gid and not (b and b.g == gid) then
                used[gid]     = true
                out[#out + 1] = {a = a, b = b, len = (not b) and len or nil, ang = (not b) and (tonumber(e.ang) or 0.0) or nil,
                                 one = e.one == true or nil, gid = gid, ops = cleanOps(e.ops), tex = type(e.tex) == "string" and e.tex ~= "" and e.tex or nil}
            end
        end
    end
    return #out > 0 and out or nil
end

local function plainAnchor(a)
    if not a then return nil end
    if a.w then return {w = a.w, t = C.roundTo(a.t, 1000000)} end
    return {g = a.g, t = C.roundTo(a.t, 1000000), s = (a.s == -1) and -1 or nil}
end

M.encode = function(list)
    if not list or #list == 0 then return nil end
    local out = {}
    for i, e in ipairs(list) do
        local ops = {}
        for k, o in ipairs(e.ops or {}) do
            ops[k] = {at = C.roundTo(o.at, 1000), w = C.roundTo(o.w, 1000), h = C.roundTo(o.h, 1000), sill = (o.sill and o.sill > 0.0) and C.roundTo(o.sill, 1000) or nil, dae = o.dae}
        end
        out[i] = {a = plainAnchor(e.a), b = plainAnchor(e.b), len = e.len and C.roundTo(e.len, 1000) or nil, ang = e.ang and C.roundTo(e.ang, 10000) or nil,
                  one = e.one or nil, gid = e.gid, ops = #ops > 0 and ops or nil, tex = e.tex}
    end
    return out
end

M.cleanHoles = function(list)
    if type(list) ~= "table" then return nil end
    local out = {}
    for _, h in ipairs(list) do
        local pts = {}
        for _, q in ipairs(type(h) == "table" and type(h.pts) == "table" and h.pts or {}) do
            local x, y = type(q) == "table" and tonumber(q[1]), type(q) == "table" and tonumber(q[2])
            if x and y then pts[#pts + 1] = {x, y} end
        end
        if #pts >= 3 and (h.at == "floor" or h.at == "top" or h.at == "open") and type(h.src) == "string" then out[#out + 1] = {pts = pts, at = h.at, src = h.src} end
    end
    return #out > 0 and out or nil
end

M.encodeHoles = function(list)
    if not list or #list == 0 then return nil end
    local out = {}
    for i, h in ipairs(list) do
        local pts = {}
        for k, q in ipairs(h.pts) do pts[k] = {C.roundTo(q[1], 1000), C.roundTo(q[2], 1000)} end
        out[i] = {pts = pts, at = h.at, src = h.src}
    end
    return out
end

local tex = C.text

local function cleanCut(t)
    if type(t) ~= "table" or #t ~= 4 then return nil end
    local out = {}
    for i, q in ipairs(t) do
        local x, y = type(q) == "table" and tonumber(q[1]), type(q) == "table" and tonumber(q[2])
        if not (x and y) then return nil end
        out[i] = {x, y}
    end
    return out
end

M.cleanStairs = function(list)
    if type(list) ~= "table" then return nil end
    local out, used = {}, {}
    for _, e in ipairs(list) do
        local a      = type(e) == "table" and cleanAnchor(e.a)
        local sid    = a and a.w and type(e.sid) == "string" and e.sid ~= "" and not used[e.sid] and e.sid
        local s0, s1 = sid and tonumber(e.s0), sid and tonumber(e.s1)
        local d0, d1 = sid and tonumber(e.d0), sid and tonumber(e.d1)
        if s0 and s1 and d0 and d1 and s1 > s0 and d1 > d0 then
            used[sid]     = true
            local t       = type(e.tex) == "table" and e.tex or {}
            out[#out + 1] = {sid = sid, a = a, s0 = s0, s1 = s1, d0 = d0, d1 = d1, up = M.ups[e.up] and e.up or "n", lay = M.lays[e.lay] and e.lay or "straight",
                             turn = (e.turn == -1) and -1 or nil, look = M.looks[e.look] and e.look or "slope", rail = M.rails[e.rail] and e.rail or "both",
                             W = num(e.W, M.stair.least, 10.0), out = e.out == true or nil, h = e.out == true and num(e.h, 0.3, M.stair.high) or nil,
                             guard = (e.guard == true or e.safe == true) or nil, one = e.one == true or nil, full = e.out == true and e.full ~= nil and num(e.full, 0.3, 50.0) or nil,
                             tex = {tread = tex(t.tread), body = tex(t.body)}, notch = e.out == true and cleanCut(e.notch) or nil}
            if e.out == true then
                out[#out].land, out[#out].rise = num(e.land, 0.0, 6.0), num(e.rise, 0.0, M.stair.high)
                out[#out].para                 = e.para == true or nil
            end
        end
    end
    return #out > 0 and out or nil
end

M.encodeStairs = function(list)
    if not list or #list == 0 then return nil end
    local out = {}
    for i, e in ipairs(list) do
        local t = e.tex or {}
        out[i]  = {sid = e.sid, a = plainAnchor(e.a), s0 = C.roundTo(e.s0, 1000), s1 = C.roundTo(e.s1, 1000), d0 = C.roundTo(e.d0, 1000), d1 = C.roundTo(e.d1, 1000),
                   up = e.up, lay = (e.lay ~= "straight") and e.lay or nil, turn = e.turn, look = e.look, rail = e.rail, W = e.W and C.roundTo(e.W, 1000) or nil,
                   out = e.out, h = e.h and C.roundTo(e.h, 1000) or nil, full = e.full and C.roundTo(e.full, 1000) or nil, guard = e.guard, one = e.one, tex = (t.tread or t.body) and {tread = t.tread, body = t.body} or nil,
                   land = e.land and C.roundTo(e.land, 1000) or nil, rise = e.rise and C.roundTo(e.rise, 1000) or nil, para = e.para, notch = nil}
        if e.notch then
            out[i].notch = {}
            for k, q in ipairs(e.notch) do out[i].notch[k] = {C.roundTo(q[1], 1000), C.roundTo(q[2], 1000)} end
        end
    end
    return out
end

M.toLocal = function(frame, p)
    local d = C.flat(p) - frame.o
    local v = vec3(-frame.u.y, frame.u.x, 0)
    return {d:dot(frame.u), d:dot(v)}
end

M.toWorld = function(frame, q, z)
    local v = vec3(-frame.u.y, frame.u.x, 0)
    local p = frame.o + frame.u * q[1] + v * q[2]
    return vec3(p.x, p.y, z or 0.0)
end

-- =============================================================================
-- INSIDE
-- =============================================================================

local function lines(road, off, outer)
    if not (road.ring and road.outline and road.outlineCorner) then return nil end
    local path = {}
    for i, q in ipairs(road.outline) do path[i] = q end
    if #path > 3 and C.flat(path[1] - path[#path]):length() < 1e-4 then path[#path] = nil end
    local n = #path
    if n < 3 then return nil end
    local inn = (off > 0.0) and C.ringInset(path, off) or path
    local ids = C.wallIds(#road.ring, road.ring.soft, road.ring.ids)
    local top = road.points[1].z
    local out = {walls = {}, keys = {}, z0 = top - road.depths[1], z1 = top, t = off, th = M.thick, outer = outer}
    local key
    for i = 1, n do
        local node = road.outlineCorner[i]
        if node and ids[node] then key = ids[node] end
        if key then
            local w = out.walls[key]
            if not w then
                w                       = {key = key, pts = {inn[i]}}
                out.walls[key]          = w
                out.keys[#out.keys + 1] = key
            end
            w.pts[#w.pts + 1] = inn[i % n + 1]
        end
    end
    for _, k in ipairs(out.keys) do
        local w = out.walls[k]
        w.cum   = {0.0}
        for i = 2, #w.pts do w.cum[i] = w.cum[i - 1] + C.flat(w.pts[i] - w.pts[i - 1]):length() end
        w.len = w.cum[#w.cum]
    end
    return out
end

M.inner = function(road)
    local hl = road.windows and road.windows.hollow
    return hl and lines(road, hl.wall) or nil
end

M.outer = function(road)
    return lines(road, 0.0, true)
end

local function onLine(pts, cum, s)
    for i = 2, #pts do
        if s <= cum[i] + 1e-9 or i == #pts then
            local seg = cum[i] - cum[i - 1]
            local f   = (seg > 1e-9) and math.max(0.0, math.min(1.0, (s - cum[i - 1]) / seg)) or 0.0
            local a   = pts[i - 1]
            local d   = C.flat(pts[i] - a)
            local u   = (d:length() > 1e-9) and d:normalized() or vec3(1, 0, 0)
            return vec3(a.x + d.x * f, a.y + d.y * f, 0.0), u
        end
    end
    return nil
end

M.at = function(inner, key, t)
    local w = inner.walls[key]
    if not w or w.len < 1e-6 then return nil end
    local p, u = onLine(w.pts, w.cum, t * w.len)
    local n    = inner.outer and vec3(u.y, -u.x, 0) or vec3(-u.y, u.x, 0)
    return vec3(p.x, p.y, inner.z0), n, u
end

M.near = function(inner, q, free)
    local best = nil
    for _, k in ipairs(inner.keys) do
        local w = inner.walls[k]
        for i = 2, #w.pts do
            local dist, f = C.segNear(w.pts[i - 1], w.pts[i], q)
            local s       = w.cum[i - 1] + f * (w.cum[i] - w.cum[i - 1])
            if not best or dist < best.d then best = {key = k, s = s, d = dist} end
        end
    end
    if not best then return nil end
    local w = inner.walls[best.key]
    if not free then best.s = math.max(0.0, math.min(w.len, C.roundTo(best.s / M.step, 1) * M.step)) end
    best.t = (w.len > 1e-9) and best.s / w.len or 0.0
    best.p = M.at(inner, best.key, best.t)
    return best
end

M.spots = function(inner)
    local out = {}
    for _, k in ipairs(inner.keys) do
        for _, t in ipairs({0.0, 0.5}) do
            local p, n = M.at(inner, k, t)
            out[#out + 1] = {p = p, n = n, a = {w = k, t = t}}
        end
    end
    return out
end

-- =============================================================================
-- WALLS
-- =============================================================================

local function turn(v, ang)
    local c, s = math.cos(ang), math.sin(ang)
    return vec3(c * v.x - s * v.y, s * v.x + c * v.y, 0.0)
end

M.point = function(inner, done, a)
    if a.w then
        local p, n = M.at(inner, a.w, a.t)
        return p, n, true
    end
    local r = done[a.g]
    if not r then return nil end
    local d = C.flat(r.b - r.a)
    local u = (d:length() > 1e-9) and d:normalized() or vec3(1, 0, 0)
    local n = vec3(-u.y, u.x, 0) * a.s
    local p = r.a + d * a.t
    return p + n * (M.thick / 2.0), n, false
end

M.reach = function(h, t)
    local L = C.flat(h.b - h.a):length()
    local s = t * L
    if s < M.thick / 2.0 + 1e-3 and not h.wallA then h.extA = M.thick / 2.0 end
    if s > L - M.thick / 2.0 - 1e-3 and not (h.wallB and not h.freeB) then h.extB = M.thick / 2.0 end
end

M.resolve = function(inner, list)
    local out, byG, left = {}, {}, {}
    for i, e in ipairs(list or {}) do left[#left + 1] = i end
    local moved = true
    while moved and #left > 0 do
        moved      = false
        local rest = {}
        for _, i in ipairs(left) do
            local e          = list[i]
            local pa, na, wa = M.point(inner, byG, e.a)
            local pb, wb, nb = nil, nil, nil
            local wait       = not pa
            if pa and e.b then
                local q    = {M.point(inner, byG, e.b)}
                pb, wb, nb = q[1], q[3], q[2]
                wait       = not pb
            elseif pa then
                pb = pa + turn(na, e.ang or 0.0) * (e.len or M.least)
            end
            if wait then
                rest[#rest + 1] = i
            else
                moved = true
                if C.flat(pb - pa):length() >= M.least then
                    local key = e.a.w or (byG[e.a.g] and byG[e.a.g].key)
                    out[i]    = {a = pa, b = pb, ops = e.ops or {}, wallA = wa, wallB = wb, freeB = e.b == nil, at = i, key = key, gid = e.gid, tex = e.tex,
                                    nA = wa and na or nil, nB = wb and nb or nil}
                    byG[e.gid] = out[i]
                    for _, an in ipairs({e.a, e.b or false}) do
                        local h = an and an.g and byG[an.g]
                        if h then M.reach(h, an.t) end
                    end
                end
            end
        end
        left = rest
    end
    return out
end

-- =============================================================================
-- STAIRS
-- =============================================================================

local function dirOf(up, n, u)
    if up == "-n" then return n * -1.0 end
    if up == "u" then return u end
    if up == "-u" then return u * -1.0 end
    return n
end

M.stairsRect = function(lines, e)
    if not lines.walls[e.a.w] then return nil end
    local p, n, u = M.at(lines, e.a.w, e.a.t)
    p             = C.flat(p)
    if e.chord then
        local k    = e.chord / lines.walls[e.a.w].len
        local a, b = C.flat(M.at(lines, e.a.w, math.max(0.0, e.a.t - k))), C.flat(M.at(lines, e.a.w, math.min(1.0, e.a.t + k)))
        p, u       = (a + b) * 0.5, (b - a):normalized()
        n          = vec3(u.y, -u.x, 0)
    end
    local function at(s, d) return p + u * s + n * d end
    return {at(e.s0, e.d0), at(e.s1, e.d0), at(e.s1, e.d1), at(e.s0, e.d1)}, n, u
end

M.stairsSpec = function(lines, e, zb, H)
    local rect, n, u = M.stairsRect(lines, e)
    if not rect then return nil end
    local R      = dirOf((e.out and e.up == "n") and "-n" or e.up, n, u)
    local Wd     = vec3(R.y, -R.x, 0)
    local lo, hi = math.huge, -math.huge
    local wl, wh = math.huge, -math.huge
    for _, q in ipairs(rect) do
        lo, hi = math.min(lo, q:dot(R)), math.max(hi, q:dot(R))
        wl, wh = math.min(wl, q:dot(Wd)), math.max(wh, q:dot(Wd))
    end
    if e.out and e.full and (e.lay or "straight") == "straight" and H < e.full - 0.01 then
        lo   = hi - (hi - lo) * H / e.full
        rect = {R * lo + Wd * wl, R * lo + Wd * wh, R * hi + Wd * wh, R * hi + Wd * wl}
    end
    local X, Y = hi - lo, wh - wl
    if M.isRamp(e.lay) then
        if H > X * M.ramp.slope + 1e-3 then return nil, "too steep for a ramp: 15% at most, make it longer" end
        if Y < M.ramp.lane - 1e-3 then return nil, "too narrow for a ramp: 3 m a lane" end
        local base  = R * lo + Wd * wl
        local piece = {kind = "body", id = "rp" .. (e.sid or "new"), o = {x = base.x, y = base.y, z = zb}, u = {x = Wd.x, y = Wd.y, z = 0}, v = {x = R.x, y = R.y, z = 0},
                       pts = {{0, 0}, {Y, 0}, {Y, X}, {0, X}}, bulge = {0, 0, 0, 0}, rings = {{h = -M.ramp.thick, su = 1.0, sv = 1.0}, {h = 0.0, su = 1.0, sv = 1.0}},
                       lift = {edge = 3, dh = H, bend = 0.0, whole = not e.out or nil}, tex = {top = e.tex and e.tex.tread, side = e.tex and e.tex.body, bottom = e.tex and e.tex.body}}
        local t, walls = M.ramp.wall, {}
        for k, at in ipairs({0.0, Y - t}) do
            local wb = base + Wd * at
            walls[k] = {kind = "body", id = "rw" .. (e.sid or "new") .. k, o = {x = wb.x, y = wb.y, z = zb}, u = piece.u, v = piece.v,
                        pts = {{0, 0}, {t, 0}, {t, X}, {0, X}}, bulge = {0, 0, 0, 0}, rings = {{h = 0.0, su = 1.0, sv = 1.0}, {h = M.ramp.wallH, su = 1.0, sv = 1.0}},
                        lift = {edge = 3, dh = H, bend = 0.0, whole = true}, tex = {top = piece.tex.side, side = piece.tex.side, bottom = piece.tex.side}}
        end
        return {rect = rect, piece = piece, walls = walls, R = R, Wd = Wd, W = Y, Lp = X, zb = zb, H = H, ramp = true}
    end
    local gap  = M.stair.gap
    local turn = (e.turn == -1) and -1 or 1
    local land = 0.0
    local W, Lp
    if e.lay == "u" then
        W, Lp = (Y - gap) / 2.0, X - (Y - gap) / 2.0
    elseif e.lay == "l" then
        W  = math.min(e.W or M.stair.width, Y - M.stair.least, X - M.stair.least)
        Lp = X - W
    else
        land  = e.out and e.land or 0.0
        W, Lp = Y, X - land
    end
    if W < M.stair.least then return nil, "too narrow for stairs" end
    if Lp < ((e.out and e.land) and 2.0 * M.stair.treadOut or M.stair.run) then return nil, "too short for stairs" end
    if H < 0.3 then return nil, "too low for stairs" end
    local k = math.max(1, math.floor(H / ((e.lay ~= "straight") and 2 or 1) / M.stair.rise + 0.5))
    if Lp / k < require("editor/mage/modules/Shapes").stairOf.tread[1] - 1e-6 then return nil, "too short for stairs up this height: the steps would be too narrow to stand on" end
    local base = R * lo + Wd * wl
    if e.lay ~= "straight" and turn == -1 then base = R * lo + Wd * (wh - W) end
    local piece = {kind = "steps", id = "st" .. (e.sid or "new"), o = {x = base.x, y = base.y, z = zb}, u = {x = Wd.x, y = Wd.y, z = 0}, v = {x = R.x, y = R.y, z = 0},
                   pts = {{0, 0}, {W, 0}, {W, Lp}, {0, Lp}}, bulge = {0, 0, 0, 0}, n = 5, h = H, rise = M.stair.rise, style = e.look,
                   layout = (e.lay ~= "straight") and e.lay or nil, rail = (e.rail ~= "none") and e.rail or nil, turn = (turn == -1) and -1 or nil,
                   half = (e.lay ~= "straight") or nil, land = (e.lay ~= "straight") and W or nil, gap = gap, noTop = (e.lay ~= "straight" and not e.out) or nil,
                   tex = {tread = e.tex and e.tex.tread, side = e.tex and e.tex.body, riser = e.tex and e.tex.body, bottom = e.tex and e.tex.body, frame = e.tex and e.tex.body}}
    local spec = {rect = rect, piece = piece, R = R, Wd = Wd, W = W, Lp = Lp, zb = zb, H = H}
    if e.out and e.land then M.landing(spec, e, n, land) end
    return spec
end

local function slabOf(spec, id, at, w, l, h0, h1, lift)
    local o   = C.flat(vec3(spec.piece.o.x, spec.piece.o.y, 0)) + spec.Wd * at[1] + spec.R * at[2]
    local tex = spec.piece.tex
    return {kind = "body", id = id, o = {x = o.x, y = o.y, z = spec.zb}, u = {x = spec.Wd.x, y = spec.Wd.y, z = 0}, v = {x = spec.R.x, y = spec.R.y, z = 0},
            pts = {{0, 0}, {w, 0}, {w, l}, {0, l}}, bulge = {0, 0, 0, 0}, rings = {{h = h0, su = 1.0, sv = 1.0}, {h = h1, su = 1.0, sv = 1.0}},
            lift = {edge = 3, dh = lift or 0.0, bend = 0.0, whole = true}, tex = {top = tex.tread, side = tex.side, bottom = tex.side}}
end

M.landing = function(spec, e, n, land)
    local id, W, Lp, H = e.sid or "new", spec.W, spec.Lp, spec.H
    local list         = {}
    if land > 0.0 and e.look == "wood" then
        local s, p = M.stair.slab, M.stair.post
        list[1]    = slabOf(spec, "sl" .. id, {0.0, Lp}, W, land, H - s, H)
        for k, at in ipairs({{0.0, Lp}, {W - p, Lp}, {0.0, Lp + land - p}, {W - p, Lp + land - p}}) do list[#list + 1] = slabOf(spec, "sp" .. id .. k, at, p, p, 0.0, H - s) end
    elseif land > 0.0 then
        list[1] = slabOf(spec, "sl" .. id, {0.0, Lp}, W, land, 0.0, H)
    end
    local along = math.abs(spec.R:dot(n)) < 0.5
    local open  = along and ((spec.Wd:dot(n) > 0) and 0.0 or W) or nil
    if e.para then
        local t, h = M.stair.para.t, M.stair.para.h
        for k, x in ipairs({0.0, W}) do
            if x ~= open then
                local at = (x > 0.0) and W - t or 0.0
                list[#list + 1] = slabOf(spec, "pa" .. id .. k, {at, 0.0}, t, Lp, 0.0, h, H)
                if land > 0.0 then list[#list + 1] = slabOf(spec, "pb" .. id .. k, {at, Lp}, t, land, H, H + h) end
            end
        end
        if along then list[#list + 1] = slabOf(spec, "pc" .. id, {0.0, Lp + land - t}, W, t, H, H + h) end
    elseif e.rail ~= "none" then
        local inn = 0.05
        local function P(x, y) return C.flat(vec3(spec.piece.o.x, spec.piece.o.y, 0)) + spec.Wd * x + spec.R * y end
        spec.guards         = {}
        spec.piece.light    = true
        spec.railTex        = (e.look == "wood") and spec.piece.tex.side or nil
        spec.piece.tex.rail = spec.railTex
        if along then
            local x, back = (open == 0.0) and W - inn or inn, (open == 0.0) and 0.02 or W - 0.02
            spec.guards[1] = {P(x, Lp), P(x, Lp + land - inn), P(back, Lp + land - inn)}
            spec.piece.rail = (x < W / 2.0) and "left" or "right"
        elseif land > 0.0 then
            for k, x in ipairs({inn, W - inn}) do spec.guards[k] = {P(x, Lp), P(x, Lp + land - 0.02)} end
        end
    end
    spec.walls = list
end

M.stairsPlan = function(spec)
    if spec.ramp then
        local pc  = spec.piece
        local o   = vec3(pc.o.x, pc.o.y, 0)
        local u   = vec3(pc.u.x, pc.u.y, 0)
        local v   = vec3(pc.v.x, pc.v.y, 0)
        local box = {o, o + u * spec.W, o + u * spec.W + v * spec.Lp, o + v * spec.Lp}
        return {flights = {box}, lands = {}, steps = {}, box = box, k = 0, first = {box[1], box[2]}, last = {box[4], box[3]}, ramp = true}
    end
    local S  = require("editor/mage/modules/Shapes")
    local so = S.stairsOf(spec.piece)
    if not so then return nil end
    local pc = spec.piece
    local o  = vec3(pc.o.x, pc.o.y, 0)
    local u  = vec3(pc.u.x, pc.u.y, 0)
    local v  = vec3(pc.v.x, pc.v.y, 0)
    local function W3(q) return o + u * q[1] + v * q[2] end
    local out = {flights = {}, lands = {}, steps = {}}
    local lo  = {math.huge, math.huge}
    local hi  = {-math.huge, -math.huge}
    local function grow(q)
        lo = {math.min(lo[1], q[1]), math.min(lo[2], q[2])}
        hi = {math.max(hi[1], q[1]), math.max(hi[2], q[2])}
    end
    for _, F in ipairs(so.flights) do
        local function P(x, s) return {F.P[1] + F.d[1] * s + F.rg[1] * x, F.P[2] + F.d[2] * s + F.rg[2] * x} end
        local q = {P(0, 0), P(so.W, 0), P(so.W, so.L), P(0, so.L)}
        for _, x in ipairs(q) do grow(x) end
        out.flights[#out.flights + 1] = {W3(q[1]), W3(q[2]), W3(q[3]), W3(q[4])}
        for k = 1, so.k - 1 do out.steps[#out.steps + 1] = {W3(P(0, so.t * k)), W3(P(so.W, so.t * k))} end
        out.last  = {W3(P(0, so.L)), W3(P(so.W, so.L))}
        out.first = out.first or {W3(P(0, 0)), W3(P(so.W, 0))}
    end
    for _, ld in ipairs(so.lands) do
        if ld.c then
            for _, x in ipairs(ld.c) do grow(x) end
            out.lands[#out.lands + 1] = {W3(ld.c[1]), W3(ld.c[2]), W3(ld.c[3]), W3(ld.c[4])}
        end
    end
    out.box = {W3(lo), W3({hi[1], lo[2]}), W3(hi), W3({lo[1], hi[2]})}
    out.k   = so.k
    if #so.lands > 0 and so.lands[#so.lands].top then
        local ld = so.lands[#so.lands]
        out.last = {W3(ld.c[2]), W3(ld.c[3])}
    end
    return out
end

local function onSeg(a, b, q)
    local d = b - a
    local L = d:length()
    if L < 1e-9 then return nil end
    local s   = (q - a):dot(d) / L
    local off = (q - a - d * (s / L)):length()
    return (off < 0.02 and s > -0.02 and s < L + 0.02) and s or nil
end

M.guardPath = function(box, A, B)
    local n = #box
    for i = 1, n do
        local a, b   = box[i], box[i % n + 1]
        local sa, sb = onSeg(a, b, A), onSeg(a, b, B)
        if sa and sb then
            local first, second = A, B
            if sa > sb then first, second = B, A end
            local out = {second}
            for k = 1, n do out[#out + 1] = box[(i + k - 1) % n + 1] end
            out[#out + 1] = first
            return out
        end
    end
    local out = {}
    for i = 1, n + 1 do out[i] = box[(i - 1) % n + 1] end
    return out
end

M.guardStep  = 0.05
M.guardLeast = 0.3

local function inOpen(polys, q, strict)
    for _, poly in ipairs(polys) do
        local near = false
        for i = 1, #poly do
            if C.segNear(poly[i], poly[i % #poly + 1], q) < M.guardStep then near = true end
        end
        if strict then
            if C.inPoly(poly, q) and not near then return true end
        elseif near or C.inPoly(poly, q) then
            return true
        end
    end
    return false
end

M.guardCut = function(path, polys, strict)
    if #polys == 0 then return {path} end
    local runs, cur = {}, nil
    local function close()
        if cur and #cur >= 2 then
            local L = 0.0
            for k = 2, #cur do L = L + (cur[k] - cur[k - 1]):length() end
            if L >= M.guardLeast then runs[#runs + 1] = cur end
        end
        cur = nil
    end
    for k = 1, #path - 1 do
        local a, b = C.flat(path[k]), C.flat(path[k + 1])
        local L    = (b - a):length()
        local n    = math.max(1, math.ceil(L / M.guardStep))
        local was  = nil
        for j = 0, n do
            local q    = a + (b - a) * (j / n)
            local free = not inOpen(polys, q, strict)
            if free then
                if not cur then cur = {q} elseif j == 0 or j == n or not was then cur[#cur + 1] = q end
            else
                if cur and was and j > 0 then cur[#cur + 1] = a + (b - a) * ((j - 1) / n) end
                close()
            end
            was = free
        end
        if cur and (cur[#cur] - b):length() > 1e-6 then cur[#cur + 1] = b end
    end
    close()
    local out = {}
    for _, r in ipairs(runs) do
        local slim = {r[1]}
        for k = 2, #r do
            if (r[k] - slim[#slim]):length() > 1e-4 then slim[#slim + 1] = r[k] end
        end
        if #slim >= 2 then out[#out + 1] = slim end
    end
    return out
end

M.safePath = function(box, first, last)
    local n, skip = #box, {}
    for i = 1, n do
        local a, b = box[i], box[i % n + 1]
        for _, e in ipairs({first, last}) do
            if e and onSeg(a, b, e[1]) and onSeg(a, b, e[2]) then skip[i] = true end
        end
    end
    local start = nil
    for i = 1, n do if skip[i] then start = i end end
    if not start then
        local out = {}
        for i = 1, n + 1 do out[i] = box[(i - 1) % n + 1] end
        return {out}
    end
    local runs, cur = {}, nil
    for k = 1, n do
        local i = (start + k - 1) % n + 1
        if skip[i] then
            if cur then runs[#runs + 1] = cur end
            cur = nil
        else
            cur = cur or {box[i]}
            cur[#cur + 1] = box[i % n + 1]
        end
    end
    if cur then runs[#runs + 1] = cur end
    return runs
end

M.guardOut = 0.05

M.guardShift = function(box, q)
    local c, n = vec3(0, 0, 0), #box
    for _, p in ipairs(box) do c = c + C.flat(p) end
    c       = c / n
    local d = vec3(0, 0, 0)
    for i = 1, n do
        local a, b = C.flat(box[i]), C.flat(box[i % n + 1])
        if onSeg(a, b, C.flat(q)) then
            local e = (b - a):normalized()
            local m = vec3(-e.y, e.x, 0)
            if m:dot((a + b) * 0.5 - c) < 0 then m = m * -1.0 end
            d = d + m
        end
    end
    return q + d * M.guardOut
end

M.guardRuns = function(plan, opens)
    local f    = plan.first
    local mid  = f and (C.flat(f[1]) + C.flat(f[2])) * 0.5
    local up   = mid and inOpen(opens, mid) or false
    local runs = up and M.safePath(plan.box, plan.first, plan.last) or {M.guardPath(plan.box, plan.last[1], plan.last[2])}
    local out  = {}
    for _, run in ipairs(runs) do
        for _, r in ipairs(M.guardCut(run, opens, true)) do
            local moved = {}
            for k, q in ipairs(r) do moved[k] = M.guardShift(plan.box, q) end
            out[#out + 1] = moved
        end
    end
    return out
end

M.footing = function(spec)
    local e, pc = spec.e, spec.piece
    if e.lay and e.lay ~= "straight" then return end
    local o    = vec3(pc.o.x, pc.o.y, 0)
    local L    = spec.Lp + (e.land or 0.0)
    local wood = e.look == "wood" or e.look == "metal"
    local far  = wood and math.min(L, M.stair.pad) or L
    local function lowest(x0, x1, y0, y1)
        local low = math.huge
        local n   = math.max(1, math.ceil((y1 - y0) / 0.5))
        for i = 0, 2 do
            for j = 0, n do
                local q = o + spec.Wd * (x0 + (x1 - x0) * i / 2) + spec.R * (y0 + (y1 - y0) * j / n)
                local z = core_terrain.getTerrainHeight(vec3(q.x, q.y, 0))
                if z and z > -1e6 then low = math.min(low, z) end
            end
        end
        return low
    end
    local deep = spec.zb - lowest(0.0, spec.W, 0.0, far)
    if deep > 0.01 and deep < math.huge then
        spec.walls                  = spec.walls or {}
        spec.walls[#spec.walls + 1] = slabOf(spec, "ft" .. (e.sid or "new"), {0.0, 0.0}, spec.W, far, -deep - M.stair.foot, 0.0)
    end
    for _, w in ipairs(wood and spec.walls or {}) do
        if w.id:sub(1, 2) == "sp" then
            local x, y   = vec3(w.o.x, w.o.y, 0) - o, M.stair.post
            local sx, sy = x:dot(spec.Wd), x:dot(spec.R)
            local d      = spec.zb - lowest(sx, sx + y, sy, sy + y)
            if d > 0.01 and d < math.huge then w.rings[1].h = -d - M.stair.foot end
        end
    end
end

M.atDoor = function(road, lines, e)
    local half = (e.land or 0.0) / 2.0
    local own  = (e.up == "n" and math.abs(e.s0 + e.s1) < 2e-3) or (e.up == "u" and math.abs(e.s1 - half) < 2e-3) or (e.up == "-u" and math.abs(e.s0 + half) < 2e-3)
    local w    = lines.walls[e.a.w]
    if e.sid ~= "entry" or not own or e.d0 ~= 0.0 or not w then return e end
    local Window = require("editor/mage/core/Window")
    for _, fl in ipairs(road.windows.floors) do
        if fl.at and not fl.park and fl.face == e.a.w and (fl.sill or 0.0) <= 0.1 then
            local s    = Window.rowAt(fl, w.len, road.windows.margin or 0.0)
            local name = C.wallName(e.a.w)
            if name == "left" or name == "start" then s = w.len - s end
            if math.abs(s - e.a.t * w.len) > M.stair.near then return e end
            local out = shallowcopy(e)
            out.a     = {w = e.a.w, t = s / w.len}
            out.chord = (fl.width or 1.0) / 2.0
            return out
        end
    end
    return e
end

M.toDoor = function(list, placed)
    for _, sp in ipairs(list or {}) do
        for _, pl in ipairs(sp.e.chord and placed or {}) do
            if pl.row.at and not pl.row.park and pl.wall == sp.e.a.w and pl.face == "right" and not pl.gone and pl.along then
                local u   = C.flat(pl.along):normalized()
                local mid = M.at(sp.lines, sp.e.a.w, sp.e.a.t)
                local d   = C.flat(pl.origin - mid):dot(u) - (sp.moved or 0.0)
                if math.abs(d) > 1e-3 and math.abs(d) < M.stair.near then
                    sp.moved     = (sp.moved or 0.0) + d
                    local pieces = {sp.piece}
                    for _, w in ipairs(sp.walls or {}) do pieces[#pieces + 1] = w end
                    for _, pc in ipairs(pieces) do pc.o = {x = pc.o.x + u.x * d, y = pc.o.y + u.y * d, z = pc.o.z} end
                    for _, run in ipairs(sp.guards or {}) do for k, q in ipairs(run) do run[k] = q + u * d end end
                end
                break
            end
        end
    end
end

M.stairsAll = function(road)
    local list = road.windows and road.windows.stairs
    if not list then return nil end
    local hollow = road.windows.hollow
    local inner  = hollow and M.inner(road)
    local outer  = M.outer(road)
    local out    = {}
    local opens  = {}
    for _, h in ipairs(road.windows.holes or {}) do
        if h.at == "open" and road.frame then
            local poly = {}
            for k, q in ipairs(h.pts) do poly[k] = C.flat(M.toWorld(road.frame, q, 0)) end
            opens[#opens + 1] = poly
        end
    end
    for _, e in ipairs(list) do
        local lines = e.out and outer or inner
        local spec  = nil
        if lines then
            local top = road.points[1].z
            local z0  = top - road.depths[1]
            if e.out then
                e    = M.atDoor(road, lines, e)
                spec = M.stairsSpec(lines, e, z0 + M.cap - (e.h or 1.0), e.h or 1.0)
            else
                spec = M.stairsSpec(lines, e, z0 + M.cap, top - z0)
            end
        end
        if spec then
            spec.e, spec.plan = e, M.stairsPlan(spec)
            spec.lines        = lines
            if e.out and not spec.ramp then M.footing(spec) end
            if spec.plan and not e.out and e.guard then
                spec.guards = M.guardRuns(spec.plan, opens)
                spec.guard  = spec.guards[1]
            end
            out[#out + 1] = spec
        end
    end
    return out
end

-- =============================================================================
-- GEOMETRY
-- =============================================================================

local function holesOf(ops, s0, s1, z0, z1)
    local out = {}
    for _, o in ipairs(ops) do
        local a, b = math.max(s0 + 0.05, o.at - o.w / 2.0), math.min(s1 - 0.05, o.at + o.w / 2.0)
        local lo   = z0 + o.sill
        local hi   = math.min(z1 - 0.05, lo + o.h)
        if b - a > 0.1 and hi - lo > 0.1 then out[#out + 1] = {a, b, lo, hi, o} end
    end
    return out
end

M.ends = function(r, thick)
    local d   = C.flat(r.b - r.a)
    local L   = d:length()
    local u   = d / L
    local nrm = vec3(-u.y, u.x, 0)
    local h2  = thick / 2.0
    local function cut(n, base, ext)
        local out = {}
        for _, side in ipairs({1, -1}) do
            local k = n and u:dot(n)
            if n and math.abs(k) > 0.2 then
                out[side] = base - (M.into + h2 * side * nrm:dot(n)) / k
            else
                out[side] = base + ext
            end
        end
        return out
    end
    local a = r.wallA and cut(r.nA, 0.0, -M.into) or {[1] = -(r.extA or 0.0), [-1] = -(r.extA or 0.0)}
    local b = (r.wallB and not r.freeB) and cut(r.nB, L, M.into) or {[1] = L + (r.extB or 0.0), [-1] = L + (r.extB or 0.0)}
    return a, b, u, nrm, L
end

M.faces = function(r, z0, z1, thick)
    local W            = require("editor/mage/core/Window")
    local A, B, u, nrm = M.ends(r, thick)
    local h2           = thick / 2.0
    local holes        = holesOf(r.ops, math.max(A[1], A[-1]), math.min(B[1], B[-1]), z0, z1)
    local out          = {}
    local function at(side, s, z) return vec3(r.a.x + u.x * s + nrm.x * h2 * side, r.a.y + u.y * s + nrm.y * h2 * side, z) end
    local function face(vs, ss, zs, n) out[#out + 1] = {vs = vs, s = ss, z = zs, n = n} end
    for _, side in ipairs({1, -1}) do
        local P, ring, hs = {}, {}, {}
        local function put(s, z)
            P[#P + 1] = {x = s, z = z}
            return #P
        end
        for _, q in ipairs({{A[side], z0}, {B[side], z0}, {B[side], z1}, {A[side], z1}}) do ring[#ring + 1] = put(q[1], q[2]) end
        for _, h in ipairs(holes) do hs[#hs + 1] = {put(h[1], h[3]), put(h[2], h[3]), put(h[2], h[4]), put(h[1], h[4])} end
        W.triFill(P, ring, hs, function(i, j, k)
            local vs, ss, zs = {}, {}, {}
            for m, q in ipairs({P[i], P[j], P[k]}) do vs[m], ss[m], zs[m] = at(side, q.x, q.z), q.x, q.z end
            face(vs, ss, zs, nrm * side)
        end)
    end
    for _, h in ipairs(holes) do
        local a, b, lo, hi = h[1], h[2], h[3], h[4]
        face({at(1, a, lo), at(-1, a, lo), at(-1, a, hi), at(1, a, hi)}, {a, a, a, a}, {lo, lo, hi, hi}, u)
        face({at(1, b, lo), at(-1, b, lo), at(-1, b, hi), at(1, b, hi)}, {b, b, b, b}, {lo, lo, hi, hi}, u * -1)
        face({at(1, a, hi), at(-1, a, hi), at(-1, b, hi), at(1, b, hi)}, {a, a, b, b}, {hi, hi, hi, hi}, vec3(0, 0, -1))
        if lo > z0 + 0.01 then face({at(1, a, lo), at(-1, a, lo), at(-1, b, lo), at(1, b, lo)}, {a, a, b, b}, {lo, lo, lo, lo}, vec3(0, 0, 1)) end
    end
    local function cap(E, n)
        local p, q = at(1, E[1], z0), at(-1, E[-1], z0)
        local nn   = vec3(-(q - p).y, (q - p).x, 0):normalized()
        if nn:dot(n) < 0 then nn = nn * -1.0 end
        face({p, q, at(-1, E[-1], z1), at(1, E[1], z1)}, {0, thick, thick, 0}, {z0, z0, z1, z1}, nn)
    end
    cap(A, u * -1)
    cap(B, u)
    return out, holes, u, nrm
end

M.box = function(r, thick)
    local d = C.flat(r.b - r.a)
    local u = d:normalized()
    local n = vec3(-u.y, u.x, 0) * (thick / 2.0)
    local a = r.a - u * (r.extA or 0.0)
    local b = r.b + u * (r.extB or 0.0)
    return {a + n, b + n, b - n, a - n}
end

-- =============================================================================
-- ENTRIES
-- =============================================================================

M.entry = {slope = 0.15, inset = 0.1, wallT = 0.12}

local function convexHit(A, B)
    for _, P in ipairs({A, B}) do
        for i = 1, #P do
            local a, b               = P[i], P[i % #P + 1]
            local ax                 = vec3(-(b.y - a.y), b.x - a.x, 0)
            local lo1, hi1, lo2, hi2 = math.huge, -math.huge, math.huge, -math.huge
            for _, q in ipairs(A) do local d = q:dot(ax) lo1, hi1 = math.min(lo1, d), math.max(hi1, d) end
            for _, q in ipairs(B) do local d = q:dot(ax) lo2, hi2 = math.min(lo2, d), math.max(hi2, d) end
            if hi1 <= lo2 + 1e-4 or hi2 <= lo1 + 1e-4 then return false end
        end
    end
    return true
end

M.entryKey = function(pl)
    return tostring(pl.wall or pl.face) .. ":" .. tostring(pl.fi or 0) .. ":" .. tostring(pl.slot or 0)
end

M.cleanEntries = function(t)
    if type(t) ~= "table" then return nil end
    local out = {}
    for k, e in pairs(t) do
        if type(k) == "string" and type(e) == "table" then
            local tx = type(e.tex) == "table" and e.tex or {}
            out[k]   = {look = M.looks[e.look] and e.look or nil, rail = M.rails[e.rail] and e.rail or nil, off = e.off == true or nil,
                        tex = {tread = tex(tx.tread), body = tex(tx.body)}}
        end
    end
    return next(out) and out or nil
end

M.encodeEntries = function(t)
    if not (t and next(t)) then return nil end
    local out = {}
    for k, e in pairs(t) do
        local tx = e.tex or {}
        out[k]   = {look = e.look, rail = e.rail, off = e.off, tex = (tx.tread or tx.body) and {tread = tx.tread, body = tx.body} or nil}
    end
    return out
end

M.entries = function(road, placed, floor, wallT, own)
    local inner = road.windows and road.windows.hollow and M.inner(road)
    if not inner then return {} end
    local poly = {}
    for _, k in ipairs(inner.keys) do
        local w = inner.walls[k]
        for i = 1, #w.pts - 1 do poly[#poly + 1] = C.flat(w.pts[i]) end
    end
    local blocks = {}
    for _, r in pairs(road.inside or {}) do blocks[#blocks + 1] = M.box(r, M.thick) end
    for _, sp in ipairs(road.stairs or {}) do
        if sp.plan and not sp.e.out then blocks[#blocks + 1] = sp.plan.box end
    end
    local out, seen = {}, {}
    for _, pl in ipairs(placed or {}) do
        local low = pl.slant and pl.slant.z or pl.origin.z
        local H   = pl.lo and (floor - low) or 0.0
        if seen[M.entryKey(pl)] then H = 0.0 end
        seen[M.entryKey(pl)] = true
        if pl.lo and not pl.exit and not pl.flat and H >= (pl.slant and M.stair.gap or M.stair.rise) and pl.inward and C.flat(pl.inward):length() > 1e-9 then
            local key  = M.entryKey(pl)
            local over = own and own[key] or {}
            local v    = C.flat(pl.inward):normalized()
            if not C.inPoly(poly, C.flat(pl.origin) + v * (wallT + 0.1)) then v = v * -1.0 end
            local u    = vec3(v.y, -v.x, 0)
            local park = pl.row and pl.row.park and true or false
            local W    = math.max(M.stair.least, pl.width or 1.0)
            local L, k, t
            if park then
                L = math.ceil(H / M.entry.slope / M.step) * M.step
            else
                k = math.max(1, math.floor(H / M.stair.rise + 0.5))
                t = require("editor/mage/modules/Shapes").treadFor(H / k)
                L = k * t
            end
            local ip      = C.flat(pl.origin) + v * wallT
            local o       = ip - u * (W / 2.0)
            local box     = {o, o + u * W, o + u * W + v * L, o + v * L}
            local ok, why = true, nil
            for _, q in ipairs(box) do
                local c = (box[1] + box[3]) * 0.5
                if not C.inPoly(poly, q + (c - q):normalized() * M.entry.inset) then
                    ok, why = false, park and "the ramp needs more room inside the wall: at 15% at most it is longer than the room"
                                         or "the stairs from the door up to the floor do not fit inside the walls"
                end
            end
            if ok then
                for _, b in ipairs(blocks) do
                    if convexHit(box, b) then ok, why = false, park and "the ramp runs into a wall or stairs inside" or "the stairs from the door run into a wall or stairs inside" end
                end
            end
            if over.off then ok, why = false, "switched off in the stairs group" end
            local piece = nil
            if pl.slant then
                piece = nil
            elseif park then
                piece = {kind = "body", id = "en" .. key, o = {x = o.x, y = o.y, z = pl.origin.z}, u = {x = u.x, y = u.y, z = 0}, v = {x = v.x, y = v.y, z = 0},
                         pts = {{0, 0}, {W, 0}, {W, L}, {0, L}}, bulge = {0, 0, 0, 0}, tex = {top = over.tex and over.tex.tread, side = over.tex and over.tex.body, bottom = over.tex and over.tex.body},
                         rings = {{h = -0.2, su = 1.0, sv = 1.0}, {h = 0.0, su = 1.0, sv = 1.0}}, lift = {edge = 3, dh = H, bend = 0.0}}
            else
                piece = {kind = "steps", id = "en" .. key, o = {x = o.x, y = o.y, z = pl.origin.z}, u = {x = u.x, y = u.y, z = 0}, v = {x = v.x, y = v.y, z = 0},
                         pts = {{0, 0}, {W, 0}, {W, L}, {0, L}}, bulge = {0, 0, 0, 0}, n = 5, h = H, rise = M.stair.rise, style = over.look or "solid",
                         rail = (over.rail and over.rail ~= "none") and over.rail or nil,
                         tex = {tread = over.tex and over.tex.tread, side = over.tex and over.tex.body, riser = over.tex and over.tex.body, bottom = over.tex and over.tex.body, frame = over.tex and over.tex.body}}
            end
            out[#out + 1] = {key = key, park = park, box = box, ok = ok, why = why, piece = piece, foot = low, floor = floor, H = H, L = L, W = W, u = u, v = v, over = over}
        end
    end
    return out
end

return M
