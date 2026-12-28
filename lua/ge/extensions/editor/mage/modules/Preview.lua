-- =============================================================================
-- MaGE - live preview
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M      = {}
local logTag = 'mage'

local S        = require("editor/mage/config/Settings")
local hairpin  = S.hairpin
local meshRoad = S.meshRoad

local C  = require("editor/mage/core/Common")
local tr = C.tr

local G             = require("editor/mage/core/Geometry")
local buildRoadMesh = G.buildRoadMesh
local loadStyles    = G.loadStyles
local mrState       = G.mrState
local resolveStyle  = G.resolveStyle
local features      = G.features
local mr            = G.mr

local O       = require("editor/mage/modules/Overlap")
local Gate    = require("editor/mage/core/Gate")
local Window  = require("editor/mage/core/Window")
local Chain   = require("editor/mage/core/Chain")
local Modules = require("editor/mage/core/Modules")
local Drops   = require("editor/mage/core/Drops")
local Collada = require("editor/mage/core/Collada")
local Store   = require("editor/mage/modules/Store")

local D                = require("editor/mage/modules/Decals")
local buildIslandMesh  = D.buildIslandMesh
local extractIslands   = D.extractIslands
local flushHairpinTips = D.flushHairpinTips
local hairpinUnionRing = D.hairpinUnionRing
local markJoinedEnds   = D.markJoinedEnds
local mergeJunctions   = D.mergeJunctions
local signedArea2D     = D.signedArea2D

-- =============================================================================
-- STATE
-- =============================================================================

local meshPrefix = "MagePreview_"
local placeName  = "MagePlace_"

local previewMeshes = {}
local previewSrc    = {}
local builtMeshes   = {}
local hiddenRoads   = {}
local restOf        = {}
local rendered      = {}
local unbuilt       = {ids = {}, base = {}, render = nil, on = false, near = 400.0, whole = nil}
local skel          = {ids = {}, saved = nil}
local trying        = {}
local liveGate      = {}
local gateFields    = {"windows", "building", "wall", "walk"}
local renderNo      = 0
local tryBack       = nil
local tryAsked      = {}
local liveEnabled   = false
local lastStatus    = ""
local follow        = nil
local followKey     = nil
local followIds     = nil
local watch         = nil
local queue         = {}
local lastPaths     = nil
local lastNb        = {}
local srcIndex      = nil
local copyOf        = {}
local oldDropped    = nil
local groupsOf      = {}
local restMesh      = {}
local retired       = {}
local sweep         = nil
local saveHidden    = nil
local frameNo       = 0
local packCopies    = {}
local awayKept      = {}
local crossCache    = {world = -1, list = {}}
local autoOff       = {}
local autoCache     = {}
local parkCache     = {world = -1, seq = -1, scene = {}, set = {}, ids = {}}
local wallIdx       = nil
local wallAt        = nil
local wallMiss      = {}
local wallCopy      = {}
local wallKept      = {}
local bare          = {}
local kept          = setmetatable({}, {__mode = "v"})
local keptInfo      = setmetatable({}, {__mode = "k"})

local stackOf = nil

local matsFile   = "mage_models.materials.json"
local crossMat   = "crossing_white"
local crossReach = 1.5
local parkRule   = {pad = 4.0, cell = 16.0}
local fixTol     = 2.0
local fixKeys    = {cross = {"len", "ramp", "depth", "band", "side", "tex", "mid"}, park = {"len", "ramp", "depth", "tex", "mid"}}
local plainSrc   = {italy_plastic = "/art/shapes/garage_and_dealership/Clutter/main.materials.json"}
local shapeDir   = "/art/shapes/"

local liveMaxRoads = 12
local stepBudget   = 0.025
local live         = {delay = 0.15, poll = 0.1, budget = 0.008, slow = 2, most = 4, nextAt = -math.huge, held = false, built = {}, moved = {}, need = {}, kept = {}, walks = {}, gone = {}, autoMemo = {}, walkCap = 300}
local polledAt     = -math.huge
local pendingSince = {}
local pendingSig   = {}
local retireLag    = 2
local hurry        = false

-- =============================================================================
-- SCENE
-- =============================================================================

local function fieldPrefix()
    return (G.getStyleCfg() and G.getStyleCfg().fieldPrefix) or C.fieldPrefix
end

local function axisField(axis)
    local axes = G.getStyleCfg() and G.getStyleCfg().axes
    local a    = axes and axes[axis]
    if a and a.field then return C.fieldName(a.field) end
    return C.fieldName(fieldPrefix() .. axis)
end

local function dynValue(obj, fieldName)
    local over = trying[obj:getID()]
    if over and over[fieldName] ~= nil then
        if over[fieldName] == "" then return nil end
        return over[fieldName]
    end
    for _, f in ipairs({fieldName, C.legacyField(fieldName)}) do
        local v = obj:getDynDataFieldbyName(f, 0)
        if v ~= nil and v ~= "" then return tostring(v) end
    end
    return nil
end

local markerMaterial = "WarningMaterial"
local buildError     = "build failed"

function mr.meshRoadIsTextured(obj)
    for _, key in ipairs(meshRoad.materialKeys) do
        local v = C.objField(obj, key)
        if v and v ~= markerMaterial then return true end
    end
    return false
end

function M.convertible()
    local decals, meshes = scenetree.findClassObjects("DecalRoad") or {}, scenetree.findClassObjects("MeshRoad") or {}
    local key            = #decals .. "|" .. #meshes .. "|" .. tostring(C.world()) .. "|" .. Store.changes() .. "|" .. tostring(C.writes())
    local had            = live.convertible
    if had and had.key == key then
        local out = {}
        for i, id in ipairs(had.ids) do out[i] = id end
        return out
    end
    local out = {}
    for _, nm in ipairs(decals) do
        local obj = scenetree.findObject(nm)
        if obj and obj:getNodeCount() >= 2 and C.objField(obj, "material") == markerMaterial then out[#out + 1] = obj:getID() end
    end
    for _, nm in ipairs(meshes) do
        local obj = scenetree.findObject(nm)
        local id  = obj and obj:getID()
        if obj and obj:getNodeCount() >= 2 and not mr.meshRoadIsTextured(obj) and not (stackOf and stackOf(id))
           and not dynValue(obj, axisField("building")) then
            out[#out + 1] = id
        end
    end
    table.sort(out)
    live.convertible = {key = key, ids = out}
    local copy       = {}
    for i, id in ipairs(out) do copy[i] = id end
    return copy
end

function mr.flagValue(v)
    if v == nil then return nil end
    local t = tostring(v):lower()
    if t == "on" or t == "true" or t == "1" or t == "yes" then return true end
    if t == "off" or t == "false" or t == "0" or t == "no" then return false end
    return nil
end

local pidOf = C.pidOf

local function nameOf(obj)
    local nm = obj:getName()
    return (nm ~= nil and nm ~= "") and nm or nil
end

local function identOf(obj)
    return pidOf(obj) or nameOf(obj) or tostring(obj:getID())
end

function M.structure(road, kind, styleId, bottom, own, lanes)
    local Structs = require("editor/mage/modules/Structs")
    road.kind     = Structs.kindOf(kind)
    if not road.kind then return end
    local dims       = Structs.config().tunnel
    local minW, minD = math.huge, math.huge
    for i = 1, #road.points do minW, minD = math.min(minW, road.widths[i]), math.min(minD, road.depths[i]) end
    local t    = math.min(dims.wall, minW / 4.0, minD / 4.0)
    local W, H = minW - 2.0 * t, minD - t
    local L    = Structs.looks(styleId, (road.kind == "tunnel") and H or nil)
    L.bottom   = bottom or L.bottom
    for k, v in pairs(own or {}) do L[k] = v end
    road.looks = L
    local mine = road.walk ~= nil
    road.wall  = road.wall or L.side
    road.walk  = road.walk or ((road.kind == "bridge") and L.top or L.side)
    road.ends  = false
    local opts = lanes or {}
    local key  = tostring(road.persistentId or road.name or road.id)
    road.rail  = opts.rail
    local mineDeck
    if road.kind == "bridge" then
        if road.bottom == nil then road.bottom = true end
        local Rails = require("editor/mage/modules/Rails")
        local edge  = Structs.config().bridge.edge
        if road.bridge == true then
            local st   = Rails.styleFor(road.rail, road.kind, L.id)
            local feat = nil
            for _, f in ipairs(features) do
                if f.key == "bridge" then feat = f end
            end
            edge = math.max(edge, Rails.footprint(st, feat and G.featureDims(feat, road.bridgeDims)) + 0.1)
        end
        road.surface = {at = "top", inset = edge, raise = 0.0}
        mineDeck     = mine
    else
        road.bottom = false
        if road.windows and #road.windows.floors > 0 then
            for _, fl in ipairs(road.windows.floors) do
                if fl.kind == "through" and (fl.face == "start" or fl.face == "end") then fl.inFloor = (own and own.top) or fl.inFloor or L.top end
            end
            return
        end
        for i = 1, #road.widths do road.widths[i] = minW end
        local cfg = Window.parse(Window.encode({floors = {{style = (L.shape == "round") and "round" or "rect", width = W, height = H, sill = 0.02, gap = 0.5, at = 0.5, kind = "through",
                                                          face = "start"}},
                                               faces = {right = true, left = true}, walls = {}, off = {}, mods = Window.newMods(), depth = 0.3, margin = 0.2, floorGap = 1.9, sink = 0,
                                               plain = true}))
        cfg.portal = {tex = L.portal, grow = dims.grow, deep = dims.deep}
        cfg.floors[1].inWall, cfg.floors[1].inTop, cfg.floors[1].inFloor = L.wall, L.ceiling, L.top
        road.windows                              = cfg
        for i = 1, #road.depths do road.depths[i] = road.depths[i] + cfg.floors[1].sill end
        road.surface = {at = "floor", inset = t, raise = cfg.floors[1].sill, over = dims.deep}
        mineDeck     = own and own.top ~= nil
    end
    local sf  = road.surface
    road.deck = Structs.deck(key, sf.at, sf.inset, sf.raise,
                             {marks = opts.marks, way = opts.way, flip = opts.flip, surface = opts.surface, own = mineDeck, set = opts.set, look = L.id})
    if road.deck then road.deck.over = sf.over end
end

function live.bare(pts, ws, hard)
    local P, W, H = {}, {}, {}
    local n       = #pts
    local any     = false
    for i = 1, n do any = any or hard[i] end
    if any and n > 3 and (pts[1] - pts[n]):length() < 1e-3 and not hard[1] then
        for _, k in ipairs({2, n - 1}) do
            if hard[k] and (pts[k] - pts[1]):length() < live.bareGap then
                pts[1], pts[n], hard[1], hard[n] = vec3(pts[k]), vec3(pts[k]), true, true
                break
            end
        end
    end
    for i = 1, n do
        local near = false
        for _, k in ipairs((not hard[i] and i > 1 and i < n) and {-3, -2, -1, 1, 2, 3} or {}) do
            local q = hard[i + k] and pts[i + k]
            near    = near or (q and (pts[i] - q):length() < live.bareGap) or false
        end
        if hard[i] and P[1] and H[#P] and (pts[i] - P[#P]):length() < 1e-6 then near = true end
        if not near then
            local a = P[#P]
            local k = a and math.ceil((pts[i] - a):length() / live.bareStep) or 1
            for j = 1, any and k - 1 or 0 do
                P[#P + 1], W[#W + 1], H[#H + 1] = a + (pts[i] - a) * (j / k), W[#W] + (ws[i] - W[#W]) / (k - j + 1), false
            end
            P[#P + 1], W[#W + 1], H[#H + 1] = pts[i], ws[i], hard[i]
        end
    end
    return P, W, H
end

live.bareGap, live.bareStep = 0.3, 2.5

local function readRoad(id)
    local obj = Store.find(id)
    if not obj then return nil end
    local cls = obj:getClassName()
    if cls ~= "DecalRoad" and cls ~= "MeshRoad" then return nil end
    local isMesh = (cls == "MeshRoad")

    if isMesh then
        if meshRoad.untexturedOnly and mr.meshRoadIsTextured(obj) then return nil end
    else
        if C.objField(obj, "material") ~= markerMaterial then return nil end
    end
    local count = obj:getNodeCount()
    if count < 2 then return nil end

    local pts, ws, ds, ups = {}, {}, (isMesh and {} or nil), (isMesh and {} or nil)
    for i = 0, count - 1 do
        local p = obj:getNodePosition(i)
        local w = obj:getNodeWidth(i)
        if w <= 0 then w = 2.0 end
        pts[#pts + 1] = vec3(p.x, p.y, p.z)
        ws[#ws + 1] = w
        if isMesh then
            local d = obj:getNodeDepth(i)
            if d <= 0 then d = S.height end
            ds[#ds + 1] = d
            local v = obj:getNodeNormal(i)
            local n = vec3(v.x, v.y, v.z)
            ups[#ups + 1] = (n:length() > 1e-6) and n:normalized() or vec3(0, 0, 1)
        end
    end

    local sharpAt = nil
    if obj.isSharp then
        for i = 0, count - 1 do
            if obj:isSharp(i) then
                sharpAt        = sharpAt or {}
                sharpAt[i + 1] = true
            end
        end
    end
    local dp, dw, _, hard = nil, nil, nil, nil
    if not isMesh and obj.dense then dp, dw, _, hard = obj:dense() end
    if dp then
        local moved  = nil
        dp, dw, hard = live.bare(dp, dw, hard)
        for k, on in ipairs(hard) do
            if on then
                moved    = moved or {}
                moved[k] = true
            end
        end
        pts, ws, sharpAt, count = dp, dw, moved, #dp
    end

    local rollFlag, bottomFlag, endsFlag
    if isMesh then
        rollFlag   = mr.flagValue(dynValue(obj, axisField("roll")))
        bottomFlag = mr.flagValue(dynValue(obj, axisField("bottom")))
        endsFlag   = mr.flagValue(dynValue(obj, axisField("ends")))
    end

    local pid  = pidOf(obj)
    local over = (not isMesh) and dynValue(obj, axisField("over")) or nil
    local road = {
        id           = id,
        persistentId = pid,
        seed         = Store.isGhost(id) and Store.unit(id).seed or nil,
        name         = nameOf(obj) or tostring(pid or id),
        source       = isMesh and "meshroad" or "decalroad",
        points       = pts,
        widths       = ws,
        depths       = ds,
        ups          = ups,
        curb         = dynValue(obj, axisField("curb")),
        walk         = dynValue(obj, axisField("walk")),
        wall         = isMesh and dynValue(obj, axisField("wall")) or nil,
        roll         = rollFlag,
        bottom       = bottomFlag,
        ends         = endsFlag,
        profile      = dynValue(obj, axisField("profile")) or "walk",
        overObjects  = over == "on" or over == "surface",
        overSurface  = over == "surface",
        made         = (not isMesh) and (dynValue(obj, axisField("from")) or "") ~= "" or nil,
        curbDims     = (not isMesh) and G.curbDimsOf(dynValue(obj, axisField("curbdims"))) or nil,
        propsStr     = dynValue(obj, axisField("props")),
        dropsStr     = (not isMesh) and dynValue(obj, axisField("drops")) or nil,
        fixStr       = (not isMesh) and dynValue(obj, axisField("dropfix")) or nil,
        drawn        = (not isMesh) and dynValue(obj, axisField("drawn")) or nil,
        corner       = (not isMesh) and dynValue(obj, axisField("corner")) or nil,
        cap          = (not isMesh) and dynValue(obj, axisField("cap")) or nil,
    }
    if sharpAt then
        if isMesh then
            road.joints = sharpAt
        else
            local loop = count >= 3 and (pts[1] - pts[count]):length() < S.paths.loopTol
            local all  = true
            for i = loop and 1 or 2, loop and count - 1 or count - 1 do if not sharpAt[i] then all = false end end
            if loop and sharpAt[1] then sharpAt[count] = true end
            if all then road.corner = "sharp" elseif road.corner ~= "sharp" then road.sharpAt = sharpAt end
        end
    end
    if isMesh then
        for _, f in ipairs(features) do
            road[f.key] = mr.flagValue(dynValue(obj, axisField(f.key)))
            if road[f.key] == true then
                road[f.key .. "Dims"] = G.featureOverrides(f, dynValue(obj, axisField(f.key) .. "_dims"))
            end
        end
        local gates = Gate.parse(dynValue(obj, axisField("gates")))
        if #gates > 0 then road.gates = gates end
        road.windows = Window.parse((M.trial and M.trial.id == id) and M.trial.str or dynValue(obj, axisField("windows")))
        local pr     = tonumber(dynValue(obj, axisField("priority")))
        if pr and pr > -1.0 + 1e-9 then road.priority = math.min(1.0, pr) end
        local st = stackOf and stackOf(id)
        if st then
            road.profile  = "flat"
            road.noTop    = st.cover
            road.ground   = st.ground
            road.noFoot   = st.noFoot
            road.roof     = st.top
            road.under    = st.under
            road.building = st.root
            road.home     = st.home
            road.floors   = st.floors
            road.level    = st.level
            road.covered  = st.covered
            road.cut      = st.cut
            road.walls    = st.walls
            road.passes   = st.passes
            road.others   = st.others
            if st.overhang then road.bottom = true elseif st.base then road.bottom = false end
            road.propsStr = nil
            if st.ring then
                local hollow = road.windows and road.windows.hollow
                if hollow then
                    for i = 1, #ws do ws[i] = hollow.wall end
                    road.windows.faces.left = true
                    road.windows.thin       = true
                    for _, row in ipairs(road.windows.floors) do
                        if row.face == "right" and not row.span then row.face = nil end
                    end
                end
                local ring          = st.ring
                local n             = #pts
                local wallOf, first = C.ringWalls(n, ring.soft)
                local turn          = (first or 1) - 1
                local function orig(j) return (j + turn - 1) % n + 1 end
                local rp, rr, rw, rd, ru = {}, {}, {}, {}, {}
                for j = 1, n do
                    local i = orig(j)
                    rp[j], rr[j] = pts[i], ring[i] or 0.0
                    rw[j], rd[j], ru[j] = ws[i], ds[i], ups[i]
                end
                if ring.soft then
                    rr.soft = {}
                    for j = 1, n do rr.soft[j] = ring.soft[orig(j)] end
                end
                local path, corner = C.ringPath(rp, rr)
                path, corner       = C.ringTrim(path, corner, function(c) return rw[c] end)
                local thick, gone  = {}, nil
                local cw           = 1
                for i = 1, #path do
                    cw       = corner[i] or cw
                    thick[i] = math.max(rw[cw] / 2.0, C.wallHalf)
                end
                path, corner, gone = C.ringShort(path, corner, thick)
                for node, wall in pairs(wallOf) do
                    local to = gone[(wall - turn - 1) % n + 1]
                    if to then wallOf[node] = orig(to) end
                end
                local k, from = 1, {}
                local half    = {}
                local hard    = {}
                for i = 1, #path do
                    k       = corner[i] or k
                    from[i] = k
                    half[i] = rw[k] / 2.0
                    if corner[i] then hard[#hard + 1] = orig(corner[i]) end
                end
                local sq, src, at = C.ringSquare(C.ringInset(path, half), corner, half)
                local w, d, u     = {}, {}, {}
                for i = 1, #sq do
                    local m          = from[src[i]]
                    w[i], d[i], u[i] = rw[m], rd[m], ru[m]
                end
                for c, e in ipairs(at) do e.node = hard[c] end
                local named = {}
                for i, j in pairs(corner) do named[i] = orig(j) end
                road.outline, road.outlineCorner, road.wallOf   = path, named, wallOf
                sq[#sq + 1], w[#w + 1], d[#d + 1], u[#u + 1]    = sq[1], w[1], d[1], u[1]
                road.points, road.widths, road.depths, road.ups = sq, w, d, u
                road.sharp, road.ring, road.corners             = true, ring, at
                local du                                        = C.flat(pts[2] - pts[1])
                road.frame                                      = {o = vec3(pts[1].x, pts[1].y, 0), u = (du:length() > 1e-9) and du:normalized() or vec3(1, 0, 0)}
                if hollow and road.windows.inside then
                    local In    = require("editor/mage/modules/Inside")
                    road.inside = In.resolve(In.inner(road), road.windows.inside)
                end
                if road.windows and road.windows.stairs then road.stairs = require("editor/mage/modules/Inside").stairsAll(road) end
                if hollow and road.windows.holes then
                    local In   = require("editor/mage/modules/Inside")
                    road.holes = {}
                    for _, h in ipairs(road.windows.holes) do
                        local pts = {}
                        for k, q in ipairs(h.pts) do pts[k] = In.toWorld(road.frame, q) end
                        road.holes[#road.holes + 1] = {pts = pts, at = h.at}
                    end
                end
            end
        end
    end
    if isMesh and not road.building then
        local k         = axisField("kind")
        local way, surf = dynValue(obj, k .. "way"), dynValue(obj, k .. "surf")
        if require("editor/mage/modules/Structs").kindOf(dynValue(obj, k)) then M.leadKnots(road, obj, k) end
        M.structure(road, dynValue(obj, k), dynValue(obj, k .. "style"), dynValue(obj, k .. "bottom"),
                    {wall = dynValue(obj, k .. "wall"), ceiling = dynValue(obj, k .. "ceiling"), top = dynValue(obj, k .. "floor"), portal = dynValue(obj, k .. "portal")},
                    {marks = dynValue(obj, k .. "marks") ~= "off", way = (way == "one" or way == "two") and way or nil, flip = dynValue(obj, k .. "flip") == "on",
                     surface = (surf == "concrete" or surf == "asphalt") and surf or nil, set = require("editor/mage/core/Lanes").parse(dynValue(obj, k .. "lanes")), rail = dynValue(obj, k .. "rail")})
        if road.kind then
            if dynValue(obj, k .. "bank") == "on" or (dynValue(obj, k .. "bankoff") or "") ~= "" then road.roll = true end
            require("editor/mage/modules/Joints").prepare(road)
        end
    end
    if road.propsStr then road.props = Drops.parse(road.propsStr) end
    if road.dropsStr then road.drops = Drops.parseDrops(road.dropsStr) end
    if road.fixStr then
        road.fixes = Drops.parseFixes(road.fixStr)
        for _, e in ipairs(road.fixes) do e.src = id end
    end
    for _, e in ipairs(road.drops or {}) do e.pt = Drops.pointAt(pts, e.at + Drops.dropValue(e, "shift")) end
    if isMesh then
        local w = dynValue(obj, axisField("windows"))
        if w and w:find('"park"', 1, true) then
            local sig = {w}
            for _, q in ipairs(pts) do sig[#sig + 1] = string.format("%.2f,%.2f,%.2f", q.x, q.y, q.z) end
            road.parkSig = table.concat(sig, "|")
        end
    end
    return road
end

function M.leadKnots(road, obj, k)
    local Fit   = require("editor/mage/core/Fit")
    local pts   = road.points
    local auto  = dynValue(obj, k .. "auto") == "on"
    local leads = Fit.leadsOf(pts, auto, dynValue(obj, k .. (auto and "lead" or "ends")))
    local add   = leads and Fit.knots(pts, leads)
    if not add then return end
    local function put(at, from, p)
        table.insert(road.points, at, p)
        table.insert(road.widths, at, road.widths[from])
        table.insert(road.depths, at, road.depths[from])
        table.insert(road.ups, at, road.ups[from])
        if road.joints then
            local j = {}
            for i, v in pairs(road.joints) do j[(i >= at) and (i + 1) or i] = v end
            road.joints = j
        end
    end
    if add[2] then put(#pts, #pts, add[2]) end
    if add[1] then put(2, 1, add[1]) end
end

local lineSel = {ids = {}}

local function selectedIds()
    local sel = editor.selection.object or {}
    if #lineSel.ids == 0 then return sel end
    if lineSel.tbl ~= editor.selection.object or lineSel.key ~= table.concat(sel, ",") then
        lineSel.ids = {}
        return sel
    end
    local out = {}
    for i, id in ipairs(sel) do out[i] = id end
    for _, id in ipairs(lineSel.ids) do out[#out + 1] = id end
    return out
end

function M.select(ids)
    local scene, lines = {}, {}
    for _, id in ipairs(ids or {}) do
        if Store.isLine(id) then lines[#lines + 1] = id elseif not Store.isGhost(id) then scene[#scene + 1] = id end
    end
    if #scene > 0 or #lines == 0 then
        if #scene > 0 then editor.selectObjects(scene) else editor.clearObjectSelection() end
    elseif #(editor.selection.object or {}) > 0 then
        editor.clearObjectSelection()
    end
    lineSel.ids, lineSel.tbl, lineSel.key = lines, editor.selection.object, table.concat(editor.selection.object or {}, ",")
end

-- =============================================================================
-- OBJECTS
-- =============================================================================

local function hideRoadOnce(id)
    if skel.ids[id] then return end
    local obj = Store.find(id)
    if hiddenRoads[id] == nil and sweep and sweep.hidden[id] then hiddenRoads[id], sweep.hidden[id] = sweep.hidden[id], nil end
    if hiddenRoads[id] ~= nil then
        if obj and hiddenRoads[id].set and obj.hidden ~= true then obj.hidden = true end
        return
    end
    if not obj then return end
    local was       = (obj.hidden == true)
    hiddenRoads[id] = {was = was, set = true}
    obj.hidden      = true
end

local function unhide(id, rec, keepMesh)
    if skel.ids[id] then return end
    local obj = Store.find(id)
    if not obj then live.gone[id] = rec return end
    if rec and not (keepMesh and obj:getClassName() == "MeshRoad") and (obj.hidden == true) == rec.set then obj.hidden = rec.was end
end

local function restoreHiddenRoads(keepMesh)
    for id, rec in pairs(hiddenRoads) do unhide(id, rec, keepMesh) end
    hiddenRoads = {}
end

local function retire(o)
    if o then retired[#retired + 1] = {o = o, at = frameNo + retireLag} end
end

local function flushRetired(all)
    local keep = {}
    for _, r in ipairs(retired) do
        if all or r.at <= frameNo then
            r.o:delete()
            C.collide()
        else
            keep[#keep + 1] = r
        end
    end
    retired = keep
end

function live.home(name)
    if not live.moved[name] then return end
    previewMeshes[name]:setTransform(mr.matrixOf(vec3(0, 0, 0), vec3(0, 1, 0)))
    live.moved[name] = nil
end

local function dropMesh(name)
    local o = previewMeshes[name]
    previewMeshes[name], previewSrc[name] = nil, nil
    live.moved[name]                      = nil
    retire(o)
end

local function dropGroups(id)
    for _, g in pairs(groupsOf[id] or {}) do dropMesh(g.name) end
    groupsOf[id], builtMeshes[id] = nil, nil
end

local function areaUnits(idx)
    local need = {}
    if not idx then return need end
    for _, u in pairs(idx.units) do need[u.cell] = (need[u.cell] or 0) + 1 end
    return need
end

local function clearPreview(keepMesh)
    for _, m in pairs(previewMeshes) do
        m:delete()
        C.collide()
    end
    flushRetired(true)
    if sweep then
        for id, rec in pairs(sweep.hidden) do unhide(id, rec, keepMesh) end
        sweep = nil
    end
    previewMeshes, previewSrc, builtMeshes = {}, {}, {}
    groupsOf, restMesh                     = {}, {}
    live.need                              = {}
    C.bgDrop("exact")
    restOf = {}
    restoreHiddenRoads(keepMesh)
    lastPaths, lastNb        = nil, {}
    rendered                 = {}
    renderNo                 = renderNo + 1
    pendingSince, pendingSig = {}, {}
    queue                    = {}
    if (unbuilt.on and next(unbuilt.ids) and not unbuilt.hold) or next(skel.ids) then
        follow, watch = nil, nil
        unbuilt.render({})
    end
end

local function endSweep()
    if not sweep then return end
    for id in pairs(groupsOf) do
        if not sweep.keep[id] then dropGroups(id) end
    end
    for id in pairs(builtMeshes) do
        if not sweep.keep[id] then builtMeshes[id] = nil end
    end
    for cell, r in pairs(restMesh) do
        if not restOf[cell] then
            dropMesh(r.name)
            restMesh[cell] = nil
        end
    end
    for id, rec in pairs(sweep.hidden) do
        if Store.find(id) then unhide(id, rec) else hiddenRoads[id] = hiddenRoads[id] or rec end
    end
    sweep = nil
end

local function beginSweep()
    endSweep()
    sweep                    = {keep = {}, hidden = hiddenRoads}
    hiddenRoads, restOf      = {}, {}
    lastPaths, lastNb        = nil, {}
    rendered                 = {}
    renderNo                 = renderNo + 1
    pendingSince, pendingSig = {}, {}
    queue                    = {}
end

local function sweepOrphans()
    local n = 0
    for _, nm in ipairs(scenetree.findClassObjects("ProceduralMesh") or {}) do
        if nm:find(meshPrefix, 1, true) and not previewMeshes[nm] then
            local o = scenetree.findObject(nm)
            if o then
                o:delete()
                C.collide()
                n = n + 1
            end
        end
    end
    return n
end

local function roadSignature(road)
    return C.sigText(road)
end

local function meshesOf(id)
    return builtMeshes[id]
end

local function meshList(ids)
    local want, out = {}, {}
    for _, id in ipairs(ids) do want[id] = true end
    for name, m in pairs(previewMeshes) do
        for _, sid in ipairs(previewSrc[name] or {}) do
            if want[sid] then
                out[#out + 1] = m
                break
            end
        end
    end
    return out
end

local meshCtr = 0

local function stamp(list)
    local out = {}
    for i, sm in ipairs(list) do
        local a = 0.0
        for k, v in ipairs(sm.verts) do a = a + (v.x * 1.31 + v.y * 1.73 + v.z * 2.17) * (k % 89 + 1) end
        for k, t in ipairs(sm.uvs or {}) do a = a + ((t.u or t.x or t[1] or 0) * 3.07 + (t.v or t.y or t[2] or 0) * 3.91) * (k % 83 + 1) end
        for k, f in ipairs(sm.faces) do a = a + ((f.v or 0) * 0.37 + (f.u or 0) * 0.53 + (f.n or 0) * 0.71) * (k % 79 + 1) end
        out[i] = string.format("%s:%d:%d:%.17g", tostring(sm.material), #sm.verts, #sm.faces, a)
    end
    return table.concat(out, "|")
end

local function newMesh(name, list)
    local o = createObject('ProceduralMesh')
    o:setPosition(vec3(0, 0, 0))
    o.canSave = false
    o:registerObject(name)
    scenetree.MissionGroup:add(o.obj)
    o:createMesh({list})
    C.collide()
    return o
end

local function partOf(sm)
    return sm.module and "mods" or "body"
end

local buildUnit

function live.stale(c)
    if c.world == C.world() and c.seq == Store.changes() then return false end
    c.world, c.seq = C.world(), Store.changes()
    return true
end

function live.autoFresh()
    crossCache.world, parkCache.world, parkCache.seq, live.autoNear.world, live.autoMemo = -1, -1, -1, -1, {}
end

local function crossings()
    if crossCache.world == C.world() then return crossCache.list end
    crossCache.world = C.world()
    local list       = {}
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local obj = scenetree.findObject(nm)
        local n   = obj and obj:getNodeCount() or 0
        if n >= 2 and C.objField(obj, "material") == crossMat then
            for _, i in ipairs({0, n - 1}) do
                local q         = obj:getNodePosition(i)
                list[#list + 1] = {p = vec3(q.x, q.y, q.z), w = obj:getNodeWidth(i)}
            end
        end
    end
    crossCache.list = list
    return list
end

local function parkRoads()
    local P, fresh = parkCache, false
    local function isPark(obj)
        local w = obj and dynValue(obj, axisField("windows"))
        return w ~= nil and w:find('"park"', 1, true) ~= nil
    end
    if P.world ~= C.world() then
        P.world, P.scene, fresh = C.world(), {}, true
        for _, nm in ipairs(scenetree.findClassObjects("MeshRoad") or {}) do
            local obj = scenetree.findObject(nm)
            if isPark(obj) then P.scene[#P.scene + 1] = obj:getID() end
        end
    end
    if P.seq ~= Store.changes() then
        local ids = Store.since(P.seq)
        if not ids then
            ids, P.set = {}, {}
            for _, id in ipairs(Store.list()) do ids[id] = true end
        end
        for id in pairs(ids) do P.set[id] = isPark(Store.find(id)) or nil end
        P.seq, fresh = Store.changes(), true
    end
    if fresh then
        P.ids = {}
        for _, id in ipairs(P.scene) do
            if scenetree.findObjectById(id) then P.ids[#P.ids + 1] = id end
        end
        local own = tableKeys(P.set)
        table.sort(own, function(a, b) return a > b end)
        for _, id in ipairs(own) do P.ids[#P.ids + 1] = id end
    end
    return P.ids
end

local function boxOf(pts, pad)
    local lo, hi = vec3(math.huge, math.huge, 0), vec3(-math.huge, -math.huge, 0)
    for _, q in ipairs(pts) do
        lo = vec3(math.min(lo.x, q.x - pad), math.min(lo.y, q.y - pad), 0)
        hi = vec3(math.max(hi.x, q.x + pad), math.max(hi.y, q.y + pad), 0)
    end
    return lo, hi
end

local function parksNear(road, pad)
    local lo, hi = boxOf(road.points, pad)
    local segs   = C.newGrid(parkRule.cell)
    local pts    = road.points
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        local s    = {lx = math.min(a.x, b.x) - pad, ly = math.min(a.y, b.y) - pad, hx = math.max(a.x, b.x) + pad, hy = math.max(a.y, b.y) + pad}
        C.gridAdd(segs, s, s.lx, s.ly, s.hx, s.hy)
    end
    local function along(bl, bh)
        for _, s in ipairs(C.gridNear(segs, bl.x, bl.y, bh.x, bh.y)) do
            if s.lx <= bh.x and s.hx >= bl.x and s.ly <= bh.y and s.hy >= bl.y then return true end
        end
        return false
    end
    local out = {}
    for _, id in ipairs(parkRoads()) do
        local obj    = Store.find(id)
        local bl, bh = vec3(math.huge, math.huge, 0), vec3(-math.huge, -math.huge, 0)
        for i = 0, (obj and obj:getNodeCount() or 0) - 1 do
            local q = obj:getNodePosition(i)
            local h = obj:getNodeWidth(i) / 2.0
            bl      = vec3(math.min(bl.x, q.x - h), math.min(bl.y, q.y - h), 0)
            bh      = vec3(math.max(bh.x, q.x + h), math.max(bh.y, q.y + h), 0)
        end
        local near = bl.x <= hi.x and bh.x >= lo.x and bl.y <= hi.y and bh.y >= lo.y and along(bl, bh)
        local r    = near and readRoad(id)
        if r and r.parkSig then
            local e = mr.parks[id]
            if not e or e.sig ~= r.parkSig or e.land ~= require("editor/mage/core/Window").parkLand(e.list) then
                r.parkProbe = true
                buildUnit(r)
                e = mr.parks[id]
            end
            for _, k in ipairs(e and e.list or {}) do out[#out + 1] = k end
        end
    end
    return out
end

local function nearSeg(pts, ws, q, closed)
    local n                    = #pts
    local best, bi, bt, rx, ry = math.huge, 1, 0.0, 1.0, 0.0
    local qx, qy               = q.x, q.y
    for i = 1, closed and n or (n - 1) do
        local a, b   = pts[i], pts[(i % n) + 1]
        local ax, ay = a.x, a.y
        local dx, dy = b.x - ax, b.y - ay
        local l2     = dx * dx + dy * dy
        if l2 > 1e-12 then
            local t      = math.max(0.0, math.min(1.0, ((qx - ax) * dx + (qy - ay) * dy) / l2))
            local ex, ey = ax + t * dx - qx, ay + t * dy - qy
            local dd     = math.sqrt(ex * ex + ey * ey)
            if dd < best then
                local r              = 1 / (math.sqrt(dx * dx + dy * dy) + 1e-30)
                best, bi, bt, rx, ry = dd, i, t, dy * r, -(dx * r)
            end
        end
    end
    local j  = (bi % n) + 1
    local p  = pts[bi] + (pts[j] - pts[bi]) * bt
    local hw = (ws[bi] + (ws[j] - ws[bi]) * bt) / 2.0
    return best, (qx - p.x) * rx + (qy - p.y) * ry, hw
end

local function withAuto(road)
    local pts = road.points
    if #pts < 2 then return road end
    local closed = road.closed or (#pts >= 3 and (pts[1] - pts[#pts]):length() < S.paths.loopTol)
    local sign   = Drops.roadSign(road, road.props)
    local add    = {}
    if road.props.cross then
        local list           = crossings()
        local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
        if #list > 0 then
            local pad = 0.0
            for _, w in ipairs(road.widths) do pad = math.max(pad, w) end
            pad = pad / 2.0 + crossReach + 0.01
            for _, q in ipairs(pts) do
                x0, y0, x1, y1 = math.min(x0, q.x - pad), math.min(y0, q.y - pad), math.max(x1, q.x + pad), math.max(y1, q.y + pad)
            end
        end
        for _, c in ipairs(list) do
            local d, side, hw = math.huge, 0.0, 0.0
            if c.p.x >= x0 and c.p.x <= x1 and c.p.y >= y0 and c.p.y <= y1 then d, side, hw = nearSeg(pts, road.widths, c.p, closed) end
            if d <= hw + crossReach and side * sign > -0.05 then
                add[#add + 1] = {at = 0.0, pt = c.p, len = math.max(Drops.dropLimits.len[1], c.w), side = "road", auto = true, kind = "cross"}
            end
        end
    end
    if road.props.park then
        local wide = 0.0
        for _, w in ipairs(road.widths) do wide = math.max(wide, w) end
        for _, k in ipairs(parksNear(road, wide / 2.0 + parkRule.pad)) do
            add[#add + 1] = {at = 0.0, pt = k.o, parkO = k.o, inward = k.inward, farZ = k.o.z, slant = k.slant, len = k.w, side = "both", park = true, auto = true, kind = "park"}
        end
    end
    local off, kept = {}, {}
    for _, e in ipairs(add) do
        local fx = Drops.fixFor(road.fixes, e.kind, e.pt, fixTol)
        e.fix    = fx
        if fx and fx.off then
            off[#off + 1] = e
        else
            for _, k in ipairs(fx and fixKeys[e.kind] or {}) do
                if fx[k] ~= nil then e[k] = fx[k] end
            end
            if fx and e.kind == "cross" then e.fixShift = fx.shift end
            kept[#kept + 1] = e
        end
    end
    autoOff[road.id] = off
    if #kept == 0 then return road end
    local out = shallowcopy(road)
    out.drops = {}
    for _, e in ipairs(road.drops or {}) do out.drops[#out.drops + 1] = e end
    for _, e in ipairs(kept) do out.drops[#out.drops + 1] = e end
    return out
end

live.keyOf = setmetatable({}, {__mode = "k"})

live.ground = require("editor/mage/core/Ground")

function live.walkKey(road)
    if not road.points or road.source == "meshroad" or road.building or road.light or road.jointArea or road.jointLinks then return nil end
    local hit = live.keyOf[road]
    if hit and hit.rev == C.groundRev and hit.cfg == G.getStyleCfg() then return hit.key end
    local parts = {roadSignature(road), tostring(G.getStyleCfg()), tostring(C.groundRev), tostring(live.ground.sigAlong(road.points, road.widths, 4.0)), (road.overObjects or road.overSurface) and ("w" .. C.world()) or ""}
    if road.props and (road.props.cross or road.props.park) then
        local sig = parts[1] .. "|" .. tostring(C.world()) .. "|" .. tostring(Store.changes())
        local am  = live.autoMemo[road.id]
        if not (am and am.sig == sig) then
            am         = {sig = sig, parts = {}}
            local auto = withAuto(road)
            for _, d in ipairs(auto ~= road and auto.drops or {}) do
                if d.auto then am.parts[#am.parts + 1] = string.format("%s:%.2f,%.2f,%.2f:%.2f:%s", d.kind, d.pt.x, d.pt.y, d.pt.z, d.len or 0, tostring(d.fix ~= nil)) end
            end
            live.autoMemo[road.id] = am
        end
        for _, x in ipairs(am.parts) do parts[#parts + 1] = x end
    end
    local key        = table.concat(parts, "|")
    live.keyOf[road] = {key = key, rev = C.groundRev, cfg = G.getStyleCfg()}
    return key
end

function live.finalKey(road, plan)
    local key = live.walkKey(road)
    if not key then return nil end
    local parts = {key}
    for _, nb in ipairs(plan and plan.neighbors[road] or {}) do
        local k = live.walkKey(nb)
        if not k then return nil end
        parts[#parts + 1] = k .. "|" .. tostring(O.wins(road, nb))
    end
    return table.concat(parts, "||")
end

function live.plain(road)
    return setmetatable({noCapStart = false, noCapEnd = false, styleKey = false}, {__index = road})
end

function live.walkBuild(road)
    local wk  = live.walkKey(road)
    local was = wk and live.walks[road.id]
    local e   = was and ((was[1] and was[1].key == wk and was[1]) or (was[2] and was[2].key == wk and was[2]))
    if e then
        mr.lastBuild, mr.dropLog[road.id] = e.lb, e.drops
        return e.meshes, e.err
    end
    local meshes, err = buildUnit(road)
    if wk and meshes then
        live.walks[road.id] = {{key = wk, road = road, meshes = meshes, err = err, lb = mr.lastBuild, drops = mr.dropLog[road.id]}, was and was[1]}
    end
    return meshes, err
end

live.autoNear = {world = -1, seq = -1, parks = {}}

function live.autoSig(road)
    if road.source == "meshroad" or not road.points or not (road.props and (road.props.cross or road.props.park)) then return "" end
    local wide = 0.0
    for _, w in ipairs(road.widths) do wide = math.max(wide, w) end
    local lo, hi = boxOf(road.points, wide / 2.0 + math.max(crossReach, parkRule.pad))
    local near   = false
    if road.props.cross then
        for _, c in ipairs(crossings()) do
            if c.p.x >= lo.x and c.p.x <= hi.x and c.p.y >= lo.y and c.p.y <= hi.y then near = true break end
        end
    end
    if not near and road.props.park then
        local ids = parkRoads()
        if live.stale(live.autoNear) then
            live.autoNear.parks = {}
            for _, id in ipairs(ids) do
                local obj = Store.find(id)
                local b   = {math.huge, math.huge, -math.huge, -math.huge}
                for i = 0, (obj and obj:getNodeCount() or 0) - 1 do
                    local q = obj:getNodePosition(i)
                    local h = obj:getNodeWidth(i) / 2.0
                    b[1], b[2], b[3], b[4] = math.min(b[1], q.x - h), math.min(b[2], q.y - h), math.max(b[3], q.x + h), math.max(b[4], q.y + h)
                end
                live.autoNear.parks[#live.autoNear.parks + 1] = b
            end
        end
        for _, b in ipairs(live.autoNear.parks) do
            if b[1] <= hi.x and b[3] >= lo.x and b[2] <= hi.y and b[4] >= lo.y then near = true break end
        end
    end
    if not near then return "" end
    local auto  = withAuto(road)
    local parts = {}
    for _, list in ipairs({auto ~= road and auto.drops or {}, autoOff[road.id] or {}}) do
        for _, d in ipairs(list) do
            if d.auto then parts[#parts + 1] = string.format("%s:%.2f,%.2f,%.2f:%.2f:%s", d.kind, d.pt.x, d.pt.y, d.pt.z, d.len or 0, (d.inward and string.format("%.2f,%.2f", d.inward.x, d.inward.y) or "") .. (d.slant and string.format(":%.2f,%.2f", d.slant.l, d.slant.r) or "")) end
        end
        parts[#parts + 1] = "/"
    end
    return (#parts > 2) and table.concat(parts, "|") or ""
end

function live.shownSig(road)
    return roadSignature(road) .. "|" .. live.autoSig(road)
end

local function autoDrops(road)
    if road.source == "meshroad" or not (road.props and (road.props.cross or road.props.park)) then return {} end
    local p   = road.points
    local key = table.concat({roadSignature(road), Drops.encodeFixes(road.fixes or {}), Drops.encode(road.props), tostring(#crossings()), tostring(#parkRoads()), string.format("%.2f,%.2f", p[1].x, p[1].y),
                              string.format("%.2f,%.2f", p[#p].x, p[#p].y)}, "|")
    local hit = autoCache[road.id]
    if not (hit and hit.key == key) then
        local base = live.walkKey(live.plain(road))
        local was  = live.walks[road.id]
        local e    = nil
        for k = 1, base and was and 2 or 0 do
            local w = was[k]
            if w and not e then
                w.base = w.base or live.walkKey(live.plain(w.road))
                if w.base == base then e = w end
            end
        end
        if not e then
            mr.dropLog[road.id] = nil
            live.walkBuild(road)
        end
        hit = {key = key, list = {}}
        for _, d in ipairs((e and e.drops) or mr.dropLog[road.id] or {}) do
            if d.auto then hit.list[#hit.list + 1] = d end
        end
        withAuto(road)
        for _, e in ipairs(autoOff[road.id] or {}) do hit.list[#hit.list + 1] = {kind = e.kind, pt = e.pt, fix = e.fix, off = true, len = e.len, auto = true} end
        autoCache[road.id] = hit
    end
    return hit.list
end

function buildUnit(road)
    C.bgRestart("exact")
    if road.source ~= "meshroad" and road.props and (road.props.cross or road.props.park) then road = withAuto(road) end
    local J = road.jointRefine and require("editor/mage/modules/Joints")
    if J then J.refine(road) end
    C.bgPause()
    local function once()
        G.setStyleKeys(resolveStyle(road))
        mrState.curbMat, mrState.curbBand0, mrState.wallStyle = nil, false, nil
        mrState.orient                                        = (road.source == "meshroad")
        if road.source == "meshroad" then
            mrState.curbMat   = mr.meshCurb(road)
            mrState.curbBand0 = true
            local ws          = mr.styleFor(road.wall, "wall")
            if ws and ws.material then mrState.wallStyle = ws end
            local bs = road.kind == "bridge" and road.looks and mr.styleFor(road.looks.bottom, "wall")
            if bs and bs.material then mrState.bottomStyle = bs end
        end
        G.setCurb(road.curbDims)
        if road.overSurface then mr.surfaceBegin() end
        local ok, meshes, err = pcall(function()
            if road.isIsland then return buildIslandMesh(road) end
            return buildRoadMesh(road)
        end)
        mr.surfaceEnd()
        G.setCurb(nil)
        mrState.curbMat, mrState.curbBand0, mrState.orient = nil, false, false
        mrState.wallStyle, mrState.vBase                   = nil, 0.0
        mrState.bottomStyle                                = nil
        if not ok then
            log('E', logTag, "build failed for " .. tostring(road.name or road.id) .. ": " .. tostring(meshes))
            return nil, buildError
        end
        return meshes, err
    end
    local meshes, err = once()
    C.bgPause()
    if meshes and (road.jointArea or road.jointLinks) then meshes = require("editor/mage/modules/Joints").finish(road, meshes) end
    C.bgPause()
    return meshes, err
end

local function unitKey(road)
    if not road.building then return nil end
    local h = road.home
    return table.concat({roadSignature(road), tostring(road.building), tostring(road.level), tostring(road.floors),
                         h and string.format("%.3f,%.3f,%.3f", h.x, h.y, h.z) or ""}, "|")
end

local function shownUnit(road)
    if skel.has(road) then
        mr.lastBuild = nil
        return {}
    end
    local own = road.kind and road.source == "meshroad" and not road.building
    local sig = own and (roadSignature(road) .. (road.light and "|light" or ""))
    local hit = own and live.kept[road.id]
    if hit and hit.sig == sig and hit.cfg == G.getStyleCfg() then
        mr.lastBuild = hit.lb
        return hit.meshes, hit.err
    end
    local meshes, err = live.walkBuild(road)
    if own and meshes then live.kept[road.id] = {sig = sig, cfg = G.getStyleCfg(), meshes = meshes, err = err, lb = mr.lastBuild} end
    local key = meshes and unitKey(road)
    if key then
        kept[key]        = meshes
        keptInfo[meshes] = {err = err, lb = mr.lastBuild, cfg = G.getStyleCfg()}
    end
    return meshes, err
end

local function keptUnit(road)
    local key = unitKey(road)
    local hit = key and kept[key]
    local e   = hit and keptInfo[hit]
    if e and e.cfg == G.getStyleCfg() then
        mr.lastBuild = e.lb
        return hit, e.err
    end
    return buildUnit(road)
end

local function storeMat(name, src, fix, keep, again)
    local levelPath = C.levelDir()
    local whole     = type(src) == "table"
    local def       = whole and deepcopy(src) or (levelPath or not keep) and deepcopy(C.matAt(src, name))
    if type(def) ~= "table" then return false end
    local dir = whole and "" or src:match("^(.*/)[^/]*$")
    for _, st in ipairs(type(def.Stages) == "table" and def.Stages or {}) do
        if type(st) == "table" then
            for k, v in pairs(st) do
                if type(v) == "string" and k:find("Map$") and v ~= "" and not v:find("/") then st[k] = dir .. v end
            end
        end
    end
    def.name, def.persistentId = def.name or name, nil
    fix(def)
    if not keep then return C.loadMaterials({{name = def.name, def = def}}, again) end
    return C.storeMaterials(levelPath .. mr.daeDir .. matsFile, {{name = def.name, def = def}})
end

local function scaleColor(st, rgb)
    local key = (type(st.diffuseColor) == "table" and not st.baseColorFactor) and "diffuseColor" or "baseColorFactor"
    local c   = type(st[key]) == "table" and st[key] or {1, 1, 1, 1}
    st[key]   = {(tonumber(c[1]) or 1) * rgb[1], (tonumber(c[2]) or 1) * rgb[2], (tonumber(c[3]) or 1) * rgb[3], tonumber(c[4]) or 1}
end

local function tinted(def, rgb)
    for _, s in ipairs(type(def.Stages) == "table" and def.Stages or {}) do
        if type(s) == "table" then s.instanceDiffuse, s.overlayMap = nil, nil end
    end
    local st = type(def.Stages) == "table" and type(def.Stages[1]) == "table" and def.Stages[1]
    if st then scaleColor(st, rgb) end
end

local function packCopy(src)
    local mine = src:lower():startswith(Modules.objDir)
    local name = not mine and src:sub(#Modules.packRoot + 1):match("^([^/]+)/")
    local from = mine and Modules.objDir or (Modules.packRoot .. name .. "/")
    local out  = C.levelDir() .. mr.daeDir .. (mine and "objects/" or (M.texDir .. name .. "/"))
    packCopies[out] = packCopies[out] or C.newCopies()
    return function(def) C.relocate(def, src:match("^(.*/)"), from, out, packCopies[out]) end
end

local function wallIndex(dirs)
    for _, dir in ipairs(dirs) do
        for _, f in ipairs(FS:findFiles(dir, "*.materials.json", -1, true, false) or {}) do
            local file = tostring(f)
            if file:sub(1, 1) ~= "/" then file = "/" .. file end
            for k, v in pairs(C.readJson(file) or {}) do
                if type(v) == "table" and wallIdx[k] == nil then wallIdx[k] = file end
            end
        end
    end
end

local function wallSrc(name)
    local lv = C.levelDir()
    if not lv then return nil end
    if wallAt ~= lv then wallIdx, wallAt, wallMiss, wallCopy, wallKept = nil, lv, {}, {}, {} end
    if not wallIdx then
        wallIdx = {}
        wallIndex({lv, "/art/"})
    elseif not wallIdx[name] and not wallMiss[name] then
        wallMiss[name] = true
        wallIndex({lv .. mr.daeDir})
    end
    return wallIdx[name]
end

local function bareTint(name, keep)
    local key = (C.levelDir() or "") .. name .. (keep and "|keep" or "")
    if bare[key] then return end
    bare[key] = true
    local obj = scenetree.findObject(name)
    for i = 0, 3 do
        if obj and tostring(obj:getField("overlayMap", i)) ~= "" then editor.setMaterialProperty(obj, "overlayMap", i, "") end
    end
    if not (keep and C.levelDir()) then return end
    C.editMaterials(C.levelDir() .. mr.daeDir .. matsFile, function(cur)
        local def = cur[name]
        local hit = false
        for _, st in ipairs((type(def) == "table" and type(def.Stages) == "table") and def.Stages or {}) do
            if type(st) == "table" and st.overlayMap then st.overlayMap, hit = nil, true end
        end
        return hit
    end)
end

live.matHomes = {matsFile, "mage_bat.materials.json", "mage.materials.json", "mage_fix.materials.json"}

function live.inMap(dir, name)
    for _, f in ipairs(live.matHomes) do
        if C.matKept(dir .. f, name) then return true end
    end
    return false
end

function live.keepMat(name)
    return require("editor/mage/modules/BuildingArchitect").keep(name)
end

local function needMat(name, keep)
    if tostring(name):find("^mage_tint_") then bareTint(name, keep) end
    local pack = Modules.packMat(name)
    if pack then return storeMat(name, pack, (keep and C.levelDir()) and packCopy(pack) or function() end, keep) end
    local src       = Modules.levelMats[name] or Modules.matSrc(name)
    local here      = C.levelDir()
    local away      = keep and src and here and src:lower():startswith("/levels/") and not src:lower():startswith(here:lower())
    local hex, base = tostring(name):match("^mage_tint_(%x%x%x%x%x%x)_(.+)$")
    local lost      = keep and here and (hex or (not src and Modules.ownMat(name))) and not live.inMap(here .. mr.daeDir, name)
    if scenetree.findObject(name) and not (keep and C.loadedHere(name)) and not away and not lost then return end
    local packed = hex and Modules.packMat(base)
    local from   = hex and (Modules.tintSrc[base] or packed or Modules.levelMats[base] or Modules.matSrc(base) or live.keepMat(base) or wallSrc(base))
    if from then
        local rgb  = {tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255}
        local move = (packed and keep and C.levelDir()) and packCopy(packed) or function() end
        storeMat(base, from, function(def)
            move(def)
            def.name, def.mapTo = name, name
            tinted(def, rgb)
        end, keep)
    elseif src then
        if away and awayKept[here .. name] and scenetree.findObject(name) then return end
        if storeMat(name, src, function() end, keep) and away then awayKept[here .. name] = true end
    elseif Modules.ownMat(name) then
        local e = {{name = name, def = deepcopy(Modules.ownMat(name))}}
        if not keep then return C.loadMaterials(e) end
        if C.levelDir() then C.storeMaterials(C.levelDir() .. mr.daeDir .. matsFile, e) end
    end
end

local function matSource(name)
    local own = shapeDir .. "objects/" .. name .. "/main.materials.json"
    local d   = C.readJson(own)
    if d and type(d[name]) == "table" then return own end
    local known = Modules.tintSrc[name] or Modules.levelMats[name] or plainSrc[name] or Modules.matSrc(name)
    if known then return known end
    if not srcIndex then
        srcIndex = {}
        for _, f in ipairs(FS:findFiles(shapeDir, "*.materials.json", -1, true, false) or {}) do
            local file = tostring(f)
            if file:sub(1, 1) ~= "/" then file = "/" .. file end
            for k, v in pairs(C.readJson(file) or {}) do
                if type(v) == "table" and srcIndex[tostring(k):lower()] == nil then srcIndex[tostring(k):lower()] = file end
            end
        end
    end
    return srcIndex[tostring(name):lower()]
end

local function stagesOf(def)
    return type(def) == "table" and type(def.Stages) == "table" and def.Stages or {}
end

local function usesColor(def)
    for _, st in ipairs(stagesOf(def)) do
        if type(st) == "table" and st.vertColor == true then return true end
    end
    return false
end

local function needsCopy(def, tint)
    for i, st in ipairs(stagesOf(def)) do
        if type(st) == "table" and (st.instanceDiffuse == true or (i > 1 and C.secondUv(st)) or (tint and st.vertColor == true)) then return true end
    end
    return false
end

local function previewFix(def, tint)
    local stages = stagesOf(def)
    local cut    = #stages + 1
    for i = 2, #stages do
        if cut > #stages and type(stages[i]) == "table" and C.secondUv(stages[i]) then cut = i end
    end
    for i = cut, #stages do stages[i] = {} end
    if cut <= #stages then def.activeLayers = math.min(tonumber(def.activeLayers) or (cut - 1), cut - 1) end
    for _, st in ipairs(stages) do
        if type(st) == "table" then
            st.instanceDiffuse = nil
            if tint and st.vertColor == true then
                scaleColor(st, tint)
                st.vertColor = nil
            end
        end
    end
end

local function dropOld()
    local levelPath = C.levelDir()
    if not levelPath or oldDropped == levelPath then return end
    oldDropped = levelPath
    local file = levelPath .. mr.daeDir .. matsFile
    local cur  = C.readJson(file)
    local any  = false
    for k in pairs(cur or {}) do
        if type(k) == "string" and k:find("^mage_vc_") then cur[k], any = nil, true end
    end
    if any then C.writeJson(file, cur) end
end

local function previewMat(sm)
    if not sm.material then return nil end
    local name = sm.material
    local hex  = sm.tint and string.format("%02x%02x%02x", round(sm.tint[1] * 255), round(sm.tint[2] * 255), round(sm.tint[3] * 255))
    local memo = name .. "|" .. (hex or "")
    needMat(name)
    if copyOf[memo] and (copyOf[memo] == name or scenetree.findObject(copyOf[memo])) then return copyOf[memo] end
    local src  = matSource(name)
    local def  = src and C.matDef(C.readJson(src), name)
    local tint = hex and usesColor(def) and sm.tint or nil
    local copy = name
    if needsCopy(def, tint) then
        copy = tint and ("mage_pv_" .. hex .. "_" .. name) or ("mage_plain_" .. name)
        dropOld()
        if not scenetree.findObject(copy) and not storeMat(name, src, function(d)
            d.name, d.mapTo = copy, copy
            previewFix(d, tint)
        end) then copy = name end
    end
    copyOf[memo] = copy
    return copy
end

local function plainMat(name)
    return previewMat({material = name})
end

local function hasOverlay(def)
    for _, st in ipairs(stagesOf(def)) do
        if type(st) == "table" and type(st.overlayMap) == "string" and st.overlayMap ~= "" then return true end
    end
    return false
end

M.packLoaded = {}
M.texDir     = "pack_textures/"
M.forgetCopies = function() packCopies = {} end

function M.packLoad(name)
    local src = Modules.packMat(name)
    local key = tostring(C.levelDir()) .. "|" .. tostring(name)
    if not src or M.packLoaded[key] then return end
    M.packLoaded[key] = true
    storeMat(name, src, function() end, false, true)
end

local function wallMat(sm, keep)
    local name = sm.material
    if not name then return sm end
    if not keep then M.packLoad(name) end
    if type(name) == "string" and name:find("^mage_tint_") then
        needMat(name, keep)
        return sm
    end
    local memo = keep and wallKept or wallCopy
    local copy = memo[name]
    if copy and not scenetree.findObject(copy) then copy = nil end
    local own = keep and live.keepMat(name) or nil
    if copy == nil then
        copy       = false
        local pack = keep and Modules.packMat(name)
        local src  = pack or own or wallSrc(name)
        local def  = src and C.matAt(src, name)
        local move = (pack and C.levelDir()) and packCopy(pack) or function() end
        if hasOverlay(def) then
            local nm = "mage_pvo_" .. name
            if (not keep and scenetree.findObject(nm)) or storeMat(name, src, function(d)
                d.name, d.mapTo = nm, nm
                for _, st in ipairs(stagesOf(d)) do
                    if type(st) == "table" then st.overlayMap = nil end
                end
                move(d)
            end, keep) then copy = nm end
        elseif pack then
            needMat(name, true)
        end
        memo[name] = copy
    end
    if not copy then return sm end
    local out    = shallowcopy(sm)
    out.material = copy
    return out
end

local function keptWalls(meshes)
    local out = {}
    for i, sm in ipairs(meshes) do
        local plain = sm.module or Modules.ownMat(sm.material) or tostring(sm.material):find("^mage_tint_")
        out[i]      = plain and sm or wallMat(sm, true)
    end
    return out
end

local function showRest(cell, area, keys)
    local at     = area:getPosition()
    local ox, oy = at.x, at.y
    local file   = tostring(area:getField("shapeName", 0) or "")
    local text   = readFile(file) or readFile("/" .. file)
    if not text then return end
    for _, k in ipairs(keys) do
        for _, tail in ipairs({"_M", "_modules_M", "_modules_uv_M"}) do
            text = text:gsub('<node id="' .. ("mage_" .. k .. tail):gsub("%p", "%%%0") .. '".-</node>', "")
        end
    end
    local plain = {}
    for _, sm in ipairs(Collada.read(text) or {}) do
        local verts = {}
        for i, v in ipairs(sm.verts) do verts[i] = vec3(v.x + ox, v.y + oy, v.z) end
        plain[#plain + 1] = {verts = verts, normals = sm.normals, uvs = sm.uvs, faces = sm.faces, material = plainMat(sm.material)}
    end
    hideRoadOnce(area:getID())
    restOf[cell] = true
    local old = restMesh[cell]
    local fp  = stamp(plain)
    if old and old.fp == fp and previewMeshes[old.name] then return end
    if old then dropMesh(old.name) end
    restMesh[cell] = nil
    if #plain == 0 then return end
    meshCtr    = meshCtr + 1
    local name = meshPrefix .. "rest_" .. cell .. "_" .. tostring(meshCtr)
    previewMeshes[name] = newMesh(name, plain)
    restMesh[cell]      = {name = name, fp = fp}
end

local function hideStatics(paths, idx)
    local count, need = {}, {}
    local cells, have = {}, nil
    local keys        = {}
    for _, road in ipairs(paths) do
        if road.building then
            count[road.building] = (count[road.building] or 0) + 1
            need[road.building]  = road.floors
        else
            local cell = mr.cellOf(road)
            if cell then
                cells[cell] = (cells[cell] or 0) + 1
                keys[cell]  = keys[cell] or {}
                table.insert(keys[cell], mr.daeName(road.persistentId or road.name or road.id))
            end
        end
    end
    for key, n in pairs(count) do
        local o = n >= need[key] and scenetree.findObject(mr.daePrefix .. mr.buildingCell(key))
        if o then hideRoadOnce(o:getID()) end
    end
    for cell, n in pairs(cells) do
        local names = {cell}
        for _, nm in ipairs(mr.piecesOf(cell, idx)) do names[#names + 1] = nm end
        for _, nm in ipairs(names) do
            local o = scenetree.findObject(mr.daePrefix .. nm)
            if o then
                have = have or areaUnits(idx)
                if have[cell] and n >= have[cell] then hideRoadOnce(o:getID()) elseif not restOf[nm] then showRest(nm, o, keys[cell]) end
            end
        end
    end
end

function skel.has(road)
    for _, sid in ipairs(road.srcIds or {road.id}) do
        if skel.ids[sid] then return true end
    end
    return false
end

local function buildOne(road, overlapPlan, overlapCache)
    if skel.has(road) then
        dropGroups(road.id)
        return true
    end
    local base
    if road.source == "meshroad" and not road.building and #(road.srcIds or {road.id}) == 1 then
        base = {points = {}, ups = {}, sig = roadSignature(road), own = roadSignature(setmetatable({jointSig = false}, {__index = road})), light = road.light}
        for i, q in ipairs(road.points) do base.points[i] = vec3(q) end
        for i, q in ipairs(road.ups or {}) do base.ups[i] = vec3(q) end
    end
    local fk   = live.finalKey(road, overlapPlan)
    local mine = fk and live.walks[road.id]
    local fin  = mine and mine[1] and mine[1].final
    local meshes, err
    if fin and fin.key == fk then
        meshes, err = fin.meshes, fin.err
    else
        meshes, err = O.build(road, overlapPlan, shownUnit, overlapCache)
        mine        = fk and live.walks[road.id]
        if meshes and mine and mine[1] then mine[1].final = {key = fk, meshes = meshes, err = err} end
    end
    if not meshes then return false, err end

    local src = road.srcIds or {road.id}
    if #meshes == 0 then
        dropGroups(road.id)
        for _, sid in ipairs(src) do hideRoadOnce(sid) end
        return true
    end
    local parts, order = {}, {}
    for _, sm in ipairs(meshes) do
        if Modules.ownMat(sm.material) then needMat(sm.material) end
        local key = (sm.kind ~= "collision" and not sm.spot) and partOf(sm) or nil
        if key and not parts[key] then
            parts[key]        = {}
            order[#order + 1] = key
        end
        if key then
            local l   = parts[key]
            l[#l + 1] = sm.module and {verts = sm.verts, normals = sm.normals, uvs = sm.uvs, faces = sm.faces, material = previewMat(sm)} or wallMat(sm)
        end
    end
    local own, now = groupsOf[road.id] or {}, {}
    for _, key in ipairs(order) do
        local old = own[key]
        local fp  = stamp(parts[key])
        if old and old.fp == fp and previewMeshes[old.name] then
            now[key]             = old
            previewSrc[old.name] = src
            live.home(old.name)
        else
            meshCtr    = meshCtr + 1
            local name = meshPrefix .. tostring(meshCtr) .. "_" .. key .. "_" .. tostring(road.id)
            previewMeshes[name] = newMesh(name, parts[key])
            previewSrc[name]    = src
            now[key]            = {name = name, fp = fp}
            if old then dropMesh(old.name) end
        end
    end
    for key, old in pairs(own) do
        if not now[key] then dropMesh(old.name) end
    end
    groupsOf[road.id]    = now
    builtMeshes[road.id] = meshes
    live.built[road.id]  = base
    if not road.light then live.need[road.id] = nil end
    for _, sid in ipairs(src) do hideRoadOnce(sid) end
    return true
end

local function pickSources(ids)
    local out, seen, hit = {}, {}, false
    for _, id in ipairs(ids) do
        local obj  = not Store.isGhost(id) and Store.find(id)
        local srcs = obj and previewSrc[obj:getName()] or nil
        hit        = hit or srcs ~= nil
        for _, sid in ipairs(srcs or {id}) do
            if not seen[sid] then
                seen[sid]     = true
                out[#out + 1] = sid
            end
        end
    end
    if not hit then return nil end
    local cls = nil
    for i, sid in ipairs(out) do
        local o = Store.find(sid)
        local c = o and o:getClassName()
        if i > 1 and c ~= cls then return out, nil end
        cls = c
    end
    return out, cls
end

local function chainOf(sel, candidates)
    local tol, ends = S.paths.loopTol, {}
    for _, id in ipairs(candidates) do
        local o = Store.find(id)
        if o and o:getClassName() == "MeshRoad" and o:getNodeCount() >= 2 then
            local a, b = o:getNodePosition(0), o:getNodePosition(o:getNodeCount() - 1)
            ends[id]   = {vec3(a.x, a.y, a.z), vec3(b.x, b.y, b.z)}
        end
    end
    local out, seen, queue = {}, {}, {}
    for _, id in ipairs(sel) do
        seen[id]      = true
        out[#out + 1] = id
        if ends[id] then queue[#queue + 1] = id end
    end
    while #queue > 0 do
        local e = ends[table.remove(queue)]
        for oid, f in pairs(ends) do
            if not seen[oid] then
                for _, p in ipairs(e) do
                    for _, q in ipairs(f) do
                        if not seen[oid] and (p - q):length() < tol then
                            seen[oid] = true
                            out[#out + 1] = oid
                            queue[#queue + 1] = oid
                        end
                    end
                end
            end
        end
    end
    table.sort(out)
    return out
end

-- =============================================================================
-- RENDER
-- =============================================================================

local endsOf = {round = "auto", flat = "flat"}

function live.squareEnds(paths)
    local T = require("editor/mage/modules/Structs")
    for _, rd in ipairs(paths) do
        local pts = rd.points
        local n   = #pts
        if n >= 2 and not rd.closed and rd.cap ~= "flat" then
            local own  = rd.cap or endsOf[rd.props and rd.props.ends] or false
            local caps = rd.capEnds or {own, own}
            local a, b = caps[1], caps[2]
            local function flat(cap, i, k)
                local dir = C.flat(pts[i] - pts[k])
                if cap == "round" or cap == "flat" then return cap end
                if dir:length() > 1e-6 and T.meets(pts[i], dir:normalized(), rd.widths[i] / 2.0) then return "flat" end
                return cap == "auto" and "round" or cap
            end
            a, b = flat(a, 1, 2), flat(b, n, n - 1)
            if (a or b) and not (rd.cap and a == rd.cap and b == rd.cap) then rd.capEnds = {a, b} end
        end
    end
end

local function collectUnits(ids, onRead, tick)
    local roads, skipped = {}, 0
    for k, id in ipairs(ids) do
        local road = readRoad(id)
        if road then roads[#roads + 1] = road else skipped = skipped + 1 end
        if tick then tick() end
    end

    table.sort(roads, function(a, b)
        local ia, ib = tonumber(a.id), tonumber(b.id)
        if ia and ib and ia ~= ib then return ia < ib end
        return tostring(a.persistentId or a.name or a.id)
                  < tostring(b.persistentId or b.name or b.id)
    end)

    if onRead then onRead(roads) end

    local meshRoads, decals = {}, {}
    for _, rd in ipairs(roads) do
        if rd.source == "meshroad" then meshRoads[#meshRoads + 1] = rd
        else decals[#decals + 1] = rd end
    end
    meshRoads = Chain.join(meshRoads, features)

    local islands, rest = extractIslands(decals)

    local paths = mergeJunctions(rest)
    markJoinedEnds(paths)
    live.squareEnds(paths)
    local hairpins, hairPairs = flushHairpinTips(paths)

    local unions = 0
    if hairpin.union and hairPairs and #hairPairs > 0 then
        local consumed, made = {}, {}
        for _, pr in ipairs(hairPairs) do
            local rdI, eI, rdJ, eJ, tip = pr[1], pr[2], pr[3], pr[4], pr[5]
            local ring                  = hairpinUnionRing(rdI, eI, rdJ, eJ, tip)
            if ring then
                consumed[rdI] = true
                consumed[rdJ] = true
                local srcIds  = {}
                for _, r in ipairs({rdI, rdJ}) do
                    for _, sid in ipairs(r.srcIds or {r.id}) do srcIds[#srcIds + 1] = sid end
                end
                made[#made + 1] = {
                    id          = rdI.id, name = rdI.name, persistentId = rdI.persistentId, seed = rdI.seed,
                    srcIds      = srcIds, ring = ring,
                    area        = math.abs(signedArea2D(ring)), parts = 2,
                    curb        = rdI.curb, walk = rdI.walk, profile = rdI.profile, curbDims = rdI.curbDims,
                    overObjects = rdI.overObjects or rdJ.overObjects,
                    overSurface = rdI.overSurface or rdJ.overSurface,
                    isIsland    = true,
                }
                unions = unions + 1
            end
        end
        if unions > 0 then
            local kept = {}
            for _, r in ipairs(paths) do
                if not consumed[r] then kept[#kept + 1] = r end
            end
            for _, r in ipairs(made) do kept[#kept + 1] = r end
            paths = kept
        end
    end

    for _, isl in ipairs(islands) do paths[#paths + 1] = isl end
    for _, mr in ipairs(meshRoads) do paths[#paths + 1] = mr end
    return {
        paths     = paths,
        roads     = roads,
        skipped   = skipped,
        meshRoads = meshRoads,
        islands   = islands,
        hairpins  = hairpins,
        unions    = unions,
    }
end

local function pathIds(road)
    return road.srcIds or {road.id}
end

local function pathsKey(paths)
    local parts = {}
    for i, road in ipairs(paths) do parts[i] = table.concat(pathIds(road), "+") end
    return table.concat(parts, ",")
end

local function rebuildSet(paths, plan, dirty)
    local redo, ids = {}, {}
    for _, road in ipairs(paths) do
        for _, sid in ipairs(pathIds(road)) do
            if dirty[sid] then redo[road] = true end
        end
    end
    for _, road in ipairs(paths) do
        if redo[road] then
            ids[road.id] = true
            for _, nb in ipairs(plan.neighbors[road] or {}) do ids[nb.id] = true end
        end
    end
    for _, road in ipairs(paths) do
        for nid in pairs(lastNb[road.id] or {}) do
            if ids[nid] then ids[road.id] = true end
        end
    end
    for _, road in ipairs(paths) do
        if ids[road.id] then redo[road] = true end
    end
    return redo
end

local function keepNeighbors(paths, plan)
    lastNb = {}
    for _, road in ipairs(paths) do
        local set = {}
        for _, nb in ipairs(plan.neighbors[road] or {}) do set[nb.id] = true end
        lastNb[road.id] = set
    end
end

local function wholeUnits(ids, idx)
    if not idx then return ids end
    local mine, want = {}, {}
    for _, id in ipairs(ids) do
        local obj = Store.find(id)
        if obj then mine[identOf(obj)] = true end
    end
    for _, u in pairs(idx.units) do
        local src = u.src or {}
        local hit = false
        for _, p in ipairs(src) do hit = hit or mine[p] == true end
        for _, p in ipairs(hit and src or {}) do
            if not mine[p] then want[p] = true end
        end
    end
    if next(want) == nil then return ids end
    local out = {}
    for i, id in ipairs(ids) do out[i] = id end
    for _, cls in ipairs({"MeshRoad", "DecalRoad"}) do
        for _, nm in ipairs(scenetree.findClassObjects(cls) or {}) do
            local obj = scenetree.findObject(nm)
            local key = obj and identOf(obj)
            if key and want[key] then
                want[key]     = nil
                out[#out + 1] = obj:getID()
            end
        end
    end
    return out
end

function unbuilt.close(id)
    local obj = Store.find(id)
    if not (obj and core_camera) or obj:getNodeCount() == 0 then return false end
    local p, c = obj:getNodePosition(0), core_camera.getPosition()
    return (vec3(p.x, p.y, p.z) - vec3(c.x, c.y, c.z)):length() <= unbuilt.near
end

function unbuilt.keep(ids)
    if not (unbuilt.on and next(unbuilt.ids)) then return ids end
    local out, seen = {}, {}
    local function add(id)
        if seen[id] then return end
        seen[id]      = true
        out[#out + 1] = id
    end
    for _, id in ipairs(ids) do add(id) end
    for id, why in pairs(unbuilt.ids) do
        local road = Store.find(id) and readRoad(id)
        if not road or (why == "changed" and live.shownSig(road) == unbuilt.base[id]) then
            unbuilt.ids[id] = nil
        elseif not seen[id] and unbuilt.close(id) then
            for _, w in ipairs(unbuilt.whole and unbuilt.whole(id) or {id}) do add(w) end
        end
    end
    return out
end

function unbuilt.mark(paths, idx)
    unbuilt.on  = true
    local known = {}
    for _, u in pairs(idx and idx.units or {}) do
        for _, s in ipairs(u.src or {}) do known[s] = true end
    end
    for _, road in ipairs(paths) do
        for _, sid in ipairs(road.srcIds or {road.id}) do
            if not known[M.identOf(sid)] and (idx or (unbuilt.whole and unbuilt.whole(sid))) then unbuilt.ids[sid] = "new" end
        end
    end
end

local function renderSelection(idsIn, dirty)
    local exact = C.bgIn("exact")
    if not exact then C.bgDrop("exact") end
    if not dirty then beginSweep() end
    if not G.getStyleCfg() then loadStyles() end
    if not G.getStyleCfg() then
        endSweep()
        lastStatus = tostring(G.getStyleErr())
        return lastStatus
    end

    local ids = idsIn or selectedIds()
    if not dirty and unbuilt.on then
        for id, sig in pairs(rendered) do
            if unbuilt.base[id] and unbuilt.base[id] ~= sig then unbuilt.ids[id] = unbuilt.ids[id] or "changed" end
        end
    end
    ids = unbuilt.keep(ids)
    if next(skel.ids) then
        local seen = {}
        for _, id in ipairs(ids) do seen[id] = true end
        for id in pairs(skel.ids) do
            if not Store.find(id) then skel.ids[id] = nil elseif not seen[id] then ids[#ids + 1] = id end
        end
    end
    if #ids == 0 then
        endSweep()
        lastStatus = "nothing selected"
        return lastStatus
    end
    local idx = mr.readIndex(editor.getLevelPath())
    if not dirty then ids = wholeUnits(ids, idx) end

    local u = collectUnits(ids, function(roads)
        if dirty then
            for _, rd in ipairs(roads) do
                if dirty[rd.id] or not rendered[rd.id] then
                    rendered[rd.id] = live.shownSig(rd)
                    unbuilt.base[rd.id] = unbuilt.base[rd.id] or rendered[rd.id]
                    if unbuilt.on and unbuilt.base[rd.id] ~= rendered[rd.id] then unbuilt.ids[rd.id] = unbuilt.ids[rd.id] or "changed" end
                    renderNo = renderNo + 1
                    pendingSince[rd.id], pendingSig[rd.id] = nil, nil
                end
            end
            return
        end
        rendered                 = {}
        renderNo                 = renderNo + 1
        pendingSince, pendingSig = {}, {}
        for _, rd in ipairs(roads) do
            rendered[rd.id]     = live.shownSig(rd)
            unbuilt.base[rd.id] = unbuilt.base[rd.id] or rendered[rd.id]
        end
    end)
    local skipped, paths     = u.skipped, u.paths
    local meshRoads, islands = u.meshRoads, u.islands
    unbuilt.mark(paths, idx)
    local hairpins, unions = u.hairpins, u.unions

    local key = pathsKey(paths)
    if dirty and key ~= lastPaths then return renderSelection(ids) end
    lastPaths = key
    if sweep then
        for _, road in ipairs(paths) do sweep.keep[road.id] = true end
    end

    local built, merges = 0, 0
    local overlapPlan   = O.plan(paths)
    local overlapCache  = {}
    local redo          = dirty and rebuildSet(paths, overlapPlan, dirty)
    local later         = {}
    local function watched(road)
        for _, sid in ipairs(road.srcIds or {road.id}) do
            if watch[sid] then return true end
        end
        return false
    end
    keepNeighbors(paths, overlapPlan)
    for _, road in ipairs(paths) do
        if road.merged and road.merged > 1 then merges = merges + 1 end
        if redo and not redo[road] then
            built = built + 1
        elseif watch and not dirty and not watched(road) then
            later[#later + 1] = road
        elseif dirty and not exact and road.jointLinks and road.source == "meshroad" and not road.building and #pathIds(road) == 1 then
            local base = live.built[road.id]
            if dirty[road.id] and not skel.has(road) and not (base and base.light and base.own == roadSignature(setmetatable({jointSig = false}, {__index = road}))) then
                road.light = true
                buildOne(road, nil, {})
            end
            live.need[road.id] = true
            built              = built + 1
        else
            local ok, err = buildOne(road, overlapPlan, overlapCache)
            if ok then
                built = built + 1
            else
                skipped = skipped + 1
                if err then lastStatus = err end
            end
        end
    end
    if not exact then live.exact() end
    if not dirty and tableSize(live.walks) > live.walkCap then
        for id in pairs(live.walks) do
            if not rendered[id] then live.walks[id] = nil end
        end
    end
    if #later > 0 then
        queue = {list = later, plan = overlapPlan, cache = overlapCache, paths = paths}
    elseif queue.list then
        queue.paths = paths
    else
        hideStatics(paths, idx)
        endSweep()
    end

    if built > liveMaxRoads and liveEnabled and not follow then
        liveEnabled = false
        lastStatus  = tr("rendered %d - auto refresh turned off above %d roads",
                        built, liveMaxRoads)
    else
        local parts = {}
        parts[#parts + 1] = (built == 1) and tr("rendered 1 path")
                                                                            or tr("rendered %d paths", built)
        if #meshRoads > 0 then
            parts[#parts + 1] = tr("%d MeshRoad", #meshRoads)
        end
        if merges > 0 then
            parts[#parts + 1] = tr("%d merged at junctions", merges)
        end
        if #islands > 0 then
            parts[#parts + 1] = (#islands == 1) and tr("1 island")
                                                                                      or tr("%d islands", #islands)
        end
        if hairpins > 0 then
            local filled = (unions > 0) and tr(" (%d filled)", unions) or ""
            parts[#parts + 1] = ((hairpins == 1) and tr("1 V-end joined")
                                                  or tr("%d V-ends joined", hairpins)) .. filled
        end
        if skipped > 0 then
            parts[#parts + 1] = tr("%d skipped", skipped)
        end
        if #later > 0 then
            parts[#parts + 1] = tr("%d more of the area on the way", #later)
        end
        lastStatus = table.concat(parts, ", ")
    end
    return lastStatus
end

unbuilt.render = renderSelection

local placeObjs = {}
local placeData = nil
local placePose = nil
local placeStep = 0.02
local placeTurn = 1e-3
local placeEdge = 0.1

local placeOld = {}

local function placeFlush(all)
    local keep = {}
    for _, r in ipairs(placeOld) do
        if all or r.at <= frameNo then r.o:delete() else keep[#keep + 1] = r end
    end
    placeOld = keep
end

local function placeDrop()
    for _, o in ipairs(placeObjs) do placeOld[#placeOld + 1] = {o = o, at = frameNo + retireLag} end
    placeObjs = {}
end

local function placeClear()
    local had = #placeObjs + #placeOld > 0
    placeDrop()
    placeFlush(true)
    placeData, placePose = nil, nil
    if had then C.collide() end
end

local function placeHit(q)
    local p, b = placePose, placeData and placeData.box
    if not (p and b and #placeObjs > 0) then return false end
    local c, s   = math.cos(p.yaw), math.sin(p.yaw)
    local dx, dy = q.x - p.x, q.y - p.y
    local lx, ly = dx * c + dy * s, -dx * s + dy * c
    local lz     = q.z - p.z
    return lx > b[1] - placeEdge and lx < b[4] + placeEdge and ly > b[2] - placeEdge and ly < b[5] + placeEdge and lz > b[3] + placeEdge and lz < b[6] + placeEdge
end

local function placeShow(ids, floor)
    placeClear()
    if not G.getStyleCfg() then loadStyles() end
    local parts, order = {}, {}
    for _, road in ipairs(collectUnits(ids).paths) do
        road.noFoot = true
        for _, sm in ipairs(buildUnit(road) or {}) do
            if Modules.ownMat(sm.material) then needMat(sm.material) end
            local key = (sm.kind ~= "collision" and not sm.spot) and partOf(sm) or nil
            if key and not parts[key] then
                parts[key]        = {}
                order[#order + 1] = key
            end
            if key then
                local l   = parts[key]
                l[#l + 1] = sm.module and {verts = sm.verts, normals = sm.normals, uvs = sm.uvs, uvs2 = sm.uvs2, faces = sm.faces, material = previewMat(sm)} or wallMat(sm)
            end
        end
    end
    if #order == 0 then return false end
    local b = {math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge}
    for _, key in ipairs(order) do
        for _, sm in ipairs(parts[key]) do
            for _, v in ipairs(sm.verts) do
                b[1], b[2], b[3] = math.min(b[1], v.x), math.min(b[2], v.y), math.min(b[3], v.z)
                b[4], b[5], b[6] = math.max(b[4], v.x), math.max(b[5], v.y), math.max(b[6], v.z)
            end
        end
    end
    b[3]      = floor
    placeData = {parts = parts, order = order, box = b}
    return true
end

local function placeMove(x, y, z, yaw)
    if not placeData then return end
    local p = placePose
    if p and #placeObjs > 0 and math.abs(p.x - x) < placeStep and math.abs(p.y - y) < placeStep and math.abs(p.z - z) < placeStep and math.abs(p.yaw - yaw) < placeTurn then return end
    placePose = {x = x, y = y, z = z, yaw = yaw}
    if #placeObjs == 0 then
        for _, key in ipairs(placeData.order) do
            meshCtr = meshCtr + 1
            local o = createObject('ProceduralMesh')
            o:setPosition(vec3(0, 0, 0))
            o.canSave = false
            o:registerObject(placeName .. tostring(meshCtr) .. "_" .. key)
            scenetree.MissionGroup:add(o.obj)
            o:createMesh({placeData.parts[key]})
            placeObjs[#placeObjs + 1] = o
        end
    end
    local mtx = mr.matrixOf(vec3(x, y, z), vec3(-math.sin(yaw), math.cos(yaw), 0))
    for _, o in ipairs(placeObjs) do o:setTransform(mtx) end
end

local function placeHide()
    placeDrop()
    placePose = nil
end

local function touched(a, b)
    local out = {}
    for _, t in ipairs({a, b}) do
        for id in pairs(t) do
            if rendered[id] ~= nil then out[id] = true end
        end
    end
    return out
end

local function tryFields(map, show)
    local before = trying
    trying       = map or {}
    local ids    = tableKeys(rendered)
    local all    = {}
    for i, id in ipairs(ids) do all[i] = id end
    for _, id in ipairs(show or {}) do
        if rendered[id] == nil and not tryAsked[id] then
            all[#all + 1] = id
            tryAsked[id]  = true
        end
    end
    if #all > #ids then
        tryBack = tryBack or ids
        renderSelection(all)
        return
    end
    local changed = touched(before, trying)
    if next(changed) then renderSelection(ids, changed) end
end

local function idsKey(ids)
    local list = {}
    for i, id in ipairs(ids) do list[i] = tostring(id) end
    table.sort(list)
    return table.concat(list, ",")
end

local function renderFollowed()
    local ids = follow()
    followKey = idsKey(ids)
    followIds = ids
    return renderSelection(ids)
end

local function rerender()
    if follow then return renderFollowed() end
    local ids = tableKeys(rendered)
    if #ids > 0 then renderSelection(ids) end
end

local function pruneGone()
    local lost = {}
    for id, gs in pairs(groupsOf) do
        for _, g in pairs(gs) do
            if previewMeshes[g.name] and not scenetree.findObject(g.name) then
                previewMeshes[g.name], previewSrc[g.name] = nil, nil
                builtMeshes[id]                           = nil
                lost[#lost + 1]                           = id
            end
        end
    end
    for _, id in ipairs(tableKeys(groupsOf)) do
        if not Store.find(id) then dropGroups(id) end
    end
    table.sort(lost)
    local alive, gone = {}, false
    for id in pairs(rendered) do
        if Store.find(id) then alive[#alive + 1] = id else gone = true end
    end
    if not gone then return false, lost end
    if #alive == 0 then
        follow, followKey, followIds, watch = nil, nil, nil, nil
        clearPreview()
    else
        renderSelection(alive)
    end
    return true, lost
end

local function tryEnd(later)
    if next(trying) == nil and not tryBack then return false end
    local was, back = trying, tryBack
    trying, tryBack = {}, nil
    tryAsked        = {}
    if back then
        if #back == 0 then clearPreview() else renderSelection(back) end
        return false
    end
    if later then return true end
    local ids     = tableKeys(rendered)
    local changed = touched(was, {})
    if next(changed) then renderSelection(ids, changed) end
    return false
end

local function buildQueued()
    local q = queue.list
    if not q then return end
    local t0 = os.clock()
    while #q > 0 do
        buildOne(table.remove(q, 1), queue.plan, queue.cache)
        if os.clock() - t0 > stepBudget then break end
    end
    if #q == 0 then
        hideStatics(queue.paths, mr.readIndex(editor.getLevelPath()))
        queue = {}
        endSweep()
    end
end

local function quickKey(was)
    local h, strs, same = 0.0, {}, was ~= nil
    for id in pairs(rendered) do
        if not watch or watch[id] then
            local obj = Store.find(id)
            if not obj then return nil end
            local n    = obj:getNodeCount()
            local deep = obj:getClassName() == "MeshRoad"
            h          = h + id * 0.37 + n * 7919.0
            for i = 0, n - 1 do
                local p = obj:getNodePosition(i)
                h       = h + (p.x * 1.1 + p.y * 1.3 + p.z * 1.7) * (i + 1) + obj:getNodeWidth(i) * 2.3
                if deep then h = h + obj:getNodeDepth(i) * 3.1 end
            end
            local list, old = {}, was and was[id]
            for k, f in ipairs(gateFields) do
                list[k] = dynValue(obj, axisField(f)) or ""
                if not old or old[k] ~= list[k] then same = false end
            end
            strs[id] = list
        end
    end
    return h, strs, same
end

function live.alone(id)
    local gs = groupsOf[id]
    if not gs or next(gs) == nil then return false end
    for _, g in pairs(gs) do
        local src = previewSrc[g.name]
        if not (src and #src == 1 and src[1] == id) then return false end
    end
    return true
end

function live.rigid(id, cur)
    local base = live.built[id]
    local a, b = base and base.points, cur.points
    if not a or #a ~= #b or #a < 2 then return nil end
    local k, far = 1, 0.0
    for i = 2, #a do
        local d = C.flat(a[i] - a[1]):length()
        if d > far then k, far = i, d end
    end
    if far < 0.01 then return nil end
    local da, db = a[k] - a[1], b[k] - b[1]
    local yaw    = math.atan2(db.y, db.x) - math.atan2(da.y, da.x)
    local c, s   = math.cos(yaw), math.sin(yaw)
    local function turn(v) return vec3(c * v.x - s * v.y, s * v.x + c * v.y, v.z) end
    local t = b[1] - turn(a[1])
    for i = 1, #a do
        if (turn(a[i]) + t - b[i]):length() > 1e-3 then return nil end
        local ua, ub = base.ups[i], cur.ups and cur.ups[i]
        if ua and ub and (turn(ua) - ub):length() > 1e-3 then return nil end
    end
    if roadSignature(setmetatable({points = a, ups = cur.ups and base.ups}, {__index = cur})) ~= base.sig then return nil end
    return mr.matrixOf(t, vec3(-s, c, 0))
end

function live.exact()
    for id in pairs(live.need) do
        if not rendered[id] or skel.ids[id] then live.need[id] = nil end
    end
    if next(live.need) == nil or C.bgBusy("exact") or ui_imgui.IsMouseDown(0) then return end
    C.bgAdd("exact", function()
        local dirty = {}
        for id in pairs(live.need) do dirty[id] = true end
        renderSelection(follow and follow() or tableKeys(rendered), dirty)
        for id in pairs(dirty) do live.need[id] = nil end
    end)
end

function live.drag(moving)
    C.bgDrop("exact")
    local t0 = os.clock()
    if t0 < live.nextAt then return end
    local n = 0
    for _, id in ipairs(tableKeysSorted(moving)) do
        local mtx  = live.rigid(id, moving[id])
        local base = live.built[id]
        if mtx then
            for _, g in pairs(groupsOf[id]) do
                previewMeshes[g.name]:setTransform(mtx)
                live.moved[g.name] = true
            end
        elseif n < live.most and not (base and base.own == roadSignature(setmetatable({jointSig = false}, {__index = moving[id]}))) then
            for _, road in ipairs(collectUnits({id}).paths) do
                if road.id == id and #pathIds(road) == 1 then
                    road.light = true
                    buildOne(road, nil, {})
                    n = n + 1
                end
            end
        end
    end
    local dt    = os.clock() - t0
    live.nextAt = (dt > live.budget) and os.clock() + dt * live.slow or -math.huge
end

local function refreshLive()
    frameNo = frameNo + 1
    flushRetired(false)
    placeFlush(false)
    buildQueued()
    live.exact()
    if not liveEnabled then return end
    if follow then
        local ids = follow()
        if ids ~= followIds and idsKey(ids) ~= followKey then
            renderFollowed()
            return
        end
    end
    local held = ui_imgui.IsMouseDown(0)
    if live.held and not held then hurry = true end
    live.held  = held
    local tick = os.clock()
    if tick - polledAt < live.poll and not hurry and not held then return end
    local soon  = hurry
    hurry       = false
    local since = (polledAt > -math.huge) and polledAt or tick
    polledAt    = tick
    if next(rendered) == nil then return end

    local count = tableSize(rendered)
    if count > liveMaxRoads and not follow then
        liveEnabled = false
        lastStatus  = "auto refresh turned off - too many roads rendered"
        return
    end

    local quick, strs, same = quickKey(liveGate.strs)
    if quick and same and next(pendingSig) == nil and liveGate.quick == quick and liveGate.world == C.world() and liveGate.seq == Store.changes() and liveGate.trying == trying and liveGate.watch == watch
       and liveGate.frame == renderNo then
        return
    end
    liveGate = {quick = quick, strs = strs, world = C.world(), seq = Store.changes(), trying = trying, watch = watch, frame = renderNo}

    local now         = os.clock()
    local dirty, gone = false, false
    local changed     = {}
    local moving      = {}
    for id, sig in pairs(rendered) do
        if not watch or watch[id] then
            local road = readRoad(id)
            if not road then
                gone = true
            else
                local cur = live.shownSig(road)
                if cur ~= sig then
                    local own = held and road.source == "meshroad" and not road.building and live.alone(id)
                    if pendingSig[id] ~= cur then
                        if own then moving[id] = road end
                        pendingSince[id] = since
                        pendingSig[id]   = cur
                    end
                    if not own and (soon or now - pendingSince[id] >= live.delay) then
                        dirty       = true
                        changed[id] = true
                    end
                else
                    pendingSince[id], pendingSig[id] = nil, nil
                    for _, g in pairs(groupsOf[id] or {}) do live.home(g.name) end
                end
            end
        end
    end

    if gone then
        rerender()
    elseif dirty then
        local ids = follow and follow() or nil
        if not ids then
            ids = tableKeys(rendered)
        end
        renderSelection(ids, changed)
    elseif next(moving) then
        live.drag(moving)
    end
end

-- =============================================================================
-- EVENTS
-- =============================================================================

local function onEditorInspectorFieldChanged(selectedIds_, fieldName)
    if not liveEnabled then return end
    if type(selectedIds_) ~= "table" then return end
    for _, id in ipairs(selectedIds_) do
        if rendered[id] ~= nil and fieldName ~= "material" then
            local ids, changed = tableKeys(rendered), {}
            for _, sid in ipairs(selectedIds_) do
                if rendered[sid] ~= nil then changed[sid] = true end
            end
            renderSelection(ids, changed)
            return
        end
        if fieldName == "material" then
            local ids, seen = {}, {}
            for rid in pairs(rendered) do ids[#ids + 1], seen[rid] = rid, true end
            for _, sid in ipairs(selectedIds()) do
                if not seen[sid] and fieldName == "material" then ids[#ids + 1] = sid end
            end
            renderSelection(ids)
            return
        end
    end
end

local function convertSelection()
    local ids = selectedIds()
    if #ids == 0 then return "nothing selected" end

    local decals, meshes, skipped = {}, {}, 0
    for _, id in ipairs(ids) do
        local obj = Store.find(id)
        local cls = obj and obj:getClassName()
        if cls == "DecalRoad" and C.objField(obj, "material") ~= markerMaterial then
            decals[#decals + 1] = id
        elseif cls == "MeshRoad" and mr.meshRoadIsTextured(obj) then
            meshes[#meshes + 1] = id
        else
            skipped = skipped + 1
        end
    end
    local changed = #decals + #meshes
    C.transaction("MageConvert", function()
        if #decals > 0 then C.setFieldWithUndo(decals, "material", markerMaterial) end
        if #meshes > 0 then
            for _, key in ipairs(meshRoad.materialKeys) do C.setFieldWithUndo(meshes, key, markerMaterial) end
        end
    end)
    editor.setDirty()

    lastStatus = (changed == 1) and tr("warning material applied to 1 road, skipped %d", skipped)
                                 or tr("warning material applied to %d roads, skipped %d", changed, skipped)
    return lastStatus
end

local function beforeSave()
    saveHidden, skel.saved = {}, {}
    for id in pairs(skel.ids) do
        local o = Store.find(id)
        if o and skel.ids[id].was and o.hidden ~= true then
            o.hidden = true
            skel.saved[#skel.saved + 1] = id
        end
    end
    for id, rec in pairs(hiddenRoads) do
        saveHidden[#saveHidden + 1] = id
        unhide(id, rec)
    end
    for id, rec in pairs(sweep and sweep.hidden or {}) do unhide(id, rec) end
    if sweep then sweep.hidden = {} end
    hiddenRoads = {}
end

local function afterSave()
    for _, id in ipairs(saveHidden or {}) do hideRoadOnce(id) end
    for _, id in ipairs(skel.saved or {}) do
        local o = Store.find(id)
        if o then o.hidden = false end
    end
    skel.saved = nil
    saveHidden = nil
end

local function stopFollow()
    follow, followKey, followIds, watch = nil, nil, nil, nil
end

local function onEditorAfterOpenLevel()
    stopFollow()
    live.gone, live.kept, live.walks, live.autoMemo = {}, {}, {}, {}
    M.packLoaded                                    = {}
    skel.ids                                        = {}
    unbuilt.ids, unbuilt.base, unbuilt.on           = {}, {}, false
    clearPreview()
    sweepOrphans()
    loadStyles()
end

local function onClientEndMission()
    stopFollow()
    skel.ids                              = {}
    unbuilt.ids, unbuilt.base, unbuilt.on = {}, {}, false
    clearPreview()
    sweepOrphans()
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.renderSelection = function(ids)
    stopFollow()
    return renderSelection(ids)
end
M.builtAll = function() unbuilt.ids, unbuilt.base, unbuilt.on = {}, {}, false end
M.unbuiltIds = function() return tableKeys(unbuilt.ids) end
M.renderGroup = function(fn, core)
    follow, watch = fn, nil
    if core then
        watch = {}
        for _, id in ipairs(core) do watch[id] = true end
    end
    return renderFollowed()
end
M.busy = function() return queue.list ~= nil end
M.collectUnits = collectUnits
M.readRoad     = readRoad
M.selectedIds  = selectedIds
M.identOf = function(id)
    local obj = Store.find(id)
    return obj and identOf(obj)
end
M.chainOf = chainOf
M.setStack = function(fn) stackOf = fn end

M.setWhole = function(fn) unbuilt.whole = fn end
M.buildUnit = buildUnit
M.shownSig = function(id) return rendered[id] end
M.liveSig     = live.shownSig
M.keptUnit    = keptUnit
M.autoDrops   = autoDrops
M.autoSig     = live.autoSig
M.autoFresh   = live.autoFresh
M.crossList   = crossings
M.autoReach   = math.max(crossReach, parkRule.pad)
M.buildError  = buildError
M.pickSources = pickSources
M.tryFields   = tryFields
M.meshesOf    = meshesOf
M.tryEnd      = tryEnd
M.rerender    = rerender
M.isTrying     = function() return next(trying) ~= nil end
M.settle       = function() C.bgFinish("exact") end
M.clearPreview = function(keepMesh, all)
    stopFollow()
    C.bgDrop("exact")
    live.need    = {}
    unbuilt.hold = all
    clearPreview(keepMesh)
    unbuilt.hold = nil
end
M.meshList = meshList
M.landKind = function(name)
    if name:startswith(placeName) then return "buildings" end
    if not name:startswith(meshPrefix) then return nil end
    if name:startswith(meshPrefix .. "rest_") then return "sidewalks" end
    local obj = previewMeshes[name] and Store.find((previewSrc[name] or {})[1])
    if not obj or dynValue(obj, axisField("building")) then return "buildings" end
    return obj:getClassName() == "DecalRoad" and "sidewalks" or "meshes"
end
M.skelAdd = function(ids)
    for _, id in ipairs(ids) do
        local o   = Store.find(id)
        local rec = hiddenRoads[id] or (sweep and sweep.hidden[id])
        if o and not skel.ids[id] then
            local was = o.hidden == true
            if rec then was = rec.was end
            skel.ids[id] = {was = was}
        end
        hiddenRoads[id] = nil
        if sweep then sweep.hidden[id] = nil end
        if o then o.hidden = false end
    end
end
M.skelClear = function(only)
    local old = skel.ids
    skel.ids  = {}
    if only then
        for id, r in pairs(old) do skel.ids[id] = r end
        old = {}
        for _, id in ipairs(only) do
            old[id], skel.ids[id] = skel.ids[id], nil
        end
    end
    for id, r in pairs(old) do
        local o = Store.find(id)
        if o then o.hidden = r.was end
    end
end
M.skelIds = function() return tableKeys(skel.ids) end
M.isSkel = function(id) return skel.ids[id] ~= nil end
M.isRendered = function(id) return rendered[id] ~= nil end
M.known = function(id)
    if rendered[id] or unbuilt.base[id] then return true end
    local idx = mr.readIndex(editor.getLevelPath())
    local key = idx and M.identOf(id)
    for _, u in pairs(key and idx.units or {}) do
        for _, s in ipairs(u.src or {}) do
            if s == key then return true end
        end
    end
    return false
end
M.isLiveMesh = function(name) return previewMeshes[name] ~= nil end
M.objectAdded = function(id)
    local rec = live.gone[id]
    live.gone[id] = nil
    local o = scenetree.findObjectById(id)
    if not o then return end
    if (o:getName() or ""):find(meshPrefix, 1, true) and not previewMeshes[o:getName()] then
        o:delete()
        C.collide()
        return
    end
    if rec and not hiddenRoads[id] and not skel.ids[id] and (o.hidden == true) == rec.set then o.hidden = rec.was end
end
M.pruneGone        = pruneGone
M.convertSelection = convertSelection
M.loadStyles       = loadStyles
M.refreshLive      = refreshLive
M.soon             = function() hurry = true end
M.isLive           = function() return liveEnabled end
M.placeShow  = placeShow
M.placeMove  = placeMove
M.placeHide  = placeHide
M.placeClear = placeClear
M.placeShown = function() return placeData ~= nil end
M.placeForget = placeClear
M.placeHit    = placeHit
M.setLive = function(v)
    liveEnabled = v and true or false
    if not liveEnabled then pendingSince, pendingSig = {}, {} end
end
M.renderedCount = function()
    return tableSize(rendered)
end
M.liveMaxRoads   = function() return liveMaxRoads end
M.fieldChanged   = onEditorInspectorFieldChanged
M.afterOpenLevel = onEditorAfterOpenLevel
M.needMat        = needMat
M.packCopy       = packCopy
M.axisField      = axisField
M.plainMat       = plainMat
M.keptWalls      = keptWalls
M.endMission     = onClientEndMission
M.beforeSave     = beforeSave
M.afterSave      = afterSave

return M
