--- Finds the moves that bring items to the slots they belong in, in as few rounds as possible.
-- The moves of a round are made at the same time, so no round uses a slot twice. The game confirms many moves about as
-- fast as a single one, so the number of rounds decides how long a sort takes.
-- Slots are described in the `plan` module.
-- @module moves
local _, ziplock = ...
local locks = ziplock.locks

local moves = {}
ziplock.moves = moves

-- Name of an empty slot's contents.
local EMPTY = ""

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
         table.insert(stacks, locks.is_settled(saved, slot) and 1 or #stacks + 1, slot)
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
function moves.list_merges(slots, saved, get_max_count)
   local stacks_by_link, count = find_open_stacks(slots, saved, get_max_count)
   local merges = {}
   for _, stacks in pairs(stacks_by_link) do
      while #stacks > 1 and not locks.is_settled(saved, stacks[#stacks]) do
         table.insert(merges, { from = table.remove(stacks), to = table.remove(stacks, 1) })
      end
   end
   return merges, count
end

--- Name a stack. Stacks with the same name are interchangeable.
-- @param item table or nil: Item, or nil for an empty slot. An item without an `id` is also an empty slot.
-- @return string: Name of the stack.
local function get_stack_name(item)
   if not item or not item.id then
      return EMPTY
   end
   return item.link .. ":" .. tostring(item.count)
end

--- List the slots that don't hold what they should. Busy slots are left out, because their items can't move.
-- @param slots table: List of slots.
-- @param target table: Item for each slot.
-- @return table: List of entries, each with a `slot`, and the names of the stacks it `holds` and `needs`.
local function list_misplaced(slots, target)
   local entries = {}
   for index, slot in ipairs(slots) do
      local holds = get_stack_name(slot.item)
      local needs = get_stack_name(target[index])
      if holds ~= needs and not slot.is_busy then
         table.insert(entries, { slot = slot, holds = holds, needs = needs })
      end
   end
   return entries
end

--- Add a value to the list with a certain key, creating the list if needed.
-- @param lists table: Lists by key.
-- @param key string: Key of the list.
-- @param value table: Value to add.
local function add_to_list(lists, key, value)
   local list = lists[key] or {}
   lists[key] = list
   table.insert(list, value)
end

--- Take a value from the list with a certain key.
-- @param lists table: Lists by key.
-- @param key string: Key of the list.
-- @return table or nil: The value, or nil when there is none left.
local function take_from_list(lists, key)
   return lists[key] and table.remove(lists[key])
end

--- Link the entries, so that each one leads to a slot that holds what it needs. No two entries lead to the same slot.
-- @param entries table: Result of `list_misplaced`. Adds the `next` entry to each, and `has_previous` to those entries.
local function link_entries(entries)
   -- Slots that need what the other one holds come first, because a single swap settles both.
   local waiting = {}
   for _, entry in ipairs(entries) do
      local partner = take_from_list(waiting, entry.needs .. ">" .. entry.holds)
      if partner then
         entry.next, partner.next = partner, entry
         entry.has_previous, partner.has_previous = true, true
      else
         add_to_list(waiting, entry.holds .. ">" .. entry.needs, entry)
      end
   end

   local holders = {}
   for _, entry in ipairs(entries) do
      if not entry.next then
         add_to_list(holders, entry.holds, entry)
      end
   end
   for _, entry in ipairs(entries) do
      if not entry.next then
         entry.next = take_from_list(holders, entry.needs)
         if entry.next then
            entry.next.has_previous = true
         end
      end
   end
end

--- Follow the links from an entry to the end, or until they come back to it.
-- @param first table: Entry to start with.
-- @return table: List of entries.
local function follow_links(first)
   local chain = {}
   local entry = first
   while entry and not entry.is_listed do
      entry.is_listed = true
      table.insert(chain, entry)
      entry = entry.next
   end
   return chain
end

--- Arrange the slots in chains, where each slot needs what the next one holds.
-- The last slot of a chain gets what the first one holds. That is what it needs, unless a busy slot broke the chain.
-- @param entries table: Result of `list_misplaced`.
-- @return table: List of chains, which are lists of entries.
local function list_chains(entries)
   link_entries(entries)
   local chains = {}
   for _, entry in ipairs(entries) do
      if not entry.has_previous then
         table.insert(chains, follow_links(entry))
      end
   end
   -- The rest of the chains are circles, so they can start anywhere.
   for _, entry in ipairs(entries) do
      if not entry.is_listed then
         table.insert(chains, follow_links(entry))
      end
   end
   return chains
end

--- Check whether the game allows swapping two slots.
-- @param entry table: Entry of the first slot.
-- @param other table: Entry of the second slot.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return boolean: true when each bag accepts the other slot's item.
local function is_swappable(entry, other, can_hold)
   local slot, other_slot = entry.slot, other.slot
   return (not slot.item or can_hold(other_slot.bag, slot.item))
      and (not other_slot.item or can_hold(slot.bag, other_slot.item))
end

--- Build the move that swaps two slots.
-- Dropping a small stack on a bigger one of the same item is unreliable, so those moves go the other way around.
-- @param slot table: One of the slots.
-- @param other table: The other slot.
-- @return table: The slots to move `from` and `to`.
local function make_swap(slot, other)
   local is_same_item = slot.item and other.item and slot.item.id == other.item.id
   if not slot.item or (is_same_item and slot.item.count < other.item.count) then
      return { from = other, to = slot }
   end
   return { from = slot, to = other }
end

--- Swap the slots of a chain as if it were mirrored.
-- Every slot needs what the next one holds, so the whole chain has to shift by one. Two mirrors that are half a slot
-- apart do that. This makes the swaps of the first mirror, wherever it is. Afterwards, the slots are pairs that need
-- what the other one holds, so the next round settles them all.
-- @param chain table: List of entries.
-- @param sum number: Where the mirror is. Two positions that add up to this are swapped, counting in circles.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table or nil: List of moves, or nil when the game doesn't allow one of them.
local function mirror_chain(chain, sum, can_hold)
   local swaps = {}
   for position, entry in ipairs(chain) do
      local other_position = (sum - position - 1) % #chain + 1
      local other = chain[other_position]
      if position < other_position and entry.holds ~= other.holds then
         if not is_swappable(entry, other, can_hold) then
            return nil
         end
         table.insert(swaps, make_swap(entry.slot, other.slot))
      end
   end
   return swaps
end

--- Swap neighbors in a chain, wherever the game allows it. Each swap settles one slot.
-- @param chain table: List of entries.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table: List of moves.
local function swap_neighbors(chain, can_hold)
   local swaps = {}
   local is_swapped = {}
   for position = 1, #chain - 1 do
      local entry, other = chain[position], chain[position + 1]
      if not is_swapped[entry] and not is_swapped[other] and is_swappable(entry, other, can_hold) then
         table.insert(swaps, make_swap(entry.slot, other.slot))
         is_swapped[entry], is_swapped[other] = true, true
      end
   end
   return swaps
end

--- List the swaps that make the most progress in a chain.
-- @param chain table: List of entries.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table: List of moves.
local function list_chain_swaps(chain, can_hold)
   if #chain == 1 then
      return {}
   end
   for sum = 1, #chain do
      local swaps = mirror_chain(chain, sum, can_hold)
      if swaps then
         return swaps
      end
   end
   return swap_neighbors(chain, can_hold)
end

--- List the swaps that bring the slots closer to a target.
-- Two rounds are enough, unless bags that only accept certain items are in the way. Repeat with fresh slots until the
-- list is empty.
-- @param slots table: List of slots.
-- @param target table: Item for each slot, from the `plan` module.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table, number: List of moves, each with the slots to move `from` and `to`, and the number of swaps that all
-- the rounds need together.
function moves.list_swaps(slots, target, can_hold)
   local swaps = {}
   local needed = 0
   for _, chain in ipairs(list_chains(list_misplaced(slots, target))) do
      needed = needed + #chain - 1
      for _, swap in ipairs(list_chain_swaps(chain, can_hold)) do
         table.insert(swaps, swap)
      end
   end
   return swaps, needed
end

return moves
