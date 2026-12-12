---
name: debug-mac-app
description: Diagnose a bug in the Wao for Mac app the maintainer is running. Use it when the pill or overlay doesn't show, the mic light or menu bar icon misbehaves, dictation pastes the wrong thing or nothing, or anything else goes wrong in the installed /Applications/Wao.app, before you probe, toggle or rebuild it.
---

# Debug Wao for Mac

The maintainer is usually typing with Wao while you debug it. Everything here watches their copy and never drives it.

## Never drive their copy

- Don't send `waomac://toggle` (or any `waomac://` URL that records) or press the talk key on the running app. A recording pastes with ⌘V into whatever app is in front, such as their chat, and it can collide with their own dictation.
- Don't launch a second Release Wao while theirs runs. Both listen for the same talk key and URLs. A Debug build is "Wao Dev" (`com.peerasak.wao.mac.dev`, `waomacdev://`) with its own settings and permissions, so it can run beside theirs as long as its ปุ่มพูด and ปุ่มเรียบเรียง (settings › ปุ่มลัด, `waomacdev://settings/keys`) differ from theirs.
- To exercise a code path yourself, copy the code into a scratch process: for example a scratch app that builds a panel with the same settings. The `WAO_FAKE_MIC` + `waomac://toggle` recipe is only for a Debug build when the maintainer isn't working on the Mac.

## Find the facts first

- Installed version: `defaults read /Applications/Wao.app/Contents/Info.plist CFBundleShortVersionString` (and `CFBundleVersion`).
- PID: `pgrep -x Wao`. `ps | grep wao` mostly finds Simulator keyboard extensions.
- Logs: run `/usr/bin/log`, never bare `log`, which is a zsh builtin that fails with "too many arguments". Filter by `processID == <pid> AND subsystem == "com.peerasak.wao.mac"`. Without the subsystem the process log is flooded with TCC and CoreAudio lines. Each dictation logs "Recording from …" and "Recorded N s".
- Windows: filter `CGWindowListCopyWindowInfo` by `kCGWindowOwnerPID`. The owner name is เว่า, not Wao. The pill is the layer-25 panel, 440×160.
- Swift probes that call CG window or ScreenCaptureKit APIs need `_ = NSApplication.shared` first, or they crash with `CGS_REQUIRE_INIT`. Build with `swiftc`; top-level `await` needs a file named `main.swift`.

## Catch an intermittent bug

If the bug doesn't show when you look, don't trigger the app to make it happen. Start a watcher keyed to the app's own log line, then ask the maintainer to use Wao normally:

```sh
swiftc -o <scratch>/watch_pill .claude/skills/debug-mac-app/scripts/watch_pill.swift
<scratch>/watch_pill <scratch>/shots <wao-pid>   # run in the background
```

Each line records whether the pill was on screen, where, the pointer and the front app, with a cropped screenshot.

When you ask the maintainer to try something, say beforehand which outcome points to which cause, so one try settles it. For example: "move the pointer to the other display and dictate: if the pill moves there but still doesn't show, the show call runs and the window is placed wrong; if it doesn't move, the status isn't reaching the overlay."

## If quitting and reopening fixes it

Ask this early. A yes means state went stale in a long-lived object, not a bad input. Compare the live object with a fresh one built with identical settings, in a scratch process, before working through theories.

A window that is ordered front with alpha 1 but never appears can have lost its all-Spaces membership, despite `.canJoinAllSpaces`, typically after the displays sleep and wake. The app's own flags only show what it asked for; ask the window server:

```sh
swiftc -o <scratch>/spaces .claude/skills/debug-mac-app/scripts/spaces.swift
<scratch>/spaces <window-id> [<window-id> …]   # Spaces per window, then every display's Spaces
```

A live window on one Space while a fresh one is on all of them is this fault. Look for `kCGSDisplayWillSleep`/`DidWake` in the log to date it.

## After the fix

- If the fix recreates the object instead of repairing it, also log the state that showed the fault (for a window: its Spaces count and whether it is on screen), so a recurrence shows up in the log rather than starting this hunt again.
- The WaoCore tests don't cover `Apps/macOS`. Build the `WaoMac` scheme, and rerun any scratch harness from the hunt against the new code.
- A fresh install clears a bug that builds up over time, so "installed it and it worked" doesn't confirm the fix. Say which repro wasn't run.
