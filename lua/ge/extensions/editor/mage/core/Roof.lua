-- =============================================================================
-- MaGE - pitched roofs over a building floor
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Window = require("editor/mage/core/Window")
local C      = require("editor/mage/core/Common")
local Hip    = require("editor/mage/core/Hip")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local eps      = 1e-4
local edgeTol  = 1e-5
local lineTol  = 1e-3
local step     = 1e-3
local gut      = {w = 0.12, h = 0.09}
local sideCos  = 0.7
local inLine   = math.cos(math.rad(15.0))
local covered  = 0.995
local stepTol  = 0.002
local stepMin  = 0.02
local eaveMost = 2.0
local snapLen  = 1e-4
local up       = vec3(0, 0, 1)
local down     = vec3(0, 0, -1)
local mansard  = {pitch = 70.0, height = 2.4, share = 0.6, over = 0.1}

-- =============================================================================
-- FRAMES
-- =============================================================================

local function frames(stations, nc, np, tangents, grow, lift)
    local out, s = {}, 0.0
    for i = 1, np do
        local R, L = stations[i].top[1], stations[i].top[nc]
        local w    = vec3(L.x - R.x, L.y - R.y, 0)
        local c    = vec3((R.x + L.x) / 2.0, (R.y + L.y) / 2.0, 0)
        if i > 1 then s = s + (c - out[i - 1].c):length() end
        out[i] = {c = c, u = C.horiz(w), h = w:length() / 2.0 + grow, zr = R.z + lift, zl = L.z + lift, s = s, t = C.horiz(tangents[i]), lift = lift}
    end
    return out
end

local function beyond(a, ds)
    return {c = a.c + a.t * ds, u = a.u, h = a.h, zr = a.zr, zl = a.zl, t = a.t, lift = a.lift}
end

local function sample(F, s)
    local n = #F
    if s <= 0.0 then return beyond(F[1], s) end
    if s >= F[n].s then return beyond(F[n], s - F[n].s) end
    local k = 1
    while k < n - 1 and F[k + 1].s < s do k = k + 1 end
    local a, b = F[k], F[k + 1]
    local f    = (b.s - a.s > 1e-9) and (s - a.s) / (b.s - a.s) or 0.0
    return {c = a.c + (b.c - a.c) * f, u = C.horiz(a.u + (b.u - a.u) * f), h = a.h + (b.h - a.h) * f,
            zr = a.zr + (b.zr - a.zr) * f, zl = a.zl + (b.zl - a.zl) * f, t = C.horiz(a.t + (b.t - a.t) * f), lift = a.lift}
end

local function zTop(fr, d)
    return fr.zr + (fr.zl - fr.zr) * (d + fr.h) / math.max(1e-9, 2.0 * fr.h)
end

local function pt(fr, d, z)
    return vec3(fr.c.x + fr.u.x * d, fr.c.y + fr.u.y * d, z)
end

-- =============================================================================
-- SHAPE
-- =============================================================================

local function spec(m, L, grow, cut)
    local depth = Window.modValue(m, "depth")
    local hip   = m.shape == "hip" or m.shape == "mansard"
    local sp    = {wa = -grow, wb = L + grow, oa = Window.modValue(m, "over"), hipA = hip, hipB = hip,
                   prof = (m.shape == "shed") and (m.high == "right" and "shedR" or "shedL") or "gable", depth = depth}
    sp.over  = sp.oa
    sp.oa    = m.gable or sp.oa
    sp.ob    = sp.oa
    sp.ridge = (m.shape ~= "shed") and Window.modValue(m, "ridge") or 0.0
    if m.part == "start" then
        sp.wb, sp.ob, sp.hipB, sp.innerB = math.min(depth, L), 0.0, false, true
    elseif m.part == "end" then
        sp.wa, sp.oa, sp.hipA, sp.innerA = math.max(0.0, L - depth), 0.0, false, true
    elseif m.part == "right" or m.part == "left" then
        sp.side, sp.hipA, sp.hipB = m.part, false, false
    end
    if cut then
        if cut.start then sp.oa, sp.hipA = 0.0, false end
        if cut["end"] then sp.ob, sp.hipB = 0.0, false end
        sp.cutR, sp.cutL = cut.right, cut.left
    end
    return sp
end

local function inCut(list, s)
    for _, c in ipairs(list or {}) do
        if s >= c[1] - 1e-6 and s <= c[2] + 1e-6 then return true end
    end
    return false
end

local function span(sp, fr, s)
    local h, oR, oL = fr.h, sp.over, sp.over
    if s and inCut(sp.cutR, s) then oR = 0.0 end
    if s and inCut(sp.cutL, s) then oL = 0.0 end
    if sp.side == "right" then return -h - oR, math.min(h, -h + sp.depth), true, false end
    if sp.side == "left" then return math.max(-h, h - sp.depth), h + oL, false, true end
    return -h - oR, h + oL, true, true
end

local function rise(sp, fr, d)
    local h = fr.h
    if sp.side == "right" or (not sp.side and sp.prof == "shedL") then return d + h end
    if sp.side == "left" or (not sp.side and sp.prof == "shedR") then return h - d end
    local r = sp.ridge * h
    if r == 0 then return math.min(d + h, h - d) end
    return math.min(d + h, (h - d) * (h + r) / (h - r))
end

local function hipAt(sp, s)
    local b = math.huge
    if sp.hipA then b = math.min(b, s - sp.wa) end
    if sp.hipB then b = math.min(b, sp.wb - s) end
    return b
end

local function columns(sp, fr, s)
    local dA, dB = span(sp, fr, s)
    if sp.side or sp.prof ~= "gable" then return {dA, dB} end
    local b = hipAt(sp, s)
    local r = sp.ridge * fr.h
    if r == 0 then return {dA, math.max(dA, math.min(0.0, -fr.h + b)), 0.0, math.min(dB, math.max(0.0, fr.h - b)), dB} end
    local k = (fr.h + r) / (fr.h - r)
    return {dA, math.max(dA, math.min(r, -fr.h + b)), r, math.min(dB, math.max(r, fr.h - b / k)), dB}
end

local function samples(sp, F)
    local sa, sb = sp.wa - sp.oa, sp.wb + sp.ob
    local list   = {sa, sb, sp.wa, sp.wb}
    for _, f in ipairs(F) do list[#list + 1] = f.s end
    if sp.hipA then list[#list + 1] = sp.wa + sample(F, sp.wa).h end
    if sp.hipB then list[#list + 1] = sp.wb - sample(F, sp.wb).h end
    if sp.hipA and sp.hipB then list[#list + 1] = (sp.wa + sp.wb) / 2.0 end
    for _, cuts in ipairs({sp.cutR or {}, sp.cutL or {}}) do
        for _, c in ipairs(cuts) do
            for _, v in ipairs({c[1] - step, c[1], c[2], c[2] + step}) do list[#list + 1] = v end
        end
    end
    table.sort(list)
    local out = {}
    for _, s in ipairs(list) do
        if s >= sa - eps and s <= sb + eps and (#out == 0 or s - out[#out] > eps) then out[#out + 1] = math.max(sa, math.min(sb, s)) end
    end
    return out
end

-- =============================================================================
-- RIDGE CAP
-- =============================================================================

local function cap(ctx, sm, pts, tn, uv, capW, capH)
    if #pts < 2 then return end
    local fr = {}
    for k, p in ipairs(pts) do
        local a, b = pts[math.max(1, k - 1)], pts[math.min(#pts, k + 1)]
        local t    = C.horiz(b - a)
        local u    = vec3(-t.y, t.x, 0)
        fr[k]      = {l = p - u * capW - vec3(0, 0, capW * tn), r = p + u * capW - vec3(0, 0, capW * tn), t = p + vec3(0, 0, capH), u = u}
    end
    local run = 0.0
    for k = 1, #pts - 1 do
        local A, B = fr[k], fr[k + 1]
        local len  = (pts[k + 1] - pts[k]):length()
        local ua   = {uv(run, -capW), uv(run, 0.0), uv(run, capW)}
        local ub   = {uv(run + len, -capW), uv(run + len, 0.0), uv(run + len, capW)}
        run        = run + len
        ctx.emit(sm, {A.l, B.l, B.t, A.t}, {ua[1], ub[1], ub[2], ua[2]}, up - A.u)
        ctx.emit(sm, {A.t, B.t, B.r, A.r}, {ua[2], ub[2], ub[3], ua[3]}, up + A.u)
        ctx.emit(sm, {A.l, A.r, B.r, B.l}, {ua[1], ua[3], ub[3], ub[1]}, down)
    end
    for _, e in ipairs({{1, 2}, {#pts, #pts - 1}}) do
        local f = fr[e[1]]
        ctx.emit(sm, {f.l, f.r, f.t}, {uv(0.0, -capW), uv(0.0, capW), uv(capH, 0.0)}, C.horiz(pts[e[1]] - pts[e[2]]))
    end
end

local function caps(ctx, sm, sp, secs, tn, uv, capW, capH)
    if sp.side or sp.prof ~= "gable" then return end
    local ridge = {}
    for _, sec in ipairs(secs) do
        if math.abs(sec.row[2].d - sec.row[3].d) < eps and math.abs(sec.row[4].d - sec.row[3].d) < eps then ridge[#ridge + 1] = sec.row[3].p end
    end
    cap(ctx, sm, ridge, tn, uv, capW, capH)
    for _, e in ipairs({{sp.hipA, 1, #secs, 1}, {sp.hipB, #secs, 1, -1}}) do
        if e[1] then
            for _, col in ipairs({2, 4}) do
                local line = {}
                for j = e[2], e[3], e[4] do
                    line[#line + 1] = secs[j].row[col].p
                    if math.abs(secs[j].row[col].d - secs[j].row[3].d) < eps then break end
                end
                cap(ctx, sm, line, tn, uv, capW, capH)
            end
        end
    end
end

-- =============================================================================
-- GUTTERS
-- =============================================================================

local function trough(ctx, sm, run, su)
    local lo = vec3(0, 0, gut.h)
    local s  = 0.0
    for j = 1, #run - 1 do
        local A, B           = run[j], run[j + 1]
        local l              = (B.p - A.p):length()
        local u0             = s / su
        local u1             = (s + l) / su
        s                    = s + l
        local ai, bi, ao, bo = A.p, B.p, A.p + A.o * gut.w, B.p + B.o * gut.w
        local o              = (A.o + B.o):normalized()
        ctx.emit(sm, {ao, bo, bo - lo, ao - lo}, {{u0, 0.0}, {u1, 0.0}, {u1, 1.0}, {u0, 1.0}}, o)
        ctx.emit(sm, {ai - lo, bi - lo, bo - lo, ao - lo}, {{u0, 0.0}, {u1, 0.0}, {u1, 1.0}, {u0, 1.0}}, down)
        ctx.emit(sm, {ai, bi, bi - lo, ai - lo}, {{u0, 0.0}, {u1, 0.0}, {u1, 1.0}, {u0, 1.0}}, o * -1.0)
        ctx.emit(sm, {ai, bi, bo, ao}, {{u0, 0.0}, {u1, 0.0}, {u1, 1.0}, {u0, 1.0}}, up)
    end
    for _, e in ipairs({{run[1], run[2]}, {run[#run], run[#run - 1]}}) do
        local P, t = e[1], (e[1].p - e[2].p):normalized()
        ctx.emit(sm, {P.p, P.p + P.o * gut.w, P.p + P.o * gut.w - lo, P.p - lo}, {{0.0, 0.0}, {1.0, 0.0}, {1.0, 1.0}, {0.0, 1.0}}, t)
    end
end

local function gutters(ctx, sp, secs, slab)
    local sm, su = ctx.gutterSm()
    local runs   = {}
    local function side(face, cutList, pick, sign)
        if not ctx.gutter[face] then return end
        local run = {}
        for _, sec in ipairs(secs) do
            if inCut(cutList, sec.s) then
                if #run >= 2 then runs[#runs + 1] = run end
                run = {}
            else
                local c       = pick(sec.row)
                run[#run + 1] = {p = c.p - slab, o = sec.fr.u * sign}
            end
        end
        if #run >= 2 then runs[#runs + 1] = run end
    end
    local flat = sp.side == nil
    if (sp.side ~= "left") and not (flat and sp.prof == "shedR") then
        side("right", sp.cutR, function(row) return row[1] end, -1.0)
    end
    if (sp.side ~= "right") and not (flat and sp.prof == "shedL") then
        side("left", sp.cutL, function(row) return row[#row] end, 1.0)
    end
    for _, e in ipairs({{sp.hipA, secs[1], -1.0, "start"}, {sp.hipB, secs[#secs], 1.0, "end"}}) do
        if e[1] and ctx.gutter[e[4]] then
            local run = {}
            for _, c in ipairs(e[2].row) do run[#run + 1] = {p = c.p - slab, o = e[2].fr.t * e[3]} end
            if #run >= 2 then runs[#runs + 1] = run end
        end
    end
    for _, run in ipairs(runs) do trough(ctx, sm, run, su) end
end

-- =============================================================================
-- BUILD
-- =============================================================================

local function build(m, stations, ctx)
    local F = frames(stations, ctx.nc, ctx.np, ctx.tangents, ctx.grow or 0.0, ctx.lift or 0.0)
    local L = F[#F].s
    if L < eps then return end
    local sp             = spec(m, L, ctx.grow or 0.0, ctx.cut)
    local thick          = Window.modValue(m, "thick")
    local slab           = vec3(0, 0, thick)
    local pitch          = math.rad(Window.modValue(m, "pitch"))
    local tn, co         = math.tan(pitch), math.cos(pitch)
    local sm, su, sv     = ctx.roofSm()
    local tex            = Window.modValue(m, "tex")
    su, sv               = su * tex, sv * tex
    local _, _, eaA, eaB = span(sp, F[1])
    local function face(a, b) if m.turn then return {b, a} end return {a, b} end
    local function uv(s, d) return face(s / su + 0.5, d / co / sv + 0.5) end
    local sa, sb, mid = sp.wa - sp.oa, sp.wb + sp.ob, (sp.wa + sp.wb) / 2.0
    local function plate(sec, d, k, first)
        local dA, dB = sec.row[1].d, sec.row[#sec.row].d
        local up     = (sp.side == "right" or (not sp.side and sp.prof == "shedL")) and 1 or (sp.side or sp.prof == "shedR") and -1 or nil
        if not up then
            if k == 1 then up = 1 elseif k == #sec.row - 1 then up = -1 end
        end
        if up then
            local v = (up > 0) and (d - dA) or (dB - d)
            return face(up * sec.s / su + 0.5, v / co / sv + 0.5)
        end
        if first then return face(-d / su + 0.5, (sec.s - sa) / co / sv + 0.5) end
        return face(d / su + 0.5, (sb - sec.s) / co / sv + 0.5)
    end
    local function wuv(s, fr, d, z) return {ctx.curbU(s), ctx.curbFaceV(zTop(fr, d) - z)} end

    local secs = {}
    for j, s in ipairs(samples(sp, F)) do
        local fr, b = sample(F, s), hipAt(sp, s)
        local sec   = {s = s, fr = fr, b = b, row = {}}
        sec.z       = function(d) return zTop(fr, d) + tn * math.min(rise(sp, fr, d), b) end
        for k, d in ipairs(columns(sp, fr, s)) do sec.row[k] = {d = d, p = pt(fr, d, sec.z(d))} end
        secs[j] = sec
    end
    if #secs < 2 then return end

    for j = 1, #secs - 1 do
        local A, B = secs[j], secs[j + 1]
        for k = 1, #A.row - 1 do
            local q  = {A.row[k].p, A.row[k + 1].p, B.row[k + 1].p, B.row[k].p}
            local fs = sp.hipA and (not sp.hipB or (A.s + B.s) / 2.0 < mid)
            local qu = {plate(A, A.row[k].d, k, fs), plate(A, A.row[k + 1].d, k, fs), plate(B, B.row[k + 1].d, k, fs), plate(B, B.row[k].d, k, fs)}
            ctx.emit(sm, q, qu, up)
            ctx.emit(sm, {q[1] - slab, q[2] - slab, q[3] - slab, q[4] - slab}, qu, down)
        end
        for _, e in ipairs({{1, -1.0, eaA}, {#A.row, 1.0, eaB}}) do
            local k, out = e[1], A.fr.u * e[2]
            local a, b   = A.row[k], B.row[k]
            ctx.emit(sm, {a.p, b.p, b.p - slab, a.p - slab}, {uv(A.s, a.d), uv(B.s, b.d), uv(B.s, b.d + thick), uv(A.s, a.d + thick)}, out)
            if not e[3] then
                local fa, fb = pt(A.fr, a.d, zTop(A.fr, a.d) - A.fr.lift), pt(B.fr, b.d, zTop(B.fr, b.d) - B.fr.lift)
                local ta, tb = pt(A.fr, a.d, math.max(fa.z, a.p.z - thick)), pt(B.fr, b.d, math.max(fb.z, b.p.z - thick))
                ctx.emit(ctx.wallSm(nil), {ta, tb, fb, fa},
                         {wuv(A.s, A.fr, a.d, ta.z), wuv(B.s, B.fr, b.d, tb.z), wuv(B.s, B.fr, b.d, fb.z), wuv(A.s, A.fr, a.d, fa.z)}, out)
            end
        end
        if A.s >= sp.wa - eps and B.s <= sp.wb + eps then
            for _, w in ipairs({{-1.0, "right"}, {1.0, "left"}}) do
                local da, db = A.fr.h * w[1], B.fr.h * w[1]
                local lo, hi = A.row[1].d, A.row[#A.row].d
                local inner  = (not eaA and math.abs(da - lo) < eps) or (not eaB and math.abs(da - hi) < eps)
                local fa, fb = pt(A.fr, da, zTop(A.fr, da)), pt(B.fr, db, zTop(B.fr, db))
                local za, zb = A.z(da) - thick, B.z(db) - thick
                if da > lo - eps and da < hi + eps and not inner and (za > fa.z + eps or zb > fb.z + eps) then
                    local ta, tb = pt(A.fr, da, math.max(za, fa.z)), pt(B.fr, db, math.max(zb, fb.z))
                    ctx.emit(ctx.wallSm(w[2]), {ta, tb, fb, fa},
                             {wuv(A.s, A.fr, da, ta.z), wuv(B.s, B.fr, db, tb.z), wuv(B.s, B.fr, db, fb.z), wuv(A.s, A.fr, da, fa.z)}, A.fr.u * w[1])
                end
            end
        end
    end

    for _, e in ipairs({{1, -1.0, sp.hipA, sp.wa, "start", sp.innerA}, {#secs, 1.0, sp.hipB, sp.wb, "end", sp.innerB}}) do
        local sec = secs[e[1]]
        local out = sec.fr.t * e[2]
        for k = 1, #sec.row - 1 do
            local a, b = sec.row[k], sec.row[k + 1]
            ctx.emit(sm, {a.p, b.p, b.p - slab, a.p - slab}, {uv(sec.s, a.d), uv(sec.s, b.d), uv(sec.s + thick, b.d), uv(sec.s + thick, a.d)}, out)
        end
        if not e[3] then
            local wall
            for _, w in ipairs(secs) do
                if math.abs(w.s - e[4]) < 2.0 * eps then wall = w end
            end
            if wall then
                local fr     = wall.fr
                local drop   = e[6] and fr.lift or 0.0
                local lo, hi = math.max(wall.row[1].d, -fr.h), math.min(wall.row[#wall.row].d, fr.h)
                local ds     = {hi}
                for k = #wall.row, 1, -1 do
                    local d = wall.row[k].d
                    if d < hi - eps and d > lo + eps and d < ds[#ds] - eps then ds[#ds + 1] = d end
                end
                ds[#ds + 1] = lo
                local vs, us = {pt(fr, lo, zTop(fr, lo) - drop), pt(fr, hi, zTop(fr, hi) - drop)}, {}
                for _, d in ipairs(ds) do
                    local p = pt(fr, d, math.max(zTop(fr, d) - drop, wall.z(d) - thick))
                    if (p - vs[#vs]):length() > eps and (p - vs[1]):length() > eps then vs[#vs + 1] = p end
                end
                for k, v in ipairs(vs) do us[k] = {ctx.curbU((v - pt(fr, lo, v.z)):length()), ctx.curbFaceV(zTop(fr, lo) - v.z)} end
                if #vs >= 3 then ctx.emit(ctx.wallSm(e[5]), vs, us, out) end
            end
        end
    end
    if m.cap then caps(ctx, sm, sp, secs, tn, uv, Window.modValue(m, "capW"), Window.modValue(m, "capH")) end
    if ctx.gutter then gutters(ctx, sp, secs, slab) end
end

local function under(m, stations, ctx)
    local F = frames(stations, ctx.nc, ctx.np, ctx.tangents, ctx.grow or 0.0, ctx.lift or 0.0)
    local L = F[#F].s
    if L < eps or #F < 2 then return nil end
    local sp     = spec(m, L, ctx.grow or 0.0, ctx.cut)
    local thick  = Window.modValue(m, "thick")
    local tn     = math.tan(math.rad(Window.modValue(m, "pitch")))
    local sa, sb = sp.wa - sp.oa, sp.wb + sp.ob
    return function(q)
        local best, s = math.huge, 0.0
        for i = 1, #F - 1 do
            local a, b = F[i].c, F[i + 1].c
            local dx   = b.x - a.x
            local dy   = b.y - a.y
            local l2   = dx * dx + dy * dy
            local raw  = (l2 > 1e-12) and ((q.x - a.x) * dx + (q.y - a.y) * dy) / l2 or 0.0
            local t    = math.max(0.0, math.min(1.0, raw))
            local d    = (q.x - a.x - dx * t) ^ 2 + (q.y - a.y - dy * t) ^ 2
            if d < best then
                best, s = d, F[i].s + (F[i + 1].s - F[i].s) * t
                if raw < 0.0 and i == 1 then s = raw * math.sqrt(l2) end
                if raw > 1.0 and i == #F - 1 then s = F[i].s + raw * math.sqrt(l2) end
            end
        end
        if s < sa - eps or s > sb + eps then return nil end
        local fr     = sample(F, s)
        local d      = (q.x - fr.c.x) * fr.u.x + (q.y - fr.c.y) * fr.u.y
        local dA, dB = span(sp, fr, s)
        if d < dA - eps or d > dB + eps then return nil end
        return zTop(fr, d) + tn * math.min(rise(sp, fr, d), hipAt(sp, s)) - thick
    end
end

-- =============================================================================
-- OUTLINE
-- =============================================================================

local function crossing(pts, a, d, len)
    local hits, side, inner = {}, {}, false
    for i, p in ipairs(pts) do
        side[i] = (p.x - a.x) * -d.y + (p.y - a.y) * d.x
        inner   = inner or side[i] > lineTol
        if math.abs(side[i]) < lineTol then hits[#hits + 1] = {u = (p.x - a.x) * d.x + (p.y - a.y) * d.y, z = p.z} end
    end
    if not inner then return nil end
    for i = 1, #pts do
        local j      = i % #pts + 1
        local sp, sq = side[i], side[j]
        if (sp > lineTol and sq < -lineTol) or (sp < -lineTol and sq > lineTol) then
            local p, q = pts[i], pts[j]
            local x    = p + (q - p) * (sp / (sp - sq))
            hits[#hits + 1] = {u = (x.x - a.x) * d.x + (x.y - a.y) * d.y, z = x.z}
        end
    end
    if #hits < 2 then return nil end
    local h0, h1 = hits[1], hits[1]
    for _, h in ipairs(hits) do
        if h.u < h0.u then h0 = h end
        if h.u > h1.u then h1 = h end
    end
    local u0, u1 = math.max(0.0, h0.u), math.min(len, h1.u)
    if u1 - u0 < eps then return nil end
    local function zAt(u) return h0.z + (h1.z - h0.z) * (u - h0.u) / math.max(1e-9, h1.u - h0.u) end
    return u0, zAt(u0), u1, zAt(u1)
end

local function eavePoly(wall, over, cuts, noOver, own)
    local n = #wall
    local d = {}
    for i = 1, n do d[i] = (noOver and noOver[i]) and 0.0 or (own and own[i]) or over end
    local out = {}
    for i = 1, n do
        local h       = (i - 2) % n + 1
        local a, p, b = wall[h], wall[i], wall[i % n + 1]
        local u, v    = C.horiz(p - a), C.horiz(b - p)
        local nu, nv  = vec3(u.y, -u.x, 0), vec3(v.y, -v.x, 0)
        local pa, pb  = p + nu * d[h], p + nv * d[i]
        local den     = u.x * v.y - u.y * v.x
        if math.abs(den) < 1e-9 then
            out[i] = pb
        else
            local t    = ((pb.x - pa.x) * v.y - (pb.y - pa.y) * v.x) / den
            local q    = pa + u * t
            local off  = C.horiz(q - p)
            local far  = C.flat(q - p):length()
            local most = eaveMost * math.max(d[h], d[i])
            out[i]     = (far > most and most > 0.0) and (p + off * most) or q
        end
    end
    return out
end

local function half(pts, ax, ay, c, tag)
    local out, n = {}, #pts
    for i = 1, n do
        local p, q   = pts[i], pts[i % n + 1]
        local dp, dq = p[1] * ax + p[2] * ay - c, q[1] * ax + q[2] * ay - c
        if dp >= 0 then out[#out + 1] = (tag and dp < 1e-7) and {p[1], p[2], p[3], tag} or p end
        if (dp >= 0) ~= (dq >= 0) then
            local t       = dp / (dp - dq)
            out[#out + 1] = {p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t, p[3] + (q[3] - p[3]) * t, tag}
        end
    end
    return out
end

local function area2(pts)
    local a = 0.0
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1]
        a          = a + p[1] * q[2] - q[1] * p[2]
    end
    return math.abs(a) / 2.0
end

local function clipFaces(fs, wall, eaves, cuts)
    local n = #wall
    for i = 1, n do
        local A, B   = wall[i], wall[i % n + 1]
        local dx, dy = B.x - A.x, B.y - A.y
        local len    = math.sqrt(dx * dx + dy * dy)
        if cuts and cuts[i] and len > 1e-6 then
            dx, dy       = dx / len, dy / len
            local nx, ny = dy, -dx
            local ex, ey = (eaves[i].x + eaves[i % n + 1].x) / 2.0 - (A.x + B.x) / 2.0, (eaves[i].y + eaves[i % n + 1].y) / 2.0 - (A.y + B.y) / 2.0
            if ex * nx + ey * ny < 0 then nx, ny = -nx, -ny end
            local w0 = A.x * nx + A.y * ny
            for _, c in ipairs(cuts[i].list) do
                local a, b = c.p0.x * dx + c.p0.y * dy, c.p1.x * dx + c.p1.y * dy
                if a > b then a, b = b, a end
                if b - a < 1e-6 then goto next end
                local out = {}
                for _, f in ipairs(fs) do
                    local mid    = half(half(f.pts, dx, dy, a), -dx, -dy, -b)
                    local pieces = {half(f.pts, -dx, -dy, -a), half(f.pts, dx, dy, b), half(mid, -nx, -ny, -w0, {nx, ny})}
                    for _, q in ipairs(pieces) do
                        if #q >= 3 and area2(q) > 1e-6 then out[#out + 1] = {edge = f.edge, pts = q} end
                    end
                end
                fs = out
                ::next::
            end
        end
    end
    return fs
end

local function profileOf(m, fs, E, tn, co)
    if m.shape ~= "mansard" then return nil end
    local most = 0.0
    for _, f in ipairs(fs) do
        if E[f.edge].w > 0 then
            for _, q in ipairs(f.pts) do most = math.max(most, q[3]) end
        end
    end
    local a  = math.rad(mansard.pitch)
    local ts = math.tan(a)
    local tb = math.min(mansard.height / ts, most * mansard.share)
    return {tb = tb, ts = ts, cs = math.cos(a), hb = tb * ts, tn = tn, co = co}
end

local function zOf(pf, t, tn)
    if not pf then return t * tn end
    if t <= pf.tb then return t * pf.ts end
    return pf.hb + (t - pf.tb) * pf.tn
end

local function slopeOf(pf, t, co)
    if not pf then return t / co end
    if t <= pf.tb then return t / pf.cs end
    return pf.tb / pf.cs + (t - pf.tb) / pf.co
end

local function shapeOf(m, wall, gables, top, cuts, noOver, sides, over, tn, co)
    local n                      = #wall
    local sloped                 = m.shape ~= "mansard" and m.shape ~= "flat"
    local r                      = sloped and sides and m.ridge or 0.0
    local k                      = (1.0 + r) / (1.0 - r)
    local ga                     = sloped and sides and m.gable or nil
    local real, slow, most, even = {}, {}, 0.0, true
    for i = 1, n do
        local side = sides and sides[i]
        local flat = gables and gables[i]
        local ends = side == "start" or side == "end" or (flat and side ~= "left" and side ~= "right")
        real[i]    = (noOver and noOver[i]) and 0.0 or (ends and ga) or over
        slow[i]    = (r ~= 0.0 and side == "left") and k or 1.0
        if not flat and not (noOver and noOver[i]) then most, even = math.max(most, real[i] * slow[i]), false end
    end
    if even then most = over end
    even = true
    for i = 1, n do
        if not (gables and gables[i]) and not (noOver and noOver[i]) and math.abs(real[i] * slow[i] - most) > 1e-9 then even = false end
    end
    local eaves = eavePoly(wall, over, cuts, noOver, real)
    if even then
        local fs, E = Hip.faces(eaves, gables)
        fs          = clipFaces(fs, wall, eaves, cuts)
        local pf    = profileOf(m, fs, E, tn, co)
        return fs, E, eaves, pf, top - zOf(pf, most, tn), nil
    end
    local off, speed, low = {}, {}, {}
    for i = 1, n do
        local flat = gables and gables[i]
        off[i]     = (flat or (noOver and noOver[i])) and real[i] or most / slow[i]
        speed[i]   = 1.0 / slow[i]
        low[i]     = top - real[i] * slow[i] * tn
    end
    local fs, E = Hip.faces(eavePoly(wall, over, cuts, nil, off), gables, speed)
    for _, f in ipairs(fs) do
        for _, j in ipairs({f.edge, (f.edge - 2) % n + 1, f.edge % n + 1}) do
            local e = E[j]
            if #f.pts >= 3 and off[j] - real[j] > 1e-9 then
                local c = eaves[j].x * e.nx + eaves[j].y * e.ny
                f.pts   = half(f.pts, e.nx, e.ny, c)
                f.rim   = f.rim or {}
                f.rim[#f.rim + 1] = {e.nx, e.ny, c}
            end
        end
    end
    local kept = {}
    for _, f in ipairs(fs) do
        if #f.pts >= 3 and area2(f.pts) > 1e-6 then kept[#kept + 1] = f end
    end
    for i = 1, n do E[i].back = off[i] - real[i] end
    return clipFaces(kept, wall, eaves, cuts), E, eaves, nil, top - most * tn, low
end

local function rimOf(rim, q, p)
    for _, r in ipairs(rim) do
        if math.abs(q[1] * r[1] + q[2] * r[2] - r[3]) < 1e-6 and math.abs(p[1] * r[1] + p[2] * r[2] - r[3]) < 1e-6 then return vec3(-r[1], -r[2], 0) end
    end
    return nil
end

local function ridges(fs, E)
    local met, out = {}, {}
    local function key(q) return string.format("%.3f,%.3f", q[1], q[2]) end
    for _, f in ipairs(fs) do
        if E[f.edge].w > 0 then
            for i, q in ipairs(f.pts) do
                local p    = f.pts[i % #f.pts + 1]
                local a, b = key(q), key(p)
                local g    = met[b .. ";" .. a]
                if g and g.edge ~= f.edge and a ~= b then
                    local e, o   = E[f.edge], E[g.edge]
                    local dx, dy = p[1] - q[1], p[2] - q[2]
                    local l      = math.sqrt(dx * dx + dy * dy)
                    local cx, cy = 0.0, 0.0
                    for _, c in ipairs(f.pts) do cx, cy = cx + c[1] / #f.pts, cy + c[2] / #f.pts end
                    local mx, my = (q[1] + p[1]) / 2.0, (q[2] + p[2]) / 2.0
                    local side   = ((cx - mx) * -dy + (cy - my) * dx >= 0) and 0.01 or -0.01
                    local x, y   = mx - dy / l * side, my + dx / l * side
                    local mine   = ((x - e.px) * e.nx + (y - e.py) * e.ny) / e.w
                    local other  = ((x - o.px) * o.nx + (y - o.py) * o.ny) / o.w
                    if mine < other then out[#out + 1] = (q[3] <= p[3]) and {q, p} or {p, q} end
                end
                met[a .. ";" .. b] = f
            end
        end
    end
    return out
end

local function clipT(pts, tb, keepLow)
    local out = {}
    local n   = #pts
    for i = 1, n do
        local a, b = pts[i], pts[i % n + 1]
        local ina  = keepLow and a[3] <= tb or (not keepLow and a[3] >= tb)
        local inb  = keepLow and b[3] <= tb or (not keepLow and b[3] >= tb)
        if ina then out[#out + 1] = a end
        if ina ~= inb then
            local u       = (tb - a[3]) / (b[3] - a[3])
            out[#out + 1] = {a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, tb, (a[4] and a[4] == b[4]) and a[4] or nil}
        end
    end
    return #out >= 3 and out or nil
end

local function piecesOf(fs, E, pf)
    local out = {}
    for _, f in ipairs(fs) do
        if E[f.edge].w > 0 then
            if pf then
                for _, low in ipairs({true, false}) do
                    local pts = clipT(f.pts, pf.tb, low)
                    if pts then out[#out + 1] = {edge = f.edge, pts = pts} end
                end
            else
                out[#out + 1] = f
            end
        end
    end
    return out
end

local function aligned(pts, gables)
    local n, out = #pts, {}
    for i = 1, n do out[i] = gables and gables[i] or nil end
    for i = 1, n do
        local d = C.flat(pts[i % n + 1] - pts[i])
        local l = d:length()
        for _, j in ipairs({(i - 2) % n + 1, i % n + 1}) do
            local f = C.flat(pts[j % n + 1] - pts[j])
            local k = f:length()
            if not out[i] ~= not (gables and gables[j]) and k > l and l > 1e-9 and d:dot(f) / (l * k) > inLine then out[i] = gables[j] or nil end
        end
    end
    return out
end

local function insideOf(wall, p, d, len)
    local at, out = {0.0, len}, {}
    for i = 1, #wall do
        local a, b = wall[i], wall[i % #wall + 1]
        local sa   = (a.x - p.x) * -d.y + (a.y - p.y) * d.x
        local sb   = (b.x - p.x) * -d.y + (b.y - p.y) * d.x
        if (sa > 0) ~= (sb > 0) then
            local q = a + (b - a) * (sa / (sa - sb))
            local u = (q.x - p.x) * d.x + (q.y - p.y) * d.y
            if u > eps and u < len - eps then at[#at + 1] = u end
        end
    end
    table.sort(at)
    for i = 1, #at - 1 do
        if at[i + 1] - at[i] > eps and C.inPoly(wall, p + d * ((at[i] + at[i + 1]) / 2.0)) then out[#out + 1] = {at[i], at[i + 1]} end
    end
    return out
end

local function steps(roofs, wall, thick, put)
    local met = {}
    local function shared(p, q, a, b, ka, kb)
        local x, y = q.x - p.x, q.y - p.y
        local len  = math.sqrt(x * x + y * y)
        if len < eps then return end
        local d = {x = x / len, y = y / len}
        if math.abs((a.x - p.x) * -d.y + (a.y - p.y) * d.x) > stepTol or math.abs((b.x - p.x) * -d.y + (b.y - p.y) * d.x) > stepTol then return end
        local ua, ub = (a.x - p.x) * d.x + (a.y - p.y) * d.y, (b.x - p.x) * d.x + (b.y - p.y) * d.y
        local u0, u1 = math.max(0.0, ub), math.min(len, ua)
        if u1 - u0 < stepTol then return end
        met[ka] = met[ka] or {}
        met[kb] = met[kb] or {}
        table.insert(met[ka], {u0, u1})
        table.insert(met[kb], {ua - u1, ua - u0})
        local function gap(u) return p.z + (q.z - p.z) * u / len - (a.z + (b.z - a.z) * (u - ua) / (ub - ua)) end
        local g0, g1 = gap(u0), gap(u1)
        local parts  = {{u0, u1}}
        if g0 * g1 < 0 then
            local um = u0 + (u1 - u0) * g0 / (g0 - g1)
            parts    = {{u0, um}, {um, u1}}
        end
        for _, w in ipairs(parts) do
            local h0, h1 = gap(w[1]), gap(w[2])
            if math.max(math.abs(h0), math.abs(h1)) > stepMin then
                local out = (h0 + h1 > 0) and 1.0 or -1.0
                local function at(u)
                    local z = p.z + (q.z - p.z) * u / len
                    return vec3(p.x + d.x * u, p.y + d.y * u, 0), math.max(z, z - gap(u)), math.min(z, z - gap(u))
                end
                put(at, w[1], w[2], vec3(d.y * out, -d.x * out, 0), insideOf(wall, p, vec3(d.x, d.y, 0), len))
            end
        end
    end
    local box = {}
    for i, A in ipairs(roofs) do
        local b = {math.huge, math.huge, -math.huge, -math.huge}
        for _, p in ipairs(A) do b[1], b[2], b[3], b[4] = math.min(b[1], p.x), math.min(b[2], p.y), math.max(b[3], p.x), math.max(b[4], p.y) end
        box[i] = b
    end
    for i = 1, #roofs do
        for j = i + 1, #roofs do
            local A, B = roofs[i], roofs[j]
            local a, b = box[i], box[j]
            local near = a[1] <= b[3] + stepTol and b[1] <= a[3] + stepTol and a[2] <= b[4] + stepTol and b[2] <= a[4] + stepTol
            for k = 1, near and #A or 0 do
                for l = 1, #B do shared(A[k], A[k % #A + 1], B[l], B[l % #B + 1], i * 1000 + k, j * 1000 + l) end
            end
        end
    end
    for i, A in ipairs(roofs) do
        for k = 1, #A do
            local p, q = A[k], A[k % #A + 1]
            local d    = C.flat(q - p)
            local len  = d:length()
            local list = met[i * 1000 + k]
            if A.side[k] and not list then
                A.side[k]()
            elseif A.side[k] and len > stepTol then
                d = d * (1.0 / len)
                table.sort(list, function(a, b) return a[1] < b[1] end)
                local from = 0.0
                local function at(u)
                    local z = p.z + (q.z - p.z) * u / len
                    return vec3(p.x + d.x * u, p.y + d.y * u, 0), z, z - thick
                end
                for _, w in ipairs(list) do
                    if w[1] - from > stepTol then put(at, from, w[1], vec3(d.y, -d.x, 0)) end
                    from = math.max(from, w[2])
                end
                if len - from > stepTol then put(at, from, len, vec3(d.y, -d.x, 0)) end
            end
        end
    end
end

local function outline(m, wall, gables, top, ctx, cuts, noOver, sides)
    gables     = aligned(wall, gables)
    local over = Window.modValue(m, "over")
    if m.shape == "mansard" then over = math.min(over, mansard.over) end
    local thick                        = Window.modValue(m, "thick")
    local pitch                        = math.rad(Window.modValue(m, "pitch"))
    local tn, co                       = math.tan(pitch), math.cos(pitch)
    local slab                         = vec3(0, 0, thick)
    local sm, su, sv                   = ctx.roofSm()
    local tex                          = Window.modValue(m, "tex")
    su, sv                             = su * tex, sv * tex
    local fs, E, eaves, pf, base, ends = shapeOf(m, wall, gables, top, cuts, noOver, sides, over, tn, co)
    local function uv(a, b) if m.turn then return {b, a} end return {a, b} end
    local function lower(u) if m.turn then return {u[1] - thick / sv, u[2]} end return {u[1], u[2] - thick / sv} end
    local roofs = {}
    for _, f in ipairs(piecesOf(fs, E, pf)) do
        local e = E[f.edge]
        do
            local vs, low, us = {}, {}, {}
            for i, q in ipairs(f.pts) do
                vs[i]  = vec3(q[1], q[2], base + zOf(pf, q[3], tn))
                low[i] = vs[i] - slab
                us[i]  = uv(((q[1] - e.px) * e.dx + (q[2] - e.py) * e.dy) / su + 0.5, slopeOf(pf, ends and (q[3] * e.w - e.back) or q[3], co) / sv + 0.5)
            end
            ctx.emit(sm, vs, us, up)
            ctx.emit(sm, low, us, down)
            roofs[#roofs + 1] = vs
            vs.side           = {}
            for i, q in ipairs(f.pts) do
                local j        = i % #f.pts + 1
                local p        = f.pts[j]
                local n, along = nil, nil
                if q[3] < eps and p[3] < eps then
                    n = vec3(-e.nx, -e.ny, 0)
                elseif q[4] and q[4] == p[4] then
                    n = vec3(q[4][1], q[4][2], 0)
                elseif f.rim and rimOf(f.rim, q, p) then
                    n = rimOf(f.rim, q, p)
                else
                    for g in pairs(gables or {}) do
                        local ge = E[g]
                        if math.abs((q[1] - ge.px) * ge.nx + (q[2] - ge.py) * ge.ny) < edgeTol and math.abs((p[1] - ge.px) * ge.nx + (p[2] - ge.py) * ge.ny) < edgeTol then
                            along = vec3(-ge.nx, -ge.ny, 0)
                        end
                    end
                end
                local function side(dir) ctx.emit(sm, {vs[i], vs[j], low[j], low[i]}, {us[i], us[j], lower(us[j]), lower(us[i])}, dir) end
                if n then side(n) else vs.side[i] = along and function() side(along) end end
            end
        end
    end
    if m.cap and m.shape ~= "mansard" and tn > 0.0 then
        local capW, capH = Window.modValue(m, "capW"), Window.modValue(m, "capH")
        local function capUv(a, b) return uv(a / su + 0.5, b / co / sv + 0.5) end
        for _, line in ipairs(ridges(fs, E)) do
            local a, b = line[1], line[2]
            cap(ctx, sm, {vec3(a[1], a[2], base + a[3] * tn), vec3(b[1], b[2], base + b[3] * tn)}, tn, capUv, capW, capH)
        end
    end
    steps(roofs, wall, thick, function(at, u0, u1, n, inner)
        local function strip(mat, w0, w1, pick, tex, dir)
            if w1 - w0 <= eps then return end
            local p, hp, lp = at(w0)
            local q, hq, lq = at(w1)
            local p0, p1    = pick(hp, lp)
            local q0, q1    = pick(hq, lq)
            if p1 - p0 <= eps and q1 - q0 <= eps then return end
            ctx.emit(mat, {vec3(p.x, p.y, p0), vec3(q.x, q.y, q0), vec3(q.x, q.y, q1), vec3(p.x, p.y, p1)}, {tex(w0, p0), tex(w1, q0), tex(w1, q1), tex(w0, p1)}, dir)
        end
        local function onRoof(u, z) return {u / su, z / sv} end
        local function onWall(u, z) return {ctx.curbU(u), ctx.curbFaceV(top - z)} end
        strip(sm, u0, u1, function(h, l) return math.max(l, h - thick), h end, onRoof, n)
        local from = u0
        for _, w in ipairs(inner or {}) do
            local w0, w1 = math.max(u0, w[1]), math.min(u1, w[2])
            if w1 > w0 then
                strip(ctx.wallSm("right"), w0, w1, function(h, l) return l, math.max(l, h - thick) end, onWall, n)
                strip(sm, from, w0, function(_, l) return l - thick, l end, onRoof, n * -1.0)
                from = w1
            end
        end
        if inner then strip(sm, from, u1, function(_, l) return l - thick, l end, onRoof, n * -1.0) end
    end)
    if ctx.gutterOn then
        local gsm, gsu = ctx.gutterSm()
        local n        = #eaves
        local function out(i)
            local d = C.horiz(eaves[i % n + 1] - eaves[i])
            return vec3(d.y, -d.x, 0)
        end
        local run, cur = nil, nil
        local function close()
            if run and #run >= 2 then trough(ctx, gsm, run, gsu) end
            run, cur = nil, nil
        end
        for i = 1, n do
            local key = not (gables and gables[i]) and ctx.gutterOn(i) or nil
            if key ~= cur then close() end
            if key then
                local a, b  = eaves[i], eaves[i % n + 1]
                local parts = {{0.0, 1.0}}
                if cuts and cuts[i] then
                    parts        = {}
                    local from   = 0.0
                    local ex, ey = b.x - a.x, b.y - a.y
                    local l2     = math.max(1e-12, ex * ex + ey * ey)
                    local function on(q) return math.max(0.0, math.min(1.0, ((q.x - a.x) * ex + (q.y - a.y) * ey) / l2)) end
                    for _, c in ipairs(cuts[i].list) do
                        local c0, c1 = on(c.p0), on(c.p1)
                        if c0 > from then parts[#parts + 1] = {from, c0} end
                        from = c1
                    end
                    if from < 1.0 then parts[#parts + 1] = {from, 1.0} end
                end
                for k, part in ipairs(parts) do
                    if k > 1 or part[1] > 0.0 then close() end
                    local z = ends and ends[i] or base
                    local p = vec3(a.x + (b.x - a.x) * part[1], a.y + (b.y - a.y) * part[1], z) - slab
                    if not run then
                        run, cur = {{p = p, o = out(i)}}, key
                    else
                        run[#run].o = (run[#run].o + out(i)):normalized()
                    end
                    run[#run + 1] = {p = vec3(a.x + (b.x - a.x) * part[2], a.y + (b.y - a.y) * part[2], z) - slab, o = out(i)}
                end
                if parts[#parts] and parts[#parts][2] < 1.0 then close() end
            end
        end
        close()
    end
    local function v(z) return ctx.curbFaceV(top - (ctx.lift or 0.0) - z) end
    for g = 1, #wall do
        local a, b = wall[g], wall[g % #wall + 1]
        local len  = C.flat(b - a):length()
        local d    = C.horiz(b - a)
        local out  = vec3(d.y, -d.x, 0)
        local wsm  = ctx.wallSm("right")
        local s0   = ctx.edgeS(g)
        for _, vs in ipairs(roofs) do
            local u0, z0, u1, z1 = crossing(vs, a, d, len)
            if u0 and (z0 - thick > top + eps or z1 - thick > top + eps) then
                local pa, pb = a + d * u0, a + d * u1
                local ta, tb = math.max(top, z0 - thick), math.max(top, z1 - thick)
                ctx.emit(wsm, {vec3(pa.x, pa.y, top), vec3(pb.x, pb.y, top), vec3(pb.x, pb.y, tb), vec3(pa.x, pa.y, ta)},
                         {{ctx.curbU(s0 + u0), v(top)}, {ctx.curbU(s0 + u1), v(top)}, {ctx.curbU(s0 + u1), v(tb)}, {ctx.curbU(s0 + u0), v(ta)}}, out)
            end
        end
    end
end

local function outlineUnder(m, wall, gables, top, cuts, noOver, sides)
    gables     = aligned(wall, gables)
    local over = Window.modValue(m, "over")
    if m.shape == "mansard" then over = math.min(over, mansard.over) end
    local thick              = Window.modValue(m, "thick")
    local tn                 = math.tan(math.rad(Window.modValue(m, "pitch")))
    local fs, E, _, pf, base = shapeOf(m, wall, gables, top, cuts, noOver, sides, over, tn, 1.0)
    local polys              = {}
    for _, f in ipairs(fs) do
        local e = E[f.edge]
        if e.w > 0 then
            local poly = {}
            for i, q in ipairs(f.pts) do poly[i] = vec3(q[1], q[2], 0) end
            polys[#polys + 1] = {poly = poly, e = e}
        end
    end
    return function(q)
        local best = nil
        for _, f in ipairs(polys) do
            if C.inPoly(f.poly, q) then
                local z = base + zOf(pf, ((q.x - f.e.px) * f.e.nx + (q.y - f.e.py) * f.e.ny) / f.e.w, tn) - thick
                best    = best and math.max(best, z) or z
            end
        end
        return best
    end
end

-- =============================================================================
-- SLICES
-- =============================================================================

local function toWorld(fr, x, y, z)
    return vec3(fr.o.x + fr.u.x * x - fr.u.y * y, fr.o.y + fr.u.y * x + fr.u.x * y, z or 0.0)
end

local function toLocal(fr, p)
    local dx, dy = p.x - fr.o.x, p.y - fr.o.y
    return dx * fr.u.x + dy * fr.u.y, -dx * fr.u.y + dy * fr.u.x
end

local function ptsOf(piece)
    local out = {}
    for i, v in ipairs(piece) do out[i] = v.p end
    return out
end

local function chord(piece, a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    local L      = math.sqrt(dx * dx + dy * dy)
    if L < 1e-6 then return nil end
    dx, dy       = dx / L, dy / L
    local n, pts = #piece, ptsOf(piece)
    local cand   = {}
    local function side(q) return dx * (q.y - a.y) - dy * (q.x - a.x) end
    local function along(q) return (q.x - a.x) * dx + (q.y - a.y) * dy end
    for i = 1, n do
        local p, q   = piece[i].p, piece[i % n + 1].p
        local sp, sq = side(p), side(q)
        if math.abs(sp) < 1e-7 then
            cand[#cand + 1] = {t = along(p), e = i, p = p}
        elseif math.abs(sq) >= 1e-7 and (sp > 0) ~= (sq > 0) then
            local f = sp / (sp - sq)
            local x = vec3(p.x + (q.x - p.x) * f, p.y + (q.y - p.y) * f, p.z)
            cand[#cand + 1] = {t = along(x), e = i, p = x}
        end
    end
    table.sort(cand, function(h, k) return h.t < k.t end)
    local function inside(t)
        local q = vec3(a.x + dx * t, a.y + dy * t, 0)
        return C.inPoly(pts, q) and C.polyDist(pts, q) > 1e-4
    end
    local tm = L / 2.0
    for k = 1, #cand - 1 do
        local h0, h1 = cand[k], cand[k + 1]
        if h1.t - h0.t > 1e-3 and h0.t <= tm + 1e-6 and h1.t >= tm - 1e-6 and inside((h0.t + h1.t) / 2.0) then return h0, h1 end
    end
    return nil
end

local function tidy(piece)
    local out = {}
    for _, v in ipairs(piece) do
        local last = out[#out]
        if last and C.flat(v.p - last.p):length() < snapLen then last.src = v.src else out[#out + 1] = v end
    end
    while #out > 1 and C.flat(out[#out].p - out[1].p):length() < snapLen do
        out[1].p = out[#out].p
        out[#out] = nil
    end
    return out
end

local function splitBy(piece, h0, h1)
    local n = #piece
    local function walk(e0, e1, X0, X1)
        local out = {{p = X0, src = piece[e0].src}}
        local i   = e0 % n + 1
        while true do
            out[#out + 1] = {p = piece[i].p, src = piece[i].src}
            if i == e1 then break end
            i = i % n + 1
        end
        out[#out + 1] = {p = X1, src = false}
        return tidy(out)
    end
    return walk(h0.e, h1.e, h0.p, h1.p), walk(h1.e, h0.e, h1.p, h0.p)
end

local rectPush, rectJit = 0.05, 0.0007

local function side2(a, b, q)
    return (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x)
end

local function inConvex(R, q)
    for i = 1, #R do
        if side2(R[i], R[i % #R + 1], q) < 0 then return false end
    end
    return true
end

local function segCross(a, b, c, d)
    local rx, ry = b.x - a.x, b.y - a.y
    local sx, sy = d.x - c.x, d.y - c.y
    local den    = rx * sy - ry * sx
    if math.abs(den) < 1e-12 then return nil end
    local wx, wy = c.x - a.x, c.y - a.y
    local t      = (wx * sy - wy * sx) / den
    local u      = (wx * ry - wy * rx) / den
    if t > 1e-9 and t < 1 - 1e-9 and u > 1e-9 and u < 1 - 1e-9 then return t, u end
    return nil
end

local function rectBool(piece, R, keepIn)
    local n, m = #piece, #R
    local hits = {}
    local onA  = {}
    local onB  = {}
    for i = 1, n do onA[i] = {} end
    for j = 1, m do onB[j] = {} end
    for i = 1, n do
        local a, b = piece[i].p, piece[i % n + 1].p
        for j = 1, m do
            local t, u = segCross(a, b, R[j], R[j % m + 1])
            if t then
                local id = #hits + 1
                hits[id] = {p = vec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z)}
                table.insert(onA[i], {t = t, id = id})
                table.insert(onB[j], {t = u, id = id})
            end
        end
    end
    if #hits == 0 then
        local pts   = ptsOf(piece)
        local allIn = true
        for _, q in ipairs(pts) do allIn = allIn and inConvex(R, q) end
        if keepIn then return allIn and {piece} or {} end
        return allIn and {} or {piece}
    end
    local A, B, aPos, bPos = {}, {}, {}, {}
    for i = 1, n do
        A[#A + 1] = {p = piece[i].p, e = piece[i].src}
        table.sort(onA[i], function(x, y) return x.t < y.t end)
        for _, h in ipairs(onA[i]) do
            A[#A + 1]  = {p = hits[h.id].p, e = piece[i].src, ix = h.id}
            aPos[h.id] = #A
        end
    end
    for j = 1, m do
        B[#B + 1] = {p = R[j]}
        table.sort(onB[j], function(x, y) return x.t < y.t end)
        for _, h in ipairs(onB[j]) do
            B[#B + 1]  = {p = hits[h.id].p, ix = h.id}
            bPos[h.id] = #B
        end
    end
    local function goesIn(id)
        local k = aPos[id]
        local q = A[k % #A + 1].p
        return inConvex(R, (A[k].p + q) * 0.5)
    end
    local out, seen = {}, {}
    for id = 1, #hits do
        if not seen[id] and goesIn(id) == keepIn then
            local poly, cur, guard = {}, id, 0
            repeat
                seen[cur] = true
                local k   = aPos[cur]
                repeat
                    poly[#poly + 1] = {p = A[k].p, src = A[k].e}
                    k               = k % #A + 1
                until A[k].ix
                local j = bPos[A[k].ix]
                repeat
                    poly[#poly + 1] = {p = B[j].p, src = false}
                    j               = keepIn and (j % #B + 1) or ((j - 2) % #B + 1)
                until B[j].ix
                cur   = B[j].ix
                guard = guard + 1
            until cur == id or guard > 64
            poly = tidy(poly)
            if #poly >= 3 then out[#out + 1] = poly end
        end
    end
    return out
end

local function rectWorld(fr, rc, wall, z)
    local x0, y0, x1, y1 = math.min(rc[1], rc[3]), math.min(rc[2], rc[4]), math.max(rc[1], rc[3]), math.max(rc[2], rc[4])
    local function out(px, py) return not C.inPoly(wall, toWorld(fr, px, py, z)) end
    local function far(side)
        if side == 1 then return out((x0 + x1) / 2, y0 - 0.03) end
        if side == 2 then return out(x1 + 0.03, (y0 + y1) / 2) end
        if side == 3 then return out((x0 + x1) / 2, y1 + 0.03) end
        return out(x0 - 0.03, (y0 + y1) / 2)
    end
    local touch = false
    if far(1) then y0, touch = y0 - rectPush, true end
    if far(2) then x1, touch = x1 + rectPush, true end
    if far(3) then y1, touch = y1 + rectPush, true end
    if far(4) then x0, touch = x0 - rectPush, true end
    x0, y0, x1, y1 = x0 - rectJit, y0 - rectJit, x1 + rectJit, y1 + rectJit
    return {toWorld(fr, x0, y0, z), toWorld(fr, x1, y0, z), toWorld(fr, x1, y1, z), toWorld(fr, x0, y1, z)}, touch
end

local function slices(wall, cuts)
    local first = {}
    for i, p in ipairs(wall) do first[i] = {p = p, src = i} end
    local pieces, chords = {first}, {}
    for k, c in ipairs(cuts) do
        local mid = (c[1] + c[2]) * 0.5
        for j, pc in ipairs(pieces) do
            if C.inPoly(ptsOf(pc), mid) then
                local h0, h1 = chord(pc, c[1], c[2])
                if h0 then
                    local a, b = splitBy(pc, h0, h1)
                    if #a >= 3 and #b >= 3 then
                        pieces[j] = a
                        pieces[#pieces + 1] = b
                        chords[k] = {h0.p, h1.p}
                    end
                end
                break
            end
        end
    end
    return pieces, chords
end

local function roofed(pts, gables)
    local fs, flat = Hip.faces(pts, gables), {}
    for i, p in ipairs(pts) do flat[i] = {p.x, p.y} end
    local got = 0.0
    for _, f in ipairs(fs) do got = got + area2(f.pts) end
    return got >= area2(flat) * covered
end

local function gablesFor(pts, src, shape, high, turn, forced)
    local n, area = #pts, 0.0
    for i = 1, n do
        local p, q = pts[i], pts[i % n + 1]
        area       = area + p.x * q.y - q.x * p.y
    end
    local dirs, outs, noOver = {}, {}, {}
    for i = 1, n do
        local d = C.flat(pts[i % n + 1] - pts[i])
        dirs[i] = d
        if d:length() > 1e-9 then d = d:normalized() end
        outs[i]   = (area > 0) and vec3(d.y, -d.x, 0) or vec3(-d.y, d.x, 0)
        noOver[i] = not src[i] or nil
    end
    local function alongOf(free)
        local best, u = -1.0, vec3(1, 0, 0)
        for i = 1, n do
            if src[i] and not (free and forced[src[i]]) and dirs[i]:length() > best then best, u = dirs[i]:length(), dirs[i]:normalized() end
        end
        if turn then u = vec3(-u.y, u.x, 0) end
        return u
    end
    local function held()
        local gables = {}
        for i = 1, n do if not src[i] or forced[src[i]] then gables[i] = true end end
        return gables
    end
    local function split(u)
        local v      = vec3(-u.y, u.x, 0)
        local gables = held()
        local slope  = 0
        for i = 1, n do
            local side = outs[i]:dot(v) * ((high == "right") and 1.0 or -1.0)
            if not gables[i] then
                if (shape == "gable" and math.abs(outs[i]:dot(u)) > sideCos) or (shape == "shed" and side <= sideCos) then gables[i] = true else slope = slope + 1 end
            end
        end
        if slope == 0 then gables = held() end
        if shape == "shed" and not roofed(pts, gables) then
            for i = 1, n do
                if src[i] and not forced[src[i]] and outs[i]:dot(v) * ((high == "right") and 1.0 or -1.0) > 0.0 then gables[i] = nil end
            end
        end
        return gables
    end
    local first = split(alongOf(false))
    if roofed(pts, aligned(pts, first)) then return first, noOver end
    for _, gables in ipairs({split(alongOf(true)), held(), {}}) do
        if roofed(pts, aligned(pts, gables)) then return gables, noOver end
    end
    return first, noOver
end

local function slicePlan(m, wall, fr, forced)
    local r    = m.ring
    local z    = wall[1] and wall[1].z or 0.0
    local cuts = {}
    for _, c in ipairs(r.cuts) do cuts[#cuts + 1] = {toWorld(fr, c[1], c[2], z), toWorld(fr, c[3], c[4], z)} end
    local pieces, chords = slices(wall, cuts)
    for _, rc in ipairs(r.rects or {}) do
        local R    = rectWorld(fr, rc, wall, z)
        local next = {}
        for _, pc in ipairs(pieces) do
            for _, x in ipairs(rectBool(pc, R, true)) do next[#next + 1] = x end
            for _, x in ipairs(rectBool(pc, R, false)) do next[#next + 1] = x end
        end
        pieces = next
    end
    local out = {}
    for k, pc in ipairs(pieces) do
        local pts, src = {}, {}
        for i, v in ipairs(pc) do pts[i], src[i] = vec3(v.p.x, v.p.y, z), v.src end
        local own = nil
        for _, a in ipairs(r.at) do
            if not own and C.inPoly(pts, toWorld(fr, a.x, a.y)) then own = a end
        end
        local shape        = own and own.shape or m.shape or "gable"
        local high         = own and own.high or (not own and m.high) or nil
        local turn         = own and own.turn or (not own and r.turn) or nil
        local gables, noOv = gablesFor(pts, src, (shape == "flat") and "hip" or shape, high, turn, forced or {})
        out[k]             = {pts = pts, src = src, shape = shape, high = high, turn = turn, gables = gables, noOver = noOv, own = own}
    end
    return out, chords
end

local function flatOf(m, plain)
    return setmetatable({pitch = 0.0, over = plain and 0.0 or nil}, {__index = m})
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.build        = build
M.outline      = outline
M.outlineUnder = outlineUnder
M.under        = under
M.slicePlan    = slicePlan
M.flatOf       = flatOf
M.toWorld      = toWorld
M.toLocal      = toLocal
M.rectWorld    = rectWorld

return M
