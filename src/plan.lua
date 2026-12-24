--- Decides where items belong and which moves get them there.
-- Slots are a list in bag and slot order. Each one has a `bag`, a `slot`, a `group` naming the bags that are sorted
-- together, `is_fixed` when the player excluded the bag from sorting, `is_busy` while the game is moving the item, and
-- an `item` when it isn't empty. Each item has an `id`, a `link`, and a `count`.
-- @module plan
local _, ziplock = ...
local locks = ziplock.locks

local plan = {}
ziplock.plan = plan

--- Group of the bags that hold anything. Every other group is meant for certain items.
plan.GENERAL_GROUP = "general"

-- Stands in for an item in an empty slot, so lists of items never have holes.
local EMPTY = {}

--- Get the item in a slot.
-- @param slot table: Slot to read.
-- @return table: The item, or EMPTY.
local function get_item(slot)
   return slot.item or EMPTY
end

--- Check whether two stacks are interchangeable.
-- @param item table: Item, or EMPTY.
-- @param other table: Item, or EMPTY.
-- @return boolean: true when it makes no difference which stack is in a slot.
local function is_same_stack(item, other)
   return item.link == other.link and item.count == other.count
end

--- Check whether a slot holds the item it is locked to.
-- @param slot table: Slot to check.
-- @param saved table: Locks by bag and slot.
-- @return boolean: true when the stack has to stay in the slot.
local function is_locked_in_place(slot, saved)
   return slot.item ~= nil and slot.item.id == locks.get(saved, slot.bag, slot.slot)
end

--- Find the first slot holding an item that isn't taken by another lock.
-- @param slots table: List of slots.
-- @param claimed table: Set of slot positions already taken.
-- @param item_id number: ID of the item to find.
-- @return number or nil: Position of the slot, or nil when there is none.
local function find_unclaimed(slots, claimed, item_id)
   for index, slot in ipairs(slots) do
      if not claimed[index] and get_item(slot).id == item_id then
         return index
      end
   end
   return nil
end

--- Match every locked slot with the stack that belongs in it.
-- Locks without a matching item are left out, so their slots stay usable.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @return table, table: Position of the stack to use, by position of the locked slot, and the set of positions in use.
function plan.find_sources(slots, saved)
   local sources = {}
   local claimed = {}

   -- Stacks already in place are matched first, so they never move to satisfy another lock.
   for index, slot in ipairs(slots) do
      if is_locked_in_place(slot, saved) then
         sources[index] = index
         claimed[index] = true
      end
   end

   for index, slot in ipairs(slots) do
      local item_id = locks.get(saved, slot.bag, slot.slot)
      if item_id and not sources[index] then
         local source = find_unclaimed(slots, claimed, item_id)
         if source then
            sources[index] = source
            claimed[source] = true
         end
      end
   end

   return sources, claimed
end

--- Find the locked slot a stack belongs in.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param position number: Position of the stack.
-- @return number or nil: Position of the locked slot, or nil when no lock uses the stack.
function plan.find_lock(slots, saved, position)
   local sources = plan.find_sources(slots, saved)
   for index, source in pairs(sources) do
      if source == position then
         return index
      end
   end
   return nil
end

--- Find an empty slot for an item that lost its place to a lock.
-- @param slots table: List of slots.
-- @param target table: Item for each slot.
-- @param entry table: The `item`, and the `source` of the stack that replaced it when there is one.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return number or nil: Position of the slot, or nil when nothing fits.
local function find_home(slots, target, entry, can_hold)
   if entry.source and target[entry.source] == EMPTY and can_hold(slots[entry.source].bag, entry.item) then
      return entry.source
   end

   local fixed_home
   for index, slot in ipairs(slots) do
      if target[index] == EMPTY and can_hold(slot.bag, entry.item) then
         if not slot.is_fixed then
            return index
         end
         fixed_home = fixed_home or index
      end
   end
   return fixed_home
end

--- Put items that lost their place in any slot that is left. Items that don't fit anywhere are left out.
-- @param slots table: List of slots.
-- @param target table: Item for each slot, updated in place.
-- @param homeless table: List with the `item` of each entry, and the `source` of the stack that replaced it, if any.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
local function place_homeless(slots, target, homeless, can_hold)
   for _, entry in ipairs(homeless) do
      local home = find_home(slots, target, entry, can_hold)
      if home then
         target[home] = entry.item
      end
   end
end

--- Work out which item belongs in every slot when only the items that locks affect change place.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table: List with the item for each slot. Empty slots have an item without an `id`.
function plan.build_target(slots, saved, can_hold)
   local sources, claimed = plan.find_sources(slots, saved)
   local target = {}
   local homeless = {}
   for index, slot in ipairs(slots) do
      local source = sources[index]
      if source then
         target[index] = slots[source].item
         if slot.item and not claimed[index] then
            table.insert(homeless, { item = slot.item, source = source })
         end
      elseif claimed[index] then
         target[index] = EMPTY
      else
         target[index] = get_item(slot)
      end
   end

   place_homeless(slots, target, homeless, can_hold)
   return target
end

--- Check whether an entry comes before another in a sort.
-- @param entry table: Entry with a `key`.
-- @param other table: Entry with a `key`.
-- @return boolean: true when the entry comes first.
local function is_sorted_before(entry, other)
   return entry.key < other.key
end

--- List the groups of bags to sort, each with its open slots in the order they fill up.
-- @param slots table: List of slots.
-- @param sources table: Result of `plan.find_sources`.
-- @param is_backpack_first boolean: false to fill the last bag first. Slots within a bag always fill up in order.
-- @return table: List of groups, with the general one first. Each has a `bag`, any one of its bags, and `open_slots`,
-- a list of slot positions.
local function list_groups(slots, sources, is_backpack_first)
   local general = { open_slots = {} }
   local groups = { general }
   local group_by_name = { [plan.GENERAL_GROUP] = general }
   for index, slot in ipairs(slots) do
      if not slot.is_fixed and not sources[index] then
         local group = group_by_name[slot.group]
         if not group then
            group = { open_slots = {} }
            group_by_name[slot.group] = group
            table.insert(groups, group)
         end

         if slot.bag ~= group.bag then
            group.bag = slot.bag
            group.bag_start = is_backpack_first and #group.open_slots + 1 or 1
         end
         table.insert(group.open_slots, group.bag_start, index)
         group.bag_start = group.bag_start + 1
      end
   end
   return groups
end

--- Fill the open slots of a group with the items it takes.
-- @param group table: Group from `list_groups`. The slots that get an item are removed from its `open_slots`.
-- @param entries table: Sorted list of entries, each with an `item`.
-- @param target table: Item for each slot, updated in place.
-- @param is_taken function: Takes a bag index and an item, and returns whether the group takes it.
-- @return table: Sorted list of the entries that are left.
local function fill_group(group, entries, target, is_taken)
   local rest = {}
   for _, entry in ipairs(entries) do
      if group.open_slots[1] and is_taken(group.bag, entry.item) then
         target[table.remove(group.open_slots, 1)] = entry.item
      else
         table.insert(rest, entry)
      end
   end
   return rest
end

--- Work out which item belongs in every slot when all the items are sorted around the locked ones.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param bags table: The `bags` module, or a stand-in with the same functions.
-- @return table: List with the item for each slot. Empty slots have an item without an `id`.
function plan.build_sorted_target(slots, saved, bags)
   local sources, claimed = plan.find_sources(slots, saved)
   local target = {}
   local entries = {}
   for index, slot in ipairs(slots) do
      local source = sources[index]
      local is_kept = slot.is_fixed and not source
      if source then
         target[index] = slots[source].item
      elseif is_kept and not claimed[index] then
         target[index] = get_item(slot)
      else
         target[index] = EMPTY
      end
      if slot.item and not is_kept and not claimed[index] then
         table.insert(entries, { item = slot.item, key = bags.get_sort_key(slot.item) })
      end
   end
   table.sort(entries, is_sorted_before)

   -- Bags that only accept certain items get those first, and then the bags the player assigned an item type to. What
   -- doesn't fit there, or belongs nowhere, fills up the rest.
   local groups = list_groups(slots, sources, bags.is_backpack_first())
   for _, is_taken in ipairs({ bags.is_made_for, bags.is_assigned_to, bags.can_hold }) do
      for _, group in ipairs(groups) do
         entries = fill_group(group, entries, target, is_taken)
      end
   end

   place_homeless(slots, target, entries, bags.can_hold)
   return target
end

--- Find the stacks that have room left.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param get_max_count function: Takes an item, and returns the size of a full stack.
-- @return table, number: Lists of slots by item link, with locked stacks first, and the number of stacks.
local function find_open_stacks(slots, saved, get_max_count)
   local stacks_by_link = {}
   local count = 0
   for _, slot in ipairs(slots) do
      local item = slot.item
      local is_usable = item and not slot.is_fixed and not slot.is_busy
      if is_usable and item.count < get_max_count(item) then
         local stacks = stacks_by_link[item.link] or {}
         stacks_by_link[item.link] = stacks
         table.insert(stacks, is_locked_in_place(slot, saved) and 1 or #stacks + 1, slot)
         count = count + 1
      end
   end
   return stacks_by_link, count
end

--- List the moves that combine stacks. A stack in a slot locked to it stays there, and is filled up first.
-- No slot is used twice, so the moves can all be made at once. Repeat with fresh slots until the list is empty.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param get_max_count function: Takes an item, and returns the size of a full stack.
-- @return table, number: List of moves, each with the slots to move `from` and `to`, and the number of stacks that have
-- room left.
function plan.list_merges(slots, saved, get_max_count)
   local stacks_by_link, count = find_open_stacks(slots, saved, get_max_count)
   local moves = {}
   for _, stacks in pairs(stacks_by_link) do
      while #stacks > 1 and not is_locked_in_place(stacks[#stacks], saved) do
         table.insert(moves, { from = table.remove(stacks), to = table.remove(stacks, 1) })
      end
   end
   return moves, count
end

--- Build the move that puts a stack in a slot.
-- Dropping a small stack on a bigger one of the same item is unreliable, so those moves go the other way around.
-- @param source table: Slot holding the stack.
-- @param slot table: Slot the stack belongs in.
-- @return table: The slots to move `from` and `to`.
local function make_move(source, slot)
   local is_same_item = slot.item and slot.item.id == source.item.id
   if is_same_item and slot.item.count > source.item.count then
      return { from = slot, to = source }
   end
   return { from = source, to = slot }
end

--- List the moves that bring the slots closer to a target.
-- No slot is used twice, so the moves can all be made at once. Repeat with fresh slots until the list is empty.
-- @param slots table: List of slots.
-- @param target table: Result of `plan.build_target`.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table, number: List of moves, each with the slots to move `from` and `to`, and the number of slots that don't
-- match the target yet.
function plan.list_moves(slots, target, can_hold)
   local movable = {}
   local misplaced = 0
   for index, slot in ipairs(slots) do
      local is_misplaced = not is_same_stack(get_item(slot), target[index])
      movable[index] = is_misplaced and not slot.is_busy
      if is_misplaced then
         misplaced = misplaced + 1
      end
   end

   local moves = {}
   for index, slot in ipairs(slots) do
      if movable[index] and target[index] ~= EMPTY then
         for source_index, source in ipairs(slots) do
            local is_match = movable[source_index] and is_same_stack(get_item(source), target[index])
            if is_match and (not slot.item or can_hold(source.bag, slot.item)) then
               table.insert(moves, make_move(source, slot))
               movable[index] = false
               movable[source_index] = false
               break
            end
         end
      end
   end
   return moves, misplaced
end

return plan
