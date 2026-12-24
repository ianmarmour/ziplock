--- Tests when the mover waits, moves, and stops.
local loader = require("spec.loader")

local mover = loader.load_modules({ "locks", "plan", "moves", "mover" }).mover

local HEARTHSTONE = 6948
local APPLE = 4536

--- Build stand-in bags with one bag of three slots, holding an apple and a hearthstone.
-- @return table: Bags with the functions the mover uses. `reads` and `made_moves` count what the mover does,
-- `is_refusing` ignores the moves, `blocked` makes them wait, and `is_done` confirms them.
local function build_bags()
   local items = { APPLE, HEARTHSTONE, false }
   local bags = { made_moves = 0, reads = 0, blocked = false, is_done = false, is_refusing = false, items = items }

   --- Check whether the hearthstone is out of place.
   -- @param saved table: Locks by bag and slot.
   -- @return boolean: true when slot 3 is locked and doesn't hold it.
   function bags.has_stray_item(saved)
      return saved[0] ~= nil and items[3] ~= HEARTHSTONE
   end

   --- Read the slots.
   -- @return table: List of slots.
   function bags.read()
      bags.reads = bags.reads + 1
      local slots = {}
      for index, item_id in ipairs(items) do
         local item
         if item_id then
            item = { id = item_id, link = tostring(item_id), count = 1 }
         end
         slots[index] = {
            bag = 0,
            slot = index,
            group = "general",
            is_fixed = false,
            is_busy = bags.busy_slot == index,
            item = item,
         }
      end
      return slots
   end

   --- Sort items by ID.
   -- @param item table: Item to sort.
   -- @return string: The ID as text.
   function bags.get_sort_key(item)
      return item.link
   end

   --- Match no bag with any item.
   -- @return boolean: Always false.
   function bags.is_made_for()
      return false
   end
   bags.is_assigned_to = bags.is_made_for

   --- Fill the backpack first.
   -- @return boolean: Always true.
   function bags.is_backpack_first()
      return true
   end

   --- Never let items stack.
   -- @return number: Always 1.
   function bags.get_max_count()
      return 1
   end

   --- Accept every item.
   -- @return boolean: Always true.
   function bags.can_hold()
      return true
   end

   --- Check whether moves have to wait.
   -- @return boolean: true when `blocked` is set.
   function bags.is_blocked()
      return bags.blocked
   end

   --- Check whether a move is done.
   -- @return boolean: true when `is_done` is set.
   function bags.is_confirmed()
      return bags.is_done
   end

   --- Swap two slots, unless moves are refused.
   -- @param from table: Slot to move from.
   -- @param to table: Slot to move to.
   function bags.move(from, to)
      bags.made_moves = bags.made_moves + 1
      if not bags.is_refusing then
         items[from.slot], items[to.slot] = items[to.slot], items[from.slot]
      end
   end

   return bags
end

describe("mover", function()
   local bags
   local saved
   local item_mover

   before_each(function()
      bags = build_bags()
      saved = { [0] = { [3] = HEARTHSTONE } }
      item_mover = mover.new(saved, bags)
   end)

   it("moves an item to its locked slot and stops", function()
      item_mover:start_locks(10)
      item_mover:step(10)
      assert.same({ APPLE, false, HEARTHSTONE }, bags.items)

      item_mover:handle_change(10.2)
      item_mover:step(10.25)
      assert.is_true(item_mover:is_active())
      item_mover:step(10.35)
      assert.is_false(item_mover:is_active())
      assert.equal(1, bags.made_moves)
   end)

   it("does nothing without locks", function()
      saved[0] = nil
      item_mover:start_locks(10)
      item_mover:follow_game_sort(10)
      assert.is_false(item_mover:is_active())
   end)

   it("stays idle when every locked item is in place", function()
      bags.items[2], bags.items[3] = false, HEARTHSTONE
      item_mover:start_locks(10)
      assert.is_false(item_mover:is_active())
   end)

   it("waits while moves are blocked", function()
      bags.blocked = true
      item_mover:start_locks(10)
      item_mover:step(60)
      assert.equal(0, bags.made_moves)
      assert.is_true(item_mover:is_active())

      bags.blocked = false
      item_mover:step(61)
      assert.equal(1, bags.made_moves)
   end)

   it("starts a sort at once", function()
      bags.items[1], bags.items[2], bags.items[3] = false, APPLE, HEARTHSTONE
      item_mover:start_sort(10)
      -- The first step finds no stacks to combine.
      item_mover:step(10)
      item_mover:step(10.01)
      assert.same({ APPLE, false, HEARTHSTONE }, bags.items)
      assert.equal(1, bags.made_moves)
   end)

   describe("with a sort that takes two rounds", function()
      before_each(function()
         bags.items[1], bags.items[2], bags.items[3] = false, HEARTHSTONE, APPLE
         item_mover:start_sort(10)
         item_mover:step(10)
         item_mover:step(10.01)
         assert.equal(1, bags.made_moves)
      end)

      it("starts the second round as soon as the first is confirmed", function()
         item_mover:step(10.02)
         assert.equal(1, bags.made_moves)

         bags.is_done = true
         item_mover:step(10.03)
         assert.same({ APPLE, false, HEARTHSTONE }, bags.items)
         assert.equal(2, bags.made_moves)
      end)

      it("still notices the confirmation after the bags were quiet for a while", function()
         bags.busy_slot = 1
         item_mover:handle_change(10.02)
         item_mover:step(10.13)
         assert.equal(1, bags.made_moves)

         bags.busy_slot = nil
         bags.is_done = true
         item_mover:step(10.14)
         assert.equal(2, bags.made_moves)
      end)

      it("doesn't check for busy items on every frame", function()
         bags.is_done = true
         bags.busy_slot = 1
         bags.reads = 0
         for frame = 0, 100 do
            item_mover:step(10.02 + frame / 100)
         end
         -- Checking 10 times a second is enough.
         assert.is_true(bags.reads <= 11)
      end)
   end)

   it("waits for the game's sort to settle", function()
      item_mover:follow_game_sort(10)
      item_mover:step(10.8)
      item_mover:handle_change(10.9)
      item_mover:step(10.95)
      assert.equal(0, bags.reads)

      item_mover:step(11.01)
      item_mover:step(11.02)
      assert.same({ APPLE, false, HEARTHSTONE }, bags.items)
   end)

   it("waits for busy items, but not forever", function()
      bags.busy_slot = 1
      item_mover:start_locks(10)
      for frame = 0, 100 do
         item_mover:step(10 + frame / 100)
      end
      assert.equal(0, bags.made_moves)
      -- Checking 10 times a second is enough.
      assert.is_true(bags.reads <= 11)

      item_mover:step(12.1)
      assert.equal(1, bags.made_moves)
   end)

   it("gives up when moves are refused", function()
      bags.is_refusing = true
      item_mover:start_locks(10)
      item_mover:step(10)
      item_mover:step(12)
      assert.is_false(item_mover:is_active())
      assert.equal(1, bags.made_moves)
   end)
end)
