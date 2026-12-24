--- Tests which moves bring items to their slots, and in how many rounds.
local bag_text = require("spec.unit.bag_text")
local loader = require("spec.loader")

local moves = loader.load_modules({ "locks", "moves" }).moves

--- List the items that slots hold, to use as a target.
-- @param slots table: List of slots.
-- @return table: Item for each slot, as the `plan` module returns it.
local function list_items(slots)
   local target = {}
   for index, slot in ipairs(slots) do
      target[index] = slot.item or {}
   end
   return target
end

describe("moves.list_merges", function()
   local FULL_STACK = 20

   --- Get the size of a full stack.
   -- @return number: Always the same.
   local function get_max_count()
      return FULL_STACK
   end

   --- Build one bag of stacks of the same item.
   -- @param counts table: List of stack sizes.
   -- @return table: List of slots.
   local function build_stacks(counts)
      local slots = bag_text.build_slots({ ("p"):rep(#counts) })
      for index, count in ipairs(counts) do
         slots[index].item.count = count
      end
      return slots
   end

   it("combines stacks that have room left", function()
      local slots = build_stacks({ 5, FULL_STACK, 3, 2, 1 })
      local merges, open_count = moves.list_merges(slots, {}, get_max_count)

      assert.equal(4, open_count)
      assert.same({ { from = slots[5], to = slots[1] }, { from = slots[4], to = slots[3] } }, merges)
   end)

   it("fills up a locked stack and never takes from it", function()
      local slots = build_stacks({ 5, 3, 2 })
      local merges = moves.list_merges(slots, bag_text.build_locks({ [0] = { [3] = "p" } }), get_max_count)

      assert.same({ { from = slots[2], to = slots[3] } }, merges)
   end)

   it("keeps two locked stacks apart", function()
      local slots = build_stacks({ 5, 3 })
      local saved = bag_text.build_locks({ [0] = { [1] = "p", [2] = "p" } })
      assert.equal(0, #moves.list_merges(slots, saved, get_max_count))
   end)

   it("skips different items, busy items, and excluded bags", function()
      local slots = build_stacks({ 5, 3, 2, 1 })
      slots[2].item.link = "other"
      slots[3].is_busy = true
      slots[4].is_fixed = true
      assert.equal(0, #moves.list_merges(slots, {}, get_max_count))
   end)
end)

describe("moves.list_swaps", function()
   --- Check that swaps reach a target, and how many rounds they take.
   -- @param case table: The bags to start `from` and to get `to`, the number of `rounds`, and optionally `can_hold`.
   local function check(case)
      local slots = bag_text.build_slots(case.from)
      local target = list_items(bag_text.build_slots(case.to))
      local can_hold = case.can_hold or bag_text.accept_all

      local _, rounds = bag_text.make_swaps(moves.list_swaps, slots, target, can_hold)
      assert.same(case.to, bag_text.describe_slots(slots))
      assert.equal(case.rounds, rounds)
   end

   it("makes no moves when everything is in place", function()
      check({ from = { "ab.c" }, to = { "ab.c" }, rounds = 0 })
   end)

   it("swaps every pair in one round", function()
      check({ from = { "badc.e" }, to = { "abcde." }, rounds = 1 })
      check({ from = { "zyxwvutsrqponmlkjihgfedcba.." }, to = { "..abcdefghijklmnopqrstuvwxyz" }, rounds = 1 })
   end)

   it("needs two rounds when every item has to go to a different slot", function()
      check({ from = { "bcdefa" }, to = { "abcdef" }, rounds = 2 })
      check({ from = { "bcdefga" }, to = { "abcdefg" }, rounds = 2 })
   end)

   it("doesn't move identical stacks", function()
      check({ from = { "aab." }, to = { "baa." }, rounds = 1 })
   end)

   it("works around bags that don't accept every item", function()
      check({
         from = { "BCaA", "b" },
         to = { "ABCb", "a" },
         can_hold = bag_text.accept_lowercase_in_bag_1,
         rounds = 2,
      })
   end)

   it("reaches every order that bags with limits allow", function()
      local CASES = 500
      local SEED = 20261224
      local SWAPS = 40
      local BAGS = { "ABCDEab..", "cdef." }
      local can_hold = bag_text.accept_lowercase_in_bag_1

      --- Make random swaps that the bags allow.
      -- @param slots table: List of slots, updated in place.
      local function shuffle(slots)
         for _ = 1, SWAPS do
            local slot, other = slots[math.random(#slots)], slots[math.random(#slots)]
            local is_allowed = not slot.item or can_hold(other.bag, slot.item)
            if is_allowed and (not other.item or can_hold(slot.bag, other.item)) then
               slot.item, other.item = other.item, slot.item
            end
         end
      end

      math.randomseed(SEED)
      for _ = 1, CASES do
         local slots = bag_text.build_slots(BAGS)
         shuffle(slots)
         local target = list_items(slots)
         local expected = bag_text.describe_slots(slots)
         shuffle(slots)

         bag_text.make_swaps(moves.list_swaps, slots, target, can_hold)
         assert.same(expected, bag_text.describe_slots(slots))
      end
   end)

   it("settles everything that a busy item doesn't hold up", function()
      local slots = bag_text.build_slots({ "fabcde" })
      local target = list_items(bag_text.build_slots({ "abcdef" }))
      slots[3].is_busy = true

      local touched, rounds = bag_text.make_swaps(moves.list_swaps, slots, target, bag_text.accept_all)

      -- Slot 2 needs the busy item, so it gets the item that slot 3 needs.
      assert.same({ "acbdef" }, bag_text.describe_slots(slots))
      assert.is_nil(touched[slots[3]])
      assert.equal(2, rounds)
   end)

   it("drops the bigger stack on the smaller one", function()
      local slots = bag_text.build_slots({ "ab" })
      slots[1].item = { id = 1, link = "potion", count = 5 }
      slots[2].item = { id = 1, link = "potion", count = 20 }
      local target = { slots[2].item, slots[1].item }

      local swaps, needed = moves.list_swaps(slots, target, bag_text.accept_all)

      assert.equal(1, needed)
      assert.same({ { from = slots[2], to = slots[1] } }, swaps)
   end)
end)
