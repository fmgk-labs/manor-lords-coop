-- Lane 86 desk test (no game, round 3, 2026-11-21): the events module's people scan (coop_x_events.lua peopleScan:
-- every family's home and people, four families a tick; the host sends it as "E P" lines by place, a friend compares
-- its own families with the host's by place) when a region's family list moves under it. A family is a struct (no
-- address): the walk tells it by Coop.walk's K.familyId.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_pscan.lua
-- (an older coop_x_events.lua can be given as the first argument after the test: int4's, to see it fail)
-- The harm on the old scan: the family that left is in the scan at its old place, the one that moved onto a place
-- already read is not in it; every place between holds the family before it. Oracle: the scan handed over = a clean
-- read of the list at its end (place -> home and people), or no reading of that region at all (a dropped one).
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
local peopleScan = H.find({ E, mods.events or {} }, "peopleScan")
H.check(peopleScan ~= nil, "its peopleScan is found")

local lord = H.obj({})
local region = H.obj({ ownerPawn = lord, workerFamilies = H.arr })
region.regionUniqueTag = { ToString = function() return "R1" end }
local regs = { region }
local rp = newproxy(true); local rm = getmetatable(rp)
rm.__len = function() return #regs end
rm.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #regs then error("READ PAST THE END of the regions") end; return regs[i] end
S.p1 = lord; S.eng = H.obj({ regions = rp })
E.famSeen = E.famSeen or {}; E.on = E.on or {}; E.on.rivalPeople = false
local function glist(t) local p = newproxy(true); local m = getmetatable(p); m.__len = function() return #t end
  m.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #t then error("READ PAST THE END of a member list: " .. tostring(i)) end; return t[i] end; return p end
local function person(name) local u = H.obj({ assignedUnitRole = 1, Age = 30 }); u.DisplayName = { ToString = function() return name end }; return u end
-- family n: its own home, two people named after it
local function family(n)
  local home = H.obj({ type = 3 })
  home.K2_GetActorLocation = function() return { X = (9000 + n) * 10, Y = (7000 + n) * 10, Z = 0 } end
  return { n = n, familyHome = home, familyMembers = glist({ person("A" .. n), person("B" .. n) }) }
end
local function homeKey(f) local l = f.familyHome.K2_GetActorLocation(); return string.format("3@%d,%d", math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function town() H.list = {}; for i = 1, 14 do H.list[i] = family(i) end end
-- every family's people count as settled (the scan reads people only after 8 s of the same count)
local function settle() E.famSeen = {}; for i = 1, 40 do E.famSeen["R1|" .. i] = { n = 2, t = NOW - 60 } end end

local function scan(cs, c, every)
  E.pscan = nil; settle()
  local got, ticks, did = nil, 0, false
  local ok, e = pcall(function()
    peopleScan(S, function(out) got = out end)
    repeat
      ticks = ticks + 1
      local st = E.pscan
      if st and cs and not did and (st.fi or 0) >= c then did = true; H.apply(cs, st.fi, family); settle() end
      if st and every then every(); settle() end
      if E.pscan then peopleScan(S) end
    until not E.pscan or ticks > 400
  end)
  return ok, e, got, ticks
end
local function readOut(got)
  local t = {}
  for i, rec in pairs(got and got.R1 or {}) do t[i] = rec.home .. "/" .. (rec.m[1] and rec.m[1].n or "?") .. "," .. (rec.m[2] and rec.m[2].n or "?") end
  return t
end
local function wantOfList() local t = {}; for i, f in ipairs(H.list) do t[i] = homeKey(f) .. "/A" .. f.n .. ",B" .. f.n end; return t end
local function same(got, want)
  local bad = {}
  for i, w in pairs(want) do if got[i] ~= w then bad[#bad + 1] = string.format("place %d: %s, the list %s", i, tostring(got[i]), w) end end
  for i, g in pairs(got) do if not want[i] then bad[#bad + 1] = string.format("place %d past the end: %s", i, g) end end
  table.sort(bad)
  return #bad == 0, (#bad == 0) and "the scan = the list" or (#bad .. " places wrong (" .. bad[1] .. ")")
end

print("[the people scan: every place as the list holds it]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, e, got, ticks = scan(cs, 6)
  local okS, said = same(readOut(got), wantOfList())
  H.check(ok and got ~= nil and okS, cs.name .. ": " .. said .. " (" .. (ok and (ticks .. " ticks") or ("error: " .. tostring(e))) .. ")")
end
town()
local okN, eN, gotN, ticksN = scan(nil, 6)
H.check(okN and gotN ~= nil and select(1, same(readOut(gotN), wantOfList())), "no change: the scan = the list (" .. tostring(ticksN) .. " ticks, " .. tostring(eN) .. ")")
town()
local ev = 0
local okM, eM, gotM = scan(nil, 99, function() ev = ev + 1; table.remove(H.list, 1); H.list[#H.list + 1] = family(100 + ev) end)
H.check(okM and gotM ~= nil and (gotM.R1 == nil or select(1, same(readOut(gotM), wantOfList()))),
  "the list moving at every tick: the region is left out of this scan, or read right (" .. tostring(gotM and gotM.R1 and "read" or "left out") .. ", " .. tostring(eM) .. ")")
town()
local okP, eP = pcall(function() scan(nil, 99, function() if #H.list > 1 then table.remove(H.list, #H.list) end end) end)
H.check(okP, "the list shrinking at every tick: no read past an end (" .. tostring(eP) .. ")")
H.done()
