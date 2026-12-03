"""Reference reader for the .oblm format. Mirrors NgramModel.swift (used for verification, tuning and eval.py)."""
import bisect, struct, zlib
import lmformat

BACKOFF = 0.4
LOG_BO = __import__("math").log10(BACKOFF)
UNK_FLOOR = -7.5


class Model:
    def __init__(self, path):
        self.b = open(path, "rb").read()
        b = self.b
        assert b[:4] == b"OBLM"
        (self.version, _, self.V, self.nb, self.nc, self.nt, self.Q, self.tokens) = struct.unpack_from("<8I", b, 4)
        offs = struct.unpack_from("<9I", b, 40)
        self.off = dict(zip(lmformat.SECTIONS, offs))
        self.length, self.crc = struct.unpack_from("<II", b, 76)
        assert self.length == len(b)
        self.crc_ok = (zlib.crc32(b[128:]) & 0xFFFFFFFF) == self.crc
        o = self.off
        wo = struct.unpack_from("<%dI" % (self.V + 1), b, o["wordOffsets"])
        wb = o["wordBytes"]
        self.words = [b[wb + wo[i]: wb + wo[i + 1]].decode() for i in range(self.V)]
        self.id = {w: i for i, w in enumerate(self.words)}
        self.uni = b[o["uni"]: o["uni"] + self.V]
        self.cont = b[o["cont"]: o["cont"] + self.V]
        self.bigIdx = struct.unpack_from("<%dI" % (self.V + 1), b, o["bigIdx"])
        self.triKeys = struct.unpack_from("<%dI" % self.nc, b, o["triKeys"])
        self.triIdx = struct.unpack_from("<%dI" % (self.nc + 1), b, o["triIdx"])

    def _entries(self, base, i0, i1):
        return [(self.b[base + 3 * i] | self.b[base + 3 * i + 1] << 8, self.b[base + 3 * i + 2]) for i in range(i0, i1)]

    def bigram_entries(self, w1):
        return self._entries(self.off["bigEnt"], self.bigIdx[w1], self.bigIdx[w1 + 1])

    def tri_entries(self, w1, w2):
        k = (w1 << 16) | w2
        i = bisect.bisect_left(self.triKeys, k)
        if i < self.nc and self.triKeys[i] == k:
            return self._entries(self.off["triEnt"], self.triIdx[i], self.triIdx[i + 1])
        return []

    @staticmethod
    def _find(entries, w):
        for a, q in entries:
            if a == w:
                return q
        return None

    def uni_lp(self, w):
        return -self.uni[w] / self.Q

    def cont_lp(self, w):
        c = self.cont[w]
        return -(self.uni[w] if c == 255 else c) / self.Q

    def lp(self, w, ctx):
        """log10 stupid-backoff P(w | ctx), ctx = list of word ids (most recent last). Returns (logp, order_hit)."""
        if w is None:
            return UNK_FLOOR, 0
        if len(ctx) >= 2:
            q = self._find(self.tri_entries(ctx[-2], ctx[-1]), w)
            if q is not None:
                return -q / self.Q, 3
        if len(ctx) >= 1:
            q = self._find(self.bigram_entries(ctx[-1]), w)
            if q is not None:
                return (LOG_BO if len(ctx) >= 2 else 0) + -q / self.Q, 2
        pen = LOG_BO * min(len(ctx), 2)
        return pen + self.cont_lp(w), 1

    def prefix_range(self, prefix):
        lo = bisect.bisect_left(self.words, prefix)
        hi = lo
        while hi < self.V and self.words[hi].startswith(prefix):
            hi += 1
        return lo, hi

    def top_next(self, ctx, prefix="", k=8):
        lo, hi = self.prefix_range(prefix) if prefix else (1, self.V)
        lo = max(lo, 1)
        cand = {}
        if len(ctx) >= 2:
            for w, q in self.tri_entries(ctx[-2], ctx[-1]):
                if lo <= w < hi:
                    cand[w] = -q / self.Q
        if len(ctx) >= 1:
            pen = LOG_BO if len(ctx) >= 2 else 0
            for w, q in self.bigram_entries(ctx[-1]):
                if lo <= w < hi and w not in cand:
                    cand[w] = pen - q / self.Q
        base = LOG_BO * min(len(ctx), 2)
        if len(cand) < k or prefix:
            best = sorted(range(lo, hi), key=lambda w: -self.cont_lp(w))[: k * 2] if prefix else self._top_cont()
            for w in best:
                if lo <= w < hi and w not in cand:
                    cand[w] = base + self.cont_lp(w)
        return sorted(((self.words[w], s) for w, s in cand.items()), key=lambda x: -x[1])[:k]

    def _top_cont(self):
        if not hasattr(self, "_tc"):
            self._tc = sorted(range(1, self.V), key=lambda w: self.cont[w])[:64]
        return self._tc
