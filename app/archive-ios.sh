#!/bin/bash
# Archive the iPhone and iPad app, unsigned, as app/build/Vocula.xcarchive, and check that it
# carries what the App Store asks for. Signing happens at export (testflight.yml). Needs Xcode.
set -euo pipefail
cd "$(dirname "$0")"
build=${1:?usage: archive-ios.sh <build number>}

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
archive="$PWD/build/Vocula.xcarchive"
rm -rf "$archive"
xcodebuild archive -project Vocula.xcodeproj -scheme Vocula -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$archive" \
  CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$build" -quiet

app="$archive/Products/Applications/Vocula.app"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
[[ "$(plist CFBundleIdentifier)" == net.duyet.vocula.ios ]]
[[ "$(plist CFBundleVersion)" == "$build" ]]
[[ "$(plist ITSAppUsesNonExemptEncryption)" == false ]]
[[ "$(plist UIDeviceFamily:0),$(plist UIDeviceFamily:1)" == 1,2 ]]
plist CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName
plist UISupportedInterfaceOrientations~ipad
test -f "$app/Assets.car"
test -f "$app/PrivacyInfo.xcprivacy"
echo "Archived $(plist CFBundleShortVersionString) ($build): $archive"
