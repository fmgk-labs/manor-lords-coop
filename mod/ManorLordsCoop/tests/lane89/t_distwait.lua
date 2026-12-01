-- Desk test (lane 89, task 89 item 1; r29final's 93@9265,7493): a host's per-building line that comes BEFORE its
-- building is in a friend's list is kept and applied when the building comes (coop_facts.lua friendDist, listedNow).
-- No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_distwait.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is lane 64's t_newb.lua's) Checked: the host's market goods of a rival's new stall that came first wait
-- and are handed to DIST in the tick the stall comes into the list (by its native record, by the list's tail, by the
-- people module's hand-over); a stall with no region yet waits for its region; a list for a building that never comes
-- is given up after cfg.distWaitMax s; the host's "no longer sent" ends the wait; the switch off: dropped, as before;
-- the workers and the level the host sent first are applied in the tick the building comes (not at the next look).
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
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendTick = assert(upvalue(mod.tick, "friendTick"), "friendTick not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")

local nextAddr = 0x30000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord, rival = obj({}), obj({})
local region = obj({})
local function building(t, x, y, owner, opts)
  opts = opts or {}
  local b = obj({ type = t, x = x, y = y, ownerPawn = owner, Region = region, Inventory = {}, onFire = false,
    buildPriority = 4, buildingFunction = opts.stall and 3 or 0, distributedGoods = {}, assignedFamilyIDs = {}, numActiveWorkerFamilies = 0, lv = 1 })
  function b:GetType() return self.type end
  function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function b:IsConstructed() return true end
  function b:isStorageTypeBuilding() return false end
  function b:isResidentialBuilding() return false end
  function b:addToInventory(r) end
  function b:getRegion() return { workerFamilies = {} } end
  if opts.noRegion then b.Region = nil end
  return b
end
local arr, S, CH, recs, dist, fixed
local function setup()
  arr = {}; recs = {}; dist = {}; fixed = {}
  for i = 1, 6 do arr[i] = building(18, 1000 * i, 5000, lord) end
  S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = arr }) }
  function S.eng:getDaysTotal() return 400 end
  Coop.patch = { fn = true, goodsAvail = function() return true end, goodsOn = function() return true end,
    distOn = function() return true end, dGen = 1, distSet = function(a, list) dist[#dist + 1] = { a = a, list = list, t = T }; return true end }
  Coop.snap = { takeChanged = function() local c = CH; CH = nil; return c end,
    building = function(a) return recs[a] end, obj = function(r) return r.b end }
  Coop.town = { fixFamilies = function(b, want) fixed[#fixed + 1] = { b = b, want = table.concat(want, ","), t = T }; b.assignedFamilyIDs = want; return "ok" end }
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.stock = true; F.on.exact = true
  F.on.bar = false; F.on.newAtOnce = true; F.on.rivals = true; F.on.values = true; F.on.dist = true; F.on.distWait = nil
  F.on.rivalWorkers = true; F.on.levels = true; F.on.workDiag = false
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.dirty = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileGone = {}
  F.stats = {}; F.jobs = {}; F.refused = {}; F.holds = {}; F.holdR = {}; F.made = {}; F.recountList = {}
  F.hostW = {}; F.hostD = {}; F.dDirty = {}; F.dWait = {}; F.dGen = 1; F.hostL = {}; F.hostLT = {}; F.finAt = {}
  F.wSince = {}; F.wIdle = {}; F.dWaitSaid = 0
  F.t = { miss = -1e9, index = T, piles = T, lineIn = T, idxN = T, apply = T, dist = T, fam = T, live = T, lv = T, prune = T, quick = T, reg = T, wk = T, xSilent = 0, xTick = T }
  F.hostExact = true; F.regIdx = nil; F.tailN = nil
  local list, map = {}, {}
  for _, b in ipairs(arr) do
    local k = string.format("%d@%d,%d", b.type, b.x / 10, b.y / 10)
    local e = { b = b, k = k, t = b.type, x = b.x / 10, y = b.y / 10, dump = false, store = false, res = false }
    list[#list + 1] = e; map[k] = e
  end
  F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = { [rival.GetAddress()] = true } }
  F.hxAt = nil
  sent = {}; logs = {}
end
local function line(sub, body) onLine(S, { "1", "0", "F", sub, body }) end
local function tick(dt) T = T + (dt or 0.02); friendTick(S, T) end
local function handed(b) for _, d in ipairs(dist) do if d.a == b.GetAddress() then return d end end end
local K = "93@9265,7493"

-- 1. the host's market goods of a rival's new stall came first ("-": empty); the stall comes 0.5 s later by its native
--    record: handed over in that tick
setup(); tick()
line("D", K .. "=-"); tick(0.3)
check(F.dWait[K] ~= nil and F.dDirty[K] and #dist == 0, "1. the host's list with no building here waits (F.dWait), not dropped")
local st1 = building(93, 92650, 74930, rival, { stall = true }); arr[#arr + 1] = st1; recs[st1.GetAddress()] = { a = st1.GetAddress(), b = st1 }
CH = { [st1.GetAddress()] = true }; tick(0.05)
local d1 = handed(st1)
check(d1 and d1.list == "-" and d1.t == T, "1. the stall comes by its native record: the host's list handed to DIST in that tick (" .. tostring(d1 and d1.list) .. ")")
check(F.dWait[K] == nil and not F.dDirty[K] and (F.stats.distWaited or 0) == 1, "1. ... the wait ends and is counted (distWaited 1)")
check(logs[#logs] and logs[#logs]:find("waited", 1, true) ~= nil, "1. ... and logged: " .. tostring(logs[#logs]))

-- 2. the same by the list's tail (no native record: a plot piece the game made)
setup(); tick()
line("D", K .. "=216:3,257:1"); tick(0.3)
local st2 = building(93, 92650, 74930, rival, { stall = true }); arr[#arr + 1] = st2
tick(0.05)
local d2 = handed(st2)
check(d2 and d2.list == "216:3,257:1" and d2.t == T, "2. the stall read from the list's tail: handed over in that tick (" .. tostring(d2 and d2.list) .. ")")

-- 3. the same by the people module's hand-over (F.newHere): handed over in that call
setup(); tick()
line("D", K .. "=-"); tick(0.3)
local st3 = building(93, 92650, 74930, rival, { stall = true }); arr[#arr + 1] = st3
local n0 = #dist; F.newHere(st3)
local d3 = handed(st3)
check(#dist == n0 + 1 and d3 and d3.t == T, "3. F.newHere: the host's list handed over in the call that made the stall")

-- 4. a stall in the list with no region yet: waits; its region comes: handed over at the next look (0.25 s)
setup(); tick()
local st4 = building(93, 92650, 74930, rival, { stall = true, noRegion = true }); arr[#arr + 1] = st4; tick(0.05)
line("D", K .. "=-"); tick(0.05)
check(not handed(st4) and F.dWait[K] ~= nil, "4. no region yet: not handed over, waiting")
st4.Region = region; tick(0.3)
check(handed(st4) ~= nil and F.dWait[K] == nil, "4. its region came: handed over at the next look")

-- 5. a list whose building never comes: given up after cfg.distWaitMax s
setup(); tick()
line("D", "93@1,1=-"); tick(0.3)
for _ = 1, 30 do tick(2.5) end
check(F.dWait["93@1,1"] == nil and not F.dDirty["93@1,1"] and (F.stats.distGaveUp or 0) == 1, "5. a building that never comes: given up after " .. tostring(F.cfg.distWaitMax) .. " s (distGaveUp 1)")

-- 6. the host's "no longer sent" ends the wait
setup(); tick()
line("D", K .. "=-"); tick(0.3)
line("B", K .. "-")
check(F.dWait[K] == nil and not F.dDirty[K], "6. the host's 'no longer sent': the wait ends")

-- 7. the switch off: dropped, as before (the stall that comes after gets nothing until the host's next line)
setup(); F.on.distWait = false; tick()
line("D", K .. "=-"); tick(0.3)
local st7 = building(93, 92650, 74930, rival, { stall = true }); arr[#arr + 1] = st7; recs[st7.GetAddress()] = { a = st7.GetAddress(), b = st7 }
check(not F.dDirty[K], "7. Coop.facts.on.distWait = false: the list is dropped when no building is here (the rule of before)")
CH = { [st7.GetAddress()] = true }; tick(0.05); tick(0.3)
check(handed(st7) == nil, "7. ... and the stall that comes after gets no hand-over by the wait")
F.on.distWait = nil

-- 8. the workers and the level the host sent first: applied in the tick the building comes, not at the next look
setup(); tick()
line("W", "3@8981,7789=7/1"); line("L", "3@8981,7789=2"); tick(0.6); tick(1.1)    -- (both looks ran once without it)
F.t.wk = T; F.t.lv = T                                                              -- (a look has just run)
local h8 = building(3, 89810, 77890, rival); arr[#arr + 1] = h8; recs[h8.GetAddress()] = { a = h8.GetAddress(), b = h8 }
CH = { [h8.GetAddress()] = true }; tick(0.05)
check(h8.lv == 2, "8. the level the host sent first: written in the tick the building came (" .. tostring(h8.lv) .. ")")
check(F.wSince["3@8981,7789"] == T, "8. the workers the host sent first: their first look in the tick the building came (the two looks of the rule)")
tick(0.6)
check(#fixed >= 1 and fixed[1].b == h8 and fixed[1].want == "7", "8. ... and set at the rule's second look, 0.6 s later (" .. tostring(fixed[1] and fixed[1].want) .. ")")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
