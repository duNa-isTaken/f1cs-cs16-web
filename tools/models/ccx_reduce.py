# Reduces the CCX (CSO Characters Xtended) arm models to the selected hands.
# CCX v_<weapon>_<female|male>.mdl contain ~60 hand submodels with 512x512 textures each; only the listed hands are
# kept (their order = new body index). With CCX_BANK=<dir> the hand textures are replaced by 8x8 placeholders named
# ccxh_<md5> and the real textures are written once to <dir>/<md5>.bin (shared by all weapons; the MetaUI client
# swaps them in at draw time).
# Usage: python3 ccx_reduce.py <in.mdl> <out.mdl> <hand name prefix | default | #index> [...]
import struct, sys, os, hashlib

def reduce(src, dst, keep_names):
    b = bytes(open(src, "rb").read())
    assert b[:4] == b"IDST"
    numseq, seqidx = struct.unpack_from("<ii", b, 164)
    numtex, texidx, texdata = struct.unpack_from("<iii", b, 180)
    numskinref, numskinfam, skinidx = struct.unpack_from("<iii", b, 192)
    numbody, bodyidx = struct.unpack_from("<ii", b, 204)
    skin = struct.unpack_from("<%dh" % (numskinref * numskinfam), b, skinidx)

    def sub_ranges(modo):
        nmesh, meshidx, numverts, vinfo, vidx, numnorms, ninfo, nidx = struct.unpack_from("<8i", b, modo + 72)
        rs = [(meshidx, meshidx + nmesh * 20), (vinfo, vinfo + numverts), (vidx, vidx + numverts * 12),
              (ninfo, ninfo + numnorms), (nidx, nidx + numnorms * 12)]
        for k in range(nmesh):
            triidx = struct.unpack_from("<i", b, meshidx + 20 * k + 4)[0]
            p = triidx
            while True:
                n = struct.unpack_from("<h", b, p)[0]; p += 2
                if n == 0: break
                p += abs(n) * 8
            rs.append((triidx, p))
        return [r for r in rs if r[1] > r[0]]
    def sub_textures(modo):
        nmesh, meshidx = struct.unpack_from("<ii", b, modo + 72)
        return {skin[struct.unpack_from("<i", b, meshidx + 20 * k + 8)[0]] for k in range(nmesh)}

    kept_r, cut_r, used, handtex = [], [], set(), set()
    kept_r += [(0, 244), (bodyidx, bodyidx + 76 * numbody), (seqidx, seqidx + 176 * numseq),
               (skinidx, skinidx + 2 * numskinref * numskinfam), (texidx, texidx + 80 * numtex)]
    for q in range(numseq):
        so = seqidx + 176 * q
        for f in (52, 124):
            v = struct.unpack_from("<i", b, so + f)[0]; kept_r.append((v, v + 1))
    plan = []
    for i in range(numbody):
        bo = bodyidx + 76 * i
        name = b[bo:bo + 64].split(b"\0")[0].decode().lower()
        nmodels, base, modidx = struct.unpack_from("<iii", b, bo + 64)
        kept_r.append((modidx, modidx + 112 * nmodels))
        if name.startswith("hand"):
            subnames = [b[modidx + 112 * k: modidx + 112 * k + 64].split(b"\0")[0].decode().lower() for k in range(nmodels)]
            order = []
            for kn in keep_names:
                if kn == "default": order.append(0); continue
                if kn.startswith("#"): order.append(int(kn[1:])); continue
                hit = [k for k, sn in enumerate(subnames) if sn.startswith(kn.lower())]
                if not hit:
                    sys.stderr.write("warning: hand %s missing in %s -> 0\n" % (kn, src.split("/")[-1])); order.append(0); continue
                order.append(hit[0])
            for k in range(nmodels):
                (kept_r if k in order else cut_r).extend(sub_ranges(modidx + 112 * k))
            for k in order: used |= sub_textures(modidx + 112 * k); handtex.update(sub_textures(modidx + 112 * k))
            plan.append((bo, modidx, nmodels, order))
        else:
            for k in range(nmodels):
                kept_r.extend(sub_ranges(modidx + 112 * k)); used |= sub_textures(modidx + 112 * k)
    def merge(rs):
        out = []
        for a, e in sorted(rs):
            if out and a <= out[-1][1]: out[-1][1] = max(out[-1][1], e)
            else: out.append([a, e])
        return out
    keepm = merge(kept_r)
    cuts = []
    for a, e in merge(cut_r):
        segs = [[a, e]]
        for ka, ke in keepm:
            nxt = []
            for sa, se in segs:
                if ke <= sa or ka >= se: nxt.append([sa, se]); continue
                if sa < ka: nxt.append([sa, ka])
                if ke < se: nxt.append([ke, se])
            segs = nxt
        cuts += [s for s in segs if s[1] - s[0] >= 64]
    cuts = sorted(c for c in cuts if c[1] <= texidx)
    def reloc(o):
        d = 0
        for a, e in cuts:
            if o >= e: d += e - a
            elif o > a: raise SystemExit("kesimin icine isaret eden adres %d" % o)
        return o - d

    bb = bytearray(b)
    def fix_model(dstbuf, at, rec):
        r = bytearray(rec)
        nmesh, meshidx = struct.unpack_from("<ii", r, 72)
        for f in (76, 84, 88, 96, 100):
            struct.pack_into("<i", r, f, reloc(struct.unpack_from("<i", r, f)[0]))
        for k in range(nmesh):
            mo = meshidx + 20 * k
            struct.pack_into("<i", bb, mo + 4, reloc(struct.unpack_from("<i", b, mo + 4)[0]))
        dstbuf[at: at + 112] = r
    for i in range(numbody):
        bo = bodyidx + 76 * i
        nmodels, base, modidx = struct.unpack_from("<iii", b, bo + 64)
        pl = [p for p in plan if p[0] == bo]
        order = pl[0][3] if pl else list(range(nmodels))
        recs = [bytes(b[modidx + 112 * k: modidx + 112 * (k + 1)]) for k in order]
        for j, r in enumerate(recs): fix_model(bb, modidx + 112 * j, r)
        for j in range(len(order), nmodels): bb[modidx + 112 * j: modidx + 112 * (j + 1)] = bytes(112)
        struct.pack_into("<i", bb, bo + 64, len(order))
    tstart = min(struct.unpack_from("<i", b, texidx + 80 * i + 76)[0] for i in range(numtex))
    body = bytearray(); pos = 0
    for a, e in cuts:
        body += bb[pos:a]; pos = e
    body += bb[pos:tstart]
    for off in (144, 152, 160, 168, 176, 184, 200, 208, 216, 224, 232, 240):
        v = struct.unpack_from("<i", b, off)[0]
        if 244 <= v < tstart: struct.pack_into("<i", body, off, reloc(v))
    nb_bodyidx = struct.unpack_from("<i", body, 208)[0]
    for i in range(numbody):
        bo = nb_bodyidx + 76 * i
        struct.pack_into("<i", body, bo + 72, reloc(struct.unpack_from("<i", b, bodyidx + 76 * i + 72)[0]))
    ntexidx = struct.unpack_from("<i", body, 184)[0]
    bank = os.environ.get("CCX_BANK")
    if bank: os.makedirs(bank, exist_ok=True)
    weaptex = used - handtex
    out = body; p = len(out)
    for i in range(numtex):
        fl, w, h, ix = struct.unpack_from("<iiii", b, texidx + 80 * i + 64)
        if i in used and not (bank and i in handtex and i not in weaptex): data = b[ix: ix + w * h + 768]; nw, nh = w, h
        elif i in used:
            full = b[ix: ix + w * h + 768]
            hsh = hashlib.md5(full + struct.pack("<ii", w, h)).hexdigest()[:12]
            nm = ("ccxh_%s.bmp" % hsh).encode()
            out[ntexidx + 80 * i: ntexidx + 80 * i + 64] = nm.ljust(64, b"\0")
            bp = os.path.join(bank, "%s.bin" % hsh)
            if not os.path.exists(bp): open(bp, "wb").write(struct.pack("<iii", w, h, fl) + full)
            nw = nh = 8; data = bytes(64) + full[w * h:]
        else: nw = nh = 8; data = bytes(64) + b[ix + w * h: ix + w * h + 768]
        struct.pack_into("<iii", out, ntexidx + 80 * i + 68, nw, nh, p)
        out += data; p += len(data)
    struct.pack_into("<i", out, 188, len(body))
    struct.pack_into("<i", out, 72, len(out))
    open(dst, "wb").write(out)
    return len(b), len(out), sorted(used), len(cuts)

if __name__ == "__main__":
    a, c, u, n = reduce(sys.argv[1], sys.argv[2], sys.argv[3:] or ["default"])
    print("%s: %.1f MB -> %.2f MB, %d cuts, textures %s" % (sys.argv[1].split("/")[-1], a / 1e6, c / 1e6, n, u))
