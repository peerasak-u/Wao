#!/usr/bin/env python3
"""Check files written to GUIDE.md. With no arguments, check every corpus file, including repeats between files."""
import re
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ALLOWED = re.compile(r"[ก-ฺเ-ๅ็-๎A-Za-z ]*")


def key(text):
    return text.replace(" ", "").lower()


def entries(path):
    """Yield (line number, kind, text without structure marks, raw text)."""
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        if path.parent.name == "dialogue":
            kind, _, raw = line.partition("\t")
            yield number, kind, re.sub(r"[\[\]{}|]", "", raw), raw
        elif path.parent.name == "phrases":
            kind, _, phrase = line.partition("\t")
            yield number, kind, phrase, phrase
        elif path.parent.name == "kits":
            kind, raw = line[:1], line[1:].strip()
            yield number, kind, raw.replace("{n}", ""), raw
        else:
            raw = line.strip()
            yield number, path.parent.name, re.sub(r"[\[\]{}|]", "", raw), raw


def check(path, seen):
    problems, openings, counts = [], Counter(), Counter()
    kit, shape = None, Counter()

    def close_kit():
        if kit and not (shape["<"] >= 3 and shape["-"] >= 7 and shape[">"] >= 3):
            problems.append(f"{kit}: needs 4 openings, 9 to 12 items and 5 endings, has {dict(shape)}")

    for number, kind, text, raw in entries(path):
        where = f"{path.name}:{number}"
        counts[kind] += 1
        if path.parent.name == "phrases" and kind not in {"tail", "end"}:
            problems.append(f"{where}: expected tail or end and a tab")
        if kind == "#":
            close_kit()
            kit, shape = where, Counter()
            continue
        shape[kind] += 1
        if path.parent.name == "kits" and kind not in "<->":
            problems.append(f"{where}: starts with {kind!r}, expected one of # < - >")
        bad = sorted(set(ALLOWED.sub("", text)))
        if bad:
            problems.append(f"{where}: remove {' '.join(map(repr, bad))}")
        if len(text) < 2:
            problems.append(f"{where}: empty or too short")
        if path.parent.name == "dialogue":
            if kind == "hard" and raw != text:
                problems.append(f"{where}: non-list must have no markers")
            if kind not in {"explicit", "mixed", "bare", "bullet", "hard"}:
                problems.append(f"{where}: unknown dialogue kind")
            if (kind == "bullet") != ("{" in raw):
                problems.append(f"{where}: bullet markers and kind disagree")
        if path.parent.name == "spoken" or (path.parent.name == "dialogue" and kind != "hard"):
            if not re.fullmatch(r"[^\[\]{}|]*(?:(?:\[[^\[\]{}|]*\]|\{[^\[\]{}|]*\})[^\[\]{}|]+){2,}(?:\|[^\[\]{}|]+)?", raw):
                problems.append(f"{where}: needs two or more marked items, then at most one | before the ending")
            elif "[" in raw and "{" in raw:
                problems.append(f"{where}: mixes [ ] and {{ }}")
        if len(key(text)) >= 8:
            if key(text) in seen:
                problems.append(f"{where}: repeats {seen[key(text)]}")
            seen[key(text)] = where
        openings[kind, text[:5]] += 1
    close_kit()
    for (kind, start), n in openings.most_common():
        if n > max(6, counts[kind] * 0.04) and path.parent.name in {"kits", "plain"}:
            problems.append(f"{path.name}: {n} lines of kind {kind!r} start with {start!r}, vary them")
    return counts, problems


def main():
    paths = [Path(p).resolve() for p in sys.argv[1:]] or sorted([*HERE.glob("*/*.txt"), *HERE.glob("phrases/*.tsv"), *HERE.glob("dialogue/*.tsv")])
    seen, failed, total = {}, False, Counter()
    for path in paths:
        counts, problems = check(path, seen)
        total += counts
        print(f"{path.parent.name}/{path.name}", dict(counts), "OK" if not problems else f"{len(problems)} problems")
        for problem in problems[:40]:
            print("  " + problem)
        failed |= bool(problems)
    if len(paths) > 1:
        print("all files", dict(total))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
