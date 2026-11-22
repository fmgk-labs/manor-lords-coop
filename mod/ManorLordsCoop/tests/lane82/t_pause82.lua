-- Desk test of the pause catch-up (lane 82f, coop.lua C.pcDil and C.pauseCatchStep). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_pause82.lua <an empty folder>
-- A simulated game clock (days; 40 s a day at speed 1) runs at speed x time scale while not paused, frame by frame. The
-- host paused at a clock this copy has not reached. The catch-up must end on the host's day, never past the host's
-- clock, within the limit, and the copy paused; the mod's wanted state must say "running" while it runs.
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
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
_G.StaticFindObject = function() return GS end
_G.FindFirstOf = function() return { IsValid = function() return false end } end
_G.FindAllOf = function() return {} end
_G.Coop = nil
dofile(scripts .. "coop.lua")
local C = _G.Coop
C.start("friend", "friend1", {})
local S = C.s
-- the game: a clock, a speed, a pause
local G = { clock = 293.9800, speed = 4.0, paused = false }
local p1 = { IsValid = function() return true end, GetAddress = function() return 1 end, bIsPlayerPaused = false }
function p1:pauseGame() self.bIsPlayerPaused = true; G.paused = true; G.speedSaved = G.speed; G.speed = 0 end
function p1:unPauseGame() self.bIsPlayerPaused = false; G.paused = false; G.speed = G.speedSaved or 4.0 end
S.p1 = p1; S.GS = GS
S.eng = setmetatable({ IsValid = function() return true end, TemporalComponent = { getTotalDaysAndHours = function() return G.clock end } },
  { __index = function(_, k) if k == "gameSpeed" then return G.speed end end })
function S.eng:setGameSpeed(v) G.speed = v end
S.stats = S.stats or {}
local function frame(dt) T = T + dt; if not G.paused then G.clock = G.clock + G.speed * GS.dil * dt / 40.0 end; if S.pauseCatch then C.pauseCatchStep(S) end end

-- pcDil alone
check(math.abs(C.pcDil(0.04, 4, 1 / 15) - 3.0) < 1e-9, "pcDil: 0.04 days behind at speed 4, 15 frames a second: 3 (the cap)")
local d = C.pcDil(0.001, 4, 1 / 15)
check(d * 4 * (1 / 15) / 40 <= 0.0005 + 1e-12, "pcDil: never more than half of the gap in one frame (" .. string.format("%.3f", d) .. ")")
check(C.pcDil(0, 4, 0.07) == 0.002, "pcDil: at the target: the floor 0.002")

-- the case of r27int17: the host paused 0.02 days after its day turned; this copy 0.4 s of speed 4 behind (0.04 days)
local function run(start, target, sp, fps, label, maxT)
  G.clock = start; G.speed = sp; G.paused = false; p1.bIsPlayerPaused = false; GS.dil = 1.0
  S.lastRunSpeed = sp; S.pauseCatch = { target = target, t0 = T, sp = (target - start > 0.2) and 8.0 or sp, gap0 = target - start }
  local maxPast, n, sawRunning = -1, 0, true
  while S.pauseCatch and n < 2000 do
    frame(1 / fps); n = n + 1
    if G.clock - target > maxPast then maxPast = G.clock - target end
    if S.pauseCatch and S.setPaused ~= false then sawRunning = false end
  end
  local t = n / fps
  check(not S.pauseCatch and G.paused and math.floor(G.clock) == math.floor(target) and G.clock <= target + 0.00005 and target - G.clock <= 0.002 and t < (maxT or 3.0) and sawRunning and S.setPaused == true and GS.dil == 1.0,
        string.format("%s: paused on the host's day after %.2f s (clock %.5f, host %.5f, past the host by at most %.5f days); the wanted state said running while it ran", label, t, G.clock, target, math.max(0, maxPast)))
end
run(293.9800, 294.0200, 4.0, 15, "speed 4, 15 frames a second, the host 0.04 days ahead across midnight")
run(293.9800, 294.0200, 4.0, 60, "speed 4, 60 frames a second")
run(293.9600, 294.0000 + 0.000004, 8.0, 15, "speed 8, the host paused 0.000004 days after midnight")
run(293.9900, 294.0005, 1.0, 15, "speed 1, the host 0.0105 days ahead")
run(293.2000, 294.0100, 4.0, 15, "after a load under a paused host: 0.81 days behind (runs at speed 8; bound 6 s, the limit)", 6.0)
-- (l82m) a long frame in the middle of the catch-up (a busy PC): one 0.6 s frame after the second; never past the host's day
do
  G.clock = 293.95; G.speed = 4.0; G.paused = false; p1.bIsPlayerPaused = false; GS.dil = 1.0
  local target = 293.985
  S.pauseCatch = { target = target, t0 = T, sp = 4.0, gap0 = target - G.clock }
  local n, maxPast = 0, -1
  while S.pauseCatch and n < 400 do n = n + 1; frame(n == 3 and 0.6 or 1 / 15); maxPast = math.max(maxPast, G.clock - target) end
  check(not S.pauseCatch and math.floor(G.clock) == 293 and maxPast < 0.015, string.format("a 0.6 s frame mid-way, the host 0.015 days before midnight: never into the next day (at most %.5f days past)", math.max(0, maxPast)))
  G.clock = 293.90; G.paused = false; p1.bIsPlayerPaused = false; GS.dil = 1.0; target = 293.94
  S.pauseCatch = { target = target, t0 = T, sp = 4.0, gap0 = 0.04 }; n, maxPast = 0, -1
  while S.pauseCatch and n < 400 do n = n + 1; frame(n == 3 and 0.6 or 1 / 15); maxPast = math.max(maxPast, G.clock - target) end
  check(not S.pauseCatch and maxPast < 0.02 and math.floor(G.clock) == math.floor(target), string.format("a 0.6 s frame mid-way (l82m's case): on the host's day, at most %.5f days past inside it (l82m: 0.032)", math.max(0, maxPast)))
  -- (pzD) the host paused at fraction 0.97: this copy pauses within 3 s (not crawling through the pause), never past midnight
  for _, sp in ipairs({ 1.0, 4.0, 8.0 }) do
    G.clock = 295.9630; G.speed = sp; G.paused = false; p1.bIsPlayerPaused = false; GS.dil = 1.0; target = 295.9713
    S.pauseCatch = { target = target, t0 = T, sp = sp, gap0 = target - G.clock }; n, maxPast = 0, -1
    local maxC = 0
    while S.pauseCatch and n < 400 do n = n + 1; frame(n == 4 and 1.0 or 1 / 15); maxC = math.max(maxC, G.clock) end
    check(not S.pauseCatch and G.paused and n / 15 < 3.0 and maxC < 296.0, string.format("pzD's case at speed %d: paused after %.2f s, never into the next day (highest %.5f; a 1 s frame inside)", sp, n / 15, maxC))
  end
end

-- (pzF) the player paused this copy itself; the host's paused line (its echo) comes inside the follow rule's second:
-- the catch-up starts at once (the real line handler)
do
  local function words(line) local w = {}; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
  G.clock = 296.0010; G.paused = true; G.speed = 0; G.speedSaved = 4.0; p1.bIsPlayerPaused = true; GS.dil = 1.0
  S.pauseCatch = nil; S.pcCut = nil; S.cfg.followSpeed = true; S.setPaused = true; S.speedHold = T + 1.0; S.lastRunSpeed = 4.0
  local f = io.open(dir .. "host.txt", "ab"); f:write(string.format("9001 %.3f S 0.00 1 %.6f - F", C.api.now(), 296.0657) .. string.char(10)); f:close()
  S.heard = S.heard or {}; S.heard["host"] = T
  local ok, e = pcall(function() C.friendInboxFn() end)
  check(ok and S.pauseCatch ~= nil, "(pzF) the player's own pause, the host's paused line inside the hold second: the catch-up starts at once (" .. tostring(e) .. ")")
  local n = 0; while S.pauseCatch and n < 200 do n = n + 1; frame(1 / 15) end
  check(not S.pauseCatch and G.paused and math.floor(G.clock) == 296 and n / 15 < 1.5, string.format("(pzF) and pauses on the host's clock after %.2f s", n / 15))
end
-- (prA to prC) the game runs this copy by itself (speed 1) a few seconds after a load while the host is paused: paused
-- again in the same frame; not for the player's own press, not while the copy leaves, not after the first 10 s
do
  local function ranByGame(label, prep, want)
    G.clock = 299.1130; G.paused = false; G.speed = 1.0; p1.bIsPlayerPaused = false; GS.dil = 1.0
    S.pauseCatch = nil; S.cfg.followSpeed = true; S.setPaused = true; S.hostPaused = true; S.speedHold = 0
    S.worldT = T - 4.0; S.spMineT = nil; C.session = nil; S.heard = S.heard or {}; S.heard["host"] = T; S.stats.loadRepause = 0
    if prep then prep() end
    local ok, e = pcall(function() C.friendInboxFn() end)
    check(ok and G.paused == want and ((S.stats.loadRepause or 0) == (want and 1 or 0)), string.format("%s: %s (%s)", label, want and "paused again in that frame" or "left running", tostring(e)))
  end
  ranByGame("the game ran the friend 4 s after its load, the host paused", nil, true)
  ranByGame("the player's own press 0.2 s ago", function() S.spMineT = T - 0.2 end, false)
  ranByGame("the copy is leaving the co-op game", function() C.session = { leaving = { t = T } } end, false)
  ranByGame("11 s after the load", function() S.worldT = T - 11.0 end, false)
  ranByGame("the host runs", function() S.hostPaused = false end, false)
  ranByGame("the switch pauseCatch off", function() S.cfg.pauseCatch = false end, false)
  S.cfg.pauseCatch = nil; C.session = nil
end
-- the host runs again mid-way: the normal rule takes over (the S line handler clears it; here by hand) and nothing stays
G.clock = 293.98; G.paused = false; S.pauseCatch = { target = 294.02, t0 = T, sp = 4.0, gap0 = 0.04 }
frame(1 / 15); S.pauseCatch = nil
check(not G.paused, "the host runs again before the catch-up ended: this copy is not left paused")
-- the limit: a target that cannot be reached in 6 s (speed 1, 2 days): cut, paused, the cut target not started again
G.clock = 290.0; G.paused = false; S.pcCut = nil; S.pauseCatch = { target = 294.0, t0 = T, sp = 1.0, gap0 = 4.0 }
for _ = 1, 15 * 7 do frame(1 / 15) end
check(not S.pauseCatch and G.paused and S.pcCut == 294.0 and (S.stats.pauseCatchCut or 0) >= 1, "the 6 s limit: cut, paused where it is, counted, and that target not started again")
print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
