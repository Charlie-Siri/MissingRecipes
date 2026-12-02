# Third-party data

Missing Recipes is GPL-3.0 (see LICENSE.md). It bundles data generated from these projects:

## What's Training (recipe list)

`Data/Recipes.lua` is converted from What's Training's WoW Forever recipe tables (`Crafting/Recipes/Camelot/*.lua`):
required skill, recipe item, source types, vendors, quests, reputation, cost and Merchant's Favor for every recipe.

https://www.curseforge.com/wow/addons/whats-training

```
MIT License

Copyright (c) 2019

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## QuestieDB (NPCs and zones)

`Data/Npcs.lua` (names, titles, factions and coordinates of recipe vendors and profession trainers) and
`Data/Zones.lua` (zone-to-map IDs, dungeon names) are generated from QuestieDB, GPL-3.0, by the Questie team.
In game, Missing Recipes also reads QuestieDB directly when it is installed (drops, quests, extra NPCs).

https://github.com/Questie/Questie

## Map tables (Data/Subzones.lua)

`Data/Subzones.lua` is computed by `tools/build_subzones.py` from World of Warcraft Classic Era client tables
(WorldMapOverlay, UiMapXMapArt, UiMap, AreaTable) as published by [wago.tools](https://wago.tools). Area names and map
data are Blizzard Entertainment's; only the derived NPC-to-area table and English area names are bundled.
