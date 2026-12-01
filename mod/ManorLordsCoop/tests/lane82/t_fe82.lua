-- Desk test (lane 82, task 82r; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_r.txt): FLEEEND's Lua side.
-- A friend sends the native piece the squads the host's last full list held; the native piece holds this copy's own
-- ends of a fleeing squad only for those. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_fe82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given); the native piece is the test's own (its commands kept, its status
-- given). Every case fails with rel-0.2.9 1d58cef7's coop.lua (no feTick).
--   1 the table: squads of the host's last full list; a squad the list dropped is out; sorted
--   2 no table before the world's third full list, and none when the last full list is 1 s old (the link is down)
--   3 the driver: nothing in the first 2 s of a world; then ON once and SET; SET again on a change at once and
--     unchanged every 0.5 s
--   4 the switch: "watch" sends WATCH; false sends OFF; a load (C.hold) sends OFF
--   5 a native piece with no FLEEEND line (older): nothing sent; "unavailable": nothing sent, said once
--   6 the squads the native piece holds are said once each in the log, with the host's number
--   7 over 256 squads: the first 256, a FAULT line
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or rawget(_G, "ARG1")
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
local coopFile = (arg and arg[2]) or rawget(_G, "ARG2") or (scripts .. "coop.lua")
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout); local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
  math.type = math.type or function(x) if type(x) ~= "number" then return nil end; if x == math.floor(x) then return "integer" end; return "float" end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
_G.FindFirstOf = function() return nil end
_G.StaticFindObject = function() return nil end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

print("coop.lua: " .. coopFile)
dofile(coopFile)
local C = _G.Coop
local F = C.m82fn or {}
check(type(F.feTick) == "function" and type(F.feTable) == "function", "coop.lua has FLEEEND's driver (feTick, feTable)")
if type(F.feTick) ~= "function" then print(string.format("t_fe82: %d passed, %d failed", pass, fail + 1)); os.exit(1) end

local cmds, items = {}, {}
C.patch = { fn = true, send = function(c) cmds[#cmds + 1] = c end, tick = function() end, status = function() return { items = items } end }
local function sent(pat) local n = 0; for _, c in ipairs(cmds) do if c:find(pat) then n = n + 1 end end; return n end
local function last() return cmds[#cmds] end
local function logText() local f = io.open(dir .. "friend1_log.txt", "rb"); if not f then return "" end; local t = f:read("*a"); f:close(); return t end

C.start("friend", "friend1", {})
local S = C.s
S.stats = S.stats or {}
S.worlds = 1; S.worldT = T
-- the host's full list at time t: squads hs (this copy's handles)
local function full(t, hs) S.fullWorld = S.worlds; S.fullSeen = (S.fullSeen or 0) + 1; S.lastFullT = t; S.seenT = S.seenT or {}; for _, h in ipairs(hs) do S.host[h] = { h = h, n = 5 }; S.seenT[h] = t end end

-- 1, 2: the table
full(T, { 31, 6 }); full(T, { 31, 6 })
local e = F.feTable(S, T)
check(#e == 0, "2 before the world's third full list: no table")
full(T, { 31, 6, 1523397624 })
e = F.feTable(S, T)
check(#e == 3 and e[1] == 6 and e[2] == 31 and e[3] == 1523397624, "1 the squads of the host's last full list, sorted")
T = T + 0.25; full(T, { 31, 6 })
e = F.feTable(S, T)
check(#e == 2 and e[1] == 6 and e[2] == 31, "1 a squad the host's list dropped is out of the table")
S.seenT[77] = T + 0.1; S.host[77] = { h = 77, n = 3 }      -- a line between two full lists names a squad
e = F.feTable(S, T + 0.1)
check(#e == 3, "1 a squad a later line named is in (the host has it)")
S.seenT[77] = nil; S.host[77] = nil
e = F.feTable(S, T + 1.01)
check(#e == 0, "2 the last full list 1 s old (the link is down): no table")

-- 3: the driver
items.FLEEEND = { state = "off", why = "listed=0" }
S.worldT = T
F.feTick(S, T + 1.0)
check(#cmds == 0, "3 nothing in a world's first 2 s")
T = T + 2.1; full(T, { 31, 6 })
F.feTick(S, T)
check(cmds[1] == "FLEEEND ON" and cmds[2] == "FLEEEND SET 6,31" and #cmds == 2, "3 then ON once and the table")
items.FLEEEND = { state = "on", why = "listed=2" }
F.feTick(S, T + 0.1)
check(#cmds == 2, "3 unchanged within 0.5 s: nothing sent")
T = T + 0.25; full(T, { 6 })
F.feTick(S, T)
check(#cmds == 3 and last() == "FLEEEND SET 6", "3 the host's list dropped a squad: the table again at once")
T = T + 0.25; full(T, { 6 }); F.feTick(S, T); T = T + 0.25; full(T, { 6 }); F.feTick(S, T)
check(#cmds == 4 and last() == "FLEEEND SET 6", "3 unchanged: again after 0.5 s (the lease)")
T = T + 1.2; F.feTick(S, T)
check(last() == "FLEEEND SET -", "2 no full list for over 1 s: the empty table (the game ends its squads itself)")
check(sent("^FLEEEND ON") == 1, "3 ON is sent once")

-- 4: the switches
T = T + 0.1; full(T, { 6 })
C.m82fleeEnd = "watch"; F.feTick(S, T)
check(sent("^FLEEEND WATCH") == 1, "4 Coop.m82fleeEnd = \"watch\": WATCH")
items.FLEEEND = { state = "watch", why = "listed=1" }
C.m82fleeEnd = false; F.feTick(S, T)
check(last() == "FLEEEND OFF", "4 Coop.m82fleeEnd = false: OFF")
local n0 = #cmds; F.feTick(S, T + 0.6)
check(#cmds == n0, "4 off: nothing more is sent")
items.FLEEEND = { state = "off", why = "listed=0" }
C.m82fleeEnd = nil; T = T + 0.7; full(T, { 6 }); F.feTick(S, T)
check(sent("^FLEEEND ON") == 2 and last() == "FLEEEND SET 6", "4 the switch back: ON and the table")
items.FLEEEND = { state = "on", why = "listed=1" }
C.hold = true; F.feTick(S, T + 0.1)
check(last() == "FLEEEND OFF", "4 a load (C.hold): OFF")
C.hold = nil

-- 6: the held squads in the log
S.l2h = S.l2h or {}; S.l2h[1523397624] = 1523397622
T = T + 0.2; full(T, { 6, 1523397624 }); F.feTick(S, T)
items.FEHELD = { state = "1523397624/B/1795832141475/1795832141900/3", why = "6/Cs/1795832141000/1795832141000/1" }
T = T + 1.1; full(T, { 6, 1523397624 }); F.feTick(S, T)
local lg = logText()
check(lg:find("FLEEEND: squad 1523397624 %(host 1523397622%)", 1) ~= nil and lg:find("end B%) while the host's list holds it: held") ~= nil, "6 a held squad is said in the log with the host's number and the end")
check(lg:find("FLEEEND: squad 6 %(host 6%)") ~= nil and lg:find("NOT held %(watching%)") ~= nil, "6 a seen end (watching) is said as not held")
local _, k1 = lg:gsub("FLEEEND: squad 1523397624", "")
T = T + 1.1; full(T, { 6, 1523397624 }); items.FEHELD = { state = "1523397624/B/1795832141475/1795832143900/9", why = "" }; F.feTick(S, T)
local _, k2 = logText():gsub("FLEEEND: squad 1523397624", "")
check(k1 == 1 and k2 == 1 and (S.stats.feHeld or 0) == 1 and (S.stats.feSeen or 0) == 1, "6 each held squad once (counted: feHeld, feSeen)")

-- 5: an older native piece, an unavailable one (a new world each)
S.worlds = 2; S.worldT = T - 3; S.fullSeen = 0; items.FLEEEND = nil; items.FEHELD = nil
full(T, { 6 }); full(T, { 6 }); full(T, { 6 })
n0 = #cmds; F.feTick(S, T); F.feTick(S, T + 0.6)
check(#cmds == n0 and logText():find("no FLEEEND line in the native status") ~= nil, "5 a native piece with no FLEEEND line: nothing sent, said")
S.worlds = 3; S.worldT = T - 3; S.fullSeen = 0; items.FLEEEND = { state = "unavailable", why = "another game build" }
full(T, { 6 }); full(T, { 6 }); full(T, { 6 })
F.feTick(S, T); F.feTick(S, T + 0.6)
local _, k3 = logText():gsub("FLEEEND not available here", "")
check(#cmds == n0 and k3 == 1, "5 unavailable: nothing sent, said once")

-- 7: over 256 squads
S.worlds = 4; S.worldT = T - 3; S.fullSeen = 0; items.FLEEEND = { state = "off", why = "" }
local many = {}; for i = 1, 300 do many[i] = 1000 + i end
full(T, many); full(T, many); full(T, many)
local e7, over = F.feTable(S, T)
F.feTick(S, T)
check(#e7 == 256 and over == true and e7[1] == 6 and logText():find("FLEEEND: FAULT: over 256 squads") ~= nil, "7 over 256 squads: the first 256, a FAULT line")

print(string.format("t_fe82: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
