--- Adds padlocks and middle clicks to the item buttons in the game's own bag windows.
-- The game's click handler uses the item on any click other than a left click, so middle clicks are watched separately
-- and never registered with it. Nothing is written to the game's buttons, which would block them from using items.
-- @module buttons
local _, ziplock = ...
local bags = ziplock.bags
local locks = ziplock.locks

local buttons = {}
ziplock.buttons = buttons

local PADLOCK_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK"
-- The padlock leaves the right and bottom edges of its texture empty.
local PADLOCK_TEXTURE_EDGE = 28 / 32
local PADLOCK_SIZE = 14
local PADLOCK_OFFSET = 2
-- Above the overlay that darkens items during a search.
local PADLOCK_SUBLEVEL = 7

local Buttons = {}
Buttons.__index = Buttons

--- Turn a texture into a padlock in the bottom left corner of its parent.
-- @param texture table: Texture to change.
function buttons.style_padlock(texture)
   texture:SetTexture(PADLOCK_TEXTURE)
   texture:SetTexCoord(0, PADLOCK_TEXTURE_EDGE, 0, PADLOCK_TEXTURE_EDGE)
   texture:SetSize(PADLOCK_SIZE, PADLOCK_SIZE)
   texture:SetPoint("BOTTOMLEFT", PADLOCK_OFFSET, PADLOCK_OFFSET)
end

--- Create the additions to the bag windows. Call `attach` to add them.
-- @param saved table: Locks by bag and slot.
-- @param on_middle_click function: Called with the item button that was clicked.
-- @return table: The additions.
function buttons.new(saved, on_middle_click)
   assert(type(saved) == "table", "saved must be a table")
   assert(type(on_middle_click) == "function", "on_middle_click must be a function")

   return setmetatable({
      saved = saved,
      -- Shared by every button, instead of creating a function for each.
      on_mouse_up = function(button, mouse_button)
         if mouse_button == "MiddleButton" and bags.is_carried(button:GetBagID()) then
            on_middle_click(button)
         end
      end,
      is_hooked = {},
      padlocks = {},
   }, Buttons)
end

--- List the game's bag windows, for both separate and combined bags.
-- The game has a function for this, but calling it from an addon would block its buttons from using items.
-- @return table: List of frames.
local function list_windows()
   local windows = { ContainerFrameCombinedBags }
   for _, window in ipairs(ContainerFrameContainer.ContainerFrames) do
      table.insert(windows, window)
   end
   return windows
end

--- Start adding padlocks and middle clicks to the bag windows.
function Buttons:attach()
   for _, window in ipairs(list_windows()) do
      hooksecurefunc(window, "UpdateItems", function()
         self:update_window(window)
      end)
   end
end

--- Create the padlock of an item button.
-- @param button table: Item button.
-- @return table: Texture of the padlock.
function Buttons:add_padlock(button)
   local padlock = button:CreateTexture(nil, "OVERLAY", nil, PADLOCK_SUBLEVEL)
   buttons.style_padlock(padlock)
   self.padlocks[button] = padlock
   return padlock
end

--- Watch the item buttons of a bag window for middle clicks, and show padlocks on the locked slots.
-- The game calls this on every bag change while the window is open, so it only creates what is missing.
-- @param window table: Bag window.
function Buttons:update_window(window)
   for _, button in ipairs(window.Items) do
      if not self.is_hooked[button] then
         self.is_hooked[button] = true
         button:HookScript("OnMouseUp", self.on_mouse_up)
      end

      local is_locked = locks.get(self.saved, button:GetBagID(), button:GetID()) ~= nil
      local padlock = self.padlocks[button]
      if is_locked and not padlock then
         padlock = self:add_padlock(button)
      end
      if padlock then
         padlock:SetShown(is_locked)
      end
   end
end

--- Update the padlocks in every open bag window. Call this when the locks change.
function Buttons:refresh()
   for _, window in ipairs(list_windows()) do
      if window:IsShown() then
         self:update_window(window)
      end
   end
end

return buttons
