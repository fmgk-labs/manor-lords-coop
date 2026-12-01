-- Desk test (lane 89, round 5): THE HOST'S ORDER, A FELLING BEFORE A TAKING-AWAY (coop_x_trees.lua: a log the host took
-- away waits while a host felling whose word came first has not landed here, at most cfg.goneFallWait s; switch
-- Coop.trees.on.goneAfterFall). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_treeorder.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- l89k day 350: the host felled a tree (51 -> 52 logs) and took another log away 0.18 s later (52 -> 51); the friend's
-- taking-away came first and its felling later: 50 for 0.28 s, a count the host last had over 3 s before.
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

-- one scenario: the host fells a tree at 3002.25 and takes log A away at 3002.5; the friend's own fall lands at fallAt
-- (nil: never). Returns the friend's log A, the friend module's table, and the friend's log count at each frame
local function scenario(fallAt, switchOff)
  lines = {}
  local MH, CH = load("host")
  local MF, CF = load("friend")
  CF.patch = { fell = function() return true end, fellHold = function() return true end }
  if switchOff then CF.trees.on.goneAfterFall = false end
  CH.trees.wantAll = true; CH.trees.standPrev = nil
  local SH = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
  local SF = { role = "friend", eng = { IsValid = function() return true end, getRegionByPos = function() return region end } }
  local hA, hB = item("FallenTreeBP_C", 1000, -2000, 5), item("FallenTreeBP_C", 5000, -6000, 3)
  local fA, fB = item("FallenTreeBP_C", 1000, -2000, 5), item("FallenTreeBP_C", 5000, -6000, 3)
  local h, f = { hA, hB }, { fA, fB }
  local counts = {}
  local function cnt(list) local n = 0; for _, o in ipairs(list) do if o.cls == "FallenTreeBP_C" and not o.destroyed then n = n + 1 end end; return n end
  local function frame(x)
    t = x; world.list = h; MH.tick(SH, x)
    for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF.onMessage(SF, "host", w[3], w, l.line) end end
    lines = {}; world.list = f; MF.tick(SF, x)
    counts[#counts + 1] = { t = x, host = cnt(h), friend = cnt(f) }
  end
  for i = 0, 8 do frame(3000 + i * 0.25) end                     -- both copies: logs A and B
  h[#h + 1] = standing(item("FallenTreeBP_C", 100800, -200000, 15), 100000, -200000)   -- 3002.25: the host fells a tree
  frame(3002.25)
  for i, o in ipairs(h) do if o == hA then table.remove(h, i); break end end            -- 3002.5: the host takes log A away
  hA.destroyed = true
  for i = 10, 20 do
    local x = 3000 + i * 0.25
    if fallAt and x >= fallAt and #f == 2 then f[#f + 1] = standing(item("FallenTreeBP_C", 100500, -200000, 15), 100000, -200000) end
    frame(x)
  end
  return fA, CF, counts
end

-- 1. the friend's own fall lands at 3003.25 (0.75 s after the host's taking-away): log A waits for it
local fA, CF, counts = scenario(3003.25)
local low = false
for _, c in ipairs(counts) do if c.t >= 3002.5 and c.friend < c.host - 0 and c.friend < 2 then low = true end end
ok(fA.removed == 1 and (CF.trees.stats.goneWaitFall or 0) > 0, "1. log A went only after the host's felling landed here (waits counted: " .. tostring(CF.trees.stats.goneWaitFall) .. ")")
ok(not low, "1. the friend's log count never fell under 2 (the host: 2, 3, then 2)")
-- 2. the friend's fall never lands: log A goes after cfg.goneFallWait (1 s after the host's line)
fA, CF, counts = scenario(nil)
ok(fA.removed == 1 and (CF.trees.stats.goneWaitFall or 0) > 0, "2. no felling here: log A goes after the wait's end (1 s), not never")
-- 3. switched off: log A goes 0.5 s after the host's line (goneAfter), the felling still to come: the dip
fA, CF, counts = scenario(3003.25, true)
local dip = false
for _, c in ipairs(counts) do if c.friend == 1 then dip = true end end
ok(fA.removed == 1 and (CF.trees.stats.goneWaitFall or 0) == 0 and dip, "3. Coop.trees.on.goneAfterFall = false: log A went first, one log for a moment (as before)")

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
