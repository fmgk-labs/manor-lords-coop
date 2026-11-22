-- Lane 86 desk test (no game, 2026-11-21): the people module's scan of the rival lords' buildings (coop_x_people.lua
-- scan, 40 buildings a tick; used while the native building table does not answer) when the building list moves.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_people.lua
-- (an older coop_x_people.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the pass lacks a standing rival building; the host's list then calls it gone and a friend
-- takes it down. Oracle: the pass's buildings = a clean pass's over the list at its end.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_people.lua")
local module
local S = { role = "host", stats = {}, worlds = 1 }
_G.Coop = {
  people = { on = { grow = false, families = false, members = false } }, s = S,
  register = function(_, m) module = m end,
  api = { valid = function(o) return o ~= nil and o.alive == true end, un = function(o) return o end, log = function() end, send = function() end,
          btype = function(b) return b.type end },
  events = { hostO = {} },
}
local C = _G.Coop
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local P = C.people
H.check(okL and module ~= nil, "coop_x_people.lua loads with a made-up core (" .. tostring(eL) .. ")")
local scan = H.find({ module, P }, "scan")
H.check(scan ~= nil, "its scan is found")

local lord = H.obj({})
local rival = H.obj({}); rival.getPawnSetupIndex = function() return 2 end
S.p1 = lord; S.eng = H.obj({ buildingArr = H.arr })
local function building(i)
  local b = H.obj({ type = 3, ownerPawn = rival, buildingFunction = 1, Data = { constructed = true }, upgradesDone = {} })
  b.K2_GetActorLocation = function() return { X = (9000 + i) * 10, Y = (7000 + i) * 10, Z = 0 } end
  b.K2_GetActorRotation = function() return { Yaw = 0 } end
  return b
end
local function town() H.list = {}; for i = 1, 100 do H.list[i] = building(i) end end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", b.type, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function keysOfList() local t = {}; for _, b in ipairs(H.list) do t[keyOf(b)] = true end; return t end
local function pass(cs, every)
  P.scan = nil
  local got, ticks, did = nil, 0, false
  local ok, e = pcall(function()
    scan(S, function(per) got = per end)
    repeat
      ticks = ticks + 1
      local st = P.scan
      if st and cs and not did and st.i >= 40 then did = true; H.apply(cs, st.i, building) end
      if st and every then every() end
      if P.scan then scan(S) end
    until not P.scan or ticks > 400
  end)
  return ok, e, got, ticks
end

print("[the rival buildings' pass: every standing one is in it]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, e, got, ticks = pass(cs)
  local keys = {}; for _, L in pairs(got or {}) do for _, x in ipairs(L) do keys[x.key] = true end end
  local missing, extra, said = H.diff(keys, keysOfList())
  H.check(ok and got ~= nil and #missing == 0 and #extra == 0, cs.name .. ": the pass = a clean one's: " .. said .. " (" .. (ok and (ticks .. " ticks") or ("error: " .. tostring(e))) .. ")")
end
print("[the list moving at every tick: the pass still ends; a dropped pass is not used]")
town()
local flip = 0
local ok, e, got, ticks = pass(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = building(H.newId()) end)
H.check(ok and ticks < 400, "it ends (" .. (ok and (ticks .. " ticks") or tostring(e)) .. ")")
if C.walk and (S.stats.w_walkDrop_people or 0) > 0 then H.check(got == nil, "new walk: after 3 starts again the pass is dropped (done never called with a part)") end
H.done()
