--- Shows the menu that locks an item to the slot it is in.
-- @module menu
local _, ziplock = ...
local bags = ziplock.bags
local locks = ziplock.locks
local plan = ziplock.plan

local menu = {}
ziplock.menu = menu

local LOCK_LABEL = "Lock"
local UNLOCK_LABEL = "Unlock"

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

--- Lock an item to the slot it is in. An item that the player moved away from its locked slot takes the lock along.
-- @param saved table: Locks by bag and slot.
-- @param slots table: List of slots.
-- @param position number: Position of the item's slot.
local function lock_item(saved, slots, position)
   local old_position = plan.find_lock(slots, saved, position)
   if old_position then
      locks.clear(saved, slots[old_position].bag, slots[old_position].slot)
   end
   local slot = slots[position]
   locks.set(saved, slot.bag, slot.slot, slot.item.id)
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
   local locked_id = locks.get(options.saved, slot.bag, slot.slot)
   if not slot.item and not locked_id then
      return
   end

   MenuUtil.CreateContextMenu(button, function(_, root)
      -- While the locked item is missing, the slot can hold another one.
      root:CreateTitle(bags.get_item_name(locked_id or slot.item.link))
      root:CreateButton(locked_id and UNLOCK_LABEL or LOCK_LABEL, function()
         if locked_id then
            locks.clear(options.saved, slot.bag, slot.slot)
         else
            lock_item(options.saved, slots, position)
         end
         options.on_change()
      end)
   end)
end

return menu
