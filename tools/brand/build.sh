#!/bin/sh
# Traces the hand-drawn marks in source/ into template SVG image sets for the app.
# The source sheets were generated with openai/gpt-image-2.5-sunburst; the boxes below pick one mark each.
# Needs potrace (brew install potrace) and sips.
set -eu
cd "$(dirname "$0")"
APP=../../Apps/iOS/App/Assets.xcassets/Ink
# Apps/Ink is compiled into the iOS app, the keyboard and the Mac app, so a mark here ships in all three bundles.
SHARED=../../Apps/Ink/Ink.xcassets
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$APP" "$SHARED"
printf '{ "info" : { "author" : "xcode", "version" : 1 }, "properties" : { "provides-namespace" : false } }\n' > "$APP/Contents.json"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$SHARED/Contents.json"

# name  bundle  sheet  y  x  height  width   (pixel box in the 1536x1024 sheet)
while read -r name bundle sheet y x h w; do
  [ -z "$name" ] && continue
  case $bundle in
    app) OUT=$APP ;;
    shared) OUT=$SHARED ;;
  esac
  sips -c "$h" "$w" --cropOffset "$y" "$x" "source/$sheet.png" --out "$TMP/$name.png" >/dev/null
  sips -s format bmp "$TMP/$name.png" --out "$TMP/$name.bmp" >/dev/null
  set="$OUT/$name.imageset"
  mkdir -p "$set"
  potrace "$TMP/$name.bmp" -b pdf --tight -k 0.5 -t 4 -O 0.4 -o "$set/$name.pdf"
  potrace "$TMP/$name.bmp" -s --tight -k 0.5 -t 4 -O 0.4 -o "$TMP/$name.svg"
  printf '{\n  "images" : [ { "filename" : "%s.pdf", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "preserves-vector-representation" : true, "template-rendering-intent" : "template" }\n}\n' "$name" > "$set/Contents.json"
  echo "$set/$name.pdf"
done <<'BOXES'
MaiEk     shared  strokes  66  176 232  92
InkTick   shared  marks   180  465 270 245
InkArrow  app     marks   600   50 180 320
BOXES

# The app icon is the same stroke on dotted paper, rendered once per appearance.
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
ICONS=../../Apps/iOS/App/Assets.xcassets/AppIcon.appiconset
for look in light dark; do
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 --window-size=1024,1024 \
    --screenshot="$TMP/$look.png" "file://$(pwd)/icon.html?look=$look&src=file://$TMP/MaiEk.svg" >/dev/null 2>&1
  sips -s format png -s formatOptions default "$TMP/$look.png" --out "$ICONS/AppIcon-$look.png" >/dev/null
done
cat > "$ICONS/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "AppIcon-light.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-dark.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
echo "$ICONS"

# The Mac icon: the same paper and stroke on the macOS icon grid, transparent around the rounded square.
MAC=../../Apps/macOS/Assets.xcassets
MACICONS=$MAC/AppIcon.appiconset
mkdir -p "$MACICONS"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$MAC/Contents.json"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 --window-size=1024,1024 \
  --default-background-color=00000000 \
  --screenshot="$TMP/mac.png" "file://$(pwd)/icon.html?look=light&shape=mac&src=file://$TMP/MaiEk.svg" >/dev/null 2>&1
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$((size * scale))
    sips -s format png -z "$px" "$px" "$TMP/mac.png" --out "$MACICONS/AppIcon-$size@${scale}x.png" >/dev/null
  done
done
cat > "$MACICONS/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "AppIcon-16@1x.png", "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "AppIcon-16@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "AppIcon-32@1x.png", "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "AppIcon-32@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "AppIcon-128@1x.png", "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "AppIcon-128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "AppIcon-256@1x.png", "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "AppIcon-256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "AppIcon-512@1x.png", "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "AppIcon-512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
echo "$MACICONS"
