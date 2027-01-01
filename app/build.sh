#!/bin/bash
# Build Timbre.app into app/build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

# The default build system needs Xcode; "native" also works with only the command line tools.
flags=(-c release --build-system native)
swift build "${flags[@]}" -j "${JOBS:-4}"

app=build/Timbre.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build "${flags[@]}" --show-bin-path)/Timbre" "$app/Contents/MacOS/Timbre"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Timbre</string>
  <key>CFBundleIdentifier</key><string>net.duyet.timbre</string>
  <key>CFBundleExecutable</key><string>Timbre</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSMicrophoneUsageDescription</key><string>Timbre records the lines you read so it can speak in your voice. Recordings stay on this Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Timbre lights up words as you read them. Recognition runs on this Mac.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>TimbreEngine</key><string>$(cd ../engine && pwd)</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
echo "Built $PWD/$app"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Timbre.app
  cp -R "$app" /Applications/Timbre.app
  echo "Installed /Applications/Timbre.app"
fi
