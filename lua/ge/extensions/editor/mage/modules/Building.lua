-- =============================================================================
-- MaGE - buildings made of stacked MeshRoads
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Window  = require("editor/mage/core/Window")
local Modules = require("editor/mage/core/Modules")
local S       = require("editor/mage/config/Settings")
local BA      = require("editor/mage/modules/BuildingArchitect")
local C       = require("editor/mage/core/Common")
local Texture = require("editor/mage/core/Texture")
local Store   = require("editor/mage/modules/Store")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local meshClass  = "MeshRoad"
local marker     = "WarningMaterial"
local appendAt   = 4294967295
local tol        = 1e-4
local overhang   = 0.05
local snapKeys   = {"height", "path", "width"}
local savedFile  = "/settings/mage/buildings.json"
local savedAge   = 2.0
local frameKeys  = {"x", "y", "z", "r"}
local blockReach = 150.0
local unpack     = table.unpack or unpack

local defaults = {
    floor     = 3.2,
    length    = 10.0,
    width     = 8.0,
    wall      = "m_plaster_worn_01_bat",
    wallTile  = 2.0,
    roof      = "m_roof_slates_square_bat",
    roofTile  = 1.0,
    roofOn    = true,
    win       = Modules.root .. "windows/R_HS_A_WN_01_90x120.dae",
    door      = Modules.root .. "doors/R_HS_A_DR_01_90x220.dae",
    winW      = 0.9,
    winH      = 1.2,
    winSill   = 1.0,
    winSpace  = 1.9,
    margin    = 0.2,
    depth     = 0.3,
    doorW     = 0.9,
    doorH     = 2.2,
    doorSill  = 0.02,
    doorAt    = 0.5,
    push      = 0.25,
    least     = 0.5,
    probe     = 0.1,
    touchTol  = 0.02,
    touchStep = 0.25,
    covered   = 0.98,
    glass     = "mage_glass",
    hollow    = 0.25,
    ringWall  = 0.5,
}

-- =============================================================================
-- STATE
-- =============================================================================

local fields     = {}
local hollowNew  = nil
local cache      = {at = -math.huge, gen = 0, list = {}, byId = {}, byKey = {}}
local frozen     = false
local memory     = {}
local savedNow   = nil
local serial     = 0
local decoded    = {kept = {}, seen = {}, n = 0}
local decodedCap = 40000
local synced     = -1
local batching   = false
local blockCache = {gen = -1, roots = {}, seen = {}}
local stale      = true
local rebuild    = false
local undone     = false
local memo       = {on = false, others = {}, foot = {}}
local track      = {rows = {}, strs = {}, seq = nil, order = nil, scene = {}, sync = nil}

-- =============================================================================
-- DATA
-- =============================================================================

local function frameOf(f)
    if type(f) ~= "table" then return nil end
    for _, k in ipairs(frameKeys) do
        if type(f[k]) ~= "number" or f[k] ~= f[k] then return nil end
    end
    return {x = f.x, y = f.y, z = f.z, r = f.r}
end

local lotRoles = {street = true, back = true, party = true, side = true}

local function lotList(v)
    if type(v) ~= "table" or type(v.pts) ~= "table" or type(v.walls) ~= "table" or #v.pts < 3 or #v.walls < 1 then return nil end
    local out = {pts = {}, soft = {}, ids = {}, walls = {}, depth = tonumber(v.depth)}
    for i, q in ipairs(v.pts) do
        if type(q) ~= "table" or type(q[1]) ~= "number" or type(q[2]) ~= "number" then return nil end
        out.pts[i] = {q[1], q[2]}
    end
    local n = #out.pts
    for _, i in ipairs(type(v.soft) == "table" and v.soft or {}) do
        if type(i) == "number" and i >= 1 and i <= n then out.soft[math.floor(i)] = true end
    end
    for k, w in ipairs(v.walls) do
        if type(w) ~= "table" or type(w.k) ~= "string" or type(w.a) ~= "number" or type(w.t) ~= "number" or type(w.l) ~= "number" or not lotRoles[w.r] then return nil end
        local at, to = math.floor(w.a), math.floor(w.t)
        if at < 1 or at > n or to < 1 or to > n then return nil end
        out.walls[k] = {key = w.k, at = at, to = to, len = w.l, flat = w.f ~= false, role = w.r}
        out.ids[at] = w.k
    end
    local p = type(v.p) == "number" and out.walls[math.floor(v.p)] or nil
    if not p then return nil end
    out.prime = p
    if not out.depth or out.depth <= 0 then return nil end
    return out
end

local function lotPlain(l)
    if not l then return nil end
    local pts, soft, walls, prime = {}, {}, {}, 1
    for i, q in ipairs(l.pts) do
        pts[i] = {C.roundTo(q[1], 1000), C.roundTo(q[2], 1000)}
        if l.soft and l.soft[i] then soft[#soft + 1] = i end
    end
    for k, w in ipairs(l.walls) do
        walls[k] = {k = w.key, a = w.at, t = w.to, l = C.roundTo(w.len, 1000), f = w.flat ~= false, r = w.role}
        if w == l.prime then prime = k end
    end
    return {pts = pts, soft = soft, walls = walls, p = prime, depth = C.roundTo(l.depth, 1000)}
end

local function shapeList(v)
    if type(v) ~= "table" or #v < 2 then return nil end
    local out = {}
    for i, n in ipairs(v) do
        if type(n) ~= "table" then return nil end
        local q = {}
        for k = 1, 8 do
            if type(n[k]) ~= "number" or n[k] ~= n[k] then return nil end
            q[k] = n[k]
        end
        out[i] = q
    end
    return out
end

local bulgeMax    = 0.5
local straightTol = 0.01
local partLeast   = 0.1
local hardLeast   = 2
local fitTol      = 0.08
local fitMost     = 12
local fitTurn     = math.cos(math.rad(6.0))
local fitSkip     = 4
local fitSharp    = math.cos(math.rad(60.0))
local fitChord    = 0.1
local fitRough    = math.cos(math.rad(30.0))

local function bayList(list, ring)
    local ids = ring and ring.ids
    if type(list) ~= "table" or not ids then return nil end
    local n, out, used = #ring, {}, {}
    local function ok(i)
        return i and ids[i] and not used[ids[i]] and math.abs(ring[i] or 0.0) < 1e-4 and not (ring.soft and (ring.soft[i] or ring.soft[i % n + 1]))
    end
    for _, b in ipairs(list) do
        local d, s = type(b) == "table" and b.d, type(b) == "table" and b.s
        if type(d) == "number" and d == d and type(s) == "number" and s == s then
            local at, cnt = nil, nil
            if type(b.at) == "number" and (b.n == 2 or b.n == 3) then
                at, cnt = (math.floor(b.at) - 1) % n + 1, b.n
            elseif type(b.ids) == "table" and (#b.ids == 2 or #b.ids == 3) then
                for i = 1, n do
                    if ids[i] == b.ids[1] then at = i end
                end
                cnt = #b.ids
                for k = 2, cnt do
                    if at and ids[(at + k - 2) % n + 1] ~= b.ids[k] then at = nil end
                end
            end
            local w = {}
            for k = 1, at and cnt or 0 do
                local i = (at + k - 2) % n + 1
                if ok(i) then w[#w + 1] = ids[i] end
            end
            if at and #w == cnt and n > cnt then
                for _, id in ipairs(w) do used[id] = true end
                out[#out + 1] = {ids = w, d = math.max(-bulgeMax * 100.0, math.min(bulgeMax * 100.0, d)), s = math.max(0.0, math.min(1.0, s))}
            end
        end
    end
    return (#out > 0) and out or nil
end

local function ringList(v, soft, ids, bays)
    if type(v) ~= "table" then return nil end
    local out = {}
    for i, b in ipairs(v) do
        if type(b) ~= "number" or b ~= b then return nil end
        out[i] = math.max(-bulgeMax, math.min(bulgeMax, b))
    end
    soft = soft or v.soft
    if type(soft) == "table" then
        local list, any, hard = {}, false, 0
        for i = 1, #out do
            list[i] = soft[i] == true or soft[i] == 1
            any     = any or list[i]
            if not list[i] then hard = hard + 1 end
        end
        if any and hard >= hardLeast then out.soft = list end
    end
    ids = ids or v.ids
    if type(ids) == "table" then
        local list = {}
        for i = 1, #out do
            local id = ids[i]
            if type(id) == "string" and id:match("^%a+%d*$") then list[i] = id end
        end
        out.ids = C.wallIds(#out, out.soft, list)
    end
    out.bays = bayList(bays or v.bays, out)
    return out
end

local function ringPlain(ring)
    if not ring then return nil, nil, nil end
    local list, soft, ids = {}, nil, nil
    for i, b in ipairs(ring) do list[i] = b end
    if ring.soft then
        soft = {}
        for i = 1, #list do soft[i] = ring.soft[i] and 1 or 0 end
    end
    if ring.ids then
        ids = {}
        for i = 1, #list do ids[i] = ring.ids[i] or "" end
    end
    return list, soft, ids, ring.bays
end

local function parse(str)
    if type(str) ~= "string" or str == "" then return nil end
    local hit = decoded.seen[str] or decoded.kept[str]
    if not hit then
        local ok, data = pcall(jsonDecode, str)
        if not ok or type(data) ~= "table" then data = {} end
        local snap = type(data.snap) == "table" and data.snap or {}
        hit        = {snap = {}}
        for _, k in ipairs(snapKeys) do hit.snap[k] = snap[k] ~= false end
        if type(data.below) == "string" and data.below ~= "" then hit.below = data.below end
        if type(data.key) == "string" and data.key ~= "" then hit.key = data.key end
        if type(data.host) == "string" and data.host ~= "" then hit.host = data.host end
        if data.free == true then hit.free = true end
        if type(data.kit) == "string" and data.kit ~= "" then hit.kit = data.kit end
        if type(data.set) == "string" and data.set ~= "" then hit.set = data.set end
        if type(data.n) == "number" and data.n >= 1 then hit.n = math.floor(data.n) end
        if data.tilt == true then hit.tilt = true end
        if data.noFoot == true then hit.noFoot = true end
        hit.tpl      = frameOf(data.tpl)
        hit.straight = shapeList(data.straight)
        hit.ring     = ringList(data.ring, data.soft, data.walls, data.bays)
        hit.back     = hit.straight and ringList(data.back, data.backSoft, data.backWalls)
        hit.lot      = lotList(data.lot)
    end
    if not decoded.seen[str] then
        decoded.n = (decoded.n or 0) + 1
        if decoded.n > decodedCap then decoded.kept, decoded.seen, decoded.n = decoded.seen, {}, 1 end
        decoded.seen[str] = hit
    end
    local out = {snap = {}, below = hit.below, key = hit.key, host = hit.host, free = hit.free, tilt = hit.tilt, noFoot = hit.noFoot, kit = hit.kit, set = hit.set, n = hit.n, tpl = frameOf(hit.tpl), straight = shapeList(hit.straight),
                 ring = ringList(hit.ring), back = ringList(hit.back), lot = hit.lot and lotList(lotPlain(hit.lot))}
    for _, k in ipairs(snapKeys) do out.snap[k] = hit.snap[k] end
    return out
end

local function encode(b)
    if not b then return "" end
    local snap = {}
    for _, k in ipairs(snapKeys) do snap[k] = b.snap[k] ~= false end
    local ring, soft, ids, bays = ringPlain(ringList(b.ring))
    local straight              = shapeList(b.straight)
    local back, bs, bw          = ringPlain(straight and ringList(b.back))
    return C.encode({key = b.key, below = b.below, host = b.host, free = b.free or nil, tilt = b.tilt or nil, noFoot = b.noFoot or nil, kit = b.kit, set = b.set, n = b.n, snap = snap, tpl = frameOf(b.tpl), straight = straight,
                       ring = ring, soft = soft, walls = ids, bays = bays, back = back, backSoft = bs, backWalls = bw, lot = lotPlain(b.lot)})
end

local function newKey()
    serial = serial + 1
    return string.format("%x%04x%04x", os.time(), serial % 65536, math.random(0, 65535))
end

local function newData(below)
    local b = {snap = {}, below = below, key = newKey()}
    for _, k in ipairs(snapKeys) do b.snap[k] = true end
    return b
end

local function windowRow(dae, w, h, sill, gap)
    return {style = "rect", dir = "left", width = w, height = h, sill = sill, gap = gap, dae = dae}
end

local function defaultWindows(withDoor)
    local d    = defaults
    local cfg  = Window.newConfig("rect")
    cfg.floors = {windowRow(d.win, d.winW, d.winH, d.winSill, d.winSpace - d.winW)}
    if withDoor then
        local door         = windowRow(d.door, d.doorW, d.doorH, d.doorSill, 0.0)
        door.face, door.at = "right", d.doorAt
        table.insert(cfg.floors, 1, door)
    end
    cfg.faces           = {right = true, left = true, start = true, ["end"] = true}
    cfg.margin          = d.margin
    cfg.depth           = d.depth
    cfg.mods.windows.on = true
    cfg.mods.doors.on   = true
    return cfg
end

local function freshWindows(withDoor)
    local d          = defaults
    local cfg        = defaultWindows(withDoor)
    cfg.mods.roof.on = d.roofOn or nil
    if d.roofOn and d.roofShape then
        cfg.mods.roof.shape = d.roofShape
        if d.roofShape == "shed" then cfg.mods.roof.ring = {cuts = {}, at = {}} end
    end
    cfg.hollow = hollowNew and {wall = hollowNew} or nil
    return cfg
end

-- =============================================================================
-- FIELDS
-- =============================================================================

local function configure(fieldOf)
    fields = fieldOf
end

local function dyn(obj, name)
    local v = name and obj:getDynDataFieldbyName(name, 0)
    if v == nil or v == "" then return nil end
    return tostring(v)
end

local function write(id, name, value)
    C.wrote()
    if Store.isGhost(id) then return Store.setDyn(id, name, value) end
    editor.setDynamicFieldValue(id, name, value, 0)
end

local function setPos(obj, i, p)
    if memo.on then memo.others, memo.foot = {}, {} end
    if Store.isGhost(obj:getID()) then return obj:setNodePosition(i, p) end
    editor.setNodePosition(obj, i, p)
end

local function setWidth(obj, i, w)
    if memo.on then memo.others, memo.foot = {}, {} end
    if Store.isGhost(obj:getID()) then return obj:setNodeWidth(i, w) end
    editor.setNodeWidth(obj, i, w)
end

local function setDepth(obj, i, d)
    if memo.on then memo.others, memo.foot = {}, {} end
    if Store.isGhost(obj:getID()) then return obj:setNodeDepth(i, d) end
    editor.setNodeDepth(obj, i, d)
end

local function delNode(obj, i)
    if memo.on then memo.others, memo.foot = {}, {} end
    if Store.isGhost(obj:getID()) then return obj:deleteNode(i) end
    editor.deleteMeshNode(obj, i)
end

local function addNode(id, info)
    if memo.on then memo.others, memo.foot = {}, {} end
    if Store.isGhost(id) then return Store.find(id):insertNode(info.pos, info.width, info.depth, info.normal, info.index) end
    return editor.addMeshNode(id, info)
end

local function dataOf(id)
    local obj = Store.find(id)
    return obj and parse(dyn(obj, fields.building)) or nil
end

-- =============================================================================
-- INDEX
-- =============================================================================

local function firstNode(id)
    local obj = Store.find(id)
    if not obj or obj:getNodeCount() == 0 then return nil end
    return obj:getNodePosition(0)
end

local function remapCopies(copies)
    local byOld = {}
    for _, c in ipairs(copies) do
        local l         = byOld[c.oldKey] or {}
        byOld[c.oldKey] = l
        l[#l + 1]       = c
    end
    local function nearestCopy(c, key)
        local cands = key and byOld[key]
        local best  = nil
        if cands then
            local p, bestD = firstNode(c.e.id), math.huge
            for _, o in ipairs(cands) do
                local q = p and firstNode(o.e.id)
                local d = q and ((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2) or math.huge
                if not best or d < bestD then best, bestD = o, d end
            end
        end
        return best and best.e.data.key or nil
    end
    for _, c in ipairs(copies) do
        local host     = c.e.data.host and nearestCopy(c, c.e.data.host)
        c.e.data.below = nearestCopy(c, c.e.data.below)
        if host then c.e.data.host = host end
    end
end

local function readRows()
    local ch                              = Store.since(track.seq)
    track.seq                             = Store.changes()
    local moved                           = false
    local same                            = ch ~= nil
    decoded.kept, decoded.seen, decoded.n = decoded.seen, {}, 0
    if not ch then
        track.rows, track.strs, moved = {}, {}, true
        for _, id in ipairs(Store.list()) do ch = ch or {} ch[id] = true end
        ch = ch or {}
    end
    for id in pairs(ch) do
        local obj = Store.isGhost(id) and Store.find(id)
        local str = obj and dyn(obj, fields.building)
        if track.strs[id] ~= str or str == nil then
            local had = track.rows[id] ~= nil
            local b   = parse(str)
            track.rows[id] = b and {id = id, data = b} or nil
            track.strs[id] = b and str or nil
            if had ~= (b ~= nil) then moved = true end
            if had or b then same = false end
        end
    end
    local scene = {}
    for _, nm in ipairs(scenetree.findClassObjects(meshClass) or {}) do
        local obj = scenetree.findObject(nm)
        local str = obj and dyn(obj, fields.building)
        local b   = parse(str)
        if b then scene[obj:getID()] = {id = obj:getID(), data = b, str = str} end
    end
    for id, e in pairs(scene) do
        local was = track.scene[id]
        if not was then moved = true end
        if not (was and was.str == e.str) then same = false end
    end
    for id in pairs(track.scene) do
        if not scene[id] then moved, same = true, false end
    end
    track.scene = scene
    if moved or not track.order then
        local order = {}
        for id in pairs(track.rows) do order[#order + 1] = id end
        for id in pairs(scene) do order[#order + 1] = id end
        table.sort(order)
        track.order = order
    end
    return same
end

local function forget(id)
    track.strs[id] = false
    Store.mark(id)
end

local function index(force)
    local now = os.clock()
    if not force and (frozen or not stale) then return cache end
    memo.others, memo.foot = {}, {}
    stale                  = false
    local same             = readRows()
    if same and cache.list and #cache.list == #track.order then
        cache.at = now
        return cache
    end
    local list, byId, byKey, copies = {}, {}, {}, {}
    for _, id in ipairs(track.order) do
        local e = track.rows[id] or track.scene[id]
        if not e.data.key then
            e.data.key = newKey()
            write(e.id, fields.building, encode(e.data))
        elseif byKey[e.data.key] then
            copies[#copies + 1] = {e = e, oldKey = e.data.key}
            e.data.key          = newKey()
        end
        list[#list + 1]   = e
        byId[e.id]        = e
        byKey[e.data.key] = e
    end
    remapCopies(copies)
    for _, c in ipairs(copies) do write(c.e.id, fields.building, encode(c.e.data)) end
    for _, e in ipairs(list) do
        if e.data.below == e.data.key then e.data.below = nil end
    end
    same  = same and #copies == 0
    cache = {at = now, gen = same and cache.gen or cache.gen + 1, list = list, byId = byId, byKey = byKey}
    return cache
end

local function below(e, idx)
    local b = e.data.below and idx.byKey[e.data.below]
    if b == e then return nil end
    return b
end

local function root(e, idx)
    local memo = idx.roots
    if not memo then
        memo      = {}
        idx.roots = memo
    end
    local r = memo[e]
    if r then return r end
    local cur, seen, path = e, {}, {}
    while not seen[cur] do
        r = memo[cur]
        if r then break end
        seen[cur]       = true
        path[#path + 1] = cur
        local b         = below(cur, idx)
        if not b then
            r = cur
            break
        end
        cur = b
    end
    if not r then
        local x = below(cur, idx)
        r       = cur
        while x ~= cur do
            if x.id < r.id then r = x end
            x = below(x, idx)
        end
    end
    for _, p in ipairs(path) do memo[p] = r end
    return r
end

local function home(e, idx)
    local cur = root(e, idx)
    if not cur.data.host then return cur end
    local seen = {}
    while cur.data.host and not seen[cur] do
        seen[cur] = true
        local h   = idx.byKey[cur.data.host]
        if not h then break end
        local r = root(h, idx)
        if seen[r] then break end
        cur = r
    end
    return cur
end

local function topo(idx)
    if idx.topo then return idx.topo end
    local t = {root = {}, home = {}, kids = {}, members = {}, chains = {}}
    for _, e in ipairs(idx.list) do
        t.root[e] = root(e, idx)
        local b   = e.data.below
        if b then
            local l   = t.kids[b] or {}
            t.kids[b] = l
            l[#l + 1] = e
        end
    end
    for _, e in ipairs(idx.list) do t.home[e] = home(e, idx) end
    for _, o in ipairs(idx.list) do
        local h = t.home[o]
        if t.root[o] == o and o ~= h then
            local l = t.members[h] or {}
            t.members[h] = l
            l[#l + 1] = o
        end
    end
    idx.topo = t
    return t
end

local function chain(id)
    local idx = index()
    local e   = idx.byId[id]
    if not e then return {} end
    local t    = topo(idx)
    local base = t.root[e]
    local had  = t.chains[base]
    if had then
        local out = {}
        for i = 1, #had do out[i] = had[i] end
        return out
    end
    local ids, cur = {base.id}, base
    local seen     = {[base] = true}
    while true do
        local nxt
        for _, o in ipairs(t.kids[cur.data.key] or {}) do
            if not seen[o] then
                nxt = o
                break
            end
        end
        if not nxt then break end
        seen[nxt] = true
        ids[#ids + 1] = nxt.id
        cur = nxt
    end
    t.chains[base] = {unpack(ids)}
    return ids
end

local function stacks(id)
    local idx = index()
    local e   = idx.byId[id]
    if not e then return {} end
    local t   = topo(idx)
    local h   = t.home[e]
    local out = {h}
    for _, o in ipairs(t.members[h] or {}) do out[#out + 1] = o end
    return out
end

local function group(id)
    local ids = {}
    for _, s in ipairs(stacks(id)) do
        for _, fid in ipairs(chain(s.id)) do ids[#ids + 1] = fid end
    end
    return ids
end

local function homeOf(id)
    local idx = index()
    local e   = idx.byId[id]
    return e and topo(idx).home[e].id or nil
end

local function parts(id)
    local idx, out = index(), {}
    for n, s in ipairs(stacks(id)) do
        local ids, lead = chain(s.id), {}
        for k, fid in ipairs(ids) do
            if k == 1 or not idx.byId[fid].data.snap.path then lead[#lead + 1] = fid end
        end
        out[#out + 1] = {kind = (n == 1) and "main" or (idx.byId[s.id].data.free and "piece" or "unit"), ids = ids, lead = lead}
    end
    return out
end

-- =============================================================================
-- NODES
-- =============================================================================

local function nodesOf(obj)
    local out = {}
    if not obj then return out end
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        local n = obj:getNodeNormal(i)
        out[#out + 1] = {pos = vec3(p.x, p.y, p.z), width = obj:getNodeWidth(i), depth = obj:getNodeDepth(i),
                         normal = vec3(n.x, n.y, n.z)}
    end
    return out
end

local function nearest(list, p)
    local best, bestD = list[1], math.huge
    for _, n in ipairs(list) do
        local dx, dy = n.pos.x - p.x, n.pos.y - p.y
        local d      = dx * dx + dy * dy
        if d < bestD then best, bestD = n, d end
    end
    return best
end

local function differs(a, b)
    return math.abs(a.x - b.x) > tol or math.abs(a.y - b.y) > tol or math.abs(a.z - b.z) > tol
end

-- =============================================================================
-- SNAPPING
-- =============================================================================

local function keepBase(obj, id)
    local ns  = nodesOf(obj)
    local mem = memory[id]
    if mem and #mem == #ns then
        for i, n in ipairs(ns) do
            local m = mem[i]
            if math.abs(n.depth - m.depth) > tol and math.abs(n.pos.z - m.z) < tol then
                local z = m.z - m.depth + n.depth
                setPos(obj, i - 1, vec3(n.pos.x, n.pos.y, z))
                n.pos.z = z
            end
        end
    end
    local out = {}
    for i, n in ipairs(ns) do out[i] = {z = n.pos.z, depth = n.depth} end
    memory[id] = out
end

local function follow(obj, lower, snap)
    local L = nodesOf(lower)
    if #L < 2 then return end
    if snap.path then
        local count = obj:getNodeCount()
        while count < #L do
            local src = L[count + 1]
            addNode(obj:getID(), {pos = src.pos, width = src.width, depth = obj:getNodeDepth(count - 1),
                                  normal = src.normal, index = appendAt})
            count = count + 1
        end
        while count > #L do
            delNode(obj, count - 1)
            count = count - 1
        end
    end
    local U = nodesOf(obj)
    for i, n in ipairs(U) do
        local src  = (snap.path or #U == #L) and L[i] or nearest(L, n.pos)
        local want = vec3(n.pos.x, n.pos.y, n.pos.z)
        if snap.path then want.x, want.y = src.pos.x, src.pos.y end
        if snap.height then want.z = src.pos.z + n.depth end
        if differs(want, n.pos) then setPos(obj, i - 1, want) end
        if snap.width and math.abs(n.width - src.width) > tol then setWidth(obj, i - 1, src.width) end
        if snap.path and differs(n.normal, src.normal) then obj:setNodeNormal(i - 1, src.normal) end
    end
end

local function fitRing(obj, lower)
    local data = parse(dyn(obj, fields.building))
    local n    = obj:getNodeCount()
    if not (data and data.ring) or #data.ring == n then return end
    local low = lower and parse(dyn(lower, fields.building))
    local lr  = low and low.ring
    if lr and #lr == n then
        data.ring = ringList(lr, lr.soft, lr.ids)
    else
        local v = {}
        for i = 1, n do v[i] = data.ring[i] or 0.0 end
        data.ring = ringList(v, data.ring.soft, data.ring.ids)
    end
    write(obj:getID(), fields.building, encode(data))
end

local function level(e, idx)
    local n, cur, seen = 0, e, {}
    while cur and not seen[cur] do
        seen[cur] = true
        cur = below(cur, idx)
        n   = n + 1
    end
    return n, cur ~= nil
end

local function activeRoots(idx)
    local roots = {}
    for _, id in ipairs(editor.selection.object or {}) do
        local e = idx.byId[id]
        if e then roots[root(e, idx)] = true end
    end
    return roots
end

local docked = nil

local function sync(only, depth)
    if not fields.building or (depth or 0) > 8 then return end
    local idx   = index()
    local roots = nil
    local held  = nil
    if only then
        local e = idx.byId[only]
        if not e then return end
        roots = {[root(e, idx)] = true}
        held  = roots
    elseif idx.gen == synced then
        roots = activeRoots(idx)
        held  = roots
        if next(roots) == nil then return end
    else
        local ch = Store.since(track.sync)
        if ch then
            roots = activeRoots(idx)
            for _, e in ipairs(idx.list) do
                if ch[e.id] or not Store.isGhost(e.id) then roots[root(e, idx)] = true end
            end
        end
    end
    if not only then track.sync = Store.changes() end
    synced      = idx.gen
    local order = {}
    for _, e in ipairs(idx.list) do
        if not roots or roots[root(e, idx)] then
            local lv, loop = level(e, idx)
            order[#order + 1] = {e = e, lv = lv, loop = loop}
        end
    end
    table.sort(order, function(a, b) return a.lv < b.lv end)
    for _, o in ipairs(order) do
        local e   = o.e
        local obj = Store.find(e.id)
        if obj and obj:getNodeCount() >= 2 then
            local low  = (not o.loop) and below(e, idx) or nil
            local lobj = low and Store.find(low.id)
            if lobj then
                follow(obj, lobj, e.data.snap)
                memory[e.id] = nil
            else
                keepBase(obj, e.id)
            end
            fitRing(obj, lobj)
        end
    end
    for _, o in ipairs(idx.list) do
        local h = o.data.host and idx.byKey[o.data.host]
        if h and root(o, idx) == o and root(h, idx) ~= o and (not roots or roots[root(h, idx)] or (not held and roots[o])) and not (held and held[o]) then
            for _, m in ipairs((not o.data.free) and docked(o.id) or {}) do
                local obj = Store.find(m.id)
                for i, nd in ipairs(m.new) do
                    if differs(nd.pos, m.old[i].pos) then setPos(obj, i - 1, nd.pos) end
                end
            end
            sync(o.id, (depth or 0) + 1)
        end
    end
end

-- =============================================================================
-- CREATING
-- =============================================================================

local function material(name, tile)
    local mat = Texture.material(BA.use(name) or "")
    return mat and Texture.encode({mat = mat, u = tile, v = tile}) or nil
end

local function spawn(d)
    if d.ghost then
        local flat = {}
        for _, n in ipairs(d.nodes) do flat[#flat + 1] = {n.pos.x, n.pos.y, n.pos.z, n.width, n.depth, n.normal.x, n.normal.y, n.normal.z} end
        d.id = Store.put(flat, deepcopy(d.dyn), nil, d.id)
        if not batching then index(true) end
        return
    end
    if d.id then SimObject.setForcedId(d.id) end
    d.id      = editor.createMesh(meshClass, d.nodes, {})
    local obj = Store.find(d.id)
    for _, key in ipairs(S.meshRoad.materialKeys) do obj:setField(key, 0, marker) end
    for name, value in pairs(d.dyn) do write(d.id, name, value) end
    if not batching then index(true) end
end

local function remove(id)
    if Store.isGhost(id) then return Store.take(id) end
    if scenetree.findObjectById(id) then editor.deleteMesh(id) end
end

local dropGhosts

local function deleteUndo(id)
    if Store.isGhost(id) then return dropGhosts({id}) end
    C.deleteWithUndo(id)
end

local function removeBuilding(id)
    local home = homeOf(id) or id
    local ids  = group(home)
    if #ids == 0 then return 0 end
    C.transaction("MageDeleteBuilding", function()
        for k = #ids, 1, -1 do deleteUndo(ids[k]) end
    end)
    index(true)
    return #ids
end

local function removeBuildings(list)
    local all, seen, homes = {}, {}, 0
    for _, id in ipairs(list) do
        local ids, got = group(homeOf(id) or id), false
        for k = #ids, 1, -1 do
            if not seen[ids[k]] then
                seen[ids[k]], got = true, true
                all[#all + 1]     = ids[k]
            end
        end
        if got then homes = homes + 1 end
    end
    if #all == 0 then return 0 end
    C.transaction("MageDeleteBuilding", function()
        local ghosts = {}
        for _, id in ipairs(all) do
            if Store.isGhost(id) then ghosts[#ghosts + 1] = id else C.deleteWithUndo(id) end
        end
        dropGhosts(ghosts)
    end)
    index(true)
    return homes
end

local function unspawn(d)
    remove(d.id)
    index(true)
end

local function make(nodes, wall, roof, cfg, data, ghost)
    local d = {nodes = nodes, ghost = ghost or nil, dyn = {
        [fields.ends]     = "on",
        [fields.windows]  = Window.encode(cfg),
        [fields.building] = encode(data),
    }}
    if wall then d.dyn[fields.wall] = wall end
    if roof then d.dyn[fields.walk] = roof end
    editor.history:commitAction("MageCreateFloor", d, unspawn, spawn)
    return d
end

local function createRing(pts, bulges, n, base, wall, door, host)
    local d            = defaults
    local h            = d.floor
    local mat, roof    = material(d.wall, d.wallTile), material(d.roof, d.roofTile)
    local first, below = nil, nil
    local ring         = {}
    for i = 1, #pts do ring[i] = bulges and bulges[i] or 0.0 end
    if C.ringArea(pts) < 0 then
        local rp, rb = {}, {}
        for i = #pts, 1, -1 do rp[#rp + 1] = pts[i] end
        for i = 1, #pts do rb[i] = -ring[(#pts - i - 1) % #pts + 1] end
        if bulges and bulges.soft then
            rb.soft = {}
            for i = 1, #pts do rb.soft[i] = bulges.soft[#pts - i + 1] end
        end
        pts, ring = rp, rb
    elseif bulges then
        ring.soft = bulges.soft
    end
    ring.ids             = {}
    ring                 = ringList(ring)
    local doorEdge, near = 1, math.huge
    for i = 1, door and #pts or 0 do
        local m = (pts[i] + pts[i % #pts + 1]) * 0.5
        local d = C.flat(m - door):length()
        if d < near then doorEdge, near = i, d end
    end
    C.transaction("MageCreateBuilding", function()
        for k = 1, math.max(1, round(n)) do
            local data = newData(below)
            data.ring  = ring
            if k == 1 then data.host = host end
            local nodes = {}
            for i, p in ipairs(pts) do nodes[i] = {pos = vec3(p.x, p.y, base + h * k), width = wall or d.ringWall, depth = h, normal = vec3(0, 0, 1)} end
            local cfg = freshWindows(k == 1)
            cfg.faces = {right = true, left = false, start = false, ["end"] = false}
            for _, row in ipairs(cfg.floors) do
                if row.at then row.edge = doorEdge end
            end
            local made = make(nodes, mat, roof, cfg, data, true)
            first      = first or made
            below      = data.key
        end
    end)
    return first and first.id
end

-- =============================================================================
-- SAVED BUILDINGS
-- =============================================================================

local function create(at, opt)
    local d        = defaults
    opt            = opt or {}
    local len, wid = opt.length or d.length, opt.width or d.width
    local yaw      = opt.yaw or 0.0
    local ux, uy   = math.cos(yaw), math.sin(yaw)
    local hl, hw   = len / 2.0, wid / 2.0
    local function pt(a, b) return vec3(at.x + ux * a + uy * b, at.y + uy * a - ux * b, 0) end
    local pts = {pt(-hl, hw), pt(hl, hw), pt(hl, -hw), pt(-hl, -hw)}
    local mid = {right = pt(0, hw), ["end"] = pt(hl, 0), left = pt(0, -hw), start = pt(-hl, 0)}
    return createRing(pts, nil, math.max(1, round(opt.floors or 1)), opt.base or C.groundBelow(at), nil, opt.door and mid[opt.door] or nil)
end

local function readSaved()
    local d = C.readJson(savedFile) or {}
    if type(d.items) ~= "table" then d.items = {} end
    if type(d.gen) ~= "table" then d.gen = {} end
    if type(d.opts) ~= "table" then d.opts = {} end
    if d.default and not d.items[d.default] then d.default = nil end
    return d
end

local function saved()
    if savedNow and os.clock() - savedNow.at < savedAge then return savedNow.d end
    savedNow = {d = readSaved(), at = os.clock()}
    return savedNow.d
end

local function editSaved(fn)
    local d = readSaved()
    fn(d)
    if d.default and not d.items[d.default] then d.default = nil end
    local gen, opts = d.gen, d.opts
    d.gen           = next(gen) and gen or nil
    d.opts          = next(opts) and opts or nil
    local ok        = C.writeJson(savedFile, d)
    d.gen, d.opts   = gen, opts
    if not ok then return false end
    savedNow = {d = d, at = os.clock()}
    return true
end

local function capture(id)
    local list, lo, cx, cy, n = {}, math.huge, 0.0, 0.0, 0
    for _, fid in ipairs(group(id)) do
        local obj = Store.find(fid)
        if obj then
            local p = {nodes = nodesOf(obj), dyn = {}, dims = {}}
            for axis, name in pairs(fields) do
                p.dyn[axis], p.dims[axis] = dyn(obj, name), dyn(obj, name .. "_dims")
            end
            for _, nd in ipairs(p.nodes) do
                lo        = math.min(lo, nd.pos.z - nd.depth)
                cx, cy, n = cx + nd.pos.x, cy + nd.pos.y, n + 1
            end
            list[#list + 1] = p
        end
    end
    if n == 0 then return nil end
    cx, cy    = cx / n, cy / n
    local out = {parts = {}}
    for _, p in ipairs(list) do
        local q = {nodes = {}, dyn = p.dyn, dims = p.dims}
        for _, nd in ipairs(p.nodes) do
            q.nodes[#q.nodes + 1] = {nd.pos.x - cx, nd.pos.y - cy, nd.pos.z - lo, nd.width, nd.depth, nd.normal.x, nd.normal.y, nd.normal.z}
        end
        out.parts[#out.parts + 1] = q
    end
    return out, {x = cx, y = cy, z = lo}
end

local function partOk(p)
    if type(p) ~= "table" or type(p.dyn) ~= "table" or type(p.nodes) ~= "table" or #p.nodes < 2 then return false end
    for _, nd in ipairs(p.nodes) do
        if type(nd) ~= "table" then return false end
        for k = 1, 8 do
            if type(nd[k]) ~= "number" then return false end
        end
    end
    return true
end

local function partsOf(t)
    local parts = {}
    for _, p in ipairs(type(t) == "table" and type(t.parts) == "table" and t.parts or {}) do
        if partOk(p) then parts[#parts + 1] = p end
    end
    return parts
end

local function turned(x, y, c, s)
    return x * c - y * s, x * s + y * c
end

local function instantiate(t, at, opt)
    opt         = opt or {}
    local parts = partsOf(t)
    if #parts == 0 then return nil end
    local base                = opt.base or C.groundBelow(at)
    local yaw                 = opt.yaw or 0.0
    local c, s                = math.cos(yaw), math.sin(yaw)
    local keys, list, missing = {}, {}, {}
    local framed              = not opt.frame
    for _, p in ipairs(parts) do
        local data = parse(p.dyn.building)
        if data and data.key then keys[data.key] = newKey() end
    end
    for _, p in ipairs(parts) do
        local d = {nodes = {}, dyn = {}}
        for _, nd in ipairs(p.nodes) do
            local x, y   = turned(nd[1], nd[2], c, s)
            local nx, ny = turned(nd[6], nd[7], c, s)
            d.nodes[#d.nodes + 1] = {pos = vec3(at.x + x, at.y + y, base + nd[3]), width = nd[4], depth = nd[5], normal = vec3(nx, ny, nd[8])}
        end
        for axis, v in pairs(p.dyn) do
            if fields[axis] then d.dyn[fields[axis]] = BA.ensure(v, missing) end
        end
        for axis, v in pairs(type(p.dims) == "table" and p.dims or {}) do
            if fields[axis] then d.dyn[fields[axis] .. "_dims"] = v end
        end
        local data = parse(p.dyn.building)
        if data and opt.ring ~= false and not data.ring then
            local raw = {}
            for k, n in ipairs(d.nodes) do raw[k] = {n.pos.x, n.pos.y, n.pos.z, n.width, n.depth, n.normal.x, n.normal.y, n.normal.z} end
            local nodes, ring, look, tilt = M.asRing(raw, d.dyn[fields.windows] or "")
            if nodes then
                d.nodes = {}
                for k, q in ipairs(nodes) do d.nodes[k] = {pos = vec3(q[1], q[2], q[3]), width = q[4], depth = q[5], normal = vec3(0, 0, 1)} end
                data.ring, data.tilt, data.noFoot = ring, tilt, true
                d.dyn[fields.windows] = look
                d.ghost               = true
            end
        end
        if data then
            data.key, data.below, data.host = keys[data.key] or newKey(), data.below and keys[data.below], data.host and keys[data.host]
            data.tpl                        = nil
            if not framed and not data.below and not data.host then
                data.tpl, framed = {x = at.x, y = at.y, z = base, r = yaw}, true
                data.lot         = lotList(lotPlain(opt.lot))
                data.set         = opt.set
            end
            d.dyn[fields.building] = encode(data)
        end
        list[#list + 1] = d
    end
    local lost = tableKeysSorted(missing)
    return list, lost
end

local function spawnSaved(t, at, opt)
    local list, lost = instantiate(t, at, opt)
    if not list then return nil end
    C.transaction("MageCreateBuilding", function()
        for _, d in ipairs(list) do editor.history:commitAction("MageCreateFloor", d, unspawn, spawn) end
    end)
    return list[1].id, lost
end

local function defaultTemplate()
    local d    = defaults
    local half = d.length / 2.0
    local p    = {dims = {}, dyn = {ends = "on", windows = Window.encode(freshWindows(true)), building = encode(newData(nil))},
                  nodes = {{-half, 0.0, d.floor, d.width, d.floor, 0.0, 0.0, 1.0}, {half, 0.0, d.floor, d.width, d.floor, 0.0, 0.0, 1.0}}}
    p.dyn.wall, p.dyn.walk = material(d.wall, d.wallTile), material(d.roof, d.roofTile)
    return {parts = {p}}
end

local function placeBatch(list)
    batching      = true
    local ok, err = pcall(function()
        for _, d in ipairs(list) do spawn(d) end
    end)
    batching = false
    if not ok then error(err, 0) end
end

local function unspawnAll(list)
    for i = #list, 1, -1 do remove(list[i].id) end
    index(true)
end

local function spawnAll(list)
    local missing = {}
    for _, d in ipairs(list) do
        if not (d.id and Store.find(d.id)) then missing[#missing + 1] = d end
    end
    placeBatch(missing)
    index(true)
end

local function commitBatch(list)
    index(true)
    if #list == 0 then return end
    editor.history:commitAction("MageGenerate", {list = list}, function(data) unspawnAll(data.list) end, function(data) spawnAll(data.list) end, true)
end

local function flat(d)
    local out = {}
    for _, n in ipairs(d.nodes) do out[#out + 1] = {n.pos.x, n.pos.y, n.pos.z, n.width, n.depth, n.normal.x, n.normal.y, n.normal.z} end
    return out
end

local function placeGhosts(list)
    for _, d in ipairs(list) do d.id = Store.put(flat(d), d.dyn) end
end

local function commitGhosts(list)
    index(true)
    if #list == 0 then return end
    editor.history:commitAction("MageGenerate", {list = list}, function(data)
        local mr = require("editor/mage/core/Geometry").mr
        for _, d in ipairs(data.list) do
            local id  = Store.resolve(d.id)
            local obj = not Store.isGhost(id) and id > 0 and scenetree.findObjectById(id)
            local src = obj or Store.find(id)
            local b   = src and parse(dyn(src, fields.building))
            if obj then
                d.u = Store.capture(obj)
                editor.deleteMesh(id)
            else
                d.u = Store.take(id) or d.u
            end
            local shell = b and b.key and not b.below and scenetree.findObject(mr.daePrefix .. mr.buildingCell(b.key))
            if shell then
                shell:delete()
                C.collide()
            end
        end
        index(true)
        undone = true
    end, function(data)
        for _, d in ipairs(data.list) do
            Store.alias(d.id, nil)
            if d.u then Store.restore(d.id, d.u) end
        end
        index(true)
        rebuild = true
    end, true)
end

function dropGhosts(ids)
    local list = {}
    for _, id in ipairs(ids) do
        if Store.isGhost(id) then list[#list + 1] = {id = id, u = Store.take(id)} end
    end
    if #list == 0 then return 0 end
    index(true)
    editor.history:commitAction("MageRemoveBuilding", {list = list}, function(data)
        for _, e in ipairs(data.list) do Store.restore(e.id, e.u) end
        index(true)
        rebuild = true
    end, function(data)
        for _, e in ipairs(data.list) do Store.take(e.id) end
        index(true)
    end, true)
    return #list
end

local function pack(ids)
    local n = 0
    for _, id in ipairs(ids) do
        local obj = id > 0 and not Store.isGhost(id) and scenetree.findObjectById(id)
        if obj and obj:getClassName() == meshClass and dataOf(id) then
            local u = Store.capture(obj)
            editor.deleteMesh(id)
            Store.put(u.nodes, u.dyn, u.pid, id, u.name)
            n = n + 1
        end
    end
    if n > 0 and not memo.batch then index(true) end
    return n
end

local function unpackIds(ids)
    local out, made = {}, {}
    for _, id in ipairs(ids) do
        if Store.isGhost(id) and (parse(dyn(Store.find(id), fields.building)) or {}).ring then
            out[#out + 1] = id
        elseif Store.isGhost(id) then
            local u = Store.take(id)
            local d = {nodes = {}, dyn = u.dyn, id = (id > 0) and id or nil, was = id}
            for _, n in ipairs(u.nodes) do
                d.nodes[#d.nodes + 1] = {pos = vec3(n[1], n[2], n[3]), width = n[4], depth = n[5], normal = vec3(n[6], n[7], n[8])}
            end
            made[#made + 1] = d
        else
            out[#out + 1] = id
        end
    end
    if #made == 0 then return out end
    placeBatch(made)
    for _, d in ipairs(made) do
        out[#out + 1] = d.id
        if d.was ~= d.id then Store.alias(d.was, d.id) end
    end
    index(true)
    return out
end

-- =============================================================================
-- COPIES
-- =============================================================================

local function fix(v)
    local t = string.format("%.1f", v)
    return (t == "-0.0") and "0.0" or t
end

local function twinOf(id)
    local idx = index()
    local e   = idx.byId[id]
    if not e then return nil end
    local h = home(e, idx)
    local f = h.data.tpl
    if not f then return nil end
    local ids, at = group(h.id), {}
    for k, fid in ipairs(ids) do at[idx.byId[fid].data.key] = k end
    local axes = {}
    for axis in pairs(fields) do
        if axis ~= "building" then axes[#axes + 1] = axis end
    end
    table.sort(axes)
    local c, s     = math.cos(-f.r), math.sin(-f.r)
    local out, vec = {}, {}
    for _, fid in ipairs(ids) do
        local obj = Store.find(fid)
        local d   = idx.byId[fid].data
        if not obj then return nil end
        local snap = {}
        for _, k in ipairs(snapKeys) do snap[#snap + 1] = d.snap[k] and "1" or "0" end
        out[#out + 1] = table.concat({"F", at[d.below] or 0, at[d.host] or 0, d.free and 1 or 0, table.concat(snap)}, ",")
        for _, n in ipairs(nodesOf(obj)) do
            local x, y   = turned(n.pos.x - f.x, n.pos.y - f.y, c, s)
            local nx, ny = turned(n.normal.x, n.normal.y, c, s)
            out[#out + 1] = table.concat({fix(x), fix(y), fix(n.pos.z - f.z), fix(n.width), fix(n.depth), fix(nx), fix(ny), fix(n.normal.z)}, ",")
            for _, v in ipairs({x, y, n.pos.z - f.z, n.width, n.depth, nx, ny, n.normal.z}) do vec[#vec + 1] = v end
        end
        for _, axis in ipairs(axes) do
            out[#out + 1] = axis .. "=" .. (dyn(obj, fields[axis]) or "") .. "|" .. (dyn(obj, fields[axis] .. "_dims") or "")
        end
    end
    return table.concat(out, "\n"), {x = f.x, y = f.y, z = f.z, r = f.r}, vec
end

-- =============================================================================
-- RESHAPING
-- =============================================================================

local function rawNodes(id)
    local out = {}
    for _, n in ipairs(nodesOf(Store.find(id))) do
        out[#out + 1] = {n.pos.x, n.pos.y, n.pos.z, n.width, n.depth, n.normal.x, n.normal.y, n.normal.z}
    end
    return out
end

local function applyNodes(id, list)
    local obj = Store.find(id)
    if not obj then return end
    local count = obj:getNodeCount()
    while count < #list do
        local n = list[count + 1]
        addNode(id, {pos = vec3(n[1], n[2], n[3]), width = n[4], depth = n[5], normal = vec3(n[6], n[7], n[8]), index = appendAt})
        count = count + 1
    end
    while count > #list do
        delNode(obj, count - 1)
        count = count - 1
    end
    for i, n in ipairs(list) do
        setPos(obj, i - 1, vec3(n[1], n[2], n[3]))
        setWidth(obj, i - 1, n[4])
        setDepth(obj, i - 1, n[5])
        obj:setNodeNormal(i - 1, vec3(n[6], n[7], n[8]))
    end
    memory[id] = nil
end

local function applyShapes(list, key)
    for _, c in ipairs(list) do
        applyNodes(c.id, c[key])
        write(c.id, fields.building, c[key .. "Data"])
    end
    index(true)
end

local function carry(ids, was, now)
    local c, sn = math.cos(now.a - was.a), math.sin(now.a - was.a)
    local function pos(x, y, z)
        local rx, ry = turned(x - was.x, y - was.y, c, sn)
        return rx + now.x, ry + now.y, z - was.z + now.z
    end
    local function node(n)
        local x, y, z = pos(n[1], n[2], n[3])
        local nx, ny  = turned(n[6], n[7], c, sn)
        return {x, y, z, n[4], n[5], nx, ny, n[8]}
    end
    local list = {}
    for _, id in ipairs(ids) do
        local obj  = Store.find(id)
        local str  = obj and dyn(obj, fields.building)
        local data = parse(str)
        if data then
            local old, new = rawNodes(id), {}
            for i, n in ipairs(old) do new[i] = node(n) end
            if data.tpl then
                local x, y, z = pos(data.tpl.x, data.tpl.y, data.tpl.z)
                data.tpl      = {x = x, y = y, z = z, r = data.tpl.r + now.a - was.a}
            end
            if data.straight then
                local st = {}
                for i, n in ipairs(data.straight) do st[i] = node(n) end
                data.straight = st
            end
            list[#list + 1] = {id = id, old = old, new = new, oldData = str, newData = encode(data)}
        end
    end
    return list
end

local function bottomOf(id)
    local obj = Store.find(id)
    return obj:getNodePosition(0).z - obj:getNodeDepth(0)
end

local function placeNodes(data, key)
    local obj = Store.find(data.id)
    for i, p in ipairs(data[key]) do setPos(obj, i - 1, p) end
end

local function settle(id, bottom)
    local obj      = Store.find(id)
    local d        = bottom - bottomOf(id)
    local old, new = {}, {}
    if math.abs(d) < tol then return obj:getNodePosition(0).z end
    for i = 0, obj:getNodeCount() - 1 do
        local p    = obj:getNodePosition(i)
        old[i + 1] = vec3(p.x, p.y, p.z)
        new[i + 1] = vec3(p.x, p.y, p.z + d)
    end
    editor.history:commitAction("MageSettleFloor", {id = id, old = old, new = new},
                                function(data) placeNodes(data, "old") end, function(data) placeNodes(data, "new") end)
    return new[1].z
end

local function restack(ids, bottom)
    for _, fid in ipairs(ids) do bottom = settle(fid, bottom) end
end

local function relink(ids)
    local idx = index(true)
    for i, fid in ipairs(ids) do
        local e = idx.byId[fid]
        local b = (i > 1) and idx.byId[ids[i - 1]].data.key or nil
        if e.data.below ~= b then
            e.data.below        = b
            idx.topo, idx.roots = nil, nil
            C.setDynWithUndo({fid}, fields.building, encode(e.data))
            forget(fid)
        end
    end
end

local function addFloor(id)
    local ids = chain(id)
    local top = Store.find(ids[#ids] or id)
    if not top then return nil end
    local ns    = nodesOf(top)
    local nodes = {}
    for i, n in ipairs(ns) do
        nodes[i] = {pos = vec3(n.pos.x, n.pos.y, n.pos.z + defaults.floor), width = n.width, depth = defaults.floor, normal = n.normal}
    end
    local cfg  = Window.parse(dyn(top, fields.windows)) or defaultWindows(false)
    local kept = {}
    for _, f in ipairs(cfg.floors) do
        if not f.at then kept[#kept + 1] = f end
    end
    cfg.floors = (#kept > 0) and kept or defaultWindows(false).floors
    local low  = Window.parse(dyn(top, fields.windows))
    local roof = low and low.mods.roof
    if roof and roof.part then
        cfg.mods.roof.on, cfg.mods.roof.faces, cfg.mods.roof.part = nil, {}, nil
    end
    local topData = parse(dyn(top, fields.building)) or newData(nil)
    local d       = nil
    C.transaction("MageAddFloor", function()
        if roof and not roof.part and (roof.on or next(roof.faces or {})) then
            roof.on, roof.faces = nil, {}
            C.setDynWithUndo({top:getID()}, fields.windows, Window.encode(low))
        end
        if not topData.key then
            topData.key = newKey()
            C.setDynWithUndo({top:getID()}, fields.building, encode(topData))
        end
        local data = newData(topData.key)
        data.ring  = topData.ring
        d          = make(nodes, dyn(top, fields.wall), dyn(top, fields.walk), cfg, data)
    end)
    return d.id
end

local function sideOf(ns, i)
    local a, b = ns[math.max(1, i - 1)].pos, ns[math.min(#ns, i + 1)].pos
    local t    = vec3(b.x - a.x, b.y - a.y, 0)
    if t:length() > 1e-9 then t = t:normalized() end
    return vec3(t.y, -t.x, 0)
end

local function ringOf(obj)
    local data = obj and parse(dyn(obj, fields.building))
    return data and data.ring
end

local function footprintNow(id)
    local obj         = Store.find(id)
    local ns          = nodesOf(obj)
    local right, left = {}, {}
    local top, base   = 0.0, math.huge
    local ring        = ringOf(obj)
    if ring then
        local pts = {}
        for i, n in ipairs(ns) do
            pts[i] = vec3(n.pos.x, n.pos.y, 0)
            top  = top + n.pos.z / #ns
            base = math.min(base, n.pos.z - n.depth)
        end
        return {poly = C.ringPath(pts, ring), top = top, base = base, ring = ring, corners = pts}
    end
    for i, n in ipairs(ns) do
        local side        = sideOf(ns, i) * (n.width / 2.0)
        right[#right + 1] = vec3(n.pos.x + side.x, n.pos.y + side.y, 0)
        left[#ns - i + 1] = vec3(n.pos.x - side.x, n.pos.y - side.y, 0)
        top  = top + n.pos.z / #ns
        base = math.min(base, n.pos.z - n.depth)
    end
    for _, p in ipairs(left) do right[#right + 1] = p end
    return {poly = right, top = top, base = base}
end

local function footprint(id)
    if memo.on and memo.foot[id] then return memo.foot[id] end
    local f = footprintNow(id)
    if memo.on then memo.foot[id] = f end
    return f
end

local function sticksOut(upper, lower)
    for _, p in ipairs(upper.poly) do
        if not C.inPoly(lower.poly, p) and C.polyDist(lower.poly, p) > overhang then return true end
    end
    return false
end

local function baseOf(id)
    local f              = footprint(id)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(f.poly) do
        lx, ly = math.min(lx, p.x), math.min(ly, p.y)
        hx, hy = math.max(hx, p.x), math.max(hy, p.y)
    end
    return {x = C.roundTo((lx + hx) / 2.0, 100), y = C.roundTo((ly + hy) / 2.0, 100), z = C.roundTo(f.base, 100)}
end

local function edgeAt(ns, s)
    local at = 0.0
    for i = 2, #ns do
        local t = vec3(ns[i].pos.x - ns[i - 1].pos.x, ns[i].pos.y - ns[i - 1].pos.y, 0)
        local l = t:length()
        if at + l >= s - 1e-9 or i == #ns then
            local u = (l > 1e-9) and math.max(0.0, math.min(1.0, (s - at) / l)) or 0.0
            t       = (l > 1e-9) and t / l or vec3(1, 0, 0)
            return ns[i - 1].pos + (ns[i].pos - ns[i - 1].pos) * u, vec3(t.y, -t.x, 0), ns[i - 1].width + (ns[i].width - ns[i - 1].width) * u, t
        end
        at = at + l
    end
end

local function touching(id)
    local mine, others = {}, {}
    for _, fid in ipairs(chain(id)) do mine[fid] = true end
    local home = homeOf(id)
    local all  = memo.on and home and memo.others[home] or nil
    if not all then
        all = {}
        for _, fid in ipairs(group(id)) do
            local f   = footprint(fid)
            local obj = Store.find(fid)
            local cfg = obj and Window.peek(dyn(obj, fields.windows))
            all[#all + 1] = {fid = fid, poly = f.poly, lo = f.base, hi = f.top, hollow = cfg and cfg.hollow ~= nil}
        end
        if memo.on and home then memo.others[home] = all end
    end
    for _, o in ipairs(all) do
        if not mine[o.fid] then others[#others + 1] = o end
    end
    if #others == 0 then return nil end
    local obj  = Store.find(id)
    if ringOf(obj) then
        return {others = others, covered = {}, cut = {right = {}, left = {}}, walls = {right = {}, left = {}, start = {}, ["end"] = {}}, passes = {right = {}, left = {}, start = {}, ["end"] = {}}}
    end
    local ns   = nodesOf(obj)
    local f    = footprint(id)
    local mid  = (f.base + f.top) / 2.0
    local roof = f.top - defaults.probe
    local function hit(p, z)
        for _, o in ipairs(others) do
            if z > o.lo and z < o.hi and (C.inPoly(o.poly, p) or C.polyDist(o.poly, p) <= defaults.touchTol) then return true, o.hollow end
        end
        return false, false
    end
    local function room(p, z)
        local on, hollow = hit(p, z)
        return on and hollow
    end
    local len = 0.0
    for i = 2, #ns do len = len + vec3(ns[i].pos.x - ns[i - 1].pos.x, ns[i].pos.y - ns[i - 1].pos.y, 0):length() end
    local n                   = math.max(2, math.ceil(len / defaults.touchStep))
    local covered, cut, walls = {}, {right = {}, left = {}}, {right = {}, left = {}}
    local passes              = {right = {}, left = {}}
    local function runs(list, open, on, s)
        if on and not open then return s end
        if not on and open then list[#list + 1] = {open, s} end
        return on and open or nil
    end
    for _, face in ipairs({"right", "left"}) do
        local sign, cnt            = (face == "right") and 1.0 or -1.0, 0
        local atMid, atTop, atRoom = nil, nil, nil
        for k = 0, n do
            local s          = len * k / n
            local c, side, w = edgeAt(ns, s)
            local p          = c + side * (sign * (w / 2.0 + defaults.probe))
            local onMid      = hit(p, mid)
            if onMid then cnt = cnt + 1 end
            atMid  = runs(walls[face], atMid, onMid, s)
            atTop  = runs(cut[face], atTop, (hit(p, roof)), s)
            atRoom = runs(passes[face], atRoom, room(p, mid), s)
        end
        if atMid then walls[face][#walls[face] + 1] = {atMid, len} end
        if atRoom then passes[face][#passes[face] + 1] = {atRoom, len} end
        if atTop then cut[face][#cut[face] + 1] = {atTop, len} end
        covered[face] = cnt / (n + 1) >= defaults.covered
    end
    for _, e in ipairs({{"start", 0.0, -1.0}, {"end", len, 1.0}}) do
        local c, side, w, t = edgeAt(ns, e[2])
        local m             = math.max(8, math.ceil(w / defaults.touchStep))
        local r, roofHits   = 0, 0
        local at, atRoom    = nil, nil
        walls[e[1]] = {}
        passes[e[1]] = {}
        for k = m, 0, -1 do
            local x     = w * (1.0 - k / m)
            local p     = c + side * (w * (k / m - 0.5)) + t * (e[3] * defaults.probe)
            local onMid = hit(p, mid)
            if onMid then r = r + 1 end
            if hit(p, roof) then roofHits = roofHits + 1 end
            at     = runs(walls[e[1]], at, onMid, x)
            atRoom = runs(passes[e[1]], atRoom, room(p, mid), x)
        end
        if at then walls[e[1]][#walls[e[1]] + 1] = {at, w} end
        if atRoom then passes[e[1]][#passes[e[1]] + 1] = {atRoom, w} end
        covered[e[1]] = r / (m + 1) >= defaults.covered
        cut[e[1]]     = roofHits / (m + 1) >= defaults.covered
    end
    return {covered = covered, cut = cut, walls = walls, passes = passes}
end

local function held(e)
    return e.data.snap.path and e.data.snap.width
end

local function stack(id)
    local idx = index()
    local e   = idx.byId[id]
    if not e then return nil end
    local low        = below(e, idx)
    local cover, top = false, true
    for _, o in ipairs(topo(idx).kids[e.data.key] or {}) do
        if o ~= e then
            top   = false
            cover = cover or (held(o) and not sticksOut(footprint(e.id), footprint(o.id)))
        end
    end
    local under, seen, cur = {}, {[e] = true}, low
    while cur and not seen[cur] do
        seen[cur]         = true
        under[#under + 1] = footprint(cur.id)
        cur               = below(cur, idx)
    end
    local out = #under > 0 and sticksOut(footprint(e.id), under[1])
    if #under > 0 and not out then
        local mine = footprint(e.id).poly
        for _, q in ipairs(under[1].poly) do
            if C.inPoly(mine, q) and C.polyDist(mine, q) > overhang then out = true end
        end
    end
    local h     = home(e, idx)
    local touch = touching(id)
    local level = 0
    for k, fid in ipairs(chain(id)) do
        if fid == id then level = k - 1 end
    end
    return {base = low ~= nil and held(e), cover = cover, ground = low == nil, top = top, under = under, overhang = out, level = level,
            root = h.data.key, home = baseOf(h.id), floors = #group(h.id), covered = touch and touch.covered, cut = touch and touch.cut,
            walls = touch and touch.walls, passes = touch and touch.passes, others = touch and touch.others, ring = e.data.ring, noFoot = e.data.noFoot}
end

local function driver(id)
    local idx     = index()
    local e, seen = idx.byId[id], {}
    while e and e.data.snap.path and not seen[e] do
        seen[e] = true
        local b = below(e, idx)
        if not b then break end
        e = b
    end
    return e and e.id or id
end

local function hold(on)
    if on then index(true) end
    frozen = on
end

local function ofKey(key)
    local idx = index()
    local e   = idx.byKey[key]
    return e and home(e, idx).id or nil
end

local function setData(id, b)
    C.setDynWithUndo({id}, fields.building, encode(b))
    index(true)
end

local function buildings()
    local idx = index()
    local t   = topo(idx)
    if t.buildings then return t.buildings end
    local out = {}
    for _, e in ipairs(idx.list) do
        if not below(e, idx) and not e.data.host then out[#out + 1] = {id = e.id, floors = #group(e.id)} end
    end
    t.buildings = out
    return out
end

local function moveFloor(id, dir)
    local ids = chain(id)
    local k   = nil
    for i, fid in ipairs(ids) do
        if fid == id then k = i end
    end
    local j = k and k + dir
    if not j or j < 1 or j > #ids then return false end
    local bottom   = bottomOf(ids[1])
    ids[k], ids[j] = ids[j], ids[k]
    relink(ids)
    restack(ids, bottom)
    return true
end

local function removeFloor(id)
    local ids  = chain(id)
    local rest = {}
    for _, fid in ipairs(ids) do
        if fid ~= id then rest[#rest + 1] = fid end
    end
    if #ids > 0 then restack(rest, bottomOf(ids[1])) end
    relink(rest)
    deleteUndo(id)
    return rest
end

local function setHeight(id, h)
    local obj = Store.find(id)
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        setPos(obj, i, vec3(p.x, p.y, p.z - obj:getNodeDepth(i) + h))
        setDepth(obj, i, h)
    end
    sync(id)
end

local function height(id)
    local obj = Store.find(id)
    if not obj or obj:getNodeCount() == 0 then return defaults.floor end
    local h = 0.0
    for i = 0, obj:getNodeCount() - 1 do h = h + obj:getNodeDepth(i) end
    return h / obj:getNodeCount()
end

local function hasRoof(cfg)
    local r = cfg and cfg.mods.roof
    return r ~= nil and not r.part and (r.on or next(r.faces or {})) ~= nil
end

M.copyFloors = function(id, n)
    local ids = chain(id)
    local src = Store.find(id)
    local at  = nil
    for k, fid in ipairs(ids) do
        if fid == id then at = k end
    end
    if not (src and at and n >= 1) then return false end
    local str  = dyn(src, fields.windows)
    local full = at == #ids and hasRoof(Window.parse(str))
    local h    = height(id)
    C.transaction("MageCopyFloor", function()
        local data = parse(dyn(src, fields.building)) or newData(nil)
        if not data.key then
            data.key = newKey()
            C.setDynWithUndo({id}, fields.building, encode(data))
        end
        if full then
            local low           = Window.parse(str)
            low.mods.roof.on    = nil
            low.mods.roof.faces = {}
            C.setDynWithUndo({id}, fields.windows, Window.encode(low))
        end
        for k = #ids, at + 1, -1 do settle(ids[k], bottomOf(ids[k]) + h * n) end
        local ns, wall, walk = nodesOf(src), dyn(src, fields.wall), dyn(src, fields.walk)
        local below          = data.key
        for k = 1, n do
            local c, kept = Window.parse(str) or defaultWindows(false), {}
            for _, f in ipairs(c.floors) do
                if not f.at then kept[#kept + 1] = f end
            end
            c.floors = (#kept > 0) and kept or defaultWindows(false).floors
            if k < n or not full then c.mods.roof.on, c.mods.roof.faces = nil, {} end
            local nodes = {}
            for i, nd in ipairs(ns) do nodes[i] = {pos = vec3(nd.pos.x, nd.pos.y, nd.pos.z + h * k), width = nd.width, depth = h, normal = nd.normal} end
            local d = newData(below)
            d.ring  = data.ring
            make(nodes, wall, walk, c, d)
            below = d.key
        end
        local up = ids[at + 1] and Store.find(ids[at + 1])
        if up then
            local ud = parse(dyn(up, fields.building))
            ud.below = below
            C.setDynWithUndo({ids[at + 1]}, fields.building, encode(ud))
        end
    end)
    index(true)
    return true
end

M.dropFloors = function(id, n)
    local ids = chain(id)
    local at  = nil
    for k, fid in ipairs(ids) do
        if fid == id then at = k end
    end
    n = math.min(n, (at or 1) - 1)
    if n < 1 then return false end
    local set, rest = {}, {}
    for k = at - n + 1, at do set[ids[k]] = true end
    for _, fid in ipairs(ids) do
        if not set[fid] then rest[#rest + 1] = fid end
    end
    local under = ids[at - n]
    C.transaction("MageCopyFloor", function()
        local top = Store.find(ids[#ids])
        if at == #ids and hasRoof(Window.parse(dyn(top, fields.windows))) then
            local c     = Window.parse(dyn(Store.find(under), fields.windows)) or defaultWindows(false)
            c.mods.roof = Window.parse(dyn(top, fields.windows)).mods.roof
            C.setDynWithUndo({under}, fields.windows, Window.encode(c))
        end
        restack(rest, bottomOf(ids[1]))
        relink(rest)
        for k = at, at - n + 1, -1 do deleteUndo(ids[k]) end
    end)
    index(true)
    return n, under
end

M.glassWalls = function(obj, f)
    local ring = obj and ringOf(obj)
    if not ring then return f.face and {f.face} or {} end
    if f.face and Window.wallKey(f.face) then return {f.face} end
    local out, ids = {}, C.wallIds(#ring, ring.soft, ring.ids)
    for i = 1, #ring do
        if not (ring.soft and ring.soft[i]) and (not f.face or C.wallName(ids[i]) == f.face) then out[#out + 1] = ids[i] end
    end
    return out
end

M.glassRowOf = function(cfg, fid, face)
    local obj
    for _, f in ipairs(cfg and cfg.floors or {}) do
        if f.fill and f.glass then
            obj = obj or Store.find(fid)
            for _, k in ipairs(M.glassWalls(obj, f)) do
                if k == face then return f.glass end
            end
        end
    end
    return nil
end

M.dropGlassRows = function(cfg, fid, face)
    local obj, kept, had = Store.find(fid), {}, false
    for _, f in ipairs(cfg.floors) do
        local ks, covers = (f.fill and f.glass) and M.glassWalls(obj, f) or {}, false
        for _, k in ipairs(ks) do covers = covers or k == face end
        if covers then
            had = true
            for _, k in ipairs(ks) do
                if k ~= face then
                    local row = {}
                    for key, v in pairs(f) do row[key] = v end
                    row.face        = k
                    kept[#kept + 1] = row
                end
            end
        else
            kept[#kept + 1] = f
        end
    end
    cfg.floors = kept
    if had then cfg.off[face] = nil end
    return had
end

local function hollowOf(id)
    local ids = chain(id)
    local obj = ids[1] and Store.find(ids[1])
    local cfg = obj and Window.peek(dyn(obj, fields.windows))
    return {wall = cfg and cfg.hollow and cfg.hollow.wall, open = cfg and cfg.hollow and cfg.hollow.open}
end

local function eachFloor(id, name, fn)
    local ids = chain(id)
    if #ids == 0 then return false end
    C.transaction(name, function()
        for k, fid in ipairs(ids) do
            local obj = Store.find(fid)
            local cfg = Window.parse(dyn(obj, fields.windows)) or defaultWindows(false)
            fn(cfg, height(fid), k == #ids, fid)
            C.setDynWithUndo({fid}, fields.windows, Window.encode(cfg))
        end
    end)
    index(true)
    return true
end

local function setHollow(id, wall, open)
    local done
    C.transaction("MageHollow", function()
        done = eachFloor(id, "MageHollow", function(cfg, _, top)
            cfg.hollow = wall and {wall = Window.thickOf(cfg.kind or "stone"), open = open or nil, floor = cfg.hollow and cfg.hollow.floor, top = cfg.hollow and cfg.hollow.top} or nil
            if open and top then cfg.mods.roof.on, cfg.mods.roof.faces = nil, {} end
        end)
        if wall then M.toHighGround(id) end
    end)
    return done
end

local park = {bay = 7.4, col = 0.6, slab = 0.35, memo = {}, groundStep = 2.0, style = "west", ramp = {van = "road_concrete"}}

function park.tex()
    local Structs = require("editor/mage/modules/Structs")
    local look    = Structs.looks(park.style)
    return {wall = look.side, slab = look.bottom, ramp = Structs.refOf(park.ramp)}
end

function park.row(h, wall)
    local row = windowRow(nil, park.bay, math.max(0.5, h - wall - park.slab), wall, park.col)
    row.glass = "none"
    return row
end

function park.split(rows)
    local doors, wins = {}, {}
    for _, r in ipairs(rows or {}) do
        if r.at then doors[#doors + 1] = r else wins[#wins + 1] = r end
    end
    return doors, wins
end

function park.set(id, on, opt)
    opt       = opt or {}
    local k   = 0
    local tex = on and park.tex()
    return eachFloor(id, "MageParking", function(cfg, h, _, fid)
        k                 = k + 1
        local doors, wins = park.split(cfg.floors)
        if on then
            if not cfg.hollow then cfg.hollow = {wall = Window.thickOf(cfg.kind or "stone")} end
            local was = cfg.parking
            if not was then
                cfg.hollow.floor, cfg.hollow.top = cfg.hollow.floor or tex.slab, cfg.hollow.top or tex.slab
                C.setDynWithUndo({fid}, fields.wall, tex.wall)
            end
            local full = opt.full
            if full == nil then full = (was == nil) or was.full == true end
            cfg.parking = {wall = opt.wall or (was and was.wall) or 1.1, full = full or nil, rows = was and was.rows or wins, margin = (was and was.margin) or cfg.margin}
            cfg.floors  = doors
            if not (k == 1 and full) then cfg.floors[#cfg.floors + 1] = park.row(h, cfg.parking.wall) end
            cfg.margin          = park.col
            cfg.mods.windows.on = nil
        elseif cfg.parking then
            cfg.floors = doors
            for _, r in ipairs(cfg.parking.rows or defaultWindows(false).floors) do cfg.floors[#cfg.floors + 1] = r end
            cfg.margin          = cfg.parking.margin or cfg.margin
            cfg.mods.windows.on = true
            cfg.parking         = nil
        end
    end)
end

local function swapModel(old, new, more)
    local hits = {}
    local function look(id, obj)
        local str = obj and dyn(obj, fields.windows)
        if str and str:find(old, 1, true) then hits[#hits + 1] = {id = id, str = str} end
    end
    for _, nm in ipairs(scenetree.findClassObjects(meshClass) or {}) do
        local obj = scenetree.findObject(nm)
        if obj then look(obj:getID(), obj) end
    end
    for _, id in ipairs(Store.list()) do look(id, Store.find(id)) end
    local from, to = old:gsub("%p", "%%%0"), new:gsub("%%", "%%%%")
    C.transaction("MageSwapModel", function()
        for _, h in ipairs(hits) do C.setDynWithUndo({h.id}, fields.windows, (h.str:gsub(from, to))) end
        if more then more() end
    end)
    index(true)
    return #hits
end

local function newHollow(wall)
    hollowNew = wall
end

local function touch()
    stale                  = true
    memo.others, memo.foot = {}, {}
    if next(track.scene) then blockCache.gen = -1 end
end

local function reset()
    cache, memory = {at = -math.huge, gen = cache.gen, list = {}, byId = {}, byKey = {}}, {}
    stale         = true
    track.seq     = nil
end

-- =============================================================================
-- WALLS
-- =============================================================================

local function along(ns, i, j)
    local t = vec3(ns[j].pos.x - ns[i].pos.x, ns[j].pos.y - ns[i].pos.y, 0)
    local l = t:length()
    if l < 1e-9 then return vec3(0, 0, 0), 0.0 end
    return t / l, l
end

local function wallOf(id)
    local d   = driver(id)
    local obj = Store.find(d)
    if not obj or obj:getNodeCount() < 2 then return nil end
    return {id = d, nodes = nodesOf(obj)}
end

local function span(snap, face)
    local ns, s = snap.nodes, 0.0
    if Window.isEnd(face) then
        for i = 2, #ns do
            local _, l = along(ns, i - 1, i)
            s          = s + l
        end
        return s
    end
    for _, n in ipairs(ns) do s = s + n.width end
    return s / #ns
end

local function placeWall(id, nodes)
    local obj = Store.find(id)
    if not obj then return end
    for i, n in ipairs(nodes) do
        setPos(obj, i - 1, vec3(n.pos.x, n.pos.y, n.pos.z))
        setWidth(obj, i - 1, n.width)
    end
    sync(id)
end

local function ringLook(str, from, was, now, wasRing, nowRing)
    local cfg = Window.parse(str)
    if not cfg or not from then return str end
    local oldOf = C.ringWalls(#was, wasRing and wasRing.soft)
    local newOf = C.ringWalls(#now, nowRing and nowRing.soft)
    local function line(pts, ring, of, k)
        local out, soft, j = {pts[k]}, false, k
        repeat
            for _, q in ipairs(C.ringLine(pts, ring, j)) do out[#out + 1] = vec3(q.x, q.y, 0) end
            j             = j % #pts + 1
            out[#out + 1] = pts[j]
            soft          = soft or (of[j] or j) == k
        until (of[j] or j) ~= k or j == k
        return out, soft
    end
    local function onLine(l, q)
        local best, bu, from = math.huge, 0.0, 0.0
        for m = 1, #l - 1 do
            local e  = vec3(l[m + 1].x - l[m].x, l[m + 1].y - l[m].y, 0)
            local ln = e:length()
            local t  = (ln > 1e-9) and math.max(0.0, math.min(1.0, ((q.x - l[m].x) * e.x + (q.y - l[m].y) * e.y) / (ln * ln))) or 0.0
            local d  = math.sqrt((l[m].x + e.x * t - q.x) ^ 2 + (l[m].y + e.y * t - q.y) ^ 2)
            if d < best then best, bu = d, from + ln * t end
            from = from + ln
        end
        return bu, from
    end
    local function pointOn(l, u)
        for m = 1, #l - 1 do
            local d = (l[m + 1] - l[m]):length()
            if u <= d or m == #l - 1 then return l[m] + (l[m + 1] - l[m]) * ((d > 1e-9) and math.max(0.0, math.min(1.0, u / d)) or 0.0) end
            u = u - d
        end
        return l[1]
    end
    local function bent(row, k, j)
        local ol, os = line(was, wasRing, oldOf, k)
        local nl, ns = line(now, nowRing, newOf, j)
        if not (os or ns) then return nil end
        local a      = onLine(nl, pointOn(ol, row.span[1]))
        local b, len = onLine(nl, pointOn(ol, row.span[2]))
        if a > b then a, b = b, a end
        if len < partLeast or b - a < partLeast then return false end
        return {a, b}
    end
    local function along(row, k, j)
        local a, b = was[k], was[k % #was + 1]
        local d    = C.horiz(b - a)
        local off  = (now[j] - a):dot(d)
        local len  = (now[j % #now + 1] - now[j]):dot(d)
        local lo   = math.max(row.span[1], off)
        local hi   = math.min(row.span[2], off + len)
        if len < partLeast or hi - lo < partLeast then return nil end
        return {lo - off, hi - off}
    end
    local to, seen = {}, {}
    for j = 1, #now do
        local k = from[j]
        if k then
            k       = oldOf[k] or k
            local w = newOf[j] or j
            local e = seen[k .. ">" .. w]
            if not e then
                e                   = {w = w}
                seen[k .. ">" .. w] = e
                to[k]               = to[k] or {}
                to[k][#to[k] + 1]   = e
            end
            e.start = e.start or w == j
        end
    end
    local rows = {}
    for _, row in ipairs(cfg.floors) do
        if not row.edge then
            rows[#rows + 1] = row
        else
            local k    = oldOf[row.edge] or row.edge
            local list = {}
            for _, e in ipairs(to[k] or {}) do
                if row.span or e.start then list[#list + 1] = e.w end
            end
            for n, j in ipairs(list) do
                local span = nil
                if row.span then
                    span = bent(row, k, j)
                    if span == nil then span = along(row, k, j) end
                end
                if (n == 1 or not row.at) and (span or not row.span) then
                    local copy = {}
                    for key, v in pairs(row) do copy[key] = v end
                    copy.edge  = j
                    copy.span  = span or nil
                    copy.width = span and (span[2] - span[1]) or copy.width
                    rows[#rows + 1] = copy
                end
            end
        end
    end
    cfg.floors = rows
    local roof = cfg.mods.roof
    if roof and roof.gables then
        local list = {}
        for _, g in ipairs(roof.gables) do
            for _, e in ipairs(to[oldOf[g] or g] or {}) do
                if e.start then
                    list[#list + 1] = e.w
                    break
                end
            end
        end
        roof.gables = (#list > 0) and list or nil
    end
    for _, m in pairs(cfg.mods) do
        if type(m) == "table" and m.walls then
            local list, had = {}, {}
            for _, g in ipairs(m.walls) do
                for _, e in ipairs(to[oldOf[g] or g] or {}) do
                    if not had[e.w] then list[#list + 1], had[e.w] = e.w, true end
                end
            end
            table.sort(list)
            m.walls = (#list > 0) and list or nil
            if not m.walls then m.on = false end
        end
    end
    return Window.encode(cfg)
end

local function reform(list, name)
    local function put(side)
        for _, d in ipairs(list) do
            applyNodes(d.id, d[side])
            write(d.id, fields.building, d[side .. "Data"])
            if d[side .. "Look"] then write(d.id, fields.windows, d[side .. "Look"]) end
        end
        if not memo.batch then index(true) end
    end
    editor.history:commitAction(name or "MageShape", {list = list}, function() put("old") end, function() put("new") end)
end

local function setRing(ids, pts, bulges, from, own, loose, drop, tune)
    local list = {}
    for n, fid in ipairs(ids) do
        local obj  = Store.find(fid)
        local old  = rawNodes(fid)
        local data = parse(dyn(obj, fields.building))
        if not (obj and data and data.ring and #old > 0) then return false end
        local new   = {}
        local plane = nil
        if data.tilt then
            local P = {}
            for i, q in ipairs(old) do P[i] = vec3(q[1], q[2], q[3]) end
            plane = C.planeFit(P)
        end
        local ringWas = data.ring
        local same    = from
        if not same and #pts == #old then
            same = {}
            for i = 1, #pts do same[i] = i end
        end
        data.ring  = ringList(bulges, nil, M.carryIds(ringWas, #old, #pts, bulges and bulges.soft, same))
        local spec = {}
        for _, b in ipairs(bulges and bulges.bays or {}) do spec[#spec + 1] = b end
        for _, b in ipairs(ringWas.bays or {}) do spec[#spec + 1] = b end
        data.ring.bays = bayList(spec, data.ring)
        local P        = M.bayFit(pts, data.ring)
        for i, p in ipairs(P) do new[i] = {p.x, p.y, plane and plane(p) or old[1][3], old[1][4], old[1][5], 0, 0, 1} end
        local pts = P
        if n == 1 and data.below then data.snap.path, data.snap.width = false, false end
        local look = dyn(obj, fields.windows) or ""
        local was  = {}
        for i, q in ipairs(old) do was[i] = vec3(q[1], q[2], 0) end
        local base = look
        if drop and drop.fid == fid then
            local cfg = Window.parse(look)
            for _, k in ipairs(drop.ks) do table.remove(cfg.floors, k) end
            base = Window.encode(cfg)
        end
        local after = ringLook(base, from, was, pts, ringWas, data.ring)
        if own then
            local cfg = Window.parse(after)
            for _, o in ipairs(own.edge and {own} or own) do
                local len                              = (pts[o.edge % #pts + 1] - pts[o.edge]):length()
                local row                              = windowRow(nil, len, old[1][5], 0.0, 0.0)
                row.face, row.span, row.edge, row.skin = "right", {0.0, len}, o.edge, o.skin
                cfg.floors[#cfg.floors + 1]            = row
            end
            after = Window.encode(cfg)
        end
        if tune then
            local cfg = Window.parse(after) or defaultWindows(false)
            tune(fid, cfg, data.ring)
            after = Window.encode(cfg)
        end
        list[n] = {id = fid, old = old, new = new, oldData = dyn(obj, fields.building) or "", newData = encode(data), oldLook = look, newLook = after}
    end
    local obj  = loose and Store.find(loose)
    local data = obj and parse(dyn(obj, fields.building))
    if data and (data.snap.path or data.snap.width) then
        local raw, look                 = rawNodes(loose), dyn(obj, fields.windows) or ""
        local was                       = dyn(obj, fields.building) or ""
        data.snap.path, data.snap.width = false, false
        list[#list + 1] = {id = loose, old = raw, new = raw, oldData = was, newData = encode(data), oldLook = look, newLook = look}
    end
    reform(list)
    return true
end

local function blockLook(str, long, edgeOf, wall, tall, bent, parts)
    local cfg = Window.parse(str)
    if not cfg then return str end
    local order = {"right", "end", "left", "start"}
    local rows  = {}
    local function split(f) return (parts and parts[f] and #parts[f] > 1) and parts[f] or nil end
    local function walls(f) return split(f) or (edgeOf[f] and {{edge = edgeOf[f]}}) or {} end
    for _, row in ipairs(cfg.floors) do
        rows[#rows + 1] = row
        local own       = row.at and not row.edge and split(row.face)
        if own then
            local s    = row.at * long[row.face]
            local best = own[#own]
            for k = #own, 1, -1 do
                if s <= own[k].s1 then best = own[k] end
            end
            row.edge, row.at = best.edge, math.max(0.0, math.min(1.0, (s - best.s0) / math.max(1e-6, best.s1 - best.s0)))
        end
        if row.at and (row.face == "start" or row.face == "end") then row.tight = true end
        local turned = row.style == "quarter"
        for key, mv in pairs(row.moves or {}) do
            local face = Window.keyFace(key)
            turned     = turned or mv.style == "quarter"
            if mv.dir and (face == "left" or face == "start") then mv.dir = (mv.dir == "right") and "left" or "right" end
        end
        if turned then row.mirror = true end
        if not row.face and not row.at and not row.skin and (row.depth or row.kind) then row.shallow = true end
        if row.kind == "niche" and not row.face and not row.at and not row.skin then
            local function open(f) return cfg.faces[f] and not (cfg.off and cfg.off[f]) end
            row.lone = (open("right") and "right") or (open("left") and "left") or nil
        end
    end
    local keep                 = {}
    local band, levels, banded = Window.bands(cfg)
    for _, f in ipairs(order) do
        local own = cfg.walls and cfg.walls[f]
        if own and Modules.isGlass(own:match("^@([^;]+)")) then
            keep[f] = own
        elseif banded then
            for k, fl in ipairs(band) do
                local lo, hi = math.max(0.0, levels[k - 1] or 0.0), math.min(tall, levels[k] or tall)
                for _, part in ipairs(((fl.wall or own) and hi - lo >= Window.limits.height[1]) and walls(f) or {}) do
                    local row                              = windowRow(nil, long[f], hi - lo, lo, 0.0)
                    row.face, row.span, row.edge, row.skin = "right", {0.0, long[f]}, part.edge, fl.wall or own
                    rows[#rows + 1]                        = row
                end
            end
        elseif own then
            for _, part in ipairs(walls(f)) do
                local row                              = windowRow(nil, long[f], tall, 0.0, 0.0)
                row.face, row.span, row.edge, row.skin = "right", {0.0, long[f]}, part.edge, own
                rows[#rows + 1]                        = row
            end
        end
    end
    for _, fl in ipairs(band) do fl.wall = nil end
    cfg.floors = rows
    cfg.walls  = keep
    local roof = cfg.mods.roof
    local some = roof and roof.on
    for _, f in ipairs(order) do some = some or (roof and roof.faces and roof.faces[f] == true) end
    if some then
        roof.walk = (roof.mat == nil) or nil
        if roof.shape == "shed" then
            roof.gables = {edgeOf["end"], edgeOf.start}
            for _, part in ipairs(walls((roof.high == "right") and "right" or "left")) do roof.gables[#roof.gables + 1] = part.edge end
        elseif roof.shape ~= "hip" and roof.shape ~= "mansard" then
            roof.gables = {edgeOf["end"], edgeOf.start}
        end
        local was, deep  = roof.shape or "gable", Window.modValue(roof, "depth")
        local L, W, part = long.right, long["end"], roof.part
        local rc         = (part == "start" and {0.0, 0.0, math.min(deep, L), W}) or (part == "end" and {math.max(0.0, L - deep), 0.0, L, W})
                           or (part == "right" and {0.0, 0.0, L, math.min(deep, W)}) or (part == "left" and {0.0, math.max(0.0, W - deep), L, W}) or nil
        if rc and not bent and (rc[3] - rc[1] < L - 1e-6 or rc[4] - rc[2] < W - 1e-6) then
            local side = part == "right" or part == "left"
            local mine = {x = (rc[1] + rc[3]) / 2.0, y = (rc[2] + rc[4]) / 2.0, shape = side and "shed" or was, high = side and ((part == "right") and "left" or "right") or roof.high}
            local rest = side and {x = L / 2.0, y = (part == "right") and (rc[4] + W) / 2.0 or rc[2] / 2.0, shape = "flat", plain = true}
                         or {x = (part == "start") and (rc[3] + L) / 2.0 or rc[1] / 2.0, y = W / 2.0, shape = "flat", plain = true}
            roof.ring = {cuts = {}, rects = {rc}, at = {mine, rest}}
        end
        roof.shape, roof.part, roof.high = (roof.shape == "mansard") and "mansard" or nil, nil, nil
    end
    return Window.encode(cfg)
end

local lineLength = C.lineLen

local function fitSides(sides, nodes)
    local right, left = sides.right, sides.left
    local n           = #right
    local rough       = {}
    local picks       = {{}, {}}
    local function turn(line, i)
        local j, k = i - 1, i + 1
        while j > 1 and (line[i] - line[j]):length() < fitChord do j = j - 1 end
        while k < n and (line[k] - line[i]):length() < fitChord do k = k + 1 end
        local a, b = line[i] - line[j], line[k] - line[i]
        return (a:length() >= fitChord and b:length() >= fitChord) and a:normalized():dot(b:normalized()) or 1.0
    end
    local function kink(line, i)
        local own = turn(line, i)
        if own >= fitTurn then return false, own end
        local near = {}
        for j = math.max(2, i - 2 * fitSkip), math.min(n - 1, i + 2 * fitSkip) do
            if (line[j] - line[i]):length() >= 2.0 * fitChord then near[#near + 1] = math.acos(math.max(-1.0, math.min(1.0, turn(line, j)))) end
        end
        table.sort(near)
        local usual = near[math.ceil(#near / 2)] or 0.0
        return math.acos(math.max(-1.0, math.min(1.0, own))) > 3.0 * usual + math.rad(3.0), own
    end
    local skip = {{}, {}}
    for i = 2, n - 1 do
        local kr, r = kink(right, i)
        local kl, l = kink(left, i)
        for j = math.max(1, i - fitSkip), math.min(n, i + fitSkip) do
            if kr and r < fitRough then skip[1][j], rough[j] = true, true end
            if kl and l < fitRough then skip[2][j], rough[j] = true, true end
        end
        if kr and kl and r < fitSharp and l < fitSharp then picks[1][i], picks[2][n - i + 1] = "hard", "hard" end
    end
    for k = 2, #nodes - 1 do
        local best, bestD = nil, math.huge
        for i = 2, n - 1 do
            local c = (right[i] + left[i]) * 0.5
            local d = (c.x - nodes[k][1]) ^ 2 + (c.y - nodes[k][2]) ^ 2
            if d < bestD and not rough[i] then best, bestD = i, d end
        end
        if best then picks[1][best], picks[2][n - best + 1] = true, true end
    end
    local dense = {}
    for i = 2, n - 1 do
        if not skip[1][i] then dense[#dense + 1] = {p = right[i], side = 1, at = i} end
        if not skip[2][i] then dense[#dense + 1] = {p = left[i], side = 2, at = n - i + 1} end
    end
    local pts, ring, ids, parts
    for round = 0, fitMost do
        pts, ring, ids, parts = {}, {soft = {}}, {}, {right = {}, left = {}}
        for side = 1, 2 do
            local list = {}
            for at in pairs(picks[side]) do list[#list + 1] = at end
            table.sort(list)
            local line = (side == 1) and right or left
            local name = (side == 1) and "right" or "left"
            local function put(i, soft, id)
                pts[#pts + 1]   = (side == 1) and line[i] or line[n - i + 1]
                ring[#pts]      = 0.0
                ring.soft[#pts] = soft
                ids[#pts]       = id
                if id and id:find(name, 1, true) == 1 then parts[name][#parts[name] + 1] = {edge = #pts, from = i} end
            end
            put(1, false, name)
            for _, at in ipairs(list) do
                local hard = picks[side][at] == "hard"
                put(at, not hard, hard and (name .. (#parts[name] + 1)) or nil)
            end
            put(n, false, (side == 1) and "end" or "start")
            local run, own = {0.0}, parts[name]
            for i = 2, n do run[i] = run[i - 1] + (line[i] - line[i - 1]):length() end
            if side == 2 then
                for i = 1, n do run[i] = run[n] - run[i] end
            end
            for k, part in ipairs(own) do
                local to         = own[k + 1] and own[k + 1].from or n
                local a          = (side == 1) and part.from or (n - part.from + 1)
                local b          = (side == 1) and to or (n - to + 1)
                part.s0, part.s1 = math.min(run[a], run[b]), math.max(run[a], run[b])
            end
        end
        local path       = C.ringPath(pts, ring)
        local worst, hit = fitTol, nil
        for _, d in ipairs(dense) do
            local far = C.polyDist(path, d.p)
            if far > worst and not picks[d.side][d.at] then worst, hit = far, d end
        end
        if not hit or round == fitMost then break end
        picks[hit.side][hit.at] = true
    end
    local count = {0, 0}
    for side = 1, 2 do
        for _ in pairs(picks[side]) do count[side] = count[side] + 1 end
    end
    local edgeOf = {right = 1, ["end"] = 2 + count[1], left = 3 + count[1], start = 4 + count[1] + count[2]}
    local long   = {right = lineLength(right), left = lineLength(left), ["end"] = (left[n] - right[n]):length(), start = (left[1] - right[1]):length()}
    for _, name in ipairs({"right", "left"}) do
        table.sort(parts[name], function(a, b) return a.s0 < b.s0 end)
    end
    return pts, ring, edgeOf, long, ids, parts
end

local function fitLoop(sides, nodes)
    local function clean(src)
        local out = {}
        for _, q in ipairs(src) do
            if #out == 0 or (q - out[#out]):length() > 1e-3 then out[#out + 1] = q end
        end
        if #out > 3 and (out[1] - out[#out]):length() <= 1e-3 then out[#out] = nil end
        local area = 0.0
        for i = 1, #out do
            local q, r = out[i], out[i % #out + 1]
            area       = area + q.x * r.y - r.x * q.y
        end
        return out, area
    end
    local right, ra = clean(sides.right)
    local left, la  = clean(sides.left)
    local flip      = math.abs(la) > math.abs(ra)
    local src, area = flip and left or right, flip and la or ra
    local n         = #src
    if n < 4 then return nil end
    local from, near = 1, math.huge
    for i, q in ipairs(src) do
        local d = (q.x - nodes[1][1]) ^ 2 + (q.y - nodes[1][2]) ^ 2
        if d < near then from, near = i, d end
    end
    local line = {}
    for k = 0, n - 1 do line[k + 1] = src[((area < 0) and (from - k - 1) or (from + k - 1)) % n + 1] end
    local function at(i) return line[(i - 1) % n + 1] end
    local function turn(i)
        local j, k = i - 1, i + 1
        while j > i - n and (at(i) - at(j)):length() < fitChord do j = j - 1 end
        while k < i + n and (at(k) - at(i)):length() < fitChord do k = k + 1 end
        local a, b = at(i) - at(j), at(k) - at(i)
        return (a:length() >= fitChord and b:length() >= fitChord) and a:normalized():dot(b:normalized()) or 1.0
    end
    local picks = {"hard"}
    for i = 2, n do
        local own = turn(i)
        if own < fitSharp then
            local near = {}
            for j = i - 2 * fitSkip, i + 2 * fitSkip do
                if (at(j) - at(i)):length() >= 2.0 * fitChord then near[#near + 1] = math.acos(math.max(-1.0, math.min(1.0, turn(j)))) end
            end
            table.sort(near)
            if math.acos(math.max(-1.0, math.min(1.0, own))) > 3.0 * (near[math.ceil(#near / 2)] or 0.0) + math.rad(3.0) then picks[i] = "hard" end
        end
    end
    for k = 2, #nodes - 1 do
        local best, bestD = nil, math.huge
        for i = 2, n do
            local d = (line[i].x - nodes[k][1]) ^ 2 + (line[i].y - nodes[k][2]) ^ 2
            if d < bestD then best, bestD = i, d end
        end
        if best and not picks[best] then picks[best] = true end
    end
    local run, hard = {0.0}, 0
    for i = 2, n + 1 do run[i] = run[i - 1] + (at(i) - at(i - 1)):length() end
    for i = 1, n do
        if picks[i] == "hard" then hard = hard + 1 end
    end
    for k = 1, hardLeast - hard do
        local best, bestD = nil, math.huge
        for i = 2, n do
            local d = math.abs(run[i] - run[n + 1] * k / (hardLeast - hard + 1))
            if d < bestD and picks[i] ~= "hard" then best, bestD = i, d end
        end
        if best then picks[best] = "hard" end
    end
    local pts, ring, ids, parts
    for round = 0, fitMost do
        pts, ring, ids, parts = {}, {soft = {}}, {}, {right = {}, left = {}}
        for i = 1, n do
            if picks[i] then
                local hard      = picks[i] == "hard"
                pts[#pts + 1]   = line[i]
                ring[#pts]      = 0.0
                ring.soft[#pts] = not hard
                if hard then
                    local own = parts.right
                    ids[#pts] = (#own == 0) and "right" or ("right" .. (#own + 1))
                    if own[#own] then own[#own].s1 = run[i] end
                    own[#own + 1] = {edge = #pts, from = i, s0 = run[i], s1 = run[n + 1]}
                end
            end
        end
        local path       = C.ringPath(pts, ring)
        local worst, hit = fitTol, nil
        for i = 2, n do
            local far = picks[i] and 0.0 or C.polyDist(path, line[i])
            if far > worst then worst, hit = far, i end
        end
        if not hit or round == fitMost then break end
        picks[hit] = true
    end
    local wide, all, open = nodes[1][4], 0.0, 0.0
    for k = 2, #nodes do
        open = all
        all  = all + math.sqrt((nodes[k][1] - nodes[k - 1][1]) ^ 2 + (nodes[k][2] - nodes[k - 1][2]) ^ 2)
    end
    return pts, ring, {right = 1}, {right = run[n + 1], left = run[n + 1], ["end"] = wide, start = wide}, ids, parts, {flip = flip, span = open / math.max(1e-6, all)}
end

local function loopLook(str, how)
    local cfg = Window.parse(str)
    if not cfg then return str end
    local function swap(t)
        if how.flip and t then t.right, t.left = t.left, t.right end
    end
    swap(cfg.faces)
    swap(cfg.off)
    swap(cfg.walls)
    for _, row in ipairs(cfg.floors) do
        if row.face == "left" or row.face == "right" then
            if row.at then row.at = row.at * how.span end
            if how.flip then
                row.face = (row.face == "left") and "right" or "left"
                if row.at then row.at = 1.0 - row.at end
            end
        end
    end
    return Window.encode(cfg)
end

M.asRing = function(old, look)
    local wall   = defaults.ringWall
    local a, b   = old[1], old[#old]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local len    = math.sqrt(dx * dx + dy * dy)
    if #old < 2 or len < 1e-3 then return nil end
    dx, dy     = dx / len, dy / len
    local tilt = false
    for _, q in ipairs(old) do
        if math.abs(q[3] - a[3]) > straightTol then tilt = true end
        if math.abs((q[1] - a[1]) * dy - (q[2] - a[2]) * dx) > straightTol or math.abs(q[4] - a[4]) > straightTol then return nil end
    end
    local h   = a[4] / 2.0
    local pts = {{a[1] + dy * h, a[2] - dx * h, a[3]}, {b[1] + dy * h, b[2] - dx * h, b[3]}, {b[1] - dy * h, b[2] + dx * h, b[3]}, {a[1] - dy * h, a[2] + dx * h, a[3]}}
    local new = {}
    for i, q in ipairs(pts) do new[i] = {q[1], q[2], q[3], wall, a[5], 0, 0, 1} end
    local edgeOf = {right = 1, ["end"] = 2, left = 3, start = 4}
    return new, ringList({0.0, 0.0, 0.0, 0.0}, nil, {"right", "end", "left", "start"}), blockLook(look, {right = len, left = len, ["end"] = a[4], start = a[4]}, edgeOf, wall, a[5]), tilt or nil
end

M.setTilt = function(id, on)
    local list = {}
    for _, fid in ipairs(chain(id)) do
        local obj  = Store.find(fid)
        local old  = rawNodes(fid)
        local data = parse(dyn(obj, fields.building))
        if not (obj and data and data.ring and #old > 0) then return false end
        local top, gMax, ground = -math.huge, -math.huge, {}
        for i, q in ipairs(old) do
            top     = math.max(top, q[3])
            local t = core_terrain.getTerrainHeight(vec3(q[1], q[2], 0))
            ground[i] = (t and t > -1e6) and t or nil
            if ground[i] then gMax = math.max(gMax, ground[i]) end
        end
        local new = {}
        for i, q in ipairs(old) do
            local z = top
            if on and ground[i] then z = top - (gMax - ground[i]) end
            new[i] = {q[1], q[2], z, q[4], q[5], q[6], q[7], q[8]}
        end
        local look = dyn(obj, fields.windows) or ""
        local was  = dyn(obj, fields.building) or ""
        data.tilt  = on or nil
        list[#list + 1] = {id = fid, old = old, new = new, oldData = was, newData = encode(data), oldLook = look, newLook = look}
    end
    if #list == 0 then return false end
    reform(list)
    return true
end

M.setFoot = function(id, on)
    local list = {}
    for _, fid in ipairs(group(id)) do
        local obj  = Store.find(fid)
        local old  = rawNodes(fid)
        local data = parse(dyn(obj, fields.building))
        if obj and data and data.ring and #old > 0 and (data.noFoot ~= true) ~= on then
            local look  = dyn(obj, fields.windows) or ""
            local was   = dyn(obj, fields.building) or ""
            data.noFoot = not on or nil
            list[#list + 1] = {id = fid, old = old, new = old, oldData = was, newData = encode(data), oldLook = look, newLook = look}
        end
    end
    if #list == 0 then return false end
    reform(list, "MageGroundWalls")
    return true
end

local function toRing(id, sidesOf, floors)
    local ids, list = floors or chain(id), {}
    local wall      = defaults.ringWall
    local bent, fit = false, nil
    for n, fid in ipairs(ids) do
        local obj  = Store.find(fid)
        local old  = rawNodes(fid)
        local data = parse(dyn(obj, fields.building))
        if not (obj and data) or data.ring or #old < 2 then return nil end
        local a, b   = old[1], old[#old]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local len    = math.sqrt(dx * dx + dy * dy)
        local loop   = len < 1e-3 and #old > 3
        if len < 1e-3 and not loop then return nil end
        if loop then dx, dy = 1.0, 0.0 else dx, dy = dx / len, dy / len end
        local straight, tilt = not loop, false
        for _, q in ipairs(old) do
            if math.abs(q[3] - a[3]) > straightTol then tilt = true end
            if math.abs((q[1] - a[1]) * dy - (q[2] - a[2]) * dx) > straightTol or math.abs(q[4] - a[4]) > straightTol then straight = false end
        end
        local function zAt(p)
            local best, bz = math.huge, a[3]
            for k = 1, #old - 1 do
                local q, r   = old[k], old[k + 1]
                local ex, ey = r[1] - q[1], r[2] - q[2]
                local l2     = ex * ex + ey * ey
                local t      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((p.x - q[1]) * ex + (p.y - q[2]) * ey) / l2)) or 0.0
                local d      = (q[1] + ex * t - p.x) ^ 2 + (q[2] + ey * t - p.y) ^ 2
                if d < best then best, bz = d, q[3] + (r[3] - q[3]) * t end
            end
            return bz
        end
        local h                  = a[4] / 2.0
        local new                = {}
        local pts                = {vec3(a[1] + dy * h, a[2] - dx * h, 0), vec3(b[1] + dy * h, b[2] - dx * h, 0), vec3(b[1] - dy * h, b[2] + dx * h, 0), vec3(a[1] - dy * h, a[2] + dx * h, 0)}
        local ring, edgeOf, long = {0.0, 0.0, 0.0, 0.0}, {right = 1, ["end"] = 2, left = 3, start = 4}, {right = len, left = len, ["end"] = a[4], start = a[4]}
        local ids, parts         = {"right", "end", "left", "start"}, nil
        if not straight then
            local sides = sidesOf and sidesOf(fid)
            if not sides then return nil, "bent" end
            local same = fit ~= nil and #fit.old == #old
            for i = 1, same and #old or 0 do
                local q, r = old[i], fit.old[i]
                if math.abs(q[1] - r[1]) > straightTol or math.abs(q[2] - r[2]) > straightTol or math.abs(q[4] - r[4]) > straightTol then same = false end
            end
            if not same then fit = {old = old, (loop and fitLoop or fitSides)(sides, old)} end
            if not fit[1] then return nil end
            pts, ring, edgeOf, long, ids, parts = fit[1], fit[2], fit[3], fit[4], fit[5], fit[6]
            bent                                = true
        end
        for i, q in ipairs(pts) do new[i] = {q.x, q.y, tilt and zAt(q) or a[3], wall, a[5], 0, 0, 1} end
        data.ring   = ringList(ring, nil, ids)
        data.tilt   = tilt or nil
        data.noFoot = true
        if data.straight and not data.back then
            local back = M.asRing(data.straight, "")
            if back then data.straight, data.back = back, ringList({0.0, 0.0, 0.0, 0.0}, nil, {"right", "end", "left", "start"}) else data.straight = nil end
        end
        local look = dyn(obj, fields.windows) or ""
        list[n]    = {id = fid, old = old, new = new, oldData = dyn(obj, fields.building) or "", newData = encode(data), oldLook = look, newLook = blockLook(loop and loopLook(look, fit[7]) or look, long, edgeOf, wall, a[5], not straight, parts)}
    end
    if #list == 0 then return nil end
    reform(list)
    pack(ids)
    return ids[1], bent and "bent" or nil
end

local function lookOf(fid)
    local obj = Store.find(fid)
    return {[fields.windows] = dyn(obj, fields.windows) or "", [fields.wall] = dyn(obj, fields.wall) or "", [fields.walk] = dyn(obj, fields.walk) or ""}
end

local function setLook(fid, look)
    C.transaction("MagePasteLook", function()
        for k, v in pairs(look) do
            if (dyn(Store.find(fid), k) or "") ~= v then C.setDynWithUndo({fid}, k, v) end
        end
    end)
    index(true)
end

local function cutsOf(ids)
    local out = {}
    for f, fid in ipairs(ids) do
        local obj  = Store.find(fid)
        local cfg  = obj and Window.peek(dyn(obj, fields.windows))
        local ring = obj and ringOf(obj)
        for k, row in ipairs(cfg and cfg.floors or {}) do
            if row.span and not (row.edge and not (ring and row.edge <= #ring)) then
                out[#out + 1] = {fid = fid, floor = f, k = k, face = row.face, span = row.span, sill = row.sill, height = row.height, glass = row.glass, edge = row.edge,
                                 skin = row.skin}
            end
        end
    end
    return out
end

local function editCut(fid, k, fn)
    local obj = Store.find(fid)
    local cfg = obj and Window.parse(dyn(obj, fields.windows))
    if not (cfg and cfg.floors[k] and cfg.floors[k].span) then return false end
    fn(cfg)
    C.setDynWithUndo({fid}, fields.windows, Window.encode(cfg))
    index(true)
    return true
end

local function dropCut(fid, k)
    return editCut(fid, k, function(cfg) table.remove(cfg.floors, k) end)
end

local function toggleGable(fid, edge)
    local ids = chain(fid)
    local top = ids[#ids]
    local obj = top and Store.find(top)
    local cfg = obj and Window.parse(dyn(obj, fields.windows))
    if not (cfg and cfg.mods.roof.on and ringOf(obj)) then return nil end
    local list, had = {}, false
    for _, g in ipairs(cfg.mods.roof.gables or {}) do
        if g == edge then had = true else list[#list + 1] = g end
    end
    if not had then list[#list + 1] = edge end
    table.sort(list)
    cfg.mods.roof.gables = (#list > 0) and list or nil
    C.setDynWithUndo({top}, fields.windows, Window.encode(cfg))
    index(true)
    return not had
end

local function setPart(fid, k, v)
    return editCut(fid, k, function(cfg)
        local row = cfg.floors[k]
        if v.kind == "skin" then
            row.skin, row.glass = v.skin or row.skin or dyn(Store.find(fid), fields.wall) or defaults.wall, nil
        elseif v.kind then
            row.skin, row.glass = nil, v.kind
        elseif v.skin then
            row.skin = v.skin
        end
        if v.from or v.to then
            local a, b = v.from or row.span[1], v.to or row.span[2]
            if b - a >= partLeast then row.span, row.width = {a, b}, b - a end
        end
        if v.bottom or v.top then
            local lo, hi = v.bottom or row.sill, v.top or (row.sill + row.height)
            if hi - lo >= partLeast then row.sill, row.height = lo, hi - lo end
        end
    end)
end

local function view(list)
    local ids = (type(list) == "table") and list or group(list)
    if #ids == 0 then ids = {list} end
    local lo, hi = vec3(math.huge, math.huge, math.huge), vec3(-math.huge, -math.huge, -math.huge)
    for _, fid in ipairs(ids) do
        local f = footprint(fid)
        for _, p in ipairs(f.poly) do
            lo.x, lo.y = math.min(lo.x, p.x), math.min(lo.y, p.y)
            hi.x, hi.y = math.max(hi.x, p.x), math.max(hi.y, p.y)
        end
        lo.z, hi.z = math.min(lo.z, f.base), math.max(hi.z, f.top)
    end
    local ns = nodesOf(Store.find(ids[1]))
    local t  = along(ns, 1, #ns)
    if t:length() < 1e-9 then t = vec3(1, 0, 0) end
    return {center = (lo + hi) / 2.0, right = vec3(t.y, -t.x, 0), size = (hi - lo):length()}
end

-- =============================================================================
-- PARTS
-- =============================================================================

local function blocks(p)
    local idx = index()
    if blockCache.gen ~= idx.gen or blockCache.seq ~= Store.changes() then
        local ch    = Store.since(blockCache.seq)
        local roots = blockCache.gen == idx.gen and blockCache.roots or nil
        for id in pairs(ch or {}) do
            local r = blockCache.owner and blockCache.owner[id]
            if r and not Store.find(r.ids[1]) then roots = nil end
        end
        if ch and roots and blockCache.owner and not blockCache.scene then
            local seen, all = blockCache.seen, blockCache.all
            for id in pairs(ch) do
                local r = blockCache.owner[id]
                if r then
                    seen[r.ids[1]], all = nil, nil
                    r.at                = Store.find(r.ids[1]):getNodePosition(0)
                end
            end
            blockCache = {gen = idx.gen, seq = Store.changes(), roots = roots, seen = seen, all = all, owner = blockCache.owner, scene = false}
        else
            if not roots then
                roots = {}
                for _, bld in ipairs(buildings()) do
                    for _, prt in ipairs(parts(bld.id)) do
                        local o = Store.find(prt.ids[1])
                        if o then roots[#roots + 1] = {ids = prt.ids, home = bld.id, at = o:getNodePosition(0)} end
                    end
                end
            end
            local seen, all    = {}, roots == blockCache.roots and blockCache.all or nil
            local owner, scene = {}, false
            for _, r in ipairs(roots) do
                local f    = blockCache.seen[r.ids[1]]
                local keep = ch and f and #f.ids == #r.ids and f.home == r.home
                for i, id in ipairs(r.ids) do
                    owner[id] = r
                    scene = scene or not Store.isGhost(id)
                    keep  = keep and f.ids[i] == id and not ch[id] and Store.isGhost(id)
                end
                if keep then seen[r.ids[1]] = f else all = nil end
                if not keep and ch then
                    for _, id in ipairs(r.ids) do
                        if ch[id] then r.at = Store.find(r.ids[1]):getNodePosition(0) break end
                    end
                end
            end
            blockCache = {gen = idx.gen, seq = Store.changes(), roots = roots, seen = seen, all = all, owner = owner, scene = scene}
        end
    end
    if not p and blockCache.all then return blockCache.all end
    local list = {}
    for _, r in ipairs(blockCache.roots) do
        if not p or (r.at.x - p.x) ^ 2 + (r.at.y - p.y) ^ 2 < blockReach * blockReach then
            local f = blockCache.seen[r.ids[1]]
            if not f then
                local lo, hi = footprint(r.ids[1]), footprint(r.ids[#r.ids])
                f            = {root = r.ids[1], home = r.home, floors = #r.ids, poly = lo.poly, lo = lo.base, hi = hi.top, floor = height(r.ids[1]), ids = r.ids}
                blockCache.seen[r.ids[1]] = f
            end
            list[#list + 1] = f
        end
    end
    if not p then blockCache.all = list end
    return list
end

local function ringDocked(id, h, idx, want, step)
    local ns   = nodesOf(Store.find(id))
    local poly = footprint(h.id).poly
    local nw   = #ns
    if nw < 3 or #poly < 3 then return nil end
    local function edges(pts, at)
        local out = {}
        for i = 1, #pts do
            local a, b = at(pts[i]), at(pts[i % #pts + 1])
            local d    = vec3(b.x - a.x, b.y - a.y, 0)
            local el   = d:length()
            if el > 1e-6 then out[#out + 1] = {a = vec3(a.x, a.y, 0), d = d / el, el = el} end
        end
        return out
    end
    local own   = edges(ns, function(n) return n.pos end)
    local hosts = edges(poly, function(p) return p end)
    local function gap(e, p)
        local u = math.max(0.0, math.min(e.el, (p.x - e.a.x) * e.d.x + (p.y - e.a.y) * e.d.y))
        return math.sqrt((e.a.x + e.d.x * u - p.x) ^ 2 + (e.a.y + e.d.y * u - p.y) ^ 2), u
    end
    local face, hb, bestD = nil, nil, math.huge
    for _, f in ipairs(own) do
        local m = f.a + f.d * (f.el / 2.0)
        for _, g in ipairs(hosts) do
            if math.abs(f.d.x * g.d.x + f.d.y * g.d.y) > 0.9 then
                local dd = gap(g, m)
                if dd < bestD then face, hb, bestD = f, g, dd end
            end
        end
    end
    if not face then return nil end
    local m0   = face.a + face.d * (face.el / 2.0)
    want       = want and vec3(want.x, want.y, 0) or m0
    local _, u = gap(hb, want)
    if step then u = roundNear(u, step) end
    local half = math.min(face.el / 2.0, hb.el / 2.0)
    u          = math.max(half, math.min(hb.el - half, u))
    local m1   = hb.a + hb.d * u
    local t1   = (face.d.x * hb.d.x + face.d.y * hb.d.y >= 0) and hb.d or hb.d * -1.0
    local cs   = face.d.x * t1.x + face.d.y * t1.y
    local sn   = face.d.x * t1.y - face.d.y * t1.x
    local out  = {}
    for k, fid in ipairs(chain(id)) do
        local f = idx.byId[fid]
        if k == 1 or not f.data.snap.path then
            local old, new = nodesOf(Store.find(fid)), {}
            for i, nd in ipairs(old) do
                local dx, dy = nd.pos.x - m0.x, nd.pos.y - m0.y
                new[i]       = {pos = vec3(m1.x + dx * cs - dy * sn, m1.y + dx * sn + dy * cs, nd.pos.z), width = nd.width}
            end
            out[#out + 1] = {id = fid, old = old, new = new}
        end
    end
    return out
end

docked = function(id, want, step)
    local idx = index()
    local e   = idx.byId[id]
    local h   = e and e.data.host and idx.byKey[e.data.host]
    if not h or root(e, idx) ~= e then return nil end
    if ringOf(Store.find(id)) then return ringDocked(id, h, idx, want, step) end
    local ns           = nodesOf(Store.find(id))
    local len          = span({nodes = ns}, "start")
    local c0, _, w, t0 = edgeAt(ns, len / 2.0)
    local poly, area   = footprint(h.id).poly, 0.0
    want               = want or c0
    for i = 1, #poly do
        local a, b = poly[i], poly[i % #poly + 1]
        area       = area + a.x * b.y - b.x * a.y
    end
    local best, bestD = nil, math.huge
    for i = 1, #poly do
        local a, b = poly[i], poly[i % #poly + 1]
        local d    = vec3(b.x - a.x, b.y - a.y, 0)
        local el   = d:length()
        if el > 1e-6 then
            d       = d / el
            local u = math.max(0.0, math.min(el, (want.x - a.x) * d.x + (want.y - a.y) * d.y))
            local q = vec3(a.x + d.x * u, a.y + d.y * u, 0)
            local g = math.sqrt((q.x - want.x) ^ 2 + (q.y - want.y) ^ 2)
            if g < bestD then best, bestD = {a = a, d = d, el = el, u = u}, g end
        end
    end
    if not best then return nil end
    local half = math.min(len / 2.0, best.el / 2.0)
    local u    = best.u
    if step then u = roundNear(u, step) end
    u            = math.max(half, math.min(best.el - half, u))
    local n      = vec3(best.d.y, -best.d.x, 0) * ((area >= 0) and 1.0 or -1.0)
    local c1     = vec3(best.a.x + best.d.x * u, best.a.y + best.d.y * u, 0) + n * (w / 2.0)
    local t1     = vec3(-n.y, n.x, 0)
    local cs, sn = t0.x * t1.x + t0.y * t1.y, t0.x * t1.y - t0.y * t1.x
    local out    = {}
    for k, fid in ipairs(chain(id)) do
        local f = idx.byId[fid]
        if k == 1 or not f.data.snap.path then
            local old, new = nodesOf(Store.find(fid)), {}
            for i, nd in ipairs(old) do
                local dx, dy = nd.pos.x - c0.x, nd.pos.y - c0.y
                new[i]       = {pos = vec3(c1.x + dx * cs - dy * sn, c1.y + dx * sn + dy * cs, nd.pos.z), width = nd.width}
            end
            out[#out + 1] = {id = fid, old = old, new = new}
        end
    end
    return out
end

local function faceDir(id, face)
    local obj = Store.find(id)
    if not obj or obj:getNodeCount() < 2 then return nil end
    local ns = nodesOf(obj)
    if face == "start" then return (along(ns, 2, 1)) end
    if face == "end" then return (along(ns, #ns - 1, #ns)) end
    local _, side = edgeAt(ns, span({nodes = ns}, "start") / 2.0)
    return (face == "right") and side or side * -1.0
end

local function faceToward(id, dir)
    local best, bestD = nil, 0.7
    for _, f in ipairs(Window.faceKeys) do
        local d = faceDir(id, f)
        local v = d and (d.x * dir.x + d.y * dir.y) or -1.0
        if v > bestD then best, bestD = f, v end
    end
    return best
end

local function faceLines(id)
    local obj = Store.find(id)
    if not obj or obj:getNodeCount() < 2 then return nil end
    local f, n = footprint(id), obj:getNodeCount()
    local poly = f.poly
    if f.ring then
        local loop = {}
        for i, p in ipairs(poly) do loop[i] = p end
        loop[#loop + 1] = poly[1]
        return {right = loop, left = {}, start = {}, ["end"] = {}}, f.base, f.top, poly
    end
    local lines = {right = {}, left = {}, start = {poly[#poly], poly[1]}, ["end"] = {poly[n], poly[n + 1]}}
    for i = 1, n do lines.right[i] = poly[i] end
    for i = n + 1, #poly do lines.left[#lines.left + 1] = poly[i] end
    return lines, f.base, f.top, poly
end

local function faceAt(id, p)
    local lines = faceLines(id)
    if not lines then return nil end
    local best, bestD = nil, math.huge
    for _, f in ipairs(Window.faceKeys) do
        local l = lines[f]
        local m = math.huge
        for i = 1, #l - 1 do m = math.min(m, C.polyDist({l[i], l[i + 1]}, p)) end
        if m < bestD then best, bestD = f, m end
    end
    return best
end

local function removePart(ids)
    local gone = {}
    for _, fid in ipairs(ids) do gone[fid] = true end
    local all, rest = chain(ids[1]), {}
    for _, fid in ipairs(all) do
        if not gone[fid] then rest[#rest + 1] = fid end
    end
    C.transaction("MageRemovePart", function()
        if #rest > 0 then
            restack(rest, bottomOf(all[1]))
            relink(rest)
        end
        for _, fid in ipairs(ids) do deleteUndo(fid) end
    end)
    index(true)
    return rest
end

local function placeAll(list, key)
    for _, w in ipairs(list) do placeWall(w.id, w[key]) end
end

local function commitMove(list)
    editor.history:commitAction("MageMovePart", {list = list}, function(data) placeAll(data.list, "old") end, function(data) placeAll(data.list, "new") end)
end

function park.groundHigh(id)
    local f = footprint(id)
    if not (f and f.poly and #f.poly >= 3) then return nil end
    local lo, hi = vec3(math.huge, math.huge, 0), vec3(-math.huge, -math.huge, 0)
    local best   = -math.huge
    local function probe(x, y)
        local t = core_terrain.getTerrainHeight(vec3(x, y, 0))
        if t and t > -1e6 then best = math.max(best, t) end
    end
    for _, q in ipairs(f.poly) do
        lo.x, lo.y, hi.x, hi.y = math.min(lo.x, q.x), math.min(lo.y, q.y), math.max(hi.x, q.x), math.max(hi.y, q.y)
        probe(q.x, q.y)
    end
    for x = lo.x + park.groundStep / 2.0, hi.x, park.groundStep do
        for y = lo.y + park.groundStep / 2.0, hi.y, park.groundStep do
            if C.inPoly(f.poly, vec3(x, y, 0)) then probe(x, y) end
        end
    end
    if best == -math.huge then return nil end
    return best, f.base
end

function park.liftBy(ids, dz)
    local list = {}
    for _, fid in ipairs(ids) do
        local obj = Store.find(fid)
        if obj then
            local old, new = {}, {}
            for i = 0, obj:getNodeCount() - 1 do
                local p, w = obj:getNodePosition(i), obj:getNodeWidth(i)
                old[#old + 1] = {pos = vec3(p.x, p.y, p.z), width = w}
                new[#new + 1] = {pos = vec3(p.x, p.y, p.z + dz), width = w}
            end
            list[#list + 1] = {id = fid, old = old, new = new}
        end
    end
    placeAll(list, "new")
    commitMove(list)
    index(true)
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults       = defaults
M.snapKeys       = snapKeys
M.parse          = parse
M.encode         = encode
M.newData        = newData
M.ringList       = ringList
M.defaultWindows = defaultWindows
M.configure      = configure
M.dataOf         = dataOf
M.peek = function(id)
    if not (id and Store.isGhost(id)) then return id and dataOf(id) or nil end
    local e = index(track.seq ~= Store.changes()).byId[id]
    return e and e.data or nil
end
M.index    = index
M.hold     = hold
M.chain    = chain
M.stack    = stack
M.touching = touching
M.ofKey    = ofKey
M.buildingField   = function() return fields.building end
M.floorOfKey      = function(key) local e = index().byKey[key] return e and e.id or nil end
M.driver          = driver
M.sync            = sync
M.create          = create
M.saved           = saved
M.editSaved       = editSaved
M.capture         = capture
M.spawnSaved      = spawnSaved
M.instantiate     = instantiate
M.defaultTemplate = defaultTemplate
M.placeBatch      = placeBatch
M.commitBatch     = commitBatch
M.placeGhosts     = placeGhosts
M.commitGhosts    = commitGhosts
M.takeUndone      = function()
    local u = undone
    undone  = false
    return u
end
M.takeRebuild = function()
    local r = rebuild
    rebuild = false
    return r
end
M.dropGhosts      = dropGhosts
M.removeBuildings = removeBuildings
M.pack            = pack
M.unpack          = unpackIds
M.twinOf          = twinOf
M.rawNodes        = rawNodes
M.applyNodes      = applyNodes
M.turned          = turned
M.reform          = reform
M.carry           = carry
M.applyShapes     = applyShapes
M.setHollow       = setHollow
M.setParking      = function(id, on, opt) return park.set(id, on, opt) end
M.parkTex         = park.tex
M.parkingOf       = function(id)
    local obj = Store.find(id)
    local str = obj and dyn(obj, fields.windows)
    if not str then return nil end
    local hit = park.memo[id]
    if hit and hit.str == str then return hit.pk end
    local pk = str:find("parking", 1, true) and (Window.parse(str) or {}).parking or nil
    park.memo[id] = {str = str, pk = pk}
    return pk
end
M.lookOf  = lookOf
M.setLook = setLook
M.cutsOf  = cutsOf
M.dropCut = dropCut
M.editLook = function(fid, fn)
    local obj = Store.find(fid)
    local cfg = obj and (Window.parse(dyn(obj, fields.windows)) or defaultWindows(false))
    if not cfg then return false end
    fn(cfg)
    C.setDynWithUndo({fid}, fields.windows, Window.encode(cfg))
    index(true)
    return true
end
M.cutRow = function(u0, u1, tall, edge, skin)
    local row                     = windowRow(nil, u1 - u0, tall, 0.0, 0.0)
    row.face, row.span, row.glass = "right", {u0, u1}, "none"
    row.edge, row.skin            = edge, skin
    return row
end
M.setPart     = setPart
M.toggleGable = toggleGable
M.wallTex = function(fid) return dyn(Store.find(fid), fields.wall) end
M.dynOf = function(id, f) return dyn(Store.find(id), f) end
M.createRing = createRing
M.plainWall = function() return material(defaults.wall, defaults.wallTile) end
M.setRing = setRing
M.toRing  = toRing
M.bayFit = function(pts, ring)
    local out = {}
    for i, p in ipairs(pts) do out[i] = p end
    local n = #out
    for _, b in ipairs(ring and ring.bays or {}) do
        local at = nil
        for i = 1, n do
            if ring.ids[i] == b.ids[1] then at = i end
        end
        if at then
            local a, z   = out[at], out[(at + #b.ids - 1) % n + 1]
            local p1, p2 = C.bayPoints(a, z, b.d, b.s)
            if p1 then
                local q1 = out[at % n + 1]
                out[at % n + 1] = vec3(p1.x, p1.y, q1.z)
                if p2 and #b.ids == 3 then
                    local q2 = out[(at + 1) % n + 1]
                    out[(at + 1) % n + 1] = vec3(p2.x, p2.y, q2.z)
                end
            end
        end
    end
    return out
end
M.carryIds = function(was, nWas, n, soft, from)
    local oldOf     = C.ringWalls(nWas, was and was.soft)
    local oldId     = C.wallIds(nWas, was and was.soft, was and was.ids)
    local out, used = {}, {}
    for j = 1, n do
        local k = from and from[j]
        if not (soft and soft[j]) and k and oldOf[k] == k and not used[oldId[k]] then out[j], used[oldId[k]] = oldId[k], true end
    end
    for j = 1, n do
        if not (soft and soft[j]) and not out[j] then
            local base = nil
            for b = 0, n - 1 do
                local k = from and from[(j - b - 1) % n + 1]
                if k then
                    base = oldId[oldOf[k] or k]
                    break
                end
            end
            out[j] = C.freshWall(base, used)
        end
    end
    return out
end
M.ringBend = function(fid, place, follows, step)
    local obj  = Store.find(fid)
    local old  = rawNodes(fid)
    local data = parse(dyn(obj, fields.building))
    local ring = data and data.ring
    if not ring or #old < 3 then return nil end
    local n           = #old
    local new, bulges = {}, {soft = {}}
    local was, now    = {}, {}
    local ids         = C.wallIds(n, ring.soft, ring.ids)
    bulges.ids        = {}
    local function put(q, bulge, soft, id)
        local x, y        = place(q[1], q[2])
        new[#new + 1]     = {x, y, q[3], q[4], q[5], 0, 0, 1}
        now[#new]         = vec3(x, y, 0)
        bulges[#new]      = bulge
        bulges.soft[#new] = soft
        bulges.ids[#new]  = id
    end
    for i, q in ipairs(old) do
        was[i]     = vec3(q[1], q[2], 0)
        local r    = old[i % n + 1]
        local cuts = 1
        if (ring[i] or 0.0) == 0.0 and follows(r[1] - q[1], r[2] - q[2]) then
            cuts = math.max(1, math.ceil(math.sqrt((r[1] - q[1]) ^ 2 + (r[2] - q[2]) ^ 2) / step))
        end
        put(q, (cuts == 1) and ring[i] or 0.0, ring.soft and ring.soft[i] or false, ids[i])
        for k = 1, cuts - 1 do
            local m = {}
            for j = 1, 8 do m[j] = q[j] + (r[j] - q[j]) * k / cuts end
            put(m, 0.0, true)
        end
    end
    local look               = dyn(obj, fields.windows) or ""
    local str                = encode(data)
    data.back, data.straight = ring, old
    data.ring                = ringList(bulges)
    return {id = fid, old = old, new = new, oldData = str, newData = encode(data), oldLook = look,
            newLook = M.ringRemap(look, was, ring, now, data.ring)}
end
M.ringBack = function(fid)
    local obj  = Store.find(fid)
    local data = parse(dyn(obj, fields.building))
    if not (data and data.ring and data.straight and data.back) then return nil end
    local old, back = rawNodes(fid), data.straight
    local was, now  = {}, {}
    for i, q in ipairs(old) do was[i] = vec3(q[1], q[2], 0) end
    for i, q in ipairs(back) do now[i] = vec3(q[1], q[2], 0) end
    local look, str = dyn(obj, fields.windows) or "", encode(data)
    local ring      = data.ring
    local cur       = C.wallIds(#old, ring.soft, ring.ids)
    local ids, q    = {}, 1
    for i = 1, #back do
        if not (data.back.soft and data.back.soft[i]) then
            while ring.soft and ring.soft[q] do q = q + 1 end
            ids[i], q = cur[q], q + 1
        end
    end
    data.back.ids                       = ids
    data.ring, data.back, data.straight = ringList(data.back), nil, nil
    return {id = fid, old = old, new = back, oldData = str, newData = encode(data), oldLook = look,
            newLook = M.ringRemap(look, was, ring, now, data.ring)}
end
M.ringRemap = function(str, was, wasRing, now, nowRing)
    local cfg = Window.parse(str)
    if not cfg then return str end
    local function walls(pts, ring)
        local of, first  = C.ringWalls(#pts, ring and ring.soft)
        local order, len = {}, {}
        if not first then return of, order, len end
        for k = 0, #pts - 1 do
            local i = (first + k - 1) % #pts + 1
            local w = of[i]
            if w == i then order[#order + 1] = i end
            local prev = pts[i]
            local l    = 0.0
            for _, q in ipairs(C.ringLine(pts, ring, i)) do
                l, prev = l + C.horiz(q - prev):length(), q
            end
            len[w] = (len[w] or 0.0) + l + C.horiz(pts[i % #pts + 1] - prev):length()
        end
        return of, order, len
    end
    local oldOf, oldOrder, oldLen = walls(was, wasRing)
    local _, newOrder, newLen     = walls(now, nowRing)
    if #oldOrder ~= #newOrder then return str end
    local map, scale = {}, {}
    for n, k in ipairs(oldOrder) do
        local j  = newOrder[n]
        map[k]   = j
        scale[k] = (oldLen[k] > 1e-9) and newLen[j] / oldLen[k] or 1.0
    end
    local function wall(k) return oldOf[k] or k end
    for _, row in ipairs(cfg.floors) do
        if row.edge then
            local k = wall(row.edge)
            if map[k] then
                row.edge = map[k]
                if row.span then
                    row.span  = {row.span[1] * scale[k], row.span[2] * scale[k]}
                    row.width = row.span[2] - row.span[1]
                end
            end
        end
    end
    local roof = cfg.mods.roof
    if roof and roof.gables then
        for i, g in ipairs(roof.gables) do roof.gables[i] = map[wall(g)] or g end
    end
    for _, m in pairs(cfg.mods) do
        if type(m) == "table" and m.walls then
            for i, g in ipairs(m.walls) do m.walls[i] = map[wall(g)] or g end
            table.sort(m.walls)
        end
    end
    return Window.encode(cfg)
end
M.spotOf = function(nodes, cfg, ring, row)
    if not row or #nodes < 2 then return nil end
    local w, m = row.width or 1.0, cfg.margin or 0.0
    local function along(len) return row.at and Window.rowAt(row, len, m) or m + w / 2.0 + math.max(0.0, len - 2.0 * m - w) * 0.5 end
    local function onLine(line, u)
        for i = 1, #line - 1 do
            local a, b   = line[i], line[i + 1]
            local dx, dy = b[1] - a[1], b[2] - a[2]
            local l      = math.sqrt(dx * dx + dy * dy)
            if (u <= l or i == #line - 1) and l > 1e-9 then
                local t = math.max(0.0, math.min(1.0, u / l))
                return a[1] + dx * t, a[2] + dy * t, dx / l, dy / l
            end
            u = u - l
        end
    end
    local function lenOf(line)
        local l = 0.0
        for i = 1, #line - 1 do l = l + math.sqrt((line[i + 1][1] - line[i][1]) ^ 2 + (line[i + 1][2] - line[i][2]) ^ 2) end
        return l
    end
    if ring then
        local n       = #nodes
        local ids, of = C.wallIds(n, ring.soft, ring.ids), C.ringWalls(n, ring.soft)
        local k       = row.edge and (of[row.edge] or row.edge) or nil
        for i = 1, n do
            if not k and not (ring.soft and ring.soft[i]) and (ids[i] == row.face or (not row.face and C.wallName(ids[i]) == "right")) then k = i end
        end
        k             = k or 1
        local line, j = {nodes[k]}, k % n + 1
        while (of[j] or j) == k and j ~= k do
            line[#line + 1] = nodes[j]
            j               = j % n + 1
        end
        line[#line + 1] = nodes[j]
        local len  = lenOf(line)
        local u    = along(len)
        local name = C.wallName(ids[k])
        if name == "left" or name == "start" then u = len - u end
        local x, y, tx, ty = onLine(line, u)
        return {x = x, y = y, out = vec3(ty, -tx, 0), w = w}
    end
    local face = row.face or "right"
    local half = (nodes[1][4] or 0.0) / 2.0
    if face == "start" or face == "end" then
        local a, b = nodes[1], nodes[2]
        if face == "end" then a, b = nodes[#nodes], nodes[#nodes - 1] end
        local dx, dy = a[1] - b[1], a[2] - b[2]
        local l      = math.max(1e-9, math.sqrt(dx * dx + dy * dy))
        local ox, oy = dx / l, dy / l
        local u      = along(2.0 * half) - half
        return {x = a[1] - oy * u, y = a[2] + ox * u, out = vec3(ox, oy, 0), w = w}
    end
    local x, y, tx, ty = onLine(nodes, along(lenOf(nodes)))
    local sx, sy       = ty, -tx
    if face == "left" then sx, sy = -sx, -sy end
    return {x = x + sx * half, y = y + sy * half, out = vec3(sx, sy, 0), w = w}
end

M.doorSpotOf = function(nodes, cfg, ring)
    local row = nil
    for _, fl in ipairs(cfg and cfg.floors or {}) do
        if fl.at and not fl.park and not row then row = fl end
    end
    for _, fl in ipairs(cfg and cfg.floors or {}) do
        if fl.at and not row then row = fl end
    end
    return M.spotOf(nodes, cfg, ring, row)
end

M.doorSpotsOf = function(nodes, cfg, ring)
    local main = M.doorSpotOf(nodes, cfg, ring)
    local out  = {main}
    for _, fl in ipairs(main and cfg.floors or {}) do
        local q = fl.at and M.spotOf(nodes, cfg, ring, fl)
        if q and not (math.abs(q.x - main.x) < 1e-6 and math.abs(q.y - main.y) < 1e-6) then out[#out + 1] = q end
    end
    return out
end

M.templateDoor = function(t)
    for _, p in ipairs(type(t) == "table" and t.parts or {}) do
        local data = parse(p.dyn and p.dyn.building)
        if data and not data.below and not data.host then
            local cfg = Window.parse(p.dyn.windows)
            return M.doorSpotOf(p.nodes, cfg, data.ring), M.doorSpotsOf(p.nodes, cfg, data.ring)
        end
    end
    return nil
end

M.ringDoorSpot = function(pts, door)
    local q = {}
    for i, p in ipairs(pts) do q[i] = {p.x, p.y} end
    if C.ringArea(pts) < 0 then
        local r = {}
        for i = #q, 1, -1 do r[#r + 1] = q[i] end
        q = r
    end
    local edge, near = 1, math.huge
    for i = 1, door and #q or 0 do
        local mx, my = (q[i][1] + q[i % #q + 1][1]) / 2.0, (q[i][2] + q[i % #q + 1][2]) / 2.0
        local d      = math.sqrt((mx - door.x) ^ 2 + (my - door.y) ^ 2)
        if d < near then edge, near = i, d end
    end
    local cfg = freshWindows(true)
    for _, row in ipairs(cfg.floors) do
        if row.at then row.edge = edge end
    end
    local ring = {}
    for i = 1, #q do ring[i] = 0.0 end
    return M.doorSpotOf(q, cfg, ring)
end

M.replace = function(ids, list)
    C.transaction("MageReroll", function()
        for _, fid in ipairs(ids) do deleteUndo(fid) end
        for _, d in ipairs(list) do editor.history:commitAction("MageCreateFloor", d, unspawn, spawn) end
    end)
    index(true)
end

local lotSlack = 0.5

local function lotHolds(lot, pts)
    local poly = {}
    for i, q in ipairs(lot.pts) do poly[i] = {x = q[1], y = q[2]} end
    for _, q in ipairs(pts) do
        local p = {x = q[1], y = q[2]}
        if not C.inPoly(poly, p) then
            local near = math.huge
            for i = 1, #poly do
                local a, b   = poly[i], poly[i % #poly + 1]
                local dx, dy = b.x - a.x, b.y - a.y
                local t      = math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / math.max(1e-9, dx * dx + dy * dy)))
                near         = math.min(near, math.sqrt((a.x + dx * t - p.x) ^ 2 + (a.y + dy * t - p.y) ^ 2))
            end
            if near > lotSlack then return false end
        end
    end
    return true
end

M.lotOf = function(id, party)
    local home = stacks(id)[1]
    if not home then return nil end
    local obj  = Store.find(home.id)
    local data = obj and parse(dyn(obj, fields.building))
    local ring = data and data.ring
    if not ring then return nil end
    local ns        = nodesOf(obj)
    local n         = #ns
    local pts, base = {}, math.huge
    for i, q in ipairs(ns) do
        pts[i] = {q.pos.x, q.pos.y}
        base   = math.min(base, q.pos.z - q.depth)
    end
    local info = {ids = group(id), base = base, floors = data.n or #chain(home.id), kit = data.kit, home = home.id}
    if data.lot and lotHolds(data.lot, pts) then return data.lot, info end
    local ids         = C.wallIds(n, ring.soft, ring.ids)
    local roleOf      = {right = "street", left = "back"}
    local walls, soft = {}, {}
    local first       = nil
    for i = 1, n do
        soft[i] = ring.soft and ring.soft[i] == true or false
        if not soft[i] and not first then first = i end
    end
    if not first then return nil end
    local i, used = first, {}
    repeat
        local key   = ids[i]
        local named = type(key) == "string" and key:match("^(%a+)%d*$")
        local w     = {key = key, at = i, len = 0.0, flat = true, role = roleOf[named or ""]}
        repeat
            local a, b = pts[i], pts[i % n + 1]
            w.len      = w.len + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
            i          = i % n + 1
            if soft[i] then w.flat = false end
        until not soft[i]
        w.to = i
        if not w.role then w.role = (party and party(pts[w.at], pts[w.to])) and "party" or ((named == "start" or named == "end") and "back" or "street") end
        walls[#walls + 1] = w
    until i == first
    local base2 = {street = "right", back = "left", party = "start"}
    local lot   = {pts = pts, soft = soft, ids = {}, walls = walls}
    for _, w in ipairs(walls) do
        local b = base2[w.role]
        used[b] = (used[b] or 0) + 1
        w.key = b .. used[b]
        lot.ids[w.at] = w.key
        if w.role == "street" and (not lot.prime or w.len > lot.prime.len) then lot.prime = w end
    end
    if not lot.prime then
        for _, w in ipairs(walls) do
            if not lot.prime or w.len > lot.prime.len then lot.prime = w end
        end
        used.right     = (used.right or 0) + 1
        lot.prime.role = "street"
        lot.prime.key  = "right" .. used.right
        lot.ids[lot.prime.at] = lot.prime.key
    end
    local a, b   = pts[lot.prime.at], pts[lot.prime.at % n + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l      = math.max(1e-6, math.sqrt(dx * dx + dy * dy))
    local deep   = 0.0
    for _, q in ipairs(pts) do deep = math.max(deep, math.abs(((q[1] - a[1]) * dy - (q[2] - a[2]) * dx) / l)) end
    lot.depth = deep
    return lot, info
end

M.convertHome = function(id, sidesOf)
    local roots = {}
    for _, e in ipairs(stacks(id)) do
        if not ringOf(Store.find(e.id)) then roots[#roots + 1] = e.id end
    end
    if #roots == 0 then return true end
    local ok = true
    C.transaction("MageFreeShape", function()
        for _, root in ipairs(roots) do
            if not (Store.find(root) and toRing(root, sidesOf)) then ok = false end
        end
    end)
    index(true)
    return ok
end

local function convertKinds()
    local hits = {}
    local function look(id, obj)
        local str = obj and dyn(obj, fields.windows)
        local cfg = str and str ~= "" and Window.parse(str)
        if cfg and cfg.old then hits[#hits + 1] = {id = id, str = Window.encode(cfg)} end
    end
    for _, nm in ipairs(scenetree.findClassObjects(meshClass) or {}) do
        local obj = scenetree.findObject(nm)
        if obj then look(obj:getID(), obj) end
    end
    local seen  = memo.kinds
    local fresh = seen and seen.level == Store.level() and Store.since(seen.at)
    if fresh then
        for id in pairs(fresh) do look(id, Store.find(id)) end
    else
        for _, id in ipairs(Store.list()) do look(id, Store.find(id)) end
    end
    memo.kinds = {level = Store.level(), at = Store.changes()}
    if #hits == 0 then return 0 end
    table.sort(hits, function(a, b) return a.id < b.id end)
    C.transaction("MageConvertKinds", function()
        for _, h in ipairs(hits) do C.setDynWithUndo({h.id}, fields.windows, h.str) end
    end)
    return #hits
end

M.convertKinds = convertKinds

M.convertAll = function(open, sidesOf)
    local roots = {}
    for _, b in ipairs(blocks()) do
        if not ringOf(Store.find(b.root)) and not (open and open[b.root]) then roots[#roots + 1] = b.root end
    end
    if #roots == 0 then return 0, 0 end
    local done, floors = 0, {}
    for _, root in ipairs(roots) do floors[root] = chain(root) end
    memo.batch    = true
    local ok, err = pcall(C.transaction, "MageConvertAll", function()
        for _, root in ipairs(roots) do
            if Store.find(root) and toRing(root, sidesOf, floors[root]) then done = done + 1 end
        end
    end)
    memo.batch = nil
    index(true)
    if not ok then error(err, 0) end
    return done, #roots - done
end
M.ringOf = function(id) return ringOf(Store.find(id)) end
M.hollowOf  = hollowOf
M.newHollow = newHollow
M.swapModel = swapModel
M.touch     = touch
M.hold = function(on) memo.on, memo.others, memo.foot = on, {}, {} end
M.blocks    = blocks
M.footprint = footprint
M.windowsField = function() return fields.windows end
M.sticksOut      = sticksOut
M.addFloor       = addFloor
M.setData        = setData
M.setHeight      = setHeight
M.moveFloor      = moveFloor
M.buildings      = buildings
M.removeFloor    = removeFloor
M.height         = height
M.reset          = reset
M.wallOf         = wallOf
M.span           = span
M.placeWall      = placeWall
M.view           = view
M.group          = group
M.homeOf         = homeOf
M.removeBuilding = removeBuilding
M.parts          = parts
M.removePart     = removePart
M.faceDir        = faceDir
M.faceToward     = faceToward
M.faceAt         = faceAt
M.faceLines      = faceLines
M.docked          = function(id, want, step) return docked(id, want, step) end
M.groundHigh      = function(id) return park.groundHigh(id) end
M.stepLeast       = 0.17
M.toHighGround    = function(id)
    id            = chain(id)[1] or id
    local g, base = park.groundHigh(id)
    if not g or g - base < M.stepLeast then return nil end
    park.liftBy(M.group(id), g - base)
    return g - base
end
M.commitMove = commitMove
M.liftBy = function(ids, dz) return park.liftBy(ids, dz) end

return M
