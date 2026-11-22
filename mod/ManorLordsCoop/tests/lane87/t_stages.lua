-- Lane 87 desk test (no game), round 3 of 2026-11-21 (the lead's item from lane 64's l64pin26): a rival's house that
-- finished one upgrade and began the next within one look of the host's sites module (coop_sites.lua). Its friend's
-- site of the first upgrade was finished 34.7 s after the host's (no "built" went out: the house never left the list),
-- and the friend's next stage was then finished by the old "built" mark 10 s after its start. Run from the root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_stages.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local function has(list, pat) for _, l in ipairs(list) do if l:find(pat, 1, true) then return true end end; return false end
local function clear(t) for i = #t, 1, -1 do t[i] = nil end end
local function words(l) local w = {}; for x in l:gmatch("%S+") do w[#w + 1] = x end; return w end
local nextAddr = 0x1000
local function valid(o) return type(o) == "table" and not o.dead end
local BM = {}; BM.__index = BM
function BM:GetAddress() return self.addr end
function BM:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
function BM:IsRubble() return false end
function BM:getConstructionProgress() return self.p or 0.5 end
local function building(t, x, y, built)
  nextAddr = nextAddr + 0x100
  return setmetatable({ t = t, x = x, y = y, addr = nextAddr, Data = { constructed = built and true or false }, onFire = false, sleep = false }, BM)
end
local arr, recs = {}, {}
local S = { role = "host", worlds = 1, loads = 1, eng = { buildingArr = arr } }
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
local sent, logs, finished = {}, {}, {}
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
C.town = { quiet = function(f) f() end }
local items = { NF1 = { state = "on" }, NF2 = { state = "on" } }
C.patch = { fn = true, send = function() end, tick = function() end,
            status = function() return { state = "ready", finish = true, items = items } end,
            finish = function(b) finished[#finished + 1] = b; b.Data.constructed = true; return true, "sent" end }
C.values = { beforeFinish = function() end }
C.snap = { buildings = function() return recs end, obj = function(r) return valid(r.b) and r.b or nil end }
assert(loadfile(SCRIPTS .. "coop_sites.lua"))()
local B, M = C.sites, C.modules.sites
local function tick(dt) T = T + (dt or 1.1); M.tick(S, T) end

print("[1. host: a stage finished and the next begun within one look is told as built]")
local h = building(3, 95310, 76630, false); arr[1] = h; h.p = 0.93
local r = { a = h.addr, cons = false, ups = "12", b = h }; recs[1] = r
local K = "3@9531,7663"
clear(sent); tick(); tick()
check(B.prev and B.prev[K] ~= nil, "the house's upgrade 12: a site of the host's list")
-- the game finishes upgrade 12 and the house's AI begins its backyard (101) before the next look: its progress begins again
r.ups = "12.101"; h.p = 0.02
clear(sent); tick()
check(has(sent, "B IS " .. K .. "=b"), "the next look: still a site, its upgrades 12.101: the stage before told as built (" .. table.concat(sent, " | ") .. ")")
check((B.stats.stageDone or 0) == 1, "counted stageDone")
clear(sent); tick()
check(not has(sent, K .. "=b"), "said once")
-- an animal order (an ox: 13) on a site is no stage
r.ups = "12.101.13"
clear(sent); tick()
check(not has(sent, K .. "=b"), "an animal order added to the list: not a stage, nothing told")
-- the list read the same: nothing
clear(sent); tick()
check(not has(sent, K .. "=b"), "the list unchanged: nothing")
-- (the advisor) a new upgrade while the stage's progress goes on: not built (no false word to finish a friend's site early)
h.p = 0.40; clear(sent); tick()
r.ups = "12.101.102"; h.p = 0.45
local kept0 = B.stats.stageKept or 0
clear(sent); tick()
check(not has(sent, K .. "=b") and (B.stats.stageKept or 0) == kept0 + 1 and (B.stats.stageDone or 0) == 1, "a new upgrade with the progress going on (0.40 to 0.45): not told as built, counted stageKept")

print("[2. friend: the host's built is used once; the next stage waits for its own word]")
S.role = "friend"; S.worlds = 2
for i = #arr, 1, -1 do arr[i] = nil end; for i = #recs, 1, -1 do recs[i] = nil end
local f = building(3, 95310, 76630, false); arr[1] = f
recs[1] = { a = f.addr, cons = false, ups = "12", b = f }
local function msg(line) local w = words(line); return M.onMessage(S, "host", w[3], w, line) end
msg("1 0 B SITES " .. K)
tick()
check(B.here[K] ~= nil, "the friend's site of upgrade 12, on the host's list")
msg("2 0 B IS " .. K .. "=b"); tick(0.05)
check(#finished == 1 and finished[1] == f and B.done[K] == nil and B.retry[K] == nil, "the host's word: finished here at once; the mark used (done and retry cleared)")
-- the people module begins the next stage here right after (the backyard): a site again, same key
f.Data.constructed = false; recs[1].cons = false; recs[1].ups = "12.101"
tick(); tick(); tick(); tick(); tick(); tick(); tick(); tick(); tick(); tick(); tick()
check(#finished == 1, "the next stage is not finished by the old word (12 s later: still a site; before, after the 10 s retry)")
msg("3 0 B IS " .. K .. "=b"); tick(0.05)
check(#finished == 2, "its own word: finished at once (no 10 s retry left from the stage before)")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
