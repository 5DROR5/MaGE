-- =============================================================================
-- MaGE - the objects of the create tool: a deck on columns from a rectangle or an outline, stairs between two points, a shape from its middle
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")
local S = require("editor/mage/modules/Shapes")
local U = require("editor/mage/modules/ObjSession")
local T = require("editor/mage/modules/Structs")

local sameAt   = 0.05
local areaMost = 4000.0

M.deckOpt  = {shape = "rect", h = 6.0, t = 1.0, legs = true, rail = false, style = "metal"}
M.stairOpt = {w = 2.0, h = 3.0, by = "points", layout = "straight", rail = true}

local function freeName(base)
    local taken = {}
    for _, o in ipairs(S.mapList()) do taken[o.name] = true end
    local k, nm = 1, base
    while taken[nm] do
        k  = k + 1
        nm = base .. " " .. k
    end
    return nm
end

local function place(obj, at, keep)
    U.open(obj, nil, at)
    if not keep then return U.done(true) end
    U.state.dirty = true
    return obj.id
end

M.stations = T.stations

M.rectOf = function(a, b, c)
    local ab = C.flat(b - a)
    local L  = ab:length()
    if L < sameAt then return nil end
    local u = ab / L
    local n = vec3(-u.y, u.x, 0)
    local d = C.flat(c - a):dot(n)
    if math.abs(d) < sameAt then return nil end
    return {a, b, b + n * d, a + n * d}
end

M.restyle = function(p, id)
    local look, canopy = T.stationLook(id, p.rings[2].h)
    p.tex, p.station   = look or {}, canopy
end

M.styleNow = function(p)
    for _, st in ipairs(T.stations()) do
        if st.canopy == p.station then return st.id end
    end
    return nil
end

M.deck = function(pts, opts, name, keep)
    U.release()
    local list = {}
    for _, q in ipairs(pts) do
        if #list == 0 or C.flat(q - list[#list]):length() > sameAt then list[#list + 1] = q end
    end
    if #list > 2 and C.flat(list[#list] - list[1]):length() <= sameAt then list[#list] = nil end
    if #list < 3 then return nil, "the deck needs three corners at least" end
    local at   = list[1]
    local ring = {}
    for i, q in ipairs(list) do ring[i] = vec3(q.x - at.x, q.y - at.y, 0) end
    local area = C.ringArea(ring)
    if math.abs(area) < 0.1 then return nil, "too small for a deck" end
    if math.abs(area) > areaMost then return nil, "too big for one deck: draw it in parts" end
    local u   = ring[2]:normalized()
    local v   = vec3(-u.y, u.x, 0)
    local loc = {}
    for i, q in ipairs(ring) do loc[i] = {q:dot(u), q:dot(v)} end
    local p  = S.newBody({x = 0, y = 0, z = opts.h - opts.t}, {x = u.x, y = u.y, z = 0}, {x = v.x, y = v.y, z = 0}, loc, nil, opts.t)
    p.ground = false
    if opts.style then M.restyle(p, opts.style) end
    if opts.legs then p.legs = S.deckLegs(opts.h - opts.t) end
    if opts.rail then
        local sides = {}
        for i = 1, #loc do sides[tostring(i)] = true end
        p.railing = S.cleanRailing({h = 1.0, gap = 1.5, post = 0.06, mids = 2, sides = sides}, #loc)
    end
    local obj  = S.newObject(freeName(name or "deck"))
    obj.pieces = {p}
    local id   = place(obj, at, keep)
    if not id then return nil, "the deck could not be built here" end
    return id
end

M.shapeOpt = {form = "round", sides = 6, ratio = 0.6, hLeast = 0.05}

M.shapeRing = function(base)
    local k   = (base.form == "ellipse") and base.depth / base.size or 1.0
    local out = {}
    for i, q in ipairs(S.outlineOf(S.setBase({rings = {}}, base))) do out[i] = {q[1], q[2] * k} end
    return out
end

M.shape = function(at, dir, base, h, name)
    U.release()
    local u    = C.flat(dir)
    u          = (u:length() > sameAt) and u:normalized() or vec3(1, 0, 0)
    local p    = S.setBase(S.newBody({x = 0, y = 0, z = 0}, {x = u.x, y = u.y, z = 0}, {x = -u.y, y = u.x, z = 0}, {}, nil, h), base)
    local obj  = S.newObject(freeName(name or "shape"))
    obj.pieces = {p}
    return place(obj, at, true)
end

M.stairs = function(a, b, opts, name, keep)
    U.release()
    local p, why = S.stairsBetween({x = 0, y = 0, z = 0}, {x = b.x - a.x, y = b.y - a.y, z = b.z - a.z}, opts.w)
    if not p then return nil, why end
    p.layout   = (opts.layout ~= "straight") and opts.layout or nil
    p.half     = p.layout and true or nil
    p.rail     = opts.rail and "both" or nil
    local obj  = S.newObject(freeName(name or "stairs"))
    obj.pieces = {p}
    local id   = place(obj, a, keep)
    if not id then return nil, "the stairs could not be built here" end
    return id, why
end

return M
