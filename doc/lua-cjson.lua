-- Pandoc filter for lua-cjson.html. It adds the functions and values which
-- README.md describes to doc/lua-cjson.md.in and compares the page with
-- lua_cjson.c. A dead link, an undocumented function or value and the
-- documentation of one that does not exist are errors and stop the build.
--
-- Metadata: readme = README.md, source = lua_cjson.c

local stringify = pandoc.utils.stringify

-- Heading of the page after which the additions are inserted
local ADDITIONS = "additions-by-openresty"

-- Described in doc/lua-cjson.md.in
local DROPPED = { encode_number_precision = true }

-- Chapters whose sections are named like the functions and values
local CHAPTERS = {
   ["module"] = true, ["decoding"] = true, ["encoding"] = true,
   ["additions-by-openresty"] = true, ["variables"] = true,
}

local function readFile (name)
   local file = assert(io.open(name, "r"))
   local text = file:read("a")
   file:close()
   return text
end

-- The chapter "Additions" of README.md without its links to the contents
local function additions (readme)
   local result = pandoc.Blocks({})
   local inside, dropped, found = false, false, false
   for _, block in ipairs(readme.blocks) do
      if block.t == "Header" and block.level == 1 then
         inside = block.identifier == "additions"
         found = found or inside
      else
         if block.t == "Header" and block.level == 2 then
            dropped = DROPPED[block.identifier]
         end
         if inside and not dropped
            and stringify(block) ~= "Back to TOC" then
            result:insert(block)
         end
      end
   end
   assert(found, "lua-cjson docs: no chapter Additions in README.md")
   return result
end

local function insertAdditions (blocks, new)
   local result = pandoc.Blocks({})
   local inside, done = false, false
   for _, block in ipairs(blocks) do
      if block.t == "Header" and block.level == 1 then
         if inside then
            result:extend(new)
            done = true
         end
         inside = block.identifier == ADDITIONS
      end
      result:insert(block)
   end
   assert(done, "lua-cjson docs: no place for the additions")
   return result
end

local function documentedNames (blocks)
   local found, inside = {}, false
   for _, block in ipairs(blocks) do
      if block.t == "Header" and block.level == 1 then
         inside = CHAPTERS[block.identifier]
      elseif block.t == "Header" and block.level == 2 and inside then
         found[stringify(block)] = true
      end
   end
   return found
end

-- Functions and values of the module table in lua_cjson_new()
local function compareNames (blocks, source)
   local documented = documentedNames(blocks)
   local missing = pandoc.List()
   local body = assert(source:match("\nstatic int lua_cjson_new(%b())"),
                       "lua-cjson docs: no lua_cjson_new() in lua_cjson.c")
   body = source:match("\nstatic int lua_cjson_new%b()\n(%b{})")
   local list = assert(body:match("luaL_Reg reg%[%] = (%b{});"),
                       "lua-cjson docs: no function table in lua_cjson.c")

   local function check (name)
      if not documented[name] then
         missing:insert(name)
      end
      documented[name] = nil
   end
   for name in list:gmatch('{ "([%w_]+)"') do
      check(name)
   end
   for name in body:gmatch('lua_setfield%(l, %-2, "([%w_]+)"%)') do
      check(name)
   end
   for name in pairs(documented) do
      missing:insert(name .. " (only in the documentation)")
   end
   if #missing > 0 then
      missing:sort()
      error("lua-cjson docs: not documented: " .. table.concat(missing, ", "))
   end
end

local function checkLinks (doc)
   local ids = {}
   doc:walk({
      Header = function (header)
         assert(not ids[header.identifier],
                "lua-cjson docs: two headings with the id " .. header.identifier)
         ids[header.identifier] = true
      end
   })
   doc:walk({
      Link = function (link)
         local id = link.target:match("^#(.+)$")
         assert(not id or ids[id], "lua-cjson docs: no heading for the link #"
                .. tostring(id))
      end
   })
end

function Pandoc (doc)
   local readme = pandoc.read(readFile(stringify(doc.meta.readme)), "gfm")
   doc.blocks = insertAdditions(doc.blocks, additions(readme))
   compareNames(doc.blocks, readFile(stringify(doc.meta.source)))
   checkLinks(doc)
   doc.meta.readme, doc.meta.source = nil, nil
   return doc
end
