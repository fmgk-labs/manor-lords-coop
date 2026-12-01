-- Desk test (lane 89, round 2, item 2): a region's problems list is worked out again on a friend when the host's count
-- changed (coop_facts.lua hostProblems, the F P line, the friend's updateProblems; switch Coop.facts.on.problems). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_problems.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89f day 382: the rival town zwei's problems 3 on the host from before -3 s, 2 on the friend until +1.06 s.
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
local hostProblems = assert(upvalue(mod.tick, "hostProblems"), "hostProblems not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local nextAddr = 0x70000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local function region(tag, n, owner)
  local r = obj({ regionUniqueTag = { ToString = function() return tag end }, problems = {}, ownerPawn = owner, updates = 0 })
  for i = 1, n do r.problems[i] = { Type = i } end
  r.inputs = n                                                         -- what this copy's game would work out from its state
  function r:updateProblems() self.updates = self.updates + 1; self.problems = {}; for i = 1, self.inputs do self.problems[i] = { Type = i } end end
  return r
end
local lord = obj({})
-- the host: zwei's list grows from 2 to 3; one F P line with the change, none while it stays
local hz = region("zwei", 2, obj({})); local hh = region("hof", 1, lord)
local SH = { role = "host", eng = obj({ regions = { hz, hh } }) }
F.S = SH; F.sentP = {}; F.t = F.t or {}; F.stats = {}; F.cfg.keyEvery = 45
F.t.probKey = T
hostProblems(SH, T)
local first = table.concat(sent, " | "); sent = {}
hz.problems[3] = { Type = 3 }; T = T + 0.25; hostProblems(SH, T)
local line = sent[1]; sent = {}
T = T + 0.25; hostProblems(SH, T)
check(first:find("F P ", 1, true) and line and line:find("zwei=3", 1, true) and not line:find("hof", 1, true) and #sent == 0,
  "1. the host: its counts once, then only zwei's change (" .. tostring(line) .. "), nothing while unchanged")
-- the friend: zwei's inputs give 3 already, its list still 2: worked out again in the tick the line comes
local fz = region("zwei", 2, obj({})); fz.inputs = 3
local SF = { role = "friend", eng = obj({ regions = { fz, region("hof", 1, lord) } }) }
F.S = SF; F.stats = {}
onLine(SF, { "1", "0", "F", "P", "zwei=3" })
check(fz.updates == 1 and #fz.problems == 3 and (F.stats.probUpdate or 0) == 1, "2. the friend: zwei's problems worked out again at the host's line (" .. #fz.problems .. ")")
-- its inputs differ: counted and said once
fz.inputs = 2
onLine(SF, { "1", "0", "F", "P", "zwei=4" }); onLine(SF, { "1", "0", "F", "P", "zwei=4" })
local said = 0; for _, l in ipairs(logs) do if l:find("problems of zwei: the host's 4", 1, true) then said = said + 1 end end
check((F.stats.probDiffer or 0) == 2 and said == 1, "3. still differing after it: counted (2), said once")
-- the switch off: nothing
F.on.problems = false; local u0 = fz.updates
onLine(SF, { "1", "0", "F", "P", "zwei=3" })
check(fz.updates == u0, "4. Coop.facts.on.problems = false: not worked out again")
F.on.problems = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
