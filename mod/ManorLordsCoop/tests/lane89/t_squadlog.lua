-- Desk test (lane 89, round 10, item 4: lane 82's l82j1 rp imm enemies): EACH REGION'S SQUAD LIST LOGGED ON BOTH COPIES AT
-- A CHANGE (coop_realm.lua R.squadLog; on while the check's timing proof runs; Coop.realm.on.squadLog). Read only. No
-- game, on lane 79's t_claimguard.lua harness:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_squadlog.lua mod/ManorLordsCoop/Scripts/
local scripts = ARG1 or "mod/ManorLordsCoop/Scripts/"
if scripts:sub(-1) ~= "/" and scripts:sub(-1) ~= "\\" then scripts = scripts .. "/" end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local function str(s) return { ToString = function() return s end } end
_G.FName = function(s) return str(s) end
_G.FindAllOf = function() return {} end
_G.RegisterHook = function() end
local alive = { [11] = true, [12] = true, [32] = true }
_G.FindFirstOf = function(n) if n == "SquadComponent" then return { IsValid = function() return true end, IsValidSquad = function(_, s) return alive[s.Value] == true end } end end
local nextAddr = 0x1000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.GetAddress = function() return a end; o.IsValid = function() return true end; return o end
local reads = 0
-- a game array: its length, and every read counted (a read past the end would grow it in the game)
local function list(nums)
  local t = {}; for i, v in ipairs(nums) do t[i] = { Value = v } end
  local mt = { __len = function() return #t end, __index = function(_, i) reads = math.max(reads, i); return t[i] end }
  if newproxy then local u = newproxy(true); local m = getmetatable(u); m.__len = mt.__len; m.__index = mt.__index; return u end   -- (Lua 5.1: __len on userdata only)
  return setmetatable({}, mt)
end
local function region(tag, nums, enemies, attack)
  local r = obj({ regionUniqueTag = str(tag), squadsPresent = list(nums), isUnderAttack = attack, en = enemies })
  function r:areAnyEnemySquadsPresent(enc) return self.en end
  return r
end
local logs = {}
local function makeCoop(role, regions, proof)
  local C = { s = { role = role, name = role == "host" and "host" or "friend1", worlds = 1, on = true, p1 = obj({}), eng = obj({ buildingArr = {}, regions = regions }), l2h = { [12] = 32 } } }
  C.api = { un = function(x) return x end, valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
    log = function(f, ...) logs[#logs + 1] = string.format(f, ...) end, send = function() end, btype = function() return nil end, now = function() return 0 end,
    pawns = function() return {} end }
  C.register = function(n, m) C.module = m end
  C.notify = function() end; C.lord = { claimHow = {} }; C.town = { quiet = function(f) f() end }
  C.world = { cfg = { proof = proof } }
  _G.Coop = C
  assert(loadfile(scripts .. "coop_realm.lua"))()
  return C
end
local function has(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return l end end end
print("[a friend, the check's proof on]")
local imm = region("imm", { 12, 99 }, true, false)
local C = makeCoop("friend", { imm, region("hof", {}, false, false) }, true)
local R = C.realm
check(type(R.squadLog) == "function", "the realm module has the squad log")
logs = {}; R.squadLog(C.s)
check(has("realm: squads imm [32~12,99!] enemies=true attack=false") ~= nil, "imm: the friend's squad 12 written by the host's number (32~12); 99 unknown to the game (!); the two answers (" .. tostring(logs[1]) .. ")")
check(has("realm: squads hof [] enemies=false attack=false") ~= nil, "hof: an empty list")
check(reads <= 2, "no entry read past the list's end (" .. reads .. ")")
logs = {}; R.squadLog(C.s)
check(#logs == 0, "nothing changed: nothing logged")
imm.squadsPresent = list({ 99 }); imm.en = false
logs = {}; R.squadLog(C.s)
check(#logs == 1 and has("realm: squads imm [99!] enemies=false attack=false") ~= nil, "a squad left imm: one line, imm's")
print("[off without the proof; the switch]")
local C2 = makeCoop("host", { region("imm", { 11 }, true, true) }, false)
logs = {}; C2.realm.squadLog(C2.s)
check(#logs == 0, "the check's proof off: nothing (players never get it)")
C2.realm.on.squadLog = true
logs = {}; C2.realm.squadLog(C2.s)
check(has("realm: squads imm [11] enemies=true attack=true") ~= nil, "Coop.realm.on.squadLog = true: on; the host writes its own numbers")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
