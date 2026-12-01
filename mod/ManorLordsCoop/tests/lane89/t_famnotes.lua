-- Desk test (lane 89, round 7, the check): the host's facts module dates the rows of the families a sent worker list
-- moved (coop_facts.lua F.famNotes, called at the pass's send and at workPartners' send; the row itself:
-- coop_world.lua W.proofNoteFam, t_famrow.lua). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_famnotes.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is t_workpair.lua's: l89h day 333, family 8 from 108@9800,7820 to 4@10880,6860, family 25 out of 108)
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
check(workPartners ~= nil and type(F.famNotes) == "function", "0. the module's workPartners and F.famNotes found")
F.famNotes = F.famNotes or function() end
workPartners = workPartners or function() return 0 end
local notes = {}
Coop.world = { cfg = { proof = true }, proofNote = function() return true end,
  proofNoteFam = function(r, fid) notes[#notes + 1] = fid; return true end }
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
local A_ = bld(108, 9800, 7820, { 30 }, 1)
local B_ = bld(4, 10880, 6860, { 6, 8 }, 2)
local eA = { b = A_, k = "108@9800,7820", t = 108, x = 9800, y = 7820, rival = true, reg = 77, live = true }
local eB = { b = B_, k = "4@10880,6860", t = 4, x = 10880, y = 6860, rival = true, reg = 77, live = true }
fams[9].assignedTo = B_; fams[31].assignedTo = A_; fams[7].assignedTo = B_
local function reset()
  F.idx = { map = { [eA.k] = eA, [eB.k] = eB }, list = { eA, eB } }
  F.sent = { [eA.k] = { w = "8,25,30/3", g = {}, v = {} }, [eB.k] = { w = "6/1", g = {}, v = {} } }
  F.jobs = {}; F.stats = {}; F.on.workPair = nil
  F.S = { role = "host" }; Coop.world.cfg.proof = true
  notes = {}
end
local function sorted(t) local c = {}; for i, v in ipairs(t) do c[i] = v end; table.sort(c); return table.concat(c, ",") end
-- 1. the pass's send of 4's list (family 8 joined): family 8's row dated
reset()
F.famNotes(B_, "6/1", "6,8/2")
check(sorted(notes) == "8", "1. 4's list sent (6 -> 6,8): family 8's row dated (" .. sorted(notes) .. ")")
-- 2. workPartners' send of 108's list (8 and 25 left): both rows dated
reset()
local st = { workers = { eB.k .. "=6,8/2" }, exact = true }
local n = workPartners(st, eB, B_, "6/1", "6,8/2")
check(n == 1 and sorted(notes) == "8,25","2. the partner 108's list sent in the same step (8,25,30 -> 30): families 8 and 25 dated (" .. sorted(notes) .. ")")
-- 3. the first list of a building (nothing sent before): every family in it
reset()
F.famNotes(B_, nil, "6,8/2")
check(sorted(notes) == "6,8", "3. a building's first list: its families dated (" .. sorted(notes) .. ")")
-- 4. only the active count changed: no family moved, nothing dated
reset()
F.famNotes(B_, "6,8/1", "6,8/2")
check(#notes == 0, "4. only the active count changed: nothing dated")
-- 5. the check off, or a friend: nothing
reset(); Coop.world.cfg.proof = false
F.famNotes(B_, "6/1", "6,8/2")
check(#notes == 0, "5. the check off (a player's game): nothing dated")
reset(); F.S = { role = "friend" }
F.famNotes(B_, "6/1", "6,8/2")
check(#notes == 0, "5. a friend: nothing dated")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
