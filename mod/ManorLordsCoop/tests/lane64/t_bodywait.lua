-- Desk test (lane 64, task 64f, item 1): A DEATH HELD UNTIL THE HOST'S UE IS A DEATH THAT STILL WAITS (coop_x_events.lua
-- friendCorpses). Run:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_bodywait.lua mod/ManorLordsCoop/Scripts
-- Between the host's UB and UE a friend holds the death lines (coop.lua C.bodyHeld); the host's body list (E PC) of that
-- tick is not held. A body the host has and this copy lacks is made here for an animal after 0.4 s (makeAnimalBody):
-- with an animal's E AD still held (a lost UE: 1.0 s), the made body would come first and the held line would then find
-- the body there and leave the animal alive. So friendCorpses waits while a death line is held, as it does for a
-- villager's death still in its queue. Cases: (1) no hold: the lacking animal body is made after 0.4 s (as before);
-- (2) a death line held: nothing is made while it is held (int34 and the first 64f: made); (3) the hold over: made.
local scripts = assert(ARG1)
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local T = 1000.0
os.clock = function() return T end
local logs, sent = {}, {}
local nextA = 0x30000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function valid(o) return type(o) == "table" and o.GetAddress ~= nil and o:IsValid() end
local M
Coop = { api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end },
  s = { role = "friend", worlds = 1 }, register = function(_, m) M = m end,
  facts = { dayRule = function(since, id, d, clock, paused)
    if d == 0 then since[id] = nil; return false end
    if paused or math.abs(d) > 1 then since[id] = nil; return true end
    local s = since[id]; if not s then since[id] = clock; return false end
    if clock - s >= 3.0 then since[id] = nil; return true end
    return false end } }
dofile(scripts .. "/coop_x_events.lua")
local E = Coop.events
E.corpseDaysReady = true
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendCorpses, hostCorpsesQuick
for _, f in pairs(M) do
  if type(f) == "function" then
    friendCorpses = friendCorpses or upvalue(f, "friendCorpses")
    hostCorpsesQuick = hostCorpsesQuick or upvalue(f, "hostCorpsesQuick")
  end
end
check(type(friendCorpses) == "function", "friendCorpses found")
local made = {}
local f, i = nil, nil
for k = 1, 250 do local n = debug.getupvalue(friendCorpses, k); if not n then break end; if n == "makeAnimalBody" then f, i = friendCorpses, k end end
check(f ~= nil, "makeAnimalBody is a step of friendCorpses")
if f then debug.setupvalue(f, i, function(S2, reg, role, h)       -- the body made: it is here from now on
  made[#made + 1] = { role = role, t = T }
  local u = obj({ dead = true, assignedUnitRole = role, currentUnitRole = role, DisplayName = { ToString = function() return h.n or "" end },
    realPos = { X = h.x, Y = h.y, Z = 0 }, MLCoopCorpseDays = 2, UniqueID = 900 + #made })
  reg.corpses[#reg.corpses + 1] = u; S2.eng.unitArr[#S2.eng.unitArr + 1] = u
  return true end) end
local function region(tag) local r = obj({ corpses = {}, residents = {} }); r.regionUniqueTag = { ToString = function() return tag end }; return r end
local hof = region("hof")
local S = { role = "friend", worlds = 1, worldT = 0, stats = {}, eng = obj({ regions = { hof }, unitArr = {} }) }
function S.eng:getDaysTotal() return 400 end
function S.eng:destroyUnit(u) u.gone = true end
local function hostList(list)
  local l = {}
  for _, b in ipairs(list) do l[#l + 1] = { role = b[1], x = b[2] * 100, y = b[3] * 100, n = b[4] or "", id = b[5], days = 2 } end
  E.hostC.hof = { t = T, n = #l, whole = true, list = l, day = 400 }
end
E.on.vdeaths = true
local function run(held)
  made = {}; E.cState = {}; E.stats = {}; E.hostC = {}; E.pdQ = {}; S.worlds = S.worlds + 1; S.worldT = T - 10; hof.corpses = {}; S.eng.unitArr = {}
  Coop.bodyHold = held and { open = true, t = T, q = { { fn = function() end, what = "E AD" } } } or nil
  hostList({ { 9, 920, -808, "Sibilla", 407 } })                       -- the host has a hen's body; this copy none
  for _ = 1, 8 do T = T + 0.2; friendCorpses(S, T) end
  return #made
end
local n1 = run(false)
check(n1 == 1, "1  no hold: the animal body the host has and this copy lacks is made (" .. n1 .. ")")
local n2 = run(true)
check(n2 == 0, "2  an animal's death line held until the host's UE: nothing made meanwhile (" .. n2 .. ")")
Coop.bodyHold.q = {}; Coop.bodyHold.open = false
local n3 = 0; for _ = 1, 8 do T = T + 0.2; friendCorpses(S, T) end; n3 = #made
check(n3 == 1, "3  the hold over (the list carried out or dropped): made as before (" .. n3 .. ")")
print(string.format("t_bodywait: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_bodywait: " .. fail .. " failed") end
