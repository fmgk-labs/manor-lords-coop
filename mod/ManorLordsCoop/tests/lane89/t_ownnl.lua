-- Desk test (lane 89, round 10: lane 82's l82l1, rw hof nextLivestockOrderIn one day behind the host's for 19 days):
-- THE HOST SENDS ITS OWN REGION'S LIVESTOCK ORDER WAIT (nl in its region line, as for a rival's; coop_world.lua
-- hostRegionJob; Coop.world.on.ownLiveWait). The friend's side (kept in every tick) is in t_livewait.lua. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_ownnl.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 76's t_totals.lua, as t_keyagainx.lua)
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
local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local stock = { [16] = 6, [27] = 0 }
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  supplies_food = 3.0, supplies_wood = 18.0, nextLivestockOrderIn = 0,
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function(_, g) return stock[g] or 0 end })
function lord:getClosestOwnedRegion() return region end
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 0, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 16, 27 },
    regions = { region }, buildingArr = {} }) }
local pass, fail = 0, 0
local function chk(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
t = 100
local W = Coop.world
W.prepare(S); W.me = lord.GetAddress()
Coop.facts = { sentX = true }
local function run(secs) local stop = t + secs; while t < stop do t = t + 0.1; pcall(mod.tick, S, t) end end
local function nlSent(v) for _, l in ipairs(sent) do if l:find("^W R hof ") and l:find("nl=" .. v, 1, true) then return true end end; return false end
run(3.0)
chk(nlSent(0), "1. the host's own region's line carries its order wait (nl=0)")
sent = {}; region.nextLivestockOrderIn = 30; run(2.0)
chk(nlSent(30), "2. its order sets the wait to 30: sent (nl=30)")
sent = {}; region.nextLivestockOrderIn = 29; run(2.0)
chk(nlSent(29), "3. its day routine counts it down: sent (nl=29)")
sent = {}; run(2.0)
chk(not nlSent(29), "4. unchanged: not sent again (on change only)")
W.on.ownLiveWait = false
sent = {}; region.nextLivestockOrderIn = 28; run(2.0)
chk(not nlSent(28), "5. Coop.world.on.ownLiveWait = false: not sent (rivals only, as before)")
W.on.ownLiveWait = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
