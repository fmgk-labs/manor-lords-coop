-- Manor Lords Co-op: the numbers a player reads on his own buildings (plug-in module "facts", message kind "F",
-- host -> friends only). Load after coop.lua, coop_town.lua and coop_world.lua. Re-loadable: state lives in Coop.facts.
--
-- Why. Each copy runs its own villagers, so what they make, carry and use differs between copies within seconds. The
-- world module already keeps equal: each region's total of every tradeable good, the stock of storage buildings and
-- of building sites, the treasury. This module adds what was each copy's own (lane 0 notes, session 21: 45 values of
-- the player's buildings differ after 2 minutes at speed 4; study docs/design/host_run_villagers_study.txt 6, 7b, 8):
--   1. the stock of every finished building that is not a storage building (workshops, houses, stalls, trading post);
--   2. simple values of houses a player reads (fuel day, refuelled, water, market supply days ...): a table of rules
--      over reflected properties, written by name;
--   3. the cold and sickness marks of families;
--   4. livestock per region and kind.
-- The friend's own villagers keep working, so every value drifts again: the writes never stop. Evidence for every
-- number in this file: research/2026-11-10-game-probe/lanes/lane_s21_10/report.txt.
--
-- THE RULE OF EVERY FACT (one row per property in RULES; stock, livestock and family marks have the same parts in cfg)
--   owner   the host. A friend never sends a fact.
--   sent    when it changed, at most once per "floor" seconds; every building complete again every cfg.keyEvery s,
--           after a world was loaded and when a join or resync ends (a keyframe), so a friend that joined late or
--           reloaded catches up.
--   margin  a difference up to the margin is left alone while it is younger than "settle" seconds: most small
--           differences are the same work done a moment earlier or later on the two copies and close by themselves;
--           correcting them at once is what makes a number flicker. A larger difference is corrected at once; a
--           small one that lasts is corrected exactly. While the game is paused everything is corrected exactly.
--   hold    for cfg.hold seconds after the local player acted on a building (any town action this copy sent that
--           names it), nothing of that building is written: his own change is on its way to the host, and the host's
--           older values must not undo it. The host's values that arrive meanwhile are kept and used afterwards.
--
-- STOCK, AND THE WORLD MODULE'S TWO STOCK RULES (measured, session 1 of this lane)
--   Region:getStockOfGood(g) is the sum of the inventories of ALL the lord's buildings in the region (storage, others,
--   sites) plus what his people carry. The world module makes that total equal to the host's (grant / consume) and
--   makes sites exact. Its grant can land in any building (measured: planks and timber went into a stable), its
--   consume takes from the building it names. So this module must never change a region's total, or the two rules
--   would chase each other (lane 5 measured such a chase between the region rule and the storage rule: 9,566 units
--   added and 8,479 removed in 12 minutes). Therefore, for a good the region rule covers (eng.tradeableGoods):
--     a building that holds too many gives them to a storage building of its region; a building that is short takes
--     them from the storage buildings of its region; what storage cannot give is left for a later pass (the region
--     rule grants what the region lacks). Goods are only MOVED, with the game's own SMBuildingMaster:addToInventory
--     (+n on one building, -n on the other). Measured on 16 building types: it makes and removes the list record, never
--     goes below nothing, works while paused, and the counts numStoredGeneric / Large / Pantry follow in the same call.
--   A good the region rule does not cover (timber, water) is made exact with addToInventory alone, in every finished
--   building, storage included (for storage the host's amounts are read from the world module's own store).
--   Consequence: with the totals equal and every other building equal, a storage building differs from the host's
--   only by what is in hands at that moment on the two copies.
--
-- EXACT MODE (lane 14: research/2026-11-10-game-probe/lanes/lane_s21_14/report.txt)
--   With the native switch GOODS (coop_patch) a friend's copy no longer changes a building's stock by itself: the
--   game's own changes are put back in the same call, and only SMBuildingMaster:addToInventory (the mod's write)
--   stays. Then margin, settle time and moving goods between buildings have no purpose, and they would only blur an
--   exact number. So when the switch is on:
--     host    sends the stock of EVERY building of the lord: storage buildings, building sites, upgrades, burning
--             buildings and the piles demolished buildings leave, complete every cfg.keyEvery s and each change
--             within a second; it says so with "F X 1", again every cfg.exactEvery s (item "exact", on by default;
--             it needs the host's own DLL to find the three signatures: the same game build finds them on every
--             copy).
--     friend  switches GOODS on when the host has said "F X 1" (coop_patch does it), registers every building of the
--             lord with the DLL (a write of amount 0) and writes every amount exactly as the host has it, at once:
--             no margin, no settle time, no hold. The world module's region rule and its storage and site rules
--             stand down (coop_world.lua asks Coop.facts.exact), so there is one writer of stock only.
--             A pile the host no longer has is emptied and removed with the game's own routine (coop_patch pilegone).
--             When "F X 1" has not come for cfg.exactStale s the host is taken to be gone and the switch is
--             released: this copy's own game moves its stock again, as it would without the mod's switch.
--   What villagers carry stays each copy's own; so a region's total (buildings plus what is in hands) differs from
--   the host's by what is in hands.
--   Without the switch (no DLL, "native = off" or "goods = off" in coop.cfg, a signature not found, item "exact"
--   off on the host) nothing of this runs and the module works as described above.
--
-- Messages (after the core's "<seq> <wallclock> "; no field holds a space):
--   F X <1|0>                 the host sends every building's stock for exact mode (1) or not (0)
--   F B <entry>;<entry>;...   entry = <bkey>|<item>,...  changed items  |  <bkey>!|<item>,...  the complete building
--                             | <bkey>-  no longer sent (gone, burning, a site again)
--                             item = <good number>=<amount>  or  <rule code>=<value>      bkey = <type>@<x/10>,<y/10>
--                             (lane 87, exact mode) item cn=0: this building is not finished on the host (with the
--                             keyframe and on change); cn=1: it was finished since the last entry, and the goods of
--                             this entry are those AFTER the finish (sent once, never with a keyframe)
--   F A <region tag> <role>=<count>,...          livestock of an owned region by kind (EUnitRole number; none = 0)
--   F M <region tag> <i>:<cold>:<sickness>:<home bkey>;...     families by their place in the region's list
-- Names used: registry.tsv SMBuildingMaster.addToInventory / IsConstructed / isStorageTypeBuilding /
--   isResidentialBuilding, Region.GetTotalLivestockCountOfType, RTSMultiEngineCPP.SpawnLivestock / destroyUnit;
--   dumps/SMBuildingMaster.txt (Inventory, refuelDay, refueled, needsRefueling, waterSupply, marketDaysLeft,
--   mourningPeriod, onFire, isBeingUpgraded, Region, ownerPawn), SMUnit.txt (currentUnitRole, currentRegion, realPos,
--   animalAssignedTo, chosenPasture, Tasks, dead); struct WorkerFamily (familyHome, ConsumptionStatus: lane 8 census).

local C = rawget(_G, "Coop")
if type(C) ~= "table" or type(C.register) ~= "function" or type(C.api) ~= "table" then return "coop_facts: load coop.lua first" end
local A = C.api
local un, valid = A.un, A.valid
local F = C.facts or {}
C.facts = F
F.version = "0.5"

-- ---------------------------------------------------------------- switches and numbers
local DEFAULT_ON = {
  stock = true,           -- stock of finished buildings that are not storage
  storeExtra = true,      -- storage buildings: the goods the region rule does not cover
  values = true,          -- the RULES table
  families = true,        -- cold / sickness of families
  livestock = true,       -- animals per region and kind: a missing one is made here
  livestockRemove = true, -- ... and one too many is removed here (only an animal with no work: see liveApply)
  liveLostName = true,    -- (lane 64, the oxen of l82r) a stand-in carries the name of the animal this copy lost (see liveLost)
  repair = true,          -- (lane 64, the lead's call of 2026-11-21) a building's animals and oxen lists are the host's (see liveRepair)
  repairNames = true,     -- (lane 64, the lead's call on rel-0.2.8-int18) per animal: each slot's animal has the host's name of
                          --   that slot, and each building's animal space cache is the host's (see namesStep, cacheFix)
  runawayHold = true,     -- (lane 64, the lead's call for 0.2.9) a friend's game runs no animal away by itself (see runawayHold)
  liveFastMake = true,    -- (lane 64, task 64d2) exact mode: a missing animal of the player's own town is made after
                          --   cfg.liveMakeSettle (0.5 s), not cfg.liveSettle (25 s); see liveMakeSettle
  keyWait = true,         -- (lane 87, round 6: report 36 C) friend, exact mode: a host's line whose building is not here yet
                          --   (a type changed in place, a site made late) is tried again in every tick for cfg.keyWaitMax s
  newAtOnce = true,       -- (lane 64, task 64d) exact mode: a new building is put into the list in the tick the native table
                          --   shows it (host: and sent in that tick), not at the next build of the list (see addNew)
  hold = true,            -- the hold after a local action
  exact = true,           -- exact mode: every building's stock, written exactly, when the native switch GOODS can be used
  levels = true,          -- every building's level (SMBuildingMaster.lv) is the host's (lane 24: a burnt house's level is lost in the save)
  rivals = true,          -- lane 39: in exact mode the rival lords' buildings too (stock, house values, fuel setting, levels)
  rivalWorkers = true,    -- lane 39: ... and which families work in each of them (F W)
  dist = true,            -- lane 42: a house's market goods (distributedGoods) as the host has them (F D; native DIST)
  dayPass = true,         -- (lane 89) host, exact mode: at its day change the whole pass in that tick (see THE DAY PASS)
  problems = true,        -- (lane 89, round 2) a region's problems list worked out again on a friend when the host's changed (F P)
  workPair = true,        -- (lane 89, round 5) host: one family move, one send: the other building of a moved family goes
                          --   in the same F W send (see workPartners)
  workFresh = true,       -- (lane 89) friend: a rival building's worker list the host sent in the last cfg.workFresh s is
                          --   taken at the first look (see friendWorkers)
  upgFresh = true,        -- (lane 89) friend: a building's state read again when the host's line is new, and an upgrade seen
                          --   then gets its house values (see evalBuilding)
  fastOrder = true,       -- (lane 89) host: hostFast sends a running pass's market goods and workers entries of a building
                          --   ahead of its own read, as it does its stock entry (a friend never gets an older list after a newer)
  distWait = true,        -- (lane 89) friend: a host's market goods line whose building is not here yet (or has no region)
                          --   waits for it, cfg.distWaitMax s (see friendDist); false: dropped, as before
  camps = true,           -- lane 42 round two: the stock of bandit camps too, in exact mode (their loot changed on each copy)
  pileFast = true,        -- lane 76: a demolished building's pile comes and goes in the tick the host's word says so (see PILES)
  pileRegAll = true,      -- (lane 64, task 64e) a friend registers every new pile of its list at once, whatever took it in
  bar = true,             -- lane 87: the host's entries say "not finished" / "finished now" (cn); a friend finishes its site
                          --   before it writes the goods the host's finish left (see SITES)
  wq = true,              -- lane 87 (cure 3): a site's entry also carries its work fraction of the same tick (wq); a friend
                          --   holds it in the tick it writes that entry's goods (see SITES)
}
local DEFAULT_CFG = {
  budgetMs = 0.5,         -- work per tick: at least this (os.clock has 1 ms steps on Windows: a tick may reach about 1 ms) ...
  budgetShare = 0.03,     -- ... or this share of the last frame's length (at 15 frames a second: 2 ms), so that a slow
  budgetMax = 12.0,       --     game still gets its passes done in time, but never more than this (lane 89: was 3 ms; at
                          --     speed 8 the host's frames took 0.3-0.4 s and a pass at 3 ms a frame 2.5 s: l89c, a rival
                          --     house's refueled 0 sent 2.6 s after the host's day step, on the friend 3.1-3.5 s late; 12 ms
                          --     is the 3 % share of a 0.4 s frame; at 15 frames a second the share's 2 ms is unchanged)
  probEvery = 0.25,       -- (lane 89, round 2) host: the regions' problems counts looked at this often (F P on change)
  passFlush = 0.25,       -- (lane 89) host: a running pass sends what it has read so far at the end of a tick, once this long
                          --     after its start or its last send (0: at its end only, as before); see passFlush
  valuesSlack = 0.25,     -- (lane 89) host, exact mode: a building's rule values are read at a pass once exactValuesEvery less
                          --     this has passed since the pass that read them last (passes about 1 s apart at speed 8 read
                          --     them every pass, not every other one, 2 s apart)
  maxSteps = 80,
  maxLine = 3000,
  passEvery = 1.0,        -- host: one pass over the lord's buildings per second = the floor of every stock number
  valuesEvery = 2.0,      -- host: the rule values of a building are read this often = the floor of every rule value
  keyEvery = 45.0,        -- host: every building complete again this often
  applyEvery = 1.0,       -- friend: one pass over all the host's values this often ...
  quickEvery = 0.3,       -- ... and one over the buildings the host has just sent new values for this often
  indexAge = 5.0,         -- the number of buildings is looked at this often (a change rebuilds the list of the lord's buildings)
  indexMax = 60.0,        -- ... and the list is rebuilt after this long in any case
  hold = 2.0,             -- seconds a building is left alone after the local player acted on it
  -- Stock margin and settle time, chosen from the measured series (report, "flicker"): a cart takes 10 units and a
  -- workshop makes a batch of 5, on each copy at its own moment, 2 to 15 s apart. A difference of up to one cart
  -- load is given 6 s to close by itself; with a margin of 2 and 2.5 s (the first build) every such load was
  -- corrected and corrected back: 52 reversals a minute in the town's workshops against 19 with the module off.
  settle = 6.0,           -- stock: a difference within the margin is corrected after it lasted this long
  stockMargin = 10,       -- stock margin: units ...
  stockPct = 0.10,        -- ... or this part of the amount, whichever is larger
  liveEvery = 5.0,        -- livestock counts are read (host) and judged (friend) this often
  liveSettle = 25.0,      -- a livestock difference must last this long (ordered animals arrive at each copy's own time)
  -- (lane 64, task 64d2) THE MAKING SIDE IN THE PLAYER'S OWN TOWN. An animal the host gained and this copy's own game
  -- did not bring stood missing here for the 25 s above (sitting l64d1: a sheep made on the host, its stand-in here
  -- 25.7 s later; the owner's bar is 3 s). In exact mode the player's town now makes a missing animal after
  -- liveMakeSettle, as a rival town does (0.5 s, one more look). An animal this copy's own game brings a moment later
  -- (an order carried to every copy, the same backyard upgrade) raises the count above the host's, and the stand-in is
  -- taken out in that tick (liveWatch, liveTakeBack: lane 76's one owner of a town's count). Only the making side:
  -- an animal too many here keeps the long wait, since the host's word of a death or of an animal gone without a body
  -- (the events module, E AD and E AG) comes first. Switch: Coop.facts.on.liveFastMake = false gives the 25 s again.
  liveMakeSettle = 0.5,
  famEvery = 5.0,         -- family marks are read (host) and judged (friend) this often
  logEvery = 60.0,        -- a line with counts and cost in the log this often
  exactEvery = 10.0,      -- exact mode: the host says "F X 1" this often ...
  exactStale = 30.0,      -- ... and a friend that has not heard it for this long leaves exact mode (its own game takes
                          --     the stock over again, as before): a player whose host is gone must not sit on frozen stock
  pileWait = 20.0,        -- exact mode: a pile the host has not named for this long is removed here
  pileEmpty = 1.5,        -- lane 76, host: an emptied pile is not sent empty for this long (the game removes it at once)
  pileTail = 12,          -- lane 76: a new pile is looked for among this many buildings at the end of the game's list
  exactIndexAge = 1.0,    -- exact mode: the number of buildings is looked at this often (a new building is registered at once)
  -- lane 42: in exact mode a value the host changed must reach a friend within the link's delay (the owner's bar: what
  -- players see is the same on every copy, a second or two apart). The floors and waits above made a friend show the
  -- host's value of 3 to 15 s before (measured: refueled 3 s, family cold 5.6 s, rival sickness never, rival livestock
  -- 15 s, rival workers 2.2 s). In exact mode these are used instead:
  exactValuesEvery = 1.0, -- host: the rule values of houses and of rival buildings are read this often; a friend writes them
                          --   at once (no margin, no settle time)
  exactFamEvery = 0.5,    -- host: family marks read this often (rival towns too); a friend looks as often (lane 76: was 1 s)
  famWait = 0.4,          -- lane 76: a family mark one off the host's is written after this long (was the day rule's 3 s: with the
                          --   host's read every second and the friend's look every second a mark stood 3.8 s and more behind,
                          --   session l76k; lane 64 measured this copy's own day step 0.2 s after the host's)
                          --   (task 76e round 2: 1.0 -> 0.4: session l7i, a rival family's hunger 2.86 s behind; this copy's own
                          --   day step is set back to the host's word in the tick it comes, F.famDayNow, so the wait need only
                          --   cover the 0.2 s by which this copy's day change follows the host's)
  rivalLiveSettle = 0.5,  -- friend: a rival town's livestock (its AI orders on the host only) is made equal after this long
  -- (lane 76) session l76i: a rival town's new animal stood on a friend 4.8 s and more after the host had it (four
  -- times in 18 minutes: "livestock zwei kind 12: 3 here, 4 on the host"). The host read the counts every 5 s, the
  -- friend looked every 5 s and waited 2 s more. In exact mode both now look every exactLiveEvery s (one call a
  -- region; the 13 calls per kind only when a total changed), a rival town waits 0.5 s (one more look) and every
  -- missing animal of a kind is made in that look (at most 4), not one a look.
  exactLiveEvery = 0.5,
  -- (lane 76, task 76e) THE STOCK PATH in exact mode. Sessions l7c to l7e: 3 to 13 stock readings a session came
  -- 3.0 to 3.35 s after the host. legs.py on l7e: host change to host send median 0.69 s (a pass once a second that
  -- sends at its end), send to the friend's write median 0.14 s, worst 1.02 s (a quick pass waits while a full pass
  -- is still being worked through); in the slow moments both copies stalled 0.25 to 0.5 s a tick.
  exactPassEvery = 0.5,   -- host, exact mode: the whole pass this often (was passEvery, 1 s)
  fastHost = true,        -- host, exact mode: a building whose record of the native table changed is sent in that tick
  fastMax = 40,           --   at most this many buildings a tick (the rest go with the pass)
  fastFriend = true,      -- friend, exact mode: a building the host has just sent is written in the tick its line came
  rekey = true,           -- (round 3) exact mode: a building whose type changed in place is renamed in the list at once
  keyWaitMax = 3.0,       -- (lane 87, round 6) seconds a host's line waits for its building here, tried every tick (F.keyWait)
  keyWaitPerTick = 8,     --   at most this many such names tried in a tick
  distWaitMax = 60.0,     -- (lane 89) seconds a host's market goods line waits for its building here (F.dWait; a keyframe is 45 s)
  -- ... an animal the host has NOT (one too many here) keeps a long wait: an animal's death comes on the host's own
  -- word (the events module), and this rule must not take one away ahead of it. Before lane 76 it was the 2 s wait
  -- on looks 5 s apart, so 5 s and more; that is kept.
  rivalLoseSettle = 5.0,
  rivalWorkWait = 0.5,    -- friend: a rival building's workers that differ this long get the host's list
  ownWorkWait = 2.0,      -- (lane 82, int7) friend: the same for the lord's own buildings (this copy's own game fills an
                          -- open place about 0.2 s after the host's does: it is not undone before the host's line comes)
  -- (lane 87) a building this copy finished on the host's word has the host's new level already (the host finished
  -- first), while the host's level line (F L, every 2 s) may still carry the level before the finish. For this long
  -- after such a finish a friend does not write an older, lower level of the host's: every level upgrade's finish in
  -- l87d to l87h read 2, 1, 2 here (the host's stale 1 written 0.4 to 1.1 s after its finish, its 2 0.6 to 1.4 s later).
  -- A level line that comes after the finish is written as before.
  lvAfterFinish = 3.0,
}
F.on = F.on or {}
for k, v in pairs(DEFAULT_ON) do if F.on[k] == nil then F.on[k] = v end end
F.cfg = F.cfg or {}
for k, v in pairs(DEFAULT_CFG) do if F.cfg[k] == nil then F.cfg[k] = v end end
F.stats = F.stats or {}
F.unfin = F.unfin or {}                                   -- host (lane 87): names last seen unfinished (set anew per world in fresh)

-- The generic part: reflected properties of a building, read on the host and written on a friend by name.
--   c code in the line; p property; k kind (i number, b switch); margin and settle as above. Every rule value is sent
--   when it changed, at most once per cfg.valuesEvery (2 s).
-- They are read on houses and on every building that says it needs fuel (the index marks those "res").
-- Not in this table on purpose: values a player sets himself, which travel as actions both ways (stockFuelFor,
-- buildPriority, supplyOverstocking, sleep, allowMarketStalls, work area, selling types); counts the game derives from
-- its lists (numStoredGeneric / Large / Pantry follow the inventory, numActiveWorkerFamilies the families); approval,
-- which the game recomputes within a frame; field numbers (the plants are native: a written percentage would be
-- recomputed, and the test town has no field to measure it on).
local RULES = {
  { c = "rd", p = "refuelDay",      k = "i", margin = 1, settle = 3.0 },
  { c = "rf", p = "refueled",       k = "b", margin = 1, settle = 3.0 },
  { c = "nr", p = "needsRefueling", k = "b", margin = 1, settle = 3.0 },
  { c = "ws", p = "waterSupply",    k = "i", margin = 1, settle = 3.0 },
  -- (lane 64, game run v5e) daily = true: a count of days that each copy's own game takes one off at its day change.
  -- In exact mode (lane 42) the host's new value was written here the moment its line came. When that line beat this
  -- copy's own day change, this copy's game then took one off the host's NEW value: one day ahead. Seen: three homes
  -- in mourning at 1 on the host and 0 on the friend on day 322; the friend's families had their next person one day
  -- before the host's (days 323 to 326) and its three old bodies went one day before the host's. So for these the
  -- margin of 1 and the settle time stay in exact mode too: a difference of one day is this copy's own day change
  -- about to come (or just gone), and is written only when it has lasted 3 s.
  { c = "md", p = "marketDaysLeft", k = "i", margin = 1, settle = 3.0, daily = true },
  { c = "mp", p = "mourningPeriod", k = "i", margin = 1, settle = 3.0, daily = true },
  -- lane 39: a rival lord's own setting (its AI decides on the host only): read and written on a rival's building only
  { c = "sf", p = "stockFuelFor",   k = "i", margin = 0, settle = 0.0, rival = true },
  { c = "bp", p = "buildPriority",  k = "i", margin = 0, settle = 0.0, rival = true },
  -- lane 42: how many oxen a rival's building keeps at work (his AI sets it on the host only; measured: the rival's
  -- trading post 3 / 2, its oxen list 3 / 2). Set with the game's own changeActiveLivestockWorkers (see setAO).
  { c = "ao", p = "activeOxen",     k = "i", margin = 0, settle = 0.0, rival = true, set = "ao" },
  -- lane 71: a rival's paused workplace or site (his AI pauses it on the host only; live r5/r9: 4@-7660,5660 sleep 0/1
  -- for days). Set with the game's own setSleep (the panel's pause button), quietly (see setRule).
  { c = "sl", p = "sleep",          k = "b", margin = 0, settle = 0.0, rival = true, set = "sleep" },
}
F.rules = F.rules or RULES
local RULE = {}; for _, R in ipairs(F.rules) do RULE[R.c] = R end
-- lane 42: write a rule's value. activeOxen goes through the game's own SMBuildingMaster.changeActiveLivestockWorkers
-- (Int amt), which moves the building's oxen with it. Whether amt is a change or the new number is not known from the
-- registry: it is called with the change first; when the result shows the number was taken as it is, it is called
-- again with the wanted number (both outcomes end at the host's value or leave it as the game allows).
local function setRule(b, R, want)
  if R.set == "ao" then
    local cur = b[R.p]
    if type(cur) ~= "number" or cur == want then return end
    -- (lane 81) inside the town module's quiet wrapper: its LSW hook (a relative action) must not send this write as the
    -- player's own change
    local T = C.town
    local function q(n) if T and T.quiet then T.quiet(function() b:changeActiveLivestockWorkers(n) end) else b:changeActiveLivestockWorkers(n) end end
    q(want - cur)
    local now = b[R.p]
    if now ~= want and now == want - cur then q(want) end
    return
  end
  -- lane 71: sleep through the game's own setSleep inside the town module's quiet wrapper (its SLEEP hook must not
  -- report the write as this player's action); the flag itself only when the call did not take
  if R.set == "sleep" then
    local v = (want == 1)
    local T = C.town
    if T and T.quiet then T.quiet(function() b:setSleep(v) end) else b:setSleep(v) end
    if (b.sleep and true or false) ~= v then b.sleep = v end
    return
  end
  if R.k == "b" then b[R.p] = (want == 1) else b[R.p] = want end
end
local FAM = { "cold", "sickness", "injured", "hunger", "garments", "footwear", "ale" }   -- (lane 76, task 76f: the last three; session l76k: garments 2 / 1 for over 3 s in a rival town, carried by nothing)
local FAM_OLD = 4         -- a mark after this one that does not take the host's value is left alone; the item stays on   -- (hunger: lane 42 round two, a rival family 1 / 2 in spring, a6) Region.workerFamilies[i].ConsumptionStatus.<field> (injured: lane 36, the friend's own work accident showed 0 / 29)
local ROLE_MIN, ROLE_MAX, ROLE_HARE = 9, 22, 20      -- EUnitRole: chicken 9 ... calf 22 (lane 8 census); hares are wild

-- ---------------------------------------------------------------- small helpers
local function log(fmt, ...) A.log("facts: " .. fmt, ...) end
local function bump(k, n) F.stats[k] = (F.stats[k] or 0) + (n or 1) end
local function fail(what, e)
  bump("err"); local msg = what .. ": " .. tostring(e)
  if F.lastErr ~= msg then log("error %s", msg) end      -- a failing pass would otherwise log every second
  F.lastErr = msg
end
-- where the time goes: per piece of work, how often, how long in all, and the longest single piece (os.clock has
-- 1 ms steps on Windows, so only the sums and the long pieces mean something)
F.prof = F.prof or {}
local function prof(name, ms)
  local P = F.prof[name]; if not P then P = { n = 0, ms = 0, max = 0 }; F.prof[name] = P end
  P.n = P.n + 1; P.ms = P.ms + ms; if ms > P.max then P.max = ms end
end
local function timed(name, fn, ...)
  local t0 = os.clock(); local ok, e = pcall(fn, ...)
  prof(name, (os.clock() - t0) * 1000)
  if not ok then fail(name, e) end
  return ok, e
end
local function addr(o) local ok, a = pcall(function() return o:GetAddress() end); if ok then return a end end
local function mine(o) return F.me ~= nil and valid(o) and addr(o) == F.me end
-- lane 39: another lord (not bandits): his buildings are carried in exact mode too
local function rivalLord(o)
  if F.me == nil or not valid(o) or addr(o) == F.me then return false end
  local ok, res = pcall(function() return (not o.isBandit) and type(o:getPawnSetupIndex()) == "number" end)
  return ok and res == true
end
local function num(x) local i = math.tointeger(x); if i then return tostring(i) end; return string.format("%.3f", x) end
-- (lane 64, the repair rule) a building's animals or oxen list by kind: { [kind] = n }, and its text "<kind>.<n>..."
-- ("0": none), the list read to its own length
local function kindsOf(b, field)
  local t = {}
  local okL, l = pcall(function() return b[field] end)
  if okL and l then
    local okN, m = pcall(function() return #l end)
    if okN and type(m) == "number" then
      for j = 1, m do
        local u = un(l[j])
        if valid(u) then local okR, ro = pcall(function() return (not u.dead) and tonumber(u.currentUnitRole) or nil end); if okR and ro then t[ro] = (t[ro] or 0) + 1 end end
      end
    end
  end
  return t
end
local function kindsText(t)
  local ks = {}; for k in pairs(t) do ks[#ks + 1] = k end
  if #ks == 0 then return "0" end
  table.sort(ks)
  local o = {}; for _, k in ipairs(ks) do o[#o + 1] = k .. "." .. t[k] end
  return table.concat(o, ".")
end
local function kindsParse(txt)
  local t = {}
  if txt and txt ~= "0" then for k, n in txt:gmatch("(%d+)%.(%d+)") do t[tonumber(k)] = tonumber(n) end end
  return t
end
F.kindsParse = kindsParse
local function rkey(r)
  local ok, k = pcall(function() return r.regionUniqueTag:ToString() end)
  if not ok or type(k) ~= "string" or k == "" or k == "None" then return nil end
  return (k:gsub("[^%w_%.]", "_"))
end
local function parseKey(k)
  local t, x, y = (k or ""):match("^(%d+)@(%-?%d+),(%-?%d+)$")
  return tonumber(t), tonumber(x), tonumber(y)
end
local function keyOf(b)
  local l = b:K2_GetActorLocation()
  local x, y = math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)
  return string.format("%d@%d,%d", A.btype(b), x, y), x, y
end
-- (lane 64, the lead's call on rel-0.2.8-int18: PER ANIMAL; design_repair.txt, sittings l64at1 to l64at5) a list's
-- living entries in order, with each one's own slot in the list: { { u = unit, j = slot, k = kind }, ... }
local function liveEntries(b, field)
  local t = {}
  local okL, l = pcall(function() return b[field] end)
  if okL and l then
    local okN, m = pcall(function() return #l end)
    if okN and type(m) == "number" then
      for j = 1, m do
        local u = un(l[j])
        if valid(u) then local okR, ro = pcall(function() return (not u.dead) and tonumber(u.currentUnitRole) or nil end); if okR and ro then t[#t + 1] = { u = u, j = j, k = ro } end end
      end
    end
  end
  return t
end
local function unitName(u) local ok, nm = pcall(function() return u.DisplayName:ToString() end); if ok and type(nm) == "string" then return nm end; return "" end
-- a name on the line: letters and digits as they are, any other byte as %XX
local function nameEnc(s) return (tostring(s or ""):gsub("[^%w]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function nameDec(s) return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
-- the host's text of a list: "<name>~<kind>[~<camp>#<slot>].<...>" ("-": empty). A home entry of an animal that works
-- names its camp ("," as "_") and its living slot in that camp's oxen list.
local function namesText(b, field)
  local es = liveEntries(b, field)
  if #es == 0 then return "-" end
  local t = {}
  for _, e in ipairs(es) do
    local w = ""
    if field == "animals" then
      pcall(function()
        local c = e.u.animalAssignedTo
        if valid(c) then
          local a = addr(e.u)
          for i, x in ipairs(liveEntries(c, "oxen")) do if addr(x.u) == a then w = "~" .. (keyOf(c):gsub(",", "_")) .. "#" .. i; break end end
        end
      end)
    end
    t[#t + 1] = nameEnc(unitName(e.u)) .. "~" .. e.k .. w
  end
  return table.concat(t, ".")
end
local function namesParse(txt)
  local t = {}
  if not txt or txt == "-" then return t end
  for part in txt:gmatch("[^%.]+") do
    local nm, k, w = part:match("^([^~]*)~(%d+)~?(.*)$")
    if nm then
      local e = { n = nameDec(nm), k = tonumber(k) }
      if w and w ~= "" then local wk, ws = w:match("^(.-)#(%d+)$"); if wk then e.w = (wk:gsub("_", ",")); e.ws = tonumber(ws) end end
      t[#t + 1] = e
    end
  end
  return t
end
F.namesText, F.namesParse = namesText, namesParse
-- a building's animal space cache (the game's own count of the animals its housing put in): its four numbers
local SCF = { "stableCurrent", "stableMax", "pastureCurrent", "pastureMax" }
local ZERO4 = { 0, 0, 0, 0 }
local function cacheOf(b)
  local okS, sc = pcall(function() return b.animalSpaceCache end)
  if not okS or sc == nil then return nil end
  local t = {}
  for i, f in ipairs(SCF) do
    local okV, v = pcall(function() return sc[f] end)
    if not okV or type(v) ~= "number" then return nil end
    t[i] = math.floor(v + 0.5)
  end
  return t
end
-- the building types whose cache the host reads (the game's stables, its livestock trading post, its pastures, the
-- hitching post, the sheep farm) besides any building that holds an animal
local CACHE_TYPES = { [97] = true, [79] = true, [10] = true, [30] = true, [31] = true }
-- (lane 64, per animal) a town's animals that stand in no building's list (no home and no workplace: bought for a town
-- whose stables are full, led by a merchant, left by a demolished building): { { u, k = kind, n = name, x, y }, ... }
local function homelessOf(S, r)
  local out, listed = {}, {}
  local ra = addr(r); if not ra then return out end
  for _, e in ipairs((F.idx and F.idx.list) or {}) do
    if valid(e.b) then
      local okR, br = pcall(function() return e.b:getRegion() end)
      if okR and valid(br) and addr(br) == ra then
        for _, f in ipairs({ "animals", "oxen" }) do for _, x in ipairs(liveEntries(e.b, f)) do local a = addr(x.u); if a then listed[a] = true end end end
      end
    end
  end
  pcall(function()
    local res = r.residents; local n = #res
    for j = 1, n do
      local u = un(res[j])
      if valid(u) and not u.dead then
        local ro = tonumber(u.currentUnitRole)
        if ro and ro >= 9 and ro <= 22 and ro ~= 20 and not listed[addr(u)] then
          local okP, x, y = pcall(function() local q = u.realPos; return q.X, q.Y end)
          if okP then out[#out + 1] = { u = u, k = ro, n = unitName(u), x = x, y = y } end
        end
      end
    end
  end)
  return out
end
-- the host's text: "<kind>:<name>:<x>,<y>;..." sorted, places in steps of 5 m ("-": none)
local function homelessText(list)
  local t = {}
  for _, e in ipairs(list) do t[#t + 1] = string.format("%d:%s:%d,%d", e.k, nameEnc(e.n), math.floor(e.x / 500 + 0.5) * 500, math.floor(e.y / 500 + 0.5) * 500) end
  table.sort(t)
  return #t > 0 and table.concat(t, ";") or "-"
end
local function homelessParse(txt)
  local t = {}
  if not txt or txt == "-" then return t end
  for part in txt:gmatch("[^;]+") do
    local k, nm, x, y = part:match("^(%d+):([^:]*):(%-?%d+),(%-?%d+)$")
    if k then t[#t + 1] = { k = tonumber(k), n = nameDec(nm), x = tonumber(x), y = tonumber(y) } end
  end
  return t
end
F.homelessText, F.homelessParse, F.homelessOf = homelessText, homelessParse, homelessOf
-- a building's inventory as { [good] = amount } (records of the same good are added up)
-- A record is read directly; un() is tried only for a record that does not read so (the world module's way: lane 9
-- measured 8 against 360 microseconds per building, the same goods both ways).
local function invOf(b)
  local m = {}; local inv = b.Inventory
  for j = 1, #inv do
    local x = inv[j]; local t, a = x.Type, x.amt
    if type(t) ~= "number" then x = un(x); t, a = x.Type, x.amt end
    if type(t) == "number" and type(a) == "number" and a ~= 0 then m[t] = (m[t] or 0) + a end
  end
  return m
end
-- (lane 47) the host's pass: a building's stock from the native building table (coop_snap.lua: read at the start of
-- this frame, checked against the reflected reads); the host writes no stock, so it is this frame's stock. A building
-- with more records than the table keeps, or one it does not hold, is read as before.
local function invHost(b)
  local N = rawget(C, "snap")
  if N and N.buildings and F.S and F.S.role == "host" and N.buildings() then
    local r = N.building(addr(b) or 0)
    if r and type(r.inv) == "table" and (r.invN or 999) <= 160 then local m = {}; for g, a in pairs(r.inv) do m[g] = a end; return m end
  end
  return invOf(b)
end
-- (lane 89, round 17, item 4) the building's three storage counters as the game has them in this frame, from the native
-- building table: "<generic>.<large>.<pantry>"; nil when it does not hold them. Host only (the host writes no stock).
local function countersHost(b)
  local N = rawget(C, "snap")
  if N and N.buildings and N.building and F.S and F.S.role == "host" and N.buildings() then
    local r = N.building(addr(b) or 0)
    if r and type(r.nsg) == "number" and type(r.nsl) == "number" and type(r.nsp) == "number" then return string.format("%d.%d.%d", r.nsg, r.nsl, r.nsp) end
  end
end
-- lane 42: a house's distributedGoods as "<type>:<amount>,..." in the list's order ("-" when empty)
local function distOf(b)
  local t = {}; local arr = b.distributedGoods
  for j = 1, #arr do
    local x = arr[j]; local ty, a = x.Type, x.amt
    if type(ty) ~= "number" then x = un(x); ty, a = x.Type, x.amt end
    t[#t + 1] = string.format("%d:%d", math.floor(ty), math.floor(a))
  end
  return #t > 0 and table.concat(t, ",") or "-"
end
local function stockOf(b, g)
  local s = 0; local inv = b.Inventory
  for j = 1, #inv do
    local x = inv[j]; local t = x.Type
    if type(t) ~= "number" then x = un(x); t = x.Type end
    if t == g then s = s + x.amt end
  end
  return s
end
-- exact mode, this copy's side of it (see EXACT MODE at the top)
local function patch() return rawget(C, "patch") end
local pileThere, friendPiles, hostOne      -- (lane 76; defined with the piles' fast path; hostOne further down)
local evalExactF, doOpF           -- (lane 76: evalExact and doOp, defined further down, for the piles' fast path)
local goodsHintF                  -- (lane 87, round 3: G1; defined with doOp)
local put                         -- (the write itself: addToInventory, defined with doOp)
-- lane 76: the timing proof (coop_world.lua, a test tool, off for players) is told of a stock read or write
local function proofNote(b, fromSnap)
  local Wd = rawget(C, "world")
  if Wd and Wd.cfg and Wd.cfg.proof and Wd.proofNote then
    local ok, r = pcall(Wd.proofNote, b, fromSnap)
    -- (lane 89, round 13) the stock notes made and failed, counted with the world module's reasons (W.proofStat)
    Wd.noteMiss = Wd.noteMiss or {}; local k = ok and (r and "bs:noted" or "bs:refused") or "bs:error"
    Wd.noteMiss[k] = (Wd.noteMiss[k] or 0) + 1
    if not ok then Wd.noteErr = tostring(r) end
  end
end
-- (lane 89, the check) ... and of a read whose change this pass sends in another section's row: hv (the rule values),
-- bw (the workers), bd (the market goods), dated at the read the friend will get (the rounds read them 0.4 s apart:
-- l89b, a rival building's families 3 -> 1 -> 0 on the friend, 0.35 s at 1, where the host's dated reads went 3, 0)
local function proofNoteS(b, sec)
  local Wd = rawget(C, "world")
  if Wd and Wd.cfg and Wd.cfg.proof and Wd.proofNote and F.S and F.S.role == "host" then pcall(Wd.proofNote, b, nil, sec) end
end
-- ... and of a building that is gone (task 76g): the host in the tick it says so, a friend in the tick it removes it
local function proofGone(k)
  local Wd = rawget(C, "world")
  if Wd and Wd.cfg and Wd.cfg.proof and Wd.proofGone then pcall(Wd.proofGone, k) end
end
local function hostExact()        -- host: the stock of every building is sent
  local P = patch()
  if not (F.on.exact and F.on.stock and P ~= nil and type(P.goodsAvail) == "function") then return false end
  -- whether the switch could be used is in the DLL's status file: asked every 2 s, not on every tick
  local clock = os.clock()
  if F.hxAt == nil or clock - F.hxAt >= 2.0 or clock < F.hxAt then F.hxAt = clock; F.hxVal = P.goodsAvail() == true end
  return F.hxVal
end
local function friendExact()      -- friend: the host said so and the switch is on in this copy
  local P = patch()
  return F.on.exact and F.on.stock and F.hostExact == true and P ~= nil and type(P.goodsOn) == "function" and P.goodsOn() == true
end
local exactSwitch                 -- (defined below friendTick's helpers)
local function setHostExact(v)    -- friend: what the host said; coop_patch switches GOODS on only after "F X 1"
  local was = F.hostExact
  F.hostExact = v
  local P = patch(); if P then P.hostExact = v end
  -- (lane 55) at the join the host's "F X 1" came 70 to 270 ms before this copy's next patch step and facts tick
  -- switched GOODS, TOTALS and exact mode on; a region pass of the world module in that window ran the old grant /
  -- consume rule once (lead22, lead23, lead25: "stock hof: added 8 removed 0 failed 1 (... 237:-11)": good 237, a
  -- felled tree's branches, lies on the ground and cannot be consumed from a building). Now the switches and exact
  -- mode go on in the same call, so no region pass can see the in-between state.
  if v == true and was ~= true and P and type(P.friendNow) == "function" and not rawget(C, "hold") then
    pcall(P.friendNow, C.s)
    if exactSwitch then pcall(exactSwitch, os.clock()) end
  end
end
local function tradeable(S)
  if F.trade then return F.trade end
  local t = {}; local arr = S.eng.tradeableGoods
  for i = 1, #arr do local v = arr[i]; if type(v) == "number" then t[v] = true end end
  F.trade = t
  return t
end

local function send(line)
  if F.capture then F.capture[#F.capture + 1] = line; return end
  A.send(line); bump("sent"); bump("bytes", #line + 20)      -- + the core's prefix (sequence number and clock)
end
local function sendList(head, items, sep)
  local buf, n = {}, #head
  for _, it in ipairs(items) do
    if #buf > 0 and n + #sep + #it > F.cfg.maxLine then send(head .. table.concat(buf, sep)); buf = {}; n = #head end
    buf[#buf + 1] = it; n = n + #it + #sep
  end
  if #buf > 0 then send(head .. table.concat(buf, sep)) end
end

-- ---------------------------------------------------------------- jobs: work spread over ticks (the world module's way)
local function addJob(name, step, st)
  for _, j in ipairs(F.jobs) do if j.name == name then return false end end
  F.jobs[#F.jobs + 1] = { name = name, step = step, st = st or {} }
  return true
end
local function runJobs(budget)
  local t0 = os.clock(); local n = 0
  while #F.jobs > 0 do
    if os.clock() - t0 >= budget or n >= F.cfg.maxSteps then break end
    local j = F.jobs[1]; local s0 = os.clock()
    local ok, done = pcall(j.step, j.st)
    prof(j.name, (os.clock() - s0) * 1000)
    n = n + 1
    if not ok then fail("job " .. j.name, done); table.remove(F.jobs, 1)
    elseif done then table.remove(F.jobs, 1) end
  end
end

-- ---------------------------------------------------------------- session / world reset
local function fresh(S)
  if F.S == S and F.world == S.worlds then return end
  F.S = S; F.world = S.worlds
  F.jobs = {}; F.idx = nil; F.trade = nil; F.me = nil
  F.sent = {}; F.sentA = {}; F.sentM = {}; F.sentL = {}; F.sentN = {}; F.sentP = {}   -- host: everything is sent again (a keyframe; lane 89: P)
  F.unfin = {}                                            -- host (lane 87): names last seen unfinished (kept through a keyframe)
  F.workDue = {}                                          -- host (lane 87, cure 3): sites whose work moved, for the fast step
  F.hostL = {}; F.lvSaid = {}                             -- friend: the host's building levels
  F.hostLT = {}; F.finAt = {}                             -- friend (lane 87): when each level line came; when this copy
                                                          --   finished a building on the host's word
  F.hostW = {}; F.wSince = {}; F.wIdle = {}; F.wLast = {}                           -- friend: the host's workers of rival buildings (lane 39)
  F.hostD = {}; F.dDirty = {}; F.dGen = nil; F.dWait = {} -- friend: the host's market goods of houses (lane 42; lane 89: dWait)
  F.host = { b = {}, a = {}, m = {}, n = {} }; F.dirty = {}; F.keyWait = {}   -- friend: the host's values; stale after a load, dropped (round 6: keyWait)
  F.catchMourning = {}; F.rejoining = nil; F.gap0 = S and S.clockGap   -- (the clock gap of before this load: not a measure of this world)
  F.holds = {}; F.holdR = {}; F.heldSaid = {}; F.last = {}; F.made = {}; F.liveSince = {}; F.famSince = {}; F.famDay = {}; F.refused = {}
  F.liveTot = {}; F.liveFull = {}; F.liveSeen = {}; F.liveHold = {}; F.passNo = 0
  F.liveNames = {}; F.liveClaim = {}; F.leadWait = {}                      -- friend (lane 64): each town's animal names per kind when equal to the host's
  F.repSince = {}; F.repT = {}; F.repN = {}; F.repBad = {}; F.repSaid = {}   -- friend (lane 64): the repair rule's records
  F.t = { pass = 0, apply = 0, quick = 0, index = -1e9, live = 0, fam = 0, log = os.clock(), miss = 0, prune = 0 }
  F.wasHold = nil
  -- exact mode: nothing is known of the new world; the host says "F X 1" again with its first complete pass
  F.exact = false; F.sentX = nil; F.regd = {}; F.pileGone = {}; F.dumpSeen = {}; F.exactAt = nil; F.pileWant = {}; F.pileN = nil; F.pileRetry = nil
  setHostExact(nil)
  log("reset for world %d", S.worlds)
end

-- ---------------------------------------------------------------- the lord's buildings (both roles)
-- list of { b, k (name), t (type), x, y, store, res, reg (region address), dump, dup }, a map by name and the storage
-- buildings by region. Built a building per step, every cfg.indexAge seconds.
-- One building's entry, or nil for a building the list does not carry (another lord's when rivals are off, nobody's).
-- (lane 64, task 64d) the build of the list and addNew below make it the same way
local function entryOf(b, lords)
  local op = b.ownerPawn
  local rival, camp = false, false
  if not mine(op) then
    if F.on.rivals and lords and lords[addr(op) or 0] then rival = true
    -- lane 42 round two: a bandit camp's stock (owner B) is carried in exact mode like a rival's, stock only
    elseif F.on.camps and valid(op) and op.isBandit then camp = true
    else return nil end
  end
  local k, x, y = keyOf(b)
  local e = { b = b, k = k, t = A.btype(b), x = x, y = y, rival = rival or nil, camp = camp or nil }
  -- (lane 88, round 18; l83r36a's class: an address is not a name) the object's engine name, so an entry found by
  -- the address later is this object's only while the address still holds it (byAddrOf's users: X.liveAt)
  do local okN, nm = pcall(function() return b:GetFName():ToString() end); if okN then e.nm = nm end end
  -- lane 42 round two: a market stall (EBuildingFunction 3) gets its distributedGoods from the region's distribution
  -- as a house does (4c3c490 walks the region's market list, houses and stalls: READ), so DIST carries it too
  pcall(function() e.stall = tonumber(b.buildingFunction) == 3 or nil end)
  e.dump = b:GetType() == 88                          -- the pile a demolished building leaves: each copy's carriers empty it
  local okS, s = pcall(function() return b:isStorageTypeBuilding() end); e.store = okS and s == true
  local okH, h = pcall(function() return b:isResidentialBuilding() or b.needsRefueling end); e.res = okH and h == true
  e.reg = addr(b.Region)
  return e
end
-- (lane 86) The list is read a building a step over several ticks: an entry that left the game's list at a place
-- already read moved every later one down a place, and the index lacked a building (exact mode then wrote no stock for
-- it until a host line named it, up to 2 s, or the next build). Coop.walk (coop_walk.lua): when the list moved since
-- the last step the build is begun again (three times at most); then it is not taken (F.idx stays; needIndex builds anew).
local function indexReset(st) st.list = {}; st.map = {}; st.store = {} end
local function indexJob(st)
  local arr = F.S.eng.buildingArr
  if not st.list then
    st.list = {}; st.map = {}; st.store = {}; st.i = 0
    -- lane 39: the rival lords (by address on this copy), looked up once per build of the list
    st.lords = {}
    if F.on.rivals then
      local hp = F.S.hp and valid(F.S.hp) and addr(F.S.hp) or nil          -- the mod's helper lord owns nothing
      pcall(function() for _, pw in ipairs(A.pawns()) do if rivalLord(pw) and addr(pw) ~= hp then st.lords[addr(pw)] = true end end end)
    end
  end
  local K = rawget(C, "walk")
  local b, state
  if K then b, state = K.next(st, arr, indexReset, "facts")
  else st.i = st.i + 1; if st.i <= #arr then b = un(arr[st.i]); state = "read" else state = "end" end end
  if state == "drop" then return true end
  if state == "read" then
    if valid(b) then
      pcall(function()
        local e = entryOf(b, st.lords); if not e then return end
        local k = e.k
        if st.map[k] then st.map[k].dup = true; e.dup = true else st.map[k] = e end      -- two buildings with one name: neither is written
        st.list[#st.list + 1] = e
        if e.store and e.reg and not e.dump and not e.rival and not e.camp then local L = st.store[e.reg] or {}; st.store[e.reg] = L; L[#L + 1] = e end
      end)
    end
    return false
  end
  local dumps = {}
  for _, e in ipairs(st.list) do if e.dump then dumps[#dumps + 1] = e end end
  F.idx = { list = st.list, map = st.map, store = st.store, t = os.clock(), n = #arr, dumps = dumps, lords = st.lords }
  return true
end
-- The list is built again when the number of buildings in the world changed (looked at every cfg.indexAge seconds),
-- when a name the host sent is not on it (at most every 2 s), and every cfg.indexMax seconds in any case: one build
-- costs about 20 ms of reading for 110 buildings, spread over ticks.
local function needIndex(clock, force)
  if force and clock - F.t.miss < 2.0 then return end
  local due = force or not F.idx
  if not due and clock - F.t.index >= F.cfg.indexAge then
    F.t.index = clock
    local ok, n = pcall(function() return #F.S.eng.buildingArr end)
    due = (not ok) or n ~= F.idx.n or clock - F.idx.t >= F.cfg.indexMax
  end
  if due and addJob("index", indexJob, {}) then F.t.index = clock; if force then F.t.miss = clock end end
end
-- (lane 76, task 76e round 3) A BUILDING WHOSE TYPE CHANGED IN PLACE (an upgrade that makes another building of it:
-- a rival's storehouse 72 becomes 99, a house that grows). Its name (type@x,y) changes while the object stays. Before,
-- both copies waited for the whole list to be built again (one building per step, behind the running jobs): session
-- l7p, in a slow minute (two frames a second) the host's first line of the new name went 5.4 s after the change and
-- the friend, whose list still had the old name, wrote nothing for 11 s more: its numStoredGeneric stayed at 135 while
-- the host went 135, 134, 133, 134, 135 (one reading a value the host had not had for 3 s). So the entry is renamed in
-- place the moment the new name is seen (the host: its read of the building; the friend: a name the host sent that
-- the list does not have, looked for at the same place). The whole list is still built again afterwards.
-- (lane 89, task 89 item 1, the whole class) a building that has just come into this copy's list (addObj, rekey): the
-- host's per-building lines that came before it are applied now, not at the next look: its market goods (the hand-over
-- in this tick: friendDist), its workers and its level (their looks run in this tick). Its stock line is the callers'
-- (F.dirty, as before). The host's lists themselves were kept all along (F.hostD, F.hostW, F.hostL).
local function listedNow(k)
  if not (k and F.S and F.S.role == "friend" and F.t) then return end
  if F.hostD and F.hostD[k] and F.dDirty and F.on.distWait ~= false then F.dDirty[k] = true; F.t.dist = -1e9; bump("listedD") end
  if F.on.listedNow == false then return end               -- (test switch: the workers' and levels' looks at their own pace)
  if F.hostW and F.hostW[k] then F.t.wk = -1e9; bump("listedW") end
  if F.hostL and F.hostL[k] then F.t.lv = -1e9; bump("listedL") end
end
local function rekey(e)
  local X = F.idx; if not (X and e and valid(e.b)) then return nil end
  local ok, k, x, y = pcall(keyOf, e.b)
  if not ok or type(k) ~= "string" or k == e.k then return nil end
  -- only a new type AT THE SAME PLACE: a removed building's actor is cleared (type 0 at 0,0) and is not renamed
  if not (e.x and x and math.abs(x - e.x) <= 1 and math.abs(y - e.y) <= 1) then return nil end
  local nt = tonumber(k:match("^(%d+)@")); if not nt or nt <= 0 then return nil end
  if X.map[k] and X.map[k] ~= e then return nil end         -- the new name is taken: the rebuilt list decides
  local old = e.k
  if X.map[old] == e then X.map[old] = nil end
  e.k = k; e.x = x; e.y = y; e.t = A.btype(e.b)
  pcall(function() e.stall = tonumber(e.b.buildingFunction) == 3 or nil end)
  local okS, s = pcall(function() return e.b:isStorageTypeBuilding() end); e.store = okS and s == true
  local okH, h = pcall(function() return e.b:isResidentialBuilding() or e.b.needsRefueling end); e.res = okH and h == true
  e.gone = nil; e.live = nil; e.liveAt = nil; e.upg = nil
  X.map[k] = e
  bump("rekeyed"); log("a building changed its type in place: %s is now %s (renamed in the list at once)", old, k)
  -- (lane 87, round 6) a friend: the host's line for the new name, when it came already, is written in this tick
  if F.S and F.S.role == "friend" and F.host and F.host.b[k] and F.dirty then F.dirty[k] = true end
  listedNow(k)                                              -- (lane 89) and its other lines (market goods, workers, level)
  return old
end
F.rekey = rekey
-- (lane 64, task 64d: l64pin20's bw row, sitting l64d8) A NEW BUILDING IN THE LIST IN THE TICK THE NATIVE TABLE SHOWS
-- IT. The list was built again only at the count look (the host: every cfg.indexAge, 5 s; a friend in exact mode every
-- 1 s) and then one building a step: in l64d8 the host's first line for a rival's new building went 1.2 to 5.5 s after
-- it was placed, the friend's list had it 1.0 to 3.6 s after, and a site whose priority the rival's AI set at once
-- (91@9249,7403: 2; 93@9260,7421: 1) stood at the game's own 4 on the friend for 1.25 and 2.10 s. Now an address of the
-- native table's changed records (coop_snap.lua N.takeChanged: a new building is a new record) that the list does not
-- hold is made an entry at once, the way the build makes it (entryOf), and appended; the build of the list still
-- comes as before and replaces the whole list. A name already in the list: the old entry is replaced when it is no
-- longer a building of the list (its object gone, or gone from the list), else both are marked two of one name, as
-- the build does. An address the list does not carry (another owner) is looked at on three changes of its record (an
-- owner that is not final in the first tick gets another look), then not again until the next build.
-- (lane 87's site entry, cn=0 and wq, goes from its first tick on with it: its HW P gives way sooner, as its design
-- says, research/.../lane_s21_87/design_cures.txt.) Off: Coop.facts.on.newAtOnce = false.
-- (round 18) F.regd[a]: the engine name of the object registered at address a (true: no name read). Registered is
-- this object only: a new building or pile in a registered one's memory gets its own registering write.
-- (lane 64, task 64e; the advisor) A MARK WITH NO NAME no longer covers an entry that has one: a pile the pile look took
-- in had no name (its mark was a bare true), so a later building or pile in its memory (a removed pile's, l83r44a's
-- friend removed two piles 17 and 5 s before the lodge's pile came) counted as registered and was never registered.
-- Such an entry is registered again (one more write of amount 0, harmless); the pile look's entries carry a name now.
local function regdNow(a, e)
  local r = F.regd[a]
  if r == nil then return false end
  if r == true then return not (e.nm and F.on.pileRegAll ~= false) end
  if not e.nm then return true end
  return r == e.nm
end
local function byAddrOf(X)
  if not X.byAddr then
    X.byAddr = {}
    for _, e in ipairs(X.list) do local ea = valid(e.b) and addr(e.b); if ea then X.byAddr[ea] = e end end
  end
  return X.byAddr
end
-- (round 18) the list's entry of address a when the object there now is still that entry's (its name), else nil: a
-- building freed and another put into its memory (l83r36a: a pile's address taken by a new lodge) is a new building,
-- not the old entry; its old entry is then no building of the list (addObj replaces its name)
local function entryAt(X, a)
  local e = byAddrOf(X)[a]
  if not e then return nil end
  if e.nm and valid(e.b) then
    local okN, nm = pcall(function() return e.b:GetFName():ToString() end)
    if okN and nm ~= e.nm then e.gone = true; X.byAddr[a] = nil; bump("reusedAddr"); return nil end
  end
  return e
end
-- one building of this tick (b, at address a) into the list: its entry by the build's rule, appended (see addNew)
local function addObj(X, b, a)
  local okE, e = pcall(entryOf, b, X.lords)
  if not okE or not e then X.skip = X.skip or {}; X.skip[a] = (X.skip[a] or 0) + 1; return nil end
  local old = X.map[e.k]
  if old then
    local oldLives = valid(old.b) and not old.gone and addr(old.b) ~= a
    if oldLives then old.dup = true; e.dup = true          -- two buildings with one name: neither is written (as the build)
    else X.map[e.k] = e end                                -- the old one is no building of the list now: the name is the new one's
  else X.map[e.k] = e end
  e.new = true
  X.list[#X.list + 1] = e; X.byAddr[a] = e
  if e.store and e.reg and not e.dump and not e.rival and not e.camp and X.store then local L = X.store[e.reg] or {}; X.store[e.reg] = L; L[#L + 1] = e end
  if e.dump and X.dumps then X.dumps[#X.dumps + 1] = e end
  bump(F.S and F.S.role == "host" and "newAtOnce" or "newFriend")
  if not e.dup then listedNow(e.k) end                     -- (lane 89) a friend: the host's lines that came before it
  return e
end
local TAIL_LOOK = 4     -- (item 2's residue) the list's last entries looked at in every tick
local function addNew(X, a)
  if not (F.on.newAtOnce and X and X.list and a) then return nil end
  if entryAt(X, a) then return nil end
  X.skip = X.skip or {}
  if (X.skip[a] or 0) >= 3 then return nil end
  local N = rawget(C, "snap")
  local b
  pcall(function() local r = N and N.building and N.building(a); if r and N.obj then b = N.obj(r) end end)
  if not (b and valid(b)) then return nil end            -- not this tick's object of that address: the next change says it again
  return addObj(X, b, a)
end
-- the building with that name on this copy (exact, else a neighbour within 10 cm: a rounding edge), alive and unique
local function byKey(k)
  local X = F.idx; if not X then return nil end
  local e = X.map[k]
  local t, x, y
  if not e then
    t, x, y = parseKey(k); if not t then return nil end
    for dx = -1, 1 do for dy = -1, 1 do
      if not e then e = X.map[string.format("%d@%d,%d", t, x + dx, y + dy)] end
    end end
  end
  if not e and t and F.cfg.rekey then                       -- (task 76e) the same object at that place under its old name
    for _, c in ipairs(X.list) do
      if not c.dup and c.x and math.abs(c.x - x) <= 1 and math.abs(c.y - y) <= 1 and c.t ~= t and valid(c.b) then
        local okT, ct = pcall(A.btype, c.b)
        if okT and ct == t and rekey(c) then e = c; break end
      end
    end
  end
  if not e or e.dup or not valid(e.b) then return nil end
  return e
end
-- still that building, at that place? (asked before a write: an object can be gone and its address used again)
local function same(e)
  if not valid(e.b) then return false end
  -- (lane 46) a building this copy is demolishing (the town module named it, coop_x_jobs J.gone) is never written:
  -- stock written into it makes the game register it in its region's building sets again (the chooser crash). 30 s:
  -- the index has dropped it by then; a demolish that failed is written again after that.
  local G = C and C.goneB
  if G and next(G) ~= nil then
    if e.addr == nil then local ok, a = pcall(function() return e.b:GetAddress() end); e.addr = ok and a or false end
    local gb = e.addr and G[e.addr]
    local gn = gb and C.goneBN and C.goneBN[e.addr]
    if gb and gn and e.nm and gn ~= e.nm then gb = nil; bump("goneOtherObj") end   -- (round 18) another object in its memory
    if gb and os.clock() - gb < 30 then bump("goneSkip"); return false end
  end
  local ok, k = pcall(keyOf, e.b)
  return ok and k == e.k
end
-- finished and not burning, read now (a site, an upgrade and a fire are the world module's business)
-- lane 42: a house being upgraded is lived in (its family stays, a villager refuels it: measured on the host, refuelDay
-- -1 -> 5 and refueled 0 -> 1 during a rival house's upgrade) but is not "finished"; in exact mode its house values
-- are carried then too
local function upgNow(e)
  local ok, u = pcall(function() return (not e.b.onFire) and e.b.isBeingUpgraded and true or false end)
  return ok and u == true
end
local function liveNow(e)
  local ok, live = pcall(function() return (not e.b.onFire) and e.b:IsConstructed() end)
  return ok and live == true
end
-- a storage building goods may be moved to and from: finished (or being upgraded: it keeps working), not burning
local function partnerOk(p)
  if not valid(p.b) then return false end
  local ok, good = pcall(function() return not p.b.onFire and (p.b:IsConstructed() or (p.b.isBeingUpgraded and true or false)) end)
  return ok and good
end

-- ---------------------------------------------------------------- PILES, fast (lane 76; both roles, exact mode)
-- Session l76k, two piles of the player's: (1) the host's pile came 0.27 s after the demolition with 2 logs; the
-- friend's pile stood empty 3.4 s (the host's next pass after its list of buildings was built again, then the
-- friend's own list). (2) the host's carriers took the last log and the pile was gone; the friend showed an empty
-- pile for 2.6 s and had it 3.4 s longer than the host. An empty pile is a state the host never shows.
-- Now: both copies look at the end of the game's list of buildings in every tick in which the number of buildings
-- changed or a demolition is under way, and take a new pile into their list at once. The host sends a new pile's
-- complete stock in that tick, never sends an emptied pile's zeros, and says "no longer sent" in the tick its pile is
-- gone. A friend writes a pile's stock in the tick the host's line and its own pile are both there, and removes its
-- pile in the tick the host's word comes.
pileThere = function(e)
  if not valid(e.b) then return false end
  local ok, k = pcall(keyOf, e.b)
  return ok and k == e.k
end
-- new piles at the end of the game's list (a new building is put at the end), taken into this copy's list
local function newPiles(S)
  local X = F.idx; local out = {}
  if not X then return out end
  local arr = S.eng.buildingArr; local n = #arr
  for i = n, math.max(1, n - F.cfg.pileTail + 1), -1 do
    local b = un(arr[i])
    if valid(b) then
      pcall(function()
        if b:GetType() ~= 88 then return end
        local k, x, y = keyOf(b)
        local old = X.map[k]
        if old and valid(old.b) and (addr(old.b) == addr(b) or pileThere(old)) then return end    -- known, or two with one name
        local op = b.ownerPawn
        local rival, camp = false, false
        if not mine(op) then
          if F.on.rivals and X.lords and X.lords[addr(op) or 0] then rival = true
          elseif F.on.camps and valid(op) and op.isBandit then camp = true
          else return end
        end
        local e = { b = b, k = k, t = 88, x = x, y = y, rival = rival or nil, camp = camp or nil, dump = true, store = false, res = false, direct = true }
        e.reg = addr(b.Region)
        do local okN, nm = pcall(function() return b:GetFName():ToString() end); if okN then e.nm = nm end end   -- (task 64e) its registration mark names it
        X.map[k] = e; X.list[#X.list + 1] = e; X.dumps[#X.dumps + 1] = e
        out[#out + 1] = e
      end)
    end
  end
  return out
end
-- true in a tick in which a new pile may have come: the number of buildings changed, or a demolition was sent or
-- applied here in the last 3 s (coop_x_jobs J.gone marks the building; its pile can come as the building goes)
local function pileLook(S, clock)
  local X = F.idx; if not X then return false end
  local okN, n = pcall(function() return #S.eng.buildingArr end)
  if not okN then return false end
  local look = n ~= F.pileN
  F.pileN = n
  local G = C.goneB
  if not look and G then for _, t in pairs(G) do if clock - t < 3.0 then look = true; break end end end
  return look
end
-- host: a new pile's complete stock goes out in this tick; a pile that is gone is told in this tick
local function hostPiles(S, clock)
  local X = F.idx; if not X or not X.dumps then return end
  if pileLook(S, clock) or F.pileRetry then
    F.pileRetry = nil
    newPiles(S)
  end
  local st = { clock = clock, n = F.passNo or 0, entries = {}, seen = {}, exact = true }
  -- every pile this host has sent: still in the list, and still there? (the list may have been built again since)
  for k in pairs(F.sent) do
    if k:sub(1, 3) == "88@" then
      local e = X.map[k]
      if not e or not pileThere(e) then st.entries[#st.entries + 1] = k .. "-"; F.sent[k] = nil; bump("pileGoneFast"); proofGone(k) end
    end
  end
  for _, e in ipairs(X.dumps) do
    if not e.goneTold then
      if not pileThere(e) then e.goneTold = true
      elseif e.direct and not F.sent[e.k] and not e.dup then
        -- a new pile: sent when its goods are in it (read from the game itself: the native table is of the frame's start)
        local okI, inv = pcall(invOf, e.b)
        if okI and next(inv) ~= nil then
          local ok, err = pcall(hostOne, st, e)
          if not ok then fail("read new pile " .. e.k, err) else bump("pileNewFast") end
        else
          e.seenAt = e.seenAt or clock
          if clock - e.seenAt < 1.0 then F.pileRetry = true end
        end
      end
    end
  end
  if #st.entries > 0 then bump("entries", #st.entries); sendList("F B ", st.entries, ";") end
end
-- friend: the host's stock of pile k is written now (the pile and the host's complete line are both here)
local function pileNow(k, clock)
  local H = F.host.b[k]; if not (H and H.full and F.exact) then return false end
  local X = F.idx; local e = X and X.map[k]
  if not (e and e.dump and not e.dup and pileThere(e)) then return false end
  local st = { ops = {} }
  evalExactF(st, k, H, e)
  for _, op in ipairs(st.ops) do
    local ok, err = pcall(doOpF, op, clock)
    if not ok then fail("write pile " .. k .. " good " .. tostring(op.g), err) end
  end
  if #st.ops > 0 then bump("pileWriteFast"); proofNote(e.b) end
  if goodsHintF then goodsHintF(k) end                      -- (lane 87, round 3: G1)
  return true
end
-- friend: new piles are taken in and filled; a pile the host's line named before this copy had it is filled as it comes
friendPiles = function(S, clock)
  local X = F.idx; if not X or not X.dumps then return end
  local look = pileLook(S, clock)
  if look or (F.pileWant and next(F.pileWant) ~= nil) then
    for _, e in ipairs(newPiles(S)) do
      bump("pileSeenFast")
      -- the pile holds what this copy's own game put into it (native rule "pilefree"). It is registered now (a write
      -- of amount 0), so this copy's carriers cannot take from it before the host's stock is written. An empty pile is
      -- not touched (the game's count after a write removes an empty pile).
      -- (task 76e round 2) ALSO when the host's line is here already: a new pile whose goods are the host's gets no
      -- write of its amounts, so without this it was never registered (session l7j, day 361: a rival's new pile
      -- 88@10000,6520 lost a large good on the friend for 0.67 s, a state the host never had)
      local okI, inv = pcall(invOf, e.b)
      if okI and next(inv) ~= nil then
        local a = addr(e.b)
        if a and not regdNow(a, e) and pcall(put, e.b, 16, 0) then F.regd[a] = e.nm or true; bump(pileNow(e.k, clock) and "pileRegFastHost" or "pileRegFast") end
      end
    end
  end
  -- (lane 64, task 64e) A PILE THE LIST TOOK IN BY ANOTHER WAY is registered in this tick too. Lane 83's l83r44a, day
  -- 345: the friend's own demolish made its pile of the host's new lodge (88@10345,-9038), but the facts list took it
  -- in by the new-building way (addNew: the native table named the new address), not by the look above, which then
  -- passed it as known: nothing registered it but the registration job, which walks every building once in 5 s behind
  -- the other jobs; and a pile whose goods equal the host's line gets no write from that line either. Unregistered,
  -- the pile is its own game's (native rule pilefree); by the friend's GOODS counters (pilefree +10 in that act: two
  -- piles of +4 each, and +2, a take's recount and refresh: INFERRED, not seen) its own game took the timber and
  -- removed the empty pile, while the host's pile stood until day 348. Sittings l64pl3 and l64pl4 (lane 2): the
  -- friend's piles of small stables were in the list 0.05 to 0.11 s after they came; by the rule of before registered
  -- only 2.46, 0.86 and 0.55 s after they came. Now every pile of the list that stands, holds goods and is not
  -- registered is registered here (one write of amount 0; l64pl4: in the tick it was in the list, 0.067 s after it
  -- came), and takes the host's stock at once if its line is here. Counted pileRegList. Switch F.on.pileRegAll = false.
  if F.on.pileRegAll ~= false and F.regd then
    for _, e in ipairs(X.dumps) do
      if not e.dup and not e.goneTold and pileThere(e) then
        local a = addr(e.b)
        if a and not regdNow(a, e) then
          local okI, inv = pcall(invOf, e.b)
          if okI and next(inv) ~= nil and pcall(put, e.b, 16, 0) then
            F.regd[a] = e.nm or true; bump("pileRegList")
            if F.host.b[e.k] then pileNow(e.k, clock) end
          end
        end
      end
    end
  end
  if F.pileWant then
    for k, t in pairs(F.pileWant) do
      if pileNow(k, clock) or clock - t > 5.0 then F.pileWant[k] = nil end
    end
  end
end

-- ---------------------------------------------------------------- SITES (lane 87; exact mode)
-- Run p87a (the player's sites, 7 of 7 finishes): a friend showed its site at HALF a bar for 0.4 to 1.4 s after the
-- host's had finished. The host's game takes the needed goods out of the Inventory at the finish; the stock line
-- with those goods gone was written into the friend's site while that site was still unfinished (its bar is half
-- goods, half work: goods 0, work 1). The host's "built" word (the sites module's B IS) travels apart from the stock.
-- Now the stock line itself says it: an unfinished building's entry carries cn=0, and the entry of the pass that
-- first sees it finished carries cn=1 beside the goods after the finish. A friend finishes its site (the sites
-- module's own finish, B.finishNow) before it writes those goods. cn=1 is sent once, on the host's own change from
-- unfinished to finished, never with a keyframe: a keyframe's "finished" could meet a new job a player has just
-- begun on that building here.
-- Is this building finished on this copy now? From the native building table of this frame (the record the stock
-- comes from: one moment), else, when asked (must), by the reflected read. nil: not known.
local function consHost(b, must)
  local N = rawget(C, "snap")
  if N and N.buildings and N.building and N.buildings() then
    local r = N.building(addr(b) or 0)
    if r then return r.cons == true end
  end
  if not must then return nil end
  local ok, c = pcall(function() return b.Data.constructed end)
  if ok then return c == true end
  return nil
end

-- (lane 89, round 5, item 1) ONE FAMILY MOVE, ONE SEND. l89h day 333: the host's rival moved family F8 from
-- 108@9800,7820 to 4@10880,6860 and took F25 out of 108, in one frame (108: 3 -> 1 families, 4: 1 -> 2). The pass read
-- 4 first and sent its list at 617.008; it read 108 0.27 s later (sent 617.282). A friend applied 4's list at once:
-- its reassignFamily took F8 out of 108 here, and 108 stood at 2 families for 0.57 s, a list the host never had,
-- until 108's own line came. Now when a building's list changes, every other building of its region that one of the
-- moved families left or joined is read in the same step and its changed list goes in the same send (st.workers):
--   a family that left: its workplace now on the host (the region's workerFamilies, assignedTo);
--   a family that joined: the building whose last sent list still names it (where a friend has it now).
-- Such a list leaves the running pass's unsent entries of that building behind (it is newer). A friend gets both lists
-- in one line and applies them in one look. Off: Coop.facts.on.workPair = false.
local function workIdsOf(s)
  local t = {}
  for x in tostring(s or ""):match("^([^/]*)"):gmatch("%d+") do t[tonumber(x)] = true end
  return t
end
local function workLineOf(b)
  local ids = {}; local a = b.assignedFamilyIDs
  for j = 1, #a do local v = a[j]; if type(v) ~= "number" then v = un(v) end; v = math.tointeger(tonumber(v)); if v then ids[#ids + 1] = v end end
  table.sort(ids)
  return (#ids > 0 and table.concat(ids, ",") or "-") .. "/" .. num(tonumber(b.numActiveWorkerFamilies) or 0)
end
-- (lane 89, round 7, the check) the families a sent worker list moved (in the old list and not the new, or the other
-- way round), their rows (fa) dated now on the host: coop_world.lua W.proofNoteFam
function F.famNotes(b, was, s)
  local Wd = rawget(C, "world")
  if not (Wd and Wd.cfg and Wd.cfg.proof and Wd.proofNoteFam and F.S and F.S.role == "host") then return end
  local old, new = workIdsOf(was), workIdsOf(s)
  local r = b.Region; local n = 0
  for fid in pairs(old) do if not new[fid] and Wd.proofNoteFam(r, fid) then n = n + 1 end end
  for fid in pairs(new) do if not old[fid] and Wd.proofNoteFam(r, fid) then n = n + 1 end end
  if n > 0 then bump("famNoted", n) end
end
local function workPartners(st, e, b, was, s)
  if F.on.workPair == false then return 0 end
  local X = F.idx; if not (X and X.list and e.reg) then return 0 end
  local old, new = workIdsOf(was), workIdsOf(s)
  local left, joined = {}, {}
  for fid in pairs(old) do if not new[fid] then left[#left + 1] = fid end end
  for fid in pairs(new) do if not old[fid] then joined[fid] = true end end
  if #left == 0 and next(joined) == nil then return 0 end
  local cand = {}
  if #left > 0 then
    local fams = b.Region.workerFamilies; local nf = #fams
    for _, fid in ipairs(left) do
      if fid >= 0 and fid < nf then
        local w = fams[fid + 1].assignedTo
        local a = valid(w) and addr(w)
        local e2 = a and entryAt(X, a)
        if e2 and e2 ~= e then cand[#cand + 1] = e2 end
      end
    end
  end
  if next(joined) ~= nil then
    for _, e2 in ipairs(X.list) do
      local L2 = e2 ~= e and e2.reg == e.reg and F.sent[e2.k]
      if L2 and L2.w then
        for fid in pairs(workIdsOf(L2.w)) do if joined[fid] then cand[#cand + 1] = e2; break end end
      end
    end
  end
  local run
  for _, j in ipairs(F.jobs) do if j.name == "hostPass" and j.st.entries then run = j.st end end
  local n, done = 0, {}
  for _, e2 in ipairs(cand) do
    local L2 = F.sent[e2.k]
    local b2 = e2.b
    local ownW2 = not e2.rival and not e2.camp and F.on.ownWorkers ~= false and st.exact
    -- the same gate as the pass's worker block: a finished building or one being upgraded (an entry not read since the
    -- list was built has neither mark yet: finished and not burning, read now)
    local liveOK = e2.live or e2.upg
    if liveOK == nil and valid(b2) then local okL, l = pcall(function() return (not b2.onFire) and b2:IsConstructed() end); liveOK = okL and l == true end
    if not done[e2.k] and L2 and liveOK and not e2.dup and not e2.dump and not e2.gone and e2.reg == e.reg and (e2.rival or ownW2) and valid(b2) then
      done[e2.k] = true
      local s2 = workLineOf(b2)
      if L2.w ~= s2 then
        local head = e2.k .. "="
        for _, list in ipairs({ st.workers or {}, (run and run ~= st and run.workers) or {} }) do
          for i = #list, 1, -1 do if list[i]:sub(1, #head) == head then table.remove(list, i); bump("workPairOlder") end end
        end
        local was2 = L2.w
        L2.w = s2; L2.tW = os.clock()
        st.workers = st.workers or {}; st.workers[#st.workers + 1] = head .. s2
        proofNoteS(b2, "bw"); pcall(F.famNotes, b2, was2, s2)          -- (lane 89, round 7, the check)
        n = n + 1; bump("workPair")
      elseif F.cfg.notePartners ~= false then
        -- (lane 89, round 12, the check) a partner whose list has not changed yet is dated too, at the send of the
        -- line that moved the family: l82n1 day 366, the friend applied 119@10400,6880's line (family 24 joined) at
        -- 586.783 and its game took the family out of 32@10240,8120 at once; the host's dated reads of 32@ had 2 at
        -- 586.463 and 1 only at 586.915 (a poll limit). This read says what the host's 32@ was when that line left.
        proofNoteS(b2, "bw"); bump("workPairSame")
      end
    end
  end
  return n
end

-- ---------------------------------------------------------------- host: read and send
-- Reading costs about 25 us per property (measured: 10 ms for 38 buildings each second), so not everything is read
-- on every pass: whether the building is finished and not burning every 4th pass; the rule values every 2 s (their
-- floor); a building whose stock has not changed on 6 passes in a row only every 4th pass (a house, an idle
-- workshop), until it changes again.
hostOne = function(st, e)
  local b = e.b
  local exact = st.exact                                    -- exact mode: the stock of every building, whatever it is
  if e.rival and not exact then return end                  -- lane 39: a rival's building only in exact mode
  if e.camp and not exact then return end                   -- lane 42: a bandit camp's stock only in exact mode
  -- (task 76e) exact mode: a type changed in place is seen at this read (not at every 4th pass) and the entry renamed
  -- at once; the new name goes whole in this line, the old one is told "no longer sent" in the same line
  if exact and F.cfg.rekey and not e.dump and not e.gone then
    local okT, t = pcall(A.btype, b)
    if okT and t ~= e.t then
      local old = rekey(e)
      if old then
        if F.sent[old] then F.sent[old] = nil; st.entries[#st.entries + 1] = old .. "-" end
        st.stale = true                                     -- the whole list is still built again
      end
    end
  end
  if e.store and not e.res and not exact then return end    -- nothing of a plain storage building is sent from here
  local clock = st.clock
  local L = F.sent[e.k]
  -- (lane 76) a pile the game has taken away is not read again: its actor stays readable for a while, cleared
  if e.dump and F.on.pileFast and not pileThere(e) then st.stale = true; return end
  if e.liveAt == nil or st.n - e.liveAt >= 4 then
    local live = (not b.onFire) and b:IsConstructed() and true or false
    local t = A.btype(b)
    if t ~= e.t then st.stale = true; live = false; e.gone = true end      -- another type now (a house that grew): its name changed
    e.live = live; e.liveAt = st.n
    e.upg = exact and not live and upgNow(e) or nil                           -- lane 42
  end
  if e.gone then return end                                 -- its old name is told "no longer sent"; the new list has its new name
  if not e.live and not exact then return end               -- burning; a site or an upgrade (the world module's rule)
  local full = false
  if not L then L = { g = {}, v = {}, tFull = clock - math.random() * F.cfg.keyEvery * 0.5, tR = -1e9, quiet = 0, phase = math.random(0, 3) }; F.sent[e.k] = L; full = true
  elseif clock - L.tFull >= F.cfg.keyEvery then full = true end
  st.seen[e.k] = true
  -- (exact mode reads every building on every pass: a change must not wait up to 4 s for its turn)
  if not full and not exact and L.quiet >= 6 and (st.n + L.phase) % 4 ~= 0 then return end
  local items = {}
  -- (lane 87, cure 3) A SITE'S GOODS AND ITS WORK FROM ONE MOMENT. The bar is half goods, half work; the goods went out
  -- in this entry, the work in the values module's HW P (its POLL every 0.5 s), and a friend wrote each in the tick it
  -- came: for up to half a second a pair the host never had at one moment (C4: 13 readings at two decimals in session
  -- l87c). Now a site's entry carries the work fraction of this tick (wq: its bits, a whole number, from a SITEHP POLL
  -- of this tick), and its goods are read through reflection in this same tick (the native table can be up to 0.1 s
  -- older). Finished or not from this moment too (the building's own word): a building the table shows unfinished, or
  -- one last sent unfinished. siteNow: true = a site now, false = finished now (it was a site), nil = not this path.
  local siteNow = nil
  if exact and F.on.bar and F.on.wq ~= false and F.on.stock and not e.dump and F.S and F.S.role == "host" then
    local was = L.v.cn == 0 or F.unfin[e.k] == true
    local tab = consHost(b, false)                          -- the table's word (nil: no table, or not in it)
    if was or tab == false or (tab == nil and not e.live) then
      local okC, c = pcall(function() return b.Data.constructed end)
      if okC and type(c) == "boolean" then siteNow = (c == false) end
    end
  end
  if F.on.stock and (exact or not e.store) then
    local refl = e.direct or siteNow ~= nil
    local inv = refl and invOf(b) or invHost(b); local n0 = #items
    -- (lane 76, task 76h) A building the game has just taken away (demolished) stays readable for a while, cleared:
    -- its list reads empty. Sent as "every good 0" it emptied a friend's building, which a friend still has until
    -- the people module removes it: session l76t, 8 demolitions of a rival's buildings on the host: the friend
    -- showed the building EMPTY for 0.28 to 1.2 s before it was gone there (a state the host never had: the host's
    -- building goes with its goods in it, in one tick). So a building whose goods are all gone at once is looked
    -- at first: still that building at that place? If not, nothing of it is sent; "no longer sent" follows with
    -- the host's next list. (A pile has its own rule above.)
    if not e.dump and L and next(inv) == nil and next(L.g) ~= nil and not pileThere(e) then
      st.stale = true; e.gone = true; bump("goneNotRead"); return
    end
    -- (lane 76) a pile whose last goods were just taken: the game removes it within a moment. Its empty state is not
    -- sent (session l76k: a friend showed the empty pile 2.6 s); "no longer sent" follows in the tick it is gone.
    -- A pile that stays empty for cfg.pileEmpty s is sent empty after all.
    if e.dump and F.on.pileFast and L and next(inv) == nil and next(L.g) ~= nil then
      L.emptyAt = L.emptyAt or clock
      if clock - L.emptyAt < F.cfg.pileEmpty then bump("pileEmptyHeld"); return end
    elseif L then L.emptyAt = nil end
    -- (lane 89, round 12, the check) a COMPLETE entry whose goods all went since the last entry lists no good (the
    -- complete list replaces the friend's), so the note below did not come: l89x day 414, 6@8740,8440's entry
    -- "6@8740,8440!|an=0,..." at +665 ms emptied the friend's stock (its 0 at +761 ms) while the host's dated reads had
    -- 2 at +518 and 0 only at +847 (a poll limit). Such an entry is noted too: the host's read is dated at this read.
    local emptied = full and next(inv) == nil and L and type(L.g) == "table" and next(L.g) ~= nil and F.cfg.noteEmptied ~= false
    for g, a in pairs(inv) do if full or L.g[g] ~= a then items[#items + 1] = g .. "=" .. num(a) end end
    if not full then for g in pairs(L.g) do if inv[g] == nil then items[#items + 1] = g .. "=0" end end end
    L.g = inv
    if #items > n0 and not full then L.quiet = 0 else L.quiet = L.quiet + 1 end
    -- lane 41 (scene module): the shown goods follow the stock; a building whose stock changed is read again there
    if #items > n0 then local Qs = rawget(C, "scene"); if Qs and Qs.stockSeen then pcall(Qs.stockSeen, e.k) end end
    -- lane 76 (timing proof, a test tool): the stock row as it is at this read, dated. Every amount a friend writes
    -- is one this pass read, so the host's kept reads then hold every value a friend can show.
    if #items > n0 or emptied then proofNote(b, not refl) end   -- (task 76e: and the native table's row it was sent from; lane 87: not for a site's reflected read; lane 89: or emptied)
    if emptied then bump("noteEmptied") end
  end
  -- (lane 89, round 17, item 4; lane 82's l82s2 day 381 bs 3@9461,6964 numStoredGeneric) THE HOST'S STORAGE COUNTERS. The
  -- host's game keeps a building's counters (numStoredGeneric / Large / Pantry) apart from its goods and does not recount
  -- them at every change: that house's counter stood at 4 for 3.2 s while its goods summed 6, and here every write of goods
  -- recounts, so this copy showed 6. They go out with the entry when they changed (and whole with a keyframe), and a friend
  -- whose own counters differ with its goods as the host's gets the host's (see evalExact). Off: Coop.facts.on.counters = false.
  if exact and F.on.counters ~= false and F.on.stock and not e.dump then
    local cv = countersHost(b)
    if cv and (full or L.cnt ~= cv) then L.cnt = cv; items[#items + 1] = "nc=" .. cv; bump("cntSent") end
  end
  -- (lane 87) finished or not, in the entry that carries the stock of that moment (see SITES)
  if exact and F.on.bar and F.on.stock and not e.dump then
    local was = L.v.cn == 0 or F.unfin[e.k] == true
    local cons
    if siteNow ~= nil then cons = not siteNow else cons = consHost(b, was or not e.live) end     -- (lane 87, cure 3)
    if cons == false then
      F.unfin[e.k] = true
      if full or L.v.cn ~= 0 then items[#items + 1] = "cn=0"; L.v.cn = 0 end
      -- (lane 87, cure 3) the work fraction of this tick (a fraction of 1 is right here: every part full, goods missing)
      if siteNow == true then
        local Vv = rawget(C, "values")
        local okU, u = false, nil
        if Vv and Vv.fracNow then okU, u = pcall(Vv.fracNow, e.k, addr(b)) end
        if okU and type(u) == "number" and (full or L.v.wq ~= u) then items[#items + 1] = "wq=" .. string.format("%d", u); L.v.wq = u; bump("wqSent") end
      end
    elseif cons == true and was then
      -- (lane 89, round 17, item 2) the host's cart look goes out before this word (the host's new carts are in its
      -- buildings' lists since the finish; a friend finishes on this word and makes the same carts: coop_x_scene.lua Q.cartsNow)
      do local Qs = rawget(C, "scene"); if Qs and Qs.cartsNow then pcall(Qs.cartsNow, "cn=1") end end
      F.unfin[e.k] = nil; L.v.cn = 1; L.v.wq = nil
      items[#items + 1] = "cn=1"; bump("builtSent")
      F.t.lv = -1e9                                       -- (lane 87) its level (F L) goes out in the next tick, not up to 2 s later
    end
  end
  -- lane 42: in exact mode every 1 s (exactValuesEvery), and a rival's own settings (build priority, fuel) also on his
  -- sites and upgrades: his AI sets a site's priority on the host only (measured: 4 sites 1 / 4, 2 / 4, 3 / 4)
  -- (task 76e round 3) a house's or a rival building's own animal count (its animals list), for a friend's choice of
  -- which animal goes when its town has more than the host's (liveOne)
  if exact and (e.res or e.rival) and not e.dump and F.on.livestock then
    local okA, na = pcall(function() return #b.animals end)
    if okA and type(na) == "number" and (full or L.na ~= na) then L.na = na; items[#items + 1] = "an=" .. na end
  end
  -- (lane 64, the lead's call of 2026-11-21: the repair rule) a building's animals and oxen lists by kind, for a friend's
  -- repair (liveRepair): with every whole line while it holds any, and when they change ("0" once when it holds none
  -- any more). A building of the host that never sent them holds none.
  if exact and not e.dump and F.on.livestock and F.on.repair ~= false then
    local okK, akT, okT = pcall(function() return kindsText(kindsOf(b, "animals")), kindsText(kindsOf(b, "oxen")) end)
    if okK and akT then
      if (full and akT ~= "0") or (L.ak or "0") ~= akT then L.ak = akT; items[#items + 1] = "ak=" .. akT end
      if (full and okT ~= "0") or (L.ok or "0") ~= okT then L.ok = okT; items[#items + 1] = "ok=" .. okT end
    end
    -- (lane 64, the lead's call on rel-0.2.8-int18) per animal: the names of both lists in slot order (nh, nw) and the
    -- animal space cache (sc), like ak / ok: with every whole line while there is any, and when they change
    if F.on.repairNames ~= false then
      local okN, nh, nw = pcall(function() return namesText(b, "animals"), namesText(b, "oxen") end)
      if okN and nh then
        if (full and nh ~= "-") or (L.nh or "-") ~= nh then L.nh = nh; items[#items + 1] = "nh=" .. nh end
        if (full and nw ~= "-") or (L.nw or "-") ~= nw then L.nw = nw; items[#items + 1] = "nw=" .. nw end
      end
      if (okN and (nh ~= "-" or nw ~= "-")) or CACHE_TYPES[e.t or -1] or (L.sc and L.sc ~= "0.0.0.0") then
        local c = cacheOf(b)
        local sc = c and table.concat(c, ".") or nil
        if sc and ((full and sc ~= "0.0.0.0") or (L.sc or "0.0.0.0") ~= sc) then L.sc = sc; items[#items + 1] = "sc=" .. sc end
      end
    end
  end
  local vEvery = exact and F.cfg.exactValuesEvery or F.cfg.valuesEvery
  local vRead = exact and vEvery - (tonumber(F.cfg.valuesSlack) or 0) or vEvery      -- (lane 89) see cfg.valuesSlack
  local vNoted = false
  if F.on.values and (e.res or e.rival) and (e.live or e.upg or (e.rival and exact and not e.dump)) and (full or clock - L.tR >= vRead or (F.vNow ~= nil and L.tR < F.vNow)) then
    L.tR = clock
    for _, R in ipairs(F.rules) do
      if R.on ~= false and (not R.rival or e.rival) and (R.rival or e.res) and (e.live or R.rival or (e.upg and not R.rival)) then
        local x = b[R.p]
        if R.k == "b" then x = x and 1 or 0 end
        if type(x) == "number" and (full or L.v[R.c] ~= x) then
          items[#items + 1] = R.c .. "=" .. num(x); L.v[R.c] = x; vNoted = true
          if R.c == "mp" and exact then items[#items + 1] = "md=" .. F.S.eng:getDaysTotal() end
        end
      end
    end
    if vNoted then proofNoteS(b, "hv") end                  -- (lane 89, the check)
  end
  -- lane 42: a house's market goods (distributedGoods: the goods records the region's distribution gave it), in the
  -- host's order, on change and with the keyframe: F D <bkey>=<type>:<amount>,...|-;...
  if exact and F.on.dist and (e.res or e.stall) and not e.dump then   -- (stalls: lane 42 round two)
    local okD, d = pcall(distOf, b)
    if okD and (full or L.dg ~= d) then L.dg = d; st.dist = st.dist or {}; st.dist[#st.dist + 1] = e.k .. "=" .. d; proofNoteS(b, "bd") end
  end
  if full then L.tFull = clock; st.entries[#st.entries + 1] = e.k .. "!|" .. table.concat(items, ",")
  elseif #items > 0 then st.entries[#st.entries + 1] = e.k .. "|" .. table.concat(items, ",") end
  -- lane 39: which families work in a rival's building (its AI assigns them on the host only), every 2 s and with the
  -- keyframe: <bkey>=<family ids rising, or ->/<active families>
  -- (lane 64, task 64d3) also while the building is being upgraded (exact mode, e.upg): a rival house's artisan change
  -- keeps its family at work on the host (assignedFamilyIDs 1 through the conversion), and with the line held back
  -- for the whole conversion a friend stood at 0 for 28 to 33 s (sessions l64pin17, l64pin18: 8@9605,7353 and
  -- 8@9639,7581, the audit's item 6), until the conversion was finished on the host's word
  -- (lane 82, l87n: a new rival stall 3.05 s late on a friend) in exact mode at every pass: a family put to work sets its
  -- stall up in the same frame on the host, and the friend's copy of that stall waits for this line (the worker call);
  -- read once a second it came up to 1.6 s late. One list read; the line still goes out only when it changed.
  -- (lane 82, int7: the sync bar) the lord's own buildings too (F.on.ownWorkers): each copy's game fills an open place
  -- itself, the same family at the same moment while the idle lists are equal (st82u3: 0.21 s apart), but nothing
  -- carried the host's choice if they were not; the friend now applies the host's list (see friendWorkers)
  local ownW = not e.rival and not e.camp and F.on.ownWorkers ~= false and exact
  if (e.rival or ownW) and F.on.rivalWorkers and (e.live or e.upg) and not e.dump and (full or exact or clock - (L.tW or -1e9) >= vEvery) then
    L.tW = clock
    local ids = {}; local a = b.assignedFamilyIDs
    for j = 1, #a do local v = a[j]; if type(v) ~= "number" then v = un(v) end; v = math.tointeger(tonumber(v)); if v then ids[#ids + 1] = v end end
    table.sort(ids)
    local s = (#ids > 0 and table.concat(ids, ",") or "-") .. "/" .. num(tonumber(b.numActiveWorkerFamilies) or 0)
    if full or L.w ~= s then
      -- (lane 64, the lead's call on rel-0.2.9-int6, item 1's diagnostics; l64pin32) a building's worker line sent while it
      -- is being upgraded is logged (a rival's; since lane 82's int7 the lord's own too): whether the host told a friend
      -- of a family its AI put to work with a change
      if e.upg and L.w ~= s and F.on.workDiag ~= false then log("workers of %s sent while it is being upgraded: %s (was %s)", e.k, s, tostring(L.w or "not sent")) end
      local was = L.w
      L.w = s; st.workers = st.workers or {}; st.workers[#st.workers + 1] = e.k .. "=" .. s
      proofNoteS(b, "bw")                                   -- (lane 89, the check)
      pcall(F.famNotes, b, was, s)                          -- (lane 89, round 7, the check: the moved families' rows)
      -- (lane 89, round 5) the other building of a moved family in the same send (see workPartners)
      if was and was ~= s then local okP, eP = pcall(workPartners, st, e, b, was, s); if not okP then fail("partners " .. e.k, eP) end end
    end
  end
end

local function hostPassJob(st)
  local X = F.idx; if not X then return true end
  if not st.list then
    F.passNo = (F.passNo or 0) + 1
    st.list = X.list; st.i = 0; st.entries = {}; st.seen = {}; st.clock = os.clock(); st.n = F.passNo
    st.exact = hostExact()
    return false
  end
  st.i = st.i + 1
  local e = st.list[st.i]
  if e then
    if not valid(e.b) then st.stale = true
    elseif not e.dup and (st.exact or not e.dump) then
      local ok, err = pcall(hostOne, st, e)
      if not ok then fail("read " .. e.k, err) end
    end
    return false
  end
  if st.stale then needIndex(st.clock, true) end           -- a building of the list is gone or has another type: build the list again
  for k in pairs(F.sent) do if not st.seen[k] then st.entries[#st.entries + 1] = k .. "-"; F.sent[k] = nil; if F.unfin then F.unfin[k] = nil end end end
  if #st.entries > 0 then bump("entries", #st.entries); sendList("F B ", st.entries, ";") end
  if st.workers and #st.workers > 0 then bump("workersSent", #st.workers); sendList("F W ", st.workers, ";") end
  if st.dist and #st.dist > 0 then bump("distSent", #st.dist); sendList("F D ", st.dist, ";") end      -- lane 42
  bump("passes")
  local dur = os.clock() - st.clock; bump("passSecs", dur); if dur > (F.stats.passMax or 0) then F.stats.passMax = dur end   -- (lane 89)
  return true
end
-- (lane 89, task 89 item 5) host: what a running pass has read goes out at the end of a tick, once cfg.passFlush s after
-- the pass's start or its last send. A pass gets a share of each frame (runJobs), and everything it read waited for its
-- end: l89c at speed 8, a pass of 2.5 s; the host's day step put a rival house's refueled at 0 at 446.94 and its entry
-- went out at 449.51 (on the friend 3.1-3.5 s late), and two houses' market goods 4.0-4.5 s late. ORDER: one
-- building's F B, F W and F D come from one read (hostOne, one step) and leave in the same send, as at a pass's end
-- (B, then W, then D); all of a pass's entries have left before the next pass starts (its end sends the rest); hostFast
-- runs before the jobs in a tick, and takes a running pass's unsent entries of a building ahead of its own read
-- (F B; with on.fastOrder F W and F D too). So a friend never has one part of a building from a later read than
-- another part, nor an older read after a newer one. Off: Coop.facts.cfg.passFlush = 0.
local function passSend(st)
  local n = #st.entries + (st.workers and #st.workers or 0) + (st.dist and #st.dist or 0)
  if n == 0 then return false end
  if #st.entries > 0 then bump("entries", #st.entries); sendList("F B ", st.entries, ";"); st.entries = {} end
  if st.workers and #st.workers > 0 then bump("workersSent", #st.workers); sendList("F W ", st.workers, ";"); st.workers = {} end
  if st.dist and #st.dist > 0 then bump("distSent", #st.dist); sendList("F D ", st.dist, ";"); st.dist = {} end
  return true
end
local function passFlush(now)
  local every = tonumber(F.cfg.passFlush) or 0
  if every <= 0 then return end
  for _, j in ipairs(F.jobs) do
    local st = j.st
    if j.name == "hostPass" and st.entries and st.clock and now - (st.sentT or st.clock) >= every then
      st.sentT = now
      if passSend(st) then bump("passFlushes") end
    end
  end
end
-- (lane 89, task 89 item 5) THE DAY PASS. The host's day step changes the rule values of every house at once (refueled,
-- refuelDay, needsRefueling, the mourning and market days), and the pass that carries them took up to 2.5 s at speed 8
-- (above); a pass already running at the day change read part of the town before the step, so those buildings waited
-- for the next pass. In exact mode the whole pass now runs in the day change's tick: what the running pass read before
-- the step leaves first (older before newer), the running pass is dropped, and every building is read and sent in
-- this tick, each building's F B, F W and F D from one read in one send. A pass costs about 0.25 ms a building (10 ms
-- for 38 in the game), once a game day. Off: Coop.facts.on.dayPass = false (the pass started at once, as before).
local function dayPass(S, clock)
  for i = #F.jobs, 1, -1 do
    local j = F.jobs[i]
    if j.name == "hostPass" then
      if j.st.entries then passSend(j.st) end
      table.remove(F.jobs, i)
    end
  end
  local st = {}; local n = 0; local cap = (F.idx and #F.idx.list or 0) + 8
  repeat n = n + 1 until hostPassJob(st) or n > cap
  F.t.pass = clock; bump("dayPasses")
end

-- livestock of every owned region by kind
local function ownedRegions(S)
  local t = {}; local arr = S.eng.regions
  for i = 1, #arr do local r = un(arr[i]); if valid(r) and mine(r.ownerPawn) then local k = rkey(r); if k then t[#t + 1] = { r = r, k = k } end end end
  return t
end
-- lane 39: livestock also of every rival lord's town in exact mode (a rival's animals, oxen and horses included, are
-- counted among the region's residents: Schenfurt showed 89 / 88 with one horse more on the host)
local function liveRegions(S, exact)
  local t = ownedRegions(S)
  local W = rawget(C, "world")
  if exact and F.on.rivals and W and W.rivalTown then
    local arr = S.eng.regions
    for i = 1, #arr do local r = un(arr[i]); if valid(r) and W.rivalTown(r) then local k = rkey(r); if k then t[#t + 1] = { r = r, k = k, rival = true } end end end
  end
  return t
end
local function liveCounts(r)
  local t = {}
  for role = ROLE_MIN, ROLE_MAX do
    if role ~= ROLE_HARE then
      local ok, c = pcall(function() return r:GetTotalLivestockCountOfType(role) end)
      if ok and type(c) == "number" then t[role] = c end
    end
  end
  return t
end
-- The count per kind costs 13 calls a region, so it is made only when the region's total changed (one call) and
-- with every keyframe.
-- (lane 89, round 2, item 2) A REGION'S PROBLEMS LIST (Region.problems: what the region panel's problem icons show) is
-- worked out by each copy's game itself (Region.updateProblems) at its own times. l89f day 382: the rival town zwei's
-- list had 3 on the host from before -3 s and 2 on the friend until +1.06 s (its other approval values equal). The
-- host now says each region's count when it changed (F P <rkey>=<n>;..., looked at every cfg.probEvery s, and with
-- every keyframe), and a friend runs the game's own updateProblems for that region in the tick the line comes, from
-- its own inputs (the families' marks and the rest are carried already). A list that still differs after it is counted
-- (probDiffer: its inputs differ). Switch Coop.facts.on.problems.
local function hostProblems(S, clock)
  local items = {}
  local full = clock - (F.t.probKey or -1e9) >= F.cfg.keyEvery; if full then F.t.probKey = clock end
  local arr = S.eng.regions
  for i = 1, #arr do
    local r = un(arr[i])
    if valid(r) then
      local k = rkey(r)
      local ok, n = pcall(function() return #r.problems end)
      if k and ok and type(n) == "number" and (full or F.sentP[k] ~= n) then items[#items + 1] = k .. "=" .. n; F.sentP[k] = n end
    end
  end
  if #items > 0 then sendList("F P ", items, ";"); bump("probSent", #items) end
end
local function hostLive(S, clock)
  local key = clock - (F.t.liveKey or -1e9) >= F.cfg.keyEvery
  if key then F.t.liveKey = clock end
  for _, R in ipairs(liveRegions(S, hostExact())) do
    local tot = R.r:getTotalLivestockCount()
    if key or F.sentA[R.k] == nil or F.liveTot[R.k] ~= tot then
      F.liveTot[R.k] = tot
      local c = liveCounts(R.r); local items = {}
      for role = ROLE_MIN, ROLE_MAX do if c[role] and c[role] ~= 0 then items[#items + 1] = role .. "=" .. c[role] end end
      local line = #items > 0 and table.concat(items, ",") or "-"
      if key or F.sentA[R.k] ~= line then F.sentA[R.k] = line; send("F A " .. R.k .. " " .. line) end
    end
    -- (lane 64, per animal) the town's animals in no building's list, by name and place (every 2 s; on change)
    if F.on.repairNames ~= false and F.on.repair ~= false and hostExact() then
      F.sentN = F.sentN or {}; F.tN = F.tN or {}
      if key or clock - (F.tN[R.k] or -1e9) >= 2.0 then
        F.tN[R.k] = clock
        local okH, txt = pcall(function() return homelessText(homelessOf(S, R.r)) end)
        if okH and txt and (key or F.sentN[R.k] ~= txt) then F.sentN[R.k] = txt; send("F N " .. R.k .. " " .. txt) end
      end
    end
  end
end

-- the family marks, a family per step
local function famEntry(f, i)
  local cs = f.ConsumptionStatus
  local home = "-"; local h = f.familyHome
  if valid(h) then local ok, k = pcall(keyOf, h); if ok then home = k end end
  local v = {}
  for j, p in ipairs(FAM) do local x = cs[p]; if type(x) == "boolean" then x = x and 1 or 0 end; v[j] = type(x) == "number" and num(x) or "-" end
  return i .. ":" .. table.concat(v, ":") .. ":" .. home
end
-- (lane 86, round 3) A region's family list is read a family a step, over several ticks when the job's budget runs
-- out. A family that left the list at a place already read moved every later one down a place (a family is its place:
-- Region.workerFamilies, the familyID the game's own functions take): the line then lacked a family and named the one
-- after it twice or not at all. Coop.walk (coop_walk.lua, a family told by K.familyId): when the list moved since the
-- last step the region is read again from its first family (three times at most); then its line waits for the next job.
local function famReset(st) st.i = 0; st.cur = {} end
local function famNext(st, K)
  if K then K.passEnd(st) end
  st.ri = st.ri + 1; st.i = 0; st.cur = {}
end
local function hostFamJob(st)
  if not st.regs then st.regs = liveRegions(F.S, hostExact()); st.ri = 1; st.i = 0; st.cur = {}; return false end   -- lane 42: rival towns too (exact mode)
  local R = st.regs[st.ri]; if not R then return true end
  local K = rawget(C, "walk")
  if not valid(R.r) then famNext(st, K); return false end
  local fams = R.r.workerFamilies
  if K and K.check(st, fams, famReset, "hostFam") == "drop" then bump("famDropped"); famNext(st, K); return false end
  st.i = st.i + 1
  if st.i <= #fams then
    local f = fams[st.i]
    st.cur[st.i] = famEntry(f, st.i)
    if K then K.note(st, fams, st.i, f, K.familyId) end
    return false
  end
  local last = F.sentM[R.k] or {}; local items = {}
  for i, s in ipairs(st.cur) do if st.key or last[i] ~= s then items[#items + 1] = s end end
  F.sentM[R.k] = st.cur
  if #items > 0 then sendList("F M " .. R.k .. " ", items, ";") end
  famNext(st, K)
  return false
end

-- (lane 89, task 89 item 5) THE FAMILIES' MARKS AT THE HOST'S DAY CHANGE, in one tick. The host's day step changes many
-- marks at once (hunger, cold, ...); the job above reads a family a step over several ticks, and a friend then looks
-- twice (famWait) before it writes a one-step difference: session check l89b day 371, a rival family's hunger reached
-- the friend 3.4 to 4.0 s after the host's day step (the host's 2 from 2.1 s before the friend's reading, the friend's
-- 1 until 1.0 s after it). So in the tick the host's day changes, every followed family is read in that tick (a
-- region's list cannot move within one tick) and what changed goes out at once: the friend's own day change, which
-- comes after the host's, then sets the host's new word (famDayChange). Off: Coop.facts.on.famDayFast = false.
local function famNow(S)
  local n = 0
  -- a family job that is half way (it read some families before this day step) would end by sending those older marks
  -- after these: it is dropped, and the next one starts at its turn from the marks sent here (F.sentM)
  for i = #F.jobs, 1, -1 do if F.jobs[i].name == "hostFam" then table.remove(F.jobs, i); bump("famDayJobDropped") end end
  for _, R in ipairs(liveRegions(S, hostExact())) do
    if valid(R.r) then
      local fams = R.r.workerFamilies; local cur, items = {}, {}
      for i = 1, #fams do cur[i] = famEntry(fams[i], i) end
      local last = F.sentM[R.k] or {}
      for i, e in ipairs(cur) do if last[i] ~= e then items[#items + 1] = e end end
      F.sentM[R.k] = cur
      if #items > 0 then sendList("F M " .. R.k .. " ", items, ";"); n = n + #items end
    end
  end
  bump("famDayFast"); if n > 0 then bump("famDayFastItems", n) end
  return n
end

-- ---------------------------------------------------------------- building levels (lane 24)
-- A house that burns becomes a ruin (type 75) that keeps the house's level (lv 2) in the running game, but the save
-- the host hands out holds level 1 for it (measured: host 75@9786,-7826 lv 2; a friend that loaded that save alone:
-- lv 1, everything else of the ruin equal). The level is what the daily comparison reads and what the house is built
-- back to, so a friend that loaded alone differed again within two days and asked again (4 loads in a row in one
-- sitting). So the host says every building's level (on change, and complete with every keyframe: after a load, a
-- join, a resync), and a friend writes the host's level on a finished building that is not being upgraded.
--   F L <bkey>=<lv>;...
local function hostLevels(clock)
  local X = F.idx; if not X then return end
  F.sentL = F.sentL or {}
  local items = {}
  for _, e in ipairs(X.list) do
    if not e.dup and valid(e.b) then
      local ok, lv = pcall(function() return e.b.lv end)
      if ok and type(lv) == "number" and F.sentL[e.k] ~= lv then F.sentL[e.k] = lv; items[#items + 1] = e.k .. "=" .. num(lv) end
    end
  end
  if #items > 0 then sendList("F L ", items, ";"); bump("lvSent", #items) end
end
-- (lane 87) the sites module finished this building here on the host's word (coop_sites.lua finishHere)
function F.finishedHere(k) F.finAt = F.finAt or {}; F.finAt[k] = os.clock() end
local function friendLevels(clock)
  F.lvSaid = F.lvSaid or {}
  local finAt, lineAt = F.finAt or {}, F.hostLT or {}
  for k, t in pairs(finAt) do if clock - t > 10.0 then finAt[k] = nil end end
  for k, want in pairs(F.hostL or {}) do
    local e = byKey(k)
    if e then
      local ok, fixed, was, held = pcall(function()
        local b = e.b
        if b.onFire or b.isBeingUpgraded or not b:IsConstructed() then return false end
        local cur = b.lv
        if cur == want then return false end
        -- (lane 87) finished here on the host's word a moment ago, and the host's level line is older than that finish
        local fin = finAt[k]
        if fin and clock - fin < F.cfg.lvAfterFinish and (lineAt[k] or -1e9) < fin and type(cur) == "number" and type(want) == "number" and cur > want then
          return false, cur, true
        end
        b.lv = want
        return b.lv == want, cur
      end)
      if ok and held then bump("lvAfterFinish") end
      if ok and fixed then
        bump("lvFix")
        if (F.stats.lvFix or 0) <= 30 or F.lvSaid[k] ~= want then F.lvSaid[k] = want; log("level of %s set to the host's %s (was %s)", k, tostring(want), tostring(was)) end
      elseif not ok then fail("level " .. k, fixed) end
    end
  end
end

function F.keyframe()
  F.sent = {}; F.sentA = {}; F.sentM = {}; F.sentX = nil; F.sentL = {}; F.sentN = {}; F.sentP = {}
  if F.t then F.t.pass = 0; F.t.liveKey = nil; F.t.famKey = nil; F.t.live = 0; F.t.fam = 0 end
  return "keyframe queued"
end

-- (task 76e) host, exact mode: the buildings whose record of the native table changed (coop_snap.lua N.takeChanged,
-- ten times a second) are read and sent in this tick, not at the end of the next pass. A building the running pass has
-- already read goes out with that pass's entry first, in the same line, so a friend never gets an older entry after a
-- newer one. A building never sent yet waits for the pass (it goes whole).
-- (lane 87, cure 3; session l87f) a site whose work moved (the values module's poll): sent in the next fast step with
-- its goods and that work (wq), as a building whose native record changed is
F.workDue = F.workDue or {}
function F.workSeen(a) if type(a) == "number" and F.S and F.S.role == "host" then F.workDue[a] = true end end
local function hostFast(S, clock)
  local N = rawget(C, "snap"); if not (N and N.takeChanged) then return end
  local ch = N.takeChanged()
  if next(F.workDue) ~= nil then ch = ch or {}; for a in pairs(F.workDue) do ch[a] = true end; F.workDue = {}; bump("workFast") end
  if not (ch and F.cfg.fastHost) then return end
  local X = F.idx; if not X then return end
  byAddrOf(X)
  local run
  for _, j in ipairs(F.jobs) do if j.name == "hostPass" and j.st.entries then run = j.st end end
  local st = { entries = {}, seen = {}, clock = clock, n = F.passNo or 0, exact = true }
  local n = 0
  for a in pairs(ch) do
    local e = entryAt(X, a)
    if not e then e = addNew(X, a) end                       -- (lane 64, task 64d) a new building: in the list now, sent now
    if e and not e.dup and (F.sent[e.k] or e.new) and valid(e.b) then
      if run then                                            -- the running pass's entry of this building goes first
        local head1, head2 = e.k .. "|", e.k .. "!|"
        for i = #run.entries, 1, -1 do
          local x = run.entries[i]
          if x:sub(1, #head1) == head1 or x:sub(1, #head2) == head2 then st.entries[#st.entries + 1] = x; table.remove(run.entries, i) end
        end
        -- (lane 89) and its workers and market goods entries (an older list must not leave after this read's newer one)
        if F.on.fastOrder ~= false then
          local head3 = e.k .. "="
          for _, name in ipairs({ "workers", "dist" }) do
            local list = run[name]
            if list then
              for i = #list, 1, -1 do
                if list[i]:sub(1, #head3) == head3 then st[name] = st[name] or {}; table.insert(st[name], 1, list[i]); table.remove(list, i); bump("fastOrder") end
              end
            end
          end
        end
      end
      local ok, err = pcall(hostOne, st, e)
      if not ok then fail("fast " .. e.k, err) end
      -- (round 3) a name this read gave (a rename) is one the running pass has seen: its end must not tell it
      -- "no longer sent" when the pass had read the building under its old name already
      if run and run.seen and st.seen[e.k] then run.seen[e.k] = true end
      n = n + 1; if n >= F.cfg.fastMax then break end
    end
  end
  if st.stale then needIndex(clock, true) end
  if #st.entries > 0 then bump("fastEntries", #st.entries); bump("fastTicks"); sendList("F B ", st.entries, ";") end
  if st.workers and #st.workers > 0 then sendList("F W ", st.workers, ";") end
  if st.dist and #st.dist > 0 then sendList("F D ", st.dist, ";") end
end

local function hostTick(S, clock)
  local cfg = F.cfg
  -- a join or resync: friends drop every line while they load. When it ends, everything is sent complete again.
  if rawget(C, "hold") then F.wasHold = true; return end
  if F.wasHold then F.wasHold = nil; F.keyframe(); log("a join or resync ended: every value is sent again") end
  -- exact mode: say that every building's stock is being sent (again with every keyframe: a friend switches its
  -- native switch on only after it has heard this). A host that never is in exact mode never sends the line.
  local ex = hostExact()
  if ex then
    if F.sentX ~= true or clock - (F.t.x or -1e9) >= cfg.exactEvery then
      if F.sentX ~= true then log("exact mode: the stock of every building is sent (the native switch GOODS can be used)") end
      F.sentX = true; F.t.x = clock; send("F X 1")
    end
  elseif F.sentX == true then F.sentX = false; send("F X 0"); log("exact mode ended on the host") end
  needIndex(clock, false)
  if ex and F.on.pileFast and F.on.stock and F.idx then timed("hostPiles", hostPiles, S, clock) end      -- lane 76
  if F.on.levels and F.idx and clock - (F.t.lv or -1e9) >= 2.0 then F.t.lv = clock; timed("hostLevels", hostLevels, clock) end
  -- (lane 64, round 5) the host's day change: the game's day step has just changed the counts of days (a home's
  -- mourning, its market days). A friend whose own game no longer counts mourning (NOMOURN) shows the host's old
  -- value until the new one arrives, so the rule values of every building are read in a pass that starts now, not
  -- at their next turn (up to 2 s: the pass every second, a building's values at most once a second).
  local okD, dayN = pcall(function() return S.eng:getDaysTotal() end)
  if okD and dayN ~= F.hostDay then
    if F.hostDay ~= nil then F.vNow = clock; F.t.pass = -1e9; bump("dayPush") end
    -- (lane 89) and the families' marks of the new day in this tick (see famNow)
    if F.hostDay ~= nil and F.on.families and F.on.famDayFast ~= false and hostExact() then timed("famDayFast", famNow, S) end
    -- (lane 89) and the whole pass in this tick (see THE DAY PASS)
    if F.hostDay ~= nil and ex and F.on.dayPass ~= false and F.idx and (F.on.stock or F.on.values) then timed("dayPass", dayPass, S, clock) end
    F.hostDay = dayN
  end
  if (F.on.stock or F.on.values) and F.idx and clock - F.t.pass >= (ex and cfg.exactPassEvery or cfg.passEvery) then
    if addJob("hostPass", hostPassJob, {}) then F.t.pass = clock end
  end
  if ex and F.on.stock and F.idx then timed("hostFast", hostFast, S, clock) end                       -- (task 76e)
  if F.on.livestock and clock - F.t.live >= (hostExact() and cfg.exactLiveEvery or cfg.liveEvery) then F.t.live = clock; timed("hostLive", hostLive, S, clock) end
  if F.on.problems ~= false and ex and clock - (F.t.prob or -1e9) >= (cfg.probEvery or 0.25) then F.t.prob = clock; timed("hostProblems", hostProblems, S, clock) end   -- (lane 89)
  if F.on.families and clock - F.t.fam >= (hostExact() and cfg.exactFamEvery or cfg.famEvery) then   -- lane 42: 1 s in exact mode
    local key = clock - (F.t.famKey or -1e9) >= cfg.keyEvery
    if addJob("hostFam", hostFamJob, { key = key }) then F.t.fam = clock; if key then F.t.famKey = clock end end
  end
end

-- ---------------------------------------------------------------- the hold after a local action
-- Every town action this copy sends goes through Coop.town.emitAction(S, action, fields), in the tick (never in a
-- hook). Its fields name the buildings ("type,x,y,z...") and the region (its tag) the player acted on.
function F.noteLocal(act, fields)
  if not F.holds then return end
  local clock = os.clock()
  for f in tostring(fields or ""):gmatch("%S+") do
    local t, x, y = f:match("^(%d+),(%-?%d+%.?%d*),(%-?%d+%.?%d*)")
    if t then F.holds[#F.holds + 1] = { t = tonumber(t), x = tonumber(x) / 10, y = tonumber(y) / 10, at = clock, act = act }
    elseif not f:find(",", 1, true) then F.holdR[f] = clock end
  end
  bump("localActions")
end
local function wrapTown()
  local T = C.town
  if not (T and T.emitAction) or T.emitAction == F.wrapFn then return end
  local orig = T.emitAction
  F.wrapFn = function(S, act, fields)
    local Fc = rawget(_G, "Coop") and _G.Coop.facts
    if Fc and Fc.noteLocal then pcall(Fc.noteLocal, act, fields) end
    return orig(S, act, fields)
  end
  T.emitAction = F.wrapFn
end
-- the local action that holds this building, or nil
local function heldBy(e, clock)
  if not F.on.hold then return nil end
  for _, h in ipairs(F.holds) do
    if clock - h.at < F.cfg.hold and h.t == e.t and math.abs(h.x - e.x) <= 1.5 and math.abs(h.y - e.y) <= 1.5 then return h end
  end
end

-- ---------------------------------------------------------------- friend: the decision and the writes
-- true when a difference d of item id must be corrected now (see "margin" at the top)
local function due(since, id, d, margin, settle, clock, paused)
  if d == 0 then since[id] = nil; return false end
  if paused or math.abs(d) > margin then since[id] = nil; return true end
  local s = since[id]
  if not s then since[id] = clock; return false end
  if clock - s >= settle then since[id] = nil; return true end
  return false
end
-- (lane 64) THE RULE FOR A VALUE THAT THIS COPY'S OWN DAY STEP ALSO CHANGES (a count of days, a family's mark): a
-- difference of ONE is this copy's own day step about to come or just gone, and is written only when it has lasted
-- 3 s; more than one, or a paused copy, at once. Written at once (exact mode), the host's new value could land here
-- ahead of this copy's own day step, which then worked on it and went a day further (game run v5e; desk test
-- lanes/lane_s21_64/probes/offline_facts_day_test.lua).
function F.dayRule(since, id, d, clock, paused) return due(since, id, d, 1, 3.0, clock, paused) end
F.famDay = F.famDay or {}
-- what this copy's value was when a new host value arrived: the difference a player would have seen
local function seen(kind, d, margin)
  bump(kind .. "_in")
  if d ~= 0 then bump(kind .. "_inDiff"); bump(kind .. "_inSum", math.abs(d)) end
  if math.abs(d) > margin then bump(kind .. "_inOver") end
  if math.abs(d) > (F.stats[kind .. "_inMax"] or 0) then F.stats[kind .. "_inMax"] = math.abs(d) end
end
-- a correction that undoes the one before on the same item within 20 s is what a player sees as flicker
local function flip(id, d, clock)
  local L = F.last[id]
  if L and clock - L.t < 20.0 and (L.d > 0) ~= (d > 0) then bump("flips"); if clock - L.t < 3.0 then bump("flipsFast") end end
  F.last[id] = { t = clock, d = d }
end

-- exact mode: every amount of this building as the host has it, now. No margin, no settle time, no hold: with the
-- native switch on nothing but these writes changes the building, so there is nothing to wait for.
-- (lane 89, round 17, item 4) the host's storage counters, written here when this copy's goods are the host's (no write of
-- goods waits for this building) and its own counters differ (the game's recount at a write of goods gives the sum, the
-- host's counter can be behind it). At a new line and, once a difference was written, on every pass: this copy's game
-- can recount again. Only plain whole numbers of the three properties; read back.
local function countersMine(b) local ok, g, l, p = pcall(function() return b.numStoredGeneric, b.numStoredLarge, b.numStoredPantry end); if ok and type(g) == "number" and type(l) == "number" and type(p) == "number" then return string.format("%d.%d.%d", g, l, p) end end
local function countersFix(k, H, e)
  if not (H.ncN or H.ncForced) then return end
  local b = e.b
  if not valid(b) then return end
  local cur = countersMine(b)
  if not cur then return end
  if cur == H.nc then H.ncN = nil; return end
  local g, l, p = H.nc:match("^(%-?%d+)%.(%-?%d+)%.(%-?%d+)$")
  if not g then H.ncN = nil; return end
  local ok = pcall(function() b.numStoredGeneric = tonumber(g); b.numStoredLarge = tonumber(l); b.numStoredPantry = tonumber(p) end)
  local now = ok and countersMine(b) or nil
  bump("cntWrite")
  if now == H.nc then
    H.ncForced = true
    if not F.cntSaid then F.cntSaid = 0 end
    F.cntSaid = F.cntSaid + 1
    if F.cntSaid <= 20 then log("%s: the storage counters are the host's now (%s; here they were %s)", k, H.nc, cur) end
  else
    bump("cntErr")
    if not F.cntErrSaid then F.cntErrSaid = true; log("the storage counters of %s could not be written (%s, here %s, after %s)", k, H.nc, tostring(cur), tostring(now)) end
    H.ncN = nil; H.ncForced = nil                            -- a try per new line; no endless tries
  end
end
local function evalExact(st, k, H, e)
  if not H.full then return end                            -- the host's complete building has not arrived yet
  local inv = invOf(e.b)
  local ops0 = #st.ops
  for g, want in pairs(H.g) do
    local d = want - (inv[g] or 0)
    if H.new[g] then H.new[g] = nil; seen("stock", d, 0) end
    if d ~= 0 then st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = want, d = d, exact = true } end
  end
  for g, have in pairs(inv) do
    if H.g[g] == nil then st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = 0, d = -have, exact = true } end
  end
  if H.nc and F.on.counters ~= false and not e.dump then
    if #st.ops == ops0 then countersFix(k, H, e)
    elseif H.ncN then F.dirty[k] = true end                  -- goods are being written: the counters after them, in the next look
  end
end

evalExactF = evalExact
-- lane 42: a rival's site or upgrade (not finished, or being upgraded): only his own settings (the rival rules: build
-- priority, fuel setting), as the host has them, at once, as plain values (the construction panel's own priority
-- arrows write buildPriority the same way, coop_town.lua PRIO). Only a building that is still in this copy's building
-- list (byKey found it there), still that building (same) and still in a region is touched: a demolished building
-- stays a valid object for a while on a friend, without a region (the crash of 2026-11-13).
-- lane 71: a site the sites module paused itself on this copy (its fallback without the native switch: coop_sites.lua
-- B.mine) keeps its pause: the sleep rule must not undo it
local function sitesPaused(k) local B = rawget(C, "sites"); return B ~= nil and type(B.mine) == "table" and B.mine[k] ~= nil end
local function rivalSiteRules(st, k, H, e)
  if not (F.on.values and next(H.v) ~= nil and same(e)) then return end
  local b = e.b
  local okR, inGame = pcall(function() return valid(b.Region) end)
  if not (okR and inGame) then return end
  local paused = sitesPaused(k)
  for code, want in pairs(H.v) do
    local R = RULE[code]
    if R and R.rival and R.on ~= false and not (paused and R.set == "sleep") then
      local cur = b[R.p]; if R.k == "b" then cur = cur and 1 or 0 end      -- (lane 71: a switch rule, sleep, on a site too)
      if type(cur) == "number" and cur ~= want then
        local ok = pcall(setRule, b, R, want)
        local back = b[R.p]; if R.k == "b" then back = back and 1 or 0 end
        if ok and back == want then bump("valFix"); bump("fix_" .. code .. "_site") else bump("err") end
      end
    end
  end
end

local function evalBuilding(st, k)
  local H = F.host.b[k]; if not H or H.storage then return end
  local e = byKey(k)
  if not e then
    bump("noBuilding"); st.miss = true
    -- (lane 87, round 6) the fast path keeps a host's line whose building is not here yet: tried in every tick
    if st.quick and F.on.keyWait ~= false and F.keyWait and not F.keyWait[k] then F.keyWait[k] = st.clock; bump("keyWaitArmed") end
    return
  end
  if F.keyWait and F.keyWait[k] then
    local w = st.clock - F.keyWait[k]; F.keyWait[k] = nil; bump("keyWaitFound")
    F.keyWaitSaid = (F.keyWaitSaid or 0) + 1
    if F.keyWaitSaid <= 20 then log("the host's line for %s waited %.2f s for its building here: written now", k, w) end
  end
  local b = e.b
  -- (lane 87) the host's entry said "finished now" (cn=1) and carries the goods after the finish: this copy's site is
  -- finished first (the sites module's own finish; it takes the building from the game's list itself). A site that is
  -- newer here than the sites module's last look waits up to 2 s for that look, its goods unwritten.
  if st.exact and H.cnT and F.on.bar then
    local Bs = rawget(C, "sites")
    local okF, r = false, nil
    if Bs and Bs.finishNow then okF, r = pcall(Bs.finishNow, k) end
    if okF and r == "new here" and os.clock() - H.cnT < 2.0 then bump("siteWaits"); F.dirty[k] = true; return end
    H.cnT = nil
    if okF and r == "finished" then bump("siteFinished")
    elseif okF and r == "not a site now" then bump("siteAlready")
    else
      bump("siteNotFinished")
      if not F.siteSaid then F.siteSaid = true; log("site %s is finished on the host (its stock line said so) and could not be finished here first (%s): its goods are written; the sites module's word finishes it", k, tostring(r)) end
    end
  end
  if st.exact then evalExact(st, k, H, e) end              -- stock of every building, sites and piles too; below: the rule values
  if e.dump then return end
  local clock, paused = st.clock, st.paused
  -- finished and not burning: read on every 4th pass here, and again right before anything is written
  -- (lane 89, after l89d) and when the host's line is new: a state read up to 4 passes ago (finished, or not) kept a
  -- rival house's new values unwritten while it was being upgraded here (l89d day 374: 3@9586,6776's refueled 1 and
  -- refuelDay 11, sent 0.4-0.7 s after the host's change, written here 3.4-3.6 s after the line came)
  if e.live == nil or paused or st.n % 4 == 0 or (H.fresh and F.on.upgFresh ~= false) then
    local was = e.live; e.live = liveNow(e)
    if was == true and e.live == false and H.fresh and F.on.upgFresh ~= false and not (paused or st.n % 4 == 0) then bump("upgRefresh") end   -- (lane 89) seen at work
  end
  e.upg = nil
  if not e.live then
    if e.rival and st.exact then rivalSiteRules(st, k, H, e) end         -- lane 42: a rival's site or upgrade: his own settings
    if not (st.exact and upgNow(e)) then                                  -- lane 42: a house being upgraded: its house values below
      -- (lane 89) said once per building: the host's new house values wait, this copy's building is neither finished
      -- nor being upgraded (the host sends them only for one that is)
      if H.fresh and e.res and F.on.values and F.on.upgFresh ~= false and next(H.v) ~= nil then
        F.waitSaid = F.waitSaid or {}
        if not F.waitSaid[k] then
          F.waitSaid[k] = true
          local okS, c1, u1 = pcall(function() return e.b:IsConstructed(), e.b.isBeingUpgraded end)
          log("the host's values of %s wait: here neither finished nor being upgraded (IsConstructed %s, isBeingUpgraded %s)", k, tostring(okS and c1), tostring(okS and u1))
        end
      end
      return
    end
    e.upg = true
  end
  local h = heldBy(e, clock)
  if h then
    bump("held")
    if F.heldSaid[k] ~= h.at then
      F.heldSaid[k] = h.at
      log("held %s: the local player's %s was %.2f s ago; the host's values (%.2f s old) wait", k, tostring(h.act), clock - h.at, clock - (H.t or clock))
    end
    return
  end
  -- A building where nothing differed on 6 looks in a row and nothing new came from the host is looked at only
  -- every 4th pass (reading is what costs), until something differs again; never while paused.
  local fresh = H.fresh; H.fresh = nil
  if not fresh and not paused and not st.quick and H.quiet >= 6 and (st.n + H.phase) % 4 ~= 0 then bump("skipped"); return end
  local differs = false
  if F.on.stock and not st.exact and not e.store and not e.rival and not e.camp and H.full then   -- (camp: lane 42)
    local inv = invOf(b)
    for g, want in pairs(H.g) do
      local d = want - (inv[g] or 0)
      local margin = math.max(F.cfg.stockMargin, math.floor(want * F.cfg.stockPct))
      if d ~= 0 then differs = true end
      if H.new[g] then H.new[g] = nil; seen("stock", d, margin) end
      if due(H.since, g, d, margin, F.cfg.settle, clock, paused) then st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = want, d = d } end
    end
    for g, have in pairs(inv) do
      if H.g[g] == nil then
        differs = true
        if due(H.since, g, -have, F.cfg.stockMargin, F.cfg.settle, clock, paused) then st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = 0, d = -have } end
      end
    end
  end
  -- the rule values: when the host sent new ones, while one waits out its settle time, every 3rd pass, and paused
  if F.on.values and next(H.v) ~= nil and (fresh or paused or next(H.sinceV) ~= nil or st.n % 3 == 0) then
    for code, want in pairs(H.v) do
      local R = RULE[code]
      if R and R.on ~= false and not (R.set == "sleep" and sitesPaused(k)) then
        local cur = b[R.p]; if R.k == "b" then cur = cur and 1 or 0 end
        if type(cur) == "number" then
          local d = want - cur
          if d ~= 0 then differs = true end
          if H.new[code] then H.new[code] = nil; seen("val", d, R.margin) end
          -- lane 42: in exact mode the host's value is written at once (no margin, no settle time)
          local mg, stl = R.margin, R.settle; if st.exact and not R.daily then mg, stl = 0, 0.0 end
          -- (lane 64, round 5) mourning days this copy's game no longer counts itself (NOMOURN): the host's value at
          -- once, in exact mode or not; no day of this copy's own can come between
          local hostOnly = code == "mp" and F.ownMourning ~= nil and not F.ownMourning()
          if hostOnly then mg, stl = 0, 0.0 end
          -- counted once per value the host sent: its lower value came before this copy's own day change (the case
          -- that ran a day ahead), or its higher one after it (harmless)
          if st.exact and R.daily and not hostOnly and d ~= 0 and math.abs(d) <= mg and H.sinceV[code] == nil then bump(d < 0 and "val_dayHeldLower" or "val_dayHeldHigher") end
          if due(H.sinceV, code, d, mg, stl, clock, paused) then
            -- (lane 42: a house being upgraded gets its house values too; a rival's own settings then go by rivalSiteRules)
            e.live = liveNow(e)
            -- (lane 89, after l89d) a building whose state was read as finished at the top and is being upgraded now:
            -- the upgrade's house values too (e.upg was set only from the state read at the top)
            local up = e.upg or (F.on.upgFresh ~= false and st.exact and not e.live and upgNow(e)) or nil
            if up and not e.upg then bump("upgFreshNow") end                -- (lane 89) seen at work: the minute line
            local can = e.live or (up and not R.rival and upgNow(e))
            if not can and not up then
              -- (lane 89) said once per building: the host's new value waits, this copy's building is neither finished
              -- nor being upgraded (the host sends house values only for one that is)
              if F.on.upgFresh ~= false and code ~= nil and not R.rival then
                F.waitSaid = F.waitSaid or {}
                if not F.waitSaid[k] then
                  F.waitSaid[k] = true
                  local okS, c1, u1 = pcall(function() return e.b:IsConstructed(), e.b.isBeingUpgraded end)
                  log("the host's values of %s wait: here neither finished nor being upgraded (IsConstructed %s, isBeingUpgraded %s)", k, tostring(okS and c1), tostring(okS and u1))
                end
              end
              return
            end
            if can then
            if F.waitSaid then F.waitSaid[k] = nil end
            setRule(b, R, want)                                  -- (lane 42: activeOxen through the game's own function)
            if F.cfg.burnTrace and code == "rf" and F.bt then F.bt[k] = want; log("trace RF ours %s %d -> %d", k, cur, want) end   -- (lane 83, test only)
            local back = b[R.p]; if R.k == "b" then back = back and 1 or 0 end
            if back ~= want and R.set then bump("setShort_" .. code)   -- lane 42: the game kept fewer (no free ox): looked at again next pass
            elseif back ~= want then R.on = false; bump("err"); log("rule %s switched off: the write did not stick (%s, wanted %s)", R.p, tostring(back), tostring(want))
            else bump("valFix"); bump("fix_" .. code); flip(k .. ":" .. code, d, clock); if F.cfg.verbose then log("value %s %s %s -> %s", k, R.p, tostring(cur), tostring(want)) end end
            end
          end
        end
      end
    end
  end
  if differs then H.quiet = 0 else H.quiet = H.quiet + 1 end
end

-- storage buildings: only the goods the region rule does not cover, from the world module's store of the host's values
local function evalStorage(st)
  local W = C.world; local X = F.idx
  if not (F.on.storeExtra and W and W.fr and W.fr.bld and X) then return end
  local trade = tradeable(F.S)
  for k, E in pairs(W.fr.bld) do
    local e = X.map[k]
    if e and e.store and not e.dup and not e.dump and E.full and partnerOk(e) and not heldBy(e, st.clock) then
      local H = F.host.b[k]; if not H then H = { g = {}, v = {}, since = {}, sinceV = {}, new = {}, storage = true }; F.host.b[k] = H end
      local inv = invOf(e.b)
      for g, want in pairs(E.g) do
        if not trade[g] and due(H.since, g, want - (inv[g] or 0), F.cfg.stockMargin, F.cfg.settle, st.clock, st.paused) then
          st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = want, d = want - (inv[g] or 0), plain = true }
        end
      end
      for g, have in pairs(inv) do
        if not trade[g] and E.g[g] == nil and due(H.since, g, -have, F.cfg.stockMargin, F.cfg.settle, st.clock, st.paused) then
          st.ops[#st.ops + 1] = { e = e, k = k, g = g, want = 0, d = -have, plain = true }
        end
      end
    end
  end
end

put = function(b, g, d) b:addToInventory({ Type = g, amt = d }) end

-- one correction. The difference is read again (ticks have passed since it was planned).
local function doOp(op, clock)
  local e = op.e
  if not same(e) then bump("stale"); return end
  local b = e.b
  if op.exact then                                          -- exact mode: the amount itself, with the game's own addToInventory
    -- (task 76e) the host's amount as it stands now: a newer line may have come since this write was planned
    local H = F.host.b[op.k]; if H and H.full and H.g then op.want = H.g[op.g] or 0 end
    local have = stockOf(b, op.g); local d = op.want - have
    if d == 0 then return end
    put(b, op.g, d)
    F.wrote = F.wrote or {}; F.wrote[op.k] = true              -- (lane 87, round 3: G1) its goods read after this building's writes
    bump("exactFix"); bump("exactUnits", math.abs(d)); bump("stockFix"); bump("stockUnits", math.abs(d))
    local now = stockOf(b, op.g)
    if now ~= op.want then
      local id = op.k .. ":" .. op.g
      bump("stockRefused")
      if not F.refused[id] then F.refused[id] = true; log("exact stock %s good %d: asked %+d, went from %d to %d (host %d)", op.k, op.g, d, have, now, op.want) end
    end
    if F.cfg.verbose then log("exact stock %s good %d %+d (host %d)", op.k, op.g, d, op.want) end
    return
  end
  if not op.plain then e.live = liveNow(e); if not e.live then return end end
  local have = stockOf(b, op.g); local d = op.want - have
  if d == 0 then return end
  local moved = 0
  if op.plain or not tradeable(F.S)[op.g] then
    put(b, op.g, d); moved = d
  else
    local P = F.idx.store[e.reg]
    if not P or #P == 0 then bump("noStorage"); return end
    if d < 0 then
      -- too many here: to the storage building of the region that already holds most of this good
      local best, bestN
      for _, p in ipairs(P) do
        if partnerOk(p) then local n = stockOf(p.b, op.g); if not best or n > bestN then best, bestN = p, n end end
      end
      if not best then bump("noStorage"); return end
      put(b, op.g, d); put(best.b, op.g, -d); moved = d
    else
      local left = d
      for _, p in ipairs(P) do
        if left <= 0 then break end
        if partnerOk(p) then
          local n = stockOf(p.b, op.g)
          if n > 0 then local take = math.min(n, left); put(p.b, op.g, -take); put(b, op.g, take); left = left - take end
        end
      end
      moved = d - left
      if left > 0 then bump("stockWait", left) end      -- storage has none: the region rule grants what the region lacks
    end
  end
  if moved ~= 0 then
    bump("stockFix"); bump("stockUnits", math.abs(moved)); if math.abs(moved) <= 2 then bump("stockSmall") end
    bump("fixT_" .. e.t)
    flip(op.k .. ":" .. op.g, moved, clock)
    local now = stockOf(b, op.g)
    if now ~= have + moved then
      local id = op.k .. ":" .. op.g
      bump("stockRefused")
      if not F.refused[id] then F.refused[id] = true; log("stock %s good %d: asked %+d, went from %d to %d", op.k, op.g, moved, have, now) end
    end
    if F.cfg.verbose then log("stock %s good %d %+d (host %d)", op.k, op.g, moved, op.want) end
  end
end

doOpF = doOp
-- (lane 87, round 3: G1, report 31 B) the buildings this copy has just written: the scene module reads their goods now
-- (the game redraws a building's goods in the write itself; g87a: 166 of a friend's 168 own redraws), so its own
-- actors standing for the host's pieces are put right in the same frame (k: one building; nil: every one written)
local function goodsHint(k)
  local w = F.wrote; if not w then return end
  local Qs = rawget(C, "scene"); local fn = Qs and Qs.goodsNow
  local function one(key) w[key] = nil; if fn then pcall(fn, key) end end
  if k then if w[k] then one(k) end else for key in pairs(w) do one(key) end end
end
goodsHintF = goodsHint
-- st.quick: only the buildings the host has just sent new values for (a large difference is then corrected within a
-- fraction of a second); everything else is the business of the full pass
-- (lane 87, cure 3) the work fraction (wq) of the host's latest entry for this building, held now: called in the tick
-- that entry's goods are written (friendFast, the pass's step of that building), and for an entry without goods to
-- write at the end of the pass. The values module finds the building itself (its own rule for a site of this tick).
local function wqHold(k)
  local H = F.host.b[k]
  if not (H and H.wqNew) then return end
  H.wqNew = nil
  local Vv = rawget(C, "values")
  if H.v and type(H.v.wq) == "number" and Vv and Vv.factsHold and F.on.bar then
    local ok, r = pcall(Vv.factsHold, k, H.v.wq)
    if ok and r then bump("wqHeld") elseif not ok then bump("wqErr") end
  end
end
local function friendPassJob(st)
  if not st.keys then
    st.keys = {}
    if st.quick then
      for k in pairs(F.dirty) do st.keys[#st.keys + 1] = k end
      st.n = 1                                               -- (not a multiple of 3 or 4: a quick pass reads nothing it need not)
    else
      for k, H in pairs(F.host.b) do if not H.storage then st.keys[#st.keys + 1] = k end end
      F.passNo = (F.passNo or 0) + 1; st.n = F.passNo
    end
    F.dirty = {}
    st.i = 0; st.ops = {}; st.clock = os.clock(); st.paused = A.isPaused() and true or false
    st.exact = F.exact == true
    return false
  end
  if not st.plan then
    st.i = st.i + 1
    local k = st.keys[st.i]
    if k then
      local ok, err = pcall(evalBuilding, st, k)
      if not ok then fail("apply " .. k, err) end
      return false
    end
    -- (exact mode: storage buildings come complete from the host like every other building; nothing to do here)
    if not st.exact and not st.quick and (st.paused or st.n % 3 == 0) then local ok, err = pcall(evalStorage, st); if not ok then fail("storage", err) end end
    -- what is too much goes to storage first, so that what is short can come out of storage in the same pass
    -- (lane 76) exact mode: by building, so that all goods of one building are written in one step (see below)
    if st.exact then table.sort(st.ops, function(a, b) if a.k ~= b.k then return a.k < b.k end; if a.g ~= b.g then return a.g < b.g end; return a.d < b.d end)
    else table.sort(st.ops, function(a, b) return a.d < b.d end) end
    st.plan = true; st.j = 0
    if st.miss then needIndex(st.clock, true) end
    return false
  end
  st.j = st.j + 1
  local op = st.ops[st.j]
  if not op then
    for _, k in ipairs(st.keys or {}) do wqHold(k) end        -- (lane 87, cure 3) entries without goods to write
    bump(st.quick and "quickPasses" or "passes"); return true
  end
  local ok, err = pcall(doOp, op, st.clock)
  if not ok then fail("write " .. op.k .. " good " .. op.g, err) end
  -- (lane 76) exact mode: every good of this building in the same tick. One good a tick showed a state the host
  -- never had between two ticks (two goods changed in one pass of the host: one written, the other not yet).
  if op.exact then
    local nx = st.ops[st.j + 1]
    while nx and nx.exact and nx.e == op.e do
      st.j = st.j + 1
      local ok2, err2 = pcall(doOp, nx, st.clock)
      if not ok2 then fail("write " .. nx.k .. " good " .. nx.g, err2) end
      nx = st.ops[st.j + 1]
    end
    proofNote(op.e.b)                                       -- (timing proof: this copy's row, dated at the write)
    wqHold(op.k)                                            -- (lane 87, cure 3) its work in the same tick
    goodsHint(op.k)                                         -- (lane 87, round 3: G1) its goods read by the scene module now
  end
  return false
end

-- ---------------------------------------------------------------- friend: exact mode (the native switch GOODS)
-- Every building of the lord is registered with the DLL once per world by a write of amount 0 through the game's own
-- addToInventory: the DLL remembers the building as it is at that moment and from then on puts the game's own
-- changes back. (The DLL also takes in a building of the lord by itself the first time the game changes it; the
-- registration here comes before any change.) A building per step.
local function regJob(st)
  local X = F.idx; if not X or not F.exact then return true end
  if not st.list then st.list = X.list; st.i = 0; st.n = 0; return false end
  st.i = st.i + 1
  local e = st.list[st.i]
  if not e then
    if st.n > 0 then bump("registered", st.n); log("exact mode: %d building(s) registered with the native switch", st.n) end
    return true
  end
  if valid(e.b) then
    local a = addr(e.b)
    if a and not regdNow(a, e) then
      local ok, err = pcall(put, e.b, 16, 0)
      if ok then F.regd[a] = e.nm or true; st.n = st.n + 1 else fail("register " .. e.k, err) end
    end
  end
  return false
end
-- the host's entry for a building of this copy (its name, or a neighbour within 10 cm: a rounding edge)
local function hostHas(e)
  if F.host.b[e.k] then return true end
  for dx = -1, 1 do for dy = -1, 1 do
    if F.host.b[string.format("%d@%d,%d", e.t, e.x + dx, e.y + dy)] then return true end
  end end
  return false
end
-- Piles (what a demolished building leaves, type 88). With the switch on a pile never empties by itself here, so it
-- must go when the host's is gone: when the host says "no longer sent" for it, and when the host has not named it
-- for cfg.pileWait seconds although its lines arrive. It is emptied and removed by the game's own routines (native).
local function pilesStep(S, clock)
  local X = F.idx; if not X then return end
  local P = patch(); if not (P and P.pilegone) then return end
  for _, e in ipairs(X.list) do
    if e.dump and not e.dup and valid(e.b) and same(e) then
      local seenAt = F.dumpSeen[e.k]; if not seenAt then seenAt = clock; F.dumpSeen[e.k] = clock end
      local why
      if F.pileGone[e.k] then why = "the host's pile is gone"
      elseif not hostHas(e) and clock - seenAt >= F.cfg.pileWait and clock - (F.exactAt or clock) >= F.cfg.pileWait and clock - (F.t.lineIn or -1e9) < 3.0 then
        why = string.format("the host has not named it for %.0f s", clock - seenAt)
      end
      if why then
        local ga = addr(e.b)
        local ok, msg = P.pilegone(e.b)
        F.pileGone[e.k] = nil; F.dumpSeen[e.k] = nil
        if ga and F.regd then F.regd[ga] = nil end               -- (task 64e) its mark goes with it (its memory can hold the next pile)
        bump(ok and "pilesGone" or "pilesFailed")
        if ok then proofGone(e.k) end
        log("exact mode: pile %s removed here (%s): %s", e.k, why, tostring(msg))
        needIndex(clock, true)
      end
    end
  end
  for k, t in pairs(F.pileGone) do if clock - t > 60.0 then F.pileGone[k] = nil end end
end

-- ---------------------------------------------------------------- friend: livestock
-- An animal the host has and this copy lacks is made with the engine's own SpawnLivestock beside one of its kind
-- (measured: the region's count rises at once; an ox gets a home by itself, a chicken stays without one). One too
-- many is removed with the engine's own destroyUnit (measured: the count falls, no dead entry stays in any
-- building's animal list): first an animal this module made, else one of that kind that no workplace, no pasture
-- and no task holds. One animal per kind per cfg.liveSettle, and only when the difference has lasted that long.
local function animals(S, r, role)
  local t = {}; local ra = addr(r); local arr = S.eng.unitArr
  for i = 1, #arr do
    local u = un(arr[i])
    if valid(u) then
      local ok, hit = pcall(function() return u.currentUnitRole == role and addr(u.currentRegion) == ra and not u.dead end)
      if ok and hit then t[#t + 1] = u end
    end
  end
  return t
end
-- (lane 64, the oxen of lane 82's l82r) WHICH ANIMAL THIS COPY LOST. An animal of a town has a name of its own, the
-- same on both copies for the animals of the save (sitting l64ox1: Wilhelm, Eberhart, Hanns, Clas on both); a
-- stand-in made here gets a new one. When this copy's own game takes an animal out before the host's does (l82r: 4.4 s
-- before, at its own day change), the stand-in made for that count carries the name of the animal that went here
-- (its town's names of that kind at the last look with the count equal to the host's, against the names now). When
-- the host's word of that animal comes (E AG, E AD), the events module takes out that stand-in, wherever the game
-- has housed it, not an animal of the host's (l82r took the farm's ox, l64ox1 another ox of the same stable).
local function liveNamesOf(r, role)
  local t = {}
  pcall(function()
    local res = r.residents; local m = #res
    for i = 1, m do
      local u = un(res[i])
      if valid(u) and not u.dead and u.currentUnitRole == role then
        local okN, nm = pcall(function() return u.DisplayName:ToString() end)
        if okN and type(nm) == "string" and nm ~= "" then t[nm] = (t[nm] or 0) + 1 end
      end
    end
  end)
  return t
end
local function liveLost(r, k, role)
  local id = k .. ":" .. role
  local before = F.liveNames and F.liveNames[id]; if not before then return nil end
  local now = liveNamesOf(r, role)
  F.liveClaim = F.liveClaim or {}; F.liveClaim[id] = F.liveClaim[id] or {}
  local claim = F.liveClaim[id]
  local names = {}; for nm in pairs(before) do names[#names + 1] = nm end
  table.sort(names)
  for _, nm in ipairs(names) do
    if (before[nm] or 0) - (now[nm] or 0) - (claim[nm] or 0) > 0 then claim[nm] = (claim[nm] or 0) + 1; return nm end
  end
  return nil
end
-- (lane 64, the lead's call of 2026-11-21: THE REPAIR RULE; design_repair.txt, sittings l64rp1 and l64rp2) a town's
-- buildings that hold animals, here and on the host: { e = index entry, H = host's, a = animals by kind, o = oxen by
-- kind }, of the town <r> only
local function townLists(S, r)
  local out = {}
  local ra = addr(r); if not (F.idx and ra) then return out end
  for _, e in ipairs(F.idx.list) do
    local H = F.host.b[e.k]
    if H and valid(e.b) then
      local a, o = kindsOf(e.b, "animals"), kindsOf(e.b, "oxen")
      if H.akK or H.okK or H.sc or next(a) ~= nil or next(o) ~= nil then
        local okR, br = pcall(function() return e.b:getRegion() end)
        if okR and valid(br) and addr(br) == ra then out[#out + 1] = { e = e, H = H, a = a, o = o } end
      end
    end
  end
  return out
end
local function finished(b) local ok, v = pcall(function() return b:IsConstructed() end); return ok and v == true end
-- a building of town <r> that holds fewer animals of <role> here than on the host (and some there), finished
local function shortHome(list, role)
  F.repBad = F.repBad or {}; F.repT = F.repT or {}
  for _, x in ipairs(list) do
    local want = x.H.akK and x.H.akK[role] or 0
    if want > (x.a[role] or 0) and finished(x.e.b) and not F.repBad[x.e.k .. ":" .. role] then return x end
  end
end
-- the building's own spawnAnimal: the new animal must stand in its animals list at once, else it is taken out again
local function spawnIn(S, b, role)
  local okS, u = pcall(function() return b:spawnAnimal(role) end)
  if not (okS and valid(u)) then return nil, "spawnAnimal gave " .. tostring(u) end
  local a = addr(u); local inList = false
  pcall(function() local l = b.animals; local m = #l; for j = 1, m do local v = un(l[j]); if valid(v) and addr(v) == a then inList = true end end end)
  if not inList then pcall(function() S.eng:destroyUnit(u) end); return nil, "the new animal was not in the building's animals list" end
  return u
end
local function heldByMerchant(u)
  local Mm = rawget(C, "merch"); if not (Mm and Mm.animalHeld) then return false end
  local ok, v = pcall(Mm.animalHeld, addr(u)); return ok and v == true
end
local function repairSay(key, fmt, ...) if not F.repSaid[key] then F.repSaid[key] = true; log(fmt, ...) end end
local function repairCount(k, clock)
  local t = F.repN[k] or {}; F.repN[k] = t
  local n = 0; for i = #t, 1, -1 do if clock - t[i] < 60.0 then n = n + 1 else table.remove(t, i) end end
  return n
end
-- (lane 64, the lead's call on rel-0.2.8-int18; sittings l64at1, l64at3, l64at4) A BUILDING'S ANIMAL SPACE CACHE IS THE
-- HOST'S. The game keeps its own count of the animals a stable (a livestock trading post, a pasture) houses: +1 when
-- its own housing puts one in, -1 when it takes one out. The engine's destroyUnit leaves it as it was and a building's
-- spawnAnimal adds one, so this copy's makes and take-outs pushed a stable's count to 4, 6 and 8 against the host's 2,
-- and the game's next fill then housed every new worker in that stable (l64at4: the friend moved both into it, the
-- host none; l64at3, the host's cache written: the same as the host). Written 0.6 s after a host line that came after
-- this copy's own cache last changed, else 2 s after the difference began (this copy's game or player may change it
-- before the host's next line: not written against that), at once (force) before this copy's own
-- fill and right after this copy's own make or take-out. A host building whose lines had no sc= has 0.0.0.0, once a
-- whole line of it came (a line of changes only, as the first after a join or a load, says nothing of an unchanged one).
local function cacheFix(S, x, clock, force)
  if F.on.repairNames == false then return end
  local h = (x.H and x.H.sc) or (x.H and x.H.full and ZERO4) or nil
  if not h then return end
  local here = cacheOf(x.e.b); if not here then return end
  local id = x.e.k .. ":sc"
  -- when this copy's own cache last changed (its game, its player, its own make: not this function's write)
  local hk = table.concat(here, "/"); local own = F.repSince[id .. ":own"]
  if not own or own.v ~= hk then own = { v = hk, t = clock }; F.repSince[id .. ":own"] = own end
  if here[1] == h[1] and here[2] == h[2] and here[3] == h[3] and here[4] == h[4] then F.repSince[id] = nil; return end
  F.repSince[id] = F.repSince[id] or clock
  -- (l64pin30: the friend's player's demolish re-housed an animal here first; 0.6 s later the host's last value, 1/2,
  -- was written over this copy's right 2/2, and 2/2 back 1.1 s later when the host's new line came: the host's pass is
  -- 1 s) the host's value is taken 0.6 s (as before) after a host line that came after this copy's own last change, else after 2 s
  -- (a host whose cache did not change sends no new line)
  local waited = clock - F.repSince[id]
  local fresh = x.H and x.H.scT and x.H.scT >= own.t
  if not force and not ((fresh and waited >= (F.cfg.cacheWaitFresh or 0.6)) or waited >= (F.cfg.cacheWait or 2.0)) then return end
  local okW = pcall(function() local sc = x.e.b.animalSpaceCache; for i, f in ipairs(SCF) do sc[f] = h[i] end end)
  local now = cacheOf(x.e.b)
  if now then F.repSince[id .. ":own"] = { v = table.concat(now, "/"), t = own.t } end      -- (this write is not this copy's own change)
  local done = okW and now ~= nil and now[1] == h[1] and now[2] == h[2] and now[3] == h[3] and now[4] == h[4]
  F.repSince[id] = nil
  bump(done and "repairCache" or "repairCacheFailed")
  if repairCount(id, clock) < 3 then
    table.insert(F.repN[id], clock)
    log("repair: %s: its animal space cache %s here, %s on the host: %s%s", x.e.k, table.concat(here, "/"), table.concat(h, "/"), done and "written" or "NOT written", force and " (at once: this copy's own fill, make or take-out)" or "")
  end
end
-- every building of town <r> in the lists of the repair, at once (after this copy's own make or take-out there)
local function cacheNowTown(S, r, clock)
  if F.on.repairNames == false or F.on.repair == false or F.exact ~= true or not valid(r) then return end
  F.repSince = F.repSince or {}; F.repN = F.repN or {}
  for _, x in ipairs(townLists(S, r)) do cacheFix(S, x, clock, true) end
end
-- (lane 64, the lead's call on rel-0.2.8-int18: per animal, by name; design_repair.txt, sittings l64at2 to l64rr5)
-- PER ANIMAL, BY NAME FIRST. A building is gone through when its living entries hold the same kinds in the same order
-- as the host's lists (else the count steps first), its town and kind are quiet, and a difference was seen 0.5 s:
--   1. a work slot whose occupant has another name than the host's: this copy's animal of the host's name comes into
--      it (two work slots trade, each one's animalAssignedTo following; a free one is put in and the one it replaces
--      let go); only when this copy has no animal of that name, outside a slot of that name, does the occupant take
--      the name. (l64rr5, the first form, which renamed: after a fill that differed both workers were renamed, and the
--      name Hanns went from the ox 1.3 m from the host's Hanns to one 114 m off. Each ox lives the life of the host's
--      animal of its slot (the jobs module pairs by slot), so an ox that carries a name has stood near that name's
--      host animal until the fill: the slot comes to it. A name with no ox here (l64at3: the friend's Wilhelm was
--      gone) goes to the slot's occupant, which is the one near the host's animal of that slot.)
--   2. a home slot whose host animal works (its camp and slot are in the host's entry): the unit that holds that work
--      slot here must hold this home slot; if another unit does, the two home slots trade in one call, each unit's
--      own Home following its new list (l64at1: a trade of the lists alone left Home behind, and the game's next
--      re-housing put the ox into its stable a second time; l64at5: with Home following, nothing of the kind);
--   3. any other home slot (its host animal has no work): this copy's free animal of the host's name, outside a home
--      slot of that name, trades home slots with the occupant (Home following); with none, the occupant (with no work
--      here either) takes the name.
-- Nothing is made or taken out here. A unit renamed loses the lost name of its stand-in record, and a stand-in record
-- lost for the name given is cleared (that name has its animal here now): the events module's gone rule would take the
-- stand-in for the animal of that name.
local function nameDue(id, differs, clock)
  if not differs then F.repSince[id] = nil; return false end
  F.repSince[id] = F.repSince[id] or clock
  if clock - F.repSince[id] < (F.cfg.repairWait or 0.5) then return false end
  F.repSince[id] = nil
  return true
end
local function nameGive(R, u, nm, where, clock)
  local was = unitName(u)
  if pcall(function() u.DisplayName = nm end) then
    local a = addr(u)
    -- (the unit stands no more for its record's lost name; and a record lost for this name has found its animal)
    for i = 1, #F.made do local m = F.made[i]; if m and m.lost and valid(m.u) then local same = addr(m.u) == a; if (same and m.lost ~= nm) or (not same and m.lost == nm) then m.lost = nil end end end
    -- (the names the lost-name rule keeps for this town and kind: the old name is not "gone here", the new one is here;
    -- l64rr10: after 'Cuntz' took the host's name 'Herman', the next stand-in was made for Cuntz)
    pcall(function()
      local ro = tonumber(u.currentUnitRole); local t = ro and F.liveNames and F.liveNames[R.k .. ":" .. ro]
      if t then if was ~= "" and t[was] then t[was] = t[was] - 1; if t[was] <= 0 then t[was] = nil end end; t[nm] = (t[nm] or 0) + 1 end
    end)
    bump("repairName")
    local key = R.k .. ":" .. where
    if repairCount(key, clock) < 3 then table.insert(F.repN[key], clock); log("repair: %s names: %s: '%s' takes the host's name '%s'", R.k, where, was, nm) end
  else bump("repairNameFailed") end
end
local function namesStep(S, R, list, quietKind, clock)
  local ok, byKey = {}, {}
  for _, x in ipairs(list) do
    local H = x.H
    if H.nh or H.nw then
      local ea, eo = liveEntries(x.e.b, "animals"), liveEntries(x.e.b, "oxen")
      local ha, ho = H.nh or {}, H.nw or {}
      local same = #ea == #ha and #eo == #ho
      if same then for i = 1, #ea do if ea[i].k ~= ha[i].k then same = false; break end end end
      if same then for i = 1, #eo do if eo[i].k ~= ho[i].k then same = false; break end end end
      if same then x.ea, x.eo = ea, eo; ok[#ok + 1] = x; byKey[x.e.k] = x end
    end
  end
  if #ok == 0 then return end
  local function due(id, differs) return nameDue(id, differs, clock) end
  local function rename(u, nm, where) return nameGive(R, u, nm, where, clock) end
  -- whether a unit stands in a slot of this field whose host name is its own (it is not taken from there)
  local function settledIn(field, u)
    local a = addr(u)
    for _, y in ipairs(ok) do
      local es, hs = field == "oxen" and y.eo or y.ea, field == "oxen" and y.H.nw or y.H.nh
      for q, f in ipairs(es) do if addr(f.u) == a then local hh = hs and hs[q]; return hh ~= nil and hh.n == unitName(f.u) end end
    end
    return false
  end
  local function slotOf(field, u)
    local a = addr(u)
    for _, y in ipairs(ok) do for q, f in ipairs(field == "oxen" and y.eo or y.ea) do if addr(f.u) == a then return y, q, f end end end
  end
  local function worksHere(u) local w = false; pcall(function() w = valid(u.animalAssignedTo) end); return w end
  -- this copy's animal of name nm and kind k, not settled in a slot of that name: in the field's lists first
  local function named(field, nm, k, wantFree)
    local free
    for _, y in ipairs(ok) do
      for _, f in ipairs(y.ea) do
        if f.k == k and unitName(f.u) == nm then
          local y2, q2 = slotOf(field, f.u)
          if y2 and not settledIn(field, f.u) then return f.u, y2, q2 end
          if not y2 and not free and (not wantFree or not worksHere(f.u)) then free = f.u end
        end
      end
      if field == "oxen" then
        for q, f in ipairs(y.eo) do if f.k == k and unitName(f.u) == nm and not settledIn("oxen", f.u) then return f.u, y, q end end
      end
    end
    return free
  end
  -- 1. the work slots
  for _, x in ipairs(ok) do
    for i, h in ipairs(x.H.nw or {}) do
      local e = x.eo[i]
      if e and quietKind(h.k) and due(x.e.k .. ":nw" .. i, unitName(e.u) ~= h.n) then
        local v, y, q = named("oxen", h.n, h.k)
        if v and y then
          local f = y.eo[q]
          local u1 = e.u
          local okT = pcall(function() local l1, l2 = x.e.b.oxen, y.e.b.oxen; l1[e.j] = v; l2[f.j] = u1 end)
          if okT then
            pcall(function() v.animalAssignedTo = x.e.b; u1.animalAssignedTo = y.e.b end)
            bump("repairWorkTrade")
            log("repair: %s names: the work slots %s#%d and %s#%d traded their oxen: '%s' comes to the host's '%s' of %s#%d, '%s' to %s#%d, each one's animalAssignedTo following", R.k, x.e.k, i, y.e.k, q, unitName(v), h.n, x.e.k, i, unitName(u1), y.e.k, q)
            x.eo = liveEntries(x.e.b, "oxen"); if y ~= x then y.eo = liveEntries(y.e.b, "oxen") end
          else bump("repairWorkTradeFailed") end
        elseif v then
          local u1 = e.u
          local okP = pcall(function() local l1 = x.e.b.oxen; l1[e.j] = v end)
          if okP then
            pcall(function() v.animalAssignedTo = x.e.b; u1.animalAssignedTo = nil end)
            bump("repairWorkPut")
            log("repair: %s names: the work slot %s#%d: '%s' (free here) comes to the host's '%s', '%s' let go", R.k, x.e.k, i, unitName(v), h.n, unitName(u1))
            x.eo = liveEntries(x.e.b, "oxen")
          else bump("repairWorkPutFailed") end
        else rename(e.u, h.n, x.e.k .. " work slot " .. i) end
      end
    end
  end
  -- 2. a home slot whose host animal works
  for _, x in ipairs(ok) do
    for i, h in ipairs(x.H.nh or {}) do
      local e = x.ea[i]
      local c = h.w and byKey[h.w]; local v = c and c.eo and c.eo[h.ws]
      if e and v and quietKind(h.k) and due(x.e.k .. ":nt" .. i, addr(v.u) ~= addr(e.u)) then
        local hb, hj, hi
        local va = addr(v.u)
        for _, y in ipairs(ok) do for q, f in ipairs(y.ea) do if addr(f.u) == va then hb, hj, hi = y, f.j, q end end end
        if hb then
          local u1 = e.u
          local okT = pcall(function() local l1, l2 = x.e.b.animals, hb.e.b.animals; l1[e.j] = v.u; l2[hj] = u1 end)
          if okT then
            if hb ~= x then pcall(function() v.u.Home = x.e.b; u1.Home = hb.e.b end) end
            bump("repairHomeTrade")
            log("repair: %s names: the home slot %s#%d (the host's worker %s of %s#%d) and %s#%d traded their animals ('%s' and '%s'), each one's own Home following", R.k, x.e.k, i, h.n, h.w, h.ws, hb.e.k, hi, unitName(v.u), unitName(u1))
            x.ea = liveEntries(x.e.b, "animals"); if hb ~= x then hb.ea = liveEntries(hb.e.b, "animals") end
          else bump("repairHomeTradeFailed") end
        else repairSay(x.e.k .. ":nt" .. i .. ":none", "repair: %s names: the home slot %s#%d: the worker of %s#%d here has no home in the town's lists: left", R.k, x.e.k, i, h.w, h.ws) end
      end
    end
  end
  -- 3. the other home slots
  for _, x in ipairs(ok) do
    for i, h in ipairs(x.H.nh or {}) do
      local e = x.ea[i]
      if e and not h.w and quietKind(h.k) and not worksHere(e.u) and due(x.e.k .. ":nh" .. i, unitName(e.u) ~= h.n) then
        local v, y, q = named("animals", h.n, h.k, true)
        if v and y and not worksHere(v) then
          local f = y.ea[q]
          local u1 = e.u
          local okT = pcall(function() local l1, l2 = x.e.b.animals, y.e.b.animals; l1[e.j] = v; l2[f.j] = u1 end)
          if okT then
            if y ~= x then pcall(function() v.Home = x.e.b; u1.Home = y.e.b end) end
            bump("repairHomeTrade")
            log("repair: %s names: the home slots %s#%d and %s#%d traded their animals: '%s' comes to the host's '%s', '%s' to %s#%d, each one's own Home following", R.k, x.e.k, i, y.e.k, q, unitName(v), h.n, unitName(u1), y.e.k, q)
            x.ea = liveEntries(x.e.b, "animals"); if y ~= x then y.ea = liveEntries(y.e.b, "animals") end
          else bump("repairHomeTradeFailed") end
        elseif not v then rename(e.u, h.n, x.e.k .. " home slot " .. i) end
      end
    end
  end
end
-- (lane 64, per animal; l64pin29's end check: in the rival town zwei an ox in no building's list was Cristoff on the
-- host and Clas on the friend) THE ANIMALS IN NO LIST. The host sends, per town, the kind, name and place (5 m steps)
-- of each of its animals that no building's list holds (F N). Here, per kind with as many such animals as the host's:
-- one of the host's name keeps it; the others are paired with the host's nearest first, and each takes the name of
-- its host animal when it differed 0.5 s. A kind with another count is left to the count steps.
local function homelessStep(S, R, quietKind, clock)
  local H = F.host.n and F.host.n[R.k]; if not H then return end
  local here = homelessOf(S, R.r)
  local hostBy, hereBy = {}, {}
  for _, h in ipairs(H) do hostBy[h.k] = hostBy[h.k] or {}; table.insert(hostBy[h.k], h) end
  for _, e in ipairs(here) do hereBy[e.k] = hereBy[e.k] or {}; table.insert(hereBy[e.k], e) end
  for role, hs in pairs(hostBy) do
    local fs = hereBy[role] or {}
    if #fs == #hs and quietKind(role) then
      local usedH, usedF = {}, {}
      for i, h in ipairs(hs) do for j, f in ipairs(fs) do if not usedH[i] and not usedF[j] and f.n == h.n then usedH[i] = true; usedF[j] = true end end end
      while true do
        local best, bi, bj
        for i, h in ipairs(hs) do if not usedH[i] then for j, f in ipairs(fs) do if not usedF[j] then local d = (h.x - f.x) ^ 2 + (h.y - f.y) ^ 2; if not best or d < best then best, bi, bj = d, i, j end end end end end
        if not bi then break end
        usedH[bi] = true; usedF[bj] = true
        local f, h = fs[bj], hs[bi]
        if nameDue(R.k .. ":nl" .. tostring(addr(f.u)), f.n ~= h.n, clock) then nameGive(R, f.u, h.n, "an animal of kind " .. role .. " in no list", clock) end
      end
    end
  end
end
-- (the guard: a difference waited out 1 s, measured against the host's latest counts; a building this copy repaired or
-- made into is left 2 s, the time for its host line, if the host changed too, to come. A host building that did not
-- change sends no new line: its count of before stands. Sitting l64rr1: a guard that waited for a NEW host line left
-- every repair to the next whole line, up to 30 s.)
local function liveRepair(S, clock)
  if F.on.repair == false or F.exact ~= true or not F.idx or C.hold then return end
  F.repSince = F.repSince or {}; F.repT = F.repT or {}; F.repN = F.repN or {}; F.repBad = F.repBad or {}; F.repSaid = F.repSaid or {}
  if clock - (F.t.repair or -1e9) < (F.cfg.repairEvery or 0.25) then return end
  F.t.repair = clock
  local T = C.town
  for _, R in ipairs(liveRegions(S, true)) do
    local want = F.host.a[R.k]
    if want and valid(R.r) then
      local list = townLists(S, R.r)
      if #list > 0 then
        local have = liveCounts(R.r)
        local kinds = {}
        for _, x in ipairs(list) do for k in pairs(x.a) do kinds[k] = true end; for k in pairs(x.H.akK or {}) do kinds[k] = true end; for k in pairs(x.o) do kinds[k] = true end; for k in pairs(x.H.okK or {}) do kinds[k] = true end end
        -- (lane 64, per animal) the cache first, whatever the counts (the fill below runs on it)
        for _, x in ipairs(list) do cacheFix(S, x, clock, false) end
        for role in pairs(kinds) do
          local id = R.k .. ":" .. role
          local quiet = (have[role] or 0) == (want[role] or 0) and not F.liveSince[id] and clock - (F.liveHold[id] or -1e9) >= 1.5
          if quiet then
            -- 2. a home short first: one of a surplus elsewhere is made anew in the short building
            for _, d in ipairs(list) do
              local dk = d.e.k .. ":a" .. role
              local need = (d.H.akK and d.H.akK[role] or 0) - (d.a[role] or 0)
              if need <= 0 then F.repSince[dk] = nil
              else
                F.repSince[dk] = F.repSince[dk] or clock
                if clock - F.repSince[dk] >= (F.cfg.repairWait or 0.5) and clock - (F.repT[d.e.k] or -1e9) >= (F.cfg.repairGap or 2.0) and finished(d.e.b) and not F.repBad[d.e.k .. ":" .. role] then
                  local src
                  for _, x in ipairs(list) do
                    if x ~= d and (x.a[role] or 0) > (x.H.akK and x.H.akK[role] or 0) and clock - (F.repT[x.e.k] or -1e9) >= (F.cfg.repairGap or 2.0) then src = x; break end
                  end
                  if not src then repairSay(dk .. ":none", "repair: %s kind %d: %s holds %d here, %d on the host, and no building holds more here than on the host: left (one way only)", R.k, role, d.e.k, d.a[role] or 0, d.H.akK[role])
                  elseif repairCount(d.e.k, clock) >= 3 then repairSay(dk, "repair: %s kind %d: the home %s was repaired three times in a minute: left alone", R.k, role, d.e.k)
                  else
                    -- the animal that goes: a stand-in first, else one with no workplace; never a worker, never one a merchant leads
                    local made = {}; for i = 1, #F.made do local m = F.made[i]; if m and valid(m.u) then made[addr(m.u) or 0] = m end end
                    local victim, vMade
                    pcall(function()
                      local l = src.e.b.animals; local m = #l
                      for j = 1, m do
                        local u = un(l[j])
                        if valid(u) and not u.dead and tonumber(u.currentUnitRole) == role and not heldByMerchant(u) then
                          local works = false; pcall(function() works = valid(u.animalAssignedTo) end)
                          local mm = made[addr(u) or 0]
                          if not works and (mm and not vMade or not victim) then victim, vMade = u, mm end
                        end
                      end
                    end)
                    if not victim then repairSay(dk .. ":work", "repair: %s kind %d: %s holds %d here, %d on the host; the surplus in %s works or is led: left", R.k, role, d.e.k, d.a[role] or 0, d.H.akK[role], src.e.k)
                    else
                      local u, why = spawnIn(S, d.e.b, role)
                      if not u then F.repBad[d.e.k .. ":" .. role] = true; bump("repairHomeFailed"); log("repair: %s kind %d: %s: %s; that building is left for this kind", R.k, role, d.e.k, tostring(why))
                      else
                        local nm = ""; pcall(function() nm = victim.DisplayName:ToString() end)
                        if nm ~= "" then pcall(function() u.DisplayName = nm end) end
                        if vMade then vMade.u = u end
                        local okD = pcall(function() S.eng:destroyUnit(victim) end)
                        cacheFix(S, d, clock, true); cacheFix(S, src, clock, true)      -- (lane 64, per animal)
                        table.insert(F.repN[d.e.k], clock)
                        F.repT[d.e.k] = clock; F.repT[src.e.k] = clock; F.repSince[dk] = nil
                        bump(okD and "repairHome" or "repairHomeFailed")
                        log("repair: %s kind %d: %s held %d here, %d on the host; %s %d here, %d on the host: '%s'%s housed in %s (made by its own spawnAnimal), the one in %s taken out", R.k, role, d.e.k, d.a[role] or 0, d.H.akK[role],
                            src.e.k, src.a[role] or 0, src.H.akK and src.H.akK[role] or 0, nm, vMade and " (a stand-in)" or "", d.e.k, src.e.k)
                        d.a = kindsOf(d.e.b, "animals"); src.a = kindsOf(src.e.b, "animals")
                      end
                    end
                  end
                end
              end
            end
            -- 3. then a workplace short: the game fills it by one on a change of its active oxen (after the homes: in l82r's
            --    state the fill took the stand-in, a worker then, which the home step may not move)
            for _, x in ipairs(list) do
              local sk = x.e.k .. ":o" .. role
              local short = (x.H.okK and x.H.okK[role] or 0) > (x.o[role] or 0)
              if not short then F.repSince[sk] = nil
              else
                F.repSince[sk] = F.repSince[sk] or clock
                local okA, act, listN = pcall(function() return tonumber(x.e.b.activeOxen) or 0, #x.e.b.oxen end)
                if okA and act > listN and clock - F.repSince[sk] >= (F.cfg.repairWait or 0.5) and clock - (F.repT[x.e.k] or -1e9) >= (F.cfg.repairGap or 2.0) then
                  if repairCount(x.e.k, clock) >= 3 then repairSay(sk, "repair: %s kind %d: the workplace %s was filled three times in a minute: left alone", R.k, role, x.e.k)
                  else
                    local b = x.e.b
                    for _, y in ipairs(list) do cacheFix(S, y, clock, true) end      -- (lane 64, per animal: the fill re-houses by the cache)
                    local okT = pcall(function() local f = function() b:changeActiveLivestockWorkers(-1); b:changeActiveLivestockWorkers(1) end; if T and T.quiet then T.quiet(f) else f() end end)
                    local o2 = kindsOf(b, "oxen")
                    table.insert(F.repN[x.e.k], clock); F.repT[x.e.k] = clock; F.repSince[sk] = nil
                    bump(okT and "repairWork" or "repairWorkFailed")
                    log("repair: %s kind %d: the workplace %s held %d here, %d on the host (active %d): its active oxen once down and up again here (the game's own fill): %d now", R.k, role, x.e.k, x.o[role] or 0, x.H.okK[role] or 0, act, o2[role] or 0)
                    x.o = o2
                  end
                end
              end
            end
            for _, x in ipairs(list) do x.a = kindsOf(x.e.b, "animals") end   -- (a fill can move homes: read at the next pass)
            -- 4. a workplace with MORE here than on the host (sitting l64rr2: this copy's camp filled while the host's still
            --    had its ox, then the host's ox went and its camp stayed short, as the game leaves it): its worker (a stand-in
            --    first, never one a merchant leads) is made anew by the spawnAnimal of a home short of its kind (else of its
            --    own home), with its name and record, and taken out: the camp's list as the host's, its active oxen kept
            for _, x in ipairs(list) do
              local sk = x.e.k .. ":O" .. role
              local over = (x.o[role] or 0) - (x.H.okK and x.H.okK[role] or 0)
              if over <= 0 then F.repSince[sk] = nil
              else
                F.repSince[sk] = F.repSince[sk] or clock
                if clock - F.repSince[sk] >= (F.cfg.repairWait or 0.5) and clock - (F.repT[x.e.k] or -1e9) >= (F.cfg.repairGap or 2.0) then
                  if repairCount(x.e.k, clock) >= 3 then repairSay(sk, "repair: %s kind %d: the workplace %s was repaired three times in a minute: left alone", R.k, role, x.e.k)
                  else
                    local made = {}; for i = 1, #F.made do local m = F.made[i]; if m and valid(m.u) then made[addr(m.u) or 0] = m end end
                    local w, wMade
                    pcall(function()
                      local l = x.e.b.oxen; local m = #l
                      for j = 1, m do
                        local u = un(l[j])
                        if valid(u) and not u.dead and tonumber(u.currentUnitRole) == role and not heldByMerchant(u) then
                          local mm = made[addr(u) or 0]
                          if not w or (mm and not wMade) then w, wMade = u, mm end
                        end
                      end
                    end)
                    -- where its replacement lives: a home short of the kind, else the worker's own home
                    local home
                    for _, y in ipairs(list) do
                      if (y.H.akK and y.H.akK[role] or 0) > (y.a[role] or 0) and finished(y.e.b) and not F.repBad[y.e.k .. ":" .. role] then home = y; break end
                    end
                    if not home and w then
                      local wa = addr(w)
                      for _, y in ipairs(list) do
                        local inA = false
                        pcall(function() local l = y.e.b.animals; local m = #l; for j = 1, m do local v = un(l[j]); if valid(v) and addr(v) == wa then inA = true end end end)
                        if inA and finished(y.e.b) then home = y; break end
                      end
                    end
                    if not (w and home) then repairSay(sk .. ":none", "repair: %s kind %d: the workplace %s holds %d here, %d on the host; %s: left", R.k, role, x.e.k, x.o[role] or 0, x.H.okK and x.H.okK[role] or 0, w and "no home for its worker found" or "its workers are led")
                    else
                      local u, why = spawnIn(S, home.e.b, role)
                      if not u then F.repBad[home.e.k .. ":" .. role] = true; bump("repairWorkFailed"); log("repair: %s kind %d: %s: %s; that building is left for this kind", R.k, role, home.e.k, tostring(why))
                      else
                        local nm = ""; pcall(function() nm = w.DisplayName:ToString() end)
                        if nm ~= "" then pcall(function() u.DisplayName = nm end) end
                        if wMade then wMade.u = u end
                        local okD = pcall(function() S.eng:destroyUnit(w) end)
                        for _, y in ipairs(list) do cacheFix(S, y, clock, true) end      -- (lane 64, per animal)
                        table.insert(F.repN[x.e.k], clock); F.repT[x.e.k] = clock; F.repT[home.e.k] = clock; F.repSince[sk] = nil
                        bump(okD and "repairWorkOver" or "repairWorkFailed")
                        log("repair: %s kind %d: the workplace %s held %d here, %d on the host: its worker '%s'%s made anew in %s (its own spawnAnimal, no work), the worker taken out (the active oxen kept)", R.k, role, x.e.k, x.o[role] or 0, x.H.okK and x.H.okK[role] or 0, nm, wMade and " (a stand-in)" or "", home.e.k)
                        x.o = kindsOf(x.e.b, "oxen"); home.a = kindsOf(home.e.b, "animals")
                      end
                    end
                  end
                end
              end
            end
          end
        end
        -- 5. (lane 64, the lead's call on rel-0.2.8-int18) per animal: the names follow the host's slots
        if F.on.repairNames ~= false then
          local function quietKind(role)
            local id = R.k .. ":" .. role
            return (have[role] or 0) == (want[role] or 0) and not F.liveSince[id] and clock - (F.liveHold[id] or -1e9) >= 1.5
          end
          namesStep(S, R, list, quietKind, clock)
          -- (l64pin29's end check) the animals in no building's list: once a second
          F.tNH = F.tNH or {}
          if clock - (F.tNH[R.k] or -1e9) >= 1.0 then F.tNH[R.k] = clock; homelessStep(S, R, quietKind, clock) end
        end
      end
    end
  end
end
local function liveOne(S, r, k, role, have, n, clock)
  local list = animals(S, r, role)
  if n > have then
    -- (lane 89, round 6) a stand-in's animal made with no region waits for this town and kind: it goes into the town (no
    -- second animal; design_leadnoregion.txt)
    if F.on.leadNoRegion ~= false and F.leadSwapFor and F.leadWait and next(F.leadWait) then
      local okW, v = pcall(F.leadSwapFor, S, k, role, "the count pass")
      if okW and v then if v ~= "held" then bump("liveLeadSwapCount") end; return end
    end
    local pos
    if list[1] then local p = list[1].realPos; pos = { X = p.X + 150.0, Y = p.Y + 0.0, Z = p.Z + 0.0 }
    else
      -- (lane 64) in the town itself: the first building of the index can stand in another region, and an animal made
      -- there left its body in that region's list when the host's animal died (measured: gone from there 3 s later)
      pcall(function() local c = r:getSettledRegionCenter(); if c.X == c.X and c.Y == c.Y and (c.X ~= 0 or c.Y ~= 0) then pos = { X = c.X + 150.0, Y = c.Y + 0.0, Z = c.Z + 0.0 } end end)
      if not pos then
        local X = F.idx; local e = X and X.list[1]
        if e and valid(e.b) then local l = e.b:K2_GetActorLocation(); pos = { X = l.X + 300.0, Y = l.Y + 0.0, Z = l.Z + 0.0 } end
      end
    end
    -- (lane 82d) a livestock merchant's stand-in waits for an animal of this kind: made where the host's merchant leads
    -- his (run lvE5: made at the stable, it stood there 0.47 s, 734 m from the host's, until the merchant module took it)
    local Mm = rawget(C, "merch")
    -- (lane 83, round 8) a host livestock merchant of this kind is on his way into this region and his stand-in is not
    -- made here yet: the merchants module makes the animal with him, in the same tick (F.makeAnimal); made here first
    -- the unit list showed the one in between (run 35b: the animal 0.8 s before the merchant)
    if Mm and Mm.leadPending then local okP, pend = pcall(Mm.leadPending, role, r, S); if okP and pend then bump("liveHeldForMerchant"); return end end
    local led = false
    if Mm and Mm.leadPlace then local okL, lp = pcall(Mm.leadPlace, role, r, S); if okL and lp then pos = lp; led = true end end   -- (lane 64: for this region only; a led animal stays at the merchant's place)
    if not pos then return end
    local lost = F.on.liveLostName ~= false and liveLost(r, k, role) or nil   -- (lane 64) the animal this copy lost, by its name
    -- (lane 64, the repair rule, part 1) made by the spawnAnimal of a building that holds fewer of the kind here than on
    -- the host: it lands there (a stand-in made at a place is housed by the game where it likes: l64ox1 to l64ox4)
    local ok, u
    if F.on.repair ~= false and F.exact == true and not led then
      local d = shortHome(townLists(S, r), role)
      if d then local u2 = spawnIn(S, d.e.b, role); if u2 then ok, u = true, u2; bump("liveMadeHome"); cacheNowTown(S, r, clock) end end
    end
    if not ok then ok, u = pcall(function() return S.eng:SpawnLivestock(role, pos, r) end) end
    if ok and valid(u) then
      F.made[#F.made + 1] = { u = u, role = role, k = k, r = r, lost = lost, t = os.clock() }; bump("liveMade"); F.liveSeen[k] = nil
      if lost then bump("liveMadeFor") end
      log("livestock %s kind %d: %d here, %d on the host: one made%s", k, role, have, n, lost and string.format(" (for %s, gone here and not yet on the host)", lost) or "")
    else bump("liveFailed"); log("livestock %s kind %d: could not be made (%s)", k, role, tostring(u)) end
  elseif F.on.livestockRemove then
    local victim
    local noReg = {}                                -- (lane 89, round 6) animals made with no region: in no town's count, never a surplus
    for i = #F.made, 1, -1 do
      local m = F.made[i]
      if not valid(m.u) or m.u.dead then table.remove(F.made, i)
      elseif m.noReg then if m.ua then noReg[m.ua] = true end
      elseif not victim and m.role == role and m.k == k and m.u.currentUnitRole == role then victim = m.u; table.remove(F.made, i) end   -- (not by currentRegion: that is where it stands, and one made beside another region's building never matched)
    end
    -- (lane 76, task 76e round 3) WHICH ANIMAL GOES. Lane 88's session l88e: a rival house lost its chicken coop on the
    -- host (its three hens with it), the friend still had them, and this step removed three free hens: from ANOTHER
    -- house, which kept its three on the host. That house then showed 2, then 1, the whole session (133 readings a
    -- value the host never had). So the host now sends each house's and rival building's own animal count (F B
    -- item an=), and an animal of a building that has more here than on the host goes first; an animal of a building
    -- that has no more than the host's is never taken.
    local surplus, keep = nil, {}
    if not victim and F.idx then
      for _, e in ipairs(F.idx.list) do
        local H = F.host.b[e.k]; local hn = H and H.v and H.v.an
        if hn and valid(e.b) then
          local okA, arr = pcall(function() return e.b.animals end)
          local n = okA and arr and #arr or 0
          for j = 1, n do
            local u = arr[j]; if type(u) ~= "table" and type(u) ~= "userdata" then u = nil end
            if u and valid(u) then
              local okR, ro = pcall(function() return u.currentUnitRole end)
              if okR and ro == role then
                local ua = addr(u)
                if n > hn and not surplus then surplus = u elseif ua then keep[ua] = true end
              end
            end
          end
        end
      end
      if surplus then victim = surplus; bump("liveSurplusHouse") end
    end
    if not victim then
      for i = #list, 1, -1 do
        local u = list[i]
        local ok, free = pcall(function() return not valid(u.animalAssignedTo) and not valid(u.chosenPasture) and #u.Tasks == 0 end)
        local ua = addr(u)
        if ok and free and not (ua and (keep[ua] or noReg[ua])) then victim = u; break end
      end
    end
    if not victim then bump("liveNoVictim"); return end
    local ok, e = pcall(function() S.eng:destroyUnit(victim) end)
    if ok then cacheNowTown(S, r, clock) end      -- (lane 64, per animal)
    if ok then bump("liveRemoved"); log("livestock %s kind %d: %d here, %d on the host: one removed", k, role, have, n)
    else bump("liveFailed"); log("livestock %s kind %d: could not be removed (%s)", k, role, tostring(e)) end
  end
end
-- (lane 76, task 76h) ONE OWNER OF A TOWN'S ANIMAL COUNT: this step. Sessions l76q and l76s: a rival house got its
-- goats (upgrade 28: two animals of kind 13) or pigs (upgrade 27: two of kind 19) on the host; this step made the two
-- missing animals after 0.5 s, and 0.05 to 0.6 s later the people module started the same upgrade here, whose own
-- game brought two more: 4 where the host had 2, for 5 s and 10 s (values the host never had). When the people module
-- came first (l76s, upgrade 28) nothing was wrong. The upgrade's animals are the real ones (they are in the house's
-- own animal list), so the animals this step made are STAND-INS (F.made): the moment the town's count rises above
-- the host's by another maker (the people module's upgrade, a finished backyard, an ordered animal arriving), the
-- stand-ins of that kind are taken out, in the same tick: liveTakeBack. The people module calls it right after its
-- upgrade call; the tick below calls it when a town with stand-ins counts more animals than at the tick before.
-- Only stand-ins are taken, never an animal of the game's own; a count that is too high because the HOST lost an
-- animal keeps its wait (the host's word of the death comes first: the events module, E AD).
local function liveTakeBack(S, r, k, why)
  local want = F.host.a[k]; if not want or not valid(r) then return 0 end
  -- (lane 83, round 10) a kind of a town of which an animal was just made with a livestock merchant's stand-in: its
  -- count rose by that animal before the host's next line counted it; no animal of that kind is taken back there for
  -- 10 s (run 35h: another stand-in of that kind was taken instead, one below the host's)
  local mt = F.merchT or {}
  local have, taken = nil, 0
  for i = #F.made, 1, -1 do
    local m = F.made[i]
    if not valid(m.u) or m.u.dead then table.remove(F.made, i)
    -- (lane 83, round 10) not the animal made with a livestock merchant's stand-in, for 10 s: the town's count rose by it
    -- before the host's next line counted it (run 35g: taken out 0.04-0.06 s after, made again 1.1-1.7 s later)
    -- (lane 89, round 6) never one made with no region: it is in no town's count
    elseif m.k == k and m.u.currentUnitRole == m.role and not m.noReg and not (m.merch and os.clock() - (m.t or 0) < 10.0)
        and not (mt[k .. ":" .. m.role] and os.clock() - mt[k .. ":" .. m.role] < 10.0) then
      have = have or liveCounts(r)
      if (have[m.role] or 0) > (want[m.role] or 0) then
        local n = have[m.role]
        local ok = pcall(function() S.eng:destroyUnit(m.u) end)
        if ok then
          cacheNowTown(S, r, os.clock())      -- (lane 64, per animal)
          have[m.role] = n - 1; table.remove(F.made, i); taken = taken + 1; bump("liveTakenBack")
          log("livestock %s kind %d: %d here, %d on the host (%s): one made here before is taken out at once", k, m.role, n, want[m.role] or 0, tostring(why))
        end
      end
    end
  end
  if taken > 0 then F.liveSeen[k] = nil end
  return taken
end
-- every tick, one call per town that has stand-ins: did its count rise?
local function liveWatch(S)
  local done = {}
  for i = #F.made, 1, -1 do
    local m = F.made[i]
    if m and not done[m.k] and m.r and valid(m.r) and F.host.a[m.k] then
      done[m.k] = true
      local tot = m.r:getTotalLivestockCount()
      local seen = F.liveSeen[m.k]
      F.liveSeen[m.k] = tot
      if seen and tot > seen then
        local wantTot = 0; for _, n in pairs(F.host.a[m.k]) do wantTot = wantTot + n end
        -- (lane 89, round 8, r8fix order 2) not within 10 s of this player's own animal order (the town module's hook
        -- sets F.ownOrderT): this copy's own game brought the ordered animal into the town in the frame of the click,
        -- the host's comes with its own order a moment later; the take-back took a made animal out 64 ms after the
        -- click and the count pass made it again 4.1 s later (one short of the host's past 3 s)
        if tot > wantTot then
          if os.clock() - (F.ownOrderT or -1e9) < 10.0 then bump("liveTakeBackOwnOrder")
          else liveTakeBack(S, m.r, m.k, "this copy's own game brought animals") end
        end
      end
    end
  end
end
-- for the people module: right after an upgrade it started on a building of region <r>
function F.liveUpgraded(S, r)
  if S.role ~= "friend" or not F.on.livestock or not valid(r) then return 0 end
  local k = rkey(r); if not k then return 0 end
  local n = (#F.made > 0) and liveTakeBack(S, r, k, "the upgrade started here brought its own") or 0
  -- (lane 89, round 16, item 2) a stand-in's animal held for the kinds this upgrade brought goes in now, in this tick
  if F.on.leadHold ~= false and F.leadWait and next(F.leadWait) and F.leadWaits then pcall(F.leadWaits, S, k) end
  return n
end
-- for the events module: the host said that an animal of this kind died in region <k>, and it died here. The host's
-- count line may still show the count of before for a moment: no animal is made for that kind for 1.5 s.
function F.liveDied(k, role) F.liveHold[tostring(k) .. ":" .. tostring(role)] = os.clock() end
local function liveApply(S, clock)
  local T = C.town
  for _, R in ipairs(liveRegions(S, F.exact == true)) do
    local want = F.host.a[R.k]
    local heldAt = T and T.rkey and F.holdR[T.rkey(R.r)]
    -- the count per kind (13 calls) only when the totals differ, a difference is being waited out, or 30 s have passed
    local look = want and not (F.on.hold and heldAt and clock - heldAt < F.cfg.hold)
    if look then
      local wantTot = 0; for _, n in pairs(want) do wantTot = wantTot + n end
      local pending = false; for id in pairs(F.liveSince) do if id:sub(1, #R.k + 1) == R.k .. ":" then pending = true end end
      if R.r:getTotalLivestockCount() == wantTot and not pending and clock - (F.liveFull[R.k] or -1e9) < 30.0 then look = false end
    end
    if look then
      F.liveFull[R.k] = clock
      local have = liveCounts(R.r)
      for role = ROLE_MIN, ROLE_MAX do
        if have[role] then
          local n = want[role] or 0; local id = R.k .. ":" .. role
          if n == have[role] then
            F.liveSince[id] = nil
            if F.on.liveLostName ~= false then
              F.liveNames = F.liveNames or {}; F.liveClaim = F.liveClaim or {}
              F.liveNames[id] = liveNamesOf(R.r, role); F.liveClaim[id] = nil
            end
          else
            F.liveSince[id] = F.liveSince[id] or clock
            -- lane 42: a rival town waits less (lane 76: 0.5 s for an animal to make, 5 s for one to take away)
            -- (lane 64, task 64d2) the player's own town too, for an animal to make, in exact mode (F.on.liveFastMake)
            local make = n > have[role]
            local fast = F.exact and make and (R.rival or F.on.liveFastMake)
            if make and clock - (F.liveHold[id] or -1e9) < 1.5 then bump("liveHeldDeath")   -- (the host's word of a death just came: see F.liveDied)
            elseif clock - F.liveSince[id] >= (fast and (R.rival and F.cfg.rivalLiveSettle or F.cfg.liveMakeSettle) or ((R.rival and F.exact) and F.cfg.rivalLoseSettle or F.cfg.liveSettle)) then
              F.liveSince[id] = clock
              -- (lane 76) a rival town in exact mode: every animal the host has more, in this look (at most 4); (lane 64) the
              -- player's town as well
              local times = fast and math.min(n - have[role], 4) or 1
              for j = 1, times do liveOne(S, R.r, R.k, role, have[role] + j - 1, n, clock) end
              if fast and not R.rival then bump("liveFastMade", times) end
            end
          end
        end
      end
    end
  end
end
-- (lane 83, round 8) for the merchants module: the animal a stand-in livestock merchant leads, made with him in the
-- same tick, by the engine's own SpawnLivestock at <pos> in region <r>, kept in F.made as one this module made (so the
-- count's own pass neither makes a second nor takes it away first: the host's count has it within its next line)
-- (lane 89, round 2, item 4) THE LED ANIMAL WAITS FOR THE HOST'S COUNT. l89e days 365 and 404 (and l89b day 365): the
-- stand-in's animal, made in the rival town with him, raised the town's count (li livestock, rp residents) and the
-- world's units of that kind 0.4-0.8 s (l89b: 2.1 s) before the host's count rose. Now it is made only when the host's
-- count of that kind in that region is above this copy's already; else the stand-in walks alone, the wait is kept
-- (F.leadWait) and the animal is made in the tick the host's line (F A) or this copy's look shows the host's count
-- above this copy's. CLOSING (the lead's question: another animal of that kind leaves the host's region in the same
-- moment, so the host's count never rises): nothing is made for the stand-in then; the count pass makes any animal the
-- host has more as it always did (rivalLiveSettle 0.5 s on looks 0.5 s apart: within about 1 s of the difference) and
-- the merchants module gives that one to the stand-in; a wait the host's count never answers is dropped after
-- cfg.leadWaitMax 30 s. Switch Coop.facts.on.leadWait (false: made with him at once, as before).
-- (lane 89, round 6, item 1; research/.../lane_s21_89/design_leadnoregion.txt) THE LED ANIMAL WITH NO REGION. l89k day
-- 365: the wait cost the unit list a length the host never had: the host's merchant and his animal come in one frame
-- (443 -> 445), here the stand-in alone (444) for 3.15 s (l89l: 1.27 and 0.66 s). The host's led animal belongs to no
-- town until the host's count rises: the game makes its trade points' animals with no region (4de7200: SpawnLivestock
-- with region 0; the save has 84 such, own region none, owner 0). So the animal is made with the stand-in AT ONCE WITH NO
-- REGION (SpawnLivestock(role, place, nil); probe l89 r6: counted in no region's residents, no town's count changed,
-- the unit list +1; it lived and walked 4 minutes, no guide linked), kept in F.made (noReg) and in the wait (u). At the
-- host's rise (its F A line, or this copy's look every 0.25 s) it is put into the town in one call (F.leadSwap:
-- destroyUnit and SpawnLivestock in the town; probe: the unit list 411 -> 410 -> 411 within the call, the town's count
-- and residents +1), and the merchants module's holds of it take the new unit. The count pass puts a waiting one into
-- the town instead of making another (liveOne); no surplus step takes one (liveOne, liveTakeBack). END OF LIFE: not put
-- into the town within cfg.leadWaitMax s: taken out (kept while a merchant's line still leads it: round 7, no time cap
-- unless cfg.leadNoRegMax > 0). Switch Coop.facts.on.leadNoRegion (false: round 2's wait).
F.leadWait = F.leadWait or {}
local function leadMake(S, r, role, pos, k)
  local ok, u = pcall(function() return S.eng:SpawnLivestock(role, pos, r) end)
  if not (ok and valid(u)) then bump("liveFailed"); return nil end
  F.made[#F.made + 1] = { u = u, role = role, k = k, r = r, t = os.clock(), merch = true }; bump("liveMadeForMerchant")
  F.merchT = F.merchT or {}; F.merchT[k .. ":" .. role] = os.clock()
  log("livestock %s kind %d: one made with a livestock merchant's stand-in", k, role)
  return u
end
local function hostAbove(r, k, role)
  local want = F.host.a[k] and F.host.a[k][role]
  local okH, have = pcall(function() return r:GetTotalLivestockCountOfType(role) end)
  return type(want) == "number" and okH and type(have) == "number" and want > have
end
-- (lane 89, round 16, item 2: l89ag day 437, li zwei livestock 26 and rp zwei residents 118, values the host never had)
-- ANOTHER KIND OF THE SAME TOWN, RISEN IN THE SAME HOST LINE, STILL SHORT HERE. The host's game made rival A2's backyard
-- upgrade (3@9505,7104, extension 101: three hens, kind 9) and 0.06-0.24 s later its livestock merchant's animal (kind
-- 12) joined the town (25 -> 28 -> 29); one F A line carried both rises (622.743), the rival list naming the upgrade 6
-- ms after it. Here that F A line put the stand-in's kind-12 animal into the town at once (25 -> 26) and the people
-- module started the upgrade 0.42 s later (its look 0.3 s after a host list, then a frame): the friend's day sample read
-- 26 and 118 (the residents list holds the animals) in between. Now a put-in (or a lead make) for a town waits while
-- another kind of that town that rose in the host's lines of the last cfg.leadRiseAge s (3) is below the host's count
-- here, at most cfg.leadHoldMax s (1.5), and goes in at the first look after that kind came: the upgrade's own animals
-- in the people module's tick of the call (F.liveUpgraded), this copy's own make of the missing ones in the count
-- pass's tick (liveApply), else the 0.25 s look. Whichever order the host's game made the two in, this copy then goes
-- from the old total to the new in one tick (or through the host's own step). Off: Coop.facts.on.leadHold = false.
F.hostRiseT = F.hostRiseT or {}           -- [town key][kind] = os.clock() of the host line in which that kind's count rose
local function otherShort(r, k, role)
  local want, R = F.host.a[k], F.hostRiseT[k]; if not (want and R) then return false end
  local now = os.clock()
  for kind, n in pairs(want) do
    if kind ~= role and type(n) == "number" and R[kind] and now - R[kind] < (tonumber(F.cfg.leadRiseAge) or 3.0) then
      local okH, have = pcall(function() return r:GetTotalLivestockCountOfType(kind) end)
      if okH and type(have) == "number" and n > have then return true, kind end
    end
  end
  return false
end
local function leadHeld(wt, now)
  if F.on.leadHold == false or not valid(wt.r) then return false end
  local short, kind = otherShort(wt.r, wt.k, wt.role)
  if not short then return false end
  wt.holdT = wt.holdT or now
  if now - wt.holdT >= (tonumber(F.cfg.leadHoldMax) or 1.5) then
    if not wt.holdOut then wt.holdOut = true; bump("liveLeadHoldOut"); log("livestock %s kind %d: the hold for kind %d ends after %.2f s: put in", wt.k, wt.role, kind, now - wt.holdT) end
    return false
  end
  if not wt.holdSaid then wt.holdSaid = true; bump("liveLeadHeld"); log("livestock %s kind %d: the stand-in's animal waits: kind %d of the town rose on the host in the same line and is short here (its maker first)", wt.k, wt.role, kind) end
  return true
end
local function holdNote(wt, now) if wt.holdT then return string.format(", held %.2f s for another kind", now - wt.holdT) end; return "" end
-- (round 6) a region-less animal of a wait: alive? / its F.made entry dropped (by the address kept at its make)
F.leadAlive = function(u) local ok, v = pcall(function() return valid(u) and not u.dead end); return ok and v == true end
F.leadNoRegDrop = function(ua) for i = #F.made, 1, -1 do local m = F.made[i]; if m and m.noReg and m.ua == ua then table.remove(F.made, i) end end end
-- (round 6) the region-less animal of wait <wt> put into its town in one call: its place, its holders in the merchants
-- module, destroyUnit, SpawnLivestock in the town; the made list and the holders take the new unit
F.leadSwap = function(S, wt, why)
  local u, ua = wt.u, wt.ua; wt.u = nil
  if not F.leadAlive(u) then F.leadNoRegDrop(ua); bump("liveLeadNoRegLost"); return nil end
  local okP, x, y, z = pcall(function() local q = u.realPos; return q.X + 0.0, q.Y + 0.0, q.Z + 0.0 end)
  if not (okP and x) then bump("liveLeadSwapFail"); return nil end
  local Mm = rawget(C, "merch")
  local hold; if Mm and Mm.animalHolders then local okH, h = pcall(Mm.animalHolders, ua); if okH then hold = h end end
  local okD, eD = pcall(function() S.eng:destroyUnit(u) end)
  F.leadNoRegDrop(ua)
  if not okD then bump("liveLeadSwapFail"); log("livestock %s kind %d: the stand-in's animal with no region could not be taken out to go into the town (%s)", wt.k, wt.role, tostring(eD)); return nil end
  local ok, v = pcall(function() return S.eng:SpawnLivestock(wt.role, { X = x, Y = y, Z = z }, wt.r) end)
  if not (ok and valid(v)) then bump("liveLeadSwapNoMake"); log("livestock %s kind %d: the stand-in's animal with no region taken out, and none could be made in the town (%s)", wt.k, wt.role, tostring(v)); return nil end
  F.made[#F.made + 1] = { u = v, role = wt.role, k = wt.k, r = wt.r, t = os.clock(), merch = true }
  F.merchT = F.merchT or {}; F.merchT[wt.k .. ":" .. wt.role] = os.clock()
  if hold and Mm.animalRepoint then pcall(Mm.animalRepoint, S, hold, v) end
  bump("liveLeadSwapped")
  log("livestock %s kind %d: the stand-in's animal, made with no region %.2f s before, put into the town (%s)", wt.k, wt.role, os.clock() - wt.t, tostring(why))
  return v
end
-- (round 6) for the count pass: a region-less animal that waits for town <k> and kind <role>, put into the town now
F.leadSwapFor = function(S, k, role, why)
  for id, wt in pairs(F.leadWait) do
    if wt.u and wt.k == k and wt.role == role then
      local now = os.clock()
      if leadHeld(wt, now) then return "held" end         -- (round 16, item 2) waits; the count pass makes no other one
      F.leadWait[id] = nil; return F.leadSwap(S, wt, tostring(why) .. holdNote(wt, now))
    end
  end
  return nil
end
-- (lane 89, round 8; research/.../lane_s21_89/design_ownorder.txt) for the merchants module: the animal this module
-- made for a stand-in (with no region, or in the town), when this copy's own order brought the town's own animal for
-- him: taken out, and out of the made list and the waits. Only an animal of F.made is taken (true when it was); the
-- game's own animal is never put into F.made (the count pass takes those first).
F.leadDropMade = function(S, u, why)
  local ua = addr(u); if not ua then return false end
  local idx
  for i = #F.made, 1, -1 do local m = F.made[i]; if m and m.u and addr(m.u) == ua then idx = i; break end end
  if not idx then return false end
  local m = table.remove(F.made, idx)
  for id, wt in pairs(F.leadWait) do if wt.ua == ua or (wt.u and addr(wt.u) == ua) then F.leadWait[id] = nil end end
  local ok, e = pcall(function() S.eng:destroyUnit(u) end)
  bump(ok and "liveLeadOwnTaken" or "liveLeadOwnTakeFail")
  log("livestock %s kind %d: the stand-in's animal (made %s %.2f s before) taken out%s: %s", tostring(m.k), m.role or -1, m.noReg and "with no region" or "in the town", os.clock() - (m.t or os.clock()), ok and "" or (" FAILED (" .. tostring(e) .. ")"), tostring(why))
  return ok
end
-- (lane 89, round 8, r8ctl order 1) a region-less animal of a wait that this copy's own game put into the town (the
-- friend's own order took the stand-in's animal at the trade point as the one it leads: it stood there with no region,
-- as the trade point's own): it is in the town's count now. Its wait ends with no swap, and it is never taken out at
-- the wait's end of life (that was the town's animal then); its F.made entry is a merchant's in the town.
F.leadInTown = function(wt)
  if not (wt and wt.ua and valid(wt.r)) then return false end
  local ok, v = pcall(function() local res = wt.r.residents; local n = #res; for i = 1, n do local u = un(res[i]); if valid(u) and addr(u) == wt.ua then return true end end; return false end)
  return ok and v == true
end
F.leadJoined = function(wt)
  for i = #F.made, 1, -1 do local m = F.made[i]; if m and m.noReg and m.ua == wt.ua then m.noReg = nil; m.merch = true; m.t = os.clock() end end
  F.merchT = F.merchT or {}; F.merchT[wt.k .. ":" .. wt.role] = os.clock()
  bump("liveLeadJoined")
  log("livestock %s kind %d: the stand-in's animal made with no region %.2f s before is in the town by this copy's own game: its wait ends (no swap)", wt.k, wt.role, os.clock() - wt.t)
end
-- (lane 89, round 8) for the merchants module: an own merchant paired with the host's leads an animal of <role> into
-- town <r>: this copy's own game counts it a moment apart from the host's, so the take-back of that kind there waits
-- (liveTakeBack's 10 s merchant guard)
F.merchHold = function(r, role)
  local k = valid(r) and rkey(r); if not k then return false end
  F.merchT = F.merchT or {}; F.merchT[k .. ":" .. role] = os.clock(); bump("liveMerchHold")
  return true
end
-- ... and a wait for a stand-in's animal not made yet (round 2's wait) of town <r> and kind <role>: dropped (the own
-- order's animal is his)
F.leadWaitDropFor = function(r, role)
  local k = valid(r) and rkey(r); if not k then return false end
  for id, wt in pairs(F.leadWait) do if not wt.u and wt.k == k and wt.role == role then F.leadWait[id] = nil; bump("liveLeadWaitOwn"); return true end end
  return false
end
-- the waits: made (round 6: a region-less one put into the town) when the host's count is above this copy's (at its F A
-- line and at this copy's livestock look)
local function leadWaits(S, onlyK)
  if not next(F.leadWait) then return end
  local now = os.clock()
  local Mm = rawget(C, "merch")
  for id, wt in pairs(F.leadWait) do
    if wt.u then
      if not F.leadAlive(wt.u) then F.leadWait[id] = nil; F.leadNoRegDrop(wt.ua); bump("liveLeadNoRegLost")
      elseif F.leadInTown(wt) then F.leadWait[id] = nil; F.leadJoined(wt)     -- (lane 89, round 8)
      elseif (not onlyK or wt.k == onlyK) and valid(wt.r) and hostAbove(wt.r, wt.k, wt.role) then
        if not leadHeld(wt, now) then F.leadWait[id] = nil; F.leadSwap(S, wt, "the host's count" .. holdNote(wt, now)) end   -- (round 16, item 2)
      elseif now - wt.t > (F.cfg.leadWaitMax or 30.0) or not valid(wt.r) then
        -- END OF LIFE: kept while a merchant's line still leads it, else taken out. (round 7, the lead's item 5) No time
        -- cap while led: a player's own order brings a merchant who walks from the map's edge for minutes, and "led"
        -- means the host's line names this animal (the merchants module drops a stand-in's or a delivered animal's hold
        -- 2 s after the host's line no longer names it), so the host has that animal too. The round 6 cap of 120 s took
        -- it out mid-walk (the unit list one short, the merchant walking with no animal here). cfg.leadNoRegMax > 0: a
        -- cap again (tests).
        local held = false
        if Mm and Mm.animalHeld then local okH, h = pcall(Mm.animalHeld, wt.ua); held = okH and h == true end
        local cap = tonumber(F.cfg.leadNoRegMax)
        if not (held and valid(wt.r) and not (cap and cap > 0 and now - wt.t > cap)) then
          F.leadWait[id] = nil
          local okD = pcall(function() S.eng:destroyUnit(wt.u) end)
          F.leadNoRegDrop(wt.ua); bump("liveLeadNoRegGone")
          log("livestock %s kind %d: the stand-in's animal with no region, %.0f s old, never went into the town (the host's count did not rise): taken out (%s)", wt.k, wt.role, now - wt.t, okD and "ok" or "failed")
        end
      end
    elseif now - wt.t > (F.cfg.leadWaitMax or 30.0) or not valid(wt.r) then F.leadWait[id] = nil; bump("liveLeadDropped")
    elseif (not onlyK or wt.k == onlyK) and hostAbove(wt.r, wt.k, wt.role) and not leadHeld(wt, now) then   -- (round 16, item 2)
      F.leadWait[id] = nil
      local pos = wt.pos
      if Mm and Mm.leadPlace then local okL, lp = pcall(Mm.leadPlace, wt.role, wt.r, S); if okL and lp then pos = lp end end   -- where the merchant leads it now
      if leadMake(S, wt.r, wt.role, pos, wt.k) then bump("liveLeadMade"); log("livestock %s kind %d: the stand-in's animal made %.2f s after him, at the host's count", wt.k, wt.role, now - wt.t) end
    end
  end
end
F.leadWaits = leadWaits
F.makeAnimal = function(S, r, role, pos)
  if S.role ~= "friend" or not F.on.livestock or not valid(r) then return nil end
  local k = rkey(r); if not k then return nil end
  if F.on.leadWait ~= false and not hostAbove(r, k, role) then
    if F.on.leadNoRegion ~= false then
      -- (round 6) made now with NO region: the unit list as the host's in the stand-in's tick; the town's count at the rise
      local ok, u = pcall(function() return S.eng:SpawnLivestock(role, pos, nil) end)
      if ok and valid(u) then
        local t, ua = os.clock(), addr(u)
        F.made[#F.made + 1] = { u = u, ua = ua, role = role, k = k, r = r, t = t, merch = true, noReg = true }
        F.leadWait[k .. ":" .. role .. ":" .. tostring(t)] = { r = r, role = role, pos = pos, t = t, k = k, u = u, ua = ua }
        bump("liveLeadNoReg")
        log("livestock %s kind %d: one made with a livestock merchant's stand-in, with no region (into the town at the host's count)", k, role)
        return u
      end
      bump("liveLeadNoRegFailed")
    end
    F.leadWait[k .. ":" .. role .. ":" .. tostring(os.clock())] = { r = r, role = role, pos = pos, t = os.clock(), k = k }; bump("liveLeadWait")
    return nil
  end
  return leadMake(S, r, role, pos, k)
end

-- family marks: a family is its place in the region's list (the rule of the whole mod); a mark is written only when
-- the family at that place lives in the same home as on the host, and only when it differed on two looks in a row
-- (lane 86, round 3) read a family a step, by the same walk rule as the host's (hostFamJob): when the list moved since
-- the last step the region is looked at again from its first family (three times at most; then the rest waits for the
-- next job). A family looked at twice in one job is judged by the same two-looks rule: a look of this job never counts
-- as the earlier one (famSince holds the job's clock).
local function friendFamJob(st)
  if not st.regs then st.regs = liveRegions(F.S, F.exact == true); st.ri = 1; st.i = 0; return false end   -- lane 42: rival towns too (exact mode)
  local R = st.regs[st.ri]; if not R then return true end
  local M = F.host.m[R.k]
  local K = rawget(C, "walk")
  if not M or not valid(R.r) then if K then K.passEnd(st) end; st.ri = st.ri + 1; st.i = 0; return false end
  local fams = R.r.workerFamilies
  if K and K.check(st, fams, famReset, "friendFam") == "drop" then bump("famDropped"); K.passEnd(st); st.ri = st.ri + 1; st.i = 0; return false end
  st.i = st.i + 1
  if st.i > #fams then if K then K.passEnd(st) end; st.ri = st.ri + 1; st.i = 0; return false end
  local i = st.i
  local f = fams[i]
  if K then K.note(st, fams, i, f, K.familyId) end
  local want = M[i]; if not want then return false end
  local home = "-"; local h = f.familyHome
  if valid(h) then local ok, hk = pcall(keyOf, h); if ok then home = hk end end
  if home ~= want.home then bump("famOtherHome"); return false end
  local cs = f.ConsumptionStatus
  for j, p in ipairs(FAM) do
    local w = want.v[j]
    if w then
      local cur = cs[p]; local isB = type(cur) == "boolean"; if isB then cur = cur and 1 or 0 end
      local id = R.k .. ":" .. i .. ":" .. p
      if type(cur) == "number" and cur ~= w then
        -- lane 42: exact mode: on the first look. (lane 64) ... but a difference of one waits 3 s for this copy's
        -- own day step (F.dayRule): the marks are counted by each copy's daily step too (hunger and cold go down a
        -- day without food or fuel, sickness and an injury run out by days).
        local go
        if F.famOff and F.famOff[p] then go = false
        elseif F.exact then go = due(F.famDay, id, w - cur, 1, F.cfg.famWait, os.clock(), st.paused); if not go then bump("fam_dayHeld") end
        else go = st.paused or (F.famSince[id] ~= nil and F.famSince[id] ~= st.clock) end   -- (round 3: not a look of this same job)
        if go then
          F.famSince[id] = nil
          if isB then cs[p] = (w == 1) else cs[p] = w end
          local back = f.ConsumptionStatus[p]; if type(back) == "boolean" then back = back and 1 or 0 end
          if back == w then bump("famFix"); if F.cfg.verbose then log("family %s %d %s %s -> %s", R.k, i, p, tostring(cur), tostring(w)) end
          elseif j > FAM_OLD then F.famOff = F.famOff or {}; F.famOff[p] = true; bump("err"); log("family mark %s is left alone from now: family %d did not take %s (%s)", p, i, tostring(w), tostring(back))
          else F.on.families = false; bump("err"); log("item families switched off: %s of family %d did not take %s (%s)", p, i, tostring(w), tostring(back)) end
        else F.famSince[id] = st.clock end
      else F.famSince[id] = nil; F.famDay[id] = nil end
    end
  end
  return false
end

-- lane 39: the workers of a rival's buildings, as the host has them. A building whose families differ from the host's
-- on two looks at least a second apart (a change on the host reaches this copy a moment later, and this copy's own
-- game may still be moving a family) gets the host's list with the town module's own fixFamilies (the game's
-- unassignFamily / assignFamily / reassignFamily, as for the player's own buildings).
local function workersOf(b)
  local ids = {}; local a = b.assignedFamilyIDs
  for j = 1, #a do local v = a[j]; if type(v) ~= "number" then v = un(v) end; v = math.tointeger(tonumber(v)); if v then ids[#ids + 1] = v end end
  table.sort(ids)
  return ids
end
-- (lane 82, l82i30: a new rival stall set up on the friend 3.15 s after the host's line, both copies at 3 frames a
-- second) host: a rival workplace's worker line sent at once, not at the next pass, when the people module sees a new
-- stall of one of its families (C.people hostRival, right after its V B line): the friend's worker call, which sets
-- that stall up at the host's place, then follows the stall line by one message. Exact mode only, as the pass's line.
function F.pushWorkers(b)
  local S = C.s
  if not (S and S.role == "host" and F.on.rivalWorkers and hostExact() and valid(b)) then return false end
  local okK, k = pcall(keyOf, b); if not okK then return false end
  local e = byKey(k); if not (e and (e.rival or (not e.camp and F.on.ownWorkers ~= false))) then return false end   -- (int7) the lord's own too
  local ids = {}; local a = b.assignedFamilyIDs
  for j = 1, #a do local v = a[j]; if type(v) ~= "number" then v = un(v) end; v = math.tointeger(tonumber(v)); if v then ids[#ids + 1] = v end end
  table.sort(ids)
  local s = (#ids > 0 and table.concat(ids, ",") or "-") .. "/" .. num(tonumber(b.numActiveWorkerFamilies) or 0)
  local L = F.sent[e.k]
  if L and L.w == s then return false end
  -- (lane 89, round 5) the other building of a moved family in the same line (see workPartners)
  local was = L and L.w
  local st = { workers = { e.k .. "=" .. s }, exact = true }
  if L then L.w = s; L.tW = os.clock() end
  -- (lane 89, round 15, the check: l89af day 339, fa zwei:F13 assignedTo / familyStall, a poll limit of 90 ms) this line
  -- dates the building's bw row and the rows of the families it moved, as the pass's send does (F.famNotes): the host's
  -- "F W 68@9460,7300=4,12/2" left here at 017.539 right after its V B line, a friend moved family 12 on it at 017.628,
  -- and the host's dated reads of that family went "-" at 017.344 and the new place only at 017.828 (its rounds). The
  -- notes read the family now, after the game moved it on the host (the list just read names it). Off:
  -- Coop.facts.on.pushNotes = false.
  if F.on.pushNotes ~= false then proofNoteS(b, "bw"); pcall(F.famNotes, b, was, s) end
  if was then local okP, eP = pcall(workPartners, st, e, b, was, s); if not okP then fail("partners " .. e.k, eP) end end
  sendList("F W ", st.workers, ";")
  bump("workersPushed")
  return true
end
-- (lane 64, the lead's call on rel-0.2.9-int6, item 1's diagnostics) l64pin32: rival A2's house 8@9639,7581 got its first
-- workshop (upgrade 110) and its worker family F3 at once on the host; here the house had no worker family at the
-- people module's call (by the equal day-431 rows), and F3 came to work only 43 s later (days 432 to 440); what happened
-- in those 43 s is not seen (that session's log of this rule had used its 20 lines long before; in l64pin34 the same
-- class, 'families before: none', had its family 0.6 s after the call with no line of this rule while it still
-- logged). For a building this copy's people module upgraded in the last 90 s every step of the rule is logged:
-- the host's list against this copy's (once per pair: the same, or how it differs), a gate that keeps the rule off it,
-- and every fix; and (the advisor) a building with no worker line from the host yet is said too, so a silence is not
-- read three ways.
local function upgAgo(k)
  if F.on.workDiag == false then return nil end
  local Pm = rawget(C, "people"); local t = Pm and Pm.upgT and Pm.upgT[k]
  if not t then return nil end
  local ago = os.clock() - t
  if ago >= 0 and ago <= 90 then return ago end
end
F.upgAgo = upgAgo
local function workDiag(sig, fmt, ...)
  F.wDiag = F.wDiag or {}
  if F.wDiag[sig] then return end
  F.wDiag[sig] = true; bump("workDiag"); log(fmt, ...)
end
local function friendWorkers(clock)
  local T = C.town; if not (T and T.fixFamilies) then return end
  F.wSince = F.wSince or {}
  -- (lane 89, round 5, item 1) while the check runs: every list given is logged with the age of the host's line, and
  -- a list that changed here between two looks with no family move of the mod's (coop_town.lua T.famTouch) is this
  -- copy's game's own move: logged (FAMOWN) with the host's list. Counted always (wOwnMove). F.wLast: the last look.
  local Wd = rawget(C, "world"); local proofOn = Wd and Wd.cfg and Wd.cfg.proof
  F.wLast = F.wLast or {}
  -- (lane 64, item 1's diagnostics) a building upgraded here in the last 90 s with no worker line from the host yet
  local Pd = F.on.workDiag ~= false and rawget(C, "people")
  if Pd and Pd.upgT then
    for k in pairs(Pd.upgT) do
      local ago = upgAgo(k)
      if ago and not (F.hostW and F.hostW[k]) then
        local here = "?"
        pcall(function() local e = byKey(k); if e and valid(e.b) then local cur = workersOf(e.b); here = #cur > 0 and table.concat(cur, ",") or "-" end end)
        pcall(workDiag, k .. "|nohost", "workers of %s: no worker line from the host yet, %.1f s after this copy's upgrade call (here %s)", k, ago, here)
      end
    end
  end
  for k, Wt in pairs(F.hostW or {}) do
    local e = byKey(k)
    local own = e and not e.rival and not e.camp and F.on.ownWorkers ~= false
    -- (lane 82, int7) the lord's own building: not while the local player's own action holds it (heldBy: his click is
    -- carried by the town module; the host's line follows it)
    local held = false
    if own and heldBy(e, clock) then F.wSince[k] = nil; own = false; e = nil; held = true; bump("wOwnHeld") end
    -- (lane 64, item 1's diagnostics; merged with lane 82's own-town workers) a building this copy upgraded in the last
    -- 90 s that the rule does not take: why
    local ago = upgAgo(k)
    if ago and not (e and (e.rival or own) and same(e)) then
      pcall(workDiag, k .. "|" .. tostring(Wt.ids) .. "|gate", "workers of %s: the host's %s is not applied here %.1f s after this copy's upgrade call (%s)", k, tostring(Wt.ids), ago,
        held and "held by the local player's own action" or (not e and "not in the index") or (not (e.rival or own) and "neither another lord's nor the player's own") or "not the same building now")
    end
    if e and (e.rival or own) and same(e) then
      local cur = workersOf(e.b)
      local curS = #cur > 0 and table.concat(cur, ",") or "-"
      local act = tonumber(e.b.numActiveWorkerFamilies) or -1
      local lw = F.wLast[k]
      if lw and lw.s ~= curS then
        local tch = T.famTouch and T.famTouch[k]
        if not (tch and tch >= lw.t) then
          bump("wOwnMove")
          if proofOn then log("FAMOWN workers of %s changed here by this copy's game: %s -> %s (the host's %s, its line %.2f s old; no move of the mod's since the look %.2f s ago)", k, lw.s, curS, tostring(Wt.ids), clock - (Wt.t or clock), clock - lw.t) end
        end
      end
      F.wLast[k] = { s = curS, t = clock }
      if ago and curS ~= Wt.ids then pcall(workDiag, k .. "|" .. tostring(Wt.ids) .. "|" .. curS, "workers of %s: the host's %s, here %s, %.1f s after this copy's upgrade call", k, tostring(Wt.ids), curS, ago) end
      if ago and curS == Wt.ids then pcall(workDiag, k .. "|" .. tostring(Wt.ids) .. "|same", "workers of %s: the host's %s, here the same, %.1f s after this copy's upgrade call", k, tostring(Wt.ids), ago) end
      -- (lane 82, l87n) a family the host's list adds that is at work nowhere here: this copy's game is not moving it,
      -- so the second look is not needed; the list is given at once (the family's stall, set up in the same frame on
      -- the host, is set up here by that call: 0.5 to 1 s sooner)
      local idle = false
      -- once per host list of a building: a family this copy's game keeps taking out again (a building over its places
      -- here) goes back by the usual two looks, not every half second
      F.wIdle = F.wIdle or {}
      if curS ~= Wt.ids and Wt.ids ~= "-" and F.cfg.rivalIdleNow ~= false and F.wIdle[k] ~= Wt.ids then
        local have = {}; for _, v in ipairs(cur) do have[v] = true end
        pcall(function()
          local fams = e.b:getRegion().workerFamilies; local nf = #fams
          for x in Wt.ids:gmatch("[^,]+") do
            local fid = math.tointeger(tonumber(x))
            if fid and not have[fid] and fid >= 0 and fid < nf then
              local w = fams[fid + 1].assignedTo
              if not valid(w) then idle = true
              else
                -- (lane 82, int7 item 2; l82j: 1.47 s) a family at work here at a workplace whose host line no longer
                -- lists it: the move is the host's (not this copy's own game), so no second look either
                local okW, kw = pcall(keyOf, w); local Hw = okW and F.hostW[kw]
                if Hw and kw ~= k then
                  local listed = false; for y in tostring(Hw.ids):gmatch("[^,]+") do if math.tointeger(tonumber(y)) == fid then listed = true end end
                  if not listed then idle = true; bump("wMovedNow") end
                end
              end
            end
          end
        end)
      end
      -- (lane 89, after l89e) A RIVAL'S NEW LIST AT ONCE. The host sends a rival building's list when it changed (its AI
      -- moved a family), and the second look waited cfg.rivalWorkWait 0.5 s more: l89e day 423, the rival kiln
      -- 32@10240,8120 went 3 -> 1 on the host and 3 -> 2 -> 1 here, the host's list taken 1.3 s after its change while
      -- this copy's own game had moved one family on its own. A rival's list that came in the last cfg.workFresh s
      -- (0.35) is taken at the first look, once per line; an older one (this copy's own game may have moved first, the
      -- host's word still to come) waits as before. The lord's own buildings keep their wait (cfg.ownWorkWait).
      local freshW = not own and F.on.workFresh ~= false and Wt.t and clock - Wt.t <= (F.cfg.workFresh or 0.35) and not Wt.taken
      if curS == Wt.ids and act == Wt.act then F.wSince[k] = nil
      elseif idle or freshW or (F.wSince[k] and clock - F.wSince[k] >= (own and F.cfg.ownWorkWait or F.cfg.rivalWorkWait)) then   -- lane 42: 0.5 s (was 1 s)
        if freshW then Wt.taken = true; bump("wFreshNow") end
        if idle then bump("wIdleNow"); F.wIdle[k] = Wt.ids end
        if own then bump("wOwnFix") end
        F.wSince[k] = nil
        -- the number of families the building wants (the rival's own setting on the host): without it this copy's
        -- game fills the place again at once (seen: a building the host's rival keeps empty got a family every 2 s)
        if act ~= Wt.act and Wt.act then pcall(function() e.b.numActiveWorkerFamilies = Wt.act end); bump("wActive") end
        local want = {}; if Wt.ids ~= "-" then for x in Wt.ids:gmatch("[^,]+") do want[#want + 1] = math.tointeger(tonumber(x)) end end
        -- (lane 82) STALLS OF THIS COPY'S OWN (coop_x_people.lua): a family put to work here sets no stall up of its own
        local Pm = rawget(C, "people"); local back
        if Pm and Pm.stallHold then local okH, f = pcall(Pm.stallHold, C.s, e.b, want); if okH then back = f end end
        local ok, r = pcall(T.fixFamilies, e.b, want, "facts")
        if back then pcall(back) end
        bump(ok and r == "ok" and "wFix" or "wFail")
        if not (ok and r == "ok") or (F.stats.wFix or 0) <= 20 or ago or proofOn then log("workers of %s set to the host's %s (were %s): %s%s (its line %.2f s old%s)", k, Wt.ids, curS, tostring(ok and r or ("error " .. tostring(r))),
          ago and string.format(" (%.1f s after this copy's upgrade call)", ago) or "", clock - (Wt.t or clock), freshW and ", fresh" or (idle and ", idle" or "")) end
        pcall(function() local c2 = workersOf(e.b); F.wLast[k] = { s = #c2 > 0 and table.concat(c2, ",") or "-", t = os.clock() } end)
      elseif not F.wSince[k] then F.wSince[k] = clock end
    end
  end
end

-- lane 42: the host's market goods of a house to the native DIST (coop_patch.lua P.distSet), which writes them at once
-- and again right after each run of the game's own distribution on this copy. Only a house that is in this copy's
-- building list, still that building and still in a region; everything again when DIST was switched on anew.
-- (lane 89, task 89 item 1; r29final 93@9265,7493) A HOST'S LIST THAT CAME BEFORE ITS BUILDING. A rival's new market
-- stall is set up by this copy's own game 0.35 to 0.73 s after the host's lines for it; the host's F D line (sent with
-- the stall's first entry, then only on change or with a keyframe, 22.5 to 45 s later) found no building here and was
-- dropped from the hand-over list, and a list with no region yet the same. The host's list ("-": empty) never reached
-- DIST, so this copy's own distribution gave the stall goods records the host never had, for up to 45 s (7 daily
-- samples). Now such a list waits (F.dWait) and is tried at every look (4 a second) and in the tick its building comes
-- into this copy's list (addObj, rekey: listedNow), for cfg.distWaitMax s; a list the host still holds then is tried
-- again at its next line or keyframe. Off: Coop.facts.on.distWait = false (the drop of before).
local function friendDist()
  local Pt = patch(); if not (Pt and Pt.distOn and Pt.distOn()) then return end
  if F.dGen ~= Pt.dGen then F.dGen = Pt.dGen; for k in pairs(F.hostD) do F.dDirty[k] = true end end
  local clock = os.clock(); local waitOn = F.on.distWait ~= false
  F.dWait = F.dWait or {}
  for k in pairs(F.dDirty) do
    local e = byKey(k)
    local handed = false
    if e and same(e) then
      local okR, inGame = pcall(function() return valid(e.b.Region) end)
      if okR and inGame then
        local a = addr(e.b)
        if a and Pt.distSet(a, F.hostD[k]) then bump("distSet") end
        handed = true
      end
    end
    if handed or not F.hostD[k] then
      F.dDirty[k] = nil
      local t0 = F.dWait[k]
      if t0 then
        F.dWait[k] = nil
        if handed then
          bump("distWaited"); F.dWaitSaid = (F.dWaitSaid or 0) + 1
          if F.dWaitSaid <= 20 then log("the host's market goods of %s waited %.2f s for the building here: handed over now", k, clock - t0) end
        end
      end
    elseif not waitOn then
      if not e or same(e) then F.dDirty[k] = nil end         -- (the rule of before: no building or no region, dropped)
    elseif not F.dWait[k] then F.dWait[k] = clock; bump("distWait")
    elseif clock - F.dWait[k] > (F.cfg.distWaitMax or 60.0) then
      F.dDirty[k] = nil; F.dWait[k] = nil; bump("distGaveUp")
      if (F.stats.distGaveUp or 0) <= 10 then log("the host's market goods of %s found no building here in %.0f s: tried again at the host's next line", k, F.cfg.distWaitMax or 60.0) end
    end
  end
end

-- A single load restores the save's morning while the host keeps playing. Use
-- the mourning value read on the host's stated day, including across the local
-- day step that will otherwise subtract the same day twice.
-- (lane 64, round 5) does this copy's own game still take a day off a home's mourning at its day change? Not when
-- the native piece holds that step (coop_patch item NM, NOMOURN, on a friend): then the days are the host's alone,
-- its value is written the moment its line comes, and nothing here has to work around this copy's own count.
-- Asked at most once a second (the answer is the native piece's status file).
local function ownMourning()
  local clock = os.clock()
  if F.nmT == nil or clock - F.nmT >= 1.0 then
    F.nmT = clock
    local P = rawget(C, "patch"); local ok, st = pcall(function() return P and P.noMourn and P.noMourn() end)
    local held = ok and st == "on"
    if held ~= F.nmHeld then log("mourning days: %s", held and "this copy's game no longer counts them (NOMOURN on): the host's value is written as it comes" or "this copy's game counts them itself: the one-day rule applies") end
    F.nmHeld = held
  end
  return not F.nmHeld
end
F.ownMourning = ownMourning
local function mournNow(k, value)
  local e = byKey(k)
  if not e and not F.idx and C.town and C.town.findB then
    local t, x, y = parseKey(k)
    local b = C.town.findB(t, x * 10, y * 10, 10)
    if valid(b) then e = {b = b, k = k} end
  end
  if e and same(e) and (liveNow(e) or upgNow(e)) and e.b.mourningPeriod ~= value then e.b.mourningPeriod = value; bump("mourningNow") end
end
local function restoreMourning(k, day)
  local m = F.catchMourning[k]
  if day > m.day then F.catchMourning[k] = nil; return end
  if m.applied == day then return end
  local e = byKey(k)
  if not e and not F.idx and C.town and C.town.findB then
    local t, x, y = parseKey(k)
    local b = C.town.findB(t, x * 10, y * 10, 10)
    if valid(b) then e = {b = b, k = k} end
  end
  if e and same(e) and (liveNow(e) or upgNow(e)) then
    if e.b.mourningPeriod ~= m.value then e.b.mourningPeriod = m.value; bump("mourningRestored") end
    m.applied = day
    if m.value == 0 or (day == m.day and not F.rejoining) then F.catchMourning[k] = nil end
  end
end

-- ---------------------------------------------------------------- friend: store the host's lines
local function onLine(S, w)
  local sub = w[4]; local clock = os.clock()
  if S.replay then F.rejoining = true end
  if sub == "B" then
    for ent in (w[5] or ""):gmatch("[^;]+") do
      local k, rest = ent:match("^(%d+@%-?%d+,%-?%d+)(.*)$")
      if k then
        if rest == "-" then
          F.host.b[k] = nil; F.dirty[k] = nil; F.catchMourning[k] = nil
          F.hostGoneT = F.hostGoneT or {}; F.hostGoneT[k] = clock    -- (lane 89, round 5) F.upgDistNow: a list from before this is old
          if F.dWait and F.dWait[k] then F.dWait[k] = nil; F.dDirty[k] = nil end   -- (lane 89) no longer waited for
          do local Vv = rawget(C, "values"); if Vv and Vv.factsEnd then pcall(Vv.factsEnd, k) end end   -- (lane 87, cure 3) the key back to HW P
          if k:sub(1, 3) == "88@" then
            F.pileGone[k] = clock                              -- the host's pile is gone (exact mode: pilesStep)
            if F.on.pileFast then F.t.piles = -1e9; if F.pileWant then F.pileWant[k] = nil end end   -- lane 76: in the next tick
          end
        else
          local full = rest:sub(1, 1) == "!"; local body = rest:match("|(.*)$") or ""
          local H = F.host.b[k]
          if not H or H.storage then H = { g = {}, v = {}, since = {}, sinceV = {}, new = {}, quiet = 0, phase = math.random(0, 3) }; F.host.b[k] = H end
          if full then H.g = {}; H.full = true end
          H.t = clock; H.fresh = true; F.dirty[k] = true
          local mourning, day
          for code, val in body:gmatch("(%w+)=(%-?[%d%.]+)") do
            local g = tonumber(code); local v = tonumber(val)
            if v then
              v = math.tointeger(v) or v
              if g then H.g[g] = v; H.new[g] = true
              elseif code == "md" then day = v
              else
                H.v[code] = v; H.new[code] = true; if code == "mp" then mourning = v end
                if code == "cn" then H.cnT = (v == 1) and clock or nil end     -- (lane 87) the host's building was finished now
                if code == "wq" then H.wqNew = true end                           -- (lane 87, cure 3) held with this entry's goods
                if code == "cn" and v == 1 then local Vv = rawget(C, "values"); if Vv and Vv.factsEnd then pcall(Vv.factsEnd, k) end end
              end
              bump("items")
            end
          end
          -- (lane 64, the repair rule) the host's animals and oxen lists by kind
          do
            local b2 = "," .. body
            local akS = b2:match(",ak=([%d%.]+)"); if akS then H.akK = kindsParse(akS); H.akT = clock end
            local okS = b2:match(",ok=([%d%.]+)"); if okS then H.okK = kindsParse(okS); H.okT = clock end
            -- (lane 64, per animal) the host's names by slot and its animal space cache
            local nhS = b2:match(",nh=([^,]*)"); if nhS then H.nh = namesParse(nhS); H.nhT = clock end
            local nwS = b2:match(",nw=([^,]*)"); if nwS then H.nw = namesParse(nwS); H.nwT = clock end
            local ncS = b2:match(",nc=(%-?%d+%.%-?%d+%.%-?%d+)")
            if ncS then H.nc = ncS; H.ncN = true end                         -- (lane 89, round 17, item 4) the host's storage counters
            local scS = b2:match(",sc=([%d%.]+)")
            if scS then local t = {}; for v in scS:gmatch("%d+") do t[#t + 1] = tonumber(v) end; if #t == 4 then H.sc = t; H.scT = clock end end
          end
          -- lane 76: a pile's stock is written in the next tick (and a pile this copy does not have yet as it comes)
          if F.on.pileFast and k:sub(1, 3) == "88@" then F.pileWant = F.pileWant or {}; F.pileWant[k] = clock end
          if mourning and day and F.on.values and RULE.mp.on ~= false and (F.rejoining or F.catchMourning[k])
              and not C.hold and valid(S.eng) and ownMourning() then
            F.catchMourning[k] = { value = mourning, day = day }
            restoreMourning(k, S.eng:getDaysTotal())
          elseif mourning and F.on.values and RULE.mp.on ~= false and not C.hold and valid(S.eng) and not ownMourning() then
            -- (lane 64, round 5) NOMOURN: the host's days are written the moment the line is read, also a replayed
            -- line right after a load, before the building pass has its index (sitting rl7: the save's value, a
            -- day old by then, stood for 1.2 s until the pass wrote the host's)
            mournNow(k, mourning)
          end
          -- lane 41 (scene module): this stock is written here soon; the friend's own shown goods follow it
          if body ~= "" then local Qs = rawget(C, "scene"); if Qs and Qs.stockSeen then pcall(Qs.stockSeen, k) end end
        end
      end
    end
  elseif sub == "D" then                                    -- lane 42: a house's market goods (written by the native DIST)
    F.hostD = F.hostD or {}; F.dDirty = F.dDirty or {}
    F.hostDT = F.hostDT or {}
    for k, d in (w[5] or ""):gmatch("(%d+@%-?%d+,%-?%d+)=([%d:,%-]+)") do F.hostD[k] = d; F.dDirty[k] = true; F.hostDT[k] = clock end
    F.t.dist = -1e9                                         -- handed over on the next tick
  elseif sub == "W" then                                    -- lane 39: the workers of a rival's buildings
    F.hostW = F.hostW or {}
    for k, ids, act in (w[5] or ""):gmatch("(%d+@%-?%d+,%-?%d+)=([%d,%-]+)/(%d+)") do F.hostW[k] = { ids = ids, act = tonumber(act), t = clock } end
    F.t.wk = -1e9                                           -- looked at on the next tick
  elseif sub == "L" then
    F.hostL = F.hostL or {}; F.hostLT = F.hostLT or {}
    for k, v in (w[5] or ""):gmatch("(%d+@%-?%d+,%-?%d+)=(%-?%d+)") do F.hostL[k] = tonumber(v); F.hostLT[k] = clock end
    F.t.lv = -1e9                                           -- apply at once
  elseif sub == "X" then
    local v = w[5] == "1"
    if F.hostExact ~= v then log("the host %s", v and "sends every building's stock (exact mode)" or "no longer sends every building's stock") end
    setHostExact(v); F.t.xSilent = 0
  elseif sub == "A" then
    local k = w[5]; if not k then return end
    local t = {}
    for role, n in (w[6] or ""):gmatch("(%d+)=(%d+)") do t[tonumber(role)] = tonumber(n) end
    local old = F.host.a[k]
    F.host.a[k] = t
    -- (lane 89, round 16, item 2) the kinds whose count rose in this line (otherShort)
    if old then local R = F.hostRiseT[k] or {}; F.hostRiseT[k] = R; for role, n in pairs(t) do if n > (old[role] or 0) then R[role] = os.clock() end end end
    if F.leadWait and next(F.leadWait) then pcall(F.leadWaits, S, k) end                      -- (lane 89, round 2)
  elseif sub == "P" then                                    -- (lane 89, round 2) a region's problems count changed on the host
    if F.on.problems ~= false and valid(S.eng) and not C.hold then
      local arr = S.eng.regions
      for k, n in (w[5] or ""):gmatch("([^;=]+)=(%d+)") do
        for i = 1, #arr do
          local r = un(arr[i])
          if valid(r) and rkey(r) == k then
            local okU = pcall(function() r:updateProblems() end)
            bump(okU and "probUpdate" or "probFail")
            local okN, have = pcall(function() return #r.problems end)
            if okN and have ~= tonumber(n) then bump("probDiffer"); F.probSaid = F.probSaid or {}; if not F.probSaid[k .. "=" .. n] then F.probSaid[k .. "=" .. n] = true; log("problems of %s: the host's %s, here %s after updateProblems (its inputs differ)", k, n, tostring(have)) end end
            break
          end
        end
      end
    end
  elseif sub == "N" then
    local k = w[5]; if not k then return end
    F.host.n = F.host.n or {}; F.host.n[k] = homelessParse(w[6] or "-")
  elseif sub == "M" then
    local k = w[5]; if not k then return end
    local M = F.host.m[k]; if not M then M = {}; F.host.m[k] = M end
    for ent in (w[6] or ""):gmatch("[^;]+") do
      local parts = {}; for x in ent:gmatch("[^:]+") do parts[#parts + 1] = x end
      local i = tonumber(parts[1])
      if i and #parts >= 2 + #FAM then
        local v = {}; for j = 1, #FAM do v[j] = tonumber(parts[1 + j]) end
        M[i] = { v = v, home = parts[2 + #FAM] }
      end
    end
  else bump("unknown") end
end

-- this copy's exact mode follows the host's word and the native switch (called each tick, and at once when "F X 1"
-- arrives: see setHostExact)
exactSwitch = function(clock)
  local ex = friendExact()
  if ex ~= F.exact then
    F.exact = ex
    if ex then
      F.regd = {}; F.exactAt = clock; F.dumpSeen = {}
      for _, H in pairs(F.host.b) do if H.storage then H.storage = nil; H.full = nil end end   -- (entries the storage rule made for itself)
      log("exact mode ON: the native switch holds every building's stock; amounts are written exactly as the host has them")
    else log("exact mode OFF: back to margin, settle time and moving goods (host exact: %s)", tostring(F.hostExact)) end
    if F.t then F.t.apply = 0; F.t.reg = 0 end
  end
  return ex
end

-- (lane 76, task 76e) friend, exact mode: the buildings the host has just sent (F.dirty) are written in this tick, all
-- goods of a building in one step, instead of by a quick pass that waits while a full pass is being worked through.
-- The full pass still looks at every building every second; a write it planned before takes the host's amount as it
-- stands when it writes (doOp).
local function friendFast(clock)
  local st = { keys = {}, ops = {}, clock = clock, paused = A.isPaused() and true or false, exact = true, quick = true, n = 1, i = 0 }
  local inK = {}
  for k in pairs(F.dirty) do st.keys[#st.keys + 1] = k; inK[k] = true end
  F.dirty = {}
  -- (lane 87, round 6) host's lines waiting for their building here: tried again (a few a tick), dropped after
  -- cfg.keyWaitMax s (the full pass still takes them)
  if F.keyWait and next(F.keyWait) then
    local n = 0
    for k, t0 in pairs(F.keyWait) do
      if clock - t0 > (F.cfg.keyWaitMax or 3.0) or not F.host.b[k] then F.keyWait[k] = nil; bump("keyWaitGaveUp")
      elseif not inK[k] and n < (F.cfg.keyWaitPerTick or 8) then st.keys[#st.keys + 1] = k; inK[k] = true; n = n + 1 end
    end
  end
  for _, k in ipairs(st.keys) do
    local ok, err = pcall(evalBuilding, st, k)
    if not ok then fail("fast apply " .. k, err) end
  end
  table.sort(st.ops, function(x, y) if x.k ~= y.k then return x.k < y.k end; if x.g ~= y.g then return x.g < y.g end; return x.d < y.d end)
  for _, op in ipairs(st.ops) do
    local ok, err = pcall(doOp, op, clock)
    if not ok then fail("fast write " .. op.k .. " good " .. op.g, err) end
  end
  for _, k in ipairs(st.keys) do wqHold(k) end               -- (lane 87, cure 3) the work of each entry, in this tick
  goodsHint()                                                -- (lane 87, round 3: G1) their goods read by the scene module now
  if st.miss then needIndex(clock, true) end
  bump("fastApplied", #st.keys)
end
-- (lane 64, the lead's list of the night, item 2) A RIVAL'S BUILDING THE PEOPLE MODULE HAS JUST MADE HERE (its site):
-- into the list in that tick, and the host's values written in that tick when they came already. In l64d9 such a site
-- stood at the game's own priority 4 from its first frame until its native record came (0.12 s) and the write after
-- it: 1 of 20 new rival buildings had a priority the host never had, for 0.15 s. Called by coop_x_people.lua
-- finishJob. Off: Coop.facts.on.newHere = false (and with newAtOnce).
function F.newHere(b)
  if not (F.on.newAtOnce and F.on.newHere ~= false and F.exact and F.S and F.S.role == "friend" and valid(b)) then return false end
  local X = F.idx; if not (X and X.list) then return false end
  local a = addr(b); if not a then return false end
  local e = entryAt(X, a) or addObj(X, b, a)
  if not e or e.dup then return false end
  bump("newHere")
  -- (lane 89) the host's market goods of it, when they came first, handed over in this call (listedNow marked them)
  if F.on.dist and F.hostD and F.hostD[e.k] and F.t and F.t.dist == -1e9 then
    F.t.dist = os.clock(); local okD, errD = pcall(friendDist); if not okD then fail("new here dist " .. e.k, errD) end
  end
  if F.host.b[e.k] and F.cfg.fastFriend and F.on.stock then
    F.dirty[e.k] = true
    local ok, err = pcall(friendFast, os.clock())
    if not ok then fail("new here " .. e.k, err) end
    return true
  end
  return false
end
-- (lane 89, round 5, item 2) THE UPGRADE'S MARKET GOODS FIRST. l89j day 410: the people module began a rival's house
-- upgrade here at 715.853 (BeginUpgrade(2)); the game turned the building into 8@9461,6964 a frame later, and its
-- first row there had the old house's 4 market goods records while the host's new key had 5 from its start (the
-- host's F D line for 8@ had come at about 715.75; it was handed over at 716.035, after this copy's rename, and
-- the check's read of that tick came first: 17|0|4 against 17|0|5). The rename's tick is no help: which module runs
-- first differs from one start of the game to the next. Now, in the upgrade call's own tick, the host's market
-- goods of a key at this building's place under another type (the upgrade's new name: one only) go to DIST for this
-- building at once (DIST writes by address, whatever the name): the frame the type changes in already has them.
-- A host list for the old name only (no new one yet) is left as it is. Off: Coop.facts.on.upgDistFirst = false.
function F.upgDistNow(b)
  if not (F.exact and F.S and F.S.role == "friend" and valid(b)) then return false end
  local a = addr(b); if not a then return false end
  if F.on.upgDistFirst ~= false and F.on.dist and F.hostD and F.idx then
    pcall(function()
      local e0; for _, e in ipairs(F.idx.list) do if e.b == b or addr(e.b) == a then e0 = e; break end end
      if not (e0 and e0.x) then return end
      local hit, n = nil, 0
      local okT, tNow = pcall(A.btype, b); if not okT then tNow = e0.t end
      for hk in pairs(F.hostD) do
        local t, x, y = parseKey(hk)
        -- (l89k day 404: the house 8@9639,7581's second upgrade (an artisan change, no new type) found the host's list of
        -- its FIRST name, 3@9639,7581, kept since the host said "no longer sent" for it, and handed that old list over)
        local current = (F.hostDT and F.hostDT[hk] or -1) > (F.hostGoneT and F.hostGoneT[hk] or -1)
        if t and t ~= e0.t and t ~= tNow and current and not (F.idx.map and F.idx.map[hk]) and math.abs(x - e0.x) <= 1 and math.abs(y - e0.y) <= 1 then hit = hk; n = n + 1 end
      end
      if n ~= 1 then if n > 1 then bump("upgDistMany") end; return end
      local Pt = patch()
      if Pt and Pt.distOn and Pt.distOn() and Pt.distSet and Pt.distSet(a, F.hostD[hit]) then
        bump("upgDistFirst"); log("the host's market goods of %s (the upgrade's new name) handed over to %s in the upgrade call's tick", hit, tostring(e0.k))
      end
    end)
  end
  return true
end
-- (lane 76, task 76e) A BUILDING'S STORAGE COUNTERS AFTER AN UPGRADE STARTED HERE. Sessions l76w and l76y, the same
-- rival storehouse twice (72 becomes 99): the people module's BeginUpgrade here left numStoredGeneric at 127 and 161,
-- values the host never had (the host: 126 then 125; 162 then 160), with every good equal, until this module's next
-- write to it 1.8 s and 0.44 s later (a write recounts). The upgrade's use of materials ends in no recount here (the
-- native switch puts the goods back). So a building whose upgrade starts on this copy (the people module for a
-- rival's, the town module for a player's) gets the same write of amount 0 the registration makes (the game's
-- addToInventory recounts the three counters from the goods as they stand) in that tick and in every tick for 2 s;
-- after a town action of the upgrade kinds every building being upgraded here is taken in for 2 s. Writes no amount.
F.recountList = F.recountList or {}
function F.recountSoon(b, secs)
  if not (F.exact and F.S and F.S.role == "friend") or not valid(b) then return false end
  local a = addr(b); if not a then return false end
  -- (task 76e round 3) an upgrade started here can change the building's type (72 becomes 99): its list entry is
  -- renamed in this tick and the host's values under the new name, if they came already, are written in this tick
  -- (probe k76a: without it the friend waited for its next pass, 0.75 s after its own change)
  if F.cfg.rekey and F.idx then
    for _, e in ipairs(F.idx.list) do
      if e.b == b or addr(e.b) == a then
        if rekey(e) and F.host.b[e.k] then F.dirty[e.k] = true end
        break
      end
    end
  end
  -- (lane 87, round 6) the host's names at this building's place under another type (its upgrade's new name, whose
  -- line may have come before this call): tried in every tick for cfg.keyWaitMax s from now
  if F.on.keyWait ~= false and F.keyWait and F.idx then
    local e0; for _, e in ipairs(F.idx.list) do if e.b == b then e0 = e; break end end
    if e0 and e0.x then
      for hk in pairs(F.host.b) do
        local t, x, y = parseKey(hk)
        if t and t ~= e0.t and math.abs(x - e0.x) <= 1 and math.abs(y - e0.y) <= 1 and not F.idx.map[hk] then F.keyWait[hk] = os.clock(); bump("keyWaitArmed") end
      end
    end
  end
  pcall(F.upgDistNow, b)                                    -- (lane 89, round 5) the upgrade's market goods first
  local x = F.recountList[a]
  if not x then x = { b = b, n = 0 }; F.recountList[a] = x end
  x.untilC = math.max(x.untilC or 0, os.clock() + (secs or 2.0))
  local ok = pcall(put, b, 16, 0)
  if ok then x.n = x.n + 1; bump("upgRecount") else bump("upgRecountFailed") end
  return ok
end
function F.recountUpgrading(secs)
  if not (F.exact and F.S and F.S.role == "friend") then return false end
  F.recountScanUntil = math.max(F.recountScanUntil or 0, os.clock() + (secs or 2.0))
  return true
end
-- (lane 76, task 76e) A FAMILY'S MARKS AT THIS COPY'S OWN DAY CHANGE. Sessions l76w to l76b: 11 to 18 readings of a
-- rival family's hunger a session (fc ConsumptionStatus.hunger, "stale"): at the day sample the friend showed 2 where
-- the host had had 1 for the whole day; 0.13 s later the facts module wrote 1. This copy's own day step had changed
-- the mark (a day without food here), the host's had not. The rule for a difference of one (F.dayRule, lane 64) waits
-- because this copy's day step may still come; at this copy's own day change it HAS come and will not come again that
-- day. So in the tick this copy's day changes every followed family (the player's and, in exact mode, the rivals')
-- gets the host's last word for each mark at once. A host whose own step changed the mark too sends it within 0.5 s;
-- until then the friend shows the host's value of before its day change (held by the host until a moment ago).
local function famDayChange(S, clock)
  local okD, day = pcall(function() return S.eng:getDaysTotal() end)
  if not okD or type(day) ~= "number" then return end
  local last = F.famDayLast; F.famDayLast = day
  if not last or last == day or (F.famOff and F.famOff.all) then return end
  local n, w0 = 0, 0
  for _, R in ipairs(liveRegions(S, F.exact == true)) do
    local M = F.host.m[R.k]
    if M and valid(R.r) then
      local fams = R.r.workerFamilies
      for i = 1, #fams do
        local want = M[i]; local f = fams[i]
        if want and f then
          local home = "-"; local h = f.familyHome
          if valid(h) then local ok, hk = pcall(keyOf, h); if ok then home = hk end end
          if home == want.home then
            local cs = f.ConsumptionStatus
            for j, p in ipairs(FAM) do
              local w = want.v[j]
              if w and not (F.famOff and F.famOff[p]) then
                local cur = cs[p]; local isB = type(cur) == "boolean"; if isB then cur = cur and 1 or 0 end
                if type(cur) == "number" and cur ~= w then
                  if isB then cs[p] = (w == 1) else cs[p] = w end
                  local id = R.k .. ":" .. i .. ":" .. p
                  F.famSince[id] = nil; F.famDay[id] = nil; n = n + 1
                  if math.abs(w - cur) > 1 then w0 = w0 + 1 end
                end
              end
            end
          end
        end
      end
    end
  end
  if n > 0 then bump("famDayFix", n); log("families: %d mark(s) set back to the host's at this copy's day change (day %d; %d by more than one)", n, day, w0) end
end
-- (task 76e) for the world module, at the start of its tick on a friend: the same, before any of its reads (session
-- l7d: two readings showed this copy's own day step in the one read the world module made before the facts module)
function F.famDayNow(S)
  if not (S and S.role == "friend" and F.on.families and next(F.host.m) ~= nil and F.S == S) then return end
  timed("famDayChange", famDayChange, S, os.clock())
end
local function recountStep(S, clock)
  if F.recountScanUntil and clock < F.recountScanUntil then
    local arr = S.eng.buildingArr
    for i = 1, #arr do
      local b = un(arr[i])
      if valid(b) then
        local ok, u = pcall(function() return b.isBeingUpgraded end)
        local a = ok and u and addr(b)
        if a and not F.recountList[a] then F.recountList[a] = { b = b, n = 0, untilC = clock + 2.0 } end
      end
    end
  elseif F.recountScanUntil then F.recountScanUntil = nil end
  for a, x in pairs(F.recountList) do
    if clock > x.untilC or not valid(x.b) or not F.exact then
      if x.n > 0 then bump("upgRecountDone") end
      F.recountList[a] = nil
    else
      local ok = pcall(put, x.b, 16, 0)
      if ok then x.n = x.n + 1; bump("upgRecount") else bump("upgRecountFailed") end
    end
  end
end
-- (lane 64, item 2) the list's end looked at for buildings the game made (see friendTick: twice a tick)
local function tailLook(S)
  local okN, n = pcall(function() return #S.eng.buildingArr end)
  if okN and type(n) == "number" then
    if F.tailW == S.worlds and n > 0 then
      local from = math.max(1, n - TAIL_LOOK + 1)
      if F.tailN and n > F.tailN and n - F.tailN <= 8 then from = math.min(from, F.tailN + 1) end
      if F.on.tailEvery == false and not (F.tailN and n > F.tailN) then from = n + 1 end      -- (the rule of before: only when it grew)
      pcall(function()
        local arr = S.eng.buildingArr
        local X = F.idx; local byA = byAddrOf(X)
        for i = from, math.min(n, #arr) do
          local b = un(arr[i]); local a = valid(b) and addr(b)
          if a and not (byA[a] and entryAt(X, a)) and not (X.skip and (X.skip[a] or 0) >= 3) then
            local e = addObj(X, b, a)
            if e and not e.dup then bump("newTail"); if F.host.b[e.k] then F.dirty[e.k] = true end end
          end
        end
      end)
    end
    F.tailN = n; F.tailW = S.worlds
  end
end
-- (lane 64, item 4 of the lead's calls for 0.2.9: THE FRIEND'S OWN ANIMAL LOSS; design_oxhold.txt) the game's
-- livestock runaway (4c64ee0, from TemporalComponent::updateDay): a home-less animal of a town counts a day at each day
-- change (SMUnit.livestockRunawayTimer, a reflected byte) and runs away at 30: it is marked for destruction and the
-- engine's next tick takes it out, with no body. Each copy counted its own days: l64ol2 (a friend's timer written to
-- 29): the friend's game took zwei's horse Jorg out while the host kept him, and the count rule made a stand-in 3.4 s
-- later (lane 83's run 35h, twice with oxen). A friend keeps every unit's timer at RUNAWAY_CAP or below, looked at every
-- 0.5 s from the first tick of a world (a day adds 1; a load's catch-up runs a few days fast: 25 leaves 4 days), so its
-- game never runs an animal away by itself. The host's game does; the host's next look (1 s) tells it as an animal gone
-- without a body (E AG), and the events module takes the host's animal of that name out here. Not in exact mode only:
-- a save can load with a timer near 30. Counted (runawayHeld). Switch Coop.facts.on.runawayHold.
-- (the advisor) only the roles the host's E AG line tells (the events module's animalKillable, not wild): RUNAWAY_TOLD;
-- (the lead's call on rel-0.2.9-int6, item 3) the young too, lamb 11 and calf 22: the host tells their runaway as an E AG
-- line marked "run" (each copy's own game still grows its own young). And a friend whose host was heard in
-- this world (exact mode on) and then went silent (exact mode released) plays on alone: its own game runs its animals
-- away again; before the host is first heard in a world (a load's catch-up) the hold is on.
local RUNAWAY_CAP = 25
local RUNAWAY_TOLD = { [9] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true, [19] = true, [21] = true, [22] = true }
local function runawayHold(S, clock)
  if F.on.runawayHold == false or S.role ~= "friend" or not valid(S.eng) then return end
  if F.t.runaway and clock - F.t.runaway < 0.5 then return end
  F.t.runaway = clock
  if F.hostExact == true then F.t.runawayHost = true
  elseif F.t.runawayHost then
    if not F.t.runawayAlone then F.t.runawayAlone = true; log("runaway: the host went silent (exact mode released): this copy's own game runs its animals away again") end
    return
  end
  F.t.runawayAlone = nil
  local n = 0
  pcall(function()
    local ua = S.eng.unitArr; local m = #ua
    for i = 1, m do
      local u = un(ua[i])
      if valid(u) then
        local ok, v = pcall(function() return tonumber(u.livestockRunawayTimer) end)
        if ok and v and v > RUNAWAY_CAP then
          local okR, role = pcall(function() return tonumber(u.currentUnitRole) end)
          if okR and RUNAWAY_TOLD[role] and pcall(function() u.livestockRunawayTimer = RUNAWAY_CAP end) then n = n + 1 end
        end
      end
    end
  end)
  if n > 0 then
    bump("runawayHeld", n)
    if (F.t.runawaySaid or 0) < 5 then F.t.runawaySaid = (F.t.runawaySaid or 0) + 1; log("runaway: %d animal(s) of this copy held at %d days home-less (the host's game runs an animal away, its line takes it out here)", n, RUNAWAY_CAP) end
  end
end
F.runawayHold = runawayHold
local function friendTick(S, clock)
  if rawget(C, "hold") then return end                     -- a join or repair is loading a save
  pcall(runawayHold, S, clock)
  local cfg = F.cfg
  wrapTown()
  -- exact mode: on while the host sends every building's stock AND the native switch is on in this copy.
  -- The host repeats "F X 1" every cfg.exactEvery s; when it has not come for cfg.exactStale s the host is taken to
  -- be gone and the switch is released (coop_patch switches GOODS off when P.hostExact is no longer true).
  -- The silence is counted in this copy's own ticks, at most a second per tick: when this copy itself stood still
  -- for a while (a long console call, a hitch) the host's lines are waiting to be read and that is not silence.
  F.t.xSilent = (F.t.xSilent or 0) + math.min(math.max(clock - (F.t.xTick or clock), 0), 1.0); F.t.xTick = clock
  if F.hostExact == true and F.t.xSilent > cfg.exactStale then
    log("nothing from the host for %.0f s: exact mode is released, this copy's own game moves its stock again", F.t.xSilent)
    setHostExact(nil)
  end
  local ex = exactSwitch(clock)
  -- (rl3: the gap still held the value of before the load, so the catch-up was taken to be over at the first tick and
  --  the next day's mourning waited out the 3 s day rule: 2.986 s behind the host. Only a gap measured in this world counts.)
  if F.rejoining and not S.replay and S.clockGap and S.clockGap ~= F.gap0 and math.abs(S.clockGap) <= 0.02 then F.rejoining = nil end
  if next(F.catchMourning) and valid(S.eng) then
    if not ownMourning() then F.catchMourning = {}       -- (NOMOURN came on meanwhile: nothing to work around)
    else
      local day = S.eng:getDaysTotal()
      for k in pairs(F.catchMourning) do restoreMourning(k, day) end
    end
  end
  -- (lane 64, task 64d) a new building in the list in the tick the native table shows it (see addNew): the host's values
  -- for it, when they came first, are written in this tick (friendFast)
  -- (lane 64, the lead's list of the night, item 2) the buildings the game itself made in this frame (sitting l64d10: a
  -- rival house's lot made by the people module brings its plot pieces, 91 and 93, a moment later, which no make job
  -- names): the list's new tail, read when its length grew by a few (never past its end), in the tick they came; the
  -- native record (below) is the way for the rest
  -- (item 2's residue after 0.2.7: l64d11's 93@9265,7493 came in a tick in which another building left the list, so
  -- the length did not grow, and its native record came 0.27 s later) the list's last TAIL_LOOK entries are looked at
  -- in every tick, the length grown or not, and the whole new part when it grew by up to 8 (never past the end): an
  -- address the list does not hold is taken in (an address that made no entry three times is left, as addNew does)
  if ex and F.idx and F.on.newAtOnce and F.on.newTail ~= false then tailLook(S) end
  if ex and F.idx and F.on.newAtOnce then
    local Ns = rawget(C, "snap"); local ch = Ns and Ns.takeChanged and Ns.takeChanged()
    if ch then
      for a in pairs(ch) do
        local e = addNew(F.idx, a)
        if e and not e.dup and F.host.b[e.k] then F.dirty[e.k] = true end
      end
    end
  end
  if ex and F.idx and clock - (F.t.idxN or 0) >= cfg.exactIndexAge then        -- a new building: seen within a second
    F.t.idxN = clock
    local okN, n = pcall(function() return #S.eng.buildingArr end)
    if okN and n ~= F.idx.n then needIndex(clock, true) end
  end
  needIndex(clock, false)
  if ex and F.idx and (F.regIdx ~= F.idx or clock - (F.t.reg or 0) >= 5.0) then
    if addJob("register", regJob, {}) then F.regIdx = F.idx; F.t.reg = clock end
  end
  if ex and F.on.pileFast and F.idx then timed("friendPiles", friendPiles, S, clock) end                 -- lane 76
  if ex and (F.recountScanUntil or next(F.recountList)) then timed("recount", recountStep, S, clock) end   -- (task 76e)
  if ex and clock - (F.t.piles or 0) >= 1.0 then F.t.piles = clock; timed("piles", pilesStep, S, clock) end
  if clock - F.t.prune >= 2.0 then
    F.t.prune = clock
    local keep = {}; for _, h in ipairs(F.holds) do if clock - h.at < 10.0 then keep[#keep + 1] = h end end
    F.holds = keep
    for k, t in pairs(F.holdR) do if clock - t > 10.0 then F.holdR[k] = nil end end
  end
  if ex and cfg.fastFriend and F.on.stock and F.idx and (next(F.dirty) ~= nil or (F.keyWait and next(F.keyWait) ~= nil)) then timed("friendFast", friendFast, clock) end   -- (task 76e; round 6: waiting names)
  if (F.on.stock or F.on.values) and F.idx and next(F.host.b) ~= nil then
    if clock - F.t.apply >= cfg.applyEvery then
      if addJob("friendPass", friendPassJob, {}) then F.t.apply = clock; F.t.quick = clock end
    elseif next(F.dirty) ~= nil and clock - F.t.quick >= cfg.quickEvery then
      if addJob("friendPass", friendPassJob, { quick = true }) then F.t.quick = clock end
    end
  end
  if F.on.livestock and #F.made > 0 and next(F.host.a) ~= nil then local okW, eW = pcall(liveWatch, S); if not okW then bump("liveWatchErr"); F.lastErr = tostring(eW) end end
  if F.on.livestock and next(F.host.a) ~= nil and clock - F.t.live >= (F.exact == true and cfg.exactLiveEvery or cfg.liveEvery) then F.t.live = clock; timed("friendLive", liveApply, S, clock); if F.on.leadHold ~= false then F.t.leadW = -1e9 end end   -- (round 16, item 2: a held put-in in this tick)
  if F.on.livestock and F.leadWait and next(F.leadWait) and F.leadWaits and clock - (F.t.leadW or -1e9) >= 0.25 then F.t.leadW = clock; timed("leadWaits", F.leadWaits, S) end   -- (lane 89, round 2)
  if F.on.livestock and F.on.repair ~= false and next(F.host.a) ~= nil then timed("friendRepair", liveRepair, S, clock) end   -- (lane 64) the repair rule
  if F.on.levels and F.idx and F.hostL and next(F.hostL) ~= nil and clock - (F.t.lv or -1e9) >= 1.0 then F.t.lv = clock; timed("friendLevels", friendLevels, clock) end
  if ex and F.on.dist and F.idx and F.hostD and next(F.hostD) ~= nil and clock - (F.t.dist or -1e9) >= 0.25 then F.t.dist = clock; timed("friendDist", friendDist) end   -- lane 42
  if ex and F.on.rivalWorkers and F.idx and F.hostW and next(F.hostW) ~= nil and clock - (F.t.wk or -1e9) >= 0.5 then F.t.wk = clock; timed("friendWorkers", friendWorkers, clock) end
  if F.on.families and next(F.host.m) ~= nil then timed("famDayChange", famDayChange, S, clock) end   -- (task 76e)
  if F.on.families and next(F.host.m) ~= nil and clock - F.t.fam >= (F.exact and cfg.exactFamEvery or cfg.famEvery) then   -- lane 42: 1 s in exact mode
    if addJob("friendFam", friendFamJob, { clock = clock, paused = A.isPaused() and true or false }) then F.t.fam = clock end
  end
  -- (item 2's residue, step 2: sitting l64d12, the friend's two plot pieces came at the list's END, yet after this
  -- tick's first look: made in this tick, after it; in l64d12 right after friendWorkers set a rival house's workers)
  -- the list's end is looked at again at the end of the tick; what it takes in gets the host's values in this tick.
  -- Off: Coop.facts.on.tailAgain = false.
  if ex and F.idx and F.on.newAtOnce and F.on.newTail ~= false and F.on.tailAgain ~= false then
    local n0 = F.stats.newTail or 0
    tailLook(S)
    if (F.stats.newTail or 0) > n0 then
      bump("tailAgain")
      if cfg.fastFriend and F.on.stock and next(F.dirty) ~= nil then timed("friendFast", friendFast, clock) end
      -- (lane 89) and the host's market goods of what it took in, in this tick too (listedNow marked them)
      if F.on.dist and F.hostD and F.t.dist == -1e9 then F.t.dist = clock; timed("friendDist", friendDist) end
    end
  end
end

-- ---------------------------------------------------------------- plug-in
-- one line a minute: what was sent or corrected and what it cost (the report's numbers come from these lines)
local function costLine(S, clock)
  local st = F.stats; local dt = clock - F.t.log; F.t.log = clock
  local P = F.prev or {}; local function d(k) return (st[k] or 0) - (P[k] or 0) end
  local ticks = d("ticks")
  local line
  if S.role == "host" then
    line = string.format("host, last %.0f s: %d lines, %d bytes (%.0f B/s, %.2f lines/s), %d passes, %d building entries", dt, d("sent"), d("bytes"), d("bytes") / dt, d("sent") / dt, d("passes"), d("entries"))
    -- (lane 89) how long a pass took (its first step to its end), and its sends before its end (cfg.passFlush)
    line = line .. string.format(" (a pass %.2f s on average, longest %.2f s; sends within a pass %d; moved ahead by hostFast %d)", d("passSecs") / math.max(1, d("passes")), st.passMax or 0, d("passFlushes"), d("fastOrder"))
  else
    line = string.format("friend, last %.0f s: %d lines in (%d bytes), %d items; stock: %d corrections of %d units (%d of 1 or 2 units), waiting on storage %d; values %d; families %d; livestock +%d -%d; corrections undoing the one before within 20 s: %d (within 3 s: %d); held %d; skipped looks %d; at arrival: stock %d of %d differed (%d over the margin, sum %d units, largest %d), values %d of %d",
      dt, d("in"), d("inBytes"), d("items"), d("stockFix"), d("stockUnits"), d("stockSmall"), d("stockWait"), d("valFix"), d("famFix"), d("liveMade"), d("liveRemoved"), d("flips"), d("flipsFast"), d("held"), d("skipped"),
      d("stock_inDiff"), d("stock_in"), d("stock_inOver"), d("stock_inSum"), st.stock_inMax or 0, d("val_inDiff"), d("val_in"))
    line = line .. string.format("; (lane 89) worker lists taken fresh %d, upgrade states read again %d, upgrade values from a fresh state %d; problems worked out again %d (still differing %d); led animals waiting %d, made at the host's count %d, dropped %d", d("wFreshNow"), d("upgRefresh"), d("upgFreshNow"), d("probUpdate"), d("probDiffer"), d("liveLeadWait"), d("liveLeadMade"), d("liveLeadDropped"))
    if F.exact then line = line .. string.format("; EXACT mode: %d writes of %d units, %d buildings registered, piles removed %d", d("exactFix"), d("exactUnits"), st.registered or 0, st.pilesGone or 0) end
  end
  if S.role == "host" and F.sentX == true then line = line .. "; exact mode: every building's stock is sent" end
  log("%s | tick: %.3f ms mean over %d ticks, longest %.1f ms | errors %d", line, ticks > 0 and d("tickMs") / ticks or 0, ticks, st.tickMax or 0, st.err or 0)
  st.tickMax = 0; st.stock_inMax = 0; st.passMax = 0
  F.prev = {}; for k, v in pairs(st) do F.prev[k] = v end
end

-- (lane 83) F.burnLive(): this copy writes the host's fuel values (exact mode, the values on, the rules refueled and
-- refuelDay not switched off): the condition for NOBURN (coop_patch.lua), which stops this copy's own day burn
F.burnLive = function()
  return F.exact == true and F.on.values == true and RULE.rf ~= nil and RULE.rf.on ~= false and RULE.rd ~= nil and RULE.rd.on ~= false
end
-- (lane 83, test only: cfg.burnTrace) every change of a fuel building's refueled flag between two ticks, "own" (this
-- copy's game) or "ours" (the rule's write, logged where it is made): trace RF own|ours <bkey> <old> -> <new> day=<d>
local function burnTrace(S)
  if not (F.cfg.burnTrace and F.idx and F.idx.map) then return end
  F.bt = F.bt or {}
  local d = -1; pcall(function() d = S.eng:getDaysTotal() end)
  for k, e in pairs(F.idx.map) do
    if e.res and valid(e.b) then
      local ok, v = pcall(function() return e.b.refueled and 1 or 0 end)
      if ok then
        local was = F.bt[k]; F.bt[k] = v
        if was ~= nil and was ~= v then log("trace RF own %s %d -> %d day=%s", k, was, v, tostring(d)) end
      end
    end
  end
end
F.burnTraceTick = burnTrace
local function tick(S, clock)
  if S.role ~= "host" and S.role ~= "friend" then return end
  if F.cfg.burnTrace then pcall(burnTrace, S) end
  local t0 = os.clock()
  fresh(S)
  F.me = addr(S.p1)
  if not F.me then return end
  if S.role == "host" then hostTick(S, clock) else friendTick(S, clock) end
  local frame = (clock - (F.t.tick or clock)) * 1000; F.t.tick = clock
  runJobs(math.min(F.cfg.budgetMax, math.max(F.cfg.budgetMs, frame * F.cfg.budgetShare)) / 1000)
  if S.role == "host" then passFlush(os.clock()) end                                    -- (lane 89)
  local ms = (os.clock() - t0) * 1000
  bump("ticks"); bump("tickMs", ms); if ms > (F.stats.tickMax or 0) then F.stats.tickMax = ms end
  if ms > (F.stats.tickMaxEver or 0) then F.stats.tickMaxEver = ms end
  if clock - F.t.log >= F.cfg.logEvery then
    local okC, eC = pcall(costLine, S, clock)
    if not okC then F.t.log = clock; fail("minute line", eC) end
  end
end

local function onMessage(S, from, kind, w, line)
  if kind ~= "F" then return false end
  if S.role ~= "friend" or from ~= "host" then bump("ignored"); return true end      -- facts run host -> friends only
  local wall = tonumber(w[2])
  if C.stale("host", w) then bump("staleLine"); return true end      -- (lane 62: by the host's own stamps, not by two clocks; coop.lua C.stale)
  fresh(S)
  bump("in"); bump("inBytes", #line)
  F.t.lineIn = os.clock()
  timed("line", onLine, S, w)
  return true
end

-- ---------------------------------------------------------------- console helpers
function F.set(name, v)
  if DEFAULT_ON[name] == nil then return "unknown item " .. tostring(name) end
  F.on[name] = v and true or false
  log("item %s %s", name, F.on[name] and "on" or "off")
  return name .. "=" .. tostring(F.on[name])
end
function F.profile()
  local t = {}
  for name, P in pairs(F.prof) do t[#t + 1] = string.format("%s: %d times, %.0f ms in all (%.3f ms each), longest %.0f ms", name, P.n, P.ms, P.ms / math.max(1, P.n), P.max) end
  table.sort(t)
  return table.concat(t, " | ")
end
function F.status()
  local S = F.S; if not S then return "facts: not attached yet" end
  local on = {}; for k, v in pairs(F.on) do if v then on[#on + 1] = k end end; table.sort(on)
  local st = {}
  for k, v in pairs(F.stats) do st[#st + 1] = k .. "=" .. (type(v) == "number" and (math.tointeger(v) and tostring(math.tointeger(v)) or string.format("%.1f", v)) or tostring(v)) end
  table.sort(st)
  local nb = 0; for _ in pairs(S.role == "host" and F.sent or F.host.b) do nb = nb + 1 end
  local off = {}; for _, R in ipairs(F.rules) do if R.on == false then off[#off + 1] = R.p end end
  local exact = S.role == "host" and (F.sentX == true) or (S.role ~= "host" and F.exact == true)
  return string.format("facts %s role=%s exact=%s (host said %s) buildings=%d jobs=%d rules off=[%s] err=%s | on: %s | %s", F.version, tostring(S.role), tostring(exact), tostring(F.hostExact), nb, #F.jobs, table.concat(off, ","), tostring(F.lastErr), table.concat(on, ","), table.concat(st, " "))
end

C.register("facts", { onWorld = function(S) fresh(S) end, tick = tick, onMessage = onMessage })

-- ---------------------------------------------------------------- lane 40: the fields module
-- coop_x_fields.lua (fields and gardens on the host's word) is loaded from here: main.lua's module list is fixed and
-- this file is loaded after every module it needs.
do
  local here = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("\\", "/")
  local chunk, err = loadfile((here:match("^(.*)/[^/]*$") or ".") .. "/coop_x_fields.lua")
  if chunk then
    local ok, r = pcall(chunk)
    if not ok then A.log("fields: coop_x_fields.lua failed: %s", tostring(r)) end
  elseif err and not tostring(err):find("No such file") then A.log("fields: coop_x_fields.lua cannot be read: %s", tostring(err)) end
end

return "coop_facts " .. F.version .. " loaded"
