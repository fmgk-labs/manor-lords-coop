-- Desk test of the friend's speed rule (lane 64, task 64g; coop.lua speedWatch, C.speedWatchFn). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_speeddrop.lua <an empty folder>
-- The lead's choice (b) after session l64f3: a friend never sends a DROP of its own game's speed (a pause of a running
-- copy, or a lower speed than the host's) that no speed control of the player marked (SPEED_MINE) and no known cause of
-- the game explains: it only logs it, and the host's next state line puts the copy back. The player's own press still
-- goes; a rise and an un-pause with no mark go as before. Coop.m64speedDrop = false: a drop is sent as before (int37).
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane64/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or ARG1
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout); local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
end
local T = 1000.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
local GS = { dil = 1.0, IsValid = function() return true end }
function GS:SetGlobalTimeDilation(_, d) self.dil = d end
function GS:GetGlobalTimeDilation() return self.dil end
function GS:IsGamePaused() return false end
function GS:SetGamePaused() end
_G.StaticFindObject = function() return GS end
_G.FindFirstOf = function() return { IsValid = function() return false end } end
_G.FindAllOf = function() return {} end
_G.Coop = nil
dofile(scripts .. "coop.lua")
local C = _G.Coop
check(type(C.speedWatchFn) == "function", "the speed rule is reachable on its own (C.speedWatchFn)")
if type(C.speedWatchFn) ~= "function" then print(string.format("%d passed, %d failed", pass, fail)); os.exit(1) end
C.start("friend", "friend1", {})
local S = C.s
-- the game: a speed and a pause flag (isPaused: the flag and speed 0, as the game's pauseGame leaves them)
local G = { speed = 8.0 }
local p1 = { IsValid = function() return true end, GetAddress = function() return 1 end, bIsPlayerPaused = false,
             followMode = false, cinematicMode = false, log = {}, commandedSquads = {} }
function p1:pauseGame() self.bIsPlayerPaused = true; G.saved = G.speed; G.speed = 0 end
function p1:unPauseGame() self.bIsPlayerPaused = false; G.speed = G.saved or 4.0 end
S.p1 = p1; S.GS = GS
S.eng = setmetatable({ IsValid = function() return true end, TemporalComponent = { getTotalDaysAndHours = function() return 300.0 end } },
  { __index = function(_, k) if k == "gameSpeed" then return G.speed end end })
function S.eng:setGameSpeed(v) G.speed = v end
S.stats = S.stats or {}
local function orders()
  local f = io.open(dir .. "friend1.txt", "rb"); if not f then return {} end
  local t = {}; for line in f:read("a"):gmatch("[^\n]+") do local o = line:match(" (O SPEED [%d.]+ %d)$"); if o then t[#t + 1] = o end end
  f:close(); return t
end
-- an agreed state: the host and this copy at `hs` (paused or not); then the game changes this copy and the rule looks
local function agreed(hs, paused)
  G.speed = paused and 0 or hs; G.saved = hs; p1.bIsPlayerPaused = paused and true or false
  S.setPaused = paused and true or false; S.setSpeed = hs; S.hostSpeed = hs; S.agree = true; S.speedHold = 0
  S.worldT = T - 100; S.modSquadT = nil; S.modQuestT = nil; S.spMineT = nil; S.spGameT = nil; S.spotT = nil; S.tSpGame = nil
  T = T + 2.0
end
local function step() T = T + 0.05; C.speedWatchFn(S, T) end

-- 1. the case of l64f3 (306 s of s8): the friend's game drops 8 -> 1 by itself, no mark, no known cause
agreed(8.0, false)
local n0, k0 = #orders(), S.stats.speedDropKept or 0
G.speed = 1.0; step()
check(#orders() == n0 and (S.stats.speedDropKept or 0) == k0 + 1 and S.agree == false,
  "an unexplained drop 8 -> 1: not sent, counted, the copy no longer agreed (" .. #orders() - n0 .. " order(s))")
step()
check(#orders() == n0 and (S.stats.speedDropKept or 0) == k0 + 1, "the next look sends nothing and counts nothing again")
-- the host's next state line puts this copy back (the friend's own S line handler)
do
  local f = io.open(dir .. "host.txt", "ab"); f:write(string.format("9101 %.3f S 8.00 0 %.6f - F", C.api.now(), 300.01) .. string.char(10)); f:close()
  S.heard = S.heard or {}; S.heard["host"] = T; S.cfg.followSpeed = true
  local ok, e = pcall(function() C.friendInboxFn() end)
  check(ok and math.abs(G.speed - 8.0) < 0.01, "the host's next state line puts this copy back to 8 (" .. tostring(e) .. ", now " .. tostring(G.speed) .. ")")
  step()
  check(S.agree == true and #orders() == n0, "then the copy agrees again, and still no order")
end
-- 2. a drop 8 -> 4, no mark
agreed(8.0, false); n0 = #orders(); G.speed = 4.0; step()
check(#orders() == n0 and S.agree == false, "an unexplained drop 8 -> 4: not sent")
-- 3. a pause of a running copy, no mark
agreed(4.0, false); n0 = #orders(); p1.bIsPlayerPaused = true; G.speed = 0; step()
check(#orders() == n0 and S.agree == false, "an unexplained pause of a running copy: not sent")
-- 4. the player's own speed 1 press (SPEED_MINE ran 0.2 s ago): sent
agreed(8.0, false); n0 = #orders(); S.spMineT = T - 0.2; G.speed = 1.0; step()
local o = orders()
check(#o == n0 + 1 and o[#o] == "O SPEED 1.00 0" and S.speedHold > T, "the player's own speed 1 press: sent (" .. tostring(o[#o]) .. ")")
-- 5. the player's own pause press: sent, with the host's speed
agreed(4.0, false); n0 = #orders(); S.spMineT = T - 0.1; p1.bIsPlayerPaused = true; G.speed = 0; step()
o = orders()
check(#o == n0 + 1 and o[#o] == "O SPEED 4.00 1", "the player's own pause: sent (" .. tostring(o[#o]) .. ")")
-- 6. a rise 4 -> 8 with no mark: sent as before (not a drop)
agreed(4.0, false); n0 = #orders(); G.speed = 8.0; step()
o = orders()
check(#o == n0 + 1 and o[#o] == "O SPEED 8.00 0", "an unexplained rise 4 -> 8: sent as before (" .. tostring(o[#o]) .. ")")
-- 7. an un-pause with no mark while the host is paused: sent as before (not a drop)
agreed(8.0, true); n0 = #orders(); p1.bIsPlayerPaused = false; G.speed = 1.0; step()
o = orders()
check(#o == n0 + 1 and o[#o] == "O SPEED 1.00 0", "an unexplained un-pause: sent as before (" .. tostring(o[#o]) .. ")")
-- 8. a drop with a known cause of the game (one of its speed functions ran 0.2 s ago): not sent, by the older rule
agreed(8.0, false); n0 = #orders(); local g0 = S.stats.speedByGame or 0; S.spGameT = T - 0.2; G.speed = 1.0; step()
check(#orders() == n0 and (S.stats.speedByGame or 0) == g0 + 1, "a drop the game's own function made: not sent, counted as the game's (the older rule)")
-- 9. the switch off: an unexplained drop is sent as in int37
C.m64speedDrop = false
agreed(8.0, false); n0 = #orders(); G.speed = 1.0; step()
o = orders()
check(#o == n0 + 1 and o[#o] == "O SPEED 1.00 0", "Coop.m64speedDrop = false: an unexplained drop 8 -> 1 is sent as in int37 (" .. tostring(o[#o]) .. ")")
C.m64speedDrop = nil
print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
