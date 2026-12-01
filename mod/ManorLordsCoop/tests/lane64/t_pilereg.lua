-- Desk test (lane 64, task 64e): a friend's new pile is registered in the tick it is in the list, whatever took it in.
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_pilereg.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is lane 76's t_piles.lua's) Lane 83's l83r44a, day 345: the friend's own demolish made its pile, the list
-- took it in by the new-building way (addNew/addObj: the native table named its address), the pile look then passed it
-- as known, and only the registration job (once in 5 s, behind the other jobs) would have registered it. Unregistered,
-- the pile was its own game's: its carriers took the timber and the game removed it empty; the host's pile stood alone
-- for 3 days. Sitting l64pl3: two such piles in the list 0.1 s after they came, registered 2.4 and 0.9 s later.
-- Checked: a pile taken in by the new-building way is registered by the next pile step (one write of amount 0), and
-- takes the host's stock in that step when the host's line is here; an empty pile is not touched; a registered one
-- not again; a gone pile in the list not; the switch pileRegAll off: as before (not registered by the pile step).
-- (the advisor) A STALE MARK: the registration marks are kept by address; a pile the pile look took in had no name and
-- left a bare mark, which made any later object in its memory count as registered: a new pile at a removed pile's
-- address (taken in by either way) is registered; a removed pile's mark is dropped.
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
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
local friendPiles = assert(upvalue(mod.tick, "friendPiles"), "friendPiles not found")
local addObj = assert(upvalue(mod.tick, "addObj"), "addObj not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local nextAddr = 0x50000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local region = obj({})
local names = 0
local function building(t, x, y, goods)
  local b = obj({ type = t, x = x, y = y, ownerPawn = lord, Region = region, Inventory = {}, onFire = false, writes = 0 })
  names = names + 1; local nm = "SMBuildingMaster_" .. names
  function b:GetFName() return { ToString = function() return nm end } end
  for g, a in pairs(goods or {}) do b.Inventory[#b.Inventory + 1] = { Type = g, amt = a } end
  function b:GetType() return self.type end
  function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function b:IsConstructed() return true end
  function b:isStorageTypeBuilding() return false end
  function b:isResidentialBuilding() return false end
  function b:addToInventory(r)
    self.writes = self.writes + 1
    for i, x in ipairs(self.Inventory) do
      if x.Type == r.Type then x.amt = x.amt + r.amt; if x.amt == 0 then table.remove(self.Inventory, i) end; return end
    end
    if r.amt ~= 0 then self.Inventory[#self.Inventory + 1] = { Type = r.Type, amt = r.amt } end
  end
  return b
end
local function stock(b) local t = {}; for _, x in ipairs(b.Inventory) do t[#t + 1] = x.Type .. "=" .. x.amt end; table.sort(t); return table.concat(t, ",") end
local arr, S
local function setup()
  arr = {}
  for i = 1, 30 do arr[i] = building(18, 1000 * i, 5000, { [16] = 3 }) end
  S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = arr }) }
  Coop.patch = { goodsAvail = function() return true end, pilegone = function() return true, "sent" end }
  Coop.goneB = nil
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.pileFast = true; F.on.stock = true; F.on.pileRegAll = true
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.dirty = {}; F.pileGone = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileWant = {}; F.pileN = #arr; F.pileRetry = nil
  F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T }; F.jobs = {}; F.refused = {}; F.holds = {}; F.regd = {}
  local list, map = {}, {}
  for _, b in ipairs(arr) do
    local k = string.format("%d@%d,%d", b.type, b.x / 10, b.y / 10)
    local e = { b = b, k = k, t = b.type, x = b.x / 10, y = b.y / 10, dump = false, store = false, res = false }
    list[#list + 1] = e; map[k] = e
  end
  F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = {}, byAddr = {} }
  F.hxAt = nil; F.on.exact = true
  sent = {}; logs = {}
end
local function line(body) onLine(S, { "1", "0", "F", "B", body }) end
-- this copy's own demolish: the pile at the list's end, taken in by the new-building way in the same tick
local function newPile(x, y, goods)
  local p = building(88, x, y, goods); arr[#arr + 1] = p
  addObj(F.idx, p, p.GetAddress())
  F.pileN = #arr                                            -- (the pile look's count already moved on: it saw nothing new)
  return p
end

-- 1. taken in by the new-building way, holding the friend's own refund: registered by the next pile step
setup()
local p1 = newPile(7000, 5000, { [17] = 4 })
check(F.idx.map["88@700,500"] ~= nil and F.regd[p1.GetAddress()] == nil, "the new-building way took the pile into the list, not registered (as in l83r44a)")
T = T + 0.07; friendPiles(S, T)
check(F.regd[p1.GetAddress()] ~= nil and p1.writes == 1 and stock(p1) == "17=4", "the next pile step registers it (one write of amount 0; its goods stay) (" .. p1.writes .. " write)")
check((F.stats.pileRegList or 0) == 1, "counted pileRegList (" .. tostring(F.stats.pileRegList) .. ")")
T = T + 0.07; friendPiles(S, T)
check(p1.writes == 1, "and only once")
line("88@700,500!|17=3,16=1")
T = T + 0.07; friendPiles(S, T)
check(stock(p1) == "16=1,17=3", "the host's line then: its stock written (" .. stock(p1) .. ")")
-- 2. the host's line already here: registered and given the host's stock in that step
setup()
line("88@800,500!|16=1")
local p2 = newPile(8000, 5000, { [17] = 4 })
T = T + 0.07; friendPiles(S, T)
check(F.regd[p2.GetAddress()] ~= nil and stock(p2) == "16=1", "the host's line came first: registered and the host's stock written in that step (" .. stock(p2) .. ")")
-- 3. an empty pile is not touched (a write's recount would remove it)
setup()
local p3 = newPile(9000, 5000, {})
T = T + 0.07; friendPiles(S, T)
check(p3.writes == 0 and F.regd[p3.GetAddress()] == nil, "an empty pile: not touched")
-- 4. a pile gone from the game (its actor cleared) is not touched
setup()
local p4 = newPile(6000, 5000, { [16] = 2 })
p4.type = 0; p4.x = 0; p4.y = 0; p4.live = false
T = T + 0.07; friendPiles(S, T)
check(p4.writes == 0, "a pile the game took away: not touched")
-- 5. the switch off: the pile step does not register it (the rule of before)
setup(); F.on.pileRegAll = false
local p5 = newPile(5000, 6000, { [17] = 4 })
T = T + 0.07; friendPiles(S, T)
check(p5.writes == 0 and F.regd[p5.GetAddress()] == nil, "Coop.facts.on.pileRegAll = false: not registered by the pile step (as before)")
F.on.pileRegAll = true
-- 6. a stale bare mark at the new pile's address (a nameless pile registered there before): registered all the same
setup()
local p6 = building(88, 7100, 5000, { [16] = 2 })
local a6 = p6.GetAddress()
F.regd[a6] = true
arr[#arr + 1] = p6; addObj(F.idx, p6, a6); F.pileN = #arr
T = T + 0.07; friendPiles(S, T)
check(p6.writes == 1 and F.regd[a6] == "SMBuildingMaster_" .. names, "a new pile at an address with a bare mark of before: registered all the same, its mark now its name (" .. p6.writes .. " write)")
-- 7. the pile look's own entry now carries a name: a new pile it takes in at a removed pile's address is registered
setup()
local p7 = building(88, 7200, 5000, { [17] = 1 })
local a7 = p7.GetAddress()
F.regd[a7] = "SMBuildingMaster_old"                      -- the mark of the object that lived there before
arr[#arr + 1] = p7                                         -- the pile look sees it (the count moved)
T = T + 0.07; friendPiles(S, T)
check(F.idx.map["88@720,500"] ~= nil and F.idx.map["88@720,500"].nm ~= nil and p7.writes == 1, "the pile look's new entry has a name, and a pile in a removed one's memory is registered (" .. p7.writes .. " write)")
-- 8. a pile this copy removes (the host's is gone): its mark is dropped
setup()
local pilesStep = assert(upvalue(mod.tick, "pilesStep"), "pilesStep not found")
local p8 = newPile(7300, 5000, { [16] = 1 })
T = T + 0.07; friendPiles(S, T)
local had8 = F.regd[p8.GetAddress()] ~= nil
line("88@730,500-")
pilesStep(S, T)
check(had8 and F.regd[p8.GetAddress()] == nil, "a pile removed here: its registration mark is dropped with it")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
return fail == 0
