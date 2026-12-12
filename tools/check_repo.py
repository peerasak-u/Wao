#!/usr/bin/env python3
"""Repo rules that used to live as prose in README.md and the verify-wao skill. Stdlib only; run from anywhere:

    python3 tools/check_repo.py

Exits 1 with one line per broken rule. Each rule names where its reason is written down in code.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
failures: list[str] = []


def fail(rule: str, message: str) -> None:
    failures.append(f"{rule}: {message}")


def read(path: str | Path) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def swift_files(*dirs: str) -> list[Path]:
    # A moved folder would otherwise pass every rule that reads it, with nothing read.
    for d in dirs:
        if not (ROOT / d).is_dir():
            fail("checked-paths", f"{d} does not exist; update tools/check_repo.py to the folder's new place")
    return sorted(p for d in dirs for p in (ROOT / d).rglob("*.swift"))


def tracked() -> list[str]:
    return subprocess.run(["git", "-C", str(ROOT), "ls-files"], capture_output=True, text=True, check=True).stdout.split()


def target_block(project: str, target: str) -> str:
    match = re.search(rf"^  {target}:\n((?:    .*\n|\n)*)", project, re.M)
    return match.group(1) if match else ""


# The keyboard extension cannot record and has a small memory limit, so it is UI only: no speech engine, no audio.
def keyboard_is_ui_only() -> None:
    banned = re.compile(r"^\s*import\s+(WaoInference|AVFoundation|AVFAudio|Speech)\b", re.M)
    for path in swift_files("Apps/iOS/Keyboard", "Apps/iOS/Shared", "Apps/Ink"):
        for m in banned.finditer(path.read_text(encoding="utf-8")):
            fail("keyboard-ui-only", f"{path.relative_to(ROOT)} imports {m.group(1)}; the keyboard is UI only, the app records and transcribes")
    project = read("project.yml")
    if "product: WaoInference" in target_block(project, "WaoKeyboard"):
        fail("keyboard-ui-only", "project.yml links WaoInference into WaoKeyboard")
    # WaoTyping carries the typing model and emoji data; only the keyboard ships them (Package.swift).
    if "product: WaoTyping" in target_block(project, "Wao"):
        fail("typing-keyboard-only", "project.yml links WaoTyping into the app; it would ship the typing model twice")


# The Mac app dictates and never types, so it does not ship the keyboard's typing model; and it builds from its own
# folder, the shared ink layer (Apps/Ink) and the package only, so nothing of the iPhone app's reaches it otherwise.
def mac_app_stands_alone() -> None:
    project = read("project.yml")
    block = target_block(project, "WaoMac")
    if not block:
        fail("mac-app", "project.yml has no WaoMac target; update tools/check_repo.py if it moved")
    if "product: WaoTyping" in block:
        fail("typing-keyboard-only", "project.yml links WaoTyping into WaoMac; the Mac app has no keyboard")
    if "Apps/iOS" in block:
        fail("mac-app", "project.yml builds WaoMac from Apps/iOS; anything both apps need goes in Packages/WaoCore, or Apps/Ink for the look")
    for path in swift_files("Apps/macOS"):
        if re.search(r"^\s*import\s+WaoTyping\b", path.read_text(encoding="utf-8"), re.M):
            fail("typing-keyboard-only", f"{path.relative_to(ROOT)} imports WaoTyping; the Mac app has no keyboard")
    # Installed copies poll this URL forever; moving the appcast strands them on their version.
    feed = re.search(r"SUFeedURL: https://wao\.peerasak\.com/(\S+)", block)
    if not feed or not (ROOT / "site/public" / feed.group(1)).is_file():
        fail("mac-appcast", "WaoMac's SUFeedURL must be https://wao.peerasak.com/<path> with the appcast at site/public/<path>")
    # The site's download button and Sparkle must hand out the same DMG: the newest item in the appcast.
    appcast, redirects = ROOT / "site/public/mac/appcast.xml", ROOT / "site/public/_redirects"
    newest = re.search(r'<enclosure url="([^"]+)"', appcast.read_text(encoding="utf-8")) if appcast.is_file() else None
    download = re.search(r"^/mac/download (\S+) 302$", redirects.read_text(encoding="utf-8"), re.M) if redirects.is_file() else None
    if newest and (not download or download.group(1) != newest.group(1)):
        fail("mac-download", "site/public/_redirects must send /mac/download to the appcast's newest DMG; tools/release_mac.sh writes both")


# MIT and its kin require the notice to ship with every copy: each package WaoMac links shows its licence in About.
def mac_packages_are_credited() -> None:
    linked = set(re.findall(r"^      - package: (\w+)$", target_block(read("project.yml"), "WaoMac"), re.M)) - {"WaoCore"}
    listed = set(re.findall(r'\.package\(name: "(\w+)"', read("Apps/macOS/Settings/Licence.swift")))
    for name in sorted(linked - listed):
        fail("mac-licences", f"WaoMac links {name} but Apps/macOS/Settings/Licence.swift does not list its licence")
    for name in sorted(listed - linked):
        fail("mac-licences", f"Apps/macOS/Settings/Licence.swift lists {name}, which WaoMac no longer links")
    for name in sorted(linked | listed):
        if not (ROOT / f"Apps/macOS/Licences/{name}-LICENSE.txt").is_file():
            fail("mac-licences", f"Apps/macOS/Licences/{name}-LICENSE.txt is missing; copy it from the pinned version")


# Bridge.swift: each App Group file has exactly one writer. The app's DictationSession writes everything the app
# shares; the keyboard's KeyboardModel writes only commands (`write(Command)`) and trips (`append`).
APP_WRITER, KEYBOARD_WRITER, KEYBOARD_METHODS = "Apps/iOS/App/DictationSession.swift", "Apps/iOS/Keyboard/KeyboardModel.swift", {"write", "append"}


def bridge_has_one_writer_per_file() -> None:
    call = re.compile(r"\bbridge\??\.((?:write|append|remove|clear)\w*)\(")
    for path in swift_files("Apps/iOS/App", "Apps/iOS/Keyboard", "Apps/iOS/Session", "Apps/iOS/Widgets", "Apps/iOS/Shared"):
        rel, text = str(path.relative_to(ROOT)), path.read_text(encoding="utf-8")
        for m in call.finditer(text):
            method = m.group(1)
            if rel == KEYBOARD_WRITER and method not in KEYBOARD_METHODS:
                fail("bridge-one-writer", f"{rel} calls Bridge.{method}; the keyboard writes only command.json and trips.jsonl")
            elif rel == APP_WRITER and method == "append":
                fail("bridge-one-writer", f"{rel} appends a trip; trips.jsonl belongs to the keyboard")
            elif rel not in (APP_WRITER, KEYBOARD_WRITER):
                fail("bridge-one-writer", f"{rel} calls Bridge.{method}; only DictationSession (app) and KeyboardModel "
                     "(keyboard) write to the App Group")
        if rel.startswith("Apps/iOS/Keyboard/") and re.search(r"\.write\((SessionState|\.(idle|listening|transcribing|done|failed|off)\b)", text):
            fail("bridge-one-writer", f"{rel} writes a SessionState; state.json belongs to the app")
        if rel.startswith("Apps/iOS/App/") and re.search(r"\.write\((Command\(|command\))", text):
            fail("bridge-one-writer", f"{rel} writes a Command; command.json belongs to the keyboard")


# The App Group carries a fixed set of channels. Something that belongs to one utterance (what was heard, the model
# transcribing it) goes in SessionState, which state.json replaces whole at every phase; a side file or defaults key
# has its own lifetime and goes stale. Add a channel here only for data that outlives an utterance, like a setting.
BRIDGE_FILES = {"command.json", "state.json", "level", "trips.jsonl"}
GROUP_DEFAULTS = {"Apps/iOS/Shared/KeyHaptics.swift"}


def app_group_channels_are_fixed() -> None:
    bridge = "Packages/WaoCore/Sources/WaoCore/Bridge.swift"
    for name in sorted(set(re.findall(r'directory\.appendingPathComponent\("([^"]+)"\)', read(bridge))) - BRIDGE_FILES):
        fail("app-group-channels", f"{bridge} adds App Group file {name}; per-utterance data goes in SessionState")
    for path in swift_files("Apps/iOS/App", "Apps/iOS/Keyboard", "Apps/iOS/Session", "Apps/iOS/Widgets", "Apps/iOS/Shared", "Packages/WaoCore/Sources"):
        rel, text = str(path.relative_to(ROOT)), path.read_text(encoding="utf-8")
        if rel not in GROUP_DEFAULTS and re.search(r"UserDefaults\(suiteName:", text):
            fail("app-group-channels", f"{rel} opens App Group defaults; per-utterance data goes in SessionState, "
                 "settings in an existing channel")
        if rel != bridge and "forSecurityApplicationGroupIdentifier" in text:
            fail("app-group-channels", f"{rel} opens the App Group container itself; go through Bridge")


# No weights ship in the app: every model is downloaded, pinned and checked (SpeechModel.swift, ModelCreditTests).
# A network graph whose tensors are external data in a downloaded file may ship (tools/build_poopey_graph.py): it lives
# in WaoInference's resources and stays far below the size of any speech model's weights.
GRAPHS, GRAPH_LIMIT = "Packages/WaoCore/Sources/WaoInference/Resources/", 256_000


def no_weights_in_repo() -> None:
    weights = re.compile(r"\.(onnx|onnx\.data|safetensors|nemo|pt|ckpt|gguf)$|(^|/)ggml[^/]*\.bin$")
    for path in tracked():
        if path.endswith(".onnx") and path.startswith(GRAPHS) and (ROOT / path).stat().st_size < GRAPH_LIMIT:
            continue
        if weights.search(path):
            fail("no-weights", f"{path} looks like model weights; models are downloaded, never committed or bundled")
        elif path.startswith(("Apps/iOS/App/", "Apps/iOS/Keyboard/", "Packages/WaoCore/Sources/")) and (ROOT / path).is_file() \
                and (ROOT / path).stat().st_size > 10_000_000:
            fail("no-weights", f"{path} is over 10 MB; bundled resources stay small (thai-typing.bin is ~7 MB)")


# README states versions; the scripts and manifests are the source. Keep them equal.
def readme_matches_pins() -> None:
    readme = read("README.md")
    pins = {
        "ONNX Runtime": re.search(r"^VERSION=(\S+)", read("tools/fetch_onnxruntime.sh"), re.M).group(1),
        "whisper.cpp": re.search(r"^TAG=(\S+)", read("tools/fetch_whisper.sh"), re.M).group(1),
        "typhoon-asr": re.search(r"^VERSION=(\S+)", read("tools/build_typhoon.sh"), re.M).group(1),
        "Swift": re.search(r"swift-tools-version:(\S+)", read("Packages/WaoCore/Package.swift")).group(1),
        "iOS": re.search(r'iOS: "(\d+)', read("project.yml")).group(1) + "+",
    }
    for name, version in pins.items():
        if not re.search(rf"{re.escape(name)}(\]\([^)]*\))?\W{{1,3}}{re.escape(version)}", readme):
            fail("readme-pins", f"README.md does not say {name} {version}, the version the build pins")


# Every tools/ path the README names must exist.
def readme_paths_exist() -> None:
    for ref in sorted(set(re.findall(r"(?<![\w/.])(tools/[\w./-]+\w)", read("README.md") + read("AGENTS.md")))):
        if not (ROOT / ref).exists():
            fail("doc-paths", f"README.md or AGENTS.md names {ref}, which does not exist")


# The iOS 27 keyboard and emoji grid are checked by forcing OSGeneration.current locally; the override must never be
# committed, and the emoji grid must follow the same generation as the keys.
def emoji_system_not_forced() -> None:
    text = read("Packages/WaoCore/Sources/WaoTyping/Typing.swift")
    block = re.search(r"static let current: OSGeneration = \{(.+?)\n    \}\(\)", text, re.S)
    if not block or "operatingSystemVersion" not in block.group(1):
        fail("emoji-system", "Typing.swift: OSGeneration.current must come from the running OS, not a forced case")
    if not re.search(r"typealias System = OSGeneration", read("Apps/iOS/Keyboard/EmojiPanel.swift")):
        fail("emoji-system", "Apps/iOS/Keyboard/EmojiPanel.swift: EmojiMetrics.System must be OSGeneration, so the grid follows the keys")


def main() -> int:
    for rule in (keyboard_is_ui_only, mac_app_stands_alone, mac_packages_are_credited, bridge_has_one_writer_per_file,
                 app_group_channels_are_fixed, no_weights_in_repo, readme_matches_pins, readme_paths_exist, emoji_system_not_forced):
        rule()
    for line in failures:
        print(line)
    print(f"check_repo: {'FAIL' if failures else 'OK'} ({len(failures)} problem{'s' * (len(failures) != 1)})")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
