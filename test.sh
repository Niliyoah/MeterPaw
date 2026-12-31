#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/previews
src=()
for file in Sources/MeterPaw/*/*.swift; do
    if [[ "${file##*/}" != main.swift ]]; then src+=("$file"); fi
done
flags=(-swift-version 6 -whole-module-optimization -target arm64-apple-macosx14.0 -module-cache-path "$PWD/build/cache" -import-objc-header Sources/MeterPaw/Sensors/Report.h -lIOReport)
xcrun swiftc "${flags[@]}" Tests/Tests.swift "${src[@]}" -o build/tests
./build/tests
./Tests/Release.sh
if [[ "${1:-}" == "--ui" ]]; then
    xcrun swiftc "${flags[@]}" -D CHECK Sources/MeterPaw/App/main.swift Tests/Interface.swift "${src[@]}" -o build/check
    METERPAW_TEST_VERSION="$(plutil -extract MeterPawVersion raw Resources/Info.plist)" ./build/check "$PWD/build/previews"
fi
