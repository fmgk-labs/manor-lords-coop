-- Lane 87 desk test (no game), round 2 of 2026-11-21: the picture's residue over 3 s (coop_x_scene.lua; the design:
-- lanes/lane_s21_87/design_upgrades.txt sections 6 and 7). The watcher u87j: in the legs over 3 s the reads waited in
-- the module's priority set for most of the time. (Its house dropped at a list move is lane 86's class, fixed in
-- rel-0.2.8-int3 by Coop.walk: tests/lane86/t_walk_scene.lua.) Part 2 (design 8): u87n, the friend held a right
-- picture after a finish by its time rule; the host's picture now carries its building's state. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_residue.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local function valid(o) return type(o) == "table" and not o.dead end
local nextAddr = 0x9000
local function obj(t) nextAddr = nextAddr + 0x40; t.addr = t.addr or nextAddr; t.GetAddress = function(self) return self.addr end; t.IsValid = function(self) return not self.dead end; return t end
_G.StaticFindObject = function() return obj({}) end
local S = { role = "host", worlds = 1, loads = 1, eng = { buildingArr = {} }, p1 = obj({}) }
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
local sent = {}
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function() end, send = function(l) sent[#sent + 1] = l end }
assert(loadfile(SCRIPTS .. "coop_x_scene.lua"))()
local Q, MOD = C.scene, C.modules.scene
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local cfg = Q.cfg
MOD.onWorld(S)
local function house(t, x, y)
  local b = obj({ t = t, X = x * 10, Y = y * 10, isBeingUpgraded = false, Data = { constructed = true }, buildings = {}, Resources = {} })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  return b
end

print("[1. the frame's budget: one budget for any waiting work (it replaces the busy, backlog and hot tiers)]")
local frameBudget = upvalue(MOD.tick, "frameBudget")
check(frameBudget ~= nil and cfg.budgetWork ~= nil, "the module has one work budget (cfg.budgetWork) and works it out per frame")
if frameBudget and cfg.budgetWork then
  Q.firstDone = true; Q.job = nil; Q.pri = {}; Q.priT = {}; Q.acts = {}; Q.hotQ = {}; Q.hotQd = {}; Q.hot = {}
  check(frameBudget() == cfg.budget, "nothing waits: the small budget (" .. frameBudget() .. " ms)")
  Q.pri["5@5,5"] = true
  check(frameBudget() == cfg.budgetWork, "an ordinary read just marked: the work budget at once (" .. frameBudget() .. " ms; before, 0.3 ms for its first second)")
  Q.pri = {}; Q.job = { key = "5@5,5", j = 1 }
  check(frameBudget() == cfg.budgetWork, "a read going on (the job): the work budget")
  Q.job = nil; Q.hotQ = { "6@6,6" }
  check(frameBudget() == cfg.budgetWork, "a hot read waiting: the work budget")
  Q.hotQ = {}; Q.acts = { { "make", "9@9,9", "x" } }
  check(frameBudget() == cfg.budgetWork, "a friend's action waiting, of any building: the work budget")
  Q.acts = {}; Q.firstDone = false
  check(frameBudget() == cfg.budgetFirst, "before every building was read once, nothing waiting: budgetFirst")
  Q.pri["5@5,5"] = true
  check(frameBudget() == math.max(cfg.budgetFirst, cfg.budgetWork), "... and with work waiting: the larger")
  Q.pri = {}; Q.firstDone = true
  check(cfg.budgetWork > cfg.budgetFirst and cfg.budgetFirst > cfg.budget, "the budgets in order: small < first < work")
  check(cfg.budgetBusy == nil and cfg.budgetBacklog == nil, "the old tiers are gone (busy, backlog)")
end

print("[2. (design 8) the host's picture carries its building's state; a friend holds only a picture of another state]")
-- the core's own splitter of a link line (coop.lua), compiled from its source: the state must be a word of its own
local words
do
  local f = assert(io.open(SCRIPTS .. "coop.lua", "rb")); local src = f:read("*a"); f:close()
  local def = src:match("(local function words%(line%)[^\n]*end)")
  assert(def, "coop.lua's words()")
  words = assert(loadstring(def .. "\nreturn words"))()
end
local hostFinish = assert(upvalue(MOD.tick, "hostFinish"), "hostFinish")
local friendFinish = assert(upvalue(MOD.tick, "friendFinish"), "friendFinish")
local function slotBd(texts)
  local Bd = { slots = {}, n = #texts }
  for j, t in ipairs(texts) do
    local m, tail = t:match("^([^:]+):(.*)$")
    Bd.slots[j] = { a = j, on = true, rec = { s = t, m = m, t = tail, h = j * 7919 } }
  end
  return Bd
end
S.role = "host"; MOD.onWorld(S); sent = {}
local KEY = "8@9605,7353"
local Bd = slotBd({ "/Game/H.H:0:0:0:0", "/Game/W.W:100:0:0:90" }); Q.B[KEY] = Bd
hostFinish(KEY, Bd, { Z = 0 }, 1)
local pLine; for _, l in ipairs(sent) do if l:sub(1, 4) == "Q P " then pLine = l end end
check(pLine ~= nil and pLine:match(" 1$") ~= nil, "host: its picture ends with the building's state, 1 (upgrading): " .. tostring(pLine))
sent = {}
hostFinish(KEY, Bd, { Z = 0 }, 1)
check(#sent == 0, "host: the same pieces and the same state: nothing sent")
hostFinish(KEY, Bd, { Z = 0 }, 0)
local p2; for _, l in ipairs(sent) do if l:sub(1, 4) == "Q P " then p2 = l end end
check(p2 ~= nil and p2:match(" 0$") ~= nil, "host: the same pieces, the state now 0 (finished): a whole picture sent at once with it (" .. tostring(p2) .. ")")
sent = {}
Bd.slots[3] = { a = 3, on = true, rec = { s = "/Game/D.D:5:5:0:0", m = "/Game/D.D", t = "5:5:0:0", h = 31 } }; Bd.n = 3
hostFinish(KEY, Bd, { Z = 0 }, 0)
local d1; for _, l in ipairs(sent) do if l:sub(1, 4) == "Q D " then d1 = l end end
check(d1 ~= nil and d1:match(" 0$") ~= nil, "host: one piece more, the same state: a delta with the state (" .. tostring(d1) .. ")")
sent = {}
Bd.slots[3] = nil; Bd.n = 2
hostFinish(KEY, Bd, { Z = 0 }, -1)
local px; for _, l in ipairs(sent) do if l:sub(1, 4) == "Q P " or l:sub(1, 4) == "Q D " then px = l end end
check(px ~= nil and px:match(" x$") ~= nil, "host: a read the state changed in: sent with 'x' (" .. tostring(px) .. ")")
check(Bd.sentSt == -1, "host: the state is kept with the picture sent")
local work = assert(upvalue(MOD.tick, "work"), "work")
S.eng.buildingArr = {}; Q.firstDone = true; Q.keyframe(); sent = {}
work(S, T)
local pr; for _, l in ipairs(sent) do if l:sub(1, 4) == "Q P " then pr = l end end
check(pr ~= nil and pr:match(" x$") ~= nil, "host: a join's resend sends the state kept with that picture (" .. tostring(pr) .. ")")
-- the friend: the host's lines through the core's splitter
S.role = "friend"; MOD.onWorld(S)
local function feed(line) local w = words("17 1234.500 " .. line); return MOD.onMessage(S, "host", w[3], w, line) end
Q.meshPath[1] = "/Game/H.H"; Q.meshPath[2] = "/Game/W.W"; Q.hostMats["/Game/H.H"] = "-"; Q.hostMats["/Game/W.W"] = "-"
feed("Q P " .. KEY .. " 1/1 0 1:0:0:0:0;2:100:0:0:90 0")
check(Q.hostN[KEY] == 2 and Q.hostSt[KEY] == 0, "friend: the picture read with its state 0 (" .. tostring(Q.hostSt[KEY]) .. "), the pieces right (" .. tostring(Q.hostN[KEY]) .. ")")
feed("Q P 3@1,1 1/1 0 1:0:0:0:0")
check(Q.hostN["3@1,1"] == 1 and Q.hostSt["3@1,1"] == nil, "friend: a picture without a state (an older host): read as before, no state")
-- the hold: u87n's finish (the host's picture after its finish came before the friend's own finish)
local FB = { slots = {}, n = 0, ok = true }
Q.acts = {}; Q.hostAt[KEY] = T; T = T + 0.2; Q.flipAt[KEY] = T           -- the friend's own finish 0.2 s after the picture
local held0 = Q.stats.flipHeld or 0
friendFinish(S, KEY, FB, 0)
check(#Q.acts > 0 and (Q.stats.flipHeld or 0) == held0, "friend: its own finish a moment ago, the host's picture of the finished house (state 0) older: acted on at once (" .. #Q.acts .. " actions; the time rule held it)")
Q.acts = {}
feed("Q P " .. KEY .. " 1/1 0 1:0:0:0:0;2:100:0:0:90 1")                -- an older picture of the upgrade (state 1)
friendFinish(S, KEY, FB, 0)
check(#Q.acts == 0 and (Q.stats.flipHeld or 0) == held0 + 1, "friend: a host picture of the upgrade (state 1) after its own finish: held")
T = T + cfg.flipHold + 0.1
friendFinish(S, KEY, FB, 0)
check(#Q.acts > 0, "friend: flipHold later with no newer picture: the plan runs with what it has")
-- the host finished first, the friend not yet (its own state 1): held until it finishes or flipHold passes
Q.acts = {}; Q.flipAt[KEY] = nil
feed("Q P " .. KEY .. " 1/1 0 1:0:0:0:0;2:100:0:0:90 0")
friendFinish(S, KEY, FB, 1)
check(#Q.acts == 0, "friend: the host's picture of the finished house came while this copy still builds: held")
Q.flipAt[KEY] = T; T = T + 0.1
friendFinish(S, KEY, FB, 0)
check(#Q.acts > 0, "friend: its own finish then: acted on at once")
-- a lasting difference of states (no change on either side within flipHold): never held
Q.acts = {}; T = T + 10; Q.flipAt[KEY] = nil
friendFinish(S, KEY, FB, 1)
check(#Q.acts > 0, "friend: the states differ but neither changed within flipHold: not held")
-- an older host (no state): the time rule as before
Q.acts = {}; local K2 = "3@1,1"; local FB2 = { slots = {}, n = 0, ok = true }
Q.hostAt[K2] = T; T = T + 0.2; Q.flipAt[K2] = T
friendFinish(S, K2, FB2, 0)
check(#Q.acts == 0, "friend: no host state: its picture older than this copy's change is held (the time rule)")
S.role = "host"

print(string.format("RESULT: %d passed, %d failed", pass, fail))
