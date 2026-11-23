# Mod pack

The mod pack turns the plain setup into the full F1CS server: MetaUI HUD, CSO characters with their own arms,
custom knives, weapon inspect, bots, CS:GO ranks, extra game modes and a mode/map vote. It is optional and is
added on top of the plain setup ([setup.md](setup.md)); finish that first.

Nothing third-party is stored in this repository. Plugins written for F1CS are in `server/mods/plugins/`; other
plugins are downloaded by a script; models, sounds and maps are downloaded by you from their authors.

## 1. Plugins

```sh
server/mods/fetch-thirdparty.sh      # Rank System, GunGame, CSDM spawn files, YaPB -> build/thirdparty/
server/build-plugins.sh mods         # core + mod plugins -> build/plugins/
```

| plugin | what it does |
|---|---|
| `f1cs_modes` | Game mode (`f1cs_mode`): 0 normal, 1 deathmatch (weapon menu with `B`), 2 GunGame, 3 surf (automatic on `surf_` maps: buy anywhere, airaccelerate 100), 4 deathrun (automatic on `deathrun_`/`dr_` maps), 5 CSDM (random weapons, random spawns). In 1/3/5 the round never ends: deaths are handled by the plugin and the player respawns at once with 2 s spawn protection. Broken glass comes back after 20 s. |
| `f1cs_mapvote` | Two-stage vote in the web overlay (mode, then a map from that mode's pool), every `f1cs_vote_every` minutes or started by an admin. |
| `f1cs_dmg` | Damage report on death, round result, MVP of the winning team, MetaUI hit markers / damage numbers / killcam card / MVP screen. |
| `f1cs_assist` | "Assist" announcement for players who dealt ≥ 40 damage to a victim. |
| `f1cs_hitsound` | Hit / headshot / kill sounds, only for the shooter. |
| `f1cs_rank` + CS-Rank window | Per-account kills, deaths, headshots, hits, damage (only PvP between verified players). |
| OciXCrom's Rank System + `f1cs_rankbridge` | XP and 18 CS:GO ranks (Silver I … Global Elite), badge in the MetaUI scoreboard, `/xp` in chat. Bot kills give no XP. |
| GunGame (Avalanche) | Weapon ladder, knife steals a level, winner restarts on the same map. Turned on by `f1cs_modes` in mode 2. |
| `f1cs_bots` + YaPB | Bots only when an admin adds them (admin panel): add/remove per team, fill empty slots, difficulty per team, a fixed random costume per bot. **Disabled by default, see Known issues.** |
| `f1cs_skin`, `f1cs_skinsound` | Character chosen in the web inventory (own team only), female voice set for female characters. |
| `f1cs_viewmodel`, `f1cs_inspect` | CT sleeves, custom knives from the inventory, weapon inspect on `F`. |
| `f1cs_deathrun`, `f1cs_parachute` | Deathrun rules (one trapper, knives, teammates pass through each other); parachute on `E`. |
| `f1cs_netmon` | Logs abnormal ping / loss / server frame gaps. |

GunGame and Rank System are patched by the script (`server/mods/thirdparty/*.patch`): no XP for bot kills,
GunGame cheat commands (`amx_gungame_win/level/score`) need rcon flag, winner sound instead of mp3 music, map
setup and votes left to F1CS. CSDM spawn files come from the CSDM 2.1.2 repository; maps without a spawn file
use both teams' spawn points.

## 2. Content (models, sounds, maps)

Everything the clients need goes into `mods-assets/cstrike/` (same layout as `cstrike/`). Start with the F1CS
config files:

```sh
mkdir -p mods-assets && cp -r server/mods/assets/cstrike mods-assets/
```

| content | source | where it goes |
|---|---|---|
| MetaUI HUD pictures | [[MetaHook] MetaUI by asdian](https://gamebanana.com/mods/669466) | `gfx/metaui/hud/{character_bg,dollar_bg,num_white,weapon_bg}.tga`, `ribbon/alarm_*.tga` (kill, 2kill, 3kill, 4kill, firstblood, headshot, knife, grenade, assist, bg), `radaricon/*.tga`, `weapons/<weapon>.tga` |
| CSO characters, arms, female announcer | CSO Characters Xtended (CCX) by asdian, [AlliedModders thread](https://forums.alliedmods.net/showthread.php?t=349555) (download link in the first post; RAR5, extract with `unrar`) | player models `models/player/<id>/<id>.mdl` (only the `.mdl`, the `.seq` files are not used); arms: see step 3; announcer: CCX `sound/vox/*.wav` → `sound/metaui/announce/` as `firstblood` (firstkill), `streak2` (doublekill), `streak3` (triplekill), `streak4` (multikill), `streak5` (megakill), `streak6` (monsterkill), `streak7` (rampage), `streak8`-`streak10` (godlike), `headshot`, `humiliation`, `grenade`, `assist` |
| Portraits (HUD, scoreboard, team window) | made from the CCX class pictures with `tools/models/ccx_chars.py` (`gfx/vgui/<id>.tga`) | `gfx/metaui/portrait/<model>.tga`, inventory pictures → `web/weapons/skin_<id>.png` |
| Radar | `tools/radar.py` renders it from each map | `gfx/metaui/radar/<map>.tga` + `.txt` |
| Weapons with CS:GO animations + CT sleeves | [CS 1.6 Weapons \| CS:GO Animations](https://gamebanana.com/mods/227227) | `models/v_*.mdl`, CT versions in `models/ctsleeve/v_*.mdl` |
| World models | [Better World Models](https://gamebanana.com/mods/432863) | `models/p_*.mdl`, `models/w_*.mdl` |
| Custom knives | GameBanana (search the names): Butterfly Knife, Karambit (Case Hardened, Doppler, Damascus Steel, Lynx), Wolverine Claws, Minecraft Diamond Sword, Alien Bong, Flutterby, Oni Katana, Mind's Eye, Yoru Butterfly Comb | `models/f1cs_knife/<id>_ct.mdl` and `<id>_t.mdl`, picture `web/weapons/knife_<id>.jpg` (ids: see `KNIVES` in `web/index.html`) |
| Classic custom characters | GameBanana player models (search the names in `T_SKINS` / `CT_SKINS` of `web/index.html`) | `models/player/<id>/<id>.mdl`, picture `web/weapons/skin_<id>.png` |
| Maps | [de_dust2_2020](https://gamebanana.com/mods/83688), [fy_dust2](https://gamebanana.com/mods/86103); surf_ski_2, surf_green_delux2, surf_combat, deathrun_isle_beta1, deathrun_inferno, deathrun_jigsaw2, glassfloor2019_fnl3, ar_aztec, ar_texas, ar_pokemon, fy_snow, fy_pool_day, awp_india (GameBanana) | `maps/`, plus their `.wad` (root), models, sounds and sprites |
| GunGame sounds | downloaded by `fetch-thirdparty.sh` | mounted automatically |

The map pools of the vote are in `f1cs_mapvote.sma` (`MAPS_*`), the admin panel lists in `web/index.html`
(`AM_MAPS`, `AM_SURF`, `AM_DR`, `AM_TDM`, or `maps` in `web/config.mods.js`). Remove maps you do not install.

## 3. CSO arms (optional but recommended)

```sh
tools/models/build_arms.sh <CCX>/models/ccx <weapon pack>/models mods-assets/cstrike [mods-assets/cstrike/models/f1cs_knife]
```

* keeps 16 female and 10 male hands (the F1CS characters; change `FEMALE_HANDS` / `MALE_HANDS`, then update
  `gfx/metaui/ccx_hands.txt`),
* retargets the CS:GO inspect animations of the weapon pack onto the CSO arms,
* stores each hand texture once in `gfx/metaui/ccxtex/` (shared by all weapons: ~70 MB instead of ~245 MB),
* transplants the CSO arms into the custom knives (keeping the knife animations).

`tools/models/mdlview.py` renders a frame to PNG to check a result.

## 4. Pack and start

```sh
cp -r mods-assets/cstrike/* gamedata/cstrike/      # the server needs maps / precached models too
python3 tools/build_content.py                      # -> dist/extra/content.zip + lazy.json
cd deploy && docker compose -f docker-compose.yml -f docker-compose.mods.yml up -d
```

`content.zip` holds what every client needs; map-specific files (`.bsp`, `.wad`, sky, map models/sounds, radar)
stay out of it and are downloaded by the browser when it joins that map. Rebuild it after adding content; the
clients download it again once.

`web/config.mods.js` is mounted as `/config.js` and turns on the mod parts of the web shell (inventory, CS-Rank,
MetaUI settings, mode / bot / vote sections of the admin panel).

## Known issues

* **Bots (YaPB) are disabled by default.** On the CSJS dedicated server used here (its `cs_server.so` is built
  from ReGameDLL in CSJS) YaPB 4.4.957 crashes the server as soon as a bot joins (tested 2026-11-23). The
  production F1CS server runs Valve's `cs.so` with an older engine build, where YaPB works. To try anyway,
  uncomment the YaPB line in `deploy/server/metamod-plugins-mods.ini`. Without YaPB the admin panel shows
  "bots are disabled" and everything else works.
* The MetaUI HUD only appears with its pictures in `gfx/metaui/` (step 2); without them the classic HUD is used.

## Notes

* The production F1CS server runs these plugins on AMX Mod X 1.8.2; this setup uses the AMX Mod X 1.9 that
  CSJS builds. All plugins compile and load on both (verified 2026-11-23: accounts, web admin, CSDM random
  weapons/spawns on the 1.9 setup).
* `f1cs_debug 1` enables test helpers in `f1cs_modes` (admins only).
