-- Desk test of a FLEEING squad's removal on a friend (lane 82, task 82s). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_rm82s.lua <an empty folder>
-- The real coop.lua; squads, men, the lord and the clock are the test's own (lane 76's t_remove.lua set-up).
-- What it shows: a fleeing squad gone on the host is removed when its flight is 4 s of running game old, counted
-- every tick, not 4 s after the host's word; paused seconds do not count; the 4 s after the word stay the upper
-- bound; a squad that stops fleeing takes the 4 s rule; Coop.m82rmFled = false gives the rule of before.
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
local function man(stance, task) return { IsValid = function() return true end, dead = false, fightingStance = stance or false, Tasks = task and { { type = 51 } } or {} } end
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

T = T + 20; world(); acc = 0; s = squad(31, 8, { engaged = true }); run(6); s.Control = 3; run(2.5)
d = gone(31)
check(near(d, 1.4, 1.65) and not halted[31], "fought, fled 2.5 s before the word: removed " .. tostring(d) .. " s after it (was 4 s), never halted")
check(C.s.stats.removedFled == 1, "counted as a fled removal")

T = T + 20; world(); acc = 0; s = squad(32, 8, { engaged = true }); run(6); s.Control = 3; run(1)
d = gone(32)
check(near(d, 2.9, 3.15), "fled 1 s before the word: removed " .. tostring(d) .. " s after it (4 s of flight; the flight's start is noted within 0.1 s)")

T = T + 20; world(); acc = 0; s = squad(33, 8, { engaged = true }); run(6.2); s.Control = 3
d = gone(33)
check(near(d, 3.9, 4.05), "the flight not noted yet at the word: counted from the word (" .. tostring(d) .. " s), never over the 4 s of before")

T = T + 20; world(); acc = 0; s = squad(34, 8, { engaged = true }); run(6); s.Control = 3; run(2.5)
C.removeSafe(34, "gone on the host"); local t0 = T
lord.bIsPlayerPaused = true; C.s.eng.gameSpeed = 0; run(3.0)
check(not removed[34], "paused right after the word: 3 s of pause count nothing (its arrows hang in the air)")
run(1.5)
check(removed[34] and near(removed[34] - t0, 4.0, 4.5), "the pause goes on: the 4 s after the word of before take it (" .. tostring(removed[34] and removed[34] - t0) .. " s)")
lord.bIsPlayerPaused = false

T = T + 20; world(); acc = 0; s = squad(35, 8, { engaged = true }); run(6); s.Control = 3; run(2.5)
C.removeSafe(35, "gone on the host"); t0 = T; run(0.5); s.Control = 0; s.isEngaged = false; run(0.2)
check(not removed[35] and C.s.rmQ[35] and C.s.rmQ[35].fledLeft == nil, "it stops fleeing after the word: back to the 4 s rule")
for _ = 1, 400 do if removed[35] then break end; tick() end
check(removed[35] and removed[35] - t0 >= 4.0, "and removed by it (" .. tostring(removed[35] and removed[35] - t0) .. " s)")

T = T + 20; world(); acc = 0; s = squad(36, 8, { engaged = true }); run(6); s.Control = 3; run(2.5); C.m82rmFled = false
d = gone(36); C.m82rmFled = nil
check(near(d, 4.0, 4.5), "Coop.m82rmFled = false: 4 s after the word, as before (" .. tostring(d) .. " s)")

T = T + 20; world(); acc = 0; squad(90, 4); run(1); s = squad(37, 8, { flee = true, engaged = true }); run(2.5)
d = gone(37)
check(near(d, 1.4, 1.65), "a squad first seen 2.5 s ago, fleeing all that time: removed " .. tostring(d) .. " s after the word (was 4 s: the young way is closed to a fleeing squad)")

T = T + 20; world(); acc = 0; s = squad(38, 8, { flee = true, engaged = true }); run(6)
d = gone(38)
check(d == 0, "fled for 6 s: at the word, as before (" .. tostring(d) .. " s)")

T = T + 20; world(); acc = 0; squad(90, 4); run(1); s = squad(40, 8, { flee = true, engaged = true }); run(4.2)
d = gone(40)
check(near(d, 0, 0.11), "seen and fleeing for 4.2 s (under the 4.5 s of the watch): removed at the next tick (" .. tostring(d) .. " s; was 4 s)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_rm82s failed") end
