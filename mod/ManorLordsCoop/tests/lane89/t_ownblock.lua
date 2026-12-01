-- Desk test (lane 89, round 10; research/.../lane_s21_89/design_r10_ownorder.txt): THIS PLAYER'S OWN ANIMAL ORDER ON A
-- FRIEND IS NOT CARRIED OUT BY THIS COPY'S OWN GAME (coop_town.lua seeRequest, T.blockNow, the hook's after-call,
-- handleSeen, onMessage, the UPGRADE apply; switch Coop.m89block). No game. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_ownblock.lua mod/ManorLordsCoop/Scripts/
-- The argument is the folder holding coop_town.lua (rel-0.2.9's copy shows the old code fail).
local dir = ARG1 or "mod/ManorLordsCoop/Scripts/"
if dir:sub(-1) ~= "/" and dir:sub(-1) ~= "\\" then dir = dir .. "/" end
math.tointeger = math.tointeger or function(v) if type(v) == "number" and v == math.floor(v) then return v end; return nil end
table.unpack = table.unpack or unpack
table.pack = table.pack or function(...) return { n = select("#", ...), ... } end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local NOW = 1000.0
os.clock = function() return NOW end
local hooks = {}
_G.RegisterHook = function(path, pre, post) hooks[path] = { pre = pre, post = post }; return 1, 2 end
_G.FName = function(s) return { ToString = function() return s end } end
_G.StaticFindObject = function() return nil end
_G.FindAllOf = function() return {} end
local function upvalue(fn, name, seen)
  seen = seen or {}; if type(fn) ~= "function" or seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end

local sent, logs, begun, posts, pres, waitAt = {}, {}, {}, {}, {}, {}
local function build(role)
  local C = { modules = {} }; _G.Coop = C
  C.register = function(n, m) C.modules[n] = m; return m end
  C.api = {
    un = function(x) return x end,
    valid = function(x) return x ~= nil and (type(x) ~= "table" or x.IsValid == nil or x:IsValid()) end,
    far = function(ax, ay, bx, by, tol) return math.abs(ax - bx) > (tol or 300) or math.abs(ay - by) > (tol or 300) end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, now = function() return NOW end,
    send = function(l) sent[#sent + 1] = l end, isPaused = function() return false end, helper = function() return nil end,
    btype = function(b) return b.btype or 0 end,
  }
  local lord = { GetAddress = function() return 0x100 end, IsValid = function() return true end, upgradeRequestPending = false }
  local region = { getTotalLivestockCount = function() return 23 end, nextLivestockOrderIn = 0 }
  local b = { btype = 97, GetAddress = function() return 0x900 end, IsValid = function() return true end, Region = region,
    K2_GetActorLocation = function() return { X = 94364.0, Y = -75477.0, Z = 3376.0 } end, upgradesDone = {}, Extensions = {},
    isBeingUpgraded = false, artisanJob = 0, hasUpgrade = function() return true end,
    BeginUpgrade = function(self, id) begun[#begun + 1] = id; waitAt[#waitAt + 1] = self.Region.nextLivestockOrderIn; self.Region.nextLivestockOrderIn = 30 end }
  C.s = { role = role, name = role == "host" and "host" or "friend1", on = true, stats = {}, p1 = lord,
    eng = { buildingArr = { b }, roads = {}, regions = {} } }
  C.facts = {}
  C.merch = { orderPre = function(S, bb) pres[#pres + 1] = bb; return { pre = true } end,
    orderPost = function(S, bb, pre, why, always) posts[#posts + 1] = { b = bb, why = why, always = always } end }
  assert(loadfile(dir .. "coop_town.lua"))()
  local T = C.town; T.reset(); T.enable("UPGRADE", true); T.p1addr = 0x100; T.addB = function() end
  return T, C.s, b, lord, C
end
local function seeOf(T) for path, h in pairs(T.hooks) do if path:find("addUpgradeRequest", 1, true) then return h.see, path end end end
local function params(lord, b, id) return { get = function() return lord end }, { get = function() return { buildingMaster = b, upgradeID = id, slot = 0 } end } end

print("[the friend's own horse order: not carried out by its own game]")
local T, S, b, lord, C = build("friend")
local see, path = seeOf(T)
local sp, rp = params(lord, b, 19)
local rec = see(sp, rp)
check(rec and rec.blockOwn == true and T.blockRec == rec and C.facts.ownOrderT == nil, "1. the hook marks the own animal order to be blocked (the facts module's own-order guard not set)")
lord.upgradeRequestPending = true                                 -- the game's body notes the request
-- the hook's after-call (the post callback the town module registers for this path)
local ensure = upvalue(C.modules.town.tick, "ensureHooks")
_G.__coop_town_hooks = nil
for _ = 1, 30 do if hooks[path] or not ensure then break end; ensure(true) end   -- at most 8 hooks an attempt
local post = hooks[path] and hooks[path].post
check(type(post) == "function", "2. the town module registers an after-call for addUpgradeRequest")
if post then post() end
check(lord.upgradeRequestPending == false and rec.blocked == true and T.blockRec == nil, "2. in the after-call the lord's request is cleared: this copy's own game does not carry it out")
-- the tick sends the line, and notes it to be applied here when it comes back
local processSeen = upvalue(C.modules.town.tick, "processSeen")
rec.snap = { t = 97, x = 94364, y = -75477, z = 3376 }; rec.t = T.vt or 0
T.q = { rec }; if processSeen then processSeen(S, true) end
local line = sent[#sent]
local n = line and line:match("^T friend1 (%d+) UPGRADE 97,94364,%-75477,3376 19$")
check(n ~= nil, "3. the line goes to the host as before (" .. tostring(line) .. ")")
local tag = "friend1:" .. tostring(n)
check(T.own and T.own[tag] and T.own[tag].applyBack == true and (S.stats.t_ownOrderBlocked or 0) == 1, "3. noted: the host's line will carry it out here")
-- the host's line back (origin this friend): applied here like a host order
local onMessage = C.modules.town.onMessage
onMessage(S, "host", "T", { "1", "2", "T", "friend1", tostring(n), "UPGRADE", "97,94364,-75477,3376", "19" }, "")
check(#T.aq == 1 and T.aq[1].ownApply == tag, "4. the host's line back is queued to be applied here (" .. tostring(#T.aq) .. ")")
onMessage(S, "host", "T", { "1", "2", "T", "friend1", tostring(n), "UPGRADE", "97,94364,-75477,3376", "19" }, "")
check(#T.aq == 1, "4. the same line twice: applied once")
local runJob = upvalue(C.modules.town.tick, "runJob")
if runJob and T.aq[1] then runJob(S, table.remove(T.aq, 1)) end
check(#begun == 1 and begun[1] == 19 and #pres == 1 and #posts == 1 and posts[1].always == true and tostring(posts[1].why):find("own order", 1, true) ~= nil,
  "5. applied: BeginUpgrade(19) here, its units undone in the call with the undo's 'always' (" .. tostring(posts[1] and posts[1].why) .. ")")
check(waitAt[1] == 0, "5. the call ran with the region's wait at 0, as the host's did (" .. tostring(waitAt[1]) .. ")")
-- a host order applied here: the undo as before (no 'always'); this copy's wait is the host's 30 already (round 10's
-- keep): 0 for the call (r10e8f: the call refused, no unit), the keep puts the host's value back
b.Region.nextLivestockOrderIn = 30
onMessage(S, "host", "T", { "1", "2", "T", "host", "55", "UPGRADE", "97,94364,-75477,3376", "13" }, "")
if runJob and T.aq[1] then runJob(S, table.remove(T.aq, 1)) end
check(#begun == 2 and begun[2] == 13 and #posts == 2 and posts[2].always == nil, "6. a host order: applied, its undo without 'always'")
check(waitAt[2] == 0 and (T.stats.waitZero or 0) == 1, "6. ... the call ran with the wait at 0 though this copy held the host's 30 (" .. tostring(waitAt[2]) .. ")")
C.m89waitZero = false; b.Region.nextLivestockOrderIn = 30
onMessage(S, "host", "T", { "1", "2", "T", "host", "56", "UPGRADE", "97,94364,-75477,3376", "13" }, "")
if runJob and T.aq[1] then runJob(S, table.remove(T.aq, 1)) end
check(waitAt[3] == 30, "6. Coop.m89waitZero = false: the call with the wait as it is (" .. tostring(waitAt[3]) .. ")")
C.m89waitZero = nil
-- the host refuses a blocked own order: nothing was done here, no repair
T.own["friend1:900"] = { act = "UPGRADE", applyBack = true, t = NOW }
onMessage(S, "host", "T", { "1", "2", "T", "host", "77", "NAK", "friend1:900", "cannot%20upgrade%20on%20the%20host" }, "")
check((S.stats.t_ownOrderRefused or 0) == 1 and (S.stats.t_refused or 0) == 0 and #(T.undoQ or {}) == 0, "7. refused by the host: nothing to undo, no repair asked")

print("[the request not pending in the after-call: as before]")
local rec2 = see(sp, rp); lord.upgradeRequestPending = false
if T.blockNow then T.blockNow("its after-call") end
check(rec2.blockMiss ~= nil and not rec2.blocked and C.facts.ownOrderT ~= nil, "8. not pending: this copy's own game carries it out; the facts module's own-order guard set (as before)")

print("[switched off, the host, another upgrade]")
local T3, S3, b3, lord3, C3 = build("friend"); C3.m89block = false
local see3 = seeOf(T3); local sp3, rp3 = params(lord3, b3, 19)
local r3 = see3(sp3, rp3)
check(r3 and not r3.blockOwn and T3.blockRec == nil and C3.facts.ownOrderT ~= nil, "9. Coop.m89block = false: not blocked, the guard set (as before)")
local T4, S4, b4, lord4, C4 = build("host")
local see4 = seeOf(T4); local sp4, rp4 = params(lord4, b4, 19)
local r4 = see4(sp4, rp4)
check(r4 and not r4.blockOwn and T4.blockRec == nil, "10. the host's own order: not blocked")
local T5, S5, b5, lord5 = build("friend")
local see5 = seeOf(T5); local sp5, rp5 = params(lord5, b5, 3)
local r5 = see5(sp5, rp5)
check(r5 and not r5.blockOwn and T5.blockRec == nil, "11. a friend's other upgrade (not an animal): not blocked")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
