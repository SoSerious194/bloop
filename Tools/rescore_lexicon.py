#!/usr/bin/env python3
"""Blends real word frequencies from Wikipedia into the lexicon's scores.

Tools/gen_lexicon.swift scores words from the order macOS's spell checker suggests them in,
which is only a rough proxy: it put "glitter" five points above "glide". This mixes in how
often each word actually appears in Simple English Wikipedia, mapped onto the same scale
(the word at the Nth most frequent position gets the Nth best spell-checker score).
Conversational words that Wikipedia rarely uses ("lol", "gonna") keep most of their
spell-checker score: no word drops more than DEMOTE_LIMIT.

    swift Tools/gen_lexicon.swift > work/lexicon-base.txt
    python3 -I Tools/rescore_lexicon.py work/lexicon-base.txt work/train.txt > Resources/lexicon.txt

work/train.txt comes from `Tools/gen_ngrams.py corpus` (see that file). Because the scores
now include Wikipedia counts, Resources/lexicon.txt is CC BY-SA 4.0 like ngrams.txt.
"""
import collections
import sys

WIKI_SHARE = 0.5     # weight of the Wikipedia-derived score in the blend
DEMOTE_LIMIT = 1.5   # most a word's score may fall below its spell-checker score
MISSING_PENALTY = 1.0  # words Wikipedia never uses


def main(base_path, train_path):
    base = []
    with open(base_path, encoding="utf-8") as f:
        for line in f:
            word, score = line.rstrip("\n").split("\t")
            base.append((word, float(score)))

    counts = collections.Counter()
    with open(train_path, encoding="utf-8") as f:
        for line in f:
            for w in line.split():
                if w != "|":
                    counts[w.lower()] += 1

    present = [(w, s) for w, s in base if counts[w.lower()] > 0]
    by_score = sorted((s for _, s in present), reverse=True)
    by_count = sorted(present, key=lambda ws: -counts[ws[0].lower()])
    wiki_score = {w: by_score[rank] for rank, (w, _) in enumerate(by_count)}

    out = []
    for w, s in base:
        if w in wiki_score:
            blended = (1 - WIKI_SHARE) * s + WIKI_SHARE * wiki_score[w]
            out.append((w, max(blended, s - DEMOTE_LIMIT)))
        else:
            out.append((w, s - MISSING_PENALTY))
    out.sort(key=lambda ws: -ws[1])
    for w, s in out:
        print(f"{w}\t{s:.2f}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
