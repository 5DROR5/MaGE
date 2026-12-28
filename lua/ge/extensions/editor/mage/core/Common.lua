-- =============================================================================
-- MaGE - shared helpers
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

M.fileRev  = 0
M.matNames = {}

local bit                        = require("bit")
local band, bor, bxor, bnot      = bit.band, bit.bor, bit.bxor, bit.bnot
local lshift, rshift, rol, tobit = bit.lshift, bit.rshift, bit.rol, bit.tobit

-- =============================================================================
-- TRANSLATION
-- =============================================================================

local function slug(s, def)
    local k = tostring(s or ""):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    return (k ~= "") and k or def
end

local keys = {map = {}, n = 0, most = 4096}

local function transKey(s)
    local k = keys.map[s]
    if k then return k end
    if keys.n >= keys.most then keys.map, keys.n = {}, 0 end
    k                   = "mage.ui." .. slug(s, ""):sub(1, 60)
    keys.map[s], keys.n = k, keys.n + 1
    return k
end

local function isRtlText(s)
    return type(s) == "string" and s:find("[\214\215\216\217]") ~= nil
end

local function lookup(s)
    if type(s) ~= "string" or s == "" or isRtlText(s) then return s end
    local v = core_locales.translate(transKey(s), s)
    if type(v) == "string" and v ~= "" then return v end
    return s
end

local function tr(f, ...)
    local s = lookup(f)
    if select("#", ...) == 0 then return s end
    local ok, out = pcall(string.format, s, ...)
    if ok then return out end
    local ok2, out2 = pcall(string.format, f, ...)
    return ok2 and out2 or f
end

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function levelDir()
    local dir = editor.getLevelPath()
    return dir ~= "" and dir or nil
end

local function readJson(path)
    local data = jsonReadFile(path)
    return type(data) == "table" and data or nil
end

local function matDef(data, name)
    if not data or type(name) ~= "string" then return nil end
    if type(data[name]) == "table" then return data[name] end
    local low = name:lower()
    for k, v in pairs(data) do
        if type(v) == "table" and (tostring(k):lower() == low or tostring(v.name):lower() == low or tostring(v.mapTo):lower() == low) then return v end
    end
    return nil
end

local function side(p, q, r)
    return (q[1] - p[1]) * (r[2] - p[2]) - (q[2] - p[2]) * (r[1] - p[1])
end

local function uvMix(p, q, t)
    return p and q and {u = p.u + (q.u - p.u) * t, v = p.v + (q.v - p.v) * t}
end

local function secondUv(st)
    for k, v in pairs(st) do
        if type(k) == "string" and k:find("UseUV$") and v == 1 then return true end
    end
    return false
end

local function rootOf(parent, x)
    while parent[x] ~= x do
        parent[x] = parent[parent[x]]
        x         = parent[x]
    end
    return x
end

-- =============================================================================
-- CONFIG
-- =============================================================================

local configSections = {"curb", "walk", "wall", "profile", "roof"}

local function text(v)
    return (type(v) == "string" and v ~= "") and v or nil
end

local function number(v)
    v = tonumber(v)
    if v and v == v and v ~= math.huge and v ~= -math.huge then return v end
    return nil
end

local function numbers(v, n)
    if type(v) ~= "table" then return nil end
    local out = {}
    for i = 1, n do
        out[i] = number(v[i])
        if not out[i] then return nil end
    end
    return out
end

local function texts(v)
    if type(v) ~= "table" then return nil end
    local out = {}
    for _, x in ipairs(v) do
        if text(x) then out[#out + 1] = x end
    end
    return out
end

local function pair(v)
    local n = number(v)
    if n then return {n, n} end
    if type(v) ~= "table" then return nil end
    local a = number(v[1])
    if not a then return nil end
    return {a, number(v[2]) or a}
end

local function cell(v)
    local c = numbers(v, 7)
    if not c then return nil end
    local r = type(v) == "table" and numbers({v[8], v[9], v[10], v[11]}, 4)
    if r and r[1] >= 0 and r[2] >= 0 and r[3] <= 1 and r[4] <= 1 and r[3] - r[1] > 1e-4 and r[4] - r[2] > 1e-4 then
        c[8], c[9], c[10], c[11] = r[1], r[2], r[3], r[4]
    end
    for k = 1, 6 do c[k] = round(c[k]) end
    local cols, rows, x, y, w, h, pad = c[1], c[2], c[3], c[4], c[5], c[6], c[7]
    if cols < 1 or rows < 1 or cols > 64 or rows > 64 or x < 0 or y < 0 or w < 1 or h < 1 or x + w > cols or y + h > rows then return nil end
    c[7] = math.max(0.0, math.min(0.45, pad))
    return c
end

local function frames(d)
    if type(d) ~= "table" or type(d.textureCoords) ~= "table" then return nil end
    local most = number(d.textureCoordCount)
    local out  = {}
    for i, r in ipairs(d.textureCoords) do
        if most and i > most + 1 then break end
        local n = (type(r) == "string") and numbers({r:match("^%s*(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")}, 4) or numbers(r, 4)
        if n and n[1] >= 0 and n[2] >= 0 and n[3] > 1e-4 and n[4] > 1e-4 and n[1] + n[3] <= 1 + 1e-4 and n[2] + n[4] <= 1 + 1e-4 then
            out[#out + 1] = {n[1], n[2], math.min(1, n[1] + n[3]), math.min(1, n[2] + n[4])}
        end
    end
    if #out == 0 then return nil end
    local cols, rows = number(d.texCols), number(d.texRows)
    cols, rows       = round(cols or 1), round(rows or 1)
    return {cols = math.max(1, math.min(64, cols)), rows = math.max(1, math.min(64, rows)), rects = out}
end

local function cleanStyle(st)
    st.label    = text(st.label)
    st.material = text(st.material)
    st.from     = text(st.from)
    st.color    = numbers(st.color, 3)
    st.scale    = pair(st.scale)
    st.off      = numbers(st.off, 2)
    st.cell     = cell(st.cell)
    st.segment  = numbers(st.segment, 2)
    st.weight   = number(st.weight)
    st.band     = number(st.band)
    st.rot      = number(st.rot)
    st.sequence = texts(st.sequence)
    st.also     = texts(st.also)
    st.config   = (st.config == true) or nil
    return st
end

local function cleanAtlas(a)
    a.bands, a.bandPx = number(a.bands), number(a.bandPx)
    a.paintRows       = numbers(a.paintRows, 2)
    a.plainRows       = numbers(a.plainRows, 2)
    a.plainSlice      = numbers(a.plainSlice, 2)
    a.uScale          = number(a.uScale)
    a.paintOn         = text(a.paintOn)
    if not (a.bands and a.bandPx and a.paintRows and a.plainRows) or a.bands < 1 or a.bandPx <= 0 then return nil end
    return a
end

local function cleanMap(map, fn)
    if type(map) ~= "table" then return nil end
    for k, v in pairs(map) do
        map[k] = (type(k) == "string" and type(v) == "table") and fn(v) or nil
    end
    return map
end

local function cleanStyles(data)
    if type(data) ~= "table" then return nil end
    data.version      = number(data.version)
    data.seed         = number(data.seed)
    data.defaultScale = number(data.defaultScale)
    data.fieldPrefix  = text(data.fieldPrefix)
    data.axes         = cleanMap(data.axes, function(a)
        a.field, a.label = text(a.field), text(a.label)
        return a
    end)
    data.materials = cleanMap(data.materials, function(m)
        m.scale, m.atlas = pair(m.scale), text(m.atlas)
        return m
    end)
    data.atlases = cleanMap(data.atlases, cleanAtlas)
    data.presets = cleanMap(data.presets, function(kind) return cleanMap(kind, function(v) return v end) end)
    for _, k in ipairs(configSections) do
        local sec = (type(data[k]) == "table") and data[k] or nil
        if sec then
            sec.material         = text(sec.material)
            sec.meshroadMaterial = text(sec.meshroadMaterial)
            sec.default          = text(sec.default)
            sec.styles           = cleanMap(sec.styles, cleanStyle)
            for key, v in pairs(sec) do
                if type(key) == "string" and key:find("History$") then sec[key] = texts(v) end
            end
        end
        data[k] = sec
    end
    return data
end

local function upgrade(data)
    if not data then return nil end
    local walk = data.walk and data.walk.styles or {}
    if walk.sidewalk1 and walk.sidewalk1.material == "mage_sidewalk1" and not walk.sidewalk1.rot then walk.sidewalk1.rot = 90 end
    return data
end

local function readStyles(path)
    return upgrade(cleanStyles(readJson(path)))
end

local md5K, md5S = {}, {
    7,12,17,22, 7,12,17,22, 7,12,17,22, 7,12,17,22,
    5, 9,14,20, 5, 9,14,20, 5, 9,14,20, 5, 9,14,20,
    4,11,16,23, 4,11,16,23, 4,11,16,23, 4,11,16,23,
    6,10,15,21, 6,10,15,21, 6,10,15,21, 6,10,15,21,
}
for i = 0, 63 do
    md5K[i + 1] = tobit(math.floor(math.abs(math.sin(i + 1)) * 4294967296))
end

local function md5(msg)
    local len = #msg
    msg       = msg .. string.char(0x80) .. string.rep("\0", (55 - len) % 64)

    local bits = len * 8
    for i = 0, 3 do
        msg = msg .. string.char(band(rshift(bits, i * 8), 0xFF))
    end
    msg = msg .. string.char(0, 0, 0, 0)

    local a0, b0, c0, d0 = tobit(0x67452301), tobit(0xefcdab89),
                           tobit(0x98badcfe), tobit(0x10325476)
    for chunk = 0, #msg / 64 - 1 do
        local M = {}
        for j = 0, 15 do
            local o              = chunk * 64 + j * 4
            local b1, b2, b3, b4 = msg:byte(o + 1, o + 4)
            M[j]                 = tobit(bor(b1, lshift(b2, 8), lshift(b3, 16), lshift(b4, 24)))
        end
        local A, B, C, D = a0, b0, c0, d0
        for i = 0, 63 do
            local F, g
            if i < 16 then
                F, g = bor(band(B, C), band(bnot(B), D)), i
            elseif i < 32 then
                F, g = bor(band(D, B), band(bnot(D), C)), (5 * i + 1) % 16
            elseif i < 48 then
                F, g = bxor(B, bxor(C, D)), (3 * i + 5) % 16
            else
                F, g = bxor(C, bor(B, bnot(D))), (7 * i) % 16
            end
            F          = tobit(F + A + md5K[i + 1] + M[g])
            A, D, C, B = D, C, B, tobit(B + rol(F, md5S[i + 1]))
        end
        a0, b0, c0, d0 = tobit(a0 + A), tobit(b0 + B), tobit(c0 + C), tobit(d0 + D)
    end

    local function hex(w)
        local out = {}
        for i = 0, 3 do
            out[#out + 1] = string.format("%02x", band(rshift(w, i * 8), 0xFF))
        end
        return table.concat(out)
    end
    return hex(a0) .. hex(b0) .. hex(c0) .. hex(d0)
end

local fieldPrefix     = "mage_"
local legacyPrefix    = "pit_"
local styleFile       = "mage_styles.json"
local legacyStyleFile = "pit_sidewalk_styles.json"
local sessionMats     = "/settings/mage/preview.materials.json"
local heldMats        = "/settings/mage/held.materials.json"
local trialMats       = "/settings/mage/try.materials.json"

local function fieldName(name)
    if type(name) == "string" and name:startswith(legacyPrefix) then
        return fieldPrefix .. name:sub(#legacyPrefix + 1)
    end
    return name
end

local function legacyField(name)
    if type(name) == "string" and name:startswith(fieldPrefix) then
        return legacyPrefix .. name:sub(#fieldPrefix + 1)
    end
    return nil
end

local function stylePathIn(dir)
    local path = dir .. styleFile
    if not FS:fileExists(path) and FS:fileExists(dir .. legacyStyleFile) then return dir .. legacyStyleFile end
    return path
end

local function removeFile(path)
    if not M.exists(path) then return false end
    M.fileRev = M.fileRev + 1
    return M.doom(path) or FS:removeFile(path) == 0
end

local images = {png = true, dds = true, jpg = true, jpeg = true, tga = true}

local function dropCache(path)
    local p = tostring(path)
    if p:sub(-4):lower() ~= ".dae" then return end
    if p:sub(1, 1) ~= "/" then p = "/" .. p end
    local c = p:sub(1, -5) .. ".cdae"
    FS:removeFile("/temp" .. c)
    FS:removeFile(c)
end

local function copyFile(from, to)
    M.fileRev = M.fileRev + 1
    M.revive(to)
    dropCache(to)
    FS:copyFile(from, to)
    return FS:fileExists(to)
end

local function inDir(dir, v)
    if v:sub(1, 2) == "./" then return dir .. v:sub(3) end
    if not v:find("/") then return dir .. v end
    return (v:sub(1, 1) == "/") and v or ("/" .. v)
end

local function newCopies()
    return {from = {}, taken = {}}
end

local function putCopy(full, outDir, copied)
    local key = full:lower()
    if copied.from[key] ~= nil then return copied.from[key] or nil end
    local name = full:match("([^/]+)$")
    local dst  = outDir .. name
    if copied.taken[dst:lower()] then dst = outDir .. hashStringSHA256(key):sub(1, 8) .. "_" .. name end
    local ok = copyFile(full, dst)
    copied.from[key] = ok and dst or false
    if ok then copied.taken[dst:lower()] = true end
    return ok and dst or nil
end

local function relocate(def, srcDir, keep, outDir, copied)
    local function walk(t)
        local keys = {}
        for k in pairs(t) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            local v = t[k]
            if type(v) == "table" then
                walk(v)
            elseif type(v) == "string" then
                local e = v:match("%.(%w+)$")
                if e and images[e:lower()] then
                    local full = inDir(srcDir, v)
                    t[k]       = full:lower():sub(1, #keep) == keep:lower() and putCopy(full, outDir, copied) or full
                end
            end
        end
    end
    walk(def)
end

local function writeJson(path, data)
    M.keep(path)
    M.fileRev        = M.fileRev + 1
    M.matNames[path] = nil
    return jsonWriteFile(path, data, true) ~= false
end

local matHold = nil

local function heldOf(file)
    matHold[file] = matHold[file] or {list = {}, seen = {}, edits = {}}
    return matHold[file]
end

local function matAt(file, name)
    for _, e in ipairs(matHold and matHold[file] and matHold[file].list or {}) do
        if e.name == name then return e.def end
    end
    return matDef(readJson(file), name)
end

local function matKept(file, name)
    local q = matHold and matHold[file]
    if q and q.seen[name] then return true end
    local names = M.matNames[file]
    if not names then
        names = {}
        for k, v in pairs(readJson(file) or {}) do
            if type(v) == "table" then names[k] = true end
        end
        M.matNames[file] = names
    end
    return names[name] == true
end

local matTrial = false

local function storeMaterials(file, list)
    if matTrial then
        local fresh = nil
        for _, e in ipairs(list) do
            if not scenetree.findObject(e.name) then
                fresh         = fresh or {}
                fresh[e.name] = e.def
            end
        end
        if fresh and not writeJson(trialMats, fresh) then return false end
        if fresh then loadJsonMaterialsFile(trialMats) end
        return true
    end
    if matHold then
        local q, fresh = heldOf(file), nil
        for _, e in ipairs(list) do
            if not q.seen[e.name] then
                q.seen[e.name]      = true
                q.list[#q.list + 1] = e
            end
            if not scenetree.findObject(e.name) then
                fresh         = fresh or {}
                fresh[e.name] = e.def
            end
        end
        if fresh and not writeJson(heldMats, fresh) then return false end
        if fresh then loadJsonMaterialsFile(heldMats) end
        return true
    end
    local cur              = readJson(file) or {}
    local changed, missing = false, false
    for _, e in ipairs(list) do
        if not cur[e.name] then
            cur[e.name] = e.def
            changed     = true
        end
        if not scenetree.findObject(e.name) then missing = true end
    end
    if changed and not writeJson(file, cur) then return false end
    if missing then loadJsonMaterialsFile(file) end
    return true
end

local function editMaterials(file, fn)
    if matHold then
        local q               = heldOf(file)
        q.edits[#q.edits + 1] = fn
        return true
    end
    local cur = readJson(file)
    if cur and fn(cur) then return writeJson(file, cur) end
    return true
end

local function holdMaterials(on)
    if on then
        matHold = matHold or {}
        return true
    end
    local h, ok = matHold, true
    matHold     = nil
    for file, q in pairs(h or {}) do
        local cur     = readJson(file) or {}
        local changed = false
        for _, e in ipairs(q.list) do
            if not cur[e.name] then cur[e.name], changed = e.def, true end
        end
        for _, fn in ipairs(q.edits) do changed = fn(cur) or changed end
        if changed and not writeJson(file, cur) then ok = false end
    end
    return ok
end

local loadedHere = {}

local function loadMaterials(list, again)
    local out, any = {}, false
    for _, e in ipairs(list) do
        if again or not scenetree.findObject(e.name) then out[e.name], any = e.def, true end
    end
    if not any then return true end
    if not writeJson(sessionMats, out) then return false end
    loadJsonMaterialsFile(sessionMats)
    for k in pairs(out) do loadedHere[k] = true end
    return true
end

local objectHistory = nil

local ghosts = nil

local function history()
    objectHistory = objectHistory or require("editor/api/objectHistoryActions")()
    return objectHistory
end

local function setGhosts(h)
    ghosts = h
end

local function roads(cls)
    local out = {}
    for _, nm in ipairs(scenetree.findClassObjects(cls) or {}) do
        local obj = scenetree.findObject(nm)
        if obj then out[#out + 1] = obj end
    end
    for _, id in ipairs(ghosts and ghosts.lines(cls) or {}) do out[#out + 1] = ghosts.find(id) end
    return out
end

local writes = 0

local function wrote()
    writes = writes + 1
end

local function writesNow()
    return writes
end

local function liveId(id)
    return ghosts and ghosts.resolve(id) or id
end

local function dynNow(id, field)
    if ghosts and ghosts.isGhost(id) then return ghosts.getDyn(id, field) end
    local obj = scenetree.findObjectById(id)
    local v   = obj and obj:getDynDataFieldbyName(field, 0)
    return (v ~= nil and v ~= "") and v or nil
end

local function dynSet(id, field, value)
    local at = liveId(id)
    if ghosts and ghosts.isGhost(at) then
        ghosts.setDyn(at, field, value)
    elseif scenetree.findObjectById(at) then
        editor.setDynamicFieldValue(at, field, value or "", 0)
    end
end

local function setDynWithUndo(ids, field, value)
    wrote()
    local old = {}
    for i, id in ipairs(ids) do old[i] = dynNow(liveId(id), field) end
    editor.history:commitAction("MageField", {ids = ids, field = field, old = old, new = value}, function(d)
        wrote()
        for i, id in ipairs(d.ids) do dynSet(id, d.field, d.old[i]) end
    end, function(d)
        wrote()
        for _, id in ipairs(d.ids) do dynSet(id, d.field, d.new) end
    end)
end

local function setFieldWithUndo(ids, field, value)
    history().changeObjectFieldWithUndo(ids, field, value)
end

local function collide()
    Engine.setNeedCollisionRebuild(true)
end

local redoLen, redoTop = 0, nil

local function histKey()
    local h = editor.history
    local u = h and h.undoStack or {}
    local r = h and h.redoStack or {}
    return #u .. "|" .. #r .. "|" .. tostring(u[#u]) .. "|" .. tostring(r[#r])
end

local function collideFrame()
    local h   = editor.history
    local n   = #h.redoStack
    local top = h.undoStack[#h.undoStack]
    if n > redoLen or (n < redoLen and top == redoTop) then collide() end
    redoLen, redoTop = n, h.redoStack[n]
end

local function deleteWithUndo(id)
    if ghosts and ghosts.isGhost(id) then
        local u = ghosts.take(id)
        editor.history:commitAction("MageDeleteLine", {id = id, u = u}, function(d) ghosts.restore(d.id, d.u) end, function(d) ghosts.take(d.id) end, true)
        return
    end
    history().deleteObjectWithUndo(id)
    collide()
end

local txDepth = 0
local waiting = {}

local function transaction(name, fn)
    txDepth = txDepth + 1
    if txDepth == 1 then editor.history:beginTransaction(name) end
    local ok, err = pcall(fn)
    txDepth       = txDepth - 1
    if txDepth == 0 then editor.history:endTransaction() end
    if not ok then error(err, 0) end
end

local function busy()
    return txDepth > 0 or editor.history.currentTransaction ~= nil
end

local function calm(fn)
    if busy() then
        waiting[#waiting + 1] = fn
        return
    end
    fn()
end

local function drain()
    if not waiting[1] or busy() then return end
    local list = waiting
    waiting    = {}
    for _, fn in ipairs(list) do fn() end
end

local function roundTo(v, n)
    return round(v * n) / n
end

local nums = {map = {}, n = 0}

local function num(v)
    local hit = v == v and nums.map[v]
    if hit then return hit end
    local t = string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", "")
    if t == "" or t == "-" or t == "-0" then t = "0" end
    if v ~= v then return t end
    if nums.n >= 200000 then nums.map, nums.n = {}, 0 end
    nums.map[v], nums.n = t, nums.n + 1
    return t
end

local sigSkip = {id = true, fid = true, srcIds = true, presets = true, jointLinks = true}

local rowKeys, rowOrders = {}, {}

local function rowOrder(n)
    local order = rowOrders[n]
    if order then return order end
    order = {}
    local function walk(k)
        order[#order + 1] = k
        rowKeys[k]        = rowKeys[k] or tostring(k)
        for c = k * 10, math.min(k * 10 + 9, n) do walk(c) end
    end
    for k = 1, math.min(9, n) do walk(k) end
    if n <= 512 then rowOrders[n] = order end
    return order
end

local function sigText(value)
    local mt = type(value) == "table" and getmetatable(value)
    while mt and type(mt.__index) == "table" do
        local flat = {}
        for k, v in pairs(mt.__index) do flat[k] = v end
        for k, v in pairs(value) do flat[k] = v end
        value = flat
        mt    = getmetatable(mt.__index)
    end
    local parts, seen = {}, {}
    local function put(v, depth)
        local t = type(v)
        if t == "number" then
            parts[#parts + 1] = num(v)
        elseif t == "string" then
            parts[#parts + 1] = v
        elseif t == "boolean" then
            parts[#parts + 1] = v and "T" or "F"
        elseif t == "cdata" then
            parts[#parts + 1] = num(v.x) .. "," .. num(v.y) .. "," .. num(v.z)
        elseif t == "table" then
            if seen[v] or depth > 8 then
                parts[#parts + 1] = "@"
                return
            end
            seen[v] = true
            local n, count = #v, 0
            for _ in pairs(v) do count = count + 1 end
            local row = n > 0 and count == n
            for i = 1, row and n or 0 do row = row and not rawequal(v[i], nil) end
            if row then
                local order = rowOrder(n)
                local m     = #parts + 1
                parts[m]    = "{"
                for i = 1, n do
                    local k  = order[i]
                    local e  = v[k]
                    local te = type(e)
                    m        = m + 1
                    parts[m] = rowKeys[k]
                    if te == "cdata" then
                        m        = m + 1
                        parts[m] = num(e.x) .. "," .. num(e.y) .. "," .. num(e.z)
                    elseif te == "number" then
                        m        = m + 1
                        parts[m] = num(e)
                    else
                        put(e, depth + 1)
                        m = #parts
                    end
                end
                parts[m + 1] = "}"
                return
            end
            local keys, strs, by, clash = {}, {}, {}, false
            for k in pairs(v) do
                if not sigSkip[k] then
                    local s = tostring(k)
                    clash   = clash or by[s] ~= nil
                    by[s] = k
                    keys[#keys + 1] = k
                    strs[#strs + 1] = s
                end
            end
            if clash then
                table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            else
                table.sort(strs)
                for i, s in ipairs(strs) do keys[i] = by[s] end
            end
            parts[#parts + 1] = "{"
            for _, k in ipairs(keys) do
                parts[#parts + 1] = tostring(k)
                put(v[k], depth + 1)
            end
            parts[#parts + 1] = "}"
        end
    end
    put(value, 0)
    return table.concat(parts, "|")
end

local function fileNum(v)
    return tonumber(string.format("%.14g", v))
end

local function encode(v)
    if type(v) ~= "table" then return jsonEncode(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    if #keys == 0 then return "{}" end
    local parts = {}
    if #keys == #v then
        for i = 1, #v do parts[i] = encode(v[i]) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, k in ipairs(keys) do parts[i] = jsonEncode(tostring(k)) .. ":" .. encode(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function inPoly(poly, p)
    local inside, j = false, #poly
    for i = 1, #poly do
        local a, b = poly[i], poly[j]
        if (a.y > p.y) ~= (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x then inside = not inside end
        j = i
    end
    return inside
end

local arcStep    = math.rad(7.5)
local insetLeast = 0.2
local squareGap  = 0.02
local softStep   = 0.75
local softMost   = 24
local softFlat   = 0.002
local tiltLeast  = 0.01

local function arcPoints(a, b, bulge)
    local dx, dy = b.x - a.x, b.y - a.y
    local c      = math.sqrt(dx * dx + dy * dy)
    if c < 1e-6 or math.abs(bulge) < 1e-4 then return {} end
    local sag   = bulge * c
    local r     = (c * c / 4.0 + sag * sag) / (2.0 * math.abs(sag))
    local sgn   = (sag > 0) and 1.0 or -1.0
    local nx    = dy / c * sgn
    local ny    = -dx / c * sgn
    local cx    = (a.x + b.x) / 2.0 - nx * (r - math.abs(sag))
    local cy    = (a.y + b.y) / 2.0 - ny * (r - math.abs(sag))
    local a0    = math.atan2(a.y - cy, a.x - cx)
    local sweep = 4.0 * math.atan(2.0 * math.abs(bulge)) * sgn
    local n     = math.max(2, math.ceil(math.abs(sweep) / arcStep))
    local out   = {}
    for k = 1, n - 1 do
        local t = a0 + sweep * k / n
        local f = k / n
        out[k]  = vec3(cx + r * math.cos(t), cy + r * math.sin(t), a.z + (b.z - a.z) * f)
    end
    return out
end

local function softPoints(p0, a, b, p3, step, more)
    local function knot(t, p, q) return t + math.sqrt(math.max(1e-6, math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2))) end
    local t0     = 0.0
    local t1     = knot(t0, p0, a)
    local t2     = knot(t1, a, b)
    local t3     = knot(t2, b, p3)
    local dx, dy = b.x - a.x, b.y - a.y
    local len    = math.sqrt(dx * dx + dy * dy)
    local n      = math.max(2, math.min(softMost, math.ceil(len / (step or softStep))))
    local out    = {}
    local vals   = more and {} or nil
    local bent   = false
    local function mix(p, q, ta, tb, t)
        local f = (t - ta) / (tb - ta)
        return p.x + (q.x - p.x) * f, p.y + (q.y - p.y) * f
    end
    local function one(v, t)
        local a1 = v[1] + (v[2] - v[1]) * (t - t0) / (t1 - t0)
        local a2 = v[2] + (v[3] - v[2]) * (t - t1) / (t2 - t1)
        local a3 = v[3] + (v[4] - v[3]) * (t - t2) / (t3 - t2)
        local b1 = a1 + (a2 - a1) * (t - t0) / (t2 - t0)
        local b2 = a2 + (a3 - a2) * (t - t1) / (t3 - t1)
        return b1 + (b2 - b1) * (t - t1) / (t2 - t1)
    end
    for k = 1, n - 1 do
        local f = k / n
        local t = t1 + (t2 - t1) * f
        if more then
            vals[k] = {}
            for j, v in ipairs(more) do vals[k][j] = one(v, t) end
        end
        local a1x, a1y = mix(p0, a, t0, t1, t)
        local a2x, a2y = mix(a, b, t1, t2, t)
        local a3x, a3y = mix(b, p3, t2, t3, t)
        local g        = (t - t0) / (t2 - t0)
        local b1x, b1y = a1x + (a2x - a1x) * g, a1y + (a2y - a1y) * g
        g              = (t - t1) / (t3 - t1)
        local b2x, b2y = a2x + (a3x - a2x) * g, a2y + (a3y - a2y) * g
        g              = (t - t1) / (t2 - t1)
        local x, y     = b1x + (b2x - b1x) * g, b1y + (b2y - b1y) * g
        out[k]         = vec3(x, y, a.z + (b.z - a.z) * f)
        if math.abs((x - a.x) * dy - (y - a.y) * dx) > softFlat * len then bent = true end
    end
    if more then return out, vals end
    return bent and out or {}
end

local function ringLine(pts, bulges, i)
    local n    = #pts
    local soft = bulges and bulges.soft
    local a, b = pts[i], pts[i % n + 1]
    local sa   = soft and soft[i]
    local sb   = soft and soft[i % n + 1]
    if not (sa or sb) then return arcPoints(a, b, bulges and bulges[i] or 0.0) end
    local p0 = sa and pts[(i - 2) % n + 1] or (a * 2.0 - b)
    local p3 = sb and pts[(i + 1) % n + 1] or (b * 2.0 - a)
    return softPoints(p0, a, b, p3)
end

local function ringPath(pts, bulges)
    local out, corner = {}, {}
    local n           = #pts
    local soft        = bulges and bulges.soft
    for i = 1, n do
        out[#out + 1] = pts[i]
        if not (soft and soft[i]) then corner[#out] = i end
        for _, q in ipairs(ringLine(pts, bulges, i)) do out[#out + 1] = q end
    end
    return out, corner
end

local dupTol = 1e-3

local function apart(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local function ringTrim(path, corner, near)
    local uniq, marks = {}, {}
    for i, q in ipairs(path) do
        local last = uniq[#uniq]
        if not last or apart(q, last) > dupTol then
            uniq[#uniq + 1] = q
            marks[#uniq]    = corner[i]
        elseif not marks[#uniq] then
            marks[#uniq] = corner[i]
        end
    end
    while #uniq > 3 and apart(uniq[#uniq], uniq[1]) <= dupTol do
        marks[1] = marks[1] or marks[#uniq]
        uniq[#uniq], marks[#uniq] = nil, nil
    end
    path, corner    = uniq, marks
    local n         = #path
    local out, keep = {}, {}
    for i = 1, n do
        local drop = false
        if not corner[i] then
            for _, step in ipairs({-1, 1}) do
                local j = (i + step - 1) % n + 1
                while not corner[j] and j ~= i do j = (j + step - 1) % n + 1 end
                if corner[j] and (path[i] - path[j]):length() < near(corner[j]) then drop = true end
            end
        end
        if not drop then
            out[#out + 1] = path[i]
            keep[#out]    = corner[i]
        end
    end
    return out, keep
end

local function ringWalls(n, soft)
    local of, first = {}, nil
    for i = 1, n do
        if not (soft and soft[i]) then first = first or i end
    end
    if not first then return of, nil end
    local cur = first
    for k = 0, n - 1 do
        local i = (first + k - 1) % n + 1
        if not (soft and soft[i]) then cur = i end
        of[i] = cur
    end
    return of, first
end

local function wallName(id)
    local base = id and id:match("^(%a+)") or nil
    return (base == "start" or base == "end" or base == "left" or base == "right") and base or "right"
end

local function wallIds(n, soft, ids)
    local out, used = {}, {}
    for i = 1, n do
        local id = not (soft and soft[i]) and ids and ids[i]
        if id and not used[id] then out[i], used[id] = id, true end
    end
    for i = 1, n do
        if not (soft and soft[i]) and not out[i] then
            local k = i
            while used["w" .. k] do k = k + 1 end
            out[i], used["w" .. k] = "w" .. k, true
        end
    end
    return out
end

local function freshWall(from, used)
    local base = (from and from:match("^(%a+)")) or "w"
    local k    = 2
    while used[base .. k] do k = k + 1 end
    used[base .. k] = true
    return base .. k
end

local function bayPoints(a, b, d, s)
    local v   = vec3(b.x - a.x, b.y - a.y, 0)
    local len = v:length()
    if len < 1e-9 then return nil end
    local e  = v / len
    local n  = vec3(e.y, -e.x, 0)
    local t  = math.max(0.0, math.min(1.0, s)) * len / 2.0
    local p1 = vec3(a.x, a.y, 0) + e * t + n * d
    if s >= 1.0 - 1e-6 then return p1 end
    return p1, vec3(b.x, b.y, 0) - e * t + n * d
end

local function ringArea(pts)
    local a = 0.0
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1]
        a          = a + p.x * q.y - q.x * p.y
    end
    return a / 2.0
end

local function ringInset(pts, dist)
    local n, out = #pts, {}
    for i = 1, n do
        local a, p, b  = pts[(i - 2) % n + 1], pts[i], pts[i % n + 1]
        local ux, uy   = p.x - a.x, p.y - a.y
        local vx, vy   = b.x - p.x, b.y - p.y
        local ul, vl   = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
        ux, uy, vx, vy = ux / ul, uy / ul, vx / vl, vy / vl
        local mx, my   = -(uy + vy), ux + vx
        local ml       = math.sqrt(mx * mx + my * my)
        local d        = type(dist) == "table" and dist[i] or dist
        if ml < 1e-6 then
            out[i] = vec3(p.x - uy * d, p.y + ux * d, p.z)
        else
            mx, my  = mx / ml, my / ml
            local k = d / math.max(insetLeast, mx * -uy + my * ux)
            out[i] = vec3(p.x + mx * k, p.y + my * k, p.z)
        end
    end
    return out
end

local function ringSimple(pts)
    local n = #pts
    local function side(a, b, p) return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) end
    for i = 1, n do
        local a, b = pts[i], pts[i % n + 1]
        for j = i + 2, n do
            if not (i == 1 and j == n) then
                local c, d = pts[j], pts[j % n + 1]
                if side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0 then return false end
            end
        end
    end
    return true
end

local function ringShort(path, corner, half, least, most)
    local pts, ids, hs, src, gone = {}, {}, {}, {}, {}
    for i, p in ipairs(path) do pts[i], ids[i], hs[i], src[i] = p, corner[i] or false, half[i], i end
    local stuck = {}
    local sound = ringSimple(pts)
    while #pts > 3 do
        local n         = #pts
        local ins       = ringInset(pts, hs)
        local at, short = nil, math.huge
        for i = 1, n do
            local j = i % n + 1
            if not stuck[src[i]] then
                local p, q, u, v = pts[i], pts[j], ins[i], ins[j]
                local l          = apart(p, q)
                if l < short and ((ids[i] and ids[j] and l < (least or 0.0)) or (q.x - p.x) * (v.x - u.x) + (q.y - p.y) * (v.y - u.y) <= 0.0) then at, short = i, l end
            end
        end
        local spike = nil
        for i = 1, n do
            local a, p, b = pts[(i - 2) % n + 1], pts[i], pts[i % n + 1]
            local along   = (p.x - a.x) * (b.x - p.x) + (p.y - a.y) * (b.y - p.y)
            if along < -0.99 * apart(a, p) * apart(p, b) and not stuck[src[i]] then spike = i break end
        end
        at = spike or at
        if not at then break end
        local pick, best = nil, math.huge
        for _, k in ipairs(spike and {spike} or {at, at % n + 1}) do
            local a, p, b = pts[(k - 2) % n + 1], pts[k], pts[k % n + 1]
            local grow    = ((b.x - p.x) * (p.y - a.y) - (b.y - p.y) * (p.x - a.x)) / 2.0
            local cost    = math.max(grow, 0.0) * 4.0 + math.max(-grow, 0.0)
            if cost < best and grow <= (most or math.huge) then
                local try = {}
                for m = 1, n do if m ~= k then try[#try + 1] = pts[m] end end
                if not sound or ringSimple(try) then pick, best = k, cost end
            end
        end
        if pick then
            local h    = (pick - 2) % n + 1
            local lh   = apart(pts[h], pts[pick])
            local ln   = apart(pts[pick], pts[pick % n + 1])
            local lost = ids[pick]
            if lost then
                local w = h
                if ln > lh then
                    lost, ids[h] = ids[h], lost
                else
                    while not ids[w] do w = (w - 2) % n + 1 end
                end
                if lost then
                    gone[lost] = ids[w]
                    for was, now in pairs(gone) do if now == lost then gone[was] = ids[w] end end
                end
            end
            table.remove(pts, pick)
            table.remove(ids, pick)
            table.remove(hs, pick)
            table.remove(src, pick)
        else
            stuck[src[at]] = true
        end
    end
    local marks = {}
    for i, k in ipairs(ids) do marks[i] = k or nil end
    return pts, marks, gone, src
end

local function ringSquare(pts, corner, half)
    local n, out, src, at = #pts, {}, {}, {}
    local tail            = nil
    local function put(p, i)
        out[#out + 1] = p
        src[#out]     = i
    end
    for i = 1, n do
        local a, p, b = pts[(i - 2) % n + 1], pts[i], pts[i % n + 1]
        if not corner[i] then
            put(p, i)
        else
            local c      = {}
            local ux, uy = p.x - a.x, p.y - a.y
            local vx, vy = b.x - p.x, b.y - p.y
            local ul, vl = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
            local cs     = math.max(-1.0, math.min(1.0, (ux * vx + uy * vy) / (ul * vl)))
            local e      = half[i] * math.tan(math.acos(cs) / 2.0) + squareGap
            local before = (e < ul * 0.45) and vec3(p.x - ux / ul * e, p.y - uy / ul * e, p.z + (a.z - p.z) * e / ul) or nil
            if i == 1 then
                tail = before
            elseif before then
                put(before, i)
            end
            c.into = #out + ((i == 1 or not before) and 1 or 0)
            put(p, i)
            c.at = #out
            if e < vl * 0.45 then put(vec3(p.x + vx / vl * e, p.y + vy / vl * e, p.z + (b.z - p.z) * e / vl), i) end
            c.out = #out
            at[#at + 1] = c
        end
    end
    if tail then
        put(tail, 1)
        at[1].into = #out
    end
    return out, src, at
end

local function planeFit(pts)
    local n = #pts
    if n < 3 then return nil end
    local lo, hi     = math.huge, -math.huge
    local mx, my, mz = 0.0, 0.0, 0.0
    for _, p in ipairs(pts) do
        mx, my, mz = mx + p.x / n, my + p.y / n, mz + p.z / n
        lo, hi     = math.min(lo, p.z), math.max(hi, p.z)
    end
    if hi - lo < tiltLeast then return nil end
    local sxx, sxy, syy, sxz, syz = 0.0, 0.0, 0.0, 0.0, 0.0
    for _, p in ipairs(pts) do
        local x, y, z = p.x - mx, p.y - my, p.z - mz
        sxx, sxy, syy = sxx + x * x, sxy + x * y, syy + y * y
        sxz, syz      = sxz + x * z, syz + y * z
    end
    local det = sxx * syy - sxy * sxy
    if math.abs(det) < 1e-9 then return nil end
    local a = (sxz * syy - syz * sxy) / det
    local b = (syz * sxx - sxz * sxy) / det
    return function(q) return mz + a * (q.x - mx) + b * (q.y - my) end
end

local function polyDist(poly, p)
    local best, j = math.huge, #poly
    for i = 1, #poly do
        local a, b   = poly[j], poly[i]
        local dx, dy = b.x - a.x, b.y - a.y
        local l2     = dx * dx + dy * dy
        local t      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) or 0.0
        local ex, ey = a.x + dx * t - p.x, a.y + dy * t - p.y
        best         = math.min(best, math.sqrt(ex * ex + ey * ey))
        j            = i
    end
    return best
end

local function turn(x, y, a)
    local c, s = math.cos(a), math.sin(a)
    return x * c - y * s, x * s + y * c
end

local function inRing(ring, x, y)
    local hit, j = false, #ring
    for i = 1, #ring do
        local a, b = ring[i], ring[j]
        if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then hit = not hit end
        j = i
    end
    return hit
end

local function ringDist(ring, x, y)
    local best = math.huge
    for i = 1, #ring do
        local a, b   = ring[i], ring[i % #ring + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local l2     = dx * dx + dy * dy
        local u      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((x - a[1]) * dx + (y - a[2]) * dy) / l2)) or 0.0
        best         = math.min(best, math.sqrt((a[1] + dx * u - x) ^ 2 + (a[2] + dy * u - y) ^ 2))
    end
    return best
end

local function crosses(a, b, c, d)
    local d1, d2 = side(a, b, c), side(a, b, d)
    local d3, d4 = side(c, d, a), side(c, d, b)
    return ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0))
end

local function ringsMeet(p, q)
    for _, v in ipairs(p) do
        if inRing(q, v[1], v[2]) then return true end
    end
    for _, v in ipairs(q) do
        if inRing(p, v[1], v[2]) then return true end
    end
    for i = 1, #p do
        for j = 1, #q do
            if crosses(p[i], p[i % #p + 1], q[j], q[j % #q + 1]) then return true end
        end
    end
    return false
end

local function ringGap(p, q)
    if ringsMeet(p, q) then return 0.0 end
    local best = math.huge
    for _, v in ipairs(p) do best = math.min(best, ringDist(q, v[1], v[2])) end
    for _, v in ipairs(q) do best = math.min(best, ringDist(p, v[1], v[2])) end
    return best
end

local function lead(path)
    local p = tostring(path)
    return (p:sub(1, 1) == "/") and p or ("/" .. p)
end

local journal = {of = {}, gone = {}, late = {}}

local function journalOf()
    local lv = levelDir()
    if not lv then return nil end
    local base = lead(lv .. "art/shapes/mage/")
    local j    = journal.of[base]
    if not j then
        j = {base = base, dir = base .. "session/", files = {}, drop = {}}
        for _, f in ipairs(FS:findFiles(j.dir, "*.mark", 0, true, false) or {}) do
            local d = readJson(lead(f))
            if d and type(d.file) == "string" then j.files[d.file:lower()] = {rel = d.file, had = d.had == true} end
        end
        journal.of[base] = j
    end
    return j
end

local function relOf(path)
    local j = journalOf()
    if not j then return nil end
    local p = lead(path)
    if p:sub(1, #j.base):lower() ~= j.base:lower() then return nil end
    local rel = p:sub(#j.base + 1)
    local key = rel:lower()
    if key:find("^session/") then return nil end
    return j, rel, key
end

local function sideOf(j, rel, ext)
    return j.dir .. rel:gsub("/", "~") .. ext
end

function M.keep(path)
    local j, rel, key = relOf(path)
    if not j then return end
    local p = j.base .. rel
    if j.drop[key] then
        journal.gone[(j.base .. j.drop[key]):lower()] = nil
        j.drop[key]                                   = nil
    end
    journal.late[p:lower()] = nil
    if j.files[key] then return end
    local old = FS:fileExists(p)
    if old then
        FS:removeFile(sideOf(j, rel, ".bak"))
        FS:copyFile(p, sideOf(j, rel, ".bak"))
        old = FS:fileExists(sideOf(j, rel, ".bak"))
    end
    j.files[key] = {rel = rel, had = old}
    jsonWriteFile(sideOf(j, rel, ".mark"), {file = rel, had = old}, false)
end

function M.doom(path)
    local j, rel, key = relOf(path)
    if not j or (j.files[key] and not j.files[key].had) then return false end
    j.drop[key] = rel
    journal.gone[(j.base .. rel):lower()] = true
    return true
end

function M.exists(path)
    return FS:fileExists(path) and not journal.gone[lead(path):lower()]
end

function M.files(dir, pattern, depth)
    local list = FS:findFiles(dir, pattern, depth, true, false) or {}
    if not next(journal.gone) then return list end
    local out = {}
    for _, f in ipairs(list) do
        if not journal.gone[lead(f):lower()] then out[#out + 1] = f end
    end
    return out
end

function M.revive(path)
    if journal.gone[lead(path):lower()] then M.keep(path) end
end

function M.late(path)
    return journal.late[lead(path):lower()] == true
end

function M.commit()
    local j = journalOf()
    if not j then return end
    for _, rel in pairs(j.drop) do
        FS:removeFile(j.base .. rel)
        journal.gone[(j.base .. rel):lower()] = nil
    end
    for _, e in pairs(j.files) do
        if e.had then FS:removeFile(sideOf(j, e.rel, ".bak")) end
        FS:removeFile(sideOf(j, e.rel, ".mark"))
    end
    j.files, j.drop = {}, {}
end

function M.rollback()
    M.fileRev  = M.fileRev + 1
    M.matNames = {}
    local lv   = levelDir()
    local was  = lv and journal.of[lead(lv .. "art/shapes/mage/")]
    if was then
        for _, rel in pairs(was.drop) do journal.gone[(was.base .. rel):lower()] = nil end
        journal.of[was.base] = nil
    end
    local j = journalOf()
    if not j then return 0 end
    local n = 0
    for _, e in pairs(j.files) do
        local p   = j.base .. e.rel
        local bak = sideOf(j, e.rel, ".bak")
        if e.had then
            if FS:fileExists(bak) then
                if not FS:fileExists(p) then journal.late[p:lower()] = true end
                FS:removeFile(p)
                copyFile(bak, p)
                FS:removeFile(bak)
                n = n + 1
            end
        elseif FS:fileExists(p) then
            dropCache(p)
            FS:removeFile(p)
            n = n + 1
        end
        FS:removeFile(sideOf(j, e.rel, ".mark"))
    end
    j.files = {}
    return n
end

local function flat(v)
    return vec3(v.x, v.y, 0)
end

local function smooth(t)
    t = math.max(0.0, math.min(1.0, t))
    return t * t * (3.0 - 2.0 * t)
end

local function nz(v)
    return (v:length() > 1e-12) and v:normalized() or v
end

local function lineLen(line)
    local len = 0.0
    for k = 1, #line - 1 do len = len + (line[k + 1] - line[k]):length() end
    return len
end

local function segNear(a, b, p)
    local a0, p0 = flat(a), flat(p)
    local d      = flat(b) - a0
    local l2     = d:dot(d)
    local t      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, (p0 - a0):dot(d) / l2)) or 0.0
    local q      = a0 + d * t
    return (q - p0):length(), t, q
end

local function horiz(v)
    local o = flat(v)
    if o:length() < 1e-9 then return o end
    return o:normalized()
end

local function pack(...)
    return select('#', ...), {...}
end

local function md5Prefix32(str)
    local h = md5(str)
    local v = 0
    for i = 1, 8 do
        v = v * 16 + tonumber(h:sub(i, i), 16)
    end
    return v
end

local function objField(obj, name)
    local v = obj:getField(name, 0)
    if v ~= nil and v ~= "" then return tostring(v) end
    return nil
end

local function objDyn(obj, name)
    for _, f in ipairs({name, legacyField(name)}) do
        local v = obj:getDynDataFieldbyName(f, 0)
        if v ~= nil and v ~= "" then return v end
    end
    return nil
end

local function pidOf(obj)
    local pid = objField(obj, "persistentId")
    if not pid then
        local v = obj:getOrCreatePersistentID()
        if v and v ~= "" then pid = tostring(v) end
    end
    return pid
end

local function sideAt(nodes, i)
    local a, b   = nodes[math.max(1, i - 1)], nodes[math.min(#nodes, i + 1)]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l      = math.sqrt(dx * dx + dy * dy)
    if l < 1e-9 then return 0.0, 0.0 end
    return dy / l, -dx / l
end

local function keyRoad(key, joints)
    return key and key:match(joints and "^(.+)|[lrx]|%d+$" or "^(.+)|[lr]|%d+$") or nil
end

local function groundBelow(p)
    local d = castRayStatic(p, vec3(0, 0, -1), 2000)
    if d < 2000 then return p.z - d end
    return p.z - 2.0
end

-- =============================================================================
-- WORLD CHANGES
-- =============================================================================

local world = 0

local function changed()
    world = world + 1
end

local function worldNow()
    return world
end

-- =============================================================================
-- GRID
-- =============================================================================

local function newGrid(size)
    return {cells = {}, size = size}
end

local function gridAdd(g, item, lx, ly, hx, hy)
    local s = g.size
    for ix = math.floor(lx / s), math.floor(hx / s) do
        for iy = math.floor(ly / s), math.floor(hy / s) do
            local k = ix .. ":" .. iy
            local l = g.cells[k] or {}
            g.cells[k] = l
            l[#l + 1]  = item
        end
    end
end

local function gridNear(g, lx, ly, hx, hy)
    local s         = g.size
    local out, seen = {}, {}
    for ix = math.floor(lx / s), math.floor(hx / s) do
        for iy = math.floor(ly / s), math.floor(hy / s) do
            for _, it in ipairs(g.cells[ix .. ":" .. iy] or {}) do
                if not seen[it] then
                    seen[it]      = true
                    out[#out + 1] = it
                end
            end
        end
    end
    return out
end

local function gridRay(g, pos, dir, far)
    local s, out, seen = g.size, {}, {}
    local function take(ix, iy)
        for _, it in ipairs(g.cells[ix .. ":" .. iy] or {}) do
            if not seen[it] then
                seen[it]      = true
                out[#out + 1] = it
            end
        end
    end
    if not g.lo then
        local lo, hi = {math.huge, math.huge}, {-math.huge, -math.huge}
        for k in pairs(g.cells) do
            local ix, iy = k:match("^(%-?%d+):(%-?%d+)$")
            ix, iy       = tonumber(ix), tonumber(iy)
            lo[1], lo[2] = math.min(lo[1], ix), math.min(lo[2], iy)
            hi[1], hi[2] = math.max(hi[1], ix), math.max(hi[2], iy)
        end
        g.lo, g.hi = lo, hi
    end
    if g.lo[1] > g.hi[1] then return out end
    local cx, cy = (g.lo[1] + g.hi[1] + 1) * s / 2.0, (g.lo[2] + g.hi[2] + 1) * s / 2.0
    local reach  = math.sqrt((pos.x - cx) ^ 2 + (pos.y - cy) ^ 2) + math.sqrt(((g.hi[1] - g.lo[1] + 1) * s) ^ 2 + ((g.hi[2] - g.lo[2] + 1) * s) ^ 2)
    local len    = math.min(far or math.huge, reach)
    local dx, dy = dir.x * len, dir.y * len
    local ix, iy = math.floor(pos.x / s), math.floor(pos.y / s)
    local jx, jy = math.floor((pos.x + dx) / s), math.floor((pos.y + dy) / s)
    local sx, sy = (dx > 0) and 1 or -1, (dy > 0) and 1 or -1
    local ax, ay = math.abs(dx), math.abs(dy)
    local tx     = (ax > 1e-12) and (((sx > 0) and ((ix + 1) * s - pos.x) or (pos.x - ix * s)) / ax) or math.huge
    local ty     = (ay > 1e-12) and (((sy > 0) and ((iy + 1) * s - pos.y) or (pos.y - iy * s)) / ay) or math.huge
    local ux, uy = (ax > 1e-12) and s / ax or math.huge, (ay > 1e-12) and s / ay or math.huge
    take(ix, iy)
    for _ = 1, math.abs(jx - ix) + math.abs(jy - iy) do
        if tx < ty then ix, tx = ix + sx, tx + ux else iy, ty = iy + sy, ty + uy end
        take(ix, iy)
    end
    return out
end

-- =============================================================================
-- STYLE TAGS
-- =============================================================================

local styleTags = {R = "residential", C = "commercial", G = "generic", I = "industrial"}

local function styleTag(name)
    local base = tostring(name):match("([^/]+)$") or ""
    local lead = base:match("^(%u)_%u")
    return lead and styleTags[lead] or nil
end

-- =============================================================================
-- JOBS
-- =============================================================================

local jobs = setmetatable({}, {__mode = "k"})

local function jobStart(fn, ...)
    local args = {n = select("#", ...), ...}
    local job  = {k = 0, n = 0, stop = 0.0}
    job.co     = coroutine.create(function() return xpcall(fn, debug.traceback, unpack(args, 1, args.n)) end)
    jobs[job.co] = job
    return job
end

local function jobPause(k, n)
    local job = jobs[coroutine.running()]
    if not job then return end
    job.k, job.n = k or job.k, n or job.n
    if os.clock() >= job.stop then coroutine.yield() end
end

local function jobStep(job, budget)
    job.stop = os.clock() + budget
    local r  = {coroutine.resume(job.co)}
    if coroutine.status(job.co) ~= "dead" then return false end
    if not r[1] then return true, false, r[2] end
    return true, unpack(r, 2, table.maxn(r))
end

-- =============================================================================
-- BACKGROUND WORK
-- =============================================================================

local bg = {list = {}, active = nil, order = {exact = 1, ground = 2}, hold = 0}

local function bgDrop(tag)
    if bg.active and bg.active.tag == tag then bg.active = nil end
    for i = #bg.list, 1, -1 do
        if bg.list[i].tag == tag then table.remove(bg.list, i) end
    end
end

local function bgAdd(tag, fn)
    bgDrop(tag)
    bg.list[#bg.list + 1] = {tag = tag, fn = fn, again = 0}
    table.sort(bg.list, function(a, b) return (bg.order[a.tag] or 9) < (bg.order[b.tag] or 9) end)
end

local function bgBusy(tag)
    if bg.active and (tag == nil or bg.active.tag == tag) then return true end
    for _, j in ipairs(bg.list) do
        if tag == nil or j.tag == tag then return true end
    end
    return false
end

local function bgPause()
    local a = bg.active
    if a and a.co and bg.hold == 0 and coroutine.running() == a.co and os.clock() >= a.stop then coroutine.yield() end
end

local function bgHold(on)
    bg.hold = math.max(0, bg.hold + (on and 1 or -1))
end

local function bgStep(budget)
    budget  = budget or M.bgBudget
    local a = bg.active
    if not a then
        a = table.remove(bg.list, 1)
        if not a then return false end
        bg.active = a
    end
    if not a.co then
        local fn = a.fn
        a.co     = coroutine.create(function() return xpcall(fn, debug.traceback) end)
        bg.hold  = 0
    end
    a.stop   = os.clock() + ((a.again >= 12) and math.huge or budget)
    local co = a.co
    local r  = {coroutine.resume(co)}
    if bg.active ~= a or a.co ~= co then return true end
    if coroutine.status(co) ~= "dead" then return true end
    bg.active = nil
    if not r[1] or r[2] == false then log('E', 'mage', "background work " .. tostring(a.tag) .. " failed: " .. tostring(r[1] and r[3] or r[2])) end
    return bgBusy()
end

local function bgIn(tag)
    local a = bg.active
    return a ~= nil and a.co ~= nil and coroutine.running() == a.co and (tag == nil or a.tag == tag)
end

local function bgRestart(tag)
    local a = bg.active
    if not (a and a.co and a.tag == tag) or coroutine.running() == a.co then return end
    a.co    = nil
    a.again = a.again + 1
end

local function bgFinish(tag)
    local guard = 0
    while bgBusy(tag) and guard < 100000 do
        bgStep(math.huge)
        guard = guard + 1
    end
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.bgBudget    = 0.008
M.bgAdd       = bgAdd
M.bgDrop      = bgDrop
M.bgBusy      = bgBusy
M.bgPause     = bgPause
M.bgHold      = bgHold
M.bgStep      = bgStep
M.bgIn        = bgIn
M.bgRestart   = bgRestart
M.bgFinish    = bgFinish
M.isRtlText   = isRtlText
M.slug        = slug
M.styleTag    = styleTag
M.lookup      = lookup
M.tr          = tr
M.levelDir    = levelDir
M.readJson    = readJson
M.matDef      = matDef
M.matAt       = matAt
M.readStyles  = readStyles
M.cleanStyles = cleanStyles
M.cell        = cell
M.frames      = frames
M.writeJson   = writeJson
M.fieldName   = fieldName
M.legacyField = legacyField
M.stylePathIn = stylePathIn
M.side        = side
M.uvMix       = uvMix
M.secondUv    = secondUv
M.rootOf      = rootOf

M.fieldPrefix    = fieldPrefix
M.storeMaterials = storeMaterials
M.matKept        = matKept
M.editMaterials  = editMaterials
M.holdMaterials  = holdMaterials
M.heldMaterials    = function() return matHold end
M.images           = images
M.tryMaterials     = function(on) matTrial = on == true end
M.loadMaterials    = loadMaterials
M.loadedHere       = function(name) return loadedHere[name] == true end
M.styleFile        = styleFile
M.legacyStyleFile  = legacyStyleFile
M.md5              = md5
M.md5Prefix32      = md5Prefix32
M.removeFile       = removeFile
M.copyFile         = copyFile
M.newCopies        = newCopies
M.relocate         = relocate
M.setGhosts        = setGhosts
M.roads            = roads
M.setDynWithUndo   = setDynWithUndo
M.setFieldWithUndo = setFieldWithUndo
M.transaction      = transaction
M.calm             = calm
M.drain            = drain
M.wrote            = wrote
M.dynSet           = dynSet
M.writes           = writesNow
M.roundTo          = roundTo
M.fileNum          = fileNum
M.sigNum           = num
M.sigSkip          = sigSkip
M.sigText          = sigText
M.encode           = encode
M.inPoly           = inPoly
M.planeFit         = planeFit
M.polyDist         = polyDist
M.ringPath         = ringPath
M.ringTrim         = ringTrim
M.ringLine         = ringLine
M.softPoints       = softPoints
M.ringWalls        = ringWalls
M.wallName         = wallName
M.wallIds          = wallIds
M.freshWall        = freshWall
M.ringArea         = ringArea
M.bayPoints        = bayPoints
M.ringInset        = ringInset
M.ringShort        = ringShort
M.wallHalf         = 0.25
M.ringSquare       = ringSquare
M.turn             = turn
M.inRing           = inRing
M.ringDist         = ringDist
M.ringsMeet        = ringsMeet
M.ringGap          = ringGap
M.lead             = lead
M.flat             = flat
M.smooth           = smooth
M.nz               = nz
M.lineLen          = lineLen
M.text             = text
M.segNear          = segNear
M.horiz            = horiz
M.pack             = pack
M.deleteWithUndo   = deleteWithUndo
M.collide          = collide
M.collideFrame     = collideFrame
M.objField         = objField
M.objDyn           = objDyn
M.gridRay          = gridRay
M.histKey          = histKey
M.pidOf            = pidOf
M.groundBelow      = groundBelow
M.keyRoad          = keyRoad
M.sideAt           = sideAt
M.newGrid          = newGrid
M.changed          = changed
M.world            = worldNow
M.gridAdd          = gridAdd
M.gridNear         = gridNear
M.jobStart         = jobStart
M.jobPause         = jobPause
M.jobStep          = jobStep

return M
