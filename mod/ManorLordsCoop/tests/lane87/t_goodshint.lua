-- Lane 87 desk test (no game), round 3 of 2026-11-21 (report 31 B, G1): a friend's facts module tells the scene
-- module of every building it has just written (exact mode), in the same tick, after all of that building's goods are
-- written, so the scene module reads its goods while the game's redraw of them is new (g87a: 166 of a friend's 168 own
-- redraws came in the frame of its write). The harness is lane 76's t_fast.lua. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_goodshint.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
local hints = {}
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end },
  -- the scene module as the facts module sees it: the hint is recorded with the building's stock at that moment
  scene = { goodsNow = function(k) hints[#hints + 1] = k end, stockSeen = function() end },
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
local friendFast = upvalue(mod.tick, "friendFast")
local friendPassJob = upvalue(mod.tick, "friendPassJob")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
check(friendFast ~= nil and friendPassJob ~= nil, "the facts module's two write paths found (friendFast, friendPassJob)")

local nextAddr = 0x30000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord, region = obj({}), obj({})
local stockAtHint = {}
local function building(t, x, y, goods)
  local b = obj({ type = t, x = x, y = y, ownerPawn = lord, Region = region, Inventory = {}, onFire = false })
  for g, a in pairs(goods or {}) do b.Inventory[#b.Inventory + 1] = { Type = g, amt = a } end
  function b:GetType() return self.type end
  function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function b:IsConstructed() return true end
  function b:isStorageTypeBuilding() return false end
  function b:isResidentialBuilding() return false end
  function b:addToInventory(r)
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
  for i = 1, 4 do arr[i] = building(18, 1000 * i, 5000, { [16] = 3, [17] = 10 }) end
  S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = arr }) }
  Coop.patch = { goodsAvail = function() return true end }
  Coop.snap = { takeChanged = function() return nil end }
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.stock = true; F.on.exact = true
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.dirty = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileGone = {}
  F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T }; F.jobs = {}; F.refused = {}; F.holds = {}
  local list, map = {}, {}
  for _, b in ipairs(arr) do
    local k = string.format("%d@%d,%d", b.type, b.x / 10, b.y / 10)
    local e = { b = b, k = k, t = b.type, x = b.x / 10, y = b.y / 10, dump = false, store = false, res = false }
    list[#list + 1] = e; map[k] = e
  end
  F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = {} }
  F.hxAt = nil; F.wrote = nil
  sent = {}; logs = {}
end
local function line(body) onLine(S, { "1", "0", "F", "B", body }) end
-- the hint carries the building's stock at that moment: every good of it written before the scene module reads
Coop.scene.goodsNow = function(k)
  hints[#hints + 1] = k
  local e = F.idx.map[k]; stockAtHint[#hints] = e and stock(e.b) or "?"
end

print("[1. the fast path: the host's line written in the tick it came, the scene module told once a building, after all its goods]")
if friendFast then
  setup()
  line("18@100,500!|16=3|17=10"); line("18@200,500!|16=3|17=10")
  friendFast(T); hints = {}; stockAtHint = {}
  line("18@100,500|16=5|17=12")
  T = T + 0.01; friendFast(T)
  check(stock(arr[1]) == "16=5,17=12", "the building written in the line's tick (" .. stock(arr[1]) .. ")")
  check(#hints == 1 and hints[1] == "18@100,500", "the scene module told once, for that building (" .. table.concat(hints, " ") .. ")")
  check(stockAtHint[1] == "16=5,17=12", "told after both goods were written (" .. tostring(stockAtHint[1]) .. ")")
  hints = {}; T = T + 0.01; friendFast(T)
  check(#hints == 0, "nothing written: nothing told")
  line("18@200,500|16=3|17=10"); hints = {}; T = T + 0.01; friendFast(T)
  check(#hints == 0, "the host's line with the amounts this copy has already: nothing written, nothing told")
end

print("[2. the full pass: a building's goods written in one step, the scene module told in that step]")
if friendPassJob then
  setup()
  line("18@300,500!|16=1|17=2"); line("18@400,500!|16=3|17=10")
  F.dirty = {}                                                       -- left to the pass, not the fast path
  hints = {}; stockAtHint = {}
  local st = {}
  for _ = 1, 200 do if friendPassJob(st) then break end end
  check(stock(arr[3]) == "16=1,17=2", "the pass wrote the building (" .. stock(arr[3]) .. ")")
  local n3 = 0; for _, k in ipairs(hints) do if k == "18@300,500" then n3 = n3 + 1 end end
  check(n3 == 1, "the scene module told once for it (" .. table.concat(hints, " ") .. ")")
  local at = nil; for i, k in ipairs(hints) do if k == "18@300,500" then at = stockAtHint[i] end end
  check(at == "16=1,17=2", "told after both of its goods were written (" .. tostring(at) .. ")")
  check(not (F.wrote and next(F.wrote)), "nothing left marked")
end

print("[3. without the scene module's hint (an older scene module): the writes as before]")
if friendFast then
  setup()
  local saved = Coop.scene.goodsNow; Coop.scene.goodsNow = nil
  line("18@100,500!|16=3|17=10"); friendFast(T); line("18@100,500|16=8|17=10"); T = T + 0.01
  local ok = pcall(friendFast, T)
  check(ok and stock(arr[1]) == "16=8,17=10", "written, no error (" .. stock(arr[1]) .. ")")
  Coop.scene.goodsNow = saved
end

print("[4. (lane 87, round 6: report 36 C) the host's line waits for its building here: tried in every tick, written when it comes]")
if friendFast then
  setup(); F.keyWait = {}; F.cfg.keyWaitMax = 3.0
  local recountSoon = F.recountSoon
  -- the host's upgrade changed the type in place first (18 -> 8): its whole line for the new name comes before this copy's call
  line("8@100,500!|16=3|17=12")
  T = T + 0.01; friendFast(T)
  check(F.keyWait["8@100,500"] ~= nil and (F.stats.keyWaitArmed or 0) == 1, "no building of that name here yet: the line kept waiting (keyWaitArmed)")
  check(stock(arr[1]) == "16=3,17=10", "nothing written to the old building (" .. stock(arr[1]) .. ")")
  T = T + 0.15; friendFast(T)
  check(F.keyWait["8@100,500"] ~= nil and stock(arr[1]) == "16=3,17=10", "tried again in the next tick: still not here")
  arr[1].type = 8                                                    -- this copy's upgrade: its type changes in place
  T = T + 0.15; friendFast(T)
  check(stock(arr[1]) == "16=3,17=12" and F.keyWait["8@100,500"] == nil and (F.stats.keyWaitFound or 0) == 1, "in the tick it changed: renamed and written (" .. stock(arr[1]) .. ")")
  check(F.idx.map["8@100,500"] ~= nil and F.idx.map["18@100,500"] == nil, "the list's entry renamed")
  local said = false; for _, l in ipairs(logs) do if l:find("waited", 1, true) and l:find("8@100,500", 1, true) then said = true end end
  check(said, "its wait logged")
  -- a name that never comes: dropped after keyWaitMax
  line("9@777,777!|16=1")
  T = T + 0.01; friendFast(T)
  check(F.keyWait["9@777,777"] ~= nil, "a name with no building: waiting")
  T = T + 3.2; friendFast(T)
  check(F.keyWait["9@777,777"] == nil and (F.stats.keyWaitGaveUp or 0) >= 1, "dropped after keyWaitMax (the full pass still takes it)")
  -- this copy's own upgrade call arms the host's names at that place again (a line older than keyWaitMax)
  line("8@200,500!|16=4|17=9")
  T = T + 0.01; friendFast(T)
  T = T + 3.2; friendFast(T)
  check(F.keyWait["8@200,500"] == nil, "its first wait over")
  local a0 = F.stats.keyWaitArmed or 0
  if recountSoon then recountSoon(arr[2], 2.0) end
  check(F.keyWait["8@200,500"] ~= nil and (F.stats.keyWaitArmed or 0) == a0 + 1, "this copy's upgrade call arms the host's new name at that place again")
  arr[2].type = 8
  T = T + 0.1; friendFast(T)
  check(stock(arr[2]) == "16=4,17=9", "written in the tick the type changed (" .. stock(arr[2]) .. ")")
  -- the switch off: nothing kept
  setup(); F.keyWait = {}; F.on.keyWait = false
  line("8@300,500!|16=1|17=1"); T = T + 0.01; friendFast(T)
  check(next(F.keyWait) == nil, "keyWait off: nothing kept (the code before)")
  F.on.keyWait = true
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
