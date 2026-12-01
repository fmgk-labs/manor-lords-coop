-- Lane 87 desk test (no game), round 3 of 2026-11-21 (report 31 B): THE GOODS IN THE FRAME OF A STOCK CHANGE
-- (coop_x_scene.lua Q.goodsNow, goodsStep, readGoodsNow, the hot step's stock changes, and a read's goods places
-- finished in its frame). g87a: the game redraws a building's goods in the frame its stock changes; the scene module
-- read them 0.24 to 0.29 s later at the median (up to 1.7 s), so a friend drew one of the host's pieces twice (its
-- own actor and its game's own piece) and the host's module stayed one change behind. Cases 8 to 14 (the coordinator's
-- items of 16:00): the site watch (a building being built read whole every frame after a make there), F3 (a finish's
-- made actors that double its own pieces), the one switch (cfg.goodsNowOn), the keys not found; 15 and 16: the finish
-- read (a site finished in the call read whole in it) and a full read of lists of other lengths. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_goods.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
local STEP = 0
os.clock = function() T = T + STEP; return T end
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
local S = { role = "friend", worlds = 1, loads = 1, ticks = 1, on = true, eng = { buildingArr = {} }, p1 = obj({}) }
S.p1.GetWorld = function() return { SpawnActor = function() return madeActor() end } end
local recs = {}
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
C.snap = { buildings = function() return recs end, building = function() return nil end,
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
local plan = assert(upvalue(MOD.tick, "plan"), "plan")
local actsWhole = assert(upvalue(MOD.tick, "actsWhole"), "actsWhole")
local strHash = assert(upvalue(MOD.tick, "strHash"), "strHash")
local hotStep = assert(upvalue(MOD.tick, "hotStep"), "hotStep")
local goodsStep = upvalue(MOD.tick, "goodsStep")
local work = assert(upvalue(MOD.tick, "work"), "work")
local readGoodsNow = assert(upvalue(MOD.tick, "readGoodsNow"), "readGoodsNow")
local friendFinish = assert(upvalue(MOD.tick, "friendFinish"), "friendFinish")
local drawnSum = assert(upvalue(MOD.tick, "drawnSum"), "drawnSum")
local resolve = assert(upvalue(MOD.tick, "resolve"), "resolve")
MOD.tick(S, T)                                                        -- fresh(S): the module's tables for this world

-- a building: two parts and three goods places, each an actor with a visible mesh component (the game's own)
local MP, MG = "/Game/A/SM_Part.SM_Part", "/Game/A/SM_Good.SM_Good"
mesh(MP); mesh(MG)
local function piece(vis)
  local c = { vis = vis }; function c:IsVisible() return self.vis end
  local p = obj({ bHidden = false, StaticMeshComponent = c })
  function p:SetActorHiddenInGame(h) self.bHidden = h end
  return p
end
local function building(t, x, y, i)
  local b = obj({ t = t, X = x * 10, Y = y * 10, buildings = { piece(true), piece(true) }, Resources = { piece(false), piece(false), piece(false) },
                  isBeingUpgraded = false, Data = { constructed = true } })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  S.eng.buildingArr[i] = b
  local key = string.format("%d@%d,%d", t, x, y)
  Q.hint[key] = i; Q.seen[key] = Q.pass
  -- this module's read of it: parts on, goods off; each place's record (mesh and place)
  local Bd = { slots = {}, n = 5, n1 = 2, gr = 1 }
  for j = 1, 5 do
    local m = j <= 2 and MP or MG
    local s = m .. ":" .. j .. ":0:0:0"
    local x = j <= 2 and b.buildings[j] or b.Resources[j - 2]
    Bd.slots[j] = { a = x.addr, on = j <= 2, vis = j <= 2, rec = { s = s, m = m, t = j .. ":0:0:0", h = strHash(s) } }
  end
  Q.B[key] = Bd
  return b, key, Bd
end
-- the host's picture: its parts and its first goods place drawn
local function hostPicture(key, goods)
  local cnt, sum, n = {}, 0, 0
  for j = 1, 2 + goods do
    local m = j <= 2 and MP or MG
    local s = m .. ":" .. j .. ":0:0:0"
    cnt[s] = { n = 1, m = m, t = j .. ":0:0:0" }; sum = (sum + strHash(s)) % 9007199254740881; n = n + 1
  end
  Q.hostCnt[key] = cnt; Q.hostSum[key] = sum; Q.hostN[key] = n; Q.hostMats[MG] = "-"; Q.hostMats[MP] = "-"
end
local function made(key) return #(Q.made[key] or {}) end

print("[1. G1, a friend: its own write redrew a goods piece its actor stood for: read and put right in the same call]")
local b1, K1, Bd1 = building(18, 9400, 7460, 1)
hostPicture(K1, 1)
Q.acts = plan(K1, Bd1); actsWhole(S, T, 0.3)
check(made(K1) == 1, "before: the host's goods piece drawn by the friend's own actor (its game hides its own)")
b1.Resources[1].StaticMeshComponent.vis = true                           -- the write: the game shows its own piece now
check(Q.goodsNow ~= nil, "the module takes the facts module's hint (Q.goodsNow)")
if Q.goodsNow then
  local gr0 = Bd1.gr
  Q.goodsNow(K1)
  check(Bd1.slots[3].on == true and Bd1.gr == gr0 + 1, "its goods places read in the call (place 3 on, a goods read counted)")
  check(made(K1) == 0, "the actor taken away in the same call: the piece drawn once (" .. made(K1) .. " made)")
  check((Q.stats.goodsNow or 0) == 1 and (Q.stats.goodsWhole or 0) == 1 and Q.g1[K1] and Q.g1[K1].changed == true, "counted goodsNow, goodsWhole; the read noted as a change")
end

print("[2. G1: a hot building (a site, an upgrade) is read whole in the call, its parts too (g87e 99@9200,7300: it went")
print("    to the hot queue and its own write's redraw was answered a frame late)]")
local b2, K2, Bd2 = building(32, 10240, 8120, 2)
Q.hot[K2] = T + 10; Q.hotQ = {}; Q.hotQd = {}
b2.buildings[2].StaticMeshComponent.vis = false                          -- the game took one of its parts away since the read
b2.Resources[2].StaticMeshComponent.vis = true                           -- and showed a goods piece
if Q.goodsNow then
  local gr0 = Bd2.gr
  Q.goodsNow(K2)
  check(Bd2.gr == gr0 + 1 and (Q.stats.goodsHot or 0) == 1 and not Q.hotQd[K2] and #Q.hotQ == 0, "read in the call, not sent to the hot queue; counted goodsHot")
  check(Bd2.slots[2].on == false and Bd2.slots[4].on == true, "its parts read too (part 2 off) and its goods (place 4 on)")
end
Q.hot[K2] = nil; Q.hotQ = {}; Q.hotQd = {}

print("[3. G1: lists of other lengths since the read: the usual read is marked, nothing read in the call]")
local b3, K3, Bd3 = building(89, 10020, 8120, 3)
b3.Resources[4] = piece(true)
if Q.goodsNow then
  local gr0 = Bd3.gr
  Q.pri[K3] = nil
  Q.goodsNow(K3)
  check(Q.pri[K3] == true and Bd3.gr == gr0 and (Q.stats.goodsQueued or 0) == 1, "marked for the usual read, counted goodsQueued")
end
Q.pri[K3] = nil

print("[4. G2: a native record whose stock changed: its goods read whole in that frame, and again 10 frames later]")
local b4, K4, Bd4 = building(18, 8894, -7750, 4)
hostPicture(K4, 0)
recs[1] = { a = b4.addr, pos = 3, ver = 1, t = 18, inv = { [16] = 3 }, upg = false, cons = true }
Q.keyAt[4] = { b4.addr, K4, 18 }
check(goodsStep ~= nil, "the module has the step (goodsStep)")
if goodsStep then
  S.ticks = 10; hotStep(S, T); goodsStep(S)
  check(not Q.goodsDue[K4] and (Q.stats.goodsStock or 0) == 0, "the first look at a record: nothing (no stock change yet)")
  recs[1].ver = 2; recs[1].inv = { [16] = 4 }                         -- the game's stock change (and its redraw)
  b4.Resources[2].StaticMeshComponent.vis = true
  local gr0 = Bd4.gr
  S.ticks = 11; hotStep(S, T)
  check(Q.goodsDue[K4] == true and Q.goodsLater[K4] == 11 + Q.cfg.goodsLaterTicks, "the change seen in the hot step's walk; the second read noted 10 frames on")
  goodsStep(S)
  check(Bd4.gr == gr0 + 1 and (Q.stats.goodsStock or 0) == 1, "read whole in that frame (a goods read), counted goodsStock")
  check(made(K4) == 0 and Bd4.slots[4].mine == true, "the friend's plan carried out in that frame: its own extra piece hidden (the host shows no goods)")
  S.ticks = 15; goodsStep(S)
  check((Q.stats.goodsLater or 0) == 0 and Q.goodsLater[K4] ~= nil, "not before its frame")
  S.ticks = 21; goodsStep(S)
  check((Q.stats.goodsLater or 0) == 1 and Q.goodsLater[K4] == nil, "the second read 10 frames later, counted goodsLater")
  recs[1].ver = 3                                                     -- another field of the record (no stock change)
  S.ticks = 22; hotStep(S, T)
  check(not Q.goodsDue[K4], "a record changed in another field: no goods read")
end

print("[5. G2 on a friend after G1: a change found right after its write's read found none is counted]")
if goodsStep and Q.goodsNow then
  local b5, K5, Bd5 = building(8, 9328, 7620, 5)
  hostPicture(K5, 0)
  S.ticks = 30
  Q.goodsNow(K5)                                                     -- the write's read: nothing changed (yet)
  check(Q.g1[K5] and Q.g1[K5].changed == false, "the write's read found no change")
  b5.Resources[3].StaticMeshComponent.vis = true                     -- the game's redraw a frame later
  Q.goodsDue[K5] = true; S.ticks = 31; goodsStep(S)
  check((Q.stats.goodsG2Late or 0) == 1, "the frame after: the change found, counted goodsG2Late (the write's read came early)")
end

print("[6. the host: its new picture sent in the frame of the read]")
if goodsStep then
  S.role = "host"
  local b6, K6, Bd6 = building(32, 9109, -8323, 6)
  Bd6.sent = {}; Bd6.sentSum = -1; Bd6.sentN = -1
  b6.Resources[1].StaticMeshComponent.vis = true
  sent = {}
  Q.goodsDue[K6] = true; S.ticks = 40; goodsStep(S)
  local got = false; for _, l in ipairs(sent) do if l:find(K6, 1, true) and (l:find("^Q P") or l:find("^Q D")) then got = true end end
  check(got, "a picture line of it sent in that frame (" .. tostring(sent[1]) .. ")")
  S.role = "friend"
end

print("[7. G3: a read that reaches its goods places finishes them in its frame, whatever the budget]")
do
  local b7, K7, Bd7 = building(117, 9740, 6460, 7)
  for j = 1, 8 do b7.Resources[j] = piece(j % 2 == 0) end              -- 2 parts, 8 goods places
  Q.B[K7] = nil                                                      -- never read: a full read
  Q.job = { key = K7, j = 1 }
  Q.acts = {}; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}; Q.goodsDue = {}; Q.goodsLater = {}
  STEP = 0.001                                                       -- every look at the clock 1 ms later: the 8 ms budget ends inside the goods
  local okW = pcall(work, S, T)
  STEP = 0
  local Bd = Q.B[K7]
  check(okW and Bd and Bd.n == 10 and Q.job == nil, "the read done in one frame: its 8 goods places all read (" .. tostring(Bd and Bd.n) .. " places, job " .. tostring(Q.job and Q.job.key) .. ")")
end

-- (round 3, the coordinator's items of 16:00) a site: nParts part places (its game shows the first nShown) and three
-- goods places, read by this module as they stand
local function site(t, x, y, i, nParts, nShown)
  local parts = {}; for j = 1, nParts do parts[j] = piece(j <= nShown) end
  local b = obj({ t = t, X = x * 10, Y = y * 10, buildings = parts, Resources = { piece(false), piece(false), piece(false) },
                  isBeingUpgraded = false, Data = { constructed = false } })
  function b:K2_GetActorLocation() return { X = self.X, Y = self.Y, Z = 0 } end
  S.eng.buildingArr[i] = b
  local key = string.format("%d@%d,%d", t, x, y)
  Q.hint[key] = i; Q.seen[key] = Q.pass
  local Bd = { slots = {}, n = nParts + 3, n1 = nParts, gr = 1 }
  for j = 1, nParts + 3 do
    local m = j <= nParts and MP or MG
    local s = m .. ":" .. j .. ":0:0:0"
    local xx = j <= nParts and b.buildings[j] or b.Resources[j - nParts]
    Bd.slots[j] = { a = xx.addr, on = j <= nShown, vis = j <= nShown, rec = { s = s, m = m, t = j .. ":0:0:0", h = strHash(s) } }
  end
  Q.B[key] = Bd
  return b, key, Bd
end
-- the host's picture of the places named (by this copy's place numbers), come now
local function hostShows(key, places, nParts)
  local cnt, sum, n = {}, 0, 0
  for _, j in ipairs(places) do
    local m = j <= nParts and MP or MG
    local s = m .. ":" .. j .. ":0:0:0"
    cnt[s] = { n = 1, m = m, t = j .. ":0:0:0" }; sum = (sum + strHash(s)) % 9007199254740881; n = n + 1
  end
  Q.hostCnt[key] = cnt; Q.hostSum[key] = sum; Q.hostN[key] = n; Q.hostMats[MG] = "-"; Q.hostMats[MP] = "-"
  Q.hostAt[key] = T
end
local function st(k) return Q.stats[k] or 0 end
local function drawnIsHost(key) local sum, n = drawnSum(key, Q.B[key]); return sum == Q.hostSum[key] and n == Q.hostN[key] end
Q.acts = {}; Q.planNew = {}

print("[8. the site watch (g87e 118@9820,6620): the host shows a new piece this copy's game does not; its own game")
print("    later shows a part of its own, ANOTHER record (g87f 715.911), with no write: read and put right in its frame]")
do
  T = 300.0; S.ticks = 300
  local b8, K8, Bd8 = site(118, 9820, 6620, 8, 3, 2)
  hostShows(K8, { 1, 2 }, 3)
  local X = MP .. ":9:0:0:0"                                         -- the host's new piece: a record this copy lacks
  Q.hostCnt[K8][X] = { n = 1, m = MP, t = "9:0:0:0" }
  Q.hostSum[K8] = (Q.hostSum[K8] + strHash(X)) % 9007199254740881; Q.hostN[K8] = Q.hostN[K8] + 1
  readGoodsNow(S, K8, true)
  check(made(K8) == 1 and Q.made[K8][1].s == X and drawnIsHost(K8), "the host's piece drawn at once by its own actor (3 pieces)")
  check(Q.siteWatch[K8] and math.abs(Q.siteWatch[K8] - (300.0 + Q.cfg.siteWatch)) < 1e-9 and st("siteWatches") == 1, "the site watched siteWatch s from the make (siteWatches 1)")
  S.ticks = 301; T = 300.4; goodsStep(S)
  check(st("siteRead") == 1 and st("siteWatchFixed") == 0 and made(K8) == 1, "read whole the next frame (siteRead), nothing to put right")
  b8.buildings[3].StaticMeshComponent.vis = true                     -- its own game shows its own third part, no write
  S.ticks = 302; T = 300.9; goodsStep(S)
  check(Bd8.slots[3].mine == true and made(K8) == 1 and drawnIsHost(K8), "in that frame: its own part hidden, the actor kept: the host's 3 pieces, none twice")
  check(st("siteWatchFixed") == 1, "the watch read that put it right counted (siteWatchFixed 1)")
  S.ticks = 303; T = 302.1; goodsStep(S)
  check(Q.siteWatch[K8] and st("siteRead") == 3 and made(K8) == 1, "its actor still stands: still read every frame (g87h 25@9120,7100: its own part 8 s after the make)")
  hostShows(K8, { 1, 2 }, 3)                                         -- the host's piece gone: the actor goes
  S.ticks = 304; T = 302.5; goodsStep(S)
  check(made(K8) == 0 and st("siteRead") == 4, "the host's piece gone: the actor taken away in the watch's read")
  S.ticks = 305; T = 303.0; goodsStep(S)
  check(st("siteRead") == 5, "read on siteWatch s after the last read with an actor standing")
  S.ticks = 306; T = 304.6; goodsStep(S)
  check(Q.siteWatch[K8] == nil and st("siteRead") == 5, "then out of the every-frame reads")
end

print("[9. the site watch: the host's new part is this copy's own record too; its own part comes 0.93 s later: the")
print("    actor taken away in that frame]")
do
  T = 310.0; S.ticks = 310
  local b9, K9, Bd9 = site(118, 9900, 6700, 9, 3, 2)
  hostShows(K9, { 1, 2, 3 }, 3)
  readGoodsNow(S, K9, true)
  check(made(K9) == 1 and Q.siteWatch[K9] and drawnIsHost(K9), "part 3 drawn by its own actor at once; watched")
  b9.buildings[3].StaticMeshComponent.vis = true
  S.ticks = 311; T = 310.93; goodsStep(S)
  check(made(K9) == 0 and Bd9.slots[3].on == true and drawnIsHost(K9), "its own part read in its frame: the actor removed, the part drawn once")
  b9.Data.constructed = true                                         -- finished: no longer renewed
  S.ticks = 312; T = 311.5; goodsStep(S)
  S.ticks = 313; T = 313.1; goodsStep(S)
  check(Q.siteWatch[K9] == nil, "finished and no actor: out of the watch siteWatch s on")
end

print("[10. no watch at a finished building, nor without a make]")
do
  T = 320.0; S.ticks = 320
  local w0 = st("siteWatches")
  local b10, K10, Bd10 = building(18, 9020, 7020, 10)
  b10.buildings[2].StaticMeshComponent.vis = false; Bd10.slots[2].on = false; Bd10.slots[2].vis = false
  hostPicture(K10, 0); Q.hostAt[K10] = T
  readGoodsNow(S, K10, true)
  check(made(K10) == 1 and Q.siteWatch[K10] == nil and st("siteWatches") == w0, "a finished building: the part made, not watched")
  local b11, K11, Bd11 = site(118, 9960, 6760, 11, 3, 2)
  hostShows(K11, { 1 }, 3)                                          -- the host shows less: a hide, no make
  readGoodsNow(S, K11, true)
  check(Bd11.slots[2].mine == true and Q.siteWatch[K11] == nil and st("siteWatches") == w0, "a site whose plan makes nothing: not watched")
end

print("[12. the switch off (cfg.goodsNowOn = false): the code before the change]")
do
  T = 340.0; S.ticks = 340
  Q.cfg.goodsNowOn = false
  local n0, s0, h0 = st("goodsNow"), st("goodsStock"), st("siteWatches")
  Q.goodsNow(K1)
  check(st("goodsNow") == n0, "G1: the facts module's hint does nothing")
  Q.goodsDue["z@1,1"] = true; goodsStep(S)
  check(next(Q.goodsDue) == nil and st("goodsStock") == s0, "G2: no stock read; its queue emptied")
  recs[1].ver = 9; recs[1].inv = { [16] = 9 }; hotStep(S, T)
  check(not Q.goodsDue[K4], "G2: the hot step notes no stock change")
  local b12, K12, Bd12 = site(118, 10020, 6820, 12, 3, 2)
  hostShows(K12, { 1, 2, 3 }, 3)
  Q.acts = {}; Q.planNew = {}
  friendFinish(S, K12, Bd12, 2)
  local mk = false; for _, a in ipairs(Q.acts) do if a[1] == "make" and a[3] == MP .. ":3:0:0:0" then mk = true end end
  check(mk and Q.siteWatch[K12] == nil and st("siteWatches") == h0, "the site watch: the make planned, the site not watched")
  Q.acts = {}; Q.planNew = {}
  local b13 = building(117, 10080, 6880, 13)
  for j = 1, 8 do b13.Resources[j] = piece(j % 2 == 0) end
  local K13 = "117@10080,6880"
  Q.B[K13] = nil; Q.job = { key = K13, j = 1 }; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}
  STEP = 0.001
  local okW = pcall(work, S, T)
  STEP = 0
  check(okW and Q.job ~= nil and Q.job.key == K13, "G3: the read stops at the frame's budget (job left at place " .. tostring(Q.job and Q.job.j) .. ")")
  Q.job = nil; Q.B[K13] = nil
  Q.cfg.goodsNowOn = true
end

print("[13. F3 (g87e 4@10880,6860): at this copy's finish, the host's picture of the site held: its made actors whose")
print("    piece its own game now draws are removed; the others stay; none of its own pieces hidden]")
do
  T = 350.0; S.ticks = 350
  local b14, K14, Bd14 = building(4, 10880, 6860, 14)
  b14.buildings[2].StaticMeshComponent.vis = false; Bd14.slots[2].on = false; Bd14.slots[2].vis = false
  hostShows(K14, { 1, 2, 3 }, 2)                                    -- the host's site: parts 1, 2 and a goods piece
  Q.acts = plan(K14, Bd14); actsWhole(S, T, 0.3)
  check(made(K14) == 2, "before: part 2 and the goods piece drawn by its own actors")
  b14.buildings[2].StaticMeshComponent.vis = true                    -- its finish: its game shows part 2 itself
  Q.hostSt[K14] = 2; Q.hostStAt[K14] = T; Q.flipAt[K14] = T          -- the host's picture is of the site, held
  Q.cfg.goodsNowOn = false
  readGoodsNow(S, K14, true)
  check(made(K14) == 2 and st("flipRemoved") == 0, "the switch off: both actors stay under the hold (the code before)")
  Q.cfg.goodsNowOn = true
  T = 350.2
  readGoodsNow(S, K14, true)
  check(made(K14) == 1 and Q.made[K14][1].s == MG .. ":3:0:0:0" and st("flipRemoved") == 1, "on: part 2's actor removed, the goods piece's kept (flipRemoved 1)")
  check(Bd14.slots[2].on == true and not Bd14.slots[2].mine and st("flipHeld") >= 2, "its own part 2 drawn, not hidden; the picture still held (flipHeld)")
end

print("[14. item 3, the keys not found: a building whose type changed in place (its old key's hot reads stop) and one")
print("    gone, each logged once with its reason]")
do
  T = 360.0
  local b15, K15 = building(72, 9240, 7840, 15)
  Q.keyAddr[K15] = b15.addr; Q.hot[K15] = T + 10; Q.hotAt[K15] = T; Q.hotFast[K15] = T + 10; Q.pri[K15] = true
  Q.hotQ = { K15 }; Q.hotQd = { [K15] = true }
  b15.t = 99                                                         -- an upgrade's start: 72 to 99, the same object
  local r0, l0 = st("resolveRenamed"), st("resolveLost")
  local got = resolve(S, K15)
  check(got == nil and st("resolveRenamed") == r0 + 1 and st("resolveLost") == l0 + 1, "not found under its old key (resolveRenamed, resolveLost)")
  check(Q.hot[K15] == nil and Q.hotFast[K15] == nil and Q.pri[K15] == nil and #Q.hotQ == 0 and not Q.hotQd[K15] and Q.keyAddr[K15] == nil, "the old key's hot marks, queue place and address dropped")
  local said = 0; for _, l in ipairs(logs) do if l == "scene: a key not found: 72@9240,7840 (its building is now 99@9240,7840)" then said = said + 1 end end
  check(said == 1, "logged once with the building's new key")
  local K16 = "18@1,1"
  Q.keyAddr[K16] = 0xDEAD0; Q.hint[K16] = 99
  resolve(S, K16); resolve(S, K16)
  local said2 = 0; for _, l in ipairs(logs) do if l == "scene: a key not found: 18@1,1 (its address is not in the list (gone))" then said2 = said2 + 1 end end
  check(Q.lostKeys[K16] == 2 and said2 == 1, "a gone building: counted twice, logged once (" .. tostring(Q.lostKeys[K16]) .. ", " .. said2 .. ")")
end

print("[15. the finish read (g87f, g87g 4@10880,6860: the site's actors one tick beside its own finished pieces): a site")
print("    finished in this call (coop_sites.lua: changedHere(b, true)) is read whole in the call]")
do
  T = 370.0; S.ticks = 370
  local function finished(b, nParts, goods)
    b.Data.constructed = true
    for j = 1, nParts do b.buildings[j].StaticMeshComponent.vis = true end
    if goods then b.Resources[1].StaticMeshComponent.vis = true end
  end
  -- (a) the host's picture of the finished building already here
  local b16, K16b, Bd16 = site(4, 10880, 6900, 16, 3, 1)
  hostShows(K16b, { 1, 2, 4 }, 3)                                   -- the host's site: parts 1, 2 and a goods piece
  Q.acts = plan(K16b, Bd16); actsWhole(S, T, 0.3)
  check(made(K16b) == 2, "before: part 2 and the goods piece drawn by its own actors")
  finished(b16, 3, true)                                            -- the finish here: all its pieces shown at once
  hostShows(K16b, { 1, 2, 3, 4 }, 3); Q.hostSt[K16b] = 0; Q.hostStAt[K16b] = T - 1
  local c0 = st("changedNow")
  Q.changedHere(b16, true)
  check(st("changedNow") == c0 + 1 and made(K16b) == 0 and drawnIsHost(K16b), "(a) read in the call: both actors taken away, the host's 4 pieces drawn by its own game")
  -- (b) the host's picture still of the site: held, and F3 takes the actor that doubles its own piece away
  local b17, K17, Bd17 = site(4, 10880, 6940, 17, 3, 1)
  hostShows(K17, { 1, 2, 4 }, 3)
  Q.acts = plan(K17, Bd17); actsWhole(S, T, 0.3)
  finished(b17, 3, false)
  Q.hostSt[K17] = 2; Q.hostStAt[K17] = T - 30
  local f0, h0 = st("flipRemoved"), st("flipHeld")
  Q.changedHere(b17, true)
  check(st("flipHeld") == h0 + 1 and st("flipRemoved") == f0 + 1 and made(K17) == 1 and Q.made[K17][1].s == MG .. ":4:0:0:0",
        "(b) the site's picture held (flipHeld); F3: part 2's actor taken away, the goods piece's kept")
  check(Bd17.slots[3].on == true and not Bd17.slots[3].mine, "(b) its own part 3 (not in the held picture) not hidden")
  -- (c) the switch off: marked for the next frame only, as before
  Q.cfg.goodsNowOn = false
  local b18, K18, Bd18 = site(4, 10880, 6980, 18, 3, 1)
  hostShows(K18, { 1, 2, 4 }, 3)
  Q.acts = plan(K18, Bd18); actsWhole(S, T, 0.3)
  finished(b18, 3, true)
  local c1, g1 = st("changedNow"), Bd18.gr
  Q.changedHere(b18, true)
  check(st("changedNow") == c1 and Bd18.gr == g1 and made(K18) == 2 and Q.soon[K18] ~= nil, "(c) the switch off: not read in the call, marked for the next frame")
  Q.cfg.goodsNowOn = true
  -- (d) an upgrade begun here (no true): marked for the next frame only
  local b19, K19, Bd19 = site(4, 10880, 7020, 19, 3, 1)
  local c2, g2 = st("changedNow"), Bd19.gr
  Q.changedHere(b19)
  check(st("changedNow") == c2 and Bd19.gr == g2 and Q.soon[K19] ~= nil, "(d) changedHere without true (an upgrade's start): not read in the call")
end

print("[16. a full read of a building whose lists changed length: read whole in the call (it was queued)]")
do
  T = 380.0; S.ticks = 380
  local b20, K20, Bd20 = building(32, 10300, 8200, 20)
  b20.buildings[3] = piece(true)                                    -- a third part since its read
  Q.hot[K20] = T + 10
  local q0, r0 = st("goodsQueued"), st("goodsRelen")
  Q.goodsNow(K20)
  check(st("goodsRelen") == r0 + 1 and st("goodsQueued") == q0 and Bd20.n1 == 3 and Bd20.n == 6, "read whole in the call: 3 parts and 3 goods places (" .. tostring(Bd20.n1) .. ", " .. tostring(Bd20.n) .. ")")
  check(Bd20.slots[4] and Bd20.slots[4].a == b20.Resources[1].addr and Bd20.slots[6].a == b20.Resources[3].addr, "the goods places read at their new list places")
  Q.hot[K20] = nil
  b20.Resources[4] = piece(true)                                    -- not hot, not a full read: queued as before
  Q.goodsNow(K20)
  check(st("goodsQueued") == q0 + 1 and Bd20.n == 6, "not hot (a goods read only): queued for the usual read, as before")
end

print("[17. the goods change's reads of a frame (the site watch) are not taken out of its budget for the other reads")
print("    (g87j: the friend's reads waiting in the priority set, on blocks: median 0.49 s, longest 17.8 s; off 0.16 s)]")
do
  T = 390.0; S.ticks = 390
  local keys = {}
  for i = 21, 26 do
    local b, K = site(118, 11000 + i * 10, 7000, i, 3, 2); Q.siteWatch[K] = T + 100; keys[#keys + 1] = K
    -- each of their pieces' reads costs this module 1 ms (a big site's whole read)
    for _, x in ipairs(b.buildings) do local c = x.StaticMeshComponent; function c:IsVisible() T = T + 0.001; return self.vis end end
    for _, x in ipairs(b.Resources) do local c = x.StaticMeshComponent; function c:IsVisible() T = T + 0.001; return self.vis end end
  end
  local b27 = building(117, 11300, 7100, 27); for j = 1, 8 do b27.Resources[j] = piece(j % 2 == 0) end
  local K27 = "117@11300,7100"
  Q.B[K27] = nil; Q.job = { key = K27, j = 1 }; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}; Q.goodsDue = {}; Q.goodsLater = {}
  Q.hot = {}; Q.lenDebt = 0; Q.tLen = T                              -- no look-up pass and no hot read in this frame
  local m0 = Q.stats.msGoods or 0
  local okW = pcall(work, S, T)
  local spent = (Q.stats.msGoods or 0) - m0
  check(okW and spent >= Q.cfg.budgetWork, string.format("the watch's six reads took more than the frame's budget (%.0f ms, msGoods)", spent))
  check(Q.job == nil and Q.B[K27] and Q.B[K27].n == 10, "the waiting read was still done in that frame (job " .. tostring(Q.job and Q.job.j or "done") .. ")")
  for _, K in ipairs(keys) do Q.siteWatch[K] = nil end
  Q.job = nil
end

print("[18. the goods places' hash (lane 87, round 4: report 34 G): a record whose places' lists changed with its stock")
print("    the same (the copy's own game shows another set of goods pieces) is read whole in that frame, as G2]")
do
  T = 400.0; S.ticks = 400
  Q.cfg.goodsNowOn = true; Q.cfg.placesOn = true
  Q.goodsDue = {}; Q.goodsLater = {}; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}; Q.job = nil
  local b18, K18, Bd18 = building(18, 9400, 7460, 28)                  -- the engine's list place after case 17's
  hostPicture(K18, 0)
  local r18 = { a = b18.addr, pos = 27, ver = 1, t = 18, inv = { [17] = 5 }, upg = false, cons = true, pl = 111 }
  recs[#recs + 1] = r18
  Q.keyAt[28] = { b18.addr, K18, 18 }
  local p0, g0 = st("placesMoved"), st("goodsPlaces")
  S.ticks = 401; hotStep(S, T)
  check(not Q.goodsDue[K18] and st("placesMoved") == p0, "the first look at a record: nothing")
  r18.ver = 2; r18.pl = 222                                           -- a villager's take: one place's list changed
  b18.Resources[1].StaticMeshComponent.vis = true                     -- the game drew that place's piece
  S.ticks = 402; hotStep(S, T)
  check(Q.goodsDue[K18] == true and Q.goodsLater[K18] == 402 + Q.cfg.goodsLaterTicks, "the hash moved, the stock the same: read in that frame, the second read noted")
  check(st("placesMoved") == p0 + 1 and st("goodsPlaces") == g0 + 1, "counted placesMoved and goodsPlaces")
  local gr0, r0, c0, f0 = Bd18.gr, st("placesRead"), st("placesChanged"), st("placesFixed")
  goodsStep(S)
  check(Bd18.gr == gr0 + 1 and Bd18.slots[3].mine == true, "read whole in that frame: the friend's own extra piece hidden (the host shows no goods)")
  check(st("placesRead") == r0 + 1 and st("placesChanged") == c0 + 1 and st("placesFixed") == f0 + 1, "counted placesRead, placesChanged and placesFixed")
  Q.goodsLater[K18] = nil
  r18.ver = 3; r18.pl = 333; r18.inv = { [17] = 6 }                   -- the stock and the places together: G2's own read
  S.ticks = 403; hotStep(S, T)
  check(Q.goodsDue[K18] == true and st("placesMoved") == p0 + 1 and st("goodsPlaces") == g0 + 1 and not Q.placesDue[K18], "the stock and the hash together: one read, counted as a stock change only")
  Q.goodsDue = {}; Q.goodsLater = {}
  r18.ver = 4; r18.pl = nil                                           -- a record without the field (an older DLL)
  S.ticks = 404; hotStep(S, T)
  check(not Q.goodsDue[K18], "a record without the field: nothing")
  r18.ver = 5; r18.pl = 444
  S.ticks = 405; hotStep(S, T)
  check(not Q.goodsDue[K18] and st("placesMoved") == p0 + 1, "the field back after none: a first sight, nothing")
  Q.cfg.placesOn = false
  r18.ver = 6; r18.pl = 555
  S.ticks = 406; hotStep(S, T)
  check(not Q.goodsDue[K18] and st("placesMoved") == p0 + 1, "the switch off (cfg.placesOn = false): the hash moved, no read")
  Q.cfg.placesOn = true
  r18.ver = 7; r18.pl = 666
  S.ticks = 407; hotStep(S, T)
  check(Q.goodsDue[K18] == true, "the switch on again: the next move read")
  Q.goodsDue = {}; Q.goodsLater = {}
  r18.ver = 8                                                         -- another field (no stock, no hash change)
  S.ticks = 408; hotStep(S, T)
  check(not Q.goodsDue[K18], "a record changed in another field: no read")
  table.remove(recs)
end

print("[19. the places count (lane 87, round 5: report 35 B): the read off, a friend's record whose hash moved with its")
print("    stock the same is settled at that building's next read (frames waited, a plan made, the host's picture)]")
do
  T = 420.0; S.ticks = 420
  Q.cfg.goodsNowOn = true; Q.cfg.placesOn = false
  Q.goodsDue = {}; Q.goodsLater = {}; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}; Q.job = nil; Q.plEv = {}
  local base = {}
  for _, k in ipairs({ "placesSeen", "placesSeenOwn", "placesSeenLate", "placesMoved", "placesReadOwn", "placesPlanOwn", "placesCaughtOwn",
                       "placesWaitFrOwn", "placesReadLate", "placesHostLate", "placesCaughtLate", "placesLen" }) do base[k] = st(k) end
  local function d(k) return st(k) - base[k] end
  local b19, K19, Bd19 = building(18, 9400, 7470, 29)                  -- the engine's list place after case 18's
  hostPicture(K19, 0)
  local r19 = { a = b19.addr, pos = 28, ver = 1, t = 18, inv = { [17] = 5 }, upg = false, cons = true, pl = 11 }
  recs[#recs + 1] = r19
  Q.keyAt[29] = { b19.addr, K19, 18 }
  S.ticks = 421; hotStep(S, T)
  check(d("placesSeen") == 0 and Q.plEv[K19] == nil, "the first look: nothing noted")
  r19.ver = 2; r19.pl = 22                                            -- the friend's own game: a place's list changed
  b19.Resources[1].StaticMeshComponent.vis = true
  S.ticks = 422; hotStep(S, T)
  check(d("placesSeen") == 1 and d("placesSeenOwn") == 1 and Q.plEv[K19] and Q.plEv[K19].kind == "own", "the hash moved, no stock change before: noted as the friend's own game")
  check(not Q.goodsDue[K19] and d("placesMoved") == 0, "the read off: nothing read for it (count only)")
  -- the building's next read, whatever asks for it (here a stock change's G2 read 5 frames on)
  S.ticks = 427; Q.goodsDue[K19] = true; goodsStep(S)
  check(Q.plEv[K19] == nil and d("placesReadOwn") == 1 and d("placesPlanOwn") == 1 and d("placesCaughtOwn") == 1,
    "settled at the next read: it made a plan, the host's picture the same: caught")
  check(d("placesWaitFrOwn") == 5 and (Q.stats.placesWaitMaxMsOwn or -1) >= 0, "the frames it waited counted (5), its longest wait kept")
  local logged = false; for _, l in ipairs(logs) do if l:find("places own at " .. K19, 1, true) then logged = true end end
  check(logged, "its line logged")
  -- a write's late redraw: a stock change, then the hash 3 frames on
  r19.ver = 3; r19.inv = { [17] = 6 }; S.ticks = 430; hotStep(S, T)
  Q.goodsDue = {}; Q.goodsLater = {}
  r19.ver = 4; r19.pl = 33; S.ticks = 433; hotStep(S, T)
  check(d("placesSeenLate") == 1 and Q.plEv[K19] and Q.plEv[K19].kind == "late", "3 frames after a stock change: a write's late redraw")
  -- the host's picture changed before the read: counted, not caught
  hostPicture(K19, 1); S.ticks = 436; Q.goodsDue[K19] = true; goodsStep(S)
  check(d("placesReadLate") == 1 and d("placesHostLate") == 1 and d("placesCaughtLate") == 0, "the host's picture changed meanwhile: not caught")
  -- a list of another length at the read: left out
  r19.ver = 5; r19.pl = 44; S.ticks = 460; hotStep(S, T)
  check(Q.plEv[K19] ~= nil, "noted again")
  b19.Resources[4] = piece(true); Q.goodsDue[K19] = true; S.ticks = 461; goodsStep(S)
  check(Q.plEv[K19] ~= nil, "lists of another length: the stock read only queues the building's whole read")
  readGoodsNow(S, K19, true)                                          -- its whole read (the priority set's)
  check(d("placesLen") == 1 and Q.plEv[K19] == nil, "lists of another length at the read: left out")
  -- a record without the field: nothing
  local n0 = d("placesSeen")
  r19.ver = 6; r19.pl = nil; S.ticks = 470; hotStep(S, T)
  r19.ver = 7; r19.pl = nil; r19.inv = { [17] = 6 }; S.ticks = 471; hotStep(S, T)
  check(d("placesSeen") == n0 and Q.plEv[K19] == nil, "a record without the field: no count, nothing noted")
  -- the read on: settled in the same frame by the places read itself
  Q.cfg.placesOn = true
  T = T + 3.0                                                         -- (round 6) past the third read's 2.5 s: own
  r19.ver = 8; r19.pl = 55; S.ticks = 480; hotStep(S, T)
  r19.ver = 9; r19.pl = 66; S.ticks = 491; hotStep(S, T)
  local w0 = d("placesWaitFrOwn")
  goodsStep(S)
  check(Q.plEv[K19] == nil and d("placesReadOwn") >= 2 and d("placesWaitFrOwn") == w0, "the read on: settled by the places read in that frame (0 frames)")
  Q.cfg.placesOn = false; Q.goodsDue = {}; Q.goodsLater = {}
  table.remove(recs)
end

print("[20. the third read (lane 87, round 6: report 36 B): cfg.goodsLater2 s after a stock change, by the clock]")
do
  T = 520.0; S.ticks = 520
  Q.cfg.goodsNowOn = true; Q.cfg.placesOn = false
  Q.goodsDue = {}; Q.goodsLater = {}; Q.goodsLater2 = {}; Q.pri = {}; Q.hotQ = {}; Q.hotQd = {}; Q.job = nil; Q.plEv = {}
  local b20, K20 = building(18, 9400, 7480, 30)
  hostPicture(K20, 0)
  local r20 = { a = b20.addr, pos = 29, ver = 1, t = 18, inv = { [17] = 5 }, upg = false, cons = true }
  recs[#recs + 1] = r20
  Q.keyAt[30] = { b20.addr, K20, 18 }
  S.ticks = 521; hotStep(S, T)
  local l0, c0 = st("goodsLater2"), st("goodsLater2Changed")
  r20.ver = 2; r20.inv = { [17] = 6 }; S.ticks = 522; hotStep(S, T)
  check(Q.goodsLater2[K20] == T + Q.cfg.goodsLater2, "a stock change notes the third read goodsLater2 s on (by the clock)")
  goodsStep(S)                                                        -- the stock change's own read
  T = T + 1.0; S.ticks = 540; goodsStep(S)
  check(st("goodsLater2") == l0 and Q.goodsLater2[K20] ~= nil, "not before its time (1 s on)")
  b20.Resources[2].StaticMeshComponent.vis = true                     -- the game's late redraw, 2.2 s after the write
  T = T + 1.6; S.ticks = 541; goodsStep(S)
  check(st("goodsLater2") == l0 + 1 and st("goodsLater2Changed") == c0 + 1 and Q.goodsLater2[K20] == nil, "read at its time, the late redraw found (goodsLater2, goodsLater2Changed)")
  -- the places count: a move 2 s after the stock change is late, one after 2.5 s own
  b20.Resources[2].StaticMeshComponent.vis = false
  r20.pl = 1; r20.ver = 3; S.ticks = 542; hotStep(S, T)
  r20.ver = 4; r20.inv = { [17] = 7 }; S.ticks = 543; hotStep(S, T)
  Q.goodsDue = {}; Q.goodsLater = {}; Q.goodsLater2 = {}
  T = T + 2.0; r20.ver = 5; r20.pl = 2; S.ticks = 560; hotStep(S, T)
  check(Q.plEv[K20] and Q.plEv[K20].kind == "late", "a move 2.0 s (18 frames) after the stock change: late (the third read's)")
  Q.plEv = {}
  T = T + 1.0; r20.ver = 6; r20.pl = 3; S.ticks = 561; hotStep(S, T)
  check(Q.plEv[K20] and Q.plEv[K20].kind == "own", "3.0 s after it: own")
  Q.plEv = {}
  -- the switch off: no third read
  local sv = Q.cfg.goodsLater2; Q.cfg.goodsLater2 = 0
  r20.ver = 7; r20.inv = { [17] = 8 }; S.ticks = 562; hotStep(S, T)
  check(Q.goodsLater2[K20] == nil, "goodsLater2 = 0: no third read noted")
  Q.cfg.goodsLater2 = sv; Q.goodsDue = {}; Q.goodsLater = {}
  table.remove(recs)
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
