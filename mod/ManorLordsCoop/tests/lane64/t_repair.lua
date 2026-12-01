-- Desk test (lane 64, the lead's call of 2026-11-21: THE REPAIR RULE; design_repair.txt). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_repair.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- A made-up town after sittings l64rp1 and l64rp2: two stables, a logging camp, the livestock trading post; a building's
-- own spawnAnimal houses the new animal there; changeActiveLivestockWorkers(-1) then (+1) fills a workplace short of an
-- ox with one free ox. The host's lists by kind come as ak= / ok= items. l82r's state (the camp without its ox, a
-- stable one short, the stand-in housed elsewhere) must come back to the host's; nothing else is touched.
local T = 500.0
os.clock = function() return T end
local logs, mod = {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock,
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
local liveApply = assert(upvalue(mod.tick, "liveApply"), "liveApply not found")
local function logged(pat) for _, l in ipairs(logs) do if l:find(pat) then return l end end end

local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local hof = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, residents = {} })
function hof:GetTotalLivestockCountOfType(role) local n = 0; for _, u in ipairs(self.residents) do if u.currentUnitRole == role and not u.dead then n = n + 1 end end; return n end
function hof:getTotalLivestockCount() local n = 0; for _, u in ipairs(self.residents) do if not u.dead then n = n + 1 end end; return n end
function hof:getSettledRegionCenter() return { X = 1000.0, Y = 2000.0, Z = 0.0 } end
local units, made = {}, 0
local function unit(name, role)
  local u = obj({ currentRegion = hof, currentUnitRole = role, dead = false, realPos = { X = 0, Y = 0, Z = 0 }, Tasks = {}, DisplayName = { ToString = function(self) return self.v end, v = name } })
  units[#units + 1] = u; hof.residents[#hof.residents + 1] = u
  return u
end
local function remove(list, u) for i = #list, 1, -1 do if list[i] == u then table.remove(list, i) end end end
local blds = {}
local function bld(key)
  local b = obj({ animals = {}, oxen = {}, activeOxen = 0, key = key })
  b.getRegion = function() return hof end
  b.IsConstructed = function() return true end
  b.K2_GetActorLocation = function() return { X = 0.0, Y = 0.0, Z = 0.0 } end
  b.spawnAnimal = function(self, role) made = made + 1; local u = unit("New" .. made, role); self.animals[#self.animals + 1] = u; return u end
  b.changeActiveLivestockWorkers = function(self, n)
    if n < 0 then local u = self.oxen[#self.oxen]; if u and #self.oxen >= self.activeOxen then remove(self.oxen, u); u.animalAssignedTo = nil end; self.activeOxen = self.activeOxen + n
    else
      self.activeOxen = self.activeOxen + n
      while #self.oxen < self.activeOxen do                      -- the game: free oxen of the town (no workplace), in its list's order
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
function eng:SpawnLivestock(role, pos, r) return unit("Made" .. #units, role) end
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = eng }
local A, B, W, P
local function setup()
  for i = #units, 1, -1 do units[i] = nil end
  for i = #hof.residents, 1, -1 do hof.residents[i] = nil end
  for i = #blds, 1, -1 do blds[i] = nil end
  A, B, W, P = bld("97@9436,-7548"), bld("97@9419,-7432"), bld("4@8742,-7993"), bld("79@10163,-7764")
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.livestock = true; F.on.repair = nil; F.on.rivals = false
  F.idx = { list = {} }; for _, b in ipairs(blds) do F.idx.list[#F.idx.list + 1] = { k = b.key, b = b } end
  F.made = {}; F.liveSince = {}; F.liveFull = {}; F.liveSeen = {}; F.liveHold = {}; F.holdR = {}; F.stats = F.stats or {}
  F.repSince = {}; F.repT = {}; F.repN = {}; F.repBad = {}; F.repSaid = {}; F.t = F.t or {}; F.t.repair = -1e9; F.liveNames = {}; F.liveClaim = {}
  F.host = { b = {}, a = {}, m = {} }
  logs = {}
end
local function host(key, ak, ok) F.host.b[key] = { v = {}, g = {}, akK = F.kindsParse(ak), okK = F.kindsParse(ok), akT = T, okT = T } end
local function count(b, field, role) local n = 0; for _, u in ipairs(b[field]) do if u.currentUnitRole == role and not u.dead then n = n + 1 end end; return n end
local function passes(n) for _ = 1, n do T = T + 0.6; liveRepair(S, T) end end

-- 1. l82r's state: the host's camp works Eberhart, housed with Wilhelm in stable A; here the camp lost its ox (active 1,
--    list empty), A holds Wilhelm only, and the stand-in Herman is housed in the trading post P (beside the horse)
setup()
local wil = unit("Wilhelm", 12); A.animals[1] = wil
local herman = unit("Herman", 12); P.animals[1] = herman; F.made[1] = { u = herman, role = 12, k = "hof", r = hof, lost = "Eberhart" }
local jobst = unit("Jobst", 15); P.animals[2] = jobst
W.activeOxen = 1
F.host.a.hof = { [12] = 2, [15] = 1 }
host(A.key, "12.2", "0"); host(W.key, "0", "12.1"); host(P.key, "15.1", "0"); host(B.key, "0", "0")
passes(4)
check(count(A, "animals", 12) == 2 and count(P, "animals", 12) == 0 and count(P, "animals", 15) == 1, "l82r's state: stable A holds 2 oxen again, the trading post none (the stand-in made anew in A by its own spawnAnimal, the one in P taken out)")
check(count(W, "oxen", 12) == 1 and W.activeOxen == 1, "... and the camp works one ox again, its active oxen 1 (filled by the game's own fill)")
local dn = F.made[1] and F.made[1].u and F.made[1].u.DisplayName; local dnm = type(dn) == "string" and dn or (type(dn) == "table" and dn.v)   -- (the game takes a string for the name)
check(herman.dead and F.made[1].u ~= herman and dnm == "Herman" and F.made[1].lost == "Eberhart", "the new ox has the stand-in's name and its record (the lost name Eberhart), the old one is gone")
check(not wil.dead and not jobst.dead and count(P, "animals", 15) == 1, "Wilhelm and the horse stay (which free ox the camp takes is the game's choice)")
check(logged("repair: hof kind 12: 97@9436,%-7548 held 1 here, 2 on the host") ~= nil and logged("repair: hof kind 12: the workplace 4@8742,%-7993 held 0 here, 1 on the host") ~= nil, "both repairs logged with the building, the kind and the counts")
-- 2. nothing differs: nothing is done
setup()
local o1 = unit("Hanns", 12); B.animals[1] = o1
F.host.a.hof = { [12] = 1 }; host(B.key, "12.1", "0"); host(A.key, "0", "0")
passes(4)
check(made == made and not o1.dead and #logs == 0, "the lists equal the host's: nothing is done")
-- 3. a home short with no surplus elsewhere (the host's ox in A, this copy's ox in no list): left, said once
setup()
local free = unit("Clas", 12)
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); host(B.key, "0", "0")
passes(6)
check(not free.dead and count(A, "animals", 12) == 0 and logged("no building holds more here than on the host: left %(one way only%)") ~= nil, "a home short, the surplus in no list: left and said (one way only)")
-- 4. the surplus works: left
setup()
local worker = unit("Albrecht", 12); B.animals[1] = worker; W.oxen[1] = worker; worker.animalAssignedTo = W; W.activeOxen = 1
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); host(B.key, "0", "0"); host(W.key, "0", "12.1")
passes(4)
check(not worker.dead and count(A, "animals", 12) == 0 and logged("works or is led: left") ~= nil, "the only surplus is a worker: it is not taken (left and said)")
-- 5. the count differs (a make is waited out): no repair
setup()
local h1 = unit("Hanns", 12); B.animals[1] = h1
F.host.a.hof = { [12] = 2 }; host(A.key, "12.1", "0"); host(B.key, "12.1", "0")
F.liveSince["hof:12"] = T
passes(4)
check(not h1.dead and count(A, "animals", 12) == 0 and count(B, "animals", 12) == 1, "the town's count differs (2 on the host, 1 here): the count's own step first, no repair")
-- 6. a building this copy repaired a moment ago (2 s): no repair yet
setup()
local s1 = unit("Linhart", 12); P.animals[1] = s1
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); host(P.key, "0", "0")
F.repT[A.key] = T + 100
passes(4)
check(not s1.dead and count(A, "animals", 12) == 0, "a building this copy repaired a moment ago: left 2 s (the time for a host line to come)")
-- 7. three repairs of one building in a minute: then left
setup()
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); host(P.key, "0", "0")
for i = 1, 4 do
  local sx = unit("S" .. i, 12); P.animals[#P.animals + 1] = sx
  for _, u in ipairs(A.animals) do u.dead = true end; A.animals = {}
  F.host.b[A.key].akT = T + 0.1; F.host.b[P.key].akT = T + 0.1
  passes(5)
end
check(logged("repaired three times in a minute: left alone") ~= nil, "a home repaired three times in a minute is left alone and said")
-- 8. the switch
setup()
local s8 = unit("Niclas", 12); P.animals[1] = s8
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); host(P.key, "0", "0")
F.on.repair = false; passes(4); F.on.repair = nil
check(not s8.dead and count(A, "animals", 12) == 0, "Coop.facts.on.repair = false: nothing is done")
-- 9. the make lands in the right place: a missing ox of the host's stable A is made by A's own spawnAnimal
setup()
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0")
F.on.liveFastMake = true; F.cfg.liveMakeSettle = 0.5
for _ = 1, 4 do T = T + 0.5; liveApply(S, T) end
check(#F.made == 1 and count(A, "animals", 12) == 1, "a missing animal is made in the building that holds fewer of its kind here than on the host (its own spawnAnimal), not at a place")
-- 10. a building of the host that never sent its lists holds none: this copy's ox there is a surplus
setup()
local s10 = unit("Lorenz", 12); P.animals[1] = s10
F.host.a.hof = { [12] = 1 }; host(A.key, "12.1", "0"); F.host.b[P.key] = { v = {}, g = {} }
passes(4)
check(s10.dead and count(A, "animals", 12) == 1 and count(P, "animals", 12) == 0, "a host building that never sent its lists holds none: the ox there here is made anew in the short stable")
-- 11. l64rr2's arm BEFORE: this copy's camp holds an ox the host's camp lost (the host's game leaves it short), its
--     stable one over, the other stable one short: the worker made anew in the short stable, the camp's list as the host's
setup()
local nic = unit("Niclas", 12); A.animals[1] = nic
local mic = unit("Michel", 12); A.animals[2] = mic; W.oxen[1] = mic; mic.animalAssignedTo = W; W.activeOxen = 1; F.made[1] = { u = mic, role = 12, k = "hof", r = hof }
local han = unit("Hanns", 12); B.animals[1] = han
F.host.a.hof = { [12] = 3 }; host(A.key, "12.1", "0"); host(B.key, "12.2", "0"); host(W.key, "0", "0")
passes(6)
check(mic.dead and count(W, "oxen", 12) == 0 and W.activeOxen == 1 and count(A, "animals", 12) == 1 and count(B, "animals", 12) == 2, "a camp with an ox the host's lost: its worker made anew in the short stable, the camp empty as the host's, its active oxen kept")
check(F.made[1].u ~= mic and logged("its worker .Michel. %(a stand%-in%) made anew in ") ~= nil, "the stand-in's record goes with it, and the log says so (here its own stable: the home step had filled the other first)")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then for _, l in ipairs(logs) do print("  log: " .. l) end end
os.exit(fail == 0 and 0 or 1)
