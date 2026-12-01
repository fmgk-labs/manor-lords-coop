-- Desk test (lane 82, task 82g item 3): a refused order of a unit that is up here is no notice (coop_x_army.lua onAck).
-- The player's own call-up made on a friend sends a MOVE and a SKILL ahead of its RALLY; the host's unit is still at home
-- and refuses them ("the unit has no men there"). Runs WITHOUT the game, under Lua 5.1:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_ack82.lua <an empty folder> [<another coop_x_army.lua>]
-- The cases marked * fail with rel-0.2.9's coop_x_army.lua (9ec42436).
--   1* MOVE and SKILL refused "no men there", the unit up here: no notice, a log line
--   2  the same with the unit at home here: the notice as before
--   3  another refusal of a unit up here (the building gone): the notice as before
--   4  Coop.m82ackUp = false: the notice as before
local armyFile = (arg and arg[2]) or rawget(_G, "ARG2") or (HERE .. "../../Scripts/coop_x_army.lua")
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local logs, sent, notes, mod = {}, {}, {}, nil
local rs = { [59] = 1, [60] = 0 }
local function fmt(f, ...) local ok, s = pcall(string.format, f, ...); return ok and s or f end
_G.Coop = {
  register = function(name, m) if name == "army" then mod = m end end,
  api = { valid = function(o) return o ~= nil end, log = function(f, ...) logs[#logs + 1] = fmt(f, ...) end,
          send = function(l) sent[#sent + 1] = l end, far = function() return false end, un = function(x) return x end,
          toHost = function(h) return h end, toLocal = function(h) return h end, helper = function() end,
          now = function() return 1000 + os.clock() end },
  armyApi = { sqValid = function(h) return rs[h] ~= nil end, sqState = function(h) return { rs = rs[h] or 0, n = 5 } end },
  notify = function(kind, text) notes[#notes + 1] = text end,
}
print("coop_x_army.lua: " .. armyFile)
local chunk, e = loadfile(armyFile); if not chunk then error(e) end
chunk()
local C = Coop
local function words(l) local w = {}; for x in l:gmatch("%S+") do w[#w + 1] = x end; return w end
local names = { [59] = "Spearmen", [60] = "Infantry" }
local friend = { role = "friend", name = "friend2", seq = 0, stats = {}, localOrderT = {}, mine = { [59] = true, [60] = true },
                 sc = { GetSquad = function(_, t) return { Name = { ToString = function() return names[t.Value] end } } end } }
local host = { role = "host", name = "host", stats = {}, curPeer = "friend2" }
local function friendSends(line) friend.seq = friend.seq + 1; C.s = friend; C.orderSent(friend.seq, line); return friend.seq, tostring(friend.seq) .. " 999.000 " .. line end
local function hostAnswers(wireLine, ok, r) C.s = host; sent = {}; C.orderAnswer(host, "friend2", words(wireLine), ok, r); return sent[1] end
local function friendReads(ackLine) C.s = friend; return mod.onMessage(friend, "host", "A", words("77 1234.500 " .. ackLine), ackLine) end
local function lastLog(pat) for i = #logs, 1, -1 do if logs[i]:find(pat) then return logs[i] end end end

-- 1* the unit up here
local s1, l1 = friendSends("O MOVE 59 100 200 0")
friendReads(hostAnswers(l1, true, "empty"))
local s2, l2 = friendSends("O SKILL 59 11 on")
friendReads(hostAnswers(l2, true, "empty"))
check(#notes == 0, "1* MOVE and SKILL refused 'no men there', the unit up here: no notice (" .. #notes .. ")")
check(lastLog("ORDER " .. s1 .. " refused %(no men there on the host%)") ~= nil and lastLog("ORDER " .. s2 .. " refused %(no men there") ~= nil, "1* logged instead")
-- 2 the unit at home here
local s3, l3 = friendSends("O MOVE 60 100 200 0")
friendReads(hostAnswers(l3, true, "empty"))
check(#notes == 1 and notes[1]:find("Infantry") and notes[1]:find("no men there"), "2 the unit at home here: the notice (" .. tostring(notes[1]) .. ")")
-- 3 another refusal of a unit up here
local s4, l4 = friendSends("O BLD 59 12@3,4 1 2 3")
friendReads(hostAnswers(l4, true, "building not found"))
check(#notes == 2 and notes[2]:find("no longer there"), "3 another refusal, the unit up here: the notice (" .. tostring(notes[2]) .. ")")
-- 4 the switch
C.m82ackUp = false
local s5, l5 = friendSends("O MOVE 59 100 200 0")
friendReads(hostAnswers(l5, true, "empty"))
check(#notes == 3 and notes[3]:find("Spearmen") and notes[3]:find("no men there"), "4 Coop.m82ackUp = false: the notice (" .. tostring(notes[3]) .. ")")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
