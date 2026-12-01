-- Manor Lords Co-op core (development build).
-- Rules (see research/.../lanes/lane_n/threading.txt):
--   * exactly one driver, on the game thread (LoopInGameThreadAfterFrames); never LoopAsync / ExecuteAsync
--   * hook callbacks only set a flag; all work happens in the driver's tick
--   * every squad read is guarded by IsValidSquad; every unit by IsValid
-- Roles: "host" (referee: applies friends' orders, sends state) and "friend" (sends own orders, follows the host).
-- Link (development): text files in a shared folder, one per player. The real link replaces send()/recv() only.

local C = rawget(_G, "Coop") or {}
_G.Coop = C
C.version = "0.2.9"

-- where the link files live: set by main.lua to "<this mod's folder>/link/"; the development console uses the probe's folder
local LINK = rawget(_G, "COOP_LINK_DIR")
if not LINK then      -- main.lua always sets it; this is the same default (the "link" folder beside Scripts), never a fixed path
  local here = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
  LINK = (here:match("^(.*)/Scripts/[^/]*$") or ".") .. "/link/"
end
local HALT, SPRINT, SPREAD, SHIELDWALL, RAIDING = 8, 9, 4, 2, 19
local FLEEING = 3
local ENCAMPED = 4                      -- Squad.Control 4: a bandit camp's squad holds its camp

-- ---------------------------------------------------------------- small helpers
-- (lane 45) un and valid call plain functions through pcall: a closure made at every call was garbage for the
-- collector at every array element and every validity check of every module (the two rows were 1.6 ms a frame in the
-- b0 profile, most of it the reflected calls themselves)
local function getOf(x) return x:get() end
local function isValidOf(o) return o:IsValid() end
local function un(x) local ok, v = pcall(getOf, x); if ok and v ~= nil then return v end; return x end
-- (lane 45) the engine and the player's lord, once checked at the start of this copy's tick (objs), count as valid
-- for the rest of that tick (every module asked again each frame); cleared when the tick ends (hooks run between ticks)
local FR = { p1 = false, eng = false }
-- (lane 64, round 5) A handle whose address is in C.goneAddr belongs to a building or a unit that has left the game's
-- list (coop_snap.lua N.gone, the native piece's word). Its object may be freed, and IsValid reads the object: so the
-- native look at the engine's object array is asked first (N.goneAlive), by the address alone. Freed: false, and the
-- handle is never touched. Still there, or no entry, or no native piece: IsValid as before.
local function addrOf(o) return o:GetAddress() end
local nValid, nGoneAsk = 0, 0
C.validCount = function() return nValid, nGoneAsk end
local function valid(o)
  if o == nil then return false end
  if o == FR.p1 or o == FR.eng then return true end
  nValid = nValid + 1
  local G = rawget(C, "goneAddr")
  if G then
    local okA, a = pcall(addrOf, o)
    if okA and a ~= nil and G[a] ~= nil then
      nGoneAsk = nGoneAsk + 1
      local Ns = rawget(C, "snap")
      if Ns and Ns.goneAlive then local okG, alive = pcall(Ns.goneAlive, a); if okG and alive == false then return false end end
    end
  end
  local ok, r = pcall(isValidOf, o); return ok and r == true
end
local function now() return (C.clk or 0) + os.clock() end
C.leftSilence = C.leftSilence or 30.0   -- (lane 51) s of silence after which the host tells that a friend left (host tick)
local function far(ax, ay, bx, by, tol) return math.abs(ax - bx) > tol or math.abs(ay - by) > tol end
local function words(line) local w = {}; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end

-- The log file lives in the link folder. On the very first start after unzipping, that folder may not exist yet for
-- a few seconds (session 21: the first lines of a fresh install were lost). Lines that cannot be written are kept
-- and written with the next line that can.
-- (lane 47) the log file stays open: an open, append and close cost 160 us a line (lane 47, sitting b1: x47_probe.lua
-- "chan"), a write and flush on a kept handle 5 us. Opened again every 5 s and whenever the name changes, so a file
-- that was removed or emptied elsewhere is written again as before.
local LOGF = { f = nil, path = nil, t = -1e9, size = 0 }
local function logFile(path)
  local t = os.clock()
  if LOGF.f and LOGF.path == path and t - LOGF.t < 5.0 then return LOGF.f end
  if LOGF.f then pcall(io.close, LOGF.f); LOGF.f = nil; LOGF.path = nil end
  local f = io.open(path, "ab")
  if f then LOGF.f, LOGF.path, LOGF.t = f, path, t; LOGF.size = f:seek("end") or 0 end    -- (lane 61) the size, for the cap
  return f
end
C.logClose = function() if LOGF.f then pcall(io.close, LOGF.f) end; LOGF.f = nil; LOGF.path = nil end

-- (lane 61) SESSIONS. A session is one run of the game (this process). Each name this copy writes a log under (idle,
-- host, friend1 ...) is turned over the first time this run writes it: the file an earlier run left, <name>_log.txt,
-- moves to link\sessions\<name>_<the time of its first line, YYYY-MM-DD_HH-MM-SS>.txt and the newest 5 per name are kept
-- (link\sessions\<name>_index.txt lists them, oldest first). So the log of a run that crashed is still there after the
-- next start, also when this run never becomes host again. The current file keeps its name (the test scripts read
-- <name>_log.txt). The sessions folder is made by the native piece at its first tick (Lua cannot make a folder without
-- a console window): while it is missing, nothing is moved and the run goes on in the same file.
-- HEADER: a session's file starts with "session:" lines (mod version, the run and its start, role, UE4SS); the game's
-- version, the role, the players connected (a count, never names) and the save follow as "session:" lines when known.
-- SIZE CAP: past C.logCapMB (200, or COOP_LOG_CAP_MB) a session's file takes only warnings, faults and "session:" lines,
-- and once a minute a line that counts the lines left out.
-- PRIVACY: every line is scrubbed before it is written, with the rules of the native piece (native\coop_patch\
-- coop_scrub.h): a folder after \Users\ and the Windows user name after a separator become <user>, Steam display names
-- (3 letters or more) their slot ("friend 1"), a Steam id keeps its last 4 digits. Notices drop display names of any length.
local MODDIR = (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")):match("^(.*)/Scripts/[^/]*$") or "."
local SESS = rawget(C, "sess") or { names = {}, keep = 5 }
C.sess = SESS
C.runT = C.runT or os.time()                                -- this run's start (the first load of this file in the process)
C.logCapMB = C.logCapMB or tonumber(os.getenv("COOP_LOG_CAP_MB") or "") or 200
C.reportLogCap = C.reportLogCap or 12 * 1048576             -- per log in a bug report: its start and its end past this (logs zip about 7:1; Discord takes 10 MB)
local function fexists(p) local f = io.open(p, "rb"); if f then f:close(); return true end; return false end
local function firstLine(p)
  local f = io.open(p, "rb"); if not f then return nil, 0 end
  local size = f:seek("end") or 0
  if size == 0 then f:close(); return nil, 0 end
  f:seek("set", 0); local l = f:read("l"); f:close()
  return l, size
end
-- a log's first line: its time (s since 1970; every line starts with it) and the run named in its header (nil before 0.2.2)
local function logStart(l)
  if not l then return nil end
  return tonumber(l:match("^(%d+)%.%d+ ") or ""), tonumber(l:match("^%S+ session: .- run (%d+)") or "")
end
local function rotate(name)
  SESS.names[name] = true
  local cur = LINK .. name .. "_log.txt"
  local l, size = firstLine(cur)
  if size == 0 then return end
  local t = logStart(l)
  if not t or t < 1000000000 then t = os.time() end
  local dir = LINK .. "sessions/"
  local base = name .. "_" .. os.date("%Y-%m-%d_%H-%M-%S", t)
  local file = base .. ".txt"
  for k = 2, 99 do if not fexists(dir .. file) then break end; file = base .. "_" .. k .. ".txt" end
  if LOGF.path == cur then C.logClose() end
  if not os.rename(cur, dir .. file) then                -- (no sessions folder): this run goes on below the last one's lines
    SESS.notMoved = name; SESS.from = SESS.from or {}; SESS.from[name] = size  -- a bug report takes this run's part only
    return
  end
  local idx, list = dir .. name .. "_index.txt", {}
  local f = io.open(idx, "rb")
  if f then
    for x in f:lines() do
      x = x:gsub("%s+$", "")
      if x ~= file and x:sub(1, #name + 1) == name .. "_" and x:match("^[%w_%-]+%.txt$") and not x:match("_index%.txt$") then list[#list + 1] = x end
    end
    f:close()
  end
  list[#list + 1] = file
  while #list > SESS.keep do os.remove(dir .. table.remove(list, 1)) end      -- only files this list named
  f = io.open(idx, "wb"); if f then f:write(table.concat(list, "\n"), "\n"); f:close() end
  SESS.moved = (SESS.moved or 0) + 1
end

-- privacy (see above)
local PRIV = { t = -10, names = {} }
local function ciPat(s)                         -- a plain text as a Lua pattern, letters in either case
  return (s:gsub("[%a%p]", function(c) if c:match("%a") then return "[" .. c:lower() .. c:upper() .. "]" end; return "%" .. c end))
end
local function userNames()
  if PRIV.users then return PRIV.users end
  local u = {}
  local function add(n) if n and n ~= "" then u[#u + 1] = { low = n:lower(), pat = "([\\/])" .. ciPat(n) } end end
  add(os.getenv("USERNAME"))
  local prof = (os.getenv("USERPROFILE") or ""):gsub("[\\/]+$", "")
  local leaf = prof:match("[\\/]([^\\/]+)$")
  if leaf and leaf:lower() ~= (os.getenv("USERNAME") or ""):lower() then add(leaf) end
  PRIV.users = u
  return u
end
local function slotName(slot) slot = tostring(slot); if slot == "0" or slot == "host" then return "host" end; return ((slot:gsub("^friend", "")):gsub("^(%d+)$", "friend %1")) end
-- Steam display names this copy knows (the host's player list, the Steam status), longest first; read at most every 2 s
local function steamNames()
  local t = os.clock()
  local S = C.s
  local disp = S and S.display
  if t - PRIV.t < 2.0 and disp == PRIV.disp then return PRIV.names end     -- (the host's list is a new table when it changes)
  PRIV.t = t; PRIV.disp = disp
  local list = {}
  if S and S.display then for slot, nm in pairs(S.display) do if type(nm) == "string" and #nm >= 3 then list[#list + 1] = { nm, slotName(slot) } end end end
  local st = rawget(C, "steam")
  if st and st.on and st.status then
    local ok, s = pcall(st.status)
    if ok and s and s.players then for _, p in ipairs(s.players) do if type(p.name) == "string" and #p.name >= 3 then list[#list + 1] = { p.name, slotName(p.slot or "?") } end end end
  end
  table.sort(list, function(a, b) return #a[1] > #b[1] end)
  for _, e in ipairs(list) do e.low = e[1]:lower(); e.pat = ciPat(e[1]); e.to = e[2]:gsub("%%", "%%%%") end
  PRIV.names = list
  return list
end
local function scrub(line)
  if line:find("[Uu][Ss][Ee][Rr][Ss][\\/]") then line = line:gsub("([\\/][Uu][Ss][Ee][Rr][Ss][\\/])[^\\/\r\n\"']+([\\/])", "%1<user>%2") end
  local low
  for _, u in ipairs(userNames()) do
    low = low or line:lower()
    if low:find(u.low, 1, true) then line = line:gsub(u.pat, "%1<user>"); low = nil end
  end
  for _, e in ipairs(steamNames()) do
    low = low or line:lower()
    if low:find(e.low, 1, true) then line = line:gsub(e.pat, e.to); low = nil end
  end
  if line:find("7656119", 1, true) then line = line:gsub("%f[%d]7656119%d%d%d%d%d%d(%d%d%d%d)%f[%D]", "<id..%1>") end
  return line
end
C.scrub = scrub
local function plainReplace(s, from, to)
  local out, i = {}, 1
  while true do
    local a, b = s:find(from, i, true)
    if not a then break end
    out[#out + 1] = s:sub(i, a - 1); out[#out + 1] = to; i = b + 1
  end
  out[#out + 1] = s:sub(i)
  return table.concat(out)
end

local function ue4ssVersion()
  if SESS.ue4ss then return SESS.ue4ss end
  SESS.ue4ss = "not read"
  local f = io.open(MODDIR .. "/../../UE4SS.log", "rb")
  if f then
    local head = f:read(4096) or ""; f:close()
    local v, sha = head:match("UE4SS %- (v[^\r\n]-) %- Git SHA #(%x+)")
    if v then SESS.ue4ss = v .. ", git " .. sha end
  end
  return SESS.ue4ss
end
local function header(name)
  local S = C.s
  local t = string.format("%.3f", now())
  return t .. string.format(" session: Manor Lords Co-op %s, log of %s, run %d started %s (this PC's clock)%s\n", C.version, name, C.runT, os.date("%Y-%m-%d %H:%M:%S", C.runT),
                            SESS.pid and (", process " .. SESS.pid) or "")      -- (lane 62: the process id, once the native piece told it)
      .. t .. string.format(" session: role %s, game version %s, UE4SS %s, earlier logs in link\\sessions (newest %d per name), log size cap %s MB%s\n",
           tostring(S and S.role), SESS.gameVer or "read later", ue4ssVersion(), SESS.keep, tostring(C.logCapMB),
           SESS.notMoved == name and " (the last run's log could not be moved: it is above this line)" or "")
end
local KEEPW = { "error", "fail", "warn", "crash", "watchdog", "refus", "fault", "exception", "session:", "bug report" }
local function keepPastCap(line)
  local l = line:lower()
  for _, w in ipairs(KEEPW) do if l:find(w, 1, true) then return true end end
  return false
end

local function logBody(fmt, ...)
  local S = C.s; if not S then return end
  local ok, msg = pcall(string.format, fmt, ...)
  local name = S.name
  if not SESS.names[name] then pcall(rotate, name); SESS.hdr = name end      -- (lane 61) this run's first line of this name
  local line = string.format("%.3f %s\n", now(), ok and msg or fmt)
  local okS, sl = pcall(scrub, line); if okS then line = sl end
  local f = logFile(LINK .. name .. "_log.txt")
  if f then
    if SESS.hdr == name then SESS.hdr = nil; local h = header(name); f:write(h); LOGF.size = LOGF.size + #h end
    if C.early then local e = table.concat(C.early); f:write(e); LOGF.size = LOGF.size + #e; C.early = nil end
    if LOGF.size > C.logCapMB * 1048576 and not keepPastCap(line) then        -- (lane 61) the size cap
      SESS.dropped = (SESS.dropped or 0) + 1
      local t = os.clock()
      if t - (SESS.dropT or -1e9) < 60.0 then return end
      SESS.dropT = t
      line = string.format("%.3f log size cap %s MB reached: %d line(s) left out since the last such line; only warnings, faults and session lines are written\n", now(), tostring(C.logCapMB), SESS.dropped)
      SESS.dropped = 0
    end
    if not f:write(line) then C.logClose()
    else f:flush(); LOGF.size = LOGF.size + #line end
  else
    C.early = C.early or {}
    if #C.early < 300 then C.early[#C.early + 1] = line end
  end
end
-- (lane 61) a fault in the log's own steps (turnover, scrub, cap) never reaches the caller (a module's step)
local function log(fmt, ...) pcall(logBody, fmt, ...) end

-- (lane 62) EVERY COUNTED ERROR LEAVES A LINE. S.nerr ("N tick error(s) this run" in a bug report) was raised at eleven
-- places; six of them wrote nothing (a module's tick, a module's message handler, the squad mirror, a delayed step,
-- the two calls of the army module's order step), and the others only the first five errors of a run. First public
-- session (2026-11-17): a friend's report said "1 tick error(s) this run" and no log had a line for it.
-- Now every place counts through here: the first five errors of a run and the first of every different text get their
-- own line; repeats of a text already written are counted and told once a minute ("errors: N more ..."), also when
-- no further error comes (C.errFlush from the session step every 2 s, and before a bug report is made).
local ERRL = { seen = {}, nseen = 0, quiet = 0, t = -1e9 }
local function countErr(S, where, e)
  S.nerr = (S.nerr or 0) + 1
  local msg = tostring(where) .. ": " .. tostring(e)
  S.lastErr = msg
  local fresh = not ERRL.seen[msg] and ERRL.nseen < 200       -- (200 different texts at most get a line of their own)
  if fresh then ERRL.seen[msg] = true; ERRL.nseen = ERRL.nseen + 1 end
  if fresh or S.nerr <= 5 then log("error %d in %s (role %s): %s", S.nerr, tostring(where), tostring(S.role), tostring(e))
  else ERRL.quiet = ERRL.quiet + 1; ERRL.last = msg end
end
C.countErr = countErr                  -- (a module may count its own caught error the same way)
function C.errFlush(force)
  if ERRL.quiet == 0 then return end
  local t = os.clock()
  if not force and t - ERRL.t < 60.0 then return end
  ERRL.t = t
  local S = C.s
  log("errors: %d more since the last such line, each a repeat of an error written before (%d this run); the last: %s", ERRL.quiet, S and S.nerr or 0, tostring(ERRL.last))
  ERRL.quiet = 0
end

local function later(dt, fn) local S = C.s; S.later[#S.later + 1] = { t = os.clock() + dt, fn = fn } end

-- ---- lane 45: what the mod costs, always on (two os.clock reads per step; no garbage). C.cost.step[name] per core step
-- and per module ("<module>" its tick, "<module>:msg" its message handling): n calls, ms in all, longest; the same
-- since the last minute line (wn, wms, wmax). C.cost.tick: the whole mod per frame. Lines and bytes sent and read, the
-- Lua heap and the collector (a tick in which the heap shrank had a collector step). A line "cost:" in the log once
-- a minute; probes read the totals (research/.../lanes/lane_s21_45/probes/x45_cost.lua).
local K = { step = {}, tick = { n = 0, ms = 0, max = 0, wn = 0, wms = 0, wmax = 0 }, over8 = 0, over16 = 0, over50 = 0, wover8 = 0,
            sN = 0, sB = 0, rN = 0, rB = 0, gcN = 0, gcMs = 0, wgcN = 0, kbMax = 0, wT = os.clock() }
C.cost = K
local function kAdd(name, ms)
  local s = K.step[name]
  if not s then s = { n = 0, ms = 0, max = 0, wn = 0, wms = 0, wmax = 0 }; K.step[name] = s end
  s.n = s.n + 1; s.ms = s.ms + ms; if ms > s.max then s.max = ms end
  s.wn = s.wn + 1; s.wms = s.wms + ms; if ms > s.wmax then s.wmax = ms end
  if ms > K.fMax and name ~= "dev" then K.fMax = ms; K.fName = name end     -- this frame's dearest step
end
K.fMax = 0; K.long = {}; K.longI = 0; K.msgName = {}
C.costAdd = kAdd                       -- modules may count their own parts ("scene:read" ...)
-- lane 45: the Lua collector in generational mode (Lua 5.4.7, the mod loader's). Nearly all of the mod's garbage
-- dies young (reflected values, places, strings of one tick: about 7 MB a second in sitting b0); a young collection
-- touches only what is new, where the incremental mode walks the whole heap (25 to 40 MB) again and again.
pcall(collectgarbage, "generational")                   -- (a Lua before 5.4 has no such mode: the call is then left)

-- Squad numbers are per-copy counters too: a squad created during a session gets a different number on each copy.
-- The host announces every new squad; each friend creates it and keeps a translation table (host number <-> local number).
-- (lane 48, round 3) a host number with no tie of its own is this copy's squad of the same number (both copies have
-- it from one save) ONLY when that local squad is not tied to another host squad and was not made here: a squad this
-- copy made (for the host, or the game made with a camp) never answers for a host number it does not carry
-- (t7: the friend's own camp squad got the number of the host's new squad). Such a number gives -1 (no squad).
local function toLocal(h)
  if not h then return h end
  local S = C.s; local l = S.h2l[h]
  if l then return l end
  if S.l2h[h] or (S.madeHere and S.madeHere[h]) then return -1 end
  return h
end
local function toHost(h) return (h and C.s.l2h[h]) or h end

-- ---------------------------------------------------------------- game objects
local function objs()
  local S = C.s
  if not valid(S.eng) then
    -- (lane 59) the world this copy was attached to is gone (or none yet): its lord, squad component and helper go
    -- with it. They were kept until the next world attached, and what runs with no world (the modules' idle steps,
    -- a join line, the host's goodbye) called them with nothing but valid() in between.
    S.p1 = nil; S.sc = nil; S.hp = nil
    S.eng = FindFirstOf("RTSMultiEngineCPP")
    if not valid(S.eng) then S.eng = nil; S.reattach = nil; S.nkOrig = nil; return nil end
    S.sc = FindFirstOf("SquadComponent")
    -- (lane 59) S.sameWorld: C.setRole attached the SAME world again (no load): its objects live on. S.loads counts
    -- the worlds that really are new ones (S.worlds also counts every attach by C.setRole): what a module keeps of a
    -- world (an object, a task record) it stamps with S.loads, and never uses under another number.
    S.sameWorld = S.reattach == true; S.reattach = nil
    if not S.sameWorld then S.loads = (S.loads or 0) + 1; S.nkOrig = nil end
    -- (lane 82, task 82w) item 1's notes of task 82u name squads and companies by this copy's numbers of ONE world: a
    -- fresh world uses the same numbers again, so a note of the world before could make a squad's removal there read
    -- as a company's dismissal. The same world attached again keeps them (its squads and a press of the last 30 s).
    if not S.sameWorld then S.m82coOf = nil; S.m82disCo = nil; S.m82sel = nil end
    S.hp = nil; S.pawns = nil; S.pawnsT = 0; S.known = {}; S.sq = {}; S.chase = {}; S.later = {}; S.mir = {}; S.mirT = {}; S.host = {}; S.mine = {}; S.uidIndex = nil; S.h2l = {}; S.l2h = {}; S.madeHere = {}; S.campSq = nil; S.baseDone = false; S.sqNew = nil; S.engAddr = nil; S.setPaused = nil; S.setSpeed = nil; S.agree = false; S.worldT = os.clock(); S.milSeen = nil; S.mercNames = nil; S.mercGone = nil; S.freshT = nil; S.hireSent = nil; S.rmQ = nil; S.rmDone = nil; S.busyT = nil; S.rsSeen = nil; S.rmByMod = nil; S.raiseSeen = nil; S.raiseSent = nil; S.rallyQ = nil; S.rallyT = nil; S.homeT = nil; S.homeDone = nil; S.removing = nil; S.pauseCatch = nil; S.pcCut = nil      -- a fresh world: nothing set by the mod yet, so nothing the player could have changed
    S.hostLists = nil; S.lsReg = nil; S.lsHome = nil; S.lsCallT = nil; S.lsLook = nil; S.retShortT = nil; S.msHold = nil     -- (lane 82, tasks 82e, 82f) the host's lists of the world before (it sends them again within 10 s); its buildings
    S.worlds = S.worlds + 1
    C.bodyHostId = {}                                                  -- (lane 64, item 1) the host's ids of this copy's bodies: of that world only
    local BH = rawget(C, "bodyHold")                                   -- (lane 64, task 64f) held death lines name the world before: dropped
    if BH then if #BH.q > 0 then S.stats.bodyHoldDropped = (S.stats.bodyHoldDropped or 0) + #BH.q; log("bodies: %d held death line(s) of the host dropped (a new world)", #BH.q) end; BH.open = false; BH.q = {} end
    local cf = io.open(LINK .. "dev_crumbs.txt", "rb"); S.crumbN = cf and 3 or 0; if cf then cf:close() end
    log("world %d attached", S.worlds)
  end
  local p1 = S.eng.playerRef
  if not valid(p1) or not valid(S.sc) then return nil end
  S.p1 = p1
  FR.eng = S.eng; FR.p1 = p1                                   -- lane 45: valid for the rest of this tick
  return S.eng, p1, S.sc
end

local function helper()
  local S = C.s
  if valid(S.hp) then return S.hp end
  local p1 = S.p1; local L = p1:K2_GetActorLocation(); local r = p1:K2_GetActorRotation()
  S.hp = p1:GetWorld():SpawnActor(p1:GetClass(), { X = L.X, Y = L.Y, Z = L.Z + 5000.0 }, { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll })
  C.quietHelper()
  log("helper lord created, its autosave timer stopped")
  return S.hp
end

-- The helper is a second copy of the player's lord object, so it starts its own 600 s autosave timer when created.
-- Left running, it writes the game's autosave ten minutes later (this overwrote a real save twice during development).
-- Stop it at creation and keep checking. On a friend's copy the player's own timer is stopped too: friends never save.
function C.quietHelper()
  local S = C.s; if not S then return end
  local KSL = S.KSL; if not valid(KSL) then KSL = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"); S.KSL = KSL end
  local function stop(pawn, who)
    if valid(pawn) and KSL:K2_IsTimerActiveHandle(pawn, pawn.autosaveHandle) then
      KSL:K2_PauseTimerHandle(pawn, pawn.autosaveHandle); S.stats.autosaveStops = (S.stats.autosaveStops or 0) + 1
      log("autosave timer stopped on %s", who)
    end
  end
  stop(S.hp, "helper")
  if S.role == "friend" then stop(S.p1, "player (friend copy)") end
  -- helpers left behind by an earlier start of the mod in the same world (development reloads)
  if not S.orphanT or os.clock() - S.orphanT > 30.0 then
    S.orphanT = os.clock()
    local me = S.p1:GetAddress()
    for _, pw in ipairs(FindAllOf("MyPawnCPP_BP3_C") or {}) do if valid(pw) and pw:GetAddress() ~= me then stop(pw, "extra lord object") end end
  end
end

local function pawns()
  local S = C.s
  if not S.pawns or os.clock() - S.pawnsT > 3.0 then S.pawns = FindAllOf("PawnCPP") or {}; S.pawnsT = os.clock() end
  -- (lane 55) the list is up to 3 s old: only the lords that are alive in this frame are handed out (every caller
  -- also checks valid() itself; this keeps a new caller from touching a lord freed since the list was taken)
  local t = {}
  for _, pw in ipairs(S.pawns) do if valid(pw) then t[#t + 1] = pw end end
  return t
end

-- (lane 64, task 64d: the lead's item of 2026-11-20; research/.../lane_s21_64/design_deathregion.txt) A SOLDIER'S BODY
-- IN THE HOST'S REGION. The game puts a body on the corpse list of the dead man's currentRegion (SMUnit::just_die),
-- and it gives every man of a squad the region of the squad's CENTRE (SMUnit::updateCurrentRegion with squadCenter,
-- run by the squad's own man every tenth tick). Each copy works its squad centres out itself: a squad fighting across
-- a border can have its centre in one region on the host and in the next one on a friend, and every man of it who dies
-- then lies in the other region there (l64pin20: 5 of 15 bodies for 30 game days; lane 83's run A: 2, 16 days). So the
-- host's death line names, for each dead man, the region whose corpse list holds his body, and a friend gives its man
-- that region right before his death, as the game's own update writes it (a plain pointer, no list kept by it).
-- Off: Coop.deathRegion = false (console), on the host (no regions sent) or on a friend (not used).
local function regionTag(r)
  local ok, k = pcall(function() return r.regionUniqueTag:ToString() end)
  if not ok or type(k) ~= "string" or k == "" or k == "None" then return nil end
  return (k:gsub("[^%w_%.]", "_"))                    -- (the events module's rkey form)
end
-- host: the region whose corpse list holds this dead man's body, looked for by address (his own currentRegion can be
-- updated again by his own place once he has left his squad), else his currentRegion; "-" when neither is read
local function bodyRegion(u)
  local a; pcall(function() if valid(u) then a = u:GetAddress() end end)
  if not a then return "-" end
  local found
  pcall(function()
    local arr = C.s.eng.regions
    for i = 1, #arr do
      local r = un(arr[i])
      if valid(r) then
        local c = r.corpses
        for j = #c, 1, -1 do                           -- (the newest body is the last one)
          local x = un(c[j])
          local okA, xa = pcall(function() return x:GetAddress() end)
          if okA and xa == a then found = r; break end
        end
        if found then break end
      end
    end
  end)
  if not found then pcall(function() local r = u.currentRegion; if valid(r) then found = r end end) end
  return (found and regionTag(found)) or "-"
end
-- friend: the man takes the host's region of his body, right before he dies
local function deathRegion(u, tag)
  local S = C.s
  if C.deathRegion == false or not tag or tag == "-" then return end
  local r
  pcall(function()
    local arr = S.eng.regions
    for i = 1, #arr do local x = un(arr[i]); if valid(x) and regionTag(x) == tag then r = x; break end end
  end)
  if not r then S.stats.deathRegionUnknown = (S.stats.deathRegionUnknown or 0) + 1; return end
  local cur; pcall(function() cur = u.currentRegion end)
  local curA; pcall(function() if valid(cur) then curA = cur:GetAddress() end end)
  if curA and curA == r:GetAddress() then S.stats.deathRegionSame = (S.stats.deathRegionSame or 0) + 1; return end
  local was = (curA and regionTag(cur)) or "-"
  local ok = pcall(function() u.currentRegion = r end)
  local back; pcall(function() local b = u.currentRegion; if valid(b) then back = b:GetAddress() end end)
  if ok and back == r:GetAddress() then
    S.stats.deathRegionSet = (S.stats.deathRegionSet or 0) + 1
    if S.stats.deathRegionSet <= 10 then log("death: a man dies in %s as on the host (his squad's region here: %s)", tag, was) end
  else
    S.stats.deathRegionFailed = (S.stats.deathRegionFailed or 0) + 1
    if S.stats.deathRegionFailed <= 3 then log("death: the host's region %s could not be given to a man here (%s)", tag, ok and "it did not stick" or "the write failed") end
  end
end

-- A death the host decided, applied on this copy. The game's own combat code marks a soldier "deathInCombat" before he
-- dies; without the mark the game books a family grief entry (static read, registry/native5/report.txt), which
-- would pull approval apart between copies. Tag append and death tried live on one soldier (README session 17).
-- (lane 64) regTag: the host's region of his body (the death line), given to him first (see deathRegion)
-- (lane 64, item 1) hostId: the host's unit id of that man (the death line), kept by his body's address for the corpse
-- rule's pairing (coop_x_events.lua placePairs); a death without it clears what that address had
local function hostKill(u, regTag, hostId)
  if C.men and C.men.gone then pcall(C.men.gone, u) end   -- (lane 43) out of the native table of held men before he dies
  pcall(function() local t = u.Tags; t[#t + 1] = FName("deathInCombat") end)
  if regTag then pcall(deathRegion, u, regTag) end
  -- (lane 88, round 18; an address is not a name) with this copy's own unit id of the man: the host's id belongs to
  -- this body only, not to a later body in its memory (coop_x_events.lua hostIdOf)
  pcall(function()
    local a = u:GetAddress()
    if a then
      C.bodyHostId = C.bodyHostId or {}
      local okI, own = pcall(function() return math.floor(tonumber(u.UniqueID) or -1) end)
      C.bodyHostId[a] = hostId ~= nil and { id = hostId, own = okI and own or nil } or nil
    end
  end)
  u:just_die()
end

-- (lane 64, task 64f) THE DEATHS OF ONE HOST TICK DIE TOGETHER HERE (research/.../lane_s21_64/design_bodytick.txt).
-- The host sends "UB" before the first death line of a tick in which its bodies changed (bodyLook) and "UE" after the
-- last module's line of that tick. A friend reads the host's file wherever the host's writing of its tick is (forced
-- l64dk1, case G: two D lines of ONE host tick, 0.0 ms apart there, came in two ticks here, 0.12 s apart). So between a
-- UB and its UE the death lines (the core's D, the events module's E PD and E AD) are not carried out when read: each
-- puts its step on one list (C.bodyHeld), and UE carries the list out back to back, in the order read, inside the
-- reading of the UE line, before any module's tick: no module (the check's reads among them) sees one without the
-- others. A lost UE: the list goes 1.0 s after the UB (friendInbox) or at the next UB. A load (Coop.hold) or a new world:
-- the list is dropped (its steps name units of the world before). Nothing waits for a body no line names: the hold ends
-- at the host's UE. Test switch (either copy): Coop.m64bodyTick = false: no UB/UE sent, nothing held.
C.bodyHold = C.bodyHold or { open = false, t = 0, q = {} }
function C.bodyHeld(fn, what)
  local H = C.bodyHold
  if C.m64bodyTick == false or not H.open or H.running then return false end
  H.q[#H.q + 1] = { fn = fn, what = what }
  local S = C.s; if S and S.stats then S.stats.bodyHeld = (S.stats.bodyHeld or 0) + 1 end
  return true
end
local function bodyRelease(S, why)
  local H = C.bodyHold
  H.open = false
  local q = H.q; H.q = {}
  if #q == 0 then return 0 end
  H.running = true
  for _, x in ipairs(q) do local ok, e = pcall(x.fn); if not ok then countErr(S, "bodyHold " .. tostring(x.what), e) end end
  H.running = false
  if why ~= "UE" then S.stats.bodyHoldLate = (S.stats.bodyHoldLate or 0) + 1; log("bodies: %d death line(s) of the host held since its UB carried out %s", #q, why) end
  return #q
end
local function bodyDrop(S, why)
  local H = C.bodyHold
  if H.open or #H.q > 0 then
    if #H.q > 0 then S.stats.bodyHoldDropped = (S.stats.bodyHoldDropped or 0) + #H.q; log("bodies: %d held death line(s) of the host dropped (%s)", #H.q, why) end
    H.open = false; H.q = {}
  end
end

-- every squad handle in the world, and the set commanded by the local player
local function allSquads()
  local S = C.s; local list, mine = {}, {}
  local me = S.p1:GetAddress()
  for _, pw in ipairs(pawns()) do
    if valid(pw) then
      local isMe = pw:GetAddress() == me
      local arr = pw.commandedSquads
      for i = 1, #arr do local h = arr[i].Value; if h and h ~= 0 then list[#list + 1] = h; if isMe then mine[h] = true end end end
    end
  end
  S.mine = mine
  return list
end

-- ---------------------------------------------------------------- squads
local function sqValid(h) return h ~= nil and h ~= 0 and C.s.sc:IsValidSquad({ Value = h }) end

-- Paused or not. The game's own flag (PawnCPP.bIsPlayerPaused) is not enough: a click on a speed button while paused
-- starts time again and leaves the flag set (session 21, read on the host: flag true, speed 1.0, the date moving;
-- the friend followed the flag and stayed paused). Paused = the flag is set AND the speed is 0.
local function isPaused() local S = C.s; return (S.p1.bIsPlayerPaused and (tonumber(S.eng.gameSpeed) or 0) <= 0.001) and true or false end
-- Pause or un-pause with the game's own calls. A flag left set while time runs is cleared first (unPauseGame in that
-- state clears the flag and leaves the speed alone: seen live), so pauseGame then really stops time.
local function setPaused(want)
  local p1 = C.s.p1
  if want then
    if not isPaused() then
      if p1.bIsPlayerPaused then p1:unPauseGame() end
      p1:pauseGame()
    end
  elseif p1.bIsPlayerPaused then p1:unPauseGame() end
end

local function sqState(h)
  local sc = C.s.sc; local s = sc:GetSquad({ Value = h }); local sk = {}
  for i = 1, #s.activeSkills do sk[#sk + 1] = tonumber(un(s.activeSkills[i])) or -1 end
  table.sort(sk)
  return { h = h, n = sc:GetUnitCount({ Value = h }), ctl = s.Control, tgt = s.targetSquad.Value,
           tx = s.TargetLocation.X, ty = s.TargetLocation.Y, tz = s.TargetLocation.Z,
           lx = s.lastSquadTargetPosition.X, ly = s.lastSquadTargetPosition.Y, lz = s.lastSquadTargetPosition.Z,
           push = s.pushStance, behav = s.behaviourStance, sk = sk, skKey = table.concat(sk, "+"),
           cx = s.WeightedCenter.X, cy = s.WeightedCenter.Y, eng = s.isEngaged and true or false,
           rs = tonumber(s.rallyingStatus) or 0, mil = (tonumber(s.squadType) or 0) == 1, merc = (tonumber(s.squadType) or 0) == 2, ret = (tonumber(s.squadType) or 0) == 3,
           rod = tonumber(s.ralliedOnDay) or -1 }, s   -- rally status (0 = at home), militia unit; (task 82j) the day it was called up
end

local function unitsOf(h)
  local s = C.s.sc:GetSquad({ Value = h }); local t = {}
  for i = 1, #s.unitArr do local u = un(s.unitArr[i]); if valid(u) then t[#t + 1] = u end end
  return t, s
end

-- the lord through which an order for this squad is issued: its own lord for other lords' squads, the helper for ours
local function issuer(s)
  local op = s.ownerPawn
  if valid(op) and op:GetAddress() ~= C.s.p1:GetAddress() then return op end
  return helper()
end

local function commit(h)
  local sc = C.s.sc; if sc:GetUnitCount({ Value = h }) == 0 then return end
  local cur = sc:IsSkillActiveForSquad({ Value = h }, SPREAD)
  sc:SetSkillActive({ Value = h }, SPREAD, not cur, true); sc:SetSkillActive({ Value = h }, SPREAD, cur, true)
end
-- (lane 70) a LINE made by formALineArmy takes with the halt skill switched off instead: measured on the host (lane 70
-- report, part 4), commit() formed the squad at the spread-out spacing (180) whatever its own spread was (120 / 95),
-- because the formation is made in the "on" switch and not again in the "off" one: a mod-given line had wider files
-- and more ranks than the same line drawn by the player (the live G135: host 4 ranks, friend 3). SetSkillActive(halt,
-- false) forms it once at the squad's own spread and orders it.
-- Not for a squad in a fight or just halted out of one (moveOrder, sendPlace): there the old commit, as before (the
-- first camp fight with halt-off everywhere had the friend's militia up to 15 m off the host's; lane 70 report).
-- Test switch (console): Coop.m70commit = false gives the old commit everywhere.
local haltAt = {}
local function commitLine(h)
  local sc = C.s.sc; if sc:GetUnitCount({ Value = h }) == 0 then return end
  local s = sc:GetSquad({ Value = h })
  if C.m70commit == false or s.isEngaged or s.targetSquad.Value ~= 0 or (haltAt[h] and os.clock() - haltAt[h] < 1.0) then commit(h); return end
  sc:SetSkillActive({ Value = h }, HALT, false, true)
end

local function doMove(h, t)
  -- never order a squad that has no men: the game crashes on it (access violation reading 0x318; session 20 on a
  -- friend's copy, and again on the host when a friend's rally also sent a move for a unit still empty there)
  if C.s.sc:GetUnitCount({ Value = h }) == 0 then return end
  local s = C.s.sc:GetSquad({ Value = h }); local c = s.WeightedCenter
  local g = C.s.p1:getCurrentSquadLineProjection({ Value = h })
  local half = math.max(300.0, math.sqrt((g.A.X - g.B.X) ^ 2 + (g.A.Y - g.B.Y) ^ 2) / 2)
  local dx, dy = t.X - c.X, t.Y - c.Y; local len = math.sqrt(dx * dx + dy * dy); if len < 1 then dx, dy, len = 1, 0, 1 end
  local px, py = -dy / len, dx / len
  local a = { X = t.X - px * half, Y = t.Y - py * half, Z = t.Z }; local b = { X = t.X + px * half, Y = t.Y + py * half, Z = t.Z }
  -- (lane 70) a friend's copy takes the host's line of this squad when the host's shape stands at that place
  -- (coop_x_army.lua C.formLine); every copy notes the line it gave (C.formed: the host sends that shape to friends)
  if C.formLine then local ok, a2, b2 = pcall(C.formLine, h, t.X, t.Y); if ok and a2 then a, b = a2, b2 end end
  issuer(s):formALineArmy({ { Value = h } }, { A = a, B = b }, FName("None"), { A = a, B = b }); commitLine(h)
  if C.formed then pcall(C.formed, h, a, b, "move") end
end

-- a move that also pulls the squad out of a fight: halt now, move a moment later
local function moveOrder(h, t)
  C.s.mirTo = C.s.mirTo or {}; C.s.mirTo[h] = { x = t.X, y = t.Y }     -- (lane 81) where the mod sent it: see scanOrders
  local s = C.s.sc:GetSquad({ Value = h })
  if s.isEngaged or s.targetSquad.Value ~= 0 then
    C.s.sc:SetSkillActive({ Value = h }, HALT, true, true); haltAt[h] = os.clock()
    later(0.08, function() if sqValid(h) then doMove(h, t) end end)
  else doMove(h, t) end
end

local function attackOrder(h, e)
  if not sqValid(h) or not sqValid(e) then return "gone" end
  local a, s = unitsOf(h); local d = unitsOf(e)
  if #a == 0 or #d == 0 then return "empty" end
  if C.attackNative and C.attackNative(h, e) == "ok" then return "ok" end   -- (lane 37) the right click's own attack (coop_x_army.lua)
  issuer(s):projectAttackFormation(a, d, true); commit(h)
  return "ok"
end

-- ---------------------------------------------------------------- link (files)
-- LINK FILE TURNOVER (lane 33, 2026-11-13). NOT RUN IN THE GAME YET: designed and checked offline only (the Steam DLL's
-- mock test; research/2026-11-10-game-probe/lanes/lane_s21_33/report.txt). The lead runs it on test copies first.
-- A player's file is a chain: <name>.txt, then <name>.2.txt, <name>.3.txt, ... When the file this copy writes is over
-- the limit, the copy makes the next file, writes "<seq> <wallclock> ~NEXT <k>" as the last line of the old one and
-- goes on in the new one. Readers (recv below, the Steam DLL) follow that line; recv never hands it to a module.
-- 30 s after a turnover the files older than the two before the current one are deleted, and <name>.txt becomes the
-- one-line pointer "0 0.000 ~NEXT <oldest file kept>", so a copy that starts reading finds the chain. A reader may so
-- be two whole files behind (8 MB at the default limit, about ten minutes at speed 8 with four friends) and lose nothing.
-- A place in a player's lines (ends[], rewind) is (file - 1) * 2^40 + offset: in the first file, the plain offset.
-- Limit: Coop.linkCut (bytes; 0 = never) if set, else COOP_LINK_CUT_MB from the environment, else 4 MB while the Steam
-- link (DLL 0.2 or later, which follows the chain) hosts or has joined a game; else never (coop-link.ps1 does not follow).
local SEGPOS, CUT_KEEP, CUT_WAIT = 1099511627776, 2, 30.0
local CUT_ENV = tonumber(os.getenv("COOP_LINK_CUT_MB") or "")
local function segFile(who, k) return LINK .. who .. ((k or 1) > 1 and ("." .. k) or "") .. ".txt" end
local function nextMark(line) local k = line:match("^%S+ %S+ ~NEXT ([1-9]%d?%d?%d?%d?%d?)$"); return k and tonumber(k) or nil end
local function exists(p) local f = io.open(p, "rb"); if f then f:close(); return true end; return false end
local function fsize(p) local f = io.open(p, "rb"); if not f then return nil end; local s = f:seek("end"); f:close(); return s end

-- the chain on disk: the numbered files found by following the "~NEXT" lines from <who>.txt, and the newest file
local function segChain(who)
  local list, k, last = {}, 1, 1
  for _ = 1, 100000 do
    local f, nx = io.open(segFile(who, k), "rb"), nil
    if f then
      last = k; if k > 1 then list[#list + 1] = k end
      local size = f:seek("end"); f:seek("set", math.max(0, size - 120)); local tail = f:read("a") or ""; f:close()
      local ln = tail:match("\n([^\n]*)\n$") or (size <= 120 and tail:match("^([^\n]*)\n$"))
      nx = ln and nextMark((ln:gsub("\r$", "")))
      if not nx or nx <= k then break end
    else
      if k == 1 then break end
      for j = k + 1, k + 64 do if exists(segFile(who, j)) then nx = j; break end end   -- a deleted file: step over it
      if not nx then break end
    end
    k = nx
  end
  return list, last
end

-- a reader that starts at the end of a player's lines (nil when that player has no file yet)
-- (lane 62) HISTORY WITHOUT COMPARING TWO CLOCKS. A line of another player is "written before this session" when it
-- was in that player's file before this copy began to read it. Until now that was asked of the clocks: the SENDER's
-- stamp against THIS copy's start time minus 1 s (seven places). Two PCs' clocks differ (0.3 to 0.9 s seen live, and
-- drifting): a friend whose clock is more than 1 s ahead threw the host's lines of its first seconds away, and a
-- host dropped a friend's first orders the same way. Now the reader remembers the LAST line that was in the file
-- when it began (its stamp and number, both the sender's own): a line is history when it is not later than that one,
-- by the sender's clock and count alone (C.stale). A file that was empty or missing then has no history. When the
-- file is written anew (it got shorter, or starts with other bytes: that player started again) the mark goes.
local function readerAtEnd(who)
  local _, k = segChain(who)
  local f = io.open(segFile(who, k), "rb"); if not f then return nil end
  local R = { seg = k, off = f:seek("end"), part = "" }
  f:seek("set", math.max(0, R.off - 4096)); local tail = f:read("a") or ""; f:close()
  local last; for l in tail:gmatch("([^\n]*)\n") do if l:match("^%d+ [%d%.]+ ") then last = l end end
  if last then R.floorSeq, R.floorWall = tonumber(last:match("^(%d+) ")), tonumber(last:match("^%d+ ([%d%.]+) ")) end
  return R
end
-- is this line of that player history (see above)?  w: the line's words (number, stamp, kind ...)
local function stale(peer, w)
  local S = C.s; local R = S and S.readers and S.readers[peer]
  local wall = tonumber(w[2])
  if not (R and R.floorWall and wall) then return false end
  if wall < R.floorWall then return true end
  return wall == R.floorWall and (tonumber(w[1]) or math.huge) <= (R.floorSeq or -1)
end
C.stale = stale

-- this copy starts its own lines afresh: empty <who>.txt first, then delete the numbered files (a reader whose file is
-- gone and that finds no later one then starts again at <who>.txt, as when a file gets shorter)
local function linkReset(S, who)
  local list, last = segChain(who)
  local f = io.open(segFile(who, 1), "wb"); if f then f:close() end
  for _, k in ipairs(list) do os.remove(segFile(who, k)) end
  os.remove(segFile(who, last + 1))                             -- made a moment before a crash, before its "~NEXT" line
  S.outName, S.outSeg, S.cutLow, S.cutT, S.outSize = who, 1, 1, nil, 0
  S.stale = {}; for _, k in ipairs(list) do if exists(segFile(who, k)) then S.stale[#S.stale + 1] = k end end   -- in use: tried again
  S.staleT = os.clock()
end

local function cutLimit(S)
  if S.cutLimT and os.clock() - S.cutLimT < 1.0 then return S.cutLim end
  S.cutLimT = os.clock()
  local v = tonumber(C.linkCut)
  if not v and CUT_ENV then v = math.floor(CUT_ENV * 1048576) end
  if not v then
    v = 0
    local st = rawget(C, "steam")
    if st and st.on and st.status then
      local ok, s = pcall(st.status)
      if ok and s and (s.state == "hosting" or s.state == "joined") and (tonumber(s.info and s.info.dll) or 0) >= 0.2 then v = 4 * 1048576 end
    end
  end
  S.cutLim = v
  return v
end

local function outOpen(S)
  if S.outName ~= S.name then
    -- a new name for this copy's lines (the Steam slot changed it): numbered files of that name are left from an earlier
    -- session, and a reader would follow them: start that chain afresh, as a start does
    if #segChain(S.name) > 0 then linkReset(S, S.name) end
    S.outName, S.outSeg, S.cutLow, S.cutT = S.name, 1, 1, nil
  end
  S.out = io.open(segFile(S.name, S.outSeg), "ab")
  S.outSize = S.out and S.out:seek("end") or 0
end

local function cut(S)
  local k = S.outSeg + 1
  local nf = io.open(segFile(S.name, k), "wb"); if not nf then return end      -- the next file first ...
  nf:close()
  S.seq = S.seq + 1
  S.out:write(string.format("%d %.3f ~NEXT %d\n", S.seq, now(), k)); S.out:close()   -- ... then the line pointing to it
  S.outSeg, S.cutT = k, os.clock()
  S.out = io.open(segFile(S.name, k), "ab"); S.outSize = 0
  S.stats.linkCuts = (S.stats.linkCuts or 0) + 1
  log("link: %s.txt turned over, writing %s.%d.txt from now on (lane 33 turnover, not yet run in the game before this)", S.name, S.name, k)
end

-- 30 s after the last turnover: delete the files older than the two before the current one; <name>.txt becomes the pointer
local function cleanOld(S)
  if (S.cutLow or 1) > S.outSeg - CUT_KEEP - 1 or os.clock() - S.cutT < CUT_WAIT then return end
  local was = S.cutLow or 1; S.cutLow = was
  while S.cutLow <= S.outSeg - CUT_KEEP - 1 do
    if S.cutLow >= 2 then local p = segFile(S.outName, S.cutLow); if exists(p) and not os.remove(p) then break end end
    S.cutLow = S.cutLow + 1
  end
  if S.cutLow ~= was then local f = io.open(segFile(S.outName, 1), "wb"); if f then f:write(string.format("0 0.000 ~NEXT %d\n", S.cutLow)); f:close() end end
end

local function send(line)
  local S = C.s
  if not S.out then outOpen(S) end
  if not S.out then return end
  S.seq = S.seq + 1
  local text = string.format("%d %.3f %s\n", S.seq, now(), line)
  S.out:write(text); S.out:flush(); S.stats.sent = S.stats.sent + 1
  if C.orderSent and line:sub(1, 2) == "O " then pcall(C.orderSent, S.seq, line) end      -- (lane 70) every order is logged as it leaves
  S.outSize = (S.outSize or 0) + #text
  K.sN = K.sN + 1; K.sB = K.sB + #text                       -- lane 45
  local lim = cutLimit(S)
  if lim > 0 and S.outSize >= lim then cut(S) end
  if S.cutT and S.out then cleanOld(S) end
  if S.stale and #S.stale > 0 and os.clock() - (S.staleT or 0) < 10.0 then
    local keep = {}; for _, k in ipairs(S.stale) do local p = segFile(S.outName, k); if k > S.outSeg and exists(p) and not os.remove(p) then keep[#keep + 1] = k end end
    S.stale = keep
  end
end

-- (lane 65) THE READ HANDLE IS KEPT. Live, 2026-11-17: a friend's game at 13 to 21 frames a second, its link read
-- 5 to 8 ms a frame (the host 0.26). Every read opened the host's file again, and on a PC that scans a file when it
-- is opened after a write (the Steam piece appends to it every frame), an open costs about 2 ms at 4 KB and 3 ms at
-- 4 MB on the developer's PC (desk bench, lane 65), more on a friend's. Now one handle per player's file stays open
-- and a read is a seek and the new bytes only. The handle is let go:
--   * when the reader moves to another file of the chain (its "~NEXT" line, a deleted file, a rewind);
--   * when a read through it fails;
--   * when the file has not grown for READ_IDLE s. The C runtime's handle does not share delete: while it is open,
--     nobody can delete or replace that file, and the writer's restart (it empties <who>.txt and deletes the
--     numbered files, coop_steam.c mirror_clear, linkReset here) shows to a reader only as its file being gone. A
--     file that has gone quiet is opened again at the next read, after the writer had a frame to delete it.
-- While the host's lines come (several a second) there is no open at all; a quiet file costs one open a second.
local READ_IDLE, READ_GAP = 1.0, 0.25
local function dropHandle(R)
  if R and R.fh then pcall(io.close, R.fh) end
  if R then R.fh, R.fhP = nil, nil end
end
local function closeReaders(S) if S and S.readers then for _, R in pairs(S.readers) do dropHandle(R) end end end
local recvBody
local function recv(peer)                                      -- lane 45: timed (the link file's read cost)
  local t0 = os.clock()
  -- a player whose file does not exist (the host looks for seven friends by name, every 20 ms) is looked for again
  -- once a second, not at every read (b0: 95 opens a second on the host, 0.46 ms a frame)
  local R0 = C.s.readers[peer]
  if R0 and R0.missT and t0 - R0.missT < 1.0 then return {}, {} end
  if R0 and R0.waitT then if t0 < R0.waitT then return {}, {} end; R0.waitT = nil end   -- (lane 65) a quiet numbered file
  local lines, ends = recvBody(peer)
  kAdd("link:read", (os.clock() - t0) * 1000); K.rN = K.rN + #lines
  return lines, ends
end
recvBody = function(peer)
  local S = C.s; local R = S.readers[peer]
  if not R then R = { seg = 1, off = 0, part = "" }; S.readers[peer] = R end
  R.seg = R.seg or 1
  local lines, ends = {}, {}
  for _ = 1, 8 do                                              -- one file, or a few when the chain moves on
    local p = segFile(peer, R.seg)
    local f, opened = R.fh, false
    if f and R.fhP ~= p then dropHandle(R); f = nil end        -- (lane 65) a handle of another file (rewind, a new place)
    if not f then
      f = io.open(p, "rb"); opened = f ~= nil
      if f then f:setvbuf("no"); R.fh, R.fhP, R.growT = f, p, os.clock() end
    end
    R.missT = nil
    if not f then
      if R.seg <= 1 then R.missT = os.clock(); break end       -- lane 45: no file of that player (see recv)
      -- this file is gone. A later file exists: this copy was more than two whole files behind (never in normal play)
      local nx; for j = R.seg + 1, R.seg + 64 do if exists(segFile(peer, j)) then nx = j; break end end
      if nx then log("link: %s.%d.txt was deleted before this copy read it to its end; going on with file %d (lines may be lost)", peer, R.seg, nx); R.seg, R.off, R.part, R.head = nx, 0, "", nil
      elseif exists(segFile(peer, 1)) then R.seg, R.off, R.part, R.head = 1, 0, "", nil; R.floorWall = nil; R.floorSeq = nil   -- none: that player started again (lane 62: no history in its new file)
      else break end
    else
      local size = f:seek("end")
      if not size then dropHandle(R); break end               -- (lane 65) a failed read: the next read opens it again
      -- the file was emptied and written again (that player restarted the game): read it from the start. Size alone does
      -- not show it: a rejoining friend's first line is exactly as long as the first line of the session before, and the
      -- host never saw that hello (first session between two PCs, 2026-11-11). So the first bytes are compared too.
      -- (lane 65) compared when the size changed or the file was just opened: a quiet file is opened again after
      -- READ_IDLE s, so a rewrite to exactly the same size is still seen, at the latest then.
      if opened or size ~= R.off then
        f:seek("set", 0); local head = f:read(48) or ""
        if size < R.off or (R.head and #R.head > 0 and head:sub(1, #R.head) ~= R.head) then R.off = 0; R.part = ""; R.head = nil; R.floorWall = nil; R.floorSeq = nil end   -- (lane 62: written anew, no history in it)
        if not R.head or #head > #R.head then R.head = head end
      end
      if size == R.off then
        -- (lane 65) gone quiet: let go. A numbered file is left closed for READ_GAP s: only those are ever deleted under
        -- a reader (the writer started again), and its delete is tried again only now and then (linkReset's retry
        -- in send, the Steam piece's every tick). The host writes several lines a second in a world, so a quiet
        -- numbered file means a host that paused, loads or started again; READ_GAP is then the extra wait for its
        -- next line.
        if not opened and os.clock() - (R.growT or 0) >= READ_IDLE then
          dropHandle(R); if R.seg > 1 then R.waitT = os.clock() + READ_GAP end
        end
        break
      end
      f:seek("set", R.off); local data = f:read(size - R.off)
      if not data then dropHandle(R); break end
      R.growT = os.clock()
      if #data == 0 then break end
      local start = (R.seg - 1) * SEGPOS + R.off - #R.part       -- where in the chain the first byte of "data" (below) is
      R.off = R.off + #data; K.rB = K.rB + #data
      S.heard = S.heard or {}; S.heard[peer] = os.clock()        -- when this player last sent anything (player list, "left the game")
      data = R.part .. data
      -- ends[i]: the place in the chain right after line i. The join module keeps the place of the host's "save taken
      -- here" line and later reads the lines again from there (a single friend's resync, coop_join.lua).
      local pos, moved = 1, nil
      while true do
        local nl = data:find("\n", pos, true); if not nl then break end
        local line = data:sub(pos, nl - 1):gsub("\r", "")
        pos = nl + 1
        if #line > 0 then
          local k = line:find(" ~NEXT ", 1, true) and nextMark(line)
          if k and k > R.seg then moved = k; break end         -- the writer went on in file k: the rest is read there
          lines[#lines + 1] = line; ends[#lines] = start + nl
        end
      end
      if moved then dropHandle(R); R.seg, R.off, R.part, R.head = moved, 0, "", nil
      else R.part = data:sub(pos); break end
    end
  end
  if C.linkReopen then dropHandle(R) end                       -- (lane 65) test switch dev_linkreopen.txt: the old way
  return lines, ends
end

-- (join) Read a player's file again from an earlier place. A friend that alone loaded a save the host took while it
-- kept running has missed everything the host sent since that save: the lines from the save's marker to the file's
-- end right now are "replayed" (S.replay), in order, into the fresh world; what comes after them is live again.
-- Returns how many bytes will be read again, or nil when the place is not usable (also when its file was deleted).
local function rewind(peer, off)
  local S = C.s; local R = S.readers[peer]
  if not R or type(off) ~= "number" or off < 0 or off > ((R.seg or 1) - 1) * SEGPOS + R.off then return nil end
  local seg = math.floor(off / SEGPOS) + 1; local o = off - (seg - 1) * SEGPOS     -- (math.floor: an integer for the file name)
  local size = fsize(segFile(peer, seg)); if not size or o > size then return nil end
  local cs = R.seg or 1
  local csize = (cs == seg) and size or fsize(segFile(peer, cs)) or R.off
  local bytes = size - o
  if cs ~= seg then bytes = bytes + csize; for k = seg + 1, cs - 1 do bytes = bytes + (fsize(segFile(peer, k)) or 0) end end
  dropHandle(R); R.waitT = nil; R.seg, R.off, R.part, R.head = seg, o, "", nil
  S.replay = { peer = peer, from = off, to = (cs - 1) * SEGPOS + csize, n = 0, skipS = 0, own = 0, nak = 0, t = os.clock() }
  return bytes
end
-- (lane 73) A seam for the development build's LINK DELAY switch (coop_dev.lua, which is never shipped: without it
-- C.devLink is nil and these two pass straight through). The switch holds each line read for a time and lets them out
-- in bursts, to test a copy under a slow link; a rewind drops what it holds (those lines are read again from the file).
do
  local recv0, rewind0 = recv, rewind
  recv = function(peer) local d = C.devLink; if d then return d.recv(recv0, peer) end; return recv0(peer) end
  rewind = function(peer, off) local d = C.devLink; if d then d.rewind(peer) end; return rewind0(peer, off) end
end
C.link = { send = send, recv = recv, rewind = rewind, segChain = segChain, readerAtEnd = readerAtEnd, segFile = segFile,
           closeReaders = closeReaders }   -- self-test: tests/linkfiles

-- ---------------------------------------------------------------- friend: watch the local player's orders
local HOOKS = { "InpActEvt_RightMouseButton_K2Node_InputKeyEvent_3", "InpActEvt_RightMouseButton_K2Node_InputKeyEvent_2",
                "InpActEvt_LeftMouseButton_K2Node_InputKeyEvent_1", "InpActEvt_LeftMouseButton_K2Node_InputKeyEvent_0",
                "InpActEvt_squadSprint_K2Node_InputActionEvent_14" }

-- WHO CHANGED THE SPEED (lane 16, 2026-11-12; evidence in research/2026-11-10-game-probe/lanes/lane_s21_16/report.txt).
-- The game changes its own speed and pause for reasons of its own, and the speed watcher below took each of them for
-- the player pressing a speed button. Measured on the plain game, and with a host and a friend:
--   * a hostile squad comes into sight: speed 1 (or 0), by the player's own game option; the notice
--     "enemy_squad_spotted" is added in the same step (the game's code at RVA 4b7aacc..4b7aede);
--   * a quest message arrives: one speed step down (the lord blueprint's decreaseGameSpeed, called by the game);
--   * the camera follows a villager, cinematic mode is switched on or off: speed 1;
--   * the map view: pause, with the pause flag, and the old speed back when it closes;
--   * every full screen of the game (pause menu, quest and letter messages, popups, the development tree, the
--     mercenary screen, the letter writer, the autosave): speed 0 while it is open, and the speed it had BEFORE back
--     when it closes. Seen on two copies: a friend closed the development tree, and the host, which had gone from 4
--     to 8 meanwhile, was put back to 4.
-- SPEED_MINE: the player's own speed controls: the HUD's four buttons, the pause key and the two speed keys.
-- SPEED_GAME: the game's own functions that change speed or pause as a side effect (each measured or read).
-- Both are hooked on a friend's copy only to note the moment; the rule is in watch() below.
local BPL = "/Game/CPP_BP/MyPawnCPP_BP3.MyPawnCPP_BP3_C:"
local HUDT = "/Game/UI/HUD/W_HUD_Timer.W_HUD_Timer_C:BndEvt__W_HUD_Timer_"
local SPEED_MINE = { HUDT .. "TimeStopButton_K2Node_ComponentBoundEvent_1_OnClicked__DelegateSignature",
                     HUDT .. "Time1Button_K2Node_ComponentBoundEvent_0_OnClicked__DelegateSignature",
                     HUDT .. "Time2Button_K2Node_ComponentBoundEvent_2_OnClicked__DelegateSignature",
                     HUDT .. "Time3Button_K2Node_ComponentBoundEvent_3_OnClicked__DelegateSignature",
                     BPL .. "toggleTimePause", BPL .. "InpActEvt_pause_K2Node_InputActionEvent_1",
                     BPL .. "InpActEvt_fastSpeed_K2Node_InputActionEvent_4", BPL .. "InpActEvt_slowSpeed_K2Node_InputActionEvent_3" }
-- (lane 81) the game's visit mode (the lord panel's Explore button: MainUICPP_C:EnableVisitMode sets speed 1, lane 84
-- read it in the graph and saw a friend send "SPEED 1.00"; visitModeOn is the step after the fade) and the retinue
-- editor's Open (it calls setGameSpeed itself; lane 16's caller list, bp_callers_speed.txt) were missing. That list of
-- the game's own setGameSpeed callers is now covered in full, apart from loading a save and the game-over screen's
-- Continue (after playGameOver, which is listed). The game has no photo mode. Leaving visit mode sets no speed (lane 84).
local MAINUI = "/Game/UI/HUD/MainUICPP.MainUICPP_C:"
local SPEED_MODES = { MAINUI .. "EnableVisitMode", MAINUI .. "visitModeOn", "/Script/ManorLords.PawnCPP:setCinematicMode", "/Script/ManorLords.PawnCPP:setFollowMode" }
local SPEED_GAME = { BPL .. "setGamePausedInclVamp", BPL .. "storeOrBringBackGameSpeedAndZoomAfterMapMenuToggle", BPL .. "decreaseGameSpeed",
                     BPL .. "setupKillCam", BPL .. "playGameOver", MAINUI .. "setCastlePlannerOpen",
                     "/Game/UI/Army/retinueEditor.retinueEditor_C:Open" }
for _, p in ipairs(SPEED_MODES) do SPEED_GAME[#SPEED_GAME + 1] = p end

-- (lane 81) HOST: the game's own modes of one player (visit mode, follow mode, cinematic mode) set THIS copy's speed to
-- 1, and the host's speed is everybody's. So on the host such a change is put back at once to the speed and pause the
-- host had just before (the walker's pace does not depend on the game speed: lane 84, 336 cm in 3 s at speed 1, 4, 8).
-- A speed control of the host's player in the same moment wins (SPEED_MINE). Full screens (map, menus, development
-- tree) are left as they were: the plain game pauses there, and for the host that has always paused everybody.
local function hostModeHooks()
  if rawget(_G, "__coop_hostmode_done") then return end
  local S = C.s
  if os.clock() - (S.hmHookT or -10) < 2.0 then return end
  S.hmHookT = os.clock()
  _G.__coop_hooked = _G.__coop_hooked or {}
  local okAll = true
  for _, def in ipairs({ { SPEED_MODES, "hmModeT" }, { SPEED_MINE, "spMineT" } }) do
    for _, path in ipairs(def[1]) do
      local key = "host|" .. path
      if not _G.__coop_hooked[key] then
        local field, why = def[2], path:match("([^:%.]+)$")
        local ok = pcall(RegisterHook, path, function()
          local S2 = _G.Coop and _G.Coop.s
          if S2 and S2.on and S2.role == "host" then S2[field] = os.clock(); if field == "hmModeT" then S2.hmWhy = why end end
        end)
        if ok then _G.__coop_hooked[key] = true else okAll = false end
      end
    end
  end
  if okAll then _G.__coop_hostmode_done = true; log("host: speed hooks of the game's own modes registered") end
end
local function hostModeSpeed(S, clock)
  pcall(hostModeHooks)
  local okR, pz, sp, fm, cm = pcall(function() return isPaused(), tonumber(S.eng.gameSpeed) or 1.0, S.p1.followMode and true or false, S.p1.cinematicMode and true or false end)
  if not okR then return end
  if S.hmWorld ~= S.worlds then S.hmWorld = S.worlds; S.hmKeep = nil; S.hmFollow = nil; S.hmCine = nil end
  if S.hmFollow ~= nil and (fm ~= S.hmFollow or cm ~= S.hmCine) then S.hmModeT = clock; S.hmWhy = "follow or cinematic mode" end   -- also switched by native code
  S.hmFollow, S.hmCine = fm, cm
  local K = S.hmKeep
  local fresh = S.hmModeT and clock - S.hmModeT < 0.6
  local mine = S.spMineT and clock - S.spMineT < 0.6
  if K and fresh and not mine and (pz ~= K.pz or (not pz and math.abs(sp - K.sp) > 0.05)) then
    if K.pz then setPaused(true) else setPaused(false); S.p1:setGameSpeed(K.sp) end
    S.stats.speedModeBack = (S.stats.speedModeBack or 0) + 1
    log("speed: the game's own %s changed the host's speed (to %.2f, paused %s): put back to %.2f, paused %s (one player's mode must not change everybody's speed)",
      tostring(S.hmWhy), sp, tostring(pz), K.sp, tostring(K.pz))
    return
  end
  if not fresh or mine then S.hmKeep = { sp = sp, pz = pz } end
end

local function ensureHooks()
  if rawget(_G, "__coop_hooks_done") then return end
  local S = C.s
  if os.clock() - S.hookT < 2.0 then return end
  S.hookT = os.clock()
  local okAll = true
  for _, ev in ipairs(HOOKS) do
    _G.__coop_hooked = _G.__coop_hooked or {}
    if not _G.__coop_hooked[ev] then
      local ok = pcall(RegisterHook, "/Game/CPP_BP/MyPawnCPP_BP3.MyPawnCPP_BP3_C:" .. ev, function()
        local S2 = _G.Coop and _G.Coop.s
        if S2 and S2.on then S2.inT = os.clock(); S2.stats.inputEvents = (S2.stats.inputEvents or 0) + 1 end
      end)
      if ok then _G.__coop_hooked[ev] = true else okAll = false end
    end
  end
  -- who changed the speed (see SPEED_MINE and SPEED_GAME above): the callbacks only note the moment
  for _, def in ipairs({ { SPEED_MINE, "spMineT" }, { SPEED_GAME, "spGameT" } }) do
    for _, path in ipairs(def[1]) do
      if not _G.__coop_hooked[path] then
        local field, why = def[2], path:match("([^:%.]+)$")
        local ok = pcall(RegisterHook, path, function()
          local S2 = _G.Coop and _G.Coop.s
          if S2 and S2.on then S2[field] = os.clock(); if field == "spGameT" then S2.spGameWhy = why end end
        end)
        if ok then _G.__coop_hooked[path] = true else okAll = false end
      end
    end
  end
  if okAll then _G.__coop_hooks_done = true; log("input hooks registered") end
end

-- Did this copy's GAME change speed or pause by itself a moment ago? (lane 16; called from watch(), every frame the
-- speed differs and four times a second besides, so that the notice list is always known)
--   * one of the game's own functions of SPEED_GAME ran within 0.6 s (hooks above);
--   * follow mode or cinematic mode was switched within 0.6 s (also by the game's native code, which no hook sees:
--     the castle planner follows a part, a cinematic sequence switches the mode);
--   * the notice "enemy_squad_spotted" was added within the last second. Only the newest entry is read, and only
--     when the list is not empty (a read past the end of a game list grows it: ledger G58).
local function gameChangedSpeed(S, clock)
  if S.spWorld ~= S.worlds then S.spWorld = S.worlds; S.logSig = nil; S.spotT = nil; S.spotSeen = nil; S.followWas = nil; S.cineWas = nil end
  pcall(function()
    local fm, cm = S.p1.followMode and true or false, S.p1.cinematicMode and true or false
    if S.followWas ~= nil and (fm ~= S.followWas or cm ~= S.cineWas) then S.spGameT = clock; S.spGameWhy = "follow or cinematic mode" end
    S.followWas = fm; S.cineWas = cm
    local arr = S.p1.log; local n = #arr
    if n == 0 then S.logSig = ""; return end
    local e = arr[n]; local text = e.LogText:ToString()
    local sig = n .. "|" .. text .. "|" .. tostring(e.Timestamp)
    if sig ~= S.logSig then
      -- (lead, 2026-11-17, lane 60's study) the last four entries, not only the newest: another notice in the same
      -- step (a site finished) hid the spotting twice in s59b, and the friend's own drop to 1 was sent as the player's
      local first = (S.logSig == nil); S.spotSeen = S.spotSeen or {}
      for i = n, math.max(1, n - 3), -1 do
        local ei = arr[i]
        if ei.LogText:ToString() == "enemy_squad_spotted" then
          local k = tostring(ei.Timestamp)
          if not first and not S.spotSeen[k] then S.spotT = clock end      -- the first look in a world: nothing is new
          S.spotSeen[k] = true
        end
      end
      S.logSig = sig
    end
  end)
  if S.spotT and clock - S.spotT < 2.0 then S.spGameWhy = "enemy squad spotted"; return true end
  -- (lane 81) the game drops to speed 1 a SECOND time 6 or 8 s after a spotting, with no new notice: every "no known
  -- cause ... sent as the player's" line in all lanes' friend logs came 6.0 s (6 times) or 8.0 s (18 times) after an
  -- "enemy squad spotted" one (6 more were unrelated, 280 s apart). A drop to speed 1 (not a pause, not 4 or 8) within
  -- 10 s of a spotting is the game's too. A player's own speed 1 press is marked by SPEED_MINE before this is asked.
  if S.spotT and clock - S.spotT < 10.0 then
    local okS, sp = pcall(function() return tonumber(S.eng.gameSpeed) or 0 end)
    if okS and math.abs(sp - 1.0) < 0.05 and not isPaused() then S.spGameWhy = "enemy squad spotted (the game's second drop)"; return true end
  end
  return S.spGameT ~= nil and clock - S.spGameT < 0.6
end

-- report: inside a mouse input window. btn: just after a press on an army command button (stance or skill): the stance
-- and skill changes are the player's own, also in a fight, but a target that changes in that moment is not his move
-- (lane 4, session 21: with one window for both, a button press now and then sent a move the player never gave).
local function scanOrders(report, btn)
  local S = C.s; local p1 = S.p1
  local arr = p1.commandedSquads
  for i = 1, #arr do
    local h = arr[i].Value
    if sqValid(h) then
      local st = sqState(h); local old = S.known[h]
      -- inside an input window every change is the player's. Outside one (a missed mouse event), a change still counts
      -- as the player's when the squad is under full control and not fighting, i.e. when the game itself would not have made it.
      local quiet = old and not old.eng and not st.eng and old.ctl == 0 and st.ctl == 0
      local recent = S.mirT[h] and os.clock() - S.mirT[h] < 0.6
      -- a unit the mod has just called up for the host (rallyLocal): its new target and its run are not the player's
      -- orders (lane 4, session 21: each host rally came back from the friend as a move and a sprint for that unit)
      if not recent and S.rallyT and S.rallyT[h] and os.clock() - S.rallyT[h] < 3.0 then recent = true end
      -- a squad this copy is taking away (removeSafe halts it, and removeTick halts it again every 3 s): the halt is
      -- the mod's, not the player's (lane 20 F3: it went to the host as "O MOVE" for a squad the host no longer had)
      if not recent and ((S.rmQ and S.rmQ[h]) or (S.rmByMod and S.rmByMod[h] and os.clock() - S.rmByMod[h] < 30.0)) then recent = true end
      -- (lane 81) inside this player's own input window, a change the mirror did not make is the player's order even
      -- within 0.6 s of the mirror's touch (it was dropped by time alone): an attack on another squad than the host's
      -- target, or a move more than 3 m from where the mod sent the squad and from the host's target
      if recent and report and old and not (S.rmQ and S.rmQ[h]) then
        local H = S.host and S.host[h]; local mt = S.mirTo and S.mirTo[h]
        local own
        if st.tgt ~= 0 then own = st.tgt ~= old.tgt and (not H or st.tgt ~= H.tgt)
        else own = far(st.tx, st.ty, old.tx, old.ty, 30) and (not mt or far(st.tx, st.ty, mt.x, mt.y, 300)) and (not H or far(st.tx, st.ty, H.tx, H.ty, 300)) end
        if own then recent = false; S.stats.ordersInMirror = (S.stats.ordersInMirror or 0) + 1 end
      end
      if old and not recent and (report or quiet or btn) then
        local moved = far(st.tx, st.ty, old.tx, old.ty, 30) or far(st.lx, st.ly, old.lx, old.ly, 30)
        local sent = false
        -- (lane 38) outside a click, a squad whose target squad has just fled, died or gone gets a new target place
        -- from this copy's GAME (it halts or turns): not the player's order. Lane 38 s3: as the rival's army broke, the
        -- friend sent "O MOVE" for two squads of the player's company and the host moved its own squads by it.
        local gameTurn = false
        if not report and not btn and not C.m38off and old.tgt ~= 0 and st.tgt ~= old.tgt then
          local okG, gone = pcall(function() return not sqValid(old.tgt) or S.sc:GetUnitCount({ Value = old.tgt }) == 0 or S.sc:GetSquad({ Value = old.tgt }).Control == FLEEING end)
          gameTurn = not okG or gone
          if gameTurn then S.stats.gameTurns = (S.stats.gameTurns or 0) + 1 end
        end
        if btn or gameTurn then            -- a button press: no move, attack or stop is read from it
        elseif st.tgt ~= old.tgt and st.tgt ~= 0 then send(string.format("O ATTACK %d %d", toHost(h), toHost(st.tgt))); sent = true
        -- (lane 30, real click) a move to the same spot as the move before an attack leaves the target place unchanged:
        -- it ends the attack and marches off, so it is a move, not a stop. NOT MEASURED: that a halt leaves the target
        -- place within 6 m of the squad, and what an enemy squad vanishing mid-march leaves (it now goes out as MOVE)
        elseif st.tgt == 0 and (moved or (old.tgt ~= 0 and far(st.tx, st.ty, st.cx, st.cy, 600))) then send(string.format("O MOVE %d %.0f %.0f %.0f", toHost(h), st.tx, st.ty, st.tz)); sent = true
        elseif st.tgt ~= old.tgt and st.tgt == 0 then send(string.format("O STOP %d", toHost(h))); sent = true end
        if st.push ~= old.push then send(string.format("O PUSH %d %d", toHost(h), st.push)); sent = true end
        if st.behav ~= old.behav then send(string.format("O BEHAV %d %d", toHost(h), st.behav)); sent = true end
        if st.skKey ~= old.skKey then
          local a, b = {}, {}
          for _, k in ipairs(st.sk) do a[k] = true end; for _, k in ipairs(old.sk) do b[k] = true end
          for k in pairs(a) do if not b[k] and k ~= SPREAD then send(string.format("O SKILL %d %d on", toHost(h), k)); sent = true end end
          -- (lane 38) a sprint that ends with no click of the player was ended by this copy's game (its men's stamina,
          -- measured: lane 38 s1 and the lead's camp fight sent "O SKILL 9 off" that way): not the player's order
          for k in pairs(b) do if not a[k] and k ~= SPREAD and not (k == SPRINT and not report and not btn and not C.m38off) then send(string.format("O SKILL %d %d off", toHost(h), k)); sent = true end end
        end
        if sent then S.localOrderT[h] = os.clock(); if not report then S.stats.lateOrders = (S.stats.lateOrders or 0) + 1 end end
      end
      S.known[h] = st
    end
  end
end

-- (lane 64, task 64g) the speed and pause part of watch(), a function of its own for the desk test
-- tests/lane64/t_speeddrop.lua (C.speedWatchFn); watch() calls it last, as the code stood there before.
local function speedWatch(S, clock)
  -- Anyone may pause, un-pause and change speed. When this copy's pause or speed is not what the mod last set, the
  -- player changed it: send it to the host and stop following the host for a second, until the change comes back.
  --   status: proven on two copies (README sessions 16, 17)
  -- For 10 s after a load the game itself puts the speed back to 1 (seen 4.5 s after a resync, session 17); that is
  -- not the player, so nothing is sent then and the next state line from the host sets the speed again.
  if clock - (S.tSpGame or 0) >= 0.25 then S.tSpGame = clock; gameChangedSpeed(S, clock) end      -- keeps its view of the notice list current
  if S.setPaused ~= nil and clock >= (S.speedHold or 0) then
    local pz = isPaused(); local sp = S.eng.gameSpeed
    local differs = pz ~= S.setPaused or (not pz and math.abs(sp - (S.setSpeed or sp)) > 0.05)
    if not differs then S.agree = true
    -- The same within 3 s after the mod itself made a squad on this copy: the game answers a squad that appears
    -- (bandits of a new camp, raiders, a rival's militia) by putting the speed back to 1. Measured 2026-11-12 with a
    -- host and four friends: every "SPEED 1.00" a friend sent came within a second after "created squad for host"
    -- or "stand-in squad" in its own log, on all four friends at once, and the host passed it on to everybody.
    -- (S.modQuestT: the events module has just started one of the host's quests here; the game answers a new quest
    -- message by going one speed step down: lane 16, measured on the plain game)
    -- (lane 81) not when the player's own speed control ran (SPEED_MINE): his press in those seconds was lost before
    elseif not (S.spMineT and clock - S.spMineT < 0.6) and (clock - (S.worldT or 0) < 10.0 or clock - (S.modSquadT or -100) < 3.0 or clock - (S.modQuestT or -100) < 3.0) then S.agree = false
    -- Who changed it (lane 16)? The player's own speed control ran within 0.6 s (SPEED_MINE): his, sent below.
    -- Otherwise, when the game itself did something that changes speed or pause (gameChangedSpeed above), it is the
    -- game's: nothing is sent, and the host's next state line puts this copy back to the host's speed and pause
    -- (for a full screen that means: time runs on behind it, as it does for the other players).
    -- A change with neither mark is still sent as before, and logged, so that a cause nobody knows yet shows up; but
    -- (lane 64, task 64g) a DROP with neither mark is never sent (below).
    elseif not (S.spMineT and clock - S.spMineT < 0.6) and gameChangedSpeed(S, clock) then
      if S.agree then
        S.stats.speedByGame = (S.stats.speedByGame or 0) + 1
        log("speed: this copy's game changed speed or pause by itself (%s; now %.2f, paused %s): not sent, the host's is followed", tostring(S.spGameWhy), sp, tostring(pz))
      end
      S.agree = false
    elseif S.agree then                      -- it agreed before and differs now: the player changed it
      -- only the HUD's buttons give speed 1, 4 or 8; any other speed is never the player's choice and is not sent
      local b = nil; for _, v in ipairs({ 1.0, 4.0, 8.0 }) do if math.abs(sp - v) < 0.05 then b = v end end
      local mine = S.spMineT and clock - S.spMineT < 0.6
      -- (lane 64, task 64g; the lead's choice) A DROP with no mark of the player, i.e. a pause of a running copy or a
      -- lower speed than the host's, is never sent: every speed control of the player is hooked (SPEED_MINE), so it
      -- is this copy's game's own. Session l64f3: the friend's game dropped to 1 by itself 17 and 34 s after its
      -- spotting (lane 81's "second drop" rule looks 10 s), both drops went to the host as the player's, and the
      -- host went 8 -> 1. Now logged only; the host's next state line puts this copy back. A rise, an un-pause and
      -- the player's own press go as before. Switch: Coop.m64speedDrop = false (a drop is sent as before).
      local drop = (pz and not S.setPaused) or (not pz and not S.setPaused and b ~= nil and S.setSpeed ~= nil and b < S.setSpeed - 0.05)
      if drop and not mine and C.m64speedDrop ~= false then
        S.stats.speedDropKept = (S.stats.speedDropKept or 0) + 1
        log("speed: this copy's game slowed or paused with no speed control of the player and no known cause of the game (now %.2f, paused %s): not sent (a drop is never sent), the host's is followed", sp, tostring(pz))
        S.agree = false
      elseif pz ~= S.setPaused or b then
        if not mine then log("speed: changed here with no speed control of the player and no known cause of the game (now %.2f, paused %s): sent as the player's", sp, tostring(pz)) end
        send(string.format("O SPEED %.2f %d", (pz or not b) and (S.hostSpeed or 1.0) or b, pz and 1 or 0))
        S.speedHold = clock + 1.0; S.setPaused = pz; S.setSpeed = b or S.setSpeed; S.stats.speedSent = (S.stats.speedSent or 0) + 1
      else S.agree = false end
    end
  end
end
C.speedWatchFn = speedWatch

local function watch()
  local S = C.s; local p1 = S.p1; local clock = os.clock()
  local down = p1.RMB_pressed_b or p1.LMB_pressed_b
  if down then S.inT = clock; S.stats.downFrames = (S.stats.downFrames or 0) + 1 end
  if S.inT then
    -- after the button is released, keep reporting changes for 0.6 s: the game sets a move's target a moment later
    if not down and clock - S.inT >= 0.05 then
      scanOrders(true)
      if clock - S.inT >= 0.6 then S.inT = nil end
    end
  elseif S.btnT and clock - S.btnT < 0.6 then scanOrders(false, true)      -- S.btnT: set by the army module's hook on the command buttons
  elseif clock - S.lastScan >= 0.15 then S.lastScan = clock; scanOrders(false) end
  -- A militia unit of this player went from "at home" to "called up" and the mod did not do it: the player rallied it.
  -- Tell the host, which calls up the same unit (its state then comes back to every copy).
  if clock - (S.tRallyScan or 0) >= 0.3 then
    S.tRallyScan = clock; S.rsSeen = S.rsSeen or {}
    if C.m82disCo ~= false then C.m82fn.selNote(S, clock) end      -- (task 82u) the selection at this look, for disPress
    -- a militia unit that the host knows has gone from this copy and the mod did not remove it: the player removed it
    -- (army panel, "remove unit"). Ask the host to remove the same unit.
    if S.milSeen then
      for h, hh in pairs(S.milSeen) do
        if not sqValid(h) then
          S.milSeen[h] = nil
          if not (S.rmByMod and S.rmByMod[h]) and not C.hold then
            -- (lane 16) Only when the player pressed for it: the army panel's "remove unit" (either of its two
            -- handlers) or its send-home button (which dismisses a mercenary company), within the last 30 s (the game
            -- takes a squad away up to about 20 s after it is asked to). The army module notes those presses.
            -- A unit that goes away with no such press was removed by this copy's GAME. Measured on the plain game: a
            -- mercenary company that cannot be paid at the month's change routs and is gone a third of a day later.
            -- Read in the game's code: the last fleeing squad of a company is removed when it reaches its retreat
            -- point, and a region that changes hands loses its units. Sent as "this player removed it", the host
            -- dismissed its own unit, which it may have been able to pay or still had standing.
            local pressed = (S.rmInT and clock - S.rmInT < 30.0) or (S.disbandT and clock - S.disbandT < 30.0)
            -- (lane 82, task 82t) which press: the send-home button dismisses a mercenary COMPANY (every squad of
            -- it), "remove unit" takes ONE squad. The line says which ("D" = the company's dismissal), so that the
            -- host dismisses a company only when this player did; the later press of the two counts.
            -- (task 82u) NOT by the order of the two presses: "remove unit" on one squad and then, before the game
            -- had taken it away, the send-home button for a militia unit read as the company's dismissal, and the
            -- host dismissed a company nobody had dismissed. The press is matched to the company (C.m82fn.byDis).
            local byDis = C.m82dismiss ~= false and S.disbandT and clock - S.disbandT < 30.0 and (not S.rmInT or S.disbandT >= S.rmInT)
            if C.m82dismiss ~= false and C.m82disCo ~= false then byDis = C.m82fn.byDis(S, h, clock) end
            if S.m82coOf then S.m82coOf[h] = nil end
            if pressed then send(string.format("O REMOVE %d%s", hh, byDis and " D" or "")); log("this player %s unit %d: sent to the host", byDis and "dismissed the company of" or "removed", h)
            else S.stats.goneByGame = (S.stats.goneByGame or 0) + 1; log("unit %d (%d on the host) went away here and this player did not remove it: not sent", h, hh) end
          end
        end
      end
    end
    -- Mercenaries hired on this copy (army panel, Hire). The player's game made the company's squads here; the host
    -- has never listed them. The company that just left this copy's offer list is the one that was hired: ask the
    -- host to hire the same company, and give it this copy's squad numbers so the host's new squads are tied to
    -- them (same idea as a raised militia unit). A hire the host does not confirm within 6 s is undone here.
    local okM, names = pcall(function() local t = {}; local a = S.eng.availableMercs; for i = 1, #a do t[a[i].Name:ToString()] = true end; return t end)
    if okM then
      local fresh = {}
      for h in pairs(S.mine) do
        if sqValid(h) and not S.l2h[h] and not (S.seenT and S.seenT[h]) and not (S.hireSent and S.hireSent[h]) and not (S.rmByMod and S.rmByMod[h]) then
          local okT, st = pcall(sqState, h); if okT and st.merc then fresh[#fresh + 1] = h end
        end
      end
      -- which company: the one that left this copy's offer list within the last 5 s. The squads can show up in the
      -- player's list a moment after the offer is gone, so the name is remembered rather than compared in one scan
      -- (session 20: a hire whose squads appeared one scan late was never sent).
      if S.mercNames then for n in pairs(S.mercNames) do if not names[n] then S.mercGone = { name = n, t = clock } end end end
      S.mercNames = names
      if #fresh > 0 and (S.fullSeen or 0) >= 3 then
        S.freshT = S.freshT or clock
        local gone = S.mercGone and clock - S.mercGone.t < 5.0 and S.mercGone.name or nil
        S.hireSent = S.hireSent or {}
        if gone then
          table.sort(fresh)
          for _, h in ipairs(fresh) do S.hireSent[h] = clock end
          send("O HIRE " .. gone .. " " .. table.concat(fresh, ","))
          log("this player hired %s (%d squads): sent to the host", gone, #fresh)
          S.mercGone = nil; S.freshT = nil
        elseif clock - S.freshT > 3.0 then
          -- squads of a company this copy cannot name: nothing to ask the host for; they are undone below
          for _, h in ipairs(fresh) do S.hireSent[h] = clock - 10.0 end
          log("this player has %d new mercenary squads but no company left the offers: undone here", #fresh)
          S.freshT = nil
        end
      else S.freshT = nil end
    end
    if S.hireSent then
      for h, t in pairs(S.hireSent) do
        if not sqValid(h) or S.l2h[h] then S.hireSent[h] = nil
        elseif clock - t > 6.0 then
          S.hireSent[h] = nil
          if C.removeSafe then pcall(C.removeSafe, h, "the host did not hire this company") end
          if not S.hireNote or clock - S.hireNote > 5.0 then S.hireNote = clock; C.notify("info", "The host could not hire that company") end
        end
      end
    end
    for h in pairs(S.mine) do
      if sqValid(h) then
        local ok, st = pcall(sqState, h)
        -- a mercenary squad the host lists: remember it, so that dismissing it here is passed on (below, as for militia)
        -- (lane 20) A company the HOST hired is made here as a plain squad (spawnCompleteUnit, squadType 0, not 2): a
        -- friend's "remove unit" on it took it away here and sent nothing (measured). Every non-militia squad of this
        -- player that this mod made for a host squad counts as such a company.
        if ok and (st.merc or (not st.mil and S.l2h[h])) and S.seenT and S.seenT[h] then S.milSeen = S.milSeen or {}; S.milSeen[h] = toHost(h) end
        if ok and not st.mil and C.m82disCo ~= false then C.m82fn.coNote(S, h) end      -- (task 82u) its company, while it lives
        if ok and st.mil then
          -- a militia unit of this player that the host has never listed: the player raised it here. Ask the host to raise one.
          -- "Not listed" is read from the host's full lists, never from the clock: the host's state must be flowing
          -- (a full list within the last second) and the unit must be missing from the latest full list, for a second
          -- without a break. Until lane 4 (session 21) the test was "not seen for 1.5 s" and the timer was never
          -- reset: after a resync (same unit numbers, no translation entry) one pause of 1.5 s in the host's state made
          -- the friend "raise" its existing unit again; the host made a second unit and the two copies fell apart.
          local flowing = S.lastFullT and clock - S.lastFullT < 1.0
          local listed = S.seenT and S.seenT[h] and S.lastFullT and S.seenT[h] >= S.lastFullT - 0.3
          if S.l2h[h] or listed then if S.raiseSeen then S.raiseSeen[h] = nil end
          elseif (S.fullSeen or 0) >= 3 and flowing then
            S.raiseSeen = S.raiseSeen or {}; S.raiseSeen[h] = S.raiseSeen[h] or clock
            S.raiseSent = S.raiseSent or {}
            if clock - S.raiseSeen[h] > 1.0 and not S.raiseSent[h] then
              S.raiseSent[h] = clock
              local okT, typ = pcall(function() return S.sc:GetSquad({ Value = h }).unitType:ToString() end)
              if okT then send(string.format("O RAISE %d %s", h, typ)); log("this player raised a %s unit (%d): sent to the host", typ, h) end
            end
          end
          if S.seenT and S.seenT[h] then S.milSeen = S.milSeen or {}; S.milSeen[h] = toHost(h) end      -- the host lists this unit
          local was = S.rsSeen[h]; S.rsSeen[h] = st.rs
          if was == 0 and st.rs ~= 0 and not (S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < 5.0) then
            send(string.format("O RALLY %d %.0f %.0f %.0f", toHost(h), st.tx ~= 0 and st.tx or st.cx, st.ty ~= 0 and st.ty or st.cy, st.tz))
            S.localOrderT[h] = clock; S.stats.ralliesSent = (S.stats.ralliesSent or 0) + 1
            S.rsEcho = S.rsEcho or {}; S.rsEcho[h] = { out = true, t = clock }     -- (lane 74) see mirror(): waits for its echo
            -- (task 82m) and his retinue called up by the same click (C.m82fn.retWith): the host calls them up in one request
            pcall(C.m82fn.retWith, S, st.tx ~= 0 and st.tx or st.cx, st.ty ~= 0 and st.ty or st.cy, st.tz, clock)
          elseif was and was ~= 0 and st.rs == 0 and not (S.homeT and S.homeT[h] and clock - S.homeT[h] < 5.0) then
            -- (lane 16) Only when the player pressed the send-home button within the last 5 s (noted by the army
            -- module's hook on the command buttons; measured on two copies: the unit's status is 0 a third of a
            -- second after the press). The game also sends a unit home by itself: read in its code, a unit that fled
            -- and reaches its retreat point, and a unit whose last man is taken out of it
            -- (SquadComp::RequestDisbandSquad is called from updateFleeingSquad and from RemoveUnitFromSquad). Sent as
            -- the player's order, the host sent its own unit home in the middle of a fight. Without the press nothing
            -- is sent; if the host's unit is still out, the mirror calls this one up again (measured).
            if S.disbandT and clock - S.disbandT < 5.0 then send(string.format("O HOME %d", toHost(h))); S.localOrderT[h] = clock
              S.rsEcho = S.rsEcho or {}; S.rsEcho[h] = { out = false, t = clock }   -- (lane 74) see mirror(): waits for its echo
            else S.stats.homeByGame = (S.stats.homeByGame or 0) + 1; log("unit %d went home here and this player did not send it: not sent", h) end
          end
        end
        -- (lane 82, task 82m) THE PLAYER'S OWN RETINUE. The mirror acts on his unit only in a state this watcher has seen
        -- (S.rsSeen), and that was kept for his militia alone, so his retinue was never mirrored. Its send-home made
        -- here without OWNHOLD (the press within 5 s) goes to the host as his militia's does; its call-up goes with
        -- his militia's (above: the game calls up a retinue under 5 men only in one request with a unit of 5).
        if ok and st.ret and not st.mil and C.m82ownRet ~= false then
          local was = S.rsSeen[h]; S.rsSeen[h] = st.rs
          if was and was ~= 0 and st.rs == 0 and not (S.homeT and S.homeT[h] and clock - S.homeT[h] < 5.0) then
            if S.disbandT and clock - S.disbandT < 5.0 then send(string.format("O HOME %d", toHost(h))); S.localOrderT[h] = clock
              S.rsEcho = S.rsEcho or {}; S.rsEcho[h] = { out = false, t = clock }
            else S.stats.homeByGame = (S.stats.homeByGame or 0) + 1; log("retinue %d went home here and this player did not send it: not sent", h) end
          end
        end
      end
    end
  end
  speedWatch(S, clock)
end

-- ---------------------------------------------------------------- host: apply a friend's order
local function applyOrder(w)
  local S = C.s; local sc = S.sc
  local kind, h = w[4], tonumber(w[5])
  -- orders added by the army module (coop_x_army.lua: NAME, WAY). It sees every order first (a new move, attack,
  -- stop or halt ends a chain of waypoints) and answers only for its own kinds.
  if C.armyOrder then local r = C.armyOrder(S, kind, h, w); if r ~= nil then return r end end
  if kind == "RAISE" then          -- O RAISE <the friend's own unit number> <type>: a friend raised a militia unit (army panel, "+")
    local arr = S.p1.commandedSquads; local before = {}
    for i = 1, #arr do before[arr[i].Value] = true end
    S.p1:addMilitiaSquad(S.p1:getClosestOwnedRegion(), FName(w[6]))
    arr = S.p1.commandedSquads
    for i = 1, #arr do local v = arr[i].Value; if v ~= 0 and not before[v] then S.raised = S.raised or {}; S.raised[v] = tostring(S.curPeer) .. ":" .. tostring(w[5]) end end
    S.pawnsT = 0
    return "ok"
  end
  if kind == "HIRE" then            -- O HIRE <company> <the friend's own squad numbers>: a friend hired a mercenary company
    local name, rec = w[5], nil
    local offers = S.eng.availableMercs
    for i = 1, #offers do if offers[i].Name:ToString() == name then rec = offers[i] end end
    if not rec then return "not on offer here" end
    local cost = 0; pcall(function() cost = tonumber(rec.cost) or 0 end)
    if (tonumber(S.p1.silver) or 0) < cost then return "not enough silver" end
    local arr = S.p1.commandedSquads; local before = {}
    for i = 1, #arr do before[arr[i].Value] = true end
    S.eng:hireMercs(rec, S.p1)                       -- the game's own hire: makes the squads, charges the lord, drops the offer
    local theirs = {}; for x in (w[6] or ""):gmatch("%d+") do theirs[#theirs + 1] = x end
    arr = S.p1.commandedSquads; local n = 0
    for i = 1, #arr do
      local v = arr[i].Value
      if v ~= 0 and not before[v] then n = n + 1; if theirs[n] then S.raised = S.raised or {}; S.raised[v] = tostring(S.curPeer) .. ":" .. theirs[n] end end
    end
    S.pawnsT = 0
    return n > 0 and "ok" or "no squads made"
  end
  if kind == "REMOVE" then          -- O REMOVE <unit>: a friend removed a unit (army panel): a militia unit at home with no men out, or a mercenary squad that is not fighting
    if h and sqValid(h) then
      local st = sqState(h)
      if st.mil and st.rs == 0 and sc:GetUnitCount({ Value = h }) == 0 then S.p1:removeSquad({ Value = h }); return "ok" end
      if st.merc and not (C.sqBusy and C.sqBusy(h)) then
        -- (lane 82, task 82t) MEASURED: "remove squad" left the company's record and its pay contract on the host
        -- (two companies with no squad, 29 and 30 days to the next pay). The friend's game dismissed the COMPANY, so
        -- the host does the same with the game's own dismissal (the army panel's call: skill 0 on a squad of it),
        -- which ends every squad of the company and its record. Refused by the game: the removal of before. ONLY
        -- for a line that says "D" (the friend's send-home button): a plain line is the panel's "remove unit" for
        -- ONE squad, and the company's other squads stay.
        if C.m82dismiss ~= false and w[6] == "D" then
          local okD, r = pcall(function() return sc:SetSkillActive({ Value = h }, 0, true, true) end)
          if okD and r then S.m82dismT = os.clock(); S.stats.dismissed = (S.stats.dismissed or 0) + 1; log("a friend dismissed unit %d: its company dismissed here with the game's own dismissal", h); return "ok" end
          log("a friend dismissed unit %d: the game's dismissal did not take it (%s): removed as a squad", h, tostring(r))
        end
        S.p1:removeSquad({ Value = h }); return "ok"
      end
    elseif h and w[6] == "D" and S.m82dismT and os.clock() - S.m82dismT < 5.0 then return "ok"      -- (task 82t) another squad of the company just dismissed
    end
    return "refused"
  end
  if kind == "HOME" then            -- O HOME <unit>: a friend sent a militia unit home (disband button)
    if h and sqValid(h) and sqState(h).rs ~= 0 then sc:RequestDisbandSquad({ Value = h }) end
    return "ok"
  end
  if kind == "RALLY" then           -- O RALLY <unit> <x> <y> <z>: a friend called up a militia unit; call up the same unit here
    local x, y, z = tonumber(w[6]), tonumber(w[7]), tonumber(w[8])
    if h and x and y and sqValid(h) and sqState(h).rs == 0 then
      -- (lane 82, task 82g item 3) kept for the end of this pass: the units of one pass go in one request (hostRallyFlush)
      if C.m82hostBatch ~= false then S.rallyBatch = S.rallyBatch or {}; S.rallyBatch[#S.rallyBatch + 1] = { h = h, x = x, y = y, z = z or 0 }
      elseif not C.rallyLocal(h, x, y, z or 0) then
        S.rallyQ = S.rallyQ or {}; S.rallyQ[h] = { x = x, y = y, z = z or 0, t = os.clock() }     -- helper busy: retried in the driver
      end
    end
    return "ok"
  end
  if kind == "SPEED" then           -- O SPEED <speed> <paused 0|1>: any player may pause, un-pause and change speed
    local sp, pz = tonumber(w[5]) or 1.0, w[6] == "1"
    local b = nil; for _, v in ipairs({ 1.0, 4.0, 8.0 }) do if math.abs(sp - v) < 0.05 then b = v end end      -- button speeds only
    setPaused(pz)
    if not pz and b and math.abs(S.eng.gameSpeed - b) > 0.02 then S.p1:setGameSpeed(b) end
    return "ok"
  end
  if not sqValid(h) then return "no such squad" end
  if sc:GetUnitCount({ Value = h }) == 0 then return "empty" end      -- no order of any kind for a squad with no men (crash, see doMove)
  if kind == "MOVE" then S.chase[h] = nil; moveOrder(h, { X = tonumber(w[6]), Y = tonumber(w[7]), Z = tonumber(w[8]) }); return "ok"
  elseif kind == "ATTACK" then local e = tonumber(w[6]); S.chase[h] = { e = e, t = os.clock() }; return attackOrder(h, e)
  elseif kind == "STOP" then S.chase[h] = nil; sc:SetSkillActive({ Value = h }, HALT, true, true); return "ok"
  elseif kind == "PUSH" then sc:SetPushStance({ Value = h }, tonumber(w[6]), false, false); return "ok"
  elseif kind == "BEHAV" then sc:SetBehaviourStance({ Value = h }, tonumber(w[6]), false); return "ok"
  elseif kind == "SKILL" then
    local k = tonumber(w[6]); if k == HALT then S.chase[h] = nil end
    -- Shield wall is switched on only when the host's own game allows it for this squad right now (its button is grey
    -- while the squad charges or has just been engaged). Forced on, the friend's copy drops it again by itself and the
    -- two copies differ (lane 4, session 21). Refused here, the friend's squad follows the host's a second later.
    if k == SHIELDWALL and w[7] == "on" then return tostring(sc:SetSkillActive({ Value = h }, k, true, false)) end
    return tostring(sc:SetSkillActive({ Value = h }, k, w[7] == "on", true))
  end
  return "unknown order"
end

local function hostInbox()
  local S = C.s
  for _, peer in ipairs(S.peers) do
    for _, line in ipairs(recv(peer)) do
      local w = words(line)
      if w[3] == "O" and tonumber(w[2]) and not stale(peer, w) then
        S.curPeer = peer
        local ok, r = pcall(applyOrder, w)
        S.stats.applied = S.stats.applied + 1
        log("APPLIED %s %s %s %s delay_ms=%.0f %s", peer, w[1], w[4], w[5], (now() - tonumber(w[2])) * 1000, ok and tostring(r) or ("ERR " .. tostring(r)))
        if C.orderAnswer then pcall(C.orderAnswer, S, peer, w, ok, r) end      -- (lane 70) every order gets its answer back (A ACK)
        if ok and C.panels and C.panels.touched then pcall(C.panels.touched, "O:" .. tostring(w[4]), nil) end   -- (lane 69) a friend's order applied: open army panels redraw
      elseif w[3] == "BYE" and tonumber(w[2]) and not stale(peer, w) then C.friendLeft(peer, "its goodbye (" .. tostring(w[4]) .. ")", "bye")   -- (lane 51)
      elseif w[3] and tonumber(w[2]) and not stale(peer, w) then C.dispatch(peer, w, line) end
    end
  end
  if S.rallyBatch then local okB, eB = pcall(C.m82fn.hostRallyFlush, S); S.rallyBatch = nil; if not okB then countErr(S, "hostRallyFlush", eB) end end   -- (task 82g item 3)
  -- keep chasing: re-send the attack approach until the squads are in contact
  local clock = os.clock()
  for h, c in pairs(S.chase) do
    if clock - c.t >= 1.5 then
      c.t = clock
      if not sqValid(h) or not sqValid(c.e) then S.chase[h] = nil
      else local s = S.sc:GetSquad({ Value = h }); if s.isEngaged then S.chase[h] = nil else attackOrder(h, c.e) end end
    end
  end
end

-- ---------------------------------------------------------------- host: send state
-- A soldier is named by its place in its squad (soldiers sorted by their id), never by the id itself:
-- ids are per-copy counters and differ between copies for anything created during a session.
-- (join, lane 15) That holds while every copy has loaded the same save at the same moment: ids are given anew in a
-- load, in the order of the game's unit list, and that order is not the order of creation (measured: after a load
-- two archers of one squad had lower ids than their squad mates). A friend that loaded ALONE therefore sorts a squad
-- differently from the host, which did not load. For soldiers without a name (mercenaries, brigands) that changes
-- nothing: they are alike. A militia man is a villager with a name and a family, and the wrong man must not die: so
-- each entry also carries the man's own mark (family number and name; "-" when he has no name), the host sends the
-- marks of the dead with their places, and a friend looks for the mark first and for the place second.
local function soldierTok(u)
  local ok, t = pcall(function()
    local n = u.DisplayName:ToString()
    if type(n) ~= "string" or n == "" then return "-" end
    return tostring(u.workerFamilyID) .. "." .. (n:gsub("[^%w]", "_"))
  end)
  return (ok and type(t) == "string") and t or "-"
end
local function aliveList(h)
  local list = {}
  for _, u in ipairs(unitsOf(h)) do list[#list + 1] = { id = u.UniqueID, u = u, tok = soldierTok(u) } end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end

-- the owner of a squad as the N line names it: P (this player), B (bandits), A<setup index> (another lord)
local function ownerKind(s)
  local S = C.s; local op = s.ownerPawn
  if valid(op) and op:GetAddress() ~= S.p1:GetAddress() then return op.isBandit and "B" or ("A" .. tostring(op:getPawnSetupIndex())) end
  return "P"
end
-- first, why: (lane 83, round 19) when the core first saw this new squad and what it waited for (see sqHeld)
local function announce(h, st, again, first, why)
  local S = C.s; local s = S.sc:GetSquad({ Value = h }); local kind = ownerKind(s)
  -- (lane 48, round 3) a bandit squad that holds a camp: the camp's place too ("camp=<x dm>,<y dm>,<z cm>", last word), so a friend
  -- makes the camp and takes the game's own squad of it as this one (coop_x_events.lua, E.campAt)
  local campTok = ""
  -- (k1: in whole cm the friend's camp list, keyed by decimetres, rounded 10182.5 to 10183 and took the camp for
  -- another one: it made a second camp and asked for a resync. So the place goes as the camp list's own key, dm.)
  -- (test switch, host console: Coop.m48noCampTok = true sends no camp place, so the friend takes the old path)
  -- (lane 83, round 18; TEST SWITCH Coop.m83testCampLate) while the camp counts as not set, no camp place is sent
  local lateT = tonumber(C.m83testCampLate); local lateNow = lateT and first and os.clock() - first < lateT
  if kind == "B" and not again and not C.m48noCampTok and not lateNow then pcall(function() local cb = s.camp; if valid(cb) then local l = cb:K2_GetActorLocation(); campTok = string.format(" camp=%d,%d,%.0f", math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5), l.Z) end end) end
  -- (lane 52, round 3, second helper) a new camp's squad is announced at the mean of its men's own places, not at the
  -- game's centre for it: in a squad's first tick that centre is not where its men are (q6: 2.7 m beside them on the
  -- host, 43 to 1280 m on a friend), and the friend puts its men around the announced place
  local ax, ay = st.cx, st.cy
  if campTok ~= "" and C.m52camp ~= false then      -- (test switch, host console: Coop.m52camp = false)
    pcall(function() local mx, my, k = 0, 0, 0; for _, u in ipairs(unitsOf(h)) do if valid(u) then local q = u.realPos; mx = mx + q.X; my = my + q.Y; k = k + 1 end end; if k > 0 then ax, ay = mx / k, my / k end end)
  end
  -- (lane 82, task 82t) the squad's company (Squad.companyID: -1 no company, 0 and up a hired mercenary company):
  -- a friend made every squad for the host as company 0 (see C.m82fn.coHere)
  local coTok = ""; pcall(function() local co = tonumber(s.companyID); if co and C.m82co ~= false then coTok = string.format(" co=%d", co) end end)
  send(string.format("N %d %s %s %.0f %.0f %.0f %d %s%s%s%s", h, s.unitType:ToString(), kind, ax, ay, st.tz, st.n, (S.raised and S.raised[h]) or "-", again and " R" or "", campTok, coTok))
  if not again then log("announced new squad %d %s %s%s", h, s.unitType:ToString(), kind, first and string.format(" (%.2f s after it was first seen; it waited %s)", os.clock() - first, why or "for nothing") or "") end
end

-- (join) Every squad of the host once more, marked "R" (again), for a friend that has just loaded a save alone.
-- A squad that was not in that save, or that the load did not bring back (lane 15: a squad under attack at the
-- moment of the save was in no lord's list after the load), is made on that friend the way a new squad is. A copy
-- that already has the squad makes nothing (see N on the friend), so the other friends are not touched.
-- A squad that flees on the host is left out: it is about to go, and a stand-in for it would be a fresh, full squad.
function C.announceAll()
  local S = C.s; if not S or S.role ~= "host" or not S.baseDone then return 0 end
  if not (S.eng and S.sc) then return 0 end       -- (lane 59) the host itself is between two worlds (a friend's READY read with no world): no squad to name
  local n = 0
  for h in pairs(S.sq) do
    if sqValid(h) then
      local ok, st = pcall(sqState, h)
      if ok and st.ctl ~= FLEEING then local okA = pcall(announce, h, st, true); if okA then n = n + 1 end end
    end
  end
  log("join: all %d squads announced again", n)
  return n
end

-- the game clock as one number: whole days plus the fraction of the current day (one day is 40 s at speed 1)
local function gameClock()
  local S = C.s; local v
  pcall(function() v = S.eng.TemporalComponent:getTotalDaysAndHours() end)
  return tonumber(v) or 0
end

-- Paused for the friends: the host's pause, or the host's world standing still behind one of the game's full screens
-- (a "Cold!" message after a raid stopped the host's engine with speed 4 still set; the friend, told "not paused",
-- ran 7 game days ahead in 4 minutes and the copies fell apart: lane 24, sitting 1). The friends then pause with the
-- host and run on when the host's screen is closed.
local function hostStopped()
  local S = C.s
  if isPaused() then return true end
  local stopped = false
  pcall(function()
    local GS = S.GS; if not valid(GS) then GS = StaticFindObject("/Script/Engine.Default__GameplayStatics"); S.GS = GS end
    stopped = GS:IsGamePaused(S.p1) and true or false
  end)
  -- (lane 44) a stop that came with the window's focus loss and no pause control of the player is undone by the focus
  -- module in this frame (coop_focus.lua): it is not told to the friends
  if stopped and C.focus and C.focus.focusStop and C.focus.focusStop(os.clock()) then stopped = false end
  -- (lane 24, round 2) Every friend waits while the host's world stands still; both sides are told why. A sitting
  -- stood still for three hours behind the host's pause menu (opened by the game when the host's window lost focus)
  -- with no word to anybody. The friends get "HOLD 1" at once and again every 30 s (a friend that joins meanwhile),
  -- and "HOLD 0" when it runs again; the host is told how many players its screen holds.
  local clock = os.clock()
  if stopped ~= (S.hostScreenStop or false) or (stopped and clock - (S.holdSaidT or 0) >= 30.0) then
    local changed = stopped ~= (S.hostScreenStop or false)
    S.hostScreenStop = stopped; S.holdSaidT = clock
    if changed then log("speed: the host's world %s behind a game screen", stopped and "stands still" or "runs again") end
    send(stopped and "HOLD 1" or "HOLD 0")
    if stopped then
      local n = 0; for _, p in ipairs(S.peers or {}) do if S.heard and S.heard[p] and clock - S.heard[p] <= 10.0 then n = n + 1 end end   -- players heard from lately
      if n > 0 then C.notify("info", string.format("Your open screen is holding the game for %d player%s", n, n == 1 and "" or "s")) end
    end
  end
  return stopped
end
-- full = true (4 times a second): every squad; finds new squads and squads that are gone.
-- full = false (20 times a second): only squads in action (fighting, marching, or changed in the last 3 s), and only
-- those whose state changed since it was last sent. Battles need the host's state to reach friends as fast as a
-- friend's order reaches the host; a death is sent the moment the head count changes.
-- (lane 90) the timing proof's army note (coop_world.lua W.proofQ: a TEST TOOL, it does nothing unless the session
-- check switched cfg.proof on): the soldiers per lord, dated in the tick this copy's squads changed
local function armyNote(why) local Wm = rawget(C, "world"); if Wm and Wm.proofQ then pcall(Wm.proofQ, why) end end
-- (lane 82, task 82f) whether the host sends a militia unit's names now (MT): when they differ from the last sent.
-- An emptied list (the unit is home) FORGETS the last names, so every call-up sends them again: a friend's call-up
-- waits up to 1 s for the host's fresh names (milFlush), and a repeat call-up of the same men sent none, so it went
-- out about 1.1 s after the host's, after the friend's game had stopped being ready for it (rep82d: 0 of 5 repeats
-- followed; with every lane 82 0.2.9 switch as before, call-up at +0.06 to +0.45 s: rep82e, 6 of 6).
-- Test switch (host): Coop.m82mtAgain = false (as before).
function C.mtWanted(K, str)
  if str == "" then if C.m82mtAgain ~= false then K.tokS = nil end; return false end
  if str ~= K.tokS then K.tokS = str; return true end
  return false
end

-- (lane 83, round 19) A NEW SQUAD IS ANNOUNCED ONLY ONCE IT HAS STOOD (research/.../lane_s21_83/design_sqhold.txt).
-- l88S23, day 416: rival A1's Brigands (18 men) were announced at the first full pass that saw them; their men were in
-- this host's unit list for 0.21 s (UF +5x18, then -5x18) and the squad was gone 0.58 s later, while a friend made it
-- 0.11 s after the line and showed its 18 men for about 1 s (the same event in l83r43a, at the same place: the test
-- save's own). Now a squad first seen after the world's first full pass waits, in full passes only, until:
--   1 it is still valid at a full pass at least Coop.m83sqStand s (0.4) after the pass that first saw it (the full
--     pass is every 0.5 s: seen at two passes in a row);
--   2 every man it counts is in the engine's unit list (l88S23's men had left it 0.37 s before the squad went), for at
--     most Coop.m83sqListMax s (3.0) from first sight, then it goes anyway (as before, with a line);
--   3 (round 17) a bandit squad's camp is set, for at most 1.5 s from first sight.
-- One gone while it waits is never sent: no N, no G (the line "made and gone on the host"). Not held: a squad a friend
-- raised or hired (S.raised: that friend's own action; the N line ties its own squad to this one), a squad with no men
-- and a militia unit (see below). Off: Coop.m83sqHold = false (round 17's camp wait stays; Coop.m83bWait = false ends
-- that too). S.sqNew: the squads that wait.
local function engAddrs(S, clock)                 -- the engine's unit list as a set of addresses, read once per pass
  if S.engAddrT == clock and S.engAddr then return S.engAddr end
  local set = {}
  pcall(function() local arr = S.eng.unitArr; local n = #arr; for i = 1, n do local okA, a = pcall(addrOf, un(arr[i])); if okA and a then set[a] = true end end end)
  S.engAddr, S.engAddrT = set, clock
  return set
end
local function menOut(S, h, n, clock)             -- how many of the squad's n men are not in the engine's unit list
  if (tonumber(n) or 0) <= 0 then return 0 end
  local set = engAddrs(S, clock); local inList = 0
  for _, u in ipairs(unitsOf(h)) do local okA, a = pcall(addrOf, u); if okA and a and set[a] then inList = inList + 1 end end
  return math.max(0, n - inList)
end
local function whyText(R) local t = {}; for _, k in ipairs({ "stood", "camp", "list" }) do if R.why[k] then t[#t + 1] = ({ stood = "to stand", camp = "for its camp", list = "for its men in the unit list" })[k] end end; return #t > 0 and table.concat(t, ", ") or "nothing" end
local function sqHeld(S, h, clock)                -- true: this new squad waits (nothing more of it in this pass)
  local hold = C.m83sqHold ~= false and not (S.raised and S.raised[h])
  local campWait = C.m83bWait ~= false
  if not hold and not campWait then return false end
  S.sqNew = S.sqNew or {}
  local R = S.sqNew[h]
  if not R then
    R = { t = clock, why = {} }; S.sqNew[h] = R; S.stats.sqNew = (S.stats.sqNew or 0) + 1
    pcall(function() local s = S.sc:GetSquad({ Value = h }); R.typ = s.unitType:ToString(); R.kind = ownerKind(s) end)
    pcall(function() R.n = S.sc:GetUnitCount({ Value = h }) end)
  end
  local age = clock - R.t
  -- (lane 83, round 17) a new bandit squad whose camp is not set yet waits up to 1.5 s for it (l83r39a: announced
  -- 0.14 s after the frame with no camp place, so a friend made the squad alone and later the camp with a second
  -- squad of its own, taken away 0.06 s later: 18 brigands the host never had); with the camp place a friend makes
  -- the camp and its squad together (E.campAt). Off: Coop.m83bWait = false.
  if campWait then
    local okB, isB, hasCamp = pcall(function()
      local sq = S.sc:GetSquad({ Value = h }); local op = sq.ownerPawn
      return valid(op) and op.isBandit == true, valid(un(sq.camp))
    end)
    -- (TEST SWITCH, round 18, host console: Coop.m83testCampLate = <s>) a new bandit squad's camp counts as not set for
    -- its first <s> seconds (the l83r39a order: the squad before its camp), so the wait above is seen working
    local late = tonumber(C.m83testCampLate)
    if okB and isB and hasCamp and late and age < late then
      hasCamp = false
      if not S.bLateSaid then S.bLateSaid = true; log("new bandit squad %d: its camp taken as not set for %.1f s (test switch)", h, late) end
    end
    if okB and isB and not hasCamp and age < 1.5 then R.why.camp = true; return true end
  end
  if not hold then return false end
  -- not held either: a squad with no men (nothing a friend could show before the host), and a militia unit (its men are
  -- the town's villagers; made empty, it goes as before, so a friend makes it the militia way and not as a ready-made
  -- squad: a call-up inside the hold would have named it with men)
  local n, mil = 0, false
  pcall(function() n = S.sc:GetUnitCount({ Value = h }) end)
  pcall(function() mil = (tonumber(S.sc:GetSquad({ Value = h }).squadType) or 0) == 1 end)
  if (tonumber(n) or 0) <= 0 or mil then return false end
  if age < (tonumber(C.m83sqStand) or 0.4) then R.why.stood = true; return true end
  local out = menOut(S, h, n, clock)
  if out > 0 then
    if age < (tonumber(C.m83sqListMax) or 3.0) then R.why.list = true; R.out = out; return true end
    S.stats.sqListMax = (S.stats.sqListMax or 0) + 1
    log("new squad %d (%s %s): %d of its %d men are not in this host's unit list after %.2f s: announced all the same", h, tostring(R.typ), tostring(R.kind), out, n, age)
  end
  return false
end

local function hostSnapshot(full)
  local S = C.s; local parts = {}; local seen = {}; local clock = os.clock()
  local noteWhy, noteAny = nil, false      -- (lane 90) a squad came, went, lost or gained men, or began or ended a rout
  local list
  if full then
    -- a routing squad drops out of its lord's list but still exists: keep following every squad we have seen
    list = allSquads(); local inList = {}
    for _, h in ipairs(list) do inList[h] = true end
    for h in pairs(S.sq) do if not inList[h] then list[#list + 1] = h end end
    -- (lane 83, round 19) and every new squad that waits (sqHeld), in a lord's list or not
    if S.sqNew then for h in pairs(S.sqNew) do if not inList[h] and not S.sq[h] then list[#list + 1] = h; inList[h] = true end end end
  else
    list = {}
    for h, K in pairs(S.sq) do
      if K.hot and clock - K.hot < 3.0 then list[#list + 1] = h
      elseif K.rcHot and clock - K.rcHot < 1.0 then list[#list + 1] = h      -- (task 82m) a retinue being called up under 5 men: its head count at once
      -- (lane 82, task 82g) A CALL-UP OR SEND-HOME GOES OUT AT ONCE: a quiet militia unit or retinue whose rally status
      -- changed is in this line (one read per such squad), not only in the next full line, up to 0.5 s later. A friend's
      -- game takes the host's repeat call-up only while the unit's list of equipped recruits still holds 5 men, and that
      -- list empties soon after the host's call-up (the host's stock line taking the kit out of the friend's houses is
      -- one cause): in rep82h the kit fell at +0.43 s and the friend's first look at the call-up came at +0.49 s (the
      -- squad line +0.11 to +0.54 s after the call-up, eqt82a). With this line the friend's call-up comes +0.05 to
      -- +0.17 s after the host's (kit82a to kit82c). Test switch (host): Coop.m82rsFast = false (as before).
      elseif C.m82rsFast ~= false and K.st and (K.st.mil or K.st.ret) then
        local okR, rs = pcall(function() if not sqValid(h) then return nil end; return tonumber(S.sc:GetSquad({ Value = h }).rallyingStatus) end)
        if okR and rs and rs ~= K.st.rs then list[#list + 1] = h; S.stats.rsFast = (S.stats.rsFast or 0) + 1 end
      end
    end
    if #list == 0 then return end
  end
  for _, h in ipairs(list) do
    local live = sqValid(h)
    if live then seen[h] = true end
    -- (lane 83, round 19) a new squad that waits (sqHeld): nothing more of it in this pass. (Round 17's camp wait ran
    -- on into the step below with no K: "attempt to index a nil value (local 'K')" ended the host's tick, l83r43a.)
    if live and not S.sq[h] and S.baseDone and sqHeld(S, h, clock) then live = false end
    if live then
      local st = sqState(h); local K = S.sq[h]
      if not K then
        local R = S.sqNew and S.sqNew[h]; if R then S.sqNew[h] = nil end
        K = { n = st.n, list = aliveList(h), hot = clock }; S.sq[h] = K
        if S.baseDone then
          local waited = R and next(R.why) ~= nil
          announce(h, st, nil, waited and R.t or nil, waited and whyText(R) or nil); noteWhy = (noteWhy and (noteWhy .. ",") or "new ") .. h; noteAny = true
          if waited then local ms = (clock - R.t) * 1000; if ms > (S.stats.sqHeldMs or 0) then S.stats.sqHeldMs = math.floor(ms + 0.5) end end
        end
      elseif st.n ~= K.n then
        noteAny = true
        local cur = aliveList(h); local has, places = {}, {}
        for _, e in ipairs(cur) do has[e.id] = true end
        -- a man who is no longer in the squad died only if the game says so (SMUnit.dead) or he no longer exists.
        -- Militia men who walk home after "disband" leave the squad alive: reported as deaths, they were killed on
        -- every friend's copy (session 20: a friend's town lost its 13 militia men each time the host sent them home)
        local toks, named = {}, false
        local regs, anyReg = {}, false                 -- (lane 64) the region of each body (see bodyRegion)
        local ids = {}
        for i, e in ipairs(K.list) do
          if not has[e.id] then
            local alive = false; pcall(function() alive = valid(e.u) and not e.u.dead end)
            if not alive then
              places[#places + 1] = i; toks[#toks + 1] = e.tok or "-"; if e.tok and e.tok ~= "-" then named = true end
              local rg = (C.deathRegion ~= false) and bodyRegion(e.u) or "-"
              regs[#regs + 1] = rg; if rg ~= "-" then anyReg = true; S.stats.deathRegionSent = (S.stats.deathRegionSent or 0) + 1 else S.stats.deathRegionNone = (S.stats.deathRegionNone or 0) + 1 end
              local idn = tonumber(e.id); ids[#ids + 1] = idn and string.format("%d", idn) or "-"   -- (lane 64, item 1) the host's unit id of his body
            else S.stats.leftAlive = (S.stats.leftAlive or 0) + 1 end
          end
        end
        K.list = cur; K.n = st.n; K.hot = clock
        -- the marks of the dead follow their places only when one of them has a name (see aliveList)
        -- (lane 64) with the regions of the bodies the marks always go ("-" for a man without a name): a friend of 0.2.6
        -- reads "-" as "by his place", as before, and leaves the fifth field alone; (item 1) the host's unit ids sixth,
        -- so a friend can pair its body with the host's by id (coop_x_events.lua placePairs)
        if #places > 0 and (anyReg or C.deathIds ~= false) then send(string.format("D %d %s %s %s %s", h, table.concat(places, ","), table.concat(toks, ","), table.concat(regs, ","), table.concat(ids, ",")))
        elseif #places > 0 then send(string.format("D %d %s%s", h, table.concat(places, ","), named and (" " .. table.concat(toks, ",")) or "")) end
      end
      if K.st and (K.st.ctl == FLEEING) ~= (st.ctl == FLEEING) then noteAny = true end   -- (lane 90) a rout: the army count changes
      K.st = st; K.stT = clock     -- (lane 48) kept for the men module (coop_x_men.lua): its squad states without reads of its own
      local enc = string.format("%d,%d,%d,%d,%.0f,%.0f,%.0f,%d,%d,%s,%.0f,%.0f,%d,%d", h, st.n, st.ctl, st.tgt, st.tx, st.ty, st.tz, st.push, st.behav,
        st.skKey == "" and "-" or st.skKey, st.cx, st.cy, st.eng and 1 or 0, st.rs)
      if enc ~= K.enc then K.hot = clock end            -- it moved, fought, or got an order: watch it closely for 3 s
      -- (lane 38) the full list also carries, per squad (not part of the change test):
      --   15 run   1 when most of its first men run (SMUnit.sprintMode), else 0
      --   16 spd   its men's mean ground speed (SMUnit.realSpeed, x10): a rival's men called up by its lord's own
      --            decision walk to their muster, the same unit called up on a friend by the rally tool runs (s3, s4:
      --            200 m apart); a friend holds its mustering men to this speed
      --   17 face  the mean of its men's SMUnit.dir (degrees). Measured (lane 38 p2, host only): a line A->B given
      --            with formALineArmy leaves the men's dir pointing from A to B (0, 180, 90, 270 for the four ways)
      --   18 len   its men's spread along that direction (dm): the length of its line
      --   19 rod   (lane 82, task 82j) Squad.ralliedOnDay, the day of its last call-up (or of its making): each copy's
      --            rally routine stamps its own day, and a friend's day turns after the host's (or, after a catch-up,
      --            before it), so a friend writes the host's (C.m82fn.rodTick)
      if full then
        local run, spd, face, len = 0, 0, -1, 0
        pcall(function()
          local arr = S.sc:GetSquad({ Value = h }).unitArr; local n = #arr; local r, m, fx, fy, pts = 0, 0, 0, 0, {}
          for i = 1, n do local u = un(arr[i]); if valid(u) then
            m = m + 1; if i <= 8 and u.sprintMode then r = r + 1 end
            spd = spd + (tonumber(u.realSpeed) or 0); local d = u.dir; fx = fx + d.X; fy = fy + d.Y; local q = u.realPos; pts[#pts + 1] = { q.X, q.Y } end end
          if m > 0 then
            if r * 2 > math.min(8, m) then run = 1 end
            spd = spd / m
            local l = math.sqrt(fx * fx + fy * fy)
            if l > 0.01 then
              face = math.floor(math.deg(math.atan(fy, fx)) % 360 + 0.5)
              local ux, uy = fx / l, fy / l; local lo, hi = 1e12, -1e12
              for _, q in ipairs(pts) do local v = q[1] * ux + q[2] * uy; if v < lo then lo = v end; if v > hi then hi = v end end
              len = (hi - lo) / 10
            end
          end
        end)
        parts[#parts + 1] = string.format("%s,%d,%.0f,%d,%.0f,%d", enc, run, spd * 10, face, len, math.tointeger(st.rod) or -1)
      elseif enc ~= K.enc then parts[#parts + 1] = enc end
      K.enc = enc
      -- (round 2) another lord's militia: WHO its men are (their marks, family.name, as for deaths) whenever the list
      -- changes: "MT <squad> <mark,mark,...>". A friend calls up its own copy of the unit with the rally tool, whose men
      -- are other villagers from other houses: the muster gathered 45-58 m apart (s10). The friend takes these men.
      -- (lane 82, int19) and in the 20-a-second lines too, when the list changed (K.list is read again at each change of
      -- the head count): at a call-up the names went only with the full lines, up to 0.5 s behind the head counts, so a
      -- friend put a lord's militia to the older names and its retinue to the newer count (m82z1: 7 named, the host's
      -- count 8; the friend showed 7 + 5, the host 7 + 4 then 8 + 5). Test switch: Coop.m82mtNow = false (as before).
      if (full or C.m82mtNow ~= false) and st.mil and K.list then
        local okO, other = pcall(function() local op = S.sc:GetSquad({ Value = h }).ownerPawn; return valid(op) and op:GetAddress() ~= S.p1:GetAddress() end)
        -- (lane 82, int8) the player's own militia too (C.m82own): its men are the same villagers on every copy, but the
        -- two games share them out between units in their own way (m82a: host 5+5 then 6+5, friend 5+6)
        if okO and (other or C.m82own ~= false) then
          local t = {}; for _, e in ipairs(K.list) do if e.tok and e.tok ~= "-" then t[#t + 1] = e.tok end end
          table.sort(t); local str = table.concat(t, ",")
          if C.mtWanted(K, str) then send(string.format("MT %d %s", h, str)); if not full then S.stats.mtNow = (S.stats.mtNow or 0) + 1 end end
        end
      end
      -- (lane 82, task 82e) THE LISTS OF A MILITIA UNIT: its assigned and equipped recruits by mark, in the game's own
      -- order: "ML <squad> <rally status> <a1,a2,...> <e1,e2,...>" ("-" for an empty list), read at most once a second a
      -- unit and at once when its rally status changed, sent when they changed. The army card draws its count from them
      -- ("<men>/<equipped>" up, "<equipped>/<size>" at home) and its word at home; the game calls up the equipped men. A
      -- friend's own deal keeps other men after its send-homes (listTick), so the friend gives its men the host's units
      -- and lets its region deal again. Every lord's militia. Test switch (host): Coop.m82lists = false.
      -- (task 82f item 4c) a retinue's lists too: no deal is made for it, a friend checks its head of men (retShortTick)
      if (st.mil or st.ret) and C.m82lists ~= false and (K.lsRs ~= st.rs or clock - (K.lsT or 0) >= 1.0) then
        K.lsT = clock; K.lsRs = st.rs
        local okL, a, e = pcall(function()
          local s = S.sc:GetSquad({ Value = h })
          local function marks(arr) local t = {}; for i = 1, #arr do local u = un(arr[i]); if valid(u) then t[#t + 1] = soldierTok(u) end end; return t end
          return marks(s.assignedRecruits), marks(s.equippedRecruits)
        end)
        if okL then
          local str = string.format("%d %s %s", st.rs, #a > 0 and table.concat(a, ",") or "-", #e > 0 and table.concat(e, ",") or "-")
          -- and again every 10 s unchanged: a friend that joined or loaded a fresh world since has them then
          if str ~= K.lsStr or clock - (K.lsSentT or 0) >= 10.0 then K.lsStr = str; K.lsSentT = clock; send("ML " .. h .. " " .. str); S.stats.mlSent = (S.stats.mlSent or 0) + 1 end
        end
      end
      -- (lane 82, task 82f item 6) THE FATIGUE BAR: the card's bar is its men's mean stamina, and each copy's game drains
      -- and restores its own men's stamina by their own walk (lst82d: the bars up to 0.030 apart while up; the session
      -- check's uv section 0.01 apart at its day samples). While a militia unit or retinue is up, each man's stamina by
      -- mark, up to twenty times a second: "MS <squad> <mark>:<thousandths>,..." when a man's value moved 0.002 since the
      -- last line, at least every 2 s; a friend writes the host's values on the same men. Five a second were too few
      -- (x82c: a friend's men that sprint to their places here drain about 0.06 a second faster: the bar 0.013 below the
      -- host's between two lines). Test switch (host): Coop.m82stamina = false.
      -- (task 82k) THE MEN'S CARRIED VALUES, ONE WRITER (MU, design_m82_k.txt): every man's stamina, morale, experience
      -- and a militia man's gear, by mark, exactly, in place of MS (and of the stats module's ST Q / ST G, written by
      -- place over MS's hold: uvm82a). Test switch (host and friend): Coop.m82mu = false (MS and ST Q / ST G as before).
      if C.m82mu ~= false then
        local okMu, eMu = pcall(C.m82fn.muSend, S, h, st, K, clock)
        if not okMu then countErr(S, "muSend", eMu) end
        local okMh, eMh = pcall(C.m82fn.mhSend, S, h, st, K, clock)   -- (task 82p) the headwear at home
        if not okMh then countErr(S, "mhSend", eMh) end
      elseif (st.mil or st.ret) and st.rs ~= 0 and C.m82stamina ~= false and clock - (K.msT or 0) >= 0.05 then
        K.msT = clock
        local okM, parts, moved = pcall(function()
          local t, mv = {}, false; local last = K.msLast or {}
          for _, e in ipairs(aliveList(h)) do
            local v = math.floor((tonumber(e.u.stamina) or 0) * 1000 + 0.5)
            t[#t + 1] = e.tok .. ":" .. v
            local was = last[e.tok]; if not was or math.abs(was - v) >= 2 then mv = true end
          end
          return t, mv
        end)
        if okM and #parts > 0 and (moved or clock - (K.msSentT or 0) >= 2.0) then
          K.msSentT = clock; K.msLast = {}
          for _, p in ipairs(parts) do local tk, v = p:match("^(.*):(%-?%d+)$"); if tk then K.msLast[tk] = tonumber(v) end end
          send("MS " .. h .. " " .. table.concat(parts, ",")); S.stats.msSent = (S.stats.msSent or 0) + 1
        end
      end
    end
  end
  if full then
    for h in pairs(S.sq) do if not seen[h] then S.sq[h] = nil; send("G " .. h); noteWhy = (noteWhy and (noteWhy .. "; ") or "") .. "gone " .. h; noteAny = true end end
    -- (lane 83, round 19) a new squad gone while it waited (sqHeld) was never announced: no G line either
    if S.sqNew then
      for h, R in pairs(S.sqNew) do
        if not seen[h] then
          S.sqNew[h] = nil; S.stats.sqGoneHeld = (S.stats.sqGoneHeld or 0) + 1
          log("new squad %d (%s %s, %s men) made and gone on the host in %.2f s, before it was announced (it waited %s): never sent", h, tostring(R.typ), tostring(R.kind), tostring(R.n), clock - R.t, whyText(R))
        end
      end
    end
    S.baseDone = true
  end
  if full or #parts > 0 then
    local list = table.concat(parts, ";")
    send(string.format("S %.2f %d %.6f %s %s", S.eng.gameSpeed, hostStopped() and 1 or 0, gameClock(),      -- (lane 82f: 6 decimals, a day's turn told apart)
       list == "" and "-" or list, full and "F" or "P"))
  end
  if noteAny then armyNote(noteWhy) end
end
C.hostSnapshotFn = hostSnapshot  -- (lane 83, round 19) for the desk test (tests/lane83/t_sqhold.lua)

-- (lane 64, task 64f) THE DEATHS OF ONE FRAME GO OUT IN ITS TICK. A death reaches a friend by one of three lines, each
-- with its own look: a soldier's by the squad pass (D; a squad that moved or fought in the last 3 s is looked at every
-- tick, every other one twice a second), a villager's by the events module's look (E PD, once a second), an animal's
-- by its body look (E AD). Deaths of one host frame came to a friend one by one (forced l64dk1, case E: a villager and
-- a farm animal of the town in one frame, the host's bodies there 1 -> 3, the friend's 1 -> 2 -> 3 with the 2 for
-- 0.22 s; case G: two squads' men, 0.12 s apart). Now the host reads in every tick the length of each region's body
-- list and its newest body (a death puts a body at the end of its region's list; a body taken away and a death in one
-- frame keep the length): when that changed, every squad is looked at in this tick (full pass) and S.bodyT tells the
-- events module to look at the villagers and the bodies in this tick too, so all lines of the frame go together.
-- (the regions are taken again every 10 s and in a new world.) Test switch, host console: Coop.m64bodyTick = false.
local function bodyLook(S, clock)
  if not S.bodyRegs or S.bodyW ~= S.worlds or clock - (S.bodyRegsT or -1e9) >= 10.0 then
    if S.bodyW ~= S.worlds then S.bodySig = nil end
    S.bodyRegs = {}; S.bodyW = S.worlds; S.bodyRegsT = clock
    local arr = S.eng.regions
    for i = 1, #arr do local r = un(arr[i]); if valid(r) then S.bodyRegs[#S.bodyRegs + 1] = r end end
  end
  local n, tail = 0, 0
  for _, r in ipairs(S.bodyRegs) do
    if valid(r) then
      local c = r.corpses; local m = #c
      n = n + m
      if m > 0 then local okA, a = pcall(function() return un(c[m]):GetAddress() end); if okA and type(a) == "number" then tail = (tail + a % 1000003) % 1000003 end end   -- (the length first: no read past the end)
    end
  end
  local sig = n .. "/" .. tail
  local was = S.bodySig; S.bodySig = sig
  if was == nil or sig == was then return false end
  S.bodyT = clock; S.stats.bodyTicks = (S.stats.bodyTicks or 0) + 1
  return true
end
-- the host's squad look of one tick (the core's tick calls it; the desk test tests/lane64/t_bodylook.lua too)
local function hostSnapStep(S, clock)
  -- (lane 64, task 64f) the tick the host's bodies changed: every squad is looked at now (see bodyLook)
  local bodyNow = false
  if C.m64bodyTick ~= false then local okB, b = pcall(bodyLook, S, clock); if okB then bodyNow = b else countErr(S, "bodyLook", b) end end
  -- the tick's death lines are held on a friend from this line to the UE the core sends after the modules (C.bodyHeld)
  if bodyNow then send("UB"); S.bodyUB = clock end
  if bodyNow or clock - (S.tFast or 0) >= 0.05 then
    S.tFast = clock
    -- (lane 47, round two) every squad's state twice a second (was four times); a squad that moved, fought or got an
    -- order in the last 3 s stays at 20 a second. A change of a quiet squad reaches a friend at most 0.5 s after it
    -- happened (was 0.25 s), then the squad is "hot"
    local full = bodyNow or clock - S.tSnap >= 0.5; if full then S.tSnap = clock end
    hostSnapshot(full)
  end
end
C.bodyLookFn = bodyLook; C.hostSnapStepFn = hostSnapStep  -- (for the desk test tests/lane64/t_bodylook.lua)

-- ---------------------------------------------------------------- friend: follow the host
local function uidIndex()
  local S = C.s
  if S.uidIndex and os.clock() - S.uidIndexT < 2.0 then return S.uidIndex end
  local idx = {}
  for _, h in ipairs(allSquads()) do if sqValid(h) then for _, u in ipairs(unitsOf(h)) do idx[u.UniqueID] = u end end end
  S.uidIndex = idx; S.uidIndexT = os.clock()
  return idx
end

-- Removing a squad on a friend's copy. The game's own "remove squad" is safe only on a squad that is not fighting:
-- a bandit group removed while its men were setting houses on fire crashed the game in its projectile update (README
-- session 20: access violation at RVA 4dbad42, the thrown torch still pointed at its thrower). Men who set fire to
-- houses show nothing on the squad (not engaged, no target), so there is no reliable "busy" test. Rule: a squad with
-- men is always halted first and removed 4 s later (longer than anything stays in the air), and only if it is not
-- fighting then. One that will not calm down within 8 s (a routing squad, say) loses its men the game's normal way (they die) and is removed
-- when it is empty. An empty squad is removed at once.
local function sqBusy(h)
  local busy = false
  pcall(function()
    local s = C.s.sc:GetSquad({ Value = h })
    busy = (s.isEngaged and true or false) or s.targetSquad.Value ~= 0 or #s.engagedSquads > 0
    if not busy then local b = s.targetBuildingPart; if b and b:IsValid() then busy = true end end
  end)
  return busy
end
-- (lane 76) A squad that is gone on the host stood on a friend's map for the 4 s of the rule above: another lord's
-- army read 36 here when the host had 0, 4.45 s after the host last had 36 (l76e; the owner's bar is 3 s). The 4 s
-- are there for what may still be in the air. So this copy keeps, for every squad, how long it has been quiet, in
-- seconds of RUNNING game (a paused game keeps its arrows in the air): since it was first seen, since its last fight
-- flag or raid, since it began to flee. A squad that has been quiet for over 4 s when the host's word comes has
-- nothing of its own in the air: it is halted and removed at the next look (0.5 s), not 4 s later. Every other squad
-- keeps the old rule unchanged. Any doubt (not watched for 4 s yet, a read that fails, a man in a fighting stance
-- or with a task of his own) means the old rule. C.rmFast = false switches the short way off.
local function calmNote(clock)
  local S = C.s
  local K = S.calm
  if not K or K.world ~= S.worlds then K = { world = S.worlds, run = 0, last = clock, seen = {}, busy = {}, flee = {} }; S.calm = K end
  local dt = clock - K.last; K.last = clock
  -- time counts only while the game really runs: not paused and a speed above 0 (a speed of 0 without the pause
  -- flag stands still too); unreadable = no time counted
  local runs = false; pcall(function() runs = not isPaused() and (tonumber(S.eng.gameSpeed) or 0) > 0.001 end)
  if runs and dt > 0 then K.run = K.run + math.min(dt, 1.0) end
  local here = {}
  for _, h in ipairs(allSquads()) do
    if sqValid(h) then
      here[h] = true
      K.seen[h] = K.seen[h] or K.run
      if sqBusy(h) then K.busy[h] = K.run; S.busyT[h] = clock end
      -- a raid (skill 19: its men loot, kill or throw torches by their own tasks, the squad shows no fight flag)
      -- is not quiet; the old rule itself is left as it was (S.busyT is not touched)
      local okR, raid = pcall(function()
        local sk = S.sc:GetSquad({ Value = h }).activeSkills
        for i = 1, #sk do if tonumber(un(sk[i])) == RAIDING then return true end end
        return false
      end)
      if not okR or raid then K.busy[h] = K.run end
      local okF, fleeing = pcall(function() return S.sc:GetSquad({ Value = h }).Control == FLEEING end)
      if okF and fleeing then K.flee[h] = K.flee[h] or K.run else K.flee[h] = nil end
      if not okF then K.busy[h] = K.run end
    end
  end
  for h in pairs(K.seen) do if not here[h] then K.seen[h] = nil; K.busy[h] = nil; K.flee[h] = nil end end
end
local function menQuiet(h)
  local ok, quiet = pcall(function()
    local arr = C.s.sc:GetSquad({ Value = h }).unitArr
    for i = 1, #arr do
      local u = un(arr[i])
      -- a man with a task of his own (a raider's torch, loot or murder task; an idle soldier has none: 36 of 36
      -- idle archers read 0 tasks, l76g) or in a fighting stance: not quiet
      if valid(u) and not u.dead and (u.fightingStance or #u.Tasks > 0) then return false end
    end
    return true
  end)
  return ok and quiet == true
end
-- (lane 90) A YOUNG SQUAD. The host's game makes another lord's squad and takes it away within half a second (seen
-- in four session checks: mercenaries of the rival lord A1, 18 to 72 men). The host says "gone" 0.53 to 0.72 s after
-- it announced the squad; this copy made it 0.05 to 0.21 s after the announcement. Watched for under 4.5 s, it took
-- the 4 s rule above and stood here 4.6 to 5.1 s, 4.1 to 4.5 s after the host's word (the owner's bar is 3 s). But a
-- squad this copy made itself for the host (spawnCompleteUnit) has been watched ALL its life: from the tick it was
-- made, every tick (youngTick), and in every entry of the host's state for it. If nothing in that life could have
-- thrown anything (no target, no fight flag, no engaged squad, no building target, no raid skill, no rout, no man in
-- a fighting stance or with a task of his own, no failed read, and none of the host's entries for it named a target,
-- a fight, a rout or a raid), nothing of it is in the air: it takes lane 76's short way (halted, removed at the next
-- look, asked again at the removal). Any doubt: the 4 s rule. C.rmYoung = false gives the rule of before.
-- nil when squad h is quiet now, else why not
local function youngStir(h)
  local ok, why = pcall(function()
    local s = C.s.sc:GetSquad({ Value = h })
    if s.Control == FLEEING then return "it flees" end
    if s.isEngaged or s.targetSquad.Value ~= 0 or #s.engagedSquads > 0 then return "a fight flag or a target" end
    local b = s.targetBuildingPart; if b and b:IsValid() then return "a building target" end
    local sk = s.activeSkills; for i = 1, #sk do if tonumber(un(sk[i])) == RAIDING then return "the raid skill" end end
    local arr = s.unitArr
    for i = 1, #arr do
      local u = un(arr[i])
      if valid(u) and not u.dead and (u.fightingStance or #u.Tasks > 0) then return "a man in a fighting stance or with a task" end
    end
    return nil
  end)
  if not ok then return "a read failed" end
  return why
end
-- every tick on a friend: each young squad is looked at until it is gone or lane 76's quiet rule has it
local function youngTick()
  local S = C.s; local Y = S.young
  if not Y or next(Y) == nil then return end
  local K, clock = S.calm, os.clock()
  for h, y in pairs(Y) do
    if y.world ~= S.worlds or not sqValid(h) or clock - y.t > 120 then Y[h] = nil
    elseif not y.word and K and K.world == S.worlds and K.seen[h] and K.run - K.seen[h] >= 4.5 then Y[h] = nil   -- watched long enough: the quiet rule has it
    elseif not y.stirred then
      y.looks = (y.looks or 0) + 1
      local why = youngStir(h)
      if why then y.stirred = why; y.stirT = clock end
    end
  end
end
C.youngTickFn = youngTick      -- (lane 90) for the desk test
local function youngQuiet(h, fleeing)
  local S = C.s; local K = S.calm; local y = S.young and S.young[h]
  if C.rmYoung == false or not y or y.stirred or fleeing then return false end
  if y.world ~= S.worlds or not K or K.world ~= S.worlds or K.busy[h] or K.flee[h] then return false end
  local why = youngStir(h)
  if why then y.stirred = why; y.stirT = os.clock(); return false end
  return true
end
-- has this squad been quiet for over 4 s of running game (see above)? fleeing: it has fled for that long (a fleeing
-- squad throws nothing; it keeps its fight flags)
local function sqQuiet(h, fleeing)
  local S = C.s; local K = S.calm
  if C.rmFast == false or not K or K.world ~= S.worlds then return false end
  local seen = K.seen[h]; if not seen or K.run - seen < 4.5 then return youngQuiet(h, fleeing) end   -- (lane 90) young: see above
  if fleeing then local f = K.flee[h]; return f ~= nil and K.run - f > 4.0 end
  local b = K.busy[h]; if b and K.run - b <= 4.0 then return false end
  return menQuiet(h)
end
local function removeSafe(h, why)
  local S = C.s; local sc = S.sc; local clock = os.clock()
  S.rmQ = S.rmQ or {}; S.busyT = S.busyT or {}; S.rmDone = S.rmDone or {}
  if S.rmQ[h] or not sqValid(h) then return end
  -- The game takes a squad away some seconds after it is asked to (session 21: a refused company stayed in the
  -- player's list for about 20 s and was asked for three times). One request is enough; ask again only after 30 s.
  if S.rmDone[h] and clock - S.rmDone[h] < 30.0 then return end
  S.rmByMod = S.rmByMod or {}; S.rmByMod[h] = clock          -- the watcher must not report this as the player's own removal
  if sc:GetUnitCount({ Value = h }) == 0 then
    -- (task 82u) a squad with no man left whose torch is still in the air: removeTick takes it when the torch has landed
    local tn0 = nil
    if C.m82airAll ~= false then local _, _, t3 = C.m82fn.airAny(S, h); tn0 = t3 end
    if tn0 and tn0 > 0 then S.rmQ[h] = { t = clock, why = why, haltT = clock }; log("squad %d is to be removed (%s): no man left, %d of its torches in the air: when they have landed", h, why, tn0); return end
    sc:RequestRemoveSquad({ Value = h }); S.rmDone[h] = clock; S.stats.removed = (S.stats.removed or 0) + 1
    log("squad %d removed (%s)", h, why)
    return
  end
  local fleeing = false; pcall(function() fleeing = sc:GetSquad({ Value = h }).Control == FLEEING end)
  local fast = sqQuiet(h, fleeing)                -- (lane 76) quiet for over 4 s already: nothing of its own is in the air
  -- (task 82u) "quiet" is a guess from the squad's flags; the list is the fact: a torch of it in the air = not the short way
  if fast and C.m82airAll ~= false then local _, _, tnF = C.m82fn.airAny(S, h); if tnF and tnF > 0 then fast = false; S.stats.fastHeldAir = (S.stats.fastHeldAir or 0) + 1 end end
  S.rmQ[h] = { t = clock, why = why, haltT = clock, fast = fast or nil, fled = fleeing or nil }
  if fast then S.stats.removedFast = (S.stats.removedFast or 0) + 1 end
  -- (lane 90) a young squad: every condition of the young way at the host's word, in the log
  local y = S.young and S.young[h]
  if y then
    y.word = clock
    local K = S.calm
    if fast and not (K and K.seen[h] and K.run - K.seen[h] >= 4.5) then S.stats.removedYoung = (S.stats.removedYoung or 0) + 1 end
    log("squad %d (made here %.2f s ago for the host's %s) at the host's word: the young way is %s (stirred: %s; noted busy: %s; fleeing: %s; now: %s; looked at %d times)",
      h, clock - y.t, tostring(y.hh), fast and "open" or "closed", tostring(y.stirred or "no"), tostring(K ~= nil and K.busy[h] ~= nil),
      tostring(fleeing), tostring(youngStir(h) or "quiet"), y.looks or 0)
  end
  -- (lane 82, int21: A SQUAD'S TAKE-OUT IN ONE STEP) the short way waited for the next look (0.4 s on, looked at every
  -- 0.5 s): l83r36a, a fled squad of A1 taken away on the host in one frame (11 men) stood here 0.9 s more, and this
  -- copy's own game ended its flight first, 1 man then 10 (no removal of the mod's ran). A squad of the short way has
  -- nothing of its own in the air (fled for over 4 s, or quiet for over 4 s), so it is taken away at the host's word,
  -- in this tick; a young squad whose young way is open too (its quiet life was looked at just now: rm82a, the host's
  -- AI took a company of 36 away 4.2 s after making it, in one frame; here 1.0 s later, also in one frame). The game's
  -- own "remove squad" takes all the men in one frame (rm82a: 436 -> 400 on both copies). The 4 s rule is as before.
  -- Test switch: Coop.rmNow = false (as before).
  if fast and C.rmNow ~= false then
    sc:RequestRemoveSquad({ Value = h }); S.rmQ[h] = nil; S.rmDone[h] = clock; S.stats.removed = (S.stats.removed or 0) + 1
    S.stats.removedNow = (S.stats.removedNow or 0) + 1
    log("squad %d removed at once (%s): %s for over 4 s, at the host's word", h, why, fleeing and "fled" or "quiet")
    return
  end
  -- A squad that flees here (the game's own rout, started with the host's) is not halted and its men are never
  -- "let die" (below): they became bodies in the player's region that the host does not have (lane 4, session 21:
  -- 8 fled bandits killed here, approval 46 against the host's 57 three days later through "unburied", then families
  -- and a resync). It is taken away 4 s later with the game's own "remove squad" whatever its fight flags say (a
  -- fleeing squad keeps "engaged" set here; it throws nothing). Tried on a fleeing squad of 4: gone at once, no
  -- bodies, no crash.
  if fleeing then
    -- (task 82s: THE LATE SIDE) the 4 s are there for what the squad threw BEFORE it fled (a fleeing squad throws
    -- nothing), so they count from the START of the flight, in seconds of running game, not from the host's word: a
    -- squad that fled 2.5 s before the word waited 4 s after it (6.5 s of flight), over the owner's 3 s. Now the
    -- entry keeps what is left of the flight's first 4 s (C.m82fn.rmFledTick counts it down every tick and removes
    -- the squad at 0); a flight not noted yet (the look is every 0.5 s) counts from now. The 4 s after the word stay
    -- as the upper bound (removeTick, unchanged). Switch: Coop.m82rmFled = false (the rule of before).
    local K = S.calm; local q = S.rmQ[h]
    if q and not fast and C.m82rmFled ~= false and K and K.world == S.worlds then
      local part = 0
      pcall(function() if not isPaused() and (tonumber(S.eng.gameSpeed) or 0) > 0.001 then part = math.max(0, math.min(clock - K.last, 1.0)) end end)
      if not K.flee[h] then K.flee[h] = K.run + part end
      q.fledLeft = math.max(0, 4.0 - (K.run + part - K.flee[h])); q.fledT = clock
      log("squad %d is to be removed (%s): it flees here (for %.2f s), removed without a halt when it has fled for 4 s: in %.2f s of running game", h, why, 4.0 - q.fledLeft, q.fledLeft); return
    end
    log("squad %d is to be removed (%s): it flees here, removed %s without a halt", h, why, fast and "at the next look (it has fled for over 4 s)" or "in 4 s"); return
  end
  -- (task 82u: A SQUAD THAT DOES NOT FLEE) the halt and the 4 s made every such squad over 3 s late. What the wait
  -- guards is read (out/t82_projectile_static.txt, out/u82_melee_static.txt): a thrown torch that lands after its
  -- thrower is destroyed; a man in a melee is safe to remove (the game clears every other man's pointers to him and
  -- its pending hits test both sides; an arrow of a destroyed archer is skipped by the game, and MEASURED (run
  -- rn82c1): the halt does not end an archer's volley task, so a test that waited for arrows and shooting tasks ran
  -- into the 4 s again). So the squad goes at the host's word when no TORCH of it is in the air and no man of it
  -- holds the torch task (C.m82fn.airAny); else it is halted as before and C.m82fn.rmAirTick looks every tick. The
  -- 4 s rule (removeTick) stays the upper bound. Switch: Coop.m82airAll = false.
  if C.m82airAll ~= false and not fast then
    local airN, thr, tn = C.m82fn.airAny(S, h)
    if tn == 0 and thr == 0 then
      sc:RequestRemoveSquad({ Value = h }); S.rmQ[h] = nil; S.rmDone[h] = clock; S.stats.removed = (S.stats.removed or 0) + 1
      S.stats.removedAirNow = (S.stats.removedAirNow or 0) + 1
      log("squad %d removed at once (%s): no torch of it is in the air and no man of it holds the torch task (%d of its arrows in the air), at the host's word", h, why, airN or 0)
      return
    end
    if tn then
      local q = S.rmQ[h]; q.airAll = true; q.airMax = tn; q.thrMax = thr
      log("squad %d waits: %d of its torches in the air, %d men on the torch task (it does not flee)", h, tn, thr)
    end
  end
  pcall(function() sc:SetSkillActive({ Value = h }, HALT, true, true) end)
  log("squad %d is to be removed (%s): halted, removed %s", h, why, fast and "at the next look (quiet for over 4 s)" or "in 4 s")
end
C.removeSafe = removeSafe; C.sqBusy = sqBusy; C.sqQuiet = sqQuiet
-- every 0.5 s on a friend's copy: note which squads are busy, and work the removal queue
local function removeTick(clock)
  local S = C.s; local sc = S.sc
  S.busyT = S.busyT or {}
  calmNote(clock)                                  -- (lane 76) also notes the busy squads (S.busyT), as before
  if not S.rmQ then return end
  for h, q in pairs(S.rmQ) do
    if not sqValid(h) then S.rmQ[h] = nil
    else
      local n = sc:GetUnitCount({ Value = h })
      local fleeing = false; pcall(function() fleeing = sc:GetSquad({ Value = h }).Control == FLEEING end)
      -- (lane 76) the short way holds only while the squad stays as it was when the host's word came: still quiet
      -- (or still fleeing). Anything else: the old rule, counted from the word's own time.
      if q.fast and not ((q.fled and fleeing) or (not q.fled and not fleeing and sqQuiet(h, false))) then
        q.fast = nil; log("squad %d did not stay quiet: removed by the 4 s rule", h)
      end
      local wait = q.fast and 0.4 or 4.0
      -- (task 82u) the waits here are wall-clock: under a pause a torch of the squad stays frozen in the air and the
      -- removal after 4 s destroyed its thrower (the crash when the game ran on). Never while a torch of it is in the
      -- air (a torch always lands: its flight is game time). Switch: Coop.m82airAll = false.
      local torchN = nil
      if C.m82airAll ~= false and (n == 0 or clock - q.t >= wait) then
        local _, _, tn = C.m82fn.airAny(S, h); torchN = tn
        if tn and tn > 0 and not q.heldAir then
          q.heldAir = clock; S.stats.rmHeldAir = (S.stats.rmHeldAir or 0) + 1
          log("squad %d: its wait is over but %d of its torches are still in the air: it waits for them", h, tn)
        end
      end
      if torchN and torchN > 0 then
        -- held
      elseif n > 0 and fleeing and clock - q.t < wait then
        -- a fleeing squad: wait the 4 s, then remove it (next branch); never halted, never killed
      elseif n == 0 or (clock - q.t >= wait and (fleeing or clock - (S.busyT[h] or -100) > 4.0)) then
        sc:RequestRemoveSquad({ Value = h }); S.rmQ[h] = nil; S.rmDone = S.rmDone or {}; S.rmDone[h] = clock; S.stats.removed = (S.stats.removed or 0) + 1
        log("squad %d removed (%s, after %.1f s)", h, q.why, clock - q.t)
      elseif clock - q.t > 8.0 and not q.killed then
        q.killed = true
        if C.men and C.men.squadGone then pcall(C.men.squadGone, h) end   -- (lane 43) out of the native table first
        local list = unitsOf(h); local toks = {}   -- (task 82g) each man in the log (the deaths of this copy the host did not tell)
        for _, u in ipairs(list) do if #toks < 40 then toks[#toks + 1] = soldierTok(u) end; pcall(function() u:just_die() end) end
        S.stats.calmKilled = (S.stats.calmKilled or 0) + #list
        log("squad %d would not calm down: its %d men were let die, removed when empty (%s)", h, #list, table.concat(toks, ","))
      elseif clock - q.haltT > 3.0 then q.haltT = clock; pcall(function() sc:SetSkillActive({ Value = h }, HALT, true, true) end) end
    end
  end
end
C.removeTickFn = removeTick      -- (lane 76) for the desk test
-- (task 82s) every tick on a friend: the fleeing squads that wait for the end of their flight's first 4 s (see
-- removeSafe). Only seconds of running game count (a paused game keeps its arrows in the air). A squad that no
-- longer flees goes back to the 4 s rule of removeTick.
C.m82fn = C.m82fn or {}
-- (task 82t: THE SHORT FLIGHT) What the 4 s really guard (out/t82_projectile_static.txt): the game keeps every arrow
-- and thrown torch in one list (the actor PMaster, projArr), each with its thrower, a plain pointer to the man. "Remove
-- squad" destroys the men; a torch that lands after that reads its destroyed thrower and the game crashes (session
-- 20). Nothing else of a removed squad is read later. So the exact test replaces the blind wait for a FLEEING squad:
-- it can go at the host's word when (1) no record still in the air (hasHit false) has one of its men as the thrower
-- (compared by address, never read through; arrows counted too) and (2) every living man holds the flee task alone
-- (task type 39: the game's first flee step gives it and it has no target, so he can no longer shoot or throw; before
-- that step he still holds his old task). Returns the records in the air and the men not on the flee task; nil when
-- anything cannot be read (the rule of before then). Measured (pj82 runs): a volley of 36 archers is in the air for
-- 1.5 to 1.8 s. Switch: Coop.m82air = false.
C.m82fn.air = function(S, h)
  local ok, n, stray = pcall(function()
    local pm = S.m82pm
    if S.m82pmW ~= S.worlds or not valid(pm) then pm = FindFirstOf("PMaster"); S.m82pm = pm; S.m82pmW = S.worlds end
    if not valid(pm) then return nil end
    local arr = S.sc:GetSquad({ Value = h }).unitArr
    local men, stray = {}, 0
    for i = 1, #arr do
      local u = un(arr[i])
      if valid(u) then
        men[u:GetAddress()] = true
        if not u.dead then
          local T = u.Tasks
          if #T ~= 1 or tonumber(T[1].Type) ~= 39 then stray = stray + 1 end
        end
      end
    end
    local P = pm.projArr; local n = 0
    for i = 1, #P do
      local r = P[i]
      if not r.hasHit then
        local sh = r.shooter; local a = sh and sh:GetAddress()
        if a and men[a] then n = n + 1 end
      end
    end
    return n, stray
  end)
  if not ok or type(n) ~= "number" or type(stray) ~= "number" then return nil end
  return n, stray
end
-- (task 82t: THE COMPANY OF A SQUAD MADE FOR THE HOST) spawnCompleteUnit's fifth argument is the squad's company. This
-- copy passed 0 for every squad it made for the host: a rival's militia, raiders, and the squads of a company the
-- host hired all stood here as "mercenary company 0", and so did this player's own first hire (this copy's game
-- numbers its companies from 0). MEASURED (the 82t report, item 2): the player dismissed his own small company on a
-- friend and the game ended every squad of company 0 there, also the 108 men of another company the host had hired;
-- the mod passed each on and the host removed them all. Now the host names each new squad's company (N line, co=):
-- no company (under 0) is made here with the host's value, as the host's game has it (the game's own flee ends read
-- it); a hired company k of the host is made as company 1000 + k, a number this copy's game never gives its own
-- hires, with no company record here (as before: the record is made only by the game's own hire). The host's company
-- of each such squad is kept (S.m82co) for the dismissal below. Switch: Coop.m82co = false (0 for every squad).
C.m82fn.coHere = function(S, hh, w)
  if C.m82co == false then return 0 end
  local co = nil
  for i = 12, #w do local v = (w[i] or ""):match("^co=(%-?%d+)$"); if v then co = tonumber(v) end end
  if not co then return 0 end                       -- a host that names none: as before
  if co < 0 then return co end
  S.m82co = S.m82co or {}; S.m82co[hh] = co
  return 1000 + co
end
-- (task 82u: WHICH PRESS TOOK A SQUAD AWAY, MATCHED TO THE COMPANY AND NOT TO A TIME) 82t's watcher called a vanished
-- squad "dismissed with its company" when the send-home button was the later of the two presses within 30 s. So
-- "remove unit" on ONE squad of a company and then the send-home button for a militia unit dismissed the whole
-- company on the host. Now a vanished squad is a company's dismissal only when all three hold:
--   (1) it was a squad of a company this copy's GAME hired (its company number here is under 1000: the squads made
--       for a company of the host carry 1000 + k and their dismissal is dismissTick's alone, never the watcher's);
--   (2) the send-home button was pressed with a squad of THAT company in the lord's selection (disPress, called by
--       the army module's hook on the button; the selection is read at the press, or, when the game has already
--       emptied it, taken from this copy's last look, at most 0.3 s old); the press counts for 30 s, an upper bound;
--   (3) this copy's game no longer holds the company's record (the game's own dismissal ends the record; "remove
--       unit" leaves it). A record that cannot be read: not a dismissal.
-- Everything else is one squad's removal. The order of the presses no longer matters: a dismissal followed by
-- "remove unit" on a militia unit stays a dismissal. Switch: Coop.m82disCo = false (82t's rule).
C.m82fn.coNote = function(S, h)
  local okC, co = pcall(function() return tonumber(S.sc:GetSquad({ Value = h }).companyID) end)
  if okC and co and co >= 0 then S.m82coOf = S.m82coOf or {}; S.m82coOf[h] = co end
end
C.m82fn.selNote = function(S, clock)                -- the lord's selection at this look (the watcher, every 0.3 s)
  local t = {}
  pcall(function() local sel = S.p1.selectedSquads; for i = 1, #sel do local h = sel[i].Value; if h ~= 0 then t[#t + 1] = h end end end)
  S.m82sel = t
end
C.m82fn.disPress = function(S)
  local clock = os.clock()
  S.disbandT = clock
  if C.m82disCo == false then return end
  local t = {}
  pcall(function() local sel = S.p1.selectedSquads; for i = 1, #sel do local h = sel[i].Value; if h ~= 0 then t[#t + 1] = h end end end)
  if #t == 0 then t = S.m82sel or t end
  local n = 0
  for i = 1, #t do
    local h = t[i]
    local co = S.m82coOf and S.m82coOf[h]
    if not co and sqValid(h) then local okC, v = pcall(function() return tonumber(S.sc:GetSquad({ Value = h }).companyID) end); if okC then co = v end end
    if co and co >= 0 and co < 1000 then S.m82disCo = S.m82disCo or {}; S.m82disCo[co] = clock; n = n + 1 end
  end
  S.stats.disPress = (S.stats.disPress or 0) + 1
  if n > 0 then S.stats.disPressCo = (S.stats.disPressCo or 0) + 1 end
end
C.m82fn.byDis = function(S, h, clock)
  local co = S.m82coOf and S.m82coOf[h]
  if not co or co < 0 or co >= 1000 then return false end
  local t = S.m82disCo and S.m82disCo[co]
  if not t or clock - t >= 30.0 then return false end
  local okR, rec = pcall(function() local o = {}; return S.p1:GetMercenaryCompany(co, o) end)
  if not okR then return false end
  return not rec
end
-- (task 82t: THE DISMISSAL OF A COMPANY THE HOST HIRED, ON A FRIEND) MEASURED: the game's dismissal (the army panel's
-- send-home button on a mercenary squad) does nothing here for such a squad: this copy's game has no record of the
-- company and only says so. The army module notes the button's press (S.disbandT). 0.15 s after a press, every
-- selected squad of this player that the mod made for a hired company of the host and that still stands is passed
-- on to the host, once for each company ("O REMOVE", which the host now answers with the game's own dismissal of
-- the company); the squads go here at the host's word. Switch: Coop.m82dismiss = false.
C.m82fn.dismissTick = function(S, clock)
  if C.m82dismiss == false or not S.disbandT or S.disbandT == S.m82disT then return end
  if clock - S.disbandT < 0.15 then return end
  S.m82disT = S.disbandT
  if not S.m82co then return end
  local sel = S.p1.selectedSquads; local done = {}
  for i = 1, #sel do
    local h = sel[i].Value; local hh = h ~= 0 and S.l2h[h] or nil
    local co = hh and S.m82co[hh]
    if co and not done[co] and sqValid(h) then
      local okC, mine = pcall(function() return tonumber(S.sc:GetSquad({ Value = h }).companyID) end)
      if okC and mine == 1000 + co then
        done[co] = true; S.stats.dismissSent = (S.stats.dismissSent or 0) + 1
        send(string.format("O REMOVE %d D", hh))
        log("this player dismissed unit %d of the host's company %d (the game has no such company here): sent to the host", h, co)
      end
    end
  end
end
-- (task 82u) the exact test for ANY squad: the records still in the air whose thrower is one of its men (all, and the
-- torches alone), and its living men who hold the torch task in any place of their task list (51, torch a building:
-- out/u82_melee_static.txt; the shooting tasks 36 and 37 are not counted: an arrow is safe). nil when anything
-- cannot be read.
C.m82fn.airAny = function(S, h)
  local ok, n, thr, tn = pcall(function()
    local pm = S.m82pm
    if S.m82pmW ~= S.worlds or not valid(pm) then pm = FindFirstOf("PMaster"); S.m82pm = pm; S.m82pmW = S.worlds end
    if not valid(pm) then return nil end
    local arr = S.sc:GetSquad({ Value = h }).unitArr
    local men, thr = {}, 0
    for i = 1, #arr do
      local u = un(arr[i])
      if valid(u) then
        men[u:GetAddress()] = true
        if not u.dead then
          local T = u.Tasks; local hit = false
          for k = 1, #T do if tonumber(T[k].Type) == 51 then hit = true end end
          if hit then thr = thr + 1 end
        end
      end
    end
    local P = pm.projArr; local n, tn = 0, 0
    for i = 1, #P do
      local r = P[i]
      if not r.hasHit then
        local sh = r.shooter; local a = sh and sh:GetAddress()
        if a and men[a] then n = n + 1; local ty = tonumber(r.Type); if ty == nil then error("the record's type is not a number") end; if ty == 1 then tn = tn + 1 end end      -- r.Type: "type" is a method of the wrapper (it read as no number and a torch counted as an arrow: run rn82t1, the friend crashed); an unreadable type = no exact test
      end
    end
    return n, thr, tn
  end)
  if not ok or type(n) ~= "number" or type(thr) ~= "number" then return nil end
  return n, thr, tn
end
-- (task 82u) every tick on a friend: the squads that do not flee and wait for what they have in the air
C.m82fn.rmAirTick = function(S, clock)
  if C.m82airAll == false or not S.rmQ then return end
  for h, q in pairs(S.rmQ) do
    if q.airAll and not q.fledLeft then
      if not sqValid(h) then S.rmQ[h] = nil
      else
        local airN, thr, tn = C.m82fn.airAny(S, h)
        if tn == 0 and thr == 0 then
          S.sc:RequestRemoveSquad({ Value = h }); S.rmQ[h] = nil; S.rmDone = S.rmDone or {}; S.rmDone[h] = clock
          S.stats.removed = (S.stats.removed or 0) + 1; S.stats.removedAirWait = (S.stats.removedAirWait or 0) + 1
          log("squad %d removed (%s, after %.2f s: no torch of it is in the air any more; it waited for %d torches in the air, %d men on the torch task)", h, q.why, clock - q.t, q.airMax or 0, q.thrMax or 0)
        elseif tn then
          q.airMax = math.max(q.airMax or 0, tn); q.thrMax = math.max(q.thrMax or 0, thr)
        end
      end
    end
  end
end
C.m82fn.rmFledTick = function(S, clock)
  if C.m82rmFled == false then return end
  -- the start of each flight, noted every 0.1 s (calmNote looks every 0.5 s: the removal came up to 0.5 s later
  -- than the flight's 4 s); calmNote forgets it when the squad no longer flees
  local K = S.calm
  if K and K.world == S.worlds and clock - (S.fleeNoteT or -1e9) >= 0.1 then
    S.fleeNoteT = clock
    local part = nil
    for _, h in ipairs(allSquads()) do
      if not K.flee[h] and sqValid(h) then
        local okF, fleeing = pcall(function() return S.sc:GetSquad({ Value = h }).Control == FLEEING end)
        if okF and fleeing then
          if part == nil then part = 0; pcall(function() if not isPaused() and (tonumber(S.eng.gameSpeed) or 0) > 0.001 then part = math.max(0, math.min(clock - K.last, 1.0)) end end) end
          K.flee[h] = K.run + part
        end
      end
    end
  end
  local Q = S.rmQ
  if not Q then return end
  local runs = nil
  for h, q in pairs(Q) do
    if q.fledLeft then
      if not sqValid(h) then Q[h] = nil
      else
        local okF, fleeing = pcall(function() return S.sc:GetSquad({ Value = h }).Control == FLEEING end)
        if not okF or not fleeing then
          q.fledLeft = nil; log("squad %d no longer flees: removed by the 4 s rule", h)
        else
          if runs == nil then runs = false; pcall(function() runs = not isPaused() and (tonumber(S.eng.gameSpeed) or 0) > 0.001 end) end
          local dt = clock - q.fledT; q.fledT = clock
          if runs and dt > 0 then q.fledLeft = q.fledLeft - math.min(dt, 1.0) end
          -- (task 82t) the exact test, every tick: nothing of it in the air and every man on the flee task = it goes
          -- now. Something of it in the air: it waits for that also past the flight's 4 s (the 4 s after the word in
          -- removeTick stay the upper bound). Not readable: the 4 s of the flight, as before.
          local airN, stray = nil, nil
          if C.m82air ~= false then airN, stray = C.m82fn.air(S, h) end
          if airN == 0 and stray == 0 then
            S.sc:RequestRemoveSquad({ Value = h }); Q[h] = nil; S.rmDone = S.rmDone or {}; S.rmDone[h] = clock
            S.stats.removed = (S.stats.removed or 0) + 1; S.stats.removedAir = (S.stats.removedAir or 0) + 1
            log("squad %d removed (%s, after %.2f s: it flees, nothing of it is in the air%s)", h, q.why, clock - q.t,
              q.airMax and string.format("; it waited for %d in the air, %d men not yet on the flee task", q.airMax, q.strayMax or 0) or "")
          else
            if airN and (airN > (q.airMax or -1) or stray > (q.strayMax or -1)) then
              if not q.airMax then log("squad %d waits: %d of its arrows or torches in the air, %d men not yet on the flee task", h, airN, stray) end
              q.airMax = math.max(q.airMax or 0, airN); q.strayMax = math.max(q.strayMax or 0, stray)
            end
            if q.fledLeft <= 0 and not (airN and airN > 0) then
              S.sc:RequestRemoveSquad({ Value = h }); Q[h] = nil; S.rmDone = S.rmDone or {}; S.rmDone[h] = clock
              S.stats.removed = (S.stats.removed or 0) + 1; S.stats.removedFled = (S.stats.removedFled or 0) + 1
              log("squad %d removed (%s, after %.2f s: it has fled for 4 s)", h, q.why, clock - q.t)
            end
          end
        end
      end
    end
  end
end

-- this copy just changed squad h on the host's behalf: do not report that change back as a player order
local function touch(h) local S = C.s; S.known[h] = nil; S.mirT[h] = os.clock() end

-- Call up a militia unit the way the game's own rally button and click do, but on the helper lord, so the player's own
-- selection, building tool and panel are left alone: the helper selects the unit, picks the rally tool
-- (PawnCPP:setPlaceRallyingPoint, building type 53), its placement marker goes on the spot and it asks to "build"; the
-- game's build step then calls its rally routine for the selected units (which has no owner test, lane_u Q4) and leaves
-- the tool. The helper is one slot: while the town module has a placement in flight this waits (returns false).
--   status: the recipe was run on the player's lord (README session 20); on the helper: see README session 20
local function rallyLocal(h, x, y, z)
  local S = C.s
  if C.town and C.town.pend then return false end
  local p = helper()
  if not valid(p) or p.requestBuild then return false end
  local ok, e = pcall(function()
    p.selectedSquads = { { Value = h } }
    p:setPlaceRallyingPoint()
    p.bbox:K2_SetWorldLocationAndRotation({ X = x + 0.0, Y = y + 0.0, Z = (z or 0) + 0.0 }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, false, {}, true)
    p.requestBuild = true
  end)
  S.rallyT = S.rallyT or {}; S.rallyT[h] = os.clock(); S.helperRallyT = os.clock()
  S.stats.rallies = (S.stats.rallies or 0) + 1
  local okD, dd = pcall(function() return S.eng:getDaysTotal() end)          -- (task 82j) the day this copy stamps
  log("rally: unit %d called up at %.0f,%.0f%s (day %s here)", h, x, y, ok and "" or (" FAILED " .. tostring(e)), okD and tostring(dd) or "?")
  return ok
end
C.rallyLocal = rallyLocal
-- (lane 82, int8: THE MILITIA CALL-UP IN ONE STEP) several units of one lord called up in ONE helper request, so the
-- game fills them in one frame. Baseline (lanes/lane_s21_82 mb82): the host's AI raises a lord's units together (A2's
-- militia and retinue 0 -> 23 men in one frame), the friend raised them one per request, half a second apart (the
-- helper is one slot until the game's build step takes its request): the friend showed 18 (one unit), a count the
-- host never had. The game spreads one request's units around its spot (l82int7: the host's spots 82450, 83550, 84650
-- around 83550), so the spot is the centre of the host's spots.
local function rallyMany(list, x, y, z)
  local S = C.s
  if #list == 0 then return false end
  if not rallyLocal(list[1], x, y, z) then return false end
  local sel = {}; for _, h in ipairs(list) do sel[#sel + 1] = { Value = h } end
  local ok = pcall(function() S.hp.selectedSquads = sel end)
  for i = 2, #list do S.rallyT[list[i]] = os.clock() end
  if #list > 1 then log("rally: units %s called up together (one request) at %.0f,%.0f%s", table.concat(list, ","), x, y, ok and "" or " (the selection could not be widened)") end
  return ok
end
-- (lane 82, task 82g item 3) THE HOST CALLS UP A FRIEND'S UNITS OF ONE ORDER TOGETHER. A friend's player who calls up
-- several of his units at once (one selection, one rally spot) has them called up by his game in one request, in one
-- frame; his copy sends one O RALLY a unit, and the host called them up one by one (the helper is one slot: the second
-- waited for the next look), so its region dealt its recruits again between the two and the second unit took other
-- lists (cln82a part 7, the player's re-call made on the friend 5.5 s after his send-home: the second unit 11 men on the
-- host against his 6, for 15.4 s, until the next send-home). The orders of one pass of the host's inbox are kept and
-- called up here in one request a spot (rallyMany, the mirror's own; the spot the centre of their spots, units more
-- than 30 m apart in requests of their own); with the helper busy each waits in the old queue. Test switch (host):
-- Coop.m82hostBatch = false (one by one, as before).
C.m82fn = C.m82fn or {}             -- (task 82f) lane 82's new steps as fields: the main chunk is at Lua's 200 locals
-- (lane 82, task 82m) A RETINUE UNDER 5 MEN IS CALLED UP ONLY TOGETHER WITH A UNIT OF 5. The game's rally routine
-- (RallySquads 4d79b40, read in test copy 4's game file) marks "rallying" only a selected unit at home with 5 equipped
-- men (its first loop, 4d79ba7 to 4d79bbb), but when one unit of the selection passed that test its second loop
-- (4d79f84 on) rallies the equipped men of EVERY selected unit, with no test of the unit (4d7a0cc to 4d7a0fb, each man
-- "being rallied" at 4d7a7ed). So the player's retinue of 3 goes up in one click with his militia (its status stays 0
-- until its last man joined, then 2: the kit path's ready test) and is refused when selected alone (ret82a, ret82b:
-- the plain game and a modded host alone, the same). A friend's copy must give its game the same request:
--   the host tells which retinue at home has men being rallied (retHint: "RC <squad> 1", repeated while it lasts, "RC
--   <squad> 0" after), in the pass that sends its lord's call-up; a friend adds that retinue to the lord's units it
--   calls up in that tick (milFlush), one request, as the host's game had it.
-- retHas: this copy's retinue h is at home with a man in it or a man of it being rallied (the game's own flag).
C.m82fn.retHas = function(S, h)
  local ok, r = pcall(function()
    local s = S.sc:GetSquad({ Value = h })
    if (tonumber(s.rallyingStatus) or 0) ~= 0 then return false end
    if (tonumber(S.sc:GetUnitCount({ Value = h })) or 0) > 0 then return true end
    local arr = s.equippedRecruits; local n = #arr
    for i = 1, n do local u = un(arr[i]); if valid(u) and u.isBeingRallied then return true end end
    return false
  end)
  return ok and r == true
end
-- the host, every pass before its squad lines. Every lord's retinue. Test switch (host): Coop.m82retHint = false.
C.m82fn.retHint = function(S, clock)
  -- (task 82n) every tick, no pace of its own: its 0.05 s ran out of step with the squad look's (hostSnapStep), so a
  -- look could send the militia's call-up one tick BEFORE the hint (jn82n0 s1Hx1: the hint at .250, a friend called
  -- the militia up without the retinue at .340 and the retinue stayed home there for the whole call-up)
  if C.m82retHint == false then return end
  for h, K in pairs(S.sq) do
    if K.st and K.st.ret and not K.st.mil and sqValid(h) then
      if C.m82fn.retHas(S, h) then
        K.rcHot = clock
        if not K.rc or clock - (K.rcT or 0) >= 0.25 then
          if not K.rc then S.stats.retHint = (S.stats.retHint or 0) + 1; log("rally: retinue %d is at home with men being called up (a call-up of under 5 men, with its lord's other units): told (RC)", h) end
          K.rc = true; K.rcT = clock; send("RC " .. h .. " 1")
        end
      elseif K.rc then K.rc = nil; send("RC " .. h .. " 0") end
    end
  end
end
-- a friend, at its own call-up of his militia made here without OWNHOLD (the watcher's O RALLY): his retinue at home
-- with men being rallied by the same click goes to the host with it, the same spot (the host calls them up together)
C.m82fn.retWith = function(S, x, y, z, clock)
  if C.m82ownRet == false then return end
  S.retWithT = S.retWithT or {}
  for h in pairs(S.mine) do
    if sqValid(h) and not (S.retWithT[h] and clock - S.retWithT[h] < 5.0) then
      local okS, st = pcall(sqState, h)
      if okS and st and st.ret and not st.mil and st.rs == 0 and C.m82fn.retHas(S, h) then
        S.retWithT[h] = clock
        send(string.format("O RALLY %d %.0f %.0f %.0f", toHost(h), x, y, z or 0))
        S.stats.retWith = (S.stats.retWith or 0) + 1
        log("this player's call-up made here took his retinue %d with it: sent to the host with his militia's (O RALLY)", h)
      end
    end
  end
end
-- a friend, in milFlush before its groups: every retinue the host hints (fresh: the host repeats it 4 times a second)
-- that is at home here waits in the call-up queue as a hinted entry; it is called up only in a request with another
-- unit of its lord (a retinue under 5 alone is refused by the game). Left alone for 2 s it is logged and counted once
-- a hint (stats.retAlone): a fault to report, never a silent retry.
C.m82fn.retQueue = function(S, clock)
  local RC = S.retCall
  if not RC or C.m82retHint == false then return end
  for h, R in pairs(RC) do
    if clock - R.t > 1.0 or not sqValid(h) then RC[h] = nil
    else
      local okS, st = pcall(sqState, h)
      local H = S.host[h]
      local called = S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < 3.0
      -- not while its men are already being called up here (the request went, or the player's own click acted here)
      local has = C.m82fn.retHas(S, h)
      -- (task 82n) why a hinted retinue is not queued, once a hint (jn82n1 s1Hx1: it stayed home with the hint told)
      if not R.said then
        R.said = true
        log("rally: the host's hint for retinue %d: here status %s, men here or being called %s, host line %s, called here %.1f s ago: %s", h, okS and st and tostring(st.rs) or "?", tostring(has),
          H and (tostring(H.rs) .. "/" .. tostring(H.n)) or "none", (S.rallyT and S.rallyT[h]) and (clock - S.rallyT[h]) or -1,
          (okS and st and st.ret and st.rs == 0 and H and not has and not called) and "queued" or "NOT queued")
      end
      if okS and st and st.ret and st.rs == 0 and H and not has then
        if not called then
          S.callQ = S.callQ or {}
          local q = S.callQ[h]; if not q then q = { t = clock, hint = true }; S.callQ[h] = q end
          if q.hint then q.H = H end
        end
        if not R.alone and clock - R.t0 > 2.0 then
          R.alone = true; S.stats.retAlone = (S.stats.retAlone or 0) + 1
          log("rally: FAULT: retinue %d is being called up on the host (under 5 men, with its lord's units) and stayed at home here for %.1f s: no unit of its lord was called up here in the same tick", h, clock - R.t0)
        end
      end
    end
  end
end
C.m82fn.rallyMany = rallyMany
C.m82fn.hostRallyFlush = function(S)
  local B = S.rallyBatch
  if not B or #B == 0 then return end
  local groups = {}
  for _, q in ipairs(B) do
    local g
    for _, G in ipairs(groups) do if math.abs(G.x0 - q.x) <= 3000 and math.abs(G.y0 - q.y) <= 3000 then g = G; break end end
    if not g then g = { x0 = q.x, y0 = q.y, list = {}, sx = 0, sy = 0, z = q.z }; groups[#groups + 1] = g end
    g.list[#g.list + 1] = q.h; g.sx = g.sx + q.x; g.sy = g.sy + q.y
  end
  for _, g in ipairs(groups) do
    local x, y = g.sx / #g.list, g.sy / #g.list
    if not rallyMany(g.list, x, y, g.z) then
      S.rallyQ = S.rallyQ or {}
      for _, h in ipairs(g.list) do S.rallyQ[h] = { x = x, y = y, z = g.z, t = os.clock() } end
    elseif #g.list > 1 then S.stats.hostRallyMany = (S.stats.hostRallyMany or 0) + 1 end
  end
end
-- A called-up militia unit of another lord here gets the host's head count (see the mirror): the last men (by id) leave
-- the unit alive, or free recruits of the lord's nearest region join it. Returns the head count afterwards.
function C.milFollow(h, st, H)
  local S = C.s; local sc = S.sc; local moved, why = 0, ""
  local who = {}      -- (lane 52, round 3) the men moved, by mark, in the log line
  if st.n > H.n then
    local list = aliveList(h)
    for i = #list, H.n + 1, -1 do if valid(list[i].u) and pcall(function() list[i].u:removeFromSquad() end) then moved = moved - 1; who[#who + 1] = tostring(list[i].tok) end end
  else
    local okR, recruits = pcall(function() return sc:GetSquad({ Value = h }).ownerPawn:getClosestOwnedRegion():getAllAvailableRecruits(false) end)
    local n = (okR and recruits) and #recruits or 0
    if n == 0 then why = " (no free recruit in the lord's region)" end
    local want = H.n - st.n
    for i = 1, n do
      if moved >= want then break end
      local u = un(recruits[i])
      if valid(u) and pcall(function() u:turnToSoldierJoinSquad({ Value = h }) end) then moved = moved + 1; who[#who + 1] = tostring(soldierTok(u)) end
    end
  end
  local after = sc:GetUnitCount({ Value = h })
  S.stats.milFollow = (S.stats.milFollow or 0) + 1
  if S.stats.milFollow <= 20 then log("militia unit %d of another lord: %d men here, %d on the host: %+d moved (%s), now %d%s", h, st.n, H.n, moved, table.concat(who, ","), after, why) end
  return after
end
-- what the army module (coop_x_army.lua) may use of the order code above
C.armyApi = { sqValid = sqValid, sqState = sqState, unitsOf = unitsOf, aliveList = aliveList, allSquads = allSquads, issuer = issuer, commit = commit,
              doMove = doMove, moveOrder = moveOrder, attackOrder = attackOrder, touch = touch, hostKill = hostKill, commitLine = commitLine }

-- (lane 38) a trace of what the mirror does, for the test sampler (lanes/lane_s21_38/probes/samp38.lua): kept only
-- while S.m38tr is a table (the sampler sets it); M.br is the mirror's last branch for the squad
local function mtr(h, what) local t = C.s.m38tr; if t and #t < 400 then t[#t + 1] = tostring(toHost(h)) .. ":" .. what end end

-- ---------------------------------------------------------------- (lane 38) the squad's place on a friend's copy
-- lanes/lane_s21_38/report.txt. Each copy walks its own squads; the host's order reaches a friend about 0.1 to 0.3 s
-- late, each copy's game ends a sprint by its own men's stamina, and each copy finds its own path. Measured (the lead's
-- camp fight; lane 38 sitting s1): a friend's squad 2 to 6 m behind the host's all the way on a march at speed 4, 37 m
-- ahead for 40 s when the host's sprint ended 4 s before the friend's, 29 m to the side on another path around the town.
-- So on a friend, while both squads march:
--   pace   every man's own walking speed (SMUnit.Speed; measured: realSpeed follows it at once, sprint doubles it, it
--          stays) is set to 0.8 to 1.25 times his own so that the squad closes on the place the host's squad has NOW
--          (its last place plus its motion times the line's age): no order, so no stop and no turn on screen.
--   sprint the host's sprint state is followed for every squad (also the player's); a sprint this copy's game ends by
--          itself is not sent to the host as the player's order (coop.lua scanOrders).
--   path   a squad that walks more than 8 m beside the host's track for 2 s is sent to the host's place first (a via),
--          then on to its target: from there its path is the host's.
--   stand  a squad more than 4 m from the host's standing squad (1.5 s within 1 m) is sent to the host's place (at
--          most 3 times to one place); a host squad standing far from an unchanged target (its target fled) counts by
--          its place; a squad with a target follows the host's standing place and does not chase a routing target.
--   also   pace while both rout; an attack the mirror gave counts as the same aim for 8 s; men walk when the host's
--          walk (a rival's muster); the next order goes at once when the host's squad leaves a fight; a target this
--          copy's game changes after its target fled is not sent to the host as the player's order.
-- C.m38off = true switches all of it off (a test's "before").
local PACE_MIN, PACE_MAX, PACE_T = 0.8, 1.25, 2.5     -- pace limits; seconds to close a gap
-- M.paceB: per man (by address) his own Speed and the man himself, so that every man this mirror ever paced gets his
-- own Speed back, also one who left the squad meanwhile (sent home, removeFromSquad)
local function paceSet(S, h, M, f)
  M.paceB = M.paceB or {}
  local okS, s = pcall(function() return S.sc:GetSquad({ Value = h }) end); if not okS then return end
  local arr = s.unitArr; local n = #arr; local seen = {}
  for i = 1, n do
    local u = un(arr[i])
    if valid(u) then
      local k = u:GetAddress(); seen[k] = true
      local e = M.paceB[k]
      if not e then local b = tonumber(u.Speed) or 0; if b > 0 then e = { b = b, u = u }; M.paceB[k] = e end end
      if e then
        u.Speed = e.b * f
        -- the walking animation plays at its own rate whatever Speed says (p2: animSpeedFac 1.0 at 0.8x, 1.0x and
        -- 1.25x; 1.98 at a sprint): the men's feet would slide by the factor. Their animation rate follows it.
        -- (rate = ground speed / his own walking speed: s10 showed the first form, 2.0 whenever sprintMode was set,
        -- playing a sprint's legs on men that walked)
        pcall(function() local rs = tonumber(u.realSpeed) or 0; if rs > 0.5 then local mult = math.max(0.5, math.min(2.5, rs / (e.b * (M.paceF or 1.0)))); u.animSpeedFac = mult * f end end)
      end
    end
  end
  -- a man paced before who is no longer in the squad (sent home, taken out by name) gets his own speed back now
  -- (s11: 11 men kept 16.04 against their 15.625)
  for k, e in pairs(M.paceB) do if not seen[k] then if valid(e.u) then pcall(function() e.u.Speed = e.b end) end; M.paceB[k] = nil end end
  M.paceF = f; M.paceT = os.clock()
end
local function paceOff(S, h, M)
  if M.paceF and M.paceB then
    for k, e in pairs(M.paceB) do if valid(e.u) then pcall(function() e.u.Speed = e.b end) else M.paceB[k] = nil end end
  end
  M.paceF = nil
end
local function segDist(px, py, ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay; local l2 = dx * dx + dy * dy
  local u = l2 > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / l2)) or 0
  return math.sqrt((px - ax - u * dx) ^ 2 + (py - ay - u * dy) ^ 2)
end
-- the host squad's motion and track, kept per squad from the host's lines (positions in cm, time in wall seconds)
local function hostMotion(M, H)
  local tw = H.wall or now()
  if M.hT and tw > M.hT + 0.02 then
    local dt = tw - M.hT; local vx, vy = (H.cx - M.hx) / dt, (H.cy - M.hy) / dt
    if dt > 2.0 then M.vx, M.vy = 0, 0
    else local a = math.min(1, dt / 0.6); M.vx = (M.vx or vx) + (vx - (M.vx or vx)) * a; M.vy = (M.vy or vy) + (vy - (M.vy or vy)) * a end
  end
  if not M.hT or tw > M.hT + 0.02 then M.hx, M.hy, M.hT = H.cx, H.cy, tw end
  M.trk = M.trk or {}
  local last = M.trk[#M.trk]
  if not last or tw - last.t >= 0.5 then M.trk[#M.trk + 1] = { x = H.cx, y = H.cy, t = tw }; if #M.trk > 14 then table.remove(M.trk, 1) end end
  return tw
end
-- (round 2) the host's squad has stood still: within 1 m over the last 1.5 s of the HOST's own clock (its lines'
-- wall times). s10: under load the host's lines came seconds apart, a motion of 0 was read from the gap, and a
-- marching friend's squad was stopped as if the host's stood ("stale", "place": 58 m behind).
local function hostStill(M, H)
  local t = M.trk; if not t or #t < 2 then return false end
  local now_ = t[#t]; local ok = false
  for i = #t - 1, 1, -1 do
    local q = t[i]
    if math.abs(q.x - now_.x) > 100 or math.abs(q.y - now_.y) > 100 then return false end
    if now_.t - q.t >= 1.5 then ok = true; break end
  end
  return ok and (H.cx - now_.x) ^ 2 + (H.cy - now_.y) ^ 2 < 10000
end
local function trackDist(M, x, y)
  local t = M.trk; if not t or #t < 2 then return 0 end
  local best = 1e12
  for i = 2, #t do best = math.min(best, segDist(x, y, t[i - 1].x, t[i - 1].y, t[i].x, t[i].y)) end
  return best
end
-- pace and path for one squad; returns true while a via move runs. flee = both squads rout (the game's own rout on
-- both copies): pace only, never a via (a move would end the rout here)
local function place38(S, h, M, H, st, clock, flee)
  -- (lane 43) a squad whose men lane 43's table holds (coop_x_men.lua) gets no corrective orders: its men already have
  -- the host's places, and an order would let them go (round 1: 7 000 releases a sitting)
  local MH = C.men and C.men.holds and C.men.holds(h)
  local tw = hostMotion(M, H)
  local lag = (H.wall and C.men and C.men.lineLag) and C.men.lineLag(H.wall, 1.0) or math.max(0, math.min(1.0, now() - tw))   -- (lane 73) the line's age by the HOST's clock (coop_x_men.lua)
  local vx, vy = M.vx or 0, M.vy or 0; local v = math.sqrt(vx * vx + vy * vy)
  local px, py = H.cx + vx * lag, H.cy + vy * lag                      -- where the host's squad is now
  -- the same aim: the same target squad (an attack this mirror gave counts for 8 s: the game sets the target squad
  -- only at contact, lane 34), or the same target place
  local sameAim = flee or (H.tgt ~= 0 and (st.tgt == H.tgt or (M.atkH == H.tgt and clock - (M.atkT or -100) < 8.0)))
                  or (H.tgt == 0 and st.tgt == 0 and not far(st.tx, st.ty, H.tx, H.ty, 500))
  local marching = (flee or (H.ctl == 0 and st.ctl == 0 and not H.eng and not st.eng)) and v > 60
  local via = false
  if M.via then
    if flee or H.tgt ~= 0 or not far(st.cx, st.cy, M.via.x, M.via.y, 500) or clock - M.via.t > 8.0 or not marching then M.via = nil; M.key = nil; M.t = 0; mtr(h, "viaend")
    else via = true end
  -- no via for another lord's militia or retinue: while it musters its centre is the mean of men walking in from
  -- their houses, and a move order there is an order into the call-up (s4, s8: via30, via51 on A2's militia)
  -- (round 2) and never while the host's squad marches on a target squad: a via is a move order, which ends the attack
  -- (with lane 37's native attack the target squad is set at once, and a via then left the friend's militia walking to
  -- an old place for 8 s, 93 m behind: the lead's leadcamp3, trace via10 at 13 s and 35 s). On an attack the pace alone
  -- closes the gap; the game's own attack path is the same on both copies.
  -- (round 3) nor in the last 20 m before the host's squad's target: there the formation wheels into its line and a
  -- via aimed ahead on that motion overshoots (s22m: the company sent 30 m past the host's at its arrival)
  elseif marching and sameAim and not flee and H.tgt == 0 and clock - (M.viaT or -100) > 8.0 and not M.muster and not MH
         and (H.tx == 0 or math.sqrt((H.cx - H.tx) ^ 2 + (H.cy - H.ty) ^ 2) > 2000) then
    local off = trackDist(M, st.cx, st.cy)
    if off > 800 then M.offT = M.offT or clock else M.offT = nil end
    -- (round 2) the 2 s are game time at speed 4: at speed 8 a squad on another path is 22 m off after 2 s of wall
    -- time (s15, through the town), so the wait is 8 s of game time; and the via aims 1 s ahead on the host's motion
    -- (a via to where the host's squad is now left the friend's 26 m behind once it had stopped and turned)
    local gsp = math.max(1.0, tonumber(S.hostSpeed) or 4.0)
    if M.offT and clock - M.offT >= 8.0 / gsp then
      local ax, ay = px + vx * 1.0, py + vy * 1.0
      M.offT = nil; M.viaT = clock; M.via = { x = ax, y = ay, t = clock }; via = true; paceOff(S, h, M)
      touch(h); moveOrder(h, { X = ax, Y = ay, Z = H.tz }); S.stats.via = (S.stats.via or 0) + 1; mtr(h, string.format("via%.0f", off / 100))
    end
  else M.offT = nil end
  if (M.muster or M.musN) and not flee then
    -- (lane 52, round 3) or its men follow the host's men at the native rule's pace (M.musN)
    -- another lord's militia or retinue at its muster (its men spread over 30 m on the host): their speed follows the
    -- host's men's speed (in mirror()), not this pace
  elseif marching and sameAim and not via then
    local a = ((st.cx - px) * vx + (st.cy - py) * vy) / v                -- + = this copy's squad is ahead
    local f = math.max(PACE_MIN, math.min(PACE_MAX, 1.0 - a / (v * PACE_T)))
    -- (round 2) written again every 0.25 s: the animation rate follows the men's ground speed as it changes (s13: 86.8 %
    -- of the friend's moving samples within 10 % of it, the host's 99.3 %, at a write once a second)
    if not M.paceF or math.abs(f - M.paceF) >= 0.03 or clock - (M.paceT or 0) > 0.25 then
      if not M.paceF then mtr(h, string.format("pace%.2f", f)) end
      paceSet(S, h, M, f); S.stats.paceSets = (S.stats.paceSets or 0) + 1
    end
  elseif not via then paceOff(S, h, M) end
  return via
end

-- (round 2) send squad h to stand at the host's place: a line through the place, along the host's facing (the
-- men's dir points from A to B: p2), as long as the host's line; a squad whose last send to this same place left it
-- off by some metres aims that much further (its centre lands behind its line). Plain move when the facing is not known.
local function lineAt(h, x, y, z, face, len)
  local s = C.s.sc:GetSquad({ Value = h })
  -- (lane 70) the game forms a one-squad line 2.4 m shorter than the line given (coop_x_army.lua, SHAPE): the host's
  -- men's extent (len) is given 2.4 m longer, else this copy fitted two files fewer than the host's
  local r = math.rad(face); local ux, uy = math.cos(r), math.sin(r); local half = math.max(150.0, ((len or 0) + 240.0) / 2)
  local a = { X = x - ux * half, Y = y - uy * half, Z = z }; local b = { X = x + ux * half, Y = y + uy * half, Z = z }
  -- and the host's own line of this squad when its shape stands there (C.formLine), as in doMove
  if C.formLine then local ok, a2, b2 = pcall(C.formLine, h, x, y); if ok and a2 then a, b = a2, b2 end end
  issuer(s):formALineArmy({ { Value = h } }, { A = a, B = b }, FName("None"), { A = a, B = b }); commitLine(h)
  if C.formed then pcall(C.formed, h, a, b, "place") end
end
local function sendPlace(S, h, M, H, st, key, clock, what)
  if M.placeNKey == key and M.sendT and clock - M.sendT < 6.0 then return end    -- let the last send settle first
  M.sendT = clock
  local ax, ay = H.cx, H.cy
  if M.placeNKey == key and M.lastSend and st.ctl == 0 then
    local ex, ey = M.lastSend.x - st.cx, M.lastSend.y - st.cy; local el = math.sqrt(ex * ex + ey * ey)
    if el > 600 then ex, ey = ex * 600 / el, ey * 600 / el end
    ax, ay = H.cx + ex, H.cy + ey
  end
  if M.placeNKey ~= key then M.placeNKey = key; M.placeN = 0 end
  M.placeN = M.placeN + 1; M.lastSend = { x = ax, y = ay }; M.t = clock; touch(h)
  if M.face and (M.len or 0) >= 300 and C.s.sc:GetUnitCount({ Value = h }) > 0 then
    local s = C.s.sc:GetSquad({ Value = h }); local face, len = M.face, M.len
    if s.isEngaged or s.targetSquad.Value ~= 0 then
      C.s.sc:SetSkillActive({ Value = h }, HALT, true, true); haltAt[h] = os.clock()
      later(0.08, function() if sqValid(h) and C.s.sc:GetUnitCount({ Value = h }) > 0 then lineAt(h, ax, ay, H.tz, face, len) end end)
    else lineAt(h, ax, ay, H.tz, face, len) end
  else moveOrder(h, { X = ax, Y = ay, Z = H.tz }) end
  mtr(h, what)
end
-- this copy's mean facing of squad h's men (degrees) or nil
local function faceOf(h)
  local ok, f = pcall(function()
    local arr = C.s.sc:GetSquad({ Value = h }).unitArr; local fx, fy = 0, 0
    for i = 1, #arr do local u = un(arr[i]); if valid(u) then local d = u.dir; fx = fx + d.X; fy = fy + d.Y end end
    if fx * fx + fy * fy <= 0.01 then return nil end
    return math.deg(math.atan(fy, fx)) % 360
  end)
  return ok and f or nil
end
local function angDiff(a, b) local d = math.abs(a - b) % 360; return math.min(d, 360 - d) end

-- (lane 82, task 82e) A FRIEND'S MILITIA LISTS ARE THE HOST'S. A militia unit's assigned and equipped recruits
-- (Squad.assignedRecruits, equippedRecruits) give the army card its count ("<men>/<equipped>" up, "<equipped>/<size>"
-- at home) and its word at home, and the game calls up the equipped men. They come from the region's own deal
-- (Region::redistributeMilitiaRecruits; read in the game file, design_m82_lists.txt): it keeps every eligible man in
-- the unit his assignedSquadID names, in the order of the region's residents, and deals the kit by that order. A
-- friend's names step takes men out with removeFromSquad, which clears that man's unit and kit, and its own send-home
-- deals before the host's kit is back in its houses: after one call-up its lists held other men (rst82b: the card
-- 6/0 against 6/6 while up, 0/36 against 7/36 at home, up to 47 s; rst82e: unit 618's six equipped men other than the
-- host's at every call-up, so its rally called them, the names step swapped all six for the host's, who walked in from
-- their homes up to 78 m behind). The host sends each militia unit's lists by mark (ML lines); when this copy's lists
-- of a unit at home differ, every man of the region is given the host's unit (assignedSquadID; men here that the
-- host's units at home do not hold get none) and the region deals again with the game's own call; tried again a
-- second later while they still differ (the host's kit may not be back in this copy's houses yet), at most 8 times for
-- one set of the host's lists. lst82a: two men given, one deal: both units' lists the host's, in the host's order.
-- Every lord's militia (a rival's man missing here cannot be given: counted). Test switch (friend): Coop.m82lists = false.
local function marksOf(arr) local t = {}; for i = 1, #arr do local u = un(arr[i]); if valid(u) then t[#t + 1] = soldierTok(u) end end; return t end
local function sameSeq(a, b) if #a ~= #b then return false end; for i = 1, #a do if a[i] ~= b[i] then return false end end; return true end
-- this copy's militia units for which the host's lists came, grouped by their origin region
local function regionLists(S)
  local regions = {}
  for h, L in pairs(S.hostLists or {}) do
    if sqValid(h) then
      local okS, st, s = pcall(sqState, h)
      if okS and st and st.mil and s then
        local okR, r, ra = pcall(function() local r = s.originRegion; return r, r:GetAddress() end)
        if okR and valid(r) and ra then
          local G = regions[ra]; if not G then G = { r = r, ra = ra, units = {} }; regions[ra] = G end
          G.units[#G.units + 1] = { h = h, st = st, s = s, L = L }
        end
      end
    end
  end
  return regions
end
-- a unit at home here against the host's last lists of it at home: equal, this copy's assigned and equipped marks
local function homeEqual(U)
  local H = U.L.home; if not H then return true end
  local okL, a, e = pcall(function() return marksOf(U.s.assignedRecruits), marksOf(U.s.equippedRecruits) end)
  if not okL then return true end
  return sameSeq(a, H.a) and sameSeq(e, H.e), a, e
end
-- every man of region G given the host's unit, then the region's own deal; the units at home read again
local function dealAsHost(S, G, why)
  local want, homeSet = {}, {}
  for _, U in ipairs(G.units) do
    if U.st.rs == 0 and U.L.home then homeSet[U.h] = true; for _, m in ipairs(U.L.home.a) do want[m] = U.h end
    elseif U.L.rs ~= 0 then for _, m in ipairs(U.L.a) do want[m] = U.h end end
  end
  local given, missing, seen = 0, 0, {}
  pcall(function()
    local arr = G.r.residents
    for i = 1, #arr do
      local u = un(arr[i])
      if valid(u) then
        local tk = soldierTok(u)
        if tk ~= "-" then
          seen[tk] = true
          local okC, cur = pcall(function() return u.assignedSquadID.Value end)
          if okC and cur then
            local target = want[tk]
            if target == nil and homeSet[cur] then target = 0 end         -- here in a unit at home, in none of the host's
            if target ~= nil and target ~= cur and (target == 0 or homeSet[target]) and (cur == 0 or homeSet[cur] or not sqValid(cur)) then
              if pcall(function() u.assignedSquadID.Value = target end) then given = given + 1 end
            end
          end
        end
      end
    end
  end)
  local miss = {}
  for m in pairs(want) do if not seen[m] then missing = missing + 1; if #miss < 6 then miss[#miss + 1] = m end end end
  table.sort(miss)
  local okD = pcall(function() G.r:redistributeMilitiaRecruits() end)
  S.stats.lsDeal = (S.stats.lsDeal or 0) + 1
  local allEq, sameCounts, res, mine = true, true, {}, {}
  for _, U in ipairs(G.units) do
    if homeSet[U.h] then
      local okS, st, s = pcall(sqState, U.h)
      if okS and s then U.s = s end
      local eq, a, e = homeEqual(U)
      if not eq then allEq = false end
      if not (a and e and #a == #U.L.home.a and #e == #U.L.home.e) then sameCounts = false end
      res[#res + 1] = string.format("%d as %d/%d eq %d/%d%s", U.h, a and #a or -1, #U.L.home.a, e and #e or -1, #U.L.home.e, eq and "" or " differs")
      if U.L.rs == 0 then mine[#mine + 1] = U.h .. "=" .. (a and table.concat(a, ",") or "?") .. "|" .. (e and table.concat(e, ",") or "?") end   -- as listTick keys them
    end
  end
  table.sort(mine); G.mineKey = table.concat(mine, ";")          -- this copy's lists after the deal (listTick: a later change of them re-arms)
  if allEq then S.stats.lsEqual = (S.stats.lsEqual or 0) + 1 else S.stats.lsDiffer = (S.stats.lsDiffer or 0) + 1 end
  local tag = "?"; pcall(function() tag = G.r.regionUniqueTag:ToString() end)
  log("lists: region %s dealt again (%s) with the host's units: %d men given their unit, %d named not here%s, the deal %s: %s (%s)", tag, why, given, missing,
    missing > 0 and (" (" .. table.concat(miss, ",") .. ")") or "", okD and "called" or "FAILED", allEq and "the host's lists" or "still other", table.concat(res, ", "))
  -- the host's lists name men this copy has not got (a new family's members can bear other names here: the people
  -- module makes them by their family's place): with the counts the host's, no further deal can do better
  return allEq, (not allEq) and missing > 0 and sameCounts
end
-- every 0.25 s: a region whose units at home (here and on the host, the host's lists settled 0.3 s, this copy's unit
-- home 0.3 s) hold other men than the host's lists is dealt again: the first four tries 0.5 s apart (the host's kit may
-- not be back in this copy's houses yet at the first), then once a second, 8 for one set of the host's lists. A region
-- left after 8 (or because the men it misses are not here) is tried again when the host's lists change or this copy's
-- own lists change since. Hands off for 3 s after the lord's number of units changed here (the player's own new or
-- removed unit: the host's lists of it come after the host took it).
local function listTick(S, clock)
  if C.m82lists == false or not S.hostLists then return end
  if clock - (S.lsLook or 0) < 0.25 then return end
  S.lsLook = clock
  S.lsReg = S.lsReg or {}; S.lsHome = S.lsHome or {}
  for ra, G in pairs(regionLists(S)) do
    local R = S.lsReg[ra]; if not R then R = { tries = 0, t = -1e9, chT = -1e9 }; S.lsReg[ra] = R end
    local okN, nSq = pcall(function() return #G.r.ownerPawn.commandedSquads end)
    if okN and nSq then if R.nSq and R.nSq ~= nSq then R.chT = clock end; R.nSq = nSq end
    local keys, mine, settled, differ = {}, {}, clock - R.chT >= 3.0, 0
    for _, U in ipairs(G.units) do
      if U.st.rs == 0 then S.lsHome[U.h] = S.lsHome[U.h] or clock else S.lsHome[U.h] = nil end
      if U.st.rs == 0 and U.L.rs == 0 and U.L.home then
        keys[#keys + 1] = U.h .. "=" .. U.L.home.key
        if clock - U.L.t < 0.3 or clock - S.lsHome[U.h] < 0.3 then settled = false end
        local eq, a, e = homeEqual(U)
        if not eq then differ = differ + 1 end
        mine[#mine + 1] = U.h .. "=" .. (a and table.concat(a, ",") or "?") .. "|" .. (e and table.concat(e, ",") or "?")
      end
    end
    table.sort(keys); local hk = table.concat(keys, "|")
    table.sort(mine); local mk = table.concat(mine, ";")
    if hk ~= R.key then R.key = hk; R.tries = 0; R.said = nil
    elseif R.said and R.mineKey and mk ~= R.mineKey then R.tries = 0; R.said = nil; S.stats.lsRearm = (S.stats.lsRearm or 0) + 1 end   -- this copy's own lists moved since
    local gap = R.tries < 4 and 0.5 or 1.0
    if differ > 0 and settled and clock - R.t >= gap then
      if R.tries < 8 then
        R.t = clock; R.tries = R.tries + 1
        local _, unmatched = dealAsHost(S, G, "lists at home differ, try " .. R.tries)
        R.mineKey = G.mineKey
        if unmatched then R.tries = 8; R.said = true; S.stats.lsUnmatched = (S.stats.lsUnmatched or 0) + 1
          log("lists: the counts are the host's; the men left differ only by men named on the host and not here: left until the host's lists or this copy's change") end
      elseif not R.said then R.said = true; S.stats.lsGaveUp = (S.stats.lsGaveUp or 0) + 1; log("lists: a region's units at home still hold other men than the host's after 8 deals: left until the host's lists or this copy's change") end
    end
  end
end
-- (the host's call-up) this copy's unit is made the host's last lists at home first, so its rally calls the host's men
local function listsBeforeCall(S, h, clock)
  if C.m82lists == false or C.m82listsCall == false or not (S.hostLists and S.hostLists[h] and S.hostLists[h].home) then return end
  S.lsCallT = S.lsCallT or {}
  if clock - (S.lsCallT[h] or -1e9) < 0.25 then return end          -- the mirror looks 20 times a second while it waits
  S.lsCallT[h] = clock
  for ra, G in pairs(regionLists(S)) do
    for _, U in ipairs(G.units) do
      if U.h == h and U.st.rs == 0 and not homeEqual(U) then
        S.lsReg = S.lsReg or {}
        local R = S.lsReg[ra]; if not R then R = { tries = 0, t = -1e9, chT = -1e9 }; S.lsReg[ra] = R end
        if clock - R.t >= 0.25 then R.t = clock; S.stats.lsAtCall = (S.stats.lsAtCall or 0) + 1; dealAsHost(S, G, "the host's call-up of " .. h) end
        return
      end
    end
  end
end

-- (lane 82, task 82f item 4c) A RETINUE SHORT OF A MAN HERE. No step gives a retinue a man it lacks (its men are no
-- recruits: the region's deal gives it none, and the retinue's gather joins only men assigned to it). lst82e: one of
-- A2's retinue men left it on this copy only and his body lay here only; from then its unit here held 4 men against
-- the host's 5 and the game refused its call-up (minimum 5 recruits): status 0 against the host's 1 and 2 for 6.7 s, the
-- card's word "missing recruits" for 50 s. When a retinue's assigned list here is shorter than the host's (its ML
-- lines) for 5 s, this copy asks the host for a repair (the join module's own ask), at most once in 10 minutes. Twice a
-- second. Test switch (friend): Coop.m82retShort = false.
C.m82fn = C.m82fn or {}             -- (task 82f) lane 82's new steps as fields: the main chunk is at Lua's 200 locals
C.m82fn.retShortTick = function(S, clock)
  if C.m82retShort == false or not S.hostLists then return end
  if clock - (S.retShortLook or 0) < 0.5 then return end
  S.retShortLook = clock
  S.retShortT = S.retShortT or {}
  for h, L in pairs(S.hostLists) do
    local short = false
    if sqValid(h) then
      local okS, st, s = pcall(sqState, h)
      if okS and st and st.ret and not st.mil and s then
        local okA, na = pcall(function() return #s.assignedRecruits end)
        local hostN = #(L.a or {})
        if okA and na and na < hostN then
          short = true
          S.retShortT[h] = S.retShortT[h] or clock
          if clock - S.retShortT[h] >= 5.0 and clock - (S.retRepairT or -1e9) >= 600.0 and C.join and C.join.requestRepair then
            S.retRepairT = clock; S.stats.retShort = (S.stats.retShort or 0) + 1
            log("rally: retinue %d holds %d men here, %d on the host, for 5 s (a man lost here only): the host is asked for a repair", h, na, hostN)
            C.join.requestRepair("retinue " .. h .. " short here")
          end
        end
      end
    end
    if not short then S.retShortT[h] = nil end
  end
end

-- (lane 82, task 82h) SQJOIN: A MAN JOINS HIS UNIT HERE BY THE GAME'S OWN KIT PATH ONLY UP TO THE HOST'S COUNT. A called-up
-- man joins at his kit at each copy's own pace (SMUnit::equipMilitaryEquipment's call of turnToSoldierJoinSquad), so a
-- friend's unit was a man ahead of the host's for up to 2.4 s (82g: wsee82a, cln82b; the player's own call-up made here
-- 3.66 s), a count the host never had, on the card and over the unit. The native piece (coop_patch 0.9.35, SQJOIN)
-- holds that join while this copy's men count of the unit is at the host's head count, read in the very call (several
-- men a frame are counted one by one): the man takes his kit and stays out; the names step takes him in by name when
-- the host has him (he is in the region's late list only), the retinue's gather by its count. The table: every militia
-- unit and retinue the host's state names, of any lord and the player's own too, with the host's head count while its
-- unit is up, else 0 (a call-up made here waits for the host's men). Sent when it changes and every 0.5 s (the native
-- lease is 2 s); ON in each world while this copy plays in it, OFF while a save loads. Test switch (friend):
-- Coop.m82sqjoin = false (every kit-path join runs, as before).
C.m82fn.sqTick = function(S, clock)
  local P = C.patch
  if not (P and P.fn and P.send) then return end
  local Q = S.sqj; if not Q or Q.world ~= S.worlds then Q = { world = S.worlds, on = false, key = nil, t = -1e9, chkT = clock }; S.sqj = Q end
  local want = C.m82sqjoin ~= false and not C.hold and S.worldT ~= nil and clock - S.worldT > 2.0
  if want and Q.no then return end
  if not want then
    if Q.on then Q.on = false; P.send("SQJOIN OFF"); P.tick(); log("SQJOIN off (%s)", C.hold and "a load" or "the switch") end
    return
  end
  if not Q.on or clock - Q.chkT >= 10.0 then        -- (again every 10 s: an ALLOFF from elsewhere takes it out)
    Q.chkT = clock
    local it = P.status().items.SQJOIN
    -- only "unavailable" is final for this world; no SQJOIN line (a native piece older than 0.9.35, or a status file
    -- read while the native piece rewrote it) is asked again at the next look
    if not it then if not Q.missSaid then Q.missSaid = true; log("SQJOIN: no SQJOIN line in the native status (older than 0.9.35?): asked again") end; return end
    if it.state == "unavailable" then Q.no = true; log("SQJOIN not available here (%s): a man joins at his kit as the game does", tostring(it.why)); return end
    if it.state ~= "on" or not Q.on then
      if Q.on then S.stats.sqAgain = (S.stats.sqAgain or 0) + 1 end
      P.send("SQJOIN ON"); Q.on = true; Q.key = nil; log("SQJOIN on (a man joins by the kit path here only up to the host's count)")
    end
  end
  Q.ty = Q.ty or {}                                 -- each squad's kind, kept for this world
  local ent = {}
  for h, H in pairs(S.host or {}) do
    local ty = Q.ty[h]
    if ty == nil then
      local okS, st = pcall(sqState, h)
      ty = (okS and st) and ((st.mil and "m") or (st.ret and "r") or "-") or nil
      if ty then Q.ty[h] = ty end
    end
    -- (task 82m) a retinue's count whatever its status: called up under 5 men (with its lord's militia) its status
    -- stays 0 on the host until its last man joined, and its men joined here were all held (pr82b cycle 4)
    -- (task 82n) a militia unit the join step rules: 0, every kit-path join held (its men join by the step alone)
    -- (task 82o) and the player's own retinue the join step rules (jsRet): 0 too
    if (ty == "m" and C.m82fn.jsRuled(S, h)) or (ty == "r" and C.m82fn.jsRet(S, h)) then ent[#ent + 1] = h .. "=0"
    elseif ty == "m" or ty == "r" then ent[#ent + 1] = h .. "=" .. ((((H.rs or 0) ~= 0 or (ty == "r" and C.m82retHint ~= false)) and math.tointeger(tonumber(H.n) or 0)) or 0) end
  end
  table.sort(ent)
  local key = #ent > 0 and table.concat(ent, ",") or "-"
  if key ~= Q.key or clock - Q.t >= 0.5 then
    if key ~= Q.key then S.stats.sqSet = (S.stats.sqSet or 0) + 1 end
    Q.key = key; Q.t = clock
    P.send("SQJOIN SET " .. key); P.tick()
  end
end

-- (lane 82, task 82r) FLEEEND: THIS COPY'S GAME ENDS A FLEEING SQUAD BY ITSELF ONLY WHEN THE HOST'S LIST NO LONGER HOLDS
-- IT. Each copy's game ends a routed squad at its own moment (off the map, or at its flee target: the game's
-- updateFleeingSquad): l89ac, a brigand squad's 8 men gone here 1.3 s before the host's (un 415, en 416). The native
-- piece (coop_patch 0.9.44, FLEEEND) holds the game's three ends of a fleeing squad while the squad is in the table
-- sent here: the squads of this copy that the host's last full list held (S.seenT at or after S.lastFullT), and only
-- while that list is under 1 s old (the link is alive) and the world has had its third full list (the orphan rule's
-- own start). Anything else (no table, an old table, a squad the host no longer lists, an older native piece): the
-- game ends the squad as it always did, and the orphan rule removes it as before, whichever comes first. Sent when the
-- table changes and every 0.5 s (the native lease is 2 s). Each squad the native piece holds is said once in the log.
-- Switches (friend console): Coop.m82fleeEnd = false (off: as 0.9.42); Coop.m82fleeEnd = "watch" (the native piece
-- counts what it would hold and holds nothing: the control of the proof).
C.m82fn.feTable = function(S, clock)
  local ent = {}
  local fullT = S.lastFullT
  if fullT and clock - fullT < 1.0 and S.fullWorld == S.worlds and (S.fullSeen or 0) >= 3 and S.seenT then
    for h, t in pairs(S.seenT) do if t >= fullT and S.host[h] then ent[#ent + 1] = h end end
  end
  table.sort(ent)
  local over = #ent > 256
  if over then for i = #ent, 257, -1 do ent[i] = nil end end
  return ent, over
end
C.m82fn.feTick = function(S, clock)
  local P = C.patch
  if not (P and P.fn and P.send) then return end
  local Q = S.fle; if not Q or Q.world ~= S.worlds then Q = { world = S.worlds, on = false, key = nil, t = -1e9, chkT = clock, said = {}, saidT = -1e9 }; S.fle = Q end
  local sw = C.m82fleeEnd
  local mode = sw == "watch" and "watch" or "on"
  local want = sw ~= false and not C.hold and S.worldT ~= nil and clock - S.worldT > 2.0
  if want and Q.no then return end
  if not want then
    if Q.on then Q.on = false; P.send("FLEEEND OFF"); P.tick(); log("FLEEEND off (%s)", C.hold and "a load" or "the switch") end
    return
  end
  if not Q.on or Q.mode ~= mode or clock - Q.chkT >= 10.0 then        -- (again every 10 s: an ALLOFF from elsewhere takes it out)
    Q.chkT = clock
    local it = P.status().items.FLEEEND
    -- no FLEEEND line: a native piece older than 0.9.44 (the game ends its fleeing squads as before), or a status
    -- file read while it was rewritten: asked again at the next look
    if not it then if not Q.missSaid then Q.missSaid = true; log("FLEEEND: no FLEEEND line in the native status (older than 0.9.44?): asked again") end; return end
    if it.state == "unavailable" then Q.no = true; log("FLEEEND not available here (%s): this copy's game ends a fleeing squad as before", tostring(it.why)); return end
    if it.state ~= mode or not Q.on or Q.mode ~= mode then
      if Q.on and Q.mode == mode then S.stats.feAgain = (S.stats.feAgain or 0) + 1 end
      P.send(mode == "watch" and "FLEEEND WATCH" or "FLEEEND ON"); Q.on = true; Q.mode = mode; Q.key = nil
      log(mode == "watch" and "FLEEEND watch (the native piece counts the ends it would hold; this copy's game ends a fleeing squad as before)"
          or "FLEEEND on (this copy's game ends a fleeing squad only when the host's list no longer holds it)")
    end
  end
  local ent, over = C.m82fn.feTable(S, clock)
  if over and not Q.overSaid then Q.overSaid = true; log("FLEEEND: FAULT: over 256 squads in the host's list: the rest are not in the table (their ends run as before)") end
  local key = #ent > 0 and table.concat(ent, ",") or "-"
  if key ~= Q.key or clock - Q.t >= 0.5 then
    if key ~= Q.key then S.stats.feSet = (S.stats.feSet or 0) + 1 end
    Q.key = key; Q.t = clock
    P.send("FLEEEND SET " .. key); P.tick()
  end
  -- each squad the native piece holds (or, watching, would hold), once in this log with the host's number
  if clock - Q.saidT >= 1.0 then
    Q.saidT = clock
    local hl = P.status().items.FEHELD
    local text = hl and ((hl.state or "") .. " " .. (hl.why or "")) or ""
    if text ~= Q.heldText then
      Q.heldText = text
      for sq, site, first, last, tries in text:gmatch("(-?%d+)/(%a+)/(%d+)/(%d+)/(%d+)") do
        local k = sq .. "/" .. site .. "/" .. first
        if not Q.said[k] then
          Q.said[k] = true
          local watching = site:sub(2, 2) == "s"
          S.stats[watching and "feSeen" or "feHeld"] = (S.stats[watching and "feSeen" or "feHeld"] or 0) + 1
          local hh = "?"; pcall(function() hh = tostring(toHost(tonumber(sq))) end)
          log("FLEEEND: squad %s (host %s): this copy's game asked to end it (end %s) while the host's list holds it: %s (first at ms %s, %s times so far)",
              sq, hh, site:sub(1, 1), watching and "NOT held (watching): it ends here now" or "held", first, tries)
        end
      end
    end
  end
end

-- (lane 82, task 82h) A HELD MAN JOINS IN THE TICK THE HOST HAS HIM. A held man keeps isBeingRallied (only the join
-- clears it): he is in the region's late list only, and the game tries his kit path again only now and then (held82a:
-- once 0.13 s later; held82b: 2 to 6 times in 15 s). The names step takes him by name, but only at its own pace and
-- gates (every 0.5 s, the player's own order 2 s hands-off, its echo, three in four of the host's men found here). So
-- each tick, for a unit SQJOIN rules that has fewer men here than the host's head count: a militia man being rallied for
-- it, out of any unit, whom the host's names of the unit name, joins it now (the game's own reflected call, as the names
-- step's); a retinue man being rallied for it (assigned to it) joins up to the host's count by unit id (the gather's
-- rule). Only a man who passed the kit routine (it sets animMode 1, combat, also when the join is held; a man still
-- walking to his kit is in "work", 0, and is the names step's, which arms him): a held man has his kit. The men module
-- is told as by the names step. Never more than the host's count; never in a fight. Test switch (friend):
-- Coop.m82sqRelease = false.
-- (task 82h item 2) AND THE PLAYER'S OWN CALL-UP MADE HERE: the host's men in their homes join in the frame of its
-- call-up (rule82b: the host 0 -> 6 at once), this copy's own men in their homes were held and joined at once by the
-- step above (5), and its sixth man, still walking to his kit, joined by the kit path 1.44 s later: 5 here, a count the
-- host never had (the names step, which takes a walking man the host names, waits 2 s after the player's own order).
-- So for his own unit, once the host's names of it came after his order, a man the host names who is still walking to
-- his kit joins too (held men first), and is armed at once as the names step arms a man it takes so (the men module's
-- armLate, a soldier of the unit as the pattern). Test switch (friend): Coop.m82sqOwnWalk = false.
C.m82fn.sqRelease = function(S, clock)
  local Q = S.sqj
  if C.m82sqRelease == false or not (Q and Q.on and Q.key and Q.key ~= "-") then return end
  if clock - (Q.relT or 0) < 0.05 then return end
  Q.relT = clock
  for e in Q.key:gmatch("[^,]+") do
    local h, n = e:match("^(%-?%d+)=(%d+)$"); h = tonumber(h); n = tonumber(n)
    local H = h and S.host[h]
    if H and n and n > 0 and (H.rs or 0) ~= 0 and not H.eng and sqValid(h) then
      local okS, st, s = pcall(sqState, h)
      if okS and st and st.rs ~= 0 and not st.eng and st.n < n then
        local names = st.mil and S.hostToks and S.hostToks[h]
        local walk = names and S.mine[h] and C.m82sqOwnWalk ~= false and S.localOrderT and S.localOrderT[h] and S.hostTokT and S.hostTokT[h] and S.hostTokT[h] > S.localOrderT[h]
        if st.ret or names then
          local okR, cand = pcall(function()
            local t = {}
            local arr = st.ret and S.eng.unitArr or s.ownerPawn:getClosestOwnedRegion():getAllAvailableRecruits(true)
            for i = 1, #arr do
              local u = un(arr[i])
              if valid(u) and u.isBeingRallied and u.assignedSquadID.Value == h and not u.dead and tonumber(u.currentUnitRole) ~= 5 and (walk or tonumber(u.animMode) == 1) then
                if st.ret or names[soldierTok(u)] then t[#t + 1] = u end
              end
            end
            -- held men (their kit on: combat, 1) first, then by unit id
            table.sort(t, function(a, b) local ka, kb = tonumber(a.animMode) == 1, tonumber(b.animMode) == 1; if ka ~= kb then return ka end; return (tonumber(a.UniqueID) or 0) < (tonumber(b.UniqueID) or 0) end)
            return t
          end)
          local k, who = 0, {}
          if okR then
            local ref, rt, rset, rids
            for _, u in ipairs(cand) do
              if st.n + k >= n then break end
              local walking = tonumber(u.animMode) ~= 1
              if pcall(function() u:turnToSoldierJoinSquad({ Value = h }) end) then
                k = k + 1; local tk = soldierTok(u); who[#who + 1] = (walking and "walk:" or "") .. tk
                if C.men and C.men.joined then pcall(C.men.joined, S, h, tk, u) end
                if walking then                       -- armed now, as the names step arms a man it takes so
                  S.stats.sqWalk = (S.stats.sqWalk or 0) + 1
                  if not ref then
                    pcall(function() for _, e in ipairs(aliveList(h)) do if valid(e.u) and tonumber(e.u.animMode) == 1 and (tonumber(e.u.def) or 0) > 0 then ref = e.u; break end end end)
                    if ref then local okF; okF, rt, rset, rids = pcall(function() local ids = {}; for q = 1, 11 do ids[q] = ref:GetEquippedID(q) end; return ref.meleeTraining, ref.currentAnimset:ToString(), ids end); if not okF then ref = nil end end
                  end
                  local arm = C.men and C.men.armLate
                  local okW, did, _, how = pcall(function() if not (arm and ref) then return false, 0, "no soldier of the unit to copy" end; return arm(S, u, ref, rt, rset, rids) end)
                  if not (okW and did) then log("SQJOIN: unit %d: %s joined walking, NOT armed now (%s): the names step arms him", h, tk, tostring(okW and how or did)) end
                  local M = S.mir[h]; if M then M.lateT = clock end      -- the names step's 30 s of arming, as for its own late men
                end
              end
            end
          end
          if k > 0 then
            S.stats.sqRel = (S.stats.sqRel or 0) + k
            local M = S.mir[h]; if M then M.relSaid = (M.relSaid or 0) + 1 end
            if not M or M.relSaid <= 40 then log("SQJOIN: unit %d: %s held here joined (here %d, the host %d)", h, table.concat(who, ","), st.n + k, n) end
          end
        end
      end
    end
  end
end

-- (lane 82, task 82n) THE JOIN STEP: A FRIEND'S MILITIA MEN JOIN ONLY FROM ONE HOST SNAPSHOT TO THE NEXT, ALL UNITS IN ONE
-- TICK (design_m82_m.txt section 2, design_m82_n.txt). The host's men in their homes join in the frame of its call-up;
-- here they came in one by one (the kit path up to the host's count, sqRelease, the names step, each at its own pace
-- and gate), and sometimes another man first, so a unit's men count, the sum over the player's units and the world's
-- role counts took values the host never had (l82k2: 45 44 42 41 40 against the host's 45 42 40; ret82m2: role 0 34
-- against 35 for 1 s; jn82n0, the control). Now, for the player's own militia units (the same villagers on every copy):
--   - SQJOIN's table carries 0 for such a unit: every join by the game's kit path is held (the man takes his kit and
--     stays out, as before for a man over the host's count);
--   - the host's names of a unit (MT) are kept aside until the squad line of their pass is read (jsCommit; one squad
--     line carries every unit that changed in the pass), or 0.25 s;
--   - each tick, after the inbox: for every such unit up on both copies and not in a fight, the host's named men who
--     are not in it here are looked for (the region's recruits, also "not disbanded"; a man in another such unit
--     that the host does not name there), the men here the host does not name are to leave. Only when the names fit
--     the host's count and EVERY named man of EVERY such unit is found do all join and leave in this one tick (the
--     game's own reflected calls, as the names step's; a man still walking to his kit is armed as the names step
--     arms a late man). Otherwise nobody moves: the counts stay at the last host snapshot.
--   - a hold longer than 2.5 s is given up: the men found join (a late value instead of a lasting difference), logged
--     as a FAULT and counted (jsGiveUp); names that do not fit the host's count for 2.5 s (two men of one mark, a man
--     without a name) hand that unit back to the old steps until it is home (jsOff).
-- sqRelease and the names step's joins and leaves are off for such a unit. A retinue is NOT such a unit: its ready
-- state comes only from the game's kit path (design_m82_n.txt 1). Test switch (friend): Coop.m82joinStep = false.
C.m82fn.js = function(S)
  local J = S.js
  if not J or J.world ~= S.worlds then J = { world = S.worlds, ty = {}, names = {}, pend = {}, off = {}, rs = {} }; S.js = J end
  return J
end
C.m82fn.jsRuled = function(S, h)
  if C.m82joinStep == false or C.m82own == false or C.m38off or not (S.mine and S.mine[h]) then return false end
  if not (S.sqj and S.sqj.on and S.sqj.world == S.worlds) then return false end
  local J = C.m82fn.js(S)
  if J.off[h] then return false end
  local ty = J.ty[h]
  if ty == nil then local okS, st = pcall(sqState, h); if okS and st then ty = st.mil and "m" or "-"; J.ty[h] = ty end end
  return ty == "m"
end
-- the names of the passes read so far are the host's snapshot now (called after each squad line)
C.m82fn.jsCommit = function(S)
  local J = S.js; if not J or J.world ~= S.worlds then return end
  for h, P in pairs(J.pend) do J.names[h] = P; J.pend[h] = nil end
end
C.m82fn.jsArm = function(S, h, u, R)
  if not R.ref and not R.tried then
    R.tried = true
    pcall(function() for _, e in ipairs(aliveList(h)) do if valid(e.u) and tonumber(e.u.animMode) == 1 and (tonumber(e.u.def) or 0) > 0 then R.ref = e.u; break end end end)
    if R.ref then local okF; okF, R.rt, R.rset, R.rids = pcall(function() local ids = {}; for q = 1, 11 do ids[q] = R.ref:GetEquippedID(q) end; return R.ref.meleeTraining, R.ref.currentAnimset:ToString(), ids end); if not okF then R.ref = nil end end
  end
  local arm = C.men and C.men.armLate
  local okW, did, _, how = pcall(function() if not (arm and R.ref) then return false, 0, "no soldier of the unit to copy" end; return arm(S, u, R.ref, R.rt, R.rset, R.rids) end)
  return okW and did, okW and how or did
end
-- (lane 82, task 82o) THE PLAYER'S OWN RETINUE IN THE JOIN STEP (design_m82_o.txt). In a mixed call-up its men joined by
-- the game's kit path at each copy's own pace (SQJOIN let them through up to the host's count) while the militia's
-- joined by the step: the retinue's count and the sums that hold it (the player's men, roles 4 and 5) took values the
-- host never had (jn82n2: 1 or 2 men here where the host's went 0 -> 3, 0.08 to 2.2 s). Now SQJOIN's table carries 0
-- for it too (every kit-path join held: the man takes his kit and stays out, "being rallied"), and the step takes its
-- men BY COUNT in the tick the militia's join: the men of its equipped list being rallied WITH THEIR KIT (anim mode 1),
-- by unit id, up to the host's count of the squad line that committed the militia's names. Fewer such men than the
-- host's count asks: a miss, nobody of any unit moves (the 2.5 s give-up as for a militia man). A retinue under 5 is
-- at status 0 while it fills (RallySquads sets 1 only for a unit of 5), on the host too; the reflected join runs no
-- ready test, so when the host's is ready (2) and this copy's count is the host's the native piece writes 0 -> 2
-- (RALLYST 0 2, DLL 0.9.41: the game's own test, men = equipped, under 5). The call-up here stays 82m's (the host's
-- hint, the retinue riding in its lord's request): only the game's rally gives the men their kit (rj82o1: a man at
-- home joined by the reflected join stands in the unit without it).
-- Ruled only with the capability line RALLYST0 and RALLYST working; not while the host's line says it fights (the
-- table then carries the host's count, as 82m). Test switch (friend): Coop.m82joinRet = false (as on 13f4eae1).
C.m82fn.jsRet = function(S, h)
  if C.m82joinRet == false or C.m82joinStep == false or C.m82own == false or C.m38off or C.m82retHint == false or not (S.mine and S.mine[h]) then return false end
  if not (S.sqj and S.sqj.on and S.sqj.world == S.worlds) then return false end
  local P = C.patch
  if not (P and P.rallySet and P.status) or P.rsOff then return false end
  local J = C.m82fn.js(S)
  if J.cap == nil or (J.cap == false and os.clock() - (J.capT or 0) > 10.0) then
    J.capT = os.clock()
    local okI, it = pcall(function() return P.status().items.RALLYST0 end)
    J.cap = okI and it ~= nil and it.state == "available"
    if not J.capSaid then J.capSaid = true; log("join step: the retinue: RALLYST 0 2 %s in this DLL", J.cap and "is there" or "is NOT there (older than 0.9.41, or not available): the retinue as before") end
  end
  if not J.cap then return false end
  J.rty = J.rty or {}
  local ty = J.rty[h]
  if ty == nil then local okS, st = pcall(sqState, h); if okS and st then ty = (st.ret and not st.mil) and "r" or "-"; J.rty[h] = ty end end
  if ty ~= "r" then return false end
  local H = S.host and S.host[h]
  return not (H and H.eng)
end
-- the host's hint for a retinue is live: an "RC 1" under 1 s old with no "RC 0" read after it
C.m82fn.retLive = function(S, h, clock)
  local R = S.retCall and S.retCall[h]
  return R ~= nil and R.t ~= nil and not (R.off and R.off >= R.t) and clock - R.t <= 1.0
end
-- a ruled retinue the host is filling (its line reads status 0 with men, or its hint is live): not sent home here on
-- the line's "status 0" (the mirror's send-home and the home hold's cut read this)
C.m82fn.retKeep = function(S, h, H, clock)
  if not C.m82fn.jsRet(S, h) then return false end
  return (tonumber(H and H.n) or 0) > 0 or C.m82fn.retLive(S, h, clock)
end
-- the retinue's part of a tick's look: each ruled retinue with the men to take in (R.ins), and the misses
C.m82fn.jsRetLook = function(S, clock)
  local rets, miss, why = {}, 0, nil
  for h in pairs(S.mine or {}) do
    local H = S.host and S.host[h]
    if H and sqValid(h) and C.m82fn.jsRet(S, h) then
      local okS, st, s = pcall(sqState, h)
      if okS and st and s and not st.eng then
        local hn = tonumber(H.n) or 0
        local R = { h = h, st = st, hn = hn, ins = {}, walk = {}, ral = 0 }
        local kit = 0
        local okC, cand = pcall(function()
          local t = {}
          local arr = s.equippedRecruits; local n = #arr
          for i = 1, n do
            local u = un(arr[i])
            if valid(u) and u.isBeingRallied and not u.dead and tonumber(u.currentUnitRole) ~= 5 then
              R.ral = R.ral + 1
              local k = tonumber(u.animMode) == 1
              if k then kit = kit + 1 end
              t[#t + 1] = { u = u, kit = k, id = tonumber(u.UniqueID) or 0 }
            end
          end
          -- the men with their kit first, then by unit id
          table.sort(t, function(a, b) if a.kit ~= b.kit then return a.kit end; return a.id < b.id end)
          return t
        end)
        if okC and hn > st.n then
          local need = hn - st.n
          -- (jn82o1: this copy's third retainer was not in his home as the host's was and reached his kit 3.5 s after
          -- the host's line: the militia held 2.6 s for him, given up.) A man still walking to his kit is taken too, as
          -- the militia's walking man is: armed at once with HIS OWN rally set (jsArmRet). He needs a retainer with
          -- his kit as the pattern for the animation table: with none in the unit and none among this tick's men, a miss.
          -- (the advisor) the pattern man and armLate's own test of his animation table BEFORE any join: a walking man
          -- who could not be armed would stand in the unit in his work animation and home dress for the whole call-up
          local pattern = false
          do
            local ref
            pcall(function() for _, e in ipairs(aliveList(h)) do if valid(e.u) and tonumber(e.u.animMode) == 1 and (tonumber(e.u.def) or 0) > 0 then ref = e.u; break end end end)
            if not ref then for _, c in ipairs(cand) do if c.kit then ref = c.u; break end end end
            if ref and C.men and C.men.armLate and C.m82fn.gearMembers() then
              local okF, rt, rset, okT = pcall(function()
                local dt = ref.currentAnimsetDT; local set = ref.currentAnimset:ToString()
                local edt = S.eng:getAnimsetDataTable(FName(set))
                return ref.meleeTraining, set, valid(dt) and valid(edt) and edt:GetAddress() == dt:GetAddress()
              end)
              if okF and okT then R.ref, R.rt, R.rset = ref, rt, rset; pattern = true end
            end
          end
          for i = 1, math.min(need, #cand) do
            local c = cand[i]
            if c.kit or (pattern and C.m82joinRetWalk ~= false) then R.ins[#R.ins + 1] = c.u; if not c.kit then R.walk[c.u] = true end end
          end
          -- (the reviewer's R5) a miss only while its men are on their way here: being rallied, or called up here under
          -- 3 s ago. A retinue left at home here (nobody rallied) holds nobody: that is the mirror's FAULT (retLeft)
          if #R.ins < need and #cand >= need and not pattern then
            local J = C.m82fn.js(S)
            if clock - (J.npT or 0) >= 1.0 then J.npT = clock; S.stats.jsRetNoPattern = (S.stats.jsRetNoPattern or 0) + 1 end
          end
          if #R.ins < need and (R.ral > 0 or (S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < 3.0)) then
            miss = miss + 1; why = why or string.format("retinue %d: %d of %d men here (%d with their kit, %d being called up)", h, #R.ins, need, kit, R.ral)
          end
        end
        rets[#rets + 1] = R
      end
    end
  end
  return rets, miss, why
end
-- a retainer taken while still walking to his kit: armed now, as armLate arms a militia man (the animation table, set
-- and mode of a retainer of the unit who has his kit), but with HIS OWN rally set (equipmentOnRally: what the game's
-- kit routine puts on him, and what the retinue editor's RGEAR carries from the host), not the pattern's
C.m82fn.jsArmRet = function(S, h, u, R)
  local arm = C.men and C.men.armLate
  local G = C.m82fn.gearMembers()
  local okW, did, n, how = pcall(function()
    if not (arm and R.ref) then return false, 0, "no retainer with his kit in the unit to copy" end
    if not G then return false, 0, "the equipment's members are not known" end
    local ids = {}
    local eq = u.equipmentOnRally
    -- (jn82o2: all 5 walking men read 247 in a worn slot, the rally set's bonusType, where the game's own kit leaves that
    -- slot empty on both copies: the kit routine does not put that member on the man. Left out.)
    for _, m in ipairs(G) do local g = math.floor(tonumber(eq[m]) or 0); if g ~= 0 and m ~= "bonusType" and #ids < 11 then ids[#ids + 1] = g end end
    -- armLate equips an id where the man's slot of the same number holds another: slot numbers and members are not the
    -- same order, so each id is asked for unless he wears it in any slot
    local worn = {}; for q = 1, 11 do worn[tonumber(u:GetEquippedID(q)) or 0] = true end
    local rids = {}; for _, g in ipairs(ids) do if not worn[g] then rids[#rids + 1] = g end end
    for q = #rids + 1, 11 do rids[q] = 0 end
    return arm(S, u, R.ref, R.rt, R.rset, rids)
  end)
  return okW and did, okW and how or did
end
-- the retinue's ready state (0 -> 2) and its send-home at status 0; called at every end of the step
C.m82fn.jsRetEnd = function(S, clock, rets)
  local J = S.js
  for _, R in ipairs(rets) do
    local h = R.h; local H = S.host[h]
    local hn = tonumber(H and H.n) or 0
    if H and H.rs == 2 and R.st.rs == 0 then
      J.rsT = J.rsT or {}; J.rsWhy = J.rsWhy or {}
      local okN, n = pcall(function() return tonumber(S.sc:GetUnitCount({ Value = h })) or 0 end)
      if okN and n > 0 and n == hn and clock - (J.rsT[h] or 0) >= 0.25 then
        J.rsT[h] = clock
        local okW, r = C.patch.rallySet(h, 0, 2)
        if okW then
          S.stats.jsRetRs = (S.stats.jsRetRs or 0) + 1; J.rsWhy[h] = nil
          log("join step: retinue %d ready state 0 -> 2 here (the host's; %d men): %s", h, n, tostring(r))
        else
          S.stats.jsRetRsFail = (S.stats.jsRetRsFail or 0) + 1
          if J.rsWhy[h] ~= tostring(r) then J.rsWhy[h] = tostring(r); log("join step: FAULT: retinue %d is ready on the host (%d men) and its status here is NOT set (%s)", h, hn, tostring(r)) end
        end
      end
    elseif H and (H.rs or 0) == 0 and hn == 0 and R.st.rs == 0 and (R.st.n > 0 or R.ral > 0) then
      -- at home on the host, and here at status 0 with men in it or held "being rallied" (the host sent its units home
      -- while the retinue filled; a give-up left it part filled): the mirror's send-home needs a status that is not 0.
      -- By evidence, not by age (the reviewer's R2, R3): an "RC 0" read after the last "RC 1" and 0.3 s old (the squad
      -- line of its pass is read by then), or no hint at all and no action of this copy for the unit in the last 3 s.
      -- Into the send-home queue of its lord's militia (one flush, milFlush); RequestDisbandSquad works at status 0
      -- (rj82o1 B: three men without their kit in it; every man out, flags as before. With men who have their kit: not run).
      local RC = S.retCall and S.retCall[h]
      local own = (S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < 3.0) or (S.localOrderT and S.localOrderT[h] and clock - S.localOrderT[h] < 3.0)
        or (S.retWithT and S.retWithT[h] and clock - S.retWithT[h] < 3.0)
      local over
      if RC then over = RC.off ~= nil and RC.t ~= nil and RC.off >= RC.t and clock - RC.off >= 0.3 else over = not own end
      J.homeT = J.homeT or {}
      if over and clock - (J.homeT[h] or 0) >= 1.0 then
        J.homeT[h] = clock
        S.homeQ = S.homeQ or {}; S.homeQ[h] = S.homeQ[h] or clock
        S.stats.jsRetHome = (S.stats.jsRetHome or 0) + 1
        log("join step: retinue %d is at home on the host and holds %d men here at status 0 (%d being called up): sent home with its lord's units", h, R.st.n, R.ral)
      end
    end
  end
end
C.m82fn.joinStep = function(S, clock)
  if C.m82joinStep == false or C.hold then return end
  local J = C.m82fn.js(S)
  for h, P in pairs(J.pend) do if clock - P.t > 0.25 then J.names[h] = P; J.pend[h] = nil end end
  local miss, why = 0, nil
  local wantAll, units = {}, {}
  for h, H in pairs(S.host or {}) do
    local rs = H.rs or 0
    if J.rs[h] and J.rs[h] ~= 0 and rs == 0 then J.names[h] = nil; J.off[h] = nil end     -- home on the host: its names are over
    J.rs[h] = rs
    if rs ~= 0 and not H.eng and C.m82fn.jsRuled(S, h) and sqValid(h) then
      local okS, st, s = pcall(sqState, h)
      if okS and st and not st.eng then
        local P = J.names[h]
        local hn = tonumber(H.n) or 0
        if st.rs == 0 then                               -- not called up here yet: the others wait for it
          if hn > 0 then miss = miss + 1; why = why or (h .. " at home here") end
        elseif (not P and hn ~= st.n) or (P and P.n ~= hn) then
          -- no names of this call-up (a copy that loaded while the unit was up: the host sends names on a change
          -- only), or names that do not fit the host's count
          miss = miss + 1; why = why or (h .. (P and (" names " .. P.n .. " against the host's count " .. hn) or " no names yet"))
          J.badT = J.badT or {}; J.badT[h] = J.badT[h] or clock
          if clock - J.badT[h] > 2.5 then
            J.off[h] = true; J.badT[h] = nil; S.stats.jsOff = (S.stats.jsOff or 0) + 1
            log("join step: FAULT: unit %d: the host's names (%s) do not fit its count (%d) for 2.5 s: the old steps take it until it is home", h, P and tostring(P.n) or "none", hn)
          end
        elseif not P then
          if J.badT then J.badT[h] = nil end
        else
          if J.badT then J.badT[h] = nil end
          units[#units + 1] = { h = h, st = st, s = s, P = P, list = aliveList(h) }
          for tk in pairs(P.set) do wantAll[tk] = h end
        end
      end
    end
  end
  local rets, rmiss, rwhy = C.m82fn.jsRetLook(S, clock)            -- (task 82o) the player's own retinue, by count
  miss = miss + rmiss; why = why or rwhy
  local rtodo = 0; for _, R in ipairs(rets) do rtodo = rtodo + #R.ins end
  if #units == 0 and miss == 0 and rtodo == 0 then J.holdT = nil; J.gave = nil; C.m82fn.jsRetEnd(S, clock, rets); return end
  -- where each man is: in a ruled unit here, or free (the region's recruits, also "not disbanded")
  local inUnit, free, regDone = {}, {}, {}
  for _, U in ipairs(units) do for _, e in ipairs(U.list) do inUnit[e.tok] = { u = e.u, h = U.h } end end
  for _, U in ipairs(units) do
    local okA, ra = pcall(function() return U.s.ownerPawn:getClosestOwnedRegion() end)
    local key = okA and ra and tostring(select(2, pcall(function() return ra:GetAddress() end))) or nil
    if key and not regDone[key] then
      regDone[key] = true
      for _, all in ipairs({ false, true }) do
        pcall(function()
          local arr = ra:getAllAvailableRecruits(all); local n = #arr
          for i = 1, n do local u = un(arr[i]); if valid(u) and not u.dead then local tk = soldierTok(u); if tk ~= "-" and not inUnit[tk] and not free[tk] then free[tk] = u end end end
        end)
      end
    end
  end
  local todo = 0
  for _, U in ipairs(units) do
    local here = {}; for _, e in ipairs(U.list) do here[e.tok] = true end
    U.ins, U.moves, U.outs, U.who = {}, {}, {}, {}
    for tk in pairs(U.P.set) do
      if not here[tk] then
        if free[tk] then U.ins[#U.ins + 1] = { tk = tk, u = free[tk] }
        elseif inUnit[tk] and wantAll[tk] == U.h then U.moves[#U.moves + 1] = { tk = tk, u = inUnit[tk].u, from = inUnit[tk].h }
        else miss = miss + 1; why = why or (U.h .. " " .. tk .. " not found here") end
      end
    end
    for _, e in ipairs(U.list) do if not U.P.set[e.tok] then U.outs[#U.outs + 1] = e end end
    table.sort(U.ins, function(a, b) return a.tk < b.tk end)
    todo = todo + #U.ins + #U.moves + #U.outs
  end
  if miss > 0 then
    if not J.holdT then J.holdT = clock; J.gave = nil; S.stats.jsHold = (S.stats.jsHold or 0) + 1 end
    if clock - J.holdT < 2.5 then C.m82fn.jsRetEnd(S, clock, rets); return end
    if not J.gave then
      J.gave = true; S.stats.jsGiveUp = (S.stats.jsGiveUp or 0) + 1
      log("join step: FAULT: held %.1f s for the host's snapshot (%s; %d missing): given up, the men found join now", clock - J.holdT, tostring(why), miss)
    end
  else
    -- (task 82o) the longest hold that ended with every man found, in hundredths of a second (reported with the proof)
    if J.holdT and not J.gave then local d = math.floor((clock - J.holdT) * 100 + 0.5); if d > (S.stats.jsHoldMaxCs or 0) then S.stats.jsHoldMaxCs = d end end
    J.holdT = nil; J.gave = nil
  end
  if todo + rtodo == 0 then C.m82fn.jsRetEnd(S, clock, rets); return end
  local nIn, nOut, nMove = 0, 0, 0
  for _, U in ipairs(units) do
    local h = U.h; local R = {}
    local M = S.mir[h]
    for _, x in ipairs(U.ins) do
      local walking = tonumber(x.u.animMode) ~= 1
      if valid(x.u) and pcall(function() x.u:turnToSoldierJoinSquad({ Value = h }) end) then
        nIn = nIn + 1; U.who[#U.who + 1] = (walking and "walk:" or "") .. x.tk
        if C.men and C.men.joined then pcall(C.men.joined, S, h, x.tk, x.u) end
        if walking then
          S.stats.jsWalk = (S.stats.jsWalk or 0) + 1
          local did, how = C.m82fn.jsArm(S, h, x.u, R)
          if not did then log("join step: unit %d: %s joined walking, NOT armed now (%s): the names step arms him", h, x.tk, tostring(how)) end
          if M then M.lateT = clock end
        end
      end
    end
  end
  for _, R in ipairs(rets) do                                       -- (task 82o) the retinue's men, in the same tick
    local who = {}
    for _, u in ipairs(R.ins) do
      local walking = R.walk[u] == true
      if valid(u) and pcall(function() u:turnToSoldierJoinSquad({ Value = R.h }) end) then
        nIn = nIn + 1; local tk = soldierTok(u); who[#who + 1] = (walking and "walk:" or "") .. tk
        if C.men and C.men.joined then pcall(C.men.joined, S, R.h, tk, u) end
        if walking then
          S.stats.jsRetWalk = (S.stats.jsRetWalk or 0) + 1
          local did, how = C.m82fn.jsArmRet(S, R.h, u, R)
          local worn = {}; pcall(function() for q = 1, 11 do worn[q] = tostring(u:GetEquippedID(q)) end end)
          who[#who] = who[#who] .. "#" .. tostring(u.UniqueID) .. "[" .. table.concat(worn, ".") .. "]"
          if not did then S.stats.jsRetNoArm = (S.stats.jsRetNoArm or 0) + 1; log("join step: FAULT: retinue %d: %s joined walking, NOT armed (%s)", R.h, tk, tostring(how)) end
        end
      end
    end
    if #who > 0 then
      touch(R.h); S.stats.jsRetJoin = (S.stats.jsRetJoin or 0) + #who
      J.retSaid = (J.retSaid or 0) + 1
      if J.retSaid <= 80 then log("join step: retinue %d: %s (here %d, the host %d)", R.h, table.concat(who, ","), S.sc:GetUnitCount({ Value = R.h }), R.hn) end
    end
  end
  for _, U in ipairs(units) do
    local left = #U.list + #U.ins
    for _, e in ipairs(U.outs) do
      -- never the unit's last man (the game sends a unit home when its last man leaves it)
      if left > 1 and valid(e.u) and pcall(function() e.u:removeFromSquad() end) then nOut = nOut + 1; left = left - 1; U.who[#U.who + 1] = "out:" .. e.tok end
    end
  end
  for _, U in ipairs(units) do
    for _, x in ipairs(U.moves) do
      if valid(x.u) and pcall(function() x.u:turnToSoldierJoinSquad({ Value = U.h }) end) then
        nMove = nMove + 1; U.who[#U.who + 1] = "from " .. x.from .. ":" .. x.tk
        if C.men and C.men.joined then pcall(C.men.joined, S, U.h, x.tk, x.u) end
      end
    end
    if #U.who > 0 then
      local M = S.mir[U.h]; if M then M.tokT = clock; M.jsSaid = (M.jsSaid or 0) + 1 end
      touch(U.h)
      if not M or M.jsSaid <= 60 then log("join step: unit %d: %s (here %d, the host %d)", U.h, table.concat(U.who, ","), S.sc:GetUnitCount({ Value = U.h }), tonumber(S.host[U.h].n) or -1) end
    end
  end
  S.stats.jsStep = (S.stats.jsStep or 0) + 1
  -- the army cards drawn again in this tick (the game's own army update, as cardTick asks it): a unit is up here with no
  -- man from the frame of its call-up to this step, and its card read "0/7" until the game's next update of its own
  -- (jn82n1: 0.06 to 0.20 s at each call-up, a text the host's card never had). Switch: Coop.m82joinCard = false.
  if C.m82joinCard ~= false then
    pcall(function() for _, g in ipairs(FindAllOf("W_HUD_ArmyUnitGrid_C") or {}) do if valid(g) then g:OnArmyUpdateRequested_Event() end end end)
  end
  S.stats.jsJoin = (S.stats.jsJoin or 0) + nIn; S.stats.jsOut = (S.stats.jsOut or 0) + nOut; S.stats.jsMove = (S.stats.jsMove or 0) + nMove
  C.m82fn.jsRetEnd(S, clock, rets)
end

-- (lane 82, task 82g item 4b) THE HEAD-COUNT RULE KILLS NOBODY THE HOST STILL HAS. The rule (the host is the referee
-- for head counts: more soldiers here than on the host for 2 s, the extra die) covers every unit but a militia unit,
-- so a retinue too, and it killed A2's retinue men the host still had (Endres, Hanns, Michel; his body here only, the
-- retinue one short, then a repair; in the published 0.2.8 too): (1) its 2 s ran from the first look that saw more
-- men here, and a look that never came to the rule (the unit empty here: the mirror's "empty" return) did not end
-- them, so a time left from a send-home (the host's unit home first, this copy's still up) still ran at the next
-- call-up and the first look at which this copy was one man ahead killed at once (x82c: 0.1 s after the call-up);
-- (2) a call-up's men come in at each copy's own pace, and this copy one man ahead for 2 s (lst82i) took him for an
-- extra one. Now the 2 s are 2 s of looks in a row (each call of the mirror for the unit is a look, counted at its
-- entry: a look that does not come to the rule, the unit empty here, the player's hands-off, starts them again), and a man
-- the host's lists of the unit name (ML: a retinue's and a militia unit's assigned and equipped men) is the host's man
-- walking in, never extra: the men who die are men the host's lists do not name, the last by unit id as before. A
-- unit with no host lists (bandits, mercenaries) keeps the rule with the 2 s in a row: there it is the net for a death
-- line that found nobody here. Each death of the rule is in the log (it was silent).
-- Test switches (friend): Coop.m82trimLook = false (the old timer), Coop.m82trimNamed = false (the old choice).
C.m82fn.trim = function(S, h, M, st, H, clock)
  local look = M.look or 0
  if M.nT and C.m82trimLook ~= false and M.nLookN ~= look - 1 then M.nT = nil; S.stats.trimRestart = (S.stats.trimRestart or 0) + 1 end
  M.nLookN = look
  M.nT = M.nT or clock
  if clock - M.nT < 2.0 then return end
  local held = clock - M.nT
  M.nT = nil
  local L = S.hostLists and S.hostLists[h]
  local named
  if L and C.m82trimNamed ~= false then
    named = {}
    for _, t in ipairs(L.a or {}) do named[t] = true end
    for _, t in ipairs(L.e or {}) do named[t] = true end
  end
  local list = aliveList(h)
  local over, out = st.n - H.n, {}
  for i = #list, 1, -1 do
    if #out >= over then break end
    local e = list[i]
    if valid(e.u) and not (named and named[e.tok]) then out[#out + 1] = e end
  end
  if #out == 0 then
    S.stats.trimNamed = (S.stats.trimNamed or 0) + 1
    if S.stats.trimNamed <= 20 then log("mirror: squad %d has %d men here, %d on the host, for %.1f s: each is in the host's lists of it (the host's men, walking in there): nobody dies", h, st.n, H.n, held) end
    return
  end
  local toks = {}
  for _, e in ipairs(out) do
    local okA, a = pcall(function() return e.u:GetAddress() end)
    toks[#toks + 1] = e.tok .. "@" .. ((okA and type(a) == "number") and string.format("%X", a) or "?")
    hostKill(e.u)
  end
  S.stats.trimmed = (S.stats.trimmed or 0) + #out
  log("mirror: squad %d had %d men here against the host's %d for %.1f s: %s die (the host's head count%s)", h, st.n, H.n, held,
      table.concat(toks, ","), named and "; not in the host's lists of it" or "")
end

-- (lane 82, task 82j) THE DAY STAMP OF A CALL-UP (design_m82_j.txt). Squad.ralliedOnDay is stamped by each copy's own
-- rally routine (and its army maker) with its own day. A friend's day turns about a second after the host's (after a
-- catch-up, even before it), so a unit the mirror called up as the day turned kept a day the host never had for as long
-- as it was up (82i: one day behind, up to 548 s). No rule of the game's own code reads the stamp (only the Squad copy
-- routines and the save writer); a panel could through a blueprint. The host's full list carries its stamp (field 19);
-- when it differs from this copy's, the host's is written here through RALLYST's day form (refused if the stamp moved
-- since it was read). At most every 0.25 s a unit. Test switch (friend): Coop.m82rodSet = false (as before).
C.m82fn.rodTick = function(S, h, H, st, clock)
  if C.m82rodSet == false or not H.rod or H.rod < 0 or not st or not st.rod or st.rod < 0 or st.rod == H.rod then return end
  local P = C.patch
  if not (P and P.rallyDay) or P.rodOff then return end
  S.rodT = S.rodT or {}
  if clock - (S.rodT[h] or -1e9) < 0.25 then return end
  S.rodT[h] = clock
  local ok, r = P.rallyDay(h, st.rod, H.rod)
  if ok then
    S.stats.rodSet = (S.stats.rodSet or 0) + 1
    if S.stats.rodSet <= 20 then log("rally: unit %d rallied-on day %d -> %d here (the host's; rally status %d here, %s on the host)", h, st.rod, H.rod, st.rs, tostring(H.rs)) end
    st.rod = H.rod
  else
    S.stats.rodRefused = (S.stats.rodRefused or 0) + 1
    if S.stats.rodRefused <= 10 then log("rally: unit %d rallied-on day %d here, %d on the host: not written (%s)", h, st.rod, H.rod, tostring(r)) end
  end
end

-- (lane 82, task 82j) THE MIRROR'S CALL-UP WAITS FOR THIS COPY'S DAY. The rally routine stamps each unit with this
-- copy's own day, so a call-up mirrored while this copy's day has not turned yet stamps the day before the host's: a
-- value the host never had until rodTick writes the host's (day82ja, the write alone: 0.16 to 0.26 s each, 5 times).
-- So the call-up waits while this copy's day is behind: against the host's stamp when its full list gave it (both
-- Engine::getDaysTotal), else against the day of the host's clock in its latest state line (both the temporal
-- component's days and hours). At most 2 s, then it goes and rodTick writes the host's stamp. A copy whose day is
-- ahead (after a catch-up) does not wait (rodTick writes the host's). Test switch (friend): Coop.m82dayWait = false.
C.m82fn.dayWait = function(S, h, H, clock)
  if C.m82dayWait == false then return false end
  S.dayW = S.dayW or {}
  local W = S.dayW[h]
  if not W or clock - W.t > 10.0 then W = { t = clock }; S.dayW[h] = W end
  local behind, mine, want
  if H.rod and H.rod >= 0 then
    local okD, d = pcall(function() return tonumber(S.eng:getDaysTotal()) end)
    if not (okD and d) then S.dayW[h] = nil; return false end
    mine, want = d, H.rod; behind = d < H.rod
  elseif S.hclk then
    local c = gameClock()
    if not c or c <= 0 then S.dayW[h] = nil; return false end
    mine, want = math.floor(c), math.floor(S.hclk); behind = mine < want
  else S.dayW[h] = nil; return false end
  if not behind then
    if W.waited then
      S.stats.dayWaitOk = (S.stats.dayWaitOk or 0) + 1
      if S.stats.dayWaitOk <= 20 then log("rally: unit %d called up after %.2f s waiting for this copy's day (%d, the host's %d)", h, clock - W.t, mine, want) end
    end
    S.dayW[h] = nil; return false
  end
  if clock - W.t > 2.0 then
    S.stats.dayWaitOut = (S.stats.dayWaitOut or 0) + 1
    log("rally: unit %d: this copy's day %d still behind the host's %d after 2 s: called up (the host's stamp is written after)", h, mine, want)
    S.dayW[h] = nil; return false
  end
  if not W.waited then W.waited = true; S.stats.dayWait = (S.stats.dayWait or 0) + 1 end
  return true
end

local function mirror(H)
  local S = C.s; local sc = S.sc; local h = H.h; local clock = os.clock()
  if not sqValid(h) then S.stats.unknown = (S.stats.unknown or 0) + 1; return end
  local M0 = S.mir[h]
  if M0 then M0.look = (M0.look or 0) + 1 end       -- (task 82g item 4b) every look counted (the head-count rule's 2 s in a row)
  -- (lane 70) and while the host's answer to his order is on its way (C.orderPending, at most 3 s)
  -- (task 82i) not for a held order of his the host has done (C.m82fn.ownGo): his click changed nothing here
  local ownGo = S.mine[h] and S.ownHoldT and S.ownHoldT[h] and C.m82fn.ownGo(S, h, H, clock)
  if S.mine[h] and not ownGo and ((S.localOrderT[h] and clock - S.localOrderT[h] < 2.0) or (C.orderPending and C.orderPending(h))) then if M0 then M0.br = "own"; paceOff(S, h, M0) end; return end   -- the player just ordered it: let the host catch up
  if S.mine[h] and not ownGo and (S.inT or (S.btnT and clock - S.btnT < 0.6)) then if M0 then M0.br = "click"; paceOff(S, h, M0) end; return end          -- the player is clicking right now: hands off
  local st = sqState(h); local M = S.mir[h]; if not M then M = { t = 0, pt = 0 }; S.mir[h] = M end
  M.st = st; M.stT = clock      -- (lane 48) kept for the men module's check (coop_x_men.lua): no reads of its own
  if H.rod then local okR, eR = pcall(C.m82fn.rodTick, S, h, H, st, clock); if not okR then countErr(S, "rodTick", eR) end end   -- (task 82j)
  -- (lane 82, task 82e) this unit's last send-home here has taken effect (it is at home): see the send-home below
  if st.rs == 0 and S.homeT and S.homeT[h] then S.homeDone = S.homeDone or {}; S.homeDone[h] = clock end
  local MH = C.men and C.men.holds and C.men.holds(h)    -- (lane 43) its men are held: no corrective orders below
  -- The host's unit is called up and ours is still at home: call ours up at the same spot (a militia unit raised by any
  -- player fills with men only when it is rallied). Ours is called up but the host's is at home again: nothing here yet.
  -- For this player's own units the watcher goes first: the mirror acts only on a state the watcher has already seen
  -- (S.rsSeen), otherwise it would undo the player's own "send home" or "rally" before it was reported to the host
  -- (seen in session 20: a unit sent home on a friend's copy was called up again at once).
  local seenRs = S.rsSeen and S.rsSeen[h]
  -- (lane 24) A rival lord's retinue is called up and sent home like his militia units (seen: the host's rival A2
  -- called up its militia unit and its retinue against raiders; here the militia unit followed, the retinue stayed at
  -- home with 0 men against the host's 5). The player's own retinue: not in the test saves, left as it was.
  -- (lane 82, task 82m) his own retinue too (Coop.m82ownRet = false: as before): the host's call-up of it with his
  -- militia and its send-home were never mirrored (a friend's player saw his retinue at home while the host's stood
  -- in the field).
  local callable = st.mil or (st.ret and (not S.mine[h] or C.m82ownRet ~= false))
  -- (lane 74) THIS PLAYER'S OWN CALL-UP OR SEND-HOME WAITS FOR ITS ECHO, not for 2 s. The hands-off above ends 2 s after
  -- the order; the host's state that answers it is back after the watcher's scan (0.3 s), the link there, the host's
  -- next state line (0.25 s) and the link back. With a link of 1 s each way that is 2.5 s and more: for the time
  -- between, the host's OLDER state stood against this copy's new one, and the branches below undid the player's own
  -- order (a unit sent home was called up again here and sent home a second time when the host's answer came; a
  -- call-up was sent home and called up again), its men soldiers, villagers and soldiers again within a second, and
  -- the job board's lines for them fell into that. Until the host's state says what the player ordered (or 8 s have
  -- passed, or this copy's unit is no longer in the state he ordered) the mirror does nothing with this unit.
  local Ec = S.rsEcho and S.rsEcho[h]
  if Ec and C.m74echo == false then S.rsEcho[h] = nil; Ec = nil end   -- (test switch, friend console: Coop.m74echo = false is the mirror of before)
  if Ec then
    if H.rs == nil or (H.rs ~= 0) == Ec.out or (st.rs ~= 0) ~= Ec.out or clock - Ec.t > 8.0 then S.rsEcho[h] = nil
    else M.br = "echo"; paceOff(S, h, M); S.stats.rsEchoWait = (S.stats.rsEchoWait or 0) + 1; return end
  end
  if H.rs and H.rs ~= 0 and st.rs == 0 and callable then
    if S.mine[h] and seenRs ~= 0 then return end
    -- (task 82m) a retinue with under 5 equipped men: the game calls it up only in one request with a unit of 5 (see
    -- retHint), so it never goes through the lone call-up below (its "not ready" would deal the militia's recruits
    -- again every 2 s). Up on the host and at home here for 2 s: a fault, logged and counted once a call-up.
    if st.ret and not st.mil and C.m82retHint ~= false then
      local okE, eq = pcall(function() return #sc:GetSquad({ Value = h }).equippedRecruits end)
      if okE and eq < 5 then
        M.br = "retgroup"
        -- it waits in the call-up queue as a hinted entry (milFlush: called up with its lord's units of this tick, or
        -- of a later one while the host's retinue stays up)
        if not C.m82fn.retHas(S, h) and not (S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < 3.0) then
          S.callQ = S.callQ or {}
          local q = S.callQ[h]; if not q then q = { t = clock, hint = true }; S.callQ[h] = q end
          if q.hint then q.H = H end
        end
        if C.m82fn.retHas(S, h) then M.retUpT = nil else M.retUpT = M.retUpT or clock end      -- (its men on their way here: no fault)
        if M.retUpT and clock - M.retUpT > 2.0 and not M.retUpSaid then
          M.retUpSaid = true; S.stats.retLeft = (S.stats.retLeft or 0) + 1
          log("rally: FAULT: retinue %d (%d equipped men) is up on the host (status %d, %d men) and at home here for %.1f s: it was not called up here with its lord's units", h, eq, H.rs, H.n or -1, clock - M.retUpT)
        end
        return
      end
    end
    -- (lane 82, task 82e) the unit's lists first made the host's last lists of it at home (listsBeforeCall), so this
    -- copy's rally calls the host's men, who then walk in as the host's do (a quick call-up after a send-home can come
    -- before listTick dealt again). Test switch (friend): Coop.m82listsCall = false.
    if st.mil then local okB, eB = pcall(listsBeforeCall, S, h, clock); if not okB then countErr(S, "listsBeforeCall", eB) end end
    -- (lane 82, int21: A CALL-UP THIS COPY'S GAME IS NOT READY FOR) the game calls up a militia unit only with 5 men in
    -- the unit's own list of equipped recruits (Squad.equippedRecruits; CanRallySquad, lane U). The lists are equal on
    -- both copies at rest (sq82a: the same 7 and 6 men on both), and a new unit is ready at once on both copies
    -- (ready82a, ready82off). Yet m82f2's friend (5 frames a second) refused a host call-up for 20 s and then left it for
    -- a minute; that refusal's cause was not found (only a friend-only cut of the lists makes the game refuse: ref82a).
    -- Writing the list is not open to Lua (sq82b: equip and unequip leave it as it is). So no try is
    -- spent while the game says it is not ready; it is asked every look, and the unit is called up the look it is
    -- ready. Test switch: Coop.m82canPoll = false (as before: 5 tries, then a minute).
    if C.m82canPoll ~= false then
      local okC, can = pcall(function() return sc:CanRallySquad({ Value = h }) end)
      -- (sq82c) the game's own Region:redistributeMilitiaRecruits() deals the region's recruits out to its militia
      -- units again: after a friend-only cut (assigned 1 and 2, equipped 1 and 2) both units had the host's very lists
      -- back at once (the same 18 and the same 7 and 6 equipped men, by unit id). Asked when this copy's game is not
      -- ready, at most every 2 s, then asked again in the same look. Test switch: Coop.m82redist = false.
      if okC and can == false and C.m82redist ~= false and clock - (M.redistT or 0) >= 2.0 then
        M.redistT = clock
        local okR = pcall(function() sc:GetSquad({ Value = h }).ownerPawn:getClosestOwnedRegion():redistributeMilitiaRecruits() end)
        S.stats.milRedist = (S.stats.milRedist or 0) + 1
        local okC2, can2 = pcall(function() return sc:CanRallySquad({ Value = h }) end)
        log("rally: unit %d not ready here for the host's call-up: its region's recruits dealt out again (%s): %s", h, okR and "the game's own call" or "the call failed", (okC2 and can2) and "ready now" or "still not ready")
        if okC2 then can = can2 end
        if can == true then S.stats.milRedistOk = (S.stats.milRedistOk or 0) + 1 end
      end
      if okC and can == false then
        if not M.notReadyT then
          M.notReadyT = clock; S.stats.rallyNotReady = (S.stats.rallyNotReady or 0) + 1
          local why = {}; pcall(function() local r = {}; sc:isSkillAvailableForSquad({ Value = h }, 11, r); for i = 1, #r do why[#why + 1] = un(r[i]):ToString() end end)
          log("rally: unit %d is called up on the host; this copy's game is not ready for it (%s): called up the look it is", h, #why > 0 and table.concat(why, ",") or "no reason given")
        end
        return
      end
      if okC and can == true and M.notReadyT then
        log("rally: unit %d is ready here %.1f s after the host's call-up was held: called up now", h, clock - M.notReadyT)
        S.stats.rallyReadyLate = (S.stats.rallyReadyLate or 0) + 1
        M.notReadyT = nil; M.rallyN = 0; M.rallyWait = nil
        if S.rallyT then S.rallyT[h] = nil end          -- no spacing after a wait
      end
    end
    -- (lane 24) A call-up this copy's game refuses (lane 20 F4: tried every 5 s for minutes, the unit stayed at home)
    -- is tried at most 6 times in a row; then the game's own reason is logged once and the unit is left alone for a
    -- minute (the daily comparison still sees a difference that lasts).
    if M.rallyN and M.rallyN >= 6 then
      if clock - (M.rallyWait or 0) < 60.0 then return end
      M.rallyN = 0
    end
    -- (lane 82, task 82j) not while this copy's day is behind the host's (the unit's stamp: C.m82fn.dayWait)
    do local okW, wait = pcall(C.m82fn.dayWait, S, h, H, clock); if not okW then countErr(S, "dayWait", wait) elseif wait then M.br = "day"; return end end
    -- (lane 52, round 3) the first three tries 2 s apart (a call-up that did not take heals in 2 to 4 s; it was 5 s a
    -- try. y1: 20 call-ups of 20 took at the first try, the unit called up 0.3 to 0.5 s after the host's), then 5 s
    if not (S.rallyT and S.rallyT[h] and clock - S.rallyT[h] < (((M.rallyN or 0) < 3) and 2.0 or 5.0)) then
      if (M.rallyN or 0) >= 5 then
        M.rallyN = 6; M.rallyWait = clock
        local why = {}; pcall(function() local r = {}; sc:isSkillAvailableForSquad({ Value = h }, 11, r); for i = 1, #r do why[#why + 1] = un(r[i]):ToString() end end)
        log("rally: unit %d is called up on the host but this copy's game does not take the call-up (%d tries; the game says: %s): left for a minute", h, M.rallyN - 1, #why > 0 and table.concat(why, ",") or "no reason given")
        S.stats.rallyRefused = (S.stats.rallyRefused or 0) + 1
      -- a try counts only when the call-up was really given (rallyLocal returns false while the helper is busy)
      elseif C.m82batch ~= false then                -- (lane 82, int8) queued: called up with the lord's others (milFlush)
        S.callQ = S.callQ or {}
        local q = S.callQ[h]; if not q then q = { t = clock }; S.callQ[h] = q end
        q.H = H
      elseif rallyLocal(h, (H.tx ~= 0 and H.tx) or H.cx, (H.ty ~= 0 and H.ty) or H.cy, H.tz) then M.rallyN = (M.rallyN or 0) + 1 end
    end
    return
  end
  if st.rs ~= 0 or H.rs == 0 then M.rallyN = nil; M.notReadyT = nil; M.retUpT = nil; M.retUpSaid = nil end
  if H.rs == 0 and st.rs ~= 0 and st.mil and S.mine[h] and (seenRs == nil or seenRs == 0) then return end
  -- The 5 s spacing keeps the mirror from asking again while the game takes a send-home (the unit's status is 0 a
  -- third of a second after the call; the watcher reads a fall within 5 s of it as the mod's own). (lane 82, task 82e:
  -- A SECOND SEND-HOME WITHIN 5 S) once this copy saw the unit at home after that send-home, the unit is up again by a
  -- new call-up, and the host's next send-home goes at once instead of waiting out the 5 s. dbl82b, switch off: A2's
  -- retinue sent home on the host, called up 0.8 s later and sent home again 1.0 s after that stayed up here 3.4 s
  -- after the host's was home; switch on: A2's militia, sent home by the host's AI and 2.8 s later by the host again
  -- with a call-up between, went home here 0.14 s after the host's (homeAgain 1). Every lord's units.
  -- Test switch: Coop.m82homeAgain = false (as before).
  local spaced = S.homeT and S.homeT[h] and clock - S.homeT[h] < 5.0
  local again = spaced and C.m82homeAgain ~= false and S.homeDone and S.homeDone[h] and S.homeDone[h] > S.homeT[h]
  -- (lane 82, task 82h) with SQJOIN a unit can be up here with no man in it (its men held: the host had none yet, or
  -- sent it home before they came): held82b, A2's militia up here with 0 men for 7 s while the host's was home, its held
  -- men still "being rallied" with their kit. The game's own send-home of it clears them (held82b: their flag and kit
  -- as before the call-up). Test switch (friend): Coop.m82homeEmpty = false (only a unit with men, as before).
  local emptyOk = st.n == 0 and C.m82homeEmpty ~= false and S.sqj and S.sqj.on
  -- (task 82o) not a ruled retinue the host is filling (its line reads status 0 with men, or its hint is live): a
  -- send-home and a mixed re-call inside this copy's home hold left it home here (design_m82_o.txt 3.6)
  if H.rs == 0 and st.rs ~= 0 and callable and (st.n > 0 or emptyOk) and (not spaced or again) and not C.m82fn.retKeep(S, h, H, clock) then
    if again then S.stats.homeAgain = (S.stats.homeAgain or 0) + 1 end
    S.homeT = S.homeT or {}; S.homeT[h] = clock
    -- (lane 82, int8) queued: sent home after the host's line, with every unit the same line sends home (milFlush). The
    -- host's AI and its player send a lord's units home together (m82d: the host's 13 men to 0 in one frame); sent
    -- home here one entry at a time they went 0.4 s apart (7 for that time, a count the host never had)
    if C.m82batch ~= false then S.homeQ = S.homeQ or {}; S.homeQ[h] = S.homeQ[h] or clock; return end
    pcall(function() sc:RequestDisbandSquad({ Value = h }) end); S.stats.sentHome = (S.stats.sentHome or 0) + 1
    log("rally: unit %d went home on the host: sent home here", h)
    return
  end
  -- (lane 82, task 82d) THE READY STATE (Squad.rallyingStatus: 1 rallying, 2 ready). The game takes a unit from 1 to 2
  -- only in its own kit path (SMUnit::equipMilitaryEquipment: a man who took his kit joins, and the unit's men count
  -- equals its equipped list's) and when a man leaves it (the same test). Here the host's men come in by the names step
  -- below (turnToSoldierJoinSquad, which runs no test), and this copy's equipped list drifts from the host's, so this
  -- copy's unit stayed rallying while the host's was ready (rc29c: 114 s; rep82s: 15 of 18 call-ups, the other 3 at 2
  -- up to 1.0 s BEFORE the host; 0.2.8's r028b: A2's retinue 11 of 12). A player sees it on the army card: the
  -- rallying badge and no morale and fatigue bars, where the host's card shows them; and the game runs the unit's
  -- rallying update (its line re-formed at the rally spot), gives no health back. Both up and the status differs:
  -- this copy's is set to the host's (native RALLYST, coop_rallyst.h: one byte, through the game's own squad lookup;
  -- design_m82_ready.txt). Every lord's militia unit and retinue, the player's own too (no player action sets 1 or 2:
  -- the host's game decides it). At most every 0.25 s a unit. Test switch (friend): Coop.m82rsSet = false (as before).
  if H.rs and H.rs ~= st.rs and (H.rs == 1 or H.rs == 2) and (st.rs == 1 or st.rs == 2) and (st.mil or st.ret)
     and C.m82rsSet ~= false and C.patch and C.patch.rallySet and clock - (M.rsSetT or 0) >= 0.25 then
    M.rsSetT = clock
    local was = st.rs
    local okW, r = C.patch.rallySet(h, was, H.rs)
    if okW then
      S.stats.rsSet = (S.stats.rsSet or 0) + 1; st.rs = H.rs; M.rsSetWhy = nil
      log("rally: unit %d ready state %d -> %d here (the host's): %s", h, was, H.rs, tostring(r))
    else
      S.stats.rsSetFail = (S.stats.rsSetFail or 0) + 1
      if M.rsSetWhy ~= r then M.rsSetWhy = r; log("rally: unit %d ready state %d here, %d on the host: not set (%s)", h, was, H.rs, tostring(r)) end
    end
  end
  -- A called-up militia unit takes its men from its lord's own villagers, and those are each copy's own: a rival
  -- lord's town differs between copies (lane 24, from the five-copy run: residents 155 against 144, the rival's two
  -- units filled with 95 men on the host against 90 and 82, then a resync). The stand-in below never fits a militia
  -- unit (it is a full template squad: 32 men against the host's 36, made again every 3 s, 47 times on one friend).
  -- So a militia unit follows the host's head count with the game's own calls: a man too many leaves the unit alive
  -- (SMUnit:removeFromSquad, he goes home), a man too few is a free recruit of the lord's region who joins it
  -- (SMUnit:turnToSoldierJoinSquad). Only for other lords' units: the player's villagers are the same people on every
  -- copy, and the player's unit filled alike on both copies in every call-up lane 24 made.
  -- (not in a fight: deaths in a fight are the host's D lines; a count read between a death and its D line is not a
  -- difference to fix, and in lane 24's battle against the rival such fixes left the friend's unit 4 men short for a while)
  -- (round 2) the host named the men (MT): the men here that the host's unit does not have leave it alive
  -- (removeFromSquad), and the host's men that are free here join it (turnToSoldierJoinSquad); then the count rule
  -- below finds nothing left to do. At most 40 changes every 0.5 s (lane 48, round 4; was 8 every 2 s); never in a fight.
  -- (lane 82, int8) the player's own unit too, but only when this copy's mirror called it up (its rally newer than the
  -- player's last order on it): a call-up the player made here is his, and is not stripped while the host's muster is behind
  local ownByMirror = S.mine[h] and C.m82own ~= false and S.rallyT and S.rallyT[h] and not (S.localOrderT[h] and S.localOrderT[h] >= S.rallyT[h])
  -- (lane 82, task 82g item 3) AND THE PLAYER'S OWN CALL-UP MADE HERE, ONCE THE HOST HAS IT: its echo came (the host's unit
  -- up as he ordered) and the host's names of the unit came after his last order. A man of his call-up who did not come
  -- in here was left out for good before (cln82b: one of six for 13.6 s and 11 s, cln82c: one of seven for 4.2 s, the
  -- host's unit full): the names step takes him in as for the host's call-ups. Before the echo nothing is stripped
  -- (the host's muster not yet there). Test switch (friend): Coop.m82ownCall = false (as before).
  local ownCall = S.mine[h] and not ownByMirror and C.m82ownCall ~= false and S.localOrderT[h] and not (S.rsEcho and S.rsEcho[h])
                  and S.hostTokT and S.hostTokT[h] and S.hostTokT[h] > S.localOrderT[h]
  local named = not C.m38off and st.mil and (not S.mine[h] or ownByMirror or ownCall) and S.hostToks and S.hostToks[h]
  if named and H.rs ~= 0 and st.rs ~= 0 and not st.eng and not H.eng and clock - (M.tokLookT or 0) >= 0.5 then   -- (lane 48, round 4: was 2 s and 8 changes: a muster of 36 took 10-25 s to match)
    M.tokLookT = clock
    local want = S.hostToks[h]; local nWant = 0; for _ in pairs(want) do nWant = nWant + 1 end
    local inSquad = aliveList(h); local here = {}
    for _, e in ipairs(inSquad) do here[e.tok] = "squad" end
    local okR, recruits = pcall(function() return sc:GetSquad({ Value = h }).ownerPawn:getClosestOwnedRegion():getAllAvailableRecruits(false) end)
    local free = {}
    if okR and recruits then local n = #recruits; for i = 1, n do local u = un(recruits[i]); if valid(u) then local tk = soldierTok(u); if tk ~= "-" and not here[tk] then here[tk] = "free"; free[tk] = u end end end end
    -- (lane 52, round 3) a named man who is not in that list: looked for among the recruits "not disbanded" too
    -- (getAllAvailableRecruits(true)). w1, w2 (probes/mus52.lua): the friend's unit stayed 1 or 2 men short of the
    -- host's for the whole muster (29 of 30, 34 and 35 of 36), every missing man was in this second list and in no
    -- other, and the count rule's stand-in for him was taken out again by name every 10 s (milNamed 1 to 6).
    -- (lane 52, round 3, second helper) A man taken from that second list joins the unit as he is: a villager in his
    -- work clothes. turnToSoldierJoinSquad puts him in the unit's list but does not arm him (the game's own call-up
    -- had not reached him yet, and passes him by once he is in the unit). p1, probes/mus52b.lua: 5 of the 6 men taken
    -- that way had att 1, def 0, block 0, meleeTraining 0, no spear and no shield, the animation set "work" (the
    -- others: 4 / 6 / 8, training 1, "combat"), and stood: at the muster's end 4 of them were 5.6 to 28.5 m from
    -- their places for the whole stand while the 25 others were within 0.8 m; that is the unit's centre 2.7 m off
    -- (x1, x2, x5: 2.4, 2.1 and 3.3 m for 60 to 90 s, with 4 or 5 such men each; x3, x4 had 2). So for 30 s after
    -- such a man was taken, every man of the unit who is not in a soldier's animation mode gets what a soldier of
    -- the unit has: his training, the same things in his hands and on his body (the game's own equip), the mode and
    -- the animation set. In p1 a man given these by hand had 4 / 6 / 8 at once and kept the set.
    if M.lateT and clock - M.lateT < 30.0 and C.m52whole ~= false then   -- (test switch, friend console: Coop.m52whole = false)
      local ref
      for _, e in ipairs(inSquad) do
        if valid(e.u) then local okM, md, df = pcall(function() return e.u.animMode, e.u.def end); if okM and md == 1 and (df or 0) > 0 then ref = e.u; break end end
      end
      if ref then
        local okF, rt, rset, rids = pcall(function() local ids = {}; for s = 1, 11 do ids[s] = ref:GetEquippedID(s) end; return ref.meleeTraining, ref.currentAnimset:ToString(), ids end)
        if okF and rids and rset and rset ~= "" then
          for _, e in ipairs(inSquad) do
            if valid(e.u) then
              local okM, md = pcall(function() return e.u.animMode end)
              if okM and md == 0 then
                -- (lane 73) through coop_x_men.lua's armLate: the animation TABLE, the set and the mode together, and only
                -- when the table is the game's own for that set (a friend's copy closed after the set name alone was
                -- written: lane 67, r1). A man it does not arm stays as he is and is asked again on the next pass.
                local arm = C.men and C.men.armLate
                local okW, did, n, how = pcall(function() if not arm then return false, 0, "no men module" end; return arm(S, e.u, ref, rt, rset, rids) end)
                if not okW then how = "FAILED: " .. tostring(did); did = false end
                if did then S.stats.milWhole = (S.stats.milWhole or 0) + 1 end
                M.armSaid = M.armSaid or {}                       -- one line per man and result (also when he waits)
                local key = tostring(e.tok) .. "|" .. tostring(how)
                if not M.armSaid[key] then
                  M.armSaid[key] = true
                  local okA, ad = pcall(function() return e.u:GetAddress() end)
                  log("mirror: militia squad %d: %s (unit %X) joined as a villager: %s (%d things, set %s): %s", h, tostring(e.tok), okA and math.tointeger(ad) or 0, did and "armed as the unit's men are" or "NOT armed", tonumber(n) or 0, rset, tostring(how))
                end
              end
            end
          end
        end
      end
    end
    local late = {}
    local short = false; for tk in pairs(want) do if not here[tk] then short = true; break end end
    if short and C.m52mil ~= false then   -- (test switch, friend console: Coop.m52mil = false)
      local okR2, rec2 = pcall(function() return sc:GetSquad({ Value = h }).ownerPawn:getClosestOwnedRegion():getAllAvailableRecruits(true) end)
      if okR2 and rec2 then local n = #rec2; for i = 1, n do local u = un(rec2[i]); if valid(u) then local tk = soldierTok(u); if tk ~= "-" and want[tk] and not here[tk] then here[tk] = "free"; free[tk] = u; late[tk] = true; S.stats.milLate = (S.stats.milLate or 0) + 1 end end end end
    end
    local matched = 0; for tk in pairs(want) do if here[tk] then matched = matched + 1 end end
    -- only when this copy has at least three in four of the host's men (in the unit or free): marks that do not
    -- match (other villagers on this copy) would strip the unit and never fill it
    if C.m82fn.jsRuled(S, h) then                     -- (task 82n) the join step's unit: only the arming above is done here
    elseif nWant > 0 and matched * 4 >= nWant * 3 then
      local moved = 0
      local outs, ins = {}, {}      -- (lane 52, round 3) who left and who joined by name, logged (a few lines a call-up)
      -- (lane 82, int8, m82r) the names come with the host's full list (4 a second), its head count with every state line
      -- (20 a second): a man not named takes leave only while this unit has more men than the host's count now, or
      -- after he stayed unnamed for 1 s (the host's names behind its own unit: out and back in 0.2 s later, m82r)
      M.unnamedT = M.unnamedT or {}
      -- (int19, m82z5) the named men about to join count too: 8 here, the host's 8 named and one of them free here, so
      -- the unnamed one leaves in the same step (it stayed, and the unit showed 9 while the host had 8)
      local nIn = 0; if C.m82inCount ~= false then for tk in pairs(want) do if free[tk] then nIn = nIn + 1 end end end
      local over = (C.m82batch ~= false) and math.max(0, #inSquad + nIn - (tonumber(H.n) or #inSquad)) or #inSquad
      if nIn > 0 and C.m82batch ~= false and #inSquad - (tonumber(H.n) or #inSquad) < over then S.stats.milInCount = (S.stats.milInCount or 0) + 1 end
      -- (lane 82, task 82f) NEVER THE UNIT'S LAST MAN BEFORE THE HOST'S MEN HAVE JOINED: the game sends a unit home when
      -- its last man leaves it. rep82g: at a repeat call-up this copy's game filled unit 1618 with 6 of its own men, all
      -- 6 were taken out by name first, the unit went home, the host's 6 joined it there, and it stayed home with them
      -- 20.6 s while the host's was up and then home. That man leaves after the joins below, in this same look.
      -- Test switch: Coop.m82keepLast = false (as before).
      local left, deferred, joined = #inSquad, {}, 0
      -- (lane 82, task 82e) A MAN OF THE HOST'S CALL-UP WHO JOINED HERE FIRST STAYS. With this copy's lists the host's
      -- (listTick) its rally calls the host's men, and one of them can join here before the host's unit has him (lst82b:
      -- in 3 of 4 call-ups of unit 617, named by the host 0.4 to 0.5 s later). Taken out, he lost his place in both lists
      -- and his kit (RemoveUnitFromSquad), and the card read 7/5 against the host's 7/7 for the rest of the call-up (22 s).
      -- So a man here whom the host called for this unit (its list while up, ML) stays up to 3 s unnamed, and while one
      -- stays the host's named men join here only as far as the host's head count goes (one more for each the host adds).
      -- Test switch (friend): Coop.m82early = false (as before).
      -- (task 82f) the 3 s are game time at speed 4: at speed 1 the host's man came 4.3 s after this copy's (lst82i: 3.Ulrich
      -- taken out at 3.2 s, his lists cleared, the card 7/6 against the host's 7/7 for the rest of the call-up, 16.3 s); the
      -- time kept is 3 s times 4 over the game speed (at least 3 s, at most 12)
      local spd = 4.0; pcall(function() spd = tonumber(S.eng.gameSpeed) or 4.0 end)
      local keepFor = math.min(12.0, math.max(3.0, 3.0 * 4.0 / math.max(spd, 0.25)))
      local called, keptEarly = {}, {}
      local HL = S.hostLists and S.hostLists[h]
      if C.m82early ~= false and HL and HL.rs ~= 0 then for _, m in ipairs(HL.a) do called[m] = true end end
      for _, e in ipairs(inSquad) do
        if not want[e.tok] then
          M.unnamedT[e.tok] = M.unnamedT[e.tok] or clock
          local early = called[e.tok] and clock - M.unnamedT[e.tok] < keepFor
          if early then keptEarly[#keptEarly + 1] = e.tok end
          local due = not early and (over > 0 or clock - M.unnamedT[e.tok] >= 1.0)
          if due and moved < 40 and valid(e.u) then
            if left <= 1 and nIn > 0 and C.m82keepLast ~= false then deferred[#deferred + 1] = e
            elseif pcall(function() e.u:removeFromSquad() end) then moved = moved + 1; outs[#outs + 1] = e.tok; over = over - 1; M.unnamedT[e.tok] = nil; left = left - 1 end
          end
        else M.unnamedT[e.tok] = nil end
      end
      local room = #keptEarly > 0 and math.max(0, (tonumber(H.n) or left) - left) or nil
      if #keptEarly > 0 then
        S.stats.milEarly = (S.stats.milEarly or 0) + 1
        M.earlySaid = M.earlySaid or {}
        local key = table.concat(keptEarly, ",")
        if not M.earlySaid[key] and (M.earlyN or 0) < 40 then M.earlySaid[key] = true; M.earlyN = (M.earlyN or 0) + 1
          log("mirror: militia squad %d: %s joined here before the host named %s (called up on the host): kept; the host's named men join up to its count (room %d)", h, key, #keptEarly > 1 and "them" or "him", room) end
      end
      for tk in pairs(want) do if moved >= 40 or (room and joined >= room) then break end; local u = free[tk]
        if u and valid(u) and pcall(function() u:turnToSoldierJoinSquad({ Value = h }) end) then
          joined = joined + 1
          moved = moved + 1; ins[#ins + 1] = (late[tk] and "late:" or "") .. tk
          if late[tk] then M.lateT = clock end
          -- (lane 52, round 3) the men module puts him where the host's man of that mark is, when nobody sees it
          if C.men and C.men.joined then pcall(C.men.joined, S, h, tk, u) end
        end
      end
      -- (task 82f) the last man held back above leaves now that the host's men are in (if none joined, he stays)
      for _, e in ipairs(deferred) do
        if joined > 0 and valid(e.u) and pcall(function() e.u:removeFromSquad() end) then
          moved = moved + 1; outs[#outs + 1] = e.tok; M.unnamedT[e.tok] = nil; S.stats.milKeepLast = (S.stats.milKeepLast or 0) + 1
        end
      end
      if moved > 0 then M.tokT = clock; touch(h); S.stats.milNamed = (S.stats.milNamed or 0) + moved; mtr(h, "named" .. moved)
        if (M.namedSaid or 0) < 40 then M.namedSaid = (M.namedSaid or 0) + 1; log("mirror: militia squad %d by name (host names %d, here %d): out %s; in %s", h, nWant, #inSquad, #outs > 0 and table.concat(outs, ",") or "-", #ins > 0 and table.concat(ins, ",") or "-") end
      end
    elseif not M.tokSaid then
      M.tokSaid = true; log("mirror: militia unit %d of another lord: %d of the host's %d men found here by name: left to the count rule", h, matched, nWant)
    end
    S.stats.milMatched = matched; S.stats.milWanted = nWant
  end
  if st.mil and not S.mine[h] and H.rs ~= 0 and st.rs ~= 0 and st.n ~= H.n and not st.eng and not H.eng and not (named and M.tokT and clock - M.tokT < 10.0) then
    M.milT = M.milT or clock
    if clock - M.milT >= 3.0 and clock - (M.milDo or 0) >= 3.0 then
      M.milDo = clock; touch(h)
      C.milFollow(h, st, H)
    end
  else M.milT = nil end
  -- A unit with no soldiers takes no orders: a move order on an empty militia unit crashed the game (session 20).
  if st.n == 0 then M.br = "empty"; return end
  if S.mine[h] then   -- never act on a change the watcher has not looked at yet: it may be the player's own fresh order
    local k = S.known[h]
    if not k or k.tgt ~= st.tgt or far(k.tx, k.ty, st.tx, st.ty, 30) or k.push ~= st.push or k.skKey ~= st.skKey then
      -- (round 2) a standing squad gets its men's own speed back here too (s20: 13 men kept 0.97 of theirs)
      M.br = "unseen"; if M.paceF and not (st.eng or (M.vx and math.sqrt(M.vx * M.vx + M.vy * M.vy) > 50)) then paceOff(S, h, M) end; return
    end
  end
  local target = { X = H.tx, Y = H.ty, Z = H.tz }
  local where = { X = H.cx, Y = H.cy, Z = H.tz }      -- where the host's squad stands right now
  if H.ctl == FLEEING then
    M.br = "flee"; if not M.routed then mtr(h, "rout") end; M.via = nil
    -- The host's squad routs. With the native piece (coop_patch) the game's own rout is started here, so the squad
    -- really flees (card says so, it runs to its own retreat point). Without it the rout is imitated: stop, then keep
    -- running after the host's squad.
    --   status: imitation proven on two copies (README session 12); native rout: see README session 17
    if not M.routed then
      M.routed = true; M.t = clock; touch(h)
      M.native = false
      if C.patch and C.patch.fn and st.ctl ~= FLEEING then local okN, r = pcall(C.patch.rout, h); M.native = okN and r == true end
      if M.native then S.stats.nativeRouts = (S.stats.nativeRouts or 0) + 1
      else
        sc:SetSkillActive({ Value = h }, HALT, true, true)
        later(0.08, function() if sqValid(h) then doMove(h, where); sc:SetSkillActive({ Value = h }, SPRINT, true, true) end end)
      end
      S.stats.routs = (S.stats.routs or 0) + 1
    elseif not M.native and clock - M.t >= 2.0 and far(st.cx, st.cy, H.cx, H.cy, 600) then M.t = clock; touch(h); doMove(h, where)
    -- (lane 52, round 3) the game's own rout here ended while the host's squad still routs (w1: 8 s early, this copy's
    -- retreat point was nearer): started again, at most once a second, so the squad's state is the host's (its men
    -- keep the host's men's places through the men module meanwhile)
    elseif M.native and st.ctl ~= FLEEING and clock - M.t >= 1.0 and C.patch and C.patch.fn and C.m52rout ~= false then
      M.t = clock; touch(h); local okN, r = pcall(C.patch.rout, h)
      S.stats.reRouts = (S.stats.reRouts or 0) + 1; mtr(h, (okN and r == true) and "rerout" or "reroutfail")
    end
    -- (lane 38) the game's own rout on both copies: the friend's routed squad ran 7 to 12 m behind the host's (s3, the
    -- link's delay at a sprint): its men's pace closes it
    if not C.m38off and M.native and st.ctl == FLEEING then place38(S, h, M, H, st, clock, true) else paceOff(S, h, M) end
    -- the host stays the referee for head counts while the squad routs (session 17: the host's last fleeing bandits
    -- died, this copy kept four of them running for ever because the count rule below was skipped for routing squads)
    if st.n == H.n then M.matched = true; M.nT = nil
    elseif st.n > H.n and M.matched and not st.mil then C.m82fn.trim(S, h, M, st, H, clock)   -- (task 82g item 4b)
    end
    return
  end
  -- the host's squad no longer routs: if ours still does (native rout), bring it back the game's own way
  if M.routed and st.ctl == FLEEING and C.patch and C.patch.fn then pcall(C.patch.reform, h) end
  M.routed = false
  -- (lane 32) A bandit camp's squad holds its camp (Control 4, encamped) and takes no move or attack order. On the
  -- host the bandits' own decision lets go of the camp (Control 4 -> 0) when they march out to meet an attacker; on a
  -- friend enemies decide nothing (disableAI), so its brigands stayed in camp while the host's fought 170 m away
  -- (lane 24 R4a). The release is the game's own reformSquad (native REFORM: it sets Control 0); the mirror's orders
  -- below then move the squad where the host's is. At most 3 tries, then a minute's wait (a REFORM that does nothing
  -- is not called every 2 s for ever). lanes/lane_s21_32/report.txt item 1.
  if H.ctl ~= ENCAMPED and st.ctl == ENCAMPED then
    if clock - (M.campT or 0) >= ((M.campN or 0) >= 3 and 60.0 or 2.0) then
      if (M.campN or 0) >= 3 then M.campN = 0 end
      M.campT = clock; M.campN = (M.campN or 0) + 1; touch(h)
      local ok, r, why = pcall(function() return C.patch and C.patch.release and C.patch.release(h) end)
      local now = -1; pcall(function() now = sc:GetSquad({ Value = h }).Control end)
      S.stats.campRelease = (S.stats.campRelease or 0) + 1; mtr(h, "release")
      if S.stats.campRelease <= 20 then log("mirror: squad %d left its camp on the host (Control %d): released here: %s%s, Control now %d", h, H.ctl, ok and tostring(r) or "error ", ok and (why and (" " .. tostring(why)) or "") or tostring(r), now) end
      -- released: the orders below follow in this same tick (sitting s2: the friend's brigands were 30 m behind for 2 s)
      if now ~= ENCAMPED then st = sqState(h) else return end
    else return end
  end
  M.campN = nil
  -- the host is the referee for head counts: if this copy still has more soldiers than the host for 2 s, drop the extra
  -- (only for a squad whose count has matched the host's at least once: a squad that never matched is a different
  --  squad or a different world, and trimming it would kill soldiers for nothing; that needs a reload, not a trim)
  if st.n == H.n then M.matched = true end
  -- The host's squad has clearly more soldiers than ours and it is not the player's own: it was raised or reinforced
  -- on the host (rival lords raise militia; on this copy their decisions are off, so it never happens here).
  -- Stand-in: create a fresh squad of the same type for the same lord where the host's squad stands, point the
  -- host's number at it, and let the head-count rule below trim it to the host's size.
  --   status: not yet run live
  if H.n > st.n + 2 and not S.mine[h] and H.hh and not st.mil and not st.ret then
    M.growT = M.growT or clock
    if clock - M.growT >= 3.0 then
      M.growT = nil
      local s = sc:GetSquad({ Value = h }); local owner = s.ownerPawn; local typ = s.unitType:ToString()
      if valid(owner) and typ ~= "" and typ ~= "None" then
        local co82 = 0; if C.m82co ~= false then co82 = tonumber(s.companyID) or 0 end      -- (task 82t) the company of the squad it replaces
        local lh = S.eng:spawnCompleteUnit(FName(typ), { X = H.cx, Y = H.cy, Z = H.tz }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, owner, co82, 0).Value
        S.modSquadT = os.clock()                             -- (see the speed watcher)
        if lh and lh ~= 0 then
          if S.l2h[h] then S.l2h[h] = nil; removeSafe(h, "replaced by a full squad") end      -- the old one was a stand-in too
          S.h2l[H.hh] = lh; S.l2h[lh] = H.hh; S.mir[lh] = { t = clock, pt = 0, matched = true }; S.pawnsT = 0
          S.stats.standins = (S.stats.standins or 0) + 1
          log("stand-in squad %d (%s) for host squad %d: host has %d soldiers, this copy had %d", lh, typ, H.hh, H.n, st.n)
        end
      end
      return
    end
  else M.growT = nil end
  if st.n > H.n and not M.matched then S.stats.mismatch = (S.stats.mismatch or 0) + 1
  elseif st.n > H.n and not st.mil then C.m82fn.trim(S, h, M, st, H, clock)                   -- (task 82g item 4b)
  else M.nT = nil; if st.n < H.n then S.stats.short = (S.stats.short or 0) + 1 end end
  -- (lane 38) pace and path while both squads march (see "the squad's place on a friend's copy" above)
  local L38 = not C.m38off
  local via = false
  local key = string.format("%.0f|%.0f", H.tx / 100, H.ty / 100)
  if L38 then
    via = place38(S, h, M, H, st, clock, false)
    if H.run then M.run = H.run end
    if H.spd then M.hspd = H.spd end
    if H.face and H.face >= 0 then
      if not M.face or angDiff(M.face, H.face) > 10 then M.faceT0 = clock end      -- since when the host's facing holds
      M.face = H.face; M.len = H.len
    end
    -- (round 2) another lord's militia or retinue (its muster, and its march): its men's mean ground speed is held
    -- to the host's (16th field) through the same per-man Speed as the pace, instead of the pace by place (a muster's
    -- centre is the mean of men walking in from their houses)
    -- only while it musters (its men spread over 30 m along the host's facing): on the march the pace by place
    -- holds it (s10: the retinue's march went from 1.3 / 1.6 / 4.1 / 5.2 m to 6.9 / 29 / 63 / 67 m with this rule on)
    M.muster = (st.mil or st.ret) and not S.mine[h] and (M.len or 0) > 3000
    -- (lane 52, round 3) while the men module holds this squad's men to the host's men's own places at the native pace
    -- rule's pace (C.men.musters: its factor 1 at the place, more when behind), the squad gets no pace from here:
    -- neither the speed matching below nor the pace by place (place38 looks at M.musN). The speed matching held the
    -- MEAN speed to the host's, so a squad that was behind stayed behind (h2: 9.5 m; the retinue 10 m in k2-k4).
    M.musN = C.men and C.men.musters and C.men.musters(h) or false
    if M.musN then
      if M.paceF then paceOff(S, h, M); M.musT = nil; S.stats.musterNative = (S.stats.musterNative or 0) + 1; mtr(h, "musnative") end
    elseif M.muster and M.hspd and not H.eng and not st.eng and H.ctl == 0 then
      local okF, fs = pcall(function() local arr = sc:GetSquad({ Value = h }).unitArr; local t, m = 0, 0; for i = 1, #arr do local u = un(arr[i]); if valid(u) then t = t + (tonumber(u.realSpeed) or 0); m = m + 1 end end; return m > 0 and t / m or 0 end)
      if okF and fs > 1.0 and M.hspd >= 0 and clock - (M.musT or 0) > 0.5 then
        local f0 = M.paceF or 1.0
        local f = math.max(0.25, math.min(PACE_MAX, f0 * math.max(0.2, M.hspd) / fs))
        if math.abs(f - f0) >= 0.03 then paceSet(S, h, M, f); M.musT = clock; S.stats.musterPace = (S.stats.musterPace or 0) + 1; if not M.musSaid then M.musSaid = true; mtr(h, string.format("muster%.2f", f)) end end
      end
    end
    if (st.mil or st.ret) and not S.mine[h] and (H.eng or st.eng or H.ctl ~= 0) and M.musT then paceOff(S, h, M); M.musT = nil end
    if M.lastKey ~= key then M.lastKey = key; M.keyT = clock end      -- when the host's target place last changed
    -- the host's men walk and these run (no sprint order on either; not in a fight): these walk too
    if M.run == 0 and not H.eng and not st.eng and H.ctl == 0 and clock - (M.runT or 0) > 1.0 then
      local spr = false; for _, k in ipairs(H.sk or {}) do if k == SPRINT then spr = true end end
      if not spr then
        local n = 0
        pcall(function() local arr = sc:GetSquad({ Value = h }).unitArr; for i = 1, #arr do local u = un(arr[i]); if valid(u) and u.sprintMode then u.sprintMode = false; n = n + 1 end end end)
        if n > 0 then M.runT = clock; S.stats.walkSet = (S.stats.walkSet or 0) + 1; mtr(h, "walkmen" .. n) end
      end
    end
    -- and the other way: the host's men run (a charge from far, its men's own sprintMode, no sprint order) and these
    -- walk: these run (s16: the friend's militia walked a 300 m charge the host's ran, 430 m behind at the end)
    if M.run == 1 and not H.eng and not st.eng and H.ctl == 0 and clock - (M.runT or 0) > 1.0 then
      local n = 0
      pcall(function() local arr = sc:GetSquad({ Value = h }).unitArr; for i = 1, #arr do local u = un(arr[i]); if valid(u) and not u.sprintMode and (tonumber(u.realSpeed) or 0) > 0.5 then u.sprintMode = true; n = n + 1 end end end)
      if n > 0 then M.runT = clock; S.stats.runSet = (S.stats.runSet or 0) + 1; mtr(h, "runmen" .. n) end
    end
    -- the branch below changes (the fight or the attack ended on the host): its next order goes at once, not after the
    -- 4 s wait for a repeated target (s4: the friend's company stayed in its fight 4 s after the host's had left it)
    local br = H.eng and "eng" or (H.tgt ~= 0 and "tgt" or "move")
    if M.lastBr and M.lastBr ~= br then M.key = nil; M.t = math.min(M.t or 0, clock - 1.0) end
    M.lastBr = br
  end
  -- (round 2) this copy's squad is still in its own melee while the host's has left its fight (it walks on, or
  -- stands elsewhere) more than 6 m away for 1.5 s (s10: the militia 135 m off for a minute, held by its melee here):
  -- out of the melee, to the host's place
  local outMelee = false
  if L38 and st.eng and not H.eng and H.ctl ~= FLEEING and math.sqrt((st.cx - H.cx) ^ 2 + (st.cy - H.cy) ^ 2) > 800 then M.engOffT = M.engOffT or clock else M.engOffT = nil end
  if M.engOffT and clock - M.engOffT >= 1.5 and clock - M.t >= 3.0 and clock - (M.outT or -100) >= 10.0 and not MH then
    M.t = clock; M.outT = clock; M.engOffT = nil; outMelee = true; touch(h); moveOrder(h, where); S.stats.outMelee = (S.stats.outMelee or 0) + 1; mtr(h, "outmelee")
  end
  if not H.eng then M.engX = nil end
  if via then M.br = "via"
  elseif outMelee then M.br = "outmelee"
  elseif H.eng then                  -- the host's squad is in a fight: stand where it stands, and close in if this copy is not fighting yet
    M.br = "eng"
    -- once this copy's squad is fighting too, leave it alone unless it is far off (a move would pull it out of the fight)
    -- (round 2) both fighting and this copy's squad more than 6 m off the host's for 1.5 s (the host's squad followed
    -- its enemy, s9: the company 60 m away while the friend's stayed in its own melee): it goes where the host's is
    -- (the move takes it out of this copy's melee; nobody dies here anyway: NOKILL) and closes in again below
    -- (round 2) only when the host's squad has MOVED more than 12 m since its fight began (it followed its enemy) and
    -- this copy's is more than 6 m from it; at most once in 10 s. Two copies' melees sit 5-9 m apart by themselves, and
    -- a hold on that alone gave 104 regroup orders in one sitting (s10), a stutter.
    if not M.engX then M.engX, M.engY = H.cx, H.cy end
    local engFar = false
    if L38 and st.eng and math.sqrt((H.cx - M.engX) ^ 2 + (H.cy - M.engY) ^ 2) > 1200 and math.sqrt((st.cx - H.cx) ^ 2 + (st.cy - H.cy) ^ 2) > 600 then
      M.engFarT = M.engFarT or clock; engFar = clock - M.engFarT >= 1.5 and clock - (M.engMoveT or -100) >= 10.0
    else M.engFarT = nil end
    if (engFar or far(st.cx, st.cy, H.cx, H.cy, st.eng and 2000 or 500)) and clock - M.t >= 2.0 and not MH then
      M.t = clock; M.engFarT = nil; touch(h)
      if engFar then M.engMoveT = clock; M.engX, M.engY = H.cx, H.cy end
      if L38 then moveOrder(h, where) else doMove(h, where) end; S.stats.regroup = (S.stats.regroup or 0) + 1; mtr(h, "regroup")
    -- close in only when the host's two squads are in contact (within 8 m): archers that shoot from a distance stay put
    elseif not st.eng and H.tgt ~= 0 and sqValid(H.tgt) and S.host[H.tgt] and not far(H.cx, H.cy, S.host[H.tgt].cx, S.host[H.tgt].cy, 800) and clock - M.t >= 1.5 then M.t = clock; touch(h); if L38 then C.attackAim = { X = H.tx, Y = H.ty } end; attackOrder(h, H.tgt); C.attackAim = nil; M.atkH, M.atkT = H.tgt, clock; S.stats.closein = (S.stats.closein or 0) + 1; mtr(h, "closein") end
  elseif H.tgt ~= 0 then             -- the host's squad is marching on another squad
    M.br = "tgt"
    -- (lane 38) the host's squad stands with a target (archers shooting, or its target routs and the game holds it)
    -- and this copy's is elsewhere: it goes to the host's place, and it does not chase a routing target the host's
    -- does not chase (s6: the friend's archers ran 540 m after the rival's routing retinue, the host's stood)
    local hostStill = L38 and hostStill(M, H)
    local tgtFlees = S.host[H.tgt] and S.host[H.tgt].ctl == FLEEING
    local dist = math.sqrt((st.cx - H.cx) ^ 2 + (st.cy - H.cy) ^ 2)
    -- (round 2) both march on the same target squad and this copy's squad walks more than 4 m beside the host's
    -- track for 2 s (s14: 4-9 m across for a minute, each copy charging another man of the camp): the attack is given
    -- again, aimed at the host's TargetLocation. An attack order re-aims the charge, it does not stop it (the game
    -- itself re-aims every half second). At most once in 5 s.
    local reaim = false
    if L38 and not st.eng and st.tgt == H.tgt and not hostStill then
      if trackDist(M, st.cx, st.cy) > 400 then M.raT = M.raT or clock else M.raT = nil end
      reaim = M.raT ~= nil and clock - M.raT >= 2.0 and clock - (M.reaimT or -100) >= 5.0
    else M.raT = nil end
    if reaim and not MH then
      M.raT = nil; M.reaimT = clock; M.t = clock; touch(h); C.attackAim = { X = H.tx, Y = H.ty }; attackOrder(h, H.tgt); C.attackAim = nil
      S.stats.reaim = (S.stats.reaim or 0) + 1; mtr(h, "reaim")
    elseif hostStill and not MH and not st.eng and dist > (tgtFlees and 400 or 800) and clock - M.t >= 2.0 and clock - (M.tpT or -100) >= (tgtFlees and 2.0 or 10.0) then
      M.t = clock; M.tpT = clock; touch(h); moveOrder(h, where); S.stats.tgtPlace = (S.stats.tgtPlace or 0) + 1; mtr(h, "tgtplace")
    -- (lane 48) not again every 1.5 s at the same target when this copy's squad keeps no target squad after it (a
    -- bandit squad's attack sets only its target place: t3, the bandits' chase of the militia, 14 attacks in 20 s,
    -- each ending their men's run: 10-15 m behind for 11 s); once in 8 s then (as long as sameAim counts that attack)
    elseif st.tgt ~= H.tgt and not st.eng and sqValid(H.tgt) and clock - M.t >= 1.5 and not (hostStill and tgtFlees)
           and not (st.tgt == 0 and M.atkH == H.tgt and clock - (M.atkT or -100) < 8.0) then
      M.t = clock; touch(h); if L38 then C.attackAim = { X = H.tx, Y = H.ty } end; attackOrder(h, H.tgt); C.attackAim = nil; M.atkH, M.atkT = H.tgt, clock; S.stats.attacks = (S.stats.attacks or 0) + 1; mtr(h, "attack")
      -- (lane 38) the attack order ends a sprint here; the host's squad charges at a sprint: sprint again at once (s8:
      -- the friend's brigands walked their charge, sprint and attack taking turns every second, 7 to 11 m behind)
      if L38 then local hs = false; for _, k in ipairs(H.sk or {}) do if k == SPRINT then hs = true end end
        if hs then pcall(function() sc:SetSkillActive({ Value = h }, SPRINT, true, true) end); M.sprT = clock end end
    end
  else
    M.br = "move"
    local tol = S.mine[h] and 500 or 200
    -- (lane 32) The host's squad has stood still for 3 s, this copy's stands or walks more than 15 m from it, and the
    -- two have the same target: the targets agree, the places do not. Seen after a camp fight (sittings s2, s5): the
    -- host's militia halted where the brigands broke (the game halts a squad whose target routs), its TargetLocation
    -- still at the camp; the friend's walked on towards the camp, 105 to 150 m away for minutes. This copy's squad is
    -- sent to the host's place, and is not sent back to that target while the host's stands (M.placeKey).
    -- standing = the host's squad has stayed within 1 m of one place (an anchor) for 3 s; a marching squad moves under
    -- 1 m between two snapshots, so consecutive snapshots are not compared
    if not M.ax or far(M.ax, M.ay, H.cx, H.cy, 100) then M.ax, M.ay, M.aT = H.cx, H.cy, clock end
    -- (lane 38) standing = 1.5 s within 1 m, and a squad more than 4 m off is sent (lane 32: 3 s and 15 m). The lead's
    -- camp fight: the friend's militia chased the routing brigands 22 m while the host's stood; the halt came a second
    -- late and the 15 m rule never brought it back closer than 15 m.
    local hostStands = (not L38 and clock - M.aT >= 3.0) or (L38 and hostStill(M, H))
    local placeTol = L38 and 200 or 1500     -- (round 2) 2 m (round 1: 4 m)
    -- (lane 38) a stale target: the host's squad has stood 1.5 s more than 10 m from a target that has not changed for
    -- 3 s (its target fled or died and the game halted it; s3: the friend's militia walked off towards the camp after
    -- the brigands broke, 10 m in 2 s). Its place counts, not its target.
    -- "stands" here also by its motion (under 0.5 m/s of wall time): the anchor above is kept only in this branch and
    -- starts again when the squad comes out of a fight (s4: the friend's militia walked 12 m towards the camp first)
    local still = L38 and hostStill(M, H)
    -- (round 2) a place, once taken, holds until the host's target changes or its squad clearly walks (over 1 m/s of
    -- wall time): s11, one sample without "stands" let the target rule send the friend's militia 165 m off to the camp
    -- one test (round 2): the host's target counts while it changed in the last 3 s or the host's squad walks (by its
    -- own clock); otherwise its place counts when it stands more than 10 m from that target
    local followTarget = L38 and (clock - (M.keyT or clock) < 3.0 or not still)
    if M.placeKey and (M.placeKey ~= key or (not L38 and not hostStands) or (L38 and followTarget)) then M.placeKey = nil end
    if L38 and not M.placeKey and not followTarget and far(H.cx, H.cy, H.tx, H.ty, 1000) then M.placeKey = key; mtr(h, "stale") end
    local dist = math.sqrt((st.cx - H.cx) ^ 2 + (st.cy - H.cy) ^ 2)
    local off = L38 and dist > placeTol or (not L38 and far(st.cx, st.cy, H.cx, H.cy, placeTol))
    -- (lane 55's "campfollow" for a camp squad made by a plain spawn was tried here and taken out, lane 52 round 3:
    -- on this code the old path's squad is within the rule without it (qb1 2.1 / 2.7 m, qb2 1.0 / 3.1 m) and no
    -- better with it (q1 2.7 / 2.9 m, q2 1.3 / 2.7 m): the held men no longer go back to their formation.)
    if M.placeKey then
      if L38 and st.tgt ~= 0 and not st.eng and clock - M.t >= 0.3 then M.t = clock; touch(h); sc:SetSkillActive({ Value = h }, HALT, true, true); mtr(h, "halt")
      -- (lane 38) at most 3 sends to one place: a squad whose formation cannot come closer than 4 m to the host's centre
      -- (another shape) is not re-formed every 2 s for ever (s6: 127 re-forms of a standing company in 4 minutes)
      elseif not st.eng and not MH and off and clock - M.t >= (L38 and 2.0 or 6.0) and not (L38 and M.placeN and M.placeN >= 3 and M.placeNKey == key and dist < 800) then
        if L38 then sendPlace(S, h, M, H, st, key, clock, "place") else M.t = clock; touch(h); moveOrder(h, where); mtr(h, "place") end
      end
    -- (lane 48) not for a squad whose men lane 43's table holds (they have the host's places; the move would let them
    -- go: c1, the militia standing after the camp fight 9 m from its own target on the host, was sent to that target,
    -- its men let go at the order, 11.5 m off for 3 s). Once the host's squad walks, its lines (MV / MF) end "held".
    elseif not MH and far(st.tx, st.ty, H.tx, H.ty, tol) and clock - M.t >= 1.0 and (M.key ~= key or clock - M.t >= 4.0) then
      M.t = clock; M.key = key; M.aimKey = nil; touch(h); moveOrder(h, target); S.stats.moves = (S.stats.moves or 0) + 1; mtr(h, "move")
    -- (round 3) the move this mirror gave left this copy's target place more than 2 m from the host's (the game puts the
    -- line's centre by its own reckoning; s21m: the company's 2 km march aimed 5.8 m beside the host's, and the two
    -- parallel lines opened to 7 m): once per target, the move again, aimed the error further
    -- (lane 52, round 3, second helper) only while this copy's squad is still more than 10 m from the host's target (on
    -- its way). z4, the end of a rout: the move had brought the friend's militia to 0.4 m from the host's, its target
    -- place still read 6 m off, and this second move sent it 6.8 m past the host's standing squad for a second (5.7 m off
    -- the host's track). Test switch, friend console: Coop.m52aim = false gives the old rule.
    elseif L38 and not MH and M.key == key and M.aimKey ~= key and clock - M.t >= 1.0 and math.sqrt((st.tx - H.tx) ^ 2 + (st.ty - H.ty) ^ 2) > 200
           and (C.m52aim == false or far(st.cx, st.cy, H.tx, H.ty, 1000)) then
      M.aimKey = key; M.t = clock; touch(h)
      moveOrder(h, { X = H.tx + (H.tx - st.tx), Y = H.ty + (H.ty - st.ty), Z = H.tz }); S.stats.aimFix = (S.stats.aimFix or 0) + 1; mtr(h, "aimfix")
    elseif st.tgt ~= 0 and not H.eng and clock - M.t >= (L38 and 0.3 or 1.0) then
      M.t = clock; touch(h); sc:SetSkillActive({ Value = h }, HALT, true, true); mtr(h, "halt")
    -- (lane 38) not for a camp's squad that holds its camp on both copies: its men walk about the camp on each copy
    -- by themselves (2 m median, up to 6 m apart, lane 32 s10a) and it takes no move order anyway
    elseif hostStands and not MH and not st.eng and off and clock - M.t >= (L38 and 2.0 or 4.0) and not (L38 and H.ctl == ENCAMPED and st.ctl == ENCAMPED) and not (L38 and M.placeN and M.placeN >= 3 and M.placeNKey == key and dist < 800) then
      M.placeKey = key; S.stats.standFix = (S.stats.standFix or 0) + 1
      if L38 then sendPlace(S, h, M, H, st, key, clock, "standfix") else M.t = clock; touch(h); moveOrder(h, where); mtr(h, "standfix") end
      if S.stats.standFix <= 10 then log("mirror: squad %d is %.0f m from the host's, which stands still with the same target: sent to the host's place", h, math.sqrt((st.cx - H.cx) ^ 2 + (st.cy - H.cy) ^ 2) / 100) end
    end
    -- (round 2) facing: both stand (1.5 s), within 2 m, not fighting, no target, the host's men in a line (6 m long or
    -- more) whose facing has held for 1.5 s (not a heap after a fight: s11 turned one, 103 degrees) and this copy's
    -- men face more than 15 degrees off: the same send as above (a line along the host's facing, as long as the
    -- host's); two such turns per place at most, apart from the place sends. Round 1's try drew the line across the
    -- facing (90 degrees off) and at the host's width (20 m wide), then re-formed for ever; p2 measured the order.
    if L38 and not MH and (hostStands or still) and M.face and (M.len or 0) >= 600 and M.faceT0 and clock - M.faceT0 >= 1.5 and not st.eng and st.tgt == 0 and H.tgt == 0 and not off
       and H.ctl ~= ENCAMPED and clock - M.t >= 2.0 and not (M.faceNKey == key and (M.faceN or 0) >= 2) then
      if not M.fax or far(M.fax, M.fay, st.cx, st.cy, 100) then M.fax, M.fay, M.faT = st.cx, st.cy, clock end
      if clock - M.faT >= 1.5 then
        local mf = faceOf(h)
        if mf and angDiff(mf, M.face) > 15 then
          if M.faceNKey ~= key then M.faceNKey = key; M.faceN = 0 end
          S.stats.faceFix = (S.stats.faceFix or 0) + 1
          sendPlace(S, h, M, H, st, key, clock, string.format("face%.0f", angDiff(mf, M.face)))
          if M.sendT == clock then M.placeN = M.placeN - 1; M.faceN = M.faceN + 1 end
        end
      end
    end
  end
  if st.push ~= H.push and clock - M.pt > 1.0 then M.pt = clock; touch(h); sc:SetPushStance({ Value = h }, H.push, false, false) end
  -- The host's behaviour stance and lasting skills (shield wall, follow roads, fire at will ...). Until session 21
  -- only the push stance was followed: a squad the host put in shield wall stood open on a friend's screen.
  -- Halt, sprint and spread out are moments the mirror uses itself, not states to copy.
  -- (lane 32) Another lord's squad runs when the host's runs: the brigands that leave their camp sprint on the host
  -- (skill 9), and a friend's walked behind by up to 34 m (sittings s2, s5). The player's own squads keep the rule
  -- below (sprint is the player's moment, sent as his own order).
  -- (lane 38) and the player's own squads too: the host's sprint ended by its men's stamina 4 s before the friend's,
  -- whose militia then stood 37 m ahead for 40 s (the lead's camp fight). The player's own sprint still goes to the
  -- host as his order first (the guards at the top of this function hold the mirror off for 2 s).
  if (L38 or not S.mine[h]) and H.sk and clock - (M.sprT or 0) > 1.0 then
    local hs, ours = false, false
    for _, k in ipairs(H.sk) do if k == SPRINT then hs = true end end
    for _, k in ipairs(st.sk) do if k == SPRINT then ours = true end end
    if hs ~= ours then M.sprT = clock; if S.mine[h] then touch(h) end; pcall(function() sc:SetSkillActive({ Value = h }, SPRINT, hs, true) end); S.stats.sprint = (S.stats.sprint or 0) + 1; mtr(h, hs and "sprint" or "walk") end
  end
  if H.behav and st.behav ~= H.behav and clock - (M.bt or 0) > 1.0 then M.bt = clock; touch(h); pcall(function() sc:SetBehaviourStance({ Value = h }, H.behav, false) end); if S.mine[h] and C.panels and C.panels.touched then pcall(C.panels.touched, "A:BEHAV", nil) end end   -- (lane 69) a player's stance on the lord's own squad: army panel redraws
  if H.sk and clock - (M.skT or 0) > 1.0 then
    local want, have, changed = {}, {}, false
    -- Raiding (19) is never set here, and taken off when this copy's squad has it: with it, this copy's raiders
    -- torched buildings by themselves (lane 24: 7 fires and 18 ruins here against the host's 2 and 13). The host's
    -- fires come over as BURN / FIREOUT; the raiders here only walk where the host's walk.
    for _, k in ipairs(H.sk) do if k ~= HALT and k ~= SPRINT and k ~= SPREAD and k ~= RAIDING then want[k] = true end end
    for _, k in ipairs(st.sk) do if k ~= HALT and k ~= SPRINT and k ~= SPREAD then have[k] = true end end
    for k in pairs(want) do
      if not have[k] then
        -- a skill this copy's game does not allow right now (shield wall while its squad is engaged) is not forced:
        -- the game drops it at once, and five such tries in a row stopped the mirror for a minute (lane 4, session
        -- 21). It is set as soon as this copy allows it.
        local okA, av = pcall(function() return sc:isSkillAvailableForSquad({ Value = h }, k, {}) end)
        if okA and av == false then S.stats.skillsWait = (S.stats.skillsWait or 0) + 1
        else pcall(function() sc:SetSkillActive({ Value = h }, k, true, true) end); changed = true end
      end
    end
    for k in pairs(have) do if not want[k] then pcall(function() sc:SetSkillActive({ Value = h }, k, false, true) end); changed = true end end
    if changed then
      M.skT = clock; touch(h); S.stats.skillsSet = (S.stats.skillsSet or 0) + 1
      -- a skill this copy keeps dropping (or keeps) against the host would be set again every second: say so, and
      -- after five tries in a row leave that squad's skills alone for a minute
      M.skN = (M.skN or 0) + 1
      if M.skN <= 5 then log("mirror: squad %d skills set to the host's [%s] (%d)", h, table.concat(H.sk, "+"), M.skN) end
      if M.skN >= 5 then M.skT = clock + 60.0; M.skN = 0; log("mirror: squad %d keeps differing in skills: left alone for a minute", h) end
    else M.skN = 0 end
  end
end

-- friend: one "N" line of the host: a squad was created there
--   N <host number> <unit type> <owner> <x> <y> <z> <count> <raised by> [R] [camp=..]
local function makeSquad(S, sc, w)
  local hh = tonumber(w[4])
  -- (join) "R" at the end: the host names every squad again after a friend loaded alone (C.announceAll). A copy
  -- that has the squad makes nothing: the host's number is tied to a local squad, or a local squad carries the
  -- host's own number, is tied to no other host squad and is of the same unit type (both have it from one save).
  local again = false
  if hh and w[12] == "R" then
    local have = S.h2l[hh] ~= nil
    if not have and sqValid(hh) and not S.l2h[hh] then
      local okT, typ = pcall(function() return sc:GetSquad({ Value = hh }).unitType:ToString() end)
      have = okT and typ == w[5]
    end
    if have then hh = nil else again = true end
  end
  if hh and not again and not S.h2l[hh] and w[11] and w[11] ~= "-" then
    local who, mineH = w[11]:match("^([^:]+):(%d+)$"); mineH = tonumber(mineH)
    if who == S.name and mineH and sqValid(mineH) then
      S.h2l[hh] = mineH; S.l2h[mineH] = hh
      log("the unit this player raised (%d) is unit %d on the host", mineH, hh)
    end
  end
  if hh and not S.h2l[hh] then
    local owner = S.p1
    if w[6] == "B" then for _, pw in ipairs(pawns()) do if valid(pw) and pw.isBandit then owner = pw end end
    elseif w[6]:sub(1, 1) == "A" then local pw = S.eng:getPawnBySetupIndex(tonumber(w[6]:sub(2)) or -1); if valid(pw) then owner = pw end end
    local lh, how
    -- The player's own new militia unit (army panel, "+"): on the host it starts empty and fills when rallied. Make
    -- it here the same way, with the game's own call, so it is a real militia unit of this town's families and not
    -- a ready-made stand-in (session 19: the stand-in had 32 soldiers against the host's 0).
    -- The same for a RIVAL lord's new militia unit (2026-11-12, two runs of the test save, day 368: the host's
    -- "spearMilitia A2" had 0 soldiers, the ready-made stand-in here 32, a militia unit is never trimmed, and the
    -- daily comparison asked for a resync: soldiersA2:0/32). Only when that lord's own pawn was found here.
    local milOwner = (w[6] == "P") and S.p1 or ((w[6]:sub(1, 1) == "A" and valid(owner) and owner ~= S.p1) and owner or nil)
    if milOwner and w[5]:find("Militia") and (tonumber(w[10]) or 0) == 0 then
      local before = {}
      local arr = milOwner.commandedSquads; for i = 1, #arr do before[arr[i].Value] = true end
      pcall(function() milOwner:addMilitiaSquad(milOwner:getClosestOwnedRegion(), FName(w[5])) end)
      arr = milOwner.commandedSquads; for i = 1, #arr do local v = arr[i].Value; if v ~= 0 and not before[v] then lh = v; how = "militia unit" end end
    end
    -- (lane 32) An empty squad that is not a militia unit (seen: the player's retinue_tier1 made on the host, 0 men,
    -- when the player won a settled region in battle) is not made here as a full ready-made squad: the stand-in had
    -- 36 men against the host's 0 and the daily comparison asked for a resync (soldiersP 45/81, sitting s6).
    if not lh and (tonumber(w[10]) or 0) == 0 then
      S.emptyN = S.emptyN or {}
      if not S.emptyN[hh] then S.emptyN[hh] = true; log("host squad %d (%s, %s) has no men: nothing made here", hh, w[5], w[6]) end
      lh = -1
    end
    -- (lane 48, round 3) a new camp's brigands: the camp and the game's own squad of it (E.campAt), not a squad
    -- of its own beside the one the camp's making brings (m2, t7: that one stood 0.6-1.4 km away for 4.4 s)
    if not lh and w[6] == "B" and C.events and C.events.campAt and not (S.campNoMore and S.campNoMore[hh]) then   -- (lane 89, round 5) a re-make after a late camp that never came: no second camp
      local cx, cy, cz; for i = 12, #w do local a, b, c = (w[i] or ""):match("^camp=(%-?%d+),(%-?%d+),(%-?%d+)$"); if a then cx, cy, cz = tonumber(a), tonumber(b), tonumber(c) end end
      if cx then
        local okC, hc, why = pcall(C.events.campAt, S, cx * 10.0, cy * 10.0, cz, tonumber(w[7]), tonumber(w[8]), tonumber(w[9]), owner, w)   -- the camp at the dm the host's camp list names (lane 89, round 5: and its line, for a re-make)
        if okC and hc then lh = hc; how = "camp and its squad"; S.campSq = S.campSq or {}; S.campSq[hc] = true; log("%s", tostring(why))
        else log("host squad %d holds a new camp: not made with it here (%s)", hh, tostring(okC and why or hc)) end
      end
    end
    if not lh then
      lh = S.eng:spawnCompleteUnit(FName(w[5]), { X = tonumber(w[7]), Y = tonumber(w[8]), Z = tonumber(w[9]) }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, owner, C.m82fn.coHere(S, hh, w), 0).Value
      how = "squad"
    end
    if lh == -1 or not lh or lh == 0 then
    else
    S.modSquadT = os.clock()                             -- the speed watcher: a speed change right now is the game's answer, not the player's
    S.h2l[hh] = lh; S.l2h[lh] = hh; S.pawnsT = 0; S.stats.created = (S.stats.created or 0) + 1
    S.madeHere = S.madeHere or {}; S.madeHere[lh] = true      -- (lane 48) made by this copy: never a host number's own
    -- (lane 48) the camp's squad was made at the place the game rolled and its men were put at the host's: its
    -- target place goes there too, or they would walk back (the mirror takes over from the host's next state)
    if how == "camp and its squad" then pcall(function() touch(lh); moveOrder(lh, { X = tonumber(w[7]), Y = tonumber(w[8]), Z = tonumber(w[9]) }) end) end
    -- (lane 52, round 3, second helper: holding its men where they were put until the host's first line was tried and
    -- taken out. q9: they still ran 5.8 m towards the place the game had rolled for half a second, held or not; q10:
    -- the move order above let them go again, they were held at the put places once more and stood 7 to 8 m behind
    -- the host's squad for 2.5 s while it walked to its camp)
    -- a squad made from a repeated announcement is an older squad of the host's that may have lost men: its
    -- head count follows the host's from the start (the mirror's rule for a squad that has matched once)
    if again then S.mir[lh] = { t = os.clock(), pt = 0, matched = true }; S.stats.madeAgain = (S.stats.madeAgain or 0) + 1 end
    -- (lane 90) a squad made here with the game's spawnCompleteUnit is watched from this tick on (see youngTick)
    if how == "squad" then S.young = S.young or {}; S.young[lh] = { world = S.worlds, t = os.clock(), hh = hh } end
    log("created %s for host %d as local %d (%s, %s)%s", how, hh, lh, w[5], w[6], again and ": this copy did not have it after loading alone" or "")
    end
  end
end
C.makeSquadFn = makeSquad      -- (lane 89, round 5) the events module re-makes the host's squad when the try's late camp never came (coop_x_events.lua adoptLate)

-- (lane 76) NEW SQUADS OF ONE HOST TICK ARE MADE IN ONE TICK HERE. The host announces the squads it made in one tick
-- as N lines in a row, before the state line (S) of the same look. A friend used to make each squad as its line was
-- read: session l76i, a rival army of four squads announced within 6 ms was made at +0, +53, +65 and +85 ms across two
-- of this copy's ticks, and for one frame the lord had 18 soldiers here where the host had 126 (a count the host never
-- had). Now N lines wait in S.pendN and are made together:
--   * when the host's next line that is not N arrives (the state line follows the N lines of one look). A line about
--     soldiers of another squad (D, G, MT) lets them wait on; one that names a waiting squad makes them first;
--   * or 0.15 s after the first one waited (cfg.newHold), whatever comes first.
-- Order is kept: the waiting squads are made before the line that ends the wait is handled. A wait that began in
-- another world, or ends while a join holds this copy, is dropped (the join brings the host's squads).
-- C.nBatch = false: every squad at its own line, as before.
local function flushNew(S, sc, why)
  local Q = S.pendN; if not Q then return end
  S.pendN = nil
  if Q.world ~= S.worlds or C.hold then log("%d new squad line(s) of the host dropped: %s", #Q, C.hold and "a join holds this copy" or "another world"); return end
  for _, w in ipairs(Q) do
    local ok, e = pcall(makeSquad, S, sc, w)
    if not ok then countErr(S, "makeSquad", e) end
  end
  -- (task 82s) the men's lines that came for these squads while they waited, in their order
  if Q.late then
    for _, w in ipairs(Q.late) do
      local f = w[3] == "MU" and C.m82fn.muGot or C.m82fn.mhGot
      local ok, e = pcall(f, S, w); if not ok then countErr(S, w[3] == "MU" and "muGot" or "mhGot", e) end
    end
    S.stats.newLate = (S.stats.newLate or 0) + #Q.late
  end
  S.stats.newBatches = (S.stats.newBatches or 0) + 1
  if #Q > 1 then log("%d new squads of the host made in one tick (%s, the first waited %.0f ms)", #Q, why, (os.clock() - Q.t) * 1000) end
  armyNote(string.format("%d new squad line(s) of the host handled here", #Q))     -- (lane 90; test tool only)
end
C.flushNew = flushNew

-- (lane 64, round 5) THE FRIEND'S CLOCK WAITS FOR THE HOST'S. The owner's bar: a friend never shows a value the host
-- has not had, so a friend's day may not turn before the host's. Measured before this (sitting gd1, a host that
-- stalls 0.6 s every 1.4 s): every day of the friend turned 0.2 to 1.0 s BEFORE the host's. Two causes: the follow
-- rule aimed at the host's clock itself with a dead band of 0.02 days either way and only a weak pull when ahead (to
-- run as slow as a stalling host the friend had to be 0.036 days ahead); and while the host stood, the friend ran on.
-- The rule now (cfg.clockLag = false gives the rule of before):
--   * the friend's place is cfg.clockLag seconds (0.4) BEHIND the host's stated clock, whatever the game speed;
--   * closer than that it runs slower, in proportion, down to a stand (cfg.clockMin, 0.02) at the host's clock; at
--     or past the host's clock it stands;
--   * further behind it runs faster as before (4 per day, at speed 1 and 2 as much per second as at speed 4; at most 3 times; after a load the catch-up rule, which now
--     aims at the same place and never closes more than half of what is left in a tenth of a second);
--   * while nothing of the host arrives (cfg.holdAfter 0.25 s; cfg.holdFast 0.1 s while it runs above 1.5 times) the
--     clock stands (friendInbox below). 0.25 s is less than the 0.4 s it keeps behind, so it cannot pass the host's
--     last word. It stands until the host is back or this copy leaves the co-op game (60 s at the very most).
-- Returns the time scale and how far the copy is from its place (days; above 0 = too far behind).
local function clockDil(gap, sp, catching, frame, cfg)
  sp = math.max(sp or 1.0, 1.0)
  local dayS = 40.0 / sp                                       -- a game day in seconds at this speed
  if cfg.clockLag == false then                                -- the rule of before
    local dil = 1.0
    if gap > 0.02 then
      if catching then dil = math.min(cfg.catchMax or 16.0, 64.0 / sp, 1.0 + gap * math.min(cfg.catchGain or 30.0, 100.0 / sp), 1.0 + 0.5 * gap * dayS / frame)
      else dil = math.min(3.0, 1.0 + gap * 4.0) end
    elseif gap < -0.02 then dil = math.max(0.5, 1.0 + gap * 4.0) end
    return dil, gap
  end
  local lagD = (cfg.clockLag or 0.4) / dayS
  local minD = cfg.clockMin or 0.02
  local e = gap - lagD
  if gap <= 0 then return minD, e end
  if e < 0 then return math.max(minD, gap / lagD), e end
  if e > 0.02 then
    if catching then return math.min(cfg.catchMax or 16.0, 64.0 / sp, 1.0 + e * math.min(cfg.catchGain or 30.0, 100.0 / sp), 1.0 + 0.5 * e * dayS / math.max(frame, 0.1)), e end
    return math.min(3.0, 1.0 + e * math.max(4.0, 0.4 * dayS)), e      -- (4 per day as before at speed 4 and 8; at speed 1 and 2 the same pull per second behind)
  end
  return 1.0, e
end
C.clockDil = clockDil

-- (lane 82f) A FRIEND PAUSED ON THE DAY BEFORE (the lead's release check r27int17: host day 294, friend 293 for the whole
-- pause). The rule above keeps a friend 0.4 s behind the host's clock; when the host paused within 0.4 s after its day
-- turned, the friend paused on the day before. Now a paused line with this copy behind the host's stated clock starts a
-- PAUSE CATCH-UP: this copy runs on (its own day routine turns its day, once) at a time scale that never closes more
-- than half of the gap in a frame, and pauses when it is within PC_EPS days of the host's clock (design:
-- lanes/lane_s21_82/design_pause_catch.txt). Pure: the time scale for a gap (days), a game speed and a frame (s).
local PC_EPS, PC_MAX = 0.002, 6.0          -- (days: about 3 game minutes behind, on the host's day; s)
local function pcDil(gap, sp, frame)
  sp = math.max(sp or 1.0, 1.0); frame = math.max(frame or 0.07, 0.01)
  return math.max(0.002, math.min(3.0, gap * 40.0 / (2.0 * sp * frame)))      -- (floor 0.002: at speed 8 and 15 frames a second at most 0.00003 days past)
end
C.pcDil = pcDil
local function setDil(S, d)
  S.dilK = math.floor(d * 50 + 0.5); S.dilT = os.clock(); S.dilHeldNow = nil
  pcall(function() local GS = S.GS; if not valid(GS) then GS = StaticFindObject("/Script/Engine.Default__GameplayStatics"); S.GS = GS end; GS:SetGlobalTimeDilation(S.p1, d) end)
end
-- every frame while a pause catch-up runs (S.pauseCatch = { target, t0, sp, gap0 })
local function pauseCatchStep(S)
  local P = S.pauseCatch; if not P then return end
  local now = os.clock()
  local fc = gameClock(); local gap = P.target - fc
  -- done: at or past the host's clock, or within PC_EPS of it on the host's day
  local done = gap <= 0 or (gap <= PC_EPS and math.floor(fc) >= math.floor(P.target))
  if done or now - P.t0 > PC_MAX or rawget(C, "hold") then
    setDil(S, 1.0)
    pcall(function() if not isPaused() then setPaused(true) end end)
    S.setPaused = true; S.agree = false; S.pauseCatch = nil
    S.stats.pauseCatch = (S.stats.pauseCatch or 0) + 1
    if not done then S.stats.pauseCatchCut = (S.stats.pauseCatchCut or 0) + 1; S.pcCut = P.target end
    log("clock: the host paused %.5f days ahead of this copy: %s after %.2f s, %.5f days behind now (host %.5f)", P.gap0, done and "caught up and paused" or "NOT caught up, paused where it is", now - P.t0, gap, P.target)
    return
  end
  local frame = math.min(math.max(now - (P.prev or now - 0.07), 0.01), 0.5); P.prev = now
  -- (lane 82f, session l82m) the scale is sized for the frame to come, which can be much longer than the last one (a
  -- busy PC: two catch-ups ended 0.012 and 0.032 days past the host's clock): for a frame of at least 0.25 s; and so
  -- that even a 1 s frame cannot carry this copy over the midnight after the host's clock (a day the host never had).
  -- (Run pzD: sizing every step for 1 s near midnight left the copy crawling, unpaused, through a 4 s pause.)
  frame = math.max(frame, 0.1)                  -- (run pzF: with 0.25 s the tail took 1.7 s; the midnight cap below stays)
  pcall(function() if isPaused() then setPaused(false) end end)
  pcall(function() if math.abs(S.eng.gameSpeed - P.sp) > 0.02 then S.eng:setGameSpeed(P.sp) end end)
  local toMidnight = math.ceil(P.target + 1e-9) - fc
  setDil(S, math.min(pcDil(gap, P.sp, frame), math.max(0.002, toMidnight * 40.0 / (math.max(P.sp, 1.0) * 1.0) * 0.9)))
  S.setPaused = false; S.setSpeed = P.sp
end
C.pauseCatchStep = pauseCatchStep
-- a paused host line with this copy behind: the catch-up starts (returns true when it runs)
local function pcStart(S, hclk)
  if S.pauseCatch then S.pauseCatch.target = hclk; return true end
  local g = hclk - gameClock()
  if g > 0 and (g > PC_EPS or math.floor(hclk) > math.floor(hclk - g)) and S.pcCut ~= hclk then
    local sp = (g > 0.2) and 8.0 or (S.lastRunSpeed or 4.0)
    S.pauseCatch = { target = hclk, t0 = os.clock(), sp = sp, gap0 = g }; S.agree = false
    log("clock: the host paused %.4f days ahead of this copy: it runs on at speed %.0f to the host's clock, then pauses", g, sp)
    return true
  end
  return false
end

-- (lane 82, int8) the queued call-ups (the mirror's call-up branch), after the tick's host lines: by lord, all at once.
-- A lord's militia waits (at most 1 s from its first queueing) for the host's names of its men, sent with the host's
-- full list (MT), so the fill is put to the host's men in the tick it comes (milTick) rather than filled and swapped.
local function milFlush(S, clock)
  local HQ = S.homeQ
  -- (m82l) the host's state lines can carry one send-home in two lines, about 0.2 s apart: while another called-up unit
  -- of the same lord is still up here, a queued send-home waits up to 0.35 s for it to come in the next lines
  local hold, sibMoved = false, false
  if HQ and next(HQ) ~= nil then
    local oldest, owners = clock, {}
    for h, t in pairs(HQ) do if type(t) == "number" and t < oldest then oldest = t end; local okO, oa = pcall(function() return S.sc:GetSquad({ Value = h }).ownerPawn:GetAddress() end); if okO and oa then owners[oa] = true end end
    if clock - oldest < 0.35 then
      for h2, H2 in pairs(S.host) do
        if not HQ[h2] and H2.rs ~= 0 and H2.n > 0 and sqValid(h2) then
          local okO, oa2 = pcall(function() return S.sc:GetSquad({ Value = h2 }).ownerPawn:GetAddress() end)
          local okS, st2 = pcall(sqState, h2)
          if okO and owners[oa2] and okS and st2 and st2.rs ~= 0 and (st2.mil or st2.ret) then
            -- (int19, m82n4) the wait ends as soon as such a unit's head count here changes: the held unit's men with
            -- the other's new count make a sum the host never had (the host's AI sent A2's militia home alone, its
            -- retinue went 4 to 5 here 0.43 s later while the militia was held: 10 + 5)
            S.homeSibN = S.homeSibN or {}
            if S.homeSibN[h2] == nil then S.homeSibN[h2] = st2.n end
            hold = true
            -- (m82s3) only a rise: the other unit still gathering; a fall is its men already leaving (the host's
            -- lines split one send-home of the player's two units, 66 ms apart: released alone, 7 + 0 for a frame)
            if st2.n > S.homeSibN[h2] and C.m82sibStop ~= false then sibMoved = true end
          end
        end
      end
    end
  end
  if sibMoved then hold = false; S.stats.homeSibStop = (S.stats.homeSibStop or 0) + 1 end
  -- (lane 82, task 82f item 1) A FRIEND'S MILITIA SEND-HOME WAITS 0.6 S. Its game's deal at the send-home gives the units
  -- at home their kit from the region's stock, and on a friend that stock has the host's men's kit back only some time
  -- after the host's send-home (the host's stock line; exact mode puts this copy's own return back): sent home at once,
  -- the card read 0/36 against the host's 7/36 for 0.32 to 0.70 s after every send-home (lst82d 12, lst82e 8). Released
  -- as soon as the kit lay in the storehouse (0.13 to 0.45 s) it still read 0 (lst82g 12 of 12: the game's own deal
  -- came 0.80 s after the host's send-home); a plain 0.6 s wait left none (x82a, x82c). A unit up again on the host
  -- meanwhile (a quick re-call) is not sent home here at all, and its spacing is cleared. A lag inside the 3 s rule.
  -- Switch (friend): Coop.m82homeHold = false; the wait: Coop.m82homeHoldS (0.6).
  if HQ and next(HQ) ~= nil and not hold and C.m82homeHold ~= false then
    local floor = tonumber(rawget(C, "m82homeHoldS")) or 0.6
    for h, t in pairs(HQ) do
      local H2 = S.host[h]
      if H2 and (H2.rs ~= 0 or C.m82fn.retKeep(S, h, H2, clock)) then      -- (task 82o: or a ruled retinue the host fills again)
        HQ[h] = nil; if S.homeT then S.homeT[h] = nil end
        S.stats.homeHoldCut = (S.stats.homeHoldCut or 0) + 1
        log("rally: unit %d is up again on the host before its send-home here (it waited %.2f s): it stays up here", h, clock - (type(t) == "number" and t or clock))
      elseif type(t) == "number" and clock - t < floor then
        local okS, st = pcall(sqState, h)
        if okS and st and st.mil then hold = true end                -- a retinue has no kit to wait for
      end
    end
    if next(HQ) == nil then S.homeQ = nil; HQ = nil end
  end
  if HQ and next(HQ) ~= nil and not hold then
    S.homeQ = nil; S.homeSibN = nil
    local list, waited = {}, 0
    for h, t in pairs(HQ) do
      if type(t) == "number" and clock - t > waited then waited = clock - t end
      if sqValid(h) then pcall(function() S.sc:RequestDisbandSquad({ Value = h }) end); list[#list + 1] = h end
    end
    if waited > 0.05 then S.stats.homeHold = (S.stats.homeHold or 0) + 1 end
    S.stats.sentHome = (S.stats.sentHome or 0) + #list
    if #list > 1 then S.stats.sentHomeMany = (S.stats.sentHomeMany or 0) + 1 end
    table.sort(list); log("rally: unit%s %s went home on the host: sent home here%s (queued %.2f s)", #list > 1 and "s" or "", table.concat(list, ","), #list > 1 and " (together)" or "", waited)
  end
  do local okRq, eRq = pcall(C.m82fn.retQueue, S, clock); if not okRq then countErr(S, "retQueue", eRq) end end   -- (task 82m)
  local Q = S.callQ; if not (Q and next(Q) ~= nil) then return end
  local groups = {}
  for h, q in pairs(Q) do
    local okS, st = pcall(sqState, h)
    -- (task 82m) a hinted retinue stays while the host's hint is fresh OR the host's retinue is up (ret82m1 H1: its men
    -- at home joined in the host's call-up frame, the hint lasted one pass, and the militia's wait for the host's
    -- names outlasted it)
    local hinted = q.hint and ((S.retCall and S.retCall[h] and clock - S.retCall[h].t <= 1.0) or (S.host[h] and (S.host[h].rs or 0) ~= 0))
    if not (okS and st) or st.rs ~= 0 or not q.H or (S.host[h] and S.host[h].rs == 0 and not hinted) or (q.hint and not hinted) then Q[h] = nil
    else
      local okO, oa = pcall(function() return S.sc:GetSquad({ Value = h }).ownerPawn:GetAddress() end)
      -- (one request's spread: the game puts one request's units about 11 m apart along a line; spots farther than 30 m
      -- from each other are separate call-ups and are not called up at their midpoint)
      local H0 = q.H; local qx, qy = (H0.tx ~= 0 and H0.tx) or H0.cx, (H0.ty ~= 0 and H0.ty) or H0.cy
      -- (int19, m82s4) a unit whose host line has no target yet (tx, ty 0: its spot would be where it stands, at home)
      -- goes with its lord's other call-up, not alone: A2's three units came here as 32 at its spot and 1523397619 at
      -- home, two requests 0.13 s apart (5 + 0 for a frame). Test switch: Coop.m82noTgt = false (as before).
      local noTgt = (H0.tx == 0 and H0.ty == 0 and C.m82noTgt ~= false) or q.hint == true
      local key
      for k2, g2 in pairs(groups) do
        if g2.owner == (okO and oa or 0) and (noTgt or g2.noTgt or (math.abs(g2.x - qx) <= 3000 * #g2.list and math.abs(g2.y - qy) <= 3000)) then key = k2 end
      end
      if not key then key = tostring(okO and oa or 0) .. "@" .. tostring(h) end
      local g = groups[key]; if not g then g = { list = {}, wait = false, owner = okO and oa or 0, x = qx, y = qy, noTgt = noTgt }; groups[key] = g end
      if g.noTgt and not noTgt then g.noTgt = false; g.x, g.y = qx, qy end
      g.list[#g.list + 1] = h
      if not q.hint then g.real = true end          -- (task 82m) a unit the game calls up by itself (a hinted retinue only rides along)
      local fresh = S.hostTokT and S.hostTokT[h] and S.hostTokT[h] >= q.t - 1.0
      if st.mil and (not S.mine[h] or C.m82own ~= false) and not fresh and clock - q.t < 1.0 then g.wait = true end
    end
  end
  for _, g in pairs(groups) do
    if not g.wait and g.real then
      -- (task 82m) the units the game calls up by itself first (the helper's request names the first), the hinted retinue after
      table.sort(g.list, function(a, b) local ha, hb = Q[a].hint == true, Q[b].hint == true; if ha ~= hb then return hb end
        local A, B = Q[a].H, Q[b].H; local ax, bx = (A.tx ~= 0 and A.tx) or A.cx, (B.tx ~= 0 and B.tx) or B.cx; if ax ~= bx then return ax < bx end; return a < b end)
      -- the centre of the host's spots of the units with a target (all of them when none has one)
      local sx, sy, sz, n = 0, 0, 0, 0
      for _, h in ipairs(g.list) do local H = Q[h].H
        if not Q[h].hint and (not (H.tx == 0 and H.ty == 0) or C.m82noTgt == false) then n = n + 1; sx = sx + ((H.tx ~= 0 and H.tx) or H.cx); sy = sy + ((H.ty ~= 0 and H.ty) or H.cy); sz = sz + (H.tz or 0) end end
      if n == 0 then for _, h in ipairs(g.list) do local H = Q[h].H; n = n + 1; sx = sx + H.cx; sy = sy + H.cy; sz = sz + (H.tz or 0) end end
      if n > 1 or #g.list > 1 then S.stats.milNoTgt = (S.stats.milNoTgt or 0) + ((n < #g.list) and 1 or 0) end
      if rallyMany(g.list, sx / n, sy / n, sz / n) then
        for _, h in ipairs(g.list) do
          if Q[h].hint then S.stats.retGroup = (S.stats.retGroup or 0) + 1; log("rally: retinue %d (being called up on the host under 5 men) goes into this call-up of its lord's units, one request", h) end
          local M = S.mir[h]; if M then M.rallyN = (M.rallyN or 0) + 1 end; Q[h] = nil
        end
        S.stats.milBatch = (S.stats.milBatch or 0) + 1; if #g.list > 1 then S.stats.milBatchMany = (S.stats.milBatchMany or 0) + 1 end
      end
    end
  end
end
-- (lane 82, int8) for 12 s after a call-up the unit is mirrored every tick with the names step's half second lifted:
-- the game's fill of the friend's unit is put to the host's men in the tick it is seen, not 0.25 to 0.75 s later
local function milTick(S, clock)
  if not S.rallyT then return end
  -- (lane 82, task 82e) A UNIT HOME ON THE HOST AND STILL UP HERE WITH MEN (filled late here) needs no step of its own:
  -- the host's full state line (every 0.5 s) lists every unit, one at home too, and the mirror's own send-home takes
  -- it as soon as it has men (late82a: the player's unit called up here 10 s after the host sent it home had 7 men
  -- 0.08 s later and was sent home 0.18 s after the call). The step that stood here (int21, Coop.m82lateHome) rested on
  -- the host's lines for a unit at home stopping after 3 s (only the 20-a-second partial lines do) and never fired in
  -- a game run (0 of 182 friend logs): removed.
  for h, t in pairs(S.rallyT) do
    if clock - t < 12.0 and S.host[h] and S.host[h].rs ~= 0 and (not S.mine[h] or C.m82own ~= false) then
      local M = S.mir[h]; local H = S.host[h]
      -- only a unit not in a fight whose men differ in number from the host's, or for which new names came
      local okS, st = pcall(sqState, h)
      -- (lane 82, int8) A RIVAL'S RETINUE has no names and its men are not recruits: the host's head count, with the
      -- game's own calls. Its men gather at their own pace on each copy (m82d: the host 2, 3, 4, 5 over 2.5 s, here 4, 5
      -- in 0.4 s; m82h, m82m, m82n alike): men over the host's count are taken out (removeFromSquad: a man taken stays
      -- out, rt82) and the same men are given back as the host's count rises (turnToSoldierJoinSquad: back with his kit,
      -- rt82). Never in a fight. A man this copy's game puts back by itself three times is left (no loop).
      if okS and st and st.ret and not st.mil and not S.mine[h] and not st.eng and not H.eng and M and C.m82ret == true then   -- (off unless Coop.m82ret = true: never fired in six runs, the retinue was behind there)
        M.retOut = M.retOut or {}; M.retBack = M.retBack or {}
        if st.n > H.n then
          local list = aliveList(h)
          for i = #list, H.n + 1, -1 do
            local e = list[i]
            if e and valid(e.u) and (M.retBack[e.tok] or 0) < 3 and pcall(function() e.u:removeFromSquad() end) then
              M.retOut[#M.retOut + 1] = e.u; S.stats.retOut = (S.stats.retOut or 0) + 1
            end
          end
        elseif st.n < H.n and #M.retOut > 0 then
          while st.n < H.n and #M.retOut > 0 do
            local u = table.remove(M.retOut)
            if valid(u) and pcall(function() u:turnToSoldierJoinSquad({ Value = h }) end) then st.n = st.n + 1; S.stats.retBack = (S.stats.retBack or 0) + 1 end
          end
        end
        -- a man taken out who is in the unit again without this copy's call: the game put him back (counted per man)
        for i = #M.retOut, 1, -1 do
          local u = M.retOut[i]
          local inNow = false; pcall(function() local ua = u:GetAddress(); for _, e in ipairs(aliveList(h)) do if e.u:GetAddress() == ua then inNow = true end end end)
          if inNow then local tk = soldierTok(u); M.retBack[tk] = (M.retBack[tk] or 0) + 1; table.remove(M.retOut, i); S.stats.retReadded = (S.stats.retReadded or 0) + 1
            if M.retBack[tk] == 3 then log("mirror: retinue %d: the game put %s back three times: left in", h, tostring(tk)) end end
        end
      end
      -- (lane 82, int19: THE RETINUE'S GATHER) a rival's retinue men are tied to their unit at home already (each man's
      -- assignedSquadID is the unit's, m82y: 5 given, 0 in); a call-up moves them into the unit at the game's own pace
      -- on each copy (the host 0 -> 5 in 0.12 s, here 3, 4, 5 over half a second: m82o, p, q, v, w, a count the host
      -- never had). Below the host's head count here, the men given and not yet in join at once with the game's own
      -- call (turnToSoldierJoinSquad, rt82), by unit id, never more than the host's count; a man whose join does not
      -- take is tried three times at most. Not in a fight. Test switch: Coop.m82retjoin = false (as before).
      if okS and st and st.ret and not st.mil and not S.mine[h] and not st.eng and not H.eng and M and st.rs ~= 0
         and st.n < H.n and C.m82retjoin ~= false then
        local inU = {}
        for _, e in ipairs(aliveList(h)) do local okA, a = pcall(function() return e.u:GetAddress() end); if okA and a then inU[a] = true end end
        local pend = {}
        pcall(function()
          local arr = S.eng.unitArr
          for i = 1, #arr do
            local u = un(arr[i])
            if valid(u) then
              local okV, v, a, dead = pcall(function() return u.assignedSquadID.Value, u:GetAddress(), u.dead end)
              if okV and v == h and not dead and a and not inU[a] then pend[#pend + 1] = u end
            end
          end
        end)
        table.sort(pend, function(a, b) return (tonumber(a.UniqueID) or 0) < (tonumber(b.UniqueID) or 0) end)
        M.retTry = M.retTry or {}
        local k = 0
        for _, u in ipairs(pend) do
          if st.n >= H.n then break end
          local tk = soldierTok(u) .. "#" .. tostring(u.UniqueID)
          if (M.retTry[tk] or 0) < 3 then
            M.retTry[tk] = (M.retTry[tk] or 0) + 1
            local before = st.n
            pcall(function() u:turnToSoldierJoinSquad({ Value = h }) end)
            local okN, n2 = pcall(function() return S.sc:GetUnitCount({ Value = h }) end)
            if okN and n2 then st.n = n2 end
            if st.n > before then k = k + 1 end
          end
        end
        if k > 0 then
          S.stats.retJoin = (S.stats.retJoin or 0) + k
          log("mirror: retinue %d: %d man%s given to it joined at once (here %d, the host %d)", h, k, k > 1 and "s" or "", st.n, H.n)
        end
      end
      if okS and st and not st.ret and not st.eng and not H.eng and (st.n ~= H.n or (S.hostTokT and S.hostTokT[h] and S.hostTokT[h] > ((M and M.tokTickT) or 0))) then
        if M then M.tokLookT = nil; M.tokTickT = clock end
        local ok, e = pcall(mirror, H); if not ok then countErr(S, "mirror (milTick)", e) end
      end
    end
  end
end
-- (lane 82, task 82f item 4a) THE READY STATE IN THE TICK IT DIFFERS (1 -> 2). The mirror sets a unit's ready state
-- when a host line for the unit comes, and a unit whose state stands still on the host is in its full line only (every
-- 0.5 s): A2's retinue, ready on the host in the frame of its call-up (its 5 men at once), stood rallying here 0.35 s
-- after its men were in (lst82d: 1 at .587, set 2 at .886). Here for 12 s after this copy's call-up of a unit, every
-- tick: ready on the host and rallying here is set ready (RALLYST) at once. Test switch (friend): Coop.m82rsTick = false.
-- (task 82g item 4) AND THE OTHER WAY (2 -> 1) IN THE SAME TICK: this copy's game sets a unit ready in its own kit path
-- when the unit's men count reaches its equipped list, and its men can come in before the host's (lst82l: A2's militia
-- ready here 0.48 s before the host, the mirror's 2 -> 1 waits for a host line and 0.25 s). Ready here while the
-- host's last line says rallying: set rallying in that tick, before anything reads it (at most 40 times a call-up: the
-- game sets ready again only when another man comes in). Also while this copy waits to send home a unit the host sent
-- home while it was still rallying (the 0.6 s wait): its last man came in here meanwhile and the game set it ready, a
-- state the host's unit never had (cln82a part 12: 0.11 s). Test switch (friend): Coop.m82rsEarly = false (as 82f).
-- (task 82f item 6) the host's last stamina of each man, held every tick until the next MS line: between two lines
-- this copy's game drains its own men by their own steps (x82c, lst82f: a friend's man sprinting to his place here
-- drains about 0.06 a second faster), so the bar is the host's value of at most a line's age. A line older than 2.5 s
-- is dropped (the host sends an unchanged line every 2 s; older: the unit home, or the host's lines stopped).
C.m82fn.msTick = function(S, clock)
  if C.m82stamina == false or not S.msHold then return end
  for h, R in pairs(S.msHold) do
    if clock - R.t > 2.5 or not sqValid(h) then S.msHold[h] = nil
    else
      for _, e in ipairs(aliveList(h)) do
        local v = R.v[e.tok]
        if v then pcall(function() if math.abs((tonumber(e.u.stamina) or 0) - v) >= 0.0005 then e.u.stamina = v end end) end
      end
    end
  end
end
-- (task 82k) THE MEN'S CARRIED VALUES, ONE WRITER (design_m82_k.txt). uvm82a (rel-0.2.9's code): the stats module's
-- ST Q wrote morale and stamina BY PLACE over MS's hold BY MARK (the friend's mean 1.0 -> 0.99351 -> 1.0 every 1.5 to
-- 2 s while the host stayed at 1.0: 19 stretches of a value the host had over 3 s before), ST G wrote gear by place on
-- men in another order (one man's set on another, looks too), and waited 1.5 s of no change on the host, so the
-- friend's own kit while its men join showed 1.5 to 3 s (15 stretches of a gear the host never had); MS sent
-- thousandths (the five-place mean never the host's). MU: the host reads every man of a squad with men (any lord) in
-- the snapshot's pass: his stamina, morale and experience as the game holds them (%.9g: a float of the game exactly)
-- and, for a militia man, his Equipment's members (a retainer's set is RGEAR's and the game's: left out); the whole
-- squad goes out when any value changed (compared as sent), at most every 0.05 s, and unchanged every 2 s:
--   "MU <host squad> <men> <mark>=<stamina>,<morale>,<experience>[,<g1>.<g2>...];..."   (mark: family.name; "#<place>"
--   in id order for a man with no name). A friend writes every value that differs on the same man in the tick the
-- line comes and holds them every tick (muTick, before the modules) while the line is under 2.5 s old; the stats
-- module writes no ST Q / ST G value on such a squad and its ST X / ST R skip its men. The stats module notes the
-- check's uv row at each send and write (Coop.stats.uvNote).
C.m82fn.gearMembers = function()
  if C.m82gearM then return C.m82gearM end
  local t = {}
  pcall(function()
    StaticFindObject("/Script/ManorLords.SMUnit"):ForEachProperty(function(p)
      if p:GetFName():ToString() == "Equipment" then
        p:GetStruct():ForEachProperty(function(q) local o = 0; pcall(function() o = q:GetOffset_Internal() end); t[#t + 1] = { n = q:GetFName():ToString(), o = tonumber(o) or 0 } end)
      end
    end)
  end)
  table.sort(t, function(a, b) if a.o ~= b.o then return a.o < b.o end; return a.n < b.n end)
  local names = {}; for i, x in ipairs(t) do names[i] = x.n end
  if #names > 0 then C.m82gearM = names end
  return C.m82gearM
end
C.m82fn.muMark = function(e, i) return (e.tok and e.tok ~= "-" and e.tok) or ("#" .. i) end   -- (no local: the main chunk is at Lua's 200)
-- one man's values as sent: "<stamina>,<morale>,<experience>[,<gear>]" (the floats as the game holds them)
C.m82fn.muVal = function(u, gear)
  local s = string.format("%.9g,%.9g,%.9g", tonumber(u.stamina) or 0, tonumber(u.morale) or 0, tonumber(u.combatExperience) or 0)
  local G = gear and C.m82fn.gearMembers()
  if G then
    local eq = u.Equipment; local g = {}
    for j, n in ipairs(G) do g[j] = string.format("%d", math.floor(tonumber(eq[n]) or 0)) end
    s = s .. "," .. table.concat(g, ".")
  end
  return s
end
-- the men in the squad's own order (unitArr: the order they joined in), each with his mark ("#<place>" when he has
-- no name): the host's line goes in that order, so a friend whose men joined in another order still shows the host's
-- first men of the same count (uvm82b: the friend's Jorg joined first and the host's last; the friend showed a set of
-- men the host never had for 1.08 s, each man's own gear right)
C.m82fn.muMen = function(h)
  local t = {}
  for i, u in ipairs(unitsOf(h)) do t[#t + 1] = { u = u, mk = C.m82fn.muMark({ tok = soldierTok(u) }, i) } end
  return t
end
-- (task 82n, item 2) THE HOST'S CARD WHERE IT LAGS ITS RECORD. The host's army card draws its bars from its own copy of
-- the squad, renewed at the game's own events, and leaves them as they were while the unit is home or joining (uvm82e:
-- the host's card 0.9715 at home while its record held 0.99972), so a friend that draws the host's RECORD shows other
-- bars than the host's player sees. The host sends the two bars its own card of the squad draws now (FatigueProgress
-- and MoraleProgress, as the game holds them) with the MU line ("c=<fatigue>,<morale>", after the record's numbers)
-- when it has such a card; a friend's cardTick draws those, and the record's when the host has no card. The record,
-- the men and the check's uv row stay the host's record. Test switch (host and friend): Coop.m82cardHost = false.
C.m82fn.cardStr = function(S, h, clock)
  if C.m82cardHost == false then return nil end
  local Q = S.hcardQ; if not Q or Q.world ~= S.worlds then Q = { world = S.worlds, ft = -1e9, by = {} }; S.hcardQ = Q end
  if clock - Q.ft >= 2.0 then
    Q.ft = clock; Q.by = {}
    local okF, all = pcall(FindAllOf, "W_HUD_ArmyUnitCardV2_C")
    for _, c in ipairs((okF and all) or {}) do
      if valid(c) then local okH, ch = pcall(function() return c.UnitSquad.ID.Value end); if okH and ch and ch ~= 0 then Q.by[ch] = c end end
    end
  end
  local c = Q.by[h]; if not (c and valid(c)) then return nil end
  local ok, str = pcall(function()
    if c.UnitSquad.ID.Value ~= h then Q.ft = -1e9; return nil end       -- the card was given another squad: looked up again
    local f, m = tonumber(c.FatigueProgress.Percent), tonumber(c.MoraleProgress.Percent)
    if not (f and m) or f ~= f or m ~= m then return nil end
    return string.format("%.9g,%.9g", f, m)
  end)
  return ok and str or nil
end
C.m82fn.muSend = function(S, h, st, K, clock)
  if (st.n or 0) <= 0 then                                         -- no man in it (at home): nothing to hold
    -- (task 82l) ITS LAST NUMBERS AT THE SEND-HOME: with no man in it the squad has no step, so its record keeps the
    -- numbers its last step left and the army card still draws them (uvx82a: the host's 0.89987, the friend's own
    -- 0.90522 for 47 s at home). The host sends its record's numbers with no man ("MU <h> 0 - a=..."), six times at
    -- least 0.7 s apart (a friend's send-home comes later than the host's); a friend writes them over its record once
    -- its own squad has no man (FATHOLD AVG)
    if K.muStr then K.muStr = nil; K.muHomeN = 0; K.muHomeT = -1e9 end
    -- (task 82n) and whenever this copy's own card of it draws other bars than last sent (cardStr), at most 4 a second
    local cs = K.muHomeN and C.m82fn.cardStr(S, h, clock) or nil
    if K.muHomeN and ((K.muHomeN < 6 and clock - K.muHomeT >= 0.7) or (cs ~= K.muHomeC and clock - K.muHomeT >= 0.25)) and C.m82muAvg ~= false then
      local av = C.m82fn.avStr(S, h)
      if av then K.muHomeN = K.muHomeN + 1; K.muHomeT = clock; K.muHomeC = cs; send("MU " .. h .. " 0 - a=" .. av .. (cs and (" c=" .. cs) or "")); S.stats.muSent = (S.stats.muSent or 0) + 1 end
    end
    return
  end
  K.muHomeN = nil
  if clock - (K.muT or 0) < 0.05 then return end
  local parts = {}
  -- (task 82l) a retainer's worn gear too while his squad is up (uvx82a: A2's retinue wore this copy's own set for
  -- 6.2 s; up, a retainer does not work, so the game does not change his worn set itself). Switch: Coop.m82muRet = false
  local gear = st.mil or (st.ret and C.m82muRet ~= false)
  for _, e in ipairs(C.m82fn.muMen(h)) do parts[#parts + 1] = e.mk .. "=" .. C.m82fn.muVal(e.u, gear) end
  if #parts == 0 then K.muStr = nil; return end
  local str = table.concat(parts, ";")
  -- (task 82l) the squad record's numbers (avgStats) with the men: a friend writes its combat numbers over its own
  -- (built from its own men's gear at their join) and keeps them for the send-home
  local av = C.m82muAvg ~= false and C.m82fn.avStr(S, h) or nil
  if av then str = str .. " a=" .. av end
  local cs = C.m82fn.cardStr(S, h, clock)                           -- (task 82n) the bars this copy's own card draws
  if cs then str = str .. " c=" .. cs end
  if str == K.muStr and clock - (K.muSentT or 0) < 2.0 then return end
  K.muT = clock; K.muStr = str; K.muSentT = clock
  send("MU " .. h .. " " .. #parts .. " " .. str); S.stats.muSent = (S.stats.muSent or 0) + 1
  local X = rawget(C, "stats"); if X and X.uvNote then pcall(X.uvNote, S, h) end
end
-- (task 82l) the squad record's avgStats as the host holds it: its 13 numbers in the record's order (+200h on), each as
-- the game holds it (%.9g), comma-separated; nil when the struct is not the known one (13 floats 4 bytes apart)
C.m82fn.avNames = function()
  if C.m82avN ~= nil then return C.m82avN or nil end
  local t = {}
  pcall(function()
    StaticFindObject("/Script/ManorLords.Squad"):ForEachProperty(function(p)
      if p:GetFName():ToString() == "avgStats" then
        p:GetStruct():ForEachProperty(function(q)
          local o = -1; pcall(function() o = q:GetOffset_Internal() end)
          t[#t + 1] = { n = q:GetFName():ToString(), o = tonumber(o) or -1, k = q:GetClass():GetFName():ToString() }
        end)
      end
    end)
  end)
  table.sort(t, function(a, b) return a.o < b.o end)
  local names, ok = {}, #t >= 13
  for i = 1, math.min(#t, 13) do
    if t[i].o ~= (i - 1) * 4 or t[i].k ~= "FloatProperty" then ok = false end
    names[i] = t[i].n
  end
  ok = ok and names[11] == "stamina" and names[12] == "morale"
  C.m82avN = ok and names or false
  if not ok then log("MU: the squad record's avgStats is not the known 13 floats (%d members): its numbers are not carried", #t) end
  return ok and names or nil
end
C.m82fn.avStr = function(S, h)
  local names = C.m82fn.avNames(); if not names then return nil end
  local ok, str = pcall(function()
    local a = S.sc:GetSquad({ Value = h }).avgStats; local v = {}
    for i, n in ipairs(names) do local x = tonumber(a[n]); if not x or x ~= x then return nil end; v[i] = string.format("%.9g", x) end
    return table.concat(v, ",")
  end)
  return ok and str or nil
end
-- one man's values written where they differ (the floats compared as the host sent them); the number written
C.m82fn.muPut = function(u, v, G, R)
  local n = 0
  if v.st and string.format("%.9g", tonumber(u.stamina) or 0) ~= v.st then u.stamina = tonumber(v.st); n = n + 1 end
  if v.mo and string.format("%.9g", tonumber(u.morale) or 0) ~= v.mo then u.morale = tonumber(v.mo); n = n + 1 end
  if v.x and string.format("%.9g", tonumber(u.combatExperience) or 0) ~= v.x then u.combatExperience = tonumber(v.x); n = n + 1 end
  if v.g and G then
    local eq = u.Equipment; local j, ch = 0, false
    for x in v.g:gmatch("[^%.]+") do
      j = j + 1; local nm = G[j]; local want = tonumber(x)
      if nm and want and math.floor(tonumber(eq[nm]) or 0) ~= want then eq[nm] = want; ch = true end
    end
    if ch then n = n + 1; R.gear = (R.gear or 0) + 1; u:SetVAMPVariationsToEquipment() end
  end
  return n
end
-- friend: the host's values on this copy's men of the squad. With k men here the host's FIRST k men of its line are
-- shown: a man here who is one of them by his mark gets his own; the others here, in their order, get those of the
-- host's first k that no man here is (the host's men this copy has not got yet: a man who joined here out of the
-- host's order shows one of them until the host has him). So the squad here holds the values of men the host had,
-- also while its men join in another order; a man the host's line does not reach (more men here) keeps his own:
-- counted (muMiss). Switch: Coop.m82muStand = false (by mark only).
C.m82fn.muApply = function(S, h, R)
  local G = C.m82fn.gearMembers()
  local men = C.m82fn.muMen(h)
  local k = math.min(#men, #R.list)
  local first, used, pick = {}, {}, {}
  for j = 1, k do first[R.list[j].mk] = j end
  for i, e in ipairs(men) do local j = first[e.mk]; if j then pick[i] = j; used[j] = true end end
  local stand = 0
  if C.m82muStand ~= false then
    local j = 1
    for i = 1, #men do
      if not pick[i] then
        while j <= k and used[j] do j = j + 1 end
        if j <= k then pick[i] = j; used[j] = true; stand = stand + 1 end
      end
    end
  end
  local n, miss = 0, 0
  for i, e in ipairs(men) do
    local j = pick[i]
    if j then
      local ok, c = pcall(C.m82fn.muPut, e.u, R.list[j], G, R)
      if ok then n = n + (c or 0) else R.err = (R.err or 0) + 1 end
    else miss = miss + 1 end
  end
  if n > 0 then S.stats.muSet = (S.stats.muSet or 0) + n end
  if miss > 0 then S.stats.muMiss = (S.stats.muMiss or 0) + miss end
  if stand > 0 then S.stats.muStand = (S.stats.muStand or 0) + stand end
  return n
end
-- (task 82l) the holds of one world: a load or join (C.hold) drops a line (its squad numbers belong to the world being
-- left or not yet here) and a new world (S.worlds) empties them (82k's gap: MU checked neither)
C.m82fn.muWorld = function(S)
  if C.hold then if S.muHold or S.muAvg or S.mhHome then S.muHold = nil; S.muAvg = nil; S.muCard = nil; S.mhHome = nil end; return false end
  if S.muWorld ~= S.worlds then S.muHold = nil; S.muAvg = nil; S.muCard = nil; S.mhHome = nil; S.muWorld = S.worlds end
  return true
end
C.m82fn.muGot = function(S, w)
  if C.m82mu == false then return end
  if not C.m82fn.muWorld(S) then S.stats.muDrop = (S.stats.muDrop or 0) + 1; return end
  local h = toLocal(tonumber(w[4])); if not (h and sqValid(h)) then return end
  local n = tonumber(w[5]) or 0
  local list = {}
  for item in ((w[6] or "") .. ";"):gmatch("([^;]*);") do
    local mk, a, b, c, g = item:match("^([^=]+)=([^,]+),([^,]+),([^,]+),?([%d%.%-]*)$")
    if mk and tonumber(a) and tonumber(b) and tonumber(c) then list[#list + 1] = { mk = mk, st = a, mo = b, x = c, g = (g ~= "" and g or nil) } end
  end
  -- (task 82l) the squad record's numbers: kept for FATHOLD AVG (home: the host's squad has no man)
  -- (task 82n) the bars the host's own card draws ("c=<fatigue>,<morale>"; none: the host has no card of it)
  local cf, cm
  for i = 7, 8 do if not cf then cf, cm = (w[i] or ""):match("^c=([%deE%.%-+]+),([%deE%.%-+]+)$") end end
  S.muCard = S.muCard or {}
  S.muCard[h] = (tonumber(cf) and tonumber(cm) and C.m82cardHost ~= false) and { f = tonumber(cf), m = tonumber(cm), t = os.clock() } or nil
  local av = (w[7] or ""):match("^a=([%deE%.,%-+]+)$")
  if av and C.m82muAvg ~= false then S.muAvg = S.muAvg or {}; S.muAvg[h] = { v = av, home = n <= 0, t = os.clock() } end
  if n > 0 then
    S.muHold = S.muHold or {}
    local R = { list = list, t = os.clock(), n = n, av = (av ~= nil and C.m82muAvg ~= false) }   -- (task 82q) av: this very line carried the record's numbers
    S.muHold[h] = R
    C.m82fn.muApply(S, h, R)
  end
  S.stats.muGot = (S.stats.muGot or 0) + 1
  -- (task 82q) the check's note of the row AFTER this tick's native write of the host's record numbers (fhTick's
  -- P.tick): noted here, before it, the row could hold this copy's own step average of the last step (the challenge's
  -- finding 1). Without the batch tick (Coop.m82batch = false: no fhTick) at once, as before.
  if C.m82batch == false then local X = rawget(C, "stats"); if X and X.uvNote then pcall(X.uvNote, S, h) end
  else S.muNoteQ = S.muNoteQ or {}; S.muNoteQ[h] = true end
end
-- (task 82q) the rows of the squads whose lines came this tick, noted for the check (after fhTick)
C.m82fn.muNotes = function(S)
  local Qn = S.muNoteQ; if not Qn then return end
  S.muNoteQ = nil
  local X = rawget(C, "stats"); if not (X and X.uvNote) then return end
  for h in pairs(Qn) do pcall(X.uvNote, S, h) end
end
C.m82fn.muTick = function(S, clock)
  if C.m82mu == false or not C.m82fn.muWorld(S) or not S.muHold then return end
  for h, R in pairs(S.muHold) do
    if os.clock() - R.t > 2.5 or not sqValid(h) then S.muHold[h] = nil
    else C.m82fn.muApply(S, h, R) end
  end
end
-- (task 82p, item 2) THE HEADWEAR AT HOME (MH). A man sent home takes his home dress again and the game rolls his
-- headwear on each copy (dr82p1: after a send-home Equipment.helmetType differed on 6 to 8 of 13 militia men, 282 / 246 /
-- 204, and on 2 of 3 retainers, 282 / 292; no other member of the home dress differed, the look maps never; the weapon
-- and shield a man at home holds are his work's, each copy's own job). MU carries a man's gear only while he stands in
-- a unit that is up. So, for every militia unit and retinue of any lord that is at home (no man in it, rally status
-- 0), the host sends the worn headwear of the men assigned to it, by mark:
--   "MH <host squad> <mark>=<helmetType>;..."   when it changed (looked at every 0.25 s) and every 10 s unchanged
--   "MH <host squad> -"                         the unit is called up: the home line is void (never written again)
-- A friend writes the host's value on the same man (his mark) while its own copy of the unit is at home: in the tick
-- the line comes, every tick for 3 s after the line or after its own send-home, then twice a second (its own game's
-- roll at its own send-home is written over in the next tick). Only helmetType, with the game's own
-- SetVAMPVariationsToEquipment (lane 29's RHELM write). A mark two men of the unit share is left alone. Switch (host
-- and friend): Coop.m82home = false.
C.m82fn.mhStr = function(S, h)
  local t = {}
  local a = S.sc:GetSquad({ Value = h }).assignedRecruits; local len = #a          -- (within its length)
  for i = 1, len do
    local u = un(a[i])
    if valid(u) then
      local mk = soldierTok(u)
      if mk ~= "-" then t[#t + 1] = mk .. "=" .. string.format("%d", math.floor(tonumber(u.Equipment.helmetType) or 0)) end
    end
  end
  table.sort(t)
  return table.concat(t, ";")
end
C.m82fn.mhSend = function(S, h, st, K, clock)
  if C.m82home == false or not (st.mil or st.ret) then return end
  if (st.n or 0) > 0 or (st.rs or 0) ~= 0 then                     -- up or called: MU's; the home line is void
    if K.mhStr then K.mhStr = nil; send("MH " .. h .. " -") end
    return
  end
  if clock - (K.mhT or -1e9) < 0.25 then return end
  K.mhT = clock
  local ok, str = pcall(C.m82fn.mhStr, S, h)
  if not ok or str == "" then return end
  if str == K.mhStr and clock - (K.mhSentT or 0) < 10.0 then return end
  K.mhStr = str; K.mhSentT = clock
  send("MH " .. h .. " " .. str); S.stats.mhSent = (S.stats.mhSent or 0) + 1
end
C.m82fn.mhApply = function(S, h, R)
  local okS, st = pcall(sqState, h)
  if not okS or type(st) ~= "table" or (st.n or 0) > 0 or (st.rs or 0) ~= 0 then R.up = true; return 0 end
  if R.up then R.up = nil; R.fast = os.clock() end                 -- this copy's own send-home just now
  local n = 0
  local a = S.sc:GetSquad({ Value = h }).assignedRecruits; local len = #a          -- (within its length)
  for i = 1, len do
    local u = un(a[i])
    if valid(u) then
      local want = R.by[soldierTok(u)]
      if want then
        local eq = u.Equipment
        if math.floor(tonumber(eq.helmetType) or 0) ~= want then eq.helmetType = want; u:SetVAMPVariationsToEquipment(); n = n + 1 end
      end
    end
  end
  if n > 0 then
    S.stats.mhSet = (S.stats.mhSet or 0) + n
    log("home dress: unit %s: the headwear of %d m%sn here made the host's (%.2f s after %s)", tostring((S.l2h and S.l2h[h]) or h), n, n == 1 and "a" or "e", os.clock() - R.fast, R.fast > R.t and "this copy's send-home" or "the host's line")
  end
  return n
end
C.m82fn.mhGot = function(S, w)
  if C.m82home == false or not C.m82fn.muWorld(S) then return end
  local h = toLocal(tonumber(w[4])); if not (h and sqValid(h)) then return end
  S.mhHome = S.mhHome or {}
  if (w[5] or "-") == "-" then S.mhHome[h] = nil; return end
  local by = {}
  for mk, v in (w[5] .. ";"):gmatch("([^=;]+)=(%d+);") do if by[mk] == nil then by[mk] = tonumber(v) else by[mk] = false end end
  local R = { by = by, t = os.clock(), fast = os.clock(), chk = os.clock() }
  S.mhHome[h] = R; S.stats.mhGot = (S.stats.mhGot or 0) + 1
  C.m82fn.mhApply(S, h, R)
end
C.m82fn.mhTick = function(S, clock)
  if C.m82home == false or not C.m82fn.muWorld(S) or not S.mhHome then return end
  local now = os.clock()
  for h, R in pairs(S.mhHome) do
    if not sqValid(h) then S.mhHome[h] = nil
    elseif R.up or now - R.fast < 3.0 or now - R.chk >= 0.5 then R.chk = now; C.m82fn.mhApply(S, h, R) end
  end
end
-- (task 82l) FATHOLD (native, coop_patch 0.9.40; design_m82_l.txt): this copy's own squad step keeps the men's values MU
-- holds (each man's stamina put back right after the game's tickSquadSkills), so the squad's average the army card
-- draws as its fatigue bar, and the potential factors built from the men in the same step, are made of the host's
-- values (82k, uvm82c: the friend's bar a value the host never had 34 times in 98 s, its own step's). The table: the
-- squads MU holds now (this copy's handles), sent when it changes and every 0.5 s (the native lease is 2 s); AVG: the
-- host's record numbers of each squad (its combat numbers always; its stamina and morale while this copy's squad has
-- no man: the card at home). ON in each world while this copy plays in it, OFF while a save loads. A friend only.
-- Switch (friend): Coop.m82fatHold = false.
-- (task 82q, DLL 0.9.42, design_m82_q.txt) THE AVERAGE STAMINA WHILE THE UNIT IS UP: the record's average is rebuilt
-- only in this copy's own squad step, which comes up to a step after the host's (uvq82c1: the host's value is here 0.07
-- s after its change, the record took it 0.1 to 1.9 s later, and showed values the host's record never had 6 to 20
-- times a minute; under the session check's load over 3 s late: its "stale" uv rows). The host's stamina is written
-- with men too (mask 16383 = 8191 + the bit 8192) when the DLL takes the bit (its status has the field "avglive"),
-- the host's last line had men and carried the numbers, and that line's hold is fresh; else 8191 as before. The
-- native side writes it only while the squad is in the SET table and its lease is fresh. Morale is left to the step.
-- Switch (friend): Coop.m82avgUp = false.
C.m82fn.fhTick = function(S, clock)
  local P = C.patch
  if not (P and P.fn and P.send) then return end
  local Q = S.fth
  if not Q or Q.world ~= S.worlds then
    -- a new world: the native tables of the last one out at once (the AVG entries have no lease; a load that did not
    -- pass through C.hold would leave them); ON again below
    if Q then P.send("FATHOLD OFF"); P.tick(); log("FATHOLD off (a new world: its tables emptied)") end
    Q = { world = S.worlds, on = false, key = nil, t = -1e9, chkT = clock, sent = {} }; S.fth = Q
  end
  local want = C.m82fatHold ~= false and C.m82mu ~= false and not C.hold and S.worldT ~= nil and clock - S.worldT > 2.0
  if want and Q.no then return end
  if not want then
    if Q.on then Q.on = false; Q.sent = {}; P.send("FATHOLD OFF"); P.tick(); log("FATHOLD off (%s)", C.hold and "a load" or "the switch") end
    return
  end
  if not Q.on or clock - Q.chkT >= 10.0 then        -- (again every 10 s: an ALLOFF from elsewhere takes it out)
    Q.chkT = clock
    local it = P.status().items.FATHOLD
    if not it then if not Q.missSaid then Q.missSaid = true; log("FATHOLD: no FATHOLD line in the native status (older than 0.9.40?): asked again") end; return end
    if it.state == "unavailable" then Q.no = true; log("FATHOLD not available here (%s): the squad step moves the men's stamina as the game does", tostring(it.why)); return end
    local live = type(it.why) == "string" and it.why:find("avglive=", 1, true) ~= nil      -- (task 82q) the DLL takes the mask bit 8192
    if Q.live ~= live then Q.live = live; log("FATHOLD: the average stamina with men (mask bit 8192) %s in this DLL", live and "is there" or "is NOT there (older than 0.9.42): the step's own average while a unit is up, as before") end
    if it.state ~= "on" or not Q.on then
      if Q.on then S.stats.fhAgain = (S.stats.fhAgain or 0) + 1 end
      P.send("FATHOLD ON"); Q.on = true; Q.key = nil; Q.sent = {}
      pcall(function() local a = S.sc:GetAddress(); if a and a ~= 0 then P.send("FATHOLD COMP " .. string.format("%.0f", a)) end end)
      log("FATHOLD on (this copy's squad step keeps the men's values MU holds)")
    end
  end
  local ent = {}
  for h, R in pairs(S.muHold or {}) do if os.clock() - R.t <= 2.5 then ent[#ent + 1] = h end end
  table.sort(ent)
  local key = #ent > 0 and table.concat(ent, ",") or "-"
  if key ~= Q.key or clock - Q.t >= 0.5 then
    if key ~= Q.key then S.stats.fhSet = (S.stats.fhSet or 0) + 1 end
    Q.key = key; Q.t = clock
    P.send("FATHOLD SET " .. key)
  end
  -- the host's record numbers: a squad's entry when it changed; out when its squad is gone
  for h, A in pairs(S.muAvg or {}) do
    if not sqValid(h) then S.muAvg[h] = nil
    else
      -- (task 82q) with men too: only for the numbers of a line with men that is still held
      local R = S.muHold and S.muHold[h]
      local up = Q.live and C.m82avgUp ~= false and not A.home and R ~= nil and R.av == true and os.clock() - R.t <= 2.5
      local key = (up and "16383 " or "8191 ") .. A.v
      if Q.sent[h] ~= key then
        Q.sent[h] = key; P.send("FATHOLD AVG " .. h .. " " .. key); S.stats.fhAvg = (S.stats.fhAvg or 0) + 1
        if up then S.stats.fhAvgUp = (S.stats.fhAvgUp or 0) + 1 end
      end
    end
  end
  for h in pairs(Q.sent) do if not (S.muAvg and S.muAvg[h]) then Q.sent[h] = nil; P.send("FATHOLD AVG " .. h .. " -") end end
  P.tick()
end
-- (task 82l) THE ARMY CARD'S BARS FROM THE RECORD. A card draws the bars from its own copy of its squad (UnitSquad),
-- which the game renews at its own events (the army update); MU and FATHOLD change the record without one, so a
-- friend's card held a bar the host had had over 3 s before (uvm82d: 22 stretches late while the record itself was
-- in the rule). Every 0.25 s, for each card of a squad the core carries: when the record's average stamina or morale
-- is not what the card holds, the card's copy takes the record's and the card's own UpdateProgressBars draws them (a
-- bar it leaves, at home or while the men join, takes the number itself: SetPercent); if the copy does not take the
-- write, the army grid's own update is asked (at most every 0.5 s). A friend only.
-- Switch (friend): Coop.m82cardSync = false.
C.m82fn.cardTick = function(S, clock)
  if C.m82cardSync == false or C.m82mu == false then return end
  local Q = S.cardQ; if not Q or Q.world ~= S.worlds then Q = { world = S.worlds, t = -1e9, ft = -1e9, gt = -1e9, cards = {} }; S.cardQ = Q end
  -- (task 82n) 20 times a second while the host sends its own card's bars (this copy's game redraws a card from the
  -- record at its own events; the host's card value is put back within a tick or two)
  local anyCard = C.m82cardHost ~= false and S.muCard and next(S.muCard) ~= nil
  if clock - Q.t < (anyCard and 0.05 or 0.25) or not (S.muHold or S.muAvg) then return end
  Q.t = clock
  if clock - Q.ft >= 2.0 then Q.ft = clock; local okF, all = pcall(FindAllOf, "W_HUD_ArmyUnitCardV2_C"); Q.cards = (okF and all) or {} end
  local grid = false
  for _, c in ipairs(Q.cards) do
    if valid(c) then
      local okH, h = pcall(function() return c.UnitSquad.ID.Value end)
      if okH and h and ((S.muHold and S.muHold[h]) or (S.muAvg and S.muAvg[h])) then
        local okC, e = pcall(function()
          local a = S.sc:GetSquad({ Value = h }).avgStats
          local st, mo = tonumber(a.stamina), tonumber(a.morale)
          if not (st and mo) then return end
          local cu = c.UnitSquad.avgStats
          local fb, mb = c.FatigueProgress, c.MoraleProgress
          -- (task 82n) the bars to draw: the host's own card's when it sent them (its card lags its record), else the record's
          local HC = C.m82cardHost ~= false and S.muCard and S.muCard[h]
          local tf, tm = st, mo
          if HC then tf, tm = HC.f, HC.m end
          if tonumber(cu.stamina) == st and tonumber(cu.morale) == mo and tonumber(fb.Percent) == tf and tonumber(mb.Percent) == tm then return end
          if tonumber(cu.stamina) ~= st or tonumber(cu.morale) ~= mo then
            cu.stamina = st; cu.morale = mo
            if tonumber(c.UnitSquad.avgStats.stamina) ~= st then grid = true; return end    -- the copy did not take it
            c:UpdateProgressBars(); S.stats.cardUpd = (S.stats.cardUpd or 0) + 1
          end
          if HC and (tonumber(fb.Percent) ~= tf or tonumber(mb.Percent) ~= tm) then S.stats.cardHost = (S.stats.cardHost or 0) + 1 end
          st, mo = tf, tm
          -- (uvm82e) the card's own update leaves the bars as they were while the unit is home or joining (both copies'
          -- cards then keep their last bars: the friend's 0.9991 for 16 s while its record held the host's 0.99972):
          -- the bars take the record's numbers themselves
          if tonumber(fb.Percent) ~= st then fb:SetPercent(st); S.stats.cardSet = (S.stats.cardSet or 0) + 1 end
          if tonumber(mb.Percent) ~= mo then mb:SetPercent(mo); S.stats.cardSet = (S.stats.cardSet or 0) + 1 end
        end)
        if not okC then S.stats.cardErr = (S.stats.cardErr or 0) + 1; if (S.stats.cardErr or 0) <= 3 then log("cards: %s", tostring(e)) end end
      end
    end
  end
  if grid and clock - Q.gt >= 0.5 then
    Q.gt = clock
    local okG = pcall(function() for _, g in ipairs(FindAllOf("W_HUD_ArmyUnitGrid_C") or {}) do if valid(g) then g:OnArmyUpdateRequested_Event() end end end)
    S.stats.cardGrid = (S.stats.cardGrid or 0) + 1
    if not okG then S.stats.cardErr = (S.stats.cardErr or 0) + 1 end
  end
end
-- (task 82k) a squad whose men the core holds now (the stats module writes none of their values then)
C.m82fn.muHeld = function(h) local S = C.s; local R = S and S.muHold and S.muHold[h]; return R ~= nil and os.clock() - R.t <= 2.5 end
-- (task 82h item 2) AND THE PLAYER'S OWN CALL-UP MADE HERE: the host's men in their homes join in the frame of its
-- call-up and its unit is ready (2) at once (rule82d: 0.25 s after his click); here SQJOIN holds this copy's men until
-- the host has them, so the unit stood rallying (1), a state the host never had, until the mirror's own step after his
-- order's 2 s hands-off (rule82c, rule82d: 2.1 to 2.2 s). Within 12 s of his order the same step runs for it. It does
-- not wait for the order's echo: it only sets 1 <-> 2 while both copies' units are up, which never undoes his call-up
-- or send-home (rule82d: waiting for the echo, cleared only by the mirror after the hands-off, it never ran).
-- Switch: Coop.m82rsOwn = false.
C.m82fn.rsTick = function(S, clock)
  if C.m82rsTick == false or C.m82rsSet == false or not (C.patch and C.patch.rallySet) then return end
  local set = S.rallyT
  if C.m82rsOwn ~= false and S.localOrderT and S.mine then
    for h, lt in pairs(S.localOrderT) do
      if S.mine[h] and clock - lt < 12.0 and not (S.rallyT and S.rallyT[h]) then
        if set == S.rallyT then set = {}; for k, v in pairs(S.rallyT or {}) do set[k] = v end end
        set[h] = lt
      end
    end
  end
  if not set then return end
  for h, t in pairs(set) do
    local H = S.host[h]
    if clock - t < 12.0 and H and (((H.rs == 2 or H.rs == 1) and (H.n or 0) > 0) or (H.rs == 0 and S.homeQ and S.homeQ[h])) and sqValid(h) then
      local okS, st = pcall(sqState, h)
      local M = S.mir[h]
      if okS and st and (st.mil or st.ret) and M then
        if H.rs == 1 or H.rs == 2 then M.hostUpRs = H.rs end
        if H.rs == 2 and st.rs == 1 and clock - (M.rsSetT or 0) >= 0.25 then
          M.rsSetT = clock
          local okW, r = C.patch.rallySet(h, 1, 2)
          if okW then S.stats.rsSet = (S.stats.rsSet or 0) + 1; S.stats.rsTick = (S.stats.rsTick or 0) + 1; M.rsSetWhy = nil
            log("rally: unit %d ready state 1 -> 2 here (the host's; in the tick it differed): %s", h, tostring(r))
          else S.stats.rsSetFail = (S.stats.rsSetFail or 0) + 1 end
        elseif st.rs == 2 and C.m82rsEarly ~= false and (H.rs == 1 or (H.rs == 0 and M.hostUpRs == 1 and S.homeQ and S.homeQ[h])) then
          if M.rsEarlyFor ~= t then M.rsEarlyFor = t; M.rsEarlyN = 0 end
          if M.rsEarlyN < 40 then
            M.rsEarlyN = M.rsEarlyN + 1; M.rsSetT = clock
            local okW, r = C.patch.rallySet(h, 2, 1)
            if okW then S.stats.rsSet = (S.stats.rsSet or 0) + 1; S.stats.rsEarly = (S.stats.rsEarly or 0) + 1; M.rsSetWhy = nil
              log("rally: unit %d ready here before the host: ready state 2 -> 1 in the tick (the host's rallying): %s", h, tostring(r))
            else S.stats.rsSetFail = (S.stats.rsSetFail or 0) + 1 end
          end
        end
      end
    end
  end
end
-- (lane 82, task 82i) OWNHOLD: THE PLAYER'S OWN CALL-UP AND SEND-HOME MADE HERE WAIT FOR THE HOST. His click acted on this
-- copy's own game at once (82h: rule82a to rule82e): a send-home dealt his men's kit from a stock that is the host's
-- (GOODS) and has it back only after the host's own send-home, so the card's equipped count read 0 for 0.7 to 1.4 s (a
-- value the host never has); a call-up showed "rallying" 0.02 to 0.32 s before the host's unit was up, and the host's
-- unit, its men at home, went from home to ready in one frame (a state it never showed). The native piece (coop_patch
-- 0.9.37, OWNHOLD; lanes/lane_s21_82/design_m82_click.txt) holds his click on this copy: the rally tool's call-up of his
-- lord's units (build()'s call of RallySquads) and the army panel's send-home of a militia unit (SetSkillActive's
-- militia send-home asked by the library loop the panel's buttons use: rec82ia), each for units in the table below
-- only; the click's units and place wait in a ring this step takes (OWNHOLD TAKE) and sends as his orders (O RALLY at
-- the click's place, O HOME). The mirror then calls the unit up (SQJOIN's table with the host's count, the names step)
-- or sends it home (milFlush's 0.6 s wait for the kit) on the host's line, as for a call-up or send-home of the host's
-- (C.m82fn.ownGo lifts its hands-off for that unit). The table: the player's lord and his militia units the host's
-- latest full list names, sent on change and every 0.5 s and ONLY while the host's full state flows (a full list within
-- the last second): with no host state for 2 s the native lease lapses and a click acts here as before (the watcher
-- reports it). ON in each world 2 s after it, OFF while a save loads. Taken when the send-home button was pressed, when
-- his lord's rally tool closed since the last tick, and every second. Test switch (friend): Coop.m82ownHold = false.
C.m82fn.ownTick = function(S, clock)
  local P = C.patch
  if not (P and P.fn and P.send and P.ask) then return end
  local O = S.own; if not O or O.world ~= S.worlds then O = { world = S.worlds, on = false, key = nil, t = -1e9, chkT = clock, takeT = clock }; S.own = O end
  local want = C.m82ownHold ~= false and not C.hold and S.worldT ~= nil and clock - S.worldT > 2.0 and valid(S.p1)
  if want and O.no then return end
  if not want then
    if O.on then O.on = false; O.key = nil; P.send("OWNHOLD OFF"); P.tick(); log("OWNHOLD off (%s)", C.hold and "a load" or "the switch") end
    return
  end
  if not O.on or clock - O.chkT >= 10.0 then        -- (again every 10 s: an ALLOFF from elsewhere takes it out)
    O.chkT = clock
    local it = P.status().items.OWNHOLD
    if not it then if not O.missSaid then O.missSaid = true; log("OWNHOLD: no OWNHOLD line in the native status (older than 0.9.37?): asked again") end; return end
    if it.state == "unavailable" then O.no = true; log("OWNHOLD not available here (%s): the player's own call-up and send-home act here at his click, as before", tostring(it.why)); return end
    O.mil3 = tostring(it.why or ""):find("split=", 1, true) ~= nil      -- (task 82j) a DLL that takes his militia list (0.9.38)
    if it.state ~= "on" or not O.on then
      if O.on then S.stats.ownAgain = (S.stats.ownAgain or 0) + 1 end
      P.send("OWNHOLD ON"); P.tick(); O.on = true; O.key = nil; log("OWNHOLD on (the player's own call-up and send-home made here wait for the host)")
    end
  end
  if S.lastFullT and clock - S.lastFullT < 1.0 then
    local okA, pa = pcall(function() return S.p1:GetAddress() end)
    if okA and type(pa) == "number" and pa ~= 0 then
      -- (task 82j) and all his militia units this copy has, listed or not: a mixed selection with one the host does not
      -- list is not split natively (it acts here whole, as before), only one with his retinue or mercenaries
      local list, mil = {}, {}
      for h in pairs(S.mine) do
        if sqValid(h) then
          local okS, st = pcall(sqState, h)
          if okS and st and st.mil then
            mil[#mil + 1] = h
            if S.seenT and S.seenT[h] and S.seenT[h] >= S.lastFullT - 0.3 then list[#list + 1] = h end
          -- (task 82m) and his retinue the host lists: a click with his militia and his retinue is then held WHOLE and
          -- goes to the host as one request. Split (82j), the game got his retinue alone and refused it (under 5
          -- men), so it stayed at home on every copy where the plain game calls it up. Coop.m82ownRet = false: as before.
          elseif okS and st and st.ret and C.m82ownRet ~= false then
            if S.seenT and S.seenT[h] and S.seenT[h] >= S.lastFullT - 0.3 then list[#list + 1] = h end
          end
        end
      end
      table.sort(list); table.sort(mil)
      local key = string.format("%.0f", pa) .. " " .. (#list > 0 and table.concat(list, ",") or "-") .. (O.mil3 and (" " .. (#mil > 0 and table.concat(mil, ",") or "-")) or "")
      if key ~= O.key or clock - O.t >= 0.5 then
        if key ~= O.key then S.stats.ownSet = (S.stats.ownSet or 0) + 1 end
        O.key = key; O.t = clock
        P.send("OWNHOLD SET " .. key); P.tick()
      end
    end
  end
  -- build() raises the lord's switchTab(2) event right after its rally call (lane U), in the click's own frame: a hook
  -- on it marks the moment (for any pawn: the helper's own call-up only makes one more take, with nothing in it)
  if not rawget(_G, "__coop_own82_tab") and clock - (O.hookT or -10) >= 3.0 then
    O.hookT = clock
    local okH = pcall(RegisterHook, "/Game/CPP_BP/MyPawnCPP_BP3.MyPawnCPP_BP3_C:switchTab", function() local S2 = rawget(_G, "Coop") and _G.Coop.s; if S2 then S2.ownTabT = os.clock() end end)
    if okH then _G.__coop_own82_tab = true; log("OWNHOLD: the lord's switchTab hooked (a held call-up is taken in the next tick)") end
  end
  local okB, bt = pcall(function() return tonumber(S.p1.placeBuilding) end)
  local tool = okB and bt == 53
  local trig = (S.disbandT and S.disbandT ~= O.disT) or (S.ownTabT and S.ownTabT ~= O.tabT) or (O.toolWas and not tool) or clock - O.takeT >= 1.0
  O.toolWas = tool; O.disT = S.disbandT; O.tabT = S.ownTabT
  if not trig then return end
  O.takeT = clock
  local r, why = P.ask("OWNHOLD", "TAKE")
  if not r then
    S.stats.ownTakeFail = (S.stats.ownTakeFail or 0) + 1
    if S.stats.ownTakeFail <= 5 then log("OWNHOLD: the held clicks not taken (%s)", tostring(why)) end
    return
  end
  if (tonumber(r:match("^n=(%d+)")) or 0) == 0 then return end
  S.ownHoldT = S.ownHoldT or {}
  for item in r:gmatch("%S+") do
    local kind, units, place = item:match("^([RH])/%d+/([%d,]+)/?(.*)$")
    if kind then
      local sent = {}
      if kind == "R" then
        local x, y, z = place:match("^(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$")
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        for v in units:gmatch("%d+") do
          local h = tonumber(v)
          if x and y and S.mine[h] then
            send(string.format("O RALLY %d %.0f %.0f %.0f", toHost(h), x, y, z or 0))
            S.ownHoldT[h] = { kind = "R", t = clock }; sent[#sent + 1] = tostring(h)
            S.stats.ownRally = (S.stats.ownRally or 0) + 1
          end
        end
        log("OWNHOLD: this player's call-up of %s at %.0f,%.0f was held here: sent to the host (O RALLY %s)", units, x or 0, y or 0, #sent > 0 and table.concat(sent, ",") or "none")
      else
        for v in units:gmatch("%d+") do
          local h = tonumber(v)
          if S.mine[h] then
            send(string.format("O HOME %d", toHost(h)))
            S.ownHoldT[h] = { kind = "H", t = clock }; sent[#sent + 1] = tostring(h)
            S.stats.ownHome = (S.stats.ownHome or 0) + 1
          end
        end
        log("OWNHOLD: this player's send-home of %s was held here: sent to the host (O HOME %s)", units, #sent > 0 and table.concat(sent, ",") or "none")
      end
    end
  end
end
-- (task 82i) THE MIRROR ACTS AT ONCE ON A HELD ORDER THE HOST HAS DONE. Its hands-off for the player's own unit (2 s after
-- his order, its answer still on the way, a click within 0.6 s) keeps it from undoing a change his click made HERE; a
-- held click made none. So within 8 s of his held order, once the host's state shows it done (called up there while
-- this copy's unit is at home; sent home there while this copy's is up), the mirror's call-up or send-home runs for it
-- in that look. Test switch (friend): Coop.m82ownGo = false (the hands-off as before).
C.m82fn.ownGo = function(S, h, H, clock)
  local o = S.ownHoldT and S.ownHoldT[h]
  if not o or C.m82ownGo == false then return false end
  if clock - o.t > 8.0 then S.ownHoldT[h] = nil; return false end
  local okS, st = pcall(sqState, h)
  if not (okS and st) then return false end
  local go = (o.kind == "R" and H.rs ~= nil and H.rs ~= 0 and st.rs == 0) or (o.kind == "H" and H.rs == 0 and st.rs ~= 0)
  if go and not o.said then o.said = true; S.stats.ownGo = (S.stats.ownGo or 0) + 1; log("OWNHOLD: the host has this player's %s of unit %d (%.2f s after it was held here): the mirror acts on it now", o.kind == "R" and "call-up" or "send-home", h, clock - o.t) end
  return go
end
-- D <squad> <places> [<marks> [<regions> [<host unit ids>]]]: the soldiers at these places (sorted by id) died on the host.
-- (lane 64, task 64f) in two steps: the men are named when the line is READ (deathVictims: by mark or place in this
-- copy's squad as it is then, as before), their deaths are carried out then or, between the host's UB and UE, when
-- the UE is read (killVictims, C.bodyHeld). Named at the reading, a held man is the right one even when this copy's
-- squad changes before the UE (the militia mirror takes an unnamed man out of a rival's unit by the host's names).
local function deathVictims(S, w)
  local h = toLocal(tonumber(w[4])); local doomed = {}
  if sqValid(h) then
    local list = aliveList(h); local taken = {}
    local toks = {}; if w[6] then for t in w[6]:gmatch("[^,]+") do toks[#toks + 1] = t end end
    local regs = {}; if w[7] then for t in w[7]:gmatch("[^,]+") do regs[#regs + 1] = t end end   -- (lane 64) each body's region on the host
    local hids = {}; if w[8] then for t in w[8]:gmatch("[^,]+") do hids[#hids + 1] = tonumber(t) end end   -- (lane 64, item 1) the host's unit ids
    local k = 0
    for p in (w[5] or ""):gmatch("%d+") do
      k = k + 1
      local e = nil
      -- a named man (militia) is found by his mark; without a mark, or when nobody here has it, by his place
      local tok = toks[k]
      if tok and tok ~= "-" then for _, x in ipairs(list) do if x.tok == tok and not taken[x] then e = x; S.stats.deathsByName = (S.stats.deathsByName or 0) + 1; break end end end
      if not e then e = list[tonumber(p)]; if e and taken[e] then e = nil end end
      if e and valid(e.u) then taken[e] = true; doomed[#doomed + 1] = { u = e.u, r = regs[k], hid = hids[k] } end
    end
  end
  return doomed
end
local function killVictims(S, doomed)
  local n = 0
  for _, d in ipairs(doomed) do if valid(d.u) and not d.u.dead then hostKill(d.u, d.r, d.hid); n = n + 1 end end
  S.stats.deaths = (S.stats.deaths or 0) + n
end

local function friendInbox()
  local S = C.s; local sc = S.sc
  -- (lane 64, 0.2.6) The time scale is set only while a state line of the host is handled. A scale above the steady
  -- rule's 3 (the catch-up after a load) with no such line for 0.3 s (the host hitched, or this player's own speed
  -- change holds the follow rule) goes back to 1: nothing would pull it down, and at 16 times a second is a day and more.
  local lines, ends = recv("host")
  -- (lane 64, round 5) nothing of the host for cfg.holdAfter s (cfg.holdFast while this copy runs above 1.5 times):
  -- this copy's clock stands until the host's next state line sets it again (see clockDil). Not while this player's
  -- own speed change holds the follow rule, nor while a save loads: there the guard of 0.2.6 below stays.
  local hT = S.heard and S.heard["host"]; local nowH = os.clock()
  if S.pauseCatch then pcall(pauseCatchStep, S) end          -- (lane 82f) every frame, before the lines
  -- (lane 82f, runs prA to prC) a few seconds after a load the game switches follow or cinematic mode by itself, and
  -- that sets the speed to 1 and runs the game (the host's log: "the game's own follow or cinematic mode changed the
  -- host's speed", put back at once by hostModeSpeed). On a friend nothing put it back before the host's next paused
  -- line: 0.14 to 0.5 s at speed 1 (3.5 to 4.7 s after the world was ready), so the paused friend stood 0.005 to
  -- 0.012 days AHEAD of the paused host. Inside the first 10 s of a world (the same window in which the watcher counts
  -- no change as the player's, below), while the host's last line said paused and the mod wants this copy paused,
  -- a copy found running is paused again in the same frame.
  if S.role == "friend" and S.hostPaused and S.setPaused == true and not S.pauseCatch and S.cfg.followSpeed
     and S.cfg.pauseCatch ~= false and nowH - (S.worldT or 0) < 10.0 and not rawget(C, "hold")
     and not (S.spMineT and nowH - S.spMineT < 0.6) then
    local Pl = rawget(C, "session")
    if not (Pl and Pl.leaving) then
      local okP, pz = pcall(isPaused)
      if okP and pz == false then
        pcall(setPaused, true); S.agree = false
        S.stats.loadRepause = (S.stats.loadRepause or 0) + 1
        if S.stats.loadRepause <= 5 then log("clock: the game ran this copy by itself %.1f s after its load (speed %.2f) while the host is paused: paused again (%d)", nowH - (S.worldT or 0), tonumber(S.eng and S.eng.gameSpeed) or -1, S.stats.loadRepause) end
      end
    end
  end
  if S.dilK and hT and S.cfg.followSpeed and S.cfg.clockLag ~= false and nowH >= (S.speedHold or 0) and not rawget(C, "hold") and not S.pauseCatch then
    local silent = nowH - hT
    local want
    -- the hold ends when the host's next state line comes; when this copy is on its way out of the co-op game (the
    -- session module's way out: the host said goodbye, Steam says it left, or its silence passed the limit, 30 s);
    -- and after cfg.holdMax s (60) whatever else happens, so that no copy is ever left standing.
    -- (sitting hk1: with an end after 10 s the friend ran on while the host still stood, was ahead when the host
    --  came back at 13 s, and had to wait for it: a day could have turned before the host's in between)
    local Ps = rawget(C, "session")
    local away = Ps and Ps.leaving
    if silent > (S.cfg.holdMax or 60.0) or away then if S.dilHeldNow then want = 50 end
    elseif silent > ((S.dilK > 75) and (S.cfg.holdFast or 0.1) or (S.cfg.holdAfter or 0.25)) then want = math.max(1, math.floor((S.cfg.clockMin or 0.02) * 50 + 0.5)) end
    if want and S.dilK ~= want then
      S.dilK = want; S.dilT = nowH
      if want == 50 then S.dilHeldNow = nil
      else
        S.dilHeldNow = true; S.stats.dilHeld = (S.stats.dilHeld or 0) + 1
        if S.stats.dilHeld <= 3 then log("clock: nothing of the host for %.2f s: this copy's clock waits (%d)", silent, S.stats.dilHeld) end
      end
      pcall(function() local GS = S.GS; if not valid(GS) then GS = StaticFindObject("/Script/Engine.Default__GameplayStatics"); S.GS = GS end; GS:SetGlobalTimeDilation(S.p1, want / 50) end)
    end
  elseif S.dilK and S.dilK > 150 and os.clock() - (S.dilSeen or 0) > 0.3 then
    S.dilK = 50; S.dilT = os.clock(); S.stats.dilDropped = (S.stats.dilDropped or 0) + 1
    pcall(function() local GS = S.GS; if not valid(GS) then GS = StaticFindObject("/Script/Engine.Default__GameplayStatics"); S.GS = GS end; GS:SetGlobalTimeDilation(S.p1, 1.0) end)
  end
  for i, line in ipairs(lines) do
    local w = words(line); local kind = w[3]
    -- (lane 76) new squads that wait are made before the first line that is not about them (see flushNew)
    -- (task 82s) THE MEN'S LINE OF A WAITING SQUAD DOES NOT END THE WAIT. Since task 82k the host sends "MU <squad>"
    -- right after each new squad's N line, so every N line was made alone, at its own line: l89ag day 365, a rival army
    -- of four squads (126 men, one frame on the host) stood here as 54 men for 0.18 s (unit count 445, 499, 572; the
    -- host never had 499). An MU or MH line about a waiting squad is kept and handled right after the squads are
    -- made (flushNew); one about another squad lets them wait on. Test switch: Coop.m82nLate = false (as before).
    local keptLate = false
    if S.pendN and (kind == "MU" or kind == "MH") and C.m82nLate ~= false then
      if S.pendN.set[tonumber(w[4]) or -1] then local L = S.pendN.late or {}; S.pendN.late = L; L[#L + 1] = w end
      keptLate = true
    end
    if S.pendN and not keptLate and kind ~= "N" and not ((kind == "D" or kind == "G" or kind == "MT" or kind == "ML" or kind == "MS") and not S.pendN.set[tonumber(w[4]) or -1]) then
      flushNew(S, sc, "before the host's " .. tostring(kind) .. " line")
    end
    if keptLate and S.pendN and S.pendN.set[tonumber(w[4]) or -1] then kind = nil end      -- handled in flushNew
    S.lineEnd = ends[i]                                -- (join) where this line ends in the host's file as this copy has it
    -- (lane 44) the host's goodbye (BYE) and "loading" (HL) count in every state, also during a join (coop_session.lua)
    if (kind == "BYE" or kind == "HL") and C.session then pcall(C.session.line, S, w) end
    if C.hold and kind ~= "J" then kind = nil end      -- a join or repair is in progress: only join messages count
    -- (join) A single friend's resync: this copy alone loaded a save the host took while it kept running, and is now
    -- reading again what the host sent since that save (rewind above). Those lines are applied in order like live
    -- ones, with three differences:
    --   * state lines (S) are skipped: only the newest squad state counts, and it follows live within a moment;
    --   * a town line of this player's own (the host applied it after the save) is applied here like anybody
    --     else's: the fresh world does not have it. Live, an own line coming back is ignored (coop_town.lua);
    --   * the host's refusal of one of this player's actions is skipped: the fresh world never had that action.
    local rp = S.replay
    if rp then
      if not ends[i] or ends[i] > rp.to then
        log("join: read again %d lines the host sent while this copy loaded (%d state lines skipped, %d own town lines applied, %d refusals skipped) in %.2f s", rp.n, rp.skipS, rp.own, rp.nak, os.clock() - rp.t)
        S.replay = nil
      elseif kind then
        rp.n = rp.n + 1
        if kind == "S" then rp.skipS = rp.skipS + 1; kind = nil
        elseif kind == "T" and w[6] == "NAK" and (w[7] or ""):sub(1, #S.name + 1) == S.name .. ":" then rp.nak = rp.nak + 1; kind = nil
        elseif kind == "T" and w[4] == S.name then w[4] = S.name .. "~"; rp.own = rp.own + 1 end
      end
    end
    if kind == "S" then
      S.stats.states = (S.stats.states or 0) + 1; S.lastStateWall = tonumber(w[2])
      local hs, hp, hclk = tonumber(w[4]), w[5] == "1", tonumber(w[6])
      if hclk and hclk > 0 then S.hclk = hclk end                     -- (task 82j) the host's clock, for C.m82fn.dayWait
      S.hostSpeed = hs; S.hostPaused = hp
      if not hp and hs and hs > 0.5 then S.lastRunSpeed = hs end
      -- Follow the host's pause and speed, except for a moment after this player changed them (the change is on its
      -- way to the host and comes back with the next state). If this copy's clock is behind the host's (a tutorial page
      -- held it, a slow frame), run a little faster until it has caught up; if ahead, a little slower.
      -- (lane 82f, run pzF) the player's own pause on this copy: the host's paused line is its echo; the catch-up may
      -- start inside the second the follow rule waits after the press (else it started 1.5 s after the press)
      if S.cfg.followSpeed and hp and hclk and hclk > 0 and os.clock() < (S.speedHold or 0) and S.setPaused == true and isPaused()
         and S.cfg.pauseCatch ~= false and not rawget(C, "hold") then
        if pcStart(S, hclk) then S.speedHold = 0; pcall(pauseCatchStep, S) end
      end
      if S.cfg.followSpeed and os.clock() >= (S.speedHold or 0) then
        -- S.agree: this copy's pause and speed were seen equal to what the mod set. Whenever the mod sets something
        -- new it is false until the game shows it; only a change away from an agreed state is the player's own
        -- (session 17: right after a resync the friend's fresh speed 1 was sent to the host as if the player chose it).
        -- (lane 82f) a paused line while this copy is behind the host's stated clock: the pause catch-up (above)
        if hp and hclk and hclk > 0 and S.cfg.pauseCatch ~= false and not rawget(C, "hold") then
          pcStart(S, hclk)
        elseif S.pauseCatch then
          S.pauseCatch = nil; S.agree = false
          log("clock: the host runs again before this copy caught up with its pause: the normal rule")
        end
        if S.pauseCatch then pcall(pauseCatchStep, S)
        elseif hp ~= isPaused() or (not hp and S.p1.bIsPlayerPaused) then setPaused(hp); S.agree = false end
        -- Catching up with the host's clock goes through the engine's time scale, never through the game speed: the
        -- game speed stays exactly the host's button value (1, 4 or 8). First session between two PCs (2026-11-11): a
        -- catch-up speed such as 1.18 or 4.90 made the HUD show "paused" (it knows only the button values), and when
        -- the friend un-paused, that odd speed went to the host as if he had chosen it. Measured: time scale 2 at
        -- game speed 1 runs the game clock 2.04 times as fast, and the game does not touch the time scale itself.
        local dil = 1.0
        if not hp and hclk and hclk > 0 then
          local gap = hclk - gameClock()                                  -- in game days
          -- (lane 64, 0.2.6) AFTER A LOAD the copy starts at the beginning of the save's day while the host ran on: it is
          -- the rest of that day and the loading time behind (measured 0.6 to 1.7 days). With the rule below (at most 3
          -- times, 4 per day of gap) the last half day alone took over 10 s: the friend's day number turned 3 to 6.3 s
          -- after the host's for one or two days (rl1 to rl4). Until the first gap of this world within 0.02 days (at
          -- most cfg.catchFor s after the first gap measured in this world: a paused host measures none) the time scale
          -- goes up to cfg.catchMax and follows the gap cfg.catchGain
          -- times as steeply. Steady following (a slow frame, a held clock) keeps the old rule.
          if S.catchW ~= S.worlds then S.catchW = S.worlds; S.catching = S.role == "friend"; S.catchT = os.clock(); S.catchGap = gap end
          local nowC = os.clock()
          if nowC - (S.catchPrev or -1) > 0.005 then S.catchFrame = math.min(math.max(nowC - (S.catchPrev or nowC), 0.02), 1.0); S.catchPrev = nowC end
          local frame = S.catchFrame or 0.07
          local _, off = clockDil(gap, hs, S.catching, frame, S.cfg)        -- (lane 64, round 5) off: how far from its place
          if S.catching and (math.abs(off) <= 0.02 or (S.cfg.clockLag ~= false and off < 0) or os.clock() - (S.catchT or 0) > (S.cfg.catchFor or 30.0) or S.cfg.catchMax == false) then
            if S.cfg.catchMax ~= false then log("clock: this copy was %.2f days behind the host after its load; within 0.02 days after %.2f s", S.catchGap or 0, os.clock() - (S.catchT or 0)) end
            S.catching = false
          end
          -- (rl5, host at speed 8: with one cap and one gain for every speed this copy ran PAST the host: 1.86 days behind,
          --  0.9 s later 0.55 days ahead, its next day 0.5 s before the host's, 6.7 s until within 0.02. A frame of the
          --  catch-up is long, and at speed 8 one frame at 16 times was a fifth of a day and more.) So the scale is held
          --  three ways: time scale times game speed at most 64 (16 at most); the gain falls with the speed (a day is
          --  40 s / speed: measured 10 s at speed 4, 5 s at speed 8); and one frame, as long as the last one, never
          --  closes more than half of the gap.
          -- (several state lines can be read in one tick: the frame's length is taken between ticks only)
          -- (lane 64, round 5) the rule itself is clockDil (above friendInbox); a copy that has just left the catch-up
          -- takes the steady rule's scale from this line on
          dil, off = clockDil(gap, hs, S.catching, frame, S.cfg)
          S.clockGap = off; S.clockRaw = gap
        end
        -- (lane 47, round two) the engine's time scale and its pause are asked of the game at most every 0.25 s (or
        -- at once when the wanted scale changed), not at every state line (20 a second): the game itself changes
        -- neither (only a full screen pauses it; it is then let run at most 0.25 s later than before)
        local dk = math.floor(dil * 50 + 0.5); S.dilSeen = os.clock()
        if S.pauseCatch then dk = S.dilK end                                   -- (lane 82f) its own time scale
        if not S.pauseCatch and (dk ~= S.dilK or os.clock() - (S.dilT or 0) >= 0.25) then S.dilK = dk; S.dilT = os.clock(); S.dilHeldNow = nil; pcall(function()
          local GS = S.GS; if not valid(GS) then GS = StaticFindObject("/Script/Engine.Default__GameplayStatics"); S.GS = GS end
          if math.abs(GS:GetGlobalTimeDilation(S.p1) - dil) > 0.02 then GS:SetGlobalTimeDilation(S.p1, dil) end
          -- (lane 20) The game's full screens pause the engine as well as the speed (setGamePausedInclVamp calls
          -- SetGamePaused; measured). With only the speed put back (above, below), this copy stood still behind the
          -- open screen: a "Cold!" popup that only the friend's game showed held its clock at day 299.000 while the
          -- host ran on to day 305 (lane_s21_20 report). Time runs on behind a full screen, as the speed rule intends.
          if not hp and os.clock() - (S.worldT or 0) > 10.0 and GS:IsGamePaused(S.p1) then
            GS:SetGamePaused(S.p1, false); S.stats.engineUnpaused = (S.stats.engineUnpaused or 0) + 1
            if S.stats.engineUnpaused <= 5 then log("speed: this copy's game had paused itself behind a screen while the host runs: time runs on (%d)", S.stats.engineUnpaused) end
          end
        end) end
        if not hp and math.abs(S.eng.gameSpeed - hs) > 0.02 then S.eng:setGameSpeed(hs); S.agree = false end
        if not S.pauseCatch then S.setPaused = hp; S.setSpeed = hp and S.setSpeed or hs end
      end
      allSquads()
      local clockNow = os.clock(); S.seenT = S.seenT or {}
      if w[8] == "F" then S.fullN = (S.fullN or 0) + 1; S.lastFullT = clockNow end      -- a full list: every squad the host has
      if w[7] and w[7] ~= "-" then for entry in w[7]:gmatch("[^;]+") do
        local f = {}; for x in entry:gmatch("[^,]+") do f[#f + 1] = x end
        local H = { h = toLocal(tonumber(f[1])), hh = tonumber(f[1]), n = tonumber(f[2]), ctl = tonumber(f[3]), tgt = toLocal(tonumber(f[4])), tx = tonumber(f[5]), ty = tonumber(f[6]), tz = tonumber(f[7]),
                    push = tonumber(f[8]), behav = tonumber(f[9]), cx = tonumber(f[11]), cy = tonumber(f[12]), eng = f[13] == "1", rs = tonumber(f[14]), wall = tonumber(w[2]), run = tonumber(f[15]), spd = f[16] and tonumber(f[16]) / 10, face = tonumber(f[17]), len = f[18] and tonumber(f[18]) * 10,
                    rod = tonumber(f[19]) }     -- (task 82j) the host's Squad.ralliedOnDay (full lines only; an older host: nil)
        H.sk = {}; if f[10] and f[10] ~= "-" then for k in f[10]:gmatch("%d+") do H.sk[#H.sk + 1] = tonumber(k) end end
        if H.h and H.n then
          S.host[H.h] = H; S.seenT[H.h] = clockNow
          -- (lane 90) an entry of the host for a young squad that names a target, a fight, a rout or a raid: the young
          -- way is closed for good (see youngStir)
          local Yg = S.young and S.young[H.h]
          if Yg and not Yg.stirred then
            local raid = false; for _, k in ipairs(H.sk) do if k == RAIDING then raid = true end end
            if (tonumber(f[4]) or 0) ~= 0 or H.eng or H.ctl == FLEEING or raid then Yg.stirred = "the host's state"; Yg.stirT = clockNow end
          end
          -- (lane 47, round two) a squad whose entry is the very text of the last one (nothing changed on the host) is
          -- mirrored again at most every 0.25 s, not at every state line (20 a second; mirror reads the squad's whole
          -- state through the game, about 25 values): a change on the host is mirrored at once as before; a squad of
          -- this copy that drifted from an unchanged host entry is corrected at most 0.25 s later
          local MM = S.mirE or {}; S.mirE = MM; local last = MM[H.h]
          if not (last and last.e == entry and clockNow - last.t < 0.25) then
            if last then last.e = entry; last.t = clockNow else MM[H.h] = { e = entry, t = clockNow } end
            local ok, e = pcall(mirror, H); if not ok then countErr(S, "mirror", e) end
          else S.stats.mirrorSame = (S.stats.mirrorSame or 0) + 1 end
        end
      end end
      pcall(C.m82fn.jsCommit, S)                       -- (task 82n) the names read before this squad line are its snapshot's
      -- The host's full list is the truth for every squad that is not the player's (bandit groups are rolled by each
      -- copy: session 17). Each time a full list arrives (4 times a second), a squad that is not on it is removed here
      -- at once (the user's rule, session 19). A new squad on the host is announced ("N") in the line before the list
      -- that first holds it, so it is never removed by mistake. The first two lists after a load are skipped.
      --   status: the 8 s and 2 s versions of this rule ran live (README session 19); this immediate form: see README
      if w[8] == "F" and not C.hold then
        if S.fullWorld ~= S.worlds then S.fullWorld = S.worlds; S.fullSeen = 0 end
        S.fullSeen = S.fullSeen + 1
        if S.fullSeen >= 3 then
          for _, h in ipairs(allSquads()) do
            S.removing = S.removing or {}
            if sqValid(h) and not S.mine[h] and S.seenT[h] ~= clockNow and clockNow - (S.removing[h] or -10) > 2.0 and not (S.rmQ and S.rmQ[h]) then
              S.removing[h] = clockNow                     -- the game takes a moment to remove it: ask once
              S.stats.orphans = (S.stats.orphans or 0) + 1
              pcall(removeSafe, h, "exists here but not on the host")
            end
          end
        end
      end
    elseif kind == "UB" then      -- (lane 64, task 64f) the host's tick in which its bodies changed begins: its death lines wait for its UE
      if C.bodyHold.open then bodyRelease(S, "at the next UB (its UE not read)") end
      if C.m64bodyTick ~= false then C.bodyHold.open = true; C.bodyHold.t = os.clock() end
    elseif kind == "UE" then      -- (lane 64, task 64f) ... and ends: every death line read since its UB dies now, in the order read
      bodyRelease(S, "UE")
    elseif kind == "D" then
      -- (lane 64, task 64f) the men named now; their deaths now, or at the host's UE when held (C.bodyHeld)
      local doomed = deathVictims(S, w)
      if not C.bodyHeld(function() local okD, eD = pcall(killVictims, S, doomed); if not okD then countErr(S, "D", eD) end end, "D " .. tostring(w[4])) then killVictims(S, doomed) end
    elseif kind == "MT" then      -- MT <host squad> <marks>: the men of another lord's militia unit on the host (round 2)
      local h = toLocal(tonumber(w[4]))
      if h and w[5] then S.hostToks = S.hostToks or {}; local set = {}; for x in w[5]:gmatch("[^,]+") do set[x] = true end; S.hostToks[h] = set
        S.hostTokT = S.hostTokT or {}; S.hostTokT[h] = os.clock()       -- (lane 82, int8) when the names came (milFlush waits for fresh ones)
        local nSet = 0; for _ in pairs(set) do nSet = nSet + 1 end      -- (task 82n) kept aside for the join step until this pass's squad line
        C.m82fn.js(S).pend[h] = { set = set, n = nSet, t = os.clock() } end
    elseif kind == "ML" then      -- (lane 82, task 82e) ML <host squad> <rally status> <assigned marks> <equipped marks>
      local h = toLocal(tonumber(w[4]))
      if h and w[6] and w[7] then
        local function seq(x) local t = {}; if x ~= "-" then for m in x:gmatch("[^,]+") do t[#t + 1] = m end end; return t end
        S.hostLists = S.hostLists or {}
        local key = w[5] .. " " .. w[6] .. " " .. w[7]
        local L = S.hostLists[h]
        if not (L and L.key == key) then
          local rs = tonumber(w[5]) or 0
          L = { rs = rs, a = seq(w[6]), e = seq(w[7]), key = key, t = os.clock(), home = L and L.home }
          if rs == 0 then L.home = { a = L.a, e = L.e, key = key } end      -- the last lists of the unit at home
          S.hostLists[h] = L
        end
      end
    elseif kind == "RC" then      -- (task 82m) RC <host squad> <1|0>: a retinue at home on the host with men being called up (retHint)
      local h = toLocal(tonumber(w[4]))
      if h then
        S.retCall = S.retCall or {}
        if w[5] == "1" then
          local R = S.retCall[h]
          if not R then R = { t0 = os.clock() }; S.retCall[h] = R; S.stats.retCall = (S.stats.retCall or 0) + 1 end
          R.t = os.clock()
        -- (task 82n) "RC <squad> 0" no longer drops the hint: it runs out 1 s after the host's last "1". The host sends
        -- the 0 in the tick its retinue is up, just before the squad line that says so, and a friend that read the 0
        -- and not yet that squad line had neither the hint nor the retinue up: its militia went up alone and the
        -- retinue stayed home for the whole call-up (jn82n0 s1Hx1 and s8Fx2, jn82n1 s1Hx1: the timeline fits, the split read itself is not logged)
        elseif S.retCall[h] then S.retCall[h].off = os.clock() end
      end
    elseif kind == "MU" then      -- (task 82k) MU <host squad> <n> <mark>=<stamina>,<morale>,<experience>[,<gear>];...
      local okMu, eMu = pcall(C.m82fn.muGot, S, w)
      if not okMu then countErr(S, "muGot", eMu) end
    elseif kind == "MH" then      -- (task 82p) MH <host squad> <mark>=<helmetType>;... | MH <host squad> -
      local okMh, eMh = pcall(C.m82fn.mhGot, S, w)
      if not okMh then countErr(S, "mhGot", eMh) end
    elseif kind == "MS" then      -- (lane 82, task 82f item 6) MS <host squad> <mark>:<stamina in thousandths>,...
      local h = toLocal(tonumber(w[4]))
      if h and w[5] and C.m82stamina ~= false and sqValid(h) then
        local want = {}
        for tk, v in w[5]:gmatch("([^,:]+):(%-?%d+)") do want[tk] = tonumber(v) / 1000 end
        local n = 0
        for _, e in ipairs(aliveList(h)) do
          local v = want[e.tok]
          if v then pcall(function() if math.abs((tonumber(e.u.stamina) or 0) - v) >= 0.001 then e.u.stamina = v; n = n + 1 end end) end
        end
        if n > 0 then S.stats.msSet = (S.stats.msSet or 0) + n end
        S.msHold = S.msHold or {}; S.msHold[h] = { v = want, t = os.clock() }   -- held every tick until the next line (msTick)
      end
    elseif kind == "HOLD" then    -- HOLD 1|0: the host's world stands still behind a game screen (the S line says "paused")
      if w[4] == "1" then
        if not S.hostHold or os.clock() - (S.hostHoldSaid or 0) >= 30.0 then C.notify("info", "The host has a game screen open: the game waits"); S.hostHoldSaid = os.clock() end
        S.hostHold = true
      else
        if S.hostHold then C.notify("info", "The host closed the screen: the game runs again") end
        S.hostHold = false
      end
    elseif kind == "G" then
      local h = toLocal(tonumber(w[4])); if C.men and C.men.squadGone then pcall(C.men.squadGone, h) end   -- (lane 43)
      if sqValid(h) then removeSafe(h, "gone on the host") end
    elseif kind == "N" then       -- N <host number> <unit type> <owner> <x> <y> <z> <count>: a squad was created on the host
      if C.nBatch == false then makeSquad(S, sc, w)
      else
        local Q = S.pendN
        if not Q then Q = { t = os.clock(), world = S.worlds, set = {} }; S.pendN = Q end
        Q[#Q + 1] = w; local hh = tonumber(w[4]); if hh then Q.set[hh] = true end
      end
    elseif kind then C.dispatch("host", w, line) end
  end
  if S.pendN and (os.clock() - S.pendN.t >= (S.cfg.newHold or 0.15) or S.pendN.world ~= S.worlds or C.hold) then flushNew(S, sc, "no other line came") end
  -- (lane 64, task 64f) held death lines: a load drops them (they name the world before); a UE not read 1.0 s after
  -- its UB: carried out now
  local BH = C.bodyHold
  if BH.open or #BH.q > 0 then
    if C.hold then bodyDrop(S, "a load holds the world")
    elseif os.clock() - BH.t > 1.0 then bodyRelease(S, "1.0 s after its UB (its UE not read)") end
  end
end
C.friendInboxFn = friendInbox    -- (lane 76) for the desk test
C.hostInboxFn = hostInbox        -- (lane 82, task 82g) for the desk test
C.mil82 = { flush = milFlush, tick = milTick, many = rallyMany, mirror = mirror,   -- (lane 82) for the desk test (tests/lane82/t_mil82.lua)
  listTick = listTick, dealAsHost = dealAsHost, listsBeforeCall = listsBeforeCall,   -- (task 82e) tests/lane82/t_lists82.lua
  rsTick = C.m82fn.rsTick, retShortTick = C.m82fn.retShortTick, msTick = C.m82fn.msTick }                                                                  -- (task 82f)

-- friend's copy never decides a fight: enemy lords' decisions off, nobody can hurt anybody
local function friendUpkeep()
  local S = C.s
  local f = S.eng.drawDebugFlags; local has = false
  for i = 1, #f do if un(f[i]):ToString() == "disableAI" then has = true end end
  if not has then f[#f + 1] = FName("disableAI"); log("enemy decisions switched off") end
  -- With the native piece on, this copy cannot kill in combat at all (arrows included), so the soldiers keep their real
  -- numbers. Without it, the numbers below stop melee deaths only (arrows still kill: README session 16).
  local nat = C.patch and C.patch.fn and C.patch.status and C.patch.status()
  -- (lane 52) the stand-in below writes def and block 10000, and the game's stamina tick (4D8E1D0) takes a sprinting
  -- man's stamina by (1 + 0.065 def + 0.13 block) x 0.0015 a step: such a man has none left within a second of a sprint
  -- and walks the rest of a charge (lane 48's r2: the friend's militia and company 230-250 m behind the host's, which
  -- sprinted). It ran whenever the native NOKILL was not read as "on" at that moment: the first ticks of a world (before
  -- NOKILL ON is sent), a status read between two writes. So with the native piece loaded it runs only when P1 is
  -- really unavailable (another game build), and the men it changed get their own numbers back once P1 is on.
  if nat then
    local p1 = nat.items and nat.items.P1
    if p1 and p1.state == "on" then
      S.nativeNoKill = true; S.p1WaitT = nil
      if S.nkOrig and next(S.nkOrig) then
        local n = 0
        for a, o in pairs(S.nkOrig) do if valid(o.u) then pcall(function() local u = o.u; u.att = o.att; u.rangedAtt = o.ra; u.charge = o.ch; u.armorPierce = o.ap; u.def = o.def; u.block = o.bl end); n = n + 1 end; S.nkOrig[a] = nil end
        log("NOKILL on natively: %d men got their own fight numbers back (the stand-in had set them)", n)
      end
      return
    end
    -- not decided yet (scanning, or NOKILL ON not applied yet): wait for the native piece; but the DLL gone "off"
    -- (internal failures: every patch out) or P1 still not on after 5 s counts as unavailable, so a friend is never
    -- left without either guard
    local stuck = false
    if not (p1 and p1.state == "unavailable") and nat.state ~= "off" then
      S.p1WaitT = S.p1WaitT or os.clock(); stuck = os.clock() - S.p1WaitT > 5.0
      if not stuck then return end
    end
  end
  S.nativeNoKill = false
  S.nkOrig = S.nkOrig or {}
  -- (lane 52, round 2) the attack numbers are 0 always; def and block 10000 only while the squad is engaged. The
  -- stamina tick reads def and block only for a squad that is NOT engaged (a raised squad's sprint: the formula above);
  -- an engaged squad loses stamina at a flat rate (0.001 a step, the Squad's isEngaged +36Bh), and a melee happens only
  -- there. Out of the fight the men have their own def and block again, so a sprint costs what it costs on the host.
  for _, h in ipairs(allSquads()) do
    if sqValid(h) then
      local list = unitsOf(h); local K = S.sq[h]
      local eng = false; pcall(function() eng = S.sc:GetSquad({ Value = h }).isEngaged and true or false end)
      if #list > 0 and (not K or K.n ~= #list or list[1].att ~= 0.0 or K.eng ~= eng) then
        for _, u in ipairs(list) do
          local a = u:GetAddress(); local o = S.nkOrig[a]
          if not o then o = { u = u, att = u.att, ra = u.rangedAtt, ch = u.charge, ap = u.armorPierce, def = u.def, bl = u.block }; S.nkOrig[a] = o end
          u.att = 0.0; u.rangedAtt = 0.0; u.charge = 0.0; u.armorPierce = 0.0
          if eng then u.def = 10000.0; u.block = 10000.0 else u.def = o.def; u.block = o.bl end
        end
        S.sq[h] = { n = #list, eng = eng }; S.stats.nokill = (S.stats.nokill or 0) + 1
      end
    end
  end
end

-- ---------------------------------------------------------------- driver
-- Test switch link/dev_crumbs.txt: in the first three ticks after a world attaches a log line is written BEFORE every
-- step of the tick, so the last line of a dead copy's log names the step it died in (the log is closed after each line).
-- (lane 47, round three) test switch link/dev_trace.txt: every step of every tick is also written over the first line
-- of link/<name>_trace.txt (kept open, flushed): after a close it names the step the copy died in. C.trace(what) lets a
-- module name its own steps the same way.
local TPAD = string.rep(" ", 60) .. "\n"
local function trace(what) local tf = C.traceF; if tf then tf:seek("set", 0); tf:write(what, TPAD); tf:flush() end end
C.trace = trace
local function crumb(S, what) if S.crumbOn then log("crumb: %s", what) end; if C.traceF then trace(what) end end
-- (lane 47, round three) with the trace switch on and Coop.traceHook = { <module> = true } set from the console, every
-- call into the mod loader (a C function) made during that module's tick is written to the trace too: the called
-- function's name and the first line up the stack that lies in the module's own file (and the line that made the
-- call), written when it changes. Test only: it costs several microseconds a call.
local hookMod, hookLast
local function hookFn()
  local i = debug.getinfo(2, "Sn"); if not i or i.what ~= "C" then return end
  local c = debug.getinfo(3, "Sl"); if not c then return end
  local own, olv = c, nil
  for lv = 3, 10 do local x = debug.getinfo(lv, "Sl"); if not x then break end; if x.short_src:find(hookMod, 1, true) then own = x; olv = lv; break end end
  local loc = string.format("%s %s %s:%d <- %s:%d", hookMod, tostring(i.name), c.short_src:match("[^/\\]*$"), c.currentline or -1, own.short_src:match("[^/\\]*$"), own.currentline or -1)
  -- Coop.traceHookLine = <line>: at that line of the module's file, the key of its local "e" (a board entry) as well
  local hl = rawget(C, "traceHookLine")
  if hl and olv and own.currentline == hl then
    local ev
    for k = 1, 40 do local nm, v = debug.getlocal(olv, k); if not nm then break end; if nm == "e" and type(v) == "table" then ev = v end end
    if not ev then local f = debug.getinfo(olv, "f").func; for k = 1, 40 do local nm, v = debug.getupvalue(f, k); if not nm then break end; if nm == "e" and type(v) == "table" then ev = v; break end end end
    if ev then loc = loc .. " e.key=" .. tostring(rawget(ev, "key")) .. " addr=" .. string.format("%X", math.tointeger(rawget(ev, "addr")) or 0) end
  end
  if loc ~= hookLast then hookLast = loc; trace(loc) end
end

-- ---- lane 45: the core's steps timed (C.cost.step "core:<step>"), by wrapping them here once, so the driver below
-- stays as it is. A wrapper passes every argument and every result through.
do
  local function timed(f, name)
    return function(...)
      local t0 = os.clock()
      local a, b, c = f(...)
      kAdd(name, (os.clock() - t0) * 1000)
      return a, b, c
    end
  end
  hostInbox = timed(hostInbox, "core:inbox"); friendInbox = timed(friendInbox, "core:inbox")
  hostSnapshot = timed(hostSnapshot, "core:snapshot"); watch = timed(watch, "core:watch")
  removeTick = timed(removeTick, "core:upkeep"); friendUpkeep = timed(friendUpkeep, "core:upkeep")
  C.costTimed = timed                  -- the end of this file wraps C.scrubClose, C.scrubQuests, C.quietHelper the same way
end
-- (lane 65) TEST SWITCH dev_slowopen.txt in the link folder (looked for every 5 s): while it is there, every io.open of
-- the mod's Lua first waits <ms> on the game thread (the file's first number, else 2), as on a PC whose real-time scan
-- makes each open slow (a friend's PC, 2026-11-17). The native pieces' own opens are not slowed. Test only.
local ioOpen0 = rawget(_G, "COOP_IO_OPEN0") or io.open; _G.COOP_IO_OPEN0 = ioOpen0
local function slowOpenCheck()
  local f = ioOpen0(LINK .. "dev_slowopen.txt", "rb")
  local ms = f and (tonumber((f:read("a") or ""):match("%d+%.?%d*") or "") or 2) or nil
  if f then f:close() end
  -- and dev_linkreopen.txt: the link files are opened again at every read, as before lane 65 (the "before" of a run)
  local r = ioOpen0(LINK .. "dev_linkreopen.txt", "rb"); if r then r:close() end
  if (r ~= nil) ~= (C.linkReopen == true) then C.linkReopen = r ~= nil or nil; log("test switch dev_linkreopen.txt: link files opened again at every read %s", r and "ON" or "OFF") end
  if ms == C.slowOpenMs then return end
  C.slowOpenMs = ms
  if ms then
    io.open = function(p, m) local t = os.clock(); while (os.clock() - t) * 1000 < ms do end; return ioOpen0(p, m) end
    log("test switch dev_slowopen.txt: every open of the mod's Lua waits %.1f ms from now on", ms)
  else io.open = ioOpen0; log("test switch dev_slowopen.txt gone: opens no longer slowed") end
end
local function body()
  local S = C.s; local clock = os.clock()
  local roleN0 = S.roleN                                      -- (lane 62) C.setRole counts its calls: see the module loop below
if not C.traceF and clock - (S.traceT or -10) > 5.0 then S.traceT = clock; local tf0 = io.open(LINK .. "dev_trace.txt", "rb"); if tf0 then local tx = tf0:read("*a") or ""; tf0:close(); C.traceF = io.open(LINK .. S.name .. "_trace.txt", "w+b"); for hm in tx:gmatch("hook=([%w_]+)") do C.traceHook = rawget(C, "traceHook") or {}; C.traceHook[hm] = true end; C.traceGc = tonumber(tx:match("gc=(%d+)")); C.traceStale = tx:find("stale=1", 1, true) ~= nil end end   -- (lane 47, round three: test switch dev_trace.txt)
  -- (test switch dev_trace.txt with the word gc=<s>: the engine's clean-up is run every <s> seconds, so that an object
  -- the game has destroyed is freed soon after; a test's way to meet freed memory, never in a player's game)
  if C.traceF and rawget(C, "traceGc") and clock - (S.tGcT or 0) >= C.traceGc then S.tGcT = clock; pcall(function() StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):CollectGarbage() end) end
  if clock - (S.slowT or -10) > 5.0 then S.slowT = clock; slowOpenCheck() end   -- (lane 65) test switch dev_slowopen.txt
  if S.role == "idle" then
    -- Not a co-op game (a solo game, or the title screen before anything was chosen): the mod changes nothing. Only the
    -- menu, the Steam link and the native piece keep ticking, so the player can start hosting or accept an invite.
    objs()
    for name, m in pairs(C.modules) do
      if m.idle then local ok, e = pcall(m.idle, S, clock); if not ok then countErr(S, name .. ".idle", e) end end
    end
    return
  end
  if S.role == "friend" then ensureHooks() end
  if not objs() then
    -- no world (main menu, or a level is loading): only join messages matter, e.g. "load this save" for a friend at the menu
    if clock - S.tIn >= 0.05 then
      S.tIn = clock
      local from = S.role == "friend" and { "host" } or S.peers
      for _, peer in ipairs(from) do
        local lines, ends = recv(peer)
        for i, line in ipairs(lines) do local w = words(line); S.lineEnd = ends[i]; if w[3] == "J" then C.dispatch(peer, w, line)
          elseif S.role == "friend" and (w[3] == "BYE" or w[3] == "HL") and C.session then pcall(C.session.line, S, w) end end   -- (lane 44)
      end
    end
    for name, m in pairs(C.modules) do
      if m.idle then local ok, e = pcall(m.idle, S, clock); if not ok then countErr(S, name .. ".idle", e) end end
    end
    return
  end
  S.crumbOn = (S.crumbN or 0) > 0; if S.crumbOn then S.crumbN = S.crumbN - 1 end
  crumb(S, "tick starts, role " .. tostring(S.role))
  -- (lane 59) A world's first tick: EVERY module's onWorld runs first, before anything else of the tick. Before, the
  -- host's lines were read (and handed to the modules' onMessage) ahead of the modules' onWorld, and inside the module
  -- loop one module's tick ran before another module's onWorld: a module could be asked for, or handed, an object it
  -- had kept from the world before. The modules run in no fixed order (pairs over C.modules: it differs from one
  -- start of the game to the next, lane 59 d1 / d2), so which module met which was a matter of the start.
  local fresh = S.worldSeen ~= S.worlds; S.worldSeen = S.worlds
  if fresh then
    for name, m in pairs(C.modules) do
      if m.onWorld then
        crumb(S, name .. ".onWorld")
        local ok, e = pcall(m.onWorld, S)
        if not ok then countErr(S, name .. ".onWorld", e) end
      end
    end
  end
  if #S.later > 0 then
    local keep = {}
    for _, L in ipairs(S.later) do if clock >= L.t then local ok, e = pcall(L.fn); if not ok then countErr(S, "later", e) end else keep[#keep + 1] = L end end
    S.later = keep
  end
  if S.role == "host" then
    local okM, eM = pcall(hostModeSpeed, S, clock); if not okM then countErr(S, "hostModeSpeed", eM) end   -- (lane 81)
    if clock - S.tIn >= 0.02 then S.tIn = clock; crumb(S, "hostInbox"); hostInbox() end
    -- a friend's rally that had to wait for the helper (it was placing a building): try again, give up after 5 s
    if S.rallyQ and next(S.rallyQ) then
      -- (task 82m) the units waiting for one spot together, in one request (a retinue under 5 men is called up only
      -- with a unit of 5: one by one it stayed at home)
      local spots = {}
      for h, q in pairs(S.rallyQ) do
        if clock - q.t > 5.0 or not sqValid(h) or sqState(h).rs ~= 0 then S.rallyQ[h] = nil
        else
          local key = string.format("%.0f,%.0f", q.x, q.y)
          local g = spots[key]; if not g then g = { x = q.x, y = q.y, z = q.z, list = {} }; spots[key] = g end
          g.list[#g.list + 1] = h
        end
      end
      for _, g in pairs(spots) do
        table.sort(g.list)
        if C.m82fn.rallyMany(g.list, g.x, g.y, g.z) then for _, h in ipairs(g.list) do S.rallyQ[h] = nil end end
      end
    end
    -- (lane 51) a friend has left the game when it said goodbye (its BYE line: the pause menu's Main Menu or Quit
    -- button), when Steam says it is no longer in the lobby, or after C.leftSilence s with nothing from it (the
    -- friend's own limit for a silent host, coop_session.lua: 30 s). A silence of 10 s is no leave: l51f2 (a friend
    -- copy's game thread stopped 9 s) and l51c2 (5.9 s) were told "left the game" while the friend played on.
    if clock - (S.tGone or 0) >= 1.0 then
      S.tGone = clock; S.gone = S.gone or {}; S.quiet = S.quiet or {}
      local sid = C.steamSlots and C.steamSlots()
      for _, p in ipairs(S.peers) do
        local h = S.heard and S.heard[p]
        -- (lane 62, part two) not while this host's Steam piece tries to get back into its lobby (S.linkWait,
        -- coop_ui.lua: 30 s at most): no friend is told as gone inside that window; its clock starts afresh after it
        if h and not C.hold and not (C.join and C.join.state) and not S.linkWait then
          local g = clock - h
          local off = sid and sid.seen[p] and not sid.now[p]          -- out of Steam's lobby for 3 s in a row (not one read)
          S.steamOff = S.steamOff or {}; if off then S.steamOff[p] = S.steamOff[p] or clock else S.steamOff[p] = nil end
          if off and clock - S.steamOff[p] >= 3.0 and not S.gone[p] then C.friendLeft(p, "Steam: no longer in the lobby", "steam")
          elseif g > C.leftSilence and not S.gone[p] then C.friendLeft(p, string.format("nothing from it for %.0f s", g), "silence")
          elseif g > 10.0 and not S.quiet[p] and not S.gone[p] then S.quiet[p] = true; log("%s silent for %.0f s: not told as gone (a goodbye, Steam's word or %.0f s)", p, g, C.leftSilence)
          elseif g <= 10.0 and (S.gone[p] or S.quiet[p]) then
            -- back: after a silence, any line; after Steam's word, in the lobby again and a line since; after a
            -- goodbye, a line 20 s or more after it (the goodbye line itself and the last beats come right after)
            local why, gt = S.goneWhy and S.goneWhy[p], S.goneT and S.goneT[p] or 0
            local back = not S.gone[p] or why == "silence" or (why == "steam" and not off and h > gt) or (why == "bye" and h > gt + 20.0)
            if back then
              if S.quiet[p] then log("%s heard again after %.1f s", p, g) end
              if S.gone[p] then
                log("%s is back (it had left: %s)", p, tostring(why))
                local text = ((S.display and S.display[p]) or p) .. " is back"
                C.notify("joined", text)
                local Jm = rawget(C, "join"); if Jm and Jm.tellAll then pcall(Jm.tellAll, "back", p, text) end   -- (lane 81) every friend sees it too
              end
              S.gone[p] = nil; S.quiet[p] = nil
            end
          end
        end
      end
    end
    -- (lane 28) orders of this copy's player that only the native piece can see (a path, an order against a building):
    -- the army module reads them here, before this tick's snapshot, so that friends get the order before the squad's
    -- new state
    if C.preOrders then crumb(S, "preOrders"); local okP, eP = pcall(C.preOrders, S, clock); if not okP then countErr(S, "preOrders", eP) end end
    do crumb(S, "retHint"); local okRh, eRh = pcall(C.m82fn.retHint, S, clock); if not okRh then countErr(S, "retHint", eRh) end end   -- (task 82m)
    crumb(S, "hostSnapshot"); hostSnapStep(S, clock)
  elseif S.role == "friend" then
    -- (lane 28) the same on a friend, before the watcher: a path order must not also go to the host as a plain move
    -- (measured: the host took the move and the path in that order and the squad then walked straight)
    if C.preOrders then crumb(S, "preOrders"); local okP, eP = pcall(C.preOrders, S, clock); if not okP then countErr(S, "preOrders", eP) end end
    do crumb(S, "ownTick"); local okO, eO = pcall(C.m82fn.ownTick, S, clock); if not okO then countErr(S, "ownTick", eO) end end   -- (task 82i: his held clicks to the host)
    crumb(S, "watch"); watch()
    if clock - S.tUp >= 0.5 then S.tUp = clock; crumb(S, "removeTick"); removeTick(clock); crumb(S, "friendUpkeep"); friendUpkeep() end
    do crumb(S, "rmFledTick"); local okRf, eRf = pcall(C.m82fn.rmFledTick, S, clock); if not okRf then countErr(S, "rmFledTick", eRf) end end
    do crumb(S, "rmAirTick"); local okRa, eRa = pcall(C.m82fn.rmAirTick, S, clock); if not okRa then countErr(S, "rmAirTick", eRa) end end   -- (task 82u: a squad that does not flee, every tick)   -- (task 82s: a fled squad's removal, every tick)
    do crumb(S, "dismissTick"); local okDs, eDs = pcall(C.m82fn.dismissTick, S, clock); if not okDs then countErr(S, "dismissTick", eDs) end end   -- (task 82t: a host company's dismissal pressed here)
    if clock - S.tIn >= 0.02 then S.tIn = clock; crumb(S, "friendInbox"); friendInbox() end
    -- (task 82h) SQJOIN's table from this tick's host lines BEFORE milFlush: the mirror's call-up runs there, and the men in
    -- their homes join inside that very call (the kit path's other caller)
    do crumb(S, "sqTick"); local okSq, eSq = pcall(C.m82fn.sqTick, S, clock); if not okSq then countErr(S, "sqTick", eSq) end
      crumb(S, "sqRelease"); local okSr, eSr = pcall(C.m82fn.sqRelease, S, clock); if not okSr then countErr(S, "sqRelease", eSr) end   -- (task 82h: the held men the host has)
      crumb(S, "joinStep"); local okJs, eJs = pcall(C.m82fn.joinStep, S, clock); if not okJs then countErr(S, "joinStep", eJs) end end   -- (task 82n: the join step)
    do crumb(S, "feTick"); local okFe, eFe = pcall(C.m82fn.feTick, S, clock); if not okFe then countErr(S, "feTick", eFe) end end   -- (task 82r: FLEEEND's table from this tick's host lines)
    if C.m82batch ~= false then crumb(S, "milFlush"); local okM, eM = pcall(milFlush, S, clock); if not okM then countErr(S, "milFlush", eM) end
      crumb(S, "milTick"); local okT, eT = pcall(milTick, S, clock); if not okT then countErr(S, "milTick", eT) end
      crumb(S, "rsTick"); local okR, eR = pcall(C.m82fn.rsTick, S, clock); if not okR then countErr(S, "rsTick", eR) end
      crumb(S, "msTick"); local okMs, eMs = pcall(C.m82fn.msTick, S, clock); if not okMs then countErr(S, "msTick", eMs) end
      crumb(S, "muTick"); local okMu, eMu = pcall(C.m82fn.muTick, S, clock); if not okMu then countErr(S, "muTick", eMu) end
      local okMh, eMh = pcall(C.m82fn.mhTick, S, clock); if not okMh then countErr(S, "mhTick", eMh) end   -- (task 82p)
      crumb(S, "fhTick"); local okFh, eFh = pcall(C.m82fn.fhTick, S, clock); if not okFh then countErr(S, "fhTick", eFh) end
      pcall(C.m82fn.muNotes, S)                                    -- (task 82q) the check's uv notes after the native write
      crumb(S, "cardTick"); local okCd, eCd = pcall(C.m82fn.cardTick, S, clock); if not okCd then countErr(S, "cardTick", eCd) end end   -- (lane 82, int8; task 82f: rsTick; task 82k: muTick; task 82l: fhTick, cardTick)
    if S.hostLists then crumb(S, "listTick"); local okL, eL = pcall(listTick, S, clock); if not okL then countErr(S, "listTick", eL) end   -- (lane 82, task 82e)
      crumb(S, "retShortTick"); local okRs, eRs = pcall(C.m82fn.retShortTick, S, clock); if not okRs then countErr(S, "retShortTick", eRs) end end   -- (task 82f item 4c)
    if S.young and next(S.young) ~= nil then crumb(S, "youngTick"); youngTick() end      -- (lane 90) every tick, after the inbox made new squads
    if clock - (S.tBeat or 0) >= 3.0 then S.tBeat = clock; send("H") end      -- "still here"
    -- The host heard and now silent for 10 s may have left (closed the game, crashed, lost the link): this player is
    -- told, as the host is told of a friend. Found by lane 29: the host's process ended and the friend saw nothing for 30 s.
    -- Not while this copy loads or joins, and not in the first 10 s of a world (the host's lines are read again then).
    -- (lane 44) Whether the host is GONE (and this copy goes back to the main menu) is decided in coop_session.lua:
    -- after the host's goodbye, or after a silence that no pause, load or hitch makes. Nobody plays on alone.
    if clock - (S.tGoneF or 0) >= 1.0 then
      S.tGoneF = clock; S.gone = S.gone or {}
      local h = S.heard and S.heard["host"]
      if h and not C.hold and not (C.join and C.join.state) and clock - (S.worldT or 0) > 10.0 then
        if clock - h > 10.0 and not S.gone.host and not (C.session and C.session.loadT) then   -- (lane 44) not while the host said it loads
          S.gone.host = true; log("the host has been silent for %.0f s: this player is told", clock - h)
          C.notify("left", "The host is not answering. Waiting for the host")
        elseif clock - h <= 10.0 and S.gone.host then
          S.gone.host = nil; log("the host is heard again"); C.notify("joined", "The host is back")
        end
      end
    end
  end
  crumb(S, "scrubClose"); C.scrubClose(S, clock)
  if clock - (S.tQScrub or 0) >= 1.0 then
    S.tQScrub = clock
    local f = io.open(LINK .. "dev_noqscrub.txt", "rb"); S.qscrubOff = f ~= nil; if f then f:close() end
    crumb(S, "scrubQuests"); C.scrubQuests(S)
  end
  if clock - (S.tQuiet or 0) >= 2.0 then S.tQuiet = clock; crumb(S, "quietHelper"); C.quietHelper() end
  -- plug-in modules (town actions, world state, joining): each gets the same tick, on the game thread
  -- (lane 47) the native piece's snapshot tables are read at the start of the frame, before any module
  -- (coop_snap.lua N.frame: the native coop_snap_tick, then its answer): every module of the frame sees this frame's
  -- values; the native piece's own tick (commands) keeps its place among the modules
  local Nsn = rawget(C, "snap"); if Nsn and Nsn.frame then local k0 = os.clock(); pcall(Nsn.frame); kAdd("snap:frame", (os.clock() - k0) * 1000) end
  -- (lane 83, round 12) the frame ledger (coop_frames.lua): the host's unit list change of this frame goes out before
  -- any module's line of the frame
  local Fr0 = rawget(C, "frames"); if Fr0 and Fr0.pre then local k0 = os.clock(); local okF, eF = pcall(Fr0.pre, S, clock); kAdd("frames:pre", (os.clock() - k0) * 1000); if not okF then countErr(S, "frames.pre", eF) end end
  -- (lane 87, round 6: the lead's ruling) the stats module's day check before any module: on a friend whose day changed
  -- this frame its held production entries are written first (coop_x_stats.lua X.pre), so no module reads the 30-day window rolled without them
  local St0 = rawget(C, "stats"); if St0 and St0.pre then local k0 = os.clock(); local okS, eS = pcall(St0.pre, S, clock); kAdd("stats:pre", (os.clock() - k0) * 1000); if not okS then countErr(S, "stats.pre", eS) end end
  if fresh and not S.orderSaid then S.orderSaid = true; local o = {}; for name in pairs(C.modules) do o[#o + 1] = name end; log("modules, in the order they run: %s", table.concat(o, " ")) end
  for name, m in pairs(C.modules) do
    -- (lane 35, round six) the mod stopped inside this tick (Coop.stop from the dev channel, which runs in a module's
    -- tick): no other module runs after it. Before, the job board switched the gate on again in the same frame and,
    -- with no tick after the stop, a friend kept the JG byte on and the job list full (acceptance run acc1).
    if not S.on then break end
    -- (lane 62) the role changed inside this tick (C.setRole from a module: the host is gone, the Leave button; it
    -- takes the world's objects away, S.eng and S.p1, until the next tick attaches them again): no other module runs
    -- in this tick. Before, the modules after it ran with a role and a world they were not started for; an error
    -- there was counted without a line (the likely source of the friend's "1 tick error(s)" with nothing in the log).
    if S.roleN ~= roleN0 then break end
    if m.tick then
      crumb(S, name .. ".tick")
      local hk = C.traceF and rawget(C, "traceHook") and C.traceHook[name]      -- (lane 47, round three: test switch only)
      if hk then hookMod = type(hk) == "string" and hk or ("coop_x_" .. name); hookLast = nil; debug.sethook(hookFn, "c") end
      local k0 = os.clock(); local ok, e = pcall(m.tick, S, clock); kAdd(name, (os.clock() - k0) * 1000)
      -- (lane 83, round 15) a held make whose host frame this module's tick just completed runs now, before the next
      -- module reads the unit list (l83r35a: the proof read, inside the loop, saw 535 between 532 and 536)
      if Fr0 and Fr0.mid and Fr0.held and Fr0.held > 0 and name ~= "frames" then local okM, eM = pcall(Fr0.mid, S, clock); if not okM then countErr(S, "frames.mid", eM) end end
      if hk then debug.sethook() end
      if not ok then countErr(S, name .. ".tick", e) end
    end
  end
  -- (lane 83, round 12) the frame ledger, after every module: a friend's held makes of a whole host frame run here
  if Fr0 and Fr0.post and S.on then local k0 = os.clock(); local okF, eF = pcall(Fr0.post, S, clock); kAdd("frames:post", (os.clock() - k0) * 1000); if not okF then countErr(S, "frames.post", eF) end end
  -- (lane 64, task 64f) the host's tick in which its bodies changed ends: its death lines are all out (see bodyLook, UB)
  if S.bodyUB == clock and S.role == "host" then send("UE"); S.bodyUB = nil end
  crumb(S, "tick done")
end

-- ---------------------------------------------------------------- plug-in modules
-- A module is a table with any of: onWorld(S) (a world was loaded: drop cached objects), tick(S, clock) (every frame),
-- onMessage(S, from, kind, words, line) (a link message whose kind the core does not know; return true when handled).
-- Message kinds used by the core: O (order), S (state), D (deaths), G (squad gone), N (new squad). Modules pick other letters.
C.modules = C.modules or {}
function C.register(name, mod) C.modules[name] = mod; return mod end
function C.dispatch(from, w, line)
  for name, m in pairs(C.modules) do
    if m.onMessage then
      local k0 = os.clock()
      if C.traceF then C.trace(name .. ".onMessage " .. tostring(w[3]) .. " " .. tostring(w[4]) .. " " .. tostring(w[5])) end   -- (test switch dev_trace.txt only)
      local ok, r = pcall(m.onMessage, C.s, from, w[3], w, line)
      local d = os.clock() - k0                                -- lane 45: the module that took the line, or that spent time on it
      if r or d > 0 then local mn = K.msgName[name]; if not mn then mn = name .. ":msg"; K.msgName[name] = mn end; kAdd(mn, d * 1000) end
      if not ok then countErr(C.s, name .. ".onMessage (a " .. tostring(w[3]) .. " line from " .. tostring(from) .. ")", r) elseif r then return true end
    end
  end
  return false
end
-- what modules may use. S fields: role ("host"/"friend"), name, peers, eng, p1 (the local player's lord), sc, stats, cfg.
-- A building's type for naming it. A building that is on fire, or burnt to a ruin, keeps its place and its object but
-- its type number becomes 75 (debris); the old type stays in typeBeforeChange (lane_f, read in the game's code). Named
-- by GetType alone, a burning building had a different name on the host than on a friend whose copy was not burning.
local function btype(b)
  local t = b:GetType()
  if t == 75 then local ok, o = pcall(function() return b.typeBeforeChange end); if ok and tonumber(o) and o > 0 and o ~= 75 then t = o end end
  return t
end
C.api = { btype = btype, un = un, valid = valid, now = now, far = far, words = words, log = log, later = later, send = send, helper = helper, isPaused = isPaused, setPaused = setPaused,
          toLocal = toLocal, toHost = toHost, pawns = pawns, rewind = rewind }

-- Notices for the player. Modules call C.notify(kind, text); a screen module (the co-op menu) shows them in the game's own
-- style. Without one they are only logged. kind: "syncing" (a resync started: short freeze), "synced" (it finished),
-- "joined" / "left" (a player), "refused" (an action the host could not do was undone here), "info".
C.notices = C.notices or {}
-- (lane 51) a friend has left: told once (its goodbye, Steam, or C.leftSilence s of silence; coop.lua host tick)
function C.friendLeft(p, why, kind)
  local S = C.s; if not S then return end
  S.gone = S.gone or {}; if S.gone[p] then return end
  S.goneWhy = S.goneWhy or {}; S.goneT = S.goneT or {}
  S.gone[p] = true; S.goneWhy[p] = kind or "silence"; S.goneT[p] = os.clock(); log("%s left the game: %s", p, why)
  local text = ((S.display and S.display[p]) or p) .. " left the game"
  C.notify("left", text)
  local Jm = rawget(C, "join"); if S.role == "host" and Jm and Jm.tellAll then pcall(Jm.tellAll, "left", p, text) end   -- (lane 81) every friend sees it too
end
-- (lane 62) This host lost its own Steam lobby (coop_ui.lua tells the player once, in one notice): every friend heard
-- so far has left with it. Marked as gone on Steam's word, without a "left the game" notice each. A friend that
-- joins again is "back" by the rule in the host's tick (its lines come again, and Steam has it in the new lobby).
-- A join under way for a friend is dropped: nobody is there to load the save.
function C.friendsLost(why)
  local S = C.s; if not S or S.role ~= "host" then return 0 end
  S.gone = S.gone or {}; S.goneWhy = S.goneWhy or {}; S.goneT = S.goneT or {}
  local n = 0
  for _, p in ipairs(S.peers or {}) do
    if S.heard and S.heard[p] and not S.gone[p] then
      S.gone[p] = true; S.goneWhy[p] = "steam"; S.goneT[p] = os.clock(); n = n + 1
      log("%s left the game: %s", p, tostring(why))
    end
  end
  local J = rawget(C, "join")
  if J then
    J.away = {}; J.q = {}
    if J.state == "saving1" then J.state = nil; J.one = nil; log("join: the save for a friend's load alone is dropped (%s)", tostring(why)) end
  end
  return n
end
-- (lane 51) Steam's lobby on the host: which friend slots it holds now, and which it ever held (nil without Steam)
function C.steamSlots()
  local ST = rawget(C, "steam"); if not (ST and ST.on and ST.status) then return nil end
  local ok, st = pcall(ST.status); if not ok or type(st) ~= "table" or st.state ~= "hosting" then return nil end
  local S = C.s; S.steamSeen = S.steamSeen or {}
  local now_ = {}
  for _, q in ipairs(st.players or {}) do if q.slot and q.slot >= 1 then local n = "friend" .. q.slot; now_[n] = true; S.steamSeen[n] = true end end
  return { now = now_, seen = S.steamSeen }
end
function C.notify(kind, text)
  local n = { kind = kind, text = text, t = os.clock() }
  C.notices[#C.notices + 1] = n
  if #C.notices > 50 then table.remove(C.notices, 1) end
  -- (lane 61) the log gets the slot ("friend 1"), never the Steam name the player sees (also a name under 3 letters)
  local lt = tostring(text); local S = C.s
  if S and S.display then for slot, nm in pairs(S.display) do if type(nm) == "string" and nm ~= "" then lt = plainReplace(lt, nm, slotName(slot)) end end end
  log("notice [%s] %s", tostring(kind), (lt:gsub("\n", " / ")))    -- (lane 63: a notice of two lines, coop_ui.lua)
  local show = rawget(C, "onNotice"); if type(show) == "function" then pcall(show, n) end
end

-- CRASH GUARD (first session between two PCs, 2026-11-11; reproduced on two test copies with the same crash address,
-- and with a control run: guard off = crash every time).
-- Every lord pawn has a list of the buildings near it (PawnCPP.closeBuildings). The game's ambient-sound code
-- (PawnCPP::getAmbienceTypeOnPosition, run from the pawn's blueprint) walks that list WITHOUT a null check. For the
-- real player a timer rebuilds the list; for the mod's helper lord nothing does: the game appends every building the
-- helper places and never takes one out. When such a building is removed later (a demolish by anybody, a move), the
-- engine's next clean-up blanks that entry and the helper's next ambient-sound check reads a missing building:
-- access violation at offset 0x3C1.
--   1. the helper's list is kept empty (every frame; the helper needs no ambient sound),
--   2. the local player's list is checked every frame: an entry that is gone or being destroyed is replaced by a
--      living entry of the same list (the game's timer rebuilds the list a moment later),
--   3. C.forget(b) takes one building out of both lists before the mod removes it through the helper.
-- Dev switch for the control run: a file link/dev_noscrub.txt turns all three off.
local function aliveIn(b, addrGone)                             -- (lane 45: a plain function, no closure per entry)
  return b ~= nil and b:IsValid() and not b:IsActorBeingDestroyed() and (addrGone == nil or b:GetAddress() ~= addrGone)
end
local function dropFrom(arr, addrGone)
  local n = #arr; if n == 0 then return 0 end
  local good, bad = nil, nil
  for i = 1, n do
    local b = arr[i]
    local okA, alive = pcall(aliveIn, b, addrGone); alive = okA and alive == true
    if alive then good = good or b else bad = bad or {}; bad[#bad + 1] = i end
  end
  if not bad then return 0 end
  if good then for _, i in ipairs(bad) do arr[i] = good end else arr:Empty() end
  return #bad
end
function C.scrubClose(S, clock)
  if clock - (S.scrubSwT or -10) > 2.0 then
    S.scrubSwT = clock; local f = io.open(LINK .. "dev_noscrub.txt", "rb"); S.scrubOff = f ~= nil; if f then f:close() end
  end
  -- (lane 47) the native piece guards both lists at every tick (coop_snap.h, SNAP GUARD) once it holds this lord and
  -- this helper; until then, and on another game build, the guard below runs as before
  local N = rawget(C, "snap")
  if S.scrubOff then if N and N.guardOff then pcall(N.guardOff) end; return end
  if N and N.guardOn then local okG, on = pcall(N.guardOn, S); if okG and on then return end end
  local h = S.hp
  if valid(h) then
    local ok, n = pcall(function() local arr = h.closeBuildings; local k = #arr; if k > 0 then arr:Empty() end; return k end)
    if ok and n and n > 0 then
      S.stats.helperCloseEmptied = (S.stats.helperCloseEmptied or 0) + n
      if not S.saidHelperClose then S.saidHelperClose = true; log("crash guard: the helper's nearby-buildings list had %d entries and was emptied (said once)", n) end
    elseif not ok and not S.scrubErr then S.scrubErr = true; log("crash guard (helper): %s", tostring(n)) end
  end
  local p = S.p1; if not valid(p) then return end
  local ok, fixed = pcall(function() return dropFrom(p.closeBuildings, nil) end)
  if not ok and not S.scrubErr then S.scrubErr = true; log("crash guard (player): %s", tostring(fixed)) end
  if ok and fixed and fixed > 0 then
    S.stats.closeFixed = (S.stats.closeFixed or 0) + fixed
    log("crash guard: %d entries of the player's nearby-buildings list were gone and were replaced (total so far %d)", fixed, S.stats.closeFixed)
  end
end
-- a building the mod is about to remove through the helper: out of the helper's and the local player's list first
function C.forget(b)
  local S = C.s; if not S or S.scrubOff or not valid(b) then return end
  local a = nil; pcall(function() a = b:GetAddress() end); if not a then return end
  pcall(function() if valid(S.hp) then local arr = S.hp.closeBuildings; if #arr > 0 then arr:Empty() end end end)
  pcall(function() if valid(S.p1) then dropFrom(S.p1.closeBuildings, a) end end)
end

-- CRASH GUARD 2 (2026-11-12; the host of a two-copy run died when a friend asked for a resync; reproduced on a host
-- alone with the same crash address).
-- The game's save (PawnCPP::requestSaveFile) walks the lord's quest lists and reads the place of every entry of
-- Quest.regions WITHOUT a null check (access violation reading 0x1B8 at 0x4b22c63). An entry that is no region
-- kills that copy at its next save (the game's autosave, a player's save, a join, a resync).
-- THE CAUSE WAS THIS MOD: in this scripting layer, READING a game list past its end GROWS the list by empty entries
-- (measured: length 0, after reading [1] length 1, after reading [3] length 3). The events module read regions[1]
-- of every quest each second; the game's offer "raiders_near" has an EMPTY region list (plain game, no mod, day 365
-- of the test save), and that read gave it one empty entry. The read is repaired there (coop_x_events.lua, qregion).
-- RULE FOR EVERY MODULE: never read a game list at an index that is not proven to be within its length right now.
-- This guard stays as a net: every second, and right before the mod itself asks for a save, every lord's quests
-- are looked at; an entry of Quest.regions that is no valid region is replaced by a valid entry of the same list,
-- and a list with no valid entry at all is emptied (what the game itself had).
-- Dev switch for the control run: a file link/dev_noqscrub.txt turns it off.
local QLISTS = { "quests", "proposedQuests", "questOpportunities" }
function C.scrubQuests(S)
  if S.qscrubOff then return 0 end
  local fixed = 0
  for _, p in ipairs(pawns()) do
    if valid(p) then
      for _, l in ipairs(QLISTS) do
        local okL, a = pcall(function() return p[l] end)
        if okL and a then
          for i = 1, #a do
            local okQ, e = pcall(function()
              local rs = a[i].regions; local n = #rs; if n == 0 then return end
              local good, bad
              for j = 1, n do local r = un(rs[j]); if valid(r) then good = good or r else bad = bad or {}; bad[#bad + 1] = j end end
              if not bad then return end
              if good then for _, j in ipairs(bad) do rs[j] = good end else rs:Empty() end
              fixed = fixed + #bad
              local name = "?"; pcall(function() name = a[i].Name:ToString() end)
              log("crash guard: quest %s (%s) had %d region entries that are no region: %s", name, l, #bad, good and "replaced by a valid region" or "the list was emptied")
            end)
            if not okQ and not S.qscrubErr then S.qscrubErr = true; log("crash guard (quests): %s", tostring(e)) end
          end
        end
      end
    end
  end
  if fixed > 0 then S.stats.questRegionsFixed = (S.stats.questRegionsFixed or 0) + fixed end
  return fixed
end

-- (lane 51) The watchdog, always on (one os.clock read and a few stores a frame): a frame gap over 1 s on this copy
-- (the time between two of the mod's ticks) gets one log line "watchdog: frame gap ..." with what ran last on the
-- Lua side: the mod's own tick before the gap (its dearest step, the test console's part, a collector step), the time
-- outside the mod's Lua, the world module's last job, a save requested shortly before, a load / join / hold. The native
-- piece writes its own line for the same gap (coop_patch.log "STALL": its last hook entered and left, the game
-- thread's CPU time and the page faults in the gap): together they say whose time it was.
local WD = { n = 0 }
C.watchdog = WD
local function wdReport(S, t, gap)
  WD.n = WD.n + 1; if gap > (WD.max or 0) then WD.max = gap end
  local Wm = rawget(C, "world"); local job = Wm and Wm.jobs and Wm.jobs[1] and Wm.jobs[1].name or "-"
  local sv = rawget(C, "saveT"); local save = sv and (t - sv < gap + 5.0) and string.format("%.1f s before", t - sv) or "no"
  log("watchdog: frame gap %.2f s (%d this session, longest %.2f s) | the mod's Lua tick before it %.1f ms (dearest step %s %.1f ms, test console %.1f ms, collector step %s) | outside the mod's Lua %.2f s | world job last %s, at the head %s | a save requested: %s | load or join: %s",
    gap, WD.n, WD.max, WD.ms or 0, tostring(WD.fName), WD.fMax or 0, WD.dev or 0, WD.gc and "yes" or "no", t - (WD.te or WD.t), tostring(Wm and Wm.lastJob), job, save,
    (C.hold or (C.join and C.join.state)) and "yes" or "no")
end
function C.tick()
  local S = C.s; if not S or not S.on then WD.t = nil; return end
  if S.busy then return end
  local wt = os.clock()
  if WD.t and wt - WD.t > 1.0 then pcall(wdReport, S, wt, wt - WD.t) end
  WD.t = wt
  S.busy = true; S.ticks = S.ticks + 1
  -- lane 45: the whole mod's tick (without the development channel "dev": test probes, not the mod) and the collector
  local dv = K.step.dev; local dev0 = dv and dv.ms or 0
  local po = rawget(C, "preOrders")                          -- (the army module's step, set from its file: timed here)
  if po and po ~= K.poW then K.poW = C.costTimed(po, "core:preOrders"); C.preOrders = K.poW end
  K.fMax = 0; K.fName = nil
  local kb0, t0 = collectgarbage("count"), os.clock()
  FR.p1 = false; FR.eng = false                              -- (objs checks them again first)
  -- (lane 65) the Steam piece first (what came this frame is in the link files before the core reads them) and its
  -- flush last (what this frame wrote leaves this frame); before, it ran among the modules: a frame later each way
  local stp = rawget(C, "steam"); if stp and stp.pump then pcall(stp.pump) end
  local ok, e = pcall(body)
  if stp and stp.flush then pcall(stp.flush) end
  FR.p1 = false; FR.eng = false
  if not ok then countErr(S, "the tick", e) end
  pcall(C.sessionStep, S)                                    -- (lane 61) "session:" lines (every 2 s at most)
  if SESS.rep then pcall(C.reportStep) end                   -- (lane 61) a bug report the native piece is making
  dv = K.step.dev
  local ms, kb1 = (os.clock() - t0) * 1000 - ((dv and dv.ms or 0) - dev0), collectgarbage("count")
  if ms > 8 then                                             -- a long tick: what it was (a ring of the last 40)
    K.longI = K.longI % 40 + 1
    if kb1 < kb0 then K.over8gc = (K.over8gc or 0) + 1 end
    if C.hold or (C.join and C.join.state) then K.over8join = (K.over8join or 0) + 1 end
    local L = K.long[K.longI]; if not L then L = {}; K.long[K.longI] = L end   -- plain numbers in kept tables: no garbage
    L.t, L.ms, L.name, L.fmax, L.gc, L.join = now(), ms, K.fName, K.fMax, kb1 < kb0, (C.hold or (C.join and C.join.state)) and true or false
  end
  local T = K.tick
  T.n = T.n + 1; T.ms = T.ms + ms; if ms > T.max then T.max = ms end
  T.wn = T.wn + 1; T.wms = T.wms + ms; if ms > T.wmax then T.wmax = ms end
  if ms > 8 then K.over8 = K.over8 + 1; K.wover8 = K.wover8 + 1; if ms > 16 then K.over16 = K.over16 + 1; if ms > 50 then K.over50 = K.over50 + 1 end end end
  if kb1 < kb0 then K.gcN = K.gcN + 1; K.wgcN = K.wgcN + 1; K.gcMs = K.gcMs + ms else K.akb = (K.akb or 0) + (kb1 - kb0) end
  if kb1 > K.kbMax then K.kbMax = kb1 end
  WD.ms, WD.fName, WD.fMax, WD.dev, WD.gc, WD.te = ms, K.fName, K.fMax, (dv and dv.ms or 0) - dev0, kb1 < kb0, os.clock()   -- (lane 51)
  if t0 - K.wT >= 60 then C.costLine(t0) end
  -- lines kept while the link folder was missing: write them as soon as it is there (about once a second)
  if C.early and S.ticks % 60 == 0 and not SESS.hdr then          -- (lane 61) a pending header goes first, with the next line
    local f = logFile(LINK .. S.name .. "_log.txt")            -- (lane 47) the kept handle
    if f then f:write(table.concat(C.early)); C.early = nil; f:flush() end
  end
  S.busy = false
end

-- ---------------------------------------------------------------- (lane 61) session lines and the bug report
local function playersText(S)
  if S.role == "host" then
    local n = 0
    for _, p in ipairs(S.peers or {}) do local h = S.heard and S.heard[p]; if h and os.clock() - h < 10.0 then n = n + 1 end end
    return string.format("%d (the host and %d friend%s)", n + 1, n, n == 1 and "" or "s")
  elseif S.role == "friend" then
    if C.hold then return "joining the host" end
    local h = S.heard and S.heard.host                       -- (when the host last sent anything)
    return (h and os.clock() - h < 10.0) and "the host and this friend (other friends are not counted here)" or "the host not heard for 10 s"
  end
  return "none (not in a co-op game)"
end
local function saveName(S)
  local J = rawget(C, "join")
  if S.role == "friend" and J and J.lastLoaded then return J.lastLoaded .. " (the host's save, as loaded for the join)" end
  if not valid(S.eng) then return "none (no world)" end
  if not valid(SESS.gi) then SESS.gi = FindFirstOf("MLGameInstance") end
  local nm; pcall(function() nm = SESS.gi.savefileToLoad:ToString() end)
  if not nm or nm == "" then return "a new game, or not known" end
  return nm
end
-- every 2 s on the game thread (C.tick): the game's version once, and a "session:" line whenever the role, the players
-- connected or the save changed
function C.sessionStep(S)
  local t = os.clock()
  if t - (SESS.stepT or -10) < 2.0 then return end
  SESS.stepT = t
  C.errFlush()                                               -- (lane 62) counted errors that got no line of their own: once a minute
  -- (lane 62) Which process this is. Lua has no process id: the native piece's status names it. Written once into the
  -- log ("session: process ..."), into the header of every log this run starts later, into the guard's lock file
  -- (coop_guard.lua), and into a bug report: a file can then be told from one another copy of the game wrote.
  if not SESS.pid and t - (SESS.pidT or -100) > 5.0 then
    SESS.pidT = t
    local P = rawget(C, "patch")
    local ok, st = pcall(function() return (P and P.fn and P.status) and P.status() or nil end)
    local pid = ok and st and st.text and tonumber(tostring(st.text):match("process (%d+)")) or nil
    if pid then SESS.pid = pid; log("session: process %d, run %d started %s (this PC's clock)", pid, C.runT, os.date("%Y-%m-%d %H:%M:%S", C.runT)) end
  end
  local G = rawget(_G, "COOP_GUARD"); if G and G.beat then pcall(G.beat, SESS.pid) end      -- the lock's heartbeat (one copy per install)
  if not SESS.gameVer and t - (SESS.verT or -100) > 10.0 then
    SESS.verT = t
    local ok, v = pcall(function() local gi = FindFirstOf("MLGameInstance"); if valid(gi) then SESS.gi = gi; return gi:GetDisplayAppVersion():ToString() end end)
    if ok and type(v) == "string" and v ~= "" then SESS.gameVer = v; log("session: game version %s", v) end
  end
  local p, sv = playersText(S), saveName(S)
  local key = tostring(S.role) .. "|" .. tostring(S.name) .. "|" .. p .. "|" .. sv
  if key ~= SESS.infoKey then SESS.infoKey = key; log("session: role %s (%s), players connected %s, save %s", tostring(S.role), tostring(S.name), p, sv) end
end

-- Coop.report(): the "Make Bug Report" button (coop_ui.lua) calls it. It gathers what a bug report needs, with the
-- native piece (coop_patch.dll, coop_report.h) copying it scrubbed into link\reports\report_<time>.zip and opening that
-- folder in Explorer:
--   this run's log of every name this copy wrote this run, and every log of the run before (newest run only; a run can
--   have an idle and a host part); patch_status.txt, coop_patch.log (and .old), the loader's UE4SS.log; report_info.txt
--   (versions, role, players connected, save, the files, and "Describe the problem here:" for the player).
-- "This copy": the names it wrote this run; on a player's install (a run that started idle: one copy per folder) also
-- every other name's log in the link folder. Logs past C.reportLogCap (12 MB) keep their start and end.
-- Without the native piece (coop.cfg native = off) the files are written scrubbed, without a zip, as
-- link\reports\report_<time>_<file> and nothing is opened. Test switch: link\dev_report_noopen.txt (no Explorer).
local NAMES_ALL = { "idle", "host", "friend1", "friend2", "friend3", "friend4", "friend5", "friend6", "friend7" }
local function reportInfo(S, files, old, steamNote)
  local P = rawget(C, "patch")
  local st = (P and P.fn and P.status) and P.status() or nil
  local steam = rawget(C, "steam")
  local okS, ss = pcall(function() return steam and steam.on and steam.status and steam.status() or nil end)
  ss = okS and ss or nil
  local L = {
    "Manor Lords Co-op bug report",
    "Made:              " .. os.date("%Y-%m-%d %H:%M:%S") .. " (this PC's clock)",
    "Mod version:       " .. tostring(C.version),
    "Game version:      " .. (SESS.gameVer or "not read"),
    "UE4SS:             " .. ue4ssVersion(),
    "Native piece:      " .. (st and (tostring(st.state) .. ", version " .. tostring(st.text and st.text:match("version (%S+)") or "?")) or "not loaded"),
    "Role:              " .. tostring(S.role) .. " (" .. tostring(S.name) .. ")",
    "Players connected: " .. playersText(S),
    "Save:              " .. saveName(S),
    "This run started:  " .. os.date("%Y-%m-%d %H:%M:%S", C.runT),
    -- (lane 62) which process wrote what: each log below names its process and run; one install, one co-op copy
    "This process:      " .. (SESS.pid and ("pid " .. SESS.pid) or "pid not known (the native piece is not loaded)") .. ", run " .. tostring(C.runT) .. " (the run's number is in the first line of each of its logs)",
    "One copy guard:    " .. tostring((rawget(_G, "COOP_GUARD") or {}).state or "not loaded"),
    "Steam link:        " .. (ss and (tostring(ss.state) .. (ss.slot and (", slot " .. ss.slot) or "") .. ", " .. #(ss.players or {}) .. " player(s) in the lobby") or "off"),
    -- (lane 62) every counted error has a line "error <n> in <where>" in the log of the role it happened in
    "Resyncs and errors: " .. string.format("%d tick error(s) this run", S.nerr or 0) .. (((S.nerr or 0) > 0 and (S.lastErr or "") ~= "") and ("; the last: " .. tostring(S.lastErr):gsub("[\r\n]+", " ")) or ""),
    (old or 0) > 0 and string.format("Left out:          %d log(s) from before 0.2.2 (they may hold Steam names)", old) or "Left out:          none",
    "Steam piece files: " .. tostring(steamNote or "not asked"),
    "",
    "Files in this report:",
    "  report_info.txt  this file",
  }
  for _, e in ipairs(files) do L[#L + 1] = string.format("  %s  %s", e[2], e[4] or "") end
  L[#L + 1] = ""
  L[#L + 1] = "Describe the problem here:"
  L[#L + 1] = "(What happened? What did you expect? What did you do just before? The time on your PC's clock.)"
  L[#L + 1] = ""
  return table.concat(L, "\r\n")
end

function C.reportShow(msg, label)
  C.notify("info", msg)
  local U = rawget(C, "ui"); if U and U.reportNote then pcall(U.reportNote, label or msg) end
end

function C.report(opts)
  opts = opts or {}
  local S = C.s; if not S then return "the mod is not started" end
  local R = SESS.rep
  if R and os.clock() - R.t < 180.0 then return "a bug report is being made: report_" .. R.stamp end
  local stamp = os.date("%Y-%m-%d_%H-%M-%S")
  pcall(C.errFlush, true)                                 -- (lane 62) the errors counted so far all have their line before the logs are copied
  local files = {}
  local function add(src, dst, cap, note, start, kind) if src and fexists(src) then files[#files + 1] = { src, dst, cap or 0, note, start or 0, kind } end end
  -- (lane 62) The Steam piece's log and status file: without them a fault in the Steam lobby cannot be read from a
  -- report (first public session: the host lost its lobby, and only its coop_steam.log said so). They hold Steam
  -- names this mod may not know any more (after a lobby is lost the status lists nobody; the log holds names of
  -- earlier sessions), so the native piece takes the names out by the SHAPE of the line ("steamlog" / "steamstatus"
  -- in the job; native\coop_patch\coop_scrub.h: a name becomes its slot, "host" / "friend 1", or "<name>"), then cuts
  -- the Steam ids to their last 4 digits and the user name like everywhere. They are listed first (the job takes 40
  -- files). Without the native piece they are left out: the list of known names alone is not enough for them.
  -- Where: the Steam piece's link folder, else the mod's (a copy with the Steam link switched off may still hold the
  -- files of an earlier run: they are taken too).
  local STm, Pn = rawget(C, "steam"), rawget(C, "patch")
  local sdir = (STm and STm.link) or LINK
  local steamNote
  if Pn and Pn.fn and Pn.dir and Pn.send then
    add(sdir .. "coop_steam.log", "coop_steam.log", 2 * 1048576, "the Steam piece's log (Steam names out by line shape)", 0, "steamlog")
    add(sdir .. "coop_steam.log.old", "coop_steam.log.old", 2 * 1048576, "its log before (it turns over at 1 MB)", 0, "steamlog")
    add(sdir .. "steam_status.txt", "steam_status.txt", 0, "the Steam piece's status as it was last written (players by slot, not by name)", 0, "steamstatus")
    steamNote = #files > 0 and (#files .. " file(s), Steam names taken out by the shape of the line") or "none found (the Steam link never ran in this folder)"
  else steamNote = "left out (they hold Steam names that only the native piece takes out, and it is not loaded)" end
  -- a log's run (its header's) and start; a log without a 0.2.2 header is left out: it may hold Steam names (0.2.1 wrote them)
  local old = 0
  local function at(l) local t, run = logStart(l); return run, t and os.date("%Y-%m-%d %H:%M:%S", math.floor(t)) or "?" end
  -- (lane 62) the process a log names (its header, or its "session: process" line; in its first 64 KB)
  local function logPid(path)
    local f = io.open(path, "rb"); if not f then return nil end
    local head = f:read(65536) or ""; f:close()
    return head:match("session: [^\n]-, process (%d+)") or head:match("session: process (%d+)")
  end
  local mine = "process " .. tostring(SESS.pid or "?") .. ", run " .. tostring(C.runT)
  local cand, names = {}, {}
  for n in pairs(SESS.names) do cand[n] = "used" end
  if C.startRole == "idle" then for _, n in ipairs(NAMES_ALL) do cand[n] = cand[n] or "other" end end
  for n in pairs(cand) do names[#names + 1] = n end
  table.sort(names)
  local prev = {}
  for _, n in ipairs(names) do
    local cur = LINK .. n .. "_log.txt"
    local l = firstLine(cur)
    if l and cand[n] == "used" then
      local from = SESS.from and SESS.from[n] or 0       -- (an earlier run's lines above, when they could not be moved: left out)
      add(cur, "current_" .. n .. "_log.txt", C.reportLogCap, "this run's log as " .. n .. (from > 0 and " (its own part only)" or "") .. "; written by " .. mine, from)
    elseif l then local key, when = at(l); if key then prev[#prev + 1] = { cur, key, n .. "_log.txt", when } else old = old + 1 end end
    local idx = io.open(LINK .. "sessions/" .. n .. "_index.txt", "rb")
    if idx then
      local last
      for x in idx:lines() do x = x:gsub("%s+$", ""); if x:match("^[%w_%-]+%.txt$") then last = x end end
      idx:close()
      local pl = last and firstLine(LINK .. "sessions/" .. last)
      if pl then local key, when = at(pl); if key then prev[#prev + 1] = { LINK .. "sessions/" .. last, key, last, when } else old = old + 1 end end
    end
  end
  local best = 0
  for _, e in ipairs(prev) do if e[2] < C.runT and e[2] > best then best = e[2] end end
  for _, e in ipairs(prev) do if best > 0 and e[2] == best then add(e[1], "previous_" .. e[3], C.reportLogCap, "the run before (started " .. e[4] .. "); written by process " .. tostring(logPid(e[1]) or "not recorded") .. ", run " .. tostring(e[2])) end end
  local P = rawget(C, "patch")
  if P and P.statusPath and P.dir then
    add(P.statusPath, "patch_status.txt", 0, "the native piece's status")
    add(P.dir .. "coop_patch.log", "coop_patch.log", 8 * 1048576, "the native piece's log")
    add(P.dir .. "coop_patch.log.old", "coop_patch.log.old", 8 * 1048576, "its log before (it turns over at 256 KB)")
  end
  add(MODDIR .. "/../../UE4SS.log", "UE4SS.log", 8 * 1048576, "the mod loader's log (the loader writes it anew at every start of the game from this install: it is the log of the copy started LAST, which may be another copy than this process)")
  local info = reportInfo(S, files, old, steamNote)
  local list = {}; for i, e in ipairs(files) do list[i] = e[2] end
  if P and P.fn and P.dir and P.send then
    local ip = P.dir .. "patch_report_info.txt"
    local f = io.open(ip, "wb"); if f then f:write(info); f:close() end
    table.insert(files, 1, { ip, "report_info.txt", 0 })
    local J = { "open " .. ((opts.open == false or fexists(LINK .. "dev_report_noopen.txt")) and "0" or "1"), "zip " .. (opts.zip == false and "0" or "1") }
    PRIV.t = -10
    for _, e in ipairs(steamNames()) do J[#J + 1] = "name " .. (e[1]:gsub("[\t\r\n]", " ")) .. "\t" .. e[2] end
    for _, e in ipairs(files) do J[#J + 1] = (e[6] or "file") .. " " .. (e[1]:gsub("/", "\\")) .. "\t" .. e[2] .. "\t" .. string.format("%d\t%d", math.floor(e[3]), math.floor(e[5] or 0)) end
    local jf = io.open(P.dir .. "patch_report_job.txt", "wb")
    if not jf then return "the bug report could not be started (the job file could not be written)" end
    jf:write(table.concat(J, "\n"), "\n"); jf:close()
    SESS.rep = { stamp = stamp, t = os.clock() }
    P.send("REPORT " .. stamp); P.tick()
    log("bug report: report_%s asked, %d files: report_info.txt, %s", stamp, #files, table.concat(list, ", "))
    return "making the bug report: link\\reports\\report_" .. stamp .. ".zip"
  end
  -- no native piece: the files themselves, scrubbed here, without a zip (shorter: Lua reads them whole)
  local dir = LINK .. "reports/"
  local pre = "report_" .. stamp .. "_"
  local o = io.open(dir .. pre .. "report_info.txt", "wb")
  if not o then dir = LINK; o = io.open(dir .. pre .. "report_info.txt", "wb") end
  if not o then return "the bug report could not be written" end
  o:write(scrub(info)); o:close()
  local n = 1
  for _, e in ipairs(files) do
    local f = io.open(e[1], "rb")
    if f then
      local size = f:seek("end") or 0
      local base = math.min(e[5] or 0, size)
      local cap = math.min(e[3] > 0 and e[3] or size, 4 * 1048576)
      local text
      if size - base <= cap then f:seek("set", base); text = f:read("a") or ""
      else
        local head = math.floor(cap / 4)
        f:seek("set", base); local a = f:read(head) or ""
        f:seek("set", size - (cap - head)); local b = (f:read("a") or ""):gsub("^[^\n]*\n", "")
        text = a .. "\r\n... the middle of this file is left out here (the bug report keeps its start and its end) ...\r\n" .. b
      end
      f:close()
      local w = io.open(dir .. pre .. e[2], "wb"); if w then w:write(scrub(text)); w:close(); n = n + 1 end
    end
  end
  log("bug report: report_%s written without the native piece: %d files in link%s", stamp, n, dir == LINK and "" or "\\reports")
  C.reportShow("Bug report saved in the mod's link\\reports folder", "Bug Report Saved (No Zip)")
  return string.format("bug report written without the native piece (no zip): %d files report_%s_* in link%s", n, stamp, dir == LINK and "" or "\\reports")
end

-- every tick (cheap): the native piece's answer to the report
function C.reportStep()
  local R = SESS.rep; if not R then return end
  local t = os.clock()
  if t - (R.chk or 0) < 0.5 then return end
  R.chk = t
  local P = rawget(C, "patch")
  local st = P and P.status and P.status()
  local it = st and st.items and st.items.REPORT
  local why = it and it.why or ""
  local mine = why:find("report_" .. R.stamp, 1, true) ~= nil
  local done = it and mine and (it.state == "done" or it.state == "folder" or it.state == "refused") and it.state or nil
  if not done then
    if t - R.t > 180.0 then SESS.rep = nil; log("bug report: report_%s did not finish within 180 s", R.stamp); C.reportShow("The bug report did not finish", "Bug Report Failed") end
    return
  end
  SESS.rep = nil
  SESS.lastReport = done .. " " .. why
  log("bug report: %s %s", done, why)
  local opened = why:find(" opened", 1, true) ~= nil
  if done == "done" then C.reportShow("Bug report saved: " .. (why:match("^(%S+)") or "") .. (opened and " (its folder is open)" or ""), opened and "Bug Report Saved (Folder Opened)" or "Bug Report Saved")
  elseif done == "folder" then C.reportShow("Bug report saved as a folder: " .. (why:match("^(%S+)") or ""), "Bug Report Saved (Folder)")
  else C.reportShow("The bug report could not be made", "Bug Report Failed") end
end

-- lane 45: the minute line, "cost: <frames> frames: mod <ms a frame> ms a frame, longest <ms> ...", then per step (the
-- twelve dearest of the minute) "<name> <ms a frame>/<longest ms>"; the minute's counters start again
function C.costLine(t)
  local T = K.tick; local fr = math.max(T.wn, 1)
  local list = {}
  for name, s in pairs(K.step) do if s.wn > 0 then list[#list + 1] = name end end
  table.sort(list, function(a, b) return K.step[a].wms > K.step[b].wms end)
  local parts = {}
  for i = 1, math.min(#list, 12) do local s = K.step[list[i]]; parts[#parts + 1] = string.format("%s %.2f/%.0f", list[i], s.wms / fr, s.wmax) end
  log("cost: %d frames in %.0f s: mod %.2f ms a frame, longest %.0f ms, %d over 8 ms; collector in %d ticks; heap %.0f KB | sent %d lines %d B, read %d lines %d B (in all) | %s",
      T.wn, t - K.wT, T.wms / fr, T.wmax, K.wover8, K.wgcN, collectgarbage("count"), K.sN, K.sB, K.rN, K.rB, table.concat(parts, " "))
  for _, s in pairs(K.step) do s.wn = 0; s.wms = 0; s.wmax = 0 end
  T.wn = 0; T.wms = 0; T.wmax = 0; K.wover8 = 0; K.wgcN = 0; K.wT = t
end

function C.stop()
  if C.handle then pcall(CancelDelayedAction, C.handle); C.handle = nil end
  -- (lane 64, round 5) a friend whose clock waits for a silent host (friendInbox) runs at normal time again
  if C.s and C.s.dilHeldNow then
    local S = C.s; S.dilHeldNow = nil; S.dilK = 50
    pcall(function() if valid(S.p1) then StaticFindObject("/Script/Engine.Default__GameplayStatics"):SetGlobalTimeDilation(S.p1, 1.0) end end)
  end
  if C.s then C.s.on = false; if C.s.out then pcall(function() C.s.out:close() end); C.s.out = nil end end
  if C.s then closeReaders(C.s) end                                    -- (lane 65) the kept read handles
  C.logClose()                                                          -- (lane 47) opened again by the next line
  return "stopped"
end

-- role: "host" or "friend"; name: this player's file name; peers: for the host, the friends' names
function C.start(role, name, peers, cfg)
  C.stop()
  if not C.clk then local t0 = os.time(); while os.time() == t0 do end; C.clk = os.time() - os.clock() end   -- one-off, up to 1 s
  C.s = { on = true, role = role, name = name or role, peers = peers or {}, cfg = cfg or { followSpeed = true }, seq = 0, readers = {}, stats = { sent = 0, applied = 0 },
          nerr = 0, lastErr = "", ticks = 0, worlds = 0, later = {}, known = {}, sq = {}, chase = {}, mir = {}, mirT = {}, host = {}, mine = {}, localOrderT = {}, h2l = {}, l2h = {}, baseDone = false,
          lastScan = 0, hookT = -10, tIn = 0, tSnap = 0, tUp = 0, startWall = now() }
  C.bodyHold = { open = false, t = 0, q = {} }                          -- (lane 64, task 64f) no death line held from before this start
  -- Old lines in the other players' link files are history, not messages for this start: skip them. Read from the
  -- beginning, a friend replayed every "load this save" the host had ever sent (session 20: it loaded an old save
  -- first, said "ready" too early, and the host showed a false "left the game"). setRole does the same.
  local others = role == "friend" and { "host" } or (peers or {})
  for _, p in ipairs(others) do C.s.readers[p] = readerAtEnd(p) end      -- (at the end of the newest file of its chain)
  linkReset(C.s, C.s.name)                                              -- this copy's own lines start afresh
  C.logClose()                                                          -- (lane 47) the kept log handle first
  -- (lane 61) the log is no longer emptied here: the first line of this run moves the last run's file to link\sessions
  C.startRole = C.startRole or role                                    -- (a run started "idle" is a player's own install)
  local mode
  if rawget(_G, "EngineTickAvailable") and rawget(_G, "LoopInGameThreadAfterFrames") then C.handle = LoopInGameThreadAfterFrames(1, function() _G.Coop.tick() end); mode = "every frame"
  else C.handle = LoopInGameThreadWithDelay(10, function() _G.Coop.tick() end); mode = "every 10 ms" end
  log("started as %s (%s), driver %s", role, C.s.name, mode)
  return "started as " .. role .. ", driver " .. mode
end

-- Change what this copy is, while the game runs: "idle" (the mod does nothing), "host" (this player started a co-op
-- game), "friend" (this player accepted an invite). Nobody sets a role in a file: the co-op menu and the Steam link
-- call this (README session 19: a fixed "friend" role would block saving in that player's own solo games).
function C.setRole(role, name, peers)
  local S = C.s; if not S then return "not started" end
  if S.out then pcall(function() S.out:close() end); S.out = nil end
  -- a friend's copy may be running a little fast or slow to catch up with the host: back to normal time
  pcall(function() if valid(S.p1) then StaticFindObject("/Script/Engine.Default__GameplayStatics"):SetGlobalTimeDilation(S.p1, 1.0) end end)
  S.dilK = 50; S.dilHeldNow = nil               -- (lane 64, round 5) and the mod's own note of it (a held clock ends with the role)
  S.role = role; S.name = name or (role == "friend" and "friend1" or "host"); S.peers = peers or {}
  S.roleN = (S.roleN or 0) + 1                  -- (lane 62) the driver stops this tick's module loop after a role change
  S.linkWait = nil; S.linkHold = nil            -- (lane 62, part two) a window for a lost Steam link belongs to the role before
  -- (lane 62) a new co-op game on this copy (a friend's place, or hosting), however the role came (the Steam link's
  -- word, the menu, the development console): what the last game's end left in the session module ends here (the way
  -- back to the main menu still under way, the menu button's words, the silence rule's memory; coop_session.lua)
  local Psn = rawget(C, "session")
  if (role == "friend" or role == "host") and Psn and Psn.newGame then pcall(Psn.newGame, "the role is now " .. role) end
  S.reattach = S.reattach or valid(S.eng) or nil   -- (lane 59) a world is attached now: the next attach is this same world (S.sameWorld); kept when C.setRole is called twice before a tick
  S.eng = nil; S.p1 = nil                       -- attach the world again as this role: every module gets onWorld
  closeReaders(S)                                                       -- (lane 65) the kept read handles
  S.seq = 0; S.startWall = now(); S.heard = {}; S.gone = {}; S.stats.states = 0; S.readers = {}
  -- start reading every other player's file at its end: what was written before this role began is not for it
  local others = role == "friend" and { "host" } or S.peers
  for _, p in ipairs(others) do S.readers[p] = readerAtEnd(p) end
  linkReset(S, S.name)
  -- a new friend is in some other world (or none): it ignores the host's state until it has loaded the host's save,
  -- and says hello at once so the host starts the join
  C.hold = (role == "friend")
  if C.join then
    C.join.helloFor = nil; C.join.holdT = (role == "friend") and os.clock() or nil; C.join.loading = nil
    -- (lane 62) nothing of the co-op game before reaches into this role: a repair asked for in the last game was sent
    -- to the next host 30 s into the next game; the save loaded for the last join counted as "this copy has been in
    -- the host's game" (coop_session.lua: the silence rule and the host's goodbye) before the new join had loaded one
    C.join.repairLater = nil; C.join.repairT = nil; C.join.single = nil
    -- (the places of the last host's saves in its line file, and the loads done for it, belong to that host's file)
    if role == "friend" then C.join.lastLoaded = nil; C.join.marks = nil; C.join.markList = nil; C.join.done = nil end
  end
  log("role is now %s (%s)", role, S.name)
  SESS.infoKey = nil                            -- (lane 61) a "session:" line with the role, players and save follows
  if role ~= "friend" and C.patch and C.patch.fn and C.patch.send then pcall(C.patch.send, "ALLOFF") end
  return "role " .. role
end

function C.markInput() if C.s then C.s.inT = os.clock() end end   -- test aid: open an input window without a mouse event

function C.status()
  local S = C.s; if not S then return "not started" end
  local t = {}; for k, v in pairs(S.stats) do t[#t + 1] = k .. "=" .. tostring(v) end; table.sort(t)
  return string.format("%s on=%s ticks=%d worlds=%d errors=%d %s | %s", S.role, tostring(S.on), S.ticks, S.worlds, S.nerr, S.lastErr, table.concat(t, " "))
end

-- lane 45: three more core steps timed (see C.costTimed above the driver)
for _, k in ipairs({ "scrubClose", "scrubQuests", "quietHelper" }) do C[k] = C.costTimed(C[k], "core:" .. k) end

return "coop core " .. C.version .. " loaded"
