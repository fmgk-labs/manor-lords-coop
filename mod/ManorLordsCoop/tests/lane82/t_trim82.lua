-- Desk test (lane 82, task 82g item 4b): the friend's head-count rule (coop.lua mirror(): more soldiers here than on the
-- host for 2 s, the extra die) kills nobody the host still has. Runs WITHOUT the game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_trim82.lua <an empty folder> [<another coop.lua>]
-- It loads the real coop.lua (or the one given); the squads, the men, the host's lines and the clock are the test's own.
-- The cases marked * fail with rel-0.2.9's coop.lua (9ec42436).
--   1* a retinue one man ahead of the host for 2.5 s of looks, every man here named in the host's lists: nobody dies
--   2* a time left from a send-home (one look ahead, then the unit empty here for 10 s), one man ahead at the next
--      call-up: nobody dies at that look
--   3  a bandit squad (no host lists) one man ahead for 2 s of looks in a row: the last man by unit id dies (the net);
--      3* its death is in the log (the old rule was silent)
--   4* a bandit squad one man ahead, a look between that did not come to the rule (the unit empty here for that look):
--      the 2 s start again (nobody dies 2 s after the first); slow looks in a row (one a second) still come to the net
--   5* a retinue with a man the host's lists no longer name (his death line found nobody): that man dies, not the
--      last by unit id; the rule's death is in the log
--   6  switches: Coop.m82trimNamed = false (the old choice), Coop.m82trimLook = false (the old timer)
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
local Mi = C.mil82
check(type(Mi) == "table" and type(Mi.mirror) == "function", "coop.lua gives the desk test the mirror")

local nextA = 0x7000
local squads = {}
local function obj(o) o = o or {}; nextA = nextA + 16; local a = nextA; o.GetAddress = o.GetAddress or function() return a end; o.IsValid = function() return true end; return o end
local deaths = {}
local function man(h, fam, name, id)
  local u = obj({ UniqueID = id, workerFamilyID = fam, DisplayName = { ToString = function() return name end }, dead = false, Tags = {} })
  u.just_die = function(self)
    self.dead = true; deaths[#deaths + 1] = tostring(fam) .. "." .. name
    local s = squads[h]; if s then for k, x in ipairs(s.unitArr) do if x == self then table.remove(s.unitArr, k); break end end end
  end
  return u
end
local lordA = obj({ commandedSquads = {}, isBandit = false })
local lordB = obj({ commandedSquads = {}, isBandit = true })
local function squad(h, owner, typ, men, rs)
  local s = { ownerPawn = owner, squadType = typ, rallyingStatus = rs or 1, activeSkills = {}, Control = 0, targetSquad = { Value = 0 },
    TargetLocation = { X = 0, Y = 0, Z = 0 }, lastSquadTargetPosition = { X = 0, Y = 0, Z = 0 }, pushStance = 0, behaviourStance = 0,
    WeightedCenter = { X = 0, Y = 0 }, isEngaged = false, unitArr = {}, engagedSquads = {}, assignedRecruits = {}, equippedRecruits = {} }
  for i, m in ipairs(men) do s.unitArr[i] = man(h, m[1], m[2], m[3]) end
  squads[h] = s; return s
end
local sc = obj()
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) local s = squads[k.Value]; return s and #s.unitArr or 0 end
function sc:SetSkillActive() end
function sc:IsSkillActiveForSquad() return false end
local lordP = obj({ commandedSquads = {}, bIsPlayerPaused = false })
local S
local function world()
  C.start("friend", "friend1", {})
  S = C.s
  S.p1 = lordP; S.sc = sc; S.eng = obj({ gameSpeed = 1.0, unitArr = {} })
  S.host, S.mine, S.mir = {}, {}, {}
  squads, deaths = {}, {}
  C.m82trimNamed, C.m82trimLook = nil, nil
  return S
end
local function H(h, n) return { h = h, n = n, tx = 0, ty = 0, tz = 0, cx = 0, cy = 0, rs = 1, eng = false, sk = {}, ctl = 0 } end
local function look(h, n, dt) T = T + (dt or 0.25); local Hh = H(h, n); S.host[h] = Hh; local ok, e = pcall(Mi.mirror, Hh); return ok, e end
local function logText() local f = io.open(dir .. "friend1_log.txt", "rb"); local t = f and f:read("a") or ""; if f then f:close() end; return t end
local RET5 = { { -1, "Eberhart", 11 }, { -1, "Endres", 15 }, { -1, "Hanns", 12 }, { -1, "Jorg", 13 }, { -1, "Michel", 14 } }
local MARKS5 = { "-1.Eberhart", "-1.Endres", "-1.Hanns", "-1.Jorg", "-1.Michel" }
local function lists(h, a, e) S.hostLists = S.hostLists or {}; S.hostLists[h] = { rs = 1, a = a, e = e or a, key = "k", t = T } end

-- 1* a retinue one ahead, every man named by the host's lists (the host's fifth man still walking in there)
world(); squad(32, lordA, 3, RET5); lists(32, MARKS5)
S.mir[32] = { t = 0, pt = 0, matched = true }
for _ = 1, 11 do look(32, 4) end                     -- 2.75 s of looks, 5 here against the host's 4
check(#deaths == 0 and #squads[32].unitArr == 5, "1* a retinue one man ahead for 2.75 s, each man in the host's lists: nobody dies (" .. table.concat(deaths, ",") .. ")")
check(logText():find("each is in the host's lists of it", 1, true) ~= nil, "1* the rule says why nobody dies")
look(32, 5)
check(#deaths == 0, "1 the host's man joined: equal, nothing")

-- 2* a time left from the last send-home
world(); squad(32, lordA, 3, RET5); lists(32, MARKS5)
S.mir[32] = { t = 0, pt = 0, matched = true }
look(32, 0)                                          -- the host's unit home first: 5 here against 0 for one look
local saved = squads[32].unitArr; squads[32].unitArr = {}; squads[32].rallyingStatus = 0
for _ = 1, 40 do look(32, 0) end                     -- home here too: 10 s of looks at an empty unit
squads[32].unitArr = saved; squads[32].rallyingStatus = 1
look(32, 4, 0.25)                                    -- the next call-up: this copy one man ahead at its first look
check(#deaths == 0, "2* one man ahead at the first look of the next call-up, a time left from the send-home: nobody dies (" .. table.concat(deaths, ",") .. ")")

-- 3 a bandit squad (no host lists) one man ahead for 2 s of looks in a row: the net
world(); squad(77, lordB, 0, { { 0, "B1", 21 }, { 0, "B2", 22 }, { 0, "B3", 23 } })
S.mir[77] = { t = 0, pt = 0, matched = true }
for _ = 1, 8 do look(77, 2) end                      -- 2.0 s
look(77, 2)
check(#deaths == 1 and deaths[1] == "0.B3", "3 a bandit squad one ahead for 2 s of looks in a row: the last by unit id dies (" .. table.concat(deaths, ",") .. ")")
check(logText():find("0.B3@", 1, true) ~= nil, "3 the rule's death is in the log, with the man and his address")

-- 4* a look between that did not come to the rule starts the 2 s again
world(); squad(77, lordB, 0, { { 0, "B1", 21 }, { 0, "B2", 22 }, { 0, "B3", 23 } })
S.mir[77] = { t = 0, pt = 0, matched = true }
look(77, 2); look(77, 2); look(77, 2); look(77, 2)  -- 0.75 s
local keep = squads[77].unitArr; squads[77].unitArr = {}; look(77, 2); squads[77].unitArr = keep   -- one look: empty here
look(77, 2); look(77, 2); look(77, 2); look(77, 2)  -- 2.0 s after the first look
check(#deaths == 0, "4* a look between that did not come to the rule: the 2 s start again, nobody dies 2 s after the first (" .. table.concat(deaths, ",") .. ")")
for _ = 1, 5 do look(77, 2) end                      -- 2 s of looks in a row since
check(#deaths == 1, "4 then 2 s of looks in a row: the net (" .. table.concat(deaths, ",") .. ")")
world(); squad(77, lordB, 0, { { 0, "B1", 21 }, { 0, "B2", 22 }, { 0, "B3", 23 } })
S.mir[77] = { t = 0, pt = 0, matched = true }
look(77, 2, 1.0); look(77, 2, 1.0); look(77, 2, 1.0)  -- a host line a second, each look comes to the rule
check(#deaths == 1, "4 slow looks in a row (one a second): the net after 2 s (" .. table.concat(deaths, ",") .. ")")

-- 5* a retinue man the host's lists no longer name (the host's man died, his death line found nobody here)
world(); squad(32, lordA, 3, RET5)
lists(32, { "-1.Endres", "-1.Hanns", "-1.Jorg", "-1.Michel" })   -- Eberhart (unit id 11, the first) is gone on the host
S.mir[32] = { t = 0, pt = 0, matched = true }
for _ = 1, 10 do look(32, 4) end
check(#deaths == 1 and deaths[1] == "-1.Eberhart", "5* the man the host's lists do not name dies, not the last by unit id (" .. table.concat(deaths, ",") .. ")")
check(logText():find("not in the host's lists of it", 1, true) ~= nil, "5* the rule's death in the log says so")

-- 6 switches
world(); squad(32, lordA, 3, RET5); lists(32, MARKS5); C.m82trimNamed = false
S.mir[32] = { t = 0, pt = 0, matched = true }
for _ = 1, 10 do look(32, 4) end
check(#deaths == 1 and deaths[1] == "-1.Endres", "6 Coop.m82trimNamed = false: the old choice, the last by unit id (" .. table.concat(deaths, ",") .. ")")
world(); squad(77, lordB, 0, { { 0, "B1", 21 }, { 0, "B2", 22 }, { 0, "B3", 23 } }); C.m82trimLook = false
S.mir[77] = { t = 0, pt = 0, matched = true }
look(77, 2); look(77, 2, 1.0); for _ = 1, 4 do look(77, 2) end
check(#deaths == 1, "6 Coop.m82trimLook = false: the old timer, from the first look (" .. table.concat(deaths, ",") .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
