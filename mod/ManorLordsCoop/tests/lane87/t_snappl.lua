-- Lane 87 desk test (no game), round 4 (design_goodshash.txt): the building table asks for the goods places' hash
-- (field pl, kind w, coop_patch 0.9.30 on) only when told the DLL has it, with the places' list offset from the
-- Resource class's reflected property at 3A8h when there is one, else 3A8h; never a read past a list's end.
-- Run from the repository root:
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane87/t_snappl.lua
local SCRIPTS = HERE .. "../../Scripts/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("  PASS  " .. what) else fail = fail + 1; print("  FAIL  " .. what) end end
local logs = {}
local C = { modules = {} }
_G.Coop = C
function C.register(name, m) C.modules[name] = m; return m end
C.api = { un = function(x) return x end, valid = function(o) return type(o) == "table" and not o.dead end,
          log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, send = function() end }
assert(loadfile(SCRIPTS .. "coop_snap.lua"))()
local N, M = C.snap, C.modules.snap
local function upvalue(fn, name, seen)
  seen = seen or {}; if seen[fn] then return end; seen[fn] = true
  for i = 1, 250 do local n, v = debug.getupvalue(fn, i); if not n then break end; if n == name and v ~= nil then return v end end
  for i = 1, 250 do
    local n, v = debug.getupvalue(fn, i); if not n then break end
    if type(v) == "function" then local r = upvalue(v, name, seen); if r then return r end end
  end
end
local buildingSpec
for _, f in pairs(M) do if type(f) == "function" then buildingSpec = buildingSpec or upvalue(f, "buildingSpec") end end
check(buildingSpec ~= nil, "the module's buildingSpec found")

-- made-up reflected classes: a property is { name, off, kind }
local function prop(name, off, kind, extra)
  local p = { n = name, o = off, k = kind, x = extra }
  function p:GetFName() return { ToString = function() return name end } end
  function p:GetOffset_Internal() return off end
  function p:GetClass() return { GetFName = function() return { ToString = function() return kind end } end } end
  function p:GetByteMask() return 1 end
  function p:GetByteOffset() return 0 end
  function p:GetStruct() return { ForEachProperty = function(_, fn) for _, q in ipairs(extra or {}) do fn(q) end end } end
  return p
end
local function class(props)
  local c = {}
  function c:IsValid() return true end
  function c:ForEachProperty(fn) for _, p in ipairs(props) do fn(p) end end
  function c:GetSuperStruct() return nil end
  return c
end
local function list(items)
  -- a game array that errors on a read past its end (the mod loader's array grows then); # its length
  local t = {}; for i, x in ipairs(items) do t[i] = x end
  return setmetatable(t, { __index = function(_, i) error("read past the end of a game array (" .. tostring(i) .. ")") end })
end
local placeCls = class({ prop("storedGoods", 0x3A8, "ArrayProperty"), prop("bHidden", 0x58, "BoolProperty") })
local placeClsNo = class({ prop("bHidden", 0x58, "BoolProperty") })
local function place(cls) local o = {}; function o:GetClass() return cls end; return o end
local bcls = class({ prop("Region", 0x2C8, "ObjectProperty"), prop("ownerPawn", 0x2E0, "ObjectProperty"), prop("buildings", 0x2F8, "ArrayProperty"),
  prop("Resources", 0x308, "ArrayProperty"), prop("onFire", 0x388, "BoolProperty"), prop("Data", 0x3B8, "StructProperty", { prop("constructed", 0x10, "BoolProperty") }),
  prop("buildingFunction", 0x3C0, "IntProperty"), prop("upgradesDone", 0x3D0, "ArrayProperty"), prop("Inventory", 0x448, "ArrayProperty"),
  prop("Carts", 0x470, "ArrayProperty"), prop("typeBeforeChange", 0x380, "IntProperty"), prop("isBeingUpgraded", 0x389, "BoolProperty") })
local function building(places) local b = { Resources = list(places) }; function b:GetClass() return bcls end; return b end
local function fieldOf(f, name) for _, x in ipairs(f) do if x[1] == name then return x[2] end end end

print("[1. a DLL with the field: pl asked, its list offset the reflected property's]")
local f = buildingSpec(building({ place(placeCls), place(placeCls) }), true)
check(f and fieldOf(f, "pl") == "w308:3A8" and N.plName == "storedGoods (ArrayProperty)", "pl = w308:3A8, the places' list named by its reflected property (" .. tostring(f and fieldOf(f, "pl")) .. ", " .. tostring(N.plName) .. ")")
check(fieldOf(f, "inv") == "g448:18" and #f >= 14, "the other fields as before (inv g448:18)")
print("[2. an older DLL (no WORKHIT): no pl]")
local f2 = buildingSpec(building({ place(placeCls) }), false)
check(f2 and fieldOf(f2, "pl") == nil and #f2 == #f - 1, "no pl field: the table an older DLL takes")
print("[3. the Resource class with no property there: 3A8h of the known build]")
N.plName = nil
local f3 = buildingSpec(building({ place(placeClsNo) }), true)
check(fieldOf(f3, "pl") == "w308:3A8" and N.plName == nil, "pl = w308:3A8, not reflected")
print("[4. nothing read past a list's end]")
local okE, f4 = pcall(buildingSpec, building({}), true)
check(okE and fieldOf(f4, "pl") == "w308:3A8", "an empty list: no read of it, 3A8h (" .. tostring(okE) .. ")")
local dead = place(placeCls); dead.dead = true
N.plName = nil
local okD = pcall(buildingSpec, building({ dead, place(placeCls) }), true)
check(okD and N.plName == "storedGoods (ArrayProperty)", "a dead first place: the next one's class read, none past the end")
N.plName = nil
local okL = pcall(buildingSpec, building({ dead }), true)
check(okL and N.plName == nil, "only a dead place: no class read, no read past the end")

print("[5. the test switch, or the scene module's own switch (report 34 G), and only from a DLL with WORKHIT]")
local st0 = { items = { WORKHIT = { state = "off" } } }
N.test.plOn = nil
check(N.wantPl(st0) == false, "switch off: not asked, even from a DLL that has it")
N.test.plOn = true
check(N.wantPl(st0) == true and N.wantPl({ items = {} }) == false and N.wantPl(nil) == false, "switch on: asked from a DLL with WORKHIT only (an older DLL would refuse the table)")
N.test.plOn = nil
C.scene = { cfg = { placesOn = true, goodsNowOn = true } }
check(N.wantPl(st0) == true, "the scene module reads it (placesOn and goodsNowOn): asked")
check(N.wantPl({ items = {} }) == false, "the scene's switch on, an older DLL (no WORKHIT): not asked")
C.scene.cfg.placesOn = false
check(N.wantPl(st0) == false, "the scene's placesOn off: not asked")
C.scene.cfg.placesOn = true; C.scene.cfg.goodsNowOn = false
check(N.wantPl(st0) == false, "the goods change off (goodsNowOn false): not asked")
C.scene.cfg.goodsNowOn = true; C.scene.cfg.placesOn = false; N.test.plOn = true
check(N.wantPl(st0) == true, "the test switch keeps it asked while a block run switches the scene's use off")
N.test.plOn = nil; C.scene = nil

print(string.format("RESULT: %d passed, %d failed", pass, fail))
