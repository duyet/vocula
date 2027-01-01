#!/bin/bash
# Run the iPhone app in simulators of several screen sizes and save pictures to app/build/screenshots.
# Fails if the app does not stay running. Needs Xcode and XcodeGen.
set -euo pipefail
cd "$(dirname "$0")"

out="$PWD/build/screenshots"
sim="$PWD/build/sim-out"
rm -rf "$out" "$sim"
mkdir -p "$out"
xcodegen generate
xcodebuild -project Vocula.xcodeproj -target Vocula -sdk iphonesimulator -configuration Debug \
  CODE_SIGNING_ALLOWED=NO SYMROOT="$sim" -quiet build
app="$sim/Debug-iphonesimulator/Vocula.app"
bundle=net.duyet.vocula.ios

# The first installed device type matching each pattern: small, large, small tablet, large tablet.
for pattern in "iPhone SE \(3rd" "iPhone 1[67] Pro Max" "iPad mini" "iPad Pro 13-inch"; do
  type=$(xcrun simctl list devicetypes | grep -E "$pattern" | tail -1 | sed -E 's/.*\((com\.apple[^)]*)\)$/\1/' || true)
  [[ -n "$type" ]] || { echo "No simulator matches $pattern"; exit 1; }
  name=$(echo "${type##*.}" | tr -cd 'A-Za-z0-9-')
  device=$(xcrun simctl create "$name" "$type")
  xcrun simctl bootstatus "$device" -b >/dev/null
  xcrun simctl install "$device" "$app"

  shot() { # name, launch arguments
    local label=$1
    shift
    xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
    pid=$(xcrun simctl launch "$device" $bundle "$@" | awk '{print $NF}')
    sleep 12
    kill -0 "$pid" || { echo "The app quit on $name ($label)"; exit 1; }
    xcrun simctl io "$device" screenshot "$out/$name-$label.png" >/dev/null
  }

  shot connect
  shot teach -demo
  shot speak -demo -speak
  xcrun simctl ui "$device" appearance dark
  shot speak-dark -demo -speak
  xcrun simctl shutdown "$device"
  xcrun simctl delete "$device"
done
ls "$out"
