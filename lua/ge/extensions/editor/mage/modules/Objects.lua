-- =============================================================================
-- MaGE - my objects: the user's own library of models
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C       = require("editor/mage/core/Common")
local Collada = require("editor/mage/core/Collada")
local Modules = require("editor/mage/core/Modules")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local dirs     = {Modules.objDir, "/art/shapes/mage/scan/"}
local matFile  = "main.materials.json"
local holeGap  = 0.005
local flatGap  = 0.003
local listAge  = 2.0
local holeKind = {window = true, door = true}
local zeros    = {x = {start = true, middle = true, ["end"] = true}, y = {back = true, middle = true, front = true}, z = {bottom = true, middle = true, top = true}}
local zeroDef  = {x = "middle", y = "back", z = "bottom"}
local turns    = {[0] = true, [90] = true, [180] = true, [270] = true}
local packKeys = {"type", "name", "size", "shape", "rise", "hole", "dx", "dy", "dz", "turn", "tags", "anchor", "at", "hand", "gap", "icon"}
local ownDir   = "/art/shapes/mage/"

-- =============================================================================
-- STATE
-- =============================================================================

local listed = nil
local libNow = nil

-- =============================================================================
-- FILES
-- =============================================================================

local function files(force)
    if listed and not force and os.clock() - listed.at < listAge then return listed.list end
    local list = {}
    for _, dir in ipairs(dirs) do
        for _, f in ipairs(FS:findFiles(dir, "*.dae", -1, true, false) or {}) do list[#list + 1] = C.lead(f) end
    end
    table.sort(list)
    listed = {at = os.clock(), list = list}
    return list
end

local function shortName(path)
    for _, dir in ipairs(dirs) do
        if path:startswith(dir) then return path:sub(#dir + 1) end
    end
    return path
end

local function folderOf(path)
    return path:startswith(dirs[1]) and "my objects" or "window scans"
end

-- =============================================================================
-- MEASURE
-- =============================================================================

local function scanned(path)
    local dir, id = path:match("^(.*/)(w%d+)%.dae$")
    if not dir then return nil end
    local d = C.readJson(dir .. "index.json")
    for _, w in ipairs(d and type(d.windows) == "table" and d.windows or {}) do
        if type(w) == "table" and w.id == id then return type(w.inset) == "number" and w.inset or false end
    end
    return nil
end

local function spun(v, turn)
    if turn == 90 then return -v.y, v.x end
    if turn == 180 then return -v.x, -v.y end
    if turn == 270 then return v.y, -v.x end
    return v.x, v.y
end

local function placed(e, meshes, o)
    local turn = turns[o.turn or 0] and (o.turn or 0) or 0
    local zero = {}
    for k, def in pairs(zeroDef) do zero[k] = (o.zero and zeros[k][o.zero[k]]) and o.zero[k] or def end
    local off  = {x = o.off and o.off.x or 0.0, y = o.off and o.off.y or 0.0, z = o.off and o.off.z or 0.0}
    local lo   = {x = math.huge, y = math.huge, z = math.huge}
    local hi   = {x = -math.huge, y = -math.huge, z = -math.huge}
    local seen = {}
    for _, sm in ipairs(meshes) do
        for _, v in ipairs(sm.verts) do
            if not seen[v] then
                seen[v]          = true
                local x, y       = spun(v, turn)
                lo.x, lo.y, lo.z = math.min(lo.x, x), math.min(lo.y, y), math.min(lo.z, v.z)
                hi.x, hi.y, hi.z = math.max(hi.x, x), math.max(hi.y, y), math.max(hi.z, v.z)
            end
        end
    end
    local function pick(k, a, b, c)
        if zero[k] == a then return lo[k] end
        if zero[k] == c then return hi[k] end
        return (lo[k] + hi[k]) / 2
    end
    e.turn, e.zero, e.off = turn, zero, off
    e.dx                  = off.x - pick("x", "start", "middle", "end")
    e.dy                  = off.y - pick("y", "back", "middle", "front")
    e.dz                  = off.z - pick("z", "bottom", "middle", "top")
    e.size                = {hi.x - lo.x, hi.z - lo.z, hi.y - lo.y}
    e.shape               = "rect"
    return e
end

local function measure(path, o)
    o          = o or {}
    local text = readFile(path)
    if type(text) ~= "string" then return nil, C.tr("could not read %s", path) end
    local ok, meshes = pcall(Collada.read, text)
    if not ok or not meshes or #meshes == 0 then return nil, C.tr("could not read %s", path) end
    if o.kind and not holeKind[o.kind] then return placed({file = path}, meshes, o), nil, meshes end
    local dy             = o.dy
    local known          = scanned(path)
    local inset          = dy or known or 0.0
    local all, behind    = {}, {}
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    local z0, z1         = math.huge, -math.huge
    for _, sm in ipairs(meshes) do
        for _, v in ipairs(sm.verts) do
            all[#all + 1] = v
            if v.y >= -inset + holeGap then behind[#behind + 1] = v end
            x0, x1 = math.min(x0, v.x), math.max(x1, v.x)
            y0, y1 = math.min(y0, v.y), math.max(y1, v.y)
            z0, z1 = math.min(z0, v.z), math.max(z1, v.z)
        end
    end
    local e = {file = path, size = {x1 - x0, z1 - z0, y1 - y0}, noWall = (dy == nil and known == false) or nil}
    if #behind > 0 then
        local h         = Modules.outline(behind)
        e.shape, e.rise = h.shape, h.rise
        e.hole, e.dy    = {x = h.x, z = h.z - z0, w = h.w, h = h.h}, inset
    else
        local g         = Modules.outline(all)
        e.shape, e.rise = g.shape, g.rise
        e.dy            = dy or (-y1 - flatGap)
    end
    return e, nil, meshes
end

-- =============================================================================
-- LIBRARY
-- =============================================================================

local function readLib()
    local d = C.readJson(Modules.libFile) or {}
    if type(d.items) ~= "table" then d.items = {} end
    local keep = {}
    for _, e in ipairs(d.items) do
        if type(e) == "table" and type(e.file) == "string" and Modules.packKinds[e.type] then keep[#keep + 1] = e end
    end
    d.items, d.version = keep, 1
    return d
end

local function library()
    if libNow and os.clock() - libNow.at < listAge then return libNow.d end
    libNow = {d = readLib(), at = os.clock()}
    return libNow.d
end

local function edit(fn)
    local d = readLib()
    fn(d)
    if not C.writeJson(Modules.libFile, d) then return false end
    libNow = {d = d, at = os.clock()}
    Modules.reset()
    return true
end

local function absolute(def, dir)
    local out = shallowcopy(def)
    if type(def.Stages) == "table" then
        out.Stages = {}
        for i, st in ipairs(def.Stages) do
            local t = {}
            for k, v in pairs(type(st) == "table" and st or {}) do
                t[k] = (type(v) == "string" and k:find("Map$") and v ~= "" and v:sub(1, 1) ~= "/") and (dir .. v) or v
            end
            out.Stages[i] = t
        end
    end
    return out
end

local function matsOf(path, meshes)
    local want, list, n = {}, {}, 0
    for _, sm in ipairs(meshes) do
        if not want[sm.material] then
            want[sm.material] = true
            n                 = n + 1
        end
    end
    local dir = path:match("^(.*/)")
    while dir and n > 0 do
        local found = {dir .. matFile}
        for _, f in ipairs(FS:findFiles(dir, "*.materials.json", 0, true, false) or {}) do found[#found + 1] = C.lead(f) end
        for _, f in ipairs(found) do
            for key, def in pairs(C.readJson(f) or {}) do
                local name = type(def) == "table" and (want[key] and key or (type(def.mapTo) == "string" and want[def.mapTo] and def.mapTo)) or nil
                if name then
                    list[#list + 1] = {name = name, def = absolute(def, dir)}
                    want[name], n   = nil, n - 1
                end
            end
        end
        dir = dir:match("^(.*/)[^/]+/$")
    end
    return list
end

local function kept(path, name, meshes)
    if path:startswith(dirs[1]) then return path end
    local stem = name:gsub("[^%w_%-]", "_")
    local dst  = dirs[1] .. stem .. ".dae"
    local n    = 1
    while FS:fileExists(dst) do
        n   = n + 1
        dst = dirs[1] .. stem .. "_" .. n .. ".dae"
    end
    FS:copyFile(path, dst)
    if not FS:fileExists(dst) then return nil end
    local list = matsOf(path, meshes)
    if #list > 0 and not C.storeMaterials(dirs[1] .. matFile, list) then return nil end
    return dst
end

local function add(path, kind, name, o)
    o                    = o or {}
    o.kind               = kind
    local e, err, meshes = measure(path, o)
    if not e then return nil, err end
    local file = kept(path, name, meshes)
    if not file then return nil, C.tr("could not write %s", dirs[1]) end
    e.file, e.type, e.name, e.noWall = file, kind, name, nil
    if kind == "custom" then e.anchor, e.at, e.hand, e.gap, e.icon = o.anchor, o.at, o.hand, o.gap, o.icon end
    local done                       = edit(function(d)
        local keep = {}
        for _, it in ipairs(d.items) do
            if it.file:lower() ~= file:lower() then keep[#keep + 1] = it end
        end
        keep[#keep + 1] = e
        d.items         = keep
    end)
    if not done then return nil, C.tr("could not write the objects file") end
    return e
end

local function itemOf(path)
    for _, o in ipairs(library().items) do
        if o.file == path then return o end
    end
    return nil
end

local function setDepth(path, dy)
    local e, err = measure(path, {dy = dy})
    if not e then return nil, err end
    local found = false
    local done  = edit(function(d)
        for _, o in ipairs(d.items) do
            if o.file == path then
                found                                 = true
                o.size, o.shape, o.rise, o.hole, o.dy = e.size, e.shape, e.rise, e.hole, e.dy
            end
        end
    end)
    if not done then return nil, C.tr("could not write the objects file") end
    return found and e or nil
end

local function setPlace(path, o)
    local cur = itemOf(path)
    if not cur then return nil end
    local e, err = measure(path, {kind = cur.type, turn = o.turn or cur.turn, zero = o.zero or cur.zero, off = o.off or cur.off})
    if not e then return nil, err end
    local done = edit(function(d)
        for _, it in ipairs(d.items) do
            if it.file == path then
                it.turn, it.zero, it.off, it.size = e.turn, e.zero, e.off, e.size
                it.dx, it.dy, it.dz               = e.dx, e.dy, e.dz
                for _, k in ipairs({"anchor", "at", "hand", "gap", "icon"}) do
                    if o[k] ~= nil then it[k] = o[k] end
                end
            end
        end
    end)
    if not done then return nil, C.tr("could not write the objects file") end
    return e
end

local function worldShape(id)
    local obj = id and scenetree.findObjectById(id)
    if not obj or obj:getClassName() ~= "TSStatic" then return nil end
    local p = obj:getField("shapeName", 0)
    if type(p) ~= "string" or not p:lower():match("%.dae$") then return nil end
    return C.lead(p)
end

local function remove(path)
    return edit(function(d)
        local keep = {}
        for _, o in ipairs(d.items) do
            if o.file ~= path then keep[#keep + 1] = o end
        end
        d.items = keep
    end)
end

-- =============================================================================
-- PACK
-- =============================================================================

local function packMats(file, dir, mats, copied)
    local ok, meshes = pcall(Collada.read, readFile(file) or "")
    for _, sm in ipairs(ok and meshes or {}) do
        local m   = sm.material
        local src = m and not mats[m] and Modules.packMat(m)
        local def = src and C.matDef(C.readJson(src), m)
        if type(def) == "table" then
            def = deepcopy(def)
            C.relocate(def, src:match("^(.*/)"), ownDir, dir, copied)
            def.persistentId = nil
            mats[m]          = def
        end
    end
end

local function makePack(name, list, keep)
    local dir  = Modules.packRoot .. name .. "/"
    local d    = C.readJson(dir .. "pack.json") or {}
    if type(d.items) ~= "table" then d.items = {} end
    local mats   = C.readJson(dir .. matFile)
    mats         = mats or {}
    local copied = C.newCopies()
    local made   = {}
    local fresh  = {}
    for _, e in ipairs(list) do
        local base = e.file:match("([^/]+)$")
        local stem = base:gsub("%.[dD][aA][eE]$", "")
        local n    = 1
        while made[base:lower()] do
            n    = n + 1
            base = stem .. "_" .. n .. ".dae"
        end
        if not C.copyFile(e.file, dir .. base) then return nil, C.tr("could not write %s", dir .. base) end
        local q = {}
        for _, k in ipairs(packKeys) do q[k] = e[k] end
        q.file                 = base
        made[base:lower()]     = q
        fresh[#fresh + 1]      = q
        packMats(e.file, dir, mats, copied)
    end
    local items = {}
    for _, it in ipairs(d.items) do
        if not (type(it) == "table" and type(it.file) == "string" and made[it.file:lower()]) then items[#items + 1] = it end
    end
    for _, q in ipairs(fresh) do items[#items + 1] = q end
    d.items = items
    if next(mats) and not C.writeJson(dir .. matFile, mats) then return nil, C.tr("could not write %s", dir .. matFile) end
    if not C.writeJson(dir .. "pack.json", d) then return nil, C.tr("could not write %s", dir .. "pack.json") end
    if not keep then
        local gone = {}
        for _, e in ipairs(list) do gone[e.file] = true end
        edit(function(lib)
            local rest = {}
            for _, o in ipairs(lib.items) do
                if not gone[o.file] then rest[#rest + 1] = o end
            end
            lib.items = rest
        end)
    end
    Modules.reset()
    return #fresh, dir
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.dirs       = dirs
M.folderOf   = folderOf
M.files      = files
M.shortName  = shortName
M.measure    = measure
M.library    = library
M.add        = add
M.remove     = remove
M.setDepth   = setDepth
M.setPlace   = setPlace
M.worldShape = worldShape
M.makePack   = makePack

return M
