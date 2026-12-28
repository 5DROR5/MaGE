-- =============================================================================
-- MaGE - Building Architect modules
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M      = {}
local logTag = 'mage'

local Collada  = require("editor/mage/core/Collada")
local Common   = require("editor/mage/core/Common")
local AtlasWin = require("editor/mage/core/AtlasWin")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local root    = "/art/shapes/common/building_architect_modules/"
local modular = "/assets/meshes/architecture/modular/"
local own     = "/lua/ge/extensions/editor/mage/models/"
local defWin  = root .. "windows/R_HS_A_WN_01_120x130.dae"
local defDoor = root .. "doors/R_HS_A_DR_01_100x210.dae"

local kinds = {
    windows = "windows",
    doors   = "doors",
    balcony = "balcony",
    stairs  = "stairs",
    pillar  = "pillar",
}

local moved = {
    balcony = "decorative_elements/balconies",
    stairs  = "architectural_elements/stairs_platforms",
    pillar  = "architectural_elements/columns_pillars",
}

local defaults = {
    windows   = defWin,
    doors     = defDoor,
    balcony   = root .. "balcony/R_B_BA_01_200x110.dae",
    stairs    = root .. "stairs/R_HS_A_ST_01_130X60.dae",
    pillar    = root .. "pillar/C_HO_G_PL_01_100x400.dae",
    ac        = own .. "ac_unit.dae",
    dish      = own .. "sat_dish.dae",
    awning    = own .. "awning.dae",
    flowers   = own .. "flower_box.dae",
    pots      = own .. "plant_pot.dae",
    roofac    = own .. "roof_ac.dae",
    roofdish  = own .. "roof_dish.dae",
    roofsolar = own .. "roof_solar.dae",
    corbel    = own .. "corbel.dae",
    pipe      = own .. "pipe_part.dae",
}

local extras = {
    windows = {
        own .. "window_ac_90x159.dae",
        own .. "mage_win_shut_open_129x181.dae",
        own .. "mage_win_shut_ajar_129x179.dae",
        own .. "mage_win_shut_plain_110x160.dae",
        own .. "mage_win_shut_small_69x125.dae",
        own .. "mage_win_shut_tall_119x220.dae",
    },
    ac = {own .. "ac_unit.dae", own .. "ac_box.dae"},
}

local pipeParts = {base = own .. "pipe_base.dae", head = own .. "pipe_head.dae"}

local mainMats    = "/art/main.materials.json"
local clutterMats = "/art/shapes/garage_and_dealership/Clutter/main.materials.json"

local tintSrc = {
    italy_bld_fabric        = mainMats,
    italy_guardrails        = "/art/shapes/objects/main.materials.json",
    generibush_leaves       = "/levels/italy/art/shapes/trees/trees_italy/main.materials.json",
    italy_bld_concrete      = mainMats,
    italy_bld_trim_concrete = mainMats,
    italy_terrain_dirt      = mainMats,
    italy_bld_details_metal = mainMats,
    italy_bld_metal         = clutterMats,
    italy_bld_trim_metal    = clutterMats,
}

local levelMats = {
    eca_bld_house_decoration = "/levels/east_coast_usa/art/shapes/buildings/main.materials.json",
    eca_doors_windows        = "/levels/east_coast_usa/art/shapes/buildings/main.materials.json",
    generibush_leaves        = "/levels/italy/art/shapes/trees/trees_italy/main.materials.json",
}

local tileEnd    = 0.25
local awningOver = 0.15
local hallMin    = 1.2
local hallGap    = 0.15
local openShare  = 0.5
local darkMat    = "mage_dark_entry"
local glassTex   = "/assets/materials/tileable/glass/"
local holePad    = 0.06
local packRoot   = "/art/shapes/mage/packs/"
local libFile    = "/settings/mage/objects.json"
local objDir     = "/art/shapes/mage/objects/"
local riseMin    = 0.03
local pointy     = 1.1
local edgeBand   = 0.005
local partsFile  = "/settings/mage/atlas_parts.json"
local partsDir   = "/art/shapes/mage/packs/mine/"
local sizeMin    = 0.1
local sizeMax    = 20.0
local frameMax   = 0.3
local upMax      = 0.95
local partsMax   = 32
local holeKinds  = {windows = true, doors = true}
local hands      = {left = true, right = true, both = true}
local turns      = {[0] = true, [90] = true, [180] = true, [270] = true}
local shapes     = {rect = true, round = true, pointed = true}
local anchorsAt  = {windows = {over = true, under = true, beside = true}, doors = {over = true, beside = true, front = true}, wall = {on = true}, corner = {on = true}, top = {on = true}, edge = {on = true}}
local packKinds  = {window = "windows", door = "doors", ac = "ac", dish = "dish", awning = "awning", flowers = "flowers", pots = "pots", roofac = "roofac", roofdish = "roofdish", roofsolar = "roofsolar", corbel = "corbel",
                    balcony = "balcony", stairs = "stairs", pillar = "pillar", pipe = "pipe", custom = "custom"}

-- =============================================================================
-- STATE
-- =============================================================================

local models   = {}
local lists    = {}
local files    = {}
local trees    = {}
local resolved = {}
local doors    = {}
local packed   = nil

-- =============================================================================
-- MODELS
-- =============================================================================

local function tree(dir)
    if trees[dir] then return trees[dir] end
    local out = {}
    for _, f in ipairs(FS:findFiles(dir, "*.dae", -1, true, false) or {}) do
        local p    = Common.lead(f)
        local name = p:match("([^/]+)$"):lower()
        out[name]  = out[name] or p
    end
    trees[dir] = out
    return out
end

local function num(v)
    return type(v) == "number" and v == v and v or nil
end

local function tagList(...)
    local out, seen = {}, {}
    local all       = {...}
    for i = 1, select("#", ...) do
        local t = all[i]
        for _, v in ipairs(type(t) == "table" and t or {}) do
            if type(v) == "string" and v:match("^[%w _%-%.']+$") and #v <= 40 and not seen[v] and #out < 8 then
                seen[v]       = true
                out[#out + 1] = v
            end
        end
    end
    return out
end

local function customKey(label)
    local k = "u_" .. tostring(label):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    return (k ~= "u_") and k or nil
end

local function packItem(e, dir, tags)
    local kind = type(e) == "table" and packKinds[e.type]
    local name = nil
    if kind and type(e.file) == "string" and not e.file:find("..", 1, true) then
        name = dir and e.file:match("^[%w_%-%.]+%.dae$") or e.file:match("^/[%w_%-%./]+%.[dD][aA][eE]$")
    end
    local w, h = nil, nil
    if name and type(e.size) == "table" then w, h = num(e.size[1]), num(e.size[2]) end
    local sh = e.shape
    if sh == nil then sh = "rect" end
    if not (w and h and shapes[sh]) then return nil end
    local rise = sh ~= "rect" and num(e.rise) or nil
    if sh ~= "rect" and not rise then return nil end
    local hole = nil
    if type(e.hole) == "table" and num(e.hole.w) and num(e.hole.h) and num(e.hole.z) then
        hole = {w = e.hole.w, h = e.hole.h, z = e.hole.z, x = num(e.hole.x) or 0.0}
    end
    local label = type(e.name) == "string" and e.name ~= "" and e.name or nil
    local it    = {kind = kind, shape = sh, rise = rise, hole = holeKinds[kind] and hole or nil, w = w, h = h, name = label, dy = num(e.dy), dx = num(e.dx), dz = num(e.dz),
                   turn = turns[num(e.turn) or 0] and (num(e.turn) or 0) or 0, tags = tagList(tags, e.tags), noPool = e.pool == false or nil}
    if kind == "custom" then
        local at = type(e.anchor) == "string" and anchorsAt[e.anchor]
        if not (label and at and at[e.at]) then return nil end
        it.anchor, it.at = e.anchor, e.at
        it.hand          = hands[e.hand] and e.hand or "right"
        it.gap           = math.max(0.0, math.min(5.0, num(e.gap) or 0.1))
        it.icon          = type(e.icon) == "string" and e.icon:match("^[%w_%.]+$") and e.icon or nil
        it.key           = customKey(label)
        if not it.key then return nil end
    end
    return (dir or "") .. name, it
end

local function addPacked(path, it)
    if it.kind == "custom" then
        if packed.customs[it.key] then return end
        local l = packed.customList
        it.path = path
        packed.customs[it.key] = it
        l[#l + 1] = it
    end
    packed.items[path:lower()] = it
    local l                    = packed.byKind[it.kind] or {}
    packed.byKind[it.kind]     = l
    l[#l + 1]                  = path
end

local function cm(v)
    return round(v * 100.0)
end

local function rect4(t)
    if type(t) ~= "table" then return nil end
    local x, y, w, h = num(t[1]), num(t[2]), num(t[3]), num(t[4])
    if not (x and y and w and h) or w <= 0 or h <= 0 or x < 0 or y < 0 or x + w > 1.0001 or y + h > 1.0001 then return nil end
    return {x, y, w, h}
end

local function safe(s)
    return type(s) == "string" and s:match("^[%w_%-%.]+$") and s or nil
end

local function within(v, lo, hi)
    v = num(v)
    return v and v >= lo and v <= hi and v or nil
end

local function color3(t)
    if type(t) ~= "table" then return nil end
    local r, g, b = within(t[1], 0, 1), within(t[2], 0, 1), within(t[3], 0, 1)
    return r and g and b and {r, g, b} or nil
end

local function hexOf(c)
    if not c then return "0" end
    return string.format("%02x%02x%02x", round(c[1] * 255), round(c[2] * 255), round(c[3] * 255))
end

local function hexColor(h)
    if type(h) ~= "string" then return nil end
    local r, g, b = h:lower():match("^(%x%x)(%x%x)(%x%x)$")
    if not r then return nil end
    return {tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255}
end

local function band(t)
    if type(t) ~= "table" then return nil end
    local a, b = within(t[1], 0, 1), within(t[2], 0, 1)
    return a and b and b - a > 1e-4 and {a, b} or nil
end

local function inRect(p, r)
    return p and p[1] >= r[1] - 1e-4 and p[2] >= r[2] - 1e-4 and p[1] + p[3] <= r[1] + r[3] + 1e-4 and p[2] + p[4] <= r[2] + r[4] + 1e-4 and p or nil
end

local function partsOf(t, r)
    if type(t) ~= "table" then return nil end
    local out = {}
    for _, q in ipairs(t) do
        local p = inRect(rect4(q), r)
        if p and #out < partsMax then out[#out + 1] = p end
    end
    return #out > 0 and out or nil
end

local function atlasPath(dir, id, f, w, h, c, form, up)
    local tail = ""
    if form and form ~= "ring" and f and f ~= "0" then f = f .. "-" .. form end
    if c and (c.win or c.frame) then tail = "." .. hexOf(c.win) .. "." .. hexOf(c.frame) .. ".0" end
    if up and cm(up) > 0 then tail = tail .. ".u" .. cm(up) end
    return string.format("%s%s.%s.0%s_%dx%d.dae", dir, id, f or "0", tail, cm(w), cm(h))
end

local function atlasEntry(def, f, w, h, c, form, up)
    local fr   = f and packed.frames[f] or nil
    local rise = def.riseShare and def.riseShare * h or nil
    c          = c or {}
    local hole = def.open and AtlasWin.holeOf(def.rect, def.open, def.mirror, w, h) or {w = w, h = h, z = 0.0, x = 0.0}
    return {kind = def.kind, shape = def.shape, rise = rise, w = w, h = h, hole = hole, name = def.name, turn = 0,
            atlas = {def = def, frame = fr, w = w, h = h, rise = rise, colors = c, form = fr and form or nil, up = up,
                     tint = c.win or def.tint, frameTint = c.frame or (fr and fr.tint)}}
end

local function atlasPack(d, dir, mine)
    if not d then return end
    local packTags = type(d.tags) == "table" and d.tags or nil
    for name, src in pairs(type(d.materials) == "table" and d.materials or {}) do
        if safe(name) and type(src) == "string" and src:match("^/[%w_%-%./]+%.json$") and not src:find("..", 1, true) then
            packed.matSrc[name] = packed.matSrc[name] or src
        end
    end
    for _, e in ipairs(type(d.frames) == "table" and d.frames or {}) do
        local key = type(e) == "table" and type(e.key) == "string" and e.key:match("^%w+$") and e.key:lower()
        if key and key ~= "0" and safe(e.material) and not packed.frames[key] then
            local b = type(e.bands) == "table" and e.bands or {}
            local f = {key = key, label = type(e.label) == "string" and e.label or key, mat = e.material, tags = tagList(packTags, e.tags), width = within(e.width, 0.005, frameMax) or 0.08,
                       depth = within(e.depth, 0.005, frameMax) or 0.05, scale = within(e.scale, 0.05, 10.0) or 1.0, tint = color3(e.tint)}
            local fb = band(b.front)
            if fb then
                f.bands = {front = fb, out = band(b.out) or fb, inside = band(b.inside) or band(b["in"]) or band(b.out) or fb}
                f.rep   = within(e["repeat"], 0.05, 10.0) or f.scale
            end
            packed.frames[key]                      = f
            packed.frameList[#packed.frameList + 1] = f
        end
    end
    for _, e in ipairs(type(d.atlasItems) == "table" and d.atlasItems or {}) do
        local kind = type(e) == "table" and holeKinds[packKinds[e.type] or ""] and packKinds[e.type]
        local id   = kind and type(e.id) == "string" and e.id:match("^[%w_%-]+$")
        local r    = id and rect4(e.textureCoords)
        local key  = r and (dir .. id):lower()
        if key and safe(e.material) and not packed.atlasDefs[key] then
            local arched = e.shape == "round" or e.shape == "pointed"
            local def    = {id = id, dir = dir, kind = kind, mat = e.material, rect = r, mine = mine or nil, shape = arched and e.shape or "rect",
                            riseShare = arched and within(e.riseShare, 0.01, 0.9) or nil, name = type(e.name) == "string" and e.name ~= "" and e.name or id,
                            img = type(e.image) == "string" and e.image:match("^/[%w_%-%./]+$") or nil, tint = color3(e.tint), tints = {},
                            tags = tagList(packTags, e.tags)}
            if not arched then
                def.parts  = partsOf(e.textureParts, r)
                def.open   = inRect(rect4(e.opening), r)
                def.mirror = e.mirror == true or nil
                def.roll   = (kind == "doors" and e.roll == true) or nil
            end
            for _, t in ipairs(type(e.tints) == "table" and e.tints or {}) do
                local c = color3(t)
                if c and #def.tints < 12 then def.tints[#def.tints + 1] = c end
            end
            if not (arched and not def.riseShare) then
                packed.atlasDefs[key] = def
                local any             = false
                for _, sz in ipairs(type(e.sizes) == "table" and e.sizes or {}) do
                    local w, h = type(sz) == "table" and within(sz[1], sizeMin, sizeMax), type(sz) == "table" and within(sz[2], sizeMin, sizeMax)
                    if w and h then
                        local path = atlasPath(dir, id, "0", w, h)
                        if not packed.items[path:lower()] then addPacked(path, atlasEntry(def, nil, cm(w) / 100.0, cm(h) / 100.0)) end
                        any = true
                    end
                end
                if not any then packed.atlasDefs[key] = nil end
            end
        end
    end
end

local function packWalls(d, dir, mine)
    local function inPack(path)
        if type(path) ~= "string" or path:find("..", 1, true) then return nil end
        return (path:sub(1, 1) == "/") and path or (dir .. path)
    end
    for name, e in pairs(d and type(d.walls) == "table" and d.walls or {}) do
        if type(name) == "string" and name:match("^[%w_]+$") and type(e) == "table" and not packed.walls[name] then
            local mat = (e.mat == nil) and name or (type(e.mat) == "string" and e.mat:match("^[%w_%-%.]+$"))
            local src = mat and ((e.src == nil) and mine.mats[mat] or mine.files[(inPack(e.src) or ""):lower()])
            local img = type(e.img) == "string" and inPack(e.img)
            if src and type(e.sizes) == "table" then
                packed.walls[name] = {mat = mat, src = src, img = img and img:match("^/[%w_%-%./]+$") or nil, cell = e.cell, group = e.group, bays = e.bays, sizes = e.sizes, gable = e.gable, tags = tagList(e.tags), clean = e.clean}
            end
        end
    end
end

local function packs()
    if packed then return packed end
    packed = {items = {}, byKind = {}, mats = {}, atlases = {}, customs = {}, customList = {}, atlasDefs = {}, frames = {}, frameList = {}, matSrc = {},
              missed = {}, kits = {}, walls = {}}
    for _, f in ipairs(FS:findFiles(packRoot, "pack.json", 1, true, false) or {}) do
        local file = Common.lead(f)
        local dir  = file:match("^(.*/)")
        local d    = Common.readJson(file)
        local mine = {files = {}, mats = {}}
        for _, m in ipairs(FS:findFiles(dir, "*.materials.json", -1, true, false) or {}) do
            local mf               = Common.lead(m)
            mine.files[mf:lower()] = mf
            for name, def in pairs(Common.readJson(mf) or {}) do
                if type(def) == "table" and not packed.mats[name] then packed.mats[name] = mf end
                if type(def) == "table" and not mine.mats[name] then mine.mats[name] = mf end
            end
        end
        packWalls(d, dir, mine)
        for _, e in ipairs(d and type(d.items) == "table" and d.items or {}) do
            local path, it = packItem(e, dir, d.tags)
            if path then addPacked(path, it) end
        end
        for _, a in ipairs(d and type(d.atlases) == "table" and d.atlases or {}) do
            local f = Common.frames(a)
            local c = type(a) == "table" and type(a.material) == "string" and Common.cell({a.texCols or a.cols or (f and f.cols), a.texRows or a.rows or (f and f.rows), 0, 0, 1, 1, 0})
            if c and a.material:match("^[%w_%-%.]+$") then
                packed.atlases[#packed.atlases + 1] = {mat = a.material, cols = c[1], rows = c[2], frames = f, label = type(a.label) == "string" and a.label or a.material}
            end
        end
        atlasPack(d, dir)
        for key, k in pairs(d and type(d.kits) == "table" and d.kits or {}) do
            if type(key) == "string" and key:match("^[%w_]+$") and type(k) == "table" then packed.kits[#packed.kits + 1] = {key = key, dir = dir, kit = k} end
        end
    end
    atlasPack(Common.readJson(partsFile), partsDir, true)
    for _, l in pairs(packed.byKind) do table.sort(l) end
    for _, f in ipairs(FS:findFiles(objDir, "*.materials.json", -1, true, false) or {}) do
        local file = Common.lead(f)
        for name, def in pairs(Common.readJson(file) or {}) do
            if type(def) == "table" and not packed.mats[name] then packed.mats[name] = file end
        end
    end
    local lib = Common.readJson(libFile)
    for _, e in ipairs(type(lib) == "table" and type(lib.items) == "table" and lib.items or {}) do
        local path, it = packItem(e, nil, {"my objects"})
        if path and not packed.items[path:lower()] then addPacked(path, it) end
    end
    return packed
end

local function atlases()
    return packs().atlases
end

local function customs()
    return packs().customList
end

local function custom(key)
    return packs().customs[key]
end

local function packKits()
    return packs().kits
end

local function packWallList()
    return packs().walls
end

local function packOf(path)
    if not path then return nil end
    local p   = packs()
    local low = path:lower()
    local hit = p.items[low]
    if hit or p.missed[low] then return hit end
    local dir, id, mid, w, h = low:match("^(.*/)([%w_%-]+)%.([%w%.%-]+)_(%d+)x(%d+)%.dae$")
    local seg                = {}
    for x in (mid or ""):gmatch("[^%.]+") do seg[#seg + 1] = x end
    local up = seg[#seg] and tonumber(seg[#seg]:match("^u(%d+)$"))
    if up then table.remove(seg) end
    local def  = dir and p.atlasDefs[dir .. id]
    local f, s = seg[1], seg[2]
    local form = nil
    if f and f:find("-", 1, true) then f, form = f:match("^(%w+)%-(%w+)$") end
    local c    = {win = hexColor(seg[3]), frame = hexColor(seg[4])}
    local good = (#seg == 2 or #seg == 5)
    for k = 3, #seg do good = good and (seg[k] == "0" or hexColor(seg[k]) ~= nil) end
    w, h = tonumber(w), tonumber(h)
    good = good and (form == nil or (AtlasWin.formOf[form] and form ~= "ring" and f ~= "0"))
    good = good and (up == nil or (def and def.kind == "doors" and def.shape == "rect" and up >= 1 and up <= cm(upMax)))
    if def and good and f and (f == "0" or p.frames[f]) and s and s:match("^%w+$") and w >= sizeMin * 100 and h >= sizeMin * 100 then
        hit = atlasEntry(def, f ~= "0" and f or nil, w / 100.0, h / 100.0, c, form, up and up / 100.0)
    end
    if hit then p.items[low] = hit else p.missed[low] = true end
    return hit
end

local function resolve(path)
    if not path then return path end
    local hit = resolved[path]
    if hit then return hit end
    local low   = path:lower()
    local other = (low:startswith(root)) and modular or (low:startswith(modular)) and root or nil
    local out   = path
    if other and not FS:fileExists(path) then out = tree(other)[(path:match("([^/]+)$") or ""):lower()] or path end
    resolved[path] = out
    return out
end

local function layout()
    return next(tree(modular)) and "modular" or "classic"
end

local function built(path, it)
    local a      = it.atlas
    local meshes = AtlasWin.window({mat = a.def.mat, rect = a.def.rect, w = a.w, h = a.h, rise = a.rise, shape = a.def.shape, form = a.form, frame = a.frame, tint = a.tint,
                                    frameTint = a.frameTint, door = a.def.kind == "doors", up = a.up, parts = a.def.parts, open = a.def.open, mirror = a.def.mirror})
    local lo = {x = math.huge, y = math.huge, z = math.huge}
    local hi = {x = -math.huge, y = -math.huge, z = -math.huge}
    for _, sm in ipairs(meshes) do
        for _, v in ipairs(sm.verts) do
            lo.x, lo.y, lo.z = math.min(lo.x, v.x), math.min(lo.y, v.y), math.min(lo.z, v.z)
            hi.x, hi.y, hi.z = math.max(hi.x, v.x), math.max(hi.y, v.y), math.max(hi.z, v.z)
        end
    end
    local m      = {meshes = meshes, lo = lo, hi = hi, path = path, cx = it.hole and it.hole.x or 0.0, pz = 0.0}
    models[path] = m
    return m
end

local function model(path)
    if not path or path == "" then return nil end
    local hit = models[path]
    if hit ~= nil then return hit or nil end
    local pk = packOf(path)
    if pk and pk.atlas then return built(path, pk) end
    local file   = resolve(path)
    local text   = readFile(file)
    local meshes = text and Collada.read(text) or nil
    if not meshes or #meshes == 0 then
        models[path] = false
        log('E', logTag, "cannot read module " .. tostring(path))
        return nil
    end
    local lo         = {x = math.huge, y = math.huge, z = math.huge}
    local hi         = {x = -math.huge, y = -math.huge, z = -math.huge}
    local ours       = file:startswith(own)
    local it         = packOf(file)
    local dx, dy, dz = it and it.dx or 0.0, it and it.dy or 0.0, it and it.dz or 0.0
    local turn       = it and it.turn or 0
    local function spin(v)
        if turn == 90 then v.x, v.y = -v.y, v.x elseif turn == 180 then v.x, v.y = -v.x, -v.y elseif turn == 270 then v.x, v.y = v.y, -v.x end
    end
    local done = {}
    for _, sm in ipairs(meshes) do
        if ours then sm.tint = nil end
        if turn ~= 0 then
            for _, n in ipairs(sm.normals or {}) do
                if not done[n] then
                    done[n] = true
                    spin(n)
                end
            end
        end
        for _, v in ipairs(sm.verts) do
            if not done[v] then
                done[v] = true
                if turn ~= 0 then spin(v) end
                if dx ~= 0.0 or dy ~= 0.0 or dz ~= 0.0 then v.x, v.y, v.z = v.x + dx, v.y + dy, v.z + dz end
            end
            lo.x, lo.y, lo.z = math.min(lo.x, v.x), math.min(lo.y, v.y), math.min(lo.z, v.z)
            hi.x, hi.y, hi.z = math.max(hi.x, v.x), math.max(hi.y, v.y), math.max(hi.z, v.z)
        end
    end
    local m      = {meshes = meshes, lo = lo, hi = hi, path = file, cx = it and it.hole and it.hole.x or 0.0}
    models[path] = m
    models[file] = m
    return m
end

local function size(path)
    local it = packOf(path)
    if it then
        if it.hole then return it.hole.w, it.hole.h end
        return it.w, it.h
    end
    local w, h = tostring(path):match("_(%d+)[xX](%d+)%.dae$")
    if not w then return nil end
    return tonumber(w) / 100.0, tonumber(h) / 100.0
end

local function hole(path)
    local w, h = size(path)
    local p    = tostring(path)
    if not w or packOf(path) or not (p:find("/doors/", 1, true) or p:find("_DR_", 1, true)) then return w, h end
    local m = model(path)
    if not m then return w, h end
    return (m.hi.x - m.lo.x) - 2.0 * holePad, (m.hi.z - m.lo.z) - holePad
end

local function sill(path)
    local it = packOf(path)
    if it then return it.hole and it.hole.z or 0.0 end
    local p = tostring(path)
    if not size(path) or p:find("/doors/", 1, true) or p:find("_DR_", 1, true) or resolve(path):startswith(own) then return 0.0 end
    return holePad
end

local passDoors = {"R_HS_A_DR_01_210x205", "R_HS_B_DR_03_210x210", "R_HS_A_DR_02_210x220", "R_HS_A_DR_01_210x235", "R_HS_A_DR_02_210x250", "R_HS_B_DR_03_210x250"}

local function passDoor(room)
    for _, n in ipairs(passDoors) do
        local path = resolve(root .. "doors/" .. n .. ".dae")
        if FS:fileExists(path) then
            local w, h = hole(path)
            if w and h <= room then return path, w, h end
        end
    end
    return nil
end

local function outline(pts)
    local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
    for _, q in ipairs(pts) do
        x0, x1 = math.min(x0, q.x), math.max(x1, q.x)
        z0, z1 = math.min(z0, q.z), math.max(z1, q.z)
    end
    local side = -math.huge
    for _, q in ipairs(pts) do
        if q.x <= x0 + edgeBand or q.x >= x1 - edgeBand then side = math.max(side, q.z) end
    end
    local rise = z1 - side
    local kind = "rect"
    if rise >= riseMin then kind = rise > (x1 - x0) / 2 * pointy and "pointed" or "round" end
    return {x = (x0 + x1) / 2, z = z0, w = x1 - x0, h = z1 - z0, shape = kind, rise = kind ~= "rect" and rise or nil}
end

local function shape(path)
    local it = packOf(path)
    if it then return it.shape, it.rise end
    return "rect", nil
end

local function flat(path)
    local it = packOf(path)
    return it ~= nil and it.hole == nil
end

local function copied(path)
    return tostring(path):startswith(own) or packOf(path) ~= nil
end

local function packMat(name)
    return packs().mats[name]
end

local function listed(path)
    return packs().items[path:lower()] ~= nil
end

local function found(kind)
    if files[kind] then return files[kind] end
    local out, seen = {}, {}
    for _, dir in ipairs(kinds[kind] and {root .. kinds[kind], moved[kind] and (modular .. moved[kind])} or {}) do
        for _, f in ipairs(FS:findFiles(dir, "*.dae", -1, true, false) or {}) do
            local p    = Common.lead(f)
            local name = p:match("([^/]+)$"):lower()
            if size(p) and not seen[name] then
                seen[name]    = true
                out[#out + 1] = p
            end
        end
    end
    table.sort(out)
    for _, p in ipairs(extras[kind] or {}) do out[#out + 1] = p end
    for _, p in ipairs(packs().byKind[kind] or {}) do out[#out + 1] = p end
    files[kind] = out
    return out
end

local function list(kind)
    if lists[kind] then return lists[kind] end
    local out = {}
    for _, p in ipairs(found(kind)) do out[#out + 1] = p end
    lists[kind] = out
    return out
end

local function pool(kind)
    local key = "pool:" .. kind
    if lists[key] then return lists[key] end
    local out = {}
    for _, p in ipairs(list(kind)) do
        local it = packs().items[p:lower()]
        if not (it and it.noPool) then out[#out + 1] = p end
    end
    lists[key] = out
    return out
end

local function kindHas(kind, path)
    if not path then return false end
    local it = packs().items[path:lower()]
    if it then return it.kind == kind end
    if path == defaults[kind] then return true end
    for _, p in ipairs(list(kind)) do
        if p:lower() == path:lower() then return true end
    end
    return false
end

local function tagsOf(path)
    local p  = tostring(path)
    local it = packOf(p)
    if it and it.atlas then
        local t = {}
        for _, v in ipairs(it.atlas.def.tags) do t[#t + 1] = v end
        if it.atlas.def.mine then t[#t + 1] = "my parts" end
        return t
    end
    if it then return it.tags or {} end
    local low = p:lower()
    if low:startswith(root) or low:startswith(modular) then return {"Building Architect", Common.styleTag(p)} end
    if p:startswith(own) then return {"MaGE"} end
    return {}
end

local function label(path)
    local name = tostring(path):match("([^/]+)%.dae$") or tostring(path)
    if tostring(path):startswith(own) then name = "MaGE " .. name end
    local it = packOf(path)
    if it then
        local w, h = size(path)
        return string.format("%s  (%g x %g)", it.name or name:gsub("_", " "), Common.roundTo(w, 100), Common.roundTo(h, 100))
    end
    local w, h = size(path)
    if not w then return name end
    return string.format("%s  (%g x %g)", (name:gsub("_%d+[xX]%d+$", "")), w, h)
end

-- =============================================================================
-- PLACING
-- =============================================================================

local function put(m, t)
    local o, X, Y, Z = t.o, t.x, t.y, t.z
    local sx, sy, sz = t.sx or 1.0, t.sy or 1.0, t.sz or 1.0
    local pv         = t.pv
    local out        = {}
    local inst       = (m.path and (models[m.path] == m or m.key)) and {path = m.path, key = m.key, model = m, o = vec3(o), x = vec3(X), y = vec3(Y), z = vec3(Z),
                                                                     pv = vec3(pv), s = vec3(sx, sy, sz), n = #m.meshes} or nil
    local ox, oy, oz    = o.x, o.y, o.z
    local xx, xy, xz    = X.x * sx, X.y * sx, X.z * sx
    local yx, yy, yz    = Y.x * sy, Y.y * sy, Y.z * sy
    local zx, zy, zz    = Z.x * sz, Z.y * sz, Z.z * sz
    local nx1, ny1, nz1 = X.x / sx, X.y / sx, X.z / sx
    local nx2, ny2, nz2 = Y.x / sy, Y.y / sy, Y.z / sy
    local nx3, ny3, nz3 = Z.x / sz, Z.y / sz, Z.z / sz
    local px, py, pz    = pv.x, pv.y, pv.z
    for _, sm in ipairs(m.meshes) do
        local r = {verts = {}, normals = {}, uvs = sm.uvs, uvs2 = sm.uvs2, faces = sm.faces, material = sm.material, module = true, inst = inst, tint = sm.tint}
        for i, v in ipairs(sm.verts) do
            local a, b, c = v.x - px, v.y - py, v.z - pz
            r.verts[i]    = vec3(ox + xx * a + yx * b + zx * c, oy + xy * a + yy * b + zy * c, oz + xz * a + yz * b + zz * c)
        end
        for i, n in ipairs(sm.normals) do
            local x, y, z = nx1 * n.x + nx2 * n.y + nx3 * n.z, ny1 * n.x + ny2 * n.y + ny3 * n.z, nz1 * n.x + nz2 * n.y + nz3 * n.z
            local l       = math.sqrt(x * x + y * y + z * z)
            r.normals[i]  = (l > 1e-30) and vec3(x / l, y / l, z / l) or vec3(0, 0, 0)
        end
        out[#out + 1] = r
    end
    return out
end

local function mix(p, q, t)
    return {x = p.x + (q.x - p.x) * t, y = p.y + (q.y - p.y) * t, z = p.z + (q.z - p.z) * t}
end

local function corner(sm, i)
    return {p = sm.verts[i], n = sm.normals[i], uv = sm.uvs[i], uv2 = sm.uvs2 and sm.uvs2[i]}
end

local function cross(c, d, a, at)
    local t = (at - c.p[a]) / (d.p[a] - c.p[a])
    local n = mix(c.n, d.n, t)
    local l = math.sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
    if l > 1e-12 then n = {x = n.x / l, y = n.y / l, z = n.z / l} end
    return {p = mix(c.p, d.p, t), n = n, uv = Common.uvMix(c.uv, d.uv, t), uv2 = Common.uvMix(c.uv2, d.uv2, t)}
end

local function clip(poly, a, at, keep)
    local out = {}
    for k, c in ipairs(poly) do
        local d      = poly[k % #poly + 1]
        local ci, di = keep * (c.p[a] - at) >= 0, keep * (d.p[a] - at) >= 0
        if ci then out[#out + 1] = c end
        if ci ~= di then out[#out + 1] = cross(c, d, a, at) end
    end
    return out
end

local function cutMeshes(m, a, cutsOf)
    local meshes = {}
    for _, sm in ipairs(m.meshes) do
        local r = {verts = {}, normals = {}, uvs = {}, uvs2 = sm.uvs2 and {}, faces = {}, material = sm.material, tint = sm.tint}
        local function push(c)
            local i = #r.verts
            r.verts[i + 1], r.normals[i + 1], r.uvs[i + 1] = c.p, c.n, c.uv
            if r.uvs2 then r.uvs2[i + 1] = c.uv2 end
            r.faces[#r.faces + 1] = {v = i, n = i, u = i}
        end
        for k = 1, #sm.faces, 3 do
            local tri    = {corner(sm, sm.faces[k].v + 1), corner(sm, sm.faces[k + 1].v + 1), corner(sm, sm.faces[k + 2].v + 1)}
            local lo, hi = math.huge, -math.huge
            for _, c in ipairs(tri) do lo, hi = math.min(lo, c.p[a]), math.max(hi, c.p[a]) end
            local cuts = {lo}
            for _, c in ipairs(cutsOf(lo, hi)) do
                if c > lo + 1e-6 and c < hi - 1e-6 then cuts[#cuts + 1] = c end
            end
            cuts[#cuts + 1] = hi
            if #cuts == 2 then
                for _, c in ipairs(tri) do push(c) end
            else
                for j = 1, #cuts - 1 do
                    local poly = tri
                    if j > 1 then poly = clip(poly, a, cuts[j], 1) end
                    if j < #cuts - 1 then poly = clip(poly, a, cuts[j + 1], -1) end
                    for q = 2, #poly - 1 do push(poly[1]) push(poly[q]) push(poly[q + 1]) end
                end
            end
        end
        meshes[#meshes + 1] = r
    end
    return {meshes = meshes, lo = m.lo, hi = m.hi, path = m.path}
end

local function cutAt(m, a, list)
    table.sort(list)
    return cutMeshes(m, a, function() return list end)
end

local function keep(m, a, lo, hi)
    local key = a .. lo .. ":" .. hi
    m.kept    = m.kept or {}
    if m.kept[key] then return m.kept[key] end
    local cut = cutMeshes(m, a, function() return {lo, hi} end)
    local out = {meshes = {}, lo = vec3(m.lo), hi = vec3(m.hi), path = m.path, cx = m.cx, pz = m.pz or m.lo.z}
    out.lo[a], out.hi[a] = math.max(m.lo[a], lo), math.min(m.hi[a], hi)
    for _, sm in ipairs(cut.meshes) do
        local r = {verts = {}, normals = {}, uvs = {}, uvs2 = sm.uvs2 and {}, faces = {}, material = sm.material, tint = sm.tint}
        for k = 1, #sm.faces, 3 do
            local i   = sm.faces[k].v + 1
            local mid = (sm.verts[i][a] + sm.verts[i + 1][a] + sm.verts[i + 2][a]) / 3.0
            if mid >= lo - 1e-6 and mid <= hi + 1e-6 then
                for j = i, i + 2 do
                    local n                          = #r.verts
                    r.verts[n + 1], r.normals[n + 1] = sm.verts[j], sm.normals[j]
                    r.uvs[n + 1]                     = sm.uvs[j] or {u = 0.0, v = 0.0}
                    if r.uvs2 then r.uvs2[n + 1] = sm.uvs2[j] or {u = 0.0, v = 0.0} end
                    r.faces[#r.faces + 1] = {v = n, n = n, u = n}
                end
            end
        end
        if #r.faces > 0 then out.meshes[#out.meshes + 1] = r end
    end
    m.kept[key] = out
    return out
end

local function place(m, origin, inward)
    local Y = vec3(inward.x, inward.y, 0):normalized()
    local Z = vec3(0, 0, 1)
    return put(m, {o = origin, x = Y:cross(Z), y = Y, z = Z, pv = vec3(m.cx or 0.0, 0, m.pz or m.lo.z)})
end

local function axes(m, width)
    local ex, ey = m.hi.x - m.lo.x, m.hi.y - m.lo.y
    local a      = (ey > ex) and "y" or "x"
    if width and math.abs(ex - ey) > 1e-6 then
        a = (math.abs(ey - width) < math.abs(ex - width)) and "y" or "x"
    end
    local d   = (a == "x") and "y" or "x"
    local out = (math.abs(m.hi[d]) >= math.abs(m.lo[d])) and 1 or -1
    return a, d, out
end

local function cells(m, a, ca, d, cd)
    local key = a .. table.concat(ca, ",") .. d .. table.concat(cd, ",")
    m.tiles   = m.tiles or {}
    if m.tiles[key] then return m.tiles[key] end
    local cut  = cutMeshes(cutMeshes(m, a, function() return ca end), d, function() return cd end)
    local grid = {}
    local function slot(list, v)
        local k = 1
        while k <= #list and v > list[k] do k = k + 1 end
        return k
    end
    for _, sm in ipairs(cut.meshes) do
        for k = 1, #sm.faces, 3 do
            local tri = {corner(sm, sm.faces[k].v + 1), corner(sm, sm.faces[k + 1].v + 1), corner(sm, sm.faces[k + 2].v + 1)}
            local i   = slot(ca, (tri[1].p[a] + tri[2].p[a] + tri[3].p[a]) / 3.0)
            local j   = slot(cd, (tri[1].p[d] + tri[2].p[d] + tri[3].p[d]) / 3.0)
            grid[i]    = grid[i] or {}
            grid[i][j] = grid[i][j] or {meshes = {}, byMat = {}, path = m.path, key = (m.key and (m.key .. "_") or "") .. "t" .. a .. i .. d .. j .. ((#cd > 0) and "s" or "")}
            local cell = grid[i][j]
            local r    = cell.byMat[sm.material]
            if not r then
                r = {verts = {}, normals = {}, uvs = {}, uvs2 = sm.uvs2 and {}, faces = {}, material = sm.material, tint = sm.tint}
                cell.byMat[sm.material] = r
                cell.meshes[#cell.meshes + 1] = r
            end
            for _, c in ipairs(tri) do
                local n                          = #r.verts
                r.verts[n + 1], r.normals[n + 1] = vec3(c.p.x, c.p.y, c.p.z), c.n
                r.uvs[n + 1]                     = c.uv or {u = 0.0, v = 0.0}
                if r.uvs2 then r.uvs2[n + 1] = c.uv2 or {u = 0.0, v = 0.0} end
                r.faces[#r.faces + 1] = {v = n, n = n, u = n}
            end
        end
    end
    m.tiles[key] = grid
    return grid
end

local function spans(lo, hi, L, anchor)
    local e   = (hi - lo) * tileEnd
    local mid = (hi - lo) - 2.0 * e
    local c0  = anchor or ((lo + hi) / 2.0 - L / 2.0)
    local out = {}
    local function add(i, s0, s1, w)
        out[#out + 1] = {i = i, s0 = s0, s1 = s1, c0 = c0, c1 = c0 + w}
        c0            = c0 + w
    end
    local n = (L - 2.0 * e > mid * 0.25) and math.max(1, round((L - 2.0 * e) / mid)) or 0
    local k = (n == 0) and L / (2.0 * e) or 1.0
    add(1, lo, lo + e, e * k)
    for _ = 1, n do add(2, lo + e, hi - e, (L - 2.0 * e) / n) end
    add(3, hi - e, hi, e * k)
    return out
end

local function tile(m, a, d, o, len, extra)
    local depth = m.hi[d] - m.lo[d]
    if math.abs(len - (m.hi[a] - m.lo[a])) < 1e-3 and extra < 1e-3 then
        return {{m = m, a = {s0 = 0.0, s1 = 1.0, c0 = 0.0, c1 = 1.0}, d = {s0 = 0.0, s1 = 1.0, c0 = 0.0, c1 = 1.0}}}
    end
    local ea   = (m.hi[a] - m.lo[a]) * tileEnd
    local ed   = depth * tileEnd
    local ca   = {m.lo[a] + ea, m.hi[a] - ea}
    local cd   = (extra > 1e-3) and {m.lo[d] + ed, m.hi[d] - ed} or {}
    local grid = cells(m, a, ca, d, cd)
    local da   = spans(m.lo[a], m.hi[a], len)
    local dd   = (extra > 1e-3) and spans(m.lo[d], m.hi[d], depth + extra, (o > 0) and m.lo[d] or (m.lo[d] - extra))
                 or {{i = 1, s0 = 0.0, s1 = 1.0, c0 = 0.0, c1 = 1.0}}
    local out = {}
    for _, sa in ipairs(da) do
        for _, sd in ipairs(dd) do
            local cell = grid[sa.i] and grid[sa.i][(#cd > 0) and sd.i or 1]
            if cell then out[#out + 1] = {m = cell, a = sa, d = sd} end
        end
    end
    return out
end

local function fit(t, piece, a, d)
    local r = {o = t.o, x = t.x, y = t.y, z = t.z, pv = vec3(t.pv), sz = t.sz}
    for _, e in ipairs({{a, piece.a}, {d, piece.d}}) do
        local k        = (e[2].c1 - e[2].c0) / (e[2].s1 - e[2].s0)
        r.pv[e[1]]     = e[2].s0 - (e[2].c0 - t.pv[e[1]]) / k
        r["s" .. e[1]] = k
    end
    return r
end

local function join(pieces, a, d)
    local meshes = {}
    local lo     = {x = math.huge, y = math.huge, z = math.huge}
    local hi     = {x = -math.huge, y = -math.huge, z = -math.huge}
    local base   = {o = vec3(0, 0, 0), x = vec3(1, 0, 0), y = vec3(0, 1, 0), z = vec3(0, 0, 1), pv = vec3(0, 0, 0)}
    for _, piece in ipairs(pieces) do
        for _, sm in ipairs(put(piece.m, fit(base, piece, a, d))) do
            sm.inst = nil
            meshes[#meshes + 1] = sm
            for _, v in ipairs(sm.verts) do
                lo.x, lo.y, lo.z = math.min(lo.x, v.x), math.min(lo.y, v.y), math.min(lo.z, v.z)
                hi.x, hi.y, hi.z = math.max(hi.x, v.x), math.max(hi.y, v.y), math.max(hi.z, v.z)
            end
        end
    end
    return {meshes = meshes, lo = lo, hi = hi}
end

local function split(m)
    if m.parts ~= nil then return m.parts or nil end
    local levels, top = {}, nil
    local mid         = m.lo.z + (m.hi.z - m.lo.z) * 0.5
    local foot        = (m.hi.x - m.lo.x) * (m.hi.y - m.lo.y)
    for _, sm in ipairs(m.meshes) do
        for k = 1, #sm.faces, 3 do
            local A, B, C = vec3(sm.verts[sm.faces[k].v + 1]), vec3(sm.verts[sm.faces[k + 1].v + 1]), vec3(sm.verts[sm.faces[k + 2].v + 1])
            local n       = (B - A):cross(C - A)
            local z       = (A.z + B.z + C.z) / 3.0
            if n:length() > 1e-12 and math.abs(n.z) > 0.99 * n:length() and z < mid then
                local key   = round(z * 1e3)
                levels[key] = (levels[key] or 0) + n:length() / 2.0
            end
        end
    end
    for key, area in pairs(levels) do
        if area > foot * 0.3 and (not top or key > top) then top = key end
    end
    local zt    = top and (top / 1e3 > m.lo.z + 1e-2) and top / 1e3 or nil
    local parts = {floor = {meshes = {}, lo = m.lo, hi = m.hi, path = m.path, key = (m.key and (m.key .. "_") or "") .. "floor"},
                   rail  = {meshes = {}, lo = m.lo, hi = m.hi, path = m.path, key = (m.key and (m.key .. "_") or "") .. "rail"},
                   zt = zt, zb = m.lo.z, mats = {}, tints = {}}
    local area = {top = {}, bottom = {}, side = {}}
    for _, sm in ipairs(zt and m.meshes or {}) do
        local into = {}
        for k = 1, #sm.faces, 3 do
            local tri = {corner(sm, sm.faces[k].v + 1), corner(sm, sm.faces[k + 1].v + 1), corner(sm, sm.faces[k + 2].v + 1)}
            local low = true
            for _, c in ipairs(tri) do low = low and c.p.z <= zt + 1e-3 end
            local side = low and "floor" or "rail"
            if not into[side] then
                into[side] = {verts = {}, normals = {}, uvs = {}, uvs2 = sm.uvs2 and {}, faces = {}, material = sm.material, tint = sm.tint}
                table.insert(parts[side].meshes, into[side])
            end
            local r = into[side]
            for _, c in ipairs(tri) do
                local i                          = #r.verts
                r.verts[i + 1], r.normals[i + 1] = c.p, c.n
                r.uvs[i + 1]                     = c.uv or {u = 0.0, v = 0.0}
                if r.uvs2 then r.uvs2[i + 1] = c.uv2 or {u = 0.0, v = 0.0} end
                r.faces[#r.faces + 1] = {v = i, n = i, u = i}
            end
            if low then
                local A, B, C = vec3(tri[1].p), vec3(tri[2].p), vec3(tri[3].p)
                local nz      = (tri[1].n.z + tri[2].n.z + tri[3].n.z) / 3.0
                local way     = (nz > 0.7 and "top") or (nz < -0.7 and "bottom") or "side"
                area[way][sm.material]   = (area[way][sm.material] or 0) + (B - A):cross(C - A):length()
                parts.tints[sm.material] = parts.tints[sm.material] or sm.tint
            end
        end
    end
    local any
    for way, byMat in pairs(area) do
        local best = 0
        for mat, v in pairs(byMat) do
            if v > best then parts.mats[way], best, any = mat, v, mat end
        end
    end
    if #parts.floor.meshes == 0 or #parts.rail.meshes == 0 then
        m.parts = false
        return nil
    end
    for _, way in ipairs({"top", "bottom", "side"}) do parts.mats[way] = parts.mats[way] or any end
    m.parts = parts
    return parts
end

local function extent(path)
    local m = model(path)
    if not m then return nil end
    local a, d = axes(m, size(path))
    return size(path) or (m.hi[a] - m.lo[a]), m.hi[d] - m.lo[d]
end

local function covers(t, x, z)
    local function side(x1, z1, x2, z2) return (x - x2) * (z1 - z2) - (x1 - x2) * (z - z2) end
    local d1, d2, d3 = side(t[1], t[2], t[3], t[4]), side(t[3], t[4], t[5], t[6]), side(t[5], t[6], t[1], t[2])
    return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
end

local function openDoor(path)
    local key = tostring(path)
    if doors[key] ~= nil then return doors[key] or nil end
    local w, h = size(key)
    doors[key] = false
    local m    = w and model(path)
    if not m then return nil end
    local tris = {}
    for _, sm in ipairs(m.meshes) do
        for k = 1, #sm.faces - 2, 3 do
            local a, b, c   = sm.verts[sm.faces[k].v + 1], sm.verts[sm.faces[k + 1].v + 1], sm.verts[sm.faces[k + 2].v + 1]
            tris[#tris + 1] = {a.x, a.z, b.x, b.z, c.x, c.z, math.min(a.x, b.x, c.x), math.max(a.x, b.x, c.x), math.min(a.z, b.z, c.z), math.max(a.z, b.z, c.z)}
        end
    end
    local n, hit = 0, 0
    for i = 0, 23 do
        for j = 0, 31 do
            local x, z = w * (-0.4 + 0.8 * (i + 0.5) / 24), m.lo.z + h * (0.05 + 0.85 * (j + 0.5) / 32)
            n          = n + 1
            for _, t in ipairs(tris) do
                if x >= t[7] and x <= t[8] and z >= t[9] and z <= t[10] and covers(t, x, z) then
                    hit = hit + 1
                    break
                end
            end
        end
    end
    if hit / n < openShare then doors[key] = math.max(hallMin, m.hi.y + hallGap) end
    return doors[key] or nil
end

local function atlasOf(path)
    local it = packOf(path)
    return it and it.atlas or nil
end

local function rolls(path)
    local a = atlasOf(path)
    return a ~= nil and a.def.roll == true
end

local function drawn(path)
    local a = atlasOf(path)
    return a ~= nil and (a.def.parts ~= nil or a.def.mirror == true or a.def.open ~= nil)
end

local function onFace(path)
    local a = atlasOf(path)
    return a ~= nil and a.def.open ~= nil
end

local function variant(path, o)
    local a = atlasOf(path)
    if not a then return path end
    local f    = o.frame
    local form = o.form
    if form == nil then form = a.form end
    if f == nil then f = a.frame and a.frame.key end
    if drawn(path) then f, form = false, false end
    local c = {}
    for _, k in ipairs({"win", "frame"}) do
        local v = o[k .. "Color"]
        if v == nil then c[k] = a.colors[k] elseif v then c[k] = color3(v) end
    end
    if drawn(path) then c.frame = nil end
    local q  = a.def.open and AtlasWin.holeOf(a.def.rect, a.def.open, a.def.mirror, 1.0, 1.0) or {w = 1.0, h = 1.0}
    local w  = math.max(sizeMin, math.min(sizeMax, o.w and o.w / q.w or a.w))
    local h  = math.max(sizeMin, math.min(sizeMax, o.h and o.h / q.h or a.h))
    local up = a.up
    if o.up ~= nil then up = o.up and math.max(0.0, math.min(upMax, o.up)) or nil end
    if a.def.kind ~= "doors" or a.def.shape ~= "rect" then up = nil end
    return atlasPath(a.def.dir, a.def.id, f or "0", w, h, c, form or nil, up)
end

local function frameStyles()
    return packs().frameList
end

local function matSrc(name)
    return packs().matSrc[name]
end

local function readParts()
    local d = Common.readJson(partsFile) or {}
    if type(d.atlasItems) ~= "table" then d.atlasItems = {} end
    d.version = 1
    return d
end

local function addPart(kind, mat, rect, w, h, name)
    local d     = readParts()
    local taken = {}
    for _, e in ipairs(d.atlasItems) do
        if type(e) == "table" and type(e.id) == "string" then taken[e.id] = true end
    end
    local n = #d.atlasItems + 1
    while taken["part" .. n] do n = n + 1 end
    local id                        = "part" .. n
    d.atlasItems[#d.atlasItems + 1] = {id = id, type = kind, material = mat, textureCoords = rect, sizes = {{w, h}}, name = name}
    if not Common.writeJson(partsFile, d) then return nil end
    models, lists, files, packed = {}, {}, {}, nil
    return atlasPath(partsDir, id, "0", w, h)
end

local function removePart(path)
    local a = atlasOf(path)
    if not (a and a.def.mine) then return false end
    local d, keep = readParts(), {}
    for _, e in ipairs(d.atlasItems) do
        if not (type(e) == "table" and e.id == a.def.id) then keep[#keep + 1] = e end
    end
    d.atlasItems = keep
    if not Common.writeJson(partsFile, d) then return false end
    models, lists, files, packed = {}, {}, {}, nil
    return true
end

local function reset()
    models, lists, files, trees, resolved, doors, packed = {}, {}, {}, {}, {}, {}, nil
end

-- =============================================================================
-- OWN MATERIALS
-- =============================================================================

local function glassDef(name, tint, tex)
    local dir = glassTex .. (tex or "glass_transparent") .. "/"
    local st  = {colorMap = dir .. (tex or "glass_transparent") .. "_d.dds", diffuseColor = tint, useAnisotropic = true, vertColor = true}
    if not tex then
        st.normalMap, st.reflectivityMap, st.roughnessFactor = dir .. "glass_transparent_n.dds", dir .. "glass_transparent_r.dds", 0.6
    end
    return {name = name, mapTo = name, class = "Material", Stages = {st, {}, {}, {}}, translucent = true, doubleSided = true, castShadows = false,
            dynamicCubemap = true, groundType = "METAL", alphaRef = 0}
end

local ownMats = {
    [darkMat] = {name = darkMat, mapTo = darkMat, class = "Material", version = 1.5,
                             Stages = {{baseColorFactor = {0.03, 0.03, 0.03, 1}, roughnessFactor = 1, metallicFactor = 0}, {}, {}, {}}},
    mage_glass_clear  = glassDef("mage_glass_clear", {1, 1, 1, 0.25}),
    mage_glass        = glassDef("mage_glass", {1, 1, 1, 0.47}),
    mage_glass_tinted = glassDef("mage_glass_tinted", {0.55, 0.62, 0.68, 0.75}),
    mage_glass_dust   = glassDef("mage_glass_dust", {1, 1, 1, 1}, "glass_dust"),
}

local function frameDef(name, color, metal, rough)
    return {name = name, mapTo = name, class = "Material", version = 1.5,
            Stages = {{baseColorFactor = color, metallicFactor = metal, roughnessFactor = rough}, {}, {}, {}}}
end
ownMats.mage_frame_metal = frameDef("mage_frame_metal", {0.18, 0.19, 0.2, 1}, 1, 0.45)
ownMats.mage_frame_alu   = frameDef("mage_frame_alu", {0.72, 0.73, 0.75, 1}, 1, 0.35)
ownMats.mage_frame_white = frameDef("mage_frame_white", {0.92, 0.92, 0.9, 1}, 0, 0.6)
ownMats.mage_frame_black = frameDef("mage_frame_black", {0.04, 0.04, 0.04, 1}, 0, 0.55)

ownMats.mage_wood = {name = "mage_wood", mapTo = "mage_wood", class = "Material", groundType = "WOOD",
                      Stages = {{colorMap = "/assets/materials/tileable/wood/eca_bld_wood/eca_bld_wood_d.dds", normalMap = "/assets/materials/tileable/wood/eca_bld_wood/eca_bld_wood_n.dds",
                                 specularMap = "/assets/materials/tileable/wood/eca_bld_wood/eca_bld_wood_s.dds", useAnisotropic = true}, {}, {}, {}}}
ownMats.mage_metal = {name = "mage_metal", mapTo = "mage_metal", class = "Material", version = 1.5, groundType = "METAL", doubleSided = true,
                      Stages = {{ambientOcclusionMap = "/assets/materials/tileable/metal/metal_plates/t_metal_plates_ao.data.png",
                                 baseColorMap = "/assets/materials/tileable/metal/metal_plates/t_metal_plates_b.color.png", metallicFactor = 0.8,
                                 metallicMap = "/assets/materials/tileable/metal/metal_plates/t_metal_plates_m.data.png",
                                 normalMap = "/assets/materials/tileable/metal/metal_plates/t_metal_plates_nm.normal.png",
                                 roughnessMap = "/assets/materials/tileable/metal/metal_plates/t_metal_plates_r.data.png", pixelSpecular = true}, {}, {}, {}}}
ownMats.mage_solar_panel = {name = "mage_solar_panel", mapTo = "mage_solar_panel", class = "Material", version = 1.5, annotation = "BUILDINGS", dynamicCubemap = true,
                            Stages = {{baseColorMap = "/assets/materials/tileable/tile/solar_panel/t_solarpanel_b.color.png", metallicFactor = 0.65,
                                       metallicMap = "/assets/materials/tileable/tile/solar_panel/t_solarpanel_m.data.png", pixelSpecular = true,
                                       roughnessMap = "/assets/materials/tileable/tile/solar_panel/t_solarpanel_r.data.png"}, {}, {}, {}}}
ownMats.mage_check = {name = "mage_check", mapTo = "mage_check", class = "Material", version = 1.5, Stages = {{baseColorMap = own .. "mage_check.png", roughnessFactor = 1, metallicFactor = 0}, {}, {}, {}}}

local glassList = {"mage_glass_clear", "mage_glass", "mage_glass_tinted", "mage_glass_dust"}
local frameList = {"mage_frame_metal", "mage_frame_alu", "mage_frame_white", "mage_frame_black"}

local function isGlass(name)
    if not name then return false end
    for _, n in ipairs(glassList) do if n == name then return true end end
    return name:lower():find("glass", 1, true) ~= nil and not name:find("^mage_van_") and not ownMats[name]
end

local function ownMat(name)
    return ownMats[name]
end

local function twoSided(name)
    local own = ownMats[name]
    if own then return own.doubleSided == true end
    local mat = scenetree.findObject(name)
    local v   = mat and tostring(mat:getField("doubleSided", 0))
    return v == "1" or v == "true"
end

local glassCache = {world = -1, list = {}}

local function glasses()
    if glassCache.world == Common.world() then return glassCache.list end
    local out = {}
    for _, n in ipairs(glassList) do out[#out + 1] = n end
    local more = {}
    for _, n in ipairs(scenetree.findClassObjects("Material") or {}) do
        if n:lower():find("glass", 1, true) and not ownMats[n] then more[#more + 1] = n end
    end
    table.sort(more)
    for _, n in ipairs(more) do out[#out + 1] = n end
    glassCache = {world = Common.world(), list = out}
    return out
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.root       = root
M.own        = own
M.defWin     = defWin
M.defDoor    = defDoor
M.defaults   = defaults
M.pipeParts  = pipeParts
M.levelMats  = levelMats
M.tintSrc    = tintSrc
M.model      = model
M.resolve    = resolve
M.layout     = layout
M.size       = size
M.hole       = hole
M.sill       = sill
M.shape      = shape
M.flat       = flat
M.drawn      = drawn
M.onFace     = onFace
M.copied     = copied
M.packMat    = packMat
M.packWalls  = packWallList
M.listed     = listed
M.atlases    = atlases
M.customs    = customs
M.custom     = custom
M.packKinds  = packKinds
M.packRoot   = packRoot
M.libFile    = libFile
M.objDir     = objDir
M.outline    = outline
M.list       = list
M.pool       = pool
M.kindHas    = kindHas
M.label      = label
M.put        = put
M.place      = place
M.cutAt      = cutAt
M.passDoor   = passDoor
M.keep       = keep
M.axes       = axes
M.tile       = tile
M.fit        = fit
M.join       = join
M.split      = split
M.extent     = extent
M.awningOver = awningOver
M.openDoor   = openDoor
M.hallMin    = hallMin
M.upMax      = upMax
M.darkMat    = darkMat
M.ownMat     = ownMat
M.twoSided   = twoSided
M.glasses    = glasses
M.isGlass    = isGlass
M.frameMats  = frameList
M.frameMat   = frameList[1]
M.glassMat   = glassList[1]
M.reset      = reset
M.atlasOf    = atlasOf
M.rolls      = rolls
M.tagsOf     = tagsOf
M.variant    = variant
M.frames     = frameStyles
M.matSrc     = matSrc
M.addPart    = addPart
M.removePart = removePart
M.partsFile  = partsFile
M.packKits   = packKits
M.atlasPath  = atlasPath
M.hexColor   = hexColor

return M
