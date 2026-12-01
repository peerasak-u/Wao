#!/bin/sh
# Builds Packages/WaoCore/Vendor/WaoTyphoon.xcframework (iOS device, iOS simulator, macOS): the typhoon-asr Rust
# engine behind the C ABI in native/typhoon. It is code only; the app downloads the model's weights itself.
# The engine comes from crates.io, pinned by hash, with native/typhoon/engine.patch on top:
#   - its Accelerate kernels are compiled for macOS only; the patch compiles them for iOS too
#   - a keyword hit also says which characters it replaces, so the app can splice it in itself
# The licences of everything linked in go into WaoInference's resources.
# Needs Rust 1.90 or newer (https://rustup.rs).
set -eu

VERSION=0.1.1
SHA256=3696456d283c8b753bba7995ef13dfc8e53afc8bd454b69743e299b4de3acb80
URL="https://static.crates.io/crates/typhoon-asr/typhoon-asr-$VERSION.crate"

root="$(cd "$(dirname "$0")/.." && pwd)"
crate="$root/native/typhoon"
vendor="$root/Packages/WaoCore/Vendor"
out="$vendor/WaoTyphoon.xcframework"
stamp="$vendor/typhoon.version"
cache="$root/.model-cache/typhoon-asr-$VERSION"
notices="$root/Packages/WaoCore/Sources/WaoInference/Resources/typhoon-ThirdPartyNotices.txt"

want="$(cat "$0" "$crate/engine.patch" "$crate/Cargo.toml" "$crate/Cargo.lock" "$crate"/src/*.rs "$crate"/include/* | shasum -a 256 | cut -d' ' -f1)"
if [ -d "$out" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$want" ] && [ -f "$notices" ]; then
  echo "typhoon-asr $VERSION already at $out"
  exit 0
fi
command -v cargo >/dev/null || { echo "Rust is missing; install it from https://rustup.rs" >&2; exit 1; }

mkdir -p "$cache"
archive="$cache/typhoon-asr.crate"
if [ ! -f "$archive" ] || [ "$(shasum -a 256 "$archive" | cut -d' ' -f1)" != "$SHA256" ]; then
  curl -sSfL -o "$archive.part" "$URL"
  mv "$archive.part" "$archive"
fi
actual="$(shasum -a 256 "$archive" | cut -d' ' -f1)"
[ "$actual" = "$SHA256" ] || { echo "sha256 mismatch: $actual" >&2; exit 1; }

rm -rf "$crate/engine"
mkdir -p "$crate/engine"
tar xzf "$archive" -C "$crate/engine" --strip-components 1
patch -s -p1 -d "$crate/engine" < "$crate/engine.patch"

ios_target="$(awk '/deploymentTarget:/ { getline; gsub(/[^0-9.]/, ""); print; exit }' "$root/project.yml")"
targets="aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin"
rustup target add $targets >/dev/null 2>&1 || true
for t in $targets; do
  echo "building for $t"
  (cd "$crate" && IPHONEOS_DEPLOYMENT_TARGET="$ios_target" MACOSX_DEPLOYMENT_TARGET=14.0 \
    cargo build --locked --release --lib --target "$t" --quiet)
done

built="$crate/target"
mkdir -p "$built/ios-sim"
lipo -create "$built/aarch64-apple-ios-sim/release/libwao_typhoon.a" "$built/x86_64-apple-ios/release/libwao_typhoon.a" \
  -output "$built/ios-sim/libwao_typhoon.a"
rm -rf "$out"
mkdir -p "$vendor"
xcodebuild -create-xcframework \
  -library "$built/aarch64-apple-ios/release/libwao_typhoon.a" -headers "$crate/include" \
  -library "$built/ios-sim/libwao_typhoon.a" -headers "$crate/include" \
  -library "$built/aarch64-apple-darwin/release/libwao_typhoon.a" -headers "$crate/include" \
  -output "$out" >/dev/null

python3 -I "$root/tools/typhoon_notices.py" "$crate" > "$notices"
echo "$want" > "$stamp"
echo "typhoon-asr $VERSION written to $out"
