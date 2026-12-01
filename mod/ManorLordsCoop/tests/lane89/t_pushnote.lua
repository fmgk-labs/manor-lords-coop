-- Desk test (lane 89, round 15, item 2: l89af day 339, fa zwei:F13 assignedTo / familyStall, a poll limit of 90 ms):
-- the host's worker line pushed at once after a stall line (coop_facts.lua F.pushWorkers, lane 82's path) dates the
-- building's bw row and the rows of the families it moved, as the pass's send does (F.famNotes). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_pushnote.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is t_famnotes.lua's; the case: "F W 68@9460,7300=4,12/2", family 12 joined 68@9460,7300)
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
check(type(F.pushWorkers) == "function" and type(F.famNotes) == "function", "0. F.pushWorkers and F.famNotes found")
local famNotes, bwNotes = {}, {}
Coop.world = { cfg = { proof = true },
  proofNote = function(b, fromSnap, s) bwNotes[#bwNotes + 1] = tostring(s) .. ":" .. tostring(b and b.type); return true end,
  proofNoteFam = function(r, fid) famNotes[#famNotes + 1] = fid; return true end }
Coop.patch = { goodsAvail = function() return true end }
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
local A_ = bld(68, 9460, 7300, { 4, 12 }, 2)
local eA = { b = A_, k = "68@9460,7300", t = 68, x = 9460, y = 7300, rival = true, reg = 77, live = true }
local function reset(was)
  F.idx = { map = { [eA.k] = eA }, list = { eA } }
  F.sent = { [eA.k] = was and { w = was, g = {}, v = {} } or nil }
  F.jobs = {}; F.stats = {}
  F.on.rivalWorkers = true; F.on.exact = true; F.on.stock = true; F.on.pushNotes = nil; F.hxAt = nil
  F.S = { role = "host" }; Coop.s = { role = "host" }; Coop.world.cfg.proof = true
  famNotes = {}; bwNotes = {}; sent = {}
end
local function sorted(t) local c = {}; for i, v in ipairs(t) do c[i] = v end; table.sort(c); return table.concat(c, ",") end
local function wline() for _, l in ipairs(sent) do if l:sub(1, 4) == "F W " then return l end end end
-- 1. the push of 68's list (4 -> 4,12): the line goes out, family 12's row and the building's bw row dated
reset("4/1")
local ok = F.pushWorkers(A_)
check(ok == true and wline() == "F W 68@9460,7300=4,12/2", "1. the line pushed (" .. tostring(wline()) .. ")")
check(sorted(famNotes) == "12", "1. family 12's row dated at the push (" .. sorted(famNotes) .. ")")
check(#bwNotes == 1 and bwNotes[1] == "bw:68", "1. the building's bw row dated at the push (" .. table.concat(bwNotes, ",") .. ")")
-- 2. the control: the switch off, the line as before and nothing dated (the round 14 code)
reset("4/1"); F.on.pushNotes = false
ok = F.pushWorkers(A_)
check(ok == true and wline() == "F W 68@9460,7300=4,12/2" and #famNotes == 0 and #bwNotes == 0, "2. switch off (the control): the line pushed, nothing dated")
-- 3. no list sent before: every family of the list dated (as the pass's first list)
reset(nil)
ok = F.pushWorkers(A_)
check(ok == true and sorted(famNotes) == "4,12","3. no list sent before: families 4 and 12 dated (" .. sorted(famNotes) .. ")")
-- 4. the same list as sent: no line, nothing dated
reset("4,12/2")
ok = F.pushWorkers(A_)
check(ok == false and wline() == nil and #famNotes == 0 and #bwNotes == 0, "4. the list as sent: no line, nothing dated")
-- 5. the check off (a player's game): the line pushed, nothing dated
reset("4/1"); Coop.world.cfg.proof = false
ok = F.pushWorkers(A_)
check(ok == true and wline() ~= nil and #famNotes == 0 and #bwNotes == 0, "5. the check off (a player's game): the line pushed, nothing dated")
-- 6. a family that left (4,12 -> 12): family 4's row dated
reset("4,12/2"); A_.assignedFamilyIDs = { 12 }; A_.numActiveWorkerFamilies = 1
ok = F.pushWorkers(A_)
check(ok == true and sorted(famNotes) == "4", "6. family 4 left: its row dated (" .. sorted(famNotes) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
