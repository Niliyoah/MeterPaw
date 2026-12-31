#!/bin/bash
# Integrity checks are mandatory. Distribution trust is an additional, explicit gate.
set -euo pipefail
app="${1:?Expected path to MeterPaw.app}"
mode="${2:---test}"
[[ "$mode" == --test || "$mode" == --distribution ]] || exit 2
root=$(cd "$(dirname "$0")/.." && pwd)
contents="$app/Contents"
plist="$contents/Info.plist"
for key in MeterPawVersion CFBundleShortVersionString CFBundleVersion CFBundleIdentifier CFBundleExecutable CFBundleIconFile LSMinimumSystemVersion; do
    expected=$(plutil -extract "$key" raw "$root/Resources/Info.plist")
    [[ "$(plutil -extract "$key" raw "$plist")" == "$expected" ]] || { echo "Mismatch in $key" >&2; exit 1; }
done
[[ -x "$contents/MacOS/MeterPaw" && -s "$contents/Resources/MeterPaw.icns" ]]
[[ "$(ls -A "$contents/MacOS")" == MeterPaw && "$(lipo -archs "$contents/MacOS/MeterPaw")" == arm64 ]]
for f in LICENSE THIRD_PARTY_NOTICES.md PRIVACY.md; do cmp "$root/$f" "$contents/Resources/$f"; done
codesign --verify --strict "$app"
if [[ "$mode" == --distribution ]]; then
    info=$(codesign --display --verbose=4 "$app" 2>&1)
    grep -q '^Authority=Developer ID Application:' <<< "$info" || { echo "Missing Developer ID Application signature" >&2; exit 1; }
    grep -Eq 'flags=.*runtime' <<< "$info"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=3 "$app"
fi
echo "Verified app ($mode)"
