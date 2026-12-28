-- =============================================================================
-- MaGE - bridges and tunnels: their looks by map and where they stand
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C       = require("editor/mage/core/Common")
local G       = require("editor/mage/core/Geometry")
local Texture = require("editor/mage/core/Texture")
local BA      = require("editor/mage/modules/BuildingArchitect")
local S       = require("editor/mage/config/Settings")
local Store   = require("editor/mage/modules/Store")

-- =============================================================================
-- CONFIG
-- =============================================================================

local cfgFile                             = "/lua/ge/extensions/editor/mage/config/structures.json"
local kinds                               = {bridge = true, tunnel = true}
local tiltMin                             = 0.2
local tipReach, tipSide, tipTurn, tipHigh = 2.5, 0.5, 0.5, 3.0

local data = nil

local function config()
    if data then return data end
    data       = C.readJson(cfgFile) or {styles = {}, levels = {}}
    data.byId  = {}
    data.order = {}
    for _, st in ipairs(data.styles or {}) do
        data.byId[st.id]            = st
        data.order[#data.order + 1] = st.id
    end
    return data
end

local function fieldOf()
    local sc   = G.getStyleCfg()
    local axes = sc and sc.axes
    local a    = axes and axes.kind
    if a and a.field then return C.fieldName(a.field) end
    return C.fieldName(((sc and sc.fieldPrefix) or C.fieldPrefix) .. "kind")
end

local function rollField()
    local sc   = G.getStyleCfg()
    local axes = sc and sc.axes
    local a    = axes and axes.roll
    if a and a.field then return C.fieldName(a.field) end
    return C.fieldName(((sc and sc.fieldPrefix) or C.fieldPrefix) .. "roll")
end

local function rolled(obj)
    local v = tostring(C.objDyn(obj, rollField()) or ""):lower()
    return S.meshRoad.roll and (v == "on" or v == "true" or v == "1" or v == "yes")
end

local function kindOf(v)
    return kinds[v] and v or nil
end

local function levelStyle()
    local d   = config()
    local dir = (C.levelDir() or ""):lower()
    local lvl = dir:match("levels/([^/]+)")
    return (lvl and d.levels[lvl]) or d.default
end

local function styleOf(id)
    local d = config()
    return d.byId[id or ""] or d.byId[levelStyle()] or d.byId[d.default]
end

-- =============================================================================
-- TEXTURES
-- =============================================================================

local function refOf(part, u, v)
    if not part then return nil end
    if part.ref then
        local t = Texture.parse(part.ref)
        if t and (u or v) then t.u, t.v = u or t.u, v or t.v end
        return BA.ensure(t and Texture.encode(t) or part.ref)
    end
    local e = BA.vanilla().byName[part.van or ""]
    if not e then return nil end
    local sz     = e.sizes[math.min(#e.sizes, part.size or 1)]
    local tu, tv = u or part.u or sz.u, v or part.v or sz.v
    local ou, ov = nil, nil
    if e.cell then ou, ov = -tu / 2.0, part.mid and 0.0 or tv / 2.0 end
    return BA.ensure(Texture.encode({mat = BA.vanPrefix .. e.mat, u = tu, v = tv, rot = part.rot or sz.rot, ou = ou, ov = ov, cell = e.cell, bays = e.bays}))
end

local function fitOf(part, h)
    local e  = h and part and part.fit and BA.vanilla().byName[part.van or ""]
    local sz = e and e.sizes[1]
    if sz then return sz.u * h / sz.v, h end
    return nil, nil
end

local function looks(id, wallH)
    local st     = styleOf(id)
    local wu, wv = fitOf(st.wall, wallH)
    return {id = st.id, side = refOf(st.side), bottom = refOf(st.bottom), portal = refOf(st.portal), top = refOf(st.top), shape = st.shape or "rect",
            wall = refOf(st.wall, wu, wv), ceiling = refOf(st.ceiling)}
end

local function stations()
    return config().stations or {}
end

local function partRef(part)
    local e = part and BA.vanilla().byName[part.van or ""]
    if not e then return nil end
    return BA.ensure(Texture.encode({mat = BA.vanPrefix .. e.mat, u = e.sizes[1].u, v = e.sizes[1].v, tint = part.tint}))
end

local function stationLook(id, thick)
    for _, st in ipairs(stations()) do
        if st.id == id then
            local out = {}
            for _, face in ipairs({"side", "top", "bottom", "legs"}) do out[face] = refOf(st[face], fitOf(st[face], thick)) end
            if st.canopy then
                for key, part in pairs(config().stationParts or {}) do out[key] = partRef(part) end
            end
            return next(out) and out or nil, st.canopy
        end
    end
    return nil
end

local function rail()
    local e   = BA.vanilla().byName[config().rail.van]
    local ref = e and e.cell and BA.ensure("@" .. BA.vanPrefix .. e.mat)
    return ref and {mat = ref:sub(2), cell = {e.cell[8], e.cell[9], e.cell[10], e.cell[11]}} or nil
end

local function vanMat(name)
    local e   = BA.vanilla().byName[name or ""]
    local ref = e and BA.ensure("@" .. BA.vanPrefix .. e.mat)
    return ref and {mat = ref:sub(2), u = e.sizes[1].u, v = e.sizes[1].v} or nil
end

local function deckLooks()
    local d = config().deck
    if not d then return nil end
    local out = {}
    for k, v in pairs(d.surface) do
        out[k] = vanMat(v)
        if not out[k] then return nil end
    end
    return out
end

local lineCache = {}

local function lineLook(id)
    local hit = lineCache[id]
    if hit ~= nil then return hit or nil end
    local e = nil
    for _, it in ipairs((config().lines or {}).list or {}) do
        if it.id == id then e = it end
    end
    local m = e and vanMat(e.van)
    hit     = m and {id = id, mat = m.mat, rep = tonumber(e.rep) or m.v, w = tonumber(e.w), band = e.band} or false
    lineCache[id] = hit
    return hit or nil
end

local function lineList()
    local out = {}
    for _, it in ipairs((config().lines or {}).list or {}) do
        if BA.vanilla().byName[it.van or ""] then out[#out + 1] = it end
    end
    return out
end

local function lineSetOf(styleId)
    local sets = (config().lines or {}).sets or {}
    local st   = styleOf(styleId)
    return sets[st and st.lines or ""] or sets.west or {}
end

local function texOf(ref)
    local t = Texture.parse(BA.ensure(ref))
    if not t then return nil end
    return {mat = t.mat, u = t.u or 4.0, v = t.v or 4.0}
end

local function draws(key)
    local d = config().deck
    local h = 7
    for i = 1, #key do h = (h * 31 + key:byte(i)) % 2147483647 end
    local function pick()
        h = (h * 48271) % 2147483647
        return (h % 10000) / 10000.0
    end
    local surface = (pick() < d.concrete) and "concrete" or "asphalt"
    return surface, (pick() < d.twoWay) and "two" or "one"
end

local function deck(key, at, inset, raise, opts)
    local d = config().deck
    local L = d and deckLooks()
    if not L then return nil end
    local surface, way = draws(key)
    return {at = at, inset = inset, raise = raise, lift = d.lift, lane = d.lane, laneMax = d.laneMax, shoulder = d.shoulder, line = d.line, center = d.center, looks = L,
            surface = opts.surface or surface, way = opts.way or way, flip = opts.flip == true, marks = opts.marks ~= false, own = opts.own, set = opts.set,
            lineSet = lineSetOf(opts.look), look = lineLook, texOf = texOf}
end

-- =============================================================================
-- PLACES
-- =============================================================================

local index = nil

local function laid(obj)
    local road = require("editor/mage/modules/Preview").readRoad(obj:getID())
    if not (road and road.kind) then return nil end
    local ps, ws, ds = G.mr.outlineOf(road)
    if not ps or #ps < 2 then return nil end
    local at, along = G.mr.cumulativeDistances(road.points), G.mr.cumulativeDistances(ps)
    local up        = {}
    for i = 1, #ps do up[i] = road.roll and G.mr.upAt(road.ups, at, along[i] * at[#at] / math.max(1e-9, along[#along])) or vec3(0, 0, 1) end
    local sf = road.surface
    local L  = {ps = ps, ws = ws, ds = ds, up = up, inset = sf and sf.inset or config().bridge.edge, lo = 1, hi = #ps, on = sf and ps}
    if not sf or sf.at ~= "floor" then return L end
    local on, none = {}, vec3(0, 0, 0)
    local tan      = road.roll and G.mr.tangents3d(ps, false)
    for i = 1, #ps do
        local u = tan and (up[i] - tan[i] * up[i]:dot(tan[i])):normalized() or up[i]
        on[i]   = ps[i] - u * ds[i] + vec3(0, 0, sf.raise)
    end
    local off                    = road.windows.portalOff or {}
    local a, b                   = on[1] - on[2], on[#on] - on[#on - 1]
    local fa, fb                 = C.flat(a):length(), C.flat(b):length()
    local long                   = (sf.over or 0.0) > 0.0 and fa > 1e-6 and fb > 1e-6
    L.ps, L.ws, L.ds, L.up, L.on = {}, {}, {}, {}, {}
    local function add(i, shift)
        local k                                     = #L.on + 1
        L.ps[k], L.ws[k], L.ds[k], L.up[k], L.on[k] = ps[i] + shift, ws[i], ds[i], up[i], on[i] + shift
    end
    if long and not off.start then add(1, a * (sf.over / fa)) end
    L.lo = #L.on + 1
    for i = 1, #ps do add(i, none) end
    L.hi = #L.on
    if long and not off["end"] then add(#ps, b * (sf.over / fb)) end
    return L
end

local function build()
    local list, g = {}, C.newGrid(8.0)
    local decks   = {}
    local tips    = {}
    local ids     = {}
    local loose   = false
    local field   = fieldOf()
    for _, obj in ipairs(C.roads("MeshRoad")) do
        local kind = kindOf(C.objDyn(obj, field))
        if kind then
            ids[obj:getID()] = true
            loose            = loose or not Store.isGhost(obj:getID())
        end
        if kind and obj:getNodeCount() >= 2 then
            local ps, ws, ds, ups = {}, {}, {}, {}
            local roll            = rolled(obj)
            for i = 0, obj:getNodeCount() - 1 do
                local p = obj:getNodePosition(i)
                local n = roll and obj:getNodeNormal(i)
                ps[#ps + 1] = vec3(p.x, p.y, p.z)
                ws[#ws + 1] = math.max(0.2, obj:getNodeWidth(i))
                ds[#ds + 1] = math.max(0.1, obj:getNodeDepth(i))
                ups[#ups + 1] = (n and n.z > tiltMin) and vec3(n.x, n.y, n.z):normalized() or vec3(0, 0, 1)
            end
            local at    = G.mr.cumulativeDistances(ps)
            ps, ws, ds  = G.mr.deckPath(ps, ws, ds)
            local L     = laid(obj)
            local inset = L and L.inset or config().bridge.edge
            local on    = L and L.on or (not L and kind == "bridge" and ps) or nil
            if on then decks[#decks + 1] = {obj = obj, pid = C.pidOf(obj), pts = on, ws = L and L.ws or ws, inset = inset, lo = L and L.lo or 1, hi = L and L.hi or #on} end
            local nodes = {}
            if L then
                for i = 1, #L.ps do
                    local p  = (on or L.ps)[i]
                    nodes[i] = {p = p, hw = L.ws[i] / 2.0, d = L.ds and L.ds[i] or ds[#ds], up = L.up[i], rise = L.ps[i].z - p.z}
                end
            else
                local along = G.mr.cumulativeDistances(ps)
                for i = 1, #ps do nodes[i] = {p = ps[i], hw = ws[i] / 2.0, d = ds and ds[i] or 0.1, up = G.mr.upAt(ups, at, along[i] * at[#at] / math.max(1e-9, along[#along])), rise = 0.0} end
            end
            local lo, hi = nil, nil
            for i = 1, #nodes - 1 do
                if C.flat(nodes[i + 1].p - nodes[i].p):length() > 1e-6 then lo, hi = lo or i, i end
            end
            local ends = nil
            if lo then
                local da, db = C.flat(nodes[lo + 1].p - nodes[lo].p):normalized(), C.flat(nodes[hi + 1].p - nodes[hi].p):normalized()
                ends         = {nodes[lo].p.x, nodes[lo].p.y, da.x, da.y, nodes[hi + 1].p.x, nodes[hi + 1].p.y, db.x, db.y}
                tips[#tips + 1] = {p = nodes[lo].p, dir = da, hw = nodes[lo].hw}
                tips[#tips + 1] = {p = nodes[hi + 1].p, dir = db * -1.0, hw = nodes[hi + 1].hw}
            end
            for i = 1, #nodes - 1 do
                local a, b = nodes[i], nodes[i + 1]
                local h    = math.max(a.hw, b.hw)
                local seg  = {kind = kind, id = obj:getID(), a = a, b = b, ends = ends, inset = inset, deck = on ~= nil}
                list[#list + 1] = seg
                C.gridAdd(g, seg, math.min(a.p.x, b.p.x) - h, math.min(a.p.y, b.p.y) - h, math.max(a.p.x, b.p.x) + h, math.max(a.p.y, b.p.y) + h)
            end
        end
    end
    return {list = list, grid = g, decks = decks, tips = tips, ids = ids, loose = loose, writes = C.writes(), world = C.world(), seq = Store.changes()}
end

local function fresh()
    if not index then return false end
    if index.world == C.world() and index.writes == C.writes() then return true end
    local ch = not index.loose and Store.since(index.seq)
    if not ch then return false end
    local field = fieldOf()
    if index.world ~= C.world() then
        for _, nm in ipairs(scenetree.findClassObjects("MeshRoad") or {}) do
            local obj = scenetree.findObject(nm)
            if obj and kindOf(C.objDyn(obj, field)) then return false end
        end
    end
    for id in pairs(ch) do
        local u = Store.unit(id)
        if index.ids[id] or (u and kindOf(u.dyn[field])) then return false end
    end
    index.world, index.writes, index.seq = C.world(), C.writes(), Store.changes()
    return true
end

local function refresh()
    index = build()
    return index
end

local function at(x, y, pad, strict)
    local idx       = index or refresh()
    local out, best = {}, {}
    local r         = pad or 0.0
    for _, s in ipairs(C.gridNear(idx.grid, x - r, y - r, x + r, y + r)) do
        local ax, ay = s.a.p.x, s.a.p.y
        local dx, dy = s.b.p.x - ax, s.b.p.y - ay
        local l2     = dx * dx + dy * dy
        local raw    = (l2 > 1e-12) and ((x - ax) * dx + (y - ay) * dy) / l2 or 0.0
        local t      = math.max(0.0, math.min(1.0, raw))
        local px, py = ax + dx * t - x, ay + dy * t - y
        local hw     = s.a.hw + (s.b.hw - s.a.hw) * t
        local d2     = px * px + py * py
        local e      = s.ends
        local past   = strict and (not e or (x - e[1]) * e[3] + (y - e[2]) * e[4] < 0.0 or (x - e[5]) * e[7] + (y - e[6]) * e[8] > 0.0)
        if not past and d2 <= (hw + r) * (hw + r) and (not best[s.id] or d2 < best[s.id].d2) then
            local u     = s.a.up * (1.0 - t) + s.b.up * t
            local drive = s.a.p.z + (s.b.p.z - s.a.p.z) * t + (u.x * px + u.y * py) / math.max(tiltMin, u.z)
            local top   = drive + s.a.rise + (s.b.rise - s.a.rise) * t
            local base  = top - (s.a.d + (s.b.d - s.a.d) * t)
            best[s.id]  = {kind = s.kind, id = s.id, top = top, base = base, drive = s.deck and drive or nil, d2 = d2, hw = hw, cx = x + px, cy = y + py, inset = s.inset}
        end
    end
    for _, h in pairs(best) do out[#out + 1] = h end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function onDeck(p, strict, kind)
    local tol = config().bridge.deck
    for _, h in ipairs(at(p.x, p.y, nil, strict)) do
        if h.drive and (not kind or h.kind == kind) and math.abs(p.z - h.drive) <= tol then return h end
    end
    return nil
end

local function inTunnel(p, strict)
    local tol = config().bridge.deck
    for _, h in ipairs(at(p.x, p.y, nil, strict)) do
        if h.kind == "tunnel" and p.z >= h.base - tol and p.z <= h.top then return h end
    end
    return nil
end

local function clearance(p, strict, above)
    local best = nil
    for _, h in ipairs(at(p.x, p.y, nil, strict)) do
        if h.kind == "bridge" and p.z < h.base then best = math.min(best or math.huge, h.base - p.z) end
        if above and p.z > h.top + (h.kind == "bridge" and config().bridge.deck or 0.0) then best = math.min(best or math.huge, p.z - h.top) end
    end
    return best
end

local function covered(p, tall, strict)
    if inTunnel(p, strict) or onDeck(p, strict) then return true end
    local room = clearance(p, strict)
    return room ~= nil and room < (tall or 0.0) + config().bridge.clear
end

local function meets(p, dir, hw)
    if not fresh() then refresh() end
    for _, e in ipairs(index.tips) do
        local dx, dy = p.x - e.p.x, p.y - e.p.y
        if math.abs(dx * e.dir.x + dy * e.dir.y) <= tipReach and math.abs(dy * e.dir.x - dx * e.dir.y) < e.hw + hw + tipSide
           and dir.x * e.dir.x + dir.y * e.dir.y > tipTurn and math.abs(p.z - e.p.z) <= tipHigh then return true end
    end
    return false
end

function G.mr.deckAt(x, y, hi, lo)
    if not x then
        refresh()
        return nil
    end
    local best = nil
    for _, h in ipairs(at(x, y)) do
        if h.drive and h.drive <= hi and h.drive >= lo and (not best or h.drive > best) then best = h.drive end
    end
    return best
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.config      = config
M.fieldOf     = fieldOf
M.kindOf      = kindOf
M.levelStyle  = levelStyle
M.styleOf     = styleOf
M.looks       = looks
M.rail        = rail
M.deck        = deck
M.draws       = draws
M.lineLook    = lineLook
M.vanMat      = vanMat
M.refOf       = refOf
M.stations    = stations
M.stationLook = stationLook
M.lineList    = lineList
M.lineSetOf   = lineSetOf
M.refresh     = refresh
M.at          = at
M.onDeck      = onDeck

M.decks = function() return (index or refresh()).decks end
M.inTunnel  = inTunnel
M.clearance = clearance
M.covered   = covered
M.meets     = meets

return M
