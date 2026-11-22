-- Lane 87 desk test (no game): the picture of a building during and after an upgrade (coop_x_scene.lua; the design:
-- lanes/lane_s21_87/design_upgrades.txt). Probe u87b: an upgrade's start, work and finish change which pieces the game
-- draws, not the lists' lengths, and the host's module read the parts again only every 30 s; a friend hid its pieces
-- to match for up to 26 s. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_hot.lua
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
local logs = {}
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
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
local hotStep = assert(upvalue(MOD.tick, "hotStep"), "hotStep")
local friendFinish = assert(upvalue(MOD.tick, "friendFinish"), "friendFinish")
local lensStep = assert(upvalue(MOD.tick, "lensStep"), "lensStep")
local cfg = Q.cfg
MOD.onWorld(S)

-- a house of the game's list (its pieces do not matter here)
local function house(t, x, y)
  local b = obj({ t = t, X = x * 10, Y = y * 10, isBeingUpgraded = false, Data = { constructed = true }, buildings = {}, Resources = {} })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  return b
end
local h = house(3, 9605, 7353); S.eng.buildingArr[1] = h
local rec = { a = h.addr, pos = 0, upg = false, cons = true }
C.snap = { buildings = function() return { rec } end, obj = function(r) return S.eng.buildingArr[r.pos + 1] end }
local function pri(k) return Q.pri[k] end
local nextJob = assert(upvalue(MOD.tick, "nextJob"), "nextJob")
local function queued(k) return Q.hotQd[k] == true end
local function drain() Q.hotQ = {}; Q.hotQd = {} end                 -- (the job loop took them)

print("[1. a building that starts an upgrade is hot: read in full every hotEvery, on any copy]")
hotStep(S, T)
check(next(Q.hot) == nil, "a finished building not being upgraded: not hot")
T = T + 1.0; h.isBeingUpgraded = true; h.t = 8; rec.upg = true      -- a level upgrade: 3@ becomes 8@ at its start
hotStep(S, T)
local k8 = "8@9605,7353"
check(Q.hot[k8] ~= nil and queued(k8), "upgrading: hot under its new key, queued for a read at once (" .. tostring(next(Q.hot)) .. ")")
check(Q.flipAt[k8] == T and Q.hint[k8] == 1 and Q.seen[k8] ~= nil, "the change noted; the renamed key found at its list place at once")
drain()
T = T + 0.2; hotStep(S, T)
check(not queued(k8), "0.2 s later: not yet again")
T = T + 0.35; hotStep(S, T)
check(queued(k8), "0.55 s later: queued again (hotEvery)")
T = T + 0.1; hotStep(S, T)
check(#Q.hotQ == 1, "a key waiting in the queue is not queued twice")
-- the job loop takes the hot queue and the priority set in turn
drain(); Q.pri = {}; Q.low = {}
Q.hotQ = { "a", "b" }; Q.hotQd = { a = true, b = true }; Q.pri = { p1 = true }; Q.turn = false
local j1 = nextJob(); local j2 = nextJob(); local j3 = nextJob(); local j4 = nextJob()
check(j1 == "a" and j2 == "p1" and j3 == "b" and j4 == nil, "in turn: hot a, the set's p1, hot b, then nothing (" .. tostring(j1) .. "," .. tostring(j2) .. "," .. tostring(j3) .. "," .. tostring(j4) .. ")")
Q.hotQ = { "c" }; Q.hotQd = { c = true }; Q.pri = { c = "goods" }; Q.turn = false
local jc, wc = nextJob()
check(jc == "c" and wc == nil and Q.pri.c == nil, "a hot key that also waits as a goods read: taken once, as a full read")
drain(); Q.pri = {}
-- the priority set oldest first: a key marked again and again does not keep the others waiting
Q.priT = {}; Q.turn = true                                          -- (the next pick is the set's: the hot queue is empty)
Q.pri = { a1 = true }; Q.priT = { a1 = T - 5 }; Q.pri.b1 = true; Q.priT.b1 = T - 1; Q.pri.c1 = true; Q.priT.c1 = T - 3
local o1 = nextJob(); local o2 = nextJob(); local o3 = nextJob()
check(o1 == "a1" and o2 == "c1" and o3 == "b1", "oldest mark first: a1 (5 s), c1 (3 s), b1 (1 s) (" .. tostring(o1) .. "," .. tostring(o2) .. "," .. tostring(o3) .. ")")
Q.pri = {}; Q.priT = {}

print("[2. the finish: hot for hotAfter more, then not]")
drain()
T = T + 1.0; h.isBeingUpgraded = false; rec.upg = false; local tFin = T
hotStep(S, T)
check(Q.hot[k8] ~= nil and Q.flipAt[k8] == tFin and queued(k8), "the finish: noted, still hot, queued at once")
drain(); T = tFin + 0.6; hotStep(S, T)
check(queued(k8), "0.6 s after the finish: queued again")
drain(); T = tFin + cfg.hotAfter - 0.1; hotStep(S, T)
check(Q.hot[k8] ~= nil and queued(k8), (cfg.hotAfter - 0.1) .. " s after the finish: still read")
drain(); T = tFin + cfg.hotAfter + 0.1; hotStep(S, T)
check(Q.hot[k8] == nil and not queued(k8), "past hotAfter: not hot, not read")

print("[3. a site is hot at siteEvery; its finish makes it hot at hotEvery]")
local s2 = house(18, 1000, 2000); s2.Data.constructed = false; S.eng.buildingArr[2] = s2
local rec2 = { a = s2.addr, pos = 1, upg = false, cons = false }
C.snap.buildings = function() return { rec, rec2 } end
drain(); hotStep(S, T)
check(Q.hot["18@1000,2000"] ~= nil and queued("18@1000,2000"), "a site under construction: hot, queued")
drain(); T = T + 1.0; hotStep(S, T)
check(not queued("18@1000,2000"), "1 s later: not yet (a site is read every siteEvery, " .. cfg.siteEvery .. " s)")
T = T + 1.1; hotStep(S, T)
check(queued("18@1000,2000"), "2.1 s later: queued again")
drain(); T = T + 0.3; rec2.cons = true; s2.Data.constructed = true; hotStep(S, T)
check(Q.flipAt["18@1000,2000"] == T, "its finish: the change noted")
drain(); T = T + 0.6; hotStep(S, T)
check(queued("18@1000,2000"), "0.6 s after its finish: queued again (hotEvery now)")
drain()

print("[4. without the native table the look-up pass gives the state]")
C.snap = nil
local h3 = house(3, 2000, 3000); S.eng.buildingArr[3] = h3
Q.hotNative = false
pcall(lensStep, S, T, 3, S.eng.buildingArr)
check(Q.hot["3@2000,3000"] == nil, "finished: not hot")
h3.isBeingUpgraded = true; local okL, eL = pcall(lensStep, S, T, 3, S.eng.buildingArr); if not okL then print("lensStep error: " .. tostring(eL)) end
check(Q.hot["3@2000,3000"] ~= nil and Q.flipAt["3@2000,3000"] == T, "its upgrade seen by the look-up pass: hot, the change noted")

print("[5. a friend: between its own change and the host's next picture nothing is done on the building]")
S.role = "friend"
local key = "8@9605,7353"
local Bd = { slots = {}, n = 0, ok = true }
local TEXT = "/Game/M.M:1:2:3:0"
Q.hostCnt[key] = { [TEXT] = { n = 1, m = "/Game/M.M", t = "1:2:3:0" } }; Q.hostSum[key] = 5; Q.hostN[key] = 1
Q.hostAt[key] = T - 1.0; Q.flipAt[key] = T; Q.acts = {}
local held0 = Q.stats.flipHeld or 0
friendFinish(S, key, Bd)
check(#Q.acts == 0 and (Q.stats.flipHeld or 0) == held0 + 1 and Bd.ok == false, "its own change 0 s ago, the host's picture 1 s older: held, nothing done")
T = T + 0.4; Q.hostAt[key] = T                                     -- the host's first picture after the change
friendFinish(S, key, Bd)
check(#Q.acts == 1 and Q.acts[1][1] == "make", "the host's picture after the change: the plan runs (" .. tostring(Q.acts[1] and Q.acts[1][1]) .. ")")
Q.acts = {}; Q.flipAt[key] = T; Q.hostAt[key] = T - 5.0
T = T + cfg.flipHold + 0.1
friendFinish(S, key, Bd)
check(#Q.acts == 1, "no new picture for flipHold: the plan runs with what it has")
Q.acts = {}; Q.flipAt[key] = nil; Q.hostAt[key] = T - 50.0
friendFinish(S, key, Bd)
check(#Q.acts == 1, "no change here: as before")

print("[5b. a friend's own building changes its state: the actions still waiting for it are dropped]")
local noteState = assert(upvalue(MOD.tick, "noteState"), "noteState")
Q.S = S                                                             -- (the module's world: a friend)
Q.acts = { { "hide", "9@9,9", 1 }, { "make", "7@7,7", "x" } }
Q.flags[0x77] = 1
noteState("9@9,9", 0x77, 0, T)
check(#Q.acts == 1 and Q.acts[1][2] == "7@7,7" and Q.flipAt["9@9,9"] == T, "its upgrade finished here: its waiting hide is dropped, the other building's make kept")

print("[6. setHost notes when the host's picture came]")
local setHost = assert(upvalue(MOD.onMessage, "setHost") or upvalue(MOD.tick, "setHost"), "setHost")
setHost("1@1,1", {})
check(Q.hostAt["1@1,1"] == T, "setHost: the time noted")
Q.acts = { { "hide", "1@1,1", 3 }, { "make", "2@2,2", "x" }, { "show", "1@1,1", 4 } }
setHost("1@1,1", {})
check(#Q.acts == 3, "setHost of a building that is not hot: its waiting actions stay (replaced after its read, as before)")
Q.hot["1@1,1"] = T + 5
setHost("1@1,1", {})
check(#Q.acts == 1 and Q.acts[1][2] == "2@2,2", "setHost of a hot building: its actions still waiting (planned on the older picture) are dropped, the others kept")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
