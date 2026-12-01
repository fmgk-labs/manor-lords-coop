-- Desk test (lane 89, round 11, item 4) of THE SLOTS OF THE YARDS AT A PAUSE (coop_x_scene.lua Q.pauseSlots): once
-- per pause, 1.5 s into it, every slot of a building of cfg.slotTypes is logged with its recorded piece and the live
-- tail of the actor there; a piece the game moved is marked MOVED. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_pauseslots.lua
-- (lane 86's walk_harness.lua: a made-up core and game list)
local H = dofile(HERE .. "../lane86/walk_harness.lua")
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_scene.lua")
local TT = 100.0
os.clock = function() return TT end
local function valid(o) return type(o) == "table" and o.live == true and not o.dead end
local logs = {}
local paused = false
local S = { role = "friend", worlds = 1, loads = 1, stats = {}, ticks = 1 }
S.p1 = H.obj({}); S.eng = H.obj({ buildingArr = H.arr })
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end, isPaused = function() return paused end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
assert(loadfile(HERE .. "../../Scripts/coop_walk.lua"))()
local okL, eL = pcall(function() assert(loadfile(FILE))() end)
local Q, MOD = C.scene, C.modules.scene
H.check(okL and Q ~= nil and type(Q.pauseSlots) == "function", "coop_x_scene.lua loads with a made-up core and has Q.pauseSlots (" .. tostring(eL) .. ")")
pcall(MOD.onWorld, S)
-- the rival's construction yard 119@10400,6880: two parts and one goods pile log; the log moved since its read
local BX, BY = 104000, 68800
local function piece(dx, dy, yaw)
  local p = H.obj({ dx = dx, dy = dy, yaw = yaw })
  p.K2_GetActorLocation = function() return { X = BX + p.dx, Y = BY + p.dy, Z = 0 } end
  p.K2_GetActorRotation = function() return { Pitch = 0, Yaw = p.yaw, Roll = 0 } end
  p.GetActorScale3D = function() return { X = 1, Y = 1, Z = 1 } end
  return p
end
local p1, p2, log1 = piece(100, 200, 90), piece(-300, 50, 0), piece(500, 500, 45)
local yard = H.obj({ t = 119, buildings = { p1, p2 }, Resources = { log1 } })
yard.K2_GetActorLocation = function() return { X = BX, Y = BY, Z = 0 } end
local house = H.obj({ t = 3, buildings = { piece(0, 0, 0) }, Resources = {} })
house.K2_GetActorLocation = function() return { X = 90000, Y = 70000, Z = 0 } end
H.list = { house, yard }
local key = "119@10400,6880"
Q.hint = Q.hint or {}; Q.hint[key] = 2; Q.hint["3@9000,7000"] = 1
local function rec(m, t) return { m = "/Game/Pieces/" .. m .. "." .. m, t = t, s = m .. ":" .. t, h = 7, nx = 0 } end
Q.B[key] = { n = 3, n1 = 2, slots = {
  { a = p1:GetAddress(), rec = rec("SM_Part_A", "100:200:0:90"), on = true, vis = true },
  { a = p2:GetAddress(), rec = rec("SM_Part_B", "-300:50:0:0"), on = false, vis = false },
  { a = log1:GetAddress(), rec = rec("SM_Log", "500:500:0:45"), on = true, vis = true } } }
Q.B["3@9000,7000"] = { n = 1, n1 = 1, slots = { { a = 0, rec = rec("SM_House", "0:0:0:0"), on = true } } }
log1.dx = 650                                                    -- (the game moved the pile log 1.5 m since its read)
local function slotLines() local o = {}; for _, l in ipairs(logs) do if l:find("SLOTS", 1, true) then o[#o + 1] = l end end; return o end

Q.pauseSlots(S, TT)
H.check(#slotLines() == 0, "not paused: no line")
paused = true
Q.pauseSlots(S, TT); TT = TT + 1.0; Q.pauseSlots(S, TT)
H.check(#slotLines() == 0, "paused 1 s: no line yet")
TT = TT + 0.6; Q.pauseSlots(S, TT)
local L = slotLines()
H.check(#L == 2 and L[1]:find("SLOTS 119@10400,6880: lists 2 + 1, places 3, shown 2, moved 1", 1, true) ~= nil, "1.6 s into the pause: the yard's head line (" .. tostring(L[1]) .. ")")
H.check(L[2] and L[2]:find("1:SM_Part_A:100:200:0:90 ", 1, true) and L[2]:find("2:SM_Part_B:-300:50:0:0 off", 1, true) and L[2]:find("3:SM_Log:500:500:0:45 MOVED live 650:500:0:45", 1, true),
        "... each place with its recorded piece; the moved log marked MOVED with its live tail; a hidden part 'off' (" .. tostring(L[2]) .. ")")
H.check(not table.concat(L, " "):find("3@9000,7000", 1, true), "... a building of another type: not logged")
TT = TT + 2.0; Q.pauseSlots(S, TT)
H.check(#slotLines() == 2, "once per pause")
paused = false; Q.pauseSlots(S, TT); paused = true; TT = TT + 0.1; Q.pauseSlots(S, TT); TT = TT + 1.6; Q.pauseSlots(S, TT)
H.check(#slotLines() == 4, "the next pause: again")
Q.cfg.slotTypes = {}
paused = false; Q.pauseSlots(S, TT); paused = true; TT = TT + 0.1; Q.pauseSlots(S, TT); TT = TT + 1.6; Q.pauseSlots(S, TT)
H.check(#slotLines() == 4, "Coop.scene.cfg.slotTypes = {}: off")
H.done()
