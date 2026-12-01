-- Manor Lords Co-op: the items lying on the ground on the host's word (lane 88; plug-in module "trees", message kind
-- "FT", host -> friends only). Loaded by coop_x_fields.lua (its last lines), as coop_x_values.lua. Re-loadable: state
-- in Coop.trees. Evidence: research/2026-11-10-game-probe/lanes/lane_s21_88/report.txt.
--
-- What. Every Resource actor of the world but the carts (lane 74's module draws those): felled trees and their last
-- logs (FallenTreeBP_C), heaps of stone (Resource_Stone_C), berries, fish, mushrooms, and any other Resource class.
-- Why. Each copy's villagers take from them at their own pace: a felled tree is cut up (its amt counts down, then it
-- is gone), a stone heap is mined. Probe p88c (lane 8): a felled tree lies at its standing tree's place on both
-- copies, but the amounts drift and the copy that finishes first loses the tree first: host-only stretches of up to
-- 157 s in both towns, the stone heaps of the rival town 7 s apart. Before this module (lead's run r27cf) the friend
-- kept trees the host had used up: 127 against 54.
-- How. The host tells every item: class, place (decimetres) and amt, whole when a friend asks and every 10 s, else the
-- changes. A friend, every 0.25 s, for each item of its own:
--   * the host has one of the same class within cfg.match: the host's amt is written into it (the game's own field),
--     so it never runs out before the host's;
--   * the host had one there and no longer has it (cfg.goneAfter s after the line without it came): removed (the
--     game's removeResource where the class has it, then the actor destroyed, as the game ends a used-up item);
--   * the host never had one there for cfg.neverAfter s: removed the same way.
-- An item the host has and this copy lacks (a felling that did not happen here) cannot be made by script: counted
-- ("host's items this copy lacks") and logged; see the report.
-- Every handle comes from FindAllOf in the tick it is used and is checked first; nothing is kept past the tick; one
-- removal call per actor (by address).
-- Messages (after the core's "<seq> <wallclock> "):
--   FT S <n> <key>=<amt>;...     every item of the host ("-" for none)       key = <class code>:<x>,<y>[#k] (dm)
--   FT D <key>=<amt>|-;...       the changes since the last line (- = gone)
--   FT A                         (friend -> host) send everything at the next look
--   class code: T felled tree, S stone, B berries, F fish, M mushrooms; any other: the class name
-- Switches (console only): Coop.trees.on.carry (the host sends), .remove (a friend removes), .amount (a friend writes amt).
local C = rawget(_G, "Coop")
if type(C) ~= "table" or type(C.register) ~= "function" or type(C.api) ~= "table" then return "coop_x_trees: load coop.lua first" end
local A = C.api
local valid = A.valid
local T = C.trees or {}
C.trees = T
T.version = "0.8"
T.on = T.on or {}
for k, v in pairs({ carry = true, remove = true, amount = true }) do if T.on[k] == nil then T.on[k] = v end end
-- (round 8) FELL NOW: a pending release with no felled tree here gets the game's own fall (coop_patch FELL NOW); nowEdge:
-- also the forest-edge swap; nowAfter: the wait for this copy's own stroke when one of its villagers fells that tree
-- (lane 89, after l89d: 0.25 s, was 1.0 s. The release is sent at once and every 0.2 s, so a stroke this copy's game
-- holds falls in the first; the wait only let a stroke still to come land by itself. l89d day 383: of two trees the
-- host felled within one look, the friend's FELL NOW of the second came 1.3 s after the host's word, the first 0.2 s:
-- for 1.1 s the friend showed one felled tree of the two, a count the host never had; day 439, 1.4 s)
if T.on.now == nil then T.on.now = true end
T.cfg = T.cfg or {}
for k, v in pairs({ loadedFor = 5.0, nowPerTick = 4, nowReach = 800.0, nowAfter = 0.25, nowRetry = 1.0, nowTries = 3, nowEdge = true, nowNear = 300.0, every = 0.25, hostEvery = 0.5, keyEvery = 10.0, releaseWait = 30.0, siteNear = 2000.0, siteWait = 10.0, floor = 3, neverAfterTree = 20.0, askedFor = 10.0, match = 200.0, pairMax = 1000.0, goneAfter = 0.5, neverAfter = 20.0, keep = 600.0, logEvery = 60.0, perTick = 4 }) do
  if T.cfg[k] == nil then T.cfg[k] = v end
end
T.stats = T.stats or {}
local function log(fmt, ...) A.log("trees: " .. fmt, ...) end
local function bump(k, n) T.stats[k] = (T.stats[k] or 0) + (n or 1) end
-- (round 13, the fish case of l88aq) every change of a fish amount, noted where this module meets it, with what the DLL
-- says of AMT HOLD in the same line: on the host when its look sees its game's new value ("host game"); on a friend when
-- the module writes the host's value ("written", with how old the host's change is) or when this copy's own game changed
-- it between two looks ("THIS COPY'S GAME": with the hold on that is a writer the hold does not cover). cfg.fishNote = false: off.
local function isFish(c) c = tostring(c or ""); return c == "F" or c:find("Fish", 1, true) ~= nil or c:find("Eel", 1, true) ~= nil end
local function fishNote(e, how, from, to, extra)
  if T.cfg and T.cfg.fishNote == false then return end
  bump("fish_" .. how:gsub("[^%w]", "_"))
  log("FISH %s %s: %s -> %s%s (AMT HOLD the DLL says %s)", how, tostring(e.key), tostring(from), tostring(to), extra or "", tostring(T.amtOn))
end
-- (lane 89, round 11) FISH LEFT's line (a friend's fish item gone from its list): the host's item of that key, this
-- module's removal of it, the units within 40 m (unit id, role, first task) and the buildings within 60 m (type@place),
-- nearest first, at most 8 each. Reading only; every array read below its length.
function T.fishLeft(S, k, a, clock)
  local x, y = tostring(k):match("^[^:]+:(%-?%d+),(%-?%d+)"); x, y = (tonumber(x) or 0) * 10, (tonumber(y) or 0) * 10
  local h = T.host and T.host[k]
  local hs = h and string.format("the host's item of this key amt %s%s", tostring(h.amt), (T.hostNow and T.hostNow[k]) and "" or string.format(" (gone on the host %.1f s ago)", clock - (h.goneT or clock))) or "the host has no item of this key"
  local rm = T.fishRemoved and T.fishRemoved[k]
  local function near(arr, r, one)
    local out = {}; local n = #arr
    for i = 1, n do
      local o = A.un(arr[i])
      if valid(o) then local okE, d, s = pcall(one, o); if okE and d and d < r then out[#out + 1] = { d = d, s = s } end end
    end
    table.sort(out, function(p, q) return p.d < q.d end)
    local t = {}; for i = 1, math.min(8, #out) do t[#t + 1] = out[i].s end
    return #out > 0 and (table.concat(t, ", ") .. (#out > 8 and string.format(" (+%d)", #out - 8) or "")) or "none"
  end
  local us = near(S.eng.unitArr, 4000, function(u)
    local q = u.realPos; local d = math.sqrt((q.X - x) ^ 2 + (q.Y - y) ^ 2)
    local tt = "-"; pcall(function() local ts = u.Tasks; if #ts > 0 then tt = tostring(ts[1].Type) end end)
    return d, string.format("u%s r%s t%s %.0f m", tostring(u.UniqueID), tostring(u.currentUnitRole), tt, d / 100)
  end)
  local bs = near(S.eng.buildingArr, 6000, function(b)
    local l = b:K2_GetActorLocation(); local d = math.sqrt((l.X - x) ^ 2 + (l.Y - y) ^ 2)
    return d, string.format("%s@%d,%d %.0f m", tostring(A.btype and A.btype(b) or "?"), math.floor(l.X / 10 + 0.5), math.floor(l.Y / 10 + 0.5), d / 100)
  end)
  return string.format("its last amount here %s; %s; %s; units within 40 m: %s; buildings within 60 m: %s", tostring(a), hs,
    rm and string.format("removed by this module %.2f s ago", clock - rm) or "no line of this module removed it", us, bs)
end
local CODE = { FallenTreeBP_C = "T", Resource_Stone_C = "S", Resource_Berries_C = "B", Resource_Fish_C = "F", Resource_Mushrooms_C = "M" }

-- an item that is in the game: valid and not destroyed (a destroyed actor reads valid until the engine's next garbage
-- collection, up to a minute later: run l88a; run p88a: the reflected bActorIsBeingDestroyed told 7 of 7 apart, the
-- call IsActorBeingDestroyed none)
local function liveItem(r)
  if not valid(r) then return false end
  local ok, d = pcall(function() return r.bActorIsBeingDestroyed end)
  if ok and type(d) == "boolean" then T.canTell = true else T.cantTell = (T.cantTell or 0) + 1 end
  return not (ok and d == true)
end
T.liveTree = liveItem
-- this copy's items: list of { r = handle (this tick only), c = class code, x, y (cm), amt, key }
-- (round 2, l88g: the module cost the host 2.7 to 5 ms a frame) an item's class and place do not change while it lies:
-- they are kept by its address (plain values, no handle; the handle is taken from FindAllOf in each look and checked)
-- and read again only for an address not seen in the last look (a new item, or one at a reused address)
local toLog, toTree   -- (round 9, 10; set below)
-- (round 10, L88c) only an object of class StaticMesh may be handed to SetStaticMesh (the game's own entry checks nothing)
local function isMesh(o)
  local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
  return ok and n == "StaticMesh"
end
-- (round 11) the wide check's rr count as coop_world.lua counts it (every live Resource by class, a retired cart at 0,0
-- left out, the three cart classes always), from this look's scan: T.rrCounts
local RR_CARTS = { "Resource_Handcart_C", "Resource_BigCart_C", "Resource_TimberCart_C" }
local function items()
  local t, seen = {}, {}
  local rr = {}; for _, n in ipairs(RR_CARTS) do rr[n] = 0 end
  local known, nextKnown = T.known or {}, {}
  for _, r in ipairs(FindAllOf("Resource") or {}) do
    if liveItem(r) then
      local okA0, ad = pcall(function() return r:GetAddress() end)
      -- (lane 88, round 18; l83r36a's class: an address is not a name) the kept class and place are this object's only
      -- when its engine name is the one kept with them: an item freed and another put into its memory between two
      -- looks would else keep the first one's class and place
      local okN, nm = pcall(function() return r:GetFName():ToString() end)
      if not okN then nm = nil end
      local kn = okA0 and known[ad]
      if kn and kn.nm ~= nm then kn = nil; T.reusedAddr = (T.reusedAddr or 0) + 1 end
      local okC, cn, ok, l = true, kn and kn.cn, true, kn and kn.l
      if not kn then
        okC, cn = pcall(function() return r:GetClass():GetFName():ToString() end)
        ok, l = pcall(function() local v = r:K2_GetActorLocation(); return { X = v.X, Y = v.Y } end)
      end
      -- (round 3, p88f) a felled tree is NOT kept: read at first sight it is still falling (its place moves) and it stayed
      -- filed under a wrong place: removed as "gone" while the host had it. Felled trees (about 100) are read at every
      -- look; the many berries, fish, mushrooms and stones keep their kept class and place.
      if okA0 and okC and type(cn) == "string" and ok and l and cn ~= "FallenTreeBP_C" then nextKnown[ad] = { cn = cn, l = l, nm = nm } end
      -- (round 11) the rr count (a cart's place read live: a retired cart lies at 0,0)
      if okC and type(cn) == "string" then
        local n = cn:gsub("[%s;|]", "_")
        local retired = false
        if n:find("Cart", 1, true) or n:find("cart", 1, true) then pcall(function() local v = r:K2_GetActorLocation(); retired = math.abs(v.X) + math.abs(v.Y) <= 100 end) end
        if not retired then rr[n] = (rr[n] or 0) + 1 end
      end
      if okC and type(cn) == "string" and not cn:lower():find("cart") then
        if ok and l then
          local okA, amt = pcall(function() return r.amt end)
          local c = CODE[cn] or cn
          local st
          if cn == "FallenTreeBP_C" then                     -- (round 8) the standing tree's place (the same on every copy)
            local okS, sx, sy = pcall(function() local tr = r.TreeFallingInitialTransform; return tr.Translation.X, tr.Translation.Y end)
            if okS and type(sx) == "number" and (math.abs(sx) > 1 or math.abs(sy) > 1) then st = { x = sx, y = sy } end
          end
          -- (round 8, l88t) a felled tree is known by its standing place, not where it lies: two trees lying 19 cm apart
          -- were paired the wrong way round (host A with friend B), and the friend's A went only by the 20 s rule
          local px, py = st and st.x or l.X, st and st.y or l.Y
          -- (l88u, then taken back: the standing place is not saved, so after a join or resync a friend's trees felled before
          -- the load have none; the exact-key rule below covers the log that claimed a host tree; a felled tree lies at its standing place)
          -- (no L class: a tree felled before a join or resync has no standing place on the friend after its load)
          local k = string.format("%s:%d,%d", c, math.floor(px / 10 + 0.5), math.floor(py / 10 + 0.5))
          local base, j = k, 1
          while seen[k] do j = j + 1; k = base .. "#" .. j end
          seen[k] = true
          local ty
          if c == "T" then local okT, v = pcall(function() return r.Type end); if okT and type(v) == "number" then ty = math.floor(v) end end
          t[#t + 1] = { r = r, ad = okA0 and ad or nil, c = c, x = px, y = py, amt = (okA and type(amt) == "number") and math.floor(amt) or nil, key = k, st = st, ty = ty }
        end
      end
    end
  end
  T.known = nextKnown
  T.rrCounts = rr
  return t
end
T.items = items

-- ---------------------------------------------------------------- host
-- (round 7, the l88o crash: the host's game placed a rival site over three felled trees and cleared them; the friend's
-- module destroyed its three 0.16 s later; the people module made the site on the friend 0.6 s after that; the friend
-- crashed 1.5 s later) the host tells an item that went within cfg.siteNear of a building site new since its last two
-- looks as "gone under a site" (=-S); a friend then leaves it for cfg.siteWait s, so its own placement of that site
-- clears it, as the host's did; only after that is it removed as before.
local function newSites(S)
  local cur, list = {}, {}
  pcall(function()
    local arr = S.eng.buildingArr; local n = #arr
    for i = 1, n do
      local b = A.un and A.un(arr[i]) or arr[i]
      if valid(b) then
        local okC, built = pcall(function() return b:IsConstructed() end)
        if okC and built == false then
          local okA, a = pcall(function() return b:GetAddress() end)
          if okA and a then
            cur[a] = true
            if not (T.sites and T.sites[a]) and not (T.sites2 and T.sites2[a]) and T.sites then
              local okL, l = pcall(function() return b:K2_GetActorLocation() end)
              if okL and l then list[#list + 1] = { x = l.X, y = l.Y } end
            end
          end
        end
      end
    end
  end)
  T.sites2 = T.sites; T.sites = cur
  return list
end
local function underSite(k, sites)
  local x, y = k:match(":(%-?%d+),(%-?%d+)"); if not x then return false end
  x, y = tonumber(x) * 10, tonumber(y) * 10
  local r2 = T.cfg.siteNear * T.cfg.siteNear
  for _, s0 in ipairs(sites) do if (s0.x - x) ^ 2 + (s0.y - y) ^ 2 <= r2 then return true end end
  return false
end
-- (round 11) the timing proof's dated rr rows from this look's scan (a test tool: W.cfg.proof is off for players), on
-- both copies: the host's are its history for a friend's watch, a friend's its own series
local function noteRR()
  local W = rawget(C, "world")
  if not (W and W.cfg and W.cfg.proof and W.proofNoteWorld and T.rrCounts) then return end
  local n = 0
  for cls, c in pairs(T.rrCounts) do if pcall(W.proofNoteWorld, "rr", cls, tostring(c)) then n = n + 1 end end
  bump("rrNotes", n)
end
local function hostTick(S, clock)
  if not T.on.carry then return end
  local now = {}
  local il = items(); T.lastItems = il
  noteRR()
  -- (round 9) a felled tree's value carries its type ("amt/type"); a log (16) also its owner's key ("amt/16/owner"): a
  -- friend turns its tree into a log on this word (AMT HOLD: its own game no longer does)
  T.fishLast = T.fishLast or {}
  for _, e in ipairs(il) do
    local v = e.amt and tostring(e.amt) or "?"
    if isFish(e.c) and e.amt then
      local was = T.fishLast[e.key]
      if was and was ~= e.amt then fishNote(e, "host game", was, e.amt) end
      T.fishLast[e.key] = e.amt
    end
    if e.c == "T" and e.ty then
      v = v .. "/" .. e.ty
      -- (round 10) every felled tree's owner (a friend that turns its log back into the host's tree needs it), and a
      -- log's height: the game drops a log it makes to the ground (a trace), so the friend's log takes the host's
      local okB, bk = pcall(function() local b = e.r.belongsTo; if valid(b) then local l = b:K2_GetActorLocation(); return string.format("%d:%d:%d", A.btype(b), math.floor(l.X + 0.5), math.floor(l.Y + 0.5)) end end)
      v = v .. "/" .. ((okB and bk) or "-")
      if e.ty == 16 then
        local okZ, z = pcall(function() return e.r:K2_GetActorLocation().Z end)
        if okZ and type(z) == "number" then v = v .. "/" .. math.floor(z + 0.5) end
      end
    end
    now[e.key] = v
  end
  local sites = newSites(S)
  -- (round 8, FELL HOLD) the standing place of every felled tree new since the last look, at once: a friend's tree falls
  -- only on this word while its strokes are held (coop_patch FELL HOLD)
  -- (FELL NOW) each with the felled tree's type, amount and owner (the building's key, ":" for ","), read in this look
  local stand, byStand = {}, {}
  for _, e in ipairs(T.lastItems or {}) do if e.st then local k = string.format("%.0f,%.0f", e.st.x, e.st.y); stand[k] = true; byStand[k] = e end end
  T.lastItems = nil
  if T.standPrev then
    local nw = {}
    for k in pairs(stand) do
      if not T.standPrev[k] then
        local e = byStand[k]
        local okT, ty = pcall(function() return e.r.Type end)
        local okB, bk = pcall(function() local b = e.r.belongsTo; if valid(b) then local l = b:K2_GetActorLocation(); return string.format("%d:%d:%d", A.btype(b), math.floor(l.X + 0.5), math.floor(l.Y + 0.5)) end end)
        nw[#nw + 1] = string.format("%s/%d/%d/%s", k, (okT and type(ty) == "number") and ty or -1, e.amt or -1, (okB and bk) or "-")
      end
    end
    if #nw > 0 then table.sort(nw); A.send("FT F " .. table.concat(nw, ";")); bump("sentFell", #nw) end
  end
  T.standPrev = stand
  -- the items gone under a new site go out first, as changes, whatever else this look sends
  if T.sentMap and #sites > 0 then
    local sp = {}
    for k in pairs(T.sentMap) do if now[k] == nil and underSite(k, sites) then sp[#sp + 1] = k .. "=-S" end end
    if #sp > 0 then
      table.sort(sp); A.send("FT D " .. table.concat(sp, ";")); bump("sentUnderSite", #sp)
      for _, e in ipairs(sp) do T.sentMap[e:match("^(.-)=")] = nil end
    end
  end
  local whole = T.wantAll or not T.sentMap or clock - (T.sentT or -99) >= T.cfg.keyEvery
  if whole then
    local parts = {}
    for k, a in pairs(now) do parts[#parts + 1] = k .. "=" .. a end
    table.sort(parts)
    A.send(string.format("FT S %d %s", #parts, #parts > 0 and table.concat(parts, ";") or "-")); bump("sentWhole")
    T.sentMap = now; T.sentT = clock; T.wantAll = nil
    return
  end
  local parts = {}
  for k, a in pairs(now) do if T.sentMap[k] ~= a then parts[#parts + 1] = k .. "=" .. a end end
  for k in pairs(T.sentMap) do if now[k] == nil then parts[#parts + 1] = k .. "=-" end end
  if #parts > 0 then table.sort(parts); A.send("FT D " .. table.concat(parts, ";")); bump("sentChanges"); T.sentMap = now end
  -- (lane 89, round 10: l89u day 398, the second felled-tree shape: the host's count did not move at a gone line of a
  -- log the friend then removed) while the check's timing proof runs, the host's felled-tree and log changes of this
  -- look in its own log, with its FallenTreeBP_C count: "trees: host T <count> <key>=<value|->;..." (read only)
  local W = rawget(C, "world")
  if #parts > 0 and W and W.cfg and W.cfg.proof and T.on.hostTrace ~= false then
    local tp = {}; for _, p in ipairs(parts) do if p:sub(1, 2) == "T:" then tp[#tp + 1] = p end end
    if #tp > 0 then log("host T %s %s", tostring(T.rrCounts and T.rrCounts.FallenTreeBP_C), table.concat(tp, ";"):sub(1, 900)); bump("hostTrace") end
  end
end

-- ---------------------------------------------------------------- friend
-- the host's items: T.host[key] = { c, x, y, amt, last, goneT }; T.hostNow[key] = true while on the host's list
local function hostItem(k, a, now)
  local c, x, y = k:match("^([^:]+):(%-?%d+),(%-?%d+)")
  if not c then return end
  local h = T.host[k]
  if not h then
    h = { k = k, c = c, x = tonumber(x) * 10, y = tonumber(y) * 10 }; T.host[k] = h
    -- the index: class -> cell (cfg.match wide) -> keys
    local cs = T.cfg.match
    local cell = string.format("%d,%d", math.floor(h.x / cs), math.floor(h.y / cs))
    T.grid = T.grid or {}; T.grid[c] = T.grid[c] or {}; T.grid[c][cell] = T.grid[c][cell] or {}
    T.grid[c][cell][k] = true
  end
  local am, ty, bk, z = tostring(a):match("^([^/]*)/?([^/]*)/?([^/]*)/?(.*)$")
  local am0 = h.amt
  h.amt = tonumber(am); h.ty = tonumber(ty); if h.amt ~= am0 then h.amtT = now end h.bk = (bk ~= "" and bk ~= "-") and bk or nil; h.z = tonumber(z)
  h.last = now; h.goneT = nil; h.site = nil
  T.hostNow[k] = true
end
local function onHostLine(w)
  local now = os.clock()
  T.host = T.host or {}
  if w[4] == "S" then
    local cur = {}
    T.hostNow = {}
    if w[6] and w[6] ~= "-" then for k, a in w[6]:gmatch("([^;=]+)=([^;]+)") do hostItem(k, a, now); cur[k] = true end end
    for k, h in pairs(T.host) do if not cur[k] and not h.goneT then h.goneT = now end end
    if T.afterLoad and not T.hostWhole then T.firstWholeT = os.clock(); T.afterLoad = nil end
    T.hostWhole = true
  elseif w[4] == "D" and T.hostWhole then
    for k, a in (w[5] or ""):gmatch("([^;=]+)=([^;]+)") do
      if a == "-" or a == "-S" then
        local h = T.host[k]; if h and not h.goneT then h.goneT = now end; T.hostNow[k] = nil
        if h and a == "-S" then h.site = now end                -- (round 7) gone under a new site on the host
      else hostItem(k, a, now) end
    end
  end
  T.hostT = now; T.lastHostT = now   -- (round 10: lastHostT is kept across worlds)
  for k, h in pairs(T.host) do
    if now - (h.last or now) > T.cfg.keep then
      T.host[k] = nil; T.hostNow[k] = nil
      local cs = T.cfg.match; local g = T.grid and T.grid[h.c]
      local cell = g and g[string.format("%d,%d", math.floor(h.x / cs), math.floor(h.y / cs))]
      if cell then cell[k] = nil end
    end
  end
end
T.onHostList = onHostLine

-- the host's items of class c within cfg.match of (x, y): the nearest one on the host's list now, else the nearest one
-- the host had
local function hostNear(c, x, y)
  local cur, cd, old, od = nil, nil, nil, nil
  local m2 = T.cfg.match * T.cfg.match
  local g = T.grid and T.grid[c]; if not g then return nil, nil end
  local cs = T.cfg.match; local gx, gy = math.floor(x / cs), math.floor(y / cs)
  for dx = -1, 1 do for dy = -1, 1 do
    local cell = g[string.format("%d,%d", gx + dx, gy + dy)]
    if cell then
      for k in pairs(cell) do
        local h = T.host[k]
        if h then
          local d = (h.x - x) ^ 2 + (h.y - y) ^ 2
          if d <= m2 then
            if T.hostNow[k] then if not cd or d < cd then cur, cd = h, d end
            elseif not od or d < od then old, od = h, d end
          end
        end
      end
    end
  end end
  return cur, old
end

local function removeItem(e)
  local okR = pcall(function() e.r:removeResource() end)              -- the game's own (felled trees have it)
  local okD, err = pcall(function() e.r:K2_DestroyActor() end)
  return okD, err, okR
end

local function busy() return rawget(C, "hold") or (C.join and C.join.state) end
-- (round 8) FELL HOLD on while this copy follows the host's felled trees; out while the host is quiet, during a join, a
-- resync or a load, or with the module switched off (then this copy's own strokes fell trees again)
local function holdWanted(S)
  return T.on.hold ~= false and T.on.carry ~= false and T.hostNow ~= nil and not busy() and os.clock() - (T.hostT or -99) <= 3 * T.cfg.keyEvery
end
local function setHold(on)
  local P = rawget(C, "patch"); if not (P and P.fellHold) then return end
  local ok, r = pcall(P.fellHold, on)
  if ok and r and on ~= T.holdOn then T.holdOn = on; log("FELL HOLD %s (this copy's felling strokes %s)", on and "on" or "off", on and "wear no tree down: trees fall on the host's word" or "fell trees again") end
end
-- (FELL NOW) this copy's villagers of a region, read in this tick: the first one whose task fells the tree at x, y (within
-- cfg.nowNear), and every live one (the stand-in feller); never a handle of an earlier tick
local function villagers(rg, x, y)
  local felling, all = nil, {}
  local wf = select(2, pcall(function() return rg.workerFamilies end))
  if not wf then return nil, all end
  local nf = #wf
  for f = 1, nf do
    local okM, m = pcall(function() return wf[f].familyMembers end)
    if okM and m then
      local nm = #m
      for j = 1, nm do
        local u = A.un(m[j])
        local okU, use = pcall(function() return valid(u) and u.bActorIsBeingDestroyed ~= true and u.dead ~= true end)
        if okU and use then
          all[#all + 1] = u
          if not felling then
            pcall(function()
              local ts = u.Tasks
              if #ts > 0 then
                local t = ts[1]
                if tonumber(t.Type) == 3 then
                  local l = t.targetEntityLocation
                  -- (n88a) only a feller within reach of its tree (its realPos; the actor's place lags) can strike soon
                  if (l.X - x) ^ 2 + (l.Y - y) ^ 2 <= T.cfg.nowNear ^ 2 then
                    local p = u.realPos
                    if (p.X - x) ^ 2 + (p.Y - y) ^ 2 <= T.cfg.nowReach ^ 2 then felling = u end
                  end
                end
              end
            end)
          end
        end
      end
    end
  end
  return felling, all
end
-- the friend's building with the host's key (FT F's owner), read in this tick
local function buildingByKey(S, bk)
  local bs = S.eng.buildingArr
  local n = #bs
  for i = 1, n do
    local b = A.un(bs[i])
    if valid(b) then
      local ok, k = pcall(function() local l = b:K2_GetActorLocation(); return string.format("%d:%d:%d", A.btype(b), math.floor(l.X + 0.5), math.floor(l.Y + 0.5)) end)
      if ok and k == bk then return b end
    end
  end
  return nil
end
-- (lane 89, round 5) a host felling whose word came here at or before time t and has not landed here yet (T.release)
local function fallPendingBefore(t)
  local R = T.release; if not R then return false end
  for _, r in pairs(R) do if r.t0 and r.t0 <= t then return true end end
  return false
end
-- FELL NOW for one pending release (the tree still stands here): the felling villager of this copy when there is one,
-- else another villager of the tree's region (else of the first region with one); a try every cfg.nowRetry s, at most
-- cfg.nowTries, each with the next stand-in. (lane 89, round 9) force: no wait for this copy's own stroke (a log the host
-- took away waits on this felling: both go in this tick, see fellPendingNow). Returns true when FELL NOW was sent.
local function fellNow(S, r, rg, P, now, force, cap)
  if T.on.now == false or not P.fellNow or (r.tries or 0) >= T.cfg.nowTries then return end
  if r.nowT and now - r.nowT < T.cfg.nowRetry then return end
  if (T.nowN or 0) >= (cap or T.cfg.nowPerTick) then return end      -- at most cfg.nowPerTick calls a tick (each P.fellNow is its own native tick)
  local felling, all = villagers(rg, r.x, r.y)
  if felling and not r.waited then r.waited = now end
  if not force and felling and now - r.waited < T.cfg.nowAfter and not r.nowT then return end   -- this copy's own stroke may land first
  if #all == 0 then
    local regs = S.eng.regions
    local n = #regs
    for i = 1, n do local o = A.un(regs[i]); if valid(o) then local _, a2 = villagers(o, r.x, r.y); if #a2 > 0 then all = a2; break end end end
  end
  local u
  if felling and (r.tries or 0) == 0 then u = felling; r.usedFelling = true    -- the first try: this copy's own feller
  else u = all[(((r.tries or 0) - (r.usedFelling and 1 or 0)) % math.max(#all, 1)) + 1] end   -- then the others in turn
  if not u then bump("now_nounit"); r.tries = T.cfg.nowTries; return end
  local ok, ua, ea, ra = pcall(function() return u:GetAddress(), S.eng:GetAddress(), rg:GetAddress() end)
  if not ok then bump("errors"); return end
  r.nowT = now; r.tries = (r.tries or 0) + 1; T.nowN = (T.nowN or 0) + 1
  local sent = P.fellNow(ra, r.x, r.y, ua, ea, r.ty, r.am, T.cfg.nowEdge == true)
  bump(sent and (felling and "now_sent_felling" or "now_sent") or "now_unavailable")
  log("FELL NOW at %.0f,%.0f (try %d, %.1f s after the host's word): %s %X, type %s amt %s: %s%s", r.x, r.y, r.tries, now - r.t0,
    u == felling and "this copy's feller" or "a stand-in", ua, tostring(r.ty), tostring(r.am), sent and "sent" or "FELL NOW unavailable",
    force and " (a log the host took away waits on it)" or "")
  return sent
end
-- (lane 89, round 9) the felled tree standing for place x, y here now: a fresh look (FELL NOW spawns it in its call)
local function fallenAt(x, y)
  for _, a in ipairs(FindAllOf("FallenTreeBP_C") or {}) do
    if liveItem(a) then
      local okS, sx, sy = pcall(function() local tr = a.TreeFallingInitialTransform; return tr.Translation.X, tr.Translation.Y end)
      if okS and type(sx) == "number" and type(sy) == "number" and (sx - x) ^ 2 + (sy - y) ^ 2 <= 100 * 100 then return a end
    end
  end
  return nil
end
-- a release whose felled tree stands here (actor: that tree, this tick): done; the owner as the host has it (FELL NOW
-- cleared it; this copy's own fall set this copy's feller's workplace)
local function landed(S, k, r, actor, counter)
  T.release[k] = nil; bump(counter or (r.nowT and "release_done_now" or "release_done"))
  if r.nowT and r.bk and r.bk ~= "-" then
    local okB, b = pcall(buildingByKey, S, r.bk)
    if okB and b then local okW = pcall(function() actor.belongsTo = b end); bump(okW and "now_owner" or "errors") else bump("now_owner_missing") end
  end
end
-- (lane 89, round 9) BOTH IN ONE TICK. l89s day 357 and l89t day 374: the host took a log away and felled a tree within
-- one of its looks (its count 49 -> 48 -> 49 within 80 ms, or no step seen); its line carried both; here the log waited
-- for the felling (round 5's rule) and the felling came first: 50 (l89s, 0.3 s) or 49 (l89t, 0.5 s), counts the host
-- did not have then. A log the host took away that waits on a felling: each felling whose word came at or before the
-- taking-away and has not landed here is made to land NOW (FELL NOW, the game's fall in the call; no wait for this
-- copy's own stroke), then the log goes in the same tick: the count never shows the step between. A felling that does
-- not land keeps round 5's wait (cfg.goneFallWait). Off: Coop.trees.on.goneFellNow = false (round 5's wait alone).
local function fellPendingNow(S, t)
  local R = T.release; if not R then return end
  local P = rawget(C, "patch")
  local now = os.clock()
  for k, r in pairs(R) do
    if r.t0 and r.t0 <= t then
      local a = fallenAt(r.x, r.y)
      if not a and P and P.fellNow then
        local ok, rg = pcall(function() local o = S.eng:getRegionByPos({ X = r.x, Y = r.y, Z = 0.0 }, false); if valid(o) then return o end end)
        if ok and rg then
          local okN, sent = pcall(fellNow, S, r, rg, P, now, true)
          if not okN then bump("errors"); T.lastErr = "now (together): " .. tostring(sent)
          elseif sent then a = fallenAt(r.x, r.y); bump(a and "fellTogetherLanded" or "fellTogetherNotYet") end
        end
      end
      if a then landed(S, k, r, a, "release_done_together") end
    end
  end
end
-- (lane 89, round 12) FELL WITH ITS ITEM. A host look sends its new felled trees' standing places (FT F) and its
-- changes (FT D: the new tree's item, the logs it took away) in one send (l89x: 131 of 136 FT F with that FT D in the
-- same tick). l82n1 day 411: the host's look at 821.714 felled a tree and took a log away (its 0.2 s rr reads 49 before
-- and after); here the felling's word was read at about 822.11 and the line without the log at about 822.42, so the
-- felling landed (FELL NOW, 822.413) before the log's word was here: 50 for 0.41 s, a count the host never had. A
-- release lands (FELL, FELL NOW) only once the host's list names the felled tree's item at its standing place (the
-- FT D of that look: a log it took away is then known too, and round 9's rule puts both in one tick), at most
-- cfg.itemWait s after the word. Off: Coop.trees.on.fellWithItem = false (as before).
local function hostItemAt(x, y)
  local g = T.grid and T.grid.T; if not (g and T.hostNow) then return false end
  local cs = T.cfg.match; local gx, gy = math.floor(x / cs), math.floor(y / cs)
  for dx = -1, 1 do for dy = -1, 1 do
    local cell = g[string.format("%d,%d", gx + dx, gy + dy)]
    if cell then for k in pairs(cell) do local h = T.host and T.host[k]; if h and T.hostNow[k] and (h.x - x) ^ 2 + (h.y - y) ^ 2 <= 100 * 100 then return true end end end
  end end
  return false
end
-- the host's new felled trees (FT F): FELL for each standing place every 0.2 s until a felled tree stands for it here;
-- (round 8) and FELL NOW when this copy's own stroke does not land
-- (lane 89, round 17, item 3; lane 82's l82s1 day 428, l89ai days 361 and 445, rr FallenTreeBP_C) ONE HOST LOOK'S TREES
-- IN ONE PASS. A host look that finds two trees new since the last sends both standing places in one FT F (its count
-- goes 53 -> 55); here each tree landed by itself: the first by this copy's own stroke, the second by FELL NOW 0.7 s
-- later (l82s1 day 428: 54 for that long; l89ai day 361: 39 while the host had 40 and 41; day 445: 33 while the host had
-- 34): a count the host did not have. The releases of one FT F line are one group (r.grp); in a group of two or more,
-- none waits for this copy's own stroke (FELL NOW at once, as the game's own fall, at the first pass the host's item of
-- the tree is known), and when one has landed the others of the group land in the same pass. A tree alone in its line
-- is as before. Off: Coop.trees.on.groupFell = false.
local function groupOf(r) return T.on.groupFell ~= false and r.grp ~= nil and (r.grpN or 1) >= 2 end
local function releases(S, list)
  local R = T.release; if not R then return end
  T.nowN = 0
  local now = os.clock()
  local here = {}
  for _, e in ipairs(list) do if e.st then here[#here + 1] = e end end
  local P = rawget(C, "patch")
  local landedGrp = {}                                          -- groups with a tree landed in this pass
  local grpPass = {}                                            -- ... and how many of each landed in this pass
  local function grpLand(r) if r.grp then grpPass[r.grp] = (grpPass[r.grp] or 0) + 1 end end
  local function regionOf(r)
    local ok, rg = pcall(function() local o = S.eng:getRegionByPos({ X = r.x, Y = r.y, Z = 0.0 }, false); if valid(o) then return o end end)
    return ok and rg or nil
  end
  -- FELL NOW for one group member in this pass; landed when its felled tree stands here right after the call
  local function groupNow(k, r, rg)
    local okN, sent = pcall(fellNow, S, r, rg, P, now, true, math.min(8, math.max(T.cfg.nowPerTick, r.grpN or 1)))
    if not okN then bump("errors"); T.lastErr = "now (group): " .. tostring(sent); return end
    if sent then
      local a = fallenAt(r.x, r.y)
      if a then bump("groupFell"); landed(S, k, r, a, "release_done_group"); landedGrp[r.grp] = true; grpLand(r) end
    end
  end
  for k, r in pairs(R) do
    local done = nil
    for _, e in ipairs(here) do if (e.st.x - r.x) ^ 2 + (e.st.y - r.y) ^ 2 <= 100 * 100 then done = e; break end end
    if done then
      landed(S, k, r, done.r)
      if groupOf(r) then landedGrp[r.grp] = true; grpLand(r) end
    elseif now - r.t0 > T.cfg.releaseWait then
      R[k] = nil; bump("release_timeout")
      local J = rawget(C, "jobs"); local at = "?"
      if J and J.atPlace then local ok, s = pcall(J.atPlace, r.x, r.y, 300.0); at = ok and s or ("error " .. tostring(s)) end
      log("release timeout at %.0f,%.0f after %.0f s, %d FELL sent; the board here: %s", r.x, r.y, now - r.t0, r.sent or 0, at)
    elseif T.on.fellWithItem ~= false and not r.item and now - r.t0 < (T.cfg.itemWait or 1.0) and not hostItemAt(r.x, r.y) then
      bump("fellWaitItem")                                -- (lane 89, round 12) FELL WITH ITS ITEM
    elseif now - (r.tl or -99) >= 0.2 and P and P.fell then
      if not r.item then r.item = true; if now - r.t0 >= 0.05 then bump("fellItemLate") end end
      r.tl = now
      local ok, rg = pcall(function() local o = S.eng:getRegionByPos({ X = r.x, Y = r.y, Z = 0.0 }, false); if valid(o) then return o end end)
      if ok and rg then
        local okA, a = pcall(function() return rg:GetAddress() end)
        if okA and a then pcall(P.fell, a, r.x, r.y); bump("release_sent"); r.sent = (r.sent or 0) + 1 end
        if groupOf(r) then groupNow(k, r, rg)                   -- (lane 89, round 17, item 3) no wait for the own stroke
        else
          local okN, er = pcall(fellNow, S, r, rg, P, now)
          if not okN then bump("errors"); T.lastErr = "now: " .. tostring(er) end
        end
      end
    end
  end
  -- (lane 89, round 17, item 3) the others of a group that landed a tree in this pass land now too (their item must be known)
  if next(landedGrp) then
    for k, r in pairs(R) do
      if groupOf(r) and landedGrp[r.grp] and now - r.t0 <= T.cfg.releaseWait then
        local known = T.on.fellWithItem == false or r.item or now - r.t0 >= (T.cfg.itemWait or 1.0) or hostItemAt(r.x, r.y)
        if known then
          local a = fallenAt(r.x, r.y)
          if a then landed(S, k, r, a, "release_done_group"); grpLand(r)
          else local rg = regionOf(r); if rg then groupNow(k, r, rg) end end
        end
      end
    end
  end
  for g, n in pairs(grpPass) do
    if n >= 2 then
      bump("groupPass")
      T.groupSaid = (T.groupSaid or 0) + 1
      if T.groupSaid <= 20 then log("one host look's trees: %d of the group landed in one pass", n) end
    end
  end
end
-- (round 9) the host's felled tree became a log (the game's own conversion at its last take, 4dca148..47b): this copy's tree
-- of the same key the same way (its own game no longer converts under AMT HOLD): the log's mesh and material, upright, unit
-- scale, Type 16 and amount 1, the host's owner and that owner's region, then the game's storage-cache add (AMT CACHE)
-- so that this copy's gatherers find it. Returns nil, or why it stopped (the tree then stays as it is, counted).
toLog = function(S, e, h)
  local mesh = S.eng.SM_storage_log
  if not valid(mesh) then return "no log mesh" end
  if not isMesh(mesh) then return "the log mesh is not a StaticMesh" end
  local smc = e.r.StaticMeshComponent
  if not valid(smc) then return "no mesh component" end
  smc:SetStaticMesh(mesh)
  pcall(function() smc:SetMaterial(0, mesh:GetMaterial(0)) end)
  pcall(function() e.r:K2_SetActorRotation({ Pitch = 0, Yaw = 0, Roll = 0 }, false) end)
  pcall(function() smc:SetWorldScale3D({ X = 1, Y = 1, Z = 1 }) end)
  e.r.Type = 16; e.r.amt = 1; e.ty = 16; e.amt = 1
  -- (round 10) on the ground as the host's log (the game traces a made log down to the ground)
  if h.z then pcall(function() local l = e.r:K2_GetActorLocation(); e.r:K2_SetActorLocation({ X = l.X, Y = l.Y, Z = h.z }, false, {}, true) end) end
  local b = h.bk and buildingByKey(S, h.bk)
  local rg
  if b then
    e.r.belongsTo = b
    local okR, x = pcall(function() return b:GetRegion() end); if okR and valid(x) then rg = x end
  end
  if not rg then local okR, x = pcall(function() return S.eng:getRegionByPos({ X = e.x, Y = e.y, Z = 0.0 }, false) end); if okR and valid(x) then rg = x end end
  if not rg then return "no region" end
  e.r.Region = rg
  local P = rawget(C, "patch")
  if not (P and P.amtCache) then return "no AMT CACHE" end
  local okA, ra, ea = pcall(function() return rg:GetAddress(), e.r:GetAddress() end)
  if not okA or not P.amtCache(ra, ea) then return "AMT CACHE unavailable" end
  log("%s: the host's felled tree is a log now: this copy's turned into one (owner %s)", e.key, tostring(h.bk))
  return nil
end
T.toLog = function(S, e, h) return toLog(S, e, h) end   -- (for the one-copy probe: probes/tolog_probe.lua)
-- (round 10) a log of this copy back into the host's felled tree: the felled tree's own mesh (TreeFallingStaticMesh) and
-- its material, the place and turn it lay in (TreeFallingToppledTransform), the host's type, amount, cut look and owner,
-- then the game's storage-cache add (the cached log becomes the tree again). Returns nil, or why it stopped.
toTree = function(S, e, h)
  -- (L88c) TreeFallingStaticMesh is the actor's own StaticMeshComponent, not a mesh: handed to SetStaticMesh it crashed
  -- the game (the read: amtread/crash_read.txt); no field keeps the tree's mesh after the turn into a log
  local mesh = e.r.TreeFallingStaticMesh
  if not valid(mesh) or not isMesh(mesh) then return "no tree mesh (StaticMesh) to turn back to" end
  local smc = e.r.StaticMeshComponent
  if not valid(smc) then return "no mesh component" end
  smc:SetStaticMesh(mesh)
  pcall(function() smc:SetMaterial(0, mesh:GetMaterial(0)) end)
  local okT = pcall(function() e.r:K2_SetActorTransform(e.r.TreeFallingToppledTransform, false, {}, true) end)
  if not okT then return "no toppled transform" end
  e.r.Type = h.ty; e.r.amt = h.amt or 1; e.ty = h.ty; e.amt = h.amt or 1
  if h.ty == 237 then pcall(function() smc:SetCustomPrimitiveDataFloat(2, (8 - (h.amt or 1)) * 0.25) end) end
  local b = h.bk and buildingByKey(S, h.bk)
  if b then e.r.belongsTo = b end
  local okR, rg = pcall(function() return e.r.Region end)
  local P = rawget(C, "patch")
  if okR and valid(rg) and P and P.amtCache then
    local okA, ra, ea = pcall(function() return rg:GetAddress(), e.r:GetAddress() end)
    if okA then P.amtCache(ra, ea) end
  end
  log("%s: this copy's log is the host's felled tree again (type %s, amt %s)", e.key, tostring(h.ty), tostring(h.amt))
  return nil
end
T.toTree = function(S, e, h) return toTree(S, e, h) end
local function setAmt(on)
  local P = rawget(C, "patch"); if not (P and P.amtHold) then T.amtOn = false; return end
  local ok, r = pcall(P.amtHold, on)
  local okN, n = pcall(P.amtOn); local was = T.amtOn; T.amtOn = okN and n == true
  -- (round 12) every change of the DLL's own word on the hold, dated (l88aq's fish: was the hold off at that moment?)
  if T.amtOn ~= was and was ~= nil then log("AMT HOLD the DLL says %s", T.amtOn and "on" or "off") end
  if ok and r and on ~= T.amtWanted then T.amtWanted = on; T.amtWantT = os.clock(); log("AMT HOLD %s (this copy's takes and regrowth %s)", on and "on" or "off", on and "change no amount: the host's amounts are written both ways" or "change amounts again: the host's written up only") end
end
-- (lane 89, round 13; l89z day 419, l82n1 day 411) THE PASS'S OWN TIME. The core takes a frame's clock BEFORE it reads
-- the host's lines (coop.lua: clock at the frame's start, the inbox, then the modules with that clock), while onHostLine
-- stamps a line's items with os.clock() when it reads them. So "clock - old.goneT >= 0" was false for a log whose line
-- came in this very frame: its removal waited for the next pass (0.4 s at speed 8), while the felling of the same host
-- look landed in this pass (releases() keeps os.clock()). l89z day 419: the host took log T:10843,7091 away and felled
-- a tree, one look (406.490); here FELL NOW at 406.827 and the log at 407.222: 45 for 0.4 s, a count the host never had.
-- The pass now judges with os.clock(), so a line read in this frame counts at once (round 9's rule then puts the felling
-- and the log in one tick, either order). Off: Coop.trees.on.passClock = false (the frame's clock, as before).
local function friendTick(S, clock)
  local frameClock = clock
  if T.on.passClock ~= false then clock = os.clock() end
  setHold(holdWanted(S))
  -- (round 10, L88c) AMT HOLD also through a join, a resync and a load, and across a world change: a friend's own game must
  -- not use up an item or turn a tree into a log while it loads (the case cannot be turned back safely); off only when
  -- the host is quiet (T.lastHostT is kept across worlds), the module is off, or the DLL's lease runs out
  setAmt(T.on.amtHold ~= false and T.on.amount ~= false and T.on.carry ~= false and os.clock() - (T.lastHostT or -99) <= 3 * T.cfg.keyEvery)
  if not T.hostNow then
    if clock - (T.askT or -99) >= 5.0 then T.askT = clock; A.send("FT A") end   -- a friend that came later or reloaded
    return
  end
  if busy() then return end
  if os.clock() - (T.hostT or -99) > 3 * T.cfg.keyEvery then return end      -- the host has gone quiet: nothing is judged
  local list = items()
  noteRR()
  if T.on.release ~= false then pcall(releases, S, list) end   -- (the A/B switches: on.hold and on.release)
  T.alone = T.alone or {}; T.asked = T.asked or {}
  -- (round 2, p88d) an item of this copy with no host item of its class within cfg.match, and a host item with none of
  -- this copy's there: the same item lying elsewhere (seen after a load: two leftover logs of the friend 0.6 m apart where
  -- the host's lay 5 m apart; the friend's second was then removed as "never had" and the host's stayed host-only for
  -- the whole run). Paired nearest first within cfg.pairMax (same class), this copy's actor is moved to the host's place
  -- (its own height kept); the amount follows at the next look. Before any removal.
  -- (p88e: OFF by default: the 7 moves of that run joined DIFFERENT trees (each copy had felled another tree a few
  -- metres away; a felled tree's standing place is its identity) and the host-only stretches rose 5 -> 14; Coop.trees.on.pair
  -- = true from the console for a test)
  if T.on.pair == true then
    local m2, p2 = T.cfg.match * T.cfg.match, T.cfg.pairMax * T.cfg.pairMax
    local mine = {}
    for _, e in ipairs(list) do if not hostNear(e.c, e.x, e.y) then mine[#mine + 1] = e end end
    if #mine > 0 then
      local theirs = {}
      for k in pairs(T.hostNow) do
        local h = T.host[k]; local has = false
        if h then for _, e in ipairs(list) do if e.c == h.c and (h.x - e.x) ^ 2 + (h.y - e.y) ^ 2 <= m2 then has = true; break end end end
        if h and not has then theirs[#theirs + 1] = h end
      end
      local pairs_ = {}
      for _, e in ipairs(mine) do for hi, h in ipairs(theirs) do
        if h.c == e.c then local d = (h.x - e.x) ^ 2 + (h.y - e.y) ^ 2; if d <= p2 then pairs_[#pairs_ + 1] = { e = e, hi = hi, d = d } end end
      end end
      table.sort(pairs_, function(a, b) return a.d < b.d end)
      local usedE, usedH = {}, {}
      for _, pp in ipairs(pairs_) do
        if not usedE[pp.e] and not usedH[pp.hi] then
          usedE[pp.e] = true; usedH[pp.hi] = true
          local h = theirs[pp.hi]
          local ok = pcall(function()
            local z = pp.e.r:K2_GetActorLocation().Z
            pp.e.r:K2_SetActorLocation({ X = h.x, Y = h.y, Z = z }, false, {}, true)
          end)
          if ok then
            pp.e.x, pp.e.y = h.x, h.y; T.alone[pp.e.key] = nil
            local kn = T.known and pp.e.ad and T.known[pp.e.ad]; if kn then kn.l = { X = h.x, Y = h.y } end   -- the kept place follows
          end
          bump(ok and ("moved_" .. pp.e.c) or "moveFailed")
          log("%s: lay %.1f m from the host's %s,%s, which this copy lacked: moved there%s", pp.e.key, math.sqrt(pp.d) / 100, h.x, h.y, ok and "" or " (FAILED)")
        end
      end
    end
  end
  local seen, removed = {}, 0
  -- (round 6, advisor; p88d: two felled trees of the friend at 1065,778 against the host's one) one host item stands for
  -- ONE item of this copy: the nearest claims it; the others are this copy's surplus and go by the "never had" rule
  local claim = {}
  -- (l88w) a felled tree is known by its standing place on both copies: the host's item with this copy's key is the same
  -- tree, wherever another one stands. It claims its own; it is "gone" when that one went (not "never had": a tree whose
  -- host twin was used up found the host's NEIGHBOUR 1.5 m off, lost the claim to the neighbour's twin, and waited 20 s)
  local function exact(e)
    local h = T.host and T.host[e.key]
    if h and h.c == e.c then return h end   -- (h88e: logs and stone heaps too: a log 1.5 m from another went by the 20 s rule)
  end
  for _, e in ipairs(list) do
    local ex = exact(e)
    local cur = ex and T.hostNow[ex.k] and ex or (not ex and hostNear(e.c, e.x, e.y)) or nil
    if ex and cur then claim[cur.k] = { key = e.key, d = -1 }
    elseif cur and not (claim[cur.k] and claim[cur.k].d < 0) then
      local d = (cur.x - e.x) ^ 2 + (cur.y - e.y) ^ 2
      local c0 = claim[cur.k]
      if not c0 or d < c0.d then claim[cur.k] = { key = e.key, d = d } end
    end
  end
  T.fishLast = T.fishLast or {}
  for _, e in ipairs(list) do
    seen[e.key] = true
    if isFish(e.c) and e.amt then
      local was = T.fishLast[e.key]
      if was and was ~= e.amt then fishNote(e, "THIS COPY'S GAME", was, e.amt) end
      T.fishLast[e.key] = e.amt
    end
    local cur, old
    local ex = exact(e)
    if ex then
      if T.hostNow[ex.k] then cur, old = ex, ex else cur, old = nil, ex end
    else
      cur, old = hostNear(e.c, e.x, e.y)
      if cur and claim[cur.k] and claim[cur.k].key ~= e.key then cur, old = nil, nil; bump("surplus_" .. e.c) end
    end
    if cur then
      T.alone[e.key] = nil
      -- (run l88f: written both ways, the friend's tree went down to the host's amount and its own villagers then finished it
      -- first: the host's trees the friend lacked rose to 16-24) only UP: this copy's item never runs out before the host's;
      -- one that lasts longer is removed 0.5 s after the host's went
      -- (round 6, p88e/p88f: 3 to 14 friend trees in 11 minutes still went more than 3 s before the host's: the friend's
      -- villagers took the last piece inside one stroke, the game destroys an item at amt 0, before the next raise) while
      -- the host has the item, this copy's never falls below cfg.floor either: it cannot be used up before the host's;
      -- when the host's is gone, this copy's is removed 0.5 s later (below). The cost: in an item's last strokes this
      -- copy's amt can stand up to cfg.floor - 1 above the host's.
      if T.amtOn and T.on.amount and cur.amt and e.amt then
        -- (round 9) AMT HOLD on (the DLL says so): this copy's own game changes no amount, so the host's is written both
        -- ways, at once, with no floor; a felled tree the host turned into a log is turned here too
        if cur.ty == 16 and e.ty and e.ty ~= 16 then local okC, why = pcall(toLog, S, e, cur); bump(okC and why == nil and "logMade" or "logFailed"); if not okC or why then T.lastErr = "log: " .. tostring(why) end
        -- (round 10) this copy's tree became a log by its own game (its last take while the hold was off) and the host's
        -- is still a tree: back into the host's tree
        -- (L88c: the game crashed in it on one copy: OFF until it is read and probed; cfg.toTree = true for a probe only)
        elseif T.cfg.toTree == true and e.ty == 16 and cur.ty and cur.ty ~= 16 then local okC, why = pcall(toTree, S, e, cur); bump(okC and why == nil and "treeBack" or "treeBackFailed"); if not okC or why then T.lastErr = "tree: " .. tostring(why) end
        elseif e.amt ~= cur.amt then
          local ok = pcall(function() e.r.amt = cur.amt end)
          bump(ok and ((cur.amt < e.amt and "amtDown_" or "amt_") .. e.c) or "amtFailed")
          if ok and isFish(e.c) then fishNote(e, "written", e.amt, cur.amt, string.format(", the host's change %.2f s old", os.clock() - (cur.amtT or cur.last or os.clock()))); T.fishLast[e.key] = cur.amt end
          -- a felled tree's cut look follows its amount (the game sets it only at a take: (8 - amt) * 0.25, index 2)
          if ok and e.ty == 237 then pcall(function() e.r.StaticMeshComponent:SetCustomPrimitiveDataFloat(2, (8 - cur.amt) * 0.25) end) end
        end
      else
        local want = cur.amt and math.max(cur.amt, T.cfg.floor or 0) or nil
        -- (round 13, l88F1) the hold asked for and the DLL not yet saying on (the first look after a join): the floor
        -- wrote 8 fish the host had at 0 up to 3, and 0.38 s later the hold came on and wrote them back to 0: a value
        -- the host never had. While the hold is wanted and at most cfg.holdWait s old, nothing is written up.
        local waitHold = T.amtWanted == true and os.clock() - (T.amtWantT or -99) < (T.cfg.holdWait or 3.0)
        if waitHold and want and e.amt and want > e.amt then bump("floorWaitHold"); want = nil end
        if T.on.amount and want and e.amt and want > e.amt then
          local ok = pcall(function() e.r.amt = want end)
          bump(ok and ("amt_" .. e.c) or "amtFailed")
          if ok and isFish(e.c) then fishNote(e, "written up (hold off)", e.amt, want); T.fishLast[e.key] = want end
        end
      end
    else
      local since = T.alone[e.key]; if not since then since = clock; T.alone[e.key] = since end
      local why
      if old and old.site and clock - old.site < T.cfg.siteWait then why = nil; bump("leftForSite")   -- (round 7) its own placement of the site clears it
      -- (round 9) with AMT HOLD on this copy's item never goes by itself: the host's word is the only one, taken at once
      elseif old and old.goneT and clock - old.goneT >= (T.amtOn and 0 or T.cfg.goneAfter) then why = "gone"
        -- (lane 89, round 5) THE HOST'S ORDER: A FELLING BEFORE A TAKING-AWAY. l89k day 350: the host felled a tree (51 -> 52
        -- logs) and took another log away 0.18 s later (52 -> 51); here the taking-away came at once (AMT HOLD) and the
        -- felling waited for this copy's own feller (cfg.nowAfter): 50 for 0.28 s, a count the host last had over 3 s
        -- before. A log the host took away waits while a felling whose word came first has not landed here, at most
        -- cfg.goneFallWait s (1.0). Off: Coop.trees.on.goneAfterFall = false.
        if e.c == "T" and T.on.goneAfterFall ~= false and clock - old.goneT < (T.cfg.goneFallWait or 1.0) and fallPendingBefore(old.goneT) then
          -- (lane 89, round 9) both in this tick: the fellings it waits on land now (fellPendingNow), else it waits
          if T.on.goneFellNow ~= false then local okP, eP = pcall(fellPendingNow, S, old.goneT); if not okP then bump("errors"); T.lastErr = "together: " .. tostring(eP) end end
          if fallPendingBefore(old.goneT) then why = nil; bump("goneWaitFall") else bump("goneFellTogether") end
        end
      -- (round 9, r88b) right after this copy loaded the host's world, the host's first whole list lacks what the host
      -- used up while this copy loaded: gone, not "never had" (20 s)
      elseif not old and T.hostWhole and T.firstWholeT and clock - T.firstWholeT < T.cfg.loadedFor and since <= T.firstWholeT + 0.5 then why = "loaded"
      -- (round 6, p88g 797,-800: the friend felled a tree 33 s before the host did; removed as "never had" after 20 s, the
      -- host's felling then stood host-only) a felled tree waits cfg.neverAfterTree s: the host's felling of the same tree
      -- usually follows (l88m with 60 s: 18 readings the host never had against 2: back to 20 s, as every other item)
      elseif not old and clock - since >= (e.c == "T" and T.cfg.neverAfterTree or T.cfg.neverAfter) then why = "never" end
      local ra = (function() local okA, a = pcall(function() return e.r:GetAddress() end); return okA and a or nil end)()
      -- (round 6, p88g 1051,672: the host's tree went and this copy's stayed 392 s: its actor had the address of one removed
      -- earlier; the engine reuses addresses) one call per actor within cfg.askedFor s only (a destroyed actor is left out
      -- of the list anyway: bActorIsBeingDestroyed)
      if why and ra and T.asked[ra] and clock - T.asked[ra] < T.cfg.askedFor then why = nil end
      -- (never a call on an item this copy cannot tell from a destroyed one: T.canTell)
      -- (lane 89, round 6) A HOST LINE'S GONE ITEMS IN ONE TICK. l89m day 305: the host took 5 logs away in one step (67 ->
      -- 62); here 4 went in the tick (cfg.perTick) and the fifth at the next look 0.27 s later: 63, a count the host never
      -- had. Items the host's lines say are gone go together, up to cfg.gonePerTick (32); this copy's own judgements
      -- ("never", "loaded") keep cfg.perTick. Off: Coop.trees.on.goneAllTick = false.
      local cap = T.cfg.perTick
      if why == "gone" and T.on.goneAllTick ~= false then cap = math.max(cap, T.cfg.gonePerTick or 32) end
      if why and T.on.remove and T.canTell and removed < cap then
        T.asked[ra] = clock
        local lyingOk, lyingX, lyingY = pcall(function() local v = e.r:K2_GetActorLocation(); return v.X, v.Y end)   -- (before the removal)
        local ok, err = removeItem(e)
        if isFish(e.c) then T.fishRemoved = T.fishRemoved or {}; T.fishRemoved[e.key] = clock end   -- (lane 89, round 11: for FISH LEFT)
        removed = removed + 1; T.alone[e.key] = nil
        bump(ok and ("removed_" .. why .. "_" .. e.c) or "removeFailed")
        if ok and why == "gone" and old and old.goneT and old.goneT > frameClock then bump("goneThisFrame") end   -- (round 13) its line read in this frame
        if not ok then T.lastErr = tostring(err) end
        log("%s (amt %s): this copy's, the host %s: removed%s", e.key, tostring(e.amt),
          -- (round 10, lane 86's dev3i16) "loaded" has no host item (old is nil): its own words, never old's fields
          (why == "gone" and old and old.goneT) and string.format("no longer has it (its line without it came %.1f s ago)", clock - old.goneT)
            or why == "loaded" and string.format("no longer has it (not in its first whole list after this copy's load, %.1f s ago)", clock - (T.firstWholeT or clock))
            or string.format("never had it (%.0f s)", clock - since),
          ok and "" or (" FAILED " .. tostring(err)))
        -- (l88w, a diagnostic) for a felled tree or log the host never had: its places here and the host's items near it
        if why == "never" and (e.c == "T" or e.c == "L") then
          local near = {}
          for hk, h in pairs(T.host or {}) do
            if (h.c == "T" or h.c == "L") and (h.x - e.x) ^ 2 + (h.y - e.y) ^ 2 <= 1500 * 1500 then
              near[#near + 1] = string.format("%s%s %.1f m", hk, T.hostNow[hk] and "" or " (gone)", math.sqrt((h.x - e.x) ^ 2 + (h.y - e.y) ^ 2) / 100)
            end
          end
          local okL, lx, ly = lyingOk, lyingX, lyingY
          log("  %s: standing %s, lying %s; the host's felled trees and logs within 15 m: %s", e.key, e.st and string.format("%.0f,%.0f", e.st.x, e.st.y) or "none",
            okL and string.format("%.0f,%.0f", lx, ly) or "?", #near > 0 and table.concat(near, "; ") or "none")
        end
      end
    end
  end
  for k in pairs(T.alone) do if not seen[k] then T.alone[k] = nil end end
  -- (lane 89, round 11, item 3; l89r F:9291,6098, l89w F:9341,5946 and F:9318,6045: the friend lost fish spots by the
  -- fisher's area at about 9300,6000 and no line of this module removed them) A FISH ITEM OF THIS COPY'S THAT LEFT ITS
  -- LIST, logged once: its last amount, the host's item of that key, this module's own removal of it (if any), and the
  -- units and buildings near it (its fishers). Reading only. Off: Coop.trees.cfg.fishLeft = false.
  if T.cfg.fishLeft ~= false and T.fishLast then
    for k, a in pairs(T.fishLast) do
      if not seen[k] then
        T.fishLast[k] = nil
        local okF, line = pcall(T.fishLeft, S, k, a, clock)
        bump("fishLeft")
        log("FISH LEFT %s: %s", k, okF and tostring(line) or ("(read failed: " .. tostring(line) .. ")"))
      end
    end
  end
  -- the host's items this copy lacks, per class (for the log and the report: they cannot be made here), every 2 s
  if clock - (T.missT or -99) < 2.0 then return end
  T.missT = clock
  local miss = {}
  local m2 = T.cfg.match * T.cfg.match
  for k in pairs(T.hostNow) do
    local h = T.host[k]; local found = false
    if h then
      for _, e in ipairs(list) do if e.c == h.c and (h.x - e.x) ^ 2 + (h.y - e.y) ^ 2 <= m2 then found = true; break end end
      if not found then miss[h.c] = (miss[h.c] or 0) + 1 end
    end
  end
  local p = {}; for c, n in pairs(miss) do p[#p + 1] = c .. "=" .. n end; table.sort(p)
  T.missing = #p > 0 and table.concat(p, ",") or "0"
end

-- ---------------------------------------------------------------- module
-- (lane 89, round 2, the check) THE rr COUNT BETWEEN THE LOOKS (host, the timing proof on, T.cfg.rrNoteEvery > 0; the
-- session check sets 0.2): the counts of every Resource class, as items() counts them, read and noted to the proof
-- between this module's looks, which come every hostEvery (0.5 s) and up to 0.6 s apart at slow frames (l89c-l89f:
-- rr readings left undecided for host reads 0.6 s apart). Nothing is sent: what a friend receives is unchanged.
-- A class is taken from the last full look's kept class when the object's engine name is the kept one.
local function rrCount()
  local rr = {}; for _, n in ipairs(RR_CARTS) do rr[n] = 0 end
  local known = T.known or {}
  for _, r in ipairs(FindAllOf("Resource") or {}) do
    if liveItem(r) then
      local okA, ad = pcall(function() return r:GetAddress() end)
      local kn = okA and known[ad]
      local cn
      if kn then local okN, nm = pcall(function() return r:GetFName():ToString() end); if okN and nm == kn.nm then cn = kn.cn end end
      if not cn then local okC, c = pcall(function() return r:GetClass():GetFName():ToString() end); if okC then cn = c end end
      if type(cn) == "string" then
        local n = cn:gsub("[%s;|]", "_")
        local retired = false
        if n:find("Cart", 1, true) or n:find("cart", 1, true) then pcall(function() local v = r:K2_GetActorLocation(); retired = math.abs(v.X) + math.abs(v.Y) <= 100 end) end
        if not retired then rr[n] = (rr[n] or 0) + 1 end
      end
    end
  end
  return rr
end
T.rrCount = rrCount
-- (lane 89, round 7, the check) THE CART COUNTS IN EVERY TICK (host, while the check's rr notes are on: T.cfg.rrNoteEvery
-- > 0; off: T.cfg.rrCartsTick = false): the three cart classes of rr counted from the game's own list of each class
-- (FindAllOf: live objects of this frame, no handle kept from tick to tick) by the full count's rules (the class by its
-- name, live, not retired at 0,0), and a class whose count changed noted at this tick. l89n day 304, rr
-- Resource_Handcart_C: the host's counts 13 at -295 ms and 14 at +49 ms around a friend's 14, a poll limit. Each copy's
-- carriers end their own trips (the cart left at the storage is a new object), so only a read in every tick shows
-- which copy had the cart first. Nothing is sent. The cost is counted (status: "cart ticks").
function T.cartsTick()
  local W = rawget(C, "world"); if not (W and W.cfg and W.cfg.proof and W.proofNoteWorld) then return end
  local r0 = os.clock(); local now = {}
  for _, cls in ipairs(RR_CARTS) do
    local n = 0
    for _, r in ipairs(FindAllOf(cls) or {}) do
      if liveItem(r) then
        local okC, cn = pcall(function() return r:GetClass():GetFName():ToString() end)
        if okC and cn == cls then
          local retired = false
          pcall(function() local v = r:K2_GetActorLocation(); retired = math.abs(v.X) + math.abs(v.Y) <= 100 end)
          if not retired then n = n + 1 end
        end
      end
    end
    now[cls] = n
  end
  local last = T.cartsLast or {}; local moved = false
  for cls, n in pairs(now) do if last[cls] ~= n then moved = moved or last[cls] ~= nil; if pcall(W.proofNoteWorld, "rr", cls, tostring(n)) then bump("rrCartNotes") end end end
  T.cartsLast = now
  -- (l89o day 295, an 6@8740,8440 Carts) and the storages' cart lists in this tick (coop_world.lua W.proofCartsMoved)
  if moved and W.proofCartsMoved then local okM, nM = pcall(W.proofCartsMoved); if okM and (nM or 0) > 0 then bump("cartListNotes", nM) end end
  local ms = (os.clock() - r0) * 1000; T.cartsMs = (T.cartsMs or 0) + ms; T.cartsN = (T.cartsN or 0) + 1; if ms > (T.cartsMax or 0) then T.cartsMax = ms end
end
local function tick(S, clock)
  if S.role ~= "host" and S.role ~= "friend" then return end
  if not (S.eng and valid(S.eng)) then return end
  local every = tonumber(T.cfg.rrNoteEvery) or 0
  if S.role == "host" and every > 0 and T.cfg.rrCartsTick ~= false then local okT, eT = pcall(T.cartsTick); if not okT then bump("errors"); T.lastErr = "cart ticks: " .. tostring(eT) end end
  if S.role == "host" and every > 0 and clock - (T.rrT or -99) >= every then
    local Wm = rawget(C, "world")
    if Wm and Wm.cfg and Wm.cfg.proof then
      T.rrT = clock
      local r0 = os.clock()
      local okR, rr = pcall(rrCount)
      if okR then T.rrCounts = rr; noteRR(); bump("rrCounts"); local ms = (os.clock() - r0) * 1000; T.rrMs = (T.rrMs or 0) + ms; if ms > (T.rrMax or 0) then T.rrMax = ms end
      else bump("errors"); T.lastErr = "rr count: " .. tostring(rr) end
    end
  end
  if clock - (T.t or -99) < (S.role == "host" and T.cfg.hostEvery or T.cfg.every) then return end
  T.t = clock
  local ok, e = pcall(S.role == "host" and hostTick or friendTick, S, clock)
  if not ok then bump("errors"); T.lastErr = tostring(e) end
  if clock - (T.logT or -99) >= T.cfg.logEvery then T.logT = clock; log("%s", T.status()) end
end
local function onWorld(S)
  T.grid = nil; T.known = nil; T.fishLast = nil; T.release = nil; T.standPrev = nil; T.lastItems = nil; T.amtOn = false
  if T.holdOn then setHold(false) end
  -- (round 10) AMT HOLD stays on across a world change (see friendTick)
  T.host, T.hostNow, T.hostT, T.hostWhole, T.alone, T.sentMap, T.sentT, T.missing, T.asked, T.askT = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
  T.wantAll = true; T.afterLoad = true; T.firstWholeT = nil
end
local function onMessage(S, from, kind, w, line)
  if kind ~= "FT" then return false end
  if S.role == "host" then if w[4] == "A" then T.wantAll = true end; return true end
  if S.role ~= "friend" or from ~= "host" then return true end
  if C.stale and C.stale("host", w) then bump("staleLine"); return true end
  if w[4] == "S" or w[4] == "D" then local ok, e = pcall(onHostLine, w); if not ok then bump("errors"); T.lastErr = tostring(e) end end
  if w[4] == "F" then                                      -- (round 8) the host's new felled trees: their standing places
    T.release = T.release or {}
    T.fellGrp = (T.fellGrp or 0) + 1                        -- (lane 89, round 17, item 3) the releases of one line are one group
    local grpN = 0
    -- each "x,y" or (FELL NOW) "x,y/type/amount/owner key"
    for item in (w[5] or ""):gmatch("[^;]+") do
      local x, y, rest = item:match("^(%-?[%d%.]+),(%-?[%d%.]+)(.*)$")
      if x then
        local ty, am, bk = rest:match("^/(%-?%d+)/(%-?%d+)/(%S+)$")
        local k = x .. "," .. y
        if not T.release[k] then T.release[k] = { x = tonumber(x), y = tonumber(y), t0 = os.clock(), ty = tonumber(ty), am = tonumber(am), bk = bk, grp = T.fellGrp }; grpN = grpN + 1; bump("release_in") end
      end
    end
    if grpN >= 2 then for _, r in pairs(T.release) do if r.grp == T.fellGrp then r.grpN = grpN end end; bump("release_group", grpN) end
  end
  return true
end
function T.status()
  local st = {}
  for k, v in pairs(T.stats) do st[#st + 1] = k .. "=" .. tostring(v) end
  table.sort(st)
  local nr = 0; for _ in pairs(T.release or {}) do nr = nr + 1 end
  return string.format("ground %s carry=%s remove=%s amount=%s hold=%s releases pending=%d host's items this copy lacks=%s err=%s | %s%s", T.version, tostring(T.on.carry), tostring(T.on.remove),
    tostring(T.on.amount), tostring(T.holdOn), nr, tostring(T.missing), tostring(T.lastErr), table.concat(st, " "),
    (T.rrMs and string.format(" | (the check's rr counts: %.0f ms in all, longest %.1f ms)", T.rrMs, T.rrMax or 0) or "")
    .. (T.cartsN and string.format(" | (the check's cart ticks: %d, %.0f ms in all, longest %.1f ms)", T.cartsN, T.cartsMs or 0, T.cartsMax or 0) or ""))
end
C.register("trees", { onWorld = onWorld, tick = tick, onMessage = onMessage })
return "coop_x_trees " .. T.version .. " loaded"
