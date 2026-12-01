#!/usr/bin/env bash
# Offline tests. Makes the QuestieDB fixture if needed, then runs tests/run.lua. Pass -v to see each check.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADDONS="${ADDONS:-$HOME/Faugus/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns}"
LUA="$(command -v luajit || command -v lua5.1 || command -v lua)"

[ -f "$ROOT/build/wt.json" ] || "$ROOT/tools/build_data.sh"
[ -f "$ROOT/build/fixture_questiedb.lua" ] || python3 -I "$ROOT/tests/make_fixture.py" "$ADDONS/QuestieDB"
"$LUA" "$ROOT/tests/run.lua" "$ROOT" "$@"
