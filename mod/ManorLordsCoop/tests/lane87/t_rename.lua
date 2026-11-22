-- Lane 87 desk test (no game), round 3 of 2026-11-21: a site whose type changes in place at an upgrade's start
-- (a rival's storehouse 72@ -> 99@, a house's level upgrade 3@ -> 8@) is read under its new key from the tick of the
-- change (coop_x_values.lua). Sessions l87j, l87k and l87l: the old key had been named in the upgrade's first tick
-- (cure 1), so the gone pass spared it for 3 s; the address's fraction went on under the old key, and the new key got
-- it only at the old key's end: 2.2 to 4.2 s with no work read on the new parts. Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_rename.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
local T = 100.0
os.clock = function() return T end
local function has(list, pat) for _, l in ipairs(list) do if l:find(pat, 1, true) then return true end end; return false end
local function count(list, pat) local n = 0; for _, l in ipairs(list) do if l:find(pat, 1, true) then n = n + 1 end end; return n end
local function clear(t) for i = #t, 1, -1 do t[i] = nil end end
local function valid(o) return type(o) == "table" and not o.dead end
-- Lua 5.1 has no string.pack: the floats the module packs, as their bits (the stand-in of t_cures.lua)
local function f2b(x)
  if x == 0 then return 0 end
  local m, e = math.frexp(x); e = e + 126
  return e * 2 ^ 23 + math.floor((m * 2 - 1) * 2 ^ 23 + 0.5)
end
string.pack = string.pack or function(fmt, v) return (fmt == "<f" and "F" or "U") .. ":" .. string.format("%.17g", v) end
string.unpack = string.unpack or function(fmt, s)
  local k, v = s:match("^(%a):(.*)$"); v = tonumber(v)
  if fmt == "<I4" then return k == "F" and f2b(v) or v end
  if k == "U" then
    local e = math.floor(v / 2 ^ 23); local m = v - e * 2 ^ 23
    if e == 0 then return m * 2 ^ -149 end
    return (1 + m / 2 ^ 23) * 2 ^ (e - 127)
  end
  return v
end
local io_open = io.open
io.open = function(path, mode)
  local fh, e = io_open(path, mode); if not fh then return nil, e end
  return setmetatable({}, { __index = function(_, k)
    if k == "read" then return function(_, fmt) return fh:read(fmt == "a" and "*a" or fmt) end end
    return function(_, ...) return fh[k](fh, ...) end
  end })
end
local OUT = HERE .. "sitehp_out.txt"
-- the native watcher reports an address only when its fraction's bits moved: the test writes a line only then
local function pollFile(lines) local f = assert(io_open(OUT, "wb")); f:write(lines); f:close() end
os.remove(OUT)

local nextAddr = 0x7000
local BM = {}; BM.__index = BM
function BM:GetAddress() return self.addr end
function BM:K2_GetActorLocation() return { X = self.x, Y = self.y, Z = 0 } end
function BM:GetType() return self.t end
function BM:IsRubble() return false end
local function building(t, x, y, built)
  nextAddr = nextAddr + 0x100
  return setmetatable({ t = t, x = x, y = y, addr = nextAddr, Region = {}, Data = { constructed = built and true or false }, onFire = false }, BM)
end
local sent, logs, cmds = {}, {}, {}
local arr = {}
local S = { role = "host", eng = { buildingArr = arr }, startWall = 1000, ticks = 0 }
local C = { s = S, modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
function C.stale() return false end
C.api = { un = function(x) return x end, valid = valid, btype = function(b) return b.t end, now = function() return 2000 end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function(l) sent[#sent + 1] = l end }
local function key(b) return string.format("%d@%d,%d", b.t, math.floor(b.x / 10 + 0.5), math.floor(b.y / 10 + 0.5)) end
C.world = { bkey = key, buildingByKey = function(k) for _, b in ipairs(arr) do if valid(b) and key(b) == k then return b end end end }
local P = { fn = true, dir = HERE, items = { COLLAPSE = { state = "watch" }, SITEHP = { state = "available", why = "held=0 hx=0 near=0 cap=1024 fills=0" }, MROLL = { state = "watch" } } }
function P.send(l) cmds[#cmds + 1] = l end
function P.tick() end
function P.status() return { state = "ready", items = P.items } end
C.patch = P
-- the native building table: records of the frame, each with its type and its object of this tick
local recs = {}
local function rec(b, cons) recs[#recs + 1] = { a = b.addr, cons = cons, reg = 0x5000, t = b.t, b = b } end
local function recOf(a) for _, r in ipairs(recs) do if r.a == a then return r end end end
C.snap = { buildings = function() return recs end, building = recOf, obj = function(r) return valid(r.b) and r.b or nil end }
assert(loadfile(SCRIPTS .. "coop_x_values.lua"))()
local V, M = C.values, C.modules.values
local function tick(dt) T = T + (dt or 0.6); S.ticks = S.ticks + 1; M.tick(S, T) end
C.sites = { prev = {} }
tick(2.1); tick(1.1)

print("[1. host: a type changed in place at an upgrade's start keeps its watch and is sent under its new key in that tick]")
-- a rival's storehouse begins its upgrade: unfinished in the native table, named in its first tick (the sites module's
-- list does not have it yet); its first part is built: the fraction 1
local st = building(72, 92000, 73000, false); arr[#arr + 1] = st; rec(st, false)
local K72, K99 = key(st), "99@9200,7300"
pollFile(string.format("%X 3F800000\r\n", st.addr))
clear(cmds); clear(sent); tick(0.05)
check(count(cmds, "SITEHP WATCH " .. st.addr) == 1 and has(sent, "HW P " .. K72 .. "=1"), "the upgrade's first tick: named, polled and sent under its key (" .. tostring(sent[#sent]) .. ")")
-- 0.09 s later the game changes the building's type in place (the same object and address); its new parts: 0
tick(0.05)
st.t = 99; recOf(st.addr).t = 99
pollFile(string.format("%X 00000000\r\n", st.addr))
clear(cmds); clear(sent); tick(0.04)
local both = false; for _, l in ipairs(sent) do if l:find(K99 .. "=0", 1, true) and l:find(K72 .. "=-", 1, true) then both = true end end
check(both, "the tick of the change: the new key's fraction (0) and the old key's end sent together (" .. table.concat(sent, " | ") .. ")")
check(V.w[K99] == st.addr and V.w[K72] == nil and V.wa[string.format("%X", st.addr)] == K99, "the watch moved to the new key, by its address")
check(count(cmds, "SITEHP DROP") == 0, "no DROP: the native watcher keeps the address")
check((V.stats.renamed or 0) == 1, "counted renamed")
-- the sites module lists the new key a second later; the old key is gone from its list
C.sites.prev = { [K99] = st }
clear(cmds); clear(sent); tick(1.1); tick(1.1)
check(not has(sent, K72 .. "=-") and count(cmds, "SITEHP DROP") == 0, "the sites module's list then: nothing more for the old key, no DROP")
-- the work goes on under the new key
pollFile(string.format("%X 3E800000\r\n", st.addr))
clear(sent); tick(0.6)
local f99 = V.frac and V.frac[K99]
check(f99 == 0.25, "its next fraction is read under the new key (" .. tostring(f99) .. ")")

print("[2. host: a rename the sites module lists first (no first-tick naming) is moved the same way]")
local h = building(3, 96390, 75810, false); arr[#arr + 1] = h; rec(h, false)
local K3 = key(h)
C.sites.prev[K3] = h
pollFile(string.format("%X 3F800000\r\n", h.addr))
tick(1.1); tick(1.1); tick(1.1); tick(1.1)                     -- named and an ordinary key (the sites module lists it)
check(V.w[K3] == h.addr and (V.wT[K3] == nil), "a house's level upgrade site, named and listed")
h.t = 8; recOf(h.addr).t = 8
pollFile(string.format("%X 00000000\r\n", h.addr))
clear(sent); clear(cmds); tick(0.05)
local K8 = key(h)
both = false; for _, l in ipairs(sent) do if l:find(K8 .. "=0", 1, true) and l:find(K3 .. "=-", 1, true) then both = true end end
check(both and V.w[K8] == h.addr and V.w[K3] == nil and count(cmds, "SITEHP DROP") == 0, "3@ -> 8@: moved and sent in the tick (" .. table.concat(sent, " | ") .. ")")

print("[3. a type the key does not show for another reason: no rename (the world module's key is the key)]")
local odd = building(75, 50000, 40000, false); arr[#arr + 1] = odd; rec(odd, false)
local Kodd = key(odd)
pollFile(string.format("%X 3F000000\r\n", odd.addr))
tick(0.05)
recOf(odd.addr).t = 76                                           -- the table's type mapped otherwise; the object's key the same
clear(sent); local r0 = V.stats.renamed or 0
tick(0.05); tick(0.05)
check((V.stats.renamed or 0) == r0 and V.w[Kodd] == odd.addr and not has(sent, Kodd .. "=-"), "the object's key is still the key: nothing moved")

print("[4. a first-tick try refused by the building's own word is tried again within 0.1 s, not after nameEvery]")
local late = building(18, 60000, 20000, false); late.Region = nil; arr[#arr + 1] = late; rec(late, false)
pollFile(string.format("%X 3E000000\r\n", late.addr))
clear(cmds); tick(0.05)
check(count(cmds, "SITEHP WATCH " .. late.addr) == 0, "its first tick: no region yet, not named")
late.Region = {}
clear(cmds); tick(0.15)
check(count(cmds, "SITEHP WATCH " .. late.addr) == 1, "named within 0.15 s of its region (l87n: 1.0 and 1.1 s at a 1 s retry; was " .. V.cfg.nameEvery .. " s or the sites module's look)")
-- a record the word refuses for longer (rubble, a burning site): the fast retry only in its first retryFor s
local ruin = building(18, 70000, 20000, false); ruin.Region = nil; arr[#arr + 1] = ruin; rec(ruin, false)
pollFile(string.format("%X 3E000000\r\n%X 3E000000\r\n", late.addr, ruin.addr))
local fast0, late0 = V.stats.retryFast or 0, V.stats.retryLate or 0
clear(cmds); for _ = 1, 10 do tick(0.15) end                        -- 1.5 s: tried about every 0.15 s
local fast1 = (V.stats.retryFast or 0) - fast0
for _ = 1, 30 do tick(0.2) end                                       -- 6 s more: past retryFor
local fast2 = (V.stats.retryFast or 0) - fast0
for _ = 1, 25 do tick(0.2) end                                       -- 5 s more: no fast try any more
local fast3 = (V.stats.retryFast or 0) - fast0
check(fast1 >= 8 and fast3 == fast2 and (V.stats.retryLate or 0) > late0 and count(cmds, "SITEHP WATCH " .. ruin.addr) == 0,
  "a record still refused after " .. V.cfg.retryFor .. " s is no longer tried fast (fast tries " .. fast1 .. ", then " .. fast2 .. " and " .. fast3 .. ")")
os.remove(OUT)

print(string.format("RESULT: %d passed, %d failed", pass, fail))
