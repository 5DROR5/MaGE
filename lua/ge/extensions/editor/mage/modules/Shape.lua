-- =============================================================================
-- MaGE - walls from ready shapes
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local Store = require("editor/mage/modules/Store")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local circleSeg = 24
local tol       = 1e-6

local order = {"circle", "ellipse", "rectangle", "polygon", "line"}

local defaults = {
    kind   = "line",
    radius = 10.0,
    sizeX  = 20.0,
    sizeY  = 12.0,
    sides  = 6,
    len1   = 10.0,
    len2   = 10.0,
    angle  = 90.0,
    round  = true,
    arc    = 360.0,
    turn   = 0.0,
    width  = 1.0,
    height = 4.0,
}

local sizes = {line = {width = 1.0, height = 3.0}}

local function sizeOf(kind)
    local own = sizes[kind]
    return own and own.width or defaults.width, own and own.height or defaults.height
end

local limits = {
    radius = {1.0, 500.0},
    sizeX  = {1.0, 1000.0},
    sizeY  = {1.0, 1000.0},
    sides  = {2, 12},
    len1   = {0.5, 1000.0},
    len2   = {0.5, 1000.0},
    angle  = {5.0, 180.0},
    arc    = {1.0, 360.0},
    turn   = {-360.0, 360.0},
    width  = {0.1, 20.0},
    height = {0.2, 50.0},
}

local fieldsOf = {
    circle    = {"radius"},
    ellipse   = {"sizeX", "sizeY"},
    rectangle = {"sizeX", "sizeY"},
    polygon   = {"sides", "radius"},
    line      = {},
}

local function fieldsFor(o)
    if o.kind == "polygon" and round(o.sides) == 2 then return {"sides", "len1", "len2", "angle"} end
    return fieldsOf[o.kind]
end

-- =============================================================================
-- OUTLINE
-- =============================================================================

local function rotate(x, y, a)
    local c, s = math.cos(a), math.sin(a)
    return {x * c - y * s, x * s + y * c}
end

local function corners(o, turn)
    if o.kind == "rectangle" then
        local a, b = o.sizeX / 2.0, o.sizeY / 2.0
        local out  = {}
        for _, q in ipairs({{a, -b}, {a, b}, {-a, b}, {-a, -b}}) do out[#out + 1] = rotate(q[1], q[2], turn) end
        return out
    end
    local n   = round(o.sides)
    local out = {}
    for k = 0, n - 1 do
        local a = turn + (k / n) * 2.0 * math.pi
        if n == 4 then a = a + math.pi / 4.0 end
        out[#out + 1] = {math.cos(a) * o.radius, math.sin(a) * o.radius}
    end
    return out
end

local function walkSides(pts, frac)
    local n, total = #pts, 0.0
    local lens     = {}
    for k = 1, n do
        local a, b = pts[k], pts[k % n + 1]
        lens[k]    = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        total      = total + lens[k]
    end
    local left  = total * frac
    local sides = {}
    for k = 1, n do
        if left <= tol then break end
        local a, b = pts[k], pts[k % n + 1]
        local t    = math.min(1.0, left / lens[k])
        sides[#sides + 1] = {a, {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t}}
        left = left - lens[k]
    end
    return sides
end

local function arc(o, frac, turn)
    local rx, ry = o.radius, o.radius
    if o.kind == "ellipse" then rx, ry = o.sizeX / 2.0, o.sizeY / 2.0 end
    local seg = math.max(2, round(circleSeg * frac))
    local pts = {}
    for k = 0, seg do
        local a       = (k / seg) * frac * 2.0 * math.pi
        pts[#pts + 1] = rotate(math.cos(a) * rx, math.sin(a) * ry, turn)
    end
    if frac >= 1.0 - tol then pts[#pts] = {pts[1][1], pts[1][2]} end
    return {pts}
end

local function outline(o)
    if o.kind == "line" then
        local pts = o.pts or {}
        if o.round or #pts < 3 then return {pts} end
        local out = {}
        for i = 1, #pts - 1 do out[#out + 1] = {pts[i], pts[i + 1]} end
        return out
    end
    local turn = math.rad(o.turn)
    if o.kind == "polygon" and round(o.sides) == 2 then
        local a = rotate(o.len1, 0.0, turn)
        local b = rotate(o.len2 * math.cos(math.rad(o.angle)), o.len2 * math.sin(math.rad(o.angle)), turn)
        return {{a, {0.0, 0.0}}, {{0.0, 0.0}, b}}
    end
    local frac = math.max(limits.arc[1], math.min(limits.arc[2], o.arc)) / 360.0
    if o.kind == "circle" or o.kind == "ellipse" then return arc(o, frac, turn) end
    return walkSides(corners(o, turn), frac)
end

local function chain(o)
    local lines = outline(o)
    if o.kind == "circle" or o.kind == "ellipse" or (o.kind == "line" and #lines == 1) then return lines[1] end
    local pts = {lines[1][1]}
    for _, l in ipairs(lines) do pts[#pts + 1] = l[2] end
    return pts
end

local function sides(pts, w)
    local n        = #pts
    local closed   = n > 2 and math.abs(pts[1][1] - pts[n][1]) < tol and math.abs(pts[1][2] - pts[n][2]) < tol
    local out, inn = {}, {}
    local function normal(a, b)
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local l      = math.sqrt(dx * dx + dy * dy)
        if l < tol then return nil end
        return {dy / l, -dx / l}
    end
    for i = 1, n do
        local prev   = (i > 1) and pts[i - 1] or (closed and pts[n - 1]) or nil
        local nxt    = (i < n) and pts[i + 1] or (closed and pts[2]) or nil
        local a      = prev and normal(prev, pts[i])
        local b      = nxt and normal(pts[i], nxt)
        a, b         = a or b or {0.0, 0.0}, b or a or {0.0, 0.0}
        local mx, my = a[1] + b[1], a[2] + b[2]
        local ml     = math.sqrt(mx * mx + my * my)
        local k      = (ml > tol) and (w / 2.0) / math.max(0.2, (mx * a[1] + my * a[2]) / ml) / ml or 0.0
        out[i] = {pts[i][1] + mx * k, pts[i][2] + my * k, pts[i][3]}
        inn[i] = {pts[i][1] - mx * k, pts[i][2] - my * k, pts[i][3]}
    end
    return out, inn, closed
end

local function frame(at, o)
    local pts            = chain(o)
    local out, inn, shut = sides(pts, o.width)
    local lo, hi         = at.z, at.z + o.height
    local lines          = {}
    local round          = o.kind == "circle" or o.kind == "ellipse" or (o.kind == "line" and o.round == true)
    if #pts < 2 then return lines end
    local function P(q, z) return vec3(at.x + q[1], at.y + q[2], z + (q[3] or 0.0)) end
    for _, ring in ipairs({out, inn}) do
        for i = 1, #ring - 1 do
            lines[#lines + 1] = {P(ring[i], lo), P(ring[i + 1], lo)}
            lines[#lines + 1] = {P(ring[i], hi), P(ring[i + 1], hi)}
        end
        local last = shut and #ring - 1 or #ring
        for i = 1, last do
            if not round or i == 1 or i == #ring or (i - 1) % 6 == 0 then lines[#lines + 1] = {P(ring[i], lo), P(ring[i], hi)} end
        end
    end
    if not shut then
        for _, i in ipairs({1, #pts}) do
            lines[#lines + 1] = {P(out[i], lo), P(inn[i], lo)}
            lines[#lines + 1] = {P(out[i], hi), P(inn[i], hi)}
        end
    end
    return lines
end

-- =============================================================================
-- CREATING
-- =============================================================================

local function spawn(d)
    local nodes, dyn = {}, {}
    for i, n in ipairs(d.nodes) do nodes[i] = {n[1], n[2], n[3], n[4], n[5], n[6], n[7], n[8], n[9]} end
    for k, v in pairs(d.dyn) do dyn[k] = v end
    d.id  = Store.putLine({nodes = nodes, dyn = dyn, pid = d.pid}, d.id)
    d.pid = Store.unit(d.id).pid
end

local function unspawn(d)
    Store.take(d.id)
end

local function create(at, o, dyn, onGround)
    local z     = (onGround and at.z or C.groundBelow(at)) + o.height
    local sharp = (o.kind == "line") and not o.round or (o.kind ~= "circle" and o.kind ~= "ellipse")
    local d     = {nodes = {}, dyn = dyn}
    for _, q in ipairs(chain(o)) do
        d.nodes[#d.nodes + 1] = {at.x + q[1], at.y + q[2], z + (q[3] or 0.0), o.width, o.height, 0.0, 0.0, 1.0, sharp and 1 or nil}
    end
    C.transaction("MageShape", function() editor.history:commitAction("MageShapeWall", d, unspawn, spawn) end)
    return {d.id}
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults  = defaults
M.sizeOf    = sizeOf
M.limits    = limits
M.order     = order
M.fieldsOf  = fieldsOf
M.fieldsFor = fieldsFor
M.outline   = outline
M.frame     = frame
M.create    = create

return M
