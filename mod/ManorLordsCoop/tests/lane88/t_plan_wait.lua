-- Desk test of lane 88 round 13 (the whole class of the l88ap race): a castle-planner part (PLAN, coop_x_build.lua's
-- checkPlan) whose blueprint the game adds a tick after the helper took the request is not refused; one that never
-- comes is. Built on lane 83's stand-in town module (tests/lane83/t_planjoin.lua); T.lateWait is a stand-in with the
-- same contract as coop_town.lua's (true while the job should look again, cfg.buildSeen s from the first miss).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane88/t_plan_wait.lua mod/ManorLordsCoop/Scripts/coop_x_build.lua
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end

local nextAddr = 0x1000
local OTHER = { GetFName = function() return { ToString = function() return "StaticMeshActor" end } end }
local function obj(o)
  nextAddr = nextAddr + 16; local a = nextAddr
  o.GetAddress = function() return a end
  o.IsValid = function() return o.dead ~= true end
  o.GetClass = function() return OTHER end
  o.GetFName = function() return { ToString = function() return "Obj_" .. a end } end
  return o
end
local function part(x, y) local p = obj({}); p.K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end; p.K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end; return p end

local manor = obj({ blueprints = {}, walls = {} })
local p1 = obj({ inPlanningMode = false })
local helper = obj({ inPlanningMode = false, isAI = false, requestBuild = false, placeBuilding = 0 })
helper.bbox = { K2_SetWorldLocationAndRotation = function() end }
function helper:setPlannerMode(m) self.inPlanningMode = m ~= nil; self.plannerModeBld = m end
function helper:switchWallMode() end

local defs, hooks = {}, {}
local now = 100.0
os.clock = function() return now end
local T
local X = {
  P = "/Script/ManorLords.",
  valid = function(o) return o ~= nil and type(o) == "table" and o.dead ~= true end,
  un = function(o) return o end,
  addrOf = function(o) return o and o.GetAddress and o:GetAddress() end,
  int = function(v) return math.floor(tonumber(v) or 0) end,
  def = function(d) defs[d.name] = d; T.enabled[d.name] = true; return d end,
  hook = function(path, names, see) hooks[path] = see end,
  setter = function(name) defs[name] = { name = name, apply = function() return "ok" end } end,
  isLocal = function(p) return p == p1 end,
  owned = function(o) return o == manor end,
  bkeyOf = function() return "98,97700,-70300,3469" end,
  bident = function(o) return o end,
  findBkey = function(k) if k == "98,97700,-70300,3469" then return manor end end,
  touch = function() end,
}
local function nums(s) local t = {}; for v in tostring(s):gmatch("[^,]+") do t[#t + 1] = tonumber(v) end; return t end
T = { api = X, enabled = {}, defs = defs, own = {}, ownList = {}, cfg = { buildSeen = 1.5 },
  isOn = function(n) return T.enabled[n] == true end,
  emitAction = function() end,
  buildCost = function() return 0 end,
  place = { vnow = function() return now end, clearMoved = function() return true end,
    encPts = function() return "-" end, decPts = function() return {} end, bkeyYaw = function() return "" end,
    decB = function(s) local n = nums(s); if not n[3] then return nil end; return { t = n[1], x = n[2], y = n[3], z = n[4] or 0, yaw = n[5] or 0 } end } }
function T.lateWait(S, Pd, seen, limit)
  if seen then Pd.lateT = nil; return false end
  Pd.lateT = Pd.lateT or now
  return now - Pd.lateT < (limit or T.cfg.buildSeen)
end
_G.Coop = { town = T, api = { helper = function() return helper end, log = function() end }, patch = { drawAvail = function() return false end, wallSetAvail = function() return false end },
  register = function() end }
local ok, res = pcall(dofile, ARG1)
check(ok and tostring(res):match("loaded"), "coop_x_build.lua loads in the stand-in (" .. tostring(res) .. ")")
local D = defs.PLAN
check(D ~= nil, "PLAN is defined")
local S = { p1 = p1, name = "host", role = "host", eng = {} }

local function run(appearAfter)
  manor.blueprints = {}; helper.requestBuild = false; helper.inPlanningMode = false; T.pend = nil
  local job = { act = "PLAN", origin = "friend1", n = 1, f = { "98,97700,-70300,3469", "201,97900,-70100,3469,0" } }
  local r = D.apply(S, job)
  check(r == "pending" and T.pend and T.pend.check, "the part went to the helper (" .. tostring(r) .. ")")
  local t0 = now
  now = now + 0.05; helper.requestBuild = false                    -- the helper took the request
  local status, leftEarly
  for _ = 1, 100 do
    if appearAfter and now - t0 >= appearAfter and #manor.blueprints == 0 then manor.blueprints[1] = part(97900, -70100) end
    status = T.pend.check(S, T.pend, helper, now - t0)
    if status ~= nil then break end
    if not helper.inPlanningMode then leftEarly = true end
    now = now + 0.05
  end
  return status, leftEarly
end
print("1: the blueprint comes 0.3 s after the helper took the request")
do local st, early = run(0.3); check(st == "ok" and not early, "ok, the helper stayed in planning mode while it looked (" .. tostring(st) .. ")") end
print("2: no blueprint: refused after the wait, and the helper left planning mode")
do local st = run(nil); check(st ~= nil and st ~= "ok" and not helper.inPlanningMode, "refused (" .. tostring(st) .. ")") end
print(string.format("RESULT %d passed, %d failed", pass, fail))
if fail > 0 then error("FAIL") end
