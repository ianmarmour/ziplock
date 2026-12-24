--- Reads and moves the items in the player's bags.
-- This is the only module that touches the game's item functions.
-- @module bags
local _, ziplock = ...
local locks = ziplock.locks
local plan = ziplock.plan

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

-- Item classes in the order a sort puts them, with the item type a player can assign to a bag that covers each one.
local CLASSES = {
   { id = Enum.ItemClass.Weapon, filter = Enum.BagSlotFlags.ClassEquipment },
   { id = Enum.ItemClass.Armor, filter = Enum.BagSlotFlags.ClassEquipment },
   { id = Enum.ItemClass.Projectile, filter = Enum.BagSlotFlags.ClassEquipment },
   { id = Enum.ItemClass.Quiver, filter = Enum.BagSlotFlags.ClassEquipment },
   { id = Enum.ItemClass.Container },
   { id = Enum.ItemClass.Consumable, filter = Enum.BagSlotFlags.ClassConsumables },
   { id = Enum.ItemClass.ItemEnhancement, filter = Enum.BagSlotFlags.ClassConsumables },
   { id = Enum.ItemClass.Profession, filter = Enum.BagSlotFlags.ClassProfessionGoods },
   { id = Enum.ItemClass.Tradegoods, filter = Enum.BagSlotFlags.ClassProfessionGoods },
   { id = Enum.ItemClass.Gem, filter = Enum.BagSlotFlags.ClassProfessionGoods },
   { id = Enum.ItemClass.Recipe, filter = Enum.BagSlotFlags.ClassProfessionGoods },
   { id = Enum.ItemClass.Reagent, filter = Enum.BagSlotFlags.ClassReagents },
   { id = Enum.ItemClass.Questitem, filter = Enum.BagSlotFlags.ClassQuestItems },
   { id = Enum.ItemClass.Key },
   { id = Enum.ItemClass.Miscellaneous },
}
local CLASS_RANKS = {}
local CLASS_FILTERS = {}
for rank, class in ipairs(CLASSES) do
   CLASS_RANKS[class.id] = rank
   CLASS_FILTERS[class.id] = class.filter
end

-- The game puts the Hearthstone first and junk last.
local HEARTHSTONE = 6948
local FIRST_RANK = 0
local OTHER_RANK = #CLASSES + 1
local JUNK_RANK = #CLASSES + 2

-- Class, subclass, equipment slot, quality, item level, item ID, link, and stack size. Every number has a fixed width,
-- so the keys sort like the numbers in them.
local SORT_KEY = "%02d:%03d:%03d:%02d:%05d:%08d:%s:%05d"
-- Subtracted from, to put the highest numbers first.
local MAX_QUALITY = 99
local MAX_LEVEL = 99999
local MAX_COUNT = 99999

-- Item types the player can assign to a bag, which a sort then fills with those items first.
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

--- List the item types the player assigned to a bag.
-- @param bag number: Bag index.
-- @return table: List of flags from `Enum.BagSlotFlags`.
local function list_filters(bag)
   local filters = {}
   if bag ~= Enum.BagIndex.Backpack then
      for _, filter in ipairs(FILTERS) do
         if C_Container.GetBagSlotFlag(bag, filter) then
            table.insert(filters, filter)
         end
      end
   end
   return filters
end

--- Name the group of bags that are sorted together with a bag.
-- @param bag number: Bag index.
-- @return string: Text that is equal for bags in the same group.
local function get_group(bag)
   if bag == REAGENT_BAG then
      return "reagent"
   end

   local family = get_family(bag)
   local filters = list_filters(bag)
   if family == 0 and #filters == 0 then
      return plan.GENERAL_GROUP
   end
   return tostring(family) .. ":" .. table.concat(filters, ":")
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

--- Check whether an item is a crafting reagent.
-- @param item table: Item with an `id`.
-- @return boolean: true when the item can go in the reagent bag.
local function is_reagent(item)
   local is_crafting_reagent = select(17, C_Item.GetItemInfo(item.id))
   return is_crafting_reagent == true
end

--- Get the class of an item.
-- @param item table: Item with an `id`.
-- @return number, number: Class from `Enum.ItemClass`, and subclass.
local function get_class(item)
   local class_id, subclass_id = select(6, C_Item.GetItemInfoInstant(item.id))
   return class_id or Enum.ItemClass.Miscellaneous, subclass_id or 0
end

--- Get the quality and item level of an item.
-- @param item table: Item with a `link`.
-- @return number, number: Quality from `Enum.ItemQuality`, and item level.
local function get_quality(item)
   local _, _, quality, level = C_Item.GetItemInfo(item.link)
   return quality or Enum.ItemQuality.Common, level or 0
end

--- Check whether a bag accepts an item.
-- @param bag number: Bag index.
-- @param item table: Item with an `id`.
-- @return boolean: true when the item can go in the bag.
function bags.can_hold(bag, item)
   if bag == REAGENT_BAG then
      return is_reagent(item)
   end

   local bag_family = get_family(bag)
   if bag_family == 0 then
      return true
   end

   -- The family of a bag is what it holds, not where it goes.
   if get_class(item) == Enum.ItemClass.Container then
      return false
   end
   return bit.band(C_Item.GetItemFamily(item.id) or 0, bag_family) ~= 0
end

--- Check whether an item is of a type that players can assign to a bag.
-- @param item table: Item with an `id` and a `link`.
-- @param filter number: Flag from `Enum.BagSlotFlags`.
-- @return boolean: true when the item is of the type.
local function is_type(item, filter)
   if filter == Enum.BagSlotFlags.ClassReagents and is_reagent(item) then
      return true
   end

   if get_quality(item) == Enum.ItemQuality.Poor then
      return filter == Enum.BagSlotFlags.ClassJunk
   end
   return CLASS_FILTERS[get_class(item)] == filter
end

--- Check whether a bag only accepts certain items, and this is one of them.
-- @param bag number: Bag index.
-- @param item table: Item with an `id`.
-- @return boolean: true for a reagent in the reagent bag, or an herb in an herb bag.
function bags.is_made_for(bag, item)
   local is_limited = bag == REAGENT_BAG or get_family(bag) ~= 0
   return is_limited and bags.can_hold(bag, item)
end

--- Check whether the player assigned a bag to items like this one.
-- @param bag number: Bag index.
-- @param item table: Item with an `id` and a `link`.
-- @return boolean: true when the item is of a type that is assigned to the bag.
function bags.is_assigned_to(bag, item)
   for _, filter in ipairs(list_filters(bag)) do
      if is_type(item, filter) then
         return bags.can_hold(bag, item)
      end
   end
   return false
end

--- Get the text that decides where an item goes in a sort.
-- The game doesn't say how it sorts, so this only comes close to its order.
-- @param item table: Item with an `id`, a `link`, and a `count`.
-- @return string: Text that sorts before that of the items that come after this one.
function bags.get_sort_key(item)
   local class_id, subclass_id = get_class(item)
   local quality, level = get_quality(item)
   local rank = CLASS_RANKS[class_id] or OTHER_RANK
   if item.id == HEARTHSTONE then
      rank = FIRST_RANK
   elseif quality == Enum.ItemQuality.Poor then
      rank = JUNK_RANK
   end

   return SORT_KEY:format(
      rank,
      subclass_id,
      C_Item.GetItemInventoryTypeByID(item.id) or 0,
      MAX_QUALITY - quality,
      MAX_LEVEL - level,
      item.id,
      item.link,
      MAX_COUNT - item.count
   )
end

--- Get the size of a full stack of an item.
-- @param item table: Item with an `id`.
-- @return number: Number of items in a full stack.
function bags.get_max_count(item)
   return C_Item.GetItemMaxStackSizeByID(item.id) or 1
end

--- Check which bag a sort fills first. By default that is the last bag, which is the leftmost button on the bag bar.
-- @return boolean: true when it is the backpack.
function bags.is_backpack_first()
   return C_Container.GetSortBagsRightToLeft()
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

--- Check whether a slot changed since it was read, and the game is done with it.
-- @param slot table: Slot from `bags.read`.
-- @return boolean: true when the slot has other contents than before.
local function has_changed(slot)
   local info = C_Container.GetContainerItemInfo(slot.bag, slot.slot)
   if not info then
      return slot.item ~= nil
   end
   if info.isLocked then
      return false
   end
   return not slot.item or info.hyperlink ~= slot.item.link or info.stackCount ~= slot.item.count
end

--- Check whether the game has confirmed a move.
-- @param move table: Move with the slots it goes `from` and `to`, as they were before the move.
-- @return boolean: true when both slots have changed.
function bags.is_confirmed(move)
   return has_changed(move.from) and has_changed(move.to)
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
