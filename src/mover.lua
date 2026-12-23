--- Moves items to their locked slots over several updates, waiting for the game to confirm each round of moves.
-- @module mover
local _, ziplock = ...
local locks = ziplock.locks
local plan = ziplock.plan

local mover = {}
ziplock.mover = mover

-- Seconds to wait for the first bag change after the game's sort starts. It never comes if the bags were in order.
local SORT_WAIT = 1.5
-- Seconds to wait for the first bag change after moving items.
local MOVE_WAIT = 1
-- Seconds without bag changes before the game's sort counts as done. Its order is lost if items move too early.
local SORT_QUIET_WAIT = 0.3
-- Seconds without bag changes before a round of moves counts as done, and between checks for busy items.
local MOVE_QUIET_WAIT = 0.1
-- Extra seconds to wait for busy items. Some stay busy, such as those attached to a letter.
local BUSY_WAIT = 2

local MODE_IDLE = "idle"
local MODE_LOCKS = "locks"
local MODE_SORT = "sort"

local Mover = {}
Mover.__index = Mover

--- Create a mover.
-- @param saved table: Locks by bag and slot.
-- @param bags table: The `bags` module, or a stand-in with the same functions.
-- @return table: The mover.
function mover.new(saved, bags)
   assert(type(saved) == "table", "saved must be a table")
   assert(type(bags) == "table", "bags must be a table")

   return setmetatable({
      saved = saved,
      bags = bags,
      mode = MODE_IDLE,
      ready_at = 0,
      deadline = 0,
   }, Mover)
end

--- Check whether any item is still moving.
-- @param slots table: List of slots.
-- @return boolean: true when at least one slot is busy.
local function has_busy_slot(slots)
   for _, slot in ipairs(slots) do
      if slot.is_busy then
         return true
      end
   end
   return false
end

--- Switch to a new kind of work, forgetting the progress of the last one.
-- @param mode string: One of the MODE constants.
function Mover:set_mode(mode)
   self.mode = mode
   self.sort_target = nil
   self.last_misplaced = math.huge
end

--- Put off the next step.
-- @param now number: Current time in seconds.
-- @param seconds number: Seconds to wait.
function Mover:wait(now, seconds)
   self.ready_at = now + seconds
   self.deadline = self.ready_at + BUSY_WAIT
end

--- Check whether there is work left, so `step` has to be called.
-- @return boolean: true when there is work left.
function Mover:is_active()
   return self.mode ~= MODE_IDLE
end

--- Start arranging the bags around the locked slots. Call this when the game's sort starts.
-- @param now number: Current time in seconds.
function Mover:start_sort(now)
   if locks.is_empty(self.saved) then
      return
   end
   self:set_mode(MODE_SORT)
   self:wait(now, SORT_WAIT)
end

--- Start moving items back to their locked slots, if any are out of place. Call this whenever the bags change.
-- @param now number: Current time in seconds.
function Mover:start_locks(now)
   -- Work in progress ends with a check of the locks.
   if not self:is_active() and self.bags.has_stray_item(self.saved) then
      self:set_mode(MODE_LOCKS)
      self:wait(now, 0)
   end
end

--- Report that the contents of a bag changed.
-- @param now number: Current time in seconds.
function Mover:handle_change(now)
   if not self:is_active() then
      return
   end

   if self.mode == MODE_SORT and not self.sort_target then
      self:wait(now, SORT_QUIET_WAIT)
   else
      self:wait(now, MOVE_QUIET_WAIT)
   end
end

--- Get the item that belongs in every slot.
-- @param slots table: List of slots.
-- @return table: Result of `plan.build_target`.
function Mover:get_target(slots)
   if self.mode ~= MODE_SORT then
      return plan.build_target(slots, self.saved, self.bags.can_hold, false)
   end

   -- The game's order is only intact before the first move, so a sort keeps one target throughout.
   if not self.sort_target then
      self.sort_target = plan.build_target(slots, self.saved, self.bags.can_hold, true)
   end
   return self.sort_target
end

--- Make the next round of moves once the bags have settled. Call this on every frame while the mover is active.
-- @param now number: Current time in seconds.
function Mover:step(now)
   if not self:is_active() or now < self.ready_at or self.bags.is_blocked() then
      return
   end

   local slots = self.bags.read()
   if now < self.deadline and has_busy_slot(slots) then
      self.ready_at = now + MOVE_QUIET_WAIT
      return
   end

   local moves, misplaced = plan.list_moves(slots, self:get_target(slots), self.bags.can_hold)
   -- Every round puts more items in place, unless the game refused the moves. Repeating them won't help then.
   if #moves == 0 or misplaced >= self.last_misplaced then
      self:finish()
      return
   end

   self.last_misplaced = misplaced
   for _, move in ipairs(moves) do
      self.bags.move(move.from, move.to)
   end
   self:wait(now, MOVE_WAIT)
end

--- End the current work. A sort can leave items out of place if the locks or the bags changed since it started.
function Mover:finish()
   if self.mode == MODE_SORT and self.bags.has_stray_item(self.saved) then
      self:set_mode(MODE_LOCKS)
   else
      self:set_mode(MODE_IDLE)
   end
end

return mover
