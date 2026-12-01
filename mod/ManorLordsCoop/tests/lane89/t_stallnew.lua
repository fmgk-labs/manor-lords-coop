-- Lane 89 desk test (no game), round 14, item 2 (bw: l89ab day 324, rival A2's new stall 93@9260,7421 at the game's
-- own priority 4 on the friend for its first frame, the host's 1 written 0.2 s later by the facts module's next tick):
-- EVERY STALL THIS COPY'S GAME SETS UP AT THE HOST'S PLACE TAKES THE HOST'S VALUES IN THE TICK IT APPEARS
-- (coop_x_people.lua newHereNow -> coop_facts.lua F.newHere; switch Coop.people.on.stallNewHere).
-- The harness is lane 82's t_stall82.lua's (THE GAME'S CALL case); the facts module is a stand-in that writes the
-- host's priority when called (F.newHere's own work is lane 64's t_newb.lua).
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_stallnew.lua mod/ManorLordsCoop/Scripts/coop_x_people.lua
local module
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local logs = {}
local calls = {}
_G.Coop = {
  people = { on = { grow = false, families = false, members = false } },
  register = function(_, m) module = m end,
  api = { valid = function(o) return o ~= nil and o.alive == true end, un = function(o) return o end, log = function(f, ...) logs[#logs + 1] = string.format(f, ...) end, send = function() end },
  events = { hostO = { zwei = "A2" } },
  -- the facts module: the host's line for the stall came first (priority 1); F.newHere writes it on the building
  facts = { newHere = function(b) calls[#calls + 1] = b; if b.hostLine then b.buildPriority = 1; return true end; return false end },
}
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
assert(loadfile(ARG1))()
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendRival = assert(upvalue(module.tick, "friendRival"), "friendRival not found")
local P = Coop.people
local function tlist(items)
  local a = { Empty = function(self) for i = #self, 1, -1 do rawset(self, i, nil) end end }
  for i, v in ipairs(items) do a[i] = v end
  return a
end
local fams = {}; for i = 1, 23 do fams[i] = {} end
local region = { alive = true, regionUniqueTag = { ToString = function() return "zwei" end }, workerFamilies = fams }
local function tr(x, y) return { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = x, Y = y, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } } end
local mk = { alive = true }
local nextAddr = 1000
local function stall(x, y, t)
  nextAddr = nextAddr + 1; local ad = nextAddr
  local b = { alive = true, Region = region, GetAddress = function() return ad end, buildPriority = 4, hostLine = true }   -- the game's own priority
  b.t = t or 93
  b.getRegion = function() return region end
  b.areaMasterBld = mk
  b.K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end
  b.getStallOwnerFamilyID = function() for i, F in ipairs(fams) do if F.familyStall == b then return i - 1 end end; return -1 end
  return b
end
local function e(t, pos, b, sf) return { key = t .. "@" .. pos, pos = pos, t = t, fn = 3, u = {}, us = "", b = b or { alive = true, Region = region }, sf = sf } end
local function jobs() local t = {}; for _, j in ipairs(P.jobs) do t[#t + 1] = j.kind .. " " .. j.key end; table.sort(t); return table.concat(t, ", ") end
local function reset() P.jobs = {}; P.queued = {}; P.since = {}; P.tries = {}; P.said = {}; P.stallHad = {}; P.stallMiss = {}; P.stallOnly = {}; P.stallCleared = {}; P.stallFam = {}; P.stallPlaceT = {}; P.stallGiveLogs = {}; P.stallGame = {}; P.ownTry = {}; P.heldMk = {}; P.pGame = {}; P.pMis = {};
  P.on.rivalRemove = true; P.on.rivalMake = true; P.on.rivalUpgrade = true; P.on.stallFamily = nil; logs = {}; for i = 1, 23 do fams[i] = {} end end

local function gameCall(switch)
  reset(); calls = {}; P.on.stallNewHere = switch
  mk.freeStallTransforms = tlist({ tr(92930, 74760) })
  local arrG = {}
  local wp = { alive = true, getRegion = function() return region end, canBuildingTypeSetupMarketStalls = function() return true end }
  local made
  wp.takeOverOrAddMarketStalls = function(self) if #mk.freeStallTransforms > 0 then made = stall(92930, 74760, 93); arrG[#arrG + 1] = made; mk.freeStallTransforms:Empty() end end
  fams[11].assignedTo = wp
  region.GetAddress = function() return 99 end
  Coop.api.btype = function(b) if b == mk then return 13 end; return b.t or 0 end
  mk.getRegion = function() return region end
  local S = { role = "friend", eng = { buildingArr = arrG, getRegionByPos = function() return region end } }
  arrG[1] = mk
  P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }
  P.hostB.A2.list[1].x, P.hostB.A2.list[1].y = 92930, 74760
  friendRival(S, 1400.0, { A2 = {} })                     -- one tick: the game's call sets the stall up
  return made
end

print("[1. the game's call sets the host's stall up here: the host's values written in that tick]")
local b = gameCall(nil)
local mine = 0; for _, x in ipairs(calls) do if x == b then mine = mine + 1 end end
check(b ~= nil and (P.stats.stallGameCall or 0) >= 1, "the stall stands at the host's place after the game's call (stallGameCall " .. tostring(P.stats.stallGameCall) .. ")")
check(mine >= 1 and b.buildPriority == 1, "F.newHere called with it in the same tick (" .. mine .. " call(s)); its priority the host's 1, never the game's 4 at the tick's end")
check((P.stats.stallNewHere or 0) >= 1, "counted: stallNewHere " .. tostring(P.stats.stallNewHere))
print("[2. the control: Coop.people.on.stallNewHere = false (as rel-0.2.9)]")
P.stats.stallNewHere = nil
b = gameCall(false)
check(b ~= nil and #calls == 0 and b.buildPriority == 4, "no call: the stall keeps the game's priority 4 until the facts module's next tick (" .. #calls .. " calls)")
P.on.stallNewHere = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
