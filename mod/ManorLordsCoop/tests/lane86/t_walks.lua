-- Lane 86 desk test (no game, 2026-11-21): the world module's walks of the game's building list over several ticks.
-- A walk reads eng.buildingArr by index, one entry a step. In the game an entry that leaves the list moves every later
-- entry down one place (session l86sk), so a walk that had passed the place missed one building: the day scan's
-- building part lacked it (l86jm, l86om, l86pc), the host's storage scan would call a store gone ("k-"), its fire scan a
-- fire out (FIREOUT), the friend's own-fire scan set a fire's clock back, the friend's index lacked a building.
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walks.lua
-- An older coop_world.lua can be given as the first argument after the test (for example int36's, to see it fail).
-- Each walk is driven step by step on a made-up list (8 of the lord's buildings, 4 of a rival); between two steps the
-- list changes the way the game changes it (table.remove: the later entries move down one place). One oracle for every
-- walk: what the disturbed walk gathered equals what a clean walk over the list at its end gathers. Cases: an entry
-- leaves behind the cursor, ahead of it, the entry read last itself leaves, one is added at the end, the list changes
-- at every step (the walk must still end). A read past the end of the list raises (as a guard for the game's rule).
local FILE = ARG1 or (HERE .. "../../Scripts/coop_world.lua")
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0; os.clock = function() return T end
local logs, sent = {}, {}
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and o.live == true end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return T end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
_G.FName = function(s) return s end
local okL, errL = pcall(function() assert(loadfile(FILE))() end)
print("file: " .. FILE)
check(okL and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(errL) .. ")")
local W = C.world

-- the module's local job functions, found through the upvalues of what it exposes
local function findFn(name)
  local seenF, seenT, queue = {}, {}, {}
  local function addT(t) if type(t) == "table" and not seenT[t] then seenT[t] = true; for _, v in pairs(t) do if type(v) == "function" then queue[#queue + 1] = v end end end end
  addT(W); addT(C.modules.world or {})
  local qi = 1
  while queue[qi] do
    local f = queue[qi]; qi = qi + 1
    if not seenF[f] then
      seenF[f] = true
      local i = 1
      while true do
        local n, v = debug.getupvalue(f, i)
        if not n then break end
        if n == name and type(v) == "function" then return v end
        if type(v) == "function" then queue[#queue + 1] = v elseif type(v) == "table" and (n == "Check" or n == "W") then addT(v) end
        i = i + 1
      end
    end
  end
end
local jobs = {}
for _, n in ipairs({ "indexJob", "fpJob", "hostBldJob", "hostFireJob", "friendOwnFireJob", "proofStep" }) do jobs[n] = findFn(n) end
for _, n in ipairs({ "indexJob", "fpJob", "hostBldJob", "hostFireJob", "friendOwnFireJob" }) do check(jobs[n] ~= nil, "the module's " .. n .. " is found") end

-- a made-up town: the lord (this copy's player), a rival, and a building list the walks read
local nextAddr = 0x10000
local function obj(o) o = o or {}; nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; o.IsValid = function() return o.live end; return o end
local lord = obj({ silver = 100, influence = 5, kingsFavour = 0 })
local rival = obj({})
local function building(t, x, y, owner)
  local b = obj({ t = t, ownerPawn = owner, lv = 1, onFire = false, sleep = false, isBeingUpgraded = false, Inventory = { { Type = 3, amt = 7 } } })
  b.K2_GetActorLocation = function() return { X = x * 10, Y = y * 10 } end
  b.GetType = function() return t end
  b.IsConstructed = function() return true end
  b.isStorageTypeBuilding = function() return true end
  b.getNumActiveWorkerFamilies = function() return 0 end
  b.getNumResidingFamilies = function() return 0 end
  b.IsRubble = function() return false end
  return b
end
local list = {}
local proxy = newproxy(true)
local pm = getmetatable(proxy)
pm.__len = function() return #list end
pm.__index = function(_, i)
  if type(i) ~= "number" or i < 1 or i > #list then error("READ PAST THE END of the building list: place " .. tostring(i) .. " of " .. #list) end
  return list[i]
end
local eng = obj({ regions = {}, freeMerchants = {}, livestockMerchants = {}, TemporalComponent = obj({ Season = 1, month = 3, rainMeter = 0 }) })
eng.buildingArr = proxy
function eng:getDaysTotal() return 100 end
local S = { role = "host", stats = {}, eng = eng, p1 = lord, worlds = 1, name = "host" }
W.prepare(S)
W.cfg.proofSecs = ""                                   -- the proof reads only the day scan's own rows here

-- places 1-12: M = the lord's, R = a rival's
local LAYOUT = { "M", "R", "M", "M", "R", "M", "M", "R", "M", "M", "R", "M" }
local function town(fire)
  list = {}
  for i, w in ipairs(LAYOUT) do
    local b = building(w == "M" and 3 or 8, 9000 + i * 7, -8000 - i * 3, w == "M" and lord or rival)
    b.onFire = fire and w == "M" or false
    list[i] = b
  end
end
local function key(b) return W.bkey(b) end
local function mineKeys() local t = {}; for _, b in ipairs(list) do if b.ownerPawn == lord then t[key(b)] = true end end; return t end
local function allKeys() local t = {}; for _, b in ipairs(list) do t[key(b)] = true end; return t end
local function same(a, b) for k in pairs(a) do if not b[k] then return false, k end end; for k in pairs(b) do if not a[k] then return false, k end end; return true end

-- a change of the list between two steps, at a given cursor (st.i after a step)
local CASES = {
  { name = "an entry leaves behind the cursor", at = 6, go = function() table.remove(list, 2) end },
  { name = "an entry leaves ahead of the cursor", at = 6, go = function() table.remove(list, 11) end },
  { name = "the entry read last leaves", at = 5, go = function() table.remove(list, 5) end },
  { name = "an entry is added at the end", at = 6, go = function() local b = building(3, 9500, -8500, lord); b.onFire = list[1].onFire; list[#list + 1] = b end },
}
-- drive one job to its end; each step may be followed by a change of the list (when its cursor is where the case says)
local function drive(job, st, case, every)
  local done, steps, did = false, 0, false
  local ok, e = pcall(function()
    while not done and steps < 2000 do
      steps = steps + 1
      done = job(st)
      if not done and case and not did and st.i == case.at then did = true; case.go() end
      if not done and every and (st.i or 0) >= 3 then every() end
    end
  end)
  return ok and done, ok and ("ended after " .. steps .. " steps") or ("error: " .. tostring(e)), steps
end

print("[the index (friend): every building of the list at its end is in it]")
for _, cs in ipairs(CASES) do
  town(false); W.bidx = nil
  local ok, how = drive(jobs.indexJob, {}, cs)
  local got = {}; if W.bidx then for k in pairs(W.bidx.map) do got[k] = true end end
  local eq, k = same(got, allKeys())
  check(ok and eq, cs.name .. ": index = a clean walk's (" .. how .. (eq and "" or ("; differs at " .. tostring(k))) .. ")")
end

print("[the day scan (fpJob): its building part equals a clean scan's of the list at its end]")
local function fpRun(case, every)
  local P; local st = { done = function(_, p) P = p end }
  local ok, how = drive(jobs.fpJob, st, case, every)
  return P, ok, how
end
for _, cs in ipairs(CASES) do
  town(false)
  local P, ok, how = fpRun(cs)
  local Pc = fpRun(nil)                                -- a clean scan over the list as it is now
  local q = 0; if P then for _, v in pairs(P.detail.B) do if v == "?" then q = q + 1 end end end
  check(ok and P and Pc and P.B == Pc.B and q == 0, cs.name .. ": B " .. tostring(P and P.B) .. " = clean " .. tostring(Pc and Pc.B) .. ", rows read twice " .. q .. " (" .. how .. ")")
end

print("[the host's storage scan (hostBld): after a clean pass, a disturbed pass calls no standing store gone]")
for _, cs in ipairs(CASES) do
  town(false); W.sent.bld = {}
  drive(jobs.hostBldJob, { key = true }, nil)          -- the pass before: every store sent
  sent = {}
  local ok, how = drive(jobs.hostBldJob, {}, cs)
  local gone = {}
  for _, l in ipairs(sent) do for e in (l:match("^W B (.*)$") or ""):gmatch("[^;]+") do local k = e:match("^(.-)%-$"); if k then gone[#gone + 1] = k end end end
  local standing = mineKeys(); local wrong = {}
  for _, k in ipairs(gone) do if standing[k] then wrong[#wrong + 1] = k end end
  local eq = same(W.sent.bld, standing)
  check(ok and #wrong == 0 and eq, cs.name .. ": stores called gone though standing " .. #wrong .. (wrong[1] and (" (" .. wrong[1] .. ")") or "") .. ", kept list = clean (" .. tostring(eq) .. "; " .. how .. ")")
end

print("[the host's fire scan (hostFire): after a clean pass, a disturbed pass calls no burning building out]")
for _, cs in ipairs(CASES) do
  town(true); W.fires = {}; W.ruins = nil
  drive(jobs.hostFireJob, {}, nil)
  sent = {}
  local ok, how = drive(jobs.hostFireJob, {}, cs)
  local burning = mineKeys(); local wrong = {}
  for _, l in ipairs(sent) do local k = l:match("^W E FIREOUT (%S+)"); if k and burning[k] then wrong[#wrong + 1] = k end end
  local eq = same(W.fires, burning)
  check(ok and #wrong == 0 and eq, cs.name .. ": fires called out though burning " .. #wrong .. (wrong[1] and (" (" .. wrong[1] .. ")") or "") .. ", fires = clean (" .. tostring(eq) .. "; " .. how .. ")")
end

print("[the friend's own-fire scan: a disturbed pass sets no burning building's clock back]")
S.role = "friend"
for _, cs in ipairs(CASES) do
  town(true)
  local F = W.fr; F.ownStop = nil; F.hostFires = {}; F.firePend = {}; F.ownOut = {}; F.hadHostFire = {}; F.ownFire = {}
  T = 100.0; drive(jobs.friendOwnFireJob, {}, nil)    -- the pass before: every own fire's clock starts at 100
  T = 105.0
  local ok, how = drive(jobs.friendOwnFireJob, {}, cs)
  local burning = mineKeys(); local wrong = {}
  for k in pairs(burning) do if F.ownFire[k] ~= 100.0 and not (F.ownFire[k] == 105.0 and cs.name:find("added", 1, true)) then wrong[#wrong + 1] = k end end
  check(ok and #wrong == 0, cs.name .. ": fires whose clock was set back or lost " .. #wrong .. (wrong[1] and (" (" .. wrong[1] .. ")") or "") .. " (" .. how .. ")")
end
S.role = "host"; T = 100.0

print("[a list that changes at every step: every walk still ends]")
local flip = 0
local function every()                                -- behind the cursor while a rival's entry is there, else one added at the end
  flip = flip + 1
  for j = 1, math.min(#list, 4) do if list[j].ownerPawn == rival then table.remove(list, j); return end end
  if flip % 2 == 0 then list[#list + 1] = building(8, 9900 + flip, -8900, rival) end
end
for _, n in ipairs({ "indexJob", "hostBldJob", "hostFireJob", "friendOwnFireJob" }) do
  town(n ~= "indexJob" and n ~= "hostBldJob"); flip = 0
  if n == "friendOwnFireJob" then S.role = "friend" end
  local ok, how = drive(jobs[n], {}, nil, every)
  S.role = "host"
  check(ok, n .. " ends (" .. how .. ")")
end
town(false); flip = 0
local _, okE, howE = fpRun(nil, every)
check(okE, "fpJob ends (" .. howE .. ")")

print("[new-only: the walk helper and what it tells]")
if not W.walkNext then print("  SKIP  (this coop_world.lua has no walkNext: the older code)") else
  -- the helper alone: a restart per change, at most cfg.walkRedo, then "drop" (or read on)
  town(false)
  local st, got, states = {}, {}, {}
  local function reset(s) got = {} end
  for step = 1, 40 do
    local b, state = W.walkNext(st, proxy, reset, "desk")
    states[#states + 1] = state
    if state ~= "read" then break end
    got[#got + 1] = b
    if step == 3 then table.remove(list, 1) end
  end
  check(states[#states] == "end" and #got == #list and (st.walkRedo or 0) == 1, "one entry left behind the cursor: one start again, every entry read once (" .. #got .. " of " .. #list .. ")")
  town(false); st = {}; local last
  for step = 1, 60 do
    local b, state = W.walkNext(st, proxy, reset, "desk")
    last = state
    if state ~= "read" then break end
    table.remove(list, 1); list[#list + 1] = building(8, 9800 + step, -8800, rival)
  end
  check(last == "drop" and st.walkRedo == W.cfg.walkRedo + 1, "the list moving at every step: " .. tostring(W.cfg.walkRedo) .. " starts again, then drop (" .. tostring(last) .. ")")
  check((S.stats.w_walkRedo or 0) > 0 and (S.stats.w_walkRedo_hostBld or 0) > 0 and (S.stats.w_walkDrop_desk or 0) > 0, "counted: w_walkRedo " .. tostring(S.stats.w_walkRedo) .. ", w_walkRedo_hostBld " .. tostring(S.stats.w_walkRedo_hostBld) .. ", w_walkDrop_desk " .. tostring(S.stats.w_walkDrop_desk))
  local said = 0; for _, l in ipairs(logs) do if l:find("its buildings are read again from the first", 1, true) then said = said + 1 end end
  check(said > 0, "the day scan says when it starts again (" .. said .. " lines)")
end

if jobs.proofStep then
  print("[the timing proof's building phase (proofStep, the test tool): every own building read in the cycle]")
  for _, cs in ipairs(CASES) do
    town(false)
    local Pr = { hist = {}, ends = {}, stat = { maxGap = 0, gaps = 0, reads = 0 }, cyc = 7 }
    local J = { phase = 3, ri = 1, fi = 0, keyOf = {}, own = {}, seen = {}, dup = 0, i = 0, regs = {} }
    local ok, how = drive(function(st) return jobs.proofStep(S, st, Pr, T) or st.phase ~= 3 end, J, cs)
    local missing = {}
    for k in pairs(mineKeys()) do local h = Pr.hist["B~" .. k]; if not (h and h.c == Pr.cyc) then missing[#missing + 1] = k end end
    local dup = 0; for k in pairs(Pr.hist) do if k:find("#", 1, true) then dup = dup + 1 end end
    check(ok and #missing == 0 and dup == 0, cs.name .. ": own buildings without a read this cycle " .. #missing .. (missing[1] and (" (" .. missing[1] .. ")") or "") .. ", rows named twice " .. dup .. " (" .. how .. ")")
  end
end

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("desk test failed") end
