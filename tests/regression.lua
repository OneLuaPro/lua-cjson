-- Regression tests for fixes of this fork. Requires Lua 5.3 or later and an
-- installed Lua CJSON module.
--
-- Usage: lua regression.lua
--
-- Some of the errors crashed the whole process. Therefore every test gets a
-- process of its own.

local cjson = require "cjson"

local function equal(got, expected)
    if got ~= expected then
        error(("got %s, expected %s"):format(tostring(got), tostring(expected)), 0)
    end
end

local function fails(message, func, ...)
    local ok, result = pcall(func, ...)
    if ok then
        error(("got %s, expected an error"):format(tostring(result)), 0)
    end
    if not tostring(result):find(message, 1, true) then
        error(("got the error '%s', expected '%s'"):format(tostring(result), message), 0)
    end
end

-- Table which runs a function while it is encoded, encoded as an array of one
-- element
local function hook(func)
    return setmetatable({}, {
        __len = function() return 1 end,
        __index = function() return func() end
    })
end

local tests = {}
local function test(name, func)
    tests[#tests + 1] = { name = name, func = func }
end

-- Numbers

test("integers up to 64 bits stay integers", function()
    local list = cjson.decode("[9223372036854775807,-9223372036854775808,0]")
    equal(list[1], math.maxinteger)
    equal(list[2], math.mininteger)
    equal(math.type(list[1]), "integer")
    equal(math.type(list[2]), "integer")
    equal(math.type(list[3]), "integer")
end)

test("larger integers are decoded as floats", function()
    for _, text in ipairs { "9223372036854775808", "-9223372036854775809",
                            "18446744073709551615", "100000000000000000000" } do
        local number = cjson.decode("[" .. text .. "]")[1]
        equal(number, tonumber(text))
        equal(math.type(number), "float")
    end
end)

-- Values which cannot be encoded

test("light userdata is an error", function()
    local pointer = debug.upvalueid(function() return cjson end, 1)
    fails("type not supported", cjson.encode, { a = pointer })
    fails("type not supported", cjson.encode, pointer)
    equal(cjson.encode({ cjson.null, cjson.empty_array }), "[null,[]]")
end)

test("light userdata can be skipped", function()
    local pointer = debug.upvalueid(function() return cjson end, 1)
    cjson.encode_skip_unsupported_value_types(true)
    equal(cjson.encode({ a = pointer, b = 1 }), '{"b":1}')
    equal(cjson.encode({ pointer, 1 }), "[1]")
end)

test("array index of 2^32 and above", function()
    local list = { [2] = "x", [2^32 + 1 | 0] = "b" }
    fails("excessively sparse array", cjson.encode, list)
    cjson.encode_sparse_array(true)
    cjson.encode_sort_keys(true)
    equal(cjson.encode(list), '{"2":"x","4294967297":"b"}')
end)

test("__len of 2^32 and above", function()
    fails("array too long", cjson.encode, setmetatable({}, {
        __len = function() return 2^32 + 1 end
    }))
end)

-- encode() called by a metamethod or finalizer while encode() is running

local nested = '["before",["[\\"inner\\"]"],"after"]'

test("encode in a metamethod", function()
    local inner = hook(function() return cjson.encode({ "inner" }) end)
    cjson.encode_escape_forward_slash(false)
    equal(cjson.encode({ "before", inner, "after" }), nested)
    equal(cjson.encode({ "before", inner, "after" }), nested)
end)

test("encode in a metamethod, without buffer", function()
    cjson.encode_keep_buffer(false)
    local inner = hook(function() return cjson.encode({ "inner" }) end)
    equal(cjson.encode({ "before", inner, "after" }), nested)
end)

test("encode in a metamethod, sorted keys", function()
    cjson.encode_sort_keys(true)
    local large = {}
    for i = 1, 3000 do large["key" .. i] = i end
    local text = cjson.encode(large)
    local inner = hook(function() return #cjson.encode(large) end)
    equal(cjson.encode({ a = inner, b = 2, c = { d = inner } }),
          ('{"a":[%d],"b":2,"c":{"d":[%d]}}'):format(#text, #text))
end)

test("options changed in a metamethod", function()
    local inner = hook(function()
        cjson.encode_keep_buffer(false)
        cjson.encode({ 1 })
        cjson.encode_keep_buffer(true)
        cjson.encode_keep_buffer(false)
        cjson.encode_sort_keys(true)
        return "inner"
    end)
    equal(cjson.encode({ "before", inner, { b = 2, a = 1 } }),
          '["before",["inner"],{"a":1,"b":2}]')
    cjson.encode_keep_buffer(true)
    cjson.encode_sort_keys(false)
    equal(cjson.encode({ "after" }), '["after"]')
end)

test("keys removed in a metamethod, sorted keys", function()
    cjson.encode_sort_keys(true)
    local root = {}
    local function key(i) return ("key-%02d-"):format(i) .. ("x"):rep(100) end
    for i = 1, 20 do root[key(i)] = i end
    root["a\n"] = hook(function()
        for i = 1, 20 do root[key(i)] = nil end
        collectgarbage()
        for i = 1, 1000 do root[i] = ("y"):rep(107) .. i end
        return 0
    end)
    local expected = { '"a\\n":[0]' }
    for i = 1, 20 do expected[#expected + 1] = ('"%s":null'):format(key(i)) end
    equal(cjson.encode(root), "{" .. table.concat(expected, ",") .. "}")
end)

test("error in a metamethod", function()
    local broken = hook(function() error("broken", 0) end)
    local reason = {}
    for _, keep in ipairs { true, false } do
        cjson.encode_keep_buffer(keep)
        fails("broken", cjson.encode, { "before", broken })
        equal(cjson.encode({ "after" }), '["after"]')
        local ok, result = pcall(cjson.encode, hook(function() error(reason) end))
        equal(ok, false)
        equal(result, reason)
    end
end)

test("encode in a finalizer", function()
    cjson.encode_sort_keys(true)
    collectgarbage("incremental", 100, 400)
    local calls = 0
    local function garbage()
        setmetatable({}, { __gc = function()
            calls = calls + 1
            cjson.encode({ x = "finalizer", y = calls })
            garbage()
        end })
    end
    for i = 1, 50 do garbage() end
    -- Lua allocates memory for long keys, which starts the garbage collection
    local data, expected = {}, {}
    for i = 1, 200 do
        local key = ("%03d-"):format(i) .. ("x"):rep(100)
        data[key] = setmetatable({ i }, {})
        expected[i] = ('"%s":[%d]'):format(key, i)
    end
    expected = "{" .. table.concat(expected, ",") .. "}"
    for i = 1, 300 do equal(cjson.encode(data), expected) end
    assert(calls > 0, "no finalizer was called")
end)

-- One test, called in a process of its own
if arg[1] then
    local current = tests[tonumber(arg[1])]
    local ok, message = pcall(current.func)
    if not ok then
        print("  " .. tostring(message):sub(1, 200))
        io.stdout:flush()
    end
    os.exit(ok)
end

print("Module: " .. tostring(package.searchpath("cjson", package.cpath)))

local failed = 0
for i, current in ipairs(tests) do
    local command = ('"%s" "%s" %d'):format(arg[-1], arg[0], i)
    if package.config:sub(1, 1) == "\\" then
        command = '"' .. command .. '"' -- cmd.exe removes the outer quotes
    end
    io.stdout:flush()
    local ok, _, code = os.execute(command)
    if ok then
        print("ok      " .. current.name)
    else
        failed = failed + 1
        print(("FAILED  %s (exit code %s)"):format(current.name, tostring(code)))
    end
end

print(("==> Summary: %d of %d tests failed"):format(failed, #tests))
os.exit(failed == 0)
