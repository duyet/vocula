#!/bin/bash
# Archive the sandboxed Mac app for TestFlight as app/build/VoculaMac.xcarchive, and check that it
# carries what the App Store asks for. It is signed ad hoc, because the archive is where the export
# in testflight.yml, which signs it for real, reads the entitlements from. Needs Xcode.
set -euo pipefail
cd "$(dirname "$0")"
build=${1:?usage: archive-mac.sh <build number>}

command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
archive="$PWD/build/VoculaMac.xcarchive"
rm -rf "$archive"
xcodebuild archive -project Vocula.xcodeproj -scheme VoculaMac -configuration Release \
  -destination "generic/platform=macOS" -archivePath "$archive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- CURRENT_PROJECT_VERSION="$build" -quiet

app="$archive/Products/Applications/Vocula.app"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
[[ "$(plist CFBundleIdentifier)" == net.duyet.vocula.ios ]]
[[ "$(plist CFBundleVersion)" == "$build" ]]
[[ "$(plist ITSAppUsesNonExemptEncryption)" == false ]]
[[ "$(plist LSMinimumSystemVersion)" == 14.0 ]]
plist LSApplicationCategoryType
plist CFBundleIconName
test -f "$app/Contents/Resources/AppIcon.icns"
test -f "$app/Contents/Resources/Assets.car"
test -f "$app/Contents/Resources/PrivacyInfo.xcprivacy"
[[ "$(lipo -archs "$app/Contents/MacOS/Vocula")" == arm64 ]]

# Exactly the entitlements in the file: nothing missing, and no debugging one added.
signed="$PWD/build/signed.entitlements"
codesign -d --entitlements - --xml "$app" > "$signed"
[[ "$(/usr/libexec/PlistBuddy -c "Print :com.apple.security.app-sandbox" "$signed")" == true ]]
diff <(plutil -convert json -r -o - Vocula.entitlements) <(plutil -convert json -r -o - "$signed")
echo "Archived $(plist CFBundleShortVersionString) ($build): $archive"
