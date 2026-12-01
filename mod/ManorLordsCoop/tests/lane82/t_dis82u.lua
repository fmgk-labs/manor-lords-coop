-- Desk test of "which press took a squad away" (lane 82, task 82u; coop.lua C.m82fn.coNote, selNote, disPress, byDis):
-- a vanished squad is a company's dismissal only when the send-home press was made on a squad of THAT company and
-- this copy's game no longer holds the company's record. Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_dis82u.lua <an empty folder>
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
local recs = {}
function lord:GetMercenaryCompany(id, o) if recs[id] == "error" then error("no read") end; return recs[id] == true end
local S = world()
local function mk(h, co) squads[h] = { companyID = co }; C.m82fn.coNote(S, h) end
local function sel(...) local t = {}; for _, h in ipairs({ ... }) do t[#t + 1] = { Value = h } end; lord.selectedSquads = t end
local function gone(h) squads[h] = nil end

-- THE LEAD'S CASE: "remove unit" on one squad of a company, then the send-home button for a militia unit
mk(601, 0); mk(602, 0); mk(603, 0); mk(610, -1); recs[0] = true
check(S.m82coOf[601] == 0 and S.m82coOf[610] == nil, "a living squad's company is noted; a militia unit (-1) has none")
S.rmInT = T; T = T + 1; sel(610); C.m82fn.disPress(S); gone(601); T = T + 0.3
check(S.disbandT == T - 0.3, "disPress sets the button's stamp as the hook did")
check(C.m82fn.byDis(S, 601, T) == false, "remove unit on one squad, then a militia send-home: NOT a dismissal (82t's rule said D)")
-- the same with the company's record gone by another cause: still not, the press was not on that company
recs[0] = false
check(C.m82fn.byDis(S, 602, T) == false, "the same and the record gone: still not (no press on a squad of that company)")
-- a real dismissal: the press with a squad of the company selected, the record gone
recs[0] = true; T = T + 40; sel(602); C.m82fn.disPress(S)
check(C.m82fn.byDis(S, 602, T + 0.3) == false, "the press on the company but the game still holds its record (refused): not a dismissal")
recs[0] = false
check(C.m82fn.byDis(S, 602, T + 0.3) == true and C.m82fn.byDis(S, 603, T + 0.3) == true, "the press on one squad of the company and the record gone: every squad of it is a dismissal")
-- THE OTHER ORDER: a dismissal, then "remove unit" on a militia unit (82t's rule sent plain lines)
S.rmInT = T + 0.1
check(C.m82fn.byDis(S, 603, T + 0.3) == true, "a dismissal followed by remove unit elsewhere: still a dismissal")
check(C.m82fn.byDis(S, 603, T + 31) == false, "30 s after the press: no longer (the upper bound)")
recs[0] = "error"
check(C.m82fn.byDis(S, 603, T + 0.3) == false, "a record that cannot be read: not a dismissal")
-- a squad made for a company of the host (1000 + k): never the watcher's
mk(701, 1000); mk(702, 1000); recs[1000] = false; T = T + 40; sel(701); C.m82fn.disPress(S)
check(S.m82disCo[1000] == nil and C.m82fn.byDis(S, 702, T + 0.3) == false, "a host company's squad (1000 + k): never a dismissal by the watcher (dismissTick has it)")
-- two companies of his own: the press on one does not dismiss the other
mk(801, 1); mk(802, 2); recs[1] = false; recs[2] = false; T = T + 40; sel(801); C.m82fn.disPress(S)
check(C.m82fn.byDis(S, 801, T + 0.3) == true and C.m82fn.byDis(S, 802, T + 0.3) == false, "the press on company 1: not company 2's dismissal")
-- the game has emptied the selection before the hook ran: the last look's selection counts
T = T + 40; sel(802); C.m82fn.selNote(S, T); gone(802); sel(); C.m82fn.disPress(S)
check(C.m82fn.byDis(S, 802, T + 0.3) == true, "an empty selection at the press: the selection of the last look (the squad already gone)")
-- a squad the watcher never saw alive
check(C.m82fn.byDis(S, 999, T) == false, "a squad with no noted company: not a dismissal")
-- the switch
C.m82disCo = false; S.m82disCo = nil; T = T + 40; sel(801); C.m82fn.disPress(S)
check(S.disbandT == T and S.m82disCo == nil, "Coop.m82disCo = false: the stamp only"); C.m82disCo = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_dis82u failed") end
