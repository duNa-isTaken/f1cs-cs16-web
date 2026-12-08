#!/usr/bin/env bash
# Downloads the third-party pieces of the mod pack (they are NOT stored in this repository) and applies the
# F1CS changes. Output: build/thirdparty/...
#   - OciXCrom's Rank System (CS:GO style ranks/XP)        github.com/OciXCrom/RankSystem
#   - Avalanche's GunGame 2.13c                            github.com/fysiks1/amxx-gungame_cstrike
#   - CSDM 2.1.2 spawn files (random spawns for CSDM/GG)   github.com/Arkshine/CSDM
#   - YaPB bots 4.4.957 (Linux, gcc build)                 github.com/yapb/yapb
set -euo pipefail
cd "$(dirname "$0")"
HERE="$PWD"
OUT="$(cd ../.. && pwd)/build/thirdparty"
mkdir -p "$OUT"

clone() { # url dir commit
  [ -d "$OUT/$2/.git" ] || git clone --quiet "$1" "$OUT/$2"
  git -C "$OUT/$2" checkout --quiet "$3"
  git -C "$OUT/$2" checkout --quiet -- .
}

echo "== OciXCrom Rank System"
clone https://github.com/OciXCrom/RankSystem.git RankSystem 70f9f37c1073d8b367cc014c65483b83baebec50
R="$OUT/RankSystem/addons/amxmodx"
sed -i 's/\r$//' "$R/scripting/crx_ranksystem.sma" "$R/configs/RankSystem.ini"
patch -s -p1 -d "$OUT/RankSystem" < "$HERE/thirdparty/ranksystem.patch"
python3 - "$R/configs/RankSystem.ini" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
def setv(k, v):
    global s
    s, n = re.subn(r"^%s\s*=.*$" % k, "%s = %s" % (k, v), s, flags=re.M); assert n == 1, k
for k, v in [("CHAT_PREFIX", "&x04[Rank]"), ("SAVE_TYPE", "0"), ("SAVE_INTERVAL", "2"),
             ("XP_COMMANDS", "say /xp, say_team /xp, say /rank, say /level"),
             ("LEVELUP_SOUND", ""), ("LEVELUP_SCREEN_FADE_ENABLED", "0"), ("LEVELDN_SOUND", ""),
             ("LEVELDN_SCREEN_FADE_ENABLED", "0"), ("IGNORE_BOTS", "1"), ("NOTIFY_ON_KILL", "0"),
             ("HUDINFO_ENABLED", "0"), ("XP_NOTIFIER_ENABLED", "0"), ("VAULT_NAME", "F1CSRanks")]:
    setv(k, v)
RANKS = [("Silver I", 0), ("Silver II", 60), ("Silver III", 150), ("Silver IV", 270), ("Silver Elite", 420),
         ("Silver Elite Master", 600), ("Gold Nova I", 820), ("Gold Nova II", 1080), ("Gold Nova III", 1380),
         ("Gold Nova Master", 1720), ("Master Guardian I", 2100), ("Master Guardian II", 2550),
         ("Master Guardian Elite", 3050), ("Distinguished Master Guardian", 3600), ("Legendary Eagle", 4250),
         ("Legendary Eagle Master", 5000), ("Supreme Master First Class", 6000), ("Global Elite", 7500)]
def section(name):
    m = re.search(r"^\[%s\]\s*$" % re.escape(name), s, re.M)
    n = re.search(r"^\[", s[m.end():], re.M)
    return m.start(), (m.end() + n.start()) if n else len(s)
a, b = section("Ranks")
s = s[:a] + "[Ranks]\n# F1CS: CS:GO ranks (the MetaUI scoreboard badge uses the level number 1-18)\n" + \
    "\n".join("%s = %d" % r for r in RANKS) + "\n\n" + s[b:]
a, b = section("XP Rewards")
s = s[:a] + "[XP Rewards]\nkill = 5\nheadshot = 2\nknife = 8\ngrenade = 5\nbomb_planted = 6\nbomb_defused = 8\nteamkill = -10\n\n" + s[b:]
open(p, "w").write(s)
PY

echo "== GunGame"
clone https://github.com/fysiks1/amxx-gungame_cstrike.git gungame 8024d1ef35cddf357ce18b277bde2c6422cab56d
sed -i 's/\r$//' "$OUT/gungame/scripting/gungame.sma" "$OUT/gungame/configs/gungame.cfg"
patch -s -p1 -d "$OUT/gungame" < "$HERE/thirdparty/gungame.patch"
python3 - "$OUT/gungame/configs/gungame.cfg" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
# f1cs_modes turns GunGame on/off (amx_gungame) when the game mode is GunGame; map changes stay with f1cs_mapvote
for k, v in [("gg_enabled", "0"), ("gg_vote_setting", "0"), ("gg_map_setup", '""'), ("gg_join_msg", "0"),
             ("gg_winner_motd", "0"), ("gg_map_iterations", "0"), ("gg_kills_per_lvl", "1"),
             ("gg_dm_spawn_delay", "1.5"), ("gg_dm_sp_time", "2.0"), ("gg_warmup_timer_setting", "0"),
             ("gg_autovote_mode", "0"), ("gg_sound_winner", '"sound/gungame/gg_brass_bell.wav"')]:
    s, n = re.subn(r"^%s .*$" % k, "%s %s // F1CS" % (k, v), s, flags=re.M); assert n == 1, k
open(p, "w").write(s)
PY

echo "== CSDM spawn files"
clone https://github.com/Arkshine/CSDM.git CSDM 3df2741b09c0e039ebd6cf96d66a5f2acd58b70f

echo "== YaPB"
if [ ! -f "$OUT/yapb/bin/yapb.so" ]; then
  mkdir -p "$OUT/yapb-dl" && cd "$OUT/yapb-dl"
  curl -fsSL -o extras.zip https://github.com/yapb/yapb/releases/download/4.4.957/yapb-4.4.957-extras.zip
  curl -fsSL -o linux.tar.xz https://github.com/yapb/yapb/releases/download/4.4.957/yapb-4.4.957-linux.tar.xz
  tar -xJf linux.tar.xz
  python3 -m zipfile -e extras.zip extras
  mkdir -p "$OUT/yapb"
  cp -r addons/yapb/* "$OUT/yapb/"
  # the clang build in the main archive crashes on this engine (stack alignment); use the gcc x86 build from extras
  so=$(find extras -path '*linux*' -name 'yapb*.so' | grep -i gcc | head -1)
  [ -n "$so" ] && cp "$so" "$OUT/yapb/bin/yapb.so"
  cd "$HERE"
fi
cfg="$OUT/yapb/conf/yapb.cfg"
for kv in "yb_quota 0" "yb_autovacate 0" "yb_chat 0" "yb_radio_mode 1" "yb_difficulty 2" "yb_analyze_auto_start 0"; do
  k=${kv%% *}; grep -q "^$k " "$cfg" && sed -i "s/^$k .*/$kv/" "$cfg" || echo "$kv" >> "$cfg"
done

# the server runs as another user (uid 10001): YaPB writes learned data / downloaded graphs here
chmod -R a+rwX "$OUT/yapb"

echo "done -> $OUT"
