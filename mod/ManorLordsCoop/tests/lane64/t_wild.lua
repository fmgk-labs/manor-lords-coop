-- Desk test (lane 64, the lead's call on rel-0.2.8-int18: THE HARES; design_hares.txt): the men module carries the
-- game's wild squads (squad type 5) as walking squads. Runs WITHOUT the game:
--     lua mod/ManorLordsCoop/tests/lane64/t_wild.lua <an empty folder to use>
-- (Lua 5.4, or Lua 5.1 with the stand-ins below; lane 73's t_menlead.lua harness.) It loads the real coop.lua and
-- coop_x_men.lua; the native piece is stood in for (its answer file men_out.txt is written by the test, its commands
-- are caught); squads and hares are plain tables; the clock is the test's own.
--   host    a wild squad (no owner, in no lord's list) is found by its units' own squad, whatever its handle (a new
--           world's are 1523397617 and on, l64hw1), and watched; its hares go out every round as a walking
--           squad's men ("MF"), indexed in the list sorted by unit id, with no mark; a squad of men beside it as before;
--           with Coop.m64wild = false nothing of the wild squad (unwatched)
--   friend  the MF line of a wild squad: each hare by its index (sorted by id) into the MEN SET; its target moving 10 m
--           (its own wander) never lets it go, while a squad of men with an old line is let go as before; with
--           Coop.m64wild = false a wild line is not taken and its hares are let go; a hare's run-off (the native
--           check's count) is counted in m64wildRunoff and takes none of the 200 MEN RUNOFF lines, a man's is logged
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane64/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or ARG1
if not dir then print("give an empty folder: lua t_wild.lua <folder>"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout)
  local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.Coop = nil
local T = 500.0
local clock0 = os.clock
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function fresh(name, text) local f = assert(io.open(dir .. name, "wb")); f:write(text); f:close() end
local function slurp(name) local f = io.open(dir .. name, "rb"); if not f then return "" end; local s = f:read("a"); f:close(); return s end
dofile(scripts .. "coop.lua")
local C = _G.Coop
C.linkCut = 0
local sentCmds = {}
C.patch = { fn = function() end, dir = dir, tick = function() end,
            send = function(line) for l in tostring(line):gmatch("[^\n]+") do sentCmds[#sentCmds + 1] = l end end,
            status = function() return { items = { MEN = { state = "hooked" } }, text = "menstat held=0 pace=in raised=0 runoffs=0 rlast=0 lets=0 lead=0 leads=0" } end }
local function cmdsWith(word) local t = {}; for _, l in ipairs(sentCmds) do if l:find(word, 1, true) then t[#t + 1] = l end end; return t end
local function unit(addr, id, x, y, z) return { IsValid = function() return true end, GetAddress = function() return addr end, UniqueID = id, dead = false, realPos = { X = x, Y = y, Z = z } } end
-- squad 3: the wild one (two hares, their unit list not in id order); squad 52: a lord's squad of men
local hareA, hareB = unit(0x3100, 21, 5000, 6000, 10), unit(0x3200, 20, 5100, 6000, 10)
local man1 = unit(0x1000, 11, 1000, 2000, 30)
local hareC = unit(0x3300, 30, 7000, 6000, 10)                 -- (a new world's hare squad: handle 1523397617)
hareA.assignedSquadID = { Value = 3 }; hareB.assignedSquadID = { Value = 3 }; hareC.assignedSquadID = { Value = 1523397617 }; man1.assignedSquadID = { Value = 52 }
local squads = {
  [3] = { Control = 0, isEngaged = false, WeightedCenter = { X = 5000, Y = 6000 }, rallyingStatus = 0, squadType = 5, TargetLocation = { X = 5000, Y = 6000 }, ownerPawn = { IsValid = function() return false end } },
  [52] = { Control = 0, isEngaged = false, WeightedCenter = { X = 0, Y = 0 }, rallyingStatus = 0, squadType = 3, TargetLocation = { X = 99999, Y = 0 }, ownerPawn = { IsValid = function() return false end } },
  [1523397617] = { Control = 0, isEngaged = false, WeightedCenter = { X = 7000, Y = 6000 }, rallyingStatus = 0, squadType = 5, TargetLocation = { X = 7000, Y = 6000 }, ownerPawn = { IsValid = function() return false end } },
}
local count = { [3] = 2, [52] = 1, [1523397617] = 1 }
local sc = { IsValid = function() return true end,
  IsValidSquad = function(self, h) return squads[h.Value] ~= nil end,
  GetSquad = function(self, h) return squads[h.Value] end,
  GetUnitCount = function(self, h) return count[h.Value] or 0 end,
  GetNumSquads = function(self) local n = 0; for _ in pairs(squads) do n = n + 1 end; return n end }
dofile(scripts .. "coop_x_men.lua")
local M = C.men
local mod = C.modules.men
check(M and mod and mod.tick, "coop_x_men.lua loads outside the game")
C.armyApi.unitsOf = function(h) if h == 3 then return { hareA, hareB } elseif h == 52 then return { man1 } elseif h == 1523397617 then return { hareC } end; return {} end

-- ================================================================ host
C.start("host", "host", { "friend1" })
local S = C.s
S.sc = sc; S.p1 = { IsValid = function() return true end, GetAddress = function() return 1 end }
S.eng = { IsValid = function() return true end, unitArr = { hareA, man1, hareB, hareC } }
local K = { list = { { addr = "1000", id = 11, u = man1 } } }
S.sq = { [52] = K }
M.hoffV = 0x4E8
local function hostRound(dt, out) T = T + dt; K.st = { ctl = 0, eng = false, cx = T * 1000, cy = 0, rs = 0 }; K.stT = T; if out then fresh("men_out.txt", out) end; mod.tick(S, T) end
fresh("host.txt", "")
hostRound(0.25)
local watch = table.concat(cmdsWith("MEN WATCH"), " ")
check(watch:find("3100", 1, true) and watch:find("3200", 1, true) and watch:find("1000", 1, true), "host: the wild squad's hares are watched beside the squad of men (" .. watch .. ")")
hostRound(0.25, "H 3100 5000 6000 10\r\nH 3200 5100 6000 10\r\nH 1000 1000 2000 30\r\nH 3300 7000 6000 10\r\n")
hostRound(0.25, "H 3100 5150 6000 10\r\nH 3200 5300 6000 10\r\nH 1000 1150 2000 30\r\nH 3300 7150 6000 10\r\n")
local txt = slurp("host.txt")
local wildMX; for l in txt:gmatch("[^\n]+") do if l:find("MF/3/", 1, true) then wildMX = l end end
local w3 = wildMX and wildMX:match("MF/3/%S+") or ""      -- (the wild squad's word alone: the line's clock may hold any digits)
check(w3:find("MF/3/2/1:530,600,1", 1, true) and w3:find(";2:515,600,1", 1, true) and not w3:find("[/;]%d+%.", 1, false), "host: the wild squad goes out as a walking squad, each hare by its index in the list sorted by unit id, no mark (a led point when it runs) (" .. tostring(wildMX and wildMX:match("MX (.*)$")) .. ")")
check(txt:find("/52/1/", 1, true) ~= nil, "host: the squad of men beside it goes out as before")
check(watch:find("3300", 1, true) and txt:find("MF/1523397617/1/1:715,600,1", 1, true) ~= nil, "host: a wild squad of a new world's handle (1523397617) is found by its hare's own squad and goes out the same way")
check((S.stats.m64wildSent or 0) >= 2, "host: the wild entries counted (m64wildSent " .. tostring(S.stats.m64wildSent) .. ")")
-- the switch
C.m64wild = false; sentCmds = {}
hostRound(0.25, "H 3100 5400 6000 10\r\nH 3200 5600 6000 10\r\n")
local before = #slurp("host.txt")
hostRound(0.25, "H 3100 5600 6000 10\r\nH 3200 5800 6000 10\r\n")
local unw = table.concat(cmdsWith("MEN UNWATCH"), " ")
check(unw:find("3100", 1, true) and unw:find("3200", 1, true) and not slurp("host.txt"):sub(before + 1):find("MF/3/", 1, true), "host, Coop.m64wild = false: the hares unwatched, nothing of the wild squad sent")
C.m64wild = nil

-- ================================================================ friend
C.start("friend", "friend1", {})
S = C.s
mod.onWorld(S)
S.sc = sc; S.p1 = { IsValid = function() return true end, GetAddress = function() return 1 end }
C.api.toLocal = function(h) return h end
sentCmds = {}
T = T + 3.0; mod.tick(S, T)
local function words(line) local w = {}; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local function friendGets(text) T = T + 0.1; mod.onMessage(S, "host", "MX", words("9 " .. string.format("%.3f", C.api.now()) .. " MX " .. text)); T = T + 0.05; sentCmds = {}; mod.tick(S, T); return cmdsWith("MEN SET")[1] end
local set = friendGets("MF/3/2/1:530,600,1;2:515,600,1")
check(set == "MEN SET 3200=5300,6000,10,1;3100=5150,6000,10,1", "friend: each hare by its index in the list sorted by unit id (" .. tostring(set) .. ")")
-- its target moves 10 m (its own wander), its last line 1.5 s old: not let go
T = T + 1.5; squads[3].TargetLocation = { X = 6000, Y = 6000 }
sentCmds = {}; mod.tick(S, T)
check(#cmdsWith("MEN DROP") == 0 and #cmdsWith("MEN LET") == 0 and M.held["3100"] and M.held["3200"], "friend: the wild squad's target moved 10 m with its line 1.5 s old: its hares stay held (no order to let them go)")
-- a squad of men in the same case is let go as before
local man1f = unit(0x1000, 11, 1000, 2000, 30)
C.armyApi.unitsOf = function(h) if h == 3 then return { hareA, hareB } elseif h == 52 then return { man1f } end; return {} end
set = friendGets("MM/52/1/1:115,200,3")
T = T + 1.5; squads[52].TargetLocation = { X = 1000, Y = 0 }
sentCmds = {}; mod.tick(S, T)
check(#cmdsWith("MEN LET") >= 1 and not M.held["1000"] and M.held["3100"], "friend: a squad of men whose target moved and whose line is old is let go as before; the hares stay held")
-- the run-off dump: a hare's is counted, not logged (l64hr3: 158 of the 200 lines were hares); a man's is logged
M.who = M.who or {}
M.who["3100"] = { lh = 3, i = 1, kind = "MF", p = "5150,6000,10,1", t = T }; M.who["1000"] = { lh = 52, i = 1, kind = "MM", p = "115,200,3", t = T }
local ro0 = S.stats.m64wildRunoff or 0
local okH, rH = pcall(M.diagFn, "3100", 5, 4)
local okM, rM = pcall(M.diagFn, "1000", 6, 5)
check(okH and rH == false and (S.stats.m64wildRunoff or 0) == ro0 + 1 and okM and rM ~= false, "friend: a hare's run-off is counted (m64wildRunoff " .. tostring(S.stats.m64wildRunoff) .. "), not a line; a man's is a line as before (" .. tostring(okM) .. " " .. tostring(rM) .. ")")
-- the switch on the friend: a wild line is not taken, its hares are let go
C.m64wild = false
sentCmds = {}; T = T + 0.11; mod.tick(S, T)
check(not M.held["3100"] and not M.held["3200"], "friend, Coop.m64wild = false: its hares are let go")
set = friendGets("MF/3/2/1:540,600,1;2:520,600,1")
check(set == nil and not M.held["3100"], "friend, Coop.m64wild = false: a wild line is not taken")
C.m64wild = nil
os.clock = clock0
pcall(C.stop)
print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
