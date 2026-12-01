-- Desk test (lane 82, task 82d; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_ready.txt): THE READY STATE
-- ON A FRIEND. When this copy's militia unit or retinue and the host's are both up and their rally status differs
-- (Squad.rallyingStatus 1 rallying, 2 ready), the mirror sets this copy's to the host's through Coop.patch.rallySet
-- (native RALLYST), at most every 0.25 s a unit. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_rsset82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given: the fail count on an older file); the lords, squads, men, the host's
-- lines, the clock and the native piece (a stub of rallySet) are the test's own (the harness is t_mil82.lua's).
-- The cases marked * fail with rel-0.2.9's coop.lua (66a1eb87).
--   1* another lord's militia unit: here 1, the host's 2: set to 2, logged, counted
--   2* the friend ahead: here 2, the host's 1: set back to 1
--   3* a retinue: the same
--   4* the player's own unit (the watcher saw it up, no order of his pending): the same
--   5  equal (1 and 1, 2 and 2): nothing
--   6  one of them at home (the call-up and the send-home stay with the game's own rally and disband): nothing
--   7  the player's own order 1 s ago, or his call-up's echo awaited: nothing (the mirror's hands-off goes first)
--   8* a refused write is asked again only 0.25 s later
--   9  the switch Coop.m82rsSet = false, no native piece, a host line without a status, a unit that is neither
--      militia nor retinue: nothing, and no error
--  10* coop_patch.lua (next to the coop.lua under test): P.rallySet asks RALLYST <component> <handle> <from> <to> and
--      gives back its answer, P.rallyGet parses the read form; a refusal keeps it on; "unavailable" switches it off for
--      the session at once, a missed answer only the third time in a row (a DLL older than 0.9.33); no DLL: nothing asked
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
-- a squad: type 1 militia, 2 mercenaries, 3 retinue; n men; status rs
local function squad(h, owner, typ, n, rs)
  local s = { ownerPawn = owner, squadType = typ, rallyingStatus = rs or 0, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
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
-- the native piece: a stub of Coop.patch.rallySet (RALLYST): it writes the status when the byte now is "from"
local calls, refuse = {}, false
local function stub(h, from, to)   -- luacheck: the stub's own refusal words follow the DLL's
  calls[#calls + 1] = { h = h, from = from, to = to }
  local q = squads[h]
  if refuse then return false, "refused status is 9, not " .. from end
  if not q or q.rallyingStatus ~= from then return false, "refused status is " .. tostring(q and q.rallyingStatus) .. ", not " .. from end
  q.rallyingStatus = to
  return true, string.format("was=%d now=%d n=%d eq=%d as=%d", from, to, #q.unitArr, #q.unitArr, #q.unitArr)
end
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lordP; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  squads, calls, refuse = {}, {}, false
  S.hp = obj({ selectedSquads = {}, requestBuild = false, setPlaceRallyingPoint = function() end, bbox = { K2_SetWorldLocationAndRotation = function() end } })
  S.host, S.mine, S.mir, S.rallyT, S.callQ, S.homeQ, S.hostTokT, S.rsSeen, S.rsEcho = {}, {}, {}, nil, nil, nil, nil, nil, nil
  S.localOrderT = S.localOrderT or {}
  C.m82rsSet = nil
  C.patch = { rallySet = stub }
  return S
end
local function H(h, n, rs) return { h = h, n = n, tx = 0, ty = 0, tz = 0, cx = 0, cy = 0, rs = rs, eng = false, sk = {}, ctl = 0 } end
local function mir(Hh)
  local ok, e = pcall(Mi.mirror, Hh)
  if not ok and not tostring(e):find("attempt to call", 1, true) then print("  (the mirror stopped after the step under test: " .. tostring(e) .. ")") end
  return ok
end
local function set1(S) return #calls == 1 and calls[1] or {} end

-- 1* another lord's militia unit, here 1, the host's 2
local S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, 2)
mir(S.host[31])
local c = set1(S)
check(#calls == 1 and c.h == 31 and c.from == 1 and c.to == 2, "1 another lord's militia: here 1, the host's 2: rallySet(31, 1, 2) (calls " .. #calls .. ")")
check(squads[31].rallyingStatus == 2 and S.stats.rsSet == 1 and S.stats.rsSetFail == nil, "1 the status is 2 here, counted (rsSet " .. tostring(S.stats.rsSet) .. ")")
T = T + 0.05; mir(S.host[31])
check(#calls == 1, "1 equal now: no second write")
T = 900.0

-- 2* the friend ahead
S = world(); squad(31, lordA, 1, 5, 2); S.host[31] = H(31, 5, 1)
mir(S.host[31])
c = set1(S)
check(#calls == 1 and c.from == 2 and c.to == 1 and squads[31].rallyingStatus == 1, "2 here 2 before the host: set back to the host's 1")

-- 3* a retinue (another lord's)
S = world(); squad(32, lordA, 3, 5, 1); S.host[32] = H(32, 5, 2)
mir(S.host[32])
c = set1(S)
check(#calls == 1 and c.h == 32 and c.to == 2 and squads[32].rallyingStatus == 2, "3 another lord's retinue: here 1, the host's 2: set to 2")

-- 4* the player's own unit, the watcher saw it up, no order of his pending
S = world(); squad(31, lordP, 1, 6, 1); S.host[31] = H(31, 6, 2); S.mine[31] = true; S.rsSeen = { [31] = 1 }
mir(S.host[31])
c = set1(S)
check(#calls == 1 and c.to == 2 and squads[31].rallyingStatus == 2, "4 the player's own unit: here 1, the host's 2: set to 2")
-- the player's own retinue (both up): the same
S = world(); squad(33, lordP, 3, 5, 1); S.host[33] = H(33, 5, 2); S.mine[33] = true; S.rsSeen = { [33] = 1 }
mir(S.host[33])
check(#calls == 1 and squads[33].rallyingStatus == 2, "4 the player's own retinue, both up: set to 2")

-- 5 equal
S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, 1)
mir(S.host[31])
check(#calls == 0, "5 both 1: nothing")
S = world(); squad(31, lordA, 1, 5, 2); S.host[31] = H(31, 5, 2)
mir(S.host[31])
check(#calls == 0, "5 both 2: nothing")

-- 6 one of them at home
S = world(); squad(31, lordA, 1, 0, 0); S.host[31] = H(31, 5, 2)
mir(S.host[31])
check(#calls == 0 and squads[31].rallyingStatus == 0, "6 here at home, the host's 2: no write (the call-up is the game's rally)")
S = world(); squad(31, lordA, 1, 5, 2); S.host[31] = H(31, 0, 0)
mir(S.host[31])
check(#calls == 0, "6 here 2, the host's at home: no write (the send-home is the game's disband)")

-- 7 the player's own order 1 s ago; his call-up's echo awaited
S = world(); squad(31, lordP, 1, 6, 1); S.host[31] = H(31, 6, 2); S.mine[31] = true; S.rsSeen = { [31] = 1 }; S.localOrderT[31] = T - 1
mir(S.host[31])
check(#calls == 0, "7 the player's own order 1 s ago: no write (hands off for 2 s)")
S = world(); squad(31, lordP, 1, 6, 1); S.host[31] = H(31, 6, 2); S.mine[31] = true; S.rsSeen = { [31] = 1 }; S.btnT = T - 0.2
mir(S.host[31])
check(#calls == 0, "7 the player clicking a button 0.2 s ago: no write (hands off)")
S.btnT = nil

-- 8* a refused write: asked again 0.25 s later, not before
S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, 2); refuse = true
mir(S.host[31])
check(#calls == 1 and S.stats.rsSetFail == 1 and squads[31].rallyingStatus == 1, "8 refused: counted (rsSetFail " .. tostring(S.stats.rsSetFail) .. "), the status stays")
T = T + 0.1; mir(S.host[31])
check(#calls == 1, "8 0.1 s later: not asked again")
T = T + 0.2; refuse = false; mir(S.host[31])
check(#calls == 2 and squads[31].rallyingStatus == 2, "8 0.3 s after: asked again, set")
T = 900.0

-- 9 switch off, no native piece, no status in the host's line, not militia or retinue
S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, 2); C.m82rsSet = false
mir(S.host[31])
check(#calls == 0 and squads[31].rallyingStatus == 1, "9 Coop.m82rsSet = false: nothing (as before)")
S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, 2); C.patch = nil
local okN = mir(S.host[31])
check(#calls == 0 and squads[31].rallyingStatus == 1, "9 no native piece: nothing")
S = world(); squad(31, lordA, 1, 5, 1); S.host[31] = H(31, 5, nil)
mir(S.host[31])
check(#calls == 0, "9 a host line without a status: nothing")
S = world(); squad(41, lordA, 2, 5, 1); S.host[41] = H(41, 5, 2)
mir(S.host[41])
check(#calls == 0, "9 a mercenary unit: nothing")
C.m82rsSet = nil

-- 10* coop_patch.lua's P.rallySet and P.rallyGet (the file that goes with the coop.lua under test; P.load is never
-- called, so no DLL: P.fn is a stand-in and P.ask answers as the DLL would)
local patchFile = coopFile:gsub("coop%.lua$", "coop_patch.lua")
S = world(); C.patch = nil
local okP, eP = pcall(dofile, patchFile)
local P = C.patch
check(okP and type(P) == "table" and type(P.rallySet) == "function" and type(P.rallyGet) == "function", "10 " .. patchFile:match("[^/\\]*$") .. " gives rallySet and rallyGet" .. (okP and "" or (": " .. tostring(eP))))
if okP and type(P) == "table" and type(P.rallySet) == "function" then
  local asked, answer = {}, {}
  P.fn = function() end
  P.ask = function(cmd, rest) asked[#asked + 1] = cmd .. " " .. rest; return answer[1], answer[2] end
  sc.GetAddress = function() return 12345 end
  answer = { "was=1 now=2 n=6 eq=5 as=6" }
  local ok1, r1 = P.rallySet(31, 1, 2)
  check(ok1 == true and r1 == "was=1 now=2 n=6 eq=5 as=6" and asked[1] == "RALLYST 12345 31 1 2", "10 rallySet: RALLYST <component> <handle> 1 2 asked, its answer given back (" .. tostring(asked[1]) .. ")")
  answer = { "rs=2 n=6 eq=5 as=6 id=31" }
  local g = P.rallyGet(31)
  check(g and g.rs == 2 and g.n == 6 and g.eq == 5 and g.as == 6 and g.id == 31 and asked[2] == "RALLYST 12345 31 ?", "10 rallyGet: the read form, its numbers parsed")
  answer = { nil, "refused status is 1, not 2 (n=6 eq=5 as=6)" }
  local ok3, r3 = P.rallySet(31, 2, 1)
  check(ok3 == false and r3:find("status is 1", 1, true) and P.rsOff == nil, "10 a refusal: false and the DLL's words; RALLYST stays on")
  answer = { nil, "no answer from the DLL" }
  P.rallySet(31, 1, 2); P.rallySet(31, 1, 2)
  check(P.rsOff == nil, "10 two missed answers in a row: still on")
  P.rallySet(31, 1, 2)
  local n4 = #asked
  local ok5 = P.rallySet(31, 1, 2)
  check(P.rsOff ~= nil and ok5 == false and #asked == n4, "10 the third in a row (a DLL older than 0.9.33): off for the session, not asked again")
  P.rsOff, P.rsNoAns = nil, nil
  answer = { nil, "no answer from the DLL" }; P.rallySet(31, 1, 2)
  answer = { "was=1 now=2 n=6 eq=5 as=6" }; P.rallySet(31, 1, 2)
  answer = { nil, "no answer from the DLL" }; P.rallySet(31, 1, 2); P.rallySet(31, 1, 2)
  check(P.rsOff == nil, "10 an answer between resets the count of missed ones")
  answer = { nil, "refused unavailable (not the known build: the record's offsets are this build's)" }
  P.rallySet(31, 1, 2)
  check(P.rsOff ~= nil, "10 refused unavailable: off at once")
  P.rsOff, P.rsNoAns = nil, nil
  P.fn = nil
  local n6 = #asked
  local ok6, r6 = P.rallySet(31, 1, 2)
  check(ok6 == false and r6 == "DLL not loaded" and #asked == n6, "10 no DLL: false, nothing asked")
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_rsset82 failed") end
