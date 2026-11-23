# MetaUI radar: renders a top-down picture of a BSP v30 map (textures from the map and its WADs) and an info file.
# Usage: python3 radar.py <out dir> <wad dir1,wad dir2,...> <map.bsp> [...]   (needs numpy and Pillow)
# Output: <map>.tga (RGBA, empty space transparent) and <map>.txt:
#   bounds <minx> <maxx> <miny> <maxy> / size <w> <h> / site A <x> <y> (bomb site centres)
# Put both into mods-assets/cstrike/gfx/metaui/radar/.
import sys, os, struct, re, math
import numpy as np
from PIL import Image, ImageDraw

MAXDIM = 768

def lumps(b):
    ver = struct.unpack_from('<i', b, 0)[0]
    assert ver == 30, 'not a BSP v30 map'
    return [struct.unpack_from('<ii', b, 4 + 8 * i) for i in range(15)]

def read_entities(b, L):
    o, n = L[0]
    txt = b[o:o + n].decode('latin1', 'ignore')
    ents = []
    for blk in re.findall(r'\{([^}]*)\}', txt):
        ents.append(dict(re.findall(r'"([^"]*)"\s+"([^"]*)"', blk)))
    return ents

def parse_miptex(data, off):
    name = data[off:off + 16].split(b'\0')[0].decode('latin1').lower()
    w, h = struct.unpack_from('<II', data, off + 16)
    offs = struct.unpack_from('<4I', data, off + 24)
    if offs[0] == 0:
        return name, w, h, None
    pix = np.frombuffer(data, np.uint8, w * h, off + offs[0]).reshape(h, w)
    pal_off = off + offs[3] + (w // 8) * (h // 8) + 2
    pal = np.frombuffer(data, np.uint8, 768, pal_off).reshape(256, 3)
    return name, w, h, pal[pix]

class WadSet:
    def __init__(self, dirs):
        self.index = {}
        for d in dirs:
            if not os.path.isdir(d): continue
            for root, _, files in os.walk(d):
                for f in files:
                    if f.lower().endswith('.wad'):
                        self.index.setdefault(f.lower(), os.path.join(root, f))
        self.cache = {}
        self.loaded = {}
    def load_wad(self, path):
        if path in self.loaded: return self.loaded[path]
        texs = {}
        try:
            d = open(path, 'rb').read()
            magic, num, diroff = struct.unpack_from('<4sii', d, 0)
            for i in range(num):
                filepos, disksize, size, typ, comp, pad1, pad2 = struct.unpack_from('<iiibbbb', d, diroff + 32 * i)
                nm = d[diroff + 32 * i + 16: diroff + 32 * i + 32].split(b'\0')[0].decode('latin1').lower()
                if typ == 0x43:
                    texs[nm] = filepos
            self.loaded[path] = (d, texs)
        except Exception:
            self.loaded[path] = (b'', {})
        return self.loaded[path]
    def find(self, name, wadnames):
        if name in self.cache: return self.cache[name]
        order = [w for w in wadnames if w in self.index] + [w for w in self.index if w not in wadnames]
        for w in order:
            d, texs = self.load_wad(self.index[w])
            if name in texs:
                t = parse_miptex(d, texs[name])
                if t[3] is not None:
                    self.cache[name] = t[3]; return t[3]
        self.cache[name] = None
        return None

SKIP = ('sky', 'aaatrigger', 'clip', 'null', 'origin', 'bevel', 'hint', 'skip', 'trigger')

def render(bsp_path, out_dir, wads):
    b = open(bsp_path, 'rb').read()
    L = lumps(b)
    ents = read_entities(b, L)
    ws = ents[0] if ents else {}
    wadnames = [os.path.basename(x.replace('\\', '/')).lower() for x in ws.get('wad', '').split(';') if x.strip()]

    planes = np.frombuffer(b, np.float32, L[1][1] // 4, L[1][0]).reshape(-1, 5)
    verts = np.frombuffer(b, np.float32, L[3][1] // 4, L[3][0]).reshape(-1, 3)
    edges = np.frombuffer(b, np.uint16, L[12][1] // 2, L[12][0]).reshape(-1, 2)
    surf = np.frombuffer(b, np.int32, L[13][1] // 4, L[13][0])
    tinfo_raw = b[L[6][0]:L[6][0] + L[6][1]]
    ntex = L[6][1] // 40
    tinfo = [struct.unpack_from('<8fii', tinfo_raw, 40 * i) for i in range(ntex)]

    to, tn = L[2]
    nmip = struct.unpack_from('<i', b, to)[0]
    moffs = struct.unpack_from('<%di' % nmip, b, to + 4)
    textures = []
    for mo in moffs:
        if mo < 0: textures.append(('', 0, 0, None)); continue
        textures.append(parse_miptex(b, to + mo))

    models = [struct.unpack_from('<9f4i3i', b, L[14][0] + 64 * i) for i in range(L[14][1] // 64)]
    face_ranges = [(models[0][14], models[0][15])]
    for e in ents:
        if e.get('classname', '') in ('func_wall', 'func_illusionary', 'func_breakable', 'func_door', 'func_door_rotating') and e.get('model', '').startswith('*'):
            mi = int(e['model'][1:])
            if mi < len(models): face_ranges.append((models[mi][14], models[mi][15]))
    fo = L[7][0]
    faces = []
    for first, num in face_ranges:
        for fi in range(first, first + num):
            pn, side, fe, ne, ti = struct.unpack_from('<HhiHh', b, fo + 20 * fi)[:5]
            n = planes[pn, :3].copy()
            if side: n = -n
            if n[2] < 0.35: continue
            tex = textures[tinfo[ti][8]] if tinfo[ti][8] < len(textures) else ('', 0, 0, None)
            if any(tex[0].startswith(s) for s in SKIP): continue
            idx = []
            for k in range(fe, fe + ne):
                se = surf[k]
                idx.append(edges[se][0] if se >= 0 else edges[-se][1])
            poly = verts[idx]
            faces.append((poly, n, planes[pn, 3] * (-1 if side else 1), ti, tex))
    if not faces:
        print('no surfaces', bsp_path); return
    allv = np.concatenate([f[0] for f in faces])
    minx, miny = allv[:, 0].min() - 64, allv[:, 1].min() - 64
    maxx, maxy = allv[:, 0].max() + 64, allv[:, 1].max() + 64
    zmin, zmax = allv[:, 2].min(), allv[:, 2].max()
    scale = MAXDIM / max(maxx - minx, maxy - miny)
    W = int(math.ceil((maxx - minx) * scale)); H = int(math.ceil((maxy - miny) * scale))
    img = np.zeros((H, W, 4), np.uint8)
    faces.sort(key=lambda f: f[0][:, 2].mean())
    wsets = None
    for poly, n, d, ti, tex in faces:
        px = (poly[:, 0] - minx) * scale
        py = (maxy - poly[:, 1]) * scale
        x0, x1 = int(max(0, math.floor(px.min()))), int(min(W - 1, math.ceil(px.max())))
        y0, y1 = int(max(0, math.floor(py.min()))), int(min(H - 1, math.ceil(py.max())))
        if x1 < x0 or y1 < y0: continue
        m = Image.new('L', (x1 - x0 + 1, y1 - y0 + 1), 0)
        ImageDraw.Draw(m).polygon(list(zip(px - x0, py - y0)), fill=255)
        mask = np.array(m) > 0
        if not mask.any(): continue
        yy, xx = np.nonzero(mask)
        wx = (xx + x0 + 0.5) / scale + minx
        wy = maxy - (yy + y0 + 0.5) / scale
        wz = (d - n[0] * wx - n[1] * wy) / n[2]
        pixels = tex[3]
        if pixels is None and tex[0]:
            pixels = WADS.find(tex[0], wadnames)
        t = tinfo[ti]
        if pixels is not None:
            th, tw = pixels.shape[:2]
            s = (wx * t[0] + wy * t[1] + wz * t[2] + t[3]).astype(np.int64) % tw
            tt = (wx * t[4] + wy * t[5] + wz * t[6] + t[7]).astype(np.int64) % th
            col = pixels[tt, s].astype(np.float32)
        else:
            col = np.full((len(wx), 3), 128, np.float32)
        shade = 0.62 + 0.45 * ((wz - zmin) / max(1.0, zmax - zmin))
        col = np.clip(col * shade[:, None], 0, 255)
        img[yy + y0, xx + x0, :3] = col.astype(np.uint8)
        img[yy + y0, xx + x0, 3] = 255
    name = os.path.splitext(os.path.basename(bsp_path))[0].lower()
    Image.fromarray(img, "RGBA").save(os.path.join(out_dir, name + ".tga"), rle=True)
    lines = ['bounds %.1f %.1f %.1f %.1f' % (minx, maxx, miny, maxy), 'size %d %d' % (W, H)]

    letters = 'AB'; si = 0
    for e in ents:
        if e.get('classname') in ('func_bomb_target', 'info_bomb_target') and si < 2:
            if e.get('model', '').startswith('*'):
                mm = models[int(e['model'][1:])]
                cx, cy = (mm[0] + mm[3]) / 2, (mm[1] + mm[4]) / 2
            elif 'origin' in e:
                cx, cy = map(float, e['origin'].split()[:2])
            else: continue
            lines.append('site %s %.1f %.1f' % (letters[si], cx, cy)); si += 1
    open(os.path.join(out_dir, name + '.txt'), 'w').write('\n'.join(lines) + '\n')
    print('%-24s %dx%d faces=%d sites=%d' % (name, W, H, len(faces), si))

if __name__ == '__main__':
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    WADS = WadSet(sys.argv[2].split(','))
    for p in sys.argv[3:]:
        try: render(p, out, WADS)
        except Exception as ex: print('ERROR', p, ex)
