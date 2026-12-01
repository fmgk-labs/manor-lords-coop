-- Manor Lords Co-op: things that have to be MADE on a friend's copy to match the host (plug-in module "people",
-- message kind "V"). Lane 11, session 21. Evidence: research/2026-11-10-game-probe/lanes/lane_s21_11/report.txt
--
-- The host decides, friends follow. Two kinds of difference used to cost a reload of the host's save (or stayed
-- unseen), because something had to be created on the friend's copy:
--
-- 1. FAMILIES. The realm module (coop_realm.lua) tells every friend the host's family list per region (homes in list
--    order) and removes a family the host no longer has. A family the friend LACKS is made here, with the game's own
--    functions (measured on the host alone, sessions 2 and 8 of this lane):
--      RTSMultiEngineCPP:SpawnLivestock(role 0, place, region)   makes a villager (a husband) with a name of its own
--      SMUnit:equipAdequateCivilianClothes(true)                 completes him (NEVER left out: see makeVillager below;
--                                                                without it the game crashed twice)
--      Region:AddNewFamily({ villager })                         a new family at the END of the region's list
--      Region:SetFamilyHome(place - 1, house, true)              the host's home for it
--    (Region:growPopulation, the candidate named first, made no family in 180 calls with free living space.)
--    Its other people: the host's family is in the events module's people line (name, role, age per person). A person
--    the host's family has and a family MADE here lacks is made the same way and joins with
--    Region:AddNewFamilyMember(place - 1, villager), under the host's name (husband, wife or son; a daughter is never
--    made: the game's own families here have none). Families the game made itself are left to the game, as before:
--    each copy's game completes a family by itself some days after it arrived, also one made here (session 3).
--    Names follow by the events module's rule.
--    Nothing is sent for this: the friend reads Coop.realm.famHost and Coop.events.hostP.
--    When making fails nothing else is done here: the realm module asks for a reload after its 10 s, as before.
--
-- 2. THE OTHER LORDS' TOWNS. Rival lords decide on the host only, so their towns gain, upgrade and lose buildings
--    there. The host tells every building that belongs to a rival lord:
--      host -> friends   V B <lord> <buildings of that lord> <first in this line> <entry;entry;...>
--                        entry = type,x,y,z,yaw,function,built 0|1,upgrades ("2.108" or "-"); lord = A<setup index>
--                        sent when the list changes and every 60 s
--      friend -> host    V ASK <lord> <key>          "send me the lot of this house"
--      host -> friends   V LOT <lord> <key> <lot>    the house's lot in the town module's HOUSE form
--    A friend's copy compares the list with its own buildings of that lord, named type@x,y like everywhere in the mod:
--      a building it lacks          is placed through the town module's own BUILD (the helper lord: placeBuilding, bbox,
--                                   requestBuild). The game gives a building to the owner of the region it stands in
--                                   (measured: owner A2, a building site). A house is drawn with the town module's
--                                   HOUSE from the lot the host sends (border, corners, house place; the house comes
--                                   out without its backyard, so backyard upgrades cannot follow on such a house).
--      another type at that place   is an upgrade: the upgrades the host's building has and this one lacks are started
--                                   with the building's own BeginUpgrade / ChangeExtension / changeArtisanType
--      a building the host lacks    is removed through the town module's DEMOLISH (the helper's demolish list), but
--                                   only while the host still gives that region to that lord (the events module's
--                                   owner line) and never more than three buildings of a lord at one look: a region
--                                   that changes hands, or a list that comes short, must not tear a town down
--    A building made here is a site; the sites module finishes it when the host's is finished.
--    The helper is used and never the rival's own pawn: placing through the rival's pawn works too, but the game then
--    appends the building to that pawn's nearby-buildings list (measured 0 -> 1), which is the list of ledger row G49.
--    Not followed (logged once each): market stalls (each copy's families set them up), marketplaces, fields and
--    pastures (drawn plots: not exercised), animal orders.
-- Re-loadable (state lives in Coop.people).

local C = rawget(_G, "Coop")
if type(C) ~= "table" or type(C.register) ~= "function" or type(C.api) ~= "table" then return "coop_x_people: load coop.lua first" end
local A = C.api
local un, valid = A.un, A.valid
local P = C.people or {}
C.people = P
P.version = "0.5"
P.on = P.on or {}
local DEFAULT_ON = {
  families = true,      -- a family the host has and this copy lacks is made here
  members = true,       -- ... and the people the host's family has join a family made here
  rival = true,         -- the host's list of the rival lords' buildings is pushed and compared
  rivalMake = true,     -- a building this copy lacks is placed here (town module BUILD / HOUSE)
  rivalUpgrade = true,  -- an upgrade this copy lacks is started here
  rivalDrop = true,     -- (lane 87) an upgrade id this copy has and the host's list has not is dropped from this copy's list
  rivalRemove = true,   -- a building the host no longer has is removed here (town module DEMOLISH)
  grow = true,          -- lane 36: the host names each change of its families' sizes and homes at once (V G)
  growRivals = true,    -- lane 39: ... and of every rival lord's town too
  rivalRoads = true,    -- lane 42: the roads in a rival lord's regions (V D)
  tradeLog = true,      -- lane 42 round two: the trade screen's log as the host's (V T)
  stallFamily = true,   -- (lane 82) a rival's stall made here gets the host's family, and its marketplace place is taken
  stallBlock = true,    -- (lane 82) a rival's family put to work here sets no stall up of its own (STALLS OF THIS COPY'S OWN)
  stallHost = true,     -- (lane 82) ... but the host's own stall, at the host's place, by this copy's game (THE HOST'S OWN STALL)
  stallPlayer = true,   -- (lane 82) the player's own town's stalls the same way: owners, place, the game's call; no make or remove
}
for k, v in pairs(DEFAULT_ON) do if P.on[k] == nil then P.on[k] = v end end
P.stats = P.stats or {}
P.S = nil                                                -- a hot reload: everything is set up, told and judged again

local KEY = 60.0            -- the host repeats its lists this often
local RIVAL_EVERY = 0.5     -- seconds between two looks at the rival lords' buildings (lane 42: was 2 s)
local RIVAL_EVERY_F = 1.0   -- lane 42: a friend looks once a second (it also looks 0.3 s after each list from the host)
local RIVAL_AFTER = 0.3     -- a difference must last this long before this copy acts (lane 42: was 1.5 s; the host's
                            -- list is complete or not taken, and removals keep their guards: MAX_REMOVE, hostGives)
local TRY_AGAIN, TRIES = 20.0, 3
local MAX_REMOVE = 3        -- more buildings than this missing from the host's list at one look: none is removed
local FAM_AFTER = 5.0       -- a missing family is made after this long (the realm module asks for a reload after 10 s)
local FAM_AGAIN = 30.0
local MEMBER_AFTER = 6.0    -- a missing person joins a made family after this long
local SETTLE = 8.0          -- a family's people are not read before it has been left alone this long (lane 5's rule)

-- what a building is for (EBuildingFunction): which of the rival's buildings are followed, and how
local SKIP_FN = { [3] = "market stall", [7] = "being removed", [13] = "landscape", [19] = "cosmetic", [20] = "scenario" }
-- (lane 76, task 76e) a market stall is listed after all, for ONE rule: a rival's stall the host listed and then lost
-- goes here too (session l76u: a rival stall demolished on the host stayed on the friend to the end, 36 s). It is
-- never made here (each copy's families set their stalls up), and one this copy's families set up where the host has
-- had none for 60 s is left alone. The other kinds above stay unlisted: "being removed" goes by itself, landscape,
-- cosmetic and scenario pieces belong to the map; drawn plots (PLOT_FN) are listed but neither made nor removed.
local STALL_FN = 3
local STALL_KEEP = 60.0     -- s: a stall the host lost less than this long ago is removed here
-- (lane 76, task 76e round 2) THE STALLS FOLLOW THE HOST. The lead's run r27m83: from day 322 the rival town's two
-- new stalls stood the other way round on the friend for the whole session (host 91@9249,7403 and 93@9260,7421,
-- friend 93@9249,7403 and 91@9260,7421: about 2,800 differing records in eight sections). Each copy's own families
-- had put them up (the friend's log: "91@9260,7421 is a site here but the host has no such building"), and stalls
-- were neither listed nor followed. Now, in a rival town whose host lists stalls:
--   * a stall of ANOTHER type where the host has a stall is removed here (and then the host's is made);
--   * a host's stall with nothing at its place here for STALL_WAIT s is made here (a site; the sites module finishes
--     it on the host's word), unless this copy's families put up the same one meanwhile;
--   * a stall here where the host has none for STALL_WAIT s is removed (as one the host lost within STALL_KEEP).
-- Each is a job of the usual kind: three tries, 20 s apart, then given up (no loop with this copy's own families).
local STALL_WAIT = 10.0
-- (lane 89, round 3, item 1) a stall HERE where the host has none (one this copy's own families put up) is removed after
-- STALL_FOREIGN s, not STALL_WAIT: the host looks at the rival lords' buildings every RIVAL_EVERY (0.5 s) and sends on
-- change, so a stall it has is in its list within about a second. l89h days 431-433: the rival site 91@9265,7493 the
-- host never had stood on the friend about 10 s (16 readings in nine sections). The make of a host's stall missing here
-- keeps STALL_WAIT. Coop.people.cfg.stallForeign (seconds; 10 = as before).
local STALL_FOREIGN = 3.0
-- (lane 82, the lead's item of 2026-11-21; session l82o, runs st82a and st82b) A STALL MADE HERE IS A WHOLE STALL.
-- l82o: the rule above took down the friend's two stalls of the other type, made the host's 11.5 s later and the
-- sites module finished them (18.6 and 38.7 s after the host's line); but a stall made like any other building is
-- nobody's: getStallOwnerFamilyID -1, the family that has it on the host had none here (fa familyStall 182 of 183
-- readings past 3 s), and the marketplace still counted that place free (bd freeStallTransforms 113 of 113; st82a: 1
-- stall and 9 free places here, 2 and 8 on the host). The game's own takeOverOrAddMarketStalls() on the stall or on
-- its marketplace changes nothing (st82a). Written by hand (st82b, each step read back, 40 s after unchanged): the
-- family's familyStall = the stall gives the stall its owner and the marketplace its count; the marketplace's free
-- stall place at the stall's spot (0 cm off) taken out of its freeStallTransforms gives the free count. (The stall's
-- areaMasterBld was already its marketplace; appending it to the marketplace's buildings list made that list longer
-- than the host's: not done.) So now:
--   * the host's list names each stall's family (its getStallOwnerFamilyID, a 9th field of the entry: a family is its
--     index in the region's workerFamilies, the same on every copy, from 0);
--   * a stall here of the host's type at the host's place with no family is given the host's: that family's
--     familyStall; read back; three tries STALL_FAM_EVERY s apart, then one every STALL_FAM_SLOW s (a family not made
--     here yet, or one that still has a stall of its own here, comes right later). Never while that family has
--     another stall here: the give would leave that one with nobody, before the rule takes it down (advisor);
--   * a stall here with the host's family that still has a free marketplace place under it (within STALL_SPOT): the
--     place is taken out of the list, at each look on its own (not only after a give), the old list kept and put back
--     when the new one reads wrong (as doDrop does);
--   * a stall here of the host's type at the host's place that another family has here: left (logged once);
--   (P.on.stallFamily = false: none of these)
--   * a stall the host has where the rule has just taken down one of the other type is made at the next look, not
--     after STALL_WAIT (the wait is for this copy's own families, which set up their stalls themselves).
local STALL_SPOT, STALL_FAM_EVERY, STALL_FAM_SLOW, STALL_CLEARED, STALL_PLACE_EVERY = 50, 2.0, 10.0, 60.0, 2.0
-- (lane 82, the lead's decision of 2026-11-21) STALLS OF THIS COPY'S OWN. Which family sets a stall up, and where, was
-- each copy's own: the swap of l82o. Runs st82f to st82h found the trigger on a friend: the facts module putting a
-- rival's family to work as the host's (the town module's fixFamilies: Region unassignFamily + assignFamily) makes the
-- game set that family's stall up at once (takeOverOrAddMarketStalls) at the FIRST free place of the marketplace's list
-- (st82h a: 93@9260,7421, where the host's stood at 9293,7476); with no stall setup for 240 s otherwise (st82f), and
-- the workplace's allowMarketStalls does not stop it (st82g). With the marketplace's free list emptied across those
-- calls and put back after, no stall is set up (st82h b). So on a friend, around the facts module's worker calls in a
-- rival's region (M.stallHold), the free lists of that region's marketplaces are emptied and put back (read back; once
-- more when it reads wrong), and the host's stall is made by the rule above at the next look: no STALL_WAIT while this
-- is on (the wait was for this copy's own families). (st82h c: with the host's place put first instead, the game set
-- the host's stall up itself, whole: not used, the lead's decision is the rule's make.) P.on.stallBlock = false: off.
-- (lane 82, the lead's decision of 2026-11-21, later: THE HOST'S OWN STALL) A stall the rule makes is a building like
-- any other: its parts are not the game's stall's (l82s: 93@9260,7421 bd buildings 12 on the host, 7 here; Resources
-- 29 / 32; 128 readings to the end). So the hold now leaves free, during the worker call, exactly the host's places of
-- the stalls of the families that call puts to work (a host's stall of that family missing here, its place free here;
-- in the call's family order): this copy's game then sets the host's stall up itself, at the host's place, whole and
-- built at once (st82h c). With none of those, the list is empty as before (the block). After the call the old list is
-- put back without the places the game took. The rule's make of a host's stall with a family waits STALL_GAME_WAIT s
-- for that (the worker line comes a moment after the host's stall); after that it makes it as before (the fallback:
-- the host's place taken here, or no worker call). P.on.stallHost = false: the block alone.
local STALL_GAME_WAIT = 2.5
-- (lane 82, the lead's two items on int10) THE GAME'S CALL AND THE OWNERS. Run st82l (the friend, the rule and the
-- worker sync off): a family taken out of its workplace leaves its stall with no family (the place stays taken); a
-- family put to work takes an ownerless stall over even with no free place; another family put to the same workplace
-- first takes it instead (so who has which stall can differ between copies); a family's familyStall written nil leaves
-- the stall ownerless, its place still taken. So now:
--   * a host's stall with a family missing here, that family at work here at a workplace that sets stalls up: the
--     rule calls the game's own takeOverOrAddMarketStalls() on that workplace at once, with only the host's place free
--     (the hold above); the stall is read back at the host's place. Not there after three calls, or the family not at
--     work here after STALL_GAME_WAIT: made by the rule as before, the reason logged (the fallback; counted: a session
--     shows whether it happens). A place the rule cleared of another stall goes the same way at the next look.
--   * the owners follow the host's map: a stall here whose family is not the host's (another one, or none on the
--     host) for STALL_OWN_WAIT s is cleared, and the host's family given it; all clears of a region first, then the
--     gives (two families the other way round resolve in one look).
local STALL_OWN_WAIT = 1.0
-- (lane 82, advisor) an owner fix that fails is tried again 3 times, then every STALL_FAM_SLOW s; logged 5 times, then
-- every 20th; a fix past its third try no longer holds the player's game calls back
local function ownTry(mid, clock)
  P.ownTry = P.ownTry or {}
  local t = P.ownTry[mid]
  if t and clock - t.t < (t.n < 3 and STALL_OWN_WAIT or STALL_FAM_SLOW) then return false, t end
  t = t or { n = 0 }; t.n = t.n + 1; t.t = clock; P.ownTry[mid] = t
  return true, t
end
local function ownLog(t) return t.n <= 5 or t.n % 20 == 0 end
-- (lane 82, the lead's item on int14) THE PLAYER'S TOWN. Run st82x: after the host took two ownerless stalls down and
-- both copies added a worker in the same second, the host had 6 stalls and the friend 5, owners and free places apart.
-- So the host's list also carries the player's own stalls (and nothing else of the player's), and a friend keeps them
-- as the host's: the owners (clears first, then gives), the free place under each, and the game's call for a host's
-- stall that is missing here, made only when this lord's owners are all the host's (a takeover is preferred by the
-- game over a free place: an ownerless stall of the type would be taken instead), read back: a family that took
-- another stall over is cleared again. NEVER a make or remove job for the player's buildings (want() refuses any code
-- but a rival's): a stall the game cannot set up, a stall of another type at the host's place or one the host lacks
-- are logged once. The player's worker actions on a friend run under the hold (coop_town.lua: ADDW, REMW, FAMS,
-- REASSIGN, the friend's own worker click; coop_x_lord.lua FAMS). P.on.stallPlayer = false: as before.
local function stallCode(code) return code:match("^A%d+$") ~= nil end
local function listed(fn) return fn == STALL_FN or not SKIP_FN[fn] end
local PLOT_FN = { [10] = "pasture", [12] = "field", [15] = "marketplace" }
local HOUSE_FN = 1
-- upgrades (EUpgradeType): animal orders are each copy's own; 100 and up are backyards and workshops of a house
local ANIMAL = { [13] = true, [19] = true, [21] = true, [26] = true, [27] = true, [28] = true }
local ARTISAN = { [103] = true, [104] = true, [105] = true, [106] = true, [107] = true, [109] = true, [110] = true, [111] = true, [113] = true, [115] = true, [116] = true }
local ZT = "0.00000,0.00000,0.00000,1.00000,0.00,0.00,0.00,1.000,1.000,1.000"

local function log(fmt, ...) A.log("people: " .. fmt, ...) end
local function bump(k) P.stats[k] = (P.stats[k] or 0) + 1 end
local function addr(o) local ok, a = pcall(function() return o:GetAddress() end); if ok then return a end end
-- (lane 82, task 82f) a person's name in a growth line (the events module's encoding: every other sign as %XX)
local function nameEnc(s) return (tostring(s or ""):gsub("[^%w]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function nameDec(s) return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
-- does this stored object pointer look like one? (its number only; the object is not touched: the events module's rule
-- for a family that is just changing, after two host crashes in the script layer reading address -1)
local function ptrOk(o)
  local ok, a = pcall(function() return o:GetAddress() end)
  return ok and type(a) == "number" and a > 0x10000 and a < 0x7FFFFFFFFFFF
end
-- the host: "<role>~<name>" of person j of the family at <place> (1-based), "" when it cannot be read with that care
local function personTag(reg, place, j)
  local tag = ""
  pcall(function()
    local m = reg.workerFamilies[place].familyMembers
    if j < 1 or j > #m then return end
    local raw = m[j]
    if not ptrOk(raw) then return end
    local u = un(raw)
    if not valid(u) then return end
    local n = u.DisplayName:ToString()
    if type(n) == "string" and n ~= "" then tag = string.format("%d~%s", math.floor(tonumber(u.assignedUnitRole) or -1), nameEnc(n)) end
  end)
  return tag
end
local function tagParse(t)
  if type(t) ~= "string" then return nil end
  local r, n = t:match("^(%-?%d+)~(.+)$")
  if not r then return nil end
  return tonumber(r), nameDec(n)
end
local function rkey(r)
  local ok, k = pcall(function() return r.regionUniqueTag:ToString() end)
  if not ok or type(k) ~= "string" or k == "" or k == "None" then return nil end
  return (k:gsub("[^%w_%.]", "_"))
end
-- a lord by facts that are the same on every copy (the world module's rule)
local function ownerCode(S, o)
  if not valid(o) then return "-" end
  if addr(o) == addr(S.p1) then return "P" end
  local okB, bandit = pcall(function() return o.isBandit end); if okB and bandit then return "B" end
  local okI, idx = pcall(function() return o:getPawnSetupIndex() end); if okI and type(idx) == "number" then return "A" .. math.floor(idx) end
  return "X"
end
-- the same name as everywhere in the mod: type plus position rounded to 10 cm
local function posKey(x, y) return string.format("%d,%d", math.floor(x / 10 + 0.5), math.floor(y / 10 + 0.5)) end
local function bkey(b) local l = b:K2_GetActorLocation(); return A.btype(b) .. "@" .. posKey(l.X, l.Y) end
local function findBuilding(S, key)
  local arr = S.eng.buildingArr
  for i = 1, #arr do local b = un(arr[i]); if valid(b) then local ok, k = pcall(bkey, b); if ok and k == key then return b end end end
end
local function ownRegions(S)
  local t = {}; local arr = S.eng.regions; local me = addr(S.p1)
  for i = 1, #arr do
    local r = un(arr[i])
    if valid(r) and valid(r.ownerPawn) and addr(r.ownerPawn) == me then local k = rkey(r); if k then t[k] = r end end
  end
  return t
end

-- lane 39: the regions whose family changes the host names at once (V G): the player's own, and every other lord's
-- town (a settled region of a rival lord, with families). A rival's families arrive, grow, move and leave on each copy
-- by its own dice and moment (lane 36: residents 89 / 88); the friend's own emigration and housing there are held by
-- the native HOLD once the world module holds that region.
local function rivalTowns(S)
  local W = rawget(C, "world")
  local t = {}
  if not (P.on.growRivals and W and W.rivalTown) then return t end
  local now = os.clock()
  if P.rvT and now - P.rvT < 5.0 and P.rvS == S then return P.rv end
  pcall(function()
    local arr = S.eng.regions
    for i = 1, #arr do local r = un(arr[i]); if valid(r) and W.rivalTown(r) then local k = rkey(r); if k then t[k] = r end end end
  end)
  P.rv = t; P.rvT = now; P.rvS = S
  return t
end
local function growRegions(S)
  local t = ownRegions(S)
  for k, r in pairs(rivalTowns(S)) do t[k] = r end
  return t
end

local function fresh(S)
  if P.S == S and P.world == S.worlds then return end
  P.rv = nil; P.rvT = nil
  P.S = S; P.world = S.worlds
  P.fam = {}; P.made = {}; P.tFam = 0
  P.scan = nil; P.tRival = 0; P.sentB = {}; P.tKeyB = -1e9; P.lastB = nil; P.keysB = {}
  P.hostB = {}; P.since = {}; P.tries = {}; P.jobs = {}; P.queued = {}; P.cur = nil; P.lots = {}; P.lotAsked = {}; P.said = {}; P.asked = false
  P.gLast = nil; P.gq = {}; P.gDay = nil; P.gDayT = nil; P.tGrow = 0; P.leaving = {}
  P.stallCleared = {}; P.stallFam = {}; P.stallPlaceT = {}; P.stallGame = {}; P.stallMis = {}; P.stallGiveLogs = {}   -- (lane 82) A STALL MADE HERE
  P.pGame = {}; P.pMis = {}; P.pPlace = {}; P.ownTry = {}; P.heldMk = {}; P.passiveRa = nil                               -- (lane 82) THE PLAYER'S TOWN
  P.sentD = nil; P.tKeyD = nil; P.hostD = nil; P.curD = nil; P.sinceD = {}; P.triesD = {}; P.tRoad = 0; P.roadC = {}; P.tFullD = nil; P.hostK = nil; P.sentK = nil; P.tLinks = nil; P.tLinksF = nil; P.hostT = nil; P.logSig = nil; P.tKeyT = nil   -- lane 42: rival roads, links, trade log
  log("reset for world %d (%s)", S.worlds, tostring(S.role))
end

-- ================================================================ 1. families
-- the host's list as the realm module keeps it (homes in list order)
local function hostHomes(rk)
  local R = rawget(C, "realm"); local H = R and R.famHost and R.famHost[rk]
  if not (H and type(H.v) == "string") then return nil end
  local t = {}
  for k in H.v:gmatch("[^;]+") do if k ~= "0" then t[#t + 1] = k end end
  return t
end
-- the host's people of one family as the events module keeps them: { { n = name, role = , age = }, ... } or nil
local function hostPeople(rk, place, count)
  local E = rawget(C, "events"); local H = E and E.hostP and E.hostP[rk]
  if not (H and H.fams and H.n == count) then return nil end
  local h = H.fams[place]
  if not h or h.wait then return nil end
  return h.m, h.home
end

-- A villager as SpawnLivestock makes it is NOT complete. Every reflected property was compared with a villager of the
-- game's own (sessions 5 and 8 of this lane): six differ. Radius 0 instead of 35, att 0 instead of 1, range and
-- rangeSq 0 instead of 100 and 10000, no animation set ("work") and no animation table; a made wife or son also keeps
-- a queued item it cannot put on. The host of session 4 died in a unit's equip call while such villagers were in
-- its town; the host of session 8 died the same way 20 s after two such families were made. The game's own
-- SMUnit:equipAdequateCivilianClothes(true) gives a made villager the radius, the attack value, the animation set
-- and its table (measured, session 8). (att, range and rangeSq then follow what the villager holds, as on the
-- game's own: 1 and 100 with free hands, 2 and 150 with a tool, range 0 while carrying.) A villager that is not
-- complete after that call is removed again at once.
-- (Writing the values over from another villager instead was tried in session 8 and is NOT done: villagers
-- completed that way were in the town of the second crash.)
local function complete(u) return valid(u.currentAnimsetDT) and (tonumber(u.Radius) or 0) > 0 end

-- one villager of a role (0 husband, 1 wife, 2 son), made by the game and completed: nil when that did not work
local function makeVillager(S, reg, role, pos, name)
  local u = S.eng:SpawnLivestock(role, pos, reg)
  if not valid(u) then return nil, "SpawnLivestock made no unit" end
  local human = false; pcall(function() human = u:isHumanCivilian(false) end)
  if not human then pcall(function() S.eng:destroyUnit(u) end); return nil, "SpawnLivestock made no villager" end
  local okC, done = pcall(function() u:equipAdequateCivilianClothes(true); return complete(u) end)
  if not (okC and done) then pcall(function() S.eng:destroyUnit(u) end); return nil, "the villager was not complete after equipAdequateCivilianClothes (" .. tostring(done) .. "): removed again" end
  if name and name ~= "" then pcall(function() u.DisplayName = name end) end
  return u
end
local function spawnPlace(reg, home)
  if valid(home) then local l = home:K2_GetActorLocation(); return { X = l.X + 250.0, Y = l.Y + 0.0, Z = l.Z + 0.0 } end
  local c = reg:getSettledRegionCenter()
  return { X = c.X + 0.0, Y = c.Y + 0.0, Z = c.Z + 0.0 }
end

-- the host's family at <place> (home <homeKey>) is made here; true when this copy's list has it afterwards
local function makeFamily(S, clock, rk, reg, place, homeKey, tag)
  local n0 = #reg.workerFamilies
  if n0 ~= place - 1 then return false, "this copy's list is not one short of that place" end
  local home = (homeKey ~= "-") and findBuilding(S, homeKey) or nil
  local name
  local hm = hostPeople(rk, place, place); if hm and hm[1] and hm[1].role == 0 then name = hm[1].n end
  local tr, tn = tagParse(tag); if tr == 0 and tn and tn ~= "" then name = tn end      -- (task 82f) the growth line's name of the head
  local u, why = makeVillager(S, reg, 0, spawnPlace(reg, home), name)
  if not u then return false, why end
  local id = reg:AddNewFamily({ u })
  if #reg.workerFamilies ~= n0 + 1 then pcall(function() S.eng:destroyUnit(u) end); return false, "AddNewFamily added no family" end
  local housed = "no home on the host"
  if homeKey ~= "-" then
    if home then local ok, e = pcall(function() reg:SetFamilyHome(n0, home, true) end); housed = ok and ("home " .. homeKey) or ("home NOT set: " .. tostring(e))   -- the game counts families from 0
    else housed = "the host's home " .. homeKey .. " is not a building here" end
  end
  P.made[rk .. "|" .. place] = { t = clock, u = u, home = homeKey }
  return true, string.format("family id %s, %s", tostring(id), housed)
end

local function friendFamilies(S, clock)
  for rk, reg in pairs(ownRegions(S)) do
    local host = hostHomes(rk)
    local st = P.fam[rk]; if not st then st = {}; P.fam[rk] = st end
    local n = #reg.workerFamilies
    if host and #host > n then
      local sig = #host .. ">" .. n
      if st.sig ~= sig then st.sig = sig; st.since = clock end
      if clock - st.since >= FAM_AFTER and clock - (st.triedT or -1e9) >= FAM_AGAIN then
        st.triedT = clock
        for place = n + 1, #host do
          local ok, res, how = pcall(makeFamily, S, clock, rk, reg, place, host[place])
          local done = ok and res == true
          log("%s family %d (home %s) is on the host and not here: %s (%s)", rk, place, host[place], done and "made here" or "NOT made", tostring(done and how or (ok and how or res)))
          bump(done and "f_made" or "f_failed")
          if not done then break end                     -- the realm module asks for a reload when the lists stay different
        end
      end
    else st.sig = nil end
    -- A family made here lives where the host's lives, at once. (The events module moves every family to the host's
    -- home within its 5 to 10 s; for a family just made that is too close to the realm module's 10 s: in session 4r
    -- the host's family got its home a few seconds after it appeared, and the copies differed for 9 s.)
    if host then
      for key, M in pairs(P.made) do
        local rk2, place = key:match("^(.-)|(%d+)$"); place = tonumber(place)
        local want = rk2 == rk and place <= n and host[place] or nil
        -- still that family at that place? (its head says which family he belongs to)
        local same = false; pcall(function() same = valid(M.u) and math.floor(tonumber(M.u.workerFamilyID) or -1) == place - 1 end)
        if rk2 == rk and not same then P.made[key] = nil
        elseif want and want ~= M.home and clock - (M.homeT or -1e9) > 2.0 then
          M.homeT = clock
          local b = want ~= "-" and findBuilding(S, want) or nil
          if want == "-" or b then
            local ok, e = pcall(function() reg:SetFamilyHome(place - 1, b, true) end)
            log("%s family %d (made here) lives in %s on the host (%s here): %s", rk, place, want, tostring(M.home), ok and "moved" or ("NOT moved: " .. tostring(e)))
            if ok then M.home = want; bump("f_home") end
          end
        end
      end
    end
  end
end

-- the people of a family made here follow the host's family
local function friendMembers(S, clock)
  for key, M in pairs(P.made) do
    local rk, place = key:match("^(.-)|(%d+)$"); place = tonumber(place)
    local reg = ownRegions(S)[rk]
    local n = reg and #reg.workerFamilies or 0
    if not reg or place > n or not valid(M.u) then P.made[key] = nil      -- the family (or its head) is gone
    elseif clock - M.t >= SETTLE then
      local hm = hostPeople(rk, place, n)
      if hm then
        local ok, e = pcall(function()
          local F = reg.workerFamilies[place]; local m = F.familyMembers
          if #m < 1 then P.made[key] = nil; return end
          local first = un(m[1])
          if not valid(first) or addr(first) ~= addr(M.u) then P.made[key] = nil; return end   -- another family stands at this place now
          if #m >= #hm then M.since = nil; return end
          M.since = M.since or clock
          if clock - M.since < MEMBER_AFTER then return end
          local have = {}
          for j = 1, #m do local u = un(m[j]); if valid(u) then local r = tonumber(u.assignedUnitRole) or -1; have[r] = (have[r] or 0) + 1 end end
          local home = F.familyHome
          for _, p in ipairs(hm) do
            if (have[p.role] or 0) > 0 then have[p.role] = have[p.role] - 1
            elseif p.role == 3 then
              -- a daughter is never made: the game's own families here have sons only, and the one daughter this lane
              -- made (console, session 4) was in the town when the host died in a unit's equip call (see the report)
              if not P.said["daughter:" .. key] then P.said["daughter:" .. key] = true; log("%s family %d: %s is a daughter in the host's family: not made here", rk, place, p.n) end
            elseif p.role >= 0 and p.role <= 2 then
              local u, why = makeVillager(S, reg, p.role, spawnPlace(reg, home), p.n)
              if u then reg:AddNewFamilyMember(place - 1, u) end
              log("%s family %d: %s (role %d) is in the host's family and not here: %s", rk, place, p.n, p.role, u and "made here and joined" or ("NOT made: " .. tostring(why)))
              bump(u and "m_made" or "m_failed")
            end
          end
          M.t = clock; M.since = nil                      -- left alone again before the next look
        end)
        if not ok and P.lastErr ~= tostring(e) then P.lastErr = tostring(e); log("members: %s", P.lastErr); bump("err") end
      end
    end
  end
end

-- ================================================================ 1b. the host's growth, at once (lane 36)
-- The game grows a family by one person a day (growPopulation 4c64ee0, READ: the first family in list order with one
-- or two people, whose home is built and not in mourning and whose head has a home, gets a wife or else a son through
-- 4c51db0; at most one person a region a day) and brings a new family the same way. Each copy decides that at its own
-- day change from its own state, and a friend's state lags the host's by the link: a house the host finished two
-- seconds before the day change was not finished yet on the friend at that moment (lane 31, acc4: the friend's
-- population one game day behind the host's). So the host names each change of its families' sizes at once:
--   host -> friends   V G <region> <day> F <place> <home>          a family arrived at <place> (living in <home>, or -)
--                     V G <region> <day> M <place> <people> <home>  the family at <place> has <people> people now
--                     V G <region> <day> X <place> <home>          the family at <place> left (the list got shorter)
-- A friend's copy waits until its own day has reached <day> (its own growPopulation of that day has run) and half a
-- second more; then what its game did not do is made here: a missing person with the game's role rule (a wife when the
-- head has none, else a son) through makeVillager + AddNewFamilyMember, a family's home set to the host's. Only counts
-- and homes are read on the host (no unit of a family that is just changing: lane 5's rule).
local GROW_EVERY = 0.5      -- lane 45: the host looks at its families twice a second (it was every frame: 3.3 ms a frame in
                            -- sitting b0). The demolish case below (g3) does not need every frame: every town line that
                            -- demolishes is preceded by a look of its own (P.flushGrow, lane 39). Before, every frame:
                            -- (lane 36) the host looks at its families every frame (a demolished home's family is re-housed in the
                            -- same frame on the host; its new home must reach a friend before the town module's DEMOLISH
                            -- is applied there, or the friend shows the family homeless for a moment: g3)
local GROW_GRACE = 0.5      -- a friend acts this long after its own day reached the host's day
local GROW_PAUSED = 1.0     -- (lane 49, round five) ... but after this long when the game is paused (its day cannot come)
local GROW_GIVEUP = 8.0     -- a change this copy could not take in this time is left to the slow paths (realm, events)
local GROW_LEAVE = 5.0      -- the people of a family that left are removed this long after the family (off work first)
local function famState(reg)
  local t = {}; local fams = reg.workerFamilies
  for i = 1, #fams do
    local F = fams[i]
    -- the key is read fresh each time (a house's type changes with its level; an address can be reused)
    local h = "-"; pcall(function() local b = F.familyHome; if valid(b) then h = bkey(b) end end)
    local m = F.familyMembers; local n = #m
    -- the head's object address names the family on this copy (two families can share a house, and every homeless
    -- family reads "-"); the address is only compared, the object is not read (lane 5's rule for changing families)
    local id = h .. "/" .. n; if n >= 1 then pcall(function() local a = addr(m[1]); if a then id = tostring(a) end end) end
    t[i] = { n = n, h = h, id = id }
  end
  return t
end
local hostGrowBody
local function dayOf(eng) return eng:getDaysTotal() end
local function hostGrow(S, clock)
  -- (lane 45) every frame for 1.5 s after the day changed (the game grows, brings and houses families in its day routine,
  -- and a friend's daily comparison samples its families a moment after the host's: sitting a1, with looks only twice
  -- a second, showed 2 "B" differences in 60 days, b0 none), twice a second the rest of the day
  local okD, d = pcall(dayOf, S.eng)
  if okD and d ~= P.gDay then P.gDay = d; P.gHot = clock + 1.5 end
  if clock >= (P.gHot or 0) and clock - (P.tGrow or 0) < GROW_EVERY then return end
  P.tGrow = clock
  local t0 = os.clock()
  hostGrowBody(S, clock)
  P.gCost = P.gCost or { n = 0, ms = 0 }
  P.gCost.n = P.gCost.n + 1; P.gCost.ms = P.gCost.ms + (os.clock() - t0) * 1000
end
hostGrowBody = function(S, clock)
  local day = -1; pcall(function() day = S.eng:getDaysTotal() end)
  P.gLast = P.gLast or {}
  local regs = ownRegions(S)
  -- (lane 83, round 7) also at every look of the 1.5 s after the day change (P.gHot): the game grows every town in the
  -- same frame of its day routine, and a rival's change sent up to 1 s after the player's made a friend add the two
  -- people 0.3-1.0 s apart (run 35: the unit list one in between, a count the host never had; 6 pairs in 14 min)
  if P.on.growRivals and (clock < (P.gHot or 0) or clock - (P.tGrowR or 0) >= 1.0) then       -- lane 39: the rival towns (lane 45: once a second, was four times)
    P.tGrowR = clock
    for k, r in pairs(rivalTowns(S)) do regs[k] = r end
  end
  for rk, reg in pairs(regs) do
    local now = famState(reg); local old = P.gLast[rk]; P.gLast[rk] = now
    if old then
      -- a family that left: the list is one shorter, and the first place whose head is another man is the one that
      -- left (the families behind it moved up one place)
      if #now == #old - 1 then
        local gone = #old
        for i = 1, #now do if old[i].id ~= now[i].id then gone = i; break end end
        A.send(string.format("V G %s %d X %d %s", rk, day, gone, old[gone].h)); bump("g_sentX")
        table.remove(old, gone)
      end
      -- (lane 82, task 82f) THE HOST'S NAMES WITH ITS GROWTH. A friend made the person with a name of its own game and
      -- the events module's names rule gave him the host's 10 to 25 s later (lst82d: 18.Heintz made here at .405,
      -- named in the host's militia lists at .410, renamed at .419; the friend's lists of that unit off for 9.8 s). The
      -- F and M lines now end with "<role>~<name>" of the head or of the new person (read with the pointer check of
      -- the events module's scan), and a friend gives that name at once. Off (host): Coop.people.on.growNames = false.
      local names = P.on.growNames ~= false
      for i = 1, #now do
        local a, b = old[i], now[i]
        if not a then
          local t1 = names and personTag(reg, i, 1) or ""
          A.send(string.format("V G %s %d F %d %s%s", rk, day, i, b.h, t1 ~= "" and (" " .. t1) or "")); bump("g_sentF")
          if b.n > 1 then local tn = names and personTag(reg, i, b.n) or ""; A.send(string.format("V G %s %d M %d %d %s%s", rk, day, i, b.n, b.h, tn ~= "" and (" " .. tn) or "")) end
        elseif a.n ~= b.n or a.h ~= b.h then
          local tn = (names and b.n > a.n) and personTag(reg, i, b.n) or ""
          A.send(string.format("V G %s %d M %d %d %s%s", rk, day, i, b.n, b.h, tn ~= "" and (" " .. tn) or "")); bump("g_sentM")
          if tn ~= "" then bump("g_sentName") end
          -- (lane 83, round 13, diagnostic) a person more: who he is, and whether he was in the unit list before (the frame
          -- ledger's last look): l83r32a, the host's family grew while its unit list kept its length
          if b.n == a.n + 1 then pcall(function()
            local m = reg.workerFamilies[i].familyMembers; local u = un(m[#m]); local ad = u:GetAddress()
            local Fr = rawget(C, "frames"); local was = Fr and Fr.hBase and Fr.hBase[ad]
            log("growth: %s family %d person %d: unit %X role %s (assigned %s, squad %s), in the unit list before: %s",
                rk, i, b.n, ad, tostring(u.currentUnitRole), tostring(u.assignedUnitRole), tostring(u.assignedSquadID and u.assignedSquadID.Value), was ~= nil and ("yes, role then " .. tostring(was)) or "no")
          end) end
        end
      end
      if #now < #old then for i = #now + 1, #old do A.send(string.format("V G %s %d X %d %s", rk, day, i, old[i].h)); bump("g_sentX") end end
    end
  end
end
-- lane 39: a demolished house with two families. The host's game re-houses the families in the frame it demolishes
-- the house; the town module's DEMOLISH line could then reach a friend before the V G line with the other family's new
-- home, and the friend showed one homeless family more for a moment (lane 36, fin3: host 1, friend 2 for 0.25 s). So
-- on the host every town line that demolishes is preceded by a look at the families (the V G lines go out first), and
-- a friend takes a V G line the moment it reads it (in the line's order), not in its next tick.
P.flushGrow = function() local S = P.S; if S and S.role == "host" and P.on.grow then hostGrowBody(S, os.clock()) end end
local function wrapTownOut()
  local T = rawget(C, "town"); if not (T and type(T.out) == "function") then return end
  if T.out == P.outWrap then return end
  local orig = T.out
  P.outWrap = function(line, ...)
    if type(line) == "string" and line:find(" DEMOLISH ", 1, true) then
      local Pp = rawget(_G, "Coop") and _G.Coop.people
      if Pp and Pp.flushGrow then local ok, e = pcall(Pp.flushGrow); if ok then Pp.stats.g_flushDem = (Pp.stats.g_flushDem or 0) + 1 end end
    end
    return orig(line, ...)
  end
  T.out = P.outWrap
end

-- a friend: take the host's changes once this copy's own day has run
local function growRole(F)
  local hus, wife = 0, 0
  local m = F.familyMembers
  for j = 1, #m do local u = un(m[j]); if valid(u) then local r = tonumber(u.assignedUnitRole) or -1; if r == 0 then hus = hus + 1 elseif r == 1 then wife = wife + 1 end end end
  if hus >= 1 and wife < 1 then return 1 end
  return 2
end
-- (lane 83, round 12) the unit a growth line will make here now, as { [role] = 1 }; nil when it makes none (a new home)
local function growMakes(S, ev)
  local ok, r = pcall(function()
    local reg = growRegions(S)[ev.rk]; if not reg then return nil end
    local fams = reg.workerFamilies; local n = #fams
    if ev.kind == "F" then if ev.place == n + 1 then return { [0] = 1 } end; return nil end
    if ev.kind == "M" and ev.place <= n then
      local F = fams[ev.place]; local have = #F.familyMembers
      if have >= 1 and have + 1 == ev.n then return { [growRole(F)] = 1 } end
    end
  end)
  if ok then return r end
end
-- (task 82f) person j of family F here takes the host's name from a growth line's tag, when this copy's person there
-- has the host's role (a person this copy's own game made, or one made here before the name came); a word for the log
local function nameFromTag(F, j, tag)
  local tr, tn = tagParse(tag)
  if not (tr and tn and tn ~= "") or P.on.growNames == false then return nil end
  local said
  pcall(function()
    local m = F.familyMembers
    if j < 1 or j > #m then return end
    local raw = m[j]; if not ptrOk(raw) then return end
    local u = un(raw); if not valid(u) then return end
    local role = math.floor(tonumber(u.assignedUnitRole) or -1)
    if role ~= tr then said = string.format("person %d is role %d here, %d on the host: not renamed", j, role, tr); bump("g_nameRole"); return end
    local was = u.DisplayName:ToString()
    if was == tn then bump("g_nameSame"); return end
    u.DisplayName = tn
    if u.DisplayName:ToString() == tn then said = string.format("person %d named %s as on the host (was %s here)", j, tn, was); bump("g_named") end
  end)
  return said
end
local function friendGrowOne(S, clock, ev)
  local reg = growRegions(S)[ev.rk]; if not reg then return true, "no such region of the player or a rival's town here" end
  local fams = reg.workerFamilies; local n = #fams
  if ev.kind == "F" or ev.kind == "M" then
    if ev.place > n then
      if ev.kind == "M" then return nil end                      -- the family is not here yet: the F line comes first
      if ev.place ~= n + 1 then return nil end
      local ok, res, how = pcall(makeFamily, S, clock, ev.rk, reg, ev.place, ev.home, ev.tag)
      bump(ok and res and "g_madeF" or "g_failF")
      return true, (ok and res) and ("family made here: " .. tostring(how)) or ("family NOT made: " .. tostring(ok and how or res))
    end
    local F = fams[ev.place]; local said = {}
    local hk = "-"; pcall(function() local b = F.familyHome; if valid(b) then hk = bkey(b) end end)
    if hk ~= ev.home then
      local b = ev.home ~= "-" and findBuilding(S, ev.home) or nil
      if ev.home == "-" or b then
        local ok, e = pcall(function() reg:SetFamilyHome(ev.place - 1, b, true) end)
        said[#said + 1] = ok and ("home " .. hk .. " -> " .. ev.home) or ("home NOT set: " .. tostring(e)); bump(ok and "g_home" or "g_homeFail")
      else said[#said + 1] = "the host's home " .. ev.home .. " is not a building here" end
    end
    if ev.kind == "M" then
      local have = #F.familyMembers
      if have < ev.n then
        if have < 1 or have + 1 ~= ev.n then said[#said + 1] = string.format("%d people here, %d on the host: left to the slow paths", have, ev.n)
        else
          local role = growRole(F)
          local home = F.familyHome
          -- (task 82f) with the host's name when the host's person has the role this copy's rule makes
          local tr, tn = tagParse(ev.tag); local nm = (P.on.growNames ~= false and tr == role and tn ~= "") and tn or nil
          local u, why = makeVillager(S, reg, role, spawnPlace(reg, valid(home) and home or nil), nm)
          if u then reg:AddNewFamilyMember(ev.place - 1, u); bump("g_madeM"); if nm then bump("g_madeNamed") end else bump("g_failM") end
          said[#said + 1] = u and string.format("person %d (role %d) made here%s", ev.n, role, nm and (" as " .. nm .. ", the host's name") or (tr and tr ~= role and string.format(" (the host's is role %d: its name not given)", tr) or "")) or ("person NOT made: " .. tostring(why))
        end
      elseif have > ev.n then said[#said + 1] = string.format("%d people here, %d on the host", have, ev.n); bump("g_more")
      else bump("g_same") end
      -- (task 82f) this copy's own game made him first (or he was made before): the host's name now
      if have >= ev.n and ev.tag then local w2 = nameFromTag(F, ev.n, ev.tag); if w2 then said[#said + 1] = w2 end end
    elseif ev.kind == "F" and ev.tag then
      local w2 = nameFromTag(F, 1, ev.tag); if w2 then said[#said + 1] = w2 end    -- the head of a family this copy's own game brought
    end
    return true, #said > 0 and table.concat(said, "; ") or nil
  elseif ev.kind == "X" then
    if ev.place > n then return true, nil end                    -- gone here as well
    local hk = "-"; pcall(function() local b = fams[ev.place].familyHome; if valid(b) then hk = bkey(b) end end)
    if hk ~= ev.home then
      -- (lane 64) the place is the host's; the home is only the check that this copy's list is in step. A family that
      -- merely lives elsewhere here (put out by this copy's own burn-down a moment ago) is still that family: the
      -- host's list, as the events module keeps it, has the line's home at this place. Only while that list is as
      -- long as this copy's (the list of BEFORE the departure: a newer, shorter one has other families at the places).
      local Ev = rawget(C, "events"); local hh, hn = nil, nil
      if Ev and Ev.hostHomeOf then local okE, v, cnt = pcall(Ev.hostHomeOf, ev.rk, ev.place); if okE then hh, hn = v, cnt end end
      if hh ~= ev.home or hn ~= n then return true, "the family at that place lives in " .. hk .. " here: left to the realm module" end
      bump("g_xOtherHome")
    end
    local people = {}
    pcall(function() local m = fams[ev.place].familyMembers; for i = 1, #m do local u = un(m[i]); if valid(u) then people[#people + 1] = u end end end)
    -- the game's own departure (4c66e20, READ): unassignFamily, SetFamilyHome none, then removeWorkerFamilyAt; its
    -- people are not destroyed there but handed to the engine's leaving list. A villager destroyed while he works
    -- crashed a friend (lane 36, fin: a work hit of the event wheel on the destroyed unit, 4dc5270 -> 4db43c0): so the
    -- family is first taken off its work the game's way, and its people are removed only GROW_LEAVE s later
    -- (lane 89, round 5) the move named for the log (coop_town.lua T.famMove): its workplace before the call
    local wasAt; pcall(function() wasAt = fams[ev.place].assignedTo end)
    local Tm = rawget(C, "town")
    local ok, e = pcall(function()
      pcall(function() reg:unassignFamily(ev.place - 1) end)
      if Tm and Tm.famMove and valid(wasAt) then pcall(Tm.famMove, "people departure", "unassign", ev.place - 1, wasAt) end
      pcall(function() reg:SetFamilyHome(ev.place - 1, nil, false) end)
      reg:removeWorkerFamilyAt(ev.place - 1)
    end)
    if ok then P.leaving = P.leaving or {}; for _, u in ipairs(people) do P.leaving[#P.leaving + 1] = { u = u, t = clock } end end
    bump(ok and "g_removed" or "g_removeFail")
    return true, ok and string.format("removed here (unassigned, no home, removed; its %d people go in %.0f s)", #people, GROW_LEAVE) or ("NOT removed: " .. tostring(e))
  end
  return true, nil
end
local function friendGrow(S, clock)
  local day = -1; pcall(function() day = S.eng:getDaysTotal() end)
  if day ~= P.gDay then P.gDay = day; P.gDayT = clock end              -- this copy's own day change, seen every frame
  local L = P.leaving
  if L and #L > 0 then
    local i = 1
    while i <= #L do
      local x = L[i]
      if clock - x.t >= GROW_LEAVE then
        table.remove(L, i)
        if valid(x.u) and not x.u.dead then pcall(function() S.eng:destroyUnit(x.u) end); bump("g_leftUnit") end
      else i = i + 1 end
    end
  end
  local q = P.gq; if not q or #q == 0 then return end
  -- What waits for this copy's own day: an arrival (F) and a person more (M with more people than here): this copy's
  -- own growPopulation of that day may make them. A departure (X: this copy's own emigration is held) and a new home
  -- (M with no person missing here) are taken at once: the host's game re-houses a family in the same frame it
  -- demolishes a house, and the town module's DEMOLISH must not find the family still there (fin2: homeless for a
  -- moment while this copy's day was a moment behind). The lines are taken in order: places refer to the host's list.
  local function waits(ev)
    -- A replayed birth already happened after the save. With FAMROLL on there is
    -- likewise no local birth to wait for. friendGrowOne checks the actual family size.
    if ev.replayed or (C.values and C.values.frOn) then return false end
    if ev.kind == "X" then return false end
    if ev.kind == "M" then
      local more = true
      pcall(function() local reg = growRegions(S)[ev.rk]; local fs = reg.workerFamilies; if ev.place <= #fs then more = #fs[ev.place].familyMembers < ev.n end end)
      if not more then return false end
    end
    -- (lane 49, round five; the lead's session lead35: population host 60, friend 59 at a pause) the host's day changed
    -- and its family grew in the moment the game was paused: this copy, paused on the day before, cannot reach that day,
    -- so it showed one person fewer for GROW_GIVEUP (8 s) of the pause. Paused, the change is taken after GROW_PAUSED.
    if clock - ev.t >= GROW_PAUSED and select(2, pcall(C.api.isPaused)) == true then bump("g_paused"); return false end
    return not (day >= ev.day and clock - (P.gDayT or 0) >= GROW_GRACE)
  end
  local i, heldAny = 1, false
  while i <= #q do
    local ev = q[i]
    local ready = not waits(ev) or clock - ev.t >= GROW_GIVEUP
    -- (lane 83, round 12) a family or person the host made in a frame the frame ledger has open (coop_frames.lua) is
    -- held for that frame and made in one tick with the rest of it; the next lines are held too when they can be (two
    -- births of one day change), and a line after a held one that cannot be held waits behind it, in order
    local Fr = rawget(C, "frames")
    if ready and not ev.fr and Fr and Fr.hold and C.m83frames ~= false then
      local r = growMakes(S, ev)
      if r and Fr.open(r) then
        local evq = ev
        if Fr.hold(r, nil, function(c2) evq.frReady = true; if P.growNow then P.growNow(S, c2) end end, "growth " .. tostring(ev.rk)) then ev.fr = clock; bump("g_frameHeld") end
      end
    end
    local heldNow = ev.fr and not ev.frReady and clock - ev.fr < 2.0
    if heldNow then heldAny = true; i = i + 1
    elseif heldAny or not ready then break
    else
      local ok, done, what = pcall(friendGrowOne, S, clock, ev)
      if not ok then table.remove(q, i); log("growth: %s %s %d failed: %s", ev.rk, ev.kind, ev.place, tostring(done)); bump("err")
      elseif done then
        table.remove(q, i)
        if what then log("growth: %s day %d %s family %d%s on the host (%.2f s after the line): %s", ev.rk, ev.day, ev.kind, ev.place, ev.kind == "M" and (" " .. ev.n .. " people") or "", clock - ev.t, what) end
      elseif clock - ev.t >= GROW_GIVEUP then table.remove(q, i); log("growth: %s day %d %s family %d: not taken in %.0f s (left to the slow paths)", ev.rk, ev.day, ev.kind, ev.place, GROW_GIVEUP); bump("g_giveup")
      else break end                                               -- not yet (the family is not here yet): in order
    end
  end
end

P.growNow = function(S, clock) friendGrow(S, clock) end     -- (round 12) the frame ledger's release of a held growth line
-- ================================================================ 2. the other lords' towns
local function upgIds(b)
  local t = {}; local a = b.upgradesDone
  for i = 1, #a do local v = a[i]; if type(v) ~= "number" then v = v:get() end; t[#t + 1] = math.floor(tonumber(v) or -1) end
  return t
end

-- this copy's buildings of the rival lords as { code = { entry, ... } }, read a slice per tick; done(per) when complete
-- (lane 47) the same lists from the native building table (coop_snap.lua), in one frame: the owner, function, type,
-- built flag and upgrades come from the table; place and turn by the game's own calls once per building; a lord's code
-- once per owner (its object checked valid at every pass). Without the table (not checked yet, refused, another game
-- build) the reflected scan below runs as before.
local N_obj, N_loc
local function scanSnap(S, done, recs)
  local per = {}
  local me = addr(S.p1)
  local OC = P.ownC; if not OC or OC.S ~= S or OC.w ~= S.worlds then OC = { S = S, w = S.worlds, by = {} }; P.ownC = OC end
  local seen = {}
  for _, r in ipairs(recs) do
    local oa = r.own or 0
    local code
    if oa == 0 then code = "-"
    elseif oa == me then code = "P"
    else
      code = seen[oa]
      if code == nil then
        local c = OC.by[oa]
        if c and not valid(c.o) then c = nil end
        if not c then
          local b = N_obj(r); local op = b and b.ownerPawn
          c = { o = op, code = (op ~= nil and valid(op)) and ownerCode(S, op) or "-" }
          if c.code ~= "-" then OC.by[oa] = c end
        end
        code = c.code; seen[oa] = code
      end
    end
    if (code:match("^A%d+$") and listed(r.fn)) or (code == "P" and r.fn == STALL_FN and P.on.stallPlayer ~= false) then
      local okL, x, y, z, yaw = pcall(N_loc, r)
      local b = okL and x and N_obj(r)
      if b then
        if r.uVer ~= r.ver or not r.uList then
          local u = {}; for v in (r.ups or ""):gmatch("%d+") do u[#u + 1] = math.floor(tonumber(v)) end
          r.uList = u; r.uVer = r.ver
        end
        local u = {}; for i, v in ipairs(r.uList) do u[i] = v end
        local e = { b = b, t = r.t, x = x, y = y, z = z, yaw = yaw, fn = r.fn, c = r.cons and 1 or 0, u = u }
        e.us = table.concat(e.u, "."); e.pos = posKey(x, y); e.key = e.t .. "@" .. e.pos
        local L = per[code]; if not L then L = {}; per[code] = L end
        L[#L + 1] = e
      end
    end
  end
  bump("scan_snap")
  done(per)
end
local function scan(S, done)
  -- (lane 47) the native table when it is there (a pass already begun the old way ends the old way)
  if not P.scan and done then
    local N = rawget(C, "snap"); local recs = N and N.buildings and N.buildings()
    if recs then N_obj, N_loc = N.obj, N.loc; return scanSnap(S, done, recs) end
  end
  local st = P.scan
  if not st then st = { i = 0, per = {}, done = done, own = {} }; P.scan = st end   -- (own: lane 42, a lord's code once per pass)
  local arr = S.eng.buildingArr; local n = 0
  -- (lane 86) The pass is read 40 buildings a tick: an entry that left the list at a place already read moved every
  -- later one down a place, and the pass lacked a rival's building (the host's list then said it was gone, and a friend
  -- took it down). Coop.walk (coop_walk.lua): when the list moved since the last batch, again from the first (three
  -- times at most); then the pass is dropped (done not called with a part). Only while the native table does not answer.
  local K = rawget(C, "walk")
  if K and K.check(st, arr, function(s) s.i = 0; s.per = {} end, "people") == "drop" then P.scan = nil; return end
  local last
  while st.i < #arr and n < 40 do
    st.i = st.i + 1; n = n + 1
    local b = un(arr[st.i]); last = b
    if valid(b) then
      pcall(function()
        -- lane 42 round two: the scan runs every 0.5 s now, so a lord's code (a game call per building) is worked out
        -- once per pass and owner, by the owner's address
        local op = b.ownerPawn; local oa = valid(op) and addr(op) or 0
        local code = st.own[oa]; if code == nil then code = ownerCode(S, op); st.own[oa] = code end
        local fn = tonumber(b.buildingFunction) or -1
        -- rival lords only (the mod's helper lord reads A-1); (lane 82) and the player's own stalls
        if not (code:match("^A%d+$") or (code == "P" and fn == STALL_FN and P.on.stallPlayer ~= false)) then return end
        if not listed(fn) then return end
        local l = b:K2_GetActorLocation()
        local e = { b = b, t = A.btype(b), x = l.X, y = l.Y, z = l.Z, yaw = b:K2_GetActorRotation().Yaw, fn = fn, c = b.Data.constructed and 1 or 0, u = upgIds(b) }
        e.us = table.concat(e.u, "."); e.pos = posKey(l.X, l.Y); e.key = e.t .. "@" .. e.pos
        local L = st.per[code]; if not L then L = {}; st.per[code] = L end
        L[#L + 1] = e
      end)
    end
  end
  if K and n > 0 then K.note(st, arr, st.i, last) end
  if st.i >= #arr then P.scan = nil; st.done(st.per) end
end

-- ---- host
local function hostRival(S, clock, per)
  P.lastB = per
  local key = clock - P.tKeyB >= KEY; if key then P.tKeyB = clock end
  local codes = {}
  for code in pairs(per) do codes[code] = true end
  for code in pairs(P.sentB) do codes[code] = true end
  for code in pairs(codes) do
    local list = per[code] or {}
    table.sort(list, function(a, b) return a.key < b.key end)
    local parts, keys = {}, {}
    for i, e in ipairs(list) do
      parts[i] = string.format("%d,%.2f,%.2f,%.2f,%.1f,%d,%d,%s", e.t, e.x, e.y, e.z, e.yaw, e.fn, e.c, e.us ~= "" and e.us or "-")
      if e.fn == STALL_FN and valid(e.b) then                 -- (lane 82) the stall's family (see A STALL MADE HERE)
        local okF, fid = pcall(function() return e.b:getStallOwnerFamilyID() end)
        fid = okF and math.tointeger(tonumber(fid)) or nil
        if fid and fid >= 0 then parts[i] = parts[i] .. "," .. fid end
      end
      keys[e.key] = e.us
    end
    local sig = table.concat(parts, ";")
    if sig ~= P.sentB[code] or key then
      if sig ~= P.sentB[code] then
        bump("b_sent")
        local old = P.keysB[code]
        P.keysB0 = P.keysB0 or {}; P.keysB0[code] = old                 -- (lane 82) the keys of before, for the push below
        if old then                                      -- say what changed (the first look in a world says nothing)
          local d = {}
          for k, us in pairs(keys) do if old[k] == nil then d[#d + 1] = "+" .. k elseif old[k] ~= us then d[#d + 1] = k .. " upgrades " .. (us ~= "" and us or "-") end end
          for k in pairs(old) do if keys[k] == nil then d[#d + 1] = "-" .. k end end
          if #d > 0 then log("rival %s on the host: %s", code, table.concat(d, " "):sub(1, 400)) end
          -- lane 42: a new house's lot goes out at once (a friend made a house only after asking for it: 2 s more)
          for _, e in ipairs(list) do
            if old[e.key] == nil and e.fn == HOUSE_FN and valid(e.b) then
              local okL, lot = pcall(P.lotOf, e.b)   -- (lotOf is defined below; P.lotOf is set there)
              if okL and lot then A.send(string.format("V LOT %s %s %s", code, e.key, lot)); bump("lot_pushed") end
            end
          end
        end
      end
      P.sentB[code] = sig; P.keysB[code] = keys
      -- (lane 82, l82i30) a new stall's family's workplace: its worker line goes right after this V B line
      local push = {}
      if P.keysB0 and P.keysB0[code] then
        for _, e in ipairs(list) do
          if P.keysB0[code][e.key] == nil and e.fn == STALL_FN and valid(e.b) then
            pcall(function()
              local fid = math.tointeger(tonumber(e.b:getStallOwnerFamilyID()))
              if fid and fid >= 0 then
                local fams = e.b:getRegion().workerFamilies
                if fid < #fams then local w = fams[fid + 1].assignedTo; if valid(w) then push[#push + 1] = w end end
              end
            end)
          end
        end
        P.keysB0[code] = nil
      end
      local i = 1
      repeat                                             -- lines under 3000 characters
        local buf, len, first = {}, 0, i
        while i <= #parts and (len == 0 or len + #parts[i] + 1 <= 3000) do buf[#buf + 1] = parts[i]; len = len + #parts[i] + 1; i = i + 1 end
        A.send(string.format("V B %s %d %d %s", code, #parts, first, #buf > 0 and table.concat(buf, ";") or "-"))
      until i > #parts
      local Fm = rawget(C, "facts")
      if #push > 0 and Fm and Fm.pushWorkers then for _, w in ipairs(push) do if pcall(Fm.pushWorkers, w) then bump("b_workersPushed") end end end
    end
  end
end

-- a house's lot in the town module's HOUSE form (coop_town.lua encLot): border / corners / house place / back building /
-- backyard / back wall / backyard border / backyard corners. The border and the corners are the building's own lists;
-- the back building and the backyard are left empty (the house was made that way in session 2 of this lane).
local function lotOf(b)
  local function pts(a) local o = {}; for i = 1, #a do local v = a[i]; o[i] = string.format("%.2f,%.2f,%.2f", v.X, v.Y, v.Z) end; return #o > 0 and table.concat(o, "|") or "-" end
  local function tr(x) local q, t, s = x.Rotation, x.Translation, x.Scale3D; return string.format("%.5f,%.5f,%.5f,%.5f,%.2f,%.2f,%.2f,%.3f,%.3f,%.3f", q.X, q.Y, q.Z, q.W, t.X, t.Y, t.Z, s.X, s.Y, s.Z) end
  local c = b.fieldBorderPoints
  if #b.FieldPoints < 3 or #c < 2 then return nil end
  local wall = string.format("%.2f,%.2f,%.2f|%.2f,%.2f,%.2f", c[1].X, c[1].Y, c[1].Z, c[2].X, c[2].Y, c[2].Z)
  -- lane 42 round two: the backyard. A rival house the friend drew from this lot came without its backyard (its
  -- Extensions list empty, the host's one record: Type, transf, its pieces, dirt planes; t_ext.lua). The lot's extension
  -- transform is that record's transf: the game makes the backyard slot from it when the lot is committed.
  local ext = ZT
  pcall(function() local ex = b.Extensions; if #ex > 0 then ext = tr(ex[1].transf) end end)
  return table.concat({ pts(b.FieldPoints), pts(c), tr(b:GetTransform()), ZT, ext, wall, "-", "-" }, "/")
end

P.lotOf = lotOf                                      -- lane 42: for the host's unasked lot of a new house
local function hostAsk(S, from, code, key)
  local list = P.lastB and P.lastB[code]
  for _, e in ipairs(list or {}) do
    if e.key == key and valid(e.b) then
      local ok, lot = pcall(lotOf, e.b)
      if ok and lot then A.send(string.format("V LOT %s %s %s", code, key, lot)); bump("lot_sent"); log("%s asked for the lot of %s %s: sent (%d characters)", tostring(from), code, key, #lot)
      else log("%s asked for the lot of %s %s: it has none (%s)", tostring(from), code, key, tostring(lot)) end
      return
    end
  end
  log("%s asked for the lot of %s %s: no such building here", tostring(from), tostring(code), tostring(key))
end

-- ---- friend
local function parseEntry(s)
  local t, x, y, z, yaw, fn, c, u, sf = s:match("^(%d+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?%d+),(%d),([%d%.%-]+),(%d+)$")
  if not t then t, x, y, z, yaw, fn, c, u = s:match("^(%d+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?%d+),(%d),([%d%.%-]+)$") end
  if not t then return nil end
  local e = { t = tonumber(t), x = tonumber(x), y = tonumber(y), z = tonumber(z), yaw = tonumber(yaw), fn = tonumber(fn), c = tonumber(c), u = {}, sf = tonumber(sf) }
  if not (e.t and e.x and e.y and e.z and e.yaw) then return nil end
  if u ~= "-" then for id in u:gmatch("%d+") do e.u[#e.u + 1] = tonumber(id) end end
  e.pos = posKey(e.x, e.y); e.key = math.floor(e.t) .. "@" .. e.pos
  return e
end

-- the upgrades of <want> that <have> lacks, in the host's order (lane 42 round two: animal orders too)
local function missing(want, have)
  local left = {}; for _, id in ipairs(have) do left[id] = (left[id] or 0) + 1 end
  local t = {}
  for _, id in ipairs(want) do
    if (left[id] or 0) > 0 then left[id] = left[id] - 1
    else t[#t + 1] = id end   -- lane 42 round two: animal upgrades too (a rival house's animal pen: upgradesDone 2 / 1, animals 2 / 0 in a6; his AI orders on the host only)
  end
  return t
end

local function sayOnce(key, fmt, ...) if not P.said[key] then P.said[key] = true; log(fmt, ...) end end

-- a difference that has lasted long enough becomes a job (one try every 20 s, three tries)
local function want(clock, seen, kind, code, key, job)
  if not stallCode(code) then bump("wantRefused"); return end      -- (lane 82) never a job for the player's buildings
  local id = kind .. ":" .. code .. ":" .. key
  seen[id] = true
  -- (lane 89, task 89 item 5) a removal waits RIVAL_AFTER from its first sight, and the friend's next look comes then,
  -- not at its next turn a second later: l89a day 368, the rival's 42@10000,6520 (gone on the host by an upgrade of
  -- 3@9634,6919) was removed here 1.8 s after the difference was seen and its pile came with it, 3.4 s after the host
  -- (r29g2s 1.2 s, r29final 1.4 s; makes 0.1-0.3 s). Off: Coop.people.on.removeSoon = false.
  if not P.since[id] and (kind == "remove" or kind == "drop") and P.on.removeSoon ~= false and P.S and P.S.role == "friend" then
    P.tRival = math.min(P.tRival or 0, clock - RIVAL_EVERY_F + RIVAL_AFTER); bump("removeSoon")
  end
  P.since[id] = P.since[id] or clock
  if clock - P.since[id] < ((kind == "remove" or kind == "drop") and RIVAL_AFTER or 0) or P.queued[id] then return end   -- lane 42: making and upgrading at the first look (the host's list is complete or not taken)
  local tr = P.tries[id]
  if tr and (tr.n >= TRIES or clock - tr.t < TRY_AGAIN) then
    if tr.n >= TRIES then sayOnce("gaveup:" .. id, "rival %s: %s of %s was tried %d times and is given up (the copies differ there)", code, kind, key, TRIES) end
    return
  end
  job.kind = kind; job.code = code; job.key = key; job.id = id; job.since = P.since[id]
  P.queued[id] = true; P.jobs[#P.jobs + 1] = job
end

-- does the HOST give the region of this building to that lord? (the events module's owner line: tag = lord)
local function hostGives(m, code)
  local E = rawget(C, "events"); local HO = E and E.hostO
  if type(HO) ~= "table" then return false end
  if not valid(m.b) then return false end   -- (lane 47 round four) the old way's scan lists span several ticks
  local ok, tag = pcall(function() return rkey(m.b.Region) end)
  return ok and tag ~= nil and HO[tag] == code
end

-- (lane 82) STALLS OF THIS COPY'S OWN and THE HOST'S OWN STALL (see there): the free lists of the marketplaces of
-- workplace b's region left with only the host's places of the stalls of the families in want (their ids from 0) that
-- are missing here, or empty; returns a function that puts them back without the places the game took (and reads them
-- back), or nil when there is nothing to hold
local function trCopy(tr) return { Rotation = { X = tr.Rotation.X, Y = tr.Rotation.Y, Z = tr.Rotation.Z, W = tr.Rotation.W },
  Translation = { X = tr.Translation.X, Y = tr.Translation.Y, Z = tr.Translation.Z }, Scale3D = { X = tr.Scale3D.X, Y = tr.Scale3D.Y, Z = tr.Scale3D.Z } } end
function P.stallHold(S, b, want, passive)
  if P.on.stallBlock == false or not (S and S.role == "friend") then return nil end
  -- (lane 82, advisor) a marketplace already held (an outer hold: a worker apply, a click, a reassign) is left to it:
  -- an inner hold is a no-op for that marketplace only (P.heldMk); other marketplaces are held as usual
  local r = b:getRegion(); local ra = valid(r) and addr(r)
  if not ra then return nil end
  -- (lane 82, int29 item 2) a PASSIVE hold (passive = true: the reassign's, kept while the game's mode is armed, with
  -- no end of its own) gives way to any other hold in its region: put back first, so this one holds as usual and
  -- leaves the host's places free; the town tick takes the passive hold again on its next tick
  if not passive and P.passiveRa == ra and P.onPassiveRelease then pcall(P.onPassiveRelease); bump("stallPassiveYield") end
  -- the host's stalls of these families (in want's order)
  local hostSt = {}
  if P.on.stallHost ~= false and want then
    for _, fid in ipairs(want) do
      for _, H in pairs(P.hostB or {}) do
        for _, h in ipairs(H.list or {}) do if h.fn == STALL_FN and h.sf == fid then hostSt[#hostSt + 1] = h end end
      end
    end
  end
  local arr = S.eng.buildingArr; local n = #arr
  local here, mks = {}, {}
  for i = 1, n do
    local m = un(arr[i])
    if valid(m) then
      local t = A.btype(m)
      if t == 13 then
        local okR, mr = pcall(function() return m:getRegion() end)
        if okR and valid(mr) and addr(mr) == ra then mks[#mks + 1] = m end
      elseif #hostSt > 0 then
        for _, h in ipairs(hostSt) do
          if t == h.t then local okL, l = pcall(function() return m:K2_GetActorLocation() end); if okL and posKey(l.X, l.Y) == h.pos then here[h.key] = true end end
        end
      end
    end
  end
  local held = {}
  P.heldMk = P.heldMk or {}
  -- (lane 88, round 18; an address is not a name) P.heldMk[address] = the held marketplace's engine name: another
  -- marketplace in a freed one's memory is not "held", and the put-back writes only into the held one itself
  local function mkName(m) local ok, n = pcall(function() return m:GetFName():ToString() end); return ok and n or true end
  for _, m in ipairs(mks) do
    local ma = addr(m); local mn = mkName(m)
    if ma and P.heldMk[ma] and (P.heldMk[ma] == true or mn == true or P.heldMk[ma] == mn) then bump("stallHoldNested")
    else
      local a = m.freeStallTransforms; local na = #a
      local old = {}; for j = 1, na do old[j] = trCopy(a[j]) end
      local keep, used = {}, {}
      for _, h in ipairs(hostSt) do
        if not here[h.key] then
          for j, tr in ipairs(old) do
            if not used[j] and (tr.Translation.X - h.x) ^ 2 + (tr.Translation.Y - h.y) ^ 2 <= STALL_SPOT * STALL_SPOT then used[j] = true; keep[#keep + 1] = { j = j, h = h }; break end
          end
        end
      end
      if na > 0 then
        a:Empty(); for k, e in ipairs(keep) do a[k] = old[e.j] end
        held[#held + 1] = { m = m, old = old, keep = keep, ma = ma, mn = mn }
        if ma then P.heldMk[ma] = mn end
      end
    end
  end
  if #held == 0 then return nil end
  bump("stallHeld")
  if passive then P.passiveRa = ra end
  P.holdT = os.clock()
  local done = false
  local world = S.loads                                               -- (advisor) the world the hold was made in
  return function()
    if done then return end; done = true
    if passive and P.passiveRa == ra then P.passiveRa = nil end
    for _, h in ipairs(held) do if h.ma and P.heldMk[h.ma] == h.mn then P.heldMk[h.ma] = nil end end
    -- a hold that outlived its world (a repair or a leave inside a reassign's 90 s): dropped untouched (lane 59's rule:
    -- no write through a handle of an earlier world)
    local Sn = C.s
    if Sn and world ~= nil and Sn.loads ~= world then bump("stallHoldStale"); return end
    for i = #held, 1, -1 do
      local h = held[i]
      if not valid(h.m) or (h.mn ~= true and mkName(h.m) ~= h.mn) then bump("stallHoldStale"); table.remove(held, i) end
    end
    for _, h in ipairs(held) do
      -- the places the game took: those of ours no longer in the list
      local took = {}
      if #h.keep > 0 then
        local cur = {}
        pcall(function() local a = h.m.freeStallTransforms; for j = 1, #a do cur[#cur + 1] = { a[j].Translation.X, a[j].Translation.Y } end end)
        for _, e in ipairs(h.keep) do
          local tr = h.old[e.j]; local still = false
          for _, c in ipairs(cur) do if (c[1] - tr.Translation.X) ^ 2 + (c[2] - tr.Translation.Y) ^ 2 < 1 then still = true end end
          if not still then
            took[e.j] = true; bump("stallHostSetUp"); log("rival: the host's stall %s set up here by this copy's game at the host's place (family %d)", e.h.key, e.h.sf)
            if P.stallAtF and P.newHereNow then local okA, b = pcall(P.stallAtF, S, e.h); if okA and b then P.newHereNow(b) end end   -- (lane 89, round 14)
          end
        end
      end
      local back = {}; for j, tr in ipairs(h.old) do if not took[j] then back[#back + 1] = tr end end
      -- (lane 82, int29 item 2) places that came into the list while it was held (a stall gone, the game's own add:
      -- likely in a passive hold that lasts while a reassign is armed) are kept: not dropped by the put-back
      pcall(function()
        local a = h.m.freeStallTransforms
        for j = 1, #a do
          local x, y = a[j].Translation.X, a[j].Translation.Y; local known = false
          for _, tr in ipairs(h.old) do if (tr.Translation.X - x) ^ 2 + (tr.Translation.Y - y) ^ 2 < 1 then known = true; break end end
          if not known then back[#back + 1] = trCopy(a[j]); bump("stallHoldNewPlace") end
        end
      end)
      local ok = false
      for _ = 1, 2 do
        pcall(function() local a = h.m.freeStallTransforms; a:Empty(); for j, tr in ipairs(back) do a[j] = tr end end)
        local okN, now = pcall(function() return #h.m.freeStallTransforms end)
        if okN and now == #back then ok = true; break end
      end
      if not ok then bump("stallHoldBackFailed"); log("a rival's marketplace free list could not be put back after a worker call (%d places): %s", #back, tostring(pcall(function() return #h.m.freeStallTransforms end))) end
    end
    -- (lane 82, int2 item 3) a passive hold that gave way to this one is taken again now, in the same frame (it used to
    -- wait for the town tick's next look, up to 0.5 s, and a move in that time ran unheld)
    if not passive and P.onPassiveRetake then pcall(P.onPassiveRetake) end
  end
end

-- (lane 82) is a marketplace of workplace b's region held by a hold now (the game's call then waits: no try counted)
function P.regionHeld(S, b)
  local r = b:getRegion(); local ra = valid(r) and addr(r); if not ra then return false end
  -- (lane 82, int29 item 2) a PASSIVE hold (a reassign's, open while the game's mode is armed) gives way: the rule's
  -- call goes ahead under its own hold; the town tick takes the passive hold again after
  if P.passiveRa == ra and P.onPassiveRelease then pcall(P.onPassiveRelease); bump("stallPassiveYield") end
  if not (P.heldMk and next(P.heldMk)) then return false end
  local arr = S.eng.buildingArr; local n = #arr
  for i = 1, n do
    local m = un(arr[i])
    if valid(m) and A.btype(m) == 13 and P.heldMk[addr(m)] then local okR, mr = pcall(function() return m:getRegion() end); if okR and valid(mr) and addr(mr) == ra then return true end end
  end
  return false
end

-- (lane 82) A STALL MADE HERE (see there). b: this copy's stall; fid: the host's family (its index from 0).
local function sameObj(x, y) return addr(x) ~= nil and addr(x) == addr(y) end
local function stallGive(b, fid)
  local r = b:getRegion()
  if not valid(r) then return false, "no region" end
  local fams = r.workerFamilies; local n = #fams
  if fid + 1 > n then return false, string.format("the region has %d families here, the host's is number %d", n, fid + 1) end
  local F = fams[fid + 1]
  local has = F.familyStall
  if valid(has) and not sameObj(has, b) then
    local okK, k = pcall(function() return A.btype(has) .. "@" .. posKey(has:K2_GetActorLocation().X, has:K2_GetActorLocation().Y) end)
    return false, "that family has another stall here (" .. (okK and k or "?") .. "): left until it has none"
  end
  F.familyStall = b
  local own = math.tointeger(tonumber(b:getStallOwnerFamilyID()))
  return own == fid, string.format("family %d now %s", fid, tostring(own))
end
-- the free marketplace place under this copy's stall b taken out of its marketplace's list (nil when there is none)
local function stallPlace(b)
  local mk = b.areaMasterBld
  if not valid(mk) then return nil end
  local a = mk.freeStallTransforms; local na = #a; local l = b:K2_GetActorLocation(); local bi, bd
  for j = 1, na do local tr = a[j]; local d = (tr.Translation.X - l.X) ^ 2 + (tr.Translation.Y - l.Y) ^ 2; if not bd or d < bd then bi, bd = j, d end end
  if not (bi and bd <= STALL_SPOT * STALL_SPOT) then return nil end
  local function cp(tr) return { Rotation = { X = tr.Rotation.X, Y = tr.Rotation.Y, Z = tr.Rotation.Z, W = tr.Rotation.W },
    Translation = { X = tr.Translation.X, Y = tr.Translation.Y, Z = tr.Translation.Z }, Scale3D = { X = tr.Scale3D.X, Y = tr.Scale3D.Y, Z = tr.Scale3D.Z } } end
  local old, keep = {}, {}
  for j = 1, na do local c = cp(a[j]); old[j] = c; if j ~= bi then keep[#keep + 1] = c end end
  local ok, e = pcall(function() a:Empty(); for j, tr in ipairs(keep) do a[j] = tr end end)
  local okN, now = pcall(function() return #mk.freeStallTransforms end)
  if ok and okN and now == na - 1 then return true, string.format("its free place taken (%d of %d left)", now, na) end
  local okP = pcall(function() a:Empty(); for j, tr in ipairs(old) do a[j] = tr end end)
  local okA, after = pcall(function() return #mk.freeStallTransforms end)
  return false, string.format("the list could not be written (%s; it read %s): the old one put back: %s, it reads %s", tostring(e), tostring(now), okP and "yes" or "no", tostring(after))
end

-- (lane 89, round 14, item 2: l89ab day 324, bw 93@9260,7421: rival A2's new stall at the game's own priority 4 on the
-- friend for its first frame, the host's 1, written 0.2 s later by the facts module's next tick: a value the host never
-- had) EVERY STALL THIS COPY'S GAME SETS UP AT THE HOST'S PLACE takes the host's values in the tick it appears: the
-- facts module's F.newHere (lane 64: the make path's finishJob already calls it) puts it into its list and writes the
-- host's line that came first (priority and the rival's other settings, the stock, the market goods). Called after
-- the game's call (rival and player stalls) and where a held place was taken by the game. Off: P.on.stallNewHere = false.
local function newHereNow(b)
  if P.on.stallNewHere == false or not b then return end
  local Fm = rawget(C, "facts"); if Fm and Fm.newHere then local okN, r = pcall(Fm.newHere, b); if okN and r then bump("stallNewHere") end end
end
P.newHereNow = newHereNow
-- (lane 82) THE GAME'S CALL AND THE OWNERS (see there)
local stallAt, stallWorkplace, stallClear
function stallAt(S, h)                    -- this copy's building of the host stall's type at its place
  local arr = S.eng.buildingArr; local n = #arr
  for i = 1, n do
    local b = un(arr[i])
    if valid(b) and A.btype(b) == h.t then local okL, l = pcall(function() return b:K2_GetActorLocation() end); if okL and posKey(l.X, l.Y) == h.pos then return b end end
  end
end
P.stallAtF = stallAt                      -- (lane 89, round 14) for the hold's release above
function stallWorkplace(S, h)                    -- the host stall's family's workplace here, when it sets stalls up
  local r = S.eng:getRegionByPos({ X = h.x + 0.0, Y = h.y + 0.0, Z = (h.z or 0) + 0.0 }, false)
  if not valid(r) then return nil, "no region at the stall's place" end
  local fams = r.workerFamilies; local n = #fams
  if h.sf + 1 > n then return nil, string.format("family %d not here (%d families)", h.sf, n) end
  local w = fams[h.sf + 1].assignedTo
  if not valid(w) then return nil, string.format("family %d not at work here", h.sf) end
  local okC, can = pcall(function() return w:canBuildingTypeSetupMarketStalls() end)
  if not (okC and can) then return nil, string.format("family %d's workplace here sets no stall up", h.sf) end
  return w
end
function stallClear(b, fid)                      -- family fid's familyStall written nil when it is b; read back
  local r = b:getRegion(); if not valid(r) then return false, "no region" end
  local fams = r.workerFamilies; local n = #fams
  if fid + 1 > n then return false, "no such family here" end
  local F = fams[fid + 1]
  if not sameObj(F.familyStall, b) then return true, "it was not that family's any more" end
  F.familyStall = nil
  local own = math.tointeger(tonumber(b:getStallOwnerFamilyID()))
  return own ~= fid, string.format("family %d cleared, the stall's family now %s", fid, tostring(own))
end

local friendPlayerStalls
-- (lane 82) THE PLAYER'S TOWN (see there): mine = this copy's stalls of the player, list = the host's
function friendPlayerStalls(S, clock, mine, list)
  local have = {}; for _, m in ipairs(mine) do have[m.key] = m end
  local hostKeys = {}
  P.pMis = P.pMis or {}; P.pGame = P.pGame or {}; P.pPlace = P.pPlace or {}
  -- 1) the owners: a stall here whose family is not the host's (another, or none on the host) for STALL_OWN_WAIT s
  local pend, ownUneq = {}, false
  for _, h in ipairs(list) do
    if h.fn == STALL_FN then
      hostKeys[h.key] = true
      local m = have[h.key]; local mid = "P|" .. h.key
      if m and valid(m.b) then
        local okO, own = pcall(function() return math.tointeger(tonumber(m.b:getStallOwnerFamilyID())) end)
        local desired = h.sf or -1
        if okO and own ~= desired then
          local t0 = P.ownTry and P.ownTry[mid]
          if not t0 or t0.n < 3 then ownUneq = true end
          local f0 = P.pMis[mid] or clock; P.pMis[mid] = f0
          if clock - f0 >= STALL_OWN_WAIT then local go, t = ownTry(mid, clock); if go then pend[#pend + 1] = { m = m, h = h, own = own, desired = desired, t = t } end end
        else P.pMis[mid] = nil; if P.ownTry then P.ownTry[mid] = nil end end
      end
    end
  end
  for _, q in ipairs(pend) do
    if q.own >= 0 then
      local okC, good, detail = pcall(stallClear, q.m.b, q.own)
      bump((okC and good) and "pOwnCleared" or "pOwnClearFailed")
      if ownLog(q.t) then log("player's stall %s has family %d here, the host's %s: %s (%s; try %d)", q.h.key, q.own, q.desired >= 0 and tostring(q.desired) or "none", (okC and good) and "cleared" or "NOT cleared", okC and tostring(detail) or tostring(good), q.t.n) end
    end
  end
  for _, q in ipairs(pend) do
    if q.desired >= 0 then
      local okG, good, detail = pcall(stallGive, q.m.b, q.desired)
      bump((okG and good) and "pOwnGiven" or "pOwnGiveFailed")
      if ownLog(q.t) then log("player's stall %s given the host's family %d: %s (%s; try %d)", q.h.key, q.desired, (okG and good) and "given" or "NOT given", okG and tostring(detail) or tostring(good), q.t.n) end
    end
  end
  -- 2) the free place under a stall that has the host's family
  for _, h in ipairs(list) do
    local m = have[h.key]
    if h.fn == STALL_FN and h.sf and m and valid(m.b) and clock - (P.pPlace[h.key] or -1e9) >= STALL_PLACE_EVERY then
      local okO, own = pcall(function() return math.tointeger(tonumber(m.b:getStallOwnerFamilyID())) end)
      if okO and own == h.sf then
        P.pPlace[h.key] = clock
        local okT, took, detail = pcall(stallPlace, m.b)
        if not okT or took ~= nil then bump((okT and took) and "pPlaceTaken" or "pPlaceFailed"); log("player's stall %s (family %d) stood on a free place here: %s", h.key, h.sf, okT and tostring(detail) or tostring(took)) end
      end
    end
  end
  -- 3) the game's call for a host's stall missing here, only when the owners here are the host's (a takeover first)
  if #pend == 0 and not ownUneq then
    for _, h in ipairs(list) do
      local mid = "P|" .. h.key
      if h.fn == STALL_FN and h.sf and not have[h.key] then
        local gs = P.pGame[mid]
        if not gs or clock - gs.t >= (gs.n < 3 and STALL_FAM_EVERY or STALL_FAM_SLOW) then
          local okW, wp, why = pcall(stallWorkplace, S, h)
          if okW and wp and P.regionHeld(S, wp) then bump("pGameHeld")
          elseif okW and wp then
            gs = gs or { n = 0 }; gs.n = gs.n + 1; gs.t = clock; P.pGame[mid] = gs
            local okH, back = pcall(P.stallHold, S, wp, { h.sf })
            local okC, eC = pcall(function() wp:takeOverOrAddMarketStalls() end)
            if okH and back then pcall(back) end
            local okA, b = pcall(stallAt, S, h)
            if okA and b then bump("pGameCall"); log("player's stall %s set up here by this copy's game at the host's place (the rule's call on family %d's workplace, try %d)", h.key, h.sf, gs.n); newHereNow(b)
            else
              -- (a takeover instead: the family's stall is not the host's: cleared again)
              local r = S.eng:getRegionByPos({ X = h.x + 0.0, Y = h.y + 0.0, Z = (h.z or 0) + 0.0 }, false)
              local F = valid(r) and r.workerFamilies[h.sf + 1]
              local st = F and F.familyStall
              if valid(st) then local okX = pcall(stallClear, st, h.sf); bump("pTakeoverCleared") end
              log("player's stall %s: the game's call on family %d's workplace set nothing up at the host's place (%s; try %d)", h.key, h.sf, okC and "called" or tostring(eC), gs.n)
            end
          elseif not okW or not wp then sayOnce("pnowork:" .. mid, "player's stall %s: %s: not set up here (no make for the player's buildings)", h.key, tostring(okW and why or wp))
          end
        elseif gs.n == 3 then sayOnce("pslow:" .. mid, "player's stall %s: the game set nothing up at the host's place after 3 calls: tried every %d s from now (no make for the player's buildings)", h.key, STALL_FAM_SLOW) end
      end
    end
  end
  -- 4) a stall here the host lacks: logged once (no remove of a player's building)
  for _, m in ipairs(mine) do
    if m.fn == STALL_FN and not hostKeys[m.key] then sayOnce("ponly:" .. m.key, "player's stall %s is here and not on the host: left (no remove of a player's building)", m.key); bump("pOnlyHere") end
  end
end
local function friendRival(S, clock, per)
  local seen = {}
  for code, H in pairs(P.hostB) do
    if H.list and not stallCode(code) then
      if code == "P" and P.on.stallPlayer ~= false and S then local okP, eP = pcall(friendPlayerStalls, S, clock, per[code] or {}, H.list); if not okP then log("player's stalls: %s", tostring(eP)) end end
    elseif H.list then
      local mine = per[code] or {}
      local have, at, hostAt = {}, {}, {}
      for _, m in ipairs(mine) do have[m.key] = m; at[m.pos] = m end
      P.stallHad = P.stallHad or {}; P.stallMiss = P.stallMiss or {}; P.stallOnly = P.stallOnly or {}
      local hostStalls = false
      local pend = {}                                 -- (lane 82) THE OWNERS: this look's owner changes, applied after the loop
      for _, h in ipairs(H.list) do
        hostAt[h.pos] = h
        local m = have[h.key] or at[h.pos]
        if h.fn == STALL_FN then                                  -- (task 76e) see THE STALLS FOLLOW THE HOST
          P.stallHad[code .. "|" .. h.pos] = clock; hostStalls = true
          local mid = code .. "|" .. h.key
          P.stallCleared = P.stallCleared or {}; P.stallFam = P.stallFam or {}; P.stallPlaceT = P.stallPlaceT or {}
          if m and m.key ~= h.key and m.fn == STALL_FN then
            if P.on.rivalRemove and hostGives(m, code) then want(clock, seen, "remove", code, m.key, { m = m }); P.stallCleared[code .. "|" .. h.pos] = clock end
          elseif not m then
            local first = P.stallMiss[mid] or clock; P.stallMiss[mid] = first; seen["stallmiss:" .. mid] = true
            local cl = P.stallCleared[code .. "|" .. h.pos]                  -- (lane 82) a place the rule cleared: no wait
            -- (lane 82) STALLS OF THIS COPY'S OWN: no wait; THE HOST'S OWN STALL: STALL_GAME_WAIT for this copy's game
            local wait = STALL_WAIT
            if P.on.stallBlock ~= false then wait = (P.on.stallHost ~= false and h.sf) and STALL_GAME_WAIT or 0 end
            local game = P.on.stallBlock ~= false and P.on.stallHost ~= false and h.sf and P.on.rivalMake and S
            local build = (clock - first >= wait or (cl and clock - cl < STALL_CLEARED))
            if game then
              -- (lane 82) THE GAME'S CALL: the family at work here: the game's own setup at the host's place, now
              P.stallGame = P.stallGame or {}
              local gs = P.stallGame[mid]
              local okW, wp, why = pcall(stallWorkplace, S, h)
              local heldR = okW and wp and P.regionHeld(S, wp)
              if heldR then build = false; bump("stallGameHeld")
              elseif okW and wp and (not gs or (gs.n < 3 and clock - gs.t >= STALL_FAM_EVERY)) then
                gs = gs or { n = 0 }; gs.n = gs.n + 1; gs.t = clock; P.stallGame[mid] = gs
                local okH, back = pcall(P.stallHold, S, wp, { h.sf })
                local okC, eC = pcall(function() wp:takeOverOrAddMarketStalls() end)
                if okH and back then pcall(back) end
                local okA, b = pcall(stallAt, S, h)
                if okA and b then
                  bump("stallGameCall"); newHereNow(b)              -- (lane 89, round 14) the host's values in this tick
                  local okO2, own2 = pcall(function() return math.tointeger(tonumber(b:getStallOwnerFamilyID())) end)
                  log("rival %s: the host's stall %s set up here by this copy's game at the host's place (the rule's call on family %d's workplace, try %d; its family here now %s)", code, h.key, h.sf, gs.n, okO2 and tostring(own2) or "?")
                else log("rival %s: the host's stall %s: the game's call on family %d's workplace set nothing up at the host's place (%s; try %d)", code, h.key, h.sf, okC and "called" or tostring(eC), gs.n) end
                build = false
              elseif okW and wp then build = gs.n >= 3 and clock - gs.t >= STALL_FAM_EVERY; why = "three calls of the game set nothing up at the host's place"
              elseif not okW then why = tostring(wp) end
              if build and not P.said["stallbuild:" .. mid .. "|" .. tostring(first)] then
                sayOnce("stallbuild:" .. mid .. "|" .. tostring(first), "rival %s: the host's stall %s is made by the rule (a building, not the game's own stall): %s", code, h.key, tostring(why)); bump("stallRuleBuilt")
              end
            end
            if build and P.on.rivalMake then want(clock, seen, "make", code, h.key, { h = h }) end
          elseif m.key == h.key and P.on.stallFamily ~= false and valid(m.b) then
            -- (lane 82) A STALL MADE HERE: this copy's stall with no family where the host's has one
            local okO, own = pcall(function() return math.tointeger(tonumber(m.b:getStallOwnerFamilyID())) end)
            local tr = P.stallFam[mid]
            P.stallMis = P.stallMis or {}
            local desired = h.sf or -1
            if okO and own ~= -1 and own ~= desired then
              -- (lane 82) THE OWNERS: another family here than the host's (or none on the host), for STALL_OWN_WAIT s
              local f0 = P.stallMis[mid] or clock; P.stallMis[mid] = f0
              if clock - f0 >= STALL_OWN_WAIT then local go, t = ownTry(mid, clock); if go then pend[#pend + 1] = { m = m, h = h, own = own, desired = desired, mid = mid, t = t } end end
            elseif okO then P.stallMis[mid] = nil; if P.ownTry then P.ownTry[mid] = nil end end
            if not h.sf then
              -- (no family on the host: nothing to give)
            elseif okO and own == -1 and (not tr or clock - tr.t >= (tr.n < 3 and STALL_FAM_EVERY or STALL_FAM_SLOW)) then
              tr = tr or { n = 0 }; tr.n = tr.n + 1; tr.t = clock; P.stallFam[mid] = tr
              local okG, good, detail = pcall(stallGive, m.b, h.sf)
              bump((okG and good) and "stallFamGiven" or "stallFamFailed")
              P.stallGiveLogs = P.stallGiveLogs or {}; local gl = (P.stallGiveLogs[mid] or 0) + 1; P.stallGiveLogs[mid] = gl
              if gl <= 5 or gl % 20 == 0 then
                log("rival %s: the stall %s had no family here, the host's family %d: %s (%s; try %d)", code, h.key, h.sf,
                  (okG and good) and "given" or "NOT given", okG and tostring(detail) or tostring(good), tr.n)
              end
              if okG and good then own = h.sf end
            end
            if okO and h.sf and own == h.sf then
              P.stallFam[mid] = nil
              -- its marketplace place, on its own state at each look (at most every STALL_PLACE_EVERY s)
              if clock - (P.stallPlaceT[mid] or -1e9) >= STALL_PLACE_EVERY then
                P.stallPlaceT[mid] = clock
                local okT, took, detail = pcall(stallPlace, m.b)
                if not okT or took ~= nil then
                  bump((okT and took) and "stallPlaceTaken" or "stallPlaceFailed")
                  log("rival %s: the stall %s (family %d) stood on a free marketplace place here: %s", code, h.key, h.sf, okT and tostring(detail) or tostring(took))
                end
              end
            end
          end
        elseif m then
          -- the same building, or another type at the same place: the upgrades the host's has and this one lacks
          local miss = missing(h.u, m.u)
          -- (lane 87) LANE 76'S DIAGNOSIS (lane 83's run A, the house 8@9639,7581: upgradesDone 1 on the host, 2 here
          -- for 16 days): a rival AI's own level upgrade on the host leaves its house's earlier extension (101, the
          -- chicken coop) out of the house's list, while this copy's BeginUpgrade appends to the old list. This module
          -- only added what the host's list has more; an id this copy has beyond the host's list stayed. The host's
          -- list is the referee: such an id is dropped from this copy's list after the rival rule's usual wait
          -- (RIVAL_AFTER; the world module's settle-field check looks again about 3 s after a difference). Only when
          -- this copy lacks nothing of the host's list (the upgrade first), and only for the same building type.
          local extra = (#miss == 0 and P.on.rivalDrop ~= false) and missing(m.u, h.u) or {}
          if #extra > 0 and m.key == h.key then want(clock, seen, "drop", code, h.key, { h = h, m = m, extra = extra }) end
          if #miss > 0 then
            if P.on.rivalUpgrade then want(clock, seen, "upgrade", code, h.key, { h = h, m = m, miss = miss }) end
          elseif m.key ~= h.key then sayOnce("type:" .. code .. h.key, "rival %s: %s on the host is %s here and no upgrade explains it: left as it is", code, h.key, m.key) end
        elseif PLOT_FN[h.fn] then sayOnce("plot:" .. code .. h.key, "rival %s: %s on the host is a %s (a drawn plot): not made here", code, h.key, PLOT_FN[h.fn])
        elseif h.t == 100 or h.t == 483 then sayOnce("own:" .. code .. h.key, "rival %s: %s would belong to the lord that places it: not made here", code, h.key)
        elseif P.on.rivalMake then want(clock, seen, "make", code, h.key, { h = h }) end
      end
      -- (lane 82) THE OWNERS: the clears first, then the gives
      for _, q in ipairs(pend) do
        local okC, good, detail = pcall(stallClear, q.m.b, q.own)
        bump((okC and good) and "stallOwnCleared" or "stallOwnClearFailed")
        if ownLog(q.t) then log("rival %s: the stall %s has family %d here, the host's %s: %s (%s; try %d)", code, q.h.key, q.own, q.desired >= 0 and tostring(q.desired) or "none",
          (okC and good) and "cleared" or "NOT cleared", okC and tostring(detail) or tostring(good), q.t.n) end
      end
      for _, q in ipairs(pend) do
        if q.desired >= 0 then
          local okG, good, detail = pcall(stallGive, q.m.b, q.desired)
          bump((okG and good) and "stallOwnGiven" or "stallOwnGiveFailed")
          if ownLog(q.t) then log("rival %s: the stall %s given the host's family %d: %s (%s; try %d)", code, q.h.key, q.desired, (okG and good) and "given" or "NOT given", okG and tostring(detail) or tostring(good), q.t.n) end
        end
      end
      if P.on.rivalRemove then
        -- A building leaves the host's list when the rival removes it, but also when its region changes hands or
        -- when a list comes short. So nothing is removed unless the host still gives that building's region to this
        -- lord (the events module's owner line), and never more than MAX_REMOVE buildings of a lord at one look.
        local gone = {}
        for _, m in ipairs(mine) do
          if not hostAt[m.pos] and not PLOT_FN[m.fn] then
            if m.fn ~= STALL_FN then gone[#gone + 1] = m
            else                                              -- (task 76e) a stall the host lost a moment ago, or has had no stall at
              local had = P.stallHad[code .. "|" .. m.pos]       --   that place for STALL_WAIT s (while it lists stalls)
              local oid = code .. "|" .. m.key
              local first = P.stallOnly[oid] or clock; P.stallOnly[oid] = first; seen["stallonly:" .. oid] = true
              if (had and clock - had < STALL_KEEP) or (hostStalls and clock - first >= (tonumber(P.cfg and P.cfg.stallForeign) or STALL_FOREIGN)) then gone[#gone + 1] = m end
            end
          end
        end
        if #gone > MAX_REMOVE then
          sayOnce("many:" .. code .. #gone, "rival %s: %d of his buildings here are not in the host's list at once: none is removed (a region changed hands, or a short list)", code, #gone)
        else
          for _, m in ipairs(gone) do
            if hostGives(m, code) then want(clock, seen, "remove", code, m.key, { m = m })
            else sayOnce("held:" .. code .. m.key, "rival %s: %s is not in the host's list, but the host does not give its region to %s (any more): not removed", code, m.key, code) end
          end
        end
      end
    end
  end
  for id in pairs(P.since) do if not seen[id] then P.since[id] = nil; P.tries[id] = nil end end
  for id in pairs(P.stallMiss or {}) do if not seen["stallmiss:" .. id] then P.stallMiss[id] = nil; if P.stallGame then P.stallGame[id] = nil end end end
  for id in pairs(P.stallOnly or {}) do if not seen["stallonly:" .. id] then P.stallOnly[id] = nil end end
end

local function tried(job, clock) local tr = P.tries[job.id]; if not tr then tr = { n = 0 }; P.tries[job.id] = tr end; tr.n = tr.n + 1; tr.t = clock end
-- (lane 64, task 64d3) the family ids a building has at work (assignedFamilyIDs), rising; read in the tick of use
local function familiesOf(b, list)
  local t = {}
  pcall(function()
    local a = b[list or "assignedFamilyIDs"]
    for j = 1, #a do local v = a[j]; if type(v) ~= "number" then v = un(v) end; v = math.tointeger(tonumber(v)); if v then t[#t + 1] = v end end
  end)
  table.sort(t)
  return t
end
local function regionOwnerAt(S, h)
  local ok, code = pcall(function() local r = S.eng:getRegionByPos({ X = h.x + 0.0, Y = h.y + 0.0, Z = h.z + 0.0 }, false); return valid(r) and ownerCode(S, r.ownerPawn) or "-" end)
  return ok and code or "?"
end

-- one upgrade of a building, the way the game's own request pump does it (BeginUpgrade for building upgrades,
-- changeArtisanType / ChangeExtension for a house's workshop / backyard); nil = not now
local function doUpgrade(S, job)
  local b = job.m.b
  if not valid(b) then return false, "the building is gone" end
  local busy = false; pcall(function() busy = b.isBeingUpgraded or not b.Data.constructed end)
  if busy then return nil end                            -- a site or an upgrade under way here: wait until it is finished
  local id = job.miss[1]; local how, note = "BeginUpgrade", ""
  local T = C.town
  local ok, e = pcall(T.quiet, function()
    if id >= 100 then
      if #b.Extensions < 1 then error("this house has no backyard here") end
      if ARTISAN[id] then
        how = "changeArtisanType"
        -- (lane 64, task 64d3) the rival's own change keeps the house's family at work on the host (its AI); the same
        -- call here cleared it (sessions l64pin17, l64pin18: assignedFamilyIDs 0 here for 28 to 33 s, 1 on the host).
        -- The families are read before the call and given back right after it, in the same tick (the facts module's
        -- worker line of the host then keeps them as the host has them)
        local before = familiesOf(b)
        -- (lane 64, the lead's call on rel-0.2.9-int20, the advisor: log only) the game's own call moves families: it
        -- reassigns every family of the house's occupantFamilyIDs (+1038h) to the house (4d2c9dc, reassignFamily) and
        -- runs the region's job pass (4c6ed30), both in the call; assignFamily drops a carrier's module-given cart there
        -- (lane 88's l88S17: 4C5B377 in the same frame). The line names the occupants and the families after the call
        local occ = familiesOf(b, "occupantFamilyIDs")
        b:changeArtisanType(id - 100)
        -- (lane 64, the lead's call on rel-0.2.9-int6, item 1; sitting l64yr1) what the call met: l64pin32's house had no
        -- worker family here at the call (the host's AI put its family to work with the change itself)
        local fa = familiesOf(b)
        note = "; families before: " .. (#before > 0 and table.concat(before, ",") or "none") .. ", occupants: " .. (#occ > 0 and table.concat(occ, ",") or "none")
          .. ", families after: " .. (#fa > 0 and table.concat(fa, ",") or "none")
        if #before > 0 and T.fixFamilies then
          local after = familiesOf(b)
          if table.concat(after, ",") ~= table.concat(before, ",") then
            -- (lane 82, the whole class) an artisan's workshop sets stalls up: the same hold as the facts module's
            local okH, back = pcall(P.stallHold, C.s, b, before)
            local okF, r = pcall(T.fixFamilies, b, before, "people artisan")
            if okH and back then pcall(back) end
            note = "; its family " .. table.concat(before, ",") .. " given back: " .. tostring(okF and r or ("error " .. tostring(r)))
            bump(okF and r == "ok" and "b_artisanKept" or "b_artisanKeptFailed")
          end
        end
      else how = "ChangeExtension"; b:ChangeExtension(0, id - 100) end
    else b:BeginUpgrade(id) end
  end)
  if not ok then return false, how .. "(" .. id .. ") failed: " .. tostring(e) end
  -- (lane 87, round 3) the scene module reads this building first in the next frame (the upgrade's pieces)
  local Qs = rawget(C, "scene"); if Qs and Qs.changedHere then pcall(Qs.changedHere, b) end
  -- (lane 64, item 1's diagnostics) when this copy upgraded the building: the facts module's worker rule logs every
  -- step for it in the 90 s after (F.upgAgo)
  P.upgT = P.upgT or {}; P.upgT[tostring(job.key)] = os.clock()
  return true, how .. "(" .. id .. ")" .. note
end

-- (lane 87) the ids of job.extra taken out of this copy's building's upgradesDone, the rest kept in their order. The
-- building is the look's (checked valid here, in the tick of use); the list is read count first (never past its end).
-- upgradesDone is a list of one-byte numbers (coop_snap.lua reads it at stride 1); the mod's other rewrites (Empty,
-- then each entry appended: coop_x_jobs.lua, coop_cart_stands.lua) are of struct and object lists. So the write is
-- first tried on the first entry, written back to its own value and read back: if the mod loader refuses that, the
-- list is left untouched (an emptied list would make the next look begin upgrades the house already has). Then the
-- list is emptied, the kept ids appended in their order, and the whole list read back and compared.
local function sameIds(x, y)
  if #x ~= #y then return false end
  for i = 1, #x do if x[i] ~= y[i] then return false end end
  return true
end
local function doDrop(S, job)
  local b = job.m.b
  if not valid(b) then return false, "the building is gone" end
  local okR, have = pcall(upgIds, b)
  if not okR then return false, "the list could not be read: " .. tostring(have) end
  local left = {}; for _, id in ipairs(job.extra) do left[id] = (left[id] or 0) + 1 end
  local keep, dropped = {}, {}
  for _, id in ipairs(have) do
    if (left[id] or 0) > 0 then left[id] = left[id] - 1; dropped[#dropped + 1] = id else keep[#keep + 1] = id end
  end
  if #dropped == 0 then return true, "nothing to drop now", false end   -- (the look's list was older than the house's)
  local a = b.upgradesDone
  local okT, eT = pcall(function() a[1] = have[1] end)              -- #have >= 1 here (an id was found to drop)
  local okB, back = pcall(upgIds, b)
  if not (okT and okB and sameIds(back, have)) then
    return false, string.format("a write of the first entry to itself was refused (%s); the list is left as it is: %s", tostring(eT), okB and table.concat(back, ".") or tostring(back))
  end
  local ok, e = pcall(function()
    a:Empty()
    for i, id in ipairs(keep) do a[i] = id end
  end)
  local okN, now = pcall(upgIds, b)
  if not (ok and okN and sameIds(now, keep)) then
    -- the old list put back (the same calls; best effort), so that no upgrade the house has is begun again
    local okP = pcall(function() a:Empty(); for i, id in ipairs(have) do a[i] = id end end)
    local okA, after = pcall(upgIds, b)
    return false, string.format("the list could not be written (%s): it read %s; the old list put back: %s, it reads %s", tostring(e),
      okN and table.concat(now, ".") or tostring(now), okP and "yes" or "no", okA and table.concat(after, ".") or tostring(after))
  end
  return true, string.format("dropped %s, now %s", table.concat(dropped, "."), #keep > 0 and table.concat(keep, ".") or "-"), true
end

local function finishJob(S, clock, cur, status)
  local job = cur.job; local T = C.town
  local okay = status == "ok"
  local detail = tostring(status)
  if okay and job.kind == "make" then
    local h = job.h
    local b = T.findB(job.madeT or h.t, h.x, h.y)
    local own = b and ownerCode(S, b.ownerPawn) or "no building"
    detail = string.format("owner %s, %s", own, b and (b.Data.constructed and "built" or "a site") or "-")
    if own ~= job.code then
      okay = false; bump("b_wrongOwner")
      log("rival %s: %s was made here but belongs to %s: making is switched off", job.code, job.key, own)
      P.on.rivalMake = false
      if b and own == "P" then pcall(function() T.inject("DEMOLISH", string.format("%d,%.0f,%.0f,%.0f", job.madeT or h.t, h.x, h.y, h.z), "people") end) end
    end
    -- (lane 64, the lead's list of the night, item 2) the new site into the facts module's list in this tick, the host's
    -- own settings of it (its priority) written now when they came already (coop_facts.lua F.newHere)
    if okay and b then local Fm = rawget(C, "facts"); if Fm and Fm.newHere then pcall(Fm.newHere, b) end end
  end
  if job.kind == "make" then log("rival %s: %s is on the host and was missing here: %s (%s; %.1f s after the difference was seen)", job.code, job.key, okay and "made" or "NOT made", detail, clock - job.since)
  else log("rival %s: %s is gone on the host: %s here (%s; %.1f s after the difference was seen)", job.code, job.key, okay and "removed" or "NOT removed", detail, clock - job.since) end
  bump((job.kind == "make" and "b_made" or "b_removed") .. (okay and "" or "Failed"))
  P.queued[job.id] = nil
end

-- one job handed to the town module (its own action, through the helper lord); nil when it could not be handed over
local function inject(job, act, fields)
  local ok, id, st = pcall(C.town.inject, act, fields, "people")
  if ok then return id, st end
  P.queued[job.id] = nil
  log("rival %s: the town module could not take %s for %s: %s", job.code, act, job.key, tostring(id))
end

local function runJobs(S, clock)
  local T = C.town; if not (T and T.inject and T.results) then return end
  -- (lane 87) the drops first: they use no helper lord and no town line, so they wait neither for a job in flight (up
  -- to 12 s below) nor behind a player's action (the owner's bar is 3 s)
  local d = 1
  while d <= #P.jobs do
    local job = P.jobs[d]
    if job.kind == "drop" then                                -- an id this copy has beyond the host's list
      local ok, how, did = doDrop(S, job)
      table.remove(P.jobs, d); P.queued[job.id] = nil; tried(job, clock)
      log("rival %s: %s has upgrade(s) %s here and not on the host: %s (%s)", job.code, job.key, table.concat(job.extra, "."), ok and (did and "dropped here" or "none to drop") or "NOT dropped", tostring(how))
      bump(ok and (did and "b_dropped" or "b_dropNone") or "b_dropFailed")
    else d = d + 1 end
  end
  local cur = P.cur
  if cur then
    local st = T.results[cur.id]
    if st == nil or st == "queued/pending" then
      if clock - cur.t < 12.0 then return end
      st = "no answer from the town module in 12 s"
    end
    P.cur = nil
    finishJob(S, clock, cur, st)
  end
  local i = 1
  while i <= #P.jobs do
    local job = P.jobs[i]
    if job.kind == "upgrade" then
      if C.traceF then C.trace("people:doUpgrade " .. tostring(job.key)) end   -- (lane 47, round three: test switch only)
      -- (lane 76, task 76h) an upgrade can bring animals (goats 28, pigs 27: two each, measured). The facts module owns
      -- a town's animal count and may have made the host's new animals here already: it takes those back now, in the
      -- same tick as the call that brought the real ones (coop_facts.lua liveTakeBack; sessions l76q, l76s: 4 where
      -- the host had 2). The town's count before and after the call is logged: the measure of when the game makes them.
      local reg, before, after, back
      -- (lane 64, task 64d) the job's building is kept from the rival scan (up to 120 s): valid() first (the guard of
      -- kept handles), then its region; doUpgrade asks valid() again before its call
      if valid(job.m.b) then pcall(function() reg = job.m.b.Region; if valid(reg) then before = reg:getTotalLivestockCount() end end) end
      local ok, how = doUpgrade(S, job)
      if ok and before then
        pcall(function()
          after = reg:getTotalLivestockCount()
          local Fm = rawget(C, "facts")
          if Fm and Fm.liveUpgraded then back = Fm.liveUpgraded(S, reg) end
        end)
        if after ~= before or (back or 0) > 0 then how = string.format("%s; the town's animals %d before the call, %s after; %d made here before taken out", tostring(how), before, tostring(after), back or 0) end
      end
      -- (task 76e) the storage counters of the building: recounted now and for 2 s (coop_facts.lua F.recountSoon)
      if ok then
        local Fm = rawget(C, "facts")
        if Fm and Fm.recountSoon then pcall(Fm.recountSoon, job.m.b, 2.0) end
        -- (lane 87, cure 1) the host's work fraction of the upgrade held in this tick (coop_x_values.lua V.begun)
        local Vv = rawget(C, "values")
        if Vv and Vv.begun then pcall(Vv.begun, job.m.b) end
      end
      if ok ~= nil then
        table.remove(P.jobs, i); P.queued[job.id] = nil; tried(job, clock)
        log("rival %s: %s has upgrade %d on the host and not here: %s (%s)", job.code, job.key, job.miss[1], ok and "started here" or "NOT started", tostring(how))
        bump(ok and "b_upgraded" or "b_upgradeFailed")
      elseif clock - job.since > 120.0 then table.remove(P.jobs, i); P.queued[job.id] = nil; P.since[job.id] = nil   -- still a site here: looked at again later
      else i = i + 1 end
    elseif T.pend or #T.aq > 0 then i = i + 1               -- the helper lord is busy with a player's action: those go first
    else
      table.remove(P.jobs, i)
      local id, st
      if job.kind == "make" then
        local h = job.h
        local own = regionOwnerAt(S, h)
        if own ~= job.code then
          sayOnce("region:" .. job.id, "rival %s: %s stands in a region that is held by %s here: not made yet", job.code, job.key, own)
          P.queued[job.id] = nil; P.since[job.id] = clock    -- looked at again after the usual wait
        elseif h.fn == HOUSE_FN then
          local lot = P.lots[job.code .. "|" .. job.key]
          if not lot then
            if clock - (P.lotAsked[job.id] or -1e9) > 10.0 then P.lotAsked[job.id] = clock; A.send(string.format("V ASK %s %s", job.code, job.key)); bump("lot_asked") end
            P.queued[job.id] = nil                            -- queued again by the next look, when the lot is here
          else
            tried(job, clock); job.madeT = 3                  -- a new house is level 1 (type 3); its level follows as an upgrade
            id, st = inject(job, "HOUSE", lot)
          end
        else
          tried(job, clock)
          id, st = inject(job, "BUILD", string.format("%d,%.2f,%.2f,%.2f,%.1f", h.t, h.x, h.y, h.z, h.yaw))
        end
      else
        local m = job.m
        tried(job, clock)
        id, st = inject(job, "DEMOLISH", string.format("%d,%.0f,%.0f,%.0f", m.t, m.x, m.y, m.z))
      end
      if id then P.cur = { job = job, id = id, t = clock }; return end
    end
  end
end

-- ================================================================ lane 42: the rival lords' roads
-- A rival's AI draws roads on the host only (its AI is off on a friend). Measured (lane 42, base): the engine's road
-- list 77 / 75 after 40 days; two rival buildings stood by a road on the host and by none on the friend
-- (snappedToRoad 1 / 0, connectedRoadPoints 1 / 0). The host names every road that lies in a rival lord's region
-- (the road's regionA or regionB is held by a lord other than the player, not bandits), by its two ends:
--   host -> friends   V D <roads> <first in this line> <ax,ay,bx,by=x,y,z|x,y,z|...;...>       (ends in 10 cm)
--                     when the list changes and every KEY s
-- A friend that lacks a road for RIVAL_AFTER s draws it with the town module's own ROAD (the helper lord's
-- setRoadMode, roadPoints, the draft spline, commitRoad: what a player's road replays), three tries 20 s apart.
-- A road the friend has and the host does not is left alone (a rival does not remove roads in the measured runs).
local ROAD_EVERY = 0.5   -- (lane 83, round 8: was 2.0; with the friend's look once a second a rival's new road came 3.6-3.9 s late, l83r22a en roads; the list is read from a cache of each road, so a look is cheap)
local function roadInfo(S, r)
  if not valid(r) then return nil end
  local ok, res = pcall(function()
    if r.isBlueprint or r.isBorder or r.roadType == 3 then return nil end   -- castle plans, borders: not a road of a town
    local sp = r.Spline; local n = sp:GetNumberOfSplinePoints(); if n < 2 then return nil end
    -- the region a road lies in: by its first point (a town road's regionA / regionB are not set: measured "?")
    local p0 = sp:GetLocationAtSplinePoint(0, 1)
    local g = S.eng:getRegionByPos({ X = p0.X + 0.0, Y = p0.Y + 0.0, Z = p0.Z + 0.0 }, false)
    local code = valid(g) and ownerCode(S, g.ownerPawn) or "-"
    if not code:match("^A%d+$") then return nil end
    local pts = {}
    for i = 0, n - 1 do local v = sp:GetLocationAtSplinePoint(i, 1); pts[#pts + 1] = string.format("%.2f,%.2f,%.2f", v.X, v.Y, v.Z) end
    local a = sp:GetLocationAtSplinePoint(0, 1); local z = sp:GetLocationAtSplinePoint(n - 1, 1)
    return { code = code, ax = a.X, ay = a.Y, bx = z.X, by = z.Y, pts = table.concat(pts, "|"),
             key = string.format("%d,%d,%d,%d", math.floor(a.X / 10 + 0.5), math.floor(a.Y / 10 + 0.5), math.floor(z.X / 10 + 0.5), math.floor(z.Y / 10 + 0.5)) }
  end)
  if ok then return res end
end
-- (cost, measured in a3: re-reading every road's spline every 2 s cost the host 0.7 ms a frame, and the whole list
-- repeated every 60 s 300 bytes a second. So a road is read once, by its address and name, and again only every
-- ROAD_FULL s (a region may change hands); the whole list is repeated every ROAD_KEY s and when a friend asks.)
local ROAD_FULL, ROAD_KEY = 60.0, 300.0
local function hostRoads(S, clock)
  local list = {}; local arr = S.eng.roads; local n = #arr
  local full = clock - (P.tFullD or -1e9) >= ROAD_FULL; if full then P.tFullD = clock; P.roadC = {} end
  P.roadC = P.roadC or {}
  local seen = {}
  for i = 1, n do
    local r = un(arr[i])
    if valid(r) then
      local a = addr(r); local okN, nm = pcall(function() return r:GetFName():ToString() end); local id = a and (a .. ":" .. (okN and tostring(nm) or "?")) or nil
      local e = id and P.roadC[id]
      if e == nil then e = roadInfo(S, r) or false; if id then P.roadC[id] = e end end
      if id then seen[id] = true end
      if e then list[#list + 1] = e.key .. "=" .. e.pts end
    end
  end
  for id in pairs(P.roadC) do if not seen[id] then P.roadC[id] = nil end end
  table.sort(list)
  local sig = table.concat(list, ";")
  local key = clock - (P.tKeyD or -1e9) >= ROAD_KEY
  if sig == P.sentD and not key then return end
  if sig ~= P.sentD then bump("d_sent") end
  P.sentD = sig; if key then P.tKeyD = clock end
  local i = 1
  repeat
    local buf, len, first = {}, 0, i
    while i <= #list and (len == 0 or len + #list[i] + 1 <= 3000) do buf[#buf + 1] = list[i]; len = len + #list[i] + 1; i = i + 1 end
    A.send(string.format("V D %d %d %s", #list, first, #buf > 0 and table.concat(buf, ";") or "-"))
  until i > #list
end
local function friendRoads(S, clock)
  local T = C.town; local D = P.hostD
  if not (D and D.list and T and T.findRoad and T.inject and T.results) then return end
  -- one road at a time through the town module (the helper lord); the one under way first
  if P.curD then
    local st = T.results[P.curD.id]
    if (st == nil or st == "queued/pending") and clock - P.curD.t < 12.0 then return end
    log("rival road %s: missing here, drawn with the town module's ROAD: %s (%.1f s after it was seen)", P.curD.key, tostring(st or "no answer in 12 s"), clock - P.curD.since)
    bump((st == "ok") and "d_made" or "d_failed"); P.curD = nil
  end
  if T.pend or #(T.aq or {}) > 0 or P.cur then return end   -- the helper is busy (a player's action, a rival building)
  P.sinceD = P.sinceD or {}; P.triesD = P.triesD or {}
  local seen = {}
  for _, e in ipairs(D.list) do
    seen[e.key] = true
    local okF, r = pcall(T.findRoad, e.ax, e.ay, e.bx, e.by)
    if okF and r then P.sinceD[e.key] = nil; P.triesD[e.key] = nil
    else
      P.sinceD[e.key] = P.sinceD[e.key] or clock
      local tr = P.triesD[e.key] or { n = 0, t = -1e9 }
      if clock - P.sinceD[e.key] >= RIVAL_AFTER and tr.n < TRIES and clock - tr.t >= TRY_AGAIN then
        tr.n = tr.n + 1; tr.t = clock; P.triesD[e.key] = tr
        local ok, id = pcall(T.inject, "ROAD", e.pts, "people")
        if ok and id then P.curD = { id = id, key = e.key, t = clock, since = P.sinceD[e.key] }; return end
        log("rival road %s: the town module could not take ROAD: %s", e.key, tostring(id))
      elseif tr.n >= TRIES then sayOnce("road:" .. e.key, "rival road %s: drawn %d times and still missing here: given up", e.key, TRIES) end
    end
  end
  for k in pairs(P.sinceD) do if not seen[k] then P.sinceD[k] = nil end end
end
-- lane 42 round two: a rival building's link to its road (SMBuildingMaster.snappedToRoad). Measured: 18@9400,7460 is
-- linked to the road 92473,77245-97112,73862 on the host and to none on the friend, from the friend's load on; the
-- road itself is on both copies (content probe). The host names each rival building's road by its ends with the road
-- list (V K <bkey>=<ax,ay,bx,by>;... on change and every ROAD_KEY s); a friend whose building has no road link there
-- sets it to its own road with those ends (an object property, written as the game keeps it; only on a building still
-- in this copy's list and in a region, only when the road is found).
local function hostLinks(S, clock, per)
  if clock - (P.tLinks or -1e9) < 5.0 then return end; P.tLinks = clock   -- every 5 s (the scan runs every 0.5 s)
  local items = {}
  for code, list in pairs(per or {}) do
    for _, e in ipairs(list) do
      pcall(function()
        if not valid(e.b) then return end   -- (lane 47 round four) the old way's scan lists span several ticks
        local r = e.b.snappedToRoad
        if valid(r) then
          local sp = r.Spline; local n = sp:GetNumberOfSplinePoints()
          local a = sp:GetLocationAtSplinePoint(0, 1); local z = sp:GetLocationAtSplinePoint(n - 1, 1)
          items[#items + 1] = string.format("%s=%.0f,%.0f,%.0f,%.0f", e.key, a.X, a.Y, z.X, z.Y)
        end
      end)
    end
  end
  table.sort(items)
  local sig = table.concat(items, ";")
  if sig == P.sentK and clock - (P.tKeyK or -1e9) < ROAD_KEY then return end
  P.sentK = sig; P.tKeyK = clock
  local i = 1
  repeat
    local buf, len = {}, 0
    while i <= #items and (len == 0 or len + #items[i] + 1 <= 3000) do buf[#buf + 1] = items[i]; len = len + #items[i] + 1; i = i + 1 end
    A.send("V K " .. (#buf > 0 and table.concat(buf, ";") or "-"))
  until i > #items
end
local function friendLinks(S, per)
  local now = os.clock(); if now - (P.tLinksF or -1e9) < 2.0 then return end; P.tLinksF = now
  local T = C.town; local K = P.hostK
  if not (K and T and T.findRoad) then return end
  local mine = {}
  for _, list in pairs(per or {}) do for _, e in ipairs(list) do mine[e.key] = e end end
  for key, ends in pairs(K) do
    local e = mine[key]
    if e and valid(e.b) then
      pcall(function()
        if valid(e.b.snappedToRoad) or not valid(e.b.Region) then return end
        local r = T.findRoad(ends[1], ends[2], ends[3], ends[4])
        -- (the town module's road index is built a slice at a time after a load: a7 linked 2 min late; so the
        -- world's road list is looked through too, by the two ends within 3 m)
        if not valid(r) then
          local arr = S.eng.roads
          for i = 1, #arr do
            local x = un(arr[i])
            if valid(x) then
              local ok, hit = pcall(function()
                local sp = x.Spline; local n = sp:GetNumberOfSplinePoints(); if n < 2 then return false end
                local a = sp:GetLocationAtSplinePoint(0, 1); local z = sp:GetLocationAtSplinePoint(n - 1, 1)
                local function near(p, qx, qy) return math.abs(p.X - qx) < 300 and math.abs(p.Y - qy) < 300 end
                return (near(a, ends[1], ends[2]) and near(z, ends[3], ends[4])) or (near(a, ends[3], ends[4]) and near(z, ends[1], ends[2]))
              end)
              if ok and hit then r = x; break end
            end
          end
        end
        if valid(r) then e.b.snappedToRoad = r; bump("k_linked"); log("rival building %s linked to its road here, as on the host", key) end
      end)
    end
  end
end
local function onLinkLine(w)
  P.hostK = P.hostK or {}
  for key, a, b, c, d in (w[5] or ""):gmatch("([%d]+@%-?%d+,%-?%d+)=(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+)") do
    P.hostK[key] = { tonumber(a), tonumber(b), tonumber(c), tonumber(d) }
  end
end
-- lane 42 round two: the trade screen's log (RTSMultiEngineCPP.tradeLog: fromBuilding, toBuilding, fromRegionIndex,
-- toRegionIndex, goodType, goodAmt, priceTotal, daysTotal, traderName, isImport; t_ext.lua). Measured: each copy logs its
-- own merchants' trades (host 48 records, friend 49, the last ones other trades on other days). The host sends its
-- whole log when it changes (looked at every 2 s). The screen filters by region after the log is rebuilt.
--   V T <records> <first in this line> <from>,<to>,<fromIdx>,<toIdx>,<good>,<amt>,<price>,<day>,<trader>,<import 1|0>;...
--   from / to = a building key (its comma written "/") or "-"; trader = the name, "-" for none
-- A friend whose log differs from the host's rebuilds it with its own buildings for the host's building keys.
local function bkeyOrDash(o) if not valid(o) then return "-" end; local ok, k = pcall(bkey, o); return ok and (k:gsub(",", "/")) or "-" end   -- (a key's comma as "/": the record is comma-separated)
local function logRec(r)
  local tn = "-"; pcall(function() tn = r.traderName:ToString() end); if tn == "" or tn == "None" then tn = "-" end
  return string.format("%s,%s,%d,%d,%d,%d,%d,%d,%s,%d", bkeyOrDash(r.fromBuilding), bkeyOrDash(r.toBuilding), r.fromRegionIndex, r.toRegionIndex,
    r.goodType, r.goodAmt, r.priceTotal, r.daysTotal, (tn:gsub("[%s,;]", "_")), r.isImport and 1 or 0)
end
local function logList(S)
  local t = {}; local arr = S.eng.tradeLog; local n = #arr
  for i = 1, n do local ok, x = pcall(logRec, arr[i]); t[i] = ok and x or "?" end
  return t
end
local function hostLog(S, clock)
  local n = #S.eng.tradeLog
  local lastSig = n > 0 and (n .. ":" .. (select(2, pcall(logRec, S.eng.tradeLog[n])) or "?")) or "0"
  if lastSig == P.logSig and clock - (P.tKeyT or -1e9) < ROAD_KEY then return end
  P.logSig = lastSig; P.tKeyT = clock
  local list = logList(S)
  local i = 1
  repeat
    local buf, len, first = {}, 0, i
    while i <= #list and (len == 0 or len + #list[i] + 1 <= 3000) do buf[#buf + 1] = list[i]; len = len + #list[i] + 1; i = i + 1 end
    A.send(string.format("V T %d %d %s", #list, first, #buf > 0 and table.concat(buf, ";") or "-"))
  until i > #list
  bump("t_sent")
end
local function onLogLine(w)
  local n, first = tonumber(w[5]), tonumber(w[6]); if not (n and first) then return end
  local L = P.hostT; if not L then L = {}; P.hostT = L end
  if first == 1 then L.part = {} end
  if not L.part then return end
  if w[7] and w[7] ~= "-" then for x in w[7]:gmatch("[^;]+") do L.part[#L.part + 1] = x end end
  if #L.part >= n then
    if #L.part == n then L.list = L.part; L.dirty = true else bump("t_badLine") end
    L.part = nil
  end
end
local function friendLog(S)
  local L = P.hostT; if not (L and L.list) then return end
  local now = os.clock(); if not L.dirty and now - (P.tLogF or -1e9) < 0.25 then return end; P.tLogF = now; L.dirty = nil   -- (lane 83: at once on a line, else every 0.25 s; was 2 s) this copy's own trades are replaced too
  -- (cost: the whole list is read only when its length or last record changed here, or the host's list changed)
  local arr0 = S.eng.tradeLog; local n0 = #arr0
  local tip = n0 > 0 and (n0 .. ":" .. (select(2, pcall(logRec, arr0[n0])) or "?")) or "0"
  if tip == P.logTip and L.list == P.logList then return end
  P.logTip = tip; P.logList = L.list
  local mine = logList(S)
  local hs, ms = table.concat(L.list, ";"), table.concat(mine, ";")
  if ms == hs then return end
  -- after a rebuild a record can still read otherwise here (a building the host names that this copy does not have):
  -- the same host list and this copy's log unchanged since that rebuild = nothing to do (measured in a6: rebuilt
  -- every 2 s without this)
  if hs == P.logHost and ms == P.logMine then return end
  local byKey, buildings = {}, S.eng.buildingArr
  for i = 1, #buildings do
    local b = un(buildings[i])
    if valid(b) then local ok, k = pcall(bkey, b); if ok then byKey[k] = b end end
  end
  local arr = S.eng.tradeLog
  arr:Empty()
  for _, x in ipairs(L.list) do
    local f, t, fi, ti, g, a, pr, d, tn, imp = x:match("^([^,]+),([^,]+),(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+),([^,]+),([01])$")
    if f then
      local r = { fromRegionIndex = tonumber(fi), toRegionIndex = tonumber(ti), goodType = tonumber(g),
        goodAmt = tonumber(a), priceTotal = tonumber(pr), daysTotal = tonumber(d), isImport = imp == "1" }
      local from, to = byKey[(f:gsub("/", ","))], byKey[(t:gsub("/", ","))]
      if valid(from) then r.fromBuilding = from end
      if valid(to) then r.toBuilding = to end
      if tn ~= "-" then pcall(function() r.traderName = FName(tn) end) end
      arr[#arr + 1] = r
    end
  end
  P.logHost = hs; P.logMine = table.concat(logList(S), ";")
  if P.cfg and P.cfg.tradeTrace then log("trace TLOG ours %s -> %d", tostring(P.tlLen), #arr); P.tlLen = #arr end   -- (lane 83, test only)
  do local a2 = S.eng.tradeLog; local n2 = #a2; P.logTip = n2 > 0 and (n2 .. ":" .. (select(2, pcall(logRec, a2[n2])) or "?")) or "0" end
  bump("t_rebuilt")
  if (P.stats.t_rebuilt or 0) <= 5 then log("trade log rebuilt as the host's: %d records (this copy had %d)", #arr, #mine) end
end
local function onRoadLine(w)
  local n, first = tonumber(w[5]), tonumber(w[6])
  if not (n and first) then return end
  local D = P.hostD; if not D then D = {}; P.hostD = D end
  if first == 1 then D.part = {}; D.bad = false end
  if not D.part then return end
  if w[7] and w[7] ~= "-" then
    for s in w[7]:gmatch("[^;]+") do
      local key, pts = s:match("^([%d,%-]+)=(.+)$")
      local a1, a2, b1, b2 = (key or ""):match("^(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+)$")
      local fx, fy = (pts or ""):match("^(%-?[%d%.]+),(%-?[%d%.]+),")
      local lx, ly = (pts or ""):match("(%-?[%d%.]+),(%-?[%d%.]+),%-?[%d%.]+$")
      if a1 and fx and lx then D.part[#D.part + 1] = { key = key, pts = pts, ax = tonumber(fx), ay = tonumber(fy), bx = tonumber(lx), by = tonumber(ly) }
      else D.bad = true end
    end
  end
  if #D.part >= n then
    if D.bad or #D.part ~= n then bump("d_badLine"); log("rival roads: a list from the host could not be read (%d of %d): not taken", #D.part, n)
    else D.list = D.part end
    D.part = nil
  end
end

-- ================================================================ plug-in
local function guarded(what, fn, ...)
  if C.traceF then C.trace("people:" .. what) end          -- (lane 47, round three: test switch dev_trace.txt only)
  local ok, e = pcall(fn, ...)
  if not ok and P.lastErr ~= what .. ": " .. tostring(e) then P.lastErr = what .. ": " .. tostring(e); log("%s", P.lastErr); bump("err") end
end

local M = {}
function M.onWorld(S) fresh(S) end
function M.tick(S, clock)
  fresh(S)
  if rawget(C, "hold") or not valid(S.p1) or not valid(S.eng) then return end
  if S.role ~= "host" and S.role ~= "friend" then return end
  local host = S.role == "host"
  if P.on.grow then
    if host then pcall(wrapTownOut); guarded("growth", hostGrow, S, clock) else guarded("growth", friendGrow, S, clock) end
  end
  if not host and clock - P.tFam >= 1.0 then
    P.tFam = clock
    if P.on.families then guarded("families", friendFamilies, S, clock) end
    if P.on.members then guarded("members", friendMembers, S, clock) end
  end
  if P.on.rival then
    if P.scan then guarded("rival", scan, S)
    elseif clock - P.tRival >= (host and RIVAL_EVERY or RIVAL_EVERY_F) then   -- (lane 42: per role)
      P.tRival = clock
      guarded("rival", scan, S, function(per)
        if host then hostRival(S, os.clock(), per) else friendRival(S, os.clock(), per) end
        if P.on.rivalRoads then if host then guarded("rival links", hostLinks, S, os.clock(), per) else guarded("rival links", friendLinks, S, per) end end   -- lane 42
      end)
    end
    -- lane 42: the rival lords' roads (host: the list every 2 s; friend: one look a second)
    if P.on.rivalRoads and clock - (P.tRoad or 0) >= (host and ROAD_EVERY or 0.25) then   -- (lane 83: the friend looks every 0.25 s, was 1.0)
      P.tRoad = clock
      if host then guarded("rival roads", hostRoads, S, clock) else guarded("rival roads", friendRoads, S, clock) end
    end
    -- (lane 83, round 6) the trade screen's log on its own cadence: the host looks every 0.5 s (its last record only,
    -- the whole list when it changed), a friend at once on the host's line and every 0.25 s; it went with the roads
    -- (host 2 s, friend 1 s and 2 s): l83r15a, the friend's own trade showed in its log for up to 1.3 s, a count the
    -- host never had (en tradeLog 3 of 14 readings)
    if P.on.tradeLog and clock - (P.tTrade or 0) >= (host and 0.5 or 0.25) then
      P.tTrade = clock
      if host then guarded("trade log", hostLog, S, clock) else guarded("trade log", friendLog, S) end
    end
    -- (lane 83, round 7) TLHOLD (native 0.9.27): on a friend whose log is the host's (the carry on, the host's list in,
    -- exact mode) its own trades no longer enter its log at all; the host's line puts them in. Off when the carry is
    -- not live, so the log never freezes. A 2 s look sends ON again if it went off; a piece without it is not asked
    -- again in this world.
    if not host then pcall(function()
      local CP = rawget(C, "patch")
      if not (CP and CP.send and CP.status) then return end
      local want = P.on.tradeLog and P.hostT ~= nil and P.hostT.list ~= nil and CP.goodsOn and CP.goodsOn() and not P.tlNo and not (P.test and P.test.tlOff)
      if want and P.tlOn and clock - (P.tlT or -1e9) >= 2.0 then
        P.tlT = clock
        local okS, st = pcall(function() local it = CP.status().items.TLHOLD; return it and it.state or "missing" end)
        if okS and st == "off" then CP.send("TLHOLD ON")
        elseif okS and st ~= "on" then P.tlNo = true; P.tlOn = false; log("trade log: TLHOLD not available (%s): this copy's own trades enter its log until the next rebuild", tostring(st)) end
      end
      if want and not P.tlOn then P.tlOn = true; P.tlT = clock; CP.send("TLHOLD ON"); log("trade log: TLHOLD ON (this copy's own trades held out of its log)")
      elseif not want and P.tlOn then P.tlOn = false; CP.send("TLHOLD OFF"); log("trade log: TLHOLD OFF") end
    end) end
    -- (lane 83, test only: P.cfg.unitTrace) every change of the engine's unit list between two ticks: the length and
    -- the role of each unit added or gone (the en unitArr readings: two units the host made in one frame)
    if P.cfg and P.cfg.unitTrace then pcall(function()
      local arr = S.eng.unitArr; local n = #arr
      -- (round 13) also when the engine's last unique id moved: a frame with one unit in and one out keeps the length
      local uid = -1; pcall(function() uid = tonumber(S.eng.lastUniqueID) or -1 end)
      if P.uaLen == n and P.uaId == uid and (P.uaT and clock - P.uaT < 1.0) then return end
      P.uaId = uid
      P.uaT = clock
      local now = {}
      for i = 1, n do local u = arr[i]; local okA, ad = pcall(function() return u:GetAddress() end); if okA then now[ad] = u end end
      local old = P.uaSet
      if old then
        local add, gone = {}, {}
        for ad, u in pairs(now) do if not old[ad] then local okR, r = pcall(function() return tonumber(u.currentUnitRole) end); add[#add + 1] = tostring(okR and r or "?") end end
        for ad, r in pairs(old) do if not now[ad] then gone[#gone + 1] = tostring(r) end end
        table.sort(add); table.sort(gone)
        if #add > 0 or #gone > 0 then log("trace UA %d -> %d +[%s] -[%s]", P.uaLen or -1, n, table.concat(add, ","), table.concat(gone, ",")) end
      end
      local keep = {}
      for ad, u in pairs(now) do local r = old and old[ad]; if r == nil then local okR, rr = pcall(function() return tonumber(u.currentUnitRole) end); r = okR and rr or "?" end; keep[ad] = r end
      P.uaSet = keep; P.uaLen = n
    end) end
    -- (lane 83, test only: P.cfg.tradeTrace) every change of this copy's trade log length between two looks, "own" (its
    -- game) or "ours" (the rebuild, logged there)
    if P.cfg and P.cfg.tradeTrace then pcall(function()
      local n = #S.eng.tradeLog
      if P.tlLen and n ~= P.tlLen then log("trace TLOG own %d -> %d", P.tlLen, n) end
      P.tlLen = n
    end) end
    if not host then
      guarded("rival jobs", runJobs, S, clock)
      -- a friend's first seconds in a world: "send your lists now" (the host repeats them only once a minute)
      if not P.asked and clock - (S.worldT or 0) > 3.0 then P.asked = true; A.send("V LIST") end
    end
  end
end
function M.onMessage(S, from, kind, w, line)
  if kind ~= "V" then return false end
  fresh(S)
  local sub = w[4]
  if S.role == "friend" and from == "host" then
    if sub == "B" then
      local code, n, first = w[5], tonumber(w[6]), tonumber(w[7])
      if code and n and first then
        local H = P.hostB[code]; if not H then H = {}; P.hostB[code] = H end
        if first == 1 then H.part = {}; H.bad = false end
        if H.part then
          if w[8] and w[8] ~= "-" then
            for s in w[8]:gmatch("[^;]+") do
              local e = parseEntry(s)
              if e then H.part[#H.part + 1] = e else H.bad = true end
            end
          end
          if #H.part >= n then
            -- only a list in which every entry could be read is taken (lane 5: a half-read list made a copy demolish real buildings)
            if H.bad or #H.part ~= n then bump("b_badLine"); log("rival %s: a list from the host could not be read (%d of %d entries): not taken", code, #H.part, n)
            else H.list = H.part; H.t = os.clock(); P.tRival = math.min(P.tRival or 0, os.clock() - RIVAL_EVERY_F + 0.3) end   -- compare a moment from now
            H.part = nil
          end
        end
      end
    elseif sub == "G" then
      local rk, day, kind, place = w[5], tonumber(w[6]), w[7], math.tointeger(tonumber(w[8]) or 0.5)
      if place and place < 1 then place = nil end        -- (lane 55) a place in the game's family list: 1 or more, whole
      if rk and day and place and (kind == "F" or kind == "M" or kind == "X") and P.on.grow then
        local ev = { rk = rk, day = day, kind = kind, place = place, t = os.clock(), replayed = S.replay ~= nil }
        if kind == "M" then ev.n = tonumber(w[9]) or 0; ev.home = w[10] or "-"; ev.tag = w[11] else ev.home = w[9] or "-"; ev.tag = w[10] end   -- (task 82f) tag: "<role>~<name>"
        P.gq = P.gq or {}; P.gq[#P.gq + 1] = ev; bump("g_got")
        -- (lane 64) the events module keeps the host's homes, the newest word first: this line is one
        local Ev = rawget(C, "events"); if Ev and Ev.noteGrow then pcall(Ev.noteGrow, rk, kind, place, ev.home) end
        -- lane 39: taken now, in the line's order (a departure or a new home does not wait; see wrapTownOut)
        if not rawget(C, "hold") and valid(S.p1) and valid(S.eng) then guarded("growth", friendGrow, S, os.clock()) end
      end
    elseif sub == "T" then                                  -- lane 42 round two: the trade log
      if P.on.tradeLog then guarded("trade log", onLogLine, w) end
    elseif sub == "K" then                                  -- lane 42 round two: the rival buildings' road links
      if P.on.rivalRoads then guarded("rival links", onLinkLine, w) end
    elseif sub == "D" then                                  -- lane 42: the rival lords' roads
      if P.on.rivalRoads then guarded("rival roads", onRoadLine, w) end
    elseif sub == "LOT" then
      if w[5] and w[6] and w[7] then P.lots[w[5] .. "|" .. w[6]] = w[7]; bump("lot_got") end
    end
  elseif S.role == "host" and from ~= "host" then
    if sub == "ASK" and w[5] and w[6] then guarded("ask", hostAsk, S, from, w[5], w[6])
    elseif sub == "LIST" then P.tKeyB = -1e9; P.tKeyD = -1e9; P.sentK = nil; P.tLinks = nil; P.tKeyT = nil end   -- (D, K, T: lane 42)           -- the next look sends every list again
  end
  return true
end

function P.status()
  local t = {}; for k, v in pairs(P.stats) do t[#t + 1] = k .. "=" .. tostring(v) end; table.sort(t)
  local on = {}; for k, v in pairs(P.on) do if v then on[#on + 1] = k end end; table.sort(on)
  local nh, nm = 0, 0
  for _, H in pairs(P.hostB or {}) do nh = nh + #(H.list or {}) end
  for _ in pairs(P.made or {}) do nm = nm + 1 end
  local gc = P.gCost or { n = 0, ms = 0 }
  return string.format("people %s: %s | on: %s | host's rival buildings %d, jobs waiting %d, families made here %d | growth look %d times, %.1f ms in all | last error %s",
    P.version, table.concat(t, " "), table.concat(on, ","), nh, #(P.jobs or {}), nm, gc.n, gc.ms, tostring(P.lastErr))
end

C.register("people", M)
return "coop_x_people " .. P.version .. " loaded"
