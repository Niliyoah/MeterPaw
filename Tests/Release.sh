#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
v=$(plutil -extract MeterPawVersion raw Resources/Info.plist)
dir=$(mktemp -d "$PWD/build/release-test.XXXXXX")
trap 'rm -rf "$dir"' EXIT
name=MeterPaw-$v-arm64
(cd "$dir"; echo zip > "$name.zip"; echo dmg > "$name.dmg"; shasum -a 256 "$name.zip" "$name.dmg" > SHA256SUMS.txt)
Tools/verify-release.sh "v$v" "$dir"
if Tools/verify-release.sh "v0.0.0" "$dir" >/dev/null 2>&1; then exit 1; fi
echo changed >> "$dir/$name.zip"
if Tools/verify-release.sh "v$v" "$dir" >/dev/null 2>&1; then exit 1; fi
echo "Rejected wrong tag and modified asset"
