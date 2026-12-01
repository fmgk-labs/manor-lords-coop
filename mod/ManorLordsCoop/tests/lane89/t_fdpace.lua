-- Desk test (lane 89, round 10, item 3: fd, l89s day 406): A NEW FIELD IS IN THE HOST'S FIELD INDEX WITHIN ABOUT 2 S
-- (coop_x_fields.lua P.cfg.indexEvery 1.0, indexPerTick 40, adoptEvery 0.5; were 5.0, 12, 2.0). l89s: a rival's new
-- field 36@8120,4220 named on the friend 2.06 to 7.09 s after the host's game made it. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_fdpace.lua [coop_x_fields.lua]
-- 470 buildings, 15 frames a second (as the test copies), the host's own index pass (indexDue + indexStep) each tick.
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_fields.lua")
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local T = 1000.0
os.clock = function() return T end
local nextA = 0x5000
local function obj(o) nextA = nextA + 16; local a = nextA; o.live = true; o.GetAddress = function() return a end; o.IsValid = function() return true end
  o.GetFName = function() return { ToString = function() return "B" .. a end } end; return o end
local function valid(o) return type(o) == "table" and o.live == true end
local arr = {}
local REG = obj({})
local function bld(i, t, sown)
  local b = obj({ t = t, Region = REG, field_numSown = sown, field_numUnplowed = 0, field_ploughingPerc = 0, field_numReadyToHarvest = 0, fieldWorkersNeeded = 0 })
  b.K2_GetActorLocation = function() return { X = (5000 + i) * 10, Y = (6000 + i) * 10, Z = 0 } end
  return b
end
for i = 1, 470 do arr[i] = bld(i, (i % 10 == 0) and 39 or 3, (i % 10 == 0) and 5 or 0) end
local mods = {}
local S = { role = "host", eng = obj({ buildingArr = arr }), p1 = obj({}), stats = {} }
_G.Coop = { register = function(n, m) mods[n] = m; return m end, s = S,
  api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return T end, log = function() end, send = function() end } }
assert(loadfile(FILE))()
local P = Coop.fields
local function find(fn, name, seen)
  seen = seen or {}; if type(fn) ~= "function" or seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name then return v end; if type(v) == "function" then local r = find(v, name, seen); if r then return r end end end
end
local indexStep, indexDue = find(mods.fields.tick, "indexStep"), find(mods.fields.tick, "indexDue")
check(indexStep ~= nil and indexDue ~= nil, "the index pass is found")
-- the town runs; at T0 the host's game makes a new field at the list's end; how long until it is in the host's index
local function lag(t0off)
  P.idx = nil; P.scan = nil; P.t = {}; P.byA = nil; P.byN = nil; P.adopted = nil; arr[471] = nil
  T = 1000.0
  local t0, seen = 1000.0 + t0off, nil
  local key = "39@5471,6471"
  for _ = 1, 15 * 20 do
    T = T + 1 / 15
    if not arr[471] and T >= t0 then arr[471] = bld(471, 39, 5) end
    if indexDue(T) then indexStep(S) end
    if arr[471] and P.idx and P.idx[key] and not seen then seen = T - t0 end
  end
  return seen
end
local worst = 0
for _, off in ipairs({ 3.0, 3.3, 3.7, 4.1, 4.6, 5.2, 5.9 }) do local l = lag(off); if not l then worst = 99 elseif l > worst then worst = l end end
check(worst <= 2.2, string.format("a new field in the host's index within 2.2 s whatever its moment (the worst of 7: %.2f s)", worst))
check(P.cfg.adoptEvery <= 0.5, "a friend looks a named key up again within 0.5 s (adoptEvery " .. tostring(P.cfg.adoptEvery) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
