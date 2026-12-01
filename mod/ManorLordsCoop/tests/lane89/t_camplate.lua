-- Desk test (lane 89, round 2, item 5): THE LATE CAMP. A camp the game's spawnBanditCamp did not show in the building
-- list in the frame of the call is looked for in the next ticks and taken then (coop_x_events.lua lateCamp, adoptLate;
-- switch Coop.events.on.campLate), by the squad's try (E.campAt) and by the scan's rule (campMake); no repair is asked
-- while it may still come. No game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_camplate.lua mod/ManorLordsCoop/Scripts/coop_x_events.lua
-- The cases of l89d day 361 (the squad's try found no camp at 351.07; made by the scan's rule 2.1 s later: six rows
-- stale 3.1 s) and l89e day 361 (campMake found none in its frame and asked for a repair: a resync). The list search is
-- skipped as the test switch Coop.m83testCampSkipList does (lane 83, round 17).
-- (the harness is lane 90's t90_camp.lua)
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
table.unpack = table.unpack or unpack
local NOW = 1000.0
os.clock = function() return NOW end
local ADDR = 0x40000
local function obj(t) ADDR = ADDR + 16; t.__a = ADDR; t.__valid = true; t.GetAddress = function(self) return self.__a end; return t end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
local LOG, repairs = {}, {}
_G.Coop = { register = function() end,
  api = { un = function(x) return x end, valid = function(o) return type(o) == "table" and o.__valid == true end,
          log = function(fmt, ...) LOG[#LOG + 1] = string.format(fmt, ...) end, send = function() end,
          isPaused = function() return false end, btype = function(b) return b.type or 0 end, pawns = function() return {} end } }
assert(loadfile(ARG1))()
local C, E = _G.Coop, _G.Coop.events
C.join = { requestRepair = function(why) repairs[#repairs + 1] = why end, repairT = -100 }
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function has(s) for _, l in ipairs(LOG) do if l:find(s, 1, true) then return true end end return false end
local nextH, squads = 600, {}
local bandit
local function camp(x, y)
  local at = { X = x, Y = y, Z = 0 }
  return obj({ type = 100, ownerPawn = bandit, GetType = function(c) return c.type end, K2_GetActorLocation = function() return at end,
               K2_SetActorLocation = function(c, p) at = { X = p.X, Y = p.Y, Z = p.Z } end })
end
local pendingCamp
local function world()
  squads = {}; LOG = {}; repairs = {}
  bandit = obj({ isBandit = true, commandedSquads = { { Value = 501 } } })
  local S = { role = "friend", worlds = 1, stats = {}, l2h = {}, h2l = {} }
  S.p1 = obj({})
  S.sc = obj({ IsValidSquad = function(_, k) return squads[k.Value] ~= nil end, GetSquad = function(_, k) return squads[k.Value] end,
               RequestRemoveSquad = function() end })
  squads[501] = { unitArr = {} }
  S.eng = obj({ buildingArr = {}, spawnBanditCamp = function(self)
    nextH = nextH + 1; squads[nextH] = { unitArr = {}, WeightedCenter = { X = 0, Y = 0 } }; bandit.commandedSquads[#bandit.commandedSquads + 1] = { Value = nextH }
    pendingCamp = camp(55000, 66000)                         -- the game's camp, at the place it rolled: in the list a frame later
  end })
  E.campAsked = {}; E.lateCamps = {}; E.lateTaken = {}; E.hostK = {}
  return S
end
local function frameLater(S) S.eng.buildingArr[#S.eng.buildingArr + 1] = pendingCamp; pendingCamp = nil end
-- 1. the squad's try (campAt) finds no camp in its frame (the list search skipped, as the test switch does); a frame
--    later the camp is in the list: taken, moved to the host's place, marked taken
local S = world()
C.m83testCampSkipList = true
local h, why = E.campAt(S, -10840, -69100, 0, -10840, -69100, 0, bandit)
ok(h == nil and tostring(why):find("looked for in the next ticks", 1, true), "1. the squad's try: no camp in its frame, looked for in the next ticks (" .. tostring(why) .. ")")
frameLater(S)                                                       -- a frame later the game's camp is in the list
NOW = NOW + 0.05; E.adoptLate(S, NOW)
local c1 = S.eng.buildingArr[#S.eng.buildingArr]
ok(c1 and c1.K2_GetActorLocation().X == -10840 and E.campAsked["100@-1084,-6910"] and has("came 0.05 s after it"), "1. ... the camp found in the next tick: moved to the host's place, taken as the host's camp")
ok(#E.lateCamps == 0 and #repairs == 0, "1. ... nothing left waiting, no repair")
-- 2. the scan's rule (campMake through campsMissing): no camp in its frame -> no repair; the camp comes a frame later
S = world()
E.hostK = { ["100@-1564,-4870"] = 0 }
local fcg
for i = 1, 200 do local n, v = debug.getupvalue(Coop.events.adoptLate, i); if not n then break end end
-- campsMissing is reached through the scan's friendCamps; here it is called as the scan would, through its upvalue
local function upv(f, name) local i = 1; while true do local n, v = debug.getupvalue(f, i); if not n then return end; if n == name then return v end; i = i + 1 end end
local function findFn(name)
  local seen = {}
  local function walk(f, depth)
    if depth > 4 or seen[f] then return end; seen[f] = true
    local i = 1
    while true do
      local n, v = debug.getupvalue(f, i); if not n then return end
      if n == name and type(v) == "function" then return v end
      if type(v) == "function" then local r = walk(v, depth + 1); if r then return r end end
      i = i + 1
    end
  end
  return walk(E.campAt, 0) or walk(E.adoptLate, 0)
end
local campMake = E.campMakeTest
ok(type(campMake) == "function", "2. campMake is found")
local okM, made, how = pcall(campMake, S, "100@-1564,-4870", 0, {})
ok(okM and made == false and how == "pending" and #repairs == 0, "2. campMake: no camp in its frame -> 'pending', no repair (" .. tostring(how) .. ")")
frameLater(S)
NOW = NOW + 0.1; E.adoptLate(S, NOW)
local c2 = S.eng.buildingArr[#S.eng.buildingArr]
ok(c2 and c2.K2_GetActorLocation().X == -15640 and E.campAsked["100@-1564,-4870"] and #repairs == 0, "2. ... taken a frame later at the host's place, no repair")
-- 3. none comes in 1.5 s: campMake's failure is what it was (missing, a repair); the squad's try only logs
S = world(); E.hostK = { ["100@-1564,-4870"] = 0 }
campMake(S, "100@-1564,-4870", 0, {}); pendingCamp = nil
NOW = NOW + 1.6; E.adoptLate(S, NOW)
ok(#repairs == 1 and has("none came in 1.5 s"), "3. campMake's camp did not come in 1.5 s: missing, a repair as before")
-- 4. a camp standing on a camp place the host names (one campMake moved there) is never taken by a late try
S = world(); E.hostK = { ["100@-1564,-4870"] = 0 }
C.m83testCampSkipList = true
E.campAt(S, -10840, -69100, 0, -10840, -69100, 0, bandit)            -- the squad's try: pending (its own camp unseen)
pendingCamp = nil                                                   -- (its own camp never comes here)
local placed = camp(-15640, -48700); S.eng.buildingArr[#S.eng.buildingArr + 1] = placed   -- a camp at a host camp place, newer
NOW = NOW + 0.05; E.adoptLate(S, NOW)
ok(placed.K2_GetActorLocation().X == -15640, "4. a camp at a place the host's list names is not taken by the late try (it stays at -15640)")
-- 5. the switch off: campMake's failure asks for the repair at once, as before
S = world(); E.hostK = { ["100@-1564,-4870"] = 0 }
E.on.campLate = false
local _, _, how5 = pcall(campMake, S, "100@-1564,-4870", 0, {})
ok(how5 == "the game made no camp", "5. Coop.events.on.campLate = false: campMake's failure as before (" .. tostring(how5) .. ")")
E.on.campLate = true
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
