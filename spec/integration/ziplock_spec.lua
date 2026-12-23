--- Tests the whole addon against a stand-in for the game client.
local fake_client = require("spec.integration.fake_client")

local ITEMS = {
   a = { id = 1, name = "Apple", max_count = 1 },
   b = { id = 2, name = "Bandage", max_count = 1 },
   c = { id = 3, name = "Cloak", max_count = 1 },
   d = { id = 4, name = "Dagger", max_count = 1 },
   h = { id = 5, name = "Hearthstone", max_count = 1 },
   p = { id = 6, name = "Potion", max_count = 20 },
   r = { id = 7, name = "Rough Stone", max_count = 20, is_reagent = true },
   j = { id = 8, name = "Junk", max_count = 20, quality = 0, class_id = 7 },
   w = { id = 9, name = "Wand", max_count = 1, class_id = 2 },
   H = { id = 6948, name = "Real Hearthstone", max_count = 1 },
}

-- Longer than any chain of moves in these tests takes.
local LONG_ENOUGH = 10

describe("ziplock", function()
   local client

   --- Lock an item to a slot through the menu.
   -- @param from table: Bag and slot index of the item.
   -- @param bag_name string: Name of the bag to lock it to.
   -- @param slot number: Slot index to lock it to.
   local function lock_through_menu(from, bag_name, slot)
      local menu = client:middle_click(from[1], from[2])
      local bag_entry = fake_client.find_entry(menu, bag_name)
      fake_client.find_entry(bag_entry, tostring(slot)).on_click()
   end

   before_each(function()
      client = fake_client.new({ items = ITEMS, sizes = { [0] = 8, [1] = 6, [5] = 4 } })
      client:fill(0, "hdcba...")
   end)

   it("moves an item to the slot picked in the menu", function()
      client:load_addon()
      lock_through_menu({ 0, 1 }, "Bag 1", 6)
      client:advance(LONG_ENOUGH)

      assert.equal(".dcba...", client:describe(0))
      assert.equal(".....h", client:describe(1))
      assert.same({ [1] = { [6] = 5 } }, ZiplockLocks)
      assert.is_true(client.buttons[1][6].padlock.is_shown)
      assert.is_nil(client.buttons[0][1].padlock)
   end)

   it("sorts around a locked item without ever moving it", function()
      client:fill(0, "dhcba...")
      client:fill(1, "..p.r.")
      client:load_addon({ [0] = { [2] = 5 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("ahbcdp..", client:describe(0))
      assert.equal("......", client:describe(1))
      assert.equal("r...", client:describe(5))
      assert.is_nil(client.picked_up[0][2])
      assert.equal(0, client.sorts)
   end)

   it("lets the game sort when nothing is locked", function()
      client:load_addon()
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("abcdh...", client:describe(0))
      assert.equal(1, client.sorts)
      assert.same({}, client.picked_up[0])
   end)

   it("sorts again after another addon or the gamepad menu starts the game's sort", function()
      client:load_addon({ [0] = { [2] = 5, [4] = 1 } })
      client:advance(LONG_ENOUGH)
      C_Container.SortBags()
      client:advance(LONG_ENOUGH)

      assert.equal("bhcad...", client:describe(0))
   end)

   it("puts the Hearthstone first, then equipment, and junk last", function()
      client:fill(0, "jawHh...")
      client:load_addon({ [1] = { [6] = 5 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("Hwaj....", client:describe(0))
      assert.equal(".....h", client:describe(1))
   end)

   it("fills the last bag first unless the player reversed the sort", function()
      client.is_backpack_first = false
      client:load_addon({ [0] = { [1] = 5 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("h.......", client:describe(0))
      assert.equal("abcd..", client:describe(1))
   end)

   it("fills a bag with the item type the player assigned to it", function()
      client:fill(0, "hjwa....")
      client.bag_filters[1] = Enum.BagSlotFlags.ClassJunk
      client:load_addon({ [0] = { [1] = 5 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("hwa.....", client:describe(0))
      assert.equal("j.....", client:describe(1))
   end)

   it("combines stacks into the locked one", function()
      client:fill(0, "p.p.p...")
      client:set_count(0, 1, 18)
      client:set_count(0, 3, 7)
      client:set_count(0, 5, 10)
      client:load_addon({ [0] = { [3] = 6 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("p.p.....", client:describe(0))
      assert.equal(20, client.contents[0][3].count)
      assert.equal(15, client.contents[0][1].count)
      assert.is_nil(client.picked_up[0][3])
   end)

   it("waits for the end of combat before it sorts", function()
      client:load_addon({ [0] = { [1] = 5 } })
      client:set_combat(true)
      client.sort_button:click()
      client:advance(LONG_ENOUGH)
      assert.equal("hdcba...", client:describe(0))

      client:set_combat(false)
      client:advance(LONG_ENOUGH)
      assert.equal("habcd...", client:describe(0))
   end)

   it("doesn't sort bags the player excluded", function()
      client:fill(1, "p.r...")
      client.ignored_bags[1] = true
      client:load_addon({ [1] = { [6] = 5 } })
      client.sort_button:click()
      client:advance(LONG_ENOUGH)

      assert.equal("abcd....", client:describe(0))
      assert.equal("p.r..h", client:describe(1))
   end)

   it("puts a locked item back when the player moves it", function()
      client:load_addon({ [0] = { [1] = 5 } })
      C_Container.PickupContainerItem(0, 1)
      C_Container.PickupContainerItem(1, 3)
      client:advance(LONG_ENOUGH)

      assert.equal("hdcba...", client:describe(0))
      assert.equal("......", client:describe(1))
   end)

   it("lets other items use a slot while its item is missing", function()
      client:fill(0, ".dcba...")
      client:load_addon({ [0] = { [2] = 5 } })
      client:advance(LONG_ENOUGH)
      assert.equal(".dcba...", client:describe(0))

      client:fill(1, "h.....")
      client:report_changes({ [1] = true })
      client:advance(LONG_ENOUGH)
      assert.equal(".hcba...", client:describe(0))
      assert.equal("d.....", client:describe(1))
   end)

   it("waits for the end of combat", function()
      client:set_combat(true)
      client:load_addon({ [1] = { [1] = 5 } })
      client:advance(LONG_ENOUGH)
      assert.equal("hdcba...", client:describe(0))

      client:set_combat(false)
      client:advance(LONG_ENOUGH)
      assert.equal("h.....", client:describe(1))
   end)

   it("stops when combat starts", function()
      client:load_addon({ [1] = { [1] = 5 } })
      client:set_combat(true)
      client:advance(LONG_ENOUGH)
      assert.equal("hdcba...", client:describe(0))
   end)

   it("leaves nothing on the cursor when the game refuses a move", function()
      client.is_refusing = true
      client:load_addon({ [1] = { [1] = 5 } })
      client:advance(LONG_ENOUGH)
      assert.is_nil(client.cursor)
      assert.equal("hdcba...", client:describe(0))
   end)

   for _, state in ipairs(fake_client.PLAYER_STATES) do
      it("waits for the end of " .. state, function()
         client.player_state = state
         client:load_addon({ [1] = { [1] = 5 } })
         client:advance(LONG_ENOUGH)
         assert.equal("hdcba...", client:describe(0))

         client.player_state = nil
         client:advance(LONG_ENOUGH)
         assert.equal("h.....", client:describe(1))
      end)
   end

   it("leaves an item the player is holding on the cursor", function()
      client:load_addon({ [1] = { [1] = 5 } })
      C_Container.PickupContainerItem(0, 2)
      client:advance(LONG_ENOUGH)
      assert.same({ bag = 0, slot = 2 }, client.cursor)
      assert.equal("hdcba...", client:describe(0))
   end)

   it("moves an existing lock instead of adding a second one", function()
      client:load_addon({ [0] = { [1] = 5 } })
      lock_through_menu({ 0, 1 }, "Bag 1", 2)
      client:advance(LONG_ENOUGH)

      assert.same({ [1] = { [2] = 5 } }, ZiplockLocks)
      assert.equal(".h....", client:describe(1))
   end)

   it("locks an item to the slot it is in, and unlocks it", function()
      client:load_addon()
      fake_client.find_entry(client:middle_click(0, 1), "Lock to this slot").on_click()
      assert.same({ [0] = { [1] = 5 } }, ZiplockLocks)
      assert.is_true(client.buttons[0][1].padlock.is_shown)

      local menu = client:middle_click(0, 1)
      assert.is_nil(fake_client.find_entry(menu, "Lock to this slot"))
      fake_client.find_entry(menu, "Unlock from Backpack, slot 1").on_click()
      assert.same({}, ZiplockLocks)
      assert.is_false(client.buttons[0][1].padlock.is_shown)
   end)

   it("only opens a menu on items and locked slots", function()
      client:load_addon({ [0] = { [8] = 6 } })
      assert.is_nil(client:middle_click(0, 7))

      fake_client.find_entry(client:middle_click(0, 8), "Unlock Potion from this slot").on_click()
      assert.same({}, ZiplockLocks)
   end)

   it("ignores other mouse buttons", function()
      client:load_addon()
      client.buttons[0][1]:on_mouse_up("RightButton")
      assert.is_nil(client.menu)
   end)

   it("only offers the reagent bag for reagents", function()
      client:fill(1, "r.....")
      client:load_addon()
      assert.is_nil(fake_client.find_entry(client:middle_click(0, 1), "Reagent Bag"))
      assert.is_not_nil(fake_client.find_entry(client:middle_click(1, 1), "Reagent Bag"))
   end)

   it("lays out a bag's slots like the bag window", function()
      client:load_addon()
      local bag_entry = fake_client.find_entry(client:middle_click(0, 1), "Bag 1")

      -- Six slots in rows of four leave two gaps before the first slot.
      assert.equal(4, bag_entry.columns)
      assert.equal(8, #bag_entry.entries)
      assert.equal("CreateFrame", bag_entry.entries[2].kind)
      assert.equal("1", bag_entry.entries[3].text)
   end)

   it("describes the slot the player points at", function()
      client:load_addon({ [0] = { [2] = 5 } })
      local bag_entry = fake_client.find_entry(client:middle_click(0, 1), "Backpack")

      local tooltip = {}
      fake_client.find_entry(bag_entry, "2").fill_tooltip(tooltip)
      assert.same({ "Backpack, slot 2", "Dagger", "Locked to Hearthstone" }, tooltip)
   end)

   describe("at rest", function()
      local CHANGES = 1000
      -- Allows for noise in the measurement. A single table per change would add up to far more.
      local MAX_KILOBYTES = 1

      --- Measure the memory used while bags change.
      -- @return number: Kilobytes that the changes left for the garbage collector.
      local function measure_changes()
         client:fire("BAG_UPDATE", 0)
         client:fire("BAG_UPDATE_DELAYED")
         collectgarbage()
         collectgarbage("stop")
         local before = collectgarbage("count")
         for _ = 1, CHANGES do
            client:fire("BAG_UPDATE", 0)
            client:fire("BAG_UPDATE_DELAYED")
            client.window:UpdateItems()
         end
         local used = collectgarbage("count") - before
         collectgarbage("restart")
         return used
      end

      it("uses no memory when bags change #memory", function()
         client:load_addon({ [0] = { [1] = 5, [8] = 6 } })
         client.reads = 0

         assert.is_true(measure_changes() < MAX_KILOBYTES)
         assert.equal(0, client.reads)
      end)

      it("uses no memory when bags change in combat #memory", function()
         client:set_combat(true)
         client:load_addon({ [1] = { [1] = 5 } })
         client.reads = 0

         assert.is_true(measure_changes() < MAX_KILOBYTES)
         client:advance(LONG_ENOUGH)
         assert.equal(0, client.reads)
      end)

      it("runs nothing on every frame", function()
         client:load_addon({ [0] = { [1] = 5 } })
         client:advance(LONG_ENOUGH)
         assert.is_false(client.frames[1].is_shown)
      end)
   end)
end)
