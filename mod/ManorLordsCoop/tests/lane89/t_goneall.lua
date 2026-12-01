-- Desk test (lane 89, round 6): A HOST LINE'S GONE ITEMS IN ONE TICK (coop_x_trees.lua: items the host's lines say are
-- gone go together, up to cfg.gonePerTick; this copy's own judgements keep cfg.perTick; switch Coop.trees.on.goneAllTick).
-- No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_goneall.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- l89m day 305: the host took 5 logs away in one step (67 -> 62); the friend removed 4 in the tick (cfg.perTick) and the
-- fifth 0.27 s later: 63, a count the host never had.
-- (the harness is lane 88's t_trees.lua: the module loaded as a host and as a friend, the host's lines carried at once)
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local t = 0
os.clock = function() return t end
local world = {}
local nextA = 0x1000
local function item(cls, x, y, amt)
  local o = { live = true, cls = cls, x = x, y = y, destroyed = false, removed = 0, destroyedCalls = 0, amt = amt }
  nextA = nextA + 16; local a = nextA
  local m = {
    IsValid = function(self) return self.live end,
    GetAddress = function() return a end,
    K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end,
    GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end,
    K2_DestroyActor = function(self) self.destroyedCalls = self.destroyedCalls + 1; self.destroyed = true end,
  }
  if cls == "FallenTreeBP_C" then m.removeResource = function(self) self.removed = self.removed + 1; self.destroyed = true end end
  return setmetatable(o, { __index = function(_, k)
    if k == "bActorIsBeingDestroyed" then return o.destroyed end
    if k == "removeResource" and not m.removeResource then error("no such function") end
    return m[k]
  end })
end
_G.FindAllOf = function(cls) assert(cls == "Resource"); return world.list end
local lines = {}
local function load(role)
  local mod
  local C = { s = nil }
  C.api = { valid = function(o) return o ~= nil and o:IsValid() end, log = function() end,
    un = function(o) return o end, btype = function(b) return b.btype end,
    send = function(line) lines[#lines + 1] = { from = role, line = line } end }
  C.register = function(n, x) mod = x end
  C.stale = function() return false end
  _G.Coop = C
  assert(loadfile(ARG1))()
  return mod, C
end
local function words(line) local w = { "1", "0" }; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local function standing(o, x, y) o.TreeFallingInitialTransform = { Translation = { X = x, Y = y } }; return o end
local region = { IsValid = function() return true end, GetAddress = function() return 0xABC000 end }

-- the host takes 5 of its 6 logs away in one frame; returns the friend module's table and the friend's count per frame
local function scenario(switchOff)
  lines = {}
  local MH, CH = load("host")
  local MF, CF = load("friend")
  CF.patch = { fell = function() return true end, fellHold = function() return true end }
  if switchOff then CF.trees.on.goneAllTick = false end
  CH.trees.wantAll = true; CH.trees.standPrev = nil
  local SH = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
  local SF = { role = "friend", eng = { IsValid = function() return true end, getRegionByPos = function() return region end } }
  local h, f = {}, {}
  for i = 1, 6 do h[i] = item("FallenTreeBP_C", 1000 * i, -2000, 5); f[i] = item("FallenTreeBP_C", 1000 * i, -2000, 5) end
  local counts = {}
  local function cnt(list) local n = 0; for _, o in ipairs(list) do if o.cls == "FallenTreeBP_C" and not o.destroyed then n = n + 1 end end; return n end
  local function frame(x)
    t = x; world.list = h; MH.tick(SH, x)
    for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF.onMessage(SF, "host", w[3], w, l.line) end end
    lines = {}; world.list = f; MF.tick(SF, x)
    local live = {}; for _, o in ipairs(f) do if not o.destroyed then live[#live + 1] = o end end; f = live
    counts[#counts + 1] = { t = x, host = cnt(h), friend = cnt(f) }
  end
  for i = 0, 8 do frame(3000 + i * 0.25) end                     -- both copies: 6 logs
  for _ = 1, 5 do h[1].destroyed = true; table.remove(h, 1) end  -- 3002.25: the host takes 5 away in one frame
  for i = 9, 20 do frame(3000 + i * 0.25) end
  return CF, counts
end
local function seen(counts) local s = {}; for _, c in ipairs(counts) do s[c.friend] = true end; return s end
-- 1. the friend's count goes 6 -> 1 in one tick (never 2 to 5)
local CF, counts = scenario(false)
local s = seen(counts)
ok(s[6] and s[1] and not (s[2] or s[3] or s[4] or s[5]), "1. the host took 5 logs in one frame: the friend went 6 -> 1 in one tick (counts seen: " .. table.concat((function() local t = {}; for k in pairs(s) do t[#t + 1] = k end; table.sort(t); return t end)(), ",") .. ")")
ok((CF.trees.stats.removed_gone_T or 0) == 5, "1. ... five removed as gone (" .. tostring(CF.trees.stats.removed_gone_T) .. ")")
-- 2. switched off: 4 in a tick (cfg.perTick), the fifth a look later: the friend shows 2 for a moment (as before)
CF, counts = scenario(true)
s = seen(counts)
ok(s[2] and s[1], "2. Coop.trees.on.goneAllTick = false: 4 went in the tick and the fifth a look later (2 seen, as before)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
