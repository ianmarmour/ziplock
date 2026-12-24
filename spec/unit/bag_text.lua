--- Writes bags as text for the unit tests, with one letter per slot, where "." is an empty slot.
-- @module spec.unit.bag_text
local bag_text = {}

local MAX_ROUNDS = 30

--- Build a list of slots from strings.
-- @param contents table: List of strings, one per bag, starting with bag 0.
-- @param options table or nil: `groups` with the group name by bag index, and `fixed` with a set of bag indexes.
-- @return table: List of slots.
function bag_text.build_slots(contents, options)
   local groups = options and options.groups or {}
   local fixed = options and options.fixed or {}
   local slots = {}
   for bag_position, text in ipairs(contents) do
      local bag = bag_position - 1
      for slot = 1, #text do
         local letter = text:sub(slot, slot)
         local item
         if letter ~= "." then
            item = { id = letter:byte(), link = letter, count = 1 }
         end
         table.insert(slots, {
            bag = bag,
            slot = slot,
            group = groups[bag] or "general",
            is_fixed = fixed[bag] == true,
            is_busy = false,
            item = item,
         })
      end
   end
   return slots
end

--- Write a list of slots as strings.
-- @param slots table: List of slots.
-- @param target table or nil: Item for each slot, to write instead of the slots' own items.
-- @return table: List of strings, one per bag.
function bag_text.describe_slots(slots, target)
   local contents = {}
   for index, slot in ipairs(slots) do
      local item = slot.item
      if target then
         item = target[index]
      end
      local letter = "."
      if item and item.id then
         letter = item.link
      end
      contents[slot.bag + 1] = (contents[slot.bag + 1] or "") .. letter
   end
   return contents
end

--- Build locks from letters.
-- @param letters table: Letter of the locked item, by bag and slot.
-- @return table: Locks by bag and slot.
function bag_text.build_locks(letters)
   local saved = {}
   for bag, bag_letters in pairs(letters) do
      saved[bag] = {}
      for slot, letter in pairs(bag_letters) do
         saved[bag][slot] = letter:byte()
      end
   end
   return saved
end

--- Find the slots that hold the item they are locked to.
-- @param slots table: List of slots.
-- @param saved table: Locks by bag and slot.
-- @return table: true for each of those slots, and false for the others.
function bag_text.find_settled(slots, saved)
   local settled = {}
   for _, slot in ipairs(slots) do
      local bag_locks = saved[slot.bag] or {}
      settled[slot] = slot.item ~= nil and slot.item.id == bag_locks[slot.slot]
   end
   return settled
end

--- Accept every item in every bag.
-- @return boolean: Always true.
function bag_text.accept_all()
   return true
end

--- Accept only lowercase items in bag 1, as if it were a specialized bag.
-- @param bag number: Bag index.
-- @param item table: Item to check.
-- @return boolean: true when the item can go in the bag.
function bag_text.accept_lowercase_in_bag_1(bag, item)
   return bag ~= 1 or item.link:match("%l") ~= nil
end

--- Make rounds of swaps until there are none left, checking that every swap is allowed.
-- @param list_swaps function: `moves.list_swaps`.
-- @param slots table: List of slots, updated in place.
-- @param target table: Item for each slot.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return table, number: Set of the slots that were part of a swap, and the number of rounds.
function bag_text.make_swaps(list_swaps, slots, target, can_hold)
   local touched = {}
   local last_needed = math.huge
   for round = 0, MAX_ROUNDS do
      local swaps, needed = list_swaps(slots, target, can_hold)
      if #swaps == 0 then
         return touched, round
      end
      -- The mover stops when this doesn't go down.
      assert(needed < last_needed, "a round made no progress")
      last_needed = needed

      local used = {}
      for _, swap in ipairs(swaps) do
         local from, to = swap.from, swap.to
         assert(not used[from] and not used[to], "a round used a slot twice")
         assert(can_hold(to.bag, from.item), "a bag doesn't accept an item")
         assert(not to.item or can_hold(from.bag, to.item), "a bag doesn't accept an item")
         used[from], used[to] = true, true
         touched[from], touched[to] = true, true
         from.item, to.item = to.item, from.item
      end
   end
   error("the swaps never end")
end

return bag_text
