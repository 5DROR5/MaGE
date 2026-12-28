-- =============================================================================
-- MaGE - the building plan tool: clicks and drags, the same in the plan and in the world
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C  = require("editor/mage/core/Common")
local R  = require("editor/mage/core/Roof")
local Bl = require("editor/mage/modules/Blocks")
local In = require("editor/mage/modules/Inside")
local Lk = require("editor/mage/modules/Links")
local Pl = require("editor/mage/modules/Plan")
local PS = require("editor/mage/modules/PlanSnap")

M.dragShare = 1.0
M.roofPull  = 0.4
M.byWall    = 2.0
M.shapeName = {flat = "flat roof", gable = "two slopes", hip = "four slopes", mansard = "mansard: steep below, low above", shed = "one slope, high on the left"}

local st = Pl.st

M.stairsAll = function() return st.all == true and not st.only end

-- =============================================================================
-- DRAWING
-- =============================================================================

local function out()
    return {cmds = {}, tip = nil, say = nil, wrote = false}
end

local function line(o, a, b, col, th) o.cmds[#o.cmds + 1] = {k = "line", a = C.flat(a), b = C.flat(b), col = col, th = th or 1} end
local function dot(o, p, col, r) o.cmds[#o.cmds + 1] = {k = "dot", p = C.flat(p), col = col, r = r or 4.5} end
local function square(o, p, col, r) o.cmds[#o.cmds + 1] = {k = "square", p = C.flat(p), col = col, r = r or 4} end
local function label(o, p, s, col) o.cmds[#o.cmds + 1] = {k = "label", p = C.flat(p), s = s, col = col} end
local function ring(o, p, col, r) o.cmds[#o.cmds + 1] = {k = "ring", p = C.flat(p), col = col, r = r or 5} end
local function badge(o, p, n, on, hot) o.cmds[#o.cmds + 1] = {k = "badge", p = C.flat(p), n = n, on = on, hot = hot} end
local function poly(o, pts, col, th)
    for i = 1, #pts do line(o, pts[i], pts[i % #pts + 1], col, th) end
end
local function path(o, pts, col, th)
    for i = 2, #pts do line(o, pts[i - 1], pts[i], col, th) end
end
local function arrow(o, a, b, col)
    line(o, a, b, col, 2)
    local d = C.flat(b - a)
    if d:length() < 1e-6 then return end
    d       = d:normalized() * math.min(0.4, d:length() * 0.3)
    local n = vec3(-d.y, d.x, 0) * 0.6
    line(o, b, b - d + n, col, 2)
    line(o, b, b - d - n, col, 2)
end

local function fmt(x)
    return string.format("%.2f", x)
end

local function mark(o, m, tol)
    if not m then return end
    for _, g in ipairs(m.guides or {}) do line(o, g[1], g[2], "guide", 1) end
    square(o, m.at, "guide", 5)
    local nm = (m.k == "ang") and string.format("%d°", C.roundTo(m.deg or 0, 1)) or PS.names[m.k]
    if nm then label(o, m.at + vec3(tol, -tol, 0), nm, "guide") end
end

-- =============================================================================
-- COMMON
-- =============================================================================

local function outline(o, v, col, th)
    for _, k in ipairs(v.f.outer.keys) do path(o, v.f.outer.walls[k].pts, col, th) end
end

local function innerFaces(o, v, col)
    if not v.f.inner then return end
    for _, k in ipairs(v.f.inner.keys) do path(o, v.f.inner.walls[k].pts, col, 1) end
end

local function partitions(o, v, sel, handles)
    if not v.f.inner then return end
    for i, r in pairs(v.f.parts) do
        local e   = v.f.list[i]
        local on  = (type(sel) == "table") and sel[e.gid] or sel == e.gid
        local col = on and "sel" or "inner"
        poly(o, In.box(r, v.f.inner.th), col, 2)
        local u = C.flat(r.b - r.a):normalized()
        for _, op in ipairs(e.ops or {}) do
            local a, b = C.flat(r.a) + u * (op.at - op.w / 2.0), C.flat(r.a) + u * (op.at + op.w / 2.0)
            line(o, a, b, (op.sill or 0) > 0.01 and "win" or "door", 4)
        end
        if handles then
            dot(o, r.a, "pt", 3.5)
            dot(o, r.b, "pt", 3.5)
            square(o, (r.a + r.b) * 0.5, "mid", 3.5)
        end
    end
end

local function stairsDraw(o, v, selSid, faint)
    for _, sp in ipairs(v.stairs) do
        local pl = sp.plan
        if pl then
            local col = faint and "faint" or ((selSid == sp.e.sid) and "sel" or (sp.e.out and "stairsOut" or "stairs"))
            for _, q in ipairs(pl.flights) do poly(o, q, col, 2) end
            for _, q in ipairs(pl.lands) do poly(o, q, col, 1) end
            if not faint then
                for _, s in ipairs(pl.steps) do line(o, s[1], s[2], col, 1) end
                if pl.first and pl.last then arrow(o, (pl.first[1] + pl.first[2]) * 0.5, (pl.last[1] + pl.last[2]) * 0.5, "white") end
                if not sp.e.out then poly(o, pl.box, "hole", 1) end
            end
        end
    end
end

M.badgeOff = 1.9

local function badges(o, v, ptr)
    local F = Pl.faces(v.fid)
    if not F then return nil end
    local c = vec3(0, 0, 0)
    for _, q in ipairs(v.pts) do c = c + C.flat(q) / #v.pts end
    local best, order = {}, {}
    for i = 1, #v.pts do
        local w = F.wall(i)
        if w then
            local len = Bl.ringLen(v.pts, v.ring, i)
            if not best[w] then order[#order + 1] = w end
            if not best[w] or len > best[w].len then
                local a, b = C.flat(v.pts[i]), C.flat(v.pts[i % #v.pts + 1])
                local m    = C.flat(Bl.ringAt(v.pts, v.ring, i, len / 2.0))
                local d    = (b - a):length() > 1e-6 and (b - a):normalized() or vec3(1, 0, 0)
                local n    = vec3(-d.y, d.x, 0)
                if (c - m):dot(n) > 0 then n = n * -1.0 end
                best[w] = {i = i, len = len, m = m, n = n}
            end
            if F.on[w] then
                local a = C.flat(v.pts[i])
                for t = 1, 8 do
                    local q = C.flat(Bl.ringAt(v.pts, v.ring, i, len * t / 8.0))
                    line(o, a, q, "sel", 4)
                    a = q
                end
            end
        end
    end
    local tol   = ptr.tol or 0.3
    local hover = nil
    for _, w in ipairs(order) do
        local b = best[w]
        b.p     = b.m + b.n * (tol * M.badgeOff)
        if ptr.p and not st.drag and (C.flat(ptr.p) - b.p):length() < tol * 1.3 then hover = {t = "face", i = b.i, w = w, p = b.p} end
    end
    for _, w in ipairs(order) do
        local b = best[w]
        badge(o, b.p, F.num[w] or 0, F.on[w] == true, hover ~= nil and hover.w == w)
    end
    if hover then hover.tip = F.tip[hover.w] end
    return hover
end

local function wallLineHit(v, p, tol)
    local F = Pl.faces(v.fid)
    if not (F and p) then return nil end
    local best, bd = nil, tol
    for i = 1, #v.pts do
        local len = Bl.ringLen(v.pts, v.ring, i)
        local a   = C.flat(v.pts[i])
        for t = 1, 8 do
            local q        = C.flat(Bl.ringAt(v.pts, v.ring, i, len * t / 8.0))
            local d, _, at = C.segNear(a, q, p)
            if d < bd and F.wall(i) then best, bd = {t = "face", i = i, w = F.wall(i), p = at}, d end
            a = q
        end
    end
    if best then best.tip = F.tip[best.w] end
    return best
end

-- =============================================================================
-- GESTURES
-- =============================================================================

local function gesture(ptr, hover, fns)
    if ptr.pressed and ptr.p then st.press = {p0 = ptr.p, hit = hover} end
    local pr = st.press
    if not pr then return false end
    if ptr.down and not ptr.p then return st.drag ~= nil end
    if ptr.down then
        if not st.drag and pr.hit and fns.drag and (not fns.canDrag or fns.canDrag(pr.hit)) and (ptr.p - pr.p0):length() > ptr.tol * M.dragShare then st.drag = pr.hit end
        if st.drag then
            fns.drag(st.drag, pr.p0, ptr.p, false)
            return true
        end
        return false
    end
    st.press = nil
    if st.drag then
        local d = st.drag
        st.drag = nil
        if ptr.p then fns.drag(d, pr.p0, ptr.p, true) end
        return true
    end
    if ptr.released and fns.click then fns.click(pr.hit, ptr.p, pr.p0) end
    return false
end

local function say(o, ok, why, good)
    if ok then
        o.say, o.wrote = good, true
    else
        o.say = why
    end
end

-- =============================================================================
-- WALLS
-- =============================================================================

local function wallsHit(v, p, tol)
    local f        = v.f
    local best, bd = nil, tol
    local function take(h, d)
        if d < bd then best, bd = h, d end
    end
    if f.inner then
        for i, r in pairs(f.parts) do
            local e = f.list[i]
            take({t = "end", gid = e.gid, at = "a", p = C.flat(r.a)}, (C.flat(r.a) - p):length())
            take({t = "end", gid = e.gid, at = "b", p = C.flat(r.b)}, (C.flat(r.b) - p):length())
            local u = C.flat(r.b - r.a):normalized()
            for k, op in ipairs(e.ops or {}) do
                local c = C.flat(r.a) + u * op.at
                take({t = "op", gid = e.gid, k = k, p = c}, (c - p):length())
            end
            local m = C.flat((r.a + r.b) * 0.5)
            take({t = "imid", gid = e.gid, p = m}, (m - p):length())
        end
    end
    for i, q in ipairs(v.pts) do take({t = "corner", i = i, p = C.flat(q)}, (C.flat(q) - p):length()) end
    for i = 1, #v.pts do
        local len = Bl.ringLen(v.pts, v.ring, i)
        local m   = C.flat(Bl.ringAt(v.pts, v.ring, i, len / 2.0))
        take({t = "mid", i = i, p = m, len = len}, (m - p):length())
    end
    local h = f.inner and Pl.anchorAt(v, p, tol)
    if h and (not best or (h.p - p):length() < bd) then
        local q, m = PS.along(v, h.p, vec3(-h.n.y, h.n.x, 0), tol)
        local h2   = m and Pl.anchorAt(v, q, tol)
        if h2 then return {t = "start", hit = h2, p = h2.p, m = m} end
        return {t = "start", hit = h, p = h.p}
    end
    return best
end

local function ringNear(v, p, tol, ends)
    p                = C.flat(p)
    local bi, bu, bd = nil, nil, tol
    for i = 1, #v.pts do
        local len = Bl.ringLen(v.pts, v.ring, i)
        local a   = C.flat(v.pts[i])
        for t = 1, 8 do
            local q     = C.flat(Bl.ringAt(v.pts, v.ring, i, len * t / 8.0))
            local d, at = C.segNear(a, q, p)
            if d < bd then bi, bu, bd = i, len * (t - 1 + math.max(0.0, math.min(1.0, at))) / 8.0, d end
            a = q
        end
    end
    if bi and not ends then
        local len = Bl.ringLen(v.pts, v.ring, bi)
        if bu < 0.2 or bu > len - 0.2 then return nil end
    end
    return bi, bu
end

local function wallTip(h)
    if not h then return nil end
    if h.t == "end" then return "end of the inner wall - drag it to a wall or into the room" end
    if h.t == "imid" then return "inner wall - click: choose it. drag: move the whole wall" end
    if h.t == "op" then return "a door or a window - drag it along the wall. click: choose it" end
    if h.t == "corner" then return "corner of the building - drag it. click: choose it, then Delete removes it" end
    if h.t == "mid" then return "wall of the building - click: choose it. drag: move it. double click: a new corner here" end
    if h.t == "start" then return "click: an inner wall starts here" end
    return nil
end

local function endCandidate(v, ptr, skip, pa, na)
    local h = Pl.anchorAt(v, ptr.p, ptr.tol, skip)
    if h then return h.p, h, C.flat(h.p - pa):length(), nil end
    if ptr.typed or ptr.shift then
        local pb, len, ang = Pl.freeEnd(pa, na, ptr.p, ptr.shift, ptr.typed)
        return pb, nil, len, ang
    end
    local pb, m = PS.at(v, ptr.p, ptr.tol, {from = pa, base = na, skip = function(x) return skip and x.gid == skip end, skipSeg = function(sg) return sg.outer end})
    local d     = C.flat(pb - pa)
    local ang   = math.atan2(d.y, d.x) - math.atan2(na.y, na.x)
    return pb, nil, d:length(), math.atan2(math.sin(ang), math.cos(ang)), m
end

local function drawingWall(o, v, ptr)
    local d = st.draw
    if ptr.esc then
        st.draw = nil
        return
    end
    if not ptr.p then return end
    local pb, hb, len, ang, m = endCandidate(v, ptr, d.a.g, d.pa, d.na)
    local ok, why             = Pl.wallOk(v, d.pa, pb, hb ~= nil)
    if m and m.k ~= "ang" then mark(o, m, ptr.tol) end
    if hb and hb.a.g and hb.a.g == d.a.g then ok, why = false, "a wall does not connect to itself" end
    line(o, d.pa, pb, ok and "add" or "bad", 5)
    dot(o, d.pa, "sel", 5)
    dot(o, pb, ok and "add" or "bad", 4.5)
    local txt = fmt(len) .. " m" .. (ang and string.format(", %d°", C.roundTo(math.deg(ang), 1)) or "")
    label(o, (d.pa + pb) * 0.5, txt, ok and "add" or "bad")
    o.tip = ok and (hb and "click: the wall ends on this wall" or "click: the wall ends here (a free end). a typed length and Enter: that long. Esc: cancel") or why
    if (ptr.released and not ptr.drag) or (ptr.enter and ptr.typed) then
        if not ok then
            o.say = why
            return
        end
        if hb then
            Pl.addWall(v.fid, d.a, hb.a, nil, nil, st.all)
        else
            Pl.addWall(v.fid, d.a, nil, len, ang, st.all)
        end
        st.draw = nil
        say(o, true, nil, st.all and #Lk.twins(v.fid) > 1 and "an inner wall on all the floors alike (one undo step)" or "an inner wall on this floor only (one undo step)")
    end
end

local function wallsDrag(o, v, ptr)
    return function(h, p0, p, done)
        local delta = C.flat(p - p0)
        local f     = v.f
        if h.t == "end" then
            local _, _, r = Lk.partOf(f, h.gid)
            if not r then return end
            local other = (h.at == "a") and r.b or r.a
            local hit   = Pl.anchorAt(v, p, ptr.tol, h.gid)
            local q, m  = C.flat(p), nil
            if hit then
                q = hit.p
            else
                q, m = PS.at(v, p, ptr.tol, {free = ptr.shift, from = C.flat(other), skip = function(x) return x.gid == h.gid end,
                                             skipSeg = function(sg) return sg.outer or sg.gid == h.gid end})
                mark(o, m, ptr.tol)
            end
            line(o, other, q, (hit or h.at == "b") and "add" or "bad", 5)
            label(o, (other + q) * 0.5, fmt(C.flat(q - other):length()) .. " m", "add")
            if done then say(o, Pl.moveEnd(v.fid, h.gid, h.at, hit, q), "the start of an inner wall stays on a wall", "the end moved (one undo step)") end
        elseif h.t == "imid" then
            local _, _, r = Lk.partOf(f, h.gid)
            if not r then return end
            if not ptr.shift then
                local opt    = {skip = function(x) return x.gid == h.gid end, skipSeg = function(sg) return sg.outer or sg.gid == h.gid end}
                local qa, ma = PS.at(v, C.flat(r.a) + delta, ptr.tol, opt)
                local qb, mb = PS.at(v, C.flat(r.b) + delta, ptr.tol, opt)
                if ma then
                    delta = qa - C.flat(r.a)
                    mark(o, ma, ptr.tol)
                elseif mb then
                    delta = qb - C.flat(r.b)
                    mark(o, mb, ptr.tol)
                else
                    delta = qa - C.flat(r.a)
                end
            end
            line(o, r.a + delta, r.b + delta, "add", 5)
            if done then say(o, Pl.moveWall(v.fid, h.gid, delta), nil, "the inner wall moved (one undo step)") end
        elseif h.t == "op" then
            local e, _, r = Lk.partOf(f, h.gid)
            local op      = e and e.ops[h.k]
            if not (op and r) then return end
            local u       = C.flat(r.b - r.a):normalized()
            local at      = C.roundTo(C.flat(p - r.a):dot(u) / In.step, 1) * In.step
            local ok, why = Lk.opFits(r, e.ops, at, op.w, h.k)
            line(o, C.flat(r.a) + u * (at - op.w / 2.0), C.flat(r.a) + u * (at + op.w / 2.0), ok and "add" or "bad", 6)
            o.tip = ok and (fmt(at) .. " m") or why
            if done then say(o, ok and Pl.moveOp(v.fid, h.gid, h.k, at), why, "the opening moved (one undo step)") end
        elseif h.t == "corner" then
            local n    = #v.pts
            local q, m = PS.at(v, p, ptr.tol, {free = ptr.shift, lines = false, skip = function(x)
                return x.inner or (x.i ~= nil and (x.i == h.i or (x.k == "mid" and (x.i == (h.i - 2) % n + 1))))
            end})
            mark(o, m, ptr.tol)
            local from = C.flat(v.pts[h.i])
            if ptr.typed and C.flat(p - from):length() > 1e-6 then q = from + C.flat(p - from):normalized() * ptr.typed end
            local np = {}
            for k, x in ipairs(v.pts) do np[k] = (k == h.i) and q or x end
            poly(o, np, "add", 2)
            label(o, q, fmt(C.flat(q - from):length()) .. " m", "add")
            if done then
                local ok, why = Pl.moveCorner(v.fid, h.i, q, st.all)
                say(o, ok, why, "the corner moved (one undo step)")
            end
        elseif h.t == "mid" then
            local a, b = v.pts[h.i], v.pts[h.i % #v.pts + 1]
            local e    = C.flat(b - a):normalized()
            local nrm  = vec3(e.y, -e.x, 0)
            local dd   = delta:dot(nrm)
            if not ptr.shift then
                dd                 = C.roundTo(dd / In.step, 1) * In.step
                local j2, best, bd = h.i % #v.pts + 1, nil, ptr.tol
                for j, q in ipairs(v.pts) do
                    local dj = C.flat(q - a):dot(nrm)
                    if j ~= h.i and j ~= j2 and math.abs(dj - dd) < bd and math.abs(dj) > 1e-3 then best, bd = j, math.abs(dj - dd) end
                end
                if best then
                    dd = C.flat(v.pts[best] - a):dot(nrm)
                    mark(o, {k = "line", at = C.flat(a) + nrm * dd, guides = {{C.flat(v.pts[best]), C.flat(a) + nrm * dd}}}, ptr.tol)
                end
            end
            if ptr.typed then dd = ((dd < 0) and -1.0 or 1.0) * ptr.typed end
            line(o, a + nrm * dd, b + nrm * dd, "add", 3)
            label(o, (a + b) * 0.5 + nrm * dd, fmt(dd) .. " m", "add")
            if done and math.abs(dd) > 1e-3 then
                local ok, why = Pl.pushWall(v.fid, h.i, dd, st.all)
                say(o, ok, why, "the wall moved (one undo step)")
            end
        end
    end
end

local function wallsClick(o, v)
    return function(h)
        if st.draw then return end
        if not h then
            st.sel = nil
            return
        end
        if h.t == "start" then
            st.draw = {fid = v.fid, a = h.hit.a, pa = h.hit.p, na = h.hit.n}
            st.sel  = nil
        elseif h.t == "end" or h.t == "imid" then
            local s = st.sel
            if st.multi and s and s.t == "wall" then
                s.gids        = s.gids or {[s.gid] = true}
                s.gids[h.gid] = (not s.gids[h.gid]) or nil
                local any     = next(s.gids)
                if not any then st.sel = nil elseif not s.gids[s.gid] then s.gid = any end
            else
                st.sel = {t = "wall", gid = h.gid, gids = {[h.gid] = true}}
            end
        elseif h.t == "op" then
            st.sel = {t = "op", gid = h.gid, k = h.k}
        elseif h.t == "corner" then
            st.sel = {t = "corner", i = h.i}
        elseif h.t == "mid" or h.t == "face" then
            st.sel = {t = "face", i = h.i}
            Pl.onFace(v.fid, h.i)
        end
    end
end

local function wallsKeys(o, v, ptr)
    local s = st.sel
    if not s then return end
    if ptr.esc then
        st.sel = nil
        return
    end
    if ptr.del then
        if s.t == "wall" then
            M.dropWalls(v.fid, s)
            say(o, true, nil, "the inner wall is gone (ctrl+z brings it back)")
        elseif s.t == "op" then
            Pl.dropOp(v.fid, s.gid, s.k)
            say(o, true, nil, "the opening is gone (ctrl+z brings it back)")
        elseif s.t == "corner" then
            local ok, why = Pl.dropCorner(v.fid, s.i, st.all)
            say(o, ok, why, "the corner was deleted (one undo step)")
        end
        st.sel = nil
    elseif ptr.enter and ptr.typed and s.t == "wall" then
        local ok, why = Pl.setLen(v.fid, s.gid, ptr.typed)
        say(o, ok, why, "the wall has the typed length (one undo step)")
    end
end

local function walls(o, v, ptr)
    outline(o, v, "outer", 3)
    innerFaces(o, v, "faint")
    stairsDraw(o, v, nil, true)
    partitions(o, v, st.sel and (st.sel.gids or st.sel.gid), true)
    local face = badges(o, v, ptr)
    for _, q in ipairs(v.pts) do ring(o, q, "pt", 5) end
    for i = 1, #v.pts do
        local len = Bl.ringLen(v.pts, v.ring, i)
        square(o, Bl.ringAt(v.pts, v.ring, i, len / 2.0), "mid", 4)
    end
    local s = st.sel
    if s and s.t == "corner" and v.pts[s.i] then ring(o, v.pts[s.i], "sel", 7) end
    if s and s.t == "wall" and v.f.inner and not st.drag then
        local _, _, r = Lk.partOf(v.f, s.gid)
        if r then label(o, (r.a + r.b) * 0.5, fmt(C.flat(r.b - r.a):length()) .. " m", "sel") end
    end
    if s and s.t == "face" and v.pts[s.i] and not st.drag then
        local len = Bl.ringLen(v.pts, v.ring, s.i)
        label(o, Bl.ringAt(v.pts, v.ring, s.i, len / 2.0), fmt(len) .. " m", "sel")
    end
    if st.draw and st.draw.fid == v.fid and ptr.double and ptr.p then
        local i, u = ringNear(v, ptr.p, (ptr.tol or 0.3) + 0.6)
        if i and C.flat(ptr.p - st.draw.pa):length() < (ptr.tol or 0.3) * 2.0 then
            st.draw, st.press = nil, nil
            local ok, why     = Pl.addCorner(v.fid, i, u, st.all)
            say(o, ok, why, "a new corner in the middle of the wall: drag it (one undo step)")
            return
        end
    end
    if st.draw then
        if st.draw.fid ~= v.fid then st.draw = nil else return drawingWall(o, v, ptr) end
    end
    wallsKeys(o, v, ptr)
    local hover = face or ((not st.drag and ptr.p) and wallsHit(v, ptr.p, ptr.tol)) or nil
    if ptr.double and hover and hover.t == "mid" then
        local ok, why = Pl.addCorner(v.fid, hover.i, hover.len / 2.0, st.all)
        say(o, ok, why, "a new corner in the middle of the wall: drag it (one undo step)")
        st.press = nil
        return
    end
    if ptr.double and not hover then
        o.showAll, st.press = true, nil
        return
    end
    local gone = hover and ({corner = true, ["end"] = true, imid = true, op = true})[hover.t]
    if gone then
        st.hot, o.tip2 = true, "right click: delete it"
        if ptr.right then
            local many = st.multi
            st.multi   = nil
            wallsClick(o, v)(hover)
            st.multi          = many
            st.rdel, st.press = true, nil
            return
        end
    end
    if hover and hover.t == "face" then
        o.tip = hover.tip
    elseif hover then
        if hover.gid and v.f.inner then
            local _, _, r = Lk.partOf(v.f, hover.gid)
            if r then poly(o, In.box(r, v.f.inner.th), "hover", 3) end
        end
        dot(o, hover.p, "hover", 6)
        if hover.m then mark(o, hover.m, ptr.tol) end
        o.tip = wallTip(hover)
        if hover.t == "start" and hover.hit.a.w then label(o, hover.p, fmt(hover.hit.a.t * v.f.inner.walls[hover.hit.a.w].len) .. " m", "pt") end
        if hover.t == "mid" then label(o, hover.p, fmt(hover.len) .. " m", "pt") end
    end
    gesture(ptr, hover, {drag = wallsDrag(o, v, ptr), click = wallsClick(o, v)})
end

-- =============================================================================
-- ROOF
-- =============================================================================

local function sliceRidge(sl)
    if sl.shape == "flat" or #sl.pts ~= 4 then return nil end
    local best, u = -1.0, vec3(1, 0, 0)
    for i = 1, #sl.pts do
        local d = C.flat(sl.pts[i % #sl.pts + 1] - sl.pts[i])
        if sl.src[i] and d:length() > best then best, u = d:length(), d:normalized() end
    end
    if sl.turn then u = vec3(-u.y, u.x, 0) end
    local c = vec3(0, 0, 0)
    for _, q in ipairs(sl.pts) do c = c + C.flat(q) / #sl.pts end
    local lo, hi   = math.huge, -math.huge
    local v        = vec3(-u.y, u.x, 0)
    local wlo, whi = math.huge, -math.huge
    for _, q in ipairs(sl.pts) do
        local d  = C.flat(q) - c
        lo, hi   = math.min(lo, d:dot(u)), math.max(hi, d:dot(u))
        wlo, whi = math.min(wlo, d:dot(v)), math.max(whi, d:dot(v))
    end
    local inset = (sl.shape == "hip" or sl.shape == "mansard") and math.min((whi - wlo) / 2.0, (hi - lo) / 2.0) or 0.0
    if sl.shape == "shed" then
        local side = (sl.high == "right") and whi or wlo
        return c + u * lo + v * side, c + u * hi + v * side
    end
    return c + u * (lo + inset), c + u * (hi - inset)
end

M.gableIn = 0.8

local function roofEdges(rf, rv)
    local out = {}
    if not rv then return out end
    local c = vec3(0, 0, 0)
    for _, q in ipairs(rv.pts) do c = c + C.flat(q) / #rv.pts end
    for i = 1, #rv.pts do
        local len = Bl.ringLen(rv.pts, rv.ring, i)
        local k   = Bl.ringWall(rv.pts, rv.ring, i)
        local a   = C.flat(rv.pts[i])
        local b   = C.flat(rv.pts[i % #rv.pts + 1])
        local m   = C.flat(Bl.ringAt(rv.pts, rv.ring, i, len / 2.0))
        local d   = (b - a):normalized()
        local n   = vec3(-d.y, d.x, 0)
        if (c - m):dot(n) < 0 then n = n * -1.0 end
        out[#out + 1] = {i = i, k = k, a = a, b = b, m = m + n * math.min(M.gableIn, len / 4.0), bent = Bl.ringBent(rv.pts, rv.ring, i), on = false}
    end
    for _, g in ipairs(rf.m.gables or {}) do
        for _, e in ipairs(out) do if e.k == g then e.on = true end end
    end
    return out
end

local function roofHit(rf, edges, p, tol)
    local best, bd = nil, tol
    for _, e in ipairs(edges) do
        local d = (C.flat(e.m) - p):length()
        if d < bd and not e.bent then best, bd = {t = "gable", e = e, p = C.flat(e.m)}, d end
    end
    if best then return best end
    for k, ch in pairs(rf.chords) do
        local d = C.segNear(ch[1], ch[2], p)
        if d < bd then best, bd = {t = "cut", k = k, p = p}, d end
    end
    if best then return best end
    local q, on = Pl.cutSnap(rf, p, tol)
    if on then return {t = "wall", p = q} end
    local sl, k = Pl.sliceAt(rf, p)
    if sl then return {t = "slice", sl = sl, k = k, p = p} end
    return nil
end

local function roofSnap(rf, p, tol, free, rv)
    if free then return C.flat(p) end
    local extra = {}
    for _, rc in ipairs(rf.m.ring and rf.m.ring.rects or {}) do
        for _, xy in ipairs({{rc[1], rc[2]}, {rc[3], rc[2]}, {rc[3], rc[4]}, {rc[1], rc[4]}}) do extra[#extra + 1] = {p = R.toWorld(rf.fr, xy[1], xy[2], 0), k = "roof"} end
    end
    if rv then
        local q, m = PS.at(rv, p, tol, {extra = extra, lines = false})
        if m then
            local q2, on = Pl.cutSnap(rf, q, math.max(tol * 0.5, M.roofPull))
            return on and q2 or q, m
        end
    end
    local q, on = Pl.cutSnap(rf, p, tol)
    if on then return q, {k = "wall", at = q} end
    local x, y = R.toLocal(rf.fr, p)
    return C.flat(R.toWorld(rf.fr, C.roundTo(x / In.step, 1) * In.step, C.roundTo(y / In.step, 1) * In.step, 0))
end

local function rectPoly(rf, a, b)
    local ax, ay = R.toLocal(rf.fr, a)
    local bx, by = R.toLocal(rf.fr, b)
    return {R.toWorld(rf.fr, ax, ay, 0), R.toWorld(rf.fr, bx, ay, 0), R.toWorld(rf.fr, bx, by, 0), R.toWorld(rf.fr, ax, by, 0)}
end

local function roof(o, v, ptr)
    local rf = Pl.roofOf(v.fid)
    if not rf then
        outline(o, v, "faint", 1)
        o.tip = "this floor has no roof"
        return
    end
    local rv      = Pl.view(rf.fid)
    local edges   = roofEdges(rf, rv)
    local chosen  = st.slice and st.slice.fid == rf.fid and Pl.sliceAt(rf, R.toWorld(rf.fr, st.slice.x, st.slice.y))
    local pr      = st.press
    local drawing = pr and not pr.hit and ptr.down and ptr.p and (ptr.p - pr.p0):length() > ptr.tol * M.dragShare
    local plan    = rf.plan
    local newAt   = nil
    if drawing then
        local a     = roofSnap(rf, pr.p0, ptr.tol, ptr.shift, rv)
        local b, mb = roofSnap(rf, ptr.p, ptr.tol, ptr.shift, rv)
        mark(o, mb, ptr.tol)
        local tp, why, _, rcN = Pl.rectTry(rf, a, b, nil, ptr.typed)
        if rcN then b = R.toWorld(rf.fr, rcN[3], rcN[4], 0) end
        local rp = rectPoly(rf, a, b)
        poly(o, rp, tp and "add" or "bad", 2)
        label(o, (rp[1] + rp[2]) * 0.5, fmt(C.flat(rp[2] - rp[1]):length()) .. " m", tp and "add" or "bad")
        label(o, (rp[2] + rp[3]) * 0.5, fmt(C.flat(rp[3] - rp[2]):length()) .. " m", tp and "add" or "bad")
        if tp then
            plan  = tp
            newAt = (a + b) * 0.5
        end
        o.tip = tp and "let go: the part inside gets its own shape" or why
    end
    for k, sl in ipairs(plan) do
        local isNew = newAt and C.inPoly(sl.pts, newAt)
        local col   = (isNew and "add") or ((sl == chosen) and "sel") or ((k % 2 == 0) and "roof2" or "roof")
        poly(o, sl.pts, col, (sl == chosen or isNew) and 3 or 2)
        local a, b = sliceRidge(sl)
        if a then line(o, a, b, "ridge", 2) end
        local c = vec3(0, 0, 0)
        for _, q in ipairs(sl.pts) do c = c + C.flat(q) / #sl.pts end
        label(o, c, M.shapeName[sl.shape or "gable"] or "two slopes", col)
    end
    for k, ch in pairs(rf.chords) do line(o, ch[1], ch[2], (st.sel and st.sel.t == "cut" and st.sel.k == k) and "sel" or "cut", 3) end
    for _, e in ipairs(edges) do
        if not e.bent then square(o, e.m, e.on and "gableOn" or "gableOff", 4.5) end
    end
    for _, q in ipairs(rv and rv.pts or {}) do ring(o, q, "pt", 4) end
    if ptr.esc then
        if st.sel then st.sel = nil else st.slice = nil end
        return
    end
    if ptr.del then
        if st.sel and st.sel.t == "cut" then
            Pl.dropCut(rf, st.sel.k)
            st.sel = nil
            say(o, true, nil, "cut removed")
        elseif chosen then
            local c = vec3(0, 0, 0)
            for _, q in ipairs(chosen.pts) do c = c + C.flat(q) / #chosen.pts end
            local k = Pl.rectOf(rf, c)
            if k then
                Pl.dropRect(rf, k)
                st.slice = nil
                if Pl.onSlice then Pl.onSlice(nil) end
                say(o, true, nil, "the part of the roof is gone (ctrl+z brings it back)")
            end
        end
        return
    end
    local cc = nil
    if chosen then
        cc = vec3(0, 0, 0)
        for _, q in ipairs(chosen.pts) do cc = cc + C.flat(q) / #chosen.pts end
    end
    local selK  = cc and Pl.rectOf(rf, cc)
    local sides = selK and Pl.rectSides(rf, selK) or {}
    if not st.drag then
        for _, h in ipairs(sides) do
            if h.sign > 0 then label(o, h.p, fmt(h.len) .. " m", "sel") end
        end
    end
    if not ptr.p then return end
    local hover = nil
    for _, h in ipairs(sides) do
        local hot = st.drag and st.drag.t == "side" and st.drag.h.k == h.k
        if not st.drag and not hover and not (pr and ptr.down) and C.flat(ptr.p - h.p):length() < ptr.tol then
            hover = {t = "side", h = h, k = selK, p = h.p}
            hot   = true
        end
        square(o, h.p, hot and "hover" or "white", hot and 5.5 or 4.5)
    end
    if ptr.double and not hover and not roofHit(rf, edges, ptr.p, ptr.tol) and not Pl.rectOf(rf, C.flat(ptr.p)) then
        o.showAll, st.press = true, nil
        return
    end
    local rh = (not hover and not (pr and ptr.down)) and roofHit(rf, edges, ptr.p, ptr.tol) or nil
    local rk = rh and ((rh.t == "cut" and "cut") or (rh.t == "slice" and Pl.rectOf(rf, C.flat(ptr.p)) and "part")) or nil
    if rk then
        st.hot, o.tip2 = true, "right click: delete it"
        if ptr.right then
            if rk == "cut" then
                st.sel = {t = "cut", k = rh.k}
            else
                local x, y       = R.toLocal(rf.fr, ptr.p)
                st.slice, st.sel = {fid = rf.fid, x = x, y = y}, nil
                if Pl.onSlice then Pl.onSlice(st.slice) end
            end
            st.rdel, st.press = true, nil
            return
        end
    end
    if hover then
        o.tip = "drag: this side of the part of the roof. a typed number while dragging: exactly that"
    elseif not (pr and ptr.down) then
        hover = roofHit(rf, edges, ptr.p, ptr.tol)
        if hover and hover.t == "wall" then hover = nil end
        if hover and hover.t == "slice" then hover = nil end
        if hover then
            dot(o, hover.p, "hover", 5)
            o.tip = (hover.t == "gable" and "click: this wall ends in a gable or in a slope") or "a cut - click: choose it, then Delete removes it"
        elseif Pl.sliceAt(rf, ptr.p) and not rf.off then
            o.tip = "click: choose this part of the roof, its shape is below. drag from a wall: a new part"
        elseif rf.off then
            o.tip = "no pitched roof yet: drag a rectangle from a wall. the part inside gets its own shape, the rest becomes a flat roof"
        else
            o.tip = "drag a rectangle from a wall over the roof: the part inside gets its own shape"
        end
    end
    gesture(ptr, hover, {
        canDrag = function(h) return h.t == "side" end,
        drag = function(h, p0, p, done)
            local tp, why, rc, box = Pl.rectPull(rf, h.k, h.h, C.flat(p - p0), ptr.typed)
            poly(o, box, tp and "add" or "bad", 3)
            label(o, (box[1] + box[2]) * 0.5, fmt(C.flat(box[2] - box[1]):length()) .. " m", tp and "add" or "bad")
            label(o, (box[2] + box[3]) * 0.5, fmt(C.flat(box[3] - box[2]):length()) .. " m", tp and "add" or "bad")
            o.tip = tp and "let go: the part of the roof gets this size" or why
            if done then
                if tp then
                    Pl.rectSet(rf, h.k, rc)
                    local cx, cy = (rc[1] + rc[3]) / 2.0, (rc[2] + rc[4]) / 2.0
                    st.slice     = {fid = rf.fid, x = cx, y = cy}
                    if Pl.onSlice then Pl.onSlice(st.slice) end
                    say(o, true, nil, "the part of the roof changed size (one undo step)")
                else
                    o.say = why
                end
            end
        end,
        click = function(h, p, p0)
            if h and h.t == "side" then return end
            if h then
                if h.t == "gable" then
                    local on = Pl.gable(rf.fid, h.e.k)
                    say(o, on ~= nil, "this building has no pitched roof on its top floor", on and "the roof ends in a gable over this wall (one undo step)" or "the roof slopes down to this wall again (one undo step)")
                elseif h.t == "cut" then
                    st.sel = {t = "cut", k = h.k}
                end
                return
            end
            if not p then return end
            if p0 and (p - p0):length() > ptr.tol * M.dragShare then
                local ok, why = Pl.addRect(rf, (roofSnap(rf, p0, ptr.tol, ptr.shift, rv)), (roofSnap(rf, p, ptr.tol, ptr.shift, rv)), ptr.typed)
                say(o, ok, why, "a part of the roof with its own shape (one undo step). choose it to change its shape")
                return
            end
            local sl = not rf.off and Pl.sliceAt(rf, p)
            if sl then
                local x, y       = R.toLocal(rf.fr, p)
                st.slice, st.sel = {fid = rf.fid, x = x, y = y}, nil
                if Pl.onSlice then Pl.onSlice(st.slice) end
            else
                st.slice = nil
            end
        end})
end

-- =============================================================================
-- STAIRS
-- =============================================================================

local function stairsMove(e, v, delta)
    local lines            = e.out and v.f.outer or v.f.inner
    local _, n, u          = In.at(lines, e.a.w, e.a.t)
    local ds, dd           = C.roundTo(delta:dot(u) / In.step, 1) * In.step, C.roundTo(delta:dot(n) / In.step, 1) * In.step
    local x                = deepcopy(e)
    x.s0, x.s1, x.d0, x.d1 = e.s0 + ds, e.s1 + ds, e.d0 + dd, e.d1 + dd
    return x
end

local function line3(o, a, b, col) o.cmds[#o.cmds + 1] = {k = "line3", a = a, b = b, col = col} end

local function ghost3(o, sp, pl, col)
    local z0, H = sp.zb, sp.H
    local function at(q, z) return vec3(q.x, q.y, z) end
    if pl.ramp then
        local b = pl.box
        line3(o, at(b[1], z0), at(b[2], z0), col)
        line3(o, at(b[2], z0), at(b[3], z0 + H), col)
        line3(o, at(b[3], z0 + H), at(b[4], z0 + H), col)
        line3(o, at(b[4], z0 + H), at(b[1], z0), col)
        return
    end
    local nf  = #pl.flights
    local per = math.max(1, pl.k - 1)
    for f, q in ipairs(pl.flights) do
        local lo, hi = z0 + H * (f - 1) / nf, z0 + H * f / nf
        line3(o, at(q[1], lo), at(q[2], lo), col)
        line3(o, at(q[1], lo), at(q[4], hi), col)
        line3(o, at(q[2], lo), at(q[3], hi), col)
        line3(o, at(q[4], hi), at(q[3], hi), col)
        for j = 1, pl.k - 1 do
            local s = pl.steps[(f - 1) * per + j]
            if s then
                local z = lo + (hi - lo) * j / pl.k
                line3(o, at(s[1], z), at(s[2], z), col)
            end
        end
    end
    for f, q in ipairs(pl.lands) do
        local z = z0 + H * f / (nf)
        for i = 1, #q do line3(o, at(q[i], z), at(q[i % #q + 1], z), col) end
    end
end

local function stairsGhost(o, v, e, bad)
    local ok, why, sp, pl, plan = Pl.stairsOk(v, e)
    if ok and bad then ok, why = false, bad end
    local col = ok and "add" or "bad"
    if ok and plan and plan.W then path(o, plan.W, "add", 3) end
    if pl and sp then ghost3(o, sp, pl, col) end
    if pl then
        for _, q in ipairs(pl.flights) do poly(o, q, col, 2) end
        for _, q in ipairs(pl.lands) do poly(o, q, col, 1) end
        for _, s in ipairs(pl.steps) do line(o, s[1], s[2], col, 1) end
        if pl.first and pl.last then arrow(o, (pl.first[1] + pl.first[2]) * 0.5, (pl.last[1] + pl.last[2]) * 0.5, "white") end
        label(o, (pl.box[1] + pl.box[3]) * 0.5, pl.ramp and string.format("%d%%", math.floor(sp.H / sp.Lp * 100 + 0.5)) or string.format("%d", pl.k * #pl.flights), col)
    else
        local lines = e.out and v.f.outer or v.f.inner
        local rect  = lines and In.stairsRect(lines, e)
        if rect then poly(o, rect, "bad", 2) end
    end
    return ok, why, sp, plan
end

local function stairsSizes(o, v, e, col)
    local L, Wd = Pl.stairsDims(e)
    for _, h in ipairs(Pl.stairsHandles(v, e)) do
        if h.sign > 0 then label(o, h.p, fmt((h.t == "len") and Wd or L) .. " m", col) end
    end
end

local function stairs(o, v, ptr)
    local set = st.stairs
    outline(o, v, "outer", 2)
    innerFaces(o, v, "faint")
    partitions(o, v, nil, false)
    local selSid = st.sel and st.sel.t == "stairs" and st.sel.sid
    stairsDraw(o, v, selSid, false)
    for _, q in ipairs(v.pts) do ring(o, q, "pt", 4) end
    local selKey = st.sel and st.sel.t == "entry" and st.sel.key
    local ents   = Pl.entriesOf(v.fid)
    for _, en in ipairs(ents) do
        local col = (selKey == en.key) and "sel" or (en.ok and "entry" or "bad")
        poly(o, en.box, col, 2)
        if en.ok and not en.park then
            local k = math.max(1, math.floor(en.H / In.stair.rise + 0.5))
            for j = 1, k - 1 do line(o, en.box[1] + en.v * (en.L * j / k), en.box[2] + en.v * (en.L * j / k), col, 1) end
        end
        arrow(o, (en.box[1] + en.box[2]) * 0.5, (en.box[3] + en.box[4]) * 0.5, en.ok and "white" or "bad")
    end
    if ptr.esc then
        if st.press then st.press = nil else st.sel = nil end
        return
    end
    if ptr.del and selSid then
        Pl.removeStairs(v.fid, selSid)
        st.sel = nil
        say(o, true, nil, "the stairs are gone (ctrl+z brings them back)")
        return
    end
    local selSp = nil
    for _, sp in ipairs(v.stairs) do if sp.e.sid == selSid then selSp = sp end end
    if selSp and not st.drag then stairsSizes(o, v, selSp.e, "sel") end
    if not ptr.p then return end
    local pr = st.press
    local function corners()
        local a    = PS.at(v, pr.p0, ptr.tol, {free = ptr.shift})
        local b, m = PS.at(v, ptr.p, ptr.tol, {free = ptr.shift})
        return a, b, m
    end
    local drawing = pr and not pr.hit and ptr.down and not ptr.pressed and C.flat(ptr.p - pr.p0):length() > ptr.tol * M.dragShare
    if drawing then
        local a, b, m = corners()
        mark(o, m, ptr.tol)
        local e, why = Pl.stairsRectAt(v, a, b, set, ptr.typed)
        local ok, plan, _
        if e then
            local okA, whyA, mine = true, nil, e
            if e.out then okA, whyA, mine = Pl.outTry(v, e, M.stairsAll()) end
            ok, why, _, plan = stairsGhost(o, v, mine or e, (not okA) and (whyA or "too small for stairs") or nil)
            stairsSizes(o, v, e, ok and "add" or "bad")
        else
            poly(o, {a, vec3(b.x, a.y, 0), b, vec3(a.x, b.y, 0)}, "bad", 1)
        end
        o.tip = ok and ((plan and plan.W) and "let go: stairs half inside the building, the wall steps in behind them on this floor and below" or "let go: the stairs fill this rectangle and go up to where you let go. a typed number: that long") or why
               or "a rectangle for stairs: at least 60 cm wide"
    end
    local hover = nil
    if selSp then
        for _, h in ipairs(Pl.stairsHandles(v, selSp.e)) do
            local hot = st.drag and st.drag.t == "grip" and st.drag.h.k == h.k
            if not st.drag and not hover and C.flat(ptr.p - h.p):length() < ptr.tol then
                hover = {t = "grip", h = h, sp = selSp, p = h.p}
                hot   = true
            end
            square(o, h.p, hot and "hover" or "white", hot and 5.5 or 4.5)
        end
    end
    local hit = not hover and Pl.stairsHit(v, ptr.p)
    hover     = hover or (hit and {t = "stairs", sp = hit, p = ptr.p}) or nil
    if not hover then
        for _, en in ipairs(ents) do
            if C.inPoly(en.box, C.flat(ptr.p)) then hover = {t = "entry", en = en, p = ptr.p} end
        end
    end
    if not (pr and ptr.down) then
        if hover and hover.t == "grip" then
            o.tip = hover.h.t == "len" and "drag: the length of the stairs. a typed number while dragging: exactly that" or "drag: the width of the stairs. a typed number while dragging: exactly that"
        elseif hover and hover.t == "entry" then
            local what = hover.en.park and "a ramp from the parking entrance up to the floor, made by itself. click: choose it" or "stairs from the door up to the floor, made by themselves. click: choose them"
            o.tip      = hover.en.ok and what or hover.en.why
        else
            o.tip = hover and "stairs - click: choose them. drag: move them. Delete removes them"
                    or "drag a rectangle that touches the building: the stairs fill it and go up from where you start to where you let go. double click by a wall: stairs of the usual size"
        end
    end
    if hover and hover.sp and hover.t ~= "grip" and hover.t ~= "entry" then
        st.hot, o.tip2 = true, "right click: delete it"
        if ptr.right then
            st.sel, st.rdel, st.press = {t = "stairs", sid = hover.sp.e.sid}, true, nil
            return
        end
    end
    if ptr.double and not hover and not ringNear(v, ptr.p, M.byWall, true) then
        o.showAll, st.press = true, nil
        return
    end
    if ptr.double and not hover then
        local e, why = Pl.stairsAt(v, ptr.p, vec3(0, 0, 0), set)
        local ok     = false
        if e then ok, why = Pl.stairsOk(v, e) end
        if ok then
            Pl.addStairs(v.fid, e, M.stairsAll())
            say(o, true, nil, e.out and "outside stairs up to this floor (one undo step)" or "stairs up to the next floor, with a hole in the ceiling (one undo step)")
        else
            o.say = why
        end
        st.press = nil
        return
    end
    gesture(ptr, hover, {
        drag = function(h, p0, p, done)
            if h.t == "entry" then
                if done then st.sel = {t = "entry", key = h.en.key} end
                return
            end
            local x = (h.t == "grip") and Pl.stairsPull(h.sp.e, h.h, C.flat(p - p0), ptr.typed) or stairsMove(h.sp.e, v, C.flat(p - p0))
            if x.out and x.full then Pl.outFitCut(v, x, x.full) elseif x.out then Pl.outFit(v, x) end
            local ok, why, _, plan = stairsGhost(o, v, x)
            stairsSizes(o, v, x, ok and "add" or "bad")
            o.tip = ok and ((plan and plan.W) and "let go: the wall steps in behind the stairs, on this floor and below" or nil) or why
            if done then
                st.sel     = {t = "stairs", sid = h.sp.e.sid}
                local same = x.s0 == h.sp.e.s0 and x.s1 == h.sp.e.s1 and x.d0 == h.sp.e.d0 and x.d1 == h.sp.e.d1
                if same then return end
                if ok then
                    local done2, why2 = Pl.setStairs(v.fid, x.sid, function(y) y.s0, y.s1, y.d0, y.d1, y.W = x.s0, x.s1, x.d0, x.d1, x.W end)
                    say(o, done2, why2, (h.t == "grip") and "the stairs changed size (one undo step)" or "the stairs moved (one undo step)")
                else
                    o.say = why
                end
            end
        end,
        click = function(h, p, p0)
            if h and h.t == "entry" then
                st.sel = {t = "entry", key = h.en.key}
                return
            end
            if h then
                st.sel = {t = "stairs", sid = h.sp.e.sid}
                return
            end
            if not (p and p0 and C.flat(p - p0):length() > ptr.tol * M.dragShare) then
                st.sel = nil
                return
            end
            local a      = PS.at(v, p0, ptr.tol, {free = ptr.shift})
            local b      = PS.at(v, p, ptr.tol, {free = ptr.shift})
            local e, why = Pl.stairsRectAt(v, a, b, set, ptr.typed)
            local ok     = false
            if e then ok, why = Pl.outTry(v, e, M.stairsAll()) end
            if ok then
                local sid = Pl.addStairs(v.fid, e, M.stairsAll())
                st.sel    = sid and {t = "stairs", sid = sid} or nil
                say(o, sid ~= nil, nil, e.out and "outside stairs up to this floor (one undo step)" or "stairs up to the next floor, with a hole in the ceiling (one undo step)")
            else
                o.say = why or "a rectangle for stairs: at least 60 cm wide"
            end
        end})
end

-- =============================================================================
-- FACES
-- =============================================================================

local function facesLayer(o, v, ptr)
    outline(o, v, "outer", 3)
    innerFaces(o, v, "faint")
    partitions(o, v, nil, false)
    stairsDraw(o, v, nil, true)
    local hover = badges(o, v, ptr) or wallLineHit(v, ptr.p and C.flat(ptr.p), ptr.tol or 0.3)
    if hover then
        o.tip = hover.tip
        if hover.t == "face" then dot(o, hover.p, "hover", 5) end
    elseif ptr.p then
        o.tip = "a click on a wall or its number chooses it. with the multi choice on, or with ctrl, it adds to the chosen walls"
    end
    gesture(ptr, hover, {click = function(h) if h then Pl.onFace(v.fid, h.i) end end})
end

-- =============================================================================
-- ENTRY
-- =============================================================================

M.dropWalls = function(fid, s)
    Pl.removeWall(fid, s.gids or {[s.gid] = true})
end

M.update = function(fid, ptr)
    local o = out()
    Lk.newFrame()
    local v = Pl.view(fid)
    st.hot  = nil
    if not v then
        o.tip = "a plan works on a building of a free shape"
        return o
    end
    if st.fid ~= fid then
        st.fid, st.sel, st.draw, st.cut, st.press, st.drag = fid, nil, nil, nil, nil, nil
    end
    if st.rdel then ptr.del, st.rdel = true, nil end
    if st.layer == "faces" then
        facesLayer(o, v, ptr)
    elseif st.layer == "roof" then
        roof(o, v, ptr)
    elseif st.layer == "stairs" then
        stairs(o, v, ptr)
    else
        walls(o, v, ptr)
    end
    o.hot = st.hot
    return o
end

M.layer = function(k)
    if st.layer ~= k then st.layer, st.sel, st.draw, st.cut, st.press, st.drag = k, nil, nil, nil, nil, nil end
end

return M
