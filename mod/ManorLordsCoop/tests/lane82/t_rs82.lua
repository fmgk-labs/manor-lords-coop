-- Desk test (lane 82, task 82g; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_kit.txt C): THE HOST'S
-- CALL-UP OR SEND-HOME GOES OUT AT ONCE. A quiet militia unit or retinue whose rally status changed is in the host's
-- next 20-a-second squad line, not only in the next full line (twice a second). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_rs82.lua <an empty folder>
-- It loads the real coop.lua; the lord, squads, men, the clock and the line file are the test's own (the harness is
-- lane 83's t_sqhold.lua's). The cases marked * fail with int35's coop.lua.
--   1* a quiet militia unit called up: in the next partial line; sent home: again in the next partial line
--   2* a quiet retinue called up: the same
--   3  a quiet unit whose rally status did not change: not in a partial line (as before)
--   4  the switch Coop.m82rsFast = false: not in the partial line, only in the next full one (as before)
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or rawget(_G, "ARG1")
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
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

dofile(scripts .. "coop.lua")
local C = _G.Coop
C.start("host", "host", { "friend1" })
local S = C.s
local snap = rawget(C, "hostSnapshotFn")
if not snap then
  local function upvalue(fn, name, seen)
    seen = seen or {}; if seen[fn] then return end; seen[fn] = true
    for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
    for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
  end
  snap = upvalue(C.tick, "hostSnapshot")
  if snap then for i = 1, 10 do local n, v = debug.getupvalue(snap, i); if not n then break end; if n == "f" and type(v) == "function" then snap = v; break end end end
end
check(type(snap) == "function", "the host's squad look found")

local nextA = 0x7000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function vec(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local eng = obj({ unitArr = {}, gameSpeed = 1.0 })
local squads = {}
local uid = 1000
local function man() uid = uid + 1; return obj({ UniqueID = uid, dead = false, DisplayName = { ToString = function() return "" end }, workerFamilyID = 0, realPos = vec(100, 200, 0), dir = vec(1, 0, 0) }) end
-- a squad of the lord's: kind 1 militia, 3 retinue; n men in the engine's unit list
local function squad(h, kind, n)
  local men = {}; for i = 1, n do men[i] = man(); eng.unitArr[#eng.unitArr + 1] = men[i] end
  squads[h] = { unitType = { ToString = function() return kind == 3 and "retinue" or "spearMilitia" end }, ownerPawn = lord, unitArr = men, Control = 0,
                targetSquad = { Value = 0 }, TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0,
                activeSkills = {}, WeightedCenter = vec(100, 200), isEngaged = false, rallyingStatus = 0, squadType = kind }
  lord.commandedSquads[#lord.commandedSquads + 1] = { Value = h }
  return squads[h]
end
local sc = obj({})
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
S.p1 = lord; S.sc = sc; S.eng = eng
S.pawns = { lord }; S.pawnsT = 1e9
local out = {}
S.out = { write = function(_, t) out[#out + 1] = (t:gsub("^%d+ [%d%.]+ ", ""):gsub("\n$", "")) end, flush = function() end, close = function() end }
local function passOf(full, dt)
  T = T + (dt or (full and 0.5 or 0.05)); S.pawnsT = 1e9
  local from = #out + 1
  local ok, e = pcall(snap, full)
  if not ok then print("   the pass failed: " .. tostring(e)) end
  local lines = {}; for i = from, #out do lines[#lines + 1] = out[i] end
  return lines, ok
end
local function sline(lines) for i, l in ipairs(lines) do if l:sub(1, 2) == "S " then return i, l end end end
local function inS(lines, h) local _, l = sline(lines); return l ~= nil and (l:find("[ ;]" .. h .. ",") ~= nil) end

local mil = squad(500, 1, 0)                 -- the lord's militia unit, at home (no men)
local ret = squad(501, 3, 5)                 -- the lord's retinue, at home
passOf(true)                                 -- the world's first pass: taken in silence
passOf(true)
passOf(true, 4.0)                            -- quiet for 4 s: neither is "hot" any more
local p0 = passOf(false)
check(not inS(p0, 500) and not inS(p0, 501), "set-up: two quiet units at home are in no partial line")
-- 1* a call-up and a send-home of the militia unit
mil.rallyingStatus = 1
local p1 = passOf(false)
check(inS(p1, 500), "* a quiet militia unit called up: in the next partial line (" .. tostring((select(2, sline(p1)))) .. ")")
passOf(true, 4.0); passOf(true, 4.0); passOf(false)      -- quiet again (an older module sees the call-up only in a full pass)
mil.rallyingStatus = 0
local p2 = passOf(false)
check(inS(p2, 500), "* sent home: in the next partial line again")
-- 2* the retinue
passOf(true, 4.0); passOf(true, 4.0)
ret.rallyingStatus = 1
local p3 = passOf(false)
check(inS(p3, 501), "* a quiet retinue called up: in the next partial line")
-- 3 no change: not in a partial line
passOf(true, 4.0)
local p4 = passOf(false)
check(not inS(p4, 500) and not inS(p4, 501), "no change of rally status: no partial line carries them")
-- 4 the switch off
C.m82rsFast = false
passOf(true, 4.0); mil.rallyingStatus = 1
local p5 = passOf(false)
check(not inS(p5, 500), "switch Coop.m82rsFast = false: not in the partial line (as before)")
local p6 = passOf(true)
check(inS(p6, 500), "switch off: in the next full line, as before")
C.m82rsFast = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_rs82 failed") end
