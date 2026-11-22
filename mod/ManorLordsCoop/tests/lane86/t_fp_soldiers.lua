-- Lane 86 desk test (no game): the daily fingerprint's SOLDIERS part (coop_world.lua), the lead's item on int23:
-- r28i23 day 365 "soldiersA1:0/108": the host counted at its day change, before rival A1's three mercenary squads were
-- made; the friend after. The part now waits for the 3 s verdict of that value, as lane 82's wealth part; a day that
-- waits for soldiers only takes nothing again (the advisor's case: the next day's wealth); a friend's squad the host
-- no longer has is not counted.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_fp_soldiers.lua mod/ManorLordsCoop/Scripts/coop_world.lua
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_world.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0; os.clock = function() return T end
local logs = {}
local pawnList = {}
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and not o.dead end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end,
          pawns = function() return pawnList end }
_G.FName = function(s) return s end
local ok, err = pcall(function() assert(loadfile(FILE))() end)
check(ok and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(err) .. ")")
local W = C.world
W.S = { stats = {}, role = "friend" }; W.miss = 0; W.on.wide = true
local function said(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return l end end; return nil end
local function count(pat) local n = 0; for _, l in ipairs(logs) do if l:find(pat, 1, true) then n = n + 1 end end; return n end
local hof = { regionalWealth = 93, Approval = 60, publicOrder = 70, settlementLevel = 2, workerFamilies = {} }
hof.regionUniqueTag = { ToString = function() return "hof" end }
function hof:getNumHomelessFamilies() return 0 end
function hof:getNumTotalPopulation() return 54 end
function hof:getNumFamiliesOfLv(l) return 0 end
W.regionByKey = function(tag) if tag == "hof" then return hof end end
-- (lane 82, int26 merge) every part's verdicts live in one table, W.fpVerdict, with the rows finish() writes; the old
-- per-part tables' { past, first } is given as such a row: past 0 with a match = settled; past 1; past 0 with no match
local function V(day, s, k, past, first)
  W.fpVerdict = W.fpVerdict or {}
  local ok = not past and tonumber(first) ~= nil
  W.fpVerdict[day .. "|" .. s] = W.fpVerdict[day .. "|" .. s] or { done = true, items = {} }
  W.fpVerdict[day .. "|" .. s].items[k .. "|value"] = { k = k, f = "value", ok = ok, past = past, foreign = false, stale = false, unknown = false, first = first }
end
local function run(seconds) for _ = 1, math.floor(seconds * 10 + 0.5) do T = T + 0.1; W.fpLaterStep(W.S) end end

print("[the compare: r28i23 day 365's own strings]")
local a = { Q = "B=54", R = "hof:93/60/70", B = "x", O = "o", W = "ERR" }               -- the host, at 1795287973.70
local b = { Q = "A1=108,B=54", R = "hof:93/60/70", B = "x", O = "o", W = "ERR" }         -- the friend, at 1795287976.80
local bad = W.compareFp(a, b)
check(#bad == 1 and bad[1] == "soldiersA1:0/108", "host lacks A1, friend 108: soldiersA1:0/108 (" .. table.concat(bad, " ") .. ")")
check(W.anyTiming(bad) and W.onlyTiming(bad), "a soldiers part is a timing part while the wide check is on")
W.cfg.soldierVerdict = false; check(not W.anyTiming(bad), "switched off (cfg.soldierVerdict = false): not a timing part"); W.cfg.soldierVerdict = nil
W.on.wide = false; check(not W.anyTiming(bad), "no wide check (no 3 s verdict to wait for): not a timing part"); W.on.wide = true

print("[the day: the 3 s check found the host's 108 (firstMatch 0.000, past 0)]")
logs = {}; W.fpLater = {}; W.fpVerdict = nil; W.miss = 0
W.judgeFpFn(W.S, 365, a, b, false)
check(#W.fpLater == 1 and W.fpLater[1].noRetake == true and W.miss == 0, "first look: waits 2 s, taking nothing again (noRetake)")
hof.regionalWealth = 120                                -- (the advisor's case) the region's wealth moves on meanwhile
run(2.2)
check(W.miss == 0 and #W.fpLater == 1 and W.fpLater[1].noRetake == true, "2 s later, no verdict yet: it waits on (not counted), still taking nothing again")
V(365, "Q", "A1", false, "0.000")
run(1.1)
local cleared = said("fingerprint day 365: soldiersA1:0/108, the 3 s check of that value: the host had this copy's value (A1 value firstMatch 0.000")
check(cleared ~= nil and said("fingerprint day 365 equal") ~= nil and W.miss == 0 and #W.fpLater == 0, "the verdict: not a difference; the day is equal")
check(not said("wealth@") and not said("no 3 s verdict"), "no wealth part from the next day's wealth, no 'no verdict' line (" .. tostring(said("wealth@")) .. ")")
hof.regionalWealth = 93

print("[a real difference stays one]")
logs = {}; W.fpLater = {}; W.miss = 0
V(366, "Q", "A1", true, "-")
W.judgeFpFn(W.S, 366, a, b, false); run(2.2)
check(W.miss == 1 and said("fingerprint day 366 differs: soldiersA1:0/108 (1 in a row)") ~= nil, "past 3 s: counted (1 in a row)")
logs = {}; W.fpLater = {}; W.miss = 0
V(367, "Q", "A1", false, "-")
W.judgeFpFn(W.S, 367, a, b, false); run(2.2)
check(W.miss == 1, "past 0 but no match (l86ob day 374's kind): counted, not taken as a match")
logs = {}; W.fpLater = {}; W.miss = 0
W.judgeFpFn(W.S, 368, a, b, false); run(2.2)
check(W.miss == 0 and #W.fpLater == 1, "no verdict: waits")
run(9.0)
check(W.miss == 1 and #W.fpLater == 0 and said("fingerprint day 368: no 3 s verdict of the soldiers in") ~= nil and not said("no 3 s verdict of the wealth"), "no verdict in 8 s: judged as sampled (counted), said for the soldiers only")
W.miss = 0

print("[soldiers and wealth together: each part said once]")
logs = {}; W.fpLater = {}; W.miss = 0
local a2 = { Q = "B=54", R = "hof:99/60/70", B = "x", O = "o", W = "ERR" }
local b2 = { Q = "A1=108,B=54", R = "hof:93/60/70", B = "x", O = "o", W = "ERR" }
V(369, "R", "hof:1", false, "0.500")
hof.regionalWealth = 93                                 -- 2 s later still 93: the wealth stays a part to judge
W.judgeFpFn(W.S, 369, a2, b2, false)
check(#W.fpLater == 1 and not W.fpLater[1].noRetake, "with a wealth part, the first look takes families and wealth again (lane 71's way)")
run(2.2); run(1.0); run(1.0)
check(count("w_fp") == 0 and not said("wealth@hof:99/93, the 3 s check") and W.miss == 0, "the wealth verdict is there but the soldiers' is not: nothing is decided yet")
V(369, "Q", "A1", false, "0.000")
run(1.1)
check(count("wealth@hof:99/93, the 3 s check of that value") == 1 and count("soldiersA1:0/108, the 3 s check of that value") == 1 and said("fingerprint day 369 equal") ~= nil and W.miss == 0, "both verdicts: each part cleared and said once; the day is equal")

print("[switched off: judged as sampled at once]")
logs = {}; W.fpLater = {}; W.miss = 0; W.cfg.soldierVerdict = false
W.judgeFpFn(W.S, 370, a, b, false)
check(W.miss == 1 and #W.fpLater == 0 and said("fingerprint day 370 differs: soldiersA1:0/108 (1 in a row)") ~= nil, "cfg.soldierVerdict = false: counted at once, as before")
W.cfg.soldierVerdict = nil; W.miss = 0

print("[the count: a friend's squad the host no longer has (l86b0 day 417: two brigand squads of A1, 36)]")
local counts = { [10] = 36, [11] = 36, [12] = 36, [20] = 18 }
local sc = { IsValidSquad = function(_, s) return counts[s.Value] ~= nil end, GetUnitCount = function(_, s) return counts[s.Value] or 0 end,
             GetSquad = function(_, s) return { Control = 0 } end }
local rival = { GetAddress = function() return 7001 end, isBandit = false, getPawnSetupIndex = function() return 1 end,
                commandedSquads = { { Value = 10 }, { Value = 11 }, { Value = 12 } } }
local bandits = { GetAddress = function() return 7002 end, isBandit = true, commandedSquads = { { Value = 20 } } }
pawnList = { rival, bandits }
local S = { sc = sc, role = "friend", mir = {} }
check(W.fpSoldiersFn(S) == "A1=108,B=18", "every squad counted: A1=108,B=18 (" .. tostring(W.fpSoldiersFn(S)) .. ")")
S.rmQ = { [12] = { t = T, why = "gone on the host" } }
check(W.fpSoldiersFn(S) == "A1=72,B=18", "a squad in the removal queue (gone on the host) is not counted (" .. tostring(W.fpSoldiersFn(S)) .. ")")
S.rmQ = { [12] = { t = T - 40, why = "gone on the host" } }
check(W.fpSoldiersFn(S) == "A1=108,B=18", "a squad stuck in the removal queue for 40 s is counted again (the fingerprint can see it)")
S.rmQ = nil; S.rmDone = { [11] = T - 5 }
check(W.fpSoldiersFn(S) == "A1=72,B=18", "a squad asked away 5 s ago and still listed is not counted")
S.rmDone = { [11] = T - 40 }
check(W.fpSoldiersFn(S) == "A1=108,B=18", "asked away 40 s ago: counted again (an old note)")
S.role = "host"; S.rmQ = { [12] = { t = T } }
check(W.fpSoldiersFn(S) == "A1=108,B=18", "on the host nothing is left out (its removal queue is a friend's)")

print("[a new world forgets the verdicts]")
W.fpVerdict = { ["1|R"] = { items = {} }, ["1|Q"] = { items = {} } }; W.fpWaitT = { [1] = T }; W.fpWaiting = { [1] = true }
local NS = { stats = {}, role = "friend", worlds = 9 }
local okF = pcall(function() C.modules.world.onWorld(NS) end)
if not okF then pcall(function() W.tick(NS, T) end) end
check(W.fpVerdict == nil and W.fpWaitT == nil and W.fpWaiting == nil, "after a world load the 3 s verdicts and their waits are gone")

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("desk test failed") end
