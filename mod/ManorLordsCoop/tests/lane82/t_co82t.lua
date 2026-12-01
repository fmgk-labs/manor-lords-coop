-- Desk test of the company of a squad made for the host, and of a friend's dismissal of a company the host hired
-- (lane 82, task 82t; coop.lua C.m82fn.coHere, C.m82fn.dismissTick). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_co82t.lua <an empty folder>
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or ARG1
if not dir then print("give an empty folder"); os.exit(2) end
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
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

dofile(scripts .. "coop.lua")
local C = _G.Coop
local squads = {}
local lord = { IsValid = function() return true end, GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {}, selectedSquads = {} }
local sc = { IsValid = function() return true end }
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) return 36 end
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lord; S.sc = sc; S.eng = { IsValid = function() return true end, gameSpeed = 1.0 }
  S.pawns = { lord }; S.pawnsT = 1e9; S.l2h = {}; S.h2l = {}
  squads = {}; lord.selectedSquads = {}
  return S
end
local function line(text) local w = {}; for x in text:gmatch("%S+") do w[#w + 1] = x end; return w end

local S = world()
-- the N line as the friend's inbox splits it: w[3] = N, w[4] = the host's squad, ... w[12] and on = the named extras
local base = "1 0 N 77 mercenary_spearmen P 100 200 0 36 -"
check(C.m82fn.coHere(S, 77, line(base .. " co=-1")) == -1, "no company on the host (-1): made here with -1 (was 0)")
check(C.m82fn.coHere(S, 78, line(base .. " co=0")) == 1000 and S.m82co[78] == 0, "the host's company 0: made here as company 1000, the host's number kept")
check(C.m82fn.coHere(S, 79, line(base .. " R camp=1,2,3 co=3")) == 1003 and S.m82co[79] == 3, "after the R and camp words: the host's company 3 is 1003 here")
check(C.m82fn.coHere(S, 80, line(base)) == 0 and S.m82co[80] == nil, "a host that names no company: 0, as before")
check(C.m82fn.coHere(S, 81, line(base .. " co=-5")) == -5, "another value under 0: the host's value")
C.m82co = false
check(C.m82fn.coHere(S, 82, line(base .. " co=2")) == 0, "Coop.m82co = false: 0 for every squad, as before")
C.m82co = nil

-- the dismissal of a company the host hired, pressed on a friend
S = world()
local sentBefore
local function mk(h, hh, co, hostCo) squads[h] = { companyID = co }; S.l2h[h] = hh; S.h2l[hh] = h; if hostCo then S.m82co = S.m82co or {}; S.m82co[hh] = hostCo end end
mk(501, 78, 1000, 0); mk(502, 79, 1000, 0); mk(503, 90, 1001, 1); mk(504, 91, -1, nil); squads[505] = { companyID = 0 }   -- 505: his own hire, no host squad made by the mod
lord.selectedSquads = { { Value = 501 }, { Value = 502 }, { Value = 504 }, { Value = 505 } }
C.m82fn.dismissTick(S, T)
check((S.stats.dismissSent or 0) == 0, "no press: nothing is sent")
S.disbandT = T; C.m82fn.dismissTick(S, T + 0.05)
check((S.stats.dismissSent or 0) == 0, "0.05 s after the press: not yet (the game's own handling first)")
T = T + 0.2; C.m82fn.dismissTick(S, T)
check(S.stats.dismissSent == 1, "0.2 s after the press: one line for the host's company 0 (two of its squads selected), none for the squad of no company or for his own hire (" .. tostring(S.stats.dismissSent) .. ")")
C.m82fn.dismissTick(S, T + 0.5)
check(S.stats.dismissSent == 1, "the same press is handled once")
lord.selectedSquads = { { Value = 501 }, { Value = 503 } }; T = T + 5; S.disbandT = T; T = T + 0.2; C.m82fn.dismissTick(S, T)
check(S.stats.dismissSent == 3, "a new press with squads of two host companies: one line each (" .. tostring(S.stats.dismissSent) .. ")")
squads[501] = nil; lord.selectedSquads = { { Value = 501 } }; T = T + 5; S.disbandT = T; T = T + 0.2; C.m82fn.dismissTick(S, T)
check(S.stats.dismissSent == 3, "a squad that is gone already: nothing")
squads[502].companyID = 0; lord.selectedSquads = { { Value = 502 } }; T = T + 5; S.disbandT = T; T = T + 0.2; C.m82fn.dismissTick(S, T)
check(S.stats.dismissSent == 3, "a squad whose company here is not 1000 + the host's: nothing (the game's own dismissal has it)")
C.m82dismiss = false; lord.selectedSquads = { { Value = 503 } }; T = T + 5; S.disbandT = T; T = T + 0.2; C.m82fn.dismissTick(S, T)
check(S.stats.dismissSent == 3, "Coop.m82dismiss = false: nothing"); C.m82dismiss = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_co82t failed") end
