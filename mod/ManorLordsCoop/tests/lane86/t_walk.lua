-- Lane 86 desk test (no game, 2026-11-21): the shared walk rule, Scripts/coop_walk.lua (Coop.walk).
--   py -3 -I mod/ManorLordsCoop/tests/lane71/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_walk.lua
-- A made-up list in the game's way (a userdata: # and [i]; a read past its end raises here, as the game's grows); an
-- entry leaves by table.remove (the later entries move down one place, as in the game: session l86sk).
local FILE = ARG1 or (HERE .. "../../Scripts/coop_walk.lua")   -- (an older rule as the first argument: to see it fail)
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local S = { stats = {} }
local C = { s = S, api = { un = function(x) return x end } }; _G.Coop = C
assert(loadfile(FILE))()
local K = C.walk
check(type(K) == "table" and K.redo == 3 and K.next and K.check and K.note and K.moved and K.passEnd, "Coop.walk is there, starts again at most 3 times")
local nextAddr = 0x1000
local function obj() nextAddr = nextAddr + 8; local a = nextAddr; return { GetAddress = function() return a end } end
local list = {}
local proxy = newproxy(true); local pm = getmetatable(proxy)
pm.__len = function() return #list end
pm.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #list then error("READ PAST THE END: " .. tostring(i)) end; return list[i] end
local function fill(n) list = {}; for i = 1, n do list[i] = obj() end end

-- a one-entry-a-step walk, gathering addresses
local function walk(changes, readOn, limit)
  local st, got = {}, {}
  local function reset(s) got = {} end
  local states, steps = {}, 0
  local ok, e = pcall(function()
    while steps < 500 do
      steps = steps + 1
      local b, state = K.next(st, proxy, reset, "desk", readOn, limit)
      states[#states + 1] = state
      if state ~= "read" then break end
      got[#got + 1] = b
      if changes[st.i] and not changes.done[st.i] then changes.done[st.i] = true; changes[st.i]() end
    end
  end)
  return ok, e, st, got, states
end
local function all(got) local s = {}; for _, b in ipairs(got) do s[b] = true end; for _, b in ipairs(list) do if not s[b] then return false end end; return #got == #list end

fill(10)
local ok, e, st, got = walk({ done = {} })
check(ok and all(got) and (st.walkRedo or 0) == 0, "no change: every entry read once, no start again (" .. tostring(e) .. ")")
fill(10)
ok, e, st, got = walk({ done = {}, [5] = function() table.remove(list, 2) end })
check(ok and all(got) and st.walkRedo == 1, "an entry leaves behind the cursor: one start again, every entry of the end list read")
fill(10)
ok, e, st, got = walk({ done = {}, [5] = function() table.remove(list, 5) end })
check(ok and all(got) and st.walkRedo == 1, "the entry read last leaves: one start again, every entry read")
fill(10)
ok, e, st, got = walk({ done = {}, [5] = function() table.remove(list, 2); list[#list + 1] = obj() end })
check(ok and all(got) and st.walkRedo == 1, "the demolish shape (one leaves behind, one added at the end: the same length): found by the entry read last")
fill(10)
ok, e, st, got = walk({ done = {}, [5] = function() list[#list + 1] = obj() end })
check(ok and all(got) and st.walkRedo == 1, "one added at the end: a start again on the length (harmless), every entry read")
fill(10)
local ch = { done = {} }; for i = 1, 10 do ch[i] = function() table.remove(list, 1); list[#list + 1] = obj() end end
local states
ok, e, st, got, states = walk(ch)
check(ok and states[#states] == "drop" and st.walkRedo == 4, "the list moving at every step: 3 starts again, then drop (" .. tostring(states[#states]) .. ")")
fill(10)
ch = { done = {} }; for i = 1, 10 do ch[i] = function() table.remove(list, 1); list[#list + 1] = obj() end end
ok, e, st, got, states = walk(ch, true)
check(ok and states[#states] == "end" and st.walkMoved == "moved", "... with readOn: reads on to the end, marked (" .. tostring(st.walkMoved) .. ")")
fill(10)
ok, e, st, got, states = walk({ done = {}, [9] = function() for _ = 1, 6 do table.remove(list, 1) end end })
check(ok, "the list shrinks below the cursor: no read past its end (" .. tostring(e) .. ")")

-- a batch walk: check at the start of a call, note the last entry of the batch
fill(30)
local sc = { i = 1 }; local seen = {}
local function batch()
  local state = K.check(sc, proxy, function(s) s.i = 1; seen = {} end, "deskb")
  if state == "drop" then return "drop" end
  local n = #list; local stop = math.min(n, sc.i + 7)
  for i = sc.i, stop do seen[list[i]] = true end
  if stop >= 1 then K.note(sc, proxy, stop, list[stop]) end
  sc.i = stop + 1
  return sc.i > n and "end" or "more"
end
local r = batch(); table.remove(list, 3); repeat r = batch() until r ~= "more"
local okb = r == "end"; for _, b in ipairs(list) do if not seen[b] then okb = false end end
check(okb and sc.walkRedo == 1, "a batch walk (8 a call): an entry leaves behind it between calls: one start again, every entry read")

-- counters and the probe's hook
local hooked = {}
K.hook = function(name, why, state) hooked[#hooked + 1] = name .. ":" .. why .. ":" .. state end
fill(10); walk({ done = {}, [4] = function() table.remove(list, 1) end })
K.hook = nil
check(hooked[1] == "desk:moved:again", "the hook sees each detection (" .. tostring(hooked[1]) .. ")")
check((S.stats.w_walkRedo or 0) > 0 and (S.stats.w_walkMoved_desk or 0) > 0 and (S.stats.w_walkLength_desk or 0) > 0 and (S.stats.w_walkDrop_desk or 0) == 1 and (S.stats.w_walkRedo_deskb or 0) == 1,
  "counted: w_walkRedo " .. tostring(S.stats.w_walkRedo) .. ", moved " .. tostring(S.stats.w_walkMoved_desk) .. ", length " .. tostring(S.stats.w_walkLength_desk) .. ", drop " .. tostring(S.stats.w_walkDrop_desk))
local s2 = { walkI = 3, walkN = 10, walkA = 1, walkRedo = 2, walkMoved = "length", walkId = K.familyId }; K.passEnd(s2)
check(s2.walkI == nil and s2.walkRedo == nil and s2.walkMoved == nil and s2.walkId == nil, "passEnd: a never-ending walk's state starts anew")

-- (round 3) entries with no address of their own: a region's families (structs), told by K.familyId (the home's and
-- the first member's addresses); a family's member list is a game list too (a read past its end raises here)
local function glist(t) local p = newproxy(true); local m = getmetatable(p); m.__len = function() return #t end
  m.__index = function(_, i) if type(i) ~= "number" or i < 1 or i > #t then error("READ PAST THE END of a member list: " .. tostring(i)) end; return t[i] end; return p end
local function family(home, n) local ms = {}; for j = 1, n do ms[j] = obj() end; return { familyHome = home, familyMembers = glist(ms) } end
local function fillF(n) list = {}; for i = 1, n do list[i] = family(obj(), 1 + i % 3) end end
check(K.familyId(family(nil, 0)) == "0/0" and K.familyId(family(obj(), 1)) ~= K.familyId(family(obj(), 1)),
  "a family's identity: no home and no member read past the end; two families differ")
local sameHome = obj(); local fA, fB = family(sameHome, 2), family(sameHome, 2)
check(K.familyId(fA) ~= K.familyId(fB), "two families in one home (a burgage's two) differ by their first member")
check(K.ident({}, function() error("no") end) == nil and K.ident(obj()) ~= nil, "an identity that fails gives nil (any entry there then counts as another)")
-- a one-entry-a-step family walk: K.check, then K.note with the identity
local function fwalk(changes, readOn, limit)
  local st, got = { i = 0 }, {}
  local states, steps = {}, 0
  local okw, ew = pcall(function()
    while steps < 500 do
      steps = steps + 1
      local state = K.check(st, proxy, function(s) s.i = 0; got = {} end, "deskf", readOn, limit)
      states[#states + 1] = state
      if state == "drop" then break end
      st.i = st.i + 1
      if st.i > #list then states[#states + 1] = "end"; break end
      local f = list[st.i]; got[#got + 1] = f
      K.note(st, proxy, st.i, f, K.familyId)
      if changes[st.i] and not changes.done[st.i] then changes.done[st.i] = true; changes[st.i]() end
    end
  end)
  return okw, ew, st, got, states
end
fillF(12)
ok, e, st, got = fwalk({ done = {} })
check(ok and all(got) and (st.walkRedo or 0) == 0, "families, no change: each read once (" .. tostring(e) .. ")")
fillF(12)
ok, e, st, got = fwalk({ done = {}, [6] = function() table.remove(list, 2); list[#list + 1] = family(obj(), 2) end })
check(ok and all(got) and st.walkRedo == 1, "families, the demolish shape (one leaves behind, one arrives: the same length): found by identity, every family read")
fillF(12)
ok, e, st, got = fwalk({ done = {}, [6] = function() table.remove(list, 6) end })
check(ok and all(got) and st.walkRedo == 1, "families, the family read last leaves: one start again, every family read")
fillF(12)
ch = { done = {} }; for i = 1, 12 do ch[i] = function() table.remove(list, 1); list[#list + 1] = family(obj(), 1) end end
ok, e, st, got, states = fwalk(ch)
check(ok and states[#states] == "drop", "families, the list moving at every step: dropped after 3 starts again (" .. tostring(states[#states]) .. ")")
fillF(12)
ok, e = fwalk({ done = {}, [11] = function() for _ = 1, 8 do table.remove(list, 1) end end })
check(ok, "families, the list shrinks below the cursor: no read past an end (" .. tostring(e) .. ")")
-- (round 4) THE SWAP SHAPE: the game's unit list fills a hole from its end (l86w2); one taken out behind the cursor and
-- one added at the end in the same tick: the same length, the entry read last in its place; the last entry differs
fill(10)
local wSwap = 0; local hk0 = K.hook
K.hook = function(name, why, state) if why == "end" then wSwap = wSwap + 1 end end
ok, e, st, got = walk({ done = {}, [5] = function() local n = #list; list[2] = list[n]; list[n] = nil; list[#list + 1] = obj() end })
K.hook = hk0
check(ok and all(got) and st.walkRedo == 1 and wSwap == 1, "the swap shape (the last entry fills a hole behind the cursor, one added at the end): found by the last entry (\"end\"), every entry read")
check((S.stats.w_walkEnd_desk or 0) >= 1, "counted as w_walkEnd_desk (" .. tostring(S.stats.w_walkEnd_desk) .. ")")
fillF(12)
ok, e, st, got = fwalk({ done = {}, [6] = function() local n = #list; list[2] = list[n]; list[n] = nil; list[#list + 1] = family(obj(), 2) end })
check(ok and all(got) and st.walkRedo == 1, "families, the swap shape: found by the last family, every family read")
-- the other order (one comes at the end, THEN one behind the cursor goes): on a list that shifts (buildings, families:
-- l86sk, l86w) the entry read last moves down: seen; on a list that fills a hole from its end the new entry itself fills
-- it: the length, the last entry and the entry read last are all as before: NOT seen. A known limit of the rule; the
-- one such list walked over ticks, the unit count, is counted in one step since round 4 (coop_world.lua part 5).
fill(10); local stA = {}; K.note(stA, proxy, 5, list[5]); list[#list + 1] = obj(); table.remove(list, 2)
check(K.moved(stA, proxy) == "moved", "a shifting list, one in then one out behind the cursor: seen (" .. tostring(K.moved(stA, proxy)) .. ")")
fill(10); local stB = {}; K.note(stB, proxy, 5, list[5]); list[#list + 1] = obj(); local nB = #list; list[2] = list[nB]; list[nB] = nil
check(K.moved(stB, proxy) == nil, "LIMIT (known, documented): a list that fills holes from its end, one in then one out behind the cursor: not seen")
fill(10); local st0 = {}; K.note(st0, proxy, 4, list[4]); local n0 = #list; list[n0] = obj()
check(K.moved(st0, proxy) == "end", "the last entry replaced in place (the same length): \"end\" (" .. tostring(K.moved(st0, proxy)) .. ")")

-- no call on a family member or a unit (the identity and the check read handles' own numbers only: no un())
local unCalls = 0
C.api.un = function(x) unCalls = unCalls + 1; return x end
fillF(12); local stx = {}; K.note(stx, proxy, 5, list[5], K.familyId); local whyx = K.moved(stx, proxy)
check(unCalls == 0 and whyx == nil, "a family's identity and its check call nothing on a member (un() calls " .. unCalls .. ")")
fill(10); unCalls = 0; local stu = {}; K.note(stu, proxy, 4, list[4], K.rawAddr); table.remove(list, 1); local whyu = K.moved(stu, proxy)
check(unCalls == 0 and whyu == "moved", "a unit walk (K.rawAddr) calls nothing on the unit and still sees the move (un() calls " .. unCalls .. ", " .. tostring(whyu) .. ")")
C.api.un = function(x) return x end

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("desk test failed") end
