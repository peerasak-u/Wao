# Wao

- Done means `python3 tools/check_repo.py` and `cd Packages/WaoCore && swift test` pass, plus `cargo test --release` in `native/typhoon` when that changes. There is no CI, so run them locally before merging; each failing rule says why.
- First build needs the vendored engines: `tools/fetch_onnxruntime.sh && tools/fetch_whisper.sh && tools/build_typhoon.sh`. The apps: `xcodegen generate`, then the `Wao` scheme (iOS) or `WaoMac` (Mac).
- Apps live under `Apps/<platform>/` and share `Packages/WaoCore`. Code that more than one app needs goes in the package, not in an app folder. README's "Repository layout" lists what each folder holds.
- Releasing the Mac app: follow `.claude/skills/release-mac/SKILL.md`. `tools/release_mac.sh` builds; publishing is ordered and needs the maintainer's go-ahead.
