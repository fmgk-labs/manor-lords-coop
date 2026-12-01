-- Desk test (lane 89, task 89 item 5): (1) a building row first seen by the host's extra pass is dated "not there" at
-- every kept cycle end, not only the cycle before (coop_world.lua proofExtra, Pr.xends; cfg.proofNewRows); (2) the host
-- previews "not there" (W PRE ...=!) the rows of a building its new day sample did not read (Check.noteGone at the end
-- of the sample's building phase; cfg.previewGone). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_newrows.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- The cases of l89c: the rows of a new rival site 30@9240,7840 (day 322), a camp and a pile had one host read in the 3 s
-- before a friend's first reading; the rival's 42@10000,6520, gone on the host, was asked for only at the comparison.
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
local hut = building(89, 300, 400, 1)
local arr = { hut }
local S = { role = "host", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { region }, buildingArr = arr, unitArr = {} }) }
-- 1. the extra pass: a building that comes 3 s in; its bw row's kept reads of the 3 s before it came
local function run(newRows)
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  W.prepare(S); W.me = lord.GetAddress(); W.day = 371
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = "bw"; W.cfg.proofExtraEvery = 0.4; W.cfg.proofExtraMs = 40
  W.cfg.proofNewRows = newRows
  for i = #arr, 2, -1 do arr[i] = nil end
  for i = 0, 100 do
    t = 100 + i * 0.05
    if i == 60 then arr[2] = building(30, 924, 784, 2) end           -- the new site, at 103.0
    check.tick(S)
  end
  local h = {}; check.proofServe("bw~30@924,784~numActiveWorkerFamilies" .. tostring(newRows), "bw", "30@924,784", "numActiveWorkerFamilies", h)
  local before = 0; for tt in pairs(h) do if tt >= 100.0 and tt < 103.0 then before = before + 1 end end
  return before
end
local n1 = run(nil)
ok(n1 >= 5, "1. a new building's row: 'not there' at every kept cycle end of the 3 s before it came (" .. n1 .. " reads)")
local n0 = run(false)
ok(n0 <= 1, "1. cfg.proofNewRows = false: one, at the cycle before, as before (" .. n0 .. ")")
W.cfg.proofNewRows = nil; W.cfg.proofExtraSecs = ""
-- 2. the host's sample: the building of its last sample it did not read now is previewed "not there"
S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 200
W.prepare(S); W.me = lord.GetAddress(); W.day = 380
W.wd.sent = { bw = { ["89@300,400"] = "1|0|0|4|0|0|0|0|0|false|0", ["42@1000,652"] = "3|3|0|4|0|0|0|0|0|false|0" }, bl = { ["42@1000,652"] = "A2|1|1|false|false" } }
local P = { tag = "381", times = {}, dup = 0, keyOf = {}, own = {}, bl = {}, bw = {} }
for _, s in ipairs({ "bs", "hv", "an", "bd", "bx", "fd", "cs", "mt", "pt", "ex" }) do P[s] = {} end
P.bw["89@300,400"] = "1|0|0|4|0|0|0|0|0|false|0"; P.times["building/89@300,400"] = 200
check.noteGone(P, "building")
check.tick(S)
local pre = table.concat(sent, " | ")
ok(pre:find("W PRE 381 ", 1, true) and pre:find("bw~42@1000,652=!", 1, true) and pre:find("bl~42@1000,652=!", 1, true), "2. the gone building's rows previewed 'not there' (" .. pre:sub(1, 160) .. ")")
ok(not pre:find("89@300,400", 1, true), "2. ... the one this sample read: not")
-- 3. (after l89d) a building gone: its extra-pass rows "not there" at EVERY cycle end while kept (cfg.proofGoneRows)
local function goneRun(every)
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 300
  W.prepare(S); W.me = lord.GetAddress(); W.day = 305
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = "bw"; W.cfg.proofExtraEvery = 0.4; W.cfg.proofExtraMs = 40
  W.cfg.proofGoneRows = every
  for i = #arr, 2, -1 do arr[i] = nil end
  arr[2] = building(4, 950, 776, 3)
  for i = 0, 100 do
    t = 300 + i * 0.05
    if i == 40 then arr[2].live = false; arr[2] = nil end             -- demolished at 302.0
    check.tick(S)
  end
  local h = {}; check.proofServe("gone" .. tostring(every), "bw", "4@950,776", "numActiveWorkerFamilies", h)
  local n = 0; for tt, items in pairs(h) do if tt > 302.0 and items[1]:find("=absent", 1, true) then n = n + 1 end end
  return n
end
local g1 = goneRun(nil)
ok(g1 >= 4, "3. a gone building's extra rows: 'not there' at every cycle end of the 3 s after it went (" .. g1 .. ")")
local g0 = goneRun(false)
ok(g0 <= 1, "3. ... cfg.proofGoneRows = false: once, as before (" .. g0 .. ")")
W.cfg.proofGoneRows = nil; W.cfg.proofExtraSecs = ""
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
