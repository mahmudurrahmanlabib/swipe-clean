#!/bin/bash
# Makes the download: build/Swipe-Clean-<version>.dmg plus its checksum.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh "$PWD/build/dmg"
N="Swipe-Clean-$(cat VERSION).dmg"
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname "Swipe Clean" -srcfolder build/dmg -format UDZO -ov "build/$N"
hdiutil verify -quiet "build/$N"
(cd build && shasum -a 256 "$N" | tee "$N.sha256")
