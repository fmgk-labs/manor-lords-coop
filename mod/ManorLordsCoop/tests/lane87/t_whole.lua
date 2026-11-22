-- Lane 87 desk test (no game), round 3 of 2026-11-21 (the lead's item 2): a friend carries out one building's plan
-- whole in one frame, so it never draws a state between its own pieces and the host's (coop_x_scene.lua, actsWhole and
-- planOk). u87p: 44 s of the friend's counts outside the owner's bar had a plan's actions waiting (119@10400,6880:
-- 97 of its own hidden and 42 of the host's made, 51 actions still waiting). Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_whole.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local function valid(o) return type(o) == "table" and not o.dead end
local nextAddr = 0x5000
local function addr() nextAddr = nextAddr + 0x40; return nextAddr end
local function obj(t) t.addr = t.addr or addr(); t.GetAddress = function(self) return self.addr end; t.IsValid = function(self) return not self.dead end; return t end
local MESHES = {}
local function mesh(path) MESHES[path] = MESHES[path] or obj({ path = path, GetFullName = function(self) return "StaticMesh " .. self.path end }); return MESHES[path] end
_G.StaticFindObject = function(path)
  if path == "/Script/Engine.StaticMeshActor" or path == "/Script/Engine.StaticMeshComponent" then return obj({}) end
  return MESHES[path]
end
_G.LoadAsset = function(path) return MESHES[path] end
-- the actors this module makes (SpawnActor)
local spawned = 0
local function madeActor()
  spawned = spawned + 1
  local root = obj({})
  function root:SetMobility() end; function root:SetStaticMesh() end; function root:SetCollisionEnabled() end; function root:SetMaterial() end
  local a = obj({ StaticMeshComponent = root })
  function a:SetActorScale3D() end; function a:K2_SetActorRotation() end; function a:K2_DestroyActor() self.dead = true end
  function a:SetActorHiddenInGame(h) self.bHidden = h end
  return a
end
local sent, logs = {}, {}
local S = { role = "friend", worlds = 1, loads = 1, eng = { buildingArr = {} }, p1 = obj({}) }
S.p1.GetWorld = function() return { SpawnActor = function() return madeActor() end } end
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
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
local actsWhole = upvalue(MOD.tick, "actsWhole")
local plan = assert(upvalue(MOD.tick, "plan"), "plan")
MOD.onWorld(S)
Q.Sfriend = S

-- a building of the friend's game at list place i: own pieces (actors) at its "buildings" places
local M1, M2 = "/Game/A/SM_Own.SM_Own", "/Game/A/SM_Host.SM_Host"
mesh(M1); mesh(M2)
local function building(t, x, y, nOwn, i)
  local b = obj({ t = t, X = x * 10, Y = y * 10, buildings = {}, Resources = {} })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  for j = 1, nOwn do
    local p = obj({ bHidden = false })
    function p:SetActorHiddenInGame(h) self.bHidden = h end
    b.buildings[j] = p
  end
  S.eng.buildingArr[i] = b
  local key = string.format("%d@%d,%d", t, x, y)
  Q.hint[key] = i
  -- this module's read of it: every own piece on, its record (mesh and place)
  local Bd = { slots = {}, n = nOwn, n1 = nOwn }
  for j = 1, nOwn do
    local s = M1 .. ":" .. j .. ":0:0:0"
    Bd.slots[j] = { a = b.buildings[j].addr, on = true, rec = { s = s, m = M1, t = j .. ":0:0:0", h = j } }
  end
  Q.B[key] = Bd
  return b, key, Bd
end
-- the host's picture of it: n pieces of another mesh (the friend lacks them all), none of the friend's own
local function hostPicture(key, n)
  local cnt = {}
  for j = 1, n do local s = M2 .. ":" .. (100 + j) .. ":0:0:0"; cnt[s] = { n = 1, m = M2, t = (100 + j) .. ":0:0:0" } end
  Q.hostCnt[key] = cnt; Q.hostSum[key] = 1; Q.hostN[key] = n
  Q.meshPath = Q.meshPath or {}; Q.hostMats[M2] = "-"
end

print("[1. one building's plan is carried out whole in one frame]")
check(actsWhole ~= nil, "the module carries out its plans whole (actsWhole)")
if actsWhole then
  local b, K, Bd = building(119, 10400, 6880, 10, 1)
  hostPicture(K, 30)
  Q.acts = plan(K, Bd)
  local nActs = #Q.acts
  check(nActs == 40, "the plan: hide its 10 own pieces, make the host's 30 (" .. nActs .. " actions)")
  actsWhole(S, T, 0.3)
  local hidden = 0; for j = 1, 10 do if b.buildings[j].bHidden then hidden = hidden + 1 end end
  check(#(Q.made[K] or {}) == 30 and hidden == 10 and #Q.acts == 0, "all of it in one frame: 30 made, 10 hidden, nothing left (before: 2 new actors a frame, 8 for a hot building)")
  check((Q.stats.plansWhole or 0) == 1 and (Q.stats.planMax or 0) == 40, "counted plansWhole and planMax")

  print("[2. a plan its building changed under is not carried out at all, and the building is read again]")
  local b2, K2, Bd2 = building(32, 10240, 8120, 6, 2)
  hostPicture(K2, 4)
  Q.acts = plan(K2, Bd2)
  local np = #Q.acts
  local x = obj({ bHidden = false }); function x:SetActorHiddenInGame(h) self.bHidden = h end
  b2.buildings[3] = x                                                -- another actor at a read place since the read
  local made0, stale0 = #(Q.made[K2] or {}), Q.stats.plansStale or 0
  actsWhole(S, T, 0.3)
  local hid2 = 0; for j = 1, 6 do if b2.buildings[j].bHidden then hid2 = hid2 + 1 end end
  check(np == 10 and #(Q.made[K2] or {}) == made0 and hid2 == 0, "nothing of it done: no piece made, none hidden (" .. np .. " actions dropped whole)")
  check((Q.stats.plansStale or 0) == stale0 + 1 and Q.pri[K2] == true, "counted plansStale; the building marked to be read again")

  print("[3. only the plans asked for; the others stay whole and in their order]")
  local b3, K3, Bd3 = building(18, 9400, 7460, 3, 3)
  local b4, K4, Bd4 = building(89, 10020, 8120, 3, 4)
  hostPicture(K3, 2); hostPicture(K4, 2)
  Q.acts = {}
  for _, a in ipairs(plan(K3, Bd3)) do Q.acts[#Q.acts + 1] = a end
  for _, a in ipairs(plan(K4, Bd4)) do Q.acts[#Q.acts + 1] = a end
  local n4 = 0; for _, a in ipairs(Q.acts) do if a[2] == K4 then n4 = n4 + 1 end end
  actsWhole(S, T, 0.3, { [K3] = true })
  local left4, other = 0, 0; for _, a in ipairs(Q.acts) do if a[2] == K4 then left4 = left4 + 1 else other = other + 1 end end
  check(#(Q.made[K3] or {}) == 2 and left4 == n4 and other == 0, "the asked building done whole, the other's plan kept whole (" .. left4 .. " of " .. n4 .. ")")

  print("[4. a whole plan does not stop at the frame's spawn limit or budget]")
  local b5, K5, Bd5 = building(99, 9200, 7300, 0, 5)
  hostPicture(K5, 120)
  Q.acts = plan(K5, Bd5)
  local sp0 = spawned
  actsWhole(S, T, 0.3)
  check(spawned - sp0 == 120 and #(Q.made[K5] or {}) == 120, "120 new actors in one frame for one building (" .. (spawned - sp0) .. ")")
end

print("[5. this copy's own call changed a building's state: it is read first in the next frame]")
local hotStep = upvalue(MOD.tick, "hotStep")
check(Q.changedHere ~= nil and hotStep ~= nil, "the module takes the hint (Q.changedHere)")
if Q.changedHere and hotStep then
  local b6, K6 = building(3, 9639, 7581, 2, 6)
  S.ticks = 10; Q.hotQ = {}; Q.hotQd = {}
  Q.acts = { { "hide", K6, 1 }, { "make", "1@1,1", "x" } }
  Q.changedHere(b6)
  check(Q.flipAt[K6] == T and Q.hot[K6] ~= nil and #Q.acts == 1 and Q.acts[1][2] == "1@1,1", "the call's tick: its change noted, hot, its old plan dropped (another building's kept)")
  hotStep(S, T)
  check(not Q.hotQd[K6], "not read in the call's own tick (the game changes its pieces after the call)")
  S.ticks = 11; Q.hotQ = { "8@1,1" }; Q.hotQd = { ["8@1,1"] = true }
  hotStep(S, T)
  check(Q.hotQ[1] == K6 and (Q.stats.changedRead or 0) == 1, "the next frame: first in the hot queue (" .. tostring(Q.hotQ[1]) .. ")")
end

print("[6. a made piece whose mesh this copy cannot load drops out alone; the rest of the plan is carried out]")
if actsWhole then
  local b7, K7, Bd7 = building(93, 9293, 7476, 3, 7)
  local M3 = "/Game/A/SM_NotHere.SM_NotHere"                         -- no such mesh on this copy (StaticFindObject, LoadAsset: nil)
  Q.hostCnt[K7] = { [M2 .. ":101:0:0:0"] = { n = 1, m = M2, t = "101:0:0:0" }, [M3 .. ":102:0:0:0"] = { n = 1, m = M3, t = "102:0:0:0" } }
  Q.hostSum[K7] = 1; Q.hostN[K7] = 2
  Q.acts = plan(K7, Bd7)
  local np7, stale0, nm0 = #Q.acts, Q.stats.plansStale or 0, Q.stats.plansNoMesh or 0
  Q.pri[K7] = nil
  actsWhole(S, T, 0.3)
  local hid7 = 0; for j = 1, 3 do if b7.buildings[j].bHidden then hid7 = hid7 + 1 end end
  check(np7 == 5 and hid7 == 3 and #(Q.made[K7] or {}) == 1 and #Q.acts == 0, "its 3 own pieces hidden and the loadable host piece made; the other make dropped (" .. np7 .. " actions, " .. hid7 .. " hidden, " .. #(Q.made[K7] or {}) .. " made)")
  check((Q.stats.plansNoMesh or 0) == nm0 + 1 and (Q.stats.plansStale or 0) == stale0 and Q.pri[K7] == nil, "counted plansNoMesh; the plan not refused, the building not marked to be read again")
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
