# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["numpy==2.5.5", "pyarrow==21.0.0", "fsspec==2025.7.0", "aiohttp==3.12.15", "requests==2.32.4", "pythainlp==5.4.0"]
# ///
"""Thai as people write it on the web, reshaped to look spoken. Only training reads it; none of it is in the repository.

    uv run tools/spoken_lists/web.py    # a few hundred megabytes of FineWeb-2 (ODC-BY 1.0), about ten minutes

Writes to .model-cache/spoken_lists/web:

- stream.npy, one long text as character ids (train.py). The high bit marks characters the writer put a space or a new
  line in front of. The network first learns Thai from it, by filling in missing letters and finding those breaks.
- lists.jsonl, the numbered and bulleted lists among the pages: [line before, [items], line after].
- talk.txt, single sentences that sound like speech.
"""
import json
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from generate import HANGING, MENTION, NUMBERS, THAI, WEB, encode  # noqa: E402

SOURCE = "https://huggingface.co/datasets/HuggingFaceFW/fineweb-2/resolve/main/data/tha_Thai/train/{}.parquet"
FILES = [f"{a:03}_{b:05}" for a in range(5) for b in range(2)]
GROUPS = 32  # of a thousand pages, from each file

PLACES = ["", "สิบ", "ร้อย", "พัน", "หมื่น", "แสน"]
TWICE = re.compile(
    "(หลาย|ต่าง|จริง|มาก|ดี|เล็ก|ใหญ่|เรื่อย|บ่อย|อื่น|สวย|คน|วัน|เด็ก|เพื่อน|พี่|น้อง|สั้น|ยาว|ง่าย|ช้า|เร็ว|เบา|แรง|ใกล้|ไกล|นาน|เก่า|ใหม่|บาง|"
    "หนา|เฉย|แบบนี้|อย่างนี้|พวก|ชัด|กลม|เต็ม|หมด|ครั้ง|นี้|พอ|จะ|ไป|มา|อยู่|อัน|เขียว|แดง|หวาน|เย็น|ร้อน|ถูก|แพง|ทุก|นิด|หน่อย|งง|สนุก) ?ๆ ?")
BREAK = re.compile(rf"(?<=[{THAI}]) +(?=[{THAI}])")
SPEECH = re.compile("ครับ|ค่ะ|คะ|นะ|เลย|อะ|อ่ะ|ล่ะ|จ้า|จ้ะ|ผม|หนู|เรา|พี่|แม่|เดี๋ยว|แล้วก็|ใช่ไหม|มั้ย|ไหม|เนอะ|แหละ")
SPAM = re.compile("สล็อต|บาคาร่า|คาสิโน|แทงบอล|แทงหวย|เครดิตฟรี|เครดิต ฟรี|พนัน|เดิมพัน|ฝากถอน|ฝาก-ถอน|เว็บตรง|หนังโป๊|หนังเอ็กซ์|slot|casino|ufabet|xxx", re.I)
ITEM = re.compile(r"\s*(?:(\d{1,2})\s*[.)](?!\d)|[-–•*·●▪✓])\s*(\S.*)")


def count(number):
    """2490 as สองพันสี่ร้อยเก้าสิบ."""
    if len(number) > 6 or number[0] == "0" and len(number) > 1:
        return "".join(NUMBERS[int(d)] for d in number)
    out = ""
    for i, digit in enumerate(number):
        place, d = len(number) - 1 - i, int(digit)
        if d:
            word = "ยี่" if d == 2 and place == 1 else "" if d == 1 and place == 1 else "เอ็ด" if d == 1 and place == 0 and len(number) > 1 else NUMBERS[d]
            out += word + PLACES[place]
    return out or NUMBERS[0]


def said(line):
    """A written line the way it might be read out, single spaces where the writer paused; '' when it can't be."""
    if re.search(rf"https?:|www\.|@|\.com|\d{{7}}| [{HANGING}]", line):  # the last is a broken PDF
        return ""
    line = re.sub(r"(\d),(?=\d{3})", r"\1", line).replace("เเ", "แ").replace("ํา", "ำ")
    line = re.sub(" ?ๆ ?|ฯ", "", TWICE.sub(r"\1\1", line)).replace("%", "เปอร์เซ็นต์")
    line = re.sub(r" ?(\d+)\.(\d{1,2})(?!\d) ?", lambda m: count(m[1]) + "จุด" + "".join(NUMBERS[int(d)] for d in m[2]), line)
    line = re.sub(r" ?(\d+) ?", lambda m: count(m[1]), line)
    line = re.sub(r"(.)\1{3,}", r"\1", re.sub(r"\([^)]*\)", " ", line))
    line = re.sub(r"\s+", " ", re.sub(rf"[^{THAI}A-Za-z ]+", " ", line)).strip()
    return line if sum("ก" <= c <= "๎" for c in line) >= .7 * len(line.replace(" ", "")) else ""


def marked(page):
    """Character ids, with the high bit on the first one after a pause."""
    parts = BREAK.split(page)
    out = np.array(encode("".join(parts)), np.uint8)
    out[np.cumsum([0] + [len(part) for part in parts[:-1]])] |= 128
    return out


def short(line, most):
    """The first clauses of a line."""
    while len(line) > most and " " in line:
        line = line[: line.rindex(" ", 0, most + 1)] if " " in line[: most + 1] else ""
    return line if len(line) <= most else ""


def lists(lines):
    """Runs of at least two item lines: numbered 1, 2, 3 ... or all with the same sign."""
    at = 0
    while at < len(lines):
        first = ITEM.fullmatch(lines[at])
        run = []
        if first and first[1] in (None, "1"):
            sign = lines[at].strip()[0]
            for k, line in enumerate(lines[at:], 1):
                m = ITEM.fullmatch(line)
                if not m or (m[1] != str(k) if first[1] else line.strip()[0] != sign):
                    break
                run.append(short(said(m[2]), 120))
        if 2 <= len(run) <= 12 and all(len(item) >= 4 for item in run):
            before = said(lines[at - 1]) if at else ""
            after = said(lines[at + len(run)]) if at + len(run) < len(lines) and not ITEM.fullmatch(lines[at + len(run)]) else ""
            yield before if len(before) <= 120 else before[len(before) - 120:].partition(" ")[2], run, short(after, 110)
        at += max(1, len(run))


def pages(job):
    """The three kinds of material in one group of pages."""
    import fsspec
    import pyarrow.parquet as pq
    name, group = job
    with fsspec.open(SOURCE.format(name), "rb", block_size=2**22) as f:
        texts = pq.ParquetFile(f).read_row_group(group, columns=["text"])["text"].to_pylist()
    stream, found, talk = [], [], []
    for text in texts:
        if len(SPAM.findall(text)) > 1:
            continue
        lines = [line for line in text.split("\n") if line.strip()]
        found += lists(lines)
        spoken = [(line, raw) for raw in lines if len(line := said(raw)) >= 12]
        page = " ".join(line for line, _ in spoken)
        talky = len(SPEECH.findall(page)) * 1000 > 6 * len(page)
        if page and (talky or len(stream) % 3 == 0):  # whatever sounds like talk, and some of the rest
            stream.append(marked(page))
        if talky:
            talk += [line for line, raw in spoken if len(line) <= 200 and len(SPEECH.findall(line)) > 1 and len(MENTION.findall(raw)) < 2][:6]
    return np.concatenate(stream) if stream else np.zeros(0, np.uint8), found, talk


def main():
    WEB.mkdir(parents=True, exist_ok=True)
    jobs = [(name, 7 + 70 * k) for k in range(GROUPS) for name in FILES]
    parts, size = [], 0
    with ProcessPoolExecutor(4) as pool, (WEB / "lists.jsonl").open("w", encoding="utf-8") as listed, (WEB / "talk.txt").open("w", encoding="utf-8") as talked:
        for done, (stream, found, talk) in enumerate(pool.map(pages, jobs), 1):
            parts.append(stream)
            size += len(stream)
            listed.writelines(json.dumps(row, ensure_ascii=False) + "\n" for row in found)
            talked.writelines(line + "\n" for line in talk)
            if done % 10 == 0:
                print(f"{done}/{len(jobs)}: {size:,} characters", flush=True)
    np.save(WEB / "stream.npy", np.concatenate(parts))


if __name__ == "__main__":
    main()
