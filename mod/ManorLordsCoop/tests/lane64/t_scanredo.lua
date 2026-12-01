-- Desk test of the day scan's dates after a list changed while it was read (lane 64, task 64f item 2; coop_world.lua
-- wideStep phases 4 and 3). Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_scanredo.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- Session l64e2, day 341: the friend's scan read the forester's hut standing at 591.404 (host clock), the host's
-- demolish line went out at 591.434 and the friend took the hut out about 0.14 s later, behind the place its scan had
-- reached: the scan read every building again ("a list changed while it was read"), the hut was gone, and the sample
-- said "absent" dated 591.404, the time it had been read STANDING. The check judged a value the host had at that
-- moment 31 ms before the host had it ("foreign"). The same for a family that left while a region's families were read.
-- What a sample lacks is dated at the sample's end (rowTime); a row read again keeps the time of its new reading.
local t, rows, sent, mod = 100.0, {}, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end,
    send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local W = Coop.world
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function upvalue(fn, name, seen)
  seen = seen or {}; if type(fn) ~= "function" or seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
    if type(v) == "table" and n == "Check" then for _, f in pairs(v) do local r = upvalue(f, name, seen); if r then return r end end end
  end
end
local function setup(fn, name, v)
  for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then break end; if n == name then debug.setupvalue(fn, i, v); return true end end
end
local wideNew = assert(upvalue(mod.tick, "wideNew") or upvalue(mod.onMessage, "wideNew"), "wideNew not found")
local wideStep = assert(upvalue(mod.tick, "wideStep") or upvalue(mod.onMessage, "wideStep"), "wideStep not found")
local Check = assert(upvalue(mod.tick, "Check") or upvalue(mod.onMessage, "Check"), "Check not found")
local rowTime = assert(upvalue(Check.section, "rowTime"), "rowTime not found")
-- the building and family reads themselves are not what is tested: a stand-in names the row and notes it, as the
-- module's own reads end (Check.note)
assert(setup(wideStep, "wideBuilding", function(P, b, only, place)
  local k = b.key; P.bl[k] = "P|1|1|0|0"; P.bs[k] = "0|0|0|0|0"; Check.note(P, "building", k)
end), "wideBuilding not an upvalue of wideStep")
assert(setup(wideStep, "wideFamily", function(P, k, F, i)
  local key = k .. "#" .. F.id; P.fa[key] = "1|0"; Check.note(P, "family", key)
end), "wideFamily not an upvalue of wideStep")

local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local function building(n) return obj({ key = "86@" .. n .. ",-8598", type = 86, ownerPawn = lord }) end
local function fam(id) return { id = id } end
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {}, corpses = {}, residents = {} })
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ regions = { region }, buildingArr = {}, unitArr = {}, TemporalComponent = obj({}) }) }
assert(W.prepare(S))
W.S = S

-- run a scan of day <tag>: <hook>(st) is asked before each step (it may change the lists); a step is 0.05 s
local function scan(tag, hook)
  local st = wideNew(tag, 341, nil)
  for _ = 1, 400 do
    if hook then hook(st) end
    local w = wideStep(S, st); t = t + 0.05
    if w == nil then return st end
  end
  error("the scan did not end")
end

local function buildingRun(on)
  W.cfg.redoTimes = on
  local list = {}; for i = 1, 6 do list[i] = building(8981 + i) end
  S.eng.buildingArr = { list[1], list[2], list[3], list[4], list[5], list[6] }
  region.workerFamilies = {}
  local hut = list[3]; local readAt, goneAt
  local st = scan(on == false and "c1" or "f1", function(st)
    -- the hut read standing (its time noted), the scan two buildings further: the hut leaves the list
    if not goneAt and st.phase == 4 and st.i == 5 then
      readAt = st.P.times["building/" .. hut.key]
      table.remove(S.eng.buildingArr, 3); goneAt = t
    end
  end)
  return st, hut, readAt, goneAt, list
end

-- 1-4: a building taken out behind the place the scan reached
do
  local st, hut, readAt, goneAt, list = buildingRun(nil)
  check(readAt ~= nil and goneAt ~= nil and st.redo == 1, "buildings: the hut was read standing (" .. tostring(readAt) .. "), then left the list (" .. tostring(goneAt) .. "): the scan read again once")
  check(st.P.bs[hut.key] == nil, "buildings: the sample lacks the hut")
  check(st.P.times["building/" .. hut.key] == nil, "buildings: the hut has no time of its own in the sample (was dated " .. tostring(st.P.times["building/" .. hut.key]) .. ")")
  local smp = { times = st.P.times, finish = t }
  check(rowTime(smp, "bs", hut.key) == t and rowTime(smp, "bl", hut.key) == t, "buildings: the hut's absence (bs, bl) is dated at the sample's end, " .. tostring(t))
  local ok = true
  for i, b in ipairs(list) do if i ~= 3 then local bt = st.P.times["building/" .. b.key]; if not (bt and bt > goneAt) then ok = false end end end
  check(ok, "buildings: every building still there has the time of its reading AFTER the change")
end
-- 5: the control (redoTimes = false): the time of the standing reading stays (the fault of l64e2)
do
  local st, hut, readAt = buildingRun(false)
  check(st.P.times["building/" .. hut.key] == readAt, "control: with cfg.redoTimes = false the hut's absence keeps the time it was read standing (" .. tostring(readAt) .. "), as in l64e2")
  W.cfg.redoTimes = true
end
-- 6-8: a family that left while the region's families were read (four a step: two steps for six)
local function familyRun(on)
  W.cfg.redoTimes = on
  S.eng.buildingArr = { building(1) }
  local fs = {}; for i = 1, 6 do fs[i] = fam(i) end
  region.workerFamilies = { fs[1], fs[2], fs[3], fs[4], fs[5], fs[6] }
  local readAt, goneAt
  local st = scan(on == false and "c2" or "f2", function(st)
    if not goneAt and st.phase == 3 and st.fi == 4 then
      readAt = st.ft and st.ft.times["family/hof#2"]
      table.remove(region.workerFamilies, 2); goneAt = t
    end
  end)
  return st, readAt, goneAt
end
do
  local st, readAt, goneAt = familyRun(nil)
  check(readAt ~= nil and goneAt ~= nil, "families: family 2 was read (" .. tostring(readAt) .. "), then left (" .. tostring(goneAt) .. ")")
  check(st.P.fa["hof#2"] == nil and st.P.times["family/hof#2"] == nil, "families: the sample lacks family 2 and has no time of it (was " .. tostring(st.P.times["family/hof#2"]) .. ")")
  local ok = true
  for _, id in ipairs({ 1, 3, 4, 5, 6 }) do local ft = st.P.times["family/hof#" .. id]; if not (st.P.fa["hof#" .. id] and ft and ft > goneAt) then ok = false end end
  check(ok, "families: the five families still there are in the sample with the times of their reading after the change")
end
do
  local st, readAt = familyRun(false)
  check(st.P.times["family/hof#2"] == readAt, "control: with cfg.redoTimes = false family 2's time stays (" .. tostring(readAt) .. ")")
  W.cfg.redoTimes = true
end
-- 9: no change while read: every row keeps the time of its one reading (nothing lost by the rule)
do
  S.eng.buildingArr = { building(1), building(2) }; region.workerFamilies = { fam(1) }
  local st = scan("q1")
  check(st.redo == nil and st.P.times["building/86@1,-8598"] and st.P.times["building/86@2,-8598"] and st.P.times["family/hof#1"],
    "a scan with no change: every building and the family keep their time")
end
print(string.format("t_scanredo: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_scanredo: " .. fail .. " failed") end
