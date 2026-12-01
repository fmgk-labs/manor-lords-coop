-- Lane 89 desk test (no game), round 10, item 3 (pt made: l89r days 404, 424/425, 440/441; l89o day 439): THE HOST'S
-- ENTRIES OF ITS DAY CHANGE GO OUT IN THAT FRAME, AND A FRIEND'S ROLL WRITES THE LINES THAT CAME SINCE ITS LAST PASS
-- (coop_x_stats.lua X.pre, dayStep, friendLog's roll pass; switch Coop.stats.cfg.logDayRead). On lane 87's t_preroll.lua:
-- coop.lua's own module section with the real stats module and 31 reader modules of the game's 30-day count.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_dayread.lua [<folder of coop_x_stats.lua>]
local SCRIPTS = ARG1 or (HERE .. "../../Scripts/")
if SCRIPTS:sub(-1) ~= "/" and SCRIPTS:sub(-1) ~= "\\" then SCRIPTS = SCRIPTS .. "/" end
local CORE = HERE .. "../../Scripts/"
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
local f = assert(io.open(CORE .. "coop.lua", "rb")); local src = f:read("*a"); f:close()
local a = src:find("[^\n]*local Nsn = rawget%(C, \"snap\"%)")
local _, b = src:find("crumb%(S, \"tick done\"%)", a or 1)
local section = src:sub(a or 1, b or 0)
local chunk = "local C, S, clock, fresh, roleN0, kAdd, countErr, crumb, log = ...\nlocal hookMod, hookLast, hookFn\n" .. section
local withSlot = assert((loadstring or load)(chunk, "=coop.lua's module section"))
local cfg = upvalue(mod.tick, "cfg") or X.cfg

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
local hostLog = X.hostLog
check(friendLog ~= nil and friendTick ~= nil and hostLog ~= nil, "friendLog, friendTick and hostLog found")
setUp(friendLog, "readLogs", function() return game end)
setUp(friendLog, "patchP", function() return P end)
setUp(friendTick, "learn", function() end)
setUp(X.pre, "learn", function() end)
local FL = upvalue(friendLog, "FL")
X.on.log = true; X.on.logHold = true
Coop.world = { fr = {} }
local names = { "army", "focus", "world", "dev", "events", "visit", "snap", "session", "panels", "facts", "merch", "maint",
  "lord", "scene", "options", "values", "fields", "jobs", "people", "sites", "town", "trees", "x_town", "planwpts", "men",
  "realm", "patch", "planmove", "frames", "ui", "join" }
local reads = {}
local M = { stats = mod }
for _, n in ipairs(names) do M[n] = { tick = function() reads[#reads + 1] = { name = n, v = count() } end } end
Coop.modules = M
local before = 0
do local i = 0; for n in pairs(M) do i = i + 1; if n == "stats" then before = i - 1 end end end

-- the host's day-400 entry (made at its day change) came AFTER this copy's last pass and before its own roll: a host
-- line received (FL), the building dirty, nothing held yet. The host's counts: 18 before its roll, 15 after it (369/5
-- left the window, 400/2 came); this copy rolled without the entry: 13, a count the host never had.
local function rollFrame(dayRead)
  cfg.logDayRead = dayRead
  for k in pairs(FL) do FL[k] = nil end
  FL["59@5,5"] = { [30] = { n = 4, list = { "369/5", "390/10", "399/3", "400/2" } } }
  game = { ["59@5,5"] = { a = "A5", log = { [30] = { "369/5", "390/10", "399/3" } } } }; queue = {}
  X.logHold = {}; X.logHoldDone = {}; X.logHoldDoneHost = {}; X.holdWorld = S.worldT
  X.flogT = T; X.fdirty = { ["59@5,5"] = true }; X.fdirtyT = T; X.rollNow = nil; X.lastDT = 399
  X.hostDayY = 400; X.hostDayYW = S.worldT
  S.eng.TemporalComponent.daysTotal = 400.0                  -- the game's day change: its window rolls in this frame
  T = T + 0.1; reads = {}
  withSlot(Coop, S, T, false, S.roleN, function() end, function() end, function() end, function() end)
  local v13, v15, other = 0, 0, 0
  for _, r in ipairs(reads) do if r.v == 13 then v13 = v13 + 1 elseif r.v == 15 then v15 = v15 + 1 else other = other + 1 end end
  return v13, v15, other
end
print("[1. a friend's roll with the host's day-change entry come since its last pass]")
local d0 = st("l_rollDirty")
local v13, v15, other = rollFrame(nil)
check(#reads == #names and v15 == #names and v13 == 0 and other == 0, "EVERY READER READ 15, the host's count after its roll (" .. v15 .. " read 15, " .. v13 .. " read 13)")
check(st("l_rollDirty") == d0 + 1 and game["59@5,5"].log[30][4] == "400/2", "written by the slot's roll pass (l_rollDirty)")
print("[2. the control: cfg.logDayRead = false (as before)]")
v13, v15, other = rollFrame(false)
check(before >= 1 and v13 >= before, "readers read 13, the count the host never had (" .. v13 .. " of " .. #names .. "; the " .. before .. " before the stats module among them; its own write waits for the next pass)")
cfg.logDayRead = nil

print("[3. the host: its log read in the frame its day changes, after its day line]")
local HL = upvalue(hostLog, "HL")
local hgame
setUp(hostLog, "readLogs", function() return hgame end)
local function hostFrame(dayRead)
  cfg.logDayRead = dayRead
  for k in pairs(HL) do HL[k] = nil end
  HL["59@5,5"] = { [30] = { "369/5", "390/10", "399/3" } }                 -- what it sent before
  hgame = { ["59@5,5"] = { a = "A5", log = { [30] = { "369/5", "390/10", "399/3", "400/2" } } } }   -- the day change's entry
  X.HS.logT = T                                               -- its last read was just now (the 0.5 s pace would wait)
  local SH = { on = true, role = "host", roleN = 1, worldT = 3.0, p1 = {}, eng = { TemporalComponent = { daysTotal = 401.0 } } }
  X.lastDT = 400; sentA = {}
  T = T + 0.05; X.pre(SH, T)
  local y, l
  for i, x in ipairs(sentA) do if x == "ST Y 401" then y = y or i end; if x:find("^ST L 59@5,5 30 4 ") then l = l or i end end
  return y, l
end
local y, l = hostFrame(nil)
check(y ~= nil and l ~= nil and y < l, "ST Y 401 then the day change's entry (ST L ... 4 ...) in the same frame (" .. tostring(sentA[1]) .. " | " .. tostring(sentA[2]) .. ")")
y, l = hostFrame(false)
check(y ~= nil and l == nil, "cfg.logDayRead = false: the day line alone; the entry waits for the host's next read (as before)")
cfg.logDayRead = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
