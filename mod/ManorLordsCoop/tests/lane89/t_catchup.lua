-- Desk test (lane 89, round 10, item 3: pt timePct, l89u day 382): THE TIMING PROOF'S EXTRA PASS READS EVERY ROW AGAIN
-- WITHIN ABOUT 0.4 S (coop_world.lua proofExtra, cfg.proofExtraCatchUp). l89u: the friend's two reads of
-- pt 8@9328,7620 0.76 s apart with no stall (its cycle at 16 ms a tick took that long): the reading "unverified". A cycle
-- older than cfg.proofExtraCatchUp s now ends in its tick. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_catchup.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (lane 89's t_newrows.lua harness; the clock moves 0.4 ms at every look, so a tick's budget runs out as in the game)
local t, calls, rows, sent, mod = 0, 0, {}, {}, nil
os.clock = function() calls = calls + 1; return t + calls * 0.0004 end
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
local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local function building(typ, x, y, fams)
  return obj({ type = typ, ownerPawn = lord, lv = 1, onFire = false, sleep = false, Inventory = {}, workers = 1, numActiveWorkerFamilies = fams,
    assignedFamilyIDs = {}, occupantFamilyIDs = {}, buildPriority = 4, secondaryPriority = 0, stockFuelFor = 0, upgradesDone = {}, Extensions = {},
    artisanJob = 0, isBeingUpgraded = false, constructionGoods = {},
    numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
    K2_GetActorLocation = function() return { X = x * 10, Y = y * 10, Z = 0 } end, GetType = function(self) return self.type end,
    IsConstructed = function() return true end, getNumActiveWorkerFamilies = function(self) return self.workers end, getNumResidingFamilies = function() return 0 end })
end
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local arr = {}
for i = 1, 120 do arr[i] = building(89, 300 + i * 10, 400, 1) end
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { region }, buildingArr = arr, unitArr = {} }) }
local LAST = "89@" .. (300 + 120 * 10) .. ",400"
local function run(catchUp, role)
  S.role = role or "friend"
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100; calls = 0
  W.prepare(S); W.me = lord.GetAddress(); W.day = 382
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = "bw"; W.cfg.proofExtraEvery = 0.4; W.cfg.proofExtraMs = 2
  W.cfg.proofExtraCatchUp = catchUp
  for i = 0, 150 do t = 100 + i * 0.066; calls = 0; check.tick(S) end         -- 10 s at 15 frames a second
  local h = {}; check.proofServe("bw~" .. LAST .. "~numActiveWorkerFamilies" .. tostring(catchUp), "bw", LAST, "numActiveWorkerFamilies", h)
  local ts = {}; for tt in pairs(h) do if tt >= 103 then ts[#ts + 1] = tt end end
  table.sort(ts)
  local gap = 0; for i = 2, #ts do gap = math.max(gap, ts[i] - ts[i - 1]) end
  return #ts, gap
end
local nd, gd = run(nil)
ok(gd > 0.6, string.format("0. the default (off since l89v / l89w): as before, the longest gap %.2f s", gd))
local n1, g1 = run(0.25)
ok(n1 >= 10 and g1 <= 0.55, string.format("1. a friend, 120 buildings at 2 ms a tick, the catch-up at 0.25 s: the last row read %d times in 7 s, the longest gap %.2f s", n1, g1))
local n0, g0 = run(0)
ok(g0 > 0.6, string.format("2. cfg.proofExtraCatchUp = 0 (as before): the longest gap %.2f s (over the 0.6 s the check needs)", g0))
local nh, gh = run(0.25, "host")
ok(gh > 0.6, string.format("3. on the host: no catch-up (its cycles are not ended in one slice; cfg.proofExtraCatchUpHost): the longest gap %.2f s, as before", gh))
W.cfg.proofExtraCatchUpHost = true
local nh2, gh2 = run(0.25, "host")
ok(gh2 <= 0.55, string.format("4. cfg.proofExtraCatchUpHost = true: the host too (%.2f s)", gh2))
W.cfg.proofExtraCatchUpHost = nil
W.cfg.proofExtraCatchUp = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
