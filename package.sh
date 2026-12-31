#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(plutil -extract MeterPawVersion raw Resources/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta)?$ ]] || exit 2
name="MeterPaw-$version-arm64"
root="$PWD/build/distribution/$version"
mkdir -p "$root"
stage=$(mktemp -d "$PWD/build/pack.XXXXXX")
if [[ $# -eq 0 ]]; then
    ./build.sh
    app="$PWD/build/MeterPaw.app"
else
    app="$1"
fi
Tools/check-app.sh "$app"
mkdir "$stage/image"
ditto "$app" "$stage/image/MeterPaw.app"
ditto -c -k --keepParent "$app" "$stage/$name.zip"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -fs HFS+ -volname "MeterPaw $version" -format UDZO -srcfolder "$stage/image" "$stage/$name.dmg"
hdiutil verify -quiet "$stage/$name.dmg"
ditto -x -k "$stage/$name.zip" "$stage/extracted"
Tools/check-app.sh "$stage/extracted/MeterPaw.app"
diff -qr "$stage/image/MeterPaw.app" "$stage/extracted/MeterPaw.app"
cd "$stage"
shasum -a 256 "$name.zip" "$name.dmg" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
mv "$name.zip" "$name.dmg" SHA256SUMS.txt "$root/"
echo "Packages in $root"
