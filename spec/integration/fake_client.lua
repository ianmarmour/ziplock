--- Stands in for the parts of the game client that the addon uses.
-- Moves and sorts take effect after a delay, as they do on a real server, and time only passes in `advance`.
-- @module spec.integration.fake_client
local loader = require("spec.loader")

local fake_client = {}

local LATENCY = 0.15
local FRAME_TIME = 1 / 60
local REAGENT_BAG = 5
local IS_REAGENT_POSITION = 17

-- Functions that return true while the player is in a state where picking up an item fails or does something else.
fake_client.PLAYER_STATES = {
   "InRepairMode",
   "SpellCanTargetItem",
   "SpellCanTargetItemID",
   "SpellIsTargeting",
   "UnitIsDeadOrGhost",
}

local Client = {}
Client.__index = Client

--- Create a client and install its functions as globals.
-- @param options table: `items` with an `id`, `name`, `max_count`, and optionally `is_reagent` for each letter, and
-- `sizes` with the number of slots by bag index.
-- @return table: The client.
function fake_client.new(options)
   local client = setmetatable({
      now = 100,
      items = options.items,
      items_by_id = {},
      sizes = options.sizes,
      contents = {},
      busy = {},
      requests = {},
      reads = 0,
      frames = {},
      ignored_bags = {},
      is_in_combat = false,
      is_refusing = false,
   }, Client)
   for _, item in pairs(options.items) do
      client.items_by_id[item.id] = item
   end
   for bag = 0, REAGENT_BAG do
      client.contents[bag] = {}
      client.busy[bag] = {}
   end
   client:install_items()
   client:install_frames()
   client:install_menus()
   return client
end

--- Put items in a bag at once.
-- @param bag number: Bag index.
-- @param text string: One letter per slot, where "." is an empty slot.
function Client:fill(bag, text)
   for slot = 1, #text do
      local item = self.items[text:sub(slot, slot)]
      self.contents[bag][slot] = item and { id = item.id, count = 1 }
   end
end

--- Write the contents of a bag as text.
-- @param bag number: Bag index.
-- @return string: One letter per slot, where "." is an empty slot.
function Client:describe(bag)
   local letters = {}
   for slot = 1, self.sizes[bag] or 0 do
      letters[slot] = "."
      local stack = self.contents[bag][slot]
      for letter, item in pairs(self.items) do
         if stack and stack.id == item.id then
            letters[slot] = letter
         end
      end
   end
   return table.concat(letters)
end

--- Send an event to every frame registered for it.
-- @param event string: Name of the event.
-- @param ... any: Arguments of the event.
function Client:fire(event, ...)
   for _, frame in ipairs(self.frames) do
      if frame.events[event] then
         frame.scripts.OnEvent(frame, event, ...)
      end
   end
end

--- Let time pass, answering requests and updating frames.
-- @param seconds number: Seconds to pass.
function Client:advance(seconds)
   local finish_at = self.now + seconds
   while self.now < finish_at do
      self.now = self.now + FRAME_TIME
      while self.requests[1] and self.requests[1].at <= self.now do
         table.remove(self.requests, 1).answer()
      end
      for _, frame in ipairs(self.frames) do
         if frame.is_shown and frame.scripts.OnUpdate then
            frame.scripts.OnUpdate(frame, FRAME_TIME)
         end
      end
   end
end

--- Ask the server for something.
-- @param answer function: Called when the server answers.
function Client:request(answer)
   table.insert(self.requests, { at = self.now + LATENCY, answer = answer })
end

--- Report changed bags to the addon and the bag windows.
-- @param changed_bags table: Set of bag indexes.
function Client:report_changes(changed_bags)
   for bag in pairs(changed_bags) do
      self:fire("BAG_UPDATE", bag)
   end
   self.window:UpdateItems()
   self:fire("BAG_UPDATE_DELAYED")
end

--- Check whether a bag accepts a stack.
-- @param bag number: Bag index.
-- @param stack table or nil: Stack to check.
-- @return boolean: true when the stack can go in the bag.
function Client:is_accepted(bag, stack)
   return bag ~= REAGENT_BAG or stack == nil or self.items_by_id[stack.id].is_reagent == true
end

--- Swap two slots, or fill up a stack of the same item.
-- @param from table: Slot to move from, with a `bag` and a `slot`.
-- @param to table: Slot to move to, with a `bag` and a `slot`.
function Client:swap(from, to)
   local moved = self.contents[from.bag][from.slot]
   local other = self.contents[to.bag][to.slot]
   local max_count = self.items_by_id[moved.id].max_count
   if other and other.id == moved.id and other.count < max_count then
      local total = moved.count + other.count
      other.count = math.min(total, max_count)
      moved.count = total - other.count
      if moved.count == 0 then
         self.contents[from.bag][from.slot] = nil
      end
   else
      self.contents[from.bag][from.slot] = other
      self.contents[to.bag][to.slot] = moved
   end
end

--- Pick up a stack, or drop the one on the cursor.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
function Client:pick_up(bag, slot)
   assert(not self.player_state, "an item was picked up while " .. tostring(self.player_state))
   local stack = self.contents[bag][slot]
   local from = self.cursor
   if self.busy[bag][slot] then
      return
   end
   if not from then
      if stack then
         self.cursor = { bag = bag, slot = slot }
         self.busy[bag][slot] = true
      end
      return
   end

   local moved = self.contents[from.bag][from.slot]
   if self.is_refusing or not self:is_accepted(bag, moved) or not self:is_accepted(from.bag, stack) then
      return
   end
   self.cursor = nil
   self.busy[bag][slot] = true
   local to = { bag = bag, slot = slot }
   self:request(function()
      self:swap(from, to)
      self.busy[from.bag][from.slot] = nil
      self.busy[to.bag][to.slot] = nil
      self:report_changes({ [from.bag] = true, [to.bag] = true })
   end)
end

--- Put the stack on the cursor back.
function Client:clear_cursor()
   if self.cursor then
      self.busy[self.cursor.bag][self.cursor.slot] = nil
      self.cursor = nil
   end
end

--- Sort the bags by item ID, as the game's own sort would.
function Client:sort()
   self:request(function()
      local stacks = {}
      local open_slots = {}
      for bag = 0, REAGENT_BAG - 1 do
         for slot = 1, self.sizes[bag] or 0 do
            if not self.ignored_bags[bag] then
               table.insert(open_slots, { bag = bag, slot = slot })
               table.insert(stacks, self.contents[bag][slot])
               self.contents[bag][slot] = nil
            end
         end
      end
      table.sort(stacks, function(left, right)
         return left.id < right.id
      end)
      for index, stack in ipairs(stacks) do
         self.contents[open_slots[index].bag][open_slots[index].slot] = stack
      end
      self:report_changes({ [0] = true, [1] = true })
   end)
end

--- Install the item and cursor functions.
function Client:install_items()
   _G.Enum = {
      BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = REAGENT_BAG },
      BagSlotFlags = {
         DisableAutoSort = 1,
         ClassEquipment = 2,
         ClassConsumables = 4,
         ClassProfessionGoods = 8,
         ClassJunk = 16,
         ClassQuestItems = 32,
         ClassReagents = 64,
      },
      ItemClass = { Container = 1 },
   }
   _G.BAG_NAME_BACKPACK = "Backpack"
   _G.BAG_NAME_BAG_1 = "Bag 1"
   _G.BAG_NAME_BAG_2 = "Bag 2"
   _G.BAG_NAME_BAG_3 = "Bag 3"
   _G.BAG_NAME_BAG_4 = "Bag 4"
   _G.BAG_NAME_BAG_REAGENT = "Reagent Bag"

   _G.C_Container = {
      GetContainerNumSlots = function(bag)
         return self.sizes[bag] or 0
      end,
      GetContainerNumFreeSlots = function()
         return 0, 0
      end,
      GetBackpackAutosortDisabled = function()
         return self.ignored_bags[0] == true
      end,
      GetBagSlotFlag = function(bag, flag)
         return flag == Enum.BagSlotFlags.DisableAutoSort and self.ignored_bags[bag] == true
      end,
      GetContainerItemInfo = function(bag, slot)
         self.reads = self.reads + 1
         local stack = self.contents[bag][slot]
         if not stack then
            return nil
         end
         return {
            itemID = stack.id,
            stackCount = stack.count,
            hyperlink = self.items_by_id[stack.id].name,
            isLocked = self.busy[bag][slot] == true,
         }
      end,
      GetContainerItemID = function(bag, slot)
         local stack = self.contents[bag][slot]
         return stack and stack.id
      end,
      PickupContainerItem = function(bag, slot)
         self:pick_up(bag, slot)
      end,
      SortBags = function()
         self:sort()
      end,
   }
   _G.C_Item = {
      GetItemNameByID = function(item)
         return self.items_by_id[item] and self.items_by_id[item].name or item
      end,
      GetItemInfo = function(item_id)
         local values = {}
         values[IS_REAGENT_POSITION] = self.items_by_id[item_id].is_reagent == true
         return unpack(values, 1, IS_REAGENT_POSITION)
      end,
   }

   _G.ClearCursor = function()
      self:clear_cursor()
   end
   _G.GetCursorInfo = function()
      if self.cursor then
         return "item"
      end
      return nil
   end
   _G.InCombatLockdown = function()
      return self.is_in_combat
   end
   for _, name in ipairs(fake_client.PLAYER_STATES) do
      _G[name] = function()
         return self.player_state == name
      end
   end
   _G.GetTime = function()
      return self.now
   end
end

--- Create a stand-in for a texture.
-- @return table: Texture that remembers whether it is shown.
local function create_texture()
   local texture = { is_shown = true }
   for _, name in ipairs({ "SetTexture", "SetTexCoord", "SetSize", "SetPoint", "SetDrawLayer" }) do
      texture[name] = function() end
   end
   function texture:SetShown(is_shown)
      self.is_shown = is_shown
   end
   return texture
end

--- Create a stand-in for an item button in the bag window.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @return table: The button.
local function create_item_button(bag, slot)
   local button = {}
   function button:GetBagID()
      return bag
   end
   function button:GetID()
      return slot
   end
   function button:CreateTexture()
      self.padlock = create_texture()
      return self.padlock
   end
   function button:HookScript(script, handler)
      assert(script == "OnMouseUp" and not self.on_mouse_up, "the button was hooked twice")
      self.on_mouse_up = handler
   end
   return button
end

--- Install the frame functions and a combined bag window.
function Client:install_frames()
   _G.CreateFrame = function()
      local frame = { events = {}, scripts = {}, is_shown = true }
      function frame:RegisterEvent(event)
         self.events[event] = true
      end
      function frame:UnregisterEvent(event)
         self.events[event] = nil
      end
      function frame:SetScript(script, handler)
         self.scripts[script] = handler
      end
      function frame:SetShown(is_shown)
         self.is_shown = is_shown
      end
      function frame:Hide()
         self.is_shown = false
      end
      table.insert(self.frames, frame)
      return frame
   end
   _G.hooksecurefunc = function(owner, name, hook)
      local original = owner[name]
      owner[name] = function(...)
         original(...)
         hook(...)
      end
   end

   self.window = { Items = {} }
   function self.window.UpdateItems() end
   function self.window.IsShown()
      return true
   end
   self.buttons = {}
   for bag = 0, REAGENT_BAG do
      self.buttons[bag] = {}
      for slot = 1, self.sizes[bag] or 0 do
         self.buttons[bag][slot] = create_item_button(bag, slot)
         table.insert(self.window.Items, self.buttons[bag][slot])
      end
   end
   _G.ContainerFrameCombinedBags = self.window
   _G.ContainerFrameContainer = { ContainerFrames = {} }
end

--- Create a stand-in for a menu entry, which can hold more entries.
-- @param text string or nil: Label of the entry.
-- @param on_click function or nil: Called when the entry is clicked.
-- @return table: The entry.
local function create_entry(text, on_click)
   local entry = { text = text, on_click = on_click, entries = {} }
   for _, kind in ipairs({ "CreateButton", "CreateTitle", "CreateDivider", "CreateFrame" }) do
      entry[kind] = function(self, child_text, child_on_click)
         local child = create_entry(child_text, child_on_click)
         child.kind = kind
         table.insert(self.entries, child)
         return child
      end
   end
   function entry:SetGridMode(_, columns)
      self.columns = columns
   end
   function entry:SetMaximumWidth() end
   function entry:AddInitializer(initializer)
      self.initializer = initializer
   end
   function entry:SetTooltip(fill)
      self.fill_tooltip = fill
   end
   return entry
end

--- Install the menu and tooltip functions.
function Client:install_menus()
   _G.MenuConstants = { HorizontalGridDirection = 3 }
   _G.MenuUtil = {
      CreateContextMenu = function(owner, generator)
         self.menu = create_entry()
         generator(owner, self.menu)
      end,
   }
   for _, name in ipairs({ "GameTooltip_SetTitle", "GameTooltip_AddNormalLine", "GameTooltip_AddInstructionLine" }) do
      _G[name] = function(tooltip, text)
         table.insert(tooltip, text)
      end
   end
end

--- Start or end combat.
-- @param is_in_combat boolean: true to start combat.
function Client:set_combat(is_in_combat)
   self.is_in_combat = is_in_combat
   if not is_in_combat then
      self:fire("PLAYER_REGEN_ENABLED")
   end
end

--- Load the addon as the game would.
-- @param saved table or nil: Locks saved by an earlier session.
function Client:load_addon(saved)
   _G.ZiplockLocks = saved
   loader.load_modules(loader.list_modules())
   self:fire("ADDON_LOADED", "ziplock")
   self.window:UpdateItems()
   self:fire("BAG_UPDATE_DELAYED")
end

--- Middle click a slot in the bag window.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @return table or nil: The menu that opened, or nil when none did.
function Client:middle_click(bag, slot)
   self.menu = nil
   self.buttons[bag][slot]:on_mouse_up("MiddleButton")
   return self.menu
end

--- Find a menu entry by its label.
-- @param parent table: Menu, or entry with a submenu.
-- @param text string: Label to find.
-- @return table or nil: The entry, or nil when there is none.
function fake_client.find_entry(parent, text)
   for _, entry in ipairs(parent.entries) do
      if entry.text == text then
         return entry
      end
   end
   return nil
end

return fake_client
