#!/bin/bash
# Build Vocula.app into app/build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

# The default build system needs Xcode; "native" also works with only the command line tools.
flags=(-c release --build-system native)
swift build "${flags[@]}" -j "${JOBS:-4}"

app=build/Vocula.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
icons="$(mktemp -d)/AppIcon.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
  sips -z $size $size icon/mac.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) icon/mac.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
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
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>${VERSION:-0.1.0}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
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
