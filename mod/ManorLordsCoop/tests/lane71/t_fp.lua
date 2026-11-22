-- Lane 71 desk test (no game): the daily comparison's timing parts (coop_world.lua): a day whose only differences are
-- the families part or a region's wealth is judged once more 2 s later with those parts taken again.
--   py -3 -I luacheck.py run t_fp.lua [path of coop_world.lua, default ../../Scripts/coop_world.lua]
local FILE = ARG1 or (HERE .. "../../Scripts/coop_world.lua")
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
W.S = { stats = {}, role = "friend" }; W.miss = 0
local function region(tag, w, ap, po, fams, pop)
  local r = { regionalWealth = w, Approval = ap, publicOrder = po, settlementLevel = 2, workerFamilies = {} }
  for i = 1, fams do r.workerFamilies[i] = {} end
  r.regionUniqueTag = { ToString = function() return tag end }
  function r:getNumHomelessFamilies() return 0 end
  function r:getNumTotalPopulation() return pop end
  function r:getNumFamiliesOfLv(l) return l == 1 and fams or 0 end
  return r
end
local hof = region("hof", 93, 60, 70, 18, 54)
W.regionByKey = function(tag) if tag == "hof" then return hof end end

print("[the timing parts]")
check(W.onlyTiming({ "F" }) and W.onlyTiming({ "wealth@hof:99/93" }) and W.onlyTiming({ "F", "wealth@hof:99/93" }), "families and wealth are timing parts")
check(not W.onlyTiming({ "F", "B" }) and not W.onlyTiming({ "silver:5/1" }) and not W.onlyTiming({}), "anything else, or nothing, is not")
check(W.regNow(nil, "hof:99/60/70") == "hof:93/60/70", "the region part now (wealth / approval / order)")
check(W.famNow(nil, "hof:18/0/54/L2/18,0,0,0") == "hof:18/0/54/L2/18,0,0,0", "the families part now")

print("[a day: host 99, this copy's sample 93]")
local a = { R = "hof:99/60/70", F = "hof:18/0/54/L2/18,0,0,0", B = "x", O = "o", W = "ERR" }
local b = { R = "hof:93/60/70", F = "hof:18/0/54/L2/18,0,0,0", B = "x", O = "o", W = "ERR" }
local bad = W.compareFp(a, b)
check(#bad == 1 and bad[1] == "wealth@hof:99/93", "the compare finds wealth@hof:99/93 (" .. table.concat(bad, " ") .. ")")
W.fp = W.fp or { host = {}, mine = {} }
-- the judge is reached by the core's day change: here through the later list directly (its first look defers)
W.fpLater = { { day = 7, a = a, b = b, t = T + 2.0 } }
hof.regionalWealth = 99                               -- the host's push arrived meanwhile
T = T + 1.0; W.fpLaterStep(W.S); check(#W.fpLater == 1, "not judged before its 2 s")
T = T + 1.5; W.fpLaterStep(W.S)
local said = false; for _, l in ipairs(logs) do if l:find("wealth@hof:99/93 at the sample, the host's 2 s later") then said = true end end
check(#W.fpLater == 0 and said and W.miss == 0, "2 s later: the wealth is the host's: not a difference, nothing counted")
-- (lane 82) a part's 3 s verdict, as finish() records it: rows = { { k, f, ok, past, foreign, stale, unknown, first } }
local function verdict(day, s, rows)
  W.fpVerdict = W.fpVerdict or {}
  local V = { done = true, items = {} }
  for _, r in ipairs(rows) do V.items[r.k .. "|" .. (r.f or "value")] = { k = r.k, f = r.f or "value", ok = r.ok, past = r.past, foreign = r.foreign, stale = r.stale, unknown = r.unknown, first = r.first } end
  W.fpVerdict[tostring(day) .. "|" .. s] = V
end
local GOOD = { ok = true, first = "0.000" }
local function row(k, t) local r = { k = k }; for x, v in pairs(t) do r[x] = v end; return r end
print("[a real difference stays one]")
hof.regionalWealth = 80
-- (lane 82) the wealth part takes the 3 s verdict of that value: here the check said "past 3 s"
verdict(8, "R", { row("hof:1", { past = true, first = "-" }) })
W.fpLater = { { day = 8, a = a, b = { R = "hof:80/60/70", F = a.F, B = "x", O = "o", W = "ERR" }, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
check(W.miss == 1, "2 s later still 99/80, the 3 s check past 3 s: counted as a difference (1 in a row)")
print("[lane 82: the wealth part takes the 3 s verdict (r28i13 day 375: 386/413)]")
W.miss = 0; logs = {}
verdict(9, "R", { row("hof:1", GOOD) })
W.fpLater = { { day = 9, a = a, b = { R = "hof:80/60/70", F = a.F, B = "x", O = "o", W = "ERR" }, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
local ok9 = false; for _, l in ipairs(logs) do if l:find("fingerprint day 9: wealth@hof:99/80, the 3 s check of that value: the host had this copy's value (hof:1 value firstMatch 0.000", 1, true) then ok9 = true end end
check(ok9 and W.miss == 0, "the 3 s check settled, past 0: not a difference, said with both values")
W.miss = 0; logs = {}
verdict(11, "R", { row("hof:1", { ok = false, first = "-" }) })          -- (advisor) undecided: no match seen
W.fpLater = { { day = 11, a = a, b = { R = "hof:80/60/70", F = a.F, B = "x", O = "o", W = "ERR" }, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
check(W.miss == 1, "the 3 s check undecided (past 0, no match): counted as sampled, not taken as a match")
W.miss = 0; logs = {}
verdict(12, "R", { row("hof:1", { ok = false, unknown = true, first = "0.400" }) })   -- (lane 82) a match after a gap
W.fpLater = { { day = 12, a = a, b = { R = "hof:80/60/70", F = a.F, B = "x", O = "o", W = "ERR" }, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
check(W.miss == 0, "a match with past 0 but the sample itself unverified (a gap in the host's reads): cleared (lane 86's rule)")
W.miss = 0; logs = {}
W.fpLater = { { day = 10, a = a, b = { R = "hof:80/60/70", F = a.F, B = "x", O = "o", W = "ERR" }, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
check(W.miss == 0 and #W.fpLater == 1, "no verdict yet: it waits (not counted)")
for _ = 1, 9 do T = T + 1.0; W.fpLaterStep(W.S) end
local said10 = false; for _, l in ipairs(logs) do if l:find("fingerprint day 10: no 3 s verdict of the wealth in", 1, true) then said10 = true end end
check(said10 and W.miss == 1 and #W.fpLater == 0, "no verdict in 8 s: judged as sampled (counted), said")
W.miss = 0
print("[lane 76: a timing part beside another part (l76i day 364: W wealth@hof:259/253)]")
check(W.anyTiming({ "W", "wealth@hof:259/253" }) and W.anyTiming({ "F" }) and not W.anyTiming({ "W", "B" }) and not W.anyTiming({}), "a day with a timing part among others is taken again; one without is not")
W.on.weather = true; W.miss = 0; logs = {}
local a3 = { R = "hof:259/60/70", F = a.F, B = "x", O = "o", W = "1,3,5,0,0,0" }
local b3 = { R = "hof:253/60/70", F = a.F, B = "x", O = "o", W = "1,3,9,0,0,0" }
check(table.concat(W.compareFp(a3, b3), " ") == "W wealth@hof:259/253", "the compare finds W and the wealth")
hof.regionalWealth = 259
verdict(364, "W", { row("3", { past = true, first = "-" }) })
W.fpLater = { { day = 364, a = a3, b = b3, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
local told, line = false, nil
for _, l in ipairs(logs) do if l:find("day 364: wealth@hof:259/253 at the sample, the host's 2 s later", 1, true) then told = true end; if l:find("fingerprint day 364 differs", 1, true) then line = l end end
check(told and line and line:find("differs: W (1 in a row)", 1, true) and not line:find("wealth", 1, true) and W.miss == 1, "2 s later the wealth is the host's: only W stays a difference and is counted (" .. tostring(line) .. ")")
hof.regionalWealth = 240; W.miss = 0; logs = {}
verdict(365, "R", { row("hof:1", { past = true, first = "-" }) }); verdict(365, "W", { row("3", { past = true, first = "-" }) })
W.fpLater = { { day = 365, a = a3, b = b3, t = T } }
T = T + 0.1; W.fpLaterStep(W.S)
line = nil; for _, l in ipairs(logs) do if l:find("fingerprint day 365 differs", 1, true) then line = l end end
check(line and line:find("W wealth@hof:259/240", 1, true), "a wealth that is still not the host's stays in the line (" .. tostring(line) .. ")")

print("[lane 82, int21: every part takes the 3 s verdict (r28i20 day 327: B C, a building the host made 0.7 s before)]")
local function judge(day, x, y) W.fpLater = { { day = day, a = x, b = y, t = T, noRetake = true } }; T = T + 0.1; W.fpLaterStep(W.S) end
local function seen(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return l end end end
W.on.bstock = true
local aB = { B = "h1/40", C = "c1/3", F = a.F, O = "o", W = "ERR" }
local bB = { B = "h2/41", C = "c2/4", F = a.F, O = "o", W = "ERR" }
W.miss = 0; logs = {}
check(table.concat(W.compareFp(aB, bB), " ") == "B C", "the compare finds B C")
verdict(327, "B", { row("18@10345,-8438", { f = "present", ok = true, first = "0.000" }) })
verdict(327, "C", { row("18@10345,-8438", { f = "present", ok = true, first = "0.000" }) })
judge(327, aB, bB)
check(W.miss == 0 and seen("fingerprint day 327 equal") and seen("fingerprint day 327: B, the 3 s check of that value") and seen("fingerprint day 327: C, the 3 s check of that value"),
  "day 327: both parts' only row settled with the host's value: not a difference, said")
W.miss = 0; logs = {}
verdict(328, "B", { row("18@10345,-8438", { f = "present", ok = true, first = "0.000" }), row("5@1,2", { f = "workers", ok = true, past = true, first = "0.300" }) })
verdict(328, "C", { row("18@10345,-8438", { f = "present", ok = true, first = "0.000" }) })
judge(328, aB, bB)
check(W.miss == 1 and seen("fingerprint day 328 differs: B (1 in a row)"), "one row past 3 s among settled ones: that part is counted, the other is not")
W.miss = 0; logs = {}
verdict(329, "B", { row("18@10345,-8438", { f = "present", ok = true, foreign = true, first = "1.200" }) })
verdict(329, "C", { row("18@10345,-8438", { f = "present", ok = true, first = "0.000" }) })
judge(329, aB, bB)
check(W.miss == 1 and seen("fingerprint day 329 differs: B (1 in a row)"), "a foreign value the mod put right within 3 s: counted (the host never had it)")
W.miss = 0; logs = {}
W.fpVerdictPut(330, "B", "detail unverified"); verdict(330, "C", { row("x", GOOD) })
judge(330, aB, bB)
check(W.miss == 1 and seen("fingerprint day 330 differs: B (1 in a row)"), "a detail with no rows (unverified) counts at once, without the 8 s wait")
print("[days keep their order behind a waiting day]")
W.miss = 0; logs = {}; W.fpVerdict = {}
W.fpLater = { { day = 340, a = aB, b = bB, t = T, noRetake = true } }
T = T + 0.1; W.fpLaterStep(W.S)                                      -- day 340 waits for its verdicts
local eqA = { B = "x", C = "y", F = a.F, O = "o", W = "ERR" }
W.fpLater[#W.fpLater + 1] = { day = 341, a = eqA, b = eqA, t = T, noRetake = true }
T = T + 0.1; W.fpLaterStep(W.S)
check(not seen("fingerprint day 341 equal") and #W.fpLater == 2, "day 341 (equal) is held while day 340 waits")
verdict(340, "B", { row("1@1,1", { f = "lv", past = true, first = "-" }) }); verdict(340, "C", { row("1@1,1", { f = "g3", past = true, first = "-" }) })
for _ = 1, 3 do T = T + 1.0; W.fpLaterStep(W.S) end
local i340, i341
for i, l in ipairs(logs) do if l:find("fingerprint day 340 differs", 1, true) then i340 = i end; if l:find("fingerprint day 341 equal", 1, true) then i341 = i end end
check(i340 and i341 and i340 < i341, "day 340 is judged first, then day 341")
check(not seen("day 341: ") and not seen("2 s later"), "the held day says no timing line (it took nothing again)")
print("[a real B difference still reaches the resync]")
W.miss = 0; W.missT = nil; logs = {}; local drifted
C.onDrift = function(r) drifted = r end; W.on.driftHook = true
for d = 350, 352 do verdict(d, "B", { row("9@9,9", { f = "present", past = true, first = "-" }) }); verdict(d, "C", { row("9@9,9", { f = "present", past = true, first = "-" }) }); judge(d, aB, bB); T = T + 40 end
check(drifted and drifted:find("B C", 1, true), "B C past 3 s on days in a row: the resync is asked (" .. tostring(drifted) .. ")")

print("[the real 3 s check (Check.fingerprint, finish) gives the verdict]")
-- a lord's silver: host 50 at its sample, this copy 60 at its own (t = 2000, the made-up core's clock)
W.on.silver = true; W.cfg.tol = 0; W.cfg.proof = false
W.wd = { watches = {}, batches = {}, details = {}, stalls = {}, hostStalls = {}, samples = {}, fpSamples = {} }
local aN, bN = { N = "50,0,0", F = a.F, B = "x", O = "o", W = "ERR" }, { N = "60,0,0", F = a.F, B = "x", O = "o", W = "ERR", at = { world = 2000 } }
local function run(day, host, friend)
  W.fpVerdict = {}; W.wd.batches = {}; W.wd.watches = {}
  W.Check.fingerprint(day, aN, bN)
  local bt = W.wd.batches[#W.wd.batches]
  local w = bt.items[1].w
  w.host = {}; for _, r in ipairs(host) do w.host[#w.host + 1] = { t = 2000 + r[1], v = r[2] }; w.seen[r[2]] = w.seen[r[2]] or (2000 + r[1]) end
  w.friend = { { t = 2000, v = "60" } }; for _, r in ipairs(friend) do w.friend[#w.friend + 1] = { t = 2000 + r[1], v = r[2] } end
  W.fpFinish(table.remove(W.wd.batches))
  W.miss = 0; logs = {}
  judge(day, aN, bN)
end
local reads = function(a0, a1, v) local t = {}; local x = a0; while x <= a1 + 1e-9 do t[#t + 1] = { x, v(x) }; x = x + 0.2 end; return t end
-- proof on: the host's reads cover the 3 s before; it had 60 from 0.7 s before this copy's sample (the day-327 shape)
run(400, reads(-3.0, 4.0, function(x) return x < -0.7 and "50" or "60" end), reads(0.2, 4.0, function() return "60" end))
check(W.miss == 0 and seen("fingerprint day 400: silver:50/60, the 3 s check of that value"), "a value the host had 0.7 s before this copy's sample: not a difference")
-- proof off: the host's first read comes 0.3 s after this copy's sample: the sample itself is unverified
run(401, reads(0.3, 4.0, function() return "60" end), reads(0.2, 4.0, function() return "60" end))
check(W.miss == 0, "the host's reads start after the sample (proof off): unverified with a match at 0.4 s: cleared (lane 86's rule)")
-- a real difference: the host kept 50 throughout
run(402, reads(-3.0, 4.0, function() return "50" end), reads(0.2, 4.0, function() return "60" end))
check(W.miss == 1, "the host never had 60: counted")
-- the mod put it right within 3 s: 60 (never the host's) until 1 s, then 50
run(403, reads(-3.0, 4.0, function() return "50" end), reads(0.2, 4.0, function(x) return x < 1.0 and "60" or "50" end))
check(W.miss == 1, "a foreign value put right within 3 s: counted")
print("[the logged rows of l82z (proof off) and l82q (proof on), replayed]")
-- each: the flags finish() logged for that day's only row; expected: clear or count
local replay = {
  { 342, "R", "hof:1", { ok = false, unknown = true, first = "2.238" }, "wealth@hof:256/291", true, "l82z day 342 wealth: unverified, match at 2.238 s, past 0" },
  { 432, "R", "hof:1", { ok = false, unknown = true, first = "2.980" }, "wealth@hof:755/760", true, "l82z day 432 wealth: unverified, match at 2.980 s" },
  { 402, "Q", "B", { ok = false, unknown = true, first = "-" }, "soldiersB:29/18", false, "l82z day 402 soldiers: no match: counted" },
  { 338, "B", "18@10345,-8438", { ok = false, unknown = true, first = "0.562", f = "built" }, "B", true, "l82z day 338 B: unverified, match at 0.562 s" },
  { 386, "R", "hof:1", { ok = true, first = "0.000" }, "wealth@hof:438/442", true, "l82q day 386 wealth: settled" },
  { 408, "Q", "B", { ok = true, first = "0.000" }, "soldiersB:14/0", true, "l82q day 408 soldiers: settled" },
}
for _, r in ipairs(replay) do
  W.fpVerdict = {}; local t = r[4]
  W.fpVerdict[r[1] .. "|" .. r[2]] = { done = true, items = { [r[3] .. "|" .. (t.f or "value")] = { k = r[3], f = t.f or "value", ok = t.ok, past = false, foreign = false, stale = false, unknown = t.unknown, first = t.first } } }
  local v = W.fpVerdictOf(r[1], r[5])
  check((v == "clear") == r[6], r[7] .. " -> " .. tostring(v))
end
print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("desk test failed") end
