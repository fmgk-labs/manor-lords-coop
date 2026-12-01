-- Desk test (lane 89, round 15, item 1: l89af day 361, pt 89@8993,-8138 timePct "unverified", the friend's own reads at
-- 0 and 606 ms): THE HOST'S PREVIEW OF A GROUP IS COMPLETE before a friend's sample reads that group (coop_world.lua
-- hostGroupEnd / Check.groupEnd / Check.previewFlush on the host, preHold in wideTick on a friend; switches
-- Coop.world.cfg.preEnd, preWait, preWaitMax, previewNow, watchFresh). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_preorder.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is t_widelate.lua's: the module with one region and stand-in building and family reads)
local t, rows, sent, mod = 100.0, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end,
    send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local W = Coop.world
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if type(fn) ~= "function" or seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
    if type(v) == "table" and n == "Check" then for _, f in pairs(v) do local r = upvalue(f, name, seen); if r then return r end end end
  end
end
local function setup(fn, name, v)
  for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then break end; if n == name then debug.setupvalue(fn, i, v); return true end end
end
local wideStep = assert(upvalue(mod.tick, "wideStep"), "wideStep not found")
local wideTick = assert(upvalue(mod.tick, "wideTick"), "wideTick not found")
local wideStart = assert(upvalue(mod.tick, "wideStart"), "wideStart not found")
local Check = assert(upvalue(mod.tick, "Check"), "Check not found")
check(type(Check.groupEnd) == "function" and type(Check.previewFlush) == "function", "0. Check.groupEnd and Check.previewFlush found")
-- the building and family reads: a stand-in names the row and notes it, as the module's own reads end (Check.note);
-- a building's bl row is its b.val (the friend's and the host's differ where the test says so)
assert(setup(wideStep, "wideBuilding", function(P, b, only, place)
  local k = b.key; P.bl[k] = b.val or "P|1|1|0|0"; P.bs[k] = "0|0|0|0|0"; Check.note(P, "building", k)
end), "wideBuilding not an upvalue of wideStep")
assert(setup(wideStep, "wideFamily", function(P, k, F, i)
  local key = k .. ":F" .. F.id; P.fa[key] = "1|0"; Check.note(P, "family", key)
end), "wideFamily not an upvalue of wideStep")

local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local function world(role, n)
  local lord = obj({})
  local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = { { id = 1 }, { id = 2 } }, corpses = {}, residents = {} })
  local S = { role = role, worlds = n, stats = {}, p1 = lord,
    eng = obj({ regions = { region }, buildingArr = {}, unitArr = {}, TemporalComponent = obj({}) }) }
  for i = 1, 6 do S.eng.buildingArr[i] = obj({ key = "89@" .. (8990 + i) .. ",-8138", type = 89, ownerPawn = lord }) end
  assert(W.prepare(S)); W.S = S
  return S
end
local function lines(pat) local n = 0; for _, l in ipairs(sent) do if l:find(pat, 1, true) then n = n + 1 end end; return n end
local function idx(pat) for i, l in ipairs(sent) do if l:find(pat, 1, true) then return i end end end
local function lastIdx(pat) local r; for i, l in ipairs(sent) do if l:find(pat, 1, true) then r = i end end; return r end

-- ==== A. THE HOST: every group's previews, then its mark, in that order; sent in the tick of the reads
local H = world("host", 1)
sent = {}; rows = {}
check(wideStart(H, "361", 361, function() end) == true and W.wd.run ~= nil, "A1. the host's sample of day 361 starts")
local ticks, order = 0, {}
while W.wd.run and ticks < 200 do
  ticks = ticks + 1; local before = #sent
  wideTick(H)
  for i = before + 1, #sent do local g = sent[i]:match("^W PREEND 361 (%l+) "); if g then order[#order + 1] = g end end
  t = t + 0.1
end
check(table.concat(order, ",") == "world,region,building,family,units", "A2. a mark for each group, in the sample's order (" .. table.concat(order, ",") .. ")")
local lastPre, endB = lastIdx("~89@8996,-8138="), idx("W PREEND 361 building")
check(lastPre ~= nil and endB ~= nil and lastPre < endB, "A3. the building mark after the last building's preview (lines " .. tostring(lastPre) .. " < " .. tostring(endB) .. ")")
check(idx("W PREEND 361 family") > lastIdx(":F2="), "A3. the family mark after the last family's preview")
-- the previews of a tick's reads go out in that tick (no Check.tick ran in this loop)
check(lines("W PRE 361 ") > 0 and W.wd.preview == nil and W.wd.previewEnd == nil, "A4. the previews and marks sent by the host's own wideTick (nothing left for the next frame)")
-- control: cfg.preEnd = false: no marks; cfg.previewNow = false: the previews wait for Check.tick
local H2 = world("host", 2)
W.cfg.preEnd = false; W.cfg.previewNow = false; sent = {}
wideStart(H2, "362", 362, function() end)
ticks = 0; while W.wd.run and ticks < 200 do ticks = ticks + 1; wideTick(H2); t = t + 0.1 end
check(lines("W PREEND") == 0 and lines("W PRE 362 ") == 0 and W.wd.preview ~= nil, "A5. the control (preEnd and previewNow off): no mark, the previews wait for Check.tick")
Check.previewFlush()
check(lines("W PRE 362 ") > 0, "A5. ... and go out at Check.tick's flush")
W.cfg.preEnd = nil; W.cfg.previewNow = nil

-- ==== B. A FRIEND: its sample waits for each group's mark of the day; a differing row's watch opens at its own read
local function recv(S, ...) Check.receive(S, "host", { "", tostring(t), "W", ... }) end
local function friendRun(n, opts)
  local F = world("friend", n)
  F.eng.buildingArr[5].val = "P|1|1|0|1"       -- the friend's 89@8995 differs from the host's (the host's preview: P|1|1|0|0)
  sent = {}; rows = {}
  recv(F, "PREEND", "359", "units", tostring(t))  -- an earlier day's mark: the host sends marks
  local tags = {}
  wideStart(F, "361", 361, function(smp) tags[#tags + 1] = smp.tag end)
  local st = W.wd.run
  local log = { phases = {} }
  local function tick() Check.tick(F); wideTick(F); log.phases[#log.phases + 1] = st.phase; t = t + 0.1 end
  if opts.marks == "late" then
    -- the host's building pass is behind: world and region marks come at once, the building mark and its preview later
    recv(F, "PREEND", "361", "world", tostring(t)); recv(F, "PREEND", "361", "region", tostring(t))
    for _ = 1, 3 do tick() end
    log.heldAtBuilding = st.phase == 4 and st.i == 0
    log.preT = t
    recv(F, "PRE", "361", tostring(t - 0.05), "bl~89@8995,-8138=P|1|1|0|0")
    recv(F, "PREEND", "361", "building", tostring(t))
    for _ = 1, 3 do tick() end
    recv(F, "PREEND", "361", "family", tostring(t)); recv(F, "PREEND", "361", "units", tostring(t))
  elseif opts.marks == "none" then
    -- no mark of this day at all: it reads on after cfg.preWaitMax
  end
  for _ = 1, 80 do if not W.wd.run then break end; tick() end
  log.done = tags[1] == "361"; log.F = F
  return log
end
-- B1. the marks come late: the sample holds before the buildings, reads them after the mark
local L1 = friendRun(11, { marks = "late" })
check(L1.heldAtBuilding == true, "B1. the friend's sample held before its building pass while the host's building mark had not come")
check(L1.done, "B1. the sample finished")
local wB
for id, w in pairs(W.wd.watches) do if w.s == "bl" and w.k == "89@8995,-8138" then wB = w end end
local firstF, secondF
if wB then table.sort(wB.friend, function(a, b) return a.t < b.t end); firstF = wB.friend[1] and wB.friend[1].t; secondF = wB.friend[2] and wB.friend[2].t end
check(wB ~= nil and firstF ~= nil and firstF >= L1.preT, "B1. the differing row's watch opened at the friend's own read, after the host's preview (read " .. tostring(firstF) .. ", preview " .. tostring(L1.preT) .. ")")
check(secondF ~= nil and secondF - firstF <= 0.11 + 1e-9, "B1. its own series goes on in the next tick (" .. string.format("%.2f", (secondF or 0) - (firstF or 0)) .. " s after the read)")
local waitLine = false; for _, r in ipairs(rows) do if r:find("waited for the host's previews", 1, true) and r:find("building", 1, true) then waitLine = true end end
check(waitLine, "B1. the wait logged with its group")
-- B2. the control (cfg.preWait = false): the friend reads its buildings at once, before the host's preview; the watch
-- opens only when the preview comes
W.cfg.preWait = false
local F2 = world("friend", 12)
F2.eng.buildingArr[5].val = "P|1|1|0|1"
sent = {}; rows = {}
recv(F2, "PREEND", "359", "units", tostring(t))
wideStart(F2, "361", 361, function(smp) W.wd.mine[smp.tag] = smp end)   -- (as the friend's own callback keeps it)
local st2 = W.wd.run
for _ = 1, 40 do if st2.phase == 3 or not W.wd.run then break end; Check.tick(F2); wideTick(F2); t = t + 0.1 end
local wC; for id, w in pairs(W.wd.watches) do if w.s == "bl" and w.k == "89@8995,-8138" then wC = w end end
check(wC == nil and (st2.phase == 3 or st2.phase == 5 or not W.wd.run), "B2. the control: the buildings read before the host's preview, no watch yet")
local preT2 = t
recv(F2, "PRE", "361", tostring(t - 0.05), "bl~89@8995,-8138=P|1|1|0|0")
for id, w in pairs(W.wd.watches) do if w.s == "bl" and w.k == "89@8995,-8138" then wC = w end end
local ownAfter
if wC then table.sort(wC.friend, function(a, b) return a.t < b.t end); for _, r in ipairs(wC.friend) do if r.t >= preT2 then ownAfter = ownAfter or r.t end end end
local sampleRead = wC and wC.friend[1] and wC.friend[1].t
check(wC ~= nil and sampleRead ~= nil and sampleRead < preT2 - 0.15, "B2. the control: the watch opened at the preview, its first own read the sample's " .. string.format("%.2f", preT2 - (sampleRead or preT2)) .. " s before (a hole)")
W.cfg.preWait = nil
-- B3. no mark of the day at all: the sample reads on after cfg.preWaitMax (2.5 s), logged
local L3 = friendRun(13, { marks = "none" })
local outLine = false; for _, r in ipairs(rows) do if r:find("did not come within", 1, true) then outLine = true end end
check(L3.done and outLine and (L3.F.stats.w_preWaitOut or 0) == 1, "B3. no mark of the day: read on after the wait's limit, logged once (w_preWaitOut " .. tostring(L3.F.stats.w_preWaitOut) .. ")")
-- B4. a host that never sent a mark (an older build): no wait at all
local F4 = world("friend", 14)
sent = {}; rows = {}
wideStart(F4, "361", 361, function() end)
local st4 = W.wd.run; local n4 = 0
while W.wd.run and n4 < 80 do n4 = n4 + 1; Check.tick(F4); wideTick(F4); t = t + 0.1 end
check(not W.wd.run and st4.waitC == nil, "B4. a host that sends no marks: the friend reads at once (no wait, " .. n4 .. " ticks)")
-- B5. THE FRESH READ: a watch opened just after the 0.18 s loop ran is read in the next tick (on), or only with the
-- loop's next turn (off: the control)
local watchF = assert(upvalue(Check.section, "watch"), "watch not found")
local function fresh(on)
  local F = world("friend", on and 16 or 17)
  if on then W.cfg.watchFresh = nil else W.cfg.watchFresh = false end
  Check.tick(F)                                   -- the loop runs now; its next turn 0.18 s later
  local w = watchF("bl", "89@8995,-8138", "x", "361", t)
  t = t + 0.1; Check.tick(F)                      -- the next tick, before the loop's next turn
  local n1 = #w.friend
  t = t + 0.1; Check.tick(F)                      -- the loop's turn
  local n2 = #w.friend
  W.cfg.watchFresh = nil
  return n1, n2, F.stats.w_watchFresh or 0
end
local a1, a2, a3 = fresh(true)
check(a1 == 1 and a2 == 2 and a3 == 1, "B5. a new watch read in the next tick (own reads after 0.1 s: " .. a1 .. ", after 0.2 s: " .. a2 .. ")")
local b1, b2, b3 = fresh(false)
check(b1 == 0 and b2 == 1 and b3 == 0, "B5. the control (watchFresh off): not read before the loop's turn (own reads after 0.1 s: " .. b1 .. ", after 0.2 s: " .. b2 .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
