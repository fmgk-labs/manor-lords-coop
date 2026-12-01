-- Lane 89 desk test (no game), round 14, item 1 (pt made: l89y day 356, l89ab days 357 and 407, l82q2 day 359): THE
-- HOST'S OWN DIP AT ITS DAY CHANGE IS DATED, AND ITS NEW DAY'S FIRST ENTRIES GO OUT FRAME BY FRAME (coop_x_stats.lua
-- dayDip, X.pre, hostLog's follow read; switches Coop.stats.cfg.logDip, Coop.stats.cfg.logFollow).
-- The shape of l89ab day 358: 89@10020,8120 good 216 counted 20 (window 327..357); at the change to day 358 its 327/2
-- left (18) and the game made 358/1 one frame later (19). The day-change frame's read had no 358/1; the host's 0.5 s
-- pace sent it 0.62 s after the change, after the friend's own roll (0.4 s): the friend showed 18 for 0.23 s.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_daydip.lua [<folder of coop_x_stats.lua>]
local SCRIPTS = ARG1 or (HERE .. "../../Scripts/")
if SCRIPTS:sub(-1) ~= "/" and SCRIPTS:sub(-1) ~= "\\" then SCRIPTS = SCRIPTS .. "/" end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local logs, sentA, mod = {}, {}, nil
local function valid(o) return type(o) == "table" and not o.dead end
Coop = { modules = {},
  register = function(name, m) mod = m; Coop.modules[name] = m; return m end,
  api = { un = function(x) return x end, valid = valid, now = function() return T end, isPaused = function() return false end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sentA[#sentA + 1] = l end } }
assert(loadfile(SCRIPTS .. "coop_x_stats.lua"))()
local X = Coop.stats
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local a = upvalue(v, name, seen); if a then return a end end
  end
end
local function setUp(fn, name, val)
  for i = 1, 250 do local n = debug.getupvalue(fn, i); if not n then return false end; if n == name then debug.setupvalue(fn, i, val); return true end end
end
local st = function(k) return X.stats[k] or 0 end
local cfg = upvalue(mod.tick, "cfg") or X.cfg
local hostLog = X.hostLog
check(hostLog ~= nil and X.dayDip ~= nil, "hostLog and dayDip found")
local HL = upvalue(hostLog, "HL")
-- the game: { [bkey] = { a = address, log = { [good] = { "day/amount", ... } } } }; a read returns a copy (the host keeps
-- what it read as what it sent), only the buildings asked for when a follow read names them
local game
local reads = {}
setUp(hostLog, "readLogs", function(S, tag, only)
  reads[#reads + 1] = { tag = tag, only = only }
  local out = {}
  for k, B in pairs(game) do
    if not only or only[k] then
      local lg = {}; for g, e in pairs(B.log) do local c = {}; for i, x in ipairs(e) do c[i] = x end; lg[g] = c end
      out[k] = { a = B.a, log = lg }
    end
  end
  return out
end)
local noted = {}
setUp(hostLog, "ptNote", function(S, k) noted[#noted + 1] = { k = k, t = T, v = nil } end)
setUp(X.pre, "learn", function() end)
X.on.log = true; X.on.logHold = true
local function count(k, g, d)
  local n = 0
  for _, e in ipairs(game[k].log[g]) do local day, amt = e:match("^(%-?%d+)/(%d+)$"); if tonumber(day) >= d - 30 then n = n + tonumber(amt) end end
  return n
end
local A, B = "89@10020,8120", "4@9500,7760"
local SH = { on = true, role = "host", roleN = 1, worldT = 3.0, p1 = {}, eng = { TemporalComponent = { daysTotal = 357.0 } } }
-- a host sitting: day 357 read and sent; the change to day 358; then frames 0.18 s apart
local function sitting(dip, follow, newAt)
  cfg.logDip = dip; if follow == nil then cfg.logFollow = 1.5 else cfg.logFollow = follow end
  for k in pairs(HL) do HL[k] = nil end
  game = {
    [A] = { a = "A1", log = { [216] = { "320/1", "327/2", "330/5", "340/5", "350/5", "356/3" }, [257] = { "330/1", "357/1" } } },
    [B] = { a = "B1", log = { [16] = { "340/3", "350/2" } } },                     -- nothing near day 327: no dip
  }
  HL[A] = { [216] = { "320/1", "327/2", "330/5", "340/5", "350/5", "356/3" }, [257] = { "330/1", "357/1" } }
  HL[B] = { [16] = { "340/3", "350/2" } }
  X.HS.follow = nil; X.HS.logT = T; X.HS.logDay = 357; X.lastDT = 357
  noted = {}; sentA = {}; reads = {}
  SH.eng.TemporalComponent.daysTotal = 358.0
  local out = { frames = {} }
  for f = 0, 12 do                                         -- 13 frames, 0.18 s apart (speed 8): 2.16 s
    if f == newAt then table.insert(game[A].log[216], "358/1") end   -- the game's new-day entry, a frame after the change
    if f == 1 then table.insert(game[B].log[16], "358/1") end         -- a new entry of a building with no dip
    T = T + 0.18
    local s0, n0 = #sentA, #noted
    X.pre(SH, T)
    local fr = { t = T, sentA = {}, notedA = 0, notedB = 0, count = count(A, 216, 358) }
    for i = s0 + 1, #sentA do fr.sentA[#fr.sentA + 1] = sentA[i] end
    for i = n0 + 1, #noted do if noted[i].k == A then fr.notedA = fr.notedA + 1 elseif noted[i].k == B then fr.notedB = fr.notedB + 1 end end
    out.frames[f] = fr
  end
  return out
end
local function sentIn(fr, pat) for _, l in ipairs(fr.sentA) do if l:find(pat) then return true end end; return false end

print("[1. the change to day 358: the row of the building whose entry of day 327 leaves is dated in that frame]")
local o = sitting(nil, nil, 1)
local f0 = o.frames[0]
check(sentIn(f0, "^ST Y 358$") and f0.notedA == 1 and f0.notedB == 0, "day-change frame: ST Y 358, " .. A .. "'s row noted (its dip: count " .. f0.count .. "), " .. B .. "'s not")
check(f0.count == 18, "the host's count in that frame is 18 (20 - 327/2), the value a friend shows after its own roll")
check(X.stats.l_dipNote ~= nil and X.stats.l_dipNote >= 1, "counted: l_dipNote")
print("[2. the next frame: the game's 358/1 goes out in the frame it is made, by the follow read of " .. A .. " only]")
local f1 = o.frames[1]
check(sentIn(f1, "^ST L 89@10020,8120 216 7 6 358/1$"), "frame 1 (+0.18 s): ST L ... 216 7 6 358/1 sent (" .. table.concat(f1.sentA, " | ") .. ")")
check(f1.notedA == 1, "and the row noted again (the host's 19, dated in that frame)")
check(not sentIn(f1, "^ST L 4@9500,7760"), B .. "'s new entry is not read by the follow (no dip there): it waits for the 0.5 s pace")
local onlyOk = true; for _, r in ipairs(reads) do if r.only and (r.only[B] or not r.only[A]) then onlyOk = false end end
check(onlyOk, "every follow read named " .. A .. " alone")
print("[3. the follow ends after cfg.logFollow (1.5 s)]")
local nF = 0; for _, r in ipairs(reads) do if r.only then nF = nF + 1 end end
check(nF >= 6 and nF <= 9 and X.HS.follow == nil, "follow reads in " .. nF .. " frames (1.5 s at 0.18 s a frame), none after; the follow cleared")
print("[4. a later new-day entry (frame 4, +0.72 s) is sent in its own frame]")
o = sitting(nil, nil, 4)
check(not sentIn(o.frames[3], "358/1") and sentIn(o.frames[4], "^ST L 89@10020,8120 216 7 6 358/1$"), "sent at frame 4 (+0.72 s), not before")
print("[5. the control: cfg.logDip = false, cfg.logFollow = 0 (as rel-0.2.9)]")
o = sitting(false, 0, 1)
local firstSend
for f = 0, 12 do if not firstSend and sentIn(o.frames[f], "^ST L 89@10020,8120 216") then firstSend = f end end
check(o.frames[0].notedA == 0 and firstSend == nil, "no note at the change; no follow read: the entry waits for the host's 0.5 s read (hostTick, not run here)")
cfg.logDip = nil; cfg.logFollow = 1.5
print("[6. the window's edge: entries of day d-32 .. d-30 mark a building, d-29 and d-33 do not]")
for k in pairs(HL) do HL[k] = nil end
HL["x30"] = { [1] = { "328/1" } }; HL["x31"] = { [1] = { "327/1" } }; HL["x32"] = { [1] = { "326/1" } }
HL["x29"] = { [1] = { "329/1" } }; HL["x33"] = { [1] = { "325/1", "340/1" } }
noted = {}; X.HS.follow = nil
X.dayDip(SH, T, 358)
local nk = {}; for _, n in ipairs(noted) do nk[n.k] = true end
check(nk.x30 and nk.x31 and nk.x32 and not nk.x29 and not nk.x33, "noted: x30 x31 x32; not x29, x33 (" .. (function() local t = {}; for k in pairs(nk) do t[#t + 1] = k end; table.sort(t); return table.concat(t, " ") end)() .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
