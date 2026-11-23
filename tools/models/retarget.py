# Retargets the CS:GO 'inspect' animations of a weapon pack onto CCX (CSO) arm models.
# Reference pose = first frame of 'idle' of both models; each mapped bone gets the CS:GO bone's world rotation delta.
# Usage: python3 retarget.py <ccx.mdl> <csgo.mdl> <out.mdl> <mapping.json|auto> [sequence names | auto]
import sys, json, struct, math
sys.path.insert(0, __import__("os").path.dirname(__file__))
from studioanim import Model, angle_quat, quat_mat, mat_angles, mmul, mT, mv, vadd, vsub

def retarget(ccx_path, csgo_path, out_path, mapping, seqnames):
    X = Model(ccx_path); C = Model(csgo_path)
    if mapping is None:
        from automap import automap
        mapping, rep = automap(X, C)
        print("mapping:", rep)
        if mapping is None: raise SystemExit("no mapping")
    if seqnames == ["auto"]:
        seqnames = [s["label"] for s in C.seqs if s["label"].lower().startswith("inspect")]
    xi = {b["name"]: i for i, b in enumerate(X.bones)}
    ci = {b["name"]: i for i, b in enumerate(C.bones)}
    mp = {xi[k]: ci[v] for k, v in mapping.items()}
    refC = C.world(C.frame_raw(0, 0))
    raw0 = X.frame_raw(0, 0)
    refX = X.world(raw0)

    roots_like = {i for i in mp if "Forearm" in C.bones[mp[i]]["name"]}

    def depth(i):
        d = 0
        while X.bones[i]["parent"] >= 0: i = X.bones[i]["parent"]; d += 1
        return d
    rootweap = {}
    for i, c in mp.items():
        if X.bones[i]["parent"] < 0 and "parent" in C.bones[c]["name"].lower():
            ch = C.bones[c]["parent"]
            xs = [k for k, v in mp.items() if v == ch]
            if xs: rootweap[i] = (max(xs, key=depth), ch)

    late = set()
    for r in rootweap:
        st = [r]
        while st:
            k = st.pop(); late.add(k); st += X.children(k)
    order = [i for i in range(X.numbones) if i not in late] + sorted(late)
    new_seqs = []
    for sname in seqnames:
        cs = [i for i, s in enumerate(C.seqs) if s["label"].lower() == sname.lower()]
        if not cs: continue
        cs = cs[0]; sq = C.seqs[cs]
        frames = []
        for f in range(sq["numframes"]):
            Wc = C.world(C.frame_raw(cs, f))
            WX = [None] * X.numbones; rawf = [None] * X.numbones
            for i in order:
                bn = X.bones[i]
                par = bn["parent"]
                Rl0 = quat_mat(angle_quat(raw0[i][3:6])); Pl0 = raw0[i][0:3]
                if i in mp:
                    c = mp[i]
                    D = mmul(Wc[c][0], mT(refC[c][0]))
                    Rw = mmul(D, refX[i][0])
                    if i in rootweap:
                        xh, chh = rootweap[i]
                        offc_f = vsub(Wc[c][1], Wc[chh][1]); offc_0 = vsub(refC[c][1], refC[chh][1])
                        Pw = vadd(vadd(WX[xh][1], mv(D, vsub(refX[i][1], refX[xh][1]))), vsub(offc_f, mv(D, offc_0)))
                    elif par < 0 or i in roots_like: Pw = vadd(Wc[c][1], mv(D, vsub(refX[i][1], refC[c][1])))
                    else: Pw = vadd(mv(WX[par][0], Pl0), WX[par][1])
                else:
                    if par < 0: Rw, Pw = Rl0, list(Pl0)
                    else: Rw = mmul(WX[par][0], Rl0); Pw = vadd(mv(WX[par][0], Pl0), WX[par][1])
                WX[i] = (Rw, Pw)
                if par < 0: Rl, Pl = Rw, Pw
                else:
                    PRt = mT(WX[par][0]); Rl = mmul(PRt, Rw); Pl = mv(PRt, vsub(Pw, WX[par][1]))
                rawf[i] = list(Pl) + list(mat_angles(Rl))
            frames.append(rawf)

        for i in range(X.numbones):
            for j in range(3, 6):
                prev = raw0[i][j]
                for f in range(len(frames)):
                    v = frames[f][i][j]
                    while v - prev > math.pi: v -= 2 * math.pi
                    while v - prev < -math.pi: v += 2 * math.pi
                    frames[f][i][j] = v; prev = v
        new_seqs.append((sname, sq["fps"], frames))
        print("retargeted: %s %d frames %.0f fps" % (sname, len(frames), sq["fps"]))
    write(X, new_seqs, out_path)

def encode_channel(ints):
    out = bytearray(); n = len(ints); k = 0
    while k < n:

        m = 1
        while k + m < n and m < 255 and ints[k + m] == ints[k]: m += 1
        if m >= 3:
            out += bytes([1, m]) + struct.pack("<h", ints[k]); k += m; continue
        m = 1
        while k + m < n and m < 255 and not (k + m + 2 < n and ints[k + m] == ints[k + m + 1] == ints[k + m + 2]): m += 1
        out += bytes([m, m]) + struct.pack("<%dh" % m, *ints[k:k + m]); k += m
    return bytes(out)

def write(X, new_seqs, out_path):
    nb = X.numbones

    allseq = []
    for s, sq in enumerate(X.seqs):
        assert sq["numblends"] == 1 and sq["seqgroup"] == 0
        allseq.append([X.frame_raw(s, f) for f in range(sq["numframes"])])
    for _, _, frames in new_seqs: allseq.append(frames)

    b = X.b
    scales = []
    for i, bn in enumerate(X.bones):
        sc = []
        for j in range(6):
            dmax = max(abs(fr[i][j] - bn["value"][j]) for seq in allseq for fr in seq)
            s = max(dmax / 32000.0, 1e-9) if dmax > 1e-7 else bn["scale"][j]
            sc.append(s if s > 0 else 1e-6)
        scales.append(sc)
        struct.pack_into("<6f", b, bn["off"] + 88, *sc)
    out = bytearray(b)
    numseq_new = X.numseq + len(new_seqs)
    seqtab = len(out)

    for s in range(X.numseq): out += b[X.seqs[s]["off"]: X.seqs[s]["off"] + 176]
    for name, fps, frames in new_seqs:
        d = bytearray(b[X.seqs[0]["off"]: X.seqs[0]["off"] + 176])
        d[0:32] = name.encode()[:31].ljust(32, b"\0")
        struct.pack_into("<f", d, 32, fps); struct.pack_into("<i", d, 36, 0); struct.pack_into("<ii", d, 40, 0, 0)
        struct.pack_into("<ii", d, 48, 0, 0); struct.pack_into("<i", d, 56, len(frames)); struct.pack_into("<i", d, 172, 0)
        out += d
    for s, frames in enumerate(allseq):
        base = len(out)
        structs = bytearray(12 * nb); data = bytearray()
        for i, bn in enumerate(X.bones):
            offs = [0] * 6
            for j in range(6):
                vals = [fr[i][j] for fr in frames]
                if all(abs(v - bn["value"][j]) < 1e-7 for v in vals): continue
                ints = [max(-32767, min(32767, int(round((v - bn["value"][j]) / scales[i][j])))) for v in vals]
                o = 12 * nb + len(data) - 12 * i
                assert o < 65536, "anim ofseti 64K'yi asti"
                offs[j] = o; data += encode_channel(ints)
            struct.pack_into("<6H", structs, 12 * i, *offs)
        out += structs + data
        struct.pack_into("<i", out, seqtab + 176 * s + 124, base)
    struct.pack_into("<ii", out, 164, numseq_new, seqtab)
    struct.pack_into("<i", out, 72, len(out))
    open(out_path, "wb").write(out)

    Y = Model(out_path)
    a = X.frame_raw(0, 0); c = Y.frame_raw(0, 0)
    err = max(abs(a[i][j] - c[i][j]) for i in range(nb) for j in range(6))
    print("written %s: %d sequences, %.1f KB, idle error %.2e" % (out_path, Y.numseq, len(out) / 1024, err))

if __name__ == "__main__":
    mapping = None if sys.argv[4] == "auto" else json.load(open(sys.argv[4]))
    retarget(sys.argv[1], sys.argv[2], sys.argv[3], mapping, sys.argv[5:] or ["auto"])
