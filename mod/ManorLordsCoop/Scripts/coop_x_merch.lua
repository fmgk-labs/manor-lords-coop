-- Manor Lords Co-op: the free merchants walk where the host's do (lane 58). Loaded after coop_x_men.lua.
--
-- Why (research/2026-11-10-game-probe/lanes/lane_s21_58/report.txt): the free merchants (eng.freeMerchants; one man
-- each, squadType 6 "Merchants", no lord) were carried by nothing. Each copy walked its own: after a friend loaded
-- alone they were a fixed distance apart along the same path (26 to 43 m), and at each path's end each copy rolled its
-- own next destination: after 10 minutes without a resync up to 2.3 km apart, 10 of 20 in another region.
-- (The region's squadsPresent list is another matter: each copy's list is filled at its own last load; all 264
--  entries that differed in lane 58's samples were these merchants. Since lane 79 the daily sample does not compare
--  its length; it compares the two answers the game takes from it, "enemies present" and "under attack" (rp line).)
--   host    four times a second, for every free merchant with a man: "FM <full> <squad>:<x>,<y>,<z>:<ex>,<ey>,<ez>:<vx>,<vy>;..."
--           (cm) his own place (SMUnit.realPos; the actor's place stays where he was made), his path's end (where he
--           is going; read once per path) and his velocity (cm/s); only merchants whose place moved 1 m or whose end changed,
--           all of them every 2 s (full = 1).
--   friend  each merchant is found by his squad number (the same on both copies: from the host's save). The host's
--           path end is given with the native MEN SET (coop_x_men's item): its GO gives him the path there at once;
--           a line later he is DROPped from the table again and walks that path by himself at the game's own pace.
--           So he goes where the host's goes (at a path's end, until the host's next end arrives, he may turn
--           towards one of his own for a moment). More than 2.5 m from where the host's merchant is now (his
--           place in the line, moved on by his velocity for the line's age): put there (realPos and
--           the actor, as the men module does), then a fresh GO from there; when the camera sees him (60 m) only
--           beyond 15 m. (First version: the point he walked to now, a GO every few metres: each GO slowed him, 25 %
--           of the lines found him 5 to 10 m behind and he was put back about 17 times a second over 20 merchants.)
--           This copy's game makes no merchants of its own (eng.spawnMerchants held false from the world's start).
--           (lane 82) WHO IS WHO, MAKING AND TAKING OUT: see "THE INVENTORY" below. The host names every merchant by
--           his unit id ("u<id>") and sends its whole list every 0.75 s (FI); this copy pairs each of the host's with
--           one of its own (M.plan), makes one only for a host merchant left without, and takes one out only when it
--           has more than the host (the unpaired remainder, seen so in two lists).
--           Without the native MEN item: the place rule alone.
-- Switch (test, friend): Coop.m58off = true stops the friend's side (the merchants walk on their own, as before).

local C = rawget(_G, "Coop")
if not (C and C.register and C.api) then return "coop_x_merch: load coop.lua first" end
local A = C.api
local M = rawget(C, "merch") or {}; C.merch = M
local valid, log, send, un = A.valid, A.log, A.send, A.un

local PUT, PUT_SEEN, CAM = 250, 1500, 6000          -- cm: put outright beyond 2.5 m (15 m when the camera is within 60 m)
-- (3 m with the DROP after a line, run mod5: 99 % 4.0 m, one merchant 5.1 s over 3 m; 2.5 m since)
local function stat(S, k, n) S.stats[k] = (S.stats[k] or 0) + (n or 1) end
local function hex(u) local ok, a = pcall(function() return u:GetAddress() end); if ok and a and a ~= 0 then return string.format("%X", math.tointeger(a) or a) end end
local function reset() M.last = {}; M.prev = {}; M.ends = {}; M.fullT = 0; M.sendT = 0; M.set = {}; M.cam = nil; M.sayT = M.sayT or 0; M.dropQ = nil; M.liveA = nil; M.farOn = nil; M.failed = {}; M.pair = {}; M.pairId = {}; M.pairU = {}; M.steady = false; M.leftN = {}; M.missN = {}; M.madeN = {}; M.inv = nil; M.invT = 0; M.hostW = nil; M.plans = 0; M.cnt = nil; M.snap = nil; M.snapW = nil; M.hostIds = nil; M.lv = {}; M.lvExtra = nil; M.lvGrace = nil; M.lvEnds = {}; M.lvPrev = {}; M.lvAn = {}; M.lvAnUsed = {}; M.lvAnAfter = {}; M.lvAnF = {}; M.lvAEnds = {}; M.lvN = nil; M.lvSentT = nil; M.lvLineT = nil; M.ownLed = {}; M.ownNoAn = {} end   -- (lane 59) dropQ: addresses of the world before are never sent to the native table
if not M.last then reset() end
M.failed = M.failed or {}
-- (lane 82b) a friend acts on the host's merchant lines (FI, FM, FV) only after this many seconds of its world
-- (core's S.worldT). Coop.m82wait = <s> on a friend's console sets another (a test switch).
-- It was 5 s (lane 58: "acting in a world's first seconds closed friends"). What lane 58 measured: friends closed
-- after a load of their own in 5 of 6 test-build runs, the control runs WITHOUT this module among them (ctl1, bis1),
-- and the shipped zip in none: the wait was never shown to protect against those closings. What it cost: by the
-- strict 3 s measure a friend showed the save's merchants for 5.1 to 5.9 s after each load of its own (proof4). Run
-- w15a (lane 82b, 9 loads, 6 of the friend alone and 3 of every copy, with the host making and taking out merchants
-- around them) at 1.5 s: the host's list acted on 1.8 to 2.3 s after the friend's attach, 0 wrong removals, no
-- difference over 3 s, the strict measure's longest stretch 1.0 s (the test's own merchant made on the friend),
-- 0 new crash records, 0 mod errors. (The events module already makes bodies 1.0 s into a world.)
M.EARLY = 1.5
function M.early() local v = tonumber(rawget(C, "m82wait")); if v and v >= 0 then return v end return M.EARLY end

-- the merchant of a squad number on this copy, read in this frame (nil when there is none)
local function unitOf(S, h)
  local ok, u = pcall(function()
    if not S.sc:IsValidSquad({ Value = h }) then return nil end
    local s = S.sc:GetSquad({ Value = h })
    if (tonumber(s.squadType) or 0) ~= 6 then return nil end
    local a = s.unitArr; if #a < 1 then return nil end
    local x = un(a[1]); if valid(x) then return x end
  end)
  if ok then return u end
end

-- ---------------------------------------------------------------- host
local function hostTick(S, clock)
  if clock - M.sendT < 0.25 then return end
  M.sendT = clock
  local full = clock - M.fullT >= 2.0; if full then M.fullT = clock end
  local out, seen = {}, {}
  local okL, list = pcall(function() return S.eng.freeMerchants end)
  if not okL or not list then return end
  local n = #list
  for i = 1, n do
    local u = un(list[i])
    if valid(u) then
      -- his path's end: the path's points are not reflected (PathPoint struct), so the game's own getTargetPos is
      -- asked while his PathPoint is set to the last index for that one call and put back at once (no game tick in
      -- between; lane 58: the end read so stays the same while he walks one path, and PathPoint is back each time).
      -- Read once per path: again only when his path's length changes or his PathPoint goes back (a new path)
      M.ends = M.ends or {}
      local ok, h, x, y, z, tx, ty, tz = pcall(function()
        -- (lane 82) his key is "u<his unit id on the host>", for every merchant, as in the host's FI list. (Lane 58
        -- used his squad number, lane 73 the unit id only for a merchant without a squad. Probe P1 of lane 82: a
        -- merchant the game made after the host's load has squad 0 on the host and a squad number on a friend that
        -- loaded the save, so such a merchant looked "on this copy only" after every load of a friend.)
        local h = "u" .. tostring(math.tointeger(u.UniqueID) or u.UniqueID)
        local p = u.realPos; local np = #u.Path; local pp = u.PathPoint; local t
        local E = M.ends[h]
        if np > 0 and E and E.np == np and pp >= E.pp then E.pp = pp; return h, p.X, p.Y, p.Z, E.x, E.y, E.z end
        if np > 0 then
          if pp ~= np - 1 then u.PathPoint = np - 1; local okT, tt = pcall(function() return u:getTargetPos() end); u.PathPoint = pp; if okT then t = tt end
          else t = u:getTargetPos() end
        end
        if t then M.ends[h] = { np = np, pp = pp, x = t.X, y = t.Y, z = t.Z }; stat(S, "m58endReads") else M.ends[h] = nil end
        t = t or u:getTargetPos()
        return h, p.X, p.Y, p.Z, t.X, t.Y, t.Z end)
      if ok and h and h ~= 0 then
        seen[h] = true
        -- his velocity (cm per second of real time, from the last read): the friend puts him where he is when the line
        -- is read (the line's age times this). A fixed lead of 0.5 s (second version) left the friend's merchants
        -- 3 to 4 m ahead for as long as they walked (the line is under 0.1 s old on one PC).
        M.prev = M.prev or {}
        local pv = M.prev[h]; M.prev[h] = { x, y, clock }
        local vx, vy = 0, 0
        if pv and clock - pv[3] > 0.05 and clock - pv[3] < 1.0 then vx, vy = (x - pv[1]) / (clock - pv[3]), (y - pv[2]) / (clock - pv[3]) end
        if vx * vx + vy * vy > 3000 * 3000 then vx, vy = 0, 0 end      -- over 30 m/s: a jump, not a walk
        local L = M.last[h]
        local moved = not L or (x - L[1]) ^ 2 + (y - L[2]) ^ 2 > 100 * 100 or (tx - L[4]) ^ 2 + (ty - L[5]) ^ 2 > 50 * 50
        if full or moved then
          M.last[h] = { x, y, z, tx, ty }
          out[#out + 1] = string.format("%s:%d,%d,%d:%d,%d,%d:%d,%d", tostring(h), math.floor(x + 0.5), math.floor(y + 0.5), math.floor(z + 0.5), math.floor(tx + 0.5), math.floor(ty + 0.5), math.floor(tz + 0.5),
            math.floor(vx + 0.5), math.floor(vy + 0.5))
        end
      end
    end
  end
  for h in pairs(M.last) do if not seen[h] then M.last[h] = nil end end
  for h in pairs(M.prev or {}) do if not seen[h] then M.prev[h] = nil end end
  for h in pairs(M.ends or {}) do if not seen[h] then M.ends[h] = nil end end
  if #out == 0 and not full then return end
  -- lines under 3000 characters; the full flag on the last one only (the friend's list check runs after it)
  local part, len = {}, 0
  local function put(f) send("FM " .. f .. " " .. (#part > 0 and table.concat(part, ";") or "-")); stat(S, "m58lines"); part, len = {}, 0 end
  for _, e in ipairs(out) do part[#part + 1] = e; len = len + #e + 1; if len > 3000 then put("0") end end
  put(full and "1" or "0")
  stat(S, "m58sent", #out)
  if full then M.hostExtras(S, clock) end
end

-- (lane 73) unit counts by role (SMUnit.currentUnitRole): 6 the free merchant, 7 the livestock merchant, 15 the pack
-- animal. Read from the engine's unit list (its length first, never past its end).
local function roleCounts(S)
  local c = { [6] = 0, [7] = 0, [15] = 0 }
  local ok = pcall(function()
    local arr = S.eng.unitArr; local n = #arr
    for i = 1, n do
      local u = un(arr[i])
      if valid(u) then local r = tonumber(u.currentUnitRole); if r and c[r] then c[r] = c[r] + 1 end end
    end
  end)
  return ok and c or nil
end
-- host, once a minute: "FN <role 6> <role 7> <role 15>": the unit counts the friend compares its own with (its
-- minute line). (The livestock merchants themselves: the FV line, see "THE LIVESTOCK MERCHANTS".)
function M.hostExtras(S, clock)
  if clock - (M.roleT or -100) >= 60.0 then
    M.roleT = clock
    local c = roleCounts(S); if c then send(string.format("FN %d %d %d", c[6], c[7], c[15])) end
  end
end
-- (lane 82b) The friend's minute line compared this copy's counts of NOW with the host's FN line of up to a minute
-- before (the session check l82b: "livestock merchants 1 / 0 ... DIFFERENT" and "0 / 1" a minute later, 4 of 20
-- lines, while the daily sample found no difference). Now like with like: when an FN line comes, this copy counts
-- its own at once and every 0.5 s after, for 3 s from the host's moment (the line's age taken off). A role is
-- "equal" when one of these counts was the host's; else it is DIFFERENT (for over 3 s). The minute line says the
-- verdict of the last finished window. M.fnJudge is pure: the desk test runs it.
--   win = { t = clock of the line's arrival, age = its age (s), h = { [6], [7], [15] }, c = this copy's counts at the
--   reading nearest to equal so far, eq = { [role] = true }, done = false }
local FN_WINDOW, FN_EVERY = 3.0, 0.5
function M.fnJudge(win, c, clock)
  if not win or win.done then return win end
  if c then
    win.c = win.c or {}
    for _, r in ipairs({ 6, 7, 15 }) do
      if c[r] == win.h[r] then win.eq[r] = true; win.c[r] = c[r] elseif not win.eq[r] then win.c[r] = c[r] end
    end
    win.n = (win.n or 0) + 1
  end
  if (win.eq[6] and win.eq[7] and win.eq[15]) or clock - win.t + (win.age or 0) >= FN_WINDOW then
    win.done = true
    win.verdict = (win.eq[6] and win.eq[7] and win.eq[15]) and "equal" or "DIFFERENT"
  end
  return win
end

-- ---------------------------------------------------------------- friend
local function menOk()
  local P = C.patch; if not (P and P.fn) then return nil end
  local now = os.clock()
  if M.avT and now - M.avT < 2.0 then return M.av and P or nil end
  M.avT = now
  local ok, st = pcall(P.status); local it = ok and st and st.items and st.items.MEN
  M.av = it ~= nil and it.state ~= "unavailable"
  return M.av and P or nil
end
local function camera(S, clock)
  local c = M.cam
  if not c or clock - c.t > 0.2 then
    local ok, l = pcall(function() local q = S.p1.Camera:K2_GetComponentLocation(); return { q.X, q.Y } end)
    c = { t = clock, c = ok and l or nil }; M.cam = c
  end
  return c.c
end
-- (lane 82) THE INVENTORY: WHO IS WHO, MAKING A MISSING MERCHANT, TAKING OUT AN EXTRA ONE.
-- What went wrong before (lane 64 live, lane 73 run 13): a merchant's key was his squad number. A merchant the game
-- made after the host's own load has squad 0 on the host and gets a squad number on a friend that loads the save, so
-- 5 s after each load such merchants were "on this copy only"; the friend made a replacement for the host's key and
-- then took out the merchant from the save, with his animal, inside its surplus of one.
-- What holds (probe P1 and the proof run of lane 82, out/d0..d3, out/proof1_r*_before_*): a merchant's squad number,
-- when he has one in the save, is the same on every copy that loaded it. His unit id (SMUnit.UniqueID) is NOT the same
-- for ever: a load gives every unit a new id in the save's order (the host's 319, 321, 322 .. 534 were 321, 323, 324
-- .. 528 on a friend that had loaded alone twice; the host's 541 was the friend's 545 while the host had another 545),
-- so equal ids name different merchants, but the ORDER of the ids is the same on both copies. A merchant's pack
-- animal is his mountActor on both copies (8 of 8, 9 of 9).
--   host    every 0.75 s "FI <its world number> <list number> <how many merchants> <part> <parts> <entries>", an entry
--           "<unit id>:<squad number>:<his pack animal's unit id or 0>:<x>,<y>,<z>:<region tag or ->" (cm; the region
--           whose tradeRouteMerchants list holds him, lane 82b), "-" for none. The whole list,
--           in parts of under 3000 characters.
--   friend  acts on a list only when it is WHOLE (every part of one list number, as many entries as the host says), was
--           written under 2 s ago by the host's clock, is no replayed line, and this copy's world is 5 s old. Then ONE
--           plan per list (M.plan, a function of the two lists alone: the desk test runs it):
--             1 kept    the pair of the list before, while both are still there (so a merchant made here stays the
--                       one of his key, whatever his own unit id is);
--                       After a load of this copy alone the first plan's "pairs before" are WHO STOOD WHERE AT THE
--                       SAVE: the first list the host wrote after its save (the first replayed FI line, at most
--                       0.75 s after the save) against this copy's merchants at its world's first tick (the save's
--                       places), by squad, order and place under 15 m. (Proof run 2: with the lists of 5.6 s later
--                       the host's merchants had walked 85 m on, more than the 18 m between merchants walking in
--                       a line, and when the host had taken one of that line out after the save, the LAST of the
--                       line went here, 153 m from the right one, and the others moved up one.)
--             2 squad   the same squad number (not 0), under 300 m apart;
--             3 order   what is left of both lists, each sorted by unit id, aligned in that order: as many pairs
--                       under 300 m apart as can be, then the smallest sum of distances;
--             4 place   the nearest pair under 100 m apart, nearest first;
--             5 far     ONLY until this world has had one plan that paired every merchant of both copies (after a
--                       load), and for a key whose making failed: what is left on both sides is paired nearest
--                       first at any distance. So after a load no merchant is made while this copy still has an
--                       unpaired one, and none is taken out while the host still has an unpaired one.
--           What is left of the host's list is MISSING here: seen so in two lists, the merchant is made with the game's
--           own spawnFreeMerchant, ONE try per key (his animal comes with him; it is taken out again when the host's
--           has none). What is left of this copy's merchants is EXTRA: seen so in two lists at least 0.6 s apart, and
--           only as many as this copy has MORE merchants than the host's list (never more than that surplus), he is
--           taken out with the game's own destroyUnit, his pack animal (his mountActor) first.
-- A merchant the host has is paired, and a paired merchant is never taken out. Test switches, friend console:
-- Coop.m58spawn = false (nothing is made), Coop.m58destroy = false (nobody is taken out).
local NEAR = 10000                                      -- cm: "the same merchant" by place only under 100 m
local ORDER_LIM = 30000                                 -- cm: by squad number or by the order of the unit ids under 300 m
local SAVE_LIM = 1500                                   -- cm: at the save's moment under 15 m
local INV_EVERY, INV_MAX_AGE, CONFIRM = 0.75, 2.0, 0.6
-- (lane 82) ON by default since the proof runs of lane 82 (report.txt: 3 runs of 9 loads each and two sessions of
-- 30 game days, 0 wrong removals). Coop.m58destroy = false on a friend's console switches the taking out off.
local function destroyOn() return C.m58destroy ~= false end
local function iid(x) x = tonumber(x); return x and (math.tointeger(x) or x) or -1 end

-- THE PLAN (pure: no game object is read). host = { { key, id, sq, x, y, mount }, ... } (the host's whole list; mount
-- = his pack animal's unit id or 0), here = { { ref, id, sq, x, y, mount }, ... } (this copy's merchants; ref is any
-- value that names the unit, mount = true with a pack animal), prior = key -> ref of the plan before, opt.far = true
-- (pair what is left at any distance), opt.farKeys[key] = true (for that key only).
-- Returns { pair = key -> ref, how = key -> "kept" | "squad" | "order" | "place" | "far", make = { key, ... } (the
-- host's without one here), left = { ref, ... } (this copy's without one on the host), n = counts per how }.
function M.plan(host, here, prior, opt)
  opt = opt or {}
  local LIM, NEARL = opt.lim or ORDER_LIM, opt.near or NEAR            -- (opt.lim, opt.near: the save-moment pairing asks for 15 m)
  local P = { pair = {}, how = {}, make = {}, left = {}, n = { kept = 0, squad = 0, order = 0, place = 0, far = 0 } }
  local used, byRef = {}, {}
  for _, l in ipairs(here) do byRef[l.ref] = l end
  local function take(h, l, how) P.pair[h.key] = l.ref; P.how[h.key] = how; used[l.ref] = true; P.n[how] = P.n[how] + 1 end
  local function d2(h, l) return (h.x - l.x) ^ 2 + (h.y - l.y) ^ 2 end
  -- (a pair of one with and one without a pack animal is the last choice at any step: it costs 10 km more)
  local function cost(h, l) local d = math.sqrt(d2(h, l)); if ((h.mount or 0) ~= 0) ~= (l.mount and true or false) then d = d + 1e6 end; return d end
  -- 1 kept
  for _, h in ipairs(host) do
    local ref = prior and prior[h.key]
    if ref ~= nil and byRef[ref] and not used[ref] then take(h, byRef[ref], "kept") end
  end
  -- 2 squad: the same squad number (not 0), under 300 m apart
  for _, h in ipairs(host) do
    if P.pair[h.key] == nil and h.sq and h.sq ~= 0 then
      for _, l in ipairs(here) do
        if not used[l.ref] and l.sq == h.sq and d2(h, l) < LIM * LIM then take(h, l, "squad"); break end
      end
    end
  end
  -- 3 order: what is left of both lists, each in the order of its unit ids, is aligned in that order (a load gives
  -- every unit a new id in the save's order: the numbers differ between a copy that loaded and one that did not, the
  -- order does not). As many pairs as can be under 300 m apart, then the smallest sum of distances.
  do
    local hs, ls = {}, {}
    for _, h in ipairs(host) do if P.pair[h.key] == nil and h.id and h.id >= 0 then hs[#hs + 1] = h end end
    for _, l in ipairs(here) do if not used[l.ref] and l.id and l.id >= 0 then ls[#ls + 1] = l end end
    table.sort(hs, function(a, b) return a.id < b.id end); table.sort(ls, function(a, b) return a.id < b.id end)
    local n, m = #hs, #ls
    if n > 0 and m > 0 then
      local SKIP = 1e9
      local dp, mv = {}, {}
      for i = 0, n do dp[i] = {}; mv[i] = {}; for j = 0, m do dp[i][j] = 0; mv[i][j] = 0 end end
      for i = 1, n do dp[i][0] = i * SKIP; mv[i][0] = 1 end
      for j = 1, m do dp[0][j] = j * SKIP; mv[0][j] = 2 end
      for i = 1, n do
        for j = 1, m do
          local best, how = dp[i - 1][j] + SKIP, 1                      -- the host's i-th has none here
          local c = dp[i][j - 1] + SKIP; if c < best then best, how = c, 2 end      -- this copy's j-th has none on the host
          if d2(hs[i], ls[j]) < LIM * LIM then c = dp[i - 1][j - 1] + cost(hs[i], ls[j]); if c <= best then best, how = c, 3 end end
          dp[i][j] = best; mv[i][j] = how
        end
      end
      local i, j = n, m
      while i > 0 and j > 0 do
        local how = mv[i][j]
        if how == 3 then take(hs[i], ls[j], "order"); i = i - 1; j = j - 1 elseif how == 1 then i = i - 1 else j = j - 1 end
      end
    end
  end
  -- 4 place, 5 far: nearest first (the same order on every run: cost, then the two lists' own order)
  local function byPlace(how, limit2, only)
    local c = {}
    for hi, h in ipairs(host) do
      if P.pair[h.key] == nil and (not only or only[h.key]) then
        for li, l in ipairs(here) do
          if not used[l.ref] and (not limit2 or d2(h, l) < limit2) then c[#c + 1] = { cost(h, l), hi, li } end
        end
      end
    end
    table.sort(c, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end; if a[2] ~= b[2] then return a[2] < b[2] end; return a[3] < b[3] end)
    for _, e in ipairs(c) do
      local h, l = host[e[2]], here[e[3]]
      if P.pair[h.key] == nil and not used[l.ref] then take(h, l, how) end
    end
  end
  byPlace("place", NEARL * NEARL)
  if opt.far then byPlace("far") elseif opt.farKeys and next(opt.farKeys) ~= nil then byPlace("far", nil, opt.farKeys) end
  for _, h in ipairs(host) do if P.pair[h.key] == nil then P.make[#P.make + 1] = h.key end end
  for _, l in ipairs(here) do if not used[l.ref] then P.left[#P.left + 1] = l.ref end end
  return P
end

-- host: the whole list, every 0.75 s
-- (lane 82b) the region a free merchant belongs to: the region whose tradeRouteMerchants list holds him. Lane 83's
-- audit (sessions r27m83, r27cf): "rs tradeRouteMerchants" 3 on one copy, 4 on the other for the whole session. A
-- merchant is made with spawnFreeMerchant(<region>) and is put on THAT region's list; a friend made every missing
-- merchant at its player's nearest region, so one the host's game had made for another region stood on the wrong
-- list. Now the host names each merchant's region (its tag, "-" for none) in its FI entry and a friend makes him there.
local function regionTags(S)
  local t = {}
  pcall(function()
    local regs = S.eng.regions; local nr = #regs
    for i = 1, nr do
      local r = un(regs[i])
      if valid(r) then
        local okN, n = pcall(function() return #r.tradeRouteMerchants end)
        if okN and n and n > 0 then
          local tag = "-"; pcall(function() tag = (r.regionUniqueTag:ToString()):gsub("[^%w_]", "_") end)
          for j = 1, n do local okE, a = pcall(function() local u = un(r.tradeRouteMerchants[j]); if valid(u) then return hex(u) end end); if okE and a then t[a] = tag end end
        end
      end
    end
  end)
  return t
end
local function regionByTag(S, tag)
  local hit
  pcall(function() local regs = S.eng.regions; local nr = #regs; for i = 1, nr do local r = un(regs[i]); if valid(r) and (r.regionUniqueTag:ToString()):gsub("[^%w_]", "_") == tag then hit = r; return end end end)
  return hit
end
M.regionByTag = regionByTag
local function hostInventory(S, clock)
  -- (lane 83, round 12) also in the tick the free merchant list's length changes (a new merchant was on a friend
  -- 2.2 s after the host's frame, after 72 mercenaries the host made 0.7 s later: run 35k, a total the host never had)
  local nF = -1; pcall(function() nF = #S.eng.freeMerchants end)
  if clock - (M.invT or 0) < INV_EVERY and (C.m83fiAtOnce == false or nF == (M.fiNum or -1)) then return end
  M.fiNum = nF
  M.invT = clock
  local ent = {}
  local rt = regionTags(S)
  local ok = pcall(function()
    local list = S.eng.freeMerchants; local n = #list
    for i = 1, n do
      local u = un(list[i])
      if valid(u) then
        local p = u.realPos; local mount = 0
        pcall(function() local ma = un(u.mountActor); if valid(ma) and tonumber(ma.currentUnitRole) == 15 then mount = iid(ma.UniqueID) end end)
        ent[#ent + 1] = string.format("%d:%d:%d:%d,%d,%d:%s", iid(u.UniqueID), iid(u.assignedSquadID.Value), mount, math.floor(p.X + 0.5), math.floor(p.Y + 0.5), math.floor(p.Z + 0.5), rt[hex(u) or "-"] or "-")
      end
    end
  end)
  if not ok then return end
  -- said in this host's log whenever its list changes (not for the first list of a world): every making and taking
  -- out on a friend can be tied to a line here
  local ids = {}; for _, e in ipairs(ent) do ids[e:match("^(%-?%d+):") or "?"] = true end
  if M.hostIds then
    local t = {}
    for id in pairs(ids) do if not M.hostIds[id] then t[#t + 1] = "+u" .. id end end
    for id in pairs(M.hostIds) do if not ids[id] then t[#t + 1] = "-u" .. id end end
    if #t > 0 then table.sort(t); log("merchants: this host's list changed: %s (now %d)", table.concat(t, " "), #ent) end
  end
  M.hostIds = ids
  M.invSeq = (M.invSeq or 0) + 1
  local parts, part, len = {}, {}, 0
  for _, e in ipairs(ent) do part[#part + 1] = e; len = len + #e + 1; if len > 2900 then parts[#parts + 1] = table.concat(part, ";"); part, len = {}, 0 end end
  if #part > 0 or #parts == 0 then parts[#parts + 1] = #part > 0 and table.concat(part, ";") or "-" end
  for i, t in ipairs(parts) do send(string.format("FI %d %d %d %d %d %s", S.worlds or 0, M.invSeq, #ent, i, #parts, t)) end
  stat(S, "m82invSent")
end

-- friend: this copy's merchants as the plan wants them, and the unit of each ref
local function hereList(S)
  local here, unit = {}, {}
  local ok = pcall(function()
    local list = S.eng.freeMerchants; local n = #list
    for i = 1, n do
      local u = un(list[i])
      if valid(u) then
        local a = hex(u)
        if a and not unit[a] then
          local p = u.realPos
          local mt = false; pcall(function() local ma = un(u.mountActor); mt = valid(ma) and tonumber(ma.currentUnitRole) == 15 end)
          here[#here + 1] = { ref = a, id = iid(u.UniqueID), sq = iid(u.assignedSquadID.Value), x = p.X, y = p.Y, mount = mt }
          unit[a] = u
        end
      end
    end
  end)
  if not ok then return nil end
  return here, unit
end
local function mountOf(u)
  local m
  pcall(function() local ma = un(u.mountActor); if valid(ma) and tonumber(ma.currentUnitRole) == 15 then m = ma end end)
  return m
end
local function role15(S)
  local t = {}
  pcall(function()
    local arr = S.eng.unitArr; local n = #arr
    for i = 1, n do local u = un(arr[i]); if valid(u) and tonumber(u.currentUnitRole) == 15 then local a = hex(u); if a then t[a] = u end end end
  end)
  return t
end
-- a host merchant this copy lacks: ONE try per key with the game's own spawnFreeMerchant, at the host's place
local function makeOne(S, h)
  local key = h.key
  M.failed[key] = "tried"
  local okR, reg = true, h.rg and regionByTag(S, h.rg)          -- (82b) the region the host's merchant belongs to
  local where = reg and ("region " .. h.rg) or "this player's nearest region"
  if not valid(reg) then okR, reg = pcall(function() return S.p1:getClosestOwnedRegion() end) end
  if not (okR and valid(reg)) then log("merchants: the host's merchant %s has none here; no region of this player's to make him at: left missing", tostring(key)); stat(S, "m58spawnFail"); return nil end
  local before = role15(S)
  local okS, nu = pcall(function() return S.eng:spawnFreeMerchant(reg) end)
  local v = okS and un(nu)
  if not valid(v) then log("merchants: the host's merchant %s has none here; spawnFreeMerchant gave nothing (%s): left missing", tostring(key), okS and "no unit" or tostring(nu)); stat(S, "m58spawnFail"); return nil end
  local animal = mountOf(v)
  if not animal then for a, u in pairs(role15(S)) do if not before[a] then animal = u end end end
  pcall(function() v.realPos = { X = h.x, Y = h.y, Z = h.z }; v:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
  local said = "none found"
  if valid(animal) then
    if (h.mount or 0) == 0 then
      -- the host's merchant has no pack animal: the one the game made with this one goes again
      local okD = pcall(function() S.eng:destroyUnit(animal) end); said = okD and "taken out again (the host's has none)" or "NOT taken out"; stat(S, "m82animalNotWanted")
    else
      said = "unit id " .. tostring(iid(animal.UniqueID))
      pcall(function() animal.realPos = { X = h.x + 150, Y = h.y, Z = h.z }; animal:K2_SetActorLocation({ X = h.x + 150, Y = h.y, Z = h.z }, false, {}, true) end)
    end
  end
  M.failed[key] = nil
  stat(S, "m58spawned")
  log("merchants: the host's merchant %s had none here (%d here, %d on the host): made one with spawnFreeMerchant at %s (unit id %d, address %s; pack animal %s), put at the host's place", tostring(key), M.cnt and M.cnt[1] or -1, M.cnt and M.cnt[2] or -1,
      where, iid(v.UniqueID), tostring(hex(v)), said)
  return v
end
-- an extra merchant of this copy: his pack animal first, then he (out of the native table before: his address is free
-- for another unit the moment he is destroyed)
local function takeOut(S, ref, u, P, nHere, nHost)
  local id = iid(u.UniqueID); local sq = -1; pcall(function() sq = iid(u.assignedSquadID.Value) end)
  local px, py = 0, 0; pcall(function() local q = u.realPos; px, py = math.floor(q.X + 0.5), math.floor(q.Y + 0.5) end)
  if M.set[ref] then M.set[ref] = nil; if P then pcall(P.send, "MEN DROP " .. ref) end end
  local animal = mountOf(u); local asaid = "no pack animal"
  if animal then
    local aid = iid(animal.UniqueID)
    local okA = pcall(function() S.eng:destroyUnit(animal) end)
    asaid = string.format("his pack animal (unit id %d) %s", aid, okA and "taken out first" or "NOT taken out"); if okA then stat(S, "m73animalOut") end
  end
  local okD, e = pcall(function() S.eng:destroyUnit(u) end)
  stat(S, okD and "m58destroyed" or "m58destroyFail")
  log("merchants: unit id %d (squad %d, address %s) is paired with none of the host's %d merchants and this copy has %d: taken out with destroyUnit: %s; %s; he stood at %d,%d", id, sq, tostring(ref), nHost, nHere, okD and "ok" or tostring(e), asaid, px, py)
end
local function parseInv(text, host)
  local bad = false
  for e in text:gmatch("[^;]+") do
    local id, sq, mount, x, y, z, rg = e:match("^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+),(%-?%d+),(%-?%d+):?([%w_%-]*)$")
    if id then host[#host + 1] = { key = "u" .. id, id = tonumber(id), sq = tonumber(sq), mount = tonumber(mount), x = tonumber(x), y = tonumber(y), z = tonumber(z), rg = (rg ~= "" and rg ~= "-") and rg or nil }
    else bad = true end
  end
  return not bad
end
-- (lane 82c) why a friend's first list in a world came late (w15b: 12.6 s after a 61 s load, 6 s after the replay
-- ended): every list left out is counted by its reason, and the first list acted on in a world says them all once.
local function skipFI(S, k)
  stat(S, k)
  if M.skipW ~= S.worlds then M.skipW = S.worlds; M.skip = {}; M.skipAge = 0; M.skipFirstT = os.clock() end
  M.skip[k] = (M.skip[k] or 0) + 1
end
local function onFI(S, w)
  if C.hold or C.m58off then if C.hold then skipFI(S, "hold") end; return end
  -- a replayed list (the host wrote it while this copy loaded): nothing is done by it. The FIRST one of this world
  -- is kept: it is the host's list of the save's moment (see "pairs before" above). One-part lists only.
  if S.replay then
    skipFI(S, "m58replaySkip")
    if (not M.rep or M.rep.world ~= S.worlds) and w[7] == "1" and w[8] == "1" and w[9] then
      local host = {}
      if w[9] == "-" or parseInv(w[9], host) then if #host == tonumber(w[6]) then M.rep = { world = S.worlds, hw = tonumber(w[4]), host = host } end end
    end
    return
  end
  if not (valid(S.eng) and valid(S.p1)) then skipFI(S, "m58notReady"); return end
  local clock = os.clock()
  if clock - (S.worldT or 0) < M.early() then skipFI(S, "m58early"); return end
  -- a list written over 2 s ago (by the host's clock as this copy measured it) is not a list of now
  local age
  if C.men and C.men.lineLag then age = C.men.lineLag(w[2], 60.0) else age = A.now() - (tonumber(w[2]) or A.now()); if age ~= age or age < 0 then age = 0 end end
  if age > INV_MAX_AGE then skipFI(S, "m82invOld"); M.skipAge = math.max(M.skipAge or 0, age); return end
  local hw, seq, n, part, parts = tonumber(w[4]), tonumber(w[5]), tonumber(w[6]), tonumber(w[7]), tonumber(w[8])
  if not (hw and seq and n and part and parts and w[9]) then skipFI(S, "m82invBad"); return end
  -- every part of ONE list number, in order
  local I = M.inv
  if part == 1 then I = { seq = seq, hw = hw, n = n, parts = parts, got = 0, host = {} }; M.inv = I end
  if not I or I.seq ~= seq or I.hw ~= hw or I.got ~= part - 1 or I.parts ~= parts then M.inv = nil; skipFI(S, "m82invBroken"); return end
  I.got = part
  if w[9] ~= "-" and not parseInv(w[9], I.host) then I.bad = true end
  if I.got < I.parts then return end
  M.inv = nil
  if I.bad or #I.host ~= I.n then skipFI(S, "m82invShort"); return end
  -- the host loaded a save: its ids may have moved (probe P1); every pair is found again
  if M.hostW ~= hw then
    if M.hostW ~= nil then log("merchants: the host is in another world (%s, was %s): every merchant is paired again", tostring(hw), tostring(M.hostW)) end
    M.hostW = hw; M.pair = {}; M.pairId = {}; M.pairU = {}; M.steady = false; M.leftN = {}; M.missN = {}
  end
  local here, unit = hereList(S)
  if not here then skipFI(S, "m58notReady"); return end
  -- (a pair is kept only while the unit at that address still has the unit id it was paired with: an address is
  --  given to another unit after a unit is destroyed)
  local hereBy = {}; for _, l in ipairs(here) do hereBy[l.ref] = l end
  local prior = {}
  for key, ref in pairs(M.pair) do local l = hereBy[ref]; if l and M.pairId[key] == l.id then prior[key] = ref end end
  -- the first plan of this world after a load of this copy alone: who stood where at the save
  if (M.plans or 0) == 0 and M.rep and M.rep.world == S.worlds and M.rep.hw == hw and M.snap and M.snapW == S.worlds then
    local P0 = M.plan(M.rep.host, M.snap, {}, { lim = SAVE_LIM, near = SAVE_LIM })
    local snapBy = {}; for _, l in ipairs(M.snap) do snapBy[l.ref] = l end
    local n0 = 0
    for key, ref in pairs(P0.pair) do
      local l = hereBy[ref]
      if l and l.id == snapBy[ref].id and prior[key] == nil then prior[key] = ref; n0 = n0 + 1 end
    end
    stat(S, "m82bySave", n0)
    log("merchants: %d of the host's %d merchants of the save's moment paired with this copy's %d by where they stood at the save (squad %d, order %d, place %d)", n0, #M.rep.host, #M.snap, P0.n.squad, P0.n.order, P0.n.place)
  end
  M.rep = nil
  local farKeys = {}; for key, why in pairs(M.failed) do if why then farKeys[key] = true end end
  local Pn = M.plan(I.host, here, prior, { far = not M.steady, farKeys = farKeys })
  local nHere, nHost = #here, #I.host
  M.cnt = { nHere, nHost }; M.plans = (M.plans or 0) + 1
  if M.plans == 1 then
    local t = {}; if M.skipW == S.worlds and M.skip then for k, n in pairs(M.skip) do t[#t + 1] = k .. " " .. n end end; table.sort(t)
    log("merchants: the first whole list of world %s acted on %.1f s into it; lists left out before it: %s%s", tostring(S.worlds), clock - (S.worldT or clock), #t > 0 and table.concat(t, ", ") or "none",
        (M.skipW == S.worlds and (M.skipAge or 0) > 0) and string.format(" (the oldest list %.1f s old)", M.skipAge) or "")
  end
  M.pair = Pn.pair; M.pairU = {}; M.pairId = {}
  for key, ref in pairs(Pn.pair) do M.pairU[key] = unit[ref]; M.pairId[key] = hereBy[ref].id end
  for how, c in pairs(Pn.n) do if c > 0 and how ~= "kept" then stat(S, "m82by_" .. how, c) end end
  if Pn.n.far > 0 or Pn.n.place > 0 then
    local t = {}; for key, how in pairs(Pn.how) do if how == "far" or how == "place" then t[#t + 1] = key .. " by " .. how end end
    table.sort(t)
    log("merchants: paired by place, not by squad or the order of the unit ids (%d here, %d on the host): %s", nHere, nHost, table.concat(t, ", "))
  end
  -- a pair found by order or place of one with and one without a pack animal (the last choice of the plan): this
  -- copy's animal goes when the host's merchant has none; the other way is counted and said (an animal alone cannot be made)
  for key, how in pairs(Pn.how) do
    if how == "order" or how == "place" or how == "far" then
      local u = unit[Pn.pair[key]]; local hm = 0; for _, h in ipairs(I.host) do if h.key == key then hm = h.mount or 0 end end
      local an = u and mountOf(u)
      if an and hm == 0 then
        local aid = iid(an.UniqueID); local okD = pcall(function() S.eng:destroyUnit(an) end); stat(S, "m82animalNotWanted")
        log("merchants: the host's merchant %s has no pack animal, this copy's (paired by %s) has one (unit id %d): %s", tostring(key), how, aid, okD and "taken out" or "NOT taken out")
      elseif not an and hm ~= 0 then stat(S, "m82animalLack"); log("merchants: the host's merchant %s has a pack animal, this copy's (paired by %s) has none: left so", tostring(key), how) end
    end
  end
  if #Pn.make == 0 and #Pn.left == 0 and not M.steady then
    M.steady = true
    log("merchants: every merchant of this copy is paired with one of the host's (%d; by squad %d, by the order of the unit ids %d, by place %d, far %d): from now a host merchant with none here is made, one here with none on the host is taken out%s",
        nHost, Pn.n.squad, Pn.n.order, Pn.n.place, Pn.n.far, destroyOn() and "" or " (the taking out is switched off: Coop.m58destroy = false)")
  end
  S.stats.m58extraNow = #Pn.left; S.stats.m82missingNow = #Pn.make
  local P = menOk()
  -- MISSING here: seen in two lists, then ONE try per key
  local mk = {}; for _, key in ipairs(Pn.make) do mk[key] = true end
  for key in pairs(M.missN) do if not mk[key] then M.missN[key] = nil end end
  local byKey = {}; for _, h in ipairs(I.host) do byKey[h.key] = h end
  for _, key in ipairs(Pn.make) do
    M.missN[key] = (M.missN[key] or 0) + 1
    if M.missN[key] == 1 then stat(S, "m58missing") end
    -- (lane 83, round 12) at the first list that misses him when the frame ledger has the host's frame that made a free
    -- merchant (and his pack animal) open: the host made him a moment ago, so one list is enough; and the make is held
    -- for that frame (coop_frames.lua: made in one tick with the rest of it); held, he counts as made (M.pendFI)
    local Fr = rawget(C, "frames"); local h0 = byKey[key]
    local fa = { [6] = 1 }; if h0 and (h0.mount or 0) ~= 0 then fa[15] = 1 end
    M.pendFI = M.pendFI or {}
    local pend = M.pendFI[key] and clock - M.pendFI[key] < 3.0
    local fast = not pend and C.m83fiFrame ~= false and Fr and Fr.open and h0 and Fr.open(fa)
    if not pend and (M.missN[key] >= 2 or fast) and C.m58spawn ~= false and not M.failed[key] then
      -- (a made merchant the game takes away again is made once more, then never again for that key in this world)
      if (M.madeN[key] or 0) >= 2 then
        M.failed[key] = "twice"; stat(S, "m73madeGone")
        log("merchants: the merchant made here for the host's %s was taken away by the game twice: not made again", tostring(key))
      else
        M.madeN[key] = (M.madeN[key] or 0) + 1
        if fast and M.missN[key] < 2 then stat(S, "m83fiFast") end
        local function doFree()
          M.pendFI[key] = nil
          local v = makeOne(S, h0)
          if v then local a = hex(v); if a then M.pair[key] = a; M.pairU[key] = v; M.pairId[key] = iid(v.UniqueID) end; M.missN[key] = nil end
        end
        if C.m83frames ~= false and Fr and Fr.hold and Fr.hold(fa, nil, doFree, "free merchant " .. tostring(key)) then M.pendFI[key] = clock; stat(S, "m83frameHeldFree")
        else doFree() end
      end
    end
  end
  -- a key the host no longer names is forgotten (its one try with it)
  for key in pairs(M.failed) do if not byKey[key] then M.failed[key] = nil end end
  for key in pairs(M.madeN) do if not byKey[key] then M.madeN[key] = nil end end
  -- EXTRA here: seen in two lists 0.6 s apart, and never more than this copy has over the host's count
  local lf = {}; for _, ref in ipairs(Pn.left) do lf[ref] = true end
  for ref in pairs(M.leftN) do if not lf[ref] then M.leftN[ref] = nil end end
  local surplus = nHere - nHost
  for _, ref in ipairs(Pn.left) do
    local L = M.leftN[ref]
    if not L then
      L = { n = 0, t = clock }; M.leftN[ref] = L; stat(S, "m58extra")
      local u = unit[ref]; log("merchants: unit id %d (address %s) is paired with none of the host's %d merchants (%d here)", iid(u.UniqueID), tostring(ref), nHost, nHere)
    end
    L.n = L.n + 1
    if L.n >= 2 and clock - L.t >= CONFIRM then
      if surplus <= 0 then stat(S, "m73extraHeld")
      elseif not destroyOn() then stat(S, "m82extraOff")
      else takeOut(S, ref, unit[ref], P, nHere, nHost); surplus = surplus - 1; nHere = nHere - 1; M.leftN[ref] = nil end
    end
  end
end
local function onFM(S, w)
  if C.hold or C.m58off then return end
  -- the core's engine, lord and squad component are kept from earlier frames: alive in this one, or nothing is done
  if not (valid(S.eng) and valid(S.p1) and S.sc and valid(S.sc)) then stat(S, "m58notReady"); return end
  -- the first 5 s of a world: nothing (the game and the other modules settle first; three friend crashes in this
  -- lane's runs came 3 to 81 s after a friend-alone load, one of them before this module existed)
  -- (the core reads the host's lines BEFORE the modules' onWorld in a world's first tick, and right after a load it
  --  reads again every line the host sent meanwhile (S.replay): so the world's time is the core's S.worldT, and no
  --  replayed line is acted on: run mod5's friend closed 0.3 s after a friend-alone load)
  if S.replay then stat(S, "m58replaySkip"); return end
  if os.clock() - (S.worldT or 0) < M.early() then stat(S, "m58early"); return end
  local clock = os.clock()
  local full = w[4] == "1"
  local P = menOk()
  local cam = camera(S, clock)
  local cmds = {}
  -- (lane 58, acc1 and acc3) a merchant left in the MEN table with his SET place at his path's end, often a kilometre
  -- off, was counted by the native run-off check ("MEN RUNOFF ... not in the table of host places": 21 to 30 lines a
  -- session, using up its 40 dumps): he is in the table only from his SET (its GO gives him the path) to the next
  -- line, then DROPped; he walks the given path by himself. At his path's end he may roll his own next one for the
  -- moment until the host's new end arrives (a line later) and its GO turns him.
  if P and M.dropQ and #M.dropQ > 0 then
    local dl = {}; for _, a in ipairs(M.dropQ) do dl[#dl + 1] = a end
    cmds[#cmds + 1] = "MEN DROP " .. table.concat(dl, ","); stat(S, "m58drop", #dl)
  end
  M.dropQ = nil
  local newQ = {}
  -- (lane 73) HELD, NOT DROPPED. Live (a real session, a friend at 16 to 18 frames a second): about 200 merchants a
  -- minute were put outright, each walking one again every 1.5 to 2.5 s (the native log's MEN DROP storm: 868 of 1082
  -- waits between two drops of the same man were 1.5 to 2.5 s). 2.5 m in 2 s is his whole walking pace: he did not
  -- walk the host's way at all. Taken out of the table a line (0.25 s) after his SET, (a) a GO that waited because he
  -- was busy was lost with him, (b) his own game's "go to my task's place" asks again at every look of his task while
  -- the way he has is not to his task's place (lane 52, KEEP), and no longer got the host's place: he walked to his own
  -- end or stood, and was put back when 2.5 m off. (Lane 58 measured him better while he was held, s8; the DROP came
  -- only to keep him out of the native run-off dumps.) With a native piece that knows the far-held mark ("fars=" in
  -- its status; SET ...,3: held, but no pace rule, run-off check, REGO or halt count for him) he stays in the table.
  -- He leaves it when a full list of the host's no longer names him (his address may be given to another unit), and
  -- with every MEN FORGET. Test switch, friend console: Coop.m73merch = false (the SET and DROP of before).
  local far = P and C.men and C.men.farOk and C.m73merch ~= false or false
  if P and M.farOn and not far then                    -- switched off: nobody stays held
    local dl = {}; for a in pairs(M.set) do dl[#dl + 1] = a end
    if #dl > 0 then cmds[#cmds + 1] = "MEN DROP " .. table.concat(dl, ",") end
    M.set = {}
  end
  M.farOn = far
  M.liveA = M.liveA or {}
  -- the line's age (the sender's wall clock in its second word): on one PC exact; between PCs whose clocks differ it
  -- is held to 0 .. 0.4 s, so a wrong clock moves a merchant by at most 0.4 s of his walk
  -- (lane 73) by the HOST's clock as this copy measured it (coop_x_men.lua, lineLag): in the first real session the
  -- friends' clocks were 0.3 and 0.9 s behind the host's and this age was 0 for every line
  local age
  if C.men and C.men.lineLag then age = C.men.lineLag(w[2], 0.4)
  else age = (A.now() - (tonumber(w[2]) or A.now())); if age ~= age or age < 0 then age = 0 elseif age > 0.4 then age = 0.4 end end
  for e in (w[5] or ""):gmatch("[^;]+") do
    local hh, x, y, z, tx, ty, tz, vx, vy = e:match("^(%w+):(%-?%d+),(%-?%d+),(%-?%d+):(%-?%d+),(%-?%d+),(%-?%d+):(%-?%d+),(%-?%d+)$")
    hh = tonumber(hh) or hh                              -- (lane 73) a squad number, or "u<unit id>" (a merchant without a squad)
    if hh then
      x, y, z, tx, ty, tz = tonumber(x), tonumber(y), tonumber(z), tonumber(tx), tonumber(ty), tonumber(tz)
      x, y = x + tonumber(vx) * age, y + tonumber(vy) * age          -- where the host's merchant is now
      -- (lane 82) the merchant of this key is the one the last plan paired with it (onFI); a number is a host of
      -- before lane 82 (his squad number)
      local u = M.pairU[hh]; if u ~= nil and not valid(u) then u = nil end
      if not u and type(hh) == "number" then u = unitOf(S, hh) end
      if u then
        local a = hex(u)
        local okP, p = pcall(function() local q = u.realPos; return { q.X, q.Y } end)
        local regive = false
        if okP and p then
          local d2 = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
          -- (test numbers) how far from the host's place, as the line arrives: under 2 m, 2 to 5, 5 to 10, beyond
          stat(S, d2 < 200 * 200 and "m58d2" or (d2 < 500 * 500 and "m58d5" or (d2 < 1000 * 1000 and "m58d10" or "m58dfar")))
          local seen = cam and ((p[1] - cam[1]) ^ 2 + (p[2] - cam[2]) ^ 2 < CAM * CAM or (x - cam[1]) ^ 2 + (y - cam[2]) ^ 2 < CAM * CAM)
          local lim = seen and PUT_SEEN or PUT
          if d2 > lim * lim then
            local okW = pcall(function() u.realPos = { X = x, Y = y, Z = z }; u:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, true) end)
            if okW then regive = true; stat(S, "m58put"); if d2 > 4000 * 4000 then stat(S, "m58putFar") end else stat(S, "m58putFail") end
            -- (lane 73) where he was against the host's merchant's walk when he was put: behind him, ahead of him, or
            -- beside (or the host's stood). Live, a friend put about 200 merchants a minute (each followed by a MEN DROP
            -- in the native log) and nothing said on which side they had been.
            if okW then
              local hvx, hvy = tonumber(vx) or 0, tonumber(vy) or 0; local hv = math.sqrt(hvx * hvx + hvy * hvy)
              local al = hv > 20 and ((p[1] - x) * hvx + (p[2] - y) * hvy) / hv or 0
              stat(S, (al < -150 and "m58putBehind") or (al > 150 and "m58putAhead") or "m58putBeside")
            end
          elseif d2 > PUT * PUT then stat(S, "m58seenSkip") end
        end
        if P and a then
          M.liveA[a] = true
          local s = M.set[a]
          local moved = not s or (tx - s[1]) ^ 2 + (ty - s[2]) ^ 2 >= 50 * 50
          if moved or regive then
            if far then
              -- put outright: out of the table first, so the SET gives him a GO from where he is now (the same place
              -- again is not given twice; the men module does the same for a man it puts)
              if regive and s then cmds[#cmds + 1] = "MEN DROP " .. a end
              cmds[#cmds + 1] = string.format("MEN SET %s=%d,%d,%d,3", a, tx, ty, tz); M.set[a] = { tx, ty }; stat(S, "m58set")
            else
              cmds[#cmds + 1] = string.format("MEN SET %s=%d,%d,%d", a, tx, ty, tz); M.set[a] = { tx, ty }; stat(S, "m58set")
              newQ[#newQ + 1] = a
            end
          end
        end
      else stat(S, "m82noPair") end
    end
  end
  -- (lane 73) a held merchant no line since the last full list named (gone, or another unit by now): out of the table
  if full then
    if far then
      local dl = {}
      for a in pairs(M.set) do if not M.liveA[a] then dl[#dl + 1] = a end end
      for _, a in ipairs(dl) do M.set[a] = nil end
      if #dl > 0 then cmds[#cmds + 1] = "MEN DROP " .. table.concat(dl, ","); stat(S, "m58goneDrop", #dl) end
    end
    M.liveA = {}
  end
  if P and #cmds > 0 then P.send(table.concat(cmds, "\n")) end
  if #newQ > 0 then M.dropQ = newQ end
end
-- (lane 82) THE LIVESTOCK MERCHANTS (unit role 7, the engine's livestockMerchants list).
-- What the game does (probes P1 to P3 of lane 82, lanes/lane_s21_82/livestock_merchant.txt):
--   - an order makes a merchant at the map's trade point with a task of type 61. He lives exactly as long as he has
--     a task: without one the game takes him away within 0.1 to 0.4 s, on the host as on a friend (spawned alone:
--     gone after 0.13 s; with a walk of 8 m: gone 0.3 s after he arrived; an order the region cannot pay: 1.1 to
--     1.4 s on both copies). An order that is paid walks him to the building: minutes.
--   - a rival lord's order is made by the host's game alone, so a friend never had that man ("livestock merchants
--     0 / 1" in the minute line, the M line of the daily sample 1/0 for as long as he walked).
--   - a player's order is carried to every copy and each game makes its own merchant.
-- So:
--   host    every 0.5 s "FV <unit id>:<x>,<y>,<z>:<way's end x>,<y>,<z>:<vx>,<vy>:<building type,x,y or ->;..." ("-"
--           for none): every livestock merchant, the end of his way (read once per way, as the free merchants'),
--           his velocity, and the building his task ends at; (lane 82b) then ":<x>,<y>,<z>,<kind>" of the animal he leads, or
--           ":-".
--   friend  per host merchant, by his unit id:
--           1 this copy's own merchant that no other id holds, within 300 m of the host's (a carried order): he is the
--             one. He keeps his own task; he is only put where the host's is when over 2.5 m off (15 m when seen).
--           2 none here once the host's has lived 1.5 s: a STAND-IN is made with the game's own
--             spawnLivestockMerchant (at the building the host names) and given, in the same call, a walk (a task of
--             type 17, no building, no goods: nothing is ordered, paid or delivered here) to the end of the host's
--             way, at the host's place (82b: no lead). Off the host's 2.5 s track in two lines (15 m at once; in the
--             1.5 s after a walk only beyond 15 m), or a steady 4 m behind: put, his way kept (see THE 3-SECOND
--             TRACK below); a new walk when the host's end changes and when he has none. A stand-in the game took
--             away (he arrived first) is made again after 2.5 s while the host's still walks, at most 5 times.
--             (82b) The animal the host's merchant leads: see THE ANIMAL below.
--           A host merchant no line has named for 1 s: his stand-in goes (destroyUnit); this copy's own merchant of
--           a carried order is left to his own game for 10 s more (he arrives a moment later). A merchant of this
--           copy that no host merchant holds for 1.5 s while the host's lines come: taken out (lane 73's rule).
-- Test switches, friend console: Coop.m73lvspawn = false (no stand-in is made), Coop.m73lvdestroy = false.
local LV_EVERY, LV_AFTER, LV_GONE, LV_REMAKE, LV_TRIES, LV_NEAR = 0.5, 1.5, 1.0, 2.5, 5, 30000
local LV_NAMEWAIT = 2.0   -- (lane 83, round 10) a stand-in whose host merchant's line has not named his animal waits this long after his first line (was LV_AFTER, 1.5 s: run 35f, made alone at 1.53 s, his animal at 1.84 s); his first line is up to 0.5 s after the host's frame
local LV_FAST = 0.0   -- (round 11: was 0.5) at the first line that names his animal   -- (lane 83, round 9) a host merchant whose line names the animal he leads: his stand-in (with his animal) after this long, not LV_AFTER (run 35d: the pairs came 2.0-2.5 s after the host's)
local LV_NEWWAY = 300        -- (lane 64) cm: the host's way end this far from where a taken stand-in's walk ended is a new way
-- (lane 64, item 4 after 0.2.7; sittings l64w1 to l64w3) THE HOLD. A livestock merchant lives exactly as long as he has
-- a task (lane 82): with his task list empty the game takes him off its livestockMerchants list within 0.07 to 0.42 s
-- and out of the world 0.2 to 0.5 s later; a walk to the place he stands on ends in a frame or two. The host's
-- merchant has ONE task (type 40, import livestock) whose way changes: a first leg of 7 to 8 m at the trade point, a
-- wait of 0.1 to 0.2 s at its end, then the long way. A stand-in is made during that leg, with a walk to its end: when
-- his walk ended before the host's long way came, he was taken (l64pin19, l64pin20, l64pin23's u571; in l64w1 and
-- l64w2 the long way came 1.5 m, 0.85 m and 0 m before a stand-in's walk's end). His Speed (SMUnit +590h; 15.625 on
-- every merchant seen) at 0.01 holds him: he stands (locomotionIsIdle) with his walk kept and stays on the list (l64w3:
-- 5 s at speeds 8 and 2) and walks on when it is put back. So a stand-in within LV_HOLD of his walk's end is held
-- there (every tick) until the module gives him another walk (the host's new end: his Speed is put back first) or
-- takes him out (the host's merchant gone); a walk whose end is within LV_HOLD of where he stands goes LV_HOLD_AWAY
-- from him instead (toward his building) and he is held at once. Off: Coop.m64lvHold = false.
-- (lane 83, round 16) LV_HOLD_MAX was 600 (6 m): at speed 8 on a slow friend a stand-in walked 6.2 m a tick (l83r37a,
-- u726: "held 0 cm from his walk's end (his step 622 cm a tick)"); 6 m before the end came after his last tick short of
-- it, so his walk had ended in the tick he was held, and the game took him off its list 0.3 s later, 0.6 s before the
-- host's merchant left the line. Three of his steps now count up to 25 m.
local LV_HOLD, LV_HOLD_SPEED, LV_HOLD_AWAY, LV_HOLD_MAX = 300, 0.01, 400, 2500
-- (lane 89, round 11; checks l89o, l89u, l89v day 322 (M / en livestockMerchants), l89j u607) THE STAND-IN'S LIFE. Of
-- 33 stand-ins made in the session checks l89j-l89w, 4 were taken away by the game while the host's merchant lived:
-- 3 at +2.6 to +2.9 s at the trade point (the host's merchant stood at his spawn, his way not found yet), 1 at the
-- stable (l89j u607, +62.5 s). Each 0.44-0.70 s after a put that left him 7-24 cm from the end of the walk he had
-- (the put keeps his way: alignWay), while stand-ins put 0 cm from the end of an AWAY walk (lvGive's near walk) lived.
-- A walk to the place he stands on ends in a frame or two (lane 64), and the game takes a merchant with no task. So:
--   - THE PUT GUARD: a put (his walk kept) that lands within LV_HOLD of the end of his walk (a direct walk's end is
--     the host's end, where the host's merchant stands) gives the near walk instead (lvGive: away and held), at every
--     put site: the off-put, the stall put at a line, the catch-up and the stall put of the tick;
--   - the stall put of the tick moves the host's place on by his velocity only as far as his way's end (a stale
--     velocity of a merchant who stands put him up to 1 s of it away);
--   - the near walk at his building (within LV_AWAY_OUT: the stable, the end of the host's way) goes back along the
--     host's track (where he came from), not into the building;
--   - a stand-in the game took while the host's lines still name his merchant is made again at the line that finds
--     him gone (LV_FASTWAIT; sitting r11f4c: 0.56-0.59 s after the take with a wait of LV_EVERY), at most LV_FASTN times
--     per merchant (then LV_REMAKE as before; LV_TRIES caps all);
--   - every put, give and take of a stand-in is logged with its cause, the walk's kind and the distance to its end
--     (switch of its own: Coop.m89lvLog = false; on with the rules off too, so a sitting of the old rules logs them).
-- Off: Coop.m89lvLife = false (the friend console): all as before (the logs stay unless Coop.m89lvLog = false).
local LV_FASTN, LV_AWAY_OUT, LV_FASTWAIT = 2, 2000, 0.0
-- (lane 89, round 13; sitting r12k5) THE REMAKE BOUND. After two fast remakes the third take waited LV_REMAKE (2.5 s)
-- from the line that found it, 0.55 s after the take: this copy had no livestock merchant for 3.08 s while the host's
-- lived, a count the host never had past 3 s. And after LV_TRIES makes a merchant was never made again: 0 here for
-- the rest of the host's merchant's life. No count cap: a stand-in the game (or anything) took while the host's lines
-- still name his merchant is made again at the line that finds him gone, as soon as his last make is LV_REGAP s old
-- (the guard against a make at every line when the game takes each one at once: at most one make a second; the
-- longest 0 here is then the time to that line plus LV_REGAP, under 2 s). LV_TRIES counts the makes that FAILED
-- (no building, spawnLivestockMerchant gave nothing). A make the frame ledger holds blocks another for LV_PENDMAX
-- (the ledger's own limit, 1.5 s, and a little; was 3.0 s). Off: Coop.m89lvBound = false (round 11's two fast remakes,
-- then LV_REMAKE; LV_TRIES caps all makes): the control of this round's sittings.
local LV_REGAP, LV_PENDMAX = 1.0, 1.8
local function lvBound() return C.m89lvLife ~= false and C.m89lvBound ~= false end
-- (lane 89, round 14, item 6: round 13's open wait (b)) after LV_TRIES FAILED makes (no building here to make him at,
-- spawnLivestockMerchant gave nothing) a merchant was never made again: 0 here for the rest of the host's merchant's
-- life. Now one more try every LV_FAILSLOW s while his lines name him (a building that comes later, a spawn the game
-- refused for a moment). Off: Coop.m89lvFailSlow = false (never again, as round 13).
local LV_FAILSLOW = 5.0
local function lvTriesLeft(L)
  if lvBound() then
    if (L.failN or 0) < LV_TRIES then return true end
    return C.m89lvFailSlow ~= false and os.clock() - (L.failT or -1e9) >= LV_FAILSLOW
  end
  return (L.madeN or 0) < LV_TRIES
end
local LV_SILENT = 5.0
-- (run P5) A stand-in stands for about half a second after every walk he is given (his way is being found) while the
-- host's walks on (7 m a second of real time at speed 4): put where the host's was and given a walk, he was 3.5 to
-- 5.4 m behind at the next line and was put again, 14 times in his first 25 s. So with every walk he was put where the
-- host's would be LV_LEAD seconds later (0.6 s until lane 82b; now 0: the lead put him ahead of the host, a place the
-- host had not had, and at speed 8 it looped), and for LV_GRACE seconds after a walk he is put again only beyond 15 m.
local LV_LEAD, LV_GRACE = 0.0, 1.5         -- (lane 82b: no lead, see THE 3-SECOND TRACK)
-- a unit's way's end: the game's own getTargetPos while his PathPoint is the last index for that one call (see
-- hostTick); read again only when his way's length changes or his PathPoint goes back
local function wayEnd(u, key, cache)
  local np = #u.Path; local pp = u.PathPoint; local t
  local E = cache[key]
  if np > 0 and E and E.np == np and pp >= E.pp then E.pp = pp; return E.x, E.y, E.z end
  if np > 0 then
    if pp ~= np - 1 then u.PathPoint = np - 1; local okT, tt = pcall(function() return u:getTargetPos() end); u.PathPoint = pp; if okT then t = tt end
    else t = u:getTargetPos() end
  end
  if t then cache[key] = { np = np, pp = pp, x = t.X, y = t.Y, z = t.Z } else cache[key] = nil end
  t = t or u:getTargetPos()
  return t.X, t.Y, t.Z
end
-- (lane 82b, run lvA1) THE ANIMAL HE BRINGS. On the host the merchant does not bring a new animal: the animal that
-- stood at the map's trade point (from the save: unit 488 in coop_test_1) gets a task of type 41 and walks beside him
-- to the stable, and the game puts a NEW animal at the trade point in its place. On a friend the stand-in leads no
-- animal: the trade point's animal stays where it stood (right: the host has its new one there), and the region's
-- count is made equal by the facts module, which makes the missing animal AT THE STABLE at once (0.5 s): an animal
-- the host has at the merchant's side, minutes before it arrives. So the host names the animal he leads (a unit of
-- any kind (lane 82b: the rival orders mules, kind 15; a player orders oxen, kind 12, and more) whose first task is of type 41, the nearest within 40 m of him; looked for at most every 2 s while none is
-- known), and a friend keeps one at that place (see lvAnimal below).
local function hostAnimal(S, u, id, p, clock)
  M.lvAn = M.lvAn or {}
  local c = M.lvAn[id]
  if c and c.u then
    local okA, keep = pcall(function() if not valid(c.u) then return false end; local ts = c.u.Tasks; return tonumber(c.u.currentUnitRole) ~= 7 and ((#ts > 0 and tonumber(ts[1].Type) == 41) or (c.fresh and #ts == 0 and clock - c.t < 3.0)) end)
    if okA and keep then return c.u end
    -- (round 10) a first-look pick that got no task of his in 3 s was not his animal: dropped, not named as delivered
    if c.fresh then M.lvAn[id] = nil; stat(S, "m83anFreshDropped"); return nil end
    -- (lane 82c) delivered: its task is no longer of type 41; it walks on to its stable by itself: named for a while yet
    if valid(c.u) then M.lvAnAfter = M.lvAnAfter or {}; if not M.lvAnAfter[id] then M.lvAnAfter[id] = { u = c.u, t = clock } end end
    c = nil; M.lvAn[id] = nil
  end
  -- (lane 83, round 8) looked for again at every look (0.5 s), was every 2 s: the game gives the new animal its task
  -- a moment after the spawn, and a friend's stand-in (made 1.5 s after his first line) then came with no animal named
  -- (run 35c: 3 of 4 pairs made apart)
  if c and clock - c.t < (tonumber(C.m83anRetry) or 0.5) then return nil end
  local taken = {}; for k, x in pairs(M.lvAn) do if k ~= id and x.u then local a = hex(x.u); if a then taken[a] = true end end end
  local best, bd
  pcall(function()
    local arr = S.eng.unitArr; local n = #arr
    for i = 1, n do
      local a = un(arr[i])
      if valid(a) and tonumber(a.currentUnitRole) ~= 7 then
        local ts = a.Tasks
        if #ts > 0 and tonumber(ts[1].Type) == 41 then
          local q = a.realPos; local d = (q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2
          if d < 4000 * 4000 and (not bd or d < bd) and not taken[hex(a) or "-"] then best, bd = a, d end
        end
      end
    end
  end)
  -- (lane 83, round 9) none with its task yet: at the merchant's first looks, a unit made since the last look (the game
  -- makes his animal in the frame it makes him and gives it its task a moment later), within 40 m of him and with no
  -- task, is his animal; kept so for 3 s while it has no task (then its task must be his, type 41)
  local fresh = false
  if not best and M.uaPrev and (not c or c.firstLook) then
    pcall(function()
      local arr = S.eng.unitArr; local n = #arr
      for i = 1, n do
        local a = un(arr[i])
        local ro = tonumber(a.currentUnitRole) or -1
        if valid(a) and ro >= 9 and ro <= 22 and ro ~= 20 and not M.uaPrev[hex(a) or "-"] and #a.Tasks == 0 then   -- (round 10: livestock kinds only, 9-22 but the hare)
          local q = a.realPos; local d = (q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2
          if d < 4000 * 4000 and (not bd or d < bd) and not taken[hex(a) or "-"] then best, bd = a, d; fresh = true end
        end
      end
    end)
  end
  M.lvAn[id] = { u = best, t = clock, fresh = fresh or nil, firstLook = (not c and not best) or nil }
  if fresh then stat(S, "m83anFresh") end
  if best and M.lvAnAfter then local ab = hex(best); for k, x in pairs(M.lvAnAfter) do if valid(x.u) and hex(x.u) == ab then M.lvAnAfter[k] = nil end end end   -- (82c: led again)
  return best
end
local function hostLv(S, clock)
  -- (lane 83, round 11) also at once in the tick the engine's livestock merchant list changes (a new merchant is named
  -- with his animal in that frame's line, not up to 0.5 s later: run 35i, a merchant and his ox reached the friend
  -- 1.76 s after the host, after an army the host made 0.19 s later: the friend's total one the host never had)
  local nLv = -1; pcall(function() nLv = #S.eng.livestockMerchants end)
  if clock - (M.lvT or 0) < LV_EVERY and (C.m83lvAtOnce == false or nLv == (M.lvNum or -1)) then return end
  M.lvNum = nLv
  M.lvT = clock
  M.lvEnds = M.lvEnds or {}; M.lvPrev = M.lvPrev or {}
  local ent, seen = {}, {}
  local ok = pcall(function()
    local lv = S.eng.livestockMerchants; local n = #lv
    for i = 1, n do
      local u = un(lv[i])
      if valid(u) then
        local okE, e = pcall(function()
          local id = iid(u.UniqueID); local p = u.realPos
          local tx, ty, tz = wayEnd(u, id, M.lvEnds)
          local vx, vy = 0, 0
          local pv = M.lvPrev[id]; M.lvPrev[id] = { p.X, p.Y, clock }
          if pv and clock - pv[3] > 0.05 and clock - pv[3] < 1.5 then vx, vy = (p.X - pv[1]) / (clock - pv[3]), (p.Y - pv[2]) / (clock - pv[3]) end
          if vx * vx + vy * vy > 3000 * 3000 then vx, vy = 0, 0 end
          local bk = "-"
          pcall(function()
            local ts = u.Tasks; if #ts < 1 then return end
            local t = ts[1]; local b = t.finalBuilding; if not valid(b) then b = t.targetBuilding end
            if valid(b) then local l = b:K2_GetActorLocation(); bk = string.format("%d,%d,%d", A.btype(b), math.floor(l.X + 0.5), math.floor(l.Y + 0.5)) end
          end)
          seen[id] = true
          local ak = "-"
          pcall(function() local a = hostAnimal(S, u, id, p, clock); if a then local q = a.realPos; ak = string.format("%d,%d,%d,%d", math.floor(q.X + 0.5), math.floor(q.Y + 0.5), math.floor(q.Z + 0.5), tonumber(a.currentUnitRole) or 0) end end)
          return string.format("%d:%d,%d,%d:%d,%d,%d:%d,%d:%s:%s", id, math.floor(p.X + 0.5), math.floor(p.Y + 0.5), math.floor(p.Z + 0.5), math.floor(tx + 0.5), math.floor(ty + 0.5), math.floor(tz + 0.5),
            math.floor(vx + 0.5), math.floor(vy + 0.5), bk, ak)
        end)
        if okE and e then ent[#ent + 1] = e end
      end
    end
  end)
  if not ok then return end
  -- (lane 83, round 9) the units of this look, for the next look's "made since" (hostAnimal)
  pcall(function() local t = {}; local arr = S.eng.unitArr; for i = 1, #arr do local a = un(arr[i]); if valid(a) then local ad = hex(a); if ad then t[ad] = true end end end; M.uaPrev = t end)
  for id in pairs(M.lvEnds) do if not seen[id] then M.lvEnds[id] = nil end end
  for id in pairs(M.lvPrev) do if not seen[id] then M.lvPrev[id] = nil end end
  if M.lvAn then for id, c in pairs(M.lvAn) do if not seen[id] then
    if c.u and valid(c.u) then M.lvAnAfter = M.lvAnAfter or {}; if not M.lvAnAfter[id] then M.lvAnAfter[id] = { u = c.u, t = clock } end end
    M.lvAn[id] = nil
  end end end
  -- (lane 82c) THE ANIMAL AFTER THE DELIVERY. Run lvD1: once delivered, the host's animal (no longer of task type 41)
  -- walked on to the rival's stable for about 30 s while the friend's stood where the merchant had left it: up to
  -- 15 m apart. So the host names a delivered animal for as long as it moves (until it has stood still 30 s, at most
  -- 150 s; run lvE2: one stood 10 s and walked on), as "A<merchant id>:<x>,<y>,<z>,<kind>:<its way's end x>,<y>,<z>" in the same FV line.
  if M.lvAnAfter then
    M.lvAEnds = M.lvAEnds or {}
    for id, rec in pairs(M.lvAnAfter) do
      local okR, e = pcall(function()
        if not valid(rec.u) or clock - rec.t > 150.0 then return nil end
        local a = rec.u; local q = a.realPos
        if rec.px and (q.X - rec.px) ^ 2 + (q.Y - rec.py) ^ 2 < 50 * 50 then rec.stillT = rec.stillT or clock else rec.stillT = nil end
        rec.px, rec.py = q.X, q.Y
        if rec.stillT and clock - rec.stillT > 30.0 then return nil end
        local tx, ty, tz = q.X, q.Y, q.Z
        local okW, n = pcall(function() return #a.Path end)
        if okW and n and n > 0 then local okE, x, y, z = pcall(wayEnd, a, "a" .. tostring(id), M.lvAEnds); if okE and x then tx, ty, tz = x, y, z end end
        return string.format("A%d:%d,%d,%d,%d:%d,%d,%d", id, math.floor(q.X + 0.5), math.floor(q.Y + 0.5), math.floor(q.Z + 0.5), tonumber(a.currentUnitRole) or 0, math.floor(tx + 0.5), math.floor(ty + 0.5), math.floor(tz + 0.5))
      end)
      if okR and e then ent[#ent + 1] = e else M.lvAnAfter[id] = nil; M.lvAEnds["a" .. tostring(id)] = nil end
    end
  end
  -- with none: said at once when the last one went, then every 2 s
  if #ent == 0 and (M.lvN or 0) == 0 and clock - (M.lvSentT or 0) < 2.0 then return end
  M.lvN = #ent; M.lvSentT = clock
  send("FV " .. (#ent > 0 and table.concat(ent, ";") or "-")); stat(S, "m82lvSent")
end
local function findBuilding(S, key, x, y)
  local bt, bx, by = (key or ""):match("^(%d+),(%-?%d+),(%-?%d+)$"); bt, bx, by = tonumber(bt), tonumber(bx), tonumber(by)
  local best, bd, any
  pcall(function()
    local arr = S.eng.buildingArr; local n = #arr
    for i = 1, n do
      local b = un(arr[i])
      if valid(b) then
        any = any or b
        local l = b:K2_GetActorLocation()
        if bt and A.btype(b) == bt and math.abs(l.X - bx) < 60 and math.abs(l.Y - by) < 60 then best = b; return end
        if not bt and A.btype(b) == 79 then local d = (l.X - x) ^ 2 + (l.Y - y) ^ 2; if not bd or d < bd then best, bd = b, d end end
      end
    end
  end)
  return best or any, best      -- (he is put where the host's stands: any building of this copy serves the call; the second: only the one named)
end
-- a walk to a place: no building, no goods (the jobs module's "walk there", type 17). Made anew for every give: a
-- record holds nothing of an earlier world.
local function lvWalk(x, y, z)
  local function P() return { Pos = { X = x + 0.0, Y = y + 0.0, Z = z + 0.0 }, floor = 0, Rotation = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 } } end
  return { Type = 17, TargetLocation = P(), finalLocation = P(), targetEntityLocation = { X = x + 0.0, Y = y + 0.0, Z = z + 0.0 }, resourceType = 0, resourceAmt = 0, executed = false, ID = -1, bPaidInAdvance = false }
end
-- (lane 64, item 4) THE HOLD (see LV_HOLD): a held stand-in's own Speed is put back; a stand-in is held at his place
local function lvLetGo(S, L)
  if not L.held then return end
  L.held = nil
  if L.u and valid(L.u) then local ok = pcall(function() L.u.Speed = (L.spd0 or 15.625) + 0.0 end); stat(S, ok and "m64lvLetGo" or "m64lvHoldFail") end
end
local function lvHold(S, L, what)
  if L.held or not (L.u and valid(L.u)) then return end
  if not L.spd0 then local ok, v = pcall(function() return L.u.Speed end); v = ok and tonumber(v); L.spd0 = (v and v > 1) and v or 15.625 end
  local ok = pcall(function() L.u.Speed = LV_HOLD_SPEED + 0.0 end)
  if ok then L.held = true; stat(S, what or "m64lvHold") else stat(S, "m64lvHoldFail") end
end
-- every walk this module gives a stand-in: to the end of the host's way (L.e keeps that end: newEnd and the hold go by
-- it); a held stand-in is let go first. An end within LV_HOLD of where he stands (he is made at the host's merchant
-- who waits at the end of his first leg, l64w1's stand-in 704): the walk goes LV_HOLD_AWAY from him toward his
-- building (else along the host's way), and he is held at once, so his task list is never empty.
-- (lane 89, round 11) L.wt: where the walk given ends, L.wk: "direct" (the host's end) or "away" (the near walk); for
-- the put guard. Within LV_AWAY_OUT of his building (the stable at the end of the host's way) the near walk goes back
-- along the host's track (the most recent of its places at least 1 m from him), else away from the building: not into
-- it. <why>: the give's cause, logged (the make logs its own line).
local function lvGive(S, L, u, h, why)
  lvLetGo(S, L); L.lastP = nil
  local tx, ty = h.tx, h.ty
  local near, how = false, ""
  local life = C.m89lvLife ~= false
  local okP, px, py = pcall(function() local q = u.realPos; return q.X, q.Y end)
  if C.m64lvHold ~= false then
    if okP and px and (tx - px) ^ 2 + (ty - py) ^ 2 < LV_HOLD * LV_HOLD then
      local _, bx, by = (h.bk or ""):match("^(%d+),(%-?%d+),(%-?%d+)$"); bx, by = tonumber(bx), tonumber(by)
      local dx, dy = (bx or tx) - px, (by or ty) - py
      local d = math.sqrt(dx * dx + dy * dy)
      if life and bx and d < LV_AWAY_OUT then
        local q
        for i = #(L.trk or {}), 1, -1 do local a = L.trk[i]; if (a[1] - px) ^ 2 + (a[2] - py) ^ 2 >= 100 * 100 then q = a; break end end
        if q then dx, dy = q[1] - px, q[2] - py; how = " back along the host's track"
        elseif d >= 100 then dx, dy = -dx, -dy; how = " away from his building" end
        d = math.sqrt(dx * dx + dy * dy); stat(S, "m89lvAwayOut")
      end
      if d < 100 then dx, dy = h.vx or 0, h.vy or 0; d = math.sqrt(dx * dx + dy * dy) end
      if d < 1 then dx, dy, d = 1, 0, 1 end
      tx, ty = px + dx / d * LV_HOLD_AWAY, py + dy / d * LV_HOLD_AWAY
      near = true
    end
  end
  local okT, eT = pcall(function() u:setTask(lvWalk(tx, ty, h.tz)) end)
  if okT then L.e = { h.tx, h.ty }; L.wt = { tx, ty }; L.wk = near and "away" or "direct" end
  if okT and near then lvHold(S, L, "m64lvHoldAtEnd") end
  if C.m89lvLog ~= false then
    L.act = { (why or "made") .. ": " .. (okT and ((near and "the near walk" .. how or "a walk") .. " given") or "NO walk given"), os.clock() }
    if why then
      log("merchants: the stand-in of the host's livestock merchant u%s: %s (%s): %s to %d,%d, %.0f cm from him; the host's end %d,%d, %.0f cm from the host's place%s", tostring(h.id), okT and "walk given" or ("walk NOT given: " .. tostring(eT)), tostring(why),
          near and ("the near walk" .. how .. ", held") or "a walk to the host's end", math.floor(tx), math.floor(ty), okP and px and math.sqrt((tx - px) ^ 2 + (ty - py) ^ 2) or -1,
          math.floor(h.tx), math.floor(h.ty), math.sqrt((h.tx - h.x) ^ 2 + (h.ty - h.y) ^ 2), okT and near and not L.held and " (NOT held)" or "")
    end
  end
  return okT, eT
end
-- (lane 89, round 11) THE PUT GUARD: would a stand-in put at (x, y), his walk kept, stand within LV_HOLD of where his
-- walk ends? (the game ends that walk in a frame or two and takes him away: l89o, l89u, l89v, l89j u607; a direct
-- walk's end is the host's end, where the host's merchant stands; a near walk's is 4 m from where it was given)
local function onWalkEnd(L, x, y)
  return C.m89lvLife ~= false and L.wt ~= nil and (x - L.wt[1]) ^ 2 + (y - L.wt[2]) ^ 2 < LV_HOLD * LV_HOLD
end
-- the log line of a put of a stand-in (his place before, the cause, what is done with his walk)
local function lvPutLog(S, L, hid, what, ox, oy, x, y, extra)
  if C.m89lvLog == false then return end
  local np = -1; pcall(function() np = #L.u.Path end)
  L.act = { what, os.clock() }
  log("merchants: the stand-in of the host's livestock merchant u%s: put (%s) from %s to %d,%d; his walk %s%s, path %d%s", tostring(hid), what,
      ox and string.format("%.0f cm away", math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2)) or "?", math.floor(x), math.floor(y), tostring(L.wk or "?"),
      L.wt and string.format(" ends %.0f cm from there", math.sqrt((x - L.wt[1]) ^ 2 + (y - L.wt[2]) ^ 2)) or "", np, extra or "")
end
-- (lane 82b) THE 3-SECOND TRACK. Run lvA1 (speed 8, host merchant 15 m a second): the stand-in walked the host's way
-- within 1.6 m for 21 s; then a line found him "over 2.5 m off" (the host's place moved on by his velocity for the
-- line's age misses by a few metres at that pace), he was put 0.6 s AHEAD (9 m) and given a new walk, stood while his
-- way was found, fell 4 m behind, was put ahead again: 19 of 105 readings over 3 m, up to 10 m, half of them ahead
-- (places the host had not had yet). So now:
--   - "off" is measured against the host's TRACK: the places of his lines of the last LV_TRACK seconds and his place
--     now (each line's place moved on by his velocity for the line's age), as a chain of segments. A stand-in a few
--     metres behind on the host's way stands where the host stood a moment ago: not off.
--   - off in two lines in a row (or beyond 15 m at once): he is put where the host's is now, with no lead, and his
--     way is KEPT: his PathPoint is set to the point of his way just ahead of that place (the game's getTargetPos
--     read for each point, PathPoint put back on any failure). Only a stand-in without a way (or when the host's way
--     has another end) is given a new walk; he then stands while it is found and falls behind on the host's track,
--     not ahead of it.
local alignWayFwd
local LV_TRACK, LV_BEHIND = 2.5, 250      -- (s; cm: a stand-in or an animal on the track but this far from the host's place now is caught up;
                                           --  400 until lane 82c: run lvE1, a stand-in 3.7 m behind at speed 8 for his whole walk)
-- (lane 82c) a unit on the host's track but a steady distance behind (run lvE1: an animal 12.5 m behind its host animal for
-- the whole walk, at the same pace): over LV_BEHIND from the host's place now in two lines, at most every 3 s (an animal:
-- after one line, at most every 0.5 s; runs lvE2, lvE4: a friend's ox walks slower than the host's, and a 4.5 m lag
-- lasted over a second), it is put
-- there with its way kept (PathPoint set first; no put when that fails: a new walk would stall it)
local function catchUp(S, st, u, px, py, hx, hy, hz, clock, statName, every, lines)
  st.behind = ((px - hx) ^ 2 + (py - hy) ^ 2 > LV_BEHIND * LV_BEHIND) and (st.behind or 0) + 1 or 0
  if st.behind < (lines or 2) or clock - (st.catchT or -100) < (every or 3.0) then return end
  st.behind = 0; st.catchT = clock
  if alignWayFwd and alignWayFwd(u, hx, hy) then
    local okW = pcall(function() u.realPos = { X = hx, Y = hy, Z = hz }; u:K2_SetActorLocation({ X = hx, Y = hy, Z = hz }, false, {}, true) end)
    stat(S, okW and statName or "m82lvPutFail")
  end
end
local function trackPush(t, x, y, clock)
  t[#t + 1] = { x, y, clock }
  while #t > 1 and clock - t[1][3] > LV_TRACK + 0.6 do table.remove(t, 1) end
end
-- the distance (cm) from place (px, py) to the chain of the track's places of the last LV_TRACK s (pure: the desk
-- test runs it)
function M.trackDist(trk, px, py, clock)
  local pts = {}
  for _, q in ipairs(trk or {}) do if clock - q[3] <= LV_TRACK + 0.6 then pts[#pts + 1] = q end end
  if #pts == 0 then return 1e9 end
  local best = 1e18
  for i = 1, #pts do
    local a = pts[i]; local d = (px - a[1]) ^ 2 + (py - a[2]) ^ 2; if d < best then best = d end
    local b = pts[i + 1]
    if b then
      local ux, uy = b[1] - a[1], b[2] - a[2]; local L2 = ux * ux + uy * uy
      if L2 > 1 then
        local f = ((px - a[1]) * ux + (py - a[2]) * uy) / L2
        if f > 0 and f < 1 then local qx, qy = a[1] + f * ux, a[2] + f * uy; d = (px - qx) ^ 2 + (py - qy) ^ 2; if d < best then best = d end end
      end
    end
  end
  return math.sqrt(best)
end
-- set his PathPoint to the point of his way just ahead of (x, y); false when he has no way or a read failed
local function alignWay(u, x, y)
  local okN, np, pp0 = pcall(function() return #u.Path, u.PathPoint end)
  if not okN or not np or np < 2 then return false end
  local ok, k = pcall(function()
    local best, bd, bp
    for k = 0, np - 1 do
      u.PathPoint = k; local t = u:getTargetPos(); local d = (t.X - x) ^ 2 + (t.Y - y) ^ 2
      if not bd or d < bd then best, bd, bp = k, d, { t.X, t.Y } end
    end
    if best < np - 1 then
      u.PathPoint = best + 1; local t2 = u:getTargetPos()
      if (t2.X - bp[1]) * (x - bp[1]) + (t2.Y - bp[2]) * (y - bp[2]) > 0 then best = best + 1 end
    end
    return best
  end)
  if ok and k then u.PathPoint = k; return true end
  pcall(function() u.PathPoint = pp0 end)
  return false
end
alignWayFwd = alignWay
-- (lane 82b) THE ANIMAL. Per stand-in whose host merchant leads an animal: one animal of this copy is kept at the
-- host animal's place: the one the facts module made for that count (C.facts.made, of the host animal's kind; it stands at the stable,
-- run lvA1), else none (nothing is made here: the count is the facts module's business). It is given a walk to the
-- end of the host merchant's way (type 17, as the stand-in; again every 2 s while it has no task) and put where the
-- host's animal is when off that animal's track in two lines (beyond 15 m at once). When the host's merchant is gone
-- (the animal delivered) it is left where it is: by the stable. Switch: Coop.m82lvanimal = false (friend console).
-- (lane 64, the repair rule) for the facts module: is the animal at this address one a stand-in leads, or a delivered
-- one this module pins? (the repair never takes such an animal)
function M.animalHeld(a)
  if not a then return false end
  for _, L in pairs(M.lv or {}) do if L.an and valid(L.an) and hex(L.an) == string.format("%X", math.tointeger(a) or a) then return true end end
  for _, rec in pairs(M.lvAnF or {}) do if rec.a and valid(rec.a) and hex(rec.a) == string.format("%X", math.tointeger(a) or a) then return true end end
  return false
end
-- (lane 89, round 6; research/.../lane_s21_89/design_leadnoregion.txt) for the facts module: a stand-in's animal made
-- with no region goes into its town at the host's count as a NEW unit (destroyUnit, then SpawnLivestock in the town, in
-- one call). Who holds the animal at address <a> is asked before it is taken out (a stand-in's led animal, a delivered
-- animal this module follows) ...
function M.animalHolders(a)
  local want = a and string.format("%X", math.tointeger(a) or a)
  local h = { lv = {}, anf = {} }
  if not want then return h end
  for _, L in pairs(M.lv or {}) do if L.an and valid(L.an) and hex(L.an) == want then h.lv[#h.lv + 1] = L end end
  for _, rec in pairs(M.lvAnF or {}) do if rec.a and valid(rec.a) and hex(rec.a) == want then h.anf[#h.anf + 1] = rec end end
  return h
end
-- ... and they take the new unit <v> (its walk is given at the next line, as after a put: a new end)
function M.animalRepoint(S, h, v)
  if not (h and valid(v)) then return end
  local hv = hex(v); M.lvAnUsed = M.lvAnUsed or {}; if hv then M.lvAnUsed[hv] = true end
  for _, L in ipairs(h.lv or {}) do L.an = v; L.anOff = 0; L.anWalkT = nil; L.anE = nil; stat(S, "m89anSwapped") end
  for _, rec in ipairs(h.anf or {}) do rec.a = v; rec.off = 0; rec.e = nil; rec.walkT = nil; rec.hold = nil; stat(S, "m89anSwapped") end
end
-- (lane 89, round 8; research/.../lane_s21_89/design_ownorder.txt) THIS COPY'S OWN ORDER'S ANIMAL. A player's order is
-- carried to every copy and each game makes its own merchant and its own led TOWN animal (lane 82). The host's FV line
-- comes before its TOWN line (lane 76's wait), so a stand-in and the facts module's animal for him were here first and
-- the own order's animal came as a second one (r7order: the unit list 403 against 402 for the whole walk). Now a
-- merchant of this copy that the module holds as none (however he came: the order applied here, this player's own
-- click, the LIVESTOCK replay, a trade of this copy's own game) and the town animal he leads are kept (M.ownLed); the
-- stand-in of a host merchant who leads an animal of that kind to the same building leads THIS animal: the facts
-- module's made one is taken out, and the own merchant too (one call; either order of arrival). Off: Coop.m89own = false.
local OWN_NEAR, OWN_KEEP = 4000, 30.0      -- cm: his animal within 40 m of him; s: an entry no stand-in took is dropped
local function ownBuilding(m)
  local okB, b = pcall(function() local ts = m.Tasks; if #ts < 1 then return nil end; local t = ts[1]; local x = t.finalBuilding; if not valid(x) then x = t.targetBuilding end; return x end)
  if okB and valid(b) then return b end
end
local function ownFits(key, E)
  local bt, bx, by = (key or ""):match("^(%d+),(%-?%d+),(%-?%d+)$"); bt, bx, by = tonumber(bt), tonumber(bx), tonumber(by)
  return bt ~= nil and bt == E.bt and math.abs(bx - E.bx) < 60 and math.abs(by - E.by) < 60
end
-- the merchants this module holds as none, and the town animal each leads (a resident of his building's region, of a
-- livestock kind, held by no stand-in, the nearest within OWN_NEAR); stale entries dropped (an own merchant step 1 of
-- onFV paired with the host's: his own game leads his animal)
function M.ownScan(S, clock)
  M.ownLed = M.ownLed or {}; M.ownNoAn = M.ownNoAn or {}
  local heldU, heldA = {}, {}
  for _, L in pairs(M.lv or {}) do
    if L.u and valid(L.u) then local a = hex(L.u); if a then heldU[a] = L end end
    if L.an and valid(L.an) then local a = hex(L.an); if a then heldA[a] = true end end
  end
  for _, rec in pairs(M.lvAnF or {}) do if rec.a and valid(rec.a) then local a = hex(rec.a); if a then heldA[a] = true end end end
  for a, t in pairs(M.lvPendGone or {}) do if clock - t < 3.0 then heldU[a] = true end end
  local known = {}
  for i = #M.ownLed, 1, -1 do
    local E = M.ownLed[i]
    local L = E.ma and heldU[E.ma]
    local alive = false; pcall(function() alive = valid(E.a) and not E.a.dead end)
    if not alive or clock - E.t > OWN_KEEP or (type(L) == "table" and L.puppet == false) then
      table.remove(M.ownLed, i); stat(S, type(L) == "table" and "m89ownPaired" or (alive and "m89ownOld" or "m89ownLost"))
    else
      if E.ma then known[E.ma] = true end
      heldA[E.aa] = true
    end
  end
  local lv = S.eng.livestockMerchants; local n = #lv
  for i = 1, n do
    local m = un(lv[i])
    local ma = valid(m) and hex(m)
    if ma and not heldU[ma] and not known[ma] then
      local b = ownBuilding(m)
      local okR, r = false, nil
      if b then okR, r = pcall(function() return b:getRegion() end) end
      if okR and valid(r) then
        local best, bd, br
        pcall(function()
          local p = m.realPos; local res = r.residents; local nr = #res
          for j = 1, nr do
            local u = un(res[j])
            if valid(u) then
              local ro = tonumber(u.currentUnitRole); local ua = hex(u)
              if ro and ro >= 9 and ro <= 22 and ro ~= 20 and ua and not heldA[ua] and not u.dead then
                local q = u.realPos; local d = (q.X - p.X) ^ 2 + (q.Y - p.Y) ^ 2
                if d < OWN_NEAR * OWN_NEAR and (not bd or d < bd) then best, bd, br = u, d, ro end
              end
            end
          end
        end)
        if best then
          local l = b:K2_GetActorLocation()
          local E = { m = m, ma = ma, a = best, aa = hex(best), role = br, bt = A.btype(b), bx = math.floor(l.X + 0.5), by = math.floor(l.Y + 0.5), r = r, t = clock }
          M.ownLed[#M.ownLed + 1] = E; heldA[E.aa] = true; known[ma] = true; stat(S, "m89ownSeen")
          log("merchants: this copy's own livestock merchant (unit id %d) leads a town animal of kind %d (unit id %d, %.0f m from him) to %d,%d,%d: kept for the stand-in of the host's merchant of that order", iid(m.UniqueID), br, iid(best.UniqueID), math.sqrt(bd) / 100, E.bt, E.bx, E.by)
        elseif not M.ownNoAn[ma] then
          M.ownNoAn[ma] = true; stat(S, "m89ownNoAnimal")
          log("merchants: this copy's own livestock merchant (unit id %d), held as none, leads no town animal within 40 m (yet)", iid(m.UniqueID))
        end
      end
    end
  end
end
-- the stand-in <L> (of the host's merchant <hid>) leads the own animal of entry <E>: the animal he led (one the facts
-- module made: with no region, or in the town) taken out, or a wait for one not made yet dropped; the own merchant
-- taken out (the stand-in holds the host's)
function M.ownGive(S, L, E, hid, why)
  local old = L.an
  local Fm = rawget(C, "facts")
  local took = "he had none yet"
  if old and valid(old) and hex(old) ~= E.aa then
    local okA, oa = pcall(function() return old:GetAddress() end)
    local hold = okA and M.animalHolders(oa) or { lv = { L }, anf = {} }
    M.animalRepoint(S, hold, E.a)
    local okG, gone = false, false
    if Fm and Fm.leadDropMade then okG, gone = pcall(Fm.leadDropMade, S, old, "this copy's own order brought the town's") end
    took = (okG and gone) and "his made animal taken out" or "his animal (not one the facts module made) left where it is"
  elseif Fm and Fm.leadWaitDropFor then pcall(Fm.leadWaitDropFor, E.r, E.role) end
  L.an = E.a; L.anTrk = L.anTrk or {}; L.anOff = 0; L.anWalkT = nil; L.anE = nil; L.ownLed = true
  M.lvAnUsed = M.lvAnUsed or {}; M.lvAnUsed[E.aa] = true
  local mg = "gone already"
  if E.m and valid(E.m) then
    local held = false
    for _, L2 in pairs(M.lv or {}) do if L2.u and valid(L2.u) and hex(L2.u) == E.ma then held = true end end
    if held then mg = "kept (a host merchant holds him)"
    else
      local uid = iid(E.m.UniqueID)
      local okD, e = pcall(function() S.eng:destroyUnit(E.m) end)
      mg = okD and string.format("(unit id %d) taken out", uid) or ("could not be taken out: " .. tostring(e))
      stat(S, okD and "m89ownMerchGone" or "m89ownMerchFail")
    end
  end
  stat(S, "m89ownGiven")
  log("merchants: the stand-in of the host's livestock merchant u%s leads this copy's own order's animal (kind %d, unit id %d; %s): %s; this copy's own merchant %s", tostring(hid), E.role, iid(E.a.UniqueID), tostring(why), took, mg)
end
-- the step, by state: own animals kept, each given to a stand-in of its kind and building that has none of his own
-- order yet; returns how many were given
function M.ownLead(S, why)
  -- (round 8, the advisor's read after r8fix2) OFF unless Coop.m89ownGive = true: it never fired in a game (r8fix2,
  -- l89r: no give), and it runs at a host line before onFV's step 1 pairs, so a friend's fresh own merchant could be
  -- handed to an earlier stand-in of the same kind and building; the undo (M.orderPost) and the pairing cover every
  -- case seen. Kept for a staged test.
  if C.m89ownGive ~= true then return 0 end
  if C.m89own == false or S.role ~= "friend" or C.hold or C.m58off or not valid(S.eng) then return 0 end
  M.ownScan(S, os.clock())
  local given = 0
  for i = #M.ownLed, 1, -1 do
    local E = M.ownLed[i]
    for hid, L in pairs(M.lv or {}) do
      local h = L.lastH
      if L.puppet and L.u and valid(L.u) and not L.ownLed and h and h.ax and h.arole == E.role and ownFits(h.bk, E) then
        table.remove(M.ownLed, i); M.ownGive(S, L, E, hid, why); given = given + 1; break
      end
    end
  end
  return given
end
-- (lane 89, round 8, after the control sitting r8ctl) THE HOST'S ORDER APPLIED HERE AFTER HIS MERCHANT'S LINE. The
-- host's order makes, in its call, the merchant and a NEW animal of the kind at the trade point (with no region); the
-- trade point's OLD animal joins the town about 3 s later with his task (type 41). The friend's line of the order comes
-- about 1.8 s after the host's FV line (lane 76's wait), so the stand-in and the facts module's animal stand for that
-- merchant here already, and this copy's own order then made its own merchant and its own new animal (r8ctl: "+7,15",
-- its animal in the town 0.6 s later, the unit list one or two long for 90 s; or "+7" alone, the merchant left with
-- no animal and taken out 1.7 s later). So the units the order made IN THAT CALL are taken out in that call when a
-- host merchant's line names that building: this copy is as before the call but for the order's own bookkeeping
-- (wealth, the town's wait for the next order), and the stand-in and his animal mirror the host's as for a rival's
-- trade (LEADNOREG). No host merchant of it here yet (his line late): nothing is taken (onFV's step 1 pairs the own
-- merchant when it comes). Off with Coop.m89own = false.
-- (lane 89, round 10; research/.../lane_s21_89/design_r10_ownorder.txt) <b>: the ordering building; the town's residents
-- before the call are noted too (pre.__res): an animal the call put into the town is taken out as the order's
-- (r10d order 2: the kept animal of an undo joined the town INSIDE BeginUpgrade, the undo skipped it as a resident
-- and took another pen horse out). Coop.m89preRes = false: the residents after the call are skipped, as before.
function M.orderPre(S, b)
  if C.m89own == false or S.role ~= "friend" then return nil end
  local t = {}
  local ok = pcall(function() local arr = S.eng.unitArr; local n = #arr; for i = 1, n do local u = un(arr[i]); local a = valid(u) and hex(u); if a then t[a] = true end end end)
  if ok and C.m89preRes ~= false and b and valid(b) then
    local res = {}
    local okR = pcall(function() local r = b:getRegion(); local rs = r.residents; local nr = #rs; for j = 1, nr do local x = un(rs[j]); local a = valid(x) and hex(x); if a then res[a] = true end end end)
    if okR then t.__res = res end
  end
  return ok and t or nil
end
-- (lane 89, round 10) <always>: the call was this copy's own order's line back from the host (its own game did not carry
-- the order out: coop_town.lua's block): the call's units go whether or not a host merchant of that building stands
-- here yet (his line can come after; his stand-in and the facts module's animal then mirror him). And for the host's
-- order too (Coop.m89undoAlways ~= false): round 8 kept them when the host's merchant's line was late, and then each
-- game carried its own order out, each to its own spot (r10d: the spots of the two copies up to 6 m apart, about 3 s
-- of the merchant's walk at speed 1, either way round). Coop.m89undoAlways = false and no <always>: as before.
function M.orderPost(S, b, pre, why, always)
  if not pre or C.m89own == false or S.role ~= "friend" or not valid(b) then return 0 end
  local key; pcall(function() local l = b:K2_GetActorLocation(); key = { bt = A.btype(b), bx = math.floor(l.X + 0.5), by = math.floor(l.Y + 0.5) } end)
  local new = {}
  pcall(function() local arr = S.eng.unitArr; local n = #arr; for i = 1, n do local u = un(arr[i]); local a = valid(u) and hex(u); if a and not pre[a] then new[#new + 1] = u end end end)
  local hid
  if key then for id, L in pairs(M.lv or {}) do if L.puppet ~= false and L.lastH and ownFits(L.lastH.bk, key) then hid = id; break end end end
  if not hid and #new > 0 and (always or C.m89undoAlways ~= false) then
    hid = "-"; stat(S, always and "m89orderOwnUndo" or "m89orderUndoNoHost")
    log("merchants: %s: no host merchant of that building here yet: the %d unit(s) this copy's own game made in the call go all the same (his line comes: his stand-in and the facts module's animal then stand for him)", tostring(why), #new)
  end
  if not hid then
    if #new > 0 then stat(S, "m89orderKept"); log("merchants: %s: %d unit(s) made by this copy's own order; no host merchant of that building here yet (his line comes: his own merchant is paired then)", tostring(why), #new) end
    return 0
  end
  -- (r8fix) WHICH UNITS GO. The order TAKES the trade point's old animal of its kind (out of the point's stock) and puts
  -- a NEW one into the stock in the call. r8fix order 1 took the merchant and the new one out: the taken old ox stood
  -- on at the point out of its stock, the friend's next own order took it again and put no new one in: one ox short
  -- of the host's for the rest of the sitting. So the merchant and the TAKEN animal go (the nearest of the new one's
  -- kind within 40 m of him that this call did not make, no stand-in leads, the facts module did not make and no town
  -- counts), and the new one stays in the stock (as the host's new one stays in its point's). No new animal in the
  -- call (the order took one of no point's stock, e.g. the stand-in's own): the merchant alone goes.
  local merch, fresh = {}, {}
  for _, u in ipairs(new) do
    local ro = tonumber(u.currentUnitRole) or -1
    if ro == 7 then merch[#merch + 1] = u elseif ro >= 9 and ro <= 22 and ro ~= 20 then fresh[#fresh + 1] = { u = u, ro = ro } end
  end
  local takenU = {}
  if #fresh > 0 and #merch > 0 then
    local skip = {}
    for _, u in ipairs(new) do local a = hex(u); if a then skip[a] = true end end
    for _, L in pairs(M.lv or {}) do if L.an and valid(L.an) then local a = hex(L.an); if a then skip[a] = true end end end
    for _, rec in pairs(M.lvAnF or {}) do if rec.a and valid(rec.a) then local a = hex(rec.a); if a then skip[a] = true end end end
    local Fm = rawget(C, "facts"); if Fm and type(Fm.made) == "table" then for _, m in ipairs(Fm.made) do if type(m) == "table" and m.u and valid(m.u) then local a = hex(m.u); if a then skip[a] = true end end end end
    -- (lane 89, round 10) the town's residents BEFORE the call (an animal the call put into the town is the order's)
    local resNow = {}
    pcall(function() local r = b:getRegion(); local res = r.residents; local nr = #res; for j = 1, nr do local x = un(res[j]); local a = valid(x) and hex(x); if a then resNow[a] = true end end end)
    local resSkip = (C.m89preRes ~= false and type(pre.__res) == "table") and pre.__res or resNow
    for a in pairs(resSkip) do skip[a] = true end
    local okP, mp = pcall(function() local q = merch[1].realPos; return { q.X, q.Y } end)
    for _, f in ipairs(fresh) do
      local best, bd, at
      local okF, fp = pcall(function() local q = f.u.realPos; return { q.X, q.Y } end)
      if okP and mp then
        pcall(function()
          local arr = S.eng.unitArr; local n = #arr
          for i = 1, n do
            local x = un(arr[i]); local a = valid(x) and hex(x)
            if a and not skip[a] and tonumber(x.currentUnitRole) == f.ro and not x.dead then
              local q = x.realPos; local d = (q.X - mp[1]) ^ 2 + (q.Y - mp[2]) ^ 2
              -- (lane 89, round 10) the order puts the animal it takes at the new one's spot (r10d: 9 of 9 applies and
              -- pumps but one): the one standing there (within 1 m) is taken first, else the nearest to him as before
              local here = C.m89preRes ~= false and okF and fp and ((q.X - fp[1]) ^ 2 + (q.Y - fp[2]) ^ 2) < 100 * 100
              if d < OWN_NEAR * OWN_NEAR and (here and not at or ((here or not at) and (not bd or d < bd))) then best, bd = x, d; at = at or here end
            end
          end
        end)
      end
      if best then
        local ba = hex(best) or "-"
        skip[ba] = true; takenU[#takenU + 1] = best
        if resNow[ba] then stat(S, "m89orderTakenJoined") end   -- it had joined the town in the call
      else stat(S, "m89orderNoTaken") end
    end
  end
  local out = {}
  local function drop(u, what)
    local uid, ro = iid(u.UniqueID), tonumber(u.currentUnitRole) or -1
    local okD = pcall(function() S.eng:destroyUnit(u) end)
    out[#out + 1] = string.format("%s %d (kind %d)%s", what, uid, ro, okD and "" or " NOT taken out")
    stat(S, okD and "m89orderUndone" or "m89orderUndoFail")
  end
  for _, u in ipairs(merch) do drop(u, "merchant") end
  for _, u in ipairs(takenU) do drop(u, "the point's animal his order took") end
  local kept = {}; for _, f in ipairs(fresh) do kept[#kept + 1] = string.format("%d (kind %d)", iid(f.u.UniqueID), f.ro) end
  log("merchants: %s %s: taken out: %s; the point's new animal kept: %s", tostring(why), hid == "-" and "(no host merchant of that building here yet)" or ("while the host's livestock merchant u" .. tostring(hid) .. " of that building stands here"), #out > 0 and table.concat(out, ", ") or "none", #kept > 0 and table.concat(kept, ", ") or "none")
  return #out
end
-- (lane 89, round 8, r8ctl order 2: the friend's own order, its merchant paired with the host's at 0 m) the town of the
-- building his line names counts his animal when his own game brings it, the host's a moment apart: the facts module's
-- take-back of that kind waits (its 10 s merchant guard, F.merchHold), as for an animal made with a stand-in (r8ctl:
-- "6 here, 5 on the host: one made here before is taken out", made again 1.36 s later)
function M.ownHold(S, h)
  if C.m89own == false or not (h and h.arole and h.bk and h.bk ~= "-") then return end
  local Fm = rawget(C, "facts"); if not (Fm and Fm.merchHold) then return end
  local _, bb = findBuilding(S, h.bk, h.x, h.y)
  if bb then pcall(function() local r = bb:getRegion(); if valid(r) then Fm.merchHold(r, h.arole) end end) end
end
-- (lane 64, the repair rule) does any building's animals list hold this animal? (animalAssignedTo is its WORKPLACE:
-- sittings l64rp1 and l64rp2; a made animal housed in a stable has none)
local function housed(S, u)
  local a = hex(u); if not a then return false end
  local found = false
  pcall(function()
    local arr = S.eng.buildingArr; local n = #arr
    for i = 1, n do
      local b = un(arr[i])
      if valid(b) then
        local okL, l = pcall(function() return b.animals end)
        if okL and l then local m = #l; for j = 1, m do local v = un(l[j]); if valid(v) and hex(v) == a then found = true; return end end end
      end
    end
  end)
  return found
end
-- (lane 82d) for the facts module: where to make an animal of this kind, when a stand-in's host merchant leads one and
-- this copy has none for him yet (nil otherwise)
-- (lane 64, the oxen of l82r) ... and only for the region of the building he leads it to (<r>, with <S>): the facts
-- module asked for an ox of the player's town while a rival's merchant led one to the rival's stable (l82r: the
-- town's make 1 s before his stand-in was made), and the town's ox would have stood at his place by the map's edge. A
-- building that cannot be found by its key gives no place (the animal is made beside one of its kind, as before).
-- (lane 83, round 8) for the facts module: is a host livestock merchant leading an animal of <role> into region <r>
-- whose stand-in this copy has not made yet (while his tries last)? Then his animal is made with him (the stand-in).
function M.leadPending(role, r, S)
  if C.m83pair == false or C.m82lvanimal == false then return false end
  local want = valid(r) and hex(r) or nil; if not want then return false end
  for _, L in pairs(M.lv or {}) do
    local h = L.lastH
    -- (round 10) a merchant whose line has not named his animal yet holds every livestock kind of that region during his
    -- stand-in's wait (LV_NAMEWAIT): his animal is made with him
    if h and (h.ax and h.arole == role or (not h.ax and os.clock() - (L.seenT or 0) < LV_NAMEWAIT + 0.5)) and not L.u and lvTriesLeft(L) and os.clock() - (L.lastT or -100) <= 2.0 and h.bk and h.bk ~= "-" then
      local _, b = findBuilding(S, h.bk, h.x, h.y)
      local fit = false
      if b then pcall(function() local rb = b:getRegion(); fit = valid(rb) and hex(rb) == want end) end
      if fit then return true end
    end
  end
  return false
end
function M.leadPlace(role, r, S)
  if C.m82lvanimal == false then return nil end
  local want = (r ~= nil and S ~= nil) and (valid(r) and hex(r) or false) or nil
  if want == false then return nil end
  for _, L in pairs(M.lv or {}) do
    local h = L.lastH
    if L.puppet ~= false and h and h.ax and h.arole == role and not (L.an and valid(L.an)) and os.clock() - (L.lastT or -100) <= 2.0 then
      local fit = want == nil
      if want and h.bk and h.bk ~= "-" then
        local _, b = findBuilding(S, h.bk, h.x, h.y)
        if b then pcall(function() local rb = b:getRegion(); fit = valid(rb) and hex(rb) == want end) end
      end
      if fit then return { X = h.ax + 0.0, Y = h.ay + 0.0, Z = h.az + 0.0 } end
      stat(S, "m64leadOtherRegion")
    end
  end
  return nil
end
local function lvAnimal(S, L, h, clock, held)
  local a = L.an
  if a and not valid(a) then a = nil; L.an = nil end
  if not a then
    -- (run lvC1, advisor) only an animal the facts module made IN THE REGION OF THE BUILDING the host's merchant goes
    -- to, with no home building yet, never one an earlier merchant of this world led (a delivered animal stays in the
    -- facts module's list)
    local F = rawget(C, "facts"); local list = F and F.made
    if type(list) ~= "table" then stat(S, "m82lvAnNone"); return end
    -- (lane 64, the lead's call of 2026-11-21, lane 82's open hole) the region of the building the line names, and only
    -- of that one (findBuilding's second return: its first is any building when the named one is not found); a line
    -- with no building ("-"): the region at the end of his way; no region known: no made animal is taken (one of
    -- another town's count would be led off and stand at the buyer's stable)
    local reg
    if h.bk ~= "-" then
      if h.bk:match("^(%d+),") then local _, b = findBuilding(S, h.bk, h.x, h.y); if b then pcall(function() local r = b:getRegion(); if valid(r) then reg = hex(r) end end) end end
    elseif h.tx and h.ty then
      pcall(function() local r = S.eng:getRegionByPos({ X = h.tx + 0.0, Y = h.ty + 0.0, Z = (h.tz or 0) + 0.0 }, false); if valid(r) then reg = hex(r) end end)
    end
    if not reg and C.m64lvAnRegion ~= false then stat(S, "m64lvAnNoRegion"); stat(S, "m82lvAnNone"); return end
    M.lvAnUsed = M.lvAnUsed or {}
    for i = #list, 1, -1 do
      local m = list[i]
      if type(m) == "table" and m.role == h.arole and valid(m.u) then
        local ad = hex(m.u)
        local okD, fit = pcall(function() return not m.u.dead and not valid(m.u.animalAssignedTo) and (not reg or (valid(m.r) and hex(m.r) == reg)) end)
        if okD and fit and C.m64lvAnHoused ~= false and housed(S, m.u) then fit = false end   -- (lane 64) one a stable houses is the town's, not his
        if ad and not held[ad] and not M.lvAnUsed[ad] and okD and fit then a = m.u; break end
      end
    end
    if not a then stat(S, "m82lvAnNone"); return end
    L.an = a; L.anTrk = {}; L.anOff = 0; L.anWalkT = nil; L.anE = nil
    M.lvAnUsed[hex(a) or "-"] = true
    stat(S, "m82lvAnTaken")
    log("merchants: the host's livestock merchant u%s leads an animal: this copy's animal unit id %d (made by the facts module%s) is kept at its place", h.id, iid(a.UniqueID), reg and " in his building's region" or "")
  end
  local ad = hex(a); if ad then held[ad] = true end
  trackPush(L.anTrk, h.ax, h.ay, clock)
  local okP, p = pcall(function() local q = a.realPos; return { q.X, q.Y } end)
  if not (okP and p) then return end
  local d = M.trackDist(L.anTrk, p[1], p[2], clock)
  stat(S, d < 200 and "m82lvAd2" or (d < 500 and "m82lvAd5" or (d < 1000 and "m82lvAd10" or "m82lvAdfar")))
  L.anOff = d > PUT and (L.anOff or 0) + 1 or 0
  local idle = true; pcall(function() idle = #a.Tasks == 0 end)
  -- (run lvC1) the walk of the first line went to the host's FIRST end (the trade point, 8 m off): after each put the
  -- animal walked BACK to it at full pace. Now: a new end of the host's way gives a new walk, and a put keeps the way
  -- (PathPoint set) or gives a new walk.
  local newEnd = not L.anE or (h.tx - L.anE[1]) ^ 2 + (h.ty - L.anE[2]) ^ 2 >= 50 * 50
  if L.anOff >= 2 or d > PUT_SEEN then
    L.anOff = 0
    local okW = pcall(function() a.realPos = { X = h.ax, Y = h.ay, Z = h.az }; a:K2_SetActorLocation({ X = h.ax, Y = h.ay, Z = h.az }, false, {}, true) end)
    stat(S, okW and "m82lvAnPut" or "m82lvAnPutFail")
    if not idle and not newEnd and alignWay(a, h.ax, h.ay) then stat(S, "m82lvAnAlign") else idle = true end
  elseif not idle and not newEnd then
    -- (lane 82, runs lvE7 and lvE8, the same game case, measured on the wire: with this catch-up after one line every
    -- 0.5 s the led animal was over 3 m in 45 of 369 readings, with 0.2.7's every 1 s after two lines in 8 of 361:
    -- each put stalls it while its way is found. Back to 0.2.7's; the delivered animal keeps 0.5 s after one line.)
    L.anSt = L.anSt or {}; catchUp(S, L.anSt, a, p[1], p[2], h.ax, h.ay, h.az, clock, "m82lvAnCatch", 1.0, 2)
  end
  if newEnd or (idle and clock - (L.anWalkT or -100) >= 1.0) then
    L.anWalkT = clock
    local okT = pcall(function() a:setTask(lvWalk(h.tx, h.ty, h.tz)) end)
    local now = false; pcall(function() now = #a.Tasks > 0 end)
    if okT and now then L.anE = { h.tx, h.ty }; stat(S, "m82lvAnWalk") else stat(S, "m82lvAnWalkFail") end
  end
end
-- (lane 82c) one animal of this copy kept on the track of a host animal that is named with its place and its way's end
-- (rec = { a = unit, trk = {}, off = n, e = end given }, A = { ax, ay, az, tx, ty, tz }): off the 2.5 s track in two
-- lines (15 m at once): put, its way kept or a new walk; a new end of the host animal's way: a new walk to it.
function M.animalFollow(S, rec, Aa, clock)
  local a = rec.a
  if not valid(a) then return end
  trackPush(rec.trk, Aa.ax, Aa.ay, clock)
  local okP, p = pcall(function() local q = a.realPos; return { q.X, q.Y } end)
  if not (okP and p) then return end
  local d = M.trackDist(rec.trk, p[1], p[2], clock)
  stat(S, d < 200 and "m82lvAAd2" or (d < 500 and "m82lvAAd5" or (d < 1000 and "m82lvAAd10" or "m82lvAAdfar")))
  rec.off = d > PUT and (rec.off or 0) + 1 or 0
  local idle = true; pcall(function() idle = #a.Tasks == 0 end)
  local newEnd = not rec.e or (Aa.tx - rec.e[1]) ^ 2 + (Aa.ty - rec.e[2]) ^ 2 >= 50 * 50
  if rec.off >= 2 or d > PUT_SEEN then
    rec.off = 0
    local okW = pcall(function() a.realPos = { X = Aa.ax, Y = Aa.ay, Z = Aa.az }; a:K2_SetActorLocation({ X = Aa.ax, Y = Aa.ay, Z = Aa.az }, false, {}, true) end)
    stat(S, okW and "m82lvAAPut" or "m82lvAnPutFail")
    if not idle and not newEnd and alignWay(a, Aa.ax, Aa.ay) then stat(S, "m82lvAnAlign") else idle = true end
  elseif not idle and not newEnd then
    rec.st = rec.st or {}; catchUp(S, rec.st, a, p[1], p[2], Aa.ax, Aa.ay, Aa.az, clock, "m82lvAACatch", 0.5, 1)
  end
  local far = (Aa.tx - Aa.ax) ^ 2 + (Aa.ty - Aa.ay) ^ 2 >= 100 * 100        -- (the host's stands at its end: no walk)
  -- (lane 82d) THE HOST'S ANIMAL STANDS. Run lvE3: after the delivery the host's mule stood (no task) while this copy's
  -- slid off on its own at 6.5 m/s with no task (its game moving it towards its new building); each put brought it
  -- back and it slid off again (85 readings over 3 m in 90 s). Now, while the host's stands, this copy's is given a
  -- walk to the host animal's place (a stop there), again whenever it is over 1 m off, at most every second.
  -- (lane 82d, run lvE4) That walk, given again and again, sent it on paths of its own around the spot (8 to 41
  -- points), and this copy's game made it wander near its building while the host's stood: up to 4 m. Now the walk
  -- is given once, when the host's stops; from then until it walks again, the tick pins this copy's at the host
  -- animal's place (put when over 1 m off: M.lvSweep).
  if not far then
    rec.e = nil
    if not rec.hold then
      local okT = pcall(function() a:setTask(lvWalk(Aa.ax, Aa.ay, Aa.az)) end)
      stat(S, okT and "m82lvAAHold" or "m82lvAnWalkFail")
    end
    rec.hold = { Aa.ax, Aa.ay, Aa.az, clock }
  else rec.hold = nil end
  if far and (newEnd or (idle and clock - (rec.walkT or -100) >= 1.0)) then
    rec.walkT = clock
    local okT = pcall(function() a:setTask(lvWalk(Aa.tx, Aa.ty, Aa.tz)) end)
    local now = false; pcall(function() now = #a.Tasks > 0 end)
    if okT and now then rec.e = { Aa.tx, Aa.ty }; stat(S, "m82lvAAWalk") else stat(S, "m82lvAnWalkFail") end
  end
end
local function onFV(S, w)
  if C.hold or C.m58off or S.replay then return end
  if not (valid(S.eng) and valid(S.p1)) or os.clock() - (S.worldT or 0) < M.early() then return end
  local clock = os.clock()
  local age
  if C.men and C.men.lineLag then age = C.men.lineLag(w[2], 0.4)
  else age = (A.now() - (tonumber(w[2]) or A.now())); if age ~= age or age < 0 then age = 0 elseif age > 0.4 then age = 0.4 end end
  local host = {}
  for e in (w[4] or ""):gmatch("[^;]+") do
    local id, x, y, z, tx, ty, tz, vx, vy, bk, ak = e:match("^(%d+):(%-?%d+),(%-?%d+),(%-?%d+):(%-?%d+),(%-?%d+),(%-?%d+):(%-?%d+),(%-?%d+):([^:]+):([^:]+)$")
    if id then
      local h = { id = id, x = tonumber(x) + tonumber(vx) * age, y = tonumber(y) + tonumber(vy) * age, z = tonumber(z), tx = tonumber(tx), ty = tonumber(ty), tz = tonumber(tz), bk = bk, vx = tonumber(vx), vy = tonumber(vy) }
      local ax, ay, az, ar = ak:match("^(%-?%d+),(%-?%d+),(%-?%d+),(%d+)$")
      if ax then h.ax, h.ay, h.az, h.arole = tonumber(ax) + tonumber(vx) * age, tonumber(ay) + tonumber(vy) * age, tonumber(az), tonumber(ar) end
      host[#host + 1] = h
    end
  end
  local hostA = {}
  for e in (w[4] or ""):gmatch("[^;]+") do
    local mid, ax, ay, az, ar, tx, ty, tz = e:match("^A(%d+):(%-?%d+),(%-?%d+),(%-?%d+),(%d+):(%-?%d+),(%-?%d+),(%-?%d+)$")
    if mid then hostA[#hostA + 1] = { id = mid, ax = tonumber(ax), ay = tonumber(ay), az = tonumber(az), arole = tonumber(ar), tx = tonumber(tx), ty = tonumber(ty), tz = tonumber(tz) } end
  end
  local here = {}
  local okL = pcall(function() local lv = S.eng.livestockMerchants; local n = #lv; for i = 1, n do local u = un(lv[i]); if valid(u) then here[#here + 1] = u end end end)
  if not okL then return end
  M.lv = M.lv or {}
  M.lvHost, M.lvHere = #host, #here
  -- whom the ids hold; a held merchant that is gone (the game took him: he arrived, or his order could not be paid)
  local held = {}
  -- (lane 82c) session l82g: the game took a stand-in off its livestockMerchants list while his handle stayed valid;
  -- he was walked on (91 walks) and made again only 45 s later (the M line 1/0 past 3 s 8 times). A held merchant
  -- that is not on the engine's list is gone.
  local onList = {}; for _, u in ipairs(here) do local a = hex(u); if a then onList[a] = true end end
  -- (lane 89, round 11) how he lived: his age, the last put or give and how long before, his walk and its end (read
  -- before he is taken out)
  local function lifeOf(L)
    if not L.puppet or C.m89lvLog == false then return "" end
    local okI, s = pcall(function()
      local q = L.u.realPos; local nt, np = #L.u.Tasks, #L.u.Path
      return string.format("; %.2f s after he was made (try %d); last: %s, %.2f s before; his walk %s%s; tasks %d, path %d", clock - (L.madeT or clock), L.madeN or 0, L.act and L.act[1] or "-", L.act and (clock - L.act[2]) or -1,
        tostring(L.wk or "?"), L.wt and string.format(" ending %.0f cm from him", math.sqrt((q.X - L.wt[1]) ^ 2 + (q.Y - L.wt[2]) ^ 2)) or "", nt, np)
    end)
    return okI and s or ""
  end
  for hid0, L in pairs(M.lv) do
    if L.u and valid(L.u) and not onList[hex(L.u) or "-"] then
      local life = lifeOf(L)
      if L.puppet then pcall(function() S.eng:destroyUnit(L.u) end) end
      log("merchants: the %s of the host's livestock merchant%s is off this copy's livestock merchant list (unit id %d): taken as gone%s", L.puppet and "stand-in" or "own merchant", C.m89lvLog ~= false and (" u" .. tostring(hid0)) or "", iid(L.u.UniqueID), life)
      stat(S, "m82lvOffList"); L.u = false
    elseif L.u and not valid(L.u) and L.puppet and C.m89lvLog ~= false then
      log("merchants: the stand-in of the host's livestock merchant u%s is gone from this copy's world (the game took him; last: %s, %.2f s before; his walk %s)", tostring(hid0), L.act and L.act[1] or "-", L.act and (clock - L.act[2]) or -1, tostring(L.wk or "?"))
    end
    if L.u == false or (L.u and not valid(L.u)) then L.u = nil; L.goneT = clock; L.offE = L.e; L.e = nil; L.wt = nil; L.wk = nil; if L.puppet then stat(S, "m82lvStandInEnded") end end
    if L.u then local a = hex(L.u); if a then held[a] = true end end
    if L.an and valid(L.an) then local a = hex(L.an); if a then held[a] = true end end
  end
  for a, t in pairs(M.lvPendGone or {}) do if clock - t < 3.0 then held[a] = true end end   -- (round 12) a stand-in whose take-out the ledger holds is no one's own
  -- (lane 89, round 8) this copy's own order's animal to a stand-in that is here already (design_ownorder.txt)
  if C.m89own ~= false then local okO, g = pcall(M.ownLead, S, "a line of the host's"); if not okO then stat(S, "m89ownErr"); M.ownErr = tostring(g) end end
  local cam = camera(S, clock)
  for _, h in ipairs(host) do
    local L = M.lv[h.id]; if not L then L = { seenT = clock, trk = {} }; M.lv[h.id] = L end
    L.lastT = clock
    L.hp = { h.x, h.y, h.z, h.vx, h.vy, clock }      -- (82c: the host's place of this line, moved on by the tick while his way is found)
    L.lastH = h
    trackPush(L.trk, h.x, h.y, clock)
    if not L.u then
      -- 1 this copy's own merchant of the same order
      local best, bd
      for _, u in ipairs(here) do
        local a = hex(u)
        if a and not held[a] and valid(u) then      -- (lane 89, round 8: not one M.ownGive took out in this call)
          local okP, d = pcall(function() local q = u.realPos; return (q.X - h.x) ^ 2 + (q.Y - h.y) ^ 2 end)
          if okP and d < LV_NEAR * LV_NEAR and (not bd or d < bd) then best, bd = u, d end
        end
      end
      if best then
        L.u = best; L.puppet = false; held[hex(best)] = true; stat(S, "m82lvOwn")
        log("merchants: the host's livestock merchant u%s is this copy's own (unit id %d, %.0f m from the host's): no stand-in is made", h.id, iid(best.UniqueID), math.sqrt(bd) / 100)
        if h.ax and h.arole then L.holdK = h.arole; pcall(M.ownHold, S, h) end     -- (lane 89, round 8: the take-back waits)
      -- (lane 64, the lead's list of the night, item 4) a stand-in the game took away at his walk's end while the host's
      -- merchant stood at his way's end (handing over at the stable), when the host's merchant has a new way since: made
      -- again at this line, not after LV_REMAKE. l64pin20: made with a walk of 0 m, taken away 1.7 s later, made again
      -- 2.7 s after that when the host's walked off (642 m): the count 0 here, 1 on the host, past 3 s (section M).
      -- l64pin19 the same with a walk of 4.7 m. A host merchant whose way end is where it was waits LV_REMAKE as before.
      -- (lane 83, round 11) LV_FAST only when his line names his building too: a line of the host's spawn tick can name
      -- his animal before his task has a building ("-"); his animal then has no region here and would come apart (from
      -- the facts module), so he waits as one whose animal is not named, and goes with it at the first line naming both
      -- (lane 89, round 11) one the game took while this line still names the host's merchant: made again at once
      -- (LV_FASTWAIT), at most LV_FASTN times (l89v: the remake waited for the host's new way, 1.8 s with 0 here)
      -- (lane 89, round 13) THE REMAKE BOUND (see LV_REGAP): with it, no fast-remake cap and no LV_REMAKE wait after a take
      elseif C.m73lvspawn ~= false and not (L.pendT and clock - L.pendT < (lvBound() and LV_PENDMAX or 3.0)) and clock - L.seenT >= ((h.ax and (h.bk ~= "-" or C.m83fastBk == false) and C.m83fast ~= false) and LV_FAST or (C.m83fast ~= false and LV_NAMEWAIT or LV_AFTER)) and lvTriesLeft(L) and (clock - (L.goneT or -100) >= LV_REMAKE
          or (C.m64lvNewWay ~= false and L.offE and clock - (L.goneT or -100) >= LV_EVERY and (h.tx - L.offE[1]) ^ 2 + (h.ty - L.offE[2]) ^ 2 >= LV_NEWWAY * LV_NEWWAY)
          or (lvBound() and L.goneT and clock - (L.madeT or -100) >= LV_REGAP)
          or (C.m89lvLife ~= false and not lvBound() and L.goneT and clock - L.goneT >= LV_FASTWAIT and (L.fastN or 0) < LV_FASTN)) then
        local early = L.goneT and clock - L.goneT < LV_REMAKE
        local nw = C.m64lvNewWay ~= false and L.offE and (h.tx - L.offE[1]) ^ 2 + (h.ty - L.offE[2]) ^ 2 >= LV_NEWWAY * LV_NEWWAY
        if L.goneT and lvBound() then
          L.reN = (L.reN or 0) + 1; stat(S, "m89lvBoundRemake"); if early then stat(S, "m89lvFastRemake") end
          if nw then stat(S, "m64lvNewWay") end
          log("merchants: the host's livestock merchant u%s still named %.2f s after the game took his stand-in: made again now (remake %d, his last make %.2f s ago; the remake bound)", tostring(h.id), clock - L.goneT, L.reN, clock - (L.madeT or clock))
        elseif early and nw then stat(S, "m64lvNewWay")
        elseif early and C.m89lvLife ~= false then
          L.fastN = (L.fastN or 0) + 1; stat(S, "m89lvFastRemake")
          log("merchants: the host's livestock merchant u%s still named %.2f s after the game took his stand-in: made again now (fast remake %d of %d)", tostring(h.id), clock - L.goneT, L.fastN, LV_FASTN)
        end
        -- (lane 83, round 12) the make below runs now, or, held by the frame ledger (coop_frames.lua), in the tick the
        -- rest of the host's frame that made him is here too (l83r29a: his pair 0.11 s, the brigands of the same host
        -- frame 0.52 s after it; the list one length the host never had); held, he counts as made (L.pendT)
        local function doMake(h, clock)
        -- 2 a stand-in: the game's own spawn and, in the same call, a walk to the end of the host's way
        L.madeN = (L.madeN or 0) + 1
        local b = findBuilding(S, h.bk ~= "-" and h.bk or nil, h.x, h.y)
        local v, why
        if not b then why = "no building here to make him at"
        else
          local okS, nu = pcall(function() return S.eng:spawnLivestockMerchant(b) end)
          v = okS and un(nu); if not valid(v) then v = nil; why = "spawnLivestockMerchant gave nothing (" .. (okS and "no unit" or tostring(nu)) .. ")" end
        end
        if v then
          local lx, ly = h.x + h.vx * LV_LEAD, h.y + h.vy * LV_LEAD
          pcall(function() v.realPos = { X = lx, Y = ly, Z = h.z }; v:K2_SetActorLocation({ X = lx, Y = ly, Z = h.z }, false, {}, true) end)
          L.u = v; L.puppet = true; L.held = nil; L.spd0 = nil; L.madeT = clock; L.stallLog = nil
          local okT, eT = lvGive(S, L, v, h)
          L.offE = nil; L.giveT = clock; L.off = 0; local a = hex(v); if a then held[a] = true end
          stat(S, "m73lvMade")
          -- (lane 89, round 8) this copy's own order's animal of his kind and building, when one waits, is his (no
          -- animal is made for him then; design_ownorder.txt)
          if C.m89own ~= false then local okO, g = pcall(M.ownLead, S, "his stand-in made"); if not okO then stat(S, "m89ownErr"); M.ownErr = tostring(g) end end
          -- (lane 83, round 8) his animal in the same tick, in the region of the building he leads it to (the rule of
          -- leadPlace); the facts module stands back for it (M.leadPending). No building there: left to the facts module
          if h.ax and h.arole and not (L.an and valid(L.an)) and C.m83pair ~= false then
            local FA = rawget(C, "facts"); local reg
            if h.bk ~= "-" then local _, bb = findBuilding(S, h.bk, h.x, h.y); if bb then pcall(function() local rr = bb:getRegion(); if valid(rr) then reg = rr end end) end end
            -- one the facts module made already for this count (free, of his kind, in that region: lvAnimal's rule) is
            -- his; only when there is none is one made (no second animal)
            local an, ready
            if reg and FA and type(FA.made) == "table" then
              local rh = hex(reg); M.lvAnUsed = M.lvAnUsed or {}
              for i = #FA.made, 1, -1 do
                local m = FA.made[i]
                if type(m) == "table" and m.role == h.arole and valid(m.u) then
                  local ad = hex(m.u)
                  local okD, fit = pcall(function() return not m.u.dead and not valid(m.u.animalAssignedTo) and valid(m.r) and hex(m.r) == rh end)
                  -- (lane 64, the repair rule, as in lvAnimal) one a stable houses is the town's, not his: its animals
                  -- list holds it (animalAssignedTo is its workplace)
                  if okD and fit and C.m64lvAnHoused ~= false and housed(S, m.u) then fit = false end
                  if ad and not held[ad] and not M.lvAnUsed[ad] and okD and fit then an = m.u; ready = true; break end
                end
              end
            end
            if not an then an = reg and FA and FA.makeAnimal and FA.makeAnimal(S, reg, h.arole, { X = h.ax + 0.0, Y = h.ay + 0.0, Z = h.az + 0.0 }) end
            if ready then stat(S, "m83pairTookMade") end
            if an then
              L.an = an; L.anTrk = {}; L.anOff = 0; L.anWalkT = nil; L.anE = nil
              M.lvAnUsed = M.lvAnUsed or {}; M.lvAnUsed[hex(an) or "-"] = true; held[hex(an) or "-"] = true
              stat(S, "m83pairMade")
            else stat(S, reg and "m83pairFailed" or "m83pairNoRegion") end
          end
          log("merchants: the host's livestock merchant u%s has none here: a stand-in made (unit id %d, try %d) at the host's place %d,%d, walking to %d,%d (%s%s)", h.id, iid(v.UniqueID), L.madeN, math.floor(h.x), math.floor(h.y),
              math.floor(h.tx), math.floor(h.ty), okT and "walk given" or ("walk NOT given: " .. tostring(eT)), L.held and "; that end is where he stands: held there" or "")
        else
          L.failN = (L.failN or 0) + 1; L.failT = os.clock()   -- (lane 89, round 13: with the remake bound LV_TRIES counts these only; round 14: and when)
          stat(S, "m73lvSpawnFail"); log("merchants: the host's livestock merchant u%s has none here and no stand-in could be made: %s (try %d of %d%s)", h.id, tostring(why), lvBound() and L.failN or L.madeN, LV_TRIES, lvBound() and " failed makes" or "")
        end
        end   -- doMake
        local Fr = rawget(C, "frames")
        local adds = { [7] = 1 }; if h.ax and h.arole and C.m83pair ~= false then adds[h.arole] = (adds[h.arole] or 0) + 1 end
        local id0 = h.id
        if C.m83frames ~= false and Fr and Fr.hold and Fr.hold(adds, nil, function(c2)
              if M.lv and M.lv[id0] == L and L.pendT and not L.u then L.pendT = nil; doMake(L.lastH or h, c2) else L.pendT = nil end
            end, "stand-in u" .. tostring(id0)) then
          L.pendT = clock; stat(S, "m83frameHeld")
        else doMake(h, clock) end
      end
    elseif L.u then
      local u = L.u
      if L.puppet == false and h.ax and h.arole and L.holdK ~= h.arole then L.holdK = h.arole; pcall(M.ownHold, S, h) end   -- (lane 89, round 8: his animal named after the pairing)
      local okP, p = pcall(function() local q = u.realPos; return { q.X, q.Y } end)
      if okP and p then
        local d2 = (p[1] - h.x) ^ 2 + (p[2] - h.y) ^ 2
        stat(S, d2 < 200 * 200 and "m82lvd2" or (d2 < 500 * 500 and "m82lvd5" or (d2 < 1000 * 1000 and "m82lvd10" or "m82lvdfar")))
        local seenC = cam and ((p[1] - cam[1]) ^ 2 + (p[2] - cam[2]) ^ 2 < CAM * CAM or (h.x - cam[1]) ^ 2 + (h.y - cam[2]) ^ 2 < CAM * CAM)
        local lim = seenC and PUT_SEEN or PUT
        if L.puppet then
          -- a stand-in: off the host's track of the last 2.5 s in two lines (beyond 15 m at once; in the LV_GRACE
          -- seconds after a walk only beyond 15 m): put where the host's is, his way kept (PathPoint set); a walk only
          -- when he has none or the host's way has another end
          local dt = M.trackDist(L.trk, p[1], p[2], clock)
          stat(S, dt < 200 and "m82lvT2" or (dt < 500 and "m82lvT5" or (dt < 1000 and "m82lvT10" or "m82lvTfar")))
          L.off = dt > lim and (L.off or 0) + 1 or 0
          local off = L.off >= 2 or dt > PUT_SEEN
          if off and clock - (L.giveT or -100) < LV_GRACE and dt <= PUT_SEEN then off = false end
          local idle = false; pcall(function() idle = #u.Tasks == 0 end)
          local newEnd = not L.e or (h.tx - L.e[1]) ^ 2 + (h.ty - L.e[2]) ^ 2 >= 50 * 50
          -- (lane 82c) WHILE HIS WAY IS FOUND. Run lvD1: made at the host's place and given his walk, he stood about
          -- 1.8 s (no way yet) while the host's walked on: up to 11 m behind in his first 4 s. Now, as long as he has
          -- a walk but no way yet, he is put at the host's place at every line he is over 2.5 m from it; the first
          -- line that finds his way after such a put sets his PathPoint to the point just ahead of where he stands.
          local np = 0; pcall(function() np = #u.Path end)
          -- (lane 89, round 11) the put guard (onWalkEnd): the cause, when a put below would leave him where his walk ends
          local guard, whyG = nil, nil
          if idle then whyG = "he had no task" elseif newEnd then whyG = "the host's way has another end" end
          if not off and not idle and np < 2 and d2 > lim * lim then
            local okW = pcall(function() u.realPos = { X = h.x, Y = h.y, Z = h.z }; u:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
            stat(S, okW and "m82lvStallPut" or "m82lvPutFail"); L.stallPut = true; L.lastP = nil
            if onWalkEnd(L, h.x, h.y) then guard = "the put of a line while his way is found, onto his walk's end"; idle = true end
            if C.m89lvLog ~= false and (guard or not L.stallLog) then L.stallLog = true; lvPutLog(S, L, h.id, string.format("his way not found yet, %.0f cm from the host's place", math.sqrt(d2)), p[1], p[2], h.x, h.y, guard and ": the near walk instead" or nil) end
          elseif L.stallPut and np >= 2 then
            L.stallPut = nil
            local okA = pcall(function() local q = u.realPos; return alignWay(u, q.X, q.Y) end)
            stat(S, okA and "m82lvStallAlign" or "m82lvStallAlignFail")
          end
          if off then
            L.off = 0
            lvLetGo(S, L)          -- (lane 64, item 4) a held stand-in put elsewhere walks on from there (held again near the end)
            local okW = pcall(function() u.realPos = { X = h.x, Y = h.y, Z = h.z }; u:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
            stat(S, okW and "m82lvPut" or "m82lvPutFail"); L.lastP = nil
            if onWalkEnd(L, h.x, h.y) then guard = "the put off the host's track, onto his walk's end"; idle = true
            elseif not idle and not newEnd and alignWay(u, h.x, h.y) then stat(S, "m82lvAlign") else idle = true; whyG = whyG or "the put off the host's track, his way not kept" end
            lvPutLog(S, L, h.id, string.format("off the host's track %.0f cm, over %d", dt, lim), p[1], p[2], h.x, h.y, guard and ": the near walk instead" or (idle and ": a walk given" or ": his way kept"))
          elseif not idle and not newEnd and not L.held and clock - (L.giveT or -100) >= LV_GRACE then
            -- (lane 64, item 4: not while held: held within LV_HOLD of the end the host's merchant waits at, he is not
            -- behind on the host's way, and a put onto that end could end his walk)
            -- (run lvC1) on the host's track but a steady second behind (7.7 m at speed 4: the stall after his first
            -- walk): over LV_BEHIND from the host's place now in two lines, at most every 3 s, he is put there with his
            -- way kept (PathPoint set first; no put when that fails: a new walk would stall him again)
            L.behind = d2 > LV_BEHIND * LV_BEHIND and (L.behind or 0) + 1 or 0
            if L.behind >= 2 and clock - (L.catchT or -100) >= 3.0 then
              L.behind = 0; L.catchT = clock
              if onWalkEnd(L, h.x, h.y) then
                local okW = pcall(function() u.realPos = { X = h.x, Y = h.y, Z = h.z }; u:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
                stat(S, okW and "m82lvCatch" or "m82lvPutFail"); L.lastP = nil
                guard = "the catch-up put onto his walk's end"; idle = true
                lvPutLog(S, L, h.id, string.format("behind the host's %.0f cm", math.sqrt(d2)), p[1], p[2], h.x, h.y, ": the near walk instead")
              elseif alignWay(u, h.x, h.y) then
                local okW = pcall(function() u.realPos = { X = h.x, Y = h.y, Z = h.z }; u:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
                stat(S, okW and "m82lvCatch" or "m82lvPutFail"); L.lastP = nil
                lvPutLog(S, L, h.id, string.format("behind the host's %.0f cm", math.sqrt(d2)), p[1], p[2], h.x, h.y, ": his way kept")
              else stat(S, "m82lvCatchNoWay") end
            end
          end
          if guard then stat(S, "m89lvPutGuard") end
          if idle or newEnd then
            local okT = lvGive(S, L, u, h, C.m89lvLog ~= false and (guard or whyG or "a walk") or nil)
            if okT then L.giveT = clock; stat(S, "m82lvWalk") else stat(S, "m82lvWalkFail") end
          end
          if h.ax and C.m82lvanimal ~= false then local okA, eA = pcall(lvAnimal, S, L, h, clock, held); if not okA then stat(S, "m82lvAnErr"); M.lvAnErr = tostring(eA) end end
        elseif d2 > lim * lim then
          -- this copy's own merchant of a carried order: only put (he keeps his own task and way)
          local okW = pcall(function() u.realPos = { X = h.x, Y = h.y, Z = h.z }; u:K2_SetActorLocation({ X = h.x, Y = h.y, Z = h.z }, false, {}, true) end)
          stat(S, okW and "m82lvPut" or "m82lvPutFail")
        end
      end
    end
  end
  -- (lane 82c) a delivered animal the host still names: this copy's animal of that merchant follows its track
  M.lvAnF = M.lvAnF or {}
  for _, Aa in ipairs(hostA) do
    local rec = M.lvAnF[Aa.id]
    if not rec then local L = M.lv[Aa.id]; if L and L.an and valid(L.an) then rec = { a = L.an, trk = {}, off = 0 }; M.lvAnF[Aa.id] = rec end end
    if rec and C.m82lvanimal ~= false then rec.lastT = clock; local okF, eF = pcall(M.animalFollow, S, rec, Aa, clock); if not okF then stat(S, "m82lvAnErr"); M.lvAnErr = tostring(eF) end end
  end
  for id, rec in pairs(M.lvAnF) do if not valid(rec.a) or ((rec.lastT or clock) < clock and clock - rec.lastT > 2.0) then M.lvAnF[id] = nil end end   -- (run per line: a line that no longer names it)
  M.lvLineT = clock
  M.lvSweep(S, clock)
end
-- friend, with every line and every tick: a host merchant no line has named for 1 s: his stand-in goes (an own
-- merchant is left to his own game). A merchant of this copy that no host merchant holds, for 1.5 s while the host's
-- lines come: taken out (lane 73's rule).
function M.lvSweep(S, clock)
  if not M.lv or C.hold or C.m58off then return end
  -- (lane 64, item 4) THE HOLD, every tick (at speed 8 a stand-in walks 15 m a second: a line every 0.5 s would come
  -- after his walk had ended): a stand-in nearer his walk's end than LV_HOLD, or than three of his steps since the tick
  -- before (a slow frame: the friend ran 81 ms a frame in l64pin23, a frame gap of 1 to 2.7 s in l82f), stands there,
  -- his walk kept. A held one whose Speed the game set again is held again. Switched off: every held one let go.
  for hid, L in pairs(M.lv) do
    if L.held and (C.m64lvHold == false) then lvLetGo(S, L)
    elseif L.puppet and L.e and L.u and valid(L.u) and C.m64lvHold ~= false then
      local okP, x, y = pcall(function() local q = L.u.realPos; return q.X, q.Y end)
      if okP and x then
        if L.held then
          local okS, sp = pcall(function() return L.u.Speed end)
          if okS and tonumber(sp) and sp > 1 then pcall(function() L.u.Speed = LV_HOLD_SPEED + 0.0 end); stat(S, "m64lvHoldAgain") end
        else
          local step = L.lastP and math.sqrt((x - L.lastP[1]) ^ 2 + (y - L.lastP[2]) ^ 2) or 0
          if step * 3 > LV_HOLD_MAX then step = 0 end    -- (round 16) more than a walk's tick: a jump (a put of the game's, a new place), no step
          local lim = math.min(LV_HOLD_MAX, math.max(LV_HOLD, 3 * step))    -- (a put's jump is no step: lastP is dropped at every put and walk)
          local d = math.sqrt((x - L.e[1]) ^ 2 + (y - L.e[2]) ^ 2)
          if d < lim then
            lvHold(S, L)
            if L.held then log("merchants: the stand-in of the host's livestock merchant u%s is held %.0f cm from his walk's end (his step %.0f cm a tick), his walk kept", tostring(hid), d, step) end
          end
        end
        L.lastP = { x, y }
      end
    end
  end
  -- (lane 82c) WHILE HIS WAY IS FOUND, EVERY TICK. Run lvE2, merchant 523: 2.45 s after the host's came his stand-in
  -- (no way yet) stood 8.2 m from the host's: he was put at the host's place at each line only (0.5 s), while the
  -- host's walked 7.8 m a second. Now a stand-in with a walk but no way yet is put, every tick, at the host's place of
  -- the last line moved on by its velocity for the time since (at most 1 s on).
  -- (lane 89, round 11) moved on only as far as the host's way's end (L.lastH: a merchant who stands at his end has
  -- no way to go on; a stale velocity of his put the stand-in up to 1 s of it away); a put that leaves the stand-in
  -- where his walk ends gives the near walk (the put guard, onWalkEnd)
  for hid, L in pairs(M.lv) do
    if L.puppet and L.u and L.hp and valid(L.u) and clock - L.hp[6] <= 1.0 then
      local okS, stall = pcall(function() return #L.u.Tasks > 0 and #L.u.Path < 2 end)
      if okS and stall then
        local dt = clock - L.hp[6]; local x, y, z = L.hp[1] + L.hp[4] * dt, L.hp[2] + L.hp[5] * dt, L.hp[3]
        local hl = L.lastH
        if C.m89lvLife ~= false and hl and hl.tx then
          local de = math.sqrt((hl.tx - L.hp[1]) ^ 2 + (hl.ty - L.hp[2]) ^ 2); local tr = math.sqrt((L.hp[4] * dt) ^ 2 + (L.hp[5] * dt) ^ 2)
          if tr > de and tr > 0 then local f = de / tr; x, y = L.hp[1] + L.hp[4] * dt * f, L.hp[2] + L.hp[5] * dt * f; stat(S, "m89lvStallClamp") end
        end
        local okW = pcall(function() L.u.realPos = { X = x, Y = y, Z = z }; L.u:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, true) end)
        if okW then L.stallPut = true; L.lastP = nil; stat(S, "m82lvStallTick") end   -- (lane 64: a put is no step of THE HOLD)
        if okW and hl and onWalkEnd(L, x, y) and clock - (L.guardT or -100) >= 0.5 then
          L.guardT = clock; stat(S, "m89lvPutGuard")
          lvPutLog(S, L, hid, "the tick's put while his way is found, onto his walk's end", nil, nil, x, y, ": the near walk instead")
          local okT = lvGive(S, L, L.u, hl, "the tick's put while his way is found, onto his walk's end")
          if okT then L.giveT = clock; stat(S, "m82lvWalk") else stat(S, "m82lvWalkFail") end
        end
      end
    end
  end
  -- (lane 82d, run lvE4) the animal is taken on the tick, not only on the next line: the facts module makes it at the
  -- stable and it stood there up to 0.5 s (two readings 535 m off) until the line after
  for _, L in pairs(M.lv) do
    local h = L.lastH
    if L.puppet and h and h.ax and not L.an and valid(L.u) and clock - L.lastT <= 1.0 and C.m82lvanimal ~= false then
      local held = {}; for _, L2 in pairs(M.lv) do if L2.an and valid(L2.an) then local a = hex(L2.an); if a then held[a] = true end end end
      local okA = pcall(lvAnimal, S, L, h, clock, held)
      if okA and L.an then stat(S, "m82lvAnTick") end
    end
  end
  -- (lane 82d) a delivered animal whose host animal stands: pinned at its place every tick (see M.animalFollow)
  for _, rec in pairs(M.lvAnF or {}) do
    local hd = rec.hold
    if hd and clock - hd[4] <= 1.5 and valid(rec.a) then
      local okP, d2 = pcall(function() local q = rec.a.realPos; return (q.X - hd[1]) ^ 2 + (q.Y - hd[2]) ^ 2 end)
      if okP and d2 > 100 * 100 then
        local okW = pcall(function() rec.a.realPos = { X = hd[1], Y = hd[2], Z = hd[3] }; rec.a:K2_SetActorLocation({ X = hd[1], Y = hd[2], Z = hd[3] }, false, {}, true) end)
        if okW then stat(S, "m82lvAAPin") end
      end
    end
  end
  local held = {}
  for id, L in pairs(M.lv) do
    -- (lane 82c) gone only when a LATER line of the host's no longer names him (or no line at all for LV_SILENT s).
    -- Session l82f: on a loaded PC both copies had frame gaps of 1 to 2.7 s; the host's lines paused for over 1 s
    -- and the stand-in of a merchant who still walked was taken out and made again 11 times in 100 s.
    -- (lane 83, round 11) at the first later line that no longer names him, not LV_GONE (1 s) after his last: the host's
    -- unit list lost him in that frame (run 35h: his stand-in went 0.25 s after the soldiers the host took out with him,
    -- the friend's list one in between); a pause of the host's lines still keeps him (a LATER line is needed)
    if (((M.lvLineT or -1) > L.lastT and (C.m83goneAtLine ~= false or clock - L.lastT >= LV_GONE))) or clock - L.lastT >= LV_SILENT then
      if L.puppet and L.u and valid(L.u) then
        -- (lane 83, round 12) taken out now, or held by the frame ledger until the rest of the host's frame that took his
        -- host merchant out is here too (counted as gone: M.lvPendGone)
        local u0, id0 = L.u, id
        local function doGone(c2)
          if M.lvPendGone then M.lvPendGone[hex(u0) or "-"] = nil end
          if not valid(u0) then return end
          local uid = iid(u0.UniqueID)
          local okD, e = pcall(function() S.eng:destroyUnit(u0) end)
          stat(S, okD and "m73lvGone" or "m73lvGoneFail")
          log("merchants: the host's livestock merchant u%s is gone: his stand-in here (unit id %d) taken out with destroyUnit: %s", tostring(id0), uid, okD and "ok" or tostring(e))
        end
        local Fr = rawget(C, "frames")
        if C.m83frames ~= false and Fr and Fr.hold and Fr.hold(nil, { [7] = 1 }, doGone, "stand-in gone u" .. tostring(id0)) then
          M.lvPendGone = M.lvPendGone or {}; M.lvPendGone[hex(u0) or "-"] = clock; stat(S, "m83frameHeldGone")
        else doGone(clock) end
      elseif L.u and valid(L.u) then
        -- this copy's own merchant of a carried order: he arrives a moment after the host's and is left to his own
        -- game for 10 s (kept within 2.5 m of the host's he needs about 2)
        local a = hex(L.u); if a then M.lvGrace = M.lvGrace or {}; M.lvGrace[a] = clock + 10.0 end
      end
      if L.an and valid(L.an) then M.lvAnF = M.lvAnF or {}; if not M.lvAnF[id] then M.lvAnF[id] = { a = L.an, trk = {}, off = 0, lastT = clock } end end   -- (82c: followed on by the host's A entries)
      M.lv[id] = nil
    elseif L.u and valid(L.u) then local a = hex(L.u); if a then held[a] = true end end
  end
  for a, t in pairs(M.lvPendGone or {}) do if clock - t < 3.0 then held[a] = true else M.lvPendGone[a] = nil end end   -- (round 12) a take-out the ledger holds
  if clock - (M.lvLineT or -100) > 3.0 then M.lvExtra = nil; return end        -- (no word of the host's: nothing is judged)
  local free
  pcall(function() local lv = S.eng.livestockMerchants; local n = #lv; for i = 1, n do local u = un(lv[i]); if valid(u) then local a = hex(u); if a and not held[a] and not (M.lvGrace and (M.lvGrace[a] or 0) > clock) then free = { u, a } end end end end)
  -- (lane 89, round 8) a merchant of this copy held by none: his order's animal to the stand-in of the host's merchant
  -- of that order, if one is here (he goes with it); else kept for one (design_ownorder.txt)
  if free and C.m89own ~= false then
    local okO, g = pcall(M.ownLead, S, "the sweep")
    if not okO then stat(S, "m89ownErr"); M.ownErr = tostring(g) elseif g > 0 then M.lvExtra = nil; return end
  end
  if not free then M.lvExtra = nil
  elseif not M.lvExtra or M.lvExtra.a ~= free[2] then M.lvExtra = { a = free[2], t = clock }
  elseif clock - M.lvExtra.t >= 1.5 and C.m73lvdestroy ~= false then
    local uid = iid(free[1].UniqueID)
    local okD, e = pcall(function() S.eng:destroyUnit(free[1]) end)
    M.lvExtra = nil; stat(S, okD and "m73lvGone" or "m73lvGoneFail")
    log("merchants: this copy has a livestock merchant (unit id %d) that none of the host's holds: taken out with destroyUnit: %s", uid, okD and "ok" or tostring(e))
  end
end
local function friendTick(S, clock)
  if C.m58off then return end
  -- (lane 82) this copy's merchants as its world began (the save's places): for the first plan's "pairs before"
  if M.snapW ~= S.worlds then M.snapW = S.worlds; M.snap = hereList(S) end
  -- this copy's game makes no merchants of its own: the host's are made here when needed (onFM)
  pcall(function() if S.eng.spawnMerchants then S.eng.spawnMerchants = false; log("merchants: this copy's own new merchants held off (the host's are made here)") end end)
  -- (lane 82b) the counts of the 3 s after an FN line (M.fnJudge)
  local W = M.fnWin
  if W and not W.done and clock >= W.nextT then W.nextT = clock + FN_EVERY; M.fnJudge(W, roleCounts(S), clock); if W.done then M.fnLast = W end end
  if clock - M.sayT >= 60.0 then
    M.sayT = clock; local t = S.stats
    -- (lane 64) "here only": how many the host's last full list left over NOW, then how often one was seen so (a
    -- count that only grows, over every load of the session). The live session of 2026-11-17: "here only 24" was
    -- 3 + 6 + 15 sightings, each 5 s after one of three loads, and each time EVERY merchant of this copy was named at
    -- once, while the daily sample showed this copy one merchant SHORT of the host's (freeMerchants 4/3, 7/6, 16/15).
    -- So the first full list a friend acts on after a load is not a list to remove by: two such lists 1.5 s apart
    -- would take out every merchant of this copy. (Lane 82) Who is who is the plan's business now (M.plan, onFI).
    log("merchants: %d here / %d on the host, lists planned %d (paired by squad %d, by the order of the unit ids %d, by place %d, far %d; %s), missing now %d (seen so %d times, made %d), paired with none now %d (seen so %d times, taken out %d, held for the count %d, switched off %d); sets %d, puts %d (far %d, seen and kept %d), native %s; off as a line came: <2 m %d, 2-5 m %d, 5-10 m %d, more %d; put from behind the host's %d, from ahead %d, from beside %d",
      M.cnt and M.cnt[1] or -1, M.cnt and M.cnt[2] or -1, M.plans or 0, t.m82by_squad or 0, t.m82by_order or 0, t.m82by_place or 0, t.m82by_far or 0, M.steady and "all paired once in this world" or "NOT all paired yet in this world",
      t.m82missingNow or 0, t.m58missing or 0, t.m58spawned or 0, t.m58extraNow or 0, t.m58extra or 0, t.m58destroyed or 0, t.m73extraHeld or 0, t.m82extraOff or 0,
      t.m58set or 0, t.m58put or 0, t.m58putFar or 0, t.m58seenSkip or 0, tostring(M.av) .. (M.farOn and ", held in the table" or ""),
      t.m58d2 or 0, t.m58d5 or 0, t.m58d10 or 0, t.m58dfar or 0, t.m58putBehind or 0, t.m58putAhead or 0, t.m58putBeside or 0)
    -- (lane 73) the unit counts the host has and this copy has: free merchants (role 6), livestock merchants (7), pack animals (15)
    -- (lane 82b) like with like: the host's counts of its FN line against this copy's in the 3 s from that moment
    local L = M.fnLast
    if L and L.c then
      log("merchants: units here / on the host (the host's count of %.0f s ago, this copy's within 3 s of it): free merchants %d / %d, livestock merchants %d / %d, pack animals %d / %d: %s; livestock merchants: stand-ins made %d (ended by the game %d), this copy's own taken as the host's %d, taken out %d, puts %d, walks given %d; off as a line came: <2 m %d, 2-5 m %d, 5-10 m %d, more %d",
          clock - L.t + (L.age or 0), L.c[6] or -1, L.h[6], L.c[7] or -1, L.h[7], L.c[15] or -1, L.h[15], L.verdict or "?", t.m73lvMade or 0, t.m82lvStandInEnded or 0, t.m82lvOwn or 0, t.m73lvGone or 0, t.m82lvPut or 0, t.m82lvWalk or 0,
          t.m82lvd2 or 0, t.m82lvd5 or 0, t.m82lvd10 or 0, t.m82lvdfar or 0)
    end
    -- (lane 89, round 11) the stand-in's life: how often each rule of THE STAND-IN'S LIFE acted
    if C.m89lvLog ~= false then
      log("merchants: the stand-ins' life: put guard %d, fast remakes %d, ticks whose put stopped at the host's way's end %d, near walks at his building (not into it) %d, held at a walk's end %d (at once %d, again %d), ended by the game %d, remakes by the bound %d (the bound %s)",
          t.m89lvPutGuard or 0, t.m89lvFastRemake or 0, t.m89lvStallClamp or 0, t.m89lvAwayOut or 0, t.m64lvHold or 0, t.m64lvHoldAtEnd or 0, t.m64lvHoldAgain or 0, t.m82lvStandInEnded or 0, t.m89lvBoundRemake or 0, lvBound() and "on" or "off")
    end
  end
end

local function tick(S, clock)
  if not (valid(S.eng) and valid(S.p1) and S.sc and valid(S.sc)) then return end
  if S.role == "host" then hostTick(S, clock); hostInventory(S, clock); hostLv(S, clock) elseif S.role == "friend" then friendTick(S, clock); M.lvSweep(S, clock) end
  -- (lane 64, item 4) this copy no longer a friend (it left the co-op game, or took the host's part): a stand-in held
  -- by THE HOLD is let go, so the game's own rule ends him at his walk's end
  if S.role ~= "friend" and M.lv then for _, L in pairs(M.lv) do if L.held then lvLetGo(S, L) end end end
end
local function onMessage(S, from, kind, w)
  if kind == "FV" then if S.role == "friend" and from == "host" then onFV(S, w) end; return true end
  if kind == "FL" then return true end      -- (the line of before lane 82: nothing is done by it)
  if kind == "FN" then
    if S.role == "friend" and from == "host" then
      M.hostRoles = { tonumber(w[4]) or 0, tonumber(w[5]) or 0, tonumber(w[6]) or 0 }
      -- (lane 82b) this copy's own counts in the 3 s from the host's moment (M.fnJudge)
      local age = 0
      if C.men and C.men.lineLag then age = C.men.lineLag(w[2], FN_WINDOW) or 0 end
      local clock = os.clock()
      if M.fnWin and M.fnWin.done then M.fnLast = M.fnWin end
      M.fnWin = { t = clock, age = age, h = { [6] = M.hostRoles[1], [7] = M.hostRoles[2], [15] = M.hostRoles[3] }, eq = {}, done = false, nextT = clock }
      if C.m58off or S.replay then M.fnWin = nil end
    end
    return true
  end
  if kind == "FI" then if S.role == "friend" and from == "host" then onFI(S, w) end; return true end
  if kind ~= "FM" then return false end
  if S.role == "friend" and from == "host" then onFM(S, w) end
  return true
end

-- a world was loaded: the men module's MEN FORGET emptied the native table (every merchant is set again)
C.register("merch", { onWorld = function(S)
  -- (lane 59) entries this module put into the native table of held men in the world before (their addresses): out,
  -- whichever of this module's and the men module's onWorld runs first
  if M.set and next(M.set) then local P = C.patch; if P and P.fn and P.send then pcall(P.send, "MEN FORGET") end end
  reset(); M.worldT = os.clock(); if S.role == "friend" and not C.m58off then pcall(function() S.eng.spawnMerchants = false end) end end, tick = tick, onMessage = onMessage })
return "coop_x_merch loaded"
