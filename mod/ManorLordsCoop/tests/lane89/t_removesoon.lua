-- Desk test (lane 89, task 89 item 5): a rival's building gone on the host is removed on a friend RIVAL_AFTER (0.3 s)
-- after this copy first saw the difference, not at its next look a second later (coop_x_people.lua want, removeSoon).
-- Run from the repository root (the harness is lane 76's t_stalls.lua's):
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_removesoon.lua mod/ManorLordsCoop/Scripts/coop_x_people.lua
-- The case of l89a day 368: the rival's 42@10000,6520, gone on the host by an upgrade, removed here 1.8 s after the
-- difference was seen. Checked: the first sight of a removal puts this copy's next look 0.3 s ahead; a make does not;
-- the switch off (Coop.people.on.removeSoon = false): the look at its own turn, as before.
local module
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
_G.Coop = {
  people = { on = { grow = false, families = false, members = false } },
  register = function(_, m) module = m end,
  api = { valid = function(o) return o ~= nil and o.alive == true end, un = function(o) return o end, log = function() end, send = function() end },
  events = { hostO = { zwei = "A2" } },
}
assert(loadfile(ARG1))()
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local friendRival = assert(upvalue(module.tick, "friendRival"), "friendRival not found")
local P = Coop.people
local region = { alive = true, regionUniqueTag = { ToString = function() return "zwei" end } }
local function e(t, pos, fn) return { key = t .. "@" .. pos, pos = pos, t = t, fn = fn or 1, u = {}, us = "", b = { alive = true, Region = region } } end
local function jobs() local t = {}; for _, j in ipairs(P.jobs) do t[#t + 1] = j.kind .. " " .. j.key end; table.sort(t); return table.concat(t, ", ") end
local function reset() P.jobs = {}; P.queued = {}; P.since = {}; P.tries = {}; P.said = {}; P.stallHad = {}; P.stallMiss = {}; P.stallOnly = {}
  P.on.rivalRemove = true; P.on.rivalMake = true; P.on.rivalUpgrade = true; P.on.stallBlock = false; P.on.removeSoon = nil
  P.S = { role = "friend" }; P.tRival = 0 end
-- 1. a building here the host no longer lists: the next look 0.3 s from now
reset()
P.hostB = { A2 = { list = { e(3, "9634,6919") } } }
local per = { A2 = { e(3, "9634,6919"), e(42, "10000,6520") } }
P.tRival = 368.0; friendRival(nil, 368.0, per)
check(math.abs((P.tRival or 0) - (368.0 - 1.0 + 0.3)) < 1e-9, "1. a removal first seen at 368.0: the next look at 368.3 (tRival " .. tostring(P.tRival) .. ")")
friendRival(nil, 368.3, per)
check(jobs() == "remove 42@10000,6520", "1. ... and at that look it is a job (" .. jobs() .. ")")
-- 2. a make does not move the look
reset()
P.hostB = { A2 = { list = { e(3, "9634,6919"), e(30, "10460,6660") } } }
per = { A2 = { e(3, "9634,6919") } }
P.tRival = 400.0; friendRival(nil, 400.0, per)
check(P.tRival == 400.0, "2. a building to make: the look stays at its turn (" .. tostring(P.tRival) .. ")")
-- 3. the switch off
reset(); P.on.removeSoon = false
P.hostB = { A2 = { list = { e(3, "9634,6919") } } }
per = { A2 = { e(3, "9634,6919"), e(42, "10000,6520") } }
P.tRival = 500.0; friendRival(nil, 500.0, per)
check(P.tRival == 500.0, "3. Coop.people.on.removeSoon = false: the look at its own turn (" .. tostring(P.tRival) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
