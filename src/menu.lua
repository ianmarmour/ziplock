--- Shows the menu for locking an item to a slot.
-- @module menu
local _, ziplock = ...
local bags = ziplock.bags
local buttons = ziplock.buttons
local locks = ziplock.locks
local plan = ziplock.plan

local menu = {}
ziplock.menu = menu

local LOCK_HERE_LABEL = "Lock to this slot"
local UNLOCK_LABEL = "Unlock from %s"
local UNLOCK_OTHER_LABEL = "Unlock %s from this slot"
local CHOOSE_LABEL = "Lock to a slot in"
local SLOT_NAME = "%s, slot %d"
local EMPTY_LABEL = "Empty"
local LOCKED_LABEL = "Locked to %s"

-- The game's bag windows are 4 slots wide.
local COLUMNS = 4
local CELL_SIZE = 34
local ICON_SIZE = 32
-- Space the game's menu style leaves on the left and right.
local MENU_INSETS = 16

--- Get the display name of a slot.
-- @param slot table: Slot with a `bag` and a `slot`.
-- @return string: Name of the bag and number of the slot.
local function get_slot_name(slot)
   return SLOT_NAME:format(bags.get_name(slot.bag), slot.slot)
end

--- Lock the menu's item to a slot, moving the lock it already has.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param slot table: Slot with a `bag` and a `slot`.
local function lock_item(request, slot)
   local old_slot = request.locked_slot
   if old_slot then
      locks.clear(request.saved, old_slot.bag, old_slot.slot)
   end
   locks.set(request.saved, slot.bag, slot.slot, request.item.id)
   request.on_change()
end

--- Remove the lock from a slot.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param slot table: Slot with a `bag` and a `slot`.
local function unlock_slot(request, slot)
   locks.clear(request.saved, slot.bag, slot.slot)
   request.on_change()
end

--- Fill in the tooltip of a slot in the menu.
-- @param tooltip table: Tooltip to add lines to.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param slot table: Slot to describe.
local function add_tooltip_lines(tooltip, request, slot)
   GameTooltip_SetTitle(tooltip, get_slot_name(slot))
   if slot.item then
      GameTooltip_AddNormalLine(tooltip, bags.get_item_name(slot.item.link))
   else
      GameTooltip_AddNormalLine(tooltip, EMPTY_LABEL)
   end

   local item_id = locks.get(request.saved, slot.bag, slot.slot)
   if item_id then
      GameTooltip_AddInstructionLine(tooltip, LOCKED_LABEL:format(bags.get_item_name(item_id)))
   end
end

--- Draw a slot in the menu: its item, or its number when it's empty.
-- @param cell table: Menu button to draw on.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param slot table: Slot to draw.
-- @return number, number: Width and height of the cell.
local function draw_cell(cell, request, slot)
   if slot.item then
      cell.fontString:Hide()
      local icon = cell:AttachTexture()
      icon:SetTexture(bags.get_item_icon(slot.item.id))
      icon:SetSize(ICON_SIZE, ICON_SIZE)
      icon:SetPoint("CENTER")
   else
      cell.fontString:ClearAllPoints()
      cell.fontString:SetPoint("CENTER")
   end

   if locks.get(request.saved, slot.bag, slot.slot) then
      local padlock = cell:AttachTexture()
      padlock:SetDrawLayer("OVERLAY")
      buttons.style_padlock(padlock)
   end
   return CELL_SIZE, CELL_SIZE
end

--- Add a slot to the menu.
-- @param bag_entry table: Menu entry of the bag.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param slot table: Slot to add.
local function add_slot_entry(bag_entry, request, slot)
   local entry = bag_entry:CreateButton(tostring(slot.slot), function()
      lock_item(request, slot)
   end)
   entry:AddInitializer(function(cell)
      return draw_cell(cell, request, slot)
   end)
   entry:SetTooltip(function(tooltip)
      add_tooltip_lines(tooltip, request, slot)
   end)
end

--- Add a bag to the menu, with its slots laid out as in the bag window.
-- @param root table: Menu to add to.
-- @param request table: What the menu is for, as built by `menu.open`.
-- @param bag_slots table: List of the bag's slots.
local function add_bag_entry(root, request, bag_slots)
   local bag_entry = root:CreateButton(bags.get_name(bag_slots[1].bag))
   bag_entry:SetGridMode(MenuConstants.HorizontalGridDirection, COLUMNS)
   bag_entry:SetMaximumWidth(COLUMNS * CELL_SIZE + MENU_INSETS)

   -- When a bag doesn't fill its rows, the bag window leaves the gap at the top left.
   local gap = -#bag_slots % COLUMNS
   for _ = 1, gap do
      bag_entry:CreateFrame():AddInitializer(function()
         return CELL_SIZE, CELL_SIZE
      end)
   end

   for _, slot in ipairs(bag_slots) do
      add_slot_entry(bag_entry, request, slot)
   end
end

--- Add every bag that accepts the menu's item.
-- @param root table: Menu to add to.
-- @param request table: What the menu is for, as built by `menu.open`.
local function add_bag_entries(root, request)
   local slots_by_bag = {}
   local bag_order = {}
   for _, slot in ipairs(request.slots) do
      if not slots_by_bag[slot.bag] then
         slots_by_bag[slot.bag] = {}
         table.insert(bag_order, slot.bag)
      end
      table.insert(slots_by_bag[slot.bag], slot)
   end

   root:CreateDivider()
   root:CreateTitle(CHOOSE_LABEL)
   for _, bag in ipairs(bag_order) do
      if bags.can_hold(bag, request.item) then
         add_bag_entry(root, request, slots_by_bag[bag])
      end
   end
end

--- Add every entry of the menu.
-- @param root table: Menu to add to.
-- @param request table: What the menu is for, as built by `menu.open`.
local function add_entries(root, request)
   local slot = request.slot
   local reserved_id = locks.get(request.saved, slot.bag, slot.slot)
   if request.item then
      root:CreateTitle(bags.get_item_name(request.item.link))
   else
      root:CreateTitle(get_slot_name(slot))
   end

   if request.locked_slot then
      root:CreateButton(UNLOCK_LABEL:format(get_slot_name(request.locked_slot)), function()
         unlock_slot(request, request.locked_slot)
      end)
   end
   if reserved_id and request.locked_slot ~= slot then
      root:CreateButton(UNLOCK_OTHER_LABEL:format(bags.get_item_name(reserved_id)), function()
         unlock_slot(request, slot)
      end)
   end

   if request.item then
      if request.locked_slot ~= slot then
         root:CreateButton(LOCK_HERE_LABEL, function()
            lock_item(request, slot)
         end)
      end
      add_bag_entries(root, request)
   end
end

--- Find a slot in a list.
-- @param slots table: List of slots.
-- @param bag number: Bag index.
-- @param slot_index number: Slot index in the bag.
-- @return number or nil: Position of the slot, or nil when the bag has no such slot.
local function find_position(slots, bag, slot_index)
   for index, slot in ipairs(slots) do
      if slot.bag == bag and slot.slot == slot_index then
         return index
      end
   end
   return nil
end

--- Open the menu for an item button. Does nothing on an empty slot without a lock.
-- @param button table: Item button in a bag window.
-- @param options table: `saved` with the locks, and `on_change` to call after changing them.
function menu.open(button, options)
   local slots = bags.read()
   local position = find_position(slots, button:GetBagID(), button:GetID())
   if not position then
      return
   end

   local slot = slots[position]
   if not slot.item and not locks.get(options.saved, slot.bag, slot.slot) then
      return
   end

   local lock_position = plan.find_lock(slots, options.saved, position)
   local request = {
      saved = options.saved,
      on_change = options.on_change,
      slots = slots,
      slot = slot,
      item = slot.item,
      locked_slot = lock_position and slots[lock_position],
   }
   MenuUtil.CreateContextMenu(button, function(_, root)
      add_entries(root, request)
   end)
end

return menu
