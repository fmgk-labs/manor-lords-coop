-- Desk test (lane 82, task 82f): the friend's militia steps of 82f. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_mil82f.lua <an empty folder> [<another coop.lua>]
-- The cases marked * fail with rel-0.2.9's coop.lua (fcfb402c).
--   1* host: a retinue's lists go out too (for the friend's head count of it, item 4c)
--   2* host: each called-up man's stamina by mark (MS), up to twenty times a second when a value moved, else every 2 s
--   4* friend: a queued militia send-home waits 0.6 s; a unit up again on the host meanwhile is not sent home (its
--      spacing cleared); a retinue alone is sent home at once; Coop.m82homeHold = false: at once
--   5* friend: rsTick: ready on the host, rallying here, within 12 s of this copy's call-up: set ready in that tick;
--      not for a unit rallying on the host; not after 12 s; Coop.m82rsTick = false
--   6* friend: a retinue short of a man here for 5 s: the host asked for a repair, once in 10 minutes
--   7* friend: MS: the host's stamina written on the same men, and held every tick until the next line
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
local function kitArr(...) local t = {}; for _, g in ipairs({ ... }) do t[#t + 1] = { Type = g, amt = 1 } end; return t end   -- (the game's Good struct: Type and amt)
local function man(fam, name, asg)
  return obj({ UniqueID = fam * 100 + #name, dead = false, workerFamilyID = fam, DisplayName = { ToString = function() return name end },
               assignedSquadID = { Value = asg or 0 }, realPos = vec(), dir = vec(1, 0, 0), stamina = 1.0, morale = 1.0,
               assignedMilitaryEquipment = kitArr(133, 271) })
end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end

-- ======================================================================== the host
C.start("host", "host", { "friend1" })
local S = C.s
local snap = upvalue(C.tick, "hostSnapshot")
if snap then for i = 1, 10 do local n, v = debug.getupvalue(snap, i); if not n then break end; if n == "f" and type(v) == "function" then snap = v; break end end end
check(type(snap) == "function", "the host's squad look found")
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local region = obj({ residents = {}, regionUniqueTag = { ToString = function() return "hof" end } })
local store = obj({ Inventory = { { Type = 133, amt = 20 }, { Type = 271, amt = 13 }, { Type = 17, amt = 50 } } })
function store:getRegion() return region end
local eng = obj({ unitArr = {}, gameSpeed = 1.0, buildingArr = { store } })
local squads = {}
local function squad(h, kind, as, eq)
  squads[h] = { unitType = { ToString = function() return kind == 3 and "retinue" or "spearMilitia" end }, ownerPawn = lord, unitArr = {}, Control = 0,
                targetSquad = { Value = 0 }, TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0,
                activeSkills = {}, WeightedCenter = vec(100, 200), isEngaged = false, rallyingStatus = 0, squadType = kind,
                originRegion = region, assignedRecruits = as or {}, equippedRecruits = eq or {} }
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
  return lines
end
local function linesOf(lines, kind, h) local r = {}; for _, l in ipairs(lines) do if l:sub(1, #kind + #tostring(h) + 2) == kind .. " " .. h .. " " then r[#r + 1] = l end end; return r end
local a1, a2, a3 = man(1, "Ann"), man(2, "Bert"), man(3, "Cuno")
local mil = squad(500, 1, { a1, a2, a3 }, { a1, a2 })
local ret = squad(501, 3, { man(-1, "Endres") }, { man(-1, "Endres") })
local p0 = passOf(true)
local r0 = linesOf(p0, "ML", 501)
check(#r0 == 1 and r0[1] == "ML 501 0 -1.Endres -1.Endres", "1* host: a retinue's lists go out too (" .. tostring(r0[1]) .. ")")
mil.rallyingStatus = 1; mil.unitArr = { a1, a2 }
C.m82mu = false     -- (task 82k) MS is the path with MU switched off (Coop.m82mu = false); t_mu82.lua tests MU
local p2 = passOf(false, 0.05)
-- 2 the stamina lines (the unit is up)
local unitsOf = upvalue(snap, "unitsOf") or upvalue(C.tick, "unitsOf")
check(type(unitsOf) == "function", "the core's unitsOf found")
local ms = linesOf(p2, "MS", 500)                     -- the first pass with the unit up sends them
for _ = 1, 3 do local p = passOf(false, 0.25); for _, l in ipairs(linesOf(p, "MS", 500)) do ms[#ms + 1] = l end end
check(#ms == 1 and ms[1]:find("1.Ann:1000", 1, true) ~= nil and ms[1]:find("2.Bert:1000", 1, true) ~= nil, "2* host: each man's stamina by mark, at once, then not again unchanged (" .. tostring(ms[1]) .. ", " .. #ms .. " lines)")
local p3 = passOf(false, 0.25)
check(#linesOf(p3, "MS", 500) == 0, "2* host: unchanged within 2 s: no line")
a1.stamina = 0.95
local p4 = passOf(false, 0.25)
local m4 = linesOf(p4, "MS", 500)
check(#m4 == 1 and m4[1]:find("1.Ann:950", 1, true) ~= nil, "2* host: a man's stamina moved: a line (" .. tostring(m4[1]) .. ")")
C.m82stamina = false
a1.stamina = 0.90
local p5 = passOf(false, 0.25)
check(#linesOf(p5, "MS", 500) == 0, "2 host: Coop.m82stamina = false: none")
C.m82stamina = nil
C.m82mu = nil

-- ======================================================================== the friend
local Mi = C.mil82
local F
local fsquads = {}
local fregion = obj({ residents = {}, regionUniqueTag = { ToString = function() return "hof" end } })
function fregion:redistributeMilitiaRecruits() end
local fstore = obj({ Inventory = { { Type = 133, amt = 7 }, { Type = 271, amt = 0 } } })
function fstore:getRegion() return fregion end
local fsc = obj({})
function fsc:IsValidSquad(k) return fsquads[k.Value] ~= nil end
function fsc:GetSquad(k) return fsquads[k.Value] end
function fsc:GetUnitCount(k) local s = fsquads[k.Value]; return s and #s.unitArr or 0 end
function fsc:CanRallySquad() return true end
local disbanded = {}
function fsc:RequestDisbandSquad(k) disbanded[#disbanded + 1] = k.Value end
local flord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local function fsquad(h, rs, kind)
  fsquads[h] = { unitType = { ToString = function() return kind == 3 and "retinue" or "spearMilitia" end }, ownerPawn = flord, unitArr = {}, Control = 0,
                 targetSquad = { Value = 0 }, TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0,
                 activeSkills = {}, WeightedCenter = vec(100, 200), isEngaged = false, rallyingStatus = rs or 0, squadType = kind or 1,
                 originRegion = fregion, assignedRecruits = {}, equippedRecruits = {} }
  return fsquads[h]
end
local polls = {}
C.devLink = { recv = function() local p = table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end }
local seqN = 0
local function ML(h, rs, a, e, k) seqN = seqN + 1; return string.format("%d %.3f ML %d %d %s %s%s", seqN, T, h, rs, a ~= "" and a or "-", e ~= "" and e or "-", k and (" k=" .. k) or "") end
local function MS(h, pairs_) seqN = seqN + 1; return string.format("%d %.3f MS %d %s", seqN, T, h, pairs_) end
local function feed(lines) polls[#polls + 1] = lines; T = T + 0.02; C.s.pawnsT = T; C.friendInboxFn() end
local repairs = {}
local function world()
  C.start("friend", "friend1", {})
  F = C.s
  F.p1 = flord; F.sc = fsc; F.eng = obj({ unitArr = {}, gameSpeed = 1.0, buildingArr = { fstore } })
  F.pawns = { flord }; F.pawnsT = 1e9
  F.mir, F.host, F.mine = {}, {}, {}
  fsquads = {}; polls = {}; disbanded = {}
  fstore.Inventory = { { Type = 133, amt = 7 }, { Type = 271, amt = 0 } }
  C.m82homeHold, C.m82rsTick, C.m82retShort, C.m82stamina = nil, nil, nil, nil
  C.join = C.join or {}; C.join.requestRepair = function(why) repairs[#repairs + 1] = why end
  return F
end
-- 4 the send-home's wait
local flush = Mi.flush
world(); fsquad(617, 2); fsquads[617].unitArr = { man(1, "Ann"), man(2, "Bert") }
F.host[617] = { h = 617, rs = 0, n = 0 }
F.homeQ = { [617] = T }
flush(F, T + 0.3)
check(#disbanded == 0, "4* friend: a militia send-home queued 0.3 s ago waits")
flush(F, T + 0.61)
check(#disbanded == 1 and disbanded[1] == 617, "4* friend: sent home after 0.6 s (" .. #disbanded .. ")")
check((F.stats.homeHold or 0) == 1, "4* friend: the wait counted")
disbanded = {}; F.homeQ = { [617] = T + 1 }; F.homeT = { [617] = T + 1 }
flush(F, T + 1.2)
F.host[617] = { h = 617, rs = 1, n = 3 }
flush(F, T + 1.4)
check(#disbanded == 0 and F.homeQ == nil and F.homeT[617] == nil and (F.stats.homeHoldCut or 0) == 1, "4* friend: the host's unit up again while it waited: not sent home here, its spacing cleared")
disbanded = {}; F.host[617] = { h = 617, rs = 0, n = 0 }; fsquads[617].rallyingStatus = 0   -- (no sibling up: the sibling rule waits 0.35 s for one)
fsquad(32, 2, 3); fsquads[32].unitArr = { man(-1, "Endres") }; F.host[32] = { h = 32, rs = 0, n = 0 }
F.homeQ = { [32] = T + 2 }; flush(F, T + 2.02)
check(#disbanded == 1 and disbanded[1] == 32, "4 friend: a retinue alone is sent home at once")
disbanded = {}; fsquads[617].rallyingStatus = 2; F.host[617] = { h = 617, rs = 0, n = 0 }; C.m82homeHold = false
F.homeQ = { [617] = T + 3 }; flush(F, T + 3.02)
check(#disbanded == 1, "4 friend: Coop.m82homeHold = false: at once")
C.m82homeHold = nil
-- 5 rsTick
local sets = {}
C.patch = C.patch or {}; local rs0 = C.patch.rallySet
C.patch.rallySet = function(h, was, want) sets[#sets + 1] = h .. ":" .. was .. ">" .. want; local s = fsquads[h]; if s then s.rallyingStatus = want end; return true, "set" end
local tick = Mi.rsTick
check(type(tick) == "function", "5* friend: coop.lua gives the desk test rsTick")
tick = tick or function() end
world(); fsquad(617, 1); fsquads[617].unitArr = { man(1, "Ann") }
F.host[617] = { h = 617, rs = 2, n = 5 }; F.mir[617] = {}; F.rallyT = { [617] = T }
T = T + 0.02; tick(F, T)
check(#sets == 1 and sets[1] == "617:1>2", "5* friend: ready on the host, rallying here: set ready in that tick (" .. tostring(sets[1]) .. ")")
sets = {}; fsquads[617].rallyingStatus = 1; F.host[617].rs = 1; F.mir[617] = {}
T = T + 0.3; tick(F, T)
check(#sets == 0, "5 friend: rallying on the host too: nothing")
F.host[617].rs = 2; F.rallyT[617] = T - 13.0; F.mir[617] = {}
T = T + 0.3; tick(F, T)
check(#sets == 0, "5 friend: 12 s after this copy's call-up: left to the host's lines")
F.rallyT[617] = T; C.m82rsTick = false; F.mir[617] = {}
T = T + 0.3; tick(F, T)
check(#sets == 0, "5 friend: Coop.m82rsTick = false: nothing")
C.m82rsTick = nil; C.patch.rallySet = rs0
-- 6 a retinue short of a man here
local short = Mi.retShortTick or function() end
world(); fsquad(32, 0, 3)
fsquads[32].assignedRecruits = { man(-1, "Eberhart"), man(-1, "Hanns"), man(-1, "Jorg"), man(-1, "Michel") }
feed({ ML(32, 0, "-1.Eberhart,-1.Endres,-1.Hanns,-1.Jorg,-1.Michel", "-1.Eberhart,-1.Endres,-1.Hanns,-1.Jorg,-1.Michel") })
repairs = {}
T = T + 0.6; short(F, T)
T = T + 3.0; short(F, T)
check(#repairs == 0, "6* friend: a retinue short of a man here for 3.6 s: not yet")
T = T + 2.0; short(F, T)
check(#repairs == 1, "6* friend: for 5 s: the host asked for a repair (" .. tostring(repairs[1]) .. ")")
T = T + 60.0; short(F, T)
check(#repairs == 1, "6* friend: not again within 10 minutes")
-- 7 MS written
world(); fsquad(617, 2)
local u1, u2 = man(1, "Ann"), man(2, "Bert")
fsquads[617].unitArr = { u1, u2 }
F.host[617] = { h = 617, rs = 2, n = 2 }
feed({ MS(617, "1.Ann:950,2.Bert:1000") })
check(math.abs((u1.stamina or 0) - 0.95) < 1e-6 and math.abs((u2.stamina or 0) - 1.0) < 1e-6, "7* friend: the host's stamina written on the same men (Ann " .. tostring(u1.stamina) .. ")")
-- 7 held every tick until the next line (this copy's game drains its own men between two lines)
local msTick = Mi.msTick or function() end
u1.stamina = 0.90                                    -- this copy's own drain since the line
T = T + 0.02; msTick(F, T)
check(math.abs((u1.stamina or 0) - 0.95) < 1e-6, "7* friend: the host's value held every tick (Ann back to " .. tostring(u1.stamina) .. ")")
T = T + 2.0; u1.stamina = 0.90; msTick(F, T)
check(math.abs((u1.stamina or 0) - 0.95) < 1e-6, "7* friend: still held 2 s on (the host's unchanged line comes every 2 s)")
T = T + 1.0; u1.stamina = 0.90; msTick(F, T)
check(math.abs((u1.stamina or 0) - 0.90) < 1e-6 and not (F.msHold and F.msHold[617]), "7 friend: a line older than 2.5 s is no longer held")
C.m82stamina = false
feed({ MS(617, "1.Ann:500") })
check(math.abs((u1.stamina or 0) - 0.90) < 1e-6, "7 friend: Coop.m82stamina = false: not written")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
