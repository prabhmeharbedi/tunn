#!/usr/bin/env bash
# Builds a universal app and packs it into dist/Tunn-<version>.dmg. Does not install anything.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# --this-mac skips the build for the other processor, for a quick local test. Never publish that one.
if [[ "${1:-}" == "--this-mac" ]]; then ./build.sh --no-install; else ./build.sh --no-install --universal; fi

VERSION="$(plutil -extract CFBundleShortVersionString raw Tunn.app/Contents/Info.plist)"
DMG="dist/Tunn-${VERSION}.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

ditto --norsrc Tunn.app "${STAGE}/Tunn.app"
ln -s /Applications "${STAGE}/Applications"
cp "Resources/How to Open.txt" "${STAGE}/How to Open.txt"

mkdir -p dist
hdiutil create -volname "Tunn ${VERSION}" -srcfolder "${STAGE}" -fs HFS+ -format UDZO -ov -quiet "${DMG}"
hdiutil verify -quiet "${DMG}"
(cd dist && shasum -a 256 "$(basename "${DMG}")" | tee "$(basename "${DMG}").sha256")
echo "✅ Created ${DMG}"
