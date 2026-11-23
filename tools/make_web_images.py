#!/usr/bin/env python3
"""Create the web shell's team / buy menu pictures from YOUR OWN Counter-Strike files.

The pictures are not shipped in this repository (they are Valve artwork). This script converts
cstrike/gfx/vgui/*.tga from the game data prepared by CSJS (`make assets`) into PNG files under
web/weapons/, which the XP shell shows in the team selection and buy menus.

Usage: python3 tools/make_web_images.py <game-data dir containing cstrike/> <output dir, e.g. web/weapons>
Requires Pillow (pip install pillow).
"""
import sys
from pathlib import Path

from PIL import Image

# web name -> cstrike/gfx/vgui/<name>.tga
MAP = {
    "t1": "terror", "t2": "leet", "t3": "arctic", "t4": "guerilla",
    "ct1": "urban", "ct2": "gsg9", "ct3": "sas", "ct4": "gign",
    "ak47": "ak47", "aug": "aug", "awp": "awp", "deagle": "deserteagle", "defuser": "defuser",
    "elites": "elites", "famas": "famas", "flashbang": "flashbang", "fn57": "fiveseven", "g3sg1": "g3sg1",
    "galil": "galil", "glock": "glock18", "hegren": "hegrenade", "m249": "m249", "m3": "m3", "m4a1": "m4a1",
    "mac10": "mac10", "mp5": "mp5", "nvgs": "nightvision", "p228": "p228", "p90": "p90", "scout": "scout",
    "sg550": "sg550", "sg552": "sg552", "sgren": "smokegrenade", "tmp": "tmp", "ump45": "ump45", "usp": "usp45",
    "vest": "kevlar", "vesthelm": "kevlar_helmet", "xm1014": "xm1014",
}


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src = Path(sys.argv[1]) / "cstrike" / "gfx" / "vgui"
    lower = {p.name.lower(): p for p in src.glob("*")}       # CSJS make assets lowercases file names
    find = lambda n: lower.get(n.lower() + ".tga")
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    done = 0
    for web, tga in MAP.items():
        f = find(tga)
        if not f:
            print("missing:", tga)
            continue
        Image.open(f).convert("RGBA").save(out / f"{web}.png")
        done += 1
    # desktop / favicon icons from the CS logo (written next to weapons/, i.e. into web/)
    logo = find("CS_logo")
    if logo:
        im = Image.open(logo).convert("RGBA")
        im.resize((180, 180)).save(out.parent / "apple-touch-icon.png")
        im.resize((32, 32)).save(out.parent / "favicon-32x32.png")
        done += 2
    print(f"{done} pictures written ({out} and icons in {out.parent})")


if __name__ == "__main__":
    main()
