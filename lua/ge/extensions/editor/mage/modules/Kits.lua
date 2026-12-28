-- =============================================================================
-- MaGE - building styles the generator draws new buildings from
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Window  = require("editor/mage/core/Window")
local Modules = require("editor/mage/core/Modules")
local Texture = require("editor/mage/core/Texture")
local C       = require("editor/mage/core/Common")
local B       = require("editor/mage/modules/Building")
local BA      = require("editor/mage/modules/BuildingArchitect")
local Fill    = require("editor/mage/modules/Fill")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local kitFile     = "/lua/ge/extensions/editor/mage/config/kits.json"
local userFile    = "/settings/mage/kits.json"
local packDir     = Modules.packRoot .. "vanilla_windows/"
local listMax     = 64
local modulus     = 2147483647
local userAge     = 2.0
local userVersion = 2
local facadeH     = 3.2
local facadeL     = 12.8
local topClear    = 0.2
local doorClear   = 0.3
local minGap      = 0.5
local wingGap     = 0.02
local propGround  = 0.8
local wingTall    = 5.0
local shedMax     = 15.0
local shedRise    = 2.5
local bandDae     = "flat_band_10x30"
local edgeMin     = 0.5
local bayMin      = 2.6
local bayMax      = 4.8
local bayGap      = 0.25
local bayInset    = 0.12
local squareTaper = 0.02
local frenchSill  = 0.06
local sillMin     = 0.8
local sillMax     = 1.0
local winMinH     = 0.9
local winGapMin   = 1.0
local shrinkMin   = 0.8
local sizeStep    = 0.1
local colOdds     = 0.85
local familyOdds  = 0.1
local sinkOdds    = 0.1
local sinkMax     = 0.2
local shopPost    = 0.3
local propPad     = 0.15
local detail      = {keys = {"ac", "dish", "flowers", "pots", "pipe", "course", "roofborder", "corbel", "roofac", "corner"}, french = 0.5, long = 0.22, pad = 0.4, potsOver = 0.5, shade = {0.15, 0.35}, rack = 4.0}
local propEdge    = 0.3
local propLow     = 0.5
local propFloor   = 0.02
local acGap       = 0.06
local propTop     = 0.3
local propBand    = 0.25
local propUnder   = 0.15
local flowerGap   = 0.12
local parkW       = {2.4, 5.0}
local parkH       = {2.2, 3.0}
local parkTop     = 0.3
local parkOdds    = {0.3, 0.5}
local parkClear   = 2.1
local parkStep    = 0.2
local upStep      = 0.05
local openGap     = 0.4
local endSlack    = 0.15
local rowMargin   = 0.4
local parkMinW    = 6.5
local parkDeep    = 6.0
local parkPer     = 8.0
local parkWalls   = {"van:m_gm_concrete_plain", "van:concrete_plain"}
local parkFloor   = "van:m_gm_concrete_plain"
local flatCorner  = "flat_corner_8x50"
local pillarGap   = 1.5
local pillarFar   = 10.0
local pillarCut   = {1.5, 4.0}
local tw          = {
    base      = {1, 2, 2, 3},
    top       = {0, 1, 1, 2},
    blank     = "fac:highrise_plaster",
    course    = {bandDae, "G_C_SC_01_300x20", "G_C_SC_02_300x26", "R_HS_A_SC_01_600x20", "course_band_558x20"},
    cornice   = {"G_C_RC_01_300x90", "G_C_RC_02_300x60", bandDae},
    corner    = {flatCorner, "G_C_CO_02_60X300", "R_HS_A_CO_01_10x300", "R_HS_A_CO_02_10x300", "R_HS_A_CO_03_20x300"},
    pilaster  = {"flat_pilaster_10x50"},
    modMax    = 10,
    tall      = {3.2, 4.4},
    lobbySill = {0.3, 0.6},
    stepped   = 0.12,
    stepFrom  = {0.6, 0.75},
    stepMax   = 3,
    lobbyArch = 0.3,
    plinth    = 0.5,
    divMin    = 2.5,
    count     = 20,
    podium    = 0.15,
    pent      = 0.4,
    grid      = 0.9,
    grids     = {"grid", "grid", "columns", "ribbons"},
    ring      = 0.01,
    hex       = 0.01,
    ringSeg   = 24,
    ringWall  = 1.0,
}
local famWords = {{"brick", {"brick"}}, {"stone", {"stone", "rock", "marble"}}, {"metal", {"metal", "tin", "corrugat", "zinc", "sheet", "plates", "galvan", "container"}},
                     {"concrete", {"concrete", "blockwall", "cinderblock", "precast", "tunnel", "canal", "slabs"}}, {"wood", {"wood", "cladding", "weatherboard", "plank", "plywood", "siding"}}}
local roofWords = {"tin", "corrugat", "zinc", "cladding", "roof"}
local famFrames = {wood = {wood = true}, metal = {metal = true}, plaster = {concrete = true, stone = true, wood = true}, brick = {concrete = true, stone = true},
                   stone = {stone = true, concrete = true}, concrete = {concrete = true, metal = true}}
local famFrame  = {wood = "wood", metal = "metal", plaster = "concrete", brick = "stone", stone = "stone", concrete = "concrete"}
local plainFams = {wood = true, metal = true}
local unitFams  = {plaster = true, stone = true, brick = true}

local en = {tread = 0.28, treadMin = 0.23, rise = 0.17, spare = 2, land = 0.0, over = 0.1, wide = 0.5, least = 1.2, side = 1.1, sideLeast = 0.9, edge = 0.2, walk = 3, hang = 0.3, off = 0.2,
                     slope = {0.6, 0.06}, deepLeast = 6.0, sink = {0.3, 0.55}, count = 6, most = 30, railFrom = 4, range = {low = {2, 5}, walk = {1, 3}, high = {6, 12}}}

local listFields = {"walls", "ground", "bases", "trims", "windows", "french", "arched", "doors", "shop", "park", "roofMats", "frames", "forms", "wallColors",
                     "accentColors", "roofs"}
local valueFields = {walls = true, ground = true, bases = true, trims = true, roofMats = true}
local colorFields = {wallColors = true, accentColors = true}
local weighted    = {roofs = true}
local roofShapes  = {flat = true, gable = true, hip = true, shed = true, mansard = true}
local formKeys    = {[""] = true, sill = true, lintel = true, quoins = true, keystone = true}
local chanceKeys  = {"street", "parking", "through", "wing", "setback", "round", "bays", "shop", "mixed", "narrow", "short", "rich", "plain"}
local modelKeys   = {"balcony", "awning", "stairs", "pillar", "ac", "dish", "flowers", "pots", "roofac", "roofdish", "roofsolar", "corbel", "pipe"}
local extraKeys   = {"balcony", "french", "arch", "ac", "flowers", "pots", "awning", "plinth", "course", "roofborder", "corbel", "pipe", "stairs", "roofac", "roofdish", "roofsolar",
                     "dish", "gutter", "pilaster", "corner"}

local ranges = {
    floors = {1, 40, {2, 4}, true},
    floor  = {2.5, 8.0, {3.2, 3.2}},
    length = {4.0, 120.0, {10.0, 16.0}},
    front  = {3.0, 60.0, {6.0, 10.0}},
    width  = {4.0, 60.0, {8.0, 12.0}},
    pitch  = {0.0, 60.0, {20.0, 35.0}},
}
local rangeKeys = {"floors", "floor", "length", "front", "width", "pitch"}

-- =============================================================================
-- STATE
-- =============================================================================

local base    = nil
local userNow = nil

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function num(v)
    local n = tonumber(v)
    return (n and n == n) and n or nil
end

local function between(r, a, b)
    return a + (b - a) * r()
end

local function hash(s, m)
    local h = 0
    for i = 1, #s do h = (h * m + s:byte(i)) % modulus end
    return h
end

local function stream(key)
    local a, b, c = hash(key, 131) % 30268 + 1, hash(key, 137) % 30306 + 1, hash(key, 139) % 30322 + 1
    local function f()
        a, b, c = (171 * a) % 30269, (172 * b) % 30307, (170 * c) % 30323
        local v = a / 30269 + b / 30307 + c / 30323
        return v - math.floor(v)
    end
    for _ = 1, 4 do f() end
    return f
end

local function streams(r)
    local seed = string.format("%d", math.floor(r() * modulus))
    return setmetatable({}, {__index = function(t, name)
        local f = stream(seed .. ":" .. name)
        t[name] = f
        return f
    end})
end

local function within(r, range, cap)
    local v = between(r, range[1], cap and math.min(range[2], cap) or range[2])
    if cap and cap < range[1] then return nil end
    return v
end

local function caps(fit)
    if not fit then return nil, nil end
    if (fit.k or 0) % 2 == 1 then return fit.deep, fit.along end
    return fit.along, fit.deep
end

local function down(v, s)
    return math.floor(v / s + 1e-6) * s
end

local function near(v, s)
    return math.floor(v / s + 0.5) * s
end

local function pick(r, list)
    if #list == 0 then return nil end
    return list[math.min(#list, math.floor(r() * #list) + 1)]
end

local function cm(v)
    return math.floor(v * 100.0 + 0.5)
end

-- =============================================================================
-- DATA
-- =============================================================================

local function cleanList(field, v)
    local out, seen = {}, {}
    for _, s in ipairs(type(v) == "table" and v or {}) do
        local ok = type(s) == "string" and #s <= 400 and (weighted[field] or not seen[s])
        if ok and field == "roofs" then ok = roofShapes[s] ~= nil end
        if ok and field == "forms" then ok = formKeys[s] ~= nil end
        if ok and colorFields[field] then ok = s:match("^%x%x%x%x%x%x$") ~= nil end
        if ok and field == "frames" then ok = s:match("^%w+$") ~= nil end
        if ok and #out < listMax then
            seen[s]       = true
            out[#out + 1] = s
        end
    end
    return out
end

local function cleanRange(key, v)
    local l = ranges[key]
    if type(v) ~= "table" then return nil end
    local a, b = num(v[1]), num(v[2])
    if not (a and b) then return nil end
    a, b = math.max(l[1], math.min(l[2], a)), math.max(l[1], math.min(l[2], b))
    if l[4] then a, b = math.floor(a + 0.5), math.floor(b + 0.5) end
    return {math.min(a, b), math.max(a, b)}
end

local function cleanOdds(keys, v)
    local out = {}
    for _, k in ipairs(keys) do
        local n = type(v) == "table" and num(v[k]) or nil
        out[k]  = n and math.max(0.0, math.min(1.0, n)) or 0.0
    end
    return out
end

local function cleanModels(v, dir)
    local out = nil
    for _, key in ipairs(modelKeys) do
        local list, seen = {}, {}
        for _, ref in ipairs(type(v) == "table" and type(v[key]) == "table" and v[key] or {}) do
            local path = type(ref) == "string" and #ref <= 400 and ref or nil
            if path and dir and path:match("^[%w_%-%.]+%.[dD][aA][eE]$") then path = dir .. path end
            if path and not seen[path] and #list < listMax and Modules.kindHas(key, path) and Modules.model(path) then
                seen[path]      = true
                list[#list + 1] = path
            end
        end
        if #list > 0 then
            out      = out or {}
            out[key] = list
        end
    end
    return out
end

function en.clean(t)
    if type(t) ~= "table" then return nil end
    local function odds(v)
        local out, sum = {}, 0.0
        for i = 1, en.count do
            out[i] = type(v) == "table" and num(v[i]) and math.max(0.0, num(v[i])) or 0.0
            sum    = sum + out[i]
        end
        return sum > 0.0 and out or nil
    end
    local e = {row = odds(t.row), free = odds(t.free), slope = odds(t.slope), back = num(t.back) and math.max(0.0, math.min(10.0, num(t.back))) or nil, bare = t.bare == true or nil,
               pillars = t.pillars == true or nil, wood = t.wood == true or nil, rail = t.rail ~= false, para = t.para == true or nil}
    if not (e.row or e.free) then return nil end
    e.row, e.free = e.row or e.free, e.free or e.row
    for key, d in pairs(en.range) do
        local v = type(t[key]) == "table" and t[key] or d
        local a = math.floor(math.max(1, math.min(en.most, num(v[1]) or d[1])))
        e[key]  = {a, math.floor(math.max(a, math.min(en.most, num(v[2]) or d[2])))}
    end
    return e
end

local function cleanKit(t, dir)
    if type(t) ~= "table" then return nil end
    local k = {label = type(t.label) == "string" and t.label ~= "" and t.label:sub(1, 60) or nil, type = type(t.type) == "string" and t.type:match("^[%w_]+$") or nil}
    for _, f in ipairs(listFields) do k[f] = cleanList(f, t[f]) end
    for _, r in ipairs(rangeKeys) do k[r] = cleanRange(r, t[r]) or {ranges[r][3][1], ranges[r][3][2]} end
    k.chance    = cleanOdds(chanceKeys, t.chance)
    k.extras    = cleanOdds(extraKeys, t.extras)
    k.kind      = Window.kindThick[t.kind] and t.kind ~= "stone" and t.kind or nil
    k.backKind  = Window.kindThick[t.backKind] and t.backKind or nil
    k.hollow    = tonumber(t.hollow) and math.max(0.0, math.min(1.0, tonumber(t.hollow))) or nil
    k.variants  = tonumber(t.variants) and math.max(0.0, math.min(1.0, tonumber(t.variants))) or nil
    k.variantOf = type(t.variantOf) == "string" and t.variantOf:match("^[%w_]+$") or nil
    k.off       = t.off == true or nil
    k.tower     = t.tower == true or nil
    k.models    = cleanModels(t.models, dir)
    k.code      = type(t.code) == "string" and t.code:match("^[%u%d%-]+$") or nil
    k.entry     = en.clean(t.entry)
    return k
end

local function cleanTags(list)
    local out = {}
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" and type(e.key) == "string" and e.key:match("^[%w_]+$") and type(e.label) == "string" then out[#out + 1] = {key = e.key, label = e.label} end
    end
    return out
end

local function builtIn()
    if base then return base end
    local d = C.readJson(kitFile) or {}
    base    = {types = cleanTags(d.types), kits = {}, order = {}}
    for id, t in pairs(type(d.kits) == "table" and d.kits or {}) do
        local k = type(id) == "string" and id:match("^[%w_]+$") and cleanKit(t)
        if k then
            k.id = id
            base.kits[id] = k
            base.order[#base.order + 1] = id
        end
    end
    for _, p in ipairs(Modules.packKits()) do
        local k  = cleanKit(p.kit, p.dir)
        local id = "pack:" .. p.dir:match("([^/]+)/$") .. ":" .. p.key
        if k and not base.kits[id] then
            k.id, k.pack = id, p.dir
            base.kits[id] = k
            base.order[#base.order + 1] = id
        end
    end
    table.sort(base.order)
    return base
end

local function facRef(ref)
    local e = BA.vanilla().byName[ref:match("^%a+:([%w_%-%.]+)") or ""]
    return e ~= nil and e.cell ~= nil and e.group == "facades"
end

local function readUser()
    local d   = C.readJson(userFile) or {}
    local out = {types = {}, off = {}, edits = {}, custom = {}}
    for _, key in ipairs({"types", "off"}) do
        for k, v in pairs(type(d[key]) == "table" and d[key] or {}) do
            if type(k) == "string" and (v == false or (key == "off" and v == true)) then out[key][k] = v end
        end
    end
    for id, e in pairs(type(d.edits) == "table" and d.edits or {}) do
        if type(id) == "string" and type(e) == "table" then
            local ed = {}
            for f, v in pairs(e) do
                if type(f) == "string" then
                    if ranges[f] then ed[f] = cleanRange(f, v) end
                    for _, lf in ipairs(listFields) do
                        if f == lf then ed[f] = cleanList(f, v) end
                    end
                    local kind = f:match("^(%a+)%.[%w_]+$")
                    if (kind == "chance" or kind == "extras") and num(v) then ed[f] = math.max(0.0, math.min(1.0, num(v))) end
                    if (f == "kind" or f == "backKind") and (v == false or Window.kindThick[v]) then ed[f] = v end
                    if (f == "hollow" or f == "variants") and num(v) then ed[f] = math.max(0.0, math.min(1.0, num(v))) end
                end
            end
            if next(ed) then out.edits[id] = ed end
        end
    end
    for id, t in pairs(type(d.custom) == "table" and d.custom or {}) do
        local k = type(id) == "string" and id:match("^my:[%w_]+$") and cleanKit(t)
        if k then
            k.id, k.custom = id, true
            k.label        = k.label or id:sub(4)
            out.custom[id] = k
            if (num(d.version) or 1) < userVersion and k.type ~= "highrise" then
                for _, ref in ipairs(k.walls) do
                    if facRef(ref) then k.tower = true end
                end
            end
        end
    end
    return out
end

local function user()
    if userNow and os.clock() - userNow.at < userAge then return userNow.d end
    userNow = {d = readUser(), at = os.clock()}
    return userNow.d
end

local function writeUser(d)
    local out = {version = userVersion, types = d.types, off = d.off, edits = d.edits, custom = {}}
    for id, k in pairs(d.custom) do
        local t        = shallowcopy(k)
        t.id, t.custom = nil, nil
        out.custom[id] = t
    end
    local ok = C.writeJson(userFile, out)
    if ok then userNow = {d = d, at = os.clock()} end
    return ok
end

local function edit(fn)
    local d = readUser()
    fn(d)
    return writeUser(d)
end

-- =============================================================================
-- KITS
-- =============================================================================

local function raw(id)
    return builtIn().kits[id] or user().custom[id]
end

local function kitOf(id)
    local k = raw(id)
    if not k then return nil end
    local out              = shallowcopy(k)
    out.chance, out.extras = shallowcopy(k.chance), shallowcopy(k.extras)
    for f, v in pairs(user().edits[id] or {}) do
        local kind, key = f:match("^(%a+)%.([%w_]+)$")
        if kind then out[kind][key] = v else out[f] = v end
    end
    out.kind     = Window.kindThick[out.kind] and out.kind ~= "stone" and out.kind or nil
    out.backKind = Window.kindThick[out.backKind] and out.backKind or nil
    out.hollow   = tonumber(out.hollow) and math.max(0.0, math.min(1.0, tonumber(out.hollow))) or nil
    out.variants = tonumber(out.variants) and math.max(0.0, math.min(1.0, tonumber(out.variants))) or nil
    return out
end

local function tall(k)
    return k.type == "highrise" or k.tower == true
end

local function valueOf(id, field)
    local k = kitOf(id)
    if not k then return nil end
    local kind, key = field:match("^(%a+)%.([%w_]+)$")
    if kind then return k[kind][key] end
    return k[field]
end

local function defaultOf(id, field)
    local k = raw(id)
    if not k or k.custom then return nil end
    local kind, key = field:match("^(%a+)%.([%w_]+)$")
    if kind then return k[kind][key] end
    return k[field]
end

local function edited(id, field)
    local e = user().edits[id]
    if field then return e ~= nil and e[field] ~= nil end
    return e ~= nil and next(e) ~= nil
end

local function set(id, field, v)
    return edit(function(d)
        if d.custom[id] then
            local kind, key = field:match("^(%a+)%.([%w_]+)$")
            if kind then d.custom[id][kind][key] = v else d.custom[id][field] = v end
            return
        end
        d.edits[id]        = d.edits[id] or {}
        d.edits[id][field] = v
    end)
end

local function reset(id, field)
    return edit(function(d)
        if not d.edits[id] then return end
        if field then d.edits[id][field] = nil else d.edits[id] = nil end
        if d.edits[id] and not next(d.edits[id]) then d.edits[id] = nil end
    end)
end

local function list()
    local out = {}
    for _, id in ipairs(builtIn().order) do out[#out + 1] = id end
    local mine = tableKeysSorted(user().custom)
    for _, id in ipairs(mine) do out[#out + 1] = id end
    return out
end

local function types()
    return builtIn().types
end

local function flagOn(kind, key)
    return user()[kind][key] ~= false
end

local function setFlag(kind, key, on)
    return edit(function(d)
        if on then d[kind][key] = nil else d[kind][key] = false end
    end)
end

local function kitOn(id)
    local v = user().off[id]
    if v ~= nil then return not v end
    local k = raw(id)
    return not (k and k.off)
end

local function setKitOn(id, on)
    local k  = raw(id)
    local d0 = not (k and k.off)
    return edit(function(d)
        if on == d0 then d.off[id] = nil else d.off[id] = not on end
    end)
end

local function known(tags, key)
    for _, t in ipairs(tags) do
        if t.key == key then return true end
    end
    return false
end

local function usable(k)
    if #k.walls == 0 then return false end
    if #k.windows > 0 or #k.doors > 0 or #k.park > 0 or #k.shop > 0 then return true end
    for _, ref in ipairs(k.walls) do
        if not facRef(ref) then return false end
    end
    return true
end

local function active()
    local out, own, alone = {}, {}, {}
    for _, id in ipairs(list()) do
        local k = kitOf(id)
        local t = not k.type or not known(types(), k.type) or flagOn("types", k.type)
        if t and kitOn(id) and usable(k) then
            if k.variantOf then
                alone[#alone + 1] = id
            else
                out[#out + 1]     = id
                own[k.type or ""] = true
            end
        end
    end
    for _, id in ipairs(alone) do
        if not own[kitOf(id).type or ""] then out[#out + 1] = id end
    end
    return out
end

local function variantOf(id, R)
    local k = kitOf(id)
    if not k or k.variantOf or (k.variants or 0) <= 0 or R.variant() >= k.variants then return id end
    local out = {}
    for _, vid in ipairs(list()) do
        local v = kitOf(vid)
        if v.variantOf and (v.variantOf == k.type or v.variantOf == "any") and kitOn(vid) and usable(v) then out[#out + 1] = vid end
    end
    return pick(R.variant, out) or id
end

local function newKit(label, kind)
    local id = nil
    local ok = edit(function(d)
        local n = 1
        while d.custom["my:k" .. n] do n = n + 1 end
        id             = "my:k" .. n
        local k        = cleanKit({label = label, type = kind})
        k.id, k.custom = id, true
        d.custom[id]   = k
    end)
    return ok and id or nil
end

local function copyKit(from, label)
    local src = kitOf(from)
    if not src then return nil end
    local id = nil
    local ok = edit(function(d)
        local n = 1
        while d.custom["my:k" .. n] do n = n + 1 end
        id             = "my:k" .. n
        local k        = cleanKit(src)
        k.label, k.off = label or src.label, nil
        k.id, k.custom = id, true
        d.custom[id]   = k
    end)
    return ok and id or nil
end

local function removeKit(id)
    return edit(function(d)
        d.custom[id], d.edits[id], d.off[id] = nil, nil, nil
    end)
end

-- =============================================================================
-- VALUES
-- =============================================================================

local function wallValue(ref)
    if ref:sub(1, 1) == "@" then return ref end
    local kind, name, arg = ref:match("^(%a+):([%w_%-%.]+):?(.*)$")
    if kind == "van" or kind == "fac" then
        local e = BA.vanilla().byName[name]
        if not e then return nil end
        local sz     = e.sizes[math.min(#e.sizes, num(arg) or 1)]
        local ou, ov = nil, nil
        if e.cell then ou, ov = -sz.u / 2.0, sz.v / 2.0 end
        return Texture.encode({mat = BA.vanPrefix .. e.mat, u = sz.u, v = sz.v, rot = sz.rot, ou = ou, ov = ov, cell = e.cell, bays = e.bays})
    elseif kind == "bat" then
        local t = num(arg) or 2.0
        return Texture.encode({mat = BA.copyName(name), u = t, v = t})
    elseif kind == "mat" then
        local t = num(arg) or 1.0
        return Texture.encode({mat = name, u = t, v = t})
    end
    return nil
end

local facMats = nil

local function facInfo(v)
    local t = Texture.parse(v)
    if not (t and t.cell) then return nil end
    local V = BA.vanilla()
    if not facMats or facMats.of ~= V then
        facMats = {of = V, set = {}, clean = {}}
        for _, e in ipairs(V.list) do
            if e.group == "facades" then
                local keys = {e.mat:lower(), e.img and (Texture.stemOf(e.img):gsub("_b$", "")) or nil}
                for _, key in ipairs(keys) do
                    facMats.set[key] = true
                    if e.clean and e.cell then
                        facMats.clean[key] = facMats.clean[key] or {}
                        table.insert(facMats.clean[key], e.cell)
                    end
                end
            end
        end
    end
    local m = t.mat:lower():gsub("^mage_tint_%x+_", "")
    m       = m:gsub("^mage_van_", ""):gsub("^mage_tex_", "")
    return facMats.set[m] and m or nil, t
end

local function facade(v) return facInfo(v) ~= nil end

local function cleanFac(v)
    local m, t = facInfo(v)
    for _, c in ipairs(m and facMats.clean[m] or {}) do
        local same = true
        for i = 8, 11 do same = same and math.abs((c[i] or 0) - (t.cell[i] or 0)) < 1e-4 end
        if same then return true end
    end
    return false
end

function tw.dims(v)
    local t = v and facade(v) and Texture.parse(v)
    if not (t and num(t.u) and num(t.v) and t.u > 0 and t.v > 0) then return facadeL, facadeH end
    return t.u, t.v
end

function tw.kitDims(k)
    for _, ref in ipairs(k.walls) do
        local v = wallValue(ref)
        if v and facade(v) then return tw.dims(v) end
    end
    return facadeL, facadeH
end

function tw.sizes(k, wall, hi)
    if not facade(wall) then
        if hi then return tw.kitDims(k) end
        return facadeL, facadeH
    end
    local FL, FH = tw.dims(wall)
    return FL, FH, not hi and FL / (Texture.parse(wall).bays or 1) or nil
end

function tw.sameH(v, FH)
    return not facade(v) or math.abs(select(2, tw.dims(v)) - FH) < 1e-6
end

function tw.sameStep(v, step)
    local FL = tw.dims(v)
    return math.abs(FL / (Texture.parse(v).bays or 1) - step) < 1e-6
end

function tw.blankFor(d)
    local v = wallValue(tw.blank)
    return v and tw.sameH(v, d.FH) and v or nil
end

function tw.gable(v, ref)
    local t = Texture.parse(v)
    local e = BA.vanilla().byName[ref:match("^%a+:([%w_%-%.]+)") or ""]
    local g = e and e.gable and wallValue(e.gable)
    if g then return g end
    return Texture.encode({mat = t.mat, u = t.u, v = t.v, rot = t.rot})
end

local function modelOf(ref)
    local id, w, h = ref:match("^pk:([%w_%-]+):(%d+)x(%d+)$")
    if id then
        local path = string.format("%s%s.0.0_%sx%s.dae", packDir, id, w, h)
        if not Modules.atlasOf(path) then return nil end
        return {path = path, w = tonumber(w) / 100.0, h = tonumber(h) / 100.0, atlas = Modules.atlasOf(path)}
    end
    local a = Modules.atlasOf(ref)
    if a then return {path = ref, w = a.w, h = a.h, atlas = a} end
    local mw, mh = Modules.size(ref)
    if not mw or not Modules.model(ref) then return nil end
    return {path = ref, w = mw, h = mh}
end

local function sized(m, w, h, look)
    if not m.atlas then return m.path, m.w, m.h end
    local a = m.atlas
    w, h    = cm(w) / 100.0, cm(h) / 100.0
    return Modules.atlasPath(a.def.dir, a.def.id, look.f or "0", w, h, nil, look.form, look.up), w, h
end

local function fitted(m, room)
    if room >= m.h then return m.w, m.h end
    if not m.atlas then return nil end
    local h = down(room, sizeStep)
    return m.w * h / m.h, h
end

-- =============================================================================
-- MAKE
-- =============================================================================

local function row(path, w, h, sill, gap, extra)
    local r = {style = "rect", dir = "left", width = w, height = h, sill = sill, gap = gap, dae = path}
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

local function famOf(ref)
    local n = (ref or ""):lower()
    if n:find("^fac:") then return "facade" end
    if n:find("italy_bld_concrete", 1, true) or n:find("italy_bld_old_concrete", 1, true) then return "plaster" end
    for _, w in ipairs(famWords) do
        for _, k in ipairs(w[2]) do
            if n:find(k, 1, true) then return w[1] end
        end
    end
    return "plaster"
end

local function tinted(fam, ref)
    return fam == "plaster" or fam == "wood" or fam == "concrete" or (ref or ""):find("painted", 1, true) ~= nil
end

local function roofOK(ref, walls)
    for _, w in ipairs(walls) do
        if w == ref then return false end
    end
    local kind, name = ref:match("^(%a+):([%w_%-%.]+)")
    if kind == "mat" then return scenetree.findObject(name) ~= nil end
    if kind == "bat" then return true end
    if kind == "van" then
        for _, k in ipairs(roofWords) do
            if name:lower():find(k, 1, true) then return true end
        end
    end
    return false
end

local function looks(k, r, fam)
    local allowed = famFrames[fam] or famFrames.plaster
    local frames  = {}
    for _, f in ipairs(k.frames) do
        if f == "0" or allowed[f] then frames[#frames + 1] = f end
    end
    local o = {f = pick(r, frames) or "0"}
    if o.f ~= "0" and not plainFams[fam] then
        local form = pick(r, k.forms) or ""
        o.form     = form ~= "" and form or nil
    end
    o.ground = o.f ~= "0" and o.f or famFrame[fam] or "concrete"
    return o
end

local function unitOf(m)
    if m.atlas then return nil end
    local mm = Modules.model(m.path)
    if not mm then return nil end
    return math.max(0.0, math.max(-mm.lo.x, mm.hi.x) - m.w / 2.0)
end

local function sizedWin(m, room, maxW)
    if not m.atlas then
        if m.h > room or m.h < winMinH or (maxW and m.w > maxW) then return nil end
        return m.w, m.h
    end
    local h = (room >= m.h) and m.h or down(room, sizeStep)
    if h < math.max(winMinH, m.h * shrinkMin) then return nil end
    local w = m.w * h / m.h
    if maxW and w > maxW then
        w = down(maxW, sizeStep)
        if w < m.w * shrinkMin then return nil end
    end
    return w, h
end

local function pickWin(k, r, list, H, look, sillLo, sillHi, keep, maxW)
    local tries = {}
    for _, ref in ipairs(list) do tries[#tries + 1] = ref end
    for i = #tries, 2, -1 do
        local j            = math.floor(r() * i) + 1
        tries[i], tries[j] = tries[j], tries[i]
    end
    if keep then table.insert(tries, 1, keep) end
    for _, ref in ipairs(tries) do
        local m = modelOf(ref)
        if m and (m.atlas or unitFams[look.fam]) then
            local sill = between(r, sillLo, sillHi)
            local w, h = sizedWin(m, H - topClear - sill, maxW)
            if w then
                local path, ww, hh = sized(m, w, h, look)
                return {ref = ref, path = path, w = ww, h = hh, sill = C.roundTo(sill, 100), ext = unitOf(m) or 0.0, unit = not m.atlas}
            end
        end
    end
    return nil
end

local function framedWin(win)
    local a = Modules.atlasOf(win.path)
    return not a or a.frame ~= nil or Modules.drawn(win.path)
end

local function winRow(win, extra)
    local out = row(win.path, win.w, win.h, win.sill, minGap, extra)
    out.ext   = win.ext
    return out
end

local function doorRow(k, r, H, at, face, look, list)
    local m = modelOf(pick(r, list or k.doors) or "")
    if not m then return nil end
    local w, h = fitted(m, H - doorClear)
    if not w then return nil end
    local path, ww, hh = sized(m, w, h, {f = look.ground, form = look.form})
    return row(path, ww, hh, 0.02, 0.0, {face = face or "right", at = at, lead = 0.0, tail = 0.0})
end

local function parkRow(k, r, G, W, at, face, through, look, open)
    local list = k.park
    if open then
        list = {}
        for _, ref in ipairs(k.park) do
            local pm = modelOf(ref)
            if pm and pm.atlas and Modules.rolls(pm.path) then list[#list + 1] = ref end
        end
    end
    local m = modelOf(pick(r, list) or "")
    if not m or W < parkMinW then return nil end
    local w, h = m.w, m.h
    local up   = nil
    if m.atlas then
        w = near(between(r, parkW[1], parkW[2]), parkStep)
        h = math.min(down(G - parkTop, parkStep), near(between(r, parkH[1], parkH[2]), parkStep))
        if open then h = math.max(h, math.min(down(G - parkTop, parkStep), parkClear + 0.2)) end
        if h < parkH[1] then return nil end
        if open then
            up = (h - math.min(0.4, h - parkClear)) / h
        elseif Modules.rolls(m.path) then
            local q = r()
            if q < parkOdds[1] then
                up = nil
            elseif q < parkOdds[2] then
                up = near(between(r, 0.1, 0.4), upStep) / h
            elseif h >= parkClear + 0.1 then
                up = (h - math.min(0.4, h - parkClear)) / h
            end
        end
        if up then up = math.max(0.01, math.min(0.95, up)) end
    elseif h > G - parkTop then
        return nil
    end
    local path = sized(m, w, h, {f = look.ground, up = up})
    w, h       = cm(w) / 100.0, cm(h) / 100.0
    local wall = wallValue(pick(r, parkWalls))
    return row(path, w, h, 0.05, 0.0, {face = face or "right", at = at, lead = 0.0, tail = 0.0, park = through and "through" or "hall", depth = (not through) and math.min(parkDeep, W - 1.5) or nil,
                                       inWall = wall, inTop = wall, inFloor = wallValue(parkFloor)})
end

local function newCfg(rows, ends)
    local cfg           = Window.newConfig("rect")
    cfg.floors          = rows
    cfg.faces           = {right = true, left = true, start = ends ~= false, ["end"] = ends ~= false}
    cfg.margin          = rowMargin
    cfg.depth           = 0.3
    cfg.mods.windows.on = #rows > 0
    cfg.mods.doors.on   = #rows > 0
    return cfg
end

local function mod(cfg, key, fields)
    local m = cfg.mods[key]
    m.on    = true
    for a, v in pairs(fields or {}) do m[a] = v end
    return m
end

local function frontOnly(cfg, key, fields, faces)
    local m       = mod(cfg, key, fields)
    m.on, m.faces = false, faces or {right = true}
    return m
end

local function straight(L, W, x, y)
    return {{(x or 0.0) - L / 2.0, y or 0.0, W}, {(x or 0.0) + L / 2.0, y or 0.0, W}}
end

local function arc(L, W, turn)
    local R, out = L / turn, {}
    for i = 0, 4 do
        local a = -turn / 2.0 + turn * i / 4.0
        out[#out + 1] = {R * math.sin(a), R - R * math.cos(a) - (R - R * math.cos(turn / 2.0)) / 2.0, W}
    end
    return out
end

local function bayPlan(r, L, w)
    local n    = (L > 11.0 and r() < 0.6) and 2 or 1
    local deep = between(r, 0.75, 1.05)
    local bw   = math.max(bayMin, math.min(bayMax, L * ((n == 1) and between(r, 0.5, 0.6) or between(r, 0.32, 0.38))))
    bw         = math.min(math.max(bw, w + 2.0 * (deep + bayInset) + 0.1), L / n - 2.0 * edgeMin)
    local c    = (n == 1) and pick(r, {L * 0.42, L * 0.58, L / 2.0}) or L / 4.0 + 0.2
    local list = {{c = c, bw = bw}}
    if n == 2 then list[2] = {c = L - c, bw = bw} end
    local q = r()
    return {list = list, deep = deep, arc = q < 0.15, square = q > 0.85}
end

local function bays(plan, L, H)
    local out = nil
    for _, b in ipairs(plan.list) do
        local e = {lift = 0.0, tall = H, deep = plan.deep, from = b.c - b.bw / 2.0, to = L - b.c - b.bw / 2.0}
        if plan.arc then
            e.bay, e.bulge = "arc", 0.6
        else
            local t            = plan.square and squareTaper or plan.deep
            e.taperA, e.taperB = t, t
        end
        if out then
            out.more = out.more or {}
            out.more[#out.more + 1] = e
        else
            out, e.dae, e.front = e, bandDae, true
        end
    end
    return out
end

local function bayRows(win, plan, L)
    local rows = {}
    local w    = win.w
    local function one(a, b, count)
        local o                                = winRow(win)
        o.face, o.count, o.lead, o.tail, o.gap = "right", count, C.roundTo(math.max(0.0, a - endSlack), 1000), C.roundTo(math.max(0.0, L - b - endSlack), 1000), minGap
        o.len                                  = C.roundTo(L, 1000)
        rows[#rows + 1]                        = o
    end
    local taper = plan.arc and plan.deep * 0.5 or (plan.square and squareTaper or plan.deep)
    local x     = edgeMin
    for _, b in ipairs(plan.list) do
        local f0, f1 = b.c - b.bw / 2.0, b.c + b.bw / 2.0
        if f0 - bayGap - x >= w then one(x, f0 - bayGap, 1) end
        local a0, a1 = f0 + taper + bayInset, f1 - taper - bayInset
        if a1 - a0 >= w then one(a0, a1, (a1 - a0 >= 2.0 * w + winGapMin) and 2 or 1) end
        if not plan.arc and not plan.square and not win.unit and taper * math.sqrt(2.0) >= w + 0.1 then
            for _, sc in ipairs({f0 + taper / 2.0, f1 - taper / 2.0}) do one(sc - w / 2.0 - 0.05, sc + w / 2.0 + 0.05, 1) end
        end
        x = f1 + bayGap
    end
    if L - edgeMin - x >= w then one(x, L - edgeMin, 1) end
    return rows
end

local function tintValue(v, hex)
    local t = (v and hex) and Texture.parse(v) or nil
    if not t then return v end
    t.tint = hex
    return Texture.encode(t)
end

local function painted(v, fields)
    local out = fields or {}
    if v then out.sides, out.top, out.side, out.bottom = true, v, v, v end
    return out
end

local function columns(L, w, ext, r)
    local span = L - 2.0 * edgeMin
    local gap  = math.max(winGapMin, 2.0 * ext + 0.2) + between(r, 0.0, 0.8)
    local n    = math.floor(span / (w + gap) + 1e-9)
    if n < 1 then return nil end
    return {n = n, b = span / n, edge = edgeMin, w = w}
end

local function colRow(win, cols, face)
    local lead                                       = C.roundTo(math.max(0.0, cols.edge + (cols.b - win.w) / 2.0 - endSlack), 1000)
    local out                                        = winRow(win)
    out.gap, out.face, out.count, out.lead, out.tail = C.roundTo(cols.b - win.w, 100), face, cols.n, lead, lead
    out.len                                          = C.roundTo(2.0 * cols.edge + cols.n * cols.b, 1000)
    return out
end

local function colAt(cols, j, w, L)
    local c = cols.edge + (j - 0.5) * cols.b
    return C.roundTo(math.max(0.0, math.min(1.0, (c - w / 2.0) / math.max(0.01, L - w))), 1000)
end

local function clearAt(taken, L, w, at)
    local function ok(x)
        local c = w / 2.0 + (L - w) * x
        for _, t in ipairs(taken) do
            if c + w / 2.0 > t[1] - openGap and c - w / 2.0 < t[2] + openGap then return false end
        end
        return c - w / 2.0 >= edgeMin and c + w / 2.0 <= L - edgeMin
    end
    if ok(at) then return at end
    for k = 1, 40 do
        for _, x in ipairs({at + k * 0.025, at - k * 0.025}) do
            if x >= 0.0 and x <= 1.0 and ok(x) then return C.roundTo(x, 1000) end
        end
    end
    return nil
end

local function placed(p, taken, L, at, exact)
    local a = clearAt(taken, L, p.width, at)
    if not a or (exact and a ~= at) then return nil end
    a       = C.roundTo(a, 1000)
    local c = p.width / 2.0 + (L - p.width) * a
    p.at    = a
    taken[#taken + 1] = {c - p.width / 2.0, c + p.width / 2.0}
    return p
end

local function spanRow(win, face, a, b, L)
    local o                                = winRow(win)
    o.face, o.count, o.lead, o.tail, o.gap = face, 1, C.roundTo(math.max(0.0, a - endSlack), 1000), C.roundTo(math.max(0.0, b - endSlack), 1000), minGap
    o.len                                  = L and C.roundTo(L, 1000) or nil
    return o
end

local function perCol(rows, win, cols, face, taken, L)
    if #taken == 0 then
        rows[#rows + 1] = colRow(win, cols, face)
        return
    end
    for j = 1, cols.n do
        local c0, c1 = cols.edge + (j - 1) * cols.b, cols.edge + j * cols.b
        local x0, x1 = (c0 + c1 - win.w) / 2.0 - win.ext, (c0 + c1 + win.w) / 2.0 + win.ext
        local ok     = true
        for _, t in ipairs(taken) do
            if x1 > t[1] - winGapMin and x0 < t[2] + winGapMin then ok = false end
        end
        if ok then rows[#rows + 1] = spanRow(win, face, c0, L - c1, L) end
    end
end

local function spansOf(rows, L, face)
    local out = {}
    for _, fl in ipairs(rows) do
        if (fl.face or face) == face or (fl.park == "through" and face == "left") then
            local u0, u1 = Window.rowRange(fl, 0.0, L, rowMargin)
            for _, ab in ipairs(Window.rowSpans(fl, u0, u1)) do
                local a, b = u0 + ab[1], u0 + ab[2]
                local win  = not (fl.park or (fl.dae and fl.dae:lower():find("door", 1, true)) or (fl.at ~= nil and (fl.sill or 1.0) <= 0.1))
                out[#out + 1] = {a, b, fl.ext or 0.0, win and (a + b) / 2.0 or nil, win and fl.sill or nil, win and fl.height or nil}
            end
        end
    end
    return out
end

local function freeOf(spans, L, busy)
    local list = {}
    for _, s in ipairs(spans) do list[#list + 1] = {s[1] - s[3] - propPad, s[2] + s[3] + propPad} end
    for _, s in ipairs(busy or {}) do list[#list + 1] = {s[1] - propPad, s[2] + propPad} end
    table.sort(list, function(x, y) return x[1] < y[1] end)
    local out, x = {}, propEdge
    for _, s in ipairs(list) do
        if s[1] > x then out[#out + 1] = {x, s[1]} end
        x = math.max(x, s[2])
    end
    if L - propEdge > x then out[#out + 1] = {x, L - propEdge} end
    return out
end

local function propSize(key, k)
    local own = k and k.models and k.models[key]
    local out = nil
    for _, path in ipairs(own or {Modules.defaults[key]}) do
        local m = Modules.model(path)
        if m then
            out            = out or {w = 0.0, h = 0.0, lo = math.huge, hi = -math.huge}
            out.w, out.h   = math.max(out.w, m.hi.x - m.lo.x), math.max(out.h, m.hi.z - m.lo.z)
            out.lo, out.hi = math.min(out.lo, m.lo.z), math.max(out.hi, m.hi.z)
        end
    end
    return out
end

local function pinAt(list, u, v, z, dae)
    list[#list + 1] = {u = C.roundTo(u, 1000), v = C.roundTo(v, 1000), z = C.roundTo(z, 1000), gen = true, dae = dae}
end

local function lookOf(key, r, k)
    local own = k and k.models and k.models[key]
    if own then return pick(r, own) end
    local l = Modules.pool(key)
    if #l < 2 then return nil end
    local p = pick(r, l)
    return p ~= Modules.defaults[key] and p or nil
end

local function styled(k, key, r, m)
    local own = k.models and k.models[key]
    if own then m.dae = pick(r, own) end
    return m
end

local function addPin(f, key, u, v, z, dae)
    f.mods[key] = f.mods[key] or {only = true, pins = {}}
    local m = f.mods[key]
    m.pins  = m.pins or {}
    pinAt(m.pins, u, v, z, dae)
end

function detail.mix(r, on)
    local f = on.flowers and between(r, 0.25, 0.7) or 0.0
    local a = on.ac and f + (1.0 - f) * between(r, 0.5, 0.85) or f
    return {f, a}
end

local function propsOn(f, r, ctx)
    local H, W, L  = f.H, ctx.W, ctx.L
    local ac, dish = ctx.ac and propSize("ac", ctx.k), ctx.dish and propSize("dish", ctx.k)
    local fl       = ctx.flowers and propSize("flowers", ctx.k)
    local lid      = ctx.lid and ctx.lid[ctx.i + 1]
    local ground   = ctx.i == 1
    local high     = ctx.top and ctx.pitched
    for _, face in ipairs({"right", "left"}) do
        local v     = (face == "right") and -(W / 2.0 + 0.05) or (W / 2.0 + 0.05)
        local spans = spansOf(f.rows, L, face)
        local free  = freeOf(spans, L, face == "right" and ctx.busy or nil)
        local under = not ctx.noUnder[face]
        local function put(key, u, z) addPin(f, key, (face == "right") and u or L - u, v, z, lookOf(key, r, ctx.k)) end
        for _, sp in ipairs(spans) do
            if sp[4] and r() < ctx.density then
                local top  = sp[5] + (sp[6] or 0.0)
                local pick = r()
                local acZ  = ac and not ground and ((under and sp[5] - acGap - ac.h >= ctx.floor and sp[5] - acGap - ac.h)
                             or (not lid and top + acGap + ac.h <= H - propTop and top + acGap)) or nil
                local flOk = fl and (not ground or sp[5] >= propGround)
                if flOk and pick < ctx.mix[1] then
                    put("flowers", sp[4], sp[5] - flowerGap)
                elseif acZ and pick < ctx.mix[2] then
                    put("ac", sp[4], acZ - ac.lo)
                elseif dish and not ground and ctx.dishLeft > 0 and not lid and not high and top + propUnder + dish.h <= H - propLow then
                    put("dish", sp[4], top + propUnder - dish.lo)
                    ctx.dishLeft = ctx.dishLeft - 1
                elseif flOk then
                    put("flowers", sp[4], sp[5] - flowerGap)
                elseif acZ then
                    put("ac", sp[4], acZ - ac.lo)
                end
            end
        end
        if not ground then
            for _, g in ipairs(free) do
                if ac and g[2] - g[1] >= ac.w and r() < ctx.acOdds * 0.5 then
                    put("ac", (g[1] + g[2]) / 2.0, between(r, propLow, math.max(propLow, H - propLow - ac.h)) - ac.lo)
                elseif dish and ctx.dishLeft > 0 and not high and g[2] - g[1] >= dish.w and r() < 0.25 then
                    put("dish", (g[1] + g[2]) / 2.0, between(r, propLow, math.max(propLow, H - propLow - dish.h)) - dish.lo)
                    ctx.dishLeft = ctx.dishLeft - 1
                end
            end
        end
    end
end

local function shorter(rows, L, e)
    local out, Lg, held = {}, L - 2.0 * e, {}
    local function clear(fl, a, b, gap)
        for _, h in ipairs(held) do
            if (not fl.face or not h.face or fl.face == h.face) and a < h.b + gap and b > h.a - gap then return false end
        end
        return true
    end
    for pass = 1, 2 do
        for _, fl in ipairs(rows) do
            if (pass == 1) == (fl.at ~= nil) then
                local u0, u1 = Window.rowRange(fl, 0.0, L, rowMargin)
                for _, ab in ipairs(Window.rowSpans(fl, u0, u1)) do
                    local a, b = u0 + ab[1] - e, u0 + ab[2] - e
                    if fl.at then
                        local w = b - a
                        a       = math.max(edgeMin, math.min(a, Lg - edgeMin - w))
                        b       = a + w
                    end
                    if a >= edgeMin and b <= Lg - edgeMin and clear(fl, a, b, fl.at and openGap or winGapMin) then
                        local o = shallowcopy(fl)
                        if fl.at then
                            o.at            = C.roundTo(a / math.max(0.01, Lg - fl.width), 1000)
                            held[#held + 1] = {face = fl.face, a = a, b = b}
                        else
                            o.count, o.lead, o.tail = 1, C.roundTo(math.max(0.0, a - endSlack), 1000), C.roundTo(math.max(0.0, Lg - b - endSlack), 1000)
                            o.len                   = C.roundTo(Lg, 1000)
                        end
                        out[#out + 1] = o
                    end
                end
            end
        end
    end
    return out
end

local function pillarSpace(r, lens, dae)
    local pw   = Modules.size(dae or Modules.defaults.pillar) or 1.0
    local want = between(r, pw + pillarGap, pillarFar)
    local base = lens[1] - pw
    local n    = math.max(1, math.floor(base / want))
    while n > 1 do
        local sp, ok = base / n, true
        for _, len in ipairs(lens) do
            local run = len - pw
            local m   = math.max(1, math.floor(run / sp + 0.5))
            if run / m - pw < pillarGap then ok = false end
        end
        if ok then return C.roundTo(sp, 100) end
        n = n - 1
    end
    return C.roundTo(math.max(pw + pillarGap, base), 100)
end

local function design(id, r, fit)
    local R    = streams(r)
    local home = kitOf(id)
    id         = variantOf(id, R)
    local k    = kitOf(id)
    if not k or not usable(k) then return nil end
    local refs = {}
    for _, ref in ipairs(k.walls) do
        if wallValue(ref) then refs[#refs + 1] = ref end
    end
    local wref = pick(R.wall, refs)
    if not wref then return nil end
    local wall          = wallValue(wref)
    local fam           = famOf(wref)
    local hi            = tall(k)
    local fc            = not hi and facade(wall)
    local FL, FH, step  = tw.sizes(k, wall, hi)
    local ground, lobby = nil, nil
    if hi then
        local gs = {}
        for _, ref in ipairs(k.ground) do
            local v = wallValue(ref)
            if v and tw.sameH(v, FH) then gs[#gs + 1] = ref end
        end
        local gref = pick(R.wall, gs)
        ground     = gref and wallValue(gref)
        if ground and not facade(ground) then
            ground = tw.plain(k, R.ground, gref) or ground
            lobby  = tw.lobbyPlan(k, R.ground, gref, FH)
        end
    elseif fc then
        local gs = {}
        for _, ref in ipairs(k.ground) do
            local v = wallValue(ref)
            if v and (not facade(v) or tw.sameStep(v, step)) then gs[#gs + 1] = v end
        end
        ground = pick(R.ground, gs)
    end
    if not hi and not fc and tinted(fam, wref) then wall = tintValue(wall, pick(R.color, k.wallColors)) end
    ground      = ground or wall
    local clean = cleanFac(ground)
    local trims = {}
    for _, ref in ipairs(k.trims) do trims[#trims + 1] = wallValue(ref) end
    local accent = (not hi) and tintValue(pick(R.color, trims), pick(R.color, k.accentColors)) or nil
    local street = not hi and R.size() < k.chance.street
    local n      = math.floor(between(R.size, k.floors[1], k.floors[2] + 0.999))
    if fit and fit.floors then n = math.max(1, fit.floors) end
    local H = hi and FH or C.roundTo(between(R.size, k.floor[1], k.floor[2]), 10)
    if fc then H = FH end
    local capL, capW = caps(fit)
    local L          = within(R.size, street and k.front or k.length, capL)
    local W          = within(R.size, k.width, capW)
    if not (L and W) then return nil end
    if hi then
        L = math.max(1, math.floor(L / FL + 0.5)) * FL
        W = math.max(2, math.floor(W / (2.0 * FH) + 0.5)) * 2.0 * FH
        if capL then L = math.min(L, down(capL, FL)) end
        if capW then W = math.min(W, down(capW, 2.0 * FH)) end
        if L < FL or W < 4.0 * FH then return nil end
    elseif fc then
        L = math.max(1, math.floor(L / step + 0.5)) * step
        W = math.max(1, math.floor(W / step + 0.5)) * step
        if capL then L = math.min(L, down(capL, step)) end
        if capW then W = math.min(W, down(capW, step)) end
        if L < step or W < step then return nil end
    else
        L, W = C.roundTo(L, 10), C.roundTo(W, 10)
        if capL then L = math.min(L, down(capL, 0.1)) end
        if capW then W = math.min(W, down(capW, 0.1)) end
    end
    local lot = fit and fit.lot
    if lot then L, W = fit.L, fit.W end
    local shop = R.size() < k.chance.shop and not fc
    local G    = (shop and not hi) and math.max(H, C.roundTo(between(R.size, 3.6, 4.2), 10)) or H
    if fc and facade(ground) then G = select(2, tw.dims(ground)) end
    local roundOn = not hi and not fc and not street and n <= 6 and R.shape() < k.chance.round
    if lot then roundOn = false end
    local nodes = roundOn and arc(L, W, math.rad(between(R.shape, 40, 90))) or straight(L, W)
    local cn    = (not roundOn) and fit and fit.corner or nil
    local loop  = hi and tw.loop(R.shape, math.min(math.max(L, W), capL or math.huge, capW or math.huge), FL, FH) or nil
    if lot then loop = nil end
    nodes      = loop or nodes
    local look = looks(k, R.look, fam)
    look.fam   = fam
    local pil  = nil
    if not hi and not fc and not roundOn and n >= 2 then
        local q = R.shape()
        if q < k.chance.narrow then pil = "narrow" elseif q < k.chance.narrow + k.chance.short then pil = "short" end
    end
    if lot and not fit.ends then pil = (fit.flat and pil) and "narrow" or nil end
    pil      = tw.pillar(fit, k, pil, n >= 2 and not hi and not fc)
    local on = {}
    for _, key in ipairs(extraKeys) do on[key] = R.extras() < k.extras[key] end
    local odds = (k.chance.rich + k.chance.plain > 0 or not home) and k.chance or home.chance
    local tier = R.detail()
    tier       = (tier < odds.rich and "rich") or (tier < odds.rich + odds.plain and "plain") or nil
    if tier == "rich" then
        for _, key in ipairs(detail.keys) do on[key] = true end
        on.french = on.french or R.detail() < detail.french
    elseif tier == "plain" then
        on.ac, on.dish, on.flowers = false, false, false
    elseif odds.plain > 0 then
        on.flowers = true
        if not (on.ac or on.dish) then on[pick(R.detail, {"ac", "dish"})] = true end
    end
    local roofs = {}
    for _, s in ipairs(k.roofs) do
        local hipped = s == "hip" or s == "mansard"
        if s == "flat" or (not roundOn and not hi and (s ~= "hip" or not street)) or (hi and not loop and hipped) then roofs[#roofs + 1] = s end
    end
    local roof = pick(R.roof, roofs) or "flat"
    local mats = {}
    for _, ref in ipairs(k.roofMats) do
        if roofOK(ref, k.walls) then mats[#mats + 1] = wallValue(ref) end
    end
    local rmat = pick(R.roof, mats)
    if roof ~= "flat" and not rmat then roof = "flat" end
    local win    = (#k.windows > 0 and not hi and not fc) and pickWin(k, R.win, k.windows, H, look, sillMin, sillMax) or nil
    local cols   = (win and not roundOn) and columns(L, win.w, win.ext, R.win) or nil
    local fq     = (cols or lot) and R.win() or nil
    local free   = cols and fq > colOdds
    local bayOn  = (not lot or fit.flat) and not hi and not roundOn and n >= 3 and L >= 6.0 and win and not win.unit and R.bays() < k.chance.bays
    local plan   = bayOn and bayPlan(R.bays, L, win.w) or nil
    local french = ((cols or (lot and win)) and on.french and #k.french > 0) and pickWin(k, R.win, k.french, H, look, frenchSill, frenchSill) or nil
    if french and (french.h < win.h or (cols and french.w + 2.0 * french.ext > cols.b - winGapMin)) then french = nil end
    local longBalc = french and R.balcony() < detail.long
    local arched   = nil
    if (cols or (lot and win)) and on.arch and #k.arched > 0 and n >= 2 then
        local al = shallowcopy(look)
        al.f     = (look.f ~= "0") and look.f or famFrame[fam] or "stone"
        arched   = pickWin(k, R.win, k.arched, H, al, win.sill, win.sill)
        if arched and cols and arched.w > cols.b - winGapMin then arched = nil end
    end
    local other = nil
    if win and R.win() < familyOdds then
        other = pickWin(k, R.win, k.windows, H, look, sillMin, sillMax)
        if other and (other.w > win.w or win.w - other.w > 0.15 or other.ext > win.ext) then other = nil end
    end
    local sink    = (R.win() < sinkOdds) and C.roundTo(between(R.win, 0.1, sinkMax), 100) or nil
    local courses = (fam ~= "wood" and not hi and not fc) and ((look.form and "all") or (on.course and "first")) or nil
    local corner  = (on.corner and not hi and not fc) and true or nil
    local floors  = {}
    local rich    = tier == "rich"
    local plainF  = not hi and not fc
    local ctx     = {W = W, L = L, ac = on.ac and plainF and not lot, dish = on.dish and plainF and not lot, flowers = on.flowers and plainF and not lot,
                     dishLeft = (rich and 2 or 1) + math.floor(R.props() * 3), acOdds = rich and between(R.props, 0.5, 0.8) or between(R.props, 0.3, 0.6),
                     density = rich and between(R.props, 0.9, 1.0) or between(R.props, 0.65, 0.85), mix = detail.mix(R.props, on),
                     shade = (tier == "plain" and 0.0) or (rich and detail.shade[2]) or detail.shade[1],
                     pitched = roof ~= "flat", noUnder = {}, k = k}
    ctx.lid = {}
    for j = 2, n do ctx.lid[j] = french ~= nil and not (j == n and (arched or other)) end
    local function face(w, front)
        if not cols then return {winRow(front or w)} end
        local c  = cols
        local fw = front or w
        if free then
            local cw = columns(L, math.max(w.w, fw.w), math.max(w.ext, fw.ext), R.win)
            if cw then c = cw end
        end
        return {colRow(front or w, c, "right"), colRow(w, c, "left")}
    end
    local busy           = {}
    local cnCols         = nil
    local gwOut, gwinOut = nil, nil
    for i = 1, n do
        local f     = {H = (i == 1) and G or H, wall = (i == 1) and ground or wall, rows = {}, mods = {}}
        ctx.noUnder = {}
        local up    = (i == n and arched) or (i > 1 and french) or (i == n and other) or win
        if i == 1 then
            local doorJ  = cols and pick(R.ground, {math.ceil(cols.n / 2.0), 1, cols.n}) or nil
            local doorAt = pick(R.ground, {0.5, 0.25, 0.75})
            local hall   = (k.hollow or 0) > 0
            local parkOn = #k.park > 0 and R.ground() < (hall and 1.0 or k.chance.parking) and (hall or (not roundOn and not fc and pil ~= "narrow" and not (cn and cn.door))) and W >= parkMinW
            local taken  = {right = {}, left = {}}
            if cn then taken[cn.face] = {} end
            if parkOn or tw.sideDoor(fit) then
                doorAt = pick(R.ground, {0.12, 0.88})
                if hall and fit and fit.high then doorAt = fit.near end
                doorJ = cols and ((doorAt < 0.5) and 1 or cols.n) or nil
            end
            local side = (cn and cn.door) and cn.face or "right"
            local door = doorRow(k, R.ground, f.H, (side == "right") and doorAt or C.roundTo(between(R.corner, 0.3, 0.7), 1000), side, look)
            if door and doorJ and side == "right" then door.at, door.lead, door.tail = colAt(cols, doorJ, door.width, L), 0.0, 0.0 end
            if door and fc and side == "right" and door.width < step and L > door.width then
                local c                       = door.width / 2.0 + (L - door.width) * door.at
                local j                       = math.max(1, math.min(math.floor(L / step + 0.5), math.floor(c / step) + 1))
                door.at, door.lead, door.tail = ((j - 0.5) * step - door.width / 2.0) / (L - door.width), 0.0, 0.0
            end
            if door then
                f.rows[#f.rows + 1] = door
                local len = (side == "right") and L or W
                local c   = door.width / 2.0 + (len - door.width) * door.at
                taken[side][#taken[side] + 1] = {c - door.width / 2.0, c + door.width / 2.0}
            end
            if parkOn then
                local through = R.ground() < k.chance.through and not hall
                local faceP   = "right"
                local q       = R.ground()
                if q < 0.2 then faceP = "left" elseif q < 0.3 and not street and not cn then faceP = pick(R.ground, {"start", "end"}) end
                if hall then faceP = "right" end
                local at = (doorAt < 0.5) and between(R.ground, 0.45, 0.75) or between(R.ground, 0.25, 0.55)
                if hall and fit and fit.high then at = fit.high end
                local p = parkRow(k, R.ground, f.H, W, at, faceP, through and faceP == "right", look, hall)
                if p and taken[faceP] then p = placed(p, taken[faceP], L, at) end
                if not p and hall then
                    for _, try in ipairs({{"right", 0.5}, {"right", 0.25}, {"right", 0.75}}) do
                        p = parkRow(k, R.ground, f.H, W, try[2], try[1], false, look, hall)
                        p = p and placed(p, taken[try[1]], L, try[2])
                        if p then faceP = try[1] break end
                    end
                end
                if p and p.park == "through" then taken.left[#taken.left + 1] = taken.right[#taken.right] end
                if p then
                    f.rows[#f.rows + 1] = p
                    local room = math.floor(L / parkPer) * 2
                    if faceP == "right" and room >= 2 and R.ground() < 0.4 then
                        local p2 = parkRow(k, R.ground, f.H, W, p.at, "right", false, look, hall)
                        if p2 then
                            local c  = p.width / 2.0 + (L - p.width) * p.at
                            local d2 = (p.width + p2.width) / 2.0 + winGapMin
                            local c2 = (p.at < 0.5) and c + d2 or c - d2
                            local a2 = (c2 - p2.width / 2.0) / math.max(0.01, L - p2.width)
                            p2       = (a2 >= 0.0 and a2 <= 1.0) and placed(p2, taken.right, L, a2, true) or nil
                            if p2 then f.rows[#f.rows + 1] = p2 end
                        end
                    end
                    if R.ground() < 0.15 then
                        local other2 = (faceP == "right") and "left" or "right"
                        local p3     = parkRow(k, R.ground, f.H, W, between(R.ground, 0.3, 0.7), other2, false, look)
                        p3           = p3 and placed(p3, taken[other2], L, p3.at)
                        if p3 then f.rows[#f.rows + 1] = p3 end
                    end
                end
            end
            if not hi then
                local gl = shallowcopy(look)
                gl.f     = look.ground
                local gw = nil
                if shop and #k.shop > 0 then gw = pickWin(k, R.ground, k.shop, f.H, gl, 0.3, 0.5, nil, cols and (cols.b - shopPost) or nil) end
                local gwin = win and (pickWin(k, R.ground, {win.ref}, f.H, gl, win.sill, win.sill) or pickWin(k, R.ground, k.windows, f.H, gl, sillMin, sillMax)) or nil
                if gwin and cols and gwin.w + 2.0 * gwin.ext > cols.b - winGapMin then gwin = nil end
                gw             = gw or gwin
                gwOut, gwinOut = gw, gwin
                if gw and cols then
                    perCol(f.rows, gw, cols, "right", taken.right, L)
                    if gwin then perCol(f.rows, gwin, cols, "left", taken.left, L) end
                elseif gw then
                    f.rows[#f.rows + 1] = winRow(gw)
                end
                if cn and gw and cols then
                    local cc = columns(W, gw.w, gw.ext, R.corner)
                    if cc then perCol(f.rows, gw, cc, cn.face, taken[cn.face], W) end
                end
                if sink then
                    for _, fl in ipairs(f.rows) do
                        if not fl.at then fl.sink = sink end
                    end
                end
                for _, t in ipairs(taken.right) do busy[#busy + 1] = t end
            end
            if on.awning and shop then f.mods.awning = styled(k, "awning", R.ground, {front = true}) end
            if on.plinth and plainF then
                local bv = {}
                for _, ref in ipairs(k.bases) do
                    if famOf(ref) ~= fam then bv[#bv + 1] = wallValue(ref) end
                end
                local b = pick(R.ground, bv)
                if b then f.mods.plinth = painted(b, {dae = bandDae, size = C.roundTo(between(R.ground, 1.0, 3.0), 10)}) end
            end
            if clean then
                local keep = {}
                for _, fl in ipairs(f.rows) do
                    if fl.park and (k.hollow or 0) > 0 then keep[#keep + 1] = fl end
                end
                f.rows, f.mods = keep, {}
            end
        elseif up and not hi then
            local by   = bayOn and (i < n or roof == "flat")
            local list = face(up == other and other or win, up)
            if by then
                list = bayRows(win, plan, L)
                if cols then list[#list + 1] = colRow(win, cols, "left") end
                ctx.noUnder.right = true
            else
                ctx.noUnder.right = up == french
            end
            if sink then
                for _, fl in ipairs(list) do fl.sink = sink end
            end
            for _, w in ipairs(list) do f.rows[#f.rows + 1] = w end
            if cn and cols then
                if cnCols == nil then cnCols = columns(W, win.w, win.ext, R.corner) or false end
                if cnCols then f.rows[#f.rows + 1] = colRow(win, cnCols, cn.face) end
            end
            if up == french and not by then
                local jul  = R.props() < 0.4
                local wide = french.w + 2.0 * french.ext + (jul and 0.1 or between(R.props, 0.5, 1.0))
                if longBalc then wide = (cols and cols.b or L) + detail.pad end
                f.mods.balcony = styled(k, "balcony", R.props, {front = true, every = 1, wide = C.roundTo(wide, 100)})
            end
            if by then
                f.mods.course = painted(wall, bays(plan, L, H))
                for _, b in ipairs(plan.list) do busy[#busy + 1] = {b.c - b.bw / 2.0, b.c + b.bw / 2.0} end
            elseif (courses == "all" or (courses == "first" and i == 2)) then
                f.mods.course = painted(accent)
            end
        end
        if not hi and corner then f.mods.corner = painted(accent, {dae = flatCorner}) end
        if plainF and i > 1 and up ~= french and ctx.shade > 0 and R.props() < ctx.shade and (i < n or roof == "flat") then f.mods.awning = styled(k, "awning", R.props, {front = true, every = pick(R.props, {1, 2, 3})}) end
        if not hi then
            ctx.i, ctx.top, ctx.busy = i, i == n, busy
            ctx.floor                = (floors[i - 1] and floors[i - 1].mods.course) and propBand or propFloor
            propsOn(f, R.props, ctx)
            if on.corbel and i > 1 and not fc then f.mods.corbel = styled(k, "corbel", R.props, {}) end
        end
        if i == n then
            if roof == "flat" then
                local drop = (on.pots and on.roofborder) and ((R.props() < detail.potsOver) and "roofborder" or "pots") or nil
                for _, key in ipairs({"roofborder", "roofac", "roofdish", "roofsolar", "pipe", "pots"}) do
                    if on[key] and key ~= drop then f.mods[key] = (key == "roofborder") and painted(accent) or (key == "roofsolar") and {count = math.max(1, math.min(8, math.floor(math.max(L, W) / detail.rack)))} or {}
                        if key ~= "roofborder" then styled(k, key, R.props, f.mods[key]) end
                    end
                end
            else
                local pitch = between(R.roof, math.max(5.0, k.pitch[1]), math.max(5.0, k.pitch[2]))
                if roof == "shed" then pitch = math.min(pitch, shedMax, math.deg(math.atan(shedRise / math.max(1.0, W)))) end
                f.mods.roof = {shape = roof, pitch = C.roundTo(pitch, 1), over = C.roundTo(between(R.roof, 0.2, 0.6), 100), mat = rmat, gwall = fc and tw.gable(wall, wref) or nil}
                if on.gutter then f.mods.gutter = {} end
                if on.pipe then f.mods.pipe = styled(k, "pipe", R.props, {}) end
            end
        end
        floors[#floors + 1] = f
    end
    local pilCut, pilEnd = nil, nil
    if pil == "narrow" then
        local cut = C.roundTo(math.min(between(R.shape, pillarCut[1], pillarCut[2]), W * 0.4), 10)
        pilCut    = cut
        floors[1].nodes = straight(L, W - cut, 0.0, cut / 2.0)
    elseif pil == "short" then
        local e    = C.roundTo(math.min(between(R.shape, pillarCut[1], pillarCut[2]), L * 0.25), 10)
        local rows = shorter(floors[1].rows, L, e)
        local door = false
        for _, fl in ipairs(rows) do door = door or fl.at ~= nil end
        if door then
            floors[1].nodes, floors[1].rows = straight(L - 2.0 * e, W), rows
            pilEnd                          = e
        else
            pil = nil
        end
    end
    if pil then
        floors[2].free = true
        floors[2].mods.pillar       = styled(k, "pillar", R.shape, {})
        floors[2].mods.pillar.space = pillarSpace(R.shape, {L, W}, floors[2].mods.pillar.dae)
    end
    local facs = {}
    for _, ref in ipairs(refs) do
        local v = wallValue(ref)
        if hi and facade(v) and tw.sameH(v, FH) then facs[#facs + 1] = v end
    end
    return {kid = id, fixed = fit and fit.floors ~= nil, k = k, R = R, loop = loop ~= nil, capL = capL, capW = capW, n = n, H = H, G = G, L = L, W = W, hi = hi, fc = fc or nil, FL = FL, FH = FH, step = step, nodes = nodes, floors = floors, wall = wall, wref = wref, fam = fam, ground = ground, look = look, win = win,
            roof = roof, round = roundOn, street = street, cols = cols, accent = accent, plan = plan, walk = wallValue("van:m_gm_concrete_plain"), pil = pil,
            facs = facs, lobby = lobby, on = on, corner = cn, french = french, arched = arched, other = other, sink = sink, gw = gwOut, gwin = gwinOut, shop = shop, pilCut = pilCut, pilEnd = pilEnd, ctx = ctx}
end

local function wingPlan(d, r)
    local k          = d.k
    local wn         = math.max(k.floors[1], math.min(k.floors[2], math.floor(between(r, 1, d.n + 2.999))))
    local q          = r()
    local side       = (q < 0.6) and "back" or "front"
    local wl         = C.roundTo(between(r, 0.35, 0.6) * d.L, 10)
    local ww         = C.roundTo(between(r, 0.4, 0.7) * d.W, 10)
    local wall, look = d.wall, d.look
    if r() < 0.5 then
        local ref = pick(r, k.walls)
        local v   = ref and wallValue(ref)
        if v and not facade(v) then
            local fam = famOf(ref)
            wall      = tinted(fam, ref) and tintValue(v, pick(r, k.wallColors)) or v
            look      = looks(k, r, fam)
            look.fam  = fam
        end
    end
    local win  = (#k.windows > 0) and pickWin(k, r, k.windows, d.H, look, sillMin, sillMax, (look == d.look and d.win) and d.win.ref or nil) or nil
    local cols = win and columns(wl, win.w, win.ext, r) or nil
    if not cols or (wn > d.n and (wl < wingTall or ww < wingTall)) then return nil end
    local main = d.n >= 2 and d.floors[2].mods.course
    local band = (main and main.top) or d.accent
    band       = (d.n >= 2 and wn >= 2) and band or nil
    local wf   = {}
    local top  = d.floors[d.n].mods.roof
    for i = 1, wn do
        local g  = {H = (i == 1) and d.G or d.H, wall = wall, rows = {}, mods = {}}
        local gw = win
        if i == 1 then
            local gl = shallowcopy(look)
            gl.f     = look.ground
            gw       = pickWin(k, r, {win.ref}, g.H, gl, win.sill, win.sill) or win
            if not framedWin(gw) then gw = nil end
        end
        if gw then g.rows[1], g.rows[2] = colRow(gw, cols, "right"), colRow(gw, cols, "left") end
        if i == 2 and band then g.mods.course = painted(band) end
        if i == wn then
            if top and wn <= d.n then g.mods.roof = {shape = top.shape, pitch = top.pitch, over = top.over, mat = top.mat} else g.mods.roofborder = painted(d.accent) end
        end
        wf[#wf + 1] = g
    end
    if band and not main then d.floors[2].mods.course = painted(band) end
    local s    = (r() < 0.5) and -1.0 or 1.0
    local x, y = s * (d.L - wl) / 2.0, d.W / 2.0 + ww / 2.0 + wingGap
    if side == "front" then y = -y end
    local cn = d.corner
    if cn and (cn.face == "end") == (s > 0) then
        local c = columns(ww, win.w, win.ext, d.R.corner)
        for _, g in ipairs(c and wf or {}) do g.rows[#g.rows + 1] = colRow(win, c, cn.face) end
    end
    return {nodes = straight(wl, ww, x, y), floors = wf, walk = d.walk}
end

local function other(r, list, not1, not2)
    local pool = {}
    for _, v in ipairs(list) do
        if v ~= not1 and v ~= not2 then pool[#pool + 1] = v end
    end
    return pick(r, pool) or not1
end

function tw.loop(r, size, FL, FH)
    local q    = r()
    local kind = (q < tw.ring and "ring") or (q < tw.ring + tw.hex and "hex") or nil
    if not kind then return nil end
    local room = size - tw.ringWall
    local seg, rad
    if kind == "hex" then
        seg = 6
        rad = (room >= 2.0 * FL) and FL or 2.0 * FH
        if 2.0 * rad > room then return nil end
    else
        seg        = tw.ringSeg
        local half = math.sin(math.pi / seg)
        local k    = math.floor(room * seg * half / FL + 1e-9)
        if k < 3 then return nil end
        rad = FL * k / (2.0 * seg * half)
    end
    local out = {}
    for i = 0, seg - 1 do
        local a       = 2.0 * math.pi * i / seg
        out[#out + 1] = {rad * math.cos(a), rad * math.sin(a), tw.ringWall}
    end
    out[#out + 1] = {out[1][1], out[1][2], tw.ringWall}
    return out
end

function tw.plain(k, r, ref)
    local v = ref and wallValue(ref)
    if v and not facade(v) and tinted(famOf(ref), ref) and #k.wallColors > 0 and r() < 0.75 then v = tintValue(v, pick(r, k.wallColors)) end
    return v
end

function tw.trim(k, r)
    local refs = {}
    for _, ref in ipairs(k.trims) do
        if wallValue(ref) then refs[#refs + 1] = ref end
    end
    local v = wallValue(pick(r, refs) or "van:stucco1_white")
    if v and #k.accentColors > 0 and r() < 0.5 then v = tintValue(v, pick(r, k.accentColors)) end
    return v
end

function tw.modTier(k, r, wall, ref, list, look, H, fh)
    if not wall or #list == 0 then return nil end
    look      = look or looks(k, r, famOf(ref))
    look.fam  = look.fam or famOf(ref)
    local win = pickWin(k, r, list, H or fh or facadeH, look, sillMin, sillMax)
    if not win then return nil end
    return {wall = wall, win = win, cols = {}, H = H, split = pick(r, {1, 1, 2, 3})}
end

function tw.lobbyPlan(k, r, ref, FH)
    local fam  = famOf(ref)
    local look = looks(k, r, fam)
    look.fam   = fam
    look.f     = look.ground
    local list = (#k.arched > 0 and r() < tw.lobbyArch) and k.arched or k.windows
    local win  = pickWin(k, r, list, FH, look, tw.lobbySill[1], tw.lobbySill[2]) or pickWin(k, r, k.windows, FH, look, tw.lobbySill[1], tw.lobbySill[2])
    if not win then return nil end
    local bv = {}
    for _, b in ipairs(k.bases) do
        if b ~= ref then bv[#bv + 1] = wallValue(b) end
    end
    local b = (r() < tw.plinth) and pick(r, bv) or nil
    return {win = win, plinth = b and painted(b, {dae = bandDae, size = C.roundTo(between(r, 1.0, 3.0), 10)}) or nil}
end

function tw.lobbyRows(rows, lb, L, W, r, blank, cnFace)
    local taken = {right = {}, left = {}, start = {}, ["end"] = {}}
    local len   = {right = L, left = L, start = W, ["end"] = W}
    local out   = {}
    for _, fl in ipairs(rows) do
        if fl.at then
            out[#out + 1] = fl
            local face = fl.face or "right"
            local c    = fl.width / 2.0 + (len[face] - fl.width) * fl.at
            local span = {c - fl.width / 2.0, c + fl.width / 2.0}
            taken[face][#taken[face] + 1] = span
            if fl.park == "through" then taken.left[#taken.left + 1] = span end
        end
    end
    local win  = lb.win
    local ends = #taken.start + #taken["end"] > 0
    local c    = columns(L, win.w, win.ext, r)
    for _, face in ipairs({"right", "left"}) do
        if c and not blank[face] then perCol(out, win, c, face, taken[face], L) end
    end
    local ce = (not ends or cnFace) and columns(W, win.w, win.ext, r)
    for _, face in ipairs({"start", "end"}) do
        if ce and not blank[face] then
            if face == cnFace then
                perCol(out, win, ce, face, taken[face], W)
            elseif not ends then
                out[#out + 1] = colRow(win, ce, face)
            end
        end
    end
    return out
end

function tw.facTier(v)
    local t = v and Texture.parse(v)
    return t and {wall = v, bays = t.bays or 1, u = tw.dims(v)} or nil
end

function tw.faces(blank, ends)
    return {right = not blank.right, left = not blank.left, start = ends and not blank.start, ["end"] = ends and not blank["end"]}
end

function tw.rows(t, L, W, r, blank)
    local out = {}
    for _, fc in ipairs({{"right", L}, {"left", L}, {"start", W}, {"end", W}}) do
        if not blank[fc[1]] then
            local win = (fc[1] == "right" and t.french) or t.win
            local key = (win == t.win) and fc[2] or ("f" .. fc[2])
            local c   = t.cols[key]
            if c == nil then
                c = columns(fc[2], win.w, win.ext, r) or false
                t.cols[key] = c
            end
            if c then out[#out + 1] = colRow(win, c, fc[1]) end
        end
    end
    return out
end

function tw.divs(t, p, r)
    local pl = p.pil
    if not t.kk then
        local ks = {}
        for kk = 1, t.bays do
            if t.bays % kk == 0 and t.u * kk / t.bays >= tw.divMin then ks[#ks + 1] = kk end
        end
        t.kk = pick(r, ks) or t.bays
    end
    local sp = C.roundTo(t.u * t.kk / t.bays, 1000)
    return painted(p.trim, {dae = pl.dae, wide = pl.wide, faces = tw.faces(p.blank, false), more = {{from = C.roundTo(sp - pl.wide / 2.0, 1000), space = sp, count = tw.count}}})
end

function tw.plan(d, r)
    local k, n = d.k, d.n
    local p    = {trim = tw.trim(k, r), blank = {}, tier = {}, band = {}, extras = {}}
    for _, key in ipairs({"roofac", "roofdish", "roofsolar", "pipe", "pots"}) do p.extras[key] = d.floors[#d.floors].mods[key] end
    local facs, wall, wref = d.facs, d.wall, d.wref
    if d.cut then
        local plain = {}
        for _, ref in ipairs(k.walls) do
            local v = wallValue(ref)
            if v and not facade(v) then plain[#plain + 1] = ref end
        end
        if #plain > 0 then
            wref       = pick(r, plain)
            facs, wall = {}, wallValue(wref)
        end
    end
    local grid  = not facade(wall) and #facs > 0 and (r() < tw.grid or d.L > 3.0 * d.FL)
    local shaft = (facade(wall) and tw.facTier(wall)) or ((grid or d.loop) and #facs > 0 and tw.facTier(pick(r, facs)))
                  or tw.modTier(k, r, tw.plain(k, r, wref), wref, k.windows, (wref == d.wref) and d.look or nil, nil, d.FH)
    if not shaft then shaft = tw.facTier(pick(r, facs) or tw.blankFor(d) or d.wall) end
    if shaft.win and not d.fixed then n = math.min(n, tw.modMax) end
    local nb        = math.min(pick(r, tw.base), math.max(1, n - 3))
    local nt        = math.max(0, math.min(pick(r, tw.top), n - nb - 2))
    local base, top = shaft, shaft
    local q         = r()
    if nb >= 2 and q < 0.45 and #k.bases > 0 then
        local ref  = pick(r, k.bases)
        local list = (#k.arched > 0 and r() < 0.5) and k.arched or k.windows
        base       = tw.modTier(k, r, tw.plain(k, r, ref), ref, list, nil, C.roundTo(between(r, tw.tall[1], tw.tall[2]), 10)) or shaft
    elseif nb >= 2 and q < 0.75 and #facs > 1 then
        base = tw.facTier(other(r, facs, shaft.wall))
    end
    q = r()
    if nt > 0 and q < 0.4 and #facs > 1 then
        top = tw.facTier(other(r, facs, shaft.wall, base.wall))
    elseif nt > 0 and q < 0.7 then
        local refs = {}
        for _, ref in ipairs(k.trims) do refs[#refs + 1] = ref end
        for _, ref in ipairs(k.bases) do refs[#refs + 1] = ref end
        local ref = pick(r, refs)
        top       = tw.modTier(k, r, tw.plain(k, r, ref), ref, k.windows, nil, nil, d.FH) or shaft
    end
    if d.on.balcony and #k.french > 0 and (shaft.win or base.win or top.win) then
        local fr = pickWin(k, r, k.french, d.FH, d.look, frenchSill, frenchSill)
        if fr then
            for _, t in ipairs({shaft, base, top}) do
                if t.win then t.french = fr end
            end
            p.balcony = styled(k, "balcony", r, {front = true, every = pick(r, {1, 1, 2}), wide = C.roundTo(fr.w + 2.0 * fr.ext + between(r, 0.5, 1.0), 100)})
        end
    end
    local mid, cut = shaft, nil
    if not shaft.win and n - nb - nt >= 6 and #facs > 1 and r() < 0.25 then
        cut = nb + math.floor((n - nb - nt) * between(r, 0.35, 0.65)) + 1
        mid = tw.facTier(other(r, facs, shaft.wall))
    end
    for i = 2, n do
        p.tier[i] = (i <= nb and base) or (i > n - nt and top) or ((cut and i >= cut) and mid) or shaft
    end
    p.bandDae  = pick(r, tw.course)
    p.bandSize = C.roundTo((p.bandDae == bandDae) and between(r, 1.0, 2.5) or between(r, 0.8, 1.3), 100)
    p.band[nb + 1] = r() < ((nb >= 2) and 0.85 or 0.5)
    if nt > 0 then p.band[n - nt + 1] = r() < 0.75 end
    if cut then p.band[cut] = r() < 0.8 end
    if r() < 0.25 then
        local every = pick(r, {2, 3, 4})
        for i = nb + 2, n - nt do
            if (i - nb - 1) % every == 0 then p.band[i] = true end
        end
    end
    if r() < 0.45 then
        local dae = pick(r, tw.pilaster)
        p.pil     = {dae = dae, wide = C.roundTo(between(r, 0.35, 0.7), 100)}
    elseif r() < 0.6 then
        p.corner = pick(r, tw.corner)
    end
    if grid then
        local g = pick(r, tw.grids)
        if g == "ribbons" then
            p.pil = nil
        elseif not p.pil then
            p.pil = {dae = pick(r, tw.pilaster), wide = C.roundTo(between(r, 0.35, 0.7), 100)}
        end
        if g ~= "columns" then
            local every           = pick(r, {1, 1, 2})
            p.bandDae, p.bandSize = bandDae, C.roundTo(between(r, 1.0, 2.5), 100)
            for i = nb + 2, n - nt do
                if (i - nb - 1) % every == 0 then p.band[i] = true end
            end
        end
    end
    q = r()
    if q < 0.25 then
        p.blank = {start = true, ["end"] = true}
    elseif q < 0.35 then
        p.blank = {left = true, start = true, ["end"] = true}
    end
    if d.corner then p.blank[d.corner.face] = nil end
    local bref  = pick(r, k.bases)
    p.blankWall = (r() < 0.5 and bref) and tw.plain(k, r, bref) or tw.blankFor(d) or p.trim
    local cdae  = pick(r, tw.cornice)
    p.cornice   = {dae = cdae, size = C.roundTo((cdae == bandDae) and between(r, 1.5, 3.5) or between(r, 0.8, 1.4), 100)}
    q           = r()
    local sb    = k.chance.setback
    if n >= 6 and q < sb then
        p.mass = "setback"
    elseif n >= 5 and nb >= 2 and q < sb + tw.podium and (not d.capL or d.L + d.FL <= d.capL) and (not d.capW or d.W + 2.0 * d.FH <= d.capW) then
        p.mass = "podium"
    elseif n >= 8 and d.L >= 2.0 * d.FL and d.W >= 6.0 * d.FH and q < sb + tw.podium + tw.stepped then
        p.mass = "stepped"
    elseif r() < k.chance.wing then
        local m = d.L / d.FL
        p.mass  = pick(r, (m >= 3) and {"L", "L", "U", "T"} or (m >= 2) and {"L"} or {"box"})
    else
        p.mass = "box"
    end
    p.pent    = r() < tw.pent
    p.n, p.nb = n, nb
    local tr  = d.floors[#d.floors].mods.roof
    if tr and (nt > 0 and top or shaft).win and not d.loop then
        p.roof, p.pent, p.extras = tr, false, {}
    end
    if d.loop then
        local flat = shaft.win and tw.facTier(pick(r, facs) or tw.blankFor(d) or d.wall) or shaft
        for i = 2, n do
            if p.tier[i].win then p.tier[i] = flat end
        end
        p.mass, p.pil, p.corner, p.blank, p.pent, p.extras = "box", nil, nil, {}, false, {}
        p.bandDae, p.bandSize                              = bandDae, C.roundTo(between(r, 1.0, 2.5), 100)
        p.cornice                                          = {dae = bandDae, size = C.roundTo(between(r, 1.5, 3.5), 100)}
    end
    return p
end

function tw.floor(d, p, i, L, W, r, main)
    local t = p.tier[i]
    local f = nil
    if i == 1 then
        f = main and d.floors[1] or {H = d.G, wall = d.ground, rows = {}, mods = {}}
        if d.lobby and not d.loop then
            f      = shallowcopy(f)
            f.mods = shallowcopy(f.mods)
            f.rows = tw.lobbyRows(f.rows, d.lobby, L, W, r, p.blank, d.corner and d.corner.face)
            if d.lobby.plinth then f.mods.plinth = d.lobby.plinth end
        end
    else
        f = {H = t.H or d.FH, wall = t.wall, rows = t.win and tw.rows(t, L, W, r, p.blank) or {}, mods = {}}
        if p.pil and t.win then
            f.mods.pilaster = painted(p.trim, {dae = p.pil.dae, wide = p.pil.wide, split = t.split, faces = tw.faces(p.blank, true)})
        elseif p.pil then
            f.mods.pilaster = tw.divs(t, p, r)
        end
        if p.band[i] then f.mods.course = painted(p.trim, {dae = p.bandDae, size = p.bandSize}) end
        if t.french and p.balcony and not p.blank.right then f.mods.balcony = shallowcopy(p.balcony) end
    end
    if p.corner then f.mods.corner = painted(p.trim, {dae = p.corner}) end
    if next(p.blank) then
        f.walls = {}
        for face in pairs(p.blank) do f.walls[face] = p.blankWall end
    end
    return f
end

function tw.run(d, p, r, from, to, L, W, main, roof)
    local fl = {}
    for i = from, to do fl[#fl + 1] = tw.floor(d, p, i, L, W, r, main) end
    if roof and p.roof then
        fl[#fl].mods.roof = shallowcopy(p.roof)
    else
        fl[#fl].mods.roofborder = painted(p.trim, {dae = p.cornice.dae, size = p.cornice.size})
    end
    for key, v in pairs(roof and p.extras or {}) do fl[#fl].mods[key] = v end
    return fl
end

local function least(id)
    local k = kitOf(id)
    if not k then return nil end
    if tall(k) then
        local FL, FH = tw.kitDims(k)
        return FL, 4.0 * FH
    end
    local along = k.length[1]
    if k.front and k.chance.street > 0 then along = math.min(along, k.front[1]) end
    return along, k.width[1]
end

-- =============================================================================
-- LOTS
-- =============================================================================

local frontTurn = math.rad(45.0)
local roleBase  = {street = "right", back = "left", party = "start"}

local lt = {partyOff = {start = false, ["end"] = false}, aboveTol = 0.3}

function lt.seed(seed)
    local x = math.floor(math.abs(seed)) % (modulus - 1) + 1
    return function()
        x = (x * 16807) % modulus
        return (x - 1) / (modulus - 1)
    end
end

function lt.rng(seed, key)
    return stream(string.format("%d:%s", seed, key))
end

function lt.pointsOf(pts)
    local P = {}
    for i, q in ipairs(pts) do P[i] = vec3(q[1], q[2], 0) end
    return P
end

function lt.mods(cfg, mods, lot, bare)
    for key, m in pairs(mods or {}) do
        local fields = shallowcopy(m)
        if fields.front then
            fields.front, fields.onFace = nil, nil
            local faces                 = {right = true}
            if key == "course" and lot then
                for _, w in ipairs(lot.walls) do
                    if w.role == "street" then faces[w.key] = (w == lot.prime) end
                end
            end
            frontOnly(cfg, key, fields, faces)
        else
            local cm = mod(cfg, key, fields)
            if key ~= "roof" then
                cm.faces = shallowcopy(lt.partyOff)
                for _, k in ipairs(bare or {}) do cm.faces[k] = true end
            end
        end
    end
end

function lt.kindOf(cfg, d, walls)
    local k    = d.k
    local body = k.backKind or k.kind
    if body and body ~= "stone" then cfg.kind = body end
    if k.backKind and k.kind and k.kind ~= k.backKind then
        cfg.kinds = {}
        for _, w in ipairs(walls or {}) do
            if w.role ~= "back" then cfg.kinds[w.key] = k.kind end
        end
        if not next(cfg.kinds) then cfg.kinds = nil end
    end
    if (k.hollow or 0) > 0 then
        if d.hollowOn == nil then
            local park = false
            for _, fl in ipairs(d.floors and d.floors[1].rows or {}) do park = park or fl.park ~= nil end
            d.hollowOn = d.R.ground() < k.hollow and park
        end
        if d.hollowOn then cfg.hollow = {wall = Window.thickOf(body or "stone")} end
    end
end

function lt.roof(cfg, walls)
    local roof = cfg.mods.roof
    if not (roof and roof.on) then return end
    local gables = {}
    local hipped = roof.shape == "hip" or roof.shape == "mansard"
    if roof.shape ~= "hip" then
        for _, w in ipairs(walls) do
            if w.role == "party" then gables[#gables + 1] = w.at end
        end
    end
    roof.gables = (#gables > 0) and gables or nil
    roof.part   = nil
    if roof.shape == "shed" then
        roof.ring = {cuts = {}, at = {}}
    elseif not hipped then
        roof.shape, roof.high = nil, nil
    end
end

function lt.wallUp(d, i, w)
    if i == 1 then return (w.role == "street") and d.gw or d.gwin end
    if w.role == "street" then return (i == d.n and d.arched) or (i > 1 and d.french) or (i == d.n and d.other) or d.win end
    return (i == d.n and d.other) or d.win
end

function lt.wallRows(up, len, key, rr, sink)
    if not up then return {}, nil end
    local out = {}
    local c   = columns(len, up.w, up.ext, rr)
    if c then
        out[1] = colRow(up, c, key)
    elseif len >= up.w + 2.0 * edgeMin then
        out[1] = spanRow(up, key, (len - up.w) / 2.0, (len - up.w) / 2.0, len)
        c      = {n = 1, b = len - 2.0 * edgeMin, edge = edgeMin, w = up.w}
    end
    if sink then
        for _, fl in ipairs(out) do fl.sink = sink end
    end
    return out, c
end

function lt.primeRows(rows, key)
    local out = {}
    for _, fl in ipairs(rows) do
        if fl.face == nil or fl.face == "right" then
            local o = shallowcopy(fl)
            o.face  = key
            out[#out + 1] = o
        end
    end
    return out
end

function lt.wallLine(lot, w)
    local P, out = lot.pts, {}
    local i      = w.at
    repeat
        out[#out + 1] = P[i]
        i             = i % #P + 1
    until i == w.to
    out[#out + 1] = P[w.to]
    return out
end

function lt.lineAt(line, s)
    for k = 2, #line do
        local a, b = line[k - 1], line[k]
        local l    = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        if s <= l or k == #line then
            local u = (l > 1e-9) and math.max(0.0, math.min(1.0, s / l)) or 0.0
            return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, (b[1] - a[1]) / math.max(l, 1e-9), (b[2] - a[2]) / math.max(l, 1e-9)
        end
        s = s - l
    end
    return line[1][1], line[1][2], 1.0, 0.0
end

function lt.frame(pts, ring)
    local out = C.ringPath(lt.pointsOf(pts), ring)
    local c   = vec3(0, 0, 0)
    for _, q in ipairs(out) do c = c + q end
    c              = c / math.max(1, #out)
    local ax, best = vec3(1, 0, 0), 0.0
    for k = 1, #out do
        local dd = C.flat(out[k % #out + 1] - out[k])
        if dd:length() > best then ax, best = dd:normalized(), dd:length() end
    end
    local lo = math.huge
    for _, q in ipairs(out) do lo = math.min(lo, C.flat(q - c):dot(ax)) end
    return {o = c + ax * lo, ax = ax}
end

function lt.pinOn(f, key, frame, x, y, ox, oy, z, dae)
    local dx, dy = x + ox * 0.05 - frame.o.x, y + oy * 0.05 - frame.o.y
    addPin(f, key, dx * frame.ax.x + dy * frame.ax.y, -dx * frame.ax.y + dy * frame.ax.x, z, dae)
end

function lt.rowAt(rows, w, at)
    local hit, mid = nil, nil
    for _, fl in ipairs(rows) do
        if fl.face == w.key then
            local u0, u1 = Window.rowRange(fl, 0.0, w.len, rowMargin)
            for _, ab in ipairs(Window.rowSpans(fl, u0, u1)) do
                if at > u0 + ab[1] - propPad and at < u0 + ab[2] + propPad then
                    if fl.park or (fl.dae and fl.dae:lower():find("door", 1, true)) or (fl.at ~= nil and (fl.sill or 1.0) <= 0.1) then return nil end
                    if at > u0 + ab[1] - propPad and at < u0 + ab[2] + propPad and not hit then hit, mid = fl, u0 + (ab[1] + ab[2]) / 2.0 end
                end
            end
        end
    end
    return hit, mid
end

function lt.props(d, lot, i, f, cols, frame, rr)
    local ctx  = d.ctx
    local ac   = d.on.ac and propSize("ac", d.k)
    local dsh  = d.on.dish and propSize("dish", d.k)
    local fl   = d.on.flowers and propSize("flowers", d.k)
    local H    = f.H
    local up   = d.floors[i + 1]
    local roof = f.mods.roof ~= nil
    local lid  = up and up.mods.balcony and up.mods.balcony.on
    local base = (d.floors[i - 1] and d.floors[i - 1].mods.course) and propBand or propFloor
    for _, w in ipairs(lot.walls) do
        local c = cols[w.key]
        if c and w.role ~= "party" and not (w == lot.prime and f.bay) then
            local line = lt.wallLine(lot, w)
            local function spot(s)
                local x, y, tx, ty = lt.lineAt(line, s)
                return x, y, ty, -tx
            end
            local function put(key, s, z)
                local x, y, ox, oy = spot(s)
                lt.pinOn(f, key, frame, x, y, ox, oy, z, lookOf(key, rr, d.k))
            end
            for j = 1, c.n do
                local row, at = lt.rowAt(f.rows, w, c.edge + (j - 0.5) * c.b)
                if row and rr() < ctx.density then
                    local top  = row.sill + row.height
                    local pick = rr()
                    local acZ  = ac and i > 1 and ((row.sill - acGap - ac.h >= base and row.sill - acGap - ac.h)
                                 or (not lid and top + acGap + ac.h <= H - propTop and top + acGap)) or nil
                    local flOk = fl and (i > 1 or row.sill >= propGround)
                    if flOk and pick < ctx.mix[1] then
                        put("flowers", at, row.sill - flowerGap)
                    elseif acZ and pick < ctx.mix[2] then
                        put("ac", at, acZ - ac.lo)
                    elseif dsh and i > 1 and ctx.dishLeft > 0 and not roof and not lid and top + propUnder + dsh.h <= H - propLow then
                        put("dish", at, top + propUnder - dsh.lo)
                        ctx.dishLeft = ctx.dishLeft - 1
                    elseif flOk then
                        put("flowers", at, row.sill - flowerGap)
                    elseif acZ then
                        put("ac", at, acZ - ac.lo)
                    end
                end
            end
            if i > 1 then
                for j = 1, c.n - 1 do
                    local s = c.edge + j * c.b
                    if ac and c.b - c.w >= ac.w + 2.0 * propPad and rr() < ctx.acOdds * 0.5 then
                        put("ac", s, between(rr, propLow, math.max(propLow, H - propLow - ac.h)) - ac.lo)
                    elseif dsh and ctx.dishLeft > 0 and not roof and c.b - c.w >= dsh.w + 2.0 * propPad and rr() < 0.25 then
                        put("dish", s, between(rr, propLow, math.max(propLow, H - propLow - dsh.h)) - dsh.lo)
                        ctx.dishLeft = ctx.dishLeft - 1
                    end
                end
            end
        end
    end
end

function lt.stepIn(lot, j, FL, FH)
    local pts, n, dk = lot.pts, #lot.pts, {}
    for _, w in ipairs(lot.walls) do
        local i = w.at
        repeat
            dk[i] = j * ((w.role == "party" or w.side) and FL / 2.0 or FH)
            i     = i % n + 1
        until i == w.to
    end
    local out, least = {}, math.huge
    for i = 1, n do
        local e0, e1   = (i - 2) % n + 1, i
        local a, p, b  = pts[e0], pts[i], pts[i % n + 1]
        local ux, uy   = p[1] - a[1], p[2] - a[2]
        local vx, vy   = b[1] - p[1], b[2] - p[2]
        local ul, vl   = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
        ux, uy, vx, vy = ux / ul, uy / ul, vx / vl, vy / vl
        local d0, d1   = dk[e0] or 0.0, dk[e1] or 0.0
        least          = math.min(least, d0, d1)
        local cr       = ux * vy - uy * vx
        if math.abs(cr) < 1e-3 then
            local d = (d0 + d1) / 2.0
            out[i]  = {p[1] - (uy + vy) / 2.0 * d, p[2] + (ux + vx) / 2.0 * d}
        else
            local ax, ay = p[1] - uy * d0, p[2] + ux * d0
            local bx, by = p[1] - vy * d1, p[2] + vx * d1
            local t      = ((bx - ax) * vy - (by - ay) * vx) / cr
            out[i]       = {ax + ux * t, ay + uy * t}
        end
    end
    return lt.insetOk(pts, out, least)
end

function lt.insetOk(pts, out, dist)
    for i = 1, #out do
        local a, b = out[i], out[i % #out + 1]
        if math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) < 2.0 then return nil end
    end
    if Fill.area(out) < 0.3 * Fill.area(pts) or not Fill.simple(out) then return nil end
    local P = lt.pointsOf(pts)
    for _, q in ipairs(out) do
        local v = vec3(q[1], q[2], 0)
        if not C.inPoly(P, v) or C.polyDist(P, v) < dist * 0.5 then return nil end
    end
    return out
end

function lt.plain(pts)
    local walls, ids = {}, {}
    for i = 1, #pts do
        local a, b = pts[i], pts[i % #pts + 1]
        local key  = "right" .. i
        ids[i]     = key
        walls[i]   = {key = key, role = "street", at = i, to = i % #pts + 1, len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2), flat = true}
    end
    return {pts = pts, soft = {}, ids = ids, walls = walls, prime = walls[1]}
end

function lt.boxIn(pts, a, b)
    local cx, cy = 0.0, 0.0
    for _, q in ipairs(pts) do cx, cy = cx + q[1] / #pts, cy + q[2] / #pts end
    local ux, uy, best = 1.0, 0.0, 0.0
    for i = 1, #pts do
        local p, q = pts[i], pts[i % #pts + 1]
        local l    = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        if l > best then ux, uy, best = (q[1] - p[1]) / l, (q[2] - p[2]) / l, l end
    end
    local out = {}
    for _, s in ipairs({{-1, -1}, {1, -1}, {1, 1}, {-1, 1}}) do out[#out + 1] = {cx + ux * a / 2.0 * s[1] - uy * b / 2.0 * s[2], cy + uy * a / 2.0 * s[1] + ux * b / 2.0 * s[2]} end
    for _, q in ipairs(out) do
        if not C.inPoly(lt.pointsOf(pts), vec3(q[1], q[2], 0)) then return nil end
    end
    return out
end

function lt.portico(lot, cut)
    local P, n = {}, #lot.pts
    for i, q in ipairs(lot.pts) do P[i] = {q[1], q[2]} end
    local w      = lot.prime
    local a, b   = w.at, w.to
    local pa, pb = lot.pts[a], lot.pts[b]
    local ux, uy = pb[1] - pa[1], pb[2] - pa[2]
    local ul     = math.sqrt(ux * ux + uy * uy)
    ux, uy       = ux / ul, uy / ul
    for _, e in ipairs({{a, lot.pts[(a - 2) % n + 1]}, {b, lot.pts[b % n + 1]}}) do
        local p      = lot.pts[e[1]]
        local dx, dy = e[2][1] - p[1], e[2][2] - p[2]
        local l      = math.sqrt(dx * dx + dy * dy)
        local sn     = math.abs(ux * dy / l - uy * dx / l)
        local k      = cut / math.max(0.3, sn)
        if l < k + 1.0 or sn < 0.3 then return nil end
        P[e[1]] = {p[1] + dx / l * k, p[2] + dy / l * k}
    end
    return Fill.simple(P) and P or nil
end

function lt.shortEnds(lot, e)
    local P      = {}
    local a, b   = lot.pts[1], lot.pts[2]
    local ux, uy = b[1] - a[1], b[2] - a[2]
    local ul     = math.sqrt(ux * ux + uy * uy)
    if ul < 2.0 * e + 1.0 then return nil end
    ux, uy = ux / ul, uy / ul
    for i, q in ipairs(lot.pts) do
        local k = (i == 1 or i == 4) and e or -e
        P[i]    = {q[1] + ux * k, q[2] + uy * k}
    end
    return P
end

function lt.floors(d, lot, seed, frame)
    local prime  = lot.prime
    local floors = {}
    local z0     = 0.0
    for i = 1, d.n do
        local src = d.floors[i]
        local f   = {H = src.H, wall = src.wall, rows = lt.primeRows(src.rows, prime.key), mods = src.mods, free = src.free, french = i > 1 and d.french ~= nil and lt.wallUp(d, i, prime) == d.french,
                      bay = src.mods.course ~= nil and src.mods.course.front == true}
        local cols = {}
        local pu   = lt.wallUp(d, i, prime)
        if d.cols and pu then cols[prime.key] = {n = d.cols.n, b = d.cols.b, edge = d.cols.edge, w = pu.w, sill = pu.sill} end
        local given = {}
        for face, key in pairs(lot.faceOf or {}) do
            for _, fl in ipairs(src.rows) do
                if fl.face == face then
                    local o = shallowcopy(fl)
                    o.face  = key
                    f.rows[#f.rows + 1] = o
                    given[key] = true
                end
            end
        end
        for _, w in ipairs(lot.walls) do
            local bare = w.role == "party" and w.above and z0 >= w.above - lt.aboveTol
            if (w.role ~= "party" or bare) and w ~= prime and not given[w.key] then
                local up      = lt.wallUp(d, i, w)
                local rows, c = lt.wallRows(up, w.len, w.key, lt.rng(seed, w.key .. ":" .. i), d.sink)
                for _, fl in ipairs(rows) do f.rows[#f.rows + 1] = fl end
                if c then
                    c.sill = up.sill
                    cols[w.key] = c
                end
                if bare then
                    f.bare = f.bare or {}
                    f.bare[#f.bare + 1] = w.key
                end
            end
        end
        if frame then lt.props(d, lot, i, f, cols, frame, lt.rng(seed, "props:" .. i)) end
        floors[i] = f
        z0        = z0 + src.H
    end
    return floors
end

function lt.hiFloor(d, p, i, shape, seed)
    local t = p.tier[i]
    local f = {H = (i == 1) and d.G or (t.H or d.FH), wall = (i == 1) and d.ground or t.wall, rows = {}, mods = {}}
    if i == 1 and d.cut and facade(f.wall) and p.tier[2] and not facade(p.tier[2].wall) then f.wall = p.tier[2].wall end
    if i == 1 then
        f.rows   = lt.primeRows(d.floors[1].rows, shape.prime.key)
        local lw = d.lobby and d.lobby.win
        for _, w in ipairs(shape.walls) do
            if lw and w.role ~= "party" and not w.blank and w ~= shape.prime then
                local c = columns(w.len, lw.w, lw.ext, lt.rng(seed, w.key))
                if c then f.rows[#f.rows + 1] = colRow(lw, c, w.key) end
            end
        end
        if d.lobby and d.lobby.plinth then f.mods.plinth = d.lobby.plinth end
    elseif t.win then
        for _, w in ipairs(shape.walls) do
            if w.role ~= "party" and not w.blank then
                local win = (w.role == "street" and t.french) or t.win
                local c   = columns(w.len, win.w, win.ext, lt.rng(seed, w.key .. ":" .. i))
                if c then f.rows[#f.rows + 1] = colRow(win, c, w.key) end
            end
        end
        if p.pil then f.mods.pilaster = painted(p.trim, {dae = p.pil.dae, wide = p.pil.wide, split = t.split}) end
        if t.french and p.balcony then f.mods.balcony = shallowcopy(p.balcony) end
    elseif p.pil then
        f.mods.pilaster       = tw.divs(t, p, d.R.tower)
        f.mods.pilaster.faces = nil
    end
    if i > 1 and p.band[i] then f.mods.course = painted(p.trim, {dae = p.bandDae, size = p.bandSize}) end
    if p.corner then f.mods.corner = painted(p.trim, {dae = p.corner}) end
    f.walls = {start = p.blankWall}
    return f
end

function lt.joined(lot, a, b)
    if a == b or a.role ~= "street" or b.role ~= "street" then return false end
    local P       = lot.pts
    local q, o, n = P[a.to], P[(a.to - 2) % #P + 1], P[a.to % #P + 1]
    local ux, uy  = q[1] - o[1], q[2] - o[2]
    local vx, vy  = n[1] - q[1], n[2] - q[2]
    return math.abs(math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)) < frontTurn
end

function lt.cutBays(lot, p)
    local W   = lot.walls
    local t   = p.tier[math.max(2, math.floor((p.n + 1) / 2))]
    local any = false
    for i = 2, p.n do any = any or facade(p.tier[i].wall) end
    if not any then return false end
    local at, fronts = 1, 0
    for i, w in ipairs(W) do
        if w == lot.prime then at = i end
        if w.role == "street" and not lt.joined(lot, W[(i - 2) % #W + 1], w) then fronts = fronts + 1 end
    end
    if fronts > 1 then return true end
    local len  = lot.prime.len
    local i, k = at, 1
    while k < #W and lt.joined(lot, W[(i - 2) % #W + 1], W[i]) do
        i, k = (i - 2) % #W + 1, k + 1
        len  = len + W[i].len
    end
    i = at
    while k < #W and lt.joined(lot, W[i], W[i % #W + 1]) do
        i, k = i % #W + 1, k + 1
        len  = len + W[i].len
    end
    local n = len * ((facade(t.wall) and t.bays) or 1) / (t.u or facadeL)
    return facade(t.wall) and math.abs(n - math.floor(n + 0.5)) > 0.05
end

function lt.hiTiers(d, p, lot, seed)
    local r    = d.R.tower
    local n    = p.n
    local cuts = {{1, n, 0.0}}
    if p.mass == "setback" then
        local s = math.max(p.nb + 1, math.floor(n * between(r, 0.55, 0.8)))
        cuts    = {{1, s, 0.0}, {s + 1, n, 1}}
    elseif p.mass == "podium" then
        cuts = {{1, p.nb, 0.0}, {p.nb + 1, n, 1}}
    elseif p.mass == "stepped" then
        local s     = math.max(p.nb + 1, math.floor(n * between(r, tw.stepFrom[1], tw.stepFrom[2])))
        local steps = math.min(tw.stepMax, n - s)
        cuts        = {{1, s, 0.0}}
        local from  = s + 1
        for j = 1, steps do
            local to = (j == steps) and n or (from + math.max(1, math.floor((n - from + 1) / (steps - j + 1))) - 1)
            cuts[#cuts + 1] = {from, to, j}
            from = to + 1
        end
    end
    local tiers = {}
    for _, c in ipairs(cuts) do
        local shape = lot
        if c[3] > 0.0 then
            local pts = c[1] <= n and lt.stepIn(lot, c[3], d.FL, d.FH)
            shape     = pts and lt.plain(pts) or nil
        end
        if c[1] <= c[2] then
            if shape then
                local t = {shape = shape, floors = {}}
                for i = c[1], c[2] do t.floors[#t.floors + 1] = lt.hiFloor(d, p, i, shape, seed) end
                tiers[#tiers + 1] = t
            else
                local last = tiers[#tiers]
                for i = c[1], c[2] do last.floors[#last.floors + 1] = lt.hiFloor(d, p, i, last.shape, seed) end
            end
        end
    end
    local cornice = painted(p.trim, {dae = p.cornice.dae, size = p.cornice.size})
    for k, t in ipairs(tiers) do
        local top = t.floors[#t.floors]
        if k == #tiers and p.roof then
            top.mods.roof = shallowcopy(p.roof)
        else
            top.mods.roofborder = shallowcopy(cornice)
            if k == #tiers then
                for key, v in pairs(p.extras) do top.mods[key] = v end
            end
        end
    end
    if p.pent then
        local last = tiers[#tiers].shape
        local pl   = (last.prime.len >= 2.0 * d.FL) and d.FL or 2.0 * d.FH
        local box  = lt.boxIn(last.pts, pl, 2.0 * d.FH)
        if box then
            local H = facade(p.blankWall) and select(2, tw.dims(p.blankWall)) or C.roundTo(between(r, 3.2, 4.0), 10)
            tiers[#tiers + 1] = {shape = lt.plain(box), floors = {{H = H, wall = p.blankWall, rows = {}, mods = {roofborder = painted(p.trim, {dae = bandDae}), roofac = {}}}}}
        end
    end
    return tiers
end

function lt.wingTier(d, lot)
    if d.fc or not lot.room or d.pil or d.R.wing() >= d.k.chance.wing then return nil end
    local wp = wingPlan(d, d.R.wing)
    if not wp then return nil end
    local wl, ww = wp.nodes[2][1] - wp.nodes[1][1], wp.nodes[1][3]
    local best   = nil
    for _, w in ipairs(lot.walls) do
        if w.role == "back" and w.flat and w.len >= wl + 1.0 and (not best or w.len > best.len) then best = w end
    end
    if not best then return nil end
    local a, b   = lot.pts[best.at], lot.pts[best.to]
    local tx, ty = (b[1] - a[1]) / best.len, (b[2] - a[2]) / best.len
    local nx, ny = ty, -tx
    local mx, my = (a[1] + b[1]) / 2.0, (a[2] + b[2]) / 2.0
    local b0     = {mx - tx * wl / 2.0, my - ty * wl / 2.0}
    local b1     = {mx + tx * wl / 2.0, my + ty * wl / 2.0}
    local b2     = {b1[1] + nx * ww, b1[2] + ny * ww}
    local b3     = {b0[1] + nx * ww, b0[2] + ny * ww}
    local probe  = {{b0[1] + nx * 0.3, b0[2] + ny * 0.3}, {b1[1] + nx * 0.3, b1[2] + ny * 0.3}, b2, b3}
    if not lot.room(probe) then return nil end
    local pts   = {b1, b0, b3, b2}
    local walls = {{key = "start1", role = "party", at = 1, to = 2, len = wl, flat = true}, {key = "left1", role = "back", at = 2, to = 3, len = ww, flat = true},
                   {key = "right1", role = "street", at = 3, to = 4, len = wl, flat = true}, {key = "left2", role = "back", at = 4, to = 1, len = ww, flat = true}}
    local shape = {pts = pts, soft = {}, ids = {"start1", "left1", "right1", "left2"}, walls = walls, prime = walls[3]}
    local fls   = {}
    for k, g in ipairs(wp.floors) do
        local f = {H = g.H, wall = g.wall, rows = {}, mods = g.mods}
        for _, fl in ipairs(g.rows) do
            if fl.face == "right" then
                local o = shallowcopy(fl)
                o.face  = "right1"
                f.rows[#f.rows + 1] = o
            end
        end
        fls[k] = f
    end
    return {shape = shape, floors = fls, wing = true}
end

-- =============================================================================
-- ENTRANCES
-- =============================================================================

function tw.pillar(fit, k, pil, ok)
    local e = fit and fit.entry
    if not e then return pil end
    if e.sol == 4 and k.entry and k.entry.pillars and ok and fit.flat then return "narrow" end
    return (e.sol == 1 or e.sol == 5) and pil or nil
end

function tw.sideDoor(fit)
    return fit ~= nil and fit.entry ~= nil and fit.entry.sol == 6 and fit.flat == true
end

function en.steep(lot)
    if not lot.zAt then return false end
    local a, b = lot.pts[lot.prime.at], lot.pts[lot.prime.to]
    local p, q = lot.zAt(a[1], a[2]), lot.zAt(b[1], b[2])
    return p ~= nil and q ~= nil and math.abs(p - q) > math.max(en.slope[1], en.slope[2] * lot.prime.len)
end

function en.roll(id, seed, lot)
    local k = kitOf(id)
    if not k or tall(k) or (k.hollow or 0) > 0 then return nil end
    local r   = lt.rng(seed, "entry")
    local row = lot.free ~= true
    if row and lot.free == nil then
        row = false
        for _, w in ipairs(lot.walls) do row = row or w.role == "party" end
    end
    local e, sol = k.entry, nil
    if e then
        local odds = (e.slope and en.steep(lot) and e.slope) or (row and e.row) or e.free
        local sum  = 0.0
        for i = 1, en.count do sum = sum + odds[i] end
        local q = r() * sum
        for i = 1, en.count do
            if not sol and odds[i] > 0.0 and q < odds[i] then sol = i end
            q = q - odds[i]
        end
        sol = sol or 1
    else
        sol = (r() < k.extras.stairs) and (row and 3 or 2) or 1
    end
    local s     = e or en.range
    local range = (sol == 6 and s.high) or (sol == 3 and s.walk) or s.low
    local own   = not e and k.models and k.models.stairs
    local dae   = own and sol ~= 1 and pick(r, own) or nil
    local m     = dae and Modules.model(dae)
    local out   = {sol = sol, r = r, k = k, row = row, n = math.floor(between(r, range[1], range[2] + 0.999)), back = e and e.back or 0.0, wood = e and e.wood, rail = not e or e.rail, para = e and e.para, bare = e and e.bare}
    if m and m.lo.z < -en.hang then out.dae, out.rise, out.deep = dae, -m.lo.z, math.max(m.hi.y, -m.lo.y) end
    if sol == 2 then out.back = math.max(out.back, out.deep or (en.land + out.n * en.tread)) end
    if sol == 6 and not row then out.back = math.max(out.back, en.side) end
    return out
end

function en.setIn(lot, back)
    local P, n = {}, #lot.pts
    local w    = lot.prime
    if not w.flat or math.min(lot.depth, Fill.area(lot.pts) / w.len) - back < en.deepLeast then return nil end
    for i, q in ipairs(lot.pts) do P[i] = {q[1], q[2]} end
    local pa, pb = P[w.at], P[w.to]
    local ux, uy = (pb[1] - pa[1]) / w.len, (pb[2] - pa[2]) / w.len
    for _, e in ipairs({{w.at, lot.pts[(w.at - 2) % n + 1]}, {w.to, lot.pts[w.to % n + 1]}}) do
        local p      = lot.pts[e[1]]
        local dx, dy = e[2][1] - p[1], e[2][2] - p[2]
        local l      = math.sqrt(dx * dx + dy * dy)
        local sn     = math.abs(ux * dy / l - uy * dx / l)
        if sn < 0.5 or l < back / sn + 2.0 then return nil end
        P[e[1]] = {p[1] + dx / l * back / sn, p[2] + dy / l * back / sn}
    end
    if not Fill.simple(P) then return nil end
    local out          = shallowcopy(lot)
    out.pts, out.walls = P, {}
    out.depth          = lot.depth - back
    for i, v in ipairs(lot.walls) do
        local c, j = shallowcopy(v), v.at
        c.len      = 0.0
        repeat
            local a, b = P[j], P[j % n + 1]
            c.len      = c.len + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
            j          = j % n + 1
        until j == v.to
        out.walls[i] = c
        if v == w then out.prime = c end
    end
    return out
end

function en.steps(E, up, h, side)
    local n   = math.max(1, math.floor(h / en.rise + 0.5))
    local run = n * en.tread
    if up == "n" and E.reach and run > E.reach then run = math.max(n * en.treadMin, E.reach) end
    local long = h >= en.railFrom * en.rise - 1e-6
    local s    = {sid = "entry", a = {w = E.w, t = E.t}, lay = "straight", look = E.look, out = true, h = C.roundTo(h, 1000), rise = E.rise, tex = {tread = E.tread, body = E.body},
                 rail = (not E.para and (up ~= "n" or (E.rail and long))) and "both" or "none", para = (E.para and (up ~= "n" or long)) or nil}
    if up == "n" then
        s.up, s.W, s.land, s.s0, s.s1, s.d0, s.d1 = "n", E.W, en.land, -E.W / 2.0, E.W / 2.0, 0.0, en.land + run
        return s
    end
    local half = E.W / 2.0
    local room = ((side < 0) and E.lo or E.hi) - half - en.edge
    if room < run then
        run = room
        if run < 0.6 or run / n < en.treadMin then return nil end
    end
    local wide = math.min(en.side, E.reach or en.side)
    if wide < en.sideLeast then return nil end
    s.up, s.W, s.land, s.d0, s.d1 = (side < 0) and "u" or "-u", wide, E.W, 0.0, wide
    s.s0, s.s1                    = (side < 0) and -half - run or -half, (side < 0) and half or half + run
    return s
end

function en.put(cfg, e, sh, f, d)
    local door, park = nil, false
    for _, fl in ipairs(cfg.floors) do
        if fl.park then park = true elseif fl.at and not door and (fl.sill or 0.0) <= 0.1 then door = fl end
    end
    if not door then return nil end
    local w = nil
    for _, v in ipairs(sh.walls) do
        if v.key == door.face then w = v end
    end
    if not w then return nil end
    if e.bare then
        local keep = {}
        for _, fl in ipairs(cfg.floors) do
            local role = nil
            for _, v in ipairs(sh.walls) do if v.key == fl.face then role = v.role end end
            if fl.at or role ~= "street" then keep[#keep + 1] = fl end
        end
        cfg.floors = keep
    end
    local k, r = d.k, e.r
    local flip = w.key:match("^left") or w.key:match("^start")
    local c    = Window.rowAt(door, w.len, rowMargin)
    if flip then c = w.len - c end
    local bases = {}
    for _, ref in ipairs(k.bases) do bases[#bases + 1] = wallValue(ref) end
    local stone = pick(r, bases) or (not facade(f.wall) and f.wall) or wallValue("van:eca_bld_concrete")
    local body  = e.wood and wallValue("van:wood_planks") or (e.para and f.wall) or stone
    local E     = {w = w.key, t = C.roundTo(c / w.len, 100000), lo = c, hi = w.len - c, W = C.roundTo(math.max(en.least, door.width + en.wide), 100), flat = w.flat, look = e.wood and "wood" or "solid",
                   rail = e.rail, para = e.para, tread = body, body = body, rise = 0.0, short = e.row or e.sol == 6, park = park or nil}
    if e.sol == 4 and not d.pil then door.sink = C.roundTo(between(r, en.sink[1], en.sink[2]), 100) end
    if park or e.sol == 1 or e.sol == 4 or e.sol == 5 then return E end
    local up, n = (e.sol == 6 and w.flat) and "u" or "n", e.n
    if e.dae then
        frontOnly(cfg, "stairs", {dae = e.dae}, {[w.key] = true})
        E.rise, E.dae, E.deep = C.roundTo(e.rise, 1000), e.dae, e.deep
        return E
    end
    if up == "u" then
        local first = (E.lo >= E.hi) and -1 or 1
        local most  = math.floor((math.max(E.lo, E.hi) - E.W / 2.0 - en.edge) / en.tread) - 2
        n           = math.min(n, most)
        if n < en.railFrom then up, n = "n", math.min(e.n, en.walk) else E.side = first end
    end
    E.rise  = C.roundTo(n * en.rise, 1000)
    E.up    = up
    local s = en.steps(E, up, E.rise + ((up == "n") and en.spare or 1) * en.rise, E.side)
    if not s then
        E.up = "n"
        s    = en.steps(E, "n", E.rise + en.spare * en.rise)
    end
    cfg.stairs = {s}
    return E
end

function en.top(home, at, yaw, zAt)
    local pts, best = {}, nil
    local lo, hi    = {math.huge, math.huge}, {-math.huge, -math.huge}
    for i, q in ipairs(home.nodes) do
        local x, y = C.turn(q[1], q[2], yaw)
        pts[i]     = vec3(at.x + x, at.y + y, 0)
        lo = {math.min(lo[1], pts[i].x), math.min(lo[2], pts[i].y)}
        hi = {math.max(hi[1], pts[i].x), math.max(hi[2], pts[i].y)}
    end
    local function one(x, y)
        local z = zAt(x, y)
        if z then best = math.max(best or z, z) end
    end
    for i, p in ipairs(pts) do
        local q = pts[i % #pts + 1]
        local n = math.max(1, math.ceil((q - p):length()))
        for k = 0, n - 1 do one(p.x + (q.x - p.x) * k / n, p.y + (q.y - p.y) * k / n) end
    end
    for x = lo[1] + 0.5, hi[1], 1.0 do
        for y = lo[2] + 0.5, hi[2], 1.0 do
            if C.inPoly(pts, vec3(x, y, 0)) then one(x, y) end
        end
    end
    return best and best + en.over
end

function en.unfit(home, cfg, at, yaw, top, zAt)
    local pts, bad = {}, 0
    for i, q in ipairs(home.nodes) do
        local x, y = C.turn(q[1], q[2], yaw)
        pts[i]     = vec3(at.x + x, at.y + y, 0)
    end
    local I = require("editor/mage/modules/Inside")
    for _, fl in ipairs(cfg.floors) do
        local spot = fl.at and B.spotOf(home.nodes, cfg, B.parse(home.dyn.building).ring, fl)
        if spot then
            local x, y   = C.turn(spot.x, spot.y, yaw)
            local ox, oy = C.turn(spot.out.x, spot.out.y, yaw)
            x, y         = at.x + x, at.y + y
            local h      = 0.0
            for _, s in ipairs({-0.5, 0.0, 0.5}) do
                local z = zAt(x - oy * s * fl.width + ox * 0.3, y + ox * s * fl.width + oy * 0.3)
                h       = z and math.max(h, (s == -0.5 or fl.park) and top - z or math.min(h, top - z)) or h
            end
            local long = fl.park and h / I.entry.slope + 0.1 or h / I.stair.rise * en.tread
            local half = math.max(I.stair.least, fl.width) / 2.0 + 0.1
            for _, q in ipairs((h > en.over) and {{-half, 0.15}, {half, 0.15}, {half, long}, {-half, long}} or {}) do
                local d = cfg.hollow.wall + q[2]
                local p = vec3(x - oy * q[1] - ox * d, y + ox * q[1] - oy * d, 0)
                if not C.inPoly(pts, p) or C.polyDist(pts, p) < cfg.hollow.wall + 0.05 then
                    bad = bad + (fl.park and 2 or 1)
                    break
                end
            end
        end
    end
    return bad
end

local function fitEntry(t, at, yaw, base, zAt)
    local E    = t.entry
    local home = nil
    for _, p in ipairs(t.parts) do
        local data = B.parse(p.dyn.building)
        if data and not data.below and not data.host and not home then home = p end
    end
    local plan = home and Window.parse(home.dyn.windows)
    if plan and plan.hollow then
        local top = math.max(base, en.top(home, at, yaw, zAt) or base)
        if en.unfit(home, plan, at, yaw, top, zAt) == 0 then return top end
        plan.hollow      = nil
        home.dyn.windows = Window.encode(plan)
    end
    if not E then return base end
    local spot = home and B.templateDoor(t)
    if not spot then return base end
    local x, y   = C.turn(spot.x, spot.y, yaw)
    local ox, oy = C.turn(spot.out.x, spot.out.y, yaw)
    x, y         = at.x + x, at.y + y
    local cfg    = plan
    local function ground(s, d) return zAt(x - oy * s + ox * d, y + ox * s + oy * d) end
    local under = ground(0.0, 0.3)
    if not under then return base end
    E.reach = require("editor/mage/modules/Town").reachAt(x, y, vec3(ox, oy, 0))
    if E.dae then
        local foot = ground(0.0, E.deep) or under
        if math.abs(base - E.rise - foot) <= en.off and E.deep <= (E.reach or E.deep) then return base end
        cfg.mods.stairs.on, cfg.mods.stairs.faces = false, nil
        E.up                                      = "n"
    elseif not E.up then
        if base - under < en.hang then return base end
        E.up = "n"
    end
    local function solve(top, up, side)
        local h = math.max(en.hang, top - under)
        for _ = 1, 6 do
            local s = en.steps(E, up, h, side)
            if not s then return nil end
            local z
            if up == "n" then z = ground(0.0, s.d1) else z = ground((side < 0) and s.s0 or s.s1, s.d1 / 2.0) end
            local g = top - (z or under)
            if g < en.hang then return nil end
            if math.abs(g - h) < 0.02 then break end
            h = math.min(en.most * en.rise, g)
        end
        return en.steps(E, up, h, side)
    end
    local best, z = nil, base
    while not best and z - under >= en.hang - 0.02 do
        for _, side in ipairs((E.up == "u") and {E.side, -E.side} or {}) do
            local s = solve(z + 0.02, "u", side)
            if s and (not best or s.h < best.h - 2.0 * en.rise) then best = s end
        end
        if not best then
            local s = solve(z + 0.02, "n") or en.steps(E, "n", math.max(en.hang, z + 0.02 - under))
            if (not E.short or E.rise <= 0.0 or s.h <= (en.walk + 1.5) * en.rise) and s.d1 <= (E.reach or s.d1) + 1e-6 then best = s end
        end
        if not best then
            if E.park then break end
            z = z - en.rise
        end
    end
    if not best then z = E.park and base or math.max(z, under) end
    if best then best.rise = C.roundTo(math.max(0.0, E.rise - (base - z)), 1000) end
    cfg.stairs       = best and {best} or nil
    home.dyn.windows = Window.encode(cfg)
    return z
end

function lt.dressed(id, seed, lot, high, near)
    if not lot.prime then return nil end
    local entry, back = en.roll(id, seed, lot), nil
    if entry and entry.back > 0.0 then
        if lot.free ~= nil then
            back = entry.back
        else
            local s = en.setIn(lot, entry.back)
            if s then lot = s elseif entry.sol == 2 and not entry.dae then entry.sol, entry.n = 3, math.min(entry.n, en.walk) end
        end
    end
    local fit = {high = high, near = near, lot = true, L = lot.prime.len, W = lot.depth, flat = lot.prime.flat, corner = lot.corner, ends = lot.faceOf ~= nil, floors = lot.floors, entry = entry}
    local d   = design(id, lt.seed(seed), fit)
    if not d then return nil end
    local zeros = {}
    for i = 1, #lot.pts do zeros[i] = 0.0 end
    local soft = {}
    for i = 1, #lot.pts do soft[i] = lot.soft[i] == true end
    local tiers, count = nil, d.n
    if d.hi then
        local p = tw.plan(d, d.R.tower)
        if lt.cutBays(lot, p) then
            d     = design(id, lt.seed(seed), fit)
            d.cut = true
            p     = tw.plan(d, d.R.tower)
        end
        if lot.loop then p.mass, p.pent = "box", nil end
        lt.openEnds(lot, p)
        count = p.n
        tiers = lt.hiTiers(d, p, lot, seed)
        for _, t in ipairs(lt.towerWings(d, p, lot)) do tiers[#tiers + 1] = t end
    else
        tiers   = {{shape = lot, floors = lt.floors(d, lot, seed, lt.frame(lot.pts, B.ringList(zeros, soft, lot.ids)))}}
        local f = tiers[1].floors
        if d.pil == "narrow" and d.n >= 2 then
            local P = lt.portico(lot, d.pilCut)
            if P then
                f[1].pts = P
            else
                f[2].mods.pillar, f[2].free = nil, nil
            end
        elseif d.pil == "short" and d.n >= 2 then
            local P = d.pilEnd and lot.faceOf and #lot.pts == 4 and lt.shortEnds(lot, d.pilEnd)
            if P then
                f[1].pts = P
            else
                f[2].mods.pillar, f[2].free = nil, nil
            end
        end
        local wing = lt.wingTier(d, lot)
        if wing then tiers[#tiers + 1] = wing end
    end
    local cx, cy = 0.0, 0.0
    for _, p in ipairs(lot.pts) do cx, cy = cx + p[1] / #lot.pts, cy + p[2] / #lot.pts end
    local parts          = {}
    local z, below, root = 0.0, nil, nil
    local E              = nil
    for _, t in ipairs(tiers) do
        local sh = t.shape
        local zs = {}
        for i = 1, #sh.pts do zs[i] = 0.0 end
        local sf = {}
        for i = 1, #sh.pts do sf[i] = sh.soft[i] == true end
        local ring = B.ringList(zs, sf, sh.ids)
        if t.wing then z, below = 0.0, nil end
        for i, f in ipairs(t.floors) do
            z         = z + f.H
            local dat = B.newData(below)
            dat.ring  = ring
            if i == 1 and t.wing then dat.host = root end
            if not root then dat.kit, dat.n = id, count end
            if f.free or (i == 1 and below) then dat.snap.path, dat.snap.width = false, false end
            local cfg = newCfg(f.rows, true)
            cfg.faces = {right = true, left = true, start = false, ["end"] = false}
            for _, k in ipairs(f.bare or {}) do cfg.faces[k] = true end
            lt.mods(cfg, f.mods, sh, f.bare)
            lt.kindOf(cfg, d, sh.walls)
            if i == #t.floors then lt.roof(cfg, sh.walls) end
            if f.walls then cfg.walls = f.walls end
            if not root and entry and not d.hi and d.kid == id then E = en.put(cfg, entry, sh, f, d) end
            local nodes = {}
            for k, q in ipairs(f.pts or sh.pts) do nodes[k] = {q[1] - cx, q[2] - cy, z, B.defaults.ringWall, f.H, 0, 0, 1} end
            parts[#parts + 1] = {dims = {}, dyn = {ends = "on", wall = f.wall, walk = d.walk, windows = Window.encode(cfg), building = B.encode(dat)}, nodes = nodes}
            below = dat.key
            root  = root or dat.key
        end
    end
    return {parts = parts, entry = E, rise = E and E.rise or nil, back = back}, {x = cx, y = cy}, d
end

function en.pairsOf(lot)
    local a, b = lot.pts[lot.prime.at], lot.pts[lot.prime.to]
    local p, q = lot.zAt(a[1], a[2]), lot.zAt(b[1], b[2])
    local up   = p ~= nil and q ~= nil and q > p
    local out  = {}
    for _, e in ipairs({{0.85, 0.12}, {0.7, 0.2}, {0.5, 0.12}, {0.3, 0.75}, {0.15, 0.88}}) do out[#out + 1] = up and e or {1.0 - e[1], 1.0 - e[2]} end
    return out
end

local function dress(id, seed, lot)
    local k = kitOf(id)
    if not (k and (k.hollow or 0) > 0 and lot.prime and lot.zAt) then return lt.dressed(id, seed, lot) end
    local best, least = nil, math.huge
    for _, e in ipairs(en.pairsOf(lot)) do
        local r    = {lt.dressed(id, seed, lot, e[1], e[2])}
        local home = r[1] and r[1].parts[1]
        local cfg  = home and Window.parse(home.dyn.windows)
        local top  = cfg and cfg.hollow and en.top(home, r[2], 0.0, lot.zAt)
        local bad  = top and en.unfit(home, cfg, r[2], 0.0, top, lot.zAt) or 0
        if bad < least then best, least = r, bad end
        if bad == 0 then break end
    end
    return best[1], best[2], best[3]
end

function lt.lotOf(nodes, corner)
    local n, P, soft = #nodes, {}, {}
    for i, q in ipairs(nodes) do
        local sx, sy = C.sideAt(nodes, i)
        local h      = q[3] / 2.0
        P[i]             = {q[1] + sx * h, q[2] + sy * h}
        P[2 * n - i + 1] = {q[1] - sx * h, q[2] - sy * h}
    end
    for i = 2, n - 1 do soft[i], soft[2 * n - i + 1] = true, true end
    local runs                    = {{1, n, "street"}, {n, n + 1, (corner == "end") and "street" or "party"}, {n + 1, 2 * n, "back"}, {2 * n, 1, (corner == "start") and "street" or "party"}}
    local used, walls, ids, prime = {}, {}, {}, nil
    for _, run in ipairs(runs) do
        local base  = roleBase[run[3]]
        used[base]  = (used[base] or 0) + 1
        local w     = {key = base .. used[base], role = run[3], at = run[1], to = run[2], len = 0.0, flat = (run[2] == run[1] % (2 * n) + 1) or n == 2, side = run[1] == n or run[1] == 2 * n}
        ids[run[1]] = w.key
        local i     = run[1]
        repeat
            local a, b = P[i], P[i % (2 * n) + 1]
            w.len      = w.len + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
            i          = i % (2 * n) + 1
        until i == run[2]
        walls[#walls + 1] = w
        if w.role == "street" and (not prime or w.len > prime.len) then prime = w end
    end
    local faceOf = {left = walls[3].key}
    if corner == "start" then faceOf.start = walls[4].key end
    if corner == "end" then faceOf["end"] = walls[2].key end
    return {pts = P, soft = soft, ids = ids, walls = walls, prime = prime, depth = nodes[1][3], faceOf = faceOf}
end

function lt.loopLot(nodes, depth)
    local P, walls, ids = {}, {}, {}
    local n             = #nodes - 1
    for i = 1, n do P[i] = {nodes[i][1], nodes[i][2]} end
    for i = 1, n do
        local a, b = P[i], P[i % n + 1]
        local w    = {key = "right" .. i, role = "street", at = i, to = i % n + 1, len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2), flat = true}
        ids[i]     = w.key
        walls[i]   = w
    end
    return {pts = P, soft = {}, ids = ids, walls = walls, prime = walls[1], depth = depth, loop = true}
end

function lt.boxTier(nodes, floors, wing)
    local lot   = lt.lotOf(nodes)
    local keyOf = {right = lot.walls[1].key, ["end"] = lot.walls[2].key, left = lot.walls[3].key, start = lot.walls[4].key}
    local fls   = {}
    for k, g in ipairs(floors) do
        local f = {H = g.H, wall = g.wall, rows = {}, mods = g.mods, free = g.free}
        for _, fl in ipairs(g.rows) do
            local o = shallowcopy(fl)
            o.face  = keyOf[fl.face or "right"]
            f.rows[#f.rows + 1] = o
        end
        fls[k] = f
    end
    return {shape = lot, floors = fls, wing = wing}
end

function lt.towerWings(d, p, lot)
    if lot.loop or not lot.faceOf or p.mass == "box" or p.mass == "setback" or p.mass == "podium" or p.mass == "stepped" then return {} end
    local r       = d.R.tower
    local L, W, n = d.L, d.W, p.n
    local m       = math.floor(L / d.FL + 0.5)
    local wl      = d.FL * math.max(1, math.floor(between(r, 1, ((p.mass == "L") and m - 1 or math.floor((m - 1) / 2)) + 0.999)))
    local ww      = 2.0 * d.FH * pick(r, {2, 2, 3})
    local wn      = (r() < 0.5) and n or math.max(2, math.floor(n * between(r, 0.4, 0.8)))
    local y       = W / 2.0 + ww / 2.0 + wingGap
    local xs      = (p.mass == "U") and {-(L - wl) / 2.0, (L - wl) / 2.0} or (p.mass == "T") and {0.0} or {((r() < 0.5) and -1.0 or 1.0) * (L - wl) / 2.0}
    local out     = {}
    for _, x in ipairs(xs) do
        local nodes = straight(wl, ww, x, y)
        local t     = lt.boxTier(nodes, tw.run(d, p, r, 1, wn, wl, ww, false, false), true)
        if lot.room and lot.room({{x - wl / 2.0, y - ww / 2.0}, {x + wl / 2.0, y - ww / 2.0}, {x + wl / 2.0, y + ww / 2.0}, {x - wl / 2.0, y + ww / 2.0}}) then out[#out + 1] = t end
    end
    return out
end

function lt.openEnds(lot, p)
    if lot.loop or not lot.faceOf then return end
    local used = 0
    for _, w in ipairs(lot.walls) do
        if w.key:match("^left") then used = used + 1 end
    end
    for _, e in ipairs({{2, "end"}, {4, "start"}}) do
        local w = lot.walls[e[1]]
        if w.role == "party" and not p.blank[e[2]] then
            used          = used + 1
            local old     = w.key
            w.role, w.key = "back", "left" .. used
            lot.ids[w.at] = w.key
            for f, k in pairs(lot.faceOf) do if k == old then lot.faceOf[f] = w.key end end
        end
    end
    if p.blank.left then lot.walls[3].blank = true end
end

function lt.ends(lot, at)
    local function mid(w)
        local a, b = lot.pts[w.at], lot.pts[w.to]
        return {(a[1] + b[1]) / 2.0 - at.x, (a[2] + b[2]) / 2.0 - at.y}
    end
    return {mid(lot.walls[4]), mid(lot.walls[2])}
end

function lt.step(id, seed)
    local k = kitOf(id)
    if not k then return nil end
    local FL, FH = tw.kitDims(k)
    local d      = design(id, lt.seed(seed), {lot = true, L = FL, W = 4.0 * FH})
    if not d then return nil end
    if d.fc then return C.roundTo(d.step, 1000) end
    if not d.hi then return nil end
    local p = tw.plan(d, d.R.tower)
    local t = p.tier[math.max(2, math.floor((p.n + 1) / 2))]
    if not (t and facade(t.wall)) then return nil end
    return C.roundTo((t.u or facadeL) / (t.bays or 1), 1000)
end

local function lotStyle(id, r)
    local k = kitOf(id)
    if not k or not usable(k) then return nil end
    local seed = math.floor(r() * (modulus - 2)) + 1
    local fr   = (k.chance.street > 0) and k.front or k.length
    local st   = {kit = id, seed = seed, front = between(r, fr[1], fr[2]), depth = between(r, k.width[1], k.width[2]), hi = tall(k) or nil}
    st.step    = lt.step(id, seed)
    if st.step then st.front = math.max(1, math.floor(st.front / st.step + 0.5)) * st.step end
    return st
end

local function reload()
    base, userNow = nil, nil
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

local function make(id, r, fit)
    local d = design(id, r, fit)
    if not d then return nil end
    local closed = #d.nodes > 3 and math.abs(d.nodes[1][1] - d.nodes[#d.nodes][1]) < 1e-6 and math.abs(d.nodes[1][2] - d.nodes[#d.nodes][2]) < 1e-6
    local lot    = closed and lt.loopLot(d.nodes, 2.0 * math.abs(d.nodes[1][1])) or lt.lotOf(d.nodes, fit and fit.corner and fit.corner.face)
    lot.corner   = fit and fit.corner
    lot.free     = not d.street
    local cl, cw = caps(fit)
    lot.room     = function(poly)
        for _, q in ipairs(poly) do
            if (cl and math.abs(q[1]) > cl / 2.0 + 1e-6) or (cw and q[2] > cw - d.W / 2.0 + 1e-6) then return false end
        end
        return true
    end
    local t, at = dress(d.kid, math.floor(r() * 2147483645) + 1, lot)
    if not t then return nil end
    t.street  = d.street or nil
    t.ends    = (not lot.loop) and lt.ends(lot, at) or nil
    t.endKeys = t.ends and {lot.walls[4].role == "party" and lot.walls[4].key, lot.walls[2].role == "party" and lot.walls[2].key} or nil
    return t
end

M.valueFields = valueFields
M.ranges      = ranges
M.chanceKeys  = chanceKeys
M.extraKeys   = extraKeys
M.types       = types
M.list        = list
M.kitOf       = kitOf
M.valueOf     = valueOf
M.defaultOf   = defaultOf
M.edited      = edited
M.set         = set
M.reset       = reset
M.flagOn      = flagOn
M.setFlag     = setFlag
M.kitOn       = kitOn
M.setKitOn    = setKitOn
M.usable      = usable
M.active      = active
M.newKit      = newKit
M.copyKit     = copyKit
M.removeKit   = removeKit
M.wallValue   = wallValue
M.parkWalls   = parkWalls
M.parkFloor   = parkFloor
M.modelOf     = modelOf
M.design      = design
M.least       = least
M.make        = make
M.dress       = dress
M.fitEntry    = fitEntry
M.lotStep     = lt.step
M.lotStyle    = lotStyle
M.reload      = reload

return M
