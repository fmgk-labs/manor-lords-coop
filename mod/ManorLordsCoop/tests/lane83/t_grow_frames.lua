-- Lane 83, round 13: desk test of the births hold (coop_x_people.lua friendGrow with the frame ledger, coop_frames.lua).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane83/t_grow_frames.lua
-- The people module's growth queue is driven with its own friendGrow; the make of a line (friendGrowOne) and what it
-- would make (growMakes) are stand-ins, so the test sees the queue's order and the ledger's holds only.
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane83/[^/]*$") or ".") .. "/Scripts/"
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

local T = 1000
os.clock = function() return T end
local nextA = 0x1000
local function unit(role) nextA = nextA + 0x10; local a = nextA; return { currentUnitRole = role, GetAddress = function() return a end, IsValid = function() return true end } end
local S = { role = "friend", on = true, stats = {}, worlds = 1 }
S.eng = { unitArr = {}, IsValid = function() return true end, getDaysTotal = function() return 400 end }
local mods = {}
_G.Coop = { s = S, people = { on = { grow = true, families = true, members = true } }, values = { frOn = true },
  register = function(n, m) mods[n or "?"] = m end,
  api = { valid = function(o) return o ~= nil and o ~= false end, un = function(o) return o end, log = function() end, send = function() end,
          btype = function() return 0 end, isPaused = function() return false end },
  events = { hostO = {} } }
local C = _G.Coop
dofile(scripts .. "coop_frames.lua")
local Fr = C.frames
-- coop_x_people.lua's register is called with the module table only
C.register = function(a, b) mods.people = b or a end
local okL, eL = pcall(dofile, scripts .. "coop_x_people.lua")
check(okL, "coop_x_people.lua loads with a made-up core (" .. tostring(eL) .. ")")
local P = C.people
check(type(P.growNow) == "function", "the people module gives the ledger its release (P.growNow)")
-- friendGrow and its upvalues
local function upv(f, name) local i = 1; while true do local n, v = debug.getupvalue(f, i); if not n then return end; if n == name then return v, i end; i = i + 1 end end
local friendGrow = upv(P.growNow, "friendGrow")
check(type(friendGrow) == "function", "friendGrow is found")
local made = {}
local function setUp(name, v) local _, i = upv(friendGrow, name); assert(i, "no upvalue " .. name); debug.setupvalue(friendGrow, i, v) end
setUp("friendGrowOne", function(S0, clock, ev) S.eng.unitArr[#S.eng.unitArr + 1] = unit(ev.role); made[#made + 1] = ev.id; return true, "made" end)
setUp("growMakes", function(S0, ev) if ev.role then return { [ev.role] = 1 } end end)

local function tick(dt) T = T + (dt or 0.067); Fr.pre(S, T); friendGrow(S, T); Fr.post(S, T) end
local function uf(seq, add, gone) mods.frames.onMessage(S, "host", "UF", { "", "0", "UF", tostring(seq), add, gone }) end
local function ev(id, role, kind) return { id = id, role = role, kind = kind or "M", rk = "zwei", place = 1, n = 2, day = 400, t = T, home = "-" } end
local function reset() Fr.reset(); S.eng.unitArr = {}; for _ = 1, 20 do S.eng.unitArr[#S.eng.unitArr + 1] = unit(0) end; made = {}; P.gq = {}; tick() end

-- 1 two births of one host frame (run 35l: the second could not claim; held to the limit): both held, made together
reset()
uf(1, "1,2,5x18", "-")
P.gq = { ev("a", 1), ev("b", 2) }
tick()
check(#made == 0, "two births of one frame with 18 soldiers: both held while the soldiers are missing")
check((Fr.stats.held or 0) >= 2, "both lines claimed the frame (" .. tostring(Fr.stats.held) .. " held)")
for _ = 1, 18 do S.eng.unitArr[#S.eng.unitArr + 1] = unit(5) end
T = T + 0.3; Fr.pre(S, T)
check(#made == 2 and made[1] == "a" and made[2] == "b", "the soldiers came: both births made in that settle, in order (" .. #made .. ")")
check(#P.gq == 0, "the queue is empty")
-- 2 a birth that makes nothing (a new home) is not held, and is not held up
reset()
uf(1, "5x18", "-")
P.gq = { ev("home", nil) }
tick()
check(#made == 1, "a line that makes no unit (growMakes nil) is taken at once")
-- 3 a line after a held one that cannot be held waits behind it, in order
reset()
uf(1, "1,5x18", "-")
P.gq = { ev("held", 1), ev("after", 2) }     -- "after": role 2 has no open frame
tick()
check(#made == 0 and #P.gq == 2, "the second line (no frame of its role) waits behind the held one")
for _ = 1, 18 do S.eng.unitArr[#S.eng.unitArr + 1] = unit(5) end
T = T + 0.2; Fr.pre(S, T)
check(#made == 2 and made[1] == "held" and made[2] == "after", "released: the held line, then the one behind it, in the same settle (" .. #made .. ")")
-- 4 a frame never whole: the held birth is made at the limit, not kept
reset()
uf(1, "1,5x18", "-")
P.gq = { ev("late", 1) }
tick()
for _ = 1, 25 do tick(0.067) end
check(#made == 1 and (Fr.stats.ranLate or 0) >= 1, "a frame never whole: the held birth made when the ledger gives it up (1.5 s)")
-- 6 (l83r32a) a birth in a host frame that also took a soldier out (same length): held until this copy's soldier goes
reset(); for _ = 1, 3 do S.eng.unitArr[#S.eng.unitArr + 1] = unit(5) end; tick()
uf(1, "2", "5")
P.gq = { ev("third", 2) }
tick()
check(#made == 0, "a birth of a frame with a soldier gone: held while this copy's soldier is still here")
for i = #S.eng.unitArr, 1, -1 do if S.eng.unitArr[i].currentUnitRole == 5 then table.remove(S.eng.unitArr, i); break end end
S.eng.lastUniqueID = (S.eng.lastUniqueID or 0) + 0   -- (the friend's own take-out: the length changes)
T = T + 0.9; Fr.pre(S, T)
check(#made == 1, "this copy's soldier went (0.9 s later, its own day): the person made in that settle (the length never off)")
-- 5 the ledger off: nothing held
reset(); Fr.cfg.on = false
uf(1, "1,5x18", "-"); P.gq = { ev("off", 1) }; tick()
check(#made == 1, "Coop.frames.cfg.on = false: made at once")
Fr.cfg.on = true

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_grow_frames: " .. fail .. " failed") end
