#!/bin/zsh
# Release build of the screen saver, to send to other people: universal, signed with a Developer ID, notarized,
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

SAVER="$WORK/build/Build/Products/Release/GMT Master.saver"
codesign --verify --deep --strict "$SAVER"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$SAVER/Contents/Info.plist")
mkdir -p "$OUT"

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  ZIP="$OUT/GMT-Master-$VERSION-not-notarized.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$SAVER" "$ZIP"
  echo "Signed but NOT notarized: $ZIP"
  exit 0
fi

ditto -c -k --keepParent "$SAVER" "$WORK/submit.zip"
xcrun notarytool submit "$WORK/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$SAVER"
xcrun stapler validate "$SAVER"
ZIP="$OUT/GMT-Master-$VERSION.zip"
rm -f "$ZIP" "$OUT/GMT-Master-$VERSION-not-notarized.zip"
ditto -c -k --keepParent "$SAVER" "$ZIP"
echo "Released $ZIP"
