<p align="center">
  <img src="docs/images/header.png" alt="Ziplock - For WoW Forever" width="100%">
</p>

<p align="center">
  <a href="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml"><img src="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI status"></a>
  <a href="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml"><img src="https://github.com/ianmarmour/ziplock/raw/badges/coverage.svg" alt="Test coverage"></a>
  <a href="https://www.lua.org/manual/5.1/"><img src="https://img.shields.io/badge/Lua-5.1-2C2D72?logo=lua" alt="Lua 5.1"></a>
  <img src="https://img.shields.io/badge/WoW%20Forever-1.60.1-c79c2e" alt="WoW Forever 1.60.1">
</p>

## Introduction

Ziplock is a lightweight addon for bag management in WoW Forever. It keeps the game's own bags and adds one feature:
locking items to exact bag slots.

![Mockup of the middle click menu, with a grid of slots to lock an item to](docs/images/menu.png)

- Middle click an item to open the menu. Lock the item to the slot it is in, or pick a bag and then a slot.
- Locked slots show a padlock. Middle click one to unlock it.
- The game's Clean Up Bags button works as before, and arranges the other items around the locked ones.
- A locked item goes back to its slot whenever it ends up somewhere else in your bags. During combat, Ziplock waits until
  the fight is over.
- While a locked item isn't in your bags, its slot works like any other.

Locks are saved for each character. They apply to an item, not to one copy of it, so a new stack of the same potion takes
the place of the old one.

See the [design document](docs/design.md) for how it works.

## Prerequisites

- WoW Forever 1.60.1 (interface 16001). The game runs addons on Lua 5.1, so all code targets Lua 5.1.

To work on the addon, you also need:

- Lua 5.1 with its headers, and LuaRocks
- [StyLua](https://github.com/JohnnyMorganz/StyLua) 2.7.0
- Make and zip

## Installation Guide

1. Run `make deps` and then `make release`, or download the `ziplock` artifact of a CI run.
2. Extract `dist/ziplock-<version>.zip` into `World of Warcraft/_forever_/Interface/AddOns`.
3. Restart the game, or type `/reload` if it is running.

Other targets for development:

| Target          | What it does                                          |
| --------------- | ----------------------------------------------------- |
| `make lint`     | Checks the code with luacheck and StyLua              |
| `make test`     | Runs the unit tests                                   |
| `make integ`    | Runs the addon against a stand-in for the game client |
| `make coverage` | Measures how much of the code all the tests run       |
| `make release`  | Runs lint and unit tests, then builds the zip file    |

## Credits

Created by Ian Armour. Released under the [MIT License](LICENSE).

The coins, potion, and gems in the header image are artwork from World of Warcraft, © Blizzard Entertainment, Inc., and
aren't covered by the MIT License. World of Warcraft is a trademark of Blizzard Entertainment, Inc. Ziplock is not
affiliated with Blizzard Entertainment.
