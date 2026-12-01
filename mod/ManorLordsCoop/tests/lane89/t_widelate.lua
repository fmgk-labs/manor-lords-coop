-- Desk test (lane 89, round 9): NEVER A DAY LEFT OUT (coop_world.lua wideStart; switch Coop.world.cfg.wideLateFinish).
-- A day's sample still being taken at the next day change is finished in that tick and the new one starts (l89t day
-- 327: frames of 0.27-0.47 s one after another cut the ticks of the day; the sample of day 327 was left out). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_widelate.lua mod/ManorLordsCoop/Scripts/coop_world.lua
-- (the harness is lane 64's t_scanredo.lua: the module loaded as a friend with one region and stand-in reads)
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

local wideStart = assert(upvalue(mod.tick, "wideStart") or upvalue(mod.onMessage, "wideStart"), "wideStart not found")
W.wd = W.wd or {}
local D = W.wd; D.posts = D.posts or {}; D.mine = D.mine or {}
local list = {}; for i = 1, 6 do list[i] = building(8981 + i) end
S.eng.buildingArr = list
local done = {}
local function cb(smp) done[#done + 1] = smp.tag end
local function has(pat) for _, r in ipairs(rows) do if r:find(pat, 1, true) then return true end end; return false end
-- day 326 starts; two steps only (the day's ticks cut short)
check(wideStart(S, "326", 326, cb) == true and D.run and D.run.tag == "326", "1. the sample of day 326 starts")
wideStep(S, D.run); wideStep(S, D.run)
check(#done == 0, "1. after two steps it is not done yet")
-- day 327 comes while 326 is still being taken
rows = {}
local r327 = wideStart(S, "327", 327, cb)
check(r327 == true and done[1] == "326" and D.run and D.run.tag == "327", "2. day 327: the sample 326 finished at once (done: " .. table.concat(done, ",") .. "), 327 started")
check((S.stats.w_wideLate or 0) == 1 and (S.stats.w_wideSkip or 0) == 0 and not has("left out") and has("finished now in one tick"), "2. counted late (w_wideLate " .. tostring(S.stats.w_wideLate) .. "), none left out")
check(W.wide():find("late=1", 1, true) ~= nil, "2. W.wide() says late=1")
-- switched off: as before (left out)
W.cfg.wideLateFinish = false; rows = {}
local r328 = wideStart(S, "328", 328, cb)
check(r328 == false and (S.stats.w_wideSkip or 0) == 1 and has("left out") and D.run.tag == "327" and #done == 1, "3. Coop.world.cfg.wideLateFinish = false: 328 left out, 327 runs on (as before)")
W.cfg.wideLateFinish = nil
-- the running one ends by itself: the next day starts with nothing to finish
for _ = 1, 400 do if not D.run then break end; local st = D.run; local w = wideStep(S, st); if w == nil then D.run = nil end end
rows = {}
check(wideStart(S, "329", 329, cb) == true and (S.stats.w_wideLate or 0) == 1 and not has("finished now"), "4. no sample running: 329 starts, nothing finished late")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
