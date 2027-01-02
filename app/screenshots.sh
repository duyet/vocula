#!/bin/bash
# Run the iPhone app in simulators of several screen sizes and save pictures to app/build/screenshots.
# Fails if the app does not stay running. Needs Xcode and XcodeGen.
# Takes patterns of device types to use instead of the four sizes, such as "iPhone 17 Pro Max".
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
bundle=net.duyet.vocula

# Stop a command that hangs: simulators sometimes never finish booting or launching.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

# A simulator's first boot starts hundreds of services, and until they are done the app gets no time
# to draw.
settle() {
  local idle
  for _ in $(seq 60); do
    idle=$(top -l 2 -s 5 -n 0 | awk '/^CPU usage/ {print int($7)}' | tail -1)
    ((idle >= 50)) && return
    sleep 5
  done
  echo "The simulator is still busy after ten minutes"
  return 1
}

shot() { # label, launch arguments
  local label=$1 pid
  shift
  xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
  pid=$(limit 120 xcrun simctl launch "$device" $bundle "$@" | awk '{print $NF}') || return 1
  sleep 12
  echo "CPU $name $label: $(ps -o %cpu=,time= -p "$pid")"
  kill -0 "$pid" || { echo "The app quit on $name ($label)"; return 1; }
  limit 60 xcrun simctl io "$device" screenshot "$out/$name-$label.png" >/dev/null || return 1
}

capture() { # every screen on the current device
  limit 420 xcrun simctl bootstatus "$device" -b >/dev/null || return 1
  settle || return 1
  limit 180 xcrun simctl install "$device" "$app" || return 1
  limit 60 xcrun simctl ui "$device" appearance light || return 1
  # The recordings that "teach" makes stay, so it comes after the screens without any.
  for screen in speak playing clip new settings mac teach read menu; do
    shot $screen -show $screen || return 1
  done
  limit 60 xcrun simctl ui "$device" appearance dark || return 1
  for screen in speak clip teach menu; do
    shot $screen-dark -show $screen || return 1
  done
}

# The newest installed device type matching each pattern that the current runtime can create:
# small, large, small tablet, large tablet.
(($#)) || set -- "iPhone SE \(3rd" "iPhone 1[67] Pro Max" "iPad mini" "iPad Pro 13-inch"
for pattern in "$@"; do
  type=""
  for candidate in $(xcrun simctl list devicetypes | grep -E "$pattern" | tail -r | sed -E 's/.*\((com\.apple[^)]*)\)$/\1/'); do
    # Old models stay listed although no installed runtime runs them.
    if probe=$(xcrun simctl create probe "$candidate" 2>/dev/null); then
      xcrun simctl delete "$probe"
      type=$candidate
      break
    fi
  done
  [[ -n "$type" ]] || { echo "No simulator matches $pattern"; exit 1; }
  name=$(echo "${type##*.}" | tr -cd 'A-Za-z0-9-')
  # A fresh simulator for a second try. An app that really crashes fails both.
  for attempt in 1 2; do
    device=$(xcrun simctl create "$name" "$type")
    ok=1
    capture || ok=0
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device" || true
    [[ $ok == 1 ]] && break
    [[ $attempt == 2 ]] && { echo "$name failed twice"; exit 1; }
    echo "Retrying $name"
  done
done
ls "$out"
