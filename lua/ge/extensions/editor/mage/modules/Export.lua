-- =============================================================================
-- MaGE - DAE file writer
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M      = {}
local logTag = 'mage'

local G     = require("editor/mage/core/Geometry")
local C     = require("editor/mage/core/Common")
local P     = require("editor/mage/modules/Preview")
local O     = require("editor/mage/modules/Overlap")
local MD    = require("editor/mage/core/Modules")
local Store = require("editor/mage/modules/Store")
local tr    = C.tr
local mr = G.mr

-- =============================================================================
-- DAE
-- =============================================================================

mr.daeDir         = "art/shapes/mage/"
mr.daePrefix      = "mage_"
mr.partPrefix     = "magepart_"
mr.legacyPrefixes = {"pit_sidewalk_"}
mr.daeCell        = 200.0
mr.partDir        = "models/"
mr.trashDir       = "trash/"
mr.partFiles      = {}
mr.sumsFile       = "sums.json"
mr.twinPrefix     = "mage_t"
mr.twinRoom       = 0.05
mr.twinTol        = 0.005
mr.flushEvery     = math.huge
mr.progressSteps  = 1000
mr.shares         = {0.69, 0.07, 0.24}

mr.indexFile    = "mage_index.json"
mr.indexVersion = 7

function mr.buildingCell(key)
    return "b" .. mr.daeName(key)
end

function mr.chainCell(key)
    return "c" .. mr.daeName(key)
end

function mr.readIndex(levelPath)
    local idx = C.readJson(levelPath .. mr.daeDir .. mr.indexFile)
    if not idx or type(idx.units) ~= "table" then return nil end
    local units = {}
    for key, u in pairs(idx.units) do
        if type(u) == "table" and type(u.cell) == "string" then
            if type(u.src) ~= "table" then u.src = nil end
            units[key] = u
        end
    end
    idx.units    = units
    local pieces = {}
    for cell, list in pairs(type(idx.pieces) == "table" and idx.pieces or {}) do
        if type(cell) == "string" and type(list) == "table" then
            local names = {}
            for _, nm in ipairs(list) do
                if type(nm) == "string" and nm ~= "" then names[#names + 1] = nm end
            end
            if #names > 0 then pieces[cell] = names end
        end
    end
    idx.pieces = pieces
    return idx
end

function mr.cellOfName(name, idx)
    local cell = name:sub(#mr.daePrefix + 1)
    idx        = idx or mr.readIndex(editor.getLevelPath())
    for c, list in pairs(idx and idx.pieces or {}) do
        for _, nm in ipairs(list) do
            if nm == cell then return c end
        end
    end
    return cell
end

function mr.piecesOf(cell, idx)
    idx = idx or mr.readIndex(editor.getLevelPath())
    return idx and idx.pieces[cell] or {}
end

function mr.daeName(s)
    return (tostring(s):gsub("[^%w_%-]", "_"))
end

local nums = {map = {}, n = 0}

local function key2(arr, map, a, b)
    local m = map[a]
    if not m then
        m      = {}
        map[a] = m
    end
    local i = m[b]
    if not i then
        i          = #arr
        arr[i + 1] = a .. " " .. b
        m[b]       = i
    end
    return i
end

local function key3(arr, map, a, b, c)
    local m1 = map[a]
    if not m1 then
        m1     = {}
        map[a] = m1
    end
    local m2 = m1[b]
    if not m2 then
        m2    = {}
        m1[b] = m2
    end
    local i = m2[c]
    if not i then
        i          = #arr
        arr[i + 1] = a .. " " .. b .. " " .. c
        m2[c]      = i
    end
    return i
end

function mr.num(v)
    local hit = v == v and nums.map[v]
    if hit then return hit end
    local t = string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", "")
    if t == "" or t == "-" or t == "-0" then t = "0" end
    if v ~= v then return t end
    if nums.n >= 200000 then nums.map, nums.n = {}, 0 end
    nums.map[v], nums.n = t, nums.n + 1
    return t
end

mr.shareTol = 0.002

function mr.sameGeo(a, b, tol)
    if a == b then return true end
    if math.abs(#a - #b) > #a * 0.25 then return false end
    local ia, ib = a:gmatch("[^%s<>\"=]+"), b:gmatch("[^%s<>\"=]+")
    while true do
        local x, y = ia(), ib()
        if x == nil or y == nil then return x == y end
        if x ~= y then
            local nx, ny = tonumber(x), tonumber(y)
            if not (nx and ny and math.abs(nx - ny) <= tol) then return false end
        end
    end
end

mr.daeCreaseCos = math.cos(math.rad(30))

function mr.daeTag(z)
    if z > 0.05 then return 1 end
    if z < -0.05 then return -1 end
    return 0
end

function mr.daeCollect(meshes, origin, keep, second, norm)
    local pos, pIdx, px, py, pz = {}, {}, {}, {}, {}
    local uvs, uIdx             = {}, {}
    local uvs2, u2Idx           = {}, {}
    local tp, tu, tu2           = {}, {}, {}
    local nx, ny, nz, tag       = {}, {}, {}, {}
    local tmat, tcol            = {}, {}
    local cx, cy, cz            = keep and {} or nil, keep and {} or nil, keep and {} or nil
    local order, dropped, n     = {}, 0, 0
    local cols, cIdx            = {"1 1 1 1"}, {["1 1 1 1"] = 0}
    local ox, oy, oz            = origin.x, origin.y, origin.z or 0.0
    for _, sm in ipairs(meshes) do
        local f      = sm.faces
        local mat    = mr.daeName(sm.material or "WarningMaterial")
        local su, sv = 0.0, 0.0
        if norm and #f > 0 then
            local lu, lv = math.huge, math.huge
            for _, c in ipairs(f) do
                local t = sm.uvs[c.u + 1]
                lu, lv  = math.min(lu, t.u), math.min(lv, t.v)
            end
            su, sv = math.floor(lu), math.floor(lv)
        end
        local verts, tex, tex2, nrms = sm.verts, sm.uvs, sm.uvs2 or sm.uvs, sm.normals
        local pm, um, um2            = {}, {}, {}
        local col                    = 0
        if sm.tint then
            local k = mr.num(sm.tint[1]) .. " " .. mr.num(sm.tint[2]) .. " " .. mr.num(sm.tint[3]) .. " 1"
            col     = cIdx[k]
            if not col then
                col           = #cols
                cols[col + 1] = k
                cIdx[k]       = col
            end
        end
        local function point(c)
            local x = pm[c.v]
            if not x then
                local v          = verts[c.v + 1]
                local lx, ly, lz = v.x - ox, v.y - oy, v.z - oz
                x                = key3(pos, pIdx, mr.num(lx), mr.num(ly), mr.num(lz))
                if not px[x + 1] then px[x + 1], py[x + 1], pz[x + 1] = lx, ly, lz end
                pm[c.v] = x
            end
            return x
        end
        local function coord(c)
            local y = um[c.u]
            if not y then
                local t = tex[c.u + 1]
                y       = key2(uvs, uIdx, mr.num(t.u - su), mr.num(1.0 - (t.v - sv)))
                um[c.u] = y
            end
            return y
        end
        local function coord2(c)
            local z = um2[c.u]
            if not z then
                local t  = tex2[c.u + 1]
                z        = key2(uvs2, u2Idx, mr.num(t.u), mr.num(1.0 - t.v))
                um2[c.u] = z
            end
            return z
        end
        for k = 1, #f - 2, 3 do
            local c1, c2, c3 = f[k], f[k + 2], f[k + 1]
            local p1, p2, p3 = point(c1), point(c2), point(c3)
            local u1, u2, u3 = coord(c1), coord(c2), coord(c3)
            local s1, s2, s3 = 0, 0, 0
            if second then s1, s2, s3 = coord2(c1), coord2(c2), coord2(c3) end
            local ax, ay, az = px[p1 + 1], py[p1 + 1], pz[p1 + 1]
            local ux, uy, uz = px[p2 + 1] - ax, py[p2 + 1] - ay, pz[p2 + 1] - az
            local wx, wy, wz = px[p3 + 1] - ax, py[p3 + 1] - ay, pz[p3 + 1] - az
            local qx, qy, qz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            if p1 == p2 or p2 == p3 or p1 == p3 or math.sqrt(qx * qx + qy * qy + qz * qz) < 1e-10 then
                dropped = dropped + 1
            else
                local sn                           = nrms[c1.n + 1]
                local b                            = 3 * n
                n                                  = n + 1
                tp[b + 1], tp[b + 2], tp[b + 3]    = p1, p2, p3
                tu[b + 1], tu[b + 2], tu[b + 3]    = u1, u2, u3
                tu2[b + 1], tu2[b + 2], tu2[b + 3] = s1, s2, s3
                nx[n], ny[n], nz[n]                = sn.x, sn.y, sn.z
                tag[n], tmat[n], tcol[n]           = mr.daeTag(sn.z), mat, col
                if keep then
                    for j, c in ipairs({c1, c2, c3}) do
                        local q                         = nrms[c.n + 1]
                        local w                         = vec3(q.x, q.y, q.z)
                        w                               = (w:length() > 1e-12) and w:normalized() or vec3(qx, qy, qz):normalized()
                        cx[b + j], cy[b + j], cz[b + j] = w.x, w.y, w.z
                    end
                end
                if not order[mat] then
                    order[#order + 1] = mat
                    order[mat]        = true
                end
            end
        end
    end
    return {pos = pos, px = px, py = py, pz = pz, uvs = uvs, uvs2 = second and uvs2 or nil, n = n, tp = tp, tu = tu, tu2 = tu2, nx = nx, ny = ny, nz = nz,
            tag = tag, mat = tmat, col = tcol, cx = cx, cy = cy, cz = cz, mats = order, dropped = dropped, cols = cols}
end

function mr.daeSmooth(d)
    local tp, px, py, pz = d.tp, d.px, d.py, d.pz
    local nx, ny, nz     = d.nx, d.ny, d.nz
    local tag, crease    = d.tag, mr.daeCreaseCos
    local span           = #d.pos + 1
    local edges, second  = {}, {}
    local count          = {}
    local function edgeKey(a, b)
        if a < b then return a * span + b end
        return b * span + a
    end
    for ti = 1, d.n do
        local b = 3 * (ti - 1)
        for j = 1, 3 do
            local k  = edgeKey(tp[b + j], tp[b + j % 3 + 1])
            local nk = (count[k] or 0) + 1
            count[k] = nk
            if nk == 1 then edges[k] = ti elseif nk == 2 then second[k] = ti end
        end
    end
    local function soft(a, b)
        local k = edgeKey(a, b)
        if count[k] ~= 2 then return nil end
        local i1, i2 = edges[k], second[k]
        if tag[i1] ~= tag[i2] then return nil end
        if tag[i1] == 0 and nx[i1] * nx[i2] + ny[i1] * ny[i2] + nz[i1] * nz[i2] < crease then return nil end
        return i1, i2
    end
    local around = {}
    for ti = 1, d.n do
        local b = 3 * (ti - 1)
        for j = 1, 3 do
            local v = tp[b + j]
            local l = around[v]
            if not l then
                l         = {}
                around[v] = l
            end
            l[#l + 1] = ti * 4 + j
        end
    end
    local nrm, nIdx  = {}, {}
    local cornerN    = {}
    local parent     = {}
    local byTri      = {}
    local sx, sy, sz = {}, {}, {}
    for v, list in pairs(around) do
        for _, c in ipairs(list) do
            parent[c]                = c
            byTri[math.floor(c / 4)] = c
        end
        for _, c in ipairs(list) do
            local ti, j = math.floor(c / 4), c % 4
            local b     = 3 * (ti - 1)
            for o = 1, 2 do
                local t1, t2 = soft(v, tp[b + (j + o - 1) % 3 + 1])
                if t1 then
                    local oc = byTri[(t1 == ti) and t2 or t1]
                    if oc then
                        local ra, rb = C.rootOf(parent, c), C.rootOf(parent, oc)
                        if ra ~= rb then parent[ra] = rb end
                    end
                end
            end
        end
        for _, c in ipairs(list) do
            local ti, j      = math.floor(c / 4), c % 4
            local b          = 3 * (ti - 1)
            local i0         = tp[b + j] + 1
            local i1, i2     = tp[b + j % 3 + 1] + 1, tp[b + (j + 1) % 3 + 1] + 1
            local ax, ay, az = px[i1] - px[i0], py[i1] - py[i0], pz[i1] - pz[i0]
            local bx, by, bz = px[i2] - px[i0], py[i2] - py[i0], pz[i2] - pz[i0]
            local l1         = math.sqrt(ax * ax + ay * ay + az * az)
            local l2         = math.sqrt(bx * bx + by * by + bz * bz)
            local ang        = 0.0
            if l1 > 1e-12 and l2 > 1e-12 then ang = math.acos(math.max(-1.0, math.min(1.0, (ax * bx + ay * by + az * bz) / (l1 * l2)))) end
            local r             = C.rootOf(parent, c)
            sx[r], sy[r], sz[r] = (sx[r] or 0.0) + nx[ti] * ang, (sy[r] or 0.0) + ny[ti] * ang, (sz[r] or 0.0) + nz[ti] * ang
        end
        for _, c in ipairs(list) do
            local r       = C.rootOf(parent, c)
            local x, y, z = sx[r], sy[r], sz[r]
            local l       = math.sqrt(x * x + y * y + z * z)
            if l > 1e-12 then
                local q = 1.0 / l
                x, y, z = x * q, y * q, z * q
            else
                local ti = math.floor(c / 4)
                x, y, z  = nx[ti], ny[ti], nz[ti]
            end
            cornerN[c] = key3(nrm, nIdx, mr.num(x), mr.num(y), mr.num(z))
        end
        for _, c in ipairs(list) do
            parent[c], byTri[math.floor(c / 4)], sx[c], sy[c], sz[c] = nil, nil, nil, nil, nil
        end
    end
    d.nrm, d.cornerN = nrm, cornerN
end

function mr.daeKeepNormals(d)
    local nrm, nIdx, cornerN = {}, {}, {}
    for ti = 1, d.n do
        local b = 3 * (ti - 1)
        for j = 1, 3 do cornerN[ti * 4 + j] = key3(nrm, nIdx, mr.num(d.cx[b + j]), mr.num(d.cy[b + j]), mr.num(d.cz[b + j])) end
    end
    d.nrm, d.cornerN = nrm, cornerN
end

function mr.daeGeometry(gid, meshes, out, used, origin, keep, second, norm)
    local d = mr.daeCollect(meshes, origin, keep, second, norm)
    if d.n == 0 then return 0, d.dropped end
    if keep then mr.daeKeepNormals(d) else mr.daeSmooth(d) end
    local blocks, byMat   = {}, {}
    local tp, tu, tu2, cn = d.tp, d.tu, d.tu2, d.cornerN
    for _, mat in ipairs(d.mats) do byMat[mat] = {idx = {}, n3 = 0} end
    for ti = 1, d.n do
        local bm  = byMat[d.mat[ti]]
        local idx = bm.idx
        local m   = #idx
        local b   = 3 * (ti - 1)
        for j = 1, 3 do
            idx[m + 1], idx[m + 2], idx[m + 3] = tp[b + j], cn[ti * 4 + j], tu[b + j]
            m                                  = m + 3
            if d.uvs2 then
                idx[m + 1] = tu2[b + j]
                m          = m + 1
            end
            idx[m + 1] = d.col[ti]
            m          = m + 1
        end
        bm.n3 = bm.n3 + 1
    end
    for _, mat in ipairs(d.mats) do
        local idx, n3 = byMat[mat].idx, byMat[mat].n3
        used[mat] = true
        blocks[#blocks + 1] = table.concat({
            '        <triangles material="', mat, '-material" count="', n3, '">\n',
            '          <input semantic="VERTEX" source="#', gid, '-verts" offset="0"/>\n',
            '          <input semantic="NORMAL" source="#', gid, '-nrm" offset="1"/>\n',
            '          <input semantic="TEXCOORD" source="#', gid, '-uv" offset="2" set="0"/>\n',
            d.uvs2 and ('          <input semantic="TEXCOORD" source="#' .. gid .. '-uv2" offset="3" set="1"/>\n') or '',
            '          <input semantic="COLOR" source="#', gid, '-col" offset="', d.uvs2 and 4 or 3, '" set="0"/>\n',
            '          <p>', table.concat(idx, " "), '</p>\n',
            '        </triangles>\n'})
    end
    local function src(id, arr, stride, params)
        local ps = {}
        for _, nm in ipairs(params) do ps[#ps + 1] = '<param name="' .. nm .. '" type="float"/>' end
        return table.concat({
            '        <source id="', gid, '-', id, '">\n',
            '          <float_array id="', gid, '-', id, '-array" count="', #arr * stride, '">', table.concat(arr, " "), '</float_array>\n',
            '          <technique_common><accessor source="#', gid, '-', id, '-array" count="', #arr,
            '" stride="', stride, '">', table.concat(ps), '</accessor></technique_common>\n',
            '        </source>\n'})
    end
    out[#out + 1] = table.concat({
        '    <geometry id="', gid, '-mesh" name="', gid, '">\n      <mesh>\n',
        src("pos", d.pos, 3, {"X", "Y", "Z"}),
        src("nrm", d.nrm, 3, {"X", "Y", "Z"}),
        src("uv", d.uvs, 2, {"S", "T"}),
        d.uvs2 and src("uv2", d.uvs2, 2, {"S", "T"}) or '',
        src("col", d.cols, 4, {"R", "G", "B", "A"}),
        '        <vertices id="', gid, '-verts"><input semantic="POSITION" source="#', gid, '-pos"/></vertices>\n',
        table.concat(blocks),
        '      </mesh>\n    </geometry>\n'})
    return d.n, d.dropped
end

function mr.daeNode(name, gid, mats, z)
    local im = {}
    for _, m in ipairs(mats) do
        im[#im + 1] = '<instance_material symbol="' .. m .. '-material" target="#' .. m .. '-material"/>'
    end
    return table.concat({
        '          <node id="', name, '" name="', name, '" type="NODE">\n',
        '            <matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 ', z and mr.num(z) or "0", ' 0 0 0 1</matrix>\n',
        '            <instance_geometry url="#', gid, '-mesh" name="', name, '">',
        '<bind_material><technique_common>', table.concat(im), '</technique_common></bind_material>',
        '</instance_geometry>\n',
        '          </node>\n'})
end

function mr.lowOf(meshes)
    local z = math.huge
    for _, sm in ipairs(meshes) do
        for _, c in ipairs(sm.faces) do z = math.min(z, sm.verts[c.v + 1].z) end
    end
    return (z < math.huge) and z or 0.0
end

function mr.buildDae(entries, origin, lod)
    local geos, nodes, allUsed   = {}, {}, {}
    local objects, tris, dropped = 0, 0, 0
    local second                 = false
    for _, list in ipairs({entries, lod and lod.farEntries or {}}) do
        for _, b in ipairs(list) do
            if b.secondUv then second = true end
        end
    end
    local function matsOf(used)
        local mats = {}
        for m in pairs(used) do mats[#mats + 1] = m allUsed[m] = true end
        table.sort(mats)
        return mats
    end
    local shared = {}
    local function write(list, size, tail)
        local keyed = {}
        for _, b in ipairs(list) do
            local r = b.road
            keyed[#keyed + 1] = {key = mr.daeName(r.persistentId or r.name or r.id), b = b}
        end
        table.sort(keyed, function(x, y) return x.key < y.key end)
        local seen, n3 = {}, 0
        for _, e in ipairs(keyed) do
            local b    = e.b
            local base = "mage_" .. e.key
            local n0   = (seen[base] or 0) + 1
            seen[base] = n0
            if n0 > 1 then base = base .. "_" .. string.char(96 + n0) end
            base       = base .. "_M"
            local gid  = base .. tail
            local used = {}
            local n, drop, dz
            if lod then
                dz          = mr.lowOf(b.meshes) - origin.z
                local at    = {x = origin.x, y = origin.y, z = origin.z + dz}
                local probe = {}
                n, drop     = mr.daeGeometry("@", b.meshes, probe, used, at, b.keepNormals, second, true)
                local hit   = nil
                for _, e in ipairs(n > 0 and shared or {}) do
                    if not hit and mr.sameGeo(e.text, probe[1], mr.shareTol) then hit = e.gid end
                end
                if hit then
                    gid = hit
                elseif n > 0 then
                    shared[#shared + 1] = {text = probe[1], gid = gid}
                    geos[#geos + 1]     = (probe[1]:gsub("@", gid))
                end
            else
                n, drop = mr.daeGeometry(gid, b.meshes, geos, used, origin, b.keepNormals, second)
            end
            dropped = dropped + (drop or 0)
            if n > 0 then
                local mats        = matsOf(used)
                nodes[#nodes + 1] = mr.daeNode(size and (base .. "_L" .. size) or base, gid, mats, dz)
                if tail == "" then nodes[#nodes + 1] = mr.daeNode("Colmesh_" .. base .. "-1", gid, mats, dz) end
                n3 = n3 + 1
                if tail == "" then objects, tris = objects + 1, tris + n end
            end
        end
        return n3
    end
    write(entries, lod and lod.near, "")
    if lod and lod.farEntries then write(lod.farEntries, lod.far, "_F") end
    if lod and lod.null then
        nodes[#nodes + 1] = '          <node id="nulldetail' .. lod.null .. '" name="nulldetail' .. lod.null .. '" type="NODE">\n'
            .. '            <matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>\n          </node>\n'
    end
    local effects, materials = {}, {}
    local matNames           = tableKeysSorted(allUsed)
    for _, m in ipairs(matNames) do
        effects[#effects + 1] = '    <effect id="' .. m .. '-effect"><profile_COMMON><technique sid="common"><lambert>'
            .. '<diffuse><color sid="diffuse">0.8 0.8 0.8 1</color></diffuse></lambert></technique></profile_COMMON></effect>\n'
        materials[#materials + 1] = '    <material id="' .. m .. '-material" name="' .. m .. '"><instance_effect url="#'
            .. m .. '-effect"/></material>\n'
    end
    local ident = "1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1"
    local stamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    local xml   = table.concat({
        '<?xml version="1.0" encoding="utf-8"?>\n',
        '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">\n',
        '  <asset><contributor><authoring_tool>MaGE</authoring_tool></contributor>',
        '<created>', stamp, '</created><modified>', stamp, '</modified>',
        '<unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>\n',
        '  <library_effects>\n', table.concat(effects), '  </library_effects>\n',
        '  <library_materials>\n', table.concat(materials), '  </library_materials>\n',
        '  <library_geometries>\n', table.concat(geos), '  </library_geometries>\n',
        '  <library_visual_scenes>\n    <visual_scene id="Scene" name="Scene">\n',
        '      <node id="base00" name="base00" type="NODE">\n',
        '        <matrix sid="transform">', ident, '</matrix>\n',
        '        <node id="start01" name="start01" type="NODE">\n',
        '          <matrix sid="transform">', ident, '</matrix>\n',
        table.concat(nodes),
        '        </node>\n      </node>\n',
        '    </visual_scene>\n  </library_visual_scenes>\n',
        '  <scene><instance_visual_scene url="#Scene"/></scene>\n',
        '</COLLADA>\n'})
    return xml, objects, tris, dropped
end

function mr.placeStatic(file, name, pos)
    local obj = scenetree.findObject(name)
    if obj and obj:getClassName() ~= "TSStatic" then
        obj:delete()
        obj = nil
    end
    C.collide()
    if obj then
        obj:setField('shapeName', 0, file)
        obj:setPosition(pos)
        return false
    end
    obj = createObject('TSStatic')
    obj:setField('shapeName', 0, file)
    obj:setPosition(pos)
    obj.scale = vec3(1, 1, 1)
    obj:setField('collisionType', 0, 'Collision Mesh')
    obj:setField('decalType', 0, 'Collision Mesh')
    obj.canSave = true
    obj:registerObject(name)
    scenetree.MissionGroup:addObject(obj)
    return true
end

function mr.isBuilding(cell)
    return cell:sub(1, 1) == "b"
end

function mr.tiltOf(inst)
    local lx, ly, lz = inst.x:length(), inst.y:length(), inst.z:length()
    if lx < 1e-9 or ly < 1e-9 or lz < 1e-9 then return nil end
    local X, Y, Z = inst.x / lx, inst.y / ly, inst.z / lz
    if math.abs(X:dot(Y)) > 1e-6 or math.abs(Y:dot(Z)) > 1e-6 or X:cross(Y):dot(Z) < 1.0 - 1e-6 then return nil end
    local s   = vec3(inst.s.x * lx, inst.s.y * ly, inst.s.z * lz)
    local pos = inst.o - inst.x * (inst.pv.x * inst.s.x) - inst.y * (inst.pv.y * inst.s.y) - inst.z * (inst.pv.z * inst.s.z)
    return {pos = vec3(pos.x, pos.y, pos.z), dir = Y, up = Z, scale = s}
end

function mr.poseOf(inst)
    if inst.tilt then return mr.tiltOf(inst) end
    local Z = inst.z
    if math.abs(Z.z - 1.0) > 1e-6 or math.abs(inst.x.z) > 1e-6 or math.abs(inst.y.z) > 1e-6 then return nil end
    local ly = inst.y:length()
    local lx = inst.x:length()
    if ly < 1e-9 or lx < 1e-9 then return nil end
    local Y = inst.y / ly
    local X = Y:cross(Z)
    if X:dot(inst.x / lx) < 1.0 - 1e-6 then return nil end
    local s   = vec3(inst.s.x * lx, inst.s.y * ly, inst.s.z)
    local pos = inst.o - inst.x * (inst.pv.x * inst.s.x) - inst.y * (inst.pv.y * inst.s.y) - Z * (inst.pv.z * inst.s.z)
    return {pos = vec3(pos.x, pos.y, pos.z), dir = vec3(Y.x, Y.y, 0), scale = s}
end

function mr.matrixOf(pos, dir, upDir)
    local q   = upDir and quatFromDir(vec3(dir.x, dir.y, dir.z), vec3(upDir.x, upDir.y, upDir.z)) or quatFromDir(vec3(dir.x, dir.y, 0), vec3(0, 0, 1))
    local mtx = QuatF(q.x, q.y, q.z, q.w):getMatrix()
    mtx:setPosition(vec3(pos.x, pos.y, pos.z))
    return mtx
end

function mr.instOf(inst)
    local p = mr.poseOf(inst)
    if not p then return nil end
    return {path = inst.path, mtx = mr.matrixOf(p.pos, p.dir, p.up), scale = p.scale}
end

function mr.splitParts(meshes)
    local count, rest, parts, seen = {}, {}, {}, {}
    for _, sm in ipairs(meshes) do
        if sm.inst then count[sm.inst] = (count[sm.inst] or 0) + 1 end
    end
    for _, sm in ipairs(meshes) do
        local inst = sm.inst
        if inst and count[inst] == inst.n and mr.instOf(inst) then
            if not seen[inst] then
                seen[inst]        = true
                parts[#parts + 1] = inst
            end
        else
            rest[#rest + 1] = sm
        end
    end
    return rest, parts
end

local function unstamped(xml)
    return (tostring(xml):gsub("\r\n", "\n"):gsub("<created>[^<]*</created><modified>[^<]*</modified>", ""))
end

function mr.partFile(inst, dir)
    if not MD.copied(inst.path) and not inst.key then return inst.path end
    local stem = inst.path:match("([^/]+)%.dae$") .. (inst.key and ("_" .. inst.key:gsub("[^%w]", "_")) or "")
    local file = dir .. mr.partDir .. stem .. ".dae"
    if mr.partFiles[file] then return file end
    local second = false
    for _, sm in ipairs(inst.model.meshes) do second = second or sm.uvs2 ~= nil end
    local xml  = mr.buildDae({{road = {persistentId = stem}, meshes = inst.model.meshes, keepNormals = true, secondUv = second}}, vec3(0, 0, 0), mr.partLod)
    local sums = mr.sumsOf(dir)
    local sum  = hashStringSHA256(unstamped(xml))
    if not (sums.map[file] == sum and ((mr.held and mr.held.map[file]) or FS:fileExists(file))) then
        if not mr.writeChecked(file, xml) then return nil end
        sums.map[file], sums.dirty = sum, true
    end
    mr.partFiles[file] = true
    return file
end

function mr.sumsOf(dir)
    if not (mr.sums and mr.sums.dir == dir) then
        local m = C.readJson(dir .. mr.partDir .. mr.sumsFile)
        mr.sums = {dir = dir, map = (type(m) == "table") and m or {}, dirty = false}
    end
    return mr.sums
end

function mr.saveSums()
    if mr.sums and mr.sums.dirty then
        C.writeJson(mr.sums.dir .. mr.partDir .. mr.sumsFile, mr.sums.map)
        mr.sums.dirty = false
    end
end

local function norm(path)
    return C.lead(path):lower()
end

local function shapesIn(obj, used, seen, read)
    obj = obj and Sim.upcast(obj)
    if not obj or seen[obj:getID()] then return end
    seen[obj:getID()] = true
    local cls = obj:getClassName()
    if cls == "TSStatic" then
        used[norm(obj:getField("shapeName", 0))] = true
    elseif cls == "Prefab" then
        local file = obj:getField("filename", 0)
        if file and file ~= "" and not read[norm(file)] then
            read[norm(file)] = true
            for sh in (readFile(C.lead(file)) or ""):gmatch('"shapeName"%s*:%s*"([^"]+)"') do used[norm(sh)] = true end
        end
    elseif cls == "SimGroup" or cls == "SimSet" then
        for i = 0, obj:getCount() - 1 do shapesIn(obj:getObject(i), used, seen, read) end
    end
end

function mr.sweepFiles(levelPath)
    local dir        = levelPath .. mr.daeDir
    local used, read = {}, {}
    local root       = Sim.findObject("MissionGroup")
    if not root then return 0 end
    shapesIn(root, used, {}, read)
    for _, nm in ipairs(scenetree.findClassObjects("TSStatic") or {}) do
        local o = scenetree.findObject(nm)
        if o then used[norm(o:getField("shapeName", 0))] = true end
    end
    local gone = 0
    for _, f in ipairs(FS:findFiles(dir, "mage_*.prefab.json", 0, true, false) or {}) do
        if not read[norm(f)] and C.removeFile(C.lead(f)) then gone = gone + 1 end
    end
    for _, f in ipairs(FS:findFiles(dir, "*.prefab.json", 0, true, false) or {}) do
        if not read[norm(tostring(f))] then
            for sh in (readFile(tostring(f)) or ""):gmatch('"shapeName"%s*:%s*"([^"]+)"') do used[norm(sh)] = true end
        end
    end
    for _, f in ipairs(FS:findFiles(dir, "mage_*.dae", 0, true, false) or {}) do
        if not used[norm(f)] and C.removeFile(C.lead(f)) then gone = gone + 1 end
    end
    local function move(from, to)
        local data = readFile(from)
        return data ~= nil and mr.writeChecked(to, data) and C.removeFile(from)
    end
    for _, f in ipairs(FS:findFiles(dir .. mr.trashDir, "*.dae", 0, true, false) or {}) do
        local back = dir .. C.lead(f):match("([^/]+)$")
        if used[norm(back)] then move(C.lead(f), back) end
    end
    for _, f in ipairs(FS:findFiles(dir .. mr.partDir, "*.dae", 0, true, false) or {}) do
        if not used[norm(f)] and C.removeFile(C.lead(f)) then gone = gone + 1 end
    end
    for _, f in ipairs(FS:findFiles(dir .. mr.partDir, mr.twinPrefix .. "*.json", 0, true, false) or {}) do
        if not used[norm(C.lead(f):gsub("%.json$", ".dae"))] then C.removeFile(C.lead(f)) end
    end
    for _, pattern in ipairs({"mageBAT_*.dae", "mageRA_*.dae"}) do
        for _, f in ipairs(FS:findFiles(dir, pattern, 0, true, false) or {}) do
            if not used[norm(f)] and move(C.lead(f), dir .. mr.trashDir .. C.lead(f):match("([^/]+)$")) then gone = gone + 1 end
        end
    end
    if gone > 0 then
        mr.partFiles = {}
        local sums   = mr.sumsOf(dir)
        for f in pairs(sums.map) do
            if not FS:fileExists(f) then sums.map[f], sums.dirty = nil, true end
        end
        mr.saveSums()
    end
    return gone
end

local function emptyTrash()
    local levelPath = editor.getLevelPath()
    if levelPath == "" then return end
    for _, f in ipairs(FS:findFiles(levelPath .. mr.daeDir .. mr.trashDir, "*.dae", 0, true, false) or {}) do C.removeFile(C.lead(f)) end
end

function mr.partCollision(path)
    local dir = (editor.getLevelPath() .. mr.daeDir .. mr.partDir):lower()
    return C.lead(path):lower():startswith(dir) and 'Visible Mesh Final' or 'Collision Mesh'
end

function mr.newStatic(file, mtx, scale, collision)
    C.collide()
    local obj = createObject('TSStatic')
    obj:setField('shapeName', 0, file)
    obj:setTransform(mtx)
    obj:setScale(scale)
    obj:setField('collisionType', 0, collision or 'Collision Mesh')
    obj:setField('decalType', 0, 'Collision Mesh')
    return obj
end

function mr.kid(file, mtx, scale, collision)
    return {file = file, mtx = mtx, scale = scale, collision = collision or 'Collision Mesh'}
end

function mr.placeGroup(file, name, kids)
    local group = name .. "_parts"
    local lines = {jsonEncode({name = group, class = "SimGroup", groupPosition = "0 0 0"})}
    for k, kid in ipairs(kids) do
        local p       = kid.mtx:getColumn(3)
        local a, b, c = kid.mtx:getColumn(0), kid.mtx:getColumn(1), kid.mtx:getColumn(2)
        local s       = kid.scale
        local e       = {name = mr.partPrefix .. name:sub(#mr.daePrefix + 1) .. "_" .. k, class = "TSStatic", __parent = group, position = {p.x, p.y, p.z},
                         shapeName = kid.file, isRenderEnabled = false}
        if math.abs(a.x - 1) + math.abs(b.y - 1) + math.abs(c.z - 1) > 1e-6 then e.rotationMatrix = {a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z} end
        if math.abs(s.x - 1) + math.abs(s.y - 1) + math.abs(s.z - 1) > 1e-6 then e.scale = {s.x, s.y, s.z} end
        if kid.collision ~= 'Collision Mesh' then e.collisionType = kid.collision end
        lines[#lines + 1] = jsonEncode(e)
    end
    if not mr.writeChecked(file, table.concat(lines, "\n") .. "\n") then return nil, 0 end
    return function(mg)
        local was = scenetree.findObject(name)
        if was then was:delete() end
        C.collide()
        local p    = createObject('Prefab')
        p.filename = String(file)
        p.loadMode = 1
        p:setField('position', '', "0 0 0")
        p:setField('rotation', '', "0 0 1 0")
        p:setField('scale', '', "1 1 1")
        p.canSave              = true
        p.canSaveDynamicFields = true
        p.useGlobalTranslation = false
        p:registerObject(name)
        p:load()
        mg:addObject(p)
        p:setLoadMode(0)
        return true
    end, #kids - 1
end

function mr.placePrefab(file, shell, name, origin, parts)
    local dir, placed = file:match("^(.*/)[^/]*$"), {}
    for _, inst in ipairs(parts) do
        local path = mr.partFile(inst, dir)
        if not path then return nil, 0 end
        placed[#placed + 1] = {p = mr.instOf(inst), path = path}
    end
    local base = MatrixF(true)
    base:setPosition(vec3(origin.x, origin.y, origin.z))
    local kids = {mr.kid(shell, base, vec3(1, 1, 1))}
    for _, e in ipairs(placed) do kids[#kids + 1] = mr.kid(e.path, e.p.mtx, e.p.scale, mr.partCollision(e.path)) end
    return mr.placeGroup(file, name, kids)
end

function mr.stripOf(road)
    local pts, ws     = road.points or {}, road.widths or {}
    local right, left = {}, {}
    for i, p in ipairs(pts) do
        local a, b   = pts[math.max(1, i - 1)], pts[math.min(#pts, i + 1)]
        local tx, ty = b.x - a.x, b.y - a.y
        local l      = math.sqrt(tx * tx + ty * ty)
        local sx, sy = 0.0, 0.0
        if l > 1e-9 then sx, sy = ty / l, -tx / l end
        local h              = (ws[i] or 0.0) / 2.0
        right[#right + 1]    = {p.x + sx * h, p.y + sy * h}
        left[#pts - i + 1]   = {p.x - sx * h, p.y - sy * h}
    end
    for _, q in ipairs(left) do right[#right + 1] = q end
    return right
end

function mr.bulgeOf(road)
    local pts, best = road.points or {}, 0.0
    for i = 2, #pts do
        local p0, p1, p2, p3 = pts[math.max(1, i - 2)], pts[i - 1], pts[i], pts[math.min(#pts, i + 1)]
        local mx             = 0.5 * (p1.x + p2.x) + (p0.x + p3.x - p1.x - p2.x) * -0.0625
        local my             = 0.5 * (p1.y + p2.y) + (p0.y + p3.y - p1.y - p2.y) * -0.0625
        local tx, ty         = p2.x - p1.x, p2.y - p1.y
        local l              = math.sqrt(tx * tx + ty * ty)
        if l > 1e-9 then best = math.max(best, math.abs((mx - p1.x) * ty - (my - p1.y) * tx) / l) end
    end
    return best
end

function mr.reachOf(meshes, strips, from)
    local best = from or 0.0
    for _, sm in ipairs(meshes) do
        for _, v in ipairs(sm.verts or {}) do
            local d = math.huge
            for _, st in ipairs(strips) do
                if C.inRing(st, v.x, v.y) then
                    d = 0.0
                    break
                end
                d = math.min(d, C.ringDist(st, v.x, v.y))
            end
            if d < math.huge then best = math.max(best, d) end
        end
    end
    return best
end

function mr.sameShape(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do
        if type(a[i]) ~= "number" or math.abs(a[i] - b[i]) > mr.twinTol then return false end
    end
    return true
end

function mr.twinRecord(levelPath, twin, frame, origin, shell, parts, reach, vec)
    local dir = levelPath .. mr.daeDir
    local rec = {frame = frame, origin = {x = origin.x, y = origin.y, z = origin.z}, shell = shell, parts = {}, reach = reach, vec = vec}
    for _, inst in ipairs(parts) do
        local path = mr.partFile(inst, dir)
        local p    = mr.poseOf(inst)
        if not (path and p) then return nil end
        local x, y   = C.turn(p.pos.x - frame.x, p.pos.y - frame.y, -frame.r)
        local dx, dy = C.turn(p.dir.x, p.dir.y, -frame.r)
        rec.parts[#rec.parts + 1] = {path = path, x = x, y = y, z = p.pos.z - frame.z, dx = dx, dy = dy, sx = p.scale.x, sy = p.scale.y, sz = p.scale.z}
    end
    if not mr.writeChecked(dir .. mr.partDir .. mr.twinPrefix .. twin .. ".json", jsonEncode(rec)) then return nil end
    return rec
end

function mr.readTwin(levelPath, twin)
    local rec = C.readJson(levelPath .. mr.daeDir .. mr.partDir .. mr.twinPrefix .. twin .. ".json")
    if not rec or type(rec.frame) ~= "table" or type(rec.origin) ~= "table" or type(rec.shell) ~= "string" or type(rec.parts) ~= "table" then return nil end
    for _, k in ipairs({"x", "y", "z", "r"}) do
        if type(rec.frame[k]) ~= "number" then return nil end
    end
    for _, k in ipairs({"x", "y", "z"}) do
        if type(rec.origin[k]) ~= "number" then return nil end
    end
    if type(rec.reach) ~= "number" or type(rec.vec) ~= "table" then return nil end
    for _, p in ipairs(rec.parts) do
        if type(p) ~= "table" or type(p.path) ~= "string" then return nil end
        for _, k in ipairs({"x", "y", "z", "dx", "dy", "sx", "sy", "sz"}) do
            if type(p[k]) ~= "number" then return nil end
        end
    end
    if not readFile(C.lead(rec.shell)) then return nil end
    return rec
end

function mr.placeTwin(file, name, rec, frame)
    local d      = frame.r - rec.frame.r
    local ox, oy = C.turn(rec.frame.x - rec.origin.x, rec.frame.y - rec.origin.y, d)
    local sx, sy = C.turn(0.0, 1.0, d)
    local kids   = {mr.kid(rec.shell, mr.matrixOf(vec3(frame.x - ox, frame.y - oy, frame.z - (rec.frame.z - rec.origin.z)), vec3(sx, sy, 0)), vec3(1, 1, 1))}
    for _, p in ipairs(rec.parts) do
        local x, y      = C.turn(p.x, p.y, frame.r)
        local dx, dy    = C.turn(p.dx, p.dy, frame.r)
        kids[#kids + 1] = mr.kid(p.path, mr.matrixOf(vec3(frame.x + x, frame.y + y, frame.z + p.z), vec3(dx, dy, 0)), vec3(p.sx, p.sy, p.sz), mr.partCollision(p.path))
    end
    return mr.placeGroup(file, name, kids)
end

function mr.cellTag(i)
    return (i < 0) and ("m" .. tostring(-i)) or tostring(i)
end

local function writeNow(file, xml)
    local ok = writeFile(file, xml)
    if ok ~= nil then return ok == true end
    local back = readFile(file)
    return type(back) == "string" and back:gsub("\r\n", "\n") == xml
end

function mr.writeChecked(file, xml)
    local h = mr.held
    if not h then return writeNow(file, xml) end
    if h.map[file] == nil then h.list[#h.list + 1] = file end
    h.map[file] = xml
    return true
end

function mr.drop(file)
    local h = mr.held
    if not h then return C.removeFile(file) end
    if h.map[file] == nil then h.list[#h.list + 1] = file end
    h.map[file] = false
    return true
end

function mr.flush(wait)
    local h = mr.held
    if not h then return nil end
    mr.held = {list = {}, map = {}}
    for _, f in ipairs(h.list) do
        local xml = h.map[f]
        if xml then
            if not writeNow(f, xml) then return f end
        else
            C.removeFile(f)
        end
        if wait then wait() end
    end
    return nil
end

-- =============================================================================
-- UNITS
-- =============================================================================

local sigSkip = {id = true, srcIds = true, presets = true}

local function sigOf(value)
    local parts, seen = {}, {}
    local function put(v, depth)
        local t = type(v)
        if t == "number" then
            parts[#parts + 1] = mr.num(v)
        elseif t == "string" then
            parts[#parts + 1] = v
        elseif t == "boolean" then
            parts[#parts + 1] = v and "T" or "F"
        elseif t == "cdata" then
            parts[#parts + 1] = mr.num(v.x) .. "," .. mr.num(v.y) .. "," .. mr.num(v.z)
        elseif t == "table" then
            if seen[v] or depth > 4 then
                parts[#parts + 1] = "@"
                return
            end
            seen[v]    = true
            local keys = {}
            for k in pairs(v) do
                if not sigSkip[k] then keys[#keys + 1] = k end
            end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            parts[#parts + 1] = "{"
            for _, k in ipairs(keys) do
                parts[#parts + 1] = tostring(k)
                put(v[k], depth + 1)
            end
            parts[#parts + 1] = "}"
        end
    end
    put(value, 0)
    return hashStringSHA256(table.concat(parts, "|"))
end

local function cellOf(road)
    if road.building and road.home then return mr.buildingCell(road.building), road.home end
    if road.chain then
        local lx, ly, hx, hy, lz = math.huge, math.huge, -math.huge, -math.huge, math.huge
        for i, p in ipairs(road.points) do
            lx, ly = math.min(lx, p.x), math.min(ly, p.y)
            hx, hy = math.max(hx, p.x), math.max(hy, p.y)
            lz     = math.min(lz, p.z - (road.depths and road.depths[i] or 0.0))
        end
        return mr.chainCell(road.chain), {x = C.roundTo((lx + hx) / 2.0, 100), y = C.roundTo((ly + hy) / 2.0, 100), z = C.roundTo(lz, 100)}
    end
    local pts = road.points or road.ring
    if not pts or #pts == 0 then return nil end
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(pts) do
        lx, ly = math.min(lx, p.x), math.min(ly, p.y)
        hx, hy = math.max(hx, p.x), math.max(hy, p.y)
    end
    local ix = math.floor((lx + hx) / 2.0 / mr.daeCell)
    local iy = math.floor((ly + hy) / 2.0 / mr.daeCell)
    return mr.cellTag(ix) .. "_" .. mr.cellTag(iy), {x = (ix + 0.5) * mr.daeCell, y = (iy + 0.5) * mr.daeCell, z = 0.0}
end

mr.cellOf = cellOf

local function unitsOf(paths)
    local list = {}
    for _, road in ipairs(paths) do
        local cell, origin = cellOf(road)
        if cell then
            local sig = sigOf(road)
            if mr.isBuilding(cell) then sig = hashStringSHA256(sig .. "|" .. MD.layout()) end
            list[#list + 1] = {
                road = road, cell = cell, origin = origin, sig = sig,
                base = mr.daeName(road.persistentId or road.name or road.id),
            }
        end
    end
    table.sort(list, function(a, b)
        if a.base ~= b.base then return a.base < b.base end
        return a.sig < b.sig
    end)
    local units, seen = {}, {}
    for _, u in ipairs(list) do
        local n      = (seen[u.base] or 0) + 1
        seen[u.base] = n
        u.key        = (n > 1) and (u.base .. "_" .. n) or u.base
        units[u.key] = u
    end
    return units
end

local function sourcesOfCells(ids, cells)
    local out, seen = {}, {}
    for _, road in ipairs(P.collectUnits(ids or {}).paths) do
        if cells[cellOf(road) or ""] then
            for _, sid in ipairs(road.srcIds or {road.id}) do
                if not seen[sid] then
                    seen[sid]     = true
                    out[#out + 1] = sid
                end
            end
        end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

local function nearCells(ids, cells)
    local boxes = {}
    for cell in pairs(cells) do
        local x, y = cell:match("^(m?%d+)_(m?%d+)$")
        if x then
            local ix = tonumber((x:gsub("^m", "-")))
            local iy = tonumber((y:gsub("^m", "-")))
            boxes[#boxes + 1] = {(ix - 1) * mr.daeCell, (iy - 1) * mr.daeCell, (ix + 2) * mr.daeCell, (iy + 2) * mr.daeCell}
        end
    end
    local out = {}
    for _, id in ipairs(ids) do
        local obj  = Store.find(id)
        local near = false
        for i = 0, (obj and obj:getNodeCount() or 0) - 1 do
            local p = obj:getNodePosition(i)
            for _, b in ipairs(boxes) do
                if p.x >= b[1] and p.y >= b[2] and p.x <= b[3] and p.y <= b[4] then near = true end
            end
            if near then break end
        end
        if near then out[#out + 1] = id end
    end
    return out
end

local function contextOf(sel, candidates)
    local cells = {}
    for _, road in ipairs(P.collectUnits(sel).paths) do
        local cell = cellOf(road)
        if cell and not cell:find("^[bc]") and scenetree.findObject(mr.daePrefix .. cell) then cells[cell] = true end
    end
    local out, seen = {}, {}
    for _, id in ipairs(sel) do
        seen[id]      = true
        out[#out + 1] = id
    end
    if next(cells) == nil then return out end
    local idx  = mr.readIndex(editor.getLevelPath())
    local want = {}
    for _, u in pairs(idx and idx.units or {}) do
        if cells[u.cell] then
            if not u.src then
                want = nil
                break
            end
            for _, pid in ipairs(u.src) do want[tostring(pid)] = true end
        end
    end
    if want then
        for _, id in ipairs(candidates) do
            if not seen[id] and want[tostring(P.identOf(id))] then
                seen[id]      = true
                out[#out + 1] = id
            end
        end
        return out
    end
    for _, id in ipairs(sourcesOfCells(nearCells(candidates, cells), cells)) do
        if not seen[id] then
            seen[id]      = true
            out[#out + 1] = id
        end
    end
    return out
end

-- =============================================================================
-- UPDATE
-- =============================================================================

function mr.squareOf(x, y)
    local ix, iy = math.floor(x / mr.daeCell), math.floor(y / mr.daeCell)
    return mr.cellTag(ix) .. "_" .. mr.cellTag(iy), ix, iy
end

function mr.spanOf(meshes)
    local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
    for _, sm in ipairs(meshes) do
        for _, c in ipairs(sm.faces) do
            local v        = sm.verts[c.v + 1]
            lx, ly, hx, hy = math.min(lx, v.x), math.min(ly, v.y), math.max(hx, v.x), math.max(hy, v.y)
        end
    end
    return math.max(hx - lx, hy - ly)
end

function mr.chunk(entries, origin)
    local own       = mr.squareOf(origin.x, origin.y)
    local main, by  = {}, {}
    local tags, cut = {}, false
    for _, b in ipairs(entries) do
        if mr.spanOf(b.meshes) <= mr.daeCell then
            main[#main + 1] = b
        else
            cut        = true
            local mine = {}
            for _, sm in ipairs(b.meshes) do
                local f, split, order = sm.faces, {}, {}
                for k = 1, #f - 2, 3 do
                    local p1, p2, p3  = sm.verts[f[k].v + 1], sm.verts[f[k + 1].v + 1], sm.verts[f[k + 2].v + 1]
                    local tag, ix, iy = mr.squareOf((p1.x + p2.x + p3.x) / 3.0, (p1.y + p2.y + p3.y) / 3.0)
                    local l           = split[tag]
                    if not l then
                        l, order[#order + 1] = {}, tag
                        split[tag]           = l
                        if tag ~= own and not by[tag] then
                            by[tag], tags[#tags + 1] = {tag = tag, ix = ix, iy = iy, entries = {}, map = {}}, tag
                        end
                    end
                    l[#l + 1], l[#l + 2], l[#l + 3] = f[k], f[k + 1], f[k + 2]
                end
                for _, tag in ipairs(order) do
                    local part = (#order == 1) and sm or {verts = sm.verts, uvs = sm.uvs, uvs2 = sm.uvs2, normals = sm.normals, material = sm.material, tint = sm.tint,
                                                          module = sm.module, faces = split[tag]}
                    local into = mine
                    if tag ~= own then
                        local pc = by[tag]
                        into     = pc.map[b]
                        if not into then
                            into                        = {}
                            pc.map[b]                   = into
                            pc.entries[#pc.entries + 1] = {road = b.road, meshes = into, keepNormals = b.keepNormals, secondUv = b.secondUv}
                        end
                    end
                    into[#into + 1] = part
                end
            end
            if #mine > 0 then main[#main + 1] = {road = b.road, meshes = mine, keepNormals = b.keepNormals, secondUv = b.secondUv} end
        end
    end
    if not cut then return entries, {} end
    table.sort(tags)
    if #main == 0 then
        local first = by[table.remove(tags, 1)]
        main        = first and first.entries or {}
    end
    local more = {}
    for _, tag in ipairs(tags) do
        local pc = by[tag]
        more[#more + 1] = {tag = tag, entries = pc.entries, origin = {x = (pc.ix + 0.5) * mr.daeCell, y = (pc.iy + 0.5) * mr.daeCell, z = origin.z}}
    end
    return main, more
end

mr.lodSizes = {near = 60, far = 10, null = 5}
mr.partLod  = {near = 10, null = 5}
mr.farKeep  = {balcony = true, stairs = true, pillar = true, corner = true, pilaster = true, awning = true, plinth = true, course = true, roofborder = true, roof = true}

function mr.farOf(road, plan, cache, rest)
    local ms = nil
    if road.windows then
        local cfg, r = {}, {}
        for k, v in pairs(road.windows) do cfg[k] = v end
        for k, v in pairs(road) do r[k] = v end
        cfg.lod, r.windows = "far", cfg
        ms                 = O.buildAs(road, r, plan, P.buildUnit, cache)
        ms                 = ms and (mr.splitParts(ms)) or nil
    end
    local far = {}
    for _, sm in ipairs(ms or rest) do
        if not sm.kind or mr.farKeep[sm.kind] then far[#far + 1] = sm end
    end
    return far
end

function mr.addEntries(entries, road, key, meshes)
    local own, mods, mods2 = {}, {}, {}
    for _, sm in ipairs(meshes) do
        local list = (not sm.module and own) or (sm.uvs2 and mods2) or mods
        list[#list + 1] = sm
    end
    if #own > 0 then entries[#entries + 1] = {road = road, meshes = own} end
    if #mods > 0 then entries[#entries + 1] = {road = {persistentId = key .. "_modules"}, meshes = mods, keepNormals = true} end
    if #mods2 > 0 then entries[#entries + 1] = {road = {persistentId = key .. "_modules_uv"}, meshes = mods2, keepNormals = true, secondUv = true} end
end

local function bake(ids, origin)
    if not G.getStyleCfg() then P.loadStyles() end
    if not G.getStyleCfg() then return nil, tostring(G.getStyleErr()) end
    local paths   = P.collectUnits(ids).paths
    local plan    = O.plan(paths)
    local cache   = {}
    local entries = {}
    for k, road in ipairs(paths) do
        local meshes = O.build(road, plan, P.keptUnit, cache)
        if meshes then
            for _, sm in ipairs(meshes) do
                if sm.module or sm.material == MD.darkMat or tostring(sm.material):find("^mage_tint_") then P.needMat(sm.material, true) end
            end
            mr.addEntries(entries, road, mr.daeName(road.persistentId or road.name or road.id) .. "_" .. k, P.keptWalls(meshes))
        end
    end
    if #entries == 0 then return nil, tr("nothing to build") end
    local xml, _, tris = mr.buildDae(entries, origin)
    return xml, tris
end

local function savePrefab(file, shell)
    local name  = Sim.getUniqueName("mage_export_prefab")
    local group = SimGroup()
    group:setField("groupPosition", "", "0 0 0")
    group:registerObject(Sim.getUniqueName(name .. "_parts"))
    local obj = mr.newStatic(shell, MatrixF(true), vec3(1, 1, 1))
    obj:setCanSave(true)
    obj:registerObject(Sim.getUniqueName("mage_export_shape"))
    group:addObject(obj)
    local prefab = Prefab()
    prefab:setTransform(MatrixF(true))
    prefab:registerObject(name)
    scenetree.MissionGroup:addObject(prefab)
    prefab:setChildGroup(name, group)
    local ok = prefab:save(file, false)
    prefab:delete()
    return ok ~= false
end

local function ownCell(o, cell, levelPath)
    local whole = o:getClassName() == "Prefab"
    local file  = o:getField(whole and "filename" or "shapeName", 0)
    return norm(file or "") == norm(levelPath .. mr.daeDir .. "mage_" .. cell .. (whole and ".prefab.json" or ".dae"))
end

local function removeCell(cell, levelPath, pieces)
    for _, nm in ipairs(pieces or {}) do
        local po = scenetree.findObject(mr.daePrefix .. nm)
        if levelPath then mr.drop(levelPath .. mr.daeDir .. "mage_" .. nm .. ".dae") end
        if po then
            po:delete()
            C.collide()
        end
    end
    if not cell then return false end
    local o = scenetree.findObject(mr.daePrefix .. cell)
    if levelPath then
        mr.drop(levelPath .. mr.daeDir .. "mage_" .. cell .. ".dae")
        mr.drop(levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json")
    end
    if o then
        o:delete()
        C.collide()
        return true
    end
    return false
end

local job = nil

local function placeReady(all)
    local r = job.ready
    while #r > 0 and (all or job.one or os.clock() < job.stop) do
        local st = table.remove(r, 1)
        if mr.placeStatic(st.file, st.name, st.pos) then job.fresh = job.fresh + 1 end
        job.one = false
    end
end

local function breathe()
    if os.clock() >= job.stop then coroutine.yield() end
end

local function settle(all)
    local bad = mr.flush(breathe)
    if bad then return bad end
    for _, st in ipairs(job.statics) do job.ready[#job.ready + 1] = st end
    job.statics, job.flushAt = {}, os.clock() + mr.flushEvery
    if all then placeReady(true) end
    return nil
end

local function pause(k, n)
    job.k, job.n = k, n
    if os.clock() >= job.flushAt then
        local bad = settle(false)
        if bad then return bad end
    end
    job.one = true
    placeReady(false)
    if os.clock() > job.stop then coroutine.yield() end
    return nil
end

local function run(ids, full)
    if not G.getStyleCfg() then P.loadStyles() end
    if not G.getStyleCfg() then return tostring(G.getStyleErr()), false end
    if not G.curbMaterialName() then return tr("curb.material is not set in the styles config"), false end
    local levelPath = editor.getLevelPath()
    if levelPath == "" then return "no level path", false end
    local t0 = os.clock()

    local all, seen = {}, {}
    for _, list in ipairs({ids or {}, Store.list()}) do
        for _, id in ipairs(list) do
            if not seen[id] then
                seen[id]      = true
                all[#all + 1] = id
            end
        end
    end
    local paths   = P.collectUnits(all).paths
    local units   = unitsOf(paths)
    local plan    = O.plan(paths)
    local baseSig = {}
    for _, u in pairs(units) do baseSig[u.road] = u.sig end
    for _, u in pairs(units) do
        local nbs = plan.neighbors[u.road]
        if nbs and #nbs > 0 then
            local parts = {u.sig}
            for _, nb in ipairs(nbs) do parts[#parts + 1] = baseSig[nb] or "" end
            u.sig = hashStringSHA256(table.concat(parts, "|"))
        end
    end
    local buildCache = {}
    local indexPath  = levelPath .. mr.daeDir .. mr.indexFile
    local cfgSig     = sigOf({cfg = G.getStyleCfg(), version = mr.indexVersion, cell = mr.daeCell})
    local prev       = mr.readIndex(levelPath)
    local old        = (not full) and prev or nil
    if not old or old.version ~= mr.indexVersion or old.config ~= cfgSig then
        old, full = nil, true
    end
    local wasPieces  = prev and prev.pieces or {}
    local pieces     = {}
    if not full then
        for cell, list in pairs(wasPieces) do pieces[cell] = list end
    end

    local byCell = {}
    for _, u in pairs(units) do
        local c = byCell[u.cell]
        if not c then
            c              = {origin = u.origin, units = {}}
            byCell[u.cell] = c
        end
        c.units[#c.units + 1] = u
    end

    local dirty, changed = {}, 0
    if full then
        for cell in pairs(byCell) do dirty[cell] = true end
        changed = tableSize(units)
    else
        for key, u in pairs(units) do
            local o = old.units[key]
            if not o or o.sig ~= u.sig or o.cell ~= u.cell then
                dirty[u.cell] = true
                if o and o.cell then dirty[o.cell] = true end
                changed = changed + 1
            end
        end
        for key, o in pairs(old.units) do
            if not units[key] then
                dirty[o.cell] = true
                changed       = changed + 1
            end
        end
        for cell in pairs(byCell) do
            local o = scenetree.findObject(mr.daePrefix .. cell)
            if not o or (mr.isBuilding(cell) and o:getClassName() ~= "Prefab") then dirty[cell] = true end
        end
    end

    local order = tableKeysSorted(dirty)
    local est   = 0
    for _, cell in ipairs(order) do
        if mr.isBuilding(cell) then est = est + 1 end
    end
    local steps = mr.progressSteps
    local w1    = (est > 0) and mr.shares[1] or 1.0
    local function share(from, span, k, n)
        return math.min(steps, math.floor(steps * (from + span * (k - 1) / math.max(1, n))))
    end
    local function placing(pass, k, n)
        local a = mr.shares[2]
        return (pass == 0) and share(w1, a, k, n) or share(w1 + a, mr.shares[3], k, n)
    end

    local rebuilt, removed, placed, skipped, tris = 0, 0, 0, 0, 0
    local objects, shared                         = 0, 0
    local failed                                  = {}
    local empty                                   = {}
    local twins                                   = {}
    local B                                       = require("editor/mage/modules/Building")
    local queue                                   = {}
    local function later(cell, fn)
        queue[#queue + 1] = {name = mr.daePrefix .. cell, file = levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json", fn = fn, fresh = not scenetree.findObject(mr.daePrefix .. cell)}
    end
    local function twinOf(c)
        local road             = c.units[1].road
        local home             = road.building and B.ofKey(road.building)
        local text, frame, vec = nil, nil, nil
        if home then text, frame, vec = B.twinOf(home) end
        if not text then return nil end
        return hashStringSHA256(text .. "|" .. MD.layout() .. "|" .. cfgSig):sub(1, 24), frame, vec
    end
    local function roomOf(c, cell)
        local room = math.huge
        for _, u in ipairs(c.units) do
            for _, nb in ipairs(plan.neighbors[u.road] or {}) do
                if cellOf(nb) ~= cell then room = math.min(room, C.ringGap(mr.stripOf(u.road), mr.stripOf(nb)) - mr.bulgeOf(nb)) end
            end
        end
        return room
    end
    for k, cell in ipairs(order) do
        local bad = pause(share(0.0, w1, k, #order), steps)
        if bad then return tr("could not write %s", bad), false end
        local c                = byCell[cell]
        local entries          = {}
        local farEntries       = {}
        local parts            = {}
        local split            = mr.isBuilding(cell)
        local twin, frame, vec = nil, nil, nil
        if split and c then twin, frame, vec = twinOf(c) end
        local rec    = twin and (twins[twin] or (not full and mr.readTwin(levelPath, twin)) or nil)
        local reused = false
        local room   = twin and roomOf(c, cell)
        if rec and (room <= rec.reach + mr.twinRoom or not mr.sameShape(rec.vec, vec)) then rec, twin = nil, nil end
        if rec then
            twins[twin] = rec
            later(cell, function() return mr.placeTwin(levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json", mr.daePrefix .. cell, rec, frame) end)
            mr.drop(levelPath .. mr.daeDir .. "mage_" .. cell .. ".dae")
            shared, reused = shared + 1, true
        end
        local strips, reach = {}, 0.0
        if c and not reused then
            table.sort(c.units, function(a, b) return a.key < b.key end)
            for _, u in ipairs(c.units) do
                local meshes, err = O.build(u.road, plan, P.keptUnit, buildCache)
                if twin then
                    strips[#strips + 1] = mr.stripOf(u.road)
                    reach               = math.max(reach, mr.reachOf((buildCache[u.road] and buildCache[u.road].meshes) or meshes or {}, {strips[#strips]}))
                end
                if not meshes or #meshes == 0 then empty[u.key] = true end
                if not meshes then
                    skipped = skipped + 1
                    if err == P.buildError then failed[cell] = true end
                else
                    for _, sm in ipairs(meshes) do
                        if sm.module or sm.material == MD.darkMat or tostring(sm.material):find("^mage_tint_") then P.needMat(sm.material, true) end
                    end
                    meshes = P.keptWalls(meshes)
                    if split then
                        local found
                        meshes, found = mr.splitParts(meshes)
                        for _, inst in ipairs(found) do parts[#parts + 1] = inst end
                        mr.addEntries(farEntries, u.road, u.key, mr.farOf(u.road, plan, buildCache, meshes))
                    end
                    mr.addEntries(entries, u.road, u.key, meshes)
                end
            end
        end
        if reused then
            rebuilt = rebuilt + 1
        elseif failed[cell] then
            log('W', logTag, "kept the previous build of area " .. cell)
            pieces[cell] = wasPieces[cell]
        elseif #entries == 0 and #parts == 0 then
            if removeCell(cell, levelPath, wasPieces[cell]) then removed = removed + 1 end
            pieces[cell] = nil
        else
            local more = {}
            if not split then entries, more = mr.chunk(entries, c.origin) end
            local origin    = c.origin
            local file      = levelPath .. mr.daeDir .. "mage_" .. cell .. ".dae"
            if twin and room <= reach + mr.twinRoom then twin = nil end
            if twin then file = levelPath .. mr.daeDir .. mr.partDir .. mr.twinPrefix .. twin .. ".dae" end
            local lod       = split and {near = mr.lodSizes.near, far = mr.lodSizes.far, null = mr.lodSizes.null, farEntries = farEntries} or nil
            local xml, _, t = mr.buildDae(entries, origin, lod)
            if not mr.writeChecked(file, xml) then
                local status = tr("could not write %s", file)
                log('E', logTag, status)
                return status, false
            end
            local rec = twin and mr.twinRecord(levelPath, twin, frame, origin, file, parts, reach, vec)
            if rec then
                twins[twin] = rec
                mr.drop(levelPath .. mr.daeDir .. "mage_" .. cell .. ".dae")
                later(cell, function() return mr.placeTwin(levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json", mr.daePrefix .. cell, rec, frame) end)
            elseif twin then
                local status = tr("could not write %s", levelPath .. mr.daeDir .. mr.partDir .. mr.twinPrefix .. twin .. ".json")
                log('E', logTag, status)
                return status, false
            elseif split or #parts > 0 then
                later(cell, function() return mr.placePrefab(levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json", file, mr.daePrefix .. cell, origin, parts) end)
            else
                local pf = levelPath .. mr.daeDir .. "mage_" .. cell .. ".prefab.json"
                mr.drop(pf)
                job.statics[#job.statics + 1] = {file = file, name = mr.daePrefix .. cell, pos = vec3(origin.x, origin.y, origin.z)}
                local names, made             = {}, {}
                for _, pc in ipairs(more) do
                    local nm          = cell .. "_p" .. pc.tag
                    local pfile       = levelPath .. mr.daeDir .. "mage_" .. nm .. ".dae"
                    local pxml, _, pt = mr.buildDae(pc.entries, pc.origin)
                    if not mr.writeChecked(pfile, pxml) then
                        local status = tr("could not write %s", pfile)
                        log('E', logTag, status)
                        return status, false
                    end
                    job.statics[#job.statics + 1] = {file = pfile, name = mr.daePrefix .. nm, pos = vec3(pc.origin.x, pc.origin.y, pc.origin.z)}
                    names[#names + 1], made[nm]   = nm, true
                    t                             = t + pt
                end
                local gone = {}
                for _, nm in ipairs(wasPieces[cell] or {}) do
                    if not made[nm] then gone[#gone + 1] = nm end
                end
                if #gone > 0 then removeCell(nil, levelPath, gone) end
                pieces[cell] = (#names > 0) and names or nil
            end
            rebuilt, tris = rebuilt + 1, tris + t
        end
    end

    if full then
        local names = scenetree.findClassObjects("TSStatic") or {}
        for _, nm in ipairs(scenetree.findClassObjects("Prefab") or {}) do names[#names + 1] = nm end
        local kept = {}
        for _, list in pairs(pieces) do
            for _, nm in ipairs(list) do kept[nm] = true end
        end
        for _, nm in ipairs(names) do
            local cell = nm:startswith(mr.daePrefix) and nm:sub(#mr.daePrefix + 1)
            local obj  = cell and not byCell[cell] and not kept[cell] and scenetree.findObject(nm)
            if obj and ownCell(obj, cell, levelPath) and removeCell(cell, levelPath, wasPieces[cell]) then removed = removed + 1 end
            for _, prefix in ipairs(mr.legacyPrefixes) do
                if nm:startswith(prefix) then
                    local o = scenetree.findObject(nm)
                    if o then
                        o:delete()
                        C.collide()
                        removed = removed + 1
                    end
                end
            end
        end
    end

    job.phase = 2
    local bad = settle(true)
    if bad then return tr("could not write %s", bad), false end
    for _, q in ipairs(queue) do
        local o = scenetree.findObject(q.name)
        if o then o:delete() end
    end
    for k, q in ipairs(queue) do
        bad = pause(placing(0, k, #queue), steps)
        if bad then return tr("could not write %s", bad), false end
        q.spawn, q.parts = q.fn()
        if not q.spawn then
            local status = tr("could not write %s", q.file)
            log('E', logTag, status)
            return status, false
        end
    end
    bad = settle(true)
    if bad then return tr("could not write %s", bad), false end
    local mg = scenetree.MissionGroup
    for k, q in ipairs(queue) do
        pause(placing(1, k, #queue), steps)
        if not q.spawn(mg) then
            local status = tr("could not write %s", q.file)
            log('E', logTag, status)
            return status, false
        end
        if q.fresh then placed = placed + 1 end
        objects = objects + q.parts
    end
    bad = settle(true)
    if bad then return tr("could not write %s", bad), false end
    mr.held = nil
    placed  = placed + job.fresh

    if (rebuilt + removed) > 0 then editor.setDirty() end

    local saved, shown = {}, {}
    for key, u in pairs(units) do
        if not failed[u.cell] and not empty[key] and scenetree.findObject(mr.daePrefix .. u.cell) then
            for _, sid in ipairs(u.road.srcIds or {u.road.id}) do shown[#shown + 1] = sid end
        end
        if not failed[u.cell] then
            local src = {}
            for _, sid in ipairs(u.road.srcIds or {u.road.id}) do src[#src + 1] = P.identOf(sid) end
            table.sort(src)
            saved[key] = {cell = u.cell, sig = u.sig, src = src}
        end
    end
    local indexOk = C.writeJson(indexPath, {version = mr.indexVersion, config = cfgSig, units = saved, pieces = next(pieces) and pieces or nil})

    mr.saveSums()
    local swept = mr.sweepFiles(levelPath)
    local status
    if #order == 0 then
        status = tr("everything is up to date")
    else
        status = tr(full and "rebuilt all: %d changed, %d areas rebuilt, %d triangles"
                          or "updated: %d changed, %d areas rebuilt, %d triangles", changed, rebuilt, tris)
        if removed > 0 then status = status .. ", " .. tr("%d empty areas removed", removed) end
        if placed > 0 then status = status .. ", " .. tr("%d new area objects", placed) end
        if objects > 0 then status = status .. ", " .. tr("%d windows, doors and other parts placed as their own objects", objects) end
        if shared > 0 then status = status .. ", " .. tr("%d buildings use a model already built for a copy of them", shared) end
        if skipped > 0 then status = status .. ", " .. tr("%d skipped", skipped) end
        status = status .. string.format(" - %.1f s", os.clock() - t0)
    end
    if swept > 0 then status = status .. ", " .. tr("%d files no longer used removed", swept) end
    if not indexOk then status = status .. " " .. tr("(could not save the index - the next update rebuilds everything)") end
    return status, true, shown
end

local function start(ids, full)
    require("editor/mage/modules/Building").hold(true)
    C.holdMaterials(true)
    mr.held = {list = {}, map = {}}
    job     = {k = 0, n = 0, phase = 1, stop = 0.0, statics = {}, ready = {}, fresh = 0, one = false, flushAt = os.clock() + mr.flushEvery}
    job.co  = coroutine.create(function() return xpcall(run, debug.traceback, ids, full) end)
end

local function step(budget)
    job.stop                         = os.clock() + budget
    local _, ok, status, done, shown = coroutine.resume(job.co)
    if coroutine.status(job.co) ~= "dead" then return false end
    job, mr.held = nil, nil
    C.holdMaterials(false)
    require("editor/mage/modules/Building").hold(false)
    if not ok then error(status, 0) end
    return true, status, done, shown
end

local function abort()
    if not job then return end
    job, mr.held = nil, nil
    C.holdMaterials(false)
    require("editor/mage/modules/Building").hold(false)
end

local function update(ids, full)
    start(ids, full)
    while true do
        local fin, status, done, shown = step(math.huge)
        if fin then return status, done, shown end
    end
end

local function progress()
    if not job then return nil end
    return job.k, job.n, job.phase
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.budget         = 0.25
M.update         = update
M.start          = start
M.step           = step
M.progress       = progress
M.abort          = abort
M.bake           = bake
M.savePrefab     = savePrefab
M.emptyTrash     = emptyTrash
M.sourcesOfCells = sourcesOfCells
M.contextOf      = contextOf

return M
