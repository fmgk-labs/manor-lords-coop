-- Lane 86 desk test (no game, 2026-11-21): the maintenance module's index walk (coop_x_maint.lua indexStep: every
-- building with a maintenance component, cfg.slice buildings a frame) when the building list moves under it.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_maint.lua
-- (an older coop_x_maint.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the index lacks a standing building (its maintenance is then not the host's on a friend
-- until the next index, cfg.indexEvery later). Oracle: the index = a clean walk's over the list at its end.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_maint.lua")
local logs, mods = {}, {}
local S = { role = "friend", eng = { alive = true }, p1 = { alive = true }, stats = {} }
S.eng.buildingArr = H.arr
local W = { bkey = function(b) return b.key end, keyframe = function() return "kf" end }
local P = { fn = true, dir = "X/", st = { items = { MAINT = { state = "available", why = "held=0" } } } }
function P.status() return P.st end
function P.send() end
function P.tick() end
local function valid(o) return o ~= nil and (type(o) ~= "table" or o.alive ~= false) end
local C = { register = function(n, m) mods[n] = m end, patch = P, world = W, men = { loadBegins = function() end }, s = S,
  api = { valid = valid, un = function(x) return x end, send = function() end, log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end } }
_G.Coop = C
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
H.check(okL and mods.maint ~= nil, "coop_x_maint.lua loads with a made-up core (" .. tostring(eL) .. ")")
local MC = C.maint
local indexStep = H.find({ mods.maint, MC }, "indexStep")
H.check(indexStep ~= nil, "its indexStep is found")
MC.cfg.slice = 4                                              -- 4 buildings a frame: a 40-building list takes 10 frames

local function building(i) return H.obj({ key = "89@" .. (1000 + i) .. "," .. (2000 + 3 * i), MaintenanceComponent = H.obj({}) }) end
local function town() H.list = {}; for i = 1, 40 do H.list[i] = building(i) end end
local function keysOfList() local t = {}; for _, b in ipairs(H.list) do t[b.key] = true end; return t end
local function run(cs, every)
  MC.ix = nil; MC.idx = nil
  local did, steps = false, 0
  local ok, e = pcall(function()
    repeat
      steps = steps + 1
      indexStep(S)
      local X = MC.ix
      if X and cs and not did and X.i >= 12 then did = true; H.apply(cs, X.i, building) end
      if X and every then every() end
    until not MC.ix or steps > 400
  end)
  return ok, e, steps
end

print("[the maintenance index: every standing building with a component is in it]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, e, steps = run(cs)
  local got = {}; if MC.idx then for k in pairs(MC.idx.byKey) do got[k] = true end end
  local missing, extra, said = H.diff(got, keysOfList())
  H.check(ok and MC.idx ~= nil and #missing == 0 and #extra == 0, cs.name .. ": index = a clean walk's: " .. said .. " (" .. (ok and ("ended after " .. steps .. " frames") or ("error: " .. tostring(e))) .. ")")
end
print("[the list moving at every frame: the walk still ends, and no part-done index is taken]")
town()
local flip = 0
local ok, e, steps = run(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = building(H.newId()) end)
H.check(ok and steps < 400, "it ends (" .. (ok and (steps .. " frames") or tostring(e)) .. ")")
if C.walk and (S.stats.w_walkDrop_maint or 0) > 0 then H.check(MC.idx == nil, "new walk: after 3 starts again the pass is dropped (no index taken)") end
H.done()
