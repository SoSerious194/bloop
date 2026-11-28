#!/usr/bin/env python3
"""Builds Resources/emoji.txt from Unicode's emoji-test.txt.

Usage:
  curl -o /tmp/emoji-test.txt https://unicode.org/Public/emoji/latest/emoji-test.txt
  python3 -I Tools/gen_emoji.py /tmp/emoji-test.txt > Resources/emoji.txt

Output format (UTF-8, one item per line):
  @@<Category name>
  <emoji>\t<name>\t<space-separated skin-tone variants (may be empty)>
"""
import re
import sys

MAX_VERSION = 17.0  # newest emoji iOS is likely to render; newer ones show as empty boxes

# Gboard-style tabs: smileys and people share one tab, "Component" is dropped.
GROUPS = {
    "Smileys & Emotion": "Smileys & People",
    "People & Body": "Smileys & People",
    "Animals & Nature": "Animals & Nature",
    "Food & Drink": "Food & Drink",
    "Travel & Places": "Travel & Places",
    "Activities": "Activities",
    "Objects": "Objects",
    "Symbols": "Symbols",
    "Flags": "Flags",
}
TONES = ["light skin tone", "medium-light skin tone", "medium skin tone",
         "medium-dark skin tone", "dark skin tone"]
LINE = re.compile(r"^[0-9A-F ]+;\s*fully-qualified\s*#\s*(\S+)\s+E(\d+\.\d+)\s+(.+)$")


def main(path: str) -> None:
    order: list[str] = []
    items: dict[str, list[tuple[str, str]]] = {}
    variants: dict[str, list[str]] = {}
    names: dict[str, str] = {}  # base name -> base emoji
    group = None
    with open(path, encoding="utf-8") as f:
        for raw in f:
            line = raw.rstrip("\n")
            if line.startswith("# group:"):
                group = GROUPS.get(line.split(":", 1)[1].strip())
                if group and group not in items:
                    order.append(group)
                    items[group] = []
                continue
            m = LINE.match(line)
            if not m or not group:
                continue
            emoji, version, name = m.group(1), float(m.group(2)), m.group(3).strip()
            if version > MAX_VERSION:
                continue
            # Single-tone variants attach to their base ("waving hand: light skin tone").
            if ": " in name:
                base_name, suffix = name.split(": ", 1)
                if suffix in TONES and base_name in names:
                    variants.setdefault(names[base_name], []).append(emoji)
                    continue
                if any(t in suffix for t in TONES):
                    continue  # mixed-tone combos: skip
            names[name] = emoji
            items[group].append((emoji, name))

    out = sys.stdout
    for g in order:
        out.write(f"@@{g}\n")
        for emoji, name in items[g]:
            out.write(f"{emoji}\t{name}\t{' '.join(variants.get(emoji, []))}\n")


if __name__ == "__main__":
    main(sys.argv[1])
