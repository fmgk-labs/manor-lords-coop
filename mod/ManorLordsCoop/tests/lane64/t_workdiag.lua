-- Desk test (lane 64; the lead's call on rel-0.2.9-int11, item 2 of that call): ITEM 1'S FRIEND-SIDE TRACING in the
-- facts module's worker rule (coop_facts.lua friendWorkers, upgAgo, workDiag). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_workdiag.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is lane 82's t_own82.lua's) l64pin32: a rival house's first workshop; the host's new worker family came
-- to work on the friend only 43 s later and the rule's log had stopped after its 20 lines. For a building this copy's
-- people module upgraded in the last 90 s (Coop.people.upgT) the rule now logs every step for it: the host's list
-- against this copy's (once per pair), a gate that keeps the rule off it (once), and every fix (no cap). Switch
-- Coop.facts.on.workDiag = false.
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
local function count(pat) local n = 0; for _, l in ipairs(logs) do if l:find(pat) then n = n + 1 end end; return n end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local friendWorkers = assert(upvalue(mod.tick, "friendWorkers"), "friendWorkers not found")

-- the region's families 0..9, every one at work at a workplace no host line names (no second-look shortcut)
local wp = { live = true }
local fams = {}
for i = 1, 10 do fams[i] = { assignedTo = wp } end
local region = { workerFamilies = fams }
local function bld(t, x, y, ids, act)
  local b = { live = true, type = t, assignedFamilyIDs = ids, numActiveWorkerFamilies = act, X = x, Y = y }
  function b:K2_GetActorLocation() return { X = self.X * 10, Y = self.Y * 10, Z = 0 } end
  function b:getRegion() return region end
  return b
end
local house = bld(8, 9639, 7581, {}, 1)                 -- the rival house that got its first workshop here
local other = bld(8, 9605, 7353, {}, 1)                 -- another rival house, not upgraded here
local moved = bld(8, 9147, 7614, {}, 1)                 -- a rival house whose object now stands elsewhere
local camp = bld(103, 4000, 4000, {}, 1)                -- a bandit camp's building (neither the lord's nor a rival's)
local own = bld(72, 9195, -7788, { 1 }, 1)              -- the lord's own building
local eHouse = { b = house, k = "8@9639,7581", t = 8, x = 9639, y = 7581, rival = true }
local eOther = { b = other, k = "8@9605,7353", t = 8, x = 9605, y = 7353, rival = true }
local eMoved = { b = moved, k = "8@9147,7614", t = 8, x = 9147, y = 7614, rival = true }
local eCamp = { b = camp, k = "103@4000,4000", t = 103, x = 4000, y = 4000, camp = true }
local eOwn = { b = own, k = "72@9195,-7788", t = 72, x = 9195, y = -7788 }
F.idx = { map = { [eHouse.k] = eHouse, [eOther.k] = eOther, [eMoved.k] = eMoved, [eCamp.k] = eCamp, [eOwn.k] = eOwn },
          list = { eHouse, eOther, eMoved, eCamp, eOwn } }
local fixes = {}
Coop.town = { fixFamilies = function(b, want) fixes[#fixes + 1] = { b = b, want = table.concat(want, ",") }; b.assignedFamilyIDs = want; return "ok" end }
F.holds = {}; F.wSince = {}; F.wIdle = {}; F.stats = F.stats or {}
F.stats.wFix = 25                                       -- the rule's log of fixes has used its 20 lines (l64pin32)
Coop.people = { upgT = { [eHouse.k] = T - 0.4 } }       -- this copy's people module changed the house's workshop 0.4 s ago

print("[a rival house upgraded here 0.4 s ago: the host's list against this copy's, then the fix, both logged]")
F.hostW = { [eHouse.k] = { ids = "5", act = 1 }, [eOther.k] = { ids = "7", act = 1 } }
friendWorkers(T)
check(count("workers of 8@9639,7581: the host's 5, here %-, 0%.4 s after this copy's upgrade call") == 1, "the first look: the host's 5 against this copy's none, 0.4 s after the call, logged")
check(#fixes == 0, "no fix yet (a rival's 0.5 s second look)")
friendWorkers(T)
check(count("workers of 8@9639,7581: the host's 5, here %-") == 1, "the same pair at the next pass: not logged again")
T = T + 0.6; friendWorkers(T)
local fixHouse; for _, x in ipairs(fixes) do if x.b == house then fixHouse = x end end
check(fixHouse ~= nil and fixHouse.want == "5" and count("workers of 8@9639,7581 set to the host's 5 %(were %-%): ok %(1%.0 s after this copy's upgrade call%)") == 1,
  "0.6 s later: the host's 5 given, logged with the time since the call although the log's 20 lines are used up")
check(count("workers of 8@9605,7353 set to the host's 7") == 0 and count("workers of 8@9605,7353: ") == 0,
  "the other rival house (not upgraded here): fixed as before but not logged (the 20-line cap stands)")

print("[the gates that keep the rule off a building upgraded here: named once]")
local gate = "is not applied here %d+%.%d s after this copy's upgrade call"
Coop.people.upgT["8@1,1"] = T - 2; F.hostW["8@1,1"] = { ids = "3", act = 1 }                 -- not in this copy's index
Coop.people.upgT[eMoved.k] = T - 2; F.hostW[eMoved.k] = { ids = "4", act = 1 }; moved.X = 9150 -- its object stands elsewhere now
Coop.people.upgT[eCamp.k] = T - 2; F.hostW[eCamp.k] = { ids = "6", act = 1 }                  -- a camp's
Coop.people.upgT[eOwn.k] = T - 2; F.hostW[eOwn.k] = { ids = "1,2", act = 1 }                  -- the lord's own, held by his click
F.holds = { { t = 72, x = 9195, y = -7788, at = T, act = "ADDW" } }
friendWorkers(T); friendWorkers(T)
check(count("workers of 8@1,1: the host's 3 " .. gate .. " %(not in the index%)") == 1, "a key not in this copy's index: named once (" .. count("workers of 8@1,1") .. ")")
check(count("workers of 8@9147,7614: the host's 4 " .. gate .. " %(not the same building now%)") == 1, "a building whose object stands elsewhere now: named once")
check(count("workers of 103@4000,4000: the host's 6 " .. gate .. " %(neither another lord's nor the player's own%)") == 1, "a camp's building: named once")
check(count("workers of 72@9195,%-7788: the host's 1,2 " .. gate .. " %(held by the local player's own action%)") == 1, "the lord's own building held by his own action: named once")
F.holds = {}

print("[a building upgraded here with no worker line from the host yet: said once; then the host's line, the same]")
local quiet = bld(8, 9500, 7000, { 3 }, 1)
local eQuiet = { b = quiet, k = "8@9500,7000", t = 8, x = 9500, y = 7000, rival = true }
F.idx.map[eQuiet.k] = eQuiet; F.idx.list[#F.idx.list + 1] = eQuiet
Coop.people.upgT[eQuiet.k] = T - 0.2
friendWorkers(T); friendWorkers(T)
check(count("workers of 8@9500,7000: no worker line from the host yet, 0%.2 s after this copy's upgrade call %(here 3%)") == 1, "no host line yet: said once, with this copy's families")
F.hostW[eQuiet.k] = { ids = "3", act = 1 }
friendWorkers(T); friendWorkers(T)
check(count("workers of 8@9500,7000: the host's 3, here the same, 0%.2 s after this copy's upgrade call") == 1 and count("workers of 8@9500,7000: no worker line") == 1,
  "the host's line came with the same family: 'the same' said once (and 'no line yet' not again)")

print("[90 s after the call, and the switch]")
local n0 = #logs
house.assignedFamilyIDs = {}; F.hostW[eHouse.k] = { ids = "8", act = 1 }; Coop.people.upgT[eHouse.k] = T - 91
friendWorkers(T)
check(count("workers of 8@9639,7581: the host's 8") == 0, "91 s after the call: the pair is not logged")
house.assignedFamilyIDs = {}; F.hostW[eHouse.k] = { ids = "9", act = 1 }; Coop.people.upgT[eHouse.k] = T - 1
F.on.workDiag = false
friendWorkers(T); T = T + 0.6; friendWorkers(T)
check(count("workers of 8@9639,7581: the host's 9") == 0 and count("workers of 8@9639,7581 set to the host's 9") == 0, "Coop.facts.on.workDiag = false: no pair line, and the fix falls under the 20-line cap again")
F.on.workDiag = nil
check(count("workers of 72@9195,%-7788: the host's 1,2, here 1, ") == 1, "the lord's own building once his hold ended: its pair logged (the call 2 s before)")
check((F.stats.workDiag or 0) == 9, "counted (workDiag): the house's pair and 'the same' after its fix, the four gates, the quiet house's two, the own building's pair (" .. tostring(F.stats.workDiag) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_workdiag failed") end
