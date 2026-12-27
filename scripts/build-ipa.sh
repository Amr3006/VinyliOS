#!/usr/bin/env bash
# Builds an UNSIGNED Vinyl.ipa for Sideloadly. No Apple ID or team needed.
# On failure it prints only the compiler errors (full log: build.log).
set -uo pipefail
cd "$(dirname "$0")/.."

command -v xcodebuild >/dev/null || { echo "Xcode is required."; exit 1; }
command -v xcodegen  >/dev/null || brew install xcodegen

rm -rf build dist Payload Vinyl.xcodeproj
xcodegen generate || exit 1

xcodebuild \
  -project Vinyl.xcodeproj \
  -scheme Vinyl \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  build > build.log 2>&1

if ! grep -q "BUILD SUCCEEDED" build.log; then
  echo "BUILD FAILED. The errors:"
  grep -E "error:" build.log | grep -v "\.pcm" | sort -u | head -30
  echo "Full log: $(pwd)/build.log"
  exit 1
fi

APP="build/Build/Products/Release-iphoneos/Vinyl.app"
[ -d "$APP" ] || { echo "Vinyl.app not found"; exit 1; }
[ -d "$APP/PlugIns/VinylWidgets.appex" ] || echo "Warning: widget extension missing"

mkdir -p Payload dist
cp -R "$APP" Payload/Vinyl.app
zip -qry dist/Vinyl.ipa Payload
rm -rf Payload

echo
echo "Done: $(pwd)/dist/Vinyl.ipa"
open dist
