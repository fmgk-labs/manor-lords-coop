-- Lane 86 (2026-11-21): the shared parts of the desk tests of the walks in the modules (t_walk_<module>.lua). Not a
-- test by itself. A made-up game list in the game's way (a userdata: # and [i]; a read past its end RAISES here, the
-- game's would grow), changes made the game's way (table.remove: every later entry moves down one place, l86sk), the
-- cases, a function finder through upvalues, and the check counter.
local H = {}
H.pass, H.fail = 0, 0
function H.check(ok, what) if ok then H.pass = H.pass + 1; print("  PASS  " .. what) else H.fail = H.fail + 1; print("  FAIL  " .. what) end end
function H.done() print(string.format("\nRESULT: %d passed, %d failed", H.pass, H.fail)); if H.fail > 0 then error("desk test failed") end end
math.tointeger = math.tointeger or function(x) if type(x) == "number" and x == math.floor(x) then return x end end

-- the list: H.list is the table behind H.arr (the game list the module reads)
H.list = {}
H.arr = newproxy(true)
local pm = getmetatable(H.arr)
pm.__len = function() return #H.list end
pm.__index = function(_, i)
  if type(i) ~= "number" or i < 1 or i > #H.list then error("READ PAST THE END of the game list: place " .. tostring(i) .. " of " .. #H.list) end
  return H.list[i]
end
local nextAddr = 0x40000
function H.obj(o) o = o or {}; nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.alive = true; o.GetAddress = function() return a end; o.IsValid = function() return o.live end; return o end

-- a number for a building added during a test, never one of a made-up town's (those are 1 to 999)
H.ids = 1000
function H.newId() H.ids = H.ids + 1; return H.ids end
-- the cases: at = the cursor after which the change is made; each change keeps the list valid
H.CASES = {
  { name = "an entry leaves behind the cursor", go = function(mk) table.remove(H.list, 2) end, harm = true },
  { name = "the entry read last leaves", last = true, harm = true },
  { name = "the demolish shape (one leaves behind, one added at the end: same length)", go = function(mk) table.remove(H.list, 2); H.list[#H.list + 1] = mk(H.newId()) end, harm = true },
  -- (round 4) the game's UNIT list fills a hole from ahead (l86w2: the unit that filled the hole behind the cursor was
  -- never counted): the last entry takes the place of one taken out behind the cursor, and one comes at the end
  { name = "the swap shape (one behind the cursor taken out, the last entry fills its hole, one added at the end: same length)", go = function(mk) local n = #H.list; H.list[2] = H.list[n]; H.list[n] = nil; H.list[#H.list + 1] = mk(H.newId()) end, harm = true },
  { name = "an entry leaves ahead of the cursor", go = function(mk) table.remove(H.list, #H.list) end },
  { name = "an entry is added at the end", go = function(mk) H.list[#H.list + 1] = mk(H.newId()) end },
}
-- apply a case at cursor c (the place read last)
function H.apply(cs, c, mk) if cs.last then table.remove(H.list, c) else cs.go(mk) end end

-- a local function of a loaded module, through the upvalues of the functions it exposes (tables named in deep too)
function H.find(roots, name)
  local seenF, seenT, queue = {}, {}, {}
  local function addT(t) if type(t) == "table" and not seenT[t] then seenT[t] = true; for _, v in pairs(t) do if type(v) == "function" then queue[#queue + 1] = v elseif type(v) == "table" then addT(v) end end end end
  for _, r in ipairs(roots) do if type(r) == "function" then queue[#queue + 1] = r else addT(r) end end
  local qi = 1
  while queue[qi] and qi < 20000 do
    local f = queue[qi]; qi = qi + 1
    if not seenF[f] then
      seenF[f] = true
      local i = 1
      while true do
        local n, v = debug.getupvalue(f, i)
        if not n then break end
        if n == name and type(v) == "function" then return v end
        if type(v) == "function" then queue[#queue + 1] = v end
        i = i + 1
      end
    end
  end
end

-- the walk rule (Scripts/coop_walk.lua) into a made-up core C
function H.walkRule(C, here) local f = assert(loadfile(here .. "../../Scripts/coop_walk.lua")); local saved = _G.Coop; _G.Coop = C; f(); _G.Coop = saved end

-- what a walk gathered (got) against a clean walk's (want): the standing ones it lacks (the harm) and the gone ones it kept
function H.diff(got, want)
  local missing, extra = {}, {}
  for k in pairs(want) do if not got[k] then missing[#missing + 1] = tostring(k) end end
  for k in pairs(got) do if not want[k] then extra[#extra + 1] = tostring(k) end end
  table.sort(missing); table.sort(extra)
  return missing, extra, string.format("standing ones it lacks %d%s, gone ones it kept %d", #missing, missing[1] and (" (" .. missing[1] .. ")") or "", #extra)
end
function H.sameSet(a, b)
  for k in pairs(a) do if not b[k] then return false, "only in the walk's: " .. tostring(k) end end
  for k in pairs(b) do if not a[k] then return false, "missing: " .. tostring(k) end end
  return true
end
return H
