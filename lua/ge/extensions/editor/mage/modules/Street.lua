-- =============================================================================
-- MaGE - street furniture: signs by the traffic rules, bus stops, bins and other items along sidewalks
-- Version: 1.0.4
-- License: AGPL-3.0 - https://www.gnu.org/licenses/agpl-3.0.html
-- =============================================================================

local M = {}

local C = require("editor/mage/core/Common")
local F = require("editor/mage/modules/Fill")
local W = require("editor/mage/core/Window")
local K = require("editor/mage/modules/Walks")
local G = require("editor/mage/core/Geometry")
local V = require("editor/mage/modules/Preview")

-- =============================================================================
-- CONSTANTS
-- =============================================================================

local setsFile  = "/lua/ge/extensions/editor/mage/config/street.json"
local userFile  = "/settings/mage/street.json"
local groupName = "MaGE_street"
local marker    = "WarningMaterial"
local crossMat  = "crossing_white"
local fixFile   = "/lua/ge/extensions/editor/mage/config/mage_fix.materials.json"
local fixDir    = "art/shapes/mage/"
local fixName   = "mage_fix.materials.json"
local usMaps    = {east_coast_usa = true, west_coast_usa = true, utah = true, hirochi_raceway = true}
local axes      = {["+x"] = true, ["-x"] = true, ["+y"] = true, ["-y"] = true}

local defaults = {
    style    = "auto",
    signs    = true,
    bus      = true,
    bins     = true,
    props    = true,
    lamps    = true,
    power    = true,
    waste    = true,
    trees    = true,
    utility  = true,
    cafe     = true,
    bollards = true,
    allTrees = false,
    fill     = true,
    crossAdd = true,
    marks    = true,
    oneLane  = false,
    busGap   = 400.0,
    density  = "normal",
    seed     = 1,
}

local densities = {quiet = 0.5, normal = 1.0, busy = 1.6}

local limits = {
    busGap = {150.0, 2000.0},
}

local tuneKeys = {
    {group = "lamps", keys = {{"share", 0, 100}, {"both", 0, 100}, {"lo", 10, 100}, {"hi", 10, 100}}},
    {group = "power", keys = {{"share", 0, 100}, {"lo", 20, 60}, {"hi", 20, 60}, {"cross", 0, 100}}},
    {group = "trees", keys = {{"share", 0, 100}, {"lo", 4, 60}, {"hi", 4, 60}, {"pit", 0, 100}}},
    {group = "boxes", keys = {{"share", 0, 100}, {"lo", 5, 1000}, {"hi", 5, 1000}}},
    {group = "hydrants", keys = {{"share", 0, 100}, {"lo", 5, 1000}, {"hi", 5, 1000}}},
    {group = "cafe", keys = {{"share", 0, 100}, {"lo", 5, 500}, {"hi", 5, 500}}},
    {group = "bollards", keys = {{"share", 0, 100}, {"lo", 1, 20}, {"hi", 1, 20}, {"gap", 0.5, 5}}},
    {group = "bins", keys = {{"share", 0, 100}, {"lo", 5, 500}, {"hi", 5, 500}}},
    {group = "waste", keys = {{"share", 0, 100}, {"lo", 5, 1000}, {"hi", 5, 1000}}},
    {group = "props", keys = {{"share", 0, 100}, {"lo", 5, 500}, {"hi", 5, 500}}},
    {group = "areas", keys = {{"share", 0, 100}, {"boost", 0, 300}}},
}

local signKinds = {stop = 1, give_way = 1, roundabout = 1, no_entry = 2, one_way = 3, zebra = 4, dead_end = 5, speed = 6, arrow_left = 7, arrow_right = 7,
                   bend_left = 8, bend_right = 8, doublebend_left = 8, doublebend_right = 8}

local signGap    = 2.5
local signSame   = 0.3
local itemGap    = 3.0
local curbIn     = 0.4
local backIn     = 0.45
local edgeOff    = 1.0
local yieldGap   = 2.0
local oneWayIn   = 3.5
local deadIn     = 3.0
local speedIn    = 10.0
local deadLen    = 400.0
local deadMin    = 30.0
local speedStep  = 5.0
local zebraOut   = 0.6
local zebraBack  = 0.3
local snapReach  = 6.0
local snapIn     = 0.25
local slide      = {max = 4.0, step = 0.5}
local nodeReach  = 10.0
local crossReach = 4.0
local curveRule  = {
    reach = 6.0,
    step  = 2.0,
    span  = 9.0,
    min   = 1.0 / 120.0,
    angle = math.rad(45),
    tight = 110.0,
    kink  = 5.0,
    clear = 10.0,
}
local roadClear = 0.25
local besideMin = 0.7
local besideCos = 0.5
local besideFar = 8.0
local roadPush  = 0.6
local pushMax   = 2.5
local joinRule  = {
    tol   = 1.5,
    share = 0.35,
    merge = 4.5,
}
local ringRule = {
    len  = 300.0,
    turn = math.rad(150),
    back = math.rad(5),
    near = 6.0,
    out  = 0.3,
}
local armLook      = 8.0
local crossSin     = math.sin(math.rad(20))
local crossZ       = 3.0
local armSame      = 0.94
local mainStraight = -0.5
local chevRule     = {
    off = 1.5,
    gap = {6.0, 15.0},
    max = 7,
}
local bendRule = {
    radius = 40.0,
    before = 50.0,
    double = 40.0,
    clear  = 25.0,
    room   = 10.0,
    min    = 15.0,
}
local crossClear = 6.0
local surf       = {inner = 0.2, move = 1.5, same = 0.5}
local busClear   = 30.0
local doorClear  = 3.0
local lampRule   = {
    wide  = 3.5,
    both  = 14.0,
    reach = 12.0,
    step  = 1.0,
    junc  = 8.0,
    cross = 3.0,
    door  = 1.5,
    clear = 2.0,
}
local bollRule = {
    reach = 15.0,
    start = 1.0,
}
local treeRule = {
    half  = 1.2,
    inset = 1.6,
    tail  = 3.0,
    junc  = 10.0,
    cross = 4.0,
    door  = 3.0,
    clear = 3.0,
}
local boxStep    = 0.55
local areaCell   = 150.0
local groundRule = {up = 0.6, tol = 1.0, rise = 4.0}
local binIn      = 0.6
local wasteRule  = {
    inset = 0.6,
    door  = 2.0,
    clear = 3.0,
    step  = 1.4,
    extra = 0.4,
}
local smallClear = 1.2
local hydrantIn  = 0.6
local cafeRule   = {
    reach = 4.0,
    half  = 1.4,
    back  = 1.0,
    door  = 2.0,
    step  = 2.4,
    clear = 1.6,
}
local chairOff  = 0.58
local homeReach = 2.5
local shelterW  = 3.0
local mainHalf  = 3.5
local mainDrive = 0.9
local alongMin  = math.cos(math.rad(40))
local gridCell  = 20.0
local roadCell  = 25.0
local autoBase  = 19.444
local autoList  = {metric = {30, 50, 60, 80, 100, 120}, imperial = {20, 35, 40, 50, 60, 70}}

-- =============================================================================
-- STATE
-- =============================================================================

local sets = nil
local user = nil
local mdl  = {}

mdl.kinds = {thin = true, thick = true, any = true}
local seq = 0
local job = nil

-- =============================================================================
-- UTILITIES
-- =============================================================================

local flat = C.flat

local function unit(v)
    local f = flat(v)
    local l = f:length()
    return (l > 1e-9) and f / l or vec3(1, 0, 0)
end

local function rightOf(d)
    return vec3(d.y, -d.x, 0)
end

local function str(v)
    return type(v) == "string" and v ~= "" and v or nil
end

local function strList(v)
    local out = {}
    for _, s in ipairs(type(v) == "table" and v or {}) do
        if str(s) then out[#out + 1] = s end
    end
    return out
end

local inPoly = C.inPoly

local segDist = C.segNear

local function polyDist(poly, p)
    if inPoly(poly, p) then return 0.0 end
    local best = math.huge
    for i = 1, #poly do best = math.min(best, (segDist(poly[i], poly[i % #poly + 1], p))) end
    return best
end

local function modelDir(axis, v)
    if axis == "+y" then return vec3(v.x, v.y, 0) end
    if axis == "+x" then return vec3(-v.y, v.x, 0) end
    if axis == "-x" then return vec3(v.y, -v.x, 0) end
    return vec3(-v.x, -v.y, 0)
end

local function turnOf(a, b)
    return math.atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
end

-- =============================================================================
-- JOB
-- =============================================================================

local pause = C.jobPause

local function start(what, fn, ...)
    job      = C.jobStart(fn, ...)
    job.what = what
end

local function step(budget)
    local fin, ok, a, b, c = C.jobStep(job, budget)
    if not fin then return false end
    job = nil
    if not ok then error(a, 0) end
    return true, a, b, c
end

local function progress()
    if not job then return nil end
    return job.k, job.n, job.what
end

-- =============================================================================
-- SETS
-- =============================================================================

local function entryOf(v, front)
    if str(v) then return {shape = v, front = front} end
    if not (type(v) == "table" and str(v.shape)) then return nil end
    local e = {shape = v.shape, front = axes[v.front] and v.front or front, lift = tonumber(v.lift)}
    local w = type(v.with) == "table" and strList(v.with.list) or {}
    if #w > 0 then e.with = {list = w, lift = tonumber(v.with.lift) or 0.0} end
    return e
end

local function entryList(v, front)
    local out = {}
    for _, e in ipairs(type(v) == "table" and v or {}) do out[#out + 1] = entryOf(e, front) end
    return out
end

local function tab(v)
    return type(v) == "table" and v or {}
end

local function frac(v, def)
    v = tonumber(v)
    return v and math.max(0.0, math.min(1.0, v)) or def
end

local function cleanSet(t)
    t           = type(t) == "table" and t or {}
    local front = axes[t.front] and t.front or "-y"
    local item  = axes[t.itemFront] and t.itemFront or "-y"
    local share = tonumber(t.stopShare)
    local s     = {label = str(t.label) or "", metric = t.metric ~= false, stopShare = share and math.max(0.0, math.min(1.0, share)) or 0.5, signs = {}, speed = {},
                   ringGap = math.max(0.0, tonumber(t.ringGap) or 3.0),
                   shelter = entryList(t.shelter, item), pole = entryList(t.pole, item), bins = entryList(t.bins, item), props = entryList(t.props, item), itemFront = item}
    for k, v in pairs(type(t.signs) == "table" and t.signs or {}) do
        if signKinds[k] then s.signs[k] = entryOf(v, front) end
    end
    for k, v in pairs(type(t.speed) == "table" and t.speed or {}) do
        local e = tonumber(k) and entryOf(v, front)
        if e then
            e.v = tonumber(k)
            s.speed[#s.speed + 1] = e
        end
    end
    table.sort(s.speed, function(a, b) return a.v < b.v end)
    local L = tab(t.lamps)
    s.lamps = {share = frac(L.share, 0.5), both = frac(L.both, 0.3), types = {}}
    for _, e in ipairs(type(L.types) == "table" and L.types or {}) do
        local x = entryOf(e, item)
        if x then
            x.edge, x.wide = math.max(0.0, tonumber(e.edge) or 1.0), e.wide == true
            s.lamps.types[#s.lamps.types + 1] = x
        end
    end
    s.power = {poles = {}}
    for _, e in ipairs(type(tab(t.power).poles) == "table" and t.power.poles or {}) do
        local x = entryOf(e, item)
        if x then
            x.edge, x.arms = math.max(0.0, tonumber(e.edge) or 0.5), {}
            for _, a in ipairs(type(e.arms) == "table" and e.arms or {}) do
                local pts = {}
                for _, q in ipairs(type(a) == "table" and type(a.pts) == "table" and a.pts or {}) do
                    if type(q) == "table" and tonumber(q[1]) and tonumber(q[2]) and tonumber(q[3]) then pts[#pts + 1] = vec3(tonumber(q[1]), tonumber(q[2]), tonumber(q[3])) end
                end
                if #pts > 0 then x.arms[#x.arms + 1] = {kind = mdl.kinds[a.kind] and a.kind or "any", pts = pts} end
            end
            if #x.arms > 0 then s.power.poles[#s.power.poles + 1] = x end
        end
    end
    local T   = tab(t.trees)
    s.trees   = {share = frac(T.share, 0.3), gap = math.max(4.0, tonumber(T.gap) or 12.0), list = entryList(T.list, item), all = entryList(T.all, item)}
    local U   = tab(t.utility)
    local bf  = axes[U.boxFront] and U.boxFront or item
    s.utility = {boxGap = math.max(0.0, tonumber(U.boxGap) or 0.0), boxes = {}, hydrantGap = math.max(0.0, tonumber(U.hydrantGap) or 0.0), hydrants = entryList(U.hydrants, item)}
    for _, pair in ipairs(type(U.boxes) == "table" and U.boxes or {}) do
        local list = entryList(pair, bf)
        if #list > 0 then s.utility.boxes[#s.utility.boxes + 1] = list end
    end
    local cf      = tab(t.cafe)
    s.cafe        = {chance = frac(cf.chance, 0.0), tables = entryList(cf.tables, item), chairs = entryList(cf.chairs, item), umbrellas = entryList(cf.umbrellas, item), umbrellaShare = frac(cf.umbrellaShare, 0.0)}
    local B       = tab(t.bollards)
    local cnt     = type(B.count) == "table" and B.count or {}
    s.bollards    = {share = frac(B.share, 0.0), gap = math.max(0.5, tonumber(B.gap) or 1.0), lo = math.max(1, math.floor(tonumber(cnt[1]) or 3)), list = entryList(B.list, item)}
    s.bollards.hi = math.max(s.bollards.lo, math.floor(tonumber(cnt[2]) or s.bollards.lo))
    local X       = tab(t.waste)
    local wc      = type(X.count) == "table" and X.count or {}
    s.waste       = {list = entryList(X.list, item), extras = entryList(X.extras, item), lo = math.max(1, math.floor(tonumber(wc[1]) or 2))}
    s.waste.hi    = math.max(s.waste.lo, math.floor(tonumber(wc[2]) or s.waste.lo))
    s.trees.pit   = entryList(T.pit, item)
    s.tune        = {}
    local TU      = tab(t.tune)
    for _, g in ipairs(tuneKeys) do
        local src, dst = tab(TU[g.group]), {}
        for _, k in ipairs(g.keys) do
            local v = tonumber(src[k[1]])
            if v then dst[k[1]] = math.max(k[2], math.min(k[3], v)) end
        end
        s.tune[g.group] = dst
    end
    return s
end

local function loadSets()
    if sets then return sets end
    local raw = C.readJson(setsFile)
    sets      = {}
    for k, v in pairs(type(raw) == "table" and type(raw.sets) == "table" and raw.sets or {}) do sets[k] = cleanSet(v) end
    return sets
end

local function cleanOpts(raw)
    raw     = type(raw) == "table" and raw or {}
    local t = {}
    for k, v in pairs(defaults) do
        local r = raw[k]
        if type(v) == "number" then
            r    = tonumber(r)
            t[k] = r and (limits[k] and math.max(limits[k][1], math.min(limits[k][2], r)) or math.floor(r)) or v
        elseif type(v) == "boolean" then
            if type(r) == "boolean" then t[k] = r else t[k] = v end
        else
            t[k] = (k == "density") and (densities[r] and r or v) or v
        end
    end
    t.styles = {}
    for lvl, st in pairs(type(raw.styles) == "table" and raw.styles or {}) do
        if type(lvl) == "string" and (st == "mix" or (type(st) == "string" and loadSets()[st])) then t.styles[lvl:lower()] = st end
    end
    t.mine   = strList(raw.mine)
    t.custom = {}
    for _, c in ipairs(type(raw.custom) == "table" and raw.custom or {}) do
        if type(c) == "table" and str(c.key) and c.key:match("^u%d+$") and str(c.name) then t.custom[#t.custom + 1] = {key = c.key, name = c.name, models = strList(c.models)} end
    end
    if #t.custom == 0 and #t.mine > 0 then t.custom, t.mine = {{key = "u1", name = "my items", models = t.mine}}, {} end
    t.groupsOff = {}
    for _, k in ipairs(strList(raw.groupsOff)) do t.groupsOff[k] = true end
    t.off = {}
    for _, sh in ipairs(strList(raw.off)) do t.off[sh] = true end
    t.turn = {}
    for sh, n in pairs(type(raw.turn) == "table" and raw.turn or {}) do
        n = tonumber(n)
        if type(sh) == "string" and n and n % 4 ~= 0 then t.turn[sh] = math.floor(n) % 4 end
    end
    t.tune   = {}
    local rt = type(raw.tune) == "table" and raw.tune or {}
    for _, g in ipairs(tuneKeys) do
        local src = type(rt[g.group]) == "table" and rt[g.group] or {}
        local out = {}
        for _, k in ipairs(g.keys) do
            local v = tonumber(src[k[1]])
            if v then out[k[1]] = math.max(k[2], math.min(k[3], v)) end
        end
        t.tune[g.group] = out
    end
    for k, src in pairs(rt) do
        if type(k) == "string" and k:match("^u%d+$") and type(src) == "table" then
            local out = {}
            for _, kk in ipairs(tuneKeys[#tuneKeys - 1].keys) do
                local v = tonumber(src[kk[1]])
                if v then out[kk[1]] = math.max(kk[2], math.min(kk[3], v)) end
            end
            t.tune[k] = out
        end
    end
    return t
end

local function packOpts(t, all)
    local out = {}
    for k, v in pairs(defaults) do
        if t[k] ~= v then out[k] = t[k] end
    end
    if all and #t.mine > 0 then out.mine = t.mine end
    if all and #t.custom > 0 then out.custom = t.custom end
    if next(t.groupsOff) then out.groupsOff = tableKeysSorted(t.groupsOff) end
    if all and next(t.styles) then out.styles = t.styles end
    if next(t.off) then out.off = tableKeysSorted(t.off) end
    if next(t.turn) then out.turn = t.turn end
    for g, v in pairs(t.tune) do
        if next(v) then
            out.tune    = out.tune or {}
            out.tune[g] = v
        end
    end
    return out
end

local bound = {t = nil, fn = nil}

local function readUser()
    if not user then user = cleanOpts(C.readJson(userFile)) end
    return user
end

local function cur()
    readUser()
    local t = bound.t
    if not t then return user end
    t.styles, t.mine, t.custom = user.styles, user.mine, user.custom
    return t
end

local function save()
    if bound.t then return bound.fn(packOpts(bound.t)) end
    C.writeJson(userFile, packOpts(user, true))
end

local function use(t, fn)
    bound.t, bound.fn = t, fn
end

local function setOpt(key, v)
    if key == "mine" or key == "custom" then
        readUser()[key] = v
        return C.writeJson(userFile, packOpts(user, true))
    end
    cur()[key] = v
    save()
end

local function setOff(shape, v)
    cur().off[shape] = v or nil
    save()
end

local function setTurn(shape, n)
    cur().turn[shape] = (n % 4 ~= 0) and n % 4 or nil
    save()
end

local function setStyle(level, v)
    readUser().styles[(level or ""):lower()] = v
    C.writeJson(userFile, packOpts(user, true))
end

local function setTune(group, key, v, base)
    local t            = cur()
    t.tune[group]      = t.tune[group] or {}
    t.tune[group][key] = (v ~= base) and v or nil
    save()
end

local function resetTune(group)
    cur().tune[group] = {}
    save()
end

local function picked(o, level)
    return type(o.styles) == "table" and o.styles[(level or ""):lower()] or o.style
end

local function mapStyle(level)
    return usMaps[(level or ""):lower()] and "us" or "it"
end

local function styleOf(o, level)
    local st = picked(o, level)
    if st ~= "auto" and st ~= "mix" and st ~= nil then return st end
    return mapStyle(level)
end

local function joined(a, b)
    local out = {}
    for _, v in ipairs(a or {}) do out[#out + 1] = v end
    for _, v in ipairs(b or {}) do out[#out + 1] = v end
    return out
end

local function mixOf(base, other)
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    out.signs = {}
    for k, v in pairs(base.signs) do out.signs[k] = other.signs[k] and {v, other.signs[k]} or v end
    for k, v in pairs(other.signs) do out.signs[k] = out.signs[k] or v end
    for _, k in ipairs({"shelter", "pole", "bins", "props"}) do out[k] = joined(base[k], other[k]) end
    local f   = (base.metric == other.metric) and 1.0 or (base.metric and 1.609344 or 1 / 1.609344)
    out.speed = joined(base.speed)
    for _, e in ipairs(other.speed) do
        local c = {}
        for k, v in pairs(e) do c[k] = v end
        c.v                       = e.v * f
        out.speed[#out.speed + 1] = c
    end
    table.sort(out.speed, function(a, b) return a.v < b.v end)
    out.lamps   = {share = base.lamps.share, both = base.lamps.both, types = joined(base.lamps.types, other.lamps.types)}
    out.power   = {poles = joined(base.power.poles, other.power.poles)}
    out.trees   = {share = base.trees.share, gap = base.trees.gap, list = joined(base.trees.list, other.trees.list), all = joined(base.trees.all, other.trees.all), pit = joined(base.trees.pit, other.trees.pit)}
    out.utility = {boxGap = base.utility.boxGap, hydrantGap = base.utility.hydrantGap, boxes = joined(base.utility.boxes, other.utility.boxes), hydrants = joined(base.utility.hydrants, other.utility.hydrants)}
    out.cafe    = {chance = base.cafe.chance, umbrellaShare = math.max(base.cafe.umbrellaShare, other.cafe.umbrellaShare), tables = joined(base.cafe.tables, other.cafe.tables),
                    chairs = joined(base.cafe.chairs, other.cafe.chairs), umbrellas = joined(base.cafe.umbrellas, other.cafe.umbrellas)}
    out.bollards = {share = base.bollards.share, gap = base.bollards.gap, lo = base.bollards.lo, hi = base.bollards.hi, list = joined(base.bollards.list, other.bollards.list)}
    out.waste    = {lo = base.waste.lo, hi = base.waste.hi, list = joined(base.waste.list, other.waste.list), extras = joined(base.waste.extras, other.waste.extras)}
    out.tune     = {}
    for g, t in pairs(base.tune) do
        out.tune[g] = {}
        for k, v in pairs(t) do out.tune[g][k] = v end
        for k, v in pairs(other.tune[g] or {}) do
            if k == "share" and (out.tune[g][k] or 0) == 0 then out.tune[g][k] = v end
        end
    end
    return out
end

mdl.lists = {signs = {"signs", "speed"}, bus = {"shelter", "pole"}, lamps = {"lamps.types"}, power = {"power.poles"}, trees = {"trees.list", "trees.all"},
                    utility = {"utility.boxes", "utility.hydrants"}, cafe = {"cafe.tables", "cafe.chairs", "cafe.umbrellas"}, bollards = {"bollards.list"},
                    bins = {"bins"}, waste = {"waste.list", "waste.extras"}, props = {"props"}}

function mdl.shapeOf(e)
    return type(e) == "table" and e.shape or e
end

function mdl.listAt(t, path)
    for k in path:gmatch("[^%.]+") do t = type(t) == "table" and t[k] or nil end
    if type(t) ~= "table" or t[1] ~= nil then return type(t) == "table" and t or {} end
    local keys, out = {}, {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, k in ipairs(keys) do out[i] = t[k] end
    return out
end

local function modelsOf(set, key, o)
    local out, seen = {}, {}
    for _, c in ipairs(set.custom or {}) do
        if c.key == key then
            for _, e in ipairs(c.list) do out[#out + 1] = e.shape end
            return out
        end
    end
    for _, path in ipairs(mdl.lists[key] or {}) do
        if path ~= "trees.all" or o.allTrees then
            for _, e in ipairs(mdl.listAt(set, path)) do
                for _, x in ipairs((type(e) == "table" and e[1]) and e or {e}) do
                    local sh = mdl.shapeOf(x)
                    if type(sh) == "string" and not seen[sh] then out[#out + 1], seen[sh] = sh, true end
                end
            end
        end
    end
    return out
end

mdl.axes = {"+y", "+x", "-y", "-x"}

function mdl.turned(e, n)
    local c = {}
    for k, v in pairs(e) do c[k] = v end
    for i, a in ipairs(mdl.axes) do
        if a == e.front then c.front = mdl.axes[(i - 1 + n) % 4 + 1] end
    end
    return c
end

function mdl.dropOff(out, off, turn)
    if not next(off) and not next(turn) then return end
    for _, paths in pairs(mdl.lists) do
        for _, path in ipairs(paths) do
            local keys, t = {}, out
            for k in path:gmatch("[^%.]+") do keys[#keys + 1] = k end
            for i = 1, #keys - 1 do
                if type(t[keys[i]]) ~= "table" then t = nil break end
                local c = {}
                for k, v in pairs(t[keys[i]]) do c[k] = v end
                t[keys[i]] = c
                t = c
            end
            local list = t and t[keys[#keys]]
            if type(list) == "table" and list[1] == nil then
                local kept = {}
                for k, e in pairs(list) do
                    if e[1] then
                        local two = {}
                        for _, x in ipairs(e) do
                            if not off[mdl.shapeOf(x)] then two[#two + 1] = x end
                        end
                        kept[k] = #two > 1 and two or two[1]
                    elseif not off[mdl.shapeOf(e)] then kept[k] = e end
                end
                t[keys[#keys]] = kept
            elseif type(list) == "table" then
                local kept = {}
                for _, e in ipairs(list) do
                    local sh = mdl.shapeOf(e)
                    if not off[sh] then kept[#kept + 1] = (turn[sh] and type(e) == "table") and mdl.turned(e, turn[sh]) or e end
                end
                t[keys[#keys]] = kept
            end
        end
    end
end

local function setOf(o, level)
    local all = loadSets()
    local key = styleOf(o, level)
    local s   = all[key] or all.it
    if not s then return nil end
    if picked(o, level) == "mix" and all.it and all.us then s = mixOf(s, all[(key == "us") and "it" or "us"]) end
    local out = {}
    for k, v in pairs(s) do out[k] = v end
    out.key, out.signs = key, {}
    for k, v in pairs(s.signs) do out.signs[k] = v end
    if o.fill and all.it and key ~= "it" then
        for k, v in pairs(all.it.signs) do out.signs[k] = out.signs[k] or v end
        if #out.speed == 0 then out.speed = all.it.speed end
    end
    out.props = {}
    for _, v in ipairs(s.props) do out.props[#out.props + 1] = v end
    out.custom = {}
    for _, c in ipairs(o.custom or {}) do
        local list = {}
        for _, v in ipairs(c.models) do list[#list + 1] = {shape = v, front = s.itemFront} end
        out.custom[#out.custom + 1] = {key = c.key, name = c.name, list = list}
    end
    local off, turn = type(o.off) == "table" and o.off or {}, type(o.turn) == "table" and o.turn or {}
    mdl.dropOff(out, off, turn)
    for _, c in ipairs(out.custom) do
        local kept = {}
        for _, e in ipairs(c.list) do
            if not off[e.shape] then kept[#kept + 1] = turn[e.shape] and mdl.turned(e, turn[e.shape]) or e end
        end
        c.list = kept
    end
    return out
end

local function tuneOf(o, set)
    local out = {}
    for _, g in ipairs(tuneKeys) do
        local t = {}
        for _, k in ipairs(g.keys) do
            local u = ((o.tune or {})[g.group] or {})[k[1]]
            t[k[1]] = math.max(k[2], math.min(k[3], u or ((set.tune[g.group] or {})[k[1]]) or k[2]))
        end
        if t.lo and t.hi and t.lo > t.hi then t.lo, t.hi = t.hi, t.lo end
        out[g.group] = t
    end
    for _, c in ipairs(set.custom or {}) do
        local t = {}
        for k, v in pairs(out.props) do t[k] = ((o.tune or {})[c.key] or {})[k] or v end
        if t.lo > t.hi then t.lo, t.hi = t.hi, t.lo end
        out[c.key] = t
    end
    return out
end

local function between(p, lo, hi)
    return lo + (hi - lo) * p.rng()
end

local function speedEntry(set, ms)
    if not ms or ms ~= ms or ms <= 0 or ms > 200 or #set.speed == 0 then return nil end
    local v          = ms * (set.metric and 3.6 or 2.23694)
    local best, diff = nil, math.huge
    for _, e in ipairs(set.speed) do
        if math.abs(e.v - v) < diff then best, diff = e, math.abs(e.v - v) end
    end
    return best
end

-- =============================================================================
-- WALKS
-- =============================================================================

local function walkInfo(w)
    local cum = {0.0}
    for i = 2, #w.pts do cum[i] = cum[i - 1] + flat(w.pts[i] - w.pts[i - 1]):length() end
    w.cum, w.len = cum, cum[#cum]
    return w
end

local function walkAt(w, s)
    local cum = w.cum
    s         = math.max(0.0, math.min(w.len, s))
    for i = 1, #w.pts - 1 do
        if s <= cum[i + 1] or i == #w.pts - 1 then
            local l = cum[i + 1] - cum[i]
            local t = (l > 1e-9) and (s - cum[i]) / l or 0.0
            local p = w.pts[i] + (w.pts[i + 1] - w.pts[i]) * t
            local h = w.hw[i] + (w.hw[i + 1] - w.hw[i]) * t
            return p, unit(w.pts[i + 1] - w.pts[i]), h
        end
    end
    return w.pts[1], vec3(1, 0, 0), w.hw[1]
end

local function nearestOn(pts, p)
    local best, at = math.huge, nil
    for i = 1, #pts - 1 do
        local d, t = segDist(pts[i], pts[i + 1], p)
        if d < best then best, at = d, {i = i, t = t} end
    end
    return best, at
end

local function toRoad(w, roads, p, t)
    local r = roads[w.pid]
    if r and #r.pts >= 2 then
        local _, at = nearestOn(r.pts, p)
        if at then
            local q = r.pts[at.i] + (r.pts[at.i + 1] - r.pts[at.i]) * at.t
            if flat(q - p):length() > 1e-6 then return unit(q - p), unit(r.pts[at.i + 1] - r.pts[at.i]), r end
        end
    end
    local n = (w.side == "l") and rightOf(t) or -rightOf(t)
    return n, t, r
end

local function gridOf(walks)
    local g = {}
    for _, w in ipairs(walks) do
        for i = 1, #w.pts - 1 do
            local a, b = w.pts[i], w.pts[i + 1]
            local pad  = math.max(w.hw[i], w.hw[i + 1])
            for cx = math.floor((math.min(a.x, b.x) - pad) / gridCell), math.floor((math.max(a.x, b.x) + pad) / gridCell) do
                for cy = math.floor((math.min(a.y, b.y) - pad) / gridCell), math.floor((math.max(a.y, b.y) + pad) / gridCell) do
                    local k = cx .. ":" .. cy
                    g[k]    = g[k] or {}
                    g[k][#g[k] + 1] = {w = w, i = i}
                end
            end
        end
    end
    return g
end

local function walkNear(walks, roads, p, reach, along)
    pause()
    local best, hit, seen = reach, nil, {}
    walks.grid            = walks.grid or gridOf(walks)
    for cx = math.floor((p.x - reach) / gridCell), math.floor((p.x + reach) / gridCell) do
        for cy = math.floor((p.y - reach) / gridCell), math.floor((p.y + reach) / gridCell) do
            for _, e in ipairs(walks.grid[cx .. ":" .. cy] or {}) do
                local key = e.w.key .. "#" .. e.i
                if not seen[key] then
                    seen[key]     = true
                    local w, i    = e.w, e.i
                    local d, t0   = segDist(w.pts[i], w.pts[i + 1], p)
                    local s       = w.cum[i] + (w.cum[i + 1] - w.cum[i]) * t0
                    local q, t, h = walkAt(w, s)
                    local edge    = math.max(0.0, d - h)
                    if edge < best and (not along or math.abs(t:dot(along)) >= alongMin) then best, hit = edge, {w = w, s = s, p = q, t = t, hw = h} end
                end
            end
        end
    end
    if not hit then return nil end
    hit.n, hit.dir, hit.road = toRoad(hit.w, roads, hit.p, hit.t)
    hit.curb                 = hit.p + hit.n * math.max(0.0, hit.hw - curbIn)
    hit.back                 = hit.p - hit.n * math.max(0.0, hit.hw - backIn)
    return hit
end

-- =============================================================================
-- ROAD NETWORK
-- =============================================================================

local function roadInfo(r)
    local cum = {0.0}
    for i = 2, #r.pts do cum[i] = cum[i - 1] + flat(r.pts[i] - r.pts[i - 1]):length() end
    r.cum, r.len = cum, cum[#cum]
    r.fwd        = r.flip and -1 or 1
    local most   = 0.0
    for _, h in ipairs(r.hw) do most = math.max(most, h) end
    r.most           = most
    local turn, back = 0.0, 0.0
    for i = 2, #r.pts - 1 do
        local a = turnOf(flat(r.pts[i] - r.pts[i - 1]), flat(r.pts[i + 1] - r.pts[i]))
        turn    = turn + a
        back    = math.max(back, (turn * a < 0) and math.abs(a) or 0.0)
    end
    r.ring = r.len <= ringRule.len and math.abs(turn) >= ringRule.turn and back <= ringRule.back
    return r
end

local function roadAt(r, s)
    local cum = r.cum
    s         = math.max(0.0, math.min(r.len, s))
    for i = 1, #r.pts - 1 do
        if s <= cum[i + 1] or i == #r.pts - 1 then
            local l = cum[i + 1] - cum[i]
            local t = (l > 1e-9) and (s - cum[i]) / l or 0.0
            return r.pts[i] + (r.pts[i + 1] - r.pts[i]) * t, unit(r.pts[i + 1] - r.pts[i]), r.hw[i] + (r.hw[i + 1] - r.hw[i]) * t
        end
    end
    return r.pts[1], vec3(1, 0, 0), r.hw[1]
end

local function cellKey(x, y, cell)
    return math.floor(x / cell) .. ":" .. math.floor(y / cell)
end

local function roadGrid(roads)
    local g = {}
    for ri, r in ipairs(roads) do
        pause()
        for k = 1, #r.pts - 1 do
            local a, b = r.pts[k], r.pts[k + 1]
            local pad  = math.max(r.hw[k], r.hw[k + 1])
            for cx = math.floor((math.min(a.x, b.x) - pad) / roadCell), math.floor((math.max(a.x, b.x) + pad) / roadCell) do
                for cy = math.floor((math.min(a.y, b.y) - pad) / roadCell), math.floor((math.max(a.y, b.y) + pad) / roadCell) do
                    local key = cx .. ":" .. cy
                    g[key]    = g[key] or {}
                    g[key][#g[key] + 1] = {ri = ri, k = k}
                end
            end
        end
    end
    return g
end

local function roadNear(net, p, reach, skip, zTol)
    pause()
    local best, hit = math.huge, nil
    for cx = math.floor((p.x - reach) / roadCell), math.floor((p.x + reach) / roadCell) do
        for cy = math.floor((p.y - reach) / roadCell), math.floor((p.y + reach) / roadCell) do
            for _, e in ipairs(net.grid[cx .. ":" .. cy] or {}) do
                if e.ri ~= skip then
                    local r    = net.roads[e.ri]
                    local a, b = r.pts[e.k], r.pts[e.k + 1]
                    local d, t = segDist(a, b, p)
                    local q    = a + (b - a) * t
                    if d < best and d <= reach and math.abs(q.z - p.z) < (zTol or 5.0) then
                        best = d
                        hit  = {ri = e.ri, d = d, q = q, s = r.cum[e.k] + (r.cum[e.k + 1] - r.cum[e.k]) * t, hw = r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t, t = unit(b - a)}
                    end
                end
            end
        end
    end
    return hit
end

local function roadUnder(net, p, clear)
    local best, hit = 0.0, nil
    for _, e in ipairs(net.grid[cellKey(p.x, p.y, roadCell)] or {}) do
        local r    = net.roads[e.ri]
        local a, b = r.pts[e.k], r.pts[e.k + 1]
        local d, t = segDist(a, b, p)
        local q    = a + (b - a) * t
        local h    = r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t
        local deep = h + clear - d
        if deep > best and math.abs(q.z - p.z) < 5.0 then best, hit = deep, {q = q, hw = h, d = d} end
    end
    return hit
end

local function roadBeside(net, p, reach, t)
    local best, hit = math.huge, nil
    for cx = math.floor((p.x - reach) / roadCell), math.floor((p.x + reach) / roadCell) do
        for cy = math.floor((p.y - reach) / roadCell), math.floor((p.y + reach) / roadCell) do
            for _, e in ipairs(net.grid[cx .. ":" .. cy] or {}) do
                local r    = net.roads[e.ri]
                local a, b = r.pts[e.k], r.pts[e.k + 1]
                if math.abs(unit(b - a):dot(t)) >= besideMin then
                    local d, f = segDist(a, b, p)
                    local q    = a + (b - a) * f
                    if d < best and d <= reach and math.abs(q.z - p.z) < 5.0 then best, hit = d, q end
                end
            end
        end
    end
    return hit
end

local function canIn(r, arm)
    return not r.ow or arm.sg ~= r.fwd
end

local function canOut(r, arm)
    return not r.ow or arm.sg == r.fwd
end

local function mainOf(net, node)
    local A, per = node.arms, {}
    local ring   = {}
    for i, a in ipairs(A) do
        if net.roads[a.ri].ring then ring[i] = true end
    end
    if next(ring) then return ring end
    for i, a in ipairs(A) do
        per[a.ri] = per[a.ri] or {}
        per[a.ri][#per[a.ri] + 1] = i
    end
    local best, wide = nil, -1.0
    for _, list in pairs(per) do
        local w = 0.0
        for _, i in ipairs(list) do w = math.max(w, A[i].hw) end
        if #list >= 2 and w > wide then best, wide = list, w end
    end
    local main = {}
    if best then
        for _, i in ipairs(best) do main[i] = true end
        return main
    end
    local pick, score = nil, -math.huge
    for i = 1, #A do
        for k = i + 1, #A do
            local d  = A[i].d:dot(A[k].d)
            local sc = -d * 4.0 + (A[i].hw + A[k].hw) * 0.25 + ((d <= mainStraight) and 10.0 or 0.0)
            if sc > score then pick, score = {i, k}, sc end
        end
    end
    if pick then main[pick[1]], main[pick[2]] = true, true end
    return main
end

local function crossingsOf(net)
    local out, seen = {}, {}
    for _, list in pairs(net.grid) do
        pause()
        for i = 1, #list do
            for k = i + 1, #list do
                local e, f = list[i], list[k]
                if e.ri ~= f.ri then
                    local key = (e.ri < f.ri) and (e.ri .. ":" .. e.k .. ":" .. f.ri .. ":" .. f.k) or (f.ri .. ":" .. f.k .. ":" .. e.ri .. ":" .. e.k)
                    if not seen[key] then
                        seen[key] = true
                        local r, q   = net.roads[e.ri], net.roads[f.ri]
                        local a, b   = r.pts[e.k], r.pts[e.k + 1]
                        local c, d   = q.pts[f.k], q.pts[f.k + 1]
                        local u, v   = flat(b - a), flat(d - c)
                        local den    = u.x * v.y - u.y * v.x
                        local lu, lv = u:length(), v:length()
                        if lu > 1e-6 and lv > 1e-6 and math.abs(den) / (lu * lv) > crossSin then
                            local w  = flat(c - a)
                            local t  = (w.x * v.y - w.y * v.x) / den
                            local t2 = (w.x * u.y - w.y * u.x) / den
                            if t >= 0 and t <= 1 and t2 >= 0 and t2 <= 1 then
                                local p1, p2 = a + (b - a) * t, c + (d - c) * t2
                                if math.abs(p1.z - p2.z) < crossZ then
                                    out[#out + 1] = {p = (p1 + p2) / 2.0, ri = e.ri, si = r.cum[e.k] + lu * t, rj = f.ri, sj = q.cum[f.k] + lv * t2}
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

local function buildNet(roads)
    local net = {roads = roads, grid = roadGrid(roads), nodes = {}, edges = {}}
    local pts = {}
    for ri, r in ipairs(roads) do
        for _, end_ in ipairs({1, #r.pts}) do
            local p = r.pts[end_]
            pts[#pts + 1] = {p = p, ri = ri, s = r.cum[end_]}
            local h = roadNear(net, p, math.max(joinRule.tol, r.hw[end_] * 2.0), ri)
            if h and h.d < math.max(joinRule.tol, joinRule.share * 2.0 * h.hw) then pts[#pts + 1] = {p = h.q, ri = h.ri, s = h.s} end
        end
    end
    for _, x in ipairs(crossingsOf(net)) do
        pts[#pts + 1] = {p = x.p, ri = x.ri, s = x.si}
        pts[#pts + 1] = {p = x.p, ri = x.rj, s = x.sj}
    end
    local par = {}
    for i = 1, #pts do par[i] = i end
    local function find(i)
        while par[i] ~= i do
            par[i] = par[par[i]]
            i      = par[i]
        end
        return i
    end
    local cells = {}
    for i, q in ipairs(pts) do
        local key  = cellKey(q.p.x, q.p.y, joinRule.merge)
        cells[key] = cells[key] or {}
        cells[key][#cells[key] + 1] = i
    end
    for i, q in ipairs(pts) do
        local cx, cy = math.floor(q.p.x / joinRule.merge), math.floor(q.p.y / joinRule.merge)
        for dx = -1, 1 do
            for dy = -1, 1 do
                for _, j in ipairs(cells[(cx + dx) .. ":" .. (cy + dy)] or {}) do
                    local o = pts[j].p
                    if j > i and flat(o - q.p):length() < joinRule.merge and math.abs(o.z - q.p.z) < 3.0 then par[find(i)] = find(j) end
                end
            end
        end
    end
    local idOf, cuts = {}, {}
    for i, q in ipairs(pts) do
        local root = find(i)
        if not idOf[root] then
            net.nodes[#net.nodes + 1] = {sum = vec3(0, 0, 0), n = 0, arms = {}}
            idOf[root]                = #net.nodes
        end
        local node = net.nodes[idOf[root]]
        node.sum   = node.sum + q.p
        node.n     = node.n + 1
        cuts[q.ri] = cuts[q.ri] or {}
        cuts[q.ri][#cuts[q.ri] + 1] = {s = q.s, id = idOf[root]}
    end
    for _, node in ipairs(net.nodes) do node.pos = node.sum / node.n end
    for ri, list in pairs(cuts) do
        table.sort(list, function(a, b) return a.s < b.s end)
        local r = roads[ri]
        for k = 1, #list - 1 do
            local a, b = list[k], list[k + 1]
            if a.id ~= b.id and b.s - a.s >= 0.5 then
                local e = {ri = ri, s0 = a.s, s1 = b.s, a = a.id, b = b.id}
                net.edges[#net.edges + 1] = e
                for _, side in ipairs({{a.id, 1, a.s, b.id}, {b.id, -1, b.s, a.id}}) do
                    local node      = net.nodes[side[1]]
                    local len       = e.s1 - e.s0
                    local p0, _, hw = roadAt(r, side[3])
                    local p1        = roadAt(r, side[3] + side[2] * math.min(armLook, len))
                    local arm       = {ri = ri, sg = side[2], s = side[3], len = len, hw = hw, d = unit(p1 - p0), far = side[4], node = side[1], p = p0, lo = -hw, hi = hw, mid = 0.0,
                                       rw = hw, parts = {{p = p0, hw = hw}}, with = {}}
                    local same = nil
                    for _, o in ipairs(node.arms) do
                        if o.d:dot(arm.d) > armSame then same = o end
                    end
                    if not same then
                        node.arms[#node.arms + 1] = arm
                    elseif same.ri ~= arm.ri then
                        mdl.mergeArm(same, arm)
                    end
                end
            end
        end
    end
    net.rings = {}
    for _, r in ipairs(roads) do
        if r.ring then
            local mid = vec3(0, 0, 0)
            for _, q in ipairs(r.pts) do mid = mid + q / #r.pts end
            local rad = 0.0
            for _, q in ipairs(r.pts) do rad = math.max(rad, flat(q - mid):length()) end
            net.rings[#net.rings + 1] = {mid = mid, rad = rad + r.most}
        end
    end
    for _, node in ipairs(net.nodes) do
        for _, g in ipairs(net.rings) do
            if flat(node.pos - g.mid):length() < g.rad + ringRule.near and math.abs(node.pos.z - g.mid.z) < 6.0 then node.ring = g end
        end
        if #node.arms >= 3 then node.main = mainOf(net, node) end
    end
    return net
end

local function armSpot(net, arm, dist, away, side, off)
    local r       = net.roads[arm.ri]
    local s       = arm.s + arm.sg * math.min(dist, math.max(0.5, arm.len - 0.5))
    local p, t, h = roadAt(r, s)
    local travel  = t * (away and arm.sg or -arm.sg)
    local w       = math.max(h, arm.hw)
    return p + rightOf(t * arm.sg) * arm.mid + rightOf(travel) * (side * (w + off)), travel
end

local function speedOf(r, hw, metric)
    if r.speed and r.speed > 0 then return r.speed end
    local list = metric and autoList.metric or autoList.imperial
    local per  = metric and 3.6 or 2.24
    local auto = autoBase * math.max(0.4, math.min(2.0, ((hw * (r.ow and 2 or 1) + 5) / 8) * r.drv))
    for i, v in ipairs(list) do
        if v / per > auto then return (i == 1 and v or list[i - 1]) / per end
    end
    return list[#list] / per
end

local function deadFrom(net, arm)
    local len, at, from = arm.len, arm.far, arm.node
    while len <= deadLen do
        local node = net.nodes[at]
        if #node.arms == 1 then return len >= deadMin end
        if #node.arms ~= 2 then return false end
        local nxt     = (node.arms[1].far == from) and node.arms[2] or node.arms[1]
        len, from, at = len + nxt.len, at, nxt.far
    end
    return false
end

local function findCurves(r)
    local out, cur = {}, nil
    local s        = 0.0
    while s <= r.len do
        local _, t0 = roadAt(r, s - curveRule.span)
        local _, t1 = roadAt(r, s + curveRule.span)
        local span  = math.min(r.len, s + curveRule.span) - math.max(0.0, s - curveRule.span)
        local k     = (span > 1e-6) and turnOf(t0, t1) / span or 0.0
        if math.abs(k) > curveRule.min and (not cur or k * cur.sg > 0) then
            cur      = cur or {s0 = s, sg = (k > 0) and 1 or -1, ang = 0.0, kmax = 0.0}
            cur.ang  = cur.ang + math.abs(k) * curveRule.step
            cur.kmax = math.max(cur.kmax, math.abs(k))
            cur.s1   = s
        else
            if cur and cur.ang >= curveRule.angle then out[#out + 1] = cur end
            cur = (math.abs(k) > curveRule.min) and {s0 = s, sg = (k > 0) and 1 or -1, ang = math.abs(k) * curveRule.step, kmax = math.abs(k), s1 = s} or nil
        end
        s = s + curveRule.step
    end
    if cur and cur.ang >= curveRule.angle then out[#out + 1] = cur end
    return out
end

-- =============================================================================
-- PLAN
-- =============================================================================

mdl.grids = setmetatable({}, {__mode = "k"})

function mdl.key(x, y)
    return x * 1000003 + y
end

function mdl.put(g, cell, q, v)
    local k = mdl.key(math.floor(q.x / cell), math.floor(q.y / cell))
    g[k]    = g[k] or {}
    g[k][#g[k] + 1] = v or q
end

function mdl.around(g, cell, pos, reach, fn)
    local r      = math.ceil(reach / cell)
    local cx, cy = math.floor(pos.x / cell), math.floor(pos.y / cell)
    for dx = -r, r do
        for dy = -r, r do
            for _, v in ipairs(g[mdl.key(cx + dx, cy + dy)] or {}) do
                if fn(v) then return true end
            end
        end
    end
    return false
end

local function nearAny(list, pos, gap)
    if #list < 24 then
        for _, q in ipairs(list) do
            if flat(q - pos):length() < gap then return true end
        end
        return false
    end
    local g = mdl.grids[list]
    if not g then
        g = {}
        for _, q in ipairs(list) do mdl.put(g, 16, q) end
        mdl.grids[list] = g
    end
    return mdl.around(g, 16, pos, gap, function(q) return flat(q - pos):length() < gap end)
end

local function inHome(ctx, q)
    local near = ctx.homeGrid and (ctx.homeGrid[mdl.key(math.floor(q.x / 32), math.floor(q.y / 32))] or {}) or ctx.homes
    for _, h in ipairs(near) do
        if flat(q - h.mid):length() <= h.reach and inPoly(h.poly, q) then return true end
    end
    return false
end

function mdl.onWalk(ctx, hit, p)
    local w, side = hit.w, vec3(-hit.t.y, hit.t.x, 0)
    local lat     = flat(p - hit.p):dot(side)
    for k = 0, 2 * math.floor(slide.max / slide.step) do
        local ds      = math.ceil(k / 2) * slide.step * ((k % 2 == 0) and 1 or -1)
        local q, t, h = walkAt(w, hit.s + ds)
        local n       = vec3(-t.y, t.x, 0)
        local in_     = math.max(0.0, h - snapIn)
        for _, x in ipairs({lat, 0.0, in_, -in_}) do
            local c = q + n * math.max(-in_, math.min(in_, x))
            if not roadUnder(ctx.net, c, roadClear) then return c end
        end
    end
    return nil
end

local function fit(ctx, p, tag)
    local snap = ctx.snapWalks or ctx.walks
    local hit
    if #snap > 0 then
        hit = walkNear(snap, ctx.walkRoads, p, snapReach)
        if hit then
            local off = flat(p - hit.p)
            local l   = off:length()
            local in_ = math.max(0.0, hit.hw - snapIn)
            if l > in_ then p = hit.p + ((l > 1e-6) and off / l or hit.n) * in_ end
            tag = hit.w.key
        end
    end
    if hit and roadUnder(ctx.net, p, roadClear) then
        p = mdl.onWalk(ctx, hit, p)
        if not p then return nil end
    end
    local start = p
    for _ = 1, 3 do
        local r = roadUnder(ctx.net, p, roadClear)
        if not r then break end
        local n = flat(p - r.q)
        if n:length() < 1e-3 then return nil end
        p = r.q + unit(n) * (r.hw + roadPush)
    end
    if roadUnder(ctx.net, p, roadClear) or flat(p - start):length() > pushMax then return nil end
    if inHome(ctx, p) then return nil end
    for _, g in ipairs(ctx.net.rings) do
        if flat(p - g.mid):length() < g.rad then return nil end
    end
    return p, tag
end

local function newPlan(o, set, rng)
    local p = {o = o, set = set, rng = rng, items = {}, tune = tuneOf(o, set), grid = {}}
    function p.free(pos, gap)
        return not mdl.around(p.grid, 8, pos, gap, function(e) return not e.gone and flat(e.pos - pos):length() < gap end)
    end
    function p.add(e)
        p.items[#p.items + 1] = e
        mdl.put(p.grid, 8, e.pos, e)
        return e
    end
    function p.sign(kind, entry, pos, travel, tag, post)
        if entry and entry[1] then entry = entry[math.floor(p.rng() * #entry) + 1] end
        if not entry then return false end
        local near = {}
        mdl.around(p.grid, 8, pos, signGap, function(e) if not e.gone then near[e] = true end end)
        for i = next(near) and #p.items or 0, 1, -1 do
            local e = p.items[i]
            if near[e] and e.sign and (not post or e.post ~= post) and flat(e.pos - pos):length() < signGap and e.face:dot(-travel) > signSame then
                if signKinds[kind] >= signKinds[e.role] then return false end
                table.remove(p.items, i)
                e.gone = true
            end
        end
        local face = -travel
        return p.add({role = kind, sign = true, shape = entry.shape, pos = pos, face = face, dir = modelDir(entry.front, face), walk = tag, post = post})
    end
    function p.item(role, entry, pos, face, tag)
        return p.add({role = role, shape = entry.shape, pos = pos, face = face, dir = modelDir(entry.front, face), walk = tag, lift = entry.lift})
    end
    return p
end

local function roadTag(r)
    return r.pid .. "|x|0"
end

local function inScope(ctx, p, reach)
    if not ctx.scope then return true end
    return walkNear(ctx.walks, ctx.walkRoads, p, reach) ~= nil
end

mdl.signApart = {gap = 1.0, step = 0.6, tries = 4}

function mdl.signRoom(p, ctx, at, travel, tag, any)
    local o = mdl.signApart
    local function taken(q)
        return mdl.around(p.grid, 8, q, o.gap, function(e) return e.sign and not e.gone and flat(e.pos - q):length() < o.gap and (any or e.face:dot(-travel) <= signSame) end)
    end
    if not at or not taken(at) then return at, tag end
    for k = 1, o.tries do
        for _, way in ipairs({-1, 1}) do
            local q, t = fit(ctx, at + travel * (way * o.step * k), tag)
            if q and not taken(q) then return q, t end
        end
    end
    return at, tag
end

local function armSign(p, ctx, kind, entry, arm, dist, away, side)
    if not entry then return end
    local r           = ctx.net.roads[arm.ri]
    local pos, travel = armSpot(ctx.net, arm, dist, away, side, edgeOff)
    local at, tag     = fit(ctx, pos, roadTag(r))
    if tag == roadTag(r) then
        local far = mdl.walkOut(ctx, pos, rightOf(travel) * side, travel)
        if far then at, tag = fit(ctx, far, roadTag(r)) end
    end
    at, tag = mdl.signRoom(p, ctx, at, travel, tag)
    local e = at and p.sign(kind, entry, at, travel, tag)
    if e and kind == "stop" then e.arm, e.dist = arm, dist end
    return e
end

local function junctionSigns(p, ctx)
    local S, net = p.set.signs, ctx.net
    for _, node in ipairs(net.nodes) do
        local A    = node.arms
        local wide = 0.0
        for _, a in ipairs(A) do wide = math.max(wide, a.hw) end
        local some   = inScope(ctx, node.pos, wide + nodeReach)
        local onRing = false
        for _, a in ipairs(A) do onRing = onRing or net.roads[a.ri].ring end
        if some and #A >= 3 and (not node.ring or onRing) then
            local crossOf = function(i)
                local h = 0.0
                for k, o in ipairs(A) do
                    if k ~= i then h = math.max(h, o.hw) end
                end
                return h
            end
            local mainHw = 0.0
            for i in pairs(node.main) do mainHw = math.max(mainHw, A[i].hw) end
            local kind = (p.rng() < p.set.stopShare) and "stop" or "give_way"
            for i in pairs(node.main) do
                if net.roads[A[i].ri].ring then kind = "give_way" end
            end
            for i, a in ipairs(A) do
                local r       = net.roads[a.ri]
                local cross   = crossOf(i)
                local outward = not node.ring or a.d:dot(unit(node.pos - node.ring.mid)) > ringRule.out
                if not node.main[i] and canIn(r, a) and outward then armSign(p, ctx, kind, S[kind] or S.give_way or S.stop, a, mainHw + yieldGap, false, 1) end
                if r.ow and not r.ring and canOut(r, a) and not canIn(r, a) then
                    for _, side in ipairs({1, -1}) do armSign(p, ctx, "one_way", S.one_way, a, cross + oneWayIn, true, side) end
                elseif r.ow and not r.ring and canIn(r, a) and not canOut(r, a) then
                    for _, side in ipairs({1, -1}) do armSign(p, ctx, "no_entry", S.no_entry, a, cross + oneWayIn, true, side) end
                end
                if not r.ow and not node.main[i] and deadFrom(net, a) then armSign(p, ctx, "dead_end", S.dead_end, a, cross + deadIn, true, 1) end
                if canOut(r, a) and a.len >= speedIn * 3.0 then
                    local v, top = speedOf(r, a.hw, p.set.metric), 0.0
                    for k, o in ipairs(A) do
                        if k ~= i then top = math.max(top, speedOf(net.roads[o.ri], o.hw, p.set.metric)) end
                    end
                    if math.abs(v - top) * 3.6 >= speedStep then armSign(p, ctx, "speed", speedEntry(p.set, v), a, cross + speedIn, true, 1) end
                end
            end
        end
    end
end

function mdl.ringSigns(p, ctx)
    local S = p.set.signs
    if not S.roundabout then return end
    for _, node in ipairs(ctx.net.nodes) do
        if node.ring and #node.arms >= 3 and inScope(ctx, node.pos, nodeReach + 10.0) then
            local ins, wide = {}, 0.0
            for _, a in ipairs(node.arms) do
                local r = ctx.net.roads[a.ri]
                if not r.ring and a.d:dot(unit(node.pos - node.ring.mid)) > ringRule.out then
                    if canIn(r, a) then ins[#ins + 1] = a end
                else
                    wide = math.max(wide, a.hw)
                end
            end
            for _, a in ipairs(ins) do
                local e = armSign(p, ctx, "roundabout", S.roundabout, a, wide + yieldGap + p.set.ringGap, false, 1)
                if e then e.ring = node.ring end
            end
        end
    end
    local list = {}
    for _, e in ipairs(p.items) do
        if e.role == "roundabout" and not e.gone then
            local out = unit(e.pos - e.ring.mid)
            if out:dot(e.face) < mdl.ringRule.facing then e.gone = true else list[#list + 1] = e end
        end
    end
    table.sort(list, function(a, b) return flat(a.pos - a.ring.mid):length() < flat(b.pos - b.ring.mid):length() end)
    local kept = {}
    for _, e in ipairs(list) do
        for _, k in ipairs(kept) do
            local d = e.pos - k.pos
            if flat(k.ring.mid - e.ring.mid):length() < mdl.ringRule.lane * 3.0 and k.face:dot(e.face) > mdl.ringRule.same and math.abs(flat(d):dot(rightOf(k.face))) < mdl.ringRule.lane and flat(d):length() < mdl.ringRule.reach then e.gone = true break end
        end
        if not e.gone then kept[#kept + 1] = e end
    end
    for i = #p.items, 1, -1 do
        if p.items[i].gone and p.items[i].role == "roundabout" then table.remove(p.items, i) end
    end
end

mdl.ringRule = {facing = 0.8, same = 0.7, lane = 4.0, reach = 30.0}

mdl.signOut = {step = 1.0, far = 10.0, reach = 5.0}

function mdl.walkOut(ctx, pos, out, along)
    local W = mdl.signOut
    for d = W.step, W.far, W.step do
        local hit = walkNear(ctx.snapWalks or ctx.walks, ctx.walkRoads, pos + out * d, W.reach, along)
        if hit and flat(hit.p - pos):dot(out) > 0 then return hit.curb end
    end
    return nil
end

mdl.crossRule = {gap = 2.0, w = 2.0, len = 6.0, near = 10.0, side = 1.5, reach = 2.5, same = 0.5, far = 9.0}

function mdl.curbAt(ctx, c, n, hw)
    local R = mdl.crossRule
    for d = hw + R.side, R.far, 1.0 do
        local hit = walkNear(ctx.walks, ctx.walkRoads, c + n * d, R.reach, vec3(n.y, -n.x, 0))
        if hit then
            local edge = flat(hit.p - c):dot(n) - hit.hw
            if edge > 0.5 then return c + n * edge end
        end
    end
    return nil
end

function mdl.crossings(p, ctx)
    local R = mdl.crossRule
    for _, node in ipairs(ctx.net.nodes) do
        if #node.arms >= 3 then
            for _, arm in ipairs(node.arms) do
                local mouth = 0.0
                for _, o in ipairs(node.arms) do
                    if o ~= arm then mouth = math.max(mouth, o.hw) end
                end
                mouth = mouth + R.gap
                if arm.len >= mouth + R.len then
                    local c    = arm.p + arm.d * mouth
                    local n    = rightOf(arm.d)
                    local have = false
                    for _, x in ipairs(ctx.crossings) do
                        if segDist(x.a, x.b, c) < R.near and math.abs(unit(x.b - x.a):dot(n)) > R.same then have = true end
                    end
                    local r    = ctx.net.roads[arm.ri]
                    local a, b = mdl.curbAt(ctx, c, -n, arm.hw), mdl.curbAt(ctx, c, n, arm.hw)
                    if not have and a and b and inScope(ctx, c, R.near) then
                        local e = p.add({role = "crossing", shape = crossMat, pos = c, face = n, dir = n, walk = roadTag(r), cross = {a = a, b = b, w = R.w}})
                        ctx.crossings[#ctx.crossings + 1] = {a = a, b = b, w = R.w, made = e}
                        ctx.crossPts[#ctx.crossPts + 1]   = a
                        ctx.crossPts[#ctx.crossPts + 1]   = b
                    end
                end
            end
        end
    end
end

mdl.markRule = {mat = "m_decal_roadmarkings_01", laneW = 3.5, rows = 4, cols = 4, size = 3.5, back = 0.9, line = 1.0, arrow = 6.0, second = 26.0, long = 50.0, wide = 5.0, straight = 0.9,
                room = 0.8, push = 20.0, lane = 2.75, along = 0.8, snap = 6.0, apart = 6.0, pair = 4.5, pairBack = 1.5, zebra = 15.0, pairLeft = 0.8, pairSide = 0.56, twin = 1.5, mid = 3.4,
                frames = {left = 0, right = 1, straight = 2, stop = 3, bus = 6}, sizes = {[0] = 4.5, [1] = 3.7, [2] = 3.4, [3] = 3.5, [6] = 3.5}}

function mdl.mark(p, r, frame, pos, tan, size)
    size                  = size or mdl.markRule.sizes[frame] or mdl.markRule.size
    p.items[#p.items + 1] = {role = "mark", shape = mdl.markRule.mat, pos = pos, face = tan, dir = vec3(-tan.y, tan.x, 0), walk = roadTag(r), mark = {frame = frame, size = size}}
end

function mdl.inMouth(ctx, pos, half)
    if not ctx.mouths then
        ctx.mouths = {}
        for _, node in ipairs(ctx.net.nodes) do
            if #node.arms >= 3 then
                local r = 0.0
                for _, a in ipairs(node.arms) do r = math.max(r, a.hw) end
                ctx.mouths[#ctx.mouths + 1] = {pos = node.pos, r = r}
            end
        end
    end
    for _, m in ipairs(ctx.mouths) do
        if flat(pos - m.pos):length() < m.r + half + mdl.markRule.room then return true end
    end
    return false
end

function mdl.lanesOn(r, k, travel, hw)
    local fwd = unit(r.pts[k + 1] - r.pts[k]) * (r.flip and -1 or 1)
    local own = fwd:dot(travel) > 0
    if r.ow and not own then return 0, 0 end
    local ll, lr = math.max(0, math.floor(r.ll or -1)), math.max(0, math.floor(r.lr or -1))
    if r.ll == nil and r.lr == nil then ll, lr = (r.ow and 0 or 1), 1 end
    if r.ow then return math.max(1, ll + lr), math.max(1, ll + lr) end
    if ll + lr == 0 then ll, lr = 1, 1 end
    return math.max(1, own and lr or ll), ll + lr
end

function mdl.armLanes(r, arm)
    if r.ll == nil and r.lr == nil then return r.ow and math.max(1, math.floor(arm.hw * 2.0 / mdl.markRule.laneW)) or math.max(1, math.floor(arm.hw / mdl.markRule.laneW)) end
    local ll, lr = math.max(0, math.floor(r.ll or 0)), math.max(0, math.floor(r.lr or 0))
    if r.ow then return math.max(1, ll + lr) end
    if ll + lr == 0 then return 1 end
    local own = (arm.sg == -1) ~= (r.flip == true)
    return math.max(1, own and lr or ll)
end

function mdl.laneOf(ctx, q, travel)
    local M_   = mdl.markRule
    local R    = rightOf(travel)
    local wide = {d = math.huge}
    local thin = {side = -math.huge}
    local cand = {}
    for cx = math.floor(q.x / roadCell) - 1, math.floor(q.x / roadCell) + 1 do
        for cy = math.floor(q.y / roadCell) - 1, math.floor(q.y / roadCell) + 1 do
            for _, e in ipairs(ctx.net.grid[cx .. ":" .. cy] or {}) do
                local r    = ctx.net.roads[e.ri]
                local a, b = r.pts[e.k], r.pts[e.k + 1]
                if math.abs(unit(b - a):dot(travel)) > M_.along then
                    local d, t = segDist(a, b, q)
                    local c    = a + (b - a) * t
                    local hw   = r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t
                    local side = flat(c - q):dot(R)
                    if hw < M_.lane then
                        if d <= M_.snap and side > thin.side and not (r.ow and unit(b - a):dot(travel) * (r.flip and -1 or 1) < 0) then thin = {side = side, c = c} end
                    elseif d <= M_.snap + 2.0 * hw then
                        local u = unit(flat(b - a))
                        local w = {d = d, r = r, k = e.k, c = c, hw = hw, side = side, R = rightOf(u:dot(travel) > 0 and u or -u)}
                        cand[#cand + 1] = w
                        if d <= math.max(hw, M_.snap) and d < wide.d then wide = w end
                    end
                end
            end
        end
    end
    local twin = wide.r and not wide.r.ow and mdl.twinOf(cand, wide)
    if twin then
        local own    = (twin.side > wide.side) and twin or wide
        local n      = math.max(1, math.floor(math.max(own.r.ll or 1, own.r.lr or 1)))
        local w, out = 2.0 * own.hw / n, {}
        for i = 1, n do out[i] = own.c + own.R * (own.hw - (i - 0.5) * w) end
        return out[1], out
    end
    if wide.r and (not thin.c or wide.d <= 0.5) then
        local n, all = mdl.lanesOn(wide.r, wide.k, travel, wide.hw)
        if n == 0 then return nil end
        local w, out = 2.0 * wide.hw / all, {}
        for i = 1, n do out[i] = wide.c + wide.R * (wide.hw - (i - 0.5) * w) end
        return out[1], out
    end
    if thin.c then return thin.c, {thin.c} end
    return nil
end

function mdl.twinOf(cand, w)
    for _, o in ipairs(cand) do
        if o.r ~= w.r and not o.r.ow and math.abs(math.abs(o.side - w.side) - (o.hw + w.hw)) < mdl.markRule.twin then return o end
    end
    return nil
end

function mdl.onLane(ctx, q, travel)
    for cx = math.floor(q.x / roadCell) - 1, math.floor(q.x / roadCell) + 1 do
        for cy = math.floor(q.y / roadCell) - 1, math.floor(q.y / roadCell) + 1 do
            for _, e in ipairs(ctx.net.grid[cx .. ":" .. cy] or {}) do
                local r    = ctx.net.roads[e.ri]
                local a, b = r.pts[e.k], r.pts[e.k + 1]
                local d, t = segDist(a, b, q)
                if math.abs(unit(b - a):dot(travel)) > mdl.markRule.along and d < r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t then return true end
            end
        end
    end
    return false
end

function mdl.onOther(ctx, pos, half, ri, travel)
    if not ri then return false end
    ctx.streets = ctx.streets or mdl.streets(ctx.net)
    local own   = ctx.streets[ri].id
    for cx = math.floor((pos.x - half) / roadCell) - 1, math.floor((pos.x + half) / roadCell) + 1 do
        for cy = math.floor((pos.y - half) / roadCell) - 1, math.floor((pos.y + half) / roadCell) + 1 do
            for _, e in ipairs(ctx.net.grid[cx .. ":" .. cy] or {}) do
                local r = ctx.net.roads[e.ri]
                if ctx.streets[e.ri].id ~= own then
                    local a, b = r.pts[e.k], r.pts[e.k + 1]
                    local d, t = segDist(a, b, pos)
                    local hw   = r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t
                    if math.abs(unit(b - a):dot(travel)) <= mdl.markRule.along then
                        if d < hw + half * 0.5 then return true end
                    elseif d < hw and mdl.overlaps(ctx.net.roads[ri], a + (b - a) * t, hw) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function mdl.nearCrossing(ctx, pos, reach)
    for _, c in ipairs(ctx.crossings) do
        if segDist(c.a, c.b, pos) < reach then return true end
    end
    return false
end

function mdl.mergeArm(same, arm)
    same.parts[#same.parts + 1] = arm.parts[1]
    if arm.rw > same.rw then
        same.with[#same.with + 1] = same.ri
        for _, k in ipairs({"ri", "sg", "s", "len", "d", "far", "p", "rw"}) do same[k] = arm[k] end
    else
        same.with[#same.with + 1] = arm.ri
    end
    local R          = rightOf(same.d)
    same.lo, same.hi = math.huge, -math.huge
    for _, q in ipairs(same.parts) do
        local off = flat(q.p - same.p):dot(R)
        same.lo   = math.min(same.lo, off - q.hw)
        same.hi   = math.max(same.hi, off + q.hw)
    end
    same.hw  = (same.hi - same.lo) / 2.0
    same.mid = (same.hi + same.lo) / 2.0
end

function mdl.onOwn(ctx, q, arm)
    ctx.streets = ctx.streets or mdl.streets(ctx.net)
    local own   = {[ctx.streets[arm.ri].id] = true}
    for _, ri in ipairs(arm.with) do own[ctx.streets[ri].id] = true end
    for _, e in ipairs(ctx.net.grid[cellKey(q.x, q.y, roadCell)] or {}) do
        local r = ctx.net.roads[e.ri]
        if own[ctx.streets[e.ri].id] then
            local d, t = segDist(r.pts[e.k], r.pts[e.k + 1], q)
            if d < r.hw[e.k] + (r.hw[e.k + 1] - r.hw[e.k]) * t then return true end
        end
    end
    return false
end

function mdl.overlaps(r, c, hw)
    for k = 1, #r.pts - 1 do
        local d, t = segDist(r.pts[k], r.pts[k + 1], c)
        if d < r.hw[k] + (r.hw[k + 1] - r.hw[k]) * t + hw - mdl.markRule.twin then return true end
    end
    return false
end

function mdl.clearOf(ctx, pos, travel, half, ri, spots)
    local M_ = mdl.markRule
    for _ = 1, M_.push do
        local hit = mdl.onOther(ctx, pos, half, ri, travel)
        for _, d in ipairs(spots or {}) do
            hit = hit or mdl.onOther(ctx, pos + d, half, ri, travel)
        end
        for _, c in ipairs(ctx.crossings) do
            if segDist(c.a, c.b, pos) < c.w / 2.0 + half + M_.room then hit = true end
        end
        if not hit and not mdl.inMouth(ctx, pos, half) then return pos end
        pos = pos - travel
    end
    return nil
end

function mdl.laneAt(ctx, pos, reach)
    local hit = roadNear(ctx.net, pos, reach)
    if not hit then return nil end
    local side = flat(pos - hit.q)
    local n    = (side:length() > 1e-6) and unit(side) or rightOf(hit.t)
    return hit.q + n * (hit.hw * 0.5), hit, n
end

function mdl.marks(p, ctx)
    local M_      = mdl.markRule
    local stops   = {}
    ctx.markStops = {}
    for i = 1, #p.items do
        local e = p.items[i]
        if not e.gone and e.sign and e.role == "stop" and e.arm then
            local r         = ctx.net.roads[e.arm.ri]
            local half      = M_.sizes[M_.frames.stop] / 2.0
            local q, travel = armSpot(ctx.net, e.arm, e.dist + M_.back + half, false, 0, 0.0)
            local q0, lanes = mdl.laneOf(ctx, q, travel)
            q               = q0 and not mdl.nearCrossing(ctx, q0, M_.zebra) and mdl.clearOf(ctx, q0, travel, half, e.arm.ri)
            if q and not mdl.around(stops, 8, q, M_.apart, function(x) return flat(x - q):length() < M_.apart end) then
                mdl.put(stops, 8, q)
                for _, l in ipairs(lanes) do
                    local at = l + (q - q0)
                    if mdl.onLane(ctx, at, travel) then
                        mdl.mark(p, r, M_.frames.stop, at, travel)
                        mdl.put(ctx.markStops, 8, at)
                    end
                end
            end
        elseif not e.gone and e.role == "bus" then
            local q, hit, n = mdl.laneAt(ctx, e.pos, 15.0)
            if q and inScope(ctx, q, 5.0) then mdl.mark(p, ctx.net.roads[hit.ri], M_.frames.bus, q, (hit.t:cross(n).z > 0) and -hit.t or hit.t) end
        end
    end
    for _, node in ipairs(ctx.net.nodes) do
        if #node.arms >= 3 and not node.ring then
            for _, arm in ipairs(node.arms) do
                local r = ctx.net.roads[arm.ri]
                if (mdl.armLanes(r, arm) > 1 or (p.o.oneLane ~= false and (r.ow or arm.hw >= M_.mid))) and canIn(r, arm) then
                    local travel = -arm.d
                    local go     = {}
                    local mouth  = 0.0
                    for _, o in ipairs(node.arms) do
                        if o ~= arm then
                            mouth = math.max(mouth, o.hw)
                            if canOut(ctx.net.roads[o.ri], o) then
                                if o.d:dot(travel) > M_.straight then
                                    go.straight = true
                                else
                                    go[(travel.x * o.d.y - travel.y * o.d.x > 0) and "left" or "right"] = true
                                end
                            end
                        end
                    end
                    local len = mdl.armLen(ctx.net, arm)
                    for k, at in ipairs({mouth + M_.line + M_.arrow, mouth + M_.line + M_.arrow + M_.second}) do
                        if (go.straight or go.left or go.right) and (k == 1 or len >= M_.long + at - M_.second) and len > at then
                            local q, t = mdl.armAt(ctx.net, arm, at)
                            mdl.arrows(p, ctx, r, arm, go, q, t, len - at)
                        end
                    end
                end
            end
        end
    end
end

function mdl.armNext(net, arm)
    local node = net.nodes[arm.far]
    if #node.arms ~= 2 then return nil end
    return (node.arms[1].far == arm.node) and node.arms[2] or node.arms[1]
end

function mdl.armLen(net, arm)
    local len, n = arm.len, 0
    while len < mdl.markRule.long + 20.0 and n < 20 do
        arm, n = mdl.armNext(net, arm), n + 1
        if not arm then break end
        len = len + arm.len
    end
    return len
end

function mdl.armAt(net, arm, dist)
    while dist > arm.len - 0.5 do
        local nxt = mdl.armNext(net, arm)
        if not nxt then break end
        dist, arm = dist - arm.len, nxt
    end
    return armSpot(net, arm, dist, false, 0, 0.0)
end

function mdl.arrowSet(go, i, n)
    local M_ = mdl.markRule
    if n > 1 then
        local g = {straight = go.straight}
        if i == 1 or not go.straight then g.right = go.right and i == 1 end
        if i == n or not go.straight then g.left = go.left and i == n end
        if not go.straight and not g.left and not g.right then g.left, g.right = go.left and i > n / 2, go.right and i <= n / 2 end
        go = g
    end
    if go.straight and go.left and go.right then return {{"straight", 0.0, 0.0}, {"right", -M_.pairBack, 0.0}, {"left", -M_.pairBack, -M_.pairLeft}} end
    if go.straight and go.right then return {{"straight", 0.0, 0.0}, {"right", -M_.pairBack, 0.0}} end
    if go.straight and go.left then return {{"straight", 0.0, 0.0}, {"left", -M_.pairBack, -M_.pairLeft}} end
    if go.straight then return {{"straight", 0.0, 0.0}} end
    if go.left and go.right then return {{"left", 0.0, -M_.pairSide}, {"right", 0.0, M_.pairSide}} end
    if go.left then return {{"left", 0.0, 0.0}} end
    if go.right then return {{"right", 0.0, 0.0}} end
    return {}
end

function mdl.arrows(p, ctx, r, arm, go, from, travel, room)
    local M_        = mdl.markRule
    local q0, lanes = mdl.laneOf(ctx, from, travel)
    if not q0 then return end
    local R     = rightOf(travel)
    local spots = {}
    for i, l in ipairs(lanes) do
        for _, a in ipairs(mdl.arrowSet(go, i, #lanes)) do spots[#spots + 1] = l - q0 + travel * a[2] + R * a[3] end
    end
    local q = inScope(ctx, q0, 5.0) and mdl.clearOf(ctx, q0, travel, M_.pair / 2.0, arm.ri, spots)
    if not q or flat(q - q0):length() + M_.pair / 2.0 + arm.hw > room then return end
    for i, l in ipairs(lanes) do
        local set  = mdl.arrowSet(go, i, #lanes)
        local at   = l + (q - q0)
        local size = (#set > 1) and M_.pair or (set[1] and M_.sizes[M_.frames[set[1][1]]])
        local gap  = size and (size + M_.sizes[M_.frames.stop]) / 2.0 + M_.room
        if size and mdl.onLane(ctx, at, travel) and mdl.onOwn(ctx, at, arm) and not mdl.around(ctx.markStops, 8, at, gap, function(x) return flat(x - at):length() < gap end) then
            for _, a in ipairs(set) do mdl.mark(p, r, M_.frames[a[1]], at + travel * a[2] + R * a[3], travel, size) end
        end
    end
end

function mdl.tplName(tag)
    return (tag:sub(1, 8) == "mage_mk_") and tag or ("mage_mk_" .. tag:gsub("|x|0$", ""):gsub("[^%w_]", "_"))
end

function mdl.markTpl(tag)
    local name = mdl.tplName(tag)
    local t    = scenetree.findObject(name)
    if t and t:getField("size", 0) == "1" then return t end
    local M_ = mdl.markRule
    if not t then
        t = createObject("DecalData")
        t:setField("material", 0, M_.mat)
        t:setField("texRows", 0, tostring(M_.rows))
        t:setField("texCols", 0, tostring(M_.cols))
        t:setField("renderPriority", 0, "1")
        t:registerObject(name)
    end
    t:setField("size", 0, "1")
    scenetree.decalPersistMan:setDirty(t, editor.getDecalDataFilePath())
    return t
end

function mdl.markObjs(keys)
    local out = {}
    for i = 0, editor.getDecalInstanceVecSize() - 1 do
        local inst = editor.getDecalInstance(i)
        local name = inst and inst.template and inst.template:getName() or ""
        if name:sub(1, 8) == "mage_mk_" then
            local p = inst.position
            if not (keys and keys.keep) or keys.keep(vec3(p.x, p.y, p.z)) then out[#out + 1] = {mark = inst} end
        end
    end
    return out
end

local function crossSigns(p, ctx)
    local entry = p.set.signs.zebra
    if not entry then return end
    for _, c in ipairs(ctx.crossings) do
        local u    = unit(c.b - c.a)
        local mid  = (c.a + c.b) / 2.0
        local road = roadNear(ctx.net, mid, 8.0, nil, math.huge)
        local r    = road and ctx.net.roads[road.ri]
        if r then c.a, c.b = vec3(c.a.x, c.a.y, road.q.z), vec3(c.b.x, c.b.y, road.q.z) end
        if r and (inScope(ctx, c.a, crossReach) or inScope(ctx, c.b, crossReach)) then
            for _, e in ipairs({{c.a, -u}, {c.b, u}}) do
                local out    = e[2]
                local travel = vec3(-out.y, out.x, 0)
                if r.ow then
                    local t = road.t * r.fwd
                    travel  = (t:dot(travel) >= 0) and travel or -travel
                end
                local pos     = e[1] + out * zebraOut - travel * (c.w / 2.0 + zebraBack)
                local at, tag = fit(ctx, pos, roadTag(r))
                at, tag       = mdl.signRoom(p, ctx, at, travel, tag)
                if at then p.sign("zebra", entry, at, travel, tag) end
            end
        end
    end
end

local function nearJunction(ctx, q, gap)
    for _, node in ipairs(ctx.net.nodes) do
        if #node.arms >= 3 and flat(node.pos - q):length() < gap + (node.arms[1].hw or 0) and math.abs(node.pos.z - q.z) < 6.0 then return true end
    end
    return false
end

local function curveSigns(p, ctx)
    local S, net = p.set.signs, ctx.net
    for ri, r in ipairs(net.roads) do
        if r.len > 20.0 and not r.ring then
            local curves = findCurves(r)
            for ci, cv in ipairs(curves) do
                local rad   = 1.0 / cv.kmax
                local midP  = roadAt(r, (cv.s0 + cv.s1) / 2.0)
                local clear = inScope(ctx, midP, r.most + curveRule.reach) and not nearJunction(ctx, midP, curveRule.clear) and not nearJunction(ctx, roadAt(r, cv.s0), curveRule.clear / 2.0)
                              and not nearJunction(ctx, roadAt(r, cv.s1), curveRule.clear / 2.0) and not nearAny(ctx.crossPts, midP, crossClear)
                if clear and rad <= curveRule.tight and rad >= curveRule.kink then
                    local arc = cv.s1 - cv.s0
                    local gap = math.max(chevRule.gap[1], math.min(chevRule.gap[2], rad * 0.45))
                    local n   = math.max(2, math.min(chevRule.max, math.floor(arc / gap) + 1))
                    if (n - 1) * gap > arc then gap = arc / (n - 1) end
                    local s = (cv.s0 + cv.s1) / 2.0 - (n - 1) * gap / 2.0
                    for k = 1, n do
                        local q, t, h = roadAt(r, s)
                        local outer   = rightOf(t) * cv.sg
                        local at, tag = fit(ctx, q + outer * (h + chevRule.off), roadTag(r))
                        at, tag       = mdl.signRoom(p, ctx, at, t, tag, true)
                        if at then
                            local post = "chev" .. ri .. "_" .. ci .. "_" .. k
                            for _, way in ipairs({1, -1}) do
                                if not r.ow or way == r.fwd then
                                    local kind = (cv.sg * way > 0) and "arrow_left" or "arrow_right"
                                    p.sign(kind, S[kind], at, t * way, tag, post)
                                end
                            end
                        end
                        s = s + gap
                    end
                end
                if rad <= bendRule.radius and rad >= curveRule.kink and inScope(ctx, midP, r.most + curveRule.reach) then
                    for _, way in ipairs({1, -1}) do
                        if not r.ow or way == r.fwd then
                            local prevC = curves[ci - way]
                            local edge  = (way > 0) and (prevC and prevC.s1 or 0.0) or (prevC and prevC.s0 or r.len)
                            local room  = (way > 0) and cv.s0 - edge or edge - cv.s1
                            local dist  = math.min(bendRule.before, room - bendRule.room)
                            if dist >= bendRule.min then
                                local start   = (way > 0) and cv.s0 - dist or cv.s1 + dist
                                local q, t, h = roadAt(r, start)
                                if not nearJunction(ctx, q, bendRule.clear) then
                                    local nextC   = curves[ci + way]
                                    local double  = nextC and ((way > 0) and nextC.s0 - cv.s1 or cv.s0 - nextC.s1) <= bendRule.double and nextC.sg ~= cv.sg
                                    local kind    = (double and "doublebend_" or "bend_") .. ((cv.sg * way > 0) and "left" or "right")
                                    local travel  = t * way
                                    local at, tag = fit(ctx, q + rightOf(travel) * (h + edgeOff), roadTag(r))
                                    at, tag       = mdl.signRoom(p, ctx, at, travel, tag)
                                    if at then p.sign(kind, S[kind], at, travel, tag) end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function towardRoad(ctx, w, q, t, h)
    local r = ctx.walkRoads[w.pid]
    if r and #r.pts >= 2 then
        local d, at = nearestOn(r.pts, q)
        if at and d <= h + r.most + besideFar then
            local p = r.pts[at.i] + (r.pts[at.i + 1] - r.pts[at.i]) * at.t
            local n = unit(p - q)
            if flat(p - q):length() > 1e-6 and math.abs(n:dot(t)) <= besideCos then return n end
        end
    end
    local p = roadBeside(ctx.net, q, h + besideFar + mainHalf, t)
    if p and flat(p - q):length() > 1e-6 then return unit(p - q) end
    return (toRoad(w, ctx.walkRoads, q, t))
end

local function homeNear(ctx, q)
    local near = ctx.homeGrid and (ctx.homeGrid[mdl.key(math.floor(q.x / 32), math.floor(q.y / 32))] or {}) or ctx.homes
    for _, h in ipairs(near) do
        if flat(q - h.mid):length() < h.reach + homeReach and polyDist(h.poly, q) <= homeReach then return true end
    end
    return false
end

local function standsFree(ctx, pos)
    return not roadUnder(ctx.net, pos, roadClear) and not inHome(ctx, pos)
end

local function pick(p, list)
    return list[math.floor(p.rng() * #list) + 1]
end

local function turnAround(p)
    local a = p.rng() * 2.0 * math.pi
    return vec3(math.cos(a), math.sin(a), 0)
end

local function busyAt(p, q)
    local d = densities[p.o.density] or 1.0
    local A = p.tune.areas
    if not A or A.share <= 0 then return d end
    local cx, cy = math.floor(q.x / areaCell), math.floor(q.y / areaCell)
    local h      = math.sin(cx * 12.9898 + cy * 78.233 + (p.o.seed or 1) * 37.719) * 43758.5453
    return d * ((h - math.floor(h) < A.share / 100.0) and (1.0 + A.boost / 100.0) or 1.0)
end

local function stepOf(p, tu, f)
    return math.max(0.5, between(p, tu.lo, tu.hi) / f)
end

local function busStops(p, ctx)
    local set = p.set
    if #set.shelter == 0 and #set.pole == 0 then return end
    local gap = p.o.busGap
    for _, w in ipairs(ctx.walks) do
        local r = ctx.walkRoads[w.pid]
        if r and r.main and w.len > gap / 2.0 then
            local s = (w.side == "r") and gap / 2.0 or gap
            while s < w.len - busClear do
                local q, t, h = walkAt(w, s)
                if not nearAny(ctx.junctions, q, busClear) and not nearAny(ctx.crossPts, q, busClear / 2.0) and not nearAny(ctx.doors, q, busClear / 3.0) then
                    local n     = towardRoad(ctx, w, q, t, h)
                    local wide  = 2.0 * h >= shelterW and #set.shelter > 0
                    local list  = wide and set.shelter or set.pole
                    local entry = list[math.floor(p.rng() * #list) + 1]
                    local pos   = wide and (q - n * math.max(0.0, h - 0.9)) or (q + n * math.max(0.0, h - curbIn))
                    if p.free(pos, itemGap * 2.0) and standsFree(ctx, pos) then
                        p.item("bus", entry, pos, n, w.key)
                        if #set.bins > 0 then
                            local bq = walkAt(w, s + 3.5)
                            local bp = bq - n * math.max(0.0, h - backIn)
                            if p.free(bp, itemGap) and standsFree(ctx, bp) then p.item("bin", pick(p, set.bins), bp, n, w.key) end
                        end
                    end
                end
                s = s + gap
            end
        end
    end
end

function mdl.streets(net)
    local adj = {}
    for _, node in ipairs(net.nodes) do
        local a, b = node.arms[1], node.arms[2]
        if #node.arms == 2 and a.ri ~= b.ri then
            adj[a.ri], adj[b.ri] = adj[a.ri] or {}, adj[b.ri] or {}
            adj[a.ri][#adj[a.ri] + 1] = {a = a, b = b}
            adj[b.ri][#adj[b.ri] + 1] = {a = b, b = a}
        end
    end
    local st = {}
    for ri in ipairs(net.roads) do
        if not st[ri] then
            st[ri]     = {id = ri, f = 1, off = 0.0}
            local q, k = {ri}, 1
            while q[k] do
                local x, sx = q[k], st[q[k]]
                k           = k + 1
                for _, l in ipairs(adj[x] or {}) do
                    local y = l.b.ri
                    if not st[y] then
                        local f  = -(l.a.sg * sx.f) * l.b.sg
                        local at = sx.off + ((sx.f == 1) and l.a.s or (net.roads[x].len - l.a.s))
                        st[y]     = {id = ri, f = f, off = at - ((f == 1) and l.b.s or (net.roads[y].len - l.b.s))}
                        q[#q + 1] = y
                    end
                end
            end
        end
    end
    return st
end

mdl.stretchLen = 200.0
mdl.tall       = 3.0
mdl.tallOf     = {lamp = 10.0, power = 12.0, tree = 9.0, bus = 3.5, sign = 3.5}

function mdl.atOf(net, sr, ri, s)
    return sr.off + ((sr.f == 1) and s or (net.roads[ri].len - s))
end

function mdl.joints(net, st)
    local out = {}
    for _, e in ipairs(net.edges) do
        local sr = st[e.ri]
        for _, x in ipairs({{e.a, e.s0}, {e.b, e.s1}}) do
            if #net.nodes[x[1]].arms >= 3 then
                out[sr.id] = out[sr.id] or {}
                out[sr.id][#out[sr.id] + 1] = mdl.atOf(net, sr, e.ri, x[2])
            end
        end
    end
    for _, l in pairs(out) do table.sort(l) end
    return out
end

function mdl.roadAlong(net, p, reach, t)
    pause()
    local best, hit = math.huge, nil
    for cx = math.floor((p.x - reach) / roadCell), math.floor((p.x + reach) / roadCell) do
        for cy = math.floor((p.y - reach) / roadCell), math.floor((p.y + reach) / roadCell) do
            for _, e in ipairs(net.grid[cx .. ":" .. cy] or {}) do
                local r    = net.roads[e.ri]
                local a, b = r.pts[e.k], r.pts[e.k + 1]
                if math.abs(unit(b - a):dot(t)) >= besideMin then
                    local d, f = segDist(a, b, p)
                    local q    = a + (b - a) * f
                    if d < best and d <= reach and math.abs(q.z - p.z) < 5.0 then
                        best = d
                        hit  = {ri = e.ri, d = d, q = q, s = r.cum[e.k] + (r.cum[e.k + 1] - r.cum[e.k]) * f, t = unit(b - a)}
                    end
                end
            end
        end
    end
    return hit or roadNear(net, p, reach)
end

function mdl.stretchAt(ctx, q, reach, t)
    ctx.streets = ctx.streets or mdl.streets(ctx.net)
    ctx.joints  = ctx.joints or mdl.joints(ctx.net, ctx.streets)
    local hit   = t and mdl.roadAlong(ctx.net, q, reach, t) or roadNear(ctx.net, q, reach)
    if not hit then return nil end
    local sr   = ctx.streets[hit.ri]
    local at   = mdl.atOf(ctx.net, sr, hit.ri, hit.s)
    local base = -1e9
    for _, j in ipairs(ctx.joints[sr.id] or {}) do
        if j <= at then base = j end
    end
    local k = sr.id .. ":" .. base .. ":" .. math.floor((at - math.max(base, 0.0)) / mdl.stretchLen)
    return k, hit, sr, at
end

function mdl.alongOn(p, ctx, tu, w, put, endGap)
    p.dec     = p.dec or {}
    p.dec[tu] = p.dec[tu] or {}
    local D = p.dec[tu]
    local s = between(p, 0.0, tu.lo) / busyAt(p, walkAt(w, 0.0))
    while s < w.len - (endGap or 1.0) do
        local q, t, h = walkAt(w, s)
        local f       = busyAt(p, q)
        local k       = mdl.stretchAt(ctx, q, h + lampRule.reach, t) or w.key
        if D[k] == nil then D[k] = p.rng() < math.min(1.0, tu.share * f / 100.0) end
        if D[k] then put(q, t, h, s) end
        s = s + stepOf(p, tu, f)
    end
end

function mdl.lampOf(p, tu, L, r, q)
    local wide, types = r.most >= lampRule.wide, {}
    for _, e in ipairs(L.types) do
        if e.wide == wide then types[#types + 1] = e end
    end
    if #types == 0 then types = L.types end
    local f   = busyAt(p, q)
    local gap = between(p, tu.lo, tu.hi) / f
    return {type = pick(p, types), gap = gap, phase = p.rng() * gap}
end

function mdl.lampSide(p, tu, r, q)
    local main = r.most >= mainHalf and r.drv >= mainDrive
    return {on = main or p.rng() < math.min(1.0, tu.share * busyAt(p, q) / 100.0), both = 2.0 * r.most >= lampRule.both and p.rng() < tu.both / 100.0, side = (p.rng() < 0.5) and "l" or "r"}
end

local function lampRuns(p, ctx)
    local L, tu = p.set.lamps, p.tune.lamps
    if #L.types == 0 then return end
    local dec, sides = {}, {}
    for _, w in ipairs(ctx.walks) do
        local last, s = {}, 0.0
        while s <= w.len do
            local q, t, h        = walkAt(w, s)
            local k, hit, sr, at = mdl.stretchAt(ctx, q, h + lampRule.reach, t)
            if hit then
                local r = ctx.net.roads[hit.ri]
                local d = dec[sr.id] or mdl.lampOf(p, tu, L, r, q)
                local o = sides[k] or mdl.lampSide(p, tu, r, q)
                dec[sr.id], sides[k] = d, o
                local tt   = hit.t * sr.f
                local side = (tt.x * (q.y - hit.q.y) - tt.y * (q.x - hit.q.x) > 0) and "l" or "r"
                if o.on and (o.both or side == o.side) then
                    local slot = math.floor((at - d.phase - ((side == "r") and d.gap / 2.0 or 0.0)) / d.gap)
                    local key  = sr.id .. side
                    if last[key] and last[key] ~= slot then
                        local e   = d.type
                        local n   = unit(flat(hit.q - q))
                        local pos = q + n * (h - math.min(h, e.edge))
                        if not nearAny(ctx.junctions, q, lampRule.junc) and not nearAny(ctx.crossPts, q, lampRule.cross) and not nearAny(ctx.doors, pos, lampRule.door)
                           and p.free(pos, lampRule.clear) and standsFree(ctx, pos) then
                            p.item("lamp", e, pos, n, w.key)
                        end
                    end
                    last[key] = slot
                end
            end
            s = s + lampRule.step
        end
    end
end

mdl.powerRule = {span = 48.0, near = 1.6, arm = 0.6, junc = 8.0, cross = 3.0, door = 1.5, clear = 2.0, other = 12.0,
                 thin = {sag = {0.03, 0.05}, r = {0.009, 0.012}, c = 0.18}, thick = {sag = {0.05, 0.08}, r = {0.02, 0.03}, c = 0.08}}

function mdl.at(e, l, z)
    local y = unit(e.dir)
    return vec3(e.pos.x, e.pos.y, z or e.pos.z) + rightOf(y) * l.x + y * l.y + vec3(0, 0, l.z)
end

function mdl.armsOf(p, pole)
    local out = {}
    for i, a in ipairs(pole.arms) do
        local kind = (a.kind == "any") and ((p.rng() < 0.5) and "thin" or "thick") or a.kind
        out[i]     = (i == 1 or p.rng() < mdl.powerRule.arm) and kind or false
    end
    return out
end

function mdl.facing(e, pts, to)
    local by = {}
    for _, l in ipairs(pts) do
        local k = math.floor(l.x * 10 + 0.5) .. ":" .. math.floor(l.z * 10 + 0.5)
        local w = mdl.at(e, l)
        local d = flat(w - e.pos):dot(to)
        if not by[k] or d > by[k].d then by[k] = {l = l, d = d} end
    end
    local out = {}
    for _, v in pairs(by) do out[#out + 1] = v.l end
    return out
end

function mdl.span(p, A, B, list)
    local R   = mdl.powerRule
    local dir = unit(B.e.pos - A.e.pos)
    local lat = rightOf(dir)
    for i, kind in ipairs(A.arms) do
        local b = B.pole.arms[i]
        if kind and b then
            local pa, pb = mdl.facing(A.e, A.pole.arms[i].pts, dir), mdl.facing(B.e, b.pts, -dir)
            table.sort(pa, function(x, y) return flat(mdl.at(A.e, x)):dot(lat) < flat(mdl.at(A.e, y)):dot(lat) end)
            table.sort(pb, function(x, y) return flat(mdl.at(B.e, x)):dot(lat) < flat(mdl.at(B.e, y)):dot(lat) end)
            local n, k = math.min(#pa, #pb), R[kind]
            for j = 1, n do
                local ja = (#pa == n) and j or (n == 1 and math.ceil(#pa / 2) or math.floor((j - 1) * (#pa - 1) / (n - 1) + 0.5) + 1)
                local jb = (#pb == n) and j or (n == 1 and math.ceil(#pb / 2) or math.floor((j - 1) * (#pb - 1) / (n - 1) + 0.5) + 1)
                list[#list + 1] = {a = A.e, la = pa[ja], b = B.e, lb = pb[jb], sag = between(p, k.sag[1], k.sag[2]), r = between(p, k.r[1], k.r[2]), c = k.c}
            end
        end
    end
end

function mdl.power(p, ctx)
    local P, tu, R = p.set.power, p.tune.power, mdl.powerRule
    if #P.poles == 0 or tu.share <= 0 then return end
    local dec, st, lines, mine = {}, {}, {}, {}
    for _, w in ipairs(ctx.walks) do
        local last, s = {}, 0.0
        while s <= w.len do
            local q, t, h        = walkAt(w, s)
            local k, hit, sr, at = mdl.stretchAt(ctx, q, h + lampRule.reach, t)
            if hit then
                local d = dec[sr.id]
                if not d then
                    local gap = between(p, tu.lo, tu.hi)
                    d         = {gap = gap, phase = p.rng() * gap, side = (p.rng() < 0.5) and "l" or "r"}
                    dec[sr.id] = d
                end
                local o = st[k]
                if not o then
                    local pole = pick(p, P.poles)
                    o          = {on = p.rng() < tu.share / 100.0, side = d.side, pole = pole, arms = mdl.armsOf(p, pole)}
                    if p.rng() < tu.cross / 100.0 then o.side = (d.side == "l") and "r" or "l" end
                    st[k] = o
                end
                local tt   = hit.t * sr.f
                local side = (tt.x * (q.y - hit.q.y) - tt.y * (q.x - hit.q.x) > 0) and "l" or "r"
                if o.on and side == o.side then
                    local slot = math.floor((at - d.phase) / d.gap)
                    local key  = sr.id .. side
                    if last[key] and last[key] ~= slot then
                        local e   = o.pole
                        local n   = unit(flat(hit.q - q))
                        local pos = q + n * (h - math.min(h, e.edge))
                        if not nearAny(ctx.junctions, q, R.junc) and not nearAny(ctx.crossPts, q, R.cross) and not nearAny(ctx.doors, pos, R.door)
                           and p.free(pos, R.clear) and standsFree(ctx, pos)
                           and not mdl.around(mine, 16, pos, R.other, function(x) return x.id ~= sr.id and flat(x.pos - pos):length() < R.other end) then
                            local it = p.item("power", e, pos, n, w.key)
                            mdl.put(mine, 16, pos, {pos = pos, id = sr.id})
                            lines[sr.id] = lines[sr.id] or {}
                            lines[sr.id][#lines[sr.id] + 1] = {e = it, at = at, pole = e, arms = o.arms, gap = d.gap}
                        end
                    end
                    last[key] = slot
                end
            end
            s = s + lampRule.step
        end
    end
    local ids = {}
    for id in pairs(lines) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local L = lines[id]
        table.sort(L, function(a, b) return a.at < b.at end)
        local list = {}
        for i = 1, #L - 1 do
            local A, B = L[i], L[i + 1]
            local d    = flat(B.e.pos - A.e.pos):length()
            if d > 1.0 and d <= R.span and B.at - A.at <= A.gap * R.near then
                local n0 = #list
                mdl.span(p, A, B, list)
                if #list > n0 then A.e.wired, B.e.wired = true, true end
            end
        end
        if #list > 0 then p.items[#p.items + 1] = {role = "wire", wires = list, shape = "", pos = list[1].a.pos, face = vec3(0, 1, 0), dir = vec3(0, 1, 0), walk = list[1].a.walk} end
    end
    for i = #p.items, 1, -1 do
        local e = p.items[i]
        if e.role == "power" and not e.wired then
            e.gone = true
            table.remove(p.items, i)
        end
    end
end

mdl.wireSteps = 12

function mdl.wireGeo(list, origin)
    local pos, nrm, col, idx = {}, {}, {}, {}
    local up                 = vec3(0, 0, 1)
    local n                  = mdl.wireSteps
    for _, w in ipairs(list) do
        local a, b = w.pa, w.pb
        local L    = flat(b - a):length()
        local base = #pos / 3
        for i = 0, n do
            local t  = i / n
            local c  = a + (b - a) * t - up * (4.0 * w.sag * L * t * (1.0 - t))
            local tg = (b - a) + up * (-4.0 * w.sag * L * (1.0 - 2.0 * t))
            tg       = tg / math.max(tg:length(), 1e-6)
            local s1 = tg:cross(up)
            s1       = s1 / math.max(s1:length(), 1e-6)
            local s2 = s1:cross(tg)
            for k = 0, 2 do
                local ang = math.pi * 0.5 + k * math.pi * 2.0 / 3.0
                local d   = s1 * math.cos(ang) + s2 * math.sin(ang)
                local v   = c + d * w.r - origin
                pos[#pos + 1], pos[#pos + 2], pos[#pos + 3] = v.x, v.y, v.z
                nrm[#nrm + 1], nrm[#nrm + 2], nrm[#nrm + 3] = d.x, d.y, d.z
                col[#col + 1], col[#col + 2], col[#col + 3], col[#col + 4] = w.c, w.c, w.c, 1
            end
        end
        for i = 0, n - 1 do
            for k = 0, 2 do
                local p0, p1 = base + i * 3 + k, base + i * 3 + (k + 1) % 3
                local q0, q1 = p0 + 3, p1 + 3
                for _, v in ipairs({p0, q0, p1, p1, q0, q1}) do idx[#idx + 1] = v end
            end
        end
    end
    return pos, nrm, col, idx
end

function mdl.num(v)
    return string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", "")
end

function mdl.wireDae(list, origin)
    local pos, nrm, col, idx = mdl.wireGeo(list, origin)
    local function arr(t)
        local o = {}
        for i, v in ipairs(t) do o[i] = mdl.num(v) end
        return table.concat(o, " ")
    end
    local function src(id, t, stride, names)
        local ps = {}
        for _, nm in ipairs(names) do ps[#ps + 1] = '<param name="' .. nm .. '" type="float"/>' end
        return table.concat({'        <source id="w-', id, '"><float_array id="w-', id, '-a" count="', #t, '">', arr(t), '</float_array>',
                             '<technique_common><accessor source="#w-', id, '-a" count="', #t / stride, '" stride="', stride, '">', table.concat(ps), '</accessor></technique_common></source>\n'})
    end
    local tri = {}
    for i, v in ipairs(idx) do tri[i] = v .. " " .. v .. " " .. v end
    local m = mdl.wireMat
    return table.concat({
        '<?xml version="1.0" encoding="utf-8"?>\n',
        '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">\n',
        '  <asset><contributor><authoring_tool>MaGE</authoring_tool></contributor><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>\n',
        '  <library_effects><effect id="', m, '-effect"><profile_COMMON><technique sid="common"><lambert><diffuse><color sid="diffuse">0.8 0.8 0.8 1</color></diffuse></lambert></technique></profile_COMMON></effect></library_effects>\n',
        '  <library_materials><material id="', m, '-material" name="', m, '"><instance_effect url="#', m, '-effect"/></material></library_materials>\n',
        '  <library_geometries>\n    <geometry id="w-mesh" name="wires">\n      <mesh>\n',
        src("pos", pos, 3, {"X", "Y", "Z"}), src("nrm", nrm, 3, {"X", "Y", "Z"}), src("col", col, 4, {"R", "G", "B", "A"}),
        '        <vertices id="w-verts"><input semantic="POSITION" source="#w-pos"/></vertices>\n',
        '        <triangles material="', m, '-material" count="', #idx / 3, '">',
        '<input semantic="VERTEX" source="#w-verts" offset="0"/><input semantic="NORMAL" source="#w-nrm" offset="1"/><input semantic="COLOR" source="#w-col" offset="2" set="0"/>',
        '<p>', table.concat(tri, " "), '</p></triangles>\n',
        '      </mesh>\n    </geometry>\n  </library_geometries>\n',
        '  <library_visual_scenes>\n    <visual_scene id="Scene" name="Scene">\n',
        '      <node id="base00" name="base00" type="NODE"><matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>\n',
        '        <node id="start01" name="start01" type="NODE"><matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>\n',
        '          <node id="mage_wires_L1" name="mage_wires_L1" type="NODE"><matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix>',
        '<instance_geometry url="#w-mesh" name="mage_wires_L1"><bind_material><technique_common><instance_material symbol="', m, '-material" target="#', m, '-material"/></technique_common></bind_material></instance_geometry></node>\n',
        '        </node>\n      </node>\n    </visual_scene>\n  </library_visual_scenes>\n',
        '  <scene><instance_visual_scene url="#Scene"/></scene>\n</COLLADA>\n'})
end

mdl.wireMat = "m_electric_wires"
mdl.wireDir = "art/shapes/mage/wires/"

function mdl.wirePts(e, zOf)
    local out = {}
    for _, w in ipairs(e.wires) do
        local za, zb = zOf(w.a), zOf(w.b)
        if za and zb then out[#out + 1] = {pa = mdl.at(w.a, w.la, za), pb = mdl.at(w.b, w.lb, zb), sag = w.sag, r = w.r, c = w.c} end
    end
    return out
end

function mdl.wireFile(e, placedZ)
    local list = mdl.wirePts(e, placedZ)
    local dir  = C.levelDir()
    if #list == 0 or not dir then return nil end
    local o   = list[1].pa
    local org = vec3(math.floor(o.x), math.floor(o.y), math.floor(o.z))
    local sig = {}
    for _, w in ipairs(list) do sig[#sig + 1] = string.format("%.3f %.3f %.3f %.3f %.3f %.3f %.4f %.4f %.2f", w.pa.x, w.pa.y, w.pa.z, w.pb.x, w.pb.y, w.pb.z, w.sag, w.r, w.c) end
    local file = dir .. mdl.wireDir .. string.format("w_%08x.dae", C.md5Prefix32(table.concat(sig, ";")))
    if not C.exists(file) then
        C.revive(file)
        local ok = writeFile(file, mdl.wireDae(list, org))
        if ok ~= true and not readFile(file) then return nil end
    end
    return file, org
end

local function bollardRows(p, ctx)
    local B, tu = p.set.bollards, p.tune.bollards
    if #B.list == 0 then return end
    local entry = pick(p, B.list)
    for _, w in ipairs(ctx.walks) do
        for _, at in ipairs({0.0, w.len}) do
            local q0 = walkAt(w, at)
            if nearAny(ctx.junctions, q0, bollRule.reach) and p.rng() < math.min(1.0, tu.share * busyAt(p, q0) / 100.0) then
                local n0  = math.floor(tu.lo + p.rng() * (tu.hi - tu.lo + 1))
                local way = (at == 0.0) and 1 or -1
                for k = 0, n0 - 1 do
                    local s = at + way * (bollRule.start + k * tu.gap)
                    if s > 0.0 and s < w.len then
                        local q, t, h = walkAt(w, s)
                        local n       = towardRoad(ctx, w, q, t, h)
                        local pos     = q + n * (h - math.min(h, curbIn))
                        if p.free(pos, tu.gap * 0.6) and standsFree(ctx, pos) then p.item("bollard", entry, pos, n, w.key) end
                    end
                end
            end
        end
    end
end

local function treeRuns(p, ctx)
    local T, tu = p.set.trees, p.tune.trees
    local list  = {}
    for _, e in ipairs(T.list) do list[#list + 1] = e end
    if p.o.allTrees then
        for _, e in ipairs(T.all) do list[#list + 1] = e end
    end
    if #list == 0 then return end
    for _, w in ipairs(ctx.walks) do
        mdl.alongOn(p, ctx, tu, w, function(q, t, h)
            if h >= treeRule.half then
                local n   = towardRoad(ctx, w, q, t, h)
                local pos = q + n * (h - math.min(h, treeRule.inset))
                if not nearAny(ctx.junctions, q, treeRule.junc) and not nearAny(ctx.crossPts, q, treeRule.cross) and not nearAny(ctx.doors, pos, treeRule.door)
                   and p.free(pos, treeRule.clear) and standsFree(ctx, pos) then
                    p.item("tree", pick(p, list), pos, turnAround(p), w.key)
                    if #T.pit > 0 and p.rng() < tu.pit / 100.0 then p.item("tree", pick(p, T.pit), pos, n, w.key) end
                end
            end
        end, treeRule.tail)
    end
end

local function utilityRuns(p, ctx)
    local U = p.set.utility
    for _, w in ipairs(ctx.walks) do
        if #U.boxes > 0 then
            mdl.alongOn(p, ctx, p.tune.boxes, w, function(q, t, h)
                local n    = towardRoad(ctx, w, q, t, h)
                local back = q - n * math.max(0.0, h - backIn)
                if homeNear(ctx, q - n * (h + 1.0)) and not nearAny(ctx.doors, back, doorClear) and not nearAny(ctx.crossPts, back, crossClear) and p.free(back, smallClear) then
                    for k, e in ipairs(pick(p, U.boxes)) do
                        local pos = back + t * ((k - 1) * boxStep)
                        if standsFree(ctx, pos) then p.item("utility", e, pos, n, w.key) end
                    end
                end
            end, 2.0)
        end
        if #U.hydrants > 0 then
            mdl.alongOn(p, ctx, p.tune.hydrants, w, function(q, t, h)
                local n   = towardRoad(ctx, w, q, t, h)
                local pos = q + n * (h - math.min(h, hydrantIn))
                if not nearAny(ctx.crossPts, pos, crossClear) and p.free(pos, smallClear) and standsFree(ctx, pos) then p.item("utility", pick(p, U.hydrants), pos, n, w.key) end
            end, 2.0)
        end
    end
end

local function binRuns(p, ctx)
    local list = p.set.bins
    if #list == 0 then return end
    for _, w in ipairs(ctx.walks) do
        mdl.alongOn(p, ctx, p.tune.bins, w, function(q, t, h)
            local n   = towardRoad(ctx, w, q, t, h)
            local pos = q + n * (h - math.min(h, binIn))
            if not nearAny(ctx.crossPts, pos, crossClear) and not nearAny(ctx.doors, pos, lampRule.door) and p.free(pos, itemGap) and standsFree(ctx, pos) then
                p.item("bin", pick(p, list), pos, n, w.key)
            end
        end)
    end
end

local function wasteRuns(p, ctx)
    local W_ = p.set.waste
    if #W_.list == 0 then return end
    for _, w in ipairs(ctx.walks) do
        mdl.alongOn(p, ctx, p.tune.waste, w, function(q, t, h)
            local n    = towardRoad(ctx, w, q, t, h)
            local back = q - n * math.max(0.0, h - wasteRule.inset)
            if homeNear(ctx, q - n * (h + 1.0)) and not nearAny(ctx.doors, back, wasteRule.door) and not nearAny(ctx.crossPts, back, crossClear) and p.free(back, wasteRule.clear) then
                local cnt = math.floor(W_.lo + p.rng() * (W_.hi - W_.lo + 1))
                local x   = 0.0
                for k = 1, cnt do
                    local pos = back + t * x
                    if not standsFree(ctx, pos) or nearAny(ctx.doors, pos, wasteRule.door) or not homeNear(ctx, pos - n * (wasteRule.inset + 1.0)) then break end
                    p.item("waste", pick(p, W_.list), pos, n, w.key)
                    x = x + wasteRule.step
                end
                if #W_.extras > 0 and p.rng() < wasteRule.extra then
                    local pos = back + t * x
                    if standsFree(ctx, pos) then p.item("waste", pick(p, W_.extras), pos, turnAround(p), w.key) end
                end
            end
        end, 3.0)
    end
end

local function itemRuns(p, ctx, list, tune)
    if #list == 0 then return end
    for _, w in ipairs(ctx.walks) do
        mdl.alongOn(p, ctx, tune, w, function(q, t, h)
            local n    = towardRoad(ctx, w, q, t, h)
            local back = q - n * math.max(0.0, h - backIn)
            if not nearAny(ctx.doors, back, doorClear) and not nearAny(ctx.crossPts, back, crossClear) and p.free(back, itemGap) and standsFree(ctx, back) then
                local e = pick(p, list)
                p.item("item", e, back, n, w.key)
                if e.with then
                    local a     = p.rng() * 2.0 * math.pi
                    local plant = p.item("plant", {shape = pick(p, e.with.list), front = "+y"}, back, vec3(math.cos(a), math.sin(a), 0), w.key)
                    plant.lift  = (e.lift or 0.0) + e.with.lift
                end
            end
        end)
    end
end

local function propRuns(p, ctx)
    itemRuns(p, ctx, p.set.props, p.tune.props)
end

local function customRuns(p, ctx)
    local gone = type(p.o.groupsOff) == "table" and p.o.groupsOff or {}
    for _, c in ipairs(p.set.custom or {}) do
        if not gone[c.key] then itemRuns(p, ctx, c.list, p.tune[c.key]) end
    end
end

local function cafes(p, ctx)
    local cf = p.set.cafe
    if #cf.tables == 0 or #cf.chairs == 0 then return end
    for _, w in ipairs(ctx.walks) do
        mdl.alongOn(p, ctx, p.tune.cafe, w, function(q, t, h)
            if h < cafeRule.half then return end
            local n = towardRoad(ctx, w, q, t, h)
            if not homeNear(ctx, q - n * (h + 1.0)) then return end
            local nT  = (p.rng() < 0.5) and 1 or 2
            local tbl = pick(p, cf.tables)
            local chr = pick(p, cf.chairs)
            for k = 1, nT do
                local mid = q - n * math.max(0.0, h - cafeRule.back) + t * ((k - 1) * cafeRule.step)
                if p.free(mid, cafeRule.clear) and standsFree(ctx, mid) and not nearAny(ctx.doors, mid, cafeRule.door - 0.3) then
                    p.item("cafe", tbl, mid, turnAround(p), w.key)
                    if #cf.umbrellas > 0 and p.rng() < cf.umbrellaShare then p.item("cafe", pick(p, cf.umbrellas), mid, n, w.key).high = true end
                    local nC = 2 + math.floor(p.rng() * 3)
                    local a0 = p.rng() * 2.0 * math.pi
                    for c = 1, nC do
                        local a   = a0 + (c - 1) * 2.0 * math.pi / nC
                        local off = vec3(math.cos(a), math.sin(a), 0)
                        local pos = mid + off * chairOff
                        if standsFree(ctx, pos) then p.item("cafe", chr, pos, -off, w.key) end
                    end
                end
            end
        end, 3.0)
    end
end

local function plan(ctx, o, set, rng)
    local p = newPlan(o, set, rng)
    for _, r in ipairs(ctx.roads) do
        pause()
        roadInfo(r)
    end
    for _, w in ipairs(ctx.walks) do
        pause()
        walkInfo(w)
    end
    for _, w in ipairs(ctx.snapWalks or {}) do
        pause()
        if not w.cum then walkInfo(w) end
    end
    ctx.net       = buildNet(ctx.roads)
    ctx.walkRoads = {}
    for _, r in ipairs(ctx.roads) do
        ctx.walkRoads[r.pid] = {pts = r.pts, oneWay = r.ow, most = r.most, main = r.most >= mainHalf and r.drv >= mainDrive}
    end
    for _, w in ipairs(ctx.walks) do
        local r = ctx.walkRoads[w.pid]
        if r and #r.pts >= 2 and w.len > 0.0 then
            local p     = walkAt(w, w.len / 2.0)
            local _, at = nearestOn(r.pts, p)
            local a, b  = r.pts[at.i], r.pts[at.i + 1]
            local side  = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            w.side      = (side > 0.0) and "l" or "r"
        end
    end
    ctx.crossPts, ctx.junctions = {}, {}
    for _, c in ipairs(ctx.crossings or {}) do
        ctx.crossPts[#ctx.crossPts + 1] = c.a
        ctx.crossPts[#ctx.crossPts + 1] = c.b
    end
    for _, node in ipairs(ctx.net.nodes) do
        if #node.arms >= 3 then ctx.junctions[#ctx.junctions + 1] = node.pos end
    end
    for _, h in ipairs(ctx.homes or {}) do
        local mid, reach = vec3(0, 0, 0), 0.0
        for _, q in ipairs(h.poly) do mid = mid + flat(q) / #h.poly end
        for _, q in ipairs(h.poly) do reach = math.max(reach, flat(q - mid):length()) end
        h.mid, h.reach = mid, reach
    end
    ctx.homeGrid = {}
    for _, h in ipairs(ctx.homes or {}) do
        local r = h.reach + homeReach + 1.0
        for cx = math.floor((h.mid.x - r) / 32), math.floor((h.mid.x + r) / 32) do
            for cy = math.floor((h.mid.y - r) / 32), math.floor((h.mid.y + r) / 32) do
                local k = mdl.key(cx, cy)
                ctx.homeGrid[k] = ctx.homeGrid[k] or {}
                ctx.homeGrid[k][#ctx.homeGrid[k] + 1] = h
            end
        end
    end
    ctx.homes, ctx.doors, ctx.crossings = ctx.homes or {}, ctx.doors or {}, ctx.crossings or {}
    local stages                        = {{o.signs and o.crossAdd, mdl.crossings}, {o.signs, junctionSigns}, {o.signs, mdl.ringSigns}, {o.signs, crossSigns}, {o.signs, curveSigns}, {o.bus, busStops}, {o.signs and o.marks, mdl.marks}, {o.lamps, lampRuns}, {o.power, mdl.power}, {o.bollards, bollardRows},
                                           {o.cafe, cafes}, {o.trees, treeRuns}, {o.utility, utilityRuns}, {o.waste, wasteRuns}, {o.bins, binRuns}, {o.props, propRuns}, {true, customRuns}}
    for k, st in ipairs(stages) do
        pause(k, #stages)
        if st[1] then st[2](p, ctx) end
    end
    if ctx.surface then mdl.onSurface(p, ctx) end
    mdl.structures(p)
    return p.items
end

function mdl.structures(p)
    local T = require("editor/mage/modules/Structs")
    T.refresh()
    local kept = {}
    for _, e in ipairs(p.items) do
        if e.mark or e.cross or e.wires or (e.role == "lamp" and T.onDeck(e.pos, true, "bridge")) or not T.covered(e.pos, mdl.tallOf[e.sign and "sign" or e.role] or mdl.tall, true) then kept[#kept + 1] = e end
    end
    p.items = kept
end

function mdl.surfaceOf(walks)
    local ids = {}
    for _, w in ipairs(walks) do ids[#ids + 1] = w.id end
    if #ids == 0 then return nil end
    local out = {}
    for _, r in ipairs(V.collectUnits(ids).paths) do
        if r.points and #r.points >= 2 and not r.ring and r.source ~= "meshroad" then
            local pts, ws = G.mr.curve(r.points, r.widths, r.closed)
            local s       = {pts = {}, hw = {}}
            for i, q in ipairs(pts) do s.pts[i], s.hw[i] = vec3(q.x, q.y, q.z), ws[i] / 2.0 end
            out[#out + 1] = s
        end
    end
    out.grid = gridOf(out)
    return out
end

function mdl.toSurface(sf, q)
    local best, at = math.huge, nil
    local x0, y0   = math.floor(q.x / gridCell), math.floor(q.y / gridCell)
    for cx = x0 - 1, x0 + 1 do
        for cy = y0 - 1, y0 + 1 do
            for _, e in ipairs(sf.grid[cx .. ":" .. cy] or {}) do
                local s, i = e.w, e.i
                local d, t = segDist(s.pts[i], s.pts[i + 1], q)
                local hw   = s.hw[i] + (s.hw[i + 1] - s.hw[i]) * t
                if d <= hw - surf.inner then return q, 0.0 end
                if hw > surf.inner and d - hw + surf.inner < best then
                    local c   = s.pts[i] + (s.pts[i + 1] - s.pts[i]) * t
                    local off = flat(q - c)
                    local l   = off:length()
                    local to  = c + ((l > 1e-6) and off / l or vec3(0, 0, 0)) * (hw - surf.inner)
                    best, at  = d - hw + surf.inner, vec3(to.x, to.y, q.z)
                end
            end
        end
    end
    return at, best
end

function mdl.onSurface(p, ctx)
    local kept = {}
    for _, e in ipairs(p.items) do
        local keep = true
        if not (e.mark or e.cross or e.wires) then
            local q, move = mdl.toSurface(ctx.surface, e.pos)
            if q and move <= surf.move and not roadUnder(ctx.net, q, roadClear) then
                e.pos = q
            elseif walkNear(ctx.snapWalks or ctx.walks, ctx.walkRoads, e.pos, snapReach) then
                keep = false
            end
        end
        if keep then kept[#kept + 1] = e end
    end
    p.items = kept
end

-- =============================================================================
-- WORLD
-- =============================================================================

local function truthy(v)
    return v == "1" or v == "true"
end

local function roadsNow()
    local out = {}
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        pause()
        local obj  = scenetree.findObject(nm)
        local drv  = obj and tonumber(C.objField(obj, "drivability")) or 0
        local line = drv > 0 and obj:getNodeCount() >= 2 and C.objField(obj, "material") ~= marker and K.centre(obj)
        if line then
            out[#out + 1] = {pid = C.objField(obj, "persistentId") or tostring(obj:getID()), pts = line.pts, hw = line.hw, drv = drv, ow = truthy(C.objField(obj, "oneWay")),
                             flip = truthy(C.objField(obj, "flipDirection")), speed = tonumber(C.objField(obj, "speedLimit")),
                             ll = tonumber(C.objField(obj, "lanesLeft")), lr = tonumber(C.objField(obj, "lanesRight"))}
        end
    end
    table.sort(out, function(a, b) return a.pid < b.pid end)
    return out
end

mdl.hand = {reach = 40.0, gap = 6.0, base = 100000}

local function walksOf(fromField, pids, roads)
    local out, live, hand = {}, {}, {}
    local drawn           = V.axisField("drawn")
    for _, obj in ipairs(C.roads("DecalRoad")) do
        pause()
        local key = C.objDyn(obj, fromField)
        local pid = C.keyRoad(key)
        if pid then live[key] = true end
        if (pid or roads) and C.objField(obj, "material") == marker and (not pid or not pids or pids[pid]) and obj:getNodeCount() >= 2 then
            local w      = {id = obj:getID(), key = key, pid = pid, pts = {}, hw = {}}
            local dp, dw = nil, nil
            if obj.dense then dp, dw = obj:dense() end
            if dp then
                for i, q in ipairs(dp) do w.pts[i], w.hw[i] = q, dw[i] / 2.0 end
            else
                for i = 0, obj:getNodeCount() - 1 do
                    local q = obj:getNodePosition(i)
                    w.pts[#w.pts + 1] = vec3(q.x, q.y, q.z)
                    w.hw[#w.hw + 1] = obj:getNodeWidth(i) / 2.0
                end
            end
            if pid then
                out[#out + 1] = w
            else
                local kind, most = C.objDyn(obj, drawn), 0.0
                for _, h in ipairs(w.hw) do most = math.max(most, h) end
                w.own = C.pidOf(obj)
                if w.own and kind ~= "island" and (kind == "walk" or 2.0 * most >= G.settings.island.maxMarkerWidth) then hand[#hand + 1] = w end
            end
        end
    end
    if #hand > 0 then
        for _, r in ipairs(roads) do
            if not r.cum then roadInfo(r) end
        end
        local net = {roads = roads, grid = roadGrid(roads)}
        for _, w in ipairs(hand) do
            local best = nil
            for k = 1, 3 do
                local i = math.max(1, math.min(#w.pts, math.floor(#w.pts * k / 4.0 + 0.5)))
                local h = roadNear(net, w.pts[i], mdl.hand.reach)
                if h and h.d <= h.hw + w.hw[i] + mdl.hand.gap and not (best and best.d <= h.d) then best = h end
            end
            if best then
                w.pid = roads[best.ri].pid
                w.key = w.pid .. "|l|" .. (mdl.hand.base + C.md5Prefix32(w.own) % mdl.hand.base)
                live[w.key]   = true
                out[#out + 1] = w
            end
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out, live
end

local function keysOf(walks, live)
    local keys = {lines = {}}
    for _, w in ipairs(walks) do
        keys[w.key] = true
        keys[w.pid .. "|x|0"]  = true
        keys.lines[w.key] = w
    end
    keys.live = live
    return keys
end

function mdl.astray(w, p)
    if not w then return false end
    local best = math.huge
    for i = 1, #w.pts - 1 do
        local d = C.segNear(w.pts[i], w.pts[i + 1], p) - math.max(w.hw[i], w.hw[i + 1])
        if d < best then best = d end
    end
    return best > snapReach
end

local function isCrossing(mat)
    mat = (mat or ""):lower()
    return mat == crossMat or ((mat:find("zebra", 1, true) or mat:find("crossing", 1, true)) and not mat:find("diagonal", 1, true))
end

local function crossingsNow()
    local out = {}
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        pause()
        local obj = scenetree.findObject(nm)
        local n   = obj and obj:getNodeCount() or 0
        if n >= 2 and isCrossing(C.objField(obj, "material")) then
            local a, b = obj:getNodePosition(0), obj:getNodePosition(n - 1)
            out[#out + 1] = {a = vec3(a.x, a.y, a.z), b = vec3(b.x, b.y, b.z), w = obj:getNodeWidth(0)}
        end
    end
    return out
end

local function groupOf()
    local g = scenetree.findObject(groupName)
    if g then return g end
    g = createObject("SimGroup")
    g:registerObject(groupName)
    g.canSave = true
    scenetree.MissionGroup:addObject(g)
    return g
end

local function placed(field, keys)
    local out   = {}
    local names = {}
    for _, nm in ipairs(scenetree.findClassObjects("TSStatic") or {}) do names[#names + 1] = nm end
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do names[#names + 1] = nm end
    for _, m in ipairs(mdl.markObjs(keys)) do out[#out + 1] = m end
    for _, nm in ipairs(names) do
        local obj = scenetree.findObject(nm)
        local tag = obj and C.objDyn(obj, field)
        if type(tag) == "string" and tag ~= "" then
            if not keys or keys[tag] or tag:sub(-4) == "|x|0" then
                local p = keys and keys.keep and obj:getPosition()
                local q = p and vec3(p.x, p.y, p.z)
                if not q or keys.keep(q) or mdl.astray(keys.lines[tag], q) then out[#out + 1] = obj end
            elseif keys.live and not keys.live[tag] and tag:find("|[lr]|%d+$") then
                out[#out + 1] = obj
            end
        end
    end
    return out
end

function mdl.keepNear(net, roads, chosen)
    return function(p)
        local h = roadNear(net, p, 40.0)
        return not h or chosen[roads[h.ri].pid] == true
    end
end

local function recordOf(obj, field)
    if obj.mark then
        local i    = obj.mark
        local p, t = i.position, i.tangent
        return {inst = i, file = mdl.markRule.mat, pos = {p.x, p.y, p.z}, face = {t.x, t.y, 0}, tag = i.template:getName(), mark = {frame = i.textureRectIdx, size = i.size}}
    end
    if obj:getClassName() == "DecalRoad" then
        local a, b = obj:getNodePosition(0), obj:getNodePosition(obj:getNodeCount() - 1)
        return {id = obj:getID(), file = obj:getField("material", 0), tag = C.objDyn(obj, field), cross = {a = {a.x, a.y, a.z}, b = {b.x, b.y, b.z}, w = obj:getNodeWidth(0)}}
    end
    local mtx = obj:getTransform()
    local p   = mtx:getColumn(3)
    local f   = mtx:getColumn(1)
    return {name = obj:getName(), file = obj:getField("shapeName", 0), pos = {p.x, p.y, p.z}, face = {f.x, f.y, f.z}, tag = C.objDyn(obj, field)}
end

local function spawnOne(r, field)
    if r.mark then
        local m = r.mark
        r.inst  = editor.addDecalInstanceWithTan(vec3(r.pos[1], r.pos[2], r.pos[3]), vec3(0, 0, 1), vec3(r.face[1], r.face[2], 0), mdl.markTpl(r.tag), m.size, m.frame, 3, 1)
        return
    end
    if r.cross then
        local x = r.cross
        if r.id then SimObject.setForcedId(r.id) end
        r.id      = editor.createRoad({{pos = vec3(x.a[1], x.a[2], x.a[3]), width = x.w}, {pos = vec3(x.b[1], x.b[2], x.b[3]), width = x.w}}, {})
        local obj = scenetree.findObjectById(r.id)
        obj:setField("material", 0, r.file)
        obj:setField("renderPriority", 0, "1")
        obj:setDynDataFieldbyName(field, 0, r.tag)
        C.wrote()
        return
    end
    C.collide()
    local q   = quatFromDir(vec3(r.face[1], r.face[2], 0), vec3(0, 0, 1))
    local mtx = QuatF(q.x, q.y, q.z, q.w):getMatrix()
    mtx:setPosition(vec3(r.pos[1], r.pos[2], r.pos[3]))
    local obj = createObject("TSStatic")
    obj:setField("shapeName", 0, r.file)
    obj:setTransform(mtx)
    obj:setField("collisionType", 0, "Collision Mesh")
    obj:setField("decalType", 0, "Collision Mesh")
    obj.canSave = true
    obj:registerObject(r.name)
    obj:setDynDataFieldbyName(field, 0, r.tag)
    groupOf():addObject(obj)
end

local function unspawnOne(r)
    if r.mark then
        mdl.unmarkAll({r})
        return
    end
    if r.cross then
        if r.id and scenetree.findObjectById(r.id) then editor.deleteRoad(r.id) end
        return
    end
    local obj = scenetree.findObject(r.name)
    if obj then
        obj:delete()
        C.collide()
    end
end

function mdl.unmarkAll(list)
    local want = {}
    for _, r in ipairs(list) do
        local name = mdl.tplName(r.tag)
        want[name] = want[name] or {}
        want[name][#want[name] + 1] = r
        r.inst = nil
    end
    if not next(want) then return end
    for i = editor.getDecalInstanceVecSize() - 1, 0, -1 do
        local inst = editor.getDecalInstance(i)
        local rs   = inst and inst.template and want[inst.template:getName()]
        local p    = rs and inst.position
        if p then
            for k, r in ipairs(rs) do
                if math.abs(p.x - r.pos[1]) < 0.01 and math.abs(p.y - r.pos[2]) < 0.01 and math.abs(p.z - r.pos[3]) < 1.0 then
                    editor.deleteDecalInstance(inst)
                    table.remove(rs, k)
                    break
                end
            end
        end
        pause()
    end
end

function mdl.unspawnAll(list, from)
    local marks = {}
    for k, r in ipairs(list) do
        if from then pause(from + k) end
        if r.mark then marks[#marks + 1] = r else unspawnOne(r) end
    end
    mdl.unmarkAll(marks)
end

local function levelMats()
    local dir = C.levelDir()
    local raw = C.readJson(fixFile)
    if not dir or not raw then return end
    local list = {}
    for name, def in pairs(raw) do
        if type(def) == "table" then list[#list + 1] = {name = name, def = def} end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    local file  = dir .. fixDir .. fixName
    local cur   = C.readJson(file)
    local stale = false
    for name in pairs(type(cur) == "table" and cur or {}) do
        if raw[name] == nil then cur[name], stale = nil, true end
    end
    if stale then C.writeJson(file, cur) end
    C.storeMaterials(file, list)
end

local function groundAt(g)
    local z0 = g.z or 0.0
    local t  = core_terrain.getTerrainHeight(vec3(g.x, g.y, 0))
    if t and t > z0 and t - z0 <= groundRule.rise then z0 = t end
    local d = castRayStatic(vec3(g.x, g.y, z0 + groundRule.up), vec3(0, 0, -1), groundRule.up + groundRule.tol)
    if d <= groundRule.up + groundRule.tol then return z0 + groundRule.up - d end
    return (t and t > -1e6 and t < z0) and t or z0
end

mdl.boxes = {}
mdl.boxed = {bus = true, utility = true, cafe = true, bollard = true, bin = true, waste = true, item = true}

function mdl.boxOf(obj, shape)
    local b = mdl.boxes[shape]
    if b then return b end
    local bx = obj:getObjBox()
    b        = {bx.minExtents.x, bx.minExtents.y, bx.maxExtents.x, bx.maxExtents.y}
    mdl.boxes[shape] = b
    return b
end

function mdl.inside(strip, pos, face, b)
    local pts, best, q, n, hw = strip.pts, math.huge, nil, nil, nil
    for i = 1, #pts - 1 do
        local a, c = pts[i], pts[i + 1]
        local d, t = segDist(a, c, pos)
        if d < best then
            local tg = unit(flat(c - a))
            best, q  = d, a + (c - a) * t
            n, hw    = vec3(-tg.y, tg.x, 0), strip.hw[i] + (strip.hw[i + 1] - strip.hw[i]) * t
        end
    end
    if not q then return nil end
    local lim    = hw - 0.1
    local fwd    = unit(flat(face))
    local right  = vec3(fwd.y, -fwd.x, 0)
    local lo, hi = math.huge, -math.huge
    for _, x in ipairs({b[1], b[3]}) do
        for _, y in ipairs({b[2], b[4]}) do
            local o = flat(pos + right * x + fwd * y - q):dot(n)
            lo, hi  = math.min(lo, o), math.max(hi, o)
        end
    end
    if hi - lo > 2.0 * lim then return false end
    if hi > lim then return n * (lim - hi) end
    if lo < -lim then return n * (-lim - lo) end
    return vec3(0, 0, 0)
end

function mdl.midOf(obj)
    if obj:getClassName() ~= "DecalRoad" then return obj:getPosition() end
    local a, b = obj:getNodePosition(0), obj:getNodePosition(obj:getNodeCount() - 1)
    return vec3((a.x + b.x) / 2.0, (a.y + b.y) / 2.0, (a.z + b.z) / 2.0)
end

function mdl.sameSpot(gone, items, field)
    local g, any = {}, false
    for _, e in ipairs(items) do
        if e.mark or e.cross then
            mdl.put(g, 8, e.cross and (e.cross.a + e.cross.b) * 0.5 or e.pos, e)
            any = true
        end
    end
    if not any then return gone end
    local function near(q, want)
        return mdl.around(g, 8, q, surf.same, function(e) return (e[want] ~= nil) and flat((e.cross and (e.cross.a + e.cross.b) * 0.5 or e.pos) - q):length() < surf.same end)
    end
    local seen = {}
    for _, o in ipairs(gone) do
        local q = o.mark and o.mark.position or mdl.midOf(o)
        seen[string.format("%.2f:%.2f:%s", q.x, q.y, o.mark and "m" or "o")] = true
    end
    for _, m in ipairs(mdl.markObjs(nil)) do
        local q = m.mark.position
        local k = string.format("%.2f:%.2f:m", q.x, q.y)
        if not seen[k] and near(vec3(q.x, q.y, q.z), "mark") then
            seen[k] = true
            gone[#gone + 1] = m
        end
    end
    for _, nm in ipairs(scenetree.findClassObjects("DecalRoad") or {}) do
        local obj = scenetree.findObject(nm)
        local tag = obj and C.objDyn(obj, field)
        if type(tag) == "string" and tag:sub(-4) == "|x|0" then
            local q = mdl.midOf(obj)
            local k = string.format("%.2f:%.2f:o", q.x, q.y)
            if not seen[k] and near(vec3(q.x, q.y, q.z), "cross") then
                seen[k] = true
                gone[#gone + 1] = obj
            end
        end
    end
    return gone
end

local function apply(items, field, keys)
    if #items > 0 then levelMats() end
    local old, new = {}, {}
    local gone     = mdl.sameSpot(placed(field, keys), items, field)
    local all      = #gone * 2 + #items
    for k, obj in ipairs(gone) do
        pause(k, all)
        old[#old + 1] = recordOf(obj, field)
    end
    mdl.unspawnAll(old, #gone)
    local later = {}
    for k, e in ipairs(items) do
        pause(#gone * 2 + k, all)
        if e.wires then
            later[#later + 1] = e
        else
            mdl.spawnItem(e, field, new)
        end
    end
    for k, e in ipairs(later) do
        pause(#gone * 2 + #items - #later + k, all)
        local file, org = mdl.wireFile(e, function(x) return x.placed end)
        if file then
            seq     = seq + 1
            local r = {name = string.format("mage_street_wire_%d_%d", os.time(), seq), file = file, pos = {org.x, org.y, org.z}, face = {0, 1, 0}, tag = e.walk}
            spawnOne(r, field)
            new[#new + 1] = r
        end
    end
    local data = {old = old, new = new, field = field}
    local function forward(d)
        mdl.unspawnAll(d.old)
        for _, r in ipairs(d.new) do spawnOne(r, d.field) end
    end
    local function back(d)
        mdl.unspawnAll(d.new)
        for _, r in ipairs(d.old) do spawnOne(r, d.field) end
    end
    editor.history:commitAction("MageStreet", data, back, forward, true)
    return #new, #old
end

function mdl.spawnItem(e, field, new)
    local z   = groundAt(e.pos) + (e.lift or 0.0)
    local pos = vec3(e.pos.x, e.pos.y, z)
    seq       = seq + 1
    local r   = {name = string.format("mage_street_%s_%d_%d", e.role, os.time(), seq), file = e.shape, pos = {pos.x, pos.y, pos.z}, face = {e.dir.x, e.dir.y, 0}, tag = e.walk}
    if e.cross then r.cross = {a = {e.cross.a.x, e.cross.a.y, e.cross.a.z}, b = {e.cross.b.x, e.cross.b.y, e.cross.b.z}, w = e.cross.w} end
    if e.mark then r.mark = {frame = e.mark.frame, size = e.mark.size} end
    spawnOne(r, field)
    local keep, d = true, nil
    if e.strip and mdl.boxed[e.role] and not e.high then
        d    = mdl.inside(e.strip, pos, vec3(e.dir.x, e.dir.y, 0), mdl.boxOf(scenetree.findObject(r.name), r.file))
        keep = d and true or false
    end
    if not keep then
        unspawnOne(r)
        r = nil
    elseif d and d:length() > 1e-3 then
        unspawnOne(r)
        r.pos = {pos.x + d.x, pos.y + d.y, pos.z}
        spawnOne(r, field)
    end
    if r then
        new[#new + 1] = r
        e.placed      = r.pos[3] - (e.lift or 0.0)
    end
end

local function homesNow(B, winField)
    local out, doors = {}, {}
    for _, e in ipairs(B.index().list) do
        pause()
        if not e.data.below then
            local f = B.footprint(e.id)
            if f and f.poly and #f.poly >= 3 then out[#out + 1] = {poly = f.poly} end
            local cfg = W.parse(B.dynOf(e.id, winField))
            for _, q in ipairs(cfg and B.doorSpotsOf(B.rawNodes(e.id), cfg, e.data.ring) or {}) do doors[#doors + 1] = vec3(q.x, q.y, 0) end
        end
    end
    return out, doors
end

local rngOf = F.rng

local function planFor(f, pids, o, level, extra)
    local set = setOf(o, level)
    if not set then return nil, "no sign sets" end
    local roads                  = roadsNow()
    local walks, all, keep, live = mdl.scopeOf(f.from, pids, roads)
    local scope                  = {}
    for _, w in ipairs(walks) do scope[w.pid] = true end
    local ctx   = {roads = roads, walks = walks, crossings = crossingsNow(), scope = scope, homes = extra.homes or {}, doors = extra.doors or {}, snapWalks = all, surface = mdl.surfaceOf(all)}
    local items = plan(ctx, o, set, rngOf(o.seed))
    local keys  = keysOf(walks, live)
    local strip = {}
    for _, w in ipairs(all) do strip[w.key] = w end
    for _, e in ipairs(items) do e.strip = e.walk and strip[e.walk] or nil end
    if keep then
        keys.keep  = keep
        local kept = {}
        for _, e in ipairs(items) do
            if keep(e.pos) then kept[#kept + 1] = e end
        end
        items = kept
    end
    return items, keys, #walks
end

function mdl.scopeOf(from, pids, roads)
    local all, live = walksOf(from, nil, roads)
    if not pids then return all, all, nil, live end
    local chosen, mine = {}, {}
    for pid, v in pairs(pids) do chosen[pid] = (v == true) or nil end
    for _, r in ipairs(roads) do
        if not r.cum then roadInfo(r) end
        if chosen[r.pid] then mine[#mine + 1] = r end
    end
    local net, out = {roads = mine, grid = roadGrid(mine)}, {}
    for _, w in ipairs(all) do
        local near = pids[w.pid] ~= nil
        for i = 1, #w.pts - 1 do
            if near then break end
            local a, b = w.pts[i], w.pts[i + 1]
            local n    = math.max(1, math.ceil(flat(b - a):length() / 10.0))
            for k = 0, n do
                if near then break end
                near = roadNear(net, a + (b - a) * (k / n), 25.0) ~= nil
            end
        end
        if near then out[#out + 1] = w end
    end
    return out, all, mdl.keepNear({roads = roads, grid = roadGrid(roads)}, roads, chosen), live
end

function mdl.keysFor(from, pids)
    local walks, _, keep, live = mdl.scopeOf(from, pids, roadsNow())
    local keys                 = keysOf(walks, live)
    keys.keep                  = keep
    return keys
end

-- =============================================================================
-- PUBLIC API
-- =============================================================================

M.defaults  = defaults
M.limits    = limits
M.sets      = loadSets
M.opts      = cur
M.cleanOpts = cleanOpts
M.packOpts  = packOpts
M.use       = use
M.general   = readUser
M.setOpt    = setOpt
M.save      = save
M.styleOf   = styleOf
M.mapStyle  = mapStyle
M.picked    = picked
M.setStyle  = setStyle
M.setOff    = setOff
M.setTurn   = setTurn
M.modelsOf  = modelsOf
M.setOf     = setOf
M.plan      = plan
M.planFor   = planFor
M.start     = start
M.step      = step
M.progress  = progress
M.abort      = function() job = nil end
M.budget     = 0.25
M.apply      = apply
M.placed     = placed
M.walksOf    = walksOf
M.keysOf     = keysOf
M.keysFor    = mdl.keysFor
M.homesNow   = homesNow
M.tuneKeys   = tuneKeys
M.wirePts    = mdl.wirePts
M.wireDae    = mdl.wireDae
M.structures = mdl.structures
M.wireDir    = mdl.wireDir
M.tuneOf     = tuneOf
M.setTune    = setTune
M.resetTune  = resetTune
M.rngOf      = rngOf
M.surfaceOf  = mdl.surfaceOf
M.net        = {build = buildNet, curves = findCurves, info = roadInfo, at = roadAt, now = roadsNow}
M.reset      = function()
    sets, user        = nil, nil
    bound.t, bound.fn = nil, nil
    mdl.boxes         = {}
end

return M
