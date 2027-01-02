#!/bin/bash
# Build the iPhone app without signing, as app/build/Vocula-unsigned.ipa. Needs Xcode.
set -euo pipefail
cd "$(dirname "$0")"

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
out="$PWD/build/ios-out"
rm -rf "$out"
xcodebuild -project Vocula.xcodeproj -target Vocula -sdk iphoneos -configuration Release \
  CODE_SIGNING_ALLOWED=NO SYMROOT="$out" MARKETING_VERSION="${VERSION:-0.1.2}" -quiet build

mkdir -p "$out/Payload"
cp -R "$out/Release-iphoneos/Vocula.app" "$out/Payload/"
(cd "$out" && zip -qr ../Vocula-unsigned.ipa Payload)
echo "Built $PWD/build/Vocula-unsigned.ipa"
