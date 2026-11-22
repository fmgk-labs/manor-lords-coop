-- Manor Lords Co-op (lane 86, 2026-11-21): walking a game list by index over several ticks. Loaded by main.lua right
-- after the core; the modules reach it as Coop.walk when they walk (a made-up core of a desk test may not have it: the
-- module then walks as before).
--
-- Why. A walk that reads a game list (eng.buildingArr, eng.roads) a few entries a tick missed one entry whenever an
-- entry left the list at a place the walk had already passed: the game moves every later entry down one place (lane 86
-- session l86sk: 20 of 20 removals that could tell), so an entry not read yet lands on a place already read. A walk that
-- builds an index then lacked a standing building; a walk that ends with a sweep ("not met in the pass: gone") swept it.
-- coop_world.lua's own walks (the day scan, the host's storage and fire scans, the friend's own fires, its index) keep
-- the same rule in a copy of their own there (walkNext, proven first).
--
-- The rule. A walk keeps the list's length and the address of the entry it read last (note). At its next step, when
-- either has changed (moved), it starts again at its first entry (check: "again", after the caller's reset), at most
-- K.redo times in one pass; after that a walk that may read on goes on (and is marked), any other ends the pass unused
-- ("drop": its result is not taken, the next pass starts clean). Counted in the session's stats: w_walkRedo,
-- w_walkRedo_<walk>, w_walkMoved_<walk> (by the entry read last), w_walkLength_<walk> (by the length), w_walkEnd_<walk> (by
-- the last entry, round 4), w_walkDrop_<walk>.
-- Only the length is read before a place: a read past the end of a game list would GROW it by an empty entry.
-- An entry with no address of its own (a struct: a region's family) is told by an identity the walk passes (id: a
-- function of the entry; K.familyId for Region.workerFamilies): round 3, 2026-11-21.
-- (round 4, the forced game proof l86w2) The game's UNIT list does not shift: an entry taken out leaves a hole that the
-- LAST entry fills. One taken out behind the cursor while another comes at the end (the same length) then put a unit
-- not read yet behind the cursor, and the entry read last stayed where it was: three forced passes, three units never
-- counted, no detection. So the walk also keeps the identity of the list's last entry, and a list of the same length
-- whose last entry changed begins again too (reason "end", counted as w_walkEnd_<walk>). Buildings and families shift
-- (l86sk, l86w): there the entry read last shows the move, and the end check only adds a start again when one goes and
-- one comes in the same tick.
local C = rawget(_G, "Coop")
if not C then return end
local K = C.walk or {}
C.walk = K
K.redo = K.redo or 3

local function addr(o)
  if o == nil then return nil end
  local ok, a = pcall(function() return o:GetAddress() end)
  if ok then return a end
end
local function un(x) local A = C.api; if A and A.un then return A.un(x) end; return x end
local function count(k) local S = C.s; if S and S.stats then S.stats[k] = (S.stats[k] or 0) + 1 end end

-- what the walk keeps of an entry: its address, or with id (an entry with no address of its own) id(entry); nil when
-- it cannot tell (then any entry at that place counts as another one)
function K.ident(b, id)
  if id then local ok, v = pcall(id, b); if ok then return v end; return nil end
  return addr(b)
end
-- A FAMILY (a struct in Region.workerFamilies: no address; its familyID is its place, which the game shifts): its home's
-- address and its first member's (a unit is in one family). Only handles' own numbers are read (GetAddress), with no
-- other call on what they name (no un(): the care of coop_x_events.lua's people scan, which touches a member only
-- after its family held still for 8 s); the member list only within its length. A family whose first member died or
-- that moved home counts as another one: the walk starts again (the safe side).
function K.familyId(f)
  local ha, ma = 0, 0
  local h = f.familyHome
  if h ~= nil then ha = addr(h) or 0 end
  local m = f.familyMembers
  if #m >= 1 then ma = addr(m[1]) or 0 end
  return ha .. "/" .. ma
end
-- an entry that IS the object (eng.unitArr holds the units themselves): its handle's own number, without un() (its
-- "get" is a call on the unit, which fails and costs 17 microseconds: coop_world.lua's unit count)
function K.rawAddr(o) return addr(o) end

-- the walk read the entry b at place i of arr (b as un() gives it; with id, the entry itself); the list's last entry
-- is kept too (read within the length only)
function K.note(st, arr, i, b, id)
  local n = #arr
  st.walkN = n; st.walkI = i; st.walkId = id; st.walkA = K.ident(b, id)
  if n >= 1 then local last = arr[n]; st.walkL = K.ident(id and last or un(last), id) else st.walkL = nil end
end

-- why the list moved since the walk's last note: "moved" (the entry read last is not at its place: an entry left at
-- or before it, so one not read yet came onto a place already read), "length" (the entry read last stayed, the length
-- changed: an entry added at the end or one taken out ahead; harmless, started again all the same), "end" (the same
-- length, the entry read last in its place, but another last entry: one taken out and one added, the hole filled from
-- the end, as the unit list does), or nil
function K.moved(st, arr)
  local i = st.walkI
  if not i then return nil end
  local n = #arr
  if i > n then return "moved" end                                   -- (the length first: never read past the end)
  local id = st.walkId
  if K.ident(id and arr[i] or un(arr[i]), id) ~= st.walkA then return "moved" end
  if n ~= st.walkN then return "length" end
  if n >= 1 and st.walkL ~= nil then local last = arr[n]; if K.ident(id and last or un(last), id) ~= st.walkL then return "end" end end
  return nil
end

-- at the start of a step: "go" (read on), "again" (the list moved: reset(st) was called, the walk starts at its first
-- entry), or "drop" (it moved more than limit or K.redo times in this pass: the caller does not use this pass); the
-- second value is why. With readOn the walk goes on instead of dropping. Each detection is counted, also when K.hook (a
-- test probe) is set: K.hook(name, why, state, st).
function K.check(st, arr, reset, name, readOn, limit)
  local why = K.moved(st, arr)
  if not why then return "go" end
  st.walkRedo = (st.walkRedo or 0) + 1
  count("w_walkRedo"); count("w_walkRedo_" .. name); count((why == "moved" and "w_walkMoved_" or (why == "end" and "w_walkEnd_" or "w_walkLength_")) .. name)
  st.walkI = nil
  local state
  if st.walkRedo <= (limit or K.redo) then reset(st); state = "again"
  elseif readOn then st.walkMoved = st.walkMoved or why; state = "go"
  else count("w_walkDrop_" .. name); state = "drop" end
  if K.hook then pcall(K.hook, name, why, state, st) end
  return state, why
end

-- a walk of one entry a step (st.i = the place read last, nil or 0 before the first): the next entry, and "read", "end"
-- (the list read to its end) or "drop"; the third value is why, when this step started the walk again or dropped it
function K.next(st, arr, reset, name, readOn, limit)
  local state, why = K.check(st, arr, reset, name, readOn, limit)
  if state == "drop" then return nil, "drop", why end
  if state == "again" then st.i = 0 end
  local i = (st.i or 0) + 1
  st.i = i
  if i > #arr then return nil, "end", why end
  local b = un(arr[i])
  K.note(st, arr, i, b)
  return b, "read", why
end

-- the end of a pass of a walk that never ends (it begins again at its first entry): its state starts anew
function K.passEnd(st) st.walkI = nil; st.walkN = nil; st.walkA = nil; st.walkL = nil; st.walkId = nil; st.walkRedo = nil; st.walkMoved = nil end

return K
