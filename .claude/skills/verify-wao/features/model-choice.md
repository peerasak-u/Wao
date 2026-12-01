# Model choice

The `โมเดลที่ใช้` card on the main screen chooses the speech model: Typhoon ASR Edge (the default) or OpenThai2.0 ASR. Until something is chosen, OpenThai is used if it is the only one with anything on the phone. The choice is kept across launches. Choosing a model that is not on the phone downloads nothing by itself; setup step 1 then offers it. The chosen model can be cancelled and deleted from the card.

## Sub-features

- `choice-fresh` starts on Typhoon after `prepare --no-model` on a clean install.
- `choice-switch` taps a row; the radio mark moves and step 1 shows that model.
- `choice-persist` keeps the choice after a relaunch.
- `choice-missing` shows `ยังไม่ได้ดาวน์โหลด · เริ่มได้ที่ขั้นที่ 1`, and the mic test and session are off until it is there.
- `choice-download` downloads Typhoon (150 MB) with progress, pause and resume.
- `choice-remove` shows `ยกเลิกและลบที่โหลดไว้` while downloading or paused and `ลบโมเดล` (with a confirmation) when ready.
- `choice-live` switches while the keyboard session is on: it stays on if the new model is on the phone and closes if it is not.

## How to get to it (user POV)

- Open เว่า and scroll to the `โมเดลที่ใช้` card above the setup card.

## Driving it with agent-device

Preconditions:

- Baseline from `README.md`. `prepare` seeds OpenThai only, so the app starts on OpenThai, as after an update; Typhoon starts missing.
- Network access to huggingface.co and raw.githubusercontent.com for the download.

- **Choose.** Press `id=model-typhoon-asr-edge`. Step 1 shows `ดาวน์โหลด`; `id=mic-test` and `id=session-toggle` are disabled.
- **Download.** Press `ดาวน์โหลด` and wait for `พร้อมใช้บนเครื่อง`. `<data>/Library/Application Support/Models/typhoon-asr-edge/` holds `edge/` (6 files) and `translit/` (3 files) and no `.nemo` or `.pt`.
- **Use.** Run the mic test. `greeting.wav` gives `สวัสดีครับวันนี้อากาศดีมาก`.
- **Persisted.** Relaunch; the Typhoon row is selected.
- **Back.** Press `id=model-openthai2.0-asr-streaming-int8` and run the mic test again.
- **Delete.** With Typhoon chosen press `id=model-remove`, confirm `ลบโมเดล`; the directory is gone and the row says `ยังไม่ได้ดาวน์โหลด`.

## Gotchas

- The download can finish in a few seconds, before a pause can be pressed.
- The rows are disabled while a model loads or an utterance is being recorded or transcribed.
- A simulator says nothing about speed or memory on a phone: it runs Accelerate on the Mac's CPU.
