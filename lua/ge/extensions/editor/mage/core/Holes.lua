-- =============================================================================
-- MaGE - holes in the terrain at the mouths of a tunnel: cut, put back on undo, cut again on redo
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local holeIdx = 255

local function ctx()
    local tb = core_terrain.getTerrain()
    local te = tb and extensions.editor_terrainEditor.getTerrainEditor()
    if tb and te then return tb, te end
    return nil
end

local function refresh(tb, list)
    local gx0, gy0, gx1, gy1 = math.huge, math.huge, -math.huge, -math.huge
    for _, c in ipairs(list) do
        gx0, gy0, gx1, gy1 = math.min(gx0, c.gx), math.min(gy0, c.gy), math.max(gx1, c.gx), math.max(gy1, c.gy)
    end
    if gx0 > gx1 then return end
    local lo, hi = vec3(gx0 - 1, gy0 - 1, 0), vec3(gx1 + 1, gy1 + 1, 0)
    tb:updateGridMaterials(lo, hi)
    tb:updateGrid(lo, hi)
end

local function cut(list)
    local tb = ctx()
    if not tb or #list == 0 then return nil end
    local rec = {tb = tb:getID(), cells = {}}
    for _, c in ipairs(list) do
        local i = tb:getMaterialIdxWs(c.w)
        if i ~= holeIdx then
            rec.cells[#rec.cells + 1] = {w = c.w, i = i, gx = c.gx, gy = c.gy}
            tb:setMaterialIdxWs(c.w, holeIdx)
        end
    end
    if #rec.cells == 0 then return nil end
    refresh(tb, rec.cells)
    return rec
end

local function restore(rec)
    local tb = rec and (scenetree.findObjectById(rec.tb) or core_terrain.getTerrain())
    if not tb then return end
    for _, c in ipairs(rec.cells) do
        if tb:getMaterialIdxWs(c.w) == holeIdx then tb:setMaterialIdxWs(c.w, c.i) end
    end
    refresh(tb, rec.cells)
end

local function recut(rec)
    local tb = rec and (scenetree.findObjectById(rec.tb) or core_terrain.getTerrain())
    if not tb then return end
    for _, c in ipairs(rec.cells) do tb:setMaterialIdxWs(c.w, holeIdx) end
    refresh(tb, rec.cells)
end

local function swap(from, to)
    local tb = ctx()
    if not tb then return nil end
    local function key(c) return math.floor(c.w.x * 100 + 0.5) * 16777216 + math.floor(c.w.y * 100 + 0.5) end
    local had, keep, changed = {}, {}, {}
    for _, c in ipairs(from and from.cells or {}) do had[key(c)] = c end
    local list = to and (to.cells or to) or {}
    local rec  = {tb = tb:getID(), cells = {}}
    for _, c in ipairs(list) do
        local k   = key(c)
        local cur = tb:getMaterialIdxWs(c.w)
        local i   = (had[k] and had[k].i) or c.i or (cur ~= holeIdx and cur) or nil
        if i then
            keep[k] = true
            rec.cells[#rec.cells + 1] = {w = c.w, i = i, gx = c.gx, gy = c.gy}
            if cur ~= holeIdx then
                tb:setMaterialIdxWs(c.w, holeIdx)
                changed[#changed + 1] = c
            end
        end
    end
    for k, c in pairs(had) do
        if not keep[k] and tb:getMaterialIdxWs(c.w) == holeIdx then
            tb:setMaterialIdxWs(c.w, c.i)
            changed[#changed + 1] = c
        end
    end
    refresh(tb, changed)
    if #rec.cells == 0 then return nil end
    return rec
end

M.swap    = swap
M.cut     = cut
M.restore = restore
M.recut   = recut
M.hole    = holeIdx

M.ctx = ctx

return M
