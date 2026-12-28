-- =============================================================================
-- MaGE - an object of the objects tab while it is open: open, done, its file, its copies in the world, the ground under it
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local S  = require("editor/mage/modules/Shapes")
local C  = require("editor/mage/core/Common")
local Tx = require("editor/mage/core/Texture")
local BA = require("editor/mage/modules/BuildingArchitect")

local imgui = ui_imgui

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local liveName   = "mageObjLive"
local ghostName  = "mageObjGhost"
local liveEvery  = 0.1
local heavyTris  = 20000
local far        = 600.0
local groundFar  = 100.0
local groundAuto = 0.3
local groundBury = 0.05
local railAside  = 0.15
local watchEvery = 0.5
local pickMost   = 4

local faceName = {side = "side", top = "top", bottom = "bottom", inner = "inside", tread = "treads", riser = "risers", legs = "supports", beams = "beams", rail = "railing",
                  frame = "frame"}

-- =============================================================================
-- STATE
-- =============================================================================

local E  = nil
local st = {obj = nil, copy = nil, frame = nil, session = 0, piece = nil, level = nil, hub = "shape", face = nil, draw = nil, stage = 0, pts = nil,
            plane = nil, push = nil, drag = nil, lock = nil, iso = false, check = false, last = nil, live = nil,
            built = nil, seen = nil, target = nil, dirty = false, gizmo = true, above = false, brush = nil, copiesCache = nil,
            watch = {}, watchAt = 0, refitNew = {}, fitted = {}, watchFile = {}, touched = {}}
local Ob = {}

-- =============================================================================
-- THE OBJECT
-- =============================================================================

local function plain(v)
    return {x = v.x, y = v.y, z = v.z}
end

local function say(s)
    E.say(s)
end

local function lk(s)
    return E.lookup(s)
end

local function tr(...)
    return E.tr(...)
end

local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not same(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

local function frameOfId(id)
    local obj = scenetree.findObjectById(id)
    if not obj then return nil end
    local t = obj:getTransform()
    local s = obj:getScale()
    return {p = vec3(t:getColumn(3)), x = vec3(t:getColumn(0)):normalized(), y = vec3(t:getColumn(1)):normalized(), z = vec3(t:getColumn(2)):normalized(), s = s.x}
end

local function plainFrame(p)
    return {p = vec3(p.x, p.y, p.z), x = vec3(1, 0, 0), y = vec3(0, 1, 0), z = vec3(0, 0, 1), s = 1.0}
end

local function W(q)
    local f = st.frame
    return f.p + f.x * (q.x * f.s) + f.y * (q.y * f.s) + f.z * (q.z * f.s)
end

local function Wd(d)
    local f = st.frame
    return f.x * d.x + f.y * d.y + f.z * d.z
end

local function spot()
    local pos, fwd = core_camera.getPosition(), core_camera.getForward()
    local d        = E.town.castPast(pos, fwd, far)
    local p        = d and (pos + fwd * math.min(d, 40.0)) or (pos + fwd * 8.0)
    return vec3(p.x, p.y, p.z)
end

local function copiesAll()
    local c = st.copiesCache
    if c and c.world == C.world() then return c.list end
    local names = scenetree.findClassObjects("TSStatic") or {}
    local list  = {}
    if c and c.count == #names and c.level == editor.getLevelPath() then
        for _, e in ipairs(c.list) do
            local obj = scenetree.findObjectById(e.id)
            local id  = obj and S.ownerOf(obj:getField("shapeName", 0))
            if id then list[#list + 1] = {id = e.id, of = id, file = C.lead(obj:getField("shapeName", 0))} end
        end
    else
        for _, nm in ipairs(names) do
            local obj = scenetree.findObject(nm)
            local id  = obj and S.ownerOf(obj:getField("shapeName", 0))
            if id then list[#list + 1] = {id = obj:getID(), of = id, file = C.lead(obj:getField("shapeName", 0))} end
        end
    end
    st.copiesCache = {world = C.world(), list = list, count = #names, level = editor.getLevelPath()}
    return list
end

local function copiesOf(id)
    local out = {}
    for _, c in ipairs(copiesAll()) do
        if c.of == id then out[#out + 1] = c.id end
    end
    return out
end

local function nameTaken(name, id)
    for _, o in ipairs(S.mapList()) do
        if o.id ~= id and o.name == name then return true end
    end
    return false
end

local function uniqueName(name, id)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then name = tr("object %d", #S.mapList() + 1) end
    if not nameTaken(name, id) then return name end
    local base = name:gsub("%s+%d+$", "")
    local n    = 2
    while nameTaken(base .. " " .. n, id) do n = n + 1 end
    return base .. " " .. n
end

local function findObj(id)
    local o = S.mapFind(id)
    if o then return o, "map" end
    o = S.libFind(id)
    if o then return o, "lib" end
    return nil
end

local function groundUnder(w)
    local d = castRayStatic(w + vec3(0, 0, 0.05), vec3(0, 0, -1), groundFar)
    return d and (w.z + 0.05 - d) or nil
end

local function legsDown(obj)
    for _, p in ipairs(obj.pieces) do
        if p.kind == "body" and p.legs and p.legs.down == "ground" then return true end
        if p.kind == "bar" and p.railing and p.railing.down == "ground" then return true end
    end
    return false
end

function Ob.legGround(f, size)
    local off = size * 0.75 + 0.05
    return function(top)
        local w = f.p + f.x * (top.x * f.s) + f.y * (top.y * f.s) + f.z * (top.z * f.s)
        local g = groundUnder(w + (f.x + f.y):normalized() * off)
        if not g then return nil end
        return math.max(0.05, (w.z - g + groundBury) / f.s)
    end
end

function Ob.railGround(f)
    return function(q)
        local w = f.p + f.x * (q.x * f.s) + f.y * (q.y * f.s) + f.z * (q.z * f.s)
        local a = w + (f.x + f.y):normalized() * railAside
        local t = core_terrain.getTerrainHeight(a)
        local g = groundUnder((t and t > a.z) and vec3(a.x, a.y, t) or a)
        if not g then return nil end
        return (w.z - g) / f.s
    end
end

function Ob.railDrops(p, f)
    local fn, drops = Ob.railGround(f), {}
    for i, q in ipairs(S.railSpots(p)) do drops[i] = fn(q) or 0.0 end
    return drops
end

function Ob.legLens(p, f)
    local l = p.legs
    if not (l and l.down == "ground") then return nil end
    local O, u, v, n = S.frameOf(p)
    local h0         = S.legTop(p)
    local lens       = {}
    for i, q in ipairs(S.legSpots(p)) do lens[i] = Ob.legGround(f, S.legOwn(l, i).size)(O + u * q[1] + v * q[2] + n * h0) or l.len end
    return lens
end

local function setSteps(q, width, depth)
    local a, b, d = q.pts[1], q.pts[2], q.pts[4]
    local w0      = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
    local l0      = math.sqrt((d[1] - a[1]) ^ 2 + (d[2] - a[2]) ^ 2)
    if w0 < 1e-6 or l0 < 1e-6 then return end
    local sx, sy = (b[1] - a[1]) / w0, (b[2] - a[2]) / w0
    local bx, by = (d[1] - a[1]) / l0, (d[2] - a[2]) / l0
    if depth then q.fit = nil end
    width, depth = width or w0, depth or l0
    q.pts        = {{a[1], a[2]}, {a[1] + sx * width, a[2] + sy * width}, {a[1] + sx * width + bx * depth, a[2] + sy * width + by * depth}, {a[1] + bx * depth, a[2] + by * depth}}
end

local function dragging()
    return (st.cvd or st.drag or st.push or (st.giz and st.giz.drag)) and true or false
end

local function built()
    if st.built then return st.built end
    local last = st.lastBuilt
    if last and dragging() and (last.tris > heavyTris or os.clock() - last.at < liveEvery) then return last end
    for _, q in ipairs(st.obj.pieces) do
        for k, v in pairs(q.tex) do
            local e = BA.ensure(v)
            if e ~= v then q.tex[k] = e end
        end
        if q.kind == "steps" and q.fit then
            local S0 = S.stairsOf(q)
            if S0 then setSteps(q, nil, S0.L) q.fit = true end
        end
    end
    local ground, rail = nil, nil
    if legsDown(st.obj) then
        local f = st.frame
        ground  = function(top, l) return Ob.legGround(f, l.size)(top) end
        rail    = Ob.railGround(f)
    end
    Tx.thinned()
    local meshes, list = S.build(st.obj, {check = st.check, only = st.iso and st.piece or nil, shift = st.frame.p, ground = ground, railGround = rail})
    if Tx.thinned() > 0 then say("the texture is too small for an object this big: it is not cut cell by cell. make the texture bigger") end
    st.built     = {meshes = meshes, list = list, tris = S.tris(S.shownOf(meshes)), at = os.clock(), bounds = S.boundsOf(S.shownOf(meshes))}
    st.lastBuilt = st.built
    return st.built
end

local function dropLive()
    for _, name in ipairs({liveName, liveName .. "2"}) do
        local o = scenetree.findObject(name)
        if o then o:delete() end
    end
    st.live, st.liveOld, st.liveName = nil, nil, nil
end

local function liveMesh(name, meshes, f)
    local list = {}
    for _, sm in ipairs(meshes) do
        if sm.kind ~= "collision" then
            local verts, normals = {}, {}
            for i, q in ipairs(sm.verts) do verts[i] = plain(f.x * (q.x * f.s) + f.y * (q.y * f.s) + f.z * (q.z * f.s)) end
            for i, n in ipairs(sm.normals) do normals[i] = plain(f.x * n.x + f.y * n.y + f.z * n.z) end
            list[#list + 1] = {verts = verts, normals = normals, uvs = sm.uvs, faces = sm.faces, material = E.preview.plainMat(sm.material)}
        end
    end
    if #list == 0 then return nil end
    local o = createObject('ProceduralMesh')
    o:setPosition(f.p)
    o.canSave = false
    o:registerObject(name)
    o:setField('collisionType', 0, 'None')
    scenetree.MissionGroup:add(o.obj)
    o:createMesh({list})
    return o
end

local function showLive()
    if not st.obj then return dropLive() end
    local old = st.liveOld
    if old then
        old.wait = old.wait - 1
        if old.wait <= 0 then
            local o = scenetree.findObject(old.name)
            if o then o:delete() end
            st.liveOld = nil
        end
    end
    local b = built()
    if st.live == b then return end
    if st.liveOld then return end
    local name = (st.liveName == liveName) and (liveName .. "2") or liveName
    if st.liveName and scenetree.findObject(st.liveName) then st.liveOld = {name = st.liveName, wait = 2} end
    if not liveMesh(name, b.meshes, st.frame) then return end
    st.live, st.liveName, st.liveAt = b, name, vec3(st.frame.p)
end

local function changed()
    st.built, st.dirty = nil, true
end

local function apply(sid, obj)
    if st.session ~= sid or not st.obj then return end
    st.obj, st.built, st.dirty       = deepcopy(obj), nil, true
    st.push, st.drag, st.cvd, st.giz = nil, nil, nil, nil
    if st.piece and not S.pieceOf(st.obj, st.piece) then st.piece, st.level = nil, nil end
end

local function step(before, name)
    local d = {sid = st.session, before = before, after = deepcopy(st.obj)}
    editor.history:commitAction(name or "MageObjectStep", d, function(x) apply(x.sid, x.before) end, function(x) apply(x.sid, x.after) end)
end

local function change(fn, name)
    local before = deepcopy(st.obj)
    fn(st.obj)
    changed()
    step(before, name)
end

local function hideCopy(on)
    local o = st.copy and scenetree.findObjectById(st.copy)
    if o then o.hidden = on end
end

local function showAllCopies()
    for _, c in ipairs(copiesAll()) do
        local o = scenetree.findObjectById(c.id)
        if o and o.hidden and c.id ~= st.copy then o.hidden = false end
    end
end

local function open(obj, copy, at)
    if st.obj then hideCopy(false) end
    st.session                                              = st.session + 1
    st.obj                                                  = S.cleanObject(deepcopy(obj))
    st.copy                                                 = copy
    st.frame                                                = copy and frameOfId(copy) or plainFrame(at or spot())
    st.piece, st.level, st.face                             = nil, nil, nil
    st.cvd, st.hot                                          = nil, nil
    st.split                                                = nil
    st.built, st.dirty, st.push, st.drag, st.draw, st.stage = nil, false, nil, nil, nil, 0
    st.target                                               = nil
    st.doneCard, st.follow, st.starter                      = nil, nil, nil
    st.liveMoved                                            = nil
    if #st.obj.pieces == 1 then st.piece = st.obj.pieces[1].id end
    hideCopy(true)
    editor.clearObjectSelection()
    E.chooseClear()
end

local function close()
    hideCopy(false)
    dropLive()
    st.session                                    = st.session + 1
    st.obj, st.copy, st.frame, st.piece, st.level = nil, nil, nil, nil, nil
    st.push, st.drag, st.draw, st.stage, st.dirty = nil, nil, nil, 0, false
    st.target                                     = nil
end

local function newObject(at)
    local obj       = S.newObject(uniqueName(tr("object %d", #S.mapList() + 1)))
    local keep, kst = st.draw, st.starter
    open(obj, nil, at)
    st.draw, st.starter = keep, kst
    st.dirty            = true
    return st.obj
end

local function writeDae(obj)
    local ex = S.export(obj)
    if not ex then return nil, "the object has no faces yet" end
    local mr   = E.geometry.mr
    local lod  = ex.far and {near = mr.lodSizes.near, far = mr.lodSizes.far, null = mr.lodSizes.null, farEntries = {{road = {name = obj.name .. "_far"}, meshes = ex.far.meshes, keepNormals = true, noCol = true}}} or nil
    local xml  = mr.buildDae({{road = {name = obj.name}, meshes = ex.entry.meshes, keepNormals = true, noCol = ex.entry.noCol}}, vec3(0, 0, 0), lod)
    local file = S.fileOf(obj, obj.rev)
    if not file then return nil, "open a map first" end
    if not mr.writeChecked(file, xml) then return nil, tr("could not write %s", file) end
    for _, sm in ipairs(ex.entry.meshes) do E.preview.needMat(sm.material, true) end
    return file, ex
end

local function setPositions(list)
    for _, e in ipairs(list) do
        local o = scenetree.findObjectById(e.id)
        if o then o:setPosition(vec3(e.p[1], e.p[2], e.p[3])) end
    end
end

local function placeCopy(d)
    E.geometry.mr.placeStatic(d.file, d.name, vec3(d.at[1], d.at[2], d.at[3]))
    local o = scenetree.findObject(d.name)
    if o and d.rot then
        local m = QuatF(d.rot[1], d.rot[2], d.rot[3], d.rot[4]):getMatrix()
        m:setPosition(vec3(d.at[1], d.at[2], d.at[3]))
        o:setTransform(m)
    end
    st.copiesCache = nil
end

local function unplace(d)
    local o = scenetree.findObject(d.name)
    if o then o:delete() end
    st.copiesCache = nil
end

local function dropGhost()
    local o = scenetree.findObject(ghostName)
    if o then o:delete() end
    st.placing = nil
end

local function pinOn(target, file)
    local c = E.windowUi.read(target.fid)
    if not c then return false end
    local m = c.mods.objects
    m.pins  = m.pins or {}
    m.pins[#m.pins + 1] = {u = target.pin.u, v = target.pin.v, z = target.pin.z, dae = file}
    E.writeField(target.fid, E.field("windows"), E.window.encode(c))
    return true
end

local function grounded(obj)
    for _, p in ipairs(obj.pieces) do
        if p.kind == "bar" and p.railing and p.railing.down == "ground" then
            p.railing.drops = Ob.railDrops(p, st.frame)
        elseif p.kind == "body" and p.legs then
            p.legs.lens = Ob.legLens(p, st.frame)
        elseif p.kind == "body" and p.ground ~= false then
            local O, u, v, n = S.frameOf(p)
            local lowest, gz = math.huge, math.huge
            if math.abs(Wd(n):normalized().z) > 0.99 then
                local h0 = p.rings[1].h - (p.drop or 0.0)
                for _, q in ipairs(p.pts) do
                    local w = W(O + u * q[1] + v * q[2] + n * h0)
                    lowest  = math.min(lowest, w.z)
                    local g = groundUnder(w)
                    if g then gz = math.min(gz, g) end
                end
            end
            local gap = lowest - gz
            if gz < math.huge and gap > 1e-3 and (p.ground == true or gap < groundAuto) then
                p.drop = (gap + groundBury) / st.frame.s
            elseif p.ground == nil then
                p.drop = nil
            end
        end
    end
end

function Ob.doneOne(quiet)
    local obj = st.obj
    if not obj then return end
    if #obj.pieces == 0 then
        close()
        say("nothing was drawn, nothing was made")
        return
    end
    grounded(obj)
    obj.name  = uniqueName(obj.name, obj.id)
    local was = S.mapFind(obj.id)
    local old = (was and was.file) or obj.file
    obj.rev   = math.max(obj.rev, was and was.rev or 0) + 1
    while S.fileOf(obj, obj.rev) and FS:fileExists(S.fileOf(obj, obj.rev)) do obj.rev = obj.rev + 1 end
    if st.target then obj.zero = {x = "middle", y = "back", z = "bottom"} end
    local file, ex = writeDae(obj)
    if not file then
        obj.rev = obj.rev - 1
        say(ex)
        return
    end
    local zero = ex.zero
    local rec  = deepcopy(obj)
    rec.file   = file
    for _, p in ipairs(rec.pieces) do
        if p.kind == "bar" then
            for i, q in ipairs(p.path) do p.path[i] = {x = q.x - zero.x, y = q.y - zero.y, z = q.z - zero.z} end
        else
            p.o = {x = p.o.x - zero.x, y = p.o.y - zero.y, z = p.o.z - zero.z}
        end
        if p.rep and p.rep.path then
            for i, q in ipairs(p.rep.path) do p.rep.path[i] = {x = q.x - zero.x, y = q.y - zero.y, z = q.z - zero.z} end
        end
        if p.rep and p.rep.axis then p.rep.axis = {x = p.rep.axis.x - zero.x, y = p.rep.axis.y - zero.y, z = p.rep.axis.z - zero.z} end
    end
    local ids = copiesOf(obj.id)
    if st.split and st.copy and #ids == 0 then ids = {st.copy} end
    local moves, back = {}, {}
    for _, id in ipairs(ids) do
        local f = frameOfId(id)
        local q = f.p + (f.x * zero.x + f.y * zero.y + f.z * zero.z) * f.s
        moves[#moves + 1] = {id = id, p = {q.x, q.y, q.z}}
        back[#back + 1]   = {id = id, p = {f.p.x, f.p.y, f.p.z}}
    end
    local target = st.target
    if target then
        local unit = E.preview.collectUnits({target.fid}).paths[1]
        if unit then E.preview.buildUnit(unit) end
        local ff = E.ornament.floorFrame(target.fid)
        if not ff then
            say("this wall has no building frame yet: render the building once, then try again")
            return
        end
        local f    = st.frame
        local at   = f.p + (f.x * zero.x + f.y * zero.y + f.z * zero.z) * f.s
        local rel  = at - ff.o
        target.pin = {u = rel:dot(ff.ax), v = rel:dot(vec3(-ff.ax.y, ff.ax.x, 0)), z = at.z - ff.o.z}
    end
    local before = was and deepcopy(was) or nil
    local placed = nil
    local made   = 0
    C.transaction("MageObject", function()
        editor.history:commitAction("MageObjectData", {before = before, after = deepcopy(rec)}, function(d)
            if d.before then S.mapPut(d.before) else S.mapDrop(d.after.id) end
            st.copiesCache = nil
        end, function(d)
            S.mapPut(d.after)
            st.copiesCache = nil
        end)
        if #ids > 0 then
            C.setFieldWithUndo(ids, "shapeName", file)
            editor.history:commitAction("MageObjectMove", {go = moves, back = back}, function(d) setPositions(d.back) end, function(d) setPositions(d.go) end)
        end
        if old and old ~= file then made = E.building.swapModel(old, file) end
        if target then
            pinOn(target, file)
        elseif #ids == 0 then
            local stem, n = "mageObj_" .. obj.id .. "_", 1
            while scenetree.findObject(stem .. n) do n = n + 1 end
            local f = st.frame
            local q = f.p + (f.x * zero.x + f.y * zero.y + f.z * zero.z) * f.s
            placed  = {file = file, name = stem .. n, at = {q.x, q.y, q.z}}
            editor.history:commitAction("MageObjectPlace", placed, unplace, placeCopy)
        end
    end)
    if obj.mine and old then
        local lib = E.objects()
        lib.remove(old)
        lib.add(file, "custom", obj.name, {anchor = "wall", at = "on"})
    end
    local id = obj.id
    close()
    E.dirty()
    st.copiesCache = nil
    if not quiet then
        st.doneCard = {id = id, name = rec.name, copies = math.max(1, #ids)}
    end
    if placed then
        local o = scenetree.findObject(placed.name)
        if o then
            editor.selectObjects({o:getID()})
            st.seen = o:getID()
        end
    end
    say(target and tr("%s is on the building: it moves and goes with it (one undo step)", rec.name)
        or tr("%s done: %d copies in the world, %d walls and buildings (one undo step)", rec.name, math.max(1, #ids), made))
    return id, rec
end

local function done(quiet)
    local id = nil
    C.transaction("MageObject", function()
        local rec = nil
        id, rec   = Ob.doneOne(quiet)
        if id and M.after then M.after(rec) end
    end)
    return id
end

local function cancel()
    close()
    say("the changes were dropped")
end

local function remove(id)
    local rec = S.mapFind(id)
    local ids = copiesOf(id)
    C.transaction("MageObjectDelete", function()
        for _, cid in ipairs(ids) do
            local o = scenetree.findObjectById(cid)
            if o then C.deleteWithUndo(cid) end
        end
        if rec then
            editor.history:commitAction("MageObjectData", {before = deepcopy(rec)}, function(d) S.mapPut(d.before) st.copiesCache = nil end,
                                        function(d) S.mapDrop(d.before.id) st.copiesCache = nil end)
        end
    end)
    close()
    E.dirty()
    st.copiesCache = nil
    say(tr("deleted, with its %d copies (one undo step)", #ids))
end

local function toLibrary()
    if not st.obj then return end
    local ok = S.libPut(st.obj)
    say(ok and tr("%s is in the library: it can be used in every map", st.obj.name) or tr("could not write %s", S.libFile))
end

local function cur()
    return st.obj and st.piece and S.pieceOf(st.obj, st.piece) or nil
end

function Ob.yawMatrix(p, x)
    local a = math.atan2(x.y, x.x)
    local m = QuatF(0.0, 0.0, math.sin(a / 2.0), math.cos(a / 2.0)):getMatrix()
    m:setPosition(p)
    return m
end

function Ob.setCopy(id, p, x)
    local o = scenetree.findObjectById(id)
    if not o then return end
    if st.watch[id] == nil then st.watch[id], st.watchFile[id] = Ob.keyOf(frameOfId(id)), o:getField("shapeName", 0) end
    st.touched[id] = true
    o:setTransform(Ob.yawMatrix(vec3(p[1], p[2], p[3]), vec3(x[1], x[2], x[3])))
    st.copiesCache = nil
    if st.copy == id and st.obj then
        st.frame, st.built = frameOfId(id), nil
    end
end

function Ob.moveTo(p, x)
    x = vec3(x.x, x.y, 0.0)
    if x:length() < 1e-6 then x = vec3(st.frame.x.x, st.frame.x.y, 0.0) end
    x = x:normalized()
    if st.copy then
        local f = frameOfId(st.copy)
        local d = {id = st.copy, from = {f.p.x, f.p.y, f.p.z}, fromX = {f.x.x, f.x.y, f.x.z}, to = {p.x, p.y, p.z}, toX = {x.x, x.y, x.z}}
        editor.history:commitAction("MageObjectMoveCopy", d, function(q) Ob.setCopy(q.id, q.from, q.fromX) end, function(q) Ob.setCopy(q.id, q.to, q.toX) end)
        Ob.setCopy(d.id, d.to, d.toX)
    else
        st.frame = {p = vec3(p), x = x, y = vec3(-x.y, x.x, 0.0), z = vec3(0, 0, 1), s = st.frame.s}
    end
    st.built, st.live = nil, nil
end

function Ob.dropCopy()
    local id   = st.obj and st.copy
    local name = id and st.obj.name
    if not (id and scenetree.findObjectById(id)) then return false end
    close()
    st.chosen = nil
    C.deleteWithUndo(id)
    st.copiesCache = nil
    say(tr("%s: this copy was deleted (ctrl+z brings it back)", name))
    return true
end

function Ob.liveWatch()
    if not (st.obj and st.liveName) or st.follow or imgui.IsMouseDown(0) then return end
    local o = scenetree.findObject(st.liveName)
    if o and o == st.liveMoved then return end
    if not o then
        local name = st.obj.name
        if not Ob.dropCopy() then
            close()
            say(tr("%s: the new object was dropped", name))
        end
        return
    end
    local t  = o:getTransform()
    local p  = vec3(t:getColumn(3))
    local x  = vec3(t:getColumn(0))
    local at = st.liveAt or st.frame.p
    if (p - at):length() < 1e-4 and math.abs(x.x - 1.0) < 1e-5 then return end
    local fx     = st.frame.x
    local name   = st.obj.name
    st.liveMoved = o
    if st.copy and legsDown(st.obj) then
        Ob.moveTo(p, vec3(x.x * fx.x - x.y * fx.y, x.y * fx.x + x.x * fx.y, 0.0))
        st.dirty   = true
        local hub  = st.hub
        local back = M.release()
        M.reopen(back)
        st.hub = hub
        return say(tr("%s moved, and its supports fit the ground here (ctrl+z twice takes it back)", name))
    end
    Ob.moveTo(p, vec3(x.x * fx.x - x.y * fx.y, x.y * fx.x + x.x * fx.y, 0.0))
    say(tr("%s moved (ctrl+z takes it back)", name))
end

function Ob.keyOf(f)
    return string.format("%.2f %.2f %.2f %.3f %.3f", f.p.x, f.p.y, f.p.z, f.x.x, f.x.y)
end

function Ob.ownCopy(rec)
    local own                   = deepcopy(rec)
    own.id                      = S.newObject("x").id
    own.name                    = uniqueName(rec.name, own.id)
    own.rev, own.file, own.mine = 1, nil, nil
    local file                  = writeDae(own)
    if not file then return nil end
    own.file = file
    S.mapPut(own)
    return own
end

function Ob.refit(rec, id, k)
    local o      = scenetree.findObjectById(id)
    local before = o and o:getField("shapeName", 0)
    local sel    = editor.selection and editor.selection.object
    open(rec, id)
    done(true)
    if sel then editor.selectObjects(sel) end
    local f  = frameOfId(id)
    local k2 = f and Ob.keyOf(f) or k
    st.fitted[id]    = {from = k, fileBefore = before, to = k2, fileAfter = o and o:getField("shapeName", 0)}
    st.watch[id]     = k2
    st.watchFile[id] = st.fitted[id].fileAfter
end

function Ob.watchLegs()
    local sel = {}
    for _, id in ipairs(editor.selection and editor.selection.object or {}) do
        if id >= 0 then sel[id] = true end
    end
    for id in pairs(sel) do
        local o = st.watch[id] == nil and scenetree.findObjectById(id)
        if o and S.ownerOf(o:getField("shapeName", 0)) then st.watch[id], st.watchFile[id] = Ob.keyOf(frameOfId(id)), o:getField("shapeName", 0) end
    end
    if st.obj or st.placing or imgui.IsMouseDown(0) or os.clock() - st.watchAt < watchEvery then return end
    st.watchAt = os.clock()
    local any  = false
    for _, o in ipairs(S.mapList()) do any = any or legsDown(o) end
    if not any then return end
    local seen, touched      = {}, st.touched
    local all                = st.watchHist ~= C.histKey()
    st.touched, st.watchHist = {}, C.histKey()
    for _, c in ipairs(copiesAll()) do
        local rec = (all or sel[c.id] or touched[c.id] or st.refitNew[c.of]) and S.mapFind(c.of)
        local f   = rec and rec.file and legsDown(rec) and frameOfId(c.id)
        if f then
            local k       = Ob.keyOf(f)
            local was     = st.watch[c.id]
            local fit     = st.fitted[c.id]
            local file    = scenetree.findObjectById(c.id):getField("shapeName", 0)
            local wasFile = st.watchFile[c.id]
            st.watch[c.id]     = k
            st.watchFile[c.id] = file
            seen[c.id]         = true
            local back  = fit and ((k == fit.from and file == fit.fileBefore) or (k == fit.to and file == fit.fileAfter))
            local moved = was and was ~= k and not back and (wasFile == nil or wasFile == file)
            if (st.refitNew[c.of] or moved) and #copiesOf(c.of) == 1 then
                st.refitNew[c.of] = nil
                Ob.refit(rec, c.id, k)
                say(tr("%s: the supports fit the ground here (ctrl+z takes it back)", rec.name))
                return
            end
        end
    end
    for id in pairs(st.watch) do
        if all and not seen[id] then st.watch[id], st.fitted[id], st.watchFile[id] = nil, nil, nil end
    end
end

function Ob.groundSpots(rec, f)
    local out  = {}
    local diag = (f.x + f.y):normalized()
    local function add(w, off, up)
        local a = w + diag * off
        local t = core_terrain.getTerrainHeight(vec3(a.x, a.y, 0))
        local g = groundUnder((up and t and t > a.z) and vec3(a.x, a.y, t) or a)
        out[#out + 1] = {t = (t and t > -1e6) and t or nil, g = g}
    end
    for _, p in ipairs(rec.pieces) do
        if p.kind == "body" and p.legs and p.legs.down == "ground" then
            local O, u, v, n = S.frameOf(p)
            local h0         = S.legTop(p)
            for i, q in ipairs(S.legSpots(p)) do
                local top = O + u * q[1] + v * q[2] + n * h0
                add(f.p + f.x * (top.x * f.s) + f.y * (top.y * f.s) + f.z * (top.z * f.s), S.legOwn(p.legs, i).size * 0.75 + 0.05)
            end
        elseif p.kind == "bar" and p.railing and p.railing.down == "ground" then
            for _, q in ipairs(S.railSpots(p)) do add(f.p + f.x * (q.x * f.s) + f.y * (q.y * f.s) + f.z * (q.z * f.s), railAside, true) end
        end
    end
    return out
end

function Ob.groundSig(rec, f)
    local parts = {}
    for i, e in ipairs(Ob.groundSpots(rec, f)) do
        if not (e.t and e.g) or e.g < e.t - Ob.onGround[1] or e.g > e.t + Ob.onGround[2] then return nil end
        parts[i] = string.format("%.2f", e.g)
    end
    return table.concat(parts, ";")
end

Ob.onGround = {0.1, 0.6}

function M.groundFit(base)
    local n, seen = 0, {}
    for _, c in ipairs(copiesAll()) do
        local rec = S.mapFind(c.of)
        local o   = scenetree.findObjectById(c.id)
        local f   = rec and rec.file and legsDown(rec) and frameOfId(c.id)
        if f and o then
            local name = o:getName() or tostring(c.id)
            local k    = Ob.keyOf(f)
            local sig  = Ob.groundSig(rec, f)
            local was  = base[name]
            seen[name] = true
            local own = sig and was and was.k == k and was.sig ~= sig and (#copiesOf(c.of) == 1 and rec or Ob.ownCopy(rec))
            if own then
                if own ~= rec then
                    C.setFieldWithUndo({c.id}, "shapeName", own.file)
                    st.copiesCache = nil
                end
                Ob.refit(own, c.id, k)
                n   = n + 1
                f   = frameOfId(c.id)
                rec = S.mapFind(own.id)
                k   = f and Ob.keyOf(f) or k
                sig = f and rec and Ob.groundSig(rec, f) or sig
            end
            base[name] = sig and {k = k, sig = sig} or nil
        end
    end
    for name in pairs(base) do if not seen[name] then base[name] = nil end end
    return n
end

local function reset()
    dropGhost()
    if st.obj then close() end
    st.copiesCache = nil
    S.reload()
    showAllCopies()
end

function Ob.pickSurfaces(rec)
    st.pickSurf = st.pickSurf or {}
    local c     = st.pickSurf[rec.id]
    if not (c and c.rev == rec.rev and c.file == rec.file) then
        c                   = {rev = rec.rev, file = rec.file, list = S.surfaces(rec)}
        st.pickSurf[rec.id] = c
    end
    return c.list
end

function Ob.pickBox(s, near, reach)
    local lo, hi = vec3(math.huge, math.huge, math.huge), vec3(-math.huge, -math.huge, -math.huge)
    for _, q in ipairs(s.verts) do
        if not near or (q.x - near.x) ^ 2 + (q.y - near.y) ^ 2 <= reach * reach then
            lo = vec3(math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z))
            hi = vec3(math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z))
        end
    end
    return lo, hi
end

Ob.grids = setmetatable({}, {__mode = "k"})

function Ob.near(ray, dist)
    local all = copiesAll()
    local g   = Ob.grids[all]
    if not g then
        g = C.newGrid(32)
        for k, c in ipairs(all) do
            local obj = scenetree.findObjectById(c.id)
            if obj then
                local b              = obj:getObjBox()
                local f              = frameOfId(c.id)
                local lo, hi         = b.minExtents, b.maxExtents
                local ax, ay, bx, by = math.huge, math.huge, -math.huge, -math.huge
                for i = 0, 7 do
                    local q        = vec3((i % 2 == 0) and lo.x or hi.x, (math.floor(i / 2) % 2 == 0) and lo.y or hi.y, (i < 4) and lo.z or hi.z)
                    local w        = f.p + (f.x * q.x + f.y * q.y + f.z * q.z) * f.s
                    ax, ay, bx, by = math.min(ax, w.x), math.min(ay, w.y), math.max(bx, w.x), math.max(by, w.y)
                end
                if ax <= bx then C.gridAdd(g, k, ax - 0.1, ay - 0.1, bx + 0.1, by + 0.1) end
            end
        end
        Ob.grids[all] = g
    end
    local near = C.gridRay(g, ray.pos, ray.dir, dist)
    table.sort(near)
    for k, i in ipairs(near) do near[k] = all[i] end
    return near
end

local function pick(ray, dist)
    local list = {}
    for _, c in ipairs(Ob.near(ray, dist)) do
        local obj = scenetree.findObjectById(c.id)
        local rec = obj and not (st.copy == c.id and st.obj) and findObj(c.of)
        if rec then
            local b      = obj:getObjBox()
            local f      = frameOfId(c.id)
            local lo, hi = b.minExtents, b.maxExtents
            local P      = ray.pos - f.p
            local o      = vec3(P:dot(f.x), P:dot(f.y), P:dot(f.z)) / f.s
            local d      = vec3(ray.dir:dot(f.x), ray.dir:dot(f.y), ray.dir:dot(f.z))
            local t0, t1 = 0.0, math.huge
            local ok     = true
            for _, a in ipairs({"x", "y", "z"}) do
                if math.abs(d[a]) < 1e-12 then
                    if o[a] < lo[a] or o[a] > hi[a] then ok = false end
                else
                    local u, v = (lo[a] - o[a]) / d[a], (hi[a] - o[a]) / d[a]
                    if u > v then u, v = v, u end
                    t0, t1 = math.max(t0, u), math.min(t1, v)
                    if t0 > t1 then ok = false end
                end
            end
            local t = t0 * f.s
            if ok and t < (dist or math.huge) then list[#list + 1] = {id = c.id, of = c.of, rec = rec, f = f, lo = lo, hi = hi, t = t} end
        end
    end
    table.sort(list, function(a, b) return a.t < b.t end)
    local best = nil
    for k = 1, math.min(#list, pickMost) do
        local e = list[k]
        if best and e.t > best.t then break end
        local f = e.f
        local h = S.hitSurface(Ob.pickSurfaces(e.rec), ray.pos, ray.dir, function(q) return f.p + (f.x * q.x + f.y * q.y + f.z * q.z) * f.s end)
        if h and h.t < (dist or math.huge) and (not best or h.t < best.t) then
            local p      = S.pieceOf(e.rec, h.s.piece)
            local loc    = h.p - f.p
            loc          = vec3(loc:dot(f.x), loc:dot(f.y), loc:dot(f.z)) / f.s
            local reach  = (h.s.face == "legs" and p and p.legs) and (p.legs.size * 0.75 + 0.05) or nil
            local lo, hi = Ob.pickBox(h.s, reach and loc or nil, reach)
            local what   = faceName[h.s.face] and lk(faceName[h.s.face]) or nil
            best         = {id = e.id, of = e.of, name = what and (e.rec.name .. " - " .. what) or e.rec.name, f = f, lo = lo, hi = hi, t = h.t, piece = h.s.piece, face = h.s.face, loc = loc}
        end
    end
    return best
end

local function outline(shp, col)
    local f      = shp.f
    local lo, hi = shp.lo, shp.hi
    E.pen.box(function(i)
        local x, y, z = (i % 2 == 0) and lo.x or hi.x, (math.floor(i / 2) % 2 == 0) and lo.y or hi.y, (i < 4) and lo.z or hi.z
        return f.p + (f.x * x + f.y * y + f.z * z) * f.s
    end, col)
end

local function frame()
    Ob.watchLegs()
    Ob.liveWatch()
    if st.obj then
        showLive()
    elseif st.live then
        dropLive()
    end
end

local function init(env)
    E = env
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

function M.gapAt(shp)
    local rec = findObj(shp.of)
    local p   = rec and S.pieceOf(rec, shp.piece)
    if not (p and p.railing and shp.loc) then return nil end
    local at, far = S.railAt(p, shp.loc)
    if not at or far > S.railOf.gapReach + p.railing.h then return nil end
    local L = S.railLen(p)
    local w = math.min(S.railOf.gapW, L - 0.4)
    if w < 0.2 or #(p.railing.gaps or {}) >= S.railOf.gapsMost then return nil, "no room for an opening in this railing" end
    at = math.max(w / 2.0 + 0.1, math.min(L - w / 2.0 - 0.1, at))
    for _, g in ipairs(p.railing.gaps or {}) do
        if math.abs(g.at - at) < (g.w + w) / 2.0 + 0.1 then return nil, "there is already an opening here" end
    end
    local f = shp.f
    local function W(q) return f.p + (f.x * q.x + f.y * q.y + f.z * q.z) * f.s end
    return at, w, {a = W(S.railPoint(p, at - w / 2.0)), b = W(S.railPoint(p, at + w / 2.0)), up = f.z * (p.railing.h * f.s)}
end
function M.addGap(shp, at, w)
    local rec = findObj(shp.of)
    if not rec then return false end
    local sel = editor.selection and editor.selection.object
    open(rec, shp.id)
    local q        = S.pieceOf(st.obj, shp.piece)
    q.railing.gaps = q.railing.gaps or {}
    table.insert(q.railing.gaps, {at = C.roundTo(at, 100), w = w})
    st.built = nil
    done(true)
    if sel then editor.selectObjects(sel) end
    return true
end

M.init       = init
M.frame      = frame
M.state      = st
M.Ob         = Ob
M.ghostName  = ghostName
M.far        = far
M.placeCopy  = placeCopy
M.unplace    = unplace
M.liveMesh   = liveMesh
M.plain      = plain
M.say        = say
M.lk         = lk
M.tr         = tr
M.same       = same
M.frameOf    = frameOfId
M.W          = W
M.Wd         = Wd
M.spot       = spot
M.copiesOf   = copiesOf
M.uniqueName = uniqueName
M.legsDown   = legsDown
M.ownCopy    = Ob.ownCopy
M.built      = built
M.changed    = changed
M.step       = step
M.change     = change
M.open       = open
M.close      = close
M.newObject  = newObject
M.dropGhost  = dropGhost
M.done       = done
M.cancel     = cancel
M.remove     = remove
M.dropCopy   = Ob.dropCopy
M.toLibrary  = toLibrary
M.cur        = cur
M.reset      = reset
M.pick       = pick
M.outline    = outline
M.setCopy = function(id, p, x) Ob.setCopy(id, {p.x, p.y, p.z}, {x.x, x.y, x.z}) end
M.setAfter = function(fn) M.after = fn end
M.release = function()
    if not st.obj then return nil end
    local back = {id = st.obj.id, copy = st.copy}
    if st.dirty then done(true) else close() end
    return back
end
M.reopen = function(b)
    local rec = b and S.mapFind(b.id)
    if rec and (not b.copy or scenetree.findObjectById(b.copy)) then open(rec, b.copy) end
end
M.objOf = function(id)
    for _, c in ipairs(copiesAll()) do
        if c.id == id then return c.of end
    end
    return nil
end
M.beforeSave = function() hideCopy(false) end
M.afterSave = function() if st.obj then hideCopy(true) end end

return M
