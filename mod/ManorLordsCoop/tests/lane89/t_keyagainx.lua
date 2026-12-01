-- Desk test (lane 89, round 5, item 3): A KEYFRAME BEFORE EXACT MODE IS DECLARED AGAIN IS REPEATED (coop_world.lua hostTick:
-- W.keyNoX, cfg.keyAgainX). l89h: at the join the facts module's keyframe dropped its "F X 1" and this module's keyframe
-- scan ran in that gap: the whole hof line carried the goods and the wealth but not the months of food and fuel (sf, sw)
-- nor k=1, and the next whole line came 30 s later; the friend showed its own months through its first day.
-- Run: py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_keyagainx.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 76's t_totals.lua)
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
  supplies_food = 3.0, supplies_wood = 18.0,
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
local function run(secs)                          -- ticks every 0.1 s
  local stop = t + secs
  while t < stop do t = t + 0.1; pcall(mod.tick, S, t) end
end
local function hofLines()
  local out = {}
  for _, l in ipairs(sent) do if l:find("^W R hof ") then out[#out + 1] = l end end
  return out
end
local function whole(lines) for _, l in ipairs(lines) do if l:find("sf=3.0000", 1, true) and l:find("k=1", 1, true) then return true end end; return false end
run(3.0)                                            -- the session's first whole lines (exact mode declared)
chk(whole(hofLines()), "0. exact mode: the first whole line of hof carries the months and k=1")

-- 1. a join: the world module's keyframe while the facts module has not declared exact mode again
sent = {}; S.stats = {}
Coop.facts.sentX = nil
W.keyframe()
run(1.0)
local L = hofLines()
chk(#L > 0 and not whole(L) and W.keyNoX == true, "1. the keyframe scan before exact mode: a hof line without the months and k=1 (as l89h's 162.914), remembered")
-- 2. exact mode declared: the next scan is a whole one again
sent = {}
Coop.facts.sentX = true
run(1.0)
L = hofLines()
chk(whole(L) and (S.stats.w_keyAgainX or 0) == 1 and W.keyNoX == nil, "2. exact mode declared: the next scan sends the whole line again (months, k=1)")
-- 3. once only
sent = {}
run(3.0)
chk(not whole(hofLines()) and (S.stats.w_keyAgainX or 0) == 1, "3. once: no further whole line before the periodic keyframe")
-- 4. switched off: the old way (the keyframe spent)
sent = {}; S.stats = {}
W.cfg.keyAgainX = false
Coop.facts.sentX = nil
W.keyframe()
run(1.0)
Coop.facts.sentX = true
run(2.0)
chk(not whole(hofLines()) and (S.stats.w_keyAgainX or 0) == 0, "4. Coop.world.cfg.keyAgainX = false: not repeated (the old way)")
W.cfg.keyAgainX = nil

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
