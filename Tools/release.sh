#!/bin/zsh
# Release builds to send to other people: universal, signed with a Developer ID, notarized, stapled and zipped into
# dist.noindex. There are two, of which people install one:
#   GMT-Master.zip               the app, with the screen saver inside it
#   GMT-Master-Screen-Saver.zip  the screen saver on its own, in an app that does nothing else
# The website's Download buttons get these from the latest release, by these names. Don't change them.
#
#   SIGN_IDENTITY="Developer ID Application: …"   optional; any Developer ID in the keychain by default
#   NOTARY_PROFILE=<notarytool keychain profile>  required to notarize (xcrun notarytool store-credentials);
#                                                 without it the zips are only signed, and other Macs will block them
set -euo pipefail
ROOT="${0:A:h:h}"
OUT="$ROOT/dist.noindex"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
swift "$ROOT/Tools/seal-model.swift"

# Without the paths of this Mac that the compiler leaves for debugging.
release() {
  local scheme="$1" name="$2" build="$WORK/$2"
  xcodebuild -quiet -project "$ROOT/GMT Master.xcodeproj" -scheme "$scheme" -configuration Release \
    -derivedDataPath "$build" -destination "generic/platform=macOS" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_STYLE=debugging \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS="--timestamp" build

  local app="$build/Build/Products/Release/GMT Master.app"
  test -d "$app/Contents/PlugIns/GMT Master Screen Saver.appex"
  codesign --verify --deep --strict "$app"
  local zip="$OUT/$name"
  rm -f "$zip.zip" "$zip-not-notarized.zip"

  if [[ -z "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$app" "$zip-not-notarized.zip"
    echo "Signed but NOT notarized: $zip-not-notarized.zip"
    return
  fi
  ditto -c -k --keepParent "$app" "$build.zip"
  xcrun notarytool submit "$build.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  ditto -c -k --keepParent "$app" "$zip.zip"
  echo "Released $zip.zip, version $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
}

release "GMT Master" "GMT-Master"
release "GMT Master Screen Saver Only" "GMT-Master-Screen-Saver"
