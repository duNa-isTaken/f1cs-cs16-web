#!/usr/bin/env python3
# Mod pack content packer.
#  - mods-assets/cstrike -> dist/extra/content.zip  (content every client needs: MetaUI HUD, characters, arms, knives,
#    weapon models/sounds...), extracted by the browser on top of the game files.
#  - map specific files (bsp, wad, sky, the map's models/sounds/sprites, overview, MetaUI radar) are NOT put into
#    content.zip; the browser downloads them one by one when it joins that map (Caddy serves /lazy/cstrike/<path>).
#  - dist/extra/lazy.json: {"v":..., "files":{path:[size,mtime]}, "maps":{map:[path,...]}}
# Usage: python3 tools/build_content.py [--dry]   (env F1CS_ASSETS / F1CS_OUT override the folders)
import os, sys, re, json, struct, zipfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.environ.get("F1CS_ASSETS") or os.path.join(ROOT, "mods-assets", "cstrike")
OUTDIR = os.environ.get("F1CS_OUT") or os.path.join(ROOT, "dist", "extra")
OUT_ZIP = os.path.join(OUTDIR, "content.zip")
OUT_JSON = os.path.join(OUTDIR, "lazy.json")
GAMEZIP = os.path.join(ROOT, "gamedata-web", "gamefiles.zip")
DRY = "--dry" in sys.argv

def all_files():
    out = {}
    for d, _, fs in os.walk(SRC):
        for f in fs:
            full = os.path.join(d, f)
            rel = os.path.relpath(full, SRC).replace(os.sep, "/")
            out[rel.lower()] = rel
    return out

def bsp_entities(data):
    ver = struct.unpack_from("<i", data, 0)[0]
    if ver not in (29, 30): return []
    off, ln = struct.unpack_from("<ii", data, 4)
    txt = data[off:off + ln].decode("latin1", "ignore")
    return [dict(re.findall(r'"([^"]*)"\s+"([^"]*)"', b)) for b in re.findall(r"\{([^}]*)\}", txt)]

def main():
    files = all_files()
    lower = set(files)
    base_maps = set()
    with zipfile.ZipFile(GAMEZIP) as z:
        for n in z.namelist():
            m = re.match(r"cstrike/maps/([^/]+)\.bsp$", n, re.I)
            if m: base_maps.add(m.group(1).lower())
    maps = {}
    def add(lst, path):
        p = path.replace("\\", "/").lstrip("/").lower()
        if p in lower and files[p] not in lst: lst.append(files[p])

    for low, rel in sorted(files.items()):
        m = re.match(r"maps/([^/]+)\.bsp$", low)
        if not m: continue
        name = m.group(1)
        lst = [rel]
        ents = bsp_entities(open(os.path.join(SRC, rel), "rb").read())
        ws = ents[0] if ents else {}
        for w in ws.get("wad", "").split(";"):
            w = os.path.basename(w.replace("\\", "/").strip())
            if w: add(lst, w)
        sky = ws.get("skyname", "")
        if sky:
            for sfx in ("up", "dn", "lf", "rt", "ft", "bk"):
                for ext in ("tga", "bmp"): add(lst, "gfx/env/%s%s.%s" % (sky, sfx, ext))
        for e in ents:
            for k, v in e.items():
                v = v.strip().replace("\\", "/")
                lv = v.lower()
                if lv.endswith((".mdl", ".spr")):
                    add(lst, v)
                    if lv.endswith(".mdl"): add(lst, v[:-4] + "T.mdl"); add(lst, v[:-4] + "t.mdl")
                elif lv.endswith(".wav"):
                    add(lst, "sound/" + v); add(lst, v)

        stem = re.sub(r"(_beta\d*|_fnl\d*|\d+)$", "", name)
        for low2, rel2 in files.items():
            parts = low2.split("/")
            if len(parts) >= 3 and parts[0] in ("models", "sound", "sprites") and parts[1] in (name, stem):
                add(lst, rel2)
        add(lst, "overviews/%s.bmp" % name); add(lst, "overviews/%s.txt" % name)
        maps[name] = lst

    for low, rel in files.items():
        m = re.match(r"gfx/metaui/radar/([^/]+)\.(tga|txt)$", low)
        if m:
            maps.setdefault(m.group(1), [])
            if rel not in maps[m.group(1)]: maps[m.group(1)].append(rel)
    lazy = set(p for lst in maps.values() for p in lst)
    keep = sorted(rel for low, rel in files.items() if rel not in lazy)
    meta = {}
    for rel in lazy:
        st = os.stat(os.path.join(SRC, rel))
        meta[rel] = [st.st_size, int(st.st_mtime)]
    doc = {"v": int(time.time()), "files": meta, "maps": {k: sorted(v) for k, v in sorted(maps.items())}}
    lz = sum(m[0] for m in meta.values())
    kp = sum(os.path.getsize(os.path.join(SRC, r)) for r in keep)
    print("content.zip: %d files %.1f MB raw | map specific (lazy): %d files %.1f MB raw" % (len(keep), kp / 1e6, len(lazy), lz / 1e6))
    for k, v in sorted(maps.items()):
        if any(x.lower().endswith(".bsp") for x in v):
            print("  %-24s %3d files %6.1f MB" % (k, len(v), sum(meta[x][0] for x in v) / 1e6))
    if DRY: return
    tmp = OUT_ZIP + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for rel in keep:
            z.write(os.path.join(SRC, rel), "cstrike/" + rel)
    os.replace(tmp, OUT_ZIP)

    with open(OUT_JSON, "w") as f: json.dump(doc, f, separators=(",", ":"))
    print("written:", OUT_ZIP, os.path.getsize(OUT_ZIP) // 1048576, "MB;", OUT_JSON)

main()
