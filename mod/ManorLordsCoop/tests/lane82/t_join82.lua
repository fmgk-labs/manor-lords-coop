-- Desk test (lane 82, task 82n): THE JOIN STEP (coop.lua C.m82fn.joinStep, jsRuled, jsCommit; SQJOIN's table; the
-- names step's joins off for its units). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_join82.lua <an empty folder> [<another coop.lua>]
-- Every case fails with rel-0.2.9 0f4f4627's coop.lua (no such step).
--   1 the table: the player's own militia unit 0 (every kit-path join held), another lord's militia and a retinue the
--     host's count as before; the switch off (Coop.m82joinStep = false): the host's count
--   2 the host's two units 0 -> 7 and 0 -> 6 in one snapshot: nobody joins before the names are the snapshot's (the
--     squad line read: jsCommit); then all 13 join in ONE step; nothing more at the next tick
--   3 one named man not found here: nobody of EITHER unit joins (the counts stay at the last snapshot); found: all join
--   4 a unit up on the host and still at home here: the other unit waits for it
--   5 a hold of 2.5 s is given up: the men found join, counted (jsGiveUp), once
--   6 the host's names shrink (a man left alive): he leaves here in the same step another joins; never the last man
--   7 names that do not fit the host's count: nobody moves; after 2.5 s the unit is handed back (jsOff) and SQJOIN's
--     table carries the host's count for it again; home on the host: ruled again
--   8 a man still walking to his kit joins with the others and is armed at once
--   9 stale names: the host's unit home and up again: the old names are not used (nobody joins until new names)
--  10 a fight on either copy: the step leaves the unit alone; a load (C.hold): nothing
--  11 the names step (mirror) makes no join and no leave for such a unit; with the switch off it does as before
--  12 a man the host names for unit A who is in unit B here (not named there) moves in one step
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
local F = C.m82fn or {}
check(type(F.joinStep) == "function" and type(F.jsRuled) == "function" and type(F.jsCommit) == "function", "coop.lua gives the desk test joinStep, jsRuled and jsCommit")
local noop = function() end
local sqTick, joinStep, jsCommit, sqRelease = F.sqTick or noop, F.joinStep or noop, F.jsCommit or noop, F.sqRelease or noop
local js = F.js or function(S) S.js = S.js or { pend = {}, names = {} }; return S.js end
local mirror = (C.mil82 or {}).mirror or noop
local addr = 100
local function obj(o) o = o or {}; addr = addr + 8; local a = addr; o.GetAddress = o.GetAddress or function() return a end; o.IsValid = function() return true end; return o end
local squads, free, late, joins, outs, armed = {}, {}, {}, {}, {}, {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
function sc:RequestDisbandSquad(k) local s = squads[k.Value]; if s then s.rallyingStatus = 0 end end
function sc:CanRallySquad() return true end
local region = obj({ getAllAvailableRecruits = function(self, all) return all and late or free end })
local lord = obj({ commandedSquads = {}, getClosestOwnedRegion = function() return region end })
local rival = obj({ commandedSquads = {}, getClosestOwnedRegion = function() return region end })
local function squad(h, rs, typ, owner)
  squads[h] = { ownerPawn = owner or lord, squadType = typ or 1, rallyingStatus = rs, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = {}, equippedRecruits = {}, assignedRecruits = {}, originRegion = region }
  return squads[h]
end
local nextId = 30
local function man(fam, name, h, kit)
  nextId = nextId + 1
  local u = obj({ workerFamilyID = fam, DisplayName = { ToString = function() return name end }, isBeingRallied = true, assignedSquadID = { Value = h },
    dead = false, currentUnitRole = 0, UniqueID = nextId, animMode = (kit == false) and 0 or 1, def = 4, meleeTraining = 1,
    currentAnimset = { ToString = function() return "combat" end }, GetEquippedID = function(self, q) return q end })
  function u:turnToSoldierJoinSquad(k)
    joins[#joins + 1] = fam .. "." .. name .. ">" .. k.Value; local s = squads[k.Value]; s.unitArr[#s.unitArr + 1] = self; self.isBeingRallied = false; self.currentUnitRole = 5
    for _, L in ipairs({ free, late }) do for i = #L, 1, -1 do if L[i] == self then table.remove(L, i) end end end
  end
  function u:removeFromSquad()
    outs[#outs + 1] = fam .. "." .. name
    for _, s in pairs(squads) do for i = #s.unitArr, 1, -1 do if s.unitArr[i] == self then table.remove(s.unitArr, i) end end end
    self.currentUnitRole = 0; free[#free + 1] = self
  end
  return u
end
local sent, status = {}, nil
local S
local function world()
  C.start("friend", "friend1", {})
  S = C.s
  S.p1 = lord; S.sc = sc; S.eng = obj({ gameSpeed = 4.0, unitArr = {} })
  S.host, S.mine, S.mir = {}, {}, {}
  S.worldT = T - 10; S.worlds = (S.worlds or 0) + 1
  squads, free, late, joins, outs, armed, sent = {}, {}, {}, {}, {}, {}, {}
  status = { items = { SQJOIN = { state = "off", why = "listed=0" } } }
  C.patch = C.patch or {}
  C.patch.fn = function() end
  C.patch.send = function(line) sent[#sent + 1] = line; if line == "SQJOIN ON" then status.items.SQJOIN.state = "on" end; return true end
  C.patch.tick = function() end
  C.patch.status = function() return status end
  C.hold = nil; C.m82sqjoin = nil; C.m82joinStep = nil; C.m82own = nil
  C.men = C.men or {}; C.men.armLate = function(S2, u) armed[#armed + 1] = u.DisplayName:ToString(); return true, 3, "armed" end; C.men.joined = nil
end
local function lastSet() for i = #sent, 1, -1 do if sent[i]:find("^SQJOIN SET") then return sent[i] end end end
local function names(h, list) local set, n = {}, 0; for _, x in ipairs(list) do set[x] = true; n = n + 1 end; js(S).pend[h] = { set = set, n = n, t = T } end
local function tick(dt) T = T + (dt or 0.02); sqTick(S, T); sqRelease(S, T); joinStep(S, T) end
local function cnt(h) return #squads[h].unitArr end
local function stat(k) return S.stats[k] or 0 end
local A7 = { "1.Anna", "2.Bert", "3.Cuntz", "4.Dolf", "5.Eck", "6.Fritz", "7.Gerd" }
local B6 = { "8.Hans", "9.Ilg", "10.Jorg", "11.Kunz", "12.Lutz", "13.Merten" }
local function recruits(list, h, into, kit) local t = {}; for _, tk in ipairs(list) do local fam, nm = tk:match("^(%d+)%.(.+)$"); local u = man(tonumber(fam), nm, h, kit); (into or late)[#(into or late) + 1] = u; t[#t + 1] = u end; return t end

-- 1 the table
world(); squad(7, 1); squad(8, 1); squad(20, 1, 1, rival); squad(32, 1, 3); S.mine[7] = true; S.mine[8] = true; S.mine[32] = true
S.host[7] = { h = 7, rs = 1, n = 7 }; S.host[8] = { h = 8, rs = 1, n = 6 }; S.host[20] = { h = 20, rs = 1, n = 9 }; S.host[32] = { h = 32, rs = 2, n = 3 }
tick(); tick(0.6)
check(lastSet() == "SQJOIN SET 20=9,32=3,7=0,8=0", "1 the table: his own militia 7 and 8 carry 0; a rival's militia 20 and his retinue 32 the host's count (" .. tostring(lastSet()) .. ")")
C.m82joinStep = false; tick(0.6)
check(lastSet() == "SQJOIN SET 20=9,32=3,7=7,8=6", "1 Coop.m82joinStep = false: the host's counts, as before (" .. tostring(lastSet()) .. ")")

-- 2 one snapshot, one step
world(); squad(7, 1); squad(8, 1); S.mine[7] = true; S.mine[8] = true
S.host[7] = { h = 7, rs = 1, n = 0 }; S.host[8] = { h = 8, rs = 1, n = 0 }
recruits(A7, 7); recruits(B6, 8)
tick()
check(#joins == 0, "2 the host's units up with no man: nobody joins")
names(7, A7); names(8, B6); S.host[7].n = 7; S.host[8].n = 6
tick()
check(#joins == 0 and cnt(7) == 0 and cnt(8) == 0, "2 the names read but their pass's squad line not yet: nobody joins (" .. #joins .. ")")
jsCommit(S); local st0 = stat("jsStep"); tick()
check(#joins == 13 and cnt(7) == 7 and cnt(8) == 6 and stat("jsStep") == st0 + 1, "2 the squad line read: all 13 join in ONE step (7 and 6; steps " .. (stat("jsStep") - st0) .. ", joins " .. #joins .. ")")
tick(); tick(0.3)
check(#joins == 13 and stat("jsStep") == st0 + 1, "2 nothing more at the next ticks")
-- the names of a pass with no squad line after them: taken after 0.25 s
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 1, n = 7 }; recruits(A7, 7)
tick(); names(7, A7); tick(0.1)
check(#joins == 0, "2 names with no squad line: not yet at 0.1 s")
tick(0.2)
check(#joins == 7, "2 names with no squad line: taken after 0.25 s (" .. #joins .. ")")

-- 3 one man not found: nobody of either unit
world(); squad(7, 1); squad(8, 1); S.mine[7] = true; S.mine[8] = true
S.host[7] = { h = 7, rs = 1, n = 7 }; S.host[8] = { h = 8, rs = 1, n = 6 }
recruits(A7, 7); local b = recruits(B6, 8); local gone = table.remove(late, #late)      -- 13.Merten is nowhere here
tick(); names(7, A7); names(8, B6); jsCommit(S); tick()
check(#joins == 0 and stat("jsHold") == 1, "3 one named man of unit 8 not found here: nobody of unit 7 or 8 joins (joins " .. #joins .. ", holds " .. stat("jsHold") .. ")")
tick(1.0)
check(#joins == 0, "3 still held 1 s later")
late[#late + 1] = gone; tick()
check(#joins == 13 and cnt(7) == 7 and cnt(8) == 6 and stat("jsGiveUp") == 0, "3 he is found: all 13 join in that tick, no give-up")

-- 4 a unit still at home here
world(); squad(7, 1); squad(8, 0); S.mine[7] = true; S.mine[8] = true
S.host[7] = { h = 7, rs = 1, n = 7 }; S.host[8] = { h = 8, rs = 1, n = 6 }
recruits(A7, 7); recruits(B6, 8)
tick(); names(7, A7); names(8, B6); jsCommit(S); tick()
check(#joins == 0, "4 unit 8 up on the host with 6 men and still at home here: unit 7 waits for it")
squads[8].rallyingStatus = 1; tick()
check(#joins == 13, "4 unit 8 called up here: both fill in one step (" .. #joins .. ")")

-- 5 the give-up
world(); squad(7, 1); squad(8, 1); S.mine[7] = true; S.mine[8] = true
S.host[7] = { h = 7, rs = 1, n = 7 }; S.host[8] = { h = 8, rs = 1, n = 6 }
recruits(A7, 7); recruits(B6, 8); gone = table.remove(late, #late)
tick(); names(7, A7); names(8, B6); jsCommit(S); tick(); tick(2.0)
check(#joins == 0 and stat("jsGiveUp") == 0, "5 held 2.0 s: nobody yet")
tick(0.6)
check(#joins == 12 and stat("jsGiveUp") == 1, "5 held over 2.5 s: given up, the 12 men found join, counted once (joins " .. #joins .. ", jsGiveUp " .. stat("jsGiveUp") .. ")")
tick(0.5); tick(0.5)
check(stat("jsGiveUp") == 1 and #joins == 12, "5 still one give-up while he is missing")
late[#late + 1] = gone; tick()
check(#joins == 13, "5 the missing man found later: he joins then")

-- 6 the names shrink
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 2, n = 7 }; recruits(A7, 7)
tick(); names(7, A7); jsCommit(S); tick()
check(cnt(7) == 7, "6 (seven in)")
local six = { "1.Anna", "2.Bert", "3.Cuntz", "4.Dolf", "5.Eck", "6.Fritz" }
names(7, six); S.host[7].n = 6; jsCommit(S); tick()
check(cnt(7) == 6 and #outs == 1 and outs[1] == "7.Gerd", "6 the host's names without Gerd, its count 6: he leaves here in that step (" .. table.concat(outs, ",") .. ")")
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 2, n = 1 }; recruits({ "1.Anna" }, 7)
tick(); names(7, { "1.Anna" }); jsCommit(S); tick()
recruits({ "2.Bert" }, 7); gone = table.remove(late, #late)
names(7, { "2.Bert" }); jsCommit(S); tick(); tick(2.6)
check(cnt(7) == 1 and #outs == 0, "6 the unit's last man never leaves while the host's named man is not in (" .. cnt(7) .. " here)")

-- 7 names that do not fit the count
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 1, n = 7 }; recruits(A7, 7)
tick(); names(7, six); jsCommit(S); tick()
check(#joins == 0, "7 six names against the host's count 7: nobody moves")
tick(2.6); tick(0.6)
check(stat("jsOff") == 1 and (F.jsRuled or noop)(S, 7) == false and lastSet() == "SQJOIN SET 7=7", "7 after 2.5 s the unit is handed back: not ruled, the table carries the host's count (" .. tostring(lastSet()) .. ")")
S.host[7] = { h = 7, rs = 0, n = 0 }; tick(0.6)
check((F.jsRuled or noop)(S, 7) == true and lastSet() == "SQJOIN SET 7=0", "7 home on the host: ruled again (" .. tostring(lastSet()) .. ")")

-- 8 a walking man
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 1, n = 3 }; S.mir[7] = {}
recruits({ "1.Anna", "2.Bert" }, 7); recruits({ "3.Cuntz" }, 7, late, false)
tick(); names(7, { "1.Anna", "2.Bert", "3.Cuntz" }); jsCommit(S); tick()
check(cnt(7) == 3 and #armed == 1 and armed[1] == "Cuntz" and S.mir[7].lateT == T, "8 Cuntz still walking to his kit joins with the others and is armed at once (armed " .. table.concat(armed, ",") .. ")")

-- 9 stale names
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 2, n = 7 }; recruits(A7, 7)
tick(); names(7, A7); jsCommit(S); tick()
S.host[7] = { h = 7, rs = 0, n = 0 }; tick()                     -- home on the host
for _, u in ipairs(squads[7].unitArr) do late[#late + 1] = u end; squads[7].unitArr = {}; squads[7].rallyingStatus = 0; joins = {}
S.host[7] = { h = 7, rs = 1, n = 0 }; squads[7].rallyingStatus = 1; tick(); tick(0.5)
check(#joins == 0, "9 up again on the host with no man yet: the names of the last call-up are not used")
names(7, six); S.host[7].n = 6; jsCommit(S); tick()
check(#joins == 6, "9 the new names: six join")

-- 10 a fight, a load
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 2, n = 7, eng = true }; recruits(A7, 7)
tick(); names(7, A7); jsCommit(S); tick()
check(#joins == 0, "10 the host's unit in a fight: left alone")
S.host[7].eng = nil; squads[7].isEngaged = true; tick()
check(#joins == 0, "10 this copy's unit in a fight: left alone")
squads[7].isEngaged = false; C.hold = true; T = T + 0.02; joinStep(S, T)
check(#joins == 0, "10 a load (hold): nothing")
C.hold = nil; tick(); tick()
check(#joins == 7, "10 after it: they join")

-- 11 the names step
world(); squad(7, 1); S.mine[7] = true; S.host[7] = { h = 7, rs = 2, n = 7 }; S.mir[7] = {}
S.rallyT = { [7] = T - 1 }; S.localOrderT = {}; S.rsSeen = { [7] = 2 }
recruits(A7, 7, free)
S.hostToks = { [7] = {} }; for _, x in ipairs(A7) do S.hostToks[7][x] = true end; S.hostTokT = { [7] = T }
T = T + 0.02; sqTick(S, T); T = T + 0.6; pcall(mirror, S.host[7])
check(#joins == 0 and #outs == 0, "11 the names step makes no join for the step's unit (" .. #joins .. ")")
C.m82joinStep = false; T = T + 0.6; pcall(mirror, S.host[7])
check(#joins == 7, "11 Coop.m82joinStep = false: the names step joins them as before (" .. #joins .. ")")
C.m82joinStep = nil

-- 12 a man in the other unit
world(); squad(7, 1); squad(8, 1); S.mine[7] = true; S.mine[8] = true
S.host[7] = { h = 7, rs = 2, n = 2 }; S.host[8] = { h = 8, rs = 2, n = 2 }
recruits({ "1.Anna", "2.Bert" }, 7); recruits({ "8.Hans", "9.Ilg" }, 8)
tick(); names(7, { "1.Anna", "2.Bert" }); names(8, { "8.Hans", "9.Ilg" }); jsCommit(S); tick()
names(7, { "1.Anna", "9.Ilg" }); names(8, { "8.Hans", "2.Bert" }); jsCommit(S); local st1 = stat("jsStep"); tick()
local function has(h, nm) for _, u in ipairs(squads[h].unitArr) do if u.DisplayName:ToString() == nm then return true end end end
check(cnt(7) == 2 and cnt(8) == 2 and has(7, "Ilg") and has(8, "Bert") and stat("jsStep") == st1 + 1, "12 the host swapped Bert and Ilg between the units: swapped here in one step (7: " .. cnt(7) .. ", 8: " .. cnt(8) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_join82 failed") end
