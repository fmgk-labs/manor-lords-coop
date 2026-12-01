-- Desk test (lane 89, task 89 item 5): the host's timing proof reads a site's rows again in every tick (cs bar; the
-- lord's B and C rows) until it is finished or gone, and a row that changed is dated at that tick (coop_world.lua
-- proofSites; cfg.proofSitesEvery, the session check sets 0 on the host). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_sites.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- The cases of l89c: a friend's bar 0.5 on a rival site (day 409) between the host's reads of 0.4 and 0.6 0.38 s
-- apart, and the lord's saw pit finishing 75 ms from the host's read (day 336): both left at the read resolution.
local t, rows, sent, mod = 0, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end,
    send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local check
for i = 1, 60 do local name, v = debug.getupvalue(mod.onMessage, i); if name == "Check" then check = v; break end end
assert(check and check.proofTick and check.proofServe, "the proof is not in the module")
local W = Coop.world
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local rival = obj({ isBandit = false, getPawnSetupIndex = function() return 1 end })
local function building(typ, x, y, owner, site)
  return obj({ type = typ, ownerPawn = owner, lv = 1, onFire = false, sleep = false, Inventory = {}, workers = 1, numActiveWorkerFamilies = 1,
    assignedFamilyIDs = {}, occupantFamilyIDs = {}, buildPriority = 4, secondaryPriority = 0, stockFuelFor = 0, upgradesDone = {}, Extensions = {},
    artisanJob = 0, isBeingUpgraded = false, constructionGoods = {}, built = not site, progress = 0.2,
    numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
    K2_GetActorLocation = function() return { X = x * 10, Y = y * 10, Z = 0 } end, GetType = function(self) return self.type end,
    IsConstructed = function(self) return self.built end, getConstructionProgress = function(self) return self.progress end,
    getNumActiveWorkerFamilies = function(self) return self.workers end, getNumResidingFamilies = function() return 0 end })
end
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local arr = {}
local S = { role = "host", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { region }, buildingArr = arr, unitArr = {} }) }
-- the history the host would serve of a field: the read times, sorted, with the value
local function served(s, k, f, tag)
  local h = {}; check.proofServe(tag .. s .. k .. f, s, k, f, h)
  local ts = {}; for tt, items in pairs(h) do ts[#ts + 1] = { t = tt, v = items[1]:match("=(.*)$") } end
  table.sort(ts, function(a, b) return a.t < b.t end)
  return ts
end
local function firstAt(list, v, from) for _, e in ipairs(list) do if e.t >= (from or -1e9) and e.v == v then return e.t end end end
-- one run: 3 s of ticks every 16 ms; the rival's bar goes 0.4 -> 0.5 at 101.300 and 0.5 -> 0.6 at 101.500 (0.2 s, between
-- two of the rounds' reads); the lord's saw pit gets a good at 101.700 and is finished at 102.004; a second rival site
-- is taken out at 102.200
local function run(every, tag, fw)
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  W.prepare(S); W.me = lord.GetAddress(); W.day = 336
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""
  W.cfg.proofSitesEvery = every
  for i = #arr, 1, -1 do arr[i] = nil end
  local site = building(97, 864, 832, rival, true); site.progress = 0.4
  local pit = building(18, 1034, -843, lord, true); pit.progress = 0.9
  local gone = building(30, 924, 784, rival, true); gone.progress = 0.1
  arr[1], arr[2], arr[3] = site, pit, gone
  local stamp = {}
  for i = 0, 187 do
    t = 100 + i * 0.016
    if not stamp.a and t >= 101.3 then site.progress = 0.5; stamp.a = t end
    if not stamp.b and t >= 101.5 then site.progress = 0.6; stamp.b = t end
    if not stamp.c and t >= 101.7 then pit.Inventory = { { Type = 27, amt = 1 } }; stamp.c = t end
    if not stamp.d and t >= 102.0 then pit.built = true; pit.progress = 1; stamp.d = t end
    if not stamp.e and t >= 102.2 then gone.live = false; table.remove(arr, 3); stamp.e = t end
    W.frameWall = fw and (t - fw) or nil                   -- (round 14) the host's frame began fw s before this read
    check.tick(S)
  end
  return stamp, {
    cs = served("cs", "97@864,832", "progress", tag), built = served("B", "18@1034,-843", "built", tag),
    goods = served("C", "18@1034,-843", "g27", tag), csPit = served("cs", "18@1034,-843", "progress", tag),
    csGone = served("cs", "30@924,784", "progress", tag), sites = W.wd.proof and W.wd.proof.sites,
    blBuilt = served("bl", "18@1034,-843", "built", tag),
  }
end
local st, h = run(0, "on")
local a5, a6 = firstAt(h.cs, "0.5"), firstAt(h.cs, "0.6")
ok(a5 and math.abs(a5 - st.a) < 1e-6, string.format("1. the rival site's bar 0.5: dated at the tick it came (%.3f; came %.3f)", a5 or -1, st.a))
ok(a6 and math.abs(a6 - st.b) < 1e-6, string.format("1. ... and 0.6 (%.3f; came %.3f)", a6 or -1, st.b))
local g1 = firstAt(h.goods, "1")
ok(g1 and math.abs(g1 - st.c) < 1e-6, string.format("2. the lord's site's good: dated at the tick it came (%.3f; came %.3f)", g1 or -1, st.c))
local b1 = firstAt(h.built, "1")
ok(b1 and math.abs(b1 - st.d) < 1e-6, string.format("3. the saw pit's finish (B built 1): dated at the tick it came (%.3f; came %.3f)", b1 or -1, st.d))
local c0 = firstAt(h.goods, "absent", st.c + 1e-6)
ok(c0 and math.abs(c0 - st.d) < 1e-6, string.format("3. ... its site goods 'not there' at that tick (%.3f)", c0 or -1))
local l1 = firstAt(h.blBuilt, "1", st.c)
ok(l1 and math.abs(l1 - st.d) < 1e-6, string.format("3. ... its bl row's built flag 1 at that tick (%.3f)", l1 or -1))
local p0 = firstAt(h.csPit, "0", st.c)                    -- (a sparse row not there reads as its zero row: bar 0)
ok(p0 and math.abs(p0 - st.d) < 1e-6, string.format("3. ... its bar 'not there' at that tick (%.3f)", p0 or -1))
local e0 = firstAt(h.csGone, "0", 101)
ok(e0 and math.abs(e0 - st.e) < 1e-6, string.format("4. a site taken out: its bar 'not there' at the tick it went (%.3f; went %.3f)", e0 or -1, st.e))
local n = 0; for _, e in ipairs(h.cs) do if e.t > 100.5 then n = n + 1 end end
ok(n < 40, string.format("5. only the changes go into the kept reads beside the rounds' (%d reads of the bar in 2.5 s, 156 ticks)", n))
ok(h.sites and h.sites["97@864,832"] and not h.sites["18@1034,-843"] and not h.sites["30@924,784"], "6. the finished and the gone sites are no longer read in every tick; the open one is")
-- the switch off: the rounds alone (the bar's 0.5 dated at a round's read, later than it came, or never)
local st2, h2 = run(-1, "off")
local o5 = firstAt(h2.cs, "0.5")
ok((not o5) or o5 - st2.a > 0.01, string.format("7. cfg.proofSitesEvery = -1: the rounds alone (0.5 first read %s after it came)", o5 and string.format("%.3f s", o5 - st2.a) or "never"))
ok(not (h2.sites and next(h2.sites)), "7. ... and no site is kept for the tick reads")
-- 8. (after l89d) an open site's unchanged bar: kept at least every cfg.proofSitesBeat s (0.25), but not told again
do
  local st3, h3 = run(0, "beat")
  local n, prev, maxGap = 0, nil, 0
  for _, e in ipairs(h3.cs) do if e.t > 102.3 and e.t < 103.0 then n = n + 1; if prev then maxGap = math.max(maxGap, e.t - prev) end; prev = e.t end end
  ok(maxGap <= 0.3, string.format("8. the unchanged bar between 102.3 and 103.0: reads at most %.2f s apart (%d reads)", maxGap, n))
end
-- 9. (lane 89, round 3, item 7) on a FRIEND too: the lord's regions' rows in every tick, and the fingerprint's R row
--    (a change of the region's wealth dated in that tick; the rounds read one region a step)
do
  S.role = "friend"; S.worlds = S.worlds + 1; t = 200
  W.prepare(S); W.me = lord.GetAddress(); W.day = 401
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""; W.cfg.proofRegionsEvery = 0
  arr[1], arr[2], arr[3] = nil, nil, nil
  local changedAt
  for i = 0, 100 do
    t = 200 + i * 0.016
    if not changedAt and t >= 200.9 then region.regionalWealth = 254; changedAt = t end
    check.tick(S)
  end
  local hR = {}; check.proofServe("R~hof:1" .. tostring(math.random()), "R", "hof:1", "value", hR)
  local at254; for tt, items in pairs(hR) do if items[1]:find("=254", 1, true) and (not at254 or tt < at254) then at254 = tt end end
  ok(at254 and math.abs(at254 - changedAt) < 1e-6, string.format("9. a friend: the R row's wealth 254 dated at the tick it came (%.3f; came %.3f)", at254 or -1, changedAt))
  W.cfg.proofRegionsEvery = nil; S.role = "host"
end
-- 10. (lane 89, round 6) a RIVAL's town in the regions' tick reads too (l89m day 367, ap zwei problems: the rounds' reads
--     0.63 s apart), and kept out of the lord's R row; 11. the M row (merchants) dated in the tick a list's length changed
--     (l89m day 378)
local zwei = obj({ ownerPawn = rival, regionUniqueTag = { ToString = function() return "zwei" end }, workerFamilies = {},
  regionalWealth = 77, Approval = 40, publicOrder = 30, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  summedApprovalFactors = {}, summedPublicOrderFactors = {}, problems = { 1 },
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local function runRival(allOn, tag)
  S.role = "host"; S.worlds = S.worlds + 1; t = 300
  S.eng.regions = { region, zwei }; zwei.problems = { 1 }; S.eng.livestockMerchants = {}
  W.prepare(S); W.me = lord.GetAddress(); W.day = 367
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""; W.cfg.proofRegionsEvery = 0
  W.cfg.proofRegionsAll = allOn
  arr[1], arr[2], arr[3] = nil, nil, nil
  local pAt, mAt
  for i = 0, 125 do
    t = 300 + i * 0.016
    if not pAt and t >= 300.9 then zwei.problems = { 1, 2 }; pAt = t end
    if not mAt and t >= 301.3 then S.eng.livestockMerchants = { obj({}) }; mAt = t end
    check.tick(S)
  end
  local ap = served("ap", "zwei", "problems", tag)
  local hR = {}; check.proofServe("R~zwei:1" .. tag, "R", "zwei:1", "value", hR)
  local m = served("M", "2", "value", tag)
  W.cfg.proofRegionsEvery = nil; W.cfg.proofRegionsAll = nil; S.eng.regions = { region }
  return pAt, mAt, ap, hR, m
end
do
  local pAt, mAt, ap, hR, m = runRival(nil, "rv")
  local a2 = firstAt(ap, "2")
  ok(a2 and math.abs(a2 - pAt) < 1e-6, string.format("10. a rival's town: its problems 2 dated at the tick they came (%.3f; came %.3f)", a2 or -1, pAt))
  local inR = false; for _, items in pairs(hR) do if not items[1]:find("=absent", 1, true) then inR = true end end
  ok(not inR, "10. ... the rival's region is not in the lord's R row")
  local m1 = firstAt(m, "1")
  ok(m1 and math.abs(m1 - mAt) < 1e-6, string.format("11. the M row's livestock merchants 1 dated at the tick he came (%.3f; came %.3f)", m1 or -1, mAt))
  local prev, gap = nil, 0
  for _, e in ipairs(m) do if e.t > mAt + 0.05 and e.t < 301.95 then if prev then gap = math.max(gap, e.t - prev) end; prev = e.t end end
  ok(prev and gap <= 0.3, string.format("11. ... and kept while unchanged: reads at most %.2f s apart (lane 82's l82i1: 0.7 s)", gap))
  local pAt2, _, ap2 = runRival(false, "rv0")
  local b2 = firstAt(ap2, "2")
  ok((not b2) or b2 - pAt2 > 0.01, string.format("10. cfg.proofRegionsAll = false: the rival's row by the rounds alone (%s after it came)", b2 and string.format("%.3f s", b2 - pAt2) or "never"))
end
-- 12. (lane 89, round 14, item 4: cs 307 of l89y, a friend's bar 11 ms before the host's read) the tick reads dated at the
--     host's frame start (W.frameWall, the world tick's): here the frame began 0.01 s before the read (ticks 0.016 s apart)
do
  S.role = "host"
  local st4, h4 = run(0, "frame", 0.01)
  local f5 = firstAt(h4.cs, "0.5")
  ok(f5 and math.abs(f5 - (st4.a - 0.01)) < 1e-6, string.format("12. the bar 0.5 dated at the host's frame start (%.3f; the read %.3f, its frame 0.01 s before)", f5 or -1, st4.a))
  -- the site's other rows stay at the read (the host's mod may change them in its tick): the saw pit's finish, B built 1
  local b4 = firstAt(h4.built, "1")
  ok(b4 and math.abs(b4 - st4.d) < 1e-6, string.format("12. the other rows at the read: B built 1 at %.3f (came %.3f), not at the frame start", b4 or -1, st4.d))
  W.cfg.sitesAtFrame = false
  local st5, h5 = run(0, "frame0", 0.01)
  local g5 = firstAt(h5.cs, "0.5")
  ok(g5 and math.abs(g5 - st5.a) < 1e-6, string.format("12. cfg.sitesAtFrame = false: at the read as before (%.3f; read %.3f)", g5 or -1, st5.a))
  W.cfg.sitesAtFrame = nil; W.frameWall = nil
end
W.cfg.proofSitesEvery = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
