"""Recreate the Poopey challenge transcripts on macOS after building wao-transcribe in release."""
import argparse
import json
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CACHE = ROOT / ".model-cache" / "spoken_lists"
CLI = ROOT / "Packages" / "WaoCore" / ".build" / "release" / "wao-transcribe"


def synthesize(pair):
    name, text = pair
    wav = CACHE / f"{name}.wav"
    aiff = wav.with_suffix(".aiff")
    subprocess.run(["say", "-v", "Kanya", "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, wav], check=True)
    return wav


def prompts(kinds):
    for kind in kinds:
        for i, line in enumerate((HERE / f"{kind}.tsv").read_text().splitlines()):
            text = re.sub(r"[\[\]{}|]", "", line.split("\t")[1])
            yield f"{kind}-{i:03}", text


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--mixed", action="store_true", help="Only the mixed-number challenge")
    mode.add_argument("--blind", action="store_true", help="First independent evaluation prompts")
    mode.add_argument("--fresh", action="store_true", help="Second independent mixed-marker prompts")
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    kinds = ("mixed",) if args.mixed else ("positive", "negative")
    if args.blind:
        kinds = ("blind-positive", "blind-negative")
    if args.fresh:
        kinds = ("fresh",)
    with ThreadPoolExecutor(max_workers=3) as pool:
        files = list(pool.map(synthesize, prompts(kinds)))
    result = subprocess.run([CLI, "--engine", "poopey", *files], cwd=ROOT, text=True, capture_output=True, check=True)
    rows = [json.loads(line) for line in result.stdout.splitlines()]
    output = "poopey-mixed.tsv" if args.mixed else "poopey-all.tsv"
    if args.blind:
        output = "poopey-blind.tsv"
    if args.fresh:
        output = "poopey-fresh.tsv"
    with (CACHE / output).open("w") as out:
        for wav, row in zip(files, rows, strict=True):
            if Path(row["file"]) != wav or not row["text"].strip():
                raise ValueError(wav)
            print(wav.stem, row["text"], sep="\t", file=out)
    print(f"{len(rows)} Poopey transcripts")
