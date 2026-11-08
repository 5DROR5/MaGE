-- =============================================================================
-- MaGE - live preview
-- Version: 1.0.3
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
local trying        = {}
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
local crossCache    = {at = -math.huge, list = {}}
local autoOff       = {}
local autoCache     = {}
local parkCache     = {at = -math.huge, ids = {}}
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
local autoLife   = 2.0
local crossMat   = "crossing_white"
local crossReach = 1.5
local parkPad    = 4.0
local fixTol     = 2.0
local fixKeys    = {cross = {"len", "ramp", "depth", "band", "side", "tex", "mid"}, park = {"len", "ramp", "depth", "tex", "mid"}}
local plainSrc   = {italy_plastic = "/art/shapes/garage_and_dealership/Clutter/main.materials.json"}
local shapeDir   = "/art/shapes/"

local liveMaxRoads = 12
local liveDelay    = 0.3
local stepBudget   = 0.025
local pollEvery    = 0.1
local polledAt     = -math.huge
local pendingSince = {}
local pendingSig   = {}
local retireLag    = 2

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
        name         = nameOf(obj) or tostring(id),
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
        curbDims     = (not isMesh) and G.curbDimsOf(dynValue(obj, axisField("curbdims"))) or nil,
        propsStr     = dynValue(obj, axisField("props")),
        dropsStr     = (not isMesh) and dynValue(obj, axisField("drops")) or nil,
        fixStr       = (not isMesh) and dynValue(obj, axisField("dropfix")) or nil,
    }
    if isMesh then
        for _, f in ipairs(features) do
            road[f.key] = mr.flagValue(dynValue(obj, axisField(f.key)))
            if road[f.key] == true then
                road[f.key .. "Dims"] = G.featureOverrides(f, dynValue(obj, axisField(f.key) .. "_dims"))
            end
        end
        local gates = Gate.parse(dynValue(obj, axisField("gates")))
        if #gates > 0 then road.gates = gates end
        road.windows = Window.parse(dynValue(obj, axisField("windows")))
        local pr     = tonumber(dynValue(obj, axisField("priority")))
        if pr and pr > -1.0 + 1e-9 then road.priority = math.min(1.0, pr) end
        local st = stackOf and stackOf(id)
        if st then
            road.profile  = "flat"
            road.noTop    = st.cover
            road.ground   = st.ground
            road.roof     = st.top
            road.under    = st.under
            road.building = st.root
            road.home     = st.home
            road.floors   = st.floors
            road.level    = st.level
            road.covered  = st.covered
            road.cut      = st.cut
            road.walls    = st.walls
            if st.overhang then road.bottom = true elseif st.base then road.bottom = false end
            road.propsStr = nil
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

local function selectedIds()
    return editor.selection.object or {}
end

-- =============================================================================
-- OBJECTS
-- =============================================================================

local function hideRoadOnce(id)
    if hiddenRoads[id] ~= nil then return end
    if sweep and sweep.hidden[id] then
        hiddenRoads[id], sweep.hidden[id] = sweep.hidden[id], nil
        return
    end
    local obj = Store.find(id)
    if not obj then return end
    local was       = (obj.hidden == true)
    hiddenRoads[id] = {was = was, set = true}
    obj.hidden      = true
end

local function unhide(id, rec, keepMesh)
    local obj = Store.find(id)
    if obj and rec and not (keepMesh and obj:getClassName() == "MeshRoad") and (obj.hidden == true) == rec.set then obj.hidden = rec.was end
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

local function dropMesh(name)
    local o = previewMeshes[name]
    previewMeshes[name], previewSrc[name] = nil, nil
    retire(o)
end

local function dropGroups(id)
    for _, g in pairs(groupsOf[id] or {}) do dropMesh(g.name) end
    groupsOf[id], builtMeshes[id] = nil, nil
end

local function areaUnits()
    local idx  = mr.readIndex(editor.getLevelPath())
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
    restOf                                 = {}
    restoreHiddenRoads(keepMesh)
    lastPaths, lastNb        = nil, {}
    rendered                 = {}
    pendingSince, pendingSig = {}, {}
    queue                    = {}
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
    for id, rec in pairs(sweep.hidden) do unhide(id, rec) end
    sweep = nil
end

local function beginSweep()
    endSweep()
    sweep                    = {keep = {}, hidden = hiddenRoads}
    hiddenRoads, restOf      = {}, {}
    lastPaths, lastNb        = nil, {}
    rendered                 = {}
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

local function underSignature(under)
    local parts = {}
    for _, u in ipairs(under or {}) do
        parts[#parts + 1] = string.format("%.3f,%.3f", u.top, u.base)
        for _, p in ipairs(u.poly) do parts[#parts + 1] = string.format("%.3f,%.3f", p.x, p.y) end
    end
    return table.concat(parts, ";")
end

local function touchSignature(road)
    local parts = {}
    for _, f in ipairs({"right", "left", "start", "end"}) do parts[#parts + 1] = tostring(road.covered[f]) end
    parts[#parts + 1] = tostring(road.cut.start) .. "," .. tostring(road.cut["end"])
    for _, f in ipairs({"right", "left"}) do
        for _, c in ipairs(road.cut[f]) do parts[#parts + 1] = string.format("%.3f,%.3f", c[1], c[2]) end
        parts[#parts + 1] = "/"
    end
    for _, f in ipairs({"right", "left", "start", "end"}) do
        for _, c in ipairs(road.walls[f]) do parts[#parts + 1] = string.format("%.3f,%.3f", c[1], c[2]) end
        parts[#parts + 1] = "/"
    end
    return table.concat(parts, ";")
end

local function roadSignature(road)
    local parts = {tostring(#road.points), tostring(road.source),
                   tostring(road.curb), tostring(road.walk),
                   tostring(road.wall), tostring(road.roll),
                   tostring(road.bottom), tostring(road.ends),
                   tostring(road.profile), tostring(road.overObjects), tostring(road.overSurface), tostring(road.noTop),
                   tostring(road.ground), tostring(road.roof), underSignature(road.under), tostring(road.propsStr), tostring(road.dropsStr), tostring(road.fixStr),
                   tostring(road.priority), Gate.encode(road.gates), Window.encode(road.windows)}
    for _, k in ipairs({"height", "strip", "angle", "exposed", "corner", "tip"}) do parts[#parts + 1] = tostring(road.curbDims and road.curbDims[k]) end
    if road.cut then parts[#parts + 1] = touchSignature(road) end
    for _, f in ipairs(features) do
        parts[#parts + 1] = tostring(road[f.key])
        local dims = road[f.key .. "Dims"] or {}
        for _, fd in ipairs(f.fields or {}) do parts[#parts + 1] = tostring(dims[fd.key]) end
    end
    for i = 1, #road.points do
        local p = road.points[i]
        local u = road.ups and road.ups[i]
        parts[#parts + 1] = string.format("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f",
                                          p.x, p.y, p.z, road.widths[i] or 0,
                                          road.depths and road.depths[i] or 0,
                                          u and u.x or 0, u and u.y or 0)
    end
    return table.concat(parts, "|")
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

local function crossings()
    if os.clock() - crossCache.at < autoLife then return crossCache.list end
    local list = {}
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
    crossCache = {at = os.clock(), list = list}
    return list
end

local function parkRoads()
    if os.clock() - parkCache.at < autoLife then return parkCache.ids end
    local ids = {}
    for _, nm in ipairs(scenetree.findClassObjects("MeshRoad") or {}) do
        local obj = scenetree.findObject(nm)
        local w   = obj and dynValue(obj, axisField("windows"))
        if w and w:find('"park"', 1, true) then ids[#ids + 1] = obj:getID() end
    end
    for _, id in ipairs(Store.list()) do
        local w = dynValue(Store.find(id), axisField("windows"))
        if w and w:find('"park"', 1, true) then ids[#ids + 1] = id end
    end
    parkCache = {at = os.clock(), ids = ids}
    return ids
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
    local out    = {}
    for _, id in ipairs(parkRoads()) do
        local obj    = Store.find(id)
        local bl, bh = vec3(math.huge, math.huge, 0), vec3(-math.huge, -math.huge, 0)
        for i = 0, (obj and obj:getNodeCount() or 0) - 1 do
            local q = obj:getNodePosition(i)
            local h = obj:getNodeWidth(i) / 2.0
            bl      = vec3(math.min(bl.x, q.x - h), math.min(bl.y, q.y - h), 0)
            bh      = vec3(math.max(bh.x, q.x + h), math.max(bh.y, q.y + h), 0)
        end
        local near = bl.x <= hi.x and bh.x >= lo.x and bl.y <= hi.y and bh.y >= lo.y
        local r    = near and readRoad(id)
        if r and r.parkSig then
            local e = mr.parks[id]
            if not e or e.sig ~= r.parkSig then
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
    local n                   = #pts
    local best, bi, bt, right = math.huge, 1, 0.0, vec3(1, 0, 0)
    local f                   = C.flat(q)
    for i = 1, closed and n or (n - 1) do
        local j    = (i % n) + 1
        local a, b = C.flat(pts[i]), C.flat(pts[j])
        local d    = b - a
        local l2   = d:dot(d)
        if l2 > 1e-12 then
            local t  = math.max(0.0, math.min(1.0, (f - a):dot(d) / l2))
            local dd = (a + d * t - f):length()
            if dd < best then
                local u             = d:normalized()
                best, bi, bt, right = dd, i, t, vec3(u.y, -u.x, 0)
            end
        end
    end
    local j  = (bi % n) + 1
    local p  = pts[bi] + (pts[j] - pts[bi]) * bt
    local hw = (ws[bi] + (ws[j] - ws[bi]) * bt) / 2.0
    return best, C.flat(q - p):dot(right), hw
end

local function withAuto(road)
    local pts = road.points
    if #pts < 2 then return road end
    local closed = road.closed or (#pts >= 3 and (pts[1] - pts[#pts]):length() < S.paths.loopTol)
    local sign   = Drops.roadSign(road, road.props)
    local add    = {}
    if road.props.cross then
        for _, c in ipairs(crossings()) do
            local d, side, hw = nearSeg(pts, road.widths, c.p, closed)
            if d <= hw + crossReach and side * sign > -0.05 then
                add[#add + 1] = {at = 0.0, pt = c.p, len = math.max(Drops.dropLimits.len[1], c.w), side = "road", auto = true, kind = "cross"}
            end
        end
    end
    if road.props.park then
        local wide = 0.0
        for _, w in ipairs(road.widths) do wide = math.max(wide, w) end
        for _, k in ipairs(parksNear(road, wide / 2.0 + parkPad)) do
            add[#add + 1] = {at = 0.0, pt = k.o, parkO = k.o, inward = k.inward, farZ = k.o.z, len = k.w, side = "both", park = true, auto = true, kind = "park"}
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

local function autoDrops(road)
    if road.source == "meshroad" or not (road.props and (road.props.cross or road.props.park)) then return {} end
    local p   = road.points
    local key = table.concat({roadSignature(road), Drops.encodeFixes(road.fixes or {}), Drops.encode(road.props), tostring(#crossings()), tostring(#parkRoads()), string.format("%.2f,%.2f", p[1].x, p[1].y),
                              string.format("%.2f,%.2f", p[#p].x, p[#p].y)}, "|")
    local hit = autoCache[road.id]
    if not (hit and hit.key == key) then
        mr.dropLog[road.id] = nil
        buildUnit(road)
        hit                 = {key = key, list = {}}
        for _, d in ipairs(mr.dropLog[road.id] or {}) do
            if d.auto then hit.list[#hit.list + 1] = d end
        end
        for _, e in ipairs(autoOff[road.id] or {}) do hit.list[#hit.list + 1] = {kind = e.kind, pt = e.pt, fix = e.fix, off = true, len = e.len, auto = true} end
        autoCache[road.id] = hit
    end
    return hit.list
end

function buildUnit(road)
    if road.source ~= "meshroad" and road.props and (road.props.cross or road.props.park) then road = withAuto(road) end
    G.setStyleKeys(resolveStyle(road))
    mrState.curbMat, mrState.curbBand0, mrState.wallStyle = nil, false, nil
    mrState.orient                                        = (road.source == "meshroad")
    if road.source == "meshroad" then
        mrState.curbMat   = mr.meshCurb(road)
        mrState.curbBand0 = true
        local ws          = mr.styleFor(road.wall, "wall")
        if ws and ws.material then mrState.wallStyle = ws end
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
    if not ok then
        log('E', logTag, "build failed for " .. tostring(road.name or road.id) .. ": " .. tostring(meshes))
        return nil, buildError
    end
    return meshes, err
end

local function unitKey(road)
    if not road.building then return nil end
    local h = road.home
    return table.concat({roadSignature(road), tostring(road.building), tostring(road.level), tostring(road.floors),
                         h and string.format("%.3f,%.3f,%.3f", h.x, h.y, h.z) or ""}, "|")
end

local function shownUnit(road)
    local meshes, err = buildUnit(road)
    local key         = meshes and unitKey(road)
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

local function storeMat(name, src, fix, keep)
    local levelPath = C.levelDir()
    local def       = (levelPath or not keep) and C.matDef(C.readJson(src), name)
    if type(def) ~= "table" then return false end
    local dir = src:match("^(.*/)[^/]*$")
    for _, st in ipairs(type(def.Stages) == "table" and def.Stages or {}) do
        if type(st) == "table" then
            for k, v in pairs(st) do
                if type(v) == "string" and k:find("Map$") and v ~= "" and not v:find("/") then st[k] = dir .. v end
            end
        end
    end
    def.name, def.persistentId = def.name or name, nil
    fix(def)
    if not keep then return C.loadMaterials({{name = def.name, def = def}}) end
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
    local name = src:sub(#Modules.packRoot + 1):match("^([^/]+)/")
    local out  = C.levelDir() .. mr.daeDir .. "pack_textures/" .. name .. "/"
    packCopies[out] = packCopies[out] or C.newCopies()
    return function(def) C.relocate(def, src:match("^(.*/)"), Modules.packRoot .. name .. "/", out, packCopies[out]) end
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

local function needMat(name, keep)
    if tostring(name):find("^mage_tint_") then bareTint(name, keep) end
    local pack = Modules.packMat(name)
    if pack then return storeMat(name, pack, (keep and C.levelDir()) and packCopy(pack) or function() end, keep) end
    local src  = Modules.levelMats[name] or Modules.matSrc(name)
    local here = C.levelDir()
    local away = keep and src and here and src:lower():startswith("/levels/") and not src:lower():startswith(here:lower())
    if scenetree.findObject(name) and not (keep and C.loadedHere(name)) and not away then return end
    local hex, base = tostring(name):match("^mage_tint_(%x%x%x%x%x%x)_(.+)$")
    local packed    = hex and Modules.packMat(base)
    local from      = hex and (Modules.tintSrc[base] or packed or Modules.levelMats[base] or Modules.matSrc(base) or wallSrc(base))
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
    elseif name == Modules.darkMat then
        local e = {{name = name, def = {name = name, mapTo = name, class = "Material", version = 1.5,
                   Stages = {{baseColorFactor = {0.03, 0.03, 0.03, 1}, roughnessFactor = 1, metallicFactor = 0}, {}, {}, {}}}}}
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
    if type(sm.material) ~= "string" then return sm.material end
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

local function wallMat(sm, keep)
    local name = sm.material
    if not name then return sm end
    if type(name) == "string" and name:find("^mage_tint_") then
        needMat(name, keep)
        return sm
    end
    local memo = keep and wallKept or wallCopy
    local copy = memo[name]
    if copy and not scenetree.findObject(copy) then copy = nil end
    if copy == nil then
        copy      = false
        local src = wallSrc(name)
        local def = src and C.matDef(C.readJson(src), name)
        if hasOverlay(def) then
            local nm = "mage_pvo_" .. name
            if (not keep and scenetree.findObject(nm)) or storeMat(name, src, function(d)
                d.name, d.mapTo = nm, nm
                for _, st in ipairs(stagesOf(d)) do
                    if type(st) == "table" then st.overlayMap = nil end
                end
            end, keep) then copy = nm end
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
        local plain = sm.module or sm.material == Modules.darkMat or tostring(sm.material):find("^mage_tint_")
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
    local old    = restMesh[cell]
    local fp     = stamp(plain)
    if old and old.fp == fp and previewMeshes[old.name] then return end
    if old then dropMesh(old.name) end
    restMesh[cell] = nil
    if #plain == 0 then return end
    meshCtr             = meshCtr + 1
    local name          = meshPrefix .. "rest_" .. cell .. "_" .. tostring(meshCtr)
    previewMeshes[name] = newMesh(name, plain)
    restMesh[cell]      = {name = name, fp = fp}
end

local function hideStatics(paths)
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
    local idx = next(cells) and mr.readIndex(editor.getLevelPath()) or nil
    for cell, n in pairs(cells) do
        local names = {cell}
        for _, nm in ipairs(mr.piecesOf(cell, idx)) do names[#names + 1] = nm end
        for _, nm in ipairs(names) do
            local o = scenetree.findObject(mr.daePrefix .. nm)
            if o then
                have = have or areaUnits()
                if have[cell] and n >= have[cell] then hideRoadOnce(o:getID()) elseif not restOf[nm] then showRest(nm, o, keys[cell]) end
            end
        end
    end
end

local function buildOne(road, overlapPlan, overlapCache)
    local meshes, err = O.build(road, overlapPlan, shownUnit, overlapCache)
    if not meshes then return false, err end

    local src = road.srcIds or {road.id}
    if #meshes == 0 then
        dropGroups(road.id)
        for _, sid in ipairs(src) do hideRoadOnce(sid) end
        return true
    end
    local parts, order = {}, {}
    for _, sm in ipairs(meshes) do
        if sm.material == Modules.darkMat then needMat(sm.material) end
        local key = partOf(sm)
        if not parts[key] then
            parts[key]        = {}
            order[#order + 1] = key
        end
        local l   = parts[key]
        l[#l + 1] = sm.module and {verts = sm.verts, normals = sm.normals, uvs = sm.uvs, faces = sm.faces, material = previewMat(sm)} or wallMat(sm)
    end
    local own, now = groupsOf[road.id] or {}, {}
    for _, key in ipairs(order) do
        local old = own[key]
        local fp  = stamp(parts[key])
        if old and old.fp == fp and previewMeshes[old.name] then
            now[key]             = old
            previewSrc[old.name] = src
        else
            meshCtr             = meshCtr + 1
            local name          = meshPrefix .. tostring(meshCtr) .. "_" .. key .. "_" .. tostring(road.id)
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
    for _, sid in ipairs(src) do hideRoadOnce(sid) end
    return true
end

local function pickSources(ids)
    local out, seen, hit = {}, {}, false
    for _, id in ipairs(ids) do
        local obj  = Store.find(id)
        local srcs = obj and previewSrc[obj:getName()]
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
                            seen[oid]           = true
                            out[#out + 1]       = oid
                            queue[#queue + 1]   = oid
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

local function collectUnits(ids, onRead)
    local roads, skipped = {}, 0
    for _, id in ipairs(ids) do
        local road = readRoad(id)
        if road then roads[#roads + 1] = road else skipped = skipped + 1 end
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
                    id          = rdI.id, name = rdI.name, persistentId = rdI.persistentId,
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

local function wholeUnits(ids)
    local idx = mr.readIndex(editor.getLevelPath())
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

local function renderSelection(idsIn, dirty)
    if not dirty then beginSweep() end
    if not G.getStyleCfg() then loadStyles() end
    if not G.getStyleCfg() then
        endSweep()
        lastStatus = tostring(G.getStyleErr())
        return lastStatus
    end

    local ids = idsIn or selectedIds()
    if #ids == 0 then
        endSweep()
        lastStatus = "nothing selected"
        return lastStatus
    end
    if not dirty then ids = wholeUnits(ids) end

    local u = collectUnits(ids, function(roads)
        if dirty then
            for _, rd in ipairs(roads) do
                if dirty[rd.id] or not rendered[rd.id] then
                    rendered[rd.id]                      = roadSignature(rd)
                    pendingSince[rd.id], pendingSig[rd.id] = nil, nil
                end
            end
            return
        end
        rendered                 = {}
        pendingSince, pendingSig = {}, {}
        for _, rd in ipairs(roads) do rendered[rd.id] = roadSignature(rd) end
    end)
    local skipped, paths     = u.skipped, u.paths
    local meshRoads, islands = u.meshRoads, u.islands
    local hairpins, unions   = u.hairpins, u.unions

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
        else
            local ok, err = buildOne(road, overlapPlan, overlapCache)
            if ok then built = built + 1
            else skipped = skipped + 1
                      if err then lastStatus = err end end
        end
    end
    if #later > 0 then
        queue = {list = later, plan = overlapPlan, cache = overlapCache, paths = paths}
    elseif queue.list then
        queue.paths = paths
    else
        hideStatics(paths)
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
        for _, sm in ipairs(buildUnit(road) or {}) do
            if sm.material == Modules.darkMat then needMat(sm.material) end
            local key = partOf(sm)
            if not parts[key] then
                parts[key]        = {}
                order[#order + 1] = key
            end
            local l   = parts[key]
            l[#l + 1] = sm.module and {verts = sm.verts, normals = sm.normals, uvs = sm.uvs, uvs2 = sm.uvs2, faces = sm.faces, material = previewMat(sm)} or wallMat(sm)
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
            meshCtr   = meshCtr + 1
            local o   = createObject('ProceduralMesh')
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
        hideStatics(queue.paths)
        queue = {}
        endSweep()
    end
end

local function refreshLive()
    frameNo = frameNo + 1
    flushRetired(false)
    placeFlush(false)
    buildQueued()
    if not liveEnabled then return end
    if follow then
        local ids = follow()
        if ids ~= followIds and idsKey(ids) ~= followKey then
            renderFollowed()
            return
        end
    end
    local tick = os.clock()
    if tick - polledAt < pollEvery then return end
    local since = (polledAt > -math.huge) and polledAt or tick
    polledAt    = tick
    if next(rendered) == nil then return end

    local count = tableSize(rendered)
    if count > liveMaxRoads and not follow then
        liveEnabled = false
        lastStatus  = "auto refresh turned off - too many roads rendered"
        return
    end

    local now         = os.clock()
    local dirty, gone = false, false
    local changed     = {}
    for id, sig in pairs(rendered) do
        if not watch or watch[id] then
            local road = readRoad(id)
            if not road then
                gone = true
            else
                local cur = roadSignature(road)
                if cur ~= sig then
                    if pendingSig[id] ~= cur then
                        pendingSig[id]   = cur
                        pendingSince[id] = since
                    end
                    if now - pendingSince[id] >= liveDelay then
                        dirty       = true
                        changed[id] = true
                    end
                else
                    pendingSince[id], pendingSig[id] = nil, nil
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
    saveHidden = {}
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
    saveHidden = nil
end

local function stopFollow()
    follow, followKey, followIds, watch = nil, nil, nil, nil
end

local function onEditorAfterOpenLevel()
    stopFollow()
    clearPreview()
    sweepOrphans()
    loadStyles()
end

local function onClientEndMission()
    stopFollow()
    clearPreview()
    sweepOrphans()
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.renderSelection  = function(ids)
    stopFollow()
    return renderSelection(ids)
end
M.renderGroup      = function(fn, core)
    follow, watch = fn, nil
    if core then
        watch = {}
        for _, id in ipairs(core) do watch[id] = true end
    end
    return renderFollowed()
end
M.busy             = function() return queue.list ~= nil end
M.collectUnits     = collectUnits
M.selectedIds      = selectedIds
M.identOf          = function(id)
    local obj = Store.find(id)
    return obj and identOf(obj)
end
M.chainOf      = chainOf
M.setStack     = function(fn) stackOf = fn end
M.buildUnit    = buildUnit
M.keptUnit     = keptUnit
M.autoDrops    = autoDrops
M.buildError   = buildError
M.pickSources  = pickSources
M.tryFields    = tryFields
M.meshesOf     = meshesOf
M.tryEnd       = tryEnd
M.rerender     = rerender
M.isTrying     = function() return next(trying) ~= nil end
M.clearPreview = function(keepMesh)
    stopFollow()
    clearPreview(keepMesh)
end
M.meshList         = meshList
M.isLiveMesh       = function(name) return previewMeshes[name] ~= nil end
M.pruneGone        = pruneGone
M.convertSelection = convertSelection
M.loadStyles       = loadStyles
M.refreshLive      = refreshLive
M.isLive           = function() return liveEnabled end
M.placeShow        = placeShow
M.placeMove        = placeMove
M.placeHide        = placeHide
M.placeClear       = placeClear
M.placeShown       = function() return placeData ~= nil end
M.placeForget      = placeClear
M.placeHit         = placeHit
M.setLive          = function(v)
    liveEnabled = v and true or false
    if not liveEnabled then pendingSince, pendingSig = {}, {} end
end
M.renderedCount    = function()
    return tableSize(rendered)
end
M.liveMaxRoads   = function() return liveMaxRoads end
M.fieldChanged   = onEditorInspectorFieldChanged
M.afterOpenLevel = onEditorAfterOpenLevel
M.needMat        = needMat
M.keptWalls      = keptWalls
M.endMission     = onClientEndMission
M.beforeSave     = beforeSave
M.afterSave      = afterSave

return M
