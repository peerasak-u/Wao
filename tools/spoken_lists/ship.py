# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["numpy==2.5.5", "mlx==0.32.5", "pythainlp==5.4.0"]
# ///
"""Puts a run of train.py into the app.

    uv run tools/spoken_lists/ship.py final                 # scores at several thresholds, writes nothing
    uv run tools/spoken_lists/ship.py final --threshold 12  # writes spoken-lists.bin and what SpokenListTests checks

Scores the weights as the app will have them, rounded to whole bytes.
"""
import argparse
import json

import train as t

CORE = t.HERE.parents[1] / "Packages" / "WaoCore"
FILE = CORE / "Sources" / "WaoInference" / "Resources" / "spoken-lists.bin"
READINGS = CORE / "Tests" / "WaoCoreTests" / "Fixtures" / "spoken-lists.jsonl"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("run")
    p.add_argument("--threshold", type=float)
    a = p.parse_args()
    model, sets = t.rounded(t.load(a.run)), t.tests()
    for name, rows in sets.items():
        found = t.read(model, [row[1] for row in rows])
        for threshold in (0, 2, 5, 10, 15, 20, 30) if a.threshold is None else (a.threshold,):
            c = t.tally(rows, found, threshold)
            print(f"{name:14}{threshold:5g}  lists {c['lists']:5}  exact {c['exact']:5}  ending only {c['ending']:4}  wrong {c['wrong']:4}  "
                  f"untouched {c['untouched']:4}  |  not lists {c['plain']:5}  changed {c['false']:3}", flush=True)
    if a.threshold is None:
        return
    t.export(model, a.threshold, FILE)
    rows = sets["generated"][:40] + sets["written"][::20] + sets["qualification"][::9]
    with READINGS.open("w", encoding="utf-8") as out:
        for (_, text, _), (margin, tags) in zip(rows, t.read(model, [row[1] for row in rows])):
            out.write(json.dumps({"text": text, "margin": round(margin, 3), "tags": "".join(map(str, tags))}, ensure_ascii=False) + "\n")
    print(f"{FILE.stat().st_size:,} bytes, {len(rows)} readings")


if __name__ == "__main__":
    main()
