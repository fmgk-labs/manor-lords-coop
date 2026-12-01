-- Desk test (lane 64, task 64e): a body the host's game took away goes on a friend within 3 s, for every kind of body.
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_corpse_gone.lua mod/ManorLordsCoop/Scripts
-- Lane 83's session l83r44a, days 416 and 421: a soldier's body (role 5, no name) left the host's unit list with no death
-- line before it; the friend's body followed 4.6 and 3.7 s later. A nameless body had no "the host took it away" path:
-- it waited for the rule of an unexplained extra (3 s of standing difference) plus a look of each copy (1 s each).
-- Checked (a friend, then the host):
--   a nameless body paired with the host's by unit id (the same id from the load; or the id the death line named) or by
--   a clear place goes at the first look after the host's list lost it; two nameless bodies too close to pair: the host's
--   count of that role fell, so one goes at once; a named body whose name is not unique: the same by the count; a named
--   villager and an animal (unique names, as before); five soldiers at once (more than the old cap of 3); a body kept for
--   the host's unpaired one in another region goes when that one goes; a death of the host still waiting does not hold
--   it; an extra the host never had still waits 3 s; the switch off: as before; the host looks at its lists in the tick
--   a corpse list or the unit list changed, not up to 1 s later.
local scripts = assert(ARG1)
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local T = 1000.0
os.clock = function() return T end
local logs, sent = {}, {}
local nextA = 0x30000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function valid(o) return type(o) == "table" and o.GetAddress ~= nil and o:IsValid() end
local M
Coop = { api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end },
  s = { role = "friend", worlds = 1 }, register = function(_, m) M = m end,
  facts = { dayRule = function(since, id, d, clock, paused)
    if d == 0 then since[id] = nil; return false end
    if paused or math.abs(d) > 1 then since[id] = nil; return true end
    local s = since[id]; if not s then since[id] = clock; return false end
    if clock - s >= 3.0 then since[id] = nil; return true end
    return false end } }
dofile(scripts .. "/coop_x_events.lua")
local E = Coop.events
E.corpseDaysReady = true
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendCorpses, hostCorpsesQuick
for _, f in pairs(M) do
  if type(f) == "function" then
    friendCorpses = friendCorpses or upvalue(f, "friendCorpses")
    hostCorpsesQuick = hostCorpsesQuick or upvalue(f, "hostCorpsesQuick")
  end
end
check(type(friendCorpses) == "function", "friendCorpses found")

local function region(tag) local r = obj({ corpses = {} }); r.regionUniqueTag = { ToString = function() return tag end }; return r end
local sel, wald = region("sel"), region("wald")
local destroyed = {}
local S = { role = "friend", worlds = 1, worldT = 0, stats = {}, eng = obj({ regions = { sel, wald }, unitArr = {} }) }
function S.eng:getDaysTotal() return 400 end
function S.eng:destroyUnit(u)
  destroyed[#destroyed + 1] = u
  for _, r in ipairs({ sel, wald }) do for i = #r.corpses, 1, -1 do if r.corpses[i] == u then table.remove(r.corpses, i) end end end
  for i = #S.eng.unitArr, 1, -1 do if S.eng.unitArr[i] == u then table.remove(S.eng.unitArr, i) end end
  u.gone = true
end
-- a body: x, y in metres; its name ("" = none) and unit id
local function body(reg, role, x, y, name, id, days)
  local u = obj({ dead = true, assignedUnitRole = role, currentUnitRole = role, DisplayName = { ToString = function() return name or "" end },
    realPos = { X = x * 100, Y = y * 100, Z = 0 }, MLCoopCorpseDays = days or 2, UniqueID = id })
  reg.corpses[#reg.corpses + 1] = u
  S.eng.unitArr[#S.eng.unitArr + 1] = u
  return u
end
-- the host's whole list of a region, as its E PC line gives it: { role, x m, y m, name, id, days }
local function host(tag, list)
  local l = {}
  for _, b in ipairs(list) do l[#l + 1] = { role = b[1], x = b[2] * 100, y = b[3] * 100, n = b[4] or "", id = b[5], days = b[6] or 2 } end
  E.hostC[tag] = { t = T, n = #l, whole = true, list = l, day = 400 }
end
local function clear()
  for _, r in ipairs({ sel, wald }) do for i = #r.corpses, 1, -1 do r.corpses[i] = nil end end
  for i = #S.eng.unitArr, 1, -1 do S.eng.unitArr[i] = nil end
  destroyed = {}; E.cState = {}; E.stats = {}; E.hostC = {}; E.pdQ = {}; Coop.bodyHostId = nil
end
E.hostC = {}; E.cState = {}; E.pdQ = {}; E.stats = {}
E.on.vdeaths = false
local function look(dt) T = T + (dt or 0); friendCorpses(S, T) end
local function gone(u) for _, d in ipairs(destroyed) do if d == u then return true end end; return false end
local function ngone(t) local n = 0; for _, u in ipairs(t) do if gone(u) then n = n + 1 end end; return n end

-- 1. a nameless soldier's body from the load (the same unit id on both copies): the host's list loses it
clear()
local s1 = body(wald, 5, 805, 170, "", 701)
host("wald", { { 5, 805.1, 170.2, "", 701 } }); host("sel", {})
look(0); look(1.0)
local before1 = gone(s1)
T = T + 0.2; host("wald", {})                                   -- the host's game took the body away; its line comes
look(0.05)
check(not before1 and gone(s1), "a nameless soldier paired by unit id: taken out at the first look after the host's line (not after 3 s)")
check((E.stats.c_hostGone or 0) == 1, "counted as the host's body gone (c_hostGone " .. tostring(E.stats.c_hostGone) .. ")")
-- 2. a man of a squad made here for the host: his own id is another; the death line's host id is kept by address
clear()
local s2 = body(wald, 5, 50, 50, "", 9002)
local s2b = body(wald, 5, 51, 50, "", 9003)
Coop.bodyHostId = { [s2.GetAddress()] = { id = 598, own = 9002 }, [s2b.GetAddress()] = { id = 599, own = 9003 } }
host("wald", { { 5, 50.5, 51, "", 598 }, { 5, 51.5, 50.5, "", 599 } })
look(0); look(1.0)
T = T + 0.3; host("wald", { { 5, 51.5, 50.5, "", 599 } })
look(0.05)
check(gone(s2) and not gone(s2b), "two close bodies paired by the host ids their death lines gave (598, 599; their own 9002, 9003): the host's 598 goes, 9002 is taken out at once, 9003 stays")
-- 3. by a clear place (an old host line without ids)
clear()
local s3 = body(wald, 5, 10, 10, "")
host("wald", { { 5, 10.4, 10.1, "" } })
look(0); look(1.0)
T = T + 0.3; host("wald", {})
look(0.05)
check(gone(s3), "a nameless body paired by a clear place: taken out at once when the host's goes")
-- 4. two nameless bodies 2 m apart, no ids: no pair by place; the host's count of soldiers here fell from 2 to 1
clear()
local s4a, s4b = body(wald, 5, 0, 0, ""), body(wald, 5, 2, 0, "")
host("wald", { { 5, 0.5, 0, "" }, { 5, 1.5, 0, "" } })
look(0); look(1.0)
T = T + 0.3; host("wald", { { 5, 1.5, 0, "" } })
look(0.05)
check(ngone({ s4a, s4b }) == 1, "two nameless bodies too close to pair: the host's count fell by one, one is taken out at once (" .. ngone({ s4a, s4b }) .. ")")
look(1.0); look(1.0); look(1.5)
check(ngone({ s4a, s4b }) == 1, "... and the other stays (the host still has one)")
-- 5. an extra the host never had (its count did not fall): still the 3 s rule
clear()
local s5 = body(wald, 5, 300, 300, "")
host("wald", {})
look(0); look(1.0)
local early5 = gone(s5)
look(1.0); look(1.2)
check(not early5 and gone(s5), "an extra the host never had: kept for its first 3 s, then taken out (as before)")
-- 6. a named villager whose name is not unique (two Hans on both copies): the host loses one, one goes at once
clear()
local h1, h2 = body(sel, 0, 20, 20, "Hans"), body(sel, 0, 60, 20, "Hans")
host("sel", { { 0, 20, 20, "Hans" }, { 0, 60, 20, "Hans" } }); host("wald", {})
look(0); look(1.0)
T = T + 0.3; host("sel", { { 0, 60, 20, "Hans" } })
look(0.05)
check(ngone({ h1, h2 }) == 1, "two bodies named Hans, the host loses one: one is taken out at once (" .. ngone({ h1, h2 }) .. ")")
-- 7. a named villager, unique (the rule of before): at once
clear()
local v7 = body(sel, 1, 30, 30, "Fela")
host("sel", { { 1, 30, 30, "Fela" } })
look(0); look(1.0)
T = T + 0.3; host("sel", {})
look(0.05)
check(gone(v7), "a named villager (unique): taken out at once when the host's goes")
-- 8. an animal (an ox, named)
clear()
local o8 = body(sel, 12, 40, 30, "Jorg")
host("sel", { { 12, 40, 30, "Jorg" } })
look(0); look(1.0)
T = T + 0.3; host("sel", {})
look(0.05)
check(gone(o8), "an ox's body: taken out at once when the host's goes")
-- 9. five soldiers at once (the old cap: more than 3 surplus bodies of no name were never taken)
clear()
local five, hl = {}, {}
for i = 1, 5 do five[i] = body(wald, 5, 100 + i * 10, 0, "", 800 + i); hl[i] = { 5, 100 + i * 10, 0, "", 800 + i } end
host("wald", hl)
look(0); look(1.0)
T = T + 0.3; host("wald", {})
look(0.05); look(0.3)
check(ngone(five) == 5, "five soldiers' bodies the host took away together: all five taken out at once (" .. ngone(five) .. ")")
-- 10. a body kept for the host's unpaired one in another region (a fight across a border) goes when that one goes
clear()
local s10 = body(sel, 5, 100, 0, "", 777)
host("sel", {}); host("wald", { { 5, 300, 0, "", 777 } })
look(0); look(1.0); look(3.5)
local kept10 = not gone(s10)
T = T + 0.3; host("wald", {})
look(0.05)
check(kept10 and gone(s10), "a body kept for the host's one in another region: kept while that one lies, taken out at once when it goes")
-- 11. a death of the host that still waits here does not hold it
clear()
local s11 = body(wald, 5, 805, 170, "", 711)
host("wald", { { 5, 805, 170, "", 711 } })
look(0); look(1.0)
E.pdQ = { ["wald|x"] = { t = T, tok = "1.Wolf", rk = "wald", role = 0 } }
T = T + 0.3; host("wald", {})
look(0.05)
check(gone(s11), "a host's death still waiting here: the gone body is taken out all the same")
E.pdQ = {}
-- 12. the switch off: as before (the 3 s rule)
clear(); E.on.corpseGone = false
local s12 = body(wald, 5, 805, 170, "", 721)
host("wald", { { 5, 805, 170, "", 721 } })
look(0); look(1.0)
T = T + 0.3; host("wald", {})
look(0.05)
local early12 = gone(s12)
look(1.0); look(1.0); look(1.5)
check(not early12 and gone(s12), "Coop.events.on.corpseGone = false: the rule of before (kept for 3 s)")
E.on.corpseGone = true

-- 13. the host: its lists are looked at in the tick a corpse list or the unit list changed
check(type(hostCorpsesQuick) == "function", "hostCorpsesQuick found")
if hostCorpsesQuick then
  clear(); S.role = "host"; E.sentC = {}; E.tKeyC = T; E.tCorpse = T
  local hb = body(wald, 5, 805, 170, "", 731)
  local hb2 = body(wald, 5, 900, 170, "", 732)
  hostCorpsesQuick(S, T)                                      -- the first look takes the lists in
  sent = {}
  T = T + 0.1; hostCorpsesQuick(S, T)
  local quiet = #sent
  -- the host's game takes a body away (its age or its burial): off the corpse list and the unit list
  for i = #wald.corpses, 1, -1 do if wald.corpses[i] == hb then table.remove(wald.corpses, i) end end
  for i = #S.eng.unitArr, 1, -1 do if S.eng.unitArr[i] == hb then table.remove(S.eng.unitArr, i) end end
  T = T + 0.1; hostCorpsesQuick(S, T)
  local line
  for _, l in ipairs(sent) do if l:match("^E PC wald 1 ") then line = l end end
  check(quiet == 0 and line ~= nil, "the host: nothing sent while nothing changed; the list of wald with one body sent in the tick the other left (" .. tostring(line) .. ")")
  S.role = "friend"
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
return fail == 0
