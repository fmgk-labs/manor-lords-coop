-- Desk test (lane 89, round 4, item 3): a new building's maintenance row is read in the tick it is indexed, not at the
-- next read pass (coop_x_maint.lua readNew, tailAdd; switch Coop.maint.cfg.readNew). No game (the harness is
-- t_maintfresh.lua's):
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_maintnew.lua [coop_x_maint.lua]
-- l89i day 330: the friend's row of the new 89@10345,-9038 stayed "2|1|1|-" (trackers not read yet) for 0.4 s after the
-- host's "2|1|1|6=0". Checked at 2.5 frames a second with 120 buildings: the new building's trackers are in this copy's
-- reads in the tick the list's new length is seen (cfg.countEvery 0.25 s: the first tick after it came), and a read pass
-- that began before keeps it at its end; with the switch off, as before (the index's slices, then the next pass).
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
check(C.maint.trkOf("89@60,2") == "21=160", "120 buildings: every one read")
-- 1. a new building at the list's end: read in the first tick after it came
arr[#arr + 1] = building(121)
tick()
check(C.maint.trkOf("89@121,2") == "21=221", "1. a new building: its trackers read in the first tick after it came (" .. C.maint.trkOf("89@121,2") .. ")")
-- 2. ... and still there after the read pass that was running ends (its list was the index of its start)
local kept = true
for _ = 1, 12 do tick(); if C.maint.trkOf("89@121,2") ~= "21=221" then kept = false end end
check(kept, "2. kept through the end of the running pass and the index built again")
-- 3. the friend: the host's held values are set on it in that tick (MAINT SET before its READ)
C.maint.host = C.maint.host or {}
C.maint.host["89@122,2"] = { st = "2", trk = "6=0", sl = "1" }
native = {}
arr[#arr + 1] = building(122)
tick()
local iSet, iRead = 0, 0
local h122 = string.format("%X", arr[#arr].MaintenanceComponent.addr)
for i, l in ipairs(native) do if l:find("MAINT SET " .. h122, 1, true) and iSet == 0 then iSet = i end; if l:find("MAINT READ", 1, true) and l:find(h122, 1, true) and iRead == 0 then iRead = i end end
check(iSet > 0 and iRead > iSet, "3. the friend: the host's values set on the new building, then it is read, in the same tick (" .. iSet .. ", " .. iRead .. ")")
-- 4. the switch off: as before (not in the first tick)
C.maint.cfg.readNew = false
arr[#arr + 1] = building(123)
tick()
check(C.maint.trkOf("89@123,2") == "-", "4. Coop.maint.cfg.readNew = false: not read in the first tick (as before)")
for _ = 1, 10 do tick() end
check(C.maint.trkOf("89@123,2") == "21=223", "4. ... read at the next pass after the index, as before")
C.maint.cfg.readNew = nil
print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
