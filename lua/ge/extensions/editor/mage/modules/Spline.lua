-- =============================================================================
-- MaGE - the nodes of MeshRoad walls and sidewalks: move, add, take away, split, join, close
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local P     = require("editor/mage/core/Drops")
local Store = require("editor/mage/modules/Store")

local lastIdx = 4294967295
local marker  = "WarningMaterial"
local loopTol = 0.05
local fields  = {}

local function find(id)
    return Store.find(id)
end

local function isLine(id)
    return Store.isLine(id)
end

local function kindOf(id)
    local obj = find(id)
    local cls = obj and obj:getClassName()
    if cls == "MeshRoad" then return "mesh" end
    if cls == "DecalRoad" then return "road" end
    if cls == Store.fenceCls then return "fence" end
    return nil
end

local function isWalk(id)
    local obj = find(id)
    return obj ~= nil and obj:getClassName() == "DecalRoad" and C.objField(obj, "material") == marker
end

local function copy(q)
    return {p = vec3(q.p), w = q.w, d = q.d, n = q.n and vec3(q.n), s = q.s, l = q.l}
end

local function read(id)
    local obj  = find(id)
    local mesh = obj:getClassName() == "MeshRoad"
    local out  = {}
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        local q = {p = vec3(p.x, p.y, p.z), w = obj:getNodeWidth(i)}
        if mesh then
            local n  = obj:getNodeNormal(i)
            q.d, q.n = obj:getNodeDepth(i), vec3(n.x, n.y, n.z)
        end
        if obj.isSharp and obj:isSharp(i) then q.s = true end
        if obj.linkOf then
            local f, slot, gap = obj:linkOf(i)
            if f then q.l = {f, slot, gap} end
        end
        out[#out + 1] = q
    end
    return out
end

local function closed(nodes)
    local n = #nodes
    return n >= 4 and C.flat(nodes[1].p - nodes[n].p):length() < loopTol
end

local function same(a, b)
    if (a.p - b.p):length() > 1e-6 or math.abs(a.w - b.w) > 1e-6 or (a.s == true) ~= (b.s == true) then return false end
    if a.d and math.abs(a.d - (b.d or 0)) > 1e-6 then return false end
    return not a.n or (b.n ~= nil and (a.n - b.n):length() < 1e-6)
end

local function flat(q, mesh)
    local n = mesh and q.n or vec3(0, 0, 1)
    if q.l then return {q.p.x, q.p.y, q.p.z, q.w, mesh and q.d or 0.0, n.x, n.y, n.z, q.s and 1 or 0, q.l[1], q.l[2], q.l[3]} end
    return {q.p.x, q.p.y, q.p.z, q.w, mesh and q.d or 0.0, n.x, n.y, n.z, q.s and 1 or nil}
end

local function placeList(u, f)
    local list  = {}
    local ok, d = pcall(jsonDecode, (f and u.dyn[f]) or "")
    if ok and type(d) == "table" then
        for _, q in ipairs(d) do
            if type(q) == "table" and tonumber(q[1]) and tonumber(q[2]) then list[#list + 1] = {tonumber(q[1]), tonumber(q[2])} end
        end
    end
    return list
end

local function rounded(p)
    return {math.floor(p.x * 1000 + 0.5) / 1000, math.floor(p.y * 1000 + 0.5) / 1000}
end

local function onNode(f, nodes)
    for i, q in ipairs(nodes) do
        if math.abs(q.p.x - f[1]) < 0.01 and math.abs(q.p.y - f[2]) < 0.01 then return i end
    end
    return nil
end

local function markFixed(id, nodes)
    if M.applying then return end
    local u = Store.unit(id)
    if not u then return end
    local auto = fields.auto and u.dyn[fields.auto] == "on"
    local bank = fields.bank and u.dyn[fields.bank] == "on"
    if not (auto or bank) then return end
    local old = read(id)
    local function at(set, p)
        for _, q in ipairs(set) do
            if (q.p - p):length() < 1e-4 then return true end
        end
        return false
    end
    local moved, sized = false, #old ~= #nodes
    for i, q in ipairs(nodes) do
        if not at(old, q.p) then moved = true end
        local o = old[i]
        if o and (math.abs((o.w or 0) - (q.w or 0)) > 1e-4 or math.abs((o.d or 0) - (q.d or 0)) > 1e-4) then sized = true end
    end
    if auto then
        local list, keep = placeList(u, fields.fixed), {}
        for _, f in ipairs(list) do
            if onNode(f, nodes) then keep[#keep + 1] = f end
        end
        for _, q in ipairs(nodes) do
            if not at(old, q.p) then
                local dup = false
                for _, f in ipairs(keep) do
                    if math.abs(f[1] - q.p.x) < 0.01 and math.abs(f[2] - q.p.y) < 0.01 then dup = true end
                end
                if not dup then keep[#keep + 1] = rounded(q.p) end
            end
        end
        if moved or #keep ~= #list then u.dyn[fields.fixed] = (#keep > 0) and C.encode(keep) or nil end
    end
    if bank then
        local list, keep = placeList(u, fields.bankoff), {}
        local same       = #old == #nodes
        for _, f in ipairs(list) do
            local i = onNode(f, old)
            if same and i then
                keep[#keep + 1] = rounded(nodes[i].p)
            elseif onNode(f, nodes) then
                keep[#keep + 1] = f
            end
        end
        if same then
            for i, q in ipairs(nodes) do
                local o = old[i]
                if o.n and q.n and (o.n - q.n):length() > 1e-4 then
                    local dup = false
                    for _, f in ipairs(keep) do if math.abs(f[1] - q.p.x) < 0.01 and math.abs(f[2] - q.p.y) < 0.01 then dup = true end end
                    if not dup then keep[#keep + 1] = rounded(q.p) end
                end
            end
        end
        u.dyn[fields.bankoff] = (#keep > 0) and C.encode(keep) or nil
    end
    if moved or sized then M.refit[id] = true end
end

local write

local function joints(id)
    local u     = Store.unit(id)
    local out   = {}
    local ok, d = pcall(jsonDecode, (u and fields.joints and u.dyn[fields.joints]) or "")
    if not (ok and type(d) == "table") then return out end
    for _, q in ipairs(d) do
        if type(q) == "table" and tonumber(q[1]) and tonumber(q[2]) and type(q[3]) == "string" then
            out[#out + 1] = {tonumber(q[1]), tonumber(q[2]), q[3], (q[4] == "one" or q[4] == "two") and q[4] or nil}
        end
    end
    return out
end

local function putJoints(id, list)
    Store.setDyn(id, fields.joints, (#list > 0) and C.encode(list) or nil)
end

local function lineOf(pid)
    return (Store.byPid(pid))
end

local function partners(ids)
    local out, seen = {}, {}
    local list      = {}
    for _, id in ipairs(ids) do list[#list + 1] = id end
    local k = 1
    while list[k] do
        local id = list[k]
        if not seen[id] then
            seen[id], out[#out + 1] = true, id
            if isLine(id) then
                for _, j in ipairs(joints(id)) do
                    local o = lineOf(j[3])
                    if o and not seen[o] then list[#list + 1] = o end
                end
            end
        end
        k = k + 1
    end
    return out
end

local function repoint(id, at, from, to)
    local list = joints(id)
    for _, j in ipairs(list) do
        if j[3] == from and math.abs(j[1] - at[1]) < 0.01 and math.abs(j[2] - at[2]) < 0.01 then
            if to then j[1], j[2], j[3] = to[1], to[2], to[3] or j[3] end
        end
    end
    if not to then
        local keep = {}
        for _, j in ipairs(list) do
            if not (j[3] == from and math.abs(j[1] - at[1]) < 0.01 and math.abs(j[2] - at[2]) < 0.01) then keep[#keep + 1] = j end
        end
        list = keep
    end
    putJoints(id, list)
end

local function relocate(id, at, to)
    local list = joints(id)
    for _, j in ipairs(list) do
        if math.abs(j[1] - at[1]) < 0.01 and math.abs(j[2] - at[2]) < 0.01 then j[1], j[2] = to[1], to[2] end
    end
    putJoints(id, list)
end

local function follow(id, old, nodes)
    if M.following or not fields.joints then return end
    local list = joints(id)
    if #list == 0 then return end
    local mine  = tostring(Store.unit(id).pid)
    local keep  = {}
    M.following = true
    for _, j in ipairs(list) do
        local i = onNode(j, old)
        local o = lineOf(j[3])
        if i and #old == #nodes and (nodes[i].p - old[i].p):length() > 1e-6 then
            local p  = nodes[i].p
            local to = rounded(p)
            if o then
                local pn = read(o)
                local k  = onNode(j, pn)
                if k then
                    pn[k].p = vec3(p)
                    write(o, pn)
                end
                relocate(o, j, to)
            end
            keep[#keep + 1] = {to[1], to[2], j[3], j[4]}
        elseif onNode(j, nodes) then
            keep[#keep + 1] = j
        elseif o then
            repoint(o, j, mine, nil)
        end
    end
    M.following = false
    putJoints(id, keep)
end

function write(id, nodes, only)
    if isLine(id) then
        if M.uniform and M.uniform(id) then
            local old, w = read(id), nil
            for i, q in ipairs(nodes) do
                if #old == #nodes and math.abs((old[i].w or 0) - (q.w or 0)) > 1e-4 then w = q.w end
            end
            w = w or (nodes[1] and nodes[1].w)
            for _, q in ipairs(nodes) do q.w = w end
        end
        if not M.applying then follow(id, read(id), nodes) end
        markFixed(id, nodes)
        local mesh = find(id):getClassName() == "MeshRoad"
        local list = {}
        for i, q in ipairs(nodes) do list[i] = flat(q, mesh) end
        Store.setNodes(id, list)
        return
    end
    local obj  = find(id)
    local mesh = obj:getClassName() == "MeshRoad"
    local cur  = read(id)
    local n    = #cur
    C.wrote()
    while n > #nodes do
        n = n - 1
        if mesh then editor.deleteMeshNode(obj, n) else editor.deleteRoadNode(id, n) end
        cur[n + 1] = nil
    end
    while n < #nodes do
        local q = nodes[n + 1]
        if mesh then
            editor.addMeshNode(id, {pos = q.p, width = q.w, depth = q.d, normal = q.n, index = lastIdx})
        else
            editor.addRoadNode(id, {pos = q.p, width = q.w, index = lastIdx})
        end
        n = n + 1
        cur[n] = copy(q)
    end
    for i, q in ipairs(nodes) do
        if (not only or only[i]) and not same(q, cur[i]) then
            editor.setNodePosition(obj, i - 1, q.p)
            editor.setNodeWidth(obj, i - 1, q.w)
            if mesh then
                editor.setNodeDepth(obj, i - 1, q.d)
                obj:setNodeNormal(i - 1, q.n)
            end
        end
    end
    if not mesh then editor.updateRoadVertices(obj) end
end

local function snap(id)
    local obj = find(id)
    if not obj then return false end
    if isLine(id) then
        local u   = Store.unit(id)
        local dyn = {}
        for k, v in pairs(u.dyn) do dyn[k] = v end
        for _, k in pairs(fields) do dyn[k] = dyn[k] or "" end
        local f = nil
        if u.fields then
            f = {}
            for k, v in pairs(u.fields) do f[k] = v end
        end
        return {cls = obj:getClassName(), nodes = read(id), dyn = dyn, line = true, lineFields = f, pid = u.pid, link = u.link and deepcopy(u.link) or nil, raw = deepcopy(u.nodes)}
    end
    local dyn = {}
    for _, k in ipairs(editor.getDynamicFields(id) or {}) do
        local v = editor.getFieldValue(id, k)
        if v ~= nil and v ~= "" then dyn[k] = tostring(v) end
    end
    for _, k in pairs(fields) do dyn[k] = dyn[k] or "" end
    return {cls = obj:getClassName(), nodes = read(id), dyn = dyn, fields = editor.copyFields(id), mat = C.objField(obj, "material")}
end

local function setDyn(id, dyn)
    if isLine(id) then
        for k, v in pairs(dyn) do
            if (Store.unit(id).dyn[k] or "") ~= v then Store.setDyn(id, k, v) end
        end
        return
    end
    local obj = find(id)
    for k, v in pairs(dyn) do
        if (C.objDyn(obj, k) or "") ~= v then
            C.wrote()
            editor.setDynamicFieldValue(id, k, v)
        end
    end
end

local function create(id, s)
    if s.line then
        local mesh      = s.cls == "MeshRoad"
        local list, dyn = {}, {}
        for i, q in ipairs(s.nodes) do list[i] = flat(q, mesh) end
        for k, v in pairs(s.dyn) do
            if v ~= "" then dyn[k] = v end
        end
        local f = nil
        if s.lineFields then
            f = {}
            for k, v in pairs(s.lineFields) do f[k] = v end
        end
        return Store.putLine({nodes = list, dyn = dyn, pid = s.pid, cls = (not mesh) and s.cls or nil, fields = f, link = s.link and deepcopy(s.link) or nil}, id)
    end
    if id then SimObject.setForcedId(id) end
    local list = {}
    for i, q in ipairs(s.nodes) do list[i] = {pos = q.p, width = q.w, depth = q.d, normal = q.n} end
    C.wrote()
    local nid = (s.cls == "MeshRoad") and editor.createMesh("MeshRoad", list, s.fields) or editor.createRoad(list, s.fields)
    local obj = find(nid)
    if s.mat and C.objField(obj, "material") ~= s.mat then obj:setField("material", 0, s.mat) end
    setDyn(nid, s.dyn)
    return nid
end

local function remove(id)
    C.wrote()
    if isLine(id) then
        Store.take(id)
    elseif kindOf(id) == "mesh" then
        editor.deleteMesh(id)
    else
        editor.deleteRoad(id)
    end
end

local function apply(state)
    M.applying = true
    for id, s in pairs(state) do
        if not s and find(id) then remove(id) end
    end
    for id, s in pairs(state) do
        if s then
            if not find(id) then create(id, s) end
            if s.raw then Store.setRaw(id, s.raw, s.link) else write(id, s.nodes) end
            if s.line then
                for k in pairs(Store.unit(id).dyn) do
                    if s.dyn[k] == nil then Store.setDyn(id, k, nil) end
                end
            end
            setDyn(id, s.dyn)
        end
    end
    M.applying = false
end

local function begin(ids)
    local b = {}
    for _, id in ipairs(partners(ids)) do b[id] = snap(id) end
    return b
end

local function finish(name, before, made)
    if M.settle then M.settle(before, made) end
    local after, moved = {}, false
    for id, s in pairs(before) do
        after[id] = snap(id)
        if not (s and after[id]) then
            moved = moved or (s ~= after[id])
        else
            moved = moved or #s.nodes ~= #after[id].nodes
            for i, q in ipairs(s.nodes) do moved = moved or not (after[id].nodes[i] and same(q, after[id].nodes[i])) end
            for k, v in pairs(after[id].dyn) do moved = moved or s.dyn[k] ~= v end
        end
    end
    for _, id in ipairs(made or {}) do
        before[id], after[id] = false, snap(id)
        moved                 = true
    end
    if not moved then return false end
    C.transaction(name, function()
        editor.history:commitAction(name, {b = before, a = after}, function(d) apply(d.b) end, function(d) apply(d.a) end, true)
        if M.changed then M.changed(before, after) end
    end)
    return true
end

local function record(name, ids, fn)
    local before    = begin(ids)
    local made, why = fn()
    if made == false then
        apply(before)
        return false, why
    end
    return finish(name, before, made), why
end

local function loopFix(nodes, was)
    if was and #nodes >= 3 then nodes[#nodes] = copy(nodes[1]) end
    return nodes
end

local function ptsOf(nodes)
    local t = {}
    for i, q in ipairs(nodes) do t[i] = q.p end
    return t
end

local function dropsOut(id, nodes, got)
    if not (fields.drops and isWalk(id)) then return got end
    local obj = find(id)
    local pts = ptsOf(nodes)
    for _, e in ipairs(P.parseDrops(C.objDyn(obj, fields.drops))) do
        got.drops[#got.drops + 1] = {e = e, q = P.pointAt(pts, e.at + P.dropValue(e, "shift"))}
    end
    for _, e in ipairs(fields.fixes and P.parseFixes(C.objDyn(obj, fields.fixes)) or {}) do got.fixes[#got.fixes + 1] = e end
    return got
end

local function dropsIn(list, got)
    if #got.drops + #got.fixes == 0 then return end
    for _, x in ipairs(list) do x.drops, x.fixes, x.pts = {}, {}, ptsOf(x.nodes) end
    local function nearest(q)
        local best, bd, bs = nil, math.huge, 0.0
        for _, x in ipairs(list) do
            local s, dist = P.project(x.pts, q, closed(x.nodes))
            if dist < bd then best, bd, bs = x, dist, s end
        end
        return best, bd, bs
    end
    for _, g in ipairs(got.drops) do
        local to, dist, s = nearest(g.q)
        if to and dist < to.nodes[1].w then
            g.e.at, g.e.shift       = s, nil
            to.drops[#to.drops + 1] = g.e
        end
    end
    for _, e in ipairs(got.fixes) do
        local to, dist = nearest(vec3(e.x, e.y, list[1].pts[1].z))
        if to and dist < to.nodes[1].w + 3.0 then to.fixes[#to.fixes + 1] = e end
    end
    for _, x in ipairs(list) do
        local dyn = {[fields.drops] = P.encodeDrops(x.drops)}
        if fields.fixes then dyn[fields.fixes] = P.encodeFixes(x.fixes) end
        setDyn(x.id, dyn)
        x.drops, x.fixes, x.pts = nil, nil, nil
    end
end

local function freshKey(key)
    local head = key and key:match("^(.+|[lr])|%d+$")
    if not head then return key end
    local top = 0
    for _, obj in ipairs(C.roads("DecalRoad")) do
        local k    = obj and C.objDyn(obj, fields.from)
        local h, n = (k or ""):match("^(.+|[lr])|(%d+)$")
        if h == head then top = math.max(top, tonumber(n)) end
    end
    return head .. "|" .. (top + 1)
end

local function splitAt(id, ks)
    local nodes = read(id)
    if closed(nodes) then return false, "a closed line can not be split: open it first" end
    table.sort(ks, function(a, b) return a > b end)
    local ok, seen = {}, {}
    for _, k in ipairs(ks) do
        if k > 1 and k < #nodes and not seen[k] then seen[k], ok[#ok + 1] = true, k end
    end
    if #ok == 0 then return false, "split at a node that is not an end" end
    local s    = snap(id)
    local got  = dropsOut(id, nodes, {drops = {}, fixes = {}})
    local made = {}
    local list = {}
    local last = #nodes
    for _, k in ipairs(ok) do
        local part = {}
        for i = k, last do part[#part + 1] = copy(nodes[i]) end
        local dyn = {}
        for key, v in pairs(s.dyn) do dyn[key] = v end
        if fields.from and dyn[fields.from] ~= "" then dyn[fields.from] = freshKey(dyn[fields.from]) end
        local nid = create(nil, {cls = s.cls, nodes = part, dyn = dyn, fields = s.fields, mat = s.mat, line = s.line, lineFields = s.lineFields, link = s.link})
        table.insert(made, 1, nid)
        table.insert(list, 1, {id = nid, nodes = part})
        last = k
    end
    local keep = {}
    for i = 1, last do keep[i] = nodes[i] end
    local was   = joints(id)
    M.following = true
    write(id, keep)
    M.following = false
    table.insert(list, 1, {id = id, nodes = keep})
    dropsIn(list, got)
    if isLine(id) and #was > 0 then
        local mine = tostring(Store.unit(id).pid)
        for _, part in ipairs(list) do
            local own = {}
            for _, j in ipairs(was) do
                if onNode(j, part.nodes) then
                    own[#own + 1] = j
                    local o = lineOf(j[3])
                    if o and part.id ~= id then repoint(o, j, mine, {j[1], j[2], tostring(Store.unit(part.id).pid)}) end
                end
            end
            putJoints(part.id, own)
        end
    end
    return made
end

local function ends(a, b)
    local best, bd = nil, math.huge
    for _, ea in ipairs({1, #a}) do
        for _, eb in ipairs({1, #b}) do
            local d = (a[ea].p - b[eb].p):length()
            if d < bd then best, bd = {ea, eb}, d end
        end
    end
    return best[1], best[2], bd
end

local function joinTwo(a, b)
    if a == b or kindOf(a) ~= kindOf(b) or isWalk(a) ~= isWalk(b) then return false, "only lines of the same kind can be joined" end
    local na, nb = read(a), read(b)
    if closed(na) or closed(nb) then return false, "a closed line can not be joined" end
    local ea, eb, d = ends(na, nb)
    local got       = dropsOut(b, nb, dropsOut(a, na, {drops = {}, fixes = {}}))
    local seq       = {}
    if eb ~= 1 then
        for i = #nb, 1, -1 do seq[#seq + 1] = copy(nb[i]) end
    else
        for i = 1, #nb do seq[#seq + 1] = copy(nb[i]) end
    end
    local out = {}
    if ea == #na then
        for i = 1, #na do out[#out + 1] = na[i] end
        for i = (d < loopTol) and 2 or 1, #seq do out[#out + 1] = seq[i] end
    else
        for i = #seq, (d < loopTol) and 2 or 1, -1 do out[#out + 1] = seq[i] end
        for i = 1, #na do out[#out + 1] = na[i] end
    end
    local moved = isLine(b) and joints(b) or {}
    local pb    = isLine(b) and tostring(Store.unit(b).pid)
    remove(b)
    M.following = true
    write(a, out)
    M.following = false
    dropsIn({{id = a, nodes = out}}, got)
    if #moved > 0 then
        local own, pa = joints(a), tostring(Store.unit(a).pid)
        for _, j in ipairs(moved) do
            local o = lineOf(j[3])
            if o == a then
                local keep = {}
                for _, q in ipairs(own) do
                    if q[3] ~= pb then keep[#keep + 1] = q end
                end
                own = keep
            else
                own[#own + 1] = j
                if o then repoint(o, j, pb, {j[1], j[2], pa}) end
            end
        end
        putJoints(a, own)
    end
    return true
end

local function join(ids)
    local why
    for i = 2, #ids do
        local ok, w = joinTwo(ids[1], ids[i])
        if not ok then why = w end
    end
    return {}, why
end

local function toggleLoop(ids)
    for _, id in ipairs(ids) do
        local nodes = read(id)
        if closed(nodes) then
            nodes[#nodes] = nil
            write(id, nodes)
        elseif #nodes >= 3 then
            nodes[#nodes + 1] = copy(nodes[1])
            write(id, nodes)
        end
    end
    return {}
end

local function insert(id, k, p)
    local nodes = read(id)
    local a, b  = nodes[k], nodes[k + 1]
    if not (a and b) then return false end
    local ab = C.flat(b.p - a.p)
    local t  = (ab:length() > 1e-9) and math.max(0.0, math.min(1.0, C.flat(p - a.p):dot(ab) / ab:dot(ab))) or 0.5
    local q  = {p = vec3(p), w = a.w + (b.w - a.w) * t}
    if a.d then
        q.d = a.d + (b.d - a.d) * t
        q.n = (a.n + (b.n - a.n) * t)
        q.n = (q.n:length() > 1e-9) and q.n:normalized() or vec3(0, 0, 1)
    end
    table.insert(nodes, k + 1, q)
    write(id, nodes)
    return {}
end

local function drop(id, set)
    local nodes = read(id)
    local loop  = closed(nodes)
    local keep  = {}
    local n     = loop and #nodes - 1 or #nodes
    for i = 1, n do
        if not set[i] then keep[#keep + 1] = nodes[i] end
    end
    if #keep < (loop and 3 or 2) then return false, loop and "a closed line keeps three nodes at least" or "a line keeps two nodes at least" end
    if loop then keep[#keep + 1] = copy(keep[1]) end
    write(id, keep)
    return {}
end

local function change(id, set, fn)
    local nodes = read(id)
    local loop  = closed(nodes)
    for i in pairs(set) do
        if nodes[i] then fn(nodes[i], i) end
    end
    write(id, loopFix(nodes, loop))
end

local function make(cls, nodes, dyn, lineFields)
    return create(nil, {line = true, cls = cls, nodes = nodes, dyn = dyn, lineFields = lineFields})
end

local function sharpen(id, set, on)
    local nodes = read(id)
    local loop  = closed(nodes)
    if fields.corner and isWalk(id) and Store.unit(id).dyn[fields.corner] == "sharp" then
        for _, q in ipairs(nodes) do q.s = true end
        setDyn(id, {[fields.corner] = ""})
    end
    local n = #nodes
    for i in pairs(set) do
        local q = nodes[i]
        if q then q.s = on or nil end
        for _, k in ipairs((q and q.l) and {i - 1, i + 1} or {}) do
            if loop and k < 1 then k = n - 1 elseif loop and k > n then k = 2 end
            local m = nodes[k]
            if m and m.l and m.l[2] ~= q.l[2] then m.s = on or nil end
        end
    end
    write(id, loopFix(nodes, loop))
end

local function configure(f)
    fields = {drops = f.drops, fixes = f.dropfix, from = f.from, curbdims = f.curbdims, corner = f.corner, auto = f.kindauto, fixed = f.kindfixed, bank = f.kindbank, bankoff = f.kindbankoff,
              joints = f.kindjoints}
end

M.refit     = {}
M.changed   = false
M.configure = configure
M.kindOf    = kindOf
M.isWalk    = isWalk
M.read      = read
M.write     = write
M.closed    = closed
M.copy      = copy
M.loopFix   = loopFix
M.begin     = begin
M.finish    = finish
M.record    = record
M.apply     = apply
M.splitAt   = splitAt
M.join      = join
M.toggle    = toggleLoop
M.insert    = insert
M.drop      = drop
M.change    = change
M.make      = make
M.sharpen   = sharpen
M.isLine    = isLine
M.joints    = joints
M.putJoints = putJoints
M.lineOf    = lineOf
M.partners  = partners
M.rounded   = rounded

return M
