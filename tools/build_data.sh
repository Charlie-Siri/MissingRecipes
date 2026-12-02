#!/usr/bin/env bash
# Rebuilds Data/Recipes.lua, Data/Npcs.lua and Data/Zones.lua from the installed What's Training and QuestieDB,
# then Data/Subzones.lua from the game's map tables (downloaded from wago.tools into build/db2 the first time).
# Needs luajit (or lua5.1) and python3 with cbor2. Run again after either addon updates.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADDONS="${ADDONS:-$HOME/Faugus/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns}"
LUA="$(command -v luajit || command -v lua5.1 || command -v lua)"

mkdir -p "$ROOT/build"
"$LUA" "$ROOT/tools/dump_whatstraining.lua" "$ADDONS/WhatsTraining" > "$ROOT/build/wt.json"
python3 -I "$ROOT/tools/build_data.py" "$ROOT/build/wt.json" "$ADDONS/QuestieDB" "$ROOT/Data"
python3 -I "$ROOT/tools/build_subzones.py"   # needs Data/Npcs.lua and Data/Zones.lua (above)
