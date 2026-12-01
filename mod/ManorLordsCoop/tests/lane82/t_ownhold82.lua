-- Desk test (lane 82, task 82i): OWNHOLD's Lua side (coop.lua C.m82fn.ownTick, C.m82fn.ownGo and the mirror's hands-off
-- for a held order). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_ownhold82.lua <an empty folder> [<another coop.lua>]
-- Every case fails with rel-0.2.9's coop.lua (2268caf0: no such steps).
--   1 ON once; the table: the player's lord and his militia units the host's latest full list names (not another
--     lord's, not a mercenary, not one the host does not list); the same table again only after 0.5 s; none while the
--     host's state does not flow
--   2 the switch off (Coop.m82ownHold = false) and a load (C.hold): OFF; a native piece without OWNHOLD, or one that says
--     unavailable: nothing more sent
--   3 TAKE when the send-home button was pressed, when the lord's switchTab came (build() raises it right after its
--     rally call), when his rally tool closed, and every second; not otherwise
--   4 the held clicks sent as his orders: O RALLY for each unit at the click's place (the host's numbers), O HOME; a unit
--     not his is not sent
--   5 ownGo: a held call-up once the host's unit is up and this copy's at home; a held send-home once the host's is home
--     and this copy's up; not after 8 s; not with the switch off
--   6 the mirror: a held call-up the host has done is called up here in that look although his other order was 0.5 s
--     ago and a button was pressed 0.2 s ago (the hands-off kept it before: the control); a held send-home likewise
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
local F = C.m82fn or {}
check(type(F.ownTick) == "function" and type(F.ownGo) == "function", "coop.lua gives the desk test ownTick and ownGo")
local ownTick, ownGo = F.ownTick or function() end, F.ownGo or function() return false end
local mirror = (C.mil82 or {}).mirror or function() end
local addr = 100
local function obj(o) o = o or {}; addr = addr + 8; local a = addr; o.GetAddress = o.GetAddress or function() return a end; o.IsValid = function() return true end; return o end
local squads = {}
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
function sc:CanRallySquad(k) return true end
function sc:RequestDisbandSquad(k) local s = squads[k.Value]; if s then s.rallyingStatus = 0 end end
local region = obj({ getAllAvailableRecruits = function() return {} end, redistributeMilitiaRecruits = function() end })
local lord = obj({ commandedSquads = {}, getClosestOwnedRegion = function() return region end })
local function squad(h, rs, typ, n)
  local arr = {}; for i = 1, n or 0 do arr[i] = obj({ workerFamilyID = 90, UniqueID = 1000 + i, DisplayName = { ToString = function() return "In" .. i end } }) end
  squads[h] = { ownerPawn = lord, squadType = typ or 1, rallyingStatus = rs, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = arr, originRegion = region }
  return squads[h]
end
local sent, asks, orders, status, reply = {}, {}, {}, nil, "n=0"
local S
local function world(item)
  C.start("friend", "friend1", {})
  S = C.s
  S.p1 = obj({ commandedSquads = {}, placeBuilding = 0, GetAddress = function() return 2079230055048 end }); S.sc = sc; S.eng = obj({ gameSpeed = 4.0, unitArr = {} })
  S.host, S.mine, S.mir, S.seenT, S.l2h, S.localOrderT = {}, {}, {}, {}, {}, {}
  S.worldT = T - 10; S.worlds = (S.worlds or 0) + 1; S.lastFullT = T - 0.2
  squads, sent, asks, orders, reply = {}, {}, {}, {}, "n=0"
  status = { items = { OWNHOLD = item or { state = "off", why = "listed=0" } } }
  C.patch = C.patch or {}
  C.patch.fn = function() end
  C.patch.send = function(line) sent[#sent + 1] = line; if line == "OWNHOLD ON" and status.items.OWNHOLD then status.items.OWNHOLD.state = "on" end; return true end
  C.patch.tick = function() end
  C.patch.status = function() return status end
  C.patch.ask = function(cmd, rest) asks[#asks + 1] = cmd .. " " .. rest; local r = reply; reply = "n=0"; return r end
  C.orderSent = function(seq, line) orders[#orders + 1] = line end
  C.hold = nil; C.m82ownHold = nil; C.m82ownGo = nil
end
local function lastSet() for i = #sent, 1, -1 do if sent[i]:find("^OWNHOLD SET") then return sent[i] end end; return nil end

-- 1 the table
world(); squad(31, 0, 1, 7); squad(32, 2, 1, 6); squad(40, 0, 1, 5); squad(55, 1, 2, 30); squad(66, 0, 1, 4)
S.mine[31], S.mine[32], S.mine[55], S.mine[66] = true, true, true, true          -- 40: another lord's; 55: a mercenary; 66: not listed
S.seenT[31], S.seenT[32], S.seenT[40], S.seenT[55] = T - 0.2, T - 0.2, T - 0.2, T - 0.2; S.seenT[66] = T - 5
T = T + 0.02; ownTick(S, T)
check(sent[1] == "OWNHOLD ON" and lastSet() == "OWNHOLD SET 2079230055048 31,32", "1 ON, then the table: the lord and his listed militia 31, 32 (" .. tostring(lastSet()) .. ")")
local n0 = #sent; T = T + 0.1; ownTick(S, T)
check(#sent == n0, "1 the same table 0.1 s later: nothing sent")
T = T + 0.45; ownTick(S, T)
check(#sent == n0 + 1 and lastSet() == "OWNHOLD SET 2079230055048 31,32", "1 the same table again after 0.5 s (the lease)")
S.seenT[31], S.seenT[32], S.seenT[66] = T, T, T; S.lastFullT = T; T = T + 0.02; ownTick(S, T)
check(lastSet() == "OWNHOLD SET 2079230055048 31,32,66", "1 the host lists 66 now: sent at once")
n0 = #sent; S.lastFullT = T - 1.5; T = T + 0.6; ownTick(S, T)
check(#sent == n0, "1 the host's state not flowing (no full list for 1.5 s): the table not renewed (the native lease lapses)")
local on = 0; for _, l in ipairs(sent) do if l == "OWNHOLD ON" then on = on + 1 end end
check(on == 1, "1 ON sent once")
-- 1b (task 82j) a DLL that takes his militia list (its OWNHOLD line has split=, 0.9.38): the SET also names all his
-- militia units this copy has, listed or not (66 not listed yet): a mixed selection with 66 is then not split natively
world({ state = "off", why = "listed=0 lease=- split=0" }); squad(31, 0, 1, 7); squad(32, 2, 1, 6); squad(55, 1, 2, 30); squad(66, 0, 1, 4)
S.mine[31], S.mine[32], S.mine[55], S.mine[66] = true, true, true, true
S.seenT[31], S.seenT[32], S.seenT[55] = T - 0.2, T - 0.2, T - 0.2; S.seenT[66] = T - 5
T = T + 0.02; ownTick(S, T)
check(lastSet() == "OWNHOLD SET 2079230055048 31,32 31,32,66", "1b a 0.9.38 DLL: the listed militia and all his militia (" .. tostring(lastSet()) .. ")")
-- 2 the switch, a load, no item, unavailable
C.m82ownHold = false; T = T + 0.02; ownTick(S, T)
check(sent[#sent] == "OWNHOLD OFF", "2 Coop.m82ownHold = false: OFF")
n0 = #sent; local k0 = #asks; T = T + 1; ownTick(S, T)
check(#sent == n0 and #asks == k0, "2 off: nothing more sent, nothing taken")
C.m82ownHold = nil; S.lastFullT = T; T = T + 0.02; ownTick(S, T)
check(sent[#sent]:find("^OWNHOLD SET") ~= nil and sent[#sent - 1] == "OWNHOLD ON", "2 the switch back: ON and the table")
C.hold = true; T = T + 0.02; ownTick(S, T)
check(sent[#sent] == "OWNHOLD OFF", "2 a load (hold): OFF")
world(); status.items = {}; T = T + 0.02; ownTick(S, T); T = T + 1; ownTick(S, T)
check(#sent == 0 and #asks == 0, "2 a native piece without OWNHOLD: nothing sent")
world({ state = "unavailable", why = "another game build" }); T = T + 0.02; ownTick(S, T); T = T + 11; ownTick(S, T)
check(#sent == 0 and #asks == 0, "2 OWNHOLD unavailable: nothing sent, nothing taken")
-- 3 the take's triggers
world(); squad(31, 2, 1, 7); S.mine[31] = true; S.seenT[31] = T
T = T + 0.02; ownTick(S, T); local a0 = #asks
T = T + 0.1; ownTick(S, T)
check(#asks == a0, "3 no trigger: nothing taken")
S.disbandT = T; T = T + 0.02; ownTick(S, T)
check(#asks == a0 + 1 and asks[#asks] == "OWNHOLD TAKE", "3 the send-home button pressed: taken (" .. tostring(asks[#asks]) .. ")")
T = T + 0.02; ownTick(S, T)
check(#asks == a0 + 1, "3 the same press: not again")
S.p1.placeBuilding = 53; T = T + 0.02; ownTick(S, T); T = T + 0.02; ownTick(S, T)
check(#asks == a0 + 1, "3 the rally tool open: not yet")
S.p1.placeBuilding = 0; T = T + 0.02; ownTick(S, T)
check(#asks == a0 + 2, "3 the rally tool closed (his click, or he left it): taken")
T = T + 1.05; ownTick(S, T)
check(#asks == a0 + 3, "3 a second without a trigger: taken (the safety net)")
-- 3b the lord's switchTab (build() raises it right after its rally call): a hook marks it, taken in the next tick
local hooks = {}
_G.RegisterHook = function(path, fn) hooks[path] = fn; return 1, 2 end
_G.__coop_own82_tab = nil
T = T + 3.1; ownTick(S, T); local a1 = #asks
local tabFn = hooks["/Game/CPP_BP/MyPawnCPP_BP3.MyPawnCPP_BP3_C:switchTab"]
check(type(tabFn) == "function", "3b the lord's switchTab hooked")
T = T + 0.02; ownTick(S, T)
check(#asks == a1, "3b no switchTab: not taken")
if tabFn then tabFn() end; T = T + 0.02; ownTick(S, T)
check(#asks == a1 + 1, "3b switchTab raised (the click's frame): taken in the next tick")
T = T + 0.02; ownTick(S, T)
check(#asks == a1 + 1, "3b the same switchTab: not again")
_G.RegisterHook = nil
-- 4 the held clicks sent as orders
world(); squad(31, 0, 1, 7); squad(32, 0, 1, 6); squad(7, 0, 1, 9); S.mine[31], S.mine[32] = true, true; S.seenT[31], S.seenT[32] = T, T
S.l2h[31] = 131
T = T + 0.02; ownTick(S, T)
reply = "n=3 R/1795687559607/31,32/92450.5,-76000.0,10.0 H/1795687560607/32 R/1795687561607/7/1.0,2.0,3.0"
S.disbandT = T; T = T + 0.02; ownTick(S, T)
check(#orders == 3 and orders[1] == "O RALLY 131 92450 -76000 10" and orders[2] == "O RALLY 32 92450 -76000 10" and orders[3] == "O HOME 32",
      "4 O RALLY for 31 (the host's 131) and 32 at the click's place, O HOME 32; nothing for 7 (not his) (" .. table.concat(orders, " | ") .. ")")
check(S.ownHoldT and S.ownHoldT[31] and S.ownHoldT[31].kind == "R" and S.ownHoldT[32].kind == "H" and S.ownHoldT[7] == nil, "4 the held orders kept (31 a call-up; 32 its last, a send-home)")
-- 5 ownGo
world(); squad(31, 0, 1, 7); squad(32, 2, 1, 6); S.mine[31], S.mine[32] = true, true
S.ownHoldT = { [31] = { kind = "R", t = T - 0.3 }, [32] = { kind = "H", t = T - 0.3 } }
check(ownGo(S, 31, { h = 31, rs = 1, n = 7 }, T) == true, "5 a held call-up, the host's unit up, this copy's at home: go")
check(ownGo(S, 31, { h = 31, rs = 0, n = 0 }, T) == false, "5 a held call-up, the host's unit still home: no")
check(ownGo(S, 32, { h = 32, rs = 0, n = 0 }, T) == true, "5 a held send-home, the host's unit home, this copy's up: go")
check(ownGo(S, 32, { h = 32, rs = 2, n = 6 }, T) == false, "5 a held send-home, the host's unit still up: no")
squads[31].rallyingStatus = 1
check(ownGo(S, 31, { h = 31, rs = 1, n = 7 }, T) == false, "5 this copy's unit up already: no")
C.m82ownGo = false
check(ownGo(S, 32, { h = 32, rs = 0, n = 0 }, T) == false, "5 Coop.m82ownGo = false: no")
C.m82ownGo = nil
check(ownGo(S, 32, { h = 32, rs = 0, n = 0 }, T + 9) == false and S.ownHoldT[32] == nil, "5 9 s after the held order: no, forgotten")
-- 6 the mirror's hands-off for the player's own unit
local function mirrorCase(held, kind)
  world(); squad(31, kind == "R" and 0 or 2, 1, kind == "R" and 0 or 7); S.mine[31] = true; S.mir[31] = {}
  S.rsSeen = { [31] = kind == "R" and 0 or 2 }; S.localOrderT[31] = T - 0.5; S.btnT = T - 0.2
  S.host[31] = kind == "R" and { h = 31, rs = 1, n = 7, tx = 92450, ty = -76000, tz = 0, cx = 0, cy = 0 } or { h = 31, rs = 0, n = 0, tx = 0, ty = 0, tz = 0, cx = 0, cy = 0 }
  S.ownHoldT = held and { [31] = { kind = kind, t = T - 0.3 } } or nil
  S.callQ, S.homeQ = nil, nil
  T = T + 0.02; local ok, e = pcall(mirror, S.host[31])
  if not ok then print("  mirror error: " .. tostring(e)) end
  return S.callQ and S.callQ[31] ~= nil, S.homeQ and S.homeQ[31] ~= nil, S.mir[31] and S.mir[31].br
end
local q, hq, br = mirrorCase(false, "R")
check(not q and br == "own", "6 control: no held order, his other order 0.5 s ago: the mirror keeps its hands off (" .. tostring(br) .. ")")
q, hq, br = mirrorCase(true, "R")
check(q == true, "6 a held call-up the host has done: called up here in that look (queued with the lord's others) (" .. tostring(br) .. ")")
q, hq, br = mirrorCase(false, "H")
check(not hq, "6 control: a send-home with no held order: hands off (" .. tostring(br) .. ")")
q, hq, br = mirrorCase(true, "H")
check(hq == true, "6 a held send-home the host has done: sent home here (the 0.6 s wait for the kit) (" .. tostring(br) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
