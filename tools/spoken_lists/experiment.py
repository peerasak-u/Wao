# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["numpy==2.3.4", "scikit-learn==1.7.2"]
# ///
"""Run with uv run tools/spoken_lists/experiment.py. All outputs stay in .model-cache."""
import argparse
import json
import re
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import NamedTuple

import numpy as np
from scipy.special import expit
from sklearn.feature_extraction import FeatureHasher
from sklearn.linear_model import LogisticRegression

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1] / ".model-cache" / "spoken_lists"


class Span(NamedTuple):
    start: int
    stop: int
    kind: str


@dataclass
class Example:
    group: str
    text: str
    gold: list[Span]


def parse(group, annotated):
    text = ""
    gold = []
    pos = 0
    for m in re.finditer(r"\[([^\[\]{}|]+)\]|\{([^\[\]{}|]*)\}|\|", annotated):
        text += annotated[pos:m.start()]
        kind = {"[": "number", "{": "bullet", "|": "end"}[m[0][0]]
        marker = m[1] or m[2] or ""
        gold.append(Span(len(text), len(text) + len(marker), kind))
        text += marker
        pos = m.end()
    text += annotated[pos:]
    if not text.strip() or re.search(r"[\[\]{}|\t\r\n]", text):
        raise ValueError(annotated)
    groups = {"disfluent", "plain", "hard"}
    if gold:
        items = gold[:-1] if gold[-1].kind == "end" else gold
        if len(items) < 2 or {s.kind for s in items} not in ({"number"}, {"bullet"}):
            raise ValueError(annotated)
        groups = {"disfluent", "numbered" if items[0].kind == "number" else "bullet"}
        for s, stop in zip(gold, [s.start for s in gold[1:]] + [len(text)]):
            if not text[s.stop:stop].strip():
                raise ValueError(annotated)
    if group not in groups:
        raise ValueError((group, annotated))
    return Example(group, text, gold)


def render(text, spans):
    if not spans:
        return text
    lines = [text[:spans[0].start].strip()]
    for i, s in enumerate(spans):
        stop = spans[i + 1].start if i + 1 < len(spans) else len(text)
        prefix = {"number": f"{i + 1}. ", "bullet": "• ", "end": ""}[s.kind]
        lines.append(prefix + text[s.stop:stop].strip())
    return "\n".join(line for line in lines if line)


NUMBERS = "หนึ่ง สอง สาม สี่ ห้า หก เจ็ด แปด เก้า สิบ".split()
ORDINAL = {word: i + 1 for i, word in enumerate(NUMBERS)}
ORDINAL.update(แรก=1, นึง=1, หนึง=1, นึ่ง=1, แรกสุด=1)
MATCH = re.compile(
    r"(?:ขั้นตอน|หัวข้อ|ข้อ|ประการ|ประเด็น|ขั้น|อย่าง|เรื่อง|อัน|ลำดับ|รายการ|อันดับ)\s*(?:ที่\s*)?"
    r"(?P<ordinal>แรกสุด|แรก|นึง|หนึง|นึ่ง|" + "|".join(NUMBERS) + r"|\d+|ถัดไป|ต่อไป|ต่อมา|สุดท้าย)"
    r"|(?P<next>ถัดมา|ถัดไป|ต่อมา|สุดท้าย)"
    r"|(?P<bullet>ขีดกลาง|ขีดหน้า|ขีด|บูลเล็ต|บูลเลต|จุดดำ|bullet)"
    r"|(?P<end>ขอบคุณ|ฝากด้วย|ฝากไว้|เท่านี้|แค่นี้|หมดแล้ว|ลองทำดู|เดี๋ยวผม|เดี๋ยวพรุ่งนี้|ประมาณนี้|ตามนี้|จบรายการ)",
    re.IGNORECASE,
)


BARE = re.compile(r"\d+|" + "|".join(NUMBERS[1:]))
BEFORE_VALUE = re.compile(
    r"(?:ที่|ลำดับ|หมายเลข|เบอร์|เวลา|บ่าย|ตี|ทุ่ม|เที่ยง|อีก|ถึง|ละ|ชั้น|ห้อง|ซอย|"
    r"สิบ|(?<!เรียบ)ร้อย|พัน|หมื่น|แสน|ล้าน|จุด|จำนวน|บท|เวอร์ชัน|รุ่น|จาก|\d[.,:/-])$"
)
AFTER_VALUE = re.compile(
    r"(?:สิบ|ร้อย|พัน|หมื่น|แสน|ล้าน|บาท|สตางค์|เปอร์เซ็นต์|โมง|ทุ่ม|นาฬิกา|เดือน|นาที|ชั่วโมง|วินาที|วัน|"
    r"ปี|สัปดาห์|อาทิตย์|ครั้ง|รอบ|คะแนน|จุด|ฟอง|แผง|ขวด|คน|ใบ|เล่ม|แผ่น|แก้ว|กล่อง|ถุง|ชุด|ชิ้?น|อัน|"
    r"ตัว|เครื่อง|กิโล|โล(?!ด)|เมตร|ลิตร|คู่|แพ็ก|กลุ่ม|แห่ง|ราย|ข้อ|คืน|หน้า|%|[.,:/-]\d)"
)
COUNT = re.compile(r"(?:\d|" + "|".join(NUMBERS) + r"|ร้อย|พัน)\s*$")


def ordinal(text, span):
    match = MATCH.match(text, span.start)
    word = match["ordinal"] if match else text[span.start:span.stop]
    if word and word.isdecimal():
        return int(word) if len(word) <= 3 else -1
    return ORDINAL.get(word)


def bare_between(text, start, stop, expected, limit):
    # A spoken quantity can have the exact number we expect. Never consume its unit.
    for m in BARE.finditer(text, start, stop):
        if limit is not None and expected >= limit:
            return
        span = Span(m.start(), m.end(), "number")
        if ordinal(text, span) != expected:
            continue
        left = text[start:m.start()].rstrip()
        right = text[m.end():stop].lstrip()
        if not left or not right or BEFORE_VALUE.search(left) or AFTER_VALUE.match(right):
            continue
        if m[0] == "สาม" and right.startswith(("ารถ", "ี", "ัญ", "เหลี่ยม", "ัคคี")):
            continue
        yield span
        expected += 1
        start = m.end()


def explicit_candidates(text):
    for m in MATCH.finditer(text):
        if m["end"]:
            yield Span(m.start(), m.start(), "end")
        else:
            yield Span(m.start(), m.end(), "bullet" if m["bullet"] else "number")


def candidates(text):
    spans = list(explicit_candidates(text))
    anchors = [s for s in spans if s.kind == "number" and text.startswith("ข้อ", s.start)]
    if len(anchors) < 2 or ordinal(text, anchors[0]) != 1:
        yield from spans
        return
    # In "ข้อแรก...สองซื้อสิบอย่างสามจ่ายเงิน", อย่าง belongs to the preceding quantity.
    spans = [s for s in spans if not (text.startswith(("อย่าง", "อัน", "เรื่อง", "รายการ"), s.start)
             and COUNT.search(text[:s.start]))]
    position = 0
    for i, current in enumerate(spans):
        yield current
        if current.kind != "number":
            continue
        position += 1
        word = text[current.start:current.stop]
        if not word.startswith("ข้อ") or word.endswith("สุดท้าย"):
            continue
        following = spans[i + 1] if i + 1 < len(spans) else None
        stop = following.start if following else len(text)
        limit = ordinal(text, following) if following and following.kind == "number" else None
        for bare in bare_between(text, current.stop, stop, position + 1, limit):
            yield bare
            position += 1


def ordered(text, items):
    if len({s.kind for s in items}) != 1:
        return False
    for i, s in enumerate(items, 1):
        if re.search(r"(?:ตาม|อ้างถึง|อ่าน|ดู|ตอบ|เปรียบเทียบ|กับ|และ|เทียบกับ|ยกเว้น|ข้อสอบ|เฉลย|โจทย์|ทบทวน)\s*$", text[:s.start]):
            return False
        if text[s.stop:].lstrip().startswith(("ของ", "กับ", "และ", "หรือ", "ในสัญญา")):
            return False
        if s.kind == "bullet":
            continue
        n = ordinal(text, s)
        if n is None:
            if i == 1 or ("สุดท้าย" in text[s.start:s.stop] and i < len(items)):
                return False
        elif n != i:
            return False
    return True


def decide(text, spans, scores, threshold, sequence=True):
    items = [s for s, p in zip(spans, scores) if s.kind != "end" and p >= threshold]
    if len(items) < 2 or (sequence and not ordered(text, items)):
        return []
    for s, p in zip(spans, scores):
        if s.kind == "end" and p >= threshold and s.start > items[-1].stop:
            items.append(s)
            break
    stops = [s.start for s in items[1:]] + [len(text)]
    if any(not text[s.stop:stop].strip() for s, stop in zip(items, stops)):
        return []
    return items


def whole_list(text, spans, scores, threshold):
    # Filtering individual markers can silently merge the last item into the one before it.
    item_scores = [p for s, p in zip(spans, scores) if s.kind != "end"]
    if len(item_scores) < 2 or sum(item_scores) / len(item_scores) < threshold:
        return []
    return decide(text, spans, scores, 0)


def features(text, spans, i):
    s = spans[i]
    left = text[:s.start].rstrip()
    right = text[s.stop:].lstrip()
    yield s.kind
    yield "mark=" + text[s.start:s.stop].replace(" ", "")
    yield "starts=" + str(not left)
    yield "first=" + str(i == 0)
    yield "more=" + str(i + 1 < len(spans))
    yield "intro=" + str("ดังนี้" in text[:s.start])
    if s.kind == "number":
        items = [a for a in spans if a.kind == "number"]
        yield "sequence=" + str(ordered(text, items))
        yield "length=" + str(min(len(items), 4))
        yield "bare=" + str(any(not MATCH.match(text, a.start) for a in items))
        yield "last=" + str(text[items[-1].start:items[-1].stop].endswith("สุดท้าย"))
    for side, ctx in (("l", left[-18:][::-1]), ("r", right[:18])):
        for n in range(2, 6):
            for j in range(len(ctx) - n + 1):
                yield side + ("=" if j == 0 else "~") + ctx[j:j+n]


HASHER = FeatureHasher(n_features=65536, input_type="string")


ACTION = re.compile(
    r"(?:อย่าลืม|ให้|ต้อง|ห้าม|ช่วย|เปิด|ปิด|กด|เช็ก|เช็ค|ตรวจ|แก้|ส่ง|ทำ|กรอก|เลือก|ตั้ง|จัด|"
    r"ซื้อ|จ่าย|เก็บ|เตรียม|นัด|โทร|จอง|รับ|ไป|กลับ|อ่าน|เขียน|กิน|ล้าง|เปลี่ยน|วาง|ลอง|เพิ่ม|ลด)"
)


def intent_features(text, items):
    yield "number=" + str(min(len(items), 4))
    yield "atStart=" + str(items[0].start == 0)
    yield "final=" + str("สุดท้าย" in text[items[-1].start:items[-1].stop])
    yield "isBare=" + str(any(not MATCH.match(text, s.start) for s in items))
    starts = [text[s.stop:].lstrip() for s in items]
    yield "actions=" + str(min(2, sum(bool(ACTION.match(start)) for start in starts)))
    yield "parallel=" + str(len({start[:3] for start in starts}) == 1)
    for s in items:
        left = text[:s.start].replace(" ", "")
        right = text[s.stop:].replace(" ", "")
        for n in range(2, 8):
            yield "left=" + left[-n:]
            yield "right=" + right[:n]
            yield "end=" + text[-n:]


def anchored(examples, spans):
    for i, (x, ss) in enumerate(zip(examples, spans)):
        items = [s for s in ss if s.kind == "number"]
        if sum(x.text.startswith("ข้อ", s.start) for s in items) >= 2:
            yield i, items


def matrix(examples, spans, groups):
    for x, ss in zip(examples, spans):
        for i in range(len(ss)):
            yield features(x.text, ss, i)
    for i, items in groups:
        yield intent_features(examples[i].text, items)


def train(examples, path):
    spans = [list(candidates(x.text)) for x in examples]
    groups = list(anchored(examples, spans))
    y = [s in x.gold for x, ss in zip(examples, spans) for s in ss]
    y.extend(bool(examples[i].gold) for i, _ in groups)
    model = LogisticRegression(solver="liblinear", random_state=0, max_iter=300)
    model.fit(HASHER.transform(matrix(examples, spans, groups)), y)
    weights = model.coef_[0]
    scale = abs(weights).max() / 127
    quantized = np.rint(weights / scale).astype("i1")
    np.savez(path, weights=quantized, scale=scale, bias=model.intercept_[0])


def score(examples, path):
    spans = [list(candidates(x.text)) for x in examples]
    if not any(spans):
        return [(x, [], [], None) for x in examples]
    groups = list(anchored(examples, spans))
    with np.load(path) as model:
        inputs = HASHER.transform(matrix(examples, spans, groups))
        scores = expit(inputs @ (model["weights"] * model["scale"]) + model["bias"])
    offsets = np.cumsum([0] + [len(ss) for ss in spans])
    intent = {i: p for (i, _), p in zip(groups, scores[offsets[-1]:], strict=True)}
    return [(x, ss, scores[offsets[i]:offsets[i+1]], intent.get(i)) for i, (x, ss) in enumerate(zip(examples, spans))]


def detect(x, ss, ps, intent, thresholds):
    if intent is None:
        return whole_list(x.text, ss, ps, thresholds["whole"])
    key = "final" if "ข้อสุดท้าย" in x.text else "intent"
    return decide(x.text, ss, ps, 0) if intent >= thresholds[key] else []


def calibrate(dev, detector):
    # Prefer no false edits, then the most fully correct lists. Break ties conservatively.
    def quality(t):
        guesses = [(x.gold, detector(x.text, ss, ps, t)) for x, ss, ps in dev]
        false = sum(bool(pred) and not gold for gold, pred in guesses)
        exact = sum(bool(gold) and gold == pred for gold, pred in guesses)
        return -false, exact, t
    return max([0.25, 0.5, 0.75, 0.9, 0.95, 0.99], key=quality)


def challenge():
    cases = []
    for name in ("positive", "negative"):
        for line in (HERE / (name + ".tsv")).read_text().splitlines():
            x = parse(*line.split("\t"))
            if bool(x.gold) != (name == "positive"):
                raise ValueError(line)
            cases.append(x)
    return cases


def speech_challenge(engine, sources):
    cases = []
    lost = []
    names = ["poopey-positive", "poopey-negative"] if engine == "poopey" else [engine]
    lines = [line for name in names for line in (HERE / f"{name}.tsv").read_text().splitlines()]
    for i, (line, source) in enumerate(zip(lines, sources, strict=True)):
        group, text = line.split("\t")
        if group == "unscorable":
            if not source.gold or not text or re.search(r"[\[\]{}|]", text):
                raise ValueError(line)
            lost.append(i + 1)
            cases.append(Example(group, text, []))
        else:
            x = parse(group, text)
            if group != source.group or [s.kind for s in x.gold] != [s.kind for s in source.gold]:
                raise ValueError(f"{engine} row {i + 1} differs from source list structure")
            cases.append(x)
    print(engine, Counter(x.group for x in cases), "Unscorable rows", lost)
    return cases


def evaluate(scored, thresholds, path):
    counts = {name: Counter() for name in ("regex", "rules", "linear", "whole", "intent")}
    with path.open("w") as f:
        for x, ss, ps, intent in scored:
            ones = [1] * len(ss)
            guesses = {
                "regex": decide(x.text, ss, ones, 0, sequence=False),
                "rules": decide(x.text, ss, ones, 0),
                "linear": decide(x.text, ss, ps, thresholds["linear"]),
                "whole": whole_list(x.text, ss, ps, thresholds["whole"]),
                "intent": detect(x, ss, ps, intent, thresholds),
            }
            for method, spans in guesses.items():
                c = counts[method]
                if x.group == "unscorable":
                    c["lost"] += 1
                elif not x.gold:
                    c["false" if spans else "unchanged"] += 1
                else:
                    c["exact" if spans == x.gold else "wrong" if spans else "miss"] += 1
                    if spans == x.gold:
                        c[x.group] += 1
            result = {"input": x.text, "group": x.group, "gold": x.gold, **guesses}
            f.write(json.dumps(result, ensure_ascii=False) + "\n")
    return counts


def run(seed, challenges):
    from generate import rows

    folder = OUT / str(seed)
    folder.mkdir(parents=True, exist_ok=True)
    seen = set()
    splits = {}
    for split in ("train", "dev"):
        data = list(rows(split, seed))
        splits[split] = [parse(*row) for row in data]
        if seed == 0:
            (folder / (split + ".tsv")).write_text("".join(f"{g}\t{t}\n" for g, t in data))
    for split, examples in splits.items():
        keys = {x.text.replace(" ", "") for x in examples}
        if len(keys) != len(examples) or seen & keys:
            raise ValueError(f"Duplicate transcripts in {split} or across splits")
        seen.update(keys)
    for holdout in challenges.values():
        keys = {x.text.replace(" ", "") for x in holdout}
        if len(keys) != len(holdout) or seen & keys:
            raise ValueError("Duplicate or leaked challenge transcript")
    path = folder / "weights.npz"
    train(splits["train"], path)
    scored = score(splits["dev"], path)
    dev = [(x, ss, ps) for x, ss, ps, _ in scored]
    anchored_dev = [(x, ss, [p] * len(ss)) for x, ss, _, p in scored if p is not None]
    # ข้อสุดท้าย closes a list without confirming its length, unlike an explicit ordinal.
    final_dev = [row for row in anchored_dev if "ข้อสุดท้าย" in row[0].text]
    thresholds = {"linear": calibrate(dev, decide), "whole": calibrate(dev, whole_list),
                  "intent": calibrate(anchored_dev, decide), "final": calibrate(final_dev, decide)}
    (folder / "thresholds.json").write_text(json.dumps(thresholds) + "\n")
    results = {}
    for name, holdout in challenges.items():
        results[name] = evaluate(score(holdout, path), thresholds, folder / f"{name}.jsonl")
    print(seed, path.stat().st_size, thresholds, results["poopey-mixed"], flush=True)
    return dict(seed=seed, bytes=path.stat().st_size, thresholds=thresholds, **results)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, choices=range(1, 6), default=1)
    parser.add_argument("--text", help="Use the saved seed 0 model on one transcript")
    args = parser.parse_args()
    if args.text is not None:
        folder = OUT / "0"
        thresholds = json.loads((folder / "thresholds.json").read_text())
        [result] = score([Example("", args.text, [])], folder / "weights.npz")
        print(render(args.text, detect(*result, thresholds)))
    else:
        test = challenge()
        positives = [x for x in test if x.gold]
        negatives = [x for x in test if not x.gold]
        mixed = [parse(*line.split("\t")) for line in (HERE / "mixed.tsv").read_text().splitlines()]
        challenges = {
            "poopey": speech_challenge("poopey", test),
            "poopey-mixed": speech_challenge("poopey-mixed", mixed),
            "mixed": mixed,
            "source": test,
            "typhoon": speech_challenge("typhoon", negatives[::7] + positives[::4]),
        }
        for name, cases in challenges.items():
            possible = Counter(x.group for x in cases if x.gold and set(x.gold).issubset(candidates(x.text)))
            print(name, "all gold spans proposed", possible)
        report = [run(seed, challenges) for seed in range(args.runs)]
        (OUT / "report.json").write_text(json.dumps(report, indent=2) + "\n")
