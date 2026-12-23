--- Tests the planning of item positions and moves.
-- Bags are written as strings with one letter per slot, where "." is an empty slot.
local loader = require("spec.loader")

local plan = loader.load_modules({ "locks", "plan" }).plan

local MAX_ROUNDS = 30

--- Build a list of slots from strings.
-- @param contents table: List of strings, one per bag, starting with bag 0.
-- @param options table or nil: `groups` with the group name by bag index, and `fixed` with a set of bag indexes.
-- @return table: List of slots.
local function build_slots(contents, options)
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
            group = groups[bag] or "plain",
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
local function describe_slots(slots, target)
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
local function build_locks(letters)
   local saved = {}
   for bag, bag_letters in pairs(letters) do
      saved[bag] = {}
      for slot, letter in pairs(bag_letters) do
         saved[bag][slot] = letter:byte()
      end
   end
   return saved
end

--- Accept every item in every bag.
-- @return boolean: Always true.
local function accept_all()
   return true
end

--- Accept only lowercase items in bag 1, as if it were a specialized bag.
-- @param bag number: Bag index.
-- @param item table: Item to check.
-- @return boolean: true when the item can go in the bag.
local function accept_lowercase_in_bag_1(bag, item)
   return bag ~= 1 or item.link:match("%l") ~= nil
end

--- Make rounds of moves until there are none left, checking that every move is allowed.
-- @param slots table: List of slots, updated in place.
-- @param target table: Result of `plan.build_target`.
-- @param can_hold function: Takes a bag index and an item, and returns whether the bag accepts it.
-- @return number: Number of rounds it took.
local function make_moves(slots, target, can_hold)
   for round = 0, MAX_ROUNDS do
      local moves = plan.list_moves(slots, target, can_hold)
      if #moves == 0 then
         return round
      end

      local used = {}
      for _, move in ipairs(moves) do
         assert.is_nil(used[move.from])
         assert.is_nil(used[move.to])
         used[move.from] = true
         used[move.to] = true
         assert.is_true(can_hold(move.to.bag, move.from.item))
         assert.is_true(not move.to.item or can_hold(move.from.bag, move.to.item))
         move.from.item, move.to.item = move.to.item, move.from.item
      end
   end
   error("the moves never end")
end

describe("plan.build_target after a sort", function()
   --- Check the target for sorted bags, and that the moves reach it.
   -- @param case table: `bags` and `expected` contents, `locks` by bag and slot, and optionally `options` for
   -- `build_slots` and `can_hold`.
   local function check(case)
      local slots = build_slots(case.bags, case.options)
      local can_hold = case.can_hold or accept_all
      local target = plan.build_target(slots, build_locks(case.locks), can_hold, true)
      assert.same(case.expected, describe_slots(slots, target))

      make_moves(slots, target, can_hold)
      assert.same(case.expected, describe_slots(slots))
   end

   it("keeps the sorted order around a locked slot", function()
      check({
         bags = { "abcde..." },
         locks = { [0] = { [4] = "a" } },
         expected = { "bcdae..." },
      })
   end)

   it("moves a locked item past the end of the sorted items", function()
      check({
         bags = { "abcd", "e..." },
         locks = { [1] = { [4] = "a" } },
         expected = { "bcde", "...a" },
      })
   end)

   it("handles several locks and full bags", function()
      check({
         bags = { "abcd", "efgh" },
         locks = { [0] = { [1] = "h", [2] = "a" }, [1] = { [4] = "b" } },
         expected = { "hacd", "efgb" },
      })
   end)

   it("ignores locks whose item is missing", function()
      check({
         bags = { "abc." },
         locks = { [0] = { [1] = "z" } },
         expected = { "abc." },
      })
   end)

   it("ignores locks on slots that no longer exist", function()
      check({
         bags = { "abc." },
         locks = { [0] = { [9] = "a" } },
         expected = { "abc." },
      })
   end)

   it("doesn't change bags that already match", function()
      check({
         bags = { "bcdae..." },
         locks = { [0] = { [4] = "a" } },
         expected = { "bcdae..." },
      })
   end)

   it("keeps junk after the empty slots", function()
      check({
         bags = { "abc...yz" },
         locks = { [0] = { [5] = "a" } },
         expected = { "bc..a.yz" },
      })
   end)

   it("follows the sort when it fills the last bag first", function()
      check({
         bags = { "....", "ef..", "abcd" },
         locks = { [0] = { [1] = "b" } },
         expected = { "b...", "f...", "acde" },
      })
   end)

   it("follows the sort when it fills the bags backwards", function()
      check({
         bags = { "....", "..fe", "dcba" },
         locks = { [0] = { [1] = "b" } },
         expected = { "b...", "...f", "edca" },
      })
   end)

   it("doesn't mix groups of bags the game sorts separately", function()
      check({
         bags = { "abcd", "xy..", "e..." },
         options = { groups = { [1] = "consumables" } },
         locks = { [0] = { [3] = "x" } },
         expected = { "abxc", "y...", "de.." },
      })
   end)

   it("moves an item to another group when a lock takes the last slot", function()
      check({
         bags = { "abcd", "xy.." },
         options = { groups = { [1] = "consumables" } },
         locks = { [0] = { [1] = "x" } },
         expected = { "xabc", "yd.." },
      })
   end)

   it("leaves bags the sort skips in order", function()
      check({
         bags = { "ab..", "z.yx" },
         options = { fixed = { [1] = true } },
         locks = { [1] = { [3] = "a" } },
         expected = { "by..", "z.ax" },
      })
   end)

   it("never puts items in bags that don't accept them", function()
      check({
         bags = { "ABC.", "de" },
         options = { groups = { [1] = "herbs" } },
         can_hold = accept_lowercase_in_bag_1,
         locks = { [0] = { [1] = "d" } },
         expected = { "dABC", "e." },
      })
   end)
end)

describe("plan.build_target without a sort", function()
   --- Check the target for bags in any order, and that the moves reach it.
   -- @param case table: `bags` and `expected` contents, `locks` by bag and slot, and optionally `can_hold`.
   local function check(case)
      local slots = build_slots(case.bags)
      local can_hold = case.can_hold or accept_all
      local target = plan.build_target(slots, build_locks(case.locks), can_hold, false)
      make_moves(slots, target, can_hold)
      assert.same(case.expected, describe_slots(slots))
   end

   it("swaps a locked item with the item in its slot", function()
      check({
         bags = { "c.ab", "d..." },
         locks = { [1] = { [1] = "a" } },
         expected = { "c.db", "a..." },
      })
   end)

   it("handles locked items in each other's slots", function()
      check({
         bags = { "abc" },
         locks = { [0] = { [1] = "b", [2] = "c", [3] = "a" } },
         expected = { "bca" },
      })
   end)

   it("finds another slot for an item that can't be swapped", function()
      check({
         bags = { "AB.", "c" },
         can_hold = accept_lowercase_in_bag_1,
         locks = { [0] = { [1] = "c" } },
         expected = { "cBA", "." },
      })
   end)

   it("changes nothing when the item in the way fits nowhere else", function()
      check({
         bags = { "AB", "c" },
         can_hold = accept_lowercase_in_bag_1,
         locks = { [0] = { [1] = "c" } },
         expected = { "AB", "c" },
      })
   end)
end)

describe("plan.find_lock", function()
   it("finds the lock a stack belongs to", function()
      local slots = build_slots({ "aab" })
      local saved = build_locks({ [0] = { [2] = "a", [3] = "a" } })

      assert.equal(2, plan.find_lock(slots, saved, 2))
      assert.equal(3, plan.find_lock(slots, saved, 1))
      assert.is_nil(plan.find_lock(slots, saved, 3))
   end)
end)

describe("plan.list_moves", function()
   it("leaves busy items alone", function()
      local slots = build_slots({ "ab" })
      local target = plan.build_target(slots, build_locks({ [0] = { [1] = "b" } }), accept_all, false)
      slots[2].is_busy = true

      assert.equal(0, #plan.list_moves(slots, target, accept_all))
   end)

   it("drops the bigger stack on the smaller one", function()
      local slots = build_slots({ "ab" })
      slots[1].item = { id = 1, link = "potion", count = 20 }
      slots[2].item = { id = 1, link = "potion", count = 5 }
      local target = { slots[2].item, slots[1].item }

      local moves, misplaced = plan.list_moves(slots, target, accept_all)

      assert.equal(2, misplaced)
      assert.equal(1, #moves)
      assert.equal(slots[1], moves[1].from)
      assert.equal(slots[2], moves[1].to)
   end)
end)

describe("plan with random bags", function()
   local CASES = 500
   local SEED = 20261223
   local MAX_BAGS = 5
   local MAX_BAG_SIZE = 20
   local MAX_LOCKS = 6
   local FIRST_LETTER = ("A"):byte()

   --- Build sorted bags with a random number of items.
   -- @return table, number: List of strings, one per bag, and the number of items.
   local function build_random_bags()
      local sizes = {}
      local total = 0
      for bag_position = 1, math.random(MAX_BAGS) do
         sizes[bag_position] = math.random(MAX_BAG_SIZE)
         total = total + sizes[bag_position]
      end

      local item_count = math.random(0, total)
      local text = {}
      for position = 1, total do
         text[position] = "."
         if position <= item_count then
            text[position] = string.char(FIRST_LETTER + position - 1)
         end
      end

      local contents = {}
      local start = 1
      for bag_position, size in ipairs(sizes) do
         contents[bag_position] = table.concat(text, "", start, start + size - 1)
         start = start + size
      end
      return contents, item_count
   end

   --- Lock random slots, sometimes to items that aren't there.
   -- @param slots table: List of slots.
   -- @param item_count number: Number of items in the slots.
   -- @return table: Locks by bag and slot, at most one per item.
   local function build_random_locks(slots, item_count)
      local saved = {}
      local is_used = {}
      for _ = 1, math.random(MAX_LOCKS) do
         local slot = slots[math.random(#slots)]
         local item_id = FIRST_LETTER + math.random(0, item_count)
         if not is_used[item_id] then
            is_used[item_id] = true
            saved[slot.bag] = saved[slot.bag] or {}
            saved[slot.bag][slot.slot] = item_id
         end
      end
      return saved
   end

   it("puts every locked item in place and keeps the rest in order", function()
      math.randomseed(SEED)
      for _ = 1, CASES do
         local contents, item_count = build_random_bags()
         local slots = build_slots(contents)
         local saved = build_random_locks(slots, item_count)

         make_moves(slots, plan.build_target(slots, saved, accept_all, true), accept_all)

         local seen = 0
         local previous_id = 0
         for _, slot in ipairs(slots) do
            local locked_id = saved[slot.bag] and saved[slot.bag][slot.slot]
            local is_present = locked_id and locked_id < FIRST_LETTER + item_count
            if slot.item then
               seen = seen + 1
            end
            if is_present then
               assert.equal(locked_id, slot.item and slot.item.id)
            elseif slot.item then
               assert.is_true(slot.item.id > previous_id)
               previous_id = slot.item.id
            end
         end
         assert.equal(item_count, seen)
      end
   end)
end)
