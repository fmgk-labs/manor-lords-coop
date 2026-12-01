-- Desk test of a claim's days left on a friend whose day is behind the host's (lane 82, task 82t; coop_realm.lua
-- claimDayBehind, claimsStr, claimsApply). Runs WITHOUT the game, with made-up lords and regions:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_claimday82t.lua mod/ManorLordsCoop/Scripts/
-- What it shows: a friend a day behind keeps the host's days left plus one, so its own day step brings it to the
-- host's value and never ends the claim a day early; its value reads as the host's for the compare; a blocked claim
-- is written as it is; the same day, the host's role and Coop.m82claimDay = false give the rule of before.
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (arg and arg[1]) or ((here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/")
if ARG1 then scripts = ARG1 end
if scripts:sub(-1) ~= "/" and scripts:sub(-1) ~= "\\" then scripts = scripts .. "/" end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end

local function str(s) return { ToString = function() return s end } end
_G.FName = function(s) return str(s) end
_G.FindAllOf = function() return {} end
_G.RegisterHook = function() end
local nextAddr = 0x1000
local CLASS = { IsValid = function() return true end, GetAddress = function() return 0x77 end }
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr
  o.GetAddress = function() return a end; o.IsValid = function() return true end; o.GetClass = function() return CLASS end; return o end
local function makeRegion(tag) return obj({ regionUniqueTag = str(tag) }) end
local function makeLord()
  local L = obj({ claims = {}, influence = 100, kingsFavour = 2, laid = 0 })
  function L:layClaim(reg) self.laid = self.laid + 1; self.claims[#self.claims + 1] = { Region = reg, DaysLeft = 14, blocked = false, Score = 0.0 } end
  function L:getPawnSetupIndex() return 0 end
  return L
end
-- the game's own day step for a lord's claims (updateClaims): a day off every claim that is not blocked; at 0 it ends
local ended = {}
local function dayStep(S, L)
  S.myClock = math.floor(S.myClock) + 1.01
  for i = #L.claims, 1, -1 do
    local c = L.claims[i]
    if not c.blocked then c.DaysLeft = c.DaysLeft - 1 end
    if c.DaysLeft == 0 then ended[#ended + 1] = c.Region.regionUniqueTag:ToString(); table.remove(L.claims, i) end
  end
end
local function world(role, mine, host)
  local lord = makeLord(); local gold, nus = makeRegion("gold"), makeRegion("nus")
  local S = { role = role, name = role, worlds = 1, on = true, p1 = lord, myClock = mine, hclk = host }
  S.eng = { buildingArr = {}, regions = { gold, nus }, TemporalComponent = { getTotalDaysAndHours = function() return S.myClock end } }
  local C = { s = S }
  C.api = { un = function(x) return x end, valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
    log = function() end, send = function() end, btype = function() return nil end, now = function() return 0 end, pawns = function() return { lord } end }
  C.register = function(n, m) C.module = m end
  C.notify = function() end
  C.lord = { claimHow = {} }
  C.town = { quiet = function(f) f() end }
  _G.Coop = C
  assert(loadfile(scripts .. "coop_realm.lua"))()
  ended = {}
  return C, S, lord, C.realm.api
end
local function days(L) local t = {}; for i = 1, #L.claims do t[#t + 1] = L.claims[i].Region.regionUniqueTag:ToString() .. "=" .. L.claims[i].DaysLeft end; table.sort(t); return table.concat(t, " ") end

local C, S, L, api

-- 1. the same day: the host's value as it is
C, S, L, api = world("friend", 10.50, 10.52)
api.claimsApply(S, L, "gold:5:0:0.00")
check(days(L) == "gold=5" and api.claimsStr(L) == "gold:5:0:0.00", "the same day: the host's 5 is written as 5 and reads as 5 (" .. days(L) .. ")")

-- 2. this copy a day behind (the host's day has turned, this copy's has not): the host's 4 is kept as 5 here
C, S, L, api = world("friend", 10.98, 11.02)
api.claimsApply(S, L, "gold:5:0:0.00"); L.claims[1].DaysLeft = 5      -- as it stood before the host's day turned
check(api.claimDayBehind(S) == 1, "the host on day 11, this copy on day 10: one day behind")
check(api.claimsStr(L) == "gold:4:0:0.00", "this copy's 5 reads as the host's 4: no difference, nothing is written")
api.claimsApply(S, L, "gold:4:0:0.00")
check(days(L) == "gold=5", "the host's 4 applied here: 5 stays (" .. days(L) .. ")")
dayStep(S, L)
check(days(L) == "gold=4" and api.claimsStr(L) == "gold:4:0:0.00" and api.claimDayBehind(S) == 0, "this copy's day turns: its own game makes it 4 = the host's (" .. days(L) .. ")")

-- 3. THE FAULT'S CASE: the host has 1 day left on its day 11; this copy is still on day 10
C, S, L, api = world("friend", 10.98, 11.02)
api.claimsApply(S, L, "gold:1:0:0.00")
check(days(L) == "gold=2", "the host's 1 written here as 2 (" .. days(L) .. ")")
dayStep(S, L)
check(#ended == 0 and days(L) == "gold=1", "this copy's day turns: the claim does NOT end here (1 day left, as on the host)")
S.hclk = 12.02; dayStep(S, L)
check(#ended == 1, "the next day, the host's day of the end: it ends here too")
-- the control: the rule of before ends it a day early
C, S, L, api = world("friend", 10.98, 11.02); C.m82claimDay = false
api.claimsApply(S, L, "gold:1:0:0.00")
check(days(L) == "gold=1" and api.claimsStr(L) == "gold:1:0:0.00", "Coop.m82claimDay = false: the host's 1 written as 1")
dayStep(S, L)
check(#ended == 1, "Coop.m82claimDay = false: this copy's day turns and the claim ENDS here, a day before the host (the fault)")

-- 4. a new claim laid on the host after its day turned: 14 there, 15 here until this copy's day turns
C, S, L, api = world("friend", 10.98, 11.02)
api.claimsApply(S, L, "nus:14:0:0.00")
check(L.laid == 1 and days(L) == "nus=15", "a claim the host laid on its day 11: laid here with 15 (" .. days(L) .. ")")
dayStep(S, L)
check(days(L) == "nus=14", "this copy's day turns: 14")

-- 5. a blocked claim does not count down: written and read as it is
C, S, L, api = world("friend", 10.98, 11.02)
api.claimsApply(S, L, "gold:3:1:0.00")
check(days(L) == "gold=3" and api.claimsStr(L) == "gold:3:1:0.00", "a blocked claim: 3 written as 3, read as 3")
dayStep(S, L)
check(days(L) == "gold=3", "and this copy's day step leaves it at 3")

-- 6. two days behind (a long catch-up)
C, S, L, api = world("friend", 10.98, 12.30)
api.claimsApply(S, L, "gold:6:0:0.00/nus:2:0:0.00")
check(days(L) == "gold=8 nus=4" and api.claimsStr(L) == "gold:6:0:0.00/nus:2:0:0.00", "two days behind: the host's 6 and 2 are 8 and 4 here, read as 6 and 2 (" .. days(L) .. ")")
dayStep(S, L); dayStep(S, L)
check(#ended == 0 and days(L) == "gold=6 nus=2", "after this copy's two day steps: 6 and 2, nothing ended")

-- 7. this copy ahead of the host, the host's clock unknown, and the host's own role: nothing is added
C, S, L, api = world("friend", 11.02, 10.98)
api.claimsApply(S, L, "gold:5:0:0.00")
check(days(L) == "gold=5" and api.claimDayBehind(S) == 0, "this copy ahead: the host's value as it is")
C, S, L, api = world("friend", 10.98, nil)
api.claimsApply(S, L, "gold:5:0:0.00")
check(days(L) == "gold=5", "the host's clock not known yet: the host's value as it is")
C, S, L, api = world("host", 10.98, 11.02)
api.claimsApply(S, L, "gold:5:0:0.00")
check(days(L) == "gold=5" and api.claimsStr(L) == "gold:5:0:0.00", "on the host: nothing is added")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_claimday82t failed") end
