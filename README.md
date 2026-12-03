<div align="center">

<img src=".github/assets/icon.png" width="128" height="128" alt="Wao app icon">

# เว่า · Wao

**คีย์บอร์ดภาษาไทย ถอดเสียงเร็ว ทำงานในเครื่อง ไม่ส่งเสียงและข้อความออกนอกเครื่อง**<br>
A fast, private Thai dictation keyboard that runs on your iPhone.

[![Platform: iOS 17+](https://img.shields.io/badge/platform-iOS%2017%2B-000000?logo=apple&logoColor=white)](#build)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)](Packages/WaoCore/Package.swift)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![TestFlight beta](https://img.shields.io/badge/TestFlight-join%20the%20beta-0D96F6?logo=apple&logoColor=white)](https://testflight.apple.com/join/jU4rVm8a)
[![On-device, offline](https://img.shields.io/badge/speech-on--device%20%C2%B7%20offline-2ea44f)](#how-it-works)
[![GitHub issues](https://img.shields.io/github/issues/peerasak-u/Wao)](https://github.com/peerasak-u/Wao/issues)

[Website](https://wao.peerasak.com) · [TestFlight](https://testflight.apple.com/join/jU4rVm8a) · [Report a bug](https://github.com/peerasak-u/Wao/issues/new?template=bug.yml) · [Ideas](https://github.com/peerasak-u/Wao/issues/new?template=feedback.yml)

<br>

<img src=".github/assets/dictation.png" width="24%" alt="Dictation: live words above the waveform, with cancel and confirm buttons">
<img src=".github/assets/thai-keyboard.png" width="24%" alt="Thai Kedmanee keyboard while the confirmed words are still transcribing">
<img src=".github/assets/emoji-keyboard.png" width="24%" alt="Emoji panel on Smileys & People, with category icons along the bottom">
<img src=".github/assets/trackpad.png" width="24%" alt="Dark keyboard with blank keys while space works as a trackpad">

<sub>Dictation with live words · Thai Kedmanee · Emoji · Space-bar trackpad</sub>

</div>

## What it does

Wao is a keyboard for iPhone that turns Thai speech into text in any app. A small speech model runs on the
phone, so dictation is fast and works offline. Wao never sends your voice or your text off the device.

| | Feature |
| :-: | --- |
| 🎙️ | **Fast, offline Thai dictation.** [Typhoon ASR Edge](https://huggingface.co/typhoon-ai/typhoon-asr-edge) (150 MB), the default, runs on the device. It is fast, hears Thai, and writes English words from your vocabulary. |
| 🌀 | **A choice of model.** [OpenThai2.0-ASR](https://huggingface.co/iapp/OpenThai2.1-ASR-Streaming-20261202/tree/v2.0) (1 GB) can be chosen instead. It is slower and bigger, and is made for Thai mixed with English. [Lomasub-open](https://huggingface.co/lomasub/lomasub-open) (100 MB), a Whisper small tuned for Thai, is the third choice, for Thai on its own. |
| ✓ | **One tap to talk, one tap back.** Tap the mic, speak, and tap ✓. The keyboard returns to typing at once and inserts the text when it is ready. |
| ⌨️ | **Thai Kedmanee.** The key layout and fonts match Apple's own keyboard. English words come from dictation, or from the system keyboard through the globe. |
| 😀 | **Emoji.** The emoji key opens a panel like iOS's: categories, frequently used, skin tones and search in Thai. |
| 🎯 | **Tap decoding.** A near miss types the key you meant. Fast typing leans more on context. Slow, careful taps count where they land. |
| 💬 | **Word suggestions.** The strip above the keys completes the word you are typing. |
| ↔️ | **Space-bar trackpad.** Hold space and drag to move the cursor, one Thai character at a time. |
| 📖 | **Your own vocabulary.** Add names, products and work terms in groups you can turn on and off. Dictation favours them. |
| 🔒 | **No accounts, no analytics.** The app downloads the model once at setup. After that, nothing about you or your speech leaves the phone. |

## How it works

An iOS keyboard extension cannot record audio, and its memory limit is far below what either speech
model takes. So the keyboard is UI only. The container app holds the mic and runs the speech model. The two talk through files in the shared App Group, and a
Darwin notification tells the other side to re-read. Each file has exactly one writer.

```mermaid
flowchart TB
    subgraph KB["Keyboard extension (UI only)"]
        touch["Touch"] --> decoder["TapDecoder + TypingModel<br/>character 6-gram"] --> text["Text in the host app"]
        mic["Mic key and ✓"]
    end

    subgraph AG["App Group"]
        cmd[("command.json<br/>start · stop · cancel")]
        state[("state.json<br/>listening · transcribing · done")]
    end

    subgraph APP["Container app"]
        session["DictationSession<br/>holds the microphone"] --> asr["Typhoon ASR Edge,<br/>OpenThai2.0-ASR or Lomasub-open"]
    end

    mic -- writes --> cmd
    cmd -. "Darwin notification" .-> session
    session -- writes --> state
    state -. "Darwin notification" .-> mic
```

The keyboard writes `command.json`. The app's `DictationSession` writes `state.json` and the audio `level`. Both
files are defined in `Packages/WaoCore/Sources/WaoCore/Bridge.swift`. The typing path never leaves the keyboard. See
[Typing model](#typing-model).

## Contributing

Bug reports and ideas are welcome, in Thai or English.

- **Report a bug or share an idea** with the [issue forms](https://github.com/peerasak-u/Wao/issues/new/choose). The
  bug form asks for your iPhone model, iOS version, the Wao build from TestFlight, and whether Full Access is on.
  Install the latest [TestFlight](https://testflight.apple.com/join/jU4rVm8a) build before you report.
- **Pull requests** are welcome for bug fixes, transcription quality, typing accuracy, and accessibility. For a
  larger change, open an issue first so we can agree on the shape.
- **Before you open a PR**, follow [Build](#build), run the tests in [Test](#test), and, for a change to typing
  or the speech model, compare numbers with [Evaluate](#evaluate) or `wao-typing-eval`.

## Build

```sh
tools/fetch_onnxruntime.sh   # ONNX Runtime 1.32.0 xcframework from Microsoft's NuGet package, pinned by hash
tools/build_typhoon.sh       # the Typhoon engine as an xcframework, from crates.io, pinned by hash; needs Rust 1.90+
tools/fetch_whisper.sh       # whisper.cpp's own xcframework release, pinned by hash, for Lomasub-open
xcodegen generate            # Wao.xcodeproj from project.yml
open Wao.xcodeproj
```

## Test

```sh
cd Packages/WaoCore && swift test     # model tests skip unless .model-cache/int8 holds the model
```

To run the model tests, put `encoder.int8.onnx.data` and the extracted `.asr.zip` in `.model-cache/int8`.
For Typhoon's, run `wao-transcribe --fetch-typhoon .model-cache/typhoon-asr-edge`, which downloads it the way the app
does, and for Lomasub-open's, `wao-transcribe --fetch-lomasub .model-cache/lomasub-open`. `cd native/typhoon && cargo test --release` tests the C ABI.
`tools/reference_transcribe.py` is the Python reference the Swift fixtures in
`Packages/WaoCore/Tests/WaoCoreTests/Fixtures` come from; `tools/make_samples.sh` regenerates `samples/`.

## Evaluate

```sh
cd Packages/WaoCore && swift build -c release --product wao-transcribe
.build/release/wao-transcribe --language th-mix --decoding beam ../../samples/*.wav   # JSON lines: file, text, seconds
```

`tools/asr_eval.py` runs it over PoodPim's Thai/English eval set and writes results its `eval.py report` scores.
`tools/reference_beam.py` is PoodPim's beam search transcribed to Python on the reference encoder; its tokens match
the Swift beam's exactly (`wao-transcribe` prints `tokens` too).

## Speech models

| | OpenThai2.0-ASR | Typhoon ASR Edge (default) | Lomasub-open |
| --- | --- | --- | --- |
| Engine | ONNX Runtime | typhoon-asr, a Rust crate, behind the C ABI in `native/typhoon` | whisper.cpp b5454, on the CPU |
| Download | 1 GB | 150 MB | 100 MB (`ggml-lomasub-open-q4_0.bin`, 4-bit) |
| English words | heard by the model, favoured from the vocabulary | seldom heard by the model, written from the vocabulary where the keyword verifier is sure (0.8) | written in Latin by the model now and then; the vocabulary only fixes their case |
| Licence of the weights | OpenMDW-1.1 | CC-BY-SA-4.0 | Apache-2.0 |

No weights ship in the app. A chosen model is downloaded from its makers, pinned to a revision, and checked by SHA-256
(Typhoon, Lomasub-open) or by its sizes (OpenThai). `SpeechModel` lists the models, `ModelManifest` their files,
`ModelCredit` (`SpeechModel.credit`) their makers, licences, links, notices and pinned revisions, and
`SpeechRecognizer` is what the engines look like to `DictationSession`. Until someone chooses, the app uses Typhoon, or OpenThai if that is
the only one with anything on the phone.

Typhoon is published as a `.nemo`: an uncompressed tar around a torch checkpoint, which the engine does not read. The
app makes the engine's files on the phone by copying byte ranges that
`Packages/WaoCore/Sources/WaoInference/Resources/typhoon-edge-recipe.json` lists, and checks the result's SHA-256. It
never reads the pickle inside, and nobody has to host a converted copy. `tools/build_typhoon_recipe.py` writes the
recipe; for a new revision, run it with `--check` against the engine's own export, then update the pins in
`SpeechModel.swift`.

The engine splices keywords into Thai without spaces and sometimes through a syllable, so `engine.patch` makes it
report the span instead and `KeywordSplice` writes the word. A vocabulary word may carry the way it is said:
`Linux = ลินุกซ์ | ลีนุกซ์`. Spell it the way the model writes it without the word in the list.

```sh
wao-transcribe --engine typhoon --hotwords words.txt --memory *.wav
```

### Adding a model

A model is only added once its licence is credited everywhere Wao names its models. Read the licence first: a
revenue-gated or "community" licence (such as OpenThai 2.1's) is not one to ship without written terms from the maker,
and a share-alike one (such as Typhoon's CC-BY-SA-4.0) rules out bundling the weights in the app.

1. **Manifest.** Pin every download URL to a revision (`/resolve/<commit>/`, never `main`), with a SHA-256 where the
   source publishes one.
2. **Notice.** Add `<Model>-LICENSE.txt` to `Packages/WaoCore/Sources/WaoInference/Resources`: where the files come
   from and at which revision, the makers and their citation, what the app changes, no endorsement, and the licence in
   full. Add a `Notice` case and its title in `App/CreditsView.swift`.
3. **Credit.** Fill in the model's `ModelCredit` in `SpeechModel.credit`. `ModelCreditTests` fails until the notice
   names the licence and every pinned revision, and every manifest URL is pinned to one of them; assert anything else
   the licence requires in `NoticeTests`.
4. **README.** The feature table, [Speech models](#speech-models) and [Credits](#credits).
5. **Website.** `site/public/credits.html`, and the download sizes in `site/public/privacy.html`, in both languages.
6. **App Store.** The speech-recognition credit line at the end of the description in every
   `metadata/version/*/*.json`.

## Typing model

The Thai letters page types the key a touch most likely meant, from where the finger landed, how fast the typing is
and what came before, and the strip above the keys offers completions of the word being typed. Both read
`Packages/WaoCore/Sources/WaoTyping/Resources/thai-typing.bin`, a pruned character 6-gram and word list memory-mapped
by `TypingModel`. Every tunable lives in `TapTuning.shipped`.

```sh
uv run tools/build_typing_model.py   # downloads the pinned corpora into .model-cache/typing-corpora, writes the .bin
```

The build also rewrites the test fixtures it derives: the held-out lines it never trained on and golden
probabilities the Swift reader must reproduce. The same sources and options give the same bytes.

```sh
cd Packages/WaoCore && swift build -c release --product wao-typing-eval
.build/release/wao-typing-eval            # JSON lines: fixed-noise table, speed buckets, latency, border taps to try
.build/release/wao-typing-eval sweep      # the speed mix over a grid of tunings, best first
```

`wao-typing-eval` replays the held-out lines as noisy taps on a 390 x 242 pt key grid through the shipped
`KeyLayout`, `TypingModel` and `TapDecoder`, and counts what the geometric keyboard and each decoder typed.

## Credits

- **OpenThai2.0-ASR-Streaming.** [Version 2.0](https://huggingface.co/iapp/OpenThai2.1-ASR-Streaming-20261202/tree/v2.0)
  by **iApp Technology**, launched with **AIEAT** and released free under
  [OpenMDW-1.1](https://openmdw.ai/license/1-1/) (version 2.0). It is part of OpenThai (formerly OpenThaiGPT) and built
  on NVIDIA's Nemotron ASR streaming model. The app downloads the int8 files of its ONNX export,
  [iapp/OpenThai2.0-ASR-Streaming-ONNX](https://huggingface.co/iapp/OpenThai2.0-ASR-Streaming-ONNX/tree/9f142a43e4d35a422c1c7dac40772ef707387ebc)
  at revision `9f142a4`, when you choose it. Version 2.1 is under the OpenThai Community License 1.0 instead, and the
  app does not use it. Thank you to iApp and AIEAT for opening it up.
- **Typhoon ASR Edge.** [typhoon-asr-edge](https://huggingface.co/typhoon-ai/typhoon-asr-edge) by **Typhoon**
  (typhoon-ai), released under [CC-BY-SA-4.0](https://creativecommons.org/licenses/by-sa/4.0/). The app downloads it
  from typhoon-ai at setup (revision `da33d5b`), and rearranges its tensors, unaltered, on the phone. Its configuration,
  tokenizer and keyword verifiers in the engine's format are derived from Typhoon ASR Edge by **pongib**
  ([typhoon-asr-inference](https://github.com/pongib/typhoon-asr-inference/tree/b22488108e9bd7123aa94327f377cf78fa41d2dc/models/typhoon-asr-edge),
  revision `b224881`), under CC-BY-SA-4.0 as well, and the app downloads them unchanged.
- **[typhoon-asr](https://github.com/pongib/typhoon-asr-inference) 0.1.1** (Apache-2.0) runs Typhoon and ships inside
  the app, patched by `native/typhoon/engine.patch`.
- **Lomasub-open.** [lomasub-open](https://huggingface.co/lomasub/lomasub-open) by **lomasub** (Nawawit Kessaraphong,
  with Innovative Extremist Co., Ltd.), a fine-tune of OpenAI's Whisper small, released under
  [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0). The app downloads its 4-bit whisper.cpp file from lomasub
  (revision `59c72db`) when you choose it, and uses it unchanged.
- **[whisper.cpp](https://github.com/ggml-org/whisper.cpp) b5454** (the ggml authors, MIT) runs Lomasub-open and
  ships inside the app, from its own release build.
- **[ONNX Runtime](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.32.0) 1.32.0** (Microsoft, MIT) runs
  OpenThai2.0-ASR and ships inside the app.
- **[PoodPim](https://github.com/thirawat/PoodPim)** (MIT, Thirawat Sutalungka). The beam search with hotword
  biasing, the text clean-up and the default vocabulary and corrections lists are adapted from it.
- **Typing data** (CC0). Common Voice Thai sentences, wisesight-sentiment and PyThaiNLP's word list and Thai
  National Corpus frequencies. The keyboard's language model and word suggestions are built from them.
- **[Unicode Emoji 15.0](https://www.unicode.org/Public/emoji/15.0/emoji-test.txt)** (Unicode, Inc., Unicode
  License V3). The emoji keyboard's emoji, their names and skin tones are built from its `emoji-test.txt`.
- **[Unicode CLDR 47](https://github.com/unicode-org/cldr)** (Unicode, Inc., Unicode License V3). Emoji search
  matches the Thai names and keywords in its `annotations/th.xml` and `annotationsDerived/th.xml`.

The app shows all of this, with each licence in full, under เครดิตและสัญญาอนุญาต at the foot of its main screen,
and so does the website's [credits page](site/public/credits.html).
The texts live in `Packages/WaoCore/Sources/WaoInference/Resources` (each model's notice of origin with its licence,
ONNX Runtime's LICENSE and ThirdPartyNotices, which `tools/fetch_onnxruntime.sh` copies from the NuGet package, and
whisper.cpp's LICENSE, which `tools/fetch_whisper.sh` fetches)
and `Packages/WaoCore/Sources/WaoCore/Resources/THIRD_PARTY_NOTICES` (PoodPim, the typing data and Unicode).

## License

The code is [MIT](LICENSE). The models, the ONNX Runtime and whisper.cpp binaries, the typing data and the emoji data keep their
own licences, listed under Credits.

<br>

<p align="center"><sub>Made in Thailand with ❤️ for Thai typists.</sub></p>
