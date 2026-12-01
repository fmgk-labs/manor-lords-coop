-- Desk test (lane 89, round 17, item 3): ONE HOST LOOK'S TREES IN ONE PASS (coop_x_trees.lua releases, groupOf; switch
-- Coop.trees.on.groupFell). A host look that finds two trees new since the last names both standing places in one FT F
-- line; here each landed by itself (the first by this copy's own stroke, the second by FELL NOW 0.7 s later: lane 82's
-- l82s1 day 428; l89ai days 361 and 445: 39 while the host had 38, 40; 33 while the host had 32, 34). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_treegroup.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- The bar checked: every friend count (after each frame) is one the host had within the 3 s before. (the harness is
-- t_treeboth.lua's, with two trees felled in one host look and villagers that fell one of them)
local pass, fail = 0, 0
local function ok(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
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
    K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end,
    GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end,
  }
  if cls == "FallenTreeBP_C" then m.removeResource = function(self) self.destroyed = true end end
  return setmetatable(o, { __index = function(_, k) if k == "bActorIsBeingDestroyed" then return o.destroyed end; return m[k] end })
end
_G.FindAllOf = function(cls)
  if cls == "Resource" then return world.list end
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
-- a villager that fells the tree at x, y (this copy's own stroke)
local function feller(x, y)
  return { IsValid = function() return true end, GetAddress = function() return 0xBEEF00 end, bActorIsBeingDestroyed = false, dead = false,
           Tasks = { { Type = 3, targetResource = { IsValid = function() return true end }, targetEntityLocation = { X = x, Y = y } } }, realPos = { X = x, Y = y } }
end
local X1, X2 = { 100000, -200000 }, { 100800, -201000 }

-- opts: off = Coop.trees.on.groupFell = false; ownAt = the friend's own stroke lands X1 here then (seconds from the host's look);
-- fellers: { true/false, true/false } a villager of this copy fells X1 / X2; itemLate: the items of the host's look come 0.3 s later; one: only one tree in the host's look
local function scenario(opts)
  opts = opts or {}
  lines = {}
  local MH, CH = load("host")
  local MF, CF = load("friend")
  local f, nowCalls = nil, 0
  CF.patch = { fell = function() return true end, fellHold = function() return true end, amtHold = function() return true end, amtOn = function() return true end,
    fellNow = function(ra, x, y)
      nowCalls = nowCalls + 1
      f[#f + 1] = standing(item("FallenTreeBP_C", x + 400, y, 15), x, y)
      return true
    end }
  if opts.off then CF.trees.on.groupFell = false end
  CH.trees.wantAll = true; CH.trees.standPrev = nil
  local fams = {}
  if opts.fellers then
    local people = {}
    if opts.fellers[1] then people[#people + 1] = feller(X1[1], X1[2]) end
    if opts.fellers[2] then people[#people + 1] = feller(X2[1], X2[2]) end
    fams = { { familyMembers = people } }
  else fams = { { familyMembers = { { IsValid = function() return true end, GetAddress = function() return 0xBEEF10 end, bActorIsBeingDestroyed = false, dead = false, Tasks = {} } } } } end   -- an idle villager: FELL NOW's stand-in
  local region = { IsValid = function() return true end, GetAddress = function() return 0xABC000 end, workerFamilies = fams }
  local SH = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
  local SF = { role = "friend", eng = { IsValid = function() return true end, GetAddress = function() return 0xE000 end, getRegionByPos = function() return region end } }
  local hA = item("FallenTreeBP_C", 1000, -2000, 5)
  local fA = item("FallenTreeBP_C", 1000, -2000, 5)
  local h = { hA }; f = { fA }
  local counts, held = {}, {}
  local function cnt(list) local n = 0; for _, o in ipairs(list) do if o.cls == "FallenTreeBP_C" and not o.destroyed then n = n + 1 end end; return n end
  local function frame(x)
    t = x; world.list = h; MH.tick(SH, x)
    for _, l in ipairs(lines) do
      if opts.itemLate and l.from == "host" and l.line:sub(1, 4) == "FT D" then held[#held + 1] = { due = x + 0.3, l = l }
      elseif l.from == "host" then local w = words(l.line); MF.onMessage(SF, "host", w[3], w, l.line) end
    end
    for i = 1, #held do local e = held[i]; if e and e.due <= x + 1e-9 then local w = words(e.l.line); MF.onMessage(SF, "host", w[3], w, e.l.line); held[i] = false end end
    local keep = {}; for _, e in ipairs(held) do if e then keep[#keep + 1] = e end end; held = keep
    lines = {}; world.list = f; MF.tick(SF, x)
    counts[#counts + 1] = { t = x, host = cnt(h), friend = cnt(f) }
  end
  for i = 0, 8 do frame(3000 + i * 0.25) end
  -- the host's one look: both trees new since the last
  local T0 = 3002.25
  h[#h + 1] = standing(item("FallenTreeBP_C", X1[1] + 800, X1[2], 15), X1[1], X1[2])
  if not opts.one then h[#h + 1] = standing(item("FallenTreeBP_C", X2[1] + 800, X2[2], 15), X2[1], X2[2]) end
  frame(T0)
  for i = 1, 40 do
    local x = T0 + i * 0.25
    if opts.ownAt and x >= T0 + opts.ownAt and not opts.ownDone then opts.ownDone = true; f[#f + 1] = standing(item("FallenTreeBP_C", X1[1] + 500, X1[2], 15), X1[1], X1[2]) end
    frame(x)
  end
  opts.ownDone = nil
  local bad = {}
  for i, c in ipairs(counts) do
    local had = false
    for j = i, 1, -1 do if counts[j].t < c.t - 3 then break end; if counts[j].host == c.friend then had = true; break end end
    if not had then bad[#bad + 1] = string.format("%.2f: friend %d (host %d)", c.t, c.friend, c.host) end
  end
  return { CF = CF, counts = counts, bad = bad, nowCalls = nowCalls, final = counts[#counts], f = f }
end
local function st(r, k) return r.CF.trees.stats[k] or 0 end
local function worstStep(r) local w = 0; for i = 2, #r.counts do w = math.max(w, math.abs(r.counts[i].friend - r.counts[i - 1].friend)) end; return w end

-- 1. the l82s1 shape: this copy's own villager fells X1 (a stroke to come, the wait for it); X2 has no feller here
local r = scenario({ fellers = { true, false } })
ok(#r.bad == 0, "1. the friend's count was always one the host had (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
ok(st(r, "release_group") == 2 and st(r, "groupFell") >= 1 and r.final.friend == 3 and r.final.host == 3, "1. the two trees are one group, both landed (group members " .. st(r, "release_group") .. ", groupFell " .. st(r, "groupFell") .. ", final friend " .. r.final.friend .. " host " .. r.final.host .. ")")
ok(worstStep(r) == 2, "1. they landed in one step (largest step of the friend's count " .. worstStep(r) .. ")")
-- 1 (control, the switch off): the same, X2 lands in one pass and X1 in a later one: a count the host did not have
r = scenario({ fellers = { true, false }, off = true })
ok(#r.bad > 0, "1b. the control, Coop.trees.on.groupFell = false: a count the host never had (" .. table.concat(r.bad, "; ") .. ")")
-- 2. the l89ai shape: own stroke of X1 lands at 0.35 s, X2 has its own feller (its FELL NOW after the wait): one pass
r = scenario({ fellers = { true, true }, ownAt = 0.1 })
ok(#r.bad == 0 and worstStep(r) == 2, "2. own feller for both, X1's own stroke at 0.1 s: no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. "; largest step " .. worstStep(r) .. ")")
r = scenario({ fellers = { true, true }, ownAt = 0.1, off = true })
print("   (control 2, off: " .. (#r.bad > 0 and table.concat(r.bad, "; ") or "no off count in this variant") .. ")")
-- 3. no fellers here at all: FELL NOW both at once (as a stand-in)
r = scenario({})
ok(#r.bad == 0 and r.nowCalls == 2 and r.final.friend == 3, "3. no own feller: both by FELL NOW (" .. r.nowCalls .. " calls), no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ")")
-- 4. one tree in the host's look: the old rule (no group): the own stroke still lands it
r = scenario({ one = true, fellers = { true, false }, ownAt = 0.5 })
ok(#r.bad == 0 and st(r, "release_group") == 0 and r.final.friend == 2, "4. one tree alone: no group; final friend " .. r.final.friend)
-- 5. the items of the host's look come 0.3 s after its FT F (the FT D read later): both still in one step, after the items
r = scenario({ fellers = { true, false }, itemLate = true })
ok(#r.bad == 0 and r.final.friend == 3, "5. the FT D of the look read 0.3 s later: no count the host did not have (" .. (#r.bad > 0 and table.concat(r.bad, "; ") or "none off") .. ", final friend " .. r.final.friend .. ")")
print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
