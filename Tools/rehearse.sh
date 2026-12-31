#!/bin/bash
# Build the exact reviewed HEAD in a new directory, leaving the checkout untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ""|--ui) ;; *) exit 2 ;; esac
commit=$(git rev-parse --verify HEAD)
mkdir -p build
stage=$(mktemp -d "$PWD/build/rehearsal.XXXXXX")
git archive "$commit" | tar -xf - -C "$stage"
echo "Rehearsing $commit in $stage"
cd "$stage"
version=$(plutil -extract MeterPawVersion raw Resources/Info.plist)
./test.sh "$@"
./package.sh
Tools/verify-release.sh "v$version"
cmp Docs/Images/MeterPaw.png build/obj/MeterPaw.iconset/icon_256x256.png
echo "Local rehearsal complete. Review build/distribution/$version in $stage"
