# GoldSrc studio model (.mdl v10) skeleton + animation reader and world transforms (pure Python).
import struct, math

def angle_quat(a):

    sr, cr = math.sin(a[0] * .5), math.cos(a[0] * .5)
    sp, cp = math.sin(a[1] * .5), math.cos(a[1] * .5)
    sy, cy = math.sin(a[2] * .5), math.cos(a[2] * .5)
    return (sr * cp * cy - cr * sp * sy, cr * sp * cy + sr * cp * sy, cr * cp * sy - sr * sp * cy, cr * cp * cy + sr * sp * sy)

def quat_mat(q):
    x, y, z, w = q
    return [[1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
            [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
            [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)]]

def mat_angles(R):

    sy = -R[2][0]
    sy = max(-1.0, min(1.0, sy))
    y = math.asin(sy)
    if abs(sy) < 0.99999:
        x = math.atan2(R[2][1], R[2][2]); z = math.atan2(R[1][0], R[0][0])
    else:
        x = math.atan2(-R[1][2], R[1][1]); z = 0.0
    return (x, y, z)

def mmul(A, B): return [[sum(A[i][k] * B[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def mT(A): return [[A[j][i] for j in range(3)] for i in range(3)]
def mv(A, v): return [sum(A[i][k] * v[k] for k in range(3)) for i in range(3)]
def vadd(a, b): return [a[i] + b[i] for i in range(3)]
def vsub(a, b): return [a[i] - b[i] for i in range(3)]

class Model:
    def __init__(self, path):
        self.path = path
        self.b = bytearray(open(path, "rb").read())
        b = self.b
        assert b[:4] == b"IDST"
        self.numbones, self.boneidx = struct.unpack_from("<ii", b, 140)
        self.numseq, self.seqidx = struct.unpack_from("<ii", b, 164)
        self.bones = []
        for i in range(self.numbones):
            o = self.boneidx + 112 * i
            nm = bytes(b[o:o + 32]).split(b"\0")[0].decode("latin1")
            parent = struct.unpack_from("<i", b, o + 32)[0]
            value = list(struct.unpack_from("<6f", b, o + 64))
            scale = list(struct.unpack_from("<6f", b, o + 88))
            self.bones.append(dict(name=nm, parent=parent, value=value, scale=scale, off=o))
        self.seqs = []
        for s in range(self.numseq):
            o = self.seqidx + 176 * s
            label = bytes(b[o:o + 32]).split(b"\0")[0].decode("latin1")
            fps, = struct.unpack_from("<f", b, o + 32)
            numframes, = struct.unpack_from("<i", b, o + 56)
            numblends, animindex = struct.unpack_from("<ii", b, o + 120)
            seqgroup, = struct.unpack_from("<i", b, o + 156)
            self.seqs.append(dict(label=label, fps=fps, numframes=numframes, numblends=numblends, animindex=animindex, seqgroup=seqgroup, off=o))

    def _value(self, p, frame):
        b = self.b
        k = frame
        while True:
            valid, total = b[p], b[p + 1]
            if total == 0: return 0
            if total > k: break
            k -= total
            p += (valid + 1) * 2
        if valid > k: return struct.unpack_from("<h", b, p + (k + 1) * 2)[0]
        return struct.unpack_from("<h", b, p + valid * 2)[0]

    def frame_raw(self, s, frame, blend=0):

        sq = self.seqs[s]
        base = sq["animindex"] + blend * self.numbones * 12
        out = []
        for i, bn in enumerate(self.bones):
            ao = base + 12 * i
            offs = struct.unpack_from("<6H", self.b, ao)
            vals = []
            for j in range(6):
                v = bn["value"][j]
                if offs[j]:
                    v += self._value(ao + offs[j], frame) * bn["scale"][j]
                vals.append(v)
            out.append(vals)
        return out

    def world(self, raw):

        W = []
        for i, bn in enumerate(self.bones):
            R = quat_mat(angle_quat(raw[i][3:6])); P = raw[i][0:3]
            if bn["parent"] >= 0:
                PR, PP = W[bn["parent"]]
                R = mmul(PR, R); P = vadd(mv(PR, P), PP)
            W.append((R, list(P)))
        return W

    def children(self, i): return [k for k, bn in enumerate(self.bones) if bn["parent"] == i]
