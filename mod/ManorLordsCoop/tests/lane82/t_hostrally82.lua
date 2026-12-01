-- Desk test (lane 82, task 82g item 3): the host calls up a friend's units of one order pass together (coop.lua
-- applyOrder's RALLY and C.m82fn.hostRallyFlush). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_hostrally82.lua <an empty folder> [<another coop.lua>]
-- The cases marked * fail with rel-0.2.9's coop.lua (9ec42436).
--   1* two O RALLY lines of one pass (the friend's player called up two units at one spot): ONE helper request with
--      both units selected, at the centre of their spots
--   2  units 60 m apart in one pass: two requests (the second waits for the helper, as before)
--   3  a unit up already on the host: not called up again
--   4  Coop.m82hostBatch = false: one by one, as before (the second waits in the queue)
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
local inbox = rawget(C, "hostInboxFn")
check(type(inbox) == "function", "coop.lua gives the desk test the host's inbox")
inbox = inbox or function() end
local function obj(o) o = o or {}; o.GetAddress = o.GetAddress or function() return 1 end; o.IsValid = function() return true end; return o end
local squads = {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false })
local function squad(h, rs)
  squads[h] = { ownerPawn = lord, squadType = 1, rallyingStatus = rs or 0, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = {} }
  lord.commandedSquads[#lord.commandedSquads + 1] = { Value = h }
end
local hp, requests
local function newHelper()
  hp = obj({ selectedSquads = {}, requestBuild = false })
  hp.setPlaceRallyingPoint = function() end
  hp.bbox = { K2_SetWorldLocationAndRotation = function(_, L) requests[#requests + 1] = { x = L.X, y = L.Y } end }
end
local polls = {}
local S
local function world()
  C.start("host", "host", { "friend1" })
  S = C.s
  S.p1 = lord; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  squads, requests, polls = {}, {}, {}
  lord.commandedSquads = {}
  newHelper(); S.hp = hp
  C.m82hostBatch = nil
  C.devLink = { recv = function(recv0, peer) local p = (peer == "friend1") and table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end, rewind = function() end }
end
local seq = 0
local function O(kind, h, x, y) seq = seq + 1; return string.format("%d %.3f O %s %d %d %d 0", seq, T, kind, h, x, y) end
local function sel() local t = {}; for _, e in ipairs(hp.selectedSquads) do t[#t + 1] = e.Value end; table.sort(t); return table.concat(t, ",") end

-- 1* two units of one pass at one spot (the game spread them around it: 92450 and 93550 around 93000)
world(); squad(617, 0); squad(618, 0)
polls[1] = { O("RALLY", 617, 92450, -76000), O("RALLY", 618, 93550, -76000) }
T = T + 0.02; inbox()
check(#requests == 1 and sel() == "617,618" and hp.requestBuild == true, "1* two call-ups of one pass: one helper request with both units (" .. #requests .. " requests, selection " .. sel() .. ")")
check(requests[1] and requests[1].x == 93000 and requests[1].y == -76000, "1* at the centre of their spots (" .. tostring(requests[1] and requests[1].x) .. ")")
check(not (S.rallyQ and next(S.rallyQ)), "1 nothing left waiting")
-- 2 units 60 m apart: two requests (the helper is one slot: the second waits in the queue)
world(); squad(617, 0); squad(618, 0)
polls[1] = { O("RALLY", 617, 90000, -76000), O("RALLY", 618, 96000, -76000) }
T = T + 0.02; inbox()
check(#requests == 1 and sel() == "617" and S.rallyQ and S.rallyQ[618], "2 units 60 m apart: the first called up, the second waits for the helper (" .. sel() .. ")")
-- 3 a unit up already
world(); squad(617, 1); squad(618, 0)
polls[1] = { O("RALLY", 617, 92450, -76000), O("RALLY", 618, 93550, -76000) }
T = T + 0.02; inbox()
check(#requests == 1 and sel() == "618", "3 a unit up already on the host: only the other called up (" .. sel() .. ")")
-- 4 the switch
world(); squad(617, 0); squad(618, 0); C.m82hostBatch = false
polls[1] = { O("RALLY", 617, 92450, -76000), O("RALLY", 618, 93550, -76000) }
T = T + 0.02; inbox()
check(#requests == 1 and sel() == "617" and S.rallyQ and S.rallyQ[618], "4 Coop.m82hostBatch = false: one by one (the second queued) (" .. sel() .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
