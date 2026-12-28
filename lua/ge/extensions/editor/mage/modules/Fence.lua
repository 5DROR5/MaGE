-- =============================================================================
-- MaGE - fences: a line drawn on the ground, parts that change together
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local S     = require("editor/mage/modules/Shapes")
local U     = require("editor/mage/modules/ObjSession")
local G     = require("editor/mage/core/Geometry")
local L     = require("editor/mage/modules/Spline")
local Store = require("editor/mage/modules/Store")
local imgui = ui_imgui

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local partLen   = 40.0
local partPts   = 200
local endLeast  = 0.3
local sameAt    = 0.01
local readyFile = "/lua/ge/extensions/editor/mage/config/fence_styles.json"
local userFile  = "/settings/mage/fence_styles.json"
local nameMost  = 60
local loopTol   = 0.05
local watchGap  = 0.5
local moveLeast = 0.01
local liveStem  = "mageFenceLive_"
local curveCap  = 64
local gameDrops = {DeleteObject = true, DeleteSelectedObjects = true}

-- =============================================================================
-- STATE
-- =============================================================================

local busy    = false
local pending = {}
local seen    = {}
local held    = {}
local watchAt = 0.0
local live    = {}
local lineKey = {}
local looks   = {}
local lineSeq = nil
local liveN   = 0
local curves  = {}
local curveN  = 0
local release = nil
local lostTop = nil

-- =============================================================================
-- WORLD AND LOCAL
-- =============================================================================

local function toWorld(f, q)
    return f.p + (f.x * q.x + f.y * q.y + f.z * q.z) * f.s
end

local function toLocal(f, w)
    local d = w - f.p
    return {x = d:dot(f.x) / f.s, y = d:dot(f.y) / f.s, z = d:dot(f.z) / f.s}
end

local function copyOf(id)
    return U.copiesOf(id)[1]
end

local function worldPts(rec, copy)
    local f = copy and U.frameOf(copy)
    local p = rec and rec.pieces[1]
    if not (f and p and p.kind == "bar") then return nil end
    local out = {}
    for i, q in ipairs(p.path) do out[i] = toWorld(f, q) end
    return out
end

-- =============================================================================
-- PARTS
-- =============================================================================

local function cutLine(pts)
    local parts, cur, run = {}, {pts[1]}, 0.0
    for i = 2, #pts do
        local a, b = cur[#cur], pts[i]
        local len  = (b - a):length()
        while run + len > partLen + 1e-6 do
            local q = a + (b - a) * ((partLen - run) / len)
            cur[#cur + 1] = q
            parts[#parts + 1] = cur
            cur, run, len = {q}, 0.0, (b - q):length()
            a             = q
        end
        cur[#cur + 1] = b
        run           = run + len
        if #cur >= partPts and i < #pts then
            parts[#parts + 1] = cur
            cur, run          = {b}, 0.0
        end
    end
    if #cur >= 2 then parts[#parts + 1] = cur end
    if #parts > 1 and #parts[#parts] == 2 and (parts[#parts][2] - parts[#parts][1]):length() < endLeast then
        local last = table.remove(parts)
        local prev = parts[#parts]
        prev[#prev] = last[2]
    end
    return parts
end

local function names(name, n)
    local taken = {}
    for _, o in ipairs(S.mapList()) do taken[o.name] = true end
    local base   = name:gsub("%s+%d+$", "")
    local out, k = {}, 1
    while #out < n do
        local nm = (k == 1) and base or (base .. " " .. k)
        if not taken[nm] then out[#out + 1] = nm end
        k = k + 1
    end
    return out
end

local function newPart(name, pts, look, fence)
    local obj  = S.newObject(name)
    local p0   = pts[1]
    local path = {}
    for i, q in ipairs(pts) do path[i] = {x = q.x - p0.x, y = q.y - p0.y, z = q.z - p0.z} end
    local bar   = S.newBar(path, look.r)
    bar.railing = S.cleanRailing(look.railing)
    bar.tex     = deepcopy(look.tex or {})
    obj.pieces  = {bar}
    obj.fence   = fence
    if look.col then obj.col = look.col end
    return obj
end

local function place(obj, at)
    U.open(obj, nil, at)
    return U.done(true)
end

local function rewrite(copy, fn)
    local rec = S.mapFind(U.objOf(copy) or "")
    if not rec then return nil end
    U.open(rec, copy)
    fn(U.state.obj, U.state.frame)
    U.state.built = nil
    return U.done(true)
end

local function setPath(obj, f, pts)
    local p = obj.pieces[1]
    for i, w in ipairs(pts) do p.path[i] = toLocal(f, w) end
    for i = #pts + 1, #p.path do p.path[i] = nil end
    p.mids = {}
end

-- =============================================================================
-- LOOK
-- =============================================================================

local function lookOf(rec)
    local p = rec.pieces[1]
    local r = p.railing or {}
    return {r = p.r, tex = p.tex, col = rec.col, railing = {h = r.h, gap = r.gap, post = r.post, mids = r.mids, bars = r.bars, pf = r.pf, rf = r.rf, lines = r.lines, down = "ground"}}
end

-- =============================================================================
-- STYLES
-- =============================================================================

local function cleanStyle(e)
    if type(e) ~= "table" or type(e.name) ~= "string" or e.name == "" or #e.name > nameMost then return nil end
    local r = S.cleanRailing({h = e.h, gap = e.gap, post = e.post, pf = e.pf, lines = e.lines, mids = 0, down = "ground"})
    if not r.lines then return nil end
    return {key = (type(e.key) == "string") and e.key or e.name, name = e.name, tex = S.cleanTex(e.tex), railing = r}
end

local function readStyles(path, mine)
    local d, out = C.readJson(path), {}
    for _, e in ipairs(type(d) == "table" and type(d.styles) == "table" and d.styles or {}) do
        local s = cleanStyle(e)
        if s then
            s.mine = mine or nil
            out[#out + 1] = s
        end
    end
    return out
end

local styleMemo = nil

local function styles()
    if styleMemo then return styleMemo end
    local out = readStyles(readyFile)
    for _, s in ipairs(readStyles(userFile, true)) do out[#out + 1] = s end
    styleMemo = out
    return out
end

local function styleOf(key)
    for _, s in ipairs(styles()) do
        if s.key == key then return s end
    end
    return nil
end

local function plainStyle(s)
    local r = s.railing
    return {key = s.key, name = s.name, tex = s.tex, h = r.h, gap = r.gap, post = r.post, pf = r.pf, lines = r.lines}
end

local function saveStyle(name, look)
    name    = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local s = cleanStyle({key = "my:" .. name, name = name, tex = look.tex, h = look.railing.h, gap = look.railing.gap, post = look.railing.post, pf = look.railing.pf, lines = look.railing.lines})
    if not s then return false, "a style needs a name and at least one line" end
    local list = {}
    for _, e in ipairs(readStyles(userFile, true)) do
        if e.key ~= s.key then list[#list + 1] = plainStyle(e) end
    end
    list[#list + 1] = plainStyle(s)
    if not C.writeJson(userFile, {styles = list}) then return false, "could not write the styles file" end
    styleMemo = nil
    return s.key
end

local function dropStyle(key)
    local list, gone = {}, false
    for _, e in ipairs(readStyles(userFile, true)) do
        if e.key == key then gone = true else list[#list + 1] = plainStyle(e) end
    end
    if not gone then return false end
    styleMemo = nil
    return C.writeJson(userFile, {styles = list})
end

local function styleLook(s)
    local r = deepcopy(s.railing)
    r.down  = "ground"
    return {r = S.railOf.lineR, tex = deepcopy(s.tex), railing = r}
end

local function setLook(obj, look)
    local p   = obj.pieces[1]
    local was = p.railing or {}
    p.r       = look.r
    p.tex     = deepcopy(look.tex)
    obj.col   = look.col
    local r   = deepcopy(look.railing)
    r.gaps    = was.gaps
    p.railing = S.cleanRailing(r)
end

local function family(fam)
    local out = {}
    for _, o in ipairs(S.mapList()) do
        if o.fence and o.fence.fam == fam then out[#out + 1] = o end
    end
    return out
end

local function alone(fn)
    busy          = true
    local ok, err = pcall(fn)
    busy          = false
    if not ok then error(err, 0) end
end

local function keepSel(fn)
    local sel = editor.selection and editor.selection.object
    local was = sel and deepcopy(sel)
    local out = fn()
    if was and #was > 0 then editor.selectObjects(was) end
    return out
end

local function sync(rec)
    if busy then return end
    local id = rec and rec.id
    if not (rec and rec.fence and not rec.fence.own and rec.pieces[1] and rec.pieces[1].kind == "bar") then return end
    local was = S.mapFind(id)
    if was and was.fence and was.fence.own then return end
    local look = lookOf(rec)
    local n    = 0
    local card = U.state.doneCard
    alone(function()
        keepSel(function()
            for _, o in ipairs(family(rec.fence.fam)) do
                local copy = o.id ~= id and not o.fence.own and copyOf(o.id)
                if copy and not U.same(lookOf(o), look) then
                    rewrite(copy, function(obj) setLook(obj, look) end)
                    n = n + 1
                end
            end
        end)
    end)
    U.state.doneCard = card
    if n > 0 then U.say(U.tr("%s done, and %d more parts of the fence with it (one undo step)", rec.name, n)) end
end

-- =============================================================================
-- MAKE, EDIT, SPLIT
-- =============================================================================

local function styled(s, opts)
    local look = styleLook(s)
    local r    = look.railing
    local k    = (opts.h and r.h > 1e-6) and opts.h / r.h or 1.0
    for _, l in ipairs(r.lines) do
        for _, q in ipairs(l.pts) do q[2] = q[2] * k end
    end
    r.h, r.gap = r.h * k, opts.gap or r.gap
    r.style    = s.key
    return look
end

local function ptsSig(pts)
    local t = {}
    for i, q in ipairs(pts) do t[i] = string.format("%.4f,%.4f,%.4f", q.x, q.y, q.z) end
    return table.concat(t, ";")
end

local function lineSig(nodes)
    local t = {}
    for i, q in ipairs(nodes) do t[i] = string.format("%.4f,%.4f,%.4f,%s", q.p.x, q.p.y, q.p.z, q.s and "s" or "") end
    return table.concat(t, ";")
end

local function shapeOf(nodes)
    local pts, ws, sharp, any = {}, {}, {}, false
    for i, q in ipairs(nodes) do
        pts[i], ws[i] = vec3(q.p), 1.0
        if q.s then sharp[i] = true else any = true end
    end
    local inner = false
    for i = 2, #pts - 1 do inner = inner or not sharp[i] end
    local loop = #pts >= 4 and C.flat(pts[1] - pts[#pts]):length() < loopTol
    if #pts < 3 or not (inner or (loop and any)) then return pts end
    local p = G.mr.outlineOf({source = "decalroad", points = pts, widths = ws, sharpAt = next(sharp) and sharp or nil})
    return (p and #p >= 2) and p or pts
end

local function curve(nodes)
    local key = lineSig(nodes)
    local hit = curves[key]
    if hit then return hit end
    if curveN >= curveCap then curves, curveN = {}, 0 end
    hit = shapeOf(nodes)
    curves[key] = hit
    curveN = curveN + 1
    return hit
end

local function parts(pid)
    local out = {}
    for _, o in ipairs(S.mapList()) do
        if o.fence and o.fence.line == pid then out[#out + 1] = o end
    end
    table.sort(out, function(a, b) return (a.fence.k or 0) < (b.fence.k or 0) end)
    return out
end

local function samePath(rec, copy, pts)
    local old = worldPts(rec, copy)
    if not old or #old ~= #pts then return false end
    for i, q in ipairs(pts) do
        if (q - old[i]):length() > 1e-4 then return false end
    end
    return true
end

local function drop(id)
    for _, cid in ipairs(U.copiesOf(id)) do
        if scenetree.findObjectById(cid) then C.deleteWithUndo(cid) end
    end
    local rec = S.mapFind(id)
    if rec then
        editor.history:commitAction("MageObjectData", {before = deepcopy(rec)}, function(d) S.mapPut(d.before) U.state.copiesCache = nil end,
                                    function(d) S.mapDrop(d.before.id) U.state.copiesCache = nil end)
        S.mapDrop(rec.id)
    end
    U.state.copiesCache = nil
end

local function cutOf(nodes)
    local path = curve(nodes)
    local len  = 0.0
    for i = 2, #path do len = len + (path[i] - path[i - 1]):length() end
    return (#path >= 2 and len >= endLeast) and cutLine(path) or {}
end

local function fit(pid, nodes, fam, look, name)
    local have = parts(pid)
    local cut  = cutOf(nodes)
    local mate = have[1] or family(fam)[1]
    local base = (mate and lookOf(mate)) or pending[fam] or look
    if #cut > 0 and not base then return nil end
    local back = U.release()
    local nms  = names(name or (mate and mate.name) or "fence", math.max(0, #cut - #have))
    alone(function()
        keepSel(function()
            C.transaction("MageFence", function()
                for k, part in ipairs(cut) do
                    local o    = have[k]
                    local copy = o and copyOf(o.id)
                    if copy then
                        if not samePath(o, copy, part) then rewrite(copy, function(obj, f) setPath(obj, f, part) end) end
                    else
                        if o then drop(o.id) end
                        place(newPart(o and o.name or table.remove(nms, 1), part, base, {fam = fam, line = pid, k = k}), part[1])
                    end
                end
                for k = #cut + 1, #have do drop(have[k].id) end
            end)
        end)
    end)
    U.reopen(back)
    local copies = {}
    for _, o in ipairs(parts(pid)) do copies[#copies + 1] = copyOf(o.id) end
    return copies
end

local function shown(pid, on)
    for _, o in ipairs(parts(pid)) do
        local c = copyOf(o.id)
        local w = c and scenetree.findObjectById(c)
        if w then w.hidden = not on end
    end
end

-- =============================================================================
-- LIVE
-- =============================================================================

local function dropLive(l, all)
    local keep = {}
    for _, e in ipairs(l.old) do
        e.wait = e.wait - 1
        if all or e.wait <= 0 then
            local o = scenetree.findObject(e.name)
            if o then o:delete() end
        else
            keep[#keep + 1] = e
        end
    end
    l.old = keep
    if not all then return end
    for _, e in pairs(l.names) do
        local o = e and scenetree.findObject(e.name)
        if o then o:delete() end
    end
    l.names, l.key = {}, nil
end

local function stale(pid)
    if held[pid] or live[pid] then return end
    looks[pid] = looks[pid] or {look = M.look and M.look(), name = M.name and M.name()}
    live[pid]  = {names = {}, old = {}, look = looks[pid].look, name = looks[pid].name}
    shown(pid, false)
end

local function inPlace(pid, nodes)
    local have, cut = parts(pid), cutOf(nodes)
    if #have ~= #cut then return false end
    for k, part in ipairs(cut) do
        local copy = copyOf(have[k].id)
        if not (copy and samePath(have[k], copy, part)) then return false end
    end
    return true
end

local function drawLive(pid, id, key)
    local l           = live[pid]
    local fam         = Store.unit(id).dyn[M.field]
    local have        = parts(pid)
    local mate        = have[1] or family(fam)[1]
    local base        = (mate and lookOf(mate)) or pending[fam] or l.look
    local cut         = cutOf(L.read(id))
    local built, more = false, false
    for k = #cut + 1, #l.names do
        if l.names[k] then l.old[#l.old + 1] = {name = l.names[k].name, wait = 2} end
        l.names[k] = nil
    end
    for k, part in ipairs(cut) do
        local pk = ptsSig(part) .. "|" .. tostring(have[k] and have[k].id)
        local e  = l.names[k]
        if not (e and e.key == pk) then
            if built then
                more = true
                break
            end
            built     = true
            local f   = {p = vec3(part[1]), x = vec3(1, 0, 0), y = vec3(0, 1, 0), z = vec3(0, 0, 1), s = 1.0}
            local obj = have[k] and deepcopy(have[k]) or (base and newPart("live", part, base, {fam = fam, line = pid, k = k}))
            local new = {key = pk}
            if obj then
                setPath(obj, f, part)
                local p = obj.pieces[1]
                if p.railing and p.railing.down == "ground" then p.railing.drops = U.Ob.railDrops(p, f) end
                liveN      = liveN + 1
                new.name   = liveStem .. liveN
                local mesh = U.liveMesh(new.name, S.build(obj), f)
                if mesh then new.id = mesh:getID() else new.name = nil end
            end
            if e and e.name then l.old[#l.old + 1] = {name = e.name, wait = 2} end
            l.names[k] = new.name and new or {key = pk}
        end
    end
    if not more then l.key = key end
    shown(pid, false)
end

local function settle(pid)
    local l = live[pid]
    live[pid] = nil
    if l then dropLive(l, true) end
    shown(pid, true)
end

local function lost()
    local st  = editor.history.undoStack
    local top = st[#st]
    if top == lostTop then return end
    lostTop = top
    if not (top and gameDrops[top.name]) then return end
    local of = {}
    for pid, l in pairs(live) do
        for _, e in pairs(l.names) do
            if e.id then of[e.id] = pid end
        end
    end
    local keep, ids, hit = {}, {}, {}
    for _, a in ipairs(top.actions) do
        local pid = a.data and of[a.data.objectId]
        if not pid then keep[#keep + 1] = a end
        if pid and not hit[pid] then
            hit[pid]      = true
            ids[#ids + 1] = Store.byPid(pid)
        end
    end
    if #ids == 0 then return end
    top.actions = keep
    M.onLost(ids, top)
end

local function liveTick()
    lost()
    local seq = Store.changes()
    if seq ~= lineSeq then
        local ch = lineSeq and Store.since(lineSeq)
        lineSeq  = seq
        if not ch then
            ch = {}
            for _, id in ipairs(Store.lines(Store.fenceCls)) do ch[id] = true end
        end
        for id in pairs(ch) do
            local u = Store.unit(id)
            if u and u.line and u.cls == Store.fenceCls then
                local nodes = L.read(id)
                local key   = lineSig(nodes)
                local was   = lineKey[u.pid]
                lineKey[u.pid] = key
                if was and was ~= key and not held[u.pid] then
                    local fits = inPlace(u.pid, nodes)
                    if live[u.pid] and fits then settle(u.pid) elseif not (live[u.pid] or fits) then stale(u.pid) end
                end
            end
        end
    end
    local down = imgui.IsMouseDown(0)
    local open = U.state.obj
    if open and open.fence and live[open.fence.line] and not S.mapFind(open.id) then U.close() end
    for pid, l in pairs(live) do
        if l.old[1] then dropLive(l) end
        local id = Store.byPid(pid)
        if id then shown(pid, false) end
        if not id then
            dropLive(l, true)
            live[pid], lineKey[pid] = nil, ""
        elseif down then
            if lineKey[pid] ~= l.want and next(l.names) then dropLive(l, true) end
        elseif lineKey[pid] ~= l.key then
            l.want = lineKey[pid]
            drawLive(pid, id, lineKey[pid])
        end
    end
end

local function gone(pid)
    lineKey[pid] = ""
    if live[pid] then
        dropLive(live[pid], true)
        live[pid] = nil
    end
    local have = parts(pid)
    if #have == 0 then return end
    local back = U.release()
    alone(function()
        keepSel(function()
            C.transaction("MageFence", function()
                for _, o in ipairs(have) do drop(o.id) end
            end)
        end)
    end)
    U.reopen(back)
end

local function changed(before, after)
    for id, a in pairs(after) do
        local b = before[id]
        local s = a or b
        if s and s.cls == Store.fenceCls and not (a and held[a.pid]) then
            if a then stale(a.pid) else gone(b.pid) end
        end
    end
    for _, a in pairs(after) do
        if a and a.cls == Store.fenceCls then seen[a.pid] = nil end
    end
end

local function make(pts, opts, name)
    local nodes = {}
    for i, q in ipairs(pts) do
        if i == 1 or (q - nodes[#nodes].p):length() > sameAt then nodes[#nodes + 1] = {p = vec3(q), w = 0.0, s = (not opts.round) or nil} end
    end
    local len = 0.0
    for i = 2, #nodes do len = len + (nodes[i].p - nodes[i - 1].p):length() end
    if #nodes < 2 or len < endLeast then return nil, "too short for a fence" end
    local base = S.starter("railing").pieces[1]
    local fam  = S.newObject("x").id
    pending[fam] = opts.style and styled(opts.style, opts)
                   or {r = base.r, tex = base.tex, railing = {h = opts.h, gap = opts.gap, post = base.railing.post, mids = opts.mids, bars = opts.bars, down = "ground"}}
    local id = nil
    local nm = M.name
    M.name   = name and function() return name end or nm
    C.transaction("MageFence", function()
        L.record("MageFence", {}, function()
            id = L.make(Store.fenceCls, nodes, {[M.field] = fam})
            return {id}
        end)
        release(Store.unit(id).pid)
    end)
    M.name, pending[fam] = nm, nil
    local copies = {}
    for _, o in ipairs(parts(Store.unit(id).pid)) do copies[#copies + 1] = copyOf(o.id) end
    return copies, #copies, id
end

local function follow(id, list)
    local nodes = L.read(id)
    local cut   = cutLine(curve(nodes))
    if #cut ~= #list or #cut == 0 then return false end
    local T   = nil
    local far = 0.0
    for k, o in ipairs(list) do
        local copy = copyOf(o.id)
        local act  = copy and worldPts(o, copy)
        local exp  = cut[k]
        if not act or #act ~= #exp then return false end
        if not T then
            local a     = C.flat(act[#act] - act[1])
            local e     = C.flat(exp[#exp] - exp[1])
            local yaw   = math.atan2(a.y, a.x) - math.atan2(e.y, e.x)
            local c, sn = math.cos(yaw), math.sin(yaw)
            T = function(p)
                local d = p - exp[1]
                return vec3(act[1].x + d.x * c - d.y * sn, act[1].y + d.x * sn + d.y * c, act[1].z + d.z)
            end
        end
        for i, q in ipairs(exp) do
            if (T(q) - act[i]):length() > moveLeast then return false end
            far = math.max(far, (q - act[i]):length())
        end
    end
    if far <= moveLeast then return false end
    for _, q in ipairs(nodes) do q.p = T(q.p) end
    L.record("MageFenceMove", {id}, function()
        L.write(id, nodes)
        return {}
    end)
    return true
end

local function keyOf(list)
    local key = {}
    for k, o in ipairs(list) do
        local copy = copyOf(o.id)
        local f    = copy and U.frameOf(copy)
        key[k]     = f and U.Ob.keyOf(f) or "-"
    end
    return table.concat(key, "|")
end

local function picked()
    local out = {}
    for _, cid in ipairs(editor.selection and editor.selection.object or {}) do
        local obj = cid >= 0 and scenetree.findObjectById(cid)
        local rid = obj and S.ownerOf(obj:getField("shapeName", 0))
        local rec = rid and S.mapFind(rid)
        local pid = rec and rec.fence and rec.fence.line
        if pid then out[pid] = true end
    end
    return out
end

local function watch()
    liveTick()
    local want = picked()
    if M.hist ~= C.histKey() then
        for _, id in ipairs(Store.lines(Store.fenceCls)) do want[Store.unit(id).pid] = true end
    end
    for pid in pairs(want) do
        if seen[pid] == nil and not held[pid] and not live[pid] then seen[pid] = keyOf(parts(pid)) end
    end
    if busy or imgui.IsMouseDown(0) or os.clock() - watchAt < watchGap then return end
    watchAt, M.hist = os.clock(), C.histKey()
    for pid in pairs(want) do
        local id   = Store.byPid(pid)
        local list = (held[pid] or live[pid] or not id) and {} or parts(pid)
        local key  = keyOf(list)
        if seen[pid] == nil then
            seen[pid] = key
        elseif seen[pid] ~= key then
            seen[pid] = key
            if id and follow(id, list) then
                seen[pid] = nil
                U.say(U.tr("the fence was moved in the world: its line moved with it (ctrl+z takes it back)"))
                return
            end
        end
    end
end

local function hold(pid)
    if held[pid] then return end
    held[pid] = true
    shown(pid, false)
end

release = function(pid)
    local l = live[pid]
    if not (held[pid] or l) then return false end
    held[pid], live[pid] = nil, nil
    local id = Store.byPid(pid)
    local u  = id and Store.unit(id)
    if u then
        local nodes = L.read(id)
        C.transaction("MageFenceRender", function()
            fit(pid, nodes, u.dyn[M.field], l and l.look or (M.look and M.look()), l and l.name or (M.name and M.name()))
            editor.history:commitAction("MageFenceLive", {pid = pid}, function(d) stale(d.pid) end, function(d) settle(d.pid) end, true)
        end)
        lineKey[pid] = lineSig(nodes)
    end
    if l then dropLive(l, true) end
    shown(pid, true)
    seen[pid] = nil
    return true
end

local function liveIds()
    local out = {}
    for pid in pairs(live) do
        local id = Store.byPid(pid)
        if id then out[#out + 1] = id end
    end
    return out
end

local function lineOnly()
    local out = {}
    for pid in pairs(held) do
        local id = Store.byPid(pid)
        if id then out[#out + 1] = id else held[pid] = nil end
    end
    return out
end

local function heldIds()
    local out = lineOnly()
    for _, id in ipairs(liveIds()) do out[#out + 1] = id end
    return out
end

local function nodesOf(rec)
    local out  = {}
    local list = rec.fence.line and parts(rec.fence.line) or {rec}
    if #list == 0 then list = {rec} end
    for _, o in ipairs(list) do
        local copy = copyOf(o.id)
        for i, q in ipairs(copy and worldPts(o, copy) or {}) do
            if not (i == 1 and #out > 0 and (out[#out].p - q):length() < sameAt) then out[#out + 1] = {p = q, w = 0.0, s = true} end
        end
    end
    return out, list
end

local function adopt(rec, pid)
    local _, list = nodesOf(rec)
    alone(function()
        keepSel(function()
            for k, o in ipairs(list) do
                local copy = copyOf(o.id)
                if copy then
                    rewrite(copy, function(obj)
                        obj.fence.line, obj.fence.k, obj.fence.next = pid, k, nil
                    end)
                end
            end
        end)
    end)
end

local function chosen()
    local c   = U.state.chosen
    local rec = c and S.mapFind(c.of)
    if not (rec and rec.fence and scenetree.findObjectById(c.id)) then return nil end
    return c.id, rec
end

U.setAfter(sync)
L.changed = changed

M.field     = "fence"
M.watch     = function(now) if now then watchAt = -1 end watch() end
M.curve     = curve
M.make      = make
M.fit       = fit
M.gone      = gone
M.parts     = parts
M.nodesOf   = nodesOf
M.adopt     = adopt
M.styled    = styled
M.copyOf    = copyOf
M.styles    = styles
M.styleOf   = styleOf
M.saveStyle = saveStyle
M.dropStyle = dropStyle
M.styleLook = styleLook
M.chosen    = chosen
M.hold      = hold
M.release   = release
M.held      = function(pid) return held[pid] == true end
M.live      = function(pid) return live[pid] ~= nil end
M.heldIds  = heldIds
M.lineOnly = lineOnly
M.liveIds  = liveIds
M.worldPts = worldPts

return M
