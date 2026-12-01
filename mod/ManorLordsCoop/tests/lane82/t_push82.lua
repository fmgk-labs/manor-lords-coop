-- Desk test of the host's worker push for a new rival stall (lane 82, coop_facts.lua F.pushWorkers). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_push82.lua mod/ManorLordsCoop/Scripts/coop_facts.lua
-- (the harness is t_fast.lua's)
local T = 500.0
os.clock = function() return T end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local logs, sent = {}, {}
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function() end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end,
    btype = function(b) return b.type end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local F = Coop.facts
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

-- a rival workplace 72@9200,7300 with families 10 and 17, one active place
local b = { live = true, type = 72, assignedFamilyIDs = { 10, 17 }, numActiveWorkerFamilies = 1 }
function b:K2_GetActorLocation() return { X = 92000, Y = 73000, Z = 0 } end
local e = { b = b, k = "72@9200,7300", rival = true, x = 9200, y = 7300, t = 72 }
F.idx = { map = { ["72@9200,7300"] = e }, list = { e } }
F.sent = {}
Coop.s = { role = "host" }
Coop.patch = { goodsAvail = function() return true end }
F.on.exact = true; F.on.stock = true; F.on.rivalWorkers = true

check(F.pushWorkers(b) == true and sent[#sent] == "F W 72@9200,7300=10,17/1", "a rival workplace's worker line is sent at once (" .. tostring(sent[#sent]) .. ")")
F.sent["72@9200,7300"] = { w = "10,17/1" }
local n = #sent
check(F.pushWorkers(b) == false and #sent == n, "the same list as the last one sent: not sent again")
b.assignedFamilyIDs = { 17, 10, 4 }
check(F.pushWorkers(b) == true and sent[#sent] == "F W 72@9200,7300=4,10,17/1" and F.sent["72@9200,7300"].w == "4,10,17/1", "a changed list: sent, sorted, and kept as the last one sent")
n = #sent
Coop.s.role = "friend"
check(F.pushWorkers(b) == false and #sent == n, "on a friend: nothing")
Coop.s.role = "host"; F.on.exact = false; F.hxAt = nil
b.assignedFamilyIDs = { 1 }
check(F.pushWorkers(b) == false and #sent == n, "not in exact mode: nothing (the pass's line is the only one)")
F.on.exact = true; F.hxAt = nil
e.rival = false
check(F.pushWorkers(b) == true and sent[#sent] == "F W 72@9200,7300=1/1", "a building of the lord's own (int7): sent too (" .. tostring(sent[#sent]) .. ")")
n = #sent; e.camp = true
check(F.pushWorkers(b) == false and #sent == n, "a bandit camp's: nothing")
e.camp = nil; e.rival = true
local other = { live = true, type = 72, assignedFamilyIDs = {}, numActiveWorkerFamilies = 0 }
function other:K2_GetActorLocation() return { X = 50000, Y = 50000, Z = 0 } end
check(F.pushWorkers(other) == false and #sent == n, "a building not in the index: nothing")
b.assignedFamilyIDs = {}
check(F.pushWorkers(b) == true and sent[#sent] == "F W 72@9200,7300=-/1", "no family: '-' (" .. tostring(sent[#sent]) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_push82 failed") end
