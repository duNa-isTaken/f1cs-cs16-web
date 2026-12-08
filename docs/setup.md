# Plain setup: XP desktop + accounts + Counter-Strike 1.6

This is the base install: the Windows XP style web desktop, accounts, and a normal Counter-Strike 1.6 server with
the classic HUD. Only infrastructure plugins are loaded (account check, web team join, web admin panel). The mod
pack ([mods.md](mods.md)) is added on top of this setup.

## Requirements

* Linux host (x86-64) with Docker (Compose v2), git, and Python 3 (used by `engine/prepare-game.sh`). The build uses Docker for everything else.
* About 6 GB of free disk space for the build; ~1 GB for game data.
* Your own Half-Life installation from Steam with `valve/` and `cstrike/`
  (Windows: `C:\Program Files (x86)\Steam\steamapps\common\Half-Life`; copy that folder to the server).
* Players need a desktop browser with WebGL (Chrome, Edge, Firefox).

## 1. Build the engine, the web bundle and the server image

```sh
engine/build.sh
```

This clones [CSJS](https://github.com/lklacar/csjs-core) at the pinned commit into `engine/csjs-core`, applies
`engine/patches/*.patch` in order (0001 = MetaUI HUD and client hooks, 0002 = netcode/latency fixes) and builds:

* `dist/web/f1cs/` – `csjs-f1cs.js` (CSJS client + `web/loader.js`) and `runtime/` (WebAssembly engine + client)
* Docker image `csjs-public-server` – Xash3D dedicated server with the native WebSocket listener, Metamod-P and
  AMX Mod X 1.9 for Xash (built from CSJS `server/Dockerfile`)

Re-running is safe; a patched `csjs-core` is not patched twice. To start over: `rm -rf engine/csjs-core`.

## 2. Prepare your game files

```sh
engine/prepare-game.sh "/path/to/Half-Life" de_dust2
```

It runs the CSJS asset script on your files and writes `gamedata/` (server), `gamedata-web/gamefiles.zip`
(browser) and the team / buy menu pictures in `web/weapons/` (converted from `cstrike/gfx/vgui`).
None of these files belong in git (`.gitignore` covers them).

## 3. Build the plugins

```sh
server/build-plugins.sh
```

Compiles `server/core/plugins/*.sma` with the AMX Mod X compiler of the server image into `build/plugins/`.

| plugin | what it does |
|---|---|
| `f1cs_auth` | The browser sends its session token (`web_auth`); the plugin checks it with the auth service. The in-game name is locked to the account name, admin flags come from the account, unverified players get a `[?]` name prefix and are kicked after 40 s, account bans are enforced. |
| `f1cs_webmenu` | Joins players to a team automatically and hides the native team menus (the XP shell has its own team / character window, `M`). |
| `f1cs_admin` | Backend of the web admin panel (`P` in game): kick, account ban (30 min), slay, slap, freeze, money, god, swap, glow, map change, announcements, server toggles. The main admin cannot be targeted by other admins; admins cannot kick/ban each other. IP / SteamID bans (`amx_ban`, `amx_banip`, ...) are blocked because every web player reaches the server through the same proxy address. |
| `f1cs_netfix` | Keeps `cl_dlmax` at 32000 so the server never sends split packets. |

## 4. Configure and start

```sh
cp deploy/.env.example deploy/.env
```

* `ADMIN_USER` – main admin account, created on the first start of the auth service. Put the same name into
  `deploy/server/f1cs.cfg` (`f1cs_main_admin "..."`).
* `ADMIN_INIT_PASS` – its one-time password. Leave empty to get a random one in `docker compose logs auth`.
  The first login asks for a new password.
* `HTTP_PORT`, `SERVER_NAME`, `MAXPLAYERS`, `START_MAP`.

```sh
cd deploy
docker compose up -d
docker compose logs -f server     # "Native WebSocket listener" and the AMXX plugin list should appear
```

Open `http://<host>:8080`, register or log in, double-click **Counter-Strike 1.6**. The first start downloads
the game zip (a few hundred MB) once; later starts use the browser cache (*My Computer* shows the cache state).

## Accounts and admins

* Anyone can register (max 5 accounts per IP per hour). Usernames: 2-24 characters `A-Z a-z 0-9 _ . -`.
* *Admin Panel* (start menu, admins only): reset a password (one-time password), delete accounts, make or remove
  admins. Only the main admin can grant or remove admin rights or modify other admin accounts; demoting an admin
  revokes their web sessions immediately, while in-game AMX Mod X flags remain cached until they disconnect (the
  main admin can kick them in game).
* In game, admin accounts get AMX Mod X flags: the main admin all flags, other admins `cdefjmu`
  (kick, ban, slay, map, vote, level A, menu). `rcon` is disabled (`server.cfg` has no `rcon_password`).
* Account data is in the Docker volume `authdb` (`auth.db`, SQLite, alongside `admin_actions.log`). Plugin state
  (players, bans, stats) is in the volume `amxdata`.
* Auth service unit tests (Python stdlib only): `python3 -m unittest auth/test_authserver.py -v`.

## HTTPS (optional)

Browsers only keep the ESC key inside the game in fullscreen on HTTPS pages. You have two options:

* **Put a TLS reverse proxy in front of Caddy**: add `servers { trusted_proxies static <proxy-ip> }` in
  `deploy/Caddyfile` (and optionally set `TRUSTED_PROXY_IPS` on `auth`) so per-IP rate limits see real client IPs
  instead of the outer proxy's address.
* **Terminate TLS in Caddy directly**: remove the `auto_https off` block at the top of `deploy/Caddyfile`, replace
  `:8080` with your domain (or add a site block with `tls internal` for a LAN address), and publish ports `80:80`
  and `443:443` in `deploy/docker-compose.yml` instead of only `${HTTP_PORT:-8080}:8080`.

The WebSocket uses the page's scheme (`wss://` on HTTPS) automatically.

## Troubleshooting

* **Stuck at "Loading game engine..."** – check that `http://<host>:8080/f1cs/csjs-f1cs.js` and
  `/gamefiles.zip` load. Caddy serves bind-mounted folders: after replacing a whole mounted folder, restart caddy.
* **Kicked after 40 s with "Session could not be verified"** – the server cannot reach `http://auth:27017`
  (both must be in the same compose project) or the account still has a one-time password.
* **"Unknown command f1cs_main_admin"** – put plugin cvars into `f1cs.cfg`, not `server.cfg` (server.cfg runs
  before the plugins are loaded).
* **Everyone was banned** – IP bans hit all web players at once; they are blocked by `f1cs_admin`. Remove
  addresses from `listip.cfg` / `banned.cfg` in the server container if you added one by hand.
