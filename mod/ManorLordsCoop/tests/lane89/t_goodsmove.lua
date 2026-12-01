-- Desk test (lane 89, round 15, item 3: l89ae s8, l89f, l89i, l89s s8: the rival's construction yard 119@10400,6880
-- drawn with one log at another place on each copy at a pause): A GOODS PIECE THE GAME MOVED IN PLACE (coop_x_scene.lua
-- readSlot, switch Coop.scene.cfg.goodsMoveCheck). The game puts the same goods actor at another place; the module read
-- only its visibility and kept the old place, so a friend's plan saw nothing to correct. No game:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_goodsmove.lua
-- (the harness is lane 87's t_goods.lua's; the places are l89ae's: place 183 recorded at 67:-160 turn 116, the actor at
-- 25:-145 turn 65)
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
os.clock = function() return 100.0 end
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
local logs = {}
local S = { role = "friend", worlds = 1, loads = 1, ticks = 1, on = true, eng = { buildingArr = {} }, p1 = obj({}) }
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
C.snap = { buildings = function() return {} end, building = function() return nil end, obj = function() return nil end }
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
local readSlot = upvalue(MOD.tick, "readSlot")
local plan = upvalue(MOD.tick, "plan")
local cfg = upvalue(MOD.tick, "cfg")
check(readSlot ~= nil and plan ~= nil and cfg ~= nil, "0. readSlot, plan and cfg found")
Q.stats = {}; Q.nFast = 0; Q.matsOf = Q.matsOf or {}; Q.made = Q.made or {}; Q.hostCnt = Q.hostCnt or {}
local LOG = "/Game/Megascans/3D_Assets/Juniper_Branch_vjrmdbwdb/mega_log_straightend.mega_log_straightend"
local B = { X = 104000, Y = 68800, Z = 2770 }            -- the yard's origin (119@10400,6880)
-- a piece actor: its mesh shown by the game (vis), hidden by this module (bHidden), at a place and a turn
local function piece(x, y, z, yaw)
  local c = obj({ StaticMesh = mesh(LOG), RuntimeVirtualTextures = {}, vis = true })
  function c:IsVisible() return self.vis end
  function c:GetNumMaterials() return 0 end
  local a = obj({ StaticMeshComponent = c, bHidden = false, L = { X = x, Y = y, Z = z }, R = { Pitch = 3, Yaw = yaw, Roll = 71 } })
  function a:K2_GetActorLocation() return self.L end
  function a:K2_GetActorRotation() return self.R end
  function a:GetActorScale3D() return { X = 1, Y = 0.9, Z = 0.9 } end
  function a:K2_GetComponentsByClass() return {} end
  return a
end
local function move(a, x, y, z, yaw) a.L = { X = x, Y = y, Z = z }; a.R = { Pitch = 4, Yaw = yaw, Roll = 70 } end
local function fresh()
  Q.stats = {}; Q.nFast = 0
  return { slots = {}, n = 3, n1 = 1, key = "119@10400,6880" }    -- place 1 a part, places 2 and 3 goods
end
-- 1. a goods piece read in full, then moved in place by the game (the same actor): its record follows
local Bd = fresh()
local log1 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log1, B, false)
local t1 = Bd.slots[2] and Bd.slots[2].rec and Bd.slots[2].rec.t
check(t1 and t1:sub(1, 7) == "67:-160" and Bd.slots[2].on == true, "1. read at its place (" .. tostring(t1) .. ")")
move(log1, 104025, 68655, 2770, 65)
readSlot(Bd, 2, log1, B, true)                            -- a trusted goods read (three of four)
local t2 = Bd.slots[2].rec.t
check(t2:sub(1, 7) == "25:-145" and (Q.stats.goodsMoved or 0) == 1 and Bd.slots[2].on == true, "1. moved in place: the record follows (" .. t2 .. "), counted (goodsMoved " .. tostring(Q.stats.goodsMoved) .. ")")
local logged = false; for _, l in ipairs(logs) do if l:find("goods piece moved in place: 119@10400,6880 place 2", 1, true) then logged = true end end
check(logged, "1. logged with the building and its place")
-- 2. not moved: the fast read as before (no full read, nothing counted)
local n0 = Q.nFast
readSlot(Bd, 2, log1, B, true)
check(Q.nFast == n0 + 1 and (Q.stats.goodsMoved or 0) == 1, "2. not moved: the fast read, nothing counted")
-- 3. the control: Coop.scene.cfg.goodsMoveCheck = false keeps the old place (the round 14 code)
Bd = fresh(); local log3 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log3, B, false); move(log3, 104025, 68655, 2770, 65)
cfg.goodsMoveCheck = false
readSlot(Bd, 2, log3, B, true)
check(Bd.slots[2].rec.t:sub(1, 7) == "67:-160" and (Q.stats.goodsMoved or 0) == 0, "3. the control (switch off): the record keeps the old place (" .. Bd.slots[2].rec.t .. ")")
cfg.goodsMoveCheck = nil
-- 4. a part (the parts list: built once) is not checked
Bd = fresh(); local part = piece(104067, 68640, 2778, 116)
readSlot(Bd, 1, part, B, false); move(part, 104025, 68655, 2770, 65)
readSlot(Bd, 1, part, B, false)
check(Bd.slots[1].rec.t:sub(1, 7) == "67:-160" and (Q.stats.goodsMoved or 0) == 0, "4. a part moved: not checked (as before)")
-- 5. a goods piece this module hid (a friend's own), moved: read again, still hidden by the module
Bd = fresh(); local log5 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 3, log5, B, false)
Bd.slots[3].mine = true; Bd.slots[3].on = false; log5.bHidden = true           -- as doAct's "hide" leaves it
move(log5, 103988, 68675, 2770, -46)
readSlot(Bd, 3, log5, B, false)
local s5 = Bd.slots[3]
check(s5.rec.t:sub(1, 8) == "-12:-125" and s5.mine == true and s5.on == false and s5.vis == true, "5. a hidden own piece moved: its new place read, still marked hidden (mine " .. tostring(s5.mine) .. ", on " .. tostring(s5.on) .. ", vis " .. tostring(s5.vis) .. ")")
-- 6. a goods piece the game does not show: not checked (it is checked when the game shows it again)
Bd = fresh(); local log6 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log6, B, false)
log6.StaticMeshComponent.vis = false; move(log6, 104025, 68655, 2770, 65)
readSlot(Bd, 2, log6, B, true)
check(Bd.slots[2].on == false and (Q.stats.goodsMoved or 0) == 0, "6. not shown by the game: not checked, not drawn")
log6.StaticMeshComponent.vis = true
readSlot(Bd, 2, log6, B, true)
check(Bd.slots[2].rec.t:sub(1, 7) == "25:-145" and Bd.slots[2].on == true, "6. shown again at its new place: read there (" .. Bd.slots[2].rec.t .. ")")
-- 7. THE PICTURE (a friend's plan): the host draws the log at 67:-160; this copy's own log stood there and the game moved
-- it. With the record followed the plan hides it and draws the host's; with the old record it saw nothing to do (l89ae)
local function hostWants(Bd2, key)
  local host = piece(104067, 68640, 2778, 116); local hb = { slots = {}, n = 3, n1 = 1, key = key }
  readSlot(hb, 2, host, B, false)
  local r = hb.slots[2].rec
  Q.hostCnt[key] = { [r.s] = { n = 1, m = r.m, t = r.t } }
  Q.made[key] = {}
end
local function planned(on)
  local key = "119@10400,6880"
  Bd = fresh(); Q.B = Q.B or {}; Q.B[key] = Bd
  local own = piece(104067, 68640, 2778, 116)
  readSlot(Bd, 2, own, B, false)
  hostWants(Bd, key)
  if not on then cfg.goodsMoveCheck = false end
  move(own, 104025, 68655, 2770, 65)
  readSlot(Bd, 2, own, B, true)
  cfg.goodsMoveCheck = nil
  local acts = plan(key, Bd) or {}
  local kinds = {}; for _, a in ipairs(acts) do kinds[#kinds + 1] = a[1] end; table.sort(kinds)
  return table.concat(kinds, ",")
end
local withFix, control = planned(true), planned(false)
check(withFix == "hide,make", "7. the plan with the record followed: hide its own moved log, draw the host's (" .. withFix .. ")")
check(control == "", "7. the control: the plan sees nothing to do while the log stands elsewhere (" .. control .. ")")
-- (round 16, item 5) 8. the same spot at another HEIGHT (a stack): detected, the record follows (x and y alone missed it)
Bd = fresh(); local log8 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log8, B, false)
move(log8, 104067, 68640, 2818, 116); log8.R = { Pitch = 3, Yaw = 116, Roll = 71 }
readSlot(Bd, 2, log8, B, true)
check(Bd.slots[2].rec.t:sub(1, 10) == "67:-160:48" and (Q.stats.goodsMoved or 0) == 1 and (Q.stats.goodsMovedTurnOrHeight or 0) == 1, "8. moved up 40 cm at the same x, y: detected, the record follows (" .. Bd.slots[2].rec.t .. ")")
-- 9. the same spot, another TURN: detected (the tail's rnd(Yaw) % 360)
Bd = fresh(); local log9 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log9, B, false)
log9.R = { Pitch = 3, Yaw = -46, Roll = 71 }
readSlot(Bd, 2, log9, B, true)
check(Bd.slots[2].rec.t:find(":314", 1, true) ~= nil and (Q.stats.goodsMoved or 0) == 1, "9. turned at the same place (116 -> -46, i.e. 314): detected (" .. Bd.slots[2].rec.t .. ")")
-- 10. the control of 9: Coop.scene.cfg.goodsTurnCheck = false: the turn alone is not seen (no extra call), the height is
Bd = fresh(); local log10 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log10, B, false)
cfg.goodsTurnCheck = false
log10.R = { Pitch = 3, Yaw = -46, Roll = 71 }
local rotCalls = 0; local origRot = log10.K2_GetActorRotation; log10.K2_GetActorRotation = function(self) rotCalls = rotCalls + 1; return origRot(self) end
readSlot(Bd, 2, log10, B, true)
check(Bd.slots[2].rec.t:find(":116", 1, true) ~= nil and (Q.stats.goodsMoved or 0) == 0 and rotCalls == 0, "10. turn check off: the turn alone not seen and no turn read (" .. Bd.slots[2].rec.t .. ", " .. rotCalls .. " calls)")
cfg.goodsTurnCheck = nil
-- 11. not moved at all (x, y, height and turn the same, a yaw read as -0.4 against 359.6): the fast read, nothing counted
Bd = fresh(); local log11 = piece(104067, 68640, 2778, 359.6)
readSlot(Bd, 2, log11, B, false)
log11.R = { Pitch = 3, Yaw = -0.4, Roll = 71 }
local n11 = Q.nFast
readSlot(Bd, 2, log11, B, true)
check(Q.nFast == n11 + 1 and (Q.stats.goodsMoved or 0) == 0, "11. the same turn written another way (359.6 / -0.4): not a move")
-- 12. a slice (cfg.goodsMoveEvery = 4): a piece is checked at every 4th goods read of its building only
Bd = fresh(); local log12 = piece(104067, 68640, 2778, 116)
readSlot(Bd, 2, log12, B, false)
cfg.goodsMoveEvery = 4
move(log12, 104025, 68655, 2770, 65)
local seen12 = {}
for g = 1, 4 do Bd.gr = g; readSlot(Bd, 2, log12, B, true); seen12[#seen12 + 1] = tostring(Q.stats.goodsMoved or 0) end
check(table.concat(seen12, ",") == "0,1,1,1", "12. cfg.goodsMoveEvery = 4: the move seen at the read whose turn it is (" .. table.concat(seen12, ",") .. ")")
cfg.goodsMoveEvery = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
