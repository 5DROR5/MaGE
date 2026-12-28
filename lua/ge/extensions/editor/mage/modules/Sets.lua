-- =============================================================================
-- MaGE - groups: what each build made and the roads it was made from, kept with the map
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local file    = "art/shapes/mage/mage_sets.json"
local version = 1
local kindsOk = {buildings = true, walks = true, street = true}

-- =============================================================================
-- STATE
-- =============================================================================

local sets, dead, level = {}, {}, nil

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function keyOf(pids)
    local list = {}
    for _, p in ipairs(pids) do list[#list + 1] = p end
    table.sort(list)
    return table.concat(list, ",")
end

local function index(id, list)
    for k, s in ipairs(list or sets) do
        if s.id == id then return k end
    end
    return nil
end

local function order(s)
    return tonumber(s.id:match("%d+$")) or 0
end

local function newId()
    local n = 0
    for _, s in ipairs(sets) do n = math.max(n, order(s)) end
    for _, s in ipairs(dead) do n = math.max(n, order(s)) end
    return "set" .. (n + 1)
end

local function kindKey(kinds)
    return kinds and table.concat(kinds, "+") or ""
end

local function newName(count, kinds)
    local day, n = os.date("%Y-%m-%d"), 0
    for _, s in ipairs(sets) do
        if s.day == day then n = n + 1 end
    end
    for _, s in ipairs(dead) do
        if s.day == day then n = n + 1 end
    end
    return day .. "_" .. kindKey(kinds) .. "_" .. count .. "Roads_" .. (n + 1), day
end

local function cleanKinds(raw)
    if type(raw) ~= "table" then return nil end
    local out, seen = {}, {}
    for _, k in ipairs(raw) do
        if kindsOk[k] and not seen[k] then out[#out + 1], seen[k] = k, true end
    end
    table.sort(out)
    return #out > 0 and out or nil
end

local function clean(raw)
    if type(raw) ~= "table" or type(raw.id) ~= "string" or type(raw.name) ~= "string" or type(raw.roads) ~= "table" then return nil end
    local roads = {}
    for _, p in ipairs(raw.roads) do
        if type(p) == "string" and p ~= "" then roads[#roads + 1] = p end
    end
    if #roads == 0 then return nil end
    return {id = raw.id, name = raw.name, roads = roads, day = type(raw.day) == "string" and raw.day or nil, street = type(raw.street) == "table" and raw.street or nil, kinds = cleanKinds(raw.kinds)}
end

local function copy(s)
    local roads = {}
    for k, p in ipairs(s.roads) do roads[k] = p end
    local kinds = nil
    for k, v in ipairs(s.kinds or {}) do
        kinds    = kinds or {}
        kinds[k] = v
    end
    return {id = s.id, name = s.name, roads = roads, day = s.day, street = s.street and deepcopy(s.street), kinds = kinds}
end

-- =============================================================================
-- API
-- =============================================================================

local function load(levelPath)
    sets, dead, level = {}, {}, levelPath
    if not levelPath or levelPath == "" then return 0 end
    local data = C.readJson(levelPath .. file)
    if not data or data.version ~= version or type(data.sets) ~= "table" then return 0 end
    for _, raw in ipairs(data.sets) do
        local s = clean(raw)
        if s and not index(s.id) then sets[#sets + 1] = s end
    end
    return #sets
end

local function save(levelPath)
    levelPath = levelPath or level
    if not levelPath or levelPath == "" then return false end
    if #sets == 0 and not C.readJson(levelPath .. file) then return true end
    return jsonWriteFile(levelPath .. file, {version = version, sets = sets}, false) ~= false
end

local function list()
    return sets
end

local function get(id)
    local k = id and index(id)
    return k and sets[k] or nil
end

local function revive(id)
    local k = index(id, dead)
    if not k then return nil end
    local s = table.remove(dead, k)
    sets[#sets + 1] = s
    table.sort(sets, function(a, b) return order(a) < order(b) end)
    return s
end

local function retire(id)
    local k = index(id)
    if k then dead[#dead + 1] = table.remove(sets, k) end
end

local function find(pids, kinds)
    local key, kk = keyOf(pids), kindKey(cleanKinds(kinds))
    for _, s in ipairs(sets) do
        if keyOf(s.roads) == key and kindKey(s.kinds) == kk then return s end
    end
    for _, s in ipairs(dead) do
        if keyOf(s.roads) == key and kindKey(s.kinds) == kk then return revive(s.id) end
    end
    return nil
end

local function has(s, kind)
    if not s.kinds then return true end
    for _, k in ipairs(s.kinds) do
        if k == kind then return true end
    end
    return false
end

local function covers(s, kinds)
    for _, k in ipairs(kinds) do
        if not has(s, k) then return false end
    end
    return true
end

local function all()
    local out = {}
    for _, s in ipairs(sets) do out[#out + 1] = s end
    for _, s in ipairs(dead) do out[#out + 1] = s end
    table.sort(out, function(a, b) return order(a) < order(b) end)
    return out
end

local function make(pids, kinds)
    kinds           = cleanKinds(kinds)
    local name, day = newName(#pids, kinds)
    local s         = {id = newId(), name = name, roads = {}, day = day, kinds = kinds}
    for k, p in ipairs(pids) do s.roads[k] = p end
    table.sort(s.roads)
    sets[#sets + 1] = s
    return s
end

local function snapshot()
    local out = {live = {}, dead = {}}
    for k, s in ipairs(sets) do out.live[k] = copy(s) end
    for k, s in ipairs(dead) do out.dead[k] = copy(s) end
    return out
end

local function restore(snap)
    sets, dead = {}, {}
    for k, s in ipairs(snap.live) do sets[k] = copy(s) end
    for k, s in ipairs(snap.dead) do dead[k] = copy(s) end
end

local function rename(id, name)
    local s = get(id)
    if s and name ~= "" then s.name = name end
end

local function addRoads(id, pids)
    local s = get(id)
    if not s then return 0 end
    local have, n = {}, 0
    for _, p in ipairs(s.roads) do have[p] = true end
    for _, p in ipairs(pids) do
        if not have[p] then
            s.roads[#s.roads + 1], have[p], n = p, true, n + 1
        end
    end
    table.sort(s.roads)
    return n
end

local function dropRoads(id, pids)
    local s = get(id)
    if not s then return 0 end
    local out, gone = {}, {}
    for _, p in ipairs(pids) do gone[p] = true end
    for _, p in ipairs(s.roads) do
        if not gone[p] then out[#out + 1] = p end
    end
    local n = #s.roads - #out
    s.roads = out
    return n
end

local function setRoads(id, pids)
    local s = get(id)
    if not s then return 0 end
    s.roads = {}
    for k, p in ipairs(pids) do s.roads[k] = p end
    table.sort(s.roads)
    return #s.roads
end

local function sameRoads(a, b)
    return keyOf(a) == keyOf(b)
end

local function remove(id)
    local k = index(id)
    if k then table.remove(sets, k) end
end

M.load      = load
M.save      = save
M.list      = list
M.get       = get
M.find      = find
M.make      = make
M.snapshot  = snapshot
M.restore   = restore
M.rename    = rename
M.addRoads  = addRoads
M.dropRoads = dropRoads
M.setRoads  = setRoads
M.sameRoads = sameRoads
M.remove    = remove
M.retire    = retire
M.revive    = revive
M.all       = all
M.has       = has
M.covers    = covers
M.order     = order

return M
