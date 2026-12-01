-- Desk test (lane 89, round 11; l89x day 382, ap zwei problems: the friend 1 for 0.5 s, a count the host never had) of
-- A HOST PROBLEMS LIST WITH A BUILDING NOT HERE YET (coop_world.lua W.friendHold; Coop.world.cfg.holdMissKeep): this
-- copy's list is kept while the host's names a building not here yet, at most 2.5 s, then written as it can be. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_probhold.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness of t_ownnl.lua) rel-0.2.9's file writes the short list at once.
local t, rows, sent, mod = 0, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local src; do local f = io.open(ARG1, "rb"); src = f and f:read("*a") or ""; if f then f:close() end end
local isNew = src:find("holdMissKeep", 1, true) ~= nil
local nextAddr = 0x20000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local rival = obj({ isBandit = false, getPawnSetupIndex = function() return 1 end })
local function bld(ty, x, y) return obj({ type = ty, K2_GetActorLocation = function() return { X = x, Y = y, Z = 0 } end }) end
local b49, b88 = bld(3, 84570, 66850), bld(88, 100000, 65200)
local zwei = obj({ ownerPawn = rival, regionUniqueTag = { ToString = function() return "zwei" end }, workerFamilies = { {} }, isSettled = true,
  Approval = 50, publicOrder = 60, summedApprovalFactors = {}, summedPublicOrderFactors = {}, publicOrderMemory = {} })
zwei.problems = { { Type = 22, live = true }, { Type = 49, building = b49 } }
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord, eng = obj({ regions = { zwei }, buildingArr = { b49 } }) }
local writes = {}
Coop.patch = { hOn = true, hGen = 1, holdSet = function() return true end, holdRows = function() end,
  holdProb = function(r, text)
    writes[#writes + 1] = text
    local list = {}
    for e in text:gmatch("[^/]+") do
      local ty = tonumber(e:match("^(%d+):")); local m = { Type = ty }
      for _, b in ipairs({ b49, b88 }) do if e:find(string.format(":%X:", b:GetAddress()), 1, true) or e:find(":" .. tostring(b:GetAddress()) .. ":", 1, true) then m.building = b end end
      list[#list + 1] = m
    end
    r.problems = list
  end }
local pass, fail = 0, 0
local function chk(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
t = 100
local W = Coop.world
W.prepare(S); W.me = lord.GetAddress()
W.regionByKey = function(k) if k == "zwei" then return zwei end end
W.on.rivals = true
local F = W.fr
F.hold = F.hold or {}; F.holdGen = F.holdGen or {}
local function line(pb) F.hold.zwei = "50|60|||" .. "|" .. pb; F.holdDirty = true end
local function hold() t = t + 0.25; W.friendHold(S) end
-- the host's list: 22 and 49 (this copy's the same), then 22 and the new pile 88@10000,6520's 33 (not here yet)
line("22:-:-/49:3@8457,6685:-"); hold()
local n0 = #writes
chk(#zwei.problems == 2, "the host's list as this copy's: 2 problems here")
line("22:-:-/33:88@10000,6520:-"); hold()
if isNew then
  chk(#zwei.problems == 2 and #writes == n0, string.format("the host's list names a pile not here yet: this copy's list kept (2 here, the host 2), not written short (%d problems here)", #zwei.problems))
  for _ = 1, 4 do hold() end
  chk(#zwei.problems == 2, "... 1 s later still kept")
  S.eng.buildingArr = { b49, b88 }; W.t.holdIdx = -100; t = t + 2.1; hold(); hold()
  chk(#zwei.problems == 2 and zwei.problems[2] and (zwei.problems[1].building == b88 or zwei.problems[2].building == b88), "the pile here: the host's list written (22 and 33 at the pile)")
  -- a building that never comes: after 2.5 s the list as it can be written
  line("22:-:-/33:88@10000,6520:-/41:72@9000,6000:-"); hold()
  local k1 = #zwei.problems
  for _ = 1, 12 do hold() end
  chk(k1 == 2 and #zwei.problems == 2, string.format("a host list naming a building that does not come: kept at first, then written as it can be after 2.5 s (%d, %d)", k1, #zwei.problems))
  -- (after the advisor) an entry that stays missing (a unit not found) does not spend the wait of one missing later
  S.eng.buildingArr = { b49 }; W.t.holdIdx = -100
  line("22:-:-/49:3@8457,6685:u77"); for _ = 1, 12 do hold() end
  local k2 = #zwei.problems
  line("22:-:-/49:3@8457,6685:u77/33:88@10000,6520:-"); local w0 = #writes; hold(); hold()
  chk(k2 == 1 and #writes == w0 and #zwei.problems == 1, string.format("a unit missing for 3 s (its list written as it can be: %d), then a pile not here yet: kept, not written again at once (%d writes)", k2, #writes - w0))
  W.cfg.holdMissKeep = 0
  line("22:-:-/33:88@10000,6520:-/44:72@9100,6100:-"); hold()
  chk(#zwei.problems == 1, "Coop.world.cfg.holdMissKeep = 0: written as it can be at once, as before")
else
  chk(#zwei.problems == 2, string.format("the host's list names a pile not here yet: not written short (%d problems here, the host 2)", #zwei.problems))
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
