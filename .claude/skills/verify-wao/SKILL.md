---
name: verify-wao
description: Drive เว่า (Wao, com.peerasak.wao), the offline Thai dictation keyboard for iOS, in an iOS Simulator and capture proof. Use when a change to the container app (mic test, keyboard session, model download, vocabulary) or the WaoKeyboard extension (voice/typing layouts) must be shown working in the real app, not only in `swift test`.
---

# Verify เว่า in the iOS Simulator

The container app `com.peerasak.wao` owns the mic and the model; the keyboard `com.peerasak.wao.keyboard` is UI only and talks to it through the App Group (`command.json` from the keyboard, `state.json` from the app). The simulator has no usable mic: Debug builds play `WAO_FAKE_MIC=<16 kHz mono wav>` into every utterance at real-time pace.

Two tools, never mixed up:

- `S=.claude/skills/verify-wao/scripts/wao-verify` (host side: build, install, seed, doctor, bridge state, evidence, cleanup). Run it with no arguments for usage.
- `agent-device` for every UI action and screenshot. Load `mcp__t3-code__device_list` and `mcp__t3-code__device_open` with ToolSearch; `device_open` returns its path. Set `AD=<that path>`. Never tap with `simctl`/`idb`.

## Launch

1. Pick a simulator from `device_list` that no other thread has open; one made with `simctl create` is not in that list. `device_open` it and set `U=<udid>`.
2. `WAO_VERIFY_UDID=$U $S build` once per code change (about 25 s warm, about 2 minutes the first time).
3. `$S prepare $U [samples/<clip>.wav] [--no-model]`. `samples/<clip>.txt` holds each clip's expected words. `--no-model` is the fresh-install state, for the download feature only.
4. `$S doctor $U` must end `doctor: OK`. Run it again whenever anything looks off.
5. `$AD open com.peerasak.wao --relaunch`. Ready means the home screen shows `id=session-toggle`, not `ยังเว่าไม่ได้`. The first mic tap loads the model (about 1 s), so the first test is slower.

## Drive

Use `id=` selectors (`grep -rn accessibilityIdentifier App` lists them; `tools/check_repo.py` keeps the recipes' ids and labels in step with the code), then labels, then refs from `$AD snapshot -i`. Keyboard-extension keys are not in the accessibility tree: tap them by point coordinates from a fresh `$AD screenshot`, which saves the 1x points `press x y` takes.

[`features/README.md`](features/README.md) indexes the recipes. Pick the feature file and follow its `Driving it` bullets. A proof that drives one entry point is incomplete when the feature lists others.

## Evidence

```sh
E=$($S evidence <feature-id>)          # build/verify-evidence/<timestamp>-<feature-id>/, survives cleanup
$AD snapshot -i > $E/01-before.ax.txt; $AD screenshot $E/01-before.png; $S state $U > $E/01-before.bridge.txt
```

- Drive the real user path. Don't call internal setters, write `command.json` yourself, or edit `vocabulary.json` to fake a result.
- Capture numbered before / during / after triples (snapshot, screenshot, bridge state). A mutation also needs a second view: the stored file in the data or App Group container, or the screen after a relaunch.
- The fake mic is the one allowed mock; everything after `AudioCapture` is real. Name the wav in the report and compare words with its `.txt`, not spacing: the model drops the spaces.
- A simulator proof does not cover real-mic capture, background audio keep-alive on a device, or the extension's memory limit on hardware. Say so when the change touches them.
- Report an unreachable path with the command tried and the unmet precondition; never report it as verified through another path.

## Cleanup

`$S cleanup $U`, then `device_close` the simulator (`shutdown: true` only if you booted it). Never `killall Simulator` or kill by process name. Keyboard settings you changed (เว่า added, Full Access) stay with that simulator; say so in the report.
