-- =============================================================================
-- MaGE - a drawing canvas in a window: zoom, pan, grid and clipped marks
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local imgui = ui_imgui

M.steps = {0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10, 25, 50, 100}

M.keep = 30

M.zoomBy = function(V, f)
    local z    = math.max(0.25, math.min(40.0, V.zoom * f))
    f          = z / V.zoom
    V.zoom     = z
    V.px, V.py = V.px * f, V.py * f
end

M.showAll = function(V)
    V.fit, V.seen, V.zoom, V.px, V.py = nil, nil, 1.0, 0.0, 0.0
end

M.box = function(id, h, V, o)
    local f = o.fit
    if f then
        if o.key ~= V.key then V.key, V.fit = o.key, nil end
        if not V.fit then V.fit, V.seen, V.zoom, V.px, V.py = f, f, 1.0, 0.0, 0.0 end
    end
    local w  = math.max(o.least or 120, imgui.GetContentRegionAvailWidth())
    local at = imgui.GetCursorScreenPos()
    local dl = imgui.GetWindowDrawList()
    local g  = {x = at.x, y = at.y, w = w, h = h, cl = o.cl}
    imgui.ImDrawList_AddRectFilled(dl, imgui.ImVec2(at.x, at.y), imgui.ImVec2(at.x + w, at.y + h), g.cl.bg)
    imgui.InvisibleButton(id, imgui.ImVec2(w, h))
    g.hovered, g.m = imgui.IsItemHovered(), imgui.GetMousePos()
    local k0, ca, cb
    local function scale()
        local a0, a1, b0, b1 = V.fit[1], V.fit[2], V.fit[3], V.fit[4]
        k0                   = math.min(w / math.max(a1 - a0, 0.05), h / math.max(b1 - b0, 0.05))
        ca, cb               = (a0 + a1) / 2, (b0 + b1) / 2
        g.k                  = k0 * V.zoom
    end
    scale()
    function g.P(a, b) return at.x + w / 2 + (a - ca) * g.k + V.px, at.y + h / 2 - (b - cb) * g.k + V.py end
    function g.Q(x, y) return ca + (x - at.x - w / 2 - V.px) / g.k, cb - (y - at.y - h / 2 - V.py) / g.k end
    local s = V.seen
    if f and not imgui.IsMouseDown(0) and (s[1] ~= f[1] or s[2] ~= f[2] or s[3] ~= f[3] or s[4] ~= f[4]) then
        local va0, vb1 = g.Q(at.x, at.y)
        local va1, vb0 = g.Q(at.x + w, at.y + h)
        if (f[1] < s[1] and f[1] < va0) or (f[2] > s[2] and f[2] > va1) or (f[3] < s[3] and f[3] < vb0) or (f[4] > s[4] and f[4] > vb1) then
            V.fit              = {math.min(va0, f[1]), math.max(va1, f[2]), math.min(vb0, f[3]), math.max(vb1, f[4])}
            V.zoom, V.px, V.py = 1.0, 0.0, 0.0
            scale()
        end
        V.seen = f
    end
    local wheel = imgui.GetIO().MouseWheel
    local zoom  = g.hovered and wheel ~= 0 and (o.plainWheel or editor.keyModifiers.ctrl == true)
    if zoom and V.scroll then
        imgui.SetScrollY(V.scroll)
    else
        V.scroll = imgui.GetScrollY()
    end
    if zoom then
        local a, b = g.Q(g.m.x, g.m.y)
        V.zoom     = math.max(0.25, math.min(40.0, V.zoom * 1.25 ^ wheel))
        g.k        = k0 * V.zoom
        local x, y = g.P(a, b)
        V.px, V.py = V.px + g.m.x - x, V.py + g.m.y - y
    end
    if f then
        local x0, y1 = g.P(f[1], f[3])
        local x1, y0 = g.P(f[2], f[4])
        local keep   = M.keep
        if x1 < at.x + keep then V.px = V.px + at.x + keep - x1 elseif x0 > at.x + w - keep then V.px = V.px - (x0 - at.x - w + keep) end
        if y1 < at.y + keep then V.py = V.py + at.y + keep - y1 elseif y0 > at.y + h - keep then V.py = V.py - (y0 - at.y - h + keep) end
    end
    function g.line(ax, ay, bx, by, col, th)
        local dx, dy = bx - ax, by - ay
        local t0, t1 = 0.0, 1.0
        local function cut(pp, q)
            if pp == 0 then return q >= 0 end
            local t = q / pp
            if pp < 0 then
                if t > t1 then return false end
                t0 = math.max(t0, t)
            else
                if t < t0 then return false end
                t1 = math.min(t1, t)
            end
            return true
        end
        if not (cut(-dx, ax - g.x) and cut(dx, g.x + g.w - ax) and cut(-dy, ay - g.y) and cut(dy, g.y + g.h - ay)) then return end
        imgui.ImDrawList_AddLine(dl, imgui.ImVec2(ax + dx * t0, ay + dy * t0), imgui.ImVec2(ax + dx * t1, ay + dy * t1), col, th or 1)
    end
    function g.inside(x, y) return x >= g.x and x <= g.x + g.w and y >= g.y and y <= g.y + g.h end
    function g.dot(x, y, col, r, n)
        if g.inside(x, y) then imgui.ImDrawList_AddCircleFilled(dl, imgui.ImVec2(x, y), r or 4.5, col, n or 16) end
    end
    function g.ring(x, y, col, r)
        r = r or 4.5
        if not g.inside(x, y) then return end
        imgui.ImDrawList_AddCircleFilled(dl, imgui.ImVec2(x, y), r, col, 16)
        imgui.ImDrawList_AddCircleFilled(dl, imgui.ImVec2(x, y), r - 2, g.cl.bg, 16)
    end
    function g.square(x, y, col, r)
        r = r or 4
        if g.inside(x, y) then imgui.ImDrawList_AddRectFilled(dl, imgui.ImVec2(x - r, y - r), imgui.ImVec2(x + r, y + r), col) end
    end
    function g.text(x, y, t, col) imgui.ImDrawList_AddText1(dl, imgui.ImVec2(x, y), col or g.cl.text, o.rtl(t)) end
    function g.label(x, y, t, extra)
        local rt = o.rtl(t)
        if extra and extra ~= "" then rt = (rt ~= t) and (extra .. "  " .. rt) or (rt .. extra) end
        t        = rt
        local sz = imgui.CalcTextSize(t)
        x        = math.max(g.x + 2, math.min(g.x + g.w - sz.x - 4, x))
        y        = math.max(g.y + 2, math.min(g.y + g.h - sz.y - 2, y))
        imgui.ImDrawList_AddRectFilled(dl, imgui.ImVec2(x - 3, y - 1), imgui.ImVec2(x + sz.x + 3, y + sz.y + 1), g.cl.label, 3)
        imgui.ImDrawList_AddText1(dl, imgui.ImVec2(x, y), g.cl.hot, t)
    end
    function g.tag(x, y, t, col)
        local sz = imgui.CalcTextSize(t)
        imgui.ImDrawList_AddRectFilled(dl, imgui.ImVec2(x + 5, y - 1), imgui.ImVec2(x + sz.x + 11, y + sz.y + 1), g.cl.label, 3)
        imgui.ImDrawList_AddText1(dl, imgui.ImVec2(x + 8, y), col, t)
    end
    return g
end

M.grid = function(g, name)
    local sq = 100
    for _, s in ipairs(M.steps) do
        if s * g.k >= 14 then
            sq = s
            break
        end
    end
    local a0, b1 = g.Q(g.x, g.y)
    local a1, b0 = g.Q(g.x + g.w, g.y + g.h)
    for a = math.ceil(a0 / sq) * sq, a1, sq do
        local x = g.P(a, 0)
        g.line(x, g.y, x, g.y + g.h, g.cl.grid)
    end
    for b = math.ceil(b0 / sq) * sq, b1, sq do
        local _, y = g.P(0, b)
        g.line(g.x, y, g.x + g.w, y, g.cl.grid)
    end
    g.text(g.x + 4, g.y + 2, name(sq))
end

M.pan = function(g, V, onHandle)
    local down = imgui.IsMouseDown(1) or imgui.IsMouseDown(2)
    if g.hovered and (imgui.IsMouseClicked(2) or (imgui.IsMouseClicked(1) and not onHandle)) then V.pan = {g.m.x, g.m.y} end
    if V.pan and down then
        V.px, V.py = V.px + g.m.x - V.pan[1], V.py + g.m.y - V.pan[2]
        V.pan      = {g.m.x, g.m.y}
    elseif not down then
        V.pan = nil
    end
end

return M
