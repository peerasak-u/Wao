# Thai spoken list experiment

This prototype tests whether a small classifier can filter out references to existing items, such as ข้อหนึ่งกับข้อสองในสัญญา. It runs on a Mac and changes no app targets.

Run from the repository root with uv.

```sh
uv run --python 3.12 tools/spoken_lists/experiment.py --runs 5
uv run --python 3.12 tools/spoken_lists/experiment.py --text 'ข้อแรกโทรหาลูกค้าสองส่งไฟล์ข้อสุดท้ายเก็บของ'
```

The first command writes `report.json` and numbered run directories under `.model-cache/spoken_lists`. Run 0 also contains the generated training and development TSV files. The second command loads the quantized weights and thresholds from run 0. No API calls are needed after uv has installed the Python dependencies.

## Reproduce the Poopey transcripts

The primary benchmark uses Wao's PoopeyASR-50M with its standard text cleanup. The checked-in TSVs let you score the same transcripts without speech weights. To recreate the audio on a Mac with the Kanya voice and the repository's vendored engines, run these commands from the root.

```sh
swift build --package-path Packages/WaoCore -c release --product wao-transcribe
Packages/WaoCore/.build/release/wao-transcribe --fetch-poopey .model-cache/paxa-poopeyasr-50m
python3 tools/spoken_lists/transcribe.py
python3 tools/spoken_lists/transcribe.py --mixed
```

The script reads 220 source prompts without labels, converts the audio to 16 kHz mono and writes `.model-cache/spoken_lists/poopey-all.tsv`. The `--mixed` command processes 48 separate prompts and writes `.model-cache/spoken_lists/poopey-mixed.tsv`. The suffix of each clip ID is a zero-based row number in the corresponding source file. Review changed transcripts before transferring labels across macOS voice or ASR revisions.

## Mixed spoken numbers

`mixed.tsv` and `poopey-mixed.tsv` pair source text and Poopey output. The first eight lists drop ข้อ from the final number. The next eight drop it in the middle. The last eight pair ข้อแรก and ข้อสุดท้าย. The other 24 examples mention existing items, dates, quantities or similar words. Keep this set separate from the broad challenge. We inspected errors on it while developing the rules, so it is a regression set.

The detector looks for two explicit ข้อ markers starting at one. It only fills gaps with the expected number. An explicit upcoming ordinal bounds the search, and ข้อสุดท้าย closes it. The detector skips quantities such as สามฟอง and words like สามารถ. These checks are heuristics. If a number inside an item also fits the sequence, the transcript alone can be ambiguous.

## Annotation format

Each UTF-8 line has a group, a tab and one transcript. Removing the annotation characters recovers the input exactly. Offsets in the predictions count Unicode code points from zero, with an exclusive end.

| Annotation | Meaning |
| --- | --- |
| `[ข้อแรก]ซื้อไข่[ข้อถัดไป]ซื้อนม` | Replace just the bracketed words with numbered prefixes. |
| `{ขีด}ซื้อไข่{ขีด}ซื้อนม` | Replace each spoken marker with a bullet. |
| `ของที่ต้องซื้อมีดังนี้{}ไข่{}นม` | Insert bullets without removing words. |
| `[ข้อแรก]ซื้อไข่[ข้อสอง]ซื้อนม\|ฝากด้วยครับ` | Start a separate closing line at the vertical bar. |
| `ช่วยเทียบข้อแรกกับข้อสอง` | Leave the whole transcript unchanged. |

## What the evaluation measures

Opus 5.5 High wrote the generator and the two challenge files in separate sessions. No user dictations were used. Each training seed samples synthetic examples. The development split selects the threshold with the fewest false edits, then the most exact lists. The challenge set stays fixed across seeds. Variation across seeds only measures sensitivity to the generated training data.

- `positive.tsv` contains 50 numbered lists, 20 bullet lists and 10 dictations with speech repairs.
- `negative.tsv` contains 100 difficult references and 40 ordinary messages. Quoted examples stay unchanged.
- `poopey-positive.tsv` and `poopey-negative.tsv` contain Opus 5.5 High's labels on the actual Poopey output in source order. Four positive rows are marked `unscorable`. Row 15 lost the second ordinal. In review we also set aside row 26 with overlapping words, row 57 with a missing bullet cue and row 63 with two merged product names. The report counts all four as `lost`, outside exact matches and false edits. Row numbers here start at one.
- `typhoon.tsv` is a secondary check using every seventh negative and every fourth positive starting at the first row. Two positive rows lost their markers. Keep the ASR results separate because they reuse prompts and one synthetic voice.

All methods start with the same marker and closing phrase patterns. The regex baseline needs at least two markers with content. The rules also check sequence, type and nearby reference words. The linear variant filters candidates before applying those rules. It uses logistic regression on hashed character n-grams and context flags. A single binary decision accepts or rejects each proposed span. The pattern supplies the span type. The reported model size covers the saved int8 weights, scale and intercept. It excludes Python, the detector code and the separate thresholds.

After seeing dropped items on Poopey, we tried a fourth variant, `whole`. It uses the mean item score to accept or reject the rule-based result in full. Treat its results as exploratory until tested on new recordings. The model trains on generated text. All ASR examples are held out.

The default `intent` variant uses the same weight table to score a separate feature vector for dictations with at least two ข้อ markers. Training labels the whole dictation as a list or a reference. The features include the words around the markers, bare numbers and parallel item openings. A positive decision keeps the ordered result together. The development split selects a separate threshold for transcripts with ข้อสุดท้าย because this marker does not specify a number. Inputs without two ข้อ markers use `whole`. All variants share the updated candidates. The `regex` column includes candidate filtering and does not reproduce the earlier prototype.

An exact list requires every item marker, its type and the final boundary to match. A wrong list changed the text with incorrect spans. A miss left a list unchanged. A false edit changed a negative. The prediction files include every transcript, including ones with no candidates. The detector cannot recover missing candidates, including unmarked bullets. This challenge set intentionally overrepresents difficult examples. It cannot establish a false edit rate for everyday dictation.
