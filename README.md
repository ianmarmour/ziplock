<p align="center">
  <img src="docs/images/header.png" alt="Ziplock" width="100%">
</p>

<p align="center">
  <a href="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml"><img src="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI status"></a>
  <a href="https://github.com/ianmarmour/ziplock/actions/workflows/ci.yml"><img src="https://github.com/ianmarmour/ziplock/raw/badges/coverage.svg" alt="Test coverage"></a>
  <a href="https://www.lua.org/manual/5.1/"><img src="https://img.shields.io/badge/Lua-5.1-2C2D72?logo=lua" alt="Lua 5.1"></a>
  <img src="https://img.shields.io/badge/WoW%20Forever-1.60.1-c79c2e" alt="WoW Forever 1.60.1">
  <a href="https://www.curseforge.com/wow/addons/ziplock"><img src="https://img.shields.io/curseforge/v/1899281?logo=curseforge&label=CurseForge&color=f16436" alt="Latest version on CurseForge"></a>
</p>

## Introduction

Ziplock is a lightweight addon for bag management in WoW Forever. It keeps the game's own bags and adds one feature:
locking items to exact bag slots.

![The middle click menu in the backpack, with one option to lock or unlock an item](docs/images/menu.png)

- Put an item in the slot you want, middle click it, and pick **Lock**. Locked slots show a padlock.
- Middle click a locked slot and pick **Unlock** to remove the lock. Do this first when you want to move the item to
  another slot.
- The game's Clean Up Bags button sorts the other items around the locked ones, which stay where they are. Ziplock does
  this sort itself, in an order close to the game's. Without locks, the game sorts your bags as before.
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

1. Install [Ziplock from CurseForge](https://www.curseforge.com/wow/addons/ziplock), or download the zip file of the
   [latest release](https://github.com/ianmarmour/ziplock/releases/latest) and extract it into
   `World of Warcraft/_forever_/Interface/AddOns`.
2. Restart the game, or type `/reload` if it is running.

To build the zip file yourself, run `make deps` and then `make release`. Targets for development:

| Target          | What it does                                          |
| --------------- | ----------------------------------------------------- |
| `make lint`     | Checks the code with luacheck and StyLua              |
| `make test`     | Runs the unit tests                                   |
| `make integ`    | Runs the addon against a stand-in for the game client |
| `make coverage` | Measures how much of the code all the tests run       |
| `make release`  | Runs lint and unit tests, then builds the zip file    |

## Releases

Every merge to `main` that passes CI is released as a new minor version, on GitHub and on CurseForge. The notes come from
the pull request: the first sentence of its introduction, and its list of changes. A release also covers earlier merges
that failed CI.

The upload to CurseForge needs two settings in the repository, under Secrets and variables > Actions:

| Kind     | Name                    | Value                                                                                    |
| -------- | ----------------------- | ---------------------------------------------------------------------------------------- |
| Variable | `CURSEFORGE_PROJECT_ID` | ID of the CurseForge project. Without it, CI skips the upload                            |
| Secret   | `CURSEFORGE_API_TOKEN`  | [API token](https://authors.curseforge.com/#/settings/api-tokens) of the project's owner |

## Credits

Created by Ian Armour. Released under the [MIT License](LICENSE).

World of Warcraft is a trademark of Blizzard Entertainment, Inc. Ziplock is not affiliated with Blizzard Entertainment.
The pictures of bags are put together from artwork of the game, which belongs to Blizzard Entertainment and isn't covered
by the MIT License.
