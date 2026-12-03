"""Binary format shared by build_model.py (writer) and lmquery.py (reader). Mirrors Shared/Intelligence/NgramModel.swift.

All integers little-endian. File = 128-byte header + body. Sections are 4-byte aligned.

Header (u32 fields unless noted):
  0   magic            "OBLM"
  4   version          1
  8   flags            0
  12  vocabCount       V  (word ids are the lexicographic (UTF-8 byte order) index; id 0 is "<s>")
  16  bigramEntries    NB
  20  triContexts      NC
  24  triEntries       NT
  28  quantScale       Q  (stored byte q means log10 p = -q / Q)
  32  totalTokens      training tokens (informational)
  36  reserved
  40  section offsets (absolute byte offsets):
        wordOffsets, wordBytes, uni, cont, bigIdx, bigEnt, triKeys, triIdx, triEnt
  76  fileLength
  80  crc32 of bytes [128, fileLength)
  84.. reserved zeros up to 128
"""
import struct, zlib

MAGIC = b"OBLM"
VERSION = 1
HEADER_SIZE = 128
QUANT = 30
SECTIONS = ["wordOffsets", "wordBytes", "uni", "cont", "bigIdx", "bigEnt", "triKeys", "triIdx", "triEnt"]


def pad4(b: bytes) -> bytes:
    return b + b"\0" * ((-len(b)) % 4)


def quant(p: float) -> int:
    import math
    q = round(-math.log10(max(p, 1e-12)) * QUANT)
    return max(0, min(255, q))


def write_model(path, words, uni, cont, bigrams, trigrams, total_tokens):
    """words: sorted list (index = id). uni/cont: list[int] q bytes. bigrams: dict w1 -> sorted list[(w2, q)].
    trigrams: dict (w1, w2) -> sorted list[(w3, q)]."""
    V = len(words)
    assert V < 65535 and words == sorted(words, key=lambda w: w.encode("utf-8"))
    enc = [w.encode("utf-8") for w in words]
    offs = [0]
    for e in enc:
        offs.append(offs[-1] + len(e))
    sec = {}
    sec["wordOffsets"] = struct.pack("<%dI" % (V + 1), *offs)
    sec["wordBytes"] = pad4(b"".join(enc))
    sec["uni"] = pad4(bytes(uni))
    sec["cont"] = pad4(bytes(cont))
    idx = [0]
    ent = bytearray()
    nb = 0
    for w1 in range(V):
        for w2, q in bigrams.get(w1, []):
            ent += struct.pack("<HB", w2, q)
            nb += 1
        idx.append(nb)
    sec["bigIdx"] = struct.pack("<%dI" % (V + 1), *idx)
    sec["bigEnt"] = pad4(bytes(ent))
    keys = sorted(trigrams)
    kb = struct.pack("<%dI" % len(keys), *[(a << 16) | b for a, b in keys])
    tidx = [0]
    tent = bytearray()
    nt = 0
    for k in keys:
        for w3, q in trigrams[k]:
            tent += struct.pack("<HB", w3, q)
            nt += 1
        tidx.append(nt)
    sec["triKeys"] = kb
    sec["triIdx"] = struct.pack("<%dI" % (len(keys) + 1), *tidx)
    sec["triEnt"] = pad4(bytes(tent))
    off = HEADER_SIZE
    offsets = []
    for name in SECTIONS:
        offsets.append(off)
        off += len(sec[name])
    body = b"".join(sec[n] for n in SECTIONS)
    crc = zlib.crc32(body) & 0xFFFFFFFF
    head = bytearray(HEADER_SIZE)
    struct.pack_into("<4sIIIIIIII", head, 0, MAGIC, VERSION, 0, V, nb, len(keys), nt, QUANT, total_tokens & 0xFFFFFFFF)
    struct.pack_into("<9I", head, 40, *offsets)
    struct.pack_into("<II", head, 76, off, crc)
    with open(path, "wb") as f:
        f.write(bytes(head) + body)
    return dict(vocab=V, bigrams=nb, trigram_contexts=len(keys), trigrams=nt, bytes=off)
