# Wao

- Done means `python3 tools/check_repo.py` and `cd Packages/WaoCore && swift test` pass, plus `cargo test --release` in `native/typhoon` when that changes. There is no CI, so run them locally before merging; each failing rule says why.
- First build needs the vendored engines: `tools/fetch_onnxruntime.sh && tools/fetch_whisper.sh && tools/build_typhoon.sh`. The app: `xcodegen generate`, then the `Wao` scheme.
