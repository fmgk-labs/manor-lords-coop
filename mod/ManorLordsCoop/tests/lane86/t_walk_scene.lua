-- Lane 86 desk test (no game, 2026-11-21): the scene module's look-up pass (coop_x_scene.lua work, part 1: every
-- building's look-up number, N buildings in cfg.lenEvery seconds; the pass ends with a sweep of the buildings not met,
-- "Q G" to a friend on the host) when the building list moves under it.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_scene.lua
-- (an older coop_x_scene.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- The harm on the old walk: the host tells a friend a STANDING building is gone (Q G; the friend drops what it drew of
-- it) and forgets it. Oracle: after the moved pass's sweep every standing building is still met, and no Q G names one.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_scene.lua")
local TT = 100.0
os.clock = function() return TT end
local function valid(o) return type(o) == "table" and o.live == true and not o.dead end
local sent, logs = {}, {}
local S = { role = "host", worlds = 1, loads = 1, stats = {} }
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
H.check(work ~= nil, "its work is found")
pcall(MOD.onWorld, S)

local function building(i)
  local b = H.obj({ t = 3, buildings = {}, Resources = {} })
  b.K2_GetActorLocation = function() return { X = (4000 + i) * 10, Y = (3000 + i) * 10, Z = 0 } end
  return b
end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", b.t, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function frame() TT = TT + 0.25; work(S, TT) end                 -- 60 buildings in 3 s: 5 a frame
local function onePass(cs, every, before)
  local p0 = Q.pass; local did, frames = false, 0
  local ok, e = pcall(function()
    repeat
      frames = frames + 1; frame()
      if cs and not did and Q.pass == p0 and Q.lenI - 1 >= 12 then did = true; H.apply(cs, Q.lenI - 1, building) end
      if every and Q.pass == p0 then every() end
    until Q.pass > p0 or frames > 2000
  end)
  return ok, e, frames
end
local function setup()
  H.list = {}; for i = 1, 60 do H.list[i] = building(i) end
  pcall(MOD.onWorld, S); Q.firstDone = true
  onePass(nil)                                                          -- a clean pass: every building met
  for k in pairs(Q.seen) do Q.B[k] = Q.B[k] or { slots = {}, n = 0 }; Q.B[k].sent = true end   -- (as if sent to a friend)
  sent = {}
end
local function harm(before)
  local lost, told = 0, 0
  local standing = {}; for _, b in ipairs(H.list) do if not before or before[b] then standing[keyOf(b)] = true end end
  for k in pairs(standing) do if not Q.seen[k] then lost = lost + 1 end end
  for _, l in ipairs(sent) do local k = l:match("^Q G (%S+)"); if k and standing[k] then told = told + 1 end end
  return lost, told
end

print("[the look-up pass: after its sweep every standing building is still met, and no Q G names one]")
for _, cs in ipairs(H.CASES) do
  setup()
  local ok, e, frames = onePass(cs)
  local lost, told = harm()
  H.check(ok and lost == 0 and told == 0, cs.name .. ": standing buildings forgotten " .. lost .. ", told gone (Q G) " .. told .. " (" .. (ok and (frames .. " frames") or ("error: " .. tostring(e))) .. ")")
end
print("[the list moving at every frame: the pass still ends, and its sweep names no building standing all through it]")
setup()
local before = {}; for _, b in ipairs(H.list) do before[b] = true end
local flip = 0
local ok, e, frames = onePass(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = building(H.newId()) end)
H.check(ok and frames < 2000, "it ends (" .. (ok and (frames .. " frames") or tostring(e)) .. ")")
local lost, told = harm(before)
H.check(lost == 0 and told == 0, "standing all through: forgotten " .. lost .. ", told gone " .. told)
H.done()
