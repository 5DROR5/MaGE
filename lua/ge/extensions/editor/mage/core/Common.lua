-- =============================================================================
-- MaGE - shared helpers
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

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

local function transKey(s)
    return "mage.ui." .. slug(s, ""):sub(1, 60)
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
    data.materials    = cleanMap(data.materials, function(m)
        m.scale, m.atlas = pair(m.scale), text(m.atlas)
        return m
    end)
    data.atlases      = cleanMap(data.atlases, cleanAtlas)
    data.presets      = cleanMap(data.presets, function(kind) return cleanMap(kind, function(v) return v end) end)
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

local function readStyles(path)
    return cleanStyles(readJson(path))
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
                F = bor(band(B, C), band(bnot(B), D)); g = i
            elseif i < 32 then
                F = bor(band(D, B), band(bnot(D), C)); g = (5 * i + 1) % 16
            elseif i < 48 then
                F = bxor(B, bxor(C, D));               g = (3 * i + 5) % 16
            else
                F = bxor(C, bor(B, bnot(D)));          g = (7 * i) % 16
            end
            F = tobit(F + A + md5K[i + 1] + M[g])
            A = D; D = C; C = B
            B = tobit(B + rol(F, md5S[i + 1]))
        end
        a0 = tobit(a0 + A); b0 = tobit(b0 + B)
        c0 = tobit(c0 + C); d0 = tobit(d0 + D)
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
    if not FS:fileExists(path) then return false end
    return FS:removeFile(path) == 0
end

local images = {png = true, dds = true, jpg = true, jpeg = true, tga = true}

local function copyFile(from, to)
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
    return jsonWriteFile(path, data, true) ~= false
end

local matHold = nil

local function heldOf(file)
    matHold[file] = matHold[file] or {list = {}, seen = {}, edits = {}}
    return matHold[file]
end

local function storeMaterials(file, list)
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

local function loadMaterials(list)
    local out, any = {}, false
    for _, e in ipairs(list) do
        if not scenetree.findObject(e.name) then out[e.name], any = e.def, true end
    end
    if not any then return true end
    if not writeJson(sessionMats, out) then return false end
    loadJsonMaterialsFile(sessionMats)
    for k in pairs(out) do loadedHere[k] = true end
    return true
end

local objectHistory = nil

local function history()
    objectHistory = objectHistory or require("editor/api/objectHistoryActions")()
    return objectHistory
end

local function setDynWithUndo(ids, field, value)
    history().changeObjectDynFieldWithUndo(ids, field, value, 0)
end

local function setFieldWithUndo(ids, field, value)
    history().changeObjectFieldWithUndo(ids, field, value)
end

local function collide()
    Engine.setNeedCollisionRebuild(true)
end

local redoLen, redoTop = 0, nil

local function collideFrame()
    local h   = editor.history
    local n   = #h.redoStack
    local top = h.undoStack[#h.undoStack]
    if n > redoLen or (n < redoLen and top == redoTop) then collide() end
    redoLen, redoTop = n, h.redoStack[n]
end

local function deleteWithUndo(id)
    history().deleteObjectWithUndo(id)
    collide()
end

local function transaction(name, fn)
    editor.history:beginTransaction(name)
    local ok, err = pcall(fn)
    editor.history:endTransaction()
    if not ok then error(err, 0) end
end

local function roundTo(v, n)
    return round(v * n) / n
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

local function flat(v)
    return vec3(v.x, v.y, 0)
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

local function groundBelow(p)
    local d = castRayStatic(p, vec3(0, 0, -1), 2000)
    if type(d) == "number" and d < 2000 then return p.z - d end
    return p.z - 2.0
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
-- PUBLIC API
-- =============================================================================

M.isRtlText   = isRtlText
M.slug        = slug
M.styleTag    = styleTag
M.lookup      = lookup
M.tr          = tr
M.levelDir    = levelDir
M.readJson    = readJson
M.matDef      = matDef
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

M.fieldPrefix      = fieldPrefix
M.storeMaterials   = storeMaterials
M.editMaterials    = editMaterials
M.holdMaterials    = holdMaterials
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
M.setDynWithUndo   = setDynWithUndo
M.setFieldWithUndo = setFieldWithUndo
M.transaction      = transaction
M.roundTo          = roundTo
M.inPoly           = inPoly
M.polyDist         = polyDist
M.turn             = turn
M.inRing           = inRing
M.ringDist         = ringDist
M.ringsMeet        = ringsMeet
M.ringGap          = ringGap
M.lead             = lead
M.flat             = flat
M.horiz            = horiz
M.pack             = pack
M.deleteWithUndo   = deleteWithUndo
M.collide          = collide
M.collideFrame     = collideFrame
M.objField         = objField
M.objDyn           = objDyn
M.pidOf            = pidOf
M.groundBelow      = groundBelow
M.newGrid          = newGrid
M.gridAdd          = gridAdd
M.gridNear         = gridNear

return M
