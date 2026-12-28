-- =============================================================================
-- MaGE - the road the game's AI drives over a bridge or through a tunnel: waypoints and a segment in the map's map.json, like the game's own maps
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C     = require("editor/mage/core/Common")
local G     = require("editor/mage/core/Geometry")
local Fit   = require("editor/mage/core/Fit")
local Store = require("editor/mage/modules/Store")

local mr      = G.mr
local prefix  = "mage_ai_"
local segPre  = "mage_"
local spacing = 10.0
local sill    = 0.02
local gapMin  = 3.0

local function keyOf(u)
    return (tostring(u.pid or ""):gsub("[^%w]", ""))
end

local segKeys = {"drivability", "oneWay", "flipDirection", "autoLanes", "lanesLeft", "lanesRight"}

local function sameSeg(a, b)
    if type(a) ~= "table" or type(a.nodes) ~= "table" or #a.nodes ~= #b.nodes then return false end
    for i, n in ipairs(b.nodes) do
        if a.nodes[i] ~= n then return false end
    end
    for _, k in ipairs(segKeys) do
        if a[k] ~= b[k] then return false end
    end
    return true
end

local function segText(k, seg)
    local ns = {}
    for i, n in ipairs(seg.nodes) do ns[i] = string.format("%q", n) end
    local out = {string.format('"nodes": [%s]', table.concat(ns, ", "))}
    for _, f in ipairs(segKeys) do
        if seg[f] ~= nil then out[#out + 1] = string.format('"%s": %s', f, tostring(seg[f])) end
    end
    return string.format('"%s": {%s}', k, table.concat(out, ", "))
end

local function skip(s, i)
    while i <= #s do
        local c = s:sub(i, i)
        if c:match("%s") then
            i = i + 1
        elseif s:sub(i, i + 1) == "//" then
            i = (s:find("\n", i, true) or #s) + 1
        elseif s:sub(i, i + 1) == "/*" then
            local e = s:find("*/", i + 2, true)
            i       = e and e + 2 or #s + 1
        else
            return i
        end
    end
    return i
end

local function strEnd(s, i)
    local j = i + 1
    while j <= #s do
        local c = s:sub(j, j)
        if c == "\\" then
            j = j + 2
        elseif c == '"' then
            return j + 1
        else
            j = j + 1
        end
    end
    return j
end

local function valEnd(s, i)
    local c = s:sub(i, i)
    if c == '"' then return strEnd(s, i) end
    if c ~= "{" and c ~= "[" then return s:find("[%s,:=}%]]", i) or #s + 1 end
    local d, j = 0, i
    while j <= #s do
        j        = skip(s, j)
        local ch = s:sub(j, j)
        if ch == '"' then
            j = strEnd(s, j)
        else
            if ch == "{" or ch == "[" then
                d = d + 1
            elseif ch == "}" or ch == "]" then
                d = d - 1
                if d == 0 then return j + 1 end
            end
            j = j + 1
        end
    end
    return j
end

local function members(s, o)
    local out, i = {}, skip(s, o + 1)
    while i <= #s and s:sub(i, i) ~= "}" do
        if s:sub(i, i) == "," then
            i = skip(s, i + 1)
        else
            local ke = valEnd(s, i)
            local k  = s:sub(i, ke - 1):gsub('^"(.*)"$', "%1")
            local v  = skip(s, ke)
            if s:sub(v, v) == ":" or s:sub(v, v) == "=" then v = skip(s, v + 1) end
            local ve = valEnd(s, v)
            out[#out + 1] = {key = k, from = i, at = v, to = ve - 1}
            i = skip(s, ve)
        end
    end
    return out, i
end

local function edited(text, want)
    local o = skip(text, 1)
    if text:sub(o, o) ~= "{" then o = nil end
    local list = {}
    for k, seg in pairs(want) do list[#list + 1] = segText(k, seg) end
    table.sort(list)
    if not o then return '{\n  "segments": {\n    ' .. table.concat(list, ",\n    ") .. "\n  }\n}\n" end
    local top  = members(text, o)
    local segs = nil
    for _, m in ipairs(top) do
        if m.key == "segments" and text:sub(m.at, m.at) == "{" then segs = m end
    end
    if not segs then
        if #list == 0 then return text end
        local add = '\n  "segments": {\n    ' .. table.concat(list, ",\n    ") .. "\n  }" .. ((#top > 0) and "," or "\n")
        return text:sub(1, o) .. add .. text:sub(o + 1)
    end
    local ms   = members(text, segs.at)
    local cuts = {}
    for _, m in ipairs(ms) do
        if m.key:startswith(segPre) then
            local a, b = m.from, m.to
            local n    = skip(text, b + 1)
            while a - 1 > segs.at and text:sub(a - 1, a - 1):match("%s") do a = a - 1 end
            if text:sub(n, n) == "," then
                b = n
            elseif text:sub(a - 1, a - 1) == "," then
                a = a - 1
            end
            local last = cuts[#cuts]
            if last and a <= last[2] then
                last[2] = b
            else
                cuts[#cuts + 1] = {a, b}
            end
        end
    end
    for k = #cuts, 1, -1 do text = text:sub(1, cuts[k][1] - 1) .. text:sub(cuts[k][2] + 1) end
    if #list == 0 then return text end
    local rest, close = members(text, segs.at)
    local pad         = "    "
    if rest[1] then pad = text:sub(1, rest[1].from - 1):match("\n([ \t]*)$") or pad end
    local body = table.concat(list, ",\n" .. pad)
    if #rest == 0 then return text:sub(1, segs.at) .. "\n" .. pad .. body .. "\n" .. text:sub(close) end
    local last = rest[#rest].to
    local n    = skip(text, last + 1)
    if text:sub(n, n) == "," then return text:sub(1, n) .. "\n" .. pad .. body .. text:sub(n + 1) end
    return text:sub(1, last) .. ",\n" .. pad .. body .. text:sub(last + 1)
end

local function pathOf(u, kind, field)
    local pts, ws = {}, {}
    for i, n in ipairs(u.nodes) do
        local d = (kind == "tunnel") and n[5] or 0.0
        pts[i], ws[i] = vec3(n[1], n[2], n[3] - d + ((kind == "tunnel") and sill or 0.0)), n[4]
    end
    if #pts < 2 then return nil end
    local auto  = u.dyn[field .. "auto"] == "on"
    local leads = Fit.leadsOf(pts, auto, u.dyn[field .. (auto and "lead" or "ends")])
    local add   = leads and Fit.knots(pts, leads)
    if add then
        if add[2] then
            table.insert(pts, #pts, add[2])
            table.insert(ws, #ws, ws[#ws])
        end
        if add[1] then
            table.insert(pts, 2, add[1])
            table.insert(ws, 2, ws[1])
        end
    end
    local rp, rw = G.smoothWidths(pts, ws, spacing)
    return rp, rw
end

local function lanesOf(u, field)
    local L   = require("editor/mage/core/Lanes")
    local set = L.parse(u.dyn[field .. "lanes"])
    if set then return #set.lanes end
    local S  = require("editor/mage/modules/Structs")
    local hw = math.huge
    for _, n in ipairs(u.nodes) do hw = math.min(hw, n[4] / 2.0) end
    local w = L.auto(S.config().deck, math.max(1.0, hw - S.config().bridge.edge))
    return #w
end

local function wanted(field)
    local out = {}
    for _, id in ipairs(Store.lines()) do
        local u    = Store.unit(id)
        local kind = u and require("editor/mage/modules/Structs").kindOf(u.dyn[field])
        local key  = u and keyOf(u)
        if kind and key ~= "" and u.dyn[field .. "ai"] ~= "off" then
            local rp, rw = pathOf(u, kind, field)
            if rp and #rp >= 2 then
                local names, pts = {}, {}
                for k, p in ipairs(rp) do
                    local last = pts[#pts]
                    if k == #rp and last and (p - last.p):length() < gapMin and #pts > 1 then
                        pts[#pts] = {p = p, r = rw[k] / 2.0}
                    elseif k == 1 or k == #rp or (p - last.p):length() >= gapMin then
                        pts[#pts + 1] = {p = p, r = rw[k] / 2.0}
                        names[#pts] = prefix .. key .. "_" .. #pts
                    end
                end
                local way = u.dyn[field .. "way"]
                if way ~= "one" and way ~= "two" then way = select(2, require("editor/mage/modules/Structs").draws(tostring(u.pid))) end
                local n   = lanesOf(u, field)
                local one = way == "one"
                for _, j in ipairs(require("editor/mage/modules/Joints").entries(u)) do
                    local J, best, bk = vec3(j[1], j[2], 0), math.huge, nil
                    for k, q in ipairs(pts) do
                        local d = vec3(q.p.x - J.x, q.p.y - J.y, 0):length()
                        if d < best then best, bk = d, k end
                    end
                    if bk then
                        pts[bk].p = vec3(J.x, J.y, pts[bk].p.z)
                        names[bk] = string.format("%sj%s%d_%s%d", prefix, (J.x < 0) and "m" or "", math.floor(math.abs(J.x) * 100 + 0.5), (J.y < 0) and "m" or "", math.floor(math.abs(J.y) * 100 + 0.5))
                    end
                end
                out[segPre .. key] = {names = names, pts = pts, seg = {nodes = names, drivability = 1, oneWay = one or nil, flipDirection = (one and u.dyn[field .. "flip"] == "on") or nil,
                                      autoLanes = false, lanesLeft = one and 0 or math.floor(n / 2), lanesRight = one and n or (n - math.floor(n / 2))}}
            end
        end
    end
    return out
end

local function sync(sceneOnly)
    local level = editor.getLevelPath()
    if not level or level == "" then return 0 end
    local field = C.fieldName("mage_kind")
    local want  = wanted(field)
    local names = {}
    for _, s in pairs(want) do
        for k, n in ipairs(s.names) do names[n] = s.pts[k] end
    end
    local changed = false
    for _, nm in ipairs(scenetree.findClassObjects("BeamNGWaypoint") or {}) do
        if nm:startswith(prefix) and not names[nm] then
            local o = scenetree.findObject(nm)
            if o then
                o:delete()
                changed = true
            end
        end
    end
    local group = nil
    for nm, q in pairs(names) do
        local o = scenetree.findObject(nm)
        if not o then
            group = group or mr.group("ai")
            o     = createObject("BeamNGWaypoint")
            o:setPosition(q.p)
            o:setScale(vec3(q.r, q.r, q.r))
            o.canSave = true
            o:registerObject(nm)
            group:addObject(o)
            changed = true
        elseif (o:getPosition() - q.p):length() > 1e-3 or math.abs(o:getScale().x - q.r) > 1e-3 then
            o:setPosition(q.p)
            o:setScale(vec3(q.r, q.r, q.r))
            changed = true
        end
    end
    local path    = level .. "map.json"
    local text    = readFile(path) or ""
    local ok, old = pcall(jsonDecode, text)
    if text ~= "" and not (ok and type(old) == "table") then return 0, "bad" end
    local segs = (ok and type(old) == "table" and type(old.segments) == "table") and old.segments or {}
    local edit = false
    for k in pairs(segs) do
        if type(k) == "string" and k:startswith(segPre) and not want[k] then edit = true end
    end
    local all = {}
    for k, s in pairs(want) do
        all[k] = s.seg
        if not sameSeg(segs[k], s.seg) then edit = true end
    end
    if edit and not sceneOnly then
        writeFile(path, edited(text, all))
        changed = true
    end
    if changed and sceneOnly then editor.setDirty() end
    local n = 0
    for _ in pairs(want) do n = n + 1 end
    return n
end

M.sync = sync

return M
