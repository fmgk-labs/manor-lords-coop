-- Lane 89 (round 20) desk test (no game): THE FRIEND'S MONTH COUNT AT THE JOIN (coop_world.lua monthsWant, holdMonthsNow,
-- W.timersNow; coop_join.lua beginOne; switch Coop.world.cfg.monthsAtJoin).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_monthjoin.lua [coop_world.lua] [coop_join.lua]
-- l89ar (pinned check, FAIL by this one reading): wx TIME monthsTotal on the friend's first day 293: friend 12, host 11,
-- "foreign". Run c1 (per-frame reads on both copies): the friend had 12 in its first tick after loading the host's join
-- save, on its own day 292; the host's W T line (11, read on its day 293) was there in that tick; the count was written
-- only when the friend's own day was 293 and the once-a-second hold came: 4.2 s after the attach.
-- The file before the change (git show 3329148be:mod/ManorLordsCoop/Scripts/coop_world.lua) fails checks 1, 2, 3, 5b (its last), 7, 8.
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_world.lua"
local JOIN = ARG2 or "mod/ManorLordsCoop/Scripts/coop_join.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T0 = 100.0; os.clock = function() return T0 end
local logs, sent = {}, {}
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and not o.dead end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
_G.FName = function(s) return s end
local ok, err = pcall(function() assert(loadfile(FILE))() end)
check(ok and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(err) .. ")")
local W = C.world
-- the calendar as runs c1 and f1 read it on the host: day 293 is the 20th, 305 a 1st (the count 11 -> 12), 335 a 31st,
-- 336 a 1st (12 -> 13). The W T line: raid, raid, camp, director, the count, the day, the day of the month.
local function world(role, day, months)
  local S = { stats = {}, role = role, worlds = 1 }
  local Tc = { monthsTotal = months, daysUntilNextRaid = 50, daysSinceLastRaid = 3, lastBanditCampSpawnedDay = 100 }
  Tc.dayOfTheMonth = 19
  S.eng = { TemporalComponent = Tc, day = day }
  function S.eng:getDaysTotal() return self.day end
  return S, Tc
end
local function words(line) local w = { "9", "0" }; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local function apply(S, line) local okA, e = pcall(W.apply, S, words(line)); if not okA then print("    (apply: " .. tostring(e) .. ")") end end
-- the once-a-second hold with only the month item on (the others need more of the game than this test makes up)
local function holdTick(S)
  local keep = {}
  for k, v in pairs(W.on) do keep[k] = v end
  for k in pairs(keep) do if k ~= "holdMonths" then W.on[k] = false end end
  local okH, e = pcall(W.holdsNow, S)
  for k, v in pairs(keep) do if k ~= "holdMonths" then W.on[k] = v end end
  if not okH then print("    (hold: " .. tostring(e) .. ")") end
end

-- 1. l89ar / c1: the friend a day behind the host after its load, the host's line of the next day, the same month
local S, Tc = world("friend", 292, 12)
apply(S, "W T 50 3 100 - 11 293 20")
check(Tc.monthsTotal == 11, "1. friend on day 292 with 12, the host's line 11 of day 293 (one month): written when the line is read (" .. tostring(Tc.monthsTotal) .. ")")
check(W.on.holdMonths == true, "1. ... and the item stays on")

-- 2. a month began between this copy's day and the line's: one less than the line's count
S, Tc = world("friend", 304, 12)
apply(S, "W T 50 3 100 - 12 305 1")
check(Tc.monthsTotal == 11, "2. friend on day 304 with 12, the host's line 12 of day 305 (the month's first day): 11 written (" .. tostring(Tc.monthsTotal) .. ")")
Tc.monthsTotal = 11; S.eng.day = 303
apply(S, "W T 50 3 100 - 12 306 2")
check(Tc.monthsTotal == 11, "2. ... a right 11 on day 303 under the line 12 of day 306 is left alone (" .. tostring(Tc.monthsTotal) .. ")")

-- 3. the same day: written when the line is read, not a second later
S, Tc = world("friend", 293, 12)
apply(S, "W T 50 3 100 - 11 293 20")
check(Tc.monthsTotal == 11, "3. friend on day 293 with 12, the host's line 11 of day 293: written when the line is read (" .. tostring(Tc.monthsTotal) .. ")")

-- 4. a line of an EARLIER day (this copy ahead of it): never used, at the line or at the hold
S, Tc = world("friend", 305, 13)
apply(S, "W T 50 3 100 - 11 304 31"); holdTick(S)
check(Tc.monthsTotal == 13, "4. friend on day 305, the host's line of day 304: nothing written (" .. tostring(Tc.monthsTotal) .. ")")

-- 5. a line more than 20 days ahead, or a calendar that cannot be read: nothing written, nothing switched off
S, Tc = world("friend", 292, 12)
apply(S, "W T 50 3 100 - 12 313 9"); holdTick(S)
check(Tc.monthsTotal == 12, "5. the host's line 21 days ahead: nothing written (" .. tostring(Tc.monthsTotal) .. ")")
apply(S, "W T 50 3 100 - 11 293"); holdTick(S)
check(Tc.monthsTotal == 12 and W.on.holdMonths == true, "5. a line without the day of the month (a host before this change), a day ahead: nothing written, the item stays on (" .. tostring(Tc.monthsTotal) .. ", " .. tostring(W.on.holdMonths) .. ")")
S.eng.day = 293; holdTick(S)
check(Tc.monthsTotal == 11, "5. ... on its own day the hold writes it as before (" .. tostring(Tc.monthsTotal) .. ")")
-- 5b. run f1's two wrong writes (the first build asked the game's getMonthFromDay, whose months are not the calendar's)
S, Tc = world("friend", 334, 12)
apply(S, "W T 50 3 100 - 12 335 31")
check(Tc.monthsTotal == 12, "5b. friend on day 334 with 12, the host's line 12 of day 335, a 31st: left at 12 (" .. tostring(Tc.monthsTotal) .. ")")
S.eng.day = 335
apply(S, "W T 50 3 100 - 13 336 1")
check(Tc.monthsTotal == 12, "5b. friend on day 335 with 12, the host's line 13 of day 336, a 1st: left at 12 (" .. tostring(Tc.monthsTotal) .. ")")
S.eng.day = 336
apply(S, "W T 50 3 100 - 13 336 1")
check(Tc.monthsTotal == 13, "5b. ... 13 on its own day 336 (" .. tostring(Tc.monthsTotal) .. ")")

-- 6. the switch off (Coop.world.cfg.monthsAtJoin = false): as before: the same day only, at the hold only
W.cfg.monthsAtJoin = false
S, Tc = world("friend", 292, 12)
apply(S, "W T 50 3 100 - 11 293 20"); holdTick(S)
check(Tc.monthsTotal == 12, "6. switch off: friend on day 292, the line of day 293: nothing written at the line or the hold (" .. tostring(Tc.monthsTotal) .. ")")
S.eng.day = 293
apply(S, "W T 50 3 100 - 11 293 20")
local atLine = Tc.monthsTotal; holdTick(S)
check(atLine == 12 and Tc.monthsTotal == 11, "6. switch off: on day 293 not at the line (" .. tostring(atLine) .. "), at the hold (" .. tostring(Tc.monthsTotal) .. ")")
local Sh = world("host", 292, 11)
pcall(W.prepare, Sh); sent = {}
local r = W.timersNow and W.timersNow()
check(#sent == 0 and not r, "6. switch off: the host sends no line at its join save (" .. #sent .. ")")
W.cfg.monthsAtJoin = nil

-- 7. the host's line behind its join save's mark
Sh = world("host", 292, 11)
pcall(W.prepare, Sh); sent = {}
r = W.timersNow and W.timersNow()
check(r == true and #sent == 1 and sent[1] == "W T 50 3 100 - 11 292 19", "7. W.timersNow on the host: one timers line with its count, day and day of the month (" .. tostring(sent[1]) .. ")")
S = world("friend", 292, 12)
pcall(W.prepare, S); sent = {}
r = W.timersNow and W.timersNow()
check(#sent == 0, "7. ... a friend sends none (" .. #sent .. ")")

-- 8. coop_join.lua: the line is sent right behind the save call that follows the mark (the loading friend reads on from the mark)
local f = io.open(JOIN, "r"); local src = f and f:read("*a") or ""; if f then f:close() end
local a = src:find('A.send("J MARK " .. id)', 1, true)
local b = a and src:find("requestSaveFile(name, name)", a, true)
local c = b and src:find("C.world.timersNow", b, true)
check(a and b and c and (c - a) < 700, "8. coop_join.lua: J MARK, the save, then C.world.timersNow (" .. tostring(a and b and c and (c - a)) .. " characters after the mark)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
