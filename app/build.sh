#!/bin/bash
# Build Vocula.app into app/build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

../core/build.sh  # The Blood library the app links.

# The default build system needs Xcode; "native" also works with only the command line tools.
flags=(-c release --build-system native)
swift build "${flags[@]}" -j "${JOBS:-4}"

app=build/Vocula.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build "${flags[@]}" --show-bin-path)/Vocula" "$app/Contents/MacOS/Vocula"

# A local build remembers this checkout's engine. A release must not point at the build machine.
engine=""
if [[ -z "${RELEASE:-}" ]]; then
  engine="<key>VoculaEngine</key><string>$(cd ../engine && pwd)</string>"
fi

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Vocula</string>
  <key>CFBundleIdentifier</key><string>net.duyet.vocula</string>
  <key>CFBundleExecutable</key><string>Vocula</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION:-0.1.1}</string>
  <key>LSMinimumSystemVersion</key><string>14.4</string>
  <key>NSMicrophoneUsageDescription</key><string>Vocula records the lines you read so it can speak in your voice. Recordings stay on this Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Vocula lights up words as you read them. Recognition runs on this Mac.</string>
  <key>NSHighResolutionCapable</key><true/>
  $engine
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
echo "Built $PWD/$app"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Vocula.app
  cp -R "$app" /Applications/Vocula.app
  echo "Installed /Applications/Vocula.app"
fi
