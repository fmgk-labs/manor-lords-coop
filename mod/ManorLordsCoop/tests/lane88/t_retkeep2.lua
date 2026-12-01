-- Desk test (lane 88, round 18): the cart module's RETKEEP lists and RETKEEP SKIP2 (native 0.9.32; lane 64's
-- design_assignkeep.txt). No game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane88/t_retkeep2.lua mod/ManorLordsCoop/Scripts/coop_cart_stands.lua
-- Checked: with cfg.retKeep2 "on" (the default since round 19) the RETKEEP list carries the oxen AND the hand-cart
-- carriers, and SKIP2 ON is sent; "off": oxen only, SKIP2 OFF; KEEPCART "off" does not empty RETKEEP's list (SKIP2
-- needs the carriers whatever KEEPCART does); KEEPCART's own list as before; RETKEEP off or a 0.9.31 DLL: no SKIP2.
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local function unit(a) return { a = a, IsValid = function() return true end, IsActorBeingDestroyed = function() return false end, GetAddress = function(self) return self.a end } end
local calls = {}
local function rec(name) return function(...) calls[#calls + 1] = { name, ... } end end
local eng = unit(0x10)
local S = { role = "friend", worlds = 1, heard = {}, eng = eng }
Coop = {
  api = { valid = function(o) return type(o) == "table" and o.IsValid and o:IsValid() end, log = function() end },
  register = function() end,
  jobs = { cfg = { on = true, cartPut = true, quiet = 30, keepCart = "skip" }, gateOn = true, byKey = {} },
  patch = { keepCart = rec("keepCart"), keepCartSet = rec("keepCartSet"), retKeep = rec("retKeep"), retKeepSet = rec("retKeepSet"), retKeep2 = rec("retKeep2"), retKeep2Avail = function() return not _G.OLD_DLL end },
  s = S,
}
assert(loadfile(ARG1))()
local P = Coop.cartStands
local step = assert(P.keepcartStep, "keepcartStep")
local function setUp(name, v)
  for i = 1, 200 do local n = debug.getupvalue(step, i); if not n then break end; if n == name then debug.setupvalue(step, i, v); return true end end
  return false
end
check(setUp("hostCarriers", { ["8.1.1"] = 218, ["8.2.1"] = 218, ["o1,2,3#1"] = 345 }), "(setup) the host's carriers set")
Coop.jobs.byKey = { ["8.1.1"] = { u = unit(0x1000) }, ["8.2.1"] = { u = unit(0x2000) }, ["o1,2,3#1"] = { u = unit(0x3000) } }
local function last(name) for i = #calls, 1, -1 do if calls[i][1] == name then return calls[i] end end end
local function listOf(c) local t = {}; for _, a in ipairs(c and c[2] or {}) do t[#t + 1] = string.format("%X", a) end; return table.concat(t, ",") end

-- 1. the default (cfg.retKeep2 nil = "on" since round 19): SKIP2 ON sent, the list oxen and carriers
step(S, 100.0)
check(last("retKeep2") and last("retKeep2")[2] == true, "default: SKIP2 ON sent")
check(listOf(last("retKeepSet")) == "1000,2000,3000", "default: RETKEEP's list oxen and carriers (" .. listOf(last("retKeepSet")) .. ")")
check(listOf(last("keepCartSet")) == "1000,2000", "KEEPCART's list: the two carriers (" .. listOf(last("keepCartSet")) .. ")")
-- 2. cfg.retKeep2 = "off": SKIP2 OFF sent, the ox alone
calls = {}; Coop.jobs.cfg.retKeep2 = "off"
step(S, 101.0)
check(last("retKeep2") and last("retKeep2")[2] == false, "retKeep2 off: SKIP2 OFF sent")
check(listOf(last("retKeepSet")) == "3000", "retKeep2 off: RETKEEP's list is the ox alone (" .. listOf(last("retKeepSet")) .. ")")
-- 3. back to the default, then KEEPCART off: its list emptied, RETKEEP's list kept with the carriers
calls = {}; Coop.jobs.cfg.retKeep2 = nil; Coop.jobs.cfg.keepCart = "off"
step(S, 112.0)
check(listOf(last("keepCartSet")) == "", "KEEPCART off: its list emptied")
check(listOf(last("retKeepSet")) == "1000,2000,3000", "KEEPCART off: RETKEEP's list still has the carriers (" .. listOf(last("retKeepSet")) .. ")")
check(last("retKeep2") and last("retKeep2")[2] == true, "... and SKIP2 ON again (the default)")
-- 4. "on" said outright: as the default
calls = {}; Coop.jobs.cfg.retKeep2 = "on"; Coop.jobs.cfg.keepCart = "skip"
step(S, 123.0)
check(listOf(last("retKeepSet")) == "1000,2000,3000", "retKeep2 on: the list oxen and carriers (" .. listOf(last("retKeepSet")) .. ")")
-- 5. RETKEEP off: no SKIP2 ON even with retKeep2 on (the hook is out)
calls = {}; Coop.jobs.cfg.retKeep = "off"; Coop.jobs.cfg.retKeep2 = "on"
step(S, 160.0)
local r2 = last("retKeep2")
check(r2 == nil or r2[2] == false, "RETKEEP off: SKIP2 not turned on")
-- 6. a 0.9.31 DLL (no SKIP2): retKeep2 on sends no SKIP2 ON and keeps the carriers off the list (64 units at most there)
calls = {}; Coop.jobs.cfg.retKeep = "skip"; Coop.jobs.cfg.retKeep2 = "on"; _G.OLD_DLL = true
step(S, 200.0)
local r6 = last("retKeep2")
check((r6 == nil or r6[2] == false) and listOf(last("retKeepSet")) == "3000", "an old DLL: no SKIP2, the ox alone on the list (" .. listOf(last("retKeepSet")) .. ")")
print(string.format("RESULT %d passed, %d failed", pass, fail))
if fail > 0 then error("FAIL") end
