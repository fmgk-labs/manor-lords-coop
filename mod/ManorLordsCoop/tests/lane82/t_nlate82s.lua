-- Desk test (lane 82, task 82s): the men's line (MU) the host sends after each new squad's N line does not end the
-- wait of lane 76's batch. Lane 76's t_newsquads.lua set-up. Run: luacheck.py run <this file> <an empty folder>
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_newsquads.lua <an empty folder>
-- It loads the real coop.lua; squads, the lords, the host's lines and the clock are the test's own.
-- What it shows: the squads the host made in one tick (N lines in a row) are made here in ONE call of the inbox, so
-- no frame of this copy shows a part of a new army (session l76i: 18 soldiers for a frame where the host had 126).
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
_G.FName = function(s) return s end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

dofile(scripts .. "coop.lua")
local C = _G.Coop
local squads, nextH, removedAsk = {}, 500, {}
local lord = { IsValid = function() return true end, GetAddress = function() return 1 end, bIsPlayerPaused = false, commandedSquads = {} }
local rival = { IsValid = function() return true end, GetAddress = function() return 2 end, commandedSquads = {}, isBandit = false }
local sizes = { Brigands = 18, mercenary_infantry = 36, mercenary_spearmen = 36, Mercenary_Archers = 36 }
local sc = { IsValid = function() return true end }
function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
function sc:GetSquad(k) return squads[k.Value] end
function sc:GetUnitCount(k) return squads[k.Value].n end
function sc:RequestRemoveSquad(k) removedAsk[k.Value] = true; squads[k.Value] = nil end
function sc:SetSkillActive() end
local eng = { IsValid = function() return true end, gameSpeed = 1.0 }
function eng:getPawnBySetupIndex(i) return i == 1 and rival or nil end
function eng:spawnCompleteUnit(name, loc, rot, owner)
  nextH = nextH + 1
  squads[nextH] = { n = sizes[name] or 30, unitType = { ToString = function() return name end }, Control = 0, isEngaged = false, targetSquad = { Value = 0 }, engagedSquads = {}, activeSkills = {}, unitArr = {} }
  owner.commandedSquads[#owner.commandedSquads + 1] = { Value = nextH }
  return { Value = nextH }
end
-- soldiers of the rival lord on this copy, as the daily comparison counts them
local function rivalMen() local n = 0; for _, e in ipairs(rival.commandedSquads) do if squads[e.Value] then n = n + squads[e.Value].n end end; return n end
local polls = {}
C.devLink = { recv = function() local p = table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end }
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  S.p1 = lord; S.sc = sc; S.eng = eng
  S.pawns = { lord, rival }; S.pawnsT = 1e9
  squads, removedAsk = {}, {}; rival.commandedSquads = {}; lord.commandedSquads = {}; polls = {}; C.hold = nil; C.nBatch = nil
  return S
end
local seq = 0
local function N(h, typ, owner, n) seq = seq + 1; return string.format("%d %.3f N %d %s %s 100 200 0 %d -", seq, T, h, typ, owner or "A1", n or sizes[typ] or 30) end
local function other(kind, rest) seq = seq + 1; return string.format("%d %.3f %s %s", seq, T, kind, rest or "") end
-- one poll of the inbox, 20 ms later; returns the rival's soldiers after it (what the next frame shows)
local function poll(lines) polls[#polls + 1] = lines or {}; T = T + 0.02; C.s.pawnsT = T; C.friendInboxFn(); return rivalMen() end
local army = function() return { N(21, "Brigands"), N(22, "mercenary_infantry"), N(23, "mercenary_spearmen"), N(24, "Mercenary_Archers") } end


local function MU(h, n) return other("MU", string.format("%d %d #1=1,1,0;#2=1,1,0", h, n)) end
local function withMu() local a = army(); return { a[1], MU(21, 18), a[2], MU(22, 36) }, { a[3], MU(23, 36), a[4], MU(24, 36), other("ZZ") } end
-- the l89ag case: N, MU, N, MU in one poll, the rest and the look's state line in the next
T = T + 20; local S = world(); local p1, p2 = withMu()
local seen = { poll(p1), poll(p2) }
check(seen[1] == 0 and seen[2] == 126, "four squads, each N line followed by its MU line, over two polls: this copy shows " .. seen[1] .. " then " .. seen[2] .. " soldiers (never a part)")
check(S.stats.created == 4 and S.stats.newLate == 4 and S.stats.newBatches == 1, "one batch; the four MU lines were handled after it (" .. tostring(S.stats.newLate) .. ")")
check((S.nerr or 0) == 0, "no error counted (" .. tostring(S.nerr) .. ")")
-- the control: the switch off shows the fault
T = T + 20; S = world(); p1, p2 = withMu(); C.m82nLate = false
seen = { poll(p1), poll(p2) }; C.m82nLate = nil
check(seen[1] == 54 and seen[2] == 126, "Coop.m82nLate = false, as before: " .. seen[1] .. " then " .. seen[2] .. " (54 is a count the host never had)")
-- an MU line of another squad lets them wait; nothing kept
T = T + 20; S = world(); local a = army()
seen = { poll({ a[1], MU(999, 5) }), poll({ a[2], other("ZZ") }) }
check(seen[1] == 0 and seen[2] == 54 and (S.stats.newLate or 0) == 0, "an MU line of another squad lets the new squads wait (" .. seen[1] .. " then " .. seen[2] .. ")")
-- the second poll comes 0.16 s after the first (one long tick of this copy) and holds the look's state line: one batch
T = T + 20; S = world(); p1, p2 = withMu()
seen = { poll(p1) }; T = T + 0.14; seen[2] = poll(p2)
check(seen[1] == 0 and seen[2] == 126, "the second poll 0.16 s later, with the state line: " .. seen[1] .. " then " .. seen[2] .. " (the lines are handled before the 0.15 s limit is looked at)")
-- LEFT AS IT IS (lane 76's limit): an empty poll 0.15 s after the first line makes the part that has come
T = T + 20; S = world(); p1, p2 = withMu()
seen = { poll(p1) }; T = T + 0.14; seen[2] = poll({}); seen[3] = poll(p2)
check(seen[2] == 54 and seen[3] == 126, "the rest comes later than 0.15 s, with a poll in between: " .. seen[2] .. " then " .. seen[3] .. " (the limit of lane 76 still splits the army: not changed here)")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_nlate82s failed") end
