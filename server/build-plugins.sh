#!/usr/bin/env bash
# Compiles the F1CS AMX Mod X plugins with the compiler inside the csjs-public-server image (AMX Mod X 1.9 for Xash).
#   server/build-plugins.sh          -> core plugins only (plain setup)
#   server/build-plugins.sh mods     -> core + mod pack (run server/mods/fetch-thirdparty.sh first)
# Output: build/plugins/*.amxx
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"
OUT="$ROOT/build/plugins"; WORK="$ROOT/build/plugin-src"
IMAGE="${IMAGE:-csjs-public-server}"
rm -rf "$WORK"; mkdir -p "$OUT" "$WORK/include"
cp core/plugins/*.sma "$WORK/"
if [ "${1:-}" = "mods" ]; then
  T="$ROOT/build/thirdparty"
  [ -d "$T/RankSystem" ] || { echo "run server/mods/fetch-thirdparty.sh first"; exit 1; }
  cp mods/plugins/*.sma "$WORK/"
  cp "$T/RankSystem/addons/amxmodx/scripting/crx_ranksystem.sma" "$T/gungame/scripting/gungame.sma" "$WORK/"
  cp "$T/RankSystem/addons/amxmodx/scripting/include/"*.inc "$WORK/include/"
fi
docker run --rm --platform linux/amd64 --entrypoint sh -u 0 -e HOSTUID="$(id -u):$(id -g)" \
  -v "$WORK":/src -v "$OUT":/out "$IMAGE" -c '
  set -e
  # the packaged compiler has no exec bit: copy it with its library and the includes
  cp -r /csjs/cstrike/addons/amxmodx/scripting /tmp/sc && chmod +x /tmp/sc/amxxpc
  S=/tmp/sc
  cd "$S" && fail=0
  for p in /src/*.sma; do
    f=$(basename "$p")
    ./amxxpc "$p" -i"$S/include" -i/src/include -o"/out/${f%.sma}.amxx" > /tmp/log 2>&1 || fail=1
    grep -E "error|warning" /tmp/log | sed "s/^/  /" || true
    echo "$f: $(tail -1 /tmp/log)"
  done
  chown -R "$HOSTUID" /out
  exit $fail'
ls -1 "$OUT"
