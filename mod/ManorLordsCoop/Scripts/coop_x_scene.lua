-- Manor Lords Co-op: the small things a player sees standing in the town are the host's (plug-in module "scene",
-- message kind "Q"). Lane 41, session 21. Evidence: research/2026-11-10-game-probe/lanes/lane_s21_41/report.txt
--
-- 1. PIECES. Every building is drawn from pieces: the actors of its list "buildings" (walls, the yard gate, fences, a
--    stall's body and dressing, clutter) and of its list "Resources" (the goods shown: a stall's wares, the firewood
--    stacks and logs piled at a workshop, the goods in a storehouse). The game picks many of them with the C library's
--    rand() (one sequence for the whole program; the yard gate's pick is the call at 4D1FF0F in 4d1e900) when it
--    builds, loads or re-stocks a building, and it shows and hides the goods' meshes as the stock changes. None of
--    these choices is saved and no game routine takes one as input, so a friend that loads the host's save draws its
--    own. So the host tells what it DRAWS, per building, and a friend makes its own picture the same:
--      host -> friends   Q M <n> <mesh path> <material paths>          a mesh named once (index n)
--                        Q P <bkey> <part>/<parts> <z> <n:piece;...> [<state>]   every drawn piece of a building (z: its height)
--                        Q D <bkey> <pieces after> <+n:piece;-n:piece> [<state>] a change of a few pieces
--                        (lane 87, round 2) state: the host's building when it read it: 0 finished, 1 being upgraded,
--                        2 unfinished, 3 both; x the state changed during the read. A friend of an older host gets none.
--                        Q G <bkey>                                     that building is gone on the host
--                        piece = x:y:z:yaw[:pitch:roll:sx:sy:sz]  (cm from the building, degrees, scale x100)
--      friend -> host    Q W <n,n,...> <bkey|bkey...>                   "I miss these meshes / these buildings"
--    A friend compares its drawn pieces with the host's by exact text (pieces of the same save stand at the same cm):
--      a piece of its own the host does not draw   is hidden (SetActorHiddenInGame; shown again when the host draws it)
--      a piece the host draws and it lacks         is drawn by an actor of this module (a StaticMeshActor with that
--                                                  mesh and materials, no collision), removed when the host stops
--    The game's own pieces are never moved, changed or destroyed: only hidden.
--
--    COST. Nothing of the game is kept from one frame to the next: a building is found again each time by its key
--    (its place in the engine's list, checked by type and place), a piece by its place in the building's list,
--    checked by its address. What is kept is plain data: per building and list place the piece's address, its text
--    and whether it was drawn. So reading a building again costs two reflected reads a piece (hidden, visible); a
--    piece is read in full only when a new actor stands at that list place. All work is paid from a budget a frame:
--      - every building's look-up number (list lengths and stock) once in cfg.lenEvery seconds, spread over frames;
--      - a building whose number changed, and one the host changed (friend), is read again (a big storehouse over
--        several frames: the read goes on where it stopped);
--      - a round reads every building once in cfg.roundEvery seconds (a fence hidden by a neighbour);
--      - a friend's actions (hide, show, draw, remove) at most cfg.spawnPerFrame new actors a frame.
--    The first read after a world was loaded runs on cfg.budgetFirst until every building was read once.
--
-- 2. CARTS. A handcart (Resource_Handcart_C) is made for a carrier's trip, pulled, and left standing at the trip's
--    storage building (SMBuildingMaster.Carts); each copy's carriers make their own trips. The friend's carts keep
--    serving its own carriers (never moved, never removed); the picture is drawn from the host's word:
--      host -> friends   Q C <id>:<x>:<y>:<z>:<yaw>:<pitch>:<roll>:<standing 0|1>;...   carts that appeared or moved
--                        Q C - <id>,<id>,...                                             carts that are gone
--                        Q K <id>:...;...                                                every cart (a keyframe)
--    A friend shows its own standing cart where the host has a standing cart at the same place (3 cm, 1 degree); every
--    other cart of its own is hidden (actor and drawn mesh), and every other host cart is drawn by an actor of this
--    module with the cart's mesh, materials and scale, moved smoothly to each new place. A cart is kept from look to
--    look only while it reads valid at every look (four to ten looks a second; a destroyed actor is freed only at the
--    engine's next garbage collection, so it is dropped before); everything kept of a dropped cart goes with it.
-- Re-loadable (state lives in Coop.scene).

local C = rawget(_G, "Coop")
if type(C) ~= "table" or type(C.register) ~= "function" or type(C.api) ~= "table" then return "coop_x_scene: load coop.lua first" end
local A = C.api
local un, valid = A.un, A.valid
local Q = C.scene or {}
C.scene = Q
Q.version = "0.3"
Q.stats = Q.stats or {}
Q.S = nil

local cfg = {
  budget = 0.30,       -- milliseconds a frame for pieces while nothing waits (the look-up pass)
  budgetFirst = 3.0,   -- ... at least, until every building was read once after a world was loaded
  -- (lane 87, round 2: design_upgrades.txt 7) ... while any read, hot read or action waits. This replaces three tiers
  -- (1.0 ms after work had waited a second, 2.5 ms over 16 reads waiting or for a hot building's actions): in u87j
  -- the reads waited in the priority set for most of the friend's picture-off time (192.5 of 256 s in the legs over
  -- 3 s), and the host's module read 18 ms a second on average against 10 ms a second at 1 ms a frame (the owner
  -- does not count the frame's cost)
  budgetWork = 8.0,
  lenEvery = 3.0,      -- seconds: every building's look-up number this often
  goodsEvery = 1.5,    -- seconds: a building's shown goods read again at most this often
  roundEvery = 30.0,   -- seconds: every building read once in a round this often
  spawnPerFrame = 2,   -- new actors a frame (friend) (lane 87, round 3: no longer a limit: a building's plan is carried
                       --   out whole in one frame, see actsWhole)
  spawnHot = 8,        -- (lane 87) ... while the actions are for a hot building (u87g: a finished large building's 100
                       --   pieces, two a frame at 14 frames a second, took the friend 4 s after the host's picture came)
  keyBurst = 4,        -- buildings sent a frame when everything is sent again (host)
  maxLine = 2500,      -- characters of pieces in one line
  cartEvery = 0.4,     -- seconds between two looks at the carts (host)
  cartEveryF = 0.2,    -- ... on a friend (its own cart that starts to move is hidden within this time)
  cartFind = 30.0,     -- seconds between two searches of every handcart object (a safety net besides NotifyOnNewObject)
  cartGlide = 0.4,     -- seconds a drawn cart takes to move to the host's next place
  cartTol = 3,         -- cm: a friend's own standing cart stands for the host's only at the very same place
  askEvery = 2.0,      -- a friend asks for missing meshes or buildings at most this often
  -- (lane 87, design_upgrades.txt) THE PICTURE DURING AND AFTER AN UPGRADE. An upgrade's start, its work and its
  -- finish change which pieces the game draws, not the lists' lengths, so the look-up pass did not see them and the
  -- round read the parts again only every 30 s (probe u87b: the host's module off its own game for 10 to 29 s at all
  -- seven upgrades; a friend hid its pieces to match for up to 26 s). A hot building is read in full this often, on
  -- the host and on a friend alike:
  hotEvery = 0.5,      -- seconds between two full reads of a building being upgraded, and for hotAfter after any
                       --   change of its state (an upgrade's start or finish, a site's finish: the reveal, the goods
                       --   used up)
  siteEvery = 2.0,     -- ... of an unfinished building (a site: what it shows grows with its deliveries, in its parts
                       --   too, so a goods read of a site is a full read as well; u87f: left to its goods reads, a
                       --   site's host picture stayed up to 15 s behind)
  hotAfter = 10.0,
  -- (u87c, the first after-measure: the hot reads went through the module's priority set, whose order starved some
  -- of them for up to 71 s behind the others; they have their own first-in first-out queue now, taken in turn with
  -- the priority set)
  flipHold = 2.5,      -- friend: for this long after its own building's state changed, or after the host's picture
                       --   began to show another state, a host picture of a state other than this copy's is not acted
                       --   on (lane 87, round 2: a picture of the same state is acted on at once; u87n: the host's
                       --   picture after its finish came before the friend's own finish, and the old rule, "older than
                       --   my change", held a right picture for 2.5 to 3 s at four finishes). A host without states:
                       --   a picture older than this copy's change is not acted on (the first one after it is)
}
Q.cfg = cfg
local CART_CLASS = "/Game/CPP_BP/Resources/Resource_Handcart.Resource_Handcart_C"

local function log(fmt, ...) A.log("scene: " .. fmt, ...) end
local function bump(k, n) Q.stats[k] = (Q.stats[k] or 0) + (n or 1) end
local function rnd(v) return math.floor(v + 0.5) end
local function yawDiff(a, b) local d = math.abs(a - b) % 360; if d > 180 then d = 360 - d end; return d end
local function keyOf(b)
  local l = b:K2_GetActorLocation()
  return string.format("%d@%d,%d", A.btype(b), math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5)), l
end
-- (lane 47, round two) the same hash, kept per text: a piece's text is hashed byte by byte in Lua (0.14 ms a frame on
-- a friend, sitting p1) and the same texts come again at every read of a building; the value is the same as before
local HC, HCN = {}, 0
local function strHash(s)
  local h = HC[s]; if h then return h end
  h = 5381; for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  if HCN >= 50000 then HC = {}; HCN = 0 end
  HC[s] = h; HCN = HCN + 1
  return h
end
local function ms(t0) return (os.clock() - t0) * 1000 end

-- ================================================================ 1. pieces: reading
-- a building found again by its key: its place in the engine's list (from the look-up pass), checked by type and place
local KEYN = {}                                                        -- key -> { type, x, y } (plain numbers)
local function keyNums(key)
  local k = KEYN[key]
  if not k then local t, x, y = key:match("^(%d+)@(%-?%d+),(%-?%d+)$"); k = { tonumber(t), tonumber(x), tonumber(y) }; KEYN[key] = k end
  return k
end
local function atIndex(arr, i) return un(arr[i]) end
local addrOf                                                         -- (defined with the slot reads)
local function placeOf(b) return b:K2_GetActorLocation() end
local function resolveAt(arr, i, key)
  if not i or i < 1 or i > #arr then return nil end
  local ok, b = pcall(atIndex, arr, i)
  if not ok or not valid(b) then return nil end
  local okL, l = pcall(placeOf, b); if not okL then return nil end
  local k = keyNums(key)
  if math.floor(l.X / 10 + 0.5) ~= k[2] or math.floor(l.Y / 10 + 0.5) ~= k[3] then return nil end
  local okT, t = pcall(A.btype, b)
  if not okT or t ~= k[1] then return nil end
  return b, l
end
-- (lane 87, round 3: the base faults a and c) the hint is a place in the game's building list, and the list moves
-- under it when a building before it comes or goes; the look-up pass puts the hints right within lenEvery s, but a
-- read marked in between was taken and dropped here (g87d: the host's module off its own game 10 s at 18@8894,-7750,
-- its read after a stock change lost; g87b: a friend's own actor kept 4.2 s, its read after the host's correction
-- lost; the probe lost both buildings for those seconds). Now the building is found again by its address: at the
-- native record's place, else by a search of the list; the hint is put right (counters hintMoved, hintFound,
-- resolveLost). Every object is checked live in this tick, as before.
local function resolve(S, key)
  local arr = S.eng.buildingArr
  local b, l = resolveAt(arr, Q.hint[key], key)
  if b then return b, l end
  local a = Q.keyAddr and Q.keyAddr[key]
  if not a then return nil end
  local N = rawget(C, "snap"); local r = N and N.building and N.building(a)
  if r and type(r.pos) == "number" then
    b, l = resolveAt(arr, r.pos + 1, key)
    if b and addrOf(b) == a then Q.hint[key] = r.pos + 1; bump("hintMoved"); return b, l end
  end
  for j = 1, #arr do
    local okX, x = pcall(atIndex, arr, j)
    if okX and valid(x) then
      local okA, xa = pcall(addrOf, x)
      if okA and xa == a then
        b, l = resolveAt(arr, j, key)
        if b then Q.hint[key] = j; bump("hintFound"); return b, l end
        break
      end
    end
  end
  bump("resolveLost")
  return nil
end

local function meshPath(mo)
  local p
  pcall(function() p = mo:GetFullName():match("^%S+%s+(.+)$") end)   -- the mod loader has no GetPathName
  return p
end
local function matsOf(c)
  local t = {}
  pcall(function()
    for i = 0, c:GetNumMaterials() - 1 do
      local mt = c:GetMaterial(i); local p = "-"
      if mt and mt:IsValid() then
        pcall(function()
          local full = mt:GetFullName()
          -- (lane 87, the cottage pieces) a dynamic material (made at run time, so of no path) names its parent: the
          -- drawn-parts check (lane 83's dp83.lua) reads it so too; drawn with the parent on a friend
          if full:match("^MaterialInstanceDynamic ") then local par = mt.Parent; if par and par:IsValid() then full = par:GetFullName() end end
          local s = full:match("^%S+%s+(.+)$"); if s and not s:find("Transient", 1, true) then p = s end
        end)
      end
      t[#t + 1] = p
    end
  end)
  return table.concat(t, ",")
end

-- XY is the common origin in the building key, also used for a missing stall.
-- Z is the centimetre sent with the building. Quantize the world coordinate
-- once; rounding an offset from a fractional origin moved drawn pieces by 1 cm.
local function pieceOrigin(B)
  return rnd(B.X / 10) * 10, rnd(B.Y / 10) * 10, rnd(B.Z)
end
-- a place, a turn and a scale as a piece's tail: cm from the building's origin, degrees, scale x100 (the last five only
-- when they are not 0, 0, 100, 100, 100)
local function tailOf(L, R, Sc, B)
  local p, r = rnd(R.Pitch), rnd(R.Roll)
  local sx, sy, sz = rnd(Sc.X * 100), rnd(Sc.Y * 100), rnd(Sc.Z * 100)
  local bx, by, bz = pieceOrigin(B)
  local tail = string.format("%d:%d:%d:%d", rnd(L.X) - bx, rnd(L.Y) - by, rnd(L.Z) - bz, rnd(R.Yaw) % 360)
  if p ~= 0 or r ~= 0 or sx ~= 100 or sy ~= 100 or sz ~= 100 then tail = tail .. string.format(":%d:%d:%d:%d:%d", p, r, sx, sy, sz) end
  return tail
end
-- (lane 87, the cottage pieces) A piece's actor can hold more mesh components than its root: run 21 of lane 83, the house
-- 3@9531,7663, a cottage part (SM_MERGED_C_SG_Cottage_LV1_BPart_B_UBeam) with a door (UDoor_Poor_110x170_A) at 207.9,
-- 114.3, 34.9 cm from the actor; a friend that lacks the part drew the host's with its root mesh only, no door; the
-- upgraded cottage 8@9109,7551 25 meshes short (doors, stairs, bales, a bag, stones, grass, GroundBlenderA). Every
-- other StaticMeshComponent of the actor that has a mesh, is visible and has no runtime virtual texture is part of the
-- piece: its mesh and its own place, turn and scale from the building's origin (lane 87's read: the door sits at the same
-- place on both copies, to the tenth). Sorted by their text, so the same piece reads the same on both copies. nx: how
-- many other components with a mesh it has, visible or not (a piece with any is read again at its building's reads: the
-- game may show or hide one).
-- (lane 87, the cottage pieces; the advisor's review) a component that moves by itself on each copy (a door a villager
-- opens, a tool in use: lane 83's rule, meshes UDoor_* and tool_*) is matched by its mesh, place and scale, not its
-- turn: else a read that met a door half open would make a friend hide its own part and draw the host's, with the door
-- frozen. Its whole tail (the turn of the read) still travels, for drawing.
local function animates(m) local n = m:match("([^/%.]+)%.[^/%.]+$") or m:match("([^/]+)$") or m; return n:find("^UDoor_") ~= nil or n:find("^tool_") ~= nil end
local function matchOf(m, tail)
  if not animates(m) then return m .. ":" .. tail end
  local x, y, z, rest = tail:match("^(%-?%d+):(%-?%d+):(%-?%d+):(.*)$")
  if not x then return m .. ":" .. tail end
  local sc = rest:match("^%-?%d+:%-?%d+:%-?%d+:(%-?%d+:%-?%d+:%-?%d+)$")       -- yaw, pitch, roll, then the scale
  return m .. ":" .. x .. ":" .. y .. ":" .. z .. ":~" .. (sc and (":" .. sc) or "")
end
local SMC
local function extrasOf(x, c, B)
  SMC = SMC or StaticFindObject("/Script/Engine.StaticMeshComponent")
  if not valid(SMC) then return nil, 0 end
  local arr = x:K2_GetComponentsByClass(SMC)
  local n = #arr
  local t, nx = nil, 0
  local ra = c:GetAddress()
  for i = 1, n do
    local k = un(arr[i])
    if valid(k) and k:GetAddress() ~= ra then
      local km = k.StaticMesh
      if valid(km) then
        nx = nx + 1
        if k:IsVisible() and not k.bHiddenInGame then
          local nv = 0; pcall(function() nv = #k.RuntimeVirtualTextures end)
          local m2 = nv == 0 and meshPath(km) or nil
          if m2 then
            if Q.matsOf[m2] == nil then Q.matsOf[m2] = matsOf(k) end
            local tl = tailOf(k:K2_GetComponentLocation(), k:K2_GetComponentRotation(), k:K2_GetComponentScale(), B)
            t = t or {}; t[#t + 1] = { m = m2, t = tl, s = matchOf(m2, tl) }
          end
        end
      end
    end
  end
  if t then table.sort(t, function(a, b) return a.s < b.s end) end
  return t, nx
end
-- a piece read in full: its record (text, hash, mesh path; x: its other mesh components, nx: how many it has) or false
-- (not to be counted: a ground-texture piece)
local function readRec(x, c, B)
  if not (valid(x) and valid(c)) then return nil end
  local nv = 0; pcall(function() nv = #c.RuntimeVirtualTextures end)
  if nv > 0 then return false end
  local mo = c.StaticMesh; if not valid(mo) then return nil end
  local m = meshPath(mo); if not m then return nil end
  if Q.matsOf[m] == nil then Q.matsOf[m] = matsOf(c) end
  local tail = tailOf(x:K2_GetActorLocation(), x:K2_GetActorRotation(), x:GetActorScale3D(), B)
  local s = m .. ":" .. tail
  local okX, xs, nx = pcall(extrasOf, x, c, B)                         -- (lane 87, the cottage pieces)
  if not okX then xs, nx = nil, 0; bump("extraReadErr") end
  if xs then for _, e in ipairs(xs) do s = s .. "|" .. e.s end; bump("extraRead", #xs) end   -- (e.s: the match form)
  return { m = m, t = tail, s = s, h = strHash(s), x = xs, nx = nx }
end

-- read list place j of the building (x the actor there now): visibility only when the same actor stands there
-- read list place j of the building (x the actor there now): visibility only when the same actor stands there.
-- No closures here (they are made anew at every call: garbage for the collector, whose steps land in any tick): the
-- reads go through these plain functions. The game never hides a piece's actor (only its mesh); this module hides
-- actors on a friend, so the actor's flag is read only for the pieces this module hid.
addrOf = function(x) return x:GetAddress() end
local function visOf(x) return x.StaticMeshComponent:IsVisible() end
local function hiddenOf(x) return x.bHidden end
local function fullOf(x, B)
  local c = x.StaticMeshComponent
  return (not x.bHidden) and c:IsVisible(), readRec(x, c, B)
end
local function readSlot(Bd, j, x, B, trust)
  local slot = Bd.slots[j]
  -- trust: the building's lists kept their lengths since its last read and this read is one of three of four goods
  -- reads: the actor at this place is taken to be the same one (its address read costs as much as its visibility)
  local a
  if trust and slot and slot.rec ~= nil then a = slot.a
  else local okA, aa = pcall(addrOf, x); if not okA or not aa then Bd.slots[j] = nil; return end; a = aa end
  if slot and slot.rec ~= nil and (slot.a == a) then
    if slot.rec then
      local okV, v = pcall(visOf, x)
      local on = okV and v == true
      slot.vis = on                                                   -- (lane 87, round 3: V) the game's own mesh visibility
      if on and slot.mine then local okH, h = pcall(hiddenOf, x); on = okH and h == false end
      slot.on = on
      -- (lane 87, the cottage pieces) a piece with other mesh components is read again in full (the game may show or
      -- hide one of them; its text then changes)
      if (slot.rec.nx or 0) > 0 and not trust then
        local okF, _, rec2 = pcall(fullOf, x, B)
        if okF and rec2 and rec2.s ~= slot.rec.s then slot.rec = rec2; bump("extraChanged") end
      end
    end
    Q.nFast = Q.nFast + 1; return
  end
  local okF, on, rec = pcall(fullOf, x, B)
  if not okF then on, rec = false, nil end
  if rec == nil then rec = false end                                   -- not readable as a piece: not counted
  Bd.slots[j] = { a = a, rec = rec, on = on and rec and true or false, vis = on and true or false }
  bump("readFull")
end

-- the sum of the hashes and the number of what this copy draws of a building (game pieces and, on a friend, its own)
local function drawnSum(key, Bd)
  local sum, n = 0, 0
  for j = 1, Bd.n do local s = Bd.slots[j]; if s and s.on and s.rec then sum = (sum + s.rec.h) % 9007199254740881; n = n + 1 end end
  local md = Q.made[key]
  if md then for _, e in ipairs(md) do sum = (sum + e.h) % 9007199254740881; n = n + 1 end end
  return sum, n
end

local setHost, stalls                                                  -- defined further down
local function bld(key) local Bd = Q.B[key]; if not Bd then Bd = { slots = {}, n = 0 }; Q.B[key] = Bd end; return Bd end

-- ================================================================ host: sending
local function numbered(m)
  local n = Q.meshNo[m]
  if not n then Q.nMesh = Q.nMesh + 1; n = Q.nMesh; Q.meshNo[m] = n end
  if not Q.meshSaid[n] then Q.meshSaid[n] = true; A.send(string.format("Q M %d %s %s", n, m, (Q.matsOf[m] and Q.matsOf[m] ~= "") and Q.matsOf[m] or "-")); bump("sentM") end
  return n
end

-- counts of the drawn texts: { [text] = { n = count, m = mesh, t = tail, x = other components } }
local function countsOf(Bd)
  local c = {}
  for j = 1, Bd.n do
    local s = Bd.slots[j]
    if s and s.on and s.rec then local e = c[s.rec.s]; if e then e.n = e.n + 1 else c[s.rec.s] = { n = 1, m = s.rec.m, t = s.rec.t, x = s.rec.x } end end
  end
  return c
end
-- a piece on the wire: "<mesh n>:<tail>", then "|<mesh n>:<tail>" for each of its other mesh components (lane 87)
local function wireOf(e)
  local it = numbered(e.m) .. ":" .. e.t
  if e.x then for _, x in ipairs(e.x) do it = it .. "|" .. numbered(x.m) .. ":" .. x.t end end
  return it
end

-- (lane 87, round 2) the state's word on the wire: nil none, a negative number "x" (it changed during the read)
local function stWord(st) if st == nil then return "" end; return " " .. ((st < 0) and "x" or tostring(st)) end
local function sendFull(key, cnt, z, st)
  local parts, buf, len = {}, {}, 0
  for _, e in pairs(cnt) do
    local it = wireOf(e)
    for _ = 1, e.n do
      if len + #it + 1 > cfg.maxLine and #buf > 0 then parts[#parts + 1] = table.concat(buf, ";"); buf = {}; len = 0 end
      buf[#buf + 1] = it; len = len + #it + 1
    end
  end
  parts[#parts + 1] = table.concat(buf, ";")
  for i, l in ipairs(parts) do
    local s = string.format("Q P %s %d/%d %d %s%s", key, i, #parts, rnd(z or 0), l ~= "" and l or "-", stWord(st))
    A.send(s); bump("sentP"); bump("bytes", #s + 20)
  end
end

local function sendDelta(key, old, cnt, total, st)
  local d, len = {}, 0
  for s, e in pairs(cnt) do
    local o = old[s]; local diff = e.n - (o and o.n or 0)
    if diff ~= 0 then local it = wireOf(e); for _ = 1, math.abs(diff) do d[#d + 1] = (diff > 0 and "+" or "-") .. it; len = len + #it + 2 end end
  end
  for s, o in pairs(old) do
    if not cnt[s] then local it = wireOf(o); for _ = 1, o.n do d[#d + 1] = "-" .. it; len = len + #it + 2 end end
  end
  if #d == 0 then return true end
  if len > cfg.maxLine or #d * 2 > total + 2 then return false end
  local s = string.format("Q D %s %d %s%s", key, total, table.concat(d, ";"), stWord(st))
  A.send(s); bump("sentD"); bump("bytes", #s + 20)
  return true
end

local function hostFinish(key, Bd, B, st)
  local sum, n = drawnSum(key, Bd)
  -- (lane 87, round 2) a change of the building's state is sent although its drawn pieces stayed (a whole picture:
  -- a delta of no pieces sends nothing), so a friend's hold of its own change ends at once
  if Bd.sentSum == sum and Bd.sentN == n and (st == nil or st == Bd.sentSt) then return end
  local cnt = countsOf(Bd)
  if not (Bd.sent and (st == nil or st == Bd.sentSt) and sendDelta(key, Bd.sent, cnt, n, st)) then sendFull(key, cnt, B.Z, st) end
  Bd.sent = cnt; Bd.sentSum = sum; Bd.sentN = n; Bd.z = B.Z; Bd.sentSt = st
end

function Q.keyframe()
  Q.meshSaid = {}; Q.resend = {}
  for k in pairs(Q.B or {}) do Q.resend[#Q.resend + 1] = k end
  Q.cartKey = true
  return "keyframe queued"
end

-- ================================================================ friend: actions
local SMA
local function alive(o) if not o then return false end; local ok, v = pcall(function() return o:IsValid() end); return ok and v == true end
local function meshObj(path)
  local o                                                             -- looked up each time, never kept
  pcall(function() local m = StaticFindObject(path); if m and m:IsValid() then o = m end end)
  if not o and not Q.noMesh[path] then pcall(function() local m = LoadAsset(path); if m and m:IsValid() then o = m end end) end
  if not o and not Q.noMesh[path] then Q.noMesh[path] = true; log("mesh %s not found here: such pieces are not drawn", path); bump("noMesh") end
  return o
end
local function matsFor(path)
  local hm = Q.hostMats[path]
  if hm == "-" then return {} end
  if not hm or hm == "" then return nil end
  local r = {}
  for p in hm:gmatch("[^,]+") do
    local o
    if p ~= "-" then pcall(function() local x = StaticFindObject(p); if x and x:IsValid() then o = x end end) end
    if not o then return nil end
    r[#r + 1] = o
  end
  return r
end

-- a StaticMeshActor of this module: mesh, place, rotation, scale; nil when it could not be made
local function newActor(S, mesh, L, R, sx, sy, sz)
  SMA = SMA or StaticFindObject("/Script/Engine.StaticMeshActor")
  local a
  local ok, e = pcall(function()
    a = S.p1:GetWorld():SpawnActor(SMA, L, R)
    local c = a.StaticMeshComponent
    c:SetMobility(2)
    if not alive(mesh) then error("mesh no longer loaded") end
    c:SetStaticMesh(mesh)
    c:SetCollisionEnabled(0)
    if sx ~= 1 or sy ~= 1 or sz ~= 1 then a:SetActorScale3D({ X = sx, Y = sy, Z = sz }) end
    a:K2_SetActorRotation(R, true)
  end)
  if not ok then
    bump("spawnFail"); if not Q.saidSpawn then Q.saidSpawn = true; log("a piece could not be drawn: %s", tostring(e)) end
    if a then pcall(function() if a:IsValid() then a:K2_DestroyActor() end end) end
    return nil
  end
  return a
end

-- (lane 87, the cottage pieces) A turn arrives in whole degrees. Drawn at a roll of exactly 180 or -180, or a pitch of
-- exactly 90 or -90, the engine reads it back in another form: the roll's sign flipped, or yaw and roll traded at a
-- pitch of 90. Session l87e, 119@10400,6880: a ladder and a log wall at roll -180 on the host read 180 on the friend,
-- and a saw at pitch 90 was read with its yaw and roll traded. The same turn, but not the host's form to the drawn-parts
-- check. A tenth of a degree off the edge keeps the host's form, and nothing a player can see changes.
local function edgeOff(v, edge) if v == edge then return edge - 0.1 elseif v == -edge then return -edge + 0.1 end; return v end
-- (lane 87, the cottage pieces) another mesh component of a host piece, on the friend's made actor a: its mesh and
-- materials, its place, turn and scale (the tail: from the building's origin). Counted madeExtra or extraFail.
local function addPart(a, B, m, tail)
  local mesh = meshObj(m); if not mesh then bump("extraFail"); return false end
  local mats = matsFor(m)
  if not mats then bump("noMat"); bump("extraFail"); if not Q.saidMat[m] then Q.saidMat[m] = true; log("no materials for %s here: such a piece is not drawn", m) end; return false end
  local x, y, z, yaw, p, r, sx, sy, sz = tail:match("^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*)$")
  if not x then bump("extraFail"); return false end
  local bx, by, bz = pieceOrigin(B)
  SMC = SMC or StaticFindObject("/Script/Engine.StaticMeshComponent")
  local ok, e = pcall(function()
    local c = a:AddComponentByClass(SMC, false, { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }, false)
    if not valid(c) then error("no component") end
    c:SetMobility(2)
    c:SetStaticMesh(mesh)
    c:SetCollisionEnabled(0)
    for i, mt in ipairs(mats) do if alive(mt) then c:SetMaterial(i - 1, mt) end end
    c:K2_SetWorldLocationAndRotation({ X = bx + tonumber(x), Y = by + tonumber(y), Z = bz + tonumber(z) },
      { Pitch = edgeOff(tonumber(p) or 0, 90), Yaw = tonumber(yaw), Roll = edgeOff(tonumber(r) or 0, 180) }, false, {}, true)
    c:SetWorldScale3D({ X = (tonumber(sx) or 100) / 100, Y = (tonumber(sy) or 100) / 100, Z = (tonumber(sz) or 100) / 100 })
  end)
  if not ok then
    bump("extraFail"); if not Q.saidExtra then Q.saidExtra = true; log("a piece's other mesh component could not be drawn: %s", tostring(e)) end
    return false
  end
  bump("madeExtra")
  return true
end
local function spawnPiece(S, B, m, tail)
  local mesh = meshObj(m); if not mesh then return nil end
  local mats = matsFor(m)
  if not mats then bump("noMat"); if not Q.saidMat[m] then Q.saidMat[m] = true; log("no materials for %s here: such a piece is not drawn", m) end; return nil end
  local x, y, z, yaw, p, r, sx, sy, sz = tail:match("^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*)$")
  if not x then return nil end
  local bx, by, bz = pieceOrigin(B)
  local a = newActor(S, mesh, { X = bx + tonumber(x), Y = by + tonumber(y), Z = bz + tonumber(z) },
    { Pitch = edgeOff(tonumber(p) or 0, 90), Yaw = tonumber(yaw), Roll = edgeOff(tonumber(r) or 0, 180) },
    (tonumber(sx) or 100) / 100, (tonumber(sy) or 100) / 100, (tonumber(sz) or 100) / 100)
  if a then
    bump("made")
    pcall(function() local c = a.StaticMeshComponent; for i, mt in ipairs(mats) do if alive(mt) then c:SetMaterial(i - 1, mt) end end end)
  end
  return a
end

-- the plan for one building: which own pieces to hide / show again, which actors to make / remove
local function plan(key, Bd)
  local want = Q.hostCnt[key]; if not want then return end
  local on, hid = {}, {}
  for j = 1, Bd.n do
    local s = Bd.slots[j]
    if s and s.rec then
      local t = s.rec.s
      if s.on then local l = on[t]; if l then l[#l + 1] = j else on[t] = { j } end
      -- (lane 87, round 3: the base fault b) one of its own pieces it hid is shown again only where the game keeps its
      -- mesh visible: a goods piece the game shows by its stock stays unseen when only the actor is shown (32@10240,8120
      -- in g87b: the module counted it drawn and the friend drew one piece short for 2.75 s); else a piece is made
      elseif s.mine and s.vis ~= false then local l = hid[t]; if l then l[#l + 1] = j else hid[t] = { j } end end
    end
  end
  local mk = {}
  for i, e in ipairs(Q.made[key] or {}) do local l = mk[e.s]; if l then l[#l + 1] = i else mk[e.s] = { i } end end
  local acts = {}
  local seen = {}
  local function one(t)
    if seen[t] then return end; seen[t] = true
    local w = want[t]; local wn = w and w.n or 0
    local own, made = on[t] or {}, mk[t] or {}
    local have = #own + #made
    if have > wn then
      local extra = have - wn
      for k = #made, 1, -1 do if extra == 0 then break end; acts[#acts + 1] = { "remove", key, made[k] }; extra = extra - 1 end
      for k = #own, 1, -1 do if extra == 0 then break end; acts[#acts + 1] = { "hide", key, own[k] }; extra = extra - 1 end
    elseif have < wn then
      local need = wn - have
      for _, j in ipairs(hid[t] or {}) do if need == 0 then break end; acts[#acts + 1] = { "show", key, j }; need = need - 1 end
      for _ = 1, need do acts[#acts + 1] = { "make", key, t, w.m, w.t, w.x } end
    end
  end
  for t in pairs(want) do one(t) end
  for t in pairs(on) do one(t) end
  for t in pairs(mk) do one(t) end
  -- removals first (by falling index), so the made list's places stay right
  table.sort(acts, function(a, b) if a[1] == "remove" and b[1] == "remove" then return a[3] > b[3] end; return a[1] == "remove" and b[1] ~= "remove" end)
  return acts
end

local function doAct(S, act, spawns)
  local kind, key = act[1], act[2]
  if kind == "remove" then
    local l = Q.made[key]; local e = l and l[act[3]]
    if e then pcall(function() if e.a:IsValid() then e.a:K2_DestroyActor() end end); table.remove(l, act[3]); bump("removed") end
    return true
  end
  if kind == "make" and spawns <= 0 then return false end
  local b, B = resolve(S, key)
  if not b and kind == "make" and Q.ghostAt[key] then B = Q.ghostAt[key]; b = true end   -- a stall the host has alone
  if not b then return true end                                       -- the building is not (or no longer) here
  local Bd = Q.B[key]
  if kind == "make" then
    local a = spawnPiece(S, B, act[4], act[5])
    if a then
      -- (lane 87, the cottage pieces) the piece's other mesh components, on the made actor itself (as the host's piece
      -- holds them: the drawn-parts check reads every component of an actor)
      for _, x in ipairs(act[6] or {}) do addPart(a, B, x.m, x.t) end
      local l = Q.made[key] or {}; Q.made[key] = l; l[#l + 1] = { a = a, s = act[3], h = strHash(act[3]) }
    end
    return true
  end
  if b == true then return true end
  local j = act[3]; local slot = Bd and Bd.slots[j]; if not slot then return true end
  pcall(function()
    -- the lists are read with their lengths of now: reading a game array past its end GROWS it (sitting b1: an index
    -- of an older read, after a rival's upgrade had shortened the parts list, left an empty entry there and the
    -- game's own getConstructionProgress read through it: the friend's game closed)
    local P, R = b.buildings, b.Resources
    local n1, n2 = #P, #R
    if n1 ~= Bd.n1 or j > n1 + n2 then return end
    local x; if j <= n1 then x = P[j] else x = R[j - n1] end
    if not x or x:GetAddress() ~= slot.a then return end              -- another actor stands there now: next read
    if kind == "hide" then x:SetActorHiddenInGame(true); slot.on = false; slot.mine = true; bump("hid")
    else
      x:SetActorHiddenInGame(false); slot.mine = nil
      local okV, v = pcall(visOf, x); slot.on = okV and v == true; slot.vis = slot.on   -- (V) drawn only if its mesh is
      bump(slot.on and "shown" or "shownUnseen")
    end
  end)
  return true
end

local function friendFinish(S, key, Bd, ownSt)
  local want = Q.hostCnt[key]; if not want then return end
  -- (lane 87) this copy's building changed its state a moment ago (an upgrade's start or finish, a site's finish): a
  -- host picture of the state before is not acted on (a finish: both games reveal the pieces; the picture of before
  -- would hide them here for a moment). (Round 2) The host's picture carries its building's state: it is held only
  -- while that state differs from this copy's (ownSt, read in the same tick) and either changed within flipHold; a
  -- picture of the same state is acted on at once (u87n: the host's picture after its finish came before the
  -- friend's own finish, and the time rule held it 2.5 to 3 s). Without the host's state: the time rule.
  local fa = Q.flipAt and Q.flipAt[key]
  local hs = Q.hostSt and Q.hostSt[key]
  local now = os.clock()
  if hs ~= nil and ownSt ~= nil then
    local hsAt = Q.hostStAt and Q.hostStAt[key]
    if hs ~= ownSt and ((fa and now - fa < cfg.flipHold) or (hsAt and now - hsAt < cfg.flipHold)) then
      Bd.ok = false; bump("flipHeld"); Q.holdSince = Q.holdSince or {}; Q.holdSince[key] = Q.holdSince[key] or now; return
    end
    if fa and now - fa < cfg.flipHold and hs == ownSt then bump("flipSame") end
  elseif fa and now - fa < cfg.flipHold and ((Q.hostAt and Q.hostAt[key]) or -1e9) < fa then
    Bd.ok = false; bump("flipHeld"); Q.holdSince = Q.holdSince or {}; Q.holdSince[key] = Q.holdSince[key] or now; return
  end
  if Q.holdSince and Q.holdSince[key] then                           -- (lane 87, round 3) how long a hold lasted
    local d = (now - Q.holdSince[key]) * 1000; Q.holdSince[key] = nil
    bump("holdMs", d); bump("holds"); if d > (Q.stats.holdMaxMs or 0) then Q.stats.holdMaxMs = d end
  end
  local sum, n = drawnSum(key, Bd)
  if sum == Q.hostSum[key] and n == Q.hostN[key] then Bd.ok = true; return end
  Bd.ok = false
  -- a new plan for this building replaces the actions of an older one still waiting
  local keep = {}; for _, a in ipairs(Q.acts) do if a[2] ~= key then keep[#keep + 1] = a end end; Q.acts = keep
  local acts = plan(key, Bd)
  if acts and #acts > 0 then
    for _, a in ipairs(acts) do Q.acts[#Q.acts + 1] = a end; bump("fixes")
    Q.planNew = Q.planNew or {}; Q.planNew[key] = true                  -- (lane 87, round 3) carried out in this frame
  end
end

-- (lane 87, round 3: the lead's item 2) ONE BUILDING'S PLAN WHOLE IN ONE FRAME. A plan was carried out a few actions a
-- frame (two new actors a frame, eight for a hot building), so for a moment a friend drew a state between its own
-- pieces and the host's that neither game ever drew (u87p: 44 s of the friend's counts outside the owner's bar had a
-- plan's actions waiting; 119@10400,6880 at 217.72: 97 of its own hidden, 42 of the host's made, 51 actions waiting).
-- Now a plan is checked first, every check doAct makes and nothing done (the building found, or the host's stall it
-- lacks for a make; its lists of the read's lengths; every hidden or shown place's actor the one read; every removed
-- actor there), then carried out whole in that frame, whatever it costs (the owner does not count the frame's cost). A
-- plan that fails its check is dropped and the building read again. A made piece whose mesh this copy cannot load drops
-- out of the plan alone (counter plansNoMesh).
local function planOk(S, key, plan)
  local b = resolve(S, key)
  local ghost = false
  if not b then if Q.ghostAt[key] then ghost = true else return false, "the building" end end
  local Bd = Q.B[key]
  local P, R, n1, n2
  if not ghost then
    pcall(function() P = b.buildings; R = b.Resources; n1 = #P; n2 = #R end)
    if not n1 then return false, "its lists" end
  end
  local made = Q.made[key]
  for _, act in ipairs(plan) do
    local kind = act[1]
    if kind == "remove" then
      if not (made and made[act[3]]) then return false, "a made actor" end
    elseif kind == "make" then
      -- (round 3, the advisor) a mesh this copy cannot find or load: that make drops out and the rest is carried out,
      -- as doAct did before; the plan is not refused (it would be planned and refused again at every read, its hides
      -- and shows never done)
      if not meshObj(act[4]) then act.noMesh = true end
    else
      if ghost then return false, "a stall's piece" end
      local j = act[3]; local slot = Bd and Bd.slots[j]
      if not slot then return false, "a place" end
      if n1 ~= Bd.n1 or j > n1 + n2 then return false, "the lists' lengths" end
      local okX, xa = pcall(function() local x; if j <= n1 then x = P[j] else x = R[j - n1] end; return x and x:GetAddress() end)
      if not okX or xa ~= slot.a then return false, "an actor at its place" end
    end
  end
  return true
end
-- the plans waiting, each whole and in their order: while the frame's budget lasts, or (only) the plans of these keys
local function actsWhole(S, t0, budget, only)
  if #Q.acts == 0 then return end
  local rest, i, acts = {}, 1, Q.acts
  Q.acts = {}
  while i <= #acts do
    local key = acts[i][2]
    local j = i; while acts[j + 1] and acts[j + 1][2] == key do j = j + 1 end
    local plan = {}; for x = i, j do plan[#plan + 1] = acts[x] end
    if (only and only[key]) or (not only and ms(t0) < budget) then
      local ok, why = planOk(S, key, plan)
      if ok then
        local skipped = 0
        for _, act in ipairs(plan) do if act.noMesh then skipped = skipped + 1 else doAct(S, act, math.huge) end end
        if skipped > 0 then bump("plansNoMesh", skipped) end
        Q.lastWhat = "plan " .. key; bump("plansWhole"); bump("plansActs", #plan - skipped)
        if #plan > (Q.stats.planMax or 0) then Q.stats.planMax = #plan end
      else
        bump("plansStale"); Q.pri[key] = true                          -- read again, planned again
        if not Q.saidStale then Q.saidStale = true; log("a plan of %s was not carried out (%s changed since its read): read again", key, why) end
      end
    else
      for _, act in ipairs(plan) do rest[#rest + 1] = act end
    end
    i = j + 1
  end
  for _, act in ipairs(Q.acts) do rest[#rest + 1] = act end           -- (none: doAct adds no actions)
  Q.acts = rest
end

-- (lane 87, round 3) THIS COPY'S OWN CALL CHANGED A BUILDING'S STATE: a site finished on the host's word
-- (coop_sites.lua finishHere), an upgrade, an extension or an artisan change begun (coop_x_people.lua doUpgrade,
-- coop_town.lua's UPGRADE order). The native table shows the change up to 0.1 s later; now the building is read first
-- in the next frame (after the game's own change of its pieces), and the plan that read makes is carried out in that
-- same frame (actsWhole). Counter changedHere.
function Q.changedHere(b)
  if not (Q.S and valid(b) and Q.hot) then return end
  local okK, key = pcall(keyOf, b); if not okK or not key then return end
  local now = os.clock()
  Q.soon = Q.soon or {}; Q.soon[key] = Q.S.ticks or 0
  Q.flipAt[key] = now; bump("changedHere")
  Q.hot[key] = now + cfg.hotAfter; Q.hotFast[key] = now + cfg.hotAfter
  Q.hotAt[key] = now                                                -- (the hot loop would read it in this very tick)
  if Q.S.role == "friend" and Q.acts and #Q.acts > 0 then
    local keep = {}; for _, a in ipairs(Q.acts) do if a[2] ~= key then keep[#keep + 1] = a end end; Q.acts = keep
  end
end

-- this module's actors of a building go
local function dropKey(key)
  for _, e in ipairs(Q.made[key] or {}) do pcall(function() if e.a:IsValid() then e.a:K2_DestroyActor() end end); bump("removed") end
  Q.made[key] = nil; Q.B[key] = nil
end

-- ================================================================ the work of a frame (both roles)
-- the stock of a building changed (the facts module tells: on the host when it reads the change, on a friend when
-- the host's line comes, which is written a moment later): its shown goods are read again, twice on a friend (0.3 s
-- and 1.2 s later), at most every cfg.goodsEvery seconds per building. Reading every building's stock here as well
-- cost 0.1 ms a building (sitting p1: two thirds of the look-up pass).
function Q.stockSeen(key)
  if not Q.stockDue then return end
  local now = os.clock()
  local d = Q.stockDue[key]; if not d then d = {}; Q.stockDue[key] = d end
  if Q.S and Q.S.role == "friend" then d[#d + 1] = now + 0.6 else d[#d + 1] = now + 0.1 end
end
local function stockDueStep(clock)
  local now = os.clock()
  for key, d in pairs(Q.stockDue) do
    local due = false
    for i = #d, 1, -1 do if d[i] <= now then due = true; table.remove(d, i) end end
    if due and now - (Q.goodsAt[key] or -1e9) >= cfg.goodsEvery then
      Q.goodsAt[key] = now
      if not Q.pri[key] then Q.pri[key] = "goods" end
    elseif due then d[#d + 1] = (Q.goodsAt[key] or now) + cfg.goodsEvery end    -- too soon: once more after the gap
    if #d == 0 then Q.stockDue[key] = nil end
  end
end

-- (lane 87) the actions still waiting for a building, planned against an older picture: dropped (a new host picture of
-- it, or a change of this copy's own building: at an upgrade's finish they hid the friend's revealed pieces to match
-- the construction view of a moment before)
local function dropActs(key)
  if not (Q.acts and #Q.acts > 0) then return end
  local keep, n0 = {}, #Q.acts
  for _, a in ipairs(Q.acts) do if a[2] ~= key then keep[#keep + 1] = a end end
  if #keep < n0 then Q.acts = keep; bump("actsDropped", n0 - #keep) end
end
-- (lane 87) a building's state for the hot reads (see hotStep): 0 finished and not being upgraded, 1 being upgraded,
-- 2 unfinished (3: both)
local function stateOf(b) return ((b.isBeingUpgraded and 1) or 0) + ((b.Data.constructed and 0) or 2) end
local function noteState(key, a, st, clock)
  local was = Q.flags[a]; Q.flags[a] = st
  local flip = was ~= nil and was ~= st
  if flip then
    Q.flipAt[key] = clock; bump("hotFlips")
    if Q.S and Q.S.role == "friend" then dropActs(key) end
  end
  if st ~= 0 or flip then
    if not Q.hot[key] then bump("hotStarts") end
    Q.hot[key] = clock + cfg.hotAfter
    if flip or st % 2 == 1 then Q.hotFast[key] = clock + cfg.hotAfter end     -- being upgraded, or a change: hotEvery
  end
end
local function lensOf(b)
  local n1, n2, st = -1, -1, 0
  pcall(function() n1 = #b.buildings end)
  pcall(function() n2 = #b.Resources end)
  return n1 * 1000003 + n2 * 7, st
end

-- one step of the look-up pass: building i of the engine's list
local function lensStep(S, clock, i, arr)
  local b = un(arr[i])
  if not valid(b) then return end
  -- the key is known by the object's address at this list place; it is worked out again (type and place: about
  -- 60 microseconds) when another object stands there, and every 5th pass (an address taken over by a new building)
  -- (lane 86, round 3) and when the building's type is not the key's: a type changes in place, on the same object (a
  -- house's level upgrade 3 -> 8, a site 72 -> 99, lane 87); the old name stayed up to 5 passes (l86mx: 17 of the scene's
  -- 20 "missed" lines were such renames). The type: the native building table's record (this frame's), else the game's.
  local okA, a = pcall(addrOf, b); if not okA then return end
  local t
  local N = rawget(C, "snap"); local rec = N and N.building and N.building(a)
  if rec and rec.t then t = rec.t else local okT, tt = pcall(A.btype, b); if okT then t = tt end end
  local key = Q.keyAt[i]
  if not key or key[1] ~= a or (t ~= nil and key[3] ~= t) or (Q.pass + i) % 5 == 0 then
    local okK, k = pcall(keyOf, b); if not okK then return end
    if key and key[1] == a and key[2] ~= k then bump("keyRenamed") end
    key = { a, k, keyNums(k)[1] }; Q.keyAt[i] = key
  end
  Q.keyAddr[key[2]] = a; Q.addrKey[a] = key[2]                        -- (lane 87, round 3: R) the key's address
  key = key[2]
  Q.hint[key] = i; Q.seen[key] = Q.pass
  -- lists changed: the whole building is read again; only the stock changed: its shown goods (the game shows and
  -- hides the goods' meshes as the stock changes; the parts stay) - a storehouse's 141 goods instead of 250 pieces
  local l = lensOf(b)
  if Q.lens[key] ~= l then Q.lens[key] = l; Q.pri[key] = true end
  if not Q.hotNative then local okS, st = pcall(stateOf, b); if okS then noteState(key, a, st, clock) end end   -- (lane 87)
end

-- (lane 87, design_upgrades.txt) A HOT BUILDING: being upgraded or unfinished, or any building hotAfter seconds after a
-- change of its state (an upgrade's start or finish, a site's finish). Its state
-- comes from the native building table's records in every frame (coop_snap.lua: upg, cons); without the table, from
-- the reflected flags in the look-up pass (stateOf, above). When a record's state changes, its key is worked out again
-- in that frame (a level upgrade renames 3@ to 8@ at its start) and the change is noted (a friend's hold).
local function hotStep(S, clock)
  -- (lane 87, round 3) a building this copy's own call changed in an earlier tick: read first now (Q.changedHere)
  if Q.soon then
    for key, tk in pairs(Q.soon) do
      if (S.ticks or 0) > tk then
        Q.soon[key] = nil
        if not Q.hotQd[key] and not (Q.job and Q.job.key == key) then
          table.insert(Q.hotQ, 1, key); Q.hotQd[key] = true; Q.hotAt[key] = clock; bump("hotReads"); bump("changedRead")
        end
      end
    end
  end
  local N = rawget(C, "snap"); local recs = N and N.buildings and N.buildings()
  Q.hotNative = recs ~= nil
  if recs then
    for _, r in ipairs(recs) do
      local st = ((r.upg and 1) or 0) + ((r.cons and 0) or 2)
      local was = Q.flags[r.a]
      if st ~= 0 or (was ~= nil and was ~= st) then
        local key
        local kc = Q.keyAt[r.pos + 1]
        -- (lane 86, round 3) the cached key only while its type is the record's: a site's type changes while it stays
        -- unfinished (72 -> 99, no state flip), and its old name stayed until the look-up pass worked it out again
        if kc and kc[1] == r.a and was == st and kc[3] == r.t then key = kc[2]
        else
          local b = N.obj(r)
          if b and valid(b) then
            local okK, k = pcall(keyOf, b)
            if okK and k then
              if kc and kc[1] == r.a and kc[2] ~= k then bump("keyRenamed") end
              key = k; Q.keyAt[r.pos + 1] = { r.a, k, keyNums(k)[1] }; Q.keyAddr[k] = r.a; Q.addrKey[r.a] = k
              if Q.hint[k] ~= r.pos + 1 then Q.hint[k] = r.pos + 1 end
              if not Q.seen[k] then Q.seen[k] = Q.pass end
            end
          end
        end
        if key then noteState(key, r.a, st, clock) else Q.flags[r.a] = st end
      elseif was == nil then Q.flags[r.a] = st end
    end
  end
  for key, untilT in pairs(Q.hot) do
    if clock > untilT then Q.hot[key] = nil; Q.hotAt[key] = nil; Q.hotFast[key] = nil
    else
      local every = (Q.hotFast[key] and clock <= Q.hotFast[key]) and cfg.hotEvery or cfg.siteEvery
      if clock - (Q.hotAt[key] or -1e9) >= every and not Q.hotQd[key] and not (Q.job and Q.job.key == key) then
        Q.hotAt[key] = clock; Q.hotQd[key] = true; Q.hotQ[#Q.hotQ + 1] = key; bump("hotReads")
      end
    end
  end
end
-- the next building to read: the hot queue and the priority set in turn (a hot read is a full read; so is a waiting
-- goods read of a hot building), then the round. (u87d) The priority set is taken oldest first: next() over the set
-- kept taking the keys marked again and again (a busy storehouse's stock), and a friend's read after a new host
-- picture of another building waited 6.75 s.
local function oldestPri()
  local best, bw, bt
  local now = os.clock()
  for k, w in pairs(Q.pri) do
    local t = Q.priT[k]; if not t then t = now; Q.priT[k] = t end
    if not bt or t < bt then best, bw, bt = k, w, t end
  end
  return best, bw
end
local function nextJob()
  Q.turn = not Q.turn
  if #Q.hotQ > 0 and (Q.turn or next(Q.pri) == nil) then
    local key = table.remove(Q.hotQ, 1); Q.hotQd[key] = nil
    Q.pri[key] = nil; Q.priT[key] = nil
    return key, nil
  end
  local key, what = oldestPri()
  if key then Q.pri[key] = nil; Q.priT[key] = nil; return key, what end
  if #Q.hotQ > 0 then local k = table.remove(Q.hotQ, 1); Q.hotQd[k] = nil; return k, nil end
  key = next(Q.low); if key then Q.low[key] = nil end
  return key, nil
end

-- MARKET STALLS that stand on one copy only: each copy's families set their stalls up, and a rival lord's town is
-- followed by the people module without its stalls (lane 39). The host names its stalls (Q L <key|key...>, when the
-- list changed and every 10 s); a friend draws a stall the host has and it lacks with actors of this module at the
-- host's place and height (the building's key: 10 cm), and hides the pieces of a stall of its own the host lacks.
-- Who keeps which stall is not touched; only what is drawn.
local STALL = { [91] = true, [93] = true }
local function stallType(key) return STALL[tonumber(key:match("^(%d+)@"))] end
stalls = function(S)
  if S.role == "host" then
    local t = {}; for key in pairs(Q.seen) do if stallType(key) then t[#t + 1] = key end end
    table.sort(t); local l = table.concat(t, "|")
    if l ~= Q.stallSaid or os.clock() - (Q.tStall or -1e9) >= 10 then Q.stallSaid = l; Q.tStall = os.clock(); A.send("Q L " .. (l ~= "" and l or "-")); bump("sentL") end
    return
  end
  if not Q.hostStalls then return end
  -- a stall of this copy the host lacks: nothing of it drawn
  for key in pairs(Q.seen) do
    if stallType(key) and not Q.hostStalls[key] and not Q.hostCnt[key] then setHost(key, {}); Q.stallOwn[key] = true; bump("stallHid") end
  end
  -- a stall of the host this copy lacks: drawn at the host's place
  for key in pairs(Q.hostStalls) do
    if not Q.seen[key] and Q.hostCnt[key] and Q.hostZ[key] then
      local x, y = key:match("@(%-?%d+),(%-?%d+)$")
      Q.ghostAt[key] = { X = tonumber(x) * 10, Y = tonumber(y) * 10, Z = Q.hostZ[key] }
      local Bd = bld(key)
      local sum, n = drawnSum(key, Bd)
      if sum ~= Q.hostSum[key] or n ~= Q.hostN[key] then
        local pending = false; for _, a in ipairs(Q.acts) do if a[2] == key then pending = true; break end end
        if not pending then friendFinish(S, key, Bd); bump("stallDrawn") end
      end
    elseif Q.seen[key] then Q.ghostAt[key] = nil end
  end
  for key in pairs(Q.ghostAt) do if not Q.hostStalls[key] then Q.ghostAt[key] = nil; dropKey(key) end end
end

local function passEnd(S, keep)
  -- buildings not met in a whole pass have left the game
  -- (lane 86) not after a pass the building list moved under more often than Coop.walk starts it again (keep): a
  -- building not met in it may stand; one that left is swept at the end of the next pass
  for key, p in pairs(Q.seen) do
    if p ~= Q.pass and not keep then
      Q.seen[key] = nil; Q.hint[key] = nil; Q.lens[key] = nil; Q.stock[key] = nil; Q.pri[key] = nil
      if S.role == "host" then if Q.B[key] and Q.B[key].sent then A.send("Q G " .. key); bump("sentG") end; Q.B[key] = nil
      else dropKey(key) end
    end
  end
  Q.order = {}; for key in pairs(Q.seen) do Q.order[#Q.order + 1] = key end
  stalls(S)
  Q.pass = Q.pass + 1
  if not Q.firstDone and Q.passes >= 1 and not next(Q.pri) and not Q.job then Q.firstDone = true; log("first read of every building done (%d buildings)", #Q.order) end
  Q.passes = Q.passes + 1
end

-- the milliseconds of this frame's work: small while nothing waits; budgetWork while any read, hot read or action
-- waits (the owner's bar is 3 s from the host's change, and the host's read, the line, a friend's read and its
-- actions all come within it); at least budgetFirst until every building was read once after a load
local function frameBudget()
  local waiting = Q.job or next(Q.pri) or #Q.acts > 0 or (Q.hotQ and #Q.hotQ > 0)
  local budget = waiting and cfg.budgetWork or cfg.budget
  if waiting then bump("workFrames") end
  if not Q.firstDone and budget < cfg.budgetFirst then budget = cfg.budgetFirst end
  return budget
end

local function work(S, clock)
  local t0 = os.clock()
  local budget = frameBudget()
  local arr; pcall(function() arr = S.eng.buildingArr end); if not arr then return end
  local N = #arr
  -- 1. the look-up pass: N buildings in cfg.lenEvery seconds
  -- (lane 86) The pass ends with a sweep ("not met: left the game": Q G to a friend). It is read over many frames; an
  -- entry that left the list at a place already read moved every later one down a place, so a standing building was not
  -- met and the host told a friend it was gone. Coop.walk (coop_walk.lua): when the list moved since the last frame's
  -- reading the pass begins again at the first entry (the buildings met so far keep their mark), three times at most; a
  -- pass the list moved under more often ends without its sweep.
  local dt = math.min(0.5, math.max(0, clock - (Q.tLen or clock))); Q.tLen = clock
  Q.lenDebt = math.min(Q.lenDebt + N * dt / cfg.lenEvery, N)
  local K = rawget(C, "walk")
  Q.walk = Q.walk or {}
  if K and Q.lenDebt >= 1 then K.check(Q.walk, arr, function() Q.lenI = 1 end, "scene", true) end
  local lastAt
  while Q.lenDebt >= 1 and ms(t0) < budget do
    Q.lenDebt = Q.lenDebt - 1
    if Q.lenI > N then
      Q.lenI = 1; passEnd(S, K and Q.walk.walkMoved)
      if K then K.passEnd(Q.walk) end
    end
    pcall(lensStep, S, clock, Q.lenI, arr)
    lastAt = Q.lenI
    Q.lenI = Q.lenI + 1
  end
  if K and lastAt and lastAt <= N then K.note(Q.walk, arr, lastAt, un(arr[lastAt])) end
  stockDueStep(clock)
  pcall(hotStep, S, clock)                                            -- (lane 87) hot buildings
  local t1 = os.clock(); Q.stats.msLens = (Q.stats.msLens or 0) + (t1 - t0) * 1000
  -- 2. the round: one building every roundEvery / N seconds
  if #Q.order > 0 and clock - Q.tRound >= cfg.roundEvery / #Q.order then
    Q.tRound = clock; Q.roundI = Q.roundI % #Q.order + 1
    local k = Q.order[Q.roundI]; if k and not Q.pri[k] then Q.low[k] = true end
  end
  -- 3. a friend's actions: (lane 87, round 3) each building's plan whole in one frame (actsWhole)
  if S.role == "friend" then actsWhole(S, t0, budget) end
  local t2 = os.clock(); Q.stats.msActs = (Q.stats.msActs or 0) + (t2 - t1) * 1000
  -- 4. reading buildings (a read goes on next frame where it stopped)
  while ms(t0) < budget do
    local J = Q.job
    if not J then
      local key, what = nextJob()                                     -- (lane 87: the hot queue in turn)
      if not key then break end
      J = { key = key, j = 1, goods = what == "goods" and not (Q.hot and Q.hot[key]) }; Q.job = J   -- (lane 87: a hot one in full)
    end
    local b, B = resolve(S, J.key)
    if not b then Q.job = nil
    else
      if J.st0 == nil then local okS, s0 = pcall(stateOf, b); J.st0 = okS and s0 or -1 end   -- (lane 87, round 2) the state as the read began
      local Bd = bld(J.key)
      local P, R, n1, n2
      pcall(function() P = b.buildings; R = b.Resources; n1 = #P; n2 = #R end)
      if not n1 then Q.job = nil
      else
        if J.goods and Bd.n1 == n1 and J.j <= n1 then
          J.j = n1 + 1                                                  -- the parts were read before and stay
          Bd.gr = (Bd.gr or 0) + 1
          J.trust = Bd.n == n1 + n2 and Bd.gr % 4 ~= 0
        end
        Bd.n1 = n1
        while J.j <= n1 + n2 and ms(t0) < budget do
          local j = J.j
          local x; pcall(function() if j <= n1 then x = P[j] else x = R[j - n1] end end)
          if x then readSlot(Bd, j, x, B, J.trust) end
          J.j = j + 1
        end
        if J.j > n1 + n2 then
          for j = n1 + n2 + 1, Bd.n do Bd.slots[j] = nil end
          Bd.n = n1 + n2
          Q.job = nil; bump("reads"); Q.lastWhat = "read " .. J.key
          local tf = os.clock()
          -- (lane 87, round 2) the building's state with the picture: as the read began and as it ended, -1 if not
          local okS, s1 = pcall(stateOf, b)
          local st = (okS and s1 == J.st0) and s1 or -1
          if S.role == "host" then hostFinish(J.key, Bd, B, st) else friendFinish(S, J.key, Bd, st >= 0 and st or nil) end
          local f = (os.clock() - tf) * 1000; Q.stats.msFinish = (Q.stats.msFinish or 0) + f
          if f > (Q.stats.maxFinish or 0) then Q.stats.maxFinish = f; Q.maxFinishWhat = J.key .. " n=" .. Bd.n end
        end
      end
    end
  end
  -- (lane 87, round 3) the plans this frame's reads made are carried out in this frame too (whole), so a building's
  -- read, its plan and the picture it asks for come in one frame (only those: the first read after a load plans many)
  if S.role == "friend" and Q.planNew and next(Q.planNew) then actsWhole(S, t0, budget, Q.planNew) end
  Q.planNew = {}
  local t3 = os.clock(); Q.stats.msRead = (Q.stats.msRead or 0) + (t3 - t2) * 1000
  -- 5. the host sends everything again (a join), a few buildings a frame
  if S.role == "host" and Q.resend and #Q.resend > 0 then
    for _ = 1, cfg.keyBurst do
      local k = table.remove(Q.resend); if not k then break end
      local Bd = Q.B[k]; if Bd and Bd.sent then sendFull(k, Bd.sent, Bd.z, Bd.sentSt) end
    end
  end
  -- 6. a friend asks for what it misses
  if S.role == "friend" and (next(Q.want) or next(Q.wantKeys)) and clock - (Q.tAsk or -1e9) >= cfg.askEvery then
    Q.tAsk = clock
    local ns = {}; for n in pairs(Q.want) do ns[#ns + 1] = tostring(n) end
    local keys = {}; for k in pairs(Q.wantKeys) do keys[#keys + 1] = k end
    A.send("Q W " .. (#ns > 0 and table.concat(ns, ",") or "0") .. " " .. table.concat(keys, "|"))   -- a key holds a comma
    bump("asked"); Q.want = {}; Q.wantKeys = {}
  end
  local t = ms(t0); bump("ms", t); if t > (Q.stats.maxMs or 0) then Q.stats.maxMs = t; Q.maxWhat = Q.lastWhat end
end

-- ================================================================ 2. carts
local function dropCart(a)
  Q.carts[a] = nil; Q.cartComp[a] = nil; Q.ownLast[a] = nil; Q.ownShown[a] = nil; Q.compHid[a] = nil; Q.cartId[a] = nil
  Q.cartNames[a] = nil; if Q.compHidA then Q.compHidA[a] = nil end
end
-- (lane 64, task 64d; lane 74's question) A cart of this copy that this module hid (a host cart is drawn on its stand)
-- and that the native look calls freed is dropped with the list of what was hidden. Were that answer ever wrong for a
-- LIVING cart, the cart would stay hidden on its stand until the next load (its actor and the meshes this module hid:
-- no list would name them any more). So before such a drop the cart is looked for once in the game's own list of
-- handcarts (FindAllOf, by address only): found = still there (or a new cart took the address): its actor is shown
-- and exactly the meshes this module hid are shown again (by their addresses, kept when they were hidden; a new cart
-- at that address has other meshes and is left as the game made it); not found = gone, nothing to show. Never seen
-- (the freed answers checked against that list: 46 of 46 in l64d3, 32 of 32 in l64d4); counters cartFreedShown and
-- cartFreedGone.
local function showIfAlive(a)
  local hidA = Q.compHidA and Q.compHidA[a]
  if not (hidA or Q.ownShown[a] == false) then return nil end
  local x
  for _, c in ipairs(FindAllOf("Resource_Handcart_C") or {}) do
    local okA, ca = pcall(function() return c:GetAddress() end)
    if okA and ca == a then x = c; break end
  end
  if not (x and valid(x)) then bump("cartFreedGone"); return false end
  local shown = 0
  pcall(function()
    if Q.ownShown[a] == false then x:SetActorHiddenInGame(false) end
    if hidA then
      local want = {}; for _, ka in ipairs(hidA) do want[ka] = true end
      local arr = x:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.StaticMeshComponent"))
      for i = 1, #arr do
        local k = un(arr[i])
        if valid(k) and want[k:GetAddress()] and k.bHiddenInGame then k:SetHiddenInGame(false, false); shown = shown + 1 end
      end
    end
  end)
  bump("cartFreedShown")
  if (Q.stats.cartFreedShown or 0) <= 5 then log("a hidden cart of this copy that the native look called freed is still in the game's list: shown again (%d meshes) before it is dropped", shown) end
  return true
end
local function trackCart(x)
  if not valid(x) or x:IsActorBeingDestroyed() then return end
  local a, name = x:GetAddress(), x:GetFName():ToString()
  if Q.cartNames[a] ~= name then dropCart(a); Q.cartNames[a] = name end
  Q.carts[a] = x
  return a
end
local function cartFind(clock)
  Q.tFind = clock
  for _, x in ipairs(FindAllOf("Resource_Handcart_C") or {}) do trackCart(x) end
  bump("cartFind")
end
if not rawget(_G, "__coopSceneNotify") then
  local okN = pcall(function()
    NotifyOnNewObject(CART_CLASS, function(x)
      local Qn = rawget(_G, "Coop") and _G.Coop.scene
      if Qn and Qn.newCarts then pcall(function() Qn.newCarts[#Qn.newCarts + 1] = x end) end
    end)
  end)
  rawset(_G, "__coopSceneNotify", okN)
end
local function isValidCart(x) return valid(x) and not x:IsActorBeingDestroyed() end
-- (lane 64, task 64d) a cart is kept from look to look (until it is no longer valid or is being destroyed) and carts
-- are in no native table, so the guard of kept handles in valid() cannot know when the engine frees one. Before each
-- look at the carts their addresses are looked up in the engine's object array (coop_snap.lua N.aliveNow: one native
-- look for all of them); a freed cart is dropped without being touched (its components with it). Without a native
-- answer: isValidCart, as before. (Measured, sittings l64d1 and l64d3: carts found freed at a look, 46 of 46 answers
-- checked against the game's own list of handcarts.)
local function cartsAlive()
  local Ns = rawget(C, "snap"); if not (Ns and Ns.aliveNow) then return {} end
  local list = {}; for a in pairs(Q.carts) do list[#list + 1] = a end
  if #list == 0 then return {} end
  return Ns.aliveNow(list)
end

-- the drawn mesh component of a cart (not the root: the root holds the same mesh, hidden in game by the game itself)
-- and its world place, or { origin = true } for a spare at the world's origin, or nil
local function cartView(a, x)
  local r
  pcall(function()
    local c = Q.cartComp[a]
    if not valid(c) then
      c = nil
      local cls = StaticFindObject("/Script/Engine.StaticMeshComponent")
      if not valid(x) or not valid(cls) then return end
      local arr = x:K2_GetComponentsByClass(cls)
      local root = x.RootComponent
      if not valid(root) then return end
      local addr = root:GetAddress()
      for i = 1, #arr do local k = un(arr[i]); if valid(k) and k:GetAddress() ~= addr and valid(k.StaticMesh) then c = k end end
      if not c then return end
      Q.cartComp[a] = c
    end
    local L = c:K2_GetComponentLocation()
    if math.abs(L.X) + math.abs(L.Y) < 100 then r = { origin = true, c = c }; return end
    local R = c:K2_GetComponentRotation()
    r = { x = rnd(L.X), y = rnd(L.Y), z = rnd(L.Z), yaw = rnd(R.Yaw) % 360, p = rnd(R.Pitch), r = rnd(R.Roll), c = c }
  end)
  return r
end

local function cartsTake(clock)
  -- (lane 64, task 64d) a new cart is kept in Q.newCarts from the engine's NotifyOnNewObject until this look (0.2 to
  -- 0.4 s): a cart made and freed in that time is never touched (trackCart asks valid(), IsActorBeingDestroyed and its
  -- name): its address is looked up first, with the same native look as the kept carts (one look for all of them)
  local new = Q.newCarts; Q.newCarts = {}
  local live
  if #new > 0 then
    local Ns = rawget(C, "snap")
    if Ns and Ns.aliveNow then
      local list = {}
      for _, x in ipairs(new) do local ok, a = pcall(function() return x:GetAddress() end); if ok and a then list[#list + 1] = a end end
      live = Ns.aliveNow(list)
    end
  end
  for _, x in ipairs(new) do
    local ok, a = pcall(function() return x:GetAddress() end)
    if ok and a and live and live[a] == false then bump("cartFreedNew") else trackCart(x) end
  end
  if clock - (Q.tFind or -1e9) >= cfg.cartFind then cartFind(clock) end
end

-- Read actual building membership, including a cart set down away from a building. An address
-- here is used only during this game-thread call. The building's stable key goes over the link.
local function cartBuildings(S)
  local owner, listed = {}, {}
  if not isValidCart(S.eng) then return owner,listed end
  local buildings = S.eng.buildingArr
  for i = 1, #buildings do
    local b = un(buildings[i])
    if valid(b) and not b:IsActorBeingDestroyed() then
      local arr = b.Carts
      if #arr > 0 then
        local key = keyOf(b)
        for j = 1, #arr do
          local x = un(arr[j])
          if isValidCart(x) then local a = x:GetAddress(); owner[a],listed[a] = key,x end
        end
      end
    end
  end
  return owner,listed
end

local function cartNumber(a)
  if not Q.cartId[a] then Q.nCart = Q.nCart + 1; Q.cartId[a] = Q.nCart end
  return Q.cartId[a]
end
local function standText(id, x, l, owner)
  local r = x:K2_GetActorRotation()
  return string.format("%d:%d:%d:%d:%d:%d:%d:%s:%d", id, rnd(l.X), rnd(l.Y), rnd(l.Z),
    rnd(r.Yaw) % 360, rnd(r.Pitch), rnd(r.Roll), owner or "-", tonumber(x.Type))
end
-- A pickup can start between two scene ticks. Name the exact stand in the start and in a retell.
function Q.cartStart(x)
  if Q.S ~= C.s or not Q.cartId or C.s.role ~= "host" or Q.world ~= C.s.worlds then return end
  local a = trackCart(x)
  if not a then return end
  return standText(cartNumber(a), x, x:K2_GetActorLocation(), cartBuildings(C.s)[a])
end

local function hostCarts(S, clock)
  if clock - (Q.tCart or -1e9) < cfg.cartEvery then return end
  Q.tCart = clock
  cartsTake(clock)
  local t0 = os.clock()
  local now, ch, physical = {}, {}, {}
  local cartLive = cartsAlive()   -- (not "alive": that name is the module's IsValid helper, called below for materials)
  local owner, listed = cartBuildings(S)
  for a, x in pairs(Q.carts) do
    if cartLive[a] == false then dropCart(a); bump("cartFreed")
    elseif not isValidCart(x) then dropCart(a); bump("cartGone")
    else
      local v = cartView(a, x)
      local hidden = false
      if v and not v.origin then pcall(function() hidden = x.bHidden or v.c.bHiddenInGame or not v.c:IsVisible() end) end
      if v and not v.origin and not hidden then
        local id = cartNumber(a)
        local last = Q.cartLast[id]
        local standing = (last and last.x == v.x and last.y == v.y and last.z == v.z) and 1 or 0
        local s = string.format("%d:%d:%d:%d:%d:%d:%d:%d", id, v.x, v.y, v.z, v.yaw, v.p, v.r, standing)
        now[id] = s
        if Q.cartSaid[id] ~= s then ch[#ch + 1] = s end
        Q.cartLast[id] = v
      end
      if not listed[a] and v and not v.origin and not hidden then
        local l = x:K2_GetActorLocation()
        if math.abs(l.X) + math.abs(l.Y) > 100 then physical[#physical + 1] = standText(cartNumber(a), x, l, owner[a]) end
      end
    end
  end
  -- A building can also park a timber cart or a large cart. Only handcarts
  -- participate in the existing mesh renderer. All real list entries travel.
  for a,x in pairs(listed) do
    if isValidCart(x) then
      if not Q.carts[a] then
        local name = x:GetFName():ToString()
        if Q.listNames[a] ~= name then Q.cartId[a] = nil; Q.listNames[a] = name end
      end
      local l = x:K2_GetActorLocation()
      if math.abs(l.X) + math.abs(l.Y) > 100 then physical[#physical+1] = standText(cartNumber(a),x,l,owner[a]) end
    end
  end
  for a in pairs(Q.listNames) do if not listed[a] then Q.listNames[a] = nil; Q.cartId[a] = nil end end
  if C.cartStands then C.cartStands.hostReturns(S,physical,listed,clock) end
  local gone = {}
  for id in pairs(Q.cartSaid) do if not now[id] then gone[#gone + 1] = tostring(id); Q.cartLast[id] = nil end end
  table.sort(physical)
  local roots = #physical > 0 and table.concat(physical, ";") or "-"
  if C.cartStands then roots = roots .. "|" .. C.cartStands.hostCarriers() end   -- (lane 74) one snapshot: stands and carriers
  local changed = Q.standsSaid ~= roots
  if Q.cartKey then
    Q.cartKey = nil
    local all = {}; for _, s in pairs(now) do all[#all + 1] = s end
    A.send("Q K " .. (#all > 0 and table.concat(all, ";") or "-") .. " " .. roots .. " " .. S.worlds); bump("sentK")
  else
    if #ch > 0 then local s = "Q C " .. table.concat(ch, ";"); A.send(s); bump("sentC"); bump("bytesC", #s + 20) end
    if #gone > 0 or changed then
      A.send("Q C - " .. (#gone > 0 and table.concat(gone, ",") or "-") .. (changed and " " .. roots .. " " .. S.worlds or "")); bump("sentC")
    end
  end
  Q.standsSaid = roots
  Q.cartSaid = now
  local t = ms(t0); bump("msC", t); if t > (Q.stats.maxMsC or 0) then Q.stats.maxMsC = t end
end

local function parseCart(s)
  local id, x, y, z, yaw, p, r, st = s:match("^(%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+):(%d)$")
  if not id then return nil end
  return tonumber(id), { x = tonumber(x), y = tonumber(y), z = tonumber(z), yaw = tonumber(yaw), p = tonumber(p), r = tonumber(r), st = st == "1" }
end

local function setOwnShown(a, x, want)
  local okH, hid = pcall(function() return x.bHidden end)
  if okH and hid == (not want) and Q.ownShown[a] == want then return end
  -- the game shows a cart's actor again by itself many times a minute (sitting b2: 1,472 times in 7 minutes); its
  -- meshes this module hid stay hidden, so it is not drawn and nothing needs doing
  if not want and Q.ownShown[a] == false and Q.compHid[a] then
    local c = Q.cartComp[a]; local okC, hg = pcall(function() return c.bHiddenInGame end)
    if okC and hg == true then bump("cartStillHidden"); return end
  end
  local ok = pcall(function()
    x:SetActorHiddenInGame(not want)
    -- only the components this module hid are shown again (the root is hidden in game by the game itself)
    if want then
      for _, k in ipairs(Q.compHid[a] or {}) do pcall(function() if k:IsValid() then k:SetHiddenInGame(false, false) end end) end
      Q.compHid[a] = nil; if Q.compHidA then Q.compHidA[a] = nil end
    else
      local l = Q.compHid[a] or {}
      local la = (Q.compHidA and Q.compHidA[a]) or {}     -- (lane 64) the same meshes by address (showIfAlive)
      local arr = x:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.StaticMeshComponent"))
      for i = 1, #arr do local k = arr[i]:get(); if k:IsValid() and not k.bHiddenInGame then k:SetHiddenInGame(true, false); l[#l + 1] = k; la[#la + 1] = k:GetAddress() end end
      Q.compHid[a] = l; Q.compHidA = Q.compHidA or {}; Q.compHidA[a] = la
    end
  end)
  if ok then
    if Q.ownShown[a] == want then bump("cartAgain") end
    Q.ownShown[a] = want; bump(want and "cartShown" or "cartHid")
  end
end

local function friendCarts(S, clock)
  -- glide the drawn carts every frame
  for _, d in pairs(Q.cartDraw) do
    if not d.done then
      local f = math.min(1, (clock - d.t0) / cfg.cartGlide)
      d.done = f >= 1
      pcall(function()
        if not d.a:IsValid() then return end   -- (lane 47 round four) our own drawn cart, kept across frames
        local L = { X = d.from.x + (d.to.x - d.from.x) * f, Y = d.from.y + (d.to.y - d.from.y) * f, Z = d.from.z + (d.to.z - d.from.z) * f }
        local dy = ((d.to.yaw - d.from.yaw + 540) % 360) - 180
        d.a:K2_SetActorLocationAndRotation(L, { Pitch = d.to.p, Yaw = d.from.yaw + dy * f, Roll = d.to.r }, false, {}, true)
      end)
    end
  end
  if clock - (Q.tCart or -1e9) < cfg.cartEveryF then return end
  Q.tCart = clock
  if not Q.cartHostSeen then return end
  cartsTake(clock)
  local t0 = os.clock()
  local own = {}
  local cartLive = cartsAlive()   -- (not "alive": that name is the module's IsValid helper, called below for materials)
  for a, x in pairs(Q.carts) do
    if cartLive[a] == false then showIfAlive(a); dropCart(a); bump("cartFreed")
    elseif not isValidCart(x) then dropCart(a); bump("cartGone")
    else
      local v = cartView(a, x)
      if not v or v.origin then Q.ownLast[a] = nil; own[#own + 1] = { a = a, x = x, v = { x = 1e9, y = 1e9, z = 1e9, yaw = 0, st = false, c = v and v.c } }   -- a spare still lends its mesh (sitting s1: with every own cart a spare, no host cart could be drawn for 9 s)
      else
        local last = Q.ownLast[a]
        v.st = last and last.x == v.x and last.y == v.y and last.z == v.z
        Q.ownLast[a] = v
        if not Q.cartScale then pcall(function() local x = v.c:K2_GetComponentScale(); if x.X > 0.1 then Q.cartScale = { x.X, x.Y, x.Z } end end) end
        own[#own + 1] = { a = a, x = x, v = v }
      end
    end
  end
  local stands, usedOwn = {}, {}
  for id, h in pairs(Q.cartHost) do
    if h.st then
      for i, o in ipairs(own) do
        if not usedOwn[i] and o.v.st and math.abs(o.v.x - h.x) <= cfg.cartTol and math.abs(o.v.y - h.y) <= cfg.cartTol and math.abs(o.v.z - h.z) <= cfg.cartTol and yawDiff(o.v.yaw, h.yaw) <= 1 then
          usedOwn[i] = true; stands[id] = o; break
        end
      end
    end
  end
  for i, o in ipairs(own) do setOwnShown(o.a, o.x, usedOwn[i] and true or false) end
  for id, h in pairs(Q.cartHost) do
    local d = Q.cartDraw[id]
    if stands[id] then
      if d then pcall(function() if d.a:IsValid() then d.a:K2_DestroyActor() end end); Q.cartDraw[id] = nil; bump("cartUndrawn") end
    elseif not d then
      -- the mesh, materials and scale of a cart of this copy, read now (never kept)
      local mesh, mats, sc
      for _, o in ipairs(own) do
        if o.v.c then
          pcall(function() local c = o.v.c; if c:IsValid() and c.StaticMesh:IsValid() then mesh = c.StaticMesh; mats = {}; for k = 0, c:GetNumMaterials() - 1 do mats[#mats + 1] = c:GetMaterial(k) end; local x = c:K2_GetComponentScale(); if x.X > 0.1 then Q.cartScale = { x.X, x.Y, x.Z } end end end)
          if mesh then break end
        end
      end
      if mesh then
        -- the scale of a cart in the world (kept as plain numbers): a spare at the origin has scale 0 (sitting f1: a cart
        -- drawn with a spare's scale was not to be seen); none known yet: the game's 0.88
        local k = Q.cartScale or { 0.88, 0.88, 0.88 }
        local a = newActor(S, mesh, { X = h.x, Y = h.y, Z = h.z }, { Pitch = h.p, Yaw = h.yaw, Roll = h.r }, k[1], k[2], k[3])
        if a then
          pcall(function() local c = a.StaticMeshComponent; for k, mt in ipairs(mats or {}) do if alive(mt) then c:SetMaterial(k - 1, mt) end end end)
          Q.cartDraw[id] = { a = a, from = h, to = h, t0 = clock, done = true }; bump("cartDrawn")
        end
      end
    elseif d.to ~= h then
      d.from = d.to; d.to = h; d.t0 = clock; d.done = false
    end
  end
  for id, d in pairs(Q.cartDraw) do
    if not Q.cartHost[id] then pcall(function() if d.a:IsValid() then d.a:K2_DestroyActor() end end); Q.cartDraw[id] = nil; bump("cartUndrawn") end
  end
  local t = ms(t0); bump("msC", t); if t > (Q.stats.maxMsC or 0) then Q.stats.maxMsC = t end
end

-- ================================================================ link
setHost = function(key, cnt, hst)
  -- (lane 87, round 2) the host's building state with this picture (nil: a host without states), and when it changed
  if hst ~= nil and Q.hostSt then
    if Q.hostSt[key] ~= hst then Q.hostStAt[key] = os.clock() end
    Q.hostSt[key] = hst
  end
  local sum, n = 0, 0
  for s, e in pairs(cnt) do local h = strHash(s); sum = (sum + h * e.n) % 9007199254740881; n = n + e.n end
  Q.hostCnt[key] = cnt; Q.hostSum[key] = sum; Q.hostN[key] = n
  Q.pri[key] = true
  if Q.hostAt then Q.hostAt[key] = os.clock() end                    -- (lane 87) for the hold after a change here
  -- (lane 87, u87c) a hot building's actions still waiting were planned against the host's picture before this one:
  -- dropped now, the read just queued plans again (65 of 68 revealed pieces hidden for a second at a finish). Only a
  -- hot one: a busy building's picture can change every second, and its plan is replaced after its read as before
  if Q.hot and Q.hot[key] then dropActs(key) end
end

-- (lane 87, the cottage pieces) one wire item: the root "<mesh n>:<tail>", then "|<mesh n>:<tail>" for each other
-- component. Returns the text (mesh paths, as this copy reads its own pieces), the root's mesh and tail, the others
-- ({ m, t, s }), or nil and the mesh numbers not known here.
local function parseItem(item)
  local s, m, t, x, miss
  for part in item:gmatch("[^|]+") do
    local n, tail = part:match("^(%d+):(.*)$")
    local mp = n and Q.meshPath[tonumber(n)]
    if not mp then miss = miss or {}; if n then miss[#miss + 1] = tonumber(n) end
    elseif not m then m = mp; t = tail; s = mp .. ":" .. tail
    else local ms = matchOf(mp, tail); x = x or {}; x[#x + 1] = { m = mp, t = tail, s = ms }; s = s .. "|" .. ms end
  end
  if miss or not m then return nil, miss or {} end
  return s, m, t, x
end
local function onMessage(S, from, kind, w, line)
  if kind ~= "Q" then return false end
  local sub = w[4]
  if (sub == "CA" and S.role == "host" and from ~= "host") or ((sub == "CS" or sub == "CR") and S.role == "friend" and from == "host") then
    if C.cartStands then C.cartStands.receive(S,w) end
    return true
  end
  if S.role == "host" then
    if sub == "W" and from ~= "host" then
      for n in (w[5] or ""):gmatch("%d+") do Q.meshSaid[tonumber(n)] = nil end
      for k in (w[6] or ""):gmatch("[^|]+") do if Q.B[k] and Q.B[k].sent then Q.resend[#Q.resend + 1] = k end end
      bump("askedHere")
    end
    return true
  end
  if S.role ~= "friend" or from ~= "host" then return true end
  if not Q.hostCnt then return true end
  if sub == "M" then
    local n = tonumber(w[5]); if n and w[6] then Q.meshPath[n] = w[6]; Q.hostMats[w[6]] = w[7] or "" end
  elseif sub == "P" then
    local key, part = w[5], w[6]; local i, of = (part or ""):match("^(%d+)/(%d+)$"); i, of = tonumber(i), tonumber(of)
    if not (key and i and of) then return true end
    if i == 1 then Q.part[key] = { n = 0, cnt = {} } end
    local acc = Q.part[key]; if not acc or acc.n ~= i - 1 then Q.part[key] = nil; return true end
    acc.n = i; Q.hostZ[key] = tonumber(w[7])
    local body = w[8] or "-"
    if body ~= "-" then
      for item in body:gmatch("[^;]+") do
        local s, m, tail, x = parseItem(item)
        if s then local e = acc.cnt[s]; if e then e.n = e.n + 1 else acc.cnt[s] = { n = 1, m = m, t = tail, x = x } end
        else acc.bad = true; for _, n in ipairs(m or {}) do Q.want[n] = true end end
      end
    end
    if i == of then
      Q.part[key] = nil
      local hst = w[9]; if hst == "x" then hst = -1 else hst = tonumber(hst) end        -- (lane 87, round 2) the host's state
      if acc.bad then Q.wantKeys[key] = true; bump("incomplete") else setHost(key, acc.cnt, hst); bump("in") end
    end
  elseif sub == "D" then
    local key, nn = w[5], tonumber(w[6])
    local cur = key and Q.hostCnt[key]
    if not (cur and nn and w[7]) then if key then Q.wantKeys[key] = true end; bump("deltaLost"); return true end
    local cnt = {}; for s, e in pairs(cur) do cnt[s] = { n = e.n, m = e.m, t = e.t, x = e.x } end
    local ok, total = true, 0
    for it in w[7]:gmatch("[^;]+") do
      local sign, rest = it:match("^([%+%-])(.+)$")
      local s, m, tail, x
      if sign then s, m, tail, x = parseItem(rest) end
      if not s then ok = false; for _, n in ipairs(m or {}) do Q.want[n] = true end
      else
        local e = cnt[s]
        if not e then e = { n = 0, m = m, t = tail, x = x }; cnt[s] = e end
        e.n = e.n + (sign == "+" and 1 or -1); if e.n < 0 then ok = false end
        if e.n == 0 then cnt[s] = nil end
      end
    end
    for _, e in pairs(cnt) do total = total + e.n end
    local hst = w[8]; if hst == "x" then hst = -1 else hst = tonumber(hst) end          -- (lane 87, round 2) the host's state
    if not ok or total ~= nn then Q.wantKeys[key] = true; bump("deltaLost") else setHost(key, cnt, hst); bump("inD") end
  elseif sub == "G" then
    local key = w[5]; if key then Q.hostCnt[key] = nil; Q.hostSum[key] = nil; Q.hostN[key] = nil; dropKey(key) end
  elseif sub == "L" then
    local t = {}; for k in (w[5] or ""):gmatch("[^|]+") do if k ~= "-" then t[k] = true end end
    Q.hostStalls = t
    -- a stall of this copy that was hidden because the host lacked it, and that the host has now: its own values come
    for k in pairs(Q.stallOwn) do if t[k] then Q.stallOwn[k] = nil; Q.hostCnt[k] = nil; Q.wantKeys[k] = true end end
  elseif sub == "C" or sub == "K" then
    if C.cartStands then
      if sub == "K" then C.cartStands.snapshot(S,w[6],w[1],w[7])
      elseif w[5] == "-" and w[7] then C.cartStands.snapshot(S,w[7],w[1],w[8]) end
    end
    if sub == "K" then Q.cartHost = {} end
    Q.cartHostSeen = true
    if w[5] == "-" and sub == "C" then
      for id in (w[6] or ""):gmatch("%d+") do Q.cartHost[tonumber(id)] = nil end
    elseif w[5] and w[5] ~= "-" then
      for s in w[5]:gmatch("[^;]+") do local id, h = parseCart(s); if id then Q.cartHost[id] = h end end
    end
  end
  return true
end

-- ================================================================ session
local function fresh(S)
  if Q.S == S and Q.world == S.worlds then return end
  Q.S = S; Q.world = S.worlds
  Q.hint = {}; Q.seen = {}; Q.lens = {}; Q.stock = {}; Q.stockDue = {}; Q.goodsAt = {}; Q.keyAt = {}; Q.pri = {}; Q.low = {}; Q.order = {}; Q.B = {}; Q.job = nil
  Q.lenI = 1; Q.lenDebt = 0; Q.tLen = nil; Q.pass = 1; Q.passes = 0; Q.tRound = 0; Q.roundI = 0; Q.firstDone = false
  Q.walk = {}                                                           -- (lane 86: the look-up pass's walk, coop_walk.lua)
  Q.matsOf = {}; Q.noMesh = {}; Q.saidMat = {}; Q.nFast = 0
  Q.meshNo = Q.meshNo or {}; Q.nMesh = Q.nMesh or 0; Q.meshSaid = {}; Q.resend = {}                     -- host
  Q.hostCnt = {}; Q.hostSum = {}; Q.hostN = {}; Q.hostZ = {}; Q.part = {}; Q.meshPath = Q.meshPath or {}
  Q.hostMats = Q.hostMats or {}; Q.want = {}; Q.wantKeys = {}; Q.made = {}; Q.acts = {}                  -- friend
  Q.hostStalls = nil; Q.stallOwn = {}; Q.ghostAt = {}; Q.stallSaid = nil; Q.tStall = nil
  Q.carts = {}; Q.newCarts = {}; Q.cartComp = {}; Q.cartNames = {}; Q.standsSaid = nil; Q.tFind = nil; Q.tCart = nil
  Q.listNames = {}
  Q.hot = {}; Q.hotAt = {}; Q.flags = {}; Q.flipAt = {}; Q.hostAt = {}       -- (lane 87) hot buildings, see hotStep
  Q.keyAddr = {}; Q.addrKey = {}                                        -- (lane 87, round 3: R) key <-> its building's address
  Q.hostSt = {}; Q.hostStAt = {}                                        -- (lane 87, round 2) the host's state per picture
  Q.holdSince = {}                                                      -- (lane 87, round 3) a hold's start per building
  Q.hotFast = {}; Q.hotQ = {}; Q.hotQd = {}; Q.turn = false; Q.priT = {}
  if C.cartStands then C.cartStands.reset(S) end
  Q.cartId = {}; Q.nCart = Q.nCart or 0; Q.cartSaid = {}; Q.cartLast = {}; Q.cartKey = true              -- host
  Q.cartHost = {}; Q.cartHostSeen = false; Q.cartDraw = {}; Q.ownLast = {}; Q.ownShown = {}; Q.compHid = {}; Q.compHidA = {}   -- friend
  log("reset for world %d (%s)", S.worlds or 0, tostring(S.role))
end

local function tick(S, clock)
  if not (S and S.eng and S.p1) then return end
  fresh(S)
  if C.cartStands and S.role == "friend" then C.cartStands.tick(S,clock)
  elseif C.cartStands and C.cartStands.keepcartStep then C.cartStands.keepcartStep(S,clock) end   -- (lane 88, round 13) the host counts KEEPCART's calls
  if rawget(C, "hold") then return end
  -- the tick's own time, and whether the Lua collector ran in it (the heap shrank): a collector step lands in
  -- whatever code allocates at that moment, in any module, so a long tick with a collector step is counted apart
  local kb0, t0 = collectgarbage("count"), os.clock()
  if S.role == "host" then work(S, clock); hostCarts(S, clock)
  elseif S.role == "friend" then work(S, clock); friendCarts(S, clock) end
  local t, gc = (os.clock() - t0) * 1000, collectgarbage("count") < kb0 - 1
  local st = Q.stats
  st.ticks = (st.ticks or 0) + 1
  if gc then st.gcTicks = (st.gcTicks or 0) + 1; if t > (st.maxTickGC or 0) then st.maxTickGC = t end; if t > 8 then st.over8GC = (st.over8GC or 0) + 1 end
  else if t > (st.maxTickOwn or 0) then st.maxTickOwn = t end; if t > 8 then st.over8Own = (st.over8Own or 0) + 1 end end
end

function Q.status()
  local st = { "readFast=" .. tostring(Q.nFast or 0) }
  for k, v in pairs(Q.stats) do st[#st + 1] = k .. "=" .. (math.tointeger(v) and tostring(math.tointeger(v)) or string.format("%.1f", v)) end
  table.sort(st)
  local nh, nm, nd, nc = 0, 0, 0, 0
  for _ in pairs(Q.hostCnt or {}) do nh = nh + 1 end
  for _, l in pairs(Q.made or {}) do nm = nm + #l end
  for _ in pairs(Q.cartDraw or {}) do nd = nd + 1 end
  for _ in pairs(Q.carts or {}) do nc = nc + 1 end
  return string.format("scene %s passes=%d first=%s buildings=%d host buildings=%d made=%d acts=%d carts here=%d drawn=%d longest=[%s] finish=[%s] | %s", Q.version, Q.passes or 0,
    tostring(Q.firstDone), #(Q.order or {}), nh, nm, #(Q.acts or {}), nc, nd, tostring(Q.maxWhat), tostring(Q.maxFinishWhat), table.concat(st, " "))
end

-- (lane 59) onWorld empties the tables itself (it only marked them before, and the next tick emptied them: a host
-- line "Q G <key>" read before that tick made dropKey call the actors this module spawned in the world before)
C.register("scene", { onWorld = function(S) Q.S = nil; fresh(S) end, tick = tick, onMessage = onMessage })
return "coop_x_scene " .. Q.version .. " loaded"
