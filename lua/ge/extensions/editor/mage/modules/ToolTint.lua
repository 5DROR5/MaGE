-- =============================================================================
-- MaGE - tool icons in the editor's toolbar, in the colour of the update button
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

-- =============================================================================
-- STATE
-- =============================================================================

local im    = ui_imgui
local orig  = {}
local tint  = nil
local blue  = nil
local atlas = {path = "/core/art/gui/images/iconAtlas.png", cell = 48, tex = nil}

-- =============================================================================
-- UTILITIES
-- =============================================================================

local function colOf(icon, col)
    if col ~= nil or type(icon) ~= "table" or not icon.mage then return col end
    tint = tint or require('editor/toolUtilities/style').getImguiCols('crystal').redB
    return tint
end

local function backOf(icon, back)
    if back == nil or type(icon) ~= "table" or not icon.mage then return back end
    blue = blue or require('editor/toolUtilities/style').getImguiCols('crystal').blueB
    return blue
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

local function turned(icon, size, col, backgroundCol, id)
    if atlas.tex == nil then atlas.tex = editor.texObj(atlas.path) or false end
    if not atlas.tex or not atlas.tex.tex then return nil end
    local sc   = im.uiscale[0]
    local pad  = im.GetStyle().FramePadding
    size       = size or editor.getDefaultIconButtonSize()
    local w, h = size.x * sc, size.y * sc
    local at   = im.GetCursorScreenPos()
    local hit  = im.InvisibleButton("##" .. tostring(id or "magetool"), im.ImVec2(w + 2 * pad.x, h + 2 * pad.y))
    local dl   = im.GetWindowDrawList()
    local bg   = im.IsItemHovered() and im.GetStyleColorVec4(im.Col_ButtonHovered) or backOf(icon, backgroundCol)
    if bg then im.ImDrawList_AddRectFilled(dl, im.ImVec2(at.x, at.y), im.ImVec2(at.x + w + 2 * pad.x, at.y + h + 2 * pad.y), im.GetColorU322(bg)) end
    local u0, v0 = icon.x / editor.atlasWidth, icon.y / editor.atlasHeight
    local u1, v1 = (icon.x + atlas.cell) / editor.atlasWidth, (icon.y + atlas.cell) / editor.atlasHeight
    local x0, y0 = at.x + pad.x, at.y + pad.y
    im.ImDrawList_AddImageQuad(dl, atlas.tex.tex:getID(), im.ImVec2(x0, y0), im.ImVec2(x0 + w, y0), im.ImVec2(x0 + w, y0 + h), im.ImVec2(x0, y0 + h),
                               im.ImVec2(u0, v1), im.ImVec2(u0, v0), im.ImVec2(u1, v0), im.ImVec2(u1, v1), im.GetColorU322(colOf(icon, col)))
    return hit
end

local function mark(icon, turn)
    if type(icon) ~= "table" then return icon end
    local out = {}
    for k, v in pairs(icon) do out[k] = v end
    out.mage = true
    out.turn = turn or nil
    return out
end

local function attach()
    if orig.button then return end
    orig.button, orig.image  = editor.uiIconImageButton, editor.uiIconImage
    editor.uiIconImageButton = function(icon, size, col, label, backgroundCol, id, ...)
        if type(icon) == "table" and icon.turn and not label then
            local hit = turned(icon, size, col, backgroundCol, id)
            if hit ~= nil then return hit end
        end
        return orig.button(icon, size, colOf(icon, col), label, backOf(icon, backgroundCol), id, ...)
    end
    editor.uiIconImage = function(icon, size, col, ...) return orig.image(icon, size, colOf(icon, col), ...) end
end

local function detach()
    if not orig.button then return end
    editor.uiIconImageButton, editor.uiIconImage = orig.button, orig.image
    orig.button, orig.image                      = nil, nil
end

M.mark   = mark
M.attach = attach
M.detach = detach

return M
