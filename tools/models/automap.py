# Maps CCX (CSO) arm bones to CS:GO-style viewmodel bones from hierarchy + geometry (hands, fingers, forearms, weapon).
import math
from studioanim import Model

def dist(a, b): return math.sqrt(sum((a[i] - b[i]) ** 2 for i in range(3)))

def finger_chains(M, h):
    out = []
    for c in M.children(h):
        ch = [c]
        while len(M.children(ch[-1])) == 1: ch.append(M.children(ch[-1])[0])
        if len(M.children(ch[-1])) == 0 and len(ch) >= 2: out.append(ch)
    return out

def hands(M):
    return [i for i in range(M.numbones) if len(finger_chains(M, i)) >= 4]

def ancestors(M, i):
    out = []
    while M.bones[i]["parent"] >= 0:
        i = M.bones[i]["parent"]; out.append(i)
    return out

def order_fingers(M, W, chains):

    chains = sorted(chains, key=len, reverse=True)[:5]
    bases = [W[c[0]][1] for c in chains]
    def far(k):
        others = [bases[j] for j in range(len(bases)) if j != k]
        cen = [sum(o[t] for o in others) / len(others) for t in range(3)]
        return dist(bases[k], cen)
    th = max(range(len(chains)), key=far)
    rest = [k for k in range(len(chains)) if k != th]
    a, b = max(((p, q) for p in rest for q in rest if p < q), key=lambda pq: dist(bases[pq[0]], bases[pq[1]]))
    if dist(bases[b], bases[th]) < dist(bases[a], bases[th]): a, b = b, a
    axis = [bases[b][t] - bases[a][t] for t in range(3)]
    rest.sort(key=lambda k: sum((bases[k][t] - bases[a][t]) * axis[t] for t in range(3)))
    return [chains[th]] + [chains[k] for k in rest]

def automap(X, C):
    WX = X.world(X.frame_raw(0, 0)); WC = C.world(C.frame_raw(0, 0))
    cn = {b["name"].split(".")[-1]: i for i, b in enumerate(C.bones)}
    cR, cL = cn.get("Bip01_R_Hand"), cn.get("Bip01_L_Hand")
    xh = hands(X)
    if cR is None or cL is None or len(xh) < 2: return None, "hands not found (CS:GO R/L=%s/%s, CCX hands=%d)" % (cR, cL, len(xh))

    best = None
    for a in xh:
        for b in xh:
            if a == b: continue
            d = dist(WX[a][1], WC[cR][1]) + dist(WX[b][1], WC[cL][1])
            if best is None or d < best[0]: best = (d, a, b)
    _, xR, xL = best
    m = {}; rep = []
    for side, xhand, chand in (("R", xR, cR), ("L", xL, cL)):
        m[xhand] = chand

        fa = next((p for p in ancestors(X, xhand) if dist(WX[p][1], WX[xhand][1]) > 4.0), None)
        cfa = cn.get("Bip01_%s_Forearm" % side)
        if fa is not None and cfa is not None: m[fa] = cfa

        for p in ancestors(X, xhand):
            if p == fa: break
            m[p] = chand
        xf = order_fingers(X, WX, finger_chains(X, xhand))
        for f, ch in enumerate(xf):
            for n, xb in enumerate(ch[:3]):
                nm = "Bip01_%s_Finger%d%s" % (side, f, str(n) if n else "")
                if nm in cn: m[xb] = cn[nm]
        rep.append("%s el=%s onkol=%s parmak=%s" % (side, X.bones[xhand]["name"], X.bones[fa]["name"] if fa is not None else "-",
                    ",".join(X.bones[ch[0]]["name"] for ch in xf)))

    armset = set()
    for h in (xR, xL):
        armset |= {h} | set(ancestors(X, h))
        for ch in finger_chains(X, h): armset |= set(ch)
    def subtree(i): return 1 + sum(subtree(k) for k in X.children(i))
    cands = [i for i in range(X.numbones) if i not in armset and (X.bones[i]["parent"] < 0 or X.bones[i]["parent"] in armset)
             and not any(h in [i] + [] for h in (xR, xL))]
    cands = [i for i in cands if not any(h in desc for h in (xR, xL) for desc in [[i]])]
    used = set()
    for chand in (cR, cL):
        cw = [k for k in C.children(chand) if "Finger" not in C.bones[k]["name"]]
        if not cw: continue
        cw = cw[0]
        pool = [i for i in cands if i not in used and subtree(i) >= 2] or [i for i in cands if i not in used]
        if not pool: continue
        xw = min(pool, key=lambda i: dist(WX[i][1], WC[cw][1]) - 0.5 * subtree(i))
        m[xw] = cw; used.add(xw)
        rep.append("weapon %s <-> %s" % (X.bones[xw]["name"], C.bones[cw]["name"]))
    return {X.bones[k]["name"]: C.bones[v]["name"] for k, v in m.items()}, " | ".join(rep)
