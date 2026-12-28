-- =============================================================================
-- MaGE - after the ground changed: buildings move with the ground they stand on, street items and objects on the ground follow it
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")
local B = require("editor/mage/modules/Building")

local tol    = 0.03
local stand  = 1.5
local sunk   = 0.5
local street = "mage_street_"
local wire   = "mage_street_wire"

local base = {seats = {}, items = {}, objs = {}}
local memo = {}

local function terrain(x, y)
    local t = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if t and t > -1e6 then return t end
    return nil
end

local function footKey(poly)
    local out = {}
    for i, q in ipairs(poly) do out[i] = string.format("%.2f,%.2f", q.x, q.y) end
    return table.concat(out, ";")
end

-- =============================================================================
-- BUILDINGS
-- =============================================================================

local function seats(stamp)
    local Store = require("editor/mage/modules/Store")
    local ch    = memo.out and stamp and memo.token == stamp.token and memo.dug == stamp.dug and memo.ground == stamp.ground and Store.since(memo.mark)
    local redo  = nil
    if ch then
        redo = {}
        for id in pairs(ch) do
            local home = B.homeOf(id)
            if home then redo[home] = true end
        end
    end
    local mark       = Store.changes()
    local out, fresh = {}, {}
    for _, b in ipairs(B.blocks()) do
        local d   = B.peek(b.home)
        local was = d and d.key and redo and not redo[b.home] and memo.homes[b.home] == d.key and memo.out[d.key]
        if was then
            out[d.key] = was
        elseif d and d.key then
            local f = B.footprint(b.root)
            local g = f and f.poly and #f.poly >= 3 and B.groundHigh(b.root)
            if g then
                local e = out[d.key] or {root = b.home, foot = {}, g = -math.huge}
                e.foot[#e.foot + 1] = footKey(f.poly)
                e.g                 = math.max(e.g, g)
                out[d.key]          = e
                fresh[d.key]        = e
            end
        end
    end
    for _, e in pairs(fresh) do
        table.sort(e.foot)
        e.foot = table.concat(e.foot, "|")
    end
    local homes = {}
    for key, e in pairs(out) do homes[e.root] = key end
    memo = stamp and {out = out, homes = homes, mark = mark, token = stamp.token, dug = stamp.dug, ground = stamp.ground} or {}
    return out
end

local function reseat(stamp)
    local now, moves = seats(stamp), {}
    for key, e in pairs(now) do
        local was = base.seats[key]
        if was and was.foot == e.foot and math.abs(e.g - was.g) > tol then moves[#moves + 1] = {root = e.root, dz = e.g - was.g} end
    end
    if #moves > 0 then
        C.transaction("MageGroundSeat", function()
            for _, m in ipairs(moves) do B.liftBy(B.group(m.root), m.dz) end
        end)
    end
    base.seats = {}
    for key, e in pairs(now) do base.seats[key] = {foot = e.foot, g = e.g} end
    return #moves
end

-- =============================================================================
-- STREET ITEMS
-- =============================================================================

local function items(field)
    local out = {}
    for _, nm in ipairs(scenetree.findClassObjects("TSStatic") or {}) do
        if nm:startswith(street) and not nm:startswith(wire) then
            local o = scenetree.findObject(nm)
            local p = o and o:getPosition()
            if p then out[#out + 1] = {name = nm, x = p.x, y = p.y, z = p.z, tag = C.objDyn(o, field)} end
        end
    end
    return out
end

local function place(list)
    for _, e in ipairs(list) do
        local o = scenetree.findObject(e[1])
        if o then
            local p = o:getPosition()
            o:setPosition(vec3(p.x, p.y, e[2]))
        end
    end
end

local function follow(field)
    local go, back = {}, {}
    for _, e in ipairs(items(field)) do
        local t   = terrain(e.x, e.y)
        local was = base.items[e.name]
        if t and was and math.abs(was.x - e.x) < 0.01 and math.abs(was.y - e.y) < 0.01 and math.abs(t - was.t) > tol and e.z - was.t < stand and e.z > was.t - sunk then
            go[#go + 1], back[#back + 1] = {e.name, e.z + t - was.t}, {e.name, e.z}
            was.t                        = t
        end
    end
    if #go > 0 then
        editor.history:commitAction("MageGroundItems", {go = go, back = back}, function(d) place(d.back) end, function(d) place(d.go) end)
    end
    return #go
end

local function itemBase(field)
    local now = {}
    for _, e in ipairs(items(field)) do
        local was = base.items[e.name]
        if was and math.abs(was.x - e.x) < 0.01 and math.abs(was.y - e.y) < 0.01 then
            now[e.name] = was
        else
            local t = terrain(e.x, e.y)
            if t then now[e.name] = {x = e.x, y = e.y, t = t} end
        end
    end
    base.items = now
end

-- =============================================================================
-- STORE
-- =============================================================================

local function dump()
    local out = {seats = {}, items = {}, objs = base.objs}
    for k, v in pairs(base.seats) do out.seats[k] = {v.foot, C.roundTo(v.g, 1000)} end
    for k, v in pairs(base.items) do out.items[k] = {C.roundTo(v.x, 1000), C.roundTo(v.y, 1000), C.roundTo(v.t, 1000)} end
    return out
end

local function load(d)
    memo = {}
    base = {seats = {}, items = {}, objs = {}}
    if type(d) ~= "table" then return end
    for k, v in pairs(type(d.seats) == "table" and d.seats or {}) do
        if type(v) == "table" and type(v[1]) == "string" and tonumber(v[2]) then base.seats[k] = {foot = v[1], g = tonumber(v[2])} end
    end
    for k, v in pairs(type(d.items) == "table" and d.items or {}) do
        if type(v) == "table" and tonumber(v[1]) and tonumber(v[2]) and tonumber(v[3]) then base.items[k] = {x = tonumber(v[1]), y = tonumber(v[2]), t = tonumber(v[3])} end
    end
    for k, v in pairs(type(d.objs) == "table" and d.objs or {}) do
        if type(v) == "table" and type(v.k) == "string" and type(v.sig) == "string" then base.objs[k] = {k = v.k, sig = v.sig} end
    end
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.reseat   = reseat
M.follow   = follow
M.itemBase = itemBase
M.objs     = function() return base.objs end
M.dump = dump
M.load = load

return M
