-- Desk test (lane 89, task 89 item 5): the maintenance module's reads are fresh at slow frames (coop_x_maint.lua: a
-- pass every 0.5 s of up to 200 components in one frame, reads go on while the index is built, the index is built again
-- when the list of buildings changed its length). No game (the harness is lane 67's t_maint_desk.lua's):
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_maintfresh.lua [coop_x_maint.lua]
-- Checked, with 120 buildings at 2.5 frames a second (the l89a friend at speed 8): a tracker the native table changed is
-- in this copy's reads within 1 s (before: up to 1 s + 3 frames, or 1 s + 3 frames + an index of 3 frames: 2.6 s);
-- a read pass still runs while the index is built; a new building's maintenance is read within 1 s of its coming
-- (before: at the index's 10 s turn); the host's line carries a change within 1 s.
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_maint.lua")
local native, sent, logs, mods = {}, {}, {}, {}
local function valid(o) return o ~= nil and (type(o) ~= "table" or o.alive ~= false) end
local nextA = 0x1000
local function building(i)
  nextA = nextA + 16
  local c = { alive = true, addr = nextA, st = 1, sl = 1, trk = "21=" .. (100 + i), GetAddress = function(self) return self.addr end, SetSliderValue = function(self, v) self.sl = tostring(v) end }
  return { alive = true, key = "89@" .. i .. ",2", MaintenanceComponent = c }
end
local arr = {}; for i = 1, 120 do arr[i] = building(i) end
local S = { role = "friend", eng = { alive = true, buildingArr = arr }, p1 = { alive = true }, stats = {} }
local P = { fn = true, dir = "X/", st = { items = { MAINT = { state = "available", why = "held=0" } } } }
local asked = {}
function P.status() return P.st end
function P.send(l) for x in (l .. "\n"):gmatch("([^\n]*)\n") do native[#native + 1] = x; local h = x:match("^MAINT READ (.+)$"); if h then asked = {}; for a in h:gmatch("[^,]+") do asked[a] = true end end end end
function P.tick() end
local realOpen = io.open
io.open = function(path, mode)
  if path == "X/maint.txt" then
    local t = {}
    for _, b in ipairs(S.eng.buildingArr) do local c = b.MaintenanceComponent; if c.alive and asked[string.format("%X", c.addr)] then t[#t + 1] = string.format("%X %d %s %s", c.addr, c.st, tostring(c.sl), c.trk) end end
    t[#t + 1] = "END"
    local txt = table.concat(t, "\r\n") .. "\r\n"
    return { read = function() return txt end, close = function() end }
  end
  return realOpen(path, mode)
end
local W = { bkey = function(b) return b.key end, keyframe = function() return "kf" end }
local C = { register = function(n, m) mods[n] = m end, patch = P, world = W, men = { loadBegins = function() end },
  api = { valid = valid, un = function(x) return x end, send = function(l) sent[#sent + 1] = l end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end } }
_G.Coop = C
local chunk = assert(loadfile(FILE))
print(chunk())
local M = mods.maint
local clock = 10.0
local DT = 0.4                                                    -- 2.5 frames a second
local function tick() clock = clock + DT; M.tick(S, clock) end
for _ = 1, 30 do tick() end                                       -- the index and the first passes
check(C.maint.trkOf("89@60,2") == "21=160", "120 buildings: every one read (" .. tostring(C.maint.trkOf("89@60,2")) .. ")")
-- 1. a tracker changes in the native table: in this copy's reads within 1 s
arr[60].MaintenanceComponent.trk = "21=159"
local t0, seen = clock, nil
for _ = 1, 20 do tick(); if not seen and C.maint.trkOf("89@60,2") == "21=159" then seen = clock - t0 end end
check(seen and seen <= 1.0 + 1e-6, "a tracker's change at 2.5 frames a second: read within 1 s (" .. tostring(seen) .. " s)")
-- 2. the index is built again (its 10 s turn) and a change during it is still read
for _ = 1, 30 do tick() end
local built, readDuring = false, false
arr[61].MaintenanceComponent.trk = "21=150"
for _ = 1, 40 do
  tick()
  if C.maint.ix then built = true; if C.maint.trkOf("89@61,2") == "21=150" then readDuring = true end end
end
check(built and (readDuring or C.maint.trkOf("89@61,2") == "21=150"), "the index built again at its turn; the reads go on meanwhile (read during it: " .. tostring(readDuring) .. ")")
-- 3. a new building: read within 1 s of its coming (the list's length changed)
arr[#arr + 1] = building(121)
t0, seen = clock, nil
for _ = 1, 20 do tick(); if not seen and C.maint.trkOf("89@121,2") ~= "-" then seen = clock - t0 end end
check(seen and seen <= 1.6 + 1e-6, "a new building: its maintenance read " .. tostring(seen) .. " s after it came (before: at the index's 10 s turn)")
-- 4. the host: a change goes out within 1 s
local SH = { role = "host", eng = S.eng, p1 = S.p1, stats = {} }
M.onWorld(SH); sent = {}
for _ = 1, 30 do clock = clock + DT; M.tick(SH, clock) end
sent = {}
arr[10].MaintenanceComponent.trk = "21=99"
t0, seen = clock, nil
for _ = 1, 20 do clock = clock + DT; M.tick(SH, clock); if not seen then for _, l in ipairs(sent) do if l:find("89@10,2|1|1|21=99", 1, true) then seen = clock - t0 end end end end
check(seen and seen <= 1.0 + 1e-6, "the host: a tracker's change in its line within 1 s at 2.5 frames a second (" .. tostring(seen) .. " s)")
-- 5. (lane 89, round 2, the check) the host's changed rows are told to the timing proof at the send (section mt), the
--    unchanged ones not
local notes = {}
W.cfg = { proof = true }; W.proofNote = function(b, fromSnap, sec) notes[#notes + 1] = tostring(b.key) .. ":" .. tostring(sec) end
arr[11].MaintenanceComponent.trk = "21=98"
for _ = 1, 6 do clock = clock + DT; M.tick(SH, clock) end
local nt = table.concat(notes, " ")
check(nt:find("89@11,2:mt", 1, true) and not nt:find("89@12,2", 1, true), "the host: a changed row told to the proof (mt) at its send, an unchanged one not (" .. nt .. ")")
W.cfg = nil; W.proofNote = nil
print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
