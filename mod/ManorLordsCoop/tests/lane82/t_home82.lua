-- Desk test (lane 82, task 82p, item 2): THE HEADWEAR AT HOME (MH). For a militia unit or retinue at home the host sends
-- the worn headwear (Equipment.helmetType) of the men assigned to it, by mark; a friend writes it on the same men while
-- its own copy of the unit is at home. Runs WITHOUT the game (the harness is t_mu82.lua's):
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_home82.lua <an empty folder> [<another coop.lua>]
-- All cases fail with rel-0.2.9 723ee256's coop.lua (it has no MH).
--   1 host: a militia unit at home: one MH line, each assigned man's mark and headwear, sorted; a man with no name left out
--   2 host: unchanged: no line within 10 s; again at 10 s; a changed headwear: a line at the next look (0.25 s)
--   3 host: the unit called up: "MH <h> -" once; up: no home line; a company (not militia, not retinue): never
--   4 friend: the line written on the same men by mark, the looks set again once per man; equal: nothing written
--   5 friend: this copy's unit still up when the line comes: nothing written; in the tick it is home here: written
--   6 friend: its own roll after the write: put back by mhTick (every tick for 3 s, then twice a second)
--   7 friend: "MH <h> -": the home line is void, nothing written after it; a mark two men share: left alone
--   8 the switch Coop.m82home = false: the host sends nothing, a friend writes nothing; a new world empties the lines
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
check(type(F.muSend) == "function" and type(F.muGot) == "function" and type(F.muTick) == "function", "coop.lua has MU")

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
  local t = {}; for l in f:read("a"):gmatch("[^\r\n]+") do if l:find(" MH ", 1, true) then t[#t + 1] = l end end; f:close(); return t
end
check(type(F.mhSend) == "function" and type(F.mhGot) == "function" and type(F.mhTick) == "function", "coop.lua has MH (mhSend, mhGot, mhTick)")
if type(F.mhSend) ~= "function" then print(string.format("t_home82: %d passed, %d failed", pass, fail + 1)); os.exit(1) end
local function helm(u, v) if v then u.Equipment.helmetType = v end; return u.Equipment.helmetType end
local function home(h, typ, men) local s = squad(h, typ, 0, {}); s.assignedRecruits = men; return s end
local HOME = { n = 0, mil = true, ret = false, merc = false, rs = 0 }

-- 1 host: a militia unit at home
os.remove(dir .. "host.txt")
local S = world("host")
local a, b, c, d = man(311, "Herman"), man(312, "Cuntz"), man(323, "Peter"), man(330, "")
helm(a, 204); helm(b, 282); helm(c, 246); helm(d, 282)
home(31, 1, { c, a, d, b })
local K = {}
F.mhSend(S, 31, HOME, K, T)
local L = sentLines()
check(#L == 1 and L[1]:find(" MH 31 31.Cuntz=282;31.Herman=204;32.Peter=246", 1, true) ~= nil and not L[1]:find("=282;31.Cuntz", 1, true), "1 one MH line, by mark, sorted, the man with no name left out: " .. tostring(L[1]):sub(1, 90))

-- 2 unchanged, then a change
T = T + 5.0; F.mhSend(S, 31, HOME, K, T)
check(#sentLines() == 1, "2 unchanged: no line within 10 s")
T = T + 5.1; F.mhSend(S, 31, HOME, K, T)
check(#sentLines() == 2, "2 unchanged: again at 10 s (" .. #sentLines() .. ")")
helm(a, 282); T = T + 0.1; F.mhSend(S, 31, HOME, K, T)
check(#sentLines() == 2, "2 a change within 0.25 s of the last look: not yet")
T = T + 0.2; F.mhSend(S, 31, HOME, K, T)
L = sentLines()
check(#L == 3 and L[3]:find("31.Herman=282", 1, true) ~= nil, "2 then the line with the new headwear (" .. #L .. ")")

-- 3 called up; a company
T = T + 1.0; F.mhSend(S, 31, { n = 0, mil = true, rs = 1 }, K, T)
L = sentLines()
check(#L == 4 and L[4]:find(" MH 31 -", 1, true) ~= nil, "3 called up: MH 31 - (" .. #L .. ")")
T = T + 1.0; F.mhSend(S, 31, { n = 3, mil = true, rs = 2 }, K, T); F.mhSend(S, 31, { n = 3, mil = true, rs = 2 }, K, T + 1)
check(#sentLines() == 4, "3 up: nothing more")
home(33, 2, { man(501, "Merc") }); F.mhSend(S, 33, { n = 0, mil = false, ret = false, merc = true, rs = 0 }, {}, T)
check(#sentLines() == 4, "3 a company: never")
home(34, 3, { man(601, "Ulrich") }); F.mhSend(S, 34, { n = 0, mil = false, ret = true, rs = 0 }, {}, T)
check(#sentLines() == 5 and sentLines()[5]:find(" MH 34 60.Ulrich=0", 1, true) ~= nil, "3 a retinue at home: its line")

-- 4 friend: written by mark
S = world("friend")
local fa, fb, fc = man(311, "Herman"), man(312, "Cuntz"), man(399, "Jorg")
helm(fa, 246); helm(fb, 282); helm(fc, 204)
home(31, 1, { fb, fc, fa })
F.mhGot(S, { "1", "900.000", "MH", "31", "31.Cuntz=282;31.Herman=204;32.Peter=246" })
check(helm(fa) == 204 and helm(fb) == 282 and helm(fc) == 204, "4 Herman's headwear the host's, Cuntz equal, Jorg (not in the line) his own")
check(vamp == 1 and (S.stats.mhSet or 0) == 1, "4 the looks set again once (" .. vamp .. "), mhSet " .. tostring(S.stats.mhSet))
T = T + 0.1; F.mhTick(S, T)
check(vamp == 1, "4 equal: nothing written")

-- 6 its own roll after the write
helm(fa, 282); T = T + 0.1; F.mhTick(S, T)
check(helm(fa) == 204 and vamp == 2, "6 this copy's own roll put back in the next tick (inside 3 s)")
T = T + 5.0; F.mhTick(S, T); helm(fa, 246); T = T + 0.2; F.mhTick(S, T)
check(helm(fa) == 246, "6 after 3 s: not looked at within 0.5 s of the last look")
T = T + 0.4; F.mhTick(S, T)
check(helm(fa) == 204, "6 then put back at the next look (twice a second)")

-- 5 this copy's unit still up when the line comes
S = world("friend")
fa, fb = man(311, "Herman"), man(312, "Cuntz"); helm(fa, 246); helm(fb, 246)
local sq = squad(31, 1, 2, { fa, fb }); sq.assignedRecruits = { fa, fb }
F.mhGot(S, { "1", "900.000", "MH", "31", "31.Cuntz=282;31.Herman=204" })
T = T + 0.1; F.mhTick(S, T)
check(helm(fa) == 246 and vamp == 0, "5 up here: nothing written")
T = T + 6.0; F.mhTick(S, T)
sq.unitArr = {}; sq.rallyingStatus = 0
T = T + 0.01; F.mhTick(S, T)
check(helm(fa) == 204 and helm(fb) == 282 and vamp == 2, "5 in the tick it is home here: written (not waiting for the half-second look)")

-- 7 the void line; a shared mark
F.mhGot(S, { "1", "900.000", "MH", "31", "-" })
helm(fa, 246); T = T + 1.0; F.mhTick(S, T)
check(helm(fa) == 246, "7 MH 31 -: nothing written after it")
F.mhGot(S, { "1", "900.000", "MH", "31", "31.Cuntz=282;31.Herman=204;31.Herman=292" })
check(helm(fa) == 246, "7 a mark two men share: left alone")

-- 8 the switch; a new world
C.m82home = false
helm(fb, 246); F.mhGot(S, { "1", "900.000", "MH", "31", "31.Cuntz=282" }); T = T + 1.0; F.mhTick(S, T)
check(helm(fb) == 246, "8 the switch off on a friend: nothing written")
os.remove(dir .. "host.txt"); S = world("host"); os.remove(dir .. "host.txt"); S = world("host")
home(31, 1, { man(311, "Herman") }); F.mhSend(S, 31, HOME, {}, T)
check(#sentLines() == 0, "8 the switch off on the host: no line")
C.m82home = nil
S = world("friend"); fa = man(311, "Herman"); helm(fa, 246); home(31, 1, { fa })
F.mhGot(S, { "1", "900.000", "MH", "31", "31.Herman=204" })
check(helm(fa) == 204 and S.mhHome and S.mhHome[31] ~= nil, "8 (a line held)")
S.worlds = (S.worlds or 0) + 1; helm(fa, 246); T = T + 1.0; F.mhTick(S, T)
check(helm(fa) == 246 and (S.mhHome == nil or S.mhHome[31] == nil), "8 a new world empties the home lines")

print(string.format("t_home82: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
