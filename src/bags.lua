--- Reads and moves the items in the player's bags.
-- This is the only module that touches the game's item functions.
-- @module bags
local _, ziplock = ...
local locks = ziplock.locks

local bags = {}
ziplock.bags = bags

local FIRST_BAG = Enum.BagIndex.Backpack
local REAGENT_BAG = Enum.BagIndex.ReagentBag
local LAST_BAG = REAGENT_BAG

local BAG_NAMES = {
   [Enum.BagIndex.Backpack] = BAG_NAME_BACKPACK,
   [Enum.BagIndex.Bag_1] = BAG_NAME_BAG_1,
   [Enum.BagIndex.Bag_2] = BAG_NAME_BAG_2,
   [Enum.BagIndex.Bag_3] = BAG_NAME_BAG_3,
   [Enum.BagIndex.Bag_4] = BAG_NAME_BAG_4,
   [Enum.BagIndex.ReagentBag] = BAG_NAME_BAG_REAGENT,
}

-- Item types the player can assign to a bag, which the game's sort then fills first.
local FILTERS = {
   Enum.BagSlotFlags.ClassEquipment,
   Enum.BagSlotFlags.ClassConsumables,
   Enum.BagSlotFlags.ClassProfessionGoods,
   Enum.BagSlotFlags.ClassJunk,
   Enum.BagSlotFlags.ClassQuestItems,
   Enum.BagSlotFlags.ClassReagents,
}

--- Check whether a bag is one the player carries, not a bank tab or the keyring.
-- @param bag number: Bag index.
-- @return boolean: true when items can be locked to the bag.
function bags.is_carried(bag)
   return bag >= FIRST_BAG and bag <= LAST_BAG
end

--- Get the display name of a bag.
-- @param bag number: Bag index.
-- @return string: The bag's name.
function bags.get_name(bag)
   return BAG_NAMES[bag]
end

--- Get the display name of an item.
-- @param item number or string: Item ID or link.
-- @return string: The item's name, or the ID or link when the game hasn't loaded the name yet.
function bags.get_item_name(item)
   return C_Item.GetItemNameByID(item) or tostring(item)
end

--- Get the icon of an item.
-- @param item_id number: Item ID.
-- @return number or nil: File ID of the icon, or nil when the game doesn't know the item.
function bags.get_item_icon(item_id)
   return C_Item.GetItemIconByID(item_id)
end

--- Get the item types a specialized bag is limited to.
-- @param bag number: Bag index.
-- @return number: Bit field of item families, or 0 when the bag has no limit.
local function get_family(bag)
   local _, family = C_Container.GetContainerNumFreeSlots(bag)
   return family or 0
end

--- Check whether the player excluded a bag from the game's sort.
-- @param bag number: Bag index.
-- @return boolean: true when the game's sort skips the bag.
local function is_sort_disabled(bag)
   if bag == Enum.BagIndex.Backpack then
      return C_Container.GetBackpackAutosortDisabled()
   end
   return C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
end

--- Name the group of bags the game sorts together with a bag.
-- @param bag number: Bag index.
-- @return string: Text that is equal for bags in the same group.
local function get_group(bag)
   if bag == REAGENT_BAG then
      return "reagent"
   end

   local parts = { tostring(get_family(bag)) }
   if bag ~= Enum.BagIndex.Backpack then
      for _, filter in ipairs(FILTERS) do
         if C_Container.GetBagSlotFlag(bag, filter) then
            table.insert(parts, tostring(filter))
         end
      end
   end
   return table.concat(parts, ":")
end

--- Read one slot.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @param group string: Result of `get_group`.
-- @param is_fixed boolean: Result of `is_sort_disabled`.
-- @return table: The slot, as described in the `plan` module.
local function read_slot(bag, slot, group, is_fixed)
   local info = C_Container.GetContainerItemInfo(bag, slot)
   if not info then
      return { bag = bag, slot = slot, group = group, is_fixed = is_fixed, is_busy = false }
   end

   return {
      bag = bag,
      slot = slot,
      group = group,
      is_fixed = is_fixed,
      is_busy = info.isLocked,
      item = {
         id = info.itemID,
         link = info.hyperlink,
         count = info.stackCount,
      },
   }
end

--- Check whether the bags hold an item outside the slots locked to it.
-- @param saved table: Locks by bag and slot.
-- @param item_id number: ID of the item to look for.
-- @return boolean: true when a stack could go in a slot locked to the item.
local function has_spare_stack(saved, item_id)
   for bag = FIRST_BAG, LAST_BAG do
      for slot = 1, C_Container.GetContainerNumSlots(bag) do
         local is_match = C_Container.GetContainerItemID(bag, slot) == item_id
         if is_match and locks.get(saved, bag, slot) ~= item_id then
            return true
         end
      end
   end
   return false
end

--- Check whether an item is missing from a slot locked to it, while the bags hold it elsewhere.
-- This runs on every bag change, so unlike `read` it creates no tables or strings for the game to clean up.
-- @param saved table: Locks by bag and slot.
-- @return boolean: true when there is an item to move.
function bags.has_stray_item(saved)
   for bag, bag_locks in pairs(saved) do
      local size = C_Container.GetContainerNumSlots(bag)
      for slot, item_id in pairs(bag_locks) do
         local is_missing = slot <= size and C_Container.GetContainerItemID(bag, slot) ~= item_id
         if is_missing and has_spare_stack(saved, item_id) then
            return true
         end
      end
   end
   return false
end

--- Read every slot of the bags the player carries.
-- @return table: List of slots, as described in the `plan` module.
function bags.read()
   local slots = {}
   for bag = FIRST_BAG, LAST_BAG do
      local size = C_Container.GetContainerNumSlots(bag)
      if size > 0 then
         local group = get_group(bag)
         local is_fixed = is_sort_disabled(bag)
         for slot = 1, size do
            table.insert(slots, read_slot(bag, slot, group, is_fixed))
         end
      end
   end
   return slots
end

--- Check whether a bag accepts an item.
-- @param bag number: Bag index.
-- @param item table: Item with an `id`.
-- @return boolean: true when the item can go in the bag.
function bags.can_hold(bag, item)
   if bag == REAGENT_BAG then
      local is_reagent = select(17, C_Item.GetItemInfo(item.id))
      return is_reagent == true
   end

   local bag_family = get_family(bag)
   if bag_family == 0 then
      return true
   end

   -- The family of a bag is what it holds, not where it goes.
   local class_id = select(6, C_Item.GetItemInfoInstant(item.id))
   if class_id == Enum.ItemClass.Container then
      return false
   end
   return bit.band(C_Item.GetItemFamily(item.id) or 0, bag_family) ~= 0
end

--- Check whether moving items now would fail or get in the player's way.
-- Anything on the cursor would be used on the next item picked up: another item, a spell waiting for a target, or the
-- repair cursor.
-- @return boolean: true when moves have to wait.
function bags.is_blocked()
   local is_player_unable = InCombatLockdown() or UnitIsDeadOrGhost("player")
   local is_targeting = SpellIsTargeting() or SpellCanTargetItem() or SpellCanTargetItemID()
   return is_player_unable or is_targeting or InRepairMode() or GetCursorInfo() ~= nil
end

--- Move a stack to another slot, swapping it with any item already there.
-- @param from table: Slot to move from, with a `bag` and a `slot`.
-- @param to table: Slot to move to, with a `bag` and a `slot`.
function bags.move(from, to)
   C_Container.PickupContainerItem(from.bag, from.slot)
   C_Container.PickupContainerItem(to.bag, to.slot)
   -- A refused move leaves the item on the cursor.
   ClearCursor()
end

return bags
