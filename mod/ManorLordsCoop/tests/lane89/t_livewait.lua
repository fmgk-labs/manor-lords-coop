-- Desk test (lane 89, task 89 item 2): a rival's livestock order wait (Region.nextLivestockOrderIn) is the host's on a
-- friend in EVERY tick (coop_world.lua friendTick, item liveWaitTick). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_livewait.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 76's t_proof.lua's) Checked: this copy's own count-down (its day routine) is put back to the
-- host's in the next tick; the host's new value (its region line, nl) is written in the tick after the line; the
-- player's own region and a region of no rival town are not touched; outside exact mode nothing; the switch off: the
-- own count stays until the region job's look (the rule of before).
local t, rows, sent, mod = 100, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end,
    send = function(line) sent[#sent + 1] = line end, isPaused = function() return false end, pawns = function() return {} end }
}
assert(loadfile(ARG1))()
local W = Coop.world
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendTick = assert(upvalue(mod.tick, "friendTick"), "friendTick not found")

local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local rival = obj({ isBandit = false, getPawnSetupIndex = function() return 1 end })
local function region(tag, owner, nl)
  return obj({ ownerPawn = owner, regionUniqueTag = { ToString = function() return tag end }, workerFamilies = { {} }, isSettled = true,
    nextLivestockOrderIn = nl, regionalWealth = 10, supplies_food = 1, supplies_wood = 1 })
end
local zwei = region("zwei", rival, 15)
local hof = region("hof", lord, 0)
local empty = region("leer", rival, 9); empty.workerFamilies = {}        -- a rival's region with no town
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = {}, regions = { zwei, hof, empty }, buildingArr = {} }) }
Coop.facts = { exact = true }
Coop.patch = { tOn = true }
mod.tick(S, t)                                                    -- (the module's reset for this world)
W.me = lord.GetAddress()
local function setup()
  W.fr.reg = { zwei = { g = {}, nl = 15 }, hof = { g = {}, nl = 0 }, leer = { g = {}, nl = 9 } }
  W.t.poll = 1e9; W.t.hold = 1e9; W.t.fstock = 1e9; W.t.fbld = 1e9; W.t.ownFire = 1e9
  zwei.nextLivestockOrderIn = 15; hof.nextLivestockOrderIn = 0; empty.nextLivestockOrderIn = 9
  W.on.liveWaitTick = nil; Coop.facts.exact = true
end
local function tick() t = t + 0.07; friendTick(S, t) end

-- 1. this copy's own count-down (its day routine) is put back to the host's in the next tick
setup(); tick()
zwei.nextLivestockOrderIn = 14
tick()
check(zwei.nextLivestockOrderIn == 15, "1. this copy's own count-down 15 -> 14 is the host's 15 again in the next tick (" .. tostring(zwei.nextLivestockOrderIn) .. ")")
-- 2. the host's new value: written in the tick after its line
W.fr.reg.zwei.nl = 14; tick()
check(zwei.nextLivestockOrderIn == 14, "2. the host's line says 14: written in the next tick (" .. tostring(zwei.nextLivestockOrderIn) .. ")")
-- 3. a rival's region with no town: not touched. (round 10, lane 82's l82l1) the player's own region: kept at the
--    host's too (its value comes in the host's region line since round 10); Coop.world.on.ownLiveWait = false: not
hof.nextLivestockOrderIn = 3; empty.nextLivestockOrderIn = 8; tick()
check(empty.nextLivestockOrderIn == 8, "3. a region with no rival town is not touched (" .. empty.nextLivestockOrderIn .. ")")
check(hof.nextLivestockOrderIn == 0 and (S.stats.w_ownLiveWaitTick or 0) >= 1, "3. (round 10) the player's own region: this copy's own 3 is the host's 0 again in the next tick (" .. hof.nextLivestockOrderIn .. ")")
W.fr.reg.hof.nl = 29; tick()
check(hof.nextLivestockOrderIn == 29, "3. (round 10) ... the host's line says 29 (its order a day before this copy's): written in the next tick (" .. hof.nextLivestockOrderIn .. ")")
W.on.ownLiveWait = false; hof.nextLivestockOrderIn = 30; tick()
check(hof.nextLivestockOrderIn == 30, "3. (round 10) Coop.world.on.ownLiveWait = false: the player's own region is not touched, as before (" .. hof.nextLivestockOrderIn .. ")")
W.on.ownLiveWait = nil
-- 4. outside exact mode: nothing
setup(); Coop.facts.exact = false; zwei.nextLivestockOrderIn = 13; tick()
check(zwei.nextLivestockOrderIn == 13, "4. outside exact mode: nothing written (" .. zwei.nextLivestockOrderIn .. ")")
-- 5. the switch off: the own count stays (the region job's look only, as before)
setup(); W.on.liveWaitTick = false; zwei.nextLivestockOrderIn = 14; tick(); tick()
check(zwei.nextLivestockOrderIn == 14, "5. Coop.world.on.liveWaitTick = false: the own count stays in the tick (" .. zwei.nextLivestockOrderIn .. ")")
W.on.liveWaitTick = nil
-- 6. counted
setup(); local n0 = S.stats.w_rivalLiveWaitTick or 0; zwei.nextLivestockOrderIn = 11; tick()
check((S.stats.w_rivalLiveWaitTick or 0) == n0 + 1, "6. each write counted (w_rivalLiveWaitTick)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
