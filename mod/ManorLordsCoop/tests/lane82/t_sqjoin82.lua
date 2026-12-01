-- Desk test (lane 82, task 82h): SQJOIN's Lua side (coop.lua C.m82fn.sqTick, C.m82fn.sqRelease, the mirror's send-home of
-- a unit with no man in it). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_sqjoin82.lua <an empty folder> [<another coop.lua>]
-- Every case fails with rel-0.2.9's coop.lua (0b80ae35: no such steps).
--   1 the table: every militia unit and retinue the host's state names, the host's count while up, else 0; no other
--     squad; ON once, SET sent; the same table again only after 0.5 s; a change at once
--   2 the switch off (Coop.m82sqjoin = false) and a load (C.hold): OFF; a native piece without SQJOIN: nothing sent
--   3 the release: a militia man being rallied for the unit, out of it, named by the host, joins while here < host;
--     an unnamed one does not; never above the host's count; not when here is at the host's count; not in a fight
--   4 the retinue: its men being rallied for it join by unit id up to the host's count
--   5 the mirror sends home a unit up here with no man in it while the host's is home (SQJOIN on), not when off
--   6 a man still walking to his kit (animMode 0) is not taken (the names step's: it arms him)
--   7 the player's own call-up made here: once the host's names came after his order, a named man still walking to his
--     kit joins too and is armed at once
--   8 the tick's ready-state step runs for his own call-up within 12 s of his order, its echo pending or not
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
check(type(F.sqTick) == "function" and type(F.sqRelease) == "function", "coop.lua gives the desk test sqTick and sqRelease")
local sqTick, sqRelease = F.sqTick or function() end, F.sqRelease or function() end
local mirror = (C.mil82 or {}).mirror or function() end
local addr = 100
local function obj(o) o = o or {}; addr = addr + 8; local a = addr; o.GetAddress = o.GetAddress or function() return a end; o.IsValid = function() return true end; return o end
local squads, late, joins = {}, {}, {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
function sc:RequestDisbandSquad(k) local s = squads[k.Value]; if s then s.rallyingStatus = 0; s.disbanded = (s.disbanded or 0) + 1 end end
local region = obj({ getAllAvailableRecruits = function(self, all) return all and late or {} end })
local lord = obj({ commandedSquads = {}, getClosestOwnedRegion = function() return region end })
local function squad(h, rs, typ, n)
  local arr = {}; for i = 1, n or 0 do arr[i] = obj({ workerFamilyID = 90, UniqueID = 1000 + i, DisplayName = { ToString = function() return "In" .. i end } }) end
  squads[h] = { ownerPawn = lord, squadType = typ or 1, rallyingStatus = rs, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = arr, originRegion = region }
  return squads[h]
end
local function man(fam, name, h, id)
  local u = obj({ workerFamilyID = fam, DisplayName = { ToString = function() return name end }, isBeingRallied = true, assignedSquadID = { Value = h },
    dead = false, currentUnitRole = 0, UniqueID = id, animMode = 1 })
  function u:turnToSoldierJoinSquad(k) joins[#joins + 1] = fam .. "." .. name .. ">" .. k.Value; local s = squads[k.Value]; s.unitArr[#s.unitArr + 1] = self; self.isBeingRallied = false; self.currentUnitRole = 5 end
  return u
end
local sent, ticks, status = {}, 0, { items = { SQJOIN = { state = "off", why = "listed=0" } } }
local S
local function world(noItem)
  C.start("friend", "friend1", {})
  S = C.s
  S.p1 = obj({ commandedSquads = {} }); S.sc = sc; S.eng = obj({ gameSpeed = 4.0, unitArr = {} })
  S.host, S.mine, S.mir = {}, {}, {}
  S.worldT = T - 10; S.worlds = (S.worlds or 0) + 1
  squads, late, joins, sent = {}, {}, {}, {}
  status = { items = noItem and {} or { SQJOIN = { state = "off", why = "listed=0" } } }
  C.patch = C.patch or {}
  C.patch.fn = function() end
  C.patch.send = function(line) sent[#sent + 1] = line; if line == "SQJOIN ON" and status.items.SQJOIN then status.items.SQJOIN.state = "on" end; return true end
  C.patch.tick = function() ticks = ticks + 1 end
  C.patch.status = function() return status end
  C.hold = nil; C.m82sqjoin = nil; C.m82sqRelease = nil; C.m82homeEmpty = nil
end
local function lastSet() for i = #sent, 1, -1 do if sent[i]:find("^SQJOIN SET") then return sent[i] end end end

-- 1 the table
world(); squad(7, 1); squad(32, 1, 3); squad(40, 0); squad(55, 1, 2); squad(66, 1, 0)
S.host[7] = { h = 7, rs = 1, n = 12 }; S.host[32] = { h = 32, rs = 2, n = 5 }; S.host[40] = { h = 40, rs = 0, n = 0 }
S.host[55] = { h = 55, rs = 1, n = 30 }; S.host[66] = { h = 66, rs = 0, n = 9 }
T = T + 0.02; sqTick(S, T)
check(sent[1] == "SQJOIN ON" and lastSet() == "SQJOIN SET 32=5,40=0,7=12", "1 ON, then the table: militia 7 (12) and 40 (home: 0), retinue 32 (5); no mercenaries (55), no bandits (66) (" .. tostring(lastSet()) .. ")")
local n0 = #sent; T = T + 0.1; sqTick(S, T)
check(#sent == n0, "1 the same table 0.1 s later: nothing sent")
T = T + 0.45; sqTick(S, T)
check(#sent == n0 + 1 and lastSet() == "SQJOIN SET 32=5,40=0,7=12", "1 the same table again after 0.5 s (the lease)")
S.host[7].n = 13; T = T + 0.02; sqTick(S, T)
check(lastSet() == "SQJOIN SET 32=5,40=0,7=13", "1 the host's count rises: sent at once")
local on = 0; for _, l in ipairs(sent) do if l == "SQJOIN ON" then on = on + 1 end end
check(on == 1, "1 ON sent once")
-- 2 the switch, a load, no item
C.m82sqjoin = false; T = T + 0.02; sqTick(S, T)
check(sent[#sent] == "SQJOIN OFF", "2 Coop.m82sqjoin = false: OFF")
n0 = #sent; T = T + 1; sqTick(S, T)
check(#sent == n0, "2 off: nothing more sent")
C.m82sqjoin = nil; T = T + 0.02; sqTick(S, T)
check(sent[#sent]:find("^SQJOIN SET") and sent[#sent - 1] == "SQJOIN ON", "2 the switch back: ON and the table")
C.hold = true; T = T + 0.02; sqTick(S, T)
check(sent[#sent] == "SQJOIN OFF", "2 a load (hold): OFF")
world(true); squad(7, 1); S.host[7] = { h = 7, rs = 1, n = 12 }
T = T + 0.02; sqTick(S, T); T = T + 1; sqTick(S, T)
check(#sent == 0, "2 a native piece without SQJOIN: nothing sent")
-- 3 the release
world(); squad(7, 1, 1, 4); S.host[7] = { h = 7, rs = 1, n = 6 }
S.hostToks = { [7] = { ["3.Ulrich"] = true, ["5.Peter"] = true, ["8.Hans"] = true } }
late = { man(3, "Ulrich", 7, 30), man(4, "Otto", 7, 31), man(5, "Peter", 7, 32), man(8, "Hans", 7, 33), man(9, "Jorg", 9, 34) }
T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 2 and joins[1] == "3.Ulrich>7" and joins[2] == "5.Peter>7", "3 here 4, the host 6: the two named men held here join (by unit id), not the unnamed Otto, not Hans (the count) (" .. table.concat(joins, " ") .. ")")
T = T + 0.06; sqRelease(S, T)
check(#joins == 2, "3 here 6 = the host's 6: nothing more")
S.host[7].n = 7; T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 3 and joins[3] == "8.Hans>7", "3 the host 7: Hans joins (" .. tostring(joins[3]) .. ")")
S.host[7].n = 9; late[2].isBeingRallied = true; T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 3, "3 the host 9 but only the unnamed Otto held: nobody joins")
world(); squad(7, 1, 1, 2); S.host[7] = { h = 7, rs = 1, n = 5, eng = true }; S.hostToks = { [7] = { ["3.Ulrich"] = true } }; late = { man(3, "Ulrich", 7, 30) }
T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 0, "3 the host's unit in a fight: nobody joins")
S.host[7].eng = nil; C.m82sqRelease = false; T = T + 0.06; sqRelease(S, T)
check(#joins == 0, "3 Coop.m82sqRelease = false: nobody joins")
C.m82sqRelease = nil; T = T + 0.06; sqRelease(S, T)
check(#joins == 1, "3 switch back: Ulrich joins")
-- 4 the retinue
world(); squad(32, 1, 3, 3); S.host[32] = { h = 32, rs = 1, n = 5 }
S.eng.unitArr = { man(-1, "Jorg", 32, 52), man(-1, "Endres", 32, 51), man(-1, "Hanns", 32, 50), man(-1, "Other", 7, 49) }
S.eng.unitArr[3].isBeingRallied = false
T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 2 and joins[1] == "-1.Endres>32" and joins[2] == "-1.Jorg>32", "4 retinue here 3, the host 5: its two men being rallied join by unit id (" .. table.concat(joins, " ") .. ")")
-- 6 a man still walking to his kit (animMode 0, "work") is the names step's: not taken
world(); squad(7, 1, 1, 2); S.host[7] = { h = 7, rs = 1, n = 5 }; S.hostToks = { [7] = { ["3.Ulrich"] = true, ["5.Peter"] = true } }
late = { man(3, "Ulrich", 7, 30), man(5, "Peter", 7, 31) }; late[1].animMode = 0
T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 1 and joins[1] == "5.Peter>7", "6 Ulrich still walking to his kit (work, 0): left to the names step; Peter (held, his kit on) joins (" .. table.concat(joins, " ") .. ")")
-- 7 the player's own call-up made here: the host named its men after his order; a named man still walking to his kit
--   joins too (held men first) and is armed at once (armLate); not before the host's names came after his order
-- (task 82n) with the join step off (Coop.m82joinStep = false, or a unit it handed back): with it on, the step rules his
-- own militia and SQJOIN's table carries 0 for it (tests/lane82/t_join82.lua)
world(); local s9 = squad(9, 1, 1, 1); S.host[9] = { h = 9, rs = 1, n = 3 }; S.mine[9] = true; C.m82joinStep = false
s9.unitArr[1].animMode = 1; s9.unitArr[1].def = 4; s9.unitArr[1].meleeTraining = 1; s9.unitArr[1].currentAnimset = { ToString = function() return "combat" end }
s9.unitArr[1].GetEquippedID = function(self, q) return q end
local armed = {}
C.men = C.men or {}; local armWas = C.men.armLate; C.men.armLate = function(S2, u) armed[#armed + 1] = u.DisplayName:ToString(); return true, 3, "armed" end
S.hostToks = { [9] = { ["3.Ulrich"] = true, ["5.Peter"] = true } }; S.localOrderT = { [9] = T - 0.5 }; S.hostTokT = { [9] = T - 1.0 }
late = { man(3, "Ulrich", 9, 30), man(5, "Peter", 9, 31) }; late[1].animMode = 0
T = T + 0.02; sqTick(S, T); T = T + 0.06; sqRelease(S, T)
check(#joins == 1 and joins[1] == "5.Peter>9", "7 the host's names came before his order: only the held Peter joins (" .. table.concat(joins, " ") .. ")")
S.hostTokT[9] = T; T = T + 0.06; sqRelease(S, T)
check(#joins == 2 and joins[2] == "3.Ulrich>9" and #armed == 1 and armed[1] == "Ulrich", "7 the host's names after his order: the walking Ulrich joins and is armed at once (" .. table.concat(joins, " ") .. "; armed " .. table.concat(armed, ",") .. ")")
C.men.armLate = armWas; C.m82joinStep = nil
-- 8 the tick's ready-state step for the player's own call-up made here, its echo still waited for: the host's unit
--   ready (2), this copy's rallying (1): set ready in the tick
world(); squad(9, 1, 1, 6); S.host[9] = { h = 9, rs = 2, n = 6 }; S.mine[9] = true; S.mir[9] = {}
S.localOrderT = { [9] = T - 0.4 }; S.rsEcho = { [9] = { out = true, t = T - 0.4 } }
local rsets = {}; C.patch.rallySet = function(h, a, b) rsets[#rsets + 1] = h .. ":" .. a .. ">" .. b; squads[h].rallyingStatus = b; return true, "set" end
T = T + 0.02; ((C.mil82 or {}).rsTick or function() end)(S, T)
check(#rsets == 1 and rsets[1] == "9:1>2", "8 own call-up, echo pending, the host's unit ready: set ready in the tick (" .. table.concat(rsets, " ") .. ")")
S.localOrderT[9] = T - 13; squads[9].rallyingStatus = 1; T = T + 0.3; ((C.mil82 or {}).rsTick or function() end)(S, T)
check(#rsets == 1, "8 13 s after his order: left to the mirror")
-- 5 the empty unit's send-home
world(); local s7 = squad(7, 2, 1, 0); S.host[7] = { h = 7, rs = 0, n = 0 }; S.mir[7] = {}
T = T + 0.02; sqTick(S, T)
C.m82batch = false; T = T + 0.1; pcall(mirror, S.host[7])
check((s7.disbanded or 0) == 1, "5 up here with no man, home on the host, SQJOIN on: sent home (" .. tostring(s7.disbanded) .. ")")
world(); s7 = squad(7, 2, 1, 0); S.host[7] = { h = 7, rs = 0, n = 0 }; S.mir[7] = {}
C.m82sqjoin = false; T = T + 0.02; sqTick(S, T)
T = T + 0.1; pcall(mirror, S.host[7])
check((s7.disbanded or 0) == 0, "5 SQJOIN off: an empty unit is left as before")
C.m82batch = nil; C.m82sqjoin = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
