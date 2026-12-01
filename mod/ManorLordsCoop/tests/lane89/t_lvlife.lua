-- Desk test (lane 89, round 11) of THE STAND-IN'S LIFE (coop_x_merch.lua: the put guard, the tick's put stopped at the
-- host's way's end, the near walk at his building, the fast remake; switch Coop.m89lvLife). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_lvlife.lua mod/ManorLordsCoop/Scripts/coop_x_merch.lua <an empty folder>
-- rel-0.2.9's file (git show baaa6eec:mod/ManorLordsCoop/Scripts/coop_x_merch.lua) shows the old code fail.
-- It loads the real coop.lua, coop_x_men.lua and the given coop_x_merch.lua (as lane 82's t_merch82.lua does). THE GAME
-- as the probes and the logs showed it (lanes 64 and 82): a livestock merchant lives while he has a task; a walk (type
-- 17) ends in the frame he stands within 50 cm of its end once his way is found; with no task the game takes him off its
-- livestock merchant list 0.2 s later; his way is found WAYT s after a walk is given (a straight line in 2 m steps from
-- where he stands then); he walks 7 m a second (speed 4) unless his Speed is 0.01 (held). The module's tick every 0.1 s.
local merchFile = (ARG1 or "mod/ManorLordsCoop/Scripts/coop_x_merch.lua"):gsub("\\", "/")
local dir = ARG2
if not dir then print("give the merch file and an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
local scripts = "mod/ManorLordsCoop/Scripts/"
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout)
  local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
local T = 900.0
os.clock = function() return T end

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function words(line) local w = {}; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end
local src; do local f = io.open(merchFile, "rb"); src = f and f:read("*a") or ""; if f then f:close() end end
local isNew = src:find("m89lvLife", 1, true) ~= nil
print(isNew and "(this round's file: its switch on, then off)" or "(a file without this round's change: the checks of the change)")

local C, S, men, merch, made, taken, ended, logs, nextAddr, nextId
local WAYT, WALK, ENDR, TAKET = 0.45, 700, 50, 0.2
-- the building 97 at the end of the host's way (l89v: 87824,84355); the trade point (l89v: 158322,101389)
local BX, BY = 87824, 84355
local PX, PY = 158322, 101389
local stable = { IsValid = function() return true end, GetAddress = function() return 0xB00 end, GetType = function() return 97 end, K2_GetActorLocation = function() return { X = BX, Y = BY, Z = 0 } end }
local function mk(addr, id, x, y)
  local u = { IsValid = function() return true end, GetAddress = function() return addr end, realPos = { X = x, Y = y, Z = 40 }, UniqueID = id,
              K2_SetActorLocation = function() end, assignedSquadID = { Value = 0 }, currentUnitRole = 7, Tasks = {}, Path = {}, PathPoint = 0, Speed = 15.625 }
  u.setTask = function(self, rec) self.Tasks = { rec }; self.Path = {}; self.PathPoint = 0; self.wayAt = T + WAYT end
  u.getTargetPos = function(self) local q = self.Path[self.PathPoint + 1]; if not q then error("no way") end; return { X = q.X, Y = q.Y, Z = q.Z } end
  return u
end
local function fresh(life)
  _G.Coop = nil
  dofile(scripts .. "coop.lua")
  C = _G.Coop; C.linkCut = 0
  C.patch = { fn = function() end, dir = dir, tick = function() end, send = function() end,
              status = function() return { items = { MEN = { state = "hooked" } }, text = "menstat held=0" } end }
  dofile(scripts .. "coop_x_men.lua")
  made, taken, ended, logs, nextAddr, nextId = {}, {}, {}, {}, 0x9000, 9000
  local log0 = C.api.log      -- (the module binds A.log as it loads: wrapped first)
  C.api.log = function(fmt, ...) local ok, s = pcall(string.format, fmt, ...); logs[#logs + 1] = ok and s or tostring(fmt); return log0(fmt, ...) end
  dofile(merchFile)
  men, merch = C.modules.men, C.modules.merch
  T = T + 20.0
  C.start("friend", "friend1", {})
  S = C.s
  men.onWorld(S); merch.onWorld(S)
  S.eng = { IsValid = function() return true end, freeMerchants = {}, livestockMerchants = {}, buildingArr = { stable }, unitArr = {}, spawnMerchants = false }
  function S.eng:spawnLivestockMerchant(b)
    local u = mk(nextAddr, nextId, PX, PY); nextAddr = nextAddr + 0x100; nextId = nextId + 1
    self.livestockMerchants[#self.livestockMerchants + 1] = u; self.unitArr[#self.unitArr + 1] = u
    made[#made + 1] = u
    return u
  end
  function S.eng:destroyUnit(u)
    u.IsValid = function() return false end
    for _, list in ipairs({ self.livestockMerchants, self.unitArr }) do for i = #list, 1, -1 do if list[i] == u then table.remove(list, i) end end end
  end
  S.p1 = { IsValid = function() return true end, GetAddress = function() return 1 end, Camera = { K2_GetComponentLocation = function() return { X = 9e6, Y = 9e6, Z = 0 } end },
           getClosestOwnedRegion = function() return { IsValid = function() return true end, GetAddress = function() return 0x99 end } end }
  S.sc = { IsValid = function() return true end, IsValidSquad = function() return false end, GetUnitCount = function() return 0 end }
  S.worldT = T - 60
  T = T + 3.0; men.tick(S, T)
  C.m89lvLife = life
end
-- THE GAME, one step of dt seconds
local function onList(u) for _, x in ipairs(S.eng.livestockMerchants) do if x == u then return true end end return false end
local function gameStep(dt)
  for _, u in ipairs(made) do
    if u.IsValid() and onList(u) then
      local tk = u.Tasks[1]
      if tk and u.wayAt and T >= u.wayAt - 1e-6 and #u.Path == 0 then
        local tg = tk.TargetLocation.Pos; local p = u.realPos
        local dx, dy = tg.X - p.X, tg.Y - p.Y; local d = math.sqrt(dx * dx + dy * dy); local n = math.max(1, math.ceil(d / 200))
        local path = {}; for i = 0, n do path[#path + 1] = { X = p.X + dx * i / n, Y = p.Y + dy * i / n, Z = p.Z } end
        u.Path = path; u.PathPoint = 1
      end
      if tk and #u.Path >= 2 then
        local tg = tk.TargetLocation.Pos; local p = u.realPos
        if (p.X - tg.X) ^ 2 + (p.Y - tg.Y) ^ 2 < ENDR * ENDR then u.Tasks = {}; u.Path = {}; ended[#ended + 1] = { u = u, t = T }
        elseif (u.Speed or 15.625) > 1 then
          local q = u.Path[math.min(u.PathPoint + 1, #u.Path)]; local dx, dy = q.X - p.X, q.Y - p.Y; local d = math.sqrt(dx * dx + dy * dy); local s = WALK * dt
          if d <= s then u.realPos = { X = q.X, Y = q.Y, Z = p.Z }; if u.PathPoint < #u.Path - 1 then u.PathPoint = u.PathPoint + 1 end
          else u.realPos = { X = p.X + dx / d * s, Y = p.Y + dy / d * s, Z = p.Z } end
        end
      end
      if #u.Tasks == 0 then
        u.noTaskT = u.noTaskT or T
        if T - u.noTaskT >= TAKET - 1e-6 then
          for i = #S.eng.livestockMerchants, 1, -1 do if S.eng.livestockMerchants[i] == u then table.remove(S.eng.livestockMerchants, i) end end
          taken[#taken + 1] = { u = u, t = T }
        end
      else u.noTaskT = nil end
    end
  end
end
local function fv(text) merch.onMessage(S, "host", "FV", words("9 " .. string.format("%.3f", C.api.now()) .. " FV " .. (text or "-"))) end
local zero = 0        -- the longest time (s) this copy had no livestock merchant while the host had one
local zrun = 0
local function step(n, hostHas)
  for _ = 1, n or 1 do
    T = T + 0.1; gameStep(0.1); merch.tick(S, T)
    if hostHas ~= false and #S.eng.livestockMerchants == 0 then zrun = zrun + 0.1; if zrun > zero then zero = zrun end else zrun = 0 end
  end
end
-- the host's merchant 526's entry: place, way's end, velocity, building, the animal he leads (named: his stand-in is
-- made at the first line, LV_FAST)
local function entry(x, y, tx, ty, vx, vy) return string.format("526:%d,%d,40:%d,%d,40:%d,%d:97,%d,%d:%d,%d,40,15", math.floor(x), math.floor(y), math.floor(tx), math.floor(ty), math.floor(vx), math.floor(vy), BX, BY, math.floor(x) + 100, math.floor(y)) end
local function has(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return true end end return false end
local function dist(u, x, y) return math.sqrt((u.realPos.X - x) ^ 2 + (u.realPos.Y - y) ^ 2) end
local ux, uy = BX - PX, BY - PY; do local d = math.sqrt(ux * ux + uy * uy); ux, uy = ux / d, uy / d end    -- toward the building

-- ===================================================================== 1. THE TICK'S PUT, THE HOST'S MERCHANT AT HIS WAY'S END
-- (l89v, l89o, l89u: the host's new merchant at his spawn, his way not found: his line's end is his place; its velocity
-- from the host's two looks of the spawn, 10 m/s toward his building.) The stand-in is made at the host's place with
-- the near walk (4 m toward the building) and held; his way is being found. Old: the tick puts him where the host's
-- would be moved on by that velocity: 4 m on at 0.4 s, onto his near walk's end, where the walk ends when his way comes
-- and the game takes him. Now: the put stops at the host's way's end (his place).
local function case1(life)
  fresh(life); zero, zrun = 0, 0
  local e = entry(PX, PY, PX, PY, 1000 * ux, 1000 * uy)
  fv(e); local st = made[1]
  local far = 0
  for _ = 1, 4 do step(1); if st then far = math.max(far, dist(st, PX, PY)) end end       -- (his way not found yet: the tick's puts)
  fv(e); step(5); fv(e); step(5)
  return st, far
end
local st1, far1 = case1(nil)
if isNew then
  check(st1 and far1 < 5 and st1.Speed == 0.01 and #taken == 0, string.format("1. the trade point (l89v): the host's merchant at his way's end with 10 m/s in his line: the tick's puts leave the stand-in at the host's place (at most %.0f cm off), held", far1))
  check((C.s.stats.m89lvStallClamp or 0) > 0, string.format("1. ... counted (m89lvStallClamp %d)", C.s.stats.m89lvStallClamp or 0))
  local _, far1o = case1(false)
  check(far1o > 350, string.format("1. ... Coop.m89lvLife = false: as before: put up to %.0f cm on, past the host's end, onto his near walk's end (4 m)", far1o))
else
  check(st1 and far1 < 5, string.format("1. the trade point (l89v): the host's merchant at his way's end with 10 m/s in his line: the tick's puts leave the stand-in at the host's place (at most %.0f cm off)", far1))
end

-- ===================================================================== 2. THE OFF-PUT ONTO HIS WALK'S END (l89j u607)
-- The host's merchant walked to the stable's door E and stands there (handing over) 6 s; the stand-in, behind, is held
-- 2.9 m before E (within LV_HOLD of his walk's end). Two lines with him over 2.5 m off the host's track (all at E for
-- over 3 s): put at E. Old: his walk (to E) kept: it ends, the game takes him while the host's stands. Now: the near
-- walk (back along the host's track: not into the stable), held; he stays until the host's merchant is gone.
local EX, EY = BX + 300, BY
local function case2(life)
  fresh(life); zero, zrun = 0, 0
  local x = EX + 7000
  fv(entry(x, EY, EX, EY, -700, 0)); local st = made[1]
  for _ = 1, 20 do step(5); x = math.max(EX, x - 350); fv(entry(x, EY, EX, EY, x > EX and -700 or 0, 0)) end   -- (10 s: he arrives at 5 s)
  if st and st.IsValid() then st.realPos = { X = EX + 290, Y = EY, Z = 40 } end      -- (held there: 2.9 m before his walk's end)
  step(1)
  local heldAt = st and st.Speed
  for _ = 1, 14 do step(5); fv(entry(EX, EY, EX, EY, 0, 0)) end
  local alive = st and st.IsValid() and onList(st)
  local tg = st and st.Tasks[1] and st.Tasks[1].TargetLocation and st.Tasks[1].TargetLocation.Pos
  step(5); fv("-"); step(2, false)
  return st, alive, heldAt, tg
end
local st2, alive2, held2, tg2 = case2(nil)
if isNew then
  check(alive2 and #taken == 0 and zero == 0 and #made == 1 and has("put (off the host's track") and has("the near walk instead"),
        string.format("2. the stable (l89j u607): the off-put onto his walk's end gives the near walk; never taken, never 0 here while the host's lives (made %d, taken %d, 0 here %.1f s)", #made, #taken, zero))
  check(held2 == 0.01 and tg2 and tg2.X > EX + 100, string.format("2. ... he was held 2.9 m before the end; the near walk goes away from the stable, not into it (%s)", tg2 and string.format("%.0f,%.0f", tg2.X, tg2.Y) or "-"))
  check(st2 and not st2.IsValid(), "2. ... the host's merchant gone: his stand-in taken out")
  local _, a2o = case2(false)
  check(not a2o and #taken >= 1 and zero > 0, string.format("2. ... Coop.m89lvLife = false: as before: taken by the game while the host's stands at the stable (taken %d, 0 here %.1f s)", #taken, zero))
else
  check(alive2 and #taken == 0 and zero == 0, string.format("2. the stable (l89j u607): never taken by the game, never 0 here while the host's lives (made %d, taken %d, 0 here %.1f s)", #made, #taken, zero))
end

-- ===================================================================== 3. A WALK TO THE HOST'S PLACE, THE TICK'S PUT ONTO ITS END
-- (l89v: "walks given 1": a stand-in more than 3 m from the host's end at a line with another end is given a walk to
-- it, the host's place.) The tick then puts him there while his way is found: old, his walk ends when the way comes
-- and the game takes him; now the put guard gives the near walk.
local function case3(life)
  fresh(life); zero, zrun = 0, 0
  fv(entry(PX, PY, PX, PY, 0, 0)); local st = made[1]
  step(6)                                                                    -- (his near walk's way found; held)
  if st then st.realPos = { X = PX + 450, Y = PY, Z = 40 } end              -- (4.5 m off: no put in the grace after a walk)
  local L = C.merch.lv["526"]; if L then L.giveT = T end
  fv(entry(PX + 60, PY, PX + 60, PY, 0, 0))                                 -- (another end, 0.6 m on)
  local wk = L and L.wk
  local tg = st and st.Tasks[1] and st.Tasks[1].TargetLocation and st.Tasks[1].TargetLocation.Pos
  local sp = st and st.Speed
  step(4); fv(entry(PX + 60, PY, PX + 60, PY, 0, 0)); step(5); fv(entry(PX + 60, PY, PX + 60, PY, 0, 0)); step(5)
  return st, tg, wk, sp
end
local st3, tg3, wk3, sp3 = case3(nil)
if isNew then
  check(st3 and #taken == 0 and zero == 0 and (C.s.stats.m89lvPutGuard or 0) >= 1, string.format("3. a walk to the host's place, the tick's put onto its end: the near walk; never taken (taken %d, 0 here %.1f s, guard %d)", #taken, zero, C.s.stats.m89lvPutGuard or 0))
  local d3 = tg3 and math.sqrt((tg3.X - PX - 60) ^ 2 + (tg3.Y - PY) ^ 2) or -1
  check(wk3 == "away" and sp3 == 0.01 and math.abs(d3 - 400) < 2 and has("the near walk instead"), string.format("3. ... at once (the same line): the near walk, 4 m from the host's place, held (%.0f cm, %s)", d3, tostring(wk3)))
  case3(false)
  check(#taken >= 1 and zero > 0, string.format("3. ... Coop.m89lvLife = false: as before: taken by the game (taken %d, 0 here %.1f s)", #taken, zero))
else
  check(st3 and #taken == 0 and zero == 0, string.format("3. a walk to the host's place, the tick's put onto its end: never taken (taken %d, 0 here %.1f s)", #taken, zero))
end

-- ===================================================================== 4. THE REMAKE
-- The game takes the stand-in (by hand here) while the host's lines name his merchant (who walks his long way).
-- (round 13, sitting r12k5) THE REMAKE BOUND: made again at the line that finds him gone whenever his last make is
-- 1.0 s old (LV_REGAP), with no count cap: r12k5's third take waited 2.52 s after its line (0 here for 3.08 s), and after
-- five makes none came at all. Control (Coop.m89lvBound = false): round 11's rule, made again at that line at most twice,
-- then the 2.5 s of before. (Old, Coop.m89lvLife = false: 2.5 s each time.)
local walkE = entry(PX - 5000, PY, BX, BY, 700 * ux, 700 * uy)
local function takeNow() local u = made[#made]; for i = #S.eng.livestockMerchants, 1, -1 do if S.eng.livestockMerchants[i] == u then table.remove(S.eng.livestockMerchants, i) end end end
local function lines(n) for _ = 1, n do fv(walkE); step(5) end end
fresh(nil)
fv(walkE); step(5)
local n0 = #made
-- 4a. seven takes, each 0.3 s before a line and 1.5 s after his last make: made again at that line every time
zero = 0; zrun = 0
local got = {}
for k = 1, 7 do lines(2); step(2); takeNow(); step(3); fv(walkE); got[#got + 1] = #made - n0 end
check(#made == n0 + 7 and zero < 0.5, string.format("4. (round 13) seven takes while the host's lines name his merchant: made again at the line that finds him gone every time, no cap (made again %d of 7: %s; the longest 0 here %.1f s)", #made - n0, table.concat(got, ","), zero))
-- 4b. taken 0.2 s after his make: not made again at the next line (0.5 s after that make), at the line 1.0 s after it
local nb = #made; step(2); takeNow(); step(3); fv(walkE); local nb1 = #made; step(6); fv(walkE); local nb2 = #made
check(nb1 == nb and nb2 == nb + 1 and zero < 1.2, string.format("4. (round 13) ... taken 0.2 s after his make: made again at the first line 1.0 s after that make (at most one make a second), 0 here at most %.1f s (%d, %d, %d)", zero, nb, nb1, nb2))
if isNew then
  -- 4c. the control: round 11's rule (two fast remakes, then LV_REMAKE)
  fresh(nil); C.m89lvBound = false
  fv(walkE); step(5)
  n0 = #made
  takeNow(); fv(walkE); local nAt = #made; step(5); lines(2); local n1 = #made
  takeNow(); lines(3); local n2 = #made
  takeNow(); lines(3); local n3 = #made
  lines(4); local n4 = #made
  check(nAt == n0 + 1 and n1 == n0 + 1 and n2 == n0 + 2, string.format("4. (Coop.m89lvBound = false) round 11's rule: made again at the line that finds him gone, twice (%d, %d, %d, %d)", n0, nAt, n1, n2))
  check(n3 == n2 and n4 == n2 + 1 and has("fast remake 2 of 2"), string.format("4. (Coop.m89lvBound = false) ... the third time: the 2.5 s of before (%d after 1.5 s, %d after 3 s)", n3, n4))
  fresh(false); fv(walkE); step(5); n0 = #made; takeNow(); lines(3)
  check(#made == n0, "4. ... Coop.m89lvLife = false: none within 1.5 s, as before")
end

-- ===================================================================== 5. THE LOG
if isNew then
  fresh(nil); local e = entry(PX, PY, PX, PY, 0, 0); fv(e); local st = made[1]
  step(6); takeNow(); fv(e)
  check(has("taken as gone; ") and has("after he was made (try 1)") and has("his walk away"), "5. the take's line names his age, his try, the last put or give and his walk (" .. (logs[#logs] or "") .. ")")
  C.merch.sayT = -100; merch.tick(S, T)
  check(has("the stand-ins' life: put guard"), "5. the minute line counts the rules")
end
-- ===================================================================== 6. FIVE FAILED MAKES (round 14, item 6)
-- The game's spawn gives nothing for 4 s (every line a failed make), then gives him again. Round 13: after LV_TRIES (5)
-- failed makes never again (0 here for the rest of the host's merchant's life); now one more try every 5 s.
local function case6(slow)
  fresh(nil); C.m89lvFailSlow = slow
  local spawn0 = S.eng.spawnLivestockMerchant
  S.eng.spawnLivestockMerchant = function() return nil end
  local e = entry(PX, PY, PX, PY, 0, 0)
  for _ = 1, 8 do fv(e); step(5) end                      -- 4 s: a line every 0.5 s, each make fails
  local fails = 0; for _, l in ipairs(logs) do if l:find("no stand-in could be made", 1, true) then fails = fails + 1 end end
  S.eng.spawnLivestockMerchant = spawn0
  local t0 = T; local madeAt
  for _ = 1, 20 do fv(e); step(5); if not madeAt and #made > 0 then madeAt = T - t0 end end   -- 10 s more
  C.m89lvFailSlow = nil
  return fails, madeAt
end
if isNew and src:find("m89lvFailSlow", 1, true) then
  local f6, m6 = case6(nil)
  check(f6 >= 5 and m6 and m6 <= 6.0, string.format("6. %d failed makes, then the spawn works: made again %s after it works (one try every 5 s after the fifth failure)", f6, m6 and string.format("%.1f s", m6) or "never"))
  local f6o, m6o = case6(false)
  check(f6o >= 5 and not m6o, string.format("6. ... Coop.m89lvFailSlow = false: %d failed makes, then never made (as round 13)", f6o))
else
  local f6, m6 = case6(nil)
  check(m6 ~= nil, string.format("6. %d failed makes, then the spawn works: made again (%s)", f6, m6 and string.format("%.1f s", m6) or "never"))
end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
