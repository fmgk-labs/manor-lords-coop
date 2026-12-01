-- Desk test of the host's worker lines applied to the lord's own buildings on a friend (lane 82, int7; coop_facts.lua
-- friendWorkers). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_own82.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is t_fast.lua's)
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

-- the region's families: 0..5; family 2 is at work nowhere (idle), the others at work somewhere
local wp = { live = true }
local fams = {}
for i = 1, 6 do fams[i] = { assignedTo = wp } end; fams[3].assignedTo = nil
local region = { workerFamilies = fams }
local function bld(t, x, y, ids, act)
  local b = { live = true, type = t, assignedFamilyIDs = ids, numActiveWorkerFamilies = act }
  function b:K2_GetActorLocation() return { X = x * 10, Y = y * 10, Z = 0 } end
  function b:getRegion() return region end
  return b
end
local own = bld(72, 9195, -7788, { 1, 6 }, 3)
local riv = bld(68, 9460, 7300, { 4 }, 2)
local eOwn = { b = own, k = "72@9195,-7788", t = 72, x = 9195, y = -7788 }
local eRiv = { b = riv, k = "68@9460,7300", t = 68, x = 9460, y = 7300, rival = true }
F.idx = { map = { [eOwn.k] = eOwn, [eRiv.k] = eRiv }, list = { eOwn, eRiv } }
local fixes = {}
Coop.town = { fixFamilies = function(b, want) fixes[#fixes + 1] = { b = b, want = table.concat(want, ",") }; b.assignedFamilyIDs = want; return "ok" end }
F.holds = {}; F.wSince = {}; F.wIdle = {}

print("[the lord's own building: the host's list is applied after a 2 s second look]")
F.hostW = { [eOwn.k] = { ids = "1,4,6", act = 3 } }                 -- the host put family 4 (at work elsewhere here) in
friendWorkers(T)
check(#fixes == 0, "first look: noted, not applied")
T = T + 0.6; friendWorkers(T)
check(#fixes == 0, "0.6 s later: not yet (a rival's 0.5 s does not apply to the lord's own)")
T = T + 1.5; friendWorkers(T)
check(#fixes == 1 and fixes[1].b == own and fixes[1].want == "1,4,6" and (F.stats.wOwnFix or 0) == 1, "2.1 s after the first look: the host's list applied (" .. tostring(fixes[1] and fixes[1].want) .. ")")
own.assignedFamilyIDs = { 1, 4, 6 }
T = T + 1; friendWorkers(T)
check(#fixes == 1, "equal now: nothing more")

print("[this copy's own game filled the place a moment before the host's line: not undone]")
own.assignedFamilyIDs = { 1, 4, 6, 3 }                               -- this copy's game: family 3 in, the host's line not here yet
friendWorkers(T)
T = T + 0.5
F.hostW[eOwn.k] = { ids = "1,3,4,6", act = 3 }                       -- the host's line with the same choice, 0.5 s later
friendWorkers(T)
check(#fixes == 1, "the host's line came within the 2 s: equal, nothing undone")

print("[a family the host put to work that is idle here: at once]")
F.hostW[eOwn.k] = { ids = "1,2,3,4,6", act = 3 }
friendWorkers(T)
check(#fixes == 2 and fixes[2].want == "1,2,3,4,6", "family 2 idle here: applied at the first look")
own.assignedFamilyIDs = { 1, 2, 3, 4, 6 }

print("[the local player's own action holds the building]")
F.hostW[eOwn.k] = { ids = "1,4,6", act = 3 }
F.holds = { { t = 72, x = 9195, y = -7788, at = T, act = "ADDW" } }
for _ = 1, 4 do T = T + 0.6; friendWorkers(T) end
check(#fixes == 2 and (F.stats.wOwnHeld or 0) >= 1, "held for the hold's 2 s: not applied")
T = T + 3.0; friendWorkers(T); T = T + 2.1; friendWorkers(T)
check(#fixes == 3 and fixes[3].want == "1,4,6", "after the hold: the host's list applied")
own.assignedFamilyIDs = { 1, 4, 6 }

print("[a rival's building keeps its 0.5 s]")
F.hostW = { [eRiv.k] = { ids = "4,5", act = 2 } }
friendWorkers(T); T = T + 0.6; friendWorkers(T)
check(#fixes == 4 and fixes[4].b == riv, "a rival's: applied after 0.5 s")

print("[int7 item 2: a family the host moved from another workplace (its host line no longer lists it): at once]")
local riv2 = bld(32, 10240, 8120, { 5, 1 }, 2)                        -- family 5 at work here at 32
local eRiv2 = { b = riv2, k = "32@10240,8120", t = 32, x = 10240, y = 8120, rival = true }
F.idx.map[eRiv2.k] = eRiv2; F.idx.list[#F.idx.list + 1] = eRiv2
fams[6].assignedTo = riv2
F.hostW = { [eRiv.k] = { ids = "4,5", act = 2 } }                      -- the host's 68 has 4,5; its 32 not told yet
riv.assignedFamilyIDs = { 4 }
local nf0 = #fixes
friendWorkers(T)
check(#fixes == nf0, "the host's line for 32 not here: the second look as before")
F.hostW[eRiv2.k] = { ids = "1", act = 2 }                              -- now the host's 32: family 5 no longer there
F.wSince = {}
friendWorkers(T)
local got = false; for i = nf0 + 1, #fixes do if fixes[i].b == riv and fixes[i].want == "4,5" then got = true end end
check(got and (F.stats.wMovedNow or 0) >= 1, "the host's 32 no longer lists family 5: 68 given the host's list at the first look")
print("[switch off: the lord's own buildings are not applied]")
F.on.ownWorkers = false
F.hostW = { [eOwn.k] = { ids = "1,5,6", act = 3 } }
local nf1 = #fixes
friendWorkers(T); T = T + 2.5; friendWorkers(T)
check(#fixes == nf1, "F.on.ownWorkers = false: nothing")
F.on.ownWorkers = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_own82 failed") end
