-- Desk test (lane 89, round 11, item 2: l89w s8, a rival's region line 3.3-3.5 s late, rw / rs zwei day 375, and the
-- player's region's reserved good 337 3.25 s late, s8 goods R:hof 100337): A REGION PASS IN ONE TICK (coop_world.lua
-- runJobs; Coop.world.cfg.regionWhole). The host's ticks 0.4 s apart (l89w's s8 phase: 0.3 to 0.8 s); every region
-- step costs more than the job budget (each game read 0.2 ms here). Measured: how long after a rival's livestock order
-- wait changes its region line carries it, and after the player's region's reserved list changes. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_regionwhole.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (lane 76's t_totals.lua harness, as t_ownnl.lua) rel-0.2.9's file: the rival's line 2.8-3.2 s late.
local t, rows, sent, mod = 0, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
_G.FName = function(s) return s end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end,
    send = function(line) sent[#sent + 1] = { t = t, l = line } end }
}
assert(loadfile(ARG1))()
local src; do local f = io.open(ARG1, "rb"); src = f and f:read("*a") or ""; if f then f:close() end end
local isNew = src:find("regionWhole", 1, true) ~= nil
local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local COST = 0.0002                                                  -- s of the (fake) clock per game read
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local rival = obj({ isBandit = false, getPawnSetupIndex = function() return 1 end })
local function region(tag, owner, nl)
  local stock, res = { [16] = 6, [27] = 3, [337] = 18 }, { [16] = 6, [27] = 3, [337] = 10 }
  local r = obj({ ownerPawn = owner, regionUniqueTag = { ToString = function() return tag end }, workerFamilies = { {} }, isSettled = true,
    regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
    supplies_food = 3.0, supplies_wood = 18.0, nextLivestockOrderIn = nl, tradeRules = { 0, 0 }, stock = stock, res = res })
  r.getStockOfGood = function(_, g, reserved) t = t + COST; if reserved then return res[g] or 0 end; return stock[g] or 0 end
  r.getTaxRate = function() t = t + COST; return 10 end
  r.getTradeRouteLevel = function() t = t + COST; return 1 end
  r.GetTargetInventory = function() t = t + COST; return 0 end
  r.getNumHomelessFamilies = function() return 0 end; r.getNumTotalPopulation = function() return 2 end; r.getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end
  return r
end
local hof, nord = region("hof", lord, 0), region("nord", lord, 0)
local zwei, drei = region("zwei", rival, 21), region("drei", rival, 9)
function lord:getClosestOwnedRegion() return hof end
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 0, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 16, 27 },
    regions = { hof, nord, zwei, drei }, buildingArr = {} }) }
local pass, fail = 0, 0
local function chk(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
t = 100
local W = Coop.world
W.prepare(S); W.me = lord.GetAddress()
Coop.facts = { sentX = true }
local function run(secs) local stop = t + secs; while t < stop do t = t + 0.4; pcall(mod.tick, S, t) end end
local function firstAfter(t0, pat) for _, e in ipairs(sent) do if e.t >= t0 and e.l:find(pat, 1, true) then return e.t - t0 end end end
-- the lateness over 10 changes each, at every phase of the passes
local function measure(on)
  W.cfg.regionWhole = on
  run(20.0)
  local worstN, worstR = 0, 0
  for i = 1, 10 do
    local t0 = t; zwei.nextLivestockOrderIn = zwei.nextLivestockOrderIn - 1
    run(6.0)
    local d = firstAfter(t0, "W R zwei - "); local d2
    for _, e in ipairs(sent) do if e.t >= t0 and e.l:find("^W R zwei ") and e.l:find("nl=" .. zwei.nextLivestockOrderIn, 1, true) then d2 = e.t - t0; break end end
    worstN = math.max(worstN, d2 or 99)
    local t1 = t; hof.res[337] = hof.res[337] + 1
    run(6.0)
    local d3
    for _, e in ipairs(sent) do if e.t >= t1 and e.l:find("^W R hof ") and e.l:find("r337=" .. hof.res[337], 1, true) then d3 = e.t - t1; break end end
    worstR = math.max(worstR, d3 or 99)
    t = t + 0.13 * i                                                 -- (another phase of the passes next time)
  end
  return worstN, worstR
end
if isNew then
  local n1, r1 = measure(nil)
  chk(n1 <= 1.25, string.format("1. ticks 0.4 s apart: a rival's livestock order wait in its region line at most %.2f s after its change (one pass a tick; the rivals every second pass)", n1))
  chk(r1 <= 1.25, string.format("2. ... the player's region's reserved list (r337) at most %.2f s after its change (a pass and the 0.3 s confirm)", r1))
  local passLine; for _, r in ipairs(rows) do if r:find("region passes in", 1, true) then passLine = r end end
  chk(passLine and passLine:find("over 1 tick(s)", 1, true) and passLine:find("in one tick: on", 1, true), "3. the minute line: every pass in one tick (" .. tostring(passLine) .. ")")
  local n0, r0 = measure(false)
  chk(n0 >= 2.0, string.format("4. Coop.world.cfg.regionWhole = false: one step a tick as before: the rival's wait up to %.2f s late, the reserved list up to %.2f s", n0, r0))
else
  local n1, r1 = measure(nil)
  chk(n1 <= 1.25, string.format("1. ticks 0.4 s apart: a rival's livestock order wait in its region line at most %.2f s after its change", n1))
  chk(r1 <= 1.25, string.format("2. ... the player's region's reserved list (r337) at most %.2f s after its change", r1))
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
