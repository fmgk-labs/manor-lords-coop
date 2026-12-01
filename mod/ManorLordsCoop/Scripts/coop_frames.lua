-- Manor Lords Co-op: THE FRAME LEDGER (lane 83, round 12; research/2026-11-10-game-probe/lanes/lane_s21_83/design_frames.txt)
--
-- The host makes or takes out units in one frame through different modules (a livestock merchant, his ox and three
-- brigand squads in one frame, l83r29a), and they reach a friend by channels with different lags (the merchants module
-- 0.1 s, the core's squads 0.5 s): the friend's unit list had a length the host never had. Now:
--   HOST: before any module's tick (coop.lua calls Fr.pre), the length of the engine's unit list; when it changed, the
--     units are compared with the last frame's and "UF <seq> <roles added> <roles gone>" goes at once, before any
--     module's line of that frame.
--   FRIEND: each UF line opens a frame. A FAST maker (the merchants module's stand-in and his take-out) asks
--     Fr.hold(adds, gones, fn): the oldest open frame with those roles unclaimed keeps fn, to be run later. The SLOW
--     makers (the core's squads, the facts module, births, deaths) are not changed: after every module's tick
--     (coop.lua calls Fr.post) this copy's unit list is compared with the ledger's last look, and what was added or
--     went claims the open frames' roles. A frame whose roles are all claimed runs its fns back to back there (before
--     the engine draws the frame), and only after every earlier frame is done or given up; a frame is given up
--     cfg.limit s after its line came. A frame the host undid at once (made and gone within 0.5 s; soldiers' frames
--     within 1.2 s) is void.
-- Test switches (a friend's console): Coop.frames.cfg.on = false (nothing held; what would be held is counted),
--   cfg.limit = <s>, cfg.trace = true (the unit list at the end of every tick: "trace UE n -> m +[roles] -[roles]").
local C = rawget(_G, "Coop")
if not C or not C.api then return "coop_frames: no core" end
local A = C.api
local Fr = rawget(C, "frames") or {}; C.frames = Fr
local valid, log, send, un = A.valid, A.log, A.send, A.un
Fr.cfg = Fr.cfg or { on = true, limit = 1.5, trace = false, voidWin = 0.5, voidWinSquad = 1.2, keep = 4.0 }   -- (round 19) voidWinSquad: see onUF
local cfg = Fr.cfg
local SOLDIER = 5                                  -- SMUnit.currentUnitRole of a squad's man (brigands, mercenaries)
Fr.stats = Fr.stats or {}
local function bump(k, n) Fr.stats[k] = (Fr.stats[k] or 0) + (n or 1) end

local function addrOf(u) local ok, a = pcall(function() return u:GetAddress() end); if ok and a and a ~= 0 then return a end end
local function roleOf(u) local ok, r = pcall(function() return tonumber(u.currentUnitRole) end); return ok and r or -1 end

-- the unit list as { [address] = role }; roles of units seen before are kept from <old>
local function look(S, old)
  local now, n = {}, 0
  local ok = pcall(function()
    local arr = S.eng.unitArr; n = #arr
    for i = 1, n do
      local u = arr[i]; local a = addrOf(u)
      if a then local r = old and old[a]; if r == nil then r = roleOf(u) end; now[a] = r end
    end
  end)
  if ok then return now, n end
end
local function diff(old, now)
  local add, gone = {}, {}
  for a, r in pairs(now) do if old[a] == nil then add[r] = (add[r] or 0) + 1 end end
  for a, r in pairs(old) do if now[a] == nil then gone[r] = (gone[r] or 0) + 1 end end
  return add, gone
end
local function empty(t) return next(t) == nil end
local function enc(t)
  local ks = {}; for r in pairs(t) do ks[#ks + 1] = r end; table.sort(ks)
  local o = {}; for _, r in ipairs(ks) do o[#o + 1] = t[r] > 1 and (r .. "x" .. t[r]) or tostring(r) end
  return #o > 0 and table.concat(o, ",") or "-"
end
local function dec(s)
  local t = {}
  if s and s ~= "-" then for e in s:gmatch("[^,]+") do local r, n = e:match("^(%-?%d+)x(%d+)$"); if not r then r, n = e:match("^(%-?%d+)$"), 1 end; r, n = tonumber(r), tonumber(n); if r then t[r] = (t[r] or 0) + n end end end
  return t
end
-- (round 13) the list's stamp: its length and the engine's last unique id. A frame with one unit in and one out keeps
-- the length (l83r32a 1795322441: a person made and a soldier gone in one host frame; lastUniqueID 731 -> 732)
local function stamp(S)
  local n, id = -1, -1
  pcall(function() n = #S.eng.unitArr end)
  pcall(function() id = tonumber(S.eng.lastUniqueID) or -1 end)
  return n, n .. "/" .. id
end
local function trace(S, k, tag)
  local _, st = stamp(S)
  if Fr[k] and st == Fr[k .. "S"] then return end
  Fr[k .. "S"] = st
  local now, n = look(S, Fr[k])
  if not now then return end
  local add, gone = {}, {}
  if Fr[k] then add, gone = diff(Fr[k], now) end
  if Fr[k] and not (empty(add) and empty(gone)) then
    local function list(t) local o = {}; for r, c in pairs(t) do for _ = 1, c do o[#o + 1] = r end end; table.sort(o); return table.concat(o, ",") end
    log("trace %s %d -> %d +[%s] -[%s]", tag, Fr[k .. "N"] or -1, n, list(add), list(gone))
  end
  Fr[k] = now; Fr[k .. "N"] = n
end

function Fr.reset()
  Fr.seq = 0; Fr.hBase = nil; Fr.hN = nil; Fr.recent = nil
  Fr.frames = {}; Fr.held = 0; Fr.seenSeq = nil; Fr.saidN = 0; Fr.base = nil; Fr.baseN = nil; Fr.baseT = 0; Fr.tr = nil; Fr.trN = nil
end
Fr.reset()

-- (lane 83, round 19) HOST: a unit this host made and took away again within 1 s, of any maker (the core's squads, a
-- merchant, a birth, an animal): one line per frame of them, so a session says whether such units came and what they
-- were (l88S23: a rival's 18 brigands in the list for 0.21 s; lane_s21_83/design_sqhold.txt). By address: the units
-- that came in a frame are kept for 1 s (Fr.recent: address -> its frame and time).
local function shortLived(old, now, clock)
  local R = Fr.recent or {}; Fr.recent = R
  local hit
  for a, r in pairs(old) do
    local c = now[a] == nil and R[a]
    if c then
      R[a] = nil
      if clock - c.t <= 1.0 then hit = hit or {}; local e = hit[c.seq]; if not e then e = { t = c.t, roles = {} }; hit[c.seq] = e end; e.roles[r] = (e.roles[r] or 0) + 1 end
    end
  end
  for a, c in pairs(R) do if clock - c.t > 1.0 then R[a] = nil end end
  for a in pairs(now) do if old[a] == nil then R[a] = { t = clock, seq = Fr.seq } end end
  if hit then
    for seq, e in pairs(hit) do bump("shortLived"); log("short-lived on the host: +%s made in frame %d, gone in frame %d after %.2f s", enc(e.roles), seq, Fr.seq, clock - e.t) end
  end
end

-- HOST, before the modules' ticks (coop.lua): this frame's change of the unit list, one line. A FRIEND settles here
-- too (after the inbox made squads, before any module's tick reads the list)
local settle
function Fr.pre(S, clock)
  if S.role == "friend" and valid(S.eng) then return settle(S, clock) end
  if S.role ~= "host" or not valid(S.eng) then return end
  local n, st = stamp(S)
  if n < 0 or st == Fr.hN then return end
  local now, n2 = look(S, Fr.hBase)
  if not now then return end
  if Fr.hBase then
    local add, gone = diff(Fr.hBase, now)
    if not (empty(add) and empty(gone)) then
      Fr.seq = Fr.seq + 1
      send(string.format("UF %d %s %s", Fr.seq, enc(add), enc(gone))); bump("sent")
      pcall(shortLived, Fr.hBase, now, clock)        -- (round 19) units made and gone within 1 s, named in the log
    end
  end
  Fr.hBase = now; Fr.hN = st
end

-- FRIEND: claim <t> (roles) of kind "add" or "gone" from the open frames, oldest first; returns what was left
local function claim(t, kind, clock)
  for i, f in ipairs(Fr.frames) do
    if not f.done and not f.void then
      local want, got = f[kind], f["c" .. kind]
      for r, c in pairs(t) do
        local avail = (want[r] or 0) - (got[r] or 0)
        if c > 0 and avail > 0 then local k = math.min(c, avail); got[r] = (got[r] or 0) + k; t[r] = c - k; f.seen = true; if f.seq > (Fr.seenSeq or -1) then Fr.seenSeq = f.seq end end
      end
    end
  end
  return t
end
local function covers(f, kind, t)
  for r, c in pairs(t) do if (f[kind][r] or 0) - (f["c" .. kind][r] or 0) < c then return false end end
  return true
end
local function complete(f)
  for r, c in pairs(f.add) do if (f.cadd[r] or 0) < c then return false end end
  for r, c in pairs(f.gone) do if (f.cgone[r] or 0) < c then return false end end
  return true
end

-- is a frame with these roles still unclaimed open (a maker may act on one look of the host's list then)?
function Fr.open(adds, gones)
  local S = C.s
  if not S or S.role ~= "friend" then return false end
  local clock = os.clock()
  for _, f in ipairs(Fr.frames) do
    if not f.done and not f.void and clock - f.t < cfg.limit and covers(f, "add", adds or {}) and covers(f, "gone", gones or {}) then return true end
  end
  return false
end
-- a fast maker: hold <fn> for the oldest open frame whose unclaimed roles hold <adds> and <gones>; false: act now
function Fr.hold(adds, gones, fn, what)
  local S = C.s
  if not S or S.role ~= "friend" then return false end
  adds, gones = adds or {}, gones or {}
  local clock = os.clock()
  for _, f in ipairs(Fr.frames) do
    if not f.done and not f.void and clock - f.t < cfg.limit and covers(f, "add", adds) and covers(f, "gone", gones) then
      if cfg.on == false then bump("wouldHold"); return false end
      for r, c in pairs(adds) do f.cadd[r] = (f.cadd[r] or 0) + c end
      for r, c in pairs(gones) do f.cgone[r] = (f.cgone[r] or 0) + c end
      f.fns[#f.fns + 1] = { fn = fn, what = what or "?", t = clock }; Fr.held = (Fr.held or 0) + 1
      bump("held")
      return true
    end
  end
  bump("notHeld")
  return false
end

local function onUF(S, w)
  local clock = os.clock()
  local f = { seq = tonumber(w[4]) or 0, t = clock, add = dec(w[5]), gone = dec(w[6]), cadd = {}, cgone = {}, fns = {} }
  -- the host undid a frame at once: units made and gone again (run 35j: 18 soldiers in 0.09 s), nothing claimed yet,
  -- within cfg.voidWin (0.5 s).
  -- (round 19, the lead's ruling) A pair of soldiers' frames (role 5 only: the core's squads) within cfg.voidWinSquad
  -- (1.2 s): the core's hold (coop.lua sqHeld) never sends a squad gone before its second full pass, up to about 1.1 s
  -- after it came (run 39b: five such squads' frames 0.5 to 0.66 s apart, each given up only at the limit, so a held make
  -- behind them would have waited 1.5 s). Every other maker's frames (merchants, stand-ins, livestock, births) keep
  -- 0.5 s: their makers lag 0.8 to 1.4 s (a town's animals), so an unrelated +X and -X there must not pair.
  if empty(f.add) then
    local soldiers = not empty(f.gone)
    for r in pairs(f.gone) do if r ~= SOLDIER then soldiers = false end end
    local win = soldiers and (cfg.voidWinSquad or 1.2) or cfg.voidWin
    for i = #Fr.frames, 1, -1 do
      local g = Fr.frames[i]
      if clock - g.t > win then break end
      if not g.done and not g.void and #g.fns == 0 and empty(g.gone) and empty(g.cadd) then
        local same = true
        for r, c in pairs(f.gone) do if g.add[r] ~= c then same = false end end
        for r, c in pairs(g.add) do if f.gone[r] ~= c then same = false end end
        if same then g.void = true; f.void = true; bump("void"); break end
      end
    end
  end
  Fr.frames[#Fr.frames + 1] = f; bump("frames")
end

-- FRIEND: settle the ledger (after the inbox, before the modules: Fr.pre; and after every module: Fr.post)
settle = function(S, clock)
  -- 1 what this copy's list gained or lost since the ledger's last look claims the open frames
  local n, st = stamp(S)
  if n >= 0 and (st ~= Fr.baseN or not Fr.base) then
    local now, n2 = look(S, Fr.base)
    if now then n2 = st
      if Fr.base then
        local add, gone = diff(Fr.base, now); claim(add, "add", clock); claim(gone, "gone", clock)
        -- (round 13, diagnostic) what this copy's list did that no host frame names
        local function left(t) for _, c in pairs(t) do if c > 0 then return true end end end
        if (left(add) or left(gone)) then
          Fr.ownN = (Fr.ownN or 0) + 1
          if Fr.ownN <= 200 then
            local o = {}
            for a2, r in pairs(Fr.base) do if now[a2] == nil and (gone[r] or 0) > 0 then o[#o + 1] = string.format("-%X(%s)", a2, tostring(r)) end end
            local function pos(t) local p = {}; for r, c in pairs(t) do if c > 0 then p[r] = c end end; return p end
            log("frames: here, in no host frame: +%s -%s %s", enc(pos(add)), enc(pos(gone)), table.concat(o, " "))
          end
        end
      end
      Fr.base = now; Fr.baseN = n2
    end
  end
  -- 2 frames in the host's order: a whole frame runs its held fns, after every earlier one is done or given up
  -- a frame with held makes runs also when a LATER host frame's units are already here (seen): holding it on would
  -- give the order reversed (an earlier frame this copy never answers must not hold it while the later one lands)
  local ran, blocked = false, false
  local seenSeq = Fr.seenSeq or -1
  for _, f in ipairs(Fr.frames) do
    if not f.done then
      local whole = f.void or complete(f)
      local late = clock - f.t >= cfg.limit
      local overtaken = #f.fns > 0 and f.seq < seenSeq
      if overtaken then bump("ranOvertaken") end
      if ((whole or late) and not blocked) or overtaken then
        f.done = true
        if #f.fns > 0 then Fr.held = math.max(0, (Fr.held or 0) - #f.fns) end
        if #f.fns > 0 then
          for _, h in ipairs(f.fns) do
            local ok, e = pcall(h.fn, clock)
            if not ok then bump("fnErr"); log("frames: a held make (%s) failed: %s", h.what, tostring(e)) end
          end
          ran = true
          bump(whole and "ranWhole" or "ranLate")
          local wait = clock - f.fns[1].t
          if wait > (Fr.stats.maxWait or 0) then Fr.stats.maxWait = wait end
          if not whole then log("frames: frame %d given up after %.2f s (host: +%s -%s; here +%s -%s): %d held make(s) run", f.seq, clock - f.t, enc(f.add), enc(f.gone), enc(f.cadd), enc(f.cgone), #f.fns) end
        elseif not whole then
          bump("lateEmpty")
          Fr.saidN = (Fr.saidN or 0) + 1
          if Fr.saidN <= 300 then log("frames: frame %d given up after %.2f s, nothing held (host: +%s -%s; here +%s -%s)", f.seq, clock - f.t, enc(f.add), enc(f.gone), enc(f.cadd), enc(f.cgone)) end
        end
      elseif not (whole or late) then blocked = true end
    end
  end
  -- what the held fns made is theirs: the ledger's look starts again from here (no second claim)
  if ran then local now = look(S, Fr.base); if now then local _, st2 = stamp(S); Fr.base = now; Fr.baseN = st2 end end
  -- 3 old frames out
  local keep = {}
  for _, f in ipairs(Fr.frames) do if clock - f.t < cfg.keep or (not f.done and #f.fns > 0) then keep[#keep + 1] = f end end
  Fr.frames = keep
end
-- FRIEND, after a module's tick while a make is held (coop.lua): settle only (no trace, no minute line)
function Fr.mid(S, clock)
  if not S.on or S.role ~= "friend" or not valid(S.eng) then return end
  settle(S, clock)
end
-- FRIEND, after every module's tick (coop.lua)
function Fr.post(S, clock)
  if S.role ~= "friend" or not valid(S.eng) then return end
  settle(S, clock)
  -- 4 (test) the unit list at the end of the tick: what the engine draws
  if cfg.trace then trace(S, "tr", "UE") end
  if clock - (Fr.sayT or 0) >= 60 then
    Fr.sayT = clock; local t = Fr.stats
    log("frames: last minutes: frames %d void %d held %d notHeld %d wouldHold %d whole %d late %d (late, none held %d) longest hold %.2f s", t.frames or 0, t.void or 0, t.held or 0, t.notHeld or 0, t.wouldHold or 0, t.ranWhole or 0, t.ranLate or 0, t.lateEmpty or 0, t.maxWait or 0)
  end
end

C.register("frames", {
  onWorld = function(S) Fr.reset() end,
  onMessage = function(S, from, kind, w)
    if kind ~= "UF" then return false end
    if S.role == "friend" and from == "host" then pcall(onUF, S, w) end
    return true
  end,
})
return "coop_frames loaded"
