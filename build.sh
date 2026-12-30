#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="${1:-$PWD/build}"
scratch="${2:-$dest/obj}"
app="$dest/MeterPaw.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$scratch/MeterPaw.iconset"
cp LICENSE THIRD_PARTY_NOTICES.md PRIVACY.md "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
flags=(-swift-version 6 -target arm64-apple-macosx14.0 -module-cache-path "$scratch/cache")
xcrun swiftc "${flags[@]}" Tools/Icon.swift Sources/MeterPaw/Views/PawMark.swift -o "$scratch/Icon"
"$scratch/Icon" "$scratch/MeterPaw.iconset"
/usr/bin/iconutil -c icns "$scratch/MeterPaw.iconset" -o "$app/Contents/Resources/MeterPaw.icns"
xcrun swiftc "${flags[@]}" -O -import-objc-header Sources/MeterPaw/Sensors/Report.h -lIOReport -whole-module-optimization Sources/MeterPaw/*/*.swift -o "$scratch/MeterPaw"
cp "$scratch/MeterPaw" "$app/Contents/MacOS/MeterPaw"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict --verbose=2 "$app"
