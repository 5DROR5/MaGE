-- =============================================================================
-- MaGE - building sources, walls and sidewalks kept as data, out of the scene
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C  = require("editor/mage/core/Common")
local RL = require("editor/mage/core/RoadLink")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local file     = "art/shapes/mage/mage_store.json"
local version  = 1
local meshCls  = "MeshRoad"
local decalCls = "DecalRoad"
local fenceCls = "Fence"
local marker   = "WarningMaterial"
local keepKeys = {"material", "overObjects"}
local matKeys  = {topMaterial = true, bottomMaterial = true, sideMaterial = true}

-- =============================================================================
-- STATE
-- =============================================================================

local units   = {}
local nextId  = -1
local level   = nil
local seq     = 0
local aliases = {}
local stamp   = 0

-- =============================================================================
-- STAND-INS
-- =============================================================================

local Ghost   = {}
Ghost.__index = Ghost

local log = {seq = 0, all = 0, base = 0, ids = {}, cap = 50000, members = 0, ver = {}, loose = {}}

local denseMemo = {}
local meta      = {}

local function mark(id)
    log.seq               = log.seq + 1
    log.ids[#log.ids + 1] = id
    log.ver[id]           = log.seq
    log.loose[id]         = true
    if #log.ids > log.cap then log.base, log.ids, log.all = log.seq, {}, log.seq end
end

local function markAll()
    log.seq                    = log.seq + 1
    log.base, log.ids, log.all = log.seq, {}, log.seq
    for id in pairs(units) do log.loose[id] = true end
end

local function settle(id)
    log.loose[id] = nil
    local u       = units[id]
    if not u then return end
    for _, n in ipairs(u.nodes) do
        for k = 1, 12 do
            if type(n[k]) == "number" then n[k] = C.fileNum(n[k]) end
        end
    end
end

local function since(seq)
    if not seq or seq < log.all then return nil end
    local out = {}
    for i = seq - log.base + 1, #log.ids do out[log.ids[i]] = true end
    return out
end

function Ghost:getID() return self.id end
function Ghost:getClassName() return self.u.cls or meshCls end
function Ghost:getName() return self.u.name or "" end
function Ghost:getNodeCount() return #self.u.nodes end
local cornerStep                 = 0.5
local cornerBend                 = 0.75
local cornerSlack                = 0.02
local cornerRoom                 = 0.45
local cornerNudge                = RL.nudge
local cornerTries                = 6
local cornerPush                 = 1.5
local cornerIn                   = 0.15
local holdTurn, holdFrom, holdAt = math.cos(math.rad(25.0)), 3.0, 1.0
local cornerSmooth               = 3

local placed = setmetatable({}, {__mode = "k"})

local function reseat(u, r, E)
    local was, to = r.key, RL.follow(E, r)
    r.key         = E.key
    for _, n in ipairs(u.nodes) do
        if n[10] and u.link.roads[n[11]] == r then
            local m = placed[n]
            if not m or math.abs(m.last - n[10]) > 1e-4 then m = {at = {}} end
            m.at[was] = n[10]
            n[10] = m.at[E.key] or (to and to(n[10])) or RL.near(E, r.side, vec3(n[1], n[2], n[3]), n[12] + n[4] / 2.0) or n[10]
            m.last = n[10]
            placed[n] = m
        end
    end
end

local function edgesOf(u, r)
    local E = RL.edges(r)
    if E and r.key ~= E.key then
        if r.key then reseat(u, r, E) else r.key = E.key end
    end
    return E
end

local function tie(u)
    for _, r in pairs(u.link and u.link.roads or {}) do edgesOf(u, r) end
end

local function linkRoad(u, n)
    local r = u.link and n[10] and u.link.roads[n[11]]
    return r and edgesOf(u, r), r
end

local posMemo = setmetatable({}, {__mode = "k"})

local function livePos(u, n, w)
    local E, r = linkRoad(u, n)
    if not E then return nil end
    local off = n[12] + (w or n[4]) / 2.0
    local m   = posMemo[n]
    if m and m.E == E and m.sig == E.sig and m.rows == #E.m and m.f == n[10] and m.off == off and m.side == r.side then return vec3(m.q) end
    local q    = RL.point(E, r.side, n[10], off)
    posMemo[n] = {E = E, sig = E.sig, rows = #E.m, f = n[10], off = off, side = r.side, q = vec3(q)}
    return q
end

local function adopt(u, n, p)
    local E, r = linkRoad(u, n)
    if not E then
        n[1], n[2], n[3] = p.x, p.y, p.z
        return
    end
    local off = n[12] + n[4] / 2.0
    n[10]     = RL.near(E, r.side, p, off) or n[10]
    local q   = RL.point(E, r.side, n[10], off)
    n[1], n[2], n[3] = q.x, q.y, q.z
end

function Ghost:getNodePosition(i)
    local n = self.u.nodes[i + 1]
    local q = livePos(self.u, n)
    if not q then return vec3(n[1], n[2], n[3]) end
    n[1], n[2], n[3] = q.x, q.y, q.z
    return q
end

function Ghost:linkOf(i)
    local n = self.u.nodes[i + 1]
    if not (self.u.link and n[10]) then return nil end
    return n[10], n[11], n[12]
end

local function denseCopy(m)
    local pts, ws, src, hard = {}, {}, {}, {}
    for i, q in ipairs(m.pts) do pts[i], ws[i], src[i], hard[i] = vec3(q), m.ws[i], m.src[i], m.hard[i] end
    return pts, ws, src, hard
end

local function legOf(u, a, b, pa, pb)
    local E, r = linkRoad(u, a)
    if not E then return nil end
    return RL.leads(E, r.side, a[10], b[10], a[12] + a[4] / 2.0, b[12] + b[4] / 2.0, pa, pb)
end

local function wayOf(u, a, b, pa, pb, at)
    if a[10] == b[10] then return nil end
    if legOf(u, a, b, pa, pb) then return (b[10] > a[10]) and 1 or -1 end
    local E, r = linkRoad(u, at)
    local x, y = nil, nil
    if E then x, y = RL.dirAt(E, r.side, at[10], at[12] + at[4] / 2.0) end
    return x and ((x * (pb.x - pa.x) + y * (pb.y - pa.y) > 0.0) and 1 or -1) or nil
end

function Ghost:dense()
    local u = self.u
    if not u.link then return nil end
    local parts = {math.max(self.id and log.ver[self.id] or 0, log.all)}
    for _, r in ipairs(u.link.roads) do
        parts[#parts + 1] = tostring(RL.edges(r))
    end
    local key = table.concat(parts, "|")
    local m   = self.id and denseMemo[self.id]
    if m and m.key == key then return denseCopy(m) end
    local pts, ws, src      = {}, {}, {}
    local list              = u.nodes
    local skip              = nil
    local tips, bent, stiff = {}, {}, {}
    local lock              = 0
    local head, tail        = nil, nil
    local z0                = list[#list]
    local loop              = #list > 2 and (math.abs(list[1][1] - z0[1]) + math.abs(list[1][2] - z0[2]) < 1e-3 or (list[1][10] ~= nil and list[1][10] == z0[10] and list[1][11] == z0[11]))
    for i, n in ipairs(list) do
        local cut = skip
        local pos = self:getNodePosition(i - 1)
        if cut and not cut.live then
            pos, cut.live = cut.to, true
        elseif cut and n[10] and n[11] == cut.slot and (pos - cut.p):length() < cut.d then
            cut.n = cut.n + 1
            pos   = vec3(cut.to.x + cut.vx * cornerNudge * cut.n, cut.to.y + cut.vy * cornerNudge * cut.n, cut.to.z)
        elseif cut then
            cut, skip = nil, nil
        end
        pts[#pts + 1], ws[#ws + 1], src[#src + 1] = pos, n[4], i
        if cut then lock = #pts end
        if i == #list then tail = cut end
        local b = list[i + 1]
        if b and n[10] and b[10] and n[11] ~= b[11] then
            local EA, ra = linkRoad(u, n)
            local EB, rb = linkRoad(u, b)
            local arc, from, to, dA, dB, p1, p2
            local kept         = false
            local ring         = loop
            local pv, nx       = list[i - 1] or (ring and list[#list - 1]) or nil, list[i + 2] or (ring and list[2]) or nil
            local pn, pb       = self:getNodePosition(i - 1), self:getNodePosition(i)
            local wayA         = pv and pv[10] and pv[11] == n[11] and wayOf(u, pv, n, self:getNodePosition(list[i - 1] and i - 2 or #list - 2), pn, n) or nil
            local wayB         = nx and nx[10] and nx[11] == b[11] and wayOf(u, b, nx, pb, self:getNodePosition(list[i + 2] and i + 1 or 1), b) or nil
            local roomA, roomB = math.huge, math.huge
            local ownA         = not pv or (pv[10] ~= nil and pv[11] == n[11])
            local ownB         = not nx or (nx[10] ~= nil and nx[11] == b[11])
            if not ownA then roomA = 0.0 end
            if not ownB then roomB = 0.0 end
            for k = (roomA <= 0.0) and 0 or #pts - 1, 1, -1 do
                local sk = src[k]
                if sk and (k <= lock or not list[sk][10] or list[sk][11] ~= n[11]) then
                    roomA = (pts[k] - pts[#pts]):length() * cornerRoom
                    break
                end
            end
            for j = ownB and i + 2 or #list + 1, #list do
                local q = list[j]
                if not q[10] or q[11] ~= b[11] then
                    roomB = (self:getNodePosition(j - 1) - self:getNodePosition(i)):length() * cornerRoom
                    break
                end
            end
            local X, way = nil, nil
            if EA and EB and n[9] == 1 and b[9] == 1 then
                arc, from, to, dA, dB, p1, p2, X, way = RL.corner(EA, ra.side, n[10], n[12] + n[4] / 2.0, EB, rb.side, b[10], b[12] + b[4] / 2.0, cornerStep, cornerBend * math.max(n[4], b[4]), false, wayA, wayB, roomA, roomB, true)
                local x0, half                        = X and vec3(X), math.min(n[4], b[4]) / 2.0 - cornerSlack
                for try = 1, X and cornerTries or 0 do
                    local hit = false
                    for _, r in ipairs(u.link.roads) do
                        local E = RL.edges(r)
                        hit     = (E ~= nil and RL.clear(E, X, half)) or hit
                    end
                    if not hit then break end
                    if try == cornerTries then X = nil end
                end
                for try = 1, X and cornerTries + 1 or 0 do
                    local tip  = RL.tipOf(X, way[1], way[2], way[3], way[4], math.min(n[4], b[4]) / 2.0)
                    local deep = 0.0
                    for _, r in ipairs(u.link.roads) do
                        local E = RL.edges(r)
                        deep    = math.max(deep, E and RL.inside(E, tip) or 0.0)
                    end
                    if deep <= cornerIn then break end
                    if try > cornerTries then X = nil break end
                    local l  = math.max(1e-6, (tip - X):length())
                    X.x, X.y = X.x - (tip.x - X.x) * deep / l, X.y - (tip.y - X.y) * deep / l
                end
                if X and (X - x0):length() > cornerPush then X = nil end
                if X and dA > 0.0 then from = vec3(X) end
                if X and dB > 0.0 then to = to + (X - x0) end
                if X then tips[#tips + 1], bent[i], bent[i + 1] = X, true, true end
            end
            for try = 1, (EA and EB and not X) and 2 or 0 do
                arc, from, to, dA, dB, p1, p2 = RL.corner(EA, ra.side, n[10], n[12] + n[4] / 2.0, EB, rb.side, b[10], b[12] + b[4] / 2.0, cornerStep, cornerBend * math.max(n[4], b[4]), try == 2, wayA, wayB, roomA, roomB)
                local hit                     = false
                for _, q in ipairs(arc or {}) do
                    local w = n[4] + (b[4] - n[4]) * q.t
                    for _, r in ipairs(u.link.roads) do
                        local E = RL.edges(r)
                        hit     = hit or (E ~= nil and RL.clear(E, vec3(q.p), w / 2.0 - cornerSlack))
                    end
                end
                if not hit then break end
                if try == 2 and dA == 0.0 and dB == 0.0 then arc = {} end
                kept = try == 2
            end
            if EA and EB and not X and #(arc or {}) == 0 then stiff[i], stiff[i + 1] = true, true end
            if arc and dA > 0.0 then
                local w0, s0 = table.remove(ws), table.remove(src)
                table.remove(pts)
                local held   = {}
                local dx, dy = p1.x - from.x, p1.y - from.y
                local dl     = math.max(1e-9, math.sqrt(dx * dx + dy * dy))
                while #pts > lock and (pts[#pts] - p1):length() < dA + cornerNudge * (#held + 1) do
                    local sk = src[#pts]
                    if sk and (not list[sk][10] or list[sk][11] ~= n[11]) then break end
                    if sk then held[#held + 1] = {ws[#pts], sk} end
                    table.remove(pts)
                    table.remove(ws)
                    table.remove(src)
                end
                for j = #held, 1, -1 do
                    pts[#pts + 1], ws[#ws + 1], src[#src + 1] = vec3(from.x - dx / dl * cornerNudge * j, from.y - dy / dl * cornerNudge * j, from.z), held[j][1], held[j][2]
                end
                pts[#pts + 1], ws[#ws + 1], src[#src + 1] = from, w0, s0
                if i == 1 then head = {from = from, p = p1, d = dA} end
            end
            skip = nil
            if arc and dB > 0.0 then
                local dx, dy = to.x - p2.x, to.y - p2.y
                local dl     = math.max(1e-9, math.sqrt(dx * dx + dy * dy))
                skip         = {to = to, p = p2, d = dB, vx = dx / dl, vy = dy / dl, slot = b[11], n = 0}
            end
            local first, pushed = #pts + 1, false
            for _, q in ipairs(arc or {}) do
                local w = n[4] + (b[4] - n[4]) * q.t
                for _ = 1, X and 0 or 3 do
                    local moved = false
                    for _, r in ipairs(u.link.roads) do
                        local E = RL.edges(r)
                        if E and RL.clear(E, q.p, w / 2.0) then moved = true end
                    end
                    if not moved then break end
                    pushed = true
                end
                pts[#pts + 1], ws[#ws + 1], src[#src + 1] = q.p, w, false
            end
            for _ = 1, (pushed and kept) and cornerSmooth or 0 do
                local prev = pts[first - 1]
                for k = first, #pts do
                    local q, nxt = pts[k], pts[k + 1] or to or p2
                    pts[k]       = vec3((prev.x + 2.0 * q.x + nxt.x) / 4.0, (prev.y + 2.0 * q.y + nxt.y) / 4.0, q.z)
                    prev         = q
                end
            end
        end
        if b and n[10] and b[10] and n[11] == b[11] then
            for _, q in ipairs(legOf(u, n, b, self:getNodePosition(i - 1), self:getNodePosition(i)) or {}) do
                if not (cut and (q.p - cut.p):length() < cut.d) then
                    pts[#pts + 1], ws[#ws + 1], src[#src + 1] = q.p, n[4] + (b[4] - n[4]) * q.t, false
                end
            end
        end
    end
    if loop and head and #pts > 2 then
        local w0, s0 = table.remove(ws), table.remove(src)
        table.remove(pts)
        while #pts > 2 and src[#pts] == false and (pts[#pts] - head.p):length() < head.d do
            table.remove(pts)
            table.remove(ws)
            table.remove(src)
        end
        pts[#pts + 1], ws[#ws + 1], src[#src + 1] = vec3(head.from), w0, s0
    end
    if loop and tail and #pts > 2 then
        pts[1] = vec3(tail.to)
        while #pts > 2 and src[2] == false and (pts[2] - tail.p):length() < tail.d do
            table.remove(pts, 2)
            table.remove(ws, 2)
            table.remove(src, 2)
        end
    end
    local near = {}
    if loop and (stiff[1] or stiff[#list]) then stiff[1], stiff[#list] = true, true end
    for k = 1, next(stiff) and #pts or 0 do
        local a, b = pts[k - 1] or (loop and pts[#pts - 1]), pts[k + 1] or (loop and pts[2])
        local d1   = a and vec3(pts[k].x - a.x, pts[k].y - a.y, 0)
        local d2   = b and vec3(b.x - pts[k].x, b.y - pts[k].y, 0)
        local l1   = d1 and d1:length() or 0.0
        local l2   = d2 and d2:length() or 0.0
        if src[k] and stiff[src[k]] and l1 > 1e-6 and l2 > 1e-6 and d1:dot(d2) < holdTurn * l1 * l2 then
            if l1 > holdFrom then near[(k > 1) and k - 1 or #pts - 1] = {b = holdAt / l1} end
            if l2 > holdFrom then
                local i = (k < #pts) and k or 1
                near[i] = {a = holdAt / l2, b = near[i] and near[i].b}
            end
        end
    end
    for k = #pts - 1, 1, -1 do
        local q, a, b, w1, w2 = near[k], pts[k], pts[k + 1], ws[k], ws[k + 1]
        for _, t in ipairs(q and {q.b and 1.0 - q.b or false, q.a or false} or {}) do
            if t then
                table.insert(pts, k + 1, a + (b - a) * t)
                table.insert(ws, k + 1, w1 + (w2 - w1) * t)
                table.insert(src, k + 1, false)
            end
        end
    end
    local hard = {}
    if loop then
        local on             = bent[1] or bent[#list]
        bent[1], bent[#list] = on, on
    end
    for k, p in ipairs(pts) do
        local s = src[k]
        hard[k] = (s and list[s][9] == 1 and not bent[s]) or false
        for _, X in ipairs(tips) do hard[k] = hard[k] or (math.abs(p.x - X.x) < 1e-6 and math.abs(p.y - X.y) < 1e-6) end
    end
    m = {key = key, pts = pts, ws = ws, src = src, hard = hard}
    if self.id then denseMemo[self.id] = m end
    return denseCopy(m)
end
function Ghost:getNodeWidth(i) return self.u.nodes[i + 1][4] end
function Ghost:getNodeDepth(i) return self.u.nodes[i + 1][5] end
function Ghost:getNodeNormal(i) local n = self.u.nodes[i + 1] return vec3(n[6], n[7], n[8]) end
function Ghost:getOrCreatePersistentID() return self.u.pid end
function Ghost:getField(name)
    local f = self.u.fields
    if f and f[name] ~= nil then return f[name] end
    if name == "persistentId" then return self.u.pid end
    if self.u.cls == fenceCls then return "" end
    if self.u.cls == decalCls then return (name == "material") and marker or "" end
    if matKeys[name] then return marker end
    return ""
end

function Ghost:isSharp(i) return self.u.nodes[i + 1][9] == 1 end
function Ghost:getDynDataFieldbyName(name)
    local v = self.u.dyn[name]
    return (v ~= nil) and v or ""
end

function Ghost:setNodePosition(i, p)
    mark(self.id)
    local n = self.u.nodes[i + 1]
    if self.u.link and n[10] then return adopt(self.u, n, p) end
    n[1], n[2], n[3] = p.x, p.y, p.z
end

function Ghost:setNodeNormal(i, v)
    mark(self.id)
    local n          = self.u.nodes[i + 1]
    n[6], n[7], n[8] = v.x, v.y, v.z
end

function Ghost:setNodeWidth(i, w) mark(self.id) self.u.nodes[i + 1][4] = w end
function Ghost:setNodeDepth(i, d) mark(self.id) self.u.nodes[i + 1][5] = d end
function Ghost:deleteNode(i) mark(self.id) table.remove(self.u.nodes, i + 1) end

function Ghost:insertNode(p, w, d, nrm, i, sharp)
    mark(self.id)
    local at = math.min((i or #self.u.nodes) + 1, #self.u.nodes + 1)
    table.insert(self.u.nodes, at, {p.x, p.y, p.z, w, d or 0.0, nrm and nrm.x or 0.0, nrm and nrm.y or 0.0, nrm and nrm.z or 1.0, sharp and 1 or nil})
    return at - 1
end

local ghosts = {}

-- =============================================================================
-- UTILITIES
-- =============================================================================

local rev   = 0
local pids  = {rev = -1, map = {}}
local kinds = {rev = -1, list = {}}

local function newPid()
    seq = seq + 1
    return string.format("mage-%x-%x-%d", os.time(), math.floor(os.clock() * 1e6) % 0x7fffffff, seq)
end

local function add(u, id)
    if not id then
        id     = nextId
        nextId = nextId - 1
    end
    units[id]  = u
    ghosts[id] = setmetatable({id = id, u = u}, Ghost)
    if u.line then stamp = stamp + 1 end
    rev, log.members = rev + 1, log.members + 1
    mark(id)
    return id
end

local function clean(u)
    if type(u) ~= "table" or type(u.nodes) ~= "table" or #u.nodes < 2 or type(u.dyn) ~= "table" then return nil end
    for _, n in ipairs(u.nodes) do
        if type(n) ~= "table" or #n < 8 then return nil end
        for k = 1, 8 do if type(n[k]) ~= "number" then return nil end end
        local linked = type(u.link) == "table" and type(n[10]) == "number" and type(n[11]) == "number" and type(n[12]) == "number"
        if not linked then n[10], n[11], n[12] = nil, nil, nil end
        if n[9] ~= 1 then n[9] = linked and 0 or nil end
    end
    for k, v in pairs(u.dyn) do
        if type(k) ~= "string" or type(v) ~= "string" then return nil end
    end
    local out = {nodes = u.nodes, dyn = u.dyn, pid = (type(u.pid) == "string" and u.pid ~= "") and u.pid or newPid()}
    if type(u.link) == "table" and type(u.link.roads) == "table" then
        local roads = {}
        for i, r in ipairs(u.link.roads) do
            if type(r) == "table" and type(r.pid) == "string" and (r.side == 1 or r.side == 3) and r.deck ~= true then roads[i] = {pid = r.pid, id = tonumber(r.id) or 0, side = r.side, key = (type(r.key) == "string") and r.key or nil} end
        end
        out.link = next(roads) and {roads = roads} or nil
        for _, n in ipairs(u.nodes) do
            if n[10] and not roads[n[11]] then n[9], n[10], n[11], n[12] = (n[9] == 1) and 1 or nil, nil, nil, nil end
        end
    end
    out.name = (type(u.name) == "string" and u.name ~= "") and u.name or nil
    out.seed = (type(u.seed) == "string" and u.seed ~= "") and u.seed or nil
    if u.line == true then
        out.line = true
        out.cls  = (u.cls == decalCls or u.cls == fenceCls) and u.cls or nil
        if type(u.fields) == "table" then
            out.fields = {}
            for _, k in ipairs(keepKeys) do
                if type(u.fields[k]) == "string" then out.fields[k] = u.fields[k] end
            end
        end
    end
    return out
end

-- =============================================================================
-- API
-- =============================================================================

local function reset()
    C.wrote()
    units, ghosts, nextId, aliases, level = {}, {}, -1, {}, nil
    denseMemo, log.ver, log.loose         = {}, {}, {}
    rev, log.members                      = rev + 1, log.members + 1
    markAll()
end

local function load(levelPath)
    reset()
    level, meta = levelPath, {}
    if not levelPath or levelPath == "" then return 0 end
    local data = C.readJson(levelPath .. file)
    if not data or data.version ~= version or type(data.units) ~= "table" then return 0 end
    if type(data.meta) == "table" then meta = data.meta end
    local n = 0
    for _, raw in ipairs(data.units) do
        local u = clean(raw)
        if u then
            add(u)
            tie(u)
            n = n + 1
        end
    end
    return n
end

local function save(levelPath)
    levelPath = levelPath or level
    if not level or not levelPath or levelPath == "" then return false end
    local ids = {}
    for id in pairs(units) do
        ids[#ids + 1] = id
        if log.loose[id] then settle(id) end
    end
    table.sort(ids, function(a, b) return a > b end)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = units[id] end
    if #out == 0 and not next(meta) and not C.readJson(levelPath .. file) then return true end
    return jsonWriteFile(levelPath .. file, {version = version, units = out, meta = next(meta) and meta or nil}, false) ~= false
end

local function metaOf(key, value)
    if value ~= nil then meta[key] = value end
    return meta[key]
end

local function find(id)
    if log.loose[id] then settle(id) end
    if id and id < 0 then return ghosts[id] end
    return scenetree.findObjectById(id) or ghosts[id]
end

local function isGhost(id)
    return ghosts[id] ~= nil
end

local held = {}

local function list()
    local hit = held.all
    if not (hit and hit.members == log.members) then
        local ids = {}
        for id in pairs(units) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b) return a > b end)
        hit      = {members = log.members, list = ids}
        held.all = hit
    end
    local out = {}
    for i, id in ipairs(hit.list) do out[i] = id end
    return out
end

local function lines(cls)
    local key = tostring(cls)
    local hit = held[key]
    if not (hit and hit.members == log.members) then
        local list = {}
        for id, u in pairs(units) do
            if u.line and (cls == nil or (u.cls or meshCls) == cls) then list[#list + 1] = id end
        end
        table.sort(list, function(a, b) return a > b end)
        hit       = {members = log.members, list = list}
        held[key] = hit
    end
    local out = {}
    for i, id in ipairs(hit.list) do out[i] = id end
    return out
end

local function byPid(pid)
    local id = pids.map[pid]
    local u  = id and units[id]
    if u and u.line and tostring(u.pid) == pid then return id, u end
    if pids.rev == rev and id == nil then return nil end
    pids = {rev = rev, map = {}}
    for k, v in pairs(units) do
        if v.line then
            local q = tostring(v.pid)
            if not pids.map[q] or k > pids.map[q] then pids.map[q] = k end
        end
    end
    id = pids.map[pid]
    return id, id and units[id] or nil
end

local function kindLines(field)
    if kinds.rev == rev and kinds.field == field then return kinds.list end
    local out = {}
    for id, u in pairs(units) do
        if u.line and u.dyn[field] then out[#out + 1] = id end
    end
    table.sort(out, function(a, b) return a > b end)
    kinds = {rev = rev, field = field, list = out}
    return out
end

local function isLine(id)
    local u = units[id]
    return u ~= nil and u.line == true
end

local function count()
    local n = 0
    for _ in pairs(units) do n = n + 1 end
    return n
end

local function put(nodes, dyn, pid, id, name)
    C.wrote()
    return add({nodes = nodes, dyn = dyn, pid = pid or newPid(), name = name}, id)
end

local function capture(obj)
    local nodes = {}
    local mesh  = obj:getClassName() == meshCls
    for i = 0, obj:getNodeCount() - 1 do
        local p = obj:getNodePosition(i)
        if mesh then
            local n           = obj:getNodeNormal(i)
            nodes[#nodes + 1] = {p.x, p.y, p.z, obj:getNodeWidth(i), obj:getNodeDepth(i), n.x, n.y, n.z}
        else
            nodes[#nodes + 1] = {p.x, p.y, p.z, obj:getNodeWidth(i), 0.0, 0.0, 0.0, 1.0}
        end
    end
    local dyn = {}
    local id  = obj:getID()
    for _, f in ipairs(editor.getDynamicFields(id) or {}) do
        local v = editor.getFieldValue(id, f)
        if v ~= nil and v ~= "" then dyn[f] = tostring(v) end
    end
    local name = obj:getName()
    local u    = {nodes = nodes, dyn = dyn, pid = C.pidOf(obj), name = (name and name ~= "") and name or nil}
    if not mesh then
        u.cls, u.fields = decalCls, {}
        for _, k in ipairs(keepKeys) do u.fields[k] = C.objField(obj, k) end
    end
    return u
end

local function putLine(u, id)
    u.line = true
    u.pid  = u.pid or newPid()
    C.wrote()
    return add(u, id)
end

local function take(id)
    C.wrote()
    local u = units[id]
    if u and u.line then stamp = stamp + 1 end
    units[id], ghosts[id], denseMemo[id] = nil, nil, nil
    rev, log.members = rev + 1, log.members + 1
    mark(id)
    return u
end

local function restore(id, u)
    C.wrote()
    units[id]  = u
    ghosts[id] = setmetatable({id = id, u = u}, Ghost)
    if u.line then stamp = stamp + 1 end
    rev, log.members = rev + 1, log.members + 1
    mark(id)
end

local back = {}

local function toLine(id)
    local obj = scenetree.findObjectById(id)
    local u   = capture(obj)
    local e   = {id = id, fields = editor.copyFields(id), mesh = u.cls == nil, name = obj:getName()}
    local was = back[id]
    back[id]  = nil
    if was then
        u.pid, u.seed = was.pid, was.seed
    elseif not u.pid then
        u.seed = u.name or tostring(id)
    end
    if e.mesh then editor.deleteMesh(id) else editor.deleteRoad(id) end
    putLine(u, id)
    return e
end

local function toScene(e)
    local g      = ghosts[e.id]
    local dp, dw = nil, nil
    if g and g.u.link then dp, dw = g:dense() end
    local u    = take(e.id)
    local list = {}
    if dp then
        for i, p in ipairs(dp) do list[i] = {pos = p, width = dw[i], depth = 0.0, normal = vec3(0, 0, 1)} end
    else
        for i, n in ipairs(u.nodes) do list[i] = {pos = vec3(n[1], n[2], n[3]), width = n[4], depth = n[5], normal = vec3(n[6], n[7], n[8])} end
    end
    if e.id > 0 then SimObject.setForcedId(e.id) end
    local nid = e.mesh and editor.createMesh(meshCls, list, e.fields or {}) or editor.createRoad(list, e.fields or {})
    local obj = scenetree.findObjectById(nid)
    if e.mesh then
        for k in pairs(matKeys) do
            if (C.objField(obj, k) or marker) ~= marker then obj:setField(k, 0, marker) end
        end
    elseif C.objField(obj, "material") ~= ((u.fields or {}).material or marker) then
        obj:setField("material", 0, (u.fields or {}).material or marker)
    end
    for k, v in pairs(u.dyn) do editor.setDynamicFieldValue(nid, k, v, 0) end
    for _, f in ipairs(editor.getDynamicFields(nid) or {}) do
        if u.dyn[f] == nil then editor.setDynamicFieldValue(nid, f, "", 0) end
    end
    if (e.name or "") ~= "" then obj:setName(e.name) end
    back[nid] = {pid = u.pid, seed = u.seed}
    e.id      = nid
    return nid
end

local function convert(ids)
    local list = {}
    for _, id in ipairs(ids) do
        if not ghosts[id] and scenetree.findObjectById(id) then list[#list + 1] = toLine(id) end
    end
    if #list == 0 then return 0 end
    editor.history:commitAction("MageToData", {list = list}, function(data)
        for i = #data.list, 1, -1 do
            if ghosts[data.list[i].id] then toScene(data.list[i]) end
        end
    end, function(data)
        for _, e in ipairs(data.list) do
            if not ghosts[e.id] then local t = toLine(e.id) e.fields, e.name = t.fields, t.name end
        end
    end, true)
    return #list
end

local function unit(id)
    if log.loose[id] then settle(id) end
    if units[id] then tie(units[id]) end
    return units[id]
end

local function setNodes(id, nodes)
    C.wrote()
    rev = rev + 1
    mark(id)
    local u   = units[id]
    local t   = u.nodes
    local old = {}
    if u.link then
        for _, n in ipairs(t) do
            if n[10] then old[n[11] .. "|" .. n[10]] = n[4] end
        end
    end
    for i = #t, 1, -1 do t[i] = nil end
    for i, n in ipairs(nodes) do t[i] = n end
    if not u.link then return end
    for _, n in ipairs(t) do
        if n[10] then
            local live = livePos(u, n, old[n[11] .. "|" .. n[10]])
            if live and (vec3(n[1], n[2], n[3]) - live):length() > 1e-4 then
                adopt(u, n, vec3(n[1], n[2], n[3]))
            else
                local q = livePos(u, n)
                if q then n[1], n[2], n[3] = q.x, q.y, q.z end
            end
        end
    end
end

local outMax = 3.0

local function slide(id, i, p, blocked)
    local u    = units[id]
    local n    = u and u.nodes[i]
    local E, r = nil, nil
    if n then E, r = linkRoad(u, n) end
    if not E then return nil end
    local off    = n[12] + n[4] / 2.0
    local f0, f1 = n[10], RL.near(E, r.side, p, off) or n[10]
    local m      = u.nodes[(i == 1) and 2 or i - 1]
    local back   = (m and m[10] and m[11] == n[11] and m[10] or f0 - (f1 - f0)) > f0 and 0.05 or -0.05
    local function shut(f)
        local q = RL.point(E, r.side, f, off)
        local v = RL.point(E, r.side, f + back, off) - q
        local l = math.sqrt(v.x * v.x + v.y * v.y)
        if blocked(q, r.id) then return true end
        if l < 1e-6 then return false end
        local half = n[4] / 2.0 - 0.05
        local sd   = vec3(-v.y / l * half, v.x / l * half, 0)
        return blocked(q + sd, r.id) or blocked(q - sd, r.id)
    end
    local len   = (RL.point(E, r.side, f1, off) - RL.point(E, r.side, f0, off)):length()
    local steps = math.min(400, math.ceil(len / 0.25))
    local free  = not shut(f0) and f0 or nil
    for k = 1, steps do
        local f = f0 + (f1 - f0) * k / steps
        if not shut(f) then
            free = f
        elseif free then
            local bad = f
            for _ = 1, 10 do
                local mid = (free + bad) / 2.0
                if shut(mid) then bad = mid else free = mid end
            end
            break
        elseif len * k / steps > outMax then
            break
        end
    end
    return RL.point(E, r.side, free or f0, off)
end

local function setRaw(id, nodes, link)
    C.wrote()
    rev = rev + 1
    mark(id)
    local u = units[id]
    local t = u.nodes
    for i = #t, 1, -1 do t[i] = nil end
    for i, n in ipairs(nodes) do t[i] = shallowcopy(n) end
    u.link        = link and deepcopy(link) or nil
    denseMemo[id] = nil
end

local function setDyn(id, name, value)
    C.wrote()
    rev = rev + 1
    mark(id)
    local u = units[id]
    if u then u.dyn[name] = (value ~= nil and value ~= "") and value or nil end
end

local function alias(from, to)
    aliases[from] = to
end

local function resolve(id)
    local seen = {}
    while aliases[id] and not seen[id] do
        seen[id] = true
        id       = aliases[id]
    end
    return id
end

local function getDyn(id, name)
    return units[id] and units[id].dyn[name]
end

C.setGhosts({isGhost = isGhost, setDyn = setDyn, getDyn = getDyn, resolve = resolve, lines = lines, find = find, take = take, restore = restore})

M.load    = load
M.save    = save
M.meta    = metaOf
M.reset   = reset
M.find    = find
M.isGhost = isGhost
M.list    = list
M.lines   = lines
M.isLine  = isLine
M.putLine = putLine
M.clean   = clean
M.unit    = unit
M.denseOf  = function(u) return setmetatable({u = u}, Ghost):dense() end
M.setNodes = setNodes
M.setRaw   = setRaw
M.slide    = slide
M.toScene  = toScene
M.convert  = convert
M.count    = count
M.put      = put
M.capture  = capture
M.take     = take
M.restore  = restore
M.setDyn   = setDyn
M.alias    = alias
M.resolve  = resolve
M.byPid    = byPid
M.kindOf   = kindLines
M.rev      = function() return rev end
M.touch    = function() rev = rev + 1 markAll() end
M.mark     = mark
M.changes  = function() return log.seq end
M.since    = since
M.members  = function() return log.members end
M.level    = function() return level end
M.stamp    = function() return stamp end
M.fenceCls = fenceCls

return M
