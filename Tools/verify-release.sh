#!/bin/bash
# Offline rehearsal. Never uploads files or creates refs.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract MeterPawVersion raw Resources/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta)?$ && "${1:-}" == "v$version" ]] || { echo 'Tag must match the app version' >&2; exit 2; }
[[ "$version" == "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" ]]
dist="${2:-build/distribution/$version}"
name="MeterPaw-$version-arm64"
(
  cd "$dist"
  for f in "$name.zip" "$name.dmg" SHA256SUMS.txt; do
    [[ -s "$f" && ! -L "$f" ]] || exit 3
  done
  shasum -a 256 "$name.zip" "$name.dmg" | cmp - SHA256SUMS.txt
)
awk -v version="$version" '
  /^## / { if (found) exit; found=($2==version); next }
  found { print }
' CHANGELOG.md | sed "s|](Docs/|](https://github.com/Niliyoah/MeterPaw/blob/v$version/Docs/|g" > "$dist/NOTES.md"
grep -q '[^[:space:]]' "$dist/NOTES.md"
printf '\n%s\n' 'Test build for Apple Silicon. Ad-hoc signed without Apple notarization. 仅供测试，未使用 Developer ID 签名或经 Apple 公证。' >> "$dist/NOTES.md"
echo "Verified $version packages and release notes"
