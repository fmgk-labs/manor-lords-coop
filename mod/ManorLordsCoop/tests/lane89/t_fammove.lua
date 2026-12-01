-- Desk test (lane 89, round 5, item 1): THE MOD'S OWN FAMILY MOVES, NAMED (coop_town.lua T.fixFamilies, T.famMove,
-- T.famTouch). Every unassign / assign / reassign of fixFamilies is logged with its caller while the check runs
-- (Coop.world.cfg.proof), the reassign with the building the family came from; the last move per building is kept for
-- the facts module's look. No game. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_fammove.lua mod/ManorLordsCoop/Scripts/
-- The argument is the folder holding coop_town.lua (the harness is lane 76's t_demwait.lua).
local dir = ARG1 or (arg and arg[1]) or "mod/ManorLordsCoop/Scripts/"
if dir:sub(-1) ~= "/" and dir:sub(-1) ~= "\\" then dir = dir .. "/" end
math.tointeger = math.tointeger or function(v) if type(v) == "number" and v == math.floor(v) then return v end; return nil end
table.unpack = table.unpack or unpack
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local NOW = 1000.0
os.clock = function() return NOW end
_G.RegisterHook = function() return 1, 2 end
_G.FName = function(s) return { ToString = function() return s end } end
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
local logs = {}
local C = {}; _G.Coop = C
C.register = function() end
C.api = {
  un = function(x) return x end,
  valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
  far = function() return false end, log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, now = function() return NOW end,
  send = function() end, isPaused = function() return false end, helper = function() return nil end, btype = function(b) return b.type or 0 end,
}
C.s = { role = "friend", on = true, stats = {}, eng = { buildingArr = {}, roads = {}, regions = {} } }
assert(loadfile(dir .. "coop_town.lua"))()
local T = C.town; T.reset()
check(type(T.famMove) == "function" and type(T.famTouch) == "table", "0. T.famMove and T.famTouch are there")
if type(T.famMove) ~= "function" then print(string.format("\nRESULT: %d passed, %d failed", pass, fail)); os.exit(1) end

local addrN = 0x100
local function bld(t, x, y, ids)
  addrN = addrN + 0x10; local a = addrN
  local b = { type = t, assignedFamilyIDs = ids, IsValid = function() return true end }
  function b:GetAddress() return a end
  function b:K2_GetActorLocation() return { X = x * 10, Y = y * 10, Z = 0 } end
  return b
end
local A_ = bld(108, 9800, 7820, { 8, 25, 30 })
local B_ = bld(4, 10880, 6860, { 6 })
local fams = {}; for i = 1, 40 do fams[i] = {} end
local R = { workerFamilies = fams, IsValid = function() return true end }
function R:GetBuildings() return { A_, B_ } end
local function drop(b, id) local k = {}; for _, x in ipairs(b.assignedFamilyIDs) do if x ~= id then k[#k + 1] = x end end; b.assignedFamilyIDs = k end
function R:unassignFamily(id) drop(A_, id); drop(B_, id) end
function R:assignFamily(id, b) local t = b.assignedFamilyIDs; t[#t + 1] = id; table.sort(t) end
function R:reassignFamily(id, b) drop(A_, id); drop(B_, id); self:assignFamily(id, b) end
A_.Region = R; B_.Region = R

-- 1. the check running: the facts module gives 4 the host's 6,8: family 8 reassigned from 108, logged with the caller
C.world = { cfg = { proof = true } }
logs = {}
local r = T.fixFamilies(B_, { 6, 8 }, "facts")
local line; for _, l in ipairs(logs) do if l:find("^FAMMOVE") then line = l end end
check(r == "ok" and table.concat(B_.assignedFamilyIDs, ",") == "6,8" and table.concat(A_.assignedFamilyIDs, ",") == "25,30", "1. 4 given 6,8: family 8 moved from 108 (" .. tostring(r) .. ")")
check(line == "FAMMOVE facts reassign family 8 4@10880,6860 (from 108@9800,7820)", "1. the move logged with its caller and the building it came from (" .. tostring(line) .. ")")
check(T.famTouch["4@10880,6860"] == NOW and T.famTouch["108@9800,7820"] == NOW, "1. the move's time kept for both buildings (T.famTouch)")
-- 2. an unassign and an assign, another caller
logs = {}; NOW = NOW + 1
r = T.fixFamilies(A_, { 30, 31 }, "people artisan")
local got = {}; for _, l in ipairs(logs) do if l:find("^FAMMOVE") then got[#got + 1] = l end end
check(#got == 2 and got[1] == "FAMMOVE people artisan unassign family 25 108@9800,7820" and got[2] == "FAMMOVE people artisan assign family 31 108@9800,7820",
  "2. unassign and assign logged with the caller (" .. table.concat(got, " | ") .. ")")
-- 3. no caller named: "town"
logs = {}; NOW = NOW + 1
T.fixFamilies(A_, { 30 }, nil)
got = {}; for _, l in ipairs(logs) do if l:find("^FAMMOVE") then got[#got + 1] = l end end
check(#got == 1 and got[1] == "FAMMOVE town unassign family 31 108@9800,7820", "3. no caller named: 'town' (" .. tostring(got[1]) .. ")")
-- 4. the check not running: counted and kept, not logged
C.world = { cfg = { proof = false } }
logs = {}; NOW = NOW + 1
local n0 = T.famMoves
T.fixFamilies(A_, { 30, 25 }, "facts")
got = {}; for _, l in ipairs(logs) do if l:find("^FAMMOVE") then got[#got + 1] = l end end
check(#got == 0 and T.famMoves == n0 + 1 and T.famTouch["108@9800,7820"] == NOW, "4. the check not running: counted and kept, no line")
-- 5. switched off
T.cfg.famLog = false
C.world = { cfg = { proof = true } }
logs = {}; NOW = NOW + 1
n0 = T.famMoves
T.fixFamilies(A_, { 30 }, "facts")
got = {}; for _, l in ipairs(logs) do if l:find("^FAMMOVE") then got[#got + 1] = l end end
check(#got == 0 and T.famMoves == n0 and table.concat(A_.assignedFamilyIDs, ",") == "30", "5. Coop.town.cfg.famLog = false: the list still given, nothing counted or logged")
T.cfg.famLog = nil

print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
