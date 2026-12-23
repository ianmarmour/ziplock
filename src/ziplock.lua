--- Starts the addon and connects its parts to the game's events.
-- @module ziplock
local addon_name, ziplock = ...

local frame = CreateFrame("Frame")
local item_buttons
local item_mover

--- Run the mover on every frame while it has work, but never during combat.
-- A hidden frame costs nothing, and it still receives events.
local function update_mover_frame()
   frame:SetShown(item_mover:is_active() and not InCombatLockdown())
end

--- Set up the parts of the addon, once the saved locks are available.
local function start()
   ZiplockLocks = ZiplockLocks or {}
   local saved = ZiplockLocks

   item_mover = ziplock.mover.new(saved, ziplock.bags)

   local menu_options = {
      saved = saved,
      on_change = function()
         item_buttons:refresh()
         item_mover:start_locks(GetTime())
         update_mover_frame()
      end,
   }
   item_buttons = ziplock.buttons.new(saved, function(button)
      ziplock.menu.open(button, menu_options)
   end)
   item_buttons:attach()

   hooksecurefunc(C_Container, "SortBags", function()
      item_mover:start_sort(GetTime())
      update_mover_frame()
   end)

   frame:RegisterEvent("BAG_UPDATE")
   frame:RegisterEvent("BAG_UPDATE_DELAYED")
   frame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

local event_handlers = {
   ADDON_LOADED = function(loaded_name)
      if loaded_name == addon_name then
         frame:UnregisterEvent("ADDON_LOADED")
         start()
      end
   end,

   BAG_UPDATE = function()
      item_mover:handle_change(GetTime())
   end,

   BAG_UPDATE_DELAYED = function()
      item_mover:start_locks(GetTime())
      update_mover_frame()
   end,

   -- Combat ended.
   PLAYER_REGEN_ENABLED = update_mover_frame,
}

frame:Hide()
frame:SetScript("OnUpdate", function()
   item_mover:step(GetTime())
   update_mover_frame()
end)
frame:SetScript("OnEvent", function(_, event, ...)
   event_handlers[event](...)
end)
frame:RegisterEvent("ADDON_LOADED")
