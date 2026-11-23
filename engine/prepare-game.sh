#!/usr/bin/env bash
# Prepares YOUR game files for the server and the browser (run after engine/build.sh):
#   gamedata/                    loose valve/ + cstrike/ files for the dedicated server (mounted read-only at /data)
#   gamedata-web/gamefiles.zip   the same files as one zip for the browser (cached in IndexedDB, mounted as pk3)
#   web/weapons/*.png, web/*.png team / buy menu pictures and icons converted from cstrike/gfx/vgui
# Usage: engine/prepare-game.sh "/path/to/Steam/steamapps/common/Half-Life" [start map, default de_dust2]
set -euo pipefail
STEAM="${1:?path to the Half-Life directory with valve/ and cstrike/}"
MAP="${2:-de_dust2}"
cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"
SRC="$PWD/csjs-core"
[ -f "$SRC/scripts/prepare-assets.py" ] || { echo "run engine/build.sh first"; exit 1; }

python3 "$SRC/scripts/prepare-assets.py" "$STEAM" "$MAP"
rm -rf "$ROOT/gamedata" && cp -r "$SRC/website/public/game-data" "$ROOT/gamedata"
mkdir -p "$ROOT/gamedata-web" && cp "$SRC/website/public/valve.zip" "$ROOT/gamedata-web/gamefiles.zip"

# pictures for the web shell (Pillow in a throwaway container, so nothing is installed on the host)
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$ROOT":/r python:3.12-slim sh -c \
  "pip install -q --user pillow >/dev/null 2>&1 && python /r/tools/make_web_images.py /r/gamedata /r/web/weapons"
echo "done: gamedata/, gamedata-web/gamefiles.zip, web/weapons/"
