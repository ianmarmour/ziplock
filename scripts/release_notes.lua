--- Writes the notes of a release: one sentence, and then a list of the changes in it.
-- Every argument is a file with one change, oldest first. It holds the title, an empty line, and the description of a
-- pull request. The sentence is the first one of the oldest change, because later ones often follow up on it.
-- Usage: lua5.1 scripts/release_notes.lua <change>...
-- @module release_notes

local TESTING_HEADING = "^#+%s*Testing"
local HEADING = "^#"
local BULLET = "^[-*+]%s+(.+)$"
-- An abbreviation such as "e.g." is followed by a lowercase letter, and doesn't end the sentence.
local FIRST_SENTENCE = "^(.-[.!?])%s+%L"

--- Read a change, leaving out how it was tested.
-- @param path string: Path to the file.
-- @return table: The change, with its `title` and the `lines` of its description.
local function read_change(path)
   local title
   local lines = {}
   for line in io.lines(path) do
      line = line:gsub("%s+$", "")
      if not title then
         title = line
      elseif line:find(TESTING_HEADING) then
         break
      else
         table.insert(lines, line)
      end
   end
   assert(title and title ~= "", "no title in " .. path)
   return { title = title, lines = lines }
end

--- Get the first sentence of a change's introduction, or its title if it has none.
-- @param change table: Change with a `title` and `lines`.
-- @return string: The sentence.
local function get_sentence(change)
   local introduction = {}
   for _, line in ipairs(change.lines) do
      local is_text = line ~= "" and not line:find(HEADING) and not line:find(BULLET)
      if is_text then
         table.insert(introduction, line)
      elseif #introduction > 0 then
         break
      end
   end

   if #introduction == 0 then
      return (change.title:gsub("%.$", "")) .. "."
   end
   local text = table.concat(introduction, " ")
   return text:match(FIRST_SENTENCE) or text
end

--- List the bullet points of a change, or its title if it has none.
-- @param change table: Change with a `title` and `lines`.
-- @return table: List of bullet points in Markdown. One that was wrapped or has points below it takes several lines.
local function list_bullets(change)
   local bullets = {}
   local is_in_bullet = false
   for _, line in ipairs(change.lines) do
      local text = line:match(BULLET)
      if text then
         table.insert(bullets, "- " .. text)
         is_in_bullet = true
      elseif line == "" or line:find(HEADING) then
         is_in_bullet = false
      elseif is_in_bullet then
         bullets[#bullets] = bullets[#bullets] .. "\n" .. line
      end
   end

   if #bullets == 0 then
      return { "- " .. change.title }
   end
   return bullets
end

local paths = { ... }
assert(#paths > 0, "usage: release_notes.lua <change>...")

local sentence
local bullets = {}
for _, path in ipairs(paths) do
   local change = read_change(path)
   sentence = sentence or get_sentence(change)
   for _, bullet in ipairs(list_bullets(change)) do
      table.insert(bullets, bullet)
   end
end
io.write(sentence, "\n\n", table.concat(bullets, "\n"), "\n")
