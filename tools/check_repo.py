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
SKILL = ROOT / ".claude/skills/verify-wao"
failures: list[str] = []


def fail(rule: str, message: str) -> None:
    failures.append(f"{rule}: {message}")


def read(path: str | Path) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def swift_files(*dirs: str) -> list[Path]:
    return sorted(p for d in dirs for p in (ROOT / d).rglob("*.swift"))


def tracked() -> list[str]:
    return subprocess.run(["git", "-C", str(ROOT), "ls-files"], capture_output=True, text=True, check=True).stdout.split()


def target_block(project: str, target: str) -> str:
    match = re.search(rf"^  {target}:\n((?:    .*\n|\n)*)", project, re.M)
    return match.group(1) if match else ""


# The keyboard extension cannot record and has a small memory limit, so it is UI only: no speech engine, no audio.
def keyboard_is_ui_only() -> None:
    banned = re.compile(r"^\s*import\s+(WaoInference|AVFoundation|AVFAudio|Speech)\b", re.M)
    for path in swift_files("Keyboard", "Shared"):
        for m in banned.finditer(path.read_text(encoding="utf-8")):
            fail("keyboard-ui-only", f"{path.relative_to(ROOT)} imports {m.group(1)}; the keyboard is UI only, the app records and transcribes")
    project = read("project.yml")
    if "product: WaoInference" in target_block(project, "WaoKeyboard"):
        fail("keyboard-ui-only", "project.yml links WaoInference into WaoKeyboard")
    # WaoTyping carries the typing model and emoji data; only the keyboard ships them (Package.swift).
    if "product: WaoTyping" in target_block(project, "Wao"):
        fail("typing-keyboard-only", "project.yml links WaoTyping into the app; it would ship the typing model twice")


# Bridge.swift: each App Group file has exactly one writer.
BRIDGE_WRITERS = {
    "App/DictationSession.swift": {"write", "writeLevel"},  # state.json, level
    "Keyboard/KeyboardModel.swift": {"write", "append"},  # command.json, trips.jsonl
}


def bridge_has_one_writer_per_file() -> None:
    call = re.compile(r"\bbridge\??\.(write|writeLevel|append)\(")
    for path in swift_files("App", "Keyboard", "Session", "Widgets", "Shared"):
        rel = str(path.relative_to(ROOT))
        for m in call.finditer(path.read_text(encoding="utf-8")):
            if m.group(1) not in BRIDGE_WRITERS.get(rel, set()):
                fail("bridge-one-writer", f"{rel} calls Bridge.{m.group(1)}; only DictationSession writes state/level "
                     "and only KeyboardModel writes command/trips (extend BRIDGE_WRITERS only if ownership really moves)")
    for path in swift_files("Keyboard"):
        if re.search(r"\.write\((SessionState|\.(idle|listening|transcribing|done|failed|off)\b)", path.read_text(encoding="utf-8")):
            fail("bridge-one-writer", f"{path.relative_to(ROOT)} writes a SessionState; state.json belongs to the app")
    for path in swift_files("App"):
        if re.search(r"\.write\(Command\(", path.read_text(encoding="utf-8")):
            fail("bridge-one-writer", f"{path.relative_to(ROOT)} writes a Command; command.json belongs to the keyboard")


# No weights ship in the app: every model is downloaded, pinned and checked (SpeechModel.swift, ModelCreditTests).
def no_weights_in_repo() -> None:
    weights = re.compile(r"\.(onnx|onnx\.data|safetensors|nemo|pt|ckpt|gguf)$|(^|/)ggml[^/]*\.bin$")
    for path in tracked():
        if weights.search(path):
            fail("no-weights", f"{path} looks like model weights; models are downloaded, never committed or bundled")
        elif path.startswith(("App/", "Keyboard/", "Packages/WaoCore/Sources/")) and (ROOT / path).is_file() \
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


def skill_docs() -> list[Path]:
    return sorted(SKILL.rglob("*.md")) if SKILL.exists() else []


def accessibility_ids() -> set[str]:
    ids: set[str] = set()
    for path in swift_files("App", "Keyboard", "Widgets", "Session"):
        text = path.read_text(encoding="utf-8")
        ids |= set(re.findall(r'accessibilityIdentifier\("([a-z0-9.-]+)"\)', text))
        ids |= set(re.findall(r'\bid: "([a-z0-9.-]+)"', text))
    models = re.findall(r'^\s*case \w+ = "([^"]+)"', read("Packages/WaoCore/Sources/WaoInference/SpeechModel.swift"), re.M)
    return ids | {f"model-{m}" for m in models}


# The skill drives the app by accessibility id; a renamed id must fail here, not halfway through a simulator run.
def skill_handles_exist() -> None:
    ids = accessibility_ids()
    for doc in skill_docs():
        for handle in sorted(set(re.findall(r"\bid=([a-z0-9][a-z0-9.-]*[a-z0-9])", doc.read_text(encoding="utf-8")))):
            if handle not in ids:
                fail("skill-handles", f"{doc.relative_to(ROOT)} drives id={handle}, which no accessibilityIdentifier sets")


# Paths and helper subcommands the docs tell an agent to run must exist.
def doc_commands_exist() -> None:
    helper = SKILL / "scripts/wao-verify"
    subcommands = set(re.findall(r"^  ([a-z-]+)\) shift", helper.read_text(encoding="utf-8"), re.M)) if helper.exists() else set()
    for doc in skill_docs() + [ROOT / "README.md"]:
        text = doc.read_text(encoding="utf-8")
        for ref in sorted(set(re.findall(r"(?<![\w/.])((?:tools|scripts)/[\w.-]+\w)", text))):
            base = SKILL if ref.startswith("scripts/") else ROOT
            if not (base / ref).exists():
                fail("doc-paths", f"{doc.relative_to(ROOT)} names {ref}, which does not exist")
        for sub in sorted(set(re.findall(r"\$S ([a-z-]+)", text))):
            if sub not in subcommands:
                fail("doc-paths", f"{doc.relative_to(ROOT)} runs `$S {sub}`, which wao-verify does not have")


# Thai labels the recipes match on must still be in the app's source (or a sample's expected text).
def skill_labels_exist() -> None:
    corpus = "\n".join(p.read_text(encoding="utf-8") for p in swift_files("App", "Keyboard", "Widgets", "Session", "Shared", "Packages/WaoCore/Sources"))
    # The model drops the spaces of a sample's expected text, so a recipe may quote it either way.
    corpus += "\n".join(re.sub(r"\s+", "", p.read_text(encoding="utf-8")) for p in (ROOT / "samples").glob("*.txt"))
    thai = re.compile(r"[฀-๿]")
    for doc in skill_docs():
        for label in sorted(set(re.findall(r"`([^`\n]+)`", doc.read_text(encoding="utf-8")))):
            # Commands, JSON and short strings a recipe types (`ไท่`) are not labels.
            if label.startswith(("$", "/", "{")) or len(thai.findall(label)) <= 4:
                continue
            # Placeholders (`<n>`, `N`, `m:ss`, numbers) stand for values the app fills in, and the app often builds a
            # label from several strings, so each whitespace-separated Thai run must be in the source on its own.
            text = re.sub(r"<[^>]+>|\bN\b|\bm:ss\b|\d+(:\d+)?|\.\.\.|…|[,'·!]", " ", label)
            for piece in text.split():
                if thai.search(piece) and piece not in corpus:
                    fail("skill-labels", f"{doc.relative_to(ROOT)} expects `{label}`; `{piece}` is not in the source")
                    break


# Every feature recipe has the same shape and is listed in the map, so an agent can find and follow it.
FEATURE_SECTIONS = ["Sub-features", "How to get to it (user POV)", "Driving it with agent-device", "Gotchas"]


def feature_files_are_indexed() -> None:
    features = SKILL / "features"
    if not features.exists():
        return
    index = (features / "README.md").read_text(encoding="utf-8")
    for path in sorted(features.glob("*.md")):
        if path.name == "README.md":
            continue
        text = path.read_text(encoding="utf-8")
        if f"(./{path.name})" not in index:
            fail("feature-map", f"{path.relative_to(ROOT)} is not linked from features/README.md")
        sections = re.findall(r"^## (.+)$", text, re.M)
        if not text.startswith("# ") or sections != FEATURE_SECTIONS:
            fail("feature-map", f"{path.relative_to(ROOT)} needs an H1 and exactly these H2s: {', '.join(FEATURE_SECTIONS)}")


# The iOS 27 emoji grid is checked by forcing EmojiMetrics.System.current locally; the override must never be committed.
def emoji_system_not_forced() -> None:
    text = read("Keyboard/EmojiPanel.swift")
    line = re.search(r"static let current: System = (.+)", text)
    if not line or "operatingSystemVersion" not in line.group(1):
        fail("emoji-system", "Keyboard/EmojiPanel.swift: EmojiMetrics.System.current must come from the running OS, not a forced case")


def main() -> int:
    for rule in (keyboard_is_ui_only, bridge_has_one_writer_per_file, no_weights_in_repo, readme_matches_pins,
                 skill_handles_exist, doc_commands_exist, skill_labels_exist, feature_files_are_indexed,
                 emoji_system_not_forced):
        rule()
    for line in failures:
        print(line)
    print(f"check_repo: {'FAIL' if failures else 'OK'} ({len(failures)} problem{'s' * (len(failures) != 1)})")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
