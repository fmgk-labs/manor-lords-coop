-- Lane 87 desk test (no game): a house's level at its level upgrade's finish (coop_facts.lua friendLevels, F L; the
-- sites module's finishHere calls F.finishedHere). Every level upgrade's finish in sessions l87d to l87h read 2, 1, 2
-- on the friend: it finished on the host's word (its own level 2, the host's new one), then wrote the host's level
-- line of before the finish (1), then the host's next line (2). Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_level.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
_G.Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
local C = _G.Coop
assert(loadfile(SCRIPTS .. "coop_facts.lua"))()
local F = C.facts
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendLevels = assert(upvalue(mod.tick, "friendLevels"), "friendLevels not found")
local onLine = assert(upvalue(mod.onMessage, "onLine"), "onLine not found")
local na = 0x40000
local function house(t, x, y, lv)
  na = na + 16; local a = na
  local b = { live = true, type = t, x = x, y = y, lv = lv, onFire = false, isBeingUpgraded = false, built = true }
  b.GetAddress = function() return a end
  function b:IsConstructed() return self.built end
  return b
end
local S
local function setup()
  S = { role = "friend", worlds = 1, stats = {} }
  F.S = S; F.world = 1
  F.hostL = {}; F.lvSaid = {}; F.hostLT = {}; F.finAt = {}; F.stats = {}; F.t = {}
  F.idx = { list = {}, map = {}, store = {}, n = 0 }
  logs = {}
end
local function add(b, k) local e = { b = b, k = k, t = b.type }; F.idx.list[#F.idx.list + 1] = e; F.idx.map[k] = e; F.idx.n = #F.idx.list end
local function line(body) onLine(S, { "1", "0", "F", "L", body }) end
local function lvFix() return F.stats.lvFix or 0 end
local function held() return F.stats.lvAfterFinish or 0 end

print("[a level upgrade's finish: the host's older level line is not written over this copy's new level]")
setup()
local h = house(8, 9109, 7551, 1); local k = "8@9109,7551"; add(h, k)
line(k .. "=1")                                                -- the host's level before the finish (during the upgrade)
friendLevels(T)
check(h.lv == 1 and lvFix() == 0, "during the upgrade: both 1, nothing to write")
T = T + 5.0
h.lv = 2; F.finishedHere(k)                                    -- the host said finished: this copy's site finished here (sites module)
T = T + 0.05; friendLevels(T)
check(h.lv == 2 and lvFix() == 0 and held() == 1, "0.05 s after the finish here: the host's line of before (1) is not written (lv " .. tostring(h.lv) .. ")")
T = T + 1.0; friendLevels(T)
check(h.lv == 2 and lvFix() == 0, "1.05 s after: still 2")
T = T + 0.9; line(k .. "=2"); friendLevels(T)                   -- the host's next level line, 1.95 s after
check(h.lv == 2 and lvFix() == 0, "the host's line after the finish says 2: nothing to write, 2 throughout")

print("[the host's line still says the lower level 3 s after the finish: it is written]")
setup()
local h2 = house(8, 9200, 7600, 1); local k2 = "8@9200,7600"; add(h2, k2)
line(k2 .. "=1"); T = T + 1.0
h2.lv = 2; F.finishedHere(k2)
T = T + 2.0; friendLevels(T)
check(h2.lv == 2, "2.0 s after the finish: held")
T = T + 1.1; friendLevels(T)
check(h2.lv == 1 and lvFix() == 1, "3.1 s after: the host's 1 is written (lv " .. tostring(h2.lv) .. ")")

print("[a level line that comes after the finish is written at once, also a lower one]")
setup()
local h3 = house(8, 9300, 7600, 2); local k3 = "8@9300,7600"; add(h3, k3)
F.finishedHere(k3)
T = T + 0.2; line(k3 .. "=1"); friendLevels(T)
check(h3.lv == 1 and lvFix() == 1, "the host's line came after the finish: its 1 is written (lv " .. tostring(h3.lv) .. ")")

print("[a building not finished here: written as before]")
setup()
local h4 = house(8, 9400, 7600, 2); local k4 = "8@9400,7600"; add(h4, k4)
line(k4 .. "=1"); friendLevels(T)
check(h4.lv == 1 and lvFix() == 1 and held() == 0, "no finish here: the host's level is written at once")

print("[a higher level of the host's right after a finish is written (only an older, LOWER level waits)]")
setup()
local h5 = house(8, 9500, 7600, 1); local k5 = "8@9500,7600"; add(h5, k5)
line(k5 .. "=2"); T = T + 0.5; F.finishedHere(k5)
T = T + 0.1; friendLevels(T)
check(h5.lv == 2 and lvFix() == 1, "this copy at 1, the host's 2: written (lv " .. tostring(h5.lv) .. ")")

print("[a building being upgraded or burning is left alone, as before]")
setup()
local h6 = house(8, 9600, 7600, 2); local k6 = "8@9600,7600"; add(h6, k6)
h6.isBeingUpgraded = true; line(k6 .. "=1"); friendLevels(T)
check(h6.lv == 2 and lvFix() == 0, "upgrading: not written")

print("[the finish marks are dropped after 10 s]")
setup()
F.finAt["8@1,1"] = T - 11.0; friendLevels(T)
check(F.finAt["8@1,1"] == nil, "an old finish mark is gone")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
