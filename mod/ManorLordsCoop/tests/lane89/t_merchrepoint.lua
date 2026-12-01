-- Desk test (lane 89, round 6, item 1; research/.../lane_s21_89/design_leadnoregion.txt): the merchants module's holds
-- of a stand-in's animal follow it when the facts module makes it again in its town (coop_x_merch.lua M.animalHolders,
-- M.animalRepoint). No game:
--     py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane89/t_merchrepoint.lua mod/ManorLordsCoop/Scripts/coop_x_merch.lua
math.tointeger = math.tointeger or function(x) x = tonumber(x); if x and x == math.floor(x) then return x end end
local function live(o) return type(o) == "table" and o.live == true end
Coop = { register = function() end, api = { valid = live, log = function() end, send = function() end, un = function(o) return o end, now = os.clock } }
assert(loadfile(ARG1))()
local M = Coop.merch
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1; print("PASS  " .. what) else fail = fail + 1; print("FAIL  " .. what) end end
local nextAddr = 0x90000
local function obj(o) nextAddr = nextAddr + 16; local a = nextAddr; o.live = true; o.GetAddress = function() return a end; return o end
local S = { stats = {} }
local old, other, new = obj({}), obj({}), obj({})
local L = { an = old, anTrk = { 1 }, anOff = 3, anWalkT = 5, anE = { 1, 2 } }
local L2 = { an = other }
local rec = { a = old, trk = {}, off = 2, e = { 1, 2 }, walkT = 4, hold = { 1, 2, 3, 4 } }
M.lv = { u500 = L, u501 = L2 }; M.lvAnF = { ["500"] = rec }; M.lvAnUsed = {}
-- 1. the holders of the old animal, asked while it lives
local h = M.animalHolders(old:GetAddress())
check(#h.lv == 1 and h.lv[1] == L and #h.anf == 1 and h.anf[1] == rec, "1. the stand-in's led animal and the delivered-animal record are its holders (not the other stand-in's)")
-- 2. the old one taken out; the holders take the new unit
old.live = false
M.animalRepoint(S, h, new)
check(L.an == new and L.anOff == 0 and L.anWalkT == nil and L.anE == nil and L.anTrk[1] == 1, "2. the stand-in leads the new animal (a walk at the next line; the host's track kept)")
check(rec.a == new and rec.e == nil and rec.hold == nil and rec.walkT == nil and L2.an == other, "2. ... the delivered-animal record follows the new one; the other stand-in's is untouched")
check(M.animalHeld(new:GetAddress()) == true and M.lvAnUsed[string.format("%X", new:GetAddress())] == true and (S.stats.m89anSwapped or 0) == 2, "2. ... the new animal is held and used (no other stand-in takes it)")
-- 3. an address no one holds, and no lists at all
h = M.animalHolders(0x12345)
check(#h.lv == 0 and #h.anf == 0, "3. an animal no one holds: no holders")
M.lv = nil; M.lvAnF = nil
h = M.animalHolders(new:GetAddress())
check(#h.lv == 0 and #h.anf == 0, "3. ... no merchant lists yet: no holders, no error")
print(string.format("RESULT: %d passed, %d failed", pass, fail))
if fail > 0 then error(fail .. " check(s) failed") end
