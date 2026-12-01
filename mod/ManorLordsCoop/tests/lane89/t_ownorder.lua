-- Desk test (lane 89, round 8; research/.../lane_s21_89/design_ownorder.txt): this copy's own order's animal is led
-- by the stand-in of the host's merchant of that order (coop_x_merch.lua M.ownLead / M.ownScan / M.ownGive), in
-- either order of arrival; the facts module's made animal and the own merchant go. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_ownorder.lua mod/ManorLordsCoop/Scripts/coop_x_merch.lua
math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
local function live(o) return type(o) == "table" and o.live == true end
Coop = { register = function() end, api = { valid = live, log = function() end, send = function() end, un = function(o) return o end, now = os.clock, btype = function(b) return b.btype end } }
assert(loadfile(ARG1))()
local M = Coop.merch
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local nextAddr = 0x90000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local uidN = 500
local function unit(role, x, y, tasks) uidN = uidN + 1; return obj({ UniqueID = uidN, currentUnitRole = role, realPos = { X = x, Y = y, Z = 0 }, dead = false, Tasks = tasks or {} }) end
-- the world: the town, its stable (97 at 94364,-75477), another building, a trade point far away
local town = obj({ residents = {} })
local other = obj({ residents = {} })
local stable = obj({ btype = 97, K2_GetActorLocation = function() return { X = 94364.2, Y = -75477.4, Z = 0 } end, getRegion = function() return town end })
local barn = obj({ btype = 97, K2_GetActorLocation = function() return { X = 80000, Y = -70000, Z = 0 } end, getRegion = function() return town end })
local destroyed = {}
local function world(merchants)
  return { stats = {}, role = "friend", eng = obj({ livestockMerchants = merchants, destroyUnit = function(_, u) u.live = false; destroyed[#destroyed + 1] = u end }) }
end
-- the facts module: its made list and waits, as the calls see them
local factsCalls = {}
Coop.facts = {
  leadDropMade = function(S, u, why) factsCalls[#factsCalls + 1] = { "drop", u, why }; if u.made then u.live = false; destroyed[#destroyed + 1] = u; return true end; return false end,
  leadWaitDropFor = function(r, role) factsCalls[#factsCalls + 1] = { "wait", r, role }; return true end,
}
local function reset(t) M.lv = {}; M.lvAnF = {}; M.lvAnUsed = {}; M.lvPendGone = nil; M.ownLed = {}; M.ownNoAn = {}; destroyed = {}; factsCalls = {}; Coop.m89own = t; Coop.m89ownGive = true end
local BK = "97,94364,-75477"
local function standin(an, role, bk) local L = { u = unit(7, 150000, -22000), puppet = true, an = an, anTrk = { 1 }, anOff = 2, anWalkT = 3, anE = { 1, 2 }, lastH = { ax = 150010, ay = -22010, az = 0, arole = role or 12, bk = bk or BK } }; return L end

-- 1. THE HOST'S ORDER, ITS FV LINE FIRST (r7order): a stand-in with the facts module's region-less ox; then this copy's
--    order brings its own merchant at the trade point and its own ox, a town animal beside him
reset(nil)
local R = unit(12, 150010, -22010); R.made = true
local L = standin(R)
local Mf = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable, targetBuilding = obj({}) } })
local Of = unit(12, 153950, -22100, { { Type = 41 } })
local far = unit(12, 94000, -75000)                      -- a town ox at the stable: not his
town.residents = { far, Of, unit(1, 153900, -22000) }    -- (a person beside him: not an animal)
M.lv = { ["511"] = L }
local S = world({ L.u, Mf })
local g = M.ownLead(S, "test 1")
check(g == 1 and L.an == Of and L.ownLed == true, "1. the stand-in leads this copy's own order's ox (not the far town ox, not a person)")
check(L.anOff == 0 and L.anWalkT == nil and L.anE == nil, "1. ... his animal's walk is given anew at the next line")
check(#factsCalls == 1 and factsCalls[1][1] == "drop" and factsCalls[1][2] == R and R.live == false, "1. ... the facts module's region-less ox taken out")
check(Mf.live == false and (S.stats.m89ownMerchGone or 0) == 1, "1. ... this copy's own merchant taken out at once")
check(#M.ownLed == 0 and M.lvAnUsed[string.format("%X", Of:GetAddress())] == true, "1. ... the entry used; the ox counted as used (no other stand-in takes it)")
check(M.ownLead(S, "again") == 0 and #destroyed == 2, "1. ... a second call changes nothing")

-- 2. THE TOWN LINE FIRST (or this player's own click): the own merchant and ox here, no stand-in yet: kept; the stand-in
--    made later (no animal yet: a wait of round 2 for him) takes it
reset(nil)
Mf = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
Of = unit(12, 153950, -22100, {})
town.residents = { Of }
S = world({ Mf })
check(M.ownLead(S, "test 2") == 0 and #M.ownLed == 1 and M.ownLed[1].a == Of and M.ownLed[1].m == Mf and Mf.live, "2. no stand-in yet: the own merchant and his ox kept, nothing taken out")
L = standin(nil)
M.lv = { ["600"] = L }
S.eng.livestockMerchants = { Mf, L.u }
check(M.ownLead(S, "test 2b") == 1 and L.an == Of and Mf.live == false, "2. the stand-in made: he leads the kept ox, the own merchant goes")
check(#factsCalls == 1 and factsCalls[1][1] == "wait" and factsCalls[1][2] == town and factsCalls[1][3] == 12, "2. ... the facts module's wait for his animal dropped (no second ox at the host's count)")

-- 3. NOT HIS: another kind, another building, an animal another stand-in leads, an animal of no town
reset(nil)
Mf = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
Of = unit(12, 153950, -22100, {})
town.residents = { Of }
local Lk = standin(unit(15, 1, 1), 15)                   -- leads a mule
local Lb = standin(unit(12, 1, 1), 12, "97,80000,-70000") -- an ox to another stable
M.lv = { a = Lk, b = Lb }
S = world({ Lk.u, Lb.u, Mf })
check(M.ownLead(S, "test 3") == 0 and Mf.live and #M.ownLed == 1, "3. a stand-in of another kind or another building does not take it")
reset(nil)
local Lheld = standin(unit(12, 153960, -22090), 12)       -- another stand-in leads an ox right beside the own merchant
local Mf3 = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
town.residents = { Lheld.an }
M.lv = { x = Lheld }
S = world({ Lheld.u, Mf3 })
M.ownLead(S, "test 3b")
check(#M.ownLed == 0 and (S.stats.m89ownNoAnimal or 0) == 1, "3. an animal a stand-in leads is never taken as the own merchant's")
reset(nil)
local Mf4 = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
local noReg = unit(12, 153950, -22100, {})               -- beside him but in no town's residents
town.residents = {}
S = world({ Mf4 })
M.ownLead(S, "test 3c")
check(#M.ownLed == 0, "3. an animal of no town (the trade point's, region-less) is not his order's")

-- 4. PAIRED BY STEP 1 (his own game leads his ox): the entry dropped, nothing given
reset(nil)
Mf = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
Of = unit(12, 153950, -22100, {})
town.residents = { Of }
S = world({ Mf })
M.ownLead(S, "test 4")
M.lv = { ["700"] = { u = Mf, puppet = false, lastH = { ax = 1, ay = 1, arole = 12, bk = BK } } }
check(M.ownLead(S, "test 4b") == 0 and #M.ownLed == 0 and Mf.live and (S.stats.m89ownPaired or 0) == 1, "4. an own merchant paired with the host's: his entry dropped, he and his ox stay")

-- 5. SWITCHED OFF, AND OLD ENTRIES
reset(false)
Mf = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
Of = unit(12, 153950, -22100, {})
town.residents = { Of }
L = standin(unit(12, 1, 1))
M.lv = { ["800"] = L }
S = world({ L.u, Mf })
check(M.ownLead(S, "off") == 0 and Mf.live and L.an ~= Of and #M.ownLed == 0, "5. Coop.m89own = false: nothing is done")
reset(nil)
S = world({ Mf })
M.ownLead(S, "keep")
M.ownLed[1].t = os.clock() - 31
Mf.live = false                                           -- (lane 73's rule took the merchant out meanwhile)
M.ownLead(S, "old")
check(#M.ownLed == 0 and (S.stats.m89ownOld or 0) == 1, "5. an entry no stand-in took within 30 s is dropped")

-- 6. THE HOST'S ORDER APPLIED HERE AFTER HIS MERCHANT'S LINE (r8ctl): the units this copy's own order made in the call
--    (its merchant and the trade point's new animal) are taken out in that call; the stand-in and his animal stay
reset(nil)
local Rf = unit(15, 153966, -22052); Rf.made = true
L = standin(Rf, 15)
local old1 = unit(9, 1, 1)
local Tk = unit(15, 153960, -22060)                       -- the trade point's old animal of the kind: the order takes it
local farOld = unit(15, 140000, -22052)                   -- one of the kind far off: not his
local townOld = unit(15, 153970, -22050); town.residents = { townOld }   -- a town animal beside him: not the point's
S = world({ L.u }); S.eng.unitArr = { L.u, Rf, old1, Tk, farOld, townOld }
local pre = M.orderPre(S)
local Mo, No = unit(7, 153966, -22052, { { Type = 40, finalBuilding = stable } }), unit(15, 153966, -22052)
S.eng.unitArr[#S.eng.unitArr + 1] = Mo; S.eng.unitArr[#S.eng.unitArr + 1] = No; S.eng.livestockMerchants = { L.u, Mo }
M.lv = { ["541"] = L }
check(pre ~= nil and M.orderPost(S, stable, pre, "test 6") == 2 and Mo.live == false and Tk.live == false, "6. the host's merchant of that building stands here: the call's merchant and the point's animal his order took taken out")
check(No.live and farOld.live and townOld.live, "6. ... the point's new animal stays (the point's stock as the host's); a far one and a town one are not taken")
check(L.u.live and Rf.live and old1.live and L.an == Rf and (S.stats.m89orderUndone or 0) == 2, "6. ... the stand-in, his animal and the units of before stay")
reset(nil)
Rf = unit(15, 153966, -22052); Rf.made = true; L = standin(Rf, 15)
S = world({ L.u }); S.eng.unitArr = { L.u, Rf }; town.residents = {}
pre = M.orderPre(S)
Mo = unit(7, 153966, -22052, { { Type = 40, finalBuilding = stable } }); S.eng.unitArr[#S.eng.unitArr + 1] = Mo
M.lv = { ["544"] = L }
check(M.orderPost(S, stable, pre, "test 6e") == 1 and Mo.live == false and Rf.live and (S.stats.m89orderNoTaken or 0) == 0, "6. no new animal in the call (the order took one of no stock): the merchant alone goes; the stand-in's own animal stays")
-- (round 10) no host merchant of that building here (his line late, or another building's, or one paired with this
-- copy's own): the call's units go all the same (Coop.m89undoAlways ~= false); switched off: kept, as before
local function call6(tag)
  S = world({}); S.eng.unitArr = { old1 }
  pre = M.orderPre(S)
  Mo, No = unit(7, 153966, -22052, { { Type = 40, finalBuilding = stable } }), unit(15, 153966, -22052)
  S.eng.unitArr[#S.eng.unitArr + 1] = Mo; S.eng.unitArr[#S.eng.unitArr + 1] = No
end
reset(nil); Coop.m89undoAlways = false
call6()
check(M.orderPost(S, stable, pre, "test 6b") == 0 and Mo.live and No.live and (S.stats.m89orderKept or 0) == 1, "6. Coop.m89undoAlways = false: no host merchant of that building here yet: nothing taken (as before)")
L = standin(unit(15, 1, 1), 15, "97,80000,-70000")
M.lv = { ["542"] = L }
check(M.orderPost(S, stable, pre, "test 6c") == 0 and Mo.live and No.live, "6. ... a host merchant of another building: nothing taken (as before)")
M.lv = { ["543"] = { u = unit(7, 1, 1), puppet = false, lastH = { ax = 1, ay = 1, arole = 15, bk = BK } } }
check(M.orderPost(S, stable, pre, "test 6d") == 0 and Mo.live and No.live, "6. ... a host merchant paired with this copy's own: nothing taken (as before)")
reset(nil); Coop.m89undoAlways = nil
call6()
check(M.orderPost(S, stable, pre, "test 6b2") == 1 and not Mo.live and No.live and (S.stats.m89orderUndoNoHost or 0) == 1, "6. (round 10) no host merchant of that building here yet: the call's merchant goes all the same, the new animal stays")
reset(nil); call6()
M.lv = { ["542"] = standin(unit(15, 1, 1), 15, "97,80000,-70000") }
check(M.orderPost(S, stable, pre, "test 6c2") == 1 and not Mo.live, "6. (round 10) ... a host merchant of another building only: the same")
reset(nil); call6()
check(M.orderPost(S, stable, pre, "own", true) == 1 and not Mo.live and (S.stats.m89orderOwnUndo or 0) == 1, "6. (round 10) this player's own order back from the host (always): undone with no host merchant here")
reset(false)
check(M.orderPre(S) == nil, "6. Coop.m89own = false: no list before the call (nothing is taken)")

-- 6f. (round 10, r10d order 2) THE ANIMAL THE CALL PUT INTO THE TOWN IS THE ORDER'S: the kept animal of an undo stood
--     within 3 m of the merchant's spawn; the next order took it into the town inside BeginUpgrade; the undo skipped
--     the town's residents and took another pen horse out. Now the residents BEFORE the call are skipped.
local function call6f()
  S = world({}); town.residents = {}
  local kept = unit(15, 153707, -22136)                    -- the kept animal of the last undo: 2.7 m from the spawn
  local pen2 = unit(15, 151201, -23513)                    -- another pen horse, 23 m off
  local townOld = unit(15, 94000, -75000); town.residents = { townOld }   -- a town horse at the stable
  S.eng.unitArr = { kept, pen2, townOld }
  pre = M.orderPre(S, stable)
  -- the call: its merchant, its new animal at the spot S, the kept animal moved there and put into the town
  Mo, No = unit(7, 153966, -22052, { { Type = 40, finalBuilding = stable } }), unit(15, 154168, -22168)
  kept.realPos = { X = 154168, Y = -22168, Z = 0 }; town.residents = { townOld, kept }
  S.eng.unitArr[#S.eng.unitArr + 1] = Mo; S.eng.unitArr[#S.eng.unitArr + 1] = No
  M.lv = { ["518"] = standin(unit(15, 1, 1), 15) }
  return kept, pen2, townOld
end
reset(nil)
local kept6, pen6, town6 = call6f()
check(M.orderPost(S, stable, pre, "test 6f") == 2 and not Mo.live and not kept6.live and pen6.live and town6.live and No.live and (S.stats.m89orderTakenJoined or 0) == 1,
  "6f. the animal the call put into the town is taken out as the order's; the other pen horse and the town's horse stay; the new one stays")
reset(nil); Coop.m89preRes = false
kept6, pen6, town6 = call6f()
check(M.orderPost(S, stable, pre, "test 6f off") == 2 and kept6.live and not pen6.live, "6f. Coop.m89preRes = false: the joined one is skipped and the other pen horse taken out (as before: r10d order 2)")
Coop.m89preRes = nil
-- 6g. (round 10) the order puts the animal it takes at the new one's spot: that one is taken, not a nearer one
reset(nil)
S = world({}); town.residents = {}
local nearer = unit(15, 153900, -22052)                   -- 0.7 m from the merchant: not the order's
local taken = unit(15, 153128, -22051)
S.eng.unitArr = { nearer, taken }
pre = M.orderPre(S, stable)
Mo, No = unit(7, 153966, -22052, { { Type = 40, finalBuilding = stable } }), unit(15, 153138, -22014)
taken.realPos = { X = 153138, Y = -22014, Z = 0 }
S.eng.unitArr[#S.eng.unitArr + 1] = Mo; S.eng.unitArr[#S.eng.unitArr + 1] = No
M.lv = { ["513"] = standin(unit(15, 1, 1), 15) }
check(M.orderPost(S, stable, pre, "test 6g") == 2 and not taken.live and nearer.live, "6g. the one at the new animal's spot is taken out, not a nearer one")

-- 7. THE FRIEND'S OWN ORDER PAIRED (r8ctl order 2): the take-back of his kind in his building's town waits
reset(nil)
local held7
Coop.facts.merchHold = function(r, role) held7 = { r, role }; return true end
S = world({}); S.eng.buildingArr = { barn, stable }
M.ownHold(S, { arole = 12, bk = BK, x = 153966, y = -22052 })
check(held7 and held7[1] == town and held7[2] == 12, "7. paired own merchant leading an ox to the stable: the facts module's take-back of oxen in that town waits")
held7 = nil; M.ownHold(S, { arole = 12, bk = "-", x = 1, y = 1 })
check(held7 == nil, "7. ... no building named yet: nothing")
-- 8. (round 8, after the advisor's read) the catch-all is OFF unless Coop.m89ownGive = true
reset(nil); Coop.m89ownGive = nil
local R8 = unit(12, 150010, -22010); R8.made = true
local L8 = standin(R8)
local Mf8 = unit(7, 153900, -22000, { { Type = 61, finalBuilding = stable } })
local Of8 = unit(12, 153950, -22100, {})
town.residents = { Of8 }
M.lv = { ["900"] = L8 }
S = world({ L8.u, Mf8 })
check(M.ownLead(S, "off") == 0 and L8.an == R8 and Mf8.live and R8.live and #M.ownLed == 0, "8. Coop.m89ownGive not set: nothing is given or taken out")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
