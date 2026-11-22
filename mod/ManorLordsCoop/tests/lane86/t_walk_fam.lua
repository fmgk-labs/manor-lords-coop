-- Lane 86 desk test (no game, round 3, 2026-11-21): the facts module's family walks (coop_facts.lua hostFamJob: the
-- host's family marks, a family a step, sent as "F M <region> <place>:<marks>:<home>;..."; friendFamJob: a friend
-- writes the host's marks, a family a step, each family checked by its home) when the region's family list moves under
-- them. A family is a struct (no address): the walk tells it by Coop.walk's K.familyId.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk_fam.lua
-- (an older coop_facts.lua can be given as the first argument after the test: int4's, to see it fail)
-- The harm on the old walks: the host's line names a family at a place it no longer holds and lacks the one that moved
-- onto a place already read (the friend then skips both until a later line); a friend's job never looks at the family
-- that moved onto a place it had passed (its marks wait for the next job). Oracles: the line against a clean read of the
-- list at its end; the friend's families against the host's line.
local H = dofile(HERE .. "walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_facts.lua")
local T = 500.0
os.clock = function() return T end
local logs, mods, sent = {}, {}, {}
local function live(o) return type(o) == "table" and o.live == true end
local S = { role = "host", stats = {}, worlds = 1 }
local C = { register = function(name, m) mods[name] = m; return m end, stale = function() return false end, s = S,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end, btype = function(b) return b.type end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end, pawns = function() return {} end } }
_G.Coop = C
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
local F = C.facts
H.check(okL and F ~= nil and mods.facts ~= nil, "coop_facts.lua loads with a made-up core (" .. tostring(eL) .. ")")
local hostFamJob = H.find({ mods.facts, F }, "hostFamJob")
local friendFamJob = H.find({ mods.facts, F }, "friendFamJob")
H.check(hostFamJob ~= nil and friendFamJob ~= nil, "its hostFamJob and friendFamJob are found")

local FAMK = { "cold", "sickness", "injured", "hunger", "garments", "footwear", "ale" }
local lord = H.obj({})
local region = H.obj({ ownerPawn = lord, workerFamilies = H.arr })
region.regionUniqueTag = { ToString = function() return "R1" end }
local regs = { region }
local rp = newproxy(true); local rm = getmetatable(rp)
rm.__len = function() return #regs end
rm.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #regs then error("READ PAST THE END of the regions") end; return regs[i] end
S.p1 = lord; S.eng = H.obj({ regions = rp })
F.S = S; F.world = 1; F.me = lord.GetAddress(); F.on.rivals = false; F.on.families = true; F.exact = false
F.sentM = {}; F.host = { b = {}, a = {}, m = {} }; F.famSince = {}; F.famDay = {}; F.stats = F.stats or {}
local function glist(t) local p = newproxy(true); local m = getmetatable(p); m.__len = function() return #t end
  m.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #t then error("READ PAST THE END of a member list: " .. tostring(i)) end; return t[i] end; return p end
-- family n: its own home (a building at its own place), one or two members, marks of its own (cold = n)
local function family(n)
  local home = H.obj({ type = 3 })
  home.K2_GetActorLocation = function() return { X = (9000 + n) * 10, Y = (7000 + n) * 10, Z = 0 } end
  local ms = { H.obj({}) }; if n % 2 == 0 then ms[2] = H.obj({}) end
  local cs = {}; for j, p in ipairs(FAMK) do cs[p] = (j == 3) and false or 0 end; cs.cold = n
  return { n = n, familyHome = home, familyMembers = glist(ms), ConsumptionStatus = cs }
end
local function homeKey(f) local l = f.familyHome.K2_GetActorLocation(); return string.format("3@%d,%d", math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)) end
local function town() H.list = {}; for i = 1, 12 do H.list[i] = family(i) end end

-- the host: one job, the case made when the job has read c families; the line read back as place -> "cold@home"
local function hostRun(cs, c, every)
  sent = {}
  local st, done, steps, did = { key = true }, false, 0, false
  local ok, e = pcall(function()
    while not done and steps < 600 do
      steps = steps + 1
      done = hostFamJob(st)
      if not done and cs and not did and (st.i or 0) >= c then did = true; H.apply(cs, st.i, family) end
      if not done and every and (st.i or 0) >= 3 then every() end
    end
  end)
  local got = {}
  for _, l in ipairs(sent) do
    local rest = l:match("^F M R1 (.*)$")
    if rest then for ent in rest:gmatch("[^;]+") do local p = {}; for x in ent:gmatch("[^:]+") do p[#p + 1] = x end; got[tonumber(p[1])] = p[2] .. "@" .. p[#p] end end
  end
  return ok and done, got, ok and (steps .. " steps") or ("error: " .. tostring(e))
end
local function wantOfList() local t = {}; for i, f in ipairs(H.list) do t[i] = tostring(f.n) .. "@" .. homeKey(f) end; return t end
local function sameLine(got, want)
  local bad = {}
  for i, w in pairs(want) do if got[i] ~= w then bad[#bad + 1] = string.format("place %d: %s, the list %s", i, tostring(got[i]), w) end end
  for i, g in pairs(got) do if not want[i] then bad[#bad + 1] = string.format("place %d past the end: %s", i, g) end end
  table.sort(bad)
  return #bad == 0, (#bad == 0) and "the line = the list" or (#bad .. " places wrong (" .. bad[1] .. ")")
end

print("[the host's family line: every place as the list holds it]")
for _, cs in ipairs(H.CASES) do
  town()
  local ok, got, how = hostRun(cs, 6)
  local same, said = sameLine(got, wantOfList())
  H.check(ok and same, cs.name .. ": " .. said .. " (" .. how .. ")")
end
town()
local okN, gotN, howN = hostRun(nil, 6)
H.check(okN and select(1, sameLine(gotN, wantOfList())), "no change: the line = the list (" .. howN .. ")")
town()
local ev = 0
local okM, gotM, howM = hostRun(nil, 99, function() ev = ev + 1; table.remove(H.list, 1); H.list[#H.list + 1] = family(100 + ev) end)
H.check(okM and next(gotM) == nil, "the list moving at every step: no line sent this job (the next job reads it) (" .. howM .. ", " .. tostring(next(gotM)) .. ")")

-- the friend: the host's line (by the list at its end) is in F.host.m; this copy's marks differ (cold 0); one job
-- with the game paused (a mark is written at its first look); the case when the job has looked at c families
local function friendRun(cs, c)
  S.role = "friend"
  for _, f in ipairs(H.list) do f.ConsumptionStatus.cold = 0 end
  local st, done, steps, did = { clock = T, paused = true }, false, 0, false
  local ok, e = pcall(function()
    while not done and steps < 600 do
      steps = steps + 1
      done = friendFamJob(st)
      if not done and cs and not did and (st.i or 0) >= c then
        did = true; H.apply(cs, st.i, function(id) local f = family(id); f.ConsumptionStatus.cold = 0; return f end)
        -- the host's line already names the list as it is at the end (it moved there first)
        local M = {}; for i, f in ipairs(H.list) do local v = {}; for j = 1, #FAMK do v[j] = (j == 1) and f.n or 0 end; M[i] = { v = v, home = homeKey(f) } end
        F.host.m.R1 = M
      end
    end
  end)
  local wrong = {}
  for i, f in ipairs(H.list) do if f.ConsumptionStatus.cold ~= f.n then wrong[#wrong + 1] = string.format("family %d at place %d: cold %s", f.n, i, tostring(f.ConsumptionStatus.cold)) end end
  S.role = "host"
  return ok and done, wrong, ok and (steps .. " steps") or ("error: " .. tostring(e))
end
local function hostLineNow() local M = {}; for i, f in ipairs(H.list) do local v = {}; for j = 1, #FAMK do v[j] = (j == 1) and f.n or 0 end; M[i] = { v = v, home = homeKey(f) } end; F.host.m.R1 = M end
print("[a friend's job: every family the host's line names at its place takes the host's marks]")
for _, cs in ipairs(H.CASES) do
  town(); hostLineNow()
  local ok, wrong, how = friendRun(cs, 6)
  H.check(ok and #wrong == 0, cs.name .. ": " .. (#wrong == 0 and "all written" or (#wrong .. " not written in this job (" .. wrong[1] .. ")")) .. " (" .. how .. ")")
end
town(); hostLineNow()
local okF, wrongF, howF = friendRun(nil, 6)
H.check(okF and #wrongF == 0, "no change: all written (" .. howF .. ")")

-- (round 3, the advisor's check) the friend's TWO-LOOKS rule with the game running (not paused, not exact mode): a mark
-- is written when it differed at a look of an EARLIER job; a look of the same job never counts as the earlier one,
-- also when the walk began again in that job after the list moved (the restart looks at the families before the move
-- a second time). One job: { clock = c, paused = false }.
local function friendJob(clock, cs, c)
  S.role = "friend"
  local st, done, steps, did = { clock = clock, paused = false }, false, 0, false
  local ok, e = pcall(function()
    while not done and steps < 600 do
      steps = steps + 1
      done = friendFamJob(st)
      if not done and cs and not did and (st.i or 0) >= c then did = true; H.apply(cs, st.i, function(id) local f = family(id); f.ConsumptionStatus.cold = 0; return f end); hostLineNow() end
    end
  end)
  S.role = "host"
  local written = 0; for _, f in ipairs(H.list) do if f.ConsumptionStatus.cold == f.n then written = written + 1 end end
  return ok and done, written, ok and (steps .. " steps") or ("error: " .. tostring(e))
end
F.exact = false
F.famSince = {}; town(); hostLineNow(); for _, f in ipairs(H.list) do f.ConsumptionStatus.cold = 0 end
local okA1, wA1, hA1 = friendJob(600.0)
local okA2, wA2, hA2 = friendJob(605.0)
H.check(okA1 and okA2 and wA1 == 0 and wA2 == #H.list, string.format("two jobs, the list still: nothing written in the first (%d), every family in the second (%d of %d) (%s; %s)", wA1, wA2, #H.list, hA1, hA2))
for _, cs in ipairs(H.CASES) do
  if cs.harm then
    F.famSince = {}; town(); hostLineNow(); for _, f in ipairs(H.list) do f.ConsumptionStatus.cold = 0 end
    local okB1, wB1, hB1 = friendJob(700.0, cs, 6)
    local okB2, wB2, hB2 = friendJob(705.0)
    H.check(okB1 and okB2 and wB1 == 0 and wB2 == #H.list, string.format("%s in the first job (it began again): nothing written in it (%d), every family in the next job (%d of %d) (%s; %s)", cs.name, wB1, wB2, #H.list, hB1, hB2))
  end
end
H.done()
