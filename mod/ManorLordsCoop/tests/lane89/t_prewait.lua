-- Desk test (lane 89, round 16, item 1: l89ah day 293, the session's first day: the host's first sample at 2 ms a tick
-- took 4.4 s over its building group, its previews came all along; the friend gave up 2.6 s after its first wait, 42 ms
-- after the host wrote its building mark, and read its buildings without it): THE HOST'S SAMPLE STILL RUNS. coop_world.lua
-- preHold: the limit counts from the host's last line of that day's sample (W PRE or W PREEND), capped at
-- cfg.preWaitCap (6 s) from the first wait; switch Coop.world.cfg.preWaitRun. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_prewait.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is t_preorder.lua's)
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
local wideStep = assert(upvalue(mod.tick, "wideStep"), "wideStep not found")
local wideTick = assert(upvalue(mod.tick, "wideTick"), "wideTick not found")
local wideStart = assert(upvalue(mod.tick, "wideStart"), "wideStart not found")
local Check = assert(upvalue(mod.tick, "Check"), "Check not found")
check(type(Check.groupEnd) == "function" and type(Check.previewFlush) == "function", "0. Check.groupEnd and Check.previewFlush found")
-- the building and family reads: a stand-in names the row and notes it, as the module's own reads end (Check.note);
-- a building's bl row is its b.val (the friend's and the host's differ where the test says so)
assert(setup(wideStep, "wideBuilding", function(P, b, only, place)
  local k = b.key; P.bl[k] = b.val or "P|1|1|0|0"; P.bs[k] = "0|0|0|0|0"; Check.note(P, "building", k)
end), "wideBuilding not an upvalue of wideStep")
assert(setup(wideStep, "wideFamily", function(P, k, F, i)
  local key = k .. ":F" .. F.id; P.fa[key] = "1|0"; Check.note(P, "family", key)
end), "wideFamily not an upvalue of wideStep")

local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local function world(role, n)
  local lord = obj({})
  local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = { { id = 1 }, { id = 2 } }, corpses = {}, residents = {} })
  local S = { role = role, worlds = n, stats = {}, p1 = lord,
    eng = obj({ regions = { region }, buildingArr = {}, unitArr = {}, TemporalComponent = obj({}) }) }
  for i = 1, 6 do S.eng.buildingArr[i] = obj({ key = "89@" .. (8990 + i) .. ",-8138", type = 89, ownerPawn = lord }) end
  assert(W.prepare(S)); W.S = S
  return S
end
local function lines(pat) local n = 0; for _, l in ipairs(sent) do if l:find(pat, 1, true) then n = n + 1 end end; return n end
local function idx(pat) for i, l in ipairs(sent) do if l:find(pat, 1, true) then return i end end end
local function lastIdx(pat) local r; for i, l in ipairs(sent) do if l:find(pat, 1, true) then r = i end end; return r end

local function recv(S, ...) Check.receive(S, "host", { "", tostring(t), "W", ... }) end
-- the friend's sample of day 361: the world and region marks at once; the host's previews of that day every 0.5 s until
-- preUntil s; the building mark (and the later ones) at markAt s (nil: never)
local function run(n, markAt, preUntil)
  local F = world("friend", n)
  sent = {}; rows = {}
  recv(F, "PREEND", "359", "units", tostring(t))           -- an earlier day's mark: the host sends marks
  local tags = {}
  wideStart(F, "361", 361, function(smp) tags[#tags + 1] = smp.tag end)
  local st = W.wd.run
  recv(F, "PREEND", "361", "world", tostring(t)); recv(F, "PREEND", "361", "region", tostring(t))
  local r = { t0 = t }
  local nextPre = t + 0.5
  for _ = 1, 160 do
    if not W.wd.run then break end
    if preUntil and t >= nextPre - 1e-9 and t - r.t0 <= preUntil + 1e-9 then recv(F, "PRE", "361", tostring(t - 0.05), "bl~89@9999,-8138=P|1|1|0|0"); nextPre = nextPre + 0.5 end
    if markAt and not r.marked and t - r.t0 >= markAt - 1e-9 then
      r.marked = t; recv(F, "PREEND", "361", "building", tostring(t)); recv(F, "PREEND", "361", "family", tostring(t)); recv(F, "PREEND", "361", "units", tostring(t))
    end
    if not r.readB and ((st.phase == 4 and st.i > 0) or st.phase == 3 or st.phase == 5) then r.readB = t end
    Check.tick(F); wideTick(F); t = t + 0.1
  end
  r.done = tags[1] == "361"; r.F = F; r.st = st
  r.out = (F.stats.w_preWaitOut or 0); r.kept = (F.stats.w_preWaitRun or 0)
  for _, l in ipairs(rows) do if l:find("waited for the host's previews", 1, true) then r.waitLine = l end; if l:find("read on", 1, true) and not l:find("waited for", 1, true) then r.outLine = l end end
  return r
end
-- (off by default since l89ai: the cases below switch it on; the control is the default)
W.cfg.preWaitRun = true
-- 1. THE l89ah SHAPE: previews for 4 s, the building mark at 4.4 s
local a = run(21, 4.4, 4.0)
check(a.done and a.out == 0 and a.readB ~= nil and a.readB >= a.marked - 1e-9, "1. the host's sample still ran (previews for 4 s): the buildings read after its mark at +4.4 s (read at +" .. string.format("%.1f", (a.readB or 0) - a.t0) .. " s), no give-up")
check(a.kept == 1 and a.waitLine ~= nil and a.waitLine:find("past the first limit", 1, true) ~= nil, "1. ... the wait went past 2.5 s on the host's lines, logged: " .. tostring(a.waitLine))

W.cfg.preWaitRun = nil
local b = run(22, 4.4, 4.0)
W.cfg.preWaitRun = true
check(b.done and b.out == 1 and b.readB ~= nil and b.readB < b.t0 + 4.4 - 1e-9, "1. the default (off since l89ai, as round 15): read on 2.5 s after the first wait, before the mark (read at +" .. string.format("%.1f", (b.readB or 0) - b.t0) .. " s, mark +4.4)")
-- 2. THE HOST SILENT after its region mark (a sample left out, a lost line): read on 2.5 s after the last line
local c = run(23, nil, nil)
check(c.done and c.out == 1 and c.readB ~= nil and c.readB - c.t0 >= 2.5 - 1e-9 and c.readB - c.t0 <= 2.8, "2. no line after the region mark: read on after 2.5 s (+" .. string.format("%.1f", (c.readB or 0) - c.t0) .. " s), " .. tostring(c.outLine))
-- 3. previews that never end, no mark: read on at the cap (6 s from the first wait)
local d = run(24, nil, 20.0)
check(d.done and d.out == 1 and d.readB ~= nil and d.readB - d.t0 >= 6.0 - 1e-9 and d.readB - d.t0 <= 6.3 and d.outLine ~= nil and d.outLine:find("did not end within", 1, true) ~= nil, "3. previews without end: read on at the cap, +" .. string.format("%.1f", (d.readB or 0) - d.t0) .. " s (" .. tostring(d.outLine) .. ")")
-- 4. the usual day: the building mark at 0.8 s: read at once after it, nothing kept past the limit
local e = run(25, 0.8, 0.5)
check(e.done and e.out == 0 and e.kept == 0 and e.readB ~= nil and e.readB - e.marked < 0.25, "4. the usual day (mark at +0.8 s): read right after it, no extension (+" .. string.format("%.1f", (e.readB or 0) - e.t0) .. " s)")
W.cfg.preWaitRun = nil
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
