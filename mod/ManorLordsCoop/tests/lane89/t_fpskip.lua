-- Lane 89 (round 13) desk test (no game): THE SKIPPED FINGERPRINT DAY (coop_world.lua W FSKIP, W.fpSkipHost /
-- W.fpSkipMine, W.fpMineT and settlePendingWhat's "fpMineStop"; switch Coop.world.cfg.fpSkip).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_fpskip.lua [coop_world.lua]
-- l89z: the host's fingerprint job of day 451 ended 2 ms after its day 452 began, so no job of 452 was made (addJob
-- refuses a second "fp"); the friend made its own 452, which waited to the check's end: "pending ... (fpMine 452)",
-- a fault by the lead's ruling (pending over 3 s when the check stopped). l89y: the friend made none of day 449 and
-- the host's f449 waited the same way. At speed 8 the host made a fingerprint on 133 (l89z) and 114 (l89y) of 160 days.
-- rel-0.2.9's file (git show 723ee2561:mod/ManorLordsCoop/Scripts/coop_world.lua) fails the checks of the change.
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_world.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0; os.clock = function() return T end
local logs = {}
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and not o.dead end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
_G.FName = function(s) return s end
local ok, err = pcall(function() assert(loadfile(FILE))() end)
check(ok and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(err) .. ")")
local W = C.world
local S = { stats = {}, role = "friend", worlds = 1 }
local function words(line) local w = { "9", "0" }; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local function apply(line) local okA, e = pcall(W.apply, S, words(line)); if not okA then print("    (apply: " .. tostring(e) .. ")") end end
local P = { D = "452" }
local function freshWorld() S.worlds = (S.worlds or 0) + 1; apply("W FPNONE"); W.fp.mine = {}; W.fp.host = {} end
local hasSkip = W.friendFpDone ~= nil

-- 1. l89z: the friend's own fingerprint of day 452 made; the host says it made none (W FSKIP 452): dropped, nothing pending
freshWorld()
if hasSkip then W.friendFpDone(452, P) else W.fp.mine[452] = P; W.lastOwnDay = 452 end
local before = W.settlePending()
T = T + 0.4; apply("W FSKIP 452")
check(before == 1 and W.settlePending() == 0, string.format("1. the friend's own 452 made, the host's W FSKIP 452 comes: dropped (pending %d -> %d)", before, W.settlePending()))
-- 1b. the control (Coop.world.cfg.fpSkip = false): it waits as before
freshWorld(); W.cfg.fpSkip = false
if hasSkip then W.friendFpDone(452, P) else W.fp.mine[452] = P end
apply("W FSKIP 452")
check(W.settlePending() == 1, "1b. Coop.world.cfg.fpSkip = false: the friend's own 452 still waits (pending " .. W.settlePending() .. ")")
W.cfg.fpSkip = nil

-- 2. the W FSKIP first, the friend's own of that day made after it: not kept
freshWorld()
apply("W FSKIP 452")
if hasSkip then W.friendFpDone(452, P) else W.fp.mine[452] = P end
check(W.settlePending() == 0 and W.lastOwnDay == 452, string.format("2. W FSKIP 452 first, the friend's own 452 after: not kept (pending %d, its last own day %s)", W.settlePending(), tostring(W.lastOwnDay)))

-- 3. l89y: the friend made none of day 449 (its job of 448 still ran): the host's W F 449 is not kept
freshWorld()
if W.fpSkipMine then W.fpSkipMine[449] = true end
apply("W F 449 D449")
check(W.settlePending() == 0, "3. the friend made none of 449 (W.fpSkipMine): the host's W F 449 is not kept (pending " .. W.settlePending() .. ")")

-- 4. the stop age: the friend's own 452 made 1.4 s before the host's game paused, read 8 s later: 1.40 (not 9.40)
freshWorld()
if hasSkip then W.friendFpDone(452, P) else W.fp.mine[452] = P; W.lastOwnDay = 452 end
T = T + 1.4; W.pausedT = T; T = T + 8.0
local what = W.settlePendingWhat()
check(what:find("fpMine 452", 1, true) and what:find("fpMineStop 452:1.40", 1, true), "4. settlePendingWhat names the wait at the stop: " .. what)
W.pausedT = nil
local what2 = W.settlePendingWhat()
check(what2:find("fpMineStop 452:9.40", 1, true), "4. ... with the game running: up to now (" .. what2 .. ")")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
