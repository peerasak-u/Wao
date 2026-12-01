"""Prints the licence texts of every crate linked into WaoTyphoon.xcframework. Run by tools/build_typhoon.sh."""
import json
import subprocess
import sys
from pathlib import Path

crate = Path(sys.argv[1])
meta = json.loads(subprocess.run(
    ["cargo", "metadata", "--locked", "--format-version", "1", "--filter-platform", "aarch64-apple-ios"],
    cwd=crate, check=True, capture_output=True, text=True).stdout)
packages = {p["id"]: p for p in meta["packages"]}
nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}

# What ends up in the binary: normal dependencies, not the build scripts' or the procedural macros'.
linked, todo = set(), [meta["resolve"]["root"]]
while todo:
    pid = todo.pop()
    if pid in linked or any(t["kind"] == ["proc-macro"] for t in packages[pid]["targets"]):
        continue
    linked.add(pid)
    todo += [d["pkg"] for d in nodes[pid]["deps"] if any(k["kind"] is None for k in d["dep_kinds"])]

print("""The Typhoon speech engine in this app is the Rust crate typhoon-asr with the crates below, linked as one
static library. typhoon-asr was modified for this app (native/typhoon/engine.patch in the app's source): its
Accelerate kernels are also compiled for iOS, and a keyword hit also reports the characters it replaces.""")
# One copy of each text, headed by every crate that carries it: most Apache-2.0 files are the same.
texts: dict[str, list[str]] = {}
for p in sorted((packages[i] for i in linked), key=lambda p: (p["name"], p["version"])):
    if p["id"] == meta["resolve"]["root"]:
        continue
    print(f"- {p['name']} {p['version']}, {p['license']}" + (f", {p['repository']}" if p["repository"] else ""))
    folder = Path(p["manifest_path"]).parent
    files = sorted(f for f in folder.iterdir() if f.is_file() and f.name.upper().startswith(("LICEN", "COPYING", "NOTICE", "UNLICENSE")))
    for f in files:
        texts.setdefault("\n".join(l.rstrip() for l in f.read_text(errors="replace").strip().splitlines()), []).append(f"{p['name']} ({f.name})")
    if not files:
        texts.setdefault(f"The package carries no licence file. Its manifest declares {p['license']} and names as authors "
                         f"{', '.join(p['authors']) or 'nobody'}.", []).append(p["name"])
print("- the Rust standard library, MIT OR Apache-2.0, https://github.com/rust-lang/rust, Copyright (c) The Rust Project Contributors")
for text, users in texts.items():
    print("\n" + "=" * 80 + "\n" + ", ".join(users) + "\n\n" + text)
