-- Desk test (lane 89, round 11, item 3) of FISH LEFT (coop_x_trees.lua): a fish item of a friend's that leaves its list
-- is logged once, with its last amount, the host's item of that key, whether this module removed it, and the units and
-- buildings near it; switched off: no line. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_fishleft.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- (lane 88's t_trees.lua harness: the module loaded as a host's copy and a friend's, the host's lines carried at once)
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local t = 0
os.clock = function() return t end
local world = {}
local nextA = 0x1000
local function item(cls, x, y, amt)
  local o = { live = true, cls = cls, x = x, y = y, destroyed = false, amt = amt }
  nextA = nextA + 16; local a = nextA
  local m = {
    IsValid = function(self) return self.live end,
    GetAddress = function() return a end,
    GetFName = function() return { ToString = function() return "Fish_" .. a end } end,
    K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end,
    GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end,
    K2_DestroyActor = function(self) self.destroyed = true end,
  }
  return setmetatable(o, { __index = function(_, k)
    if k == "bActorIsBeingDestroyed" then return o.destroyed end
    if k == "removeResource" then error("no such function") end
    return m[k]
  end })
end
_G.FindAllOf = function(cls) if cls == "Resource" then return world.list end; return {} end
local lines, logs = {}, {}
local function load(role)
  local mod
  local C = { s = nil }
  C.api = { valid = function(o) return o ~= nil and o:IsValid() end, log = function(f, ...) local s = string.format(f, ...); logs[#logs + 1] = { role = role, s = s } end,
    un = function(o) return o end, btype = function(b) return b.btype end,
    send = function(line) lines[#lines + 1] = { from = role, line = line } end }
  C.register = function(n, x) mod = x end
  C.stale = function() return false end
  _G.Coop = C
  assert(loadfile(ARG1))()
  return mod, C
end
local MH, CH = load("host")
local MF, CF = load("friend")
local function unit(id, x, y, role, task) return { IsValid = function() return true end, UniqueID = id, realPos = { X = x, Y = y, Z = 0 }, currentUnitRole = role, Tasks = task and { { Type = task } } or {} } end
local hut = { IsValid = function() return true end, btype = 40, K2_GetActorLocation = function() return { X = 93500, Y = 60200, Z = 0 } end }
local eng = { IsValid = function() return true end, unitArr = { unit(611, 93300, 60100, 5, 33), unit(612, 99000, 70000, 5, 1), unit(613, 93600, 59000, 5, 33) }, buildingArr = { hut } }
local SH = { role = "host", eng = eng }
local SF = { role = "friend", eng = eng }
-- the fisher's area of l89w: two fish spots by the hut at about 9300,6000 (dm), one far away
local host = { item("Resource_Fish_C", 93410, 59460, 27), item("Resource_Fish_C", 93180, 60450, 22), item("Resource_Fish_C", 120000, 20000, 9) }
local friend = { item("Resource_Fish_C", 93410, 59460, 27), item("Resource_Fish_C", 93180, 60450, 22), item("Resource_Fish_C", 120000, 20000, 9) }
local function words(line) local w = { "1", "0" }; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local function deliver()
  local q = lines; lines = {}
  for _, l in ipairs(q) do
    local w = words(l.line)
    if l.from == "host" then MF.onMessage(SF, "host", w[3], w, l.line) else MH.onMessage(SH, "friend1", w[3], w, l.line) end
  end
end
local function frame(x)
  t = x
  world.list = host; MH.tick(SH, x); deliver()
  world.list = friend; MF.tick(SF, x); deliver()
end
local function run(a, b) local x = a; while x <= b + 1e-9 do frame(x); x = x + 0.05 end end
local function left() local o = {}; for _, l in ipairs(logs) do if l.role == "friend" and l.s:find("FISH LEFT", 1, true) then o[#o + 1] = l.s end end; return o end

run(0, 3)
check(#left() == 0, "the friend's fish items all there: no FISH LEFT line")
-- the friend's own game takes the first spot (no line of this module): the host still has it
friend[1].live = false; table.remove(friend, 1)
run(3.05, 4)
local L1 = left()
check(#L1 == 1 and L1[1]:find("F:9341,5946", 1, true) and L1[1]:find("its last amount here 27", 1, true) and L1[1]:find("the host's item of this key amt 27", 1, true)
      and L1[1]:find("no line of this module removed it", 1, true), "the spot this copy's game took: ONE line, its last amount, the host's item still there, not removed by this module (" .. tostring(L1[1]) .. ")")
check(L1[1] and L1[1]:find("u611 r5 t33", 1, true) and L1[1]:find("u613 r5 t33", 1, true) and not L1[1]:find("u612", 1, true) and L1[1]:find("40@9350,6020", 1, true),
      "... the units within 40 m (unit id, role, first task) and the buildings within 60 m, nearest first; not the unit 100 m off")
run(4.05, 6)
check(#left() == 1, "... logged once")
-- the host's spot goes (used up): the module removes the friend's: FISH LEFT says so
for i = #host, 1, -1 do if host[i].x == 93180 then host[i].live = false; table.remove(host, i) end end
run(6.05, 9)
local L2 = left()
check(#L2 == 2 and L2[2]:find("F:9318,6045", 1, true) and L2[2]:find("removed by this module", 1, true) and L2[2]:find("gone on the host", 1, true), "a spot this module removed (the host's gone): its line says so (" .. tostring(L2[2]) .. ")")
-- switched off
CF.trees.cfg.fishLeft = false
friend[#friend].live = false; table.remove(friend, #friend)
run(9.05, 11)
check(#left() == 2, "Coop.trees.cfg.fishLeft = false: no line")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
