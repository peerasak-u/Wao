# Offline Thai spoken lists

In the iPhone app select Paxa PoopeyASR-50M, then turn on **ตั้งค่า → จัดรายการจากเสียงพูด (ทดลอง)**. It starts off. The app formats the final text after recognition. Both the mic test and keyboard receive that result. Live previews, other engines and the Mac polish prompt keep their existing behavior.

For example, ข้อแรกโทรหาลูกค้าสองส่งไฟล์ข้อสุดท้ายเก็บของ becomes

```text
1. โทรหาลูกค้า
2. ส่งไฟล์
3. เก็บของ
```

## Evaluate a neural checkpoint locally

The text training mix includes whole utterances in `corpus/dialogue`. Related examples can differ by
a single cue, quantity or clause. Keep these files together on the training side. Run
`python3 tools/spoken_lists/corpus/check.py` before training. The corpus guide describes the labels.

The trial CLI compiles the same Swift decoder and model reader as the app in a temporary directory.
It loads a local checkpoint from `.model-cache/spoken_lists/runs/<run>/`, quantizes the weights and
checks that the binary is below 2,000,000 bytes. The CLI leaves the bundled weights untouched.
Build 29 uses `hour-balanced` with thresholds 5, 0 and 7 for pairs, longer lists and bullets.
The model file is 1,819,412 bytes. It scored 161/200 exact on independently written text and
changed 1/200 non-lists. The feature stays opt-in. This score excludes recognition quality.
Regenerate the bundled model and the Swift parity fixture with
`uv run --python 3.12 tools/spoken_lists/ship.py hour-balanced --threshold 0`.

```sh
uv run --python 3.12 tools/spoken_lists/trial/evaluate.py hour-balanced --thresholds 5 0 7
uv run --python 3.12 tools/spoken_lists/trial/evaluate.py hour-balanced --thresholds 5 0 7 --data tools/spoken_lists/trial/regression.tsv
```

The first command uses previously examined Poopey transcripts with visible markers. The second checks
specific regressions, including ข้อแรก … สอง … ข้อสุดท้าย and ขีด as a unit of weight. Both are development
checks. For a new evaluation, freeze the run, thresholds and decoder before reading an independent TSV.
Report `exact / lists` including unchanged lists as misses, and `false / ordinary` separately.
An exact result preserves the recognized text apart from cue replacement, surrounding whitespace and
line breaks specified by the annotations. Speech recognition errors can remain.

## Check everyday speech before replacing a model

Keep the two user examples and the nearby counterexamples in `trial/everyday.tsv` out of training.
`conversation.py` supplies different scenarios to the generator. Include questions with conditions
inside an item as well as questions followed by a conclusion about the whole list.

Save a baseline with the previous executable and decoder before editing either. Keep the resulting
file unchanged and use exactly the same inputs, in order, for the candidate.

```sh
uv run --python 3.12 tools/spoken_lists/trial/evaluate.py hour-balanced --thresholds 5 0 7 --data tools/spoken_lists/trial/everyday.tsv --save /tmp/wao-before.jsonl
uv run --python 3.12 tools/spoken_lists/trial/evaluate.py conversation-1 --thresholds 5 0 7 --data tools/spoken_lists/trial/everyday.tsv --baseline /tmp/wao-before.jsonl --gate
```

The report gives one-based row numbers for gains, losses and ordinary text edits. The optional
gate rejects any lost list, any ordinary edit, a missing positive or negative class, or an exact
rate below 95%. Also run a separate blind evaluation. Regression examples alone cannot justify
deployment. Check combined number formatting in `SpokenListTests` and `SpokenNumbersTests`.

## Historical linear classifier

Run from the repository root on macOS with Swift and uv. These commands refer to the older classifier revision. Its export overwrites `SpokenListModel.swift` and is incompatible with the neural reader. Use `--regression` for the 728 development clips. The final command exits with an error unless the formatter gets at least 95 of the 100 new lists exactly right and leaves all 80 non-lists unchanged.

```sh
uv run --python 3.12 tools/spoken_lists/mobile.py
uv run --python 3.12 tools/spoken_lists/mobile.py --train 5 --export
uv run --python 3.12 tools/spoken_lists/mobile.py --blind
uv run --python 3.12 tools/spoken_lists/mobile.py --fresh
uv run --python 3.12 tools/spoken_lists/mobile.py --audit
uv run --python 3.12 tools/spoken_lists/mobile.py --regression
uv run --python 3.12 tools/spoken_lists/mobile.py --qualification --require-target
```

`mobile.py` compiles the app's Swift source and a line-oriented test harness. Results are in `.model-cache/spoken_lists/mobile/`. Add `--compare` after running the five prototype fits below to see how often the same Swift proposals would edit text with the classifier disabled, alongside the original character model.

Swift finds a sequence of two to ten markers and suggests line breaks. It recognizes first, next and last markers, spoken numbers, Arabic and Thai digits, and repeated explicit bullets such as ขีด. A bare number must fit the sequence. A following verb helps distinguish a new item from a quantity. A later explicit ordinal or a run of consecutive numbers can support noun phrases. Where an introduction ends in a recognized count such as มีสามข้อ, the item count must agree. The formatter trims marker links such as แล้วก็ and คือ and checks for a closing sentence. It returns the input on rejected proposals, existing line breaks or text over 12,000 UTF-8 bytes. It cannot reliably split unmarked nouns after ดังนี้, recover missing speech or resolve every ambiguous number.

The classifier scores one complete proposal using sequence, introduction, action, reference and closing features. Each of five seeds produces 20,000 training and 2,000 development prompts. Only prompts that produce a proposal participate in the fit. A positive label requires an exact rendered match. Logistic regression weights ordinary text by 5, correct proposals by 1 and incorrect proposals on actual lists by 0.2. This prioritizes avoiding unwanted changes while allowing some errors in the placement of closing lines. After combining coefficients by median, the trainer recalculates the decision threshold above every negative score on the pooled development splits. Training checks for prompt overlap with both written and transcribed evaluation sets, ignoring spaces.

The generator, challenge prompts and transcript annotations were prepared with Claude Opus 5.5 High. The audio uses one Kanya synthetic voice. The results measure formatting of Poopey output, including its recognition mistakes. They do not estimate performance across human speakers or indicate how often a chat app accepts multiline input.

## Qualification against the 95% target

**The formatter missed the target.** On first use of the 180 qualification clips, the frozen version at `6a755bd` got 57 of 100 lists exactly right. The previous version at `d4d2b37` got 53. Both left all 80 non-lists unchanged. The sample uses one synthetic voice and contains only lists with spoken cues. It cannot establish accuracy on human dictation or on lists with no spoken markers.

| Same 100 lists, groups of 20 | Previous exact | New exact | New wrong | New unchanged |
| --- | ---: | ---: | ---: | ---: |
| Last number alone | 14 | 13 | 3 | 4 |
| Bare middle numbers | 7 | 10 | 7 | 3 |
| Only first number has a prefix | 9 | 9 | 5 | 6 |
| Explicit numbered markers | 12 | 13 | 4 | 3 |
| Explicit bullets | 11 | 12 | 6 | 2 |

Both versions got 25 lists wrong. The new version corrected three of those and got three formerly unchanged lists wrong. Of the 25 wrong outputs, 18 differed only in whitespace and five had the wrong item count. Lists with a closing remark were especially difficult at 7/35 exact, compared with 50/65 without one. Each incorrect line break counts as a failure.

**After review**, `d703991` leaves three more transcripts unchanged. Two had lost a number from a star rating or floor reference, and the third had merged three items into one. Replaying the same clips yielded 57 exact, 22 wrong, 21 unchanged and 0/80 false edits. This is a regression check on examples we had seen. The 95% gate still fails. The feature remains experimental and off by default.

With the classifier bypassed at `6a755bd`, the rules alone got 59 lists exactly right, formatted 33 incorrectly and changed four non-lists. The earlier character classifier got 29 to 31 exact across five fits. The iOS classifier stores 168 bytes of coefficients. An optimized arm64 iOS object containing the formatter and a test wrapper measured 178,504 bytes at `d703991`, excluding the existing Poopey recognizer.

On the **728 development clips**, the same two versions went from 182 to 220 exact out of 282 lists. The latter had 10 wrong, 48 unchanged and 4 lost in transcription. Both kept 446 non-lists intact. The changes to closing remarks, quantity checks and phonetic cue variants used errors from those clips. Keep these results separate from qualification. After inspecting qualification errors, use new voices and prompts for any further independent evaluation.

## Poopey evaluation history

Each cell below compares the full rendered string, including introductions and closing lines, against human-readable labels on what Poopey actually transcribed. Recognition mistakes in the item bodies stay in both strings. The names `blind`, `fresh` and `audit` refer to when the sets were introduced. After the first score on each, we examined mistakes. Use new speakers and prompts for the next independent check.

| First evaluation on each set | Exact lists | Wrong lists | Left as spoken | Mixed exact | Non-lists changed |
| --- | ---: | ---: | ---: | ---: | ---: |
| `--blind` at `caca61d` | 29/80 | 10 | 41 | 4/20 | 0/160 |
| `--fresh` at `4e73a54` | 28/50 | 4 | 18 | 15/36 | 3/50 |
| `--audit` at `001b9e5` | 27/48 | 12 | 9 | 20/36 | 0/72 |

The sets have different mixes of utterances. On the same 120 audit clips the three commits produced 14, 20 and 27 exact lists. The last commit got 10/12 with a bare final marker, 4/12 with bare middle markers, and 6/12 with bare markers after the first. It got 4/6 fully explicit numbered lists and 3/6 bullets. Bypassing the classifier produced the same 27 exact outputs and changed nine non-lists. Seven of the twelve wrong outputs differed only by a missing newline before the closing remark.

For comparison, the original Python character model across five fits got 20 to 23 exact on the first 80 lists, 22 to 24 on the next 50, and 12 to 16 on the last 48. Mixed scores were 5 to 6 of 20, 15 to 17 of 36 and 7 to 9 of 36 respectively. On the last audit it changed zero or one non-list. The first Swift version trailed it on the first mixed subset. The second Swift version matched the lower end of its range on the next mixed subset.

**After inspecting the audit**, we made the decoder abstain on competing occurrences of the same bare ordinal close together. Review found ordinary uses of จุด, ขีด and นัด that triggered formatting. We removed bare จุด as a bullet cue and นัด as an ordinal, narrowed ขีด, and added the declared count check. We trained again on generated prompts. These hand-written rules reflect examples seen during development. Exactly two of the 120 audit outputs changed, both from a wrong split to the original text. The new result is 27 exact, 10 wrong, 11 unchanged and 0/72 false edits. This is a regression measurement.

| Other regression sets after that change | Exact lists | Wrong lists | Left as spoken | Lost in ASR | Non-lists changed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original broad | 49/80 | 2 | 25 | 4 | 0/140 |
| Original mixed | 24/24 | 0 | 0 | 0 | 0/24 |
| `--blind` | 40/80 | 11 | 29 | 0 | 0/160 |
| `--fresh` | 42/50 | 1 | 7 | 0 | 0/50 |

Explicit bullets work best when ขีด is repeated before each item. Across all bullet cases, including implicit bullets, the detector returned 6/20 exact on the original broad set and 5/20 on the first independent set. Treat an omitted line break differently from a lost quantity when inspecting errors. Both count as wrong in the tables.

In the five individual fits, the broad exact counts ranged from 48 to 49. All five returned 24 exact mixed lists and left all 164 original non-lists alone. The combined model has 20 coefficients and an intercept, 168 bytes of Double values. An optimized arm64 iOS object including the formatter and a public test wrapper measured 103,504 bytes. This excludes the existing Poopey recognizer and does not measure installed app size.

## Original character model

The earlier Python prototype tests whether a small classifier can filter out references to existing items, such as ข้อหนึ่งกับข้อสองในสัญญา.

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
python3 tools/spoken_lists/transcribe.py --blind
python3 tools/spoken_lists/transcribe.py --fresh
python3 tools/spoken_lists/transcribe.py --audit
python3 tools/spoken_lists/transcribe.py --qualification
```

The script strips labels before synthesis, converts audio to 16 kHz mono and writes clip IDs and raw text under `.model-cache/spoken_lists/`. The default run writes 220 prompts to `poopey-all.tsv`. Each option writes its own file, such as `poopey-qualification.tsv`. The clip ID suffix gives the zero-based source row. Review changed transcripts before transferring labels across macOS voice or ASR revisions.

## Mixed spoken numbers

`mixed.tsv` and `poopey-mixed.tsv` pair source text and Poopey output. The first eight lists drop ข้อ from the final number. The next eight drop it in the middle. The last eight pair ข้อแรก and ข้อสุดท้าย. The other 24 examples mention existing items, dates, quantities or similar words. Keep this set separate from the broad challenge. We inspected errors on it while developing the rules, so it is a regression set.

The original Python detector looks for two explicit ข้อ markers starting at one. It only fills gaps with the expected number. An explicit upcoming ordinal bounds the search, and ข้อสุดท้าย closes it. The detector skips quantities such as สามฟอง and words like สามารถ. These checks are heuristics. If a number inside an item also fits the sequence, the transcript alone can be ambiguous.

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

All Python prototype methods start with the same marker and closing phrase patterns. The regex baseline needs at least two markers with content. The rules also check sequence, type and nearby reference words. The linear variant filters candidates before applying those rules. It uses logistic regression on hashed character n-grams and context flags. A single binary decision accepts or rejects each proposed span. The pattern supplies the span type. The reported model size covers the saved int8 weights, scale and intercept. It excludes Python, the detector code and the separate thresholds.

After seeing dropped items on Poopey, we tried a fourth variant, `whole`. It uses the mean item score to accept or reject the rule-based result in full. Treat its results as exploratory until tested on new recordings. The model trains on generated text. All ASR examples are held out.

The default `intent` variant uses the same weight table to score a separate feature vector for dictations with at least two ข้อ markers. Training labels the whole dictation as a list or a reference. The features include the words around the markers, bare numbers and parallel item openings. A positive decision keeps the ordered result together. The development split selects a separate threshold for transcripts with ข้อสุดท้าย because this marker does not specify a number. Inputs without two ข้อ markers use `whole`. All variants share the updated candidates. The `regex` column includes candidate filtering and does not reproduce the earlier prototype.

An exact list requires every item marker, its type and the final boundary to match. A wrong list changed the text with incorrect spans. A miss left a list unchanged. A false edit changed a negative. The prediction files include every transcript, including ones with no candidates. The detector cannot recover missing candidates, including unmarked bullets. This challenge set intentionally overrepresents difficult examples. It cannot establish a false edit rate for everyday dictation.
