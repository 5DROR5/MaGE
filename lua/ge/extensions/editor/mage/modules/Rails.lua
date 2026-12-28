-- =============================================================================
-- MaGE - bridge fences built from the game's own modules, bent along the deck edges
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C       = require("editor/mage/core/Common")
local Modules = require("editor/mage/core/Modules")
local Structs = require("editor/mage/modules/Structs")
local BA      = require("editor/mage/modules/BuildingArchitect")

-- =============================================================================
-- STYLES
-- =============================================================================

local plainId  = "parapet"
local sides    = 12
local bendTol  = 0.02
local bendCos  = math.cos(math.rad(0.5))
local bendRise = 0.005

local known = {}
local mats  = {}

local function cfg()
    return Structs.config().rails or {gap = 0.05, list = {}}
end

local function has(path)
    if known[path] == nil then known[path] = FS:fileExists(path) == true end
    return known[path]
end

local function usable(st)
    if not st.parts then return true end
    for _, p in ipairs(st.parts) do
        if (p.dae and not has(p.dae)) or (p.ends and not has(p.ends)) or ((p.box or p.tube) and not Structs.vanMat(p.mat)) then return false end
    end
    return true
end

local function list()
    local out = {}
    for _, st in ipairs(cfg().list) do
        if usable(st) then out[#out + 1] = st end
    end
    return out
end

local function byId(id)
    for _, st in ipairs(cfg().list) do
        if st.id == id then return usable(st) and st or nil end
    end
    return nil
end

local function defaultOf(lookId)
    local st = Structs.styleOf(lookId)
    if byId(st.rail or "") then return st.rail end
    return byId(cfg().fallback or "") and cfg().fallback or plainId
end

local function styleFor(railId, kind, lookId)
    if kind ~= "bridge" then return byId(plainId) end
    return byId(railId or "") or byId(defaultOf(lookId))
end

-- =============================================================================
-- MATERIALS
-- =============================================================================

local function srcNear(path, name)
    local dir = path:match("^(.*/)")
    while dir and #dir > 1 do
        for _, f in ipairs(FS:findFiles(dir, "*.materials.json", 0, true, false) or {}) do
            local file = C.lead(f)
            if C.matDef(C.readJson(file) or {}, name) then return file end
        end
        if dir:lower():match("^/levels/[^/]+/$") or dir:lower() == "/art/" then break end
        dir = dir:match("^(.*/)[^/]+/$")
    end
    local e = BA.vanilla().byMat[name]
    return e and e.src or nil
end

local function register(path, m)
    for _, sm in ipairs(m.meshes) do
        local name = sm.material
        local key  = (C.levelDir() or "") .. "|" .. name
        if mats[key] == nil then
            mats[key] = false
            if not Modules.levelMats[name] and not scenetree.findObject(name) then
                local src = srcNear(path, name)
                if src then Modules.levelMats[name], mats[key] = src, src end
            end
        end
    end
end

-- =============================================================================
-- MODELS
-- =============================================================================

local function shape(p, path)
    local m = Modules.model(path)
    if not m then return nil end
    register(path, m)
    local ax  = (p.along == "y") and "y" or "x"
    local lat = (ax == "y") and "x" or "y"
    return {m = m, ax = ax, lo = m.lo[ax], len = m.hi[ax] - m.lo[ax], latLo = m.lo[lat], latHi = m.hi[lat]}
end

local made = {}

local function face(sm, pts, n, uvs)
    local function tri(a, b, c)
        local pa, pb, pc = pts[a], pts[b], pts[c]
        local e1         = {pb[1] - pa[1], pb[2] - pa[2], pb[3] - pa[3]}
        local e2         = {pc[1] - pa[1], pc[2] - pa[2], pc[3] - pa[3]}
        local cx         = e1[2] * e2[3] - e1[3] * e2[2]
        local cy         = e1[3] * e2[1] - e1[1] * e2[3]
        local cz         = e1[1] * e2[2] - e1[2] * e2[1]
        if cx * n[1] + cy * n[2] + cz * n[3] > 0 then b, c = c, b end
        for _, k in ipairs({a, b, c}) do
            local i           = #sm.verts
            sm.verts[i + 1]   = {x = pts[k][1], y = pts[k][2], z = pts[k][3]}
            sm.normals[i + 1] = {x = n[1], y = n[2], z = n[3]}
            sm.uvs[i + 1]     = {u = uvs[k][1], v = uvs[k][2]}
            sm.faces[#sm.faces + 1] = {v = i, n = i, u = i}
        end
    end
    tri(1, 2, 3)
    tri(1, 3, 4)
end

local function synth(p)
    local key = (C.levelDir() or "") .. C.encode(p)
    if made[key] then return made[key] end
    local look   = Structs.vanMat(p.mat)
    local len    = tonumber(p.len)
    local L      = len or look.u
    local x0, x1 = len and -L / 2.0 or 0.0, len and L / 2.0 or L
    local U      = L / look.u
    local sm     = {verts = {}, normals = {}, uvs = {}, faces = {}, material = look.mat}
    if p.box then
        local y0, z0, y1, z1 = p.box[1], p.box[2], p.box[3], p.box[4]
        local V              = look.v
        face(sm, {{x0, y0, z1}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z1}}, {0, 0, 1}, {{0, y0 / V}, {U, y0 / V}, {U, y1 / V}, {0, y1 / V}})
        face(sm, {{x0, y1, z0}, {x1, y1, z0}, {x1, y1, z1}, {x0, y1, z1}}, {0, 1, 0}, {{0, z0 / V}, {U, z0 / V}, {U, z1 / V}, {0, z1 / V}})
        face(sm, {{x0, y0, z0}, {x0, y0, z1}, {x1, y0, z1}, {x1, y0, z0}}, {0, -1, 0}, {{0, z0 / V}, {0, z1 / V}, {U, z1 / V}, {U, z0 / V}})
        for _, x in ipairs({x0, x1}) do
            local u0, u1 = y0 / look.u, y1 / look.u
            face(sm, {{x, y0, z0}, {x, y1, z0}, {x, y1, z1}, {x, y0, z1}}, {(x == x0) and -1 or 1, 0, 0}, {{u0, z0 / V}, {u1, z0 / V}, {u1, z1 / V}, {u0, z1 / V}})
        end
    else
        local y, z, r = p.tube[1], p.tube[2], p.tube[3]
        local n       = sides
        for k = 0, n - 1 do
            local a0, a1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
            local am     = (a0 + a1) / 2
            local c0, s0 = math.cos(a0), math.sin(a0)
            local c1, s1 = math.cos(a1), math.sin(a1)
            local v0, v1 = r * a0 / look.v, r * a1 / look.v
            face(sm, {{x0, y + r * c0, z + r * s0}, {x1, y + r * c0, z + r * s0}, {x1, y + r * c1, z + r * s1}, {x0, y + r * c1, z + r * s1}}, {0, math.cos(am), math.sin(am)},
                 {{0, v0}, {U, v0}, {U, v1}, {0, v1}})
        end
    end
    local lo = {x = math.huge, y = math.huge, z = math.huge}
    local hi = {x = -math.huge, y = -math.huge, z = -math.huge}
    for _, v in ipairs(sm.verts) do
        lo.x, lo.y, lo.z = math.min(lo.x, v.x), math.min(lo.y, v.y), math.min(lo.z, v.z)
        hi.x, hi.y, hi.z = math.max(hi.x, v.x), math.max(hi.y, v.y), math.max(hi.z, v.z)
    end
    local s   = {m = {meshes = {sm}, lo = lo, hi = hi}, ax = "x", lo = x0, len = L, latLo = lo.y, latHi = hi.y}
    made[key] = s
    return s
end

local function partOf(p)
    if p.box or p.tube then
        local s = synth(p)
        return {main = s, alts = {s}, period = s.len, road = 1, inset = -cfg().gap, z = 0.0, post = p.post == true, every = tonumber(p.every)}
    end
    local main = shape(p, p.dae)
    if not main then return nil end
    local alts = {main}
    for _, a in ipairs(p.alt or {}) do
        local s = has(a) and shape(p, a)
        if s then alts[#alts + 1] = s end
    end
    return {main = main, alts = alts, ends = p.ends and shape(p, p.ends) or nil, period = tonumber(p.period) or main.len, road = (tonumber(p.road) or 1) < 0 and -1 or 1,
            inset = tonumber(p.inset) or 0.0, z = tonumber(p.z) or 0.0, post = p.post == true, sym = p.sym == true, every = tonumber(p.every)}
end

local function footprint(st, dims)
    if not (st and st.parts) then return (dims and dims.thickness) or 0.0 end
    local gap, out = cfg().gap, 0.0
    for _, p in ipairs(st.parts) do
        local pt = partOf(p)
        if pt then
            local s  = pt.main
            local hi = math.max(pt.road * s.latLo, pt.road * s.latHi)
            out      = math.max(out, gap + pt.inset + hi)
        end
    end
    return out
end

-- =============================================================================
-- EDGE
-- =============================================================================

local nz = C.nz

local function edge(stations, dists, tangents, np, c)
    local function at(s)
        local lo, hi = 1, np - 1
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            if dists[mid] <= s then lo = mid else hi = mid - 1 end
        end
        local j    = lo
        local span = dists[j + 1] - dists[j]
        local f    = (span > 1e-12) and math.max(0.0, math.min(1.0, (s - dists[j]) / span)) or 0.0
        local A, B = stations[j], stations[j + 1]
        local up   = nz((A.down + (B.down - A.down) * f) * -1.0)
        local sd   = nz(A.side + (B.side - A.side) * f)
        sd         = nz(sd - up * sd:dot(up))
        local out  = (c == 1) and sd * -1.0 or sd
        local ch   = A.chamfer + (B.chamfer - A.chamfer) * f
        local o    = A.top[c] + (B.top[c] - A.top[c]) * f + up * ch
        local t    = nz(tangents[j] + (tangents[j + 1] - tangents[j]) * f)
        return o, t, out * -1.0, up
    end
    return at
end

-- =============================================================================
-- PLACING
-- =============================================================================

local function emit(out, pt, s, at, sa, sb, turn, gap, bends)
    local _, t, inw, up = at((sa + sb) / 2.0)
    local road          = pt.road * (turn and -1 or 1)
    local along         = turn and -1 or 1
    local ea, el        = t * along, inw * road
    local det           = (s.ax == "x") and ea:dot(el:cross(up)) or el:dot(ea:cross(up))
    if det < 0 then
        if pt.sym then road = -road else along = -along end
    end
    local span = sb - sa
    local ay   = s.ax == "y"
    local cuts = {}
    for _, d in ipairs(bends or {}) do
        if d > sa + bendTol and d < sb - bendTol then
            local u = (d - sa) / span
            if along < 0 then u = 1.0 - u end
            cuts[#cuts + 1] = s.lo + u * pt.period
        end
    end
    local m = (#cuts > 0) and Modules.cutAt(s.m, s.ax, cuts) or s.m
    for _, sm in ipairs(m.meshes) do
        local r = {verts = {}, normals = {}, uvs = sm.uvs, uvs2 = sm.uvs2, faces = sm.faces, material = sm.material, module = true, tint = sm.tint, rail = true}
        for i, v in ipairs(sm.verts) do
            local u = ((ay and v.y or v.x) - s.lo) / pt.period
            if along < 0 then u = 1.0 - u end
            local q, tq, iq, uq = at(sa + u * span)
            local w             = q + iq * (gap + pt.inset + road * (ay and v.x or v.y)) + uq * (v.z - pt.z)
            local n             = sm.normals[i]
            r.verts[i]          = vec3(w.x, w.y, w.z)
            r.normals[i]        = nz(tq * ((ay and n.y or n.x) * along) + iq * ((ay and n.x or n.y) * road) + uq * n.z)
        end
        out[#out + 1] = r
    end
end

local function bendsOf(stations, dists, np)
    local out = {}
    for j = 2, np - 1 do
        local a = nz(C.flat(stations[j].top[1] - stations[j - 1].top[1]))
        local b = nz(C.flat(stations[j + 1].top[1] - stations[j].top[1]))
        if a:dot(b) < bendCos or math.abs((stations[j].top[1].z - stations[j - 1].top[1].z) / math.max(1e-9, dists[j] - dists[j - 1])
                                          - (stations[j + 1].top[1].z - stations[j].top[1].z) / math.max(1e-9, dists[j + 1] - dists[j])) > bendRise then
            out[#out + 1] = dists[j]
        end
    end
    return out
end

local function pick(seed, k, n)
    local h = (seed * 31 + k * 7919) % 2147483647
    h       = (h * 48271) % 2147483647
    return (h % n) + 1
end

local function build(stations, dists, tangents, np, st, only, seam, seed, cut)
    if not (st and st.parts) or np < 2 then return nil end
    local parts = {}
    for _, p in ipairs(st.parts) do
        local pt = partOf(p)
        if pt then parts[#parts + 1] = pt end
    end
    if #parts == 0 then return nil end
    local nc   = #stations[1].top
    local cols = {1, nc}
    if only then cols = {(only == "right") and 1 or nc} end
    local s0   = dists[1]
    local len  = dists[np] - s0
    local gap  = cfg().gap
    local out  = {}
    local main = nil
    for _, pt in ipairs(parts) do
        if not pt.post then main = main or pt end
    end
    if not main or len < 0.2 then return nil end
    local n     = math.max(1, math.floor(len / main.period + 0.5))
    local bends = bendsOf(stations, dists, np)
    for _, c in ipairs(cols) do
        local at = edge(stations, dists, tangents, np, c)
        for _, pt in ipairs(parts) do
            if pt.post then
                local m    = pt.every and math.max(1, math.floor(len / pt.every + 0.5)) or n
                local step = len / m
                local last = seam and (m - 1) or m
                for k = 0, last do
                    local sk = s0 + k * step
                    local s  = pt.main
                    local a0 = sk + s.lo
                    local a1 = a0 + pt.period
                    if a0 < s0 then a0, a1 = s0, s0 + pt.period end
                    if a1 > s0 + len then a0, a1 = s0 + len - pt.period, s0 + len end
                    if not (cut and (cut(at(a0)) or cut(at(a1)))) then emit(out, pt, s, at, a0, a1, false, gap) end
                end
            else
                local m = math.max(1, math.floor(len / pt.period + 0.5))
                local l = len / m
                for k = 1, m do
                    local sa, sb = s0 + (k - 1) * l, s0 + k * l
                    local ends   = pt.ends and not seam and m >= 2 and (k == 1 or k == m)
                    local s      = ends and pt.ends or pt.alts[pick(seed, k + c, #pt.alts)]
                    local ia, ib = cut and cut(at(sa)) or false, cut and cut(at(sb)) or false
                    if not (ia or ib or (cut and cut(at((sa + sb) / 2.0)))) then
                        emit(out, pt, s, at, sa, sb, ends and k == 1, gap, bends)
                    elseif ia ~= ib then
                        local lo, hi = sa, sb
                        for _ = 1, 16 do
                            local mid = (lo + hi) / 2.0
                            if (cut(at(mid)) or false) == ia then lo = mid else hi = mid end
                        end
                        local a0, a1 = sa, lo
                        if ia then a0, a1 = hi, sb end
                        if a1 - a0 > 0.25 then emit(out, pt, s, at, a0, a1, ends and k == 1, gap, bends) end
                    end
                end
            end
        end
    end
    return out
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.list      = list
M.byId      = byId
M.defaultOf = defaultOf
M.styleFor  = styleFor
M.footprint = footprint
M.build     = build

return M
