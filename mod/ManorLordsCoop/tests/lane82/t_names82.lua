-- Lane 82, task 82f item 3: desk test of THE HOST'S NAMES WITH ITS GROWTH (coop_x_people.lua: the host's V G F and M
-- lines end with "<role>~<name>"; a friend makes the person with that name, or renames its own game's person).
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_names82.lua [<scratch dir>] [<other coop_x_people.lua>]
-- The host's growth look (hostGrowBody) and the friend's take of one line (friendGrowOne) run on made-up regions,
-- families and villagers; the game's own make (makeVillager) is a stand-in that records the name it is given.
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local file = (arg and arg[2]) or rawget(_G, "ARG2") or (scripts .. "coop_x_people.lua")
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

if not math.tointeger then math.tointeger = function(x) x = tonumber(x); if x and x == math.floor(x) then return x end; return nil end end   -- (the game's Lua is 5.4)
local T = 1000
os.clock = function() return T end
local nextA = 0x100000
local function fstr(s) return { ToString = function() return s end } end
local function person(role, name, badPtr)
  nextA = nextA + 0x100; local a = badPtr and -1 or nextA
  local u = { assignedUnitRole = role, currentUnitRole = role, GetAddress = function() return a end, IsValid = function() return true end }
  u.nm = name
  setmetatable(u, { __index = function(t, k) if k == "DisplayName" then return fstr(rawget(t, "nm")) end end,
                    __newindex = function(t, k, v) if k == "DisplayName" then rawset(t, "nm", v) else rawset(t, k, v) end end })
  return u
end
local function bld(k) return { key = k, IsValid = function() return true end } end
local function family(home, ...) return { familyHome = (home and home ~= "-") and bld(home) or nil, familyMembers = { ... } } end
local sent, logs = {}, {}
local S = { role = "host", on = true, stats = {}, worlds = 1 }
S.eng = { regions = {}, unitArr = {}, IsValid = function() return true end, getDaysTotal = function() return 400 end }
S.p1 = { GetAddress = function() return 0x42 end, IsValid = function() return true end }
local mods = {}
_G.Coop = { s = S, people = { on = { grow = true, families = true, members = true, growRivals = false } }, values = { frOn = true },
  register = function(n, m) mods[n or "?"] = m end,
  api = { valid = function(o) return o ~= nil and o ~= false end, un = function(o) return o end, log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end,
          send = function(l) sent[#sent + 1] = l end, btype = function() return 3 end, isPaused = function() return false end },
  events = { hostO = {} } }
local C = _G.Coop
C.register = function(a, b) mods.people = b or a end
local okL, eL = pcall(dofile, file)
check(okL, "coop_x_people.lua loads with a made-up core (" .. tostring(eL) .. ")")
local P = C.people
local function upv(f, name) local i = 1; while true do local n, v = debug.getupvalue(f, i); if not n then return end; if n == name then return v, i end; i = i + 1 end end
local function setUp(f, name, v) local _, i = upv(f, name); assert(i, "no upvalue " .. name); debug.setupvalue(f, i, v) end
local hostGrowBody = upv(P.flushGrow, "hostGrowBody")
local friendGrow = upv(P.growNow, "friendGrow")
local friendGrowOne = friendGrow and upv(friendGrow, "friendGrowOne")
check(type(hostGrowBody) == "function" and type(friendGrowOne) == "function", "the host's growth look and the friend's take are found")

-- the host's town: one region "hof", families with homes (keys come from bkeyOrDash / bkey: a stand-in)
local reg = { workerFamilies = {}, IsValid = function() return true end }
setUp(hostGrowBody, "ownRegions", function() return { hof = reg } end)
setUp(hostGrowBody, "famState", function(r)
  local t = {}
  for i, F in ipairs(r.workerFamilies) do local m = F.familyMembers; t[i] = { n = #m, h = F.familyHome and F.familyHome.key or "-", id = (m[1] and tostring(m[1]:GetAddress())) or ("x" .. i) } end
  return t
end)
reg.workerFamilies = { family("3@1/1", person(0, "Hanns"), person(1, "Agnes")) }
P.gLast = nil; sent = {}
hostGrowBody(S, T)                                   -- the first look: the state, no line
check(#sent == 0, "host: the first look sends nothing")
-- 1 a new member: the M line ends with the new person's role and name (encoded)
table.insert(reg.workerFamilies[1].familyMembers, person(2, "Hans Peter"))
T = T + 1; hostGrowBody(S, T)
check(#sent == 1 and sent[1]:match("^V G hof 400 M 1 3 3@1/1 2~Hans%%20Peter$") ~= nil, "host: a person more: the M line ends with 2~Hans%20Peter (" .. tostring(sent[1]) .. ")")
-- 2 a new family: the F line ends with the head's tag
sent = {}
reg.workerFamilies[2] = family("3@2/2", person(0, "Seitz"))
T = T + 1; hostGrowBody(S, T)
check(#sent == 1 and sent[1] == "V G hof 400 F 2 3@2/2 0~Seitz", "host: a new family: the F line ends with 0~Seitz (" .. tostring(sent[1]) .. ")")
-- 3 a person whose stored pointer does not look like one: no name read, the line as before
sent = {}
table.insert(reg.workerFamilies[2].familyMembers, person(1, "Gret", true))
T = T + 1; hostGrowBody(S, T)
check(#sent == 1 and sent[1] == "V G hof 400 M 2 2 3@2/2", "host: a person read with the pointer check failing: no tag (" .. tostring(sent[1]) .. ")")
-- 4 switch off: no tags
sent = {}; P.on.growNames = false
table.insert(reg.workerFamilies[1].familyMembers, person(2, "Ulrich"))
T = T + 1; hostGrowBody(S, T)
check(#sent == 1 and sent[1] == "V G hof 400 M 1 4 3@1/1", "host: Coop.people.on.growNames = false: the line as before (" .. tostring(sent[1]) .. ")")
P.on.growNames = nil

-- the friend
S.role = "friend"
local fr = { workerFamilies = {}, IsValid = function() return true end, AddNewFamilyMember = function(self, place, u) table.insert(self.workerFamilies[place + 1].familyMembers, u) end }
setUp(friendGrowOne, "growRegions", function() return { hof = fr } end)
local madeName
setUp(friendGrowOne, "makeVillager", function(S0, r, role, pos, name) madeName = name or false; local u = person(role, name or ("Own" .. role)); return u end)
setUp(friendGrowOne, "spawnPlace", function() return { X = 0, Y = 0, Z = 0 } end)
setUp(friendGrowOne, "bkey", function(o) return o.key end)
setUp(friendGrowOne, "findBuilding", function(S0, k) return bld(k) end)
local function ev(kind, place, n, home, tag) return { rk = "hof", day = 400, kind = kind, place = place, n = n, home = home, tag = tag, t = T } end
-- 5 a person more: made with the host's name when the roles agree
fr.workerFamilies = { family("3@1/1", person(0, "Hanns"), person(1, "Agnes")) }
local ok, done, what = pcall(friendGrowOne, S, T, ev("M", 1, 3, "3@1/1", "2~Hans%20Peter"))
check(ok and done and madeName == "Hans Peter", "friend: the person made with the host's name Hans Peter (" .. tostring(what) .. ")")
check(fr.workerFamilies[1].familyMembers[3].DisplayName:ToString() == "Hans Peter", "friend: the family's third person is Hans Peter")
-- 6 the host's person has another role than this copy's rule makes: made, the name not given
fr.workerFamilies = { family("3@1/1", person(0, "Hanns")) }      -- a head alone: this copy's rule makes a wife (1)
madeName = nil
ok, done, what = pcall(friendGrowOne, S, T, ev("M", 1, 2, "3@1/1", "2~Peter"))
check(ok and done and madeName == false and tostring(what):find("role 2", 1, true) ~= nil, "friend: the host's is a son, this copy makes a wife: no name given, said (" .. tostring(what) .. ")")
-- 7 this copy's own game made the person first: renamed to the host's name (same role)
fr.workerFamilies = { family("3@1/1", person(0, "Hanns"), person(1, "Agnes"), person(2, "Jorg")) }
ok, done, what = pcall(friendGrowOne, S, T, ev("M", 1, 3, "3@1/1", "2~Heintz"))
check(ok and done and fr.workerFamilies[1].familyMembers[3].DisplayName:ToString() == "Heintz", "friend: its own game's Jorg renamed Heintz (" .. tostring(what) .. ")")
check(tostring(what):find("named Heintz", 1, true) ~= nil, "friend: the rename is in the log word")
-- 8 ... but not a person of another role
fr.workerFamilies = { family("3@1/1", person(0, "Hanns"), person(1, "Agnes"), person(3, "Grete")) }
ok, done, what = pcall(friendGrowOne, S, T, ev("M", 1, 3, "3@1/1", "2~Heintz"))
check(ok and done and fr.workerFamilies[1].familyMembers[3].DisplayName:ToString() == "Grete", "friend: a daughter here where the host has a son: not renamed (" .. tostring(what) .. ")")
-- 9 a new family's head: made with the tag's name (makeFamily)
fr.workerFamilies = { family("3@1/1", person(0, "Hanns")) }
local makeFamilyReal = upv(friendGrowOne, "makeFamily")
setUp(friendGrowOne, "makeFamily", function(S0, clock, rk, r, place, homeKey, tag) madeName = tag; return true, "family made" end)
ok, done, what = pcall(friendGrowOne, S, T, ev("F", 2, nil, "3@2/2", "0~Seitz"))
check(ok and done and madeName == "0~Seitz", "friend: a new family: the tag is handed to makeFamily (" .. tostring(madeName) .. ")")
-- 10 the head of a family this copy's own game brought: renamed
fr.workerFamilies = { family("3@1/1", person(0, "Hanns")), family("3@2/2", person(0, "Michel")) }
ok, done, what = pcall(friendGrowOne, S, T, ev("F", 2, nil, "3@2/2", "0~Seitz"))
check(ok and done and fr.workerFamilies[2].familyMembers[1].DisplayName:ToString() == "Seitz", "friend: its own game's head Michel renamed Seitz (" .. tostring(what) .. ")")
-- 11 a line without a tag (a host before this change): nothing renamed
fr.workerFamilies = { family("3@1/1", person(0, "Hanns"), person(1, "Agnes"), person(2, "Jorg")) }
ok, done, what = pcall(friendGrowOne, S, T, ev("M", 1, 3, "3@1/1", nil))
check(ok and done and fr.workerFamilies[1].familyMembers[3].DisplayName:ToString() == "Jorg", "friend: a line with no tag renames nobody")
-- 12 the line's parse: the tag is the last word of the M and F lines
C.hold = true                                      -- (the queue is read, not taken: friendGrow waits while the core holds)
P.gq = {}
local Mod = mods.people
local words = function(l) local t = {}; for x in l:gmatch("%S+") do t[#t + 1] = x end; return t end
pcall(Mod.onMessage, S, "host", "V", words("1000.000 host V G hof 401 M 1 3 3@1/1 2~Hans%20Peter"), "")
local q1 = P.gq and P.gq[#P.gq]
check(q1 and q1.kind == "M" and q1.n == 3 and q1.home == "3@1/1" and q1.tag == "2~Hans%20Peter", "friend: the M line's tag is read (" .. tostring(q1 and q1.tag) .. ")")
P.gq = {}
pcall(Mod.onMessage, S, "host", "V", words("1000.000 host V G hof 401 F 2 3@2/2 0~Seitz"), "")
local q2 = P.gq and P.gq[#P.gq]
check(q2 and q2.kind == "F" and q2.home == "3@2/2" and q2.tag == "0~Seitz", "friend: the F line's tag is read (" .. tostring(q2 and q2.tag) .. ")")
C.hold = nil
-- 13 makeFamily itself takes the tag's name for the head (the real function, with the game's calls made up)
local mf = makeFamilyReal
if type(mf) == "function" then
  local r2 = { workerFamilies = { family("3@1/1", person(0, "Hanns")) }, IsValid = function() return true end }
  r2.AddNewFamily = function(self, list) table.insert(self.workerFamilies, family("-", list[1])); return #self.workerFamilies - 1 end
  r2.SetFamilyHome = function() end
  setUp(mf, "makeVillager", function(S0, r, role, pos, name) madeName = name; return person(role, name or "Own") end)
  setUp(mf, "findBuilding", function() return nil end)
  setUp(mf, "spawnPlace", function() return { X = 0, Y = 0, Z = 0 } end)
  setUp(mf, "hostPeople", function() return nil end)
  madeName = nil
  local okF, resF = pcall(mf, S, T, "hof", r2, 2, "-", "0~Seitz")
  check(okF and resF == true and madeName == "Seitz", "makeFamily: the head made with the tag's name Seitz (" .. tostring(madeName) .. ")")
else check(false, "makeFamily found") end
print(string.format("RESULT: %d passed, %d failed", pass, fail))
