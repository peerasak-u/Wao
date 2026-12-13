# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["numpy==2.3.4", "scikit-learn==1.7.2"]
# ///
"""Train and evaluate the same Swift code used by the iOS app."""
import argparse
import json
import subprocess
from collections import Counter

import numpy as np
from sklearn.linear_model import LogisticRegression

from experiment import HERE, OUT, Example, detect, parse, render, score
from generate import rows

SWIFT = HERE.parents[1] / "Packages/WaoCore/Sources/WaoInference"
WORK = OUT / "mobile"
REGRESSION = ("positive", "negative", "mixed", "blind-positive", "blind-negative", "fresh", "audit")


def compile_detector():
    WORK.mkdir(parents=True, exist_ok=True)
    binary = WORK / "list-detector"
    subprocess.run(["swiftc", "-O", SWIFT / "SpokenList.swift", SWIFT / "SpokenListModel.swift",
                    HERE / "main.swift", "-o", binary], check=True)
    return binary


def run(binary, texts, features=False):
    result = subprocess.run([binary] + (["--features"] if features else []),
                            input="".join(t + "\n" for t in texts), text=True, capture_output=True, check=True)
    predictions = [json.loads(line) for line in result.stdout.splitlines()]
    if len(predictions) != len(texts):
        raise ValueError("Swift detector did not return one prediction per input")
    return predictions


def read_cases(*names):
    cases = []
    for name in names:
        for line in (HERE / f"{name}.tsv").read_text().splitlines():
            group, annotated = line.split("\t")
            if group == "unscorable":
                cases.append((group, annotated, None))
            else:
                x = parse(group, annotated)
                cases.append((group, x.text, render(x.text, x.gold)))
    keys = {text.replace(" ", "") for _, text, _ in cases}
    if len(keys) != len(cases):
        raise ValueError(f"Duplicate prompt in {names}")
    return cases


def measure(cases, results, path=None):
    summary = Counter()
    records = []
    for (group, raw, gold), output in zip(cases, results, strict=True):
        if gold is None:
            status = "lost"
            if output != raw:
                summary["changed_lost"] += 1
        elif raw == gold:
            status = "unchanged" if raw == output else "false"
        elif output == gold:
            status = "exact"
            summary[group] += 1
        else:
            status = "miss" if output == raw else "wrong"
        summary[status] += 1
        records.append(dict(status=status, input=raw, expected=gold, actual=output))
    if path:
        path.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in records))
    summary["processed"] = len(records)
    summary["errors"] = sum(summary[k] for k in ("false", "wrong", "miss", "lost"))
    return summary


def qualification():
    source = read_cases("qualification")
    cases = read_cases("poopey-qualification")
    if len(cases) != 180 or len(source) != len(cases):
        raise ValueError("Expected 100 lists and 80 non-lists")
    previous = read_cases(*REGRESSION) + read_cases(*("poopey-" + n for n in REGRESSION))
    seen = {text.replace(" ", "") for _, text, _ in previous}
    for i, ((group, raw, gold), (asr_group, text, _)) in enumerate(zip(source, cases, strict=True)):
        expected = "numbered" if i < 80 else "bullet" if i < 100 else "hard"
        if group != expected or (raw != gold) != (i < 100):
            raise ValueError(f"Unexpected source label at row {i + 1}")
        if asr_group != group and not (i < 100 and asr_group == "unscorable"):
            raise ValueError(f"Unexpected ASR label at row {i + 1}")
        if raw.replace(" ", "") in seen or text.replace(" ", "") in seen:
            raise ValueError(f"Overlap with an earlier evaluation at row {i + 1}")
    return cases


def report(name, cases, outputs):
    counts = measure(cases, outputs, WORK / f"{name}.jsonl")
    total = sum(counts[k] for k in ("exact", "miss", "wrong", "lost"))
    negatives = counts["false"] + counts["unchanged"]
    print(name, counts)
    if total:
        print(f"Exact lists {counts['exact']}/{total} ({counts['exact'] / total:.1%})")
    if negatives:
        print(f"False edits {counts['false']}/{negatives}")
    return counts


def dataset(binary, split, seed, blocked):
    examples = [parse(*row) for row in rows(split, seed)]
    texts = [x.text for x in examples]
    keys = {t.replace(" ", "") for t in texts}
    if len(keys) != len(texts) or blocked & keys:
        raise ValueError("Training, development or evaluation data overlap")
    blocked.update(keys)
    proposals = run(binary, texts, features=True)
    data = [(p["features"], p["text"] == render(x.text, x.gold), not x.gold)
            for p, x in zip(proposals, examples, strict=True) if p["features"]]
    return tuple(map(np.asarray, zip(*data)))


def calibrate(model, dev):
    features, exact, negative = dev
    logits = features @ model["coefficients"] + model["intercept"]
    cutoff = max(0., float(logits[negative].max()) + 0.01)
    keep = logits >= cutoff
    print("dev proposals", len(exact), "exact", int(sum(keep & exact)),
          "wrong", int(sum(keep & ~exact & ~negative)), "false", int(sum(keep & negative)),
          "exact with no wrong outputs", int(sum(logits > logits[~exact].max())), flush=True)
    return dict(intercept=model["intercept"] - cutoff, coefficients=model["coefficients"])


def fit(binary, seed, blocked):
    seen = blocked.copy()
    features, exact, negative = dataset(binary, "train", seed, seen)
    dev = dataset(binary, "dev", seed, seen)
    model = LogisticRegression(solver="liblinear", random_state=0, max_iter=300)
    model.fit(features, exact, sample_weight=np.where(negative, 5., np.where(exact, 1., 0.2)))
    return dict(intercept=float(model.intercept_[0]), coefficients=list(model.coef_[0])), dev


def evaluate(binary, cases, model, path):
    preds = run(binary, [t for _, t, _ in cases], features=True)
    def choose(raw, p):
        if not p["features"]:
            return raw
        score = model["intercept"] + np.dot(p["features"], model["coefficients"])
        return p["text"] if score >= 0 else raw
    outputs = [choose(row[1], p) for row, p in zip(cases, preds, strict=True)]
    return measure(cases, outputs, path)


def export(model):
    source = "// Generated by tools/spoken_lists/mobile.py from the training and development splits.\n"
    source += "enum SpokenListModel {\n"
    source += f'    static let intercept = {model["intercept"]:.12g}\n'
    source += "    static let coefficients: [Double] = [\n"
    values = [f"{v:.12g}" for v in model["coefficients"]]
    for i in range(0, len(values), 5):
        source += "        " + ", ".join(values[i:i+5]) + ",\n"
    source += "    ]\n}\n"
    (SWIFT / "SpokenListModel.swift").write_text(source)


def compare(binary, cases):
    proposals = run(binary, [t for _, t, _ in cases], features=True)
    print("without classifier", measure(cases, [p["text"] for p in proposals]))
    examples = [Example(group, text, []) for group, text, _ in cases]
    for seed in range(5):
        folder = OUT / str(seed)
        thresholds = json.loads((folder / "thresholds.json").read_text())
        scored = score(examples, folder / "weights.npz")
        predictions = [render(row[0].text, detect(*row, thresholds)) for row in scored]
        print("prototype", seed, measure(cases, predictions))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train", type=int, choices=range(1, 6))
    parser.add_argument("--export", action="store_true")
    evaluation = parser.add_mutually_exclusive_group()
    for name in ("blind", "fresh", "audit", "regression", "qualification"):
        evaluation.add_argument("--" + name, action="store_const", const=name, dest="dataset")
    parser.add_argument("--compare", action="store_true", help="Compare proposals and five saved experiment.py fits")
    parser.add_argument("--require-target", action="store_true",
                        help="Fail unless qualification has at least 95 exact lists and zero false edits")
    args = parser.parse_args()
    if args.require_target and args.dataset != "qualification":
        parser.error("Use --require-target with --qualification")
    if args.export and args.train != 5:
        parser.error("Use --train 5 --export to generate the app model")
    if args.dataset and (args.train or args.export):
        parser.error("Evaluate the frozen Swift model separately")
    tests = {"broad": read_cases("poopey-positive", "poopey-negative"), "mixed": read_cases("poopey-mixed"),
             "written": read_cases("positive", "negative", "mixed")}
    if args.dataset == "blind":
        tests = {"blind": read_cases("poopey-blind-positive", "poopey-blind-negative")}
    elif args.dataset == "regression":
        tests = {"regression": read_cases(*("poopey-" + n for n in REGRESSION))}
    elif args.dataset == "qualification":
        tests = {"qualification": qualification()}
    elif args.dataset:
        tests = {args.dataset: read_cases("poopey-" + args.dataset)}
    binary = compile_detector()
    if args.train:
        held_out = read_cases("blind-positive", "blind-negative") + read_cases("poopey-blind-positive", "poopey-blind-negative")
        for name in ("fresh", "audit", "qualification"):
            held_out += read_cases(name) + read_cases("poopey-" + name)
        blocked = {t.replace(" ", "") for group in [*tests.values(), held_out] for _, t, _ in group}
        trials, validations = [], []
        for seed in range(args.train):
            raw_model, dev = fit(binary, seed, blocked)
            validations.append(dev)
            model = calibrate(raw_model, dev)
            results = {name: evaluate(binary, cases, model, WORK / f"{seed}-{name}.jsonl")
                       for name, cases in tests.items()}
            trials.append(dict(seed=seed, model=raw_model, calibrated=model["intercept"], results=results))
            print(seed, results, flush=True)
        (WORK / "trials.json").write_text(json.dumps(trials, indent=2) + "\n")
    if args.export:
        pooled = tuple(np.concatenate(cols) for cols in zip(*validations))
        combined = {k: np.median([trial["model"][k] for trial in trials], axis=0)
                    for k in ("coefficients", "intercept")}
        export(calibrate(combined, pooled))
        binary = compile_detector()
    for name, cases in tests.items():
        results = run(binary, [t for _, t, _ in cases])
        outputs = [p["text"] for p in results]
        counts = report(name, cases, outputs)
        if args.dataset == "qualification":
            for start, label in enumerate(("bare last", "bare middle", "bare after first", "explicit", "bullets")):
                part = slice(20 * start, 20 * (start + 1))
                print(label, measure(cases[part], outputs[part]))
        elif args.dataset in ("blind", "fresh", "audit"):
            mixed = slice(40, 60) if args.dataset == "blind" else slice(0, 36)
            print("mixed subset", measure(cases[mixed], outputs[mixed]))
        if args.compare:
            compare(binary, cases)
        if args.require_target and (counts["exact"] < 95 or counts["false"]):
            raise SystemExit("Target missed. Require 95/100 exact lists and 0/80 false edits.")


if __name__ == "__main__":
    main()
