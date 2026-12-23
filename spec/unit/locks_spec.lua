--- Tests the lock store.
local loader = require("spec.loader")

local locks = loader.load_modules({ "locks" }).locks

describe("locks", function()
   it("returns nil for a slot without a lock", function()
      assert.is_nil(locks.get({}, 0, 1))
      assert.is_nil(locks.get({ [0] = { [2] = 6948 } }, 0, 1))
   end)

   it("locks a slot and replaces its lock", function()
      local saved = {}

      locks.set(saved, 0, 16, 6948)
      assert.equal(6948, locks.get(saved, 0, 16))

      locks.set(saved, 0, 16, 118)
      assert.equal(118, locks.get(saved, 0, 16))
   end)

   it("leaves nothing behind when the last lock is cleared", function()
      local saved = {}
      locks.set(saved, 2, 3, 6948)
      locks.set(saved, 2, 4, 118)

      locks.clear(saved, 2, 3)
      assert.is_nil(locks.get(saved, 2, 3))
      assert.equal(118, locks.get(saved, 2, 4))
      assert.is_false(locks.is_empty(saved))

      locks.clear(saved, 2, 4)
      locks.clear(saved, 2, 4)
      assert.is_true(locks.is_empty(saved))
   end)

   it("rejects arguments of the wrong type", function()
      assert.has_error(function()
         locks.set({}, 0, 1, "Hearthstone")
      end, "item_id must be a number")
   end)
end)
