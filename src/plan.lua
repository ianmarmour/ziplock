--- Decides where items belong and which moves get them there.
-- Slots are a list in bag and slot order. Each one has a `bag`, a `slot`, a `group` naming the bags the game sorts
-- together, `is_fixed` when the game's sort skips the bag, `is_busy` while the game is moving the item, and an `item`
-- when it isn't empty. Each item has an `id`, a `link`, and a `count`.
-- @module plan
local _, ziplock = ...
local locks = ziplock.locks

local plan = {}
ziplock.plan = plan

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
-- @return table: Position of the stack to use, by position of the locked slot.
function plan.find_sources(slots, saved)
   local sources = {}
   local claimed = {}

   -- Stacks already in place are matched first, so they never move to satisfy another lock.
   for index, slot in ipairs(slots) do
      if slot.item and slot.item.id == locks.get(saved, slot.bag, slot.slot) then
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

   return sources
end

--- Find the locked slot a stack belongs in.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param position number: Position of the stack.
-- @return number or nil: Position of the locked slot, or nil when no lock uses the stack.
function plan.find_lock(slots, saved, position)
   for index, source in pairs(plan.find_sources(slots, saved)) do
      if source == position then
         return index
      end
   end
   return nil
end

--- Find the last empty entry in a list of items.
-- @param entries table: List of items.
-- @return number or nil: Position of the entry, or nil when there is none.
local function find_last_empty(entries)
   for index = #entries, 1, -1 do
      if entries[index] == EMPTY then
         return index
      end
   end
   return nil
end

--- Grow or shrink a list of items to an exact size, using up empty entries before items.
-- @param entries table: List of items to change.
-- @param size number: Size the list must have.
-- @param homeless table: List that receives the items that don't fit.
local function fit_entries(entries, size, homeless)
   while #entries > size do
      local empty = find_last_empty(entries)
      if empty then
         table.remove(entries, empty)
      else
         table.insert(homeless, { item = table.remove(entries) })
      end
   end

   while #entries < size do
      table.insert(entries, (find_last_empty(entries) or #entries) + 1, EMPTY)
   end
end

--- Count the separate runs of empty slots.
-- @param slots table: List of slots.
-- @param order table: Positions of the slots to look at, in order.
-- @return number: Number of runs.
local function count_empty_runs(slots, order)
   local runs = 0
   local was_empty = false
   for _, index in ipairs(order) do
      local is_empty = slots[index].item == nil
      if is_empty and not was_empty then
         runs = runs + 1
      end
      was_empty = is_empty
   end
   return runs
end

--- Reverse the order of the bags, keeping the slots within each bag in order.
-- @param slots table: List of slots.
-- @param order table: Positions of the slots, in order.
-- @return table: Positions of the slots, with the last bag first.
local function reverse_bags(slots, order)
   local reversed = {}
   local insert_at = 1
   local previous_bag
   for _, index in ipairs(order) do
      if slots[index].bag ~= previous_bag then
         previous_bag = slots[index].bag
         insert_at = 1
      end
      table.insert(reversed, insert_at, index)
      insert_at = insert_at + 1
   end
   return reversed
end

--- Put the slots of a group in the order the game's sort filled them.
-- The game doesn't say which bag it fills first, but it always leaves the empty slots together.
-- @param slots table: List of slots.
-- @param order table: Positions of the group's slots, in bag order.
-- @return table: Positions of the group's slots, in sort order.
local function find_sort_order(slots, order)
   local reversed = reverse_bags(slots, order)
   if count_empty_runs(slots, reversed) < count_empty_runs(slots, order) then
      return reversed
   end
   return order
end

--- List the slots of each group the game sorts together.
-- @param slots table: List of slots.
-- @return table: List of groups, each a list of slot positions.
local function list_groups(slots)
   local groups = {}
   local group_by_name = {}
   for index, slot in ipairs(slots) do
      if not slot.is_fixed then
         local group = group_by_name[slot.group]
         if not group then
            group = {}
            group_by_name[slot.group] = group
            table.insert(groups, group)
         end
         table.insert(group, index)
      end
   end
   return groups
end

--- Close up a sorted group around its locked slots, keeping the order of the other items.
-- @param slots table: List of slots.
-- @param order table: Positions of the group's slots, in sort order.
-- @param sources table: Result of `plan.find_sources`.
-- @param claimed table: Set of positions whose stack belongs in a locked slot.
-- @param target table: Item for each slot, updated in place.
-- @param homeless table: List that receives the items that don't fit.
local function sort_around_locks(slots, order, sources, claimed, target, homeless)
   local open_slots = {}
   local entries = {}
   for _, index in ipairs(order) do
      if not sources[index] then
         table.insert(open_slots, index)
      end
      if not claimed[index] then
         table.insert(entries, get_item(slots[index]))
      end
   end

   fit_entries(entries, #open_slots, homeless)
   for entry_index, index in ipairs(open_slots) do
      target[index] = entries[entry_index]
   end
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

--- Work out which item belongs in every slot.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @param is_sorted boolean: true right after the game's sort, to keep its order around the locked slots. Otherwise only
-- the items that locks affect change place.
-- @return table: List with the item for each slot. Empty slots have an item without an `id`.
function plan.build_target(slots, saved, can_hold, is_sorted)
   local sources = plan.find_sources(slots, saved)
   local claimed = {}
   for _, source in pairs(sources) do
      claimed[source] = true
   end

   local target = {}
   for index, slot in ipairs(slots) do
      if claimed[index] then
         target[index] = EMPTY
      else
         target[index] = get_item(slot)
      end
   end

   local homeless = {}
   for index, slot in ipairs(slots) do
      local is_kept = slot.is_fixed or not is_sorted
      if sources[index] and is_kept and slot.item and not claimed[index] then
         table.insert(homeless, { item = slot.item, source = sources[index] })
      end
   end

   if is_sorted then
      for _, order in ipairs(list_groups(slots)) do
         sort_around_locks(slots, find_sort_order(slots, order), sources, claimed, target, homeless)
      end
   end

   for index, source in pairs(sources) do
      target[index] = slots[source].item
   end

   for _, entry in ipairs(homeless) do
      local home = find_home(slots, target, entry, can_hold)
      if home then
         target[home] = entry.item
      end
   end

   return target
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
