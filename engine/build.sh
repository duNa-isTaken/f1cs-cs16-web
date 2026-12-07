#!/usr/bin/env bash
# Builds everything that comes from CSJS (https://github.com/lklacar/csjs-core) with the F1CS patches:
#   1. clones csjs-core at the pinned commit into engine/csjs-core and applies engine/patches/*.patch
#      (MetaUI HUD in the cs16 client, host hooks in the TypeScript client, small engine tweaks)
#   2. browser runtime (WebAssembly engine + client)      -> game/dist/runtime   (Docker)
#   3. web bundle (CSJS client library + web/loader.js)    -> dist/web/f1cs/      (Docker, node:24)
#   4. dedicated server image "csjs-public-server" (Xash3D + Metamod-P + AMX Mod X 1.9 for Xash)
# Requirements: Docker with linux/amd64, git. Game files are NOT needed here (see docs/setup.md).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(cd .. && pwd)"
CSJS_REPO="${CSJS_REPO:-https://github.com/lklacar/csjs-core.git}"
CSJS_COMMIT="${CSJS_COMMIT:-16f4dbca60f07b17d2ca84aebfd89d01877aff49}"
SRC="$PWD/csjs-core"

if [ ! -d "$SRC/.git" ]; then
  git clone "$CSJS_REPO" "$SRC"
fi
git -C "$SRC" fetch --quiet origin || true
if [ -z "$(git -C "$SRC" status --porcelain)" ]; then
  git -C "$SRC" checkout --quiet "$CSJS_COMMIT"
  for p in patches/*.patch; do echo "applying $p"; git -C "$SRC" apply --whitespace=nowarn "$PWD/$p"; done
else
  echo "csjs-core already patched (working tree not clean) - skipping checkout/patch"
fi

mkdir -p "$SRC/f1cs"
cp "$ROOT/web/loader.js" "$SRC/f1cs/loader.js"
cp build.mjs "$SRC/f1cs/build.mjs"
cp patch_bgloop.mjs "$SRC/f1cs/patch_bgloop.mjs"

echo "== browser runtime (wasm)"
docker build --file "$SRC/game/client/Dockerfile" --target runtime-export \
  --output "type=local,dest=$SRC/game/dist/runtime" "$SRC"

echo "== web bundle"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e COREPACK_HOME=/tmp/corepack -e COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
  -v "$SRC":/w -w /w node:24 bash -c '
  set -e
  mkdir -p /tmp/bin && corepack enable --install-directory /tmp/bin && export PATH=/tmp/bin:$PATH
  pnpm install --frozen-lockfile >/tmp/i.log 2>&1 || { tail -20 /tmp/i.log; exit 1; }
  CSJS_RUNTIME_SOURCE_DIR=/w/game/dist/runtime pnpm --dir game/client build
  mkdir -p /tmp/esb && cd /tmp/esb && npm init -y >/dev/null && npm i esbuild@0.25.10 >/dev/null 2>&1 && cd /w
  cp f1cs/build.mjs /tmp/esb/build.mjs
  sed -i "s#from \"esbuild\"#from \"/tmp/esb/node_modules/esbuild/lib/main.js\"#; s#path.resolve(path.dirname(new URL(import.meta.url).pathname), \"..\")#\"/w\"#" /tmp/esb/build.mjs
  node /tmp/esb/build.mjs'
mkdir -p "$ROOT/dist/web"
rm -rf "$ROOT/dist/web/f1cs"
cp -r "$SRC/out/web/f1cs" "$ROOT/dist/web/f1cs"

echo "== dedicated server image"
docker build --platform linux/amd64 -f "$SRC/server/Dockerfile" -t csjs-public-server "$SRC"

echo "done: dist/web/f1cs (web bundle) and docker image csjs-public-server"
