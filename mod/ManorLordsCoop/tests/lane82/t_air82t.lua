-- Desk test of the EXACT test for a fleeing squad's removal on a friend (lane 82, task 82t). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_air82t.lua <an empty folder>
-- The real coop.lua; squads, men, the projectile list and the clock are the test's own (t_rm82s.lua's set-up).
-- What it shows: a fleeing squad gone on the host is removed at the host's word when no record in the air has one of
-- its men as the thrower and every living man holds the flee task alone; else it waits for exactly that; the 4 s of
-- the flight no longer remove a squad with a record in the air (the 4 s after the word stay the bound); an
-- unreadable list or Coop.m82air = false gives the rule of before.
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
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

dofile(scripts .. "coop.lua")
local C = _G.Coop
local live = { IsValid = function() return true end }
local squads, removed, halted = {}, {}, {}
local lord = { IsValid = function() return true end, GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {} }
local rival = { IsValid = function() return true end, GetAddress = function() return 2 end, commandedSquads = {} }
local nextAddr = 1000
local function man(stance, task)
  nextAddr = nextAddr + 16; local a = nextAddr
  return { IsValid = function() return true end, GetAddress = function() return a end, dead = false, fightingStance = stance or false, Tasks = { { Type = 39 } } }
end
local proj = {}                                  -- the game's list: { type, hasHit, shooter }
local pmOK = true
local pm = { IsValid = function() return true end, projArr = proj }
_G.FindFirstOf = function(name) if name == "PMaster" and pmOK then return pm end; return nil end
local function shot(u, typ) proj[#proj + 1] = { type = typ or 0, Type = typ or 0, hasHit = false, shooter = u }; return proj[#proj] end
local function clearShots() for i = #proj, 1, -1 do proj[i] = nil end end
local function squad(h, n, t)
  t = t or {}
  local s = { Control = t.flee and 3 or 0, isEngaged = t.engaged or false, targetSquad = { Value = 0 }, engagedSquads = {}, activeSkills = t.skills or {}, unitArr = {} }
  for i = 1, n do s.unitArr[i] = man(t.stance and i == 1, t.task and i == n) end
  squads[h] = s; rival.commandedSquads[#rival.commandedSquads + 1] = { Value = h }
  return s
end
local sc = { IsValid = function() return true end }
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) return #squads[k.Value].unitArr end
function sc:RequestRemoveSquad(k) removed[k.Value] = T; squads[k.Value] = nil end
function sc:SetSkillActive(k, skill) halted[k.Value] = (halted[k.Value] or 0) + 1 end

local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lord; S.sc = sc; S.eng = { IsValid = function() return true end, gameSpeed = 1.0 }
  S.pawns = { lord, rival }; S.pawnsT = 1e9
  squads, removed, halted = {}, {}, {}; rival.commandedSquads = {}; lord.bIsPlayerPaused = false
  return S
end
function S_pawnsKeep() C.s.pawnsT = T end


local acc = 0
local function tick() T = T + 0.05; acc = acc + 0.05; S_pawnsKeep(); if acc >= 0.4999 then acc = 0; C.removeTickFn(T) end; C.m82fn.rmFledTick(C.s, T) end
local function run(seconds) for _ = 1, math.floor(seconds / 0.05 + 0.5) do tick() end end
local function gone(h, limit)
  local t0 = T
  C.removeSafe(h, "gone on the host")
  for _ = 1, math.floor((limit or 12) / 0.05) do if removed[h] then break end; tick() end
  return removed[h] and (removed[h] - t0) or nil
end
local function near(d, a, b) return d ~= nil and d >= a - 1e-6 and d <= b + 1e-6 end
local s, d

-- 1. idle before its rout, the host ends it 0.9 s after the rout: at the word (was 3.1 s after it)
T = T + 20; world(); acc = 0; clearShots(); s = squad(31, 8, { engaged = true }); run(6); s.Control = 3; run(0.9)
d = gone(31)
check(near(d, 0, 0.051) and not halted[31], "a flight of 0.9 s, nothing in the air: removed " .. tostring(d) .. " s after the word (was 3.1 s)")
check(C.s.stats.removedAir == 1, "counted as removed by the exact test")

-- 2. it shot just before its rout: it waits for its own arrows, and only for them
T = T + 20; world(); acc = 0; clearShots(); s = squad(32, 8, { engaged = true }); run(6)
local a1 = shot(s.unitArr[1]); local a2 = shot(s.unitArr[2], 1); s.Control = 3; run(0.9)
C.removeSafe(32, "gone on the host"); local t0 = T; run(0.6)
check(not removed[32], "an arrow and a torch of its men in the air: it stands 0.6 s after the word")
a1.hasHit = true; run(0.3)
check(not removed[32], "the arrow has hit, the torch has not: it still stands")
a2.hasHit = true; tick()
check(removed[32] and near(removed[32] - t0, 0.9, 1.0), "the torch has landed: removed at that tick (" .. tostring(removed[32] and removed[32] - t0) .. " s after the word)")

-- 3. records of other squads' men do not hold it
T = T + 20; world(); acc = 0; clearShots(); s = squad(33, 8, { engaged = true }); local o = squad(90, 4); run(6)
shot(o.unitArr[1]); shot(o.unitArr[2], 1); s.Control = 3; run(0.9)
d = gone(33)
check(near(d, 0, 0.051), "another squad's arrow and torch in the air: removed " .. tostring(d) .. " s after the word")

-- 4. a man not yet on the flee task (the rout's first step has not run for him): it waits for him
T = T + 20; world(); acc = 0; clearShots(); s = squad(34, 8, { engaged = true }); run(6); s.Control = 3
s.unitArr[3].Tasks = { { Type = 51 } }; run(0.9)
C.removeSafe(34, "gone on the host"); t0 = T; run(0.5)
check(not removed[34], "a man still holds a torch task: it stands")
s.unitArr[3].Tasks = { { Type = 39 } }; tick()
check(removed[34] ~= nil, "he has the flee task: removed at that tick")
-- a man with two tasks, the flee task first: not the flee task alone
T = T + 20; world(); acc = 0; clearShots(); s = squad(35, 8, { engaged = true }); run(6); s.Control = 3
s.unitArr[3].Tasks = { { Type = 39 }, { Type = 51 } }; run(0.9)
d = gone(35)
check(near(d, 3.0, 3.25), "a man with a second task: never by the exact test; the 4 s of the flight take it (" .. tostring(d) .. " s after the word)")
-- a dead man's task does not count
T = T + 20; world(); acc = 0; clearShots(); s = squad(36, 8, { engaged = true }); run(6); s.Control = 3
s.unitArr[3].Tasks = { { Type = 51 } }; s.unitArr[3].dead = true; run(0.9)
d = gone(36)
check(near(d, 0, 0.051), "a dead man's old task does not hold it (" .. tostring(d) .. " s)")

-- 5. a record in the air past the flight's 4 s: the flight's 4 s no longer remove it; the 4 s after the word do
T = T + 20; world(); acc = 0; clearShots(); s = squad(37, 8, { engaged = true }); run(6)
local a3 = shot(s.unitArr[1], 1); s.Control = 3; run(2.5)
C.removeSafe(37, "gone on the host"); t0 = T; run(3.0)
check(not removed[37], "a torch of it still in the air 5.5 s after the rout: not removed by the flight's 4 s (was removed 1.5 s after the word)")
-- (task 82u) the 4 s after the word no longer take a squad whose TORCH is in the air (a pause freezes it there);
-- with Coop.m82airAll = false they do, as 82t built it
for _ = 1, 60 do if removed[37] then break end; tick() end
check(not removed[37], "task 82u: 6 s after the word its torch is still in the air: it stands (the 4 s took it before)")
a3.hasHit = true; tick(); tick()
check(removed[37] ~= nil, "the torch has landed: removed")
T = T + 20; world(); acc = 0; clearShots(); C.m82airAll = false; s = squad(37, 8, { engaged = true }); run(6)
a3 = shot(s.unitArr[1], 1); s.Control = 3; run(2.5)
C.removeSafe(37, "gone on the host"); t0 = T
for _ = 1, 120 do if removed[37] then break end; tick() end
check(removed[37] and near(removed[37] - t0, 4.0, 4.5), "Coop.m82airAll = false: the 4 s after the word of before take it (" .. tostring(removed[37] and removed[37] - t0) .. " s)")
C.m82airAll = nil

-- 6. the list cannot be read: the rule of before
T = T + 20; world(); acc = 0; clearShots(); pmOK = false; s = squad(38, 8, { engaged = true }); run(6); s.Control = 3; run(0.9)
d = gone(38); pmOK = true
check(near(d, 3.0, 3.25), "no projectile manager: 4 s of flight, as before (" .. tostring(d) .. " s after the word)")
T = T + 20; world(); acc = 0; clearShots(); s = squad(39, 8, { engaged = true }); run(6); s.Control = 3; run(0.9)
proj[1] = { type = 0, hasHit = false, shooter = { GetAddress = function() error("a dead pointer") end } }
d = gone(39)
check(near(d, 3.0, 3.25), "a record that cannot be read: 4 s of flight, as before (" .. tostring(d) .. " s)")

-- 7. the switch
T = T + 20; world(); acc = 0; clearShots(); s = squad(40, 8, { engaged = true }); run(6); s.Control = 3; run(0.9); C.m82air = false
d = gone(40); C.m82air = nil
check(near(d, 3.0, 3.25), "Coop.m82air = false: 4 s of flight, as before (" .. tostring(d) .. " s)")

-- 8. a record with no thrower (the game's own null) and one that has hit are passed over
T = T + 20; world(); acc = 0; clearShots(); s = squad(41, 8, { engaged = true }); run(6); s.Control = 3; run(0.9)
proj[1] = { type = 1, hasHit = false, shooter = nil }; proj[2] = { type = 1, hasHit = true, shooter = s.unitArr[1] }
d = gone(41)
check(near(d, 0, 0.051), "a record without a thrower and a landed torch of its own: removed at the word (" .. tostring(d) .. " s)")

-- 9. a squad that is not fleeing is not touched by 82t's test (task 82u gave it its own: t_rmair82u.lua; off here)
T = T + 20; world(); acc = 0; clearShots(); C.m82airAll = false; s = squad(42, 8); run(1)
d = gone(42); C.m82airAll = nil
check(d ~= nil and d >= 4.0 and (halted[42] or 0) >= 1, "a squad seen for 1 s that does not flee: halted, the 4 s rule (" .. tostring(d) .. " s)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_air82t failed") end
