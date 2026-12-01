-- Desk test (lane 83, round 19; research/2026-11-10-game-probe/lanes/lane_s21_83/design_sqhold.txt): THE HOST
-- ANNOUNCES A NEW SQUAD ONLY ONCE IT HAS STOOD. Runs WITHOUT the game (Lua 5.1 or 5.4):
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane83/t_sqhold.lua <an empty folder>
-- It loads the real coop.lua; the lords, squads, men, the engine's unit list, the clock and the line file are the
-- test's own. Each "pass" is one full pass of the host's squad look (every 0.5 s in the game).
-- Cases (the ones marked * fail with int31's coop.lua):
--   1* l88S23: a rival's new squad seen at one pass and gone at the next: no N, no G, counted as gone while held
--   2* the same squad's men out of the unit list at the second pass (the squad still there), gone at the third
--   3* a squad that stands: no N at the pass that first sees it; at the next pass N, before that pass's S line
--   4  its men out of the unit list: held until they are in it; past the limit (3 s): announced all the same
--   5* a new bandit squad waiting for its camp (round 17): every pass sends its S line and the other squads (int31:
--      "attempt to index a nil value (local 'K')" ended the pass); announced with its camp once it is set
--   6  at once: a squad a friend raised, a squad with no men, a militia unit; the switch Coop.m83sqHold = false: at once;
--      a world's first pass: every squad taken in silence
--   7* two squads first seen in one pass: both N lines in the next pass, in a row (a squad's own MU/MT/ML/MS line
--      may stand between: task 82n), before its S line
--   8* a waiting squad that leaves its lord's list (a rout) is still looked at, and announced when it has stood
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane83/[^/]*$") or ".") .. "/Scripts/"
if rawget(_G, "SQHOLD_SCRIPTS") then scripts = SQHOLD_SCRIPTS end      -- (another module to test: the old one, say)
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
-- the host's squad look: the export, else (an older module) the core's timed step's own function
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
check(type(snap) == "function", "the host's squad look found (" .. (rawget(C, "hostSnapshotFn") and "Coop.hostSnapshotFn" or "the core's own step") .. ")")

-- the made-up world
local nextA = 0x7000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function vec(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end
local lord = obj({ commandedSquads = {}, bIsPlayerPaused = false, isBandit = false })
local rival = obj({ commandedSquads = {}, isBandit = false }); rival.getPawnSetupIndex = function() return 1 end
local bandit = obj({ commandedSquads = {}, isBandit = true }); bandit.getPawnSetupIndex = function() return 0 end
local eng = obj({ unitArr = {}, gameSpeed = 1.0 })
local squads = {}
local uid = 1000
local function man() uid = uid + 1; return obj({ UniqueID = uid, dead = false, DisplayName = { ToString = function() return "" end }, workerFamilyID = 0, realPos = vec(100, 200, 0), dir = vec(1, 0, 0), realSpeed = 0, sprintMode = false }) end
local function inList(u, yes)
  local arr = eng.unitArr
  for i = #arr, 1, -1 do if arr[i] == u then table.remove(arr, i) end end
  if yes then arr[#arr + 1] = u end
end
-- a squad of n men for an owner; listed: its men in the engine's unit list; kind: the game's squadType (2 = mercenaries)
local function squad(h, owner, typ, n, listed, kind)
  local men = {}; for i = 1, n do men[i] = man(); if listed ~= false then inList(men[i], true) end end
  squads[h] = { unitType = { ToString = function() return typ end }, ownerPawn = owner, unitArr = men, Control = 0, targetSquad = { Value = 0 },
                TargetLocation = vec(), lastSquadTargetPosition = vec(), pushStance = 0, behaviourStance = 0, activeSkills = {}, WeightedCenter = vec(100, 200),
                isEngaged = false, rallyingStatus = 0, squadType = kind or 2 }
  owner.commandedSquads[#owner.commandedSquads + 1] = { Value = h }
  return squads[h]
end
local function unlist(owner, h) local a = owner.commandedSquads; for i = #a, 1, -1 do if a[i].Value == h then table.remove(a, i) end end end
local function gone(h)                                   -- the game takes the squad away: its men out of the list too
  local s = squads[h]; if not s then return end
  for _, u in ipairs(s.unitArr) do inList(u, false); u.gone = true end
  squads[h] = nil; unlist(lord, h); unlist(rival, h); unlist(bandit, h)
end
local sc = obj({})
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
S.p1 = lord; S.sc = sc; S.eng = eng
S.pawns = { lord, rival, bandit }; S.pawnsT = 1e9
local out = {}
S.out = { write = function(_, t) out[#out + 1] = (t:gsub("^%d+ [%d%.]+ ", ""):gsub("\n$", "")) end, flush = function() end, close = function() end }

-- one full pass, 0.5 s after the last; returns this pass's lines and whether it ran to its end
local function fullPass()
  T = T + 0.5; S.pawnsT = 1e9
  local from = #out + 1
  local ok, e = pcall(snap, true)
  if not ok then print("   the pass failed: " .. tostring(e)) end
  local lines = {}; for i = from, #out do lines[#lines + 1] = out[i] end
  return lines, ok
end
local function has(lines, pat) for i, l in ipairs(lines) do if l:find(pat) then return i end end end
local function sline(lines) for i, l in ipairs(lines) do if l:sub(1, 2) == "S " then return i, l end end end
local function inS(lines, h) local _, l = sline(lines); return l and (l:find("[ ;]" .. h .. ",") ~= nil) end
local function stat(k) return S.stats[k] or 0 end
local function newWorld()
  for h in pairs(squads) do gone(h) end
  eng.unitArr = {}; S.sq = {}; S.sqNew = nil; S.baseDone = false; S.raised = nil; out = {}
  squad(100, rival, "mercenary_infantry", 36)              -- a squad the world had from its load
  local lines = fullPass()
  return lines
end

-- 6c. a world's first pass: every squad taken in silence
local first = newWorld()
check(not has(first, "^N ") and S.sq[100] and S.baseDone and sline(first), "a world's first pass: the squad it had is taken in silence (no N), the S line sent")

-- 1. l88S23: seen at one pass, gone at the next
local g0 = stat("sqGoneHeld")
squad(200, rival, "Brigands", 18)
local p1, ok1 = fullPass()
check(ok1 and not has(p1, "^N 200 ") and not inS(p1, 200) and inS(p1, 100), "l88S23: a rival's new squad (18 men in the unit list) is not announced at the pass that first sees it (no N, not in the S line; the other squad is)")
gone(200)
local p2, ok2 = fullPass()
check(ok2 and not has(p2, "^N 200 ") and not has(p2, "^G 200$") and stat("sqGoneHeld") == g0 + 1 and not (S.sqNew and S.sqNew[200]), "gone at the next pass: no N and no G ever, counted as gone while held (sqGoneHeld " .. stat("sqGoneHeld") .. ")")

-- 2. the other phase: its men out of the unit list while the squad stays, gone at the third pass
g0 = stat("sqGoneHeld")
local s201 = squad(201, rival, "Brigands", 18)
local q1 = fullPass()
for _, u in ipairs(s201.unitArr) do inList(u, false) end            -- l88S23: the men left the list 0.21 s in
local q2 = fullPass()
check(not has(q1, "^N 201 ") and not has(q2, "^N 201 ") and S.sqNew and S.sqNew[201] and S.sqNew[201].why.list, "its men out of the unit list at the second pass, the squad still there: still held (for its men)")
gone(201)
local q3 = fullPass()
check(not has(q3, "^N 201 ") and not has(q3, "^G 201$") and stat("sqGoneHeld") == g0 + 1, "gone at the third pass: never announced, no G")

-- 3. a squad that stands
squad(300, rival, "Mercenary_Archers", 36)
local r1 = fullPass()
local r2 = fullPass()
local iN, iS = has(r2, "^N 300 "), sline(r2)
check(not has(r1, "^N 300 ") and iN and iS and iN < iS and inS(r2, 300) and not inS(r1, 300), "a squad that stands: no N at the first pass, N at the next pass before that pass's S line, then in the S line")
check(r2[iN] and r2[iN]:find("^N 300 Mercenary_Archers A1 ") and r2[iN]:find(" 36 %-$"), "its N line as before: type, owner A1, 36 men (" .. tostring(r2[iN]) .. ")")
check(stat("sqHeldMs") >= 450 and stat("sqHeldMs") <= 550, "held about one pass: " .. stat("sqHeldMs") .. " ms")
local r3 = fullPass()
check(not has(r3, "^N 300 ") and inS(r3, 300), "announced once only")

-- 4. men out of the unit list: held until they are in it; past the limit, all the same
local s400 = squad(400, rival, "mercenary_spearmen", 36, false)
local t1, t2 = fullPass(), fullPass()
check(not has(t1, "^N 400 ") and not has(t2, "^N 400 "), "a squad whose men are not in the unit list: not announced at the second pass")
for _, u in ipairs(s400.unitArr) do inList(u, true) end
local t3 = fullPass()
check(has(t3, "^N 400 "), "announced at the pass its men are in the list")
local lm0 = stat("sqListMax")
squad(401, rival, "mercenary_spearmen", 36, false)
local seen401 = {}; for k = 1, 8 do seen401[k] = has(fullPass(), "^N 401 ") and true or false end
local at; for k = 1, 8 do if seen401[k] and not at then at = k end end
check(at == 7 and stat("sqListMax") == lm0 + 1, "men never in the list: announced all the same at the pass 3.0 s after first sight (pass " .. tostring(at) .. "), counted (sqListMax)")

-- 5. round 17's camp wait: every pass ends and sends its S line; the camp place goes once it is set
local s500 = squad(500, bandit, "Brigands", 18)
local u1, okU1 = fullPass()
local u2, okU2 = fullPass()
check(okU1 and okU2 and sline(u1) and sline(u2) and inS(u1, 100) and inS(u2, 100) and not has(u1, "^N 500 ") and not has(u2, "^N 500 "), "a new bandit squad with no camp yet: held, and both passes ran to their end (the S line with the other squads)")
s500.camp = obj({}); s500.camp.K2_GetActorLocation = function() return vec(12345, -6789, 50) end
local u3, okU3 = fullPass()
local iN5 = has(u3, "^N 500 ")
check(okU3 and iN5 and u3[iN5]:find("camp=1235,%-679,50"), "its camp set: announced with the camp's place (" .. tostring(iN5 and u3[iN5]) .. ")")

-- 6a. a squad a friend raised: at once
S.raised = { [600] = "friend1:77" }
squad(600, lord, "spearMilitia", 0)
local v1 = fullPass()
check(has(v1, "^N 600 spearMilitia P .* friend1:77"), "a squad a friend raised: announced at once, tied to that friend's own unit")
S.raised = nil
-- 6b. the switch off
C.m83sqHold = false
squad(700, rival, "Brigands", 18)
local w1 = fullPass()
check(has(w1, "^N 700 "), "Coop.m83sqHold = false: announced at the first pass, as before")
C.m83sqHold = nil
-- 6d. not held: a squad with no men, a militia unit (empty, or with men called up in the same frame)
squad(610, rival, "retinue_tier1", 0, nil, 3)
squad(620, rival, "spearMilitia", 0, nil, 1)
squad(630, lord, "spearMilitia", 12, nil, 1)
local m1 = fullPass()
check(has(m1, "^N 610 retinue_tier1 A1 .* 0 %-$") and has(m1, "^N 620 spearMilitia A1 .* 0 %-$") and has(m1, "^N 630 spearMilitia P .* 12 %-$"), "not held: a squad with no men, a rival's empty militia unit, a militia unit with its men (all at the first pass, as before)")

-- 7. two squads first seen in one pass
squad(800, rival, "mercenary_infantry", 36); squad(801, rival, "mercenary_spearmen", 36)
local x1 = fullPass(); local x2 = fullPass()
local a8, b8, s8 = has(x2, "^N 800 "), has(x2, "^N 801 "), sline(x2)
-- (lane 82, task 82n) "in a row" = no line of ANOTHER squad and no S line between the two N lines. Since 82k (aa8f51c8,
-- MU) the host's look sends a squad's own carried-values line ("MU <squad> ...") right after its N line, in the same
-- visit of that squad, so "N 800, MU 800, N 801" is the order now. design_sqhold.txt asks for both N lines in the
-- pass before its S line, not for adjacency; a friend reads the lines in order and drops an MU of a squad it has
-- not made yet (muGot: sqValid), the host sends it again on a change and every 2 s.
local row8 = a8 and b8 and true or false
if row8 then for i = math.min(a8, b8) + 1, math.max(a8, b8) - 1 do if not x2[i]:find("^M[UTLS] 80[01] ") then row8 = false end end end
if not row8 then for i, l in ipairs(x2) do print("   x2[" .. i .. "] " .. l:sub(1, 60)) end end
check(not has(x1, "^N 80") and a8 and b8 and s8 and row8 and a8 < s8 and b8 < s8, "two squads first seen in one pass: both N lines in the next pass, in a row (only their own MU/MT/ML/MS lines between), before its S line")

-- 8. a waiting squad that leaves its lord's list is still looked at
squad(900, rival, "Brigands", 18)
local y1 = fullPass(); unlist(rival, 900)
local y2 = fullPass()
check(not has(y1, "^N 900 ") and has(y2, "^N 900 "), "a waiting squad out of its lord's list (still there): looked at all the same, announced when it has stood")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_sqhold failed") end
