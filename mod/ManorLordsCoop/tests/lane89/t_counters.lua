-- Desk test (lane 89, round 17, item 4; lane 82's l82s2 day 381, bs 3@9461,6964 numStoredGeneric): THE HOST'S STORAGE COUNTERS
-- (coop_facts.lua countersHost / nc item / countersFix; switch Coop.facts.on.counters). The host's game left a building's
-- numStoredGeneric at 4 for 3.2 s while its goods summed 6; a friend's write of goods recounts them (6). No game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_counters.lua
-- (the harness is lane 87's t_sites.lua's facts part; the mock building recounts at a write like the game)
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 500.0
os.clock = function() return T end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
_G.Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
local C = _G.Coop
assert(loadfile(SCRIPTS .. "coop_facts.lua"))()
local F = C.facts
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local hostPassJob = assert(upvalue(mod.tick, "hostPassJob"), "hostPassJob not found")
local friendPassJob = assert(upvalue(mod.tick, "friendPassJob"), "friendPassJob not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local na = 0x30000
local function obj(o) na = na + 16; local a = na; o.live = true; o.GetAddress = function() return a end; return o end
local lord, region = obj({}), obj({})
-- a building whose own game recounts the three counters at every write of goods (generic = every good here)
local function building(t, x, y, goods, built)
  local b = obj({ type = t, x = x, y = y, ownerPawn = lord, Region = region, Inventory = {}, onFire = false, Data = { constructed = built ~= false },
                  numStoredGeneric = 0, numStoredLarge = 0, numStoredPantry = 0 })
  for g, a in pairs(goods or {}) do b.Inventory[#b.Inventory + 1] = { Type = g, amt = a }; b.numStoredGeneric = b.numStoredGeneric + a end
  function b:GetType() return self.type end
  function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function b:IsConstructed() return self.Data.constructed end
  function b:isStorageTypeBuilding() return false end
  function b:isResidentialBuilding() return false end
  function b:recount() local s = 0; for _, r in ipairs(self.Inventory) do s = s + r.amt end; self.numStoredGeneric = s end
  function b:addToInventory(r)
    for i, x in ipairs(self.Inventory) do
      if x.Type == r.Type then x.amt = x.amt + r.amt; if x.amt == 0 then table.remove(self.Inventory, i) end; self:recount(); return end
    end
    if r.amt ~= 0 then self.Inventory[#self.Inventory + 1] = { Type = r.Type, amt = r.amt } end
    self:recount()
  end
  return b
end
local function stock(b) local t = {}; for _, x in ipairs(b.Inventory) do t[#t + 1] = x.Type .. "=" .. x.amt end; table.sort(t); return table.concat(t, ",") end
local arr, S, house, hk
local function pass1() local st = {}; for _ = 1, 500 do if hostPassJob(st) then return end end end
local function fpass(quick) local st = { quick = quick }; for _ = 1, 200 do if friendPassJob(st) then return end end end
local recs                                                     -- the native table (host): the game's counters at this frame
local function setup(role)
  arr = {}
  for i = 1, 4 do arr[i] = building(18, 1000 * i, 5000, { [16] = 3 }) end
  house = building(3, 9461, 6964, { [17] = 2, [16] = 4 }, true); arr[#arr + 1] = house; hk = "3@946,696"
  S = { role = role, worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = arr }) }
  C.patch = { goodsAvail = function() return true end }
  C.goneB = nil; C.sites = nil; C.hold = nil
  recs = {}
  for _, b in ipairs(arr) do recs[b.GetAddress()] = { a = b.GetAddress(), cons = true, inv = nil, nsg = b.numStoredGeneric, nsl = 0, nsp = 0 } end
  C.snap = { buildings = function() return {} end, building = function(a) return recs[a] end }
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = role == "friend"; F.on.stock = true; F.on.bar = true; F.on.values = false
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.unfin = {}; F.dirty = {}; F.pileGone = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileWant = {}; F.pileN = #arr
  F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T }; F.jobs = {}; F.refused = {}; F.holds = {}; F.siteSaid = nil; F.cntErrSaid = nil; F.cntSaid = nil
  local list, map = {}, {}
  for _, b in ipairs(arr) do
    local k = string.format("%d@%d,%d", b.type, b.x / 10, b.y / 10)
    local e = { b = b, k = k, t = b.type, x = b.x / 10, y = b.y / 10, dump = false, store = false, res = false }
    list[#list + 1] = e; map[k] = e
  end
  F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = {} }
  F.on.exact = true
  sent = {}; logs = {}
end
local function entry(k) for _, l in ipairs(sent) do for ent in l:gsub("^F B ", ""):gmatch("[^;]+") do if ent:sub(1, #k) == k then return ent end end end end
local function line(body) onLine(S, { "1", "0", "F", "B", body }) end
local function cnt(b) return string.format("%d.%d.%d", b.numStoredGeneric, b.numStoredLarge, b.numStoredPantry) end

print("[host: the counters go out with a change of them, and whole with a keyframe]")
setup("host"); pass1()
check(entry(hk) ~= nil and entry(hk):find("nc=6.0.0", 1, true) ~= nil, "a complete entry carries the counters (" .. tostring(entry(hk)) .. ")")
sent = {}; T = T + 1.0; pass1()
check(entry(hk) == nil, "unchanged: nothing sent")
-- the host's game moves its counter without its goods (l82s2: 6 -> 4, the goods still 6)
recs[house.GetAddress()].nsg = 4; sent = {}; T = T + 1.0; pass1()
check(entry(hk) == hk .. "|nc=4.0.0", "the counter alone changed: an entry with nc only (" .. tostring(entry(hk)) .. ")")
sent = {}; T = T + 1.0; pass1(); check(entry(hk) == nil, "and once")
recs[house.GetAddress()].nsg = 6; sent = {}; T = T + 1.0; pass1()
check(entry(hk) == hk .. "|nc=6.0.0", "and back")
F.on.counters = false; recs[house.GetAddress()].nsg = 3; sent = {}; T = T + 1.0; pass1()
check(entry(hk) == nil, "Coop.facts.on.counters = false: no nc")
F.on.counters = true
setup("host"); C.snap = nil; pass1()
check(entry(hk) ~= nil and entry(hk):find("nc=", 1, true) == nil, "no native table: no nc (nothing else changes)")

print("[friend: the counters are the host's when its goods are]")
setup("friend")
-- the host's house: goods 16=4, 17=2 (the sum 6), its counter 4; here the goods the same, the game's own recount 6
for _, b in ipairs({ house }) do b.Inventory = { { Type = 16, amt = 4 }, { Type = 17, amt = 2 } }; b:recount() end
line(hk .. "!|16=4,17=2,nc=4.0.0"); fpass(true)
check(cnt(house) == "4.0.0", "the counters are the host's (" .. cnt(house) .. ", the goods " .. stock(house) .. ")")
check((F.stats.cntWrite or 0) == 1 and (F.stats.cntErr or 0) == 0, "one write, no error")
fpass(true); fpass(false)
check((F.stats.cntWrite or 0) == 1, "unchanged: no second write")
-- the game recounts here (a goods change of the mod's own writes) and it is put back
house:recount(); fpass(false)
check(cnt(house) == "4.0.0" and (F.stats.cntWrite or 0) == 2, "the game's own recount here: put back to the host's (" .. cnt(house) .. ")")
-- the host's counter again the goods' sum: the friend's follows
line(hk .. "|nc=6.0.0"); fpass(true)
check(cnt(house) == "6.0.0", "the host's counter as its goods: the friend's too (" .. cnt(house) .. ")")
-- the goods are written first (a difference in goods waits for its write): the counters follow in a later pass
setup("friend"); house.Inventory = {}; house:recount()
line(hk .. "!|16=4,17=2,nc=4.0.0"); fpass(true)
check(stock(house) == "16=4,17=2", "the goods are written (" .. stock(house) .. ")")
fpass(true)
check(cnt(house) == "4.0.0", "... and then the counters (" .. cnt(house) .. ")")
-- a host that never sent nc: nothing is touched
setup("friend"); house.numStoredGeneric = 6; line(hk .. "!|16=4,17=2"); fpass(true); fpass(true)
check((F.stats.cntWrite or 0) == 0 and house.numStoredGeneric == 6, "no nc from the host: counters untouched")
-- an unwritable counter: one try per line, no loop
setup("friend"); house.Inventory = { { Type = 16, amt = 4 }, { Type = 17, amt = 2 } }
house.numStoredGeneric = nil                                  -- the property reads 6 and refuses a write
setmetatable(house, { __index = function(_, k) if k == "numStoredGeneric" then return 6 end end,
                      __newindex = function(t, k, v) if k == "numStoredGeneric" then error("not writable") end; rawset(t, k, v) end })
line(hk .. "!|16=4,17=2,nc=4.0.0"); fpass(true); fpass(true); fpass(false); fpass(false)
check((F.stats.cntErr or 0) == 1 and (F.stats.cntWrite or 0) == 1, "a counter that cannot be written: one try for the line, then none (errors " .. tostring(F.stats.cntErr) .. ", tries " .. tostring(F.stats.cntWrite) .. ")")
print(string.format("== %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
