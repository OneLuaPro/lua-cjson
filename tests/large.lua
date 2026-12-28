-- Lua CJSON with more than 2 GB of JSON text: values that are left out must
-- not move the end of the text. Requires Lua 5.3 or later, an installed 64-bit
-- Lua CJSON module and about 7 GB of free memory.
--
-- Usage: lua large.lua
--
-- The error crashed the whole process. Therefore every test gets a process of
-- its own.

local MEGABYTES = 2100

-- Each function returns the last element of a long array and its JSON text.
-- Functions cannot be encoded, encode_skip_unsupported_value_types leaves
-- them out.
local tests = {
    { "array", function()
        return { print, "end" }, '["end"]'
    end },
    { "object", function()
        return { skipped = print, last = "end" }, '{"last":"end"}'
    end },
    { "object with sorted keys", function(cjson)
        cjson.encode_sort_keys(true)
        return { a = 1, b = print, c = "end" }, '{"a":1,"c":"end"}'
    end }
}

-- One test, called in a process of its own
local function run(test)
    local cjson = require "cjson"
    cjson.encode_skip_unsupported_value_types(true)

    local last, expected = test[2](cjson)
    local text = ("x"):rep(1 << 20)
    local list = {}
    for i = 1, MEGABYTES do
        list[i] = text
    end
    list[MEGABYTES + 1] = last

    local json = cjson.encode(list)
    local length = MEGABYTES * (#text + 3) + #expected + 2
    if #json ~= length then
        error(("%d bytes instead of %d"):format(#json, length), 0)
    end
    expected = '",' .. expected .. "]"
    if json:sub(-#expected) ~= expected then
        error("wrong end: " .. json:sub(-#expected), 0)
    end
end

if arg[1] == "run" then
    local ok, message = pcall(run, tests[tonumber(arg[2])])
    if not ok then
        print("  " .. tostring(message))
    end
    io.stdout:flush()
    os.exit(ok)
end

print("Module: " .. tostring(package.searchpath("cjson", package.cpath)))

local failed = 0
for i, test in ipairs(tests) do
    local command = ('"%s" "%s" run %d'):format(arg[-1], arg[0], i)
    if package.config:sub(1, 1) == "\\" then
        command = '"' .. command .. '"'     -- cmd.exe removes the outer quotes
    end
    io.stdout:flush()
    local ok, _, code = os.execute(command)
    if ok then
        print("ok      " .. test[1])
    else
        failed = failed + 1
        print(("FAILED  %s, exit code %s"):format(test[1], tostring(code)))
    end
end

print(("==> Summary: %d of %d tests failed"):format(failed, #tests))
os.exit(failed == 0)
