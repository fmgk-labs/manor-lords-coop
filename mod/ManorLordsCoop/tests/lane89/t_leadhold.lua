-- Desk test (lane 89, round 16, item 2: l89ag day 437, li zwei livestock 26 and rp zwei residents 118, values the host
-- never had): A STAND-IN'S PUT-IN WAITS WHILE ANOTHER KIND OF THE TOWN, RISEN IN THE SAME HOST LINE, IS SHORT HERE
-- (coop_facts.lua otherShort / leadHeld in leadWaits and F.leadSwapFor, the rise record of the F A line, F.liveUpgraded;
-- switch Coop.facts.on.leadHold). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_leadhold.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- l89ag: the host's game made rival A2's backyard upgrade (three hens, kind 9) and 0.06-0.24 s later its merchant's
-- animal (kind 12) joined zwei (25 -> 28 -> 29); one F A line carried both; here the put-in came at once (26) and the
-- people module's upgrade 0.42 s later (29). (The harness is t_leadnoreg.lua's.)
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
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local liveOne = upvalue(mod.tick, "liveOne") or upvalue(mod.onMessage, "liveOne")
local nextAddr = 0x80000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local zwei = obj({ regionUniqueTag = { ToString = function() return "zwei" end }, cnt = {} })
function zwei:GetTotalLivestockCountOfType(role) return self.cnt[role] or 0 end
function zwei:getTotalLivestockCount() local n = 0; for _, v in pairs(self.cnt) do n = n + v end; return n end
local eng = obj({ regions = { zwei }, unitArr = {}, spawned = 0, destroyed = 0 })
function eng:SpawnLivestock(role, pos, r)
  local u = obj({ currentUnitRole = role, realPos = { X = pos.X, Y = pos.Y, Z = pos.Z }, currentRegion = zwei, own = r, Tasks = {} })
  self.unitArr[#self.unitArr + 1] = u; self.spawned = self.spawned + 1
  if r then r.cnt[role] = (r.cnt[role] or 0) + 1 end
  return u
end
function eng:destroyUnit(u)
  local a = self.unitArr
  for i = 1, #a do if a[i] == u then a[i] = a[#a]; a[#a] = nil; break end end      -- the last fills the hole (lane 86)
  self.destroyed = self.destroyed + 1; u.live = false
  if u.own then u.own.cnt[u.currentUnitRole] = u.own.cnt[u.currentUnitRole] - 1 end
end
local S = { role = "friend", eng = eng }
-- the merchants module: who holds an animal (asked before the take-out), and the new unit for them
local MH = {}
Coop.merch = {
  animalHolders = function(a) MH.askedA = a; MH.liveAtAsk = MH.u and live(MH.u); return { lv = { "L" }, anf = {} } end,
  animalRepoint = function(_, h, v) MH.h = h; MH.v = v end,
  animalHeld = function(a) return MH.held == true end,
}
local function setup()
  F.S = S; F.on.livestock = true; F.on.leadWait = nil; F.on.leadNoRegion = nil; F.on.livestockRemove = true
  F.host = { b = {}, a = {}, m = {} }; F.made = {}; F.stats = {}; F.leadWait = {}; F.merchT = {}; F.exact = nil
  eng.unitArr = {}; eng.spawned = 0; eng.destroyed = 0; zwei.cnt = { [12] = 9 }; MH = { held = false }
end
local function nWaits() local n = 0; for _ in pairs(F.leadWait) do n = n + 1 end; return n end

local setup0 = setup
setup = function() setup0(); F.liveSeen = {}; F.liveHold = F.liveHold or {} end   -- (the module's own tables, as a world start leaves them)
local function tot() return zwei:getTotalLivestockCount() end
local function hostLine(s) onLine(S, { "1", "0", "F", "A", "zwei", s }) end
-- the l89ag case: hens (9) 9 and kind 12 five on both copies; the stand-in's animal made with no region; then the host's
-- line with both rises; then the upgrade's hens here (the people module's call)
local function l89ag(holdOff, upgradeAfter)
  setup(); if holdOff then F.on.leadHold = false else F.on.leadHold = nil end; F.hostRiseT = {}
  zwei.cnt = { [9] = 9, [12] = 5 }
  hostLine("9=9,12=5")
  local u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
  local seq = { tot() }
  T = T + 3.5
  hostLine("9=12,12=6")                                  -- the host: 25 -> 28 -> 29 in one line
  seq[#seq + 1] = tot()
  for _ = 1, math.floor((upgradeAfter or 0.42) / 0.25) do T = T + 0.25; F.leadWaits(S); seq[#seq + 1] = tot() end
  if upgradeAfter then
    zwei.cnt[9] = 12                                     -- the upgrade's call: the game makes its three hens at once ...
    F.liveUpgraded(S, zwei)                              -- ... and the people module calls the facts module in that tick
    seq[#seq + 1] = tot()
  end
  for _ = 1, 8 do T = T + 0.25; F.leadWaits(S); seq[#seq + 1] = tot() end
  return seq, u
end
local function has(seq, v) for _, x in ipairs(seq) do if x == v then return true end end; return false end
local s1 = l89ag(false, 0.42)
check(s1[1] == 14 and not has(s1, 15) and s1[#s1] == 18 and zwei.cnt[12] == 6, "1. the l89ag order: the put-in waits for the upgrade's hens and goes in in that tick: never 15, one step 14 -> 18 (" .. table.concat(s1, " ") .. ")")
check((F.stats.liveLeadHeld or 0) == 1 and (F.stats.liveLeadSwapped or 0) == 1 and (F.stats.liveLeadHoldOut or 0) == 0, "1. ... held once, put in once, no time-out")
local heldLog, putLog = false, false
for _, l in ipairs(logs) do if l:find("waits: kind 9 of the town rose", 1, true) then heldLog = true end; if l:find("held ", 1, true) and l:find("put into the town", 1, true) then putLog = true end end
check(heldLog and putLog, "1. ... the hold and the put-in logged, with the time held")
local s2 = l89ag(true, 0.42)
check(has(s2, 15) and s2[#s2] == 18, "1. the control (Coop.facts.on.leadHold = false): the put-in at once, 15 (a total the host never had) until the upgrade (" .. table.concat(s2, " ") .. ")")
-- 2. no upgrade comes: the put-in goes in after cfg.leadHoldMax (1.5 s), logged once
logs = {}
local s3 = l89ag(false, nil)
check(s3[#s3] == 15 and zwei.cnt[12] == 6 and (F.stats.liveLeadHoldOut or 0) == 1, "2. no other maker within 1.5 s: put in after the hold (" .. table.concat(s3, " ") .. ")")
-- 3. the host's other order in two lines: the kind-12 rise alone first: put in at once (nothing else rose), then the hens
setup(); F.on.leadHold = nil; F.hostRiseT = {}
zwei.cnt = { [9] = 9, [12] = 5 }
hostLine("9=9,12=5")
F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
T = T + 3.5; hostLine("9=9,12=6")
check(tot() == 15 and (F.stats.liveLeadHeld or 0) == 0, "3. the host's merchant animal alone in its line: put in at once (" .. tot() .. ")")
-- 4. another kind short here, but its rise is older than cfg.leadRiseAge (3 s): no hold
setup(); F.on.leadHold = nil; F.hostRiseT = {}
zwei.cnt = { [9] = 9, [12] = 5 }
hostLine("9=9,12=5"); hostLine("9=10,12=5")              -- a hen more on the host 5 s before (this copy one short since)
F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
T = T + 5; hostLine("9=10,12=6")
check(zwei.cnt[12] == 6 and (F.stats.liveLeadHeld or 0) == 0, "4. another kind short for long (its rise 5 s old): no hold, put in at once")
-- 5. the count pass meets the held stand-in: no second animal, nothing counted as swapped
setup(); F.on.leadHold = nil; F.hostRiseT = {}
zwei.cnt = { [9] = 9, [12] = 5 }
hostLine("9=9,12=5")
F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
T = T + 3.5; hostLine("9=12,12=6")
if liveOne then
  T = T + 0.3; liveOne(S, zwei, "zwei", 12, 5, 6, T)
  check(zwei.cnt[12] == 5 and eng.spawned == 1 and (F.stats.liveLeadSwapCount or 0) == 0 and (F.stats.liveMade or 0) == 0, "5. the count pass during the hold: no animal made, the stand-in's still waits")
  zwei.cnt[9] = 12; T = T + 0.3; liveOne(S, zwei, "zwei", 12, 5, 6, T)
  check(zwei.cnt[12] == 6 and (F.stats.liveLeadSwapCount or 0) == 1, "5. ... the hens came: the count pass puts it in")
else check(false, "5. liveOne not found") end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
