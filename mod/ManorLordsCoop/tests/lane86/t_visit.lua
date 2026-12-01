-- Desk test of lane 86's visit module (coop_x_visit.lua): the line format, the host's relay, looks, leave, silence,
-- history lines, the switch, and the traffic of 8 walkers. Runs WITHOUT the game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane86/t_visit.lua mod/ManorLordsCoop/Scripts/coop_x_visit.lua
-- It loads the real module once per copy (a host and up to 7 friends, each with its own stand-in Coop and a stand-in
-- game: a walker is a table, a body is a table with an address) and passes the lines between them as the link does
-- ("<seq> <time> <line>", the sender's clock, split into words).
local FILE = ARG1 or "mod/ManorLordsCoop/Scripts/coop_x_visit.lua"
local pass, fail = 0, 0
local function check(c, what) if c then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local function words(line) local w = {}; for x in line:gmatch("%S+") do w[#w + 1] = x end; return w end

_G.FName = function(s) return { name = s } end
_G.FindAllOf = function() return {} end
_G.StaticFindObject = function() return nil end

local T = 1000.0            -- the wall clock of the test
local copies = {}
local nextAddr = 0x1000

local function makeCopy(name, role, skew, peers, wanted)
  local S = { name = name, role = role, on = true, p1 = { live = true }, peers = peers or {}, heard = {}, stats = {}, eng = {} }
  local mod
  local C = { s = S, register = function(n, m) mod = m; return m end }
  local out = {}
  local seq = 0
  C.api = {
    valid = function(o) return type(o) == "table" and o.dead ~= true end,
    un = function(o) return o end,
    now = function() return T + skew end,
    log = function(fmt, ...) out.log = out.log or {}; out.log[#out.log + 1] = string.format(fmt, ...) end,
    send = function(line) seq = seq + 1; out[#out + 1] = string.format("%d %.3f %s", seq, T + skew, line) end,
  }
  _G.Coop = C
  local V0 = { wanted = wanted ~= false, key = "B" }
  C.visit = V0
  local chunk = assert(loadfile(FILE))
  local res = chunk()
  local V = C.visit
  -- the stand-in game
  local g = { walking = false, x = 0, y = 0, z = 0, yaw = 0, v = 0, bodies = {}, looks = {}, keyDown = false }
  local walker = { live = true }
  V.game = {
    pc = function() return { WasInputKeyJustPressed = function() local k = g.keyDown; g.keyDown = false; return k end } end,
    walker = function() if g.walking then return walker end end,
    sample = function() return g.x, g.y, g.z, g.yaw, g.v end,
    mainUI = function() return { visitModeOn = function() g.walking = true end } end,
    busy = function() return g.busy end,
    hostBody = function() return 1 end,
    freeGround = function(_, _, x, y, z) return x, y, z, 0 end,
    applyLook = function(a, look) g.looks[#g.looks + 1] = look; a.look = look; return true end,
    spawnBody = function(_, who, look, x, y, z, label) nextAddr = nextAddr + 16; local b = { live = true, who = who, look = look, x = x, y = y, z = z, label = label, addr = nextAddr }; g.bodies[nextAddr] = b; return nextAddr end,
    actors = function() local t = {}; for ad, b in pairs(g.bodies) do if not b.dead then t[ad] = b end end; return t end,
    destroy = function(a) a.dead = true; g.bodies[a.addr] = nil end,
    camera = function() return nil end,
    steer = function(a, x, y, z) a.x, a.y, a.z = x, y, z; return nil, 0 end,
    label = function() end,
    dilation = function() return 1.0 end,
    holdPace = function() end,
  }
  walker.InpActEvt_unposses_K2Node_InputActionEvent_2 = function() g.walking = false end
  local cp = { name = name, S = S, C = C, V = V, mod = mod, out = out, g = g, res = res, read = 0 }
  copies[name] = cp
  return cp
end

local function tick(cp) _G.Coop = cp.C; if cp.mod and cp.mod.tick then cp.mod.tick(cp.S, os.clock()) end end
-- every line a copy sent since the last call goes to its readers (friend lines to the host, host lines to friends)
local function deliver()
  for _, src in pairs(copies) do
    for i = src.read + 1, #src.out do
      local line = src.out[i]; local w = words(line)
      for _, dst in pairs(copies) do
        if dst ~= src and dst.mod and ((src.S.role == "host") ~= (dst.S.role == "host")) then
          _G.Coop = dst.C
          local from = src.S.role == "host" and "host" or src.name
          if dst.S.role == "host" then dst.S.heard[from] = os.clock() end
          dst.mod.onMessage(dst.S, from, w[3], w, line)
        end
      end
    end
    src.read = #src.out
  end
end
local function run(secs, step)
  step = step or 0.05
  local n = math.floor(secs / step + 0.5)
  for _ = 1, n do
    T = T + step
    for _, cp in pairs(copies) do if cp.S.role == "host" then for _, p in ipairs(cp.S.peers) do if copies[p] and copies[p].mod then cp.S.heard[p] = os.clock() end end end end   -- every friend sends other lines too
    for _, cp in pairs(copies) do tick(cp) end; deliver()
  end
end
local function bodyOf(cp, who) for _, b in pairs(cp.g.bodies) do if b.who == who and not b.dead then return b end end end
local function nBodies(cp) local n = 0; for _, b in pairs(cp.g.bodies) do if not b.dead then n = n + 1 end end; return n end

print("== 1. the line format")
do
  local cp = makeCopy("x", "host", 0, {}); copies = {}
  local V = cp.V
  local e = { who = "friend3", look = 12, on = true, age = 0.042, x = 92600.4, y = -76300.6, z = 3450, yaw = -90, v = 115.2 }
  local s = V.encEntry(e)
  check(s == "friend3,12,42,92600,-76301,3450,270,115", "entry encoded: " .. s)
  local d = V.decEntry(s)
  check(d and d.who == "friend3" and d.look == 12 and d.on and math.abs(d.age - 0.042) < 1e-9 and d.x == 92600 and d.y == -76301 and d.yaw == 270 and d.v == 115, "entry decoded back")
  check(V.encEntry({ who = "host", look = 10, on = false }) == "host,10,-", "a player that does not walk: host,10,-")
  local off = V.decEntry("host,10,-"); check(off and off.on == false and off.look == 10, "not walking decoded")
  check(V.decEntry("friend1,3,1,2,3") == nil, "too few fields: refused")
  check(V.decEntry("fr iend,3,-") == nil and V.decEntry("friend1,x,-") == nil and V.decEntry("friend1,3,1,2,3,4,5,abc") == nil, "bad name, look or number: refused")
  local own = V.encOwn(true, 1.4, -2.6, 3, 365, 7.5)
  check(own == "VW 1 1 -3 3 5 8", "own line encoded: " .. own)
  local o = V.decOwn(words("12 1000.000 " .. own)); check(o and o.on and o.x == 1 and o.y == -3 and o.yaw == 5 and o.v == 8, "own line decoded")
  check(V.decOwn(words("1 1.0 VW 0")).on == false, "VW 0 decoded")
  check(V.decOwn(words("1 1.0 VW 1 1 2")) == nil and V.decOwn(words("1 1.0 VW 7")) == nil, "a broken own line: refused")
  check(not own:find(",") and not s:find(" "), "an entry has no space (one word) and an own line no comma")
end

print("== 2. host relay: friend1 walks, friend2 and the host draw it; the host walks, both friends draw it")
copies = {}
local H = makeCopy("host", "host", 0, { "friend1", "friend2" })
local F1 = makeCopy("friend1", "friend", 0.37, {})      -- its clock 0.37 s ahead of the host's
local F2 = makeCopy("friend2", "friend", -0.21, {})
F1.g.keyDown = true
run(0.1)
check(F1.g.walking, "friend1's key entered visit mode")
F1.g.x, F1.g.y, F1.g.z, F1.g.v = 92300, -76900, 3400, 115
for i = 1, 30 do F1.g.x = F1.g.x + 11.5; run(0.1) end
local W = H.V.W.friend1
check(W and W.on and math.abs(W.x - F1.g.x) <= 12, "the host's table has friend1 walking at its place (by the sender)")
local b2 = bodyOf(F2, "friend1"); local bh = bodyOf(H, "friend1")
check(bh ~= nil and math.abs(bh.x - F1.g.x) < 60, string.format("the host draws friend1 (%.0f cm behind)", bh and F1.g.x - bh.x or -1))
check(b2 ~= nil and math.abs(b2.x - F1.g.x) < 60, string.format("friend2 draws friend1 through the host (%.0f cm behind)", b2 and F1.g.x - b2.x or -1))
check(bodyOf(F1, "friend1") == nil, "friend1 draws no body of its own walker")
check(b2 and b2.label == "friend 1", "the label without a Steam name: 'friend 1'")
-- every VW line from friend1 was relayed under friend1's slot; a VW line names nobody
local vw = 0; for _, l in ipairs(F1.out) do if l:find(" VW ") then vw = vw + 1 end end
check(vw >= 25 and vw <= 35, "friend1 sent about 10 VW lines a second while moving (" .. vw .. " in 3 s)")
H.g.keyDown = true; run(0.1)
H.g.x, H.g.y, H.g.z, H.g.v = 92600, -76300, 3400, 115
for i = 1, 20 do H.g.y = H.g.y + 11.5; run(0.1) end
local hb1, hb2 = bodyOf(F1, "host"), bodyOf(F2, "host")
check(hb1 and hb2 and math.abs(hb1.y - H.g.y) < 60 and math.abs(hb2.y - H.g.y) < 60, "both friends draw the host's walker")
check(hb1 and hb1.look == 10, "the host's body is the save's lord (the lady here): look 10")
check(H.g.looks[1] == nil, "the host's own walker is not re-skinned")
-- standing: 1 line a second
H.g.v = 0; F1.g.v = 0; local n0 = #F1.out; run(5.0)
local n1 = 0; for i = n0 + 1, #F1.out do if F1.out[i]:find(" VW 1 ") then n1 = n1 + 1 end end
check(n1 >= 4 and n1 <= 6, "standing: about 1 VW line a second (" .. n1 .. " in 5 s)")
check(bodyOf(F2, "friend1") ~= nil, "a standing walker's body stays")

print("== 3. looks")
check(F1.V.myLook and F1.V.myLook ~= 10 and F1.V.myLook ~= 0, "friend1 got a look from the host (" .. tostring(F1.V.myLook) .. ")")
check(F1.g.looks[#F1.g.looks] == F1.V.myLook, "friend1's own walker took that look")
check(F2.V.myLook and F2.V.myLook ~= F1.V.myLook, "friend2 got another look (" .. tostring(F2.V.myLook) .. ")")
check(b2 and b2.look == F1.V.myLook, "friend2 draws friend1 with friend1's look")
do
  local seen, dup = {}, false
  for i = 1, 7 do local l = H.V.lookFor("friend" .. i); if seen[l] then dup = true end; seen[l] = true end
  check(not dup, "7 friends: 7 different looks")
  local again = H.V.lookFor("friend3"); check(again == H.V.looks.friend3, "a friend's look is kept for its slot (asked again: the same)")
  local all = true; for l in pairs(seen) do if not (l >= 1 and l <= 4 or l >= 11 and l <= 14) then all = false end end
  check(all, "every friend's look is one of 2 bodies x 4 colours")
end

print("== 4. leave: the body goes on every copy within a second")
F1.g.keyDown = true; run(0.1)
check(not F1.g.walking, "friend1's key left visit mode")
run(0.4)
check(bodyOf(H, "friend1") == nil and bodyOf(F2, "friend1") == nil, "friend1's body is gone on the host and on friend2 within 0.5 s")
check(nBodies(F2) == 1 and bodyOf(F2, "host") ~= nil, "friend2 still draws the host only")
-- the game's own leave (Enter / Escape): the walker is gone without the key
H.g.walking = false; run(0.5)
check(nBodies(F1) == 0 and nBodies(F2) == 0, "the host left the game's way: its body gone on both friends")
check(not H.V.W.host.on, "the host's table says the host does not walk")

print("== 5. silence, history lines, a join")
F2.g.keyDown = true; run(0.1); F2.g.v = 115; F2.g.x = 1000; run(1.0)
check(bodyOf(F1, "friend2") ~= nil, "friend2 walks: friend1 draws it")
F2.mod = nil                                    -- friend2's copy goes silent (its lines stop)
run(10.5)
check(not H.V.W.friend2.on, "the host marks friend2 as not walking after 10 s of silence")
check(bodyOf(H, "friend2") == nil and bodyOf(F1, "friend2") == nil, "its body is removed on the host and on friend1")
-- a line from long ago (the replay after a join's MARK): moves nothing
do
  local w = words(string.format("900 %.3f VH friend5,3,0,5,5,5,0,100", T - 30.0))
  _G.Coop = F1.C; F1.mod.onMessage(F1.S, "host", "VH", w, "")
  run(0.2)
  check(bodyOf(F1, "friend5") == nil, "a VH line 30 s old (a join's replay) makes no body")
  check((F1.S.stats.visit_oldLine or 0) >= 1, "it is counted as an old line")
  F1.S.replay = { n = 0 }
  local w2 = words(string.format("901 %.3f VH friend6,3,0,5,5,5,0,100", T + 0.37))
  _G.Coop = F1.C; F1.mod.onMessage(F1.S, "host", "VH", w2, "")
  F1.S.replay = nil; run(0.2)
  check(bodyOf(F1, "friend6") == nil and (F1.S.stats.visit_replayLine or 0) == 1, "a line read again in a resync's replay (S.replay) makes no body, even with a fresh time")
end
-- a late joiner: a new friend sees a walker from the host's next full list
F2.mod = copies.friend2.mod
H.g.keyDown = true; run(0.1); H.g.v = 115; H.g.x = 5000; run(0.3)
local F3 = makeCopy("friend3", "friend", 0.05, {}); table.insert(H.S.peers, "friend3")
run(1.2)
check(bodyOf(F3, "host") ~= nil, "a copy that joins late draws the host's walker within 1.2 s")

print("== 6. the switch off: nothing registered, no line, no body")
do
  local saved = copies; copies = {}
  local X = makeCopy("host", "host", 0, { "friend1" }, false)
  check(X.mod == nil, "visit = off: the module registers nothing (no tick, no message handler)")
  check(type(X.res) == "string" and X.res:find("off"), "its load line says off: " .. tostring(X.res))
  copies = saved
end

print("== 7. 8 walkers: the host's traffic")
do
  copies = {}
  local peers = {}; for i = 1, 7 do peers[#peers + 1] = "friend" .. i end
  local HH = makeCopy("host", "host", 0, peers)
  local fr = {}
  for i = 1, 7 do fr[i] = makeCopy("friend" .. i, "friend", i * 0.01, {}) end
  for _, cp in pairs(copies) do cp.g.keyDown = true end
  run(0.2)
  for i, cp in ipairs(fr) do cp.g.v = 115; cp.g.x = i * 1000 end
  HH.g.v = 115
  local b0 = 0; for _, l in ipairs(HH.out) do b0 = b0 + #l + 1 end
  local l0 = #HH.out
  for _ = 1, 100 do for _, cp in pairs(copies) do cp.g.x = cp.g.x + 11.5 end; run(0.1) end
  local b1 = 0; for _, l in ipairs(HH.out) do b1 = b1 + #l + 1 end
  local lines = #HH.out - l0
  print(string.format("        host: %d lines, %.1f KB a second for 8 walkers (one combined line per 100 ms, a full list each second)", lines / 10, (b1 - b0) / 10 / 1024))
  check(lines / 10 <= 11.5, "the host sends at most about 11 lines a second with 8 walkers")
  check((b1 - b0) / 10 <= 5 * 1024, "the host sends under 5 KB a second with 8 walkers")
  local all = true
  for _, cp in pairs(copies) do if nBodies(cp) ~= 7 then all = false; print("        " .. cp.name .. " draws " .. nBodies(cp)) end end
  check(all, "every one of the 8 copies draws the 7 others")
end

print("== 7b. a screen open: the key does not enter")
do
  copies = {}
  local HH = makeCopy("host", "host", 0, {})
  HH.g.busy = "the settings screen is open"; HH.g.keyDown = true; run(0.2)
  check(not HH.g.walking and (HH.S.stats.visit_refused or 0) == 1, "with a screen open the key does not enter (counted as refused)")
  HH.g.busy = nil; HH.g.keyDown = true; run(0.2)
  check(HH.g.walking, "with the screen closed it enters")
end

print("== 8. nobody walking: the host's lines")
do
  copies = {}
  local HH = makeCopy("host", "host", 0, { "friend1" })
  local FF = makeCopy("friend1", "friend", 0.1, {})
  run(1.0); local n0 = #HH.out
  run(60.0)
  local n = #HH.out - n0
  check(n <= 7, "nobody walking: the host sends at most one line in 10 s (" .. n .. " in 60 s)")
  check(#FF.out == 0, "nobody walking: a friend sends nothing")
  check(FF.V.myLook ~= nil, "the friend still gets its look (" .. tostring(FF.V.myLook) .. ")")
end

print("== 9. coop.cfg read from the mod folder (visit, visit_key)")
do
  local src = assert(io.open(FILE, "rb")):read("*a")
  local base = (os.getenv("TEMP") or os.getenv("TMP") or "."):gsub("\\", "/") .. "/lane86_cfg_" .. tostring(os.time())
  local function try(cfgText)
    os.execute('mkdir "' .. (base .. "/Scripts"):gsub("/", "\\") .. '" 2>nul')
    local f = assert(io.open(base .. "/Scripts/coop_x_visit.lua", "wb")); f:write(src); f:close()
    local c = assert(io.open(base .. "/coop.cfg", "wb")); c:write(cfgText); c:close()
    local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
      api = { valid = function() return true end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
    _G.Coop = C
    assert(loadfile(base .. "/Scripts/coop_x_visit.lua"))()
    return C.visit
  end
  local V1 = try("# nothing set\n")
  check(V1.wanted == true and V1.key == "B", "no lines: on, key B")
  local V2 = try("visit = off\n")
  check(V2.wanted == false, "visit = off: off")
  local V3 = try("visit_key = n\n")
  check(V3.wanted == true and V3.key == "N", "visit_key = n: key N (" .. tostring(V3.key) .. ")")
  local V4 = try("visit_key = F9\nvisit = OFF\n")
  check(V4.key == "B" and V4.wanted == false, "visit_key = F9 (not a letter): B; visit = OFF: off")
  local V5 = try("# visit = off\n#visit_key = K\n")
  check(V5.wanted == true and V5.key == "B", "lines with # are ignored")
  os.remove(base .. "/coop.cfg"); os.remove(base .. "/Scripts/coop_x_visit.lua")
  os.execute('rmdir "' .. (base .. "/Scripts"):gsub("/", "\\") .. '" 2>nul'); os.execute('rmdir "' .. base:gsub("/", "\\") .. '" 2>nul')
end

print("== 10. the screen guard by what is on screen (the lead's real-key fault, 2026-11-20)")
do
  -- stand-in widgets: a class name, own visibility, a parent panel or an outer, user widgets in the viewport or not
  local A0 = 0x5000
  local CLS = { ["/Script/UMG.UserWidget"] = { isClass = true, name = "UserWidget" }, ["/Script/UMG.WidgetSwitcher"] = { isClass = true, name = "WidgetSwitcher" } }
  local engine = { paused = false }
  CLS["/Script/Engine.Default__GameplayStatics"] = { IsGamePaused = function() return engine.paused end }
  local function W(cls, t)
    A0 = A0 + 8; t = t or {}; t.cls = cls; t.a = A0
    t.IsValid = function(self) return not self.dead end
    t.GetAddress = function(self) return self.a end
    t.GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end
    t.IsA = function(self, c) return c ~= nil and ((c.name == "UserWidget" and self.user == true) or (c.name == "WidgetSwitcher" and self.cls == "WidgetSwitcher")) end
    t.IsVisible = function(self) if self.boom then error("touched") end; return self.vis ~= false end
    t.IsInViewport = function(self) return self.inVp == true end
    t.GetParent = function(self) return self.parent end
    t.GetOuter = function(self) return self.outer end
    t.GetActiveWidget = function(self) return self.active end
    t.GetVisibility = function(self) return self.v or 4 end
    return t
  end
  local function tree(owner) return W("WidgetTree", { outer = owner }) end
  -- the HUD: MainUICPP in the viewport; its settings screen (closed) in a canvas
  local hud = W("MainUICPP_C", { user = true, inVp = true })
  local hudRoot = W("CanvasPanel", { outer = tree(hud) })
  local qHud = W("quickSettings_C", { user = true, vis = false, parent = hudRoot })
  -- the pause menu (closed: out of the viewport) holding the settings wrapper, its Border_0, its own settings screen
  local menu = W("mainMenu_widget_C", { user = true, inVp = false })
  local menuRoot = W("CanvasPanel", { outer = tree(menu) })
  local wrap = W("menu_settingsWrapper_C", { user = true, parent = menuRoot })
  local border = W("Border", { outer = tree(wrap) })
  local qMenu = W("quickSettings_C", { user = true, v = 4, parent = border })       -- vis 4: IsVisible true by itself
  -- a class's template: its tree's outer is a class, not a widget
  local qTpl = W("quickSettings_C", { user = true, outer = tree({ IsValid = function() return true end, IsA = function() return false end, GetClass = function() return { GetFName = function() return { ToString = function() return "WidgetBlueprintGeneratedClass" end } end } end }) })
  local list = { qHud, qMenu, qTpl }
  local saveFAO, saveSFO = _G.FindAllOf, _G.StaticFindObject
  _G.FindAllOf = function(n) if n == "quickSettings_C" then return list end; return {} end
  _G.StaticFindObject = function(p) return CLS[p] end
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  local G = C.visit.realGame
  local pauseMenu = false
  local S = { p1 = { IsValid = function() return true end, isPauseMenuVisible = function() return pauseMenu end } }
  local m = hud
  check(G.onScreen(qMenu) == false, "the pause menu's closed copy (vis 4, IsVisible true) is NOT on screen")
  check(G.busy(S, m) == nil, "after the pause menu closed: nothing refuses (the lead's case: B enters)")
  qHud.vis = true
  check(G.onScreen(qHud) == true and G.busy(S, m) == "the settings screen is open", "the HUD's settings screen open: refused")
  qHud.vis = false
  menu.inVp = true; pauseMenu = true
  check(G.onScreen(qMenu) == true, "the pause menu open with its settings: that copy is on screen")
  check(G.busy(S, m) == "the pause menu is open", "the pause menu open: refused as the pause menu")
  pauseMenu = false
  check(G.busy(S, m) == "the settings screen is open", "its settings on screen without the menu's flag: still refused")
  wrap.vis = false
  check(G.onScreen(qMenu) == false, "a hidden widget on the way: not on screen")
  wrap.vis = nil; menu.inVp = false
  local sw = W("WidgetSwitcher", { parent = menuRoot }); local other = W("Overlay", { parent = sw })
  wrap.parent = sw; sw.active = other; menu.inVp = true
  check(G.onScreen(qMenu) == false, "a switcher showing another branch: not on screen")
  sw.active = wrap
  check(G.onScreen(qMenu) == true, "the switcher showing this branch: on screen")
  wrap.parent = menuRoot; menu.inVp = false
  check(G.onScreen(qTpl) == false, "a class's template copy: not on screen (its tree's outer is a class)")
  border.outer = { IsValid = function() return false end, boom = true }          -- a null handle from GetOuter
  check(G.onScreen(qMenu) == false, "a null handle on the way: false, nothing called on it")
  border.outer = tree(wrap)
  qMenu.parent = { IsValid = function() return false end }                        -- a null handle from GetParent: on to the outer
  qMenu.outer = tree(wrap)
  check(G.onScreen(qMenu) == false, "a null parent: on to the tree's owner (out of the viewport: false)")
  menu.inVp = true; wrap.inVp = true
  check(G.onScreen(qMenu) == true, "a null parent, the owner in the viewport: on screen")
  wrap.inVp = false; qMenu.parent = border
  engine.paused = true
  check(G.busy(S, m) == "a full screen is open", "the engine paused by a full screen: refused")
  engine.paused = false; menu.inVp = false
  hud.v = 1
  check(G.busy(S, m) ~= nil and G.busy(S, m):find("normal state") ~= nil, "the interface collapsed: refused")
  hud.v = nil
  CLS["/Script/UMG.UserWidget"] = nil
  check(G.onScreen(qMenu) == nil, "the UMG class not found: onScreen cannot decide (nil)")
  check(G.busy(S, m) == "the settings screen is open", "and busy falls back to the widget's own flag")
  _G.FindAllOf, _G.StaticFindObject = saveFAO, saveSFO
end

print("== 11. our row in the game's Controls screen (step 8): the game's composition, after the last game row")
do
  local A0 = 0x9000
  local function obj(cls, t) A0 = A0 + 8; t = t or {}; t.cls = cls; t.a = A0
    t.IsValid = function(self) return not self.dead end
    t.GetAddress = function(self) return self.a end
    t.GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end
    t.GetFName = function(self) return { ToString = function() return self.name or self.cls end } end
    t.IsA = function(self, c) return c ~= nil and c.name == "UserWidget" and self.user == true end
    t.GetOuter = function(self) return self.outer end
    return t
  end
  local function text(s) return { ToString = function() return s end } end
  local function slot(v) return { Padding = v.P, Size = v.Z, HorizontalAlignment = v.H, VerticalAlignment = v.V,
    SetPadding = function(self, p) self.Padding = p end, SetSize = function(self, z) self.Size = z end,
    SetHorizontalAlignment = function(self, h) self.HorizontalAlignment = h end, SetVerticalAlignment = function(self, x) self.VerticalAlignment = x end } end
  local function named() local s = obj("NamedSlot"); s.SetContent = function(self, w) self.content = w end; s.GetContent = function(self) return self.content end; return s end
  local function list(nRows, failAdd)
    local L = obj("VerticalBox", { name = "bindings_vb", kids = {} })
    L.GetChildrenCount = function(self) return #self.kids end
    L.GetChildAt = function(self, i) return self.kids[i + 1] end
    L.AddChild = function(self, w) if failAdd then error("refused") end; self.kids[#self.kids + 1] = w; w.Slot = slot({ P = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, Z = { Value = 1, SizeRule = 0 }, H = 0, V = 0 }); return w.Slot end
    L.RemoveChild = function(self, w) for i, k in ipairs(self.kids) do if k == w then table.remove(self.kids, i); w.Slot = nil; return true end end; return false end
    for i = 1, nRows do
      local r = obj("InputRow_C", { Label = text("settings_" .. i), Index = 0, user = true })
      r.Slot = slot({ P = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, Z = { Value = 1, SizeRule = 0 }, H = 0, V = 0 })
      L.kids[#L.kids + 1] = r
    end
    local img = obj("Image", { name = "Image_13" }); img.Slot = slot({ P = { Left = 4, Top = 4, Right = 4, Bottom = 4 }, Z = { Value = 1, SizeRule = 0 }, H = 0, V = 0 })
    L.kids[#L.kids + 1] = img
    return L, img
  end
  local CLS = { ["/Script/UMG.UserWidget"] = { name = "UserWidget" } }
  local made = {}
  CLS["/Game/UI/Settings/InputRow.InputRow_C"] = { name = "row" }
  CLS["/Game/UI/StyledAutoSettings/Input/StyledActionMapping.StyledActionMapping_C"] = { name = "map" }
  CLS["/Script/UMG.Default__WidgetBlueprintLibrary"] = { IsValid = function() return true end, Create = function(_, q, cls, pc)
    local w
    if cls.name == "row" then
      w = obj("InputRow_C", { Index = 7, user = true, Content1 = named(), Content2_1 = named() })
      w.AlternatingRowBorder = { SetVisibility = function(self, v) self.vis = v end }
    else w = obj("StyledActionMapping_C", { user = true }) end
    made[#made + 1] = w; return w end }
  CLS["/Script/Engine.Default__KismetTextLibrary"] = { IsValid = function() return true end, Conv_StringToText = function(_, s) return text(s) end }
  CLS["/Script/Engine.Default__GameplayStatics"] = { IsValid = function() return true end, GetPlayerController = function() return { IsValid = function() return true end } end }
  local hud = obj("MainUICPP_C", { user = true })
  local L1, img = list(31)
  local q1 = obj("quickSettings_C", { user = true, bindings_vb = L1, outer = obj("WidgetTree", { outer = hud }) })
  local tplClass = { IsValid = function() return true end, IsA = function() return false end, GetClass = function() return { GetFName = function() return { ToString = function() return "WidgetBlueprintGeneratedClass" end } end } end }
  local L2 = list(31)
  local q2 = obj("quickSettings_C", { user = true, bindings_vb = L2, outer = obj("WidgetTree", { outer = tplClass }) })
  local L3 = list(4, true)
  local q3 = obj("quickSettings_C", { user = true, bindings_vb = L3, outer = obj("WidgetTree", { outer = hud }) })
  local saveFAO, saveSFO = _G.FindAllOf, _G.StaticFindObject
  _G.FindAllOf = function(n) if n == "quickSettings_C" then return { q1, q2, q3 } end; return {} end
  _G.StaticFindObject = function(p) return CLS[p] end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local logs = {}
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  local G = C.visit.realGame
  local S = { p1 = { IsValid = function() return true end } }
  G.rows(S)
  local r, at = G.ourRow(L1)
  check(#L1.kids == 33 and at == 31, "our row after the 31 game rows (" .. tostring(at) .. "), 33 children (" .. #L1.kids .. ")")
  check(L1.kids[33] == img and img.Slot and img.Slot.Padding.Left == 4 and img.Slot.Padding.Bottom == 4, "the divider back last, its padding 4 kept")
  check(r and r.Label:ToString() == "Walk (co-op visit mode)" and r.Index == 0, "the row's label set, Index 0 like the game's rows")
  check(r and r.AlternatingRowBorder.vis == 2, "stripe hidden at an odd place like the game's rows (" .. tostring(r and r.AlternatingRowBorder.vis) .. ")")
  local m1, m2 = r and r.Content1.content, r and r.Content2_1.content
  check(m1 and m1.ActionName.name == "CoopVisit" and m1.MappingGroup == 0, "Content1: the game's key widget for CoopVisit, mapping group 0")
  check(m2 and m2.ActionName.name == "CoopVisit" and m2.MappingGroup == 1, "Content2_1: the same for mapping group 1")
  check(m1 and m1.KeyGroup == nil and m1.IconTags == nil and m1.ActionLabel == nil, "nothing else written on the key widgets (no tag container, no label)")
  check(#L2.kids == 32, "a class's template screen is left alone")
  local n1 = #made
  G.rows(S); G.rows(S)
  check(#L1.kids == 33 and #made == n1 + 1, "later passes add nothing to a list with our row (only the refusing list's second try made one)")
  local tries = 0; for _, l in ipairs(logs) do if l:find("error", 1, true) or l:find("not added", 1, true) then tries = tries + 1 end end
  check(#L3.kids == 5 and tries == 2, "a list that refuses the row: 2 tries, then left alone (" .. tries .. " logged)")
  check(C.visit.rowFails[L1.a] == nil and C.visit.rowsAdded == 1, "a row added is not counted as a refusal (added " .. tostring(C.visit.rowsAdded) .. ")")
  -- a new world (a join or a load): new screens, and a new list may come at an address used before
  C.visit.worldFn(C.s)
  local L4 = list(31); L4.a = L1.a
  q1.bindings_vb = L4
  G.rows(S)
  check(#L4.kids == 33 and G.ourRow(L4) ~= nil, "a new world, a new list at the same address: our row added again")
  _G.FindAllOf, _G.StaticFindObject = saveFAO, saveSFO
end

print("== 13. the walk keys read back from the game's key system (step 8: both columns, None, no answer)")
do
  local IS = { IsValid = function() return true end, ActionMappings = {}, adds = 0 }
  IS.AddActionMapping = function(self, m, rebuild) self.adds = self.adds + 1; self.rebuild = rebuild; self.ActionMappings[#self.ActionMappings + 1] = { ActionName = { ToString = function() return m.ActionName.name end } } end
  local answers = { [0] = "B", [1] = "None" }
  local noAnswer = false
  local IMM = { IsValid = function() return true end, GetPlayerActionMappingStatic = function(_, pc, action, grp)
    if noAnswer then error("no answer") end
    return { Key = { KeyName = { ToString = function() return answers[grp] end } } } end }
  local saveSFO = _G.StaticFindObject
  _G.StaticFindObject = function(p) if p == "/Script/Engine.Default__InputSettings" then return IS elseif p == "/Script/AutoSettingsInput.Default__InputMappingManager" then return IMM end; return nil end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  local V = C.visit
  local down = nil
  local pc = { WasInputKeyJustPressed = function(_, k) return k.KeyName.name == down end }
  V.game = { pc = function() return pc end }
  local function press(k) down = k; V.akT = nil; local r = V.keyFn(C.s); down = nil; return r end
  local function keys() local t = {}; for _, k in ipairs(V.keyNames or {}) do t[#t + 1] = k.name end; return table.concat(t, "+") end
  check(press("B") == true and keys() == "B", "first key B (coop.cfg's default, answered by the key system): B walks (" .. keys() .. ")")
  check(IS.adds == 1 and IS.rebuild == false, "our action added once, WITHOUT the key-map rebuild")
  noAnswer = true
  check(press("B") == true and keys() == "B", "no answer from the key system: the key stays")
  noAnswer = false; answers = { [0] = "K", [1] = "J" }
  check(press("J") == true and press("K") == true and press("B") == false and keys() == "K+J", "rebound K and a second key J: both walk, B no longer (" .. keys() .. ")")
  answers = { [0] = "None", [1] = "None" }
  check(press("K") == false and press("B") == false and keys() == "", "both keys taken away in the game's screen: no key walks")
  answers = { [0] = "N", [1] = "None" }
  check(press("N") == true and IS.adds == 1, "a new key N: walks; the action is still added only once")
  -- the action add fails (the advisor's case): the plugin answers None for an action it does not know
  local C2 = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C2
  C2.visit = { wanted = true, key = "B" }
  local IS2 = { IsValid = function() return true end, ActionMappings = {}, adds = 0 }
  IS2.AddActionMapping = function(self) self.adds = self.adds + 1; error("refused") end
  answers = { [0] = "None", [1] = "None" }
  _G.StaticFindObject = function(p) if p == "/Script/Engine.Default__InputSettings" then return IS2 elseif p == "/Script/AutoSettingsInput.Default__InputMappingManager" then return IMM end; return nil end
  assert(loadfile(FILE))()
  local V2 = C2.visit
  V2.game = { pc = function() return pc end }
  local function press2(k) down = k; V2.akT = nil; local r = V2.keyFn(C2.s); down = nil; return r end
  check(press2("B") == true, "the action add failed and the plugin answers None: the coop.cfg key B still walks")
  for _ = 1, 8 do press2("X") end
  check(IS2.adds == 5, "the add is tried again, 5 times at most (" .. IS2.adds .. ")")
  check(V2.status():find("(coop.cfg)", 1, true) ~= nil, "the status says the key is coop.cfg's")
  answers = { [0] = "M", [1] = "None" }
  check(press2("M") == true and press2("B") == false, "a saved choice the plugin still answers (M) wins even without the action")
  _G.StaticFindObject = saveSFO
end

print("== 15. modifier chords from the profile file (the plugin's prompt captures Ctrl+K; UE4SS cannot read the flags)")
do
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  local saveSFO = _G.StaticFindObject
  local IS = { IsValid = function() return true end, ActionMappings = {}, AddActionMapping = function(self, m) self.ActionMappings[#self.ActionMappings + 1] = { ActionName = { ToString = function() return m.ActionName.name end } } end }
  local answers = { [0] = "K", [1] = "J" }
  local IMM = { IsValid = function() return true end, GetPlayerActionMappingStatic = function(_, pc, action, grp) return { Key = { KeyName = { ToString = function() return answers[grp] end } } } end }
  _G.StaticFindObject = function(p) if p == "/Script/Engine.Default__InputSettings" then return IS elseif p == "/Script/AutoSettingsInput.Default__InputMappingManager" then return IMM end; return nil end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  assert(loadfile(FILE))()
  local V = C.visit
  -- the exact lines the plugin wrote in the game (s8d, s8g)
  local A = '[/Script/AutoSettingsInput.InputMappingManager]\r\nPlayerInputOverrides=(PlayerId="0",BasePresetTag=(TagName=""),bNullBasePreset=False,MappingOverrides=(MappingGroups=((ActionMappings=((ActionName="CoopVisit",bCtrl=True,Key=K),(ActionName="Army",bCtrl=True,Key=V))),(ActionMappings=((ActionName="CoopVisit",Key=J))))),PlayerKeyGroup=(TagName=""))\r\n'
  local o = V.parseOverrides(A)
  check(o[0] and o[0].key == "K" and o[0].ctrl and not o[0].shift and not o[0].alt and not o[0].cmd, "group 0: CoopVisit K with Ctrl only (Army's Ctrl+V is not ours)")
  check(o[1] and o[1].key == "J" and not o[1].ctrl, "group 1: J without modifiers")
  local B = 'PlayerInputOverrides=(PlayerId="0",BasePresetTag=(TagName=""),bNullBasePreset=False,MappingOverrides=(MappingGroups=),PlayerKeyGroup=(TagName=""))\n'
  check(next(V.parseOverrides(B)) == nil, "no overrides: nothing")
  local Cx = 'PlayerInputOverrides=(PlayerId="1",MappingOverrides=(MappingGroups=((ActionMappings=((ActionName="CoopVisit",bShift=True,Key=Q))))))\n' ..
    'PlayerInputOverrides=(PlayerId="0",MappingOverrides=(MappingGroups=((ActionMappings=((ActionName="Army",Key=O))),(ActionMappings=((ActionName="CoopVisit",bShift=True,bAlt=True,Key=L))))))\n'
  local o2 = V.parseOverrides(Cx)
  check(o2[0] == nil and o2[1] and o2[1].key == "L" and o2[1].shift and o2[1].alt and not o2[1].ctrl, "only the local player's line (PlayerId 0); group 1 Shift+Alt+L; group 0 none of ours")
  check(next(V.parseOverrides(nil)) == nil and next(V.parseOverrides("garbage((")) == nil, "no file or a broken line: nothing")
  -- the poll: Ctrl+K needs Ctrl (either side); J needs nothing and fires with Ctrl held too
  local down, held = nil, {}
  local pc = { WasInputKeyJustPressed = function(_, k) return k.KeyName.name == down end, IsInputKeyDown = function(_, k) return held[k.KeyName.name] == true end }
  V.game = { pc = function() return pc end, profileText = function() return A end }
  local function press(k, h) down = k; held = h or {}; V.akT = nil; local r = V.keyFn(C.s); down = nil; held = {}; return r end
  check(press("K") == false, "Ctrl+K bound: K alone does not walk")
  check(press("K", { LeftControl = true }) == true and press("K", { RightControl = true }) == true, "K with the left or the right Ctrl walks")
  check(press("J") == true and press("J", { LeftControl = true }) == true, "J (no modifier) walks, also with Ctrl held (as the engine's own actions)")
  check(V.keyFrom == "Ctrl+K, J", "the key setting read as \"Ctrl+K, J\" (" .. tostring(V.keyFrom) .. ")")
  V.game.profileText = function() return nil end
  check(press("K") == false, "(round 8) the file is not read again on the clock: Ctrl+K stays known, K alone does not walk")
  V.ovNeed = true; V.ovWhy = "a settings screen closed"           -- (a settings screen left the screen: the screen watch sets this)
  check(press("K") == true, "after a settings screen closed the file is read: not readable, no modifiers known, K walks")
  answers = { [0] = "M", [1] = "J" }
  V.game.profileText = function() return A end
  check(press("M") == true, "the file names K for group 0 but the plugin says M: the file's Ctrl is not taken for M")
  _G.StaticFindObject = saveSFO
end

print("== 14. a half-built row comes out again; the title screen's (idle) step adds the row")
do
  local A0 = 0xA000
  local function obj(cls, t) A0 = A0 + 8; t = t or {}; t.cls = cls; t.a = A0
    t.IsValid = function(self) return not self.dead end
    t.GetAddress = function(self) return self.a end
    t.GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end
    t.GetFName = function(self) return { ToString = function() return self.name or self.cls end } end
    t.IsA = function(self, c) return c ~= nil and c.name == "UserWidget" and self.user == true end
    t.GetOuter = function(self) return self.outer end
    return t
  end
  local function text(s) return { ToString = function() return s end } end
  local function slot() return { Padding = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, Size = { Value = 1, SizeRule = 0 }, HorizontalAlignment = 0, VerticalAlignment = 0,
    SetPadding = function() end, SetSize = function() end, SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end } end
  local refuseSlot = false
  local function named(refuse) local s = obj("NamedSlot"); s.SetContent = function(self, w) if refuse and refuseSlot then return end; self.content = w end; s.GetContent = function(self) return self.content end; return s end
  local function list(nRows)
    local L = obj("VerticalBox", { name = "bindings_vb", kids = {} })
    L.GetChildrenCount = function(self) return #self.kids end
    L.GetChildAt = function(self, i) return self.kids[i + 1] end
    L.AddChild = function(self, w) self.kids[#self.kids + 1] = w; w.Slot = slot(); return w.Slot end
    L.RemoveChild = function(self, w) for i, k in ipairs(self.kids) do if k == w then table.remove(self.kids, i); return true end end; return false end
    for i = 1, nRows do local r = obj("InputRow_C", { Label = text("settings_" .. i), Index = 0, user = true }); r.Slot = slot(); r.GetVisibility = function() return 0 end; L.kids[#L.kids + 1] = r end
    local img = obj("Image", { name = "Image_13" }); img.Slot = slot(); L.kids[#L.kids + 1] = img
    return L
  end
  local CLS = { ["/Script/UMG.UserWidget"] = { name = "UserWidget" } }
  CLS["/Game/UI/Settings/InputRow.InputRow_C"] = { name = "row" }
  CLS["/Game/UI/StyledAutoSettings/Input/StyledActionMapping.StyledActionMapping_C"] = { name = "map" }
  CLS["/Script/UMG.Default__WidgetBlueprintLibrary"] = { IsValid = function() return true end, Create = function(_, q, cls, pc)
    if cls.name == "row" then local w = obj("InputRow_C", { Index = 7, user = true, Content1 = named(false), Content2_1 = named(true) }); w.AlternatingRowBorder = { SetVisibility = function() end }; w.SetVisibility = function() end; return w end
    return obj("StyledActionMapping_C", { user = true }) end }
  CLS["/Script/Engine.Default__KismetTextLibrary"] = { IsValid = function() return true end, Conv_StringToText = function(_, s) return text(s) end }
  local gi = obj("MLGameInstance")
  local pcAsked = {}
  CLS["/Script/Engine.Default__GameplayStatics"] = { IsValid = function() return true end, GetPlayerController = function(_, ctx) pcAsked[#pcAsked + 1] = ctx; if ctx == gi then return { IsValid = function() return true end } end; return nil end }
  CLS["/Script/Engine.Default__InputSettings"] = { IsValid = function() return true end, ActionMappings = {}, AddActionMapping = function(self, m) self.ActionMappings[#self.ActionMappings + 1] = { ActionName = { ToString = function() return m.ActionName.name end } } end }
  local menu = obj("mainMenu_widget_C", { user = true })
  local L1 = list(31)
  local q1 = obj("quickSettings_C", { user = true, bindings_vb = L1, outer = obj("WidgetTree", { outer = menu }) })
  local saveFAO, saveSFO = _G.FindAllOf, _G.StaticFindObject
  local saveFFO = _G.FindFirstOf
  _G.FindAllOf = function(n) if n == "quickSettings_C" then return { q1 } end; return {} end
  _G.FindFirstOf = function(n) if n == "MLGameInstance" then return gi end; return nil end
  _G.StaticFindObject = function(p) return CLS[p] end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local reg
  local C = { s = { name = "host", role = "idle", on = false, stats = {} }, register = function(n, m) reg = m; return m end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  refuseSlot = true
  check(reg and type(reg.idle) == "function", "the module has an idle step (title screen, solo game)")
  reg.idle(C.s, 0)
  check(#L1.kids == 32 and not C.visit.realGame.ourRow(L1), "a row whose second key widget did not go in is taken out again")
  check((C.visit.rowFails[L1.a] or 0) == 1, "and counted as a refusal")
  refuseSlot = false
  C.visit.rowT = nil
  reg.idle(C.s, 0)
  check(#L1.kids == 33 and C.visit.realGame.ourRow(L1) ~= nil, "the next idle pass adds it (title screen: no lord pawn, the game instance's player)")
  check(pcAsked[#pcAsked] == gi, "the player controller was asked through the game instance")
  check(#CLS["/Script/Engine.Default__InputSettings"].ActionMappings == 1, "the idle step added our action (the row's key widgets show its key)")
  _G.FindAllOf, _G.StaticFindObject, _G.FindFirstOf = saveFAO, saveSFO, saveFFO
end

print("== 12. the start nudged out of a building or a tight fence (the lead's real-input check 1)")
do
  -- boxes the camera's trace type (1) sees; the ground (type 0) is everywhere at height 0
  local boxes = {}
  local function segHits(x0, y0, x1, y1, b)
    local t0, t1 = 0, 1; local dx, dy = x1 - x0, y1 - y0
    for _, e in ipairs({ { -dx, x0 - b[1] }, { dx, b[2] - x0 }, { -dy, y0 - b[3] }, { dy, b[4] - y0 } }) do
      local p, q = e[1], e[2]
      if p == 0 then if q < 0 then return false end
      else local t = q / p; if p < 0 then if t > t1 then return false elseif t > t0 then t0 = t end else if t < t0 then return false elseif t < t1 then t1 = t end end end
    end
    return true
  end
  local traces = 0
  local KSLfake = { IsValid = function() return true end, LineTraceSingle = function(_, ctx, s, e, ch, _, ignore, _, hit)
    traces = traces + 1
    if ch == 0 then hit.ImpactPoint = { Z = 0 }; return true end
    for _, b in ipairs(boxes) do if segHits(s.X, s.Y, e.X, e.Y, b) then return true end end
    return false end }
  local saveSFO = _G.StaticFindObject
  _G.StaticFindObject = function(p) if p == "/Script/Engine.Default__KismetSystemLibrary" then return KSLfake end; return nil end
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  local G = C.visit.realGame
  local ctx = {}
  local x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {})
  check(moved == 0 and x == 0 and y == 0, "open ground: the walker stays right under the camera")
  boxes = { { 140, 1000, -1000, 1000 } }                       -- one wall 1.4 m away on one side
  x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {})
  check(moved == 0, "one wall 1.4 m away: not cramped, stays (" .. tostring(moved) .. ")")
  boxes = { { -500, 500, -500, 500 } }                          -- a 10 m building around the place
  traces = 0
  x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {}, 0)
  local outside = math.abs(x) > 500 or math.abs(y) > 500
  check(moved > 0 and outside and not G.viewBlocked(ctx, x, y, z, 0, {}) and G.blockedDirs(ctx, x, y, z, 150, {}) == 0, string.format("inside a 10 m building: moved %d cm to %.0f,%.0f, outside it, the view clear", moved, x, y))
  check(moved <= 1000 and traces < 500, "found within 10 m, " .. traces .. " traces")
  -- the lead's pen: a fence 2.5 m around the place (thin), the camera 3 m behind looking along yaw 22: the line to it
  -- crosses the fence although nothing is within 1.5 m
  boxes = { { -255, -245, -255, 255 }, { 245, 255, -255, 255 }, { -255, 255, -255, -245 }, { -255, 255, 245, 255 } }
  check(G.blockedDirs(ctx, 0, 0, 0, 150, {}) == 0 and G.viewBlocked(ctx, 0, 0, 0, 22, {}), "inside the pen: nothing within 1.5 m, but the head-to-camera line meets the fence")
  x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {}, 22)
  check(moved > 0 and not G.viewBlocked(ctx, x, y, z, 22, {}) and G.blockedDirs(ctx, x, y, z, 150, {}) == 0, string.format("inside the pen: moved %d cm to %.0f,%.0f, the view clear", moved, x, y))
  C.visit.cfg.nudge = false
  x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {})
  check(moved == 0 and x == 0, "switched off (cfg.nudge = false): stays")
  C.visit.cfg.nudge = true
  boxes = { { -3000, 3000, -3000, 3000 } }                      -- inside something larger than the search: stays
  x, y, z, moved = G.openGround(nil, ctx, 0, 0, 0, {})
  check(moved == 0 and x == 0, "nothing open within 10 m: the place under the camera stays")
  _G.StaticFindObject = saveSFO
end

print("== 16. (round 3) the key diagnostics: a release with no press seen, a press a text box takes (lines only)")
do
  local logs = {}
  local C = { s = { name = "friend1", role = "friend", on = true, stats = {}, p1 = { live = true } }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end,
            log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "K" }
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local saveFAO, saveClock = _G.FindAllOf, os.clock
  os.clock = function() return T end                            -- (the module's timers: os.clock)
  assert(loadfile(FILE))()
  local V = C.visit
  V.cfg.gameKeys = false
  V.cfg.releaseAsPress = false                                  -- (the round-3 diagnostic alone; round 5's taking: section 17)
  local down, up = nil, nil
  local pc = { WasInputKeyJustPressed = function(_, k) return k.KeyName.name == down end, WasInputKeyJustReleased = function(_, k) return k.KeyName.name == up end }
  V.game = { pc = function() return pc end }
  local function frame(d, u) down, up = d, u; local r = V.keyFn(C.s); down, up = nil, nil; return r end
  local function said(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return true end end; return false end
  check(frame("K") == true and frame(nil, "K") == false and not said("released with no press"), "a press, then its release: the press walks, no diagnostic line")
  T = T + 10
  check(frame(nil, "K") == false and said("key K released with no press of it seen") and C.s.stats.visit_releaseNoPress == 1,
    "a release with no press seen: one line and a count, nothing toggled (" .. tostring(logs[#logs]) .. ")")
  T = T + 10
  local n0 = #logs
  check(frame("K") == true and frame(nil, nil) == false and frame(nil, "K") == false and #logs == n0, "a press held over frames, then released: no line")
  T = T + 10
  frame("K"); T = T + 5; local n1 = #logs; frame(nil, "K")
  check(#logs == n1, "a press held 5 s, then released: no line (its press was seen)")
  T = T + 10
  frame("K"); frame(nil, "K"); local n2 = #logs; frame(nil, "K")
  check(#logs == n2, "a second release right after (a flush, then the real key up): no line (a press in the 2 s before)")
  V.cfg.keyDiag = false; T = T + 10
  local n3 = #logs; frame(nil, "K")
  check(#logs == n3, "switched off (cfg.keyDiag = false): no line")
  V.cfg.keyDiag = nil
  -- a press a text box takes, through the module's tick (a stand-in game: a walker-less friend)
  local box = { IsValid = function() return true end, HasKeyboardFocus = function() return true end,
                GetClass = function() return { GetFName = function() return { ToString = function() return "EditableTextBox" end } end } end,
                GetFName = function() return { ToString = function() return "SearchBox" end } end }
  _G.FindAllOf = function(cls) if cls == "EditableTextBox" then return { box } end; return {} end
  local walked = false
  V.game = { pc = function() return { WasInputKeyJustPressed = function(_, k) return k.KeyName.name == "K" end } end,
             walker = function() return nil end, dilation = function() return 1.0 end, onScreen = function() return false end,
             mainUI = function() walked = true; return nil end }
  V.cfg.row = false
  local n4 = #logs
  V.tickFn(C.s, os.clock())
  local hit = nil; for i = n4 + 1, #logs do if logs[i]:find("taken by a text box", 1, true) then hit = logs[i] end end
  check(hit ~= nil and hit:find("EditableTextBox SearchBox", 1, true) ~= nil and hit:find("on screen false", 1, true) ~= nil and not walked and C.s.stats.visit_keyInText == 1,
    "a press a text box takes: counted, a line names the box and says it is not on screen, nothing toggled (" .. tostring(hit) .. ")")
  _G.FindAllOf = saveFAO; os.clock = saveClock
end

print("== 17. (round 5) a release with no press seen is taken as the press (l86k: the game reported a release only)")
do
  local logs = {}
  local C = { s = { name = "friend1", role = "friend", on = true, stats = {}, p1 = { live = true } }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end,
            log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "K" }
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local saveFAO, saveClock = _G.FindAllOf, os.clock
  os.clock = function() return T end
  assert(loadfile(FILE))()
  local V = C.visit
  V.cfg.gameKeys = false
  local down, up, held = nil, nil, {}
  local pc = { WasInputKeyJustPressed = function(_, k) return k.KeyName.name == down end, WasInputKeyJustReleased = function(_, k) return k.KeyName.name == up end,
               IsInputKeyDown = function(_, k) return held[k.KeyName.name] == true end }
  local busyAsked = false
  V.game = { pc = function() return pc end, mainUI = function() return {} end, busy = function() busyAsked = true; return "the interface is not in its normal state (1)" end }
  local function frame(d, u) down, up = d, u; local r = V.keyFn(C.s); down, up = nil, nil; return r end
  local function last() return logs[#logs] or "" end
  T = T + 10
  check(frame(nil, "K") == true and last():find("taken as the press", 1, true) ~= nil and C.s.stats.visit_releaseTaken == 1 and C.s.stats.visit_releaseNoPress == 1,
    "a release with no press seen: taken as the press, a line and both counts (" .. last() .. ")")
  check(not busyAsked, "the key read asks no screen check (G.busy says 'not normal' while walking; V.enter makes its own): a leave is taken too")
  local n0 = #logs
  T = T + 0.5
  check(frame(nil, "K") == false and #logs == n0, "a second release 0.5 s after a taken one: no second toggle, no line")
  T = T + 10
  check(frame("K") == true and frame(nil, "K") == false and C.s.stats.visit_releaseTaken == 1, "a press, then its release: one toggle (the press), none for the release")
  T = T + 10
  frame("K"); T = T + 0.3; local n1 = #logs
  check(frame(nil, "K") == false and frame(nil, "K") == false and #logs == n1, "a press, its release, then an engine-made second release 0.3 s on: one toggle in all, no line")
  T = T + 10
  V.keyMods = { { ctrl = true } }
  check(frame(nil, "K") == false and last():find("modifier is not held", 1, true) ~= nil, "the binding's modifier not held at the release: nothing done (" .. last() .. ")")
  held.LeftControl = true; T = T + 10
  check(frame(nil, "K") == true, "the binding's modifier held at the release: taken")
  held.LeftControl = nil; V.keyMods = nil; T = T + 10
  V.cfg.releaseAsPress = false
  check(frame(nil, "K") == false and last():find("press): nothing done (", 1, true) ~= nil, "switched off (cfg.releaseAsPress = false): the old way, nothing done, the line stays (" .. last() .. ")")
  V.cfg.releaseAsPress = nil; T = T + 10
  V.cfg.keyDiag = false
  local n2 = #logs
  check(frame(nil, "K") == true and #logs == n2, "the diagnostic line off (cfg.keyDiag = false): still taken, no line")
  V.cfg.keyDiag = nil; T = T + 10
  -- the test switch: the next reported press hidden once; its release then taken as the press
  V.hideNextPress = true
  check(frame("K", "K") == true and last():find("taken as the press", 1, true) ~= nil and V.hideNextPress == nil, "hideNextPress: a press and its release in one frame: the press hidden once, the release taken (" .. last() .. ")")
  T = T + 10
  V.hideNextPress = true
  local hidden = frame("K")
  T = T + 0.1
  check(hidden == false and frame(nil, "K") == true and V.hideNextPress == nil, "hideNextPress: the press hidden in its frame, the release in the next taken")
  T = T + 10
  check(frame("K") == true, "hideNextPress is once only: the next press is the game's again")
  T = T + 0.1; frame(nil, "K")                                  -- (its release: the key is up again)
  T = T + 10
  -- through the module's tick: the text-box check holds for a taken release as for a press
  local box = { IsValid = function() return true end, HasKeyboardFocus = function() return true end,
                GetClass = function() return { GetFName = function() return { ToString = function() return "EditableTextBox" end } end } end,
                GetFName = function() return { ToString = function() return "NameBox" end } end }
  local boxes = { box }
  _G.FindAllOf = function(cls) if cls == "EditableTextBox" then return boxes end; return {} end
  local toggled = 0
  local saveToggle = V.toggle; V.toggle = function() toggled = toggled + 1; return "walking" end
  V.game = { pc = function() return { WasInputKeyJustPressed = function() return false end, WasInputKeyJustReleased = function(_, k) return k.KeyName.name == "K" end } end,
             walker = function() return nil end, dilation = function() return 1.0 end, onScreen = function() return false end,
             mainUI = function() return {} end, busy = function() return nil end }
  V.cfg.row = false
  V.tickFn(C.s, os.clock())
  check(toggled == 0 and C.s.stats.visit_keyInText == 1, "through the tick: a taken release while a text box has the keyboard focus toggles nothing (counted as the box's)")
  boxes = {}; T = T + 10
  V.tickFn(C.s, os.clock())
  check(toggled == 1, "through the tick: with no text box, the taken release toggles once")
  V.toggle = saveToggle
  _G.FindAllOf = saveFAO; os.clock = saveClock
end

print("== 18. (round 8) no profile read and no screen scan on the clock (lane 82's l82off: a 4.12 s frame in this step); no hook on the plugin")
do
  local logs = {}
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end,
            log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  local saveSFO, saveFAO, saveRH, saveClock = _G.StaticFindObject, _G.FindAllOf, _G.RegisterHook, os.clock
  os.clock = function() return T end
  local hooked = {}
  _G.RegisterHook = function(path, fn) hooked[path] = fn; return 1, 2 end
  local IS = { IsValid = function() return true end, ActionMappings = { { ActionName = { ToString = function() return "CoopVisit" end } } }, AddActionMapping = function() end }
  local ans = { [0] = { key = "K", mod = true }, [1] = { key = "None", mod = false } }
  local IMM = { IsValid = function() return true end, GetPlayerActionMappingStatic = function(_, pc, action, grp)
    local a = ans[grp]; return { Key = { KeyName = { ToString = function() return a.key end } }, bShift = a.mod, bCtrl = a.mod, bAlt = a.mod, bCmd = a.mod } end }
  local UW = { IsValid = function() return true end, name = "UserWidget" }
  local reg = {}                                                  -- the objects by path name (the engine's hash)
  _G.StaticFindObject = function(p)
    if p == "/Script/Engine.Default__InputSettings" then return IS elseif p == "/Script/AutoSettingsInput.Default__InputMappingManager" then return IMM
    elseif p == "/Script/UMG.UserWidget" then return UW end
    return reg[p]
  end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  assert(loadfile(FILE))()
  local V = C.visit
  local function said(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return l end end; return nil end
  local function ov(mods, key) return "PlayerInputOverrides=(PlayerId=\"0\",MappingOverrides=(MappingGroups=((ActionMappings=((ActionName=\"CoopVisit\"" .. mods .. ",Key=" .. key .. "))))))\n" end
  local file = ov(",bCtrl=True", "K")
  local reads = 0
  local pc = { WasInputKeyJustPressed = function() return false end, IsInputKeyDown = function() return false end }
  V.game = { pc = function() return pc end, profileText = function() reads = reads + 1; return file end }
  local function poll() V.akT = nil; V.keyFn(C.s) end
  poll()
  check(reads == 1 and V.keyFrom == "Ctrl+K" and C.s.stats.visit_profileReads == 1, "the first answer: the file read once (" .. tostring(V.keyFrom) .. ")")
  for _ = 1, 20 do T = T + 2.1; poll() end
  check(reads == 1 and C.s.stats.visit_profileReads == 1, "20 more polls with nothing changed: no read on the clock")
  check(next(hooked) == nil, "the module hooks no function of the plugin (RegisterHook never called)")
  -- (second form) a settings screen on screen, then off: one read, at that tick's key step
  local scrOn = false
  V.game.anyScreenOn = function() return scrOn end
  local function watch() V.screenWatchFn(C.s) end
  watch()
  scrOn = true; T = T + 0.25; watch()
  file = ov(",bShift=True", "K")                                 -- Shift+K set in our row's key box: the plugin's answer is K with "a modifier", as before
  T = T + 0.25; watch(); poll()
  check(reads == 1 and V.keyFrom == "Ctrl+K", "the modifier alone changed while the screen is open: not read yet, Ctrl+K stays (the key is refused while it is open)")
  scrOn = false; T = T + 0.25; watch()
  check(V.ovNeed == true and V.akT == nil and C.s.stats.visit_screenCloses == 1, "the screen off: a read is due at this tick's key step (its 2 s wait cleared)")
  V.keyFn(C.s)
  check(reads == 2 and V.keyFrom == "Shift+K", "after the close: one read, Shift+K (" .. tostring(V.keyFrom) .. ")")
  for _ = 1, 8 do T = T + 0.25; watch() end; poll()
  check(reads == 2 and C.s.stats.visit_screenCloses == 1, "the screen staying off: no more reads")
  ans[0] = { key = "N", mod = false }; file = ov("", "N")
  poll(); check(reads == 3 and V.keyFrom == "N", "the plugin's key changed (any way): one read, N")
  ans[0] = { key = "N", mod = true }; file = ov(",bAlt=True", "N")
  poll(); check(reads == 4 and V.keyFrom == "Alt+N", "a modifier set on the same key (the plugin's flag): one read, Alt+N")
  file = ov(",bCtrl=True", "N")
  poll(); check(reads == 4 and V.keyFrom == "Alt+N", "THE HOLE: the same key, another modifier, no settings screen seen (an edit of the file in play): not read, Alt+N stays")
  T = T + 0.25; watch(); poll()
  check(reads == 4 and V.keyFrom == "Alt+N", "THE SECOND HOLE: a screen open and closed between two looks (under 0.25 s; a rebind takes a click, a key and a close): not seen")
  V.worldFn(C.s)
  poll(); check(reads == 5 and V.keyFrom == "Ctrl+N", "a world load: one read, Ctrl+N")
  ans[0] = { key = "None", mod = false }; ans[1] = { key = "None", mod = false }
  poll(); check(reads == 5, "no key bound: no read")
  -- the settings screens: one scan, then their path names; a screen gone: a scan; a new world: a scan; the burst: a scan
  local scans = 0
  local function obj(cls, t) t = t or {}; t.IsValid = function(self) return not self.dead end; t.GetClass = function() return { GetFName = function() return { ToString = function() return cls end } end } end; return t end
  local owner = obj("MainUICPP_C", { IsA = function(_, c) return c == UW end })
  local tree = obj("WidgetTree", { GetOuter = function() return owner end })
  local live = obj("quickSettings_C", { GetOuter = function() return tree end, GetAddress = function() return 101 end,
    GetFullName = function() return "quickSettings_C /Engine/Transient.GameEngine_1:MainUICPP_C_2.WidgetTree_3.quickSettings" end })
  local tmpl = obj("quickSettings_C", { GetOuter = function() return obj("WidgetTree", { GetOuter = function() return obj("WidgetBlueprintGeneratedClass") end }) end, GetAddress = function() return 102 end,
    GetFullName = function() return "quickSettings_C /Game/UI/HUD/MainUICPP.MainUICPP_C:WidgetTree.quickSettings" end })
  reg["/Engine/Transient.GameEngine_1:MainUICPP_C_2.WidgetTree_3.quickSettings"] = live
  _G.FindAllOf = function(cls) if cls == "quickSettings_C" then scans = scans + 1; return { tmpl, live } end; return {} end
  local G = V.realGame
  local s1 = G.screens(C.s, false)
  check(scans == 1 and #s1 == 1 and s1[1] == live and C.s.stats.visit_screenScans == 1, "the first look: one scan, the live screen only (not the class's template)")
  for _ = 1, 30 do G.screens(C.s, false) end
  check(scans == 1 and C.s.stats.visit_screenScans == 1, "30 more looks: no scan (the screen found by its path name)")
  live.dead = true
  local s2 = G.screens(C.s, false)
  check(scans == 2 and #s2 == 0, "the screen gone: one scan")
  live.dead = false
  G.screens(C.s, false); local n3 = scans
  V.worldFn(C.s); G.screens(C.s, false)
  check(scans == n3 + 1, "a new world: one scan")
  G.screens(C.s, true)
  check(scans == n3 + 2, "the 3 s after the pause menu opened (the burst): a scan each look")
  -- (second form) the screen watch on the real lookups (G.anyScreenOn): by path name only, never a scan
  V.game.anyScreenOn = nil
  G.screens(C.s, false); local n4 = scans
  local onScr, saveOn = true, G.onScreen
  G.onScreen = function() return onScr end
  V.setOn = nil; V.ovNeed = false
  V.screenWatchFn(C.s); check(V.setOn == true, "the real lookup: the kept screen on screen")
  live.dead = true; V.screenWatchFn(C.s)
  check(V.setOn == false and V.ovNeed == true, "the kept screen gone while on screen: counted as closed, a read is due")
  live.dead = false; V.ovNeed = false
  onScr = nil; live.IsVisible = function() return true end
  V.screenWatchFn(C.s); check(V.setOn == true, "the on-screen walk undecided: IsVisible decides (on)")
  live.IsVisible = function() return false end
  V.screenWatchFn(C.s); check(V.setOn == false and V.ovNeed == true, "then not visible: closed, a read is due")
  V.rowPaths = nil; V.screenWatchFn(C.s)
  check(V.setOn == nil and scans == n4, "no kept screen (no path names): nothing looked at; the watch never scanned")
  G.onScreen = saveOn
  -- a step over cfg.slowStep s says which, at most once in 10 s, every one counted
  V.slowStepFn(C.s, "the rows in the settings screens", T - 0.25)
  V.slowStepFn(C.s, "the bodies", T - 0.3)
  check(said("a slow step of this module: the rows in the settings screens took 250 ms") ~= nil and not said("the bodies took") and C.s.stats.visit_slowSteps == 2,
    "a step of 250 ms: one line naming it; another within 10 s: counted, no line")
  V.slowStepFn(C.s, "the key", T - 0.05)
  check(C.s.stats.visit_slowSteps == 2, "a step of 50 ms: nothing")
  _G.StaticFindObject = saveSFO; _G.FindAllOf = saveFAO; _G.RegisterHook = saveRH; os.clock = saveClock
end

print("== 19. (round 9) new settings screens told by the engine (NotifyOnNewObject): no scan for them after the pause menu opens or in the idle step")
do
  local logs = {}
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" and (o.IsValid == nil or o:IsValid()) end, un = function(o) return o end, now = function() return T end,
            log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  local saveSFO, saveFAO, saveNO, saveClock = _G.StaticFindObject, _G.FindAllOf, _G.NotifyOnNewObject, os.clock
  os.clock = function() return T end
  _G.__coop_visit_told = nil
  local notices, cb = {}, nil
  _G.NotifyOnNewObject = function(cls, fn) notices[#notices + 1] = cls; cb = fn end
  local UW = { IsValid = function() return true end, name = "UserWidget" }
  local reg = {}
  _G.StaticFindObject = function(p) if p == "/Script/UMG.UserWidget" then return UW end; return reg[p] end
  _G.FName = function(s) return { name = s, ToString = function() return s end } end
  local CLS = "/Game/UI/HUD/quickSettings.quickSettings_C"
  local function obj(cls, t) t = t or {}; t.IsValid = function(self) return not self.dead end
    t.GetClass = function() return { GetFName = function() return { ToString = function() return cls end } end, GetFullName = function() return "WidgetBlueprintGeneratedClass " .. CLS end } end; return t end
  local function screen(ownerCls, name)
    local owner = obj(ownerCls, { IsA = function(_, c) return c == UW end })
    local tree = obj("WidgetTree", { GetOuter = function() return owner end })
    local path = "/Engine/Transient.GameEngine_1:BP_MLGameInstance_C_2." .. name .. ".WidgetTree_3.quickSettings"
    local q = obj("quickSettings_C", { GetOuter = function() return tree end, GetAddress = function() return #path end,
      GetFullName = function() return "quickSettings_C " .. path end })
    reg[path] = q
    return q, path
  end
  local hud = screen("MainUICPP_C", "MainUICPP_C_4")
  local scans = 0
  local all = { hud }
  _G.FindAllOf = function(cls) if cls == "quickSettings_C" then scans = scans + 1; return all end; return {} end
  assert(loadfile(FILE))()
  local V = C.visit
  local G = V.realGame
  local function said(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return l end end; return nil end
  local s1 = G.screens(C.s, nil)
  check(scans == 1 and #s1 == 1 and #notices == 1 and notices[1] == CLS and V.toldOn(), "the first look: one scan; the notice registered on the class read from the live screen (" .. tostring(notices[1]) .. ")")
  check(said("told by the engine as they are made") ~= nil, "a line says the screens are told from now on")
  for _ = 1, 30 do G.screens(C.s, nil) end
  check(scans == 1, "30 more looks: no scan")
  local menu, mpath = screen("menu_settingsWrapper_C", "mainMenu_widget_C_5.WidgetTree_6.menu_settingsWrapper_fullscreen")
  V.rowT = 123
  cb(menu)
  check(V.rowT == nil and #(V.newPaths or {}) == 1 and V.newPaths[1] == mpath, "the engine tells a new screen: its path name kept, a look due at once (no handle kept)")
  local s2 = G.screens(C.s, nil)
  check(scans == 1 and #s2 == 2 and C.s.stats.visit_screensTold == 1, "the next look: the told screen among the live ones, no scan")
  G.screens(C.s, true)
  check(scans == 1, "the 3 s after the pause menu opened (a scan in the round 8 way): no scan when told")
  local tmpl = obj("quickSettings_C", { GetOuter = function() return obj("WidgetTree", { GetOuter = function() return obj("WidgetBlueprintGeneratedClass") end }) end,
    GetFullName = function() return "quickSettings_C /Game/UI/HUD/MainUICPP.MainUICPP_C:WidgetTree.quickSettings" end })
  reg["/Game/UI/HUD/MainUICPP.MainUICPP_C:WidgetTree.quickSettings"] = tmpl
  cb(tmpl)
  local s3 = G.screens(C.s, nil)
  check(scans == 1 and #s3 == 2 and #V.rowPaths == 2, "a class's template told: dropped at the look (no owner), no scan")
  menu.dead = true
  local s4 = G.screens(C.s, nil)
  check(scans == 1 and #s4 == 1 and #V.rowPaths == 1, "a kept screen gone: dropped, no scan")
  menu.dead = false
  V.worldFn(C.s)
  check(V.rowPaths ~= nil and #V.rowPaths == 1, "a new world when told: the kept paths stay (gone ones drop, new ones are told)")
  G.screens(C.s, nil)
  check(scans == 1, "the first look in the new world: no scan")
  G.screens(C.s, "force")
  check(scans == 2, "the net (\"force\"): one scan")
  -- the net in the idle step: the pause menu opened, 2 s later fewer than two kept screens: one scan; with two: none
  C.focus = { last = {} }
  V.rowPaths = { (hud:GetFullName()):match("^%S+%s+(.+)$") }
  local n0 = scans
  C.focus.last.openMenu = T; V.idleFn(C.s, T)
  T = T + 2.1; V.rowT = nil; V.idleFn(C.s, T)
  check(scans == n0 + 1 and C.s.stats.visit_netScans == 1, "the pause menu opened and its screen not kept 2 s on: one scan (the net)")
  V.rowPaths = { (hud:GetFullName()):match("^%S+%s+(.+)$"), mpath }
  n0 = scans
  T = T + 1; C.focus.last.openMenu = T; V.idleFn(C.s, T)
  T = T + 2.1; V.rowT = nil; V.idleFn(C.s, T)
  for _ = 1, 40 do T = T + 2.1; V.rowT = nil; V.idleFn(C.s, T) end
  check(scans == n0 and C.s.stats.visit_netScans == 1, "the menu's screen kept: no scan at the opening, the net quiet, and none in 84 s of the idle step (was every 60 s)")
  local hud2 = screen("MainUICPP_C", "MainUICPP_C_7")
  V.rowPaths = { (hud:GetFullName()):match("^%S+%s+(.+)$"), (hud2:GetFullName()):match("^%S+%s+(.+)$") }
  n0 = scans
  T = T + 1; C.focus.last.openMenu = T; V.idleFn(C.s, T)
  T = T + 2.1; V.rowT = nil; V.idleFn(C.s, T)
  check(scans == n0 + 1 and C.s.stats.visit_netScans == 2, "two HUD screens kept and none of a menu (r9b's state after a reload): the net still makes its one scan")
  -- the notice refused: the round 8 way, said in the log
  _G.__coop_visit_told = nil
  _G.NotifyOnNewObject = function() error("no such class") end
  V.rowPaths = nil
  G.screens(C.s, nil)
  check(not V.toldOn() and said("could not be registered") ~= nil, "the notice refused: said in the log, not told")
  local n1 = scans
  G.screens(C.s, true)
  check(scans == n1 + 1, "not told: the round 8 way (a scan in the 3 s after the pause menu opened)")
  -- cfg.screensTold = false: no notice at all
  _G.__coop_visit_told = nil
  local called = 0
  _G.NotifyOnNewObject = function() called = called + 1 end
  V.cfg.screensTold = false; V.rowPaths = nil
  G.screens(C.s, nil)
  check(called == 0 and not V.toldOn(), "cfg.screensTold = false: the engine's notice never registered")
  V.cfg.screensTold = true
  _G.StaticFindObject = saveSFO; _G.FindAllOf = saveFAO; _G.NotifyOnNewObject = saveNO; os.clock = saveClock
  _G.__coop_visit_told = nil
end
-- visit = off (coop.cfg): nothing of this module runs, the engine's notice among it
do
  _G.__coop_visit_told = nil
  local called = 0
  local saveNO = _G.NotifyOnNewObject
  _G.NotifyOnNewObject = function() called = called + 1 end
  local regd = {}
  local C = { s = { name = "host", role = "host", on = true, stats = {} }, register = function(n) regd[#regd + 1] = n end,
    api = { valid = function() return true end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = false, key = "B" }
  assert(loadfile(FILE))()
  check(called == 0 and #regd == 0 and rawget(_G, "__coop_visit_told") == nil, "visit = off: the module registers nothing, the engine's notice not either")
  _G.NotifyOnNewObject = saveNO
end

print("== 20. (round 10) a body at the game's frame times: direct (one hop) and through the host (two hops)")
do
  -- each copy ticks at its own frame time (15 a second, the test copies' cap, with a phase of its own and some jitter);
  -- a line is read by the other copy at its next tick, as the link file is; each walker goes round a 5 m square at
  -- 115 cm/s in real time (as dev3.sh's walkers). Bodies: KINEMATIC STAND-INS steered by the module's own G.steer: a
  -- body goes at the input's scale times its gait's top speed (walk 115, run 350, sprint 600, the game's ALS gaits;
  -- no acceleration), so this shows the mechanism, not the game's numbers (the game's run with real bodies is the proof)
  local GAIT = { [0] = 115, [1] = 350, [2] = 600 }
  local function scene(opts)
    copies = {}
    T = 2000.0
    local HH = makeCopy("host", "host", 0, { "friend1", "friend2" })
    local A1 = makeCopy("friend1", "friend", 0.0, {})
    local A2 = makeCopy("friend2", "friend", 0.0, {})
    for _, cp in pairs(copies) do
      for k, v in pairs(opts.cfg or {}) do cp.V.cfg[k] = v end
      cp.V.game.steer = cp.V.realGame.steer
      local sp0 = cp.V.game.spawnBody
      cp.V.game.spawnBody = function(...)
        local ad, e = sp0(...)
        local b = cp.g.bodies[ad]
        if b then
          b.CharacterMovement = { MaxWalkSpeed = GAIT[0] }; b.DesiredGait = 0
          b.K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = self.z } end
          b.K2_SetActorLocation = function(self, L) self.x, self.y, self.z = L.X, L.Y, L.Z; self.snaps = (self.snaps or 0) + 1 end
          b.K2_SetActorRotation = function() end
          b.AddMovementInput = function(self, dir, scale) self.inX, self.inY, self.inS = dir.X, dir.Y, scale end
        end
        return ad, e
      end
    end
    local frame = 1 / 15
    local nextT = { host = T + 0.011, friend1 = T + 0.037, friend2 = T + 0.059 }
    local lastT = { host = T, friend1 = T, friend2 = T }
    local readIdx = {}
    local function deliverTo(dst)
      readIdx[dst.name] = readIdx[dst.name] or {}
      for _, src in pairs(copies) do
        if src ~= dst and ((src.S.role == "host") ~= (dst.S.role == "host")) then
          local i0 = readIdx[dst.name][src.name] or 0
          for i = i0 + 1, #src.out do
            local line = src.out[i]; local w = words(line)
            if tonumber(w[2]) <= T then
              _G.Coop = dst.C
              local from = src.S.role == "host" and "host" or src.name
              if dst.S.role == "host" then dst.S.heard[from] = os.clock() end
              dst.mod.onMessage(dst.S, from, w[3], w, line)
              readIdx[dst.name][src.name] = i
            else break end
          end
        end
      end
    end
    local function pos(t, x0, y0)
      local side, v = 500, 115; local per = 4 * side / v
      local u = (t % per) * v
      if u < side then return x0 + u, y0, 0 elseif u < 2 * side then return x0 + side, y0 + u - side, 90
      elseif u < 3 * side then return x0 + 3 * side - u, y0 + side, 180 else return x0, y0 + 4 * side - u, 270 end
    end
    local start = { host = { 0, 0 }, friend1 = { 2000, 0 }, friend2 = { 4000, 0 } }
    for _, cp in pairs(copies) do cp.g.keyDown = true end
    local dist, flips, snaps = {}, 0, 0
    local function walkersAt(t) for name, cp in pairs(copies) do local x, y, yaw = pos(t - 2000, start[name][1], start[name][2]); cp.g.x, cp.g.y, cp.g.yaw, cp.g.v = x, y, yaw, 115 end end
    local stepT = 0.005
    for k = 1, math.floor((opts.secs or 60) / stepT) do
      T = T + stepT
      for name, cp in pairs(copies) do
        if T >= nextT[name] then
          local dt = T - lastT[name]; lastT[name] = T
          nextT[name] = nextT[name] + frame * (1 + ((k * 7 + #name) % 5 - 2) * 0.1)
          walkersAt(T)
          -- the bodies move by their last input over the frame that passed, then the module looks again
          for _, b in pairs(cp.g.bodies) do
            if not b.dead and b.inS then
              local g = b.DesiredGait or 0
              local spd = b.inS * GAIT[g]
              b.x = b.x + b.inX * spd * dt; b.y = b.y + b.inY * spd * dt
              b.inS = nil
              if b.lastGait and b.lastGait ~= g then flips = flips + 1 end
              b.lastGait = g
              b.CharacterMovement.MaxWalkSpeed = GAIT[g]
            end
          end
          deliverTo(cp); tick(cp)
          if T > 2010 then
            for _, b in pairs(cp.g.bodies) do
              if not b.dead then
                local x, y = pos(T - 2000, start[b.who][1], start[b.who][2])
                local key = b.who .. "->" .. name
                dist[key] = dist[key] or { s = 0, n = 0, max = 0 }
                local d = math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2)
                dist[key].s = dist[key].s + d; dist[key].n = dist[key].n + 1; if d > dist[key].max then dist[key].max = d end
              end
            end
          end
        end
      end
    end
    for _, cp in pairs(copies) do for _, b in pairs(cp.g.bodies) do snaps = snaps + (b.snaps or 0) end end
    local m = {}
    for k, e in pairs(dist) do m[k] = { mean = e.s / math.max(1, e.n), max = e.max } end
    return m, flips, snaps
  end
  local function show(label, m, flips, snaps)
    local keys = {}; for k in pairs(m) do keys[#keys + 1] = k end; table.sort(keys)
    local t = {}; for _, k in ipairs(keys) do t[#t + 1] = string.format("%s %.0f/%.0f", k, m[k].mean, m[k].max) end
    print(string.format("        %s: body to walker, mean/max cm: %s; gait changes %d, snaps %d", label, table.concat(t, ", "), flips, snaps))
  end
  local m0, f0, s0 = scene({ cfg = { catchUp = 0, relayOnSend = false } })
  show("round 9 (no catching up, the old relay window)", m0, f0, s0)
  local m1, f1, s1 = scene({ cfg = { catchUp = 45 } })
  show("round 10 (catching up, the relay's gap from its last line)", m1, f1, s1)
  check(s0 == 0 and s1 == 0, "the stand-ins at 15 frames a second: no snap either way (the numbers above show the mechanism only)")
end
print("== 21. (round 10) catching up: the gait G.steer asks for (walk 0, run 1, sprint 2)")
do
  local C = { s = { name = "friend1", role = "friend", on = true, stats = {} }, register = function() end,
    api = { valid = function(o) return type(o) == "table" end, un = function(o) return o end, now = function() return T end, log = function() end, send = function() end } }
  _G.Coop = C
  C.visit = { wanted = true, key = "B" }
  assert(loadfile(FILE))()
  local V = C.visit; local G = V.realGame
  local a = { x = 0, y = 0, z = 0, DesiredGait = 0, CharacterMovement = { MaxWalkSpeed = 115 }, changes = 0 }
  a.K2_GetActorLocation = function(self) return { X = self.x, Y = self.y, Z = self.z } end
  a.K2_SetActorLocation = function(self, L) self.x, self.y = L.X, L.Y; self.snapped = true end
  a.K2_SetActorRotation = function() end
  a.AddMovementInput = function(self, dir, scale) self.scale = scale end
  local B = {}
  check(V.cfg.catchUp == 0, "cfg.catchUp is 0 by default (the catching up is off: ab10a's stop and go)")
  V.cfg.catchUp = 45
  local function at(d, sp) a.x, a.y, a.snapped = 0, 0, nil; local g0 = a.DesiredGait; local r = G.steer(a, d, 0, 0, sp, 0, B); if a.DesiredGait ~= g0 then a.changes = a.changes + 1 end; return r end
  at(50, 115); check(a.DesiredGait == 1 and B.catching and B.catches == 1, "the walker walks, the body 50 cm behind: it may run (catching up)")
  at(35, 115); check(a.DesiredGait == 1, "35 cm behind: still running until within 30 cm")
  at(25, 115); check(a.DesiredGait == 0 and not B.catching, "25 cm: walks again (above the 20 cm without input: no stop)")
  at(40, 115); check(a.DesiredGait == 0, "40 cm (under 45, not catching): walks")
  local c0 = a.changes
  for i = 1, 10 do at(i % 2 == 0 and 44 or 46, 115) end
  check(a.changes - c0 == 1 and a.DesiredGait == 1, "44 and 46 cm in turn: one change to running, no flip back and forth")
  check(V.cfg.catchDone > 20, "cfg.catchDone above the 20 cm under which G.steer gives no input")
  -- (second form) gently: in the run gait (its top speed 350 here) the body goes at most cfg.catchMore cm/s faster than its walker
  a.CharacterMovement.MaxWalkSpeed = 350
  at(46, 115); local v1 = a.scale * 350
  check(B.catching and a.DesiredGait == 1 and math.abs(v1 - 131) < 1, string.format("catching up 46 cm behind: %.0f cm/s (the walker's 115 + 1 cm/s for each cm past 30)", v1))
  at(90, 115); local v2 = a.scale * 350
  check(math.abs(v2 - 135) < 1, string.format("90 cm behind: %.0f cm/s, never more than the walker's 115 + cfg.catchMore 20", v2))
  check((v2 - 115) * 0.3 < V.cfg.catchDone - 20, "its closing speed over a 0.3 s frame stays under the 10 cm between cfg.catchDone and the 20 cm without input")
  at(10, 115); a.CharacterMovement.MaxWalkSpeed = 115
  at(10, 115)
  at(50, 0); check(a.DesiredGait == 0 and not B.catching, "the walker stands, the body 50 cm off: it walks there (no catching up)")
  at(30, 3); check(a.DesiredGait == 0 and a.scale and a.scale < 1, "the walker stands, 30 cm off: walks there slower")
  at(10, 500); check(a.DesiredGait == 2, "the walker sprints: the body sprints")
  at(10, 200); check(a.DesiredGait == 1 and not B.catching, "the walker runs: the body runs (not as a catching up)")
  local r = at(400, 115); check(r == "snap" and a.snapped, "400 cm off: put there (a snap), as before")
  V.cfg.catchUp = 0
  at(10, 115); at(80, 115); check(a.DesiredGait == 0, "cfg.catchUp = 0: 80 cm behind, the walk gait (the old way)")
  at(160, 115); check(a.DesiredGait == 1, "cfg.catchUp = 0: over 150 cm the old run, as before")
  V.cfg.catchUp = 45
end
print(string.format("== %d passed, %d failed", pass, fail))
if fail > 0 then error("desk test failed") end
