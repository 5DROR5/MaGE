-- =============================================================================
-- MaGE - a block from the ring of sidewalks and roads around a point
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local F = require("editor/mage/modules/Fill")

local M = {}

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local cell   = 0.5
local span   = 400.0
local close  = 0.5
local simple = 0.3
local tidy   = 0.1
local least  = 20.0
local fold   = 1.5
local turn   = -0.7
local dirs   = {{-1, 0}, {-1, 1}, {0, 1}, {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, -1}}

-- =============================================================================
-- UTILITIES
-- =============================================================================

local segNear, area, reduce = F.segNear, F.area, F.thinned

local function closedReduce(pts, tol)
    local far, k = -1.0, 1
    for i = 2, #pts do
        local d = (pts[i][1] - pts[1][1]) ^ 2 + (pts[i][2] - pts[1][2]) ^ 2
        if d > far then far, k = d, i end
    end
    local a, b = {}, {}
    for i = 1, k do a[#a + 1] = pts[i] end
    for i = k, #pts do b[#b + 1] = pts[i] end
    b[#b + 1] = pts[1]
    local out = reduce(a, tol)
    local rb  = reduce(b, tol)
    for i = 2, #rb - 1 do out[#out + 1] = rb[i] end
    local i = 1
    while #out > 3 and i <= #out do
        local p, q, r = out[(i - 2) % #out + 1], out[i], out[i % #out + 1]
        if segNear(q[1], q[2], p[1], p[2], r[1], r[2]) < tol then table.remove(out, i) else i = i + 1 end
    end
    return out
end

local function untangle(pts)
    local i = 1
    while #pts > 3 and i <= #pts do
        local p, q, r = pts[(i - 2) % #pts + 1], pts[i], pts[i % #pts + 1]
        local ux, uy  = q[1] - p[1], q[2] - p[2]
        local vx, vy  = r[1] - q[1], r[2] - q[2]
        local lu, lv  = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
        if lu < 1e-6 or lv < 1e-6 or (math.min(lu, lv) < fold and (ux * vx + uy * vy) / (lu * lv) < turn) then
            table.remove(pts, i)
            i = math.max(1, i - 1)
        else
            i = i + 1
        end
    end
    return pts
end

-- =============================================================================
-- GRID
-- =============================================================================

local function walls(lines, ox, oy, n)
    local wall = {}
    local top  = n * cell
    for _, l in ipairs(lines) do
        local pts = l.pts
        for i = 2, #pts do
            local a, b   = pts[i - 1], pts[i]
            local r      = math.max(a[4], b[4]) + close
            local lx, hx = math.min(a[1], b[1]) - r - ox, math.max(a[1], b[1]) + r - ox
            local ly, hy = math.min(a[2], b[2]) - r - oy, math.max(a[2], b[2]) + r - oy
            if hx >= 0 and hy >= 0 and lx <= top and ly <= top then
                for j = math.max(0, math.floor(ly / cell)), math.min(n - 1, math.floor(hy / cell)) do
                    local cy = oy + (j + 0.5) * cell
                    for i2 = math.max(0, math.floor(lx / cell)), math.min(n - 1, math.floor(hx / cell)) do
                        local cx   = ox + (i2 + 0.5) * cell
                        local d, t = segNear(cx, cy, a[1], a[2], b[1], b[2])
                        if d <= a[4] + (b[4] - a[4]) * t + close then wall[j * n + i2] = true end
                    end
                end
            end
        end
    end
    return wall
end

local function flood(wall, n, i0, j0)
    local inside, stack = {}, {j0 * n + i0}
    inside[stack[1]] = true
    while #stack > 0 do
        local k = stack[#stack]
        stack[#stack] = nil
        local i, j = k % n, math.floor(k / n)
        if i == 0 or j == 0 or i == n - 1 or j == n - 1 then return nil end
        for _, d in ipairs({k - 1, k + 1, k - n, k + n}) do
            if not wall[d] and not inside[d] then
                inside[d] = true
                stack[#stack + 1] = d
            end
        end
    end
    return inside
end

local function trace(inside, n)
    local s = math.huge
    for k in pairs(inside) do if k < s then s = k end end
    local si, sj       = s % n, math.floor(s / n)
    local out          = {{si, sj}}
    local ci, cj, back = si, sj, 1
    local first        = nil
    for _ = 1, 4 * n * n do
        local moved = false
        for m = 1, 8 do
            local d      = (back + m - 1) % 8 + 1
            local ni, nj = ci + dirs[d][1], cj + dirs[d][2]
            if inside[nj * n + ni] then
                if ci == si and cj == sj then
                    if first == d then return out end
                    first = first or d
                end
                local p      = (d - 2) % 8 + 1
                local bi, bj = ci + dirs[p][1] - ni, cj + dirs[p][2] - nj
                for q = 1, 8 do
                    if dirs[q][1] == bi and dirs[q][2] == bj then back = q end
                end
                ci, cj = ni, nj
                if not (ci == si and cj == sj) then out[#out + 1] = {ci, cj} end
                moved = true
                break
            end
        end
        if not moved then return out end
    end
    return out
end

-- =============================================================================
-- API
-- =============================================================================

local function loopAt(lines, p, snap)
    local n      = math.floor(span / cell)
    local ox, oy = p.x - span / 2.0, p.y - span / 2.0
    local wall   = walls(lines, ox, oy, n)
    local i0, j0 = math.floor((p.x - ox) / cell), math.floor((p.y - oy) / cell)
    if wall[j0 * n + i0] then return nil, "on a road or a sidewalk" end
    local inside = flood(wall, n, i0, j0)
    if not inside then return nil, "open" end
    local raw = {}
    for _, c in ipairs(trace(inside, n)) do raw[#raw + 1] = {ox + (c[1] + 0.5) * cell, oy + (c[2] + 0.5) * cell} end
    if #raw < 3 or math.abs(area(raw)) < least then return nil, "small" end
    local pts = closedReduce(raw, simple)
    if snap then
        for k, q in ipairs(pts) do
            local s = snap(vec3(q[1], q[2], p.z))
            pts[k]  = {s.x, s.y}
        end
        pts = untangle(closedReduce(pts, tidy))
    end
    if #pts < 3 or math.abs(area(pts)) < least then return nil, "small" end
    local out = {}
    for _, q in ipairs(pts) do out[#out + 1] = vec3(q[1], q[2], p.z) end
    return out
end

M.loopAt   = loopAt
M.untangle = untangle

return M
