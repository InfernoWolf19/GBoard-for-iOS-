#!/usr/bin/env python3
"""Evaluate on held-out Tatoeba sentences (never trained on): real-word correction FP/TP, next-word hit rate."""
import random, re, sys
from lmquery import Model
import realword, build_model as bm

m = Model(sys.argv[1] if len(sys.argv) > 1 else "../../Resources/openboard-en.oblm")
ML, MR = float(sys.argv[2]) if len(sys.argv) > 2 else 3.0, float(sys.argv[3]) if len(sys.argv) > 3 else 2.0
sents = []
for line in open("out/heldout.txt", encoding="utf-8").read().split("\n"):
    for toks in bm.sentences_of(line):
        if "#" not in toks and len(toks) >= 3:
            sents.append(toks)
random.seed(1)
random.shuffle(sents)
print("heldout sentences", len(sents), "crc", m.crc_ok)

def ids(ts): return [m.id.get(t) for t in ts]

def ctx_left(toks, i):
    L = ["<s>"] + toks[:i]
    L = L[-2:]
    out = []
    for t in L:
        if t not in m.id: out = []
        else: out.append(m.id[t])
    return out

fp = tot = tp = totc = 0
fp_l = tp_l = 0
examples = []
for toks in sents[:40000]:
    for i, w in enumerate(toks):
        g = realword.GROUP_OF.get(w)
        if not g: continue
        L = ctx_left(toks, i)
        R = ids(toks[i + 1:i + 3])
        tot += 1
        r = realword.correct(m, w, L, R, ML, MR)
        if r: fp += 1; examples.append((" ".join(toks), w, r))
        if realword.correct(m, w, L, [], ML, MR): fp_l += 1
        # synthetic error: swap in another group member
        for alt in g:
            if alt == w or alt not in m.id: continue
            totc += 1
            t2 = toks[:i] + [alt] + toks[i + 1:]
            if realword.correct(m, alt, L, R, ML, MR) == w: tp += 1
            if realword.correct(m, alt, L, [], ML, MR) == w: tp_l += 1
print(f"group-word occurrences {tot}: false corrections both-sided {fp} ({100*fp/tot:.2f}%), left-only {fp_l} ({100*fp_l/tot:.2f}%)")
print(f"synthetic errors {totc}: fixed both-sided {tp} ({100*tp/totc:.1f}%), left-only {tp_l} ({100*tp_l/totc:.1f}%)")
for e in examples[:12]: print("  FP:", e)

# next-word top-3 hit rate
hit = n = 0
for toks in sents[:20000]:
    L = [m.id["<s>"]]
    for i, w in enumerate(toks):
        if w in m.id:
            top = [x for x, _ in m.top_next(L[-2:], "", 3)]
            n += 1; hit += (w in top)
        L.append(m.id[w]) if w in m.id else L.clear()
        if not L: L = []
print(f"next-word top-3 hit rate {100*hit/n:.1f}% over {n} tokens")
