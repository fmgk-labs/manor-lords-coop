-- Lane 86 desk test (no game, 2026-11-21): the town module's index walks (coop_town.lua scanStep: the buildings at 150
-- and the roads at 60 a second, each pass ending with a sweep of the entries not met) when the list moves under them.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_town.lua
-- (an older coop_town.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the sweep takes a STANDING building (or road) out of the town index until the next pass.
-- Oracle: after the moved pass's sweep every standing building (road) is still in the index. Used while the native
-- building table does not answer (the roads always).
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_town.lua")
table.pack = table.pack or function(...) return { n = select("#", ...), ... } end
table.unpack = table.unpack or unpack
local NOW = 1000.0
os.clock = function() return NOW end
_G.RegisterHook = function() return 1, 2 end
_G.FName = function(s) return { ToString = function() return s end } end
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
local C = {}; _G.Coop = C
local mod
C.register = function(n, m) if n == "town" then mod = m end; return m end
C.api = { un = function(x) return x end, valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
  far = function() return false end, log = function() end, now = function() return NOW end, send = function() end,
  isPaused = function() return false end, helper = function() return nil end, btype = function(b) return b.type or 0 end }
-- the roads: a second made-up game list
local roads = {}
local roadArr = newproxy(true); local rm = getmetatable(roadArr)
rm.__len = function() return #roads end
rm.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #roads then error("READ PAST THE END of the roads: " .. tostring(i)) end; return roads[i] end
local lord = H.obj({})
C.s = { role = "host", name = "host", on = true, p1 = lord, stats = {}, eng = { buildingArr = H.arr, roads = roadArr, regions = {} } }
local S = C.s
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local T = C.town
H.check(okL and T ~= nil and mod ~= nil, "coop_town.lua loads with a made-up core (" .. tostring(eL) .. ")")
local scanStep = H.find({ mod, T }, "scanStep")
H.check(scanStep ~= nil, "its scanStep is found")

local function building(i)
  local b = H.obj({ type = 3 })
  b.GetFName = function() return { ToString = function() return "Building_" .. i end } end
  b.K2_GetActorLocation = function() return { X = 1000 + i * 100, Y = 2000 + i * 50, Z = 10 } end
  b.K2_GetActorRotation = function() return { Yaw = 0 } end
  return b
end
local function road(i)
  local r = H.obj({})
  r.GetFName = function() return { ToString = function() return "Road_" .. i end } end
  r.Spline = { GetNumberOfSplinePoints = function() return 2 end,
    GetLocationAtSplinePoint = function(_, k) return { X = 500 + i * 10 + k, Y = 700 + i * 10, Z = 0 } end }
  return r
end
local function frame() NOW = NOW + 0.05; scanStep(S) end
-- one whole pass of the buildings (bgen moves on at a pass's end)
local function passB(cs, every)
  local g0 = T.bgen; local did, frames = false, 0
  local ok, e = pcall(function()
    repeat
      frames = frames + 1; frame()
      if cs and not did and T.bgen == g0 and T.bpos - 1 >= 12 then did = true; H.apply(cs, T.bpos - 1, building) end
      if every and T.bgen == g0 then every() end
    until T.bgen > g0 or frames > 2000
  end)
  return ok, e, frames
end
local function passR(cs)
  local g0 = T.rgen; local did, frames = false, 0
  local saved = H.list; H.list = roads                                  -- the cases act on the roads' list here
  local ok, e = pcall(function()
    repeat
      frames = frames + 1; frame()
      if cs and not did and T.rgen == g0 and T.rpos - 1 >= 12 then did = true; H.apply(cs, T.rpos - 1, road) end
    until T.rgen > g0 or frames > 2000
  end)
  roads = H.list; H.list = saved
  return ok, e, frames
end
local function missingIn(idx, list) local m = 0; for _, o in ipairs(list) do if not idx[o.GetAddress()] then m = m + 1 end end; return m end

print("[the buildings' pass: after its sweep every standing building is still in the town index]")
for _, cs in ipairs(H.CASES) do
  H.list = {}; for i = 1, 40 do H.list[i] = building(i) end
  roads = {}; for i = 1, 30 do roads[i] = road(i) end
  T.reset()
  passB(nil)                                                            -- a clean pass: every building indexed
  local ok, e, frames = passB(cs)
  local m = missingIn(T.bidx, H.list)
  H.check(ok and m == 0, cs.name .. ": standing buildings swept out " .. m .. " (" .. (ok and (frames .. " frames") or ("error: " .. tostring(e))) .. ")")
end
print("[the roads' pass: after its sweep every standing road is still in the index]")
for _, cs in ipairs(H.CASES) do
  H.list = {}; for i = 1, 40 do H.list[i] = building(i) end
  roads = {}; for i = 1, 30 do roads[i] = road(i) end
  T.reset()
  passR(nil)
  local ok, e, frames = passR(cs)
  local m = missingIn(T.ridx, roads)
  H.check(ok and m == 0, cs.name .. ": standing roads swept out " .. m .. " (" .. (ok and (frames .. " frames") or ("error: " .. tostring(e))) .. ")")
end
print("[the list moving at every frame: the pass still ends, and its sweep takes no standing building]")
H.list = {}; for i = 1, 40 do H.list[i] = building(i) end
T.reset(); passB(nil)
local flip = 0
local before = {}; for _, b in ipairs(H.list) do before[b] = true end    -- (a building added during the pass may not be read yet)
local ok, e, frames = passB(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = building(H.newId()) end)
H.check(ok and frames < 2000, "it ends (" .. (ok and (frames .. " frames") or tostring(e)) .. ")")
local lost = 0; for _, b in ipairs(H.list) do if before[b] and not T.bidx[b.GetAddress()] then lost = lost + 1 end end
H.check(lost == 0, "no building standing all through the pass swept out (" .. lost .. ")")
H.done()
