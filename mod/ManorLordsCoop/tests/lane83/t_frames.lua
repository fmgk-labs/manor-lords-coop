-- Lane 83, round 12: desk test of the frame ledger (coop_frames.lua), with the round 11 traces' cases.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane83/t_frames.lua
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane83/[^/]*$") or ".") .. "/Scripts/"
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

local T = 1000
os.clock = function() return T end
local sent, logs = {}, {}
local S = { role = "friend", on = true }
local nextA = 0x1000
local function unit(role) nextA = nextA + 0x10; local a = nextA; return { currentUnitRole = role, GetAddress = function() return a end } end
S.eng = { unitArr = {}, IsValid = function() return true end }
local function addUnits(role, n) for _ = 1, n do S.eng.unitArr[#S.eng.unitArr + 1] = unit(role) end end
local function removeRole(role, n)
  for i = #S.eng.unitArr, 1, -1 do if n > 0 and S.eng.unitArr[i].currentUnitRole == role then table.remove(S.eng.unitArr, i); n = n - 1 end end
end
local mods = {}
_G.Coop = { s = S, api = { valid = function(x) return x ~= nil and x ~= false end, log = function(f, ...) logs[#logs + 1] = string.format(f, ...) end,
  send = function(l) sent[#sent + 1] = l end, un = function(x) return x end }, register = function(n, m) mods[n] = m end }
dofile(scripts .. "coop_frames.lua")
local Fr = _G.Coop.frames
check(type(Fr.hold) == "function" and mods.frames, "the ledger loads outside the game")

-- the list length a trace at the end of every tick sees
local seen = {}
local function tick(dt) T = T + (dt or 0.067); Fr.post(S, T); seen[#seen + 1] = #S.eng.unitArr end
local function uf(seq, add, gone) mods.frames.onMessage(S, "host", "UF", { "", tostring(T), "UF", tostring(seq), add, gone }) end
local function never(hostCounts) for _, n in ipairs(seen) do local ok = false; for _, h in ipairs(hostCounts) do if h == n then ok = true end end; if not ok then return n end end; return nil end

-- HOST: a change of the list goes out as one line
do
  local H = { role = "host", on = true, eng = { unitArr = {}, IsValid = function() return true end } }
  for _ = 1, 3 do H.eng.unitArr[#H.eng.unitArr + 1] = unit(0) end
  Fr.pre(H, T)
  check(#sent == 0, "host: the first look sends nothing")
  for _, r in ipairs({ 7, 12 }) do H.eng.unitArr[#H.eng.unitArr + 1] = unit(r) end
  for _ = 1, 54 do H.eng.unitArr[#H.eng.unitArr + 1] = unit(5) end
  Fr.pre(H, T)
  check(sent[1] == "UF 1 5x54,7,12 -", "host: one frame's units in one line (" .. tostring(sent[1]) .. ")")
  Fr.pre(H, T); check(#sent == 1, "host: no change, no line")
  table.remove(H.eng.unitArr, 1); Fr.pre(H, T)
  check(sent[2] == "UF 2 - 0", "host: a unit gone (" .. tostring(sent[2]) .. ")")
  -- (round 13) one unit in and one out in one frame: the length stays, the engine's last id moves (l83r29a... l83r32a)
  H.eng.lastUniqueID = 731; Fr.pre(H, T); local n0 = #sent
  for i = #H.eng.unitArr, 1, -1 do if H.eng.unitArr[i].currentUnitRole == 5 then table.remove(H.eng.unitArr, i); break end end
  H.eng.unitArr[#H.eng.unitArr + 1] = unit(2); H.eng.lastUniqueID = 732
  Fr.pre(H, T)
  check(#sent == n0 + 1 and sent[#sent] == "UF 3 2 5", "host: a frame with one in and one out (same length) sends its line (" .. tostring(sent[#sent]) .. ")")
end

-- (round 19) HOST: units made and gone again within 1 s are named in the log (l88S23: 18 brigands for 0.21 s)
do
  Fr.reset(); local T0 = T; local sl0 = Fr.stats.shortLived or 0
  local H = { role = "host", on = true, eng = { unitArr = {}, IsValid = function() return true end } }
  for _ = 1, 3 do H.eng.unitArr[#H.eng.unitArr + 1] = unit(0) end
  Fr.pre(H, T)
  local nLog = #logs
  for _ = 1, 18 do H.eng.unitArr[#H.eng.unitArr + 1] = unit(5) end
  H.eng.unitArr[#H.eng.unitArr + 1] = unit(7)                                   -- a unit of the same frame that stays
  T = T + 0.12; Fr.pre(H, T)
  T = T + 0.21; for i = #H.eng.unitArr, 1, -1 do if H.eng.unitArr[i].currentUnitRole == 5 then table.remove(H.eng.unitArr, i) end end; Fr.pre(H, T)
  local said = {}; for i = nLog + 1, #logs do if logs[i]:find("short%-lived on the host") then said[#said + 1] = logs[i] end end
  check(#said == 1 and said[1]:find("%+5x18 made in frame 1, gone in frame 2 after 0%.21 s"), "host: 18 soldiers made and gone 0.21 s later: one line (" .. tostring(said[1]) .. ")")
  -- units that stay over 1 s, then go: no such line
  for _ = 1, 4 do H.eng.unitArr[#H.eng.unitArr + 1] = unit(12) end
  T = T + 0.1; Fr.pre(H, T); T = T + 1.3
  for i = #H.eng.unitArr, 1, -1 do if H.eng.unitArr[i].currentUnitRole == 12 then table.remove(H.eng.unitArr, i) end end; Fr.pre(H, T)
  local more = 0; for i = nLog + 1, #logs do if logs[i]:find("short%-lived on the host") then more = more + 1 end end
  check(more == 1 and (Fr.stats.shortLived or 0) == sl0 + 1, "host: 4 animals gone 1.3 s after they came: not named (lines " .. more .. ")")
  T = T0 + 5; sent = {}
end

-- l83r29a 1795309187.433: one host frame +[7,12,5x54]; the pair 0.11 s, the brigands 0.52 s after it
Fr.reset(); addUnits(0, 441); tick()
seen = {}
uf(1, "5x54,7,12", "-")
local made = false
tick(0.11)
check(Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1); made = true end, "pair") == true, "l83r29a: the merchant's pair is held for his frame")
tick(); tick()
check(not made and #S.eng.unitArr == 441, "l83r29a: nothing of the frame here before the brigands")
T = T + 0.3; addUnits(5, 18); addUnits(5, 18); addUnits(5, 18); tick()
check(made and #S.eng.unitArr == 497, "l83r29a: the brigands came: the pair made in the same tick (" .. #S.eng.unitArr .. ")")
check(never({ 441, 497 }) == nil, "l83r29a: the list never had a length the host did not have (" .. tostring(never({ 441, 497 })) .. ")")
tick(); check(Fr.stats.ranWhole == 1, "l83r29a: run as a whole frame")

-- run 35i: the pair 0.19 s before 108 soldiers (two host frames); the pair 1.76 s late (before round 11), soldiers 0.47 s
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 443); tick(); seen = {}
uf(1, "7,12", "-"); T = T + 0.19; uf(2, "5x108", "-")
T = T + 0.28; addUnits(5, 108); tick()                                   -- the soldiers 0.47 s after their frame
T = T + 1.0; local held = Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair")
check(held == false, "35i: a pair later than its frame's limit is not held (it is made at once)")
-- the same with today's fast pair: in order by itself
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 443); tick(); seen = {}
uf(1, "7,12", "-"); T = T + 0.1
check(Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair"), "35i: the pair of the first frame is held")
tick(); check(#S.eng.unitArr == 445, "35i: its frame is whole: made at the end of that tick")
T = T + 0.09; uf(2, "5x108", "-"); T = T + 0.47; addUnits(5, 108); tick()
check(never({ 443, 445, 553 }) == nil, "35i: the lengths in the host's order")

-- 35j 7495.86: 72 soldiers, then 0.43 s later a pair (two frames); the pair waits for the earlier frame
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 443); tick(); seen = {}
uf(1, "5x72", "-"); T = T + 0.43; uf(2, "7,12", "-"); T = T + 0.03
check(Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair"), "35j: the pair is held")
tick(); check(#S.eng.unitArr == 443, "35j: not made while the earlier frame (the soldiers) is still missing here")
T = T + 0.01; addUnits(5, 72); tick()
check(#S.eng.unitArr == 517 and never({ 443, 515, 517 }) == nil, "35j: the soldiers came: the pair in the same tick, in order (" .. #S.eng.unitArr .. ")")

-- 35j 7775.79: 18 soldiers made and gone 0.09 s later on the host: void, nothing waits for it
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 411); tick(); seen = {}
uf(1, "5x18", "-"); T = T + 0.09; uf(2, "-", "5x18"); T = T + 0.2; uf(3, "7,15", "-"); T = T + 0.05
check(Fr.hold({ [7] = 1, [15] = 1 }, nil, function() addUnits(7, 1); addUnits(15, 1) end, "pair"), "35j: a pair after a frame the host undid is held")
tick(); check(#S.eng.unitArr == 413 and (Fr.stats.void or 0) >= 1, "35j: the undone frame is void: the pair goes at once")
-- (round 19) run 39b: a squad the host made and took away 0.58 s later was never sent (the core's hold); its two frames
-- are void too (the hold sends no squad gone before its second full pass: up to about 1.1 s), so a pair behind them
-- does not wait for the limit
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); tick(); seen = {}; local v0 = Fr.stats.void or 0
uf(1, "5x18", "-"); T = T + 0.58; uf(2, "-", "5x18"); T = T + 0.1; uf(3, "7,12", "-"); T = T + 0.05
check(Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair"), "39b: a pair after a squad's frames the host's hold never sent is held")
tick(); check(#S.eng.unitArr == 402 and (Fr.stats.void or 0) == v0 + 1, "39b: the frames 0.58 s apart are void: the pair goes at once (" .. #S.eng.unitArr .. ")")
-- frames 1.3 s apart are not paired (past the void window): the pair waits for the limit, as before
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); tick(); seen = {}; v0 = Fr.stats.void or 0
uf(1, "5x18", "-"); T = T + 1.3; uf(2, "-", "5x18"); T = T + 0.05
Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair")
check((Fr.stats.void or 0) == v0, "frames 1.3 s apart: not void")
-- (the lead's ruling) only soldiers' frames take the 1.2 s window: other makers keep 0.5 s (a town's animals come 0.8
-- to 1.4 s behind the host's frame, so an unrelated +3 and -3 of them must not pair)
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); tick(); seen = {}; v0 = Fr.stats.void or 0
uf(1, "9x3", "-"); T = T + 0.8; uf(2, "-", "9x3"); T = T + 0.05
check((Fr.stats.void or 0) == v0, "animals' frames 0.8 s apart: not void (0.5 s for every maker but the squads)")
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); tick(); seen = {}; v0 = Fr.stats.void or 0
uf(1, "9x3", "-"); T = T + 0.3; uf(2, "-", "9x3"); T = T + 0.05
check((Fr.stats.void or 0) == v0 + 1, "animals' frames 0.3 s apart: void, as before")
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); tick(); seen = {}; v0 = Fr.stats.void or 0
uf(1, "5x18,9", "-"); T = T + 0.8; uf(2, "-", "5x18,9"); T = T + 0.05
check((Fr.stats.void or 0) == v0, "a frame of soldiers and an animal 0.8 s apart: not void (not soldiers only)")

-- a part that never comes: given up at the limit, the held make runs then
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 100); tick(); seen = {}
uf(1, "5x10,7,12", "-"); T = T + 0.1
Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair")
for _ = 1, 12 do tick(0.1) end
check(#S.eng.unitArr == 100, "a missing part: held while within the limit")
for _ = 1, 10 do tick(0.1) end
check(#S.eng.unitArr == 102 and (Fr.stats.ranLate or 0) == 1, "a missing part: given up at the limit, the pair made then")

-- a take-out: the stand-in's held until the soldiers of the same frame went here
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 400); addUnits(7, 1); addUnits(5, 2); tick(); seen = {}
uf(1, "-", "5x2,7"); T = T + 0.2
check(Fr.hold(nil, { [7] = 1 }, function() removeRole(7, 1) end, "gone"), "a take-out is held for its frame")
tick(); check(#S.eng.unitArr == 403, "the take-out waits for the soldiers")
T = T + 0.5; removeRole(5, 2); tick()
check(#S.eng.unitArr == 400 and never({ 403, 400 }) == nil, "the soldiers went: the stand-in in the same tick")

-- an earlier host frame this copy never answers must not hold the pair while a LATER frame lands (the advisor's case)
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 300); tick(); seen = {}
uf(1, "0x2", "-"); T = T + 0.05; uf(2, "7,12", "-"); T = T + 0.05
check(Fr.hold({ [7] = 1, [12] = 1 }, nil, function() addUnits(7, 1); addUnits(12, 1) end, "pair"), "dead frame: the pair is held")
tick(); check(#S.eng.unitArr == 300, "dead frame: the pair waits for the earlier frame")
T = T + 0.2; uf(3, "5x20", "-"); T = T + 0.3; addUnits(5, 20); tick()
check(#S.eng.unitArr == 322, "dead frame: the later frame's soldiers seen: the pair runs in that same settle (" .. #S.eng.unitArr .. ")")
-- the friend settles before the modules too (Fr.pre after the inbox)
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 50); tick(); uf(1, "5x3,7", "-"); T = T + 0.1
Fr.hold({ [7] = 1 }, nil, function() addUnits(7, 1) end, "standin")
addUnits(5, 3); Fr.pre(S, T)
check(#S.eng.unitArr == 54, "a friend's Fr.pre (after its inbox) settles: the stand-in made before any module's tick")
-- (round 15) after a module's tick while a make is held (Fr.mid): the make runs before the next module reads the list
Fr.reset(); S.eng.unitArr = {}; addUnits(0, 532); tick(); uf(1, "0,9x3", "-"); T = T + 0.1
Fr.hold({ [0] = 1 }, nil, function() addUnits(0, 1) end, "person")
check((Fr.held or 0) == 1, "one make held (Fr.held)")
addUnits(9, 3)                       -- the facts module's tick makes the 3 animals
Fr.mid(S, T)                         -- (coop.lua, right after that module's tick)
check(#S.eng.unitArr == 536 and (Fr.held or 0) == 0, "Fr.mid after the facts module's tick: the person made at once, the next module reads 536 (" .. #S.eng.unitArr .. ")")
-- off: nothing held
Fr.reset(); Fr.cfg.on = false; S.eng.unitArr = {}; addUnits(0, 10); tick(); uf(1, "7", "-")
check(Fr.hold({ [7] = 1 }, nil, function() end, "x") == false and Fr.stats.wouldHold >= 1, "cfg.on = false: nothing held, counted as would-hold")
Fr.cfg.on = true
-- a host
S.role = "host"; check(Fr.hold({ [7] = 1 }, nil, function() end, "x") == false, "the host holds nothing"); S.role = "friend"

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_frames: " .. fail .. " failed") end
