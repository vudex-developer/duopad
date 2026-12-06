#!/bin/bash
# Build, sign, notarize and staple VU:DECK Companion for the website download.
# Runs on a Mac with Xcode, XcodeGen and a Developer ID Application certificate
# in the login keychain. See docs/mac-distribution.md.
#
#   TEAM_ID=XXXXXXXXXX tools/release/build_mac_release.sh            # full run
#   TEAM_ID=XXXXXXXXXX DRY_RUN=1 tools/release/build_mac_release.sh  # print steps only
#
# Optional: NOTARY_PROFILE (default vudeck-notary, made with
# `xcrun notarytool store-credentials`), VERSION (default from project.yml).
# The team ID is never written to the repository.
set -euo pipefail

: "${TEAM_ID:?Set TEAM_ID to the Apple Developer team ID}"
NOTARY_PROFILE="${NOTARY_PROFILE:-vudeck-notary}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BUILD="$ROOT/build/mac-release"
VERSION="${VERSION:-$(awk '/MARKETING_VERSION:/ {gsub(/"/,"",$2); print $2; exit}' "$ROOT/project.yml")}"
APP_NAME="VU:DECK Companion"
DMG="$BUILD/VUDECK-Companion-$VERSION.dmg"

run() {
  echo "+ $*"
  if [ -z "${DRY_RUN:-}" ]; then "$@"; fi
}

cd "$ROOT"
run rm -rf "$BUILD"
run mkdir -p "$BUILD"
run xcodegen

# 1. Archive (universal, Release).
run xcodebuild -project DuoPad.xcodeproj -scheme DuoPadMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$BUILD/DuoPadMac.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO archive

# 2. Export with Developer ID.
run xcodebuild -exportArchive -archivePath "$BUILD/DuoPadMac.xcarchive" \
  -exportOptionsPlist tools/release/ExportOptions-DeveloperID.plist \
  -exportPath "$BUILD/export"

APP="$(ls -d "$BUILD"/export/*.app 2>/dev/null | head -1 || true)"
APP="${APP:-$BUILD/export/DuoPad.app}"

# 3. Check the signature, hardened runtime and architectures.
run codesign --verify --deep --strict --verbose=2 "$APP"
run codesign -d --entitlements - --verbose=2 "$APP"
run lipo -archs "$APP/Contents/MacOS/DuoPad"

# 4. Disk image with an Applications shortcut, signed.
run mkdir -p "$BUILD/dmg"
run cp -R "$APP" "$BUILD/dmg/$APP_NAME.app"
run ln -s /Applications "$BUILD/dmg/Applications"
run hdiutil create -volname "$APP_NAME" -srcfolder "$BUILD/dmg" -ov -format UDZO "$DMG"
run codesign --sign "Developer ID Application" --timestamp "$DMG"

# 5. Notarize and staple.
run xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
run xcrun stapler staple "$DMG"
run xcrun stapler validate "$DMG"

# 6. Gatekeeper check, as a downloaded file would see it.
run spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo "Done: $DMG"
