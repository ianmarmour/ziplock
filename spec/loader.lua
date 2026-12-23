--- Loads the addon's files the way the game does, passing each one the addon's name and shared table.
-- @module spec.loader
local loader = {}

local SOURCE_DIRECTORY = "src/"
local ADDON_NAME = "ziplock"

--- Load modules in order into a new shared table.
-- @param names table: List of module names.
-- @return table: The shared table, with each module under its own name.
function loader.load_modules(names)
   local namespace = {}
   for _, name in ipairs(names) do
      assert(loadfile(SOURCE_DIRECTORY .. name .. ".lua"))(ADDON_NAME, namespace)
   end
   return namespace
end

--- List the modules in the addon's toc file, in the order the game loads them.
-- @return table: List of module names.
function loader.list_modules()
   local names = {}
   for line in io.lines(SOURCE_DIRECTORY .. ADDON_NAME .. ".toc") do
      local name = line:match("^([%w_]+)%.lua%s*$")
      if name then
         table.insert(names, name)
      end
   end
   return names
end

return loader
