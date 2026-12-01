-- Desk test (lane 89, round 9): BOTH IN ONE TICK (coop_x_trees.lua fellPendingNow; switch Coop.trees.on.goneFellNow).
-- A log the host took away that waits on a host felling (round 5's rule) makes that felling land now (FELL NOW, the
-- game's fall in the call) and goes in the same tick. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_treeboth.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- l89s day 357 / l89t day 374: the host took a log away and felled a tree within one of its looks; the friend felled
-- first and took the log away one look later: one felled tree more than the host for 0.3 / 0.5 s.
-- The bar checked: every friend count (after each frame) is one the host had within the 3 s before.
-- (the harness is t_treeorder.lua's: the module loaded as a host and as a friend, the host's lines carried at once)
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
_G.FindAllOf = function(cls)
  if cls == "Resource" then return world.list end
  assert(cls == "FallenTreeBP_C", "FindAllOf " .. tostring(cls))
  local out = {}; for _, o in ipairs(world.list or {}) do if o.cls == cls then out[#out + 1] = o end end
  return out
end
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
-- a villager of the region; feller = true: his first task fells the tree at 100000,-200000 (this copy's own stroke)
local function villager(feller)
  local u = { IsValid = function() return true end, GetAddress = function() return 0xBEEF00 end, bActorIsBeingDestroyed = false, dead = false,
              Tasks = feller and { { Type = 3, targetResource = { IsValid = function() return true end } } } or {} }
  return u
end

-- one scenario. how: "one" (the host takes log A away and fells a tree in ONE of its looks: l89s / l89t), "felled
-- first" (the host fells at 3002.25 and takes log A away at 3002.5: l89k). P: the friend's patch (fellNow or not);
-- off: Coop.trees.on.goneFellNow = false; ownAt: the friend's own stroke lands then (nil: never)
-- (round 13) stale: the friend's frame clock is taken that long BEFORE it reads the host's lines (coop.lua: the frame's
-- clock, then the inbox, then the modules with that clock; l89z day 419); offPass: Coop.trees.on.passClock = false
local function scenario(how, withNow, off, feller, ownAt, split, offItem, stale, offPass)
  lines = {}
  local MH, CH = load("host")
  local MF, CF = load("friend")
  local f
  local nowCalls = 0
  CF.patch = { fell = function() return true end, fellHold = function() return true end,
               amtHold = function() return true end, amtOn = function() return true end }   -- AMT HOLD on, as in the game
  if withNow then
    CF.patch.fellNow = function(ra, x, y)
      nowCalls = nowCalls + 1
      f[#f + 1] = standing(item("FallenTreeBP_C", x + 400, y, 15), x, y)      -- the game's fall, in the call
      return true
    end
  end
  if off then CF.trees.on.goneFellNow = false end
  if offItem then CF.trees.on.fellWithItem = false end
  if offPass then CF.trees.on.passClock = false end
  CH.trees.wantAll = true; CH.trees.standPrev = nil
  local region = { IsValid = function() return true end, GetAddress = function() return 0xABC000 end,
                   workerFamilies = { { familyMembers = { villager(feller) } } } }
  local SH = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
  local SF = { role = "friend", eng = { IsValid = function() return true end, GetAddress = function() return 0xE000 end,
                                       getRegionByPos = function() return region end } }
  local hA, hB = item("FallenTreeBP_C", 1000, -2000, 5), item("FallenTreeBP_C", 5000, -6000, 3)
  local fA, fB = item("FallenTreeBP_C", 1000, -2000, 5), item("FallenTreeBP_C", 5000, -6000, 3)
  local h = { hA, hB }; f = { fA, fB }
  local counts = {}
  local function cnt(list) local n = 0; for _, o in ipairs(list) do if o.cls == "FallenTreeBP_C" and not o.destroyed then n = n + 1 end end; return n end
  local held = {}
  local function frame(x)
    t = x; world.list = h; MH.tick(SH, x)
    -- (round 12) split: the host's FT D lines read here 0.3 s after its FT F of the same send (l82n1 day 411)
    for _, l in ipairs(lines) do if split and l.from == "host" and l.line:sub(1, 4) == "FT D" then held[#held + 1] = { due = x + 0.3, l = l } else
      local w = words(l.line); if l.from == "host" then MF.onMessage(SF, "host", w[3], w, l.line) end end end
    for i = 1, #held do local e = held[i]; if e and e.due <= x + 1e-9 then local w = words(e.l.line); MF.onMessage(SF, "host", w[3], w, e.l.line); held[i] = false end end
    local keep = {}; for _, e in ipairs(held) do if e then keep[#keep + 1] = e end end; held = keep
    lines = {}; world.list = f; MF.tick(SF, x - (stale or 0))
    counts[#counts + 1] = { t = x, host = cnt(h), friend = cnt(f) }
  end
  local function takeA() for i, o in ipairs(h) do if o == hA then table.remove(h, i); break end end; hA.destroyed = true end
  local function fell() h[#h + 1] = standing(item("FallenTreeBP_C", 100800, -200000, 15), 100000, -200000) end
  for i = 0, 8 do frame(3000 + i * 0.25) end                     -- both copies: logs A and B
  if how == "one" then takeA(); fell(); frame(3002.25)           -- both within one host look
  else fell(); frame(3002.25); takeA() end                        -- the felling, the taking-away one look later
  for i = 10, 24 do
    local x = 3000 + i * 0.25
    if ownAt and x >= ownAt and #f == 2 then f[#f + 1] = standing(item("FallenTreeBP_C", 100500, -200000, 15), 100000, -200000) end
    frame(x)
  end
  -- the bar: every friend count is one the host had within the 3 s before (the counts after each frame)
  local bad = {}
  for i, c in ipairs(counts) do
    local had = false
    for j = i, 1, -1 do if counts[j].t < c.t - 3 then break end; if counts[j].host == c.friend then had = true; break end end
    if not had then bad[#bad + 1] = string.format("%.2f: friend %d (host %d)", c.t, c.friend, c.host) end
  end
  return { fA = fA, CF = CF, counts = counts, bad = bad, nowCalls = nowCalls, final = counts[#counts] }
end
local function st(r, k) return r.CF.trees.stats[k] or 0 end

-- 1. l89s / l89t: both in one host look, FELL NOW available, no own feller: the felling lands and log A goes in one tick
local r = scenario("one", true, false, false, nil)
ok(#r.bad == 0, "1. the friend's count was always one the host had (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
ok(r.fA.removed == 1 and st(r, "goneFellTogether") >= 1 and st(r, "release_done_together") + st(r, "release_done_now") >= 1, "1. log A went in the felling's tick (goneFellTogether " .. st(r, "goneFellTogether") .. ")")
ok(r.final.friend == 2 and r.final.host == 2 and r.nowCalls == 1, "1. at the end both 2, one FELL NOW (" .. r.nowCalls .. ")")
-- 2. the same with the switch off: round 5's wait alone (the felling first, the log one look later): the class seen
r = scenario("one", true, true, false, nil)
ok(#r.bad > 0 and st(r, "goneFellTogether") == 0, "2. Coop.trees.on.goneFellNow = false: a count the host did not have (" .. table.concat(r.bad, "; ") .. ")")
-- 3. both in one host look, this copy's own feller at work: no wait for his stroke, FELL NOW at once (forced), one tick
r = scenario("one", true, false, true, 3004.0)
ok(#r.bad == 0 and r.fA.removed == 1 and st(r, "goneFellTogether") >= 1, "3. own feller: both in one tick, no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
ok(r.final.friend == 2, "3. at the end 2 (his own stroke later finds the tree fallen: nothing more; friend " .. r.final.friend .. ")")
-- 4. l89k: the felling first, log A one look later, own feller: no count the host did not have within 3 s
r = scenario("felled first", true, false, true, 3004.0)
ok(#r.bad == 0 and r.fA.removed == 1, "4. the felling first (l89k): no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
-- 5. no FELL NOW in the DLL: round 5's wait as before (log A waits for the own stroke at 3003.25)
r = scenario("one", false, false, true, 3003.25)
ok(r.fA.removed == 1 and st(r, "goneWaitFall") > 0 and st(r, "goneFellTogether") == 0, "5. no FELL NOW: round 5's wait (goneWaitFall " .. st(r, "goneWaitFall") .. ")")
ok(#r.bad == 0, "5. and no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
-- 6. no FELL NOW and no own stroke: log A goes after the wait's end (1 s), not never
r = scenario("one", false, false, false, nil)
ok(r.fA.removed == 1, "6. no felling here at all: log A goes after the wait (cfg.goneFallWait)")
-- 7. (round 12) l82n1 day 411: both in one host look, its FT D read here 0.3 s after its FT F (FELL WITH ITS ITEM)
r = scenario("one", true, false, false, nil, true)
ok(#r.bad == 0 and r.fA.removed == 1 and st(r, "fellWaitItem") > 0, "7. the FT D read 0.3 s later: the felling waits for its item, then both in one tick (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
ok(r.final.friend == 2 and r.nowCalls == 1, "7. at the end 2, one FELL NOW (" .. r.nowCalls .. ")")
r = scenario("one", true, false, false, nil, true, true)
ok(#r.bad > 0, "7. the control, Coop.trees.on.fellWithItem = false: the felling lands first, a count the host never had (" .. table.concat(r.bad, "; ") .. ")")
-- 8. the felled tree's item does not come: the felling lands after cfg.itemWait (1 s), not never
r = scenario("felled first", true, false, false, nil, false)
ok(#r.bad == 0 and r.final.friend == 2 and r.nowCalls == 1, "8. the felling first (l89k shape), its item in the same send: no wait, no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")

-- 9. (round 13) l89z day 419: the host took log A away and felled a tree in one look; here both lines were read in one
-- frame, AFTER that frame's clock was taken (0.05 s): the felling landed in the pass, log A one pass later (45 for 0.4 s)
r = scenario("one", true, false, false, nil, false, false, 0.05)
ok(#r.bad == 0 and r.fA.removed == 1 and st(r, "goneThisFrame") >= 1, "9. both lines read in this frame after its clock: the felling and log A in one pass (goneThisFrame " .. st(r, "goneThisFrame") .. "; " .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
r = scenario("one", true, false, false, nil, false, false, 0.05, true)
ok(#r.bad > 0, "9. the control, Coop.trees.on.passClock = false: log A one pass after the felling, a count the host never had (" .. table.concat(r.bad, "; ") .. ")")
-- 10. (round 13) the felling first (l89k's order), both lines read in this frame after its clock: no count off either
r = scenario("felled first", true, false, true, 3004.0, false, false, 0.05)
ok(#r.bad == 0 and r.fA.removed == 1, "10. the felling first, lines read after the frame's clock: no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
