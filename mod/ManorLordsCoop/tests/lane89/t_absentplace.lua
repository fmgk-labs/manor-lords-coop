-- Desk test (lane 89, round 10, item 2: lane 82's l82k1): A BUILDING NAME A SAMPLE LACKS IS DATED WHERE ITS ABSENCE
-- WAS SEEN (coop_world.lua placeTime, rowTime, Check.absent; switch Coop.world.cfg.absentAtPlace). l82k1 day 322: the
-- rival's 30@9240,7840 became 97@9240,7840 on the host at 203.147; the friend's sample read the place as 30@ at
-- 204.217 and ended at 207.117; the new name's "absent" was dated 207.117 (3.97 s after the host's change: stale).
-- Dated at 204.217 it is 1.07 s after it; a friend really late (its read 3.35 s after) still fails. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_absentplace.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 64's t_scanredo.lua / t_widelate.lua: the module loaded as a friend; the verdict is the
-- module's own 3 s check, W.fpFinish, on the watch Check.absent opened)
local t, rows, mod = 100.0, {}, nil
os.clock = function() return t end
math.type = math.type or function(n) return n == math.floor(n) and "integer" or "float" end
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(_, m) mod = m end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, btype = function(b) return b.type end,
    log = function(fmt, ...) rows[#rows + 1] = string.format(fmt, ...) end, send = function() end }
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
local Check = assert(upvalue(mod.tick, "Check") or upvalue(mod.onMessage, "Check"), "Check not found")
local rowTime = assert(upvalue(Check.section, "rowTime"), "rowTime not found")
local finish = assert(W.fpFinish, "W.fpFinish not found")
local nextAddr = 0x40000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local lord = obj({})
local region = obj({ ownerPawn = lord, regionUniqueTag = { ToString = function() return "hof" end }, workerFamilies = {}, corpses = {}, residents = {} })
local S = { role = "friend", worlds = 1, stats = {}, p1 = lord,
  eng = obj({ regions = { region }, buildingArr = {}, unitArr = {}, TemporalComponent = obj({}) }) }
assert(W.prepare(S))
W.S = S

local NEW, OLD = "97@9240,7840", "30@9240,7840"
local HOSTCHANGE = 203.147
local function sample(readAt, finishAt)
  return { tag = "322", day = 322, sec = {}, finish = finishAt,
    times = { ["building/" .. OLD] = readAt, ["building/86@8982,-8598"] = readAt - 1.0, ["building/18@9000,7000"] = readAt + 0.5 } }
end
print("[the row's time]")
local s1 = sample(204.217, 207.117)
check(math.abs(rowTime(s1, "bl", NEW) - 204.217) < 1e-9, "1. the new name, absent: dated when the sample read the same place as " .. OLD .. " (204.217), not at its end")
check(math.abs(rowTime(s1, "bl", OLD) - 204.217) < 1e-9, "2. the old name, read: its own read time")
check(math.abs(rowTime(s1, "bl", "55@1000,2000") - 207.117) < 1e-9, "3. a name with nothing at its place: the sample's end, as before")
check(math.abs(rowTime(s1, "bl", "97@9241,7839") - 204.217) < 1e-9 and math.abs(rowTime(s1, "bl", "97@9242,7840") - 207.117) < 1e-9, "4. the place within 1 unit of the key (1 off: the same place; 2 off: another)")
check(math.abs(rowTime(s1, "an", NEW) - 204.217) < 1e-9 and math.abs(rowTime(s1, "bd", NEW) - 204.217) < 1e-9, "5. every building section (an, bd) the same")
check(math.abs(rowTime(s1, "li", "hof") - 207.117) < 1e-9, "6. a region row: the sample's end, as before")
W.cfg.absentAtPlace = false
local s2 = sample(204.217, 207.117)
check(math.abs(rowTime(s2, "bl", NEW) - 207.117) < 1e-9, "7. Coop.world.cfg.absentAtPlace = false: the sample's end, as before")
W.cfg.absentAtPlace = nil

-- Check.absent opens the watch with this copy's "absent" at that time; the module's own 3 s check then judges it
-- against the host's dated reads (host: absent until HOSTCHANGE, the new name's row after; this copy's own reads of
-- the new name after the row's time, as the timing proof fills them: present from 204.438)
local function verdict(readAt, finishAt, off)
  if off then W.cfg.absentAtPlace = false else W.cfg.absentAtPlace = nil end
  local D = W.wd; D.watches = {}; D.batches = {}; D.early = {}; D.host = { ["322"] = { sec = {} } }
  for _, spec in ipairs(upvalue(Check.absent, "WIDE")) do D.host["322"].sec[spec[1]] = {} end
  D.host["322"].sec.bl[NEW] = "A2|0|1|0|0"
  local smp = sample(readAt, finishAt)
  Check.absent(smp)
  local w = D.watches["bl~" .. NEW .. "~*"]
  if not w then return nil, "no watch" end
  local at = rowTime(smp, "bl", NEW)
  local fr = w.friend[1] and w.friend[1].t
  for x = 200.0, 212.0, 0.25 do                                  -- the host's dated reads
    local v = x < HOSTCHANGE and "absent" or "A2|0|1|0|0"
    w.host[#w.host + 1] = { t = x, v = v }; if not w.seen[v] or x < w.seen[v] then w.seen[v] = x end
  end
  for x = 204.438, 212.0, 0.25 do if x > at then w.friend[#w.friend + 1] = { t = x, v = "A2|0|1|0|0" } end end   -- proofFill
  rows = {}
  finish({ tag = "322", s = "bl", items = { { w = w, at = at, initial = "absent", hostInitial = "A2|0|1|0|0" } } })
  W.cfg.absentAtPlace = nil
  local line; for _, r in ipairs(rows) do if r:find("settle-field 322 bl " .. NEW, 1, true) then line = r end end
  return line, at, fr
end
print("[the verdict, the module's own 3 s check]")
local l1, at1, fr1 = verdict(204.217, 207.117, false)
check(l1 and math.abs(at1 - 204.217) < 1e-9 and fr1 and math.abs(fr1 - 204.217) < 1e-9, "8. l82k1's case: the watch's own \"absent\" dated 204.217 (at " .. tostring(at1) .. ", friend " .. tostring(fr1) .. ")")
check(l1 and l1:find("stale=0", 1, true) and l1:find("past=0", 1, true) and l1:find("foreign=0", 1, true), "8. ... and judged clean (the host had \"absent\" 1.07 s before): " .. tostring(l1 and l1:match("firstMatch=%S+ past=%d foreign=%d stale=%d unverified=%d")))
local l2, at2 = verdict(204.217, 207.117, true)
check(l2 and math.abs(at2 - 207.117) < 1e-9 and l2:find("stale=1", 1, true), "9. switched off: dated at the sample's end and stale, as l82k1 was: " .. tostring(l2 and l2:match("firstMatch=%S+ past=%d foreign=%d stale=%d unverified=%d")))
local l3, at3 = verdict(206.5, 207.4, false)
check(l3 and math.abs(at3 - 206.5) < 1e-9 and l3:find("stale=1", 1, true), "10. a copy really late (its read of the old name 3.35 s after the host's change): still a fault: " .. tostring(l3 and l3:match("firstMatch=%S+ past=%d foreign=%d stale=%d unverified=%d")))
local l4, at4 = verdict(205.9, 207.117, false)
check(l4 and math.abs(at4 - 205.9) < 1e-9 and l4:find("stale=0", 1, true), "11. read 2.75 s after the host's change (inside the 3 s): clean: " .. tostring(l4 and l4:match("firstMatch=%S+ past=%d foreign=%d stale=%d unverified=%d")))
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
