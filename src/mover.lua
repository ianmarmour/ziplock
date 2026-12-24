--- Sorts the bags around the locked slots, and brings locked items back to their slots.
-- This takes a few rounds of moves, and the game has to confirm each one before the next.
-- @module mover
local _, ziplock = ...
local locks = ziplock.locks
local moves = ziplock.moves
local plan = ziplock.plan

local mover = {}
ziplock.mover = mover

-- Seconds to wait for the first bag change after items start moving.
local MOVE_WAIT = 1
-- Seconds without bag changes before a round of moves counts as done, and between checks for busy items.
local MOVE_QUIET_WAIT = 0.1
-- Extra seconds to wait for busy items. Some stay busy, such as those attached to a letter.
local BUSY_WAIT = 2

local MODE_IDLE = "idle"
-- Bringing locked items back to their slots.
local MODE_LOCKS = "locks"
-- Combining stacks, which is the first part of a sort.
local MODE_STACKS = "stacks"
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
   self.target = nil
   self.round = nil
   self.last_remaining = math.huge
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

--- Start sorting the bags around the locked slots.
-- @param now number: Current time in seconds.
function Mover:start_sort(now)
   self:set_mode(MODE_STACKS)
   self:wait(now, 0)
end

--- Sort the bags again after the game's own sort, which moves the locked items too. Call this when it starts.
-- @param now number: Current time in seconds.
function Mover:follow_game_sort(now)
   if not locks.is_empty(self.saved) then
      self:start_sort(now)
      self:wait(now, MOVE_WAIT)
   end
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
   if self:is_active() then
      self:wait(now, MOVE_QUIET_WAIT)
   end
end

--- Plan the next round of moves.
-- @param slots table: List of slots.
-- @return table, number: List of moves, and a number that goes down with every round that succeeds.
function Mover:plan_round(slots)
   if self.mode == MODE_STACKS then
      return moves.list_merges(slots, self.saved, self.bags.get_max_count)
   end

   -- One target lasts until the work is finished. Between rounds, items are in places that mean nothing.
   self.target = self.target or plan.build_target(slots, self.saved, self.bags.can_hold)
   return moves.list_swaps(slots, self.target, self.bags.can_hold)
end

--- Check whether the game has confirmed every move of the last round.
-- @return boolean: true when the next round can start right away.
function Mover:is_round_confirmed()
   if not self.round then
      return false
   end
   for _, move in ipairs(self.round) do
      if not self.bags.is_confirmed(move) then
         return false
      end
   end
   return true
end

--- Make the next round of moves once the bags have settled. Call this on every frame while the mover is active.
-- @param now number: Current time in seconds.
function Mover:step(now)
   if not self:is_active() or self.bags.is_blocked() then
      return
   end
   -- Without a confirmation, wait until the bags stop changing. The game may have refused some of the moves.
   local is_confirmed = self:is_round_confirmed()
   if now < self.ready_at and not is_confirmed then
      return
   end
   if is_confirmed then
      self.round = nil
   end

   local slots = self.bags.read()
   if now < self.deadline and has_busy_slot(slots) then
      self.ready_at = now + MOVE_QUIET_WAIT
      return
   end

   local round, remaining = self:plan_round(slots)
   -- When a round changed nothing, the game refused its moves. Repeating them won't help.
   if #round == 0 or remaining >= self.last_remaining then
      self:finish(slots)
      return
   end

   self.last_remaining = remaining
   self.round = round
   for _, move in ipairs(round) do
      self.bags.move(move.from, move.to)
   end
   self:wait(now, MOVE_WAIT)
end

--- End the current work, and start what comes after it.
-- @param slots table: List of slots.
function Mover:finish(slots)
   if self.mode == MODE_STACKS then
      self:set_mode(MODE_SORT)
      -- The moves start in the next frame, to keep this one short.
      self.target = plan.build_sorted_target(slots, self.saved, self.bags)
   -- A sort leaves locked items out of place if the locks or the bags changed since it started.
   elseif self.mode == MODE_SORT and self.bags.has_stray_item(self.saved) then
      self:set_mode(MODE_LOCKS)
   else
      self:set_mode(MODE_IDLE)
   end
end

return mover
