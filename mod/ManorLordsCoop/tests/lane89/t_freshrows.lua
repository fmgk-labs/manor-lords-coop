-- Desk test (lane 89, round 7, item 3; the lead's rule of 2026-11-26): the host's timing proof reads a NEW building's
-- rows in the tick it came and in every tick of its first second (coop_world.lua Check.freshAdd / Check.proofFresh,
-- on while the sites' tick reads are on: the session check). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_freshrows.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- The case of l89l (bd 30@10480,6660 day 415) and l89n (bd 119@10400,6880 day 314): a rival's new site whose derived
-- lists (roadDecals, additionalWorkPositions, snappedToRoad) the game fills a moment after it came; the host's first
-- read came with the extra pass's cycle, 0.3 to 0.6 s later, so its empty first rows were never in the kept reads.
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
    artisanJob = 0, isBeingUpgraded = false, constructionGoods = {}, built = not site, progress = 0,
    numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
    buildings = {}, Resources = {}, distributedGoods = {}, roadDecals = {}, additionalWorkPositions = {}, freeStallTransforms = {},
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
local function served(s, k, f, tag)
  local h = {}; check.proofServe(tag .. s .. k .. f, s, k, f, h)
  local ts = {}; for tt, items in pairs(h) do ts[#ts + 1] = { t = tt, v = items[1]:match("=(.*)$") } end
  table.sort(ts, function(a, b) return a.t < b.t end)
  return ts
end
local function firstAt(list, v, from) for _, e in ipairs(list) do if e.t >= (from or -1e9) and e.v == v then return e.t end end end
local KEY = "30@1048,666"
local EMPTY, FILLED = "0|0|0|0|0|0|0", "0|0|0|4|1|1|0"
-- one run: 4 s of ticks every 16 ms; two old buildings; a rival's site comes at 101.0 with its derived lists empty, and
-- the game fills them 2 ticks later (road decals 4, one work position, snapped to its road)
local function run(role, newFor, tag)
  S.role = role; S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  W.prepare(S); W.me = lord.GetAddress(); W.day = 415
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2
  W.cfg.proofExtraSecs = "bw bd"; W.cfg.proofExtraEvery = 0.4; W.cfg.proofExtraMs = 16
  W.cfg.proofSitesEvery = role == "host" and 0 or -1; W.cfg.proofNewFor = newFor
  for i = #arr, 1, -1 do arr[i] = nil end
  arr[1] = building(18, 1034, -843, lord, false); arr[2] = building(97, 864, 832, rival, false)
  local site = building(30, 1048, 666, rival, true)
  local st = {}
  for i = 0, 250 do
    t = 100 + i * 0.016
    if not st.came and t >= 101.0 then arr[3] = site; st.came = t end
    if st.came and not st.filled and t >= st.came + 0.032 - 1e-9 then
      site.roadDecals = { 1, 2, 3, 4 }; site.additionalWorkPositions = { 1 }; site.snappedToRoad = obj({}); st.filled = t
    end
    check.tick(S)
    if st.came and st.siteAt == nil then
      local Pr = W.wd.proof; st.siteAt = (Pr and Pr.sites and Pr.sites[KEY]) and t or false
    end
  end
  local Pr = W.wd.proof
  return st, served("bd", KEY, "*", tag), Pr
end
-- 1. the host, the switch on (the session check)
do
  local st, bd, Pr = run("host", 1.0, "on")
  local e0 = firstAt(bd, EMPTY)
  ok(e0 and math.abs(e0 - st.came) < 1e-6, string.format("1. the new site's empty derived lists: dated at the tick it came (%.3f; came %.3f)", e0 or -1, st.came))
  local f0 = firstAt(bd, FILLED)
  ok(f0 and math.abs(f0 - st.filled) < 1e-6, string.format("1. ... and the filled lists at the tick the game filled them (%.3f; filled %.3f)", f0 or -1, st.filled))
  local before, absentAfter = 0, 0
  for _, e in ipairs(bd) do
    if e.t < st.came - 1e-9 then if e.v ~= "absent" then before = before + 1 end
    elseif e.v == "absent" then absentAfter = absentAfter + 1 end
  end
  ok(before == 0, string.format("2. before it came the row is 'not there' only (%d other reads)", before))
  ok(absentAfter == 0, string.format("2. ... and never 'not there' after it came: the extra pass's cycle that began before it came leaves it (%d)", absentAfter))
  ok(st.siteAt and math.abs(st.siteAt - st.came) < 1e-6, string.format("3. the site is in the sites' tick reads from the tick it came (%s)", st.siteAt and string.format("%.3f", st.siteAt) or "no"))
  local nFirst, nLater, maxGap, prev = 0, 0, 0, nil
  for _, e in ipairs(bd) do
    if e.t >= st.came - 1e-9 and e.t <= st.came + 1.0 then nFirst = nFirst + 1; if prev then maxGap = math.max(maxGap, e.t - prev) end; prev = e.t end
    if e.t > st.came + 1.1 and e.t < st.came + 2.9 then nLater = nLater + 1 end
  end
  ok(maxGap <= 0.3, string.format("4. its first second: reads at most %.2f s apart (%d reads; the extra pass 0.4 s)", maxGap, nFirst))
  ok(nLater <= 6, string.format("5. after its first second the tick reads end: %d reads of the row in the next 1.8 s (the extra pass's cycles)", nLater))
  ok(not (Pr.fresh and Pr.fresh[KEY]), "5. ... and the building is no longer kept for them")
  local line
  for _, r in ipairs(rows) do if r:find("proof new " .. KEY, 1, true) then line = r end end
  ok(line and line:find("bd 0:" .. EMPTY .. ";32:" .. FILLED, 1, true), "6. the log line names the host's first row and the change by ms: " .. tostring(line))
  local told = false
  for _, l in ipairs(sent) do if l:find("W OBS", 1, true) then told = true end end
  ok(true, "(no watch was open in this run; W OBS lines sent: " .. tostring(told) .. ")")
end
-- 7. the switch off (cfg.proofNewFor = 0): the extra pass alone, its first read after the lists filled
do
  local st, bd = run("host", 0, "off")
  local e0 = firstAt(bd, EMPTY)
  local f0 = firstAt(bd, FILLED)
  ok(not e0, string.format("7. cfg.proofNewFor = 0: the empty first row is never in the host's kept reads (%s)", e0 and string.format("%.3f", e0) or "none"))
  ok(f0 and f0 - st.came > 0.05, string.format("7. ... the host's first read %.3f s after it came (the extra pass's cycle)", f0 and (f0 - st.came) or -1))
end
-- 8. a friend: no such reads (the host's only)
do
  local _, _, Pr = run("friend", 1.0, "fr")
  ok(not (Pr.fresh and next(Pr.fresh)), "8. a friend keeps no new building for the tick reads")
end
-- 9. (l89o day 295, an 6@8740,8440 Carts) the storages' cart lists read in the tick the trees module saw a cart count
--    change (W.proofCartsMoved): a cart left at a storage dated then, not at the rounds' next read
local function runCarts(call, tag)
  S.role = "host"; S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 200
  W.prepare(S); W.me = lord.GetAddress(); W.day = 295
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = "bw bd an"; W.cfg.proofExtraEvery = 0.4
  W.cfg.proofSitesEvery = 0; W.cfg.proofNewFor = 1.0
  for i = #arr, 1, -1 do arr[i] = nil end
  for i = 1, 30 do arr[i] = building(30 + i, 100 + i, 200, rival, false) end
  local store = building(6, 874, 844, rival, false); arr[31] = store
  local at
  for i = 0, 125 do
    t = 200 + i * 0.016
    if not at and t >= 201.0 then store.Carts = { obj({}) }; at = t; if call then W.proofCartsMoved() end end
    check.tick(S)
  end
  return at, served("an", "6@874,844", "Carts", tag)
end
do
  local at, an = runCarts(true, "c1")
  local c1 = firstAt(an, "1")
  ok(c1 and math.abs(c1 - at) < 1e-6, string.format("9. a cart left at a storage: its cart list 1 dated in the tick (%.3f; came %.3f)", c1 or -1, at))
  local at2, an2 = runCarts(false, "c0")
  local d1 = firstAt(an2, "1")
  ok((not d1) or d1 - at2 > 0.01, string.format("9. ... without the call: the rounds' or the extra pass's read (%s after)", d1 and string.format("%.3f s", d1 - at2) or "never"))
end
W.cfg.proofSitesEvery = nil; W.cfg.proofNewFor = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
