-- Desk test (lane 89, after l89e): a rival building's worker list that the host sent in the last cfg.workFresh s (0.35)
-- is taken at the friend's first look, once per line (coop_facts.lua friendWorkers; switch Coop.facts.on.workFresh).
-- No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_workfresh.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89e day 423: the rival kiln 32@10240,8120 went 3 -> 1 on the host and 3 -> 2 -> 1 on the friend; the
-- host's list was taken 1.3 s after its change (the second look's 0.5 s). (the harness is lane 82's t_own82.lua)
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local friendWorkers = assert(upvalue(mod.tick, "friendWorkers"), "friendWorkers not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local wp = { live = true }
local fams = {}
for i = 1, 6 do fams[i] = { assignedTo = wp } end
local region = { workerFamilies = fams }
local function bld(t, x, y, ids, act)
  local b = { live = true, type = t, assignedFamilyIDs = ids, numActiveWorkerFamilies = act }
  function b:K2_GetActorLocation() return { X = x * 10, Y = y * 10, Z = 0 } end
  function b:getRegion() return region end
  return b
end
local kiln = bld(32, 10240, 8120, { 1, 2 }, 2)                          -- here: 2 families (this copy's own game took one out)
local e = { b = kiln, k = "32@10240,8120", t = 32, x = 10240, y = 8120, rival = true }
local fixes = {}
local function reset(on)
  F.idx = { map = { [e.k] = e }, list = { e } }
  fixes = {}; kiln.assignedFamilyIDs = { 1, 2 }
  Coop.town = { fixFamilies = function(b, want) fixes[#fixes + 1] = table.concat(want, ","); b.assignedFamilyIDs = want; return "ok" end }
  F.holds = {}; F.wSince = {}; F.wIdle = {}; F.hostW = {}; F.stats = {}; F.on.workFresh = on; F.t = F.t or {}
end
local S = { role = "friend" }
-- 1. the host's line comes now: taken at the first look
reset(nil)
onLine(S, { "1", "0", "F", "W", "32@10240,8120=1/2" })
T = T + 0.05; friendWorkers(T)
check(#fixes == 1 and fixes[1] == "1", "1. a rival's list sent just now: taken at the first look (" .. tostring(fixes[1]) .. ")")
-- 2. the same line, looked at again (this copy's game moved a family once more): the second look as before
kiln.assignedFamilyIDs = { 1, 3 }
T = T + 0.1; friendWorkers(T)
check(#fixes == 1, "2. the same line once more: not again at once (once per line)")
T = T + 0.6; friendWorkers(T)
check(#fixes == 2 and fixes[2] == "1", "2. ... the second look 0.5 s later, as before")
-- 3. a line older than 0.35 s at the first look: the second look as before
reset(nil)
onLine(S, { "1", "0", "F", "W", "32@10240,8120=1/2" })
T = T + 0.5; friendWorkers(T)
check(#fixes == 0, "3. a line 0.5 s old at the first look: noted, not taken at once")
T = T + 0.6; friendWorkers(T)
check(#fixes == 1, "3. ... taken at the second look")
-- 4. the switch off: the second look as before
reset(false)
onLine(S, { "1", "0", "F", "W", "32@10240,8120=1/2" })
T = T + 0.05; friendWorkers(T)
check(#fixes == 0, "4. Coop.facts.on.workFresh = false: not at the first look")
F.on.workFresh = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
