#!/bin/bash
# Builds Swipe Clean.app into ~/Applications (or the folder given as $1). Needs only the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="$(cat VERSION)"; pids=()
DEST="${1:-$HOME/Applications}"; APP="build/Swipe Clean.app"
rm -rf build; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
# One app for Apple silicon and Intel, built side by side.
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -O -parse-as-library -target $arch-apple-macos15.0 Sources/*.swift -o build/SwipeClean-$arch & pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
lipo -create build/SwipeClean-arm64 build/SwipeClean-x86_64 -output "$APP/Contents/MacOS/SwipeClean"
swiftc -swift-version 5 make-icon.swift -o build/make-icon && build/make-icon build/icon.png
for n in 16 32 128 256 512; do
  sips -z $n $n build/icon.png --out build/icon.iconset/icon_${n}x${n}.png >/dev/null
  sips -z $((n*2)) $((n*2)) build/icon.png --out build/icon.iconset/icon_${n}x${n}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/icon.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Swipe Clean</string>
<key>CFBundleIdentifier</key><string>com.mahmudurrahmanlabib.swipeclean</string>
<key>CFBundleExecutable</key><string>SwipeClean</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>To show your Desktop files so you can keep or trash them.</string>
<key>NSDocumentsFolderUsageDescription</key><string>To show your documents so you can keep or trash them.</string>
<key>NSDownloadsFolderUsageDescription</key><string>To show your downloads so you can keep or trash them.</string>
</dict></plist>
P
codesign --force -s - "$APP"
mkdir -p "$DEST"; rm -rf "$DEST/Swipe Clean.app"; cp -R "$APP" "$DEST/"
echo "Installed: $DEST/Swipe Clean.app"
