-- =============================================================================
-- MaGE - building styles the generator draws new buildings from
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Window  = require("editor/mage/core/Window")
local Modules = require("editor/mage/core/Modules")
local Texture = require("editor/mage/core/Texture")
local C       = require("editor/mage/core/Common")
local B       = require("editor/mage/modules/Building")
local BA      = require("editor/mage/modules/BuildingArchitect")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local kitFile     = "/lua/ge/extensions/editor/mage/config/kits.json"
local userFile    = "/settings/mage/kits.json"
local packDir     = Modules.packRoot .. "vanilla_windows/"
local listMax     = 64
local modulus     = 2147483647
local userAge     = 2.0
local facadeH     = 3.2
local facadeL     = 12.8
local topClear    = 0.2
local doorClear   = 0.2
local minGap      = 0.5
local wingGap     = 0.02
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
local propPad     = 0.3
local propEdge    = 0.3
local propLow     = 0.5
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
    base     = {1, 2, 2, 3},
    top      = {0, 1, 1, 2},
    blank    = "fac:highrise_plaster",
    course   = {bandDae, "G_C_SC_01_300x20", "G_C_SC_02_300x26", "R_HS_A_SC_01_600x20", "course_band_558x20"},
    cornice  = {"G_C_RC_01_300x90", "G_C_RC_02_300x60", bandDae},
    corner   = {flatCorner, "G_C_CO_02_60X300", "R_HS_A_CO_01_10x300", "R_HS_A_CO_02_10x300", "R_HS_A_CO_03_20x300"},
    pilaster = {"flat_pilaster_10x50"},
    modMax   = 10,
    tall     = {3.2, 4.4},
    lobbySill = {0.3, 0.6},
    stepped   = 0.12,
    stepFrom  = {0.6, 0.75},
    stepMax   = 3,
    lobbyArch = 0.3,
    plinth    = 0.5,
    divMin   = 2.5,
    count    = 20,
    podium   = 0.15,
    pent     = 0.4,
    grid     = 0.9,
    grids    = {"grid", "grid", "columns", "ribbons"},
    ring     = 0.01,
    hex      = 0.01,
    ringSeg  = 24,
    ringWall = 1.0,
}
local famWords    = {{"wood", {"wood", "cladding", "weatherboard", "plank", "plywood"}}, {"brick", {"brick"}}, {"stone", {"stone", "rock", "marble"}},
                     {"metal", {"metal", "tin", "corrugat", "zinc", "sheet", "plates", "galvan"}}, {"concrete", {"concrete", "blockwall", "cinderblock", "precast", "tunnel", "canal", "slabs"}}}
local roofWords   = {"tin", "corrugat", "zinc", "cladding", "roof"}
local famFrames   = {wood = {wood = true}, metal = {metal = true}, plaster = {concrete = true, stone = true, wood = true}, brick = {concrete = true, stone = true},
                     stone = {stone = true, concrete = true}, concrete = {concrete = true, metal = true}}
local famFrame    = {wood = "wood", metal = "metal", plaster = "concrete", brick = "stone", stone = "stone", concrete = "concrete"}
local plainFams   = {wood = true, metal = true}
local unitFams    = {plaster = true, stone = true, brick = true}

local listFields  = {"walls", "ground", "bases", "trims", "windows", "french", "arched", "doors", "shop", "park", "roofMats", "frames", "forms", "wallColors",
                     "accentColors", "roofs"}
local valueFields = {walls = true, ground = true, bases = true, trims = true, roofMats = true}
local colorFields = {wallColors = true, accentColors = true}
local weighted    = {roofs = true}
local roofShapes  = {flat = true, gable = true, hip = true, shed = true}
local formKeys    = {[""] = true, sill = true, lintel = true, quoins = true, keystone = true}
local chanceKeys  = {"street", "parking", "through", "wing", "setback", "round", "bays", "shop", "mixed", "narrow", "short"}
local extraKeys   = {"balcony", "french", "arch", "ac", "flowers", "pots", "awning", "plinth", "course", "roofborder", "corbel", "pipe", "stairs", "roofac", "roofdish",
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

local function cleanKit(t)
    if type(t) ~= "table" then return nil end
    local k = {label = type(t.label) == "string" and t.label ~= "" and t.label:sub(1, 60) or nil, type = type(t.type) == "string" and t.type:match("^[%w_]+$") or nil}
    for _, f in ipairs(listFields) do k[f] = cleanList(f, t[f]) end
    for _, r in ipairs(rangeKeys) do k[r] = cleanRange(r, t[r]) or {ranges[r][3][1], ranges[r][3][2]} end
    k.chance = cleanOdds(chanceKeys, t.chance)
    k.extras = cleanOdds(extraKeys, t.extras)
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
            k.id, k.builtin = id, true
            base.kits[id]   = k
            base.order[#base.order + 1] = id
        end
    end
    for _, p in ipairs(Modules.packKits()) do
        local k  = cleanKit(p.kit)
        local id = "pack:" .. p.dir:match("([^/]+)/$") .. ":" .. p.key
        if k and not base.kits[id] then
            k.id, k.builtin, k.pack = id, true, p.dir
            base.kits[id]           = k
            base.order[#base.order + 1] = id
        end
    end
    table.sort(base.order)
    return base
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
    local out = {types = d.types, off = d.off, edits = d.edits, custom = {}}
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
    return out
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
    return user().off[id] ~= true
end

local function setKitOn(id, on)
    return edit(function(d) d.off[id] = (not on) or nil end)
end

local function known(tags, key)
    for _, t in ipairs(tags) do
        if t.key == key then return true end
    end
    return false
end

local function usable(k)
    if #k.walls == 0 then return false end
    return #k.windows > 0 or #k.doors > 0 or #k.park > 0 or #k.shop > 0
end

local function active()
    local out = {}
    for _, id in ipairs(list()) do
        local k = kitOf(id)
        local t = not k.type or not known(types(), k.type) or flagOn("types", k.type)
        if t and kitOn(id) and usable(k) then out[#out + 1] = id end
    end
    return out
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
        k.label        = label or src.label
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

local function facade(v)
    local t = Texture.parse(v)
    return t ~= nil and t.cell ~= nil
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

local function parkRow(k, r, G, W, at, face, through, look)
    local m = modelOf(pick(r, k.park) or "")
    if not m or W < parkMinW then return nil end
    local w, h = m.w, m.h
    local up   = nil
    if m.atlas then
        w = near(between(r, parkW[1], parkW[2]), parkStep)
        h = math.min(down(G - parkTop, parkStep), near(between(r, parkH[1], parkH[2]), parkStep))
        if h < parkH[1] then return nil end
        if Modules.rolls(m.path) then
            local q = r()
            if q < parkOdds[1] then
                up = nil
            elseif q < parkOdds[2] then
                up = near(between(r, 0.1, 0.4), upStep) / h
            elseif h >= parkClear + 0.1 then
                up = (h - math.min(0.4, h - parkClear)) / h
            end
            if up then up = math.max(0.01, math.min(0.95, up)) end
        end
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

local function part(nodes, H, z, dyn)
    local p = {dims = {}, dyn = dyn, nodes = {}}
    for _, n in ipairs(nodes) do p.nodes[#p.nodes + 1] = {n[1], n[2], z, n[3], H, 0, 0, 1} end
    return p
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

local function stack(parts, plan, below, host)
    local z, key0, last = plan.z or 0.0, nil, below
    for i, f in ipairs(plan.floors) do
        z       = z + f.H
        local d = B.newData(last)
        if i == 1 then d.host = host end
        if (i == 1 and plan.free) or f.free then d.snap.path, d.snap.width = false, false end
        local cfg = newCfg(f.rows, f.ends)
        for key, fields in pairs(f.mods or {}) do
            if fields.front then
                local fl                   = shallowcopy(fields)
                local fs                           = {[fl.onFace or "right"] = true}
                if fl.alsoFace then fs[fl.alsoFace] = true end
                fl.front, fl.onFace, fl.alsoFace = nil, nil, nil
                frontOnly(cfg, key, fl, fs)
            else
                mod(cfg, key, fields)
            end
        end
        if f.walls then cfg.walls = f.walls end
        parts[#parts + 1] = part(f.nodes or plan.nodes, f.H, z, {ends = "on", wall = f.wall, walk = plan.walk, windows = Window.encode(cfg), building = B.encode(d)})
        last              = d.key
        key0              = key0 or d.key
    end
    return key0, last, z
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
    a                 = C.roundTo(a, 1000)
    local c           = p.width / 2.0 + (L - p.width) * a
    p.at              = a
    taken[#taken + 1] = {c - p.width / 2.0, c + p.width / 2.0}
    return p
end

local function spanRow(win, face, a, b)
    local o                                = winRow(win)
    o.face, o.count, o.lead, o.tail, o.gap = face, 1, C.roundTo(math.max(0.0, a - endSlack), 1000), C.roundTo(math.max(0.0, b - endSlack), 1000), minGap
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
        if ok then rows[#rows + 1] = spanRow(win, face, c0, L - c1) end
    end
end

local function spansOf(rows, L, face)
    local out = {}
    for _, fl in ipairs(rows) do
        if (fl.face or face) == face or (fl.park == "through" and face == "left") then
            local u0, u1 = Window.rowRange(fl, 0.0, L, rowMargin)
            for _, ab in ipairs(Window.rowSpans(fl, u0, u1)) do
                local a, b    = u0 + ab[1], u0 + ab[2]
                out[#out + 1] = {a, b, fl.ext or 0.0, (not fl.at) and (a + b) / 2.0 or nil, (not fl.at) and fl.sill or nil}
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

local function propSize(key)
    local m = Modules.model(Modules.defaults[key])
    if not m then return nil end
    return {w = m.hi.x - m.lo.x, h = m.hi.z - m.lo.z, lo = m.lo.z, hi = m.hi.z}
end

local function pinAt(list, u, v, z)
    list[#list + 1] = {u = C.roundTo(u, 1000), v = C.roundTo(v, 1000), z = C.roundTo(z, 1000)}
end

local function addPin(f, key, u, v, z)
    f.mods[key] = f.mods[key] or {only = true, pins = {}}
    local m     = f.mods[key]
    m.pins      = m.pins or {}
    pinAt(m.pins, u, v, z)
end

local function propsOn(f, r, ctx)
    local H, W, L  = f.H, ctx.W, ctx.L
    local ac, dish = ctx.ac and propSize("ac"), ctx.dish and propSize("dish")
    local fl       = ctx.flowers and propSize("flowers")
    for _, face in ipairs({"right", "left"}) do
        local v      = (face == "right") and -(W / 2.0 + 0.05) or (W / 2.0 + 0.05)
        local spans  = spansOf(f.rows, L, face)
        local free   = freeOf(spans, L, face == "right" and ctx.busy or nil)
        local used   = {}
        local ground = ctx.i == 1
        if ac and not ground then
            local odds = ctx.acOdds
            for gi, g in ipairs(free) do
                if g[2] - g[1] >= ac.w and r() < odds then
                    local z = between(r, propLow, math.max(propLow, H - propLow - ac.h))
                    addPin(f, "ac", (g[1] + g[2]) / 2.0, v, z - ac.lo)
                    used[gi] = true
                end
            end
            for _, s in ipairs(spans) do
                if s[4] and s[5] and not ctx.noUnder[face] and r() < odds * 0.5 then
                    local z = s[5] - propUnder - ac.h
                    if z >= propLow then addPin(f, "ac", s[4], v, z - ac.lo) end
                end
            end
        end
        if dish and ctx.dishLeft > 0 and not (ctx.top and ctx.pitched) then
            for gi, g in ipairs(free) do
                if not used[gi] and ctx.dishLeft > 0 and g[2] - g[1] >= dish.w and r() < 0.35 then
                    local z = between(r, propLow, math.max(propLow, H - propLow - dish.h))
                    addPin(f, "dish", (g[1] + g[2]) / 2.0, v, z - dish.lo)
                    ctx.dishLeft = ctx.dishLeft - 1
                    used[gi]     = true
                end
            end
        end
        if fl and not ctx.noUnder[face] then
            for _, s in ipairs(spans) do
                if s[4] and s[5] and r() < ctx.flowerOdds then addPin(f, "flowers", s[4], v, s[5] - flowerGap) end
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
                        end
                        out[#out + 1] = o
                    end
                end
            end
        end
    end
    return out
end

local function pillarSpace(r, lens)
    local pw   = Modules.size(Modules.defaults.pillar) or 1.0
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
    local R = streams(r)
    local k = kitOf(id)
    if not k or not usable(k) then return nil end
    local refs = {}
    for _, ref in ipairs(k.walls) do
        if wallValue(ref) then refs[#refs + 1] = ref end
    end
    local wref = pick(R.wall, refs)
    if not wref then return nil end
    local wall   = wallValue(wref)
    local fam    = famOf(wref)
    local hi     = facade(wall) or k.type == "highrise"
    local ground, lobby = nil, nil
    if hi then
        local gs = {}
        for _, ref in ipairs(k.ground) do
            if wallValue(ref) then gs[#gs + 1] = ref end
        end
        local gref = pick(R.wall, gs)
        ground     = gref and wallValue(gref)
        if ground and not facade(ground) then
            ground   = tw.plain(k, R.ground, gref) or ground
            lobby    = tw.lobbyPlan(k, R.ground, gref)
        end
    end
    if not hi and tinted(fam, wref) then wall = tintValue(wall, pick(R.color, k.wallColors)) end
    ground      = ground or wall
    local trims = {}
    for _, ref in ipairs(k.trims) do trims[#trims + 1] = wallValue(ref) end
    local accent     = (not hi) and tintValue(pick(R.color, trims), pick(R.color, k.accentColors)) or nil
    local street     = not hi and R.size() < k.chance.street
    local n          = math.floor(between(R.size, k.floors[1], k.floors[2] + 0.999))
    local H          = hi and facadeH or C.roundTo(between(R.size, k.floor[1], k.floor[2]), 10)
    local capL, capW = caps(fit)
    local L          = within(R.size, street and k.front or k.length, capL)
    local W          = within(R.size, k.width, capW)
    if not (L and W) then return nil end
    if hi then
        L = math.max(1, math.floor(L / facadeL + 0.5)) * facadeL
        W = math.max(2, math.floor(W / (2.0 * facadeH) + 0.5)) * 2.0 * facadeH
        if capL then L = math.min(L, down(capL, facadeL)) end
        if capW then W = math.min(W, down(capW, 2.0 * facadeH)) end
        if L < facadeL or W < 4.0 * facadeH then return nil end
    else
        L, W = C.roundTo(L, 10), C.roundTo(W, 10)
        if capL then L = math.min(L, down(capL, 0.1)) end
        if capW then W = math.min(W, down(capW, 0.1)) end
    end
    local shop    = R.size() < k.chance.shop
    local G       = (shop and not hi) and math.max(H, C.roundTo(between(R.size, 3.6, 4.2), 10)) or H
    local roundOn = not hi and not street and n <= 6 and R.shape() < k.chance.round
    local nodes   = roundOn and arc(L, W, math.rad(between(R.shape, 40, 90))) or straight(L, W)
    local cn      = (not roundOn) and fit and fit.corner or nil
    local loop    = hi and tw.loop(R.shape, math.min(math.max(L, W), capL or math.huge, capW or math.huge)) or nil
    nodes         = loop or nodes
    local look    = looks(k, R.look, fam)
    look.fam      = fam
    local pil     = nil
    if not hi and not roundOn and n >= 2 then
        local q = R.shape()
        if q < k.chance.narrow then pil = "narrow" elseif q < k.chance.narrow + k.chance.short then pil = "short" end
    end
    local on      = {}
    for _, key in ipairs(extraKeys) do on[key] = R.extras() < k.extras[key] end
    local roofs = {}
    for _, s in ipairs(k.roofs) do
        if s == "flat" or (not roundOn and not hi and (s ~= "hip" or not street)) or (hi and not loop and s == "hip") then roofs[#roofs + 1] = s end
    end
    local roof = pick(R.roof, roofs) or "flat"
    local mats = {}
    for _, ref in ipairs(k.roofMats) do
        if roofOK(ref, k.walls) then mats[#mats + 1] = wallValue(ref) end
    end
    local rmat = pick(R.roof, mats)
    if roof ~= "flat" and not rmat then roof = "flat" end
    local win    = (#k.windows > 0 and not hi) and pickWin(k, R.win, k.windows, H, look, sillMin, sillMax) or nil
    local cols   = (win and not roundOn) and columns(L, win.w, win.ext, R.win) or nil
    local free   = cols and R.win() > colOdds
    local bayOn  = not hi and not roundOn and n >= 3 and L >= 6.0 and win and not win.unit and R.bays() < k.chance.bays
    local plan   = bayOn and bayPlan(R.bays, L, win.w) or nil
    local french = (cols and on.french and #k.french > 0) and pickWin(k, R.win, k.french, H, look, frenchSill, frenchSill) or nil
    if french and (french.w + 2.0 * french.ext > cols.b - winGapMin or french.h < win.h) then french = nil end
    local arched = nil
    if cols and on.arch and #k.arched > 0 and n >= 2 then
        local al = shallowcopy(look)
        al.f     = (look.f ~= "0") and look.f or famFrame[fam] or "stone"
        arched   = pickWin(k, R.win, k.arched, H, al, win.sill, win.sill)
        if arched and arched.w > cols.b - winGapMin then arched = nil end
    end
    local other = nil
    if win and R.win() < familyOdds then
        other = pickWin(k, R.win, k.windows, H, look, sillMin, sillMax)
        if other and (other.w > win.w or win.w - other.w > 0.15 or other.ext > win.ext) then other = nil end
    end
    local sink    = (R.win() < sinkOdds) and C.roundTo(between(R.win, 0.1, sinkMax), 100) or nil
    local courses = (fam ~= "wood" and not hi) and ((look.form and "all") or (on.course and "first")) or nil
    local corner  = (on.corner and not hi) and true or nil
    local floors  = {}
    local ctx     = {W = W, L = L, ac = on.ac and not hi, dish = on.dish and not hi, flowers = on.flowers and not hi, dishLeft = 1 + math.floor(R.props() * 3),
                     acOdds = between(R.props, 0.2, 0.5), flowerOdds = between(R.props, 0.1, 0.4), pitched = roof ~= "flat", noUnder = {}}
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
    local busy   = {}
    local cnCols = nil
    for i = 1, n do
        local f     = {H = (i == 1) and G or H, wall = (i == 1) and ground or wall, rows = {}, mods = {}}
        ctx.noUnder = {}
        local up    = (i == n and arched) or (i > 1 and french) or (i == n and other) or win
        if i == 1 then
            local doorJ  = cols and pick(R.ground, {math.ceil(cols.n / 2.0), 1, cols.n}) or nil
            local doorAt = pick(R.ground, {0.5, 0.25, 0.75})
            local parkOn = #k.park > 0 and R.ground() < k.chance.parking and not roundOn and W >= parkMinW and pil ~= "narrow"
            local taken  = {right = {}, left = {}}
            if cn then taken[cn.face] = {} end
            if parkOn then
                doorAt = pick(R.ground, {0.12, 0.88})
                doorJ  = cols and ((doorAt < 0.5) and 1 or cols.n) or nil
            end
            local side = (cn and cn.door) and cn.face or "right"
            local door = doorRow(k, R.ground, f.H, (side == "right") and doorAt or C.roundTo(between(R.corner, 0.3, 0.7), 1000), side, look)
            if door and doorJ and side == "right" then door.at, door.lead, door.tail = colAt(cols, doorJ, door.width, L), 0.0, 0.0 end
            if door then
                f.rows[#f.rows + 1] = door
                local len                   = (side == "right") and L or W
                local c                     = door.width / 2.0 + (len - door.width) * door.at
                taken[side][#taken[side] + 1] = {c - door.width / 2.0, c + door.width / 2.0}
            end
            if parkOn then
                local through = R.ground() < k.chance.through
                local faceP   = "right"
                local q       = R.ground()
                if q < 0.2 then faceP = "left" elseif q < 0.3 and not street and not cn then faceP = pick(R.ground, {"start", "end"}) end
                local at = (doorAt < 0.5) and between(R.ground, 0.45, 0.75) or between(R.ground, 0.25, 0.55)
                local p  = parkRow(k, R.ground, f.H, W, at, faceP, through and faceP == "right", look)
                if p and taken[faceP] then p = placed(p, taken[faceP], L, at) end
                if p and p.park == "through" then taken.left[#taken.left + 1] = taken.right[#taken.right] end
                if p then
                    f.rows[#f.rows + 1] = p
                    local room = math.floor(L / parkPer) * 2
                    if faceP == "right" and room >= 2 and R.ground() < 0.4 then
                        local p2 = parkRow(k, R.ground, f.H, W, p.at, "right", false, look)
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
                gw = gw or gwin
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
            if on.awning and shop then f.mods.awning = {front = true, alsoFace = cn and cn.face or nil} end
            if on.plinth and not hi then
                local bv = {}
                for _, ref in ipairs(k.bases) do
                    if famOf(ref) ~= fam then bv[#bv + 1] = wallValue(ref) end
                end
                local b = pick(R.ground, bv)
                if b then f.mods.plinth = painted(b, {dae = bandDae, size = C.roundTo(between(R.ground, 1.0, 3.0), 10)}) end
            end
            if on.stairs and not hi and door and door.at then f.mods.stairs = {front = true, onFace = door.face} end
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
                local jul      = R.props() < 0.4
                f.mods.balcony = {front = true, every = 1, wide = C.roundTo(french.w + 2.0 * french.ext + (jul and 0.1 or between(R.props, 0.5, 1.0)), 100)}
            end
            if by then
                f.mods.course = painted(wall, bays(plan, L, H))
                for _, b in ipairs(plan.list) do busy[#busy + 1] = {b.c - b.bw / 2.0, b.c + b.bw / 2.0} end
            elseif (courses == "all" or (courses == "first" and i == 2)) then
                f.mods.course = painted(accent)
            end
        end
        if not hi and corner then f.mods.corner = painted(accent, {dae = flatCorner}) end
        if not hi then
            ctx.i, ctx.top, ctx.busy = i, i == n, busy
            propsOn(f, R.props, ctx)
            if on.corbel and i > 1 then f.mods.corbel = {} end
        end
        if i == n then
            if roof == "flat" then
                for _, key in ipairs({"roofborder", "roofac", "roofdish", "pipe", "pots"}) do
                    if on[key] then f.mods[key] = (key == "roofborder") and painted(accent) or {} end
                end
            else
                local pitch = between(R.roof, math.max(5.0, k.pitch[1]), math.max(5.0, k.pitch[2]))
                if roof == "shed" then pitch = math.min(pitch, shedMax, math.deg(math.atan(shedRise / math.max(1.0, W)))) end
                f.mods.roof = {shape = roof, pitch = C.roundTo(pitch, 1), over = C.roundTo(between(R.roof, 0.2, 0.6), 100), mat = rmat}
                if on.gutter then f.mods.gutter = {} end
                if on.pipe then f.mods.pipe = {} end
            end
        end
        floors[#floors + 1] = f
    end
    if pil == "narrow" then
        local cut       = C.roundTo(math.min(between(R.shape, pillarCut[1], pillarCut[2]), W * 0.4), 10)
        floors[1].nodes = straight(L, W - cut, 0.0, cut / 2.0)
    elseif pil == "short" then
        local e    = C.roundTo(math.min(between(R.shape, pillarCut[1], pillarCut[2]), L * 0.25), 10)
        local rows = shorter(floors[1].rows, L, e)
        local door = false
        for _, fl in ipairs(rows) do door = door or fl.at ~= nil end
        if door then
            floors[1].nodes, floors[1].rows = straight(L - 2.0 * e, W), rows
        else
            pil = nil
        end
    end
    if pil then
        floors[2].free        = true
        floors[2].mods.pillar = {space = pillarSpace(R.shape, {L, W})}
    end
    local facs = {}
    for _, ref in ipairs(refs) do
        local v = wallValue(ref)
        if hi and facade(v) then facs[#facs + 1] = v end
    end
    return {k = k, R = R, loop = loop ~= nil, capL = capL, capW = capW, n = n, H = H, G = G, L = L, W = W, hi = hi, nodes = nodes, floors = floors, wall = wall, wref = wref, fam = fam, ground = ground, look = look, win = win,
            roof = roof, rmat = rmat, round = roundOn, street = street, cols = cols, accent = accent, plan = plan, walk = wallValue("van:m_gm_concrete_plain"), pil = pil,
            facs = facs, lobby = lobby, on = on, corner = cn}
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
    local cn   = d.corner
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

function tw.loop(r, size)
    local q    = r()
    local kind = (q < tw.ring and "ring") or (q < tw.ring + tw.hex and "hex") or nil
    if not kind then return nil end
    local room = size - tw.ringWall
    local seg, rad
    if kind == "hex" then
        seg = 6
        rad = (room >= 2.0 * facadeL) and facadeL or 2.0 * facadeH
        if 2.0 * rad > room then return nil end
    else
        seg        = tw.ringSeg
        local half = math.sin(math.pi / seg)
        local k    = math.floor(room * seg * half / facadeL + 1e-9)
        if k < 3 then return nil end
        rad = facadeL * k / (2.0 * seg * half)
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

function tw.modTier(k, r, wall, ref, list, look, H)
    if not wall or #list == 0 then return nil end
    look      = look or looks(k, r, famOf(ref))
    look.fam  = look.fam or famOf(ref)
    local win = pickWin(k, r, list, H or facadeH, look, sillMin, sillMax)
    if not win then return nil end
    return {wall = wall, win = win, cols = {}, H = H, split = pick(r, {1, 1, 2, 3})}
end

function tw.lobbyPlan(k, r, ref)
    local fam  = famOf(ref)
    local look = looks(k, r, fam)
    look.fam   = fam
    look.f     = look.ground
    local list = (#k.arched > 0 and r() < tw.lobbyArch) and k.arched or k.windows
    local win  = pickWin(k, r, list, facadeH, look, tw.lobbySill[1], tw.lobbySill[2]) or pickWin(k, r, k.windows, facadeH, look, tw.lobbySill[1], tw.lobbySill[2])
    if not win then return nil end
    local bv   = {}
    for _, b in ipairs(k.bases) do
        if b ~= ref then bv[#bv + 1] = wallValue(b) end
    end
    local b    = (r() < tw.plinth) and pick(r, bv) or nil
    return {win = win, plinth = b and painted(b, {dae = bandDae, size = C.roundTo(between(r, 1.0, 3.0), 10)}) or nil}
end

function tw.lobbyRows(rows, lb, L, W, r, blank, cnFace)
    local taken = {right = {}, left = {}, start = {}, ["end"] = {}}
    local len   = {right = L, left = L, start = W, ["end"] = W}
    local out   = {}
    for _, fl in ipairs(rows) do
        if fl.at then
            out[#out + 1] = fl
            local face    = fl.face or "right"
            local c       = fl.width / 2.0 + (len[face] - fl.width) * fl.at
            local span    = {c - fl.width / 2.0, c + fl.width / 2.0}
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
    local ce   = (not ends or cnFace) and columns(W, win.w, win.ext, r)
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
    return t and {wall = v, bays = t.bays or 1} or nil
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
                c          = columns(fc[2], win.w, win.ext, r) or false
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
            if t.bays % kk == 0 and facadeL * kk / t.bays >= tw.divMin then ks[#ks + 1] = kk end
        end
        t.kk = pick(r, ks) or t.bays
    end
    local sp = C.roundTo(facadeL * t.kk / t.bays, 1000)
    return painted(p.trim, {dae = pl.dae, wide = pl.wide, faces = tw.faces(p.blank, false), more = {{from = C.roundTo(sp - pl.wide / 2.0, 1000), space = sp, count = tw.count}}})
end

function tw.plan(d, r)
    local k, n = d.k, d.n
    local p    = {trim = tw.trim(k, r), blank = {}, tier = {}, band = {}, extras = {}}
    for _, key in ipairs({"roofac", "roofdish", "pipe", "pots"}) do p.extras[key] = d.floors[#d.floors].mods[key] end
    local grid  = not facade(d.wall) and #d.facs > 0 and (r() < tw.grid or d.L > 3.0 * facadeL)
    local shaft = (facade(d.wall) and tw.facTier(d.wall)) or ((grid or d.loop) and #d.facs > 0 and tw.facTier(pick(r, d.facs)))
                  or tw.modTier(k, r, tw.plain(k, r, d.wref), d.wref, k.windows, d.look)
    if not shaft then shaft = tw.facTier(pick(r, d.facs) or wallValue(tw.blank)) end
    if shaft.win then n = math.min(n, tw.modMax) end
    local nb        = math.min(pick(r, tw.base), math.max(1, n - 3))
    local nt        = math.max(0, math.min(pick(r, tw.top), n - nb - 2))
    local base, top = shaft, shaft
    local q         = r()
    if nb >= 2 and q < 0.45 and #k.bases > 0 then
        local ref  = pick(r, k.bases)
        local list = (#k.arched > 0 and r() < 0.5) and k.arched or k.windows
        base       = tw.modTier(k, r, tw.plain(k, r, ref), ref, list, nil, C.roundTo(between(r, tw.tall[1], tw.tall[2]), 10)) or shaft
    elseif nb >= 2 and q < 0.75 and #d.facs > 1 then
        base = tw.facTier(other(r, d.facs, shaft.wall))
    end
    q = r()
    if nt > 0 and q < 0.4 and #d.facs > 1 then
        top = tw.facTier(other(r, d.facs, shaft.wall, base.wall))
    elseif nt > 0 and q < 0.7 then
        local refs = {}
        for _, ref in ipairs(k.trims) do refs[#refs + 1] = ref end
        for _, ref in ipairs(k.bases) do refs[#refs + 1] = ref end
        local ref = pick(r, refs)
        top       = tw.modTier(k, r, tw.plain(k, r, ref), ref, k.windows, nil) or shaft
    end
    if d.on.balcony and #k.french > 0 and (shaft.win or base.win or top.win) then
        local fr = pickWin(k, r, k.french, facadeH, d.look, frenchSill, frenchSill)
        if fr then
            for _, t in ipairs({shaft, base, top}) do
                if t.win then t.french = fr end
            end
            p.balcony = {front = true, every = pick(r, {1, 1, 2}), wide = C.roundTo(fr.w + 2.0 * fr.ext + between(r, 0.5, 1.0), 100)}
        end
    end
    local mid, cut = shaft, nil
    if not shaft.win and n - nb - nt >= 6 and #d.facs > 1 and r() < 0.25 then
        cut = nb + math.floor((n - nb - nt) * between(r, 0.35, 0.65)) + 1
        mid = tw.facTier(other(r, d.facs, shaft.wall))
    end
    for i = 2, n do
        p.tier[i] = (i <= nb and base) or (i > n - nt and top) or ((cut and i >= cut) and mid) or shaft
    end
    p.bandDae      = pick(r, tw.course)
    p.bandSize     = C.roundTo((p.bandDae == bandDae) and between(r, 1.0, 2.5) or between(r, 0.8, 1.3), 100)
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
    p.blankWall = (r() < 0.5 and bref) and tw.plain(k, r, bref) or wallValue(tw.blank) or p.trim
    local cdae  = pick(r, tw.cornice)
    p.cornice   = {dae = cdae, size = C.roundTo((cdae == bandDae) and between(r, 1.5, 3.5) or between(r, 0.8, 1.4), 100)}
    q           = r()
    local sb    = k.chance.setback
    if n >= 6 and q < sb then
        p.mass = "setback"
    elseif n >= 5 and nb >= 2 and q < sb + tw.podium and (not d.capL or d.L + facadeL <= d.capL) and (not d.capW or d.W + 2.0 * facadeH <= d.capW) then
        p.mass = "podium"
    elseif n >= 8 and d.L >= 2.0 * facadeL and d.W >= 6.0 * facadeH and q < sb + tw.podium + tw.stepped then
        p.mass = "stepped"
    elseif r() < k.chance.wing then
        local m = d.L / facadeL
        p.mass  = pick(r, (m >= 3) and {"L", "L", "U", "T"} or (m >= 2) and {"L"} or {"box"})
    else
        p.mass = "box"
    end
    p.pent          = r() < tw.pent
    p.n, p.nb, p.nt = n, nb, nt
    local tr        = d.floors[#d.floors].mods.roof
    if tr and (nt > 0 and top or shaft).win and not d.loop then
        p.roof, p.pent, p.extras = tr, false, {}
    end
    if d.loop then
        local flat = shaft.win and tw.facTier(pick(r, d.facs) or wallValue(tw.blank)) or shaft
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
        f = {H = t.H or facadeH, wall = t.wall, rows = t.win and tw.rows(t, L, W, r, p.blank) or {}, mods = {}}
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

function tw.wings(d, p, r, parts, root)
    local L, W, n = d.L, d.W, p.n
    local m       = math.floor(L / facadeL + 0.5)
    local wl      = facadeL * math.max(1, math.floor(between(r, 1, ((p.mass == "L") and m - 1 or math.floor((m - 1) / 2)) + 0.999)))
    local ww      = 2.0 * facadeH * pick(r, {2, 2, 3})
    local wn      = (r() < 0.5) and n or math.max(2, math.floor(n * between(r, 0.4, 0.8)))
    local y       = W / 2.0 + ww / 2.0 + wingGap
    if d.capW and W + ww + wingGap > d.capW then return end
    local xs      = (p.mass == "U") and {-(L - wl) / 2.0, (L - wl) / 2.0} or (p.mass == "T") and {0.0} or {((r() < 0.5) and -1.0 or 1.0) * (L - wl) / 2.0}
    for _, x in ipairs(xs) do
        stack(parts, {nodes = straight(wl, ww, x, y), floors = tw.run(d, p, r, 1, wn, wl, ww, false, false), walk = d.walk}, nil, root)
    end
end

local function tower(d, r, parts)
    local p    = tw.plan(d, r)
    local n    = p.n
    local L, W = d.L, d.W
    local root, top, z, topL, topW
    if d.loop then
        stack(parts, {nodes = d.nodes, floors = tw.run(d, p, r, 1, n, L, W, false, true), walk = d.walk})
        return
    end
    if p.mass == "setback" then
        local s      = math.max(p.nb + 1, math.floor(n * between(r, 0.55, 0.8)))
        local L2, W2 = math.max(facadeL, L - facadeL), math.max(2.0 * facadeH, W - 2.0 * facadeH)
        root, top, z = stack(parts, {nodes = d.nodes, floors = tw.run(d, p, r, 1, s, L, W, true, false), walk = d.walk})
        root, top, z = stack(parts, {nodes = straight(L2, W2), floors = tw.run(d, p, r, s + 1, n, L2, W2, false, true), walk = d.walk, z = z, free = true}, top)
        topL, topW   = L2, W2
    elseif p.mass == "stepped" then
        local s     = math.max(p.nb + 1, math.floor(n * between(r, tw.stepFrom[1], tw.stepFrom[2])))
        local steps = {}
        local sL, sW = L, W
        while #steps < tw.stepMax and sL - facadeL >= facadeL and sW - 2.0 * facadeH >= 2.0 * facadeH do
            sL, sW            = sL - facadeL, sW - 2.0 * facadeH
            steps[#steps + 1] = {L = sL, W = sW}
        end
        local left  = n - s
        while #steps > left do steps[#steps] = nil end
        root, top, z = stack(parts, {nodes = d.nodes, floors = tw.run(d, p, r, 1, s, L, W, true, #steps == 0), walk = d.walk})
        topL, topW   = L, W
        local from   = s + 1
        for j, st in ipairs(steps) do
            local to     = (j == #steps) and n or (from + math.max(1, math.floor((n - from + 1) / (#steps - j + 1))) - 1)
            root, top, z = stack(parts, {nodes = straight(st.L, st.W), floors = tw.run(d, p, r, from, to, st.L, st.W, false, j == #steps), walk = d.walk, z = z, free = true}, top)
            topL, topW   = st.L, st.W
            from         = to + 1
        end
    elseif p.mass == "podium" then
        local PL, PW = L + facadeL, W + 2.0 * facadeH
        root, top, z = stack(parts, {nodes = straight(PL, PW), floors = tw.run(d, p, r, 1, p.nb, PL, PW, true, false), walk = d.walk})
        root, top, z = stack(parts, {nodes = d.nodes, floors = tw.run(d, p, r, p.nb + 1, n, L, W, false, true), walk = d.walk, z = z, free = true}, top)
        topL, topW   = L, W
    else
        root, top, z = stack(parts, {nodes = d.nodes, floors = tw.run(d, p, r, 1, n, L, W, true, true), walk = d.walk})
        if p.mass ~= "box" then tw.wings(d, p, r, parts, root) end
        topL, topW = L, W
    end
    if p.pent then
        local pl, pw = (topL >= 2.0 * facadeL) and facadeL or 2.0 * facadeH, 2.0 * facadeH
        local f      = {H = facade(p.blankWall) and facadeH or C.roundTo(between(r, 3.2, 4.0), 10), wall = p.blankWall, rows = {}, mods = {roofborder = painted(p.trim, {dae = bandDae}), roofac = {}}}
        if pw < topW then stack(parts, {nodes = straight(pl, pw), floors = {f}, walk = d.walk, z = z, free = true}, top) end
    end
end

local function least(id)
    local k = kitOf(id)
    if not k then return nil end
    if k.type == "highrise" then return facadeL, 4.0 * facadeH end
    local along = k.length[1]
    if k.front and k.chance.street > 0 then along = math.min(along, k.front[1]) end
    return along, k.width[1]
end

local function make(id, r, fit)
    local d = design(id, r, fit)
    if not d then return nil end
    local parts = {}
    if d.hi then
        tower(d, d.R.tower, parts)
    else
        local wp   = (not d.round and not d.pil and d.R.wing() < d.k.chance.wing) and wingPlan(d, d.R.wing) or nil
        local _, w = caps(fit)
        if wp and w and d.W + wp.nodes[1][3] + wingGap > w then wp = nil end
        local root = stack(parts, {nodes = d.nodes, floors = d.floors, walk = d.walk})
        if wp then stack(parts, wp, nil, root) end
    end
    return {parts = parts, street = d.street or nil}
end

local function reload()
    base, userNow = nil, nil
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.valueFields = valueFields
M.rangeKeys   = rangeKeys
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
M.modelOf     = modelOf
M.design      = design
M.least       = least
M.make        = make
M.reload      = reload

return M
