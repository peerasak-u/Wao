<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/icon-light.png">
  <img src=".github/assets/icon-dark.png" width="128" height="128" alt="Wao app icon: the ไม้เอก stroke">
</picture>

# เว่า · Wao

**ถอดเสียงภาษาไทย เร็ว ทำงานในเครื่อง ไม่ส่งเสียงและข้อความออกนอกเครื่อง บน iPhone และ Mac**<br>
Fast, private Thai dictation that runs on your device: a keyboard for iPhone and iPad, and a menu bar app for the Mac.

[![Platform: iOS 17+](https://img.shields.io/badge/platform-iOS%2017%2B-000000?logo=apple&logoColor=white)](#on-the-iphone)
[![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-000000?logo=apple&logoColor=white)](#on-the-mac)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)](Packages/WaoCore/Package.swift)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![TestFlight beta](https://img.shields.io/badge/TestFlight-join%20the%20beta-0D96F6?logo=apple&logoColor=white)](https://testflight.apple.com/join/jU4rVm8a)
[![On-device, offline](https://img.shields.io/badge/speech-on--device%20%C2%B7%20offline-2ea44f)](#what-it-does)
[![GitHub issues](https://img.shields.io/github/issues/peerasak-u/Wao)](https://github.com/peerasak-u/Wao/issues)

[App Store](https://apps.apple.com/th/app/id6837662616) · [Mac download](https://wao.peerasak.com/mac/download) · [Website](https://wao.peerasak.com) · [TestFlight](https://testflight.apple.com/join/jU4rVm8a) · [Report a bug](https://github.com/peerasak-u/Wao/issues/new?template=bug.yml) · [Ideas](https://github.com/peerasak-u/Wao/issues/new?template=feedback.yml)

<br>

<img src=".github/assets/dictation.png" width="24%" alt="Dictation: live words above the ไม้เอก ink wave, with cancel and confirm buttons">
<img src=".github/assets/thai-keyboard.png" width="24%" alt="Thai Kedmanee keyboard, letters page">
<img src=".github/assets/emoji-keyboard.png" width="24%" alt="Emoji panel on Smileys & People, with Thai emoji search on top and category icons along the bottom">
<img src=".github/assets/trackpad.png" width="24%" alt="Dark keyboard with blank keys while space works as a trackpad">

<sub>iPhone: dictation with live words · Thai Kedmanee · Emoji · Space-bar trackpad</sub>

</div>

## What it does

Wao turns Thai speech into text in any app. On the iPhone and iPad it is a keyboard; on the Mac it lives in the
menu bar. Both run a small speech model on the device, so dictation is fast and works offline, and both share the
same models and the same vocabulary code.

| | Feature |
| :-: | --- |
| 🎙️ | **Fast, offline Thai dictation.** [Paxa PoopeyASR-50M](https://huggingface.co/paxalabs/paxa-poopeyasr-50m) (57 MB), the default, runs on the device. It is the newest and the smallest download, and the most accurate on our TVSpeech set. |
| 🌀 | **A choice of model.** [Typhoon ASR Edge](https://huggingface.co/typhoon-ai/typhoon-asr-edge) (150 MB) is fast, hears Thai, and is the one that writes English words from your vocabulary. [OpenThai2.1 ASR Edge](https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205) (130 MB) is as small and fast as Typhoon and more accurate on meetings and Isan, without the vocabulary. [Lomasub-open](https://huggingface.co/lomasub/lomasub-open) (100 MB), a Whisper small tuned for Thai, is for Thai on its own. |
| 📖 | **Your own vocabulary.** Add names, products and work terms in groups you can turn on and off. Dictation favours them. |
| 🔒 | **No accounts, no analytics.** The app downloads the model once. After that, nothing about you or your speech leaves the device. |

## On the iPhone

The keyboard is UI only. The Wao app records and transcribes, and hands the text back to the keyboard.

| | Feature |
| :-: | --- |
| ✓ | **One tap to talk, one tap back.** Tap the mic, speak, and tap ✓. The keyboard returns to typing at once and inserts the text when it is ready. |
| 📝 | **Spoken lists (experimental).** With Poopey selected, enable จัดรายการจากเสียงพูด in Settings. Say ข้อแรก ซื้อไข่ ข้อสอง ซื้อนม or say ขีด before each bullet. The app formats the final transcript on the device. [How it works](tools/spoken_lists/README.md) |
| ⌨️ | **Thai Kedmanee.** The key layout and fonts match Apple's own keyboard. English words come from dictation, or from the system keyboard through the globe. |
| 😀 | **Emoji.** The emoji key opens a panel like iOS's: categories, frequently used, skin tones and search in Thai. |
| 🎯 | **Tap decoding.** A near miss types the key you meant. Fast typing leans more on context. Slow, careful taps count where they land. |
| 💬 | **Word suggestions.** The strip above the keys completes the word you are typing. |
| ↔️ | **Space-bar trackpad.** Hold space and drag to move the cursor, one Thai character at a time. |

Wao is on the App Store, and new builds go to [TestFlight](https://testflight.apple.com/join/jU4rVm8a) first.

## On the Mac

<img src=".github/assets/mac-models.png" width="60%" alt="The Mac app's settings on โมเดล: Paxa PoopeyASR-50M chosen and marked แนะนำ, with Typhoon ASR Edge, OpenThai2.1 ASR Edge and Lomasub-open to download">

The Mac app lives in the menu bar. Press the talk key and speak, and the text lands in whichever app is in front.
It runs the same models as the iPhone, on the Mac, and uses your own words the same way.

- **The talk key** is fn until you change it under ปุ่มลัด in its settings. It can be fn alone, fn or two modifiers
  pressed together (fn ⌃, ⌃⌥), or an ordinary shortcut. A lone ⌃, ⌥, ⇧ or ⌘ is refused, since every ⌘C would
  open the microphone. A Mac set up before fn was the default keeps ⌥Space. If 🌐 switches the language, set กดปุ่ม
  🌐 เพื่อ to ไม่ต้องทำอะไร in System Settings › Keyboard and switch with ⌃Space. Pressed with another key, as in
  fn ←, it stays that shortcut and the recording it began is dropped.
- **Three ways to press it.** กดค้างหรือแตะ, the default: hold the key while you speak, or tap it once and tap
  again when you finish. กดค้างไว้ขณะพูด records only while the key is down. แตะเพื่อเริ่มและหยุด starts on one
  press and stops on the next. Esc cancels a recording.
- **The words heard so far** show above the pill while you speak, each new word rising into place. They keep
  growing however long you talk, and the last two lines stay in view. The pasted text comes from the whole
  recording, transcribed again when you stop.
- **เรียบเรียง** is optional and off until you choose a service under เรียบเรียง in its settings. ⌥⇧Space, or
  stopping a recording with it, sends only the text, never the sound, to that service. It fixes misheard words
  and turns a spoken list (ข้อหนึ่ง… ข้อสอง…) into a numbered one. The services are OpenRouter or OpenAI with your
  API key, or the Claude Code, Codex or Antigravity CLI you have installed and logged in to. ปุ่มเรียบเรียง sits
  beside ปุ่มพูด under ปุ่มลัด and can be anything the talk key can, such as fn ⇧, but not the same key. With fn
  to talk and fn ⇧ to polish, pressing ⇧ after fn drops the fn recording and starts a polished one. The talk key
  stays as heard, unless เรียบเรียงทุกครั้ง swaps the two keys. Esc while it works pastes what you said at once. A slow or
  failed answer pastes what you said and says why. Each model uses the built-in prompt, มาตรฐาน, until you pick one of your
  own: แก้ prompt… starts one from มาตรฐาน's text. Your words are still added, and an answer that moves, drops or adds
  words still pastes what you said.
- **The menu bar menu** says whether the model is ready and opens each pane of settings directly: ทั่วไป,
  ปุ่มลัด, ไมโครโฟน, โมเดล, คำของฉัน, เรียบเรียง and เกี่ยวกับเว่า.
- **The microphone** is the first connected one in the list under ไมโครโฟน in its settings. Drag a row, or use its
  arrows, to reorder. ค่าเริ่มต้นของระบบ is one entry of that list and leads it until you move a device above it. A
  newly plugged-in microphone joins the end. ทดสอบไมโครโฟน there records ten seconds and plays them back.
- **`waomac://toggle`** starts or stops dictation like a tap of the key, for Shortcuts, Raycast and scripts.
  `waomac://settings/` followed by `general`, `keys`, `microphone`, `models`, `words`, `polish` or `about` opens
  that pane.
- **Accessibility** lets Wao press ⌘V for you; it then puts your clipboard back. Without it, Wao copies the text
  and you press ⌘V yourself. A talk key of modifiers, such as fn, is heard only with it, so Wao asks at launch.
- **The models** download from its settings, under โมเดล, into `~/Library/Application Support/Wao`.

Download the Mac app from [GitHub Releases](https://github.com/peerasak-u/Wao/releases/latest), or straight from
[wao.peerasak.com/mac/download](https://wao.peerasak.com/mac/download). It is in beta (0.x) and runs on Apple silicon
Macs with macOS 14 or later. It ships outside the Mac App Store, signed with Developer ID and
notarized, because pressing ⌘V in other apps needs Accessibility. It updates itself through Sparkle once you allow
it to check, or from ตรวจหาอัปเดต… in its menu. Maintainers cut a release with `tools/release_mac.sh`.

## Repository layout

This repository holds every Wao app. The apps share one Swift package, so a model added there reaches all of them.

| Path | What it holds |
| --- | --- |
| `Apps/iOS/App` | The iPhone and iPad app. It records, runs the speech model and downloads the models. |
| `Apps/iOS/Keyboard` | The keyboard extension. It is UI only and talks to the app through the App Group. |
| `Apps/iOS/Shared` | Code that the app and the keyboard both compile, such as the waveform. |
| `Apps/iOS/Session`, `Apps/iOS/Widgets` | The dictation Live Activity and its widget. |
| `Apps/macOS` | The Mac app: the talk key, the recorder, pasting, the overlay, the เรียบเรียง shell (CLI runner, Keychain) and its settings. It shares nothing with `Apps/iOS` outside the package and `Apps/Ink`. |
| `Apps/Ink` | The ink look both apps draw with: the palette, the Anuphan fonts, the ไม้เอก strokes and shared controls. |
| `Packages/WaoCore` | The shared package. `WaoCore` holds downloads, vocabulary and text clean-up. `WaoInference` runs the speech models. `WaoTyping` is the keyboard's typing model. It builds for iOS 17 and macOS 14. |
| `native/typhoon` | The C interface to the typhoon-asr engine, in Rust. |
| `tools` | Engine build scripts, the Mac release script, the repository checker, evals and store screenshots. |
| `site` | The website, and the Mac app's update feed at `site/public/mac/appcast.xml`. |
| `metadata` | The App Store listing, in the format `asc` reads. |

`project.yml` describes every app target. `xcodegen generate` turns it into `Wao.xcodeproj`.

## Build

You need Xcode and Rust 1.90 or newer.

1. Build the engines once:
   `tools/fetch_onnxruntime.sh && tools/fetch_whisper.sh && tools/build_typhoon.sh`
2. Generate the project with `xcodegen generate`.
3. Open `Wao.xcodeproj` and run the `Wao` scheme for the iPhone, or the `WaoMac` scheme for the Mac.

Before you merge, run `python3 tools/check_repo.py` and `cd Packages/WaoCore && swift test`. Both must pass.

## Credits

- **OpenThai2.1 ASR Edge.** [OpenThai2.1-ASR-Edge-20261205](https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205)
  by **iApp Technology**, part of OpenThai and released under the
  [OpenThai Community License 1.0](https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205/blob/783ff111a86527de0997a4ab9293a4b5fec84096/LICENSE).
  Built on OpenThai2.1 ASR Edge by iApp Technology, released under the OpenThai Community License 1.0. The app
  downloads its .nemo file from iApp (revision `783ff11`) when you choose it, and on the phone rearranges its tensors,
  unaltered, and writes its configuration and tokenizer pieces in the engine's format
  (`tools/build_typhoon_recipe.py --openthai-edge`). It has the network of Typhoon ASR Edge, so the same engine runs it.
- **Paxa PoopeyASR-50M.** [paxa-poopeyasr-50m](https://huggingface.co/paxalabs/paxa-poopeyasr-50m) by **Paxa Labs**,
  released under [CC-BY-SA-4.0](https://creativecommons.org/licenses/by-sa/4.0/): Paxa PoopeyASR by Paxa Labs. The app
  downloads `config.json` and `model.int8.safetensors` when you choose it, from the folder Paxa's own JavaScript package
  loads them from (weights.paxalabs.com), pinned by SHA-256; they are the files of Hugging Face revision `8663a4b`,
  where the model is gated behind a sign-in. The weights are used unchanged. The app ships the network as an ONNX
  graph with no weights in it: Paxa's exporter ([paxa-poopeyasr](https://github.com/paxalabs/paxa-poopeyasr), Apache-2.0,
  revision `26d86bd`) writes it from the release, and `tools/build_poopey_graph.py` points each tensor at its bytes
  in the downloaded file. Features and text follow Paxa's `onnx_transcribe.py` (Apache-2.0).
- **Typhoon ASR Edge.** [typhoon-asr-edge](https://huggingface.co/typhoon-ai/typhoon-asr-edge) by **Typhoon**
  (typhoon-ai), released under [CC-BY-SA-4.0](https://creativecommons.org/licenses/by-sa/4.0/). The app downloads it
  from typhoon-ai at setup (revision `da33d5b`), and rearranges its tensors, unaltered, on the phone. Its configuration,
  tokenizer and keyword verifiers in the engine's format are derived from Typhoon ASR Edge by **pongib**
  ([typhoon-asr-inference](https://github.com/pongib/typhoon-asr-inference/tree/b22488108e9bd7123aa94327f377cf78fa41d2dc/models/typhoon-asr-edge),
  revision `b224881`), under CC-BY-SA-4.0 as well, and the app downloads them unchanged.
- **[typhoon-asr](https://github.com/pongib/typhoon-asr-inference) 0.1.1** (Apache-2.0) runs Typhoon and OpenThai2.1 ASR Edge and ships inside
  the app, patched by `native/typhoon/engine.patch`.
- **Lomasub-open.** [lomasub-open](https://huggingface.co/lomasub/lomasub-open) by **lomasub** (Nawawit Kessaraphong,
  with Innovative Extremist Co., Ltd.), a fine-tune of OpenAI's Whisper small, released under
  [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0). The app downloads its 4-bit whisper.cpp file from lomasub
  (revision `59c72db`) when you choose it, and uses it unchanged.
- **[whisper.cpp](https://github.com/ggml-org/whisper.cpp) b5454** (the ggml authors, MIT) runs Lomasub-open and
  ships inside the app, from its own release build.
- **[ONNX Runtime](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.32.0) 1.32.0** (Microsoft, MIT) runs
  Paxa PoopeyASR-50M and ships inside the app.
- **[PoodPim](https://github.com/thirawat/PoodPim)** (MIT, Thirawat Sutalungka). The text clean-up and the
  default vocabulary and corrections lists are adapted from it.
- **Typing data** (CC0). Common Voice Thai sentences, wisesight-sentiment and PyThaiNLP's word list and Thai
  National Corpus frequencies. The keyboard's language model and word suggestions are built from them.
- **[Unicode Emoji 15.0](https://www.unicode.org/Public/emoji/15.0/emoji-test.txt)** (Unicode, Inc., Unicode
  License V3). The emoji keyboard's emoji, their names and skin tones are built from its `emoji-test.txt`.
- **[Unicode CLDR 47](https://github.com/unicode-org/cldr)** (Unicode, Inc., Unicode License V3). Emoji search
  matches the Thai names and keywords in its `annotations/th.xml` and `annotationsDerived/th.xml`.
- **[Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.1** (Andy Matuschak and the Sparkle contributors, MIT,
  with the notices of the code it bundles) updates the Mac app. Mac app only.
- **[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) 3.1.0** (Sindre Sorhus, MIT) records the
  Mac app's talk key. Mac app only.

The iPhone app shows all of this but the Mac-only packages, with each licence in full, under เครดิตและสัญญาอนุญาต at
the foot of its main screen,
and so does the website's [credits page](site/public/credits.html).
The texts live in `Packages/WaoCore/Sources/WaoInference/Resources` (each model's notice of origin with its licence,
ONNX Runtime's LICENSE and ThirdPartyNotices, which `tools/fetch_onnxruntime.sh` copies from the NuGet package, and
whisper.cpp's LICENSE, which `tools/fetch_whisper.sh` fetches)
and `Packages/WaoCore/Sources/WaoCore/Resources/THIRD_PARTY_NOTICES` (PoodPim, the typing data and Unicode).
The Mac app shows them under เกี่ยวกับ › สัญญาอนุญาต, with the licences of the Swift packages it alone links, which live
in `Apps/macOS/Licences`.

## License

The code is [MIT](LICENSE). The models, the ONNX Runtime and whisper.cpp binaries, the typing data and the emoji data keep their
own licences, listed under Credits.

<br>

<p align="center"><sub>Made in Thailand with ❤️ for Thai typists.</sub></p>
