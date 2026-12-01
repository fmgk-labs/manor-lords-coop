-- Lane 89 (round 13) desk test (no game): ON A FRIEND THE ARMY NOTE IS TAKEN ONCE A TICK (coop_world.lua W.proofQ;
-- switch Coop.world.cfg.qOnce). l89aa day 365, Q A1: three squads of a rival lord the host announced in one tick were
-- made here one by one in one tick and noted after each (36, 72, 108 within 31 ms): two counts no frame drew.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_qonce.lua [coop_world.lua]
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_world.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0; os.clock = function() return T end
local C = { modules = {} }; _G.Coop = C
function C.register(n, m) C.modules[n] = m; return m end
local function valid(o) return type(o) == "table" and not o.dead end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 + T end,
          log = function() end, send = function() end }
_G.FName = function(s) return s end
local ok, err = pcall(function() assert(loadfile(FILE))() end)
check(ok and C.world ~= nil, "coop_world.lua loads with a made-up core (" .. tostring(err) .. ")")
local W = C.world
local function run(role, qOnce)
  local S = { stats = {}, role = role, worlds = 1 }
  W.S = S; W.world = S.worlds; W.cfg.proof = true; W.cfg.qOnce = qOnce
  W.wd = W.wd or {}; W.wd.proof = { hist = {}, ends = {}, stat = { maxGap = 0, gaps = 0, reads = 0 }, scyc = 0, cyc = 0 }
  W.qDue = nil
  for _ = 1, 3 do T = T + 0.011; W.proofQ("N") end          -- three squads made from the host's lines of one tick
  local before = W.wd.proof.hist.Q and W.wd.proof.hist.Q.n or 0
  local tk = C.modules.world and C.modules.world.tick
  if not tk then print("    (no world tick registered)") end
  W.lastQErr = nil
  if tk then local okT, eT = pcall(tk, S, T); if not okT then print("    (tick: " .. tostring(eT) .. ")") end end
  local after = W.wd.proof.hist.Q and W.wd.proof.hist.Q.n or 0
  if W.lastQErr then print("    (the note: " .. W.lastQErr .. ")") end
  return before, after
end
local b1, a1 = run("friend", nil)
check(b1 == 0 and a1 == 1, string.format("1. a friend: three squads in one tick, one note at the world module's tick (notes %d before the tick, %d after)", b1, a1))
local b2, a2 = run("friend", false)
check(b2 == 3, string.format("2. Coop.world.cfg.qOnce = false: a note after each (as before: %d)", b2))
local b3 = run("host", nil)
check(b3 == 3, string.format("3. the host notes at once (its game made the squads: %d)", b3))
print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
