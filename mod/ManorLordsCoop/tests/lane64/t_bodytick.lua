-- Desk test (lane 64, task 64f, item 1): THE DEATHS OF ONE HOST FRAME GO OUT IN ITS TICK (the events module's part).
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane64/t_bodytick.lua mod/ManorLordsCoop/Scripts
-- Forced l64dk1 (int34), case E: a villager and a farm animal of the town dead in one host frame; the host's bodies there
-- 1 -> 3 in one tick; its animal's line (E AD, from its body look) went at 321.38 and its villager's (E PD, from its look
-- for villagers' deaths, once a second) at 321.50; the friend showed 2 bodies, a count the host never had, for 0.22 s.
-- Checked:
--   HOST 1* the tick the core saw the bodies change (S.bodyT is this tick): the villagers' look and the body look run in
--           that tick, also when the villagers were looked at 0.3 s before and the body look 0.05 s before
--   HOST 2  another tick: as before (the villagers once a second, the body look at most ten times a second)
--   HOST 3  the switch Coop.m64bodyTick = false: as before
--   FRIEND 4* a villager's death line (E PD) is carried out when it is read (the module's villager step runs in the
--           message), as an animal's (E AD) is; the queue entry is there as before
--   FRIEND 5  not while a load holds the world (Coop.hold), not for a line older than this world (Coop.stale): the next
--           tick, as before; the switch off: the next tick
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
local staleLines = {}
Coop = { api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
    log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end },
  s = { role = "friend", worlds = 1 }, register = function(_, m) M = m end,
  stale = function(from, w) return staleLines[w] == true end }
dofile(scripts .. "/coop_x_events.lua")
local E = Coop.events
local function upvalueIn(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name then return fn, i, v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local f, j, x = upvalueIn(v, name, seen); if f then return f, j, x end end
  end
end
-- spies in the module's own places of the villagers' and the bodies' steps
local calls = {}
local function spy(name) return function(...) calls[#calls + 1] = name; return nil end end
local function replace(fn, name)
  local f, i = upvalueIn(fn, name)
  if not f then return false end
  debug.setupvalue(f, i, spy(name)); return true
end
check(replace(M.tick, "hostVillagers") and replace(M.tick, "hostCorpses") and replace(M.onMessage, "friendVillagers"),
  "the module's villager steps (host, friend) and its body look found")
for k in pairs(E.on) do E.on[k] = false end
E.on.vdeaths = true; E.on.corpses = true; E.on.corpseQuick = true

local lord = obj({})
local hof = obj({ corpses = {} }); hof.regionUniqueTag = { ToString = function() return "hof" end }
local S = { role = "host", worlds = 1, stats = {}, p1 = lord, eng = obj({ regions = { hof }, unitArr = {}, buildingArr = {}, independentBuildings = {} }) }
function S.eng:getDaysTotal() return 400 end
Coop.s = S
local function hostTick(dt) T = T + dt; calls = {}; E.tPoll = T; local ok, e = pcall(M.tick, S, T); if not ok then print("   (the tick stopped: " .. tostring(e) .. ")") end; return calls end
local function has(list, name) for _, x in ipairs(list) do if x == name then return true end end; return false end

-- HOST
hostTick(0); hostTick(1.1)                                   -- the module's first ticks: its looks have run once
hostTick(0.3)                                                -- the villagers looked at 0.3 s ago, the bodies within 0.1 s
local c1 = hostTick(0.05)
check(not has(c1, "hostVillagers"), "2  a tick 0.35 s after the villagers' look, no body change: no villagers' look (once a second, as before)")
S.bodyT = T + 0.05
local c2 = hostTick(0.05)
check(has(c2, "hostVillagers") and has(c2, "hostCorpses"), "1  the tick the bodies changed (S.bodyT): the villagers' look and the body look run in it (" .. table.concat(c2, ",") .. ")")
local c3 = hostTick(0.05)
check(not has(c3, "hostVillagers"), "2  the next tick: no villagers' look again")
Coop.m64bodyTick = false
hostTick(0.3); S.bodyT = T + 0.05
local c4 = hostTick(0.05)
check(not has(c4, "hostVillagers"), "3  the switch off: a body tick 0.35 s after the villagers' look runs no villagers' look")
Coop.m64bodyTick = nil

-- FRIEND
S.role = "friend"; E.S = nil; pcall(M.tick, S, T)
local function pd(tok)
  return { "1", tostring(T), "E", "PD", tok, "1", "30", "1", "hof", "-", "-", "100,200,0" }
end
local function read(w) calls = {}; local ok, e = pcall(M.onMessage, S, "host", "E", w, table.concat(w, " ")); if not ok then print("   (onMessage failed: " .. tostring(e) .. ")") end; return calls end
local r1 = read(pd("3.Herman"))
check(has(r1, "friendVillagers") and E.pdQ["hof|3.Herman"] ~= nil, "4  a villager's death line read: the villager step runs in the message (" .. table.concat(r1, ",") .. "), the queue entry is there")
E.pdQ = {}
Coop.hold = true
local r2 = read(pd("3.Agnes"))
Coop.hold = nil
check(not has(r2, "friendVillagers") and E.pdQ["hof|3.Agnes"] ~= nil, "5  while a load holds the world: queued only (the next tick)")
E.pdQ = {}
local w3 = pd("3.Cuntz"); staleLines[w3] = true
local r3 = read(w3)
check(not has(r3, "friendVillagers") and E.pdQ["hof|3.Cuntz"] ~= nil, "5  a line older than this world: queued only")
E.pdQ = {}
Coop.m64bodyTick = false
local r4 = read(pd("3.Alheyt"))
Coop.m64bodyTick = nil
check(not has(r4, "friendVillagers") and E.pdQ["hof|3.Alheyt"] ~= nil, "5  the switch off: queued only, as before")

print(string.format("t_bodytick: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_bodytick: " .. fail .. " failed") end
