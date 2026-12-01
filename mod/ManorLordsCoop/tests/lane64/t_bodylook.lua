-- Desk test (lane 64, task 64f, item 1): THE DEATHS OF ONE HOST FRAME GO OUT IN ITS TICK (the core's part). Runs
-- WITHOUT the game (Lua 5.1 or 5.4):
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_bodylook.lua <an empty folder>
-- It loads the real coop.lua (lane 83's harness of t_sqhold); squads, men, regions and their body lists, the clock and
-- the line file are the test's own. Forced l64dk1 (int34): two men of two squads dead in one host frame came to the
-- friend 0.12 s apart (case G), and a villager and an animal of one frame 0.22 s apart (case E: a body count the host
-- never had). The host looked at a squad every tick only while it had moved or fought in the last 3 s, at every other
-- one twice a second; now the tick in which the host's bodies changed looks at every squad (coop.lua bodyLook).
-- Cases (* fail with int34's coop.lua):
--   1  the body look: no change at its first look, none while the lists stand
--   2  a body more in a region: changed (S.bodyT is this tick)
--   3  one body taken away and one more in one frame (the same count): changed (the newest body is another)
--   4  a new world: its first look says nothing
--   5* two squads standing (not looked at every tick), a man of each dead in one frame, the tick 0.02 s after the last
--      look: both death lines (D) in this tick
--   6* one squad moving ("hot", looked at every tick) and one standing, a man of each dead in one frame: both D lines in
--      the tick of the deaths (int34: only the moving squad's; the other's at the next full pass, up to 0.5 s later)
--   7  the switch Coop.m64bodyTick = false: as before (case 6: only the moving squad's line in that tick)
--   8  lane 83's squad hold: a new squad first seen at a full pass is not announced by a body tick one tick later
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane64/[^/]*$") or ".") .. "/Scripts/"
if rawget(_G, "BODY_SCRIPTS") then scripts = BODY_SCRIPTS end
local dir = (arg and arg[1]) or rawget(_G, "ARG1")
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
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

dofile(scripts .. "coop.lua")
local C = _G.Coop
C.start("host", "host", { "friend1" })
local S = C.s
local bodyLook, step = rawget(C, "bodyLookFn"), rawget(C, "hostSnapStepFn")
local snap = rawget(C, "hostSnapshotFn")
if not step then print("   (no hostSnapStepFn: the core of before; its squad look is driven as its tick did)") end

-- the made-up world (t_sqhold's)
local nextA = 0x7000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function vec(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local rival = obj({ commandedSquads = {}, isBandit = false }); rival.getPawnSetupIndex = function() return 1 end
local function region(tag) local r = obj({ corpses = {} }); r.regionUniqueTag = { ToString = function() return tag end }; return r end
local wald, hof = region("wald"), region("hof")
local eng = obj({ unitArr = {}, gameSpeed = 1.0, regions = { wald, hof } })
local squads = {}
local uid = 1000
local function man() uid = uid + 1; return obj({ UniqueID = uid, dead = false, DisplayName = { ToString = function() return "" end }, workerFamilyID = 0, realPos = vec(100, 200, 0), dir = vec(1, 0, 0), realSpeed = 0, sprintMode = false, currentRegion = wald }) end
local function squad(h, owner, typ, n)
  local men = {}; for i = 1, n do men[i] = man(); eng.unitArr[#eng.unitArr + 1] = men[i] end
  squads[h] = { unitType = { ToString = function() return typ end }, ownerPawn = owner, unitArr = men, Control = 0, targetSquad = { Value = 0 },
                TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0, activeSkills = {}, WeightedCenter = vec(100, 200),
                isEngaged = false, rallyingStatus = 0, squadType = 2 }
  owner.commandedSquads[#owner.commandedSquads + 1] = { Value = h }
  return squads[h]
end
-- the game's death of the n-th man of squad h: out of the squad, dead, his body last in the region's list
local function die(h, n)
  local s = squads[h]; local u = table.remove(s.unitArr, n)
  u.dead = true; wald.corpses[#wald.corpses + 1] = u
  return u
end
local sc = obj({})
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
S.p1 = lord; S.sc = sc; S.eng = eng
S.pawns = { lord, rival }; S.pawnsT = 1e9
local out = {}
S.out = { write = function(_, t) out[#out + 1] = (t:gsub("^%d+ [%d%.]+ ", ""):gsub("\n$", "")) end, flush = function() end, close = function() end }
local function dlines(from) local d = {}; for i = from, #out do local h = out[i]:match("^D (%d+) ") if h then d[#d + 1] = tonumber(h) end end; table.sort(d); return table.concat(d, ",") end

-- one tick of the host's squad look at T + dt (the core's own step; a core of before: its tick's rule, by hand)
local function tick(dt)
  T = T + dt; S.pawnsT = 1e9
  local from = #out + 1
  if step then step(S, T)
  elseif T - (S.tFast or 0) >= 0.05 then S.tFast = T; local full = T - S.tSnap >= 0.5; if full then S.tSnap = T end; snap(full) end
  return from
end

-- 1-4: the body look itself
if bodyLook then
  S.bodySig = nil; S.bodyRegs = nil
  check(bodyLook(S, T) == false and bodyLook(S, T + 0.01) == false, "1  no change at the first look, none while the body lists stand")
  local u = man(); u.dead = true; wald.corpses[1] = u; T = T + 0.02
  check(bodyLook(S, T) == true and S.bodyT == T, "2  a body more in a region: changed, S.bodyT is this tick")
  local v = man(); v.dead = true; wald.corpses[1] = v; T = T + 0.02     -- the one taken away, another dead: one body still
  check(bodyLook(S, T) == true, "3  a body taken away and one more in one frame (the count the same): changed")
  S.worlds = (S.worlds or 0) + 1; local x = man(); x.dead = true; wald.corpses[2] = x; T = T + 0.02
  check(bodyLook(S, T) == false, "4  a new world: its first look says nothing")
  wald.corpses = {}; T = T + 0.02; bodyLook(S, T)
else
  check(false, "1-4  the body look (Coop.bodyLookFn) is not in this core")
end

-- the squads: the world's first pass takes them in silence
squad(200, rival, "mercenary_infantry", 6); squad(201, rival, "Brigands", 6)
S.sq = {}; S.sqNew = nil; S.baseDone = false; S.tSnap = 0; S.tFast = 0
tick(0.5)
tick(4.0)                                   -- a full pass 4 s later: both squads still, none of them "hot" any more
check(S.sq[200] and S.sq[201] and (T - (S.sq[200].hot or 0)) > 3 and (T - (S.sq[201].hot or 0)) > 3, "setup: two squads standing, neither looked at every tick")

-- 5: both standing, a man of each dead in one frame; the tick 0.02 s after the last look
die(200, 2); die(201, 3)
local f5 = tick(0.02)
check(dlines(f5) == "200,201", "5  both standing, a man of each dead in one frame: both D lines in the tick of the deaths (lines: " .. dlines(f5) .. ")")
check(step == nil or (out[f5] == "UB" and dlines(f5 + 1) == "200,201"), "5  the tick begins with UB, before its death lines (a friend holds them until the UE the core sends after the modules)")
local function cool() for _ = 1, 8 do tick(0.5) end end          -- 4 s of full passes: a squad changed 3 s ago is no longer hot
cool()

-- 6: one moving (hot), one standing; deaths in one frame; the tick at 0.06 s (the every-tick look is due, the full is not)
squads[200].TargetLocation = vec(500, 0, 0); tick(0.5)             -- 200 moves: the full pass sees it, hot from now
check(S.sq[200].hot == T and T - (S.sq[201].hot or 0) > 3, "setup: squad 200 moving (looked at every tick), 201 standing (not)")
die(200, 1); die(201, 1)
local f6 = tick(0.06)
check(dlines(f6) == "200,201", "6  one moving, one standing, a man of each dead in one frame: both D lines in that tick (lines: " .. dlines(f6) .. ")")
cool()

-- 7: the switch off: as before
C.m64bodyTick = false
squads[200].TargetLocation = vec(900, 0, 0); tick(0.5)
die(200, 1); die(201, 1)
local f7 = tick(0.06)
check(dlines(f7) == "200", "7  Coop.m64bodyTick = false: as before, only the moving squad's line in that tick (lines: " .. dlines(f7) .. ")")
local ub7 = false; for i = f7, #out do if out[i] == "UB" then ub7 = true end end
check(not ub7, "7  ... and no UB")
local f7b = tick(0.5)
check(dlines(f7b) == "201", "7  ... and the standing squad's at the next full pass (lines: " .. dlines(f7b) .. ")")
C.m64bodyTick = nil
cool()
-- 8: lane 83's squad hold (round 19) with the body tick's full pass: a new squad first seen at a full pass waits 0.4 s
-- (Coop.m83sqStand); a body tick one tick later looks at every squad again, and the new squad still waits (by its age,
-- not by the count of passes); it is announced at the first full pass 0.4 s after it was first seen
squad(300, rival, "Brigands", 18)
local f8a = tick(0.5)
local function nline(from, h) for i = from, #out do if out[i]:match("^N " .. h .. " ") then return true end end; return false end
die(201, 1)
local f8b = tick(0.05)
check(not nline(f8a, 300) and not nline(f8b, 300) and dlines(f8b) == "201" and out[f8b] == "UB", "8  a new squad first seen at a full pass, a death elsewhere one tick later: the body tick's full pass names the death and does not announce the new squad (it waits by its age)")
local f8c = tick(0.5)
check(nline(f8c, 300), "8  ... it is announced at the next full pass, 0.55 s after it was first seen")

print(string.format("t_bodylook: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_bodylook: " .. fail .. " failed") end
