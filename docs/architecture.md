# Architecture

## Pieces

| piece | where | runs as |
|---|---|---|
| Engine and client | CSJS (Xash3D FWGS + CS16Client) with `engine/patches/` | WebAssembly in the browser (`dist/web/f1cs/runtime`) |
| Loader | `web/loader.js`, bundled with the CSJS client library into `csjs-f1cs.js` | browser |
| XP desktop | `web/index.html` + `web/config.js` | browser |
| Dedicated server | CSJS `server/Dockerfile`: Xash3D dedicated with native WebSocket, Metamod-P, AMX Mod X 1.9 | container `server` |
| Plugins | `server/core/plugins`, `server/mods/plugins` (+ third-party in `build/thirdparty`) | AMX Mod X in `server` |
| Accounts | `auth/authserver.py` (Python stdlib, SQLite) | container `auth` |
| Front door | Caddy (`deploy/Caddyfile`) | container `caddy`, the only published port |

## Start of a game

1. The XP desktop logs in (`POST /api/login`) and keeps the session token in `localStorage`, sending it in
   `Authorization: Bearer <token>` on authenticated `GET` requests (`?token=` is still accepted as a fallback).
2. *Play* loads `/f1cs/csjs-f1cs.js?v=1`. The loader downloads `/gamefiles.zip` once in 64 MB pieces, stores it
   in IndexedDB (`cs16cache`) and mounts it in the engine's memory file system as a pk3 (no extraction; the zip's
   central directory is rewritten so `valve/x` and `cstrike/x` become `x`). With the mod pack it also downloads
   `/extra/content.zip` and extracts it on top.
3. The engine connects to `ws(s)://<host>/ws`; Caddy forwards it to the dedicated server's WebSocket listener.
4. On connect, `f1cs_webmenu` puts the player into a team and `f1cs_auth` echoes `F1CS_RESYNC`; the page requests a
   short-lived (120 s), single-use ticket from `POST /api/gameticket` and answers with `web_auth <ticket>` (plus
   knife / character / deathmatch choices with the mod pack). `f1cs_auth` asks `http://auth:27017/api/gameauth`
   (which consumes the ticket, with legacy session-token fallback during rolling deploys), locks the name, and
   applies admin flags.
5. When the engine asks for a map's resources the loader downloads files listed in `/extra/lazy.json` for that
   map from `/lazy/cstrike/...` (mod pack) and caches them.

## Browser ↔ server channels

* **Console commands from the page** (`window.__engine.Cmd_ExecuteString`): `web_auth`, `web_join`,
  `web_admin ...`, `web_skin`, `web_knife`, `web_dmgun`, `web_vote`, `web_bots ...`, `web_mode ...` – handled by
  the plugins. Every admin action is checked against the player's AMX Mod X flags on the server.
* **Server → client commands** (MetaUI HUD in the patched client): `metaui_hit`, `metaui_killer`, `metaui_mvp`,
  `metaui_ribbon`, `metaui_ptab` (rank / bot table; sent by the server so players cannot fake it).
* **JSON state files** written by the plugins into `addons/amxmodx/data` (Docker volume `amxdata`) and served
  read-only by the auth service: `players.json` (admin panel), `mode.json`, `vote.json` (`/api/state`),
  `rankings.json` (`/api/rank`).

## Security model

* Only Caddy's port is published; the game server and the auth service are reachable inside the compose
  network only. rcon is disabled.
* Accounts: PBKDF2 hashes, one-time passwords after an admin reset, per-(IP, user) and per-IP login rate limits
  (taking the rightmost non-proxy IP in `X-Forwarded-For` from Caddy or `TRUSTED_PROXY_IPS`), registration probe
  and account limits per IP, 30-day sessions, and short-lived single-use game tickets for `web_auth`.
* In game: names are locked to verified accounts (`[?]` prefix until verified, kick on repeated name changes);
  bans are per account; IP/SteamID bans are blocked (all web players share the proxy address); the main admin
  (cvar `f1cs_main_admin`) cannot be targeted by other admins, admins cannot kick/ban/slay each other; custom
  characters are limited to the player's own team.
* The page reacts to engine console lines only when they start with the engine's own text, so chat messages
  cannot fake a disconnect screen or a resync.

## MetaUI client (engine/patches)

`game/cs16-client/cl_dll/hud/metaui.cpp` draws the CSO style HUD from `gfx/metaui/*`: portrait, health/armor,
weapon panel, money, radar from `gfx/metaui/radar/<map>`, kill ribbons and voice announcer, hit markers and
floating damage numbers, killcam card and camera, round MVP screen, scoreboard with portraits and rank badges.
It also swaps first-person models: characters listed in `gfx/metaui/ccx_hands.txt` use `models/ccx/v_<weapon>_
<female|male>.mdl` with their own hand (body index), custom knives use `models/ccx/knife/<id>_<sex>.mdl`; hand
textures are loaded from `gfx/metaui/ccxtex/<md5>.bin` and swapped in while the view model is drawn. A weapon
inspect sequence that a model does not have falls back to a coded inspect motion.
`hud_metaui 0` switches back to the classic HUD (the plain setup does this from `config.js`).
