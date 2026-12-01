-- Desk test of the friend's militia call-up and send-home (lane 82, int8 and int19; coop.lua milFlush, milTick, rallyMany).
-- Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_mil82.lua <an empty folder>
-- It loads the real coop.lua; the squads, the helper lord, the host's lines and the clock are the test's own.
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or ARG1
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout)
  local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.FName = function(s) return s end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

dofile(scripts .. "coop.lua")
local C = _G.Coop
local Mi = C.mil82
check(type(Mi) == "table" and type(Mi.flush) == "function" and type(Mi.tick) == "function" and type(Mi.many) == "function", "coop.lua gives the desk test milFlush, milTick and rallyMany")

local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local lordP = obj({ GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {} })
local lordA = obj({ GetAddress = function() return 2 end, commandedSquads = {} })
local lordB = obj({ GetAddress = function() return 3 end, commandedSquads = {} })
local squads, disband = {}, {}
local function man(id) local u = obj({ UniqueID = id, workerFamilyID = id, DisplayName = { ToString = function() return "m" .. id end } })
  u.GetAddress = function() return 1000 + id end; return u end
-- a squad: type 1 militia, 3 retinue; n men (unitArr holds them)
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
function sc:RequestDisbandSquad(k) disband[#disband + 1] = k.Value; squads[k.Value].rallyingStatus = 0 end
-- the helper lord: one slot (requestBuild set until the game's build step takes the request)
local hp, placed = nil, {}
local function newHelper()
  hp = obj({ selectedSquads = {}, requestBuild = false })
  hp.setPlaceRallyingPoint = function() end
  hp.bbox = { K2_SetWorldLocationAndRotation = function(_, L) placed[#placed + 1] = { L.X, L.Y } end }
end
local function sel() local t = {}; for _, e in ipairs(hp.selectedSquads) do t[#t + 1] = e.Value end; table.sort(t); return table.concat(t, ",") end
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lordP; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  squads, disband, placed = {}, {}, {}
  newHelper(); S.hp = hp
  S.host, S.mine, S.mir, S.rallyT, S.callQ, S.homeQ, S.hostTokT = {}, {}, {}, nil, nil, nil, nil
  C.m82own, C.m82ret = nil, nil
  return S
end
local function H(h, n, tx, ty, rs) return { h = h, n = n, tx = tx or 0, ty = ty or 0, tz = 0, cx = 0, cy = 0, rs = rs or 1, eng = false } end
local function queue(S, h, Hh, t) S.callQ = S.callQ or {}; S.callQ[h] = { t = t or T, H = Hh }; S.host[h] = Hh end

-- rallyMany
local S = world(); squad(31, lordA, 1, 0); squad(32, lordA, 3, 0)
check(Mi.many({}, 0, 0, 0) == false, "rallyMany: an empty list calls nothing up")
check(Mi.many({ 31, 32 }, 83550, 62600, 0) == true and sel() == "31,32" and hp.requestBuild == true, "rallyMany: two units in ONE helper request (selection " .. sel() .. ")")
check(S.rallyT[31] == T and S.rallyT[32] == T and placed[1][1] == 83550 and placed[1][2] == 62600, "rallyMany: both units' call-up time set, the spot as given")
local r0 = S.stats.rallies
check(Mi.many({ 31 }, 1, 2, 0) == false and S.stats.rallies == r0, "rallyMany: the helper's slot is busy (requestBuild): nothing, false")

-- milFlush: one lord's units called up together at the centre of the host's spots
S = world(); squad(31, lordA, 1, 0); squad(32, lordA, 3, 0)
S.hostTokT = { [31] = T }
queue(S, 31, H(31, 12, 82450, 62600)); queue(S, 32, H(32, 11, 84650, 62600))
Mi.flush(S, T)
check(sel() == "31,32" and #placed == 1 and placed[1][1] == 83550, "milFlush: A2's militia and retinue in one request at the centre (" .. sel() .. " at " .. tostring(placed[1] and placed[1][1]) .. ")")
check(next(S.callQ) == nil and S.stats.milBatch == 1 and S.stats.milBatchMany == 1, "milFlush: the queue is empty, one batch of many counted")

-- a lord's militia waits for the host's fresh names, at most 1 s
S = world(); squad(31, lordA, 1, 0)
queue(S, 31, H(31, 12, 82450, 62600), T)
Mi.flush(S, T + 0.5)
check(#placed == 0 and S.callQ[31], "milFlush: a rival's militia with no fresh names waits (0.5 s)")
S.hostTokT = { [31] = T + 0.6 }
Mi.flush(S, T + 0.6)
check(#placed == 1 and S.callQ[31] == nil, "milFlush: the names come: called up in that flush")
S = world(); squad(31, lordA, 1, 0)
queue(S, 31, H(31, 12, 82450, 62600), T)
Mi.flush(S, T + 1.01)
check(#placed == 1, "milFlush: no names after 1 s: called up anyway")
S = world(); squad(33, lordA, 3, 0)
queue(S, 33, H(33, 9, 82450, 62600), T)
Mi.flush(S, T)
check(#placed == 1, "milFlush: a retinue (no names) does not wait")

-- two lords: two groups; the helper is one slot, so the second waits for the next flush
S = world(); squad(31, lordA, 1, 0); squad(41, lordB, 1, 0)
S.hostTokT = { [31] = T, [41] = T }
queue(S, 31, H(31, 12, 82450, 62600)); queue(S, 41, H(41, 12, 20000, 10000))
Mi.flush(S, T)
local left = 0; for _ in pairs(S.callQ) do left = left + 1 end
check(#placed == 1 and left == 1, "milFlush: two lords: one called up, the other waits for the helper (" .. left .. " left)")
hp.requestBuild = false; Mi.flush(S, T + 0.02)
check(#placed == 2 and next(S.callQ) == nil, "milFlush: the helper free again: the second lord's unit called up")

-- one lord, spots far apart: two call-ups, not one at their midpoint
S = world(); squad(31, lordA, 1, 0); squad(32, lordA, 1, 0)
S.hostTokT = { [31] = T, [32] = T }
queue(S, 31, H(31, 12, 10000, 10000)); queue(S, 32, H(32, 12, 90000, 10000))
Mi.flush(S, T)
check(#placed == 1 and (placed[1][1] == 10000 or placed[1][1] == 90000), "milFlush: one lord's units 800 m apart: separate requests (the first at " .. tostring(placed[1] and placed[1][1]) .. ")")

-- (m82s4) a unit whose host line has no target yet goes with its lord's call-up, at the others' spot
S = world(); squad(32, lordA, 3, 0); squad(33, lordA, 1, 0)
local h33 = H(33, 11, 0, 0); h33.cx, h33.cy = -27078, 5470
S.hostTokT = { [33] = T }; queue(S, 32, H(32, 5, 83000, 62600)); queue(S, 33, h33)
Mi.flush(S, T)
check(sel() == "32,33" and #placed == 1 and placed[1][1] == 83000 and placed[1][2] == 62600, "milFlush: a unit with no target yet joins its lord's request, the spot is the other's (" .. sel() .. " at " .. tostring(placed[1] and placed[1][1]) .. ")")
S = world(); squad(32, lordA, 3, 0); squad(33, lordA, 1, 0)
h33 = H(33, 11, 0, 0); h33.cx, h33.cy = -27078, 5470
S.hostTokT = { [33] = T }; queue(S, 32, H(32, 5, 83000, 62600)); queue(S, 33, h33); C.m82noTgt = false
Mi.flush(S, T)
check(#placed == 1 and sel() ~= "32,33", "Coop.m82noTgt = false: two requests, as before (" .. sel() .. ")")
C.m82noTgt = nil

-- dropped from the queue: called up here already, or the host sent it home
S = world(); squad(31, lordA, 1, 0, 1); squad(32, lordA, 1, 0)
queue(S, 31, H(31, 12, 1, 1)); queue(S, 32, H(32, 12, 1, 1, 0))
Mi.flush(S, T + 2)
check(#placed == 0 and next(S.callQ) == nil, "milFlush: a unit up here already, and one the host has at home: dropped, nothing called up")

-- the send-home: together, and a sibling the host's lines split is waited for (0.35 s)
C.m82homeHold = false   -- (task 82f) these cases are the send-home's own rules; its 0.6 s wait is t_mil82f's case
S = world(); squad(31, lordA, 1, 12, 1); squad(32, lordA, 3, 11, 1)
S.host[31] = H(31, 12, 0, 0, 0); S.host[32] = H(32, 11, 0, 0, 0)
S.homeQ = { [31] = T, [32] = T }
Mi.flush(S, T)
table.sort(disband)
check(table.concat(disband, ",") == "31,32" and S.homeQ == nil and S.stats.sentHomeMany == 1, "milFlush: two units home together (" .. table.concat(disband, ",") .. ")")
S = world(); squad(31, lordA, 1, 12, 1); squad(32, lordA, 3, 11, 1)
S.host[31] = H(31, 12, 0, 0, 0); S.host[32] = H(32, 11, 0, 0, 1)
S.homeQ = { [31] = T }
Mi.flush(S, T + 0.2)
check(#disband == 0 and S.homeQ[31], "milFlush: the lord's other unit still up on the host and here: the send-home waits (0.2 s)")
S.host[32].rs = 0; S.homeQ[32] = T + 0.25
Mi.flush(S, T + 0.25)
table.sort(disband)
check(table.concat(disband, ",") == "31,32", "milFlush: the sibling's line comes: both home in one step")
S = world(); squad(31, lordA, 1, 12, 1); squad(32, lordA, 3, 11, 1)
S.host[31] = H(31, 12, 0, 0, 0); S.host[32] = H(32, 11, 0, 0, 1)
S.homeQ = { [31] = T }
Mi.flush(S, T + 0.36)
check(#disband == 1 and disband[1] == 31, "milFlush: after 0.35 s the send-home goes alone")

-- (int19, m82n4) the wait ends when the other unit's head count here changes
S = world(); squad(31, lordA, 1, 10, 1); squad(32, lordA, 3, 4, 1)
S.host[31] = H(31, 10, 0, 0, 0); S.host[32] = H(32, 5, 0, 0, 1)
S.homeQ = { [31] = T }
Mi.flush(S, T + 0.05)
check(#disband == 0, "milFlush: militia home on the host, its retinue still up: held (0.05 s)")
local u5 = man(3205); squads[32].unitArr[5] = u5
Mi.flush(S, T + 0.1)
check(#disband == 1 and disband[1] == 31 and S.homeSibN == nil, "milFlush: the retinue here goes 4 to 5 during the wait: the militia goes home in that step (no 10 + 5)")
S = world(); squad(31, lordP, 1, 6, 1); squad(32, lordP, 1, 7, 1)
S.host[31] = H(31, 6, 0, 0, 0); S.host[32] = H(32, 7, 0, 0, 1)
S.homeQ = { [31] = T }
Mi.flush(S, T + 0.03); table.remove(squads[32].unitArr); Mi.flush(S, T + 0.06)
check(#disband == 0, "milFlush (m82s3): the other unit's count FALLS during the wait (its men leaving): still held")
S.host[32].rs = 0; S.homeQ[32] = T + 0.066; Mi.flush(S, T + 0.07)
table.sort(disband)
check(table.concat(disband, ",") == "31,32", "milFlush (m82s3): the player's two units home in one step when the second line comes")
S = world(); squad(31, lordA, 1, 10, 1); squad(32, lordA, 3, 4, 1)
S.host[31] = H(31, 10, 0, 0, 0); S.host[32] = H(32, 5, 0, 0, 1)
S.homeQ = { [31] = T }; C.m82sibStop = false
Mi.flush(S, T + 0.05); squads[32].unitArr[5] = man(3205); Mi.flush(S, T + 0.1)
check(#disband == 0, "Coop.m82sibStop = false: held on to 0.35 s (as before)")
C.m82sibStop = nil

-- milTick: which units are mirrored in this tick (M.tokTickT is set where the mirror is called)
S = world(); squad(31, lordA, 1, 10, 1)
S.rallyT = { [31] = T }; S.host[31] = H(31, 12); S.mir[31] = {}
Mi.tick(S, T + 0.1)
check(S.mir[31].tokTickT == T + 0.1, "milTick: the count differs from the host's (10 against 12): mirrored in this tick")
S.mir[31].tokTickT = nil; S.host[31].n = 10
Mi.tick(S, T + 0.2)
check(S.mir[31].tokTickT == nil, "milTick: equal count, no new names: not mirrored")
S.hostTokT = { [31] = T + 0.25 }
Mi.tick(S, T + 0.3)
check(S.mir[31].tokTickT == T + 0.3, "milTick: new names from the host: mirrored")
S.mir[31].tokTickT = nil; S.host[31].n = 12; squads[31].isEngaged = true
Mi.tick(S, T + 0.4)
check(S.mir[31].tokTickT == nil, "milTick: the unit in a fight: not mirrored")
squads[31].isEngaged = false; S.host[31].eng = true
Mi.tick(S, T + 0.45)
check(S.mir[31].tokTickT == nil, "milTick: the host's unit in a fight: not mirrored")
S.host[31].eng = false
Mi.tick(S, T + 12.5)
check(S.mir[31].tokTickT == nil, "milTick: 12 s after the call-up: not mirrored any more")
S = world(); squad(31, lordP, 1, 10, 1)
S.rallyT = { [31] = T }; S.host[31] = H(31, 12); S.mir[31] = {}; S.mine[31] = true; C.m82own = false
Mi.tick(S, T + 0.1)
check(S.mir[31].tokTickT == nil, "milTick: the player's own unit with Coop.m82own = false: not mirrored")
C.m82own = nil; Mi.tick(S, T + 0.2)
check(S.mir[31].tokTickT == T + 0.2, "milTick: the player's own unit (m82own on, the default): mirrored")

-- (task 82e) A UNIT HOME ON THE HOST AND STILL UP HERE WITH MEN (filled late here): the mirror's own send-home takes it
-- at the host's next entry (its full line lists units at home too); milTick has no step of its own any more (int21's
-- Coop.m82lateHome step is removed)
local T0 = T
local function mir(Hh) return pcall(Mi.mirror, Hh) end
S = world(); squad(31, lordA, 1, 2, 1)
S.rallyT = { [31] = T }; S.host[31] = H(31, 0, 0, 0, 0); S.mir[31] = {}
Mi.tick(S, T + 3)
check(not (S.homeQ and S.homeQ[31]) and S.stats.milLateHome == nil, "milTick: a unit home on the host and up here with 2 men: no step of its own (removed)")
mir(S.host[31])
check(S.homeQ and S.homeQ[31] and S.homeT and S.homeT[31] == T, "mirror: another lord's unit home on the host, 2 men here and up: queued for the send-home")
Mi.flush(S, T + 0.1)
check(#disband == 1 and disband[1] == 31, "milFlush: sent home")
S = world(); squad(31, lordA, 1, 0, 1); S.host[31] = H(31, 0, 0, 0, 0)
mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]), "mirror: no men here yet: not sent home (an empty unit takes no order)")
-- the player's own unit: only once the watcher has seen it up, and never while his own order or its echo is pending
S = world(); squad(31, lordP, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0); S.mine[31] = true; S.rsSeen = { [31] = 1 }
mir(S.host[31])
check(S.homeQ and S.homeQ[31], "mirror: the player's own unit (the watcher saw it up), home on the host: queued")
S = world(); squad(31, lordP, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0); S.mine[31] = true; S.rsSeen = { [31] = 0 }
mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]), "mirror: the player's own unit the watcher has not seen up: not sent home (the watcher goes first)")
S = world(); squad(31, lordP, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0); S.mine[31] = true; S.rsSeen = { [31] = 1 }; S.localOrderT[31] = T - 1
mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]), "mirror: the player's own order on it 1 s ago: not sent home (hands off for 2 s)")
S = world(); squad(31, lordP, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0); S.mine[31] = true; S.rsSeen = { [31] = 1 }; S.rsEcho = { [31] = { out = true, t = T - 3 } }
mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]), "mirror: the player called it up again (his call-up's echo awaited): not sent home")
-- (task 82e) A SECOND SEND-HOME WITHIN 5 S: held only while the first is being taken (the unit not seen at home since);
-- once seen at home here, the unit is up again by a new call-up and the host's next send-home goes at once
local function twice(owner, own, switchOff)
  S = world(); local q = squad(31, owner, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0)
  if own then S.mine[31] = true; S.rsSeen = { [31] = 1 } end
  if switchOff then C.m82homeAgain = false else C.m82homeAgain = nil end
  mir(S.host[31])                                                -- the first send-home (queued at T0)
  local first = S.homeQ and S.homeQ[31]
  S.homeQ = nil; q.rallyingStatus = 0; q.unitArr = {}               -- it went home here
  T = T0 + 0.5; mir(S.host[31])                                  -- a look at it at home
  q.rallyingStatus = 1; for i = 1, 3 do q.unitArr[i] = man(3100 + i) end   -- called up again here, its men in
  T = T0 + 1.8; mir(S.host[31])                                  -- the host's second send-home, 1.8 s after the first
  local r = { first = first, second = S.homeQ and S.homeQ[31], again = S.stats.homeAgain }
  T = T0; C.m82homeAgain = nil
  return r
end
local r1 = twice(lordA, false, false)
check(r1.first and r1.second and r1.again == 1, "mirror: another lord's unit seen at home after a send-home and up again: the host's next send-home 1.8 s after the first is queued at once")
local r2 = twice(lordA, false, true)
check(r2.first and not r2.second, "Coop.m82homeAgain = false: held to the 5 s spacing (as before)")
local r3 = twice(lordP, true, false)
check(r3.first and r3.second and r3.again == 1, "mirror: the player's own unit, the same: queued at once")
S = world(); squad(31, lordA, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0)
mir(S.host[31]); S.homeQ = nil
T = T0 + 1.0; mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]) and S.stats.homeAgain == nil, "mirror: still up here 1 s after its send-home, not seen at home since (the game still taking it): not asked again")
T = T0 + 5.1; mir(S.host[31])
check(S.homeQ and S.homeQ[31], "mirror: still up 5.1 s after its send-home: asked again (the 5 s spacing as before)")
T = T0
S = world(); local q4 = squad(31, lordP, 1, 2, 1); S.host[31] = H(31, 0, 0, 0, 0); S.mine[31] = true; S.rsSeen = { [31] = 1 }
mir(S.host[31]); S.homeQ = nil; q4.rallyingStatus = 0; q4.unitArr = {}
T = T0 + 0.5; mir(S.host[31])
q4.rallyingStatus = 1; for i = 1, 3 do q4.unitArr[i] = man(3100 + i) end; S.rsEcho = { [31] = { out = true, t = T0 + 1.0 } }
T = T0 + 1.8; mir(S.host[31])
check(not (S.homeQ and S.homeQ[31]), "mirror: the player's own unit seen at home, then called up again by him (echo awaited), the host's state still home: not sent home")
T = T0

-- the retinue: not by names; the cap off by default; on, men over the host's count go out and come back
S = world(); squad(32, lordA, 3, 13, 1)
S.rallyT = { [32] = T }; S.host[32] = H(32, 11); S.mir[32] = {}
Mi.tick(S, T + 0.1)
check(S.mir[32].tokTickT == nil and #squads[32].unitArr == 13 and S.mir[32].retOut == nil, "milTick: a retinue: no names step, and the cap off by default (13 men stay)")
C.m82ret = true
Mi.tick(S, T + 0.2)
check(#squads[32].unitArr == 11 and #S.mir[32].retOut == 2 and S.stats.retOut == 2, "milTick: the cap on: 13 against the host's 11, two men out (" .. #squads[32].unitArr .. ")")
S.host[32].n = 12
Mi.tick(S, T + 0.3)
check(#squads[32].unitArr == 12 and #S.mir[32].retOut == 1 and S.stats.retBack == 1, "milTick: the host's count rises to 12: one man back (" .. #squads[32].unitArr .. ")")

-- (int19) the retinue's gather: men given to the unit (assignedSquadID) and not yet in join at once, up to the host's count
local function given(S, h, ids)
  local t = {}
  for _, id in ipairs(ids) do local u = man(id); u.assignedSquadID = { Value = h }
    u.turnToSoldierJoinSquad = function(self, key) local q = squads[key.Value]; q.unitArr[#q.unitArr + 1] = self end
    t[#t + 1] = u; S.eng.unitArr[#S.eng.unitArr + 1] = u end
  return t
end
S = world(); local q32 = squad(32, lordA, 3, 3, 1)
for _, u in ipairs(q32.unitArr) do u.assignedSquadID = { Value = 32 }; S.eng.unitArr[#S.eng.unitArr + 1] = u end
local g = given(S, 32, { 3205, 3204 })
local stranger = man(3301); stranger.assignedSquadID = { Value = 33 }; stranger.turnToSoldierJoinSquad = function() error("not his unit") end; S.eng.unitArr[#S.eng.unitArr + 1] = stranger
S.rallyT = { [32] = T }; S.host[32] = H(32, 4); S.mir[32] = {}
Mi.tick(S, T + 0.1)
check(#q32.unitArr == 4 and q32.unitArr[4].UniqueID == 3204 and S.stats.retJoin == 1, "retinue below the host's count (3 against 4): one man given to it joins, the lower id first, never above the host's count (" .. #q32.unitArr .. ")")
S.host[32].n = 5; Mi.tick(S, T + 0.2)
check(#q32.unitArr == 5 and S.stats.retJoin == 2, "the host at 5: the last man given joins (" .. #q32.unitArr .. ")")
S.host[32].n = 6; Mi.tick(S, T + 0.3)
check(#q32.unitArr == 5 and S.stats.retJoin == 2, "the host above what is given here: nobody else's man is taken (" .. #q32.unitArr .. ")")
S = world(); q32 = squad(32, lordA, 3, 3, 1); g = given(S, 32, { 3204 })
g[1].turnToSoldierJoinSquad = function() end    -- a join that does not take
S.rallyT = { [32] = T }; S.host[32] = H(32, 4); S.mir[32] = {}
for i = 1, 5 do Mi.tick(S, T + 0.1 * i) end
local tries = 0; for _, n in pairs(S.mir[32].retTry) do tries = tries + n end
check(#q32.unitArr == 3 and tries == 3 and (S.stats.retJoin or 0) == 0, "a join that does not take: tried three times, then left, not counted as joined (" .. tries .. " tries)")
S = world(); q32 = squad(32, lordA, 3, 3, 1); given(S, 32, { 3204 })
S.rallyT = { [32] = T }; S.host[32] = H(32, 4); S.mir[32] = {}; C.m82retjoin = false
Mi.tick(S, T + 0.1)
check(#q32.unitArr == 3, "Coop.m82retjoin = false: as before (3)")
C.m82retjoin = nil; q32.isEngaged = true; Mi.tick(S, T + 0.2)
check(#q32.unitArr == 3, "the unit in a fight: nobody joins")
q32.isEngaged = false; q32.rallyingStatus = 0; Mi.tick(S, T + 0.3)
check(#q32.unitArr == 3, "the unit not called up here yet (rallying status 0): nobody joins")
q32.rallyingStatus = 1; S.mine[32] = true; Mi.tick(S, T + 0.4)
check(#q32.unitArr == 3, "the player's own retinue: nobody joins")
S.mine[32] = nil; squads[31] = nil; S.host[32].n = 4; q32.squadType = 1; Mi.tick(S, T + 0.5)
check(#q32.unitArr == 3 and S.mir[32].retTry == nil, "a militia unit: not this step (the names step's)")

-- (task 82f) the host's names of a unit (MT) go out again at every call-up: an emptied list (the unit home) forgets
-- the last names sent, so a friend's call-up of a repeat never waits out the 1 s for names (rep82d)
check(type(C.mtWanted) == "function", "coop.lua gives the desk test the host's names rule (C.mtWanted)")
local K82 = {}
check(C.mtWanted(K82, "1.Jorg,2.Hans") == true and C.mtWanted(K82, "1.Jorg,2.Hans") == false, "MT: the names go once, not again while the same")
check(C.mtWanted(K82, "1.Jorg,3.Ott") == true, "MT: a changed list goes at once")
check(C.mtWanted(K82, "") == false and K82.tokS == nil, "MT: the unit home (no men): nothing sent, the last names forgotten")
check(C.mtWanted(K82, "1.Jorg,3.Ott") == true, "MT: a repeat call-up of the same men sends their names again (the friend need not wait 1 s)")
C.m82mtAgain = false; K82 = {}
C.mtWanted(K82, "1.Jorg,2.Hans"); C.mtWanted(K82, "")
check(C.mtWanted(K82, "1.Jorg,2.Hans") == false and K82.tokS == "1.Jorg,2.Hans", "Coop.m82mtAgain = false: a repeat of the same men sends nothing (as before)")
C.m82mtAgain = nil
-- and the friend: names that came with the call-up are fresh, so the lord's militia is called up in that flush
S = world(); squad(31, lordA, 1, 0)
queue(S, 31, H(31, 12, 82450, 62600), T); S.hostToks = { [31] = { ["1.Jorg"] = true } }; S.hostTokT = { [31] = T + 0.1 }
Mi.flush(S, T + 0.1)
check(#placed == 1 and S.callQ[31] == nil, "milFlush: a repeat call-up whose names came again with it: called up at once")

-- (task 82f) the names step never takes the unit's last man out before the host's men have joined: the game sends a
-- unit home when its last man leaves (rep82g: a whole swap emptied unit 1618, home with the host's 6 men for 20.6 s)
local function swapCase(keepLastOff)
  S = world(); local q = squad(41, lordA, 1, 6, 1)
  for _, u in ipairs(q.unitArr) do     -- the game: a unit whose last man leaves goes home
    u.removeFromSquad = function(self) for k, x in ipairs(q.unitArr) do if x == self then table.remove(q.unitArr, k); break end end; if #q.unitArr == 0 then q.rallyingStatus = 0 end end
  end
  local freeMen, want = {}, {}
  for i = 1, 6 do
    local u = man(4700 + i); u.turnToSoldierJoinSquad = function(self, key) local t = squads[key.Value]; t.unitArr[#t.unitArr + 1] = self end
    freeMen[#freeMen + 1] = u; want[tostring(4700 + i) .. ".m" .. (4700 + i)] = true
  end
  lordA.getClosestOwnedRegion = function() return { getAllAvailableRecruits = function() return freeMen end } end
  S.host[41] = H(41, 6, 0, 0, 1); S.hostToks = { [41] = want }
  if keepLastOff then C.m82keepLast = false end
  mir(S.host[41])
  C.m82keepLast = nil; lordA.getClosestOwnedRegion = nil
  local named = 0; for _, u in ipairs(q.unitArr) do if want[tostring(u.workerFamilyID) .. ".m" .. u.workerFamilyID] then named = named + 1 end end
  return q.rallyingStatus, #q.unitArr, named
end
local rsA, nA, kA = swapCase(false)
check(rsA ~= 0 and nA == 6 and kA == 6, "names step: a whole swap keeps the unit called up with the host's 6 men (status " .. tostring(rsA) .. ", " .. nA .. " men, " .. kA .. " named)")
local rsB, nB = swapCase(true)
check(rsB == 0, "Coop.m82keepLast = false: the whole swap empties the unit, the game sends it home (as before; status " .. tostring(rsB) .. ", " .. nB .. " men)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_mil82 failed") end
