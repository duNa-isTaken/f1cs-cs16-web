# Prints bones, sequences, bodyparts and textures of a studio model.
import struct, sys
def info(p, verbose=True):
    b = open(p, "rb").read()
    assert b[:4] == b"IDST"
    numseq, seqidx = struct.unpack_from("<ii", b, 164)
    numtex, texidx, texdata = struct.unpack_from("<iii", b, 180)
    numskinref, numskinfam, skinidx = struct.unpack_from("<iii", b, 192)
    numbody, bodyidx = struct.unpack_from("<ii", b, 204)
    seqs = [b[seqidx+176*i:seqidx+176*i+32].split(b"\0")[0].decode() for i in range(numseq)]
    tex = []
    for i in range(numtex):
        o = texidx + 80*i
        nm = b[o:o+64].split(b"\0")[0].decode("latin1"); fl, w, h, ix = struct.unpack_from("<iiii", b, o+64)
        tex.append((nm, w, h, ix))
    skin = struct.unpack_from("<%dh" % (numskinref*numskinfam), b, skinidx)
    parts = []
    for i in range(numbody):
        o = bodyidx + 76*i
        nm = b[o:o+64].split(b"\0")[0].decode(); nmodels, base, modidx = struct.unpack_from("<iii", b, o+64)
        subs = []
        for m in range(nmodels):
            mo = modidx + 112*m
            mnm = b[mo:mo+64].split(b"\0")[0].decode()
            nmesh, meshidx = struct.unpack_from("<ii", b, mo+72)
            texs = set()
            for k in range(nmesh):
                numtris, triidx, skinref, nn, ni = struct.unpack_from("<iiiii", b, meshidx + 20*k)
                texs.add(skin[skinref])
            subs.append((mnm, sorted(texs)))
        parts.append((nm, base, subs))
    return dict(size=len(b), seqs=seqs, tex=tex, parts=parts, texidx=texidx, texdata=texdata, numskinref=numskinref, numskinfam=numskinfam)
if __name__ == "__main__":
    d = info(sys.argv[1])
    print("size %.1f MB, sequences %d: %s" % (d["size"]/1e6, len(d["seqs"]), " ".join("%d:%s" % x for x in enumerate(d["seqs"]))))
    print("doku %d, skinfam %d" % (len(d["tex"]), d["numskinfam"]))
    for nm, base, subs in d["parts"]:
        print("BODYPART %s base=%d alt=%d" % (nm, base, len(subs)))
        for i, (mn, t) in enumerate(subs[:80]):
            px = sum(d["tex"][x][1]*d["tex"][x][2] for x in t)
            print("   %2d %-28s doku=%s piksel=%.0fK" % (i, mn, [d["tex"][x][0][:18] for x in t][:4], px/1e3))
