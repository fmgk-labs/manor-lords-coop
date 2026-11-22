-- Lane 86 desk test (no game, 2026-11-21): the facts module's index walk (coop_facts.lua indexJob: the lord's
-- buildings, one a step, the list exact mode writes stock by) when the building list moves under it.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_facts.lua
-- (an older coop_facts.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the index lacks a standing building (exact mode writes no stock for it until a host line
-- names it or the next build). Oracle: the index's names = a clean walk's over the list at its end.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_facts.lua")
local T = 500.0
os.clock = function() return T end
local logs, mods = {}, {}
local function live(o) return type(o) == "table" and o.live == true end
local S = { role = "friend", stats = {}, worlds = 1 }
local C = { register = function(name, m) mods[name] = m; return m end, stale = function() return false end, s = S,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end, btype = function(b) return b.type end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end, pawns = function() return {} end } }
_G.Coop = C
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local F = C.facts
H.check(okL and F ~= nil and mods.facts ~= nil, "coop_facts.lua loads with a made-up core (" .. tostring(eL) .. ")")
local indexJob = H.find({ mods.facts, F }, "indexJob")
H.check(indexJob ~= nil, "its indexJob is found")

local lord = H.obj({})
local region = H.obj({})
S.p1 = lord; S.eng = H.obj({ buildingArr = H.arr })
F.S = S; F.world = 1; F.me = lord.GetAddress(); F.on.rivals = false; F.on.camps = false
local function building(i)
  local b = H.obj({ type = 72, ownerPawn = lord, Region = region, buildingFunction = 0, needsRefueling = false })
  b.K2_GetActorLocation = function() return { X = (8000 + i) * 10, Y = (7000 + 2 * i) * 10, Z = 0 } end
  b.GetType = function() return b.type end
  b.isStorageTypeBuilding = function() return true end
  b.isResidentialBuilding = function() return false end
  return b
end
local function town() H.list = {}; for i = 1, 30 do H.list[i] = building(i) end end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", b.type, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function keysOfList() local t = {}; for _, b in ipairs(H.list) do t[keyOf(b)] = true end; return t end
local function build(cs, every)
  F.idx = nil
  local st, done, steps, did = {}, false, 0, false
  local ok, e = pcall(function()
    while not done and steps < 600 do
      steps = steps + 1
      done = indexJob(st)
      if not done and cs and not did and (st.i or 0) >= 12 then did = true; H.apply(cs, st.i, building) end
      if not done and every and (st.i or 0) >= 3 then every() end
    end
  end)
  return ok and done, ok and (steps .. " steps") or ("error: " .. tostring(e))
end

print("[the facts index: every standing building of the lord is in it]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, how = build(cs)
  local got = {}; if F.idx then for k in pairs(F.idx.map) do got[k] = true end end
  local missing, extra, said = H.diff(got, keysOfList())
  local dup = 0; if F.idx then for _, e in ipairs(F.idx.list) do if e.dup then dup = dup + 1 end end end
  H.check(ok and F.idx ~= nil and #missing == 0 and #extra == 0 and dup == 0, cs.name .. ": index = a clean walk's: " .. said .. ", names doubled " .. dup .. " (" .. how .. ")")
end
print("[the list moving at every step: the build still ends; a dropped build leaves the index before]")
town(); build(nil); local before = F.idx
local flip = 0
local ok, how = build(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = building(H.newId()) end)
H.check(ok, "it ends (" .. how .. ")")
if C.walk and (S.stats.w_walkDrop_facts or 0) > 0 then H.check(F.idx == nil, "new walk: after 3 starts again the build is dropped (F.idx not replaced: here none was there)") end
H.done()
