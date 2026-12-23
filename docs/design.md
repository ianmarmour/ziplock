# Ziplock: Locking Items to Bag Slots

## Introduction

The Clean Up Bags button in WoW Forever moves every item, including those a player keeps in a fixed place, such as a Hearthstone. The sort takes no arguments [[1]](#citations), and only whole bags can be excluded from it [[2]](#citations). Ziplock is an addon that locks an item to an exact slot, returns it there when it moves, and arranges the rest of the sorted items around it.

## Definitions

- **Lock**: a saved pairing of one bag slot with one item ID.
- **Stray item**: an item that is in the player's bags but not in the slot locked to it.
- **Taint**: the client's mark on values written by addons, which blocks protected actions that later read them [[3]](#citations).
- **Snapshot**: a table with the contents of every carried slot at one moment.
- **Stand-in client**: the test double for the game's API in `spec/integration/fake_client.lua`.

## Requirements

- **R1**: Middle clicking an item in a carried bag opens a menu that locks the item to any slot of any bag that accepts it.
- **R2**: The menu removes locks. Locks are saved per character.
- **R3**: After a sort, every locked item is in its slot, and the other items keep the order the game gave them.
- **R4**: A stray item returns to its slot without player action. While the item isn't in the bags, the slot accepts any item.
- **R5**: Items never move in combat, while the player is dead, or while the cursor is in use.
- **R6**: The game's own bag windows, clicks, and sort keep working. Without locks, a sort gives the same result as without Ziplock.
- **R7**: At rest, Ziplock runs no code per frame, and a bag change allocates no memory.
- **R8**: No frame spends more than 1 ms in Ziplock.

## In Scope

- The backpack, bags 1 to 4, and the reagent bag.
- Separate and combined bag windows.
- WoW Forever 1.60.1 (interface 16001).

## Out of Scope

- The bank and the keyring.
- Replacing the game's bag windows or its sort order.
- Other versions of World of Warcraft.

## Design

### Overview

Ziplock runs after the game's bag code and never replaces it. The game first sorts as usual, which moves the locked items too. Once the bags have been quiet for 0.3 s, Ziplock takes a snapshot, computes the item each slot should hold, and swaps items until the bags match.

```mermaid
flowchart LR
    subgraph Game
        Windows[Bag windows]
        Sort[C_Container.SortBags]
        Items[Item functions]
        Events[Bag and combat events]
        Saved[(ZiplockLocks)]
    end
    subgraph Ziplock
        Buttons[buttons] -->|middle click| Menu[menu]
        Entry[ziplock] --> Mover[mover]
        Mover --> Plan[plan]
        Mover --> Bags[bags]
        Menu --> Locks[locks]
        Plan --> Locks
    end
    Windows -->|UpdateItems hook| Buttons
    Sort -->|hook| Entry
    Events --> Entry
    Bags --> Items
    Locks --> Saved
```

### Frontend

The frontend adds a padlock and a menu to the game's bag windows.

#### Padlock

A 14 px padlock is drawn in the bottom left corner of a locked slot, away from the stack count. Its texture is created the first time a button shows a locked slot.

![Mockup of a sort in three steps, with a stack of potions locked to slot 11](images/sort.png)

#### Menu

The menu uses the game's own menu system. Each bag opens a grid with the same layout as its window. Filled slots show the item's icon, and empty slots show their number. Bags that don't accept the item are left out.

![Mockup of the menu for a Hearthstone, with the grid of slots in Bag 1 open](images/menu.png)

The game's click handler uses an item on any click that isn't a left click [[4]](#citations). Middle clicks are therefore read from the `OnMouseUp` script and never registered as clicks.

### Backend

The backend is seven Lua modules that share the addon's private table. Only `bags` calls the game's item functions, so the planning code runs in unit tests without a client.

#### Planner

`plan` holds pure functions over a list of slots.

| Function                                          | Returns                                                                |
| ------------------------------------------------- | ---------------------------------------------------------------------- |
| `build_target(slots, saved, can_hold, is_sorted)` | The item each slot should hold                                         |
| `list_moves(slots, target, can_hold)`             | Swaps that share no slot, and the number of slots that are still wrong |
| `find_lock(slots, saved, position)`               | The locked slot that a stack belongs in                                |

After a sort, `build_target` removes the locked stacks from the game's order and closes the gap around the locked slots. Bags that the game sorts separately, such as the reagent bag and bags with an assigned item type, are planned separately. For a stray item, it swaps the two items involved and leaves the rest alone.

#### Mover

`mover` is a state machine that `ziplock` steps once per frame while it has work.

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> sort: SortBags, with at least one lock
    idle --> locks: bag or lock change with a stray item
    locks --> sort: SortBags
    sort --> locks: finished with a stray item left
    sort --> idle: finished
    locks --> idle: finished
```

Each step takes a snapshot, makes one round of swaps, and waits until the bags have been quiet for 0.1 s. Work finishes when no swaps are left, or when a round doesn't lower the number of wrong slots. The second rule ends the work if the game refuses a move. Combat pauses the mover until it is over.

#### Bags

| Function                | Contract                                                                               |
| ----------------------- | -------------------------------------------------------------------------------------- |
| `read()`                | Takes a snapshot                                                                       |
| `has_stray_item(saved)` | Compares item IDs in place, without allocating. This is the only work at rest          |
| `can_hold(bag, item)`   | Applies the limits of the reagent bag and of specialized bags                          |
| `is_blocked()`          | Returns true in every situation R5 lists                                               |
| `move(from, to)`        | Swaps two slots with `PickupContainerItem`, then clears the cursor if the game refused |

#### Data Model

Locks are stored in one saved variable per character, which the client writes on logout and `/reload`. Keys are the game's bag and slot indexes, and values are item IDs. A lookup is two table reads.

```lua
ZiplockLocks = {
   [0] = { [16] = 6948 }, -- Backpack, slot 16: Hearthstone
}
```

A snapshot is a list of slots, and is dropped after each step:

```lua
{ bag = 0, slot = 16, group = "0", is_fixed = false, is_busy = false, item = { id = 6948, link = "...", count = 1 } }
```

`group` names the bags that the game sorts together. `is_fixed` marks bags the player excluded from sorting, and `is_busy` marks items the game is still moving.

### Alternatives Considered

- **Replace the bag windows**: gives full control over clicks and layout, but breaks R6 and must follow every change Blizzard makes to its windows.
- **Write a new sort**: moves each item once instead of twice, but has to copy the game's sort order, which is undocumented.
- **Swap only the locked items back after a sort**: needs fewer moves, but leaves the displaced items out of order and breaks R3.
- **Exclude a locked item's bag from sorting**: uses a setting the game already has, but stops the whole bag from being sorted.

## Security

Addons run without file or operating system libraries [[5]](#citations), and Ziplock reads no data from other players. Two risks remain:

- **Taint** could block the player from using items. Ziplock only uses the hooks the game provides for addons, `hooksecurefunc` and `HookScript`, and writes nothing to the game's tables. It avoids `ContainerFrameUtil_EnumerateContainerFrames`, which caches its result on the first call [[6]](#citations) and would carry the taint into the game's code.
- **Item loss**: Ziplock never calls a function that uses, sells, or deletes an item. It only swaps slots.

Development dependencies and GitHub Actions are pinned. The CI token is read-only, except in the job that publishes the coverage badge.

## Testing

Unit tests cover `locks`, `plan`, and `mover`, including random bags checked against R3. Integration tests load the whole addon into the stand-in client, which simulates latency, sorting, refused moves, combat, and menus. Together they run 95% of the lines in `src`. Taint and the real sort order need a manual check, described in [Open Questions](#open-questions).

| Requirement | Verified by                                                                                               |
| ----------- | --------------------------------------------------------------------------------------------------------- |
| R1, R2      | Integration: pick a slot in the menu, move a lock, unlock, reagent bag only offered for reagents          |
| R3          | Unit: random bags, several locks, full bags, excluded bags. Integration: sort around locked slots         |
| R4          | Integration: move a locked item away, use a slot whose item is missing                                    |
| R5          | Integration: combat before and during a move, item on the cursor, and each player state that blocks moves |
| R6          | Integration: sort without locks, other mouse buttons. Manual: use items after a sort                      |
| R7          | Integration: memory use across bag changes, frame hidden at rest                                          |
| R8          | Benchmark in the [appendix](#measurements), run by hand. Manual: the client's profiler                    |

## Metrics and Alarming

Ziplock sends no telemetry. The client measures each addon itself [[7]](#citations), and the values are read in game with `C_AddOnProfiler.GetAddOnMetric`.

| Success metric                    | Target    |
| --------------------------------- | --------- |
| `CountTimeOver1Ms` in a session   | 0         |
| Time to finish a sort of 80 slots | Under 3 s |

| Risk metric                                     | Alarm threshold | Response                                               |
| ----------------------------------------------- | --------------- | ------------------------------------------------------ |
| `ADDON_ACTION_BLOCKED` errors that name Ziplock | 1               | Withdraw the release, and find the source of the taint |
| `CountTimeOver5Ms` in a session                 | 1               | Profile the snapshot and planner with the same bags    |

## Open Questions

- Does Ziplock work in the real client? It has only run in the stand-in client. Before the first release, check the menu, padlocks, a sort with locks, and using items afterwards, with both separate and combined bags.
- Which bag does the game's sort fill first? This is undocumented, and players report different directions on different characters [[8]](#citations). Ziplock picks the direction that leaves fewer separate runs of empty slots, and assumes the backpack is first if the bags are full.
- Which stack should a lock use when there are several? Ziplock keeps the one already in the slot, and otherwise takes the first it finds. The fullest stack is an alternative.

## Appendix

### Measurements

Measured on 2026-12-23 with Lua 5.1 on Linux and the stand-in client, with 150 ms of simulated latency. The bags have 80 slots and 62 items, and 2 slots are locked.

| Measurement                                              | Result          |
| -------------------------------------------------------- | --------------- |
| Time to finish a sort, including the game's own          | 2.62 s          |
| Snapshots per sort                                       | 9               |
| Slowest frame                                            | 0.28 to 0.53 ms |
| Memory allocated per sort, including the stand-in client | 640 KB          |
| Bag change at rest                                       | 0.9 to 2 µs     |
| Bag change while a locked item isn't in the bags         | 7 to 16 µs      |

### Citations

Source links point to a mirror of the interface code Blizzard ships with build 1.60.1.71619.

1. [`SortBags` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/ContainerDocumentation.lua#L553-L556)
2. [`DisableAutoSort` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/BagConstantsDocumentation.lua#L50)
3. [Secure Execution and Tainting, Warcraft Wiki](https://warcraft.wiki.gg/wiki/Secure_Execution_and_Tainting)
4. [`ContainerFrameItemButton_OnClick` in Blizzard's bag window code](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L1503)
5. [Lua functions, Warcraft Wiki](https://warcraft.wiki.gg/wiki/Lua_functions)
6. [`ContainerFrameUtil_EnumerateContainerFrames` in Blizzard's bag window code](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L2334-L2374)
7. [`AddOnProfilerMetric` in Blizzard's API documentation](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/AddOnProfilerConstantsDocumentation.lua#L19-L37)
8. [Items arrange backwards in bag on certain characters, Blizzard forums](https://us.forums.blizzard.com/en/wow/t/help-items-arrange-backwards-in-bag-on-certain-characters/1949473)
