-- Desk test (lane 64, the lead's list of 2026-11-20 night, item 1): a nameless body pairs by place with the host's and
-- takes the host's age; the "elsewhere" rule asks for a nameless host body near it.
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_corpse_age.lua mod/ManorLordsCoop/Scripts
-- l64pin21: a fight's soldiers have no names, so the corpse rule gave no body of theirs the host's age (it did so only for
-- a name unique on both copies), and each copy's own age count took them away on its own day (wald 2 / 0 on day 406,
-- gold 5 / 0 on day 437). Checked: a nameless body within a few metres of the host's of its role takes the host's age
-- (a difference of more than one at once, of one after 3 s, as for a named body); two such pairs each take their own;
-- a host body 20 m away pairs with none; of two bodies here for one of the host's, the one far from it goes, the near
-- one stays; a nameless body one region over is kept only when the host's unpaired one lies near it; the switch off.
local scripts = assert(ARG1)
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local T = 1000.0
os.clock = function() return T end
local logs = {}
local nextA = 0x20000
local function obj(o) nextA = nextA + 16; local a = nextA; o.GetAddress = function() return a end; o.IsValid = function() return not o.gone end; return o end
local function valid(o) return type(o) == "table" and o.GetAddress ~= nil and o:IsValid() end
local M
Coop = { api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end },
  s = { role = "friend", worlds = 1 }, register = function(_, m) M = m end,
  facts = { dayRule = function(since, id, d, clock, paused)      -- the facts module's rule (coop_facts.lua F.dayRule)
    if d == 0 then since[id] = nil; return false end
    if paused or math.abs(d) > 1 then since[id] = nil; return true end
    local s = since[id]; if not s then since[id] = clock; return false end
    if clock - s >= 3.0 then since[id] = nil; return true end
    return false end } }
dofile(scripts .. "/coop_x_events.lua")
local E = Coop.events
E.corpseDaysReady = true                                          -- (the body age property: registered in a game)
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendCorpses
for _, f in pairs(M) do if type(f) == "function" and not friendCorpses then friendCorpses = upvalue(f, "friendCorpses") end end
check(type(friendCorpses) == "function", "friendCorpses found")

local function region(tag) local r = obj({ corpses = {} }); r.regionUniqueTag = { ToString = function() return tag end }; return r end
local sel, wald = region("sel"), region("wald")
local destroyed = {}
local S = { role = "friend", worlds = 1, worldT = 0, stats = {}, eng = obj({ regions = { sel, wald }, unitArr = {} }) }
function S.eng:getDaysTotal() return 400 end
function S.eng:destroyUnit(u)
  destroyed[#destroyed + 1] = u
  for _, r in ipairs({ sel, wald }) do for i = #r.corpses, 1, -1 do if r.corpses[i] == u then table.remove(r.corpses, i) end end end
  u.gone = true
end
local function body(reg, role, x, y, days, id)                   -- a nameless body: x, y in metres; its unit id
  local u = obj({ dead = true, assignedUnitRole = role, DisplayName = { ToString = function() return "" end }, realPos = { X = x * 100, Y = y * 100, Z = 0 }, MLCoopCorpseDays = days, UniqueID = id })
  reg.corpses[#reg.corpses + 1] = u
  return u
end
local function host(tag, list)                                    -- the host's list of a region: { role, x m, y m, days }
  local l = {}
  for _, b in ipairs(list) do l[#l + 1] = { role = b[1], n = "", x = b[2] * 100, y = b[3] * 100, days = b[4], id = b[5] } end
  E.hostC[tag] = { t = T - 1, n = #l, whole = true, list = l, day = 400 }
end
local function clear() for _, r in ipairs({ sel, wald }) do for i = #r.corpses, 1, -1 do r.corpses[i] = nil end end; destroyed = {}; E.cState = {}; E.stats = {} end
E.hostC = {}; E.cState = {}; E.pdQ = {}; E.stats = {}
E.on.vdeaths = false
local function look(dt) T = T + (dt or 0); friendCorpses(S, T) end
local function gone(u) for _, d in ipairs(destroyed) do if d == u then return true end end; return false end

-- 1. a nameless body 0.4 m from the host's of its role: the host's age (2 days apart: at once)
clear()
local a1 = body(wald, 5, -278.4, 47.3, 1)
host("wald", { { 5, -278.5, 47.6, 3 } }); host("sel", {})
look(0)
check(a1.MLCoopCorpseDays == 3 and (E.stats.c_ageSetPlace or 0) == 1, "a nameless body by the host's: its age 1 becomes the host's 3 at once (" .. tostring(a1.MLCoopCorpseDays) .. ")")
-- 2. one day apart: after 3 s (this copy's own day step may be about to come)
clear()
local a2 = body(wald, 5, -278.4, 47.3, 2)
host("wald", { { 5, -278.0, 47.3, 3 } })
look(0); local early = a2.MLCoopCorpseDays
look(3.1)
check(early == 2 and a2.MLCoopCorpseDays == 3, "one day apart: unchanged at first, the host's after 3 s (" .. tostring(early) .. " then " .. tostring(a2.MLCoopCorpseDays) .. ")")
-- 3. (after l64d10) two bodies 2 m apart, the host's two each 1.8 m from both: by place they could pair crosswise and
--    swap their ages; with the host's ids (the friend's own ids of a squad from the save are the same) each takes its own
clear()
local b1, b2 = body(wald, 5, -187.3, 163.5, 5, 423), body(wald, 5, -184.4, 165.4, 6, 414)
host("wald", { { 5, -185.6, 164.0, 6, 423 }, { 5, -186.4, 165.0, 5, 414 } })
look(0); look(3.5)                                -- (one day apart: the day rule waits 3 s)
check(b1.MLCoopCorpseDays == 6 and b2.MLCoopCorpseDays == 5, "two close bodies with the host's ids: each takes its own id's age, no swap (" .. tostring(b1.MLCoopCorpseDays) .. ", " .. tostring(b2.MLCoopCorpseDays) .. ")")
-- 3b. the same without ids (an old host): the nearest is not clearly the nearest: no age written
clear()
local c3, c4 = body(wald, 5, -187.3, 163.5, 5), body(wald, 5, -184.4, 165.4, 6)
host("wald", { { 5, -185.6, 164.0, 6 }, { 5, -186.4, 165.0, 5 } })
look(0); look(3.5)
check(c3.MLCoopCorpseDays == 5 and c4.MLCoopCorpseDays == 6 and (E.stats.c_ageSetPlace or 0) == 0, "the same without ids: no pair by place (two within 3 m): the ages stay (l64d10's swap)")
-- 3c. a man of a squad made here for the host: his body's own id is another, the death line's host id is kept by address
clear()
local d5 = body(wald, 5, 50, 50, 2, 9001)
Coop.bodyHostId = { [d5.GetAddress()] = 598 }
host("wald", { { 5, 50.5, 51, 3, 598 }, { 5, 51, 50.2, 7, 599 } })
look(0); look(3.5)
check(d5.MLCoopCorpseDays == 3, "a body whose host id the death line gave (598, its own 9001): the host's 598's age (" .. tostring(d5.MLCoopCorpseDays) .. ")")
Coop.bodyHostId = nil
-- 4. the host's body 20 m away: no pair, no age written
clear()
local c1 = body(wald, 5, 0, 0, 1)
host("wald", { { 5, 20, 0, 5 } })
look(0)
check(c1.MLCoopCorpseDays == 1 and (E.stats.c_ageSetPlace or 0) == 0, "a host body 20 m away pairs with none: the age stays")
-- 5. another role at the same place: no pair
clear()
local d1 = body(wald, 5, 0, 0, 1)
host("wald", { { 10, 0, 0, 5 } })
look(0)
check(d1.MLCoopCorpseDays == 1, "a host body of another role at that place: no pair")
-- 6. two here for one of the host's: the one far from it goes, the near one stays
clear()
local near, far = body(wald, 5, 0, 0, 2), body(wald, 5, 40, 0, 2)
host("wald", { { 5, 0.5, 0, 2 } }); host("sel", {})
look(0); look(3.5)
check(gone(far) and not gone(near), "two here, one on the host: the one 40 m from it is taken out, the one beside it stays")
-- 7. one region over, the host's unpaired body near it: kept; far from it: not kept
clear()
local over1 = body(sel, 5, 100, 0, 2)
host("sel", {}); host("wald", { { 5, 103, 0, 2 } })
look(0); look(3.5); look(3.5)
check(not gone(over1) and (E.stats.c_elsewhere or 0) >= 1, "a nameless body in sel, the host's unpaired one 3 m away in wald: kept")
clear()
local over2 = body(sel, 5, 100, 0, 2)
host("sel", {}); host("wald", { { 5, 300, 0, 2 } })
look(0); look(3.5)
check(gone(over2), "a nameless body in sel, the host's unpaired one 200 m away in wald: not the same person, taken out")
clear()
local over3 = body(sel, 5, 100, 0, 2, 777)
host("sel", {}); host("wald", { { 5, 300, 0, 2, 777 } })
look(0); look(3.5); look(3.5)
check(not gone(over3), "a nameless body in sel whose id the host has unpaired in wald (200 m away): kept, by id")
-- 8. the switch off: no age written
clear(); E.on.corpseAgePlace = false
local e1 = body(wald, 5, 0, 0, 1)
host("wald", { { 5, 0.2, 0, 4 } })
look(0)
check(e1.MLCoopCorpseDays == 1, "Coop.events.on.corpseAgePlace = false: no age written")
E.on.corpseAgePlace = true
-- 9. the host's line with the bodies' ids, and one of before without them
M.onMessage(S, "host", "E", { "1", "0", "E", "PC", "wald", "2", "1", "~5~100~200;~5~300~400", "400", "3,4", "i:413,414" }, "")
local Hw = E.hostC.wald
check(Hw and Hw.whole and Hw.list[1].id == 413 and Hw.list[2].id == 414 and Hw.list[2].days == 4, "the host's line: its bodies' ids read (413, 414) with their ages")
M.onMessage(S, "host", "E", { "1", "0", "E", "PC", "sel", "1", "1", "~5~100~200", "400", "3" }, "")
check(E.hostC.sel and E.hostC.sel.whole and E.hostC.sel.list[1].id == nil and E.hostC.sel.list[1].days == 3, "a line of before (no ids): read as before")
M.onMessage(S, "host", "E", { "1", "0", "E", "PC", "nus", "1", "1", "~5~100~200", "i:55" }, "")
check(E.hostC.nus and E.hostC.nus.list[1].id == 55 and E.hostC.nus.day == nil, "ids with no ages: the ids read, no age")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
return fail == 0
