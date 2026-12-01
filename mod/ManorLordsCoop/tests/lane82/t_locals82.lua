-- Lane 82, task 82f: A GUARD FOR THE MAIN CHUNK'S LOCALS OF coop.lua. The game's Lua 5.4 refuses a chunk with more than
-- 200 locals active at one point, and its generic for takes 4 slots where Lua 5.1's takes 3: the desk's 5.1 compile
-- passed a coop.lua the game refused (task 82f, x82b: "too many local variables (limit is 200) in main function near
-- 'in'", the last top-level for loop). rel-0.2.9 (fcfb402c) loads and is AT the limit: 194 names by the count below
-- (lines "local ..." at the left edge: each name of the list, "local function" one). A new top-level local makes it 195.
--   py -3 -I mod/ManorLordsCoop/tests/lane67/luacheck.py run mod/ManorLordsCoop/tests/lane82/t_locals82.lua [<scratch>] [<coop.lua>]
local function here() return (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")) end
local scripts = (here():match("^(.*)/tests/lane82/[^/]*$") or ".") .. "/Scripts/"
local file = (arg and arg[2]) or rawget(_G, "ARG2") or (scripts .. "coop.lua")
local LIMIT = 194
local f = assert(io.open(file, "r")); local text = f:read("*a"); f:close()
local n = 0
for line in (text .. "\n"):gmatch("([^\n]*)\n") do
  if line:sub(1, 6) == "local " then
    if line:match("^local function [%a_][%w_]*") then n = n + 1
    else
      local names = line:match("^local ([%a_][%w_, ]-)%s*=") or line:match("^local ([%a_][%w_, ]-)%s*%-%-") or line:match("^local ([%a_][%w_, ]-)%s*\r?$")
      if names then for _ in names:gmatch("[%a_][%w_]*") do n = n + 1 end end
    end
  end
end
local ok = n <= LIMIT
print(string.format("%s  coop.lua's main chunk: %d local names (the game's Lua 5.4 loads at most %d by this count)", ok and "PASS" or "FAIL", n, LIMIT))
print(string.format("RESULT: %d passed, %d failed", ok and 1 or 0, ok and 0 or 1))
