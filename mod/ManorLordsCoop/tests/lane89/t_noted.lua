-- Desk test (lane 89, task 89 item 3): a section kept by its module's notes only (cfg.proofNoted, not in the extra pass)
-- gets no made-up "not there" reads (coop_world.lua notedOnly, proofPut, proofReads). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_noted.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 88's t_fd_note.lua's) The case of r29final day 309 (pt 3@9702,7157 timePct): the host's row had
-- no note in the kept reads, so every kept round end said "not there", and a friend's reading of the host's old value
-- 0.28 s before the host's first note was judged "stale". Checked: a noted-only row with no note gives no reads; its
-- first note brings no made-up "not there" at the round ends before it; a friend's own series gets no made-up zeros;
-- the same section in the extra pass, or the switch off (cfg.proofNotedFix = false): the reads of before.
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
local garden = obj({ type = 3, ownerPawn = lord, lv = 1, onFire = false, sleep = false, Inventory = {}, numStoredGeneric = 0, numStoredLarge = 0,
  numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
  bRotateCrops = true, fieldOperationMode = 3, forceHarvest = true, field_ploughingPerc = 0.9, field_sowingPerc = 0.9, field_growingPerc = 0,
  field_harvestingPerc = 0.3, field_numReadyToHarvest = 196, field_numUnplowed = 180, field_numSown = 196, yield = 9, plannedHarvest_PredictedYield = 0,
  plannedHarvest_DaysLeft = 0, cropType2 = 0, cropType3 = 0, fieldWorkersNeeded = 0,
  K2_GetActorLocation = function() return { X = 93180, Y = -83300, Z = 0 } end, GetType = function(self) return self.type end,
  IsConstructed = function() return true end, getNumActiveWorkerFamilies = function() return 1 end, getNumResidingFamilies = function() return 1 end })
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 0, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 16 },
    regions = { region }, buildingArr = { garden } }) }
local key = "3@9318,-8330"
local id = "fd~" .. key .. "~field_numSown"

-- the host: rounds every 0.25 s from 100.0 for 3 s, NO note of the field (fd is noted only); then one note at 103.0
local function run(extra, fixOff)
  S.worlds = S.worlds + 1; S.role = "host"; rows, sent = {}, {}; t = 100
  garden.field_numSown = 196
  W.prepare(S); W.me = lord.GetAddress(); W.day = 371
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofNoted = "fd pt rr"
  W.cfg.proofExtraSecs = extra and "fd" or ""; W.cfg.proofExtraEvery = 0.4
  if fixOff then W.cfg.proofNotedFix = false else W.cfg.proofNotedFix = nil end
  for i = 0, 60 do t = 100 + i * 0.05; check.tick(S) end
  local h0 = {}; local n0 = check.proofServe(id, "fd", key, "field_numSown", h0)
  t = 103.0; W.proofNote(garden, nil, "fd")
  local h1 = {}; local n1 = check.proofServe(id .. "#2", "fd", key, "field_numSown", h1)
  return n0, n1, h1
end
local n0, n1, h1 = run(false, false)
ok(n0 == 0, "a noted-only row with no note in the kept reads: no reads served (" .. tostring(n0) .. "; before the fix one '0' at every kept round end)")
local times = {}; for tt in pairs(h1) do times[#times + 1] = tt end
ok(n1 == 1 and h1[103.0] ~= nil and h1[103.0][1]:find("=196", 1, true) ~= nil, "its first note: that read alone, no made-up 'not there' at the round ends before it (" .. tostring(n1) .. " read(s))")
-- the friend: its own series (proofFill) gets no made-up zeros for a noted-only row
S.role = "friend"; S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 200
W.prepare(S); W.me = lord.GetAddress(); W.cfg.proofExtraSecs = ""
Coop.men = { hostClock = function() return t, true end }
for i = 0, 60 do t = 200 + i * 0.05; check.tick(S) end
local w = { s = "fd", k = key, f = "field_numSown", friend = {}, host = {}, seen = {} }
check.proofFill(w, 200.5)
ok(#w.friend == 0, "a friend's own series of a noted-only row with no note: no made-up zeros (" .. #w.friend .. ")")
Coop.men = nil
-- the same section in the extra pass: its rows are read, so "not there" is a real read, as before
local e0 = run(true, false)
ok(e0 > 0, "fd in the extra pass: the row's reads come from the pass (" .. tostring(e0) .. ")")
-- the switch off: the reads of before (one 'not there' at every kept round end)
local f0 = run(false, true)
ok(f0 > 0, "cfg.proofNotedFix = false: the made-up reads of before (" .. tostring(f0) .. ")")
W.cfg.proofNotedFix = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
