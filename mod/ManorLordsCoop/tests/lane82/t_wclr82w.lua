-- Desk test (lane 82, task 82w): the notes of task 82u's dismissal rule (S.m82coOf: each squad's company; S.m82disCo:
-- the send-home presses by company; S.m82sel: the selection of the last look) are of ONE world. A fresh world clears
-- them (coop.lua, the world attach in objs()); the same world attached again keeps them. Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_wclr82w.lua <an empty folder>
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local dir = (arg and arg[1]) or ARG1
if not dir then print("give an empty folder"); os.exit(2) end
dir = dir:gsub("\\", "/"); if dir:sub(-1) ~= "/" then dir = dir .. "/" end
if _VERSION == "Lua 5.1" then
  local mt = getmetatable(io.stdout)
  local read0 = mt.__index.read
  mt.__index.read = function(f, fmt, ...) if fmt == "a" or fmt == "l" or fmt == "n" then fmt = "*" .. fmt end; return read0(f, fmt, ...) end
  table.unpack = table.unpack or unpack
  math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
end
_G.COOP_LINK_DIR = dir
_G.LoopInGameThreadWithDelay = function() return 1 end
_G.CancelDelayedAction = function() end
_G.Coop = nil
local T = 900.0
os.clock = function() return T end
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end

-- a world with no lord yet: the attach runs, then objs() stops (no lord), which is all this test needs
local finds = 0
local function engine() return { IsValid = function() return true end, playerRef = nil, gameSpeed = 1.0 } end
_G.FindFirstOf = function(name) if name == "RTSMultiEngineCPP" then finds = finds + 1; return engine() end; return { IsValid = function() return true end } end
dofile(scripts .. "coop.lua")
local C = _G.Coop
C.start("idle", "me", {})
local S = C.s
local function tick() T = T + 0.1; S.busy = false; C.tick() end
local function notes() S.m82coOf = { [801] = 0, [802] = 1 }; S.m82disCo = { [0] = T }; S.m82sel = { 801 } end

-- 1: the first world
notes(); S.eng = nil; local w0 = S.worlds or 0; tick()
check(S.worlds == w0 + 1 and finds >= 1, "a world was attached by the tick (worlds " .. tostring(w0) .. " -> " .. tostring(S.worlds) .. ")")
check(S.m82coOf == nil and S.m82disCo == nil and S.m82sel == nil, "a fresh world: the three notes are cleared")
-- 2: the rule with a stale note, and without: the fault this guards against
local recs = {}
local lord = { IsValid = function() return true end, GetMercenaryCompany = function(self, id) return recs[id] == true end }
S.p1 = lord
S.m82coOf = { [801] = 0 }; S.m82disCo = { [0] = T }
check(C.m82fn.byDis(S, 801, T + 1) == true, "before: a note and a press of the world before read squad 801's loss as a dismissal")
S.eng = nil; local l0 = S.loads; tick(); S.p1 = lord
check(S.loads == l0 + 1 and C.m82fn.byDis(S, 801, T + 1) == false, "after the next fresh world: the same squad number is no dismissal")
-- 3: the same world attached again (C.setRole's mark): kept
notes(); S.eng = nil; S.reattach = true; l0 = S.loads; local w1 = S.worlds; tick()
check(S.worlds == w1 + 1 and S.loads == l0 and S.sameWorld == true, "the same world attached again: counted as an attach, not as a load")
check(S.m82coOf ~= nil and S.m82coOf[802] == 1 and S.m82disCo ~= nil and S.m82sel ~= nil and S.m82sel[1] == 801, "the same world: the notes are kept")
-- 4: and a fresh one after it clears again
S.eng = nil; tick()
check(S.sameWorld == false and S.m82coOf == nil and S.m82disCo == nil and S.m82sel == nil, "a fresh world after it: cleared")

print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error("t_wclr82w failed") end
