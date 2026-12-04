--[[--
Test harness for the CBXY module. Plain Lua 5.1/LuaJIT (what KOReader runs).

    lua tests/run.lua
    # or, if a JSON library is not installed:
    DKJSON_PATH=/path/to/dkjson.lua lua tests/run.lua

Only pure-Lua logic is exercised here; the archive reader and MuPDF are stubbed.
The end-to-end check is opening a CBZ on a device.
--]]

local here = (debug.getinfo(1, "S").source:sub(2):match("(.*)[/\\]") or ".")
package.path = here .. "/../dynamic_panelzoom.koplugin/?.lua;" .. here .. "/?.lua;" .. package.path

-- KOReader modules the module under test touches at load time. The archiver is
-- required lazily inside Reader:open, and each test installs its own stub.
package.preload["logger"] = function()
    return { info = function() end, warn = function() end, dbg = function() end, err = function() end }
end

-- A JSON decoder is needed to parse real documents. Tests that need it are
-- skipped (not failed) when neither dkjson nor DKJSON_PATH is available.
local json
do
    local ok, mod = pcall(require, "dkjson")
    if ok then json = mod end
    if not json and os.getenv("DKJSON_PATH") then
        json = dofile(os.getenv("DKJSON_PATH"))
    end
end
package.preload["json"] = function() return json end
_G.HAS_JSON = json ~= nil

local failures, passed, skipped = 0, 0, 0
local current = nil

function _G.test(name, fn)
    current = name
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        io.write("  ok   " .. name .. "\n")
    elseif type(err) == "table" and err.skip then
        skipped = skipped + 1
        io.write("  skip " .. name .. " (" .. tostring(err.reason) .. ")\n")
    else
        failures = failures + 1
        io.write("  FAIL " .. name .. "\n       " .. tostring(err) .. "\n")
    end
    current = nil
end

local function fail(message)
    error(message, 3)
end

function _G.assert_eq(expected, actual, what)
    if expected ~= actual then
        fail(string.format("%s: expected %s, got %s", what or "value", tostring(expected), tostring(actual)))
    end
end

function _G.assert_near(expected, actual, what)
    if math.abs(expected - actual) > 1e-6 then
        fail(string.format("%s: expected %.6f, got %.6f", what or "value", expected, actual))
    end
end

function _G.assert_true(value, what)
    if not value then fail((what or "value") .. ": expected truthy") end
end

function _G.assert_nil(value, what)
    if value ~= nil then fail((what or "value") .. ": expected nil, got " .. tostring(value)) end
end

function _G.skip(name, reason)
    error({ skip = true, reason = reason }, 0)
end

io.write("Page navigation tests\n")
dofile(here .. "/page_navigation_spec.lua")
io.write("\nBounded cache tests\n")
dofile(here .. "/bounded_cache_spec.lua")
io.write("\nDirection tests\n")
dofile(here .. "/reading_direction_spec.lua")
io.write("\nCBXY tests (json: " .. (json and "yes" or "no") .. ")\n")
dofile(here .. "/cbxy_spec.lua")
io.write("\nRow grouping tests\n")
dofile(here .. "/rowgroups_spec.lua")

io.write(string.format("\n%d passed, %d skipped, %d failed\n", passed, skipped, failures))
os.exit(failures == 0 and 0 or 1)
