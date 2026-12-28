-- =============================================================================
-- MaGE - the ground between roads, found under the mouse for a traffic island
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local T = require("editor/mage/modules/Town")
local F = require("editor/mage/modules/Fill")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local res     = 0.5
local bucket  = 8.0
local cellCap = 120000
local simple  = 0.08
local keyOff  = 2 ^ 20
local keyMul  = 2 ^ 21

local floor, min, max, abs = math.floor, math.min, math.max, math.abs

local cache = {world = nil, grid = nil, wide = 0.0}

-- =============================================================================
-- FIELD
-- =============================================================================

local function key(ix, iy)
    return (ix + keyOff) * keyMul + (iy + keyOff)
end

local function grid()
    local lines, world = T.lines()
    if cache.world == world and cache.grid then return cache.grid, cache.wide end
    local g, wide = {}, 0.0
    for _, line in ipairs(lines) do
        for i = 2, #line.pts do
            local a, b = line.pts[i - 1], line.pts[i]
            local s    = {a[1], a[2], b[1], b[2], a[4], b[4]}
            wide       = max(wide, a[4], b[4])
            for bx = floor(min(a[1], b[1]) / bucket), floor(max(a[1], b[1]) / bucket) do
                for by = floor(min(a[2], b[2]) / bucket), floor(max(a[2], b[2]) / bucket) do
                    local k = key(bx, by)
                    g[k]    = g[k] or {}
                    g[k][#g[k] + 1] = s
                end
            end
        end
    end
    cache.world, cache.grid, cache.wide = world, g, wide
    return g, wide
end

local function valueAt(g, reach, x, y)
    local best = reach
    local r    = math.ceil(reach / bucket)
    local cx   = floor(x / bucket)
    local cy   = floor(y / bucket)
    for bx = cx - r, cx + r do
        for by = cy - r, cy + r do
            for _, s in ipairs(g[key(bx, by)] or {}) do
                local d, u = F.segNear(x, y, s[1], s[2], s[3], s[4])
                local v    = d - (s[5] + (s[6] - s[5]) * u)
                if v < best then best = v end
            end
        end
    end
    return best
end

-- =============================================================================
-- REGION
-- =============================================================================

local function flood(g, reach, gap, x0, y0)
    local vals = {}
    local function v(ix, iy)
        local k = key(ix, iy)
        local w = vals[k]
        if w == nil then
            w       = valueAt(g, reach, ix * res, iy * res) - gap
            vals[k] = w
        end
        return w
    end
    local sx, sy = floor(x0 / res + 0.5), floor(y0 / res + 0.5)
    if v(sx, sy) <= 0 then return nil end
    return {inside = {[key(sx, sy)] = true}, cells = {{sx, sy}}, k = 1, v = v}
end

local function grow(r, late)
    local inside, list, v = r.inside, r.cells, r.v
    while list[r.k] do
        local ix, iy = list[r.k][1], list[r.k][2]
        for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
            local jx, jy = ix + d[1], iy + d[2]
            local kk     = key(jx, jy)
            if not inside[kk] and v(jx, jy) > 0 then
                inside[kk]      = true
                list[#list + 1] = {jx, jy}
                if #list > cellCap then
                    r.open = true
                    return true
                end
            end
        end
        r.k = r.k + 1
        if r.k % 256 == 0 and late() then return false end
    end
    return true
end

local function contour(r)
    local inside, v = r.inside, r.v
    local nxt, pos  = {}, {}
    local seen      = {}
    local function val(ix, iy)
        local w = v(ix, iy)
        if inside[key(ix, iy)] then return max(w, 1e-6) end
        return min(w, -1e-6)
    end
    for _, c in ipairs(r.cells) do
        for _, o in ipairs({{-1, -1}, {0, -1}, {-1, 0}, {0, 0}}) do
            local ix, iy = c[1] + o[1], c[2] + o[2]
            local sk     = key(ix, iy)
            if not seen[sk] then
                seen[sk] = true
                local vs = {val(ix, iy), val(ix + 1, iy), val(ix + 1, iy + 1), val(ix, iy + 1)}
                local fr = {vs[1] > 0, vs[2] > 0, vs[3] > 0, vs[4] > 0}
                if not (fr[1] == fr[2] and fr[2] == fr[3] and fr[3] == fr[4]) then
                    local x0, y0, x1, y1 = ix * res, iy * res, (ix + 1) * res, (iy + 1) * res
                    local cs             = {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}
                    local ids            = {key(ix, iy) * 2, key(ix + 1, iy) * 2 + 1, key(ix, iy + 1) * 2, key(ix, iy) * 2 + 1}
                    local hits           = {}
                    for e = 1, 4 do
                        local a, b = e, e % 4 + 1
                        if fr[a] ~= fr[b] then
                            local u     = vs[a] / (vs[a] - vs[b])
                            pos[ids[e]] = pos[ids[e]] or {cs[a][1] + (cs[b][1] - cs[a][1]) * u, cs[a][2] + (cs[b][2] - cs[a][2]) * u}
                            hits[#hits + 1] = {id = ids[e], enter = fr[b]}
                        end
                    end
                    if #hits == 2 then
                        local a, b = hits[1], hits[2]
                        if a.enter then a, b = b, a end
                        nxt[a.id] = b.id
                    elseif #hits == 4 then
                        local mid = (vs[1] + vs[2] + vs[3] + vs[4]) > 0
                        for i, h in ipairs(hits) do
                            if not h.enter then nxt[h.id] = hits[mid and (i % 4 + 1) or ((i - 2) % 4 + 1)].id end
                        end
                    end
                end
            end
        end
    end
    local best, bestA = nil, 0.0
    local done        = {}
    for id in pairs(nxt) do
        if not done[id] then
            local pts, cur = {}, id
            while cur and not done[cur] do
                done[cur]     = true
                pts[#pts + 1] = pos[cur]
                cur           = nxt[cur]
            end
            if cur == id and #pts >= 3 then
                local a = abs(F.area(pts))
                if a > bestA then best, bestA = pts, a end
            end
        end
    end
    return best, bestA
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.start = function(x, y, gap)
    local g, wide = grid()
    if not next(g) then return nil end
    return flood(g, wide + gap + 2.0 * res + 1.0, gap, x, y)
end

M.step = function(r, budget)
    local t0 = os.clock()
    return grow(r, function() return os.clock() - t0 > budget end)
end

M.result = function(r)
    if r.open then return {open = true} end
    local ring, a = contour(r)
    if not ring then return nil end
    ring[#ring + 1] = ring[1]
    ring = F.thinned(ring, simple)
    table.remove(ring)
    if F.area(ring) < 0 then
        local rev = {}
        for i = #ring, 1, -1 do rev[#rev + 1] = ring[i] end
        ring = rev
    end
    return {ring = ring, area = a}
end

M.inside = function(ring, x, y)
    local c, n = false, #ring
    for i = 1, n do
        local a, b = ring[i], ring[(i % n) + 1]
        if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then c = not c end
    end
    return c
end

return M
