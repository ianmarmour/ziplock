--- Stores which item each bag slot is locked to.
-- Locks are a table of bag index to slot index to item ID, so the game can save them as they are.
-- @module locks
local _, ziplock = ...

local locks = {}
ziplock.locks = locks

--- Get the item a slot is locked to.
-- @param saved table: Locks by bag and slot.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @return number or nil: ID of the locked item, or nil when the slot has no lock.
function locks.get(saved, bag, slot)
   local bag_locks = saved[bag]
   if not bag_locks then
      return nil
   end
   return bag_locks[slot]
end

--- Lock a slot to an item, replacing any lock the slot already has.
-- @param saved table: Locks by bag and slot.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @param item_id number: ID of the item to lock.
function locks.set(saved, bag, slot, item_id)
   assert(type(bag) == "number", "bag must be a number")
   assert(type(slot) == "number", "slot must be a number")
   assert(type(item_id) == "number", "item_id must be a number")

   saved[bag] = saved[bag] or {}
   saved[bag][slot] = item_id
end

--- Remove the lock from a slot, if it has one.
-- @param saved table: Locks by bag and slot.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
function locks.clear(saved, bag, slot)
   local bag_locks = saved[bag]
   if not bag_locks then
      return
   end

   bag_locks[slot] = nil
   if next(bag_locks) == nil then
      saved[bag] = nil
   end
end

--- Check whether a slot holds the item it is locked to.
-- @param saved table: Locks by bag and slot.
-- @param slot table: Slot to check, as described in the `plan` module.
-- @return boolean: true when the item has to stay in the slot.
function locks.is_settled(saved, slot)
   return slot.item ~= nil and slot.item.id == locks.get(saved, slot.bag, slot.slot)
end

--- Check whether there are no locks at all.
-- @param saved table: Locks by bag and slot.
-- @return boolean: true when no slot is locked.
function locks.is_empty(saved)
   return next(saved) == nil
end

return locks
