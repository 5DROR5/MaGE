-- =============================================================================
-- MaGE - the building plan window and its marks in the world
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C      = require("editor/mage/core/Common")
local In     = require("editor/mage/modules/Inside")
local Pl     = require("editor/mage/modules/Plan")
local T      = require("editor/mage/modules/PlanTool")
local Canvas = require("editor/mage/modules/Canvas")
local Store  = require("editor/mage/modules/Store")
local Lk     = require("editor/mage/modules/Links")

local imgui   = ui_imgui
local snapPx  = 9.0
local lift    = 0.05
local ballK   = 0.006
local canvasH = 360
local badgeR  = 10

local E        = nil
local st       = Pl.st
local V        = {zoom = 1.0, px = 0.0, py = 0.0, key = nil, fit = nil}
local V2       = {zoom = 1.0, px = 0.0, py = 0.0, key = nil, fit = nil}
local viewList = {{key = "top", label = "from above"}, {key = "front", label = "from the front"}, {key = "side", label = "from the side"}}

M.fid  = nil
M.last = nil
M.rect = nil

local layList  = {{key = "straight", label = "straight"}, {key = "u", label = "turning back (U)"}, {key = "l", label = "turning a corner (L)"}}
local turnList = {{key = "1", label = "turns right"}, {key = "-1", label = "turns left"}}
local lookList = {{key = "slope", label = "sloped underside"}, {key = "solid", label = "solid to the ground"}, {key = "wood", label = "open wood"}, {key = "metal", label = "metal"}}
local railList = {{key = "none", label = "no"}, {key = "left", label = "left"}, {key = "right", label = "right"}, {key = "both", label = "both sides"}}

M.init = function(env)
    E = env
    Pl.init({roofHost = env.roofHost, ground = env.ground})
    Pl.onSlice = env.onSlice
    Pl.onFace  = env.onFace
    Pl.faces   = env.faces
end

M.tipLines = 3
M.canvasH  = canvasH
M.zoomOf   = function() return V.zoom end
M.zoomTo   = function(z) V.zoom = z end
M.panOf    = function() return V.px, V.py end
M.panTo    = function(x, y) V.px, V.py = x, y end

-- =============================================================================
-- COLOURS
-- =============================================================================

local rgb = {outer = {1.0, 0.6, 0.1, 1}, inner = {0.91, 0.89, 0.83, 1}, faint = {1, 1, 1, 0.25}, sel = {0.2, 0.6, 1.0, 1}, hover = {1, 1, 1, 1},
             add = {0.25, 0.85, 0.35, 1}, bad = {0.95, 0.25, 0.25, 1}, pt = {1, 0.95, 0.2, 1}, mid = {0.35, 0.65, 1.0, 1}, door = {0.6, 0.38, 0.18, 1},
             win = {0.5, 0.78, 1.0, 1}, stairs = {0.42, 0.85, 0.36, 1}, stairsOut = {0.35, 0.6, 1.0, 1}, hole = {0.95, 0.3, 0.3, 0.8},
             roof = {0.85, 0.55, 0.35, 1}, roof2 = {0.95, 0.75, 0.45, 1}, ridge = {1, 0.9, 0.2, 1}, cut = {1, 0.3, 0.9, 1}, gableOn = {0.25, 0.85, 0.35, 1}, gableOff = {0.6, 0.6, 0.6, 1},
             guide = {0.35, 0.9, 0.9, 1}, white = {1, 1, 1, 1}, bg = {0.08, 0.09, 0.11, 1}, badge = {0.16, 0.16, 0.19, 1}, entry = {0.95, 0.7, 0.3, 1},
             grid = {1, 1, 1, 0.07}, gridText = {1, 1, 1, 0.5}, tagBg = {0, 0, 0, 0.7}, ground = {0.55, 0.4, 0.25, 1}}

local u32, cf = {}, {}

local function colU(k)
    if not u32[k] then
        local c = rgb[k] or rgb.white
        u32[k]  = imgui.GetColorU322(imgui.ImVec4(c[1], c[2], c[3], c[4]))
    end
    return u32[k]
end

local function colF(k)
    if not cf[k] then
        local c = rgb[k] or rgb.white
        cf[k]   = ColorF(c[1], c[2], c[3], c[4])
    end
    return cf[k]
end

-- =============================================================================
-- THE POINTER
-- =============================================================================

local function keys(p)
    if not p.p then return p end
    p.esc   = imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Escape))
    p.del   = imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Delete))
    p.enter = imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Enter)) or imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_KeypadEnter))
    p.shift = editor.keyModifiers.shift == true
    p.typed = E.blockUi.typing()
    if p.enter then E.blockUi.typed = nil end
    if p.esc then E.blockUi.typed = nil end
    return p
end

local function mouse(p)
    p.pressed  = imgui.IsMouseClicked(0)
    p.down     = imgui.IsMouseDown(0)
    p.released = imgui.IsMouseReleased(0)
    p.double   = imgui.IsMouseDoubleClicked(0)
    p.right    = p.canvas and imgui.IsMouseClicked(1) or false
    return p
end

local function planeZ(v)
    if st.layer == "roof" then
        local rf = Pl.roofOf(v.fid)
        return rf and rf.z or v.z1
    end
    return v.z0
end

local function canvasPointer()
    local g = M.rect
    if not (g and g.hovered) then return nil end
    local m    = imgui.GetMousePos()
    local x, y = g.Q(m.x, m.y)
    return mouse({p = In.toWorld(g.frame, {x, y}, 0), tol = snapPx / g.k, canvas = true})
end

-- =============================================================================
-- WORLD
-- =============================================================================

local function drawWorld(o, z)
    for _, c in ipairs(o.cmds) do
        if c.k == "line" then
            E.pen.line(vec3(c.a.x, c.a.y, z), vec3(c.b.x, c.b.y, z), colF(c.col))
        elseif c.k == "dot" or c.k == "square" or c.k == "ring" then
            local p = vec3(c.p.x, c.p.y, z)
            E.pen.ball(p, E.blockUi.far(p) * ballK * (c.r / 4.5), colF(c.col))
        elseif c.k == "badge" then
            local p = vec3(c.p.x, c.p.y, z)
            E.pen.ball(p, E.blockUi.far(p) * ballK * 1.6, colF(c.hot and "hover" or (c.on and "sel" or "outer")))
            E.blockUi.label(p + vec3(0, 0, 0.3), tostring(c.n))
        elseif c.k == "label" then
            E.blockUi.label(vec3(c.p.x, c.p.y, z + 0.1), E.rtl(E.lookup(c.s)))
        elseif c.k == "line3" then
            E.pen.line(c.a + vec3(0, 0, 0.02), c.b + vec3(0, 0, 0.02), colF(c.col))
        end
    end
end

-- =============================================================================
-- THE CANVAS
-- =============================================================================

local function bounds(v)
    local lo, hi = {math.huge, math.huge}, {-math.huge, -math.huge}
    for _, q in ipairs(v.pts) do
        local l = In.toLocal(v.frame, q)
        lo      = {math.min(lo[1], l[1]), math.min(lo[2], l[2])}
        hi      = {math.max(hi[1], l[1]), math.max(hi[2], l[2])}
    end
    return lo[1] - 3, hi[1] + 3, lo[2] - 3, hi[2] + 3
end

local function canvas(v, o, h)
    local key = tostring(v.blk and v.blk.ids[1] or v.fid)
    local g   = Canvas.box("magePlanCanvas", h, V, {fit = {bounds(v)}, key = key, least = 160, plainWheel = M.own, rtl = E.rtl,
                                                    cl = {bg = colU("bg"), grid = colU("grid"), text = colU("gridText"), label = colU("tagBg"), hot = colU("white")}})
    g.frame = v.frame
    Canvas.pan(g, V, M.last and M.last.hot)
    Canvas.grid(g, function(sq) return E.tr("%s m a square", tostring(sq)) end)
    local function S(p)
        local l = In.toLocal(v.frame, p)
        return g.P(l[1], l[2])
    end
    for _, c in ipairs(o and o.cmds or {}) do
        if c.k == "line" then
            local ax, ay = S(c.a)
            local bx, by = S(c.b)
            g.line(ax, ay, bx, by, colU(c.col), c.th or 1)
        elseif c.k == "dot" then
            local x, y = S(c.p)
            g.dot(x, y, colU(c.col), c.r)
        elseif c.k == "square" then
            local x, y = S(c.p)
            g.square(x, y, colU(c.col), c.r)
        elseif c.k == "ring" then
            local x, y = S(c.p)
            g.ring(x, y, colU(c.col), c.r)
        elseif c.k == "badge" then
            local x, y = S(c.p)
            if g.inside(x, y) then
                local r = badgeR * imgui.uiscale[0]
                g.dot(x, y, colU(c.hot and "hover" or (c.on and "sel" or "outer")), r, 20)
                g.dot(x, y, colU(c.on and "sel" or "badge"), r - (c.hot and 3 or 2), 20)
                local t  = tostring(c.n)
                local sz = imgui.CalcTextSize(t)
                imgui.ImDrawList_AddText1(imgui.GetWindowDrawList(), imgui.ImVec2(x - sz.x / 2, y - sz.y / 2), colU("white"), t)
            end
        elseif c.k == "label" then
            local x, y = S(c.p)
            if g.inside(x, y) then g.tag(x, y, E.rtl(E.lookup(c.s)), colU(c.col)) end
        end
    end
    M.rect = g
end

-- =============================================================================
-- THE PANEL
-- =============================================================================

M.setLayer = function(layer)
    if st.layer ~= layer then T.layer(layer) end
end

local function wallsOf(v, s)
    local out = {}
    for i, e in pairs(v.f.list or {}) do
        if (s.gids or {[s.gid] = true})[e.gid] then
            local _, _, r = require("editor/mage/modules/Links").partOf(v.f, e.gid)
            if r then out[#out + 1] = {i = i, e = e, r = r} end
        end
    end
    table.sort(out, function(a, b) return a.i < b.i end)
    return out
end

local function chosenWalls()
    local v = st.layer == "walls" and M.fid and Pl.view(M.fid)
    local s = v and st.sel
    if not (s and s.t == "wall") then return nil end
    local list = wallsOf(v, s)
    return (#list > 0) and list or nil, v
end

local alike = {}

local function alikeNow()
    local fid = st.layer == "walls" and M.fid
    if not (fid and Store.find(fid)) then return nil end
    local seq = Store.changes()
    if alike.fid ~= fid or alike.seq ~= seq then
        local on, floors, nums = {}, Pl.floors(fid), {}
        for _, x in ipairs(Lk.twins(fid)) do on[x] = true end
        for k, x in ipairs(floors) do
            if on[x] then nums[#nums + 1] = k end
        end
        alike = {fid = fid, seq = seq, n = #floors, nums = nums}
    end
    return alike
end

local lonely = "no other floor has the same shape as this one: a wall made here is built only on it"

M.sameItem = function()
    if st.layer ~= "walls" and st.layer ~= "stairs" then return nil end
    local A = alikeNow()
    if A and #A.nums < 2 then
        return E.ui.iconItem("magePlanAll", E.iconOf.sameFloors, E.lookup("every floor alike"), E.ui.dim, E.ui.icon, nil, E.lookup(lonely))
    end
    local on   = st.all == true and not (st.layer == "stairs" and st.only)
    local list = chosenWalls()
    if list then
        on = true
        for _, w in ipairs(list) do on = on and not w.e.one end
    end
    local tip = E.tr("%s: %s - click for %s", E.lookup("every floor alike (off: only this floor)"), E.lookup(on and "on" or "off"), E.lookup(on and "off" or "on"))
    if A and #A.nums < A.n then tip = tip .. "\n" .. E.tr("floors of the same shape: %s", table.concat(A.nums, ", ")) end
    if st.layer == "stairs" and st.only then tip = E.lookup("a floor is chosen: new stairs go on it only. with the whole building chosen, on every floor") end
    return E.ui.iconItem("magePlanAll", E.iconOf.sameFloors, E.lookup("every floor alike"), on and E.ui.white or E.ui.grey, E.ui.icon, on and E.ui.pick or nil, tip)
end

M.sameHit = function(hit)
    if hit ~= "magePlanAll" then return false end
    local A = alikeNow()
    if A and #A.nums < 2 then
        E.say(E.lookup(lonely))
        return true
    end
    local list, v = chosenWalls()
    if not list then
        st.all = not st.all
        return true
    end
    local alike, gids = true, {}
    for _, w in ipairs(list) do
        alike           = alike and not w.e.one
        gids[#gids + 1] = w.e.gid
    end
    require("editor/mage/modules/Links").setOne({kind = "inner", id = v.fid, gids = gids}, alike)
    st.all = not alike
    E.dirty()
    return true
end

M.viewItems = function()
    local ui    = E.ui
    local items = {}
    for _, e in ipairs(viewList) do
        local on = (M.side or "top") == e.key
        items[#items + 1] = ui.btnItem(E.lookup(e.label), "magePlanView_" .. e.key, on and ui.on or ui.off, on and ui.white or ui.grey)
    end
    items[#items + 1] = ui.sepItem()
    items[#items + 1] = ui.act("magePlanZin", E.iconOf.zoomIn, M.own and "zoom in (wheel)" or "zoom in (ctrl + wheel)")
    items[#items + 1] = ui.act("magePlanZout", E.iconOf.zoomOut, M.own and "zoom out (wheel)" or "zoom out (ctrl + wheel)")
    items[#items + 1] = ui.act("magePlanZall", E.iconOf.zoomAll, "show it all")
    return items
end

M.viewHit = function(hit)
    local Vw = (M.side and M.side ~= "top") and V2 or V
    if hit == "magePlanZin" then
        Canvas.zoomBy(Vw, 1.5)
    elseif hit == "magePlanZout" then
        Canvas.zoomBy(Vw, 1 / 1.5)
    elseif hit == "magePlanZall" then
        Canvas.showAll(Vw)
    elseif hit and hit:find("^magePlanView_") then
        M.side = hit:sub(#"magePlanView_" + 1)
    else
        return false
    end
    return true
end

local function sideView(v, h)
    local ax               = (M.side == "front") and v.frame.u or vec3(-v.frame.u.y, v.frame.u.x, 0)
    local ids              = Pl.floors(v.fid)
    local rows             = {}
    local lo, hi, zlo, zhi = math.huge, -math.huge, math.huge, -math.huge
    for k, fid in ipairs(ids) do
        local vf = Pl.view(fid)
        if vf then
            local a0, a1 = math.huge, -math.huge
            for _, q in ipairs(vf.pts) do
                local a = C.flat(q - v.frame.o):dot(ax)
                a0, a1  = math.min(a0, a), math.max(a1, a)
            end
            rows[#rows + 1] = {fid = fid, k = k, v = vf, a0 = a0, a1 = a1, z0 = vf.z0, z1 = vf.z1}
            lo, hi, zlo, zhi = math.min(lo, a0), math.max(hi, a1), math.min(zlo, vf.z0), math.max(zhi, vf.z1)
        end
    end
    if #rows == 0 then return end
    local key = "side" .. tostring(ids[1]) .. tostring(M.side)
    local g   = Canvas.box("magePlanSide", h, V2, {fit = {lo - 4.0, hi + 4.0, -2.0, zhi - zlo + 4.0}, key = key, least = 160, plainWheel = M.own, rtl = E.rtl,
                                                   cl = {bg = colU("bg"), grid = colU("grid"), text = colU("gridText"), label = colU("tagBg"), hot = colU("white")}})
    Canvas.pan(g, V2)
    Canvas.grid(g, function(sq) return E.tr("%s m a square", tostring(sq)) end)
    local function P(a, z) return g.P(a, z - zlo) end
    local function seg(a0, z0, a1, z1, col, th)
        local x0, y0 = P(a0, z0)
        local x1, y1 = P(a1, z1)
        g.line(x0, y0, x1, y1, colU(col), th or 1)
    end
    local function along(q) return C.flat(q - v.frame.o):dot(ax) end
    local base = rows[1]
    local gz   = E.ground and E.ground(C.flat(v.pts[1]), base.z0 + 0.5)
    if gz then seg(lo - 4.0, gz, hi + 4.0, gz, "ground", 2) end
    local hover = nil
    for _, r in ipairs(rows) do
        local x0, y1 = P(r.a0, r.z0)
        local x1, y0 = P(r.a1, r.z1)
        local over   = g.hovered and g.m.x >= x0 and g.m.x <= x1 and g.m.y >= y0 and g.m.y <= y1
        if over then hover = r end
        local col = (r.fid == v.fid) and "sel" or (over and "hover" or "outer")
        local th  = (r.fid == v.fid or over) and 3 or 2
        seg(r.a0, r.z0, r.a1, r.z0, col, th)
        seg(r.a1, r.z0, r.a1, r.z1, col, th)
        seg(r.a1, r.z1, r.a0, r.z1, col, th)
        seg(r.a0, r.z1, r.a0, r.z0, col, th)
        local tx, ty = P(r.a0, (r.z0 + r.z1) / 2.0)
        g.tag(tx - 46, ty - 7, tostring(r.k), colU(col))
        local hx, hy = P(r.a1, (r.z0 + r.z1) / 2.0)
        g.tag(hx + 2, hy - 7, string.format("%.2f m", r.z1 - r.z0), colU("gridText"))
        for _, sp in ipairs(r.v.stairs) do
            local e, pl = sp.e, sp.plan
            if e and pl then
                local H    = e.out and (e.h or 0.0) or (r.z1 - r.z0)
                local zb   = r.z0 - (e.out and H or 0.0)
                local scol = (st.sel and st.sel.sid == e.sid) and "sel" or (e.out and "stairsOut" or "stairs")
                local nf   = #pl.flights
                for f, q in ipairs(pl.flights) do
                    local a, b    = along((q[1] + q[2]) * 0.5), along((q[3] + q[4]) * 0.5)
                    local za, zb2 = zb + H * (f - 1) / nf, zb + H * f / nf
                    local n       = pl.ramp and 1 or math.max(1, pl.k or 1)
                    for j = 1, n do
                        local s0, s1 = a + (b - a) * (j - 1) / n, a + (b - a) * j / n
                        local t0, t1 = za + (zb2 - za) * (j - 1) / n, za + (zb2 - za) * j / n
                        if pl.ramp then
                            seg(s0, t0, s1, t1, scol, 2)
                        else
                            seg(s0, t0, s0, t1, scol, 2)
                            seg(s0, t1, s1, t1, scol, 2)
                        end
                    end
                end
            end
        end
    end
    local top = rows[#rows]
    local rf  = Pl.roofOf(top.fid)
    if rf and not rf.off and rf.m.shape ~= "flat" then
        local span = top.a1 - top.a0
        local rise = math.tan(math.rad(rf.m.pitch or 30.0)) * span / 2.0
        seg(top.a0, top.z1, (top.a0 + top.a1) / 2.0, top.z1 + rise, "roof", 2)
        seg((top.a0 + top.a1) / 2.0, top.z1 + rise, top.a1, top.z1, "roof", 2)
    end
    if hover then
        E.blockUi.tipTyped(E.tr("floor %d - click: the plan shows this floor", hover.k))
        if imgui.IsMouseClicked(0) then M.fid, st.sel = hover.fid, nil end
    elseif g.hovered and imgui.IsMouseDoubleClicked(0) then
        Canvas.showAll(V2)
    end
    M.sideSeen = {rows = #rows, hover = hover and hover.fid, at = function(k) return P((rows[k].a0 + rows[k].a1) / 2.0, (rows[k].z0 + rows[k].z1) / 2.0) end}
end

local function wallsPanel(v)
    local ui = E.ui
    local s  = st.sel
    if not v.hollow then
        E.text("the building is not hollow: make it hollow in the buildings tab to draw walls inside", ui.grey)
    elseif v.k == 1 then
        local B = require("editor/mage/modules/Building")
        if not v.high then v.high = {B.groundHigh(v.fid)} end
        local g, base = v.high[1], v.high[2]
        if g and base and g - base >= B.stepLeast then
            E.text(E.tr("part of this floor is under the ground, up to %.2f m: a hollow building starts at the highest ground under it", g - base), ui.orange)
            if ui.button(E.lookup("raise it to the highest ground"), "magePlanHigh") then
                B.toHighGround(v.fid)
                E.dirty()
            end
        end
    end
    if s and s.t == "wall" then
        local list = wallsOf(v, s)
        if #list > 0 then
            local cur, mixed = list[1].e.tex, false
            for _, w in ipairs(list) do mixed = mixed or w.e.tex ~= cur end
            local gids = {}
            for _, w in ipairs(list) do gids[#gids + 1] = w.e.gid end
            if ui.beginProps("magePlanWallTex") then
                ui.prop(E.lookup("texture"))
                E.windowUi.texField("magePlanWallTex", "wall", (not mixed) and cur or nil, "as the inside of the walls", mixed and E.lookup("(mixed)") or nil, nil, function(x)
                    Pl.setWallTex(v.fid, gids, x)
                    E.say(E.lookup("the texture of the chosen inner walls was changed (one undo step)"))
                    E.dirty()
                end)
                ui.endProps()
            end
        end
    end
    if s and s.t == "op" then
        local e = require("editor/mage/modules/Links").partOf(v.f, s.gid)
        local o = e and e.ops and e.ops[s.k]
        if o then
            local door = (o.sill or 0) <= 0.01
            if door then
                E.innerDoor({fid = v.fid, gid = s.gid, k = s.k, o = o, name = E.lookup("the chosen door of the inner wall")})
            else
                local MD = require("editor/mage/core/Modules")
                E.text("the chosen window of the inner wall", ui.on)
                if ui.beginProps("magePlanOp") then
                    ui.prop(E.lookup("model"))
                    local shown = (not o.dae) and E.lookup("choose a model") or MD.label(o.dae)
                    E.windowUi.picker("magePlanOpModel", nil, o.dae and MD.resolve(o.dae) or nil, E.windowUi.modelOptions("windows"), shown, function(val)
                        local ok, why = Pl.setOpModel(v.fid, s.gid, s.k, val)
                        E.say(ok and E.tr("%s: %s", E.lookup("model"), MD.label(val)) or E.tr("it can not be built here: %s", E.lookup(why or "")))
                        E.dirty()
                    end)
                    ui.endProps()
                end
            end
        end
    end
end

M.selRow = function()
    local v = st.layer == "walls" and M.fid and Pl.view(M.fid)
    local s = v and st.sel
    if not s then return nil end
    local ui  = E.ui
    local del = ui.act("magePlanDel", E.iconOf.remove, "delete")
    if s.t == "wall" then
        local list = wallsOf(v, s)
        if #list == 0 then return nil end
        local one = true
        for _, w in ipairs(list) do one = one and w.e.one == true end
        local items = {ui.iconItem("magePlanOne", E.iconOf.floorOne, E.lookup("only on this floor"), one and ui.white or ui.grey, ui.icon, one and ui.pick or nil,
                                   E.tr("%s: %s - click for %s", E.lookup("only on this floor"), E.lookup(one and "on" or "off"), E.lookup(one and "off" or "on")))}
        M.lenOut = {}
        if #list == 1 then
            local r = list[1].r
            items[#items + 1] = ui.sepItem()
            items[#items + 1] = ui.joinItems(ui.iconItem("magePlanLenIcon", E.iconOf.length, E.lookup("length (m)"), ui.grey, ui.icon, nil, E.lookup("length (m)")),
                                             ui.numItem("magePlanLen", C.flat(r.b - r.a):length(), In.least, 100.0, M.lenOut))
        end
        items[#items + 1] = ui.sepItem()
        items[#items + 1] = del
        return (#list == 1) and E.tr("inner %d", list[1].i) or E.tr("%d inner", #list), items
    elseif s.t == "corner" then
        return E.tr("corner %d", s.i), {del}
    elseif s.t == "op" then
        local e = require("editor/mage/modules/Links").partOf(v.f, s.gid)
        local o = e and e.ops and e.ops[s.k]
        if not o then return nil end
        return E.lookup(((o.sill or 0) <= 0.01) and "door" or "window"), {del}
    end
    return nil
end

M.selHit = function(hit)
    local s = st.sel
    local v = s and M.fid and Pl.view(M.fid)
    if not v then return false end
    if s.t == "wall" and M.lenOut and M.lenOut[1] then
        local ok, why = Pl.setLen(v.fid, s.gid, M.lenOut[1])
        E.say(ok and E.lookup("the wall has the typed length (one undo step)") or E.lookup(why or ""))
        E.dirty()
        return true
    end
    if hit == "magePlanOne" and s.t == "wall" then
        local list = wallsOf(v, s)
        local one  = true
        for _, w in ipairs(list) do one = one and w.e.one == true end
        local gids = {}
        for _, w in ipairs(list) do gids[#gids + 1] = w.e.gid end
        require("editor/mage/modules/Links").setOne({kind = "inner", id = v.fid, gids = gids}, not one)
        E.dirty()
        return true
    end
    if hit ~= "magePlanDel" then return false end
    if s.t == "wall" then
        T.dropWalls(v.fid, s)
        E.say(E.lookup("the inner wall is gone (ctrl+z brings it back)"))
    elseif s.t == "op" then
        Pl.dropOp(v.fid, s.gid, s.k)
        E.say(E.lookup("the opening is gone (ctrl+z brings it back)"))
    elseif s.t == "corner" then
        local ok, why = Pl.dropCorner(v.fid, s.i, st.all)
        E.say(E.lookup(ok and "the corner was deleted (one undo step)" or why))
    end
    st.sel = nil
    E.dirty()
    return true
end

local function entryPanel(v, key)
    local ui = E.ui
    local en = nil
    for _, x in ipairs(Pl.entriesOf(v.fid)) do if x.key == key then en = x end end
    if not en then
        st.sel = nil
        return
    end
    local over = en.over or {}
    E.text(en.park and "the chosen ramp of the parking entrance: made by itself, from the ground up to the floor" or "the chosen stairs of the door: made by themselves, from the ground up to the floor", ui.on)
    if not en.ok then E.text(en.why or "", ui.orange) end
    local function put(fn)
        Pl.setEntry(v.fid, key, fn)
        E.dirty()
    end
    if not ui.beginProps("magePlanEntry") then return end
    ui.prop("")
    local ho, off = ui.check("magePlanEntryOff", en.park and "no ramp here" or "no stairs here", over.off == true)
    if ho then put(function(x) x.off = off or nil end) end
    if not en.park then
        ui.prop(E.lookup("style"))
        local lk = ui.choose("magePlanEntryLook", lookList, over.look or "solid", "solid")
        if lk then put(function(x) x.look = lk end) end
        ui.prop(E.lookup("railing"))
        local r = ui.choose("magePlanEntryRail", railList, over.rail or "none", "none")
        if r then put(function(x) x.rail = r end) end
    end
    ui.prop(E.lookup(en.park and "the ramp" or "treads"))
    E.windowUi.texField("magePlanEntryTread", "wall", over.tex and over.tex.tread, "as the style", nil, nil, function(t)
        put(function(x)
            x.tex       = x.tex or {}
            x.tex.tread = (t ~= "") and t or nil
        end)
    end)
    ui.prop(E.lookup("the rest"))
    E.windowUi.texField("magePlanEntryBody", "wall", over.tex and over.tex.body, "as the style", nil, nil, function(t)
        put(function(x)
            x.tex      = x.tex or {}
            x.tex.body = (t ~= "") and t or nil
        end)
    end)
    ui.endProps()
end

local function stairsPanel(v)
    local ui = E.ui
    if st.sel and st.sel.t == "entry" then return entryPanel(v, st.sel.key) end
    local set = st.stairs
    local sid = st.sel and st.sel.t == "stairs" and st.sel.sid
    local cur = set
    if sid then
        for _, sp in ipairs(v.stairs) do if sp.e.sid == sid then cur = sp.e end end
    end
    local function put(fn, refit)
        if sid then
            local ok, why = Pl.setStairs(v.fid, sid, function(e)
                fn(e)
                if refit then Pl.stairsKeep(v, e) end
            end)
            if not ok and why then E.say(E.lookup(why)) end
            E.dirty()
        else
            fn(set)
        end
    end
    E.text(sid and "the chosen stairs: what you change here changes them" or "nothing chosen: these are the settings of the next stairs you draw", sid and ui.on or ui.grey)
    if not ui.beginProps("magePlanStairs") then return end
    ui.prop(E.lookup("shape"))
    local lays = layList
    if v.cfg and v.cfg.parking and not cur.out then
        lays = {layList[1], layList[2], layList[3], {key = "ramp", label = "a ramp"}}
    end
    local l = ui.choose("magePlanLay", lays, cur.lay or "straight", "straight")
    if l then
        put(function(e)
            e.lay = l
            if sid and In.isRamp(l) then
                local tex = require("editor/mage/modules/Building").parkTex()
                Pl.stairsWide(e, set.rampW or In.ramp.width)
                e.tex = {tread = e.tex and e.tex.tread or tex.ramp, body = e.tex and e.tex.body or tex.wall}
            end
        end, true)
    end
    local ramp = In.isRamp(cur.lay)
    if ramp then
        E.text(E.tr("a ramp of %d%% at most, as long as the floor's height needs. a hole in the floor above", math.floor(In.ramp.slope * 100 + 0.5)), ui.grey)
        ui.prop(E.lookup("width (m)"))
        local w = ui.number("magePlanRampW", "magePlanRampWdec", "magePlanRampWinc", sid and cur.W or set.rampW or In.ramp.width, In.ramp.lane, In.ramp.most, In.ramp.width, 0.1)
        if w then
            put(function(e)
                if sid then Pl.stairsWide(e, w) else e.rampW = w end
            end, true)
        end
    end
    if (cur.lay or "straight") ~= "straight" and not ramp then
        ui.prop(E.lookup("turn"))
        local t = ui.choose("magePlanTurn", turnList, tostring(cur.turn or 1), "1")
        if t then put(function(e) e.turn = (t == "-1") and -1 or nil end) end
    end
    if not ramp then
        ui.prop(E.lookup("width (m)"))
        local w = ui.number("magePlanW", "magePlanWdec", "magePlanWinc", cur.W or In.stair.width, In.stair.least, 4.0, In.stair.width, 0.05)
        if w then put(function(e) Pl.stairsWide(e, w) end) end
        ui.prop(E.lookup("style"))
        local lk = ui.choose("magePlanLook", lookList, cur.look or "slope", "slope")
        if lk then put(function(e) e.look = lk end) end
        ui.prop(E.lookup("railing"))
        local r = ui.choose("magePlanRail", railList, cur.rail or "both", "both")
        if r then put(function(e) e.rail = r end) end
    end
    ui.prop("")
    if not cur.out then
        local on  = cur.guard == true
        local tip = E.tr("%s: %s - click for %s", E.lookup("a railing around the hole above, on every floor, not on the way in and out of the stairs"), E.lookup(on and "on" or "off"), E.lookup(on and "off" or "on"))
        if ui.row({ui.iconItem("magePlanGuard", "mage.fence_line", E.lookup("railing around the hole"), on and ui.white or ui.grey, ui.icon, on and ui.pick or nil, tip)}) == "magePlanGuard" then
            put(function(e) e.guard = (not on) or nil end)
        end
    end
    if not sid then
        local ho, out = ui.check("magePlanOut", "outside stairs: drawn outside a wall, up to this floor", set.out == true)
        if ho then set.out = out end
    end
    ui.prop(E.lookup("treads"))
    E.windowUi.texField("magePlanTread", "wall", cur.tex and cur.tex.tread or set.tread, "as the style", nil, nil, function(x)
        put(function(e)
            e.tex       = e.tex or {}
            e.tex.tread = (x ~= "") and x or nil
            if not sid then e.tread = e.tex.tread end
        end)
    end)
    ui.prop(E.lookup("the rest"))
    E.windowUi.texField("magePlanBody", "wall", cur.tex and cur.tex.body or set.body, "as the style", nil, nil, function(x)
        put(function(e)
            e.tex      = e.tex or {}
            e.tex.body = (x ~= "") and x or nil
            if not sid then e.body = e.tex.body end
        end)
    end)
    ui.endProps()
    if sid and cur.out then
        local sp = nil
        for _, x in ipairs(v.stairs) do if x.e.sid == sid then sp = x end end
        if sp and sp.plan and E.ui.button(E.lookup("a door at the top of the stairs"), "magePlanDoor") then
            local q    = (sp.plan.last[1] + sp.plan.last[2]) * 0.5
            local side = sp.Wd * (sp.W / 2.0 + 0.15)
            for _, at in ipairs({q, q - sp.R * 0.6 + side, q - sp.R * 0.6 - side}) do
                if E.doorAt(v.fid, at) then
                    E.dirty()
                    break
                end
            end
        end
    end
    E.text(sid and "drag the white squares: length and width. drag the stairs: move them. Delete removes them. a click outside: nothing chosen" or "drag a rectangle that touches the building: the stairs fill it and go up from where you start to where you let go. double click by a wall: stairs of the usual size", ui.grey)
end

M.overCanvas = function()
    return M.rect ~= nil and M.rect.hovered == true and M.rect.at == M.frameNo
end

local function pickFid(ids, fid)
    if fid then M.fid = fid end
    local inIds = false
    for _, x in ipairs(ids) do if x == M.fid then inIds = true end end
    if not inIds then M.fid, V.key = ids[1], nil end
end

M.hub = function(layer, ids, frameNo, fid, h, own)
    M.frameNo, M.own = frameNo, own == true
    if st.layer ~= layer then T.layer(layer) end
    pickFid(ids, fid)
    local v = M.fid and Pl.view(M.fid)
    if not v then
        M.rect, M.last = nil, nil
        E.text("a plan works on a building of a free shape", E.ui.grey)
        return nil
    end
    local ptr      = canvasPointer()
    local o        = T.update(v.fid, keys(ptr or mouse({tol = (M.rect and M.rect.k) and snapPx / M.rect.k or nil})))
    M.last, M.over = o, ptr ~= nil
    if ptr or st.draw or st.drag or st.cut or st.press then drawWorld(o, planeZ(v) + lift) end
    if o.tip and ptr and not M.own then E.blockUi.tipTyped(E.lookup(o.tip) .. (o.tip2 and ("\n" .. E.lookup(o.tip2)) or "")) end
    if o.showAll and ptr then Canvas.showAll(V) end
    if o.say then E.say(o.say) end
    if o.wrote then
        E.dirty()
        E.blockUi.typed = nil
    end
    M.body(v, o, layer, h or canvasH * imgui.uiscale[0], frameNo)
    return v
end

M.panels = function(layer, ids)
    if st.layer ~= layer then T.layer(layer) end
    pickFid(ids, nil)
    local v = M.fid and Pl.view(M.fid)
    if not v then
        E.text("a plan works on a building of a free shape", E.ui.grey)
        return nil
    end
    if layer == "stairs" then stairsPanel(v) elseif layer == "walls" then wallsPanel(v) end
    return v
end

M.tipBox = function()
    local tipH = M.tipLines * imgui.GetTextLineHeightWithSpacing()
    local o    = M.over and M.last or nil
    imgui.BeginChild1("magePlanTip", imgui.ImVec2(0, tipH), false, imgui.WindowFlags_NoScrollbar)
    E.text((o and o.tip) or " ", E.ui.grey)
    if o and o.tip2 then E.text(o.tip2, E.ui.grey) end
    imgui.EndChild()
end

M.body = function(v, o, layer, h, frameNo, keep)
    local rf = (layer == "roof") and Pl.roofOf(v.fid)
    if rf and rf.off then E.text("no pitched roof yet: drag a rectangle from a wall. the part inside gets its own shape, the rest becomes a flat roof", E.ui.orange) end
    if keep then h = math.max(200, imgui.GetContentRegionAvail().y - keep) end
    if M.side and M.side ~= "top" then
        M.rect = nil
        sideView(v, h)
    else
        canvas(v, o, h)
        M.rect.at = frameNo
    end
end

return M
