#!/bin/sh
# Builds Packages/WaoCore/Vendor/whisper.xcframework (iOS device, iOS simulator, macOS) from whisper.cpp's own
# release build, pinned by hash. It runs lomasub-open, a Whisper model; the app downloads the weights itself.
# The release also carries tvOS and visionOS slices, which the app does not need, so only three are kept.
# whisper.cpp's LICENSE, from the same tag and pinned likewise, goes into WaoInference's resources.
set -eu

TAG=b5454
SHA256=e57f8c48933000acabc13bb913fbe82805d483a2deff692cc6738836bd92393b
URL="https://github.com/ggml-org/whisper.cpp/releases/download/$TAG/whisper-$TAG-xcframework.zip"
LICENSE_SHA256=94f29bbed6a22c35b992c5c6ebf0e7c92f13b836b90f36f461c9cf2f0f1d010d
LICENSE_URL="https://raw.githubusercontent.com/ggml-org/whisper.cpp/$TAG/LICENSE"

root="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$root/Packages/WaoCore/Vendor"
out="$vendor/whisper.xcframework"
stamp="$vendor/whisper.version"
cache="$root/.model-cache/whisper-$TAG"
licence="$root/Packages/WaoCore/Sources/WaoInference/Resources/whisper.cpp-LICENSE.txt"

if [ -d "$out" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$TAG" ] && [ -f "$licence" ]; then
  echo "whisper.cpp $TAG already at $out"
  exit 0
fi

fetch() { # url sha256 file
  if [ ! -f "$3" ] || [ "$(shasum -a 256 "$3" | cut -d' ' -f1)" != "$2" ]; then
    curl -sSfL -o "$3.part" "$1"
    mv "$3.part" "$3"
  fi
  actual="$(shasum -a 256 "$3" | cut -d' ' -f1)"
  [ "$actual" = "$2" ] || { echo "sha256 mismatch for $1: $actual" >&2; exit 1; }
}

mkdir -p "$cache"
fetch "$URL" "$SHA256" "$cache/whisper-xcframework.zip"
fetch "$LICENSE_URL" "$LICENSE_SHA256" "$cache/LICENSE"

work="$cache/work"
rm -rf "$work"
mkdir -p "$work"
unzip -q "$cache/whisper-xcframework.zip" -d "$work"
built="$work/build-apple/whisper.xcframework"

device="$built/ios-arm64/whisper.framework"
sim="$built/ios-arm64_x86_64-simulator/whisper.framework"
# Built for iOS 16.4; App Store upload rejects an embedded framework whose MinimumOSVersion differs from the app's
# (ITMS-90208), as with ONNX Runtime.
ios_target="$(awk '/deploymentTarget:/ { getline; gsub(/[^0-9.]/, ""); print; exit }' "$root/project.yml")"
for fw in "$device" "$sim"; do
  plutil -replace MinimumOSVersion -string "$ios_target" "$fw/Info.plist"
done

rm -rf "$out"
mkdir -p "$vendor"
xcodebuild -create-xcframework -framework "$device" -framework "$sim" \
  -framework "$built/macos-arm64_x86_64/whisper.framework" -output "$out" >/dev/null

cp "$cache/LICENSE" "$licence"
echo "$TAG" > "$stamp"
rm -rf "$work"
echo "whisper.cpp $TAG written to $out"
