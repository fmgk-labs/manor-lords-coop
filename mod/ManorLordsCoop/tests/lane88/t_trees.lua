-- Desk test of lane 88's ground items on the host's word (coop_x_trees.lua 0.2 to 0.4: FELL HOLD, FELL NOW at the end).
-- Run: py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane88/t_trees.lua mod/ManorLordsCoop/Scripts/coop_x_trees.lua
-- The module loaded twice (a host's copy and a friend's), each with its own Resource actors; the host's lines carried
-- to the friend at once. Checks: a destroyed item is not counted; carts are left to their own module; the friend's
-- amounts follow the host's (the p88c fault: each copy's villagers cut a felled tree or mine a stone heap at their own
-- pace, and the faster copy lost it first); an item the host had and no longer has goes on the friend 0.5 s after (the
-- game's removeResource where the class has it, then destroyed), not before; one the host never had goes after 20 s;
-- a whole list after a friend's ask; changes only in between; nothing removed while this copy cannot tell a destroyed
-- item, during a join, or when the host has gone quiet; one call per actor.
local pass = 0
local function ok(c, what) assert(c, "FAIL " .. what); pass = pass + 1; print("PASS " .. what) end
local t = 0
os.clock = function() return t end
local world = {}
local tellFails = false
local nextA = 0x1000
local function item(cls, x, y, amt)
  local o = { live = true, cls = cls, x = x, y = y, destroyed = false, removed = 0, destroyedCalls = 0, amt = amt }
  nextA = nextA + 16; local a = nextA
  local m = {
    IsValid = function(self) return self.live end,
    GetAddress = function() return a end,
    K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 0 } end,
    GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end,
    K2_DestroyActor = function(self) self.destroyedCalls = self.destroyedCalls + 1; if not self.stays then self.destroyed = true end end,
  }
  if cls == "FallenTreeBP_C" then m.removeResource = function(self) self.removed = self.removed + 1 end end
  return setmetatable(o, { __index = function(_, k)
    if k == "bActorIsBeingDestroyed" then if tellFails then error("no such field") end; return o.destroyed end
    if k == "removeResource" and not m.removeResource then error("no such function") end
    return m[k]
  end })
end
_G.FindAllOf = function(cls) assert(cls == "Resource"); return world.list end
local lines = {}
local function load(role)
  local mod
  local C = { s = nil }
  C.api = { valid = function(o) return o ~= nil and o:IsValid() end, log = function(f, ...) print("    [" .. role .. "] " .. string.format(f, ...)) end,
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
local eng = { IsValid = function() return true end }
local SH = { role = "host", eng = eng }
local SF = { role = "friend", eng = eng }
local host = { item("FallenTreeBP_C", 1000, -2000, 15), item("FallenTreeBP_C", 5000, -6000, 3), item("Resource_Stone_C", 9000, 3000, 12),
  item("Resource_Handcart_C", 100, 100, 1) }
local friend = { item("FallenTreeBP_C", 1000, -2000, 15), item("FallenTreeBP_C", 5000, -6000, 3), item("Resource_Stone_C", 9000, 3000, 12),
  item("Resource_Handcart_C", 300, 300, 1), item("FallenTreeBP_C", 20000, -20000, 9), item("Resource_Stone_C", 9150, 3000, 4) }
local dead = item("FallenTreeBP_C", 7000, -7000, 0); dead.destroyed = true; host[#host + 1] = dead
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
local function sentKinds() local n = { S = 0, D = 0 }; for _, l in ipairs(lines) do local k = l.line:match("^FT (%a)"); if k then n[k] = (n[k] or 0) + 1 end end; return n end

run(0, 2)
local whole = CH.trees.sentMap
local nh = 0; for _ in pairs(whole) do nh = nh + 1 end
ok(nh == 3, "the host tells its 3 items: no destroyed one, no cart (" .. nh .. ")")
ok(friend[5].removed == 0 and friend[6].destroyedCalls == 0, "nothing removed in the first 2 s (a tree or heap the host never had waits 20 s)")
-- the host's woodcutters cut the first tree: 15 -> 13; the friend's own are slower (still 15): the host's amt written
host[1].amt = 13
run(2.05, 2.5)
ok(friend[1].amt == 15, "the host cut its tree 15 -> 13: the friend's (15) is not written down (run l88f: written down, the friend's own cutters finished it first)")
-- the friend's own miners are faster on the stone heap (12 -> 9): the host's 12 written back, so it cannot run out first
friend[3].amt = 9
run(2.55, 3.0)
ok(friend[3].amt == 12, "the friend's stone heap gets the host's amount back (9 -> 12): it cannot run out before the host's")
-- the host's gatherers finish the second tree at 3.1 (destroyed there)
t = 3.1; host[2].destroyed = true
run(3.1, 3.5)
ok(friend[2].removed == 0, "0.4 s after the host's tree went: still there on the friend")
run(3.55, 4.2)
ok(friend[2].removed == 1 and friend[2].destroyed, "... then removed (removeResource, then destroyed)")
-- a stone heap the host never had (1.5 m from the host's heap? no: 1.5 m off counts as the host's; this one is 1.5 m off)
ok(friend[6].destroyedCalls == 0, "a second stone heap of this copy 1.5 m from the host's one: not removed at once")
ok(friend[6].amt == 4, "... it is this copy's surplus (the host's heap is claimed by the nearer one): no amount written")
ok(CF.trees.cfg.neverAfterTree == 20.0, "a felled tree the host never had waits 20 s by default (l88m: 60 s doubled the never-had readings)")
CF.trees.cfg.neverAfterTree = 20.0                                         -- (the rest of this test as before)
run(4.25, 21.0)
ok(friend[5].destroyed and friend[5].removed == 1, "the felled tree the host never had is removed after 20 s")
ok(friend[6].destroyed, "... and the surplus heap goes by the same rule (one host item stands for one item here)")
ok(friend[4].destroyedCalls == 0, "the friend's cart is not touched (carts are lane 74's)")
ok(friend[1].destroyedCalls == 0 and friend[3].destroyedCalls == 0, "the host's other items stay")
-- a stone heap used up on the host: removed on the friend with K2_DestroyActor (the class has no removeResource)
host[3].destroyed = true
run(21.05, 22.7)
ok(friend[3].destroyed and friend[6].destroyed, "a stone heap the host no longer has is destroyed on the friend (no removeResource in that class)")
-- changes only between the whole lists
lines = {}
t = 23.3; host[1].amt = 12; world.list = host; MH.tick(SH, 23.3)
local k = sentKinds()
ok(k.D == 1 and k.S == 0, "between the whole lists only the change goes out (FT D)")
deliver()
-- one call per actor
local f7 = item("FallenTreeBP_C", 40000, -40000, 5); f7.stays = true; friend[#friend + 1] = f7
run(23.35, 50)
ok(f7.removed == 1, "an item that still reads as there after its removal is asked once within 10 s (" .. f7.removed .. ")")
-- a friend that reloaded asks; the host sends the whole list at its next look
local MF2, CF2 = load("friend2")
t = 60; world.list = {}; MF2.tick({ role = "friend", eng = eng }, 60)
local asked = false; for _, l in ipairs(lines) do if l.line == "FT A" then asked = true end end
ok(asked, "a friend without the host's list asks for it (FT A)")
deliver(); lines = {}
world.list = host; MH.tick(SH, 60.3)
ok(sentKinds().S == 1, "... and the host sends the whole list at its next look")
lines = {}
-- this copy cannot tell a destroyed item: nothing removed
local MF3, CF3 = load("friend3")
local f3list = { item("FallenTreeBP_C", 5000, -6000, 3) }
tellFails = true
local function frame3(x) t = x; world.list = host; MH.tick(SH, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF3.onMessage(SF, "host", w[3], w, l.line) end end; lines = {}; world.list = f3list; MF3.tick(SF, x) end
CH.trees.wantAll = true
for i = 0, 60 do frame3(70 + i * 0.05) end
ok(f3list[1].destroyedCalls == 0, "a copy that cannot read bActorIsBeingDestroyed removes nothing")
tellFails = false
-- a join: nothing
CF.hold = true
local f8 = item("Resource_Stone_C", 30000, -30000, 4); friend[#friend + 1] = f8
run(80, 110)
ok(f8.destroyedCalls == 0, "nothing is removed during a join or resync")
CF.hold = nil
t = 300; world.list = friend; MF.tick(SF, 300)
ok(f8.destroyedCalls == 0, "with no host line for over 30 s nothing is removed")
-- (round 2, p88d) the same log lying elsewhere on this copy (after a load): moved to the host's place, then kept
local MF4, CF4 = load("friend4"); CF4.trees.on.pair = true   -- (off by default since p88e)
local hlog = item("FallenTreeBP_C", 106000, 77500, 1)
local flog = item("FallenTreeBP_C", 106500, 77800, 1)                       -- 5.8 m from the host's
flog.K2_SetActorLocation = nil
local moved
local mt = getmetatable(flog); local oldIndex = mt.__index
mt.__index = function(o, k) if k == "K2_SetActorLocation" then return function(self, v) moved = v; self.x, self.y = v.X, v.Y end end; return oldIndex(o, k) end
local hlist4, flist4 = { hlog }, { flog }
local SF4 = { role = "friend", eng = eng }
CH.trees.wantAll = true
local function frame4(x) t = x; world.list = hlist4; MH.tick(SH, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF4.onMessage(SF4, "host", w[3], w, l.line) end end; lines = {}; world.list = flist4; MF4.tick(SF4, x) end
for i = 0, 40 do frame4(400 + i * 0.25) end
ok(moved and math.abs(moved.X - 106000) < 1 and math.abs(moved.Y - 77500) < 1 and flog.destroyedCalls == 0, "a log lying 5.8 m from the host's (which this copy lacked) is moved to the host's place, not removed")
for i = 41, 140 do frame4(400 + i * 0.25) end
ok(flog.destroyedCalls == 0, "... and is kept afterwards (25 s later: matched, not 'never had')")
-- (round 3, p88f) a felled tree first seen while it falls (its place moves after first sight): read again, not kept
local MF6, CF6 = load("friend6")
local hT = item("FallenTreeBP_C", 300800, 40000, 15)                         -- the host's, fallen
local fT = item("FallenTreeBP_C", 300000, 40000, 15)                         -- this copy's, 8 m off while it falls
local h6, f6 = { hT }, { fT }
local SF6 = { role = "friend", eng = eng }
CH.trees.wantAll = true
local function frame6(x) t = x; world.list = h6; MH.tick(SH, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF6.onMessage(SF6, "host", w[3], w, l.line) end end; lines = {}; world.list = f6; MF6.tick(SF6, x) end
frame6(800)
fT.x = 300800                                                                -- it has fallen: at the host's place
for i = 1, 120 do frame6(800 + i * 0.25) end
ok(fT.destroyedCalls == 0, "a felled tree first seen while falling is matched where it lies once fallen, not removed")
-- (round 6) the floor: the host's tree on its last piece (amt 1), this copy's too: this copy's is kept at 3, so its own
-- villagers cannot use it up first; when the host's is gone, this copy's is removed 0.5 s later
local MF7, CF7 = load("friend7")
local hL = item("FallenTreeBP_C", 500000, 60000, 1)
local fL = item("FallenTreeBP_C", 500000, 60000, 1)
local h7, f7 = { hL }, { fL }
local SF7 = { role = "friend", eng = eng }
CH.trees.wantAll = true
local function frame7(x) t = x; world.list = h7; MH.tick(SH, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF7.onMessage(SF7, "host", w[3], w, l.line) end end; lines = {}; world.list = f7; MF7.tick(SF7, x) end
for i = 0, 8 do frame7(900 + i * 0.25) end
ok(fL.amt == 3 and fL.destroyedCalls == 0, "the host's last piece (1): this copy's kept at 3 (" .. tostring(fL.amt) .. "), not used up first")
hL.destroyed = true
for i = 9, 20 do frame7(900 + i * 0.25) end
ok(fL.destroyedCalls == 1, "... and removed once the host's is gone")
-- (round 6, p88g) an actor asked once is asked again after 10 s (the engine reuses addresses: a new item at an old one)
local MF8, CF8 = load("friend8"); CF8.trees.cfg.neverAfterTree = 20.0
local f8 = item("FallenTreeBP_C", 700000, 70000, 5); f8.stays = true
local h8, f8l = {}, { f8 }
local SF8 = { role = "friend", eng = eng }
CH.trees.wantAll = true
local function frame8(x) t = x; world.list = h8; MH.tick(SH, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF8.onMessage(SF8, "host", w[3], w, l.line) end end; lines = {}; world.list = f8l; MF8.tick(SF8, x) end
for i = 0, 100 do frame8(1000 + i * 0.25) end
ok(f8.removed == 1, "an actor still listed after its removal: asked once within 25 s (" .. f8.removed .. ")")
for i = 101, 200 do frame8(1000 + i * 0.25) end
ok(f8.removed == 2, "... and again later (an address the engine reuses must not block a later removal) (" .. f8.removed .. ")")
-- (round 7, the l88o crash) the host's game places a site over a felled tree and clears it: the host sends it "gone
-- under a site"; the friend leaves its tree for 10 s (its own placement of the site clears it), then removes it as before
local MF9, CF9 = load("friend9")
local engS = { IsValid = function() return true end, buildingArr = {} }
local SH9 = { role = "host", eng = engS }
local hT9 = item("FallenTreeBP_C", 900000, -90000, 6)
local fT9 = item("FallenTreeBP_C", 900000, -90000, 6)
local h9, f9 = { hT9 }, { fT9 }
local SF9 = { role = "friend", eng = eng }
CH.trees.wantAll = true
local function frame9(x) t = x; world.list = h9; MH.tick(SH9, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF9.onMessage(SF9, "host", w[3], w, l.line) end end; lines = {}; world.list = f9; MF9.tick(SF9, x) end
for i = 0, 8 do frame9(1200 + i * 0.25) end
-- the host's game places a site 5 m off and clears the tree there
local site = { IsValid = function() return true end, IsConstructed = function() return false end, GetAddress = function() return 0x777000 end,
  K2_GetActorLocation = function() return { X = 900500, Y = -90000, Z = 0 } end }
engS.buildingArr = { site }; hT9.destroyed = true
local sentSite = false
local oldSend = CH.api.send
CH.api.send = function(line) if line:find("=-S", 1, true) then sentSite = true end; oldSend(line) end
for i = 9, 40 do frame9(1200 + i * 0.25) end                                -- 8 s
CH.api.send = oldSend
ok(sentSite, "the host sends the tree as gone under a new site (=-S)")
ok(fT9.destroyedCalls == 0, "the friend leaves its tree for its own placement of the site (8 s: not removed)")
for i = 41, 60 do frame9(1200 + i * 0.25) end                               -- 13 s
ok(fT9.destroyedCalls == 1, "... and removes it as before when its site has not cleared it after 10 s")
-- a tree cut up next to an OLD site (seen at the host's earlier looks) is removed at once as before
local MF10 = load("friend10")
local hT10 = item("FallenTreeBP_C", 950000, -90000, 6); local fT10 = item("FallenTreeBP_C", 950000, -90000, 6)
local old = { IsValid = function() return true end, IsConstructed = function() return false end, GetAddress = function() return 0x888000 end,
  K2_GetActorLocation = function() return { X = 950300, Y = -90000, Z = 0 } end }
engS.buildingArr = { old }
local h10, f10 = { hT10 }, { fT10 }
CH.trees.wantAll = true
local function frame10(x) t = x; world.list = h10; MH.tick(SH9, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF10.onMessage(SF9, "host", w[3], w, l.line) end end; lines = {}; world.list = f10; MF10.tick(SF9, x) end
for i = 0, 12 do frame10(1300 + i * 0.25) end
hT10.destroyed = true
for i = 13, 20 do frame10(1300 + i * 0.25) end
ok(fT10.destroyedCalls == 1, "a tree the host's villagers used up beside an OLD site goes on the friend 0.5 s later, as before")
-- (round 8, FELL HOLD) the host tells the standing place of a new felled tree (FT F); the friend sends FELL for it (the
-- region at that place) every 0.2 s until a felled tree of its own stands for it, then stops; the hold is on while the
-- host is heard and off when it is quiet
local MF11, CF11 = load("friend11")
local fells, holds = {}, {}
CF11.patch = { fell = function(rg, x, y) fells[#fells + 1] = { rg = rg, x = x, y = y, t = t }; return true end,
  fellHold = function(on) holds[#holds + 1] = on; return true end }
local region = { IsValid = function() return true end, GetAddress = function() return 0xABC000 end }
local engF = { IsValid = function() return true end, getRegionByPos = function() return region end }
local SF11 = { role = "friend", eng = engF }
local SH11 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local function standing(o, x, y) o.TreeFallingInitialTransform = { Translation = { X = x, Y = y } }; return o end
local h11, f11 = {}, {}
CH.trees.wantAll = true; CH.trees.standPrev = nil
local function frame11(x) t = x; world.list = h11; MH.tick(SH11, x); for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host" then MF11.onMessage(SF11, "host", w[3], w, l.line) end end; lines = {}; world.list = f11; MF11.tick(SF11, x) end
for i = 0, 6 do frame11(1400 + i * 0.25) end
ok(holds[#holds] == true, "the friend's FELL HOLD is on while the host is heard")
-- the host's woodcutter fells a tree (standing at 1000,-2000 m): it lies 8 m off
local sentF
local oldSend = CH.api.send
CH.api.send = function(line) if line:match("^FT F ") then sentF = line end; oldSend(line) end
h11[1] = standing(item("FallenTreeBP_C", 100800, -200000, 15), 100000, -200000)
for i = 7, 9 do frame11(1400 + i * 0.25) end
CH.api.send = oldSend
ok(sentF and sentF:find("100000,-200000", 1, true), "the host sends the new felled tree's standing place (" .. tostring(sentF) .. ")")
ok(#fells >= 1 and fells[1].rg == 0xABC000 and math.abs(fells[1].x - 100000) < 1, "the friend sends FELL for it, in the region at that place")
for i = 10, 14 do frame11(1400 + i * 0.25) end
local n0 = #fells
ok(n0 >= 3, "... again every 0.2 s while no felled tree stands for it here (" .. n0 .. ")")
f11[1] = standing(item("FallenTreeBP_C", 100500, -200000, 15), 100000, -200000)   -- this copy's tree falls (its next stroke)
for i = 15, 20 do frame11(1400 + i * 0.25) end
ok(#fells <= n0 + 1, "once a felled tree of this copy stands for it, no more FELL (" .. #fells - n0 .. " after)")
ok((CF11.trees.stats.release_done or 0) == 1, "... and the release is done")
-- a release that never finds a tree is dropped after 30 s
h11[2] = standing(item("FallenTreeBP_C", 300800, -200000, 15), 300000, -200000)
for i = 21, 160 do frame11(1400 + i * 0.25) end
ok((CF11.trees.stats.release_timeout or 0) == 1, "a release that never finds a tree here is dropped after 30 s")
-- the host quiet: the hold goes off
t = 1500; world.list = f11; MF11.tick(SF11, 1500)
ok(holds[#holds] == false, "with the host quiet for over 30 s the hold goes off (this copy's strokes fell trees again)")
-- (round 8, FELL NOW) the host's FT F carries the felled tree's type, amount and owner; a friend whose own stroke does
-- not land gets the game's own fall (P.fellNow) with a villager of the tree's region read in that tick: at once when
-- none of its villagers fells that tree, after cfg.nowAfter when one does (its own stroke first); again with the next
-- villager after cfg.nowRetry, at most cfg.nowTries; the owner then set to this copy's building with the host's key
local MH12, CH12 = load("host12")
local MF12, CF12 = load("friend12")
local nows = {}
CF12.patch = { fell = function() return true end, fellHold = function() return true end,
  fellNow = function(rg, x, y, u, e, ty, am, edge) nows[#nows + 1] = { rg = rg, x = x, y = y, u = u, e = e, ty = ty, am = am, edge = edge, t = t }; return true end }
local function unit(a, task)
  return { IsValid = function() return true end, GetAddress = function() return a end, Tasks = task and { task } or {}, dead = false, bActorIsBeingDestroyed = false, realPos = { X = 0, Y = 0 } }
end
local uFar = unit(0x5100, { Type = 3, targetEntityLocation = { X = 500000, Y = -200000 } })   -- fells another tree
local uIdle = unit(0x5200, nil)
local uDead = unit(0x5300, nil); uDead.dead = true
local uFell = unit(0x5400, { Type = 3, targetEntityLocation = { X = 200100, Y = -200000 } })   -- fells the tree at 2000,-2000 m
uFell.realPos = { X = 200300, Y = -200000 }                                                    -- ... standing at it
local fams = { { familyMembers = { uDead, uFar, uIdle } } }
local region12 = { IsValid = function() return true end, GetAddress = function() return 0xAB0000 end, workerFamilies = fams }
local function bld(bt, x, y) return { IsValid = function() return true end, btype = bt, K2_GetActorLocation = function() return { X = x, Y = y } end } end
local hb, fb = bld(5, 1000.4, 2000.2), bld(5, 1000.2, 1999.8)
local engF12 = { IsValid = function() return true end, GetAddress = function() return 0xE0000 end, getRegionByPos = function() return region12 end,
  regions = { region12 }, buildingArr = { bld(7, 50, 50), fb } }
local SF12 = { role = "friend", eng = engF12 }
local SH12 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local h12, f12 = {}, {}
local sent12 = {}
local function frame12(x)
  t = x; world.list = h12; MH12.tick(SH12, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host12" then if l.line:match("^FT F ") then sent12[#sent12 + 1] = l.line end; MF12.onMessage(SF12, "host", w[3], w, l.line) end end
  lines = {}; world.list = f12; MF12.tick(SF12, x)
end
CH12.trees.wantAll = true
for i = 0, 6 do frame12(1600 + i * 0.25) end
-- A: the host's tree falls (standing at 1000,-2000 m), type 237, amount 15, owned by building 5 at 10,20 m
local ht = standing(item("FallenTreeBP_C", 100800, -200000, 15), 100000, -200000); ht.Type = 237; ht.belongsTo = hb
h12[1] = ht
frame12(1601.75); frame12(1602.0)
ok(sent12[1] and sent12[1]:find("100000,-200000/237/15/5:1000:2000", 1, true), "the host's FT F carries the standing place, type 237, amount 15 and the owner's key (" .. tostring(sent12[1]) .. ")")
ok(#nows == 1 and nows[1].rg == 0xAB0000 and math.abs(nows[1].x - 100000) < 1 and nows[1].e == 0xE0000 and nows[1].ty == 237 and nows[1].am == 15 and nows[1].edge == true,
   "no villager of the friend fells that tree: FELL NOW at once, in the region at that place, with the host's type and amount, with the forest-edge swap (shipped on)")
ok(nows[1] and nows[1].u == 0x5100, "the stand-in: the first live villager of the region (the dead one skipped)")
-- the friend's felled tree lies there now: the release is done, the owner is the friend's building with the host's key
local ft = standing(item("FallenTreeBP_C", 100700, -200000, 15), 100000, -200000)
f12[1] = ft
frame12(1602.25); frame12(1602.5)
ok((CF12.trees.stats.release_done_now or 0) == 1 and ft.belongsTo == fb, "the friend's tree from FELL NOW is found by its standing place; its owner = the friend's building with the host's key")
ok(#nows == 1, "and no second FELL NOW")
-- B: a villager of the friend fells the next tree (standing at 2000,-2000 m): FELL NOW waits cfg.nowAfter for its stroke
-- (lane 89: the wait is 0.25 s, was 1 s; the frames below are those of the 1 s rule with it set for this part)
CF12.trees.cfg.nowAfter = 1.0
fams[1].familyMembers = { uIdle, uFell }
local ht2 = standing(item("FallenTreeBP_C", 200800, -200000, 20), 200000, -200000); ht2.Type = 257
h12[2] = ht2
frame12(1603.0); frame12(1603.25); frame12(1603.5)
ok(#nows == 1, "a friend villager fells that tree: no FELL NOW in the first second (its own stroke may land)")
frame12(1603.75); frame12(1604.0); frame12(1604.25); frame12(1604.5)
ok(#nows == 2 and nows[2].u == 0x5400 and nows[2].ty == 257 and nows[2].am == 20, "after 1 s without a fall: FELL NOW with that villager as the feller, type 257, amount 20")
-- no tree comes: again after 1 s with the next villager, at most 3 tries
for i = 1, 16 do frame12(1604.5 + i * 0.25) end
ok(#nows == 4 and nows[3].u == 0x5200 and nows[4].u == 0x5400, "no tree from it: FELL NOW again every second with the next villager, 3 tries in all (" .. #nows .. ")")
-- C: the friend's own stroke lands within the wait: no FELL NOW at all
local ht3 = standing(item("FallenTreeBP_C", 300800, -200000, 20), 300000, -200000); ht3.Type = 257
uFell.Tasks = { { Type = 3, targetEntityLocation = { X = 300000, Y = -200050 } } }; uFell.realPos = { X = 300200, Y = -200000 }
h12[3] = ht3
frame12(1609.0); frame12(1609.25)
f12[2] = standing(item("FallenTreeBP_C", 300500, -200000, 20), 300000, -200000)
frame12(1609.5); frame12(1609.75); frame12(1610.0); frame12(1610.5); frame12(1611.0)
ok(#nows == 4 and (CF12.trees.stats.release_done or 0) == 1, "the friend's own stroke fells it within the wait: no FELL NOW, the release done")
CF12.trees.cfg.nowAfter = 0.25                                            -- (lane 89) the shipped wait again
-- (n88a) a villager whose task fells that tree but who is still on its way (over cfg.nowReach off): FELL NOW at once
local uWalk = unit(0x5500, { Type = 3, targetEntityLocation = { X = 500000, Y = -200000 } }); uWalk.realPos = { X = 520000, Y = -200000 }
fams[1].familyMembers = { uIdle, uWalk }
local ht5 = standing(item("FallenTreeBP_C", 500800, -200000, 15), 500000, -200000); ht5.Type = 237
h12[#h12 + 1] = ht5
local n5 = #nows
frame12(1611.25); frame12(1611.5); frame12(1611.75)
ok(#nows == n5 + 1 and nows[#nows].u == 0x5200, "a feller still 200 m from its tree: no wait, FELL NOW at once (a stand-in: " .. string.format("%X", nows[#nows] and nows[#nows].u or 0) .. ")")
f12[3] = standing(item("FallenTreeBP_C", 500700, -200000, 15), 500000, -200000)
frame12(1611.75)
-- D: FELL NOW switched off
CF12.trees.on.now = false; local nD = #nows
local ht4 = standing(item("FallenTreeBP_C", 400800, -200000, 20), 400000, -200000); ht4.Type = 257
h12[#h12 + 1] = ht4
for i = 1, 12 do frame12(1612.0 + i * 0.25) end
ok(#nows == nD, "on.now = false: no FELL NOW")
CF12.trees.on.now = true
-- (lane 89) E: with the shipped wait (0.25 s) a friend villager's own tree gets FELL NOW within half a second of the
-- host's word (l89d: 1.3 and 1.4 s with the wait of 1 s)
local uFellE = unit(0x5600, { Type = 3, targetEntityLocation = { X = 600000, Y = -200050 } }); uFellE.realPos = { X = 600200, Y = -200000 }
fams[1].familyMembers = { uIdle, uFellE }
local htE = standing(item("FallenTreeBP_C", 600800, -200000, 20), 600000, -200000); htE.Type = 257
h12[#h12 + 1] = htE
local nE = #nows
for i = 0, 2 do frame12(1616.0 + i * 0.25) end
local nE6 = 0; for i = nE + 1, #nows do if nows[i].u == 0x5600 and math.abs(nows[i].x - 600000) < 1 then nE6 = nE6 + 1 end end
ok(nE6 == 1, "(lane 89) the shipped wait of 0.25 s: FELL NOW with this copy's feller within half a second of the host's word (" .. nE6 .. ")")
-- (l88t) two felled trees lying 19 cm apart (their standing places 2 m apart): each copy keys them by the standing place,
-- so the host's tree A used up takes the friend's A within a second, and the friend's B stays
local MH13, CH13 = load("host13")
local MF13, CF13 = load("friend13")
CF13.patch = { fell = function() return true end, fellHold = function() return true end }
local SF13 = { role = "friend", eng = engF12 }
local SH13 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local hA = standing(item("FallenTreeBP_C", 1009600, 861300, 3), 1008000, 861000)
local hB = standing(item("FallenTreeBP_C", 1007700, 861300, 9), 1010000, 861000)
local fA = standing(item("FallenTreeBP_C", 1007700, 861300, 7), 1008000, 861000)   -- (each copy's A lies where the other's B lies)
local fB = standing(item("FallenTreeBP_C", 1009600, 861300, 9), 1010000, 861000)
local h13, f13 = { hA, hB }, { fA, fB }
local function frame13(x)
  t = x; world.list = h13; MH13.tick(SH13, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host13" then MF13.onMessage(SF13, "host", w[3], w, l.line) end end
  lines = {}; world.list = f13; MF13.tick(SF13, x)
end
CH13.trees.wantAll = true
for i = 0, 8 do frame13(1700 + i * 0.25) end
hA.destroyed = true; table.remove(h13, 1)
for i = 9, 16 do frame13(1700 + i * 0.25) end
ok(fA.destroyedCalls == 1 and fB.destroyedCalls == 0, "the host's tree A used up: the friend's A goes within 2 s, its B (lying 19 cm off, standing elsewhere) stays")
-- (l88u) a friend's log (a leftover, no standing place) lying 1 m from a tree's standing place does not claim the host's
-- tree: the host's tree used up takes the friend's tree within 2 s, and the log goes by the logs' own rule
local MH14, CH14 = load("host14")
local MF14, CF14 = load("friend14")
CF14.patch = { fell = function() return true end, fellHold = function() return true end }
local SF14 = { role = "friend", eng = engF12 }
local SH14 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local hC = standing(item("FallenTreeBP_C", 2000800, 900000, 2), 2000000, 900000)
local fC = standing(item("FallenTreeBP_C", 2000800, 900000, 6), 2000000, 900000)
local fLog = item("FallenTreeBP_C", 2000050, 900060, 3)                  -- a log of this copy, 1 m from C's standing place
local hLog = item("FallenTreeBP_C", 2000060, 900050, 3)                  -- and the host's
local h14, f14 = { hC, hLog }, { fC, fLog }
local function frame14(x)
  t = x; world.list = h14; MH14.tick(SH14, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host14" then MF14.onMessage(SF14, "host", w[3], w, l.line) end end
  lines = {}; world.list = f14; MF14.tick(SF14, x)
end
CH14.trees.wantAll = true
for i = 0, 8 do frame14(1800 + i * 0.25) end
hC.destroyed = true; table.remove(h14, 1)
for i = 9, 16 do frame14(1800 + i * 0.25) end
ok(fC.destroyedCalls == 1 and fLog.destroyedCalls == 0, "the host's tree used up: the friend's tree goes within 2 s; the friend's log (the host has one) stays")
-- (l88w) two felled trees standing 1.5 m apart on both copies; the host's Y used up: the friend's Y goes within 2 s (not
-- by the 20 s rule after losing the claim on the host's X to the friend's X), and the friend's X stays
local MH15, CH15 = load("host15")
local MF15, CF15 = load("friend15")
CF15.patch = { fell = function() return true end, fellHold = function() return true end }
local SF15 = { role = "friend", eng = engF12 }
local SH15 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local hX = standing(item("FallenTreeBP_C", 3000800, 900000, 9), 3000000, 900000)
local hY = standing(item("FallenTreeBP_C", 3001900, 900500, 2), 3000150, 900000)
local fX = standing(item("FallenTreeBP_C", 3000800, 900000, 9), 3000000, 900000)
local fY = standing(item("FallenTreeBP_C", 3001900, 900500, 6), 3000150, 900000)
local h15, f15 = { hX, hY }, { fX, fY }
local function frame15(x)
  t = x; world.list = h15; MH15.tick(SH15, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host15" then MF15.onMessage(SF15, "host", w[3], w, l.line) end end
  lines = {}; world.list = f15; MF15.tick(SF15, x)
end
CH15.trees.wantAll = true
for i = 0, 8 do frame15(1900 + i * 0.25) end
hY.destroyed = true; table.remove(h15, 2)
for i = 9, 16 do frame15(1900 + i * 0.25) end
ok(fY.destroyedCalls == 1 and fX.destroyedCalls == 0, "the host's Y used up (its X 1.5 m off stays): the friend's Y goes within 2 s, its X stays")
-- (h88d) a tree felled before a friend's join: the save keeps no standing place, so the friend's tree has none (the
-- host's still has its own); a felled tree lies at its standing place, so both keys agree: the friend's tree is the
-- host's, kept while the host has it and gone 0.5 s after the host's (never by the 20 s rule)
local MH16, CH16 = load("host16")
local MF16, CF16 = load("friend16")
CF16.patch = { fell = function() return true end, fellHold = function() return true end }
local SF16 = { role = "friend", eng = engF12 }
local SH16 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local hP = standing(item("FallenTreeBP_C", 4000000, 900000, 9), 4000000, 900000)
local fP = item("FallenTreeBP_C", 4000000, 900000, 9)                      -- (loaded: no standing place)
local h16, f16 = { hP }, { fP }
local function frame16(x)
  t = x; world.list = h16; MH16.tick(SH16, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host16" then MF16.onMessage(SF16, "host", w[3], w, l.line) end end
  lines = {}; world.list = f16; MF16.tick(SF16, x)
end
CH16.trees.wantAll = true
for i = 0, 100 do frame16(2000 + i * 0.25) end
ok(fP.destroyedCalls == 0, "the friend's loaded tree (no standing place) is the host's: kept for 25 s while the host has it")
hP.destroyed = true; table.remove(h16, 1)
for i = 101, 108 do frame16(2000 + i * 0.25) end
ok(fP.destroyedCalls == 1, "the host's tree used up: the friend's loaded tree goes within 2 s")
;(function()
-- (round 9, AMT HOLD) while the DLL says the hold is on, the host's amounts are written both ways (no floor); with it
-- off, up only with the floor, as before; a felled tree the host turned into a log is turned into one here
local MH17, CH17 = load("host17")
local MF17, CF17 = load("friend17")
local amtWant, amtOnNow, caches = nil, false, {}
CF17.patch = { fell = function() return true end, fellHold = function() return true end,
  amtHold = function(on) amtWant = on; return true end, amtOn = function() return amtOnNow end,
  amtCache = function(rg, res) caches[#caches + 1] = { rg = rg, res = res }; return true end }
local function meshClass(n) return function() return { GetFName = function() return { ToString = function() return n end } end } end end
local logMesh = { IsValid = function() return true end, GetMaterial = function() return "logMat" end, GetClass = meshClass("StaticMesh") }
local fb17 = bld(5, 1000.2, 1999.8)
local eng17 = { IsValid = function() return true end, GetAddress = function() return 0xE0000 end, getRegionByPos = function() return region12 end,
  regions = { region12 }, buildingArr = { fb17 }, SM_storage_log = logMesh }
local SF17 = { role = "friend", eng = eng17 }
local SH17 = { role = "host", eng = { IsValid = function() return true end, buildingArr = {} } }
local function smc()
  local c = { set = {} }
  c.IsValid = function() return true end
  c.SetStaticMesh = function(self, m) self.set.mesh = m end
  c.SetMaterial = function(self, i, m) self.set.mat = m end
  c.SetWorldScale3D = function(self, v) self.set.scale = v end
  return c
end
local hT17 = standing(item("FallenTreeBP_C", 5000800, 900000, 9), 5000000, 900000); hT17.Type = 237
local fT17 = standing(item("FallenTreeBP_C", 5000800, 900000, 12), 5000000, 900000); fT17.Type = 237; fT17.StaticMeshComponent = smc()
local hS17 = item("Resource_Stone_C", 5100000, 900000, 4)
local fS17 = item("Resource_Stone_C", 5100000, 900000, 7)
fT17.K2_SetActorRotation = function() end
local h17, f17 = { hT17, hS17 }, { fT17, fS17 }
local function frame17(x)
  t = x; world.list = h17; MH17.tick(SH17, x)
  for _, l in ipairs(lines) do local w = words(l.line); if l.from == "host17" then MF17.onMessage(SF17, "host", w[3], w, l.line) end end
  lines = {}; world.list = f17; MF17.tick(SF17, x)
end
CH17.trees.wantAll = true
for i = 0, 6 do frame17(2100 + i * 0.25) end
ok(amtWant == true, "the friend asks for AMT HOLD while the host is heard")
ok(fT17.amt == 12 and fS17.amt == 7, "the DLL not yet holding: nothing written down (up only, as before)")
amtOnNow = true
for i = 7, 10 do frame17(2100 + i * 0.25) end
ok(fT17.amt == 9 and fS17.amt == 4, "the DLL holding: the host's amounts written down too (the tree 12 -> 9, the stone 7 -> 4)")
hT17.amt = 1; hS17.amt = 1
for i = 11, 14 do frame17(2100 + i * 0.25) end
ok(fT17.amt == 1 and fS17.amt == 1, "... and to 1 (no floor while the DLL holds)")
-- the host's last take turns its tree into a log (type 16, amount 1, the woodcutter's camp its owner)
hT17.Type = 16; hT17.belongsTo = bld(5, 1000.4, 2000.2)
for i = 15, 20 do frame17(2100 + i * 0.25) end
ok(fT17.Type == 16 and fT17.amt == 1 and fT17.StaticMeshComponent.set.mesh == logMesh and fT17.StaticMeshComponent.set.mat == "logMat" and fT17.belongsTo == fb17,
   "the host's tree became a log: this copy's too (the log's mesh and material, type 16, amount 1, the host's owner)")
ok(#caches == 1 and caches[1].rg == 0xAB0000, "... and the game's storage-cache add asked for it once (AMT CACHE, the owner's region)")
-- the hold off (the DLL says so): back to up only with the floor
amtOnNow = false; hS17.amt = 1; fS17.amt = 1
for i = 21, 24 do frame17(2100 + i * 0.25) end
ok(fS17.amt == 3, "the DLL no longer holding: the floor again (1 -> 3), up only")
-- (r88b) right after this copy loaded the host's world: the host's first whole list lacks a tree the host used up while
-- this copy loaded: it goes at once (gone), not by the 20 s rule; and with AMT HOLD on the host's "gone" is taken at once
local err0, lastErr0 = CF17.trees.stats.errors or 0, CF17.trees.lastErr
amtOnNow = true
MF17.onWorld(SF17)
local fGone = standing(item("FallenTreeBP_C", 5300800, 900000, 2), 5300000, 900000); fGone.Type = 237
f17[#f17 + 1] = fGone
CH17.trees.wantAll = true
for i = 25, 30 do frame17(2100 + i * 0.25) end
ok(fGone.destroyedCalls == 1, "after a load, a tree the host's first whole list lacks goes within 1.5 s")
ok((CF17.trees.stats.errors or 0) == err0 and CF17.trees.lastErr == lastErr0, "(lane 86's dev3i16) ... and its log line raises no error (it has no host item: " .. tostring(CF17.trees.lastErr) .. ")")
ok(amtWant == true, "(round 10) AMT HOLD stays wanted across the world change (the load)")
hS17.destroyed = true; table.remove(h17, 2)
local t0 = t
for i = 31, 34 do frame17(2100 + i * 0.25) end
ok(fS17.destroyedCalls == 1, "AMT HOLD on: the host's stone gone, this copy's goes at its next look")
-- (round 10) the host's log lies where the game dropped it: this copy's log made on the host's word takes its height
local hL = standing(item("FallenTreeBP_C", 5400800, 900000, 1), 5400000, 900000); hL.Type = 237
local fL = standing(item("FallenTreeBP_C", 5400800, 900000, 1), 5400000, 900000); fL.Type = 237; fL.StaticMeshComponent = smc()
fL.K2_SetActorRotation = function() end
fL.z = 900; fL.K2_SetActorLocation = function(self, v) self.x, self.y, self.z = v.X, v.Y, v.Z end
local getL = fL.K2_GetActorLocation
fL.K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = self.z or 0 } end
hL.K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = 640 } end
h17[#h17 + 1] = hL; f17[#f17 + 1] = fL
for i = 35, 38 do frame17(2100 + i * 0.25) end
hL.Type = 16; hL.belongsTo = bld(5, 1000.4, 2000.2)
for i = 39, 44 do frame17(2100 + i * 0.25) end
ok(fL.Type == 16 and fL.z == 640, "the log made on the host's word lies at the host's log's height (900 -> 640)")
-- (round 10) this copy's own game turned a tree into a log (the hold was off) while the host's is still a tree with 9
local hB = standing(item("FallenTreeBP_C", 5500800, 900000, 9), 5500000, 900000); hB.Type = 237
local fB = standing(item("FallenTreeBP_C", 5500800, 900000, 1), 5500000, 900000); fB.Type = 16; fB.StaticMeshComponent = smc()
local treeMesh = { IsValid = function() return true end, GetMaterial = function() return "treeMat" end, GetClass = meshClass("StaticMesh") }
fB.TreeFallingStaticMesh = treeMesh; fB.TreeFallingToppledTransform = { Translation = { X = 5500800, Y = 900000, Z = 0 } }
fB.Region = region12
fB.K2_SetActorTransform = function(self, tr) self.toppled = tr end
h17[#h17 + 1] = hB; f17[#f17 + 1] = fB
local nc = #caches; CF17.trees.cfg.toTree = true   -- (off by default since L88c)
for i = 45, 50 do frame17(2100 + i * 0.25) end
ok(fB.Type == 237 and fB.amt == 9 and fB.StaticMeshComponent.set.mesh == treeMesh and fB.toppled == fB.TreeFallingToppledTransform and #caches == nc + 1,
   "this copy's own log, the host's still a tree: back into the host's tree (its mesh, its toppled place, type 237, amount 9, the cache)")
-- (round 10) the host quiet for over 30 s: the hold is no longer wanted (this copy's own game runs again)
world.list = f17; t = t + 31; MF17.tick(SF17, t); t = t + 0.25; MF17.tick(SF17, t)
-- (L88c) the game keeps the felled tree's own StaticMeshComponent in TreeFallingStaticMesh, not a mesh: never handed
-- to SetStaticMesh (that crashed the game)
local hB2 = standing(item("FallenTreeBP_C", 5600800, 900000, 9), 5600000, 900000); hB2.Type = 237
local fB2 = standing(item("FallenTreeBP_C", 5600800, 900000, 1), 5600000, 900000); fB2.Type = 16; fB2.StaticMeshComponent = smc()
fB2.TreeFallingStaticMesh = { IsValid = function() return true end, GetClass = meshClass("StaticMeshComponent") }
fB2.K2_SetActorTransform = function() end
h17[#h17 + 1] = hB2; f17[#f17 + 1] = fB2
for i = 51, 56 do frame17(2100 + i * 0.25) end
ok(fB2.StaticMeshComponent.set.mesh == nil and fB2.Type == 16, "a component in TreeFallingStaticMesh is not handed to SetStaticMesh: the turn back is refused")
ok(amtWant == false, "the host quiet for 31 s: AMT HOLD no longer wanted")
-- (round 13, the fish case) every change of a fish amount is noted where the module meets it, with the hold's state
amtOnNow = true
t = 2200                                                       -- (past the quiet stretch above: the host is heard again)
local hF17 = item("Resource_Fish_C", 5200000, 900000, 18); local fF17 = item("Resource_Fish_C", 5200000, 900000, 18)
h17[#h17 + 1] = hF17; f17[#f17 + 1] = fF17
CH17.trees.wantAll = true
for i = 0, 4 do frame17(t + 0.25) end
hF17.amt = 33
for i = 5, 8 do frame17(t + 0.25) end
local fs, hs = CF17.trees.stats, CH17.trees.stats
ok(fF17.amt == 33 and (hs.fish_host_game or 0) == 1 and (fs.fish_written or 0) == 1, "fish: the host's game 18 -> 33 noted on the host, written on the friend (host " .. tostring(hs.fish_host_game) .. ", friend " .. tostring(fs.fish_written) .. ")")
fF17.amt = 40                                                  -- this copy's own game changed it (a writer the hold does not cover)
frame17(t + 0.25)
ok((fs.fish_THIS_COPY_S_GAME or 0) == 1 and fF17.amt == 33, "fish: a change by this copy's own game is noted, and the host's value written back")
table.remove(h17); table.remove(f17)
for i = 10, 12 do frame17(t + 0.25) end
end)()
-- (round 18, l83r36a's class: an address is not a name) an item freed and another put into its memory between two
-- looks: the kept class and place are not the new one's
do
  local T = CH.trees
  local a1 = item("Resource_Stone_C", 70000, 70000, 5); a1.GetFName = function() return { ToString = function() return "Stone_1" end } end
  world.list = { a1 }; T.known = nil
  local l1 = T.items()
  local a2 = item("Resource_Berries_C", 80000, 80000, 7)
  local addr = a1:GetAddress(); a2.GetAddress = function() return addr end
  a2.GetFName = function() return { ToString = function() return "Berries_9" end } end
  world.list = { a2 }
  local l2 = T.items()
  local e = l2[1]
  ok(l1[1] and e and e.x == 80000 and e.c ~= l1[1].c and (T.reusedAddr or 0) >= 1, "a new item at a reused address: its own class and place, not the kept ones (" .. tostring(e and e.c) .. " at " .. tostring(e and e.x) .. ")")
  world.list = { a2 }
  local l3 = T.items()
  ok(l3[1] and l3[1].x == 80000, "the same item at the next look: as kept")
end
print(string.format("ALL %d PASS", pass))
