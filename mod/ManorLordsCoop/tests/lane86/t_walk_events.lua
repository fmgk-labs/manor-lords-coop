-- Lane 86 desk test (no game, 2026-11-21): the events module's camp scan (coop_x_events.lua campScan: the bandit
-- camps, 30 buildings a tick) when the building list moves under it.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_events.lua
-- (an older coop_x_events.lua can be given as the first argument after the test: 0.2.7's, to see it fail)
-- 0.2.7's scan already read again when the list's LENGTH changed during a reading; it missed the demolish shape (a
-- building leaves at a place already read and a pile is added at the end: the same length). The harm: the reading lacks
-- a standing camp, and a friend takes the host's word for it. Oracle: the camps found = a clean reading's.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_events.lua")
local NOW = 1000.0
os.clock = function() return NOW end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
local LOG, mods = {}, {}
local S = { role = "host", stats = {}, worlds = 1 }
_G.Coop = { register = function(n, m) mods[n] = m; return m end, s = S,
  api = { un = function(x) return x end, valid = function(o) return type(o) == "table" and o.live == true end,
          log = function(fmt, ...) LOG[#LOG + 1] = string.format(fmt, ...) end, send = function() end,
          isPaused = function() return false end, btype = function(b) return b.type or 0 end, pawns = function() return {} end } }
local C = _G.Coop
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local E = C.events
H.check(okL and E ~= nil, "coop_x_events.lua loads with a made-up core (" .. tostring(eL) .. ")")
local campScan = H.find({ E, mods.events or {} }, "campScan")
H.check(campScan ~= nil, "its campScan is found")

local lord, bandit = H.obj({}), H.obj({ isBandit = true })
S.p1 = lord; S.eng = H.obj({ buildingArr = H.arr })
local function camp(i)
  local b = H.obj({ type = 100, ownerPawn = bandit })
  b.K2_GetActorLocation = function() return { X = (-9000 + i) * 10, Y = (200 + i) * 10, Z = 50 } end
  b.GetType = function() return 100 end
  return b
end
local function town() H.list = {}; for i = 1, 100 do H.list[i] = camp(i) end end
local function keyOf(b) local l = b.K2_GetActorLocation(); return string.format("%d@%d,%d", 100, math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function keysOfList() local t = {}; for _, b in ipairs(H.list) do t[keyOf(b)] = true end; return t end
local function read(cs, every)
  E.scan = nil
  local got, ticks, did = nil, 0, false
  local ok, e = pcall(function()
    campScan(S, function(map) got = map end)
    repeat
      ticks = ticks + 1
      local st = E.scan
      if st and cs and not did and st.i >= 30 then did = true; H.apply(cs, st.i, camp) end
      if st and every then every() end
      if E.scan then campScan(S) end
    until not E.scan or ticks > 400
  end)
  return ok, e, got, ticks
end

print("[the camp scan: every standing camp is in the reading]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, e, got, ticks = read(cs)
  local keys = {}; for k in pairs(got or {}) do keys[k] = true end
  local missing, extra, said = H.diff(keys, keysOfList())
  H.check(ok and got ~= nil and #missing == 0 and #extra == 0, cs.name .. ": the reading = a clean one's: " .. said .. " (" .. (ok and (ticks .. " ticks") or ("error: " .. tostring(e))) .. ")")
end
print("[the list moving at every tick: the scan still ends; a dropped reading is not used]")
town()
local flip = 0
local ok, e, got, ticks = read(nil, function() flip = flip + 1; table.remove(H.list, 1); H.list[#H.list + 1] = camp(H.newId()) end)
H.check(ok and ticks < 400, "it ends (" .. (ok and (ticks .. " ticks") or tostring(e)) .. ")")
if C.walk and (S.stats.w_walkDrop_camps or 0) > 0 then H.check(got == nil, "new walk: after 3 starts again the reading is dropped (done never called with a part reading)") end
H.done()
