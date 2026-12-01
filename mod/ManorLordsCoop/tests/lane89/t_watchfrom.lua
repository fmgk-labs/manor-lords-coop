-- Desk test (lane 89, task 89 item 5): a friend's ask carries its earliest reading ("W WATCH <tag> @<at>;<ids>") and the
-- host serves its kept reads from 5 s before it, not all of its kept 20 s (coop_world.lua watch, Check.tick,
-- Check.receive, Check.proofServe). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_watchfrom.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 76's t_proof.lua's) Checked: with "@<at>" the served reads start 5 s before at and cover the
-- reading's 3 s; without it (an older friend) all the kept reads go, as before; the friend's ask line carries "@" on
-- every line when it is split; cfg.watchFrom = false: no "@".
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
local store = obj({ type = 6, ownerPawn = lord, lv = 1, onFire = false, sleep = false, Inventory = { { Type = 27, amt = 3 } }, workers = 1,
  numStoredGeneric = 3, numStoredLarge = 0, numStoredPantry = 0, animals = {}, animalsOnPasture = {}, oxen = {}, activeOxen = 0, Carts = {},
  K2_GetActorLocation = function() return { X = 1000, Y = 2000, Z = 0 } end, GetType = function(self) return self.type end,
  IsConstructed = function() return true end, getNumActiveWorkerFamilies = function(self) return self.workers end, getNumResidingFamilies = function() return 0 end })
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {},
  regionalWealth = 253, Approval = 50, publicOrder = 60, settlementLevel = 1, residents = {}, corpses = {}, squadsPresent = {},
  getNumHomelessFamilies = function() return 0 end, getNumTotalPopulation = function() return 2 end, getNumFamiliesOfLv = function(_, n) return n == 1 and 1 or 0 end,
  getStockOfGood = function() return 0 end })
local weather = obj({ Season = 1, month = 3, rainMeter = 0, isDrought = false, isWinter = false, daysWithoutRainVariation = 0 })
local S = { role = "host", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ TemporalComponent = weather, freeMerchants = {}, livestockMerchants = {}, tradeableGoods = { 27 }, regions = { region }, buildingArr = { store } }) }
local key = "6@100,200"; local id = "bs~" .. key .. "~numStoredGeneric"
local function hostRun()
  S.role = "host"; S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 100
  W.prepare(S); W.me = lord.GetAddress(); W.day = 371
  W.cfg.proof = true; W.cfg.proofMs = 4; W.cfg.proofStockEvery = 0.2; W.cfg.proofExtraSecs = ""
  for i = 0, 500 do t = 100 + i * 0.05; check.tick(S) end            -- 25 s of the host's dated reads
end
local function served(line)
  local n0 = #sent
  mod.onMessage(S, "friend1", "W", { "1", tostring(t), "W", "WATCH", "371", line })
  local first, n = nil, 0
  for i = n0 + 1, #sent do
    local stamp, items = sent[i]:match("^W OBS (%S+) (.+)$")
    if stamp and items:find(id, 1, true) then n = n + 1; local x = tonumber(stamp); if not first or x < first then first = x end end
  end
  return first, n
end
hostRun()
local f1, n1 = served("@120.000;" .. id)
ok(f1 and f1 >= 115.0 - 1e-6 and f1 <= 115.3, "with @120.000 the host's reads go from 115.0 on (the first " .. tostring(f1) .. ", " .. n1 .. " reads)")
hostRun()
local f2, n2 = served(id)
ok(f2 and f2 < 106 and n2 > n1, "an ask without '@' (an older friend): all the kept reads, as before (the first " .. tostring(f2) .. ", " .. n2 .. " reads)")
-- the friend: its ask line carries "@<at>" first, on every line of a split ask
S.role = "friend"; S.worlds = S.worlds + 1; rows, sent = {}, {}; t = 200
W.prepare(S); W.me = lord.GetAddress()
Coop.men = { hostClock = function() return t, true end }
local items = {}
for i = 1, 160 do items[#items + 1] = { k = "6@" .. (100 + i) .. ",200", f = "numStoredGeneric", at = 199.5 + i / 1000, m = "1" } end
check.section("371", "bs", items)
check.tick(S)
local asks, withAt = 0, 0
for _, line in ipairs(sent) do if line:match("^W WATCH 371 ") then asks = asks + 1; if line:match("^W WATCH 371 @199%.501;") then withAt = withAt + 1 end end end
ok(asks >= 2 and withAt == asks, "a split ask: '@199.501' (the earliest reading) first on every line (" .. withAt .. " of " .. asks .. " lines)")
W.cfg.watchFrom = false; sent = {}
check.section("372", "bs", { { k = "6@100,200", f = "numStoredLarge", at = 201.0, m = "1" } })
check.tick(S)
local plain = false; for _, line in ipairs(sent) do if line:match("^W WATCH 372 bs~") then plain = true end end
ok(plain, "cfg.watchFrom = false: the ask without '@'")
W.cfg.watchFrom = nil; Coop.men = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
