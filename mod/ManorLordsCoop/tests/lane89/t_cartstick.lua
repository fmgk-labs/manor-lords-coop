-- Desk test (lane 89, round 7, the check): the host's cart counts in every tick (coop_x_trees.lua T.cartsTick; on while
-- the check's rr notes are on, Coop.trees.cfg.rrNoteEvery > 0; off: cfg.rrCartsTick = false), noted only at a change,
-- by the full count's rules (live, the class by its name, not retired at 0,0). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_cartstick.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- The case of l89n day 304 (rr Resource_Handcart_C): the host's counts 13 at -295 ms and 14 at +49 ms around a
-- friend's 14 (a poll limit). (the harness is t_rrcount.lua's)
local t = 2000.0
os.clock = function() return t end
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local world = { list = {} }
local nextA = 0x1000
local function item(cls, x, y, amt)
  local o = { live = true, cls = cls, x = x, y = y, amt = amt }
  nextA = nextA + 16; local a = nextA
  local m = {
    IsValid = function(self) return self.live end, GetAddress = function() return a end,
    K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end,
    GetFName = function(self) return { ToString = function() return self.cls .. "_" .. a end } end,
    GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end,
  }
  return setmetatable(o, { __index = function(_, k) if k == "bActorIsBeingDestroyed" then return false end; return m[k] end })
end
local finds = 0
_G.FindAllOf = function(cls)
  finds = finds + 1
  if cls == "Resource" then return world.list end
  local out = {}; for _, o in ipairs(world.list) do if o.cls == cls or o.sub == cls then out[#out + 1] = o end end
  return out
end
local notes = {}
local mod
local C = { s = nil }
C.api = { valid = function(o) return o ~= nil and o:IsValid() end, log = function() end, un = function(o) return o end, btype = function(b) return b.btype end,
  send = function() end }
C.register = function(n, x) mod = x end
C.stale = function() return false end
C.world = { cfg = { proof = true }, proofNoteWorld = function(s, cls, row) notes[#notes + 1] = { t = t, s = s, cls = cls, row = row } end }
_G.Coop = C
assert(loadfile(ARG1))()
local T = C.trees
local S = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local function cartNotes(cls, from) local r = {}; for _, n in ipairs(notes) do if n.cls == cls and n.t >= from then r[#r + 1] = n end end; return r end
world.list = { item("Resource_Stone_C", 1000, 1000, 5), item("Resource_Handcart_C", 2000, 2000, 1), item("Resource_Handcart_C", 0, 0, 1) }
T.cfg.rrNoteEvery = 0.2
-- 1. ticks every 16 ms; a cart is left at a storage at 2000.105 (a new object): its count noted in that tick
for i = 0, 5 do t = 2000 + i * 0.016; mod.tick(S, t) end
local cameAt
for i = 6, 30 do
  t = 2000 + i * 0.016
  if not cameAt and t >= 2000.105 then world.list[#world.list + 1] = item("Resource_Handcart_C", 3000, 3000, 1); cameAt = t end
  mod.tick(S, t)
end
local n2
for _, n in ipairs(cartNotes("Resource_Handcart_C", cameAt)) do if n.row == "2" then n2 = n2 or n.t end end
ok(n2 and math.abs(n2 - cameAt) < 1e-9, string.format("1. a cart left at a storage: the count 2 noted in the tick it came (%.3f; came %.3f)", n2 or -1, cameAt))
local first = cartNotes("Resource_Handcart_C", 2000)[1]
ok(first and first.row == "1", "2. the retired cart at 0,0 is not counted (first count " .. tostring(first and first.row) .. ")")
-- 3. unchanged: the tick count notes nothing (only the 0.2 s counts do)
local from = t + 1e-9
for i = 31, 60 do t = 2000 + i * 0.016; mod.tick(S, t) end
local n3 = #cartNotes("Resource_Handcart_C", from)
ok(n3 <= 3, string.format("3. an unchanged count: %d notes in 0.48 s (the 0.2 s counts only; 30 ticks)", n3))
-- 4. a cart taken (retired to 0,0) and a timber cart left, in one tick: both classes noted then
local takenAt = t + 0.016; t = takenAt
world.list[2].x = 0; world.list[2].y = 0
world.list[#world.list + 1] = item("Resource_TimberCart_C", 4000, 4000, 1)
mod.tick(S, t)
local a, b = false, false
for _, n in ipairs(notes) do if n.t == takenAt and n.cls == "Resource_Handcart_C" and n.row == "1" then a = true end; if n.t == takenAt and n.cls == "Resource_TimberCart_C" and n.row == "1" then b = true end end
ok(a and b, "4. a hand cart taken and a timber cart left in one tick: both counts noted in it")
-- 5. an object of another class that the game's list of a class also gives (a subclass): counted by its own name only
world.list[#world.list + 1] = (function() local o = item("Resource_Handcart_Fancy_C", 5000, 5000, 1); o.sub = "Resource_Handcart_C"; return o end)()
t = t + 0.016; mod.tick(S, t)
local wrong = false; for _, n in ipairs(notes) do if n.t == t and n.cls == "Resource_Handcart_C" and n.row ~= "1" then wrong = true end end
ok(not wrong, "5. an object of another class in the list of a class: not counted as that class")
-- 6. off: cfg.rrCartsTick = false, or the check's rr notes off, or a friend
local function quiet(set, what)
  set(); local f0 = finds; notes = {}
  for i = 1, 5 do t = t + 0.016; world.list[#world.list + 1] = item("Resource_Handcart_C", 6000 + i, 6000, 1); mod.tick(S, t) end
  local n = 0; for _, x in ipairs(notes) do if x.cls == "Resource_Handcart_C" then n = n + 1 end end
  ok(n <= 2, string.format("6. %s: no count in every tick (%d notes in 5 ticks with a new cart in each: the 0.2 s count and the look at most)", what, n))
end
quiet(function() T.cfg.rrCartsTick = false end, "cfg.rrCartsTick = false")
quiet(function() T.cfg.rrCartsTick = nil; T.cfg.rrNoteEvery = 0 end, "the check's rr notes off (rrNoteEvery 0)")
quiet(function() T.cfg.rrNoteEvery = 0.2; S.role = "friend" end, "a friend")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
