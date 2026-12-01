-- Desk test (lane 82, task 82e; research/2026-11-10-game-probe/lanes/lane_s21_82/design_m82_lists.txt): A FRIEND'S
-- MILITIA LISTS ARE THE HOST'S. The host sends each militia unit's assigned and equipped recruits by mark (ML lines);
-- a friend whose lists of a unit at home differ gives every man of the region the host's unit (assignedSquadID) and lets
-- the region's own deal run again (listTick, dealAsHost), and does the same right before it follows a host call-up
-- (listsBeforeCall). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_lists82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given: the fail count on an older file). The region's deal is the test's
-- own, after the game's as read in the game file: it empties the lists of the region's militia units at home, keeps
-- every resident in the unit his assignedSquadID names (in the residents' order) and gives the kit to the first men
-- of each unit (a unit's kit count is the test's). The cases marked * fail with rel-0.2.9's coop.lua (e7005004).
--   1* host: a militia unit's lists go out by mark in the game's order; not again unchanged; at once at a call-up; a
--      change goes out at the next look a second on; a retinue's too (task 82f); none with Coop.m82lists = false
--   2* friend: ML read: the host's lists, and the last lists at home kept while the unit is up
--   3  friend: lists equal: no deal
--   4* friend: other men here: after 0.3 s settled, the men given the host's units and one deal: the host's lists
--   5* friend: not settled (the host's line just came, or this copy's unit just home): no deal yet; then the deal
--   6* friend: still other after a deal (the kit not back here): again only a second later, at most 8 times; a new
--      host line starts the count again
--   7* friend: a man here in a unit at home that the host's units do not hold gets none; a man in a unit up here is left;
--      a man named by the host who is not here is counted
--   8* friend: the host's call-up of a unit at home here with other men: dealt before this copy's call-up, at most every
--      0.25 s; through the mirror's own call-up step
--   9  friend: Coop.m82lists = false: no deal; Coop.m82listsCall = false: no deal before a call-up
--  10* friend, the names step: a man the host called for the unit who joined here first stays up to 3 s (game speed 4;
--      12 s at speed 1: task 82f); the host's
--      named men join up to its head count; Coop.m82early = false: out at once (as before)
--  11* friend: a man named on the host and not here (a new family) with the counts the host's: no further deal
--  12* friend: such a region is tried again when this copy's own lists change since
--  13* friend: hands off for 3 s after the lord's number of units changed here
--  14* friend (task 82g item 3): the player's own call-up made here, its echo come and the host's names after his order:
--      the names step takes in the host's named man who did not come here; not before the host's names; not with
--      Coop.m82ownCall = false (82g's fail list is against rel-0.2.9's coop.lua, 9ec42436)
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
local nextA = 0x7000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function vec(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end
local function man(fam, name, asg)
  return obj({ UniqueID = fam * 100 + #name, dead = false, workerFamilyID = fam, DisplayName = { ToString = function() return name end },
               assignedSquadID = { Value = asg or 0 }, realPos = vec(), dir = vec(1, 0, 0) })
end
local function marks(list) local t = {}; for _, u in ipairs(list) do t[#t + 1] = tostring(u.workerFamilyID) .. "." .. u.DisplayName:ToString() end; return table.concat(t, ",") end

-- ======================================================================== PART 1: the host's lines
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
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local eng = obj({ unitArr = {}, gameSpeed = 1.0 })
local squads = {}
local function squad(h, kind, as, eq)
  squads[h] = { unitType = { ToString = function() return kind == 3 and "retinue" or "spearMilitia" end }, ownerPawn = lord, unitArr = {}, Control = 0,
                targetSquad = { Value = 0 }, TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0,
                activeSkills = {}, WeightedCenter = vec(100, 200), isEngaged = false, rallyingStatus = 0, squadType = kind,
                assignedRecruits = as or {}, equippedRecruits = eq or {} }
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
local function mlOf(lines, h) local r = {}; for _, l in ipairs(lines) do if l:sub(1, 3 + #tostring(h) + 1) == "ML " .. h .. " " then r[#r + 1] = l end end; return r end
local a1, a2, a3, a4 = man(1, "Ann"), man(2, "Bert"), man(3, "Cuno"), man(4, "Dirk")
local mil = squad(500, 1, { a1, a2, a3, a4 }, { a1, a2 })
local ret = squad(501, 3, { man(7, "Ret") }, { man(7, "Ret") })
local p0 = passOf(true)
local m0 = mlOf(p0, 500)
check(#m0 == 1 and m0[1] == "ML 500 0 1.Ann,2.Bert,3.Cuno,4.Dirk 1.Ann,2.Bert", "1* host: a militia unit's lists by mark, in the game's order (" .. tostring(m0[1]) .. ")")
check(#mlOf(p0, 501) == 1, "1* host (task 82f): a retinue's lists go out too (" .. tostring(mlOf(p0, 501)[1]) .. ")")
local p1 = passOf(true)
check(#mlOf(p1, 500) == 0, "1 host: unchanged: not again")
mil.equippedRecruits = { a1, a2, a3 }
local p2 = passOf(true, 0.5)
local p3 = passOf(true, 0.6)
local m3 = mlOf(p3, 500)
check(#mlOf(p2, 500) + #m3 == 1 and (m3[1] or mlOf(p2, 500)[1]) == "ML 500 0 1.Ann,2.Bert,3.Cuno,4.Dirk 1.Ann,2.Bert,3.Cuno", "1* host: a changed list goes out at the next look a second on")
passOf(true, 4.0); passOf(true, 4.0)
mil.rallyingStatus = 1; mil.assignedRecruits = { a1, a2, a3 }
local p4 = passOf(false, 0.05)
local m4 = mlOf(p4, 500)
check(#m4 == 1 and m4[1] == "ML 500 1 1.Ann,2.Bert,3.Cuno 1.Ann,2.Bert,3.Cuno", "1* host: at a call-up at once, in the partial line (" .. tostring(m4[1]) .. ")")
C.m82lists = false
mil.rallyingStatus = 0; mil.equippedRecruits = { a1 }
local p5 = passOf(true, 1.2)
check(#mlOf(p5, 500) == 0, "1 host: Coop.m82lists = false: no list line")
C.m82lists = nil

-- ======================================================================== PART 2: the friend
local Mi = C.mil82
check(type(Mi) == "table" and type(Mi.listTick) == "function" and type(Mi.dealAsHost) == "function" and type(Mi.listsBeforeCall) == "function", "* friend: coop.lua gives the desk test listTick, dealAsHost and listsBeforeCall")
-- (the friend's cases call through these: with an older coop.lua they do nothing and the cases fail, not stop)
local LT = function(...) if Mi.listTick then return Mi.listTick(...) end end
local LB = function(...) if Mi.listsBeforeCall then return Mi.listsBeforeCall(...) end end
local deals, kit, room = 0, {}, {}
local fsquads = {}
local region = obj({ residents = {}, regionUniqueTag = { ToString = function() return "hof" end } })
-- the game's deal as read (4c67770): units at home emptied; every resident kept in the unit his assignedSquadID names,
-- in the residents' order (room permitting); the kit to the first men of each unit (kit[h] of them)
function region:redistributeMilitiaRecruits()
  deals = deals + 1
  for h, s in pairs(fsquads) do if s.originRegion == self and s.squadType == 1 and s.rallyingStatus == 0 then s.assignedRecruits = {}; s.equippedRecruits = {} end end
  for _, u in ipairs(self.residents) do
    local s = fsquads[u.assignedSquadID.Value]
    if s and s.originRegion == self and s.squadType == 1 and s.rallyingStatus == 0 and #s.assignedRecruits < 18 then s.assignedRecruits[#s.assignedRecruits + 1] = u end
  end
  -- men in no unit: into the units with room (room[h] of them; none unless a case sets it), in the residents' order
  for _, u in ipairs(self.residents) do
    if u.assignedSquadID.Value == 0 then
      for h, s in pairs(fsquads) do
        if s.originRegion == self and s.squadType == 1 and s.rallyingStatus == 0 and #s.assignedRecruits < (room[h] or 0) then s.assignedRecruits[#s.assignedRecruits + 1] = u; break end
      end
    end
  end
  for h, s in pairs(fsquads) do if s.originRegion == self and s.squadType == 1 and s.rallyingStatus == 0 then for i = 1, math.min(kit[h] or 0, #s.assignedRecruits) do s.equippedRecruits[i] = s.assignedRecruits[i] end end end
end
local fsc = obj({})
function fsc:IsValidSquad(k) return fsquads[k.Value] ~= nil end
function fsc:GetSquad(k) return fsquads[k.Value] end
function fsc:GetUnitCount(k) local s = fsquads[k.Value]; return s and #s.unitArr or 0 end
function fsc:CanRallySquad() return true end
local flord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local function fsquad(h, rs)
  fsquads[h] = { unitType = { ToString = function() return "spearMilitia" end }, ownerPawn = flord, unitArr = {}, Control = 0,
                 targetSquad = { Value = 0 }, TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0,
                 activeSkills = {}, WeightedCenter = vec(100, 200), isEngaged = false, rallyingStatus = rs or 0, squadType = 1,
                 originRegion = region, assignedRecruits = {}, equippedRecruits = {} }
  return fsquads[h]
end
local polls = {}
C.devLink = { recv = function() local p = table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end }
local seqN = 0
local function ML(h, rs, a, e) seqN = seqN + 1; return string.format("%d %.3f ML %d %d %s %s", seqN, T, h, rs, a ~= "" and a or "-", e ~= "" and e or "-") end
local function feed(lines) polls[#polls + 1] = lines; T = T + 0.02; C.s.pawnsT = T; C.friendInboxFn() end
local logs = {}
local function world()
  C.start("friend", "friend1", {})
  local F = C.s
  F.p1 = flord; F.sc = fsc; F.eng = obj({ unitArr = {}, gameSpeed = 1.0 })
  F.pawns = { flord }; F.pawnsT = 1e9
  F.mir, F.host, F.mine = {}, {}, {}
  fsquads = {}; polls = {}; deals = 0; kit = { [617] = 2, [618] = 2 }; room = {}
  C.m82lists, C.m82listsCall = nil, nil
  return F
end
-- the men of the region, in the residents' order; the host: 617 = Ann, Bert, Cuno (kit Ann, Bert); 618 = Dirk, Emil, Fritz (kit Dirk, Emil)
local men
local function town(asgHere)
  men = { man(1, "Ann"), man(2, "Bert"), man(3, "Cuno"), man(4, "Dirk"), man(5, "Emil"), man(6, "Fritz"), man(7, "Gerd") }
  for i, u in ipairs(men) do u.assignedSquadID.Value = asgHere[i] or 0 end
  region.residents = men
end
local HOST617 = { "1.Ann,2.Bert,3.Cuno", "1.Ann,2.Bert" }
local HOST618 = { "4.Dirk,5.Emil,6.Fritz", "4.Dirk,5.Emil" }
local function eqHost(h, hl) local s = fsquads[h]; return marks(s.assignedRecruits) == hl[1] and marks(s.equippedRecruits) == hl[2] end

-- 2* the ML lines read
local F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 618, 618, 618, 0 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
local L = F.hostLists and F.hostLists[617]
check(L and L.rs == 0 and table.concat(L.a, ",") == HOST617[1] and table.concat(L.e, ",") == HOST617[2] and L.home and table.concat(L.home.e, ",") == HOST617[2], "2* friend: the host's lists read, and kept as its last lists at home")
-- 3 equal: no deal
T = T + 1.0; LT(F, T)
check(deals == 0 and eqHost(617, HOST617) and eqHost(618, HOST618), "3 friend: the lists equal: no deal")

-- 4* other men here (this copy's own deal after a send-home kept Gerd in 618 and Dirk out of it)
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
-- 5 not settled: the host's line just came (and this look starts the units' clocks at home)
LT(F, T + 0.1)
check(deals == 0, "5 friend: other men, but the host's lines came 0.1 s ago: no deal yet")
T = T + 0.5; LT(F, T)
check(deals == 1 and eqHost(617, HOST617) and eqHost(618, HOST618) and men[7].assignedSquadID.Value == 0 and men[4].assignedSquadID.Value == 618,
  "4* friend: settled: the men given the host's units (Dirk 618, Gerd none), one deal: the host's lists (618 " .. marks(fsquads[618].assignedRecruits) .. " / " .. marks(fsquads[618].equippedRecruits) .. ")")
check((F.stats.lsDeal or 0) == 1 and (F.stats.lsEqual or 0) == 1, "4* friend: counted (lsDeal 1, lsEqual 1)")
T = T + 1.5; LT(F, T)
check(deals == 1, "4 friend: equal after it: no second deal")
-- 5 this copy's unit just home
F = world(); fsquad(617, 1); fsquad(618, 0)
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
kit = { [617] = 2, [618] = 3 }                      -- 618 here: Emil, Fritz, Gerd with kit; the host's 618 is other men
T = T + 0.5; LT(F, T)                    -- 617 up here; 618's first look at home starts its clock
T = T + 0.5; fsquads[617].rallyingStatus = 0; fsquads[618].rallyingStatus = 1; LT(F, T)   -- 618 now up, 617 just home
local early = deals
T = T + 0.26; LT(F, T)
local mid = deals
T = T + 0.26; LT(F, T)
check(early == 0 and mid == 0 and deals == 1, "5 friend: a unit just home here waits 0.3 s, then the deal (deals " .. early .. ", " .. mid .. ", then " .. deals .. ")")

-- 6* still other after a deal (no kit here yet): the first four tries 0.5 s apart, then once a second, at most 8; a new
-- host line counts again
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 618, 618, 618, 0 }); kit = { [617] = 0, [618] = 0 }; region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
T = T + 0.5; LT(F, T)                                 -- the first look starts the units' clocks at home
T = T + 0.5; LT(F, T)                                 -- the first deal
T = T + 0.3; LT(F, T)
check(deals == 1, "6* friend: still other after a deal: not again 0.3 s later (" .. deals .. ")")
for _ = 1, 3 do T = T + 0.51; LT(F, T) end
check(deals == 4, "6* friend: the first four tries 0.5 s apart (" .. deals .. ")")
T = T + 0.51; LT(F, T)
check(deals == 4, "6* friend: the fifth not 0.5 s after the fourth (" .. deals .. ")")
for _ = 1, 20 do T = T + 1.0; LT(F, T) end
check(deals == 8 and (F.stats.lsGaveUp or 0) == 1, "6* friend: at most 8 deals for one set of the host's lists (" .. deals .. "), then left")
kit = { [617] = 2, [618] = 2 }
feed({ ML(617, 0, HOST617[1], "1.Ann") })
T = T + 0.5; LT(F, T)
check(deals == 9, "6* friend: a new host line: dealt again (" .. deals .. ")")

-- 7* a man here in a unit at home the host's units do not hold: none; in a unit up here: left; named, not here: counted
F = world(); fsquad(617, 0); fsquad(618, 0); fsquad(619, 1)
town({ 617, 617, 617, 618, 618, 618, 619 })
men[3].assignedSquadID.Value = 618                     -- Cuno in 618 here; the host has him in 617
region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1] .. ",9.Hans", HOST617[2]), ML(618, 0, "4.Dirk,5.Emil", "4.Dirk,5.Emil"), ML(619, 1, "7.Gerd", "7.Gerd") })
LT(F, T + 0.1); T = T + 0.6; LT(F, T)
local said = ""
do local f = io.open(dir .. "friend1_log.txt", "rb"); local txt = f and f:read("a") or ""; if f then f:close() end
  for l in txt:gmatch("[^\n]+") do if l:find("lists: region", 1, true) then said = l end end end
check(men[3].assignedSquadID.Value == 617 and men[6].assignedSquadID.Value == 0 and men[7].assignedSquadID.Value == 619,
  "7* friend: Cuno given 617, Fritz (in no host unit at home) none, Gerd in a unit up here left (" .. men[3].assignedSquadID.Value .. "," .. men[6].assignedSquadID.Value .. "," .. men[7].assignedSquadID.Value .. ")")
check(said:find("1 named not here", 1, true) ~= nil, "7* friend: the host's man not here counted (" .. said:sub(1, 160) .. ")")

-- 8* the host's call-up of a unit at home here with other men: dealt before this copy's call-up
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
feed({ ML(618, 1, "4.Dirk,5.Emil", "4.Dirk,5.Emil") })                 -- the host called 618 up (its equipped men)
LB(F, 618, T)
check(deals == 1 and eqHost(618, HOST618), "8* friend: the host's call-up: this copy's unit dealt with the host's last lists at home first")
LB(F, 618, T + 0.1)
check(deals == 1, "8 friend: equal now / at most every 0.25 s: no second deal")
-- through the mirror's own call-up step
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
feed({ ML(618, 1, "4.Dirk,5.Emil", "4.Dirk,5.Emil") })
F.hp = obj({ selectedSquads = {}, requestBuild = false, setPlaceRallyingPoint = function() end, bbox = { K2_SetWorldLocationAndRotation = function() end } })
local okM, eM = pcall(Mi.mirror, { h = 618, n = 2, tx = 100, ty = 100, tz = 0, cx = 0, cy = 0, rs = 1, eng = false, sk = {}, ctl = 0 })
check(deals == 1 and eqHost(618, HOST618), "8* friend: the mirror's call-up step deals first (" .. (okM and "ran" or tostring(eM)) .. ")")

-- 9 switches
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
C.m82lists = false; T = T + 0.5; LT(F, T)
check(deals == 0, "9 friend: Coop.m82lists = false: no deal")
C.m82lists = nil; C.m82listsCall = false
feed({ ML(618, 1, "4.Dirk,5.Emil", "4.Dirk,5.Emil") })
LB(F, 618, T + 1.0)
check(deals == 0, "9 friend: Coop.m82listsCall = false: no deal before a call-up")
C.m82listsCall = nil

-- 11* the host's lists name a man not here (a new family's member may bear another name here) and the counts are the
-- host's after a deal: no further deal until the host's lists change
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 618, 618, 618, 0 }); room = { [618] = 3 }; region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, "4.Dirk,5.Emil,9.Hans", "4.Dirk,5.Emil") })
LT(F, T + 0.1); T = T + 0.6; LT(F, T)
for _ = 1, 5 do T = T + 1.1; LT(F, T) end
check(deals == 1 and (F.stats.lsUnmatched or 0) == 1 and #fsquads[618].assignedRecruits == 3, "11* friend: a man named on the host and not here, the counts the host's: one deal, then left (deals " .. deals .. ", 618 " .. marks(fsquads[618].assignedRecruits) .. ")")
room = {}

-- 12* a region left (the men it misses not here) is tried again when this copy's own lists change since
F = world(); fsquad(617, 0); fsquad(618, 0)
town({ 617, 617, 617, 618, 618, 618, 0 }); room = { [618] = 3 }; region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, "4.Dirk,5.Emil,9.Hans", "4.Dirk,5.Emil") })
LT(F, T + 0.1); T = T + 0.6; LT(F, T)
for _ = 1, 3 do T = T + 1.1; LT(F, T) end
local d12 = deals
men[1].assignedSquadID.Value = 618; region:redistributeMilitiaRecruits(); deals = deals - 1   -- this copy's own deal moved Ann (not counted)
T = T + 1.1; LT(F, T)
check(d12 == 1 and deals == 2 and (F.stats.lsRearm or 0) == 1, "12* friend: left, then this copy's own lists changed: dealt again (" .. d12 .. " then " .. deals .. ")")
room = {}

-- 13* hands off for 3 s after the lord's number of units changed here (the player's own new or removed unit)
F = world(); fsquad(617, 0); fsquad(618, 0); region.ownerPawn = flord; flord.commandedSquads = { { Value = 617 }, { Value = 618 } }
town({ 617, 617, 617, 0, 618, 618, 618 }); region:redistributeMilitiaRecruits(); deals = 0
feed({ ML(617, 0, HOST617[1], HOST617[2]), ML(618, 0, HOST618[1], HOST618[2]) })
LT(F, T + 0.1)
flord.commandedSquads[3] = { Value = 621 }                -- the player made a new unit here
T = T + 0.6; LT(F, T)
T = T + 1.5; LT(F, T)
local d13 = deals
T = T + 1.6; LT(F, T)
check(d13 == 0 and deals == 1, "13* friend: the lord's units 2 -> 3 here: no deal for 3 s, then one (" .. d13 .. " then " .. deals .. ")")
region.ownerPawn = nil; flord.commandedSquads = {}

-- 10* the names step (the mirror's): a man the host called for this unit who joined here before the host named him
-- stays (up to 3 s), and the host's named men join only up to its head count; one the host did not call goes as before
local function upCase(earlyOff, later, speed)
  local F2 = world(); local q = fsquad(620, 1)
  F2.eng.gameSpeed = speed or 4.0                       -- (task 82f) the time kept: 3 s at speed 4, 12 s at speed 1
  local function inUnit(u) u.assignedSquadID.Value = 620; u.removeFromSquad = function(self) for k, x in ipairs(q.unitArr) do if x == self then table.remove(q.unitArr, k); break end end end; return u end
  local A, B, Cc, D, E = inUnit(man(1, "Ann")), inUnit(man(2, "Bert")), inUnit(man(3, "Cuno")), man(4, "Dirk"), inUnit(man(5, "Emil"))
  D.turnToSoldierJoinSquad = function(self, key) local t = fsquads[key.Value]; t.unitArr[#t.unitArr + 1] = self end
  q.unitArr = { A, B, Cc, E }                         -- here: Ann, Bert, Cuno and Emil (Emil joined first)
  flord.getClosestOwnedRegion = function() return { getAllAvailableRecruits = function() return { D } end } end
  feed({ ML(620, 1, "1.Ann,2.Bert,3.Cuno,4.Dirk,5.Emil", "1.Ann,2.Bert,3.Cuno,4.Dirk,5.Emil") })   -- the host called all five
  F2.host[620] = { h = 620, n = 4, tx = 100, ty = 100, tz = 0, cx = 0, cy = 0, rs = 1, eng = false, sk = {}, ctl = 0 }
  F2.hostToks = { [620] = { ["1.Ann"] = true, ["2.Bert"] = true, ["3.Cuno"] = true, ["4.Dirk"] = true } }   -- the host's unit: four, Dirk in
  if earlyOff then C.m82early = false end
  if later then F2.mir[620] = { t = 0, pt = 0, unnamedT = { ["5.Emil"] = T - later } } end
  pcall(Mi.mirror, F2.host[620])
  C.m82early = nil; flord.getClosestOwnedRegion = nil
  local has = {}; for _, u in ipairs(q.unitArr) do has[u.DisplayName:ToString()] = true end
  return has, #q.unitArr
end
local has1, n1 = upCase(false)
check(has1.Emil and not has1.Dirk and n1 == 4, "10* names step: Emil (called by the host, joined here first) stays; Dirk waits (the host's count 4): here " .. n1)
local has2, n2 = upCase(true)
check(not has2.Emil and has2.Dirk and n2 == 4, "10 Coop.m82early = false: Emil out, Dirk in (as before): here " .. n2)
local has3, n3 = upCase(false, 3.5)
check(not has3.Emil and has3.Dirk, "10* an early man still unnamed after 3 s goes, at game speed 4 (here " .. n3 .. ")")
local has4, n4 = upCase(false, 3.5, 1.0)
check(has4.Emil and not has4.Dirk, "10* (task 82f) ... but at game speed 1 he stays for 12 s (here " .. n4 .. ")")
local has5, n5 = upCase(false, 12.5, 1.0)
check(not has5.Emil and has5.Dirk, "10* (task 82f) ... and goes after them (here " .. n5 .. ")")

-- 14* the player's own call-up made here (task 82g item 3)
local function ownCase(namesAfter, off)
  local F2 = world(); local q = fsquad(620, 1)
  local function inUnit(u) u.assignedSquadID.Value = 620; u.removeFromSquad = function(self) for k, x in ipairs(q.unitArr) do if x == self then table.remove(q.unitArr, k); break end end end; return u end
  local A, B, Cc, D, E = inUnit(man(1, "Ann")), inUnit(man(2, "Bert")), inUnit(man(3, "Cuno")), man(4, "Dirk"), inUnit(man(5, "Emil"))
  D.turnToSoldierJoinSquad = function(self, key) local t = fsquads[key.Value]; t.unitArr[#t.unitArr + 1] = self end
  q.unitArr = { A, B, Cc, E }                         -- here four came; Dirk did not
  flord.getClosestOwnedRegion = function() return { getAllAvailableRecruits = function() return { D } end } end
  F2.mine[620] = true; F2.localOrderT = { [620] = T - 3.0 }; F2.rsEcho = nil   -- his call-up 3 s ago, its echo come
  F2.host[620] = { h = 620, n = 5, tx = 100, ty = 100, tz = 0, cx = 0, cy = 0, rs = 1, eng = false, sk = {}, ctl = 0 }
  F2.hostToks = { [620] = { ["1.Ann"] = true, ["2.Bert"] = true, ["3.Cuno"] = true, ["4.Dirk"] = true, ["5.Emil"] = true } }
  F2.hostTokT = { [620] = namesAfter and (T - 1.0) or (T - 4.0) }
  F2.known = F2.known or {}; F2.known[620] = { tgt = 0, tx = 0, ty = 0, push = 0, skKey = "" }
  if off then C.m82ownCall = false end
  pcall(Mi.mirror, F2.host[620])
  C.m82ownCall = nil; flord.getClosestOwnedRegion = nil
  local has = {}; for _, u in ipairs(q.unitArr) do has[u.DisplayName:ToString()] = true end
  return has, #q.unitArr
end
local has14, n14 = ownCase(true)
check(has14.Dirk and n14 == 5, "14* the player's own call-up made here, the host's names after it: Dirk (named, not come) taken in: here " .. n14)
local has15, n15 = ownCase(false)
check(not has15.Dirk and n15 == 4, "14 the host's names older than his order: nothing yet (here " .. n15 .. ")")
local has16, n16 = ownCase(true, true)
check(not has16.Dirk and n16 == 4, "14 Coop.m82ownCall = false: as before (here " .. n16 .. ")")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_lists82 failed") end
