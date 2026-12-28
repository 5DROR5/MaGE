-- =============================================================================
-- MaGE - connections between things the mod made
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C       = require("editor/mage/core/Common")
local Store   = require("editor/mage/modules/Store")
local B       = require("editor/mage/modules/Building")
local P       = require("editor/mage/modules/Preview")
local In      = require("editor/mage/modules/Inside")
local Structs = require("editor/mage/modules/Structs")

M.rank   = {floor = 1, bridge = 2, wall = 3, walk = 4, object = 5}
M.marker = "WarningMaterial"
M.field  = "mage_link"
M.cache  = nil

local function shapes() return require("editor/mage/modules/Shapes") end
local function objUi() return require("editor/mage/modules/ObjSession") end

-- =============================================================================
-- KINDS
-- =============================================================================

M.kindOf = function(id)
    local obj = Store.find(id)
    if not obj then return nil end
    local cls = obj:getClassName()
    if cls == "MeshRoad" then
        local d = B.peek(id)
        if d then return d.ring and "floor" or nil end
        local k = Structs.kindOf(C.objDyn(obj, Structs.fieldOf()))
        return k and "bridge" or "wall"
    end
    if cls == "DecalRoad" then return C.objField(obj, "material") == M.marker and "walk" or nil end
    if cls == "TSStatic" then return shapes().ownerOf(obj:getField("shapeName", 0)) and "object" or nil end
    return nil
end

M.target = function(id)
    local k = M.kindOf(id)
    return k and {kind = k, id = id} or nil
end

local function nodes(id)
    local obj = Store.find(id)
    local out = {}
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        out[#out + 1] = {p = vec3(p.x, p.y, p.z), w = obj:getNodeWidth(i), d = obj.getNodeDepth and obj:getNodeDepth(i) or 0.0}
    end
    return out
end

local function fresh()
    local c = M.cache
    if not c then
        c       = {seq = Store.changes(), w = C.writes(), per = {}}
        M.cache = c
        return c
    end
    if c.seq ~= Store.changes() then
        local ch = Store.since(c.seq)
        if not ch then
            c.per = {}
        else
            for id in pairs(ch) do
                local home = B.homeOf(id)
                for _, f in ipairs(home and B.group(home) or {}) do c.per[f] = nil end
                c.per[id] = nil
                if c.floors and ((c.inside or {})[id] or false) ~= M.isInside(id) then c.floors = nil end
            end
        end
        if not ch or c.members ~= Store.members() then c.floors = nil end
        c.seq = Store.changes()
    end
    if c.w ~= C.writes() then
        for fid in pairs(c.per) do
            if not Store.isGhost(fid) then c.per[fid] = nil end
        end
        if c.scene ~= false then c.floors = nil end
        c.w = C.writes()
    end
    return c
end

M.floor = function(fid)
    local c   = fresh()
    local hit = c.per[fid]
    if hit then return hit end
    local road = P.readRoad(fid)
    if not road then return nil end
    local inner = In.inner(road)
    local out   = {road = road, inner = inner, outer = In.outer(road), parts = inner and road.windows.inside and In.resolve(inner, road.windows.inside) or {},
                   list = road.windows and road.windows.inside or {}}
    c.per[fid] = out
    return out
end

M.newFrame = function()
    fresh()
end

M.partOf = function(f, gid)
    for i, e in ipairs(f.list) do
        if e.gid == gid then return e, i, f.parts[i] end
    end
    return nil
end

-- =============================================================================
-- POINTS
-- =============================================================================

local function spot(p, n, name, d)
    return {p = p, n = n, name = name, d = d}
end

M.guestSpots = function(t)
    local out = {}
    if t.kind == "wall" or t.kind == "walk" or t.kind == "bridge" then
        local ns = nodes(t.id)
        local l  = (t.kind == "walk") and M.linkOf(Store.find(t.id))
        for _, i in ipairs({1, #ns}) do
            local q   = ns[i].p
            local low = (t.kind == "wall") and vec3(q.x, q.y, q.z - ns[i].d) or q
            out[#out + 1] = spot(low, nil, (t.kind == "walk") and "end of the sidewalk" or "end of the wall", {node = i - 1, held = l and tonumber(l.node) == i - 1 or nil})
        end
    elseif t.kind == "object" then
        local l = M.linkOf(Store.find(t.id))
        for _, x in ipairs(M.objSpots(t.id)) do
            x.d.held = l and l.spot == x.d.spot or nil
            out[#out + 1] = x
        end
    end
    return out
end

M.objSpots = function(id, host)
    local obj = scenetree.findObjectById(id)
    local f   = obj and objUi().frameOf(id)
    if not f then return {} end
    local b      = obj:getObjBox()
    local lo, hi = b.minExtents, b.maxExtents
    local function W(q) return f.p + f.x * (q.x * f.s) + f.y * (q.y * f.s) + f.z * (q.z * f.s) end
    local cx, cy = (lo.x + hi.x) / 2.0, (lo.y + hi.y) / 2.0
    local out    = {spot(W(vec3(cx, cy, lo.z)), nil, "bottom of the object", {spot = "bc"})}
    for _, e in ipairs({{lo.x, cy, f.x * -1.0}, {hi.x, cy, f.x}, {cx, lo.y, f.y * -1.0}, {cx, hi.y, f.y}}) do
        out[#out + 1] = spot(W(vec3(e[1], e[2], lo.z)), vec3(e[3].x, e[3].y, 0):normalized(), "side of the object", {spot = "s" .. #out})
    end
    for _, c in ipairs({{lo.x, lo.y}, {hi.x, lo.y}, {hi.x, hi.y}, {lo.x, hi.y}}) do
        out[#out + 1] = spot(W(vec3(c[1], c[2], lo.z)), nil, "corner of the object", {spot = "c" .. #out})
    end
    if host then out[#out + 1] = spot(W(vec3(cx, cy, hi.z)), nil, "top of the object", {spot = "tc"}) end
    return out
end

local function plane(ray, z)
    if math.abs(ray.dir.z) < 1e-6 then return nil end
    local k = (z - ray.pos.z) / ray.dir.z
    return (k > 0) and ray.pos + ray.dir * k or nil
end

local function lineSpots(lines, ray, name, out)
    for _, s in ipairs(In.spots(lines)) do out[#out + 1] = spot(s.p, s.n, name, {w = s.a.w, t = s.a.t}) end
    local q = ray and plane(ray, lines.z0)
    local n = q and In.near(lines, q)
    if n and n.d < 1.5 then
        local p, nn = In.at(lines, n.key, n.t)
        out[#out + 1] = spot(p, nn, name, {w = n.key, t = n.t, free = true})
    end
end

M.hostSpots = function(t, gk, ray)
    local out = {}
    if t.kind == "floor" then
        local f = M.floor(t.id)
        if not f then return out end
        if gk == "walk" or gk == "object" then
            lineSpots(f.outer, ray, "wall of the building", out)
            if gk == "object" and f.inner then
                local n0 = #out
                lineSpots(f.inner, ray, "inner wall of the building", out)
                for k = n0 + 1, #out do out[k].d.inner = true end
            end
        end
    elseif t.kind == "object" and gk == "object" then
        for _, s in ipairs(M.objSpots(t.id, true)) do out[#out + 1] = s end
    elseif t.kind == "wall" and gk == "wall" then
        for _, s in ipairs(M.guestSpots(t)) do out[#out + 1] = s end
    elseif t.kind == "bridge" and gk == "walk" then
        local ns = nodes(t.id)
        for _, i in ipairs({1, #ns}) do
            local a, b = ns[i].p, ns[(i == 1) and 2 or (#ns - 1)].p
            local u    = C.flat((i == 1) and (b - a) or (a - b)):normalized()
            local side = vec3(-u.y, u.x, 0) * (ns[i].w / 2.0)
            for _, sd in ipairs({1, -1}) do out[#out + 1] = spot(a + side * sd, nil, "edge of the bridge", {node = i - 1, side = sd}) end
        end
    end
    return out
end

-- =============================================================================
-- RULES
-- =============================================================================

local function inside(poly, q)
    local hit = false
    for i = 1, #poly do
        local a, b = poly[i], poly[i % #poly + 1]
        if (a.y > q.y) ~= (b.y > q.y) and q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x then hit = not hit end
    end
    return hit
end

M.floorAt = function(p)
    for _, b in ipairs(B.buildings()) do
        for _, fid in ipairs(B.group(b.id)) do
            local fp = B.footprint(fid)
            if fp and fp.poly and p.z >= fp.base - 0.3 and p.z < fp.top - 0.3 and inside(fp.poly, p) then return fid end
        end
    end
    return nil
end

M.order = function(a, b)
    local ra, rb = M.rank[a.kind] or 9, M.rank[b.kind] or 9
    if ra < rb then return b, a, true end
    return a, b, false
end

M.rule = function(g, gs, h, hs)
    local gk, hk = g.kind, h.kind
    if gk == "floor" and hk == "floor" then return nil, "buildings do not connect to each other" end
    if hk == "floor" and gk == "wall" then return nil, "inner walls are drawn in the building plan of the buildings tab" end
    if gk == "wall" and hk == "wall" then return "chain" end
    if gk == "walk" and hk == "bridge" then return "deck" end
    if gk == "walk" and hk == "floor" then return "walk" end
    if gk == "object" and (hk == "floor" or hk == "object") then return "object" end
    return nil, "these two do not connect"
end

-- =============================================================================
-- FLOORS ALIKE
-- =============================================================================

local function sig(fid)
    local d   = B.peek(fid)
    local f   = M.floor(fid)
    local out = {ring = d and d.ring or {}, t = f and f.inner and f.inner.t or 0.0, p = {}}
    for _, n in ipairs(nodes(fid)) do out.p[#out.p + 1] = n.p end
    return out
end

local function same(a, b)
    if #a.p ~= #b.p or #a.ring ~= #b.ring or math.abs(a.t - b.t) > 1e-3 then return false end
    for i, p in ipairs(a.p) do
        if math.abs(p.x - b.p[i].x) > 5e-3 or math.abs(p.y - b.p[i].y) > 5e-3 then return false end
    end
    for i, r in ipairs(a.ring) do
        if math.abs(r - b.ring[i]) > 1e-3 then return false end
    end
    return true
end

M.twins = function(fid)
    local mine, out = sig(fid), {}
    for _, f in ipairs(B.group(B.homeOf(fid))) do
        if f == fid or same(sig(f), mine) then out[#out + 1] = f end
    end
    return out
end

M.byGid = function(f)
    local out = {}
    for i, r in pairs(f.parts) do out[f.list[i].gid] = r end
    return out
end

local function eachTwin(fid, gid, fn)
    local f      = M.floor(fid)
    local e      = gid and M.partOf(f, gid)
    local floors = (e and e.one) and {fid} or M.twins(fid)
    for _, x in ipairs(floors) do
        B.editLook(x, function(cfg)
            cfg.inside = cfg.inside or {}
            fn(cfg.inside, x)
        end)
    end
end

-- =============================================================================
-- CONNECTING
-- =============================================================================

local function setNode(obj, i, p)
    C.wrote()
    if Store.isGhost(obj:getID()) then return obj:setNodePosition(i, p) end
    editor.setNodePosition(obj, i, p)
end

M.moveNode = function(id, i, p)
    local obj = Store.find(id)
    local was = obj:getNodePosition(i)
    was       = vec3(was.x, was.y, was.z)
    editor.history:commitAction("MageLinkNode", {id = id, i = i, old = was, new = vec3(p.x, p.y, p.z)}, function(d)
        setNode(Store.find(d.id), d.i, d.old)
    end, function(d)
        setNode(Store.find(d.id), d.i, d.new)
    end)
end

M.connect = function(a, as, b, bs)
    M.cache          = nil
    local g, h, swap = M.order(a, b)
    local gs, hs     = as, bs
    if swap then gs, hs = bs, as end
    local act, why = M.rule(g, gs, h, hs)
    if not act then return false, why end
    if act == "object" then return M.placeObject(g, gs, h, hs) end
    if act == "walk" then return M.linkWalk(g, gs, h, hs) end
    if act == "chain" then
        local q = Store.find(h.id):getNodePosition(hs.d.node)
        C.transaction("MageLink", function() M.moveNode(g.id, gs.d.node, q) end)
        return true, "connected"
    end
    C.transaction("MageLink", function() M.moveNode(g.id, gs.d.node, hs.p) end)
    return true, "connected"
end

-- =============================================================================
-- FOLLOWERS
-- =============================================================================

local function turn(v, ang)
    local c, s = math.cos(ang), math.sin(ang)
    return vec3(c * v.x - s * v.y, s * v.x + c * v.y, v.z)
end

local function heading(v)
    return math.atan2(v.y, v.x)
end

M.linkOf = function(obj)
    local v = obj and C.objDyn(obj, M.field)
    if not v then return nil end
    local ok, l = pcall(jsonDecode, tostring(v))
    return (ok and type(l) == "table" and type(l.k) == "string" and type(l.w) == "string" and tonumber(l.t)) and l or nil
end

local function spotOf(id, key)
    for _, s in ipairs(M.objSpots(id)) do
        if s.d.spot == key then return s end
    end
    return nil
end

local function poseFor(id, gs, hp, hn)
    local f   = objUi().frameOf(id)
    local ang = (gs.n and hn) and (heading(hn * -1.0) - heading(gs.n)) or 0.0
    local x   = turn(vec3(f.x.x, f.x.y, 0):normalized(), ang)
    local off = turn(gs.p - f.p, ang)
    return hp - off, x, f
end

local function setPose(id, p, x, f)
    local d = {id = id, from = {f.p, vec3(f.x.x, f.x.y, 0)}, to = {p, x}}
    editor.history:commitAction("MageLinkObject", d, function(q) objUi().setCopy(q.id, q.from[1], q.from[2]) end, function(q) objUi().setCopy(q.id, q.to[1], q.to[2]) end)
end

M.placeObject = function(g, gs, h, hs)
    local id = g.id
    C.transaction("MageLinkObject", function()
        local p, x, f = poseFor(id, gs, hs.p, hs.n)
        setPose(id, p, x, f)
        if h.kind == "floor" then
            local key = B.peek(h.id).key
            C.setDynWithUndo({id}, M.field, C.encode({k = key, w = hs.d.w, t = C.roundTo(hs.d.t, 1000000), inner = hs.d.inner or nil, spot = gs.d.spot}))
            M.linked.dirty = true
        end
    end)
    return true, "connected"
end

M.linkWalk = function(g, gs, h, hs)
    local key = B.peek(h.id).key
    C.transaction("MageLink", function()
        M.moveNode(g.id, gs.d.node, hs.p)
        C.setDynWithUndo({g.id}, M.field, C.encode({k = key, w = hs.d.w, t = C.roundTo(hs.d.t, 1000000), node = gs.d.node}))
        M.linked.dirty = true
    end)
    return true, "connected: the end of the sidewalk follows the building"
end

M.unlink = function(t)
    M.cache   = nil
    local obj = Store.find(t.id)
    local l   = M.linkOf(obj)
    if not l then return false end
    C.transaction("MageLink", function() C.setDynWithUndo({t.id}, M.field, "") end)
    return true, "the connection is gone, the thing stays where it is"
end

M.linked = {dirty = true, seq = nil, lines = {}}

local function linkedOf(cls)
    local k = M.linked
    local c = k[cls] or {names = {}, count = -1, level = nil}
    k[cls]      = c
    local names = scenetree.findClassObjects(cls) or {}
    local level = editor.getLevelPath() or ""
    if c.level ~= level then c.names, c.level, k.dirty = {}, level, true end
    if k.dirty or #names ~= c.count then
        for _, nm in ipairs(names) do
            local obj = scenetree.findObject(nm)
            if obj and C.objDyn(obj, M.field) then c.names[nm] = true end
        end
        c.count = #names
    end
    local out = {}
    for nm in pairs(c.names) do
        local obj = scenetree.findObject(nm)
        if obj then out[#out + 1] = obj end
    end
    if cls == "DecalRoad" then
        local ch = Store.since(k.seq)
        if not ch then
            k.lines = {}
            for _, id in ipairs(Store.lines(cls)) do ch = ch or {} ch[id] = true end
        end
        for id in pairs(ch or {}) do
            local obj = Store.isLine(id) and Store.find(id)
            k.lines[id] = (obj and C.objDyn(obj, M.field)) and true or nil
        end
        k.seq = Store.changes()
        for id in pairs(k.lines) do out[#out + 1] = Store.find(id) end
    end
    return out
end

M.sync = function()
    local objs     = {DecalRoad = linkedOf("DecalRoad"), TSStatic = linkedOf("TSStatic")}
    M.linked.dirty = false
    for _, cls in ipairs({"DecalRoad", "TSStatic"}) do
        local objs = objs[cls]
        for _, obj in ipairs(objs) do
            local l   = obj and M.linkOf(obj)
            local fid = l and B.floorOfKey(l.k)
            local f   = fid and M.floor(fid)
            local ln  = f and (l.inner and f.inner or f.outer)
            if ln and ln.walls[l.w] then
                local p, n = In.at(ln, l.w, l.t)
                if cls == "DecalRoad" then
                    local i = tonumber(l.node) or 0
                    local q = obj:getNodePosition(i)
                    if (vec3(q.x, q.y, q.z) - p):length() > 0.01 then setNode(obj, i, p) end
                else
                    local s = spotOf(obj:getID(), l.spot)
                    if s and ((s.p - p):length() > 0.01 or (s.n and n and (s.n + n):length() > 0.01)) then
                        local q, x = poseFor(obj:getID(), s, p, n)
                        objUi().setCopy(obj:getID(), q, x)
                    end
                end
            end
        end
    end
end

-- =============================================================================
-- INNER WALLS
-- =============================================================================

M.remove = function(t)
    M.cache = nil
    C.transaction("MageInnerWall", function()
        eachTwin(t.id, t.gid, function(list)
            local keep = {}
            for _, x in ipairs(list) do
                if x.gid ~= t.gid and x.a.g ~= t.gid then
                    if x.b and x.b.g == t.gid then x.b = nil end
                    keep[#keep + 1] = x
                end
            end
            for i = #list, 1, -1 do list[i] = nil end
            for i, x in ipairs(keep) do list[i] = x end
        end)
    end)
    return true
end

M.freeGid = function(fid, prefix, field)
    local n = 0
    for _, x in ipairs(B.group(B.homeOf(fid))) do
        local cfg = require("editor/mage/core/Window").parse(C.objDyn(Store.find(x), B.windowsField())) or {}
        for _, e in ipairs(cfg[field] or {}) do
            local key = e.gid or e.sid
            n         = math.max(n, tonumber(tostring(key):match("^" .. prefix .. "(%d+)$") or 0) or 0)
        end
    end
    return prefix .. (n + 1)
end

M.setOne = function(t, one)
    M.cache  = nil
    local f  = M.floor(t.id)
    local es = {}
    for _, g in ipairs(t.gids or {t.gid}) do es[#es + 1] = M.partOf(f, g) end
    if #es == 0 then return false end
    C.transaction("MageInnerWall", function()
        for _, x in ipairs(M.twins(t.id)) do
            B.editLook(x, function(cfg)
                for _, e in ipairs(es) do
                    local mine
                    for _, y in ipairs(cfg.inside or {}) do
                        if y.gid == e.gid then mine = y end
                    end
                    if mine and x ~= t.id and not one and mine.one then
                        local old = mine.gid
                        local gid = M.freeGid(t.id, "i", "inside")
                        mine.gid  = gid
                        for _, y in ipairs(cfg.inside or {}) do
                            if y.a and y.a.g == old then y.a.g = gid end
                            if y.b and y.b.g == old then y.b.g = gid end
                        end
                        mine = nil
                    end
                    if x == t.id then
                        mine.one = one or nil
                    elseif one and mine then
                        local keep = {}
                        for _, y in ipairs(cfg.inside) do if y ~= mine then keep[#keep + 1] = y end end
                        cfg.inside = keep
                    elseif not one and not mine then
                        cfg.inside = cfg.inside or {}
                        local copy = deepcopy(e)
                        copy.one   = nil
                        cfg.inside[#cfg.inside + 1] = copy
                    end
                end
            end)
        end
    end)
    return true
end

M.addOp = function(t, op)
    M.cache = nil
    C.transaction("MageInnerOpening", function()
        eachTwin(t.id, t.gid, function(list)
            for _, x in ipairs(list) do
                if x.gid == t.gid then
                    x.ops = x.ops or {}
                    x.ops[#x.ops + 1] = deepcopy(op)
                end
            end
        end)
    end)
    return true
end

M.dropOp = function(t, k)
    M.cache = nil
    C.transaction("MageInnerOpening", function()
        eachTwin(t.id, t.gid, function(list)
            for _, x in ipairs(list) do
                if x.gid == t.gid and x.ops and x.ops[k] then table.remove(x.ops, k) end
            end
        end)
    end)
    return true
end

M.opFits = function(r, ops, at, w, skip)
    local L = C.flat(r.b - r.a):length()
    if at - w / 2.0 < 0.05 or at + w / 2.0 > L - 0.05 then return false, "the opening does not fit in this inner wall" end
    for k, o in ipairs(ops or {}) do
        if k ~= skip and math.abs(o.at - at) < (o.w + w) / 2.0 + 0.1 then return false, "there is already an opening here" end
    end
    return true
end

M.isInside = function(fid)
    local obj = Store.find(fid)
    local v   = obj and C.objDyn(obj, B.windowsField())
    return (v and tostring(v):find('"inside"', 1, true)) and B.homeOf(fid) ~= nil or false
end

M.innerFloors = function()
    local c = fresh()
    if c.floors then return c.floors end
    local out, inside, scene = {}, {}, false
    for _, b in ipairs(B.buildings()) do
        for _, fid in ipairs(B.group(b.id)) do
            scene     = scene or not Store.isGhost(fid)
            local obj = Store.find(fid)
            local v   = obj and C.objDyn(obj, B.windowsField())
            if v and tostring(v):find('"inside"', 1, true) then
                out[#out + 1] = fid
                inside[fid]   = true
            end
        end
    end
    c.floors, c.inside, c.members, c.scene = out, inside, Store.members(), scene
    return out
end

-- =============================================================================
-- PICKING
-- =============================================================================

M.pickInner = function(fids, ray, far)
    local best = nil
    for _, fid in ipairs(fids) do
        local f = M.floor(fid)
        if f and next(f.parts) and not f.reach then
            local lo, hi = vec3(math.huge, math.huge, f.inner.z0), vec3(-math.huge, -math.huge, f.inner.z1)
            for _, r in pairs(f.parts) do
                for _, q in ipairs(In.box(r, f.inner.th)) do
                    lo.x, lo.y, hi.x, hi.y = math.min(lo.x, q.x), math.min(lo.y, q.y), math.max(hi.x, q.x), math.max(hi.y, q.y)
                end
            end
            f.reach = {lo = lo, hi = hi}
        end
        if f and f.reach and not M.rayBox(ray, f.reach.lo, f.reach.hi, best and best.t or far) then f = nil end
        for i, r in pairs(f and f.parts or {}) do
            local quad   = In.box(r, f.inner.th)
            local lo, hi = f.inner.z0, f.inner.z1
            local tris   = {{quad[1], quad[2], quad[3]}, {quad[1], quad[3], quad[4]}}
            for _, z in ipairs({lo, hi}) do
                for _, tr in ipairs(tris) do
                    local A  = vec3(tr[1].x, tr[1].y, z)
                    local Bv = vec3(tr[2].x, tr[2].y, z)
                    local Cv = vec3(tr[3].x, tr[3].y, z)
                    local d  = M.rayTri(ray, A, Bv, Cv)
                    if d and d < (best and best.t or far) then best = {t = d, id = fid, gid = f.list[i].gid} end
                end
            end
            for k = 1, 4 do
                local a, b = quad[k], quad[k % 4 + 1]
                for _, tr in ipairs({{vec3(a.x, a.y, lo), vec3(b.x, b.y, lo), vec3(b.x, b.y, hi)}, {vec3(a.x, a.y, lo), vec3(b.x, b.y, hi), vec3(a.x, a.y, hi)}}) do
                    local d = M.rayTri(ray, tr[1], tr[2], tr[3])
                    if d and d < (best and best.t or far) then best = {t = d, id = fid, gid = f.list[i].gid} end
                end
            end
        end
    end
    return best
end

M.rayBox = function(ray, lo, hi, far)
    local t0, t1 = 0.0, far
    for _, k in ipairs({"x", "y", "z"}) do
        local o, d = ray.pos[k], ray.dir[k]
        local a, b = lo[k] - 0.05, hi[k] + 0.05
        if math.abs(d) < 1e-12 then
            if o < a or o > b then return false end
        else
            local u, v = (a - o) / d, (b - o) / d
            if u > v then u, v = v, u end
            t0, t1 = math.max(t0, u), math.min(t1, v)
            if t0 > t1 then return false end
        end
    end
    return true
end

M.rayTri = function(ray, a, b, c)
    local e1, e2 = b - a, c - a
    local p      = ray.dir:cross(e2)
    local det    = e1:dot(p)
    if math.abs(det) < 1e-12 then return nil end
    local inv = 1.0 / det
    local s   = ray.pos - a
    local u   = s:dot(p) * inv
    if u < 0 or u > 1 then return nil end
    local q = s:cross(e1)
    local v = ray.dir:dot(q) * inv
    if v < 0 or u + v > 1 then return nil end
    local t = e2:dot(q) * inv
    return (t > 0) and t or nil
end

return M
