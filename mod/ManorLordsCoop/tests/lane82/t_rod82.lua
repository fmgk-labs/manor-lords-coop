-- Desk test (lane 82, task 82j; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_j.txt): THE DAY STAMP OF A
-- CALL-UP ON A FRIEND. Squad.ralliedOnDay is stamped by each copy's own rally routine with its own day; the host's full
-- list carries its stamp (field 19, H.rod); when it differs from this copy's, the mirror writes the host's through
-- Coop.patch.rallyDay (native RALLYST's day form), at most every 0.25 s a unit. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_rod82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given: the fail count on an older file); the lords, squads, the host's lines,
-- the clock and the native piece (stubs of rallySet and rallyDay) are the test's own (the harness is t_rsset82.lua's).
-- The cases marked * fail with rel-0.2.9's coop.lua (2df7f687).
--   1* another lord's militia unit, both up: here 295, the host's 296: written, counted, logged
--   2* this copy a day ahead (after a catch-up): set back to the host's
--   3* a retinue: the same
--   4* the player's own unit (the watcher saw it up, no order of his pending): the same
--   5  equal: nothing
--   6* both at home, the stamps differ: written (the record's own day, whatever its status)
--   7  the player's own order 1 s ago: nothing (the mirror's hands-off returns before the unit's state is read)
--   8* a refused write: counted, asked again only 0.25 s later
--   9  the switch Coop.m82rodSet = false, no native piece, a host line without the stamp (an older host, a line that
--      is not a full list) or with -1, this copy's stamp unreadable: nothing, and no error
--  10* coop_patch.lua (next to the coop.lua under test): P.rallyDay asks RALLYST <component> <handle> day <from> <to>
--      and gives back its answer; a refusal keeps it on; a DLL without the form ("needs <token> ...") switches it off
--      for the session; no DLL: nothing asked
--  11* the mirror's call-up waits while this copy's day is behind the host's stamp (C.m82fn.dayWait), and goes the
--      look its day turns, logged
--  12* with no stamp yet (a fast line): against the day of the host's clock in its latest state line
--  13  at most 2 s, then it goes (its stamp written after)
--  14  this copy's day equal or ahead: no wait
--  15  the switch Coop.m82dayWait = false: no wait (as before)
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
local Mi = C.mil82
check(type(Mi) == "table" and type(Mi.mirror) == "function", "coop.lua gives the desk test the mirror")

local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local lordP = obj({ GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {} })
local lordA = obj({ GetAddress = function() return 2 end, commandedSquads = {} })
local squads = {}
local function man(id) local u = obj({ UniqueID = id, workerFamilyID = id, DisplayName = { ToString = function() return "m" .. id end } })
  u.GetAddress = function() return 1000 + id end; return u end
-- a squad: type 1 militia, 2 mercenaries, 3 retinue; n men; status rs; stamp day
local function squad(h, owner, typ, n, rs, day)
  local s = { ownerPawn = owner, squadType = typ, rallyingStatus = rs or 0, ralliedOnDay = day, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = {}, engagedSquads = {} }
  for i = 1, n do local u = man(h * 100 + i); s.unitArr[i] = u
    u.removeFromSquad = function(self) for k, x in ipairs(s.unitArr) do if x == self then table.remove(s.unitArr, k); break end end end
    u.turnToSoldierJoinSquad = function(self, key) local t = squads[key.Value]; t.unitArr[#t.unitArr + 1] = self end end
  squads[h] = s; return s
end
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) return #squads[k.Value].unitArr end
function sc:RequestDisbandSquad(k) squads[k.Value].rallyingStatus = 0 end
function sc:CanRallySquad() return true end
-- the native piece: stubs of Coop.patch.rallySet (RALLYST's status form) and rallyDay (its day form): each writes when
-- the value now is "from", as the DLL does
local calls, days, refuse = {}, {}, false
local function rsStub(h, from, to)
  calls[#calls + 1] = { h = h, from = from, to = to }
  local q = squads[h]
  if not q or q.rallyingStatus ~= from then return false, "refused status is " .. tostring(q and q.rallyingStatus) .. ", not " .. from end
  q.rallyingStatus = to
  return true, string.format("was=%d now=%d n=%d eq=%d as=%d", from, to, #q.unitArr, #q.unitArr, #q.unitArr)
end
local function dayStub(h, from, to)
  days[#days + 1] = { h = h, from = from, to = to }
  local q = squads[h]
  if refuse then return false, "refused day is 1, not " .. from end
  if not q or q.ralliedOnDay ~= from then return false, "refused day is " .. tostring(q and q.ralliedOnDay) .. ", not " .. from end
  q.ralliedOnDay = to
  return true, string.format("day was=%d now=%d rs=%d", from, to, q.rallyingStatus)
end
local DAY, CLK = 296, 296.5          -- this copy's Engine::getDaysTotal and its temporal component's days and hours
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lordP; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  S.eng.getDaysTotal = function() return DAY end
  S.eng.TemporalComponent = { getTotalDaysAndHours = function() return CLK end }
  DAY, CLK = 296, 296.5
  squads, calls, days, refuse = {}, {}, {}, false
  S.hp = obj({ selectedSquads = {}, requestBuild = false, setPlaceRallyingPoint = function() end, bbox = { K2_SetWorldLocationAndRotation = function() end } })
  S.host, S.mine, S.mir, S.rallyT, S.callQ, S.homeQ, S.hostTokT, S.rsSeen, S.rsEcho = {}, {}, {}, nil, nil, nil, nil, nil, nil
  S.localOrderT = S.localOrderT or {}
  C.m82rodSet = nil
  C.patch = { rallySet = rsStub, rallyDay = dayStub }
  return S
end
local function H(h, n, rs, rod) return { h = h, n = n, tx = 0, ty = 0, tz = 0, cx = 0, cy = 0, rs = rs, eng = false, sk = {}, ctl = 0, rod = rod } end
local function mir(Hh)
  local ok, e = pcall(Mi.mirror, Hh)
  if not ok and not tostring(e):find("attempt to call", 1, true) then print("  (the mirror stopped after the step under test: " .. tostring(e) .. ")") end
  return ok
end
local function day1() return #days == 1 and days[1] or {} end

-- 1* another lord's militia unit, both up: here 295, the host's 296
local S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, 296)
mir(S.host[31])
local d = day1()
check(#days == 1 and d.h == 31 and d.from == 295 and d.to == 296, "1 another lord's militia, both up: rallyDay(31, 295, 296) (asks " .. #days .. ")")
check(squads[31].ralliedOnDay == 296 and S.stats.rodSet == 1 and S.stats.rodRefused == nil and #calls == 0, "1 the stamp is 296 here, counted (rodSet " .. tostring(S.stats.rodSet) .. "); no status write (both 2)")
T = T + 0.3; mir(S.host[31])
check(#days == 1, "1 equal now: no second write")
T = 900.0

-- 2* this copy a day ahead
S = world(); squad(31, lordA, 1, 5, 2, 297); S.host[31] = H(31, 5, 2, 296)
mir(S.host[31])
d = day1()
check(#days == 1 and d.from == 297 and d.to == 296 and squads[31].ralliedOnDay == 296, "2 here 297, the host's 296: set back to 296")

-- 3* a retinue (another lord's)
S = world(); squad(32, lordA, 3, 5, 2, 295); S.host[32] = H(32, 5, 2, 296)
mir(S.host[32])
d = day1()
check(#days == 1 and d.h == 32 and d.to == 296 and squads[32].ralliedOnDay == 296, "3 another lord's retinue: written")

-- 4* the player's own unit, the watcher saw it up, no order of his pending
S = world(); squad(31, lordP, 1, 6, 2, 295); S.host[31] = H(31, 6, 2, 296); S.mine[31] = true; S.rsSeen = { [31] = 2 }
mir(S.host[31])
check(#days == 1 and squads[31].ralliedOnDay == 296, "4 the player's own unit: written")

-- 5 equal
S = world(); squad(31, lordA, 1, 5, 2, 296); S.host[31] = H(31, 5, 2, 296)
mir(S.host[31])
check(#days == 0, "5 both 296: nothing")

-- 6* both at home, the stamps differ (a unit sent home before the stamp was set)
S = world(); squad(31, lordA, 1, 0, 0, 295); S.host[31] = H(31, 0, 0, 296)
mir(S.host[31])
check(#days == 1 and squads[31].ralliedOnDay == 296 and squads[31].rallyingStatus == 0, "6 both at home, 295 and 296: written, the status left at home")

-- 7 the player's own order 1 s ago (the mirror's hands-off)
S = world(); squad(31, lordP, 1, 6, 2, 295); S.host[31] = H(31, 6, 2, 296); S.mine[31] = true; S.rsSeen = { [31] = 2 }; S.localOrderT[31] = T - 1
mir(S.host[31])
check(#days == 0, "7 the player's own order 1 s ago: no write (hands off for 2 s)")

-- 8* a refused write: asked again 0.25 s later, not before
S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, 296); refuse = true
mir(S.host[31])
check(#days == 1 and S.stats.rodRefused == 1 and squads[31].ralliedOnDay == 295, "8 refused: counted (rodRefused " .. tostring(S.stats.rodRefused) .. "), the stamp stays")
T = T + 0.1; mir(S.host[31])
check(#days == 1, "8 0.1 s later: not asked again")
T = T + 0.2; refuse = false; mir(S.host[31])
check(#days == 2 and squads[31].ralliedOnDay == 296, "8 0.3 s after: asked again, written")
T = 900.0

-- 9 switch off, no native piece, no stamp in the host's line, -1, this copy's stamp unreadable
S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, 296); C.m82rodSet = false
mir(S.host[31])
check(#days == 0 and squads[31].ralliedOnDay == 295, "9 Coop.m82rodSet = false: nothing (as before)")
S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, 296); C.patch = { rallySet = rsStub }
local okN = mir(S.host[31])
check(squads[31].ralliedOnDay == 295 and not tostring(S.lastErr or ""):find("rodTick", 1, true), "9 a native piece without rallyDay: nothing, no error in the step")
S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, nil)
mir(S.host[31])
check(#days == 0, "9 a host line without the stamp (an older host, not a full list): nothing")
S = world(); squad(31, lordA, 1, 5, 2, 295); S.host[31] = H(31, 5, 2, -1)
mir(S.host[31])
check(#days == 0, "9 the host's stamp -1 (unreadable there): nothing")
S = world(); squad(31, lordA, 1, 5, 2, nil); S.host[31] = H(31, 5, 2, 296)
mir(S.host[31])
check(#days == 0, "9 this copy's stamp unreadable: nothing")
C.m82rodSet = nil

-- 10* coop_patch.lua's P.rallyDay (the file that goes with the coop.lua under test; P.load is never called, so no DLL:
-- P.fn is a stand-in and P.ask answers as the DLL would)
local patchFile = coopFile:gsub("coop%.lua$", "coop_patch.lua")
S = world(); C.patch = nil
local okP, eP = pcall(dofile, patchFile)
local P = C.patch
check(okP and type(P) == "table" and type(P.rallyDay) == "function", "10 " .. patchFile:match("[^/\\]*$") .. " gives rallyDay" .. (okP and "" or (": " .. tostring(eP))))
if okP and type(P) == "table" and type(P.rallyDay) == "function" then
  local asked, answer = {}, {}
  P.fn = function() end
  P.ask = function(cmd, rest) asked[#asked + 1] = cmd .. " " .. rest; return answer[1], answer[2] end
  sc.GetAddress = function() return 12345 end
  answer = { "day was=295 now=296 rs=2" }
  local ok1, r1 = P.rallyDay(31, 295, 296)
  check(ok1 == true and r1 == "day was=295 now=296 rs=2" and asked[1] and asked[1]:find("^RALLYST %S+ 31 day 295 296$") ~= nil, "10 P.rallyDay asks 'RALLYST <component> 31 day 295 296' and gives back the answer (" .. tostring(asked[1]) .. ")")
  answer = { nil, "refused day is 297, not 295 (rs=2)" }
  local ok2, r2 = P.rallyDay(31, 295, 296)
  check(ok2 == false and r2 == "refused day is 297, not 295 (rs=2)" and not P.rodOff, "10 a refusal: given back, the form stays on")
  answer = { nil, "refused needs <token> <SquadComponent> <handle> <from> <to> or <token> <SquadComponent> <handle> ?" }
  local ok3 = P.rallyDay(31, 295, 296)
  local n3 = #asked
  local ok4, r4 = P.rallyDay(31, 295, 296)
  check(ok3 == false and P.rodOff ~= nil and ok4 == false and #asked == n3 and r4 == P.rodOff, "10 a DLL without the day form (older than 0.9.38): off for the session, not asked again (" .. tostring(P.rodOff) .. ")")
  P.rodOff = nil; P.fn = nil; asked = {}
  local ok5 = P.rallyDay(31, 295, 296)
  check(ok5 == false and #asked == 0, "10 no DLL: nothing asked")
end

-- 11* THE CALL-UP WAITS FOR THIS COPY'S DAY (C.m82fn.dayWait): the host's unit up with its stamp 296 (a full list),
-- this copy's day still 295: no call-up yet; the day turns: called up (queued with the lord's others), logged
local function queued(S, h) return S.callQ and S.callQ[h] ~= nil end
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, 296); DAY = 295; CLK = 295.97
mir(S.host[31])
check(not queued(S, 31) and S.stats.dayWait == 1, "11 the host's stamp 296, this copy's day 295: the call-up waits (dayWait " .. tostring(S.stats.dayWait) .. ")")
T = T + 0.3; mir(S.host[31])
check(not queued(S, 31) and S.stats.dayWait == 1, "11 0.3 s later, still 295: still waiting (counted once)")
T = T + 0.4; DAY = 296; CLK = 296.01; mir(S.host[31])
check(queued(S, 31) and S.stats.dayWaitOk == 1, "11 this copy's day 296: called up now (dayWaitOk " .. tostring(S.stats.dayWaitOk) .. ")")
T = 900.0
-- 12* no stamp yet (a fast line announced the call-up): against the host's clock in its latest state line
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, nil); S.hclk = 296.02; DAY = 295; CLK = 295.98
mir(S.host[31])
check(not queued(S, 31) and S.stats.dayWait == 1, "12 no stamp; the host's clock 296.02, this copy's 295.98: waits")
T = T + 0.2; CLK = 296.0; DAY = 296; mir(S.host[31])
check(queued(S, 31), "12 this copy's clock 296.00: called up")
T = 900.0
-- 13 at most 2 s
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, 296); DAY = 295; CLK = 295.5
mir(S.host[31])
T = T + 1.0; mir(S.host[31])
check(not queued(S, 31), "13 1 s behind: still waiting")
T = T + 1.2; mir(S.host[31])
check(queued(S, 31) and S.stats.dayWaitOut == 1, "13 after 2.2 s still behind: called up all the same (dayWaitOut " .. tostring(S.stats.dayWaitOut) .. "); its stamp is written after")
T = 900.0
-- 14 this copy's day equal or ahead: no wait
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, 296); DAY = 296
mir(S.host[31])
check(queued(S, 31) and S.stats.dayWait == nil, "14 this copy's day 296 too: called up at once")
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, 296); DAY = 297
mir(S.host[31])
check(queued(S, 31) and S.stats.dayWait == nil, "14 this copy a day ahead: called up at once (rodTick writes the host's)")
-- 15 the switch
S = world(); C.patch = { rallySet = rsStub, rallyDay = dayStub }
squad(31, lordA, 1, 0, 0, 293); S.host[31] = H(31, 6, 1, 296); DAY = 295; C.m82dayWait = false
mir(S.host[31])
check(queued(S, 31) and S.stats.dayWait == nil, "15 Coop.m82dayWait = false: called up at once (as before)")
C.m82dayWait = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
