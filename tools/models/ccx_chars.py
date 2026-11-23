# Creates 99x116 portraits (MetaUI HUD/scoreboard) and inventory pictures from CCX class images.
# Usage: python3 ccx_chars.py <CCX extracted dir> <out dir> <crop json: [[id, cx, cy, height_fraction], ...]>
import sys, os, json
from PIL import Image
X, OUT = sys.argv[1], sys.argv[2]
CH = json.load(open(sys.argv[3]))
os.makedirs(OUT + "/portrait", exist_ok=True); os.makedirs(OUT + "/inv", exist_ok=True)
sheet = Image.new("RGB", (7 * 230, 3 * 140), (40, 40, 50))
for i, (cid, cx, cy, hf) in enumerate(CH):
    im = Image.open("%s/gfx/vgui/%s.tga" % (X, cid)).convert("RGB"); W, H = im.size
    im.save("%s/inv/skin_%s.png" % (OUT, cid))
    ch = hf * H; cw = ch * 99 / 116
    x0 = min(max(0, cx * W - cw / 2), W - cw); y0 = min(max(0, cy * H - ch / 2), H - ch)
    p = im.crop((int(x0), int(y0), int(x0 + cw), int(y0 + ch))).resize((99, 116), Image.LANCZOS)
    p.save("%s/portrait/%s.tga" % (OUT, cid))
    sheet.paste(im.resize((120, 92)), ((i % 7) * 230 + 4, (i // 7) * 140 + 4))
    sheet.paste(p, ((i % 7) * 230 + 128, (i // 7) * 140 + 4))
sheet.save(OUT + "/_sheet.png"); print("ok", len(CH))
