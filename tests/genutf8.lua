-- Lua version of genutf8.pl
-- Create test comparison data using a different UTF-8 implementation.

-- The generated utf8.dat file must have the following MD5 sum:
--       cff03b039d850f370a7362f3313e5268
local filename = os.getenv("TEMP").."\\".."utf8.dat"

-- Generate all codepoints except the surrogates D800-DFFF
local function generate_utf8_data()
    local chunks = {}

    -- Range 1: 0 to D7FF
    for i = 0, 0xD7FF do
        table.insert(chunks, utf8.char(i))
    end

    -- Range 2: E000 to 10FFFF (supplementary codepoints)
    for i = 0xE000, 0x10FFFF do
        table.insert(chunks, utf8.char(i))
    end

    return table.concat(chunks)
end

local data = generate_utf8_data()

-- Binary mode, Windows would convert the line ends otherwise
local file, err = io.open(filename, "wb")
if not file then
    error("Cannot open " .. filename .. ": " .. err)
end

file:write(data)
file:close()

print("File " .. filename .. " created.")
