-- Desk test (lane 64; the lead's calls on rel-0.2.9-int6 and int11, item 3): THE YOUNG'S RUNAWAY in the events module
-- (coop_x_events.lua: hostAnimalsGone, friendAnimalGone). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_young.lua mod/ManorLordsCoop/Scripts/coop_x_events.lua
-- The game runs a home-less lamb or calf away at its runaway timer's 30 like any animal; a friend's game no longer does
-- (the facts module's hold), so the host tells it: an E AG line marked "run", sent only when the young animal had no
-- Home at the last look and its timer, counted on by the days since, reaches 29, or (int11) when its own object, still
-- there after the game took it off its lists, says 30. A friend takes a young animal out on a run line only. The cases
-- came from research/.../lane_s21_64/probes/offline_events_test.lua (the int6 round), with that file's made-up game.
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
table.unpack = table.unpack or unpack
local pass, fail = 0, 0
local function say(s) print(s) end
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1 end; say((ok and "  PASS  " or "  FAIL  ") .. what) end

-- ---------------------------------------------------------------- the made-up game (offline_events_test.lua's)
local NOW = 1000.0
os.clock = function() return NOW end
local ADDR = 0x20000000
local function obj(t) ADDR = ADDR + 0x1000; t.__a = ADDR; t.__valid = true; t.GetAddress = function(self) return self.__a end; return t end
local function fstr(s) return { ToString = function() return s end } end
function FName(s) return { ToString = function() return s end, __fname = s } end
function FindAllOf() return {} end
function StaticFindObject() return nil end
local LOG, SENT = {}, {}
_G.Coop = { register = function(name, m) _G.Coop.mods = _G.Coop.mods or {}; _G.Coop.mods[name] = m end,
            api = { un = function(x) return x end, valid = function(o) return type(o) == "table" and o.__valid == true end,
                    log = function(fmt, ...) LOG[#LOG + 1] = string.format(fmt, ...) end, send = function(l) SENT[#SENT + 1] = l end,
                    isPaused = function() return false end, btype = function() return 0 end } }
local function logged(pat) for _, l in ipairs(LOG) do if l:find(pat) then return l end end end
local function sent(pat) for _, l in ipairs(SENT) do if l:find(pat) then return l end end end
local function unit(reg, fam, name, role, age, x, y)
  return obj({ DisplayName = fstr(name), workerFamilyID = fam, assignedUnitRole = role, Age = age, dead = false, Tags = {},
               realPos = { X = x, Y = y, Z = 0 }, assignedSquadID = { Value = 0 }, region = reg,
               isHumanCivilian = function() return true end,
               just_die = function(self) self.dead = true; self.died = (self.died or 0) + 1; reg.corpses[#reg.corpses + 1] = self end })
end
local function world(role)
  local S = { role = role, name = role, worlds = 1, worldT = 0, stats = {} }
  S.p1 = obj({ log = {}, shown = {}, addLog = function(self, tag, text, descr, opens, pos, actor) self.shown[#self.shown + 1] = { tag = tag.__fname, text = text } end })
  S.sc = obj({ IsValidSquad = function() return false end })
  local function region(tag, owner)
    local r = obj({ regionUniqueTag = fstr(tag), ownerPawn = owner, workerFamilies = {}, corpses = {}, residents = {} })
    -- the game's own animal count of a town (living animals of its list), as the gone scan asks it first
    r.getTotalLivestockCount = function(self) local n = 0; for _, u in ipairs(self.residents) do if not u.dead and (u.currentUnitRole or 0) >= 8 then n = n + 1 end end; return n end
    return r
  end
  S.zwei = region("zwei", S.p1); S.imm = region("imm", obj({})); S.wild = obj({ regionUniqueTag = fstr("wild"), workerFamilies = {}, corpses = {} })
  S.eng = obj({ regions = { S.zwei, S.imm, S.wild }, unitArr = {}, destroyed = {},
                destroyUnit = function(self, u)        -- what the engine's destroyUnit does (READ): the object is freed
                  self.destroyed[#self.destroyed + 1] = u; u.__valid = false
                  for _, r in ipairs(self.regions) do for i = #r.corpses, 1, -1 do if r.corpses[i] == u then table.remove(r.corpses, i) end end end
                  for i = #self.unitArr, 1, -1 do if self.unitArr[i] == u then table.remove(self.unitArr, i) end end
                end })
  S.add = function(reg, fam, name, role, age, x, y) local u = unit(reg, fam, name, role, age, x, y); S.eng.unitArr[#S.eng.unitArr + 1] = u; return u end
  return S
end
local function herd(S, role, name, x)
  local u = S.add(S.zwei, -1, name, role, 2, x, 2000)
  u.currentRegion, u.currentUnitRole = S.imm, role   -- it stands in another region; the town's own list holds it
  S.zwei.residents[#S.zwei.residents + 1] = u
  return u
end

-- ---------------------------------------------------------------- the module
local path = (arg and arg[1]) or ARG1
local f = assert(io.open(path, "rb")); local src = f:read("*a"); f:close()
local chunk = assert((loadstring or load)(src, "@coop_x_events.lua"))
say("module: " .. tostring(chunk()))
local E, M = _G.Coop.events, _G.Coop.mods.events
for _, k in ipairs({ "quests", "questStart", "answers", "camps", "owners", "people", "homes" }) do E.on[k] = false end   -- not under test here
local function tick(S, dt) NOW = NOW + (dt or 0); M.tick(S, NOW) end
local function feed(S, line) local w = {}; local full = "host 1.0 " .. line; for x in full:gmatch("%S+") do w[#w + 1] = x end; M.onMessage(S, "host", "E", w, full) end

say("\n[lane 64, the lead's call on rel-0.2.9-int6, item 3: THE YOUNG'S RUNAWAY: E AG ... run; a friend takes a young animal out on that line only]")
do
  local yH, yF = world("host"), world("friend")
  local day = 400; yH.eng.getDaysTotal = function() return day end
  local function outOfTown(S, u) local r = S.zwei.residents; for i = #r, 1, -1 do if r[i] == u then table.remove(r, i) end end end
  local pen = obj({}); yH.eng.buildingArr = { pen }
  local lambRun = herd(yH, 11, "Lamm", 1000); lambRun.livestockRunawayTimer = 29                         -- no home, 29 days
  local lambHome = herd(yH, 11, "Heim", 2000); lambHome.livestockRunawayTimer = 29; lambHome.Home = pen  -- housed after 29 days
  local lambYoung = herd(yH, 11, "Klein", 3000); lambYoung.livestockRunawayTimer = 10                    -- no home, 10 days
  local calfLate = herd(yH, 22, "Kalb", 4000); calfLate.livestockRunawayTimer = 28                       -- no home, 28 days
  local calfStay = herd(yH, 22, "Bleib", 5000); calfStay.livestockRunawayTimer = 29                      -- no home, 29 days
  herd(yH, 11, "Rest", 6000); herd(yH, 22, "Kuh", 7000)
  E.goneSerial = 500; E.stats.animalGoneYoungNotRun = nil; E.stats.animalGoneYoungRun = nil
  SENT = {}; LOG = {}; tick(yH, 0); tick(yH, 1.1)                    -- the first look: the young are known with timer, day, home
  check(not sent("^E AG "), "the first look: nothing told")
  check(logged("young role 11 'Lamm' %(unit id .-%) has no home, runaway timer 29 on day 400") ~= nil and logged("'Heim'") == nil and logged("'Klein'") == nil,
    "a home-less young animal at 28 or more is logged (not the housed lamb, not the lamb of 10)")
  -- the day change: the game runs the home-less lamb of 29 away; the housed lamb of 29 and the lamb of 10 go another way
  -- (grown up by a new unit); the calf of 29 is marked (30) and still here at the first look
  day = 401
  yH.eng:destroyUnit(lambRun); outOfTown(yH, lambRun)
  yH.eng:destroyUnit(lambHome); outOfTown(yH, lambHome)
  yH.eng:destroyUnit(lambYoung); outOfTown(yH, lambYoung)
  calfStay.livestockRunawayTimer = 30
  SENT = {}; LOG = {}; tick(yH, 1.1)
  local ag = {}; for _, l in ipairs(SENT) do if l:match("^E AG ") then ag[#ag + 1] = l end end
  check(#ag == 1 and ag[1]:find(" zwei 11 'Lamm 1 1000,2000,0 ", 1, true) ~= nil and ag[1]:match(" run$") ~= nil,
    "the home-less lamb of 29 gone at the day change: one E AG line (1 lamb left on the host), marked run: " .. tostring(ag[1]))
  check((E.stats.animalGoneYoungNotRun or 0) == 2 and (E.stats.animalGoneYoungRun or 0) == 1,
    "the housed lamb of 29 and the home-less lamb of 10: not told (animalGoneYoungNotRun 2, animalGoneYoungRun 1)")
  check(logged("left with its home building") == nil, "a young animal not told reads no building list (no 'left with its home building' line)")
  -- the next look the same day: the calf marked at 30 is gone now
  yH.eng:destroyUnit(calfStay); outOfTown(yH, calfStay)
  SENT = {}; tick(yH, 1.1)
  local ag2 = sent("^E AG [%d]+ zwei 22 'Bleib ")
  check(ag2 ~= nil and ag2:match(" run$") ~= nil, "a calf still here at the first look after the day change (timer 30) and gone at the next look: told, run: " .. tostring(ag2))
  -- the calf of 28 (its timer as the last look of day 401 read it) gone at the next day change: 28 + 1 day reaches 29
  day = 402; yH.eng:destroyUnit(calfLate); outOfTown(yH, calfLate)
  SENT = {}; tick(yH, 1.1)
  local ag3 = sent("^E AG [%d]+ zwei 22 'Kalb ")
  check(ag3 ~= nil and ag3:match(" run$") ~= nil, "the calf of 28 gone at the next day change (28 + 1 day: the day of slack): told, run")
  -- the switch: E.on.youngRun = false (host): the young are not kept, nothing told
  local y2 = herd(yH, 11, "Aus", 8000); y2.livestockRunawayTimer = 29
  E.on.youngRun = false; SENT = {}; tick(yH, 11)
  day = 403; yH.eng:destroyUnit(y2); outOfTown(yH, y2); tick(yH, 1.1)
  check(not sent("^E AG "), "E.on.youngRun = false: a home-less lamb of 29 gone at the day change is not told")
  E.on.youngRun = nil
  -- THE FRIEND, through the real inbox (onMessage): its lamb of the host's name goes on the run line
  local fLamm, fRest = herd(yF, 11, "Lamm", 1100), herd(yF, 11, "Rest", 6100)
  local fBleib, fKuh, fKalb = herd(yF, 22, "Bleib", 5100), herd(yF, 22, "Kuh", 7100), herd(yF, 22, "Kalb", 4100)
  local function destroyedN(S, u) local n = 0; for _, x in ipairs(S.eng.destroyed) do if x == u then n = n + 1 end end; return n end
  LOG = {}; tick(yF, 0)
  feed(yF, "E AG 600 zwei 11 'Rest 1 6000,2000,0 - - -"); tick(yF, 0.1)
  check(destroyedN(yF, fRest) == 0 and destroyedN(yF, fLamm) == 0, "a young animal's line WITHOUT run (an older host, or a lamb grown up): nothing taken out")
  feed(yF, ag[1] or "E AG 0 zwei 11 'x 0 0,0,0 - - -"); tick(yF, 0.1)
  check(destroyedN(yF, fLamm) == 1 and destroyedN(yF, fRest) == 0 and not fLamm.dead,
    "the host's run line for Lamm: the friend's lamb Lamm is taken out (destroyUnit, no body); Rest stays")
  feed(yF, ag[1] or "E AG 0 zwei 11 'x 0 0,0,0 - - -"); tick(yF, 0.1)
  check(destroyedN(yF, fLamm) == 1, "the same line twice: taken out once")
  feed(yF, ag2 or "E AG 0 zwei 22 'x 0 0,0,0 - - -"); tick(yF, 0.1)
  check(destroyedN(yF, fBleib) == 1 and destroyedN(yF, fKuh) == 0 and destroyedN(yF, fKalb) == 0, "the calf's run line (2 calves left on the host, 3 here): the friend's calf Bleib goes, Kuh and Kalb stay")
  feed(yF, "E AG 601 zwei 11 'Rest 1 6000,2000,0 - - - run"); tick(yF, 0.1)
  check(destroyedN(yF, fRest) == 0, "a run line while this copy has no more lambs than the host (1 and 1): nothing taken out")
end

say("\n[the lead's call on rel-0.2.9-int11, item 3: A TIMER THAT JUMPED WITHIN ONE DAY: the young animal's own object says 30]")
do
  local jH = world("host")
  local day = 500; jH.eng.getDaysTotal = function() return day end
  local function offLists(S, u)                      -- what the game's runaway does at once: off the town's list and the unit list
    local r = S.zwei.residents; for i = #r, 1, -1 do if r[i] == u then table.remove(r, i) end end
    local a = S.eng.unitArr; for i = #a, 1, -1 do if a[i] == u then table.remove(a, i) end end
  end
  local jumped = herd(jH, 11, "Sprung", 1000); jumped.livestockRunawayTimer = 0      -- no home, timer 0
  local grown = herd(jH, 22, "Gross", 2000); grown.livestockRunawayTimer = 0         -- no home, timer 0
  herd(jH, 11, "Bleibt", 3000); herd(jH, 22, "Auch", 4000)
  E.goneSerial = 700; E.stats.animalGoneYoungRunObj = nil; E.stats.animalGoneYoungNotRun = nil
  SENT = {}; LOG = {}; tick(jH, 0); tick(jH, 1.1)              -- the look reads both at 0
  -- the console writes 29 within the day (no look after it); the day change makes 30: the game takes the lamb off its
  -- lists, its object stays (l64yr1: 14 to 38 s) with timer 30. The calf leaves its lists too (grown up by a new unit),
  -- its object says 0
  jumped.livestockRunawayTimer = 30; day = 501; offLists(jH, jumped); offLists(jH, grown)
  tick(jH, 1.1)
  local agJ = sent("^E AG [%d]+ zwei 11 'Sprung ")
  check(agJ ~= nil and agJ:match(" run$") ~= nil and (E.stats.animalGoneYoungRunObj or 0) == 1 and logged("its object's timer 30 now %(0 at the look before%)") ~= nil,
    "the lamb whose timer jumped 0 -> 29 within the day: told, run, by its own object's 30 (" .. tostring(agJ) .. ")")
  check(sent("^E AG [%d]+ zwei 22 ") == nil and (E.stats.animalGoneYoungNotRun or 0) == 1,
    "the calf gone the same way with its object at 0 (grown up): not told (animalGoneYoungNotRun 1)")
  -- a housed lamb (it had a home at the look before) is never read after it left, whatever its object says
  local pen = obj({}); local housed = herd(jH, 11, "Heimweh", 6000); housed.livestockRunawayTimer = 0; housed.Home = pen
  SENT = {}; tick(jH, 11)                                       -- read at 0, housed
  offLists(jH, housed); housed.livestockRunawayTimer = 30
  tick(jH, 1.1)
  check(sent("^E AG [%d]+ zwei 11 'Heimweh ") == nil, "a housed lamb gone (its object at 30): its object is not read, not told")
  -- an object the guard calls freed is never read
  local freed = herd(jH, 11, "Weg", 5000); freed.livestockRunawayTimer = 0
  SENT = {}; tick(jH, 11)                                       -- read at 0
  offLists(jH, freed); freed.__valid = false; freed.livestockRunawayTimer = 30
  tick(jH, 1.1)
  check(sent("^E AG ") == nil, "a young animal's object that valid() calls gone (freed): not read, not told")
end

say(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then say("--- log ---"); for _, l in ipairs(LOG) do say(l) end end
if fail > 0 then error("t_young failed") end
