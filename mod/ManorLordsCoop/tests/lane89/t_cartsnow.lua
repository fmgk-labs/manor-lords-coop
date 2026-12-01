-- Desk test (lane 89, round 17, item 2: l89ae day 345 rr Resource_Handcart_C, l89v day 342): THE HOST'S CART LOOK BEFORE ITS
-- OWN "BUILT" (coop_x_scene.lua Q.cartsNow; coop_facts.lua at cn=1; coop_sites.lua before B IS ...=b). A friend finishes a
-- building on the host's word and its game makes that building's carts in the finish; the host's snapshot with its own new
-- stands went out up to 0.4 s later, so the friend's scan met its own new carts with the snapshot from before the finish and
-- retired all of them (the no-grace rule), then minted them again 1.5 s later. No game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_cartsnow.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local function valid(o) return type(o) == "table" and not o.dead end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
-- which upvalue slot of fn holds name (for setupvalue)
local function upslot(fn, name) for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then return end; if n == name then return i end end end

-- ================================================================ 1. Q.cartsNow
print("[1. coop_x_scene.lua Q.cartsNow: the look is made at once, only on the host in its world]")
do
  local nextAddr = 0x5000
  local function obj(t) nextAddr = nextAddr + 0x40; local a = nextAddr; t.GetAddress = function() return a end; t.IsValid = function(self) return not self.dead end; return t end
  _G.StaticFindObject = function() return obj({}) end
  _G.LoadAsset = function() return nil end
  local logs = {}
  local S = { role = "host", worlds = 1, loads = 1, ticks = 1, on = true, eng = { buildingArr = {} }, p1 = obj({}) }
  local C = { s = S, modules = {} }
  _G.Coop = C
  function C.register(name, m) C.modules[name] = m; return m end
  C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
            log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
  C.snap = { buildings = function() return {} end, building = function() return nil end, obj = function() return nil end }
  assert(loadfile(SCRIPTS .. "coop_x_scene.lua"))()
  local Q = C.scene
  check(type(Q.cartsNow) == "function" and Q.cfg.finishLook == true, "1a. Q.cartsNow exists and is on by default")
  local slot = upslot(Q.cartsNow, "hostCarts")
  check(slot ~= nil, "1b. the look of the normal tick (hostCarts) is what it calls")
  local looks = {}
  debug.setupvalue(Q.cartsNow, slot, function(s, clock) looks[#looks + 1] = { s = s, at = clock, tCart = Q.tCart } end)
  Q.S = S; Q.world = 1; Q.carts = {}; Q.tCart = 99.95
  check(Q.cartsNow("test") == true and #looks == 1 and looks[1].s == S and looks[1].at == T and looks[1].tCart == -1e9, "1c. the look is made now, whatever its interval (its last time put back, not skipped by the 0.4 s)")
  check((Q.stats.cartsNow or 0) == 1, "1d. counted (stats cartsNow " .. tostring(Q.stats.cartsNow) .. ")")
  Q.cfg.finishLook = false
  check(Q.cartsNow("test") == false and #looks == 1, "1e. Coop.scene.cfg.finishLook = false: no look")
  Q.cfg.finishLook = true
  S.role = "friend"; check(Q.cartsNow("test") == false and #looks == 1, "1f. a friend makes none"); S.role = "host"
  Q.world = 2; check(Q.cartsNow("test") == false and #looks == 1, "1g. the scene still of another world: none"); Q.world = 1
  C.hold = true; check(Q.cartsNow("test") == false and #looks == 1, "1h. a join or resync: none"); C.hold = nil
  C.s = {}; check(Q.cartsNow("test") == false and #looks == 1, "1i. another session: none"); C.s = S
  debug.setupvalue(Q.cartsNow, slot, function() error("boom") end)
  check(Q.cartsNow("test") == false and (Q.stats.cartsNowErr or 0) == 1, "1j. an error in the look is caught and counted (" .. tostring(Q.stats.cartsNowErr) .. ")")
end

-- ================================================================ 2. the sites module
print("[2. coop_sites.lua: the look goes out before B IS ...=b, and only then]")
do
  local events = {}
  local nextAddr = 0x1000
  local BM = {}; BM.__index = BM
  function BM:GetAddress() return self.addr end
  function BM:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function BM:IsRubble() return false end
  function BM:getConstructionProgress() return self.p or 0.5 end
  local function building(t, x, y, built)
    nextAddr = nextAddr + 0x100
    return setmetatable({ t = t, x = x, y = y, addr = nextAddr, Data = { constructed = built and true or false }, onFire = false, sleep = false, valid = true }, BM)
  end
  local arr = {}
  local S = { role = "host", worlds = 1, loads = 1, eng = { buildingArr = arr } }
  local C = { s = S, modules = {} }
  _G.Coop = C
  function C.register(name, m) C.modules[name] = m; return m end
  C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end,
            log = function() end, send = function(l) events[#events + 1] = l end }
  C.town = { quiet = function(f) f() end }
  C.patch = { fn = true, send = function() end, tick = function() end, status = function() return { state = "ready", finish = true, items = {} } end }
  C.scene = { cartsNow = function(why) events[#events + 1] = "LOOK " .. tostring(why); return true end }
  assert(loadfile(SCRIPTS .. "coop_sites.lua"))()
  local B, M = C.sites, C.modules.sites
  local a = building(18, 1000, 2000, false); arr[1] = a
  local b2 = building(4, 5000, 2000, false); arr[2] = b2
  T = 200.0; M.tick(S, T); T = T + 1.1; M.tick(S, T)
  local has = {}
  for _, l in ipairs(events) do if l:find("B IS", 1, true) then has[#has + 1] = l end end
  check(#has == 0, "2a. nothing finished: no B IS and no look (" .. #events .. " lines)")
  events = {}
  a.Data.constructed = true; T = T + 1.1; M.tick(S, T)
  local look, is
  for i, l in ipairs(events) do if l == "LOOK B IS" then look = look or i end; if l:find("B IS", 1, true) and l:sub(1, 4) ~= "LOOK" then is = is or i end end
  check(look ~= nil and is ~= nil and look < is and (events[is] or ""):find("18@100,200=b", 1, true) ~= nil, "2b. a site finished on the host: the look goes out before B IS (events: " .. table.concat(events, " | ") .. ")")
  -- a site that is gone for another reason (the building no longer there): B IS =n, no look
  events = {}
  b2.dead = true; T = T + 1.1; M.tick(S, T)
  local n, looks = nil, 0
  for _, l in ipairs(events) do if l:find("4@500,200=n", 1, true) then n = true end; if l == "LOOK B IS" then looks = looks + 1 end end
  check(n == true and looks == 0, "2c. a site gone without being built (=n): no look (" .. table.concat(events, " | ") .. ")")
  -- with no scene module the B IS still goes out
  events = {}; C.scene = nil
  local c3 = building(18, 3000, 2000, false); arr[3] = c3; T = T + 1.1; M.tick(S, T)
  c3.Data.constructed = true; T = T + 1.1; M.tick(S, T)
  local isLine = nil; for _, l in ipairs(events) do if l:find("B IS", 1, true) then isLine = l end end
  check(isLine ~= nil and isLine:find("18@300,200=b", 1, true) ~= nil, "2d. without the scene module B IS goes out as before (" .. tostring(isLine) .. ")")
end

-- ================================================================ 3. the facts module
print("[3. coop_facts.lua: the look goes out before the entry that says cn=1, once for a finish]")
do
  T = 500.0
  local events, mod = {}, nil
  local function live(o) return type(o) == "table" and o.live == true end
  _G.Coop = {
    register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
    api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
      btype = function(b) return b.type end,
      log = function() end, send = function(line) events[#events + 1] = line end }
  }
  local C = _G.Coop
  C.scene = { cartsNow = function(why) events[#events + 1] = "LOOK " .. tostring(why); return true end }
  assert(loadfile(SCRIPTS .. "coop_facts.lua"))()
  local F = C.facts
  local hostPassJob = assert(upvalue(mod.tick, "hostPassJob"), "hostPassJob not found")
  local na = 0x30000
  local function obj(o) na = na + 16; local a = na; o.live = true; o.GetAddress = function() return a end; return o end
  local lord, region = obj({}), obj({})
  local function building(t, x, y, goods, built)
    local b = obj({ type = t, x = x, y = y, ownerPawn = lord, Region = region, Inventory = {}, onFire = false, Data = { constructed = built ~= false } })
    for g, a in pairs(goods or {}) do b.Inventory[#b.Inventory + 1] = { Type = g, amt = a } end
    function b:GetType() return self.type end
    function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
    function b:IsConstructed() return self.Data.constructed end
    function b:isStorageTypeBuilding() return false end
    function b:isResidentialBuilding() return false end
    return b
  end
  local arr, S, site, sk
  local function pass1() local st = {}; for _ = 1, 500 do if hostPassJob(st) then return end end end
  local function setup()
    arr = {}
    for i = 1, 6 do arr[i] = building(18, 1000 * i, 5000, { [16] = 3 }) end
    site = building(18, 9000, 5000, { [17] = 2 }, false); arr[#arr + 1] = site; sk = "18@900,500"
    S = { role = "host", worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = arr }) }
    C.s = S
    C.patch = { goodsAvail = function() return true end }
    C.goneB = nil; C.snap = nil; C.sites = nil; C.hold = nil
    F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = false; F.on.stock = true; F.on.bar = true; F.on.values = false
    F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.unfin = {}; F.dirty = {}; F.pileGone = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileWant = {}; F.pileN = #arr
    F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T }; F.jobs = {}; F.refused = {}; F.holds = {}; F.siteSaid = nil
    local list, map = {}, {}
    for _, b in ipairs(arr) do
      local k = string.format("%d@%d,%d", b.type, b.x / 10, b.y / 10)
      local e = { b = b, k = k, t = b.type, x = b.x / 10, y = b.y / 10, dump = false, store = false, res = false }
      list[#list + 1] = e; map[k] = e
    end
    F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = {} }
    F.on.exact = true
    events = {}
  end
  local function order()
    local look, cn
    for i, l in ipairs(events) do if l == "LOOK cn=1" then look = look or i end; if l:find(sk .. "|", 1, true) and l:find("cn=1", 1, true) then cn = cn or i end end
    return look, cn
  end
  local function looks() local n = 0; for _, l in ipairs(events) do if l == "LOOK cn=1" then n = n + 1 end end; return n end
  setup(); pass1()
  check(looks() == 0, "3a. a site not finished: no look")
  events = {}; T = T + 1.0; pass1()
  check(looks() == 0, "3b. an unchanged pass: none")
  events = {}; site.Inventory = {}; site.Data.constructed = true; T = T + 1.0; pass1()
  local look, cn = order()
  check(look ~= nil and cn ~= nil and look < cn and looks() == 1, "3c. the pass that sees it finished: the look goes out before the entry with cn=1 (look at " .. tostring(look) .. ", entry at " .. tostring(cn) .. " of " .. #events .. " lines)")
  events = {}; T = T + 1.0; pass1(); F.keyframe(); T = T + 1.0; pass1()
  check(looks() == 0, "3d. cn=1 is said once: no second look (a keyframe included)")
  C.scene = nil
  setup(); pass1(); events = {}; site.Inventory = {}; site.Data.constructed = true; T = T + 1.0; pass1()
  local okCn = false; for _, l in ipairs(events) do if l:find("cn=1", 1, true) then okCn = true end end
  check(okCn, "3e. without the scene module the line goes out as before")
end
print(string.format("== %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
