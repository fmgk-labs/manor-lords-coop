-- Desk test (lane 89, round 5, item 1 and item 2): ONE FAMILY MOVE, ONE SEND (coop_facts.lua workPartners, F.pushWorkers),
-- the friend's look that names this copy's game's own family moves (friendWorkers: FAMOWN, wOwnMove) and THE UPGRADE'S
-- MARKET GOODS FIRST (F.upgDistNow). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_workpair.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- The case of l89h day 333: the host's rival moved family 8 from 108@9800,7820 to 4@10880,6860 and took family 25 out of
-- 108 in one frame (108: 8,25,30 -> 30; 4: 6 -> 6,8). The pass sent 4's list 0.27 s before 108's; a friend applied 4's
-- at once (its reassign took family 8 out of 108) and showed 108 at 25,30 for 0.57 s, a list the host never had.
-- (the harness is t_workfresh.lua's)
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "facts" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local workPartners = upvalue(mod.tick, "workPartners")
local friendWorkers = upvalue(mod.tick, "friendWorkers")
local onLine = upvalue(mod.onMessage, "onLine")
check(workPartners ~= nil and friendWorkers ~= nil and onLine ~= nil, "0. the module's workPartners, friendWorkers and onLine found")
if not (friendWorkers and onLine) then print(string.format("\nRESULT: %d passed, %d failed", pass, fail)); os.exit(1) end
workPartners = workPartners or function() return 0 end                  -- (an older module: its cases fail below)
F.upgDistNow = F.upgDistNow or function() end

local fams = {}
for i = 1, 40 do fams[i] = { assignedTo = nil } end
local region = { workerFamilies = fams }
local nextAddr = 0x1000
local function bld(t, x, y, ids, act)
  nextAddr = nextAddr + 0x100
  local a = nextAddr
  local b = { live = true, type = t, assignedFamilyIDs = ids, numActiveWorkerFamilies = act, Region = region }
  function b:K2_GetActorLocation() return { X = x * 10, Y = y * 10, Z = 0 } end
  function b:getRegion() return region end
  function b:GetAddress() return a end
  return b
end
local A_ = bld(108, 9800, 7820, { 8, 25, 30 }, 3)
local B_ = bld(4, 10880, 6860, { 6 }, 1)
local eA = { b = A_, k = "108@9800,7820", t = 108, x = 9800, y = 7820, rival = true, reg = 77, live = true }
local eB = { b = B_, k = "4@10880,6860", t = 4, x = 10880, y = 6860, rival = true, reg = 77, live = true }
local function setHost()                -- the host's state after the move (one frame)
  A_.assignedFamilyIDs = { 30 }; A_.numActiveWorkerFamilies = 1
  B_.assignedFamilyIDs = { 6, 8 }; B_.numActiveWorkerFamilies = 2
  for i = 1, 40 do fams[i].assignedTo = nil end
  fams[9].assignedTo = B_; fams[31].assignedTo = A_; fams[7].assignedTo = B_      -- family 8 at 4, 30 at 108, 6 at 4; 25 at no work
end
local function reset()
  F.idx = { map = { [eA.k] = eA, [eB.k] = eB }, list = { eA, eB } }
  F.sent = { [eA.k] = { w = "8,25,30/3", g = {}, v = {} }, [eB.k] = { w = "6/1", g = {}, v = {} } }
  F.jobs = {}; F.stats = {}; F.on.workPair = nil; eA.reg = 77; eB.reg = 77
  sent = {}; logs = {}
  setHost()
end

-- 1. 4 read first (a family joined): 108, whose last sent list still names family 8, goes in the same send
reset()
local st = { workers = { eB.k .. "=6,8/2" }, exact = true }
local n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 1 and #st.workers == 2 and st.workers[2] == "108@9800,7820=30/1", "1. 4's list changed (family 8 joined): 108's new list in the same send (" .. table.concat(st.workers, ";") .. ")")
check(F.sent[eA.k].w == "30/1" and (F.stats.workPair or 0) == 1, "1. ... 108's sent list is the new one (the pass sends it no more)")
-- 2. 108 read first (families left): 4, family 8's workplace now on the host, goes in the same send; family 25 has none
reset()
st = { workers = { eA.k .. "=30/1" }, exact = true }
n = workPartners(st, eA, A_, "8,25,30/3", "30/1")
check(n == 1 and #st.workers == 2 and st.workers[2] == "4@10880,6860=6,8/2", "2. 108's list changed (8 and 25 left): 4, family 8's workplace now, in the same send (" .. table.concat(st.workers, ";") .. ")")
-- 3. the other building's list already sent as it is: nothing more
reset()
F.sent[eA.k].w = "30/1"
st = { workers = { eB.k .. "=6,8/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 0 and #st.workers == 1, "3. the other building's list already sent as it is: nothing more")
-- 4. another region: family ids are per region: not a partner
reset()
eA.reg = 78
st = { workers = { eB.k .. "=6,8/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 0 and #st.workers == 1, "4. a building of another region is never a partner (a family id is a place in its region's list)")
-- 5. only the active count changed: no family moved, no partner
reset()
st = { workers = { eB.k .. "=6/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6/2")
check(n == 0, "5. only the active count changed: no partner")
-- 6. a running pass holds an older unsent entry of the partner: it is dropped, the newer read goes in this send
reset()
local run = { entries = {}, workers = { "108@9800,7820=8,25,30/3", "99@1,1=5/1" } }
F.jobs = { { name = "hostPass", st = run } }
st = { workers = { eB.k .. "=6,8/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 1 and #run.workers == 1 and run.workers[1] == "99@1,1=5/1" and st.workers[2] == "108@9800,7820=30/1" and (F.stats.workPairOlder or 0) == 1,
  "6. the running pass's older unsent entry of 108 dropped; the newer one leaves in this send (no older list after a newer)")
-- 6b. the pass's own gate: a partner that is neither finished nor being upgraded (a site, burning) is left to the pass
reset()
eA.live = false
st = { workers = { eB.k .. "=6,8/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 0 and #st.workers == 1, "6b. a partner not finished and not being upgraded (the pass's gate): left to the pass")
eA.live = true
-- 7. switch off
reset()
F.on.workPair = false
st = { workers = { eB.k .. "=6,8/2" }, exact = true }
n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 0 and #st.workers == 1, "7. Coop.facts.on.workPair = false: one building a send, as before")
F.on.workPair = nil

-- 8. F.pushWorkers (lane 82's at-once send for a new stall's family): one F W line with both lists
reset()
Coop.patch = { goodsAvail = function() return true end }
F.S = { role = "host" }; Coop.s = { role = "host" }; F.on.exact = true; F.on.stock = true; F.on.rivalWorkers = true
F.hxAt = nil
local okP = F.pushWorkers(B_)
check(okP == true and #sent == 1 and sent[1] == "F W 4@10880,6860=6,8/2;108@9800,7820=30/1", "8. pushWorkers: 4's and 108's lists in one line (" .. tostring(sent[1]) .. ")")

-- 9. the friend: both lists in one line are given in one look; nothing in between is ever read
reset()
F.S = { role = "friend" }
A_.assignedFamilyIDs = { 8, 25, 30 }; A_.numActiveWorkerFamilies = 3
B_.assignedFamilyIDs = { 6 }; B_.numActiveWorkerFamilies = 1
local seenA = {}
Coop.town = { famTouch = {}, fixFamilies = function(b, want, who)
  -- the game's reassign: a family put to work here leaves its other workplace
  for _, id in ipairs(want) do
    for _, o in ipairs({ A_, B_ }) do
      if o ~= b then local keep = {}; for _, x in ipairs(o.assignedFamilyIDs) do if x ~= id then keep[#keep + 1] = x end end; o.assignedFamilyIDs = keep end
    end
  end
  b.assignedFamilyIDs = want
  seenA[#seenA + 1] = table.concat(A_.assignedFamilyIDs, ",")
  Coop.town.famTouch[b == A_ and eA.k or eB.k] = os.clock()
  return "ok" end }
F.holds = {}; F.wSince = {}; F.wIdle = {}; F.hostW = {}; F.wLast = {}; F.t = F.t or {}
local S = { role = "friend" }
onLine(S, { "1", "0", "F", "W", "4@10880,6860=6,8/2;108@9800,7820=30/1" })
T = T + 0.05; friendWorkers(T)
check(table.concat(A_.assignedFamilyIDs, ",") == "30" and table.concat(B_.assignedFamilyIDs, ",") == "6,8" and #seenA == 2,
  "9. the friend: both lists given in the same look (108 " .. table.concat(A_.assignedFamilyIDs, ",") .. ", 4 " .. table.concat(B_.assignedFamilyIDs, ",") .. ")")

-- 10. FAMOWN: a list that changed between two looks with no move of the mod's is named while the check runs
Coop.world = { cfg = { proof = true } }
logs = {}
T = T + 0.6; friendWorkers(T)                                           -- a look with nothing changed: records the lists
A_.assignedFamilyIDs = { 30, 31 }                                       -- this copy's game puts family 31 to work at 108
T = T + 0.6; friendWorkers(T)
local own = nil; for _, l in ipairs(logs) do if l:find("FAMOWN workers of 108@9800,7820 changed here by this copy's game: 30 %-> 30,31", 1) then own = l end end
check(own ~= nil and (F.stats.wOwnMove or 0) == 1, "10. a list this copy's game changed by itself is named (" .. tostring(own) .. ")")
local before = F.stats.wOwnMove
T = T + 0.6; friendWorkers(T)                                           -- the mod gives the host's list back: no FAMOWN
A_.assignedFamilyIDs = { 30 }; Coop.town.famTouch[eA.k] = T + 0.01        -- (a mod move after the last look)
T = T + 0.6; friendWorkers(T)
check(F.stats.wOwnMove == before, "10. a list changed by the mod's own move (its touch after the last look) is not this copy's game's")
Coop.world = nil

-- 11. THE UPGRADE'S MARKET GOODS FIRST: the host's list of the new name at this place goes to DIST in the call's tick
local calls = {}
Coop.patch = { distOn = function() return true end, distSet = function(a, d) calls[#calls + 1] = string.format("%X=%s", a, d); return true end }
F.S = { role = "friend" }; F.exact = true; F.on.dist = true
local H = bld(3, 9461, 6964, {}, 0)
local eH = { b = H, k = "3@9461,6964", t = 3, x = 9461, y = 6964, rival = true, reg = 77 }
F.idx = { map = { [eH.k] = eH }, list = { eH } }
local function dated(t) F.hostDT = {}; for k in pairs(t) do F.hostDT[k] = T end; F.hostGoneT = {}; return t end   -- as the F D lines date them
F.hostD = dated({ ["8@9461,6964"] = "1:5,2:5,3:5,4:5,5:5", ["3@9461,6964"] = "1:5,2:5,3:5,4:5" })
F.stats = {}
F.upgDistNow(H)
check(#calls == 1 and calls[1] == string.format("%X=1:5,2:5,3:5,4:5,5:5", H:GetAddress()) and F.stats.upgDistFirst == 1,
  "11. the host's market goods of 8@9461,6964 (the upgrade's new name) handed to DIST for the building now (" .. tostring(calls[1]) .. ")")
calls = {}; F.hostD = dated({ ["3@9461,6964"] = "1:5,2:5,3:5,4:5" })
F.upgDistNow(H)
check(#calls == 0, "11. only the old name's list from the host: nothing handed over (the new name's list is not here yet)")
calls = {}; F.hostD = dated({ ["8@9461,6964"] = "1:5", ["99@9461,6964"] = "2:5" })
F.upgDistNow(H)
check(#calls == 0 and F.stats.upgDistMany == 1, "11. two other names at the place: nothing handed over (not known which)")
-- 11b. l89k day 404: the building is 8@ now (renamed at its first upgrade) and gets a second upgrade that keeps its type;
--      the host's list of its FIRST name 3@ is still kept here, from before the host said "no longer sent" for 3@: old
local H8 = bld(8, 9639, 7581, {}, 0)
local e8 = { b = H8, k = "8@9639,7581", t = 8, x = 9639, y = 7581, rival = true, reg = 77 }
F.idx = { map = { [e8.k] = e8 }, list = { e8 } }
calls = {}; F.hostD = dated({ ["3@9639,7581"] = "1:5,2:5", ["8@9639,7581"] = "1:5,2:5,3:5" })
F.hostDT["3@9639,7581"] = T - 300; F.hostGoneT["3@9639,7581"] = T - 290
F.upgDistNow(H8)
check(#calls == 0, "11b. the old name's list from before the host's 'no longer sent', and the building's own name: nothing handed over (l89k day 404)")
F.idx = { map = { [eH.k] = eH }, list = { eH } }
calls = {}; F.hostD = dated({ ["8@9461,6964"] = "1:5" }); F.on.upgDistFirst = false
F.upgDistNow(H)
check(#calls == 0, "11. Coop.facts.on.upgDistFirst = false: nothing handed over")
F.on.upgDistFirst = nil; F.S = { role = "host" }
F.upgDistNow(H)
check(#calls == 0, "11. the host: never")

-- 12. (lane 89, round 12, the check) a partner whose list has NOT changed yet on the host is dated at the send of the
-- line that moved the family (bw, the timing proof's note; nothing is sent for it): l82n1 day 366, 32@10240,8120 kept
-- family 24 on the host 0.13 s after the line of 119@10400,6880 (24 joined) had left, and a friend took 24 out of 32@
-- at that line. Coop.facts.cfg.notePartners = false: as before (no note).
reset()
local noted = {}
Coop.world = { cfg = { proof = true }, proofNote = function(b, _snap, sec) noted[#noted + 1] = tostring(sec) .. "@" .. (b == A_ and "108" or b == B_ and "4" or "?") end }
local S0 = F.S; F.S = { role = "host" }
A_.assignedFamilyIDs = { 8, 25, 30 }; A_.numActiveWorkerFamilies = 3        -- 108 still lists family 8 on the host
F.stats = {}
local st12 = { workers = { eB.k .. "=6,8/2" }, exact = true }
local n12 = workPartners(st12, eB, B_, "6/1", "6,8/2")
check(n12 == 0 and #st12.workers == 1 and (F.stats.workPairSame or 0) == 1 and noted[1] == "bw@108" and #noted == 1,
      "12. 4's list changed (family 8 joined), 108 unchanged on the host: no line for 108, its bw read dated at this send (" .. table.concat(noted, ",") .. ")")
reset(); noted = {}; F.stats = {}; A_.assignedFamilyIDs = { 8, 25, 30 }; A_.numActiveWorkerFamilies = 3
F.cfg.notePartners = false
workPartners({ workers = { eB.k .. "=6,8/2" }, exact = true }, eB, B_, "6/1", "6,8/2")
check(#noted == 0 and (F.stats.workPairSame or 0) == 0, "12. Coop.facts.cfg.notePartners = false: no note, as before")
F.cfg.notePartners = nil; F.S = S0; Coop.world = nil

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
