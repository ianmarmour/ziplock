# Ziplock: Locking Items to Bag Slots

## Introduction

The Clean Up Bags button in WoW Forever moves every item, including those a player keeps in a fixed place, such as a Hearthstone. The sort takes no arguments [[1]](#citations), and only whole bags can be excluded from it [[2]](#citations). Ziplock is an addon that locks an item to an exact slot, returns it there when it moves, and sorts the other items around it.

## Definitions

- **Lock**: a saved pairing of one bag slot with one item ID.
- **Stray item**: an item that is in the player's bags but not in the slot locked to it.
- **Taint**: the client's mark on values written by addons, which blocks protected actions that later read them [[3]](#citations).
- **Snapshot**: a table with the contents of every carried slot at one moment.
- **Stand-in client**: the test double for the game's API in `spec/integration/fake_client.lua`.

## Requirements

- **R1**: Middle clicking an item in a carried bag opens a menu with one option, which locks the item to the slot it is in.
- **R2**: On a locked slot, that option removes the lock. Locks are saved per character.
- **R3**: A sort never moves an item that is in its locked slot. It puts the other items in an order close to the game's.
- **R4**: A stray item returns to its slot without player action. While the item isn't in the bags, the slot accepts any item.
- **R5**: Items never move in combat, while the player is dead, or while the cursor is in use.
- **R6**: The game's own bag windows and clicks keep working. Without locks, the game's own sort runs.
- **R7**: At rest, Ziplock runs no code per frame, and a bag change allocates no memory.
- **R8**: No frame spends more than 1 ms in Ziplock.
- **R9**: A sort follows the settings of each bag: its assigned item types, and whether it is excluded from sorting.

## In Scope

- The backpack, bags 1 to 4, and the reagent bag.
- Separate and combined bag windows.
- WoW Forever 1.60.1 (interface 16001).

## Out of Scope

- The bank and the keyring.
- Replacing the game's bag windows, or adding sort options.
- Other versions of World of Warcraft.

## Design

### Overview

Ziplock adds to the game's bag code, and replaces one part of it: the action of the Clean Up Bags button. The game's sort can't leave a slot alone. When at least one slot is locked, the button starts Ziplock's own sort instead, which takes a snapshot, computes the item each slot should hold, and swaps items until the bags match. Without locks, the button does what it always did.

```mermaid
flowchart LR
    subgraph Game
        Windows[Bag windows]
        Button[Clean Up Bags button]
        Sort[C_Container.SortBags]
        Items[Item functions]
        Events[Bag and combat events]
        Saved[(ZiplockLocks)]
    end
    subgraph Ziplock
        Buttons[buttons] -->|middle click| Menu[menu]
        Entry[ziplock] --> Mover[mover]
        Mover --> Plan[plan]
        Mover --> Moves[moves]
        Mover --> Bags[bags]
        Menu --> Locks[locks]
        Plan --> Locks
        Moves --> Locks
    end
    Windows -->|UpdateItems hook| Buttons
    Button -->|click| Entry
    Entry -->|without locks| Sort
    Sort -->|hook| Entry
    Events --> Entry
    Bags --> Items
    Locks --> Saved
```

### Frontend

The frontend adds a padlock and a menu to the game's bag windows.

#### Padlock

A 14 px padlock is drawn in the bottom left corner of a locked slot, away from the stack count. Its texture is created the first time a button shows a locked slot.

![A backpack before and after a sort, with a stack of potions locked to slot 11 that stays in place](images/sort.png)

#### Menu

The menu uses the game's own menu system. Its title is the name of the item, and its option is **Lock** or **Unlock**. If a locked slot holds another item while its own is missing, the title names the locked one. To move a lock, the player unlocks the item, moves it, and locks it again.

![The menu for a Hearthstone, before and after locking it](images/menu.png)

The game's click handler uses an item on any click that isn't a left click [[4]](#citations). Middle clicks are therefore read from the `OnMouseUp` script and never registered as clicks.

### Backend

The backend is six Lua modules that share the addon's private table. Only `bags` calls the game's item functions, so the planning code runs in unit tests without a client.

#### Planner

`plan` holds pure functions over a list of slots.

| Function                                  | Returns                                                   |
| ----------------------------------------- | --------------------------------------------------------- |
| `build_sorted_target(slots, saved, bags)` | The item each slot should hold after a sort               |
| `build_target(slots, saved, can_hold)`    | The item each slot should hold when only stray items move |
| `find_lock(slots, saved, position)`       | The locked slot that a stack belongs in                   |

`build_sorted_target` sets the locked slots aside, sorts the remaining items, and fills the open slots in this order:

1. Bags that only accept certain items, such as an herb bag or the reagent bag.
2. Bags the player assigned an item type to. A bag can have several types.
3. General bags, and then any other bag that has room.

Bags the player excluded from sorting keep their items. An item only moves into one if a lock took its place and it fits nowhere else.

`build_target` swaps a stray item with the item in its slot and leaves the rest alone.

#### Sort Order

The game doesn't document its order. Players report that the Hearthstone comes first and junk last [[5]](#citations). Between those, Ziplock sorts by class, subclass, equipment slot, quality, item level, item ID, and stack size. The order of the classes is one list in `bags`, so it is easy to adjust.

The game's `GetSortBagsRightToLeft` setting [[6]](#citations) decides which bag fills up first. "Right" is the backpack, the rightmost button on the bag bar. The setting is off by default, which starts at the last bag. Slots within a bag always fill up from the top left [[7]](#citations).

#### Moves

`moves` turns a target into rounds of moves. No round uses a slot twice, so the moves of a round are made in one frame.

| Function                                   | Returns                                                            |
| ------------------------------------------ | ------------------------------------------------------------------ |
| `list_merges(slots, saved, get_max_count)` | Moves that combine stacks, and the number of stacks with room left |
| `list_swaps(slots, target, can_hold)`      | The next round of swaps, and the number of swaps left in total     |

The server answers all moves of a round together, so the number of rounds sets the duration of a sort. Two rounds reach any order. The slots that hold the wrong item form chains, in which each slot needs what the next one holds, so every item has to shift by one slot. Two mirrorings of a chain add up to that shift, and a mirroring is a set of swaps that share no slot.

![Eight slots in one chain, sorted from A to H in two rounds of swaps](images/rounds.png)

Bags that only accept certain items rule out some mirrorings. If none is left, the round swaps neighbors in the chain instead, which settles one slot per swap and takes more rounds.

#### Mover

`mover` is a state machine that `ziplock` steps once per frame while it has work.

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> stacks: sort, with at least one lock
    idle --> locks: bag or lock change with a stray item
    locks --> stacks: sort
    stacks --> sort: no stacks left to combine
    sort --> locks: finished with a stray item left
    sort --> idle: finished
    locks --> idle: finished
```

A sort first combines stacks, and then moves items to their places. A locked stack stays in its slot and is filled up first. Each step takes a snapshot and makes one round of moves. The next step starts in the first frame in which both slots of every move have changed and are released. If the game refuses a move, that never happens, and the next step starts once the bags have been quiet for 0.1 s. A part is finished when no moves are left, or when a round changed nothing. Combat pauses the mover until it is over.

The gamepad menu and other addons can start the game's sort without the button. Ziplock then sorts again once the game is done. This is the only case in which a locked item leaves its slot during a sort.

#### Bags

| Function                    | Contract                                                                               |
| --------------------------- | -------------------------------------------------------------------------------------- |
| `read()`                    | Takes a snapshot                                                                       |
| `has_stray_item(saved)`     | Compares item IDs in place, without allocating. This is the only work at rest          |
| `can_hold(bag, item)`       | Applies the limits of the reagent bag and of specialized bags                          |
| `is_made_for(bag, item)`    | Returns true when the bag only accepts certain items, and this is one of them          |
| `is_assigned_to(bag, item)` | Returns true when the player assigned the item's type to the bag                       |
| `get_sort_key(item)`        | Returns text that sorts like the item should                                           |
| `get_max_count(item)`       | Returns the size of a full stack                                                       |
| `is_backpack_first()`       | Returns the direction of the sort                                                      |
| `is_blocked()`              | Returns true in every situation R5 lists                                               |
| `is_confirmed(move)`        | Returns true when both slots of a move have changed and are released                   |
| `move(from, to)`            | Swaps two slots with `PickupContainerItem`, then clears the cursor if the game refused |

#### Data Model

Locks are stored in one saved variable per character, which the client writes on logout and `/reload`. Keys are the game's bag and slot indexes, and values are item IDs. A lookup is two table reads.

```lua
ZiplockLocks = {
   [0] = { [16] = 6948 }, -- Backpack, slot 16: Hearthstone
}
```

A snapshot is a list of slots, and is dropped after each step:

```lua
{ bag = 0, slot = 16, group = "general", is_fixed = false, is_busy = false, item = { id = 6948, link = "...", count = 1 } }
```

`group` names the bags that are sorted together. `is_fixed` marks bags the player excluded from sorting, and `is_busy` marks items the game is still moving.

### Alternatives Considered

- **Pick any slot from a grid in the menu**: was the first version of the menu. Dragging the item to its slot first has the same result, with a single option and 160 fewer lines of code in `menu`.
- **Replace the bag windows**: gives full control over clicks and layout, but breaks R6 and must follow every change Blizzard makes to its windows.
- **Let the game sort, and then move the locked items back**: keeps the game's exact order, and was the first version of Ziplock. In the game, players see their locked items leave and return on every sort, which breaks R3. It also moves most items twice.
- **Replace `C_Container.SortBags`**: also covers the gamepad menu, but the game's menu code would read the new function and carry its taint into other menus.
- **Exclude a locked item's bag from sorting**: uses a setting the game already has, but stops the whole bag from being sorted.

## Security

Addons run without file or operating system libraries [[8]](#citations), and Ziplock reads no data from other players. Two risks remain:

- **Taint** could block the player from using items. Ziplock uses the hooks the game provides for addons, `hooksecurefunc` and `HookScript`, and writes nothing to the game's tables. The one script it replaces belongs to the Clean Up Bags button, which starts nothing but the sort [[9]](#citations). It avoids `ContainerFrameUtil_EnumerateContainerFrames`, which caches its result on the first call [[10]](#citations) and would carry the taint into the game's code.
- **Item loss**: Ziplock never calls a function that uses, sells, or deletes an item. It only swaps slots.

Development dependencies and GitHub Actions are pinned. The CI token is read-only, except in the jobs that publish the coverage badge and the release. Only the job that uploads a release to CurseForge can read the API token for it, which is a repository secret.

## Testing

Unit tests cover `locks`, `plan`, `moves`, and `mover`, including random bags checked against R3. Integration tests load the whole addon into the stand-in client, which simulates latency, sorting, refused moves, combat, and menus. Together they run 99% of the lines in `src`. Taint and the real sort order need a manual check in the game.

| Requirement | Verified by                                                                                                  |
| ----------- | ------------------------------------------------------------------------------------------------------------ |
| R1, R2      | Integration: lock, unlock, lock an item that moved, use the menu while the locked item is missing            |
| R3          | Unit: random bags, several locks, full bags, excluded bags. Integration: locked items are never picked up    |
| R4          | Integration: move a locked item away, use a slot whose item is missing                                       |
| R5          | Integration: combat before and during a move, item on the cursor, and each player state that blocks moves    |
| R6          | Integration: the game sorts without locks, other mouse buttons. Manual: use items after a sort               |
| R7          | Integration: memory use across bag changes, frame hidden at rest                                             |
| R8          | Benchmark in the [appendix](#measurements), run by hand. Manual: the client's profiler                       |
| R9          | Integration: every item type, several types on one bag, specialized bags, the reagent bag, and excluded bags |

## Metrics and Alarming

Ziplock sends no telemetry. The client measures each addon itself [[11]](#citations), and the values are read in game with `C_AddOnProfiler.GetAddOnMetric`.

| Success metric                    | Target    |
| --------------------------------- | --------- |
| `CountTimeOver1Ms` in a session   | 0         |
| Time to finish a sort of 80 slots | Under 1 s |

| Risk metric                                     | Alarm threshold | Response                                               |
| ----------------------------------------------- | --------------- | ------------------------------------------------------ |
| `ADDON_ACTION_BLOCKED` errors that name Ziplock | 1               | Withdraw the release, and find the source of the taint |
| `CountTimeOver5Ms` in a session                 | 1               | Profile the snapshot and planner with the same bags    |

## Open Questions

- How long does a sort take in the real client? A test there on 2026-12-24 confirmed that locked items stay in place, but came before the current rounds of moves. Time a sort of full bags in the game, with separate and combined bags, and use items afterwards.
- How close is the order to the game's? Compare the bags after a sort without locks and one with a lock, and adjust the list of classes in `bags`.
- Which items does the game count as each item type? The names of the types are known, but not the exact items. Ziplock uses the item's class, counts gray items as junk only, and counts crafting reagents as reagents as well.
- Which stack should a lock use when there are several? Ziplock keeps the one already in the slot, and otherwise takes the first it finds. The fullest stack is an alternative.

## Appendix

### Measurements

Measured on 2026-12-24 with Lua 5.1 on Linux and the stand-in client, with 150 ms of simulated latency. The bags have 80 slots and 62 items in random order, and 2 slots are locked.

| Measurement                                              | Result          |
| -------------------------------------------------------- | --------------- |
| Time to finish a sort                                    | 0.43 s          |
| Snapshots per sort                                       | 4               |
| Slowest frame                                            | 0.42 to 0.64 ms |
| Memory allocated per sort, including the stand-in client | 507 KB          |
| Bag change at rest                                       | 0.8 to 1.3 µs   |
| Bag change while a locked item isn't in the bags         | 6 to 8 µs       |

### Citations

Source links point to a mirror of the interface code Blizzard ships with build 1.60.1.71619.

1. [`SortBags` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/ContainerDocumentation.lua#L553-L556)
2. [`DisableAutoSort` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/BagConstantsDocumentation.lua#L50)
3. [Secure Execution and Tainting, Warcraft Wiki](https://warcraft.wiki.gg/wiki/Secure_Execution_and_Tainting)
4. [`ContainerFrameItemButton_OnClick` in Blizzard's bag window code](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L1503)
5. [Items arrange backwards in bag on certain characters, Blizzard forums](https://us.forums.blizzard.com/en/wow/t/help-items-arrange-backwards-in-bag-on-certain-characters/1949473)
6. [`GetSortBagsRightToLeft` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/ContainerDocumentation.lua#L363-L371)
7. [Player report on the order of slots and bags, Blizzard forums](https://us.forums.blizzard.com/en/wow/t/cannot-set-bags-to-loot-to-leftmost-bag-or-reverse-clean-up-order/1404715/12)
8. [Lua functions, Warcraft Wiki](https://warcraft.wiki.gg/wiki/Lua_functions)
9. [`BagItemAutoSortButton` in Blizzard's bag window code](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml#L360-L385)
10. [`ContainerFrameUtil_EnumerateContainerFrames` in Blizzard's bag window code](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L2334-L2374)
11. [`AddOnProfilerMetric` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/AddOnProfilerConstantsDocumentation.lua#L19-L37)
