-- Desk test (lane 89, after l89d): a friend writes the host's new house values of a building it read as finished up to
-- four passes ago and that is being upgraded now (coop_facts.lua evalBuilding; switch Coop.facts.on.upgFresh). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_upgfresh.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89d day 374: a rival house 3@9586,6776 got an extension change; the host sent refueled 1 and refuelDay 11
-- 0.4-0.7 s after its change, and the friend wrote them 3.4-3.6 s after the line came (the fast path keeps the state
-- of the last full read: finished; the upgrade's values were written only from a state read as "not finished").
-- (the harness is lane 76's t_fast.lua, cut down)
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
local friendFast = assert(upvalue(mod.tick, "friendFast"), "friendFast not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local nextAddr = 0x60000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord, rival = obj({}), obj({ isBandit = false })
local region = obj({})
local function house(x, y)
  local b = obj({ type = 3, x = x, y = y, ownerPawn = rival, Region = region, Inventory = {}, onFire = false, built = true, isBeingUpgraded = false,
    refuelDay = 10, refueled = false, needsRefueling = false, waterSupply = 1, marketDaysLeft = 0, mourningPeriod = 0 })
  function b:GetType() return self.type end
  function b:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
  function b:IsConstructed() return self.built end
  function b:isStorageTypeBuilding() return false end
  function b:isResidentialBuilding() return true end
  return b
end
local H, S
local function setup()
  H = house(95860, 67760)
  S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = obj({ buildingArr = { H } }) }
  Coop.patch = { goodsAvail = function() return true end }
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.stock = true; F.on.exact = true; F.on.values = true
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.dirty = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileGone = {}
  F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T }; F.jobs = {}; F.refused = {}; F.holds = {}; F.waitSaid = nil; F.last = {}; F.heldSaid = {}
  local k = "3@9586,6776"
  local e = { b = H, k = k, t = 3, x = 9586, y = 6776, dump = false, store = false, res = true, rival = true }
  F.idx = { list = { e }, map = { [k] = e }, store = {}, t = T, n = 1, dumps = {}, lords = {} }
  F.hxAt = nil; sent = {}; logs = {}
  return e
end
local function line(body) onLine(S, { "1", "0", "F", "B", body }) end
local function run(on)
  local e = setup(); F.on.upgFresh = on
  line("3@9586,6776!|rd=10,rf=0"); T = T + 0.02; friendFast(T)             -- read as finished (e.live = true)
  H.built = false; H.isBeingUpgraded = true                                 -- the extension change here
  line("3@9586,6776|rd=11,rf=1"); T = T + 0.02; friendFast(T)              -- the host's new values
  return H.refueled, H.refuelDay, e
end
local rf1, rd1 = run(true)
check(rf1 == true and rd1 == 11, "1. a building read as finished and being upgraded now: the host's new values written in the tick its line came (refueled " .. tostring(rf1) .. ", refuelDay " .. tostring(rd1) .. ")")
local rf0, rd0 = run(false)
check(rf0 == false and rd0 == 10, "1. ... on.upgFresh = false: not written in that tick, as before (" .. tostring(rf0) .. ", " .. tostring(rd0) .. ")")
-- 2. neither finished nor being upgraded here: not written, said once
F.on.upgFresh = true
setup(); line("3@9586,6776!|rd=10,rf=0"); T = T + 0.02; friendFast(T)
H.built = false; H.isBeingUpgraded = false
line("3@9586,6776|rd=12,rf=1"); T = T + 0.02; friendFast(T)
line("3@9586,6776|rd=13,rf=1"); T = T + 0.02; friendFast(T)
local said = 0; for _, l in ipairs(logs) do if l:find("wait: here neither finished nor being upgraded", 1, true) then said = said + 1 end end
check(H.refueled == false and said == 1, "2. neither finished nor being upgraded here: not written, said once (" .. said .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
