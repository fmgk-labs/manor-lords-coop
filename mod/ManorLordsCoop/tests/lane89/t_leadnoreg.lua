-- Desk test (lane 89, round 6, item 1; research/.../lane_s21_89/design_leadnoregion.txt): the stand-in's led animal is
-- made AT ONCE WITH NO REGION (counted in no town) and put into the town at the host's count in one call (coop_facts.lua
-- F.makeAnimal, F.leadSwap, F.leadSwapFor, leadWaits, liveOne, liveTakeBack; switch Coop.facts.on.leadNoRegion).
-- No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_leadnoreg.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89k day 365: the host's merchant and his animal came in one frame (443 -> 445); here the stand-in alone
-- (444) for 3.15 s by round 2's wait. The fake engine: SpawnLivestock counts the animal in its region only when one is
-- given (as 4ca2200 does, read in the game file), destroyUnit takes it off the unit list at once (as measured).
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end, pawns = function() return {} end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local liveOne = upvalue(mod.tick, "liveOne") or upvalue(mod.onMessage, "liveOne")
local nextAddr = 0x80000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local zwei = obj({ regionUniqueTag = { ToString = function() return "zwei" end }, cnt = {} })
function zwei:GetTotalLivestockCountOfType(role) return self.cnt[role] or 0 end
function zwei:getTotalLivestockCount() local n = 0; for _, v in pairs(self.cnt) do n = n + v end; return n end
local eng = obj({ regions = { zwei }, unitArr = {}, spawned = 0, destroyed = 0 })
function eng:SpawnLivestock(role, pos, r)
  local u = obj({ currentUnitRole = role, realPos = { X = pos.X, Y = pos.Y, Z = pos.Z }, currentRegion = zwei, own = r, Tasks = {} })
  self.unitArr[#self.unitArr + 1] = u; self.spawned = self.spawned + 1
  if r then r.cnt[role] = (r.cnt[role] or 0) + 1 end
  return u
end
function eng:destroyUnit(u)
  local a = self.unitArr
  for i = 1, #a do if a[i] == u then a[i] = a[#a]; a[#a] = nil; break end end      -- the last fills the hole (lane 86)
  self.destroyed = self.destroyed + 1; u.live = false
  if u.own then u.own.cnt[u.currentUnitRole] = u.own.cnt[u.currentUnitRole] - 1 end
end
local S = { role = "friend", eng = eng }
-- the merchants module: who holds an animal (asked before the take-out), and the new unit for them
local MH = {}
Coop.merch = {
  animalHolders = function(a) MH.askedA = a; MH.liveAtAsk = MH.u and live(MH.u); return { lv = { "L" }, anf = {} } end,
  animalRepoint = function(_, h, v) MH.h = h; MH.v = v end,
  animalHeld = function(a) return MH.held == true end,
}
local function setup()
  F.S = S; F.on.livestock = true; F.on.leadWait = nil; F.on.leadNoRegion = nil; F.on.livestockRemove = true
  F.host = { b = {}, a = {}, m = {} }; F.made = {}; F.stats = {}; F.leadWait = {}; F.merchT = {}; F.exact = nil
  eng.unitArr = {}; eng.spawned = 0; eng.destroyed = 0; zwei.cnt = { [12] = 9 }; MH = { held = false }
end
local function nWaits() local n = 0; for _ in pairs(F.leadWait) do n = n + 1 end; return n end

-- 1. the stand-in comes before the host's count rose: his animal made at once, with no region
setup()
F.host.a.zwei = { [12] = 9 }
local u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
MH.u = u
check(u ~= nil and u.own == nil and #eng.unitArr == 1, "1. the host's count not risen yet: the animal made with the stand-in at once, with no region (the unit list +1)")
check(zwei.cnt[12] == 9 and (F.stats.liveLeadNoReg or 0) == 1, "1. ... the town's count unchanged (9)")
check(F.made[1] and F.made[1].noReg == true and F.made[1].u == u and nWaits() == 1, "1. ... kept in the made list (no region) and in a wait")
-- 2. the host's F A line with the rise: put into the town in that call; the unit list's length the same
T = T + 1.2
onLine(S, { "1", "0", "F", "A", "zwei", "12=10" })
local v = eng.unitArr[1]
check(#eng.unitArr == 1 and eng.destroyed == 1 and not live(u) and v ~= u and v.own == zwei, "2. the host's line shows 10: the region-less animal taken out and one made in the town in the same call (" .. #eng.unitArr .. " units)")
check(zwei.cnt[12] == 10 and (F.stats.liveLeadSwapped or 0) == 1, "2. ... the town's count 10, as the host's")
check(#F.made == 1 and F.made[1].u == v and not F.made[1].noReg and F.made[1].merch == true and nWaits() == 0, "2. ... the made list holds the new animal (a merchant's, in the town); no wait left")
check(MH.askedA == u:GetAddress() and MH.liveAtAsk == true and MH.v == v and MH.h and MH.h.lv[1] == "L", "2. ... the merchants module's holders asked before the take-out and given the new animal")
-- 3. the host's count above already: made in the town at once, as before
setup()
F.host.a.zwei = { [12] = 10 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u ~= nil and u.own == zwei and zwei.cnt[12] == 10 and #eng.unitArr == 1 and nWaits() == 0, "3. the host's count above already: made in the town at once (as before)")
-- 4. the count pass sees the host above first: the waiting animal goes into the town, no second animal
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
F.host.a.zwei = { [12] = 10 }
if liveOne then
  T = T + 0.6; liveOne(S, zwei, "zwei", 12, 9, 10, T)
  check(#eng.unitArr == 1 and eng.spawned == 2 and zwei.cnt[12] == 10 and (F.stats.liveLeadSwapCount or 0) == 1 and nWaits() == 0, "4. the count pass: the waiting animal put into the town (" .. eng.spawned .. " made in all, " .. #eng.unitArr .. " units)")
else check(false, "4. liveOne not found") end
-- 5. one too many in the town: the town's own animal is taken, never the region-less one (it stands there too)
setup()
F.host.a.zwei = { [12] = 9 }
local own = eng:SpawnLivestock(12, { X = 5, Y = 5, Z = 0 }, zwei)            -- the game's own animal of the town (10 here)
F.host.a.zwei = { [12] = 8 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })                        -- the stand-in's (the host's count 8: no rise)
if liveOne then
  liveOne(S, zwei, "zwei", 12, 10, 9, T)
  check(live(u) and not live(own) and zwei.cnt[12] == 9, "5. one too many in the town: the town's own animal taken out, the region-less one kept")
else check(false, "5. liveOne not found") end
-- 6. a stand-in taken back when the town's count rose by another maker: never the region-less one
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
eng:SpawnLivestock(12, { X = 5, Y = 5, Z = 0 }, zwei)                          -- this copy's own game brought one (10)
T = T + 11
local taken = F.liveUpgraded(S, zwei)
check(taken == 0 and live(u) and #eng.unitArr == 2, "6. the take-back after another maker's rise: the region-less animal not taken (" .. tostring(taken) .. ")")
-- 7. the host's count never rose and no merchant's line leads it: taken out after 30 s
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
T = T + 10; F.leadWaits(S)
check(live(u) and nWaits() == 1, "7. 10 s, no rise: kept")
T = T + 21; F.leadWaits(S)
check(not live(u) and #eng.unitArr == 0 and #F.made == 0 and nWaits() == 0 and (F.stats.liveLeadNoRegGone or 0) == 1, "7. ... 31 s, no rise, not led: taken out (made list and wait cleared)")
-- 8. still led by a merchant's line: kept past 30 s, and (round 7: a player's order, a walk of minutes) past 121 s and
--    600 s while led; taken out once no line leads it; cfg.leadNoRegMax > 0 caps it again
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 }); MH.held = true
T = T + 31; F.leadWaits(S)
check(live(u) and nWaits() == 1, "8. 31 s, still led by a merchant's line: kept")
T = T + 90; F.leadWaits(S)
check(live(u) and nWaits() == 1, "8. ... 121 s, still led (a player's order: the merchant walks for minutes): kept")
T = T + 480; F.leadWaits(S)
check(live(u) and nWaits() == 1, "8. ... 601 s, still led: kept")
MH.held = false; T = T + 1; F.leadWaits(S)
check(not live(u) and nWaits() == 0, "8. ... no line leads it any more: taken out")
setup()
F.host.a.zwei = { [12] = 9 }; F.cfg.leadNoRegMax = 120
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 }); MH.held = true
T = T + 121; F.leadWaits(S)
check(not live(u) and nWaits() == 0, "8. cfg.leadNoRegMax = 120: taken out at 121 s though led (the cap as round 6 had it)")
F.cfg.leadNoRegMax = nil
-- 9. the region-less animal gone before the rise (the game took it): the wait dropped, nothing made
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 }); u.live = false
onLine(S, { "1", "0", "F", "A", "zwei", "12=10" })
check(nWaits() == 0 and #F.made == 0 and eng.spawned == 1 and (F.stats.liveLeadNoRegLost or 0) == 1, "9. the animal gone before the rise: the wait and its entry dropped, nothing made")
-- 10. the switch off: round 2's wait (no animal until the host's count rises)
setup(); F.on.leadNoRegion = false
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u == nil and #eng.unitArr == 0 and nWaits() == 1 and (F.stats.liveLeadWait or 0) == 1, "10. Coop.facts.on.leadNoRegion = false: round 2's wait")
onLine(S, { "1", "0", "F", "A", "zwei", "12=10" })
check(#eng.unitArr == 1 and eng.unitArr[1].own == zwei and zwei.cnt[12] == 10, "10. ... made in the town at the host's rise")
F.on.leadNoRegion = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
