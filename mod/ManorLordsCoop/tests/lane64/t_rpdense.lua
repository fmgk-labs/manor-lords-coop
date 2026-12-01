-- Desk test (lane 64, task 64f; a CHECK change, coop_world.lua Check.proofTick): THE BODIES' ROW IS DATED IN THE FRAME
-- IT CHANGES. Run:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_rpdense.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- l64e1 day 374, wald: a friend's reading of 6 bodies was judged "never on the host" while the host's reads of the row
-- came 0.25 to 0.35 s apart (-110 ms: 5, +239 ms: 7); l64e2's line file has the same fight stepping one body at a time,
-- 0.13 to 0.25 s apart: a host value between two of its reads. Now each copy reads its regions' rp rows (their body
-- counts) in every tick for 1.5 s after the sum of its body lists changed (cfg.proofBodies; false: the rounds alone).
-- Cases: a body at 103.05, between two rounds (host): (1) read in the tick of the change, with the new count; (2) every tick for 1.5 s;
-- (3) then the rounds' pace again; (4) cfg.proofBodies = false: the rounds alone (int34: as 4); (5) a watch open on
-- the row gets the dense reads as W OBS lines (with cfg.proofBodies = false: its own reads every 0.18 s).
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
for i = 1, 60 do
  local name, v = debug.getupvalue(mod.onMessage, i)
  if name == "Check" then check = v; break end
end
assert(check and check.proofTick and check.proofServe, "the proof is not in the module")

local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local function building(typ, x, y, goods)
  local inv = {}
  for g, a in pairs(goods or {}) do inv[#inv + 1] = { Type = g, amt = a } end
  return obj({ type = typ, ownerPawn = lord, lv = 1, onFire = false, sleep = false, Inventory = inv, workers = 1,
    numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
    K2_GetActorLocation = function() return { X = x * 10, Y = y * 10, Z = 0 } end, GetType = function(self) return self.type end,
    IsConstructed = function() return true end, getNumActiveWorkerFamilies = function(self) return self.workers end,
    getNumResidingFamilies = function() return 0 end })
end
local store = building(6, 100, 200, { [27] = 0, [16] = 4 })
local hut = building(89, 300, 400, { [16] = 2 })
local cleared = building(0, 0, 0, {})                       -- an actor the game has cleared: type 0 at 0,0
local family = { familyHome = hut, familyMembers = { 1, 2 }, ConsumptionStatus = { hunger = 0, cold = 0, ale = 0, garments = 0, footwear = 0, sickness = 0, injured = 0 } }
local stock = { [16] = 6, [27] = 0 }
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = { family },
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function(_, g) return stock[g] or 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 0, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 16, 27 },
    regions = { region }, buildingArr = { store, cleared, hut } }) }
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function bodies(n) local c = {}; for i = 1, n do c[i] = obj({ dead = true }) end; region.corpses = c end
-- the host from 100 s on, a tick every 0.05 s; one body more at 103.05; the rp row's reads of the proof as { t, corpses }
local function run(on)
  S.worlds = S.worlds + 1; S.role = "host"; rows, sent = {}, {}; t = 100
  Coop.world.prepare(S); Coop.world.me = lord.GetAddress(); Coop.world.day = 41
  Coop.world.cfg.proof = true; Coop.world.cfg.proofMs = 4; Coop.world.cfg.proofStockEvery = 0.2
  Coop.world.cfg.proofBodies = on
  bodies(2)
  for i = 0, 140 do
    t = 100 + i * 0.05
    if t >= 103.049 and #region.corpses == 2 then bodies(3) end
    check.tick(S)
  end
  local h = Coop.world.wd.proof.hist["rp~hof"]; local reads = {}
  if h then for j = 1, h.n do local v = h.v[j]; local c = type(v) == "string" and tonumber((v:match("^[^|]*|[^|]*|[^|]*|[^|]*|([^|]*)"))) or nil; reads[#reads + 1] = { t = h.t[j], c = c } end end
  return reads
end
local function count(reads, a, b) local n = 0; for _, r in ipairs(reads) do if r.t >= a - 1e-6 and r.t <= b + 1e-6 then n = n + 1 end end; return n end
local function firstWith(reads, c) for _, r in ipairs(reads) do if r.c == c then return r.t end end end
local on = run(nil)
local f3 = firstWith(on, 3)
ok(f3 and f3 <= 103.05 + 1e-6, "1  a body at 103.05 (between two rounds): the rp row read with 3 bodies in that tick (" .. tostring(f3) .. ")")
local nOn = count(on, 103.05, 104.5)
ok(nOn >= 28, "2  then every tick for 1.5 s: " .. nOn .. " reads in 103.05 .. 104.5 (a tick every 0.05 s)")
local nAfter = count(on, 104.6, 106.0)
ok(nAfter <= 12, "3  after the 1.5 s the rounds' pace again: " .. nAfter .. " reads in 104.6 .. 106.0")
local off = run(false)
local nOff = count(off, 103.05, 104.5)
ok(nOff <= 12, "4  cfg.proofBodies = false: the rounds alone, " .. nOff .. " reads in 103.05 .. 104.5")
Coop.world.cfg.proofBodies = nil
-- 5: a watch open on the row (a friend named the field before the change): the dense reads go to it as they are made
-- (W OBS lines; session l64f3: the kept reads went only when the watch opened, then its own reads every 0.18 s)
local function watched(on)
  S.worlds = S.worlds + 1; S.role = "host"; rows, sent = {}, {}; t = 100
  Coop.world.prepare(S); Coop.world.me = lord.GetAddress(); Coop.world.day = 41
  Coop.world.cfg.proof = true; Coop.world.cfg.proofMs = 4; Coop.world.cfg.proofStockEvery = 0.2
  Coop.world.cfg.proofBodies = on
  bodies(2)
  local asked = false
  for i = 0, 140 do
    t = 100 + i * 0.05
    if not asked and t >= 102.5 then asked = true; mod.onMessage(S, "friend1", "W", { "1", tostring(t), "W", "WATCH", "41", "rp~hof~corpses" }) end
    if t >= 103.049 and #region.corpses == 2 then bodies(3) end
    check.tick(S)
  end
  local n = 0
  for _, line in ipairs(sent) do
    local stamp, items = line:match("^W OBS (%S+) (.+)$")
    if stamp and items:find("rp~hof~corpses=", 1, true) then local ts = tonumber(stamp); if ts >= 103.05 - 1e-6 and ts <= 104.5 + 1e-6 then n = n + 1 end end
  end
  return n
end
local wOn = watched(nil)
ok(wOn >= 25, "5  a watch open on the row: the dense reads go to it, " .. wOn .. " W OBS of the field in 103.05 .. 104.5")
local wOff = watched(false)
ok(wOff <= 10, "5  cfg.proofBodies = false: the watch's own reads only, " .. wOff .. " in 103.05 .. 104.5")
Coop.world.cfg.proofBodies = nil
print(string.format("t_rpdense: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_rpdense: " .. fail .. " failed") end
