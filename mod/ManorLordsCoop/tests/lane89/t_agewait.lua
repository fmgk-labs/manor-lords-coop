-- Desk test (lane 89, round 15, item 5: l89ag, 20 writes of the host's DateCreated on the friend, each within 10 s of
-- this copy's own finish of the building, 10 written back within 6 s; l89ab 93@9260,7421 324 -> 325 3.0 s later):
-- THIS COPY'S GAME SETS THE DAY AT ITS FINISH, and the host's value stored here came while it was a site or an upgrade.
-- coop_x_stats.lua: a change of this copy's own value waits for a host value that came after it, or cfg.ageWait s.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_agewait.lua
-- (the harness is t_age.lua's: one building, the module loaded as a host and as a friend)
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
local H, F = copy("host", 0), copy("friend", 0)          -- an upgrade going on: the trackers read 0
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

os.clock = function() return clock end
local function run(waitOff)
  F.C.stats.cfg.ageWait = waitOff and 0 or nil
  -- the upgrade: both trackers read 0, the host's 0 is stored on the friend
  H.trk.DateCreated = 0; F.trk.DateCreated = 0
  tick(H, 3); deliver(H, F); tick(F, 3)
  local seen = {}
  local function look() seen[#seen + 1] = F.trk.DateCreated end
  -- the friend's own finish: its game sets 302 (the building's day of making, kept through the upgrade)
  F.trk.DateCreated = 302; tick(F, 1); look(); tick(F, 1); look()
  -- the host's finish line comes 1.2 s later (its pass), with 302
  H.trk.DateCreated = 302; tick(H, 2); deliver(H, F); tick(F, 1); look(); tick(F, 2); look()
  return seen
end
local a = run(false)
check(a[1] == 302 and a[2] == 302 and a[3] == 302 and a[4] == 302, "1. the finish's own 302 kept until the host's 302 came: never 0 (" .. table.concat(a, ",") .. ")")
local b = run(true)
local flipped = false; for _, v in ipairs(b) do if v == 0 then flipped = true end end
check(flipped and b[#b] == 302, "1. the control (cfg.ageWait = 0): the stored 0 written over the finish, 302 again with the host's line (" .. table.concat(b, ",") .. ")")
F.C.stats.cfg.ageWait = nil
-- 2. the host's value is another (a finish across a day change) and no newer line comes: written after cfg.ageWait
H.trk.DateCreated = 0; F.trk.DateCreated = 0
tick(H, 3); deliver(H, F); tick(F, 3)
H.trk.DateCreated = 310; tick(H, 3); deliver(H, F)              -- the host finished first: its 310 is stored here
tick(F, 1)                                                      -- (the friend's pass writes 310 at once: still a site here)
F.trk.DateCreated = 311; tick(F, 2)                             -- this copy's own finish a day later: 311
local held = F.trk.DateCreated
tick(F, 8)
check(held == 311 and F.trk.DateCreated == 310, "2. a host value from before this copy's change: held " .. tostring(held) .. ", the host's 310 written after the wait (" .. tostring(F.trk.DateCreated) .. ")")
-- 3. a host line that came after this copy's last look at its old value is newer than the change: written at once
H.trk.DateCreated = 0; F.trk.DateCreated = 0
tick(H, 3); deliver(H, F); tick(F, 3)
F.trk.DateCreated = 320                                          -- this copy's finish, not yet seen by a pass
H.trk.DateCreated = 321; tick(H, 3); deliver(H, F)               -- the host's line comes before the pass sees the change
tick(F, 1)
check(F.trk.DateCreated == 321, "3. the host's line after this copy's last look: written at once (" .. tostring(F.trk.DateCreated) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
