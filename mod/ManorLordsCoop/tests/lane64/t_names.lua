-- Desk test (lane 64, the lead's call on rel-0.2.8-int18: PER ANIMAL; design_repair.txt). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_names.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- A made-up town after sittings l64at1 to l64at5: two stables, two logging camps. The host's lists come as nh= / nw=
-- (names by slot; a home entry of a worker names its camp and slot) and its animal space cache as sc=. NAMES FOLLOW
-- BY NAME FIRST: a slot gets this copy's animal of the host's name (two slots trade, or a free one is put in); only
-- with none of that name does the occupant take it; a host worker's home slot is traded to the unit of his work slot
-- here (each one's Home following); the cache is the host's (0.6 s after a host line that came after this copy's own
-- last change of it, else after 2 s; at once before a fill).
local T = 500.0
os.clock = function() return T end
local logs, mod = {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.ty or 0 end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 200 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name then return v end end
  for i = 1, 200 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local liveRepair = assert(upvalue(mod.tick, "liveRepair"), "liveRepair not found")
local function logged(pat) for _, l in ipairs(logs) do if l:find(pat) then return l end end end
local function nlogged(pat) local n = 0; for _, l in ipairs(logs) do if l:find(pat) then n = n + 1 end end; return n end

local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local hof = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, residents = {} })
function hof:GetTotalLivestockCountOfType(role) local n = 0; for _, u in ipairs(self.residents) do if u.currentUnitRole == role and not u.dead then n = n + 1 end end; return n end
function hof:getTotalLivestockCount() local n = 0; for _, u in ipairs(self.residents) do if not u.dead then n = n + 1 end end; return n end
function hof:getSettledRegionCenter() return { X = 1000.0, Y = 2000.0, Z = 0.0 } end
-- a unit's name as the game has it: written as a string, read with ToString
local NAMEMT = { __index = function(t, k) if k == "DisplayName" then local v = rawget(t, "_nm"); return { ToString = function() return v end } end end,
                 __newindex = function(t, k, v) if k == "DisplayName" then rawset(t, "_nm", v) else rawset(t, k, v) end end }
local units = {}
local function unit(name, role)
  local u = obj({ currentRegion = hof, currentUnitRole = role, dead = false, realPos = { X = 0, Y = 0, Z = 0 }, Tasks = {}, _nm = name })
  setmetatable(u, NAMEMT)
  units[#units + 1] = u; hof.residents[#hof.residents + 1] = u
  return u
end
local function nameOf(u) return rawget(u, "_nm") end
local function remove(list, u) for i = #list, 1, -1 do if list[i] == u then table.remove(list, i) end end end
local blds = {}
local fills = {}
local function bld(key, ty)
  local b = obj({ animals = {}, oxen = {}, activeOxen = 0, key = key, ty = ty, animalSpaceCache = { stableCurrent = 0, stableMax = 0, pastureCurrent = 0, pastureMax = 0 } })
  local t, x, y = key:match("^(%d+)@(%-?%d+),(%-?%d+)$")
  b.getRegion = function() return hof end
  b.IsConstructed = function() return true end
  b.K2_GetActorLocation = function() return { X = tonumber(x) * 10.0, Y = tonumber(y) * 10.0, Z = 0.0 } end
  b.spawnAnimal = function(self, role) local u = unit("New", role); self.animals[#self.animals + 1] = u; u.Home = self; return u end
  b.changeActiveLivestockWorkers = function(self, n)
    fills[#fills + 1] = { b = self, n = n, sc = {} }
    for _, c in ipairs(blds) do fills[#fills].sc[c.key] = c.animalSpaceCache.stableCurrent end   -- the caches the game's fill would see
    self.activeOxen = self.activeOxen + n
    if n > 0 then
      while #self.oxen < self.activeOxen do
        local free; for _, u in ipairs(units) do if not u.dead and u.currentUnitRole == 12 and u.animalAssignedTo == nil then free = u; break end end
        if not free then break end
        self.oxen[#self.oxen + 1] = free; free.animalAssignedTo = self
      end
    end
  end
  blds[#blds + 1] = b
  return b
end
local eng = obj({ regions = { hof }, unitArr = units })
function eng:destroyUnit(u) u.dead = true; remove(hof.residents, u); for _, b in ipairs(blds) do remove(b.animals, u); remove(b.oxen, u) end end
function eng:SpawnLivestock(role, pos, r) return unit("Made", role) end
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = eng }
local A, B, W, C
local function setup()
  for i = #units, 1, -1 do units[i] = nil end
  for i = #hof.residents, 1, -1 do hof.residents[i] = nil end
  for i = #blds, 1, -1 do blds[i] = nil end
  for i = #fills, 1, -1 do fills[i] = nil end
  A, B, W, C = bld("97@9436,-7548", 97), bld("97@9419,-7432", 97), bld("4@9000,-7919", 4), bld("4@8742,-7993", 4)
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.livestock = true; F.on.repair = nil; F.on.repairNames = nil; F.on.rivals = false
  F.idx = { list = {} }; for _, b in ipairs(blds) do F.idx.list[#F.idx.list + 1] = { k = b.key, b = b, t = b.ty } end
  F.made = {}; F.liveSince = {}; F.liveFull = {}; F.liveSeen = {}; F.liveHold = {}; F.holdR = {}; F.stats = F.stats or {}
  F.repSince = {}; F.repT = {}; F.repN = {}; F.repBad = {}; F.repSaid = {}; F.t = F.t or {}; F.t.repair = -1e9; F.liveNames = {}; F.liveClaim = {}
  F.host = { b = {}, a = {}, m = {} }
  logs = {}
end
-- the host's building: its kinds (ak / ok), its names by slot (nh / nw) and its cache (sc), as a friend parses them
local function host(b, ak, ok, nh, nw, sc)
  local H = { v = {}, g = {}, akK = F.kindsParse(ak), okK = F.kindsParse(ok), akT = T, okT = T }
  if nh then H.nh = F.namesParse(nh) end
  if nw then H.nw = F.namesParse(nw) end
  if sc then local t = {}; for v in sc:gmatch("%d+") do t[#t + 1] = tonumber(v) end; H.sc = t; H.scT = T end
  F.host.b[b.key] = H
end
local function put(b, field, u) b[field][#b[field] + 1] = u; if field == "animals" then u.Home = b else u.animalAssignedTo = b end end
local function names(b, field) local t = {}; for _, u in ipairs(b[field]) do t[#t + 1] = nameOf(u) end; return table.concat(t, ",") end
local function passes(n, dt) for _ = 1, n do T = T + (dt or 0.3); liveRepair(S, T) end end

-- 1. the line's text: names with any byte, a worker's camp and slot
setup()
local j1 = unit("J\195\182rg", 12); local j2 = unit("Hans Peter", 12); local j3 = unit("Clas", 12)
put(A, "animals", j1); put(A, "animals", j2); put(A, "animals", j3); put(W, "oxen", j2)
local txt = F.namesText(A, "animals"); local back = F.namesParse(txt)
check(txt:find(",", 1, true) == nil and txt:find(" ", 1, true) == nil and #back == 3 and back[1].n == "J\195\182rg" and back[2].n == "Hans Peter" and back[2].w == "4@9000,-7919" and back[2].ws == 1
  and back[3].n == "Clas" and back[3].w == nil and back[1].k == 12, "the names line: any byte of a name kept, no ',' or ' ' on the line, a worker's camp and slot: " .. txt)
check(F.namesText(B, "animals") == "-" and #F.namesParse("-") == 0, "an empty list is '-'")

-- 2. l64at3's pre-click state: the host's Wilhelm lives in A and works W; here A and W hold Clas (the friend's own),
--    and B holds Hanns and a second Clas (the stand-in made for Wilhelm): the names follow the slots
setup()
local clasW = unit("Clas", 12); local hanns = unit("Hanns", 12); local clas2 = unit("Clas", 12)
put(A, "animals", clasW); put(W, "oxen", clasW); W.activeOxen = 1; put(B, "animals", hanns); put(B, "animals", clas2); C.activeOxen = 1
F.made[1] = { u = clas2, role = 12, k = "hof", r = hof, lost = "Wilhelm" }
A.animalSpaceCache.stableCurrent, A.animalSpaceCache.stableMax = 6, 2; B.animalSpaceCache.stableCurrent, B.animalSpaceCache.stableMax = 2, 2
F.host.a.hof = { [12] = 3 }
host(A, "12.1", "0", "Wilhelm~12~4@9000_-7919#1", "-", "2.2.0.0"); host(B, "12.2", "0", "Hanns~12.Clas~12", "-", "2.2.0.0")
host(W, "0", "12.1", "-", "Wilhelm~12"); host(C, "0", "0", "-", "-")
local aBefore, bBefore, wBefore = A.animals[1], B.animals[2], W.oxen[1]
passes(1, 0.3)
check(nameOf(clasW) == "Clas" and A.animalSpaceCache.stableCurrent == 6, "a difference is waited out first (0.3 s: nothing yet)")
passes(3, 0.3)
check(nameOf(clasW) == "Wilhelm" and nameOf(hanns) == "Hanns" and nameOf(clas2) == "Clas", "the occupant of the host Wilhelm's slots takes his name; the others keep theirs")
check(A.animals[1] == aBefore and B.animals[2] == bBefore and W.oxen[1] == wBefore and #A.animals == 1 and #B.animals == 2 and #W.oxen == 1 and clasW.Home == A and clas2.Home == B,
  "no list, Home or workplace written: the same units in the same slots")
check(A.animalSpaceCache.stableCurrent == 6, "the host's line (2/2) is older than this copy's value (6/2, first seen after it): not written within 1.2 s")
passes(4, 0.3)
check(A.animalSpaceCache.stableCurrent == 2 and A.animalSpaceCache.stableMax == 2 and logged("its animal space cache 6/2/0/0 here, 2/2/0/0 on the host: written") ~= nil, "the stable's cache is the host's (6 -> 2) after 2 s, logged")
check(F.made[1].lost == nil, "the stand-in made for Wilhelm loses that lost name: another unit carries the name now")
check(logged("repair: hof names: 4@9000,%-7919 work slot 1: 'Clas' takes the host's name 'Wilhelm'") ~= nil, "the rename logged with the slot")
local nLogs = #logs; passes(6, 0.3)
check(#logs == nLogs, "the next passes have nothing to do")

-- 3. a host worker's home slot held here by another unit: the two home slots trade, each one's Home following
setup()
local h3 = unit("Hanns", 12); local c3 = unit("Clas", 12)
put(A, "animals", c3); put(B, "animals", h3); put(C, "oxen", h3); C.activeOxen = 1
F.host.a.hof = { [12] = 2 }
host(A, "12.1", "0", "Hanns~12~4@8742_-7993#1", "-", "2.2.0.0"); host(B, "12.1", "0", "Clas~12", "-", "2.2.0.0")
host(W, "0", "0", "-", "-"); host(C, "0", "12.1", "-", "Hanns~12")
A.animalSpaceCache.stableCurrent, A.animalSpaceCache.stableMax = 2, 2; B.animalSpaceCache.stableCurrent, B.animalSpaceCache.stableMax = 2, 2
passes(4, 0.3)
check(A.animals[1] == h3 and B.animals[1] == c3 and h3.Home == A and c3.Home == B and C.oxen[1] == h3 and h3.animalAssignedTo == C,
  "the worker's home slot traded: Hanns (the camp's ox) lives in A, Clas in B, each Home following, the work slot untouched")
check(nameOf(h3) == "Hanns" and nameOf(c3) == "Clas" and logged("traded their animals") ~= nil, "names as the host's, the trade logged")

-- 4. another kind in a slot (a horse where the host has an ox): the building is left to the count steps
setup()
local horse = unit("Jobst", 15); local o4 = unit("Ott", 12)
put(A, "animals", horse); put(B, "animals", o4)
F.host.a.hof = { [12] = 1, [15] = 1 }
host(A, "15.1", "0", "Wilhelm~12", "-"); host(B, "12.1", "0", "Hanns~12", "-")
passes(4, 0.3)
check(nameOf(horse) == "Jobst" and nameOf(o4) == "Hanns", "a slot of another kind: that building left (the horse keeps his name), the other renamed")

-- 5. the town's count of the kind differs (a make is waited out): no rename
setup()
local o5 = unit("Ott", 12)
put(B, "animals", o5)
F.host.a.hof = { [12] = 2 }
host(B, "12.1", "0", "Hanns~12", "-"); host(A, "0", "0", "-", "-")
passes(4, 0.3)
check(nameOf(o5) == "Ott", "the town's count differs from the host's: no rename")

-- 6. the cache: a building whose host lines had no sc= is 0/0/0/0 once a whole line of it came; written after 2 s (no
--    host line came after the difference began)
setup()
local o6 = unit("Ott", 12); put(B, "animals", o6)
B.animalSpaceCache.stableCurrent = 3
F.host.a.hof = { [12] = 1 }
host(B, "12.1", "0", "Ott~12", "-")
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 3, "no sc= in lines of changes only (the first after a join or a load): nothing written")
F.host.b[B.key].full = true
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 3, "a cache difference with no host line since it began is waited out (1.2 s)")
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 0, "after a whole line without sc=: 0/0/0/0, written after 2 s")
-- 6b. l64pin30: this copy's own game changed the cache (its player's demolish re-housed an animal here) after the
--     host's last line; the host's new line, a second later, says the same. Written meanwhile after 0.6 s, the host's
--     old value (1/2) went over this copy's right 2/2 and came back 1.1 s later. Now: an older host line waits 2 s; a
--     host line that came after this copy's own change is taken after 0.6 s (as before).
setup()
local o6b = unit("Ott", 12); put(B, "animals", o6b)
B.animalSpaceCache.stableCurrent, B.animalSpaceCache.stableMax = 1, 2
F.host.a.hof = { [12] = 1 }
host(B, "12.1", "0", "Ott~12", "-", "1.2.0.0")
passes(2, 0.3)
B.animalSpaceCache.stableCurrent = 2                                   -- (this copy's own game: 1/2 -> 2/2)
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 2 and logged("its animal space cache") == nil, "the host's line is older than this copy's own change: its value (1/2) is not written within 1.2 s")
host(B, "12.1", "0", "Ott~12", "-", "2.2.0.0")                         -- (the host's new line, after its own pass)
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 2 and logged("its animal space cache") == nil, "the host's new line says 2/2: nothing written")
host(B, "12.1", "0", "Ott~12", "-", "1.2.0.0")                         -- (later the host's 1/2, after this copy's change)
passes(4, 0.3)
check(B.animalSpaceCache.stableCurrent == 1 and logged("its animal space cache 2/2/0/0 here, 1/2/0/0 on the host: written") ~= nil, "a host line after this copy's own change: its value is written within 1.2 s (not 2 s)")

-- 7. before this copy's own fill the cache is written at once (the fill re-houses by it)
setup()
local o7a = unit("Hanns", 12); local o7b = unit("Clas", 12)
put(A, "animals", o7a); put(B, "animals", o7b); W.activeOxen = 1
A.animalSpaceCache.stableCurrent, A.animalSpaceCache.stableMax = 6, 2
F.host.a.hof = { [12] = 2 }
host(A, "12.1", "0", "Hanns~12~4@9000_-7919#1", "-", "1.2.0.0"); host(B, "12.1", "0", "Clas~12", "-", "1.2.0.0")
host(W, "0", "12.1", "-", "Hanns~12")
F.repSince[A.key .. ":sc"] = T      -- (just seen: not written by the waiting rule before the fill)
passes(3, 0.25)
check(#fills >= 1 and fills[#fills].n == 1 and fills[1].sc[A.key] == 1, "the camp short: its fill ran with the host's cache already written (A: 6 -> 1 before the toggle)")

-- 8. the switch: nothing renamed, no cache written
setup()
local o8 = unit("Ott", 12); put(B, "animals", o8); B.animalSpaceCache.stableCurrent = 5
F.on.repairNames = false
F.host.a.hof = { [12] = 1 }
host(B, "12.1", "0", "Hanns~12", "-", "1.2.0.0")
passes(6, 0.3)
check(nameOf(o8) == "Ott" and B.animalSpaceCache.stableCurrent == 5, "Coop.facts.on.repairNames = false: no rename, no cache written")

-- 9. l64rr5's click: this copy's fill gave the camps each other's oxen (here 4@9000 holds Clas where the host has
--    Hanns, 4@8742 holds Hanns where the host has Clas): the two work slots trade, the names stay with the oxen
setup()
local w9 = unit("Wilhelm", 12); local h9 = unit("Hanns", 12); local c9 = unit("Clas", 12)
put(A, "animals", w9); put(B, "animals", h9); put(B, "animals", c9)
put(W, "oxen", w9); put(W, "oxen", c9); put(C, "oxen", h9); W.activeOxen = 2; C.activeOxen = 1
A.animalSpaceCache.stableCurrent, A.animalSpaceCache.stableMax = 2, 2; B.animalSpaceCache.stableCurrent, B.animalSpaceCache.stableMax = 2, 2
F.host.a.hof = { [12] = 3 }
host(A, "12.1", "0", "Wilhelm~12~4@9000_-7919#1", "-", "2.2.0.0"); host(B, "12.2", "0", "Hanns~12~4@9000_-7919#2.Clas~12~4@8742_-7993#1", "-", "2.2.0.0")
host(W, "0", "12.2", "-", "Wilhelm~12.Hanns~12"); host(C, "0", "12.1", "-", "Clas~12")
passes(4, 0.3)
check(W.oxen[1] == w9 and W.oxen[2] == h9 and C.oxen[1] == c9 and h9.animalAssignedTo == W and c9.animalAssignedTo == C,
  "the fill that differed: the two work slots traded across the camps, each one's animalAssignedTo following")
check(nameOf(h9) == "Hanns" and nameOf(c9) == "Clas" and nameOf(w9) == "Wilhelm" and logged("traded their oxen") ~= nil and logged("takes the host's name") == nil,
  "no ox renamed: each keeps its name (the one that stood near the host's of its name)")
check(B.animals[1] == h9 and B.animals[2] == c9 and h9.Home == B and c9.Home == B, "the homes as the host's (nothing to trade there)")

-- 10. the host's worker of a name that is free here: it is put into the work slot, the occupant let go
setup()
local h10 = unit("Hanns", 12); local c10 = unit("Clas", 12)
put(B, "animals", h10); put(B, "animals", c10); put(W, "oxen", c10); W.activeOxen = 1
F.host.a.hof = { [12] = 2 }
host(B, "12.2", "0", "Hanns~12~4@9000_-7919#1.Clas~12", "-"); host(W, "0", "12.1", "-", "Hanns~12"); host(A, "0", "0", "-", "-")
passes(4, 0.3)
check(W.oxen[1] == h10 and #W.oxen == 1 and h10.animalAssignedTo == W and c10.animalAssignedTo == nil and nameOf(h10) == "Hanns" and nameOf(c10) == "Clas",
  "the host's Hanns works, ours was free: he is put into the work slot, Clas let go, no name changed")

-- 11. free animals of two plots in each other's homes: the home slots trade by name (Home following), no rename
setup()
local P1, P2 = bld("3@9288,-7930", 3), bld("3@9374,-7905", 3)
F.idx.list[#F.idx.list + 1] = { k = P1.key, b = P1, t = 3 }; F.idx.list[#F.idx.list + 1] = { k = P2.key, b = P2, t = 3 }
local s11 = unit("Sibilla", 9); local a11 = unit("Anna", 9); local c11 = unit("Clara", 9)
put(P1, "animals", c11); put(P1, "animals", a11); put(P2, "animals", s11)
F.host.a.hof = { [9] = 3 }
host(P1, "9.2", "0", "Sibilla~9.Anna~9", "-"); host(P2, "9.1", "0", "Clara~9", "-")
passes(4, 0.3)
check(P1.animals[1] == s11 and P1.animals[2] == a11 and P2.animals[1] == c11 and s11.Home == P1 and c11.Home == P2 and nameOf(s11) == "Sibilla" and nameOf(c11) == "Clara",
  "two hens in each other's plots: their home slots traded by name, each one's Home following, no rename")

-- 12. an ox in no building's list (l64pin29's end check: zwei's Cristoff on the host, Clas here): it takes the host's
--     name; the host's text of such animals, and its parse
setup()
local h12 = unit("Hanns", 12); put(B, "animals", h12)
local x12 = unit("Clas", 12); x12.realPos = { X = 1100, Y = 2000, Z = 0 }
local txt12 = F.homelessText({ { k = 12, n = "Cristoff", x = 1000, y = 2000 }, { k = 9, n = "Anna Maria", x = 5240, y = -760 } })
local back12 = F.homelessParse(txt12)
check(txt12 == "12:Cristoff:1000,2000;9:Anna%20Maria:5000,-1000" and #back12 == 2 and back12[2].n == "Anna Maria" and back12[2].x == 5000, "the text of the animals in no list: kind, name (any byte), place in 5 m steps: " .. txt12)
F.host.a.hof = { [12] = 2 }
host(B, "12.1", "0", "Hanns~12", "-")
F.host.n = { hof = F.homelessParse("12:Cristoff:1000,2000") }; F.tNH = {}
local here12 = F.homelessOf(S, hof)
check(#here12 == 1 and here12[1].u == x12, "this copy's ox in no list is found (Hanns, in a stable, is not)")
passes(6, 0.3)
check(nameOf(x12) == "Cristoff" and nameOf(h12) == "Hanns" and logged("in no list: 'Clas' takes the host's name 'Cristoff'") ~= nil, "the ox in no list takes the host's name (logged)")

-- 13. two in no list: the one of the host's name keeps it, the other takes the other name
setup()
local h13 = unit("Hanns", 12); put(B, "animals", h13)
local a13 = unit("Cristoff", 12); a13.realPos = { X = 9000, Y = 2000, Z = 0 }
local b13 = unit("Clas", 12); b13.realPos = { X = 1000, Y = 2000, Z = 0 }
F.host.a.hof = { [12] = 3 }
host(B, "12.1", "0", "Hanns~12", "-")
F.host.n = { hof = F.homelessParse("12:Cristoff:1000,2000;12:Ott:9000,2000") }; F.tNH = {}
passes(8, 0.3)
check(nameOf(a13) == "Cristoff" and nameOf(b13) == "Ott", "the one of the host's name keeps it (though it stands at the other's place); the other takes the name left")

-- 15. a rename changes the names the lost-name rule keeps (l64rr10: after 'Cuntz' took the host's name 'Herman', the
--     next stand-in was made "for Cuntz, gone here")
setup()
local c15 = unit("Cuntz", 12); put(B, "animals", c15)
F.host.a.hof = { [12] = 1 }
host(B, "12.1", "0", "Herman~12", "-")
F.liveNames = { ["hof:12"] = { Cuntz = 1 } }
passes(4, 0.3)
check(nameOf(c15) == "Herman" and F.liveNames["hof:12"].Herman == 1 and F.liveNames["hof:12"].Cuntz == nil, "the kept names of the town and kind follow the rename (Cuntz out, Herman in)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
