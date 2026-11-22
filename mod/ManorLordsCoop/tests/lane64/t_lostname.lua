-- Desk test (lane 64, the oxen of lane 82's l82r): a stand-in of the facts module carries the name of the animal this
-- copy lost. Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_lostname.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- Sitting l64ox1 (the game): the friend's copy lost Eberhart first; the facts module made a stand-in 0.5 s after (it got
-- a new name, Nickel, and a home of its own at once); at the host's word for Eberhart the friend took an ox the host
-- still had. Here: the town's names of the kind are kept at each look with the count equal to the host's; the stand-in
-- made for a lower count carries the name that went (each name to one stand-in); none without a look of before; the
-- switch Coop.facts.on.liveLostName = false.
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
  for i = 1, 200 do
    local n, v = debug.getupvalue(fn, i)
    if not n then break end
    if n == name then return v end
  end
  for i = 1, 200 do
    local n, v = debug.getupvalue(fn, i)
    if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local liveApply = assert(upvalue(mod.tick, "liveApply"), "liveApply not found")
local function logged(pat) for _, l in ipairs(logs) do if l:find(pat) then return l end end end

local nextAddr = 0x30000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local units = {}
local function region(tag, owner)
  local r = obj({ ownerPawn = owner, regionUniqueTag = { ToString = function() return tag end }, residents = {} })
  function r:GetTotalLivestockCountOfType(role) local n = 0; for _, u in ipairs(self.residents) do if u.currentUnitRole == role and not u.dead then n = n + 1 end end; return n end
  function r:getTotalLivestockCount() local n = 0; for _, u in ipairs(self.residents) do if not u.dead then n = n + 1 end end; return n end
  function r:getSettledRegionCenter() return { X = 1000.0, Y = 2000.0, Z = 0.0 } end
  return r
end
local hof = region("hof", lord)
local fresh = { "Nickel", "Ulrich", "Lorenz" }
local function ox(name)
  local u = obj({ currentRegion = hof, currentUnitRole = 12, dead = false, realPos = { X = 0, Y = 0, Z = 0 }, Tasks = {},
                  DisplayName = { ToString = function() return name end } })
  units[#units + 1] = u; hof.residents[#hof.residents + 1] = u
  return u
end
local function gone(u) u.dead = true; for i = #hof.residents, 1, -1 do if hof.residents[i] == u then table.remove(hof.residents, i) end end end
local eng = obj({ regions = { hof }, unitArr = units })
function eng:SpawnLivestock(role, pos, r) return ox(table.remove(fresh, 1) or "Fritz") end
function eng:destroyUnit(u) gone(u) end
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = eng }
local oxen = {}
local function setup()
  for i = #units, 1, -1 do units[i] = nil end
  for i = #hof.residents, 1, -1 do hof.residents[i] = nil end
  fresh = { "Nickel", "Ulrich", "Lorenz" }
  oxen = { ox("Wilhelm"), ox("Eberhart"), ox("Hanns"), ox("Clas") }
  F.S = S; F.world = 1; F.me = lord.GetAddress(); F.exact = true; F.on.livestock = true; F.on.liveFastMake = true
  F.host = { b = {}, a = { hof = { [12] = 4 } }, m = {} }
  F.made = {}; F.liveSince = {}; F.liveFull = {}; F.liveSeen = {}; F.liveHold = {}; F.holdR = {}; F.stats = F.stats or {}
  F.liveNames = {}; F.liveClaim = {}; logs = {}
end
local function looks(n) for _ = 1, n do T = T + 0.5; liveApply(S, T) end end

-- 1. the look with the count equal keeps the names; this copy's own game takes Eberhart out; the stand-in carries his name
setup(); T = T + 40; liveApply(S, T)
local names = F.liveNames and F.liveNames["hof:12"]
check(names and names.Wilhelm == 1 and names.Eberhart == 1 and names.Hanns == 1 and names.Clas == 1, "the look with the count equal to the host's keeps the town's names of the kind (Wilhelm, Eberhart, Hanns, Clas)")
gone(oxen[2]); looks(4)
local m1 = F.made[1]
check(#F.made == 1 and m1 and m1.lost == "Eberhart", "this copy lost Eberhart first: the stand-in made for the count carries his name (" .. tostring(m1 and m1.lost) .. ")")
check(logged("one made %(for Eberhart, gone here and not yet on the host%)") ~= nil, "the log says for whom the stand-in was made")
check(F.liveNames["hof:12"] and F.liveNames["hof:12"].Nickel == 1 and F.liveNames["hof:12"].Eberhart == nil, "at the next look with the count equal the names are those of now (the stand-in's own name, Nickel)")
-- 2. two own losses before the make: each stand-in carries one of the two names
setup(); T = T + 40; liveApply(S, T)
gone(oxen[3]); gone(oxen[4]); looks(4)
local l2 = {}; for _, m in ipairs(F.made) do if m.lost then l2[#l2 + 1] = m.lost end end; table.sort(l2)
check(#F.made == 2 and #l2 == 2 and l2[1] == "Clas" and l2[2] == "Hanns", "two lost before the make (Hanns, Clas): two stand-ins, each with one of the names (" .. table.concat(l2, ",") .. ")")
-- 3. the host's count rose (an animal bought on the host): no name of this copy went, the stand-in carries none
setup(); T = T + 40; liveApply(S, T)
F.host.a.hof = { [12] = 5 }; looks(4)
check(#F.made == 1 and F.made[1].lost == nil, "the host's count rose (none went here): the stand-in carries no name")
-- 4. no look of before in this world (a new world): no name
setup(); F.liveNames = {}; gone(oxen[1]); T = T + 0.5; liveApply(S, T); looks(3)
check(#F.made == 1 and F.made[1].lost == nil, "no look with the count equal before the loss: the stand-in carries no name (the events module's rule of places and nearest then)")
-- 5. the switch
setup(); F.on.liveLostName = false; T = T + 40; liveApply(S, T); gone(oxen[2]); looks(4)
check(#F.made == 1 and F.made[1].lost == nil and (F.liveNames["hof:12"] == nil), "Coop.facts.on.liveLostName = false: no names kept, the stand-in carries none")
F.on.liveLostName = nil
-- 6. A KNOWN LIMIT (not changed): the kept names are read anew only at a look with the count equal. The host's word
--    takes Clas here (the count equal again, no look for up to 30 s), then this copy's own game takes Hanns: the names
--    of before still hold Clas, and the stand-in carries the alphabetically first missing name, Clas, not Hanns. At the
--    host's word for Hanns the events module then finds no stand-in made for him and falls back to both places, the
--    job key and the nearest. This case marks the limit; it flips when the names are read anew after such a word.
setup(); T = T + 40; liveApply(S, T)
gone(oxen[4]); F.host.a.hof = { [12] = 3 }; T = T + 0.5; liveApply(S, T)
gone(oxen[3]); looks(4)
local m6 = F.made[1]
check(#F.made == 1 and m6 and m6.lost == "Clas", "a known limit: a name the host's word took within 30 s of the last equal look is still kept; the stand-in for the next own loss (Hanns) carries Clas (" .. tostring(m6 and m6.lost) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then for _, l in ipairs(logs) do print("  log: " .. l) end end
os.exit(fail == 0 and 0 or 1)
