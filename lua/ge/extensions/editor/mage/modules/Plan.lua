-- =============================================================================
-- MaGE - the building plan: walls, roof and stairs drawn on a floor seen from above
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local W     = require("editor/mage/core/Window")
local R     = require("editor/mage/core/Roof")
local Store = require("editor/mage/modules/Store")
local B     = require("editor/mage/modules/Building")
local Bl    = require("editor/mage/modules/Blocks")
local In    = require("editor/mage/modules/Inside")
local Lk    = require("editor/mage/modules/Links")

M.angStep = math.rad(15)
M.angPull = math.rad(4)
M.near    = 1.5
M.st      = {layer = "walls", fid = nil, all = true, sel = nil, draw = nil, press = nil, drag = nil, slice = nil, tip = nil, cut = nil,
             stairs = {lay = "straight", look = "slope", rail = "both", guard = true, out = false, turn = 1}}

local E = {}

M.onSlice = function() end
M.onFace  = function() end
M.faces   = function() return nil end

M.init = function(env)
    E = env
end

-- =============================================================================
-- FLOORS
-- =============================================================================

M.blockOf = function(fid)
    for _, b in ipairs(B.blocks()) do
        for k, id in ipairs(b.ids) do
            if id == fid then return b, k end
        end
    end
    return nil
end

local function frameOfRaw(fid)
    local raw = B.rawNodes(fid) or {}
    local a   = raw[1] and vec3(raw[1][1], raw[1][2], 0) or vec3(0, 0, 0)
    local b   = raw[2] and vec3(raw[2][1], raw[2][2], 0) or a + vec3(1, 0, 0)
    local u   = C.flat(b - a)
    return {o = a, u = (u:length() > 1e-9) and u:normalized() or vec3(1, 0, 0)}
end

M.frameOf = function(fid)
    local b = M.blockOf(fid)
    return frameOfRaw(b and b.ids[1] or fid)
end

local memo = {views = {}, cfgs = {}}

local function sigOf(fid)
    local obj = fid and Store.find(fid)
    if not obj then return nil end
    local parts = {C.objDyn(obj, B.windowsField()) or "", C.objDyn(obj, B.buildingField()) or ""}
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        parts[#parts + 1] = string.format("%.3f,%.3f,%.3f", p.x, p.y, p.z)
    end
    return table.concat(parts, "|")
end

M.cfgOf = function(fid)
    local sig = sigOf(fid)
    if not sig then return nil end
    local hit = memo.cfgs[fid]
    if hit and hit.sig == sig then return hit.cfg end
    local cfg = W.parse(C.objDyn(Store.find(fid), B.windowsField()))
    memo.cfgs[fid] = {sig = sig, cfg = cfg}
    return cfg
end

M.view = function(fid)
    local sig = sigOf(fid)
    if not sig then return nil end
    local hit = memo.views[fid]
    if hit and hit.sig == sig then return hit.v end
    local v = M.viewNow(fid)
    memo.views[fid] = {sig = sig, v = v}
    return v
end

M.viewNow = function(fid)
    if not (fid and Store.find(fid)) then return nil end
    local f  = Lk.floor(fid)
    local fp = B.footprint(fid)
    if not (f and fp and fp.ring) then return nil end
    local blk, k = M.blockOf(fid)
    local raw    = B.rawNodes(fid)
    local v      = {fid = fid, f = f, fp = fp, blk = blk, k = k, frame = M.frameOf(fid), raw = raw, pts = Bl.ringPts(raw), ring = fp.ring, cfg = M.cfgOf(fid) or {}}
    v.hollow     = f.inner ~= nil
    v.z0, v.z1   = fp.base, fp.top
    v.stairs     = f.road.stairs or {}
    return v
end

M.floors = function(fid)
    local blk = M.blockOf(fid)
    return blk and blk.ids or {fid}
end

M.twins = function(fid)
    return Lk.twins(fid)
end

-- =============================================================================
-- GEOMETRY HELPERS
-- =============================================================================

local segNear = C.segNear

local function innerPoly(f)
    local out = {}
    for _, k in ipairs(f.inner.keys) do
        local w = f.inner.walls[k]
        for i = 1, #w.pts - 1 do out[#out + 1] = C.flat(w.pts[i]) end
    end
    return out
end

local function outerPoly(f)
    local out = {}
    for _, k in ipairs(f.outer.keys) do
        local w = f.outer.walls[k]
        for i = 1, #w.pts - 1 do out[#out + 1] = C.flat(w.pts[i]) end
    end
    return out
end

local function turn(v, a)
    local c, s = math.cos(a), math.sin(a)
    return vec3(c * v.x - s * v.y, s * v.x + c * v.y, 0.0)
end

local function snapT(lines, key, s, tol)
    local w = lines.walls[key]
    for _, m in ipairs({0.0, w.len / 2.0, w.len}) do
        if math.abs(s - m) < tol then return m / math.max(w.len, 1e-9) end
    end
    s = math.max(0.0, math.min(w.len, C.roundTo(s / In.step, 1) * In.step))
    return s / math.max(w.len, 1e-9)
end

local function onKey(lines, key, q)
    local w    = lines.walls[key]
    local best = nil
    for i = 2, #w.pts do
        local d, f = segNear(w.pts[i - 1], w.pts[i], q)
        if not best or d < best.d then best = {d = d, s = w.cum[i - 1] + f * (w.cum[i] - w.cum[i - 1])} end
    end
    return best
end

local function partFace(f, r, q, tol, skip)
    if r.gid == skip then return nil end
    local d = C.flat(r.b - r.a)
    local L = d:length()
    if L < 1e-6 then return nil end
    local u   = d / L
    local nm  = vec3(-u.y, u.x, 0)
    local rel = C.flat(q) - C.flat(r.a)
    local s   = rel:dot(u)
    local off = rel:dot(nm)
    if s < -tol or s > L + tol or math.abs(off) > f.inner.th / 2.0 + tol then return nil end
    s        = math.max(0.0, math.min(L, C.roundTo(s / In.step, 1) * In.step))
    local sd = (off < 0) and -1 or 1
    local p  = C.flat(r.a) + u * s + nm * (sd * f.inner.th / 2.0)
    return {a = {g = r.gid, t = s / L, s = sd}, p = p, n = nm * sd, d = math.abs(math.abs(off) - f.inner.th / 2.0), host = "part"}
end

M.anchorAt = function(v, q, tol, skip)
    local f    = v.f
    local best = nil
    local n    = f.inner and In.near(f.inner, q, true)
    if n and n.d < tol then
        local t     = snapT(f.inner, n.key, n.s, tol)
        local p, nn = In.at(f.inner, n.key, t)
        best        = {a = {w = n.key, t = t}, p = C.flat(p), n = nn, d = n.d, host = "wall"}
    end
    for _, r in pairs(f.parts) do
        local h = partFace(f, r, q, tol, skip)
        if h and (not best or h.d < best.d) then best = h end
    end
    return best
end

M.freeEnd = function(pa, na, q, free, len)
    local d   = C.flat(q - pa)
    local ang = math.atan2(d.y, d.x) - math.atan2(na.y, na.x)
    ang       = math.atan2(math.sin(ang), math.cos(ang))
    if not free then
        local snapA = C.roundTo(ang / M.angStep, 1) * M.angStep
        local right = C.roundTo(ang / (math.pi / 2.0), 1) * (math.pi / 2.0)
        ang         = (math.abs(ang - right) < M.angPull) and right or snapA
    end
    local l = len or d:length()
    if not free and not len then l = C.roundTo(l / In.step, 1) * In.step end
    return pa + turn(na, ang) * l, l, ang
end

M.wallOk = function(v, pa, pb, anchoredB)
    local L = C.flat(pb - pa):length()
    if L < In.least then return false, "the wall is too short" end
    local poly = innerPoly(v.f)
    if not C.inPoly(poly, (pa + pb) * 0.5) then return false, "outside the building" end
    if not anchoredB and not C.inPoly(poly, pb) then return false, "outside the building" end
    return true
end

-- =============================================================================
-- WRITING
-- =============================================================================

local function writeFloors(jobs, name)
    Lk.cache = nil
    C.transaction(name or "MagePlan", function()
        for _, fid in ipairs(jobs.order) do
            B.editLook(fid, function(cfg)
                for _, fn in ipairs(jobs[fid]) do fn(cfg) end
            end)
        end
    end)
end

local function jobsNew()
    return {order = {}}
end

local function jobAdd(jobs, fid, fn)
    if not jobs[fid] then
        jobs[fid] = {}
        jobs.order[#jobs.order + 1] = fid
    end
    table.insert(jobs[fid], fn)
end

local function partOf(fid, gid)
    local f = Lk.floor(fid)
    return f and Lk.partOf(f, gid)
end

local function wallFloors(fid, gid)
    local e = partOf(fid, gid)
    if e and e.one then return {fid} end
    local out = {}
    for _, x in ipairs(M.twins(fid)) do
        if x == fid or partOf(x, gid) then out[#out + 1] = x end
    end
    return out
end

local function newGid(fids, prefix, field)
    return Lk.freeGid(fids[1], prefix, field)
end

M.addWall = function(fid, a, b, len, ang, all)
    local floors = all and M.twins(fid) or {fid}
    local gid    = newGid(floors, "i", "inside")
    local jobs   = jobsNew()
    for _, x in ipairs(floors) do
        jobAdd(jobs, x, function(cfg)
            cfg.inside = cfg.inside or {}
            cfg.inside[#cfg.inside + 1] = {a = deepcopy(a), b = b and deepcopy(b) or nil, len = (not b) and len or nil, ang = (not b) and ang or nil, gid = gid,
                                           one = (not all) or nil, ops = {}}
        end)
    end
    writeFloors(jobs, "MageInnerWall")
    return gid
end

M.editWall = function(fid, gid, fn, name)
    local jobs = jobsNew()
    for _, x in ipairs(wallFloors(fid, gid)) do
        jobAdd(jobs, x, function(cfg)
            for _, e in ipairs(cfg.inside or {}) do
                if e.gid == gid then fn(e, cfg) end
            end
        end)
    end
    writeFloors(jobs, name or "MageInnerWall")
end

M.removeWall = function(fid, gid)
    local set  = (type(gid) == "table") and gid or {[gid] = true}
    local jobs = jobsNew()
    local seen = {}
    for g in pairs(set) do
        for _, x in ipairs(wallFloors(fid, g)) do seen[x] = true end
    end
    for _, x in ipairs(Lk.twins(fid)) do
        if seen[x] then jobAdd(jobs, x, function(cfg)
            local keep = {}
            for _, e in ipairs(cfg.inside or {}) do
                if not set[e.gid] and not set[e.a.g] then
                    if e.b and set[e.b.g] then
                        local f       = Lk.floor(x)
                        local _, _, r = Lk.partOf(f, e.gid)
                        if r then
                            local _, na = In.point(f.inner, Lk.byGid(f), e.a)
                            local d     = C.flat(r.b - r.a)
                            e.b, e.len  = nil, d:length()
                            e.ang       = math.atan2(d.y, d.x) - math.atan2(na.y, na.x)
                        end
                    end
                    keep[#keep + 1] = e
                end
            end
            cfg.inside = (#keep > 0) and keep or nil
        end) end
    end
    writeFloors(jobs, "MageInnerWall")
end

M.setOne = function(fid, gid, one)
    return Lk.setOne({kind = "inner", id = fid, gid = gid}, one)
end

M.moveEnd = function(fid, gid, at, hit, free)
    local f       = Lk.floor(fid)
    local e, _, r = Lk.partOf(f, gid)
    if not (e and r) then return false end
    if at == "a" then
        if not hit then return false, "the start of an inner wall stays on a wall" end
        local keepB = e.b
        local pb    = r.b
        M.editWall(fid, gid, function(x)
            x.a = deepcopy(hit.a)
            if not keepB then
                local pa, na = In.point(f.inner, Lk.byGid(f), hit.a)
                local d      = C.flat(pb - pa)
                x.len, x.ang = d:length(), math.atan2(d.y, d.x) - math.atan2(na.y, na.x)
            end
        end)
        return true
    end
    if hit then
        M.editWall(fid, gid, function(x) x.b, x.len, x.ang = deepcopy(hit.a), nil, nil end)
        return true
    end
    local pa, na = In.point(f.inner, Lk.byGid(f), e.a)
    local d      = C.flat(free - pa)
    M.editWall(fid, gid, function(x) x.b, x.len, x.ang = nil, d:length(), math.atan2(d.y, d.x) - math.atan2(na.y, na.x) end)
    return true
end

local function slide(v, a, delta)
    if a.w then
        local p = In.at(v.f.inner, a.w, a.t)
        local h = onKey(v.f.inner, a.w, C.flat(p) + delta)
        local w = v.f.inner.walls[a.w]
        return {w = a.w, t = math.max(0.0, math.min(1.0, C.roundTo(h.s / In.step, 1) * In.step / math.max(w.len, 1e-9)))}
    end
    local r = Lk.byGid(v.f)[a.g]
    if not r then return a end
    local d = C.flat(r.b - r.a)
    local L = d:length()
    local s = math.max(0.0, math.min(L, a.t * L + delta:dot(d / L)))
    return {g = a.g, t = C.roundTo(s / In.step, 1) * In.step / L, s = a.s}
end

M.moveWall = function(fid, gid, delta)
    local v = M.view(fid)
    local e = v and Lk.partOf(v.f, gid)
    if not e then return false end
    local na, nb = slide(v, e.a, delta), e.b and slide(v, e.b, delta)
    M.editWall(fid, gid, function(x) x.a, x.b = na, nb or x.b end)
    return true
end

M.setLen = function(fid, gid, len)
    local f       = Lk.floor(fid)
    local e, _, r = Lk.partOf(f, gid)
    if not (e and r) or len < In.least then return false, "the wall is too short" end
    local _, na = In.point(f.inner, Lk.byGid(f), e.a)
    local d     = C.flat(r.b - r.a)
    local ang   = math.atan2(d.y, d.x) - math.atan2(na.y, na.x)
    M.editWall(fid, gid, function(x) x.b, x.len, x.ang = nil, len, ang end)
    return true
end

M.moveOp = function(fid, gid, k, at)
    local f       = Lk.floor(fid)
    local e, _, r = Lk.partOf(f, gid)
    local o       = e and e.ops and e.ops[k]
    if not (o and r) then return false end
    local ok, why = Lk.opFits(r, e.ops, at, o.w, k)
    if not ok then return false, why end
    M.editWall(fid, gid, function(x) x.ops[k].at = at end, "MageInnerOpening")
    return true
end

M.setOpModel = function(fid, gid, k, dae)
    local f       = Lk.floor(fid)
    local e, _, r = Lk.partOf(f, gid)
    local o       = e and e.ops and e.ops[k]
    if not (o and r) then return false end
    local w, h    = require("editor/mage/core/Modules").hole(dae)
    w, h          = w or o.w, h or o.h
    local ok, why = Lk.opFits(r, e.ops, o.at, w, k)
    if not ok then return false, why end
    M.editWall(fid, gid, function(x) x.ops[k].dae, x.ops[k].w, x.ops[k].h = dae, w, h end, "MageInnerOpening")
    return true
end

M.setWallTex = function(fid, gids, tex)
    local set = {}
    for _, g in ipairs(gids) do set[g] = true end
    local jobs = jobsNew()
    local seen = {}
    for _, g in ipairs(gids) do
        for _, x in ipairs(wallFloors(fid, g)) do seen[x] = true end
    end
    for x in pairs(seen) do
        jobAdd(jobs, x, function(cfg)
            for _, e in ipairs(cfg.inside or {}) do
                if set[e.gid] then e.tex = (tex ~= "") and tex or nil end
            end
        end)
    end
    writeFloors(jobs, "MageInnerWall")
end

M.dropOp = function(fid, gid, k)
    M.editWall(fid, gid, function(x) table.remove(x.ops, k) end, "MageInnerOpening")
end

-- =============================================================================
-- OUTSIDE
-- =============================================================================

local function ringFloors(fid, all)
    local blk, k = M.blockOf(fid)
    local ids    = all and M.twins(fid) or {fid}
    local mine   = {}
    for _, x in ipairs(ids) do mine[x] = true end
    local loose = {}
    for _, x in ipairs(ids) do
        local b, kk = M.blockOf(x)
        local up    = b and b.ids[kk + 1]
        if up and not mine[up] then loose[#loose + 1] = up end
    end
    return ids, loose, blk, k
end

M.applyRing = function(fid, pts, bulges, from, all, at)
    if from and not bulges.bays then pts, bulges, from, at = Bl.ringTidy(pts, bulges, from, at) end
    if not Bl.ringValid(pts, bulges) then return false, "the walls would cross each other, nothing was changed" end
    local ids, loose = ringFloors(fid, all)
    local ok         = false
    Lk.cache         = nil
    C.transaction("MagePlanShape", function()
        ok = B.setRing(ids, pts, bulges, from, nil, loose[1], nil)
        for k = 2, #loose do B.setRing({}, nil, nil, nil, nil, loose[k], nil) end
    end)
    return ok, at
end

M.moveCorner = function(fid, i, p, all)
    local v = M.view(fid)
    if not v then return false end
    local np, from = {}, {}
    for k, q in ipairs(v.pts) do np[k], from[k] = (k == i) and vec3(p.x, p.y, q.z) or q, k end
    return M.applyRing(fid, np, v.ring, from, all)
end

M.pushWall = function(fid, i, d, all)
    local v = M.view(fid)
    if not v then return false end
    local np, nb, from, at = Bl.ringPush(v.pts, Bl.ringCopy(v.ring, #v.pts), i, d)
    if not np then return false, "this wall can not be moved" end
    return M.applyRing(fid, np, nb, from, all, at)
end

M.addCorner = function(fid, i, u, all)
    local v = M.view(fid)
    if not v then return false end
    local np, nb, from, at = Bl.ringInsert(v.pts, Bl.ringCopy(v.ring, #v.pts), i, u)
    if not np then return false, "a corner can not be added here" end
    return M.applyRing(fid, np, nb, from, all, at)
end

M.dropCorner = function(fid, i, all)
    local v = M.view(fid)
    if not v then return false end
    local n = #v.pts
    if n <= 3 then return false, "a shape needs at least three corners" end
    local np, nb, from = {}, {}, {}
    if v.ring.soft then nb.soft = {} end
    for k = 1, n do
        if k ~= i then
            local j = #np + 1
            np[j], nb[j], from[j] = v.pts[k], v.ring[k] or 0.0, k
            if nb.soft then nb.soft[j] = v.ring.soft[k] end
        end
    end
    local hard = 0
    for k = 1, #np do if not (nb.soft and nb.soft[k]) then hard = hard + 1 end end
    if hard < 2 then return false, "two corners of the shape have to stay sharp" end
    return M.applyRing(fid, np, nb, from, all)
end

-- =============================================================================
-- ROOF
-- =============================================================================

M.roofOf = function(fid)
    local host = E.roofHost and E.roofHost(fid) or fid
    local cfg  = M.cfgOf(host)
    if not (cfg and cfg.mods.roof and B.ringOf(host)) then return nil end
    local fp  = B.footprint(host)
    local m   = cfg.mods.roof
    local off = not m.on
    if off then
        m                         = deepcopy(m)
        m.shape, m.ring, m.gables = "flat", nil, nil
    end
    local wall = {}
    for i, p in ipairs(fp.poly) do wall[i] = vec3(p.x, p.y, fp.top) end
    local fr = frameOfRaw(host)
    local plan, chords
    if m.ring then
        plan, chords = R.slicePlan(m, wall, fr)
    else
        plan, chords = {{pts = wall, src = {}, shape = ((m.shape == "mansard" or m.shape == "flat") and m.shape) or "hip"}}, {}
    end
    return {fid = host, cfg = cfg, m = m, wall = wall, fr = fr, plan = plan, chords = chords, z = fp.top, off = off}
end

M.roofFloors = function(fid)
    local out, seen = {}, {}
    for _, x in ipairs(M.floors(fid)) do
        local r = M.roofOf(x)
        if r and not seen[r.fid] then
            out[#out + 1], seen[r.fid] = r.fid, true
        end
    end
    return out
end

M.roofEdit = function(fid, fn, on)
    Lk.cache = nil
    C.transaction("MageRoof", function()
        B.editLook(fid, function(cfg)
            local r = cfg.mods.roof
            if on and not r.on then r.on, r.faces, r.shape, r.ring, r.gables = true, {}, "flat", nil, nil end
            if not r.ring then
                if not r.shape and not r.gables then r.shape = "hip" end
                r.ring, r.gables = {cuts = {}, at = {}}, nil
            end
            fn(r, r.ring)
        end)
    end)
end

M.cornerShare = 0.5

local function onLine(o, dir, A, B)
    local e   = C.flat(B - A)
    local den = dir.x * e.y - dir.y * e.x
    if math.abs(den) < 1e-9 then return nil end
    local w = A - o
    local t = (w.x * e.y - w.y * e.x) / den
    local s = (w.x * dir.y - w.y * dir.x) / den
    if s < -1e-6 or s > 1.0 + 1e-6 then return nil end
    return o + dir * t
end

M.cutSnap = function(rf, q, tol, a)
    local wall, fr      = rf.wall, rf.fr
    local n, axes       = #wall, {fr.u, vec3(-fr.u.y, fr.u.x, 0)}
    local best, bd, bOn = nil, tol, false
    local function try(p, on)
        local d = C.flat(p - q):length()
        if d < bd then best, bd, bOn = vec3(p.x, p.y, 0), d, on end
    end
    local corner = nil
    for i = 1, n do
        local d = C.flat(wall[i] - q):length()
        if d < tol * M.cornerShare and (not corner or d < corner.d) then corner = {p = vec3(wall[i].x, wall[i].y, 0), d = d} end
    end
    if corner then return corner.p, true end
    for i = 1, n do
        local A, B = wall[i], wall[i % n + 1]
        try((A + B) * 0.5, true)
        for k = 1, n do
            for _, ax in ipairs(axes) do
                local x = onLine(wall[k], ax, A, B)
                if x then try(x, true) end
            end
        end
    end
    if a then
        local dirs = {axes[1], axes[2]}
        for i = 1, n do
            local A, B = wall[i], wall[i % n + 1]
            local e    = C.flat(B - A)
            if e:length() > 1e-9 and segNear(A, B, a) < 1e-3 then
                e               = e:normalized()
                dirs[#dirs + 1] = vec3(-e.y, e.x, 0)
            end
        end
        for _, d in ipairs(dirs) do try(a + d * C.flat(q - a):dot(d), false) end
    end
    if best then return best, bOn end
    if a then return C.flat(q), false end
    local near, nd = nil, tol
    for i = 1, n do
        local A, B = wall[i], wall[i % n + 1]
        local e    = C.flat(B - A)
        local L    = e:length()
        if L > 1e-9 then
            local t = math.max(0.0, math.min(L, C.flat(q - A):dot(e / L)))
            local x = A + (e / L) * t
            local d = C.flat(x - q):length()
            if d < nd then near, nd = vec3(x.x, x.y, 0), d end
        end
    end
    if near then return near, true end
    return C.flat(q), false
end

M.dropCut = function(rf, k)
    M.roofEdit(rf.fid, function(_, ring) table.remove(ring.cuts, k) end)
end

M.rectLeast = 0.5

M.rectTry = function(rf, a, b, k, typed)
    local ax, ay = R.toLocal(rf.fr, a)
    local bx, by = R.toLocal(rf.fr, b)
    if typed and not k then
        if math.abs(bx - ax) >= math.abs(by - ay) then bx = ax + ((bx >= ax) and typed or -typed) else by = ay + ((by >= ay) and typed or -typed) end
    end
    if math.abs(bx - ax) < M.rectLeast or math.abs(by - ay) < M.rectLeast then return nil, "too small for a part of the roof" end
    local rc        = {ax, ay, bx, by}
    local Rw, touch = R.rectWorld(rf.fr, rc, rf.wall, rf.z)
    if not touch then return nil, "a part of the roof has to reach a wall of the building", Rw end
    local ring = rf.m.ring and deepcopy(rf.m.ring) or {cuts = {}, at = {}}
    ring.rects = ring.rects or {}
    ring.rects[k or (#ring.rects + 1)] = rc
    local shape = rf.m.shape
    if not rf.m.ring and not shape and not rf.m.gables then shape = "hip" end
    local tryM = setmetatable({ring = ring, shape = shape}, {__index = rf.m})
    local plan = R.slicePlan(tryM, rf.wall, rf.fr)
    return plan, nil, Rw, rc
end

M.addRect = function(rf, a, b, typed)
    local plan, why, _, rc = M.rectTry(rf, a, b, nil, typed)
    if not plan then return false, why end
    local cx, cy = (rc[1] + rc[3]) / 2.0, (rc[2] + rc[4]) / 2.0
    local cw     = R.toWorld(rf.fr, cx, cy, rf.z)
    local own    = nil
    for _, sl in ipairs(plan) do
        if C.inPoly(sl.pts, cw) then own = sl end
    end
    local was   = own and own.shape
    local shape = (was == "hip" or was == "flat") and "gable" or "hip"
    M.roofEdit(rf.fid, function(_, ring)
        ring.rects = ring.rects or {}
        ring.rects[#ring.rects + 1] = rc
        ring.at[#ring.at + 1] = {x = cx, y = cy, shape = shape}
    end, rf.off)
    return true
end

M.rectSides = function(rf, k)
    local rc = rf.m.ring and rf.m.ring.rects and rf.m.ring.rects[k]
    if not rc then return {} end
    local x0, x1 = math.min(rc[1], rc[3]), math.max(rc[1], rc[3])
    local y0, y1 = math.min(rc[2], rc[4]), math.max(rc[2], rc[4])
    local function W(x, y) return C.flat(R.toWorld(rf.fr, x, y, 0)) end
    local ux, uy = W(1, 0) - W(0, 0), W(0, 1) - W(0, 0)
    return {{k = "x0", p = W(x0, (y0 + y1) / 2.0), ax = ux, sign = -1, len = y1 - y0}, {k = "x1", p = W(x1, (y0 + y1) / 2.0), ax = ux, sign = 1, len = y1 - y0},
            {k = "y0", p = W((x0 + x1) / 2.0, y0), ax = uy, sign = -1, len = x1 - x0}, {k = "y1", p = W((x0 + x1) / 2.0, y1), ax = uy, sign = 1, len = x1 - x0}},
           {x0 = x0, x1 = x1, y0 = y0, y1 = y1}
end

M.rectPull = function(rf, k, h, delta, typed)
    local _, b = M.rectSides(rf, k)
    local n    = {x0 = b.x0, x1 = b.x1, y0 = b.y0, y1 = b.y1}
    n[h.k]     = b[h.k] + C.roundTo(delta:dot(h.ax) / In.step, 1) * In.step
    local lo, hi = h.k:sub(1, 1) .. "0", h.k:sub(1, 1) .. "1"
    if typed then n[h.k] = (h.sign > 0) and (n[lo] + typed) or (n[hi] - typed) end
    if n[hi] - n[lo] < M.rectLeast then n[h.k] = (h.sign > 0) and (n[lo] + M.rectLeast) or (n[hi] - M.rectLeast) end
    local a, c             = R.toWorld(rf.fr, n.x0, n.y0, 0), R.toWorld(rf.fr, n.x1, n.y1, 0)
    local plan, why, _, rc = M.rectTry(rf, a, c, k)
    return plan, why, rc, {C.flat(a), C.flat(R.toWorld(rf.fr, n.x1, n.y0, 0)), C.flat(c), C.flat(R.toWorld(rf.fr, n.x0, n.y1, 0))}
end

M.rectSet = function(rf, k, rc)
    local old = rf.m.ring.rects[k]
    local function inOld(a)
        return a.x >= math.min(old[1], old[3]) and a.x <= math.max(old[1], old[3]) and a.y >= math.min(old[2], old[4]) and a.y <= math.max(old[2], old[4])
    end
    M.roofEdit(rf.fid, function(_, ring)
        ring.rects[k] = rc
        for _, a in ipairs(ring.at) do
            if inOld(a) then a.x, a.y = (rc[1] + rc[3]) / 2.0, (rc[2] + rc[4]) / 2.0 end
        end
    end)
    return true
end

M.rectOf = function(rf, q)
    local x, y = R.toLocal(rf.fr, q)
    for k, rc in ipairs(rf.m.ring and rf.m.ring.rects or {}) do
        if x >= math.min(rc[1], rc[3]) and x <= math.max(rc[1], rc[3]) and y >= math.min(rc[2], rc[4]) and y <= math.max(rc[2], rc[4]) then return k end
    end
    return nil
end

M.dropRect = function(rf, k)
    local rc = rf.m.ring.rects[k]
    M.roofEdit(rf.fid, function(_, ring)
        table.remove(ring.rects, k)
        if #ring.rects == 0 then ring.rects = nil end
        for i = #ring.at, 1, -1 do
            local a = ring.at[i]
            if a.x >= math.min(rc[1], rc[3]) and a.x <= math.max(rc[1], rc[3]) and a.y >= math.min(rc[2], rc[4]) and a.y <= math.max(rc[2], rc[4]) then table.remove(ring.at, i) end
        end
    end)
end

M.sliceAt = function(rf, q)
    for k, sl in ipairs(rf.plan) do
        if C.inPoly(sl.pts, q) then return sl, k end
    end
    return nil
end

M.gable = function(fid, key)
    Lk.cache = nil
    return B.toggleGable(fid, key)
end

-- =============================================================================
-- STAIRS
-- =============================================================================

local function stairsFloors(fid, sid)
    local cfg = M.cfgOf(fid)
    local e   = nil
    for _, x in ipairs(cfg and cfg.stairs or {}) do if x.sid == sid then e = x end end
    if e and e.one then return {fid} end
    local out = {}
    for _, x in ipairs(M.twins(fid)) do
        local c = M.cfgOf(x)
        for _, y in ipairs(c and c.stairs or {}) do
            if y.sid == sid then out[#out + 1] = x end
        end
    end
    return (#out > 0) and out or {fid}
end

local function holeSrc(sid)
    return "st:" .. sid
end

local function holesFrom(fid, list)
    local road = Lk.floor(fid)
    road       = road and road.road
    if not (road and road.windows and road.windows.hollow) then return {} end
    local inner = In.inner(road)
    local out   = {}
    for _, e in ipairs(list or {}) do
        if not e.out and inner then
            local top = road.points[1].z
            local sp  = In.stairsSpec(inner, e, top - road.depths[1] + In.cap, road.depths[1])
            local pl  = sp and In.stairsPlan(sp)
            if pl then out[#out + 1] = {sid = e.sid, box = pl.box} end
        end
    end
    return out
end

local function opensFrom(fid, list)
    local road = Lk.floor(fid)
    road       = road and road.road
    if not (road and road.windows and road.windows.hollow) then return {} end
    local inner = In.inner(road)
    local out   = {}
    for _, e in ipairs(list or {}) do
        if not e.out and inner then
            local top = road.points[1].z
            local sp  = In.stairsSpec(inner, e, top - road.depths[1] + In.cap, road.depths[1])
            local pl  = sp and In.stairsPlan(sp)
            for _, q in ipairs(pl and pl.flights or {}) do out[#out + 1] = {sid = e.sid, box = q} end
            for _, q in ipairs(pl and pl.lands or {}) do out[#out + 1] = {sid = e.sid, box = q} end
        end
    end
    return out
end

local function setOpens(cfg, frame, list)
    local keep = {}
    for _, h in ipairs(cfg.holes or {}) do
        if h.at ~= "open" then keep[#keep + 1] = h end
    end
    for _, h in ipairs(list) do
        local pts = {}
        for k, q in ipairs(h.box) do pts[k] = In.toLocal(frame, q) end
        keep[#keep + 1] = {pts = pts, at = "open", src = "up:" .. h.sid}
    end
    cfg.holes = (#keep > 0) and keep or nil
end

local function setHoles(cfg, at, frame, list)
    local keep = {}
    for _, h in ipairs(cfg.holes or {}) do
        if not (h.at == at and h.src:sub(1, 3) == "st:") then keep[#keep + 1] = h end
    end
    for _, h in ipairs(list) do
        local pts = {}
        for k, q in ipairs(h.box) do pts[k] = In.toLocal(frame, q) end
        keep[#keep + 1] = {pts = pts, at = at, src = holeSrc(h.sid)}
    end
    cfg.holes = (#keep > 0) and keep or nil
end

local function frameOfRoad(fid)
    local f = Lk.floor(fid)
    return f and f.road.frame
end

local function holeJobs(jobs, fid, list)
    local fr = frameOfRoad(fid)
    if not fr then return end
    local hs = holesFrom(fid, list)
    jobAdd(jobs, fid, function(cfg) if cfg.hollow then setHoles(cfg, "top", fr, hs) end end)
    local b, k = M.blockOf(fid)
    local up   = b and b.ids[k + 1]
    local fu   = up and frameOfRoad(up)
    if fu then jobAdd(jobs, up, function(cfg) if cfg.hollow then setHoles(cfg, "floor", fu, hs) end end) end
end

M.editStairs = function(fid, sid, fn, name)
    local jobs = jobsNew()
    for _, x in ipairs(sid and stairsFloors(fid, sid) or {fid}) do
        local cfg  = M.cfgOf(x) or {}
        local list = deepcopy(cfg.stairs or {})
        fn(list, x)
        jobAdd(jobs, x, function(c) c.stairs = (#list > 0) and list or nil end)
        holeJobs(jobs, x, list)
    end
    writeFloors(jobs, name or "MageStairs")
end

M.addStairs = function(fid, e, all)
    if e.out then
        local sid           = newGid(M.twins(fid), "s", "stairs")
        e.sid, e.one        = sid, (not all) or nil
        local plan, why, vt = M.outPlanAll(M.outFlights(fid, e, all), sid, fid)
        if not plan then return nil, why end
        return M.outWrite(vt, plan)
    end
    local floors = {fid}
    if all and not e.out then
        floors = {}
        for _, x in ipairs(M.twins(fid)) do
            local b, k = M.blockOf(x)
            if b and b.ids[k + 1] then floors[#floors + 1] = x end
        end
    end
    local sid    = newGid(floors, "s", "stairs")
    e.sid, e.one = sid, ((not all) and not e.out) or nil
    local jobs   = jobsNew()
    for _, x in ipairs(floors) do
        local cfg  = M.cfgOf(x) or {}
        local list = deepcopy(cfg.stairs or {})
        list[#list + 1] = deepcopy(e)
        jobAdd(jobs, x, function(c) c.stairs = list end)
        holeJobs(jobs, x, list)
    end
    writeFloors(jobs, "MageStairs")
    return sid
end

local function outOf(fid, sid)
    for _, e in ipairs((M.cfgOf(fid) or {}).stairs or {}) do
        if e.sid == sid and e.out then return e end
    end
    return nil
end

M.setStairs = function(fid, sid, fn)
    local was = outOf(fid, sid)
    if was then
        local x = deepcopy(was)
        fn(x)
        local moved = false
        for _, key in ipairs({"s0", "s1", "d0", "d1", "lay", "turn", "up", "W"}) do moved = moved or x[key] ~= was[key] end
        if moved then
            local plan, why, vt = M.outPlanAll(M.outFlights(fid, x, not was.one), sid, fid)
            if not plan then return false, why end
            plan.drop = stairsFloors(fid, sid)
            M.outWrite(vt, plan)
            return true
        end
    end
    M.editStairs(fid, sid, function(list)
        for _, e in ipairs(list) do if e.sid == sid then fn(e) end end
    end)
    return true
end

M.removeStairs = function(fid, sid)
    local was = outOf(fid, sid)
    if was then
        local fl  = stairsFloors(fid, sid)
        local top = M.view(fid)
        for _, x in ipairs(fl) do
            local vx = M.view(x)
            if vx and top and (vx.k or 1) > (top.k or 1) then top = vx end
        end
        local plan = top and M.outPlan(top, nil, nil, sid)
        if plan and (#plan.floors > 0 or #fl > 1) then
            plan.drop = fl
            return M.outWrite(top, plan)
        end
    end
    M.editStairs(fid, sid, function(list)
        for i = #list, 1, -1 do if list[i].sid == sid then table.remove(list, i) end end
    end)
end

M.stairsHit = function(v, q)
    for _, sp in ipairs(v.stairs) do
        if sp.plan and C.inPoly(sp.plan.box, q) then return sp end
    end
    return nil
end

M.stairsSize = function(H, lay, W)
    if In.isRamp(lay) then return math.ceil(H / In.ramp.slope / In.step - 1e-6) * In.step, W end
    local flights = (lay == "straight") and 1 or 2
    local k       = math.max(1, math.floor(H / flights / In.stair.rise + 0.5))
    local r       = H / flights / k
    local t       = require("editor/mage/modules/Shapes").treadFor(r)
    local L       = k * t
    if lay == "u" then return L + W, 2.0 * W + In.stair.gap end
    if lay == "l" then return L + W, W + L end
    return L, W
end

M.stairsAt = function(v, p0, d, set)
    local f       = v.f
    local inOuter = C.inPoly(outerPoly(f), p0)
    local out     = not inOuter
    local lines   = out and f.outer or f.inner
    if not lines then return nil, "only a hollow building takes stairs inside" end
    if not out and not (v.blk and v.blk.ids[v.k + 1]) then return nil, "the top floor has no floor above for stairs to go up to" end
    local h = In.near(lines, p0, true)
    if not h then return nil end
    local t       = snapT(lines, h.key, h.s, 0.0)
    local _, n, u = In.at(lines, h.key, t)
    local H
    if out then
        local g = E.ground and E.ground(C.flat(p0), v.z0)
        H       = v.z0 + In.cap - (g or (v.z0 - 1.0))
        if H < 0.3 then return nil, "the floor is too low for outside stairs" end
    else
        H = v.z1 - v.z0
    end
    local lay = set.lay or "straight"
    if In.isRamp(lay) and not (v.cfg and v.cfg.parking) then lay = "straight" end
    if In.isRamp(lay) and out then return nil, "ramps go between the floors inside a parking building" end
    local ramp = In.isRamp(lay)
    local W    = ramp and (set.rampW or In.ramp.width) or (set.W or In.stair.width)
    local X, Y = M.stairsSize(H, lay, W)
    local up   = "n"
    if d:length() > 0.2 then
        local dn, du = d:dot(n), d:dot(u)
        if math.abs(dn) >= math.abs(du) then up = (dn >= 0) and "n" or "-n" else up = (du >= 0) and "u" or "-u" end
    end
    if out and up == "n" then up = "-n" end
    local e = {a = {w = h.key, t = t}, up = up, lay = lay, turn = (set.turn == -1) and -1 or nil, look = set.look, rail = set.rail, W = W, out = out or nil,
               guard = (not out and set.guard) or nil, tex = {tread = set.tread or (ramp and B.parkTex().ramp) or nil, body = set.body or (ramp and B.parkTex().wall) or nil},
               h = out and H or nil}
    if up == "n" or up == "-n" then
        e.s0, e.s1, e.d0, e.d1 = -Y / 2.0, Y / 2.0, 0.0, X
    elseif up == "u" then
        e.s0, e.s1, e.d0, e.d1 = 0.0, X, 0.0, Y
    else
        e.s0, e.s1, e.d0, e.d1 = -X, 0.0, 0.0, Y
    end
    if out then
        local p    = In.at(lines, h.key, t)
        local deep = -C.flat(p0 + d - p):dot(n)
        if deep > 0.1 then
            deep       = math.min(C.roundTo(deep / In.step, 1) * In.step, e.d1 - e.d0 - 0.5)
            e.d0, e.d1 = e.d0 - deep, e.d1 - deep
        end
        for _ = 1, 4 do
            M.outFit(v, e)
            M.stairsFit(v, e)
        end
        M.outFit(v, e)
    end
    return e
end

M.wallPull = 0.15

M.stairsRectAt = function(v, p0, p1, set, typed)
    local f   = v.f
    local mid = (C.flat(p0) + C.flat(p1)) * 0.5
    local out = true
    if f.inner and (mid - C.flat(p0)):length() > 1e-6 then
        local poly, pull = innerPoly(f), (mid - C.flat(p0)):normalized() * 0.03
        out              = not (C.inPoly(poly, mid) and C.inPoly(poly, C.flat(p0) + pull) and C.inPoly(poly, C.flat(p1) - pull))
    end
    local lines = out and f.outer or f.inner
    if not lines then return nil end
    if not out and not (v.blk and v.blk.ids[v.k + 1]) then return nil, "the top floor has no floor above for stairs to go up to" end
    local h = In.near(lines, out and mid or p0, true)
    if not h then return nil end
    local t       = snapT(lines, h.key, h.s, 0.0)
    local p, n, u = In.at(lines, h.key, t)
    p             = C.flat(p)
    local sa, da  = C.flat(p0 - p):dot(u), C.flat(p0 - p):dot(n)
    local sb, db  = C.flat(p1 - p):dot(u), C.flat(p1 - p):dot(n)
    local along   = math.abs(sb - sa) >= math.abs(db - da)
    if typed then
        if along then sb = sa + ((sb >= sa) and typed or -typed) else db = da + ((db >= da) and typed or -typed) end
    end
    local lay = set.lay or "straight"
    if In.isRamp(lay) and not (v.cfg and v.cfg.parking) then lay = "straight" end
    if In.isRamp(lay) and out then return nil, "ramps go between the floors inside a parking building" end
    local up
    if along then up = (sb >= sa) and "u" or "-u" else up = (db >= da and not out) and "n" or "-n" end
    local e = {a = {w = h.key, t = t}, up = up, lay = lay, turn = (set.turn == -1) and -1 or nil, look = set.look, rail = set.rail, out = out or nil,
               guard = (not out and set.guard) or nil, tex = {tread = set.tread, body = set.body},
               s0 = C.roundTo(math.min(sa, sb), 1000), s1 = C.roundTo(math.max(sa, sb), 1000), d0 = C.roundTo(math.min(da, db), 1000), d1 = C.roundTo(math.max(da, db), 1000)}
    if math.abs(e.d0) < M.wallPull then e.d0 = 0.0 end
    if math.abs(e.d1) < M.wallPull then e.d1 = 0.0 end
    if e.s1 - e.s0 < 0.05 or e.d1 - e.d0 < 0.05 then return nil end
    local cross = along and (e.d1 - e.d0) or (e.s1 - e.s0)
    e.W         = (lay == "u") and math.max(In.stair.least, (cross - In.stair.gap) / 2.0) or ((lay == "l") and (set.W or In.stair.width) or cross)
    if lay == "u" and not out and up == "n" and e.d0 < 0.05 then
        e.d0 = e.d0 + e.W
        if e.d1 - e.d0 < 0.05 then return nil, "too short for stairs" end
    end
    if out then
        e.h = 1.0
        M.outFit(v, e)
    end
    return e
end

M.stairsH = function(v, e)
    return e.out and (e.h or 1.0) or (v.z1 - v.z0)
end

M.stairsFit = function(v, e)
    local X, Y = M.stairsSize(M.stairsH(v, e), e.lay or "straight", e.W or In.stair.width)
    if e.up == "u" then
        e.s1, e.d1 = e.s0 + X, e.d0 + Y
    elseif e.up == "-u" then
        e.s0, e.d1 = e.s1 - X, e.d0 + Y
    else
        local c          = (e.s0 + e.s1) / 2.0
        e.s0, e.s1, e.d1 = c - Y / 2.0, c + Y / 2.0, e.d0 + X
    end
    return e
end

M.outFit = function(v, e)
    if not (e.out and v.f.outer) then return nil end
    local rect, n, u = In.stairsRect(v.f.outer, e)
    if not (rect and E.ground) then return nil end
    local foot, back
    if e.up == "u" then
        foot, back = (rect[1] + rect[4]) * 0.5, u * -1.0
    elseif e.up == "-u" then
        foot, back = (rect[2] + rect[3]) * 0.5, u
    else
        foot, back = (rect[3] + rect[4]) * 0.5, n
    end
    local top = v.z0 + In.cap
    local g   = E.ground(C.flat(foot + back * 0.05), top)
    if not g then return nil end
    e.h = C.roundTo(math.max(0.3, math.min(In.stair.high, top - g)), 100)
    return top - g
end

M.stairsHandles = function(v, e)
    local lines = e.out and v.f.outer or v.f.inner
    if not (lines and lines.walls[e.a.w]) then return {} end
    local p, n, u = In.at(lines, e.a.w, e.a.t)
    p             = C.flat(p)
    local along   = (e.up == "u" or e.up == "-u")
    local out     = {}
    for _, k in ipairs({"s0", "s1", "d0", "d1"}) do
        local isS = k:sub(1, 1) == "s"
        local s   = (k == "s0" and e.s0) or (k == "s1" and e.s1) or (e.s0 + e.s1) / 2.0
        local d   = (k == "d0" and e.d0) or (k == "d1" and e.d1) or (e.d0 + e.d1) / 2.0
        out[#out + 1] = {k = k, p = p + u * s + n * d, ax = isS and u or n, t = (isS == along) and "len" or "wid", sign = (k:sub(2, 2) == "1") and 1 or -1}
    end
    return out
end

M.stairsPull = function(e, h, delta, typed)
    local x   = deepcopy(e)
    local isS = h.k:sub(1, 1) == "s"
    local lo  = isS and "s0" or "d0"
    local hi  = isS and "s1" or "d1"
    x[h.k] = e[h.k] + C.roundTo(delta:dot(h.ax) / In.step, 1) * In.step
    if typed then x[h.k] = (h.sign > 0) and (e[lo] + typed) or (e[hi] - typed) end
    if x[hi] - x[lo] < 0.3 then x[h.k] = (h.sign > 0) and (x[lo] + 0.3) or (x[hi] - 0.3) end
    if not x.out and h.k == "d0" and math.abs(x.d0) < M.wallPull then x.d0 = 0.0 end
    if h.t == "wid" then
        local Y = x[hi] - x[lo]
        if x.lay == "u" then x.W = (Y - In.stair.gap) / 2.0 elseif x.lay ~= "l" then x.W = Y end
        if x.W then x.W = C.roundTo(x.W, 1000) end
    end
    return x
end

M.stairsWide = function(e, w)
    e.W = w
    if e.lay == "l" then return e end
    local cross = (e.lay == "u") and (2.0 * w + In.stair.gap) or w
    if e.up == "u" or e.up == "-u" then
        e.d1 = e.d0 + cross
    else
        local c    = (e.s0 + e.s1) / 2.0
        e.s0, e.s1 = c - cross / 2.0, c + cross / 2.0
    end
    return e
end

M.stairsKeep = function(v, e)
    local lines = e.out and v.f.outer or v.f.inner
    local H     = M.stairsH(v, e)
    if not (lines and In.stairsSpec(lines, e, 0.0, H)) then M.stairsFit(v, e) end
    return e
end

M.stairsDims = function(e)
    local along = (e.up == "u" or e.up == "-u")
    local a, b  = e.s1 - e.s0, e.d1 - e.d0
    if along then return a, b end
    return b, a
end

M.entriesOf = function(fid)
    local cfg = M.cfgOf(fid)
    if not (cfg and cfg.hollow) then return {} end
    return require("editor/mage/core/Geometry").mr.entryList[fid] or {}
end

M.setEntry = function(fid, key, fn)
    Lk.cache = nil
    C.transaction("MageEntry", function()
        B.editLook(fid, function(cfg)
            cfg.entries      = cfg.entries or {}
            cfg.entries[key] = cfg.entries[key] or {}
            fn(cfg.entries[key])
            if not next(cfg.entries[key]) then cfg.entries[key] = nil end
            if not next(cfg.entries) then cfg.entries = nil end
        end)
    end)
end

-- =============================================================================
-- OUTSIDE STAIRS
-- =============================================================================

M.notchGap, M.notchEnd = 0.05, 0.3

local Nt = {}

function Nt.shape(fid)
    local ring, raw = B.ringOf(fid), B.rawNodes(fid)
    if not (ring and raw and #raw >= 3) then return nil end
    local S = {fid = fid, pts = {}, b = {soft = ring.soft and {} or nil}, from = {}, ids = C.wallIds(#raw, ring.soft, ring.ids)}
    for i, q in ipairs(Bl.ringPts(raw)) do
        S.pts[i]  = vec3(q.x, q.y, 0)
        S.b[i]    = ring[i] or 0.0
        S.from[i] = i
        if S.b.soft then S.b.soft[i] = ring.soft[i] == true end
    end
    return S
end

function Nt.hard(S, i)
    local j = i % #S.pts + 1
    return math.abs(S.b[i] or 0.0) < 1e-6 and not (S.b.soft and (S.b.soft[i] or S.b.soft[j]))
end

function Nt.copy(S, skip, add)
    local T = {fid = S.fid, pts = {}, b = {soft = S.b.soft and {} or nil}, from = {}, ids = S.ids, i = S.i, old = S.old}
    for i = 1, #S.pts do
        if not (skip and skip[i]) then
            local j   = #T.pts + 1
            T.pts[j]  = S.pts[i]
            T.b[j]    = S.b[i]
            T.from[j] = S.from[i]
            if T.b.soft then T.b.soft[j] = S.b.soft[i] end
            if S.i == i then T.i = j end
            for _, q in ipairs((add and add.at == i) and add.pts or {}) do
                local m   = #T.pts + 1
                T.pts[m]  = q
                T.b[m]    = 0.0
                T.from[m] = S.from[i]
                if T.b.soft then T.b.soft[m] = false end
            end
        end
    end
    return T
end

function Nt.without(S, W)
    local n = #S.pts
    if not W or n < 7 then return nil end
    for a = 1, n do
        local ok = true
        for m = 0, 3 do
            if C.flat(S.pts[(a + m - 1) % n + 1] - W[m + 1]):length() > 0.03 then ok = false end
        end
        if ok then
            local skip = {}
            for m = 0, 3 do skip[(a + m - 1) % n + 1] = true end
            local first = (a - 2) % n + 1
            S.i         = first
            local T     = Nt.copy(S, skip)
            S.i         = nil
            T.old       = {first = first, a = a, back = a % n + 1, c = (a + 1) % n + 1, rest = (a + 2) % n + 1}
            return T
        end
    end
    return nil
end

function Nt.straddle(S, box, u0)
    local n, poly    = #S.pts, C.ringPath(S.pts, S.b)
    local best, ends = nil, false
    for i = 1, n do
        local a, b = S.pts[i], S.pts[i % n + 1]
        local L    = (b - a):length()
        if Nt.hard(S, i) and L > 1e-6 and ((b - a) / L):dot(u0) > 0.99 then
            local u   = (b - a) / L
            local nin = vec3(-u.y, u.x, 0)
            if not C.inPoly(poly, (a + b) * 0.5 + nin * 0.05) then nin = nin * -1.0 end
            local s0, s1, d0, d1 = math.huge, -math.huge, math.huge, -math.huge
            for _, q in ipairs(box) do
                local s, d     = C.flat(q - a):dot(u), C.flat(q - a):dot(nin)
                s0, s1, d0, d1 = math.min(s0, s), math.max(s1, s), math.min(d0, d), math.max(d1, d)
            end
            if d0 < -0.02 and d1 > 0.02 and s1 > 0.0 and s0 < L then
                if s0 - M.notchGap < M.notchEnd or s1 + M.notchGap > L - M.notchEnd then
                    ends = true
                elseif not best or d1 < best.d1 then
                    best = {i = i, a = a, b = b, u = u, nin = nin, L = L, s0 = s0 - M.notchGap, s1 = s1 + M.notchGap, d = d1 + M.notchGap, d1 = d1}
                end
            end
        end
    end
    if best then
        best.W = {best.a + best.u * best.s0, best.a + best.u * best.s0 + best.nin * best.d, best.a + best.u * best.s1 + best.nin * best.d, best.a + best.u * best.s1}
        return best
    end
    return nil, ends and "half inside the building: too close to the end of the wall for it to step in"
                     or "half inside the building: the stairs have to cross one straight wall, along it or straight into it"
end

function Nt.wallAt(S, a, b)
    for i = 1, #S.pts do
        if Nt.hard(S, i) and C.flat(S.pts[i] - a):length() < 0.03 and C.flat(S.pts[i % #S.pts + 1] - b):length() < 0.03 then return i end
    end
    return nil
end

function Nt.doorMid(row, len, margin, flip)
    local room = len - 2.0 * margin - row.width
    local c    = margin + row.width / 2.0 + math.max(0.0, room) * row.at
    return flip and (len - c) or c
end

function Nt.doorAt(row, c, len, margin, flip)
    local room = len - 2.0 * margin - row.width
    if flip then c = len - c end
    return (room > 1e-6) and math.max(0.0, math.min(1.0, (c - margin - row.width / 2.0) / room)) or 0.5
end

function Nt.flips(id)
    local nm = C.wallName(id)
    return nm == "left" or nm == "start"
end

function Nt.gather(S0, T, cfg, f, skipSid)
    local set, kind = {}, {}
    if T.old then
        for k, i in pairs(T.old) do set[i], kind[i] = true, k end
    else
        set[T.wall0], kind[T.wall0] = true, "first"
    end
    local out = {doors = {}, anchors = {}}
    local n   = #S0.pts
    for _, row in ipairs(cfg.floors or {}) do
        if row.at and row.edge and set[row.edge] then
            local a, b = S0.pts[row.edge], S0.pts[row.edge % n + 1]
            local len  = (b - a):length()
            local c    = Nt.doorMid(row, len, cfg.margin or 0.0, Nt.flips(S0.ids[row.edge]))
            out.doors[#out.doors + 1] = {row = deepcopy(row), on = kind[row.edge], p = a + (b - a) * (c / math.max(len, 1e-6))}
        end
    end
    local ids = {}
    for i in pairs(set) do if S0.ids[i] then ids[S0.ids[i]] = true end end
    for idx, x in ipairs(cfg.inside or {}) do
        for _, key in ipairs({"a", "b"}) do
            local an = x[key]
            if an and an.w and ids[an.w] and f and f.inner then
                local p = In.at(f.inner, an.w, an.t)
                if p then out.anchors[#out.anchors + 1] = {list = "inside", idx = idx, key = key, p = C.flat(p), inner = true} end
            end
        end
    end
    for idx, y in ipairs(cfg.stairs or {}) do
        local lines = f and (y.out and f.outer or f.inner)
        if y.sid ~= skipSid and ids[y.a.w] and lines then
            local p = In.at(lines, y.a.w, y.a.t)
            if p then out.anchors[#out.anchors + 1] = {list = "stairs", idx = idx, key = "a", p = C.flat(p), inner = not y.out} end
        end
    end
    return out
end

function Nt.inset(U, wall)
    for i = 1, #U.pts do
        if math.abs(U.b[i] or 0.0) > 1e-6 then return nil end
    end
    local inn = C.ringInset(U.pts, wall)
    if not inn or #inn ~= #U.pts then return nil end
    local m = (inn[1] + inn[2]) * 0.5
    if not C.inPoly(U.pts, m) or C.polyDist(U.pts, m) < wall * 0.5 then return nil end
    return inn
end

function Nt.onPiece(U, i, p, pts)
    pts        = pts or U.pts
    local a, b = pts[i], pts[i % #pts + 1]
    local d, t = segNear(a, b, p)
    return t, d, C.flat(b - a):length()
end

function Nt.tune(F, cfg, ring, stairs)
    local U   = F.shape
    local ids = C.wallIds(#ring, ring.soft, ring.ids)
    local P   = F.pieces
    if F.got then
        local keep = {}
        for _, row in ipairs(cfg.floors or {}) do
            if not (row.at and row.edge == P.first) then keep[#keep + 1] = row end
        end
        for _, dr in ipairs(F.got.doors) do
            local i = nil
            if dr.on == "back" or dr.back then i = P.back end
            if not i and (dr.on == "first" or dr.on == "rest" or dr.on == "back") then
                local _, d1 = Nt.onPiece(U, P.first, dr.p)
                local _, d2 = Nt.onPiece(U, P.rest or P.first, dr.p)
                i           = (P.rest and d2 < d1) and P.rest or P.first
            end
            if i then
                local t, _, len = Nt.onPiece(U, i, dr.p)
                local row       = dr.row
                row.edge        = i
                if not (dr.on == "back" and i == P.back) then row.at = Nt.doorAt(row, t * len, len, cfg.margin or 0.0, Nt.flips(ids[i])) end
                keep[#keep + 1] = row
            end
        end
        cfg.floors = keep
        local inn  = cfg.hollow and Nt.inset(U, cfg.hollow.wall)
        for _, an in ipairs(F.got.anchors) do
            local best, bd, bt = nil, math.huge, 0.0
            for _, i in pairs(P) do
                local t, d = Nt.onPiece(U, i, an.p, an.inner and inn or nil)
                if d < bd then best, bd, bt = i, d, t end
            end
            local x = cfg[an.list] and cfg[an.list][an.idx]
            if x and best and ids[best] then x[an.key].w, x[an.key].t = ids[best], C.roundTo(bt, 10000) end
        end
        if P.back then
            local from = ids[P.first]
            for _, k in ipairs({"a", "back", "c", "rest"}) do
                local id = ids[P[k]]
                for _, m in ipairs({"walls", "inner", "frames", "kinds", "kindTex", "faces", "off"}) do
                    if cfg[m] and cfg[m][from] ~= nil and id then cfg[m][id] = cfg[m][from] end
                end
                if k ~= "rest" and id then
                    cfg.off     = cfg.off or {}
                    cfg.off[id] = true
                end
            end
        end
    end
    if stairs then
        local list = {}
        for _, y in ipairs(cfg.stairs or {}) do
            if y.sid ~= stairs.sid then list[#list + 1] = y end
        end
        if stairs.entry then
            local x = deepcopy(stairs.entry)
            x.sid   = stairs.sid
            if stairs.anchor then x.a = {w = ids[stairs.anchor], t = 0.5} end
            list[#list + 1] = x
        end
        cfg.stairs = (#list > 0) and list or nil
    end
end

M.outPlan = function(v, e, box, sid, x)
    local k   = v.blk and v.k or 1
    local old = nil
    sid       = sid or (e and e.sid)
    for j = k, 1, -1 do
        local fj = v.blk and v.blk.ids[j] or v.fid
        for _, y in ipairs((M.cfgOf(fj) or {}).stairs or {}) do
            if sid and y.sid == sid and y.notch and not old then old = {e = y, fid = fj} end
        end
        if not v.blk then break end
    end
    local W0 = nil
    if old then
        local fr = frameOfRaw(old.fid)
        W0       = {}
        for m, q in ipairs(old.e.notch) do W0[m] = C.flat(In.toWorld(fr, q)) end
    end
    local S = Nt.shape(v.fid)
    if not S then return nil, "a plan works on a building of a free shape" end
    local T   = Nt.without(S, W0) or S
    local cut = nil
    local pts = x and x.pts or box
    if e then
        local poly, n = C.ringPath(T.pts, T.b), 0
        local mid     = (box[1] + box[3]) * 0.5
        for _, q in ipairs(box) do
            if C.inPoly(poly, q + C.flat(mid - q):normalized() * 0.03) then n = n + 1 end
        end
        if n == #box then return nil, "outside stairs go outside the building" end
        local any, gap = n > 0, math.huge
        for _, q in ipairs(box) do gap = math.min(gap, C.polyDist(poly, q)) end
        for _, q in ipairs(poly) do gap = math.min(gap, C.polyDist(box, q)) end
        if n == 0 and gap > 0.1 then return nil, "stairs have to touch the building" end
        for _, q in ipairs(pts) do
            if C.inPoly(poly, q + C.flat(mid - q):normalized() * 0.03) then any = true end
        end
        if any then
            local _, _, u0 = In.at(v.f.outer, e.a.w, e.a.t)
            local why
            cut, why = Nt.straddle(T, pts, u0)
            if not cut then return nil, why end
        end
    end
    local entries = x and x.entries or (e and {[v.fid] = e}) or {}
    local plan    = {sid = sid, floors = {}, kind = cut and "notch" or "free", W = cut and cut.W, entries = {}}
    if not cut and not T.old then
        for fid, y in pairs(entries) do
            local z = deepcopy(y)
            z.notch = nil
            plan.entries[fid] = {entry = z}
        end
        plan.entry = plan.entries[v.fid] and plan.entries[v.fid].entry
        return plan
    end
    local A  = cut and cut.a or T.pts[T.i]
    local Bp = cut and cut.b or T.pts[T.i % #T.pts + 1]
    for j = 1, k do
        local fid = v.blk and v.blk.ids[j] or v.fid
        local Sj  = (j == k) and S or Nt.shape(fid)
        local Tj  = (j == k) and T or (Sj and (Nt.without(Sj, W0) or Sj))
        if Tj then
            local m = cut and Nt.wallAt(Tj, A, Bp)
            if cut and not m then
                local poly = C.ringPath(Tj.pts, Tj.b)
                local mid  = (box[1] + box[3]) * 0.5
                for _, q in ipairs(pts) do
                    if C.inPoly(poly, q + C.flat(mid - q):normalized() * 0.03) then return nil, "half inside the building: a floor below has another shape here, its wall can not step in" end
                end
            end
            local F = {fid = fid, shape = Tj, pieces = {first = Tj.i}}
            if m then
                Tj.i     = m
                F.shape  = Nt.copy(Tj, nil, {at = m, pts = cut.W})
                F.pieces = {first = F.shape.i, a = F.shape.i + 1, back = F.shape.i + 2, c = F.shape.i + 3, rest = F.shape.i + 4}
                if not Bl.ringValid(F.shape.pts, F.shape.b) then return nil, "half inside the building: the wall would cross another wall" end
            end
            F.changed = F.shape ~= Sj
            if F.changed and F.pieces.first then
                Tj.wall0  = Sj.from and Tj.from[Tj.i] or Tj.i
                local cfg = M.cfgOf(fid) or {}
                F.got     = Nt.gather(Sj, Tj, cfg, Lk.floor(fid), sid)
                for _, dr in ipairs(m and F.got.doors or {}) do
                    local s, hw = (dr.p - A):dot(cut.u), dr.row.width / 2.0
                    if dr.on == "first" or dr.on == "rest" then
                        if s - hw >= cut.s0 + 0.05 and s + hw <= cut.s1 - 0.05 then
                            dr.back = true
                        elseif s + hw > cut.s0 and s - hw < cut.s1 then
                            return nil, "half inside the building: a door or a parking entrance stands on the edge of where the wall would step in"
                        end
                    end
                end
            end
            plan.floors[#plan.floors + 1] = F
            local y = entries[fid]
            if y then
                local vf               = M.view(fid) or v
                local p0, n0, u0       = In.at(vf.f.outer, y.a.w, y.a.t)
                local U, i             = F.shape, cut and F.pieces.back or F.pieces.first
                local pn               = (U.pts[i] + U.pts[i % #U.pts + 1]) * 0.5
                local z                = deepcopy(y)
                local ds, dd           = C.flat(p0 - pn):dot(u0), C.flat(p0 - pn):dot(n0)
                z.s0, z.s1, z.d0, z.d1 = C.roundTo(y.s0 + ds, 1000), C.roundTo(y.s1 + ds, 1000), C.roundTo(y.d0 + dd, 1000), C.roundTo(y.d1 + dd, 1000)
                z.notch                = nil
                if cut then
                    local fr = frameOfRaw(fid)
                    z.notch  = {}
                    for mm, q in ipairs(cut.W) do z.notch[mm] = In.toLocal(fr, q) end
                end
                plan.entries[fid] = {entry = z, anchor = i}
            end
        end
    end
    for fid, y in pairs(entries) do
        if not plan.entries[fid] then
            local z = deepcopy(y)
            z.notch = nil
            plan.entries[fid] = {entry = z}
        end
    end
    plan.entry = plan.entries[v.fid] and plan.entries[v.fid].entry
    return plan
end

M.outWrite = function(v, plan)
    Lk.cache  = nil
    local sid = plan.sid or newGid({v.fid}, "s", "stairs")
    local n   = #plan.floors
    local did = {}
    C.transaction("MageStairs", function()
        for j, F in ipairs(plan.floors) do
            local en     = plan.entries[F.fid]
            local stairs = {sid = sid, entry = en and en.entry, anchor = en and en.anchor}
            did[F.fid]   = true
            if F.changed then
                B.setRing({F.fid}, F.shape.pts, F.shape.b, F.shape.from, nil, (j == n) and v.blk and v.blk.ids[v.k + 1] or nil, nil,
                          function(_, cfg, ring) Nt.tune(F, cfg, ring, stairs) end)
            else
                B.editLook(F.fid, function(cfg) Nt.tune({shape = F.shape, pieces = F.pieces}, cfg, B.ringOf(F.fid), stairs) end)
            end
        end
        for fid, en in pairs(plan.entries) do
            if not did[fid] then
                did[fid] = true
                B.editLook(fid, function(cfg) Nt.tune({}, cfg, B.ringOf(fid), {sid = sid, entry = en.entry}) end)
            end
        end
        for _, fid in ipairs(plan.drop or {}) do
            if not did[fid] then
                B.editLook(fid, function(cfg) Nt.tune({}, cfg, B.ringOf(fid), {sid = sid}) end)
            end
        end
    end)
    return sid
end

M.outFitCut = function(v, e, full)
    e.full  = nil
    local H = M.outFit(v, e)
    if not H or (e.lay or "straight") ~= "straight" then return H end
    local rect = In.stairsRect(v.f.outer, e)
    local foot
    if e.up == "u" then
        foot = (rect[1] + rect[4]) * 0.5
    elseif e.up == "-u" then
        foot = (rect[2] + rect[3]) * 0.5
    else
        foot = (rect[3] + rect[4]) * 0.5
    end
    local top  = (rect[1] + rect[3]) - foot
    local zTop = v.z0 + In.cap
    for _ = 1, 4 do
        if H >= full - 0.01 or H < 0.3 then break end
        local g = E.ground(C.flat(top + (foot - top) * (H / full)), zTop)
        if not g then break end
        local Hn = zTop - g
        if math.abs(Hn - H) < 0.01 then break end
        H = Hn
    end
    if H < full - 0.01 then
        e.h, e.full = C.roundTo(math.max(0.3, H), 100), C.roundTo(full, 100)
    end
    return H
end

M.outFlights = function(fid, base, all)
    local list = {}
    local k0   = (M.view(fid) or {}).k or 1
    for _, x in ipairs(all and M.twins(fid) or {fid}) do
        local vx = M.view(x)
        if vx then
            local e = deepcopy(base)
            if all and (e.up == "u" or e.up == "-u") and ((vx.k or 1) - k0) % 2 ~= 0 then e.up = (e.up == "u") and "-u" or "u" end
            local below = all and vx.blk and vx.blk.ids[vx.k - 1]
            local vb    = below and M.view(below)
            local keep  = true
            if vb then
                e.h = C.roundTo(vx.z0 - vb.z0, 100)
            else
                local above = all and vx.blk and vx.blk.ids[vx.k + 1]
                local va    = above and M.view(above)
                local H
                if va then H = M.outFitCut(vx, e, va.z0 - vx.z0) else H = M.outFit(vx, e) end
                if H and H < 0.3 and x ~= fid then keep = false end
            end
            if keep then list[#list + 1] = {fid = x, v = vx, e = e} end
        end
    end
    return list
end

M.outTry = function(v, e, all)
    if not e.out then return M.stairsOk(v, e) end
    local list = M.outFlights(v.fid, e, all)
    local mine = e
    for _, fl in ipairs(list) do if fl.fid == v.fid then mine = fl.e end end
    local plan, why = M.outPlanAll(list, nil, v.fid)
    if not plan then return false, why, mine end
    return true, nil, mine
end

M.outPlanAll = function(list, sid, main)
    local top, pts, entries = nil, {}, {}
    for _, fl in ipairs(list) do
        local ok, why, _, pl = M.stairsOk(fl.v, fl.e, true)
        if not ok then return nil, why end
        if ok then
            for _, q in ipairs(pl.box) do pts[#pts + 1] = q end
            fl.box, entries[fl.fid] = pl.box, fl.e
            if not top or (fl.v.k or 1) > (top.v.k or 1) then top = fl end
        end
    end
    if not top then return nil end
    local plan, why = M.outPlan(top.v, top.e, top.box, sid, {pts = pts, entries = entries})
    if not plan then return nil, why end
    return plan, nil, top.v
end

M.stairsOk = function(v, e, raw)
    local lines = e.out and v.f.outer or v.f.inner
    if not lines then return false, "only a hollow building takes stairs inside" end
    local H       = e.out and (e.h or 0.0) or (v.z1 - v.z0)
    local sp, why = In.stairsSpec(lines, e, v.z0 + In.cap - (e.out and H or 0.0), H)
    if not sp then return false, why end
    local pl = In.stairsPlan(sp)
    if not pl then return false, "too small for stairs" end
    if e.out then
        if H < 0.3 then return false, "the floor is too low for outside stairs" end
        if raw then return true, nil, sp, pl end
        local plan, why2 = M.outPlan(v, e, pl.box)
        if not plan then return false, why2 end
        return true, nil, sp, pl, plan
    end
    if not (v.blk and v.blk.ids[v.k + 1]) then return false, "the top floor has no floor above for stairs to go up to" end
    local poly = innerPoly(v.f)
    local mid  = (pl.box[1] + pl.box[3]) * 0.5
    for _, q in ipairs(pl.box) do
        if not C.inPoly(poly, q + C.flat(mid - q):normalized() * 0.03) then return false, "the stairs do not fit inside the walls" end
    end
    return true, nil, sp, pl
end

-- =============================================================================
-- STAIR HOLES
-- =============================================================================

local function holesSig(cfg, at)
    local out = {}
    for _, h in ipairs(cfg.holes or {}) do
        if h.at == at and (h.src:sub(1, 3) == "st:" or at == "open") then
            local pts = {}
            for _, q in ipairs(h.pts) do pts[#pts + 1] = string.format("%.2f,%.2f", q[1], q[2]) end
            out[#out + 1] = h.src .. "=" .. table.concat(pts, ";")
        end
    end
    table.sort(out)
    return table.concat(out, "|")
end

local function shapeSig(fid)
    local o = Store.find(fid)
    if not o then return "" end
    local out = {C.objDyn(o, B.windowsField()) or ""}
    local u   = Store.isGhost(fid) and Store.unit(fid)
    if u then
        for _, n in ipairs(u.nodes) do out[#out + 1] = string.format("%.3f,%.3f,%.3f,%.3f", n[1], n[2], n[3], n[5]) end
    else
        for i = 0, o:getNodeCount() - 1 do
            local q = o:getNodePosition(i)
            out[#out + 1] = string.format("%.3f,%.3f,%.3f,%.3f", q.x, q.y, q.z, o:getNodeDepth(i))
        end
    end
    return table.concat(out, ";")
end

M.holeSigs = {}
M.holeIds  = {}

M.holeSeq = nil

M.syncHoles = function()
    local ch   = Store.since(M.holeSeq)
    M.holeSeq  = Store.changes()
    local list = B.blocks()
    if ch and list == M.holeList then return false end
    M.holeList       = list
    local wrote, was = false, M.holeSigs
    M.holeSigs       = {}
    for _, b in ipairs(list) do
        local ids  = table.concat(b.ids, ",")
        local keep = ch and was[b.root] ~= nil and M.holeIds[b.root] == ids
        for _, fid in ipairs(b.ids) do
            if not keep then break end
            keep = not ch[fid] and Store.isGhost(fid)
        end
        if keep then
            M.holeSigs[b.root] = was[b.root]
        else
            local parts = {}
            for k, fid in ipairs(b.ids) do parts[k] = shapeSig(fid) end
            local sig = table.concat(parts, "|")
            M.holeSigs[b.root] = sig
            local any = sig:find('"stairs"', 1, true) or sig:find('"holes"', 1, true)
            if was[b.root] ~= sig and any and M.syncBlock(b) then
                wrote = true
                for k, fid in ipairs(b.ids) do parts[k] = shapeSig(fid) end
                M.holeSigs[b.root] = table.concat(parts, "|")
            end
        end
        M.holeIds[b.root] = ids
    end
    if wrote then
        Lk.cache = nil
        B.index(true)
        M.holeList = nil
    end
    return wrote
end

M.syncBlock = function(b)
    local wrote = false
    for k, fid in ipairs(b.ids) do
        local cfg = M.cfgOf(fid)
        local fr  = cfg and cfg.hollow and frameOfRoad(fid)
        if fr then
            local below = b.ids[k - 1] and M.cfgOf(b.ids[k - 1])
            local want  = deepcopy(cfg)
            setHoles(want, "top", fr, holesFrom(fid, cfg.stairs))
            setHoles(want, "floor", fr, below and holesFrom(b.ids[k - 1], below.stairs) or {})
            local above = b.ids[k + 1] and M.cfgOf(b.ids[k + 1])
            setOpens(want, fr, above and above.hollow and opensFrom(b.ids[k + 1], above.stairs) or {})
            if holesSig(want, "top") ~= holesSig(cfg, "top") or holesSig(want, "floor") ~= holesSig(cfg, "floor") or holesSig(want, "open") ~= holesSig(cfg, "open") then
                C.wrote()
                C.dynSet(fid, B.windowsField(), W.encode(want))
                wrote = true
            end
        end
    end
    return wrote
end

return M
