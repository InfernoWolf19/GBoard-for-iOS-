#!/usr/bin/env python3
"""Build Resources/openboard-en.oblm (compact quantised n-gram language model) from legally clean sources.

Sources (see docs/DATA_SOURCES.md):
  1. Tatoeba English sentences (CC BY 2.0 FR; attribution required) - downloaded from downloads.tatoeba.org.
  2. tools/lm/chat_supplement.txt - hand-written for this project (CC0).
Stdlib only. Usage:  python3 tools/lm/build_model.py [--out Resources/openboard-en.oblm]
"""
import argparse, bz2, collections, math, os, re, sys, urllib.request, zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lmformat

HERE = os.path.dirname(os.path.abspath(__file__))
TATOEBA_URL = "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2"
TOKEN_RE = re.compile(r"#|[^\W\d_]+(?:'[^\W\d_]+)*", re.UNICODE)
NUMBER_RE = re.compile(r"[\w']*\d[\w']*")  # numbers and number-adjacent tokens (5th, 3pm) become a break marker "#"
WORD_OK = re.compile(r"^[a-z]+(?:'[a-z]+)*$")
SENT_SPLIT = re.compile(r"[.!?\n]+")
NAME_TOKENS = {"tom", "mary", "sami", "layla", "fadil"}  # Tatoeba is dominated by these two names; down-sample sentences containing them
NAME_KEEP_PERCENT = 12
HOLDOUT_MOD = 50               # 2% of sentences are never trained on (used by eval.py)
SUPPLEMENT_WEIGHT = 30
DISCOUNT = 0.7


def normalise(text):
    t = text.replace("\u2019", "'").replace("\u2018", "'").replace("\u02bc", "'").lower()
    return NUMBER_RE.sub(" # ", t)


def fetch(cache):
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, "eng_sentences.tsv.bz2")
    if not os.path.exists(path):
        print("downloading", TATOEBA_URL, file=sys.stderr)
        urllib.request.urlretrieve(TATOEBA_URL, path)
    return path


def sentences_of(line_text):
    for part in SENT_SPLIT.split(normalise(line_text)):
        toks = TOKEN_RE.findall(part)
        if toks:
            yield toks


def load_corpus(path):
    """Returns (train, heldout) where train = list[(tokens, weight)] and heldout = list[str] raw sentences."""
    train, held = [], []
    kept_names = dropped_names = 0
    with bz2.open(path, "rt", encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            sid, text = parts[0], parts[2]
            h = zlib.crc32(sid.encode()) % HOLDOUT_MOD
            if h == 0:
                held.append(text)
                continue
            low = normalise(text)
            if any(t in NAME_TOKENS for t in TOKEN_RE.findall(low)):
                if zlib.crc32(sid.encode()) % 100 >= NAME_KEEP_PERCENT:
                    dropped_names += 1
                    continue
                kept_names += 1
            for toks in sentences_of(text):
                train.append((toks, 1))
    print(f"tatoeba: {len(train)} sentence units, {len(held)} held out, name-sentences kept {kept_names} dropped {dropped_names}", file=sys.stderr)
    return train, held


def load_supplement():
    out = []
    for line in open(os.path.join(HERE, "chat_supplement.txt"), encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            for toks in sentences_of(line):
                out.append((toks, SUPPLEMENT_WEIGHT))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(HERE, "..", "..", "Resources", "openboard-en.oblm"))
    ap.add_argument("--max-vocab", type=int, default=42000)
    ap.add_argument("--min-count", type=int, default=6)
    ap.add_argument("--bigrams", type=int, default=520000)
    ap.add_argument("--trigrams", type=int, default=260000)
    ap.add_argument("--min-tri-count", type=int, default=2)
    ap.add_argument("--heldout-out", default=os.path.join(HERE, "out", "heldout.txt"))
    args = ap.parse_args()

    train, held = load_corpus(fetch(os.path.join(HERE, "cache")))
    supp = load_supplement()
    os.makedirs(os.path.dirname(args.heldout_out), exist_ok=True)
    with open(args.heldout_out, "w", encoding="utf-8") as f:
        f.write("\n".join(h.replace("\n", " ") for h in held))
    corpus = train + supp

    # Pass 1: vocabulary
    uc = collections.Counter()
    for toks, w in corpus:
        for t in toks:
            if WORD_OK.match(t):
                uc[t] += w
    forced = {t for toks, _ in supp for t in toks if WORD_OK.match(t)}
    keep = [w for w, c in uc.most_common() if c >= args.min_count and (len(w) > 1 or w in ("a", "i"))][: args.max_vocab]
    vocab = set(keep) | forced
    words = ["<s>"] + sorted(vocab, key=lambda w: w.encode())
    assert words == sorted(words, key=lambda w: w.encode())  # "<" sorts before letters
    wid = {w: i for i, w in enumerate(words)}
    V = len(words)
    print("vocab", V, file=sys.stderr)

    # Pass 2: n-gram counts over ids. Unknown tokens break the sequence (no <s> restart).
    c1 = [0] * V
    c2 = collections.Counter()
    c3 = collections.Counter()
    total = 0
    for toks, w in corpus:
        run = [0]
        def flush():
            for i in range(1, len(run)):
                c2[(run[i - 1] << 16) | run[i]] += w
                if i >= 2:
                    c3[(run[i - 2] << 32) | (run[i - 1] << 16) | run[i]] += w
        for t in toks:
            i = wid.get(t)
            if i is None:
                flush(); run = []
                continue
            if not run and False:
                pass
            run.append(i); c1[i] += w; total += w
        flush()
    print("distinct bigrams", len(c2), "trigrams", len(c3), "tokens", total, file=sys.stderr)

    # Context totals and continuation counts
    ctx1 = [0] * V
    left = [0] * V        # N1+(. w): distinct left neighbours
    for k, c in c2.items():
        a, b = k >> 16, k & 0xFFFF
        ctx1[a] += c
        left[b] += 1
    ctx2 = collections.Counter()
    for k, c in c3.items():
        ctx2[k >> 16] += c
    totalLeft = sum(left[1:])
    ucount = sum(c1[1:])
    uni = [255] + [lmformat.quant(c1[i] / ucount) if c1[i] else 255 for i in range(1, V)]
    cont = [255] + [lmformat.quant(left[i] / totalLeft) if left[i] else 255 for i in range(1, V)]
    pcont = [left[i] / totalLeft if left[i] else 1e-9 for i in range(V)]
    BO = 0.4

    # Prune bigrams by weighted gain over backing off to the continuation unigram.
    cand = []
    for k, c in c2.items():
        a, b = k >> 16, k & 0xFFFF
        if b == 0 or c < 2:
            continue
        p = (c - DISCOUNT) / ctx1[a]
        gain = c * (math.log(p) - math.log(BO * pcont[b]))
        cand.append((gain, k, p))
    cand.sort(reverse=True)
    kept2 = {}
    for gain, k, p in cand[: args.bigrams]:
        kept2[k] = p
    print("bigrams kept", len(kept2), "of", len(cand), "gain cutoff", cand[min(len(cand), args.bigrams) - 1][0], file=sys.stderr)

    cand3 = []
    for k, c in c3.items():
        if c < args.min_tri_count:
            continue
        ctx = k >> 16
        a, b, w3 = k >> 32, (k >> 16) & 0xFFFF, k & 0xFFFF
        if w3 == 0:
            continue
        p3 = (c - DISCOUNT) / ctx2[ctx]
        p2 = kept2.get((b << 16) | w3)
        back = BO * (p2 if p2 is not None else BO * pcont[w3])
        gain = c * (math.log(p3) - math.log(back))
        if gain > 0:
            cand3.append((gain, k, p3))
    cand3.sort(reverse=True)
    kept3 = cand3[: args.trigrams]
    print("trigrams kept", len(kept3), "of", len(cand3), file=sys.stderr)

    bigrams = collections.defaultdict(list)
    for k, p in kept2.items():
        bigrams[k >> 16].append((k & 0xFFFF, lmformat.quant(p)))
    for v in bigrams.values():
        v.sort()
    trigrams = collections.defaultdict(list)
    for gain, k, p in kept3:
        trigrams[(k >> 32, (k >> 16) & 0xFFFF)].append((k & 0xFFFF, lmformat.quant(p)))
    for v in trigrams.values():
        v.sort()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    stats = lmformat.write_model(args.out, words, uni, cont, bigrams, trigrams, total)
    print(stats, file=sys.stderr)
    print("wrote", args.out, "%.2f MB" % (stats["bytes"] / 1e6))


if __name__ == "__main__":
    main()
