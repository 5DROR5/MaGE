-- =============================================================================
-- MaGE - windows and doors built from an atlas part
-- Version: 1.0.3
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local Gate = require("editor/mage/core/Gate")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local minGlass  = 0.1
local archSteps = 16
local blockGap  = 0.012
local trimOff   = 0.02
local stripW    = 0.1
local formOf    = {ring = true, sill = true, lintel = true, quoins = true, keystone = true}

-- =============================================================================
-- MESH
-- =============================================================================

local function newMesh(mat, tint)
    local plain = not tint or (tint[1] > 0.999 and tint[2] > 0.999 and tint[3] > 0.999)
    return {verts = {}, normals = {}, uvs = {}, faces = {}, material = mat, tint = (not plain) and {tint[1], tint[2], tint[3]} or nil}
end

local function poly(sm, pts, n, uvs)
    local a, b, c    = pts[1], pts[2], pts[3]
    local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
    local cw         = (uy * vz - uz * vy) * n[1] + (uz * vx - ux * vz) * n[2] + (ux * vy - uy * vx) * n[3] < 0
    local base       = #sm.verts
    for i, p in ipairs(pts) do
        local t              = uvs[i]
        sm.verts[base + i]   = {x = p[1], y = p[2], z = p[3]}
        sm.normals[base + i] = {x = n[1], y = n[2], z = n[3]}
        sm.uvs[base + i]     = {u = t[1], v = t[2]}
    end
    for k = 1, #pts - 2 do
        local tri = cw and {0, k, k + 1} or {0, k + 1, k}
        for _, j in ipairs(tri) do
            local i                 = base + j
            sm.faces[#sm.faces + 1] = {v = i, n = i, u = i}
        end
    end
end

local function box(sm, x0, x1, y0, y1, z0, z1, uvOf)
    local sides = {
        {n = {0, -1, 0}, k = "front", p = {{x0, y0, z0}, {x1, y0, z0}, {x1, y0, z1}, {x0, y0, z1}}},
        {n = {0, 1, 0},  k = "back",  p = {{x1, y1, z0}, {x0, y1, z0}, {x0, y1, z1}, {x1, y1, z1}}},
        {n = {-1, 0, 0}, k = "left",  p = {{x0, y1, z0}, {x0, y0, z0}, {x0, y0, z1}, {x0, y1, z1}}},
        {n = {1, 0, 0},  k = "right", p = {{x1, y0, z0}, {x1, y1, z0}, {x1, y1, z1}, {x1, y0, z1}}},
        {n = {0, 0, 1},  k = "top",   p = {{x0, y0, z1}, {x1, y0, z1}, {x1, y1, z1}, {x0, y1, z1}}},
        {n = {0, 0, -1}, k = "under", p = {{x1, y0, z0}, {x0, y0, z0}, {x0, y1, z0}, {x1, y1, z0}}},
    }
    for _, s in ipairs(sides) do
        local uvs = {}
        for i, p in ipairs(s.p) do uvs[i] = uvOf(s.k, p, s.p) end
        poly(sm, s.p, s.n, uvs)
    end
end

local function bandAt(b, t)
    return b[1] + (b[2] - b[1]) * math.max(0.0, math.min(1.0, t))
end

local function dist(a, b)
    return math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
end

-- =============================================================================
-- FRAME
-- =============================================================================

local function cap(sm, a, b, d, fr)
    local bands, rep = fr.bands, fr.rep or fr.scale
    local l          = math.abs(b[1] - a[1])
    local su
    if bands then
        su = {{bands.out[1], 0.0}, {bands.out[2], 0.0}, {bands.out[2], d / rep}, {bands.out[1], d / rep}}
    else
        su = {{0.0, 0.0}, {l / fr.scale, 0.0}, {l / fr.scale, d / fr.scale}, {0.0, d / fr.scale}}
    end
    poly(sm, {{a[1], 0.0, a[2]}, {b[1], 0.0, b[2]}, {b[1], -d, b[2]}, {a[1], -d, a[2]}}, {0, 0, -1}, su)
end

local function ring(sm, outer, inner, d, fr, open)
    local n          = #outer
    local bands, rep = fr.bands, fr.rep or fr.scale
    local acc        = {0.0}
    for i = 1, n do acc[i + 1] = acc[i] + dist(outer[i], outer[i % n + 1]) end
    local accIn = {0.0}
    for i = 1, n do accIn[i + 1] = accIn[i] + dist(inner[i], inner[i % n + 1]) end
    local function flat(p) return {p[1] / fr.scale, -p[2] / fr.scale} end
    if open then
        cap(sm, outer[1], inner[1], d, fr)
        cap(sm, inner[2], outer[2], d, fr)
    end
    for i = open and 2 or 1, n do
        local j              = i % n + 1
        local p1, p2, q2, q1 = outer[i], outer[j], inner[j], inner[i]
        local fu
        if bands then
            fu = {{bands.front[1], acc[i] / rep}, {bands.front[1], acc[i + 1] / rep}, {bands.front[2], acc[i + 1] / rep}, {bands.front[2], acc[i] / rep}}
        else
            fu = {flat(p1), flat(p2), flat(q2), flat(q1)}
        end
        poly(sm, {{p1[1], -d, p1[2]}, {p2[1], -d, p2[2]}, {q2[1], -d, q2[2]}, {q1[1], -d, q1[2]}}, {0, -1, 0}, fu)
        poly(sm, {{p1[1], 0.0, p1[2]}, {p2[1], 0.0, p2[2]}, {q2[1], 0.0, q2[2]}, {q1[1], 0.0, q1[2]}}, {0, 1, 0}, fu)
        for side = 1, 2 do
            local a, b   = side == 1 and p1 or q1, side == 1 and p2 or q2
            local s0, s1 = side == 1 and acc[i] or accIn[i], side == 1 and acc[i + 1] or accIn[i + 1]
            local l      = dist(a, b)
            if l > 1e-9 then
                local dx, dz = (b[1] - a[1]) / l, (b[2] - a[2]) / l
                local nrm    = side == 1 and {dz, 0.0, -dx} or {-dz, 0.0, dx}
                local su
                if bands then
                    local bd = side == 1 and bands.out or bands.inside
                    su       = {{bd[1], s0 / rep}, {bd[1], s1 / rep}, {bd[2], s1 / rep}, {bd[2], s0 / rep}}
                else
                    su = {{s0 / fr.scale, d / fr.scale}, {s1 / fr.scale, d / fr.scale}, {s1 / fr.scale, 0.0}, {s0 / fr.scale, 0.0}}
                end
                poly(sm, {{a[1], -d, a[2]}, {b[1], -d, b[2]}, {b[1], 0.0, b[2]}, {a[1], 0.0, a[2]}}, nrm, su)
            end
        end
    end
end

local function block(sm, x0, x1, z0, z1, d, fr)
    local bands, rep = fr.bands, fr.rep or fr.scale
    box(sm, x0, x1, -d, 0.0, z0, z1, function(k, p, face)
        local lo, hi = {math.huge, math.huge, math.huge}, {-math.huge, -math.huge, -math.huge}
        for _, q in ipairs(face) do
            for a = 1, 3 do
                lo[a], hi[a] = math.min(lo[a], q[a]), math.max(hi[a], q[a])
            end
        end
        local axes = {}
        for a = 1, 3 do
            if hi[a] - lo[a] > 1e-9 then axes[#axes + 1] = a end
        end
        local along, across = axes[1], axes[2]
        if across and hi[across] - lo[across] > hi[along] - lo[along] then along, across = across, along end
        local t = across and (p[across] - lo[across]) / (hi[across] - lo[across]) or 0.0
        if bands then return {bandAt((k == "front" or k == "back") and bands.front or bands.out, t), (p[along] - lo[along]) / rep} end
        return {p[along] / fr.scale, (across and p[across] or 0.0) / fr.scale}
    end)
end

local function loops(W, H, fw, shape, rise, door)
    local x, gx = W / 2.0, W / 2.0 - fw
    local z0    = door and 0.0 or fw
    if not rise then
        return {{-x, 0.0}, {x, 0.0}, {x, H}, {-x, H}}, {{-gx, z0}, {gx, z0}, {gx, H - fw}, {-gx, H - fw}}, H - fw
    end
    local zs     = H - rise
    local inRise = math.max(0.01, rise - fw)
    local outer  = {{-x, 0.0}, {x, 0.0}, {x, zs}}
    local inner  = {{-gx, z0}, {gx, z0}, {gx, math.max(z0, zs)}}
    local style  = shape == "pointed" and "pointed" or "round"
    local go     = {style = style, width = 2.0 * x, apex = H, floor = 0.0, rise = rise}
    local gi     = {style = style, width = 2.0 * gx, apex = H - fw, floor = z0, rise = inRise}
    for k = 1, archSteps - 1 do
        local t = 1.0 - 2.0 * k / archSteps
        outer[#outer + 1] = {t * x, Gate.openingZ(go, t * x)}
        inner[#inner + 1] = {t * gx, math.max(z0, Gate.openingZ(gi, t * gx))}
    end
    outer[#outer + 1] = {-x, zs}
    inner[#inner + 1] = {-gx, math.max(z0, zs)}
    return outer, inner, H - fw
end

local function extras(sm, form, W, H, fw, d, fr, arched, door)
    local x, ext = W / 2.0, fw * 0.6
    if form == "ring" then return end
    if not door then block(sm, -x - ext, x + ext, -fw * 0.8, 0.0, d * 1.6, fr) end
    local top = (form == "lintel" or form == "quoins") and not arched
    if top then block(sm, -x - ext, x + ext, H, H + fw, d * 1.3, fr) end
    if form == "keystone" or (arched and (form == "lintel" or form == "quoins")) then
        block(sm, -fw * 0.75, fw * 0.75, H - fw * 0.6, H + fw * 1.4, d * 1.4, fr)
    end
    if form == "quoins" then
        local n  = math.max(3, round(H / (fw * 3.5)))
        local hb = H / n
        for i = 0, n - 1 do
            local w      = (i % 2 == 0) and fw * 2.0 or fw * 1.3
            local z0, z1 = i * hb + blockGap / 2.0, (i + 1) * hb - blockGap / 2.0
            block(sm, x, x + w, z0, z1, d * 0.9, fr)
            block(sm, -x - w, -x, z0, z1, d * 0.9, fr)
        end
    end
end

-- =============================================================================
-- BUILD
-- =============================================================================

local function spanOf(r, p, W, H, half)
    local s, x0 = half and W / 2.0 or W, -W / 2.0
    return x0 + (p[1] - r[1]) / r[3] * s, x0 + (p[1] + p[3] - r[1]) / r[3] * s, H * (1.0 - (p[2] + p[4] - r[2]) / r[4]), H * (1.0 - (p[2] - r[2]) / r[4])
end

local function holeOf(r, open, half, W, H)
    local xa, xb, zb, zt = spanOf(r, open, W, H, half)
    if half then xa, xb = math.min(xa, -xb), math.max(xb, -xa) end
    return {w = xb - xa, h = zt - zb, z = zb, x = (xa + xb) / 2.0}
end

local function parted(sp)
    local r  = sp.rect
    local sm = newMesh(sp.mat, sp.tint)
    local y  = sp.open and -trimOff or 0.0
    local n  = {0, -1, 0}
    for _, p in ipairs(sp.parts or {r}) do
        local xa, xb, zb, zt = spanOf(r, p, sp.w, sp.h, sp.mirror)
        local u0, u1, v0, v1 = p[1], p[1] + p[3], p[2], p[2] + p[4]
        local k              = math.max(1, math.ceil((xb - xa) / stripW - 1e-9))
        for i = 0, k - 1 do
            local s0, s1 = i / k, (i + 1) / k
            local x0, x1 = xa + (xb - xa) * s0, xa + (xb - xa) * s1
            local a0, a1 = u0 + (u1 - u0) * s0, u0 + (u1 - u0) * s1
            poly(sm, {{x0, y, zb}, {x1, y, zb}, {x1, y, zt}, {x0, y, zt}}, n, {{a0, v1}, {a1, v1}, {a1, v0}, {a0, v0}})
            if sp.mirror then poly(sm, {{-x1, y, zb}, {-x0, y, zb}, {-x0, y, zt}, {-x1, y, zt}}, n, {{a1, v1}, {a0, v1}, {a0, v0}, {a1, v0}}) end
        end
    end
    return {sm}
end

local function window(sp)
    if sp.parts or sp.mirror then return parted(sp) end
    local W, H               = sp.w, sp.h
    local fr                 = sp.frame
    local fw                 = fr and math.max(0.0, math.min(fr.width, (math.min(W, H) - minGlass) / 2.0)) or 0.0
    local r                  = sp.rect
    local u0, v0, u1, v1     = r[1], r[2], r[1] + r[3], r[2] + r[4]
    local outer, inner, gTop = loops(W, H, fw, sp.shape, sp.rise, sp.door)
    local glassLoop          = fw > 0.0 and inner or outer
    local gx, gz0            = W / 2.0 - fw, sp.door and 0.0 or fw
    local gz1                = fw > 0.0 and gTop or H
    local glass              = newMesh(sp.mat, sp.tint)
    local pts, uvs           = {}, {}
    if sp.door and sp.up and not sp.rise then
        local zu  = gz0 + (gz1 - gz0) * sp.up
        local top = v1 - (gz1 - zu) / (gz1 - gz0) * (v1 - v0)
        glassLoop = {{-gx, zu}, {gx, zu}, {gx, gz1}, {-gx, gz1}}
        gz0, v0   = zu, top
    end
    for i, p in ipairs(glassLoop) do
        pts[i] = {p[1], 0.0, p[2]}
        uvs[i] = {u0 + (p[1] + gx) / (2.0 * gx) * (u1 - u0), v1 - (p[2] - gz0) / (gz1 - gz0) * (v1 - v0)}
    end
    poly(glass, pts, {0, -1, 0}, uvs)
    local out = {glass}
    if fw > 0.0 then
        local f = newMesh(fr.mat, sp.frameTint)
        ring(f, outer, inner, fr.depth, fr, sp.door)
        extras(f, formOf[sp.form] and sp.form or "ring", W, H, fw, fr.depth, fr, sp.rise ~= nil, sp.door)
        out[2] = f
    end
    return out
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.window   = window
M.holeOf   = holeOf
M.formOf   = formOf

return M
