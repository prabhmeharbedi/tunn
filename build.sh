#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Tunn"
APP_BUNDLE="${APP_NAME}.app"

VERSION="${TUNN_VERSION:-1.1.1}"
INSTALL=true
UNIVERSAL=false

usage() {
    echo "Usage: ./build.sh [--no-install] [--universal]"
    echo "  --no-install  Build Tunn.app here. Do not touch /Applications or launch it."
    echo "  --universal   Build for Apple silicon and Intel."
}

for arg in "$@"; do
    case "${arg}" in
        --no-install) INSTALL=false ;;
        --universal) UNIVERSAL=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

cd "$(dirname "${BASH_SOURCE[0]}")"
source scripts/sdk.sh

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT
STAGE_BUNDLE="${STAGE_DIR}/${APP_BUNDLE}"
mkdir -p "${STAGE_BUNDLE}/Contents/MacOS" "${STAGE_BUNDLE}/Contents/Resources"
STAGED_BINARY="${STAGE_BUNDLE}/Contents/MacOS/${APP_NAME}"

echo "⚡ Building ${APP_NAME} ${VERSION} (release)..."
if [[ "${UNIVERSAL}" == true ]]; then
    SLICES=()
    for arch in arm64 x86_64; do
        options=(-c release --triple "${arch}-apple-macosx14.2" --scratch-path ".build/${arch}")
        swift build "${options[@]}"
        SLICES+=("$(swift build "${options[@]}" --show-bin-path)/${APP_NAME}")
    done
    lipo -create "${SLICES[@]}" -output "${STAGED_BINARY}"
else
    swift build -c release
    cp -X "$(swift build -c release --show-bin-path)/${APP_NAME}" "${STAGED_BINARY}"
fi
chmod +x "${STAGED_BINARY}"

if [[ -f "Resources/AppIcon.icns" ]]; then
    cp -X "Resources/AppIcon.icns" "${STAGE_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

cat > "${STAGE_BUNDLE}/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Tunn</string>
    <key>CFBundleIdentifier</key>
    <string>com.tunn.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Tunn</string>
    <key>CFBundleDisplayName</key>
    <string>Tunn</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>__VERSION__</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>NSHumanReadableCopyright</key>
    <string>Made by Prabhmehar Bedi. Free and open source, GPL-3.0.</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.2</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Tunn reads the currently playing track from Spotify and Apple Music to sync ambient lighting, lyrics, and desktop controls.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Tunn connects to your Philips Hue bridge so your lights can follow the music in Party Mode.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
    <key>NSBonjourServices</key>
    <array>
        <string>_hue._tcp</string>
    </array>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Tunn analyzes live system audio locally on-device for beat-synced edge lighting and optional real-time audio effects (pitch, reverb, 10-band EQ). No audio is ever saved or uploaded.</string>
</dict>
</plist>
EOF

plutil -replace CFBundleShortVersionString -string "${VERSION}" "${STAGE_BUNDLE}/Contents/Info.plist"

# Ad-hoc signatures change with every build, so macOS may ask for permissions again after an update.
# Set SIGN_IDENTITY to a Developer ID to keep them. Distribution outside the App Store also needs notarization.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
echo "🔏 Signing ${APP_BUNDLE}..."
xattr -cr "${STAGE_BUNDLE}"
codesign --force --sign "${SIGN_IDENTITY}" "${STAGE_BUNDLE}"
codesign --verify --strict "${STAGE_BUNDLE}"

rm -rf "${APP_BUNDLE}"
ditto --norsrc "${STAGE_BUNDLE}" "${APP_BUNDLE}"
echo "✅ Built ${APP_BUNDLE}"

if [[ "${INSTALL}" == true ]]; then
    INSTALL_PATH="/Applications/${APP_BUNDLE}"
    echo "📂 Installing to ${INSTALL_PATH}..."
    rm -rf "${INSTALL_PATH}"
    ditto --norsrc "${STAGE_BUNDLE}" "${INSTALL_PATH}"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${INSTALL_PATH}" >/dev/null 2>&1 || true
    open "${INSTALL_PATH}"
fi
