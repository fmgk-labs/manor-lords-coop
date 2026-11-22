-- Lane 86 desk test (no game, round 3, 2026-11-21): the world module's daily wide sample, its family part (part 3:
-- a region's families, four a step, taken over when the region is done) and its unit part (part 5: how many units of
-- each kind; 25 a step until round 4, now in one step), when the list moves under them. A family is a struct (no address): the walk tells it by
-- Coop.walk's K.familyId; a unit by its address.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_wide.lua
-- (an older coop_world.lua can be given as the first argument after the test: int4's, to see it fail)
-- int4 read a part again once when the list's COUNT changed while it was read; it missed the demolish shape (one
-- leaves at a place already read, another comes at the end: the same count): the family part then held the family that
-- left and lacked the one that moved up; the unit count missed a unit (and counted the new one). The daily comparison
-- then shows a difference no player made. Oracle: the sample's families (place -> home and members) and unit counts =
-- a clean read of the list at its end, or (the list moving at every step) the sample marked as read on.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_world.lua")
local T = 100.0; os.clock = function() return T end
math.type = math.type or function(x) if type(x) ~= "number" then return nil end; return x == math.floor(x) and "integer" or "float" end
local logs = {}
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and o.live == true end
local S = { role = "host", stats = {}, worlds = 1 }
C.s = S
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.type or 0 end, now = function() return T end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
_G.FName = function(s) return s end
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, errL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local W = C.world
H.check(okL and W ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(errL) .. ")")
local wideStep = H.find({ W, C.modules.world or {} }, "wideStep")
H.check(wideStep ~= nil, "its wideStep is found")
W.cfg.wideUnits = true

local region = H.obj({})
region.regionUniqueTag = { ToString = function() return "R1" end }
region.workerFamilies = H.arr
local units = {}
local up = newproxy(true); local um = getmetatable(up)
um.__len = function() return #units end
um.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #units then error("READ PAST THE END of the unit list: " .. tostring(i)) end; return units[i] end
S.eng = H.obj({ unitArr = up }); W.S = S
local function glist(t) local p = newproxy(true); local m = getmetatable(p); m.__len = function() return #t end
  m.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #t then error("READ PAST THE END of a member list: " .. tostring(i)) end; return t[i] end; return p end
local keyOf = {}
-- family n: its own home (named in the sample by its key), n % 3 + 1 members
local function family(n)
  local home = H.obj({ type = 3 }); keyOf[home.GetAddress()] = "3@" .. n
  local ms = {}; for j = 1, n % 3 + 1 do ms[j] = H.obj({}) end
  return { familyHome = home, familyMembers = glist(ms), ConsumptionStatus = { hunger = 0, cold = 0, ale = 0, garments = 0, footwear = 0, sickness = 0, injured = false } }
end
local function famWant() local t = {}; for i, f in ipairs(H.list) do t[i] = keyOf[f.familyHome.GetAddress()] .. "/" .. #f.familyMembers end; return t end
local function famGot(P) local t = {}; for key, v in pairs(P.fa) do local i = tonumber(key:match(":F(%d+)$")); local home, n = v:match("^([^|]*)|[^|]*|[^|]*|(.*)$"); t[i] = tostring(home) .. "/" .. tostring(n) end; return t end
local function same(got, want)
  local bad = {}
  for i, w in pairs(want) do if got[i] ~= w then bad[#bad + 1] = string.format("place %d: %s, the list %s", i, tostring(got[i]), w) end end
  for i, g in pairs(got) do if not want[i] then bad[#bad + 1] = string.format("place %d past the end: %s", i, g) end end
  table.sort(bad)
  return #bad == 0, (#bad == 0) and "the sample = the list" or (#bad .. " places wrong (" .. bad[1] .. ")")
end
local function newP() return { fa = {}, fc = {}, keyOf = keyOf, times = {}, unc = {}, un = {} } end

-- part 3: steps until the region is done (the part moves on to the units)
local function famRun(cs, c, every)
  local P = newP()
  local st = { P = P, phase = 3, regs = { region }, ri = 1, fi = 0, i = 0 }
  local steps, did = 0, false
  local ok, e = pcall(function()
    while st.phase == 3 and steps < 400 do
      steps = steps + 1
      wideStep(S, st)
      if st.phase == 3 and cs and not did and st.fi >= c then did = true; H.apply(cs, st.fi, family) end
      if st.phase == 3 and every and st.fi >= 1 then every() end
    end
  end)
  return ok, e, P, st, steps
end
print("[the wide sample's families: every place as the list holds it]")
for _, cs in ipairs(H.CASES) do
  H.list = {}; for i = 1, 14 do H.list[i] = family(i) end
  local ok, e, P, st, steps = famRun(cs, 6)
  local okS, said = same(famGot(P), famWant())
  H.check(ok and okS, cs.name .. ": " .. said .. " (" .. (ok and (steps .. " steps") or ("error: " .. tostring(e))) .. ")")
end
H.list = {}; for i = 1, 14 do H.list[i] = family(i) end
local okN, eN, PN = famRun(nil, 6)
H.check(okN and select(1, same(famGot(PN), famWant())), "families, no change: the sample = the list (" .. tostring(eN) .. ")")
H.list = {}; for i = 1, 14 do H.list[i] = family(i) end
local ev = 0
local okM, eM, PM, stM = famRun(nil, 99, function() ev = ev + 1; table.remove(H.list, 1); H.list[#H.list + 1] = family(100 + ev) end)
H.check(okM and (stM.fmoved == true or select(1, same(famGot(PM), famWant()))), "families, the list moving at every step: the part ends, marked as read on (" .. tostring(stM and stM.fmoved) .. ", " .. tostring(eM) .. ")")

-- part 5: steps until the units are counted
local function unit(i) return H.obj({ currentUnitRole = i % 5 }) end
local function unitRun(cs, c, every)
  local P = newP()
  local st = { P = P, phase = 5, i = 0, regs = {}, ri = 1, fi = 0 }
  local steps, did = 0, false
  local ok, e = pcall(function()
    while st.phase == 5 and steps < 400 do
      steps = steps + 1
      wideStep(S, st)
      if st.phase == 5 and cs and not did and st.i >= c then
        did = true
        -- the cases on the unit list (H.apply works on H.list)
        local saved = H.list; H.list = units; H.apply(cs, st.i, function(id) return unit(id) end); units = H.list; H.list = saved
      end
      if st.phase == 5 and every and st.i >= 1 then every() end
    end
  end)
  return ok, e, P, st, steps
end
local function unitWant() local t = {}; for _, u in ipairs(units) do local k = tostring(u.currentUnitRole); t[k] = (t[k] or 0) + 1 end; return t end
local function sameCount(got0, want)
  local got = {}; for k, v in pairs(got0) do got[tostring(k)] = v end   -- (the module counts by the role's value: a number)
  for k, v in pairs(want) do if got[k] ~= v then return false, string.format("role %s: %s, the list %d", k, tostring(got[k]), v) end end
  for k, v in pairs(got) do if not want[k] then return false, string.format("role %s counted %d, none in the list", k, v) end end
  return true, "the counts = the list"
end
-- (round 4) the units are counted in ONE step (no walk: the unit list fills a hole from its end, l86w3): part 5 ends in
-- one call and its counts are the list's. On an older file (a count over steps) this check names the steps it took.
print("[the wide sample's units: counted in one step, each kind as the list holds it]")
units = {}; for i = 1, 103 do units[i] = unit(i) end
local okU, eU, PU, stU, stepsU = unitRun(nil, 999)
local okC, saidC = sameCount(PU.unc, unitWant())
H.check(okU and stepsU == 1 and okC, string.format("units: part 5 ends in one step (%s) and %s (%s)", tostring(stepsU), saidC, tostring(eU)))
units = {}
local okZ, eZ, PZ, stZ, stepsZ = unitRun(nil, 999)
H.check(okZ and stepsZ == 1 and next(PZ.unc) == nil, "units: an empty list, one step, nothing counted (" .. tostring(eZ) .. ")")

-- (round 4) THE GAME'S UNIT LIST FILLS A HOLE FROM ITS END (l86w3, measured). Both orders of one unit out behind the
-- count's place and one in, between two steps of the count: (a) out, then in (the last fills the hole, the new one at
-- the end); (b) in, then out (the new one is the last and fills the hole itself: the length, the last unit and the unit
-- counted last all as before). Round 4's last-entry check (de20fa11) sees (a) only; the count in one step has no
-- "between". Oracle: the counts = the list at the end.
local function swapRun(order)
  units = {}; for i = 1, 103 do units[i] = unit(i) end
  local P = newP(); local st = { P = P, phase = 5, i = 0, regs = {}, ri = 1, fi = 0 }
  local steps, did = 0, false
  local ok, e = pcall(function()
    while st.phase == 5 and steps < 400 do
      steps = steps + 1; wideStep(S, st)
      if st.phase == 5 and not did and st.i >= 50 then
        did = true
        local new = unit(5000 + steps)
        if order == "out-in" then local n = #units; units[10] = units[n]; units[n] = nil; units[#units + 1] = new
        else units[#units + 1] = new; local n = #units; units[10] = units[n]; units[n] = nil end
      end
    end
  end)
  return ok, e, P, steps
end
for _, order in ipairs({ "out-in", "in-out" }) do
  local ok, e, P, steps = swapRun(order)
  local okS, said = sameCount(P.unc, unitWant())
  H.check(ok and okS, string.format("units, the hole filled from the end (%s: %s): %s (%s steps)", order,
    order == "out-in" and "the last fills the hole, the new one at the end" or "the new one is the last and fills the hole", said, ok and steps or ("error " .. tostring(e))))
end
H.done()
