-- =============================================================================
-- MaGE - lanes on a bridge deck or tunnel floor: how many, how wide, their surfaces and the lines between them
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- LIMITS
-- =============================================================================

local limits = {count = 8, wMin = 1.0, wMax = 6.0, sideMax = 6.0, lineMin = 0.1, lineMax = 0.4}
local none   = "none"

local function num(v, lo, hi)
    v = tonumber(v)
    if not v then return nil end
    return math.max(lo, math.min(hi, v))
end

-- =============================================================================
-- STORED FORM
-- =============================================================================

local function parse(raw)
    if type(raw) ~= "string" or raw == "" then return nil end
    local ok, t = pcall(jsonDecode, raw)
    if not ok or type(t) ~= "table" or type(t.lanes) ~= "table" then return nil end
    local out = {lanes = {}, lines = {}}
    for _, l in ipairs(t.lanes) do
        if #out.lanes < limits.count and type(l) == "table" then
            out.lanes[#out.lanes + 1] = {w = num(l.w, limits.wMin, limits.wMax), tex = (type(l.tex) == "string" and l.tex ~= "") and l.tex or nil}
        end
    end
    if #out.lanes == 0 then return nil end
    out.left, out.right = num(t.left, 0.0, limits.sideMax), num(t.right, 0.0, limits.sideMax)
    local lines         = type(t.lines) == "table" and t.lines or {}
    for i = 1, #out.lanes + 1 do
        local e      = type(lines[i]) == "table" and lines[i] or {}
        out.lines[i] = {mat = (type(e.mat) == "string" and e.mat ~= "") and e.mat or nil, w = num(e.w, limits.lineMin, limits.lineMax)}
    end
    return out
end

local function encode(set)
    if not set or not set.lanes or #set.lanes == 0 then return "" end
    local out = {lanes = {}, lines = {}, left = set.left and C.roundTo(set.left, 1000) or nil, right = set.right and C.roundTo(set.right, 1000) or nil}
    for i, l in ipairs(set.lanes) do out.lanes[i] = {w = l.w and C.roundTo(l.w, 1000) or nil, tex = l.tex} end
    for i = 1, #set.lanes + 1 do
        local e      = set.lines[i] or {}
        out.lines[i] = {mat = e.mat, w = e.w and C.roundTo(e.w, 1000) or nil}
    end
    return C.encode(out)
end

-- =============================================================================
-- LAYOUT
-- =============================================================================

local function auto(d, half)
    local avail = 2.0 * half
    local L, sh = d.lane, d.shoulder
    local n     = math.floor((avail - 2.0 * sh) / L + 1e-6)
    if avail >= 2.0 * L - 1e-6 then n = math.max(n, 2) end
    if n < 2 then
        local lanes = avail - 2.0 * sh
        if lanes < L * 0.75 then return {avail}, 0.0, 0.0 end
        return {lanes}, sh, sh
    end
    local lw = math.min(d.laneMax or L, (avail - 2.0 * sh) / n)
    if lw < L then lw = math.min(L, avail / n) end
    local w = {}
    for k = 1, n do w[k] = lw end
    local s = (avail - n * lw) / 2.0
    return w, s, s
end

local function widthFor(d, half, n)
    return math.max(limits.wMin, math.min(d.laneMax or d.lane, (2.0 * half - 2.0 * d.shoulder) / n))
end

local function lineAt(d, i, n)
    local ids = d.lineSet
    local one = d.way == "one"
    if i == 1 then return (one and not d.flip) and ids.left or ids.edge end
    if i == n + 1 then return (one and d.flip) and ids.left or ids.edge end
    if d.way ~= "one" and i - 1 == math.floor(n / 2) then return ids.center end
    return ids.lane
end

local function plan(d, half, set)
    local w, sl, sr
    if set then
        local n = #set.lanes
        w       = {}
        for k, l in ipairs(set.lanes) do w[k] = l.w or widthFor(d, half, n) end
        local lo, hi = -half + (set.left or 0.0), half - (set.right or 0.0)
        local total  = 0.0
        for _, v in ipairs(w) do total = total + v end
        local room = math.max(0.0, hi - lo)
        if total > room and total > 1e-9 then
            for k = 1, n do w[k] = w[k] * room / total end
            total = room
        end
        local x0
        if set.left and not set.right then
            x0 = lo
        elseif set.right and not set.left then
            x0 = hi - total
        else
            x0 = (lo + hi) / 2.0 - total / 2.0
        end
        sl, sr = x0 + half, half - (x0 + total)
    else
        w, sl, sr = auto(d, half)
    end
    local n   = #w
    local out = {n = n, lanes = {}, lines = {}, left = sl, right = sr, widths = w, half = half}
    local x   = -half + sl
    for k = 1, n do
        out.lanes[k] = {x0 = x, x1 = x + w[k], tex = set and set.lanes[k].tex or nil}
        x            = x + w[k]
    end
    for i = 1, n + 1 do
        local e     = set and set.lines[i] or {}
        local id    = e.mat or lineAt(d, i, n)
        local look  = (id and id ~= none) and d.look(id) or nil
        local lw    = math.min(limits.lineMax, e.w or (look and look.w) or ((id == d.lineSet.center) and d.center or d.line))
        local side  = (i == 1 and sl) or (i == n + 1 and sr) or nil
        local shown = look and (e.mat ~= nil or not side or side > lw)
        local xb    = (i == 1) and out.lanes[1].x0 or out.lanes[i - 1].x1
        local x0    = (i == 1) and xb or (i == n + 1) and xb - lw or xb - lw / 2.0
        out.lines[i] = {id = id or none, w = lw, x0 = x0, x1 = x0 + lw, look = shown and look or nil}
    end
    return out
end

local function fromPlan(p)
    local set = {lanes = {}, lines = {}, left = nil, right = nil}
    for k, l in ipairs(p.lanes) do set.lanes[k] = {w = C.roundTo(l.x1 - l.x0, 1000), tex = l.tex} end
    for i = 1, p.n + 1 do set.lines[i] = {} end
    return set
end

local function resize(set, n)
    n         = math.max(1, math.min(limits.count, n))
    local out = {lanes = {}, lines = {}, left = set.left, right = set.right}
    for k = 1, n do
        local l      = set.lanes[k] or set.lanes[#set.lanes]
        out.lanes[k] = {w = l.w, tex = set.lanes[k] and l.tex or nil}
    end
    for i = 1, n + 1 do
        local e      = (i == n + 1) and set.lines[#set.lines] or (i < #set.lines and set.lines[i]) or nil
        out.lines[i] = e and {mat = e.mat, w = e.w} or {}
    end
    return out
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.limits   = limits
M.none     = none
M.parse    = parse
M.encode   = encode
M.auto     = auto
M.plan     = plan
M.fromPlan = fromPlan
M.resize   = resize

return M
