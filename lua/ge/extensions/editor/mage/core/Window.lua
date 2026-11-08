-- =============================================================================
-- MaGE - MeshRoad windows
-- Version: 1.0.3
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
                 "awning", "flowers", "pots", "roofac", "roofdish", "corbel", "pipe"}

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

local roofShapes = {"gable", "hip", "shed"}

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
    pipe       = function(r) return r.roof end,
}

local floorKeys   = {"width", "gap", "height", "sill"}
local optKeys     = {rise = {0.05, 50.0}, lead = {0.0, 1000.0}, tail = {0.0, 1000.0}, count = {1, 200}, depth = {0.01, 1000.0}, sink = {0.0, 2.0},
                     wallGap = {0.0, 5.0}}
local aligns      = {start = true, ["end"] = true}
local globalKeys  = {"depth", "margin", "floorGap", "sink"}
local innerKeys   = {"inWall", "inTop", "inFloor"}
local clearance   = 0.02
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
local farSide     = 1e9
local moveLimit   = {s = 50.0, z = 10.0, v = 50.0, r = 180.0}
local moveDims    = {w = {0.1, 50.0}, h = {0.1, 50.0}, rise = {0.05, 50.0}, depth = {0.01, 1000.0}, sink = {0.0, 2.0}}
local slotFaces   = {right = true, left = true, start = true, ["end"] = true, both = true, top = true}
local pinMax      = 64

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
    if type(key) ~= "string" then return nil end
    return key:match("^(%a+)|%d+$") or key:match("^(%a+)|@%-?[%d%.]+$")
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
        if face and slotFaces[face] and type(mv) == "table" then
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
    if isFace(f.face) then out.face = f.face end
    if tonumber(f.at) then out.at = math.max(0.0, math.min(1.0, tonumber(f.at))) end
    if kinds[f.kind] then out.kind = f.kind end
    if out.at and backs[f.back] then out.back = f.back end
    if out.at and parks[f.park] then out.park = f.park end
    if out.at and f.link == true then out.link = true end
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
    out.moves = cleanMoves(f.moves)
    return out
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
    if isFace(m.part) then out.part = m.part end
    if m.high == "right" or m.high == "left" then out.high = m.high end
    if m.cap == true then out.cap = true end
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
        for _, k in ipairs(faceKeys) do
            if type(m.faces[k]) == "boolean" then out.faces[k] = m.faces[k] end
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
            if face and slotFaces[face] and type(e) == "table" then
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
                out.more              = out.more or {}
                out.more[#out.more + 1] = o
            end
        end
    end
    if type(m.pins) == "table" then
        for _, pin in ipairs(m.pins) do
            local ok      = type(pin) == "table"
            local u, v, z = ok and tonumber(pin.u), ok and tonumber(pin.v), ok and tonumber(pin.z)
            if u and v and z and u == u and v == v and z == z and #(out.pins or {}) < pinMax then
                local from              = keyFace(pin.from) and pin.from or nil
                out.pins                = out.pins or {}
                local lift              = type(pin.own) == "table" and tonumber(pin.own.lift)
                out.pins[#out.pins + 1] = {u = u, v = v, z = z, from = from, dae = (type(pin.dae) == "string" and pin.dae ~= "") and pin.dae or nil,
                                           own = (lift and lift == lift) and {lift = math.max(modLimits.lift[1], math.min(modLimits.lift[2], lift))} or nil}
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
            for _, f in ipairs(faceKeys) do
                if m.faces[f] then return true end
            end
        end
    end
    return false
end

local function modOf(cfg, key)
    local m = cfg and cfg.mods and cfg.mods[key]
    if not m then return nil end
    if m.on then return m end
    for _, f in ipairs(faceKeys) do
        if m.faces[f] then return m end
    end
    return nil
end

local function modAt(cfg, key, face, role)
    local m = cfg and cfg.mods and cfg.mods[key]
    if not m then return false end
    local v = m.faces[face]
    if v ~= nil then return v end
    return m.on and (not roles[key] or roles[key](role or {ground = true, roof = true})) or false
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
    local mods = cleanMods(data)
    if #floors == 0 and not anyMod(mods) then return nil end
    local faces = type(data.faces) == "table" and data.faces or {right = true, left = true}
    local walls = type(data.walls) == "table" and data.walls or {}
    local off   = type(data.off) == "table" and data.off or {}
    local out   = {floors = floors, faces = {}, walls = {}, off = {}}
    for _, k in ipairs(faceKeys) do
        out.faces[k] = faces[k] == true
        out.off[k]   = off[k] == true or nil
        if type(walls[k]) == "string" and walls[k] ~= "" then out.walls[k] = walls[k] end
    end
    for _, k in ipairs(globalKeys) do out[k] = num(data[k], k) end
    out.mods  = mods
    out.doors = data.doors == true
    out.plain = data.plain == true or nil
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
            local o    = {on = m.on or nil, dae = m.dae, snap = m.snap, mat = m.mat, shape = m.shape, part = m.part, high = m.high, cap = m.cap, turn = m.turn, skin = m.skin, sides = m.sides,
                          only = m.only, bay = m.bay, top = m.top, bottom = m.bottom, side = m.side, hand = m.hand,
                          drop = (m.drop and next(m.drop)) and m.drop or nil, moves = encodeMoves(m.moves)}
            local keep = m.on or m.dae ~= nil or m.snap == false or m.mat ~= nil or m.shape ~= nil or m.part ~= nil or m.high ~= nil or m.cap or m.turn or m.skin or m.sides or m.only or m.bay or m.top or m.bottom or m.side or o.drop
                         or m.hand
                         or o.moves
            if m.pins and #m.pins > 0 then
                o.pins = {}
                for i, pin in ipairs(m.pins) do
                    local lift = pin.own and pin.own.lift
                    o.pins[i]  = {u = C.roundTo(pin.u, 1000), v = C.roundTo(pin.v, 1000), z = C.roundTo(pin.z, 1000), from = pin.from, dae = pin.dae, own = lift and {lift = C.roundTo(lift, 1000)} or nil}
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
            for _, f in ipairs(faceKeys) do
                if m.faces and m.faces[f] ~= nil then
                    o.faces    = o.faces or {}
                    o.faces[f] = m.faces[f]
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
    if #cfg.floors == 0 and not (cfg.mods and anyMod(cleanMods(cfg))) then return "" end
    local floors = {}
    for _, f in ipairs(cfg.floors) do
        local o = {style = f.style, dir = (f.style == "quarter") and f.dir or nil, wall = f.wall, tex = f.tex, dae = f.dae, face = f.face,
                   at = f.at and C.roundTo(f.at, 1000) or nil, kind = f.kind, align = f.align, count = f.count, back = f.back, park = f.park, dark = f.dark, link = f.link,
                   inWall = f.inWall, inTop = f.inTop, inFloor = f.inFloor}
        for _, k in ipairs(floorKeys) do o[k] = C.roundTo(f[k], 1000) end
        for _, k in ipairs({"rise", "lead", "tail", "depth", "sink", "wallGap"}) do o[k] = f[k] and C.roundTo(f[k], 1000) or nil end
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
    local out = {floors = floors, faces = faces, walls = next(walls) and walls or nil, off = next(off) and off or nil,
                 mods = encodeMods(cfg), doors = cfg.doors or nil, plain = cfg.plain or nil}
    for _, k in ipairs(globalKeys) do out[k] = C.roundTo(cfg[k], 1000) end
    return jsonEncode(out)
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

local function rowRange(fl, a, b, margin)
    return a + (fl.lead or margin), b - (fl.tail or margin)
end

local function rowSpans(fl, u0, u1)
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
    return {a = a, b = b, c = c, lo = lo, floor = idx, face = fl.face, single = fl.at ~= nil, depth = own and own.depth, tex = (own and own.tex) or fl.tex,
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

local function faceTrack(path, w, h, tan, s, sign)
    local L = s[#s]
    local n = math.max(2, math.ceil(L / trackStep))
    local t = {s = {}, x = {}, y = {}, l = {}}
    for k = 0, n do
        local at           = L * k / n
        local q, wd, _, tv = Gate.sampleAt(path, w, h, tan, s, at)
        local off          = sign * wd / 2.0
        t.s[k + 1]        = at
        t.x[k + 1]        = q.x - tv.y * off
        t.y[k + 1]        = q.y + tv.x * off
        t.l[k + 1]        = (k == 0) and 0.0
                            or t.l[k] + math.sqrt((t.x[k + 1] - t.x[k]) ^ 2 + (t.y[k + 1] - t.y[k]) ^ 2)
    end
    return t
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

local function depths(cfg)
    local back = backGap
    for _, fl in ipairs(cfg.floors) do
        local m = fl.dae and Modules.model(fl.dae)
        if m then back = math.max(back, m.hi.y + 0.02) end
    end
    local out, sink = {}, {}
    for _, f in ipairs(faceKeys) do
        local on = modAt(cfg, "windows", f)
        out[f]   = on and math.max(limits.depth[1], cfg.sink + back) or cfg.depth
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

local function plan(cfg, path, w, h, tan, gateAt)
    if not cfg or #path < 2 then return path, w, h, tan, gateAt, nil end
    local s               = Gate.along(path)
    local L               = s[#s]
    local fc              = cfg.faces
    local dep, sink, back = depths(cfg)
    local ends            = not (cfg.plain or cfg.lod)
    local dS              = (fc.start and ends) and math.min(dep.start, endShare * L) or 0.0
    local dE              = (fc["end"] and ends) and math.min(dep["end"], endShare * L) or 0.0
    local p               = {cfg = cfg, wins = {}, ghosts = {}, dS = dS, dE = dE, depth = dep, sink = sink, back = back}
    p.needS               = dS > 0.0 and math.min(endNeed(cfg, "start", dep, sink, back), endShare * L) or 0.0
    p.needE               = dE > 0.0 and math.min(endNeed(cfg, "end", dep, sink, back), endShare * L) or 0.0
    if cfg.lod == "far" then
        p.ends = {}
        return path, w, h, tan, gateAt, p
    end
    if not (fc.right or fc.left) then return path, w, h, tan, gateAt, p end

    local function blocked(a, b, face)
        for _, f in ipairs({"right", "left"}) do
            if not face or face == f then
                for _, c in ipairs(cfg.skip and cfg.skip[f] or {}) do
                    if b > c[1] and a < c[2] then return true end
                end
            end
        end
        return false
    end
    local slots  = {}
    local tracks = {}
    local function make(a, b, fl, fi, face, mv, own)
        if a < 0.0 or b > L or blocked(a, b, face) then return nil end
        local q, _, hd = Gate.sampleAt(path, w, h, tan, s, (a + b) / 2.0)
        local t        = fl.dae and tracks[face]
        local win      = newWin(a, b, q.z - hd + fl.sill + liftOf(fl, mv), fl, fi, own, t and function(c, wd) return chord(t, c, wd) end)
        if win.a < 0.0 or win.b > L then return nil end
        win.face   = face or win.face
        if win.face == "right" or win.face == "left" then
            local ft         = tracks[win.face] or faceTrack(path, w, h, tan, s, (win.face == "right") and -1 or 1)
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
        if not fl.at or fl.park then return end
        local back = (mv and mv.back) or fl.back
        local open = Modules.openDoor((mv and mv.dae) or fl.dae or "")
        if back == "wall" or (not back and not (open and modAt(cfg, "doors", win.face or "right"))) then return end
        win.depth = (mv and mv.depth) or fl.depth or (fl.park and parkDepth) or open or Modules.hallMin
        win.hall  = true
        win.open  = back == "open" or nil
        win.tex   = (mv and mv.tex) or fl.tex or ((back ~= "open") and ("@" .. Modules.darkMat)) or nil
    end
    local function trackOf(face)
        tracks[face] = tracks[face] or faceTrack(path, w, h, tan, s, (face == "right") and -1 or 1)
        return tracks[face]
    end
    local function finish(win, fl, mv, read, slot, legacy)
        win.slot, win.read, win.dae = slot, read, mv and mv.dae
        win.legacy                  = legacy
        win.role                    = (fl.park and "park") or (fl.at and "door") or "window"
        win.flat                    = Modules.flat(win.dae or fl.dae) or nil
        if fl.park then
            win.void, win.dark, win.inner = true, fl.dark, fl
        elseif not win.flat then
            hall(win, fl, mv)
            if not win.hall then
                local face = win.face or "right"
                local d    = win.depth or fl.depth
                local m    = Modules.model(win.dae or fl.dae or "")
                if fl.at then
                    if win.sink and m and modAt(cfg, "doors", face) then
                        win.depth = math.max(limits.depth[1], d or 0.0, win.sink + math.max(m.hi.y, 0.0) + (fl.wallGap or limits.wallGap[3]))
                    end
                elseif modAt(cfg, "windows", face) and ((win.sink and not d) or (d and m)) then
                    win.depth = math.max(limits.depth[1], d or 0.0, (win.sink or sink[face]) + back)
                end
            end
        end
        return win
    end
    local function add(a, b, fl, fi, face)
        local legacy     = slotKey(slots, fi, face or "both")
        local read, slot = legacy, legacy
        if not fl.at then
            local pos  = (face == "right" or face == "left") and interp(trackOf(face).s, trackOf(face).l, (a + b) / 2.0) or (a + b) / 2.0
            read, slot = findKey({fl.moves or {}}, face or "both", pos, legacy, math.min(0.5, 0.45 * (fl.width + fl.gap)))
        end
        local mv       = fitted(cfg, fl, fl.moves and fl.moves[read], face)
        local win, why = nil, nil
        if mv and (mv.s or mv.z) then win = make(a + (mv.s or 0.0), b + (mv.s or 0.0), fl, fi, face, mv, mv) end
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
        p.wins[#p.wins + 1] = finish(win, fl, mv, read, slot, legacy)
    end
    for fi, fl in ipairs(cfg.floors) do
        local onSide = not fl.face or fl.face == "right" or fl.face == "left"
        local function open(f) return fc[f] and (fl.at ~= nil or not cfg.off[f]) end
        local u0, u1 = rowRange(fl, dS, L - dE, cfg.margin)
        if onSide and fl.dae then
            for _, f in ipairs({"right", "left"}) do
                if open(f) and (not fl.face or fl.face == f) then
                    tracks[f]    = tracks[f] or faceTrack(path, w, h, tan, s, (f == "right") and -1 or 1)
                    local t      = tracks[f]
                    local l0, l1 = interp(t.s, t.l, u0), interp(t.s, t.l, u1)
                    for _, ab in ipairs(rowSpans(fl, l0, l1)) do
                        local a, b = chord(t, interp(t.l, t.s, l0 + (ab[1] + ab[2]) / 2.0), fl.width)
                        add(a, b, fl, fi, f)
                    end
                end
            end
        elseif onSide and (open("right") or open("left")) then
            local face = fl.face or (fc.left and not open("left") and "right") or (fc.right and not open("right") and "left") or nil
            if fl.kind == "niche" and not face then face = open("right") and "right" or "left" end
            local spans = rowSpans(fl, u0, u1)
            if #spans == 0 then miss(p, fi, "no room") end
            for _, ab in ipairs(spans) do add(u0 + ab[1], u0 + ab[2], fl, fi, face) end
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
                push(q, wd, hd, tv, false, u)
            end
            e = e + 1
        end
        while e <= #events and events[e] <= s[i] + snapTol do e = e + 1 end
        push(path[i], w[i], h[i], tan[i], gateAt and gateAt[i], s[i])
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
    local banded = false
    for _, f in ipairs(cfg.floors) do
        if f.wall and not f.at then banded = true end
    end
    local any = banded
    for _, k in ipairs(faceKeys) do
        if cfg.walls[k] then any = true end
    end
    return banded, any
end

local function bands(cfg)
    local fl, was = {}, {}
    for i, f in ipairs(cfg.floors) do
        if not f.at then fl[#fl + 1], was[f] = f, i end
    end
    table.sort(fl, function(a, b)
        if a.sill ~= b.sill then return a.sill < b.sill end
        return was[a] < was[b]
    end)
    local out, prev = {}, -math.huge
    for k = 1, #fl - 1 do
        local v = math.max(prev, (fl[k].sill + fl[k].height + fl[k + 1].sill) / 2.0)
        out[k]  = v
        prev    = v
    end
    return fl, out
end

local function lerpItem(x, y, t)
    return {p = x.p + (y.p - x.p) * t, k = x.k, a = x.a + (y.a - x.a) * t, b = x.b + (y.b - x.b) * t, r = x.r + (y.r - x.r) * t}
end

local function cut(items, level, keepAbove)
    local out, n = {}, #items
    for i = 1, n do
        local A, B = items[i], items[i % n + 1]
        local inA  = keepAbove and (A.r >= level) or (not keepAbove and A.r <= level)
        local inB  = keepAbove and (B.r >= level) or (not keepAbove and B.r <= level)
        if inA then out[#out + 1] = A end
        if inA ~= inB then
            local lo, hi = A, B
            if B.r < A.r then lo, hi = B, A end
            out[#out + 1] = lerpItem(lo, hi, (level - lo.r) / (hi.r - lo.r))
        end
    end
    return out
end

local function uvOf(U, it)
    if it.k == "c" then return U.capCurbUV(it.a, 0.0, it.b) end
    return {U.curbU(it.a), U.curbFaceV(it.b)}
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
    local faceKey = p.useOverrides and p.cfg.walls[face] or nil
    if plain or not (p.useOverrides and p.banded) then
        emitKey(faceKey, items)
        return
    end
    local fl = p.floorsSorted
    for k = 1, #fl do
        local piece = items
        if k > 1 then piece = cut(piece, p.bounds[k - 1], true) end
        if k < #fl and #piece >= 3 then piece = cut(piece, p.bounds[k], false) end
        emitKey(fl[k].wall or faceKey, piece)
    end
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
    local top = math.huge
    for ci = 1, nc do top = math.min(top, st.top[ci].z - O.z) end
    return {O = O, u = C.horiz(d), w = vec3(d.x, d.y, 0):length(), top = top, s = st.s, i = i}
end

local function frameLerp(A, B, t)
    return {O = A.O + (B.O - A.O) * t, u = C.horiz(A.u + (B.u - A.u) * t), w = A.w + (B.w - A.w) * t,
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
    return vec3(fr.O.x + fr.u.x * x, fr.O.y + fr.u.y * x, z)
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
    return {O = from.O, u = from.u, w = from.w, s = from.s, ds = (face == "start") and t or -t, t = t}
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
        if fl.park and isEnd(fl.face) then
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

local function tunnels(p, stations, ctx)
    local nc, np, cfg = ctx.nc, ctx.np, p.cfg
    local rows        = {}
    for fi, fl in ipairs(cfg.floors) do
        if fl.face == "start" or fl.face == "end" then rows[#rows + 1] = fi end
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

local function sides(p, stations, ctx)
    if not p then return nil end
    local nc, np, cfg = ctx.nc, ctx.np, p.cfg
    local banded, any = overrides(cfg)
    local gated       = false
    for i = 1, np do
        if ctx.gateAt and ctx.gateAt[i] then gated = true end
    end
    p.useOverrides           = any and not gated
    p.banded                 = banded
    p.floorsSorted, p.bounds = bands(cfg)
    p.tun                    = cfg.plain and tunnels(p, stations, ctx) or nil
    local faceName           = {[1] = "right", [nc] = "left"}
    local function needs(c) return p.useOverrides and (banded or cfg.walls[faceName[c]] ~= nil) end
    local fR, fL = cfg.faces.right, cfg.faces.left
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
            win.through = fl.park == "through" or (not win.face and (kind == "through" or (kind == nil and ((fR and p.depth.right or 0.0) + (fL and p.depth.left or 0.0)) >= tmin - 1e-9)))
            win.cap     = (kind == "niche" or win.hall) and math.max(0.0, tmin - nicheBack) or nil
            win.depth   = win.depth or fl.depth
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
        for _, d in ipairs(kept) do
            if d.single and (d.face == faceName[c] or d.through) and win.a < d.b + winGap and d.a < win.b + winGap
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
        local near  = (win.role == "door") and openGap or winGap
        for _, d in ipairs(kept) do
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
        if room then
            win.void, win.dark, win.hall, win.open, win.tex, win.cap = true, room.dark, nil, nil, nil, nil
            win.inner                                                = room.inner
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
                if not (st.bot[c] and st.top[c]) or win.lo < st.bot[c].z + baseGap or win.hi[i] > st.top[c].z - clearance then
                    ok = false
                end
            end
        end
        if not ok then miss(p, win.floor, "too high for the wall") end
        if ok then
            for _, c in ipairs(facesOf(win)) do
                for i = win.ia, win.ib do
                    if ok and buried(stations[i].bot[c], win.lo, win.role ~= "window") then ok = false end
                end
            end
            if not ok then miss(p, win.floor, "below the ground") end
        end
        if ok and win.role ~= "park" and not win.void and not win.flat then ok = intoPark(win) end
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
                local ds   = stations[i].s - stations[i - 1].s
                local dz   = win.hi[i] - win.hi[i - 1]
                win.run[i] = win.run[i - 1] + math.sqrt(ds * ds + dz * dz)
            end
            final[#final + 1] = win
        end
    end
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
            if not win.flat then cutting[#cutting + 1] = win end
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
                                       inward = C.horiz(inA + (inB - inA) * t), face = faceName[c], slot = win.slot, read = win.read, legacy = win.legacy, dae = win.dae, fi = win.floor,
                                       along = C.horiz(pb - pa), width = win.wide or win.view.width, height = win.view.apex - win.lo, flat = win.flat, sink = win.sink}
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
    local function item(i, c, z, q, da, db)
        local st = stations[i]
        return {p = q or faceP(st, c, z), k = "f", a = st.s + (da or 0.0), b = depthFromTop(st, c, z) + (db or 0.0), r = z - base(i)}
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
    local F      = p.frames
    local G      = {frameAtS(F, t.sa)}
    for _, fr in ipairs(F) do
        if fr.s > t.sa + 1e-6 and fr.s < t.sb - 1e-6 then G[#G + 1] = fr end
    end
    G[#G + 1]    = frameAtS(F, t.sb)
    local R, per = ringOf(t)
    local n, nx  = #R, #t.xs
    local up     = vec3(0, 0, 1)
    local function at(fr, x, z, b) return {p = mapPt(fr, x, fr.O.z + z), k = "f", a = fr.s, b = b, r = z} end
    local walls  = {[nx] = {side = "left", x = t.x1, top = t.top1, b0 = per[nx], dir = 1.0, want = -1.0},
                    [n]  = {side = "right", x = t.x0, top = t.top0, b0 = per[n] + (t.top0 - t.zlo), dir = -1.0, want = 1.0}}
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
    local function wallItem(wl, fr, z)
        local zr = z - fr.O.z
        return {p = mapPt(fr, wl.x, z), k = "f", a = fr.s, b = wl.b0 + wl.dir * (zr - t.zlo), r = zr}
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
                        zipper(ca, cb, function(a, b, d) put(p, ctx, key, {a, b, d}, want) end)
                    end
                end
            else
                local a, b   = R[k], R[k % n + 1]
                local dx, dz = b.x - a.x, b.z - a.z
                local len    = math.sqrt(dx * dx + dz * dz)
                if len > 1e-9 then
                    local want = A.u * (-dz / len) + up * (dx / len)
                    put(p, ctx, key, {at(A, a.x, a.z, per[k]), at(A, b.x, b.z, per[k + 1]), at(B, b.x, b.z, per[k + 1]), at(B, a.x, a.z, per[k])}, want)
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
    end
    return true
end

local function endFace(p, stations, ctx, idx, sign)
    if not p then return false end
    if p.cfg.plain then return plainEnd(p, stations, ctx, idx, sign) end
    local key   = (idx == 1) and "start" or "end"
    local needs = p.useOverrides and (p.banded or p.cfg.walls[key] ~= nil)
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
        if (not fl.face or fl.face == key) and (fl.at or not cfg.off[key]) and not fl.park then rows[#rows + 1] = {fi = fi, fl = fl} end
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
        for _, c in ipairs(cfg.skip and cfg.skip[key] or {}) do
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
        for _, x in ipairs(xs) do
            if ok and buried(O + sideU * x, win.lo, fl.at ~= nil) then ok, why = false, "below the ground" end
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
    for _, rw in ipairs(rows) do
        local fi, fl = rw.fi, rw.fl
        local u0, u1 = rowRange(fl, 0.0, xMax, cfg.margin)
        for _, ab in ipairs(rowSpans(fl, u0, u1)) do
            local slot   = slotKey(slots, fi, key)
            local read   = slot
            local legacy = slot
            if not fl.at then read, slot = findKey({fl.moves or {}}, key, u0 + (ab[1] + ab[2]) / 2.0, slot, math.min(0.5, 0.45 * (fl.width + fl.gap))) end
            local mv     = fitted(cfg, fl, fl.moves and fl.moves[read], key)
            local flat   = Modules.flat((mv and mv.dae) or fl.dae) or nil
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
    accepted = fits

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

local function voids(p, stations, ctx)
    if not p or p.cfg.plain then return end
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
                    local din       = {e[2][1] - e[1][1], e[2][2] - e[1][2]}
                    local nk        = vk(e[2][1], e[2][2])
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
                        h.used      = true
                        local hr    = {}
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

local function report(ids, p, sig)
    local r = {sig = sig, miss = {}, touch = p and p.touch or {}}
    for fi, why in pairs(p and p.miss or {}) do
        if p.cfg.plain or not (p.hit and p.hit[fi]) then r.miss[fi] = why end
    end
    for _, id in ipairs(ids) do reports[id] = r end
end

local function reportOf(id)
    return reports[id]
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.allKeys   = allKeys
M.modLimits = modLimits
M.modOf     = modOf
M.modAt     = modAt
M.faceP     = faceP
M.modValue  = modValue
M.roofOf    = roofOf
M.newMods   = newMods
M.cleanMod  = cleanMod
M.isEnd     = isEnd
M.faceKeys  = faceKeys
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
M.rowSpans  = rowSpans
M.triFill   = triangulate
M.rowSize   = rowSize
M.sides     = sides
M.endFace   = endFace
M.voids     = voids
M.report    = report
M.reportOf  = reportOf

return M
