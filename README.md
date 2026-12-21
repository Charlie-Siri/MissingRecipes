# Missing Recipes

Lists the recipes your character's professions are still missing, and for each one everything you need to learn it.

Open it with **`/mr`** (or the addon compartment button, or a key binding under Key Bindings > AddOns).

## What it shows

**Tabs**: one per profession you have, with how many recipes you're missing.

**The list** (left) is grouped by whether you could learn the recipe right now:

- **Ready to learn**: you meet the skill, level and reputation requirements. You only need to get the recipe.
- **Within 25 skill points**
- **Later**

Each row shows how you get it (Trainer, Vendor, Drop, Quest, Object, Crafted) and the skill it needs. Vendor recipes
also say where to buy them: **Vendor (Tarren Mill, Hillsbrad Foothills +2)** names the town and zone of the best vendor
for you (in your zone first, then on your continent), and how many other vendors sell it. The search box finds
recipes by town or zone too ("tarren", "booty bay"). coloured
green (you have it), blue (close) or red (far). Search box and filters: source type, "Learnable now",
"Other faction" (recipes only the other faction can get, hidden by default) and "Ignored".
Right-click a recipe to ignore it. Shift-click links it in chat.

**The detail** (right), for the selected recipe:

- **Requirements**, each checked against your character (✓ / ✗):
  profession skill (and whether your skill cap needs the next rank first), character level,
  reputation (with your current standing, every alternative faction shown), training cost against your money,
  Merchant's Favor against what you have, and whether the recipe item is **bind on pickup** (get it yourself)
  or **tradeable** (buy it from players or the Auction House).
- **Trainer**: the trainers of your faction who teach that skill level, nearest (your zone) first, with coordinates.
  A trainer's rank comes from their title (Journeyman 150, Expert 225, Artisan 300).
- **Vendor**: every vendor for your faction, with town, zone and coordinates, roaming vendors' zones, and
  **stock**: limited (how many you saw, and when), unlimited, or not checked yet. Price you saw, or the Merchant's
  Favor cost from the data.
- **Drop** (needs QuestieDB): each monster that drops it with level, Elite/Rare and location. When many monsters drop
  it: how many, their usual level range, the zones most of them are in, and the ones in your current zone. Chests and
  containers too.
- **Quest**: name, required level, done / in your log / not done, where it starts (all starters when WoW Forever has
  a copy per starting zone), required skill or reputation, and the **chain of quests to do first**, filtered to your
  race and faction.
- **Auction House**: for tradeable recipes, with Auctionator's last price if you use Auctionator.

Click any **[x, y]** coordinates to get a TomTom arrow (if installed) or a map pin.

**At vendors**: opening a vendor records the recipes it sells (stock, price, currency) and prints the ones you're
missing, with "limited, 1 left" and whether you can learn them yet. It also prints recipes the data says this vendor
sells but that aren't on sale ("Not on sale here right now: ...").

**Not on sale**: when you've opened a vendor and a recipe the data lists for it wasn't there, the recipe's detail says
so on that vendor's line ("Not on sale when you visited (Wed 02 Dec 01:23)"): never seen there means it may not be
available yet (Blizzard keeps some recipes off sale, like Recipe: Disorienting Smog Potion in December 2026); seen on an
earlier visit means it was probably sold out. When every vendor you could buy it from was checked and none had it, a
warning sits at the top of the detail: "Probably not available right now". If the vendor window's item filter was on,
nothing is claimed. Visits from before this feature are taken from the newest recipe you saw at each vendor.

**Tooltips**: recipe items say "Missing recipe: needs Alchemy 125 (you have 110)" or "you can learn it" anywhere you
see them (Auction House, vendors, loot, chat links).

| Command | What it does |
| --- | --- |
| `/mr` | Open or close the window |
| `/mr <profession>` | Open on a profession (`/mr alch`) |
| `/mr find <text>` | Open with a search |
| `/mr alerts on\|off` | Chat line at vendors selling recipes you're missing (default on) |
| `/mr tooltip on\|off` | Missing-recipe line on recipe tooltips (default on) |
| `/mr stock` | Recipe listings you've seen at vendors, newest first |
| `/mr debug` | Which client APIs exist (WoW Forever mixes Classic and modern APIs) |
| `/mr log [n]`, `level`, `echo`, `clear` | The action log (also in `WTF/Account/<ACCOUNT>/SavedVariables/MissingRecipes.lua`) |

## Where the data comes from

| What | Source |
| --- | --- |
| The 2,195 recipes: skill, recipe item, source types, vendors, quests, reputation, cost, Merchant's Favor, bind type | [What's Training](https://www.curseforge.com/wow/addons/whats-training)'s WoW Forever tables (MIT), bundled in `Data/Recipes.lua` |
| Names, titles, factions, coordinates of 574 recipe vendors and profession trainers; zone maps | QuestieDB (GPL-3.0), bundled in `Data/Npcs.lua`, `Data/Zones.lua` |
| Which monsters drop a recipe, chests and containers, quest names, starters, prerequisites | QuestieDB, read in game when it's installed (optional) |
| Vendor stock and prices | What **you** see at vendors (no database has WoW Forever's live stock) |
| The town or area each vendor and trainer stands in (Tarren Mill, Booty Bay...) | The game's map exploration overlays (WorldMapOverlay and related tables, Classic Era client, via [wago.tools](https://wago.tools)), in `Data/Subzones.lua`: an NPC inside an overlay's rectangle is in that area, "near" it within 15 map pixels; cities have no overlays, so the city is the place |
| Your skill, known recipes, level, reputation, Merchant's Favor, money, quests | The game |

Coverage measured on 2026-11-29: QuestieDB knows the monsters for 651 of 747 drop recipes (12 more come from
objects), 1,501 of 1,512 vendor locations, and 193 of 194 recipe quests.

Corrections checked in game live in `tools/build_data.py` (`NOT_SOLD_BY`, `ADD_SOURCES`) and are applied on every
rebuild. So far: Pix Xizzix in Booty Bay doesn't sell the five flask recipes (Titans, Supreme Power, Distilled
Wisdom, Chromatic Resistance, Petrification). That was his Season of Discovery stock; on Forever his shop had 26
items and no recipes (2026-12-02 and 12-04). They come from boss drops and the AH instead.

Rebuild the bundled data after What's Training or QuestieDB update (needs luajit and python3 with `cbor2`).
Note: the What's Training installed on 2026-12-14 adds a `questFaction` key the build doesn't handle yet, so a
rebuild stops until that's added.

```sh
tools/build_data.sh                 # everything, including the subzones
python3 tools/build_subzones.py     # just Data/Subzones.lua (downloads the map tables into build/db2 the first time)
```

## Inspiration

Looked at before building this: **ForeverRecipes** (missing recipes inside the profession window, sources in
tooltips, "availability unconfirmed" for old limited-stock listings), **Ackis Recipe List** and **Missing TradeSkills
List** (scan, then list missing recipes with acquisition details and waypoints), **EzWoW Profession Recipes**
("source unknown" marking, learnable-now filter), and **What's Training** (its Forever recipe data is used here).
Missing Recipes keeps its own window so it doesn't fight addons that already change the profession window
(FojjiCore, Blessed Profesiones, What's Training).

## Known limits

- **Stock**: "limited" or "unlimited" is only known for vendors you've opened. Classic had limited-stock recipes that
  restock slowly; WoW Forever may have changed some.
- **Trainer ranks** come from titles. A title without a rank ("Herbalism Trainer") is listed for every skill level.
- **Drop rates** aren't known: QuestieDB only has rates for quest items.
- Recipes What's Training has no source for show "Nobody has recorded where this recipe comes from yet."
- Rank-ups (Journeyman, Expert...) may have trainer requirements the data doesn't list: the detail says to check.

## Tests

```sh
tests/run.sh        # offline: 69 checks with real QuestieDB rows (tests/make_fixture.py) and a stand-in WoW API
```

Sandbox use case `MissingRecipes/alchemy-guide` (in `addon-sandbox/profile/usecases/`): opens the window, searches,
reads a vendor recipe, visits the vendor (stock recorded, alert printed), checks a drop recipe, ignores one.

## Status

v0.3.2, 2026-12-21: no more errors at vendors inside instances (a repair bot in a raid). The game hides the vendor's ID from addons there, so the addon skips it. Tested offline (`tests/run.lua`).

v0.3.0, 2026-12-02: recipes missing from a vendor you visited are marked "not on sale" in the detail (and in chat at the vendor).

v0.2.0, 2026-12-02: vendor recipes say where to buy them in the list (town and zone), and search finds recipes by town.

v0.1.0, 2026-11-29. Passes the offline tests and the sandbox use case. **Not tested in game yet.** Check these first:

1. `/mr debug`: every line should say ok (if `C_SkillInfo.GetSkillLineInfoByID` is missing, professions come from
   the skill list instead).
2. Do the tabs show your professions with the right skill, and are recipes you know left out?
3. Click a coordinate: does a map pin (or TomTom arrow) appear?
4. Open a recipe vendor: is the chat line right, and does the detail show the stock?
5. Hover a recipe item on the Auction House: is the "Missing recipe" line there?
