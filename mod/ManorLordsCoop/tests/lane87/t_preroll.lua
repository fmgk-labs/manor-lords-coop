-- Lane 87 desk test (no game), round 6 after l87x (report 38): THE ORDER IN A FRIEND'S DAY-ROLL FRAME. In the frame a
-- friend's day changes the game rolls its 30-day production window, and the stats module writes the host's entries it
-- held (the day-lag hold) when it sees that change. In l87x the world module ticked before the stats module and read
-- the window rolled without them (30=41, 257=19, 30=44: counts the host never had). coop.lua now runs the stats module's
-- day check in one slot before the module loop (X.pre). This test runs coop.lua's own module section, compiled from its
-- source (from the native snapshot's frame call to "tick done"), with the real coop_x_stats.lua and 31 reader modules
-- (the other modules of l87x's friend) that read the game's 30-day count: in the roll frame every reader must read the
-- host's count, whatever its place in the order. A control run of the same section with the slot line taken out shows
-- a reader before the stats module reading the count the host never had (so this test fails if coop.lua loses the
-- slot). Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_preroll.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local logs, sentA, mod = {}, {}, nil
local function valid(o) return type(o) == "table" and not o.dead end
Coop = { modules = {},
  register = function(name, m) mod = m; Coop.modules[name] = m; return m end,
  api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sentA[#sentA + 1] = l end } }
assert(loadfile(SCRIPTS .. "coop_x_stats.lua"))()
local X = Coop.stats
check(X and type(X.pre) == "function", "the stats module loads; X.pre is there (the core's slot calls it)")
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local a = upvalue(v, name, seen); if a then return a end end
  end
end
local function setUp(fn, name, val)
  for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then return false end; if n == name then debug.setupvalue(fn, i, val); return true end end
end
local st = function(k) return X.stats[k] or 0 end

-- coop.lua's own module section (body(): the snapshot's frame call, the frame ledger's pre, the stats module's slot, the
-- module loop, the ledger's post), compiled from its source with its free names as arguments
local f = assert(io.open(SCRIPTS .. "coop.lua", "rb")); local src = f:read("*a"); f:close()
local a = src:find("[^\n]*local Nsn = rawget%(C, \"snap\"%)")
local _, b = src:find("crumb%(S, \"tick done\"%)", a or 1)
check(a ~= nil and b ~= nil, "coop.lua's module section found")
local section = src:sub(a or 1, b or 0)
local function compile(text)
  local chunk = "local C, S, clock, fresh, roleN0, kAdd, countErr, crumb, log = ...\nlocal hookMod, hookLast, hookFn\n" .. text
  local fn, err = (loadstring or load)(chunk, "=coop.lua's module section")
  assert(fn, err); return fn
end
local slotIn = section:find('rawget(C, "stats")', 1, true) ~= nil
check(slotIn, "the section holds the stats module's slot (before the module loop)")
local withSlot = compile(section)
local ctrl = {}
for line in (section .. "\n"):gmatch("([^\n]*)\n") do if not line:find('rawget(C, "stats")', 1, true) then ctrl[#ctrl + 1] = line end end
local noSlot = compile(table.concat(ctrl, "\n"))

-- this copy, a friend, and its game: one building's own production list of one good, as the native piece reads it
-- (readLogs) and writes it (HIST TRKSET, applied at the native piece's tick), and the game's 30-day count of it (lane
-- 83's read of getGoodsProducedOver: every entry whose day >= daysTotal - 30)
local S = { on = true, role = "friend", roleN = 1, worldT = 7.0, p1 = {}, eng = { TemporalComponent = { daysTotal = 399.0 } } }
local game, queue = nil, {}
local function count()
  local d = math.floor(S.eng.TemporalComponent.daysTotal); local n = 0
  for _, e in ipairs(game["59@5,5"].log[30]) do
    local day, amt = e:match("^(%-?%d+)/(%d+)$")
    if tonumber(day) >= d - 30 then n = n + tonumber(amt) end
  end
  return n
end
local P = { fn = true, dir = "", send = function(l) queue[#queue + 1] = l; return true end }
P.tick = function()
  for _, l in ipairs(queue) do
    local ad, g, i, part = l:match("^HIST TRKSET (%S+) (%d+) (%d+) (%S+)$")
    if ad then
      for _, B in pairs(game) do
        if B.a == ad then
          local L, new = B.log[tonumber(g)] or {}, {}
          for j = 1, tonumber(i) do new[j] = L[j] end
          if part ~= "-" then for x in part:gmatch("[^,]+") do new[#new + 1] = x end end
          B.log[tonumber(g)] = new
        end
      end
    end
  end
  queue = {}
end
local friendLog = upvalue(mod.tick, "friendLog")
local friendTick = upvalue(mod.tick, "friendTick")
check(friendLog ~= nil and friendTick ~= nil, "friendLog and friendTick found")
setUp(friendLog, "readLogs", function() return game end)
setUp(friendLog, "patchP", function() return P end)
setUp(friendTick, "learn", function() end)
local FL = upvalue(friendLog, "FL")
for k in pairs(FL) do FL[k] = nil end
-- the host's list: its day-399 entry grew to 4 before its own roll and was sent after its day line 400 (l87x row 1's
-- kind: 399/4 sent 20 ms after the host's day change). The host's counts: 19 before its roll, 14 after it.
FL["59@5,5"] = { [30] = { n = 3, list = { "369/5", "390/10", "399/4" } } }
X.on.log = true; X.on.logHold = true
Coop.world = { fr = {} }                                     -- the world module's day line has not come
X.hostDayY = 400; X.hostDayYW = S.worldT                     -- the host's own day line (ST Y) of this world

-- the other modules of l87x's friend, each reading the game's 30-day count in its tick; the stats module is the real one
local names = { "army", "focus", "world", "dev", "events", "visit", "snap", "session", "panels", "facts", "merch", "maint",
  "lord", "scene", "options", "values", "fields", "jobs", "people", "sites", "town", "trees", "x_town", "planwpts", "men",
  "realm", "patch", "planmove", "frames", "ui", "join" }
local reads = {}
local M = { stats = mod }
for _, n in ipairs(names) do M[n] = { tick = function() reads[#reads + 1] = { name = n, v = count() } end } end
Coop.modules = M
local before = 0
do local i = 0; for n in pairs(M) do i = i + 1; if n == "stats" then before = i - 1 end end end
check(before >= 1, "in this table's order " .. before .. " reader(s) tick before the stats module (the case l87x met)")

-- one roll frame: the hold set up at day 399 (frame A), then the game's day changes and the section runs once
local function rollFrame(fn)
  game = { ["59@5,5"] = { a = "A5", log = { [30] = { "369/5", "390/10", "399/3" } } } }; queue = {}
  X.logHold = {}; X.logHoldDone = {}; X.logHoldDoneHost = {}; X.holdWorld = S.worldT
  X.flogT = nil; X.fdirty = nil; X.fdirtyT = nil; X.rollNow = nil; X.lastDT = 399
  S.eng.TemporalComponent.daysTotal = 399.0
  T = T + 1; friendLog(S, T)
  local held = X.logHold["59@5,5"] ~= nil and game["59@5,5"].log[30][3] == "399/3" and count() == 18
  S.eng.TemporalComponent.daysTotal = 400.0                  -- the game's day change: its window rolls in this frame
  T = T + 0.1; reads = {}
  local errs = {}
  fn(Coop, S, T, false, S.roleN, function() end, function(_, where, e) errs[#errs + 1] = where .. ": " .. tostring(e) end,
     function() end, function() end)
  local v13, v14, other = 0, 0, 0
  for _, r in ipairs(reads) do if r.v == 13 then v13 = v13 + 1 elseif r.v == 14 then v14 = v14 + 1 else other = other + 1 end end
  return held, v13, v14, other, errs
end

print("[1. the roll frame with coop.lua's section as it is (the slot runs first)]")
local p0, r0 = st("l_preRoll"), st("l_rollPass")
local held, v13, v14, other, errs = rollFrame(withSlot)
check(held, "frame A, this copy at day 399, the host's day line 400: the host's old-day entry held; the count 18 (a count the host had)")
check(#reads == #names, "every reader ticked once (" .. #reads .. ")")
check(v14 == #names and v13 == 0 and other == 0, "EVERY READER READ 14, the host's count after its roll (" .. v14 .. " read 14, " .. v13 .. " read 13, the count the host never had)")
check(st("l_preRoll") == p0 + 1 and st("l_rollPass") == r0 + 1, "the held entry written by the slot's roll pass (l_preRoll and l_rollPass once each)")
check(X.logHold["59@5,5"] == nil and game["59@5,5"].log[30][3] == "399/4", "the hold ended; this copy's list is the host's")
check(#errs == 0, "no error counted by the section (" .. tostring(errs[1]) .. ")")

print("[2. the control: the same frame with the slot line taken out (the order l87x had)]")
local p1 = st("l_preRoll")
held, v13, v14, other, errs = rollFrame(noSlot)
check(held, "frame A as before: held, the count 18")
check(v13 == before and v13 >= 1, "without the slot the " .. before .. " reader(s) before the stats module read 13, the count the host never had (" .. v13 .. ")")
check(v14 == #names - before, "the readers after the stats module read 14: its own tick wrote the entry there (" .. v14 .. ")")
check(st("l_preRoll") == p1, "no slot, no roll pass from it")

print("[3. the slot on a host: its day line ST Y sent first in the frame, once]")
do
  local SH = { on = true, role = "host", roleN = 1, worldT = 3.0, p1 = {}, eng = { TemporalComponent = { daysTotal = 400.0 } } }
  X.lastDT = 400; SH.eng.TemporalComponent.daysTotal = 401.0; sentA = {}
  local order = {}
  local MH = { stats = { tick = function(S2, c) local n0 = #sentA; mod.tick(S2, c); order[#order + 1] = "stats sent " .. (#sentA - n0) end } }
  for _, n in ipairs(names) do MH[n] = { tick = function() order[#order + 1] = n .. " saw " .. #sentA end } end
  Coop.modules = MH
  T = T + 1; withSlot(Coop, SH, T, false, SH.roleN, function() end, function() end, function() end, function() end)
  local ys = 0; for _, l in ipairs(sentA) do if l == "ST Y 401" then ys = ys + 1 end end
  local firstSaw = true; for _, o in ipairs(order) do if o:find(" saw 0", 1, true) then firstSaw = false end end
  check(ys == 1 and sentA[1] == "ST Y 401", "ST Y 401 sent once, as the frame's first line (" .. tostring(sentA[1]) .. ")")
  check(firstSaw, "every module of the frame ticked after it")
  Coop.modules = M
end

print("[4. no day change, or the hold off: the slot writes nothing]")
do
  game = { ["59@5,5"] = { a = "A5", log = { [30] = { "369/5", "390/10", "399/3" } } } }; queue = {}
  X.logHold = { ["59@5,5"] = { [30] = T } }; X.rollNow = nil; X.lastDT = 400; S.eng.TemporalComponent.daysTotal = 400.0
  local p2 = st("l_preRoll")
  T = T + 0.1; X.pre(S, T)
  check(st("l_preRoll") == p2 and game["59@5,5"].log[30][3] == "399/3", "the same day: no roll pass, nothing written")
  X.on.logHold = false; X.lastDT = 399
  T = T + 0.1; X.pre(S, T)
  check(st("l_preRoll") == p2 and game["59@5,5"].log[30][3] == "399/3", "on.logHold off: the day change seen, no roll pass from the slot")
  X.on.logHold = true; X.logHold = {}; X.rollNow = nil
end

print("[5. friendTick's guards hold the slot back too (the core holding, a world's first 5 s, the no-write switch)]")
local function guardCase(what, set, unset)
  game = { ["59@5,5"] = { a = "A5", log = { [30] = { "369/5", "390/10", "399/3" } } } }; queue = {}
  X.logHold = { ["59@5,5"] = { [30] = T } }; X.holdWorld = S.worldT; X.rollNow = nil; X.lastDT = 399
  S.eng.TemporalComponent.daysTotal = 400.0
  set()
  local p, w = st("l_preRoll"), st("l_preWait")
  T = T + 0.1; X.pre(S, T)
  local ok = st("l_preRoll") == p and st("l_preWait") == w + 1 and X.rollNow == true and game["59@5,5"].log[30][3] == "399/3"
  unset()
  check(ok, what .. ": the slot writes nothing and leaves the roll to the tick (rollNow kept, l_preWait)")
end
guardCase("the core holding (a join or a reload)", function() Coop.hold = true end, function() Coop.hold = nil end)
local wt0 = S.worldT
guardCase("a world's first 5 s", function() S.worldT = T - 2 end, function() S.worldT = wt0 end)
guardCase("the no-write switch", function() X.noWrite = true end, function() X.noWrite = nil end)
X.logHold = {}; X.rollNow = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
