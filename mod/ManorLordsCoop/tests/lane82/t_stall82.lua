-- Desk test: a rival's stall made on a friend is a whole stall (lane 82, 2026-11-21; coop_x_people.lua A STALL MADE
-- HERE). Run from the repository root:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_stall82.lua mod/ManorLordsCoop/Scripts/coop_x_people.lua
-- Session l82o and runs st82a/st82b: a stall the rule made had no family (-1) and its marketplace place stayed free.
local module
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local logs = {}
_G.Coop = {
  people = { on = { grow = false, families = false, members = false } },
  register = function(_, m) module = m end,
  api = { valid = function(o) return o ~= nil and o.alive == true end, un = function(o) return o end, log = function(f, ...) logs[#logs + 1] = string.format(f, ...) end, send = function() end },
  events = { hostO = { zwei = "A2" } },
}
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
assert(loadfile(ARG1))()
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendRival = assert(upvalue(module.tick, "friendRival"), "friendRival not found")
local parseEntry = assert(upvalue(friendRival, "parseEntry") or upvalue(module.onMessage, "parseEntry"), "parseEntry not found")
local P = Coop.people
-- the game, as far as the rule reads it: a region's families (index from 0 = list place - 1), a stall's owner is the
-- family whose familyStall it is, a marketplace's free places (a list with # and Empty, as UE4SS gives it)
local function list(t) return setmetatable({ Empty = function(self) for i = #self, 1, -1 do self[i] = nil end end }, { __index = function(_, k) return t[k] end, __len = function() return #t end }) end
local function tlist(items)
  local a = { Empty = function(self) for i = #self, 1, -1 do rawset(self, i, nil) end end }
  for i, v in ipairs(items) do a[i] = v end
  return a
end
local fams = {}; for i = 1, 23 do fams[i] = {} end
local region = { alive = true, regionUniqueTag = { ToString = function() return "zwei" end }, workerFamilies = fams }
local function tr(x, y) return { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = x, Y = y, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } } end
local mk = { alive = true }
local nextAddr = 1000
local function stall(x, y, t)
  nextAddr = nextAddr + 1; local ad = nextAddr
  local b = { alive = true, Region = region, GetAddress = function() return ad end }
  b.t = t or 93
  b.getRegion = function() return region end
  b.areaMasterBld = mk
  b.K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end
  b.getStallOwnerFamilyID = function() for i, F in ipairs(fams) do if F.familyStall == b then return i - 1 end end; return -1 end
  return b
end
local function e(t, pos, b, sf) return { key = t .. "@" .. pos, pos = pos, t = t, fn = 3, u = {}, us = "", b = b or { alive = true, Region = region }, sf = sf } end
local function jobs() local t = {}; for _, j in ipairs(P.jobs) do t[#t + 1] = j.kind .. " " .. j.key end; table.sort(t); return table.concat(t, ", ") end
local function reset() P.jobs = {}; P.queued = {}; P.since = {}; P.tries = {}; P.said = {}; P.stallHad = {}; P.stallMiss = {}; P.stallOnly = {}; P.stallCleared = {}; P.stallFam = {}; P.stallPlaceT = {}; P.stallGiveLogs = {}; P.stallGame = {}; P.ownTry = {}; P.heldMk = {}; P.pGame = {}; P.pMis = {}; P.pPlace = {}; P.stats = {}
  P.on.rivalRemove = true; P.on.rivalMake = true; P.on.rivalUpgrade = true; P.on.stallFamily = nil; logs = {}; for i = 1, 23 do fams[i] = {} end end

-- the host's entry: the stall's family as a 9th field; an entry without it reads as before
local a = parseEntry("91,92490.00,74030.00,0.00,90.0,3,1,-,10")
check(a and a.sf == 10 and a.key == "91@9249,7403" and a.c == 1, "a stall's entry with its family: read (family " .. tostring(a and a.sf) .. ")")
local b0 = parseEntry("91,92490.00,74030.00,0.00,90.0,3,1,-")
check(b0 and b0.sf == nil and b0.key == "91@9249,7403", "an entry without it: read as before (no family)")
local c0 = parseEntry("18,90000.00,70000.00,0.00,0.0,5,1,101.102")
check(c0 and c0.sf == nil and #c0.u == 2, "a house's entry with its upgrades: unchanged")

-- st82b: this copy's stall at the host's place, of the host's type, with no family: the host's family is given it and
-- the free place at its spot is taken out of the marketplace's list; the other free places stay
reset()
local s93 = stall(92930, 74760)
mk.freeStallTransforms = tlist({ tr(91000, 74000), tr(92930, 74760), tr(93500, 74900) })
P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }
local per = { A2 = { e(93, "9293,7476", s93) } }
friendRival(nil, 100.0, per)
check(fams[11].familyStall == s93 and s93.getStallOwnerFamilyID() == 10, "an ownerless stall: the host's family (10 = the 11th of the list) has it now")
check(#mk.freeStallTransforms == 2 and mk.freeStallTransforms[1].Translation.X == 91000 and mk.freeStallTransforms[2].Translation.X == 93500, "its marketplace place taken (3 -> 2), the other places kept in order")
local gl = 0; for _, l in ipairs(logs) do if l:find(": given (family 10 now 10", 1, true) then gl = gl + 1 end end
check((P.stats.stallFamGiven or 0) == 1 and (P.stats.stallPlaceTaken or 0) == 1 and gl == 1, "counted and logged: given, then its place (" .. tostring(logs[#logs]) .. ")")
friendRival(nil, 103.0, per)
check(#mk.freeStallTransforms == 2 and (P.stats.stallFamGiven or 0) == 1, "the next look: it has its family, nothing done again")
-- no free place within 0.5 m: the family is given, nothing taken out
reset(); mk.freeStallTransforms = tlist({ tr(91000, 74000) })
friendRival(nil, 200.0, per)
check(fams[11].familyStall == s93 and #mk.freeStallTransforms == 1, "no free place at its spot: family given, the list left as it is")
-- a stall that has a family here (this copy's families' own): left alone
reset(); mk.freeStallTransforms = tlist({ tr(92930, 74760) }); fams[5].familyStall = s93
friendRival(nil, 300.0, per)
check(fams[11].familyStall == nil and #mk.freeStallTransforms == 1, "a stall with a family here: left alone")
-- the switch
reset(); mk.freeStallTransforms = tlist({ tr(92930, 74760) }); P.on.stallFamily = false
friendRival(nil, 400.0, per)
check(fams[11].familyStall == nil and #mk.freeStallTransforms == 1, "P.on.stallFamily = false: nothing done")
-- a host's family beyond this copy's list: not given; three tries 2 s apart, then one every 10 s (it may come later)
reset(); mk.freeStallTransforms = tlist({ tr(92930, 74760) })
P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 30) } } }
for k = 0, 9 do friendRival(nil, 500.0 + k, per) end
check((P.stats.stallFamFailed or 0) == 3 and #mk.freeStallTransforms == 1, "a family this copy does not have: not given, 3 tries in the first 6 s (" .. tostring(P.stats.stallFamFailed) .. ")")
for k = 10, 30 do friendRival(nil, 500.0 + k, per) end
check((P.stats.stallFamFailed or 0) == 5, "then one try every 10 s (" .. tostring(P.stats.stallFamFailed) .. " in 30 s)")
-- the advisor's case 1: the host's family has ANOTHER stall here (its own copy's): not given, that one is not left with
-- nobody; once it has none, given
reset(); mk.freeStallTransforms = tlist({ tr(92930, 74760) }); P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }
local other = stall(95000, 75000); fams[11].familyStall = other
friendRival(nil, 800.0, per)
check(fams[11].familyStall == other and s93.getStallOwnerFamilyID() == -1 and logs[#logs]:find("another stall here", 1, true) ~= nil, "the family has another stall here: not given (" .. tostring(logs[#logs]) .. ")")
fams[11].familyStall = nil
for k = 1, 12 do friendRival(nil, 800.0 + k, per) end
check(fams[11].familyStall == s93 and #mk.freeStallTransforms == 0, "once it has none: given at a later try, and its place taken")
-- the advisor's case 3: a stall that has the host's family but still a free place under it: the place taken on its own
reset(); mk.freeStallTransforms = tlist({ tr(91000, 74000), tr(92935, 74755) }); fams[11].familyStall = s93
friendRival(nil, 900.0, per)
check(#mk.freeStallTransforms == 1 and mk.freeStallTransforms[1].Translation.X == 91000 and (P.stats.stallPlaceTaken or 0) == 1, "the host's family already, a free place under it: the place taken (2 -> 1)")
friendRival(nil, 900.5, per); friendRival(nil, 903.0, per)
check(#mk.freeStallTransforms == 1 and (P.stats.stallPlaceTaken or 0) == 1, "and nothing more (the other place is not under it)")
-- the advisor's case 4: the list cannot be written: the old one is put back
reset(); fams[11].familyStall = s93
local bad = tlist({ tr(91000, 74000), tr(92930, 74760) })
local writes = 0
setmetatable(bad, { __newindex = function(t, k, v) writes = writes + 1; if writes == 1 then error("refused") end; rawset(t, k, v) end })
mk.freeStallTransforms = bad
friendRival(nil, 1000.0, per)
check(#mk.freeStallTransforms == 2 and mk.freeStallTransforms[2].Translation.X == 92930 and (P.stats.stallPlaceFailed or 0) == 1 and logs[#logs]:find("put back: yes", 1, true) ~= nil,
  "a write refused: the old list put back (" .. tostring(logs[#logs]) .. ")")
-- THE OWNERS: a stall here that another family has (the host's: family 10): after 1 s that family cleared, the host's
-- family given it
reset(); mk.freeStallTransforms = tlist({}); fams[5].familyStall = s93
P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }
friendRival(nil, 1100.0, per); friendRival(nil, 1100.5, per)
check(fams[5].familyStall == s93 and fams[11].familyStall == nil, "another family here: not before 1 s")
friendRival(nil, 1101.1, per)
check(fams[5].familyStall == nil and fams[11].familyStall == s93 and s93.getStallOwnerFamilyID() == 10, "after 1 s: family 4 cleared, the host's family 10 given it")
-- no family on the host: the family here cleared, nobody given it
reset(); mk.freeStallTransforms = tlist({}); fams[5].familyStall = s93
P.hostB = { A2 = { list = { e(93, "9293,7476") } } }
friendRival(nil, 1200.0, per); friendRival(nil, 1201.1, per)
check(fams[5].familyStall == nil and s93.getStallOwnerFamilyID() == -1, "no family on the host: the family here cleared, the stall ownerless")
-- two stalls with the families the other way round: both cleared, then both given, in one look
reset(); mk.freeStallTransforms = tlist({})
local s91 = stall(92820, 74580, 91)
fams[5].familyStall = s93; fams[11].familyStall = s91
P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10), e(91, "9282,7458", nil, 4) } } }
local per2 = { A2 = { e(93, "9293,7476", s93), e(91, "9282,7458", s91) } }
friendRival(nil, 1300.0, per2); friendRival(nil, 1301.1, per2)
check(fams[11].familyStall == s93 and fams[5].familyStall == s91 and s93.getStallOwnerFamilyID() == 10 and s91.getStallOwnerFamilyID() == 4,
  "two families the other way round: both right in one look")
-- THE GAME'S CALL: the host's stall missing here, its family at work here at a workplace that sets stalls up: the game's
-- own setup is called at once (nothing made by the rule); the stall stands at the host's place after it
do
  reset(); mk.freeStallTransforms = tlist({ tr(92930, 74760) })
  local arrG = {}
  local wp = { alive = true, getRegion = function() return region end, canBuildingTypeSetupMarketStalls = function() return true end }
  local made = 0
  wp.takeOverOrAddMarketStalls = function(self) if #mk.freeStallTransforms > 0 then made = made + 1; local b = stall(92930, 74760, 93); arrG[#arrG + 1] = b; mk.freeStallTransforms:Empty() end end
  fams[11].assignedTo = wp
  region.GetAddress = function() return 99 end
  local btype0 = Coop.api.btype; Coop.api.btype = function(b) if b == mk then return 13 end; return b.t or 0 end
  mk.getRegion = function() return region end
  local S = { role = "friend", eng = { buildingArr = arrG, getRegionByPos = function() return region end } }
  arrG[1] = mk
  P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }
  P.hostB.A2.list[1].x, P.hostB.A2.list[1].y = 92930, 74760
  friendRival(S, 1400.0, { A2 = {} })
  check(made == 1 and jobs() == "" and (P.stats.stallGameCall or 0) == 1, "the family at work here: the game's own setup called at once, nothing made by the rule (" .. jobs() .. ")")
  -- the game sets nothing up (no free place there): three calls 2 s apart, then made by the rule, the reason said once
  reset(); mk.freeStallTransforms = tlist({}); arrG = { mk }; S.eng.buildingArr = arrG; made = 0
  P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }; P.hostB.A2.list[1].x, P.hostB.A2.list[1].y = 92930, 74760
  for k = 0, 8 do friendRival(S, 1500.0 + k, { A2 = {} }) end
  local said = 0; for _, l in ipairs(logs) do if l:find("is made by the rule", 1, true) then said = said + 1 end end
  check(jobs() == "make 93@9293,7476" and said == 1 and (P.stats.stallRuleBuilt or 0) >= 1, "nothing set up after 3 calls: made by the rule, the reason said (" .. jobs() .. ")")
  -- the family not at work here: made by the rule after 2.5 s
  reset(); fams[11].assignedTo = nil; arrG = { mk }; S.eng.buildingArr = arrG
  P.hostB = { A2 = { list = { e(93, "9293,7476", nil, 10) } } }; P.hostB.A2.list[1].x, P.hostB.A2.list[1].y = 92930, 74760
  friendRival(S, 1600.0, { A2 = {} }); friendRival(S, 1602.0, { A2 = {} })
  check(jobs() == "", "the family not at work here: not before 2.5 s")
  friendRival(S, 1602.6, { A2 = {} })
  check(jobs() == "make 93@9293,7476", "then made by the rule (" .. jobs() .. ")")
  Coop.api.btype = btype0; region.GetAddress = nil; mk.getRegion = nil
end

-- the swap: this copy's stall of the other type is taken down, and the host's is made at the next look (no 10 s wait)
reset(); P.hostB = { A2 = { list = { e(91, "9249,7403", nil, 11), e(93, "9260,7421", nil, 8) } } }
per = { A2 = { e(93, "9249,7403"), e(91, "9260,7421") } }
friendRival(nil, 600.0, per); friendRival(nil, 600.5, per)
check(jobs() == "remove 91@9260,7421, remove 93@9249,7403", "the swap: both of this copy's taken down (" .. jobs() .. ")")
P.jobs = {}; P.queued = {}
per = { A2 = {} }
friendRival(nil, 601.5, per)
check(jobs() == "make 91@9249,7403, make 93@9260,7421", "the places the rule cleared: the host's made at the next look, not after 10 s (" .. jobs() .. ")")
-- the block on (default): this copy's families set no stall up of their own, so a host's stall missing here is made at
-- the first look
reset(); P.hostB = { A2 = { list = { e(91, "9249,7403") } } }
friendRival(nil, 650.0, { A2 = {} })
check(jobs() == "make 91@9249,7403", "the block on: a host's stall with no family missing here made at the first look (" .. jobs() .. ")")
-- THE HOST'S OWN STALL: a host's stall WITH a family waits 2.5 s for this copy's game to set it up (the worker call)
reset(); P.hostB = { A2 = { list = { e(91, "9249,7403", nil, 11) } } }
friendRival(nil, 660.0, { A2 = {} }); friendRival(nil, 662.0, { A2 = {} })
check(jobs() == "", "a host's stall with a family: not made in the first 2.5 s (this copy's game may set it up)")
friendRival(nil, 662.6, { A2 = {} })
check(jobs() == "make 91@9249,7403", "made after 2.5 s (the fallback) (" .. jobs() .. ")")
P.on.stallHost = false; reset(); P.hostB = { A2 = { list = { e(91, "9249,7403", nil, 11) } } }
friendRival(nil, 670.0, { A2 = {} })
check(jobs() == "make 91@9249,7403", "P.on.stallHost = false: made at the first look (the block alone)")
P.on.stallHost = nil
-- the block off: a stall missing at a place the rule did not clear keeps the 10 s wait (this copy's families may set it up)
reset(); P.on.stallBlock = false; P.hostB = { A2 = { list = { e(91, "9249,7403", nil, 11) } } }
friendRival(nil, 700.0, { A2 = {} }); friendRival(nil, 705.0, { A2 = {} })
check(jobs() == "", "the block off: a host's stall missing at a place not cleared: no make before 10 s")
friendRival(nil, 710.5, { A2 = {} })
check(jobs() == "make 91@9249,7403", "and made after 10 s (" .. jobs() .. ")")
P.on.stallBlock = nil
-- the hold: on a friend, the free lists of the workplace's region's marketplaces emptied, put back by the function it
-- returns (in order); another region's marketplace untouched; nothing on the host or with the switch off
do
  local A2r = { alive = true, GetAddress = function() return 77 end }
  local other = { alive = true, GetAddress = function() return 88 end }
  local function mkt(r, items) local m = { alive = true, getRegion = function() return r end }; m.freeStallTransforms = tlist(items); return m end
  local m1 = mkt(A2r, { tr(1, 1), tr(2, 2), tr(3, 3) }); local m2 = mkt(other, { tr(9, 9) })
  local wp = { alive = true, getRegion = function() return A2r end }
  local btypes = { [m1] = 13, [m2] = 13, [wp] = 72 }
  local S = { role = "friend", eng = { buildingArr = { wp, m1, m2 } } }
  local btype0 = Coop.api.btype; Coop.api.btype = function(b) return btypes[b] or 0 end
  local back = P.stallHold(S, wp)
  check(back ~= nil and #m1.freeStallTransforms == 0 and #m2.freeStallTransforms == 1, "the hold: the workplace's region's marketplace list emptied, another region's kept")
  back()
  check(#m1.freeStallTransforms == 3 and m1.freeStallTransforms[1].Translation.X == 1 and m1.freeStallTransforms[3].Translation.X == 3, "put back after, in order (3)")
  S.role = "host"; check(P.stallHold(S, wp) == nil and #m1.freeStallTransforms == 3, "on the host: nothing held")
  S.role = "friend"; P.on.stallBlock = false; check(P.stallHold(S, wp) == nil and #m1.freeStallTransforms == 3, "the switch off: nothing held")
  -- THE HOST'S OWN STALL: family 10 put to work, the host's stall 93@9293,7476 of family 10 missing here, its place free
  -- here: only that place is free during the call; the game takes it: the old list back without it
  P.on.stallBlock = nil
  P.hostB = { A2 = { list = { { key = "93@9293,7476", pos = "9293,7476", t = 93, fn = 3, x = 92930, y = 74760, sf = 10, u = {} } } } }
  m1.freeStallTransforms = tlist({ tr(1, 1), tr(92930, 74760), tr(3, 3) })
  local back2 = P.stallHold(S, wp, { 10 })
  check(#m1.freeStallTransforms == 1 and m1.freeStallTransforms[1].Translation.X == 92930, "the host's place of family 10's stall: the only free place during the call")
  m1.freeStallTransforms:Empty()                                   -- (the game set the stall up there)
  P.stats.stallHostSetUp = 0; back2()
  check(#m1.freeStallTransforms == 2 and m1.freeStallTransforms[1].Translation.X == 1 and m1.freeStallTransforms[2].Translation.X == 3 and P.stats.stallHostSetUp == 1,
    "the game took it: the old list back without it (3 -> 2), counted")
  -- the game did not take it: the whole old list back
  m1.freeStallTransforms = tlist({ tr(1, 1), tr(92930, 74760) })
  local back3 = P.stallHold(S, wp, { 10 }); back3()
  check(#m1.freeStallTransforms == 2 and m1.freeStallTransforms[2].Translation.X == 92930, "not taken: the whole list back")
  -- the host's stall already here: nothing free during the call (the block)
  local here = { alive = true, K2_GetActorLocation = function() return { X = 92930, Y = 74760, Z = 0 } end }
  btypes[here] = 93; S.eng.buildingArr = { wp, m1, m2, here }
  local back4 = P.stallHold(S, wp, { 10 })
  check(#m1.freeStallTransforms == 0, "the host's stall already here: the list empty during the call")
  back4()
  check(#m1.freeStallTransforms == 2, "and put back")
  -- a family that has no stall on the host: the block
  S.eng.buildingArr = { wp, m1, m2 }
  local back5 = P.stallHold(S, wp, { 4 })
  check(#m1.freeStallTransforms == 0, "a family with no stall on the host: the list empty during the call"); back5()
  P.hostB = {}
  P.on.stallBlock = nil; Coop.api.btype = btype0
end
-- THE PLAYER'S TOWN (lane 82, int14 item): the player's lord ("P"): owners, place, the game's call; never a job
do
  reset()
  local regP = { alive = true, GetAddress = function() return 55 end }
  local famsP = {}; for i = 1, 18 do famsP[i] = {} end; regP.workerFamilies = famsP
  local mkP = { alive = true, getRegion = function() return regP end }; mkP.freeStallTransforms = tlist({ tr(93140, -76030), tr(93550, -75920) })
  local function stP(x, y, t) local b = { alive = true, Region = regP, t = t }; b.getRegion = function() return regP end; b.areaMasterBld = mkP
    b.K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end
    b.GetAddress = function() return x * 7 + y end
    b.getStallOwnerFamilyID = function() for i, F in ipairs(famsP) do if F.familyStall == b then return i - 1 end end; return -1 end
    return b end
  local s1 = stP(91280, -76530, 91)                -- 91@9128,-7653
  local arrP = { mkP, s1 }
  local btype0 = Coop.api.btype; Coop.api.btype = function(b) if b == mkP then return 13 end; return b.t or 0 end
  local S = { role = "friend", eng = { buildingArr = arrP, getRegionByPos = function() return regP end } }
  local function hp(t, pos, x, y, sf) return { key = t .. "@" .. pos, pos = pos, t = t, fn = 3, u = {}, us = "", x = x, y = y, sf = sf } end
  -- the owners: this copy's 91@9128 has family 3, the host's family 4: after 1 s cleared and given; no job
  famsP[4].familyStall = s1
  P.hostB = { P = { list = { hp(91, "9128,-7653", 91280, -76530, 4) } } }
  local perP = { P = { { key = "91@9128,-7653", pos = "9128,-7653", t = 91, fn = 3, b = s1, u = {} } } }
  friendRival(S, 2000.0, perP); friendRival(S, 2001.1, perP)
  check(famsP[4].familyStall == nil and famsP[5].familyStall == s1 and #P.jobs == 0, "the player's stall: family 3 cleared, the host's family 4 given it; no job")
  -- a host's stall missing here, the family at work at a stall workplace: the game's call (with the host's place first)
  local wpP = { alive = true, getRegion = function() return regP end, canBuildingTypeSetupMarketStalls = function() return true end }
  local madeP = 0
  wpP.takeOverOrAddMarketStalls = function() if #mkP.freeStallTransforms == 1 and mkP.freeStallTransforms[1].Translation.X == 93140 then madeP = madeP + 1; local b = stP(93140, -76030, 91); arrP[#arrP + 1] = b; famsP[2].familyStall = b; mkP.freeStallTransforms:Empty() end end
  famsP[2].assignedTo = wpP
  P.hostB.P.list[2] = hp(91, "9314,-7603", 93140, -76030, 1)
  friendRival(S, 2002.5, perP)
  check(madeP == 1 and #P.jobs == 0 and (P.stats.pGameCall or 0) == 1, "a host's stall missing: the game's call set it up at the host's place, no job (" .. madeP .. ")")
  check(#mkP.freeStallTransforms == 1 and mkP.freeStallTransforms[1].Translation.X == 93550, "the list back without the place the game took")
  -- the game's call while an owner here is not the host's: not made in that look
  reset(); madeP = 0; arrP = { mkP, s1 }; S.eng.buildingArr = arrP; for i = 1, 18 do famsP[i] = {} end
  mkP.freeStallTransforms = tlist({ tr(93140, -76030) }); famsP[4].familyStall = s1; famsP[2].assignedTo = wpP
  P.hostB = { P = { list = { hp(91, "9128,-7653", 91280, -76530, 4), hp(91, "9314,-7603", 93140, -76030, 1) } } }
  friendRival(S, 2100.0, perP)
  check(madeP == 0, "an owner here not the host's yet: no game's call in that look (a takeover would come first)")
  -- a stall here the host lacks: logged, never removed; and want() refuses the player's code
  reset(); arrP = { mkP, s1 }; S.eng.buildingArr = arrP; for i = 1, 18 do famsP[i] = {} end
  P.hostB = { P = { list = {} } }
  friendRival(S, 2200.0, perP); friendRival(S, 2215.0, perP)
  local saidP = false; for _, l in ipairs(logs) do if l:find("player's stall 91@9128,-7653 is here and not on the host: left", 1, true) then saidP = true end end
  check(saidP and #P.jobs == 0, "a player's stall the host lacks: logged, no remove job")
  -- (advisor) an owner fix that keeps failing: 3 tries 1 s apart, then every 10 s
  reset(); P.ownTry = {}; arrP = { mkP, s1 }; S.eng.buildingArr = arrP; for i = 1, 18 do famsP[i] = {} end
  famsP[4].familyStall = s1
  local stallClear0 = nil
  P.hostB = { P = { list = { hp(91, "9128,-7653", 91280, -76530, 40) } } }      -- a family this copy lacks: never given
  for k = 0, 30 do friendRival(S, 2300.0 + k * 0.5, perP) end
  local tries = (P.stats.pOwnGiveFailed or 0)
  check(tries >= 3 and tries <= 4, "a give that keeps failing: 3 tries, then slow (" .. tries .. " in 15 s)")
  -- the hold: an inner hold is a no-op (the depth)
  P.hostB = {}
  local wpH = { alive = true, getRegion = function() return regP end }
  local outer = P.stallHold(S, wpH, {})
  local inner = P.stallHold(S, wpH, {})
  check(outer ~= nil and inner == nil and #mkP.freeStallTransforms == 0, "an inner hold is a no-op while the outer one holds")
  outer()
  check(#mkP.freeStallTransforms == 1 and (P.holdDepth or 0) == 0, "the outer put back, the depth 0")
  -- (advisor) a hold that outlived its world: dropped untouched
  Coop.s = Coop.s or {}; Coop.s.loads = 1; S.loads = 1
  local h1 = P.stallHold(S, wpH, {})
  check(h1 ~= nil and #mkP.freeStallTransforms == 0, "a hold in world 1")
  Coop.s.loads = 2
  h1()
  check(#mkP.freeStallTransforms == 0 and (P.stats.stallHoldStale or 0) >= 1, "world 2 now: the old hold dropped untouched, counted")
  mkP.freeStallTransforms = tlist({ tr(93140, -76030) }); Coop.s.loads = nil; S.loads = nil
  -- (int29 item 2) a PASSIVE hold (the reassign's) gives way to any other hold or rule call in its region
  local passiveBack; local yields = 0
  P.onPassiveRelease = function() yields = yields + 1; local f = passiveBack; passiveBack = nil; if f then f() end end
  passiveBack = P.stallHold(S, wpH, {}, true)
  check(passiveBack ~= nil and #mkP.freeStallTransforms == 0 and P.passiveRa ~= nil, "the passive hold holds (free 0)")
  local other = P.stallHold(S, wpH, {})
  check(yields == 1 and other ~= nil and P.passiveRa == nil and #mkP.freeStallTransforms == 0, "another hold in its region: the passive one gave way first, the other holds itself")
  other()
  check(#mkP.freeStallTransforms == 1, "the other hold put back: free 1")
  passiveBack = P.stallHold(S, wpH, {}, true)
  check(P.regionHeld(S, wpH) == false and yields == 2 and #mkP.freeStallTransforms == 1, "the rule's call asks: the passive hold gives way, the region is not held")
  P.onPassiveRelease = nil
  if passiveBack then passiveBack(); passiveBack = nil end
  -- (int2 item 3) the hold that the passive one gave way to takes it again in its own put-back (no 0.5 s gap)
  local retakes = 0
  P.onPassiveRelease = function() local f = passiveBack; passiveBack = nil; if f then f() end end
  P.onPassiveRetake = function() retakes = retakes + 1; passiveBack = P.stallHold(S, wpH, {}, true) end
  passiveBack = P.stallHold(S, wpH, {}, true)
  local o2 = P.stallHold(S, wpH, {})
  check(retakes == 0 and passiveBack == nil, "while the other hold holds: the passive one is put back")
  o2()
  check(retakes == 1 and passiveBack ~= nil and P.passiveRa ~= nil and #mkP.freeStallTransforms == 0, "the other hold's put-back: the passive hold taken again at once (free 0)")
  P.onPassiveRetake = nil; P.onPassiveRelease = nil; passiveBack(); passiveBack = nil
  -- (int29) a place that came into the list during a hold is kept by the put-back
  local nFree = #mkP.freeStallTransforms
  local hb = P.stallHold(S, wpH, {}, true)
  mkP.freeStallTransforms[1] = tr(95000, -77000)                     -- the game added a place meanwhile
  hb()
  check(#mkP.freeStallTransforms == nFree + 1 and (P.stats.stallHoldNewPlace or 0) >= 1, "a place added during the hold is kept by the put-back (" .. #mkP.freeStallTransforms .. ")")
  Coop.api.btype = btype0
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_stall82 failed") end
