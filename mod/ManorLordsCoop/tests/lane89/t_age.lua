-- Desk test (lane 89, task 89 item 5): a building's tracker DateCreated is the host's (coop_x_stats.lua ST A; switch
-- Coop.stats.on.age). The panel's yield word (GetYieldStatus 4b99870) scales the goods made by the building's age while
-- it is younger than the window (30 days; read in the game file of a test copy): l89c day 334, a rival's new building
-- 4@10880,6860 showed 4 on the host and 3 on the friend for 29 s with the same goods made.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_age.lua
-- (the harness is lane 72's t_stats_desk.lua, cut down: one building, the module loaded as a host and as a friend)
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
math.type = math.type or function(x) if type(x) ~= "number" then return nil end; return (x == math.floor(x)) and "integer" or "float" end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function nameObj(s) return { ToString = function() return s end } end
local function prop(name, kind, off, extra)
  local p = { n = name, k = kind, off = off or 0 }
  for k, v in pairs(extra or {}) do p[k] = v end
  p.GetFName = function() return nameObj(name) end
  p.GetClass = function() return { GetFName = function() return nameObj(kind) end } end
  p.GetOffset_Internal = function() return p.off end
  p.GetInner = function() return p.inner end
  p.GetStruct = function() return p.struct end
  return p
end
local function struct(name, props)
  return { GetFName = function() return nameObj(name) end, IsValid = function() return true end,
           ForEachProperty = function(self, fn) for _, p in ipairs(props) do fn(p) end end }
end
local TIME = struct("ProductionTimeEntry", { prop("timeTaken", "DoubleProperty", 0) })
local REG = {
  ["/Script/ManorLords.ProductionTrackerComponent"] = struct("C", {   -- as the game's: no map, DateCreated at +A0h
    prop("DateCreated", "Int64Property", 0xA0),
    prop("timeEntries", "ArrayProperty", 0x120, { inner = prop("x", "StructProperty", 0, { struct = TIME }) }) }),
  ["/Script/ManorLords.ProductionTimeEntry"] = TIME,
}
_G.StaticFindObject = function(path) return REG[path] end
_G.FName = function(s) return nameObj(s) end
local nextAddr = 0x10000
local function obj(t) nextAddr = nextAddr + 0x100; local a = nextAddr; t.alive = true; t.GetAddress = function() return a end; return t end
local function copy(role, made)
  local lord = obj({ commandedSquads = {} }); function lord:getManors() return {} end
  local region = obj({ tag = "zwei", ownerPawn = lord, workerFamilies = {}, price = {} })
  local trk = obj({ DateCreated = made, timeEntries = {} })
  function trk:GetTimePercentagesForAllCategories() return {} end
  function trk:GetNumberOfGoodTypesInLog() return 0 end
  local b1 = obj({ key = "4@10880,6860", ProductionTrackerComponent = trk })
  local eng = obj({ buildingArr = { b1 }, regions = { region }, TemporalComponent = { daysTotal = 334 } })
  local S = { role = role, name = role, eng = eng, p1 = lord, stats = {}, worldT = os.clock() - 100 }
  return { S = S, b1 = b1, trk = trk, sent = {}, mods = {}, logs = {} }
end
local function load(X)
  local C = { register = function(n, m) X.mods[n] = m end, hold = false }
  C.api = { valid = function(o) return o ~= nil and (type(o) ~= "table" or o.alive ~= false) end, un = function(x) return x end,
            send = function(l) X.sent[#X.sent + 1] = l end, log = function(fmt, ...) X.logs[#X.logs + 1] = string.format(fmt, ...) end,
            toLocal = function(h) return h end, toHost = function(h) return h end }
  C.world = { bkey = function(b) return b.key end, rkey = function(r) return r.tag end,
              regionByKey = function(k) for _, r in ipairs(X.S.eng.regions) do if r.tag == k then return r end end end }
  C.armyApi = { sqValid = function() return false end, unitsOf = function() return {} end, sqState = function() return nil end }
  C.s = X.S
  _G.Coop = C
  local chunk = assert(loadfile(HERE .. "../../Scripts/coop_x_stats.lua"))
  local r = chunk(); X.C = C; X.M = X.mods.stats
  return r
end
local H, F = copy("host", 322), copy("friend", 318)       -- the friend made its copy of the building on its own day
load(H); load(F)
local clock = 100
os.clock = function() return clock end      -- (round 15) the module's own times and its ticks on one clock, as in the game
local function deliver(from, to)
  local q = from.sent; from.sent = {}
  for _, l in ipairs(q) do
    local w = { "1", "0" }; for x in l:gmatch("%S+") do w[#w + 1] = x end
    to.M.onMessage(to.S, "host", w[3], w, l)
  end
  return q
end
local function tick(X, n) for _ = 1, n or 1 do clock = clock + 0.6; _G.Coop = X.C; X.M.tick(X.S, clock) end end
H.M.onWorld(H.S); F.M.onWorld(F.S)
tick(H, 3)
local lines = table.concat(deliver(H, F), "\n")
check(lines:find("ST A 4@10880,6860=322", 1, true) ~= nil, "1. the host's pass sends the building's DateCreated (ST A)")
tick(F, 4)
check(F.trk.DateCreated == 322, "1. the friend writes the host's day of making (" .. tostring(F.trk.DateCreated) .. ", was 318)")
-- 2. unchanged: not sent again (until the keyframe)
tick(H, 3)
check(not table.concat(deliver(H, F), "\n"):find("ST A ", 1, true), "2. unchanged: not sent again")
-- 3. the friend's own game puts its own day there again (a building made again here): (round 15, item 5) it waits for a
-- host value newer than that change, or Coop.stats.cfg.ageWait s (5), then the stored one is written back
F.trk.DateCreated = 330; tick(F, 4)
check(F.trk.DateCreated == 330, "3. the friend's own change waits within cfg.ageWait (" .. tostring(F.trk.DateCreated) .. " after 2.4 s)")
tick(F, 6)
check(F.trk.DateCreated == 322, "3. ... and the stored host value is written after it (" .. tostring(F.trk.DateCreated) .. ")")
-- 4. switch off: nothing written
F.C.stats.on.age = false; F.trk.DateCreated = 331; tick(F, 4)
check(F.trk.DateCreated == 331, "4. Coop.stats.on.age = false: not written")
F.C.stats.on.age = true
-- 5. the host's building made again on its place (a new DateCreated): sent, written
H.trk.DateCreated = 340; tick(H, 3); deliver(H, F); tick(F, 4)
check(F.trk.DateCreated == 340, "5. the host's new day of making is carried (" .. tostring(F.trk.DateCreated) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
