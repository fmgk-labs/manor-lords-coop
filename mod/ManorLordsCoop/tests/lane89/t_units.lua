-- Desk test (lane 89, task 89 item 5): the timing proof counts the units per kind (section un) in one tick every
-- cfg.proofUnitsEvery s (coop_world.lua Check.proofTick), so a friend's un reading can be judged against the host's
-- reads of the 3 s before it. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_units.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 76's t_proof.lua's) Checked: with 0.25 s the host's kept reads of a kind are 0.25 s apart; a
-- kind first counted later is "not there" (absent) at every kept count before; a kind gone is dated "not there"; off (0): no
-- reads of un at all, as before.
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
local nextAddr = 0x200000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local units = {}
for i = 1, 6 do units[i] = obj({ currentUnitRole = 5 }) end
for i = 7, 9 do units[i] = obj({ currentUnitRole = 12 }) end
local S = { role = "host", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { region }, buildingArr = {}, unitArr = units }) }
local function served(role)
  local h = {}; local n = check.proofServe("un~role" .. role .. "~units" .. tostring(math.random()), "un", "role" .. role, "units", h)
  local times = {}; for tt, items in pairs(h) do times[#times + 1] = { t = tt, v = items[1]:match("=(.*)$") } end
  table.sort(times, function(a, b) return a.t < b.t end)
  return n, times
end
local function run(every)
  S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  W.prepare(S); W.me = lord.GetAddress(); W.day = 371
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""; W.cfg.proofUnitsEvery = every
  for i = 0, 60 do t = 100 + i * 0.05; check.tick(S) end              -- 3 s
end
run(0.25)
local n5, r5 = served(5)
local maxGap = 0; for i = 2, #r5 do if r5[i].t - r5[i - 1].t > maxGap then maxGap = r5[i].t - r5[i - 1].t end end
ok(n5 >= 10 and r5[1].v == "6" and maxGap <= 0.3 + 1e-6, "kind 5: the host's counts every 0.25 s (" .. n5 .. " reads, the widest gap " .. string.format("%.2f", maxGap) .. " s, value " .. tostring(r5[1].v) .. ")")
-- a kind first counted later: "not there" only at the count before
units[10] = obj({ currentUnitRole = 19 })
for i = 61, 70 do t = 100 + i * 0.05; check.tick(S) end
local n19, r19 = served(19)
local absent19, first1, after1ok = 0, nil, true
for i, r in ipairs(r19) do
  if r.v == "1" then first1 = first1 or i elseif first1 then after1ok = false elseif r.v == "absent" then absent19 = absent19 + 1 end
end
ok(first1 and absent19 >= 2 and absent19 == first1 - 1 and after1ok, "a kind first counted at 3.05 s: 'not there' at every kept count before (" .. absent19 .. "), then 1 (" .. n19 .. " reads)")
-- a kind gone: dated "not there"
for i = 7, 9 do units[i].currentUnitRole = 5 end
for i = 71, 80 do t = 100 + i * 0.05; check.tick(S) end
local _, r12 = served(12)
ok(#r12 >= 2 and r12[#r12].v == "absent", "kind 12 gone: its last read is 'not there' (" .. tostring(r12[#r12] and r12[#r12].v) .. ")")
-- (lane 89, round 2) a unit that comes between two counts: counted in the tick the unit list's length changed
do
  run(1.0)                                                            -- counts 1 s apart
  t = 103.07; units[#units + 1] = obj({ currentUnitRole = 21 }); check.tick(S)
  local _, r21 = served(21)
  local at; for _, r in ipairs(r21) do if r.v == "1" then at = r.t; break end end
  ok(at and math.abs(at - 103.07) < 1e-6, "a unit that came between two counts 1 s apart: its kind counted in that tick (" .. tostring(at) .. ")")
  -- (and the engine's list lengths, section en, dated in that tick too)
  local he = {}; check.proofServe("en~unitArr" .. tostring(math.random()), "en", "ENGINE", "unitArr", he)
  local atE; for tt, items in pairs(he) do if math.abs(tt - 103.07) < 1e-6 then atE = items[1]:match("=(.*)$") end end
  ok(atE == tostring(#units), "the engine's unit list length dated in that tick (" .. tostring(atE) .. ", " .. #units .. " units)")
  units[#units] = nil
end
-- off: no reads of un
run(0)
local n0 = served(5)
ok(n0 == 0, "cfg.proofUnitsEvery = 0: no reads of un (" .. n0 .. ")")
W.cfg.proofUnitsEvery = 0
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
