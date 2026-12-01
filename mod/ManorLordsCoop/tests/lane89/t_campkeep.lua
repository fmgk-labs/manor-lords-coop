-- Desk test (lane 89, round 5, item 4): THE TRY'S SQUAD KEPT WHILE ITS CAMP COMES (coop_x_events.lua E.campAt with the
-- core's line, adoptLate's keptNoCamp; coop.lua's makeSquad: the line passed to campAt, S.campNoMore, C.makeSquadFn).
-- Runs WITHOUT the game; loads the real coop.lua and coop_x_events.lua:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_campkeep.lua <an empty folder>
-- l89g day 361, l89h day 365: the squad's try found no camp in its frame; its squad was asked away and the core made the
-- host's squad beside it: two squads of brigands for a moment where the host had one (en unitArr). The lead's challenge
-- for the fallback (no camp within 1.5 s): never a moment with no squad where the host has one.
-- (the harness is lane 76's t_newsquads.lua)
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane89/[^/]*$") or ".") .. "/Scripts/"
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
_G.RegisterHook = function() return 1, 2 end
_G.FindAllOf = function() return {} end
_G.StaticFindObject = function() return nil end
_G.FName = function(s) return s end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

dofile(scripts .. "coop.lua")
local C = _G.Coop
dofile(scripts .. "coop_x_events.lua")
local E = C.events
check(E and E.campAt and E.adoptLate and C.makeSquadFn, "0. the core's makeSquad is given to the events module (C.makeSquadFn); E.campAt and adoptLate there")

local ADDR = 0x5000
local function obj(t) ADDR = ADDR + 16; local a = ADDR; t.IsValid = function() return true end; t.GetAddress = function() return a end; return t end
local squads, nextH = {}, 500
local calls, bandit, lord, sc, eng, camps, pendingCamp
local function live() local n = 0; for _, e in ipairs(bandit.commandedSquads) do if squads[e.Value] then n = n + 1 end end; return n end
local function men(h) local ua = {}; for i = 1, 18 do ua[i] = obj({ realPos = { X = 0, Y = 0, Z = 0 }, K2_SetActorLocation = function() end }) end; return ua end
local function world()
  C.start("friend", "friend1", {})
  local S = C.s
  calls, camps, squads, nextH, pendingCamp = {}, 0, {}, 500, nil
  lord = obj({ bIsPlayerPaused = false, commandedSquads = {} })
  bandit = obj({ isBandit = true, commandedSquads = {} })
  sc = obj({})
  function sc:IsValidSquad(k) return squads[k.Value] ~= nil end
  function sc:GetSquad(k) return squads[k.Value] end
  function sc:GetUnitCount(k) return squads[k.Value] and 18 or 0 end
  function sc:RequestRemoveSquad(k) calls[#calls + 1] = string.format("remove %d (bandit squads standing: %d)", k.Value, live()); squads[k.Value] = nil end
  function sc:SetSkillActive() end
  eng = obj({ gameSpeed = 1.0, buildingArr = {} })
  function eng:getPawnBySetupIndex() return nil end
  function eng:spawnBanditCamp()                                -- the game's camp and its squad: the camp in the list a frame later
    camps = camps + 1; nextH = nextH + 1
    squads[nextH] = { unitArr = men(), unitType = { ToString = function() return "Brigands" end }, Control = 4, WeightedCenter = { X = 0, Y = 0 }, targetSquad = { Value = 0 }, engagedSquads = {}, activeSkills = {} }
    bandit.commandedSquads[#bandit.commandedSquads + 1] = { Value = nextH }
    local at = { X = 55000, Y = 66000, Z = 0 }
    pendingCamp = obj({ type = 100, ownerPawn = bandit, GetType = function(c) return c.type end, K2_GetActorLocation = function() return at end,
      K2_SetActorLocation = function(_, p) at = { X = p.X, Y = p.Y, Z = p.Z } end })
    calls[#calls + 1] = "spawnBanditCamp"
  end
  function eng:spawnCompleteUnit(name, loc, rot, owner)
    calls[#calls + 1] = string.format("spawnCompleteUnit %s (bandit squads standing: %d)", tostring(name), live())
    nextH = nextH + 1
    squads[nextH] = { unitArr = men(), unitType = { ToString = function() return name end }, Control = 0, WeightedCenter = { X = 0, Y = 0 }, targetSquad = { Value = 0 }, engagedSquads = {}, activeSkills = {} }
    owner.commandedSquads[#owner.commandedSquads + 1] = { Value = nextH }
    return { Value = nextH }
  end
  S.p1 = lord; S.sc = sc; S.eng = eng
  S.pawns = { lord, bandit }; S.pawnsT = 1e9
  E.campAsked = {}; E.lateCamps = {}; E.lateTaken = {}; E.hostK = {}
  return S
end
local seq = 0
local function campLine(h) seq = seq + 1; return string.format("%d %.3f N %d Brigands B 100 200 0 18 - camp=-1084,-6910,0", seq, T, h) end
local function other(kind, rest) seq = seq + 1; return string.format("%d %.3f %s %s", seq, T, kind, rest or "") end
local polls = {}
C.devLink = { recv = function() local p = table.remove(polls, 1) or {}; local ends = {}; for i = 1, #p do ends[i] = i end; return p, ends end }
local function poll(lines) polls[#polls + 1] = lines or {}; T = T + 0.02; C.s.pawnsT = T; C.friendInboxFn() end
local function frameLater() eng.buildingArr[#eng.buildingArr + 1] = pendingCamp; pendingCamp = nil end
local function has(list, s) for _, l in ipairs(list) do if l:find(s, 1, true) then return true end end return false end

-- 1. the host's camp brigands: the try finds no camp in its frame; its squad is kept as the host's (one squad, not two)
local S = world()
poll({ campLine(41), other("ZZ") })
local hs = S.h2l[41]
check(hs and squads[hs] and live() == 1 and not has(calls, "remove") and not has(calls, "spawnCompleteUnit"),
  "1. no camp in the try's frame: the try's squad " .. tostring(hs) .. " is the host's 41; one bandit squad standing, nothing asked away, nothing more made (" .. table.concat(calls, "; ") .. ")")
check(#E.lateCamps == 1 and E.lateCamps[1].squad == hs, "1. ... its camp is looked for in the next ticks")
-- 2. a frame later the camp comes: taken, moved to the host's place; the kept squad stays the host's
frameLater(); T = T + 0.05; E.adoptLate(S, T)
local cb = eng.buildingArr[#eng.buildingArr]
check(cb and cb.K2_GetActorLocation().X == -10840 and S.h2l[41] == hs and live() == 1 and camps == 1 and #E.lateCamps == 0,
  "2. the camp a frame later: taken and moved to the host's place; the same squad stays the host's, one camp made")

-- 3. THE FALLBACK (the lead's challenge): no camp in 1.5 s. The host's squad is made first by the core, then the try's
--    squad asked away: never a moment with no squad
S = world()
poll({ campLine(42), other("ZZ") })
hs = S.h2l[42]
local seen0 = live()
T = T + 1.6; S.pawnsT = T; calls = {}; E.adoptLate(S, T)      -- (the pawn list fresh, as a poll keeps it)
local made = S.h2l[42]
check(#calls == 2 and calls[1]:find("^spawnCompleteUnit") and calls[2]:find("^remove " .. tostring(hs)),
  "3. no camp in 1.5 s: the host's squad made first, then the try's squad asked away (" .. table.concat(calls, "; ") .. ")")
check(seen0 == 1 and calls[1]:find("standing: 1)", 1, true) and calls[2]:find("standing: 2)", 1, true),
  "3. ... one squad standing before, the try's still there while the new one is made, the try's then asked away: never none")
check(made and made ~= hs and S.l2h[made] == 42 and S.l2h[hs] == nil and live() == 1 and camps == 1 and not (S.campNoMore and S.campNoMore[42]),
  "3. ... the host's 42 is the core's new squad " .. tostring(made) .. "; no second camp (the camp path skipped); nothing left marked")

-- 4. the core made nothing (its make refused): the kept squad stays tied, nothing asked away
S = world()
poll({ campLine(43), other("ZZ") })
hs = S.h2l[43]
local mk = C.makeSquadFn; C.makeSquadFn = function() end
T = T + 1.6; calls = {}; E.adoptLate(S, T)
C.makeSquadFn = mk
check(S.h2l[43] == hs and S.l2h[hs] == 43 and #calls == 0 and live() == 1, "4. the core made nothing: the kept squad stays the host's, nothing asked away")

-- 5. switched off: the try's squad asked away at once and the core makes the host's (as before)
S = world()
E.on.campKeepSquad = false
poll({ campLine(44), other("ZZ") })
check(has(calls, "remove") and has(calls, "spawnCompleteUnit") and S.h2l[44] and #E.lateCamps == 1 and E.lateCamps[1].squad == nil,
  "5. Coop.events.on.campKeepSquad = false: asked away at once, the core's own squad (as before)")
E.on.campKeepSquad = nil

-- 6. an older core (no line given to campAt): as before
S = world()
local h6, why6 = E.campAt(S, -10840, -69100, 0, 1000, 2000, 0, bandit)
check(h6 == nil and has(calls, "remove") and tostring(why6):find("asked away", 1, true), "6. no line from the core (an older coop.lua): the try's squad asked away at once, as before")

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
