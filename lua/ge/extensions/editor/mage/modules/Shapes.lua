-- =============================================================================
-- MaGE - objects: pieces drawn in the world, pushed up, turned and repeated
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C        = require("editor/mage/core/Common")
local Window   = require("editor/mage/core/Window")
local Texture  = require("editor/mage/core/Texture")
local Settings = require("editor/mage/config/Settings")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local libFile    = "/settings/mage/shapes.json"
local mapName    = "art/shapes/mage/mage_objects.json"
local dirName    = "art/shapes/mage/objects/"
local oldDir     = "/art/shapes/mage/objects/"
local defTex     = "@m_stucco_white_bat"
local checkMat   = "mage_check"
local tiny       = 1e-9
local creaseCos  = math.cos(math.rad(40))
local segStep    = 0.12
local segLeast   = 12
local segMost    = 64
local lowStep    = 0.4
local barStep    = 0.03
local barSides   = {6, 16}
local roundOf    = {share = 0.04, least = 0.004, most = 0.03, stepLen = 0.012, cornerLeast = 3, edgeLeast = 2, stepsMost = 12}
local slopeCuts  = 10
local liftLeast  = 1e-4
local triWarn    = 5000
local triBad     = 20000
local vertCap    = 60000
local cellBudget = 25000
local hitBlock   = 64
local hitPad     = 1e-3
local lodLeast   = 600
local maxOf      = {pieces = 64, pts = 256, rings = 64, rep = 500, path = 256}
local stepRise   = 0.17
local woodTex    = "@mage_wood"
local metalTex   = "@mage_metal"
local stairOf    = {thick = 0.2, gap = 0.1, rule = 0.63, tread = {0.22, 0.35}, postGap = 1.2, railIn = 0.01,
                    wood   = {beam = 0.06, beamH = 0.28, plate = 0.045, post = 0.1}, metal = {beam = 0.012, beamH = 0.22, plate = 0.02, post = 0.08},
                    railOf = {solid = {h = 0.9, r = 0.025, post = 0.02}, slope = {h = 0.9, r = 0.025, post = 0.02}, wood = {h = 0.9, r = 0.035, post = 0.04, mid = true},
                              metal = {h = 0.95, r = 0.02, post = 0.015, mid = true}}}
local legOf   = {gap = 2.5, inset = 0.3, deck = {lay = "mid", gap = 8.0, inset = 1.0, form = "square", size = 0.6, down = "ground"}, size = 0.2, len = 1.0, beam = 0.15, beamH = 1.5, beamSides = 12, most = 400, sides = {12, 6}}
local legEnum = {lay = {grid = true, rows = true, edge = true, corners = true, hand = true, mid = true}, keep = {gap = true, count = true},
                 form = {round = true, square = true, ellipse = true, rect = true, poly = true}, down = {ground = true, fixed = true}}
local secOf     = {sides = 6, sidesMost = 24, least = 0.004, most = 10.0}
local baseOf    = {least = 0.1, most = 500.0, size = 20.0, depth = 12.0, step = 0.25}
local baseForms = {round = true, ellipse = true, rect = true, poly = true}
local railOf    = {wall = 0.1, wallSink = 0.05, h = 1.0, gap = 1.5, post = 0.06, mids = 1, bar = 0.12, low = 0.1, gapW = 1.2, gapsMost = 16, gapReach = 0.6, runLeast = 0.05, sink = 0.2, dropsMost = 2000,
                   linesMost = 24, linePts = 32, lineStep = 0.25, lineR = 0.03, least = 0.03}
local stairEnum = {style = {solid = true, slope = true, wood = true, metal = true}, layout = {straight = true, u = true, l = true},
                   rail = {none = true, left = true, right = true, both = true}}
local sidesMost    = 256
local faceKeys     = {"side", "top", "bottom", "inner", "tread", "riser", "frame", "rail", "legs", "beams"}
local partKeys     = {"trim", "stripe", "brand", "sign", "plastic", "glow", "plaque"}
local stationKinds = {plain = true, tyrannos = true, trilobite = true}
local kinds        = {body = true, bar = true, steps = true}
local repKinds     = {line = true, edge = true, around = true}
local cols         = {none = true, box = true, full = true}
local zeroKeys     = {x = {start = true, middle = true, ["end"] = true}, y = {back = true, middle = true, front = true}, z = {bottom = true, middle = true, top = true}}
local zeroDef      = {x = "middle", y = "middle", z = "bottom"}

function stairOf.treadFor(rise)
    return math.max(stairOf.tread[1], math.min(stairOf.tread[2], stairOf.rule - 2.0 * rise))
end

function stairOf.bevel(rise, run)
    local pf = Settings.curbProfiles.walk
    local ch = math.min(pf.exposed, rise)
    return ch, math.min(math.tan(math.rad(pf.angle)) * ch, run * 0.5)
end

-- =============================================================================
-- STATE
-- =============================================================================

local lib    = nil
local mapNow = nil

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function V(t)
    return vec3(t.x or t[1] or 0.0, t.y or t[2] or 0.0, t.z or t[3] or 0.0)
end

local function plain(v)
    return {x = v.x, y = v.y, z = v.z}
end

local function newId()
    return string.format("%x%04x", os.time(), math.random(0, 0xffff))
end

local function num(v, lo, hi, def)
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return def end
    return math.max(lo, math.min(hi, n))
end

local function texOk(v)
    return type(v) == "string" and v:match("^@[%w_%-%.]+[;%w_%-%.,]*$") ~= nil
end

local function path2(pts, bulges, step, sides)
    local out, hard = {}, {}
    local n         = #pts
    for i = 1, n do
        local a, b = pts[i], pts[i % n + 1]
        out[#out + 1] = {a[1], a[2]}
        hard[#out]    = true
        local bulge  = bulges and bulges[i] or 0.0
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local c      = math.sqrt(dx * dx + dy * dy)
        if math.abs(bulge) > 1e-4 and c > 1e-6 then
            local sag   = bulge * c
            local r     = (c * c / 4.0 + sag * sag) / (2.0 * math.abs(sag))
            local sgn   = (sag > 0) and 1.0 or -1.0
            local nx    = dy / c * sgn
            local ny    = -dx / c * sgn
            local cx    = (a[1] + b[1]) / 2.0 - nx * (r - math.abs(sag))
            local cy    = (a[2] + b[2]) / 2.0 - ny * (r - math.abs(sag))
            local a0    = math.atan2(a[2] - cy, a[1] - cx)
            local sweep = 4.0 * math.atan(2.0 * math.abs(bulge)) * sgn
            local full  = sides or math.max(segLeast, math.min(segMost, math.ceil(2.0 * math.pi * r / step)))
            local k     = math.max(2, math.ceil(full * math.abs(sweep) / (2.0 * math.pi)))
            for j = 1, k - 1 do
                local t = a0 + sweep * j / k
                out[#out + 1] = {cx + r * math.cos(t), cy + r * math.sin(t)}
            end
        end
    end
    return out, hard
end

local function area2(p)
    local a = 0.0
    for i = 1, #p do
        local q, r = p[i], p[i % #p + 1]
        a          = a + q[1] * r[2] - r[1] * q[2]
    end
    return a / 2.0
end

local function centroid(p)
    local x, y = 0.0, 0.0
    for _, q in ipairs(p) do x, y = x + q[1], y + q[2] end
    return x / math.max(1, #p), y / math.max(1, #p)
end

local function inset(p, d)
    if math.abs(d) < tiny then return p end
    local list = {}
    for i, q in ipairs(p) do list[i] = vec3(q[1], q[2], 0) end
    local out = {}
    for i, q in ipairs(C.ringInset(list, d)) do out[i] = {q.x, q.y} end
    return out
end

local function inside2(poly, q)
    local c, j = false, #poly
    for i = 1, #poly do
        local a, b = poly[i], poly[j]
        if ((a[2] > q[2]) ~= (b[2] > q[2])) and (q[1] < (b[1] - a[1]) * (q[2] - a[2]) / (b[2] - a[2]) + a[1]) then c = not c end
        j = i
    end
    return c
end

local function insetFits(path, d)
    local a0 = 0.0
    for i = 1, #path do
        local p, q = path[i], path[i % #path + 1]
        a0         = a0 + p[1] * q[2] - q[1] * p[2]
    end
    local ring = inset(path, (a0 < 0) and -d or d)
    local a1   = 0.0
    for i = 1, #ring do
        local p, q = ring[i], ring[i % #ring + 1]
        a1         = a1 + p[1] * q[2] - q[1] * p[2]
        if not inside2(path, p) then return false end
    end
    if not (a0 * a1 > 0 and math.abs(a1) < math.abs(a0)) then return false end
    local P, outer, got = {}, {}, 0.0
    for i, q in ipairs(ring) do
        P[i]     = {x = q[1], z = q[2]}
        outer[i] = i
    end
    Window.triFill(P, outer, {}, function(a, b, c)
        got = got + math.abs((P[b].x - P[a].x) * (P[c].z - P[a].z) - (P[c].x - P[a].x) * (P[b].z - P[a].z))
    end)
    return math.abs(got - math.abs(a1)) < math.abs(a1) * 0.02
end

local function turnAt(p, i)
    local n       = #p
    local a, b, c = p[(i - 2) % n + 1], p[i], p[i % n + 1]
    local ux, uy  = b[1] - a[1], b[2] - a[2]
    local vx, vy  = c[1] - b[1], c[2] - b[2]
    local l       = math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
    if l < tiny then return 1.0 end
    return (ux * vx + uy * vy) / l
end

local function roundSteps(r, least)
    return math.max(least, math.min(roundOf.stepsMost, math.ceil(r / roundOf.stepLen)))
end

local function fillet(p, hard, r)
    if r < tiny then return p, hard end
    local n            = #p
    local out, outHard = {}, {}
    for i = 1, n do
        local a, b, c = p[(i - 2) % n + 1], p[i], p[i % n + 1]
        if hard[i] and turnAt(p, i) < creaseCos then
            local ux, uy = a[1] - b[1], a[2] - b[2]
            local vx, vy = c[1] - b[1], c[2] - b[2]
            local lu, lv = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
            local d      = math.min(r, lu / 3.0, lv / 3.0)
            local p1     = {b[1] + ux / lu * d, b[2] + uy / lu * d}
            local p2     = {b[1] + vx / lv * d, b[2] + vy / lv * d}
            local steps  = roundSteps(d, roundOf.cornerLeast)
            for k = 0, steps do
                local t = k / steps
                local x = (1 - t) * (1 - t) * p1[1] + 2 * (1 - t) * t * b[1] + t * t * p2[1]
                local y = (1 - t) * (1 - t) * p1[2] + 2 * (1 - t) * t * b[2] + t * t * p2[2]
                out[#out + 1] = {x, y}
            end
        else
            out[#out + 1] = {b[1], b[2]}
            outHard[#out] = hard[i]
        end
    end
    return out, outHard
end

-- =============================================================================
-- DATA
-- =============================================================================

local function cleanVec(v, def)
    if type(v) ~= "table" then return def end
    return {x = num(v.x or v[1], -1e5, 1e5, 0.0), y = num(v.y or v[2], -1e5, 1e5, 0.0), z = num(v.z or v[3], -1e5, 1e5, 0.0)}
end

local function cleanPts(list, most)
    local out = {}
    for _, q in ipairs(type(list) == "table" and list or {}) do
        local x, y = type(q) == "table" and tonumber(q[1]), type(q) == "table" and tonumber(q[2])
        if x and y and x == x and y == y and #out < most then out[#out + 1] = {x, y} end
    end
    return out
end

local function cleanTex(t)
    local out = {}
    if type(t) ~= "table" then return out end
    for _, k in ipairs(faceKeys) do
        if texOk(t[k]) then out[k] = t[k] end
    end
    for _, k in ipairs(partKeys) do
        if texOk(t[k]) then out[k] = t[k] end
    end
    for k, v in pairs(t) do
        local b = type(k) == "string" and tonumber(k:match("^b(%d+)$"))
        if b and b >= 1 and b < maxOf.rings and texOk(v) then out[k] = v end
        local sd = type(k) == "string" and tonumber(k:match("^s(%d+)$"))
        if sd and sd >= 1 and sd <= sidesMost and texOk(v) then out[k] = v end
        local rl = type(k) == "string" and tonumber(k:match("^r(%d+)$"))
        if rl and rl >= 1 and rl <= railOf.linesMost and texOk(v) then out[k] = v end
    end
    return out
end

local function cleanPath(list, most)
    local out = {}
    for _, v in ipairs(type(list) == "table" and list or {}) do
        if #out < most then out[#out + 1] = cleanVec(v, {x = 0, y = 0, z = 0}) end
    end
    return out
end

local function cleanSec(t)
    if type(t) ~= "table" or not legEnum.form[t.form] then return nil end
    return {form  = t.form, depth = (t.depth ~= nil) and num(t.depth, secOf.least, secOf.most, 0.1) or nil,
            sides = (t.sides ~= nil) and math.floor(num(t.sides, 3, secOf.sidesMost, secOf.sides)) or nil}
end

local function cleanLegs(l)
    if type(l) ~= "table" then return nil end
    local q = {lay = legEnum.lay[l.lay] and l.lay or "grid", keep = legEnum.keep[l.keep] and l.keep or "gap", gap = num(l.gap, 0.3, 100.0, legOf.gap),
               nu = math.floor(num(l.nu, 1, 100, 3)), nv = math.floor(num(l.nv, 1, 100, 2)), inset = num(l.inset, 0.0, 50.0, legOf.inset),
               form = legEnum.form[l.form] and l.form or "round", size = num(l.size, 0.02, 5.0, legOf.size), down = legEnum.down[l.down] and l.down or "ground",
               len = num(l.len, 0.05, 200.0, legOf.len), beams = l.beams == true or nil, beam = num(l.beam, 0.02, 5.0, legOf.beam)}
    if legEnum.form[l.bform] and l.bform ~= "rect" and l.bform ~= "square" then q.bform = l.bform end
    if l.bdepth ~= nil then q.bdepth = num(l.bdepth, 0.02, 5.0, q.beam * legOf.beamH) end
    if q.bform == "poly" then q.bsides = math.floor(num(l.bsides, 3, secOf.sidesMost, secOf.sides)) end
    local sec = cleanSec(l)
    if sec then q.depth, q.sides = sec.depth, sec.sides end
    if type(l.pts) == "table" then
        q.pts = {}
        for _, v in ipairs(l.pts) do
            if type(v) == "table" and #q.pts < legOf.most then
                local own = type(v[3]) == "table" and cleanSec(v[3])
                if own then own.size = num(v[3].size, 0.02, 5.0, q.size) end
                q.pts[#q.pts + 1] = {num(v[1], -1.0, 2.0, 0.5), num(v[2], -1.0, 2.0, 0.5), own or nil}
            end
        end
    end
    if type(l.lens) == "table" then
        q.lens = {}
        for i, v in ipairs(l.lens) do
            if i <= legOf.most then q.lens[i] = num(v, 0.0, 500.0, legOf.len) end
        end
    end
    return q
end

local function cleanRailing(r, sides)
    if type(r) ~= "table" then return nil end
    local q = {h = num(r.h, 0.2, 10.0, railOf.h), gap = num(r.gap, 0.2, 50.0, railOf.gap), post = num(r.post, 0.01, 1.0, railOf.post),
               mids = math.floor(num(r.mids, 0, 10, railOf.mids)), bars = r.bars == true or nil, pf = cleanSec(r.pf), rf = cleanSec(r.rf)}
    if r.down == "ground" then
        q.down = "ground"
        if type(r.drops) == "table" then
            q.drops = {}
            for i, v in ipairs(r.drops) do
                if i <= railOf.dropsMost then q.drops[i] = num(v, -500.0, 500.0, 0.0) end
            end
        end
    end
    if type(r.style) == "string" and r.style:match("^[%w:_%- ]+$") and #r.style <= 64 then q.style = r.style end
    if type(r.gaps) == "table" then
        q.gaps = {}
        for _, g in ipairs(r.gaps) do
            if type(g) == "table" and #q.gaps < railOf.gapsMost then q.gaps[#q.gaps + 1] = {at = num(g.at, 0.0, 10000.0, 0.0), w = num(g.w, 0.2, 100.0, railOf.gapW)} end
        end
        if #q.gaps == 0 then q.gaps = nil end
    end
    if type(r.lines) == "table" then
        q.lines = {}
        for _, l in ipairs(r.lines) do
            local pts = {}
            for _, v in ipairs(type(l) == "table" and type(l.pts) == "table" and l.pts or {}) do
                if type(v) == "table" and #pts < railOf.linePts then pts[#pts + 1] = {num(v[1], 0.0, 1.0, 0.0), num(v[2], -1.0, 10.0, 0.0)} end
            end
            if #pts >= 2 and #q.lines < railOf.linesMost then
                local sharp = {}
                for _, i in ipairs(type(l.sharp) == "table" and l.sharp or {}) do
                    i = tonumber(i)
                    if i and i >= 1 and i <= #pts then sharp[#sharp + 1] = math.floor(i) end
                end
                q.lines[#q.lines + 1] = {pts = pts, sharp = (#sharp > 0) and sharp or nil, r = num(l.r, 0.002, 1.0, railOf.lineR), sec = cleanSec(l.sec)}
            end
        end
        if #q.lines == 0 then q.lines = nil end
    end
    if sides then
        q.sides = {}
        for k, v in pairs(type(r.sides) == "table" and r.sides or {}) do
            local i = tonumber(k)
            if i and v == true and i >= 1 and i <= sides then q.sides[tostring(math.floor(i))] = true end
        end
    end
    return q
end

local function cleanPiece(p)
    if type(p) ~= "table" or not kinds[p.kind] then return nil end
    local q = {kind = p.kind, id = (type(p.id) == "string" and p.id:match("^[%w_]+$")) and p.id or newId(), tex = cleanTex(p.tex),
               flip = p.flip == true or nil, world = p.world == true or nil}
    if p.kind == "bar" then
        q.path = cleanPath(p.path, maxOf.path)
        if #q.path < 2 then return nil end
        q.mids = {}
        for i, v in pairs(type(p.mids) == "table" and p.mids or {}) do
            local k = tonumber(i)
            if k and k >= 1 and k <= #q.path and type(v) == "table" then q.mids[math.floor(k)] = cleanVec(v, nil) end
        end
        q.r       = num(p.r, 0.002, 5.0, 0.03)
        q.closed  = p.closed == true or nil
        q.sec     = cleanSec(p.sec)
        q.railing = cleanRailing(p.railing)
        q.look    = p.look == true or nil
        return q
    end
    q.o, q.u, q.v = cleanVec(p.o, {x = 0, y = 0, z = 0}), cleanVec(p.u, {x = 1, y = 0, z = 0}), cleanVec(p.v, {x = 0, y = 1, z = 0})
    local u, v    = V(q.u), V(q.v)
    if u:length() < 1e-6 or v:length() < 1e-6 or math.abs(u:normalized():dot(v:normalized())) > 1e-3 then q.u, q.v = {x = 1, y = 0, z = 0}, {x = 0, y = 1, z = 0} end
    q.pts = cleanPts(p.pts, maxOf.pts)
    if #q.pts < 3 and not (#q.pts == 2 and type(p.bulge) == "table") then return nil end
    q.bulge = {}
    for i = 1, #q.pts do q.bulge[i] = num(type(p.bulge) == "table" and p.bulge[i], -4.0, 4.0, 0.0) end
    if p.kind == "steps" then
        if #q.pts ~= 4 then return nil end
        q.n, q.h  = math.floor(num(p.n, 1, 200, 5)), num(p.h, 0.02, 100.0, 1.0)
        q.rise    = (p.rise ~= nil) and num(p.rise, 0.05, 1.0, stepRise) or nil
        q.style   = stairEnum.style[p.style] and p.style or nil
        q.layout  = (stairEnum.layout[p.layout] and p.layout ~= "straight") and p.layout or nil
        q.rail    = (stairEnum.rail[p.rail] and p.rail ~= "none") and p.rail or nil
        q.turn    = (p.turn == -1) and -1 or nil
        q.floors  = (p.floors ~= nil) and math.floor(num(p.floors, 1, 50, 1)) or nil
        q.half    = p.half == true or nil
        q.fit     = p.fit == true or nil
        q.noTop   = p.noTop == true or nil
        q.light   = p.light == true or nil
        q.land    = (p.land ~= nil) and num(p.land, 0.3, 50.0, 1.0) or nil
        q.gap     = (p.gap ~= nil) and num(p.gap, 0.0, 20.0, stairOf.gap) or nil
        q.railing = cleanRailing(p.railing)
        return q
    end
    q.rings = {}
    for _, r in ipairs(type(p.rings) == "table" and p.rings or {}) do
        if type(r) == "table" and #q.rings < maxOf.rings then
            local ox, oy = num(r.ox, -1e3, 1e3, 0.0), num(r.oy, -1e3, 1e3, 0.0)
            q.rings[#q.rings + 1] = {h = num(r.h, -1e4, 1e4, 0.0), su = num(r.su, 0.0, 100.0, 1.0), sv = num(r.sv, 0.0, 100.0, 1.0),
                                     ox   = (ox ~= 0.0) and ox or nil, oy = (oy ~= 0.0) and oy or nil,
                                     soft = (r.soft == true and true) or (r.soft == false and false) or nil, round = r.round == true or nil}
        end
    end
    if #q.rings < 2 then q.rings = {{h = 0.0, su = 1.0, sv = 1.0}, {h = 1.0, su = 1.0, sv = 1.0}} end
    q.holes = {}
    for _, h in ipairs(type(p.holes) == "table" and p.holes or {}) do
        local pts = cleanPts(h, maxOf.pts)
        if #pts >= 3 then q.holes[#q.holes + 1] = pts end
    end
    if #q.holes == 0 then q.holes = nil end
    if type(p.hollow) == "table" then
        q.hollow = {wall = num(p.hollow.wall, 0.002, 10.0, 0.1), floor = p.hollow.floor ~= nil and num(p.hollow.floor, 0.0, 10.0, nil) or nil, open = p.hollow.open == true or nil}
    end
    if type(p.lift) == "table" then
        local e = tonumber(p.lift.edge)
        if e and e >= 1 and e <= #q.pts then q.lift = {edge = math.floor(e), dh = num(p.lift.dh, -100.0, 100.0, 0.0), bend = num(p.lift.bend, -1.0, 1.0, 0.0), whole = p.lift.whole == true or nil} end
    end
    if type(p.rep) == "table" and repKinds[p.rep.kind] then
        local r = {kind = p.rep.kind, n = math.floor(num(p.rep.n, 1, maxOf.rep, 4)), gap = p.rep.gap ~= nil and num(p.rep.gap, 0.0, 1000.0, nil) or nil, fit = p.rep.fit ~= false}
        if r.kind == "line" then
            r.path = cleanPath(p.rep.path, maxOf.path)
            if #r.path < 2 then r = nil end
        elseif r.kind == "edge" then
            r.of = type(p.rep.of) == "string" and p.rep.of or nil
            r.at = p.rep.at == "bottom" and "bottom" or "top"
            if not r.of then r = nil end
        else
            r.axis = cleanVec(p.rep.axis, nil)
        end
        q.rep = r
    end
    q.ground  = (p.ground == true and true) or (p.ground == false and false) or nil
    q.drop    = p.drop ~= nil and num(p.drop, 0.0, 100.0, nil) or nil
    q.legs    = cleanLegs(p.legs)
    q.railing = cleanRailing(p.railing, #q.pts)
    q.station = stationKinds[p.station] and p.station or nil
    q.round   = p.round ~= nil and num(p.round, 0.0, 1.0, nil) or nil
    if type(p.rounds) == "table" and type(p.pts) == "table" then
        for k, r in pairs(p.rounds) do
            local i = tonumber(k)
            r       = tonumber(r)
            if i and r and r > 0.001 and i >= 1 and i <= #p.pts and i == math.floor(i) then
                q.rounds              = q.rounds or {}
                q.rounds[tostring(i)] = math.min(r, 100.0)
            end
        end
    end
    q.seg = p.seg ~= nil and math.floor(num(p.seg, 3, 128, 24)) or nil
    if type(p.base) == "table" and baseForms[p.base.form] then
        q.base = {form = p.base.form, size = num(p.base.size, baseOf.least, baseOf.most, baseOf.size), depth = num(p.base.depth, baseOf.least, baseOf.most, baseOf.depth),
                  sides = math.floor(num(p.base.sides, 3, secOf.sidesMost, secOf.sides))}
    end
    q.seam = p.seam ~= nil and math.floor(num(p.seam, 1, #q.pts, 1)) or nil
    return q
end

local function cleanObject(d)
    if type(d) ~= "table" or type(d.name) ~= "string" or d.name == "" then return nil end
    local o = {id = (type(d.id) == "string" and d.id:match("^[%w]+$")) and d.id or newId(), name = d.name:sub(1, 64), pieces = {},
               col = cols[d.col] and d.col or "full", rev = math.floor(num(d.rev, 0, 1e9, 0)), lod = d.lod ~= false or nil}
    for _, p in ipairs(type(d.pieces) == "table" and d.pieces or {}) do
        local q = #o.pieces < maxOf.pieces and cleanPiece(p)
        if q then o.pieces[#o.pieces + 1] = q end
    end
    if type(d.zero) == "table" then
        o.zero = {}
        for k, def in pairs(zeroDef) do o.zero[k] = zeroKeys[k][d.zero[k]] and d.zero[k] or def end
    end
    if type(d.file) == "string" then o.file = d.file end
    if d.mine == true then o.mine = true end
    local f = d.fence
    if type(f) == "table" and type(f.fam) == "string" and f.fam:match("^[%w]+$") then
        o.fence = {fam = f.fam, line = (type(f.line) == "string" and f.line:match("^[%w%-]+$")) and f.line or nil, k = (type(f.k) == "number") and math.floor(f.k) or nil, own = f.own == true or nil}
    end
    return o
end

-- =============================================================================
-- PIECES
-- =============================================================================

local function newObject(name)
    return {id = newId(), name = name, pieces = {}, col = "full", rev = 0, lod = true}
end

local function newBody(o, u, v, pts, bulge, h)
    local b = {}
    for i = 1, #pts do b[i] = bulge and bulge[i] or 0.0 end
    return {kind = "body", id = newId(), o = plain(o), u = plain(u), v = plain(v), pts = pts, bulge = b, tex = {},
            rings = {{h = 0.0, su = 1.0, sv = 1.0}, {h = h or 0.0, su = 1.0, sv = 1.0}}}
end

local function newSteps(o, u, v, pts, n, h)
    return {kind = "steps", id = newId(), o = plain(o), u = plain(u), v = plain(v), pts = pts, bulge = {0, 0, 0, 0}, n = n or 5, h = h or 1.0, rise = (n == nil) and stepRise or nil, tex = {},
            style = (n == nil) and "slope" or nil, fit = (n == nil) or nil, rail = (n == nil) and "both" or nil}
end

local function flightsOf(p)
    return (p.floors or 1) * (p.half and 2 or 1)
end

local function stepCount(p)
    if p.rise then return math.max(1, math.min(200, math.floor(p.h / flightsOf(p) / p.rise + 0.5))) end
    return p.n
end

local function newBar(path, r)
    local list = {}
    for i, p in ipairs(path) do list[i] = plain(p) end
    return {kind = "bar", id = newId(), path = list, mids = {}, r = r or 0.03, tex = {}}
end

local function pieceOf(obj, id)
    for k, p in ipairs(obj.pieces) do
        if p.id == id then return p, k end
    end
    return nil
end

local function height(p)
    if p.kind == "steps" then return p.h end
    if p.kind ~= "body" then return 0.0 end
    local lo, hi = math.huge, -math.huge
    for _, r in ipairs(p.rings) do lo, hi = math.min(lo, r.h), math.max(hi, r.h) end
    return hi - lo
end

local function setHeight(p, h)
    if p.kind == "steps" then
        p.h = h
        return
    end
    if p.kind ~= "body" then return end
    local cur  = height(p)
    local base = p.rings[1].h
    if cur < tiny then
        p.rings[#p.rings].h = base + h
        return
    end
    for _, r in ipairs(p.rings) do r.h = base + (r.h - base) * h / cur end
end

local function monotonic(p)
    for i = 2, #p.rings do
        if p.rings[i].h < p.rings[i - 1].h - tiny then return false end
    end
    return true
end

local function shiftBands(p, from, d)
    local t, moved = p.tex, {}
    for k, v in pairs(t) do
        local b = type(k) == "string" and tonumber(k:match("^b(%d+)$"))
        if b and b >= from then
            moved[b] = v
            t[k]     = nil
        end
    end
    for b, v in pairs(moved) do
        if b + d >= 1 then t["b" .. (b + d)] = v end
    end
end

local function removeRing(p, i)
    if p.kind ~= "body" or #p.rings <= 2 or not p.rings[i] then return false end
    local rb = (i == #p.rings) and (i - 1) or i
    table.remove(p.rings, i)
    p.tex["b" .. rb] = nil
    shiftBands(p, rb + 1, -1)
    return true
end

local function addRing(p, h)
    if p.kind ~= "body" then return nil end
    local rs = p.rings
    for i = 1, #rs - 1 do
        local a, b = rs[i], rs[i + 1]
        if h > math.min(a.h, b.h) + 1e-3 and h < math.max(a.h, b.h) - 1e-3 then
            local t      = (h - a.h) / (b.h - a.h)
            local ox, oy = (a.ox or 0) + ((b.ox or 0) - (a.ox or 0)) * t, (a.oy or 0) + ((b.oy or 0) - (a.oy or 0)) * t
            table.insert(rs, i + 1, {h = h, su = a.su + (b.su - a.su) * t, sv = a.sv + (b.sv - a.sv) * t, ox = (math.abs(ox) > tiny) and ox or nil,
                                     oy = (math.abs(oy) > tiny) and oy or nil, soft = true})
            shiftBands(p, i + 1, 1)
            p.tex["b" .. (i + 1)] = p.tex["b" .. i]
            return i + 1
        end
    end
    return nil
end

-- =============================================================================
-- FRAMES
-- =============================================================================

local function frameOf(p)
    local u, v = V(p.u):normalized(), V(p.v):normalized()
    return V(p.o), u, v, u:cross(v)
end

local function stepOf(o)
    return (o and o.low) and (segStep / lowStep) or segStep
end

local function roundFor(p, size)
    if p.round then return p.round end
    if p.kind ~= "body" or #p.rings ~= 2 or p.hollow or p.lift or p.holes then return 0.0 end
    for _, r in ipairs(p.rings) do
        if math.abs(r.su - 1.0) > 1e-6 or math.abs(r.sv - 1.0) > 1e-6 or r.ox or r.oy then return 0.0 end
    end
    return math.max(roundOf.least, math.min(roundOf.most, size * roundOf.share))
end

local function roundCorners(p)
    local n       = #p.pts
    local pts, bl = {}, {}
    for i = 1, n do
        local a, b, c = p.pts[(i - 2) % n + 1], p.pts[i], p.pts[i % n + 1]
        local r       = p.rounds[tostring(i)]
        local nextB   = p.bulge[i] or 0.0
        local done    = false
        if r and math.abs(p.bulge[(i - 2) % n + 1] or 0.0) < 1e-6 and math.abs(nextB) < 1e-6 then
            local ux, uy = a[1] - b[1], a[2] - b[2]
            local vx, vy = c[1] - b[1], c[2] - b[2]
            local lu, lv = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
            if lu > 1e-6 and lv > 1e-6 then
                ux, uy, vx, vy = ux / lu, uy / lu, vx / lv, vy / lv
                local alpha    = math.acos(math.max(-1.0, math.min(1.0, ux * vx + uy * vy)))
                if alpha > 0.05 and alpha < math.pi - 0.05 then
                    local d      = math.min(r / math.tan(alpha / 2.0), lu * 0.45, lv * 0.45)
                    local p1, p2 = {b[1] + ux * d, b[2] + uy * d}, {b[1] + vx * d, b[2] + vy * d}
                    local k      = math.tan((math.pi - alpha) / 4.0) / 2.0
                    local cross  = (p2[1] - p1[1]) * (b[2] - p1[2]) - (p2[2] - p1[2]) * (b[1] - p1[1])
                    pts[#pts + 1] = p1
                    bl[#pts]      = (cross > 0) and -k or k
                    pts[#pts + 1] = p2
                    bl[#pts]      = 0.0
                    done          = true
                end
            end
        end
        if not done then
            pts[#pts + 1] = b
            bl[#pts]      = nextB
        end
    end
    return pts, bl
end

local function outlineOf(p, o)
    local step       = stepOf(o)
    local pts, bulge = p.pts, p.bulge
    if p.rounds then pts, bulge = roundCorners(p) end
    local path, hard = path2(pts, bulge, step, p.seg)
    if area2(path) < 0 then
        local r, rh = {}, {}
        for i = #path, 1, -1 do
            r[#r + 1] = path[i]
            rh[#r]    = hard[i]
        end
        path, hard = r, rh
    end
    return path, hard
end

local function sizeOf2(path)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(path) do
        lx, ly = math.min(lx, q[1]), math.min(ly, q[2])
        hx, hy = math.max(hx, q[1]), math.max(hy, q[2])
    end
    return hx - lx, hy - ly
end

-- =============================================================================
-- SURFACES
-- =============================================================================

local function surface(out, piece, face, band, side, use)
    if not use and (piece.look or face == "rail") then use = "look" end
    local key = piece.id .. "|" .. face .. (band and ("|" .. band) or "") .. (side and ("|s" .. side) or "") .. (use and ("|u" .. use) or "")
    local s   = out.byKey[key]
    if not s then
        s                       = {piece = piece.id, face = face, band = band, side = side, use = use, verts = {}, normals = {}, uvs = {}, faces = {}}
        out.byKey[key]          = s
        out.list[#out.list + 1] = s
    end
    return s
end

local function emit(s, a, b, c, na, nb, nc, ua, ub, uc)
    local ex, ey, ez = b.x - a.x, b.y - a.y, b.z - a.z
    local gx, gy, gz = c.x - a.x, c.y - a.y, c.z - a.z
    local cx, cy, cz = ey * gz - ez * gy, ez * gx - ex * gz, ex * gy - ey * gx
    if cx * cx + cy * cy + cz * cz < 1e-20 then return end
    local v, n, u, f = s.verts, s.normals, s.uvs, s.faces
    local base, nf   = #v, #f
    v[base + 1], v[base + 2], v[base + 3] = plain(a), plain(c), plain(b)
    n[base + 1], n[base + 2], n[base + 3] = plain(na), plain(nc), plain(nb)
    u[base + 1], u[base + 2], u[base + 3] = {u = ua[1], v = ua[2]}, {u = uc[1], v = uc[2]}, {u = ub[1], v = ub[2]}
    f[nf + 1], f[nf + 2], f[nf + 3]       = {v = base, n = base, u = base}, {v = base + 1, n = base + 1, u = base + 1}, {v = base + 2, n = base + 2, u = base + 2}
end

local function flat(s, a, b, c, ua, ub, uc)
    local n = (b - a):cross(c - a)
    if n:length() < 1e-10 then return end
    n = n:normalized()
    emit(s, a, b, c, n, n, n, ua, ub, uc)
end

local function grid(s, G, U, flipped)
    local nr, nc = #G, #G[1]
    local N      = {}
    for i = 1, nr do
        N[i] = {}
        for j = 1, nc do N[i][j] = vec3(0, 0, 0) end
    end
    for i = 1, nr - 1 do
        for j = 1, nc - 1 do
            local a, b, c, d = G[i][j], G[i][j + 1], G[i + 1][j + 1], G[i + 1][j]
            local n          = (b - a):cross(c - a) + (c - a):cross(d - a)
            if flipped then n = n * -1.0 end
            N[i][j], N[i][j + 1], N[i + 1][j + 1], N[i + 1][j] = N[i][j] + n, N[i][j + 1] + n, N[i + 1][j + 1] + n, N[i + 1][j] + n
        end
    end
    for i = 1, nr do
        for j = 1, nc do
            local n = N[i][j]
            N[i][j] = (n:length() > 1e-12) and n:normalized() or vec3(0, 0, 1)
        end
    end
    for i = 1, nr - 1 do
        for j = 1, nc - 1 do
            local a, b, c, d = G[i][j], G[i][j + 1], G[i + 1][j + 1], G[i + 1][j]
            if flipped then
                emit(s, a, c, b, N[i][j], N[i + 1][j + 1], N[i][j + 1], U[i][j], U[i + 1][j + 1], U[i][j + 1])
                emit(s, a, d, c, N[i][j], N[i + 1][j], N[i + 1][j + 1], U[i][j], U[i + 1][j], U[i + 1][j + 1])
            else
                emit(s, a, b, c, N[i][j], N[i][j + 1], N[i + 1][j + 1], U[i][j], U[i][j + 1], U[i + 1][j + 1])
                emit(s, a, c, d, N[i][j], N[i + 1][j + 1], N[i + 1][j], U[i][j], U[i + 1][j + 1], U[i + 1][j])
            end
        end
    end
end

local function cap(s, ring, holes, at, up, uvOf)
    local P, outer, hs = {}, {}, {}
    local function put(q)
        P[#P + 1] = {x = q[1], z = q[2], w = q}
        return #P
    end
    for _, q in ipairs(ring) do outer[#outer + 1] = put(q) end
    for _, h in ipairs(holes or {}) do
        local list = {}
        for k = #h, 1, -1 do list[#list + 1] = put(h[k]) end
        hs[#hs + 1] = list
    end
    Window.triFill(P, outer, hs, function(a, b, c)
        local A, B, Cc = at(P[a].w), at(P[b].w), at(P[c].w)
        if up then flat(s, A, B, Cc, uvOf(A), uvOf(B), uvOf(Cc)) else flat(s, A, Cc, B, uvOf(A), uvOf(Cc), uvOf(B)) end
    end)
end

local function strip(s, outerRing, innerRing, up)
    local m = #outerRing
    for j = 1, m do
        local k    = j % m + 1
        local a, b = outerRing[j], outerRing[k]
        local c, d = innerRing[k], innerRing[j]
        local function uv(q) return {q.x, q.y} end
        if up then
            flat(s, a, b, c, uv(a), uv(b), uv(c))
            flat(s, a, c, d, uv(a), uv(c), uv(d))
        else
            flat(s, a, c, b, uv(a), uv(c), uv(b))
            flat(s, a, d, c, uv(a), uv(d), uv(c))
        end
    end
end

-- =============================================================================
-- BODY
-- =============================================================================

local function ringsSoft(p)
    local src = p.rings
    local m   = #src
    local hx  = 0.0
    for _, q in ipairs(p.pts) do hx = math.max(hx, math.abs(q[1])) end
    local function at(i) return vec3(hx * src[i].su, src[i].h, 0.0) end
    local function val(i) return {src[i].su, src[i].sv, src[i].ox or 0.0, src[i].oy or 0.0} end
    local rs = {}
    for i, q in ipairs(src) do
        local round = q.round and i > 1 and i < m
        rs[#rs + 1] = {h = q.h, su = q.su, sv = q.sv, ox = q.ox, oy = q.oy, soft = round and true or q.soft, inset = 0.0, b = i}
        local nx = src[i + 1]
        local rb = nx and nx.round and i + 1 < m
        if nx and (round or rb) and math.abs(nx.h - q.h) > tiny then
            local a, b   = at(i), at(i + 1)
            local va, vb = val(i), val(i + 1)
            local v0, v3 = round and val(i - 1) or {}, rb and val(i + 2) or {}
            local more   = {}
            for j = 1, 4 do more[j] = {v0[j] or (2.0 * va[j] - vb[j]), va[j], vb[j], v3[j] or (2.0 * vb[j] - va[j])} end
            local pts, vals = C.softPoints(round and at(i - 1) or (a * 2.0 - b), a, b, rb and at(i + 2) or (b * 2.0 - a), baseOf.step, more)
            local lo, hi    = math.min(q.h, nx.h), math.max(q.h, nx.h)
            local last      = q.h
            for k, w in ipairs(pts) do
                local h = math.max(lo, math.min(hi, w.y))
                if (nx.h >= q.h and h > last + tiny and h < nx.h - tiny) or (nx.h < q.h and h < last - tiny and h > nx.h + tiny) then
                    local v     = vals[k]
                    rs[#rs + 1] = {h = h, su = math.max(0.0, v[1]), sv = math.max(0.0, v[2]), ox = (math.abs(v[3]) > tiny) and v[3] or nil, oy = (math.abs(v[4]) > tiny) and v[4] or nil,
                                   soft = true, inset = 0.0, b = i}
                    last = h
                end
            end
        end
    end
    return rs
end

local function ringsWithRound(p, r)
    local rs = ringsSoft(p)
    if p.drop and p.drop > 0 then
        local b = rs[1]
        table.insert(rs, 1, {h = b.h - p.drop, su = b.su, sv = b.sv, ox = b.ox, oy = b.oy, inset = 0.0, b = 1})
        rs[2].soft = true
    end
    if r <= tiny or #p.rings ~= 2 then return rs end
    local lo, hi = rs[#rs - 1], rs[#rs]
    r            = math.min(r, math.abs(hi.h - lo.h) / 3.0)
    local steps  = roundSteps(r, roundOf.edgeLeast)
    local out    = {}
    for i = 1, #rs - 2 do out[#out + 1] = rs[i] end
    if p.drop or p.ground == true then
        out[#out + 1] = {h = lo.h, su = lo.su, sv = lo.sv, ox = lo.ox, oy = lo.oy, inset = 0.0, soft = lo.soft}
    else
        for k = steps, 0, -1 do
            local t       = math.rad(90.0 * k / steps)
            out[#out + 1] = {h = lo.h + r - r * math.sin(t), su = lo.su, sv = lo.sv, ox = lo.ox, oy = lo.oy, inset = r * (1.0 - math.cos(t)), soft = true}
        end
    end
    for k = 0, steps do
        local t       = math.rad(90.0 * k / steps)
        out[#out + 1] = {h = hi.h - r + r * math.sin(t), su = hi.su, sv = hi.sv, ox = hi.ox, oy = hi.oy, inset = r * (1.0 - math.cos(t)), soft = true}
    end
    return out
end

local function liftOf(p, path)
    local L = p.lift
    if not (L and math.abs(L.dh) > liftLeast) then return nil end
    local a, b   = p.pts[L.edge], p.pts[L.edge % #p.pts + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l      = math.sqrt(dx * dx + dy * dy)
    if l < 1e-6 then return nil end
    local nx, ny = -dy / l, dx / l
    if area2(p.pts) < 0 then nx, ny = -nx, -ny end
    local far = 0.0
    for _, q in ipairs(path) do far = math.max(far, (q[1] - a[1]) * nx + (q[2] - a[2]) * ny) end
    if far < 1e-6 then return nil end
    local bend = L.bend
    local function f(q)
        local t = math.max(0.0, math.min(1.0, ((q[1] - a[1]) * nx + (q[2] - a[2]) * ny) / far))
        local x = 1.0 - t
        return L.dh * ((1.0 - bend) * x + bend * x * x)
    end
    return f, {a = a, nx = nx, ny = ny, far = far, bent = math.abs(bend) > 1e-3}
end

local function cutParam(cut, q)
    return ((q[1] - cut.a[1]) * cut.nx + (q[2] - cut.a[2]) * cut.ny) / cut.far * slopeCuts
end

local function cutPath(path, hard, cut)
    local out, oh = {}, {}
    local n       = #path
    for i = 1, n do
        local a, b = path[i], path[i % n + 1]
        out[#out + 1] = a
        oh[#out]      = hard[i]
        local da, db = cutParam(cut, a), cutParam(cut, b)
        local lo, hi = math.min(da, db), math.max(da, db)
        local ks     = {}
        for k = math.floor(lo) + 1, math.ceil(hi) - 1 do
            if k > lo + 1e-6 and k < hi - 1e-6 then ks[#ks + 1] = k end
        end
        if da > db then table.sort(ks, function(x, y) return x > y end) end
        for _, k in ipairs(ks) do
            local t       = (k - da) / (db - da)
            out[#out + 1] = {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t}
        end
    end
    return out, oh
end

local function strips(poly, cut)
    local function clip(list, k, above)
        local out = {}
        for i = 1, #list do
            local a, b   = list[i], list[i % #list + 1]
            local da, db = cutParam(cut, a) - k, cutParam(cut, b) - k
            local ina    = (above and da >= -1e-9) or (not above and da <= 1e-9)
            if ina then out[#out + 1] = a end
            if (da < -1e-9 and db > 1e-9) or (da > 1e-9 and db < -1e-9) then
                local t       = da / (da - db)
                out[#out + 1] = {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t}
            end
        end
        return out
    end
    local list = {}
    for k = 0, slopeCuts - 1 do
        local s = clip(clip(poly, k, true), k + 1, false)
        if #s >= 3 and math.abs(area2(s)) > 1e-8 then list[#list + 1] = s end
    end
    return list
end

local function body(out, p, o)
    local O, u, v, n = frameOf(p)
    local path, hard = outlineOf(p, o)
    local sx, sy     = sizeOf2(path)
    local rr         = roundFor(p, math.min(sx, sy, math.max(height(p), 1e-3)))
    if o.low then rr = 0.0 end
    if rr > tiny then
        local fp, fh = fillet(path, hard, rr * 2.0)
        if insetFits(fp, rr) then path, hard = fp, fh else rr = 0.0 end
    end
    local lift, cut = liftOf(p, path)
    if cut and cut.bent then path, hard = cutPath(path, hard, cut) end
    local cx, cy = centroid(p.pts)
    local holes  = (not p.hollow) and p.holes or nil
    local rings  = ringsWithRound(p, rr)
    local nr     = #rings
    local flip   = p.flip == true
    local function ringPts(r, src)
        local list   = {}
        local ox, oy = r.ox or 0.0, r.oy or 0.0
        for i, q in ipairs(src) do list[i] = {cx + ox + (q[1] - cx) * r.su, cy + oy + (q[2] - cy) * r.sv} end
        if (r.inset or 0.0) > tiny then list = inset(list, r.inset) end
        return list
    end
    local whole = p.lift and p.lift.whole
    local function at(q, r, top)
        return O + u * q[1] + v * q[2] + n * (r.h + ((lift and (top or whole)) and lift(q) or 0.0))
    end
    local sideKeys = nil
    for k in pairs(p.tex or {}) do
        local i = type(k) == "string" and tonumber(k:match("^s(%d+)$"))
        if i and i <= #p.pts then
            sideKeys    = sideKeys or {}
            sideKeys[i] = true
        end
    end
    local function sideOf(a, b)
        local mx, my   = (a[1] + b[1]) / 2.0, (a[2] + b[2]) / 2.0
        local best, bd = 0, math.huge
        local np       = #p.pts
        for i = 1, np do
            local q, r   = p.pts[i], p.pts[i % np + 1]
            local dx, dy = r[1] - q[1], r[2] - q[2]
            local l2     = dx * dx + dy * dy
            local t      = (l2 > 1e-12) and math.max(0.0, math.min(1.0, ((mx - q[1]) * dx + (my - q[2]) * dy) / l2)) or 0.0
            local d      = (q[1] + dx * t - mx) ^ 2 + (q[2] + dy * t - my) ^ 2
            if d < bd then best, bd = i, d end
        end
        return sideKeys[best] and best or 0
    end
    local function wall(src, srcHard, face, inward, rlist, own)
        local m, j0 = #src, 1
        for j = 1, m do
            if srcHard[j] and turnAt(src, j) < creaseCos then
                j0 = j
                break
            end
        end
        if p.seam and p.seam <= #p.pts then j0 = 1 end
        local cols2 = {}
        for k = 0, m do cols2[#cols2 + 1] = (j0 - 1 + k) % m + 1 end
        local runs, cur = {}, {cols2[1]}
        for k = 2, #cols2 do
            cur[#cur + 1] = cols2[k]
            local j       = cols2[k]
            if k < #cols2 and srcHard[j] and turnAt(src, j) < creaseCos then
                runs[#runs + 1] = cur
                cur             = {j}
            end
        end
        runs[#runs + 1] = cur
        local runSide = {}
        if own and sideKeys then
            local split = {}
            for _, run in ipairs(runs) do
                local part, key = {run[1]}, nil
                for k = 2, #run do
                    local sk = sideOf(src[run[k - 1]], src[run[k]])
                    if key ~= nil and sk ~= key then
                        split[#split + 1] = part
                        runSide[part] = (key > 0) and key or nil
                        part = {run[k - 1]}
                    end
                    key = sk
                    part[#part + 1] = run[k]
                end
                split[#split + 1] = part
                runSide[part]     = (key and key > 0) and key or nil
            end
            runs = split
        end
        local per = {}
        for i, r in ipairs(rlist) do per[i] = ringPts(r, src) end
        local last = #rlist
        local function P(i, j) return at(per[i][j], rlist[i], i == last) end
        local ringRuns, curR = {}, {1}
        for i = 2, last do
            curR[#curR + 1] = i
            if i < last then
                local soft = rlist[i].soft
                local cut2 = soft == false
                if soft == nil then
                    local d1, d2 = P(i, cols2[1]) - P(i - 1, cols2[1]), P(i + 1, cols2[1]) - P(i, cols2[1])
                    cut2         = d1:length() > tiny and d2:length() > tiny and d1:normalized():dot(d2:normalized()) < creaseCos
                end
                if cut2 then
                    ringRuns[#ringRuns + 1] = curR
                    curR                    = {i}
                end
            end
        end
        ringRuns[#ringRuns + 1] = curR
        local banded = face == "side" and #p.rings > 2
        local nb     = #p.rings - 1
        local function bandOf(i) return math.max(1, math.min(nb, rlist[i].b or 1)) end
        local first = O + u * src[cols2[1]][1] + v * src[cols2[1]][2]
        local acc   = first:dot(u) + first:dot(v)
        local v0    = (O + n * rlist[1].h):dot(n)
        local wide  = {}
        for i = 2, last do
            local lo, hi = math.huge, 0.0
            for _, run in ipairs(runs) do
                for _, j in ipairs(run) do
                    local d = P(i, j) - P(i - 1, j)
                    local w = d:length() - math.abs(d:dot(n))
                    lo, hi  = math.min(lo, w), math.max(hi, w)
                end
            end
            wide[i] = (hi - lo > tiny) and hi or nil
        end
        for _, run in ipairs(runs) do
            local along = {}
            for k, j in ipairs(run) do
                if k > 1 then
                    local a, b = src[run[k - 1]], src[j]
                    acc        = acc + math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
                end
                along[k] = acc
            end
            local up, tan = {}, {}
            for jj, j in ipairs(run) do
                up[jj] = {0.0}
                for i = 2, last do
                    local d   = P(i, j) - P(i - 1, j)
                    up[jj][i] = up[jj][i - 1] + (wide[i] and (math.abs(d:dot(n)) + wide[i]) or d:length())
                end
                local a, b = src[run[math.max(1, jj - 1)]], src[run[math.min(#run, jj + 1)]]
                local t    = u * (b[1] - a[1]) + v * (b[2] - a[2])
                tan[jj]    = (t:length() > tiny) and t:normalized() or nil
            end
            for _, rrun0 in ipairs(ringRuns) do
                local parts = {{list = {rrun0[1]}, band = banded and bandOf(rrun0[1]) or nil}}
                for k = 2, #rrun0 do
                    local cp = parts[#parts]
                    cp.list[#cp.list + 1] = rrun0[k]
                    if banded and k < #rrun0 and bandOf(rrun0[k]) ~= cp.band then parts[#parts + 1] = {list = {rrun0[k]}, band = bandOf(rrun0[k])} end
                end
                for _, part in ipairs(parts) do
                    local rrun = part.list
                    local s    = surface(out, p, face, part.band, runSide[run])
                    local G, U = {}, {}
                    for ii, ri in ipairs(rrun) do
                        G[ii], U[ii] = {}, {}
                        for jj, j in ipairs(run) do
                            G[ii][jj] = P(ri, j)
                            local rr  = rlist[ri]
                            local off = (tan[jj] and (math.abs(rr.su - 1.0) > tiny or math.abs(rr.sv - 1.0) > tiny or rr.ox or rr.oy)) and (P(ri, j) - P(1, j)):dot(tan[jj]) or 0.0
                            U[ii][jj] = {along[jj] + off, v0 + up[jj][ri]}
                        end
                    end
                    if #G >= 2 and #G[1] >= 2 then grid(s, G, U, inward ~= flip) end
                end
            end
        end
    end
    wall(path, hard, "side", false, rings, true)
    local holePaths = {}
    for _, h in ipairs(holes or {}) do
        local hp, hh = path2(h, nil, stepOf(o))
        if area2(hp) > 0 then
            local r, rh = {}, {}
            for i = #hp, 1, -1 do r[#r + 1], rh[#r + 1] = hp[i], hh[i] end
            hp, hh = r, rh
        end
        holePaths[#holePaths + 1] = hp
        wall(hp, hh, "side", false, rings)
    end
    local function capUv(q) return {q:dot(u), q:dot(v)} end
    local function capUvDown(q) return {-q:dot(u), q:dot(v)} end
    local first, last = rings[1], rings[nr]
    local function holeRing(r)
        if #holePaths == 0 then return nil end
        local list = {}
        for i, h in ipairs(holePaths) do list[i] = ringPts(r, h) end
        return list
    end
    local hol = p.hollow
    if hol and monotonic(p) then
        local wallT  = hol.wall
        local floorT = hol.floor or wallT
        local lo     = first.h + floorT
        local hi     = hol.open and last.h or (last.h - wallT)
        if hi - lo > 1e-3 then
            local function interp(h)
                for i = 1, nr - 1 do
                    local a, b = rings[i], rings[i + 1]
                    if h >= a.h - 1e-9 and h <= b.h + 1e-9 then
                        local t = (b.h - a.h > 1e-9) and (h - a.h) / (b.h - a.h) or 0.0
                        return {h = h, su = a.su + (b.su - a.su) * t, sv = a.sv + (b.sv - a.sv) * t, ox = (a.ox or 0) + ((b.ox or 0) - (a.ox or 0)) * t,
                                oy = (a.oy or 0) + ((b.oy or 0) - (a.oy or 0)) * t, inset = wallT, soft = true}
                    end
                end
                return {h = h, su = last.su, sv = last.sv, ox = last.ox, oy = last.oy, inset = wallT}
            end
            local inner = {interp(lo)}
            for i = 1, nr do
                local r = rings[i]
                if r.h > lo + 1e-3 and r.h < hi - 1e-3 then inner[#inner + 1] = {h = r.h, su = r.su, sv = r.sv, ox = r.ox, oy = r.oy, inset = (r.inset or 0) + wallT, soft = r.soft} end
            end
            inner[#inner + 1] = interp(hi)
            wall(path, hard, "inner", true, inner)
            local ni = #inner
            local function ringAt(src, r, top)
                local list = {}
                for j, q in ipairs(ringPts(r, src)) do list[j] = at(q, r, top) end
                return list
            end
            if hol.open then
                strip(surface(out, p, "top"), ringAt(path, last, true), ringAt(path, inner[ni], false), not flip)
            else
                cap(surface(out, p, "top"), ringPts(last, path), nil, function(q) return at(q, last, true) end, not flip, capUv)
                cap(surface(out, p, "inner"), ringPts(inner[ni], path), nil, function(q) return at(q, inner[ni], false) end, flip, capUvDown)
            end
            if floorT > 1e-4 then
                cap(surface(out, p, "bottom"), ringPts(first, path), nil, function(q) return at(q, first, false) end, flip, capUvDown)
                cap(surface(out, p, "inner"), ringPts(inner[1], path), nil, function(q) return at(q, inner[1], false) end, not flip, capUv)
            else
                strip(surface(out, p, "bottom"), ringAt(path, first, false), ringAt(path, inner[1], false), flip)
            end
            return
        end
    end
    local up = first.h <= last.h
    if first.su > 1e-6 and first.sv > 1e-6 then
        cap(surface(out, p, "bottom"), ringPts(first, path), holeRing(first), function(q) return at(q, first, false) end, (not up) ~= flip, capUvDown)
    end
    if last.su > 1e-6 and last.sv > 1e-6 then
        local top = ringPts(last, path)
        if lift and cut and cut.bent and #holePaths == 0 then
            for _, st in ipairs(strips(top, cut)) do cap(surface(out, p, "top"), st, nil, function(q) return at(q, last, true) end, up ~= flip, capUv) end
        else
            cap(surface(out, p, "top"), top, holeRing(last), function(q) return at(q, last, true) end, up ~= flip, capUv)
        end
    end
end

-- =============================================================================
-- BARS
-- =============================================================================

local function barPath(p, o)
    local pts  = {}
    local n    = #p.path
    local last = p.closed and n or n - 1
    for i = 1, last do
        local a, b = V(p.path[i]), V(p.path[i % n + 1])
        pts[#pts + 1] = a
        local m       = p.mids and p.mids[i]
        if m then
            local c   = V(m)
            local len = (c - a):length() + (b - c):length()
            local k   = math.max(2, math.min(32, math.ceil(len / (stepOf(o) * 2.0))))
            for j = 1, k - 1 do
                local t       = j / k
                pts[#pts + 1] = a * ((1 - t) * (1 - t)) + c * (2 * (1 - t) * t) + b * (t * t)
            end
        end
    end
    if not p.closed then pts[#pts + 1] = V(p.path[n]) end
    return pts
end

local function secRing(form, size, depth, sides)
    local hx, hy = size / 2.0, (depth or size) / 2.0
    if form == "square" then return {{hx, hx}, {-hx, hx}, {-hx, -hx}, {hx, -hx}} end
    if form == "rect" then return {{hx, hy}, {-hx, hy}, {-hx, -hy}, {hx, -hy}} end
    local n, out = sides or secOf.sides, {}
    for k = 0, n - 1 do
        local a = 2.0 * math.pi * (k + 0.5) / n
        out[k + 1] = {math.cos(a) * hx, math.sin(a) * hx}
    end
    return out
end

local function setBase(p, base)
    local was = p.base
    local k0  = (was and was.form == "ellipse") and was.depth / was.size or 1.0
    local b   = {form = base.form, size = base.size, depth = base.depth or base.size, sides = base.sides or secOf.sides}
    if b.form == "rect" then
        p.pts, p.bulge = secRing("rect", b.size, b.depth), {0.0, 0.0, 0.0, 0.0}
    elseif b.form == "poly" then
        p.pts, p.bulge = secRing("poly", b.size, nil, b.sides), {}
        for i = 1, #p.pts do p.bulge[i] = 0.0 end
    else
        p.pts, p.bulge = {{b.size / 2.0, 0}, {-b.size / 2.0, 0}}, {0.5, 0.5}
    end
    local k1 = (b.form == "ellipse") and b.depth / b.size or 1.0
    for _, r in ipairs(p.rings) do r.sv = r.sv * k1 / k0 end
    p.base, p.rounds, p.seam = b, nil, nil
    return p
end

local function secFlat(sec)
    return sec ~= nil and (sec.form == "square" or sec.form == "rect" or sec.form == "poly")
end

local function bar(out, p, o, face, band)
    local pts = barPath(p, o)
    local n   = #pts
    if n < 2 then return end
    local closed = p.closed == true and n > 2
    local r      = p.r
    local sec    = p.sec
    local ry     = (sec and sec.form == "ellipse" and sec.depth) and sec.depth / 2.0 or nil
    local sides  = math.max(barSides[1], math.min(barSides[2], math.ceil(2.0 * math.pi * math.max(r, ry or r) / (o.low and barStep * 2.0 or barStep))))
    local T      = {}
    for i = 1, n do
        local prev = pts[i - 1] or (closed and pts[n]) or pts[i]
        local nxt  = pts[i + 1] or (closed and pts[1]) or pts[i]
        local t    = nxt - prev
        T[i]       = (t:length() > tiny) and t:normalized() or vec3(0, 0, 1)
    end
    local ref = math.abs(T[1].z) < 0.9 and vec3(0, 0, 1) or vec3(1, 0, 0)
    local N   = {(ref - T[1] * ref:dot(T[1])):normalized()}
    for i = 2, n do
        local q = N[i - 1] - T[i] * N[i - 1]:dot(T[i])
        N[i]    = (q:length() > tiny) and q:normalized() or N[i - 1]
    end
    local s    = surface(out, p, face or "side", band)
    local G, U = {}, {}
    local len  = 0.0
    local rows = closed and n + 1 or n
    local ring = secFlat(sec) and secRing(sec.form, 2.0 * r, sec.depth, sec.sides) or nil
    local lens = {}
    for ii = 1, rows do
        local i = (ii - 1) % n + 1
        if ii > 1 then len = len + (pts[i] - pts[(ii - 2) % n + 1]):length() end
        lens[ii]   = len
        local B    = T[i]:cross(N[i])
        local prev = pts[i - 1] or (closed and pts[n])
        local nxt  = pts[i + 1] or (closed and pts[1])
        local mit  = nil
        if prev and nxt then
            local d1, d2 = (pts[i] - prev):normalized(), (nxt - pts[i]):normalized()
            local c      = math.max(0.3, math.sqrt(math.max(0.0, (1.0 + d1:dot(d2)) / 2.0)))
            local bend   = d2 - d1
            if bend:length() > 1e-6 then mit = {dir = bend:normalized(), k = 1.0 / c} end
        end
        G[ii], U[ii] = {}, {}
        if ring then
            for j, q in ipairs(ring) do
                local off = N[i] * q[1] + B * q[2]
                local k   = mit and (1.0 + (mit.k - 1.0) * math.abs(off:normalized():dot(mit.dir))) or 1.0
                G[ii][j]  = pts[i] + off * k
            end
            G[ii][#ring + 1] = G[ii][1]
        else
            for j = 0, sides do
                local a = j / sides * math.pi * 2.0
                if ry then
                    local off = N[i] * (math.cos(a) * r) + B * (math.sin(a) * ry)
                    local k   = mit and (1.0 + (mit.k - 1.0) * math.abs(off:normalized():dot(mit.dir))) or 1.0
                    G[ii][j + 1] = pts[i] + off * k
                    U[ii][j + 1] = {(r + ry) / 2.0 * a, len}
                else
                    local dir = N[i] * math.cos(a) + B * math.sin(a)
                    local k   = mit and (1.0 + (mit.k - 1.0) * math.abs(dir:dot(mit.dir))) or 1.0
                    G[ii][j + 1] = pts[i] + dir * (r * k)
                    U[ii][j + 1] = {r * a, len}
                end
            end
        end
    end
    local cols = ring and #ring or sides
    if ring then
        local at = 0.0
        for j = 1, cols do
            local q, q2  = ring[j], ring[j % cols + 1]
            local w      = math.sqrt((q2[1] - q[1]) ^ 2 + (q2[2] - q[2]) ^ 2)
            local G2, U2 = {}, {}
            for ii = 1, rows do G2[ii], U2[ii] = {G[ii][j], G[ii][j + 1]}, {{at, lens[ii]}, {at + w, lens[ii]}} end
            grid(s, G2, U2, p.flip == true)
            at = at + w
        end
    else
        grid(s, G, U, p.flip == true)
    end
    if closed then return end
    for e, i in ipairs({1, n}) do
        local row = G[(e == 1) and 1 or rows]
        local c   = pts[i]
        for j = 1, cols do
            local A, Bv = row[j], row[j + 1]
            if (e == 1) == (p.flip == true) then flat(s, c, A, Bv, {0, 0}, {r, 0}, {r, r}) else flat(s, c, Bv, A, {0, 0}, {r, r}, {r, 0}) end
        end
    end
end

-- =============================================================================
-- SUPPORTS
-- =============================================================================

local function spread(a, b, gap, count)
    local L = b - a
    if L < 1e-6 then return {(a + b) / 2.0} end
    local n = count or math.max(2, math.ceil(L / gap - 1e-6) + 1)
    if n <= 1 then return {(a + b) / 2.0} end
    local out = {}
    for k = 0, n - 1 do out[#out + 1] = a + L * k / (n - 1) end
    return out
end

local function gap2(a, b)
    return math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
end

local function box2(list)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(list) do
        lx, ly = math.min(lx, q[1]), math.min(ly, q[2])
        hx, hy = math.max(hx, q[1]), math.max(hy, q[2])
    end
    return lx, ly, hx, hy
end

local function legRing(p, o)
    local path = outlineOf(p, o)
    local ring = {}
    for _, q in ipairs(path) do
        local last = ring[#ring]
        if not last or (q[1] - last[1]) ^ 2 + (q[2] - last[2]) ^ 2 > 1e-10 then ring[#ring + 1] = q end
    end
    if #ring > 1 and (ring[1][1] - ring[#ring][1]) ^ 2 + (ring[1][2] - ring[#ring][2]) ^ 2 < 1e-10 then ring[#ring] = nil end
    local d = p.legs.inset
    if d > 1e-6 and #ring >= 3 then
        local lx, ly, hx, hy = box2(ring)
        d                    = math.min(d, (hx - lx) * 0.45, (hy - ly) * 0.45)
        local inner          = inset(ring, d)
        if area2(inner) > 1e-9 then ring = inner end
    end
    return ring, path
end

local function legSpots(p, o)
    local l = p.legs
    if not l then return {}, {} end
    local ring, path = legRing(p, o)
    if #ring < 3 then return {}, {} end
    local spots, beams = {}, {}
    local lay          = l.lay
    if lay == "hand" then
        local lx, ly, hx, hy = box2(path)
        for _, f in ipairs(l.pts or {}) do spots[#spots + 1] = {lx + (hx - lx) * f[1], ly + (hy - ly) * f[2]} end
        return spots, beams
    end
    if lay == "mid" then
        local lx, ly, hx, hy = box2(path)
        local function from(lo, hi)
            local c, half, list = (lo + hi) / 2.0, (hi - lo) / 2.0, {}
            local k             = l.gap / 2.0
            while half - k >= l.inset - 1e-9 do
                list[#list + 1] = c - k
                list[#list + 1] = c + k
                k               = k + l.gap
            end
            if #list == 0 then return {c} end
            table.sort(list)
            return list
        end
        local xs, ys = from(lx, hx), from(ly, hy)
        local long   = (hx - lx) >= (hy - ly)
        for _, b in ipairs(long and ys or xs) do
            local row = {}
            for _, a in ipairs(long and xs or ys) do
                local q  = long and {a, b} or {b, a}
                local cx = (lx + hx) / 2.0
                local cy = (ly + hy) / 2.0
                if inside2(ring, {q[1] + (cx - q[1]) * 1e-4, q[2] + (cy - q[2]) * 1e-4}) then
                    spots[#spots + 1] = q
                    row[#row + 1]     = q
                end
            end
            for j = 1, #row - 1 do beams[#beams + 1] = {row[j], row[j + 1]} end
        end
        return spots, beams
    end
    local corners = {}
    for i = 1, #ring do
        if turnAt(ring, i) < creaseCos then corners[#corners + 1] = i end
    end
    if lay == "corners" and #corners >= 3 then
        for _, i in ipairs(corners) do spots[#spots + 1] = {ring[i][1], ring[i][2]} end
        for i = 1, #ring do beams[#beams + 1] = {ring[i], ring[i % #ring + 1]} end
    elseif lay == "edge" or lay == "corners" then
        local n     = #ring
        local total = 0.0
        for i = 1, n do total = total + gap2(ring[i], ring[i % n + 1]) end
        local marks = (#corners > 0) and corners or {1}
        local count = (lay == "corners") and 4 or ((l.keep == "count") and math.max(#marks, l.nu) or nil)
        for k, i0 in ipairs(marks) do
            local i1  = marks[k % #marks + 1]
            local run = {ring[i0]}
            local i   = i0
            repeat
                i = i % n + 1
                run[#run + 1] = ring[i]
            until i == i1
            local acc = {0.0}
            for j = 2, #run do acc[j] = acc[j - 1] + gap2(run[j - 1], run[j]) end
            local L = acc[#acc]
            local m = count and math.max(1, math.floor(count * L / math.max(total, 1e-9) + 0.5)) or math.max(1, math.ceil(L / l.gap - 1e-6))
            for c = 0, m - 1 do
                local sAt = L * c / m
                local j   = 2
                while j < #acc and acc[j] < sAt do j = j + 1 end
                local a, b = run[j - 1], run[j]
                local t    = (acc[j] - acc[j - 1] > 1e-9) and (sAt - acc[j - 1]) / (acc[j] - acc[j - 1]) or 0.0
                spots[#spots + 1] = {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t}
            end
        end
        for i = 1, n do beams[#beams + 1] = {ring[i], ring[i % n + 1]} end
        return spots, beams
    else
        local lx, ly, hx, hy = box2(ring)
        local long           = (hx - lx) >= (hy - ly)
        local b0, b1         = ly, hy
        if not long then b0, b1 = lx, hx end
        local function spansAt(bv)
            local xs = {}
            for i = 1, #ring do
                local q, r   = ring[i], ring[i % #ring + 1]
                local qa, qb = long and q[1] or q[2], long and q[2] or q[1]
                local ra, rb = long and r[1] or r[2], long and r[2] or r[1]
                if (qb > bv) ~= (rb > bv) then xs[#xs + 1] = qa + (ra - qa) * (bv - qb) / (rb - qb) end
            end
            table.sort(xs)
            local out, total = {}, 0.0
            for k = 1, #xs - 1, 2 do
                out[#out + 1] = {xs[k], xs[k + 1]}
                total         = total + xs[k + 1] - xs[k]
            end
            return out, total
        end
        local eps  = (b1 - b0) * 1e-5 + 1e-7
        local most = 0.0
        for k = 0, 32 do
            local _, t = spansAt(b0 + eps + (b1 - b0 - 2.0 * eps) * k / 32)
            most       = math.max(most, t)
        end
        local count = l.keep == "count"
        local bs    = (lay == "rows") and spread(b0, b1, l.gap, l.nv) or spread(b0, b1, l.gap, count and l.nv or nil)
        local mid   = (b0 + b1) / 2.0
        for k, bv in ipairs(bs) do
            bv = math.max(b0 + eps, math.min(b1 - eps, bv))
            if #bs > 1 and (k == 1 or k == #bs) then
                local _, t = spansAt(bv)
                if t < most * 0.5 then
                    local inner, outer = mid, bv
                    for _ = 1, 24 do
                        local m2    = (inner + outer) / 2.0
                        local _, t2 = spansAt(m2)
                        if t2 >= most * 0.5 then inner = m2 else outer = m2 end
                    end
                    bv = inner
                end
            end
            bs[k] = bv
        end
        for _, bv in ipairs(bs) do
            for _, sp in ipairs((spansAt(bv))) do
                local row = {}
                for _, av in ipairs(spread(sp[1], sp[2], l.gap, count and l.nu or nil)) do
                    spots[#spots + 1] = long and {av, bv} or {bv, av}
                    row[#row + 1]     = spots[#spots]
                end
                for j = 1, #row - 1 do beams[#beams + 1] = {row[j], row[j + 1]} end
            end
        end
    end
    return spots, beams
end

local function legTop(p)
    local h = p.rings[1].h
    for _, r in ipairs(p.rings) do h = math.min(h, r.h) end
    return h
end

local function quad(s, a, b, c, d, want, ax, ay)
    local n = (b - a):cross(c - a)
    if n:length() < 1e-12 then return end
    if n:dot(want) < 0 then a, b, c, d = a, d, c, b end
    local function uv(q) return {q:dot(ax), q:dot(ay)} end
    flat(s, a, b, c, uv(a), uv(b), uv(c))
    flat(s, a, c, d, uv(a), uv(c), uv(d))
end

local function post(s, top, u, v, n, l, len, o)
    local bot = top - n * len
    if secFlat(l) then
        local cs = {}
        for j, q in ipairs(secRing(l.form, l.size, l.depth, l.sides)) do cs[j] = u * q[1] + v * q[2] end
        local m = #cs
        for j = 1, m do
            local a, b = cs[j], cs[j % m + 1]
            local side = (a + b):normalized()
            quad(s, bot + a, bot + b, top + b, top + a, side, (b - a):normalized(), n)
        end
        if m == 4 then
            quad(s, bot + cs[1], bot + cs[2], bot + cs[3], bot + cs[4], n * -1.0, u, v)
            quad(s, top + cs[1], top + cs[2], top + cs[3], top + cs[4], n, u, v)
            return
        end
        local function uv(q) return {q:dot(u), q:dot(v)} end
        for j = 1, m do
            local a, b = cs[j], cs[j % m + 1]
            flat(s, bot, bot + b, bot + a, {0, 0}, uv(b), uv(a))
            flat(s, top, top + a, top + b, {0, 0}, uv(a), uv(b))
        end
        return
    end
    local r     = l.size / 2.0
    local ry    = (l.form == "ellipse" and l.depth) and l.depth / 2.0 or nil
    local sides = o.low and legOf.sides[2] or legOf.sides[1]
    local G, U  = {{}, {}}, {{}, {}}
    for j = 0, sides do
        local a = 2.0 * math.pi * j / sides
        if ry then
            local off = u * (math.cos(a) * r) + v * (math.sin(a) * ry)
            G[1][j + 1], G[2][j + 1] = bot + off, top + off
            U[1][j + 1], U[2][j + 1] = {(r + ry) / 2.0 * a, 0.0}, {(r + ry) / 2.0 * a, len}
        else
            local dir = u * math.cos(a) + v * math.sin(a)
            G[1][j + 1], G[2][j + 1] = bot + dir * r, top + dir * r
            U[1][j + 1], U[2][j + 1] = {r * a, 0.0}, {r * a, len}
        end
    end
    grid(s, G, U, false)
    for j = 1, sides do
        local A, B = G[1][j], G[1][j + 1]
        flat(s, bot, B, A, {0, 0}, {r, r}, {r, 0})
        local C, D = G[2][j], G[2][j + 1]
        flat(s, top, C, D, {0, 0}, {r, 0}, {r, r})
    end
end

local function beam(s, a, b, top, w, h, n)
    local d = b - a
    if d:length() < 1e-6 then return end
    local t              = d:normalized()
    local side           = t:cross(n):normalized() * (w / 2.0)
    local lo             = n * -h
    local A1, A2, B1, B2 = a - side + top, a + side + top, b - side + top, b + side + top
    local a1, a2, b1, b2 = A1 + lo, A2 + lo, B1 + lo, B2 + lo
    quad(s, a1, b1, B1, A1, side * -1.0, t, n)
    quad(s, a2, b2, B2, A2, side, t, n)
    quad(s, a1, b1, b2, a2, n * -1.0, t, side:normalized())
    quad(s, A1, B1, B2, A2, n, t, side:normalized())
    quad(s, a1, a2, A2, A1, t * -1.0, side:normalized(), n)
    quad(s, b1, b2, B2, B1, t, side:normalized(), n)
end

local function beamRound(s, a, b, top, l, w, h, n)
    local d = b - a
    if d:length() < 1e-6 then return end
    local t    = d:normalized()
    local side = t:cross(n):normalized()
    local k    = (l.bform == "poly") and l.bsides or legOf.beamSides
    local ry   = (l.bform == "round") and w / 2.0 or h / 2.0
    local mid  = top - n * (h / 2.0)
    local A, B = {}, {}
    for j = 1, k do
        local ang = 2.0 * math.pi * (j - 0.5) / k
        local off = side * (math.cos(ang) * w / 2.0) + n * (math.sin(ang) * ry) + mid
        A[j], B[j] = a + off, b + off
    end
    for j = 1, k do
        local m   = j % k + 1
        local out = ((A[j] + A[m]) * 0.5 - (a + mid)):normalized()
        quad(s, A[j], B[j], B[m], A[m], out, t, (A[m] - A[j]):normalized())
    end
    for j = 2, k - 1, 2 do
        local m = math.min(j + 2, k)
        quad(s, A[1], A[j], A[j + 1], A[m], t * -1.0, side, n)
        quad(s, B[1], B[j], B[j + 1], B[m], t, side, n)
    end
end

local function legOwn(l, i)
    return (l.lay == "hand" and l.pts and l.pts[i] and l.pts[i][3]) or l
end

local function legFrac(p, a, b)
    local lx, ly, hx, hy = box2(outlineOf(p))
    return {(a - lx) / math.max(hx - lx, 1e-6), (b - ly) / math.max(hy - ly, 1e-6)}
end

local function deckLegs(len)
    local l = {len = len}
    for k, v in pairs(legOf.deck) do l[k] = v end
    return cleanLegs(l)
end

local function legsToHand(p)
    local l = p.legs
    if l.lay ~= "hand" then
        local pts = {}
        for _, x in ipairs(legSpots(p)) do pts[#pts + 1] = legFrac(p, x[1], x[2]) end
        l.pts, l.lay, l.lens = pts, "hand", nil
    end
    return l.pts
end

local function setLegOwn(p, list, sec)
    local pts = legsToHand(p)
    local own = sec and cleanSec(sec)
    if own then own.size = num(sec.size, 0.02, 5.0, p.legs.size) end
    for _, i in ipairs(list) do
        if pts[i] then pts[i][3] = own and deepcopy(own) or nil end
    end
end

local function legsBuild(out, p, o)
    local l            = p.legs
    local O, u, v, n   = frameOf(p)
    local spots, beams = legSpots(p, o)
    if #spots == 0 then return end
    local h0 = legTop(p)
    if p.station then
        for i, q in ipairs(spots) do
            local top = O + u * q[1] + v * q[2] + n * h0
            local len = l.len
            if l.down == "ground" then len = (o.ground and o.ground(top, legOwn(l, i))) or (l.lens and l.lens[i]) or l.len end
            M.pillar(out, p, top, u, v, n, math.max(0.5, len))
        end
        return
    end
    local bh = l.beams and (l.bdepth or l.beam * legOf.beamH) or 0.0
    local s  = surface(out, p, "legs")
    for i, q in ipairs(spots) do
        local top = O + u * q[1] + v * q[2] + n * h0
        local f   = legOwn(l, i)
        local len = l.len
        if l.down == "ground" then len = (o.ground and o.ground(top, f)) or (l.lens and l.lens[i]) or l.len end
        post(s, top, u, v, n, f, math.max(0.05, len), o)
    end
    if not l.beams then return end
    local sb   = surface(out, p, "beams")
    local wide = l.lay ~= "edge" and l.lay ~= "corners"
    for _, e in ipairs(beams) do
        local a, b = O + u * e[1][1] + v * e[1][2], O + u * e[2][1] + v * e[2][2]
        if wide then
            local t = (b - a):normalized() * (l.size / 2.0)
            a, b    = a - t, b + t
        end
        if l.bform then beamRound(sb, a, b, n * h0, l, l.beam, bh, n) else beam(sb, a, b, n * h0, l.beam, bh, n) end
    end
end

-- =============================================================================
-- RAILINGS
-- =============================================================================

local function railPosts(pts, closed, gap)
    local n = #pts
    if n < 2 then return {} end
    local bends = {}
    for i = 1, n do
        local edge = not closed and (i == 1 or i == n)
        local bent = false
        if not edge and (closed or (i > 1 and i < n)) then
            local d1, d2 = pts[i] - pts[(i - 2) % n + 1], pts[i % n + 1] - pts[i]
            bent         = d1:length() > 1e-9 and d2:length() > 1e-9 and d1:normalized():dot(d2:normalized()) < creaseCos
        end
        if edge or bent then bends[#bends + 1] = i end
    end
    if #bends == 0 then bends = {1} end
    local out   = {}
    local count = closed and #bends or (#bends - 1)
    for k = 1, count do
        local i0, i1 = bends[k], bends[k % #bends + 1]
        local run    = {pts[i0]}
        local i      = i0
        repeat
            i             = i % n + 1
            run[#run + 1] = pts[i]
        until i == i1
        local acc = {0.0}
        for j = 2, #run do acc[j] = acc[j - 1] + (run[j] - run[j - 1]):length() end
        local L = acc[#acc]
        local m = math.max(1, math.ceil(L / gap - 1e-6))
        for c = 0, m - 1 do
            local at = L * c / m
            local j  = 2
            while j < #acc and acc[j] < at do j = j + 1 end
            local seg = acc[j] - acc[j - 1]
            local t   = (seg > 1e-9) and (at - acc[j - 1]) / seg or 0.0
            out[#out + 1] = run[j - 1] + (run[j] - run[j - 1]) * t
        end
    end
    if not closed then out[#out + 1] = pts[n] end
    return out
end

local function railPost(r)
    local f = r.pf
    return {form = f and f.form or "square", size = r.post, depth = f and f.depth or nil, sides = f and f.sides or nil}
end

local function railDropAt(posts, drops, q)
    local best, d = math.huge, 0.0
    for i = 1, #posts - 1 do
        local a, b = posts[i], posts[i + 1]
        local ab   = vec3(b.x - a.x, b.y - a.y, 0)
        local t    = math.max(0.0, math.min(1.0, vec3(q.x - a.x, q.y - a.y, 0):dot(ab) / math.max(1e-12, ab:dot(ab))))
        local gap  = (vec3(q.x - a.x, q.y - a.y, 0) - ab * t):length()
        if gap < best then best, d = gap, drops[i] + (drops[i + 1] - drops[i]) * t end
    end
    return d
end

local function lineCurve(l, len)
    local sharp = {}
    for _, i in ipairs(l.sharp or {}) do sharp[i] = true end
    local pts = {}
    for i, q in ipairs(l.pts) do pts[i] = vec3(q[1] * len, q[2], 0.0) end
    local m   = #pts
    local out = {pts[1]}
    for i = 1, m - 1 do
        local a, b = pts[i], pts[i + 1]
        local ra   = i > 1 and not sharp[i]
        local rb   = i + 1 < m and not sharp[i + 1]
        if ra or rb then
            for _, q in ipairs(C.softPoints(ra and pts[i - 1] or (a * 2.0 - b), a, b, rb and pts[i + 2] or (b * 2.0 - a), railOf.lineStep)) do out[#out + 1] = q end
        end
        out[#out + 1] = b
    end
    return out
end

local function railStyle(out, p, o, posts, drops, closed, n)
    local m     = #posts
    local spans = closed and m or m - 1
    for k = 1, spans do
        local A, B   = posts[k], posts[k % m + 1]
        local dA, dB = drops[k], drops[k % m + 1]
        local d      = B - A
        local len    = d:length()
        if len > 1e-6 then
            for j, l in ipairs(p.railing.lines) do
                local path = {}
                for i, q in ipairs(lineCurve(l, len)) do
                    local s = q.x / len
                    path[i] = plain(A + d * s + n * (q.y - (dA + (dB - dA) * s)))
                end
                bar(out, {id = p.id, path = path, r = l.r, sec = l.sec}, o, "rail", j)
            end
        end
    end
end

local function railWall(out, p, bots, tops, closed)
    local s, m = surface(out, p, "rail", nil, nil, "col"), #bots
    local half = railOf.wall / 2.0
    for k = 1, closed and m or m - 1 do
        local j = k % m + 1
        local d = vec3(bots[j].x - bots[k].x, bots[j].y - bots[k].y, 0)
        if d:length() > 1e-4 then
            d            = d:normalized()
            local side   = vec3(-d.y, d.x, 0) * half
            local e      = d * half
            local A0, B0 = bots[k] - e - vec3(0, 0, railOf.wallSink), bots[j] + e - vec3(0, 0, railOf.wallSink)
            local A1, B1 = tops[k] - e, tops[j] + e
            local c      = {A0 - side, B0 - side, B0 + side, A0 + side, A1 - side, B1 - side, B1 + side, A1 + side}
            local mid    = vec3(0, 0, 0)
            for _, q in ipairs(c) do mid = mid + q end
            mid = mid / 8
            for _, f in ipairs({{1, 2, 3, 4}, {5, 6, 7, 8}, {1, 2, 6, 5}, {2, 3, 7, 6}, {3, 4, 8, 7}, {4, 1, 5, 8}}) do
                local a, b, cc, dd = c[f[1]], c[f[2]], c[f[3]], c[f[4]]
                if (b - a):cross(cc - a):dot((a + cc) * 0.5 - mid) < 0 then a, b, cc, dd = dd, cc, b, a end
                flat(s, a, b, cc, {0, 0}, {1, 0}, {1, 1})
                flat(s, a, cc, dd, {0, 0}, {1, 1}, {0, 1})
            end
        end
    end
end

local function railOnGround(out, p, o, pts, closed, n, from)
    local r     = p.railing
    local s     = surface(out, p, "rail")
    local posts = railPosts(pts, closed, r.gap)
    local drops = {}
    for i, q in ipairs(posts) do drops[i] = (o.railGround and o.railGround(q)) or (r.drops and r.drops[from + i]) or 0.0 end
    local bots, tops = {}, {}
    for i, q in ipairs(posts) do bots[i], tops[i] = q - n * drops[i], q + n * (r.h - drops[i]) end
    railWall(out, p, bots, tops, closed)
    if r.lines then
        railStyle(out, p, o, posts, drops, closed, n)
        local ref = vec3(1, 0, 0)
        local u   = (ref - n * ref:dot(n)):normalized()
        local v   = n:cross(u)
        for i, q in ipairs(posts) do post(s, q + n * (r.h - drops[i]), u, v, n, railPost(r), r.h + railOf.sink, o) end
        return #posts
    end
    local side = p.r
    local function tube(h, rad)
        local path = {}
        for i, q in ipairs(posts) do path[i] = plain(q + n * (h - drops[i])) end
        bar(out, {id = p.id, path = path, r = rad, closed = closed or nil, sec = r.rf}, o, "rail")
    end
    tube(r.h, side)
    for k = 1, r.mids do tube(r.h * k / (r.mids + 1), math.max(side * 0.7, railOf.least)) end
    local ref  = vec3(1, 0, 0)
    local u    = (ref - n * ref:dot(n)):normalized()
    local v    = n:cross(u)
    local form = railPost(r)
    for i, q in ipairs(posts) do post(s, q + n * (r.h - drops[i]), u, v, n, form, r.h + railOf.sink, o) end
    if r.bars then
        local thin = {form = "square", size = math.max(railOf.least * 2, r.post * 0.35)}
        for _, q in ipairs(railPosts(pts, closed, railOf.bar)) do post(s, q + n * (r.h - railDropAt(posts, drops, q)), u, v, n, thin, r.h - railOf.low, o) end
    end
    return #posts
end

local function railBuild(out, p, o, pts, closed, n, from)
    local r = p.railing
    if #pts < 2 then return 0 end
    if r.down == "ground" and p.kind == "bar" then return railOnGround(out, p, o, pts, closed, n, from or 0) end
    local tops = {}
    for i, q in ipairs(pts) do tops[i] = q + n * r.h end
    railWall(out, p, pts, tops, closed)
    if r.lines then
        local posts, drops = railPosts(pts, closed, r.gap), {}
        for k in ipairs(posts) do drops[k] = 0.0 end
        railStyle(out, p, o, posts, drops, closed, n)
        local s   = surface(out, p, "rail")
        local ref = math.abs(n.z) > 0.9 and vec3(1, 0, 0) or vec3(0, 0, 1)
        local u   = (ref - n * ref:dot(n)):normalized()
        local v   = n:cross(u)
        for _, q in ipairs(posts) do post(s, q + n * r.h, u, v, n, railPost(r), r.h, o) end
        return
    end
    local s    = surface(out, p, "rail")
    local up   = n * r.h
    local side = p.kind == "bar" and p.r or math.max(0.012, r.post * 0.4)
    local function tube(list, h, rad)
        local path = {}
        for i, q in ipairs(list) do path[i] = plain(q + n * h) end
        bar(out, {id = p.id, path = path, r = rad, closed = closed or nil, sec = r.rf}, o, "rail")
    end
    tube(pts, r.h, side)
    for k = 1, r.mids do tube(pts, r.h * k / (r.mids + 1), side * 0.7) end
    local ref  = math.abs(n.z) > 0.9 and vec3(1, 0, 0) or vec3(0, 0, 1)
    local u    = (ref - n * ref:dot(n)):normalized()
    local v    = n:cross(u)
    local form = railPost(r)
    for _, q in ipairs(railPosts(pts, closed, r.gap)) do post(s, q + up, u, v, n, form, r.h, o) end
    if r.bars then
        local thin = {form = "square", size = math.max(0.01, r.post * 0.35)}
        local lo   = railOf.low
        for _, q in ipairs(railPosts(pts, closed, railOf.bar)) do post(s, q + up, u, v, n, thin, r.h - lo, o) end
    end
end

local function railSplit(pts, closed, cuts)
    if #cuts == 0 then return {{pts = pts, closed = closed}} end
    local n, acc = #pts, {0.0}
    for i = 2, n do acc[i] = acc[i - 1] + (pts[i] - pts[i - 1]):length() end
    local L = acc[n] + (closed and (pts[1] - pts[n]):length() or 0.0)
    if L < 1e-6 then return {} end
    local function at(d)
        if closed then d = d % L end
        d = math.max(0.0, math.min(L, d))
        for i = 2, n do
            if d <= acc[i] + 1e-9 then
                local seg = acc[i] - acc[i - 1]
                return pts[i - 1] + (pts[i] - pts[i - 1]) * ((seg > 1e-9) and (d - acc[i - 1]) / seg or 0.0)
            end
        end
        local seg = L - acc[n]
        return pts[n] + (pts[1] - pts[n]) * ((seg > 1e-9) and (d - acc[n]) / seg or 0.0)
    end
    local list = {}
    for _, c in ipairs(cuts) do list[#list + 1] = {c.s - c.w / 2.0, c.s + c.w / 2.0} end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local from, to = 0.0, L
    if closed then
        from, to = list[1][2], list[1][1] + L
        table.remove(list, 1)
        for _, c in ipairs(list) do
            if c[2] < from then c[1], c[2] = c[1] + L, c[2] + L end
        end
        table.sort(list, function(a, b) return a[1] < b[1] end)
    end
    local keep, cur = {}, from
    for _, c in ipairs(list) do
        if c[1] > cur then keep[#keep + 1] = {cur, math.min(c[1], to)} end
        cur = math.max(cur, c[2])
    end
    if cur < to then keep[#keep + 1] = {cur, to} end
    local out = {}
    for _, k in ipairs(keep) do
        if k[2] - k[1] > railOf.runLeast then
            local run = {at(k[1])}
            for lap = 0, closed and 1 or 0 do
                for i = 1, n do
                    local d = acc[i] + lap * L
                    if d > k[1] + 1e-6 and d < k[2] - 1e-6 then run[#run + 1] = pts[i] end
                end
            end
            run[#run + 1] = at(k[2])
            out[#out + 1] = {pts = run, closed = false}
        end
    end
    return out
end

local function railNear(pts, closed, q)
    local best, bd, acc = nil, math.huge, 0.0
    local n             = #pts
    for i = 1, closed and n or (n - 1) do
        local a, b = pts[i], pts[i % n + 1]
        local d    = b - a
        local l    = d:length()
        local t    = (l > 1e-9) and math.max(0.0, math.min(1.0, (q - a):dot(d) / (l * l))) or 0.0
        local dist = (a + d * t - q):length()
        if dist < bd then best, bd = acc + l * t, dist end
        acc = acc + l
    end
    return best, bd
end

local function railGapPoints(p, o)
    local r = p.railing
    if not (r and r.gaps) then return {} end
    local out = {}
    if p.kind == "bar" then
        for _, g in ipairs(r.gaps) do out[#out + 1] = {s = g.at, w = g.w} end
        return out
    end
    local O, u, v, n = frameOf(p)
    local top        = p.rings[#p.rings].h
    local m          = #p.pts
    local line       = {}
    for i = 1, m do
        for _, q in ipairs(path2({p.pts[i], p.pts[i % m + 1]}, {p.bulge[i] or 0.0, 0.0}, stepOf(o))) do line[#line + 1] = q end
    end
    line[#line + 1] = p.pts[1]
    local acc = {0.0}
    for i = 2, #line do acc[i] = acc[i - 1] + math.sqrt((line[i][1] - line[i - 1][1]) ^ 2 + (line[i][2] - line[i - 1][2]) ^ 2) end
    for _, g in ipairs(r.gaps) do
        local d = math.min(g.at, acc[#acc])
        for i = 2, #line do
            if d <= acc[i] + 1e-9 then
                local seg  = acc[i] - acc[i - 1]
                local t    = (seg > 1e-9) and (d - acc[i - 1]) / seg or 0.0
                local x, y = line[i - 1][1] + (line[i][1] - line[i - 1][1]) * t, line[i - 1][2] + (line[i][2] - line[i - 1][2]) * t
                out[#out + 1] = {q = O + u * x + v * y + n * top, w = g.w}
                break
            end
        end
    end
    return out
end

local function railAt(p, q, o)
    o = o or {}
    if not p.railing then return nil end
    local line, closed = {}, false
    if p.kind == "bar" then
        for i, a in ipairs(barPath(p, o)) do line[i] = vec3(a.x, a.y, 0) end
        closed = p.closed == true
        q      = vec3(q.x, q.y, 0)
    else
        local O, u, v = frameOf(p)
        local m       = #p.pts
        for i = 1, m do
            for _, a in ipairs(path2({p.pts[i], p.pts[i % m + 1]}, {p.bulge[i] or 0.0, 0.0}, stepOf(o))) do line[#line + 1] = vec3(a[1], a[2], 0) end
        end
        line[#line + 1] = vec3(p.pts[1][1], p.pts[1][2], 0)
        q               = vec3((q - O):dot(u), (q - O):dot(v), 0)
    end
    if #line < 2 then return nil end
    return railNear(line, closed, q)
end

local function railPoint(p, d, o)
    o          = o or {}
    local line = {}
    if p.kind == "bar" then
        line = barPath(p, o)
        if p.closed and #line > 2 then line[#line + 1] = line[1] end
    else
        local O, u, v, n = frameOf(p)
        local top        = p.rings[#p.rings].h
        local m          = #p.pts
        for i = 1, m do
            for _, a in ipairs(path2({p.pts[i], p.pts[i % m + 1]}, {p.bulge[i] or 0.0, 0.0}, stepOf(o))) do line[#line + 1] = O + u * a[1] + v * a[2] + n * top end
        end
        line[#line + 1] = O + u * p.pts[1][1] + v * p.pts[1][2] + n * top
    end
    local acc = 0.0
    for i = 2, #line do
        local l = vec3(line[i].x - line[i - 1].x, line[i].y - line[i - 1].y, 0):length()
        if d <= acc + l + 1e-9 or i == #line then
            local t = (l > 1e-9) and math.max(0.0, math.min(1.0, (d - acc) / l)) or 0.0
            return line[i - 1] + (line[i] - line[i - 1]) * t
        end
        acc = acc + l
    end
    return line[1]
end

local function railLen(p, o)
    o = o or {}
    if p.kind == "bar" then
        local pts, L = barPath(p, o), 0.0
        for i = 2, #pts do L = L + (pts[i] - pts[i - 1]):length() end
        if p.closed and #pts > 2 then L = L + (pts[1] - pts[#pts]):length() end
        return L
    end
    local L, m = 0.0, #p.pts
    for i = 1, m do
        local seg = path2({p.pts[i], p.pts[i % m + 1]}, {p.bulge[i] or 0.0, 0.0}, stepOf(o))
        seg[#seg + 1] = p.pts[i % m + 1]
        for k = 2, #seg do L = L + math.sqrt((seg[k][1] - seg[k - 1][1]) ^ 2 + (seg[k][2] - seg[k - 1][2]) ^ 2) end
    end
    return L
end

local function railRuns(p, o, pts, closed)
    local cuts = {}
    for _, g in ipairs(railGapPoints(p, o)) do
        if g.s then
            cuts[#cuts + 1] = g
        else
            local s, d = railNear(pts, closed, g.q)
            if s and d < railOf.gapReach then cuts[#cuts + 1] = {s = s, w = g.w} end
        end
    end
    return railSplit(pts, closed, cuts)
end

local function railSpots(p, o)
    local out = {}
    if not (p.kind == "bar" and p.railing and p.railing.down == "ground") then return out end
    for _, run in ipairs(railRuns(p, o or {}, barPath(p, o or {}), p.closed == true)) do
        if #run.pts >= 2 then
            for _, q in ipairs(railPosts(run.pts, run.closed, p.railing.gap)) do out[#out + 1] = q end
        end
    end
    return out
end

local function railLines(p, o)
    local r          = p.railing
    local O, u, v, n = frameOf(p)
    local sign       = area2(p.pts) >= 0 and 1.0 or -1.0
    local m          = #p.pts
    local top        = p.rings[#p.rings].h
    local d          = r.post / 2.0 + 0.02
    local runs, cur  = {}, nil
    for i = 1, m do
        if r.sides and r.sides[tostring(i)] then
            local seg = path2({p.pts[i], p.pts[i % m + 1]}, {p.bulge[i] or 0.0, 0.0}, stepOf(o))
            if cur and cur.last == i - 1 then
                for k = 2, #seg do cur.pts[#cur.pts + 1] = seg[k] end
                cur.pts[#cur.pts + 1] = p.pts[i % m + 1]
                cur.last              = i
            else
                cur = {first = i, last = i, pts = {}}
                for _, q in ipairs(seg) do cur.pts[#cur.pts + 1] = q end
                cur.pts[#cur.pts + 1] = p.pts[i % m + 1]
                runs[#runs + 1]       = cur
            end
        end
    end
    if #runs > 1 and runs[1].first == 1 and runs[#runs].last == m then
        local a, b = runs[#runs], runs[1]
        for k = 2, #b.pts do a.pts[#a.pts + 1] = b.pts[k] end
        table.remove(runs, 1)
    end
    local out = {}
    for _, run in ipairs(runs) do
        local list = {}
        for _, q in ipairs(run.pts) do
            local last = list[#list]
            if not last or (q[1] - last[1]) ^ 2 + (q[2] - last[2]) ^ 2 > 1e-10 then list[#list + 1] = q end
        end
        local closed = run.first == 1 and run.last == m and #runs == 1 and #list > 2
        if closed and (list[1][1] - list[#list][1]) ^ 2 + (list[1][2] - list[#list][2]) ^ 2 < 1e-10 then list[#list] = nil end
        local k    = #list
        local pts3 = {}
        for i, q in ipairs(list) do
            local a, b      = list[i - 1] or (closed and list[k]), list[i + 1] or (closed and list[1])
            local nx, ny, c = 0.0, 0.0, 0
            for _, e in ipairs({{a, q}, {q, b}}) do
                if e[1] and e[2] then
                    local dx, dy = e[2][1] - e[1][1], e[2][2] - e[1][2]
                    local l      = math.sqrt(dx * dx + dy * dy)
                    if l > 1e-9 then nx, ny, c = nx - dy / l, ny + dx / l, c + 1 end
                end
            end
            local l = math.sqrt(nx * nx + ny * ny)
            if l > 1e-9 then
                local k2 = (c == 2) and math.min(3.0, 2.0 / l) or 1.0
                nx, ny   = nx / l * d * k2 * sign, ny / l * d * k2 * sign
            end
            pts3[i] = O + u * (q[1] + nx) + v * (q[2] + ny) + n * top
        end
        out[#out + 1] = {pts = pts3, closed = closed, n = n}
    end
    return out
end

-- =============================================================================
-- STAIRS
-- =============================================================================

local function add2(a, b, k)
    k = k or 1.0
    return {a[1] + b[1] * k, a[2] + b[2] * k}
end

local function right2(d)
    return {d[2], -d[1]}
end

function stairOf.ccw(poly)
    local a = 0.0
    for i = 1, #poly do
        local p, q = poly[i], poly[i % #poly + 1]
        a          = a + p[1] * q[2] - q[1] * p[2]
    end
    if a >= 0 then return poly end
    local out = {}
    for i = #poly, 1, -1 do out[#out + 1] = poly[i] end
    return out
end

function stairOf.around(c, from, to, mids)
    local function same(a, b) return (a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 < 1e-10 end
    if same(from, to) then return {to} end
    local function onSeg(q, a, b)
        local ab = {b[1] - a[1], b[2] - a[2]}
        local l2 = ab[1] ^ 2 + ab[2] ^ 2
        if l2 < 1e-12 then return nil end
        local tt = ((q[1] - a[1]) * ab[1] + (q[2] - a[2]) * ab[2]) / l2
        if tt < -1e-6 or tt > 1 - 1e-6 then return nil end
        if (a[1] + ab[1] * tt - q[1]) ^ 2 + (a[2] + ab[2] * tt - q[2]) ^ 2 > 1e-8 then return nil end
        return math.max(0.0, tt)
    end
    local marks = {{q = from, tag = "from"}, {q = to, tag = "to"}, {q = mids[1], tag = "open"}, {q = mids[2], tag = "open"}}
    local ring  = {}
    for i = 1, 4 do
        local a, b = c[i], c[i % 4 + 1]
        ring[#ring + 1] = {q = a, tag = "corner"}
        local here = {}
        for _, m in ipairs(marks) do
            local tt = onSeg(m.q, a, b)
            if tt then here[#here + 1] = {t = tt, m = m} end
        end
        table.sort(here, function(x, y) return x.t < y.t end)
        for _, h in ipairs(here) do ring[#ring + 1] = {q = h.m.q, tag = h.m.tag} end
    end
    local fi, ti
    for i, e in ipairs(ring) do
        if e.tag == "from" and not fi then fi = i end
        if e.tag == "to" and not ti then ti = i end
    end
    if not (fi and ti) then return {to} end
    local best, bl = nil, math.huge
    for _, dir in ipairs({1, -1}) do
        local list, ok, l = {}, true, 0.0
        local i, prev     = fi, from
        while i ~= ti do
            i       = (i - 1 + dir) % #ring + 1
            local e = ring[i]
            if e.tag == "open" then
                ok = false
                break
            end
            if not same(prev, e.q) then
                l               = l + gap2(prev, e.q)
                list[#list + 1] = e.q
            end
            prev = e.q
        end
        if ok and l < bl then best, bl = list, l end
    end
    return best or {to}
end

local function stairsOf(p)
    local pts      = p.pts
    local a, b, d4 = pts[1], pts[2], pts[4]
    local W        = gap2(a, b)
    local Lp       = gap2(a, d4)
    if W < 1e-3 or Lp < 1e-3 then return nil end
    local d       = {(d4[1] - a[1]) / Lp, (d4[2] - a[2]) / Lp}
    local rg      = right2(d)
    local sx      = {(b[1] - a[1]) / W, (b[2] - a[2]) / W}
    local P       = (sx[1] * rg[1] + sx[2] * rg[2] > 0) and {a[1], a[2]} or {b[1], b[2]}
    local flights = flightsOf(p)
    local hf      = p.h / flights
    local k       = stepCount(p)
    local r       = hf / k
    local t       = p.fit and stairOf.treadFor(r) or (Lp / k)
    local L       = k * t
    local D       = p.land or W
    local gap     = p.gap or stairOf.gap
    local turn    = (p.turn == -1) and -1 or 1
    local layout  = p.layout or "straight"
    local out     = {W = W, L = L, k = k, r = r, t = t, hf = hf, flights = {}, lands = {}, D = D, layout = layout}
    local z       = 0.0
    for i = 1, flights do
        local rgi = right2(d)
        out.flights[i] = {P = P, d = d, rg = rgi, z0 = z}
        z          = z + hf
        local E    = add2(P, d, L)
        local last = i == flights
        local land = {z = z, inL = E, inR = add2(E, rgi, W)}
        if last then
            if flights > 1 and not p.noTop then
                land.c   = {E, add2(E, d, D), add2(add2(E, d, D), rgi, W), add2(E, rgi, W)}
                land.top = true
                out.lands[#out.lands + 1] = land
            end
        else
            local nP, nd
            if layout == "u" then
                local span = 2.0 * W + gap
                if turn == 1 then
                    land.c = {E, add2(E, d, D), add2(add2(E, d, D), rgi, span), add2(E, rgi, span)}
                    nP     = add2(E, rgi, span)
                else
                    local s0 = add2(E, rgi, -(W + gap))
                    land.c   = {s0, add2(s0, d, D), add2(add2(E, d, D), rgi, W), add2(E, rgi, W)}
                    nP       = add2(E, rgi, -gap)
                end
                nd = {-d[1], -d[2]}
            elseif layout == "l" then
                land.c = {E, add2(E, d, W), add2(add2(E, d, W), rgi, W), add2(E, rgi, W)}
                if turn == 1 then
                    nP, nd = add2(add2(E, d, W), rgi, W), rgi
                else
                    nP, nd = E, {-rgi[1], -rgi[2]}
                end
            else
                land.c = {E, add2(E, d, D), add2(add2(E, d, D), rgi, W), add2(E, rgi, W)}
                nP, nd = add2(E, d, D), d
            end
            local nrg = right2(nd)
            land.outL = nP
            land.outR = add2(nP, nrg, W)
            out.lands[#out.lands + 1] = land
            P, d = nP, nd
        end
        out.flights[i].land = land
    end
    out.top = z
    return out
end

local function quadOut(sf, list, outward, flip, ax, ay)
    local A = list[1]
    local n = (list[2] - A):cross(list[3] - A)
    if n:length() < 1e-12 then
        if #list < 4 then return end
        n = (list[3] - A):cross(list[4] - A)
    end
    local rev = n:dot(outward) < 0
    if flip then rev = not rev end
    local t1 = (list[2] - A)
    if t1:length() < 1e-9 then t1 = list[3] - A end
    t1       = t1:normalized()
    local t2 = outward:normalized():cross(t1)
    if ax then t1, t2 = ax, ay end
    local function uv(X) return {X:dot(t1), X:dot(t2)} end
    for i = 2, #list - 1 do
        local B, C = list[i], list[i + 1]
        if rev then B, C = C, B end
        flat(sf, A, B, C, uv(A), uv(B), uv(C))
    end
end

local function stairsBetween(a, b, w)
    local lo, hi = a, b
    if b.z < a.z then lo, hi = b, a end
    local dx, dy = hi.x - lo.x, hi.y - lo.y
    local L, h   = math.sqrt(dx * dx + dy * dy), hi.z - lo.z
    if L < stairOf.tread[1] or h < stepRise / 2.0 then return nil, "the two points are too close: the top one needs to be higher and further away" end
    local d   = {dx / L, dy / L}
    local rg  = right2(d)
    local c   = {-rg[1] * w / 2.0, -rg[2] * w / 2.0}
    local p   = newSteps(lo, vec3(1, 0, 0), vec3(0, 1, 0), {c, add2(c, rg, w), add2(add2(c, rg, w), d, L), add2(c, d, L)}, nil, h)
    p.fit     = nil
    local why = (L / stepCount(p) < stairOf.tread[1]) and "too steep for comfortable steps: move the top point further away" or nil
    return p, why
end

local function stairsBuild(out, p)
    local S0 = stairsOf(p)
    if not S0 then return end
    local O, u, v, n                  = frameOf(p)
    local flip                        = p.flip == true
    local style                       = p.style or "solid"
    local W, L, k                     = S0.W, S0.L, S0.k
    local r, t, hf                    = S0.r, S0.t, S0.hf
    local tread, riser, sideS, bottom = surface(out, p, "tread", nil, nil, "look"), surface(out, p, "riser", nil, nil, "look"), surface(out, p, "side", nil, nil, "look"), surface(out, p, "bottom", nil, nil, "look")
    local landT, landS, landB         = surface(out, p, "tread"), surface(out, p, "side"), surface(out, p, "bottom")
    local ramp                        = surface(out, p, "side", nil, nil, "col")
    local frame, frameL               = surface(out, p, "frame", nil, nil, "look"), surface(out, p, "frame")
    local function W3(q, z) return O + u * q[1] + v * q[2] + n * z end
    local function box(F, x0, x1, s0, s1, z0, z1, sTop, sSide, sBot)
        local function P(x, s, z) return W3(add2(add2(F.P, F.d, s), F.rg, x), z) end
        local dd, rr = u * F.d[1] + v * F.d[2], u * F.rg[1] + v * F.rg[2]
        quadOut(sTop, {P(x0, s0, z1), P(x1, s0, z1), P(x1, s1, z1), P(x0, s1, z1)}, n, flip)
        quadOut(sBot, {P(x0, s0, z0), P(x1, s0, z0), P(x1, s1, z0), P(x0, s1, z0)}, n * -1.0, flip)
        quadOut(sSide, {P(x0, s0, z0), P(x1, s0, z0), P(x1, s0, z1), P(x0, s0, z1)}, dd * -1.0, flip)
        quadOut(sSide, {P(x0, s1, z0), P(x1, s1, z0), P(x1, s1, z1), P(x0, s1, z1)}, dd, flip)
        quadOut(sSide, {P(x0, s0, z0), P(x0, s1, z0), P(x0, s1, z1), P(x0, s0, z1)}, rr * -1.0, flip)
        quadOut(sSide, {P(x1, s0, z0), P(x1, s1, z0), P(x1, s1, z1), P(x1, s0, z1)}, rr, flip)
    end
    local function prism(F, x0, x1, poly, sf)
        local function P(x, s, z) return W3(add2(add2(F.P, F.d, s), F.rg, x), z) end
        local dd, rr  = u * F.d[1] + v * F.d[2], u * F.rg[1] + v * F.rg[2]
        poly          = stairOf.ccw(poly)
        local Pl, ids = {}, {}
        for i, q in ipairs(poly) do
            Pl[i]  = {x = q[1], z = q[2]}
            ids[i] = i
        end
        for _, x in ipairs({x0, x1}) do
            local outw = (x == x0) and (rr * -1.0) or rr
            Window.triFill(Pl, ids, {}, function(i1, i2, i3)
                quadOut(sf, {P(x, Pl[i1].x, Pl[i1].z), P(x, Pl[i2].x, Pl[i2].z), P(x, Pl[i3].x, Pl[i3].z)}, outw, flip, dd, n)
            end)
        end
        local m    = #poly
        local area = 0.0
        for i = 1, m do
            local a, b = poly[i], poly[i % m + 1]
            area       = area + a[1] * b[2] - b[1] * a[2]
        end
        for i = 1, m do
            local a, b   = poly[i], poly[i % m + 1]
            local es, ez = b[1] - a[1], b[2] - a[2]
            if es * es + ez * ez > 1e-12 then
                local ns, nz = ez, -es
                if area < 0 then ns, nz = -ns, -nz end
                local outw = dd * ns + n * nz
                quadOut(sf, {P(x0, a[1], a[2]), P(x1, a[1], a[2]), P(x1, b[1], b[2]), P(x0, b[1], b[2])}, outw, flip)
            end
        end
    end
    local T  = stairOf.thick
    local cf = stairOf[style] or {}
    for _, F in ipairs(S0.flights) do
        local z0 = F.z0
        if style == "solid" or style == "slope" then
            local ch, sh = stairOf.bevel(r, t)
            for j = 1, k do
                local s0, za, zb = (j - 1) * t, z0 + (j - 1) * r, z0 + j * r
                local function P(x, s, z) return W3(add2(add2(F.P, F.d, s), F.rg, x), z) end
                local dd = u * F.d[1] + v * F.d[2]
                local zc = zb - ch
                if zc > za + 1e-6 then quadOut(riser, {P(0, s0, za), P(W, s0, za), P(W, s0, zc), P(0, s0, zc)}, dd * -1.0, flip) end
                if sh > 1e-6 then
                    quadOut(riser, {P(0, s0, zc), P(W, s0, zc), P(W, s0 + sh, zb), P(0, s0 + sh, zb)}, (n * sh - dd * ch):normalized(), flip)
                else
                    quadOut(riser, {P(0, s0, zc), P(W, s0, zc), P(W, s0, zb), P(0, s0, zb)}, dd * -1.0, flip)
                end
                quadOut(tread, {P(0, s0 + sh, zb), P(W, s0 + sh, zb), P(W, s0 + t, zb), P(0, s0 + t, zb)}, n, flip)
            end
            local zb0  = (style == "solid") and 0.0 or math.max(0.0, z0 - T)
            local zb1  = (style == "solid") and 0.0 or (z0 + hf - T)
            local poly = {{0, zb0}}
            local function at(x, z)
                local e = poly[#poly]
                if math.abs(e[1] - x) > 1e-6 or math.abs(e[2] - z) > 1e-6 then poly[#poly + 1] = {x, z} end
            end
            at(0, z0)
            for j = 1, k do
                at((j - 1) * t, z0 + j * r - ch)
                at((j - 1) * t + sh, z0 + j * r)
                at(j * t, z0 + j * r)
            end
            poly[#poly + 1] = {L, zb1}
            poly          = stairOf.ccw(poly)
            local Pl, ids = {}, {}
            for i, q in ipairs(poly) do
                Pl[i], ids[i] = {x = q[1], z = q[2]}, i
            end
            local function P(x, s, z) return W3(add2(add2(F.P, F.d, s), F.rg, x), z) end
            local dd, rr = u * F.d[1] + v * F.d[2], u * F.rg[1] + v * F.rg[2]
            for _, x in ipairs({0, W}) do
                local outw = (x == 0) and (rr * -1.0) or rr
                Window.triFill(Pl, ids, {}, function(i1, i2, i3)
                    quadOut(sideS, {P(x, Pl[i1].x, Pl[i1].z), P(x, Pl[i2].x, Pl[i2].z), P(x, Pl[i3].x, Pl[i3].z)}, outw, flip, dd, n)
                end)
            end
            quadOut(sideS, {P(0, L, zb1), P(W, L, zb1), P(W, L, z0 + hf), P(0, L, z0 + hf)}, dd, flip)
            if z0 > zb0 + 1e-6 then quadOut(sideS, {P(0, 0, zb0), P(W, 0, zb0), P(W, 0, z0), P(0, 0, z0)}, dd * -1.0, flip) end
            local under = (n * L - dd * (zb1 - zb0)):normalized() * -1.0
            if style == "solid" then under = n * -1.0 end
            quadOut(bottom, {P(0, 0, zb0), P(W, 0, zb0), P(W, L, zb1), P(0, L, zb1)}, under, flip)
        else
            local bw, bh, pl = cf.beam, cf.beamH, cf.plate
            local sc         = math.max(0.0, (bh - r) * t / r)
            local poly       = {{0, z0}, {0, z0 + r}, {L - t, z0 + hf}, {L, z0 + hf}, {L, z0 + hf + r - bh}, {math.min(sc, L), z0}}
            if sc >= L then poly = {{0, z0}, {0, z0 + r}, {L - t, z0 + hf}, {L, z0 + hf}, {L, z0}} end
            prism(F, 0, bw, poly, frame)
            prism(F, W - bw, W, poly, frame)
            for j = 1, k do
                local zb = z0 + j * r
                box(F, bw, W - bw, (j - 1) * t, j * t + 0.02, zb - pl, zb, tread, frame, frame)
            end
        end
    end
    for _, F in ipairs(S0.flights) do
        local z0, top = F.z0, F.z0 + hf
        local low
        if style == "solid" then
            low = {{L, 0.0}, {0, 0.0}}
        elseif style == "slope" then
            low = {{L, z0 + hf - T}, {0, math.max(0.0, z0 - T)}}
        else
            local sc = math.max(0.0, (cf.beamH - r) * t / r)
            low      = {{L, z0 + hf + r - cf.beamH}, {math.min(sc, L), z0}}
        end
        local poly = {{-t, z0}, {L - t, top}, {L, top}}
        for _, q in ipairs(low) do
            local e = poly[#poly]
            if math.abs(e[1] - q[1]) > 1e-6 or math.abs(e[2] - q[2]) > 1e-6 then poly[#poly + 1] = q end
        end
        if math.abs(poly[#poly][2] - z0) > 1e-6 or math.abs(poly[#poly][1]) > 1e-6 then poly[#poly + 1] = {0, z0} end
        prism(F, 0, W, poly, ramp)
    end
    for _, ld in ipairs(S0.lands) do
        local c      = ld.c
        local o2     = c[1]
        local ax     = {c[2][1] - c[1][1], c[2][2] - c[1][2]}
        local ay     = {c[4][1] - c[1][1], c[4][2] - c[1][2]}
        local la, lb = math.sqrt(ax[1] ^ 2 + ax[2] ^ 2), math.sqrt(ay[1] ^ 2 + ay[2] ^ 2)
        if la > 1e-6 and lb > 1e-6 then
            local d1 = {ax[1] / la, ax[2] / la}
            local r1 = {ay[1] / lb, ay[2] / lb}
            local F  = {P = o2, d = d1, rg = r1}
            local z  = ld.z
            if style == "solid" then
                box(F, 0, lb, 0, la, 0.0, z, landT, landS, landB)
            elseif style == "slope" then
                box(F, 0, lb, 0, la, z - T, z, landT, landS, landB)
            else
                local pl, ps, bh = cf.plate, cf.post, cf.beamH
                box(F, 0, lb, 0, la, z - pl, z, landT, frameL, frameL)
                box(F, 0, cf.beam, 0, la, z - bh, z - pl, frameL, frameL, frameL)
                box(F, lb - cf.beam, lb, 0, la, z - bh, z - pl, frameL, frameL, frameL)
                for _, q in ipairs({{0, 0}, {lb - ps, 0}, {0, la - ps}, {lb - ps, la - ps}}) do box(F, q[1], q[1] + ps, q[2], q[2] + ps, 0.0, z - bh, frameL, frameL, frameL) end
            end
        end
    end
    if not p.rail or p.rail == "none" then return end
    local rs        = stairOf.railOf[style] or stairOf.railOf.solid
    local sides     = (p.rail == "both") and {"L", "R"} or {(p.rail == "left") and "L" or "R"}
    local frameLike = not (style == "solid" or style == "slope")
    local inset     = frameLike and (cf.beam or 0.0) * 0.5 or (rs.post + stairOf.railIn)
    for _, sd in ipairs(sides) do
        local path, fl = {}, {}
        local sg       = (sd == "L") and 1.0 or -1.0
        local function put(q, z, info)
            local X = W3(q, z)
            local e = path[#path]
            if not e or (X - e):length() > 1e-4 then path[#path + 1] = X end
            if info then fl[#path] = info end
        end
        local function inLand(ld, q)
            local c      = ld.c
            local ax     = {c[2][1] - c[1][1], c[2][2] - c[1][2]}
            local ay     = {c[4][1] - c[1][1], c[4][2] - c[1][2]}
            local la, lb = math.sqrt(ax[1] ^ 2 + ax[2] ^ 2), math.sqrt(ay[1] ^ 2 + ay[2] ^ 2)
            if la < 2 * inset or lb < 2 * inset then return q end
            local d = {q[1] - c[1][1], q[2] - c[1][2]}
            local a = math.max(inset, math.min(la - inset, (d[1] * ax[1] + d[2] * ax[2]) / la))
            local b = math.max(inset, math.min(lb - inset, (d[1] * ay[1] + d[2] * ay[2]) / lb))
            return {c[1][1] + ax[1] / la * a + ay[1] / lb * b, c[1][2] + ax[2] / la * a + ay[2] / lb * b}
        end
        for _, F in ipairs(S0.flights) do
            local base = (sd == "L") and add2(F.P, F.rg, inset) or add2(F.P, F.rg, W - inset)
            local info = {F = F, base = base}
            put(base, F.z0 + r, info)
            put(add2(base, F.d, L - t), F.z0 + hf, info)
            put(add2(base, F.d, L), F.z0 + hf, info)
            local ld = F.land
            if ld and ld.c then
                local from = (sd == "L") and ld.inL or ld.inR
                if ld.top then
                    put(add2(add2(from, F.rg, inset * sg), F.d, S0.D - inset), ld.z)
                else
                    local to   = (sd == "L") and ld.outL or ld.outR
                    local mids = {{(ld.inL[1] + ld.inR[1]) / 2, (ld.inL[2] + ld.inR[2]) / 2}, {(ld.outL[1] + ld.outR[1]) / 2, (ld.outL[2] + ld.outR[2]) / 2}}
                    for _, q in ipairs(stairOf.around(ld.c, from, to, mids)) do put(inLand(ld, q), ld.z) end
                end
            end
        end
        if #path >= 2 and p.railing and p.railing.lines then
            railBuild(out, p, {}, path, false, n)
        elseif #path >= 2 then
            local top, posts, seen = {}, {}, {}
            local function stand(X, info)
                if not info or frameLike then
                    posts[#posts + 1] = {X, X + n * rs.h}
                    return
                end
                local F   = info.F
                local B   = W3(info.base, F.z0)
                local dd  = u * F.d[1] + v * F.d[2]
                local j   = math.max(1, math.min(k, math.floor((X - B):dot(dd) / t) + 1))
                local key = tostring(F) .. ":" .. j
                if seen[key] then return end
                seen[key] = true
                local sc = (j - 1) * t + t * 0.5
                local q  = add2(info.base, F.d, sc)
                local zr = (L - t > 1e-6) and (F.z0 + r + math.min(sc, L - t) / (L - t) * (hf - r)) or (F.z0 + hf)
                posts[#posts + 1] = {W3(q, F.z0 + j * r), W3(q, zr) + n * rs.h}
            end
            for i, X in ipairs(path) do
                top[i] = X + n * rs.h
                local prev  = path[i - 1]
                local slope = prev and fl[i] and fl[i - 1] and fl[i].F == fl[i - 1].F and fl[i] or nil
                if prev and (slope or math.abs(X.z - prev.z) < 1e-3) then
                    local seg = (X - prev):length()
                    local m   = math.floor(seg / stairOf.postGap)
                    for q = 1, m do stand(prev + (X - prev) * (q / (m + 1)), slope) end
                end
                stand(X, fl[i])
            end
            local tops2 = {}
            for i, X in ipairs(path) do tops2[i] = X + n * rs.h end
            railWall(out, p, path, tops2, false)
            local sec = p.light and {form = "square"} or nil
            local rp  = {id = p.id, path = {}, r = rs.r, closed = false, look = true, sec = sec}
            for i, X in ipairs(top) do rp.path[i] = plain(X) end
            bar(out, rp, {}, "rail")
            if rs.mid then
                local mp = {id = p.id, path = {}, r = rs.r * 0.7, closed = false, look = true, sec = sec}
                for i, X in ipairs(path) do mp.path[i] = plain(X + n * (rs.h * 0.5)) end
                bar(out, mp, {}, "rail")
            end
            for _, P2 in ipairs(posts) do bar(out, {id = p.id, path = {plain(P2[1]), plain(P2[2])}, r = rs.post, closed = false, look = true, sec = sec}, {}, "rail") end
        end
    end
end

-- =============================================================================
-- REPEAT
-- =============================================================================

local function polyLen(list, closed)
    local L, n = {0.0}, #list
    for i = 2, closed and n + 1 or n do L[i] = L[i - 1] + (list[(i - 1) % n + 1] - list[i - 1]):length() end
    return L
end

local function pointAt(list, L, s, closed)
    local n     = #list
    local total = L[#L]
    if closed then s = s % total else s = math.max(0.0, math.min(total, s)) end
    for i = 1, #L - 1 do
        if s <= L[i + 1] + 1e-9 then
            local a, b = list[i], list[i % n + 1]
            local t    = (L[i + 1] - L[i] > 1e-9) and (s - L[i]) / (L[i + 1] - L[i]) or 0.0
            return a + (b - a) * t, (b - a):normalized()
        end
    end
    return list[n], (list[n] - list[math.max(1, n - 1)]):normalized()
end

local function nearestOn(list, L, q)
    local best, bs = math.huge, 0.0
    local n        = #list
    for i = 1, #L - 1 do
        local a, b = list[i], list[i % n + 1]
        local d    = b - a
        local l2   = d:dot(d)
        local t    = (l2 > 1e-12) and math.max(0.0, math.min(1.0, (q - a):dot(d) / l2)) or 0.0
        local e    = (a + d * t - q):length()
        if e < best then best, bs = e, L[i] + t * (L[i + 1] - L[i]) end
    end
    return bs
end

local function rimOf(obj, id, at, o)
    local p = pieceOf(obj, id)
    if not (p and p.kind == "body") then return nil end
    local O, u, v, n = frameOf(p)
    local path       = outlineOf(p, o)
    local cx, cy     = centroid(p.pts)
    local r          = (at == "bottom") and p.rings[1] or p.rings[#p.rings]
    local list       = {}
    for i, q in ipairs(path) do list[i] = O + u * (cx + (r.ox or 0) + (q[1] - cx) * r.su) + v * (cy + (r.oy or 0) + (q[2] - cy) * r.sv) + n * r.h end
    return list
end

local function spin(q, c, axis, a)
    local d  = q - c
    local ca = math.cos(a)
    local sa = math.sin(a)
    return c + d * ca + axis:cross(d) * sa + axis * (axis:dot(d) * (1.0 - ca))
end

local function surfBox(list)
    local lo, hi = vec3(math.huge, math.huge, math.huge), vec3(-math.huge, -math.huge, -math.huge)
    for _, s in ipairs(list) do
        for _, q in ipairs(s.verts) do
            lo = vec3(math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z))
            hi = vec3(math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z))
        end
    end
    return lo, hi
end

local function placesOf(obj, p, own, o)
    local r = p.rep
    if not r or r.n < 2 then return nil end
    local lo, hi = surfBox(own)
    if lo.x > hi.x then return nil end
    local mid = (lo + hi) * 0.5
    local out = {}
    if r.kind == "around" then
        local c = r.axis and V(r.axis) or vec3(0, 0, mid.z)
        for k = 1, r.n - 1 do out[#out + 1] = {c = c, axis = vec3(0, 0, 1), a = 2.0 * math.pi * k / r.n, shift = vec3(0, 0, 0)} end
        return out
    end
    local list, closed
    if r.kind == "line" then
        list, closed = {}, false
        for i, q in ipairs(r.path) do list[i] = V(q) end
    else
        list, closed = rimOf(obj, r.of, r.at, o), true
        if not list then return nil end
    end
    local L     = polyLen(list, closed)
    local total = L[#L]
    if total < 1e-6 then return nil end
    local s0     = nearestOn(list, L, mid)
    local p0, t0 = pointAt(list, L, s0, closed)
    local wide   = math.max(hi.x - lo.x, hi.y - lo.y) * 0.5
    local at     = {}
    if r.fit then
        local st    = total / (closed and r.n or (r.n - 1))
        local start = closed and s0 or 0.0
        for k = 0, r.n - 1 do at[#at + 1] = start + st * k end
    else
        local st = (r.gap or 0.0) + wide * 2.0
        for k = 0, r.n - 1 do
            local s = s0 + st * k
            if closed or s <= total + 1e-6 then at[#at + 1] = s end
        end
    end
    local a0 = math.atan2(t0.y, t0.x)
    for _, s in ipairs(at) do
        local q, t = pointAt(list, L, s, closed)
        out[#out + 1] = {c = p0, axis = vec3(0, 0, 1), a = math.atan2(t.y, t.x) - a0, shift = q - p0}
    end
    out.all = true
    return out
end

local function repeated(out, obj, p, from, o)
    local own = {}
    for i = from, #out.list do own[#own + 1] = out.list[i] end
    local places = placesOf(obj, p, own, o)
    if not places then return end
    local list = {}
    if not places.all then list[1] = {c = vec3(0, 0, 0), axis = vec3(0, 0, 1), a = 0.0, shift = vec3(0, 0, 0)} end
    for _, pl in ipairs(places) do list[#list + 1] = pl end
    for _, s in ipairs(own) do
        local b                            = {verts = s.verts, normals = s.normals, uvs = s.uvs, faces = s.faces}
        s.verts, s.normals, s.uvs, s.faces = {}, {}, {}, {}
        for _, pl in ipairs(list) do
            local nv = #s.verts
            for i, q in ipairs(b.verts) do
                s.verts[nv + i]   = plain(spin(V(q), pl.c, pl.axis, pl.a) + pl.shift)
                s.normals[nv + i] = plain(spin(V(b.normals[i]), vec3(0, 0, 0), pl.axis, pl.a))
                s.uvs[nv + i]     = {u = b.uvs[i].u, v = b.uvs[i].v}
            end
            for _, f in ipairs(b.faces) do s.faces[#s.faces + 1] = {v = f.v + nv, n = f.n + nv, u = f.u + nv} end
        end
    end
end

-- =============================================================================
-- BUILD
-- =============================================================================

local station = {lip = 0.1, roof = 0.4, trimU = 8.0, trimIn = {0.01, 0.99}, trimV = {0.72, 0.79}, lipV = 0.8, stripe = {plain = {0.25, 0.75}, trilobite = {0.25, 0.75}, tyrannos = {0.07, 0.93}}, stripeOut = 0.01, plasticV = {0.211, 0.249},
                 glow = {gap = 4.0, edge = 1.0, w = 0.1, l = 0.7, drop = 0.005, uv = {0.25, 0.52}}, signLeast = 4.0,
                 band = {out = 0.012, least = 3.0, cut = 5.4, slant = 1.0, z = {0.13, 0.87}, u = {0.17, 0.60}, v = {0.272, 0.344}},
                 logo = {out = 0.02, x = {-1.31, -0.76}, z = {0.22, 0.77}, u = {0.159, 0.468}, v = {0.351, 0.972}},
                 name = {out = 0.02, x = {-0.74, 1.30}, z = {0.33, 0.67}, u = {0.146, 0.823}, v = {0.043, 0.269}},
                 box = {x = 1.7, z = {0.1, 0.9}, out = 0.1, frame = {0.4865, 0.58}, back = {0.405, 0.528}, inner = {1.6, 0.2, 0.8},
                        logo = {x = {-1.47, -0.84}, z = {0.18, 0.81}, u = {0.402, 0.485}, v = {0.535, 0.619}},
                        name = {x = {-0.82, 1.52}, z = {0.17, 0.82}, u = {0.402, 0.485}, v = {0.506, 0.529}}},
                 post = {w = 0.96, d = 0.64, base = {1.06, 0.78, 0.2}, cap = {1.02, 0.74, 0.2}, u0 = 0.345, uZ = 0.243, v0 = 0.694, vW = 0.12,
                         baseV = {0.468, 0.51}, capV = {0.486, 0.531},
                         plaques = {{face = "v", w = 0.44, z = {1.06, 1.40}, u = {0.133, 0.349}, v = {0.829, 1.0}},
                                    {face = "u", w = 0.27, z = {1.10, 1.51}, u = {0.652, 0.787}, v = {0.795, 1.0}}}}}

local function rawSurface(out, p, face, look)
    local s = surface(out, p, face, nil, nil, look and "look" or nil)
    s.raw   = true
    return s
end

local function rawQuad(s, a, b, c, d, want, ua, ub, uc, ud)
    local nn = (b - a):cross(c - a)
    if nn:length() < 1e-12 then return end
    if nn:dot(want) < 0 then
        flat(s, a, d, c, ua, ud, uc)
        flat(s, a, c, b, ua, uc, ub)
        return
    end
    flat(s, a, b, c, ua, ub, uc)
    flat(s, a, c, d, ua, uc, ud)
end

local function rect(s, at, right, up, e, x0, x1, z0, z1, u0, u1, v0, v1)
    rawQuad(s, at + right * x0 + up * z0, at + right * x1 + up * z0, at + right * x1 + up * z1, at + right * x0 + up * z1, e,
            {u0, v0}, {u1, v0}, {u1, v1}, {u0, v1})
end

local function stationSign(out, p, kind, a, b, O, u, v, n, t)
    local function P(q) return O + u * q[1] + v * q[2] end
    local A, B = P(a), P(b)
    local d    = B - A
    local L    = d:length()
    if L < station.signLeast then return end
    d         = d / L
    local e   = d:cross(n)
    local mid = (A + B) * 0.5
    if kind == "tyrannos" then
        local bd     = station.band
        local half   = math.max(bd.least, L - bd.cut) / 2.0
        local s      = rawSurface(out, p, "brand", true)
        local at     = mid + e * bd.out
        local z0, z1 = bd.z[1] * t, bd.z[2] * t
        local sl     = bd.slant / 2.0
        local q      = {at + d * (-half - sl) + n * z0, at + d * (half + sl) + n * z0, at + d * (half - sl) + n * z1, at + d * (-half + sl) + n * z1}
        local function bu(x) return bd.u[1] + (bd.u[2] - bd.u[1]) * (x + half + sl) / (2.0 * half + 2.0 * sl) end
        rawQuad(s, q[1], q[2], q[3], q[4], e, {bu(-half - sl), bd.v[1]}, {bu(half + sl), bd.v[1]}, {bu(half - sl), bd.v[2]}, {bu(-half + sl), bd.v[2]})
        if 2.0 * half < (station.name.x[2] - station.logo.x[1]) * t then return end
        for _, m in ipairs({station.logo, station.name}) do
            rect(s, mid + e * m.out, d, n, e, m.x[1] * t, m.x[2] * t, m.z[1] * t, m.z[2] * t, m.u[1], m.u[2], m.v[1], m.v[2])
        end
    elseif kind == "trilobite" then
        local bx     = station.box
        local s      = rawSurface(out, p, "sign", true)
        local w      = bx.x * t
        local z0, z1 = bx.z[1] * t, bx.z[2] * t
        local fr     = mid + e * (bx.out * t)
        rect(s, fr, d, n, e, -w, w, z0, z1, bx.frame[1], bx.frame[1], bx.frame[2], bx.frame[2])
        rect(s, fr + e * 0.002, d, n, e, -bx.inner[1] * t, bx.inner[1] * t, bx.inner[2] * t, bx.inner[3] * t, bx.back[1], bx.back[1], bx.back[2], bx.back[2])
        for _, m in ipairs({bx.logo, bx.name}) do
            rect(s, fr + e * 0.004, d, n, e, m.x[1] * t, m.x[2] * t, m.z[1] * t, m.z[2] * t, m.u[1], m.u[2], m.v[1], m.v[2])
        end
        local pl         = rawSurface(out, p, "plastic", true)
        local sv         = station.plasticV
        local out0, out1 = mid, fr
        for _, side in ipairs({{d * -w, d * w, n * z1}, {d * w, d * -w, n * z0}}) do
            rawQuad(pl, out0 + side[1] + side[3], out0 + side[2] + side[3], out1 + side[2] + side[3], out1 + side[1] + side[3], side[3]:normalized(),
                    {0, sv[1]}, {2.0 * w / 4.0, sv[1]}, {2.0 * w / 4.0, sv[2]}, {0, sv[2]})
        end
        for _, x in ipairs({-w, w}) do
            local want = d * ((x > 0) and 1.0 or -1.0)
            rawQuad(pl, out0 + d * x + n * z0, out1 + d * x + n * z0, out1 + d * x + n * z1, out0 + d * x + n * z1, want,
                    {0, sv[1]}, {0, sv[2]}, {(z1 - z0) / 4.0, sv[2]}, {(z1 - z0) / 4.0, sv[1]})
        end
    end
end

local function stationBuild(out, p, o)
    local O, u, v, n = frameOf(p)
    local path       = outlineOf(p, o)
    local t          = p.rings[2].h
    local m          = #path
    local inner      = inset(path, station.lip)
    local zr         = station.roof * t
    local function P(q, z) return O + u * q[1] + v * q[2] + n * z end
    local trim   = rawSurface(out, p, "trim")
    local stripe = rawSurface(out, p, "stripe", true)
    local tv     = station.trimV
    local u0, u1 = station.trimIn[1], station.trimIn[2]
    local z0, z1 = station.stripe[p.station][1] * t, station.stripe[p.station][2] * t
    for i = 1, m do
        local a, b   = path[i], path[i % m + 1]
        local A0, B0 = P(a, 0.0), P(b, 0.0)
        local L      = (B0 - A0):length()
        if L > 1e-6 then
            local e      = ((B0 - A0) / L):cross(n)
            local off    = e * station.stripeOut
            local c0, d0 = P(inner[i], 0.0), P(inner[i % m + 1], 0.0)
            local k      = math.max(1, math.ceil(L / station.trimU - 1e-6))
            for j = 0, k - 1 do
                local A, B  = A0 + (B0 - A0) * (j / k), A0 + (B0 - A0) * ((j + 1) / k)
                local c, dd = c0 + (d0 - c0) * (j / k), c0 + (d0 - c0) * ((j + 1) / k)
                rawQuad(trim, A, B, B + n * t, A + n * t, e, {u0, tv[1]}, {u1, tv[1]}, {u1, tv[2]}, {u0, tv[2]})
                rawQuad(stripe, A + off + n * z0, B + off + n * z0, B + off + n * z1, A + off + n * z1, e, {u0, tv[1]}, {u1, tv[1]}, {u1, tv[2]}, {u0, tv[2]})
                rawQuad(trim, A + n * t, B + n * t, dd + n * t, c + n * t, n, {u0, station.lipV}, {u1, station.lipV}, {u1, station.lipV}, {u0, station.lipV})
                rawQuad(trim, c + n * zr, dd + n * zr, dd + n * t, c + n * t, e * -1.0, {u0, tv[1]}, {u1, tv[1]}, {u1, tv[2]}, {u0, tv[2]})
            end
            stationSign(out, p, p.station, a, b, O, u, v, n, t)
        end
    end
    cap(surface(out, p, "top"), inner, nil, function(q) return P(q, zr) end, true, function(q) return {q:dot(u), q:dot(v)} end)
    cap(surface(out, p, "bottom"), path, nil, function(q) return P(q, 0.0) end, false, function(q) return {q:dot(u), q:dot(v)} end)
    local g    = station.glow
    local keep = inset(path, g.edge)
    if #keep < 3 then return end
    local glow           = rawSurface(out, p, "glow", true)
    local lx, ly, hx, hy = box2(keep)
    local nx, ny         = math.floor((hx - lx) / g.gap - 1e-6), math.floor((hy - ly) / g.gap - 1e-6)
    local x0, y0         = (lx + hx - nx * g.gap) / 2.0, (ly + hy - ny * g.gap) / 2.0
    for ix = 0, nx do
        for iy = 0, ny do
            local q = {x0 + ix * g.gap, y0 + iy * g.gap}
            if inside2(keep, q) then
                local c = P(q, -g.drop)
                rawQuad(glow, c - u * (g.w / 2.0) - v * (g.l / 2.0), c + u * (g.w / 2.0) - v * (g.l / 2.0), c + u * (g.w / 2.0) + v * (g.l / 2.0), c - u * (g.w / 2.0) + v * (g.l / 2.0),
                        n * -1.0, g.uv, g.uv, g.uv, g.uv)
            end
        end
    end
end

function M.pillar(out, p, top, u, v, n, len)
    local pt  = station.post
    local bot = top - n * len
    local s   = rawSurface(out, p, "trim")
    local function box(w, d, z0, z1, vr, along)
        local hw, hd = w / 2.0, d / 2.0
        local cs     = {u * -hw + v * -hd, u * hw + v * -hd, u * hw + v * hd, u * -hw + v * hd}
        for j = 1, 4 do
            local a, b = cs[j], cs[j % 4 + 1]
            local wide = (b - a):length()
            if along then
                local w1 = pt.v0 + wide * pt.vW
                local k  = math.max(1, math.ceil((z1 - z0) * pt.uZ / (station.trimIn[2] - pt.u0) - 1e-6))
                local s1 = pt.u0 + (z1 - z0) / k * pt.uZ
                for h = 0, k - 1 do
                    local za, zb = z0 + (z1 - z0) * (h / k), z0 + (z1 - z0) * ((h + 1) / k)
                    rawQuad(s, bot + a + n * za, bot + b + n * za, bot + b + n * zb, bot + a + n * zb, (a + b):normalized(), {pt.u0, pt.v0}, {pt.u0, w1}, {s1, w1}, {s1, pt.v0})
                end
            else
                local q  = {bot + a + n * z0, bot + b + n * z0, bot + b + n * z1, bot + a + n * z1}
                local w0 = station.trimIn[1]
                local w1 = w0 + wide / station.trimU
                rawQuad(s, q[1], q[2], q[3], q[4], (a + b):normalized(), {w0, vr[1]}, {w1, vr[1]}, {w1, vr[2]}, {w0, vr[2]})
            end
        end
        rawQuad(s, bot + cs[1] + n * z1, bot + cs[2] + n * z1, bot + cs[3] + n * z1, bot + cs[4] + n * z1, n, {station.trimIn[1], vr[1]}, {0.1, vr[1]}, {0.1, vr[2]}, {station.trimIn[1], vr[2]})
    end
    box(pt.w, pt.d, 0.0, len, {pt.v0, pt.v0 + 0.1}, true)
    box(pt.base[1], pt.base[2], 0.0, pt.base[3], pt.baseV, false)
    box(pt.cap[1], pt.cap[2], len - pt.cap[3], len, pt.capV, false)
    local pq = rawSurface(out, p, "plaque", true)
    for _, k in ipairs(pt.plaques) do
        local e, r, off = (k.face == "v") and v or u, (k.face == "v") and u or v, ((k.face == "v") and pt.d or pt.w) / 2.0 + 0.005
        for _, sg in ipairs({1.0, -1.0}) do
            local at = bot + e * (off * sg)
            rect(pq, at, r * -sg, n, e * sg, -k.w / 2.0, k.w / 2.0, k.z[1], k.z[2], k.u[1], k.u[2], k.v[1], k.v[2])
        end
    end
end

local function surfaces(obj, o)
    o         = o or {}
    local out = {list = {}, byKey = {}}
    for _, p in ipairs(obj.pieces) do
        if not (o.only and o.only ~= p.id) then
            local from = #out.list + 1
            if p.kind == "body" then
                if p.station then stationBuild(out, p, o) else body(out, p, o) end
                if p.legs then legsBuild(out, p, o) end
                if p.railing then
                    for _, e in ipairs(railLines(p, o)) do
                        for _, run in ipairs(railRuns(p, o, e.pts, e.closed)) do railBuild(out, p, o, run.pts, run.closed, e.n) end
                    end
                end
            elseif p.kind == "steps" then
                stairsBuild(out, p)
            elseif p.railing then
                local from = 0
                for _, run in ipairs(railRuns(p, o, barPath(p, o), p.closed == true)) do from = from + (railBuild(out, p, o, run.pts, run.closed, vec3(0, 0, 1), from) or 0) end
            else
                bar(out, p, o)
            end
            if p.rep then repeated(out, obj, p, from, o) end
        end
    end
    local list = {}
    for _, s in ipairs(out.list) do
        if #s.faces > 0 then list[#list + 1] = s end
    end
    return list
end

local function texFor(p, face, band, side)
    local t = p and p.tex or {}
    if side and face == "side" and t["s" .. side] then return t["s" .. side] end
    local style = p and p.kind == "steps" and p.style
    local own   = (style == "wood" and woodTex) or (style == "metal" and metalTex) or nil
    if face == "frame" then return t.frame or own or t.side or defTex end
    if face == "rail" and band and t["r" .. band] then return t["r" .. band] end
    if face == "rail" then return t.rail or ((style == "wood" or (p and p.kind == "body" and t.legs == woodTex)) and woodTex or metalTex) end
    if face == "tread" and own and not t.tread then return own end
    if band and face == "side" and t["b" .. band] then return t["b" .. band] end
    if face == "inner" then return t.inner or t.side or defTex end
    if face == "legs" then return t.legs or t.side or defTex end
    if face == "beams" then return t.beams or t.legs or t.side or defTex end
    if face == "tread" then return t.tread or t.top or t.side or defTex end
    if face == "riser" then return t.riser or t.side or defTex end
    return t[face] or ((face ~= "side") and t.side) or defTex
end

local function shade(obj, list, o)
    o           = o or {}
    local byMat = {}
    local order = {}
    for _, s in ipairs(list) do
        local p      = pieceOf(obj, s.piece)
        local value  = o.check and ("@" .. checkMat) or texFor(p, s.face, s.band, s.side)
        local st     = Texture.raw(value, 1.0) or Texture.raw(defTex, 1.0)
        local su, sv = st.scale[1], st.scale[2]
        local mat    = st.tint and Texture.tintName(st.tint, st.material) or st.material
        local sm     = {verts = s.verts, normals = s.normals, faces = s.faces, uvs = {}}
        local wu, wv = 0.0, 0.0
        if p and p.world and o.shift then wu, wv = o.shift.x, o.shift.y end
        if st.cell and s.face == "side" and p and p.kind == "body" then
            local low = math.huge
            for _, t in ipairs(s.uvs) do low = math.min(low, t.v) end
            wv = wv - low
        end
        if s.raw then
            for i, t in ipairs(s.uvs) do sm.uvs[i] = {u = t.u, v = 1.0 - t.v} end
        else
            for i, t in ipairs(s.uvs) do sm.uvs[i] = {u = (t.u + wu) / su, v = 1.0 - (t.v + wv) / sv} end
            Texture.apply(sm, su, sv, st, true)
        end
        local slot = mat .. (s.use and ("|" .. s.use) or "")
        local function fresh()
            local d           = {verts = {}, normals = {}, uvs = {}, faces = {}, material = mat, look = (s.use == "look") or nil, kind = (s.use == "col") and "collision" or nil}
            byMat[slot]       = d
            order[#order + 1] = d
            return d
        end
        local dst = byMat[slot]
        if #sm.verts <= vertCap then
            if not dst or #dst.verts + #sm.verts > vertCap then dst = fresh() end
            local nv, nn, nu = #dst.verts, #dst.normals, #dst.uvs
            for i, q in ipairs(sm.verts) do dst.verts[nv + i] = q end
            for i, q in ipairs(sm.normals) do dst.normals[nn + i] = q end
            for i, q in ipairs(sm.uvs) do dst.uvs[nu + i] = q end
            for _, f in ipairs(sm.faces) do dst.faces[#dst.faces + 1] = {v = f.v + nv, n = f.n + nn, u = f.u + nu} end
        else
            local cur, mv, mn, mu = nil, nil, nil, nil
            local function take(map, from, to, i)
                local k = map[i]
                if not k then
                    to[#to + 1] = from[i + 1]
                    k           = #to - 1
                    map[i]      = k
                end
                return k
            end
            for t = 1, #sm.faces - 2, 3 do
                if not cur or #cur.verts + 3 > vertCap then cur, mv, mn, mu = fresh(), {}, {}, {} end
                for k = 0, 2 do
                    local f = sm.faces[t + k]
                    cur.faces[#cur.faces + 1] = {v = take(mv, sm.verts, cur.verts, f.v), n = take(mn, sm.normals, cur.normals, f.n), u = take(mu, sm.uvs, cur.uvs, f.u)}
                end
            end
        end
    end
    return order
end

local function build(obj, o)
    local list = surfaces(obj, o)
    Texture.budget(cellBudget)
    local meshes = shade(obj, list, o)
    Texture.budget(nil)
    return meshes, list
end

local function boundsOf(meshes)
    local lo, hi = vec3(math.huge, math.huge, math.huge), vec3(-math.huge, -math.huge, -math.huge)
    for _, sm in ipairs(meshes) do
        for _, q in ipairs(sm.verts) do
            lo = vec3(math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z))
            hi = vec3(math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z))
        end
    end
    if lo.x > hi.x then return nil end
    return {lo = lo, hi = hi}
end

local function tris(meshes)
    local n = 0
    for _, sm in ipairs(meshes) do n = n + math.floor(#sm.faces / 3) end
    return n
end

local function triLevel(n)
    if n >= triBad then return "bad" end
    if n >= triWarn then return "warn" end
    return "ok"
end

local function zeroOf(obj, b)
    local z = obj.zero or zeroDef
    local function pick(k, a, c)
        if z[k] == a then return b.lo[k] end
        if z[k] == c then return b.hi[k] end
        return (b.lo[k] + b.hi[k]) / 2.0
    end
    return vec3(pick("x", "start", "end"), pick("y", "back", "front"), pick("z", "bottom", "top"))
end

local function boxMesh(b)
    local lo, hi = b.lo, b.hi
    local s      = {verts = {}, normals = {}, uvs = {}, faces = {}}
    local c      = {vec3(lo.x, lo.y, lo.z), vec3(hi.x, lo.y, lo.z), vec3(hi.x, hi.y, lo.z), vec3(lo.x, hi.y, lo.z),
                    vec3(lo.x, lo.y, hi.z), vec3(hi.x, lo.y, hi.z), vec3(hi.x, hi.y, hi.z), vec3(lo.x, hi.y, hi.z)}
    for _, f in ipairs({{1, 4, 3, 2}, {5, 6, 7, 8}, {1, 2, 6, 5}, {2, 3, 7, 6}, {3, 4, 8, 7}, {4, 1, 5, 8}}) do
        local a, bb, cc, d = c[f[1]], c[f[2]], c[f[3]], c[f[4]]
        flat(s, a, bb, cc, {0, 0}, {1, 0}, {1, 1})
        flat(s, a, cc, d, {0, 0}, {1, 1}, {0, 1})
    end
    s.material, s.kind = defTex:sub(2), "collision"
    return s
end

local function moved(meshes, by)
    local out = {}
    for i, sm in ipairs(meshes) do
        local verts = {}
        for k, q in ipairs(sm.verts) do verts[k] = {x = q.x - by.x, y = q.y - by.y, z = q.z - by.z} end
        out[i] = {verts = verts, normals = sm.normals, uvs = sm.uvs, faces = sm.faces, material = sm.material, kind = sm.kind, look = sm.look}
    end
    return out
end

local function shownOf(meshes)
    local out = {}
    for _, sm in ipairs(meshes) do if sm.kind ~= "collision" then out[#out + 1] = sm end end
    return out
end

local function export(obj)
    local meshes = build(obj)
    local b      = boundsOf(shownOf(meshes))
    if not b then return nil end
    local zero = zeroOf(obj, b)
    local n    = tris(meshes)
    local kept = meshes
    if obj.col ~= "full" then
        kept = {}
        for _, sm in ipairs(meshes) do if sm.kind ~= "collision" then kept[#kept + 1] = sm end end
    end
    local entry = {meshes = moved(kept, zero), noCol = obj.col ~= "full"}
    if obj.col == "box" then entry.meshes[#entry.meshes + 1] = moved({boxMesh(b)}, zero)[1] end
    local far = nil
    if obj.lod ~= false and n >= lodLeast then
        local low = build(obj, {low = true})
        if tris(low) < n then far = {meshes = moved(low, zero), noCol = true} end
    end
    return {entry = entry, far = far, zero = zero, tris = n, bounds = b}
end

-- =============================================================================
-- STARTERS
-- =============================================================================

local function circle(r)
    return {{r, 0}, {-r, 0}}, {0.5, 0.5}
end

local function rect(w, d)
    return {{-w / 2, -d / 2}, {w / 2, -d / 2}, {w / 2, d / 2}, {-w / 2, d / 2}}
end

local function starter(key, name)
    local obj     = newObject(name or key)
    local O, X, Y = {x = 0, y = 0, z = 0}, {x = 1, y = 0, z = 0}, {x = 0, y = 1, z = 0}
    local P       = obj.pieces
    if key == "column" then
        local pts, b = circle(0.3)
        local p      = newBody(O, X, Y, pts, b, 3.0)
        p.rings      = {{h = 0, su = 1.2, sv = 1.2}, {h = 0.15, su = 1.2, sv = 1.2, soft = false}, {h = 0.25, su = 0.9, sv = 0.9, soft = false}, {h = 2.75, su = 0.85, sv = 0.85, soft = false},
                        {h = 2.85, su = 1.1, sv = 1.1, soft = false}, {h = 3.0, su = 1.2, sv = 1.2}}
        P[1] = p
    elseif key == "stairs" then
        P[1] = newSteps(O, X, Y, rect(1.5, 2.4), nil, 1.4)
    elseif key == "ramp" then
        local p = newBody(O, X, Y, rect(3.0, 6.0), nil, 0.05)
        p.lift  = {edge = 3, dh = 1.2, bend = 0.4}
        P[1]    = p
    elseif key == "arch" then
        local p = newBody({x = 0, y = 0.2, z = 0}, X, {x = 0, y = 0, z = 1}, {{-1.2, 0}, {-0.8, 0}, {-0.8, 1.8}, {0.8, 1.8}, {0.8, 0}, {1.2, 0}, {1.2, 3.0}, {-1.2, 3.0}}, {0, 0, -0.5, 0, 0, 0, 0, 0}, 0.4)
        P[1]    = p
    elseif key == "dome" then
        local pts, b = circle(2.0)
        local p      = newBody(O, X, Y, pts, b, 2.0)
        p.rings      = {}
        for k = 0, 6 do
            local a               = math.rad(90 * k / 6)
            p.rings[#p.rings + 1] = {h = 2.0 * math.sin(a), su = math.cos(a), sv = math.cos(a), soft = (k > 0) or nil}
        end
        P[1] = p
    elseif key == "pier" then
        local deck  = newBody({x = 0, y = 0, z = 0.8}, X, Y, rect(3.0, 12.0), nil, 0.08)
        deck.tex    = {side = woodTex, top = woodTex, bottom = woodTex, legs = woodTex, beams = woodTex}
        deck.ground = false
        deck.legs   = cleanLegs({lay = "rows", nv = 2, gap = 4.0, inset = 0.15, form = "round", size = 0.22, down = "ground", len = 0.8, beams = true, beam = 0.12})
        P[1]        = deck
    elseif key == "stilts" then
        local deck  = newBody({x = 0, y = 0, z = 1.8}, X, Y, rect(8.0, 6.0), nil, 0.3)
        deck.tex    = {side = woodTex, top = woodTex, bottom = woodTex, legs = woodTex, beams = woodTex}
        deck.ground = false
        deck.legs   = cleanLegs({lay = "grid", gap = 4.0, inset = 0.15, form = "square", size = 0.25, down = "ground", len = 1.8, beams = true, beam = 0.15})
        P[1]        = deck
    elseif key == "canopy" then
        local roof  = newBody({x = 0, y = 0, z = 5.0}, X, Y, rect(16.0, 10.0), nil, 0.9)
        roof.ground = false
        roof.tex    = {legs = metalTex}
        roof.legs   = cleanLegs({lay = "rows", nv = 2, gap = 7.0, inset = 2.5, form = "square", size = 0.5, down = "ground", len = 5.0})
        P[1]        = roof
    elseif key == "railing" then
        P[1]         = newBar({{x = -2, y = 0, z = 0}, {x = 2, y = 0, z = 0}}, railOf.lineR)
        P[1].railing = cleanRailing({h = 1.0, gap = 1.2, post = railOf.post, mids = 1, down = "ground"})
    else
        return nil
    end
    return obj
end

-- =============================================================================
-- STORE
-- =============================================================================

local function libLoad()
    if lib then return lib end
    local d = C.readJson(libFile)
    lib     = {version = 2, objects = {}}
    if type(d) == "table" and d.version == 2 then
        for _, e in ipairs(type(d.objects) == "table" and d.objects or {}) do
            local o = cleanObject(e)
            if o then lib.objects[#lib.objects + 1] = o end
        end
    end
    return lib
end

local function libSave()
    return C.writeJson(libFile, libLoad())
end

local function libFind(id)
    for i, e in ipairs(libLoad().objects) do
        if e.id == id then return e, i end
    end
    return nil
end

local function libPut(obj)
    local list = libLoad().objects
    local copy = cleanObject(deepcopy(obj))
    copy.file  = nil
    local _, i = libFind(obj.id)
    if i then list[i] = copy else list[#list + 1] = copy end
    return libSave()
end

local function mapPath()
    local dir = C.levelDir()
    return dir and (dir .. mapName) or nil
end

local function mapLoad()
    local file = mapPath()
    if mapNow and mapNow.file == file then return mapNow end
    mapNow  = {file = file, objects = {}}
    local d = file and C.readJson(file)
    for _, e in ipairs(type(d) == "table" and type(d.objects) == "table" and d.objects or {}) do
        local o = cleanObject(e)
        if o then mapNow.objects[#mapNow.objects + 1] = o end
    end
    return mapNow
end

local function mapSave()
    local m = mapLoad()
    if not m.file then return false end
    table.sort(m.objects, function(a, b) return a.id < b.id end)
    return C.writeJson(m.file, {version = 1, objects = m.objects})
end

local function mapList()
    return mapLoad().objects
end

local function mapFind(id)
    for i, o in ipairs(mapLoad().objects) do
        if o.id == id then return o, i end
    end
    return nil
end

local function mapPut(obj)
    local list = mapLoad().objects
    local copy = cleanObject(deepcopy(obj))
    local _, i = mapFind(copy.id)
    if i then list[i] = copy else list[#list + 1] = copy end
    mapSave()
    return copy
end

local function mapDrop(id)
    local _, i = mapFind(id)
    if i then table.remove(mapLoad().objects, i) end
    return mapSave()
end

local function fileOf(obj, rev)
    local dir = C.levelDir()
    return dir and (dir .. dirName .. "o_" .. obj.id .. "_" .. (rev or obj.rev) .. ".dae") or nil
end

local function ownerOf(file)
    local f  = C.lead(tostring(file or "")):lower()
    local id = f:match("/" .. dirName:gsub("%p", "%%%0") .. "o_(%w+)_%d+%.dae$")
    if id then return id, "map" end
    id = f:match("^" .. oldDir:gsub("%p", "%%%0") .. "shape_(%w+)_%d+%.dae$")
    if id then return id, "old" end
    return nil
end

local function reload()
    lib, mapNow = nil, nil
end

-- =============================================================================
-- PICKING
-- =============================================================================

local function boxesOf(s)
    if s.boxes and s.boxes.n == #s.faces then return s.boxes end
    local out = {n = #s.faces}
    for k0 = 1, #s.faces, hitBlock * 3 do
        local k1                     = math.min(#s.faces - 2, k0 + hitBlock * 3 - 3)
        local lx, ly, lz, hx, hy, hz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
        for k = k0, k1 + 2 do
            local q    = s.verts[s.faces[k].v + 1]
            lx, ly, lz = math.min(lx, q.x), math.min(ly, q.y), math.min(lz, q.z)
            hx, hy, hz = math.max(hx, q.x), math.max(hy, q.y), math.max(hz, q.z)
        end
        out[#out + 1] = {k0 = k0, k1 = k1, lo = vec3(lx, ly, lz), hi = vec3(hx, hy, hz)}
    end
    s.boxes = out
    return out
end

local function rayBox(pos, dir, lo, hi, far)
    local t0, t1 = 0.0, far
    for _, a in ipairs({"x", "y", "z"}) do
        local o, d = pos[a], dir[a]
        if math.abs(d) < 1e-12 then
            if o < lo[a] or o > hi[a] then return false end
        else
            local ta, tb = (lo[a] - o) / d, (hi[a] - o) / d
            if ta > tb then ta, tb = tb, ta end
            t0, t1 = math.max(t0, ta), math.min(t1, tb)
            if t0 > t1 then return false end
        end
    end
    return true
end

local function hitSurface(list, pos, dir, toWorld)
    local best, bestT = nil, math.huge
    for _, s in ipairs(list) do
        for _, bx in ipairs(boxesOf(s)) do
            local lo, hi = bx.lo, bx.hi
            local wl, wh = vec3(math.huge, math.huge, math.huge), vec3(-math.huge, -math.huge, -math.huge)
            for c = 0, 7 do
                local q = toWorld(vec3((c % 2 == 0) and lo.x or hi.x, (math.floor(c / 2) % 2 == 0) and lo.y or hi.y, (c < 4) and lo.z or hi.z))
                wl      = vec3(math.min(wl.x, q.x), math.min(wl.y, q.y), math.min(wl.z, q.z))
                wh      = vec3(math.max(wh.x, q.x), math.max(wh.y, q.y), math.max(wh.z, q.z))
            end
            if rayBox(pos, dir, wl - vec3(hitPad, hitPad, hitPad), wh + vec3(hitPad, hitPad, hitPad), bestT) then
                for k = bx.k0, bx.k1, 3 do
                    local a = toWorld(s.verts[s.faces[k].v + 1])
                    local b = toWorld(s.verts[s.faces[k + 1].v + 1])
                    local c = toWorld(s.verts[s.faces[k + 2].v + 1])
                    local t = intersectsRay_Triangle(pos, dir, a, b, c)
                    if t and t < bestT then best, bestT = {s = s, a = a, b = b, c = c}, t end
                end
            end
        end
    end
    if not best then return nil end
    best.t, best.p = bestT, pos + dir * bestT
    return best
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.faceKeys    = faceKeys
M.checkMat    = checkMat
M.dirName     = dirName
M.libFile     = libFile
M.cleanObject = cleanObject
M.newObject   = newObject
M.newBody     = newBody
M.newSteps    = newSteps
M.newBar      = newBar
M.pieceOf     = pieceOf
M.height      = height
M.setHeight   = setHeight
M.addRing     = addRing
M.removeRing  = removeRing
M.stepCount   = stepCount
M.stairsOf    = stairsOf
M.lineCurve   = lineCurve
M.secOf       = secOf
M.baseOf      = baseOf
M.setBase     = setBase
M.ringsSoft   = ringsSoft
M.stairOf     = stairOf
M.shownOf     = shownOf
M.treadFor = function(r) return stairOf.treadFor(r) end
M.stepRise  = stepRise
M.frameOf   = frameOf
M.outlineOf = outlineOf
M.legSpots  = legSpots
M.deckLegs  = deckLegs
M.roundNow = function(p)
    local sx, sy = sizeOf2((outlineOf(p, {})))
    return roundFor(p, math.min(sx, sy, math.max(height(p), 1e-3)))
end
M.railLen       = railLen
M.railSpots     = railSpots
M.railAt        = railAt
M.railPoint     = railPoint
M.railSplit     = railSplit
M.railOf        = railOf
M.cleanRailing  = cleanRailing
M.railLines     = railLines
M.legTop        = legTop
M.legOf         = legOf
M.cleanLegs     = cleanLegs
M.legOwn        = legOwn
M.stairsBetween = stairsBetween
M.legFrac       = legFrac
M.legsToHand    = legsToHand
M.setLegOwn     = setLegOwn
M.cleanTex      = cleanTex
M.surfaces      = surfaces
M.build         = build
M.boundsOf      = boundsOf
M.tris          = tris
M.triLevel      = triLevel
M.export        = export
M.starter       = starter
M.libFind       = libFind
M.libPut        = libPut
M.mapList       = mapList
M.mapFind       = mapFind
M.mapPut        = mapPut
M.mapDrop       = mapDrop
M.fileOf        = fileOf
M.ownerOf       = ownerOf
M.reload        = reload
M.hitSurface    = hitSurface
M.texFor        = texFor

return M
