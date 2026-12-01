-- Lane 83, round 14: desk test of the events module's camp removal when the camp is already gone here (l87s: lane 87's
-- values module collapsed it on the host's word; the town module's DEMOLISH then found no building and a resync was
-- asked). No game runs.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane83/t_camp_gone.lua mod/ManorLordsCoop/Scripts/coop_x_events.lua
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
table.unpack = table.unpack or unpack
local NOW = 1000.0
os.clock = function() return NOW end
_G.FName = function(s) return s end
_G.FindAllOf = function() return {} end
local LOG, mod = {}, nil
SENT = {}
local ADDR = 0x40000
local function obj(t) ADDR = ADDR + 16; t.__a = ADDR; t.__valid = true; t.GetAddress = function(self) return self.__a end; return t end
_G.Coop = { register = function(_, m) mod = m end,
  api = { un = function(x) return x end, valid = function(o) return type(o) == "table" and o.__valid == true end,
          log = function(fmt, ...) LOG[#LOG + 1] = string.format(fmt, ...) end, send = function(l) SENT[#SENT + 1] = l end,
          isPaused = function() return false end, btype = function(b) return b.type or 0 end, pawns = function() return {} end } }
assert(loadfile(ARG1))()
local C, E = _G.Coop, _G.Coop.events
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upv(f, name) local i = 1; while true do local n, v = debug.getupvalue(f, i); if not n then return end; if n == name then return v end; i = i + 1 end end
local fcg = mod and upv(mod.onMessage, "friendCampsGone")
local campGone = fcg and upv(fcg, "campGone")
check(type(campGone) == "function", "campGone is found (through the K line's quick look)")

local repairs = {}
C.join = { requestRepair = function(why) repairs[#repairs + 1] = why end, repairT = -100 }
local results = {}
C.town = { results = results, inject = function() return "events:1" end, api = { bident = function() return { x = 1, y = 2, z = 0 } end } }
local S = { role = "friend", worlds = 1, stats = {}, eng = obj({ unitArr = {} }), p1 = obj({}), sc = obj({}) }
-- a camp object: <standing> true = still a camp here (type 100), else what the collapse left (a ruin, type 75)
local function camp(standing, x, y)
  local t = standing and 100 or 75
  return obj({ type = t, GetType = function() return t end, K2_GetActorLocation = function() return { X = (x or -27790) + 0.0, Y = (y or 4540) + 0.0, Z = 0 } end })
end
S.eng.buildingArr = {}
local function has(s) for _, l in ipairs(LOG) do if l:find(s, 1, true) then return true end end return false end

-- 1 the l87s case: the removal was handed over; the town module found no building (gone here already)
local st = { t0 = NOW - 0.5, id = "events:1" }
results["events:1"] = "building not found"
campGone(S, NOW, "100@-9780,207", { b = camp() }, st)
check(#repairs == 0, "the town module found the camp gone here: no resync asked")
check(has("found it gone here already (building not found)"), "it says so in the log")
NOW = NOW + 12; campGone(S, NOW, "100@-9780,207", { b = camp() }, st)
check(#repairs == 0, "nor later (no 10 s resync for it)")
-- 2 the town module's own "already gone"
LOG = {}; local st2 = { t0 = NOW - 0.5, id = "events:2" }; results["events:2"] = "already gone"
campGone(S, NOW, "100@-2779,454", { b = camp() }, st2)
check(#repairs == 0 and has("already gone"), "the town module's \"already gone\": no resync")
-- 4 the town module's word alone is not enough: a camp still stands here at that place (a place read as 0,0,0, a
-- rounding): the resync of before
local still = camp(true, -97800, 2070); S.eng.buildingArr = { still }
local st4 = { t0 = NOW - 0.5, id = "events:4" }; results["events:4"] = "building not found"
campGone(S, NOW, "100@-9780,207", { b = still }, st4)
check(#repairs == 1, "\"building not found\" while this copy's list still has the camp at that place: a resync (" .. #repairs .. ")")
S.eng.buildingArr = {}; repairs = {}; C.join.requestRepair = function(why) repairs[#repairs + 1] = why end; C.join.repairT = -100
-- 3 a real refusal still asks for a resync (the rule of before)
local st3 = { t0 = NOW - 0.5, id = "events:3" }; results["events:3"] = "no helper"
campGone(S, NOW, "100@10542,-267", { b = camp() }, st3)
check(#repairs == 1, "a real refusal (\"no helper\") still asks a resync (" .. #repairs .. ")")

-- 5 (round 16) the host's quick look when its building list changed: a camp of its last map no longer in the list
local quick = mod and upv(mod.tick, "hostCampsQuick")
check(type(quick) == "function", "hostCampsQuick is found")
local H = { role = "host", worlds = 1, stats = {}, eng = obj({ unitArr = {} }), p1 = obj({}), sc = obj({}) }
local c1, c2 = camp(true, -27790, 4540), camp(true, -97800, 2070)
H.eng.buildingArr = { c1, c2, obj({ type = 3 }) }
E.campMap = { ["100@-2779,454"] = { b = c1, z = 480 }, ["100@-9780,207"] = { b = c2, z = 1311 } }
SENT = {}; quick(H, NOW)
check(#SENT == 0, "no camp left the list: nothing sent")
H.eng.buildingArr = { c2, obj({ type = 3 }) }        -- 100@-2779,454 left the building list (its object still valid)
SENT = {}; quick(H, NOW)
check(#SENT == 1 and SENT[1]:find("100@-9780,207~1311", 1, true) and not SENT[1]:find("-2779", 1, true), "a camp left the list: the K line at once without it (" .. tostring(SENT[1]) .. ")")
check(E.campMap["100@-2779,454"] == nil and E.campMap["100@-9780,207"] ~= nil, "and the host's map without it")
c2.__valid = false; SENT = {}; quick(H, NOW)
check(#SENT == 1 and SENT[1]:find(" %-$") ~= nil or (SENT[1] or ""):find("-$") ~= nil, "a camp whose object is gone: taken as gone too (" .. tostring(SENT[1]) .. ")")
E.campMap = nil; SENT = {}; quick(H, NOW)
check(#SENT == 0, "no map yet (a new world): nothing sent")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_camp_gone: " .. fail .. " failed") end
