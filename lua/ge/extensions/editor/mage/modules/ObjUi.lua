-- =============================================================================
-- MaGE - the objects tab: a fence, a deck on columns, stairs or a shape, chosen in the world, with its drawing
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C  = require("editor/mage/core/Common")
local S  = require("editor/mage/modules/Shapes")
local Se = require("editor/mage/modules/ObjSession")
local F  = require("editor/mage/modules/Fence")
local Mk = require("editor/mage/modules/ObjMake")
local D  = require("editor/mage/modules/DeckEdit")
local T  = require("editor/mage/modules/Structs")

local imgui = ui_imgui

local E           = nil
local press       = nil
local st          = Se.state
local lk, tr, say = Se.lk, Se.tr, Se.say

local turnStep  = math.rad(15)
local viewTilt  = math.rad(25)
local ghostName = Se.ghostName

local kindLabel = {fence = "fence", deck = "gas station", stairs = "stairs", shape = "shape"}
local hubs      = {
    fence = {{key = "style", icon = "mage.fence_line", label = "style"}, {key = "posts", icon = "view_week", label = "posts"}, {key = "texture", icon = "mage.materials", label = "texture"}},
    deck  = {{key = "size", icon = "crop_free", label = "size"}, {key = "columns", icon = "mage.gas_station", label = "columns"}, {key = "railing", icon = "mage.fence_line", label = "railing"},
             {key = "texture", icon = "mage.materials", label = "texture"}},
    stairs = {{key = "steps", icon = "mage.stairs", label = "steps"}, {key = "railing", icon = "mage.fence_line", label = "railing"}, {key = "texture", icon = "mage.materials", label = "texture"}},
    shape  = {{key = "base", icon = "mage.shapes4", label = "base"}, {key = "texture", icon = "mage.materials", label = "texture"}},
}
local faces = {
    fence  = {{key = "rail", label = "posts and lines"}},
    deck   = {{key = "top", label = "top"}, {key = "side", label = "side"}, {key = "bottom", label = "bottom"}, {key = "legs", label = "columns"}, {key = "beams", label = "beams"}, {key = "rail", label = "railing"}},
    stairs = {{key = "tread", label = "treads"}, {key = "riser", label = "risers"}, {key = "side", label = "side"}, {key = "bottom", label = "bottom"}, {key = "frame", label = "frame"}, {key = "rail", label = "railing"}},
    shape  = {{key = "top", label = "top"}, {key = "side", label = "side"}, {key = "bottom", label = "bottom"}},
}
local secForms = {{key = "round", icon = "mage.shape_circle", label = "circle"}, {key = "ellipse", icon = "mage.shape_ellipse", label = "ellipse"},
                  {key = "rect", icon = "mage.shape_rectangle", label = "rectangle"}, {key = "poly", icon = "mage.shape_hexagon", label = "polygon"}}
local legLays = {{key = "mid", icon = "mage.legs_mid", label = "from the middle: half the spacing to every side of the middle, none at the edge"}, {key = "grid", icon = "mage.legs_grid", label = "a grid"}, {key = "rows", icon = "mage.legs_rows", label = "rows"}, {key = "edge", icon = "mage.legs_edge", label = "along the edge"},
                   {key = "corners", icon = "mage.legs_corners", label = "at the corners"}, {key = "hand", icon = "mage.legs_hand", label = "by hand: drag them in the drawing"}}
local stairLays = {{key = "straight", label = "straight"}, {key = "u", label = "turning back (U)"}, {key = "l", label = "turning a corner (L)"}}
local stairSty  = {{key = "slope", label = "sloped underside"}, {key = "solid", label = "solid to the ground"}, {key = "wood", label = "open wood"}, {key = "metal", label = "metal"}}
local railSides = {{key = "none", label = "no"}, {key = "left", label = "left"}, {key = "right", label = "right"}, {key = "both", label = "both sides"}}

-- =============================================================================
-- THE OBJECT
-- =============================================================================

local function kindOf(o)
    local p = o and o.pieces[1]
    if not p then return nil end
    if p.kind == "steps" then return "stairs" end
    if p.kind == "bar" and p.railing then return "fence" end
    if p.kind == "body" then return p.base and "shape" or "deck" end
    return nil
end

local function piece()
    return st.obj and st.obj.pieces[1]
end

local function dropLines(q)
    local keep = {}
    for i, l in ipairs(q.railing.lines) do if not M.cvSel[i] then keep[#keep + 1] = l end end
    q.railing.lines = (#keep > 0) and keep or nil
end

local function edit(fn, name)
    Se.change(function(o) fn(o.pieces[1], o) end, name)
end

local function num(id, label, cur, lo, hi, step, def)
    if def == nil then
        E.ui.prop(label)
    else
        local back = false
        E.ui.back("ou_" .. id .. "_def", label, math.abs(cur - def) > 1e-6, function() back = true end)
        if back then return def end
    end
    return E.ui.number("ou_" .. id, "ou_" .. id .. "_dec", "ou_" .. id .. "_inc", cur, lo, hi, nil, step)
end

local function railDef(r, key)
    local s = r.style and F.styleOf(r.style)
    return (s and s.railing[key]) or S.railOf[key]
end

local function check(id, label, on)
    E.ui.prop("")
    local hit, v = E.ui.check("ou_" .. id, lk(label), on)
    if hit then return v == true end
    return nil
end

M.secOf = function(sec, size)
    return {form = sec and sec.form or "round", size = size, depth = sec and sec.depth or size, sides = sec and sec.sides or S.secOf.sides}
end

M.secRows = function(id, sec, lo, hi, write)
    local ui   = E.ui
    local form = (sec.form == "square") and "rect" or sec.form
    ui.prop("section")
    local f = ui.choose("ou_" .. id .. "f", secForms, form, "round")
    if f then return write({form = f, size = sec.size, depth = sec.depth, sides = sec.sides}) end
    local v = num(id .. "w", "width (m)", sec.size, lo, hi, 0.01)
    if v then return write({form = form, size = v, depth = sec.depth, sides = sec.sides}) end
    if form == "rect" or form == "ellipse" then
        v = num(id .. "d", "depth (m)", sec.depth or sec.size, lo, hi, 0.01)
        if v then return write({form = form, size = sec.size, depth = v, sides = sec.sides}) end
    elseif form == "poly" then
        v = num(id .. "s", "sides", sec.sides or S.secOf.sides, 3, S.secOf.sidesMost, 1)
        if v then return write({form = form, size = sec.size, depth = sec.depth, sides = math.floor(v + 0.5)}) end
    end
end

M.secItems = function(id, sec, lo, hi)
    local ui    = E.ui
    local form  = (sec.form == "square") and "rect" or sec.form
    local out   = {}
    local items = {}
    for _, f in ipairs(secForms) do
        local on = form == f.key
        items[#items + 1] = ui.iconItem(id .. "f_" .. f.key, f.icon, lk(f.label), on and ui.white or ui.grey, ui.icon, on and ui.pick or nil, lk(f.label))
    end
    items[#items + 1] = ui.sepItem()
    items[#items + 1] = ui.joinItems(ui.iconItem(id .. "wi", "swap_horiz", lk("width (m)"), ui.grey, ui.icon, nil, lk("width (m)")), ui.numItem(id .. "w", sec.size, lo, hi, out, 0.01))
    if form == "rect" or form == "ellipse" then
        out.d = {}
        items[#items + 1] = ui.joinItems(ui.iconItem(id .. "di", "swap_vert", lk("depth (m)"), ui.grey, ui.icon, nil, lk("depth (m)")), ui.numItem(id .. "d", sec.depth or sec.size, lo, hi, out.d, 0.01))
    elseif form == "poly" then
        out.s = {}
        items[#items + 1] = ui.joinItems(ui.iconItem(id .. "si", E.iconOf.shape.polygon, lk("sides"), ui.grey, ui.icon, nil, lk("sides")), ui.numItem(id .. "s", sec.sides or S.secOf.sides, 3, S.secOf.sidesMost, out.s, 1))
    end
    return items, function(hit)
        local f = hit and hit:sub(1, #id + 2) == id .. "f_" and hit:sub(#id + 3)
        if f then return {form = f, size = sec.size, depth = sec.depth, sides = sec.sides} end
        if out[1] then return {form = form, size = out[1], depth = sec.depth, sides = sec.sides} end
        if out.d and out.d[1] then return {form = form, size = sec.size, depth = out.d[1], sides = sec.sides} end
        if out.s and out.s[1] then return {form = form, size = sec.size, depth = sec.depth, sides = math.floor(out.s[1] + 0.5)} end
        return nil
    end
end

local function plainSec(s)
    return {form = s.form, depth = (s.form == "rect" or s.form == "ellipse") and s.depth or nil, sides = (s.form == "poly") and s.sides or nil}
end

-- =============================================================================
-- OPENING AND CLOSING
-- =============================================================================

local function openCopy(of, copy)
    local rec = S.mapFind(of)
    if not rec then return end
    Se.release()
    Se.open(rec, copy)
    st.chosen                               = copy and {id = copy, of = of} or nil
    st.hub                                  = (hubs[kindOf(st.obj)] or {{key = "texture"}})[1].key
    M.cvSel, M.node, press                  = {}, nil, nil
    M.prof.sel, M.prof.bands, M.prof.camKey = nil, {}, nil
    M.look                                  = nil
end

local function fromWorld()
    local sel = E.preview.selectedIds()
    local id  = (#sel == 1 and sel[1] > 0) and sel[1] or nil
    if id == st.seen then return end
    st.seen = id
    if not id then return end
    local obj = scenetree.findObjectById(id)
    local of  = obj and obj:getClassName() == "TSStatic" and S.ownerOf(obj:getField("shapeName", 0))
    if not of or (st.obj and st.obj.id == of) then return end
    openCopy(of, id)
end

M.choose = function(shp)
    if not shp then
        st.chosen = nil
        return
    end
    st.seen = shp.id
    if not (st.obj and st.obj.id == shp.of) then openCopy(shp.of, shp.id) end
    if st.obj and shp.face == "legs" and kindOf(st.obj) == "deck" then st.hub = "columns" end
end

local function camera(from)
    local b = Se.built().bounds
    if not b then return end
    local c    = Se.W((b.lo + b.hi) * 0.5)
    local size = math.max(2.0, (b.hi - b.lo):length() * st.frame.s * 1.4)
    local pos  = c + Se.Wd(from or vec3(0, -1, 0)) * size + vec3(0, 0, from and 0.0 or size * math.sin(viewTilt))
    local rot  = quatFromDir(c - pos)
    core_camera.setPosRot(0, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w)
end

-- =============================================================================
-- PLACING COPIES
-- =============================================================================

M.startPlacing = function(id)
    local rec = S.mapFind(id)
    if not (rec and rec.file) then return say("done first: the object is not in the map yet") end
    if st.obj and st.dirty then Se.done(true) end
    if st.obj then Se.close() end
    Se.dropGhost()
    local list = {}
    for _, sm in ipairs(S.shownOf(S.build(rec))) do list[#list + 1] = {verts = sm.verts, normals = sm.normals, uvs = sm.uvs, faces = sm.faces, material = E.preview.plainMat(sm.material)} end
    if #list == 0 then return end
    local o = createObject('ProceduralMesh')
    o:setPosition(vec3(0, 0, -10000))
    o.canSave = false
    o:registerObject(ghostName)
    o:setField('collisionType', 0, 'None')
    scenetree.MissionGroup:add(o.obj)
    o:createMesh({list})
    st.placing = {id = id, file = rec.file, yaw = 0.0, name = rec.name}
    say(tr("%s: a click in the world puts a copy there. Esc: stop", rec.name))
end

local function aim(g, at, click)
    local a = g.anchor
    if not a then
        if click then g.anchor = {at = at, held = true} end
        return at, false
    end
    local done, dir = E.placeUi.aim(a, at)
    if dir then g.yaw = dir end
    if done then g.anchor = nil end
    return a.at, done
end

M.placeUpdate = function(ray, click)
    local g = st.placing
    if imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Escape)) then return Se.dropGhost() end
    local o = scenetree.findObject(ghostName)
    local d = ray and E.town.castPast(ray.pos, ray.dir, Se.far)
    if not (o and d) then return end
    if imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Comma)) then g.yaw = g.yaw - turnStep end
    if imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Period)) then g.yaw = g.yaw + turnStep end
    local at, done = aim(g, ray.pos + ray.dir * d, click)
    local q        = {0.0, 0.0, math.sin(g.yaw / 2), math.cos(g.yaw / 2)}
    local m        = QuatF(q[1], q[2], q[3], q[4]):getMatrix()
    m:setPosition(at)
    o:setTransform(m)
    imgui.SetTooltip(E.rtl(lk(g.anchor and "move the mouse to turn it, click: put it here" or "click: the place of the copy, then a second click turns it. comma and period: turn it. Esc: stop")
                           .. "\n" .. tr("%d degrees", math.floor(math.deg(g.yaw) + 0.5) % 360)))
    if not done then return end
    local id, file = g.id, g.file
    if Se.legsDown(S.mapFind(g.id) or {pieces = {}}) then
        local own = Se.ownCopy(S.mapFind(g.id))
        if not own then return say("could not write the new object") end
        id, file            = own.id, own.file
        st.refitNew[own.id] = true
    end
    local stem, n = "mageObj_" .. id .. "_", 1
    while scenetree.findObject(stem .. n) do n = n + 1 end
    editor.history:commitAction("MageObjectPlace", {file = file, name = stem .. n, at = {at.x, at.y, at.z}, rot = q}, Se.unplace, Se.placeCopy)
    E.dirty()
    say(tr("%s placed (ctrl+z takes it back)", stem .. n))
end

-- =============================================================================
-- HEAD
-- =============================================================================

local function head()
    local ui   = E.ui
    local kind = kindOf(st.obj)
    ui.heading(lk(kind and kindLabel[kind] or "object"))
    local on    = st.obj ~= nil
    local saved = on and S.mapFind(st.obj.id) ~= nil
    local acts  = {ui.iconItem("objdone", "mage.build", lk("done: write the object and update every copy"), (on and st.dirty) and ui.red or ui.dim, ui.icon, nil,
                               lk("done: write the object and update every copy")),
                   ui.act("objcam", E.iconOf.focus, "the camera on the object"),
                   ui.act("objkill", E.iconOf.remove, "delete the object"),
                   ui.act("objlib", E.iconOf.toSaved, "save in the library, for every map"),
                   ui.act("objplace", "add_location", "place copies of the object in the world, one click each")}
    local list = {}
    for _, o in ipairs(S.mapList()) do list[#list + 1] = {value = o.id, label = o.name} end
    E.windowUi.picker("objpick", lk("object"), on and st.obj.id or nil, list, on and st.obj.name or lk("click an object in the world"), function(v)
        local ids = Se.copiesOf(v)
        openCopy(v, ids[1])
    end, acts, function(hit)
        if not on then return end
        if hit == "objdone" then
            if st.dirty then Se.done() end
        elseif hit == "objcam" then
            camera()
        elseif hit == "objkill" then
            Se.remove(st.obj.id)
        elseif hit == "objlib" then
            Se.toLibrary()
        elseif hit == "objplace" then
            if not saved then
                say("done first, then place copies")
            else
                if not E.chooseOn() then editor.selectEditMode(editor.editModes.mageChoose) end
                M.startPlacing(st.obj.id)
            end
        end
    end)
end

local function hubRow(kind)
    local ui    = E.ui
    local items = {}
    for _, h in ipairs(hubs[kind]) do items[#items + 1] = ui.iconItem("objhub_" .. h.key, h.icon, lk(h.label), ui.blue, ui.big, (st.hub == h.key) and ui.pick or nil, lk(h.label)) end
    E.tabUi.gap()
    imgui.Separator()
    E.tabUi.gap()
    local hit = E.tabUi.iconRow(items, #items)
    E.tabUi.gap()
    imgui.Separator()
    E.tabUi.gap()
    if hit then st.hub = hit:sub(#"objhub_" + 1) end
end

local function facts()
    local ui    = E.ui
    local n     = Se.built().tris
    local level = S.triLevel(n)
    local col   = (level == "bad" and ui.red) or (level == "warn" and ui.orange) or ui.head
    local items = {}
    for k, f in ipairs({{"parts", tostring(#st.obj.pieces), ui.head}, {"copies", tostring(math.max(#Se.copiesOf(st.obj.id), st.copy and 1 or 0)), ui.head}, {"triangles", tostring(n), col}}) do
        if k > 1 then items[#items + 1] = ui.textItem("|", ui.grey) end
        items[#items + 1] = ui.textItem(E.rtl(lk(f[1])), ui.grey)
        items[#items + 1] = ui.textItem(f[2], f[3])
        if k == 3 then items[#items].tip = lk("triangles: up to 5,000 is light, from 5,000 it is yellow, from 20,000 red. a copy far away uses fewer") end
    end
    E.tabUi.gap()
    imgui.Separator()
    ui.row(items)
end

-- =============================================================================
-- PANELS
-- =============================================================================

local panels = {}

local function styleRow(r, write)
    local ui   = E.ui
    local list = {}
    for _, s in ipairs(F.styles()) do list[#list + 1] = {value = s.key, label = lk(s.name), tags = {lk(s.mine and "mine" or "ready")}} end
    local cur  = r.style and F.styleOf(r.style)
    local mine = cur and cur.mine
    ui.prop("style")
    E.windowUi.picker("ou_style", nil, cur and cur.key or nil, list, cur and lk(cur.name) or lk("choose a style"), function(v)
        local s = F.styleOf(v)
        if s then write(F.styleLook(s), s.key) end
    end, {ui.act("ou_stylesave", "save", "save as a style, under the name of the object"),
          ui.iconItem("ou_styledel", E.iconOf.remove, lk("delete this style of mine"), mine and ui.white or ui.dim, ui.icon, nil,
                      lk(mine and "delete this style of mine: the fences made from it stay as they are" or "only a style of my own can be deleted"))}, function(hit)
        if hit == "ou_styledel" then
            if cur and F.dropStyle(cur.key) then
                say(tr("the style %s is deleted: the fences made from it stay as they are", cur.name))
            else
                say("only a style of my own can be deleted")
            end
            return
        end
        local key, why = F.saveStyle(st.obj.name, {tex = piece().tex, railing = r})
        if key then edit(function(q) if q.railing then q.railing.style = key end end) end
        say(key and tr("saved as the style %s", st.obj.name) or lk(why))
    end)
end

function panels.style(p)
    local r = p.railing
    E.ui.beginProps("ou_style")
    styleRow(r, function(look, key)
        edit(function(q)
            q.railing.lines, q.railing.pf, q.railing.h, q.railing.gap, q.railing.post = look.railing.lines, look.railing.pf, look.railing.h, look.railing.gap, look.railing.post
            q.railing.style                                                           = key
            for k, v in pairs(look.tex or {}) do q.tex[k] = v end
        end, "MageObjectStyle")
    end)
    E.ui.endProps()
    if M.lineUnit then M.lineUnit(p) end
    E.ui.beginProps("ou_style2")
    local v = num("gap", "unit length (m)", r.gap, 0.2, 50.0, 0.1, railDef(r, "gap"))
    if v then edit(function(q) q.railing.gap = v end) end
    if st.obj.fence then
        E.ui.prop("")
        local ho, ov = E.ui.check("objfenceown", lk("own settings: a change in the other parts of this fence does not touch this part"), st.obj.fence.own == true)
        if ho then Se.change(function(o) o.fence.own = ov or nil end) end
    end
    E.ui.endProps()
end

function panels.posts(p)
    local r = p.railing
    E.ui.beginProps("ou_posts")
    local v = num("h", "height (m)", r.h, 0.2, 10.0, 0.05, railDef(r, "h"))
    if v then edit(function(q) q.railing.h = v end) end
    v = num("gap", "spacing (m)", r.gap, 0.2, 50.0, 0.1, railDef(r, "gap"))
    if v then edit(function(q) q.railing.gap = v end) end
    M.secRows("post", M.secOf(r.pf, r.post), 0.01, 1.0, function(s)
        edit(function(q) q.railing.post, q.railing.pf = s.size, plainSec(s) end)
    end)
    E.ui.endProps()
end

local function railPanel(p, sides)
    local ui = E.ui
    local r  = p.railing
    ui.beginProps("ou_rail")
    if sides then
        ui.prop("railing")
        local s = ui.choose("ou_railside", railSides, p.rail or "none", "both")
        if s then edit(function(q) q.rail = (s ~= "none") and s or nil end) end
    else
        local hit = check("railon", "a railing around the deck", r ~= nil)
        if hit ~= nil then
            edit(function(q)
                if hit then
                    local all = {}
                    for i = 1, #q.pts do all[tostring(i)] = true end
                    q.railing = S.cleanRailing({h = 1.0, gap = 1.5, post = 0.06, mids = 2, sides = all}, #q.pts)
                else
                    q.railing = nil
                end
            end)
            return ui.endProps()
        end
    end
    if r or (sides and p.rail) then
        styleRow(r or {}, function(look, key)
            edit(function(q)
                q.railing = q.railing or {sides = sides and nil or {}}
                for k, v in pairs(look.railing) do if k ~= "down" then q.railing[k] = v end end
                q.railing.style = key
                q.railing       = S.cleanRailing(q.railing, q.kind == "body" and #q.pts or nil)
            end, "MageObjectStyle")
        end)
    end
    if r then
        local v = num("rh", "height (m)", r.h, 0.2, 10.0, 0.05, S.railOf.h)
        if v then edit(function(q) q.railing.h = v end) end
        v = num("rg", "spacing (m)", r.gap, 0.2, 50.0, 0.1, S.railOf.gap)
        if v then edit(function(q) q.railing.gap = v end) end
    end
    ui.endProps()
end

function panels.railing(p)
    railPanel(p, p.kind == "steps")
end

local function thickOf(p)
    return p.rings[#p.rings].h
end

function panels.size(p)
    local th  = thickOf(p)
    local top = p.o.z + th
    E.ui.beginProps("ou_size")
    local v = num("top", "height (m)", top, 0.1, 200.0, 0.1)
    if v then
        edit(function(q)
            q.o.z = math.max(0.0, v - thickOf(q))
            if q.legs then q.legs.len = math.max(0.05, q.o.z) end
        end)
    end
    v = num("thick", "thickness (m)", th, 0.02, 5.0, 0.01, Mk.deckOpt.t)
    if v then
        local q       = deepcopy(p)
        local ok, why = D.lowerBottom(q, v - D.thick(q))
        if ok then edit(function(_, o) o.pieces[1] = q end, "MageDeckShape") else say(why) end
    end
    E.ui.endProps()
    M.deckUnit(p)
end

function panels.columns(p)
    local ui = E.ui
    local l  = p.legs
    ui.beginProps("ou_cols")
    local hit = check("legson", "columns down to the ground", l ~= nil)
    if hit ~= nil then
        edit(function(q) q.legs = hit and S.deckLegs(math.max(0.05, q.o.z)) or nil end)
        return ui.endProps()
    end
    if not l then return ui.endProps() end
    ui.prop("where")
    local lay = ui.choose("ou_lay", legLays, l.lay, "grid")
    if lay then
        edit(function(q)
            if lay == "hand" then S.legsToHand(q) else q.legs.lay, q.legs.pts = lay, nil end
        end)
    end
    ui.endProps()
    if M.colUnit then M.colUnit(p) end
    ui.beginProps("ou_cols2")
    if l.lay ~= "hand" and l.lay ~= "corners" then
        local v = num("cgap", "spacing (m)", l.gap, 0.3, 100.0, 0.1, S.legOf.deck.gap)
        if v then edit(function(q) q.legs.gap = v end) end
    end
    if l.lay ~= "hand" then
        local v = num("cin", "from the edge (m)", l.inset, 0.0, 50.0, 0.05, S.legOf.deck.inset)
        if v then edit(function(q) q.legs.inset = v end) end
    end
    local b = check("beams", "beams between the columns", l.beams == true)
    if b ~= nil then edit(function(q) q.legs.beams = b or nil end) end
    if l.beams then
        ui.prop(lk("section of the beams"))
        local items, read = M.secItems("ou_b", {form = l.bform or "rect", size = l.beam, depth = l.bdepth or l.beam * S.legOf.beamH, sides = l.bsides}, 0.02, 2.0)
        local s           = read(ui.row(items))
        if s then
            edit(function(q)
                q.legs.beam, q.legs.bdepth = s.size, s.depth
                q.legs.bform               = (s.form ~= "rect" and s.form ~= "square") and s.form or nil
                q.legs.bsides              = (s.form == "poly") and (s.sides or S.secOf.sides) or nil
            end)
        end
    end
    ui.endProps()
end

function panels.steps(p)
    local ui = E.ui
    if M.stairUnit then M.stairUnit(p) end
    local S0 = S.stairsOf(p)
    ui.beginProps("ou_steps")
    ui.prop("shape")
    local lay = ui.choose("ou_slay", stairLays, p.layout or "straight", "straight")
    if lay then edit(function(q) q.layout, q.half = (lay ~= "straight") and lay or nil, (lay ~= "straight") or nil end) end
    ui.prop("style")
    local sty = ui.choose("ou_ssty", stairSty, p.style or "solid", "slope")
    if sty then edit(function(q) q.style = sty end) end
    if S0 then
        local v = num("sw", "width (m)", S0.W, 0.4, 20.0, 0.1, Mk.stairOpt.w)
        if v then edit(function(q) M.stairSize(q, v, nil) end) end
        v = num("sl", "length (m)", S0.L, 0.4, 100.0, 0.1)
        if v then edit(function(q) M.stairSize(q, nil, v) end) end
    end
    local v = num("sh", "height (m)", p.h, 0.1, 50.0, 0.05)
    if v then edit(function(q) q.h = v end) end
    v = num("sr", "step height (m)", p.rise or (S0 and S0.r) or S.stepRise, 0.1, 0.3, 0.01, S.stepRise)
    if v then edit(function(q) q.rise, q.n = v, nil end) end
    ui.endProps()
end

M.stairSize = function(q, w, L)
    local a, b, d = q.pts[1], q.pts[2], q.pts[4]
    local ux, uy  = b[1] - a[1], b[2] - a[2]
    local vx, vy  = d[1] - a[1], d[2] - a[2]
    local w0, L0  = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
    if w0 < 1e-6 or L0 < 1e-6 then return end
    local kw, kl = (w or w0) / w0, (L or L0) / L0
    local cx, cy = a[1] + ux / 2, a[2] + uy / 2
    local s0     = {cx - ux * kw / 2, cy - uy * kw / 2}
    q.pts        = {s0, {s0[1] + ux * kw, s0[2] + uy * kw}, {s0[1] + ux * kw + vx * kl, s0[2] + uy * kw + vy * kl}, {s0[1] + vx * kl, s0[2] + vy * kl}}
    q.fit        = nil
end

local function lookEnd()
    local l = M.look
    if not l then return end
    M.look = nil
    if st.obj then piece().tex, st.built, st.dirty = l.tex, nil, l.dirty end
end

function panels.texture(p)
    local ui   = E.ui
    local kind = kindOf(st.obj)
    local list = {}
    for _, f in ipairs(faces[kind] or faces.deck) do
        local ok = (f.key ~= "rail" or p.rail ~= nil or p.railing ~= nil) and (f.key ~= "legs" or p.legs ~= nil) and (f.key ~= "beams" or (p.legs and p.legs.beams))
                   and (f.key ~= "frame" or p.style == "wood" or p.style == "metal")
                   and not ((p.style == "wood" or p.style == "metal") and (f.key == "riser" or f.key == "side" or f.key == "bottom"))
        if ok then list[#list + 1] = f end
    end
    local face = st.face
    local seen = false
    for _, f in ipairs(list) do seen = seen or f.key == face end
    if not seen then face = list[1].key end
    st.face = face
    ui.beginProps("ou_tex")
    if kind == "deck" then
        local sts = {}
        for _, x in ipairs(T.stations()) do sts[#sts + 1] = {key = x.id, label = x.label} end
        ui.prop("style")
        local id = ui.choose("ou_station", sts, Mk.styleNow(p), Mk.deckOpt.style)
        if id then edit(function(q) Mk.restyle(q, id) end) end
    end
    if #list > 1 then
        ui.prop("surface")
        local f = ui.choose("ou_face", list, face, list[1].key)
        if f then st.face = f end
    end
    local sel  = (kind == "fence" and face == "rail") and M.cvSel or {}
    local one  = next(sel)
    local band = nil
    if kind == "shape" and face == "side" then
        local v = check("bands", "a texture for every band between two height nodes", M.bands)
        if v ~= nil then M.bands, M.prof.bands = v, {} end
        for i in pairs(M.prof.bands) do if i >= #p.rings then M.prof.bands[i] = nil end end
        band = M.bands and next(M.prof.bands) or nil
    end
    ui.prop(one and tr("texture of line %d", one) or band and tr("texture of band %d", band) or "texture")
    E.windowUi.objPick = true
    local key          = one and ("r" .. one) or band and ("b" .. band) or face
    E.windowUi.texField("ou_texf_" .. key, "wall", p.tex[key] or S.texFor(p, face), "as the piece", nil, nil, function(v)
        local function put(q)
            if one then
                for i in pairs(sel) do q.tex["r" .. i] = (v ~= "") and v or nil end
            elseif band then
                for i in pairs(M.prof.bands) do q.tex["b" .. i] = (v ~= "") and v or nil end
            else
                q.tex[face] = v
            end
        end
        if E.windowUi.trying() then
            M.look = M.look or {tex = deepcopy(piece().tex), dirty = st.dirty}
            put(piece())
            st.built = nil
        else
            lookEnd()
            edit(put)
        end
    end)
    E.windowUi.objPick = false
    ui.endProps()
end

-- =============================================================================
-- THE DRAWING
-- =============================================================================

local winName = "mageObjDraw"
local dragPx  = 4
local hitPx   = 7
local Vw      = {line = {zoom = 1.0, px = 0.0, py = 0.0}, col = {zoom = 1.0, px = 0.0, py = 0.0}, stair = {zoom = 1.0, px = 0.0, py = 0.0}, deck = {zoom = 1.0, px = 0.0, py = 0.0},
                 u = {zoom = 1.0, px = 0.0, py = 0.0}, v = {zoom = 1.0, px = 0.0, py = 0.0}}
local profOf   = {step = 0.01, gap = 0.01, hMost = 500.0, tagUp = 26, tagDown = 12, views = {"u", "v"}}
local deckGrid = 0.5
local rgb      = {bg = {0.07, 0.08, 0.11, 1}, grid = {1, 1, 1, 0.07}, text = {1, 1, 1, 0.5}, label = {0, 0, 0, 0.7}, hot = {1, 1, 1, 1}, line = {0.95, 0.55, 0.15, 1},
                  sel = {1, 0.85, 0.1, 1}, post = {0.55, 0.58, 0.65, 1}, ground = {0.3, 0.8, 0.3, 1}, col = {0.3, 0.65, 1, 1}, node = {0.3, 0.65, 1, 1},
                  corner = {1, 0.95, 0.2, 1}, arc = {1, 1, 1, 1}, top = {0.2, 0.85, 0.85, 0.8},
                  axis = {0.35, 0.65, 1.0, 0.45}, band = {0.42, 0.85, 0.36, 1}}
local u32 = {}

M.multi, M.all, M.follow, M.win = false, false, false, false
M.node, M.snap, M.deckSel       = nil, true, nil
M.bands, M.prof                 = false, {ax = "u", mirror = true, both = true, cam = false, sel = nil, bands = {}}

local function colU(k)
    if not u32[k] then
        local c = rgb[k]
        u32[k]  = imgui.GetColorU322(imgui.ImVec4(c[1], c[2], c[3], c[4]))
    end
    return u32[k]
end

local function flagItem(id, icon, label, on)
    return E.ui.iconItem(id, icon, lk(label), on and E.ui.white or E.ui.grey, E.ui.icon, on and E.ui.pick or nil, tr("%s: %s - click for %s", lk(label), lk(on and "on" or "off"), lk(on and "off" or "on")))
end

local function settingsItems(extra)
    local ui    = E.ui
    local items = {ui.act("ou_win", E.iconOf.ownWindow, "the drawing in a window of its own"), ui.sepItem(), flagItem("ou_all", E.iconOf.sameFloors, "apply to all", M.all),
                   flagItem("ou_multi", E.iconOf.multi, "multiple choice", M.multi), flagItem("ou_follow", E.iconOf.focus, "the camera goes to what is chosen", M.follow)}
    for _, it in ipairs(extra or {}) do items[#items + 1] = it end
    return items
end

local function settingsHit(hit)
    if hit == "ou_win" then
        M.win = not M.win
        if M.win then editor.showWindow(winName) end
    elseif hit == "ou_all" then
        M.all = not M.all
    elseif hit == "ou_multi" then
        M.multi = not M.multi
    elseif hit == "ou_follow" then
        M.follow = not M.follow
    else
        return false
    end
    return true
end

local function viewItems(V)
    local ui = E.ui
    return {ui.act("ou_zin", E.iconOf.zoomIn, "zoom in (ctrl + wheel)"), ui.act("ou_zout", E.iconOf.zoomOut, "zoom out (ctrl + wheel)"), ui.act("ou_zall", E.iconOf.zoomAll, "show it all")}
end

local function viewHit(V, hit)
    if hit == "ou_zin" then E.canvas.zoomBy(V, 1.25)
    elseif hit == "ou_zout" then E.canvas.zoomBy(V, 1 / 1.25)
    elseif hit == "ou_zall" then E.canvas.showAll(V) end
end

local function canvasOf(id, V, fit, big)
    local h = big or 220
    local g = E.canvas.box(id, h, V, {fit = fit, key = st.obj.id .. id, least = 160, plainWheel = big ~= nil, rtl = E.rtl, cl = {bg = colU("bg"), grid = colU("grid"), text = colU("text"), label = colU("label"), hot = colU("hot")}})
    E.canvas.pan(g, V, press ~= nil)
    E.canvas.grid(g, function(sq) return tr("%s m a square", tostring(sq)) end)
    return g
end

local function ptr(g)
    if not g.hovered and not press then return nil end
    local m    = imgui.GetMousePos()
    local a, b = g.Q(m.x, m.y)
    return {a = a, b = b, x = m.x, y = m.y, pressed = g.hovered and imgui.IsMouseClicked(0), down = imgui.IsMouseDown(0), released = imgui.IsMouseReleased(0),
            double = g.hovered and imgui.IsMouseDoubleClicked(0), right = g.hovered and imgui.IsMouseClicked(1), del = g.hovered and imgui.IsKeyPressed(imgui.GetKeyIndex(imgui.Key_Delete))}
end

local function segDist(px, py, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local l2     = dx * dx + dy * dy
    local t      = (l2 > 1e-9) and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / l2)) or 0
    local qx, qy = ax + dx * t, ay + dy * t
    return math.sqrt((px - qx) ^ 2 + (py - qy) ^ 2), t
end

local function choose(set, i)
    if M.multi then
        set[i] = (not set[i]) or nil
    else
        for k in pairs(set) do set[k] = nil end
        set[i] = true
    end
end

local function chosenList(set, n)
    local out = {}
    for i = 1, n do if set[i] then out[#out + 1] = i end end
    return out
end

local function lineHit(g, r, len, a)
    if a.x == nil then return nil end
    for i, l in ipairs(r.lines or {}) do
        if M.cvSel[i] then
            for k, q in ipairs(l.pts) do
                local x, y = g.P(q[1] * len, q[2])
                if math.abs(x - a.x) <= hitPx and math.abs(y - a.y) <= hitPx then return {t = "node", i = i, k = k} end
            end
        end
    end
    local best, bd = nil, hitPx
    for i, l in ipairs(r.lines or {}) do
        local c = S.lineCurve(l, len)
        for k = 2, #c do
            local ax, ay = g.P(c[k - 1].x, c[k - 1].y)
            local bx, by = g.P(c[k].x, c[k].y)
            local d      = segDist(a.x, a.y, ax, ay, bx, by)
            if d < bd then best, bd = {t = "line", i = i}, d end
        end
    end
    return best
end

local function nodeAt(l, len, s, z)
    local best, bk = math.huge, #l.pts
    for k = 2, #l.pts do
        local a, b = l.pts[k - 1], l.pts[k]
        local d    = segDist(s * len, z, a[1] * len, a[2], b[1] * len, b[2])
        if d < best then best, bk = d, k end
    end
    return bk
end

local function clampS(s) return math.max(0.0, math.min(1.0, s)) end
local function clampZ(z) return math.max(-1.0, math.min(10.0, z)) end

local function lineEvents(g, p, len)
    local a = ptr(g)
    if not a then return end
    local r = p.railing
    local h = lineHit(g, r, len, a)
    if h and h.t == "line" and not press then
        local c = S.lineCurve(r.lines[h.i], len)
        for k = 2, #c do
            local ax, ay = g.P(c[k - 1].x, c[k - 1].y)
            local bx, by = g.P(c[k].x, c[k].y)
            g.line(ax, ay, bx, by, colU("hot"), 3)
        end
        imgui.SetTooltip(E.rtl(lk(M.cvSel[h.i] and "click: a new node here. right click on a node: remove it" or "click: choose this line")))
    elseif h and h.t == "node" and not press then
        imgui.SetTooltip(E.rtl(lk("drag: move the node. double click: sharp or round. right click: remove it")))
    elseif not h and not press and g.hovered then
        imgui.SetTooltip(E.rtl(lk("click: a new line from post to post at this height. drag: a new line from here to there")))
    end
    if a.del and next(M.cvSel) then
        return edit(dropLines), M.clear()
    end
    if a.right and h and h.t == "node" then
        return edit(function(q)
            local l = q.railing.lines[h.i]
            if #l.pts > 2 then
                table.remove(l.pts, h.k)
                l.sharp = nil
            else
                table.remove(q.railing.lines, h.i)
                M.cvSel = {}
            end
        end), nil
    end
    if a.double and a.pressed and h and h.t == "node" then
        press = nil
        return edit(function(q) M.toggleSharp(q.railing.lines[h.i], h.k) end)
    end
    if a.pressed then press = {hit = h, x = a.x, y = a.y, a = a.a, b = a.b, before = deepcopy(st.obj)} end
    if not press then return end
    local moved = math.abs(a.x - press.x) > dragPx or math.abs(a.y - press.y) > dragPx
    if a.down and moved and press.hit and press.hit.t == "node" then
        local q = st.obj.pieces[1].railing.lines[press.hit.i].pts[press.hit.k]
        q[1], q[2] = clampS(a.a / len), clampZ(a.b)
        Se.changed()
        press.dragged = true
        return
    end
    if not a.released then return end
    local pr = press
    press    = nil
    if pr.dragged then return Se.step(pr.before, "MageObjectNode") end
    if pr.hit and pr.hit.t == "node" then
        M.node = {i = pr.hit.i, k = pr.hit.k}
        if not M.cvSel[pr.hit.i] then choose(M.cvSel, pr.hit.i) end
    elseif pr.hit and M.cvSel[pr.hit.i] and not M.multi then
        local i = pr.hit.i
        edit(function(q)
            local l = q.railing.lines[i]
            local k = nodeAt(l, len, a.a / len, a.b)
            table.insert(l.pts, k, {clampS(a.a / len), clampZ(a.b)})
            l.sharp = nil
        end)
    elseif pr.hit then
        choose(M.cvSel, pr.hit.i)
        M.node = nil
    elseif #(r.lines or {}) < S.railOf.linesMost then
        local s0, z0, s1, z1 = 0.0, clampZ(pr.b), 1.0, clampZ(pr.b)
        if moved then s0, z0, s1, z1 = clampS(pr.a / len), clampZ(pr.b), clampS(a.a / len), clampZ(a.b) end
        edit(function(q)
            q.railing.lines = q.railing.lines or {}
            local l0        = q.railing.lines[1]
            q.railing.lines[#q.railing.lines + 1] = {pts = {{s0, z0}, {s1, z1}}, r = l0 and l0.r or S.railOf.lineR, sec = l0 and deepcopy(l0.sec) or nil}
        end, "MageObjectLine")
        M.cvSel, M.node = {[#st.obj.pieces[1].railing.lines] = true}, nil
    end
end

M.toggleSharp = function(l, k)
    local sharp, keep = false, {}
    for _, i in ipairs(l.sharp or {}) do
        if i == k then sharp = true else keep[#keep + 1] = i end
    end
    if not sharp then keep[#keep + 1] = k end
    l.sharp = (#keep > 0) and keep or nil
end

M.clear = function()
    M.cvSel, M.node = {}, nil
end

local function isSharp(l, k)
    for _, i in ipairs(l.sharp or {}) do if i == k then return true end end
    return false
end

local function targets(n)
    if M.all or not next(M.cvSel) then
        local out = {}
        for i = 1, n do out[i] = i end
        return out
    end
    return chosenList(M.cvSel, n)
end

M.lineUnit = function(p, big)
    local ui  = E.ui
    local r   = p.railing
    local len = r.gap
    local n   = #(r.lines or {})
    for i in pairs(M.cvSel) do if i > n then M.cvSel[i] = nil end end
    if M.node and not (M.cvSel[M.node.i] and r.lines[M.node.i] and r.lines[M.node.i].pts[M.node.k]) then M.node = nil end
    if M.win and not big then
        E.text("the drawing is in a window of its own", ui.grey)
        if ui.button(lk("back here"), "ou_back") then M.win = false end
        return
    end
    ui.beginProps("ou_lines", 0.16)
    ui.prop(lk("settings"))
    local nd    = M.node and r.lines[M.node.i]
    local sharp = nd and isSharp(nd, M.node.k)
    local extra = {ui.sepItem(), E.ui.iconItem("ou_round", E.iconOf.front.arc, lk("round node"), nd and (sharp and ui.grey or ui.white) or ui.dim, ui.icon, (nd and not sharp) and ui.pick or nil,
                                                lk(nd and "the chosen node: round or sharp" or "choose a node first: click it on a chosen line"))}
    local hit = ui.row(settingsItems(extra))
    if hit == "ou_round" and nd then edit(function(q) M.toggleSharp(q.railing.lines[M.node.i], M.node.k) end) end
    settingsHit(hit)
    local list  = targets(n)
    local label = (M.all or not next(M.cvSel)) and lk("all lines") or (#list == 1) and tr("line %d", list[1]) or tr("%d lines", #list)
    if n > 0 then
        local l0 = r.lines[list[1]]
        ui.prop(label)
        local items, read = M.secItems("ou_l", M.secOf(l0.sec, l0.r * 2), 0.004, 2.0)
        items[#items + 1] = ui.sepItem()
        items[#items + 1] = ui.act("ou_ldel", E.iconOf.remove, "delete the chosen lines")
        local h2 = ui.row(items)
        local s  = read(h2)
        if s then
            edit(function(q)
                for _, i in ipairs(list) do
                    local l = q.railing.lines[i]
                    l.r     = s.size / 2
                    l.sec   = (s.form ~= "round") and plainSec(s) or nil
                end
            end)
        elseif h2 == "ou_ldel" and next(M.cvSel) then
            edit(dropLines)
            M.clear()
        end
    end
    ui.prop(lk("view"))
    local V = Vw.line
    viewHit(V, ui.row(viewItems(V)))
    ui.endProps()
    local g      = canvasOf("ou_cvline", V, {-0.15 * len, 1.15 * len, -0.25, r.h + 0.35}, big)
    local x0, y0 = g.P(-0.15 * len, 0)
    local x1     = g.P(1.15 * len, 0)
    g.line(x0, y0, x1, y0, colU("ground"), 1)
    local pw = math.max(3, (r.post or 0.06) * g.k)
    for _, x in ipairs({0, len}) do
        local ax, ay = g.P(x, 0)
        local bx, by = g.P(x, r.h)
        g.line(ax, ay, bx, by, colU("post"), pw)
    end
    for i, l in ipairs(r.lines or {}) do
        local c   = S.lineCurve(l, len)
        local col = M.cvSel[i] and colU("sel") or colU("line")
        local th  = math.max(2, l.r * 2 * g.k)
        for k = 2, #c do
            local ax, ay = g.P(c[k - 1].x, c[k - 1].y)
            local bx, by = g.P(c[k].x, c[k].y)
            g.line(ax, ay, bx, by, col, th)
        end
        if M.cvSel[i] then
            for k, q in ipairs(l.pts) do
                local x, y = g.P(q[1] * len, q[2])
                local on   = M.node and M.node.i == i and M.node.k == k
                if isSharp(l, k) then g.square(x, y, on and colU("hot") or colU("sel"), on and 6 or 4) else g.ring(x, y, on and colU("hot") or colU("node"), on and 7 or 5) end
            end
        end
    end
    lineEvents(g, p, len)
    M.lineRect = g
end

local function colSpots(p)
    local spots = S.legSpots(p)
    local out   = {}
    for i, s in ipairs(spots) do
        local own = S.legOwn(p.legs, i)
        out[i]    = {s[1], s[2], (own.size or p.legs.size) / 2}
    end
    return out
end

local function colWorld(p, s)
    local O, u, v = S.frameOf(p)
    return Se.W(O + u * s[1] + v * s[2])
end

local function follow(p, i)
    if not (M.follow and i) then return end
    local s = colSpots(p)[i]
    if not s then return end
    local w   = colWorld(p, s)
    local pos = w + vec3(0, -6, 4)
    local rot = quatFromDir(w - pos)
    core_camera.setPosRot(0, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w)
end

local function colEvents(g, p)
    local a = ptr(g)
    if not a then return end
    local spots = colSpots(p)
    local h     = nil
    for i, s in ipairs(spots) do
        local x, y = g.P(s[1], s[2])
        if math.abs(x - a.x) <= hitPx + s[3] * g.k and math.abs(y - a.y) <= hitPx + s[3] * g.k then h = i end
    end
    if h and not press then
        local x, y = g.P(spots[h][1], spots[h][2])
        g.ring(x, y, colU("hot"), math.max(6, spots[h][3] * g.k) + 2)
        imgui.SetTooltip(E.rtl(lk("click: choose this column. drag: move it. right click: remove it")))
    elseif g.hovered and not press then
        imgui.SetTooltip(E.rtl(lk("click: a new column here")))
    end
    if a.right and h then
        M.cvSel = {}
        return edit(function(q)
            S.legsToHand(q)
            table.remove(q.legs.pts, h)
        end, "MageObjectColumn")
    end
    if a.del and next(M.cvSel) then
        local list = chosenList(M.cvSel, #spots)
        M.cvSel    = {}
        return edit(function(q)
            S.legsToHand(q)
            for k = #list, 1, -1 do table.remove(q.legs.pts, list[k]) end
        end, "MageObjectColumn")
    end
    if a.pressed then press = {hit = h, x = a.x, y = a.y, before = deepcopy(st.obj)} end
    if not press then return end
    local moved = math.abs(a.x - press.x) > dragPx or math.abs(a.y - press.y) > dragPx
    if a.down and moved and press.hit then
        local q = st.obj.pieces[1]
        S.legsToHand(q)
        local f = S.legFrac(q, a.a, a.b)
        local e = q.legs.pts[press.hit]
        e[1], e[2] = f[1], f[2]
        Se.changed()
        press.dragged = true
        return
    end
    if not a.released then return end
    local pr = press
    press    = nil
    if pr.dragged then return Se.step(pr.before, "MageObjectColumn") end
    if pr.hit then
        choose(M.cvSel, pr.hit)
        return follow(p, pr.hit)
    end
    if #spots >= S.legOf.most then return say("no more columns: that is the most") end
    edit(function(q)
        S.legsToHand(q)
        local f = S.legFrac(q, a.a, a.b)
        q.legs.pts[#q.legs.pts + 1] = {f[1], f[2]}
    end, "MageObjectColumn")
    M.cvSel = {[#spots + 1] = true}
end

M.colUnit = function(p, big)
    local ui = E.ui
    if M.win and not big then
        E.text("the drawing is in a window of its own", ui.grey)
        if ui.button(lk("back here"), "ou_back") then M.win = false end
        return
    end
    local spots = colSpots(p)
    for i in pairs(M.cvSel) do if i > #spots then M.cvSel[i] = nil end end
    ui.beginProps("ou_cols", 0.16)
    ui.prop(lk("settings"))
    settingsHit(ui.row(settingsItems()))
    local list  = chosenList(M.cvSel, #spots)
    local every = M.all or #list == 0
    ui.prop((every and lk("all the columns")) or (#list == 1 and tr("column %d", list[1])) or tr("%d columns", #list))
    local own         = (not every) and S.legOwn(p.legs, list[1]) or p.legs
    local items, read = M.secItems("ou_c", M.secOf(own, own.size or p.legs.size), 0.02, 5.0)
    local s           = read(ui.row(items))
    if s then
        edit(function(q)
            if every then
                q.legs.form, q.legs.size, q.legs.depth, q.legs.sides = (s.form == "rect" and math.abs((s.depth or s.size) - s.size) < 1e-6) and "square" or s.form, s.size, s.depth, s.sides
                if q.legs.lay == "hand" then for _, e in ipairs(q.legs.pts) do e[3] = nil end end
            else
                S.setLegOwn(q, list, s)
            end
        end)
    end
    ui.prop(lk("view"))
    local V = Vw.col
    viewHit(V, ui.row(viewItems(V)))
    ui.endProps()
    local ring           = S.outlineOf(p)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(ring) do lx, ly, hx, hy = math.min(lx, q[1]), math.min(ly, q[2]), math.max(hx, q[1]), math.max(hy, q[2]) end
    local g = canvasOf("ou_cvcol", V, {lx - 1, hx + 1, ly - 1, hy + 1}, big)
    for i = 1, #ring do
        local a, b   = ring[i], ring[i % #ring + 1]
        local ax, ay = g.P(a[1], a[2])
        local bx, by = g.P(b[1], b[2])
        g.line(ax, ay, bx, by, colU("line"), 2)
    end
    for i, s in ipairs(spots) do
        local x, y = g.P(s[1], s[2])
        local rr   = math.max(5, s[3] * g.k)
        if M.cvSel[i] then g.dot(x, y, colU("sel"), rr + 1, 16) else g.ring(x, y, colU("col"), rr) end
    end
    colEvents(g, p)
    M.colRect = g
end

M.stairUnit = function(p, big)
    local ui = E.ui
    local S0 = S.stairsOf(p)
    if not S0 then return end
    ui.beginProps("ou_stairs", 0.16)
    ui.prop(lk("view"))
    local V = Vw.stair
    viewHit(V, ui.row(viewItems(V)))
    ui.endProps()
    local run    = S0.k * S0.t
    local g      = canvasOf("ou_cvstair", V, {-0.5, run + 0.5, -0.4, p.h + 0.4}, big)
    local x0, y0 = g.P(-0.5, 0)
    local x1     = g.P(0.5, 0)
    g.line(x0, y0, x1, y0, colU("ground"), 1)
    local x, z = 0.0, 0.0
    for _ = 1, S0.k do
        local ax, ay = g.P(x, z)
        local bx, by = g.P(x, z + S0.r)
        local cx, cy = g.P(x + S0.t, z + S0.r)
        g.line(ax, ay, bx, by, colU("line"), 2)
        g.line(bx, by, cx, cy, colU("line"), 2)
        x, z = x + S0.t, z + S0.r
    end
    local ax, ay = g.P(0, 0)
    g.dot(ax, ay, colU("col"), 5)
    local bx, by = g.P(x, z)
    g.dot(bx, by, colU("sel"), 6)
    g.label(bx + 8, by - 18, tr("%.2f m up, %d steps", p.h, S0.k))
end

local function deckSnap(g, p, i, x, y)
    if not M.snap or editor.keyModifiers.shift then return x, y end
    local tol = hitPx / g.k
    for k, q in ipairs(p.pts) do
        if k ~= i then
            if math.abs(q[1] - x) < tol then x = q[1] end
            if math.abs(q[2] - y) < tol then y = q[2] end
        end
    end
    local sq = deckGrid
    if math.abs(x - C.roundTo(x / sq, 1) * sq) < tol * 0.5 then x = C.roundTo(x / sq, 1) * sq end
    if math.abs(y - C.roundTo(y / sq, 1) * sq) < tol * 0.5 then y = C.roundTo(y / sq, 1) * sq end
    return x, y
end

local function deckHot(g, p, a)
    for i, q in ipairs(p.pts) do
        local x, y = g.P(q[1], q[2])
        if math.abs(x - a.x) <= hitPx and math.abs(y - a.y) <= hitPx then return {kind = "corner", i = i} end
    end
    for i = 1, #p.pts do
        local m    = D.arcMid(p, i)
        local x, y = g.P(m[1], m[2])
        if math.abs(x - a.x) <= hitPx and math.abs(y - a.y) <= hitPx then return {kind = "arc", i = i} end
    end
    local best, bi = hitPx, nil
    local path     = S.outlineOf(p)
    for i = 1, #p.pts do
        local A, B   = p.pts[i], p.pts[i % #p.pts + 1]
        local ax, ay = g.P(A[1], A[2])
        local bx, by = g.P(B[1], B[2])
        local d      = segDist(a.x, a.y, ax, ay, bx, by)
        if d < best then best, bi = d, i end
    end
    if not bi and #path > 0 then return nil end
    return bi and {kind = "side", i = bi} or nil
end

local deckTips = {corner = "click: choose this corner. drag: move it. right click: remove it",
                  arc = "drag: bend this side into an arc. double click: straight again",
                  side = "click: choose this side. double click: a new corner here"}

local function deckEvents(g, p, V)
    local a = ptr(g)
    if not a then return end
    local h = deckHot(g, p, a)
    if h and not press then imgui.SetTooltip(E.rtl(lk(deckTips[h.kind]))) end
    if a.right and h and h.kind == "corner" then
        M.deckSel = nil
        if #p.pts <= 3 then return say("a deck needs three corners at least") end
        return edit(function(q) D.dropCorner(q, h.i) end, "MageDeckShape")
    end
    if a.del and M.deckSel and M.deckSel.kind == "corner" then
        local i   = M.deckSel.i
        M.deckSel = nil
        if #p.pts <= 3 then return say("a deck needs three corners at least") end
        return edit(function(q) D.dropCorner(q, i) end, "MageDeckShape")
    end
    if a.double and h then
        if h.kind == "arc" then return edit(function(q) D.setSag(q, h.i, 0.0) end, "MageDeckShape") end
        if h.kind == "side" then
            if #p.pts >= 256 then return say("a deck has 256 corners at most") end
            local x, y = deckSnap(g, p, nil, a.a, a.b)
            edit(function(q) D.addCorner(q, h.i, x, y) end, "MageDeckShape")
            M.deckSel = {kind = "corner", i = h.i + 1}
            return
        end
    end
    if a.pressed then press = {hit = h, x = a.x, y = a.y, before = deepcopy(st.obj), base = deepcopy(p)} end
    if not press then return end
    local moved = math.abs(a.x - press.x) > dragPx or math.abs(a.y - press.y) > dragPx
    if a.down and moved and press.hit and press.hit.kind ~= "side" then
        local q  = deepcopy(press.base)
        local hh = press.hit
        if hh.kind == "corner" then
            local x, y = deckSnap(g, q, hh.i, a.a, a.b)
            D.moveCorner(q, hh.i, x, y)
        else
            local A, B, _, nx, ny = D.edgeOf(q, hh.i)
            local s               = (a.a - (A[1] + B[1]) / 2) * nx + (a.b - (A[2] + B[2]) / 2) * ny
            if M.snap and not editor.keyModifiers.shift then s = C.roundTo(s / 0.05, 1) * 0.05 end
            D.setSag(q, hh.i, s)
        end
        st.obj.pieces[1] = q
        Se.changed()
        press.dragged = true
        return
    end
    if not a.released then return end
    local pr  = press
    press     = nil
    M.deckSel = pr.hit and {kind = (pr.hit.kind == "arc") and "side" or pr.hit.kind, i = pr.hit.i} or nil
    if pr.dragged then Se.step(pr.before, "MageDeckShape") end
end

M.deckUnit = function(p, big)
    local ui = E.ui
    if M.win and not big then
        E.text("the drawing is in a window of its own", ui.grey)
        if ui.button(lk("back here"), "ou_back") then M.win = false end
        return
    end
    local n = #p.pts
    if M.deckSel and M.deckSel.i > n then M.deckSel = nil end
    ui.beginProps("ou_deck", 0.16)
    ui.prop(lk("settings"))
    local hit = ui.row({ui.act("ou_win", E.iconOf.ownWindow, "the drawing in a window of its own"), ui.sepItem(), flagItem("ou_snap", E.iconOf.snapEdge, "snap: to the other corners and to the squares (Shift: free)", M.snap)})
    if hit == "ou_snap" then M.snap = not M.snap else settingsHit(hit) end
    local s = M.deckSel
    if s and s.kind == "corner" then
        ui.prop(tr("corner %d", s.i))
        local can   = D.canRound(p, s.i)
        local out   = {}
        local items = {ui.joinItems(ui.iconItem("ou_dri", "rounded_corner", lk("round (m)"), ui.grey, ui.icon, nil, lk("round (m)")), ui.numItem("ou_dr", D.roundOf(p, s.i), 0.0, 100.0, out, 0.05)),
                       ui.act("ou_ddel", E.iconOf.remove, "remove this corner (Delete)")}
        local r = ui.row(items)
        if r == "ou_ddel" then
            M.deckSel = nil
            if n <= 3 then say("a deck needs three corners at least") else edit(function(q) D.dropCorner(q, s.i) end, "MageDeckShape") end
        elseif out[1] then
            if can then edit(function(q) D.setRound(q, s.i, out[1]) end, "MageDeckShape") else say("a corner next to an arc can not be round: straighten the arc first") end
        end
        if not can then E.text("a corner next to an arc can not be round", ui.grey) end
    elseif s and s.kind == "side" then
        ui.prop(tr("side %d", s.i))
        local out   = {}
        local items = {ui.joinItems(ui.iconItem("ou_dai", "looks", lk("arc (m)"), ui.grey, ui.icon, nil, lk("arc (m): how far the middle of the side goes out, minus goes in")), ui.numItem("ou_da", D.sagOf(p, s.i), -50.0, 50.0, out, 0.05)),
                       ui.act("ou_dstr", "straighten", "straight again")}
        local r = ui.row(items)
        if r == "ou_dstr" then
            edit(function(q) D.setSag(q, s.i, 0.0) end, "MageDeckShape")
        elseif out[1] then
            edit(function(q) D.setSag(q, s.i, out[1]) end, "MageDeckShape")
        end
    end
    ui.prop(lk("view"))
    local V = Vw.deck
    viewHit(V, ui.row(viewItems(V)))
    ui.endProps()
    local ring           = S.outlineOf(p)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, q in ipairs(ring) do lx, ly, hx, hy = math.min(lx, q[1]), math.min(ly, q[2]), math.max(hx, q[1]), math.max(hy, q[2]) end
    local fit = {lx - 1, hx + 1, ly - 1, hy + 1}
    local g   = canvasOf("ou_cvdeck", V, fit, big)
    local t   = D.top(p)
    if math.abs(t.su - 1) > 1e-6 or math.abs(t.sv - 1) > 1e-6 or t.ox or t.oy then
        local cx, cy = D.centre(p)
        for i = 1, #ring do
            local a, b   = ring[i], ring[i % #ring + 1]
            local ax, ay = g.P(cx + (t.ox or 0) + (a[1] - cx) * t.su, cy + (t.oy or 0) + (a[2] - cy) * t.sv)
            local bx, by = g.P(cx + (t.ox or 0) + (b[1] - cx) * t.su, cy + (t.oy or 0) + (b[2] - cy) * t.sv)
            g.line(ax, ay, bx, by, colU("top"), 1)
        end
    end
    for i = 1, #ring do
        local a, b   = ring[i], ring[i % #ring + 1]
        local ax, ay = g.P(a[1], a[2])
        local bx, by = g.P(b[1], b[2])
        g.line(ax, ay, bx, by, colU("line"), 2)
    end
    if M.deckSel and M.deckSel.kind == "side" then
        local A, B   = p.pts[M.deckSel.i], p.pts[M.deckSel.i % n + 1]
        local ax, ay = g.P(A[1], A[2])
        local bx, by = g.P(B[1], B[2])
        g.line(ax, ay, bx, by, colU("sel"), 3)
    end
    for i, q in ipairs(p.pts) do
        local x, y = g.P(q[1], q[2])
        if M.deckSel and M.deckSel.kind == "corner" and M.deckSel.i == i then g.dot(x, y, colU("sel"), 6, 16) else g.dot(x, y, colU("corner"), 5, 16) end
        local m      = D.arcMid(p, i)
        local mx, my = g.P(m[1], m[2])
        g.dot(mx, my, colU("arc"), 4, 12)
    end
    deckEvents(g, p, V)
    M.deckRect = g
end

-- =============================================================================
-- SHAPE
-- =============================================================================

function panels.base(p)
    local ui = E.ui
    local b0 = p.base
    local b  = nil
    ui.beginProps("ou_base")
    ui.prop("base")
    local f = ui.choose("ou_bf", secForms, b0.form, "round")
    if f then b = {form = f, size = b0.size, depth = b0.depth, sides = b0.sides} end
    local two = b0.form == "ellipse" or b0.form == "rect"
    local v   = num("bw", two and "length (m)" or "width (m)", b0.size, S.baseOf.least, S.baseOf.most, 0.1)
    if v then b = {form = b0.form, size = v, depth = two and b0.depth or v, sides = b0.sides} end
    if two then
        v = num("bd", "width (m)", b0.depth, S.baseOf.least, S.baseOf.most, 0.1)
        if v then b = {form = b0.form, size = b0.size, depth = v, sides = b0.sides} end
    elseif b0.form == "poly" then
        v = num("bs", "number of sides", b0.sides, 3, S.secOf.sidesMost, 1)
        if v then b = {form = b0.form, size = b0.size, depth = b0.depth, sides = math.floor(v + 0.5)} end
    end
    if b then
        if b.form == "ellipse" or b.form == "rect" then Mk.shapeOpt.ratio = b.depth / b.size end
        edit(function(q) S.setBase(q, b) end, "MageShapeBase")
    end
    v = num("bh", "height (m)", S.height(p), Mk.shapeOpt.hLeast, profOf.hMost, 0.1)
    if v then edit(function(q) S.setHeight(q, v) end, "MageShapeBase") end
    ui.endProps()
end

local function profHalf(p, ax)
    return ((ax == "v" and p.base.form == "rect") and p.base.depth or p.base.size) / 2.0
end

local function profS(r, ax) return (ax == "u") and r.su or r.sv end
local function profO(r, ax) return ((ax == "u") and r.ox or r.oy) or 0.0 end

local function profSet(r, ax, s, o)
    if ax == "u" then r.su, r.ox = s, (math.abs(o) > 1e-6) and o or nil else r.sv, r.oy = s, (math.abs(o) > 1e-6) and o or nil end
end

M.profMove = function(p, i, side, ax, a, b, r0, mirror, both)
    local rs, r = p.rings, p.rings[i]
    local half  = profHalf(p, ax)
    if i > 1 then
        local pr, nx = rs[i - 1], rs[i + 1]
        b            = math.floor(b / profOf.step + 0.5) * profOf.step
        r.h          = math.max(pr.h + profOf.gap, nx and math.min(nx.h - profOf.gap, b) or b)
    end
    local s0, o0 = profS(r0, ax), profO(r0, ax)
    local s, o
    if mirror then
        s, o = math.max(0.0, side * (a - o0)) / half, o0
    else
        local e0 = o0 - side * half * s0
        local wd = math.max(0.0, side * (a - e0))
        s, o     = wd / (2.0 * half), e0 + side * wd / 2.0
    end
    profSet(r, ax, s, o)
    if both then
        local ot    = (ax == "u") and "v" or "u"
        local ratio = (s0 > 1e-6) and profS(r0, ot) / s0 or ((p.base.form == "ellipse") and ((ax == "u") and p.base.depth / p.base.size or p.base.size / p.base.depth) or 1.0)
        profSet(r, ot, s * ratio, profO(r, ot))
    end
end

M.profRound = function(r)
    if r.round then r.round, r.soft = nil, false else r.round, r.soft = true, nil end
end

M.profAdd = function(p, h)
    local k = S.addRing(p, math.floor(h / profOf.step + 0.5) * profOf.step)
    if k then p.rings[k].round, p.rings[k].soft = true, nil end
    return k
end

local function profHit(g, p, ax, a)
    local half = profHalf(p, ax)
    for i, r in ipairs(p.rings) do
        for _, sd in ipairs({1, -1}) do
            local x, y = g.P(profO(r, ax) + sd * half * profS(r, ax), r.h)
            if math.abs(x - a.x) <= hitPx and math.abs(y - a.y) <= hitPx then return {t = "node", i = i, side = sd} end
        end
    end
    local best, bd = nil, hitPx
    local rs       = S.ringsSoft(p)
    for k = 2, #rs do
        local q, r = rs[k - 1], rs[k]
        for _, sd in ipairs({1, -1}) do
            local ax1, ay1 = g.P(profO(q, ax) + sd * half * profS(q, ax), q.h)
            local bx1, by1 = g.P(profO(r, ax) + sd * half * profS(r, ax), r.h)
            local d, t     = segDist(a.x, a.y, ax1, ay1, bx1, by1)
            if d < bd then best, bd = {t = "side", i = q.b, side = sd, h = q.h + (r.h - q.h) * t}, d end
        end
    end
    return best
end

local function profEvents(g, p, ax, bands)
    local a = ptr(g)
    if not a then return end
    local P = M.prof
    local n = #p.rings
    local h = profHit(g, p, ax, a)
    if bands then
        if not g.hovered then return end
        local bi = nil
        for i = 1, n - 1 do
            if a.b >= p.rings[i].h and a.b <= p.rings[i + 1].h then bi = i end
        end
        imgui.SetTooltip(E.rtl(bi and tr("band %d - click: choose it, and its texture is picked above", bi) or lk("click a band between two height nodes to give it a texture of its own")))
        if a.pressed and bi then
            if P.bands[bi] and not M.multi then P.bands = {} else choose(P.bands, bi) end
        end
        return
    end
    if not press and g.hovered then
        imgui.SetTooltip(E.rtl(lk((h and h.t == "node") and "drag: width and height. double click: sharp or round. right click: remove it"
                                  or (h and "click: a new height node here") or "click a side of the shape to add a height node")))
    end
    if (a.right or a.del) and h and h.t == "node" then
        if h.i == 1 or h.i == n then return say("the bottom and the top of the shape stay") end
        P.sel = nil
        return edit(function(q) S.removeRing(q, h.i) end, "MageShapeNode")
    end
    if a.double and a.pressed and h and h.t == "node" then
        press = nil
        if h.i == 1 or h.i == n then return say("the bottom and the top of the shape are always sharp") end
        return edit(function(q) M.profRound(q.rings[h.i]) end, "MageShapeNode")
    end
    if a.pressed and h then
        local before = deepcopy(st.obj)
        local hit    = h
        if h.t == "side" then
            local k = M.profAdd(st.obj.pieces[1], h.h)
            if not k then return end
            Se.changed()
            hit = {t = "node", i = k, side = h.side, added = true}
        end
        P.sel = hit.i
        press = {hit = hit, x = a.x, y = a.y, before = before, r0 = deepcopy(st.obj.pieces[1].rings[hit.i]), dragged = hit.added}
    elseif a.pressed then
        P.sel = nil
    end
    if not press then return end
    local moved = math.abs(a.x - press.x) > dragPx or math.abs(a.y - press.y) > dragPx
    if a.down and moved then
        M.profMove(st.obj.pieces[1], press.hit.i, press.hit.side, ax, a.a, a.b, press.r0, P.mirror, P.both)
        Se.changed()
        press.dragged = true
        return
    end
    if not a.released then return end
    local pr = press
    press    = nil
    if pr.dragged then Se.step(pr.before, "MageShapeNode") end
end

M.profUnit = function(p, big)
    local ui    = E.ui
    local P     = M.prof
    local bands = st.hub == "texture" and st.face == "side" and M.bands
    if M.win and not big then
        E.text("the drawing is in a window of its own", ui.grey)
        if ui.button(lk("back here"), "ou_back") then M.win = false end
        return
    end
    local n = #p.rings
    if P.sel and P.sel > n then P.sel = nil end
    ui.beginProps("ou_prof", 0.16)
    ui.prop(lk("settings"))
    local items = {ui.act("ou_win", E.iconOf.ownWindow, "the drawing in a window of its own"), ui.sepItem(),
                   flagItem("ou_camsync", E.iconOf.focus, "the camera looks at the object from where the drawing looks at it", P.cam), ui.sepItem()}
    if bands then
        items[#items + 1] = flagItem("ou_multi", E.iconOf.multi, "multiple choice", M.multi)
    else
        items[#items + 1] = flagItem("ou_mirror", E.iconOf.mirror, "mirror: a change on one side is made on the side across it too", P.mirror)
        items[#items + 1] = flagItem("ou_both", "open_with", "the same change in both directions. off: side 1 and side 2 are changed apart", P.both)
    end
    if not P.both then
        items[#items + 1] = ui.sepItem()
        for k, e in ipairs(profOf.views) do items[#items + 1] = ui.btnItem(tr("side %d", k), "ou_pv_" .. e, (P.ax == e) and ui.on or ui.off, (P.ax == e) and ui.white or ui.grey) end
    end
    local hit = ui.row(items)
    if hit == "ou_mirror" then P.mirror = not P.mirror
    elseif hit == "ou_both" then P.both = not P.both
    elseif hit == "ou_camsync" then P.cam, P.camKey = not P.cam, nil
    elseif hit and hit:sub(1, 6) == "ou_pv_" then P.ax = hit:sub(7)
    elseif hit then settingsHit(hit) end
    local ax   = P.both and "u" or P.ax
    local half = profHalf(p, ax)
    if P.cam and P.camKey ~= st.obj.id .. ax then
        P.camKey = st.obj.id .. ax
        camera((ax == "u") and vec3(-p.v.x, -p.v.y, 0) or vec3(p.u.x, p.u.y, 0))
    end
    if P.sel and not bands then
        local i, r = P.sel, p.rings[P.sel]
        local mid  = i > 1 and i < n
        ui.prop(tr("height node %d", i))
        local oh, ow = {}, {}
        local row    = {ui.joinItems(ui.iconItem("ou_phi", "swap_vert", lk("height from the bottom (m)"), ui.grey, ui.icon, nil, lk("height from the bottom (m)")),
                                     ui.numItem("ou_ph", r.h - p.rings[1].h, 0.0, profOf.hMost, oh, 0.05)),
                        ui.joinItems(ui.iconItem("ou_pwi", "swap_horiz", lk("width (m)"), ui.grey, ui.icon, nil, lk("width (m)")), ui.numItem("ou_pw", 2.0 * half * profS(r, ax), 0.0, 2.0 * S.baseOf.most, ow, 0.05))}
        if mid then
            row[#row + 1] = flagItem("ou_pround", "rounded_corner", "round: the side curves through this node. off: a sharp corner", r.round == true)
            row[#row + 1] = ui.act("ou_pdel", E.iconOf.remove, "remove this height node (right click)")
        end
        local rh = ui.row(row)
        if rh == "ou_pround" then
            edit(function(q) M.profRound(q.rings[i]) end, "MageShapeNode")
        elseif rh == "ou_pdel" then
            P.sel = nil
            edit(function(q) S.removeRing(q, i) end, "MageShapeNode")
        elseif oh[1] and i > 1 then
            edit(function(q)
                local rs = q.rings
                local hh = rs[1].h + oh[1]
                rs[i].h  = math.max(rs[i - 1].h + profOf.gap, rs[i + 1] and math.min(rs[i + 1].h - profOf.gap, hh) or hh)
            end, "MageShapeNode")
        elseif ow[1] then
            edit(function(q) M.profMove(q, i, 1, ax, profO(q.rings[i], ax) + ow[1] / 2.0, q.rings[i].h, deepcopy(q.rings[i]), true, true) end, "MageShapeNode")
        end
    end
    ui.prop(lk("view"))
    local V = Vw[ax]
    viewHit(V, ui.row(viewItems(V)))
    ui.endProps()
    p                    = st.obj.pieces[1]
    n                    = #p.rings
    local a0, a1, lo, hi = 0.0, 0.0, math.huge, -math.huge
    for _, r in ipairs(p.rings) do
        lo, hi = math.min(lo, r.h), math.max(hi, r.h)
        a0, a1 = math.min(a0, profO(r, ax) - half * profS(r, ax)), math.max(a1, profO(r, ax) + half * profS(r, ax))
    end
    local ma, mb = math.max(0.5, (a1 - a0) * 0.15), math.max(0.5, (hi - lo) * 0.15)
    local g      = canvasOf("ou_cvprof" .. ax, V, {a0 - ma, a1 + ma, lo - mb, hi + mb}, big)
    local _, yb  = g.P(0, p.rings[1].h)
    g.line(g.x, yb, g.x + g.w, yb, colU("ground"), 2)
    local rs = S.ringsSoft(p)
    for k = 2, #rs do
        local q, r     = rs[k - 1], rs[k]
        local cx1, cy1 = g.P(profO(q, ax), q.h)
        local cx2, cy2 = g.P(profO(r, ax), r.h)
        g.line(cx1, cy1, cx2, cy2, colU("axis"), 1)
        local col, th = colU("line"), 2
        if bands and P.bands[q.b] then col, th = colU("sel"), 4 elseif bands and p.tex["b" .. q.b] then col, th = colU("band"), 3 end
        for _, sd in ipairs({1, -1}) do
            local x1, y1 = g.P(profO(q, ax) + sd * half * profS(q, ax), q.h)
            local x2, y2 = g.P(profO(r, ax) + sd * half * profS(r, ax), r.h)
            g.line(x1, y1, x2, y2, col, th)
        end
    end
    for i, r in ipairs(p.rings) do
        local x1, y1 = g.P(profO(r, ax) - half * profS(r, ax), r.h)
        local x2     = g.P(profO(r, ax) + half * profS(r, ax), r.h)
        if bands or i == P.sel then g.line(x1, y1, x2, y1, colU("grid"), 1) end
        if not bands then
            local col = (i == P.sel) and colU("sel") or colU("corner")
            for _, x in ipairs({x1, x2}) do
                if r.round and i > 1 and i < n then g.dot(x, y1, col, 5, 16) else g.square(x, y1, col, 4) end
            end
            if press and press.dragged and press.hit.i == i then
                g.label(x2 + 10, (y1 - profOf.tagUp >= g.y + 2) and y1 - profOf.tagUp or y1 + profOf.tagDown, tr("%.2f m wide, %.2f m from the bottom", 2.0 * half * profS(r, ax), r.h - p.rings[1].h))
            end
        end
    end
    profEvents(g, p, ax, bands)
    M.profRect = g
end

local function bigWindow()
    if not M.win then return end
    if not editor.isWindowVisible(winName) then
        M.win = false
        return
    end
    local p = piece()
    if editor.beginWindow(winName, E.rtl(lk("MaGE - the drawing of the object"))) then
        E.ui.pushTheme()
        local h = math.max(200, imgui.GetContentRegionAvail().y - 110)
        if not p then
            E.text("no object is open", E.ui.grey)
        elseif kindOf(st.obj) == "fence" then
            M.lineUnit(p, h)
        elseif kindOf(st.obj) == "deck" and st.hub == "size" then
            M.deckUnit(p, h)
        elseif kindOf(st.obj) == "deck" and p.legs then
            M.colUnit(p, h)
        elseif kindOf(st.obj) == "stairs" then
            M.stairUnit(p, h)
        elseif kindOf(st.obj) == "shape" then
            M.profUnit(p, h)
        end
        E.ui.popTheme()
    end
    editor.endWindow()
end

-- =============================================================================
-- THE TAB
-- =============================================================================

M.draw = function()
    fromWorld()
    head()
    if not st.obj then
        E.text(#S.mapList() > 0 and "click an object in the world, or choose one in the list. new ones: the objects of the create tool" or
               "no objects in this map yet: the create tool makes a fence, a gas station or stairs", E.ui.grey)
        return
    end
    local kind = kindOf(st.obj)
    local p    = piece()
    if not kind then
        st.hub = "texture"
        E.text("an object of an older kind: only its textures can be changed here", E.ui.grey)
        panels.texture(p)
        return facts()
    end
    hubRow(kind)
    local ok = false
    for _, h in ipairs(hubs[kind]) do ok = ok or h.key == st.hub end
    if not ok then st.hub = hubs[kind][1].key end
    panels[st.hub](p)
    if kind == "shape" then M.profUnit(p) end
    facts()
end

M.frame = function()
    if M.look and not E.windowUi.tex.trying then lookEnd() end
    Se.frame()
    if st.obj and E.tabUi.active == "forms" then bigWindow() end
    if st.placing and not E.chooseOn() then Se.dropGhost() end
end

M.init = function(env)
    E        = env
    E.canvas = require("editor/mage/modules/Canvas")
    Se.init(env)
    editor.registerWindow(winName, imgui.ImVec2(420, 520))
end

M.kindOf    = kindOf
M.panels    = panels
M.cvSel     = {}
M.state     = st
M.open      = Se.open
M.close     = Se.close
M.release   = Se.release
M.done      = Se.done
M.cancel    = Se.cancel
M.remove    = Se.remove
M.dropCopy  = Se.dropCopy
M.copiesOf  = Se.copiesOf
M.frameOf   = Se.frameOf
M.setCopy   = Se.setCopy
M.built     = Se.built
M.reset     = Se.reset
M.pick      = Se.pick
M.outline   = Se.outline
M.groundFit = Se.groundFit
M.gapAt     = Se.gapAt
M.addGap    = Se.addGap
M.objOf     = Se.objOf
M.owner = function(path) return S.ownerOf(path) ~= nil end
M.beforeSave = Se.beforeSave
M.afterSave  = Se.afterSave

return M
