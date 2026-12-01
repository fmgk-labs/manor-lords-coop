-- Lane 87 desk test (no game), round 6 of 2026-11-22 (report 36 A): THE DAY-LAG HOLD of coop_x_stats.lua. A copy's
-- 30-day production window counts every entry whose day >= its own daysTotal - 30 (lane 83's read of 4bc6c33), and a
-- friend's day changes 0.6 to 1.0 s after the host's: a host entry of the new day written before this copy's own day
-- change showed a count the host never had (l87q 89@8993,-8138: 216=25,257=26). The friend holds such entries (at the
-- write only), writes them at its own day change in that tick, or after cfg.logHoldMax s; a hold never shortens its
-- own list. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_loghold.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local logs, mod = {}, nil
local function valid(o) return type(o) == "table" and not o.dead end
Coop = { modules = {},
  register = function(name, m) mod = m; Coop.modules[name] = m; return m end,
  api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
local r = assert(loadfile(SCRIPTS .. "coop_x_stats.lua"))()
local X = Coop.stats
check(X and X.logCut ~= nil, "the module loads, logCut there")
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v, i, fn end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local a, b, c = upvalue(v, name, seen); if a then return a, b, c end end
  end
end
local function setUp(fn, name, val)
  for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then return false end; if n == name then debug.setupvalue(fn, i, val); return true end end
end
local st = function(k) return X.stats[k] or 0 end

print("[1. logCut: nothing past this copy's day: the host's list whole]")
X.logHold = {}; X.logHoldDone = {}
local L = { "350/2", "355/1", "357/3" }
local w, held = X.logCut("89@1,1", 257, L, 357, T)
check(#w == 3 and not held and next(X.logHold) == nil, "all due: written whole, nothing held")

print("[2. an entry of the host's new day, this copy one day behind: held]")
L = { "350/2", "355/1", "357/3", "358/1" }
local h0 = st("l_hold")
w, held = X.logCut("89@1,1", 257, L, 357, T)
check(held and #w == 3 and w[3] == "357/3" and st("l_hold") == h0 + 1, "the day-358 entry held (3 of 4 written)")
T = T + 1.0
w, held = X.logCut("89@1,1", 257, L, 357, T)
check(held and #w == 3 and st("l_hold") == h0 + 1, "1 s later: still held, counted once")

print("[3. this copy's day changes: the held entry written, the hold ends]")
local r0 = st("l_holdRoll")
w, held = X.logCut("89@1,1", 257, L, 358, T)
check(not held and #w == 4 and st("l_holdRoll") == r0 + 1 and X.logHold["89@1,1"] == nil, "at its own day 358: written whole (l_holdRoll)")

print("[4. the limit: a day that does not come here is written after logHoldMax s and never held again]")
L = { "358/1", "359/2" }
w, held = X.logCut("18@2,2", 17, L, 358, T)
check(held and #w == 1, "day 359 held")
T = T + (X.cfg.logHoldMax or 3.0)
local e0 = st("l_holdExpired")
w, held = X.logCut("18@2,2", 17, L, 358, T)
check(not held and #w == 2 and st("l_holdExpired") == e0 + 1 and X.logHoldDone[359], "after logHoldMax: written, day 359 marked done")
w, held = X.logCut("8@3,3", 16, { "359/1" }, 358, T)
check(not held and #w == 1, "another building's entry of day 359: not held again (no flapping)")
local said = false; for _, l in ipairs(logs) do if l:find("held", 1, true) and l:find("18@2,2", 1, true) then said = true end end
check(said, "the limit logged")

print("[5. the switch off: the code before]")
X.on.logHold = false
w, held = X.logCut("89@4,4", 257, { "360/1" }, 359, T)
check(not held and #w == 1, "logHold off: nothing held")
X.on.logHold = true

print("[6. friendLog: the cut written, a hold never shortens this copy's own list, the roll writes in its tick]")
local friendLog = upvalue(mod.tick, "friendLog")
check(friendLog ~= nil, "friendLog found")
if friendLog then
  X.logHold = {}; X.logHoldDone = {}
  local sent = {}
  local mine = { ["89@1,1"] = { a = "A1", log = { [257] = { "350/2", "355/1" } } } }
  setUp(friendLog, "readLogs", function() return mine end)
  setUp(friendLog, "patchP", function() return { send = function(l) sent[#sent + 1] = l end, tick = function() end } end)
  local FL = upvalue(friendLog, "FL")
  for k in pairs(FL) do FL[k] = nil end
  FL["89@1,1"] = { [257] = { n = 4, list = { "350/2", "355/1", "357/3", "358/1" } } }
  local S = { eng = { TemporalComponent = { daysTotal = 357.0 } } }
  X.flogT = nil; X.fdirty = nil; X.fdirtyT = nil; X.on.log = true
  T = T + 5; friendLog(S, T)
  check(#sent == 1 and sent[1] == "HIST TRKSET A1 257 2 357/3", "this copy at day 357: the host's 357 entry written, 358 held (" .. tostring(sent[1]) .. ")")
  check(X.fdirty and X.fdirty["89@1,1"], "the held building looked at again in the next 0.25 s pass")
  -- this copy's own list already has the held day's entry (written before): never shortened by the hold
  mine["89@1,1"].log[257] = { "350/2", "355/1", "357/3", "358/1" }
  sent = {}; T = T + 0.3; friendLog(S, T)
  check(#sent == 0, "its own list longer than the cut, the same before it: nothing written (" .. tostring(sent[1]) .. ")")
  -- the roll: this copy's day changes; the stats tick sets rollNow and the held building is written in that pass
  mine["89@1,1"].log[257] = { "350/2", "355/1", "357/3" }
  X.logHold = { ["89@1,1"] = { [257] = T } }
  S.eng.TemporalComponent.daysTotal = 358.0
  X.rollNow = true; X.flogT = T; X.fdirtyT = T; X.fdirty = nil; sent = {}
  local p0 = st("l_rollPass")
  friendLog(S, T + 0.01)
  check(#sent == 1 and sent[1] == "HIST TRKSET A1 257 3 358/1" and st("l_rollPass") == p0 + 1, "the roll's pass, in its tick (no throttle): 358 written (" .. tostring(sent[1]) .. ")")
  check(X.logHold["89@1,1"] == nil, "the hold ended")
end

print("[7. a building gone (ST GONE, or missing here for cfg.missDrop s): its hold dropped with its other values]")
X.logHold["89@9,9"] = { [257] = T }; X.logHold["89@8,8"] = { [257] = T }
X.dropKey("89@9,9")
check(X.logHold["89@9,9"] == nil and X.logHold["89@8,8"] ~= nil, "X.dropKey drops that building's hold only")
X.logHold["89@8,8"] = nil

print("[8. report 36 H: the host's day line past this copy's day: nothing new written, an entry of this copy's day too]")
X.logHold = {}; X.logHoldDone = {}; X.logHoldDoneHost = {}
local m8 = { "350/2", "357/3" }
L = { "350/2", "357/3", "357/1" }                                      -- the host made it on day 357, sent after its day line 358
local h1 = st("l_holdHost")
w, held = X.logCut("59@5,5", 30, L, 357, T, m8, 358)
check(held and #w == 2 and st("l_holdHost") == h1 + 1, "host day 358, this copy 357: the day-357 entry held (" .. #w .. " written)")
w, held = X.logCut("59@5,5", 30, L, 357, T, m8, nil)
check(not held and #w == 3, "no host day line (a new world): written at once, as before (the hold ends)")
w, held = X.logCut("59@5,5", 30, L, 357, T, m8, 358)
check(held and #w == 2, "the day line again: held again")
w, held = X.logCut("59@5,5", 30, L, 358, T + 0.5, m8, 358)
check(not held and #w == 3 and X.logHold["59@5,5"] == nil, "this copy's own day change: written whole, the hold ended")
w, held = X.logCut("59@5,5", 30, L, 357, T, L, 358)
check(not held and #w == 3, "nothing new (this copy's list the host's): nothing held")
-- the limit: written anyway, that host day never held again by this rule
local e8 = st("l_holdExpired")
w, held = X.logCut("59@6,6", 30, L, 357, T, m8, 358)
check(held, "held")
w, held = X.logCut("59@6,6", 30, L, 357, T + (X.cfg.logHoldMax or 3.0), m8, 358)
check(not held and #w == 3 and st("l_holdExpired") == e8 + 1 and X.logHoldDoneHost[358] and not X.logHoldDone[357], "after logHoldMax: written, host day 358 done (this copy's day 357 not marked)")
w, held = X.logCut("59@7,7", 30, L, 357, T + 3.5, m8, 358)
check(not held and #w == 3, "another building at host day 358: not held again (no flapping)")
w, held = X.logCut("59@7,7", 30, { "350/2", "357/3", "359/1" }, 357, T + 3.5, m8, 359)
check(held and #w == 2, "host day 359 (not done): held again")
X.logHold = {}; X.logHoldDoneHost = {}
-- friendLog: the host's day line read from the world module, the entry held, then written in the roll's pass
if friendLog then
  local sent = {}
  local mine = { ["59@5,5"] = { a = "A5", log = { [30] = { "350/2", "357/3" } } } }
  setUp(friendLog, "readLogs", function() return mine end)
  setUp(friendLog, "patchP", function() return { send = function(l) sent[#sent + 1] = l end, tick = function() end } end)
  local FL = upvalue(friendLog, "FL")
  for k in pairs(FL) do FL[k] = nil end
  FL["59@5,5"] = { [30] = { n = 3, list = { "350/2", "357/3", "357/1" } } }
  Coop.world = { fr = { hostDay = 358 } }
  local S = { eng = { TemporalComponent = { daysTotal = 357.4 } } }
  X.flogT = nil; X.fdirty = nil; X.fdirtyT = nil; X.rollNow = nil
  T = T + 10; friendLog(S, T)
  check(#sent == 0 and X.logHold["59@5,5"] ~= nil, "friendLog: the host's day line 358, this copy 357: the day-357 entry not written")
  S.eng.TemporalComponent.daysTotal = 358.0; X.rollNow = true; sent = {}
  friendLog(S, T + 0.01)
  check(#sent == 1 and sent[1] == "HIST TRKSET A5 30 2 357/1", "this copy's day change: written in the roll's pass (" .. tostring(sent[1]) .. ")")
  -- a new world: the world module's day line gone (nil): the old behaviour
  Coop.world = { fr = {} }; mine["59@5,5"].log[30] = { "350/2", "357/3" }; S.eng.TemporalComponent.daysTotal = 357.0; X.logHold = {}; sent = {}
  T = T + 2; friendLog(S, T)
  check(#sent == 1 and sent[1] == "HIST TRKSET A5 30 2 357/1", "no day line: written at once (" .. tostring(sent[1]) .. ")")
  Coop.world = nil
end

print("[9. report 36 J: the host's own day line (ST Y): sent at its day change, kept by the friend for its world]")
do
  local sentA = {}
  Coop.api.send = function(l) sentA[#sentA + 1] = l end
  local SH = { role = "host", worldT = 1.0, eng = { TemporalComponent = { daysTotal = 399.0 } }, p1 = {} }
  X.lastDT = 399; SH.eng.TemporalComponent.daysTotal = 400.0
  pcall(mod.tick, SH, T)
  local got; for _, l in ipairs(sentA) do if l == "ST Y 400" then got = true end end
  check(got, "the host's tick at its day change sends ST Y 400")
  sentA = {}; pcall(mod.tick, SH, T + 0.1)
  got = false; for _, l in ipairs(sentA) do if l:find("^ST Y") then got = true end end
  check(not got, "no day change: no day line")
  Coop.api.send = function() end
  X.lastDT = nil
  -- the friend keeps the line for its world, and friendLog holds by it
  local SF = { role = "friend", worldT = 7.0, eng = { TemporalComponent = { daysTotal = 357.0 } } }
  mod.onMessage(SF, "host", "ST", { "1", "2", "ST", "Y", "358" })
  check(X.hostDayY == 358 and X.hostDayYW == 7.0, "the friend keeps the host's day line 358 for this world")
  if friendLog then
    local sent = {}
    local mine = { ["59@5,5"] = { a = "A5", log = { [30] = { "350/2", "357/3" } } } }
    setUp(friendLog, "readLogs", function() return mine end)
    setUp(friendLog, "patchP", function() return { send = function(l) sent[#sent + 1] = l end, tick = function() end } end)
    local FL = upvalue(friendLog, "FL")
    for k in pairs(FL) do FL[k] = nil end
    FL["59@5,5"] = { [30] = { n = 3, list = { "350/2", "357/3", "357/1" } } }
    Coop.world = { fr = {} }                                          -- the world module's day line not come yet
    X.logHold = {}; X.logHoldDoneHost = {}; X.flogT = nil; X.fdirty = nil; X.fdirtyT = nil; X.rollNow = nil
    T = T + 10; friendLog(SF, T)
    check(#sent == 0 and X.logHold["59@5,5"] ~= nil, "ST Y 358 alone (no W D yet): the day-357 entry held")
    -- another world: the line is not this world's, so the entry is written at once
    local SF2 = { role = "friend", worldT = 9.0, eng = { TemporalComponent = { daysTotal = 357.0 } } }
    X.logHoldDoneHost[358] = true; X.logHoldDone[360] = true; sent = {}; T = T + 2; friendLog(SF2, T)
    check(#sent == 1 and sent[1] == "HIST TRKSET A5 30 2 357/1", "a new world: the old line not used, written at once (" .. tostring(sent[1]) .. ")")
    check(next(X.logHold) == nil and X.logHoldDoneHost[358] == nil and X.logHoldDone[360] == nil, "a new world: the holds and the done days of the old one dropped")
    Coop.world = nil
  end
  X.hostDayY = nil; X.hostDayYW = nil
end

print("[10. report 36 K: the later of the two day lines (the world module's W D, the stats module's ST Y of this world)]")
if friendLog then
  local sent = {}
  local mine = { ["59@5,5"] = { a = "A5", log = { [30] = { "350/2", "357/3" } } } }
  setUp(friendLog, "readLogs", function() return mine end)
  setUp(friendLog, "patchP", function() return { send = function(l) sent[#sent + 1] = l end, tick = function() end } end)
  local FL = upvalue(friendLog, "FL")
  for k in pairs(FL) do FL[k] = nil end
  FL["59@5,5"] = { [30] = { n = 3, list = { "350/2", "357/3", "357/1" } } }   -- an entry of day 357 sent after a day line
  local SF = { role = "friend", worldT = 11.0, eng = { TemporalComponent = { daysTotal = 357.0 } } }
  local function pass10(wd, y, yw, done)
    Coop.world = { fr = { hostDay = wd } }; X.hostDayY = y; X.hostDayYW = yw
    X.holdWorld = SF.worldT; X.logHold = {}; X.logHoldDone = {}; X.logHoldDoneHost = done or {}
    X.flogT = nil; X.fdirty = nil; X.fdirtyT = nil; X.rollNow = nil; sent = {}
    T = T + 1; friendLog(SF, T)
  end
  -- each case tells the right line from a wrong one: W D alone would write in 10a, ST Y alone would write in 10b
  pass10(357, 358, 11.0)
  check(#sent == 0 and X.logHold["59@5,5"] ~= nil, "W D 357 (this copy's day), ST Y 358: held by the later line, ST Y")
  pass10(359, 358, 11.0, { [358] = true })
  check(#sent == 0 and X.logHold["59@5,5"] ~= nil, "W D 359, ST Y 358 (host day 358 done): held by the later line, W D 359")
  pass10(357, 358, 10.0)
  check(#sent == 1 and sent[1] == "HIST TRKSET A5 30 2 357/1", "ST Y of another world, W D 357: not used, written at once (" .. tostring(sent[1]) .. ")")
  Coop.world = nil; X.hostDayY = nil; X.hostDayYW = nil; X.logHold = {}; X.logHoldDoneHost = {}
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
