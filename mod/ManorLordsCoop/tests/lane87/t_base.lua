-- Lane 87 desk test (no game), round 3 of 2026-11-21 (the coordinator's three base faults; report 32): R, a building
-- whose place in the game's list moved is found again by its address, so a read marked for it is not dropped (g87d:
-- the host's module off its own game 10 s at 18@8894,-7750; g87b: a friend's own actor kept 4.2 s); V, a friend shows
-- one of its own hidden pieces again only where its game keeps the mesh visible, else it makes the piece (g87b:
-- 32@10240,8120 one piece short 2.75 s, the module counting a piece drawn that its game kept unseen). Run from the root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_base.lua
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
local function madeActor()
  local root = obj({})
  function root:SetMobility() end; function root:SetStaticMesh() end; function root:SetCollisionEnabled() end; function root:SetMaterial() end
  local a = obj({ StaticMeshComponent = root })
  function a:SetActorScale3D() end; function a:K2_SetActorRotation() end; function a:K2_DestroyActor() self.dead = true end
  function a:SetActorHiddenInGame(h) self.bHidden = h end
  return a
end
local sent, logs = {}, {}
local S = { role = "friend", worlds = 1, loads = 1, ticks = 1, on = true, eng = { buildingArr = {} }, p1 = obj({}) }
S.p1.GetWorld = function() return { SpawnActor = function() return madeActor() end } end
local recs, byAddr = {}, {}
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
C.snap = { buildings = function() return recs end, building = function(a) return byAddr[a] end,
           obj = function(r) local b = S.eng.buildingArr[r.pos + 1]; if b and b.addr == r.a then return b end end }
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
local resolve = assert(upvalue(MOD.tick, "resolve"), "resolve")
local plan = assert(upvalue(MOD.tick, "plan"), "plan")
local actsWhole = assert(upvalue(MOD.tick, "actsWhole"), "actsWhole")
local strHash = assert(upvalue(MOD.tick, "strHash"), "strHash")
MOD.tick(S, T)

local function piece(vis)
  local c = { vis = vis }; function c:IsVisible() return self.vis end
  local p = obj({ bHidden = false, StaticMeshComponent = c })
  function p:SetActorHiddenInGame(h) self.bHidden = h end
  return p
end
local function building(t, x, y)
  local b = obj({ t = t, X = x * 10, Y = y * 10, buildings = { piece(true) }, Resources = { piece(false), piece(false) },
                  isBeingUpgraded = false, Data = { constructed = true } })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  return b, string.format("%d@%d,%d", t, x, y)
end

print("[1. R: the list moved under a building; it is found again by its address]")
local arr = S.eng.buildingArr
local b1, K1 = building(18, 8894, -7750)
local other = building(3, 9000, 7000)
arr[1] = other; arr[2] = b1
Q.hint[K1] = 2
Q.keyAddr = Q.keyAddr or {}
Q.keyAddr[K1] = b1.addr
check(resolve(S, K1) == b1, "at its hint: found")
local newcomer = building(4, 9100, 7100)
table.insert(arr, 1, newcomer)                                     -- a building before it came: it is at 3 now
byAddr[b1.addr] = { a = b1.addr, pos = 2 }                         -- the native record's place (0-based)
local h0 = Q.stats.hintMoved or 0
check(resolve(S, K1) == b1 and Q.hint[K1] == 3 and (Q.stats.hintMoved or 0) == h0 + 1, "the hint stale: found at the native record's place, the hint put right (hintMoved)")
table.remove(arr, 1); byAddr[b1.addr] = nil                        -- it moved back to 2; no native record now
local f0 = Q.stats.hintFound or 0
check(resolve(S, K1) == b1 and Q.hint[K1] == 2 and (Q.stats.hintFound or 0) == f0 + 1, "no native record: found by a search of the list (hintFound)")
b1.dead = true
local l0 = Q.stats.resolveLost or 0
check(resolve(S, K1) == nil and (Q.stats.resolveLost or 0) == l0 + 1, "a building that is gone: not found, counted resolveLost")
b1.dead = nil

print("[2. R: a read marked while the hint was stale is carried out, not dropped]")
local b2, K2 = building(18, 9400, 7460)
for i = #arr, 1, -1 do arr[i] = nil end
arr[1] = other; arr[2] = newcomer; arr[3] = b2
Q.hint[K2] = 2                                                     -- stale: newcomer stands there
Q.keyAddr[K2] = b2.addr; byAddr[b2.addr] = { a = b2.addr, pos = 2 }
Q.B[K2] = nil; Q.job = nil; Q.pri = { [K2] = true }; Q.hotQ = {}; Q.hotQd = {}; Q.acts = {}
local work = assert(upvalue(MOD.tick, "work"), "work")
pcall(work, S, T)
check(Q.B[K2] and Q.B[K2].n == 3 and Q.job == nil, "the marked read of the moved building done (its 3 places read)")

print("[3. V: a friend shows its own hidden piece only where the game keeps the mesh visible, else makes it]")
local MG = "/Game/A/SM_Good.SM_Good"; mesh(MG)
local b3, K3 = building(32, 10240, 8120)
arr[4] = b3; Q.hint[K3] = 4; Q.keyAddr[K3] = b3.addr
local Bd = { slots = {}, n = 3, n1 = 1 }
local function rec(j) local s = MG .. ":" .. j .. ":0:0:0"; return { s = s, m = MG, t = j .. ":0:0:0", h = strHash(s) } end
Bd.slots[1] = { a = b3.buildings[1].addr, on = true, rec = rec(1) }
-- place 2: hidden by the module, its mesh invisible (the game shows it by its stock); place 3: hidden, mesh visible
Bd.slots[2] = { a = b3.Resources[1].addr, on = false, mine = true, vis = false, rec = rec(2) }
Bd.slots[3] = { a = b3.Resources[2].addr, on = false, mine = true, vis = true, rec = rec(3) }
b3.Resources[1].bHidden = true; b3.Resources[2].bHidden = true; b3.Resources[2].StaticMeshComponent.vis = true
Q.B[K3] = Bd
local cnt = {}
for j = 1, 3 do local r = rec(j); cnt[r.s] = { n = 1, m = MG, t = r.t } end
Q.hostCnt[K3] = cnt; Q.hostSum[K3] = 1; Q.hostN[K3] = 3; Q.hostMats[MG] = "-"
local acts = plan(K3, Bd)
local shows, makes = {}, 0
for _, a in ipairs(acts) do if a[1] == "show" then shows[#shows + 1] = a[3] elseif a[1] == "make" then makes = makes + 1 end end
check(#shows == 1 and shows[1] == 3 and makes == 1, "place 3 (mesh visible) shown, place 2's piece made instead (shows " .. table.concat(shows, ",") .. ", makes " .. makes .. ")")
-- a show whose mesh the game hides by then: not counted as drawn
Bd.slots[3].vis = true; b3.Resources[2].StaticMeshComponent.vis = false
Q.acts = { { "show", K3, 3 } }; actsWhole(S, T, 0.3)
check(Bd.slots[3].on == false and (Q.stats.shownUnseen or 0) == 1, "a show its game keeps unseen: not counted drawn (shownUnseen)")
b3.Resources[2].StaticMeshComponent.vis = true; b3.Resources[2].bHidden = true; Bd.slots[3].mine = true; Bd.slots[3].on = false
Q.acts = { { "show", K3, 3 } }; actsWhole(S, T, 0.3)
check(Bd.slots[3].on == true and b3.Resources[2].bHidden == false, "a show with its mesh visible: drawn")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
