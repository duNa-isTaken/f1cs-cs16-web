# F1CS — Counter-Strike 1.6 in the browser, with a Windows XP desktop

F1CS is a self-hosted Counter-Strike 1.6 server that people play **in their web browser**. Players open a
Windows XP style desktop, log in with an account, double-click *Counter-Strike 1.6* and are in the game — no
installation. It is built on [CSJS](https://github.com/lklacar/csjs-core) by LK (Xash3D FWGS compiled to
WebAssembly, dedicated server with a native WebSocket listener).

The repository has two setups:

| | **Plain** (`docs/setup.md`) | **Mod pack** (`docs/mods.md`) |
|---|---|---|
| Web desktop (XP style), accounts, settings, crosshair studio | ✓ | ✓ |
| Account-locked in-game names, web admin panel (kick / account ban / map / announcements) | ✓ | ✓ |
| Classic CS 1.6 HUD | ✓ | – |
| MetaUI HUD (CSO style HUD, scoreboard with rank badges, hit markers, damage numbers, killcam, round MVP, voice announcer) | – | ✓ |
| CSO characters with their own first-person arms, custom knives, weapon inspect (F) | – | ✓ |
| Game modes: Deathmatch, GunGame, CSDM (random weapons/spawns), Surf, Deathrun; mode + map vote | – | ✓ |
| CS:GO ranks (XP), CS-Rank stats window; bots (YaPB) from the admin panel – bots are off by default, see docs/mods.md | – | ✓ |

No game files, models, sounds or maps are included. You need your own copy of Half-Life / Counter-Strike 1.6
(Steam). The mod pack lists where every third-party asset comes from; you download them yourself.

## How it fits together

```
browser ── http://host:8080 ──► Caddy ──┬─ /            web/ (XP shell: index.html, config.js) + game files zip
                                         ├─ /f1cs/       CSJS client bundle + WebAssembly runtime (engine/build.sh)
                                         ├─ /api/*   ──► auth   (accounts, settings, admin, game state JSON)
                                         └─ /ws      ──► server (Xash3D dedicated + Metamod-P + AMX Mod X 1.9)
                                                              └─ F1CS AMXX plugins  ── data/*.json ──► auth
```

* `engine/` — clones CSJS at a pinned commit, applies `engine/patches/` (MetaUI HUD in the cs16 client, host
  hooks) and builds the browser runtime, the web bundle and the dedicated server image.
* `web/` — the XP desktop (`index.html`), the loader that starts the game, `config.js` (plain or mod pack).
* `auth/` — account service (Python stdlib + SQLite).
* `server/` — AMX Mod X plugins: `core/` (both setups) and `mods/` (mod pack), build and download scripts.
* `deploy/` — Docker Compose files, Caddy config, server configs.
* `tools/` — web pictures from your game files, mod content packer, CSO arm/knife model tools.

## Quick start (plain setup)

Requirements: Linux host with Docker (linux/amd64), git, Python 3, about 6 GB free disk, your Steam
Half-Life directory (with `valve/` and `cstrike/`).

```sh
git clone https://github.com/duNa-isTaken/f1cs-cs16-web && cd f1cs-cs16-web
engine/build.sh                                   # CSJS + patches: web bundle and server image (takes a while)
engine/prepare-game.sh "/path/to/Steam/steamapps/common/Half-Life"   # your game files -> gamedata/, web zip, pictures
server/build-plugins.sh                           # core AMX Mod X plugins
cp deploy/.env.example deploy/.env                # set ADMIN_USER / ADMIN_INIT_PASS
cd deploy && docker compose up -d
```

Open `http://<host>:8080`, log in as the admin account and change its one-time password. Details, HTTPS and
troubleshooting: [docs/setup.md](docs/setup.md). Mod pack: [docs/mods.md](docs/mods.md). Internals:
[docs/architecture.md](docs/architecture.md).

## Credits and licenses

* **Based on [CSJS](https://github.com/lklacar/csjs-core) by LK.** CSJS integration code is used under its
  self-hosting terms: keep the service free, publish the source you run (this repository), credit CSJS on the
  launcher (the login screen shows it). Xash3D FWGS (GPL-3.0-or-later), CS16Client (GPL-2.0-or-later with
  linking exception), AMX Mod X, Metamod-P and the other upstream components keep their own licenses.
* F1CS code in this repository (plugins, web shell, auth service, tools, patches) is GPL-3.0-or-later
  ([LICENSE](LICENSE)).
* Third-party mods are downloaded from their authors and are not covered by this license: see
  [docs/mods.md](docs/mods.md) for the list (OciXCrom's Rank System, Avalanche's GunGame, CSDM spawn files,
  YaPB, MetaUI by asdian, CSO Characters Xtended by asdian, GameBanana packs).
* Counter-Strike and Half-Life are trademarks of Valve. This project is not affiliated with Valve, Nexon or
  the CSJS authors.
