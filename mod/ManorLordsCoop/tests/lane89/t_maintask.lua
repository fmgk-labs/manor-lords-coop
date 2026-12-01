-- Desk test (lane 89, round 21, item 1): the maintenance row of a building is never sampled as "not read yet"
-- (coop_x_maint.lua trkOf(k, b), askNow; coop_world.lua section mt; switch Coop.maint.cfg.readAsked). No game (the harness
-- is t_maintnew.lua's):
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_maintask.lua [coop_x_maint.lua] [coop_world.lua]
-- Pinned check l89as, day 326: the friend placed a sawpit 30 ms before its day turned; the day's sample read the row
-- "2|1|1|-" (the module had not read the new building's trackers: it looks at the list's length every 0.25 s) for 0.13
-- to 0.37 s; the host only ever had "2|1|1|6=0". Checked: a building the module has no reading of is read when the
-- sample asks (the game's own list of that tick), before any tick of the module; nothing of the module's passes or the
-- host's lines changes by it; when it cannot be read the answer is nil (the row is left out), never "-".
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local FILE = ARG1 or (HERE .. "../../Scripts/coop_x_maint.lua")
local WFILE = ARG2 or (HERE .. "../../Scripts/coop_world.lua")
local native, sent, logs, mods = {}, {}, {}, {}
local function valid(o) return o ~= nil and (type(o) ~= "table" or o.alive ~= false) end
local nextA = 0x1000
local function building(i, trk)
  nextA = nextA + 16
  local c = { alive = true, addr = nextA, st = 2, sl = 1, trk = trk or ("6=" .. i), GetAddress = function(self) return self.addr end, SetSliderValue = function(self, v) self.sl = tostring(v) end }
  return { alive = true, key = "18@" .. i .. ",2", MaintenanceComponent = c }
end
local arr = {}; for i = 1, 30 do arr[i] = building(i) end
local S = { role = "friend", eng = { alive = true, buildingArr = arr }, p1 = { alive = true }, stats = {} }
local P = { fn = true, dir = "X/", st = { items = { MAINT = { state = "available", why = "held=0" } } } }
local asked, reads, failRead = {}, 0, false
function P.status() return P.st end
function P.send(l) for x in (l .. "\n"):gmatch("([^\n]*)\n") do native[#native + 1] = x; local h = x:match("^MAINT READ (.+)$"); if h then reads = reads + 1; asked = {}; for a in h:gmatch("[^,]+") do asked[a] = true end end end end
function P.tick() end
local realOpen = io.open
io.open = function(path, mode)
  if path == "X/maint.txt" then
    if failRead then return nil end
    local t = {}
    for _, b in ipairs(S.eng.buildingArr) do local c = b.MaintenanceComponent; if c.alive and asked[string.format("%X", c.addr)] then t[#t + 1] = string.format("%X %d %s %s", c.addr, c.st, tostring(c.sl), c.trk) end end
    t[#t + 1] = "END"
    local txt = table.concat(t, "\r\n") .. "\r\n"
    return { read = function() return txt end, close = function() end }
  end
  return realOpen(path, mode)
end
local W = { bkey = function(b) return b.key end, keyframe = function() return "kf" end }
local C = { register = function(n, m) mods[n] = m end, patch = P, world = W, men = { loadBegins = function() end }, s = S,
  api = { valid = valid, un = function(x) return x end, send = function(l) sent[#sent + 1] = l end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end } }
_G.Coop = C
local chunk = assert(loadfile(FILE))
print(chunk())
local M = mods.maint
local MC = C.maint
local clock = 10.0
local function tick(dt) clock = clock + (dt or 0.1); M.tick(S, clock) end
local function new(i, trk) local b = building(i, trk); arr[#arr + 1] = b; return b, b.key end
for _ = 1, 30 do tick() end
check(MC.trkOf("18@7,2", arr[7]) == "6=7", "30 buildings: every one read by the module's own passes")

-- 1. l89as: a building placed in this frame, the day's sample asks before any tick of the module
local b, k = new(31)
local r0 = reads
local v = MC.trkOf(k, b)
check(v == "6=31", "1. a building of this frame: the sample's row has its trackers at once, not \"-\" (" .. tostring(v) .. ")")
check(reads == r0 + 1, "1. ... by one native read of that component (" .. (reads - r0) .. ")")
-- 2. nothing of the module's own book changed; the same again within cfg.readEvery costs no read
check(MC.cur[k] == nil, "2. the module's own reads (what the host sends, what a friend compares) are not touched")
r0 = reads; local v2 = MC.trkOf(k, b)
check(v2 == "6=31" and reads == r0, "2. asked again in the same half second: the same answer, no second native read")
-- 3. the module's own read takes over (the list's new length seen, the building indexed and read)
for _ = 1, 4 do tick() end
r0 = reads
check(MC.cur[k] ~= nil and MC.trkOf(k, b) == "6=31" and reads == r0, "3. after the module's next ticks: its own reading, no extra read")
for _ = 1, 8 do tick() end
check(type(MC.ask) == "table" and MC.ask[k] == nil, "3. the kept answer is dropped at the end of a pass")
-- 4. a component that truly has no trackers: "-" is the game's own word
local b4, k4 = new(32, "-")
check(MC.trkOf(k4, b4) == "-", "4. a component with no trackers in the game: \"-\" (the game's own list is empty)")
-- 5. it cannot be read now: nil (the row is left out), never "-"
for _ = 1, 4 do tick() end
local b5, k5 = new(33)
failRead = true
check(MC.trkOf(k5, b5) == nil, "5. the native read fails: nil (the row is left out), not \"-\"")
failRead = false
local b6, k6 = new(34); b6.MaintenanceComponent.alive = false
check(MC.trkOf(k6, b6) == nil, "5. the component is not valid: nil")
local b7, k7 = new(35); b7.alive = false
check(MC.trkOf(k7, b7) == nil, "5. the building is not valid: nil")
b6.MaintenanceComponent.alive = true; b7.alive = true
-- 6. at most cfg.askMax native reads between two passes
for _ = 1, 8 do tick() end
MC.cfg.askMax = 3
local got, none = 0, 0
r0 = reads
for i = 40, 45 do local bb, kk = new(i); local x = MC.trkOf(kk, bb); if x == "6=" .. i then got = got + 1 elseif x == nil then none = none + 1 end end
check(got == 3 and none == 3 and reads == r0 + 3, "6. cfg.askMax = 3: three read, three left out (nil), three native reads (" .. got .. ", " .. none .. ", " .. (reads - r0) .. ")")
MC.cfg.askMax = nil
for _ = 1, 8 do tick() end
check(MC.trkOf("18@45,2", arr[#arr]) == "6=45", "6. ... and read by the module's own pass afterwards")
-- 7. the host's lines: an asked reading is never sent, and no "gone" word follows it
S.role = "host"
for _ = 1, 8 do tick() end
sent = {}
local b8, k8 = new(50)
check(MC.trkOf(k8, b8) == "6=50", "7. the host's own new building: read when its sample asks")
check(#sent == 0, "7. ... nothing sent by the asking itself")
for _ = 1, 12 do tick() end
local gone, said = false, false
for _, l in ipairs(sent) do if l:find(k8 .. "|!", 1, true) then gone = true end; if l:find(k8 .. "|2|1|6=50", 1, true) then said = true end end
check(said and not gone, "7. ... the host's line names it once its own pass read it, never as gone")
S.role = "friend"
-- 8. without the building (an older caller): as before
check(MC.trkOf("18@999,2") == "-", "8. trkOf(k) without a building, no reading: \"-\" as before")
-- 9. the switch off: as before ("-" until the module's own read)
for _ = 1, 8 do tick() end
MC.cfg.readAsked = false
local b9, k9 = new(60)
r0 = reads
check(MC.trkOf(k9, b9) == "-" and reads == r0, "9. Coop.maint.cfg.readAsked = false: \"-\" and no read (as before)")
for _ = 1, 6 do tick() end
check(MC.trkOf(k9, b9) == "6=60", "9. ... read by the module's own pass, as before")
MC.cfg.readAsked = nil
-- 10. no index yet (a world just loaded): nil, not a read of every building one by one
M.onWorld(S)
r0 = reads
check(MC.trkOf("18@7,2", arr[7]) == nil and reads == r0, "10. right after a load (no index yet): nil, no native read")
for _ = 1, 6 do tick() end
check(MC.trkOf("18@7,2", arr[7]) == "6=7", "10. ... and the module's own reading from its first pass")
-- 11. a copy that reads nothing at all (no native item): "-" as before
P.st.items.MAINT.state = "off"
local b11, k11 = new(70)
check(MC.trkOf(k11, b11) == "-", "11. no native item on this copy: \"-\" as before (nothing is read here at all)")
P.st.items.MAINT.state = "available"
-- 12. the sample (coop_world.lua section mt) hands the building over and leaves the row out on nil
local f = assert(realOpen(WFILE, "rb")); local src = f:read("*a"); f:close()
check(src:find("M.trkOf(k, b)", 1, true) ~= nil, "12. coop_world.lua: the sample asks with the building (M.trkOf(k, b))")
check(src:find("if trk then P.mt[k] = st", 1, true) ~= nil, "12. coop_world.lua: no row when the answer is nil")
print(string.format("\nRESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
