#!/usr/bin/env python3
"""Builds Bloop's next-word model (Resources/ngrams.txt) from a Wikipedia dump.

The model is a pruned word n-gram table: for each one- or two-word context it lists the
five most likely next words. Only words in Resources/lexicon.txt are used, so every
suggestion is a real, reasonably common word.

Pipeline (about 15 minutes for Simple English Wikipedia on a laptop):

    curl -LO https://dumps.wikimedia.org/simplewiki/latest/simplewiki-latest-pages-articles.xml.bz2
    python3 -I Tools/gen_ngrams.py corpus simplewiki-latest-pages-articles.xml.bz2 work/
    python3 -I Tools/gen_ngrams.py grams work/ | LC_ALL=C sort -S 1G | uniq -c > work/counts.txt
    python3 -I Tools/gen_ngrams.py build work/counts.txt Resources/ngrams.txt

`corpus` also writes work/holdout.txt (every 50th article, never trained on) for
Tools/PredictBench.

Output format, one context per line, sorted by byte order so the keyboard can binary-search
a memory-mapped file without loading it:

    <s>\tthe it in he this          (sentence start)
    of\tthe a his their this
    one of\tthe his their its these

The data is derived from Wikipedia text, so Resources/ngrams.txt is CC BY-SA 4.0.
"""
import bz2
import os
import re
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
LEXICON = os.path.join(HERE, "..", "Resources", "lexicon.txt")

# --- Wikitext cleanup -------------------------------------------------------------------

RE_COMMENT = re.compile(r"<!--.*?-->", re.S)
RE_REF = re.compile(r"<ref[^>/]*/>|<ref[^>]*>.*?</ref>", re.S | re.I)
RE_TAG_BLOCK = re.compile(r"<(math|gallery|timeline|code|pre|syntaxhighlight|score)[^>]*>.*?</\1>", re.S | re.I)
RE_TAG = re.compile(r"<[^>]+>")
RE_TEMPLATE = re.compile(r"\{\{[^{}]*\}\}")
RE_TABLE = re.compile(r"\{\|.*?\|\}", re.S)
RE_FILE = re.compile(r"\[\[(?:File|Image|Category|Media):[^\[\]]*(?:\[\[[^\]]*\]\][^\[\]]*)*\]\]", re.I)
RE_LINK = re.compile(r"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]")
RE_EXTLINK = re.compile(r"\[https?://\S+\s*([^\]]*)\]")
RE_URL = re.compile(r"https?://\S+")
RE_SENT = re.compile(r"(?<=[.!?])\s+(?=[A-Z\"'])")
RE_WORD = re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)?")


def clean(text):
    text = RE_COMMENT.sub(" ", text)
    text = RE_REF.sub(" ", text)
    text = RE_TAG_BLOCK.sub(" ", text)
    for _ in range(4):  # nested templates
        new = RE_TEMPLATE.sub(" ", text)
        if new == text:
            break
        text = new
    text = RE_TABLE.sub(" ", text)
    text = RE_FILE.sub(" ", text)
    text = RE_LINK.sub(r"\1", text)
    text = RE_EXTLINK.sub(r"\1", text)
    text = RE_URL.sub(" ", text)
    text = RE_TAG.sub(" ", text)
    text = text.replace("'''", "").replace("''", "")
    out = []
    for line in text.split("\n"):
        line = line.strip()
        # Skip headings, list markup noise, leftovers of tables and templates.
        if not line or line[0] in "=|!{}:;" or line.startswith("__"):
            continue
        line = line.lstrip("*# ")
        if len(line) < 20:
            continue
        out.append(line)
    return "\n".join(out)


def load_vocab():
    vocab = set()
    with open(LEXICON, encoding="utf-8") as f:
        for line in f:
            w = line.split("\t", 1)[0].strip()
            if w:
                vocab.add(w.lower())
    return vocab


def norm(word):
    w = word.lower()
    return "I" + w[1:] if w == "i" or w.startswith("i'") else w


def sentences(text, vocab):
    """Yields lists of known words; an unknown word or number splits the sentence."""
    for para in text.split("\n"):
        for sent in RE_SENT.split(para):
            run = []
            # Mark boundaries (numbers, unknown words, brackets) with None.
            for tok in re.findall(r"[A-Za-z]+(?:'[A-Za-z]+)?|[0-9]+|[()\[\];:]", sent):
                if tok[0].isalpha() and tok.lower() in vocab:
                    run.append(norm(tok))
                else:
                    run.append(None)
            if sum(1 for t in run if t) >= 3:
                yield run


# --- Steps --------------------------------------------------------------------------------

def corpus(dump, workdir):
    os.makedirs(workdir, exist_ok=True)
    vocab = load_vocab()
    train = open(os.path.join(workdir, "train.txt"), "w", encoding="utf-8")
    hold = open(os.path.join(workdir, "holdout.txt"), "w", encoding="utf-8")
    n = 0
    ns = None
    for event, el in ET.iterparse(bz2.open(dump), events=("start", "end")):
        if ns is None and event == "start":
            ns = el.tag.split("}")[0] + "}" if el.tag.startswith("{") else ""
            continue
        if event != "end" or el.tag != ns + "page":
            continue
        title = el.findtext(ns + "title") or ""
        nspace = el.findtext(ns + "ns")
        text = el.findtext(f"{ns}revision/{ns}text") or ""
        el.clear()
        if nspace != "0" or text.lower().startswith("#redirect") or "disambiguation" in title.lower():
            continue
        n += 1
        dest = hold if n % 50 == 0 else train
        for run in sentences(clean(text), vocab):
            dest.write(" ".join(t if t else "|" for t in run) + "\n")
        if n % 20000 == 0:
            print(f"{n} articles", file=sys.stderr)
    train.close()
    hold.close()
    print(f"done: {n} articles", file=sys.stderr)


def grams(workdir):
    """Prints one line per bigram/trigram occurrence ("ctx\\tnext"); "|" marks a break."""
    out = sys.stdout
    with open(os.path.join(workdir, "train.txt"), encoding="utf-8") as f:
        for line in f:
            toks = ["<s>"] + line.split()
            for i in range(1, len(toks)):
                w = toks[i]
                if w == "|":
                    continue
                a = toks[i - 1]
                if a != "|":
                    out.write(f"{a}\t{w}\n")
                    if i >= 2 and toks[i - 2] != "|":
                        out.write(f"{toks[i - 2]} {a}\t{w}\n")


def build(counts_path, out_path, top=5, min_bigram=3, min_trigram=4):
    table = {}  # ctx -> list of (count, word)
    with open(counts_path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            count, rest = line.split(None, 1)
            ctx, word = rest.split("\t")
            c = int(count)
            two = " " in ctx
            if c < (min_trigram if two else min_bigram):
                continue
            table.setdefault(ctx, []).append((c, word))
    lines = []
    dropped = 0
    for ctx, items in table.items():
        items.sort(key=lambda t: (-t[0], t[1]))
        words = [w for _, w in items[:top]]
        if " " in ctx:
            # A two-word context only earns its place if it predicts something different
            # from its last word alone.
            backoff = [w for _, w in sorted(table.get(ctx.split(" ")[1], []), key=lambda t: -t[0])[:top]]
            if words[:3] == backoff[:3]:
                dropped += 1
                continue
        lines.append(f"{ctx}\t{' '.join(words)}")
    lines.sort(key=lambda s: s.split("\t", 1)[0].encode("utf-8"))
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    size = os.path.getsize(out_path)
    print(f"{len(lines)} contexts ({dropped} redundant two-word contexts dropped), {size / 1e6:.1f} MB",
          file=sys.stderr)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "corpus":
        corpus(sys.argv[2], sys.argv[3])
    elif cmd == "grams":
        grams(sys.argv[2])
    elif cmd == "build":
        build(sys.argv[2], sys.argv[3])
    else:
        print(__doc__)
        sys.exit(1)
