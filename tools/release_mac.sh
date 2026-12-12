#!/bin/sh
# Builds a Mac release of Wao: archive WaoMac, export it with Developer ID, wrap it in a DMG, notarize and staple it,
# sign it for Sparkle and add it to site/public/mac/appcast.xml. Publishing stays manual; the script prints the commands.
# Bump WaoMac's MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml first: Sparkle compares the build number.
# Needs a "Developer ID Application" certificate, asc signed in (it notarizes), and the Sparkle EdDSA key in the
# login keychain under account "wao".
set -eu

SPARKLE=2.10.1
SPARKLE_SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
TEAM=JL47A9ESW6
IDENTITY="Developer ID Application"

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build/mac-release"
appcast="$root/site/public/mac/appcast.xml"
sparkle="$HOME/Library/Caches/wao-sparkle-$SPARKLE"
cd "$root"

setting() { awk -v key="$1:" '/^  WaoMac:/ { m = 1 } m && $1 == key { print $2; exit }' project.yml; }
version="$(setting MARKETING_VERSION)"
build="$(setting CURRENT_PROJECT_VERSION)"
minimum="$(sed -n 's/^ *macOS: "\(.*\)"/\1/p' project.yml)"
tag="mac-v$version"
dmg="$out/Wao-$version.dmg"
url="https://github.com/peerasak-u/Wao/releases/download/$tag/Wao-$version.dmg"
echo "Wao for Mac $version ($build), macOS $minimum+"

if grep -q "<sparkle:version>$build</sparkle:version>" "$appcast"; then
    echo "The appcast already lists build $build. Bump WaoMac's CURRENT_PROJECT_VERSION in project.yml." >&2
    exit 1
fi
if ! security find-identity -v -p codesigning | grep -q "\"$IDENTITY"; then
    echo "No \"$IDENTITY\" certificate in the keychain. Create one in Xcode > Settings > Accounts >" >&2
    echo "Manage Certificates > + > Developer ID Application, then run this again." >&2
    exit 1
fi

if [ ! -x "$sparkle/bin/sign_update" ]; then
    mkdir -p "$sparkle"
    curl -fL --retry 3 -o "$sparkle/Sparkle.tar.xz" \
        "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE/Sparkle-$SPARKLE.tar.xz"
    echo "$SPARKLE_SHA256  $sparkle/Sparkle.tar.xz" | shasum -a 256 -c -
    tar -xJf "$sparkle/Sparkle.tar.xz" -C "$sparkle" ./bin
    rm "$sparkle/Sparkle.tar.xz"
fi

rm -rf "$out"
mkdir -p "$out"
xcodegen generate
xcodebuild archive -scheme WaoMac -configuration Release -destination generic/platform=macOS \
    -archivePath "$out/Wao.xcarchive"
cat > "$out/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$TEAM</string>
    <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -archivePath "$out/Wao.xcarchive" -exportPath "$out/export" \
    -exportOptionsPlist "$out/ExportOptions.plist"
app="$out/export/Wao.app"
if ! codesign -dvv "$app" 2>&1 | grep -q "^Authority=$IDENTITY"; then
    echo "$app is not signed with $IDENTITY; check the certificate in Xcode > Settings > Accounts." >&2
    exit 1
fi

mkdir "$out/dmg"
ditto "$app" "$out/dmg/Wao.app"
ln -s /Applications "$out/dmg/Applications"
hdiutil create -volname Wao -srcfolder "$out/dmg" -format UDZO -ov "$dmg"
codesign --sign "$IDENTITY" --timestamp "$dmg"
asc notarization submit --file "$dmg" --wait --output table
# Staples only a ticket Apple issued, so a rejected submission stops the script here.
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"

signature="$("$sparkle/bin/sign_update" --account wao -p "$dmg")"
python3 tools/appcast_add.py "$appcast" "$version" "$build" "$minimum" "$url" "$(stat -f %z "$dmg")" "$signature"
printf '/mac/download %s 302\n' "$url" > "$root/site/public/_redirects"

cat <<EOF

Built $dmg added build $build to site/public/mac/appcast.xml
and pointed wao.peerasak.com/mac/download at it.
Publish in this order: the release asset must exist before the appcast points at it.

  gh release create $tag "$dmg" --repo peerasak-u/Wao --prerelease --title "Wao for Mac $version" --notes "..."
  (cd site && npx wrangler deploy)

Then commit site/public/mac/appcast.xml and site/public/_redirects.
EOF
