# Keyboard session

The keyboard cannot record, so the user opens a session in the app: the app holds the mic open in the background for the keyboard to use from other apps. By default the session stays open until the user closes it; the card's menu can close it after 5 minutes, 15 minutes or 1 hour idle instead. Opening the app reopens a session that died, unless the user closed it there. The keyboard's mic key also opens the app through `wao://session` when no session is live, and the card counts those trips for today.

## Sub-features

- `session-open` turns the session on by tapping the ไม้เอก on the home screen; the screen turns orange, `id=session-status` reads `พร้อมฟัง, เว่าเลย!`, and the line under the length reads `เปิดค้างไว้จนกว่าจะแตะหยุด`, or `ปิดเองถ้าไม่ได้ใช้ใน m:ss` with a time limit.
- `session-length` is the underlined phrase after `เว่า` (`id=session-length`, `จนกว่าจะหยุด` / `5 นาที` / `15 นาที` / `1 ชั่วโมง`); its menu holds `เปิดค้างไว้จนกว่าจะหยุดเอง` (default, `ปิดเองหลังไม่ได้ใช้ 5 นาที`, `15 นาที`, `1 ชั่วโมง`); an open session takes the new length at once.
- `session-auto-open` opens the session when the app comes to the foreground with a model ready and the mic allowed, unless the user last closed it with `ปิด`.
- `session-live-activity` shows the session in the Dynamic Island while it is open: the app icon on the left; nothing (ready), white dots (listening) or a spinner (transcribing) on the right. Long-press the island, or look at the Lock Screen, for one row: icon, `เว่า`, the phase, and one button `ปิด`. Tapping the row outside `ปิด` opens the session again without leaving the current app (also after the app was killed); it does nothing while the session is open. Control Center and the Action Button get the same start as `เปิดไมค์เว่า`.
- `session-trips` shows `วันนี้คีย์บอร์ดพามาเปิดแอป N ครั้ง` at the bottom of ตั้งค่า after the keyboard had to open the app today.
- `session-back-hint` shows `แตะเพื่อกลับไปเว่าต่อ` (`id=back-hint`) with an arrow up at iOS's `◀ <app>` link when the keyboard opened the app; it goes when the app is left or the ไม้เอก is tapped.
- `session-close` turns it off by tapping the ไม้เอก again.
- `session-deeplink` opens the app and starts the session from `wao://session`.
- `session-status` reflects keyboard activity (`กำลังฟัง, เว่ามาเลย` with the ไม้เอก as a live waveform, `กำลังถอดเสียง, แป๊บนึง`).
- `session-idle-timeout` closes the session after the chosen time without dictation; with the default it never does.

## How to get to it (user POV)

- Open เว่า and tap the ไม้เอก in the middle of the screen.
- Tap the mic on the เว่า keyboard in another app while no session is live; iOS opens เว่า, which starts the session.

## Driving it with agent-device

Preconditions:

- Baseline from `README.md`; app opened with `$AD open com.peerasak.wao --relaunch`; `$S state $U` shows `{"off":{}}` after `ปิด`; a fresh launch with the model ready already shows `idle`, because the app opens the session itself.

- **Open.** Tap the ไม้เอก. Run `$AD press 'id=session-toggle' --settle`. `id=session-status` reads `พร้อมฟัง, เว่าเลย!`, the button reads `ปิดเซสชัน`, and the line under the length reads `เปิดค้างไว้จนกว่าจะแตะหยุด`. `$S state $U` shows `{"idle":{"expiresAt":63113904000}}` (`Date.distantFuture`).
- **Length.** Press `id=session-length` and pick `ปิดเองหลังไม่ได้ใช้ 5 นาที`. The phrase reads `5 นาที`, the line under it `ปิดเองถ้าไม่ได้ใช้ใน 4:59` and `expiresAt` moves to about 300 s ahead.
- **Close.** Tap again. Run `$AD press 'id=session-toggle' --settle`. The button reads `เปิดเซสชัน` and the status `ยังไม่พร้อมฟัง, อย่าเพิ่งเว่า`; `$S state $U` shows `{"off":{}}` after `ปิด`; a fresh launch with the model ready already shows `idle`, because the app opens the session itself.
- **Deep link.** Close the app, then run `$AD open com.peerasak.wao wao://session`. The app comes up with the session on and `state.json` `idle`.
- **Dynamic Island.** With the session open, open Safari and capture the island with `$AD screenshot $E/x.png --pixel-density 3`, cropped to the top 180 px. To test recovery, kill the app with `xcrun simctl terminate $U com.peerasak.wao` (no agent-device equivalent), long-press the island (`$AD longpress 201 25 800`), wait 2 s for it to expand, then press the row's left half, about (120, 60) on an iPhone 17. `state.json` shows a new `idle` and Safari stays in front. `ปิด` is at about (338, 73); it turns the session `off` and clears the island.
- **Idle timeout.** Pick 5 minutes, open the session and wait past 5 minutes (`$AD wait 305000`). `state.json` returns to `{"off":{}}` and the pill reads `เปิด`.
- **Proof.** Capture `.ax.txt`, `.png` and `.bridge.txt` before opening, while idle, and after closing.

## Gotchas

- The model must be ready; without it the card says `ต้องดาวน์โหลดโมเดลก่อน จึงจะเปิดได้`.
- The countdown text changes every second, so a snapshot diff always shows it changing; assert on the prefix `พร้อมฟัง · ปิดเองใน`.
- On a simulator the background-audio keep-alive is not the device's: a session surviving in the background here does not prove it survives on an iPhone.
- The keyboard treats an `idle` state whose `expiresAt` is in the past as off.
- The model is dropped after 10 minutes unused while the mic stays open; the next dictation reloads it, so it is slower than the one before.
- Trips are read when the app comes to the foreground and when ตั้งค่า opens; `trips.jsonl` in the App Group holds them.
