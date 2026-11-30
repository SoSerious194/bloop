#!/usr/bin/env python3
"""Adds names (people, places, brands, months…) to Resources/lexicon.txt.

Tools/gen_lexicon.swift only asks the spell checker for lower-case completions, so the
lexicon had almost no names: "Paris", "January" and "Ferrari" couldn't be glide-typed and
were never offered as completions. This finds the words Wikipedia nearly always writes with
a capital, keeps the ones the spell checker agrees are names, and scores them on the
lexicon's scale by how often they're used.

Pipeline (same Wikipedia dump as Tools/gen_ngrams.py; `count` takes about 15 minutes):

    python3 -I Tools/gen_names.py count simplewiki-latest-pages-articles.xml.bz2 work/
    python3 -I Tools/gen_names.py candidates work/ > work/name-candidates.txt
    swift Tools/check_names.swift < work/name-candidates.txt > work/names.txt
    python3 -I Tools/gen_names.py merge work/ work/names.txt Resources/lexicon.txt

`merge` is safe to run again: names already in the lexicon are left alone. It also puts
ordinary words the lexicon had picked up with a capital back in lower case ("Will", "City"),
so glide typing doesn't capitalise them in the middle of a sentence.
"""
import bisect
import bz2
import collections
import importlib.util
import os
import re
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))

MIN_COUNT = 25        # uses in the middle of a sentence before a name is worth adding
MIN_CAPITAL_SHARE = 0.92   # "Paris" is a name; "River" (also "river") is not
# Names that are also lower-case words to the spell checker ("French", "Peter", "Mars") need
# stronger evidence, since nothing but Wikipedia says they're names.
ALSO_WORD_SHARE = 0.97
ALSO_WORD_COUNT = 150
# An existing capitalised lexicon word that Wikipedia capitalises less often than this is an
# ordinary word.
ORDINARY_SHARE = 0.8
MAX_LENGTH = 18
# Wikipedia talks about people and places far more than chat does, so a name ranks this far
# below an ordinary word used equally often. Tools/SwipeBench with the names added: 90.8%
# right first time (91.0% without them), 97.8% in the top three either way; the size of the
# penalty barely moves that, the few losses are near-identical paths ("rock" / "Rick").
NAME_PENALTY = 2.0
MIN_SCORE = -3.0
# Days of the week come up far more in chat than in an encyclopedia ("Monday" was already
# in the lexicon at about this score).
CHAT_FLOOR = {day: 4.5 for day in ("Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")}
# Lower-case chat words that Wikipedia only knows as part of a name ("Warner Bros").
NOT_NAMES = {"bros"}

RE_TOKEN = re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)?")


def gen_ngrams():
    """The wikitext cleanup lives in gen_ngrams.py; load it from its file."""
    spec = importlib.util.spec_from_file_location("gen_ngrams", os.path.join(HERE, "gen_ngrams.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def count(dump, workdir):
    """Writes work/forms.txt: "spelling<TAB>uses inside sentences<TAB>uses starting one"."""
    g = gen_ngrams()
    os.makedirs(workdir, exist_ok=True)
    inside = collections.Counter()
    leading = collections.Counter()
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
        for para in g.clean(text).split("\n"):
            for sent in g.RE_SENT.split(para):
                toks = RE_TOKEN.findall(sent)
                # A capital on the first word says nothing about the word itself.
                leading.update(toks[:1])
                inside.update(toks[1:])
        if n % 20000 == 0:
            print(f"{n} articles", file=sys.stderr)
    with open(os.path.join(workdir, "forms.txt"), "w", encoding="utf-8") as f:
        for form in sorted(set(inside) | set(leading)):
            if inside[form] + leading[form] >= 3:
                f.write(f"{form}\t{inside[form]}\t{leading[form]}\n")
    print(f"done: {n} articles", file=sys.stderr)


def load_forms(workdir):
    inside, leading = {}, {}
    with open(os.path.join(workdir, "forms.txt"), encoding="utf-8") as f:
        for line in f:
            form, a, b = line.rstrip("\n").split("\t")
            inside[form], leading[form] = int(a), int(b)
    return inside, leading


def lexicon_keys(path):
    """Letters-only lower-case keys, as Keyboard/Lexicon.swift indexes words."""
    keys = set()
    with open(path, encoding="utf-8") as f:
        for line in f:
            keys.add(re.sub(r"[^a-z]", "", line.split("\t", 1)[0].lower()))
    return keys


def candidates(workdir, lexicon_path):
    """Prints "Name<TAB>uses" for words nearly always written with a capital."""
    inside, _ = load_forms(workdir)
    known = lexicon_keys(lexicon_path)
    by_key = collections.defaultdict(dict)
    for form, c in inside.items():
        if "'" not in form:
            by_key[form.lower()][form] = c
    out = []
    for key, forms in by_key.items():
        if key in known or not 2 <= len(key) <= MAX_LENGTH:
            continue
        form, uses = max(forms.items(), key=lambda fc: fc[1])
        if form == key or uses < MIN_COUNT or uses / sum(forms.values()) < MIN_CAPITAL_SHARE:
            continue
        # Roman numerals and two-letter abbreviations aren't worth a glide.
        if re.fullmatch(r"[IVXLC]+", form) or (form.isupper() and len(form) < 3):
            continue
        out.append((form, uses, uses / sum(forms.values())))
    out.sort(key=lambda fc: -fc[1])
    for form, uses, share in out:
        print(f"{form}\t{uses}\t{share:.3f}")


def recase(lexicon, inside):
    """Lower-cases ordinary words the lexicon lists with a capital ("Will" → "will")."""
    lower = {w for w, _ in lexicon if w == w.lower()}
    out, changed = [], []
    for word, score in lexicon:
        low = word.lower()
        seen = inside.get(word, 0) + inside.get(low, 0)
        if word != low and "'" not in word and seen >= 50:
            share = inside.get(word, 0) / seen
            ordinary = share < (0.1 if word.isupper() else ORDINARY_SHARE)
            if ordinary and len(word) > 1:
                changed.append(word)
                if low in lower:
                    continue        # the lower-case spelling is already listed
                lower.add(low)
                word = low
        out.append((word, score))
    if changed:
        print("back to lower case: " + " ".join(changed), file=sys.stderr)
    return out


def merge(workdir, names_path, lexicon_path):
    inside, leading = load_forms(workdir)
    total = collections.Counter()
    for form in set(inside) | set(leading):
        total[form.lower()] += inside.get(form, 0) + leading.get(form, 0)

    lexicon = []
    with open(lexicon_path, encoding="utf-8") as f:
        for line in f:
            word, score = line.rstrip("\n").split("\t")
            lexicon.append((word, float(score)))
    lexicon = recase(lexicon, inside)
    known = {re.sub(r"[^a-z]", "", w.lower()) for w, _ in lexicon}

    # Same idea as rescore_lexicon.py: a name used as often as the Nth most used lexicon word
    # gets the Nth best score, less NAME_PENALTY.
    present = [(w, s) for w, s in lexicon if total[w.lower()] > 0]
    scores = sorted((s for _, s in present), reverse=True)
    uses_desc = sorted((total[w.lower()] for w, _ in present), reverse=True)
    uses_asc = uses_desc[::-1]

    added = 0
    with open(names_path, encoding="utf-8") as f:
        for line in f:
            name, uses, share, kind = line.rstrip("\n").split("\t")
            key = name.lower()
            if key in known or key in NOT_NAMES:
                continue
            if kind == "also-word" and (float(share) < ALSO_WORD_SHARE or int(uses) < ALSO_WORD_COUNT):
                continue
            # Rank = how many lexicon words are used more often than this name.
            rank = len(uses_asc) - bisect.bisect_right(uses_asc, total[key])
            score = max(scores[min(rank, len(scores) - 1)] - NAME_PENALTY, CHAT_FLOOR.get(name, -99))
            if score < MIN_SCORE:
                continue
            known.add(key)
            lexicon.append((name, score))
            added += 1
    lexicon.sort(key=lambda ws: -ws[1])
    with open(lexicon_path, "w", encoding="utf-8") as f:
        for w, s in lexicon:
            f.write(f"{w}\t{s:.2f}\n")
    print(f"added {added} names, {len(lexicon)} words in all", file=sys.stderr)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    default_lexicon = os.path.join(HERE, "..", "Resources", "lexicon.txt")
    if cmd == "count":
        count(sys.argv[2], sys.argv[3])
    elif cmd == "candidates":
        candidates(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else default_lexicon)
    elif cmd == "merge":
        merge(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        print(__doc__)
        sys.exit(1)
