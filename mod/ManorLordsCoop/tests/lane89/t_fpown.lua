-- Lane 89 (round 14) desk test (no game): THE DAY'S FINGERPRINT JOB'S OWN TURN (coop_world.lua runFpOwn after the
-- queue's runJobs; switch Coop.world.cfg.fpMs). The lead's FSKIP follow-up: the host's fingerprint job must finish each
-- day before the day change. l89ab: from its W D to its W F line 3.1 s (median) to 8.6 s at speed 8, a day 5.2 s, 17 of
-- 160 days refused (W FSKIP); l89z 27, l89y 46. Here: the real runJobs and addJob with a made-up clock, a building scan
-- re-added every 2 s ahead of the fingerprint (hostBld's place in the queue) and a fingerprint of 600 steps; frames
-- 0.2 s apart, days 5.2 s, 6 days.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_fpown.lua [coop_world.lua]
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_world.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
-- the clock: wall time of the sitting (frames) plus the work done in this frame (each step costs its own time)
local T = 100.0; os.clock = function() return T end
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and not o.dead end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return T end,
          log = function() end, send = function() end }
_G.FName = function(s) return s end
local ok, err = pcall(function() assert(loadfile(FILE))() end)
check(ok and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(err) .. ")")
local W = C.world
check(W.runFpOwn ~= nil and W.runJobsT ~= nil and W.addJobT ~= nil, "runFpOwn, runJobs and addJob reachable")
if not (W.runFpOwn and W.runJobsT and W.addJobT) then print(string.format("RESULT: %d passed, %d failed", pass, fail)); os.exit(1) end
W.S = { stats = {} }

-- a building scan: 500 steps of 0.04 ms (20 ms a scan), re-added every 2 s; the fingerprint: 600 steps of 0.05 ms (30 ms)
local function scanJob(n, cost) return function(st) st.i = (st.i or 0) + 1; T = T + cost; return st.i >= n end end
local function sitting(fpMs)
  W.cfg.fpMs = fpMs
  W.jobs = {}
  local made, refused, span = {}, 0, {}
  local day, dayT, scanT = 300, 100.0, -1e9
  local t = 100.0
  local days = 0
  for frame = 1, 180 do                                   -- 36 s: six days of 5.2 s, then 4 s with no day change
    T = t
    if T - scanT >= 2.0 then scanT = T; W.addJobT("hostBld", scanJob(500, 0.00004), {}) end
    if frame <= 160 and T - dayT >= 5.2 then
      days = days + 1
      dayT = T; day = day + 1
      local d = day
      local added = W.addJobT("fp", scanJob(600, 0.00005), {})
      if added then
        for _, j in ipairs(W.jobs) do if j.name == "fp" then local s0 = j.step; local t0 = T; j.step = function(st) local done = s0(st); if done then made[#made + 1] = d; span[#span + 1] = T - t0 end; return done end end end
      else refused = refused + 1 end
    end
    W.runJobsT(W.cfg.budgetMs / 1000)
    W.runFpOwn(tonumber(W.cfg.fpMs) or 0)
    t = t + 0.2
  end
  local longest = 0; for _, s in ipairs(span) do if s > longest then longest = s end end
  return made, refused, longest, days
end

print("[1. the control: Coop.world.cfg.fpMs = 0 (the queue's 1.5 ms a tick only, as rel-0.2.9)]")
local m0, r0, l0, d0 = sitting(0)
check(r0 >= 1 and l0 > 5.2, string.format("days refused %d of %d, fingerprints made %d, the longest %.1f s (over a day)", r0, d0, #m0, l0))
print("[2. the change: fpMs = 8 (its own turn every tick)]")
local m1, r1, l1, d1 = sitting(8)
check(r1 == 0 and #m1 == d1 and d1 >= 5, string.format("days refused %d of %d, fingerprints made %d", r1, d1, #m1))
check(l1 <= 1.0, string.format("each made within a second of its day change (the longest %.2f s)", l1))
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
