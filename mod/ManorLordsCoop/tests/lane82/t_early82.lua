-- Desk test (lane 82, task 82g item 4): a unit ready here before the host is set back to rallying in the tick
-- (coop.lua C.m82fn.rsTick, the 2 -> 1 way). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_early82.lua <an empty folder> [<another coop.lua>]
-- The cases marked * fail with rel-0.2.9's coop.lua (9ec42436).
--   1* ready here, rallying on the host, within 12 s of this copy's call-up: set rallying in that tick
--   2* the game sets it ready again (another man in): set back again, in that tick (no 0.25 s spacing)
--   3* at most 40 times a call-up; a new call-up counts again
--   4  12 s after the call-up: left to the mirror's own step; Coop.m82rsEarly = false: nothing
--   5  the 1 -> 2 way as in 82f (ready on the host, rallying here: set ready)
--   6* the host sent the unit home while rallying, this copy waits to send it home (0.6 s) and is ready meanwhile:
--      set rallying (not when the host had been ready, not without a waiting send-home)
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
local Mi = C.mil82
local tick = Mi and Mi.rsTick
check(type(tick) == "function", "coop.lua gives the desk test rsTick")
tick = tick or function() end
local function obj(o) o = o or {}; o.GetAddress = o.GetAddress or function() return 1 end; o.IsValid = function() return true end; return o end
local squads = {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
local lord = obj({ commandedSquads = {} })
local function squad(h, rs, typ)
  squads[h] = { ownerPawn = lord, squadType = typ or 1, rallyingStatus = rs, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = { obj(), obj(), obj() } }
  return squads[h]
end
local sets = {}
local S
local function world()
  C.start("friend", "friend1", {})
  S = C.s
  S.p1 = obj({ commandedSquads = {} }); S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  S.host, S.mine, S.mir = {}, {}, {}
  squads, sets = {}, {}
  C.patch = C.patch or {}
  C.patch.rallySet = function(h, was, want) sets[#sets + 1] = h .. ":" .. was .. ">" .. want; local s = squads[h]; if s then s.rallyingStatus = want end; return true, "set" end
  C.m82rsEarly, C.m82rsTick = nil, nil
end

-- 1* ready here before the host
world(); squad(7, 2); S.host[7] = { h = 7, rs = 1, n = 25 }; S.mir[7] = {}; S.rallyT = { [7] = T }
T = T + 0.02; tick(S, T)
check(#sets == 1 and sets[1] == "7:2>1", "1* ready here, rallying on the host: set rallying in that tick (" .. tostring(sets[1]) .. ")")
-- 2* the game sets it ready again 0.05 s later (another man in): back at once, no 0.25 s spacing
squads[7].rallyingStatus = 2; T = T + 0.05; tick(S, T)
check(#sets == 2 and sets[2] == "7:2>1", "2* ready again 0.05 s later: set back in that tick (" .. #sets .. ")")
T = T + 0.02; tick(S, T)
check(#sets == 2, "2 rallying here as on the host: nothing")
-- 3* at most 40 a call-up
for _ = 1, 50 do squads[7].rallyingStatus = 2; T = T + 0.02; tick(S, T) end
check(#sets == 40, "3* at most 40 times in one call-up (" .. #sets .. ")")
S.rallyT[7] = T; squads[7].rallyingStatus = 2; T = T + 0.02; tick(S, T)
check(#sets == 41, "3* a new call-up: counted again (" .. #sets .. ")")
-- 4 after 12 s, and the switch
world(); squad(7, 2); S.host[7] = { h = 7, rs = 1, n = 25 }; S.mir[7] = {}; S.rallyT = { [7] = T - 12.5 }
T = T + 0.02; tick(S, T)
check(#sets == 0, "4 12 s after this copy's call-up: left to the mirror's own step")
S.rallyT[7] = T; C.m82rsEarly = false; T = T + 0.02; tick(S, T)
check(#sets == 0, "4 Coop.m82rsEarly = false: nothing")
-- 5 the 1 -> 2 way as before
world(); squad(32, 1, 3); S.host[32] = { h = 32, rs = 2, n = 5 }; S.mir[32] = {}; S.rallyT = { [32] = T }
T = T + 0.02; tick(S, T)
check(#sets == 1 and sets[1] == "32:1>2", "5 ready on the host, rallying here: set ready (" .. tostring(sets[1]) .. ")")
-- 6* the host sent the unit home while it was rallying; this copy waits 0.6 s to send it home (homeQ) and its last man
--    came in meanwhile (ready here): set back to rallying, the host's last state up
world(); squad(7, 1); S.host[7] = { h = 7, rs = 1, n = 30 }; S.mir[7] = {}; S.rallyT = { [7] = T }
T = T + 0.02; tick(S, T)                                   -- the host's rallying seen
S.host[7] = { h = 7, rs = 0, n = 0 }; S.homeQ = { [7] = T }; squads[7].rallyingStatus = 2
T = T + 0.02; tick(S, T)
check(#sets == 1 and sets[1] == "7:2>1", "6* the host's unit home while rallying, the send-home waiting here, ready here: set rallying (" .. tostring(sets[1]) .. ")")
world(); squad(7, 2); S.host[7] = { h = 7, rs = 2, n = 32 }; S.mir[7] = {}; S.rallyT = { [7] = T }
T = T + 0.02; tick(S, T)                                   -- the host's ready seen
S.host[7] = { h = 7, rs = 0, n = 0 }; S.homeQ = { [7] = T }
T = T + 0.02; tick(S, T)
check(#sets == 0, "6 the host's unit was ready before it went home: ready here is a state the host had, left")
world(); squad(7, 2); S.host[7] = { h = 7, rs = 1, n = 30 }; S.mir[7] = {}; S.rallyT = { [7] = T }
squads[7].rallyingStatus = 1; T = T + 0.02; tick(S, T); squads[7].rallyingStatus = 2
S.host[7] = { h = 7, rs = 0, n = 0 }; S.homeQ = nil
T = T + 0.02; tick(S, T)
check(#sets == 0, "6 no send-home waiting here: left to the mirror's own send-home")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
