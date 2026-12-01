-- Desk test (lane 89, round 8; research/.../lane_s21_89/design_ownorder.txt): the facts module's side of this copy's own
-- order's animal: the animal made for a stand-in is taken out when the own order brought the town's (coop_facts.lua
-- F.leadDropMade), and a wait for one not made yet is dropped (F.leadWaitDropFor). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_leaddrop.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness of t_leadnoreg.lua)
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

-- 1. a region-less animal made for a stand-in (the host's count not above), then this copy's own order's town animal
--    for him: taken out, out of the made list and the wait; no town count changes
setup()
F.host.a.zwei = { [12] = 9 }
local u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u ~= nil and u.own == nil and #F.made == 1 and nWaits() == 1, "1. the stand-in's animal made with no region (made list, wait)")
local ok = F.leadDropMade(S, u, "test 1")
check(ok == true and not live(u) and #eng.unitArr == 0 and #F.made == 0 and nWaits() == 0, "1. taken out: the unit list, the made list and the waits empty")
check(zwei.cnt[12] == 9 and (F.stats.liveLeadOwnTaken or 0) == 1, "1. ... the town's count unchanged (9)")
-- 2. one made in the town for him (the host's count above): taken out of the town's count too
setup()
F.host.a.zwei = { [12] = 10 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u ~= nil and u.own == zwei and zwei.cnt[12] == 10 and #F.made == 1, "2. the stand-in's animal made in the town (10)")
check(F.leadDropMade(S, u, "test 2") == true and not live(u) and zwei.cnt[12] == 9 and #F.made == 0, "2. taken out: 9 (the own order's animal makes it 10 again)")
-- 3. an animal this module did not make (the game's own): never taken
setup()
local own = obj({ currentUnitRole = 12, realPos = { X = 0, Y = 0, Z = 0 }, Tasks = {} })
eng.unitArr = { own }
check(F.leadDropMade(S, own, "test 3") == false and live(own) and eng.destroyed == 0, "3. the game's own animal (not in the made list) is not taken out")
-- 4. round 2's wait (no animal made: the region-less make off): dropped for its town and kind only
setup()
F.on.leadNoRegion = false
F.host.a.zwei = { [12] = 9 }
check(F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 }) == nil and nWaits() == 1, "4. round 2's wait kept (no animal made)")
check(F.leadWaitDropFor(zwei, 15) == false and nWaits() == 1, "4. a wait of another kind is not dropped")
check(F.leadWaitDropFor(zwei, 12) == true and nWaits() == 0 and (F.stats.liveLeadWaitOwn or 0) == 1, "4. the wait of that town and kind dropped (no animal made at the host's count)")
-- 5. (r8ctl order 1) this copy's own order took the stand-in's region-less animal into the town: its wait ends at
--    the next look with no swap (no take-out, no second animal), and it is a merchant's animal in the town
setup()
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
zwei.residents = {}
T = T + 0.5; F.leadWaits(S)
check(nWaits() == 1 and eng.destroyed == 0, "5. not in the town yet: the wait stays")
zwei.residents = { obj({}), u }; zwei.cnt[12] = 10; F.host.a.zwei = { [12] = 10 }
T = T + 0.5; F.leadWaits(S)
check(nWaits() == 0 and eng.destroyed == 0 and live(u) and #eng.unitArr == 1 and (F.stats.liveLeadJoined or 0) == 1, "5. in the town's residents now: the wait ends, nothing taken out or made")
check(#F.made == 1 and F.made[1].u == u and not F.made[1].noReg and F.made[1].merch == true and F.merchT["zwei:12"] == T, "5. ... its made entry a merchant's animal in the town; the take-back of that kind waits")
T = T + 200; F.leadWaits(S)
check(live(u) and eng.destroyed == 0, "5. ... and no end of life takes it out later")
zwei.residents = nil
-- 6. the guard for a paired own merchant's animal
setup()
check(F.merchHold(zwei, 15) == true and F.merchT["zwei:15"] == T and (F.stats.liveMerchHold or 0) == 1, "6. F.merchHold: the take-back of that town's kind waits from now")
-- 7. (r8fix order 2) this player's own animal order: its own game brought the trade point's ox into the town in the
--    frame of the click (10 here, the host's line still 9); the take-back of a made ox waits 10 s (F.ownOrderT, set by
--    the town module's hook); without such an order it takes one out at once, as before
local liveWatch = upvalue(mod.tick, "liveWatch")
check(liveWatch ~= nil, "7. the facts module's count watch found")
local function case7(ownT)
  setup()
  F.host.a.zwei = { [12] = 9 }; zwei.cnt[12] = 9
  local made = eng:SpawnLivestock(12, { X = 0, Y = 0, Z = 0 }, zwei); zwei.cnt[12] = 9      -- one this module made long ago
  F.made = { { u = made, role = 12, k = "zwei", r = zwei, t = T - 100 } }
  F.liveSeen = { zwei = 9 }; F.ownOrderT = ownT
  zwei.cnt[12] = 10                                                    -- this copy's own game brought one
  liveWatch(S)
  return made
end
local m7 = case7(T - 0.06)
check(live(m7) and eng.destroyed == 0 and (F.stats.liveTakeBackOwnOrder or 0) == 1, "7. 0.06 s after this player's own order: nothing taken back (the host's comes with its order)")
m7 = case7(T - 11)
check(not live(m7) and eng.destroyed == 1 and (F.stats.liveTakenBack or 0) == 1, "7. 11 s after it (or none): the made one taken back at once, as before")
m7 = case7(nil)
check(not live(m7) and eng.destroyed == 1, "7. no own order at all: taken back at once, as before")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
