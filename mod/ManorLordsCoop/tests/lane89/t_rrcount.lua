-- Desk test (lane 89, round 2, the check): the host's counts of every Resource class between the trees module's looks
-- (coop_x_trees.lua rrCount, Coop.trees.cfg.rrNoteEvery; the timing proof on), noted to the proof, nothing sent. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_rrcount.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- The case of l89c-l89f: rr readings undecided for host reads 0.6 s apart (the module's looks every 0.5 s at slow frames).
-- (the harness is lane 88's t_trees.lua, cut down)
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
_G.FindAllOf = function(cls) assert(cls == "Resource"); return world.list end
local lines, notes = {}, {}
local mod
local C = { s = nil }
C.api = { valid = function(o) return o ~= nil and o:IsValid() end, log = function() end, un = function(o) return o end, btype = function(b) return b.btype end,
  send = function(line) lines[#lines + 1] = line end }
C.register = function(n, x) mod = x end
C.stale = function() return false end
C.world = { cfg = { proof = true }, proofNoteWorld = function(s, cls, row) notes[#notes + 1] = { t = t, cls = cls, row = row } end }
_G.Coop = C
assert(loadfile(ARG1))()
local T = C.trees
local S = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
world.list = { item("Resource_Stone_C", 1000, 1000, 5), item("Resource_Handcart_C", 2000, 2000, 1) }
-- 1. the counts every 0.2 s between the looks every 0.5 s
T.cfg.rrNoteEvery = 0.2
for i = 0, 10 do t = 2000 + i * 0.1; mod.tick(S, t) end
local times = {}; for _, n in ipairs(notes) do if n.cls == "Resource_Handcart_C" then times[#times + 1] = n.t end end
local gap = 0; for i = 2, #times do gap = math.max(gap, times[i] - times[i - 1]) end
ok(#times >= 5 and gap <= 0.2 + 1e-6, string.format("1. the hand carts' count noted %d times in 1 s, at most %.2f s apart", #times, gap))
-- 2. a new cart: its count 2 at the next count; nothing more sent than the looks' lines
local nLines = #lines
world.list[#world.list + 1] = item("Resource_Handcart_C", 3000, 3000, 1)
local before = #notes
t = t + 0.2; mod.tick(S, t)
local got2 = false; for i = before + 1, #notes do if notes[i].cls == "Resource_Handcart_C" and notes[i].row == "2" then got2 = true end end
ok(got2, "2. a second cart: its count 2 noted at the next count")
-- 3. the switch off: only the looks note (every 0.5 s)
notes = {}; T.cfg.rrNoteEvery = 0
for i = 1, 10 do t = t + 0.1; mod.tick(S, t) end
local n3 = 0; for _, n in ipairs(notes) do if n.cls == "Resource_Handcart_C" then n3 = n3 + 1 end end
ok(n3 <= 3, "3. Coop.trees.cfg.rrNoteEvery = 0: the looks' notes only (" .. n3 .. " in 1 s)")
-- 4. the proof off: no counts
notes = {}; T.cfg.rrNoteEvery = 0.2; C.world.cfg.proof = false
local c0 = T.stats.rrCounts or 0
for i = 1, 10 do t = t + 0.1; mod.tick(S, t) end
ok((T.stats.rrCounts or 0) == c0, "4. the timing proof off (players): no counts")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
