-- Desk test (lane 89, task 89 item 5): the host's pass at slow frames (coop_facts.lua runJobs' budget cfg.budgetMax,
-- passFlush cfg.passFlush, the values' slack cfg.valuesSlack, hostFast's order on.fastOrder). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_passflush.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89c day 381: the host's day step put a rival house's refueled at 0 at 446.94; its entry left at 449.51
-- (a pass of 2.5 s at 3 ms a frame, frames of 0.3-0.4 s; on the friend 3.1-3.5 s late). Here 120 houses whose reads cost
-- about 30 ms a pass (25 us a property, as measured in the game), frames of 0.35 s, the day step at a pass's middle.
-- Checked: (1) every house's rf=0 leaves in the day change's tick (the day pass); without it, with the larger budget
-- and the sends at each tick's end, within 2 s; with the old settings over 5 s; (2) one house's stock and market goods
-- of one read leave in the same send; (3) hostFast sends a running pass's unsent market goods entry of a building ahead
-- of its own newer read, so a friend ends with the newer list (on.fastOrder off: the older); (4) a building's values
-- are read at passes 0.95 s apart, not every other one; (5) the day pass: the running pass's older entries leave
-- first, then the day read, a house's stock and market goods in one send, and a friend ends with the newer list.
local T = 1000.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local COST = 0                                                -- seconds a property read costs (the fake clock moves)
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end, pawns = function() return {} end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = { t = T, line = line } end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local hostPassJob = assert(upvalue(mod.tick, "hostPassJob"), "hostPassJob not found")
local hostFast = assert(upvalue(mod.tick, "hostFast"), "hostFast not found")
local runJobs = assert(upvalue(mod.tick, "runJobs"), "runJobs not found")
local addJob = assert(upvalue(mod.tick, "addJob"), "addJob not found")
local passFlush = assert(upvalue(mod.tick, "passFlush"), "passFlush not found")
local dayPass = assert(upvalue(mod.tick, "dayPass"), "dayPass not found")
local nextAddr = 0x50000
local lord, region = { live = true, GetAddress = function() return 0x10 end }, { live = true, GetAddress = function() return 0x20 end }
-- a house whose every property read costs COST seconds of the fake clock
local function house(i)
  nextAddr = nextAddr + 16; local a = nextAddr
  local raw = { live = true, type = 3, x = 1000 + 10 * i, y = 5000, ownerPawn = lord, Region = region, onFire = false, isBeingUpgraded = false,
    Inventory = { { Type = 16, amt = 3 } }, distributedGoods = {}, animals = {}, oxen = {}, assignedFamilyIDs = {}, numActiveWorkerFamilies = 0,
    refuelDay = 380, refueled = true, needsRefueling = false, waterSupply = 1, marketDaysLeft = 0, mourningPeriod = 0, Data = { constructed = true } }
  raw.GetAddress = function() return a end
  raw.GetType = function(self) return self.type end
  raw.K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end
  raw.IsConstructed = function() return true end
  raw.isStorageTypeBuilding = function() return false end
  raw.isResidentialBuilding = function() return true end
  return setmetatable({}, { __index = function(_, k) T = T + COST; return raw[k] end, __newindex = raw }), raw
end
local raws, S, CH
local function setup(n)
  local arr = {}; raws = {}
  for i = 1, n do arr[i], raws[i] = house(i) end
  S = { role = "host", worlds = 1, stats = {}, p1 = lord, eng = { live = true, buildingArr = arr, getDaysTotal = function() return 380 end } }
  Coop.patch = { goodsAvail = function() return true end }
  Coop.snap = { takeChanged = function() local c = CH; CH = nil; return c end }
  F.S = S; F.world = 1; F.me = 0x10; F.on.stock = true; F.on.exact = true; F.on.values = true; F.on.dist = true; F.on.livestock = false
  F.host = { b = {}, a = {}, m = {} }; F.sent = {}; F.dirty = {}; F.catchMourning = {}; F.dumpSeen = {}; F.pileGone = {}; F.unfin = {}; F.workDue = {}
  F.stats = {}; F.t = { miss = -1e9, index = T, piles = T, lineIn = T, pass = -1e9 }; F.jobs = {}; F.refused = {}; F.holds = {}
  F.vNow = nil
  local list, map = {}, {}
  for i, b in ipairs(arr) do
    local r = raws[i]
    local k = string.format("%d@%d,%d", r.type, r.x / 10, r.y / 10)
    local e = { b = b, k = k, t = r.type, x = r.x / 10, y = r.y / 10, dump = false, store = false, res = true }
    list[#list + 1] = e; map[k] = e
  end
  F.idx = { list = list, map = map, store = {}, t = T, n = #arr, dumps = {}, lords = {} }
  F.hxAt = nil
  sent = {}
end
-- the host's ticks as tick() runs them: the pass started (every exactPassEvery s, one at a time), the jobs, the sends
local function hostTicks(frame, untilT, onTick)
  while T < untilT do
    T = T + frame
    if onTick then onTick() end
    if T - F.t.pass >= F.cfg.exactPassEvery then if addJob("hostPass", hostPassJob, {}) then F.t.pass = T end end
    runJobs(math.min(F.cfg.budgetMax, math.max(F.cfg.budgetMs, frame * 1000 * F.cfg.budgetShare)) / 1000)
    passFlush(os.clock())
  end
end
local function sentWith(pat) for _, x in ipairs(sent) do if x.line:find(pat, 1, true) then return x.t end end end
-- (calibration) one pass's reads at 25 us a property
setup(120); COST = 25e-6
do local t0 = T; local st = {}; F.cfg.budgetMax = 1e9; for _ = 1, 1000 do if hostPassJob(st) then break end end; print(string.format("(a pass over 120 houses: %.1f ms of reads)", (T - t0) * 1000)) end
-- 1. the day step in the middle of a pass, at frames of 0.35 s
local function dayRun(budgetMax, flush, slack, day)
  setup(120); COST = 25e-6
  F.cfg.budgetMax = budgetMax; F.cfg.passFlush = flush; F.cfg.valuesSlack = slack
  hostTicks(0.35, T + 6)                                      -- every house sent once (refueled 1)
  local dayAt
  hostTicks(0.35, T + 1.2, function()
    if not dayAt and F.jobs[1] and F.jobs[1].st.i and F.jobs[1].st.i > 60 then
      dayAt = T; for _, r in ipairs(raws) do r.refueled = false end      -- the host's day step: every house burns its fuel
      F.vNow = T; F.t.pass = -1e9                                         -- (hostTick's day push)
      if day then dayPass(S, T) end
    end
  end)
  hostTicks(0.35, T + 8)
  local worst = 0
  for i = 1, #raws do
    local k = string.format("3@%d,%d", raws[i].x / 10, raws[i].y / 10)
    local at; for _, x in ipairs(sent) do if x.t >= (dayAt or 0) and x.line:find(k .. "|", 1, true) and x.line:find(k .. "|[^;]*rf=0") then at = x.t; break end end
    local lag = at and (at - dayAt) or 99
    if lag > worst then worst = lag end
  end
  return worst, dayAt
end
local wOld = dayRun(3.0, 0, 0, false)
local wNew = dayRun(12.0, 0.25, 0.25, false)
local wDay = dayRun(12.0, 0.25, 0.25, true)
check(wOld > 5.0, string.format("1. the old settings (3 ms a frame, sent at the pass's end): the last house's rf=0 %s after the day step", wOld > 90 and "not in 8 s" or string.format("%.2f s", wOld)))
check(wNew < 2.0, string.format("1. 12 ms a frame and the sends at each tick's end, no day pass: %.2f s", wNew))
check(wDay < 0.4, string.format("1. with the day pass: %.2f s (the day change's tick)", wDay))
-- 2. one house's stock and market goods of one read: in the same send
setup(120); COST = 25e-6; F.cfg.budgetMax = 12.0; F.cfg.passFlush = 0.25; F.cfg.valuesSlack = 0.25
hostTicks(0.35, T + 4)
raws[100].Inventory[1].amt = 4; raws[100].distributedGoods = { { Type = 16, amt = 1 } }
local t2 = T
hostTicks(0.35, T + 3)
local k100 = string.format("3@%d,%d", raws[100].x / 10, raws[100].y / 10)
local tB, tD
for _, x in ipairs(sent) do
  if x.t > t2 then
    if not tB and x.line:sub(1, 4) == "F B " and x.line:find(k100 .. "|16=4", 1, true) then tB = x.t end
    if not tD and x.line:sub(1, 4) == "F D " and x.line:find(k100 .. "=16:1", 1, true) then tD = x.t end
  end
end
check(tB and tD and tB == tD and tB - t2 < 1.6, string.format("2. a house's stock and market goods of one read leave in one send (%s / %s s after the change)", tB and string.format("%.2f", tB - t2) or "never", tD and string.format("%.2f", tD - t2) or "never"))
-- 3. hostFast and a running pass's unsent market goods entry (fast frames: the pass's entries wait 0.25 s for a send)
local function fastRun(order)
  setup(20); COST = 0; F.cfg.budgetMax = 12.0; F.cfg.passFlush = 0.25; F.on.fastOrder = order
  hostTicks(0.05, T + 2)                                       -- every house sent once
  local H = raws[5]
  -- a pass that has read house 5 with its new list d1 (and has not sent it yet)
  F.jobs = {}; local st = {}; F.jobs[1] = { name = "hostPass", step = hostPassJob, st = st }
  H.distributedGoods = { { Type = 16, amt = 1 } }
  T = T + 0.05; F.t.pass = T
  for _ = 1, 7 do hostPassJob(st) end                          -- (the start, then houses 1 to 6: house 5 read)
  -- the native record of house 5 changed since: d2, read and sent by hostFast in the next tick
  H.distributedGoods = { { Type = 16, amt = 2 } }; CH = { [H.GetAddress()] = true }
  T = T + 0.05; hostFast(S, T)
  for _ = 1, 200 do if hostPassJob(st) then break end end      -- the pass's end
  local k = string.format("3@%d,%d", H.x / 10, H.y / 10); local last
  for _, x in ipairs(sent) do if x.line:sub(1, 4) == "F D " then for kk, d in x.line:gmatch("(%d+@%-?%d+,%-?%d+)=([%d:,%-]+)") do if kk == k then last = d end end end end
  return last
end
local on3, off3 = fastRun(true), fastRun(false)
check(on3 == "16:2", "3. hostFast sends the pass's unsent list of house 5 ahead of its newer one: a friend ends with 16:2 (" .. tostring(on3) .. ")")
check(off3 == "16:1", "3. ... on.fastOrder = false: the older 16:1 after the newer, as before (" .. tostring(off3) .. ")")
F.on.fastOrder = true
-- 4. passes 0.95 s apart: a building's values read at every pass with the slack, every other pass without it
local function valueReads(slack)
  setup(10); COST = 0; F.cfg.budgetMax = 12.0; F.cfg.passFlush = 0.25; F.cfg.valuesSlack = slack; F.cfg.exactPassEvery = 0.95
  hostTicks(0.95, T + 3)
  local n, k = 0, string.format("3@%d,%d", raws[3].x / 10, raws[3].y / 10)
  local t0 = T
  for i = 1, 8 do
    raws[3].waterSupply = i + 10
    hostTicks(0.95, T + 0.95)
  end
  for _, x in ipairs(sent) do if x.t > t0 and x.line:find(k .. "|[^;]*ws=") then n = n + 1 end end
  F.cfg.exactPassEvery = 0.5
  return n
end
local v1, v0 = valueReads(0.25), valueReads(0)
check(v1 >= 7, string.format("4. passes 0.95 s apart: a value that changes every pass is sent at %d of 8 passes", v1))
check(v0 <= 5, string.format("4. ... without the slack at %d of 8 (every other pass, 1.9 s apart)", v0))
-- 5. the day pass and a running pass's unsent entries (fast frames: the pass's sends wait 0.25 s)
do
  setup(20); COST = 0; F.cfg.budgetMax = 12.0; F.cfg.passFlush = 0.25
  hostTicks(0.05, T + 2)
  local H = raws[5]
  F.jobs = {}; local st = {}; F.jobs[1] = { name = "hostPass", step = hostPassJob, st = st }
  H.distributedGoods = { { Type = 16, amt = 1 } }
  T = T + 0.05; F.t.pass = T
  for _ = 1, 7 do hostPassJob(st) end                          -- the running pass read house 5 with 16:1, not sent yet
  local n0 = #sent
  H.distributedGoods = { { Type = 16, amt = 2 } }; H.Inventory[1].amt = 5; H.refueled = false   -- the day step
  T = T + 0.05; F.vNow = T; dayPass(S, T)
  local k = string.format("3@%d,%d", H.x / 10, H.y / 10); local seq, tB5, tD5 = {}, nil, nil
  for i = n0 + 1, #sent do
    local x = sent[i]
    if x.line:sub(1, 4) == "F D " then for kk, d in x.line:gmatch("(%d+@%-?%d+,%-?%d+)=([%d:,%-]+)") do if kk == k then seq[#seq + 1] = d; if d == "16:2" then tD5 = x.t end end end end
    if x.line:sub(1, 4) == "F B " and x.line:find(k .. "|[^;]*16=5") and x.line:find(k .. "|[^;]*rf=0") then tB5 = x.t end
  end
  check(table.concat(seq, " ") == "16:1 16:2", "5. the day pass: the running pass's older list leaves first, then the day read's (" .. table.concat(seq, " ") .. ")")
  check(tB5 and tD5 and tB5 == tD5 and tB5 == T, "5. ... the house's stock, refueled and market goods of the day read in the day change's tick, one send")
  check(#F.jobs == 0 and F.t.pass == T, "5. ... the running pass dropped; the next pass at its time")
end
-- 6. (the check) a read whose change is sent is told to the timing proof in its own section: hv, bw, bd (host only)
do
  setup(5); COST = 0; F.cfg.budgetMax = 12.0; F.cfg.passFlush = 0.25
  local notes = {}
  Coop.world = { cfg = { proof = true }, proofNote = function(b, fromSnap, sec) notes[#notes + 1] = tostring(sec) end }
  hostTicks(0.05, T + 2)
  notes = {}
  raws[2].waterSupply = 7; raws[3].distributedGoods = { { Type = 16, amt = 2 } }; raws[4].assignedFamilyIDs = { 12 }; raws[4].numActiveWorkerFamilies = 1
  hostTicks(0.05, T + 1.5)
  local t = table.concat(notes, " ")
  check(t:find("hv", 1, true) and t:find("bd", 1, true) and t:find("bw", 1, true), "6. the proof is told of the sent change in hv, bd and bw (" .. t .. ")")
  Coop.world = nil
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
