# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["numpy==2.5.5", "mlx==0.32.5", "pythainlp==5.4.0"]
# ///
"""Run an exported list model with the trial Swift decoder without installing it in the app."""
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import train


def compile_trial(folder):
    sources = HERE.parents[2] / "Packages/WaoCore/Sources/WaoInference"
    reader = sources / "SpokenList.swift"
    program = folder / "format"
    subprocess.run(["swiftc", "-O", reader, sources / "SpokenListModel.swift", HERE / "main.swift", "-o", program], check=True)
    return program


def format_rows(program, bundle, thresholds, rows):
    inputs = "".join(json.dumps(text, ensure_ascii=False) + "\n" for _, text, _ in rows)
    result = subprocess.run([program, bundle, *map(str, thresholds)], input=inputs, text=True, stdout=subprocess.PIPE, check=True)
    return [json.loads(line) for line in result.stdout.splitlines()]


def score(rows, outputs):
    counts = dict(lists=0, exact=0, miss=0, wrong=0, ordinary=0, false=0)
    for (_, text, tags), output in zip(rows, outputs, strict=True):
        target = train.render(text, tags)
        if target == text:
            counts["ordinary"] += 1
            counts["false"] += output != text
        else:
            counts["lists"] += 1
            counts["exact" if output == target else "miss" if output == text else "wrong"] += 1
    return counts


def changes(rows, before, after):
    result = {"gained": [], "lost": [], "new_false_edits": [], "fixed_false_edits": []}
    for i, ((_, text, tags), old, new) in enumerate(zip(rows, before, after, strict=True), 1):
        target = train.render(text, tags)
        if (old == target) == (new == target):
            continue
        if target == text:
            key = "new_false_edits" if old == target else "fixed_false_edits"
        else:
            key = "lost" if old == target else "gained"
        result[key].append(i)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run")
    parser.add_argument("--thresholds", type=float, nargs=3, required=True, metavar=("PAIR", "LONGER", "BULLET"))
    parser.add_argument("--data", type=Path, nargs="+", help="Labeled TSV files. Defaults to the existing scorable Poopey examples.")
    parser.add_argument("--baseline", type=Path, help="Frozen JSONL of [input, output] pairs from the previous build.")
    parser.add_argument("--save", type=Path, help="Write new JSONL for repeatable paired comparisons.")
    parser.add_argument("--gate", action="store_true", help="Require 95%% exact, no false edits and no lost cases.")
    args = parser.parse_args()
    if args.gate and not args.baseline:
        parser.error("--gate requires a paired --baseline")
    if args.data:
        rows = [row for path in args.data for row in train.annotated(path)]
        if any(kind == "unscorable" for kind, _, _ in rows):
            parser.error("Cannot score unscorable transcripts. Use a fully labeled set.")
    else:
        rows = [row for group in train.known().values() for row in group]
    if args.baseline:
        pairs = [json.loads(line) for line in args.baseline.read_text().splitlines()]
        if [x for x, _ in pairs] != [x for _, x, _ in rows]:
            parser.error("Baseline texts or order differ from this evaluation")
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        bundle = folder / "model.bundle"
        binary = bundle / "Contents/Resources/spoken-lists.bin"
        binary.parent.mkdir(parents=True)
        train.export(train.rounded(train.load(args.run)), args.thresholds[1], binary)
        if binary.stat().st_size >= 2_000_000:
            parser.error("The candidate must be smaller than 2 MB")
        outputs = format_rows(compile_trial(folder), bundle, args.thresholds, rows)
        report = {"bytes": binary.stat().st_size, **score(rows, outputs)}
        if args.baseline:
            previous = [y for _, y in pairs]
            report["previous"] = score(rows, previous)
            report.update(changes(rows, previous, outputs))
        if args.save:
            with args.save.open("x", encoding="utf-8") as out:
                for (_, text, _), output in zip(rows, outputs, strict=True):
                    print(json.dumps([text, output], ensure_ascii=False), file=out)
        print(json.dumps(report))
        if args.gate and (not report["lists"] or not report["ordinary"] or report["false"]
                          or report["lost"] or report["exact"] * 100 < report["lists"] * 95):
            raise SystemExit(1)


if __name__ == "__main__":
    main()
