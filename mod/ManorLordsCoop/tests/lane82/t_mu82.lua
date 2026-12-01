-- Desk test (lane 82, task 82k; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_k.txt): THE MEN'S CARRIED
-- VALUES, ONE WRITER (MU). The host sends every man of a squad with men by mark (a named man) or by place (#i, a man
-- with no name): his stamina, morale and experience as the game holds them (%.9g) and a militia man's Equipment; the
-- whole squad when anything changed (at most every 0.05 s) and unchanged every 2 s. A friend writes every value that
-- differs on the same man at once and every tick while the line is under 2.5 s old. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_mu82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given) and coop_x_stats.lua next to it; squads, men and the clock are the
-- test's own (the harness is t_rod82.lua's). The cases marked * fail with rel-0.2.9's coop.lua (c5a01bd3): it has no MU.
--   1* host: a militia unit up, three named men: one MU line, each man's three floats exactly and his gear's members
--   2* host: unchanged: no line within 2 s; again at 2 s
--   3* host: one man's stamina moved: the whole squad again (not within 0.05 s of the last line)
--   4* host: a retinue: no gear field; a company with no names: marks #1, #2 in the squad's own order
--   5* host: a squad with no man in it: no line
--   6* friend: the host's line written on the same men by mark (stamina, morale, experience, gear) exactly; a man here
--      the line does not name, with as many men here as the host's: he shows the host's man this copy has not got
--   7* friend: its own step after the write: put back in the next tick (muTick); unchanged values are not written
--   8* friend: a gear member that differs: written, the looks set again once; equal gear: not
--   9* friend: the hold ends 2.5 s after the last line (nothing written after it); muHeld says so
--  10* friend: the switch Coop.m82mu = false: nothing written
--  12* friend: men joined in another order: the host's first k men's values on the k men here (a man of them by his
--      mark, the others in their order on the host's men this copy has not got); a man more than the host's keeps his own
--  11* the stats module's uv row: the men's values summed in sorted order (two copies with the men in another order
--      give one string); "-" gear for a unit not called up; experience "-" for a company
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or rawget(_G, "ARG1")
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
local coopFile = (arg and arg[2]) or rawget(_G, "ARG2") or (scripts .. "coop.lua")
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout); local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
  math.type = math.type or function(x) if type(x) ~= "number" then return nil end; if x == math.floor(x) then return "integer" end; return "float" end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
_G.FindFirstOf = function() return nil end
-- SMUnit's Equipment members, as the game lists them (offsets in another order than the names, to see the sort)
local EQN = { { "helmetType", 16 }, { "bodyType", 0 }, { "wpnType", 8 }, { "headType", 4 }, { "shieldType", 12 }, { "coifType", 14 }, { "bonusType", 20 } }
-- (task 82l) the squad record's avgStats: 13 floats 4 bytes apart (listed out of order, to see the sort)
local AVN = { "att", "def", "block", "rangedAtt", "range", "shootingRange", "charge", "chargeStop", "Speed", "armorPierce", "stamina", "morale", "potential" }
_G.StaticFindObject = function(path)
  local function prop(n, o, st) return { GetFName = function() return { ToString = function() return n end } end, GetOffset_Internal = function() return o end, GetStruct = function() return st end,
    GetClass = function() return { GetFName = function() return { ToString = function() return "FloatProperty" end } end } end } end
  if path == "/Script/ManorLords.Squad" then
    local av = { ForEachProperty = function(self, fn) for i = #AVN, 1, -1 do fn(prop(AVN[i], (i - 1) * 4)) end end }
    return { ForEachProperty = function(self, fn) fn(prop("ID", 0x64)); fn(prop("avgStats", 0x200, av)) end }
  end
  if path ~= "/Script/ManorLords.SMUnit" then return nil end
  local eq = { ForEachProperty = function(self, fn) for _, x in ipairs(EQN) do fn(prop(x[1], x[2])) end end }
  return { ForEachProperty = function(self, fn) fn(prop("morale", 0x924)); fn(prop("Equipment", 0x938, eq)) end }
end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

print("coop.lua: " .. coopFile)
dofile(coopFile)
local C = _G.Coop
local F = C.m82fn or {}
check(type(F.muSend) == "function" and type(F.muGot) == "function" and type(F.muTick) == "function", "coop.lua has MU (muSend, muGot, muTick)")

local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local lordP = obj({ GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {} })
local squads = {}
local vamp = 0
-- a man: a float32 of the game is what Lua reads back (the test rounds a write to a float as the game would)
local function f32(x)
  if string.pack then return (string.unpack("<f", string.pack("<f", x))) end
  if x == 0 then return 0 end
  local m, e = math.frexp(x); m = math.floor(m * 16777216 + 0.5) / 16777216; return math.ldexp(m, e)   -- (Lua 5.1: a 24-bit mantissa)
end
local ORDER = { "bodyType", "headType", "wpnType", "shieldType", "coifType", "helmetType", "bonusType" }   -- by their places
local function man(id, name, st, mo, x, gear)
  local u = obj({ UniqueID = id, workerFamilyID = math.floor(id / 10), DisplayName = { ToString = function() return name or "" end } })
  local vals = { stamina = f32(st or 1.0), morale = f32(mo or 1.0), combatExperience = f32(x or 0) }
  local eq = {}; for i, n in ipairs(ORDER) do eq[n] = (gear and gear[i]) or 0 end
  u.GetAddress = function() return 1000 + id end
  u.SetVAMPVariationsToEquipment = function() vamp = vamp + 1 end
  u.Equipment = eq
  return setmetatable(u, { __index = function(t, k) return vals[k] end, __newindex = function(t, k, v) if vals[k] ~= nil then vals[k] = f32(v) else rawset(t, k, v) end end })
end
local function squad(h, typ, rs, men)
  local s = { ownerPawn = lordP, squadType = typ, rallyingStatus = rs or 2, ralliedOnDay = 300, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = men or {}, engagedSquads = {} }
  squads[h] = s; return s
end
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) return #squads[k.Value].unitArr end
local function world(role)
  C.start(role, role == "host" and "host" or "friend1", {})
  local S = C.s
  S.p1 = lordP; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  squads, vamp = {}, 0
  S.stats = S.stats or {}
  C.m82mu = nil
  return S
end
local function sentLines()
  local f = io.open(dir .. "host.txt", "rb"); if not f then return {} end
  local t = {}; for l in f:read("a"):gmatch("[^\r\n]+") do if l:find(" MU ", 1, true) then t[#t + 1] = l end end; f:close(); return t
end
local notes = 0
C.stats = C.stats or {}
local uvNote0 = C.stats.uvNote
C.stats.uvNote = function() notes = notes + 1 end

-- 1* host: a militia unit up, three named men
local S = world("host")
local a, b, c = man(311, "Herman", 0.875, 1.0, 0.25, { 304, 281, 133, 271, 0, 285, 0 }), man(312, "Cuntz", 0.9, 1.0, 0, { 52, 281, 133, 271, 0, 285, 0 }), man(323, "Peter", 1.0, 1.0, 0)
squad(31, 1, 2, { a, b, c })
local K = {}
local st = { n = 3, mil = true, ret = false, merc = false, rs = 2 }
F.muSend(S, 31, st, K, T)
local L = sentLines()
check(#L == 1, "1 one MU line (" .. #L .. ")")
local line = L[1] or ""
check(line:find(" MU 31 3 ", 1, true) ~= nil, "1 the squad, its men: " .. line:sub(1, 60))
check(line:find("31.Herman=0.875,1,0.25,", 1, true) ~= nil and line:find("31.Cuntz=0.899999976,1,0,", 1, true) ~= nil, "1 each man's floats as the game holds them (%.9g: 0.9 as a float is 0.899999976)")
-- the gear in the members' order by offset: bodyType, headType, wpnType, shieldType, coifType, helmetType, bonusType
check(line:find("31.Herman=0.875,1,0.25,304.281.133.271.0.285.0", 1, true) ~= nil, "1 the gear by the members' places (body, head, weapon, shield, coif, helmet, bonus)")
check(notes == 1, "1 the stats module's note at the send (" .. notes .. ")")

-- 2* unchanged
T = T + 1.0; F.muSend(S, 31, st, K, T)
check(#sentLines() == 1, "2 unchanged: no line within 2 s")
T = T + 1.0; F.muSend(S, 31, st, K, T)
check(#sentLines() == 2, "2 unchanged: again at 2 s (" .. #sentLines() .. ")")

-- 3* a change: the whole squad again, not within 0.05 s of the last line
a.stamina = 0.8; T = T + 0.02; F.muSend(S, 31, st, K, T)
check(#sentLines() == 2, "3 within 0.05 s of the last line: not yet")
T = T + 0.04; F.muSend(S, 31, st, K, T)
L = sentLines()
check(#L == 3 and L[3]:find("31.Herman=0.800000012,", 1, true) ~= nil and L[3]:find("32.Peter=", 1, true) ~= nil, "3 then the whole squad with the new value (" .. #L .. ": " .. tostring(L[3]):sub(1, 120) .. ")")

-- 4* a retinue: no gear; a company with no names: marks by place
S = world("host"); os.remove(dir .. "host.txt"); S = world("host")
squad(32, 3, 2, { man(401, "Ulrich", 0.5, 1.0, 2.0, { 1, 2, 3, 4, 5, 6, 7 }) })
F.muSend(S, 32, { n = 1, mil = false, ret = true, rs = 2 }, {}, T)
squad(33, 2, 2, { man(502, nil, 0.7), man(501, nil, 0.6) })
F.muSend(S, 33, { n = 2, mil = false, merc = true, rs = 2 }, {}, T)
L = sentLines()
check(#L == 2 and L[1]:find("40.Ulrich=0.5,1,2,1.2.3.4.5.6.7$") ~= nil, "4 (task 82l) a retinue: three floats and his worn gear (" .. tostring(L[1]) .. ")")
C.m82muRet = false; squad(35, 3, 2, { man(402, "Kunz", 0.5, 1.0, 2.0, { 1, 2, 3, 4, 5, 6, 7 }) }); F.muSend(S, 35, { n = 1, mil = false, ret = true, rs = 2 }, {}, T); C.m82muRet = nil
L = sentLines()
check(#L == 3 and L[3]:find("40.Kunz=0.5,1,2$") ~= nil, "4 (task 82l) Coop.m82muRet = false: a retinue without gear, as 82k (" .. tostring(L[3]) .. ")")
S = world("host"); os.remove(dir .. "host.txt"); S = world("host"); squad(32, 3, 2, { man(401, "Ulrich", 0.5, 1.0, 2.0, { 1, 2, 3, 4, 5, 6, 7 }) }); F.muSend(S, 32, { n = 1, mil = false, ret = true, rs = 2 }, {}, T)
squad(33, 2, 2, { man(502, nil, 0.7), man(501, nil, 0.6) }); F.muSend(S, 33, { n = 2, mil = false, merc = true, rs = 2 }, {}, T)
L = sentLines()
check(L[2] and L[2]:find("#1=0.699999988,1,0;#2=0.600000024,1,0", 1, true) ~= nil, "4 a company: #1 and #2 in the squad's own order (" .. tostring(L[2]) .. ")")

-- 5* a squad with no man in it
local K5 = { muStr = "x" }
squad(34, 1, 0, {}); F.muSend(S, 34, { n = 0, mil = true, rs = 0 }, K5, T)
check(#sentLines() == 2 and K5.muStr == nil, "5 no man in it: no line (" .. table.concat(sentLines(), " / ") .. ")")

-- 6* friend: the host's line on the same men by mark
S = world("friend")
local fa, fb, fx = man(311, "Herman", 0.9, 1.0, 0, { 304, 281, 0, 271, 218, 285, 284 }), man(312, "Cuntz", 0.95, 1.0, 0), man(399, "Jorg", 0.77, 1.0, 0)
squad(31, 1, 2, { fb, fa, fx })
S.stats.muMiss = nil
local w = { "1", "900.000", "MU", "31", "3", "31.Herman=0.800000012,1,0.25,304.281.133.271.0.285.0;31.Cuntz=0.899999976,1,0,52.281.133.271.0.285.0;32.Peter=1,1,0" }
F.muGot(S, w)
check(fa.stamina == f32(0.8) and fa.combatExperience == f32(0.25) and fb.stamina == f32(0.9), "6 stamina and experience written by mark (Herman " .. tostring(fa.stamina) .. ")")
check(string.format("%.9g", fa.stamina) == "0.800000012", "6 exactly the host's float")
check(fa.Equipment.wpnType == 133 and fa.Equipment.coifType == 0 and fa.Equipment.bonusType == 0 and fb.Equipment.bodyType == 52, "6 the gear by member (the weapon, coif and bonus of this copy's own deal undone)")
check(fx.stamina == f32(1.0) and (S.stats.muStand or 0) == 1 and (S.stats.muMiss or 0) == 0, "6 Jorg (not in the line) shows Peter's values, the host's man not here (muStand " .. tostring(S.stats.muStand) .. ")")

-- 7* friend: its own step after the write, put back in the next tick
local set0 = S.stats.muSet or 0
T = T + 0.1; F.muTick(S, T)
check((S.stats.muSet or 0) == set0, "7 nothing moved: nothing written")
fa.stamina = 0.75; fb.morale = 0.5
T = T + 0.1; F.muTick(S, T)
check(fa.stamina == f32(0.8) and fb.morale == f32(1.0) and (S.stats.muSet or 0) == set0 + 2, "7 its own step put back in the tick (2 values)")

-- 8* gear: a differing member written, the looks set again once; equal gear: not
vamp = 0; fa.Equipment.helmetType = 204
T = T + 0.1; F.muTick(S, T)
check(fa.Equipment.helmetType == 285 and vamp == 1, "8 one member written, the looks set once (" .. vamp .. ")")
T = T + 0.1; F.muTick(S, T)
check(vamp == 1, "8 equal now: the looks not set again")

-- 9* the hold ends 2.5 s after the last line
check(F.muHeld(31) == true, "9 held while the line is fresh")
T = T + 2.5; fa.stamina = 0.6; F.muTick(S, T)
check(fa.stamina == f32(0.6) and F.muHeld(31) == false and S.muHold[31] == nil, "9 2.5 s after the last line: no more writes, not held")

-- 10* the switch
C.m82mu = false
F.muGot(S, w)
check(fa.stamina == f32(0.6) and (S.muHold[31] == nil), "10 Coop.m82mu = false: nothing written")
C.m82mu = nil

-- 12* friend: men joined in another order than the host's: with k men here, the host's first k men's values
S = world("friend")
local function gm(id, name, body) return man(id, name, 1.0, 1.0, 0, { body, 281, 133, 271, 0, 285, 0 }) end
local mJ, mP, mM, mU, mH = gm(901, "Jorg", 304), gm(921, "Peter", 308), gm(941, "Michel", 304), gm(931, "Ulrich", 304), gm(911, "Herman", 304)
squad(41, 1, 2, { mJ, mP, mM, mU, mH })
local function e(mk, body) return mk .. "=1,1,0," .. body .. ".281.133.271.0.285.0" end
local line7 = table.concat({ e("92.Peter", 308), e("92.Clas", 52), e("91.Herman", 304), e("93.Ulrich", 304), e("94.Michel", 304), e("91.Cuntz", 52), e("90.Jorg", 304) }, ";")
F.muGot(S, { "1", "900.000", "MU", "41", "7", line7 })
local bodies = {}; for _, u in ipairs({ mJ, mP, mM, mU, mH }) do bodies[#bodies + 1] = u.Equipment.bodyType end; table.sort(bodies)
check(table.concat(bodies, ",") == "52,304,304,304,308", "12 five here, seven on the host: the host's first five (Peter, Clas, Herman, Ulrich, Michel: bodies 52,304,304,304,308; " .. table.concat(bodies, ",") .. ")")
check(mJ.Equipment.bodyType == 52 and mP.Equipment.bodyType == 308 and mH.Equipment.bodyType == 304, "12 Jorg (joined here first, last on the host) shows Clas's set; the others their own")
-- the host's Jorg joins: six here (Cuntz joins too), the host's first six: Jorg still stands in (for Clas)
local mC = gm(912, "Cuntz", 304); table.insert(squads[41].unitArr, mC)
T = T + 0.1; F.muTick(S, T)
check(mC.Equipment.bodyType == 52 and mJ.Equipment.bodyType == 52, "12 six here: Cuntz his own (52), Jorg for Clas (52)")
-- the seventh here is Clas: everyone his own
local mCl = gm(922, "Clas", 304); table.insert(squads[41].unitArr, mCl)
T = T + 0.1; F.muTick(S, T)
check(mJ.Equipment.bodyType == 304 and mCl.Equipment.bodyType == 52, "12 seven here: Jorg his own again (304), Clas his (52)")
-- more men here than the host's line: the extra keeps his own, counted
local mX = gm(950, "Endres", 77); table.insert(squads[41].unitArr, mX)
local miss0 = S.stats.muMiss or 0
T = T + 0.1; F.muTick(S, T)
check(mX.Equipment.bodyType == 77 and (S.stats.muMiss or 0) == miss0 + 1, "12 a man more than the host's: his own, counted")
-- the switch Coop.m82muStand = false: by mark only
S = world("friend")
local nJ, nP = gm(901, "Jorg", 304), gm(921, "Peter", 308)
squad(42, 1, 2, { nJ, nP })
C.m82muStand = false
F.muGot(S, { "1", "900.000", "MU", "42", "7", line7 })
check(nJ.Equipment.bodyType == 304 and (S.stats.muMiss or 0) == 1, "12 Coop.m82muStand = false: Jorg keeps his own (by mark only)")
C.m82muStand = nil

-- 11 the stats module's uv row (coop_x_stats.lua next to coop.lua)
C.stats.uvNote = uvNote0
C.register = C.register or function() end
local okS, eS = pcall(dofile, scripts .. "coop_x_stats.lua")
local X = C.stats
check(okS and type(X.uvRow) == "function", "11 coop_x_stats.lua loads and has uvRow (" .. tostring(okS and "" or eS) .. ")")
if okS and X.uvRow then
  local m1 = { man(1, "A", 0.1), man(2, "B", 0.2), man(3, "C", 0.30000001) }
  local m2 = { m1[3], m1[1], m1[2] }
  local Rk = { sqValid = function() return true end }
  Rk.unitsOf = function(h) return h == 1 and m1 or m2 end
  Rk.sqState = function(h) return { mil = true, rs = 0, merc = false } end
  local r1, r2 = X.uvRow(Rk, 1), X.uvRow(Rk, 2)
  check(r1 == r2, "11 the men in another order: one row (" .. r1 .. " / " .. r2 .. ")")
  check(r1:match("^3|1|0%.2|0%.0|%-$") ~= nil, "11 men 3, morale 1, stamina 0.2, experience 0.0, gear '-' at home (" .. r1 .. ")")
  Rk.sqState = function() return { mil = false, merc = true, rs = 2 } end
  check(X.uvRow(Rk, 1):match("^3|1|0%.2|%-|%-$") ~= nil, "11 a company: experience '-' (" .. X.uvRow(Rk, 1) .. ")")
end

-- ======== task 82l (design_m82_l.txt): the squad record's numbers, the send-home, a world change, FATHOLD's table
local function avg(st, mo) local t = {}; for i, n in ipairs(AVN) do t[n] = f32(i) end; t.stamina = f32(st); t.morale = f32(mo); return t end
-- 13 host: the squad record's 13 numbers after the men (%.9g, the record's order)
C.stats.uvNote = function() end
S = world("host"); os.remove(dir .. "host.txt")
local s13 = squad(51, 1, 2, { man(611, "Hans", 0.875, 1.0, 0, { 1, 2, 3, 4, 5, 6, 7 }) }); s13.avgStats = avg(0.90522, 1.9)
local K13 = {}
F.muSend(S, 51, { n = 1, mil = true, rs = 2 }, K13, T)
L = sentLines()
check(#L == 1 and L[1]:find(" MU 51 1 61.Hans=0.875,1,0,1.2.3.4.5.6.7 a=1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13$") ~= nil, "13 the record's 13 numbers after the men (" .. tostring(L[1]) .. ")")
-- 14 host: the send-home: the record's numbers with no man, six times at least 0.7 s apart, then no more
squads[51].unitArr = {}; s13.avgStats = avg(0.89987, 1.9)
for i = 1, 12 do T = T + 0.4; F.muSend(S, 51, { n = 0, mil = true, rs = 0 }, K13, T) end
L = sentLines()
local homeN = 0; for _, l in ipairs(L) do if l:find(" MU 51 0 %- a=1,2,3,4,5,6,7,8,9,10,0.899869978,1.89999998,13$") then homeN = homeN + 1 end end
check(#L == 7 and homeN == 6, "14 at home: six lines (" .. #L .. " lines, " .. homeN .. " home: " .. tostring(L[2]) .. ")")
T = T + 5; F.muSend(S, 51, { n = 0, mil = true, rs = 0 }, K13, T)
check(#sentLines() == 7, "14 then no more")
squads[51].unitArr = { man(611, "Hans", 1.0, 1.0, 0, { 1, 2, 3, 4, 5, 6, 7 }) }; T = T + 1; F.muSend(S, 51, { n = 1, mil = true, rs = 2 }, K13, T)
squads[51].unitArr = {}; T = T + 1; F.muSend(S, 51, { n = 0, mil = true, rs = 0 }, K13, T)
check(#sentLines() == 9, "14 up again and home again: its home lines again (" .. #sentLines() .. ")")
-- 15 friend: the line's numbers kept for FATHOLD AVG; a line with no man holds no man
S = world("friend"); S.worlds = 1
local g1 = man(611, "Hans", 0.5, 1.0, 0); squad(51, 1, 2, { g1 })
F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.875,1,0", "a=1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13" })
check(S.muAvg and S.muAvg[51] and S.muAvg[51].v == "1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13" and S.muAvg[51].home == false and g1.stamina == f32(0.875), "15 the numbers kept (up), the man written")
F.muGot(S, { "1", "900", "MU", "51", "0", "-", "a=1,2,3,4,5,6,7,8,9,10,0.899869978,1.89999998,13" })
check(S.muAvg[51].home == true and S.muAvg[51].v:find("0.899869978", 1, true) ~= nil and S.muHold[51] ~= nil and S.muHold[51].n == 1, "15 a line with no man: the numbers kept (home); the men's hold left to end by itself")
-- 16 friend: a load or join drops a line and empties the holds; a new world empties them
C.hold = true
local drop0 = S.stats.muDrop or 0
F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0" })
check(g1.stamina == f32(0.875) and (S.stats.muDrop or 0) == drop0 + 1 and S.muHold == nil and S.muAvg == nil, "16 C.hold: the line dropped (counted), the holds emptied")
T = T + 0.1; F.muTick(S, T)
check(S.muHold == nil, "16 C.hold: muTick holds nothing")
C.hold = false
F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0" })
check(g1.stamina == f32(0.25) and S.muHold[51] ~= nil, "16 after the load: lines taken again")
S.worlds = 2; T = T + 0.1; F.muTick(S, T)
check(S.muHold == nil and S.muAvg == nil, "16 a new world: the holds emptied")
-- 17 friend: FATHOLD's table and AVG lines (a fake native piece)
local cmds, fhState, fhWhy = {}, "off", ""
local P0 = C.patch
C.patch = { fn = true, send = function(c) cmds[#cmds + 1] = c; if c == "FATHOLD ON" then fhState = "on" elseif c == "FATHOLD OFF" then fhState = "off" end end, tick = function() end,
  status = function() return { items = { FATHOLD = { state = fhState, why = fhWhy } } } end }
sc.GetAddress = function() return 123456 end
S.worldT = T - 10
F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13" })
T = T + 0.1; F.fhTick(S, T)
local function has(c) for _, x in ipairs(cmds) do if x == c then return true end end; return false end
check(has("FATHOLD ON") and has("FATHOLD COMP 123456") and has("FATHOLD SET 51") and has("FATHOLD AVG 51 8191 1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13"), "17 ON, the component, the held squad, its numbers (" .. table.concat(cmds, " | ") .. ")")
local n17 = #cmds; T = T + 0.1; F.fhTick(S, T)
check(#cmds == n17, "17 unchanged within 0.5 s: nothing sent")
T = T + 0.5; F.fhTick(S, T)
check(#cmds == n17 + 1 and cmds[#cmds] == "FATHOLD SET 51", "17 the table again at 0.5 s (the lease)")
T = T + 2.6; F.fhTick(S, T)
check(cmds[#cmds - 0] == "FATHOLD SET -" or has("FATHOLD SET -"), "17 the hold over (2.5 s): the table empty")
squads[51] = nil; T = T + 0.6; F.fhTick(S, T)
check(cmds[#cmds] == "FATHOLD AVG 51 -" or has("FATHOLD AVG 51 -"), "17 its squad gone: its numbers out")
C.m82fatHold = false; T = T + 0.1; F.fhTick(S, T)
check(cmds[#cmds] == "FATHOLD OFF", "17 the switch: OFF")
C.m82fatHold = nil
-- (the advisor) a new world with no load hold between: the last world's tables out at once, then ON again
T = T + 0.1; F.fhTick(S, T); local n17b = #cmds
S.worlds = S.worlds + 1; S.worldT = T - 10; T = T + 0.1; F.fhTick(S, T)
check(cmds[n17b + 1] == "FATHOLD OFF" and has("FATHOLD ON"), "17 a new world: OFF first (both native tables emptied), then ON (" .. tostring(cmds[n17b + 1]) .. ")")
-- 20 (task 82q, DLL 0.9.42) the average stamina while the unit is up: mask 16383 only when the DLL's status has the
-- field avglive, the host's last line had men and carried the numbers and is still held; else 8191 as before
do
  local AV = "1,2,3,4,5,6,7,8,9,10,0.905219972,1.89999998,13"
  local function last(pat) for i = #cmds, 1, -1 do if cmds[i]:find("^FATHOLD AVG 51 ") then return cmds[i] end end; return "-" end
  squad(51, 1, 2, { g1 })
  T = T + 0.1; F.muTick(S, T)
  F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=" .. AV })
  T = T + 0.1; F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 8191 " .. AV, "20 a DLL without the field avglive: 8191 (" .. last() .. ")")
  check(S.muNoteQ ~= nil and S.muNoteQ[51] == true, "20 the check's uv note of a line waits for the native write")
  F.muNotes(S)
  check(S.muNoteQ == nil, "20 muNotes: noted, the list empty")
  fhWhy = "listed=1 lease=3 comp=1 avglive=0"
  T = T + 10.1; F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=" .. AV }); F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 16383 " .. AV, "20 the field is there (asked again after 10 s), a held line with men and numbers: 16383 (" .. last() .. ")")
  local n20 = #cmds; T = T + 0.1; F.fhTick(S, T)
  check(#cmds == n20, "20 unchanged: not sent again")
  T = T + 0.1; F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0" }); F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 8191 " .. AV, "20 a later line with men but no numbers: the old numbers no longer written with men (" .. last() .. ")")
  T = T + 0.1; F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=" .. AV }); F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 16383 " .. AV, "20 the numbers again: 16383")
  C.m82avgUp = false; T = T + 0.1; F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 8191 " .. AV, "20 Coop.m82avgUp = false: 8191")
  C.m82avgUp = nil; T = T + 0.1; F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 16383 " .. AV, "20 the switch back: 16383")
  T = T + 0.1; F.muGot(S, { "1", "900", "MU", "51", "0", "-", "a=" .. AV }); F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 8191 " .. AV, "20 the host's home line (this copy's unit may still have men): 8191")
  T = T + 0.1; F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=" .. AV }); F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 16383 " .. AV, "20 up again: 16383")
  T = T + 2.6; F.fhTick(S, T)
  check(last() == "FATHOLD AVG 51 8191 " .. AV, "20 the host's lines stopped (the hold over 2.5 s old): 8191")
  C.m82batch = false; S.muNoteQ = nil
  F.muGot(S, { "1", "900", "MU", "51", "1", "61.Hans=0.25,1,0", "a=" .. AV })
  check(S.muNoteQ == nil, "20 Coop.m82batch = false (no fhTick): the note at once, no list")
  C.m82batch = nil
end
C.patch = P0; sc.GetAddress = nil
-- 18 the uv row: the squad record's averages (the bars), not the men's means
if okS and X.uvRow then
  local m1 = { man(1, "A", 0.1), man(2, "B", 0.2) }
  squads[61] = { avgStats = avg(0.90522, 1.9), unitArr = m1 }
  local Rk = { sqValid = function() return true end, unitsOf = function() return m1 end, sqState = function() return { mil = true, rs = 0, merc = false } end }
  check(X.uvRow(Rk, 61):match("^2|1%.9|0%.91|0%.0|%-$") ~= nil, "18 morale 1.9 and stamina 0.91 from the record (" .. X.uvRow(Rk, 61) .. ")")
  X.cfg.uvAvg = false
  check(X.uvRow(Rk, 61):match("^2|1|0%.15|0%.0|%-$") ~= nil, "18 cfg.uvAvg = false: the men's means as 82k (" .. X.uvRow(Rk, 61) .. ")")
  X.cfg.uvAvg = nil
end

-- 19 friend: the army card's bars from the record (cardTick): a card whose copy differs takes the record's and redraws
S = world("friend"); S.worlds = 3
local upd = 0
local function bar(v) local b = { Percent = v }; b.SetPercent = function(self, x) self.Percent = f32(x) end; return b end
local card = obj({ UnitSquad = { ID = { Value = 71 }, avgStats = { stamina = f32(0.97), morale = f32(1.9) } }, FatigueProgress = bar(f32(0.97)), MoraleProgress = bar(f32(1.9)) })
card.UpdateProgressBars = function(self) upd = upd + 1; self.FatigueProgress.Percent = self.UnitSquad.avgStats.stamina end
local card2 = obj({ UnitSquad = { ID = { Value = 72 }, avgStats = { stamina = f32(0.5), morale = f32(1.0) } }, FatigueProgress = bar(f32(0.5)), MoraleProgress = bar(f32(1.0)) })
card2.UpdateProgressBars = function() upd = upd + 100 end
local FA0 = _G.FindAllOf
_G.FindAllOf = function(c) if c == "W_HUD_ArmyUnitCardV2_C" then return { card, card2 } end; return {} end
squads[71] = { avgStats = avg(0.93, 1.9), unitArr = {} }; squads[72] = { avgStats = avg(0.4, 1.0), unitArr = {} }
S.muAvg = { [71] = { v = "x", home = false, t = T } }
T = T + 1; F.cardTick(S, T)
check(upd == 1 and card.UnitSquad.avgStats.stamina == f32(0.93) and card.FatigueProgress.Percent == f32(0.93), "19 the carried squad's card: its copy takes the record's 0.93 and redraws (" .. upd .. ")")
check(card2.UnitSquad.avgStats.stamina == f32(0.5), "19 a squad the core does not carry: its card left to the game")
T = T + 0.1; F.cardTick(S, T)
check(upd == 1, "19 within 0.25 s: nothing")
T = T + 0.3; F.cardTick(S, T)
check(upd == 1, "19 equal now: not drawn again")
-- at home the card's own update leaves its bars: they take the record's numbers themselves
card.UpdateProgressBars = function() upd = upd + 1 end
squads[71].avgStats = avg(0.99972, 1.9); T = T + 0.3; F.cardTick(S, T)
check(upd == 2 and card.FatigueProgress.Percent == f32(0.99972) and card.MoraleProgress.Percent == f32(1.9), "19 a bar the card's update left takes the record's number itself (" .. tostring(card.FatigueProgress.Percent) .. ")")
C.m82cardSync = false; squads[71].avgStats = avg(0.8, 1.9); T = T + 0.3; F.cardTick(S, T)
check(upd == 2, "19 Coop.m82cardSync = false: nothing")
C.m82cardSync = nil; _G.FindAllOf = FA0

print(string.format("t_mu82: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
