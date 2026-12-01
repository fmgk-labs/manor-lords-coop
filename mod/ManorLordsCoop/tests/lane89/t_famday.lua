-- Desk test (lane 89, task 89 item 5): at the host's own day change every followed family's marks are read in that one
-- tick and what changed is sent at once (coop_facts.lua famNow, hostTick's day push; switch on.famDayFast). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_famday.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89b day 371: a rival family's hunger reached the friend 3.4 to 4.0 s after the host's day step.
-- Checked: the day change's tick sends the changed families of every region (the player's and a rival's) in F M lines,
-- unchanged ones not; no day change, nothing; the switch off: nothing in that tick (the job of before, later).
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end, pawns = function() return {} end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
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
local hostTick = assert(upvalue(mod.tick, "hostTick"), "hostTick not found")
local nextAddr = 0x30000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord, rival = obj({}), obj({ isBandit = false, getPawnSetupIndex = function() return 1 end })
local function fam(h) return { ConsumptionStatus = { cold = 0, sickness = 0, injured = false, hunger = h, garments = 0, footwear = 0, ale = 0 }, familyHome = nil } end
local function region(tag, owner, n)
  local fs = {}; for i = 1, n do fs[i] = fam(1) end
  return obj({ ownerPawn = owner, regionUniqueTag = { ToString = function() return tag end }, workerFamilies = fs, isSettled = true })
end
local hof, zwei = region("hof", lord, 3), region("zwei", rival, 4)
local day = 370
local S = { role = "host", worlds = 1, stats = {}, p1 = lord, eng = obj({ regions = { hof, zwei }, buildingArr = {} }) }
function S.eng:getDaysTotal() return day end
Coop.patch = { fn = true, goodsAvail = function() return true end, goodsOn = function() return true end }
Coop.world = { rivalTown = function(r) return r == zwei end }
local function setup()
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.on.stock = true; F.on.exact = true; F.on.families = true; F.on.rivals = true; F.on.famDayFast = nil
  F.sent = {}; F.sentA = {}; F.sentL = {}; F.sentN = {}; F.stats = {}; F.jobs = {}; F.unfin = {}; F.workDue = {}
  F.t = { pass = T, apply = T, quick = T, index = T, live = T, fam = T, log = T, miss = -1e9, prune = T, lv = T, x = T, famKey = T, liveKey = T }
  F.idx = { list = {}, map = {}, store = {}, t = T, n = 0, dumps = {}, lords = {} }
  F.hxAt = nil; F.sentX = true
  F.sentM = {}
  for _, R in ipairs({ { r = hof, k = "hof" }, { r = zwei, k = "zwei" } }) do       -- what was sent before the day change
    local t = {}; for i, f in ipairs(R.r.workerFamilies) do t[i] = i .. ":" .. "0:0:0:" .. f.ConsumptionStatus.hunger .. ":0:0:0:-" end; F.sentM[R.k] = t
  end
  sent = {}
end
local function famLines() local t = {}; for _, l in ipairs(sent) do if l:match("^F M ") then t[#t + 1] = l end end; return t end
-- 1. the day changes: the host's day step put hunger 2 on two families; both go out in that tick
setup(); F.hostDay = 370; T = T + 0.05; hostTick(S, T)
zwei.workerFamilies[2].ConsumptionStatus.hunger = 2; hof.workerFamilies[3].ConsumptionStatus.hunger = 2
day = 371; T = T + 0.05; sent = {}; hostTick(S, T)
local L = famLines()
local all = table.concat(L, " | ")
check(#L == 2 and all:find("F M zwei 2:0:0:0:2:0:0:0:-", 1, true) and all:find("F M hof 3:0:0:0:2:0:0:0:-", 1, true), "1. day 371: the two changed families sent in the day change's tick (" .. all .. ")")
check(not all:find("zwei 1:", 1, true) and not all:find("hof 1:", 1, true), "1. ... the unchanged ones not")
-- 2. no day change: nothing from it
sent = {}; zwei.workerFamilies[1].ConsumptionStatus.hunger = 2; T = T + 0.05; hostTick(S, T)
check(#famLines() == 0, "2. the same day: no family line from the day push (" .. #famLines() .. ")")
-- 4. a family job half way at the day change (it read family 1 of zwei before the day step): dropped, so its end
--    cannot send the older marks after the new ones
setup(); F.hostDay = 372; day = 372; T = T + 0.05; hostTick(S, T)
local hostFamJob = assert(upvalue(mod.tick, "hostFamJob"), "hostFamJob not found")
local st = {}; F.jobs = { { name = "hostFam", step = hostFamJob, st = st } }
for _ = 1, 3 do hostFamJob(st) end                                   -- (the regions, then a family or two read)
zwei.workerFamilies[1].ConsumptionStatus.hunger = 5
day = 373; T = T + 0.05; sent = {}; hostTick(S, T)
local dropped = true; for _, j in ipairs(F.jobs) do if j.name == "hostFam" and j.st == st then dropped = false end end
check(dropped and table.concat(famLines(), " | "):find("F M zwei 1:0:0:0:5:0:0:0:-", 1, true) ~= nil, "4. a half-way family job is dropped at the day change; the new mark sent (" .. table.concat(famLines(), " | ") .. ")")
-- 3. the switch off: nothing in the day change's tick
setup(); F.on.famDayFast = false; F.hostDay = 371; day = 372; zwei.workerFamilies[4].ConsumptionStatus.hunger = 3
T = T + 0.05; sent = {}; hostTick(S, T)
check(#famLines() == 0, "3. Coop.facts.on.famDayFast = false: no family line in the day change's tick (the job's, later)")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
