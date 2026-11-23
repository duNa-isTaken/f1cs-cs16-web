# Transplants CCX (CSO) arms into custom knife models: the knife keeps its own skeleton, animations and
# blade; its own arm meshes are removed and all CCX hand submodels are added as a new 'ccxhands' bodypart.
# Usage: python3 ccx_knife.py <knife.mdl> <ccx v_knife_<sex>.mdl> <out.mdl>
import sys, os, struct, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from studioanim import Model, mmul, mT, mv, vadd, vsub
from automap import hands, finger_chains, order_fingers, ancestors, dist

HAND_TEX = ("view_glove", "view_finger", "view_skin", "ct_arms_fbi", "ct_fbi_glove", "sleeve", "glove", "v_hands", "newhand",
            "gekko", "fp_stealth")

def norm(v):
    l = math.sqrt(sum(x * x for x in v)) or 1.0
    return [x / l for x in v]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def basis(d, s):
    e1 = norm(d); s2 = vsub(s, [dot(s, e1) * x for x in e1]); e2 = norm(s2); e3 = cross(e1, e2)
    return [[e1[i], e2[i], e3[i]] for i in range(3)]

def rig_by_name(M, W):
    """Hands from bone names: CS:GO/Bip01 (R_Hand, R_Forearm, R_Finger0/01/02..) or Valorant
    (R_Hand, R_Elbow, R_Thumb1-3, R_Index1-3..). Used when the geometric search fails (finger chains with helper
    branch bones, e.g. flutterby)."""
    idx = {}
    for i, b in enumerate(M.bones):
        idx[b["name"].split(".")[-1].lower()] = i
    def find(*names):
        for n in names:
            for k in (n.lower(), ("bip01_" + n).lower()):
                if k in idx: return idx[k]
        return None
    out = {}
    for side in ("R", "L"):
        h = find(side + "_Hand")
        if h is None: return None
        fa = find(side + "_Forearm", side + "_Elbow")
        fingers = []
        for f, vn in enumerate(("Thumb", "Index", "Middle", "Ring", "Pinky")):
            ch = [find("%s_Finger%d" % (side, f)), find("%s_Finger%d1" % (side, f)), find("%s_Finger%d2" % (side, f))]
            if None in ch: ch = [find("%s_%s%d" % (side, vn, k)) for k in (1, 2, 3)]
            if None in ch: return None
            fingers.append(ch)
        out[side] = dict(hand=h, fa=fa, fingers=fingers)
    return out

def rig(M):
    """Right/left hand: in the idle pose the hand with the smaller y is the right one (GoldSrc view model: +y = left)."""
    W = M.world(M.frame_raw(0, 0))
    hs = hands(M)
    if len(hs) < 2:
        r = rig_by_name(M, W)
        return (r, W) if r else (None, W)
    hs = sorted(hs, key=lambda h: W[h][1][1])[:1] + sorted(hs, key=lambda h: W[h][1][1])[-1:]
    out = {}
    for side, h in (("R", hs[0]), ("L", hs[1])):
        fa = next((p for p in ancestors(M, h) if dist(W[p][1], W[h][1]) > 4.0), None)
        fingers = order_fingers(M, W, finger_chains(M, h))
        out[side] = dict(hand=h, fa=fa, fingers=fingers)
    return out, W

def segdirs(M, W, r):
    """For every mappable bone: (primary direction, secondary direction, length)."""
    res = {}
    for side, d in r.items():
        h = d["hand"]; F = d["fingers"]
        sec = vsub(W[F[1][0]][1], W[F[-1][0]][1])
        mid = F[2][0] if len(F) > 2 else F[-1][0]
        pd = vsub(W[mid][1], W[h][1]); res[h] = (pd, sec, math.sqrt(dot(pd, pd)))
        if d["fa"] is not None:
            fd = vsub(W[h][1], W[d["fa"]][1]); res[d["fa"]] = (fd, sec, math.sqrt(dot(fd, fd)))
        for ch in F:
            for n, b in enumerate(ch):
                if n + 1 < len(ch): v = vsub(W[ch[n + 1]][1], W[b][1]); res[b] = (v, sec, math.sqrt(dot(v, v)))
                else:
                    v = vsub(W[b][1], W[ch[n - 1]][1]); res[b] = (v, sec, None)
    return res

def build_map(X, WX, rx, C, WC, rc):
    m = {}
    for side in ("R", "L"):
        a, b = rx[side], rc[side]
        m[a["hand"]] = b["hand"]
        if a["fa"] is not None and b["fa"] is not None: m[a["fa"]] = b["fa"]
        for f in range(min(5, len(a["fingers"]), len(b["fingers"]))):
            for n in range(min(len(a["fingers"][f]), len(b["fingers"][f]))):
                m[a["fingers"][f][n]] = b["fingers"][f][n]
    return m

def transplant(knife_path, ccx_path, out_path):
    C = Model(knife_path); X = Model(ccx_path)
    rc, WC = rig(C); rx, WX = rig(X)
    if not rc or not rx: raise SystemExit("hands not found: %s" % knife_path)
    mp = build_map(X, WX, rx, C, WC, rc)
    dX = segdirs(X, WX, rx); dC = segdirs(C, WC, rc)

    xform = {}
    scale_of = {}

    rat = sorted(dC[k][2] / dX[x][2] for x, k in mp.items() if x in dX and k in dC and dX[x][2] and dC[k][2])
    G = rat[len(rat) // 2] if rat else 1.0
    if 0.75 <= G <= 1.33: G = 1.0
    for x, k in mp.items():
        if x not in dX or k not in dC: continue
        vx, sx, lx = dX[x]; vk, sk, lk = dC[k]
        Q = mmul(basis(vk, sk), mT(basis(vx, sx)))
        if lx and lk: s = max(0.6, min(1.6, lk / (lx * G)))
        else: s = scale_of.get(X.bones[x]["parent"], 1.0)
        scale_of[x] = s
        xform[x] = (k, Q, norm(vx), s)

    for x in list(xform):
        k, Q, e, s = xform[x]
        if dX[x][2] is None: xform[x] = (k, Q, e, scale_of.get(X.bones[x]["parent"], s))
    def target(x):
        """Unmapped bone: nearest mapped ancestor (rigid); otherwise the forearm on the same side."""
        a = x
        while a >= 0 and a not in xform: a = X.bones[a]["parent"]
        if a >= 0: return a
        side = "R" if WX[x][1][1] < 0 else "L"
        return rx[side]["fa"] if rx[side]["fa"] in xform else rx[side]["hand"]
    def tvert(x, v):
        a = target(x); k, Q, e, s = xform[a]
        Rx, Px = WX[x]; Pa = WX[a][1]
        w = vadd(mv(Rx, v), vsub(Px, Pa))
        w = [t * G for t in w]
        w = vadd(w, [(s - 1.0) * dot(w, e) * t for t in e])
        return k, mv(mT(WC[k][0]), mv(Q, w))
    def tnorm(x, n):
        a = target(x); k, Q, e, s = xform[a]
        return norm(mv(mT(WC[k][0]), mv(Q, mv(WX[x][0], n))))

    cb = C.b; xb = X.b
    out = bytearray(cb)
    def app(data):
        nonlocal out
        while len(out) % 4: out.append(0)
        o = len(out); out += data; return o

    numtex, texidx = struct.unpack_from("<ii", cb, 180)
    nsr, nsf, skidx = struct.unpack_from("<iii", cb, 192)
    cskin = list(struct.unpack_from("<%dh" % (nsr * nsf), cb, skidx))
    texname = lambda b, ti, i: bytes(b[ti + 80 * i: ti + 80 * i + 64]).split(b"\0")[0].decode("latin1").lower()
    xnt, xti = struct.unpack_from("<ii", xb, 180)
    xnsr, xnsf, xsk = struct.unpack_from("<iii", xb, 192)
    xskin = struct.unpack_from("<%dh" % (xnsr * xnsf), xb, xsk)

    xnb, xbi = struct.unpack_from("<ii", xb, 204)
    hp = [i for i in range(xnb) if bytes(xb[xbi + 76 * i: xbi + 76 * i + 64]).lower().startswith(b"hand")][0]
    hn, hbase, hmi = struct.unpack_from("<iii", xb, xbi + 76 * hp + 64)
    used = []
    for k in range(hn):
        nmesh, meshidx = struct.unpack_from("<ii", xb, hmi + 112 * k + 72)
        for mm in range(nmesh):
            t = xskin[struct.unpack_from("<i", xb, meshidx + 20 * mm + 8)[0]]
            if t not in used: used.append(t)
    newtex = bytearray(cb[texidx: texidx + 80 * numtex])
    for t in used:
        e = bytearray(xb[xti + 80 * t: xti + 80 * t + 80])
        fl, w, h, ix = struct.unpack_from("<iiii", e, 64)
        doff = app(bytes(xb[ix: ix + w * h + 768]))
        struct.pack_into("<i", e, 76, doff)
        newtex += e
    ti_new = app(bytes(newtex))
    struct.pack_into("<ii", out, 180, numtex + len(used), ti_new)

    nsr2 = nsr + len(used); sk = []
    for f in range(nsf):
        sk += cskin[f * nsr:(f + 1) * nsr] + [numtex + j for j in range(len(used))]
    struct.pack_into("<iii", out, 192, nsr2, nsf, app(struct.pack("<%dh" % len(sk), *sk)))
    xref2new = {}
    for j, t in enumerate(used):
        for r in range(xnsr):
            if xskin[r] == t: xref2new[r] = nsr + j

    nb, bi = struct.unpack_from("<ii", cb, 204)
    removed = 0; prod = 1
    for i in range(nb):
        n, base, mi = struct.unpack_from("<iii", cb, bi + 76 * i + 64)
        prod *= max(1, n)
        for k in range(n):
            mo = mi + 112 * k
            nmesh, meshidx = struct.unpack_from("<ii", cb, mo + 72)
            keep = []
            for mm in range(nmesh):
                rec = bytes(cb[meshidx + 20 * mm: meshidx + 20 * mm + 20])
                tn = texname(cb, texidx, cskin[struct.unpack_from("<i", rec, 8)[0]])
                if any(h in tn for h in HAND_TEX): removed += 1
                else: keep.append(rec)
            if len(keep) != nmesh:
                struct.pack_into("<ii", out, mo + 72, len(keep), app(b"".join(keep)) if keep else meshidx)

    models = bytearray()
    for k in range(hn):
        mo = hmi + 112 * k
        rec = bytearray(xb[mo: mo + 112])
        nmesh, meshidx, nv, vinfo, vidx, nn, ninfo, nidx = struct.unpack_from("<8i", xb, mo + 72)
        vb = xb[vinfo: vinfo + nv]; nbn = xb[ninfo: ninfo + nn]
        nvb = bytearray(); nvv = bytearray(); nnb = bytearray(); nnv = bytearray()
        for i in range(nv):
            v = struct.unpack_from("<3f", xb, vidx + 12 * i)
            kb, p = tvert(vb[i], v); nvb.append(kb); nvv += struct.pack("<3f", *p)
        for i in range(nn):
            n3 = struct.unpack_from("<3f", xb, nidx + 12 * i)
            a = target(nbn[i]); nnb.append(xform[a][0]); nnv += struct.pack("<3f", *tnorm(nbn[i], n3))
        o_vi = app(bytes(nvb)); o_v = app(bytes(nvv)); o_ni = app(bytes(nnb)); o_n = app(bytes(nnv))
        meshes = bytearray()
        for mm in range(nmesh):
            r = bytearray(xb[meshidx + 20 * mm: meshidx + 20 * mm + 20])
            ntri, tri, sref, mnn, mni = struct.unpack_from("<5i", r, 0)
            p = tri
            while True:
                c = struct.unpack_from("<h", xb, p)[0]; p += 2
                if c == 0: break
                p += abs(c) * 8
            o_t = app(bytes(xb[tri:p]))
            struct.pack_into("<5i", r, 0, ntri, o_t, xref2new[sref], mnn, o_n + (mni - nidx) if mni else 0)
            meshes += r
        o_m = app(bytes(meshes))
        struct.pack_into("<8i", rec, 72, nmesh, o_m, nv, o_vi, o_v, nn, o_ni, o_n)
        struct.pack_into("<ii", rec, 104, 0, 0)
        models += rec
    o_models = app(bytes(models))
    bp = bytearray(cb[bi: bi + 76 * nb])
    nbp = bytearray(b"ccxhands".ljust(64, b"\0")) + struct.pack("<iii", hn, prod, o_models)
    o_bp = app(bytes(bp + nbp))
    struct.pack_into("<ii", out, 204, nb + 1, o_bp)
    struct.pack_into("<i", out, 72, len(out))
    open(out_path, "wb").write(out)
    print("%s: %d hand submodels, removed arm meshes %d, base %d, scale %.2f, %.2f MB" % (os.path.basename(out_path), hn, removed, prod, G, len(out) / 1e6))
    return prod

if __name__ == "__main__":
    transplant(sys.argv[1], sys.argv[2], sys.argv[3])
