-- Lane 86 desk test (no game, 2026-11-21): the fields module's index walk (coop_x_fields.lua indexStep: every field,
-- cfg.indexPerTick buildings a tick) when the building list moves under it.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_fields.lua
-- (an older coop_x_fields.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the index lacks a standing field for a pass, and the field falls out of P.byA ("once a
-- field"): one with no plants and not of the field type is then not taken in again. Oracle: the index = a clean walk's.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_fields.lua")
local logs, mods = {}, {}
local S = { role = "host", eng = H.obj({}), p1 = H.obj({}), stats = {} }
S.eng.buildingArr = H.arr
local function valid(o) return type(o) == "table" and o.live == true end
local C = { register = function(n, m) mods[n] = m; return m end, s = S,
  api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
_G.Coop = C
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local P = C.fields
H.check(okL and P ~= nil and mods.fields ~= nil, "coop_x_fields.lua loads with a made-up core (" .. tostring(eL) .. ")")
local indexStep = H.find({ mods.fields, P }, "indexStep")
H.check(indexStep ~= nil, "its indexStep is found")
P.cfg.indexPerTick = 12

local region = H.obj({})
-- a field: of the field type (39) with sown ground, or (plain = true) a garden of another type with no plants yet
local function field(i, plain)
  local b = H.obj({ t = plain and 3 or 39, Region = region, field_numSown = plain and 0 or 5, field_numUnplowed = 0, field_ploughingPerc = 0,
    field_numReadyToHarvest = 0, fieldWorkersNeeded = 0 })
  b.K2_GetActorLocation = function() return { X = (5000 + i) * 10, Y = (-6000 - i) * 10, Z = 0 } end
  return b
end
local function town() H.list = {}; for i = 1, 30 do H.list[i] = field(i) end end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", b.t, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function keysOfList() local t = {}; for _, b in ipairs(H.list) do t[keyOf(b)] = true end; return t end
local function pass(cs, every)
  P.scan = nil
  local did, ticks, doneP = false, 0, false
  local ok, e = pcall(function()
    repeat
      ticks = ticks + 1
      doneP = indexStep(S)
      local sc = P.scan
      if sc and cs and not did and sc.i - 1 >= 12 then did = true; H.apply(cs, sc.i - 1, function(id) return field(id) end) end
      if sc and every then every() end
    until doneP or (not P.scan and ticks > 1) or ticks > 400
  end)
  return ok, e, ticks, doneP
end

print("[the fields index: every standing field is in it]")
for _, cs in ipairs(H.CASES) do
  town(); P.idx = nil; P.byA = nil
  local ok, e, ticks = pass(cs)
  local got = {}; for k in pairs(P.idx or {}) do got[k] = true end
  local missing, extra, said = H.diff(got, keysOfList())
  H.check(ok and P.idx ~= nil and #missing == 0 and #extra == 0, cs.name .. ": index = a clean walk's: " .. said .. " (" .. (ok and (ticks .. " ticks") or ("error: " .. tostring(e))) .. ")")
end

print("[once a field: a garden with no plants yet stays a field across a pass the list moved in]")
town(); P.idx = nil; P.byA = nil
local g = field(13, true); g.field_numSown = 4; H.list[13] = g             -- sown at first: taken in, its address remembered
pass(nil)
local gk = keyOf(g)
g.field_numSown = 0                                                       -- harvested: no plants; only "once a field" keeps it
pass(H.CASES[1])                                                          -- an entry leaves behind the cursor: place 13 is the one at risk
pass(nil)                                                                 -- and a clean pass after it
H.check(P.idx and P.idx[gk] ~= nil, "the garden " .. gk .. " is still in the index after the moved pass and a clean one")

print("[the list moving at every tick: the walk still ends; a dropped pass leaves the index before]")
town(); P.idx = nil; P.byA = nil
pass(nil)
local before = P.idx
local flip = 0
local ok, e, ticks = pass(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = field(H.newId()) end)
H.check(ok and ticks < 400, "it ends (" .. (ok and (ticks .. " ticks") or tostring(e)) .. ")")
if C.walk and (S.stats.w_walkDrop_fields or 0) > 0 then H.check(P.idx == before, "new walk: after 3 starts again the pass is dropped: P.idx (and P.byA) stay the pass before's") end
H.done()
