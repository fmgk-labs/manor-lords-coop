-- Desk test of the EXACT test for the removal of a squad that does NOT flee, on a friend (lane 82, task 82u; coop.lua
-- removeSafe, removeTick, C.m82fn.airAny, C.m82fn.rmAirTick). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_rmair82u.lua <an empty folder>
-- The real coop.lua; squads, men, the projectile list and the clock are the test's own (t_air82t.lua's set-up).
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
local function shot(u, typ) proj[#proj + 1] = { Type = typ or 0, hasHit = false, shooter = u }; return proj[#proj] end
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
local function tick() T = T + 0.05; acc = acc + 0.05; S_pawnsKeep(); if acc >= 0.4999 then acc = 0; C.removeTickFn(T) end; C.m82fn.rmFledTick(C.s, T); C.m82fn.rmAirTick(C.s, T) end
local function run(seconds) for _ = 1, math.floor(seconds / 0.05 + 0.5) do tick() end end
local function gone(h, limit)
  local t0 = T
  C.removeSafe(h, "gone on the host")
  for _ = 1, math.floor((limit or 12) / 0.05) do if removed[h] then break end; tick() end
  return removed[h] and (removed[h] - t0) or nil
end
local function near(d, a, b) return d ~= nil and d >= a - 1e-6 and d <= b + 1e-6 end

-- 1. a squad in a melee, nothing of it in the air, nobody shooting: at the host's word, no halt
T = T + 20; world(); acc = 0; clearShots(); s = squad(41, 8, { engaged = true }); run(6)
for i = 1, 8 do s.unitArr[i].Tasks = { { Type = 24 } } end
d = gone(41)
check(near(d, 0, 0.051) and not halted[41], "in a melee, nothing in the air: removed " .. tostring(d) .. " s after the word, not halted (was the halt and 4 s)")
check(C.s.stats.removedAirNow == 1, "counted as removed at the word by the exact test")

-- 2. archers in a volley (the halt does not end their volley task: run rn82c1): arrows and shooting tasks do not hold it
T = T + 20; world(); acc = 0; clearShots(); s = squad(42, 8, {}); run(6)
for i = 1, 3 do s.unitArr[i].Tasks = { { Type = 37 } } end
shot(s.unitArr[1]); shot(s.unitArr[2])
d = gone(42)
check(near(d, 0, 0.051) and not halted[42], "arrows in the air and men on the volley task: removed " .. tostring(d) .. " s after the word, not halted")
-- 2b. a torch of it in the air and a man on the torch task: halted, it waits for both, and only for them
T = T + 20; world(); acc = 0; clearShots(); s = squad(52, 8, {}); run(6)
s.unitArr[3].Tasks = { { Type = 51 } }
local a1 = shot(s.unitArr[1], 1); shot(s.unitArr[2])
C.removeSafe(52, "gone on the host"); local t0 = T; run(0.5)
check(not removed[52] and halted[52] == 1, "a torch in the air and a man on the torch task: halted, it stands")
a1.hasHit = true; run(0.3)
check(not removed[52], "the torch has landed, one man still holds the torch task: it stands")
s.unitArr[3].Tasks = {}; tick()
check(removed[52] and near(removed[52] - t0, 0.8, 0.9), "the task is gone: removed at that tick, its arrow still in the air (" .. tostring(removed[52] and removed[52] - t0) .. " s after the word)")
check(C.s.stats.removedAirWait == 1, "counted as removed after a wait for the air")

-- 3. a torch task in the second place of a man's list counts too
T = T + 20; world(); acc = 0; clearShots(); s = squad(43, 8, {}); run(6)
s.unitArr[5].Tasks = { { Type = 3 }, { Type = 51 } }
C.removeSafe(43, "gone on the host"); run(0.5)
check(not removed[43], "a torch task in the second place of one man's list: it stands")

-- 4. another squad's records and tasks do not hold it
T = T + 20; world(); acc = 0; clearShots(); s = squad(44, 8, {}); local o = squad(91, 4); run(6)
shot(o.unitArr[1], 1); o.unitArr[2].Tasks = { { Type = 51 } }
d = gone(44)
check(near(d, 0, 0.051), "another squad's torch and torch task: removed " .. tostring(d) .. " s after the word")

-- 5. a torch frozen in the air by a pause: the wall-clock 4 s no longer remove the squad
T = T + 20; world(); acc = 0; clearShots(); s = squad(45, 8, {}); run(6)
local tq = shot(s.unitArr[1], 1)
C.removeSafe(45, "gone on the host"); t0 = T; run(7)
check(not removed[45], "a torch of it in the air for 7 s (a pause): it stands (the 4 s removed it before)")
check(C.s.stats.rmHeldAir == 1 and (C.s.stats.calmKilled or 0) == 0, "held once, no man let die")
tq.hasHit = true; tick()
check(removed[45] ~= nil, "the torch has landed: removed at that tick")

-- 6. a man who never leaves the torch task: the 4 s rule is the bound
T = T + 20; world(); acc = 0; clearShots(); s = squad(46, 8, {}); run(6)
s.unitArr[1].Tasks = { { Type = 51 } }
d = gone(46)
check(near(d, 4.0, 4.6), "a torch task that never ends, no torch in the air: removed by the 4 s rule (" .. tostring(d) .. " s)")

-- 7. the list cannot be read: the rule of before
T = T + 20; world(); acc = 0; clearShots(); pmOK = false; C.s.m82pm = nil; s = squad(47, 8, {}); run(6)
d = gone(47)
check(near(d, 4.0, 4.6) and halted[47], "no projectile list: the halt and the 4 s (" .. tostring(d) .. " s)")
pmOK = true

-- 8. the switch
T = T + 20; world(); acc = 0; clearShots(); C.m82airAll = false; s = squad(48, 8, {}); run(6)
d = gone(48)
check(near(d, 4.0, 4.6) and halted[48], "Coop.m82airAll = false: the halt and the 4 s (" .. tostring(d) .. " s)")
C.m82airAll = nil

-- 8b. a squad quiet for over 4 s with a torch of it in the air (run rn82t2: the short way removed it and the game crashed)
T = T + 20; world(); acc = 0; clearShots(); s = squad(53, 8, {}); for i = 1, 8 do s.unitArr[i].Tasks = {} end; run(6)
check(C.sqQuiet(53, false) == true, "(the squad counts as quiet for over 4 s)")
local tq2 = shot(s.unitArr[1], 1)
C.removeSafe(53, "gone on the host"); run(1.0)
check(not removed[53], "quiet for over 4 s but a torch of it is in the air: it stands (the short way took it at once)")
tq2.hasHit = true; tick()
check(removed[53] ~= nil, "the torch has landed: removed at that tick")

-- 9. a fleeing squad is 82t's branch, unchanged
T = T + 20; world(); acc = 0; clearShots(); s = squad(49, 8, { engaged = true }); run(6); s.Control = 3; run(0.9)
d = gone(49)
check(near(d, 0, 0.051) and C.s.stats.removedAir == 1, "a fleeing squad: 82t's test, as before (" .. tostring(d) .. " s)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_rmair82u failed") end
