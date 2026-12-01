-- Desk test (lane 89, round 17, item 5; l89ai day 328 and l89aj day 339, en ENGINE buildingArr): THIS PLAYER'S OWN ACTS OUT BEFORE
-- THE CHECK READS (coop_town.lua T.flushOwn; coop_world.lua wideTick calls it before its sample reads; switch
-- Coop.town.cfg.flushOwn). The hook of a click records the act; its line leaves in the town module's tick, later in the
-- same frame; the world module's sample read the friend's building list in between. (own-click rule: sent before the
-- reading, the host's value within 3 s). No game; the harness is lane 88's t_build_wait.lua:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_ownflush.lua mod/ManorLordsCoop/Scripts/
local dir = ARG1 or (arg and arg[1]) or "mod/ManorLordsCoop/Scripts/"
if dir:sub(-1) ~= "/" and dir:sub(-1) ~= "\\" then dir = dir .. "/" end
math.tointeger = math.tointeger or function(v) if type(v) == "number" and v == math.floor(v) then return v end; return nil end
table.pack = table.pack or function(...) return { n = select("#", ...), ... } end
table.unpack = table.unpack or unpack
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local NOW = 1000.0
os.clock = function() return NOW end
_G.RegisterHook = function() return 1, 2 end
_G.FName = function(s) return { ToString = function() return s end } end
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
local P = "/Script/ManorLords.Region:"
local function param(v) return { get = function() return v end } end
local function build(role, name)
  local sent = {}
  local C = {}
  _G.Coop = C
  local mod
  C.register = function(n, m) if n == "town" then mod = m end end
  C.api = {
    un = function(x) return x end,
    valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
    far = function(ax, ay, bx, by, tol) return (ax - bx) ^ 2 + (ay - by) ^ 2 > (tol or 0) ^ 2 end, log = function(f, ...) end, now = function() return NOW end,
    send = function(line) sent[#sent + 1] = line end, isPaused = function() return false end,
    helper = function() return _G.HELPER81 end, btype = function(b) return type(b) == "table" and b.ty or 0 end,
  }
  local function obj(o, a) o.GetAddress = function() return a end; o.IsValid = function() return true end; return o end
  local lord = obj({}, 0x77)
  local hof = obj({ regionUniqueTag = { ToString = function() return "hof" end }, ownerPawn = lord,
    tradeRules = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 },
    target = {}, rule = {}, tax = {}, plim = {}, route = {} }, 0x500)
  local function hookOf(fn, ...)                              -- the game's hook fires before the routine
    local T = C.town; local args = { ... }; local ps = {}
    for i = 1, #args do ps[i] = param(args[i]) end
    T.onHook(P .. fn, param(hof), ps[1], ps[2], ps[3], ps[4])
  end
  function hof:changeTargetInventory(g, v) hookOf("changeTargetInventory", g, v); self.target[g] = v end
  C.s = { role = role, name = name, on = true, p1 = lord, stats = {}, eng = { buildingArr = {}, roads = {}, regions = { hof } } }
  assert(loadfile(dir .. "coop_town.lua"))()
  local T = C.town
  T.reset()
  local K = { C = C, T = T, hof = hof, sent = sent, mod = mod, S = C.s, n = 0 }
  function K.tick(dt) NOW = NOW + (dt or 0.016); mod.tick(C.s, NOW) end
  function K.ticks(sec) local t = 0; while t < sec do K.tick(0.05); t = t + 0.05 end end
  function K.townLines() local c = 0; for _, l in ipairs(sent) do if l:match("^T ") then c = c + 1 end end; return c end
  function K.clear() for i = #sent, 1, -1 do sent[i] = nil end end
  K.ticks(0.2)
  K.clear()
  return K
end

local K = build("friend", "friend1")
-- the player's click on this copy: the hook of changeTargetInventory records it
K.hof:changeTargetInventory(17, 25)
check(#(K.T.q or {}) == 1 and K.townLines() == 0, "a click recorded by the hook, nothing sent yet (queue " .. #(K.T.q or {}) .. ")")
local n = K.T.flushOwn(K.S)
check(n == 1 and K.townLines() == 1 and #K.T.q == 0, "flushOwn: the act's line leaves now (" .. tostring(K.sent[#K.sent]) .. ")")
K.tick(0.05)
check(K.townLines() == 1, "the module's own tick does not send it again")
-- an empty queue: nothing to do
check(K.T.flushOwn(K.S) == 0 and K.townLines() == 1, "an empty queue: nothing")
-- the switch, a join or resync, another session, inside a replay (depth): nothing leaves
K.hof:changeTargetInventory(17, 26)
K.T.cfg.flushOwn = false; check(K.T.flushOwn(K.S) == 0 and K.townLines() == 1, "Coop.town.cfg.flushOwn = false: nothing"); K.T.cfg.flushOwn = true
K.C.hold = true; check(K.T.flushOwn(K.S) == 0 and K.townLines() == 1, "a join or resync (C.hold): nothing"); K.C.hold = nil
check(K.T.flushOwn({ on = true }) == 0 and K.townLines() == 1, "another session's state: nothing")
K.T.depth = 1; check(K.T.flushOwn(K.S) == 0 and K.townLines() == 1, "inside a replay: nothing"); K.T.depth = 0
check(K.T.flushOwn(K.S) == 1 and K.townLines() == 2, "then it leaves (" .. tostring(K.sent[#K.sent]) .. ")")
-- two clicks of a frame leave in their order
K.hof:changeTargetInventory(17, 27); K.hof:changeTargetInventory(17, 28)
K.T.flushOwn(K.S)
local a, b = K.sent[#K.sent - 1], K.sent[#K.sent]
check(a:find("27", 1, true) ~= nil and b:find("28", 1, true) ~= nil and a ~= b, "two clicks of a frame leave in their order")
print(string.format("== %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
