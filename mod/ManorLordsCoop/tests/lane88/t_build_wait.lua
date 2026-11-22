-- Desk test of lane 88's fix of the resync in run l88ap (coop_town.lua checkPending): the helper took a friend's BUILD
-- (its requestBuild flag cleared) and its building appeared a tick later; the host looked at once, found nothing,
-- refused (NAK) and the friend removed its own while the host kept one. Now the host waits for it (cfg.buildSeen), and a
-- refused building that still appears is handed to the helper's demolish (a refusal is final).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane88/t_build_wait.lua mod/ManorLordsCoop/Scripts/
local dir = ARG1 or (arg and arg[1]) or "mod/ManorLordsCoop/Scripts/"
if dir:sub(-1) ~= "/" and dir:sub(-1) ~= "\\" then dir = dir .. "/" end
math.tointeger = math.tointeger or function(v) if type(v) == "number" and v == math.floor(v) then return v end; return nil end
table.pack = table.pack or function(...) return { n = select("#", ...), ... } end
table.unpack = table.unpack or unpack

local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end

local NOW = 1000.0
os.clock = function() return NOW end
_G.RegisterHook = function() return 1, 2 end
_G.FName = function(s) return { ToString = function() return s end } end
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end

local P = "/Script/ManorLords.Region:"
local function param(v) return { get = function() return v end } end

local function build(role, name)
  local sent = {}
  local C = {}
  _G.Coop = C
  local mod
  C.register = function(n, m) if n == "town" then mod = m end end
  C.api = {
    un = function(x) return x end,
    valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
    far = function(ax, ay, bx, by, tol) return (ax - bx) ^ 2 + (ay - by) ^ 2 > (tol or 0) ^ 2 end, log = function(f, ...) end, now = function() return NOW end,
    send = function(line) sent[#sent + 1] = line end, isPaused = function() return false end,
    helper = function() return _G.HELPER81 end, btype = function(b) return type(b) == "table" and b.ty or 0 end,
  }
  local function obj(o, a) o.GetAddress = function() return a end; o.IsValid = function() return true end; return o end
  local lord = obj({}, 0x77)
  local hof = obj({ regionUniqueTag = { ToString = function() return "hof" end }, ownerPawn = lord,
    tradeRules = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 },
    target = {}, rule = {}, tax = {}, plim = {}, route = {} }, 0x500)
  local function hookOf(fn, ...)       -- the game's hook fires before the routine, every call, also inside a replay
    local T = C.town; local args = { ... }; local ps = {}
    for i = 1, #args do ps[i] = param(args[i]) end
    T.onHook(P .. fn, param(hof), ps[1], ps[2], ps[3], ps[4])
  end
  function hof:changeTargetInventory(g, v) hookOf("changeTargetInventory", g, v); self.target[g] = v end
  function hof:changeTradeRule(g, v) hookOf("changeTradeRule", g, v); self.rule[g] = v end
  function hof:changeTaxRate(n, v) hookOf("changeTaxRate", n, v); self.tax[n:ToString()] = v end
  function hof:setProductionLimit(g, v) hookOf("setProductionLimit", g, v); self.plim[g] = v end
  function hof:setProductionUnlimited(g) hookOf("setProductionUnlimited", g); self.plim[g] = "off" end
  function hof:unlockOneTradeLevel(g) hookOf("unlockOneTradeLevel", g); self.route[g] = (self.route[g] or 0) + 1 end
  C.s = { role = role, name = name, on = true, p1 = lord, stats = {}, eng = { buildingArr = {}, roads = {}, regions = { hof } } }
  assert(loadfile(dir .. "coop_town.lua"))()
  local T = C.town
  T.reset()
  local K = { C = C, T = T, hof = hof, sent = sent, mod = mod, S = C.s, n = 0 }
  function K.tick(dt) NOW = NOW + (dt or 0.016); mod.tick(C.s, NOW) end
  function K.ticks(sec) local t = 0; while t < sec do K.tick(0.05); t = t + 0.05 end end
  function K.line(origin, n, act, ...)                      -- a T line from the host's file
    local w = { "1", "0.000", "T", origin, tostring(n), act, ... }
    mod.onMessage(C.s, role == "host" and origin or "host", "T", w, table.concat(w, " "))
  end
  function K.townLines() local c = 0; for _, l in ipairs(sent) do if l:match("^T ") then c = c + 1 end end; return c end
  function K.last() return sent[#sent] or "" end
  function K.clear() for i = #sent, 1, -1 do sent[i] = nil end end
  K.ticks(0.2)                                               -- hooks registered, p1 known
  K.clear()
  return K
end
local function has(K, pat) for _, l in ipairs(K.sent) do if l:find(pat, 1, true) then return true end end; return false end
local function naks(K) local n = 0; for _, l in ipairs(K.sent) do if l:find(" NAK ", 1, true) then n = n + 1 end end; return n end
local KEY = "18,103454,-84378,3027"


local function bobj(t, x, y)
  return { ty = t, IsValid = function() return true end, GetAddress = function() return 0x9000 + t end, K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end, K2_GetActorRotation = function() return { Yaw = 0, Pitch = 0, Roll = 0 } end }
end
local function pend(K)
  _G.HELPER81 = { IsValid = function() return true end, requestBuild = false, silver = 0, placeBuilding = 0, demolishRequests = {} }
  K.T.pend = { t0 = NOW, e = { t = 18, x = 103454, y = -84378 }, job = { act = "BUILD", origin = "friend1", n = 900, t = NOW, from = "friend1" }, cost = 0, hpre = 0 }
end
print("1: the building appears 0.1 s after the helper took the request")
do
  local K = build("host", "host")
  pend(K)
  K.tick(0.05)
  local early = naks(K)
  K.tick(0.05); K.S.eng.buildingArr[1] = bobj(18, 103454, -84378)
  K.ticks(0.3)
  check(early == 0 and naks(K) == 0 and K.T.results["friend1:900"] == "ok", "not refused: the host waited and found it (result " .. tostring(K.T.results["friend1:900"]) .. ")")
end
print("2: no building at all: refused after the wait")
do
  local K = build("host", "host")
  pend(K)
  K.ticks(2.0)
  check(naks(K) == 1 and K.T.results["friend1:900"] ~= "ok", "refused (NAK) once the wait is over")
  print("3: ... and a building that appears 1 s after the refusal is handed to the helper's demolish")
  K.S.eng.buildingArr[1] = bobj(18, 103454, -84378)
  K.ticks(0.3)
  check(#_G.HELPER81.demolishRequests == 1, "the late building is on the helper's demolish list (" .. #_G.HELPER81.demolishRequests .. ")")
end
-- ---------------------------------------------------------------- round 13: the whole class (one shared wait, T.lateWait)
local ADDR = 0xA000
local function obj2(t, x, y)            -- a building with its own address; o.dead = true makes it invalid (destroyed)
  ADDR = ADDR + 16; local a = ADDR
  local o = { ty = t, fieldBorderPoints = {}, FieldPoints = {}, field_numSown = 1, field_numUnplowed = 0 }
  o.IsValid = function() return not o.dead end; o.GetAddress = function() return a end
  o.K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end
  o.K2_GetActorRotation = function() return { Yaw = 0, Pitch = 0, Roll = 0 } end
  o.GetType = function() return t end; o.SetupBuilding = function() end
  o.GetFName = function() return { ToString = function() return "B" .. a end } end
  return o
end
local function robj(pts)
  ADDR = ADDR + 16; local a = ADDR
  local r = { }
  r.IsValid = function() return not r.dead end; r.GetAddress = function() return a end
  r.GetFName = function() return { ToString = function() return "R" .. a end } end
  r.Spline = { GetNumberOfSplinePoints = function() return #pts end, GetLocationAtSplinePoint = function(_, i) return pts[i + 1] end }
  return r
end
local function helper2(K)
  local h = { requestBuild = false, silver = 0, placeBuilding = 0, demolishRequests = {}, roadPoints = {}, fieldSmoothPoints = {}, FieldPoints = {} }
  h.IsValid = function() return true end; h.GetAddress = function() return 0x4444 end
  h.roadPoints.Empty = function(self) for i = #self, 1, -1 do self[i] = nil end end
  h.fieldSmoothPoints.Empty = h.roadPoints.Empty
  h.dummyRoad = { Spline = { ClearSplinePoints = function() end, AddSplinePoint = function() end } }
  h.setRoadMode = function() end; h.setFieldMode = function() end
  h.bbox = { K2_SetWorldLocationAndRotation = function() end }
  _G.HELPER81 = h
  K.S.eng.getBuildingData = function() return { constructionCost = 0 } end
  K.T.cfg.placeGate = "off"; K.T.cfg.areaGate = "off"
  return h
end
local function res(K, tag) return tostring(K.T.results[tag]) end

print("4: a move: the copy is there, the old building leaves the world list 0.3 s later: not refused")
do
  local K = build("host", "host"); local h = helper2(K)
  local old = obj2(18, 100000, -80000); K.S.eng.buildingArr[1] = old
  K.T.pend = { kind = "place", t0 = NOW, e = { t = 18, x = 103454, y = -84378 }, old = old, job = { act = "MOVE", origin = "friend1", n = 904, t = NOW, from = "friend1" }, cost = 0, hpre = 0 }
  K.tick(0.05); K.S.eng.buildingArr[2] = obj2(18, 103454, -84378)
  K.ticks(0.3); old.dead = true; table.remove(K.S.eng.buildingArr, 1)
  K.ticks(0.3)
  check(naks(K) == 0 and res(K, "friend1:904") == "ok", "the move is ok (" .. res(K, "friend1:904") .. "), NAKs " .. naks(K))
  check(K.T.late and K.T.late.place and K.T.late.place.n == 1, "the lateness was kept (place: " .. tostring(K.T.late and K.T.late.place and K.T.late.place.max) .. " ms)")
end
print("5: a move with no copy: refused, and no refusal watch (the friend's repair takes the host's world)")
do
  local K = build("host", "host"); local h = helper2(K)
  local old = obj2(18, 100000, -80000); K.S.eng.buildingArr[1] = old
  K.T.pend = { kind = "place", t0 = NOW, e = { t = 18, x = 103454, y = -84378 }, old = old, job = { act = "MOVE", origin = "friend1", n = 905, t = NOW, from = "friend1" }, cost = 0, hpre = 0 }
  K.ticks(2.0)
  check(naks(K) == 1 and not (K.T.nak and #K.T.nak > 0), "refused once, no watch (" .. tostring(K.T.nak and #K.T.nak) .. ")")
end
print("6: a refused building, then the friend's second BUILD for the same place: the watch must not remove the new one")
do
  local K = build("host", "host"); local h = helper2(K)
  K.T.pend = { kind = "place", t0 = NOW, e = { t = 18, x = 103454, y = -84378 }, job = { act = "BUILD", origin = "friend1", n = 906, t = NOW, from = "friend1" }, cost = 0, hpre = 0 }
  K.ticks(2.0)
  check(naks(K) == 1 and K.T.nak and #K.T.nak == 1, "refused, watched")
  K.line("friend1", 907, "BUILD", "18,103454.00,-84378.00,3027.00,0.0")
  K.tick(0.05)
  check(h.requestBuild == true and K.T.pend ~= nil, "the second click went to the helper (" .. tostring(K.T.pend and K.T.pend.kind) .. ")")
  check(not (K.T.nak and #K.T.nak > 0), "the old watch was dropped")
  h.requestBuild = false; K.S.eng.buildingArr[1] = obj2(18, 103454, -84378)
  K.ticks(0.5)
  check(res(K, "friend1:907") == "ok" and #h.demolishRequests == 0, "the second building stands (" .. res(K, "friend1:907") .. ", demolish list " .. #h.demolishRequests .. ")")
end
local P3 = "0.00,0.00,0.00|500.00,0.00,0.00|900.00,300.00,0.00"
local pts3 = { { X = 0, Y = 0, Z = 0 }, { X = 500, Y = 0, Z = 0 }, { X = 900, Y = 300, Z = 0 } }
print("7: a road the call does not return, in the road list 0.2 s later: not refused")
do
  local K = build("host", "host"); local h = helper2(K)
  h.commitRoad = function() return nil end
  K.line("friend1", 908, "ROAD", P3)
  K.ticks(0.2); K.S.eng.roads[1] = robj(pts3)
  K.ticks(0.3)
  check(naks(K) == 0 and res(K, "friend1:908") == "ok", "road ok (" .. res(K, "friend1:908") .. ")")
  print("8: ... removed (ROADDEL), and gone from the road list 0.3 s later: ok")
  h.removeRoad = function() end
  K.line("friend1", 909, "ROADDEL", "0,0,900,300")
  K.ticks(0.3); K.S.eng.roads[1].dead = true; K.S.eng.roads[1] = nil
  K.ticks(0.3)
  check(naks(K) == 0 and res(K, "friend1:909") == "ok", "road removal ok (" .. res(K, "friend1:909") .. ")")
end
print("9: a road removal the game never makes: logged (t_roadStill), not refused; refused with cfg.roadDelRefuse")
do
  local K = build("host", "host"); local h = helper2(K)
  K.S.eng.roads[1] = robj(pts3); h.removeRoad = function() end
  K.line("friend1", 910, "ROADDEL", "0,0,900,300")
  K.ticks(9.0)
  check(naks(K) == 0 and K.S.stats.t_roadStill == 1, "logged, not refused (" .. res(K, "friend1:910") .. ")")
  K.T.cfg.roadDelRefuse = true
  K.line("friend1", 914, "ROADDEL", "0,0,900,300")
  K.ticks(9.0)
  check(naks(K) == 1 and res(K, "friend1:914"):find("still there", 1, true) ~= nil, "with cfg.roadDelRefuse: refused (" .. res(K, "friend1:914") .. ")")
end
print("10: a field the call does not return, in the building list 0.2 s later: not refused, corners written")
do
  local K = build("host", "host"); local h = helper2(K)
  h.commitField = function() return nil end
  local smooth = "0.00,0.00,0.00|1000.00,0.00,0.00|1000.00,1000.00,0.00|0.00,1000.00,0.00"
  K.line("friend1", 911, "FIELD", "500.00,500.00,0.00", "0.0,0.0,0.0", "1", smooth, smooth, "0")
  K.ticks(0.2); local f = obj2(5, 500, 500); K.S.eng.buildingArr[1] = f
  K.ticks(0.3)
  check(naks(K) == 0 and res(K, "friend1:911") == "ok" and #f.fieldBorderPoints == 4, "field ok (" .. res(K, "friend1:911") .. ", corners " .. #f.fieldBorderPoints .. ")")
end
print("11: a demolish still in the helper's list at 3 s and gone at 4 s: not refused")
do
  local K = build("host", "host"); local h = helper2(K)
  local b = obj2(18, 103454, -84378); K.S.eng.buildingArr[1] = b
  K.line("friend1", 912, "DEMOLISH", "18,103454,-84378,0")
  K.tick(0.05)
  check(#h.demolishRequests == 1 and K.T.pend and K.T.pend.kind == "demolish", "on the helper's list, pending")
  K.ticks(4.0); h.demolishRequests[1] = nil; b.dead = true; K.S.eng.buildingArr[1] = nil
  K.ticks(0.3)
  check(naks(K) == 0 and res(K, "friend1:912") == "ok", "demolish ok (" .. res(K, "friend1:912") .. ")")
end
print("12: a demolish that left the helper's list but the building stays: refused after the wait")
do
  local K = build("host", "host"); local h = helper2(K)
  local b = obj2(18, 103454, -84378); K.S.eng.buildingArr[1] = b
  K.line("friend1", 913, "DEMOLISH", "18,103454,-84378,0")
  K.tick(0.05); h.demolishRequests[1] = nil
  K.ticks(4.0)
  check(naks(K) == 0, "not refused before 3 s + the wait")
  K.ticks(1.0)
  check(naks(K) == 1, "refused (" .. res(K, "friend1:913") .. ")")
end
print("13: (the sender's side, l88B6) the game's build event came before the building: looked for, then sent")
do
  local K = build("friend", "friend1"); helper2(K)
  local D = K.T.defs.BUILD
  local rec = { k = "BUILD", late = true, bt = 18, x = 96154, y = -84178, n0 = 0, t = K.T.vt or 0 }
  local r1 = D.ready(K.S, rec)
  check(r1 == "wait", "no building yet: wait (" .. tostring(r1) .. ")")
  K.S.eng.buildingArr[1] = obj2(18, 96154, -84178)
  local r2 = D.ready(K.S, rec)
  check(type(r2) == "string" and r2:find("^18,96154") ~= nil and K.S.stats.t_buildLate == 1, "the building came: its line (" .. tostring(r2) .. ")")
  local rec2 = { k = "BUILD", late = true, bt = 18, x = 50000, y = 50000, n0 = 1, t = (K.T.vt or 0) - 2.0 }
  local r3, why = D.ready(K.S, rec2)
  check(r3 == nil and tostring(why):find("none came", 1, true) ~= nil, "none came within the wait: not sent, said so")
end
print(string.format("RESULT %d passed, %d failed", pass, fail))
if fail > 0 then error("FAIL") end
