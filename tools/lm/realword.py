from lmquery import Model
from confusions import GROUPS

GROUP_OF = {}
for g in GROUPS:
    for w in g:
        GROUP_OF[w] = g


def score(m, c, L, R):
    """L: left ids (<=2, most recent last), R: right ids (may contain None)."""
    total, supp = 0.0, False
    lp, o = m.lp(m.id.get(c), L)
    total += lp; supp |= o >= 2
    if R:
        lp, o = m.lp(R[0], (L[-1:] if L else []) + [m.id[c]])
        total += lp; supp |= o >= 2
        if len(R) > 1 and R[0] is not None:
            lp, o = m.lp(R[1], [m.id[c], R[0]])
            total += lp; supp |= o >= 2
    return total, supp


def correct(m, word, L, R, margin_left, margin_right):
    g = GROUP_OF.get(word)
    if not g or word not in m.id:
        return None
    has_right = bool(R) and R[0] is not None
    s0, _ = score(m, word, L, R)
    best, bs = None, None
    for c in g:
        if c == word or c not in m.id:
            continue
        s, supp = score(m, c, L, R)
        if supp and (bs is None or s > bs):
            best, bs = c, s
    if best is None:
        return None
    need = margin_right if has_right else margin_left
    return best if bs - s0 >= need else None
