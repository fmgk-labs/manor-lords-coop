-- Desk test (lane 89, round 7, the check): a family's row (fa) dated at the host's send of a worker list that moved it
-- (coop_world.lua W.proofNoteFam; the facts module calls it, t_famnotes.lua). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_famrow.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- The case of l89n day 305 (zwei:F6 and F20 assignedTo): the host's family reads 0.3 s apart, a friend's new
-- workplace from the host's line between them: poll limits.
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
local function building(typ, x, y, owner)
  return obj({ type = typ, ownerPawn = owner, lv = 1, onFire = false, sleep = false, Inventory = {}, numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0,
    K2_GetActorLocation = function() return { X = x * 10, Y = y * 10, Z = 0 } end, GetType = function(self) return self.type end,
    IsConstructed = function() return true end, getNumActiveWorkerFamilies = function() return 1 end, getNumResidingFamilies = function() return 0 end })
end
local house = building(8, 9605, 7353, rival)
local old, new = building(18, 9400, 7460, rival), building(8, 9600, 7300, rival)
local fams = {}
for i = 1, 6 do fams[i] = { familyHome = house, assignedTo = old, familyStall = nil, familyMembers = { 1, 2 }, ConsumptionStatus = { hunger = 0, cold = 0, ale = 0, garments = 0, footwear = 0, sickness = 0, injured = 0 } } end
local zwei = obj({ ownerPawn = rival, regionUniqueTag = { ToString = function() return "zwei" end }, workerFamilies = fams,
  regionalWealth = 77, Approval = 40, publicOrder = 30, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 12 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 6 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local arr = { house, old, new }
local S = { role = "host", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { zwei }, buildingArr = arr, unitArr = {} }) }
local function served(s, k, f, tag)
  local h = {}; check.proofServe(tag .. s .. k .. f, s, k, f, h)
  local ts = {}; for tt, items in pairs(h) do ts[#ts + 1] = { t = tt, v = items[1]:match("=(.*)$") } end
  table.sort(ts, function(a, b) return a.t < b.t end)
  return ts
end
local function firstAt(list, v, from) for _, e in ipairs(list) do if e.t >= (from or -1e9) and e.v == v then return e.t end end end
local function run(note, tag)
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  for i = 1, 6 do fams[i].assignedTo = old end
  W.prepare(S); W.me = lord.GetAddress(); W.day = 305
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""
  local movedAt, res
  for i = 0, 125 do
    t = 100 + i * 0.016
    if not movedAt and t >= 101.0 then fams[6].assignedTo = new; movedAt = t; if note then res = W.proofNoteFam(zwei, 5) end end
    check.tick(S)
  end
  return movedAt, res, served("fa", "zwei:F6", "assignedTo", tag)
end
do
  local movedAt, res, fa = run(true, "on")
  local n0 = firstAt(fa, "8@9600,7300")
  ok(res == true and n0 and math.abs(n0 - movedAt) < 1e-6, string.format("1. the moved family's new workplace dated at the note (%.3f; moved %.3f)", n0 or -1, movedAt))
  local before = firstAt(fa, "18@9400,7460")
  ok(before and before < movedAt, "1. ... its old workplace in the rounds' reads before")
  ok(W.proofNoteFam(zwei, 6) == false and W.proofNoteFam(zwei, -1) == false, "2. a place past the list's end (or before it) is not read")
  local saved = W.cfg.proof; W.cfg.proof = false
  ok(W.proofNoteFam(zwei, 5) == false, "3. the check off (a player's game): no note")
  W.cfg.proof = saved
end
do
  local movedAt, _, fa = run(false, "off")
  local n0 = firstAt(fa, "8@9600,7300")
  ok((not n0) or n0 - movedAt > 0.01, string.format("4. without the note: the rounds' read alone (%s after the move)", n0 and string.format("%.3f s", n0 - movedAt) or "never"))
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
