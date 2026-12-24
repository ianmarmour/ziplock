--- Tests the script that writes the notes of a release.

--- Run the script on changes.
-- @param ... string: Text of each change, oldest first.
-- @return string: The notes.
local function write_notes(...)
   local paths = {}
   for _, text in ipairs({ ... }) do
      local path = os.tmpname()
      local file = assert(io.open(path, "w"))
      assert(file:write(text))
      file:close()
      table.insert(paths, path)
   end

   local process = assert(io.popen("lua5.1 scripts/release_notes.lua " .. table.concat(paths, " ")))
   local notes = process:read("*a")
   process:close()
   for _, path in ipairs(paths) do
      assert(os.remove(path))
   end
   return notes
end

describe("release_notes", function()
   it("keeps the first sentence and the list of changes", function()
      local notes = write_notes([[
Speed up the sort

Sorts now take two rounds on WoW Forever 1.60.1, e.g. for full bags. This is
a longer explanation.

- Swap items in bulk
- Start the next round
  once the last one is confirmed

## Testing

Ran the tests.

- 45 unit tests

---
A footer
]])

      assert.equal(
         [[
Sorts now take two rounds on WoW Forever 1.60.1, e.g. for full bags.

- Swap items in bulk
- Start the next round
  once the last one is confirmed
]],
         notes
      )
   end)

   it("takes the sentence from the oldest change and the points from all of them", function()
      local notes = write_notes("One\n\nAdds one.\n\n- Add one\n", "Two\n\nFixes one.\n\n* Fix one\n* Test one\n")

      assert.equal("Adds one.\n\n- Add one\n- Fix one\n- Test one\n", notes)
   end)

   it("uses the title when the description leaves something out", function()
      assert.equal("Fix the menu.\n\n- Fix the menu\n", write_notes("Fix the menu\n"))
      assert.equal("Fix the menu.\n\n- Fix the menu\n", write_notes("Fix the menu\n\n## Testing\n\nRan it.\n"))
      assert.equal("Fix the menu.\n\n- Fix a click\n", write_notes("Fix the menu\n\n- Fix a click\n"))
      assert.equal("It opens again.\n\n- Fix the menu\n", write_notes("Fix the menu\n\nIt opens again.\n"))
   end)

   it("reads descriptions with headings and Windows line endings", function()
      local notes = write_notes("Title\r\n\r\n## Summary\r\n\r\nIt works. Really.\r\n\r\n## Changes\r\n\r\n- Fix\r\n")

      assert.equal("It works.\n\n- Fix\n", notes)
   end)
end)
