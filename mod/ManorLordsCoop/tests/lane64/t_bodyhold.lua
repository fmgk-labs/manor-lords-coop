-- Desk test (lane 64, task 64f, item 1): A FRIEND CARRIES OUT THE DEATH LINES OF ONE HOST TICK TOGETHER (coop.lua
-- C.bodyHeld, the UB and UE lines; research/.../lane_s21_64/design_bodytick.txt). Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_bodyhold.lua <an empty folder>
-- It loads the real coop.lua and feeds the host's lines through the core's own inbox (friendInbox, the link's test seam
-- of lane 76's t_newsquads); squads, men, their deaths (just_die) and the clock are the test's own.
-- Forced l64dk1 (int34), case G: "D 6 16 - nus 317" and "D 31 12 - wald 426", two lines of ONE host tick, came in two
-- ticks here (0.12 s apart): this copy read the host's file between them.
-- Cases (* fail with int34's coop.lua):
--   1* UB, two squads' D lines (one read), then UE (the next read): nobody dies before the UE; both in the UE's read
--   2  UB, D, D, UE in one read: both die in that read
--   3* a squad's D lines of two host ticks (one a tick: the host's squad look sends one line a squad), the first held:
--      each names its man by his place in the host's list of its moment; the right two men die, in order
--   9* a held man who leaves his squad before the UE (the militia mirror takes an unnamed man out of a rival's unit by
--      the host's names): he dies at the UE all the same (named when his line was read), and nobody else
--   4  a lost UE: the lines held since the UB die 1.0 s after it (not before)
--   5  a new UB while one is open: the open one's lines die first
--   6  a load (Coop.hold): the held lines are dropped; a new start of the session: dropped
--   7  the switch Coop.m64bodyTick = false: every line dies when read
--   8  a module's death line between UB and UE (C.bodyHeld, as the events module's E PD and E AD use it): held, and
--      carried out in the order read among the D lines
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane64/[^/]*$") or ".") .. "/Scripts/"
if rawget(_G, "BODY_SCRIPTS") then scripts = BODY_SCRIPTS end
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
local nextA = 0x9000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local lord = obj({ bIsPlayerPaused = false, commandedSquads = {} })
local rival = obj({ commandedSquads = {}, isBandit = false })
local squads, deaths, readN = {}, {}, 0
local uid = 5000
local sc = obj({})
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
function sc:SetSkillActive() end
local eng = obj({ gameSpeed = 1.0, unitArr = {}, regions = {} })
-- a man: his death takes him out of his squad (as the game does) and is noted with the read it came in
local function man(h)
  uid = uid + 1
  local u = obj({ UniqueID = uid, dead = false, Tags = {}, DisplayName = { ToString = function() return "" end }, workerFamilyID = 0, currentRegion = nil })
  u.just_die = function(self)
    self.dead = true; deaths[#deaths + 1] = { id = self.UniqueID, read = readN, h = h }
    local s = squads[h]; for i = #s.unitArr, 1, -1 do if s.unitArr[i] == self then table.remove(s.unitArr, i) end end
  end
  return u
end
local function squad(h, n)
  local men = {}; for i = 1, n do men[i] = man(h) end
  squads[h] = { unitArr = men, ownerPawn = rival, Control = 0, targetSquad = { Value = 0 }, activeSkills = {}, isEngaged = false, unitType = { ToString = function() return "Brigands" end } }
  return men
end
local polls = {}
C.devLink = { recv = function() local p = table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end }
local seq = 0
local function L(kind, rest) seq = seq + 1; return string.format("%d %.3f %s%s", seq, T, kind, rest and (" " .. rest) or "") end
local function D(h, place) return L("D", string.format("%d %d - - -", h, place)) end
-- one read of the host's file (one call of the inbox, 20 ms later); returns the deaths in it
local function read(lines) readN = readN + 1; polls[#polls + 1] = lines or {}; T = T + 0.02; C.s.pawnsT = T; C.friendInboxFn()
  local d = {}; for _, x in ipairs(deaths) do if x.read == readN then d[#d + 1] = x end end; return d end
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lord; S.sc = sc; S.eng = eng
  S.pawns = { lord, rival }; S.pawnsT = 1e9
  squads, deaths, polls = {}, {}, {}; C.hold = nil; C.m64bodyTick = nil
  return S
end

-- 1: one host tick's lines in two reads
local S = world(); squad(6, 4); squad(31, 4)
local r1 = read({ L("UB"), D(6, 2), D(31, 3) })
local r2 = read({ L("UE") })
check(#r1 == 0 and #r2 == 2, "1  UB and two squads' D lines in one read, UE in the next: nobody dies before the UE (" .. #r1 .. "), both in the UE's read (" .. #r2 .. ")")
-- 2: all in one read
S = world(); squad(6, 4); squad(31, 4)
local r3 = read({ L("UB"), D(6, 1), D(31, 1), L("UE") })
check(#r3 == 2, "2  UB, D, D, UE in one read: both die in it (" .. #r3 .. ")")
-- 3: one squad's lines of two host ticks, places as the host's list was at each: man 2, then the new place 2 (man 3)
S = world(); local m = squad(6, 5); local id2, id3 = m[2].UniqueID, m[3].UniqueID   -- (m is the squad's own list: it shifts as men die)
local r4 = read({ L("UB"), D(6, 2) }); local r5 = read({ L("UE"), L("UB"), D(6, 2), L("UE") })
check(#r4 == 0 and #r5 == 2 and r5[1].id == id2 and r5[2].id == id3,
  "3  a squad's lines of two host ticks: held, then the right men (" .. tostring(r5[1] and r5[1].id) .. ", " .. tostring(r5[2] and r5[2].id) .. " for " .. id2 .. ", " .. id3 .. "), in order")
-- 9: the held man leaves his squad before the UE
S = world(); local m9 = squad(6, 5); local id9 = m9[2].UniqueID; local u9 = m9[2]
local r17 = read({ L("UB"), D(6, 2) })
table.remove(squads[6].unitArr, 2)                     -- out of the squad, alive (the mirror's removeFromSquad)
local r18 = read({ L("UE") })
check(#r17 == 0 and #r18 == 1 and r18[1].id == id9 and u9.dead and #squads[6].unitArr == 4,
  "9  a held man out of his squad before the UE: he dies at the UE (" .. tostring(r18[1] and r18[1].id) .. " for " .. id9 .. "), nobody else (" .. #squads[6].unitArr .. " left)")
-- 4: a lost UE
S = world(); squad(6, 4)
local r6 = read({ L("UB"), D(6, 1) })
T = T + 0.5; local r7 = read({})
T = T + 0.6; local r8 = read({})
check(#r6 == 0 and #r7 == 0 and #r8 == 1 and (S.stats.bodyHoldLate or 0) == 1, "4  a lost UE: nothing at 0.5 s, the held line dies 1.0 s after the UB (late counted " .. tostring(S.stats.bodyHoldLate) .. ")")
-- 5: a new UB while one is open
S = world(); squad(6, 4); squad(31, 4)
local r9 = read({ L("UB"), D(6, 1) })
local r10 = read({ L("UB"), D(31, 1) })
local r11 = read({ L("UE") })
check(#r9 == 0 and #r10 == 1 and r10[1].h == 6 and #r11 == 1 and r11[1].h == 31, "5  a new UB while one is open: the open one's line dies at it (squad " .. tostring(r10[1] and r10[1].h) .. "), the new one's at its UE")
-- 6: a load drops the held lines; a new world too
S = world(); squad(6, 4)
read({ L("UB"), D(6, 1) })
C.hold = true; local r12 = read({}); C.hold = nil
local r13 = read({ L("UE") })
check(#r12 == 0 and #r13 == 0 and (S.stats.bodyHoldDropped or 0) == 1, "6  a load (Coop.hold): the held line is dropped, nobody dies (dropped " .. tostring(S.stats.bodyHoldDropped) .. ")")
S = world(); squad(6, 4)
read({ L("UB"), D(6, 1) })
local q0 = #C.bodyHold.q
S = world()
check(q0 == 1 and #C.bodyHold.q == 0 and not C.bodyHold.open, "6  a new start of the session (Coop.start): the held line is dropped (the game's new world drops it in the core's attach, not driven here)")
-- 7: the switch off
S = world(); squad(6, 4); C.m64bodyTick = false
local r14 = read({ L("UB"), D(6, 1) })
check(#r14 == 1, "7  Coop.m64bodyTick = false: the line dies when read")
C.m64bodyTick = nil; read({ L("UE") })
-- 8: a module's death line in between (as the events module's E PD / E AD): held and in order
S = world(); squad(6, 4); squad(31, 4)
local order = {}
C.register("t64m", { onMessage = function(S2, from, kind, w) if kind ~= "XD" then return false end
  local function go() order[#order + 1] = "XD"; deaths[#deaths + 1] = { id = -1, read = readN, h = 0 } end
  if not (C.bodyHeld and C.bodyHeld(go, "XD")) then go() end; return true end })
local r15 = read({ L("UB"), D(6, 1), L("XD") })
local r16 = read({ D(31, 1), L("UE") })
local seqs = {}; for _, x in ipairs(r16) do seqs[#seqs + 1] = tostring(x.h) end
check(#r15 == 0 and table.concat(seqs, ",") == "6,0,31", "8  a module's death line between: held, carried out in the order read (" .. table.concat(seqs, ",") .. ")")
C.modules.t64m = nil

print(string.format("t_bodyhold: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_bodyhold: " .. fail .. " failed") end
