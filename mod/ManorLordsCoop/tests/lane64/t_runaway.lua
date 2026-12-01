-- Desk test (lane 64, item 4 of the lead's calls for 0.2.9: THE FRIEND'S OWN ANIMAL LOSS; design_oxhold.txt). Runs
-- WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_runaway.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The game's livestock runaway (4c64ee0): a home-less animal counts a day at each day change (livestockRunawayTimer)
-- and runs away at 30. A friend keeps the timer of every animal of a role the host's E AG line tells at 25 or below
-- (F.runawayHold, every 0.5 s), so its game never runs such an animal away by itself; the host's own runaway comes as
-- its E AG line. Not wild animals (hare 20, deer 8): E AG tells none of them. (The lead's call on rel-0.2.9-int6,
-- item 3) the young (lamb 11, calf 22) are held too: the host tells their runaway as an E AG line marked "run". A
-- friend whose host was heard in this world and went silent plays on alone: no hold.
local T = 500.0
os.clock = function() return T end
local logs, mod = {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.ty or 0 end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function logged(pat) for _, l in ipairs(logs) do if l:find(pat) then return l end end end
local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local function unit(t, role) return obj({ livestockRunawayTimer = t, currentUnitRole = role or 12, dead = false }) end
local a, b, c, d = unit(29), unit(26, 15), unit(25), unit(3)
local lamb, hare, calf = unit(29, 11), unit(29, 20), unit(29, 22)
local gone = { livestockRunawayTimer = 29, currentUnitRole = 12 }            -- (a handle the game freed: not live, never written)
local eng = obj({ unitArr = { a, b, c, d, lamb, hare, calf, gone } })
local S = { role = "friend", eng = eng, stats = {} }
F.t = F.t or {}; F.stats = F.stats or {}; F.on = F.on or {}
check(type(F.runawayHold) == "function", "the facts module gives its runaway hold (F.runawayHold)")
F.runawayHold(S, T)
check(a.livestockRunawayTimer == 25 and b.livestockRunawayTimer == 25 and c.livestockRunawayTimer == 25 and d.livestockRunawayTimer == 3,
  "a friend's ox and horse above 25 are put back to 25 (29 -> 25, 26 -> 25); 25 and 3 are left as they are")
check(lamb.livestockRunawayTimer == 25 and calf.livestockRunawayTimer == 25,
  "(item 3) a lamb and a calf are held too (29 -> 25): the host tells their runaway (E AG ... run)")
check(hare.livestockRunawayTimer == 29, "a hare (wild) is not held: the host's E AG line never tells one")
check(gone.livestockRunawayTimer == 29, "a handle that is not live is not written")
check((F.stats.runawayHeld or 0) == 4 and logged("runaway: 4 animal%(s%) of this copy held at 25 days home%-less") ~= nil, "counted (runawayHeld 4: the ox, the horse, the lamb, the calf) and logged")
-- a day change adds 1 between two looks: never 30
a.livestockRunawayTimer = 26; T = T + 0.3; F.runawayHold(S, T)
check(a.livestockRunawayTimer == 26, "looked at every 0.5 s: 0.3 s after the last look nothing is written")
T = T + 0.3; F.runawayHold(S, T)
check(a.livestockRunawayTimer == 25, "0.6 s after: written again")
-- the host's copy runs its own game
local h = unit(29); local SH = { role = "host", eng = obj({ unitArr = { h } }), stats = {} }
T = T + 1; F.runawayHold(SH, T)
check(h.livestockRunawayTimer == 29, "the host's timers are its game's: never written")
-- the switch
local e = unit(28); S.eng.unitArr[#S.eng.unitArr + 1] = e
F.on.runawayHold = false; T = T + 1; F.runawayHold(S, T)
check(e.livestockRunawayTimer == 28, "Coop.facts.on.runawayHold = false: nothing written")
F.on.runawayHold = nil; T = T + 1; F.runawayHold(S, T)
check(e.livestockRunawayTimer == 25, "on again: written")
-- the host heard in this world (exact mode on), then silent (exact mode released): this copy plays on alone
F.hostExact = true; e.livestockRunawayTimer = 27; T = T + 1; F.runawayHold(S, T)
check(e.livestockRunawayTimer == 25, "the host heard (exact mode on): held")
F.hostExact = nil; e.livestockRunawayTimer = 27; T = T + 1; F.runawayHold(S, T)
check(e.livestockRunawayTimer == 27 and logged("runaway: the host went silent") ~= nil, "the host heard and then silent: not held, logged (its own game runs its animals away again)")
F.t = {}; T = T + 1; F.runawayHold(S, T)
check(e.livestockRunawayTimer == 25, "a new world (its records new): held from its first tick, before the host is first heard")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
