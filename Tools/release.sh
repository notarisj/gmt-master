#!/bin/zsh
# Release build of the app, with the screen saver inside it, to send to other people: universal, signed with a Developer ID, notarized,
# stapled and zipped into dist.noindex.
#   SIGN_IDENTITY="Developer ID Application: …"   optional; any Developer ID in the keychain by default
#   NOTARY_PROFILE=<notarytool keychain profile>  required to notarize (xcrun notarytool store-credentials);
#                                                 without it the zip is only signed, and other Macs will block it
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="$ROOT/dist.noindex"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

xcodebuild -quiet -project "$ROOT/GMT Master.xcodeproj" -scheme "GMT Master" -configuration Release \
  -derivedDataPath "$WORK/build" -destination "generic/platform=macOS" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS="--timestamp" build

APP="$WORK/build/Build/Products/Release/GMT Master.app"
test -d "$APP/Contents/PlugIns/GMT Master Screen Saver.appex"
codesign --verify --deep --strict "$APP"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
mkdir -p "$OUT"

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  ZIP="$OUT/GMT-Master-$VERSION-not-notarized.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "Signed but NOT notarized: $ZIP"
  exit 0
fi

ditto -c -k --keepParent "$APP" "$WORK/submit.zip"
xcrun notarytool submit "$WORK/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
ZIP="$OUT/GMT-Master-$VERSION.zip"
rm -f "$ZIP" "$OUT/GMT-Master-$VERSION-not-notarized.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Released $ZIP"
