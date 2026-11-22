-- Lane 86 desk test (no game, round 3, 2026-11-21): the scene module's key of a building whose TYPE changes in place
-- (the same object: a house's level upgrade 3 -> 8, a site 72 -> 99). The scene names a building by its key
-- (type@x,y); the look-up pass keeps the key by the object's address and worked it out again only every 5th pass, and
-- lane 87's hot step kept the cached key while the building's state did not flip (a site that changes its type while it
-- stays unfinished). The host then named the building by its old key for up to 5 passes, which a friend whose own
-- building had the new type could not find (l86mx: 17 of the scene's 20 "missed" lines were such renames).
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_scene_rename.lua
-- (an older coop_x_scene.lua can be given as the first argument after the test: int4's, to see it fail)
-- Oracle: after the next look-up pass (without the native table) or the next hot step (with it) the building is named
-- by its new key, and the old key is no longer used for it.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_scene.lua")
local TT = 100.0
os.clock = function() return TT end
local function valid(o) return type(o) == "table" and o.live == true and not o.dead end
local sent, logs = {}, {}
local S = { role = "host", worlds = 1, loads = 1, stats = {}, ticks = 1 }
S.p1 = H.obj({}); S.eng = H.obj({ buildingArr = H.arr })
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local Q, MOD = C.scene, C.modules.scene
H.check(okL and Q ~= nil and MOD ~= nil, "coop_x_scene.lua loads with a made-up core (" .. tostring(eL) .. ")")
local work = H.find({ MOD, Q }, "work")
local hotStep = H.find({ MOD, Q }, "hotStep")
H.check(work ~= nil and hotStep ~= nil, "its work and hotStep are found")
pcall(MOD.onWorld, S)

local function building(i, t)
  local b = H.obj({ t = t or 3, buildings = {}, Resources = {}, isBeingUpgraded = false, Data = { constructed = true } })
  b.K2_GetActorLocation = function() return { X = (4000 + i) * 10, Y = (3000 + i) * 10, Z = 0 } end
  return b
end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", b.t, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function frame() TT = TT + 0.25; S.ticks = S.ticks + 1; work(S, TT) end
local function onePass()
  local p0 = Q.pass; local frames = 0
  repeat frames = frames + 1; frame() until Q.pass > p0 or frames > 2000
  return frames
end
local function setup()
  C.snap = nil
  H.list = {}; for i = 1, 40 do H.list[i] = building(i) end
  pcall(MOD.onWorld, S); Q.firstDone = true
  onePass(); onePass()
  sent = {}
end

print("[without the native table: the look-up pass names a building by its new type at its next pass]")
for _, at in ipairs({ 7, 8, 9, 10, 11 }) do                            -- five places: one of them is the 5th-pass one
  setup()
  local b = H.list[at]; local old = keyOf(b)
  b.t = 8                                                              -- the level upgrade's rename, on the same object
  local new = keyOf(b)
  onePass()
  local named = Q.keyAt[at] and Q.keyAt[at][2]
  H.check(named == new and Q.hint[new] == at, string.format("place %d, %s -> %s: named %s after one pass", at, old, new, tostring(named)))
end

print("[with the native table: lane 87's hot step names a site by its new type in that frame]")
-- a made-up native table: one record per building (address, list place from 0, type, upgrade, construction)
local function nativeOn()
  local N = { test = {} }
  function N.buildings() local t = {}; for i, x in ipairs(H.list) do t[i] = { a = x.GetAddress(), pos = i - 1, t = x.t, upg = x.isBeingUpgraded, cons = x.Data.constructed } end; return t end
  function N.building(a) for i, x in ipairs(H.list) do if x.GetAddress() == a then return { a = a, pos = i - 1, t = x.t, upg = x.isBeingUpgraded, cons = x.Data.constructed } end end end
  function N.obj(r) local x = H.list[r.pos + 1]; if x and x.GetAddress() == r.a then return x end end
  C.snap = N
end
for _, at in ipairs({ 7, 8, 9, 10, 11 }) do
  setup(); nativeOn()
  local b = H.list[at]; b.t = 72; b.Data.constructed = false               -- a site, unfinished
  TT = TT + 0.25; hotStep(S, TT); onePass()                               -- known as 72@ while it stays unfinished
  local old = keyOf(b)
  b.t = 99                                                                -- its type changes; it stays unfinished (no flip)
  local new = keyOf(b)
  TT = TT + 0.25; hotStep(S, TT)
  local named = Q.keyAt[at] and Q.keyAt[at][2]
  H.check(named == new and Q.hot[new] ~= nil, string.format("place %d, %s -> %s: the hot step names %s in that frame%s", at, old, new, tostring(named), Q.hot[new] and ", hot" or ""))
end
setup(); nativeOn()
local b0 = H.list[5]; local k0 = keyOf(b0)
for _ = 1, 3 do onePass() end
H.check(Q.keyAt[5] and Q.keyAt[5][2] == k0, "no type change: the key stays (" .. tostring(Q.keyAt[5] and Q.keyAt[5][2]) .. ")")
H.done()
