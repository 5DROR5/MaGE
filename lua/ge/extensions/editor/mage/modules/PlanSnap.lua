-- =============================================================================
-- MaGE - snapping of the building plan
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C  = require("editor/mage/core/Common")
local Bl = require("editor/mage/modules/Blocks")
local In = require("editor/mage/modules/Inside")

M.angStep = math.rad(15)
M.lenStep = 0.5
M.lenPull = 0.12

M.names = {corner = "corner", mid = "middle of a wall", wend = "end of a wall", op = "door or window", stairs = "corner of the stairs",
           roof = "corner of a roof part", wall = "on a wall", line = "in line with a corner", cross = "in line with two corners",
           ang = "angle", grid = nil}

local function collect(v)
    local pts, segs = {}, {}
    local function add(p, k, i, gid) pts[#pts + 1] = {p = C.flat(p), k = k, i = i, gid = gid} end
    for i, q in ipairs(v.pts) do
        add(q, "corner", i)
        local len = Bl.ringLen(v.pts, v.ring, i)
        add(Bl.ringAt(v.pts, v.ring, i, len / 2.0), "mid", i)
    end
    for _, k in ipairs(v.f.outer.keys) do
        local w = v.f.outer.walls[k].pts
        for i = 2, #w do segs[#segs + 1] = {a = C.flat(w[i - 1]), b = C.flat(w[i]), outer = true} end
    end
    if v.f.inner then
        for _, k in ipairs(v.f.inner.keys) do
            local w = v.f.inner.walls[k].pts
            for i = 2, #w do segs[#segs + 1] = {a = C.flat(w[i - 1]), b = C.flat(w[i])} end
            add(w[1], "corner")
            pts[#pts].inner = true
        end
        for i, r in pairs(v.f.parts) do
            local e = v.f.list[i]
            add(r.a, "wend", nil, e.gid)
            add(r.b, "wend", nil, e.gid)
            add((r.a + r.b) * 0.5, "mid", nil, e.gid)
            segs[#segs + 1] = {a = C.flat(r.a), b = C.flat(r.b), gid = e.gid}
            local u = C.flat(r.b - r.a):normalized()
            for _, op in ipairs(e.ops or {}) do add(C.flat(r.a) + u * op.at, "op", nil, e.gid) end
        end
    end
    for _, sp in ipairs(v.stairs or {}) do
        if sp.plan then for _, q in ipairs(sp.plan.box) do add(q, "stairs") end end
    end
    return {pts = pts, segs = segs}
end

M.of = function(v)
    v.snap = v.snap or collect(v)
    return v.snap
end

local function proj(a, b, p)
    local _, t, q = C.segNear(a, b, p)
    return q, t
end

local function cross2(a, da, b, db)
    local den = da.x * db.y - da.y * db.x
    if math.abs(den) < 1e-9 then return nil end
    local t = ((b.x - a.x) * db.y - (b.y - a.y) * db.x) / den
    return a + da * t
end

local function gridded(fr, p)
    local q = In.toLocal(fr, p)
    return In.toWorld(fr, {C.roundTo(q[1] / In.step, 1) * In.step, C.roundTo(q[2] / In.step, 1) * In.step}, 0)
end

M.at = function(v, p, tol, o)
    o = o or {}
    p = C.flat(p)
    if o.free then return p, nil end
    local S    = M.of(v)
    local list = S.pts
    if o.extra then
        list = {}
        for _, x in ipairs(S.pts) do list[#list + 1] = x end
        for _, x in ipairs(o.extra) do list[#list + 1] = {p = C.flat(x.p), k = x.k} end
    end
    local best, bd = nil, tol
    for _, x in ipairs(list) do
        local d = (x.p - p):length()
        if d < bd and not (o.skip and o.skip(x)) then best, bd = x, d end
    end
    if best then return best.p, {k = best.k, at = best.p} end
    local U              = v.frame.u
    local N              = vec3(-U.y, U.x, 0)
    local gu, gn, du, dn = nil, nil, tol, tol
    for _, x in ipairs(list) do
        if not (o.skip and o.skip(x)) and (x.p - p):length() > tol then
            local a, b = math.abs((x.p - p):dot(U)), math.abs((x.p - p):dot(N))
            if a < du then gu, du = x, a end
            if b < dn then gn, dn = x, b end
        end
    end
    if gu and gn then
        local q = cross2(gu.p, N, gn.p, U)
        if q then return q, {k = "cross", at = q, guides = {{gu.p, q}, {gn.p, q}}} end
    end
    local g, gd       = gu or gn, gu and N or U
    local seg, sd, sq = nil, tol, nil
    if o.lines ~= false then
        for _, s in ipairs(S.segs) do
            local q = proj(s.a, s.b, p)
            local d = (q - p):length()
            if d < sd and not (o.skipSeg and o.skipSeg(s)) then seg, sd, sq = s, d, q end
        end
    end
    if seg and g then
        local q = cross2(g.p, gd, seg.a, seg.b - seg.a)
        if q and (q - p):length() < tol * 1.5 then return q, {k = "line", at = q, guides = {{g.p, q}}, on = true} end
    end
    if seg then return sq, {k = "wall", at = sq} end
    if o.from then
        local d = p - o.from
        local L = d:length()
        if L > 1e-6 then
            local base = o.base or U
            local ang  = math.atan2(d.y, d.x) - math.atan2(base.y, base.x)
            local sa   = C.roundTo(ang / M.angStep, 1) * M.angStep
            local dir  = vec3(math.cos(sa) * base.x - math.sin(sa) * base.y, math.sin(sa) * base.x + math.cos(sa) * base.y, 0)
            local q    = o.from + dir * L
            if g then
                local x = cross2(o.from, dir, g.p, gd)
                if x and (x - p):length() < tol * 1.5 and (x - o.from):dot(dir) > 0 then return x, {k = "line", at = x, guides = {{g.p, x}}} end
            end
            local l2 = C.roundTo(L / M.lenStep, 1) * M.lenStep
            if math.abs(l2 - L) < M.lenPull then L = l2 else L = C.roundTo(L / In.step, 1) * In.step end
            q = o.from + dir * L
            return q, {k = "ang", at = q, deg = math.deg(sa)}
        end
    end
    if g then
        local q = cross2(g.p, gd, gridded(v.frame, p), (g == gu) and U or N)
        if q then return q, {k = "line", at = q, guides = {{g.p, q}}} end
    end
    return gridded(v.frame, p), nil
end

M.along = function(v, p, dir, tol, o)
    o                  = o or {}
    local S            = M.of(v)
    local U            = v.frame.u
    local N            = vec3(-U.y, U.x, 0)
    local best, bd, bq = nil, tol, nil
    for _, x in ipairs(S.pts) do
        if not (o.skip and o.skip(x)) then
            for _, ax in ipairs({U, N}) do
                local q = cross2(x.p, ax, p, dir)
                if q and (q - p):length() < bd and math.abs(ax:dot(dir)) < 0.999 then best, bd, bq = x, (q - p):length(), q end
            end
        end
    end
    if best then return bq, {k = ((bq - best.p):length() < 1e-3) and best.k or "line", at = bq, guides = {{best.p, bq}}} end
    return p, nil
end

return M
