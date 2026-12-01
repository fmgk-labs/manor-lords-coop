-- Desk test (lane 89, round 16, item 1: l89ah day 293, pt 32@10240,8120 timePct, the friend's pie 27.56.17 against the
-- host's 26.57.17 from the host's line of 608.991 to its next one at 618.194): A DIGEST IS OLDER THAN THE LINES THAT CAME
-- AFTER IT. coop_x_stats.lua friendDigest: a list whose host line came after the digest is left as that line made it.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_digestorder.lua
-- (the harness is t_agewait.lua's: one building with a five-entry time list, the module loaded as a host and as a friend)
-- The order of l89ah: the host answers the friend's ASK ALL with ST U (the list A) and ST D (A's digest); before the
-- friend's pass over its buildings reaches the building, the host's list changes (B) and its ST U B comes; then the pass
-- takes the digest, and the friend's looks compare.
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
math.type = math.type or function(x) if type(x) ~= "number" then return nil end; return (x == math.floor(x)) and "integer" or "float" end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local function nameObj(s) return { ToString = function() return s end } end
local function prop(name, kind, off, extra)
  local p = { n = name, k = kind, off = off or 0 }
  for k, v in pairs(extra or {}) do p[k] = v end
  p.GetFName = function() return nameObj(name) end
  p.GetClass = function() return { GetFName = function() return nameObj(kind) end } end
  p.GetOffset_Internal = function() return p.off end
  p.GetInner = function() return p.inner end
  p.GetStruct = function() return p.struct end
  return p
end
local function struct(name, props)
  return { GetFName = function() return nameObj(name) end, IsValid = function() return true end,
           ForEachProperty = function(self, fn) for _, p in ipairs(props) do fn(p) end end }
end
local TIME = struct("ProductionTimeEntry", { prop("timeTaken", "DoubleProperty", 0) })
local REG = {
  ["/Script/ManorLords.ProductionTrackerComponent"] = struct("C", {   -- as the game's: no map, DateCreated at +A0h
    prop("DateCreated", "Int64Property", 0xA0),
    prop("timeEntries", "ArrayProperty", 0x120, { inner = prop("x", "StructProperty", 0, { struct = TIME }) }) }),
  ["/Script/ManorLords.ProductionTimeEntry"] = TIME,
}
_G.StaticFindObject = function(path) return REG[path] end
_G.FName = function(s) return nameObj(s) end
local nextAddr = 0x10000
local function obj(t) nextAddr = nextAddr + 0x100; local a = nextAddr; t.alive = true; t.GetAddress = function() return a end; return t end
-- the list A as l89ah's host sent it at the ASK ALL (604.435) and B (608.991: the second entry grew)
local A = { 18.46037483215332, 38.294008407741785, 12.149376928806305, 0, 0.36240671761333942 }
local B = { 18.46037483215332, 40.272759173065424, 12.149376928806305, 0, 0.36240671761333942 }
local function setList(trk, v) for i = 1, #v do trk.timeEntries[i].timeTaken = v[i] end end
local function copy(role)
  local lord = obj({ commandedSquads = {} }); function lord:getManors() return {} end
  local region = obj({ tag = "zwei", ownerPawn = lord, workerFamilies = {}, price = {} })
  local trk = obj({ DateCreated = 200, timeEntries = {} })
  for i = 1, #A do trk.timeEntries[i] = { timeTaken = A[i] } end
  function trk:GetTimePercentagesForAllCategories()
    local tot = 0; for _, e in ipairs(self.timeEntries) do tot = tot + e.timeTaken end
    local t = {}; for i, e in ipairs(self.timeEntries) do t[i] = tot > 0 and e.timeTaken / tot * 100 or 0 end
    return t
  end
  function trk:GetNumberOfGoodTypesInLog() return 0 end
  local b1 = obj({ key = "32@10240,8120", ProductionTrackerComponent = trk })
  local eng = obj({ buildingArr = { b1 }, regions = { region }, TemporalComponent = { daysTotal = 293 } })
  local S = { role = role, name = role, eng = eng, p1 = lord, stats = {} }
  return { S = S, b1 = b1, trk = trk, sent = {}, mods = {}, logs = {} }
end
local function load(X)
  local C = { register = function(n, m) X.mods[n] = m end, hold = false }
  C.api = { valid = function(o) return o ~= nil and (type(o) ~= "table" or o.alive ~= false) end, un = function(x) return x end,
            send = function(l) X.sent[#X.sent + 1] = l end, log = function(fmt, ...) X.logs[#X.logs + 1] = string.format(fmt, ...) end,
            toLocal = function(h) return h end, toHost = function(h) return h end }
  C.world = { bkey = function(b) return b.key end, rkey = function(r) return r.tag end,
              regionByKey = function(k) for _, r in ipairs(X.S.eng.regions) do if r.tag == k then return r end end end }
  C.armyApi = { sqValid = function() return false end, unitsOf = function() return {} end, sqState = function() return nil end }
  C.s = X.S
  _G.Coop = C
  local chunk = assert(loadfile(HERE .. "../../Scripts/coop_x_stats.lua"))
  chunk(); X.C = C; X.M = X.mods.stats
end
local clock = 100
os.clock = function() return clock end
local function deliver(from, to, who)
  local q = from.sent; from.sent = {}
  for _, l in ipairs(q) do
    local w = { "1", "0" }; for x in l:gmatch("%S+") do w[#w + 1] = x end
    _G.Coop = to.C; to.M.onMessage(to.S, who or "host", w[3], w, l)
  end
  return q
end
local function tick(X, n) for _ = 1, n or 1 do clock = clock + 0.3; _G.Coop = X.C; X.M.tick(X.S, clock) end end
local function pie(X) local t = X.trk:GetTimePercentagesForAllCategories(); local s = {}; for i, v in ipairs(t) do s[i] = string.format("%d", math.floor(v)) end; return table.concat(s, ".") end
local function lines(q, pat) local n = 0; for _, l in ipairs(q) do if l:find(pat, 1, true) then n = n + 1 end end; return n end

-- one start-up: the host's world runs (its first pass notes the building), the friend joins and asks for everything
local function startUp(order)
  local H, F = copy("host"), copy("friend")
  load(H); load(F)
  H.S.worldT = clock - 200; F.S.worldT = clock - 10      -- the friend: past its 5 s gate, inside its first 30 s (the trail)
  _G.Coop = H.C; H.M.onWorld(H.S); _G.Coop = F.C; F.M.onWorld(F.S)
  F.C.stats.cfg.digestOrder = order
  tick(H, 4)                                             -- the host's first pass: the save's lists, nothing sent
  _G.Coop = F.C; F.M.tick(F.S, clock)                    -- the friend's tick: ST ASK ALL
  local ask = deliver(F, H, "friend1")
  tick(H, 3)                                             -- the host's pass with digests: ST SPEC, ST U A, ST D A
  local q1 = deliver(H, F)
  return H, F, ask, q1
end

-- 1. THE l89ah ORDER: the host's newer line (B) came before the friend's pass reached the building
local function lateDigest(order)
  local H, F, ask, q1 = startUp(order)
  setList(H.trk, B); tick(H, 2)                          -- the host's own look sends its new pie (ST U B)
  local q2 = deliver(H, F)
  local seen = {}
  for _ = 1, 6 do tick(F, 1); seen[#seen + 1] = pie(F) end   -- the friend's pass (the digest), then its looks (1.8 s)
  return H, F, ask, q1, q2, seen
end
local H1, F1, ask1, q1a, q2a, s1 = lateDigest(nil)
check(lines(ask1, "ST ASK ALL") == 1 and lines(q1a, "ST U 32@10240,8120 5 ") == 1 and lines(q1a, "ST D 32@10240,8120 ") == 1 and lines(q2a, "ST U 32@10240,8120 5 ") == 1,
  "1. the order: the ASK ALL answer (ST U, ST D), then the host's newer ST U before the friend's pass")
local pA, pB = (function() local X = copy("x"); local a = pie(X); setList(X.trk, B); return a, pie(X) end)()
check(pA ~= pB, "1. the lists A and B have other pies (" .. pA .. ", " .. pB .. ")")
check(s1[1] == pB and s1[#s1] == pB, "1. the host's newer pie written at the friend's first tick and kept (" .. table.concat(s1, " ") .. ")")
local left = false; for _, l in ipairs(F1.logs) do if l:find("U digest:", 1, true) and l:find("32@10240,8120=left:", 1, true) then left = true end end
check(left and (F1.C.stats.X and true or true), "1. the trail of the first 30 s names the digest left for the newer line")
local H2, F2, ask2, q1b, q2b, s2 = lateDigest(false)
local stuck = true; for _, p in ipairs(s2) do if p ~= pA then stuck = false end end
check(stuck, "1. the control (cfg.digestOrder = false, as before): the friend keeps its own pie " .. pA .. " through 1.8 s of looks (" .. table.concat(s2, " ") .. ")")
local own = false; for _, l in ipairs(F2.logs) do if l:find("U digest:", 1, true) and l:find("32@10240,8120=own:", 1, true) then own = true end end
check(own, "1. the control's trail: the digest stored this copy's own list as the host's")

-- 2. THE USUAL ORDER: the pass took the digest before the host's list changed: the newer line is written (both)
local function earlyDigest(order)
  local H, F = startUp(order)
  tick(F, 2)                                             -- the pass: the digest (A equals this copy's own)
  local before = pie(F)
  setList(H.trk, B); tick(H, 2); deliver(H, F)
  tick(F, 2)
  return before, pie(F)
end
local b1, a1 = earlyDigest(nil)
check(b1 == pA and a1 == pB, "2. the digest taken before the change: the host's newer pie written (" .. b1 .. " -> " .. a1 .. ")")
local b2, a2 = earlyDigest(false)
check(b2 == pA and a2 == pB, "2. ... the same in the control (" .. b2 .. " -> " .. a2 .. ")")

-- 3. NOTHING NEWER: the digest equals this copy's own list, no later line: nothing written, the pie stays (both)
local function noChange(order)
  local H, F = startUp(order)
  tick(F, 4)
  return pie(F), F.C.stats.X
end
local p3 = noChange(nil)
check(p3 == pA, "3. no newer line: the friend's own list (the host's) stays (" .. p3 .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
