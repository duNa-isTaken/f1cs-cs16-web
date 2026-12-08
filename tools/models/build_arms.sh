#!/usr/bin/env bash
# Builds the CSO arm models for the MetaUI client from the CCX pack:
#   <out>/models/ccx/v_<weapon>_<female|male>.mdl   reduced CCX arms + CS:GO inspect animations retargeted from the weapon pack
#   <out>/models/ccx/knife/<knife>_<sex>.mdl        custom knives with CCX arms transplanted (optional)
#   <out>/gfx/metaui/ccxtex/<md5>.bin              shared hand textures (swapped in by the client at draw time)
# Hand order must match gfx/metaui/ccx_hands.txt ("<player model> <hand index> [m]").
#
# Usage: tools/models/build_arms.sh <CCX models/ccx dir> <weapon pack models dir with v_*.mdl> <out cstrike dir> [knives dir]
# Env FEMALE_HANDS / MALE_HANDS override the kept hands (CCX submodel name prefixes, "default" or "#<index>").
set -euo pipefail
shopt -s nullglob
CCX="$1"; PACK="$2"; OUT="$3"; KNIVES="${4:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
# defaults = the characters used on F1CS (see docs/mods.md)
FEMALE_HANDS="${FEMALE_HANDS:-buffclass23s4ct buffclass24s2tr buffclass23s2tr buffclass23s3tr buffclassyuri buffclass25s4tr buffclass19s1ct buffclass25s3tr buffclass23s2ct buffclass24s2ct buffclass25s4ct buffclass24s4tr buffclasslycan buffclass20s4tr buffclasspirategirl buffclass24s1ct}"
MALE_HANDS="${MALE_HANDS:-default #1 #5 #4 #13 #12 #6 #10 #16 #8}"
export CCX_BANK="$OUT/gfx/metaui/ccxtex"
T=$(mktemp -d)
mkdir -p "$OUT/models/ccx/knife" "$CCX_BANK"
for f in "$CCX"/v_*_female.mdl; do
  w=$(basename "$f" _female.mdl); w=${w#v_}
  for sex in female male; do
    [ -f "$CCX/v_${w}_$sex.mdl" ] || continue
    if [ "$sex" = female ]; then read -ra H <<< "$FEMALE_HANDS"; else read -ra H <<< "$MALE_HANDS"; fi
    python3 "$HERE/ccx_reduce.py" "$CCX/v_${w}_$sex.mdl" "$T/v_${w}_$sex.mdl" "${H[@]}" > /dev/null
    if [ -f "$PACK/v_$w.mdl" ] && python3 "$HERE/retarget.py" "$T/v_${w}_$sex.mdl" "$PACK/v_$w.mdl" "$OUT/models/ccx/v_${w}_$sex.mdl" auto > "$T/log" 2>&1; then
      echo "$w $sex: $(grep -c retargeted "$T/log") inspect sequence(s)"
    else
      cp "$T/v_${w}_$sex.mdl" "$OUT/models/ccx/"; echo "$w $sex: no inspect"
    fi
  done
done
if [ -n "$KNIVES" ]; then
  # one model per knife id (<id>_ct.mdl); wolverine is skipped (its claws are part of the hand)
  for k in "$KNIVES"/*_ct.mdl; do
    id=$(basename "$k" _ct.mdl); [ "$id" = wolverine ] && continue
    for sex in female male; do
      python3 "$HERE/ccx_knife.py" "$k" "$OUT/models/ccx/v_knife_$sex.mdl" "$OUT/models/ccx/knife/${id}_$sex.mdl" || echo "knife $id $sex: skipped"
    done
  done
fi
rm -rf "$T"
du -sh "$OUT/models/ccx" "$CCX_BANK"
