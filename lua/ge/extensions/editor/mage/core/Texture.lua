-- =============================================================================
-- MaGE - texture choices: value format, placement, sources and saved configurations
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local libFile  = "/settings/mage/textures.json"
local kinds    = {"wall", "walk", "curb", "roof"}
local turns    = {[0] = true, [90] = true, [180] = true, [270] = true}
local imageExt = {dds = true, png = true, jpg = true, jpeg = true}

local deny = {
    "annotation", "checkpoint", "marker", "invisible", "unmapped", "noshape", "default",
    "editor", "debug", "test", "lod", "decal", "damage", "eroded", "destroyed", "leak",
    "dirty", "objects", "glass", "window", "wire", "chainlink", "transparent", "tire",
    "curtain", "trim", "atlas", "macro", "blend",
}

local roofWords = {"roof", "shingle"}

local rules = {
    {axis = "curb", rank = 1, keys = {"curb", "kerb", "gutter"}},
    {axis = "walk", rank = 1, keys = {"sidewalk", "pavement", "walkway"}},
    {axis = "walk", rank = 2, keys = {"slab", "paver", "floortile"}},
    {axis = "walk", rank = 3, keys = {"tiles", "cobble"}},
    {axis = "wall", rank = 1, keys = {"concrete", "retaining"}},
    {axis = "wall", rank = 2, keys = {"stone", "wall", "blockwall"}},
    {axis = "wall", rank = 3, keys = {"brick", "cladding", "plaster", "stucco", "planks", "corrugated"}},
    {axis = "roof", rank = 1, keys = {"roof", "shingle", "slate"}},
}

local known = {
    italy_bld_roof_tiles          = 2.0,
    mage_tex_italy_bld_roof_tiles = 2.0,
}

local nonCovering = {Add = true, AddAlpha = true, Mul = true, Sub = true, PreMulAlpha = true}

local cellMax = 1024
local thinned = 0
local left    = nil
local cutEps  = 1e-7

-- =============================================================================
-- STATE
-- =============================================================================

local lib     = nil
local infos   = {}
local kindsOf = {}

-- =============================================================================
-- VALUE
-- =============================================================================

local function fmtNum(x)
    if not x then return "" end
    return string.format("%.4g", x)
end

local function num(s)
    local v = tonumber(s)
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

local function turnOf(r)
    r = roundNear(num(r) or 0, 90) % 360
    return turns[r] and r or 0
end

local function cellOf(s)
    if type(s) ~= "string" or s == "" then return nil end
    local list = {}
    for p in s:gmatch("[^,]+") do list[#list + 1] = num(p) end
    return C.cell(list)
end

local function cellText(c)
    if not c then return "" end
    local out = string.format("%d,%d,%d,%d,%d,%d,%s", c[1], c[2], c[3], c[4], c[5], c[6], fmtNum(c[7]))
    if c[8] then out = out .. string.format(",%.5g,%.5g,%.5g,%.5g", c[8], c[9], c[10], c[11]) end
    return out
end

local function tintOf(s)
    if type(s) ~= "string" or not s:match("^%x%x%x%x%x%x$") then return nil end
    s = s:lower()
    return s ~= "ffffff" and s or nil
end

local function parse(value)
    if type(value) ~= "string" or value:sub(1, 1) ~= "@" then return nil end
    local parts = {}
    for p in (value:sub(2) .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = p end
    if parts[1] == "" then return nil end
    local u, v = num(parts[2]), num(parts[3])
    if u and u <= 0 then u = nil end
    if v and v <= 0 then v = nil end
    local cell = cellOf(parts[7])
    local bays = cell and num(parts[8])
    if bays and (bays ~= math.floor(bays) or bays < 2 or bays > 64) then bays = nil end
    return {mat = parts[1], u = u, v = v, rot = turnOf(parts[4]), ou = num(parts[5]) or 0.0, ov = num(parts[6]) or 0.0, cell = cell, bays = bays,
            tint = tintOf(parts[9])}
end

local function encode(t)
    local out  = "@" .. t.mat
    local rot  = turnOf(t.rot)
    local tint = tintOf(t.tint)
    if t.u or t.v or rot ~= 0 or (t.ou or 0) ~= 0 or (t.ov or 0) ~= 0 or t.cell or tint then
        out = out .. ";" .. fmtNum(t.u) .. ";" .. fmtNum(t.v) .. ";" .. rot .. ";" .. fmtNum(t.ou or 0) .. ";" .. fmtNum(t.ov or 0)
    end
    if t.cell or tint then out = out .. ";" .. cellText(t.cell) end
    if (t.cell and t.bays) or tint then out = out .. ";" .. ((t.cell and t.bays) or "") end
    if tint then out = out .. ";" .. tint end
    return out
end

local function tintName(hex, mat)
    if not hex or not mat then return mat end
    return "mage_tint_" .. hex .. "_" .. mat
end

local function material(value)
    local t = parse(value)
    return t and t.mat or nil
end

local function raw(value, tile)
    local t = parse(value)
    if not t then return nil end
    local scale = {tile, tile}
    if t.u or t.v then scale = {t.u or t.v, t.v or t.u} end
    return {material = t.mat, scale = scale, rot = t.rot, off = {t.ou, t.ov}, cell = t.cell, bays = t.bays, tint = t.tint}
end

-- =============================================================================
-- PLACEMENT
-- =============================================================================

local function moved(st)
    if not st then return false end
    local off = st.off or {}
    return turnOf(st.rot) ~= 0 or (off[1] or 0) ~= 0 or (off[2] or 0) ~= 0 or st.cell ~= nil
end

local function sig(st)
    if not moved(st) then return "" end
    local off = st.off or {}
    return "|" .. turnOf(st.rot) .. "|" .. fmtNum(off[1] or 0) .. "|" .. fmtNum(off[2] or 0) .. (st.cell and ("|" .. cellText(st.cell)) or "") .. (st.bays and ("|" .. st.bays) or "")
end

local function place(a, c, su, sv, st)
    local r   = turnOf(st and st.rot)
    local off = st and st.off or {}
    if r == 90 then a, c = c, -a elseif r == 180 then a, c = -a, -c elseif r == 270 then a, c = -c, a end
    return (a + (off[1] or 0)) / su, (c + (off[2] or 0)) / sv
end

local function lerpCorner(a, b, k)
    local n  = {x = a.n.x + (b.n.x - a.n.x) * k, y = a.n.y + (b.n.y - a.n.y) * k, z = a.n.z + (b.n.z - a.n.z) * k}
    local nl = math.sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
    if nl > 1e-12 then n.x, n.y, n.z = n.x / nl, n.y / nl, n.z / nl end
    return {p = {x = a.p.x + (b.p.x - a.p.x) * k, y = a.p.y + (b.p.y - a.p.y) * k, z = a.p.z + (b.p.z - a.p.z) * k}, n = n,
            u = a.u + (b.u - a.u) * k, w = a.w + (b.w - a.w) * k}
end

local function cut(poly, key, at)
    local lo, hi = {}, {}
    for i = 1, #poly do
        local a, b   = poly[i], poly[i % #poly + 1]
        local da, db = a[key] - at, b[key] - at
        if da <= cutEps then lo[#lo + 1] = a end
        if da >= -cutEps then hi[#hi + 1] = a end
        if (da < -cutEps and db > cutEps) or (da > cutEps and db < -cutEps) then
            local m = lerpCorner(a, b, da / (da - db))
            m[key]      = at
            lo[#lo + 1] = m
            hi[#hi + 1] = m
        end
    end
    return lo, hi
end

local function slices(poly, key)
    local lo, hi = math.huge, -math.huge
    for _, c in ipairs(poly) do lo, hi = math.min(lo, c[key]), math.max(hi, c[key]) end
    local out, rest = {}, poly
    for k = math.floor(lo + cutEps) + 1, math.ceil(hi - cutEps) - 1 do
        local a, b = cut(rest, key, k)
        if #a >= 3 then out[#out + 1] = a end
        rest = b
        if #rest < 3 then return out end
    end
    if #rest >= 3 then out[#out + 1] = rest end
    return out
end

local function span(poly, key)
    local lo, hi = math.huge, -math.huge
    for _, c in ipairs(poly) do lo, hi = math.min(lo, c[key]), math.max(hi, c[key]) end
    return math.ceil(hi - cutEps) - math.floor(lo + cutEps)
end

local function cellBox(c)
    local cols, rows, x, y, w, h, pad = c[1], c[2], c[3], c[4], c[5], c[6], c[7]
    if c[8] then
        local du, dv = c[10] - c[8], c[11] - c[9]
        return c[8] + pad * du, c[10] - pad * du, c[9] + pad * dv, c[11] - pad * dv
    end
    return (x + pad) / cols, (x + w - pad) / cols, (y + pad) / rows, (y + h - pad) / rows
end

local function fit(sm, c, flip)
    local x0, x1, y0, y1 = cellBox(c)
    local faces, uvs     = {}, {}
    local normals, seen  = sm.normals, {}
    local function vertOf(cr)
        if cr.vi then return cr.vi end
        local k = string.format("%.5f,%.5f,%.5f", cr.p.x, cr.p.y, cr.p.z)
        if not seen[k] then
            sm.verts[#sm.verts + 1] = cr.p
            seen[k]                 = #sm.verts - 1
        end
        return seen[k]
    end
    local function normalOf(cr)
        if cr.ni then return cr.ni end
        normals[#normals + 1] = cr.n
        return #normals - 1
    end
    local function emit(piece)
        local cu, cw = 0, 0
        for _, cr in ipairs(piece) do cu, cw = cu + cr.u, cw + cr.w end
        local iu, iw = math.floor(cu / #piece), math.floor(cw / #piece)
        local idx    = {}
        for k, cr in ipairs(piece) do
            local fu, fw = math.max(0.0, math.min(1.0, cr.u - iu)), math.max(0.0, math.min(1.0, cr.w - iw))
            local top    = y1 - fw * (y1 - y0)
            uvs[#uvs + 1] = {u = x0 + fu * (x1 - x0), v = flip and top or (1.0 - top)}
            idx[k]        = {v = vertOf(cr), n = normalOf(cr), u = #uvs - 1}
        end
        for k = 2, #idx - 1 do
            faces[#faces + 1] = idx[1]
            faces[#faces + 1] = idx[k]
            faces[#faces + 1] = idx[k + 1]
        end
    end
    local tris, total = {}, 0
    for f = 1, #sm.faces - 2, 3 do
        local tri = {}
        for k = 0, 2 do
            local fc = sm.faces[f + k]
            local t  = sm.uvs[fc.u + 1]
            tri[#tri + 1] = {p = sm.verts[fc.v + 1], n = normals[fc.n + 1], vi = fc.v, ni = fc.n, u = t.u, w = flip and (1.0 - t.v) or t.v}
        end
        local n = span(tri, "u") * span(tri, "w")
        tris[#tris + 1], total = {tri = tri, n = n}, total + ((n > cellMax) and 1 or n)
    end
    local whole = left ~= nil and total > left
    if whole then
        thinned = thinned + 1
    elseif left then
        left = left - total
    end
    for _, e in ipairs(tris) do
        local tri = e.tri
        if whole or e.n > cellMax then
            emit(tri)
        else
            for _, a in ipairs(slices(tri, "u")) do
                for _, b in ipairs(slices(a, "w")) do emit(b) end
            end
        end
    end
    sm.faces, sm.uvs       = faces, uvs
    sm._nv, sm._nn, sm._nu = #sm.verts, #normals, #uvs
end

local function apply(sm, su, sv, st, flip)
    if not moved(st) then return end
    for _, t in ipairs(sm.uvs) do
        local v    = flip and (1.0 - t.v) or t.v
        local a, b = place(t.u * su, v * sv, su, sv, st)
        t.u, t.v   = a, flip and (1.0 - b) or b
    end
    if st.cell then fit(sm, st.cell, flip) end
    sm.uvs2 = nil
end

-- =============================================================================
-- SOURCES
-- =============================================================================

local function opacity(get)
    local function on(k)
        local v = get(k)
        return v == true or v == 1 or v == "1" or v == "true"
    end
    local function filled(k)
        local v = get(k)
        return v ~= nil and v ~= ""
    end
    if on("alphaTest") or filled("opacityMap") or filled("opacityDetailMap") then return "cutout" end
    local of = num(get("opacityFactor") or "1")
    if of and of < 1 then return "faded" end
    if on("emissive") then return "glow" end
    local op = get("translucentBlendOp")
    if op and nonCovering[op] then return "glow" end
    if op == "LerpAlpha" and not on("translucentZWrite") then return "blended" end
    return "opaque"
end

local function jsonOpacity(def)
    local stage = type(def.Stages) == "table" and type(def.Stages[1]) == "table" and def.Stages[1] or {}
    return opacity(function(k)
        if k == "translucentBlendOp" and def.translucent ~= true and def.translucent ~= "1" then return nil end
        local v = def[k]
        if v == nil then v = stage[k] end
        return v
    end)
end

local function denied(n, axis)
    for _, d in ipairs(deny) do
        if n:find(d, 1, true) then return true end
    end
    if axis ~= "roof" then
        for _, w in ipairs(roofWords) do
            if n:find(w, 1, true) then return true end
        end
    end
    return false
end

local function info(name)
    local hit = infos[name]
    if hit ~= nil then return hit or nil end
    local n = name:lower()
    for _, r in ipairs(rules) do
        if r.axis ~= "roof" and not denied(n, r.axis) then
            for _, k in ipairs(r.keys) do
                if n:find(k, 1, true) then
                    infos[name] = {axis = r.axis, key = k, rank = r.rank}
                    return infos[name]
                end
            end
        end
    end
    infos[name] = false
    return nil
end

local function axesOf(name)
    local hit = kindsOf[name]
    if hit then return hit[1], hit[2] end
    local n, out, seen = name:lower(), {}, {}
    for _, r in ipairs(rules) do
        if not seen[r.axis] and not denied(n, r.axis) then
            for _, k in ipairs(r.keys) do
                if n:find(k, 1, true) then
                    seen[r.axis], out[#out + 1] = true, r.axis
                    break
                end
            end
        end
    end
    kindsOf[name] = {out, seen}
    return out, seen
end

local function isImage(path)
    local ext = path:lower():match("%.(%w+)$")
    return ext ~= nil and imageExt[ext] == true
end

local function stemOf(path)
    local f = tostring(path):lower():gsub("\\", "/"):match("[^/]+$") or ""
    return (f:gsub("%.color%.%w+$", ""):gsub("%.%w+$", ""))
end

local function knownSize(name)
    return known[name]
end

-- =============================================================================
-- LIBRARY
-- =============================================================================

local function cleanEntry(e)
    if type(e) ~= "table" or type(e.mat) ~= "string" or e.mat == "" then return nil end
    local out = {label = type(e.label) == "string" and e.label or nil, mat = e.mat, rot = turnOf(e.rot), ou = num(e.ou) or 0, ov = num(e.ov) or 0, cats = {},
                 cell = C.cell(e.cell)}
    if type(e.bat) == "string" and e.bat ~= "" then out.bat = e.bat end
    out.tint = tintOf(e.tint)
    if type(e.tex) == "string" and e.tex ~= "" then out.tex = e.tex end
    local u, v = num(e.u), num(e.v)
    if u and u > 0 then out.u = u end
    if v and v > 0 then out.v = v end
    for _, k in ipairs(type(e.cats) == "table" and e.cats or {}) do
        if type(k) == "string" then out.cats[#out.cats + 1] = k end
    end
    return out
end

local function library()
    if lib then return lib end
    local d = C.readJson(libFile) or {}
    lib     = {configs = {}}
    for k, e in pairs(type(d.configs) == "table" and d.configs or {}) do
        if type(k) == "string" then lib.configs[k] = cleanEntry(e) end
    end
    return lib
end

local function saveLibrary()
    return C.writeJson(libFile, library())
end

local function inKind(entry, kind)
    for _, k in ipairs(entry.cats or {}) do
        if k == kind then return true end
    end
    return false
end

local function norm(s)
    return (tostring(s or ""):lower():gsub("[_%s]+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function matches(query, ...)
    local q = norm(query)
    if q == "" then return true end
    local hay = {}
    for _, s in ipairs({...}) do hay[#hay + 1] = norm(s) end
    local text = " " .. table.concat(hay, " ") .. " "
    for w in q:gmatch("%S+") do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

local function pinDefault(data, axis)
    local ax = data[axis]
    if (axis ~= "walk" and axis ~= "curb") or not ax or ax.default or not ax.styles then return end
    local names, total = {}, 0
    for k, st in pairs(ax.styles) do
        if (axis == "walk" and st.material) or (axis == "curb" and st.sequence == nil) then
            names[#names + 1] = k
            total             = total + (st.weight or 0)
        end
    end
    if #names == 0 or total > 0 then return end
    table.sort(names)
    ax.default = names[1]
end

local function reset()
    lib, infos, kindsOf = nil, {}, {}
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.kinds    = kinds
M.parse    = parse
M.encode   = encode
M.material = material
M.tintName = tintName
M.raw      = raw
M.moved    = moved
M.sig      = sig
M.place    = place
M.apply    = apply
M.fit      = fit
M.budget      = function(n) left = n end
M.thinned     = function() local n = thinned thinned = 0 return n end
M.turnOf      = turnOf
M.cellBox     = cellBox
M.opacity     = opacity
M.jsonOpacity = jsonOpacity
M.info        = info
M.axesOf      = axesOf
M.isImage     = isImage
M.stemOf      = stemOf
M.knownSize   = knownSize
M.library     = library
M.saveLibrary = saveLibrary
M.inKind      = inKind
M.pinDefault  = pinDefault
M.matches     = matches
M.reset       = reset

return M
