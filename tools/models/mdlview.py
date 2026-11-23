# Renders a studio model frame as filled triangles to PNG (quick visual check). Needs Pillow.
# Usage: python3 mdlview.py <mdl> <out.png> <body> <sequence:frame> [...]
import sys, os, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from studioanim import Model, mv, vadd
from PIL import Image, ImageDraw

def parts(M, body):
    b = M.b; nb, bi = struct.unpack_from("<ii", b, 204); out = []
    for i in range(nb):
        bo = bi + 76 * i; name = bytes(b[bo:bo + 64]).split(b"\0")[0].decode("latin1")
        n, base, mi = struct.unpack_from("<iii", b, bo + 64)
        k = (body // max(base, 1)) % max(n, 1)
        mo = mi + 112 * k
        nmesh, meshidx, nv, vinfo, vidx = struct.unpack_from("<5i", b, mo + 72)
        if nmesh == 0: continue
        tris = []
        for m in range(nmesh):
            p = struct.unpack_from("<i", b, meshidx + 20 * m + 4)[0]
            while True:
                c = struct.unpack_from("<h", b, p)[0]; p += 2
                if c == 0: break
                idx = [struct.unpack_from("<h", b, p + 8 * t)[0] for t in range(abs(c))]
                p += abs(c) * 8
                for t in range(2, len(idx)):
                    tris.append((idx[0], idx[t - 1], idx[t]) if c < 0 else (idx[t - 2], idx[t - 1], idx[t]))
        vs = [(b[vinfo + i], struct.unpack_from("<3f", b, vidx + 12 * i)) for i in range(nv)]
        out.append((name, vs, tris))
    return out

M = Model(sys.argv[1]); body = int(sys.argv[3]); frames = sys.argv[4:]
P = parts(M, body)
W0, H0 = 360, 300
img = Image.new("RGB", (W0 * len(frames), H0), (25, 25, 32)); d = ImageDraw.Draw(img)
cols = [(200, 200, 205), (240, 150, 60), (90, 200, 120), (120, 160, 240), (230, 90, 200), (240, 220, 80)]
for fi, fs in enumerate(frames):
    sq, fr = fs.split(":")
    s = int(sq) if sq.isdigit() else [i for i, q in enumerate(M.seqs) if q["label"] == sq][0]
    fr = min(int(fr), M.seqs[s]["numframes"] - 1)
    W = M.world(M.frame_raw(s, fr))
    d.rectangle((fi * W0, 0, (fi + 1) * W0 - 1, H0), fill=(25, 25, 32))
    polys = []
    for pi, (name, vs, tris) in enumerate(P):
        c = (255, 120, 160) if name == "ccxhands" else cols[pi % len(cols)]
        wp = [vadd(mv(W[bn][0], v), W[bn][1]) for bn, v in vs]
        for t in tris:
            ps = [wp[i] for i in t]
            if min(q[0] for q in ps) <= 1: continue

            a = [ps[1][k] - ps[0][k] for k in range(3)]; bb = [ps[2][k] - ps[0][k] for k in range(3)]
            n = [a[1]*bb[2]-a[2]*bb[1], a[2]*bb[0]-a[0]*bb[2], a[0]*bb[1]-a[1]*bb[0]]
            l = (sum(x*x for x in n) ** .5) or 1; sh = 0.35 + 0.65 * abs(n[0] / l)
            xy = [(fi * W0 + W0 / 2 - q[1] / q[0] * W0 * 0.9, H0 / 2 - q[2] / q[0] * W0 * 0.9) for q in ps]
            polys.append((sum(q[0] for q in ps), xy, tuple(int(x * sh) for x in c)))
    polys.sort(key=lambda z: -z[0])
    for _, xy, col in polys: d.polygon(xy, fill=col)
for fi, fs in enumerate(frames): d.text((fi * W0 + 4, 4), fs, fill=(255, 255, 255))
img.save(sys.argv[2]); print("ok")
