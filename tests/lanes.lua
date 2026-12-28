-- Lua CJSON in several threads at once: every lane converts its own numbers.
-- Requires Lua Lanes and an installed Lua CJSON module.
--
-- Usage: lua lanes.lua [lanes [conversions [runs]]]
--
-- Without thread support (see MULTIPLE_THREADS in the manual) the internal
-- number conversion crashes the whole process. Therefore every run gets a
-- process of its own.

local LANES = 4
local CONVERSIONS = 100000
local RUNS = 3
local TIMEOUT = 60              -- seconds, broken memory may also loop forever

local function convert(count, offset)
    local cjson = require "cjson"
    local wrong, example = 0, nil

    local function check(got, expected)
        if got ~= expected then
            wrong = wrong + 1
            example = example or ("%s instead of %s"):format(got, expected)
        end
    end

    for i = 1, count do
        local number = offset + i + i / 7
        check(cjson.encode({ number }), ("[%.14g]"):format(number))
        -- 17 digits need the big number arithmetic of strtod()
        check(cjson.decode(("[%.17g]"):format(number))[1], number)
    end

    return wrong, example
end

-- One run, called in a process of its own
local function run(lane_count, count)
    local lanes = require "lanes".configure()
    local start = lanes.gen("*", convert)
    local running = {}
    local ok = true

    for i = 1, lane_count do
        running[i] = start(count, i * 1000000)
    end
    for i = 1, lane_count do
        local finished, wrong, example = running[i]:join(TIMEOUT)
        if not finished then
            print(("  lane %d: %s"):format(i, tostring(wrong or "timeout")))
            ok = false
        elseif wrong > 0 then
            print(("  lane %d: %d wrong results, %s"):format(i, wrong, example))
            ok = false
        end
    end

    io.stdout:flush()
    os.exit(ok)
end

if arg[1] == "run" then
    run(tonumber(arg[2]), tonumber(arg[3]))
end

local lane_count = tonumber(arg[1]) or LANES
local count = tonumber(arg[2]) or CONVERSIONS
local runs = tonumber(arg[3]) or RUNS

local command = ('"%s" "%s" run %d %d'):format(arg[-1], arg[0], lane_count, count)
if package.config:sub(1, 1) == "\\" then
    command = '"' .. command .. '"'     -- cmd.exe removes the outer quotes
end

print("Module: " .. tostring(package.searchpath("cjson", package.cpath)))
print(("%d runs, %d lanes, %d conversions per lane"):format(runs, lane_count, count))

local failed = 0
for i = 1, runs do
    io.stdout:flush()
    local ok, _, code = os.execute(command)
    if ok then
        print(("Run %d: ok"):format(i))
    else
        failed = failed + 1
        print(("Run %d: FAILED, exit code %s"):format(i, tostring(code)))
    end
end

print(("==> Summary: %d of %d runs failed"):format(failed, runs))
os.exit(failed == 0)
