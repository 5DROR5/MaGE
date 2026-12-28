-- =============================================================================
-- MaGE - MeshRoad windows
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C       = require("editor/mage/core/Common")
local Gate    = require("editor/mage/core/Gate")
local Modules = require("editor/mage/core/Modules")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local faceKeys = {"right", "left", "start", "end"}

local faceSet = {right = true, left = true, start = true, ["end"] = true}
local function wallKey(k) return type(k) == "string" and k:find("^%a+%d+$") ~= nil end
local function faceVal(t, key)
    if not t then return nil end
    local v = t[key]
    if v == nil and wallKey(key) then v = t[C.wallName(key)] end
    return v
end

local limits = {
    depth    = {0.01, 1000.0, 0.3},
    margin   = {0.0,  20.0,   0.2},
    floorGap = {0.0,  50.0,   1.9},
    width    = {0.1,  50.0,   1.2},
    gap      = {0.0,  50.0,   0.5},
    height   = {0.1,  50.0,   1.3},
    sill     = {0.02, 1000.0, 1.0},
    sink     = {0.0,  2.0,    0.0},
    wallGap  = {0.0,  5.0,    0.02},
}

local modKeys = {"windows", "doors", "balcony", "stairs", "pillar", "corner", "pilaster", "plinth", "course", "roofborder", "roof", "gutter", "ac", "dish",
                 "awning", "flowers", "pots", "roofac", "roofdish", "roofsolar", "corbel", "pipe", "objects"}

local modLimits = {
    every   = {1, 8, 2},
    lift    = {-3.0, 3.0, 0.0},
    space   = {0.5, 50.0, 3.0},
    margin  = {0.0, 20.0, 0.5},
    split   = {0, 8, 0},
    pitch   = {5.0, 60.0, 30.0},
    over    = {0.0, 2.0, 0.3},
    depth   = {0.5, 100.0, 3.0},
    tex     = {0.25, 10.0, 1.0},
    out     = {-2.0, 5.0, 0.0},
    size    = {0.25, 4.0, 1.0},
    thick   = {0.02, 1.0, 0.12},
    capW    = {0.02, 2.0, 0.14},
    capH    = {0.02, 2.0, 0.09},
    gable   = {0.0, 2.0, 0.3},
    ridge   = {-0.45, 0.45, 0.0},
    wide    = {0.0, 20.0, 0.0},
    step    = {0.3, 20.0, 1.5},
    count   = {1, 20, 1},
    from    = {0.0, 100.0, 0.0},
    to      = {0.0, 100.0, 0.0},
    deep    = {0.0, 5.0, 0.0},
    tall    = {0.0, 5.0, 0.0},
    grate   = {0.0, 20.0, 1.5},
    taperA  = {0.0, 20.0, 0.0},
    taperB  = {0.0, 20.0, 0.0},
    bulge   = {0.0, 1.0, 0.0},
    flatten = {0.0, 1.0, 0.0},
    peak    = {-0.9, 0.9, 0.0},
    gap     = {0.0, 5.0, 0.1},
}

local moreKeys = {"lift", "from", "to", "count", "space", "deep", "tall", "wide", "grate", "taperA", "taperB", "bulge", "flatten", "peak"}
local ownKeys  = {"lift", "from", "to", "deep", "tall", "wide", "grate", "out", "taperA", "taperB", "bulge", "flatten", "peak", "gap"}
local ownSides = {"top", "side", "bottom"}
local moreMax  = 8

local roofShapes = {"gable", "hip", "shed", "flat", "mansard"}
local ringMax    = {cuts = 32, at = 64, rects = 16}
local roofTiles  = "@italy_bld_roof_tiles;1;1;0;0;0"

local roles = {
    balcony    = function(r) return not r.ground end,
    plinth     = function(r) return r.ground end,
    course     = function(r) return not r.ground end,
    roofborder = function(r) return r.roof end,
    roof       = function(r) return r.roof end,
    gutter     = function(r) return r.roof end,
    ac         = function(r) return not r.ground end,
    pots       = function(r) return r.roof end,
    roofac     = function(r) return r.roof end,
    roofdish   = function(r) return r.roof end,
    roofsolar  = function(r) return r.roof end,
    pipe       = function(r) return r.roof end,
}

local floorKeys = {"width", "gap", "height", "sill"}
local optKeys   = {rise = {0.05, 50.0}, lead = {0.0, 1000.0}, tail = {0.0, 1000.0}, len = {0.5, 1000.0}, count = {1, 200}, depth = {0.01, 1000.0},
                   sink = {0.0, 2.0}, wallGap = {0.0, 5.0}}
local aligns      = {start = true, ["end"] = true}
local globalKeys  = {"depth", "margin", "floorGap", "sink"}
local innerKeys   = {"inWall", "inTop", "inFloor"}
local clearance   = 0.02
local edgeSnap    = 0.03
local baseGap     = clearance - 0.005
local groundTol   = 0.05
local winClear    = 0.1
local endShare    = 0.45
local arcTol      = 0.05
local arcMinSteps = 8
local arcMaxDepth = 6
local snapTol     = 1e-4
local minJamb     = 0.01
local topClear    = 0.2
local doorGap     = 0.1
local winGap      = 1.0
local openGap     = 0.4
local trackStep   = 0.05
local backGap     = 0.05
local nicheBack   = 0.05
local kinds       = {through = true, niche = true}
local backs       = {wall = true, hall = true, open = true}
local parks       = {hall = true, through = true}
local parkDepth   = 6.0
local exitNear    = 0.3
local exitTurn    = 0.5
local exitMost    = math.cos(math.rad(20.0))
local rampFlat    = 0.2
local rampMost    = 0.15
local rampLeast   = 0.5
local rampHead    = 2.0
local underLeast  = 0.3
local stepDeep    = 0.4
local walkOut     = 0.3
local walkUp      = 0.5
local walkReach   = 50.0
local apronDeep   = 0.6
local apronSteps  = 4
local apronLeast  = 0.03
local fillTop     = 0.35
local fillGap     = 0.1
local glassSill   = 0.15
local glassRoom   = 0.6
local parkGap     = 0.05
local footSink    = 0.3
local cornerTol   = 0.001
local footLeast   = 0.02
local farSide     = 1e9
local moveLimit   = {s = 50.0, z = 10.0, v = 50.0, r = 180.0}
local moveDims    = {w = {0.1, 50.0}, h = {0.1, 50.0}, rise = {0.05, 50.0}, depth = {0.01, 1000.0}, sink = {0.0, 2.0}}
local slotFaces   = {right = true, left = true, start = true, ["end"] = true, both = true, top = true}
local pinMax      = 64
local kindList    = {"stone", "glass", "metal", "wood"}
local kindThick   = {stone = 0.25, glass = 0.05, metal = 0.10, wood = 0.15}
local hollowSlab  = 0.25
local paneFront   = 0.05
local openGlass   = "none"

-- =============================================================================
-- STATE
-- =============================================================================

local parsed    = {map = {}, n = 0}
local parsedMax = 256
local reports   = {}

-- =============================================================================
-- DATA
-- =============================================================================

local function num(v, key)
    local l = limits[key]
    local n = tonumber(v) or l[3]
    return math.max(l[1], math.min(l[2], n))
end

local function isFace(s)
    for _, k in ipairs(faceKeys) do
        if k == s then return true end
    end
    return false
end

local function posKey(face, pos)
    return face .. "|@" .. string.format("%.2f", pos)
end

local function keyFace(key)
    if not key then return nil end
    return key:match("^(%a+%d*)|%d+$") or key:match("^(%a+%d*)|@%-?[%d%.]+$")
end

local function keyPos(key)
    return tonumber(key:match("|@(%-?[%d%.]+)$"))
end

local function findKey(tabs, face, pos, legacy, tol)
    local want     = posKey(face, pos)
    local best, bd = nil, tol
    for _, t in ipairs(tabs) do
        if t[want] ~= nil then return want, want end
        for key in pairs(t) do
            local kp = keyFace(key) == face and keyPos(key)
            if kp and math.abs(kp - pos) < bd then best, bd = key, math.abs(kp - pos) end
        end
    end
    if best then return best, want end
    for _, t in ipairs(tabs) do
        if legacy and t[legacy] ~= nil then return legacy, want end
    end
    return want, want
end

local function cleanMoves(src)
    if type(src) ~= "table" then return nil end
    local out = nil
    for key, mv in pairs(src) do
        local face = keyFace(key)
        if face and (slotFaces[face] or wallKey(face)) and type(mv) == "table" then
            local o = {}
            for k, l in pairs(moveLimit) do
                local v = tonumber(mv[k])
                if v and v == v and v ~= 0 then o[k] = math.max(-l, math.min(l, v)) end
            end
            if mv.off == true then o.off = true end
            if mv.off == true and mv.stay == true then o.stay = true end
            if type(mv.dae) == "string" and mv.dae ~= "" then o.dae = mv.dae end
            for k, l in pairs(moveDims) do
                local v = tonumber(mv[k])
                if v and v == v then o[k] = math.max(l[1], math.min(l[2], v)) end
            end
            if Gate.isStyle(mv.style) then o.style = mv.style end
            if mv.dir == "right" or mv.dir == "left" then o.dir = mv.dir end
            if type(mv.tex) == "string" and mv.tex ~= "" then o.tex = mv.tex end
            if backs[mv.back] then o.back = mv.back end
            if next(o) then
                out      = out or {}
                out[key] = o
            end
        end
    end
    return out
end

local function cleanFloor(f)
    if type(f) ~= "table" or not Gate.isStyle(f.style) then return nil end
    local out = {style = f.style, dir = (f.dir == "right") and "right" or "left"}
    for _, k in ipairs(floorKeys) do out[k] = num(f[k], k) end
    if type(f.wall) == "string" and f.wall ~= "" and not tonumber(f.at) then out.wall = f.wall end
    if type(f.tex) == "string" and f.tex ~= "" then out.tex = f.tex end
    if type(f.dae) == "string" and f.dae ~= "" then out.dae = f.dae end
    if isFace(f.face) or wallKey(f.face) then out.face = f.face end
    if tonumber(f.at) then out.at = math.max(0.0, math.min(1.0, tonumber(f.at))) end
    if kinds[f.kind] then out.kind = f.kind end
    if out.at and backs[f.back] then out.back = f.back end
    if f.mirror == true then out.mirror = true end
    if f.shallow == true then out.shallow = true end
    if f.lone == "right" or f.lone == "left" then out.lone = f.lone end
    if out.at and parks[f.park] then out.park = f.park end
    if out.at and f.link == true then out.link = true end
    if out.at and f.tight == true then out.tight = true end
    if out.park and f.dark == true then out.dark = true end
    for _, k in ipairs(innerKeys) do
        if out.park and type(f[k]) == "string" and f[k] ~= "" then out[k] = f[k] end
    end
    for k, l in pairs(optKeys) do
        local v = tonumber(f[k])
        if v then out[k] = math.max(l[1], math.min(l[2], v)) end
    end
    if out.count then out.count = round(out.count) end
    if out.style == "rect" then out.rise = nil end
    if aligns[f.align] then out.align = f.align end
    if f.fill == true then out.fill = true end
    if tonumber(f.edge) and tonumber(f.edge) >= 1 then out.edge = round(tonumber(f.edge)) end
    if type(f.glass) == "string" and f.glass:match("^[%w_%-%.]+$") then out.glass = f.glass end
    if type(f.skin) == "string" and f.skin ~= "" then out.skin = f.skin end
    if out.style ~= "rect" and type(f.was) == "string" and f.was ~= "" then out.was = f.was end
    if type(f.span) == "table" and tonumber(f.span[1]) and tonumber(f.span[2]) and tonumber(f.span[2]) > tonumber(f.span[1]) then
        out.span = {math.max(0.0, tonumber(f.span[1])), tonumber(f.span[2])}
    end
    out.moves = cleanMoves(f.moves)
    return out
end

local function texOf(v)
    return (type(v) == "string" and v:sub(1, 1) == "@" and #v > 1) and v or nil
end

local function cleanParking(t)
    if type(t) ~= "table" then return nil end
    local rows = {}
    for _, r in ipairs(type(t.rows) == "table" and t.rows or {}) do rows[#rows + 1] = cleanFloor(r) end
    local w = tonumber(t.wall)
    return {wall = w and math.max(0.3, math.min(3.0, w)) or 1.1, full = t.full == true or nil, rows = (#rows > 0) and rows or nil, margin = tonumber(t.margin)}
end

local function cleanHollow(h)
    if type(h) ~= "table" then return nil end
    return {wall = kindThick.stone, open = h.open == true or nil, floor = texOf(h.floor), top = texOf(h.top)}
end

local function cleanTexMap(t)
    local out = {}
    for k, v in pairs(type(t) == "table" and t or {}) do
        if type(k) == "string" and (isFace(k) or wallKey(k)) and texOf(v) then out[k] = v end
    end
    return out
end

local function isKind(k)
    return kindThick[k] ~= nil
end

local function thickOf(kind)
    return kindThick[kind] or kindThick.stone
end

local function kindAt(cfg, key)
    local k = key and cfg and cfg.kinds and faceVal(cfg.kinds, key)
    return k or (cfg and cfg.kind) or "stone"
end

local function glassTex(v)
    local mat = type(v) == "string" and v:match("^@([^;]+)")
    return mat and Modules.isGlass(mat) and mat or nil
end

local function cleanKinds(data, out)
    out.kind  = isKind(data.kind) and data.kind ~= "stone" and data.kind or nil
    out.kinds = {}
    for k, v in pairs(type(data.kinds) == "table" and data.kinds or {}) do
        if (isFace(k) or wallKey(k)) and isKind(v) then out.kinds[k] = v end
    end
    out.kindTex = {}
    for k, v in pairs(type(data.kindTex) == "table" and data.kindTex or {}) do
        if isKind(k) then
            local m = cleanTexMap(v)
            if type(v) == "table" and texOf(v.all) then m.all = v.all end
            if next(m) then out.kindTex[k] = m end
        end
    end
end

local function setKind(cfg, key, kind)
    if not isKind(kind) then return false end
    local old   = kindAt(cfg, key)
    cfg.kindTex = cfg.kindTex or {}
    cfg.kindTex[old] = cfg.kindTex[old] or {}
    local slot = key or "all"
    local cur  = key and cfg.walls[key] or nil
    if key then cfg.kindTex[old][slot] = cur end
    local back = cfg.kindTex[kind] and cfg.kindTex[kind][slot]
    if key then
        cfg.walls[key] = back
        cfg.kinds      = cfg.kinds or {}
        cfg.kinds[key] = kind ~= (cfg.kind or "stone") and kind or nil
        if not next(cfg.kinds) then cfg.kinds = nil end
    else
        cfg.kind = kind ~= "stone" and kind or nil
        for k, v in pairs(cfg.kinds or {}) do
            if v == kind then cfg.kinds[k] = nil end
        end
    end
    if not next(cfg.kindTex[old]) then cfg.kindTex[old] = nil end
    if cfg.hollow then cfg.hollow.wall = thickOf(cfg.kind or "stone") end
    return true
end

local function translateKinds(data, out)
    if type(data.thick) == "table" or data.kind ~= nil or data.kinds ~= nil then return end
    for k, v in pairs(out.walls) do
        if glassTex(v) and not out.kinds[k] then
            out.kinds[k] = "glass"
            out.old      = true
        end
    end
    if out.hollow then out.old = true end
end

local function newMod()
    return {on = false, faces = {}}
end

local function allKeys()
    local out = {}
    for _, k in ipairs(modKeys) do out[#out + 1] = k end
    for _, it in ipairs(Modules.customs()) do out[#out + 1] = it.key end
    return out
end

local function finite(v)
    v = tonumber(v)
    return (v and v == v and math.abs(v) < 1e7) and v or nil
end

local function cleanRing(r)
    local out = {cuts = {}, at = {}, turn = (r.turn == true) or nil}
    for _, c in ipairs(type(r.rects) == "table" and r.rects or {}) do
        local ok = type(c) == "table" and finite(c[1]) and finite(c[2]) and finite(c[3]) and finite(c[4])
        if ok and #(out.rects or {}) < ringMax.rects then
            out.rects = out.rects or {}
            out.rects[#out.rects + 1] = {finite(c[1]), finite(c[2]), finite(c[3]), finite(c[4])}
        end
    end
    for _, c in ipairs(type(r.cuts) == "table" and r.cuts or {}) do
        local ok = type(c) == "table" and finite(c[1]) and finite(c[2]) and finite(c[3]) and finite(c[4])
        if ok and #out.cuts < ringMax.cuts then out.cuts[#out.cuts + 1] = {finite(c[1]), finite(c[2]), finite(c[3]), finite(c[4])} end
    end
    for _, a in ipairs(type(r.at) == "table" and r.at or {}) do
        local ok = type(a) == "table" and finite(a.x) and finite(a.y)
        if ok and #out.at < ringMax.at then
            local e = {x = finite(a.x), y = finite(a.y), high = (a.high == "right") and "right" or nil, turn = (a.turn == true) or nil, plain = (a.plain == true) or nil}
            for _, k in ipairs(roofShapes) do
                if a.shape == k then e.shape = k end
            end
            out.at[#out.at + 1] = e
        end
    end
    return out
end

local function encodeRing(r)
    local out = {cuts = {}, at = {}, turn = r.turn}
    for i, c in ipairs(r.rects or {}) do
        out.rects    = out.rects or {}
        out.rects[i] = {C.roundTo(c[1], 1000), C.roundTo(c[2], 1000), C.roundTo(c[3], 1000), C.roundTo(c[4], 1000)}
    end
    for i, c in ipairs(r.cuts) do out.cuts[i] = {C.roundTo(c[1], 1000), C.roundTo(c[2], 1000), C.roundTo(c[3], 1000), C.roundTo(c[4], 1000)} end
    for i, a in ipairs(r.at) do out.at[i] = {x = C.roundTo(a.x, 1000), y = C.roundTo(a.y, 1000), shape = a.shape, high = a.high, turn = a.turn, plain = a.plain} end
    return out
end

local function cleanMod(m)
    local out = newMod()
    if type(m) ~= "table" then return out end
    out.on = m.on == true
    if m.hand == "left" or m.hand == "right" or m.hand == "both" then out.hand = m.hand end
    if type(m.dae) == "string" and m.dae ~= "" then out.dae = m.dae end
    if m.snap == false then out.snap = false end
    if type(m.mat) == "string" and m.mat ~= "" then out.mat = m.mat end
    for _, k in ipairs(roofShapes) do
        if m.shape == k then out.shape = k end
    end
    if type(m.gables) == "table" then
        local list = {}
        for _, g in ipairs(m.gables) do
            if tonumber(g) and tonumber(g) >= 1 then list[#list + 1] = round(tonumber(g)) end
        end
        if #list > 0 then out.gables = list end
    end
    if type(m.gwall) == "string" and m.gwall ~= "" and #m.gwall <= 2000 then out.gwall = m.gwall end
    if type(m.walls) == "table" then
        local list, seen = {}, {}
        for _, g in ipairs(m.walls) do
            local k = tonumber(g) and round(tonumber(g))
            if k and k >= 1 and not seen[k] then list[#list + 1], seen[k] = k, true end
        end
        table.sort(list)
        if #list > 0 then out.walls = list end
    end
    if isFace(m.part) then out.part = m.part end
    if type(m.ring) == "table" then out.ring = cleanRing(m.ring) end
    if m.high == "right" or m.high == "left" then out.high = m.high end
    if m.cap == true then out.cap = true end
    if m.walk == true then out.walk = true end
    if m.turn == true then out.turn = true end
    if m.skin == true then out.skin = true end
    if m.sides == true then out.sides = true end
    if m.only == true then out.only = true end
    if m.bay == "arc" then out.bay = "arc" end
    for _, k in ipairs({"top", "bottom", "side"}) do
        if type(m[k]) == "string" and m[k] ~= "" then out[k] = m[k] end
    end
    for k, l in pairs(modLimits) do
        local v = tonumber(m[k])
        if v then out[k] = math.max(l[1], math.min(l[2], v)) end
    end
    if type(m.faces) == "table" then
        for k, v in pairs(m.faces) do
            if type(v) == "boolean" and (wallKey(k) or faceSet[k]) then out.faces[k] = v end
        end
    end
    if type(m.drop) == "table" then
        for key, v in pairs(m.drop) do
            if v == true and keyFace(key) then
                out.drop      = out.drop or {}
                out.drop[key] = true
            end
        end
    end
    out.moves = cleanMoves(m.moves)
    if type(m.own) == "table" then
        for slot, e in pairs(m.own) do
            local face = keyFace(slot)
            if face and (slotFaces[face] or wallKey(face)) and type(e) == "table" then
                local o = {}
                for _, k in ipairs(ownKeys) do
                    local v = tonumber(e[k])
                    if v then o[k] = math.max(modLimits[k][1], math.min(modLimits[k][2], v)) end
                end
                if type(e.dae) == "string" and e.dae ~= "" then o.dae = e.dae end
                if e.bay == "arc" or e.bay == "rect" then o.bay = e.bay end
                if type(e.sides) == "boolean" then o.sides = e.sides end
                for _, k in ipairs(ownSides) do
                    if type(e[k]) == "string" and e[k] ~= "" then o[k] = e[k] end
                end
                if next(o) then
                    out.own       = out.own or {}
                    out.own[slot] = o
                end
            end
        end
    end
    if type(m.more) == "table" then
        for _, e in ipairs(m.more) do
            if type(e) == "table" and #(out.more or {}) < moreMax then
                local o = {}
                for _, k in ipairs(moreKeys) do
                    local v = tonumber(e[k])
                    if v then o[k] = math.max(modLimits[k][1], math.min(modLimits[k][2], v)) end
                end
                if type(e.dae) == "string" and e.dae ~= "" then o.dae = e.dae end
                if e.bay == "arc" then o.bay = "arc" end
                out.more = out.more or {}
                out.more[#out.more + 1] = o
            end
        end
    end
    if type(m.pins) == "table" then
        for _, pin in ipairs(m.pins) do
            local ok      = type(pin) == "table"
            local u, v, z = ok and tonumber(pin.u), ok and tonumber(pin.v), ok and tonumber(pin.z)
            if u and v and z and u == u and v == v and z == z and #(out.pins or {}) < pinMax then
                local from = keyFace(pin.from) and pin.from or nil
                out.pins   = out.pins or {}
                local lift = type(pin.own) == "table" and tonumber(pin.own.lift)
                out.pins[#out.pins + 1] = {u = u, v = v, z = z, from = from, dae = (type(pin.dae) == "string" and pin.dae ~= "") and pin.dae or nil,
                                           own = (lift and lift == lift) and {lift = math.max(modLimits.lift[1], math.min(modLimits.lift[2], lift))} or nil, gen = pin.gen == true or nil}
            end
        end
    end
    return out
end

local function cleanMods(data)
    local src = type(data.mods) == "table" and data.mods or {}
    local out = {}
    for _, k in ipairs(allKeys()) do out[k] = cleanMod(src[k]) end
    if data.modules == true and type(data.mods) ~= "table" then out.windows.on, out.doors.on = true, true end
    return out
end

local function anyMod(mods)
    for _, k in ipairs(allKeys()) do
        local m = mods[k]
        if k ~= "windows" and k ~= "doors" then
            if m.on then return true end
            for _, v in pairs(m.faces) do
                if v then return true end
            end
        end
    end
    return false
end

local function modOf(cfg, key)
    local m = cfg and cfg.mods and cfg.mods[key]
    if not m then return nil end
    if m.on then return m end
    for _, v in pairs(m.faces) do
        if v then return m end
    end
    return nil
end

local function modAt(cfg, key, face, role)
    local m = cfg and cfg.mods and cfg.mods[key]
    if not m then return false end
    local v = faceVal(m.faces, face)
    if v ~= nil then return v end
    return m.on and (not roles[key] or roles[key](role or {ground = true, roof = true})) or false
end

local function roofMat(m, flat)
    local own = (m.mat ~= roofTiles or m.walk) and m.mat or nil
    if own or flat or m.walk then return own end
    return roofTiles
end

local function modValue(m, key)
    return m[key] or modLimits[key][3]
end

local function roofOf(cfg, role)
    for _, f in ipairs(faceKeys) do
        if modAt(cfg, "roof", f, role) then return cfg.mods.roof end
    end
    return nil
end

local function clean(data)
    if type(data) ~= "table" or type(data.floors) ~= "table" then return nil end
    local floors = {}
    for _, f in ipairs(data.floors) do
        local c = cleanFloor(f)
        if c then floors[#floors + 1] = c end
    end
    local was = {}
    for i, f in ipairs(floors) do was[f] = i end
    table.sort(floors, function(a, b)
        if a.sill ~= b.sill then return a.sill < b.sill end
        return was[a] < was[b]
    end)
    local mods   = cleanMods(data)
    local hollow = cleanHollow(data.hollow)
    if #floors == 0 and not anyMod(mods) and not hollow then return nil end
    local faces = type(data.faces) == "table" and data.faces or {right = true, left = true}
    local walls = type(data.walls) == "table" and data.walls or {}
    local off   = type(data.off) == "table" and data.off or {}
    local out   = {floors = floors, faces = {}, walls = {}, off = {}}
    for _, k in ipairs(faceKeys) do
        out.faces[k] = faces[k] == true
        out.off[k]   = off[k] == true or nil
        if type(walls[k]) == "string" and walls[k] ~= "" then out.walls[k] = walls[k] end
    end
    for k, v in pairs(faces) do if wallKey(k) and type(v) == "boolean" then out.faces[k] = v end end
    for k, v in pairs(off) do if wallKey(k) and type(v) == "boolean" then out.off[k] = v end end
    for k, v in pairs(walls) do if wallKey(k) and type(v) == "string" and v ~= "" then out.walls[k] = v end end
    for _, k in ipairs(globalKeys) do out[k] = num(data[k], k) end
    out.mods      = mods
    out.doors     = data.doors == true
    out.plain     = data.plain == true or nil
    out.hollow    = hollow
    out.parking   = hollow and cleanParking(data.parking) or nil
    out.inner     = cleanTexMap(data.inner)
    out.inside    = hollow and require("editor/mage/modules/Inside").clean(data.inside) or nil
    out.holes     = hollow and require("editor/mage/modules/Inside").cleanHoles(data.holes) or nil
    out.stairs    = require("editor/mage/modules/Inside").cleanStairs(data.stairs)
    out.entries   = hollow and require("editor/mage/modules/Inside").cleanEntries(data.entries) or nil
    out.frames    = cleanTexMap(data.frames)
    local gs      = tonumber(data.glassSill)
    out.glassSill = gs and math.max(limits.sill[1], math.min(limits.sill[2], gs)) or nil
    cleanKinds(data, out)
    translateKinds(data, out)
    if not next(out.kinds) then out.kinds = nil end
    if not next(out.kindTex) then out.kindTex = nil end
    if out.hollow then out.hollow.wall = thickOf(out.kind or "stone") end
    return out
end

local function parse(str)
    if type(str) ~= "string" or str == "" then return nil end
    if parsed.kinds ~= Modules.customs() then parsed.map, parsed.n, parsed.kinds = {}, 0, Modules.customs() end
    local hit = parsed.map[str]
    if hit == nil then
        local ok, data = pcall(jsonDecode, str)
        hit            = ok and clean(data) or false
        if parsed.n >= parsedMax then parsed.map, parsed.n = {}, 0 end
        parsed.map[str], parsed.n = hit, parsed.n + 1
    end
    return hit and deepcopy(hit) or nil
end

local function peek(str)
    if type(str) ~= "string" or str == "" then return nil end
    if parsed.map[str] == nil then parse(str) end
    return parsed.map[str] or nil
end

local function encodeMoves(moves)
    local out = nil
    for key, mv in pairs(moves or {}) do
        local m = {s = mv.s and C.roundTo(mv.s, 1000) or nil, z = mv.z and C.roundTo(mv.z, 1000) or nil, v = mv.v and C.roundTo(mv.v, 1000) or nil, r = mv.r and C.roundTo(mv.r, 10) or nil, off = mv.off or nil, dae = mv.dae,
                   w = mv.w and C.roundTo(mv.w, 1000) or nil, h = mv.h and C.roundTo(mv.h, 1000) or nil, rise = mv.rise and C.roundTo(mv.rise, 1000) or nil,
                   depth = mv.depth and C.roundTo(mv.depth, 1000) or nil, sink = mv.sink and C.roundTo(mv.sink, 1000) or nil, style = mv.style, dir = mv.dir, tex = mv.tex,
                   back = mv.back, stay = mv.stay or nil}
        if next(m) then
            out      = out or {}
            out[key] = m
        end
    end
    return out
end

local function encodeMods(cfg)
    local out = {}
    for _, k in ipairs(allKeys()) do
        local m = cfg.mods and cfg.mods[k]
        if m then
            local o = {on = m.on or nil, dae = m.dae, snap = m.snap, mat = m.mat, shape = m.shape, part = m.part, high = m.high, cap = m.cap, walk = m.walk, turn = m.turn, skin = m.skin, sides = m.sides,
                          gables = m.gables, gwall = m.gwall, walls = m.on and m.walls or nil,
                          only = m.only, bay = m.bay, top = m.top, bottom = m.bottom, side = m.side, hand = m.hand,
                          drop = (m.drop and next(m.drop)) and m.drop or nil, moves = encodeMoves(m.moves)}
            o.ring     = m.ring and encodeRing(m.ring) or nil
            local keep = m.on or m.dae ~= nil or m.snap == false or m.mat ~= nil or m.shape ~= nil or m.gables ~= nil or m.ring ~= nil or m.part ~= nil or m.high ~= nil or m.cap or m.walk or m.turn or m.skin or m.sides or m.only or m.bay or m.top or m.bottom or m.side or o.drop
                         or m.hand
                         or o.moves
            if m.pins and #m.pins > 0 then
                o.pins = {}
                for i, pin in ipairs(m.pins) do
                    local lift = pin.own and pin.own.lift
                    o.pins[i]  = {u = C.roundTo(pin.u, 1000), v = C.roundTo(pin.v, 1000), z = C.roundTo(pin.z, 1000), from = pin.from, dae = pin.dae, own = lift and {lift = C.roundTo(lift, 1000)} or nil,
                                  gen = pin.gen or nil}
                end
                keep = true
            end
            for key in pairs(modLimits) do
                if m[key] then o[key], keep = C.roundTo(m[key], 1000), true end
            end
            if m.own and next(m.own) then
                o.own = {}
                for slot, e in pairs(m.own) do
                    local q = {dae = e.dae, bay = e.bay, sides = e.sides, top = e.top, side = e.side, bottom = e.bottom}
                    for _, key in ipairs(ownKeys) do q[key] = e[key] and C.roundTo(e[key], 1000) or nil end
                    o.own[slot] = q
                end
                keep = true
            end
            if m.more and #m.more > 0 then
                o.more = {}
                for i, e in ipairs(m.more) do
                    local q = {dae = e.dae, bay = e.bay}
                    for _, key in ipairs(moreKeys) do q[key] = e[key] and C.roundTo(e[key], 1000) or nil end
                    o.more[i] = q
                end
                keep = true
            end
            for f, v in pairs(m.faces or {}) do
                if v ~= nil and (faceSet[f] or wallKey(f)) then
                    o.faces    = o.faces or {}
                    o.faces[f] = v
                    keep       = true
                end
            end
            if keep then out[k] = o end
        end
    end
    return next(out) and out or nil
end

local function encode(cfg)
    if not cfg or not cfg.floors then return "" end
    if #cfg.floors == 0 and not (cfg.mods and anyMod(cleanMods(cfg))) and not cfg.hollow then return "" end
    local floors = {}
    for _, f in ipairs(cfg.floors) do
        local o = {style = f.style, dir = (f.style == "quarter") and f.dir or nil, wall = f.wall, tex = f.tex, dae = f.dae, face = f.face,
                   at = f.at and C.roundTo(f.at, 1000) or nil, kind = f.kind, align = f.align, count = f.count, back = f.back, park = f.park, dark = f.dark, link = f.link, tight = f.tight, mirror = f.mirror, lone = f.lone, shallow = f.shallow,
                   inWall = f.inWall, inTop = f.inTop, inFloor = f.inFloor, fill = f.fill or nil, glass = f.glass or nil, edge = f.edge, skin = f.skin,
                   was = (f.style ~= "rect") and f.was or nil, span = (f.span and not f.pass) and {C.roundTo(f.span[1], 1000), C.roundTo(f.span[2], 1000)} or nil}
        for _, k in ipairs(floorKeys) do o[k] = C.roundTo(f[k], 1000) end
        for _, k in ipairs({"rise", "lead", "tail", "len", "depth", "sink", "wallGap"}) do o[k] = f[k] and C.roundTo(f[k], 1000) or nil end
        if f.style == "rect" then o.rise = nil end
        o.moves = encodeMoves(f.moves)
        floors[#floors + 1] = o
    end
    local faces, walls, off = {}, {}, {}
    for _, k in ipairs(faceKeys) do
        faces[k] = cfg.faces[k] == true
        walls[k] = cfg.walls and cfg.walls[k] or nil
        off[k]   = cfg.off and cfg.off[k] or nil
    end
    for k, v in pairs(cfg.faces) do if wallKey(k) and type(v) == "boolean" then faces[k] = v end end
    for k, v in pairs(cfg.walls or {}) do if wallKey(k) then walls[k] = v end end
    for k, v in pairs(cfg.off or {}) do if wallKey(k) and v then off[k] = v end end
    local out = {floors = floors, faces = faces, walls = next(walls) and walls or nil, off = next(off) and off or nil,
                 mods = encodeMods(cfg), doors = cfg.doors or nil, plain = cfg.plain or nil,
                 hollow = cfg.hollow and {wall = C.roundTo(cfg.hollow.wall, 1000), open = cfg.hollow.open or nil, floor = cfg.hollow.floor, top = cfg.hollow.top} or nil,
                 inner = cfg.inner and next(cfg.inner) and cfg.inner or nil, frames = cfg.frames and next(cfg.frames) and cfg.frames or nil,
                 inside = cfg.hollow and cfg.inside and require("editor/mage/modules/Inside").encode(cfg.inside) or nil,
                 holes = cfg.hollow and cfg.holes and require("editor/mage/modules/Inside").encodeHoles(cfg.holes) or nil,
                 stairs = cfg.stairs and require("editor/mage/modules/Inside").encodeStairs(cfg.stairs) or nil,
                 entries = cfg.hollow and require("editor/mage/modules/Inside").encodeEntries(cfg.entries) or nil,
                 parking = (cfg.hollow and cfg.parking) and {wall = C.roundTo(cfg.parking.wall, 1000), full = cfg.parking.full, rows = cfg.parking.rows, margin = cfg.parking.margin} or nil,
                 glassSill = cfg.glassSill and C.roundTo(cfg.glassSill, 1000) or nil,
                 kind = cfg.kind ~= "stone" and cfg.kind or nil, kinds = cfg.kinds and next(cfg.kinds) and cfg.kinds or nil,
                 kindTex = cfg.kindTex and next(cfg.kindTex) and cfg.kindTex or nil}
    out.thick = cfg.hollow and {[cfg.kind or "stone"] = C.roundTo(cfg.hollow.wall, 1000)} or nil
    for _, k in ipairs(globalKeys) do out[k] = C.roundTo(cfg[k], 1000) end
    return C.encode(out)
end

local function fits(fl, wallHeight)
    return fl.sill + fl.height <= wallHeight - topClear
end

local function lowers(fl, wallHeight)
    return not fits(fl, wallHeight) and fl.height <= wallHeight - topClear
end

local function room(h, wallHeight)
    return wallHeight - topClear - h
end

local function above(fl, gap)
    local f = {}
    for k, v in pairs(fl) do f[k] = v end
    f.sill = fl.sill + fl.height + gap
    return f
end

local function below(fl, gap)
    local f = {}
    for k, v in pairs(fl) do f[k] = v end
    f.sill = fl.sill - gap - fl.height
    if f.sill < limits.sill[1] then return nil end
    return f
end

local function newFloor(style, dir)
    local f = {style = style, dir = dir or "left"}
    for _, k in ipairs(floorKeys) do f[k] = limits[k][3] end
    return f
end

local function newMods()
    local out = {}
    for _, k in ipairs(allKeys()) do out[k] = newMod() end
    return out
end

local function newConfig(style, dir)
    local cfg = {floors = {newFloor(style, dir)}, faces = {right = true, left = true, start = false, ["end"] = false}, walls = {}, off = {},
                 mods = newMods()}
    for _, k in ipairs(globalKeys) do cfg[k] = limits[k][3] end
    return cfg
end

-- =============================================================================
-- LAYOUT
-- =============================================================================

local function slotKey(slots, fi, face)
    local id  = fi .. "|" .. face
    slots[id] = (slots[id] or 0) + 1
    return face .. "|" .. slots[id]
end

local function liftOf(fl, mv)
    return mv and mv.z and math.max(mv.z, limits.sill[1] - fl.sill) or 0.0
end

local function rowRange(fl, a, b, margin, full)
    local lead, tail = fl.lead or margin, fl.tail or margin
    if fl.len and full and (fl.lead or fl.tail) then
        local k = full / fl.len
        if fl.lead then lead = fl.lead * k end
        if fl.tail then tail = fl.tail * k end
    end
    if (fl.lead or fl.tail) and not fl.span and not fl.fill then
        local need  = fl.width or 0.0
        local short = need - (b - a - lead - tail)
        if short > 0.0 then
            local m     = math.min(margin or 0.0, lead, tail)
            local extra = (lead - m) + (tail - m)
            if extra > 1e-9 then
                local k    = math.max(0.0, 1.0 - short / extra)
                lead, tail = m + (lead - m) * k, m + (tail - m) * k
            end
        end
    end
    return a + lead, b - tail
end

local function cutsOf(cfg, face)
    local out = {}
    for _, f in ipairs(cfg.floors) do
        if f.span and not f.pass and not f.skin and not f.edge and f.face == face then out[#out + 1] = f.span end
    end
    return out
end

local function rowSpans(fl, u0, u1)
    if fl.span then
        local a, b = math.max(fl.span[1], u0), math.min(fl.span[2], u1)
        return (b - a >= limits.width[1]) and {{a - u0, b - u0}} or {}
    end
    if fl.fill then return (u1 - u0 >= limits.width[1]) and {{0.0, u1 - u0}} or {} end
    if fl.at then
        local w = math.min(fl.width, u1 - u0)
        if w < fl.width * 0.5 then return {} end
        local c = u0 + w / 2.0 + (u1 - u0 - w) * fl.at
        return {{c - w / 2.0 - u0, c + w / 2.0 - u0}}
    end
    local avail = u1 - u0
    local gap   = fl.gap
    local n     = math.floor((avail + gap) / (fl.width + gap) + 1e-9)
    if fl.count then
        n   = math.min(fl.count, math.floor(avail / fl.width + 1e-9))
        gap = (n > 1) and (avail - n * fl.width) / (n - 1) or 0.0
    end
    if n < 1 then return {} end
    local used = n * fl.width + (n - 1) * gap
    local off  = (avail - used) / 2.0
    if fl.count and n > 1 then
        off = 0.0
    elseif fl.align == "start" then
        off = 0.0
    elseif fl.align == "end" then
        off = avail - used
    end
    local out = {}
    for k = 1, n do
        local a = off + (k - 1) * (fl.width + gap)
        out[k]  = {a, a + fl.width}
    end
    return out
end

local function hiAt(win, u)
    local half = win.view.width / 2.0
    local d    = math.max(-half, math.min(half, u - win.c))
    local z    = Gate.openingZ(win.view, d) or win.lo
    return math.max(z, win.lo + minJamb)
end

local function rowSize(fl)
    if fl.at and fl.dae then
        local nw, nh = Modules.size(fl.dae)
        if nw and math.abs(nw - fl.width) < 1e-6 and math.abs(nh - fl.height) < 1e-6 then return Modules.hole(fl.dae) end
    end
    return fl.width, fl.height
end

local function fitted(cfg, fl, mv, face)
    if not (mv and (mv.w or mv.h or mv.dae)) then return mv end
    local d = mv.dae or fl.dae
    if not (d and Modules.atlasOf(d) and modAt(cfg, fl.at and "doors" or "windows", face or "right")) then return mv end
    local o = {}
    for k, v in pairs(mv) do o[k] = v end
    local rw, rh = rowSize(fl)
    local nd     = Modules.variant(d, {w = mv.w or rw, h = mv.h or rh})
    o.dae        = (nd ~= fl.dae) and nd or nil
    return o
end

local function newWin(a, b, lo, fl, idx, own, fit)
    local w, h        = nil, nil
    local style, rise = fl.style, nil
    if own and own.dae then w, h = Modules.hole(own.dae) end
    if w then style, rise = Modules.shape(own.dae) end
    if own then w, h, style = own.w or w, own.h or h, own.style or style end
    local mine   = own ~= nil and (own.w ~= nil or own.h ~= nil or own.style ~= nil or w ~= nil)
    local rw, rh = rowSize(fl)
    if not w and rw ~= fl.width then w = rw end
    h = h or rh
    if fit then
        a, b = fit((a + b) / 2.0, w or fl.width)
    elseif w then
        a, b = (a + b) / 2.0 - w / 2.0, (a + b) / 2.0 + w / 2.0
    end
    local c = (a + b) / 2.0
    return {a = a, b = b, c = c, lo = lo, floor = idx, face = fl.face, single = fl.at ~= nil, depth = own and own.depth, tex = (own and own.tex) or fl.tex, glass = fl.glass, glassTex = fl.glassTex,
            sink = (own and own.sink) or fl.sink or ((fl.at and not fl.park) and 0.0 or nil), own = mine or nil,
            view = {style = style, width = b - a, dir = own and own.dir or fl.dir, apex = lo + (h or fl.height), floor = lo,
                    rise = (style ~= "rect") and (own and own.rise or rise or fl.rise) or nil}}
end

local function samples(win)
    local out = {win.a, win.b}
    if win.view.style == "rect" then return out end
    local function refine(a, b, depth)
        local m = (a + b) / 2.0
        if depth < arcMaxDepth and math.abs(hiAt(win, m) - (hiAt(win, a) + hiAt(win, b)) / 2.0) > arcTol then
            refine(a, m, depth + 1)
            out[#out + 1] = m
            refine(m, b, depth + 1)
        end
    end
    local ms = {}
    for k = 0, arcMinSteps do ms[#ms + 1] = win.a + (win.b - win.a) * k / arcMinSteps end
    ms[#ms + 1] = win.c
    table.sort(ms)
    for k = 2, #ms - 1 do out[#out + 1] = ms[k] end
    for k = 1, #ms - 1 do refine(ms[k], ms[k + 1], 0) end
    table.sort(out)
    local uniq = {}
    for _, u in ipairs(out) do
        if #uniq == 0 or u - uniq[#uniq] > snapTol then uniq[#uniq + 1] = u end
    end
    return uniq
end

local function crossings(w1, w2, grid, out)
    local function f(u, a, b) return hiAt(a, u) - b.lo end
    for _, pair in ipairs({{w1, w2}, {w2, w1}}) do
        local a, b = pair[1], pair[2]
        for k = 1, #grid - 1 do
            local x0, x1 = grid[k], grid[k + 1]
            local f0, f1 = f(x0, a, b), f(x1, a, b)
            if f0 * f1 < 0 then
                for _ = 1, 40 do
                    local m  = (x0 + x1) / 2.0
                    local fm = f(m, a, b)
                    if fm * f0 < 0 then x1 = m else x0, f0 = m, fm end
                end
                out[#out + 1] = (x0 + x1) / 2.0
            end
        end
    end
end

-- =============================================================================
-- FACE TRACKS
-- =============================================================================

local function interp(xs, ys, x)
    if x <= xs[1] then return ys[1] end
    if x > xs[#xs] then return ys[#ys] end
    local lo, hi = 1, #xs - 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if x <= xs[mid + 1] then hi = mid else lo = mid + 1 end
    end
    local d = xs[lo + 1] - xs[lo]
    local f = (d > 1e-12) and ((x - xs[lo]) / d) or 0.0
    return ys[lo] + (ys[lo + 1] - ys[lo]) * f
end

local function faceTrack(path, w, h, tan, s, sign, miter)
    local L    = s[#s]
    local n    = math.max(2, math.ceil(L / trackStep))
    local t    = {s = {}, x = {}, y = {}, l = {}}
    local list = {}
    for k = 0, n do list[#list + 1] = L * k / n end
    for _, v in ipairs(s) do list[#list + 1] = v end
    for k = 1, miter and #s or 0 do
        if k > 1 then list[#list + 1] = s[k] - 1e-4 end
        if k < #s then list[#list + 1] = s[k] + 1e-4 end
    end
    table.sort(list)
    local most = miter and require("editor/mage/config/Settings").meshRoad.miterLimit
    local seg  = 1
    for _, at in ipairs(list) do
        if #t.s == 0 or at - t.s[#t.s] > 1e-6 then
            local q, wd, _, tv = Gate.sampleAt(path, w, h, tan, s, at)
            local off          = sign * wd / 2.0
            if miter then
                while seg < #path - 1 and s[seg + 1] <= at + 1e-9 do seg = seg + 1 end
                local d  = path[seg + 1] - path[seg]
                local dl = math.sqrt(d.x * d.x + d.y * d.y)
                if dl >= 1e-9 and at - s[seg] > 1e-9 and s[seg + 1] - at > 1e-9 then
                    tv = vec3(d.x / dl, d.y / dl, 0)
                elseif dl >= 1e-9 then
                    local cs = (d.x * tv.x + d.y * tv.y) / dl
                    if cs > 1e-3 then off = off * math.min(most, 1.0 / cs) end
                end
            end
            local k = #t.s + 1
            t.s[k] = at
            t.x[k] = q.x - tv.y * off
            t.y[k] = q.y + tv.x * off
            t.l[k] = (k == 1) and 0.0 or t.l[k - 1] + math.sqrt((t.x[k] - t.x[k - 1]) ^ 2 + (t.y[k] - t.y[k - 1]) ^ 2)
        end
    end
    return t
end

local function rayHit(xs, ys, px, py, nx, ny, near)
    local best, at, cs = math.huge, nil, 1.0
    for k = 1, #xs - 1 do
        local ex, ey = xs[k + 1] - xs[k], ys[k + 1] - ys[k]
        local den    = nx * ey - ny * ex
        if math.abs(den) > 1e-12 then
            local qx, qy = xs[k] - px, ys[k] - py
            local tr     = (qx * ey - qy * ex) / den
            local f      = (qx * ny - qy * nx) / den
            if tr > near and tr < best and f >= 0.0 and f <= 1.0 then
                local el = math.sqrt(ex * ex + ey * ey)
                best, at = tr, {k, f}
                cs       = math.abs((nx * ey - ny * ex) / el)
            end
        end
    end
    return best, at, cs
end

local function chord(t, c, width)
    local function d(m)
        local ax, ay = interp(t.s, t.x, c - m), interp(t.s, t.y, c - m)
        local bx, by = interp(t.s, t.x, c + m), interp(t.s, t.y, c + m)
        return math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    end
    local lo, hi = 0.0, width * 4.0
    while hi - lo > 1e-7 do
        local m = (lo + hi) / 2.0
        if d(m) < width then lo = m else hi = m end
    end
    return c - hi, c + hi
end

-- =============================================================================
-- PLAN
-- =============================================================================

M.bands = function(cfg)
    local rows, was = {}, {}
    for i, f in ipairs(cfg.floors) do
        if not f.at and not f.span then rows[#rows + 1], was[f] = f, i end
    end
    table.sort(rows, function(a, b)
        if a.sill ~= b.sill then return a.sill < b.sill end
        return was[a] < was[b]
    end)
    local out, prev, any = {}, -math.huge, false
    for k, f in ipairs(rows) do
        any = any or f.wall ~= nil
        if k < #rows then
            prev   = math.max(prev, (f.sill + f.height + rows[k + 1].sill) / 2.0)
            out[k] = prev
        end
    end
    return rows, out, any
end

local function depths(cfg)
    local back = backGap
    for _, fl in ipairs(cfg.floors) do
        local m = fl.dae and Modules.model(fl.dae)
        if m then back = math.max(back, m.hi.y + 0.02) end
    end
    local out, sink = {}, {}
    for _, f in ipairs(faceKeys) do
        local on = modAt(cfg, "windows", f)
        out[f]   = on and math.max(limits.depth[1], cfg.sink + back) or (kindAt(cfg, f) ~= (cfg.kind or "stone") and kindAt(cfg, f) ~= "glass" and thickOf(kindAt(cfg, f))) or cfg.depth
        sink[f]  = on and cfg.sink or 0.0
    end
    return out, sink, back
end

local function endNeed(cfg, key, dep, sink, back)
    local need = dep[key]
    if not modAt(cfg, "windows", key) then return need end
    local function one(fl, mv)
        if not Modules.model((mv and mv.dae) or fl.dae or "") then return end
        local s = (mv and mv.sink) or fl.sink
        local d = (mv and mv.depth) or fl.depth
        if s or d then need = math.max(need, d or 0.0, (s or sink[key]) + back) end
    end
    for _, fl in ipairs(cfg.floors) do
        if (not fl.face or fl.face == key) and not fl.park and not fl.at then
            one(fl, nil)
            for k, mv in pairs(fl.moves or {}) do
                if keyFace(k) == key then one(fl, mv) end
            end
        end
    end
    return need
end

local function lift(win, pts)
    local lo = win.lo
    for _, v in ipairs(pts) do
        local t = core_terrain.getTerrainHeight(vec3(v.x, v.y, 0))
        if t and t > -1e6 then lo = math.max(lo, t + groundTol) end
    end
    win.lo = lo
end

local function surfaceAt(x, y, top)
    local t = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if not (t and t > -1e6) then return nil end
    local w = require("editor/mage/modules/Town").walkTop(x, y)
    t       = math.max(t, w or t)
    local d = castRayStatic(vec3(x, y, top), vec3(0, 0, -1), walkReach)
    if d >= walkReach - 1e-6 or top - d <= t + 1e-3 then return t end
    return require("editor/mage/core/Geometry").mr.landAt(x, y, top, top - d, t, w ~= nil)
end

function M.stepped(cfg, win, p)
    if modAt(cfg, "stairs", win.wall or win.face or "right") then return true end
    for _, sp in ipairs(cfg.steps or {}) do
        if sp.e.out and sp.plan and (C.inPoly(sp.plan.box, p) or C.polyDist(sp.plan.box, p) < 0.6 + (sp.e.land or 0.0)) then return true end
    end
    return false
end

local function buried(v, z, door)
    local t = core_terrain.getTerrainHeight(vec3(v.x, v.y, 0))
    return t ~= nil and t > -1e6 and z < t + (door and -groundTol or winClear)
end

local function miss(p, fi, why)
    p.miss     = p.miss or {}
    p.miss[fi] = p.miss[fi] or why
end

local function hit(p, fi)
    p.hit     = p.hit or {}
    p.hit[fi] = true
end

local function isEnd(face)
    return face == "start" or face == "end"
end

local function glassWalls(cfg)
    local glassy, texOf = nil, {}
    for k, v in pairs(cfg.walls or {}) do
        local mat = glassTex(v)
        if mat and (not cfg.kinds or cfg.kinds[k] == nil or cfg.kinds[k] == "glass") then
            glassy    = glassy or {}
            glassy[k] = mat
            texOf[k]  = v:find(";", 1, true) and v or nil
        end
    end
    local rowGlass = {}
    for _, f in ipairs(cfg.floors) do
        if f.fill and f.glass and f.face then rowGlass[f.face] = true end
    end
    for k, v in pairs(cfg.kinds or {}) do
        if v == "glass" and not (glassy and glassy[k]) and not rowGlass[k] then
            glassy    = glassy or {}
            glassy[k] = Modules.glassMat
        end
    end
    if cfg.kind == "glass" and not cfg.baseGlass then
        local was = cfg
        cfg       = {}
        for k, v in pairs(was) do cfg[k] = v end
        cfg.baseGlass = (was.kindTex and was.kindTex.glass and glassTex(was.kindTex.glass.all)) or Modules.glassMat
    end
    if cfg.baseGlass then
        local keys = {"right", "left", "start", "end"}
        if cfg.edges then
            keys = {}
            for _, e in ipairs(cfg.edges) do keys[#keys + 1] = e.key or e.name or "right" end
        end
        local rows = {}
        for _, f in ipairs(cfg.floors) do
            if f.fill and f.glass then rows[f.face or "right"], rows[f.face or "left"] = true, true end
        end
        for _, k in ipairs(keys) do
            local own = cfg.kinds and faceVal(cfg.kinds, k)
            if faceVal(cfg.walls or {}, k) == nil and not faceVal(rows, k) and (own == nil or own == "glass") then
                glassy    = glassy or {}
                glassy[k] = cfg.baseGlass
            end
        end
    end
    if not glassy then return cfg end
    local out = {}
    for k, v in pairs(cfg) do out[k] = v end
    out.floors, out.off, out.walls, out.inner = {}, {}, {}, {}
    for k, v in pairs(cfg.off or {}) do out.off[k] = v end
    for k, v in pairs(cfg.walls or {}) do out.walls[k] = v end
    for k, v in pairs(cfg.inner or {}) do out.inner[k] = v end
    for _, f in ipairs(cfg.floors) do
        if f.fill and f.face and glassy[f.face] then
            local dead = {}
            for k, v in pairs(f) do dead[k] = v end
            dead.face, f = "-", dead
        end
        out.floors[#out.floors + 1] = f
    end
    local keys = {}
    for k in pairs(glassy) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local row                                        = newFloor("rect")
        row.fill, row.glass, row.face, row.sill, row.gap = true, glassy[k], k, cfg.glassSill or glassSill, 0.0
        row.glassTex                                     = texOf[k]
        out.floors[#out.floors + 1] = row
        local frame                 = (cfg.frames and cfg.frames[k]) or ("@" .. Modules.frameMat)
        out.off[k], out.walls[k], out.inner[k] = true, frame, frame
    end
    return out
end

local function kindWalls(cfg)
    local tex = cfg.kindTex
    if not tex or not (cfg.kind or cfg.kinds) then return cfg end
    local keys = {}
    if cfg.edges then
        for _, e in ipairs(cfg.edges) do keys[#keys + 1] = e.key or e.name or "right" end
    else
        keys = {"right", "left", "start", "end"}
    end
    for k in pairs(cfg.kinds or {}) do keys[#keys + 1] = k end
    local walls
    for _, k in ipairs(keys) do
        local kind = kindAt(cfg, k)
        local t    = (kind == "metal" or kind == "wood") and tex[kind] and tex[kind].all
        if t and faceVal(cfg.walls or {}, k) == nil then
            walls    = walls or {}
            walls[k] = t
        end
    end
    if not walls then return cfg end
    local out = {}
    for k, v in pairs(cfg) do out[k] = v end
    out.walls = {}
    for k, v in pairs(cfg.walls or {}) do out.walls[k] = v end
    for k, v in pairs(walls) do out.walls[k] = v end
    return out
end

local function atRange(cfg, fl, L)
    local dep  = depths(cfg)
    local ends = not (cfg.plain or cfg.lod)
    local dS   = (cfg.faces.start and ends) and math.min(dep.start, endShare * L) or 0.0
    local dE   = (cfg.faces["end"] and ends) and math.min(dep["end"], endShare * L) or 0.0
    return rowRange(fl, dS, L - dE, cfg.margin)
end

local bay = {tol = 0.005, show = 0.01, lap = 0.002, near = 0.08, most = 3.0, stoop = 0.12, least = 0.06, level = 0.03, clear = 0.95}

function bay.ground(w, out, far, top)
    local x, y = w.x + out.x * far, w.y + out.y * far
    local t    = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if not (t and t > -1e6) then return nil end
    t       = math.max(t, require("editor/mage/modules/Town").walkTop(x, y) or t)
    local z = surfaceAt(x, y, top)
    if z <= t + 1e-3 then return z end
    local ex, ey = w.x + out.x * bay.clear, w.y + out.y * bay.clear
    local e      = core_terrain.getTerrainHeight(vec3(ex, ey, 0))
    e            = e and math.max(e, require("editor/mage/modules/Town").walkTop(ex, ey) or e)
    return e and surfaceAt(ex, ey, top) > e + groundTol and z or t
end

function bay.land(list)
    local out = {}
    for _, k in ipairs(list) do
        for m = -1, 1 do
            local q       = k.o + vec3(-k.inward.y, k.inward.x, 0) * (m * k.w / 2.0) - k.inward * walkOut
            out[#out + 1] = string.format("%.3f", surfaceAt(q.x, q.y, k.o.z + walkUp) or 0.0)
        end
    end
    return table.concat(out, ",")
end

function bay.edge(ground, lo)
    local z, up = {}, 0.0
    for k = 0, apronSteps do
        z[k] = ground(k / apronSteps)
        if not z[k] then return nil end
    end
    for k = 1, apronSteps - 1 do up = math.max(up, z[k] - (z[0] + (z[apronSteps] - z[0]) * k / apronSteps)) end
    local l, r = math.min(lo, z[0] + up), math.min(lo, z[apronSteps] + up)
    if math.min(l, r) > lo - bay.least or (math.abs(l - r) < bay.level and math.max(l, r) < lo - rampFlat) then return nil end
    return {l = l, r = r, z = math.min(l, r)}
end

function bay.floorAt(pl, x)
    local e = pl.slant
    return e and e.l + (e.r - e.l) * x / math.max(1e-9, pl.width) or (pl.bay and pl.bay.z0 or pl.origin.z)
end

function bay.brow(p, ctx, pl)
    local e    = pl.slant
    local L, R = bay.ends(pl)
    local list = {}
    for _, v in ipairs({{L, e.z, 0.0}, {R, e.z, pl.width}, {R, e.r, pl.width}, {L, e.l, 0.0}}) do
        local w = v[2] == e.z and #list > 0 and list[#list]
        if not (w and (w.p - vec3(v[1].x, v[1].y, v[2])):length() < 1e-6) then list[#list + 1] = {p = vec3(v[1].x, v[1].y, v[2]), k = "f", a = v[3], b = -v[2], r = 0.0} end
    end
    if #list > 3 and (list[#list].p - list[1].p):length() < 1e-6 then list[#list] = nil end
    bay.put(p, ctx, "right", list, pl.inward:normalized() * -1.0, nil, true)
end

function bay.takes(cfg, win)
    local fl = cfg.floors[win.floor]
    if win.exit or win.flat or win.gone or win.face == "left" then return false end
    if fl.park and fl.style == "rect" then return true end
    local dae = win.dae or fl.dae
    return dae ~= nil and modAt(cfg, fl.at and "doors" or "windows", win.wall or win.face or "right") and not Modules.onFace(dae) and Modules.model(dae) ~= nil
end

function bay.skin(path, w, tan, s, u)
    local k = 1
    while k < #path - 1 and s[k + 1] < u do k = k + 1 end
    local f     = (u - s[k]) / math.max(1e-9, s[k + 1] - s[k])
    local q, wd = path[k] + (path[k + 1] - path[k]) * f, w[k] + (w[k + 1] - w[k]) * f
    local d     = C.horiz(path[k + 1] - path[k])
    local t     = (u == s[k + 1]) and tan[k + 1] or d
    local half  = wd / 2.0 / math.max(0.5, t:dot(d))
    return q.x + t.y * half, q.y - t.x * half, d, wd
end

function bay.flatten(p, path, w, tan, s)
    local cfg, list, busy = p.cfg, {}, {}
    for _, win in ipairs(p.wins) do
        busy[#busy + 1] = {at = win.a, win = win}
        busy[#busy + 1] = {at = win.b, win = win}
        if bay.takes(cfg, win) then
            local ax, ay = bay.skin(path, w, tan, s, win.a)
            local bx, by = bay.skin(path, w, tan, s, win.b)
            local len    = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
            local lo, hi = 0.0, 0.0
            for k = 2, len > 1e-6 and #path - 1 or 0 do
                if s[k] > win.a and s[k] < win.b then
                    local x, y = bay.skin(path, w, tan, s, s[k])
                    local off  = ((x - ax) * (by - ay) - (y - ay) * (bx - ax)) / len
                    lo, hi     = math.min(lo, off), math.max(hi, off)
                end
            end
            if math.max(hi, -lo) > bay.tol then
                win.bay, win.wide = {front = hi, back = -lo}, len
                list[#list + 1]   = {win = win, u = vec3((bx - ax) / len, (by - ay) / len, 0)}
            end
        end
    end
    local turned, drop, corner = {}, {}, {}
    for _, e in ipairs(cfg.edges) do
        corner[#corner + 1] = e[1]
        corner[#corner + 1] = e[2]
    end
    table.sort(list, function(x, y)
        if x.win.wide ~= y.win.wide then return x.win.wide > y.win.wide end
        return x.win.a < y.win.a
    end)
    for _, e in ipairs(list) do
        local win, at = e.win, {}
        for side, u in ipairs({win.a, win.b}) do
            local _, _, along, wd = bay.skin(path, w, tan, s, u)
            local dir             = e.u
            for _, v in ipairs(busy) do
                if v.dir and v.win ~= win and math.abs(v.at - u) < bay.near then dir = v.dir end
            end
            local cos    = along:dot(dir)
            local move   = (cos > 0.5) and (along.x * dir.y - along.y * dir.x) / cos * wd / 2.0 or 0.0
            local reach  = 2.0 * math.abs(move) + bay.show
            local lap    = (side == 1) and bay.lap or -bay.lap
            local to, ok = u - move + lap, cos > 0.5
            for _, v in ipairs(corner) do ok = ok and math.abs(v - u) > reach end
            at[side] = u + lap
            if ok then
                at[side], turned[to] = to, dir
                for _, v in ipairs(busy) do
                    if v.win == win and v.at == u then
                        v.dir = dir
                    elseif not v.win.bay and math.abs(v.at - u) < bay.near then
                        turned[v.at] = dir
                    end
                end
                for i = 2, #path - 1 do
                    if math.abs(s[i] - u) < reach then drop[i] = true end
                end
            end
        end
        for _, f in ipairs(p.footHoles or {}) do
            if f.a == win.a and f.b == win.b then f.a, f.b = at[1], at[2] end
        end
        win.a, win.b, win.c, win.view.width = at[1], at[2], (at[1] + at[2]) / 2.0, at[2] - at[1]
        if not cfg.thin and not win.void then win.depth = (win.depth or cfg.floors[win.floor].depth or p.depth[win.face or "right"]) + win.bay.front end
    end
    return turned, drop
end

local function plan(cfg, path, w, h, tan, gateAt)
    if not cfg or #path < 2 then return path, w, h, tan, gateAt, nil end
    cfg                   = glassWalls(kindWalls(cfg))
    local s               = Gate.along(path)
    local L               = s[#s]
    local fc              = cfg.faces
    local dep, sink, back = depths(cfg)
    local ends            = not (cfg.plain or cfg.lod)
    local dS              = (fc.start and ends) and math.min(dep.start, endShare * L) or 0.0
    local dE              = (fc["end"] and ends) and math.min(dep["end"], endShare * L) or 0.0
    local p               = {cfg = cfg, wins = {}, ghosts = {}, dS = dS, dE = dE, depth = dep, sink = sink, back = back, path = path, along = s}
    p.needS               = dS > 0.0 and math.min(endNeed(cfg, "start", dep, sink, back), endShare * L) or 0.0
    p.needE               = dE > 0.0 and math.min(endNeed(cfg, "end", dep, sink, back), endShare * L) or 0.0
    if cfg.lod == "far" then
        p.ends = {}
        return path, w, h, tan, gateAt, p
    end
    if not (fc.right or fc.left or cfg.edges) then return path, w, h, tan, gateAt, p end

    local ringCuts = {}
    local function blocked(a, b, face)
        for _, c in ipairs((not face or face == "right") and ringCuts or {}) do
            if b > c[1] and a < c[2] then return true end
        end
        for _, f in ipairs({"right", "left"}) do
            if not face or face == f then
                for _, c in ipairs(cfg.skip and cfg.skip[f] or {}) do
                    if b > c[1] and a < c[2] then return true end
                end
                for _, c in ipairs(cutsOf(cfg, f)) do
                    if b > c[1] and a < c[2] then return true end
                end
            end
        end
        return false
    end
    local slots  = {}
    local tracks = {}
    p.slots      = slots
    local function make(a, b, fl, fi, face, mv, own)
        if a < 0.0 or b > L or (not fl.pass and not fl.span and blocked(a, b, face)) then return nil end
        local q, _, hd = Gate.sampleAt(path, w, h, tan, s, (a + b) / 2.0)
        if fl.fill then fl = setmetatable({height = math.max(limits.height[1], hd - (fl.sill or 0.0) - fillTop)}, {__index = fl}) end
        local t   = fl.dae and tracks[face]
        local win = newWin(a, b, q.z - hd + fl.sill + liftOf(fl, mv), fl, fi, own, t and function(c, wd) return chord(t, c, wd) end)
        if win.a < 0.0 or win.b > L then return nil end
        win.face = face or win.face
        if win.face == "right" or win.face == "left" then
            local ft         = tracks[win.face] or faceTrack(path, w, h, tan, s, (win.face == "right") and -1 or 1, cfg.edges ~= nil)
            tracks[win.face] = ft
            win.wide         = interp(ft.s, ft.l, win.b) - interp(ft.s, ft.l, win.a)
        end
        local over = 0.0
        for _, u in ipairs({a, win.c, b}) do
            local qu = Gate.sampleAt(path, w, h, tan, s, u)
            over     = math.max(over, hiAt(win, u) - (qu.z - topClear))
        end
        if over > 0.0 then
            if win.lo - over < q.z - hd - 1e-9 then return nil, "too high for the wall" end
            win.lo, win.view.apex, win.view.floor = win.lo - over, win.view.apex - over, win.view.floor - over
        end
        return win
    end
    local function hall(win, fl, mv)
        if not fl.at or fl.park or cfg.thin then return end
        local back = (mv and mv.back) or fl.back
        local open = Modules.openDoor((mv and mv.dae) or fl.dae or "")
        if back == "wall" or (not back and not (open and modAt(cfg, "doors", win.wall or win.face or "right"))) then return end
        win.depth = (mv and mv.depth) or fl.depth or (fl.park and parkDepth) or open or Modules.hallMin
        win.hall  = true
        win.open  = back == "open" or nil
        win.tex   = (mv and mv.tex) or fl.tex or ((back ~= "open") and ("@" .. Modules.darkMat)) or nil
    end
    local function trackOf(face)
        tracks[face] = tracks[face] or faceTrack(path, w, h, tan, s, (face == "right") and -1 or 1, cfg.edges ~= nil)
        return tracks[face]
    end
    local function finish(win, fl, mv, read, slot, legacy)
        win.slot, win.read, win.dae = slot, read, mv and mv.dae
        win.legacy                  = legacy
        win.role                    = (fl.park and "park") or ((fl.at or fl.pass) and "door") or "window"
        win.flat                    = Modules.flat(win.dae or fl.dae) or nil
        if fl.park then
            win.void, win.dark, win.inner = true, fl.dark, fl
        elseif fl.fill and fl.glass and fl.glass ~= openGlass and not cfg.thin then
            win.depth, win.hall, win.tex = math.max(win.depth or fl.depth or 0.0, glassRoom), true, "@" .. Modules.darkMat
        elseif not win.flat then
            hall(win, fl, mv)
            if not win.hall then
                local face = win.face or "right"
                local own  = win.wall or face
                local d    = win.depth or fl.depth
                local m    = Modules.model(win.dae or fl.dae or "")
                if fl.at then
                    if win.sink and m and modAt(cfg, "doors", own) then
                        win.depth = math.max(limits.depth[1], d or 0.0, win.sink + math.max(m.hi.y, 0.0) + (fl.wallGap or limits.wallGap[3]))
                    end
                elseif modAt(cfg, "windows", own) and ((win.sink and not d) or (d and m)) then
                    win.depth = math.max(limits.depth[1], d or 0.0, (win.sink or sink[face]) + back)
                end
            end
        end
        return win
    end
    local function add(a, b, fl, fi, face, name, pos, flip)
        if cfg.dropAt and cfg.dropAt[fi] then return end
        local key        = name or face
        local legacy     = slotKey(slots, fi, key or "both")
        local read, slot = legacy, legacy
        if not fl.at then
            pos        = pos or ((face == "right" or face == "left") and interp(trackOf(face).s, trackOf(face).l, (a + b) / 2.0) or (a + b) / 2.0)
            read, slot = findKey({fl.moves or {}}, key or "both", pos, legacy, math.min(0.5, 0.45 * (fl.width + fl.gap)))
        end
        local mv       = fitted(cfg, fl, fl.moves and fl.moves[read], name or face)
        local win, why = nil, nil
        local ds       = mv and mv.s and (flip and -mv.s or mv.s) or 0.0
        if mv and (mv.s or mv.z) then win = make(a + ds, b + ds, fl, fi, face, mv, mv) end
        if win then
            win.home = {a = a, b = b, fl = fl, face = face}
        else
            win, why = make(a, b, fl, fi, face, nil, mv)
        end
        if mv and mv.off then
            if win and mv.stay then
                win.slot, win.read, win.gone = slot, read, true
                win.legacy                   = legacy
                p.ghosts[#p.ghosts + 1]      = win
            end
            return
        end
        if not win then
            if why then miss(p, fi, why) end
            return
        end
        if flip and fl.mirror and not (mv and mv.dir) then win.view.dir = (win.view.dir == "right") and "left" or "right" end
        if fl.shallow and (name == "start" or name == "end") and not win.depth and not Modules.model((mv and mv.dae) or fl.dae or "") then win.depth = p.depth[name] end
        win.wall            = name
        p.wins[#p.wins + 1] = finish(win, fl, mv, read, slot, legacy)
    end
    p.regions = {}
    for _, fl in ipairs(cfg.floors) do
        local e = cfg.edges and fl.edge and cfg.edges[cfg.edgeAt[fl.edge] or 0]
        if fl.span and (e or (fl.skin and fl.face and not cfg.edges)) then
            local face, a, b = fl.face or "right", fl.span[1], fl.span[2]
            if e then
                tracks.right = tracks.right or faceTrack(path, w, h, tan, s, -1, cfg.edges ~= nil)
                local t      = tracks.right
                local lc     = interp(t.s, t.l, e[1])
                face, a, b   = "right", interp(t.l, t.s, lc + a), interp(t.l, t.s, math.min(interp(t.s, t.l, e[2]), lc + b))
            end
            if fl.skin then
                p.regions[face] = p.regions[face] or {}
                local tall = math.huge
                for _, v in ipairs(h) do tall = math.min(tall, v) end
                local lo, hi                          = fl.sill, fl.sill + fl.height
                p.regions[face][#p.regions[face] + 1] = {a, b, (lo <= edgeSnap) and -math.huge or lo, (hi >= tall - edgeSnap) and math.huge or hi, fl.skin, skin = true}
            else
                ringCuts[#ringCuts + 1] = {a, b}
            end
        end
    end
    local rows, levels, banded = M.bands(cfg)
    for k, fl in ipairs((banded and not cfg.edges) and rows or {}) do
        for _, f in ipairs(fl.wall and faceKeys or {}) do
            p.regions[f]                    = p.regions[f] or {}
            p.regions[f][#p.regions[f] + 1] = {-math.huge, math.huge, levels[k - 1] or -math.huge, levels[k] or math.huge, fl.wall}
        end
    end
    for _, e in ipairs(cfg.edges or {}) do
        local tex = faceVal(cfg.walls, e.key or e.name or "right")
        if tex then
            p.regions.right = p.regions.right or {}
            p.regions.right[#p.regions.right + 1] = {e[1], e[2], -math.huge, math.huge, tex}
        end
        local inTex = cfg.hollow and faceVal(cfg.inner or {}, e.key or e.name or "right")
        if inTex then
            p.regions.left = p.regions.left or {}
            p.regions.left[#p.regions.left + 1] = {e[1], e[2], -math.huge, math.huge, inTex}
        end
    end
    for fi, fl in ipairs(cfg.floors) do
        local onSide = (not fl.face or fl.face == "right" or fl.face == "left") and not fl.skin
        local function open(f) return fc[f] and (fl.at ~= nil or not cfg.off[f]) end
        local put = fl.skin and 1 or 0
        for k, e in ipairs(cfg.edges or {}) do
            local name = e.name or "right"
            local len  = e.outer or (e[2] - e[1])
            local flip = name == "left" or name == "start"
            local mine = fl.edge and cfg.edgeAt[fl.edge] == k
            local cap  = name == "start" or name == "end"
            local nb   = #cfg.edges
            local function rec(x)
                return (not cap and (x.name == "start" or x.name == "end") and fc[x.name] and ends) and math.min(dep[x.name], endShare * len) or 0.0
            end
            local function onPath(u) return e[1] + (flip and (len - u) or u) - (len - (e[2] - e[1])) / 2.0 end
            local prev, nxt = cfg.edges[(k - 2) % nb + 1], cfg.edges[k % nb + 1]
            local key       = e.key or name
            local takes     = not fl.skin and ((fl.edge and mine) or (not fl.edge and (not fl.face or fl.face == name or fl.face == key)))
            if takes and fl.lone and (name == "right" or name == "left") and name ~= fl.lone then takes = false end
            local shown = fl.edge or (fl.fill and fl.face == key) or (faceVal(fc, key) and (fl.at ~= nil or not faceVal(cfg.off, key)))
            if fl.edge and not mine then
                put = put + 1
            elseif mine and fl.span and not fl.skin then
                tracks.right = tracks.right or faceTrack(path, w, h, tan, s, -1, cfg.edges ~= nil)
                local t      = tracks.right
                local lc     = interp(t.s, t.l, e[1])
                local le     = interp(t.s, t.l, e[2])
                local l0, l1 = lc + fl.span[1], math.min(le, lc + fl.span[2])
                put          = put + 1
                if l1 - l0 >= limits.width[1] then add(interp(t.l, t.s, l0), interp(t.l, t.s, l1), fl, fi, "right") end
            elseif takes and shown then
                local u0, u1 = rowRange(fl, rec(flip and nxt or prev), len - rec(flip and prev or nxt), cfg.margin, len)
                local geom   = (not cfg.thin or (fl.face and not wallKey(fl.face) and not fl.edge)) and "right" or nil
                local spans  = rowSpans(fl, u0, u1)
                put          = put + #spans
                for _, ab in ipairs(spans) do
                    local x0, x1 = u0 + ab[1], u0 + ab[2]
                    local a, b   = onPath(x0), onPath(x1)
                    if a > b then a, b = b, a end
                    if fl.dae then
                        tracks.right = tracks.right or faceTrack(path, w, h, tan, s, -1, cfg.edges ~= nil)
                        a, b         = chord(tracks.right, onPath((x0 + x1) / 2.0), fl.fill and (x1 - x0) or fl.width)
                    end
                    a, b = math.max(a, e[1] + cornerTol), math.min(b, e[2] - cornerTol)
                    add(a, b, fl, fi, geom, e.key or name, (x0 + x1) / 2.0, flip)
                end
            end
        end
        if not cfg.edges then
            local u0, u1 = rowRange(fl, dS, L - dE, cfg.margin, L)
            if onSide and fl.dae then
                for _, f in ipairs(cfg.thin and {"right"} or {"right", "left"}) do
                    if open(f) and (not fl.face or fl.face == f) then
                        tracks[f]    = tracks[f] or faceTrack(path, w, h, tan, s, (f == "right") and -1 or 1, cfg.edges ~= nil)
                        local t      = tracks[f]
                        local l0, l1 = interp(t.s, t.l, u0), interp(t.s, t.l, u1)
                        for _, ab in ipairs(rowSpans(fl, l0, l1)) do
                            local a, b = chord(t, interp(t.l, t.s, l0 + (ab[1] + ab[2]) / 2.0), fl.fill and (ab[2] - ab[1]) or fl.width)
                            add(a, b, fl, fi, (not cfg.thin or fl.face) and f or nil)
                        end
                    end
                end
            elseif onSide and (open("right") or open("left")) then
                local face = fl.face or (fc.left and not open("left") and "right") or (fc.right and not open("right") and "left") or nil
                if fl.kind == "niche" and not face then face = open("right") and "right" or "left" end
                local spans = rowSpans(fl, u0, u1)
                put         = put + #spans
                for _, ab in ipairs(spans) do add(u0 + ab[1], u0 + ab[2], fl, fi, face) end
            end
        end
        if onSide and not fl.dae and (cfg.edges or open("right") or open("left")) and put == 0 then miss(p, fi, "no room") end
    end
    for i = #p.wins, 1, -1 do
        local fw = p.wins[i]
        local fl = cfg.floors[fw.floor]
        if fl.fill then
            local cuts = {}
            for _, o in ipairs(p.wins) do
                if o ~= fw and cfg.floors[o.floor].at and (not o.face or not fw.face or o.face == fw.face) and o.a < fw.b and fw.a < o.b then
                    cuts[#cuts + 1] = {o.a - fillGap, o.b + fillGap}
                end
            end
            if #cuts > 0 then
                table.sort(cuts, function(x, y) return x[1] < y[1] end)
                table.remove(p.wins, i)
                for _, o in ipairs(p.wins) do
                    if o ~= fw and cfg.floors[o.floor].at and (not o.face or not fw.face or o.face == fw.face) and o.a < fw.b and fw.a < o.b then
                        local q, _, hd = Gate.sampleAt(path, w, h, tan, s, (o.a + o.b) / 2.0)
                        local over     = setmetatable({sill = o.view.apex - (q.z - hd) + fillGap}, {__index = fl})
                        if q.z - fillTop - (o.view.apex + fillGap) >= underLeast then
                            local tw = make(math.max(fw.a, o.a), math.min(fw.b, o.b), over, fw.floor, fw.face)
                            if tw then
                                tw.wall             = fw.wall
                                p.wins[#p.wins + 1] = finish(tw, fl, nil, fw.read, fw.slot, fw.legacy)
                            end
                        end
                    end
                end
                local from = fw.a
                for k = 1, #cuts + 1 do
                    local to = cuts[k] and cuts[k][1] or fw.b
                    if to - from >= limits.width[1] then
                        local nw = make(from, to, fl, fw.floor, fw.face)
                        if nw then
                            nw.wall = fw.wall
                            p.wins[#p.wins + 1] = finish(nw, fl, nil, fw.read, fw.slot, fw.legacy)
                        end
                    end
                    from = cuts[k] and math.max(from, cuts[k][2]) or from
                end
            end
        end
    end
    for i = 1, (cfg.edges and #p.wins or 0) do
        local win = p.wins[i]
        local fl  = cfg.floors[win.floor]
        if fl.park == "through" and win.void then
            local t          = trackOf("right")
            local c          = (win.a + win.b) / 2.0
            local ax, ay     = interp(t.s, t.x, c - trackStep), interp(t.s, t.y, c - trackStep)
            local bx, by     = interp(t.s, t.x, c + trackStep), interp(t.s, t.y, c + trackStep)
            local dl         = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
            local far, k, cs = rayHit(t.x, t.y, interp(t.s, t.x, c), interp(t.s, t.y, c), -(by - ay) / dl, (bx - ax) / dl, exitNear)
            if k and cs < exitMost then
                p.turned            = p.turned or {}
                p.turned[win.floor] = math.deg(math.acos(math.min(1.0, cs)))
            elseif k then
                local sh   = t.s[k[1]] + (t.s[k[1] + 1] - t.s[k[1]]) * k[2]
                local a, b = chord(t, sh, win.view.width / math.max(exitTurn, cs))
                local g    = nil
                for _, u in ipairs({a, sh, b}) do
                    local z = cfg.ground and core_terrain.getTerrainHeight(vec3(interp(t.s, t.x, u), interp(t.s, t.y, u), 0))
                    if z and z > -1e6 then g = g and math.max(g, z) or z end
                end
                local dz = g and (g - win.lo) or 0.0
                if dz < 0.0 and dz >= -rampFlat then dz = 0.0 end
                local copy = {}
                for key, v in pairs(fl) do copy[key] = v end
                copy.dae, copy.moves, copy.width = nil, nil, b - a
                if dz > 0.0 then copy.sill = fl.sill + dz + groundTol end
                if dz < 0.0 then copy.height = fl.height + dz end
                local ex   = (math.abs(dz) <= rampMost * far) and (copy.height >= rampLeast) and make(a, b, copy, win.floor, "right") or nil
                local want = win.lo + math.max(0.0, dz) + ((dz > 0.0) and groundTol or 0.0)
                if ex and ex.lo < want - 1e-3 then
                    copy.height = copy.height - (want - ex.lo)
                    ex          = (copy.height >= rampHead) and make(a, b, copy, win.floor, "right") or nil
                    if ex and ex.lo < want - 1e-3 then ex = nil end
                end
                if ex then
                    ex               = finish(ex, copy)
                    ex.exit, ex.foot = true, (dz < 0.0) and (win.lo + dz) or nil
                    win.rampTo       = win.lo + dz
                    p.wins[#p.wins + 1] = ex
                    if dz < 0.0 then
                        p.footHoles = p.footHoles or {}
                        p.footHoles[#p.footHoles + 1] = {a = a, b = b, z = win.lo + dz, top = math.min(win.lo, win.lo + dz + fl.height)}
                    end
                else
                    p.steep            = p.steep or {}
                    p.steep[win.floor] = dz
                end
            end
        end
    end
    for i = #p.wins, 1, -1 do
        local win = p.wins[i]
        if not win.exit and not win.void then
            for _, ex in ipairs(p.wins) do
                if ex.exit and win.a < ex.b + openGap and ex.a < win.b + openGap and win.lo < ex.view.apex and ex.lo < win.view.apex then
                    miss(p, win.floor, "overlaps another opening")
                    table.remove(p.wins, i)
                    break
                end
            end
        end
    end
    for _, win in ipairs(cfg.ground and cfg.edges and p.wins or {}) do
        local fl = cfg.floors[win.floor]
        local t  = trackOf("right")
        if fl.at and not win.exit and not win.gone and not win.flat and not (not fl.park and M.stepped(cfg, win, vec3(interp(t.s, t.x, win.c), interp(t.s, t.y, win.c), 0))) then
            local ax, ay = interp(t.s, t.x, win.a), interp(t.s, t.y, win.a)
            local bx, by = interp(t.s, t.x, win.b), interp(t.s, t.y, win.b)
            local dl     = math.max(1e-9, math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2))
            local ox, oy = (by - ay) / dl * walkOut, -(bx - ax) / dl * walkOut
            local g      = nil
            for _, u in ipairs({win.a, win.c, win.b}) do
                local z = surfaceAt(interp(t.s, t.x, u) + ox, interp(t.s, t.y, u) + oy, win.lo + walkUp)
                if z then g = g and math.max(g, z) or z end
            end
            local edge = fl.park and fl.style == "rect" and win.void and bay.edge(function(k)
                local u = win.a + (win.b - win.a) * k
                return bay.ground(vec3(interp(t.s, t.x, u), interp(t.s, t.y, u), 0), vec3(ox / walkOut, oy / walkOut, 0), walkOut, win.lo + walkUp)
            end, win.lo)
            if edge then g = math.max(edge.l, edge.r) end
            if g and (edge or g < win.lo - rampFlat) then
                win.slant          = edge
                local q, _, hd     = Gate.sampleAt(path, w, h, tan, s, win.c)
                local H            = win.view.apex - win.lo
                win.foot, win.full = g, H
                if g + H - win.lo >= underLeast then
                    win.view.apex = g + H
                else
                    win.under = true
                end
                win.lo      = math.min(win.lo, q.z - hd)
                p.footHoles = p.footHoles or {}
                p.footHoles[#p.footHoles + 1] = {a = win.a, b = win.b, z = edge and edge.z or g, top = math.min(win.lo, g + H)}
            end
        end
    end
    if #p.wins == 0 then return path, w, h, tan, gateAt, p end
    for i, win in ipairs(p.wins) do
        if win.home then
            for j, o in ipairs(p.wins) do
                if j ~= i and not (win.own or o.own) and (not win.face or not o.face or win.face == o.face) and win.a < o.b and o.a < win.b
                   and win.lo < o.view.apex and o.lo < win.view.apex then
                    local mine = fitted(cfg, win.home.fl, win.home.fl.moves and win.home.fl.moves[win.read], win.home.face)
                    local back = make(win.home.a, win.home.b, win.home.fl, win.floor, win.home.face, nil, mine)
                    if back then p.wins[i] = finish(back, win.home.fl, mine, win.read, win.slot, win.legacy) end
                    break
                end
            end
        end
    end

    for i, w1 in ipairs(p.wins) do
        for j = i + 1, #p.wins do
            local w2 = p.wins[j]
            if (w1.own or w2.own) and (not w1.face or not w2.face or w1.face == w2.face) and w1.a < w2.b and w2.a < w1.b
               and w1.lo < w2.view.apex and w2.lo < w1.view.apex then
                p.touch                            = p.touch or {}
                p.touch[w1.slot], p.touch[w2.slot] = true, true
            end
        end
    end

    local turned, drop = {}, {}
    if cfg.edges then turned, drop = bay.flatten(p, path, w, tan, s) end

    local events = {}
    for _, win in ipairs(p.wins) do
        win.grid = samples(win)
        for _, u in ipairs(win.grid) do events[#events + 1] = u end
    end
    for i = 1, #p.wins do
        for j = i + 1, #p.wins do
            local w1, w2 = p.wins[i], p.wins[j]
            local lo, hi = math.max(w1.a, w2.a), math.min(w1.b, w2.b)
            if w1.floor ~= w2.floor and hi > lo then
                local grid = {lo, hi}
                for _, g in ipairs({w1.grid, w2.grid}) do
                    for _, u in ipairs(g) do
                        if u > lo and u < hi then grid[#grid + 1] = u end
                    end
                end
                table.sort(grid)
                crossings(w1, w2, grid, events)
            end
        end
    end
    for _, fl in ipairs(cfg.floors) do
        if fl.park == "hall" and isEnd(fl.face) then
            local D = math.min(fl.depth or parkDepth, L)
            events[#events + 1] = (fl.face == "start") and D or (L - D)
        end
    end
    table.sort(events)

    local np, nw, nh, nt, ng, ns = {}, {}, {}, {}, gateAt and {} or nil, {}
    local function push(q, wd, hd, tv, gi, u)
        local k = #np + 1
        np[k], nw[k], nh[k], nt[k], ns[k] = q, wd, hd, tv, u
        if ng then ng[k] = gi or false end
    end
    local e = 1
    for i = 1, #path do
        while e <= #events and events[e] < s[i] - snapTol do
            local u = events[e]
            if #ns == 0 or u - ns[#ns] > snapTol then
                local q, wd, hd, tv = Gate.sampleAt(path, w, h, tan, s, u)
                local d             = cfg.edges and i > 1 and C.horiz(path[i] - path[i - 1])
                push(q, wd, hd, turned[u] or (d and d:length() > 1e-9 and d) or tv, false, u)
            end
            e = e + 1
        end
        while e <= #events and events[e] <= s[i] + snapTol do e = e + 1 end
        if not drop[i] then push(path[i], w[i], h[i], tan[i], gateAt and gateAt[i], s[i]) end
    end

    local function indexOf(u)
        local best, bestD = nil, math.huge
        for k, v in ipairs(ns) do
            local d = math.abs(v - u)
            if d < bestD then best, bestD = k, d end
        end
        return best
    end
    local kept = {}
    for _, win in ipairs(p.wins) do
        win.ia, win.ib = indexOf(win.a), indexOf(win.b)
        if win.ib > win.ia then kept[#kept + 1] = win end
    end
    p.wins = kept
    return np, nw, nh, nt, ng, p
end

-- =============================================================================
-- MATERIALS
-- =============================================================================

local function overrides(cfg)
    for _, k in ipairs(faceKeys) do
        if cfg.walls[k] then return true end
    end
    return false
end

local function lerpItem(x, y, t)
    return {p = x.p + (y.p - x.p) * t, k = x.k, a = x.a + (y.a - x.a) * t, ua = x.ua and y.ua and (x.ua + (y.ua - x.ua) * t) or nil, b = x.b + (y.b - x.b) * t, r = x.r + (y.r - x.r) * t}
end

local function cut(items, level, keepAbove, key)
    local out, n = {}, #items
    key          = key or "r"
    for i = 1, n do
        local A, B = items[i], items[i % n + 1]
        local inA  = keepAbove and (A[key] >= level) or (not keepAbove and A[key] <= level)
        local inB  = keepAbove and (B[key] >= level) or (not keepAbove and B[key] <= level)
        if inA then out[#out + 1] = A end
        if inA ~= inB then
            local lo, hi = A, B
            if B[key] < A[key] then lo, hi = B, A end
            out[#out + 1] = lerpItem(lo, hi, (level - lo[key]) / (hi[key] - lo[key]))
        end
    end
    return out
end

local function inside(piece, R)
    local mid = cut(cut(piece, R[1], true, "a"), R[2], false, "a")
    if #mid < 3 then return {}, {piece} end
    return cut(cut(mid, R[3], true), R[4], false), {cut(piece, R[1], false, "a"), cut(piece, R[2], true, "a"), cut(mid, R[3], false), cut(mid, R[4], true)}
end

local function uvOf(U, it)
    if it.k == "c" then return U.capCurbUV(it.a, 0.0, it.b) end
    return {U.curbU(it.ua or it.a), U.curbFaceV(it.b)}
end

local function put(p, ctx, face, items, want, tex, plain)
    local function emitKey(key, its)
        if #its < 3 then return end
        ctx.withStyle(key, function()
            local vs, uvs = {}, {}
            for i, it in ipairs(its) do vs[i], uvs[i] = it.p, uvOf(ctx.uv, it) end
            ctx.emitFace(ctx.smFor(key), vs, uvs, want)
        end)
    end
    if tex then return emitKey(tex, items) end
    local regs = (not plain) and p.regions and p.regions[face] or nil
    local function emitWall(key, piece)
        if not regs then return emitKey(key, piece) end
        local rest = {piece}
        for _, R in ipairs(regs) do
            local left = {}
            for _, q in ipairs(rest) do
                local own, others = inside(q, R)
                emitKey(R[5], own)
                for _, o in ipairs(others) do
                    if #o >= 3 then left[#left + 1] = o end
                end
            end
            rest = left
        end
        for _, q in ipairs(rest) do emitKey(key, q) end
    end
    emitWall(p.useOverrides and not p.cfg.edges and p.cfg.walls[face] or nil, items)
end

-- =============================================================================
-- FACES
-- =============================================================================

local function faceP(st, c, z)
    local b, t = st.bot[c], st.top[c]
    local dz   = t.z - b.z
    local f    = (math.abs(dz) > 1e-9) and ((z - b.z) / dz) or 0.0
    return b + (t - b) * f
end

local function depthFromTop(st, c, z)
    local b, t = st.bot[c], st.top[c]
    local dz   = t.z - b.z
    local f    = (math.abs(dz) > 1e-9) and ((z - b.z) / dz) or 0.0
    return st.height + (st.chamfer - st.height) * f
end

local function zipper(A, B, emit)
    local i, j, m, n = 1, 1, #A, #B
    while i < m or j < n do
        local advA
        if i == m then
            advA = false
        elseif j == n then
            advA = true
        else
            advA = (A[i + 1].p - B[j].p):length() <= (A[i].p - B[j + 1].p):length()
        end
        if advA then
            emit(A[i], A[i + 1], B[j])
            i = i + 1
        else
            emit(A[i], B[j + 1], B[j])
            j = j + 1
        end
    end
end

local function frameOf(st, nc, i)
    local O   = st.bot[1]
    local d   = st.bot[nc] - O
    local u   = C.horiz(d)
    local w   = vec3(d.x, d.y, 0):length()
    local k   = (w > 1e-9) and d.z / w or 0.0
    local top = math.huge
    for ci = 1, nc do top = math.min(top, st.top[ci].z - O.z - k * (st.top[ci] - O):dot(u)) end
    return {O = O, u = u, w = w, k = k, top = top, s = st.s, i = i}
end

local function frameLerp(A, B, t)
    return {O = A.O + (B.O - A.O) * t, u = C.horiz(A.u + (B.u - A.u) * t), w = A.w + (B.w - A.w) * t, k = (A.k or 0.0) + ((B.k or 0.0) - (A.k or 0.0)) * t,
            top = A.top + (B.top - A.top) * t, s = A.s + (B.s - A.s) * t}
end

local function frameAtS(F, s)
    if s <= F[1].s then return F[1] end
    if s >= F[#F].s then return F[#F] end
    local k = 1
    while k < #F - 1 and F[k + 1].s < s do k = k + 1 end
    local A, B = F[k], F[k + 1]
    if math.abs(s - A.s) < 1e-9 then return A end
    if math.abs(s - B.s) < 1e-9 then return B end
    return frameLerp(A, B, (s - A.s) / math.max(1e-9, B.s - A.s))
end

local function mapPt(fr, x, z)
    return vec3(fr.O.x + fr.u.x * x, fr.O.y + fr.u.y * x, z + (fr.k or 0.0) * x)
end

local function tunnelFits(t, fr)
    return t.x0 >= clearance and t.x1 <= fr.w - clearance and t.zlo >= baseGap and t.ztop <= fr.top - clearance
end

local function framesOf(p, stations, nc)
    if p.frames then return p.frames end
    local F = {}
    for i = 1, #stations do
        if not (stations[i].bot[1] and stations[i].bot[nc]) then return nil end
        F[i] = frameOf(stations[i], nc, i)
    end
    p.frames = F
    return F
end

local function bentFrames(F)
    for k = 2, #F do
        if F[k].u:dot(F[1].u) < 1.0 - 1e-9 then return true end
    end
    return false
end

local function rigidOf(F, face)
    local from = (face == "start") and F[1] or F[#F]
    local next = (face == "start") and F[2] or F[#F - 1]
    local t    = vec3(-from.u.y, from.u.x, 0)
    if t:dot(next.O - from.O) < 0 then t = -t end
    return {O = from.O, u = from.u, w = from.w, k = from.k, s = from.s, ds = (face == "start") and t or -t, t = t}
end

local function rigidDepth(F, r, x0, x1, D)
    local best = D
    for _, fr in ipairs(F) do
        for _, x in ipairs({x0, x1}) do
            local a   = r.O + r.u * x
            local det = r.t.x * (-fr.u.y) - r.t.y * (-fr.u.x)
            if math.abs(det) > 1e-9 then
                local dx, dy = fr.O.x - a.x, fr.O.y - a.y
                local d      = (dx * (-fr.u.y) - dy * (-fr.u.x)) / det
                local xr     = (r.t.x * dy - r.t.y * dx) / det
                if d > 1e-6 and d < best and (xr < clearance or xr > fr.w - clearance) then best = d end
            end
        end
    end
    return best
end

local function parkEnds(p, stations, ctx)
    if p.ends then return p.ends end
    p.ends  = {}
    local F = framesOf(p, stations, ctx.nc)
    if not F then return p.ends end
    local cfg        = p.cfg
    local sMin, sMax = F[1].s, F[#F].s
    for fi, fl in ipairs(cfg.floors) do
        if fl.park and isEnd(fl.face) and not (cfg.dropAt and cfg.dropAt[fi]) then
            local from   = (fl.face == "start") and F[1] or F[#F]
            local u0, u1 = rowRange(fl, 0.0, from.w, cfg.margin)
            local spans  = rowSpans(fl, u0, u1)
            if #spans == 0 then miss(p, fi, "no room") end
            for _, ab in ipairs(spans) do
                local x0, x1 = u0 + ab[1], u0 + ab[2]
                local D      = (fl.park == "through") and (sMax - sMin) or math.min(fl.depth or parkDepth, sMax - sMin - nicheBack)
                local rigid  = fl.park ~= "through" and bentFrames(F) and rigidOf(F, fl.face) or nil
                if rigid then D = math.max(nicheBack, rigidDepth(F, rigid, u0 + ab[1], u0 + ab[2], D) - nicheBack) end
                local s0, s1 = sMin, sMin + D
                if fl.face == "end" then s0, s1 = sMax - D, sMax end
                local z0, z1 = from.O.z + fl.sill, from.O.z + fl.sill + fl.height
                local meets  = false
                for _, e in ipairs(p.ends) do
                    if (e.face == fl.face or e.through or fl.park == "through") and x0 < e.x1 + clearance and e.x0 < x1 + clearance and z0 < e.z1 + clearance and e.z0 < z1 + clearance then meets = true end
                end
                if meets then
                    miss(p, fi, "overlaps another opening")
                elseif x0 >= clearance and x1 <= from.w - clearance and fl.sill + fl.height <= from.top - clearance then
                    p.ends[#p.ends + 1] = {fi = fi, fl = fl, face = fl.face, x0 = x0, x1 = x1, z0 = from.O.z + fl.sill, z1 = from.O.z + fl.sill + fl.height,
                                           s0 = s0, s1 = s1, through = fl.park == "through", dark = fl.dark, rigid = rigid, inner = fl}
                    hit(p, fi)
                else
                    miss(p, fi, "no room")
                end
            end
        end
    end
    return p.ends
end

local function hollowBox(p, F, W, open)
    local h = p.cfg.hollow
    if not h then return nil end
    local t   = h.wall
    local O   = F[1].O
    local top = math.huge
    for _, f in ipairs(F) do top = math.min(top, f.top) end
    local s0, s1 = F[1].s + t, F[#F].s - t
    if s1 - s0 < 2.0 * clearance or W - 2.0 * t < 2.0 * clearance or top - hollowSlab < 2.0 * clearance then return nil end
    return {s0 = s0, s1 = s1, x0 = t, x1 = W - t, z0 = O.z + clearance, z1 = O.z + top - (open and 0.0 or hollowSlab), face = "right", open = open or nil}
end

local function tunnels(p, stations, ctx)
    local nc, np, cfg = ctx.nc, ctx.np, p.cfg
    local rows        = {}
    for fi, fl in ipairs(cfg.floors) do
        if (fl.face == "start" or fl.face == "end") and not fl.skin then rows[#rows + 1] = fi end
    end
    if #rows == 0 then return {} end
    if ctx.seam then
        for _, fi in ipairs(rows) do miss(p, fi, "a closed wall has no ends") end
        return {}
    end
    local F = {}
    for i = 1, np do
        if not (stations[i].bot[1] and stations[i].bot[nc]) then return {} end
        F[i] = frameOf(stations[i], nc, i)
    end
    p.frames         = F
    local sMin, sMax = F[1].s, F[np].s
    local out        = {}
    for _, fi in ipairs(rows) do
        local fl     = cfg.floors[fi]
        local from   = (fl.face == "start") and F[1] or F[np]
        local u0, u1 = rowRange(fl, 0.0, from.w, cfg.margin)
        local spans  = rowSpans(fl, u0, u1)
        if #spans == 0 then miss(p, fi, "no room") end
        for _, ab in ipairs(spans) do
            local win  = newWin(u0 + ab[1], u0 + ab[2], fl.sill, fl, fi)
            local xs   = samples(win)
            local ztop = -math.huge
            for _, x in ipairs(xs) do ztop = math.max(ztop, hiAt(win, x)) end
            local t = {fi = fi, fl = fl, key = fl.face, through = fl.kind == "through", win = win, xs = xs, x0 = win.a, x1 = win.b,
                       zlo = win.lo, ztop = ztop, top0 = hiAt(win, win.a), top1 = hiAt(win, win.b), holes = {right = {}, left = {}}}
            local D = t.through and (sMax - sMin) or math.min(fl.depth or cfg.depth, sMax - sMin)
            if fl.face == "start" then t.sa, t.sb = sMin, sMin + D else t.sa, t.sb = sMax - D, sMax end
            local why   = nil
            local order = {}
            for i = 1, np do
                if F[i].s > t.sa - 1e-9 and F[i].s < t.sb + 1e-9 then order[#order + 1] = F[i] end
            end
            if fl.face == "end" then
                local r = {}
                for k = #order, 1, -1 do r[#r + 1] = order[k] end
                order = r
            end
            local good, cut = nil, false
            for _, fr in ipairs(order) do
                if not tunnelFits(t, fr) then
                    if not good then
                        why = "no room"
                    elseif t.through then
                        why = "does not fit inside the wall along its length"
                    elseif fl.face == "start" then
                        t.sb = good.s
                    else
                        t.sa = good.s
                    end
                    cut = true
                    break
                end
                good = fr
            end
            if good and not cut and not t.through and not tunnelFits(t, frameAtS(F, (fl.face == "start") and t.sb or t.sa)) then
                if fl.face == "start" then t.sb = good.s else t.sa = good.s end
            end
            if not why and t.sb - t.sa < 0.05 then why = "no room" end
            for _, o in ipairs(out) do
                if not why and t.sa < o.sb + clearance and o.sa < t.sb + clearance and t.x0 < o.x1 + clearance and o.x0 < t.x1 + clearance
                   and t.zlo < o.ztop + clearance and o.zlo < t.ztop + clearance then
                    why = "overlaps another opening"
                end
            end
            if why then
                miss(p, fi, why)
            else
                hit(p, fi)
                out[#out + 1] = t
            end
        end
    end
    return out
end

local function tunnelHit(p, win, stations, reach)
    for _, t in ipairs(p.tun or {}) do
        local sa, sb = stations[win.ia].s, stations[win.ib].s
        if sa < t.sb + clearance and t.sa < sb + clearance then
            local F, zOver = p.frames, false
            for i = win.ia, win.ib do
                local z0 = F[i].O.z
                if win.lo < z0 + t.ztop + clearance and win.hi[i] > z0 + t.zlo - clearance then zOver = true end
            end
            local into = {}
            if zOver then
                for i = win.ia, win.ib do
                    if reach.right and reach.right(i) > t.x0 - clearance then into.right = true end
                    if reach.left and reach.left(i) > F[i].w - t.x1 - clearance then into.left = true end
                end
            end
            if into.right or into.left then
                local fits = sa >= t.sa + clearance and sb <= t.sb - clearance
                for i = win.ia, win.ib do
                    local z0 = F[i].O.z
                    if win.lo < z0 + t.zlo + baseGap then fits = false end
                    if into.right and win.hi[i] > z0 + t.top0 - clearance then fits = false end
                    if into.left and win.hi[i] > z0 + t.top1 - clearance then fits = false end
                end
                return t, into, fits
            end
        end
    end
    return nil
end

function bay.place(p, stations, c, win, pl)
    local last = stations[win.ib]
    local L, R = faceP(stations[win.ia], c, win.lo), faceP(last, c, win.lo)
    local u    = C.horiz(R - L)
    local n    = vec3(-u.y, u.x, 0)
    if n:dot(pl.inward) < 0 then n = n * -1.0 end
    local z0  = win.foot or win.lo
    local arc = {}
    for i = win.ia, win.ib do
        local q       = faceP(stations[i], c, win.lo) - L
        arc[#arc + 1] = {i = i, x = q:dot(u), off = -q:dot(n), z = win.under and z0 + win.full or win.hi[i], s = stations[i].s}
    end
    local wide = C.flat(R - L):length()
    local out  = 0.0
    local dae  = win.dae or pl.row.dae
    local m    = dae and modAt(p.cfg, pl.row.at and "doors" or "windows", pl.wall or pl.face) and Modules.model(dae)
    if m then
        local proud = -m.lo.y - (win.sink or (pl.row.park and 0.0) or p.sink[pl.face] or 0.0) - bay.show
        if m.hi.z - Modules.sill(dae) > pl.height + bay.show and proud > 0.0 then
            for _, a in ipairs(arc) do out = math.max(out, a.off - proud) end
        end
    end
    pl.origin                     = vec3((L.x + R.x) / 2.0, (L.y + R.y) / 2.0, z0)
    pl.inward, pl.along, pl.width = n, u, wide
    pl.bay                        = {arc = arc, out = out, L = L - n * out, R = R - n * out, z0 = z0, void = win.void or false}
    win.bays                      = win.bays or {}
    win.bays[(c == 1) and 1 or 2] = pl.bay
    pl.bays = win.bays
end

function bay.ends(pl)
    if pl.bay then return pl.bay.L, pl.bay.R end
    local half = pl.along:normalized() * (pl.width / 2.0)
    return pl.origin - half, pl.origin + half
end

function bay.front(pl, x)
    if not pl.bay then return 0.0 end
    local arc = pl.bay.arc
    for k = 1, #arc - 1 do
        local a, b = arc[k], arc[k + 1]
        if x <= b.x or k == #arc - 1 then return math.max(pl.bay.out, a.off + (b.off - a.off) * math.max(0.0, math.min(1.0, (x - a.x) / math.max(1e-9, b.x - a.x)))) end
    end
    return pl.bay.out
end

local foot = {}

local function sides(p, stations, ctx)
    if not p then return nil end
    local nc, np, cfg = ctx.nc, ctx.np, p.cfg
    local any         = overrides(cfg)
    local gated       = false
    for i = 1, np do
        if ctx.gateAt and ctx.gateAt[i] then gated = true end
    end
    p.useOverrides = (any or (p.regions and next(p.regions) ~= nil)) and not gated
    p.tun          = cfg.plain and tunnels(p, stations, ctx) or nil
    local faceName = {[1] = "right", [nc] = "left"}
    local function needs(c) return p.useOverrides and (cfg.walls[faceName[c]] ~= nil or (p.regions and p.regions[faceName[c]] ~= nil)) end
    local fR, fL = cfg.faces.right or cfg.edges ~= nil, cfg.faces.left
    local other  = {[1] = nc, [nc] = 1}

    local kept = {}
    for _, win in ipairs(p.wins) do
        local ok = win.ia > 1 and win.ib < np
        if not ok then miss(p, win.floor, "too close to the end of the wall") end
        for i = math.max(1, win.ia - 1), math.min(np, win.ib + 1) do
            if ctx.gateAt and ctx.gateAt[i] then
                if ok then miss(p, win.floor, "meets a gate") end
                ok = false
            end
        end
        local tmin = math.huge
        if ok then
            win.hi = {}
            for i = win.ia, win.ib do
                local st = stations[i]
                if not (st.bot[1] and st.bot[nc]) then ok = false break end
                tmin      = math.min(tmin, (st.bot[nc] - st.bot[1]):length())
                win.hi[i] = hiAt(win, st.s)
            end
        end
        if ok then
            local fl    = cfg.floors[win.floor]
            local kind  = fl.kind
            win.through = fl.park == "through" or (cfg.thin and (not win.face or fl.at ~= nil or (fl.fill and fl.glass ~= nil) or not win.flat)) or (not win.face and (kind == "through" or (kind == nil and ((fR and p.depth.right or 0.0) + (fL and p.depth.left or 0.0)) >= tmin - 1e-9)))
            if cfg.edges and (kind == "niche" or win.hall) then tmin = M.roomBehind(stations, nc, win) or tmin end
            if cfg.edges and kind == "through" and not win.depth and not fl.depth and not fl.at and not fl.face then win.depth, win.open = M.roomBehind(stations, nc, win), true end
            win.cap   = (kind == "niche" or win.hall) and math.max(0.0, tmin - nicheBack) + (win.bay and win.bay.front or 0.0) or nil
            win.depth = win.depth or fl.depth
            if p.tun and #p.tun > 0 then
                local function d(f) return math.min(win.depth or p.depth[f], win.cap or math.huge) end
                local reach = {}
                if win.through then
                    reach.right = function() return math.huge end
                    reach.left  = function() return math.huge end
                else
                    if fR and win.face ~= "left" then reach.right = function() return d("right") end end
                    if fL and win.face ~= "right" then reach.left = function() return d("left") end end
                end
                local t, into, fits = tunnelHit(p, win, stations, reach)
                if t and fits then
                    win.into, win.intoSides = t, into
                elseif t then
                    miss(p, win.floor, "meets a tunnel")
                    ok = false
                end
            end
            if ok then kept[#kept + 1] = win end
        end
    end

    local parent = {}
    for k = 1, #kept do parent[k] = k end
    local function find(k)
        while parent[k] ~= k do k = parent[k] end
        return k
    end
    local function shares(w1, w2)
        if (not w1.single) ~= (not w2.single) then return false end
        return w1.through or w2.through or not (w1.face and w2.face) or w1.face == w2.face
    end
    for a = 1, #kept do
        for b = a + 1, #kept do
            local w1, w2 = kept[a], kept[b]
            for i = math.max(w1.ia, w2.ia), shares(w1, w2) and math.min(w1.ib, w2.ib) or -1 do
                if w1.lo <= w2.hi[i] + 1e-9 and w2.lo <= w1.hi[i] + 1e-9 then
                    parent[find(a)] = find(b)
                    break
                end
            end
        end
    end
    local compThrough = {}
    for k, win in ipairs(kept) do
        if win.through then compThrough[find(k)] = true end
    end
    for k, win in ipairs(kept) do win.through = compThrough[find(k)] == true and not win.into end

    local function facesOf(win)
        if win.flat then
            local t = {}
            if fR and win.face ~= "left" then t[#t + 1] = 1 end
            if fL and win.face ~= "right" then t[#t + 1] = nc end
            return t
        end
        if win.into then
            local t = {}
            if win.intoSides.right then t[#t + 1] = 1 end
            if win.intoSides.left then t[#t + 1] = nc end
            return t
        end
        if win.through then return {1, nc} end
        local t = {}
        if fR and win.face ~= "left" then t[#t + 1] = 1 end
        if fL and win.face ~= "right" then t[#t + 1] = nc end
        return t
    end
    local function topOf(win)
        local z = win.lo
        for i = win.ia, win.ib do z = math.max(z, win.hi[i]) end
        return z
    end
    local function covered(win, c)
        if win.single then return false end
        local fill = cfg.floors[win.floor].fill
        for _, d in ipairs(kept) do
            local g = (fill and 0.0) or ((cfg.floors[d.floor].tight and doorGap or winGap) + 1e-6)
            if d.single and (d.face == faceName[c] or d.through) and win.a < d.b + g and d.a < win.b + g
               and win.lo < topOf(d) and d.lo < topOf(win) then
                return true
            end
        end
        return false
    end
    local Wmin = math.huge
    for i = 1, np do
        local st = stations[i]
        if st.bot[1] and st.bot[nc] then Wmin = math.min(Wmin, (st.bot[nc] - st.bot[1]):length()) end
    end
    local function intoPark(win)
        local dd    = math.min(win.depth or p.depth[win.face or "right"] or 0.0, win.cap or math.huge)
        local right = win.face ~= "left"
        local room  = nil
        local g     = (win.role == "door") and doorGap or clearance
        local wide  = (cfg.floors[win.floor].fill and 0.0) or ((win.role == "door") and openGap or winGap)
        for _, d in ipairs(kept) do
            local near = (wide > doorGap and cfg.floors[d.floor].tight) and doorGap or wide
            if d.void and (d.through or d.face == win.face) and win.a < d.b + near and d.a < win.b + near and win.lo < topOf(d) and d.lo < topOf(win) then
                miss(p, win.floor, "overlaps a parking")
                return false
            end
            if d.void and win.a < d.b + g and d.a < win.b + g and win.lo < topOf(d) and d.lo < topOf(win) then
                local D = math.min(d.depth or parkDepth, Wmin - nicheBack)
                if D > Wmin - math.max(dd, nicheBack) - clearance then room = {x = Wmin - D, dark = d.dark, inner = d.inner} end
            end
        end
        local sa, sb = stations[win.ia].s, stations[win.ib].s
        for _, e in ipairs((p.cfg.floors and parkEnds(p, stations, ctx)) or {}) do
            local x0 = right and e.x0 or Wmin - e.x1
            if sa < e.s1 + clearance and e.s0 < sb + clearance and win.lo < e.z1 and e.z0 < topOf(win) and x0 < dd + clearance then
                room = {x = math.max(x0, 0.0), dark = e.dark, inner = e.fl}
            end
        end
        local hollow = p.cfg.hollow
        if not room and hollow and not win.through and hollow.wall < Wmin / 2.0 - clearance then room = {x = hollow.wall, both = not win.face} end
        if room then
            win.void, win.dark, win.hall, win.open, win.tex, win.cap = true, room.dark, nil, nil, nil, nil
            win.inner, win.both                                      = room.inner, room.both
            win.depth                                                = math.min(room.x + 0.05, Wmin - nicheBack)
        end
        return true
    end
    local final = {}
    for _, win in ipairs(kept) do
        local ok = true
        for _, c in ipairs(facesOf(win)) do
            for i = win.ia, win.ib do
                local st = stations[i]
                if not (st.bot[c] and st.top[c]) or (win.lo < st.bot[c].z + baseGap and not win.foot) or win.hi[i] > st.top[c].z - clearance then
                    ok = false
                end
            end
        end
        if not ok then miss(p, win.floor, "too high for the wall") end
        if ok and win.glass then
            local pts = {}
            for _, c in ipairs(facesOf(win)) do
                for i = win.ia, win.ib do pts[#pts + 1] = stations[i].bot[c] end
            end
            lift(win, pts)
            for i = win.ia, win.ib do
                if win.hi[i] - win.lo < 0.3 then ok = false end
            end
        end
        if ok and not (cfg.edges and not cfg.ground and cfg.floors[win.floor].park and (win.wall == "start" or win.wall == "end")) then
            for _, c in ipairs(facesOf(win)) do
                for i = win.ia, win.ib do
                    if ok and buried(stations[i].bot[c], win.lo, win.role ~= "window" or win.glass ~= nil) then ok = false end
                end
            end
            if not ok then miss(p, win.floor, "below the ground") end
        end
        if ok and win.role ~= "park" and not win.void and not win.flat and not win.under then ok = intoPark(win) end
        if ok and not win.void then
            local sides, hid = facesOf(win), 0
            for _, c in ipairs(sides) do
                if covered(win, c) then hid = hid + 1 end
            end
            if hid > 0 and (win.through or hid == #sides) then
                ok = false
                miss(p, win.floor, "overlaps another opening")
            end
        end
        if ok and win.single then
            for _, d in ipairs(final) do
                if ok and d.single and d.floor ~= win.floor and (d.face == win.face or d.through or win.through) and win.a < d.b + openGap and d.a < win.b + openGap
                   and win.lo < topOf(d) and d.lo < topOf(win) then
                    ok = false
                    miss(p, win.floor, "overlaps another opening")
                end
            end
        end
        if ok then
            hit(p, win.floor)
            win.run = {[win.ia] = 0.0}
            for i = win.ia + 1, win.ib do
                local ds = stations[i].s - stations[i - 1].s
                local dz = win.hi[i] - win.hi[i - 1]
                win.run[i] = win.run[i - 1] + math.sqrt(ds * ds + dz * dz)
            end
            final[#final + 1] = win
        end
    end
    p.final = final
    for _, win in ipairs(final) do
        if win.into then
            for _, side in ipairs({"right", "left"}) do
                if win.intoSides[side] then table.insert(win.into.holes[side], win) end
            end
        end
    end
    p.placed = p.placed or {}
    for _, g in ipairs(p.ghosts or {}) do
        for _, c in ipairs({1, nc}) do
            if (c == 1 and fR and g.face ~= "left") or (c == nc and fL and g.face ~= "right") then
                local k = 1
                while k < np - 1 and stations[k + 1].s < g.c do k = k + 1 end
                local A, B = stations[k], stations[k + 1]
                if A and B and A.bot[c] and B.bot[c] and A.bot[other[c]] and B.bot[other[c]] then
                    local t   = (B.s - A.s > 1e-9) and math.max(0.0, math.min(1.0, (g.c - A.s) / (B.s - A.s))) or 0.0
                    local pa  = faceP(A, c, g.lo)
                    local pb  = faceP(B, c, g.lo)
                    local inA = C.horiz(A.bot[other[c]] - A.bot[c])
                    local inB = C.horiz(B.bot[other[c]] - B.bot[c])
                    p.placed[#p.placed + 1] = {row = cfg.floors[g.floor], origin = pa + (pb - pa) * t, inward = C.horiz(inA + (inB - inA) * t), face = faceName[c],
                                               slot = g.slot, read = g.read, legacy = g.legacy, fi = g.floor, along = C.horiz(pb - pa), width = g.wide or g.view.width, height = g.view.apex - g.lo, gone = true}
                end
            end
        end
    end
    p.boxes, p.sideWins = {}, final
    local F             = framesOf(p, stations, nc)
    if F then
        local W = math.huge
        for _, f in ipairs(F) do W = math.min(W, f.w) end
        p.width = W
        for _, win in ipairs(final) do
            if win.void then
                local top = win.lo
                for i = win.ia, win.ib do top = math.max(top, win.hi[i]) end
                local D      = math.min(win.depth or parkDepth, W - nicheBack)
                local x0, x1 = 0.0, D
                if win.through then x1 = farSide elseif win.face == "left" then x0, x1 = W - D, farSide end
                p.boxes[#p.boxes + 1] = {s0 = stations[win.ia].s, s1 = stations[win.ib].s, x0 = x0, x1 = x1, z0 = win.lo, z1 = top, dark = win.dark, face = win.face or "right",
                                         inner = win.inner}
                if win.both then
                    p.boxes[#p.boxes + 1] = {s0 = stations[win.ia].s, s1 = stations[win.ib].s, x0 = W - D, x1 = farSide, z0 = win.lo, z1 = top, face = "left"}
                end
            end
        end
        local box = hollowBox(p, F, W, ctx.openTop)
        if box then p.boxes[#p.boxes + 1] = box end
        p.panes = {}
        for _, win in ipairs(final) do
            if win.glass and win.glass ~= openGlass then
                local top = win.lo
                for i = win.ia, win.ib do top = math.max(top, win.hi[i]) end
                local d     = win.void and (p.cfg.hollow.wall / 2.0) or math.min(paneFront, (win.depth or p.depth[win.face or "right"] or 0.0) / 2.0)
                local sides = facesOf(win)
                if win.through and p.cfg.thin then d, sides = W / 2.0, {1} end
                for _, c in ipairs(sides) do
                    if not covered(win, c) then
                        p.panes[#p.panes + 1] = {side = true, s0 = stations[win.ia].s, s1 = stations[win.ib].s, x = (c == 1) and d or (W - d), out = (c == 1) and -1.0 or 1.0,
                                                 z0 = win.lo, z1 = top, mat = win.glass, tex = win.glassTex, face = faceName[c]}
                    end
                end
            end
        end
    end
    if #final == 0 and not (needs(1) or needs(nc)) then return nil end

    local taken = {}
    p.placed    = p.placed or {}
    for _, c in ipairs({1, nc}) do
        local wc = {}
        for _, win in ipairs(final) do
            for _, f in ipairs(facesOf(win)) do
                if f == c and not covered(win, c) then wc[#wc + 1] = win end
            end
        end
        local cutting = {}
        for _, win in ipairs(wc) do
            if not (win.flat or win.under) then cutting[#cutting + 1] = win end
        end
        if #cutting > 0 or needs(c) then taken[c] = {wins = cutting} end
        for _, win in ipairs(wc) do
            local k = win.ia
            while k < win.ib - 1 and stations[k + 1].s < win.c do k = k + 1 end
            local A, B = stations[k], stations[k + 1]
            local t    = (B.s - A.s > 1e-9) and math.max(0.0, math.min(1.0, (win.c - A.s) / (B.s - A.s))) or 0.0
            local pa   = faceP(A, c, win.lo)
            local pb   = faceP(B, c, win.lo)
            local inA  = C.horiz(A.bot[other[c]] - A.bot[c])
            local inB  = C.horiz(B.bot[other[c]] - B.bot[c])
            p.placed[#p.placed + 1] = {row = cfg.floors[win.floor], origin = pa + (pb - pa) * t,
                                       inward = C.horiz(inA + (inB - inA) * t), face = faceName[c], wall = win.wall, slot = win.slot, read = win.read, legacy = win.legacy, dae = win.dae, fi = win.floor,
                                       along = C.horiz(pb - pa), width = win.wide or win.view.width, height = win.view.apex - win.lo, flat = win.flat, sink = win.sink, exit = win.exit,
                                       rampTo = win.rampTo, full = win.full, lo = win.foot and win.lo, slant = win.slant}
            if win.foot then p.placed[#p.placed].origin.z = win.foot end
            if win.bay then bay.place(p, stations, c, win, p.placed[#p.placed]) end
        end
    end

    local function segGroups(wc, k)
        local act = {}
        for _, win in ipairs(wc) do
            if win.ia <= k and win.ib >= k + 1 then act[#act + 1] = win end
        end
        local par = {}
        for a = 1, #act do par[a] = a end
        local function root(a)
            while par[a] ~= a do a = par[a] end
            return a
        end
        local function touch(w1, w2, i) return w1.lo <= w2.hi[i] + 1e-9 and w2.lo <= w1.hi[i] + 1e-9 end
        for a = 1, #act do
            for b = a + 1, #act do
                if touch(act[a], act[b], k) or touch(act[a], act[b], k + 1) then par[root(a)] = root(b) end
            end
        end
        local byRoot, groups = {}, {}
        for a, win in ipairs(act) do
            local r = root(a)
            local g = byRoot[r]
            if not g then
                g         = {members = {}, through = win.through, lo = {}, hi = {}, run = {}}
                byRoot[r] = g
                groups[#groups + 1] = g
            end
            if win.cap then g.cap = math.min(g.cap or math.huge, win.cap) end
            if win.depth then g.depth = math.min(g.depth or math.huge, win.depth) end
            g.tex  = g.tex or win.tex
            g.open = g.open or win.open
            g.void = g.void or win.void
            if win.into then g.into = win.into end
            g.members[#g.members + 1] = win
            for _, i in ipairs({k, k + 1}) do
                g.lo[i] = math.min(g.lo[i] or math.huge, win.lo)
                if not g.hi[i] or win.hi[i] > g.hi[i] then
                    g.hi[i], g.run[i] = win.hi[i], win.run[i]
                end
            end
        end
        table.sort(groups, function(x, y) return x.lo[k] < y.lo[k] end)
        return groups
    end

    for c, t in pairs(taken) do
        t.seg = {}
        for k = 1, np - 1 do t.seg[k] = segGroups(t.wins, k) end
        t.bp = {}
        for i = 1, np do
            local st = stations[i]
            local zs = {st.bot[c].z, st.top[c].z}
            for _, k in ipairs({i - 1, i}) do
                for _, g in ipairs(t.seg[k] or {}) do
                    if g.lo[i] then
                        zs[#zs + 1] = g.lo[i]
                        zs[#zs + 1] = g.hi[i]
                    end
                end
            end
            table.sort(zs)
            local out = {}
            for _, z in ipairs(zs) do
                if #out == 0 or z - out[#out] > 1e-7 then out[#out + 1] = z end
            end
            t.bp[i] = out
        end
        t.seg[0], t.seg[np] = {}, {}
        t.segs = {}
        for k = 1, np - 1 do
            t.segs[k] = needs(c) or #t.seg[k - 1] > 0 or #t.seg[k] > 0 or #t.seg[k + 1] > 0
        end
    end

    local up = vec3(0, 0, 1)

    local function within(list, z0, z1)
        local out = {}
        for _, z in ipairs(list) do
            if z >= z0 - 1e-7 and z <= z1 + 1e-7 then out[#out + 1] = z end
        end
        return out
    end
    local function base(i) return math.min(stations[i].bot[1].z, stations[i].bot[nc].z) end
    local function across(st, c) return C.horiz(st.bot[other[c]] - st.bot[c]) end
    local outerS = foot.outer(p, stations, ctx)
    local function item(i, c, z, q, da, db)
        local st = stations[i]
        local ua = (outerS and c == 1) and (outerS[i] + (da or 0.0)) or nil
        return {p = q or faceP(st, c, z), k = "f", a = st.s + (da or 0.0), ua = ua, b = depthFromTop(st, c, z) + (db or 0.0), r = z - base(i)}
    end
    local function innerPoint(i, c, z, g)
        local st = stations[i]
        if g.into then return mapPt(p.frames[i], (c == 1) and g.into.x0 or g.into.x1, z) end
        if g.through then return faceP(st, other[c], z) end
        return faceP(st, c, z) + across(st, c) * math.min(g.depth or p.depth[faceName[c]], g.cap or math.huge)
    end
    local function tri(c, want, tex)
        return function(a, b, d) put(p, ctx, faceName[c], {a, b, d}, want, tex) end
    end
    local function complement(groups, i, st, c)
        local out, z = {}, st.bot[c].z
        for _, g in ipairs(groups) do
            out[#out + 1] = {z, g.lo[i]}
            z             = g.hi[i]
        end
        out[#out + 1] = {z, st.top[c].z}
        return out
    end

    for c, t in pairs(taken) do
        local outward = function(st) return st.side * ((c == 1) and -1 or 1) end
        for k = 1, np - 1 do
            local A, B = stations[k], stations[k + 1]
            if t.segs[k] and A.bot[c] and B.bot[c] then
                local groups = t.seg[k]
                local sa, sb = complement(groups, k, A, c), complement(groups, k + 1, B, c)
                for n = 1, #sa do
                    local ca, cb = {}, {}
                    for _, z in ipairs(within(t.bp[k], sa[n][1], sa[n][2])) do ca[#ca + 1] = item(k, c, z) end
                    for _, z in ipairs(within(t.bp[k + 1], sb[n][1], sb[n][2])) do cb[#cb + 1] = item(k + 1, c, z) end
                    if #ca > 0 and #cb > 0 then zipper(ca, cb, tri(c, outward(A))) end
                end
                for _, g in ipairs(groups) do
                    if (not g.through or c == 1) and not g.void then
                        local function wallQuad(zA, zB, aA, aB, want)
                            local ia, ib = innerPoint(k, c, zA, g), innerPoint(k + 1, c, zB, g)
                            local pa, pb = faceP(A, c, zA), faceP(B, c, zB)
                            local da, db = (ia - pa):length(), (ib - pb):length()
                            local qa, qb = item(k, c, zA, pa, aA - A.s), item(k + 1, c, zB, pb, aB - B.s)
                            local ra, rb = item(k, c, zA, ia, aA - A.s, da), item(k + 1, c, zB, ib, aB - B.s, db)
                            put(p, ctx, faceName[c], {qa, qb, rb, ra}, want, g.tex)
                        end
                        wallQuad(g.lo[k], g.lo[k + 1], A.s, B.s, up)
                        wallQuad(g.hi[k], g.hi[k + 1], A.s + g.run[k], A.s + g.run[k + 1], up * -1.0)
                        if not g.through and not g.into and not g.open then
                            local ca, cb = {}, {}
                            for _, z in ipairs(within(t.bp[k], g.lo[k], g.hi[k])) do ca[#ca + 1] = item(k, c, z, innerPoint(k, c, z, g)) end
                            for _, z in ipairs(within(t.bp[k + 1], g.lo[k + 1], g.hi[k + 1])) do cb[#cb + 1] = item(k + 1, c, z, innerPoint(k + 1, c, z, g)) end
                            if #ca > 0 and #cb > 0 then zipper(ca, cb, tri(c, outward(A), g.tex)) end
                        end
                    end
                end
            end
        end

        for i = 2, np - 1 do
            local L, R = t.seg[i - 1], t.seg[i]
            if #L > 0 or #R > 0 then
                local zs = {}
                for _, set in ipairs({L, R}) do
                    for _, g in ipairs(set) do
                        zs[#zs + 1] = g.lo[i]
                        zs[#zs + 1] = g.hi[i]
                    end
                end
                table.sort(zs)
                local function inside(set, z)
                    for _, g in ipairs(set) do
                        if z > g.lo[i] and z < g.hi[i] then return g end
                    end
                    return nil
                end
                local pieces = {}
                for n = 1, #zs - 1 do
                    local za, zb = zs[n], zs[n + 1]
                    if zb - za > 1e-7 then
                        local m      = (za + zb) / 2.0
                        local gl, gr = inside(L, m), inside(R, m)
                        if (gl ~= nil) ~= (gr ~= nil) then
                            local g, sd = gl or gr, gr and 1 or -1
                            local last  = pieces[#pieces]
                            if last and last.g == g and last.side == sd and math.abs(last.z1 - za) < 1e-7 then
                                last.z1 = zb
                            else
                                pieces[#pieces + 1] = {z0 = za, z1 = zb, g = g, side = sd}
                            end
                        end
                    end
                end
                local st  = stations[i]
                local fwd = C.horiz(stations[i + 1].bot[c] - stations[i - 1].bot[c])
                for _, pc in ipairs(pieces) do
                    if (not pc.g.through or c == 1) and not pc.g.void then
                        local ca, cb = {}, {}
                        for _, z in ipairs(within(t.bp[i], pc.z0, pc.z1)) do ca[#ca + 1] = item(i, c, z) end
                        local src = pc.g.through and taken[other[c]].bp[i] or t.bp[i]
                        for _, z in ipairs(within(src, pc.z0, pc.z1)) do
                            local ip = innerPoint(i, c, z, pc.g)
                            cb[#cb + 1] = item(i, c, z, ip, (ip - faceP(st, c, z)):length())
                        end
                        if #ca > 0 and #cb > 0 then zipper(ca, cb, tri(c, fwd * pc.side, pc.g.tex)) end
                    end
                end
            end
        end
    end

    local out = {}
    for c, t in pairs(taken) do out[c] = t.segs end
    return out
end

-- =============================================================================
-- TRIANGULATION
-- =============================================================================

local function area2(a, b, c) return (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x) end

local function same(a, b) return math.abs(a.x - b.x) < 1e-9 and math.abs(a.z - b.z) < 1e-9 end

local function bridge(P, poly, hole)
    local m, mx, mz = 1, -math.huge, math.huge
    for k, idx in ipairs(hole) do
        local q = P[idx]
        if q.x > mx + 1e-12 or (math.abs(q.x - mx) <= 1e-12 and q.z < mz) then m, mx, mz = k, q.x, q.z end
    end
    local Mp        = P[hole[m]]
    local bestX, vk = math.huge, nil
    for k = 1, #poly do
        local a, b = P[poly[k]], P[poly[k % #poly + 1]]
        if (a.z - Mp.z) * (b.z - Mp.z) <= 0 and math.abs(a.z - b.z) > 1e-12 then
            local t = (Mp.z - a.z) / (b.z - a.z)
            local x = a.x + (b.x - a.x) * t
            if x >= Mp.x - 1e-12 and x < bestX - 1e-12 then
                bestX = x
                if math.abs(a.z - Mp.z) < 1e-9 then
                    vk = k
                elseif math.abs(b.z - Mp.z) < 1e-9 then
                    vk = k % #poly + 1
                else
                    vk = (a.x >= b.x) and k or (k % #poly + 1)
                end
            end
        end
    end
    if not vk then return nil end
    local I                    = {x = bestX, z = Mp.z}
    local V                    = P[poly[vk]]
    local bestCos, bestD, pick = -math.huge, math.huge, vk
    for k = 1, #poly do
        local R = P[poly[k]]
        if k ~= vk and not same(R, V) and not (math.abs(I.x - V.x) < 1e-12 and math.abs(I.z - V.z) < 1e-12) then
            local pv, nx = P[poly[(k - 2) % #poly + 1]], P[poly[k % #poly + 1]]
            if area2(pv, R, nx) < 0 then
                local t1, t2, t3 = area2(Mp, I, R), area2(I, V, R), area2(V, Mp, R)
                local inTri      = (t1 >= 0 and t2 >= 0 and t3 >= 0) or (t1 <= 0 and t2 <= 0 and t3 <= 0)
                if inTri then
                    local dx, dz = R.x - Mp.x, R.z - Mp.z
                    local d      = math.sqrt(dx * dx + dz * dz)
                    local cs     = (d > 1e-12) and dx / d or 1.0
                    if cs > bestCos + 1e-12 or (math.abs(cs - bestCos) <= 1e-12 and d < bestD) then
                        bestCos, bestD, pick = cs, d, k
                    end
                end
            end
        end
    end
    vk       = pick
    local V2 = P[poly[vk]]
    for k = 1, #poly do
        if same(P[poly[k]], V2) then
            local pv, nx = P[poly[(k - 2) % #poly + 1]], P[poly[k % #poly + 1]]
            local s1, s2 = area2(pv, V2, Mp), area2(V2, nx, Mp)
            local inside
            if area2(pv, V2, nx) >= 0 then inside = s1 >= 0 and s2 >= 0 else inside = s1 >= 0 or s2 >= 0 end
            if inside then
                vk = k
                break
            end
        end
    end
    local out = {}
    for k = 1, vk do out[#out + 1] = poly[k] end
    for j = 0, #hole do out[#out + 1] = hole[(m - 1 + j) % #hole + 1] end
    out[#out + 1] = poly[vk]
    for k = vk + 1, #poly do out[#out + 1] = poly[k] end
    return out
end

local function earclip(P, poly, emitTri)
    local idx = {}
    for k, v in ipairs(poly) do idx[k] = v end
    local guard = 0
    while #idx > 3 and guard < 20000 do
        guard     = guard + 1
        local n   = #idx
        local cut = false
        for k = 1, n do
            local a, b, c = idx[(k - 2) % n + 1], idx[k], idx[k % n + 1]
            local A, B, C = P[a], P[b], P[c]
            if area2(A, B, C) > 1e-12 then
                local clean = true
                for _, o in ipairs(idx) do
                    local O = P[o]
                    if o ~= a and o ~= b and o ~= c and not same(O, A) and not same(O, B) and not same(O, C)
                       and area2(A, B, O) >= -1e-12 and area2(B, C, O) >= -1e-12 and area2(C, A, O) >= -1e-12 then
                        clean = false
                        break
                    end
                end
                if clean then
                    emitTri(a, b, c)
                    table.remove(idx, k)
                    cut = true
                    break
                end
            end
        end
        if not cut then return false end
    end
    if #idx == 3 then emitTri(idx[1], idx[2], idx[3]) end
    return true
end

local function triangulate(P, outer, holes, emitTri)
    table.sort(holes, function(x, y)
        local mx, my = -math.huge, -math.huge
        for _, i in ipairs(x) do mx = math.max(mx, P[i].x) end
        for _, i in ipairs(y) do my = math.max(my, P[i].x) end
        return mx > my
    end)
    local poly = outer
    for _, h in ipairs(holes) do
        local rev = {}
        for k = #h, 1, -1 do rev[#rev + 1] = h[k] end
        poly = bridge(P, poly, rev)
        if not poly then return false end
    end
    return earclip(P, poly, emitTri)
end

-- =============================================================================
-- ENDS
-- =============================================================================

local function uvAcross(st, nc, X)
    local uvTab = {}
    for ci = 1, nc do uvTab[#uvTab + 1] = {X(st.top[ci]), st.cols[ci].uvx} end
    table.sort(uvTab, function(a, b) return a[1] < b[1] end)
    return function(x)
        if x <= uvTab[1][1] then return uvTab[1][2] end
        for k = 1, #uvTab - 1 do
            local a, b = uvTab[k], uvTab[k + 1]
            if x <= b[1] then
                local t = (b[1] - a[1] > 1e-9) and ((x - a[1]) / (b[1] - a[1])) or 0.0
                return a[2] + (b[2] - a[2]) * t
            end
        end
        return uvTab[#uvTab][2]
    end
end

local function capAcross(st, nc, X, axis, want)
    local uvx    = uvAcross(st, nc, X)
    local lo, hi = math.huge, -math.huge
    for ci = 1, nc do
        local x = X(st.top[ci])
        lo, hi  = math.min(lo, x), math.max(hi, x)
    end
    local left   = axis:dot(vec3(-want.y, want.x, 0.0)) >= 0.0
    local u0, u1 = uvx(left and lo or hi), uvx(left and hi or lo)
    local s      = (u1 >= u0) and 1.0 or -1.0
    return function(x) return s * (uvx(x) - u0) end, s
end

local function ringOf(t)
    local R = {}
    for _, x in ipairs(t.xs) do R[#R + 1] = {x = x, z = t.zlo} end
    for k = #t.xs, 1, -1 do R[#R + 1] = {x = t.xs[k], z = hiAt(t.win, t.xs[k])} end
    local per = {0.0}
    for k = 1, #R do
        local a, b = R[k], R[k % #R + 1]
        per[k + 1] = per[k] + math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
    end
    return R, per
end

local function tube(p, ctx, t, key)
    local F = p.frames
    local G = {frameAtS(F, t.sa)}
    for _, fr in ipairs(F) do
        if fr.s > t.sa + 1e-6 and fr.s < t.sb - 1e-6 then G[#G + 1] = fr end
    end
    G[#G + 1]    = frameAtS(F, t.sb)
    local R, per = ringOf(t)
    local n, nx  = #R, #t.xs
    local up     = vec3(0, 0, 1)
    local function at(fr, x, z, b) return {p = mapPt(fr, x, fr.O.z + z), k = "f", a = fr.s, b = b, r = z} end
    local walls = {[nx] = {side = "left", x = t.x1, top = t.top1, b0 = per[nx], dir = 1.0, want = -1.0},
                    [n] = {side = "right", x = t.x0, top = t.top0, b0 = per[n] + (t.top0 - t.zlo), dir = -1.0, want = 1.0}}
    local function active(wl, A, B)
        local out = {}
        if not (A.i and B.i) then return out end
        for _, win in ipairs(t.holes[wl.side]) do
            if win.ia <= A.i and win.ib >= B.i then out[#out + 1] = win end
        end
        table.sort(out, function(x, y) return x.lo < y.lo end)
        return out
    end
    local function bpAt(wl, fr)
        local zs = {fr.O.z + t.zlo, fr.O.z + wl.top}
        if fr.i then
            for _, win in ipairs(t.holes[wl.side]) do
                if win.ia <= fr.i and win.ib >= fr.i then
                    zs[#zs + 1] = win.lo
                    zs[#zs + 1] = win.hi[fr.i]
                end
            end
        end
        table.sort(zs)
        local out = {}
        for _, z in ipairs(zs) do
            if #out == 0 or z - out[#out] > 1e-7 then out[#out + 1] = z end
        end
        return out
    end
    local inW, inT, inF = t.fl.inWall, t.fl.inTop, t.fl.inFloor
    local function wallItem(wl, fr, z)
        local zr = z - fr.O.z
        return {p = mapPt(fr, wl.x, z), k = "f", a = fr.s, b = inW and (t.zlo - zr) or (wl.b0 + wl.dir * (zr - t.zlo)), r = zr}
    end
    for j = 1, #G - 1 do
        local A, B = G[j], G[j + 1]
        for k = 1, n do
            local wl = walls[k]
            if wl then
                local holes = active(wl, A, B)
                local function spans(fr)
                    local out, z = {}, fr.O.z + t.zlo
                    for _, win in ipairs(holes) do
                        out[#out + 1] = {z, win.lo}
                        z             = win.hi[fr.i]
                    end
                    out[#out + 1] = {z, fr.O.z + wl.top}
                    return out
                end
                local sa, sb = spans(A), spans(B)
                local pa, pb = bpAt(wl, A), bpAt(wl, B)
                local want   = A.u * wl.want
                for m = 1, #sa do
                    local ca, cb = {}, {}
                    for _, z in ipairs(pa) do
                        if z >= sa[m][1] - 1e-7 and z <= sa[m][2] + 1e-7 then ca[#ca + 1] = wallItem(wl, A, z) end
                    end
                    for _, z in ipairs(pb) do
                        if z >= sb[m][1] - 1e-7 and z <= sb[m][2] + 1e-7 then cb[#cb + 1] = wallItem(wl, B, z) end
                    end
                    if #ca > 0 and #cb > 0 then
                        zipper(ca, cb, function(a, b, d) put(p, ctx, key, {a, b, d}, want, inW) end)
                    end
                end
            else
                local a, b   = R[k], R[k % n + 1]
                local dx, dz = b.x - a.x, b.z - a.z
                local len    = math.sqrt(dx * dx + dz * dz)
                local tex    = (k < nx) and inF or inT
                if len > 1e-9 and not (inT and k < nx and not inF) then
                    local want   = A.u * (-dz / len) + up * (dx / len)
                    local mid    = (t.x0 + t.x1) / 2.0
                    local ba, bb = inT and (a.x - mid) or per[k], inT and (b.x - mid) or per[k + 1]
                    put(p, ctx, key, {at(A, a.x, a.z, ba), at(A, b.x, b.z, bb), at(B, b.x, b.z, bb), at(B, a.x, a.z, ba)}, want, tex)
                end
            end
        end
    end
    if t.through then return end
    local back, prev = G[#G], G[#G - 1]
    if t.key == "end" then back, prev = G[1], G[2] end
    local want = C.horiz(back.O - prev.O) * -1.0
    local idx  = {}
    for k = 1, n do idx[k] = k end
    earclip(R, idx, function(a, b, c)
        local q = {}
        for m, v in ipairs({a, b, c}) do q[m] = {p = mapPt(back, R[v].x, back.O.z + R[v].z), k = "f", a = R[v].x, b = R[v].z, r = R[v].z} end
        put(p, ctx, key, q, want)
    end)
end

local function portal(p, ctx, st, fr, t, key, want)
    local pc  = p.cfg.portal
    local nc  = ctx.nc
    local O   = fr.O
    local out = C.horiz(want):normalized()
    local function X(v) return (v - O):dot(fr.u) end
    local x0, x1    = math.min(X(st.bot[1]), X(st.bot[nc])), math.max(X(st.bot[1]), X(st.bot[nc]))
    local base, top = math.huge, -math.huge
    for ci = 1, nc do
        if st.bot[ci] then base = math.min(base, st.bot[ci].z) end
        top = math.max(top, st.top[ci].z)
    end
    local g, d       = pc.grow, pc.deep
    local X0, X1, Z1 = x0 - g, x1 + g, top + g
    local function V(x, z, k) return mapPt(fr, x, z) + out * k end
    local function item(x, z, k, a, b) return {p = V(x, z, k), k = "f", a = a, b = b} end
    local function face(pts)
        local P, ring = {}, {}
        for _, q in ipairs(pts) do
            P[#P + 1]       = {x = q[1], z = q[2]}
            ring[#ring + 1] = #P
        end
        return P, ring
    end
    local R        = ringOf(t)
    local P, outer = face({{X0, base}, {X1, base}, {X1, Z1}, {X0, Z1}})
    local hole     = {}
    for _, q in ipairs(R) do
        P[#P + 1]       = {x = q.x, z = O.z + q.z}
        hole[#hole + 1] = #P
    end
    triangulate(P, outer, {hole}, function(a, b, c)
        local q = {}
        for m, v in ipairs({a, b, c}) do q[m] = item(P[v].x, P[v].z, d, P[v].x, P[v].z - base) end
        put(p, ctx, key, q, out, pc.tex)
    end)
    local B, ring = face({{X0, base}, {x0, base}, {x0, top}, {x1, top}, {x1, base}, {X1, base}, {X1, Z1}, {X0, Z1}})
    triangulate(B, ring, {}, function(a, b, c)
        local q = {}
        for m, v in ipairs({a, b, c}) do q[m] = item(B[v].x, B[v].z, 0.0, B[v].x, B[v].z - base) end
        put(p, ctx, key, q, out * -1.0, pc.tex)
    end)
    local side = fr.u
    put(p, ctx, key, {item(X0, base, 0.0, 0.0, 0.0), item(X0, base, d, d, 0.0), item(X0, Z1, d, d, Z1 - base), item(X0, Z1, 0.0, 0.0, Z1 - base)}, side * -1.0, pc.tex)
    put(p, ctx, key, {item(X1, base, 0.0, 0.0, 0.0), item(X1, base, d, d, 0.0), item(X1, Z1, d, d, Z1 - base), item(X1, Z1, 0.0, 0.0, Z1 - base)}, side, pc.tex)
    put(p, ctx, key, {item(X0, Z1, 0.0, X0, 0.0), item(X1, Z1, 0.0, X1, 0.0), item(X1, Z1, d, X1, d), item(X0, Z1, d, X0, d)}, vec3(0, 0, 1), pc.tex)
    local nx = #t.xs
    for k = nx, #R do
        local a, b   = R[k], R[k % #R + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local len    = math.sqrt(dx * dx + dz * dz)
        if len > 1e-9 then
            local inward = fr.u * (-dz / len) + vec3(0, 0, 1) * (dx / len)
            put(p, ctx, key, {item(a.x, O.z + a.z, 0.0, a.x + a.z, 0.0), item(b.x, O.z + b.z, 0.0, b.x + b.z, 0.0), item(b.x, O.z + b.z, d, b.x + b.z, d),
                              item(a.x, O.z + a.z, d, a.x + a.z, d)}, inward, pc.tex)
        end
    end
end

local function plainEnd(p, stations, ctx, idx, sign)
    local key  = (idx == 1) and "start" or "end"
    local mine = {}
    for _, t in ipairs(p.tun or {}) do
        if t.key == key or t.through then mine[#mine + 1] = t end
    end
    if #mine == 0 then return false end
    local nc, st  = ctx.nc, stations[idx]
    local fr      = p.frames[idx]
    local O       = fr.O
    local want    = ctx.tangents[idx] * sign
    local roadTop = O.z + st.height
    local function X(v) return (v - O):dot(fr.u) end
    local uvx = capAcross(st, nc, X, fr.u, want)
    local P   = {}
    local function add(x, z, v3)
        P[#P + 1] = {x = x, z = z, v = v3 or mapPt(fr, x, z)}
        return #P
    end
    local outer = {}
    for ci = 1, nc do
        if st.bot[ci] then outer[#outer + 1] = add(X(st.bot[ci]), st.bot[ci].z, st.bot[ci]) end
    end
    for ci = nc, 1, -1 do outer[#outer + 1] = add(X(st.top[ci]), st.top[ci].z, st.top[ci]) end
    local holes = {}
    for _, t in ipairs(mine) do
        local ring = {}
        for _, q in ipairs((ringOf(t))) do ring[#ring + 1] = add(q.x, O.z + q.z) end
        holes[#holes + 1] = ring
    end
    local base = math.min(st.bot[1].z, st.bot[nc].z)
    local function citem(q) return {p = q.v, k = "c", a = uvx(q.x), b = q.z - roadTop, r = q.z - base} end
    local okTri = triangulate(P, outer, holes, function(a, b, c)
        put(p, ctx, key, {citem(P[a]), citem(P[b]), citem(P[c])}, want)
    end)
    if not okTri then return false end
    for _, t in ipairs(mine) do
        if t.key == key then tube(p, ctx, t, key) end
        if p.cfg.portal and t.through and not (p.cfg.portalOff and p.cfg.portalOff[key]) then portal(p, ctx, st, fr, t, key, want) end
    end
    return true
end

local function endFace(p, stations, ctx, idx, sign)
    if not p then return false end
    if p.cfg.plain then return plainEnd(p, stations, ctx, idx, sign) end
    local key   = (idx == 1) and "start" or "end"
    local needs = p.useOverrides and (p.cfg.walls[key] ~= nil or (p.regions and p.regions[key] ~= nil))
    local mine  = {}
    for _, e in ipairs(parkEnds(p, stations, ctx)) do
        if e.face == key or e.through then mine[#mine + 1] = e end
    end
    if #mine > 0 then needs = true end
    if not (p.cfg.faces[key] or needs) then return false end
    local nc, st = ctx.nc, stations[idx]
    if not (st.bot[1] and st.bot[nc]) then return false end
    local cfg = p.cfg
    local D   = (idx == 1) and p.needS or p.needE
    local D0  = (idx == 1) and p.dS or p.dE

    local O       = st.bot[1]
    local sideU   = C.horiz(st.bot[nc] - st.bot[1])
    local want    = ctx.tangents[idx] * sign
    local inward  = C.horiz(want) * -1.0
    local roadTop = O.z + st.height
    local function X(v) return (v - O):dot(sideU) end
    local xMax = X(st.bot[nc])

    local uvx, us = capAcross(st, nc, X, sideU, want)
    local tops    = {}
    for ci = 1, nc do tops[#tops + 1] = {X(st.top[ci]), st.top[ci].z} end
    table.sort(tops, function(a, b) return a[1] < b[1] end)
    local function topZ(x)
        if x <= tops[1][1] then return tops[1][2] end
        for k = 1, #tops - 1 do
            local a, b = tops[k], tops[k + 1]
            if x <= b[1] then
                local t = (b[1] - a[1] > 1e-9) and ((x - a[1]) / (b[1] - a[1])) or 0.0
                return a[2] + (b[2] - a[2]) * t
            end
        end
        return tops[#tops][2]
    end

    local accepted = {}
    local rows     = {}
    for fi, fl in ipairs((cfg.faces[key] and D > 1e-6) and cfg.floors or {}) do
        if (not fl.face or fl.face == key) and (fl.at or not cfg.off[key]) and not fl.park and not fl.skin then rows[#rows + 1] = {fi = fi, fl = fl} end
    end
    table.sort(rows, function(x, y)
        if (x.fl.at ~= nil) ~= (y.fl.at ~= nil) then return x.fl.at ~= nil end
        return x.fi < y.fi
    end)
    local function try(a, b, fl, fi, mv, own)
        local win = newWin(a, b, O.z + fl.sill + liftOf(fl, mv), fl, fi, own)
        local xs  = samples(win)
        local ok  = win.a >= clearance and win.b <= xMax - clearance and win.lo >= O.z + baseGap
        local why = "no room"
        for _, c in ipairs((not fl.pass) and cfg.skip and cfg.skip[key] or {}) do
            if win.b > c[1] and win.a < c[2] then ok, win.skipped = false, true end
        end
        for _, c in ipairs((not fl.pass and not fl.span) and cutsOf(cfg, key) or {}) do
            if win.b > c[1] and win.a < c[2] then ok, win.skipped = false, true end
        end
        local over = 0.0
        for _, x in ipairs(xs) do over = math.max(over, hiAt(win, x) - (topZ(x) - clearance)) end
        if over > 0.0 and win.lo - over >= O.z + baseGap then
            win.lo, win.view.apex, win.view.floor = win.lo - over, win.view.apex - over, win.view.floor - over
        end
        local top = -math.huge
        for _, x in ipairs(xs) do
            local hz = hiAt(win, x)
            top      = math.max(top, hz)
            if hz > topZ(x) - clearance then ok = false end
        end
        if ok and fl.glass then
            local pts = {}
            for _, x in ipairs(xs) do pts[#pts + 1] = O + sideU * x end
            lift(win, pts)
            if top - win.lo < 0.3 then ok, why = false, "below the ground" end
        end
        for _, x in ipairs(xs) do
            if ok and buried(O + sideU * x, win.lo, fl.at ~= nil or fl.glass ~= nil) then ok, why = false, "below the ground" end
        end
        local near = {}
        for _, e in ipairs(mine) do
            if ok and win.a < e.x1 + doorGap and e.x0 < win.b + doorGap and win.lo < e.z1 and e.z0 < top then ok, why = false, "overlaps another opening" end
        end
        for _, o in ipairs(accepted) do
            local g = (o.win.single and not win.single) and doorGap or 0.0
            if ok and win.a < o.win.b + g and o.win.a < win.b + g and win.lo < o.top and o.win.lo < top then
                if win.own or o.win.own then
                    near[#near + 1] = o
                else
                    ok, why = false, "overlaps another opening"
                end
            end
        end
        if ok and #near > 0 then
            win.touch = true
            for _, o in ipairs(near) do o.win.touch = true end
        end
        return ok and {win = win, xs = xs, top = top} or nil, (not ok and not win.skipped) and why or nil
    end
    local slots, ghosts = {}, {}
    p.slots             = p.slots or {}
    p.slots[key]        = slots
    for _, rw in ipairs(rows) do
        local fi, fl = rw.fi, rw.fl
        local u0, u1 = rowRange(fl, 0.0, xMax, cfg.margin)
        for _, ab in ipairs(rowSpans(fl, u0, u1)) do
            local slot   = slotKey(slots, fi, key)
            local read   = slot
            local legacy = slot
            if not fl.at then read, slot = findKey({fl.moves or {}}, key, u0 + (ab[1] + ab[2]) / 2.0, slot, math.min(0.5, 0.45 * (fl.width + fl.gap))) end
            local mv   = fitted(cfg, fl, fl.moves and fl.moves[read], key)
            local flat = Modules.flat((mv and mv.dae) or fl.dae) or nil
            if mv and mv.off and mv.stay then
                local g                = newWin(u0 + ab[1] + (mv.s or 0.0), u0 + ab[2] + (mv.s or 0.0), O.z + fl.sill + liftOf(fl, mv), fl, fi, mv)
                g.slot, g.read, g.gone = slot, read, true
                g.legacy               = legacy
                ghosts[#ghosts + 1]    = {win = g}
            elseif not (mv and mv.off) then
                local a, b     = u0 + ab[1], u0 + ab[2]
                local hit, why = nil, nil
                if mv and (mv.s or mv.z) then hit = try(a + (mv.s or 0.0), b + (mv.s or 0.0), fl, fi, mv, mv) end
                if not hit then hit, why = try(a, b, fl, fi, nil, mv) end
                if why then miss(p, fi, why) end
                if hit then
                    hit.win.slot, hit.win.read = slot, read
                    hit.win.legacy             = legacy
                    hit.win.dae, hit.win.flat  = mv and mv.dae, flat
                    accepted[#accepted + 1]    = hit
                end
                for _, acc in ipairs(accepted) do
                    if acc.win.touch and acc.win.slot then
                        p.touch               = p.touch or {}
                        p.touch[acc.win.slot] = true
                    end
                end
            end
        end
    end
    local cutting = {}
    for _, acc in ipairs(accepted) do
        if acc.win.flat then
            hit(p, acc.win.floor)
            ghosts[#ghosts + 1] = acc
        else
            cutting[#cutting + 1] = acc
        end
    end
    accepted = cutting
    p.placed = p.placed or {}
    for _, g in ipairs(ghosts) do
        local xc = (g.win.a + g.win.b) / 2.0
        p.placed[#p.placed + 1] = {row = cfg.floors[g.win.floor], origin = vec3(O.x + sideU.x * xc, O.y + sideU.y * xc, g.win.lo),
                                   inward = inward, face = key, slot = g.win.slot, read = g.win.read, legacy = g.win.legacy, fi = g.win.floor, along = sideU,
                                   width = g.win.view.width, height = g.win.view.apex - g.win.lo, gone = true}
        if g.win.flat then
            local e               = p.placed[#p.placed]
            e.dae, e.flat, e.gone = g.win.dae, true, nil
        end
    end
    if #accepted == 0 and not needs then return false end

    local xs0, xs1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
    for _, a in ipairs(accepted) do
        xs0, xs1 = math.min(xs0, a.win.a), math.max(xs1, a.win.b)
        z0, z1   = math.min(z0, a.win.lo), math.max(z1, a.top)
    end
    local P0    = (st.bot[1] + st.bot[nc]) * 0.5
    local xc    = X(P0)
    local step  = (idx == 1) and 1 or -1
    local prevT = 0.0
    local i     = idx + step
    while #accepted > 0 and stations[i] do
        local si = stations[i]
        local ok = si.bot[1] and si.bot[nc] and si.top[1] and si.top[nc]
        local t  = 0.0
        if ok then
            local ci = (si.bot[1] + si.bot[nc]) * 0.5
            local e  = (ci - P0):dot(sideU)
            local hw = (si.bot[nc] - si.bot[1]):length() / 2.0
            t        = (ci - P0):dot(inward)
            ok       = t > prevT - 1e-9
                       and (xs0 - xc) - e >= -hw + clearance and (xs1 - xc) - e <= hw - clearance
                       and z0 >= math.max(si.bot[1].z, si.bot[nc].z) + baseGap
                       and z1 <= math.min(si.top[1].z, si.top[nc].z) - clearance
        end
        if not ok then
            D = math.min(D, prevT)
            break
        end
        if t >= D then break end
        prevT = t
        i     = i + step
    end
    if #accepted > 0 and D <= 0.01 then
        for _, a in ipairs(accepted) do miss(p, a.win.floor, "the wall bends here") end
        if not needs then return false end
        accepted = {}
    end
    local s0 = st.s
    local function nearSide(win, d)
        for _, o in ipairs(p.sideWins or {}) do
            local top, oTop = win.lo, o.lo
            for k = o.ia, o.ib do oTop = math.max(oTop, o.hi[k]) end
            for _, x in ipairs(samples(win)) do top = math.max(top, hiAt(win, x)) end
            local by = o.b > s0 - d - clearance
            if idx == 1 then by = o.a < s0 + d + clearance end
            if by and o.lo < top and win.lo < oTop then
                local od = o.void and xMax or (o.depth or p.depth[o.face or "right"] or 0.0) + clearance
                local rR = (o.through or o.face ~= "left") and win.a < od
                local rL = (o.through or o.face ~= "right") and win.b > xMax - od
                if rR or rL then return true end
            end
        end
        return false
    end
    local fits = {}
    for _, a in ipairs(accepted) do
        local win, fl = a.win, cfg.floors[a.win.floor]
        local m       = Modules.model(win.dae or fl.dae or "")
        local need, d = 0.0, D
        if fl.at then
            if m and modAt(cfg, "doors", key) then need = (win.sink or 0.0) + math.max(m.hi.y, 0.0) end
        elseif m and modAt(cfg, "windows", key) then
            local own = win.depth or fl.depth
            need      = (win.sink or p.sink[key]) + p.back
            d         = (win.sink or own) and math.max(own or 0.0, need) or p.depth[key]
        end
        d = math.min(d, D)
        if need > D + 1e-6 then
            miss(p, win.floor, "no room")
        elseif d > D0 + 1e-6 and nearSide(win, d) then
            miss(p, win.floor, "overlaps another opening")
        else
            a.deep, fits[#fits + 1] = d, a
            hit(p, win.floor)
        end
    end
    accepted     = fits
    local hollow = p.cfg.hollow
    p.panes      = p.panes or {}
    if hollow then
        local kept, sEnd = {}, (idx == 1) and stations[1].s or stations[#stations].s
        for _, a in ipairs(accepted) do
            if a.win.view.style == "rect" then
                local fl = cfg.floors[a.win.floor]
                mine[#mine + 1] = {x0 = a.win.a, x1 = a.win.b, z0 = a.win.lo, z1 = a.top, fl = fl, fi = a.win.floor}
                local s0, s1 = sEnd, sEnd + hollow.wall + nicheBack
                if idx ~= 1 then s0, s1 = sEnd - hollow.wall - nicheBack, sEnd end
                p.boxes = p.boxes or {}
                p.boxes[#p.boxes + 1] = {s0 = s0, s1 = s1, x0 = a.win.a, x1 = a.win.b, z0 = a.win.lo, z1 = a.top, face = "right"}
                a.deep = hollow.wall / 2.0
                a.open = true
            else
                kept[#kept + 1] = a
            end
            if a.win.glass and a.win.glass ~= openGlass then
                p.panes[#p.panes + 1] = {O = O, u = sideU, inward = inward, want = want, x0 = a.win.a, x1 = a.win.b, z0 = a.win.lo, z1 = a.top,
                                         d = a.open and a.deep or math.min(paneFront, a.deep / 2.0), mat = a.win.glass, tex = a.win.glassTex, face = key}
            end
        end
        accepted = kept
    else
        for _, a in ipairs(accepted) do
            if a.win.glass and a.win.glass ~= openGlass then
                p.panes[#p.panes + 1] = {O = O, u = sideU, inward = inward, want = want, x0 = a.win.a, x1 = a.win.b, z0 = a.win.lo, z1 = a.top,
                                         d = math.min(paneFront, a.deep / 2.0), mat = a.win.glass, tex = a.win.glassTex, face = key}
            end
        end
    end

    local P = {}
    local function add(x, z, v3)
        P[#P + 1] = {x = x, z = z, v = v3 or vec3(O.x + sideU.x * x, O.y + sideU.y * x, z)}
        return #P
    end
    local outer = {}
    for ci = 1, nc do
        if st.bot[ci] then outer[#outer + 1] = add(X(st.bot[ci]), st.bot[ci].z, st.bot[ci]) end
    end
    for ci = nc, 1, -1 do outer[#outer + 1] = add(X(st.top[ci]), st.top[ci].z, st.top[ci]) end

    p.placed = p.placed or {}
    for _, a in ipairs(accepted) do
        local xc = (a.win.a + a.win.b) / 2.0
        p.placed[#p.placed + 1] = {row = cfg.floors[a.win.floor], origin = vec3(O.x + sideU.x * xc, O.y + sideU.y * xc, a.win.lo),
                                   inward = inward, face = key, slot = a.win.slot, read = a.win.read, legacy = a.win.legacy, dae = a.win.dae, fi = a.win.floor, along = sideU,
                                   width = a.win.view.width, height = a.win.view.apex - a.win.lo, sink = a.win.sink}
    end

    local holes, deep = {}, {}
    for _, a in ipairs(accepted) do
        local ring = {}
        for _, x in ipairs(a.xs) do ring[#ring + 1] = add(x, a.win.lo) end
        for k = #a.xs, 1, -1 do ring[#ring + 1] = add(a.xs[k], hiAt(a.win, a.xs[k])) end
        holes[#holes + 1] = ring
        deep[#holes]      = a.deep
    end
    local mouths = {}
    for _, e in ipairs(mine) do
        mouths[#mouths + 1] = {add(e.x0, e.z0), add(e.x1, e.z0), add(e.x1, e.z1), add(e.x0, e.z1)}
        local xc = (e.x0 + e.x1) / 2.0
        p.placed[#p.placed + 1] = {row = e.fl, origin = vec3(O.x + sideU.x * xc, O.y + sideU.y * xc, e.z0), inward = inward, face = key, slot = key .. "|1",
                                   dae = e.fl.dae, fi = e.fi, along = sideU, width = e.x1 - e.x0, height = e.z1 - e.z0}
    end

    local base = math.min(st.bot[1].z, st.bot[nc].z)
    local function citem(q, v3, da, db)
        return {p = v3 or q.v, k = "c", a = uvx(q.x) + us * (da or 0.0), b = q.z - roadTop - (db or 0.0), r = q.z - base}
    end
    local holeCopies = {}
    for k, h in ipairs(holes) do
        local c = {}
        for j, v in ipairs(h) do c[j] = v end
        holeCopies[k] = c
    end
    for _, h in ipairs(mouths) do holeCopies[#holeCopies + 1] = h end
    local okTri = triangulate(P, outer, holeCopies, function(a, b, c)
        put(p, ctx, key, {citem(P[a]), citem(P[b]), citem(P[c])}, want)
    end)
    if not okTri then return false end

    for r, ring in ipairs(holes) do
        local n  = #ring
        local Dr = deep[r]
        for k = 1, n do
            local a, b   = P[ring[k]], P[ring[k % n + 1]]
            local dx, dz = b.x - a.x, b.z - a.z
            local len    = math.sqrt(dx * dx + dz * dz)
            if len > 1e-9 then
                local nx, nz = -dz / len, dx / len
                local nw     = sideU * nx + vec3(0, 0, nz)
                local ai, bi = a.v + inward * Dr, b.v + inward * Dr
                local flat   = math.abs(dx) >= math.abs(dz)
                local da, db = flat and 0.0 or Dr, flat and Dr or 0.0
                put(p, ctx, key, {citem(a), citem(b), citem(b, bi, da, db), citem(a, ai, da, db)}, nw)
            end
        end
        earclip(P, ring, function(a, b, c)
            put(p, ctx, key, {citem(P[a], P[a].v + inward * Dr), citem(P[b], P[b].v + inward * Dr), citem(P[c], P[c].v + inward * Dr)}, want)
        end)
    end
    return true
end

local function panes(p, stations, ctx)
    local F = framesOf(p, stations, ctx.nc)
    for _, q in ipairs(p.panes or {}) do
        local c, want
        if q.side then
            local a, b = frameAtS(F, q.s0), frameAtS(F, q.s1)
            c          = {mapPt(a, q.x, q.z0), mapPt(b, q.x, q.z0), mapPt(b, q.x, q.z1), mapPt(a, q.x, q.z1)}
            want       = C.horiz(a.u + b.u) * q.out
        else
            local function at(x, z) return q.O + q.u * x + q.inward * q.d + vec3(0, 0, z - q.O.z) end
            c    = {at(q.x0, q.z0), at(q.x1, q.z0), at(q.x1, q.z1), at(q.x0, q.z1)}
            want = q.want
        end
        local w, h = (c[2] - c[1]):length(), q.z1 - q.z0
        local n    = math.max(1, math.floor(w / math.max(h, 0.1) + 0.5))
        local uv   = {{0, 0}, {n, 0}, {n, -1}, {0, -1}}
        if q.tex then
            local a0, a1 = q.side and q.s0 or q.x0, q.side and q.s1 or q.x1
            uv           = {{a0, -q.z0}, {a1, -q.z0}, {a1, -q.z1}, {a0, -q.z1}}
        end
        local key = q.tex or ("@" .. q.mat)
        local function item(k) return {p = c[k], k = "f", a = uv[k][1], b = uv[k][2], r = 0.0} end
        put(p, ctx, q.face, {item(1), item(2), item(3)}, want, key)
        put(p, ctx, q.face, {item(1), item(3), item(4)}, want, key)
        if not Modules.twoSided(q.mat) then
            put(p, ctx, q.face, {item(1), item(3), item(2)}, want * -1.0, key)
            put(p, ctx, q.face, {item(1), item(4), item(3)}, want * -1.0, key)
        elseif p.cfg.hollow and ctx.colFor then
            ctx.withStyle(key, function()
                for _, t in ipairs({{1, 3, 2}, {1, 4, 3}}) do
                    local vs, uvs = {}, {}
                    local back    = want:normalized() * M.glassCol
                    for i, k in ipairs(t) do vs[i], uvs[i] = c[k] - back, uvOf(ctx.uv, item(k)) end
                    ctx.emitFace(ctx.colFor(key), vs, uvs, want * -1.0)
                end
            end)
        end
    end
end

local function rim(p, stations, ctx)
    local h = p.cfg.hollow
    local F = framesOf(p, stations, ctx.nc)
    if not (h and ctx.openTop and F) then return end
    local t   = h.wall
    local top = math.huge
    for _, f in ipairs(F) do top = math.min(top, f.O.z + f.top) end
    local up         = vec3(0, 0, 1)
    local sMin, sMax = F[1].s, F[#F].s
    local function quad(a, b, x0, x1)
        local A, B = frameAtS(F, a), frameAtS(F, b)
        local c    = {mapPt(A, x0, top), mapPt(B, x0, top), mapPt(B, x1, top), mapPt(A, x1, top)}
        local uv   = {{a, x0}, {b, x0}, {b, x1}, {a, x1}}
        local function item(k) return {p = c[k], k = "f", a = uv[k][1], b = uv[k][2], r = 0.0} end
        put(p, ctx, "right", {item(1), item(2), item(3)}, up)
        put(p, ctx, "right", {item(1), item(3), item(4)}, up)
    end
    local W = p.width or F[1].w
    for k = 1, #F - 1 do
        local a, b = F[k].s, F[k + 1].s
        if ctx.seam then
            quad(a, b, 0.0, W)
        else
            quad(a, b, 0.0, t)
            quad(a, b, W - t, W)
            if a < sMin + t then quad(a, math.min(b, sMin + t), t, W - t) end
            if b > sMax - t then quad(math.max(a, sMax - t), b, t, W - t) end
        end
    end
end

local function voids(p, stations, ctx)
    if not p or p.cfg.plain then return end
    panes(p, stations, ctx)
    rim(p, stations, ctx)
    local list = {}
    for _, b in ipairs(p.boxes or {}) do list[#list + 1] = b end
    for _, e in ipairs(p.ends or {}) do list[#list + 1] = e end
    if #list == 0 then return end
    local F = framesOf(p, stations, ctx.nc)
    if not F then return end
    local W = p.width
    if not W then
        W = math.huge
        for _, f in ipairs(F) do W = math.min(W, f.w) end
    end
    local sMin, sMax = F[1].s, F[#F].s
    local bent       = false
    for k = 2, #F do bent = bent or F[k].u:dot(F[1].u) < 1.0 - 1e-9 end
    local function uniq(t)
        table.sort(t)
        local o = {}
        for _, v in ipairs(t) do
            if #o == 0 or v - o[#o] > 1e-6 then o[#o + 1] = v end
        end
        return o
    end
    local lo, hi  = math.huge, -math.huge
    local S, X, Z = {}, {}, {}
    for _, b in ipairs(list) do
        lo, hi = math.min(lo, b.s0), math.max(hi, b.s1)
        for _, q in ipairs({{S, b.s0}, {S, b.s1}, {X, b.x0}, {X, b.x1}, {Z, b.z0}, {Z, b.z1}}) do q[1][#q[1] + 1] = q[2] end
    end
    for _, st in ipairs(stations) do
        if st.s > lo + 1e-6 and st.s < hi - 1e-6 then S[#S + 1] = st.s end
    end
    S, X, Z = uniq(S), uniq(X), uniq(Z)
    local function real(x) return (x >= farSide) and W or x end
    local function hits(b, win)
        local r, D = b.rigid, b.s1 - b.s0
        local top  = win.lo
        for i = win.ia, win.ib do top = math.max(top, win.hi[i]) end
        if top < b.z0 or win.lo > b.z1 then return false end
        local dd = win.void and 0.0 or (win.depth or p.depth[win.face or "right"] or 0.0)
        for i = win.ia, win.ib do
            local fr = F[i]
            for _, k in ipairs({0.0, 0.5, 1.0}) do
                local x = (win.face == "left") and (fr.w - dd * k) or (dd * k)
                local q = fr.O + fr.u * x - r.O
                local a = vec3(q.x, q.y, 0):dot(r.u)
                local d = vec3(q.x, q.y, 0):dot(r.t)
                if a > b.x0 - clearance and a < b.x1 + clearance and d > -clearance and d < D + clearance then return true end
            end
        end
        return false
    end
    local rigid = {}
    for _, b in ipairs(list) do
        if b.rigid then
            local alone = true
            for _, o in ipairs(list) do
                if o ~= b and o.s0 < b.s1 + clearance and b.s0 < o.s1 + clearance and o.x0 < b.x1 + clearance and b.x0 < real(o.x1) + clearance
                   and o.z0 < b.z1 + clearance and b.z0 < o.z1 + clearance then
                    alone = false
                end
            end
            for _, win in ipairs(p.sideWins or {}) do
                if alone and hits(b, win) then alone = false end
            end
            if alone then rigid[b] = b.rigid end
        end
    end
    local ns, nx, nz = #S - 1, #X - 1, #Z - 1
    local owner      = {}
    local function cell(i, j, k)
        if i < 1 or i > ns or j < 1 or j > nx or k < 1 or k > nz then return nil end
        local key = (i * (nx + 2) + j) * (nz + 2) + k
        local v   = owner[key]
        if v == nil then
            v                = false
            local sm, xm, zm = (S[i] + S[i + 1]) / 2.0, (real(X[j]) + real(X[j + 1])) / 2.0, (Z[k] + Z[k + 1]) / 2.0
            for _, b in ipairs(list) do
                if sm > b.s0 and sm < b.s1 and xm > b.x0 and xm < real(b.x1) and zm > b.z0 and zm < b.z1 then
                    v = b
                    break
                end
            end
            owner[key] = v
        end
        return v or nil
    end
    local planes, order = {}, {}
    local function add(axis, idx, sign, air, u, v)
        if air.open and axis == "z" and sign < 0 and idx == #Z then return end
        local own = air.inner and air.inner[(axis ~= "z" and "inWall") or (sign > 0 and "inFloor") or "inTop"]
        local tex = own or (air.dark and ("@" .. Modules.darkMat)) or nil
        local key = axis .. "|" .. idx .. "|" .. sign .. "|" .. tostring(tex) .. "|" .. air.face .. (rigid[air] and "|rigid" or "")
        local pl  = planes[key]
        if not pl then
            pl                = {axis = axis, idx = idx, sign = sign, tex = tex, face = air.face, rects = {}, rigid = rigid[air]}
            planes[key]       = pl
            order[#order + 1] = key
        end
        pl.rects[#pl.rects + 1] = {u, v}
    end
    local function between(axis, idx, a, b, u, v)
        if (a ~= nil) == (b ~= nil) then return end
        add(axis, idx, b and 1 or -1, a or b, u, v)
    end
    for i = 1, #S do
        if not ((i == 1 and S[i] <= sMin + 1e-6) or (i == #S and S[i] >= sMax - 1e-6)) then
            for j = 1, nx do
                for k = 1, nz do between("s", i, cell(i - 1, j, k), cell(i, j, k), j, k) end
            end
        end
    end
    for j = 1, #X do
        if X[j] > 1e-6 and X[j] < farSide then
            for i = 1, ns do
                for k = 1, nz do between("x", j, cell(i, j - 1, k), cell(i, j, k), i, k) end
            end
        end
    end
    for k = 1, #Z do
        for i = 1, ns do
            for j = 1, nx do between("z", k, cell(i, j, k - 1), cell(i, j, k), i, j) end
        end
    end
    local U  = {s = X, x = S, z = S}
    local V  = {s = Z, x = Z, z = X}
    local up = vec3(0, 0, 1)
    local function frameAt(sv)
        local k = 1
        while k < #F - 1 and F[k + 1].s < sv do k = k + 1 end
        return frameAtS(F, sv), C.horiz(F[k + 1].O - F[k].O)
    end
    local function seam(pl, u, du)
        if pl.axis == "s" then return du == 0 and (U.s[u] <= 1e-6 or U.s[u] >= farSide) end
        return du == 0 and (U[pl.axis][u] <= sMin + 1e-6 or U[pl.axis][u] >= sMax - 1e-6)
    end
    for _, key in ipairs(order) do
        local pl         = planes[key]
        local us, vs     = U[pl.axis], V[pl.axis]
        local edges, out = {}, {}
        local seq, ks    = {}, {}
        local function vk(u, v) return u * 100000 + v end
        local function push(a, b)
            local back = edges[vk(b[1], b[2]) .. ">" .. vk(a[1], a[2])]
            if back then
                edges[vk(b[1], b[2]) .. ">" .. vk(a[1], a[2])] = nil
            else
                local key     = vk(a[1], a[2]) .. ">" .. vk(b[1], b[2])
                edges[key]    = {a, b}
                seq[#seq + 1] = key
            end
        end
        for _, r in ipairs(pl.rects) do
            local u, v = r[1], r[2]
            push({u, v}, {u + 1, v})
            push({u + 1, v}, {u + 1, v + 1})
            push({u + 1, v + 1}, {u, v + 1})
            push({u, v + 1}, {u, v})
        end
        for _, key in ipairs(seq) do
            local e = edges[key]
            if e then
                local k = vk(e[1][1], e[1][2])
                if not out[k] then
                    out[k]      = {}
                    ks[#ks + 1] = k
                end
                table.insert(out[k], e)
            end
        end
        local loops = {}
        local function take(k, din)
            local list = out[k]
            if not list or #list == 0 then return nil end
            local best, bi = nil, nil
            for n, e in ipairs(list) do
                local d     = {e[2][1] - e[1][1], e[2][2] - e[1][2]}
                local score = 1
                if din then
                    local cr = din[1] * d[2] - din[2] * d[1]
                    score    = (cr > 0) and 3 or ((cr == 0) and 2 or 1)
                end
                if not best or score > best then best, bi = score, n end
            end
            return table.remove(list, bi)
        end
        for _, k0 in ipairs(ks) do
            local list = out[k0]
            while #list > 0 do
                local loop, e = {}, take(k0, nil)
                local guard   = 0
                while e and guard < 100000 do
                    guard           = guard + 1
                    loop[#loop + 1] = e
                    local din = {e[2][1] - e[1][1], e[2][2] - e[1][2]}
                    local nk  = vk(e[2][1], e[2][2])
                    if nk == k0 then break end
                    e = take(nk, din)
                end
                loops[#loops + 1] = loop
            end
        end
        local polys = {}
        for _, loop in ipairs(loops) do
            local pts = {}
            local n   = #loop
            for m = 1, n do
                local e, prev  = loop[m], loop[(m - 2) % n + 1]
                local d0       = {e[1][1] - prev[1][1], e[1][2] - prev[1][2]}
                local d1       = {e[2][1] - e[1][1], e[2][2] - e[1][2]}
                local straight = d0[1] * d1[2] - d0[2] * d1[1] == 0
                if not (straight and seam(pl, e[1][1], d1[1])) then pts[#pts + 1] = e[1] end
            end
            local area = 0.0
            for m = 1, #pts do
                local a, b = pts[m], pts[m % #pts + 1]
                area       = area + real(us[a[1]]) * real(vs[b[2]]) - real(us[b[1]]) * real(vs[a[2]])
            end
            polys[#polys + 1] = {pts = pts, area = area}
        end
        local P = {}
        local function pIndex(q)
            P[#P + 1] = {x = real(us[q[1]]), z = real(vs[q[2]]), fs = us[q[1]] >= farSide, fz = vs[q[2]] >= farSide}
            return #P
        end
        local r = pl.rigid
        local function world(q)
            if r then
                local sv, x, z = q.x, q.z, Z[pl.idx]
                if pl.axis == "s" then sv, x, z = S[pl.idx], q.x, q.z elseif pl.axis == "x" then x, z = X[pl.idx], q.z end
                local h = r.O + r.u * x + r.ds * (sv - r.s)
                return vec3(h.x, h.y, z)
            end
            if pl.axis == "s" then
                local fr = frameAtS(F, S[pl.idx])
                return mapPt(fr, q.fs and fr.w or q.x, q.z)
            elseif pl.axis == "x" then
                return mapPt(frameAtS(F, q.x), X[pl.idx], q.z)
            end
            local fr = frameAtS(F, q.x)
            return mapPt(fr, q.fz and fr.w or q.z, Z[pl.idx])
        end
        local function emit(a, b, c)
            local items, cs = {}, 0.0
            for m, q in ipairs({P[a], P[b], P[c]}) do
                local w  = world(q)
                items[m] = (pl.axis == "z") and {p = w, k = "f", a = q.x, b = q.z, r = 0.0} or {p = w, k = "f", a = q.x, b = -q.z, r = 0.0}
                cs       = cs + q.x
            end
            local want
            if r and pl.axis ~= "z" then
                want = ((pl.axis == "s") and r.ds or r.u) * pl.sign
            elseif pl.axis == "s" then
                local _, t = frameAt(S[pl.idx])
                want       = t * pl.sign
            elseif pl.axis == "x" then
                want = frameAtS(F, cs / 3.0).u * pl.sign
            else
                want = up * pl.sign
            end
            put(p, ctx, pl.face, items, want, pl.tex, true)
        end
        local outer, holes = {}, {}
        for _, poly in ipairs(polys) do
            if poly.area > 0 then outer[#outer + 1] = poly else holes[#holes + 1] = poly end
        end
        local done = r ~= nil or not (bent and pl.axis ~= "s")
        for _, o in ipairs(done and outer or {}) do
            local ring = {}
            for _, q in ipairs(o.pts) do ring[#ring + 1] = pIndex(q) end
            local hs = {}
            for _, h in ipairs(holes) do
                if not h.used then
                    local q      = h.pts[1]
                    local x, z   = real(us[q[1]]), real(vs[q[2]])
                    local inside = false
                    for m = 1, #o.pts do
                        local a, b           = o.pts[m], o.pts[m % #o.pts + 1]
                        local ax, az, bx, bz = real(us[a[1]]), real(vs[a[2]]), real(us[b[1]]), real(vs[b[2]])
                        if (az > z) ~= (bz > z) and x < ax + (bx - ax) * (z - az) / (bz - az) then inside = not inside end
                    end
                    if inside then
                        h.used   = true
                        local hr = {}
                        for m = #h.pts, 1, -1 do hr[#hr + 1] = pIndex(h.pts[m]) end
                        hs[#hs + 1] = hr
                    end
                end
            end
            if not triangulate(P, ring, hs, emit) then done = false end
        end
        if not done then
            P = {}
            for _, r in ipairs(pl.rects) do
                local a, b = pIndex({r[1], r[2]}), pIndex({r[1] + 1, r[2]})
                local c, d = pIndex({r[1] + 1, r[2] + 1}), pIndex({r[1], r[2] + 1})
                emit(a, b, c)
                emit(a, c, d)
            end
        end
    end
end

-- =============================================================================
-- REPORTS
-- =============================================================================

bay.put = put

local function ringSteps(p, ctx)
    local up = vec3(0, 0, 1)
    for _, pl in ipairs(p.placed) do
        if pl.full and pl.lo and pl.face == "right" and not pl.gone and pl.inward and pl.along and pl.along:length() > 1e-9 then
            local u, n   = pl.along:normalized(), pl.inward:normalized()
            local o      = pl.origin
            local key    = require("editor/mage/modules/Inside").entryKey(pl)
            local run    = p.entryOk and p.entryOk[key]
            local ramp   = pl.slant and run
            local own    = p.cfg.entries and p.cfg.entries[key]
            local tread  = own and own.tex and own.tex.tread or nil
            local L0, R0 = bay.ends(pl)
            local d      = p.cfg.hollow.wall + (ramp and run.L or stepDeep) + (pl.bay and pl.bay.out or 0.0)
            local L1, R1 = L0 + n * d, R0 + n * d
            local z0, z1 = pl.slant and pl.slant.z or o.z, ramp and run.z or pl.lo
            local function at(q, z) return vec3(q.x, q.y, z) end
            local function side(a, b, want)
                local len = C.flat(b - a):length()
                put(p, ctx, "right", {{p = at(a, z0), k = "f", a = 0.0, b = -z0, r = 0.0}, {p = at(b, z0), k = "f", a = len, b = -z0, r = 0.0},
                                      {p = at(b, z1), k = "f", a = len, b = -z1, r = 0.0}, {p = at(a, z1), k = "f", a = 0.0, b = -z1, r = 0.0}}, want, nil, true)
            end
            local list = {}
            local zs   = pl.slant and {pl.slant.l, pl.slant.r, z1, z1} or {z0, z0, z0, z0}
            for m, q in ipairs({L0, R0, R1, L1}) do
                local e = q - L0
                list[m] = {p = at(q, zs[m]), k = "f", a = e:dot(u), b = e:dot(n), r = 0.0}
            end
            if pl.slant then
                put(p, ctx, "right", {list[1], list[2], list[3]}, up, tread, true)
                put(p, ctx, "right", {list[1], list[3], list[4]}, up, tread, true)
                bay.brow(p, ctx, pl)
            else
                put(p, ctx, "right", list, up, nil, true)
            end
            side(L0, L1, u)
            side(R1, R0, u * -1.0)
            if not (run or pl.slant) then side(L1, R1, n * -1.0) end
        end
    end
end

local function ringReveal(p, ctx)
    local up = vec3(0, 0, 1)
    for _, pl in ipairs(p.placed) do
        local fl = pl.row
        if fl and fl.park and fl.style == "rect" and pl.face == "right" and not pl.gone and pl.inward and pl.along and pl.along:length() > 1e-9 then
            local u, n   = pl.along:normalized(), pl.inward:normalized()
            local o      = pl.origin
            local L0, R0 = bay.ends(pl)
            local d      = p.cfg.hollow.wall
            local L1, R1 = L0 + n * d, R0 + n * d
            if pl.bays and pl.bays[2] then
                L1, R1 = pl.bays[2].L, pl.bays[2].R
                d      = (L1 - L0):length()
            end
            local z0, z1 = pl.slant and pl.slant.z or o.z, o.z + (pl.full or pl.height)
            local function at(q, z) return vec3(q.x, q.y, z) end
            local function side(a, b, want)
                put(p, ctx, "right", {{p = at(a, z0), k = "f", a = 0.0, b = -z0, r = 0.0}, {p = at(b, z0), k = "f", a = d, b = -z0, r = 0.0},
                                      {p = at(b, z1), k = "f", a = d, b = -z1, r = 0.0}, {p = at(a, z1), k = "f", a = 0.0, b = -z1, r = 0.0}}, want, nil, true)
            end
            local function flat(z, want)
                local list = {}
                for m, q in ipairs({L0, R0, R1, L1}) do
                    local e = q - L0
                    list[m] = {p = at(q, z), k = "f", a = e:dot(u), b = e:dot(n), r = 0.0}
                end
                put(p, ctx, "right", list, want, nil, true)
            end
            side(L0, L1, u)
            side(R1, R0, u * -1.0)
            flat(z1, up * -1.0)
            if not (pl.full and pl.lo) then flat(z0, up) end
        end
    end
end

function bay.steps(pl)
    local out = {}
    for m = 0, apronSteps do out[#out + 1] = pl.width * m / apronSteps end
    local arc = pl.bay and pl.bay.arc or {}
    for k = 1, #arc do
        if k > 1 and k < #arc then out[#out + 1] = arc[k].x end
        local a, b = arc[k], arc[k + 1]
        local f    = b and (a.off - pl.bay.out) / (a.off - b.off) or 0.0
        if f > 0.0 and f < 1.0 then out[#out + 1] = a.x + (b.x - a.x) * f end
    end
    table.sort(out)
    return out
end

function bay.aprons(p, ctx)
    local up = vec3(0, 0, 1)
    for _, pl in ipairs(p.placed) do
        local fl = pl.row
        if fl and fl.at and pl.face == "right" and not pl.gone and pl.inward and pl.along and pl.along:length() > 1e-9 and (fl.park or not M.stepped(p.cfg, pl, pl.origin)) then
            local u, n     = pl.along:normalized(), pl.inward:normalized() * -1.0
            local o        = pl.origin
            local pts, low = {}, 0.0
            local deep     = apronDeep
            for _, x in ipairs(pl.exit and {0.0, pl.width} or {}) do
                local w = o + u * (x - pl.width / 2.0) + n * apronDeep
                deep    = math.max(deep, math.min(bay.most, (o.z - (surfaceAt(w.x, w.y, o.z + walkUp) or o.z)) / rampMost))
            end
            for _, x in ipairs(bay.steps(pl)) do
                local zb = bay.floorAt(pl, x)
                local w  = o + u * (x - pl.width / 2.0) + n * bay.front(pl, x)
                local q  = w + n * deep
                local g  = bay.ground(w, n, deep, zb + walkUp)
                local z  = g and math.min(zb, g) or zb
                low      = math.max(low, zb - z)
                pts[#pts + 1] = {w = w, q = q, z = z, zb = zb, gw = bay.ground(w, n, 0.05, zb + walkUp) or z}
            end
            local stoop = not fl.park and low > bay.stoop
            if low >= apronLeast then
                local function at(v, z, a, b) return {p = vec3(v.x, v.y, z), k = "f", a = a, b = b, r = 0.0} end
                for m = 1, #pts - 1 do
                    local A, B = pts[m], pts[m + 1]
                    local l    = (B.w - A.w):length()
                    put(p, ctx, "right", {at(A.w, A.zb, 0.0, 0.0), at(A.q, stoop and A.zb or A.z, 0.0, deep), at(B.q, stoop and B.zb or B.z, l, deep), at(B.w, B.zb, l, 0.0)}, up, ctx.apron, true)
                    if stoop then
                        local a, b = math.min(A.z, A.zb - apronLeast) - apronLeast, math.min(B.z, B.zb - apronLeast) - apronLeast
                        put(p, ctx, "right", {at(A.q, A.zb, 0.0, -A.zb), at(A.q, a, 0.0, -a), at(B.q, b, l, -b), at(B.q, B.zb, l, -B.zb)}, n, ctx.apron, true)
                    end
                end
                for m, E in ipairs({pts[1], pts[#pts]}) do
                    local want = u * ((m == 1) and -1.0 or 1.0)
                    local g    = math.min(E.gw, E.z) - (stoop and apronLeast or 0.0)
                    if E.zb - g > 1e-3 then
                        if stoop then
                            put(p, ctx, "right", {at(E.w, E.zb, 0.0, -E.zb), at(E.q, E.zb, deep, -E.zb), at(E.q, g, deep, -g), at(E.w, g, 0.0, -g)}, want, ctx.apron, true)
                        else
                            put(p, ctx, "right", {at(E.w, E.zb, 0.0, -E.zb), at(E.q, E.z, deep, -E.z), at(E.w, g, 0.0, -g)}, want, ctx.apron, true)
                        end
                    end
                end
            end
        end
    end
end

function bay.close(p, stations, ctx)
    local up = vec3(0, 0, 1)
    for _, pl in ipairs(p.placed or {}) do
        local b = pl.bay
        if b then
            local st     = stations[b.arc[1].i]
            local base   = math.min(st.bot[1].z, st.bot[ctx.nc].z)
            local out, u = pl.inward * -1.0, pl.along
            local L      = b.L - out * b.out
            local function at(a, off, z)
                local q = L + u * a.x + out * off
                return {p = vec3(q.x, q.y, z), k = "f", a = a.s, b = off, r = z - base}
            end
            local function flat(A, B, top, want)
                local zA, zB = top and A.z or bay.floorAt(pl, A.x), top and B.z or bay.floorAt(pl, B.x)
                local list   = {at(A, A.off, zA), at(B, B.off, zB)}
                if math.abs(B.off - b.out) > 1e-6 then list[#list + 1] = at(B, b.out, zB) end
                if math.abs(A.off - b.out) > 1e-6 then list[#list + 1] = at(A, b.out, zA) end
                put(p, ctx, pl.face, list, want)
            end
            local function strip(A, B)
                local over = (A.off + B.off) / 2.0 - b.out
                if math.abs(over) < 1e-6 then return end
                if over < 0.0 then
                    flat(A, B, true, up)
                    flat(A, B, false, up * -1.0)
                end
                if (over > 0.0) == b.void then
                    flat(A, B, true, up * -1.0)
                    flat(A, B, false, up)
                end
            end
            for k = 1, #b.arc - 1 do
                local A, B   = b.arc[k], b.arc[k + 1]
                local da, db = A.off - b.out, B.off - b.out
                if da * db < -1e-12 then
                    local f = da / (da - db)
                    local M = {x = A.x + (B.x - A.x) * f, off = b.out, z = A.z + (B.z - A.z) * f, s = A.s + (B.s - A.s) * f}
                    strip(A, M)
                    strip(M, B)
                else
                    strip(A, B)
                end
            end
            for k, a in ipairs(b.out > 1e-6 and {b.arc[1], b.arc[#b.arc]} or {}) do
                local want = u * ((k == 1) and -1.0 or 1.0)
                local function side(dir)
                    local function v(off, z) local q = at(a, off, z) q.a, q.b = a.s + off, -z return q end
                    local zb = pl.slant and pl.slant.z or b.z0
                    put(p, ctx, pl.face, {v(a.off, zb), v(b.out, zb), v(b.out, a.z), v(a.off, a.z)}, dir)
                end
                side(want)
                if not b.void then side(want * -1.0) end
            end
        end
    end
end

local function ringParks(p, ctx, outline, wall)
    if p and p.placed and p.cfg.ground then bay.aprons(p, ctx) end
    if p and p.placed and p.cfg.hollow then
        ringReveal(p, ctx)
        return ringSteps(p, ctx)
    end
    if not (p and p.placed) or p.cfg.hollow then return end
    local xs, ys = {}, {}
    for i = 1, #outline + 1 do
        local q = outline[(i - 1) % #outline + 1]
        xs[i], ys[i] = q.x, q.y
    end
    local up    = vec3(0, 0, 1)
    local rooms = {}
    for _, pl in ipairs(p.placed) do
        local fl = pl.row
        if fl and fl.park and pl.face == "right" and not pl.gone and not pl.exit and pl.inward and pl.along and pl.along:length() > 1e-9 then
            local u, n   = pl.along:normalized(), pl.inward:normalized()
            local o      = pl.origin
            local L0, R0 = bay.ends(pl)
            local near   = exitNear + (pl.bay and pl.bay.out or 0.0)
            for _, a in ipairs(pl.bay and pl.bay.arc or {}) do near = math.max(near, exitNear + pl.bay.out - a.off) end
            local reach = {}
            for m, q in ipairs({L0 + u * clearance, o, R0 - u * clearance}) do
                reach[m] = rayHit(xs, ys, q.x, q.y, n.x, n.y, near)
            end
            local dL, dR = reach[1], reach[3]
            local back   = nil
            if fl.park ~= "through" or (p.turned and p.turned[pl.fi]) or (p.steep and p.steep[pl.fi]) then
                local room = math.min(reach[1], reach[2], reach[3]) - wall - parkGap
                local want = fl.depth or parkDepth
                local D    = math.max(wall, math.min(want, room))
                if D < want - 1e-3 then
                    p.short = p.short or {}
                    p.short[pl.fi] = math.min(p.short[pl.fi] or math.huge, D)
                end
                dL, dR, back = D, D, true
            end
            if dL < math.huge and dR < math.huge then
                local L1, R1 = L0 + n * dL, R0 + n * dR
                local tall   = pl.full or pl.height
                local z0, z1 = o.z, o.z + tall
                local zL, zR = pl.slant and pl.slant.l or z0, pl.slant and pl.slant.r or z0
                local e0     = back and z0 or (pl.rampTo or z0)
                if back and pl.lo then
                    for _, q in ipairs({L0 + n * dL, R0 + n * dR, o + n * dL}) do
                        local t = core_terrain.getTerrainHeight(vec3(q.x, q.y, 0))
                        if t and t > -1e6 then e0 = math.max(e0, math.min(pl.lo, t + groundTol)) end
                    end
                end
                rooms[#rooms + 1] = {pl = pl, u = u, n = n, o = o, L0 = L0, R0 = R0, L1 = L1, R1 = R1, dL = dL, back = back, z0 = z0, z1 = z1, zL = zL, zR = zR, e0 = e0, e1 = e0 + tall,
                                     lo = math.min(z0, e0), hi = math.max(z1, e0 + tall)}
            end
        end
    end
    local function inside(r, q, tol)
        local quad   = {r.L0, r.R0, r.R1, r.L1}
        local t0, t1 = 0.0, 1.0
        for k = 1, 4 do
            local A, B   = quad[k], quad[k % 4 + 1]
            local e      = C.horiz(B - A)
            local nx, ny = -e.y, e.x
            local far    = quad[(k + 1) % 4 + 1]
            local side   = ((far.x - A.x) * nx + (far.y - A.y) * ny >= 0) and 1.0 or -1.0
            local da     = ((q[1].x - A.x) * nx + (q[1].y - A.y) * ny) * side - tol
            local db     = ((q[2].x - A.x) * nx + (q[2].y - A.y) * ny) * side - tol
            if da < 0 and db < 0 then return nil end
            if da < 0 then t0 = math.max(t0, da / (da - db)) elseif db < 0 then t1 = math.min(t1, da / (da - db)) end
        end
        if t1 - t0 > 1e-6 then return t0, t1 end
        return nil
    end
    local function free(r, a, b)
        local keep = {{0.0, 1.0}}
        for _, o in ipairs(rooms) do
            if o ~= r and o.lo < r.hi - clearance and r.lo < o.hi - clearance then
                local t0, t1 = inside(o, {a, b}, bay.tol)
                local left   = {}
                for _, k in ipairs(t0 and keep or {}) do
                    if t0 > k[1] then left[#left + 1] = {k[1], math.min(k[2], t0)} end
                    if t1 < k[2] then left[#left + 1] = {math.max(k[1], t1), k[2]} end
                end
                if t0 then keep = left end
            end
        end
        return keep
    end
    local function clip(poly, A, nx, ny)
        local out, m = {}, #poly
        for i = 1, m do
            local q, w   = poly[i], poly[i % m + 1]
            local dq, dw = (q.x - A.x) * nx + (q.y - A.y) * ny, (w.x - A.x) * nx + (w.y - A.y) * ny
            if dq >= 0 then out[#out + 1] = q end
            if (dq >= 0) ~= (dw >= 0) then out[#out + 1] = q + (w - q) * (dq / (dq - dw)) end
        end
        return out
    end
    local function minus(polys, o)
        local quad, out = {o.L0, o.R0, o.R1, o.L1}, {}
        for _, poly in ipairs(polys) do
            local rest = poly
            for k = 1, 4 do
                local A, far = quad[k], quad[(k + 1) % 4 + 1]
                local e      = C.horiz(quad[k % 4 + 1] - A)
                local nx, ny = -e.y, e.x
                if (far.x - A.x) * nx + (far.y - A.y) * ny < 0 then nx, ny = -nx, -ny end
                local away = (#rest >= 3) and clip(rest, A, -nx, -ny) or {}
                if #away >= 3 then out[#out + 1] = away end
                rest = (#rest >= 3) and clip(rest, A, nx, ny) or {}
            end
        end
        return out
    end
    for idx, r in ipairs(rooms) do
        local pl, u, n, o, L0, R0, L1, R1, dL, back = r.pl, r.u, r.n, r.o, r.L0, r.R0, r.L1, r.R1, r.dL, r.back
        local z0, z1, zL, zR, e0, e1                = r.z0, r.z1, r.zL, r.zR, r.e0, r.e1
        local fl                                    = pl.row
        local function at(q, z) return vec3(q.x, q.y, z) end
        local function far(q) return q == L1 or q == R1 end
        local function wallOf(a, b, want)
            local len    = C.flat(b - a):length()
            local tex    = fl.inWall or (fl.dark and ("@" .. Modules.darkMat)) or nil
            local a0, a1 = far(a) and e0 or (a == R0 and zR or zL), far(a) and e1 or z1
            local b0, b1 = far(b) and e0 or (b == R0 and zR or zL), far(b) and e1 or z1
            for _, k in ipairs(free(r, a, b)) do
                if (k[2] - k[1]) * len > 2.0 * clearance then
                    local function item(t, lo, hi)
                        local z = lo + (hi - lo) * t
                        return {p = at(a + (b - a) * t, z), k = "f", a = len * t, b = -z, r = 0.0}
                    end
                    put(p, ctx, "right", {item(k[1], a0, b0), item(k[2], a0, b0), item(k[2], a1, b1), item(k[1], a1, b1)}, want, tex, true)
                end
            end
        end
        local function flat(z, ze, want, tex, key)
            local polys = {{L0, R0, R1, L1}}
            for k = 1, (ze == z) and idx - 1 or 0 do
                local o = rooms[k]
                if math.abs(o[key] - z) < bay.tol and math.abs(o.e0 - o.z0) < bay.tol and not o.pl.slant then polys = minus(polys, o) end
            end
            local ramp = (ze - z) * n
            for _, poly in ipairs(polys) do
                local list = {}
                for m, q in ipairs(poly) do
                    local d  = q - L0
                    local zz = far(q) and ze or z
                    list[m]  = {p = at(q, zz), k = "f", a = d:dot(u), b = d:dot(n), r = 0.0}
                end
                put(p, ctx, "right", list, (want + ramp * ((want.z > 0) and -1.0 or 1.0) / math.max(dL, 1e-6)):normalized(), tex, true)
            end
        end
        if pl.slant then
            local tex = fl.inFloor or (fl.dark and ("@" .. Modules.darkMat)) or nil
            local function v(q, z) return {p = at(q, z), k = "f", a = (q - L0):dot(u), b = (q - L0):dot(n), r = 0.0} end
            put(p, ctx, "right", {v(L0, zL), v(R0, zR), v(R1, e0)}, up, tex, true)
            put(p, ctx, "right", {v(L0, zL), v(R1, e0), v(L1, e0)}, up, tex, true)
            bay.brow(p, ctx, pl)
        end
        if not pl.slant then flat(z0, e0, up, fl.inFloor or (fl.dark and ("@" .. Modules.darkMat)) or nil, "z0") end
        flat(z1, e1, up * -1.0, fl.inTop or (fl.dark and ("@" .. Modules.darkMat)) or nil, "z1")
        wallOf(L0, L1, u)
        wallOf(R1, R0, u * -1.0)
        if back then wallOf(L1, R1, n * -1.0) end
    end
end

function foot.low(q)
    local t = core_terrain.getTerrainHeight(vec3(q.x, q.y, 0))
    return (t and t > -1e6) and math.min(q.z, t - footSink) or q.z
end

function foot.outer(p, stations, ctx)
    if not (p.cfg.edges and ctx.seam) then return nil end
    local out = {0.0}
    for i = 2, #stations do
        local A, B = stations[i - 1].bot[1], stations[i].bot[1]
        out[i]     = out[i - 1] + ((A and B) and C.flat(B - A):length() or (stations[i].s - stations[i - 1].s))
    end
    return out
end

function foot.quad(p, ctx, P, Q, s0, s1, p0, q0, p1, q1, want, wall)
    if p1 - p0 < footLeast and q1 - q0 < footLeast then return end
    local function item(X, z, s, u, top)
        return {p = vec3(X.x, X.y, z), k = "f", a = s, ua = u, b = top and wall.h + top - z or -z, r = wall and -1.0 or 0.0}
    end
    local u0, u1 = wall and wall.u(s0), wall and wall.u(s1)
    local t0, t1 = wall and P.z, wall and Q.z
    put(p, ctx, "right", {item(P, p1, s0, u0, t0), item(Q, q1, s1, u1, t1), item(Q, q0, s1, u1, t1), item(P, p0, s0, u0, t0)}, want, nil, not wall)
end

function foot.posts(p, ctx, feet)
    for _, f in ipairs(feet) do
        local n, low, deep, mid = #f, {}, false, vec3(0, 0, 0)
        for i, q in ipairs(f) do
            low[i] = foot.low(q)
            deep = deep or low[i] < q.z - footSink - footLeast
            mid  = mid + q / n
        end
        local s, top = 0.0, {}
        for i = 1, deep and n or 0 do
            local a, b = f[i], f[i % n + 1]
            local l    = C.flat(b - a):length()
            foot.quad(p, ctx, a, b, s, s + l, low[i], low[i % n + 1], a.z, b.z, C.horiz((a + b) * 0.5 - mid))
            top[i] = {p = a, k = "f", a = (a - f[1]):dot(C.horiz(f[2] - f[1])), b = (a - f[1]):dot(C.horiz(f[n] - f[1])), r = 0.0}
            s = s + l
        end
        if deep then put(p, ctx, "right", top, vec3(0, 0, 1), nil, true) end
    end
end

function foot.walls(p, stations, ctx)
    local nc    = ctx.nc
    local outer = foot.outer(p, stations, ctx)
    local regs  = p.regions and p.regions.right
    local own   = {}
    for _, R in ipairs(regs or {}) do if not R.skin then own[#own + 1] = R end end
    if regs then p.regions.right = own end
    local prev = nil
    for i, st in ipairs(stations) do
        local a, b = st.bot[1], st.bot[nc]
        local cur  = nil
        if a and b then cur = {p = a, t = foot.low(a), s = st.s, u = outer and outer[i] or st.s, h = st.height, n = C.horiz(a - b)} end
        if prev and cur and (prev.t < prev.p.z - footLeast or cur.t < cur.p.z - footLeast) then
            local A, B = prev, cur
            local wall = {h = A.h, u = function(s) return A.u + (B.u - A.u) * ((B.s - A.s > 1e-9) and (s - A.s) / (B.s - A.s) or 0.0) end}
            local function quad(P, Q, s0, s1, p0, q0, p1, q1) foot.quad(p, ctx, P, Q, s0, s1, p0, q0, p1, q1, C.horiz(A.n + B.n), wall) end
            local function piece(s0, s1, hole)
                if s1 - s0 < 1e-6 then return end
                local function at(s)
                    local k = (B.s - A.s > 1e-9) and (s - A.s) / (B.s - A.s) or 0.0
                    return A.p + (B.p - A.p) * k, A.t + (B.t - A.t) * k
                end
                local P, Pt = at(s0)
                local Q, Qt = at(s1)
                if not hole then return quad(P, Q, s0, s1, Pt, Qt, P.z, Q.z) end
                quad(P, Q, s0, s1, Pt, Qt, math.max(Pt, math.min(P.z, hole.z)), math.max(Qt, math.min(Q.z, hole.z)))
                quad(P, Q, s0, s1, math.min(P.z, hole.top), math.min(Q.z, hole.top), P.z, Q.z)
            end
            local from = A.s
            for _, h in ipairs(p.footHoles or {}) do
                if h.b > from and h.a < B.s then
                    piece(from, math.max(from, h.a))
                    piece(math.max(from, h.a), math.min(B.s, h.b), h)
                    from = math.min(B.s, h.b)
                end
            end
            piece(from, B.s)
        end
        prev = cur
    end
    if regs then p.regions.right = regs end
end

local function report(ids, p, sig)
    local r = {sig = sig, miss = {}, touch = p and p.touch or {}, short = p and p.short, turned = p and p.turned, steep = p and p.steep}
    for fi, why in pairs(p and p.miss or {}) do
        if p.cfg.plain or not (p.hit and p.hit[fi]) then r.miss[fi] = why end
    end
    for _, id in ipairs(ids) do reports[id] = r end
    if M.plans then M.plans[#M.plans + 1] = p end
end

local function reportOf(id)
    return reports[id]
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.allKeys   = allKeys
M.modLimits = modLimits
M.closeBays = bay.close
M.modOf     = modOf
M.modAt     = modAt
M.faceVal   = faceVal
M.wallKey   = wallKey
M.wallMods  = {balcony = true, awning = true, stairs = true, flowers = true, ac = true, dish = true, plinth = true, course = true, pilaster = true, pipe = true, corner = true, pillar = true, corbel = true, pots = true}
M.faceP     = faceP
M.modValue  = modValue
M.roofMat   = roofMat
M.roofTiles = roofTiles
M.keyFace   = keyFace
M.roomBehind = function(stations, nc, win)
    local np, room = #stations, nil
    for i = win.ia, win.ib do
        local o = stations[i].bot[1]
        local n = C.flat(stations[i].bot[nc] - o)
        local l = n:length()
        for k = 1, (l > 1e-6) and np or 0 do
            local a, b = stations[k].bot[1], stations[k % np + 1].bot[1]
            if a and b then
                local ex, ey = b.x - a.x, b.y - a.y
                local den    = (n.x * ey - n.y * ex) / l
                if math.abs(den) > 1e-9 then
                    local t = ((a.x - o.x) * ey - (a.y - o.y) * ex) / den
                    local u = ((a.x - o.x) * n.y - (a.y - o.y) * n.x) / l / den
                    if t > l and u >= -1e-6 and u <= 1.0 + 1e-6 then room = math.min(room or math.huge, t) end
                end
            end
        end
    end
    return room
end
M.roofOf    = roofOf
M.newMods   = newMods
M.cleanMod  = cleanMod
M.isEnd     = isEnd
M.faceKeys  = faceKeys
M.kindList  = kindList
M.kindThick = kindThick
M.thickOf   = thickOf
M.kindAt    = kindAt
M.glassTex  = glassTex
M.setKind   = setKind
M.limits    = limits
M.parkDepth = parkDepth
M.depths    = depths
M.parse     = parse
M.peek      = peek
M.encode    = encode
M.clean     = clean
M.newFloor  = newFloor
M.fits      = fits
M.findKey   = findKey
M.lowers    = lowers
M.room      = room
M.above     = above
M.below     = below
M.newConfig = newConfig
M.plan      = plan
M.rowRange  = rowRange
M.rowAt = function(fl, len, margin)
    local u0, u1 = rowRange(fl, 0.0, len, margin, len)
    local span   = rowSpans(fl, u0, u1)[1]
    return u0 + (span and (span[1] + span[2]) / 2.0 or (u1 - u0) / 2.0)
end
M.atRange    = atRange
M.rowSpans   = rowSpans
M.triFill    = triangulate
M.rowSize    = rowSize
M.sides      = sides
M.endFace    = endFace
M.voids      = voids
M.ringParks  = ringParks
M.panes      = panes
M.foundation = foot.walls
M.footings   = foot.posts
M.parkLand   = bay.land
M.bayEnds    = bay.ends
M.bayFloor   = bay.floorAt
M.rim        = rim
M.report     = report
M.reportOf   = reportOf
M.putReport = function(id, r) reports[id] = r end

M.hollowSlab = hollowSlab
M.glassCol   = 0.2

return M
