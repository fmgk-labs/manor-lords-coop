-- Desk test (lane 82, task 82m; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_m.txt): A RETINUE UNDER 5
-- MEN IS CALLED UP ONLY TOGETHER WITH A UNIT OF 5 (coop.lua C.m82fn.retHas, retHint, retQueue). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_ret82.lua <an empty folder> [<another coop.lua>]
-- Every case fails with rel-0.2.9's coop.lua (8c6874c7: no such steps).
--   1  retHas: a retinue at home with a man being rallied: yes; with a man in it: yes; nobody: no; its status not 0: no
--   2  the host's hint: "RC <squad> 1" when it begins, again after 0.25 s, not within 0.25 s; "RC <squad> 0" when it ends;
--      a militia unit is never hinted; Coop.m82retHint = false: nothing
--   3  a friend's queue: a fresh hint for a retinue at home here puts it in the call-up queue as a hinted entry; an old
--      hint (over 1 s) does not; a retinue whose men are already being rallied here does not; left alone for 2 s: one
--      FAULT count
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
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
_G.FindFirstOf = function() return nil end
_G.StaticFindObject = function() return nil end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
print("coop.lua: " .. coopFile)
dofile(coopFile)
local C = _G.Coop
local F = rawget(C, "m82fn") or {}
check(type(F.retHas) == "function" and type(F.retHint) == "function" and type(F.retQueue) == "function", "coop.lua has the retinue steps (retHas, retHint, retQueue)")
if fail > 0 then print(string.format("RESULT: %d passed, %d failed", pass, fail)); os.exit(1) end
local function obj(o) o = o or {}; o.GetAddress = o.GetAddress or function() return 1 end; o.IsValid = function() return true end; return o end
local squads = {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false })
local function man(rallied) return obj({ isBeingRallied = rallied == true }) end
local function squad(h, ty, rs, equipped, inUnit)
  squads[h] = { ownerPawn = lord, squadType = ty, rallyingStatus = rs or 0, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = inUnit or {}, equippedRecruits = equipped or {}, assignedRecruits = equipped or {} }
  lord.commandedSquads[#lord.commandedSquads + 1] = { Value = h }
end
local S
local function world(role)
  C.start(role, role == "host" and "host" or "friend1", role == "host" and { "friend1" } or {})
  S = C.s
  S.p1 = lord; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  squads = {}; lord.commandedSquads = {}
  C.m82retHint = nil; C.m82ownRet = nil
  return S
end
local function sentLines()
  local f = io.open(dir .. "host.txt", "rb"); if not f then return {} end
  local t = {}; for line in f:lines() do t[#t + 1] = line end; f:close(); return t
end
local function countSent(pat) local n = 0; for _, l in ipairs(sentLines()) do if l:find(pat) then n = n + 1 end end; return n end

-- ======== 1 retHas
S = world("host")
squad(17, 3, 0, { man(false), man(true), man(false) })
check(F.retHas(S, 17) == true, "1 a retinue at home with a man being rallied: yes")
squad(18, 3, 0, { man(false), man(false), man(false) })
check(F.retHas(S, 18) == false, "1 a retinue at home, nobody rallied: no")
squad(19, 3, 0, { man(false), man(false), man(false) }, { man(false) })
check(F.retHas(S, 19) == true, "1 a retinue at home (status 0) with a man in it already: yes")
squad(20, 3, 2, { man(true) }, { man(false) })
check(F.retHas(S, 20) == false, "1 a retinue whose status is not 0: no (its own squad line tells)")
check(F.retHas(S, 99) == false, "1 no such squad: no")

-- ======== 2 the host's hint
S = world("host"); os.remove(dir .. "host.txt"); S = world("host")
squad(17, 3, 0, { man(false), man(true), man(false) })
squad(18, 1, 0, { man(true), man(true), man(true), man(true), man(true) })
S.sq[17] = { st = { ret = true, mil = false, rs = 0 } }
S.sq[18] = { st = { ret = false, mil = true, rs = 0 } }
F.retHint(S, T)
check(countSent(" RC 17 1") == 1 and countSent(" RC 18 ") == 0, "2 the hint goes out for the retinue (RC 17 1), never for a militia unit")
check(S.sq[17].rcHot == T, "2 the retinue's own squad line is marked for this pass (rcHot)")
T = T + 0.1; F.retHint(S, T)
check(countSent(" RC 17 1") == 1, "2 not again within 0.25 s")
T = T + 0.2; F.retHint(S, T)
check(countSent(" RC 17 1") == 2, "2 again after 0.25 s while it lasts")
squads[17].rallyingStatus = 2
T = T + 0.1; F.retHint(S, T)
check(countSent(" RC 17 0") == 1 and S.sq[17].rc == nil, "2 its status no longer 0: the hint ends (RC 17 0)")
T = T + 0.1; F.retHint(S, T)
check(countSent(" RC 17 0") == 1, "2 the end is told once")
squads[17].rallyingStatus = 0; C.m82retHint = false
local before = #sentLines()
T = T + 1.0; F.retHint(S, T)
check(#sentLines() == before, "2 Coop.m82retHint = false: nothing is sent")
C.m82retHint = nil

-- ======== 3 a friend's queue
S = world("friend"); T = T + 10
squad(17, 3, 0, { man(false), man(false), man(false) })
S.host[17] = { rs = 0, n = 0, tx = 0, ty = 0, tz = 0, cx = 100, cy = 200 }
S.retCall = { [17] = { t0 = T, t = T } }
S.callQ = nil
F.retQueue(S, T)
check(S.callQ and S.callQ[17] and S.callQ[17].hint == true and S.callQ[17].H == S.host[17], "3 a fresh hint for a retinue at home here: queued as a hinted entry")
S.callQ = nil; S.retCall = { [17] = { t0 = T - 5, t = T - 1.5 } }
F.retQueue(S, T)
check(not (S.callQ and S.callQ[17]) and S.retCall[17] == nil, "3 a hint over 1 s old: not queued, forgotten")
S.callQ = nil; S.retCall = { [17] = { t0 = T, t = T } }
squads[17].equippedRecruits[1].isBeingRallied = true
F.retQueue(S, T)
check(not (S.callQ and S.callQ[17]), "3 its men already being rallied here: not queued again")
squads[17].equippedRecruits[1].isBeingRallied = false
S.callQ = nil; S.retCall = { [17] = { t0 = T - 2.5, t = T } }; S.stats.retAlone = nil
F.retQueue(S, T); F.retQueue(S, T)
check(S.stats.retAlone == 1, "3 hinted for over 2 s and still at home here with nobody rallied: one FAULT count (not one a tick)")
S.callQ = nil; S.retCall = { [17] = { t0 = T, t = T } }; squads[17].rallyingStatus = 2
F.retQueue(S, T)
check(not (S.callQ and S.callQ[17]), "3 the retinue up here already: not queued")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
