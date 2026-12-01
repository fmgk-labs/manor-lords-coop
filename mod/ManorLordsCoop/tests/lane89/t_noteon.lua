-- Desk test (lane 89, round 16: lane 82's l82s2 day 293, bd 3@8628,6665 distributedGoods "unverified": the host's
-- facts-module notes of the bd row were refused, bd:secOff 5, while the check's extra pass was not on yet) A MODULE'S
-- NOTE BEFORE THE EXTRA PASS switches its section on as a noted section (coop_world.lua W.proofNote; switch
-- Coop.world.cfg.proofNoteOn). (The harness is lane 88's t_fd_note.lua's.) No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_noteon.lua mod/ManorLordsCoop/Scripts/coop_world.lua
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
assert(check and check.proofTick, "the proof is not in the module")
local pass = 0
local function ok(c, what) assert(c, "FAIL " .. what); pass = pass + 1; print("PASS " .. what) end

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
local bare = obj({ type = 89, ownerPawn = lord, lv = 1, onFire = false, sleep = false, Inventory = {}, numStoredGeneric = 0, numStoredLarge = 0,
  numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
  bRotateCrops = true, fieldOperationMode = 0, forceHarvest = false, field_ploughingPerc = 0, field_sowingPerc = 0, field_growingPerc = 0,
  field_harvestingPerc = 0, field_numReadyToHarvest = 0, field_numUnplowed = 0, field_numSown = 0, yield = 0, plannedHarvest_PredictedYield = 0,
  K2_GetActorLocation = function() return { X = 3000, Y = 4000, Z = 0 } end, GetType = function(self) return self.type end,
  IsConstructed = function() return true end, getNumActiveWorkerFamilies = function() return 1 end, getNumResidingFamilies = function() return 0 end })
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 0, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 16 },
    regions = { region }, buildingArr = { garden, bare } }) }
local key = "3@9318,-8330"

local function run(off)
  S.worlds = S.worlds + 1; S.role = "host"; rows, sent = {}, {}; t = 100
  Coop.world.prepare(S); Coop.world.me = lord.GetAddress(); Coop.world.day = 293
  Coop.world.cfg.proof = true; Coop.world.cfg.proofMs = 4; Coop.world.cfg.proofExtraSecs = nil; Coop.world.cfg.proofExtraEvery = nil
  if off then Coop.world.cfg.proofNoteOn = false else Coop.world.cfg.proofNoteOn = nil end
  for i = 0, 20 do t = 100 + i * 0.05; check.tick(S) end         -- the rounds run (the default sections)
  local Pr = Coop.world.wd.proof
  local wasOn = Pr.secOn.bd == true
  t = 101.53
  local noted = Coop.world.proofNote(garden, nil, "bd")             -- the facts module's note of the house's goods
  local h = Pr.hist["bd~" .. key]
  local miss = (Coop.world.noteMiss or {})["bd:secOff"] or 0
  Coop.world.noteMiss = nil
  return wasOn, noted, h, miss, Pr
end
local wasOn, noted, h, miss, Pr = run(false)
ok(wasOn == false, "bd is not a section of the rounds before the extra pass (as in the check's first day)")
ok(noted == true and h ~= nil and h.n >= 1 and math.abs(h.t[h.n] - 101.53) < 1e-6 and miss == 0, "the note is taken, dated at its own moment (" .. tostring(h and h.t[h and h.n or 1]) .. ")")
ok(Pr.secOn.bd == true and Pr.noted.bd == true, "bd is now a noted section (its dated values are its notes only)")
local inRounds = false; for _, s in ipairs(Pr.secs.building) do if s == "bd" then inRounds = true end end
ok(not inRounds, "the rounds still do not read bd (no new cost)")
local wasOn2, noted2, h2, miss2 = run(true)
ok(wasOn2 == false and noted2 == false and h2 == nil and miss2 == 1, "the control (cfg.proofNoteOn = false): refused as before (bd:secOff " .. miss2 .. ")")
Coop.world.cfg.proofNoteOn = nil
print("RESULT: " .. pass .. " passed, 0 failed")
