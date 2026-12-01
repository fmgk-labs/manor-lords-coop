-- Desk test (lane 89, round 7, the check): the host's market rows (section mk) dated at its send of a changed list
-- (coop_x_stats.lua hostList and the base price: mkNote -> Coop.world.proofNoteWorld), in the form X.wideWorld and
-- X.wideRegion give them. No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_mknote.lua mod/ManorLordsCoop/Scripts/coop_x_stats.lua
-- The case of l89n day 415 (mk FMS hash): the host's reads -207 and +53 ms around a friend's list from the host's line.
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end
math.type = math.type or function(x) if type(x) ~= "number" then return nil end; return (x == math.floor(x)) and "integer" or "float" end
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local sent, notes, mod = {}, {}, nil
local function live(o) return type(o) == "table" and o.live == true end
Coop = {
  register = function(name, m) if name == "stats" then mod = m end end, stale = function() return false end,
  api = { valid = live, un = function(o) return o end, now = os.clock, isPaused = function() return false end, btype = function(b) return b.type end,
    log = function() end, send = function(line) sent[#sent + 1] = line end }
}
assert(loadfile(ARG1))()
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end end
end
local hostList, hash, elemStr = nil, nil, nil
for _, f in pairs(mod) do if type(f) == "function" then hostList = hostList or upvalue(f, "hostList"); hash = hash or upvalue(f, "hash"); elemStr = elemStr or upvalue(f, "elemStr") end end
check(hostList and hash and elemStr, "0. the module's hostList, hash and elemStr found")
if not (hostList and hash and elemStr) then print(string.format("RESULT: %d passed, %d failed", pass, fail)); error("not found") end
local mkNote = upvalue(hostList, "mkNote")
Coop.world = { cfg = { proof = true }, proofNoteWorld = function(s, key, row) notes[#notes + 1] = { s = s, key = key, row = row }; return true end }
local E = { num = "f" }
local function wideRow(arr) local t = {}; for i = 1, #arr do t[i] = elemStr(E, arr[i]) end; return #arr .. "|" .. hash(table.concat(t, ",")) end
-- 1. a changed supply list: sent, and its row noted as X.wideWorld makes it
local arr = { 10.5, 3, 7.25 }
hostList("FMS", arr, E, true)
arr[2] = 4
notes, sent = {}, {}
hostList("FMS", arr, E, false)
check(#sent == 1 and #notes == 1 and notes[1].s == "mk" and notes[1].key == "FMS" and notes[1].row == wideRow(arr),
  "1. the supply list changed: one line sent and its row dated (" .. tostring(notes[1] and notes[1].row) .. " / " .. wideRow(arr) .. ")")
-- 2. unchanged: nothing sent, nothing noted
notes, sent = {}, {}
hostList("FMS", arr, E, false)
check(#sent == 0 and #notes == 0, "2. the list unchanged: nothing sent, nothing dated")
-- 3. a region's price list: its row under the region's key
notes, sent = {}, {}
hostList("zwei", { 1.5, 2 }, E, false)
check(#notes == 1 and notes[1].key == "zwei" and notes[1].row == wideRow({ 1.5, 2 }), "3. a region's prices: dated under its key")
-- 4. the base price: "1|<price>" as X.wideWorld makes it
notes = {}
if mkNote then mkNote("BASE", 1, { "1.25" }) end
check(#notes == 1 and notes[1].row == "1|1.25", "4. the base price: its row 1|<price> (" .. tostring(notes[1] and notes[1].row) .. ")")
-- 5. the check off (a player's game): sent as before, nothing dated
Coop.world.cfg.proof = false; notes, sent = {}, {}
arr[3] = 8
hostList("FMS", arr, E, false)
check(#sent == 1 and #notes == 0, "5. the check off: the line as before, nothing dated")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
