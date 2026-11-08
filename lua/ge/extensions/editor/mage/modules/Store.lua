-- =============================================================================
-- MaGE - building sources kept as data, out of the scene
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local file     = "art/shapes/mage/mage_store.json"
local version  = 1
local meshCls  = "MeshRoad"
local marker   = "WarningMaterial"
local matKeys  = {topMaterial = true, bottomMaterial = true, sideMaterial = true}

-- =============================================================================
-- STATE
-- =============================================================================

local units   = {}
local nextId  = -1
local level   = nil
local seq     = 0
local aliases = {}

-- =============================================================================
-- STAND-INS
-- =============================================================================

local Ghost   = {}
Ghost.__index = Ghost

function Ghost:getID() return self.id end
function Ghost:getClassName() return meshCls end
function Ghost:getName() return "" end
function Ghost:getNodeCount() return #self.u.nodes end
function Ghost:getNodePosition(i) local n = self.u.nodes[i + 1] return vec3(n[1], n[2], n[3]) end
function Ghost:getNodeWidth(i) return self.u.nodes[i + 1][4] end
function Ghost:getNodeDepth(i) return self.u.nodes[i + 1][5] end
function Ghost:getNodeNormal(i) local n = self.u.nodes[i + 1] return vec3(n[6], n[7], n[8]) end
function Ghost:getOrCreatePersistentID() return self.u.pid end
function Ghost:getField(name)
    if matKeys[name] then return marker end
    if name == "persistentId" then return self.u.pid end
    return ""
end

function Ghost:getDynDataFieldbyName(name)
    local v = self.u.dyn[name]
    return (v ~= nil) and v or ""
end

function Ghost:setNodePosition(i, p)
    local n          = self.u.nodes[i + 1]
    n[1], n[2], n[3] = p.x, p.y, p.z
end

function Ghost:setNodeNormal(i, v)
    local n          = self.u.nodes[i + 1]
    n[6], n[7], n[8] = v.x, v.y, v.z
end

function Ghost:setNodeWidth(i, w) self.u.nodes[i + 1][4] = w end
function Ghost:setNodeDepth(i, d) self.u.nodes[i + 1][5] = d end
function Ghost:deleteNode(i) table.remove(self.u.nodes, i + 1) end

function Ghost:insertNode(p, w, d, nrm, i)
    local at = math.min((i or #self.u.nodes) + 1, #self.u.nodes + 1)
    table.insert(self.u.nodes, at, {p.x, p.y, p.z, w, d or 0.0, nrm and nrm.x or 0.0, nrm and nrm.y or 0.0, nrm and nrm.z or 1.0})
    return at - 1
end

local ghosts = {}

-- =============================================================================
-- UTILITIES
-- =============================================================================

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
    return id
end

local function clean(u)
    if type(u) ~= "table" or type(u.nodes) ~= "table" or #u.nodes < 2 or type(u.dyn) ~= "table" then return nil end
    for _, n in ipairs(u.nodes) do
        if type(n) ~= "table" or #n < 8 then return nil end
        for k = 1, 8 do if type(n[k]) ~= "number" then return nil end end
    end
    for k, v in pairs(u.dyn) do
        if type(k) ~= "string" or type(v) ~= "string" then return nil end
    end
    return {nodes = u.nodes, dyn = u.dyn, pid = (type(u.pid) == "string" and u.pid ~= "") and u.pid or newPid()}
end

-- =============================================================================
-- API
-- =============================================================================

local function reset()
    units, ghosts, nextId, aliases = {}, {}, -1, {}
end

local function load(levelPath)
    reset()
    level = levelPath
    if not levelPath or levelPath == "" then return 0 end
    local data = C.readJson(levelPath .. file)
    if not data or data.version ~= version or type(data.units) ~= "table" then return 0 end
    local n = 0
    for _, raw in ipairs(data.units) do
        local u = clean(raw)
        if u then
            add(u)
            n = n + 1
        end
    end
    return n
end

local function save(levelPath)
    levelPath = levelPath or level
    if not levelPath or levelPath == "" then return false end
    local ids = {}
    for id in pairs(units) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return a > b end)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = units[id] end
    if #out == 0 and not C.readJson(levelPath .. file) then return true end
    return jsonWriteFile(levelPath .. file, {version = version, units = out}, false) ~= false
end

local function find(id)
    if id and id < 0 then return ghosts[id] end
    return scenetree.findObjectById(id) or ghosts[id]
end

local function isGhost(id)
    return ghosts[id] ~= nil
end

local function list()
    local out = {}
    for id in pairs(units) do out[#out + 1] = id end
    table.sort(out, function(a, b) return a > b end)
    return out
end

local function count()
    local n = 0
    for _ in pairs(units) do n = n + 1 end
    return n
end

local function put(nodes, dyn, pid, id)
    return add({nodes = nodes, dyn = dyn, pid = pid or newPid()}, id)
end

local function capture(obj)
    local nodes = {}
    for i = 0, obj:getNodeCount() - 1 do
        local p, n        = obj:getNodePosition(i), obj:getNodeNormal(i)
        nodes[#nodes + 1] = {p.x, p.y, p.z, obj:getNodeWidth(i), obj:getNodeDepth(i), n.x, n.y, n.z}
    end
    local dyn = {}
    local id  = obj:getID()
    for _, f in ipairs(editor.getDynamicFields(id) or {}) do
        local v = editor.getFieldValue(id, f)
        if v ~= nil and v ~= "" then dyn[f] = tostring(v) end
    end
    return {nodes = nodes, dyn = dyn, pid = C.pidOf(obj)}
end

local function take(id)
    local u = units[id]
    units[id], ghosts[id] = nil, nil
    return u
end

local function restore(id, u)
    units[id]  = u
    ghosts[id] = setmetatable({id = id, u = u}, Ghost)
end

local function setDyn(id, name, value)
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

M.load     = load
M.save     = save
M.reset    = reset
M.find     = find
M.isGhost  = isGhost
M.list     = list
M.count    = count
M.put      = put
M.capture  = capture
M.take     = take
M.restore  = restore
M.setDyn   = setDyn
M.alias    = alias
M.resolve  = resolve
M.level    = function() return level end

return M
