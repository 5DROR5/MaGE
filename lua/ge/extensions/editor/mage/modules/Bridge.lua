-- =============================================================================
-- MaGE - bridge walls
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local G       = require("editor/mage/core/Geometry")
local W       = require("editor/mage/modules/EdgeWall")
local Structs = require("editor/mage/modules/Structs")
local Rails   = require("editor/mage/modules/Rails")

-- =============================================================================
-- CONFIG
-- =============================================================================

local config = {
    icon       = "bridgeWithRiver",
    label      = "bridge walls",
    dimensions = {
        thickness    = 0.35,
        railHeight   = 0.85,
        pillarHeight = 1.1,
        railLength   = 2.5,
        pillarLength = 0.3,
        rampLength   = 2.0,
        sides        = 0,
        panel        = 1,
    },
    before = {thickness = 0.25, railHeight = 0.25, pillarHeight = 0.75, railLength = 4.0, pillarLength = 1.0, panel = 0},
}

-- =============================================================================
-- PARAMS
-- =============================================================================

local fieldDefs = {
    {key = "pillarLength", label = "pillar length", min = 0.1,  max = 10.0},
    {key = "railLength",   label = "gap length",    min = 0.5,  max = 30.0},
    {key = "pillarHeight", label = "pillar height", min = 0.05, max = 8.0},
    {key = "railHeight",   label = "rail height",   min = 0.05, max = 5.0},
    {key = "thickness",    label = "fence width",   min = 0.05, max = 10.0},
    {key = "rampLength",   label = "ramp length",   min = 0.1,  max = 20.0},
    {key = "sides",        label = "fence on",      min = 0,    max = 2,
     choices = {{0, "both sides", "mage.side_both"}, {1, "right side", "mage.side_right"}, {2, "left side", "mage.side_left"}}},
    {key = "panel",        min = 0,                 max = 1,    hidden = true},
}

local function defaults()
    local out      = shallowcopy(config.dimensions)
    local styleCfg = G.getStyleCfg()
    local cfg      = styleCfg and styleCfg.bridge
    if type(cfg) == "table" then
        for k, v in pairs(cfg) do out[k] = v end
    end
    return out
end

-- =============================================================================
-- LAYOUT
-- =============================================================================

local function layout(length, bp, loop)
    local ramp   = loop and 0.0 or bp.rampLength
    local rail   = math.max(0.1, bp.railLength)
    local pillar = math.max(0.05, bp.pillarLength)
    local rh, ph = bp.railHeight, bp.pillarHeight
    if length <= 1e-3 then return {} end
    if length < 2.0 * ramp + 0.5 * rail then
        local half = length / 2.0
        return {{0.0, half, rh, ph}, {half, length, ph, rh}}
    end
    local inner   = length - 2.0 * ramp
    local n       = math.max(1, round((inner + pillar) / (rail + pillar)))
    local scale   = inner / (n * rail + (n - 1) * pillar)
    local railLen = rail * scale
    local pillLen = pillar * scale
    local pieces  = loop and {} or {{0.0, ramp, rh, ph}}
    local s       = ramp
    for k = 1, n do
        local e             = (k == n) and (length - ramp) or (s + railLen)
        pieces[#pieces + 1] = {s, e, rh, rh}
        s                   = e
        if k < n then
            pieces[#pieces + 1] = {s, s + pillLen, ph, ph}
            s                   = s + pillLen
        end
    end
    if not loop then pieces[#pieces + 1] = {length - ramp, length, ph, rh} end
    return pieces
end

-- =============================================================================
-- FEATURE
-- =============================================================================

local feature = {
    key      = "bridge",
    icon     = config.icon,
    label    = config.label,
    fields   = fieldDefs,
    defaults = defaults,
}

local function seedOf(spl)
    local key, h = tostring(spl and (spl.persistentId or spl.name or spl.id) or ""), 7
    for i = 1, #key do h = (h * 31 + key:byte(i)) % 2147483647 end
    return h
end

feature.build = function(stations, dists, tangents, sm, np, dims, spl)
    if np < 2 then return end
    local bp   = dims or defaults()
    local s0   = dists[1]
    local side = round(bp.sides or 0)
    local only = (side == 1) and "right" or (side == 2) and "left" or nil
    local st   = spl and Rails.styleFor(spl.rail, spl.kind, spl.looks and spl.looks.id)
    if st and st.parts then return Rails.build(stations, dists, tangents, np, st, only, G.mr.lastBuild.seam, seedOf(spl), spl.jointRail) end
    local knots = W.knotsFromPieces(layout(dists[np] - s0, bp, G.mr.lastBuild.seam))
    W.build(stations, dists, tangents, sm, np, knots, bp.thickness, only)
    local rail = Structs.rail()
    if not rail or round(bp.panel or 1) == 0 or bp.pillarHeight - bp.railHeight < 0.05 then return end
    local spans = {}
    for _, pc in ipairs(layout(dists[np] - s0, bp, G.mr.lastBuild.seam)) do
        if pc[3] == pc[4] and pc[3] < bp.pillarHeight then spans[#spans + 1] = {s0 + pc[1], s0 + pc[2]} end
    end
    local out = G.newSubmesh(rail.mat)
    W.panels(stations, dists, tangents, np, spans, bp.thickness, bp.railHeight, bp.pillarHeight, only, out, rail.cell)
    return {out}
end

G.registerFeature(feature)

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults = defaults
M.layout   = layout
M.before   = config.before

return M
