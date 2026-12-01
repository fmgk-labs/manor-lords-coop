-- Desk test (lane 89, round 2, item 4): the stand-in's led animal is made only when the host's count of that kind in
-- that region is above this copy's (coop_facts.lua F.makeAnimal, F.leadWait, leadWaits; switch Coop.facts.on.leadWait).
-- No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_leadwait.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89e days 365 and 404: the stand-in's animal raised the rival town's count 0.4-0.8 s before the host's.
-- And the lead's case: another animal of that kind leaves the host's region in the same moment (no rise): nothing is
-- made for the stand-in; the wait is dropped after 30 s.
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
local nextAddr = 0x80000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local made = {}
local zwei = obj({ regionUniqueTag = { ToString = function() return "zwei" end }, n12 = 9 })
function zwei:GetTotalLivestockCountOfType(role) return role == 12 and self.n12 or 0 end
local S = { role = "friend", eng = obj({ regions = { zwei }, SpawnLivestock = function(_, role, pos, r)
  local u = obj({ currentUnitRole = role, pos = pos }); made[#made + 1] = u; r.n12 = r.n12 + 1; return u end }) }
local function setup()
  -- (round 6) round 2's wait is the path with Coop.facts.on.leadNoRegion = false (t_leadnoreg.lua: the default)
  F.S = S; F.on.livestock = true; F.on.leadWait = nil; F.on.leadNoRegion = false; F.host = { b = {}, a = {}, m = {} }; F.made = {}; F.stats = {}; F.leadWait = {}
  made = {}; zwei.n12 = 9
end
-- 1. the stand-in comes before the host's count rose: nothing made, waiting
setup()
F.host.a.zwei = { [12] = 9 }
local u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u == nil and #made == 0 and (F.stats.liveLeadWait or 0) == 1, "1. the host's count not risen yet: no animal with the stand-in, a wait kept")
-- 2. the host's F A line with the rise: made in that tick
T = T + 0.8
onLine(S, { "1", "0", "F", "A", "zwei", "12=10" })
check(#made == 1 and zwei.n12 == 10 and (F.stats.liveLeadMade or 0) == 1 and F.made[#F.made].merch == true, "2. the host's line shows 10: the stand-in's animal made in that tick, as the merchants module's (" .. #made .. ")")
check(next(F.leadWait) == nil, "2. ... no wait left")
-- 3. the host's count was above already: made with him at once, as before
setup()
F.host.a.zwei = { [12] = 10 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u ~= nil and #made == 1, "3. the host's count above already: made with him at once")
-- 4. the lead's case: no rise (another animal left the host's region at the same moment): nothing made; dropped at 30 s
setup()
F.host.a.zwei = { [12] = 9 }
F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
T = T + 0.5; onLine(S, { "1", "0", "F", "A", "zwei", "12=9" })
check(#made == 0, "4. the host's count did not rise: nothing made for the stand-in (the count pass makes what the host has more)")
T = T + 31; F.leadWaits(S)
check(next(F.leadWait) == nil and (F.stats.liveLeadDropped or 0) == 1, "4. ... the wait dropped after 30 s")
-- 5. the switch off: made with him at once, as before
setup(); F.on.leadWait = false
F.host.a.zwei = { [12] = 9 }
u = F.makeAnimal(S, zwei, 12, { X = 1, Y = 2, Z = 0 })
check(u ~= nil and #made == 1, "5. Coop.facts.on.leadWait = false: made with him at once (as before)")
F.on.leadWait = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
