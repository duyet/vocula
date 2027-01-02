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
limit() { perl -e 'alarm shift; exec @ARGV' "$@" || { echo "Failed, or took over $1 seconds: ${*:2}" >&2; return 1; }; }

# A runner has too little memory for two simulators.
xcrun simctl shutdown all || true

shot() { # label, launch arguments
  local label=$1 pid welcomed=YES
  shift
  [[ $label != welcome* ]] || welcomed=NO
  xcrun simctl terminate "$device" $bundle >/dev/null 2>&1 || true
  rm -f "$drawn"
  pid=$(limit 120 xcrun simctl launch "$device" $bundle -welcomed "$welcomed" "$@" | awk '{print $NF}') || return 1
  # The app says when its screen is drawn. Right after a simulator's first boot that can take a while.
  for _ in $(seq 120); do
    kill -0 "$pid" || { echo "The app quit on $name ($label)"; return 1; }
    [[ -e "$drawn" ]] && break
    sleep 1
  done
  [[ -e "$drawn" ]] || { echo "The app drew nothing on $name ($label)"; return 1; }
  limit 60 xcrun simctl io "$device" screenshot "$out/$name-$label.png" >/dev/null || return 1
}

capture() { # every screen on the current device
  limit 420 xcrun simctl bootstatus "$device" -b >/dev/null || return 1
  limit 180 xcrun simctl install "$device" "$app" || return 1
  drawn="$(limit 60 xcrun simctl get_app_container "$device" $bundle data)/tmp/drawn" || return 1
  limit 60 xcrun simctl ui "$device" appearance light || return 1
  # The recordings that "teach" makes stay, so it comes after the screens without any.
  # The small iPhone and the large iPad take every picture. The other two take one light picture of each new page,
  # so that this step stays near the length it had before the Models pages: that is 5 pictures, not 17, on each.
  local new="models model downloads compare update"
  ((full)) && new="update models models-coming models-away models-alone model downloads compare compare-blind compare-names"
  for screen in welcome speak playing clip new settings mac teach recordings read voices $new; do
    shot $screen -show $screen || return 1
  done
  if ((full)); then
    # As large as text gets.
    limit 60 xcrun simctl ui "$device" content_size accessibility-extra-extra-extra-large || return 1
    for screen in models model compare compare-blind; do
      shot $screen-large -show $screen || return 1
    done
    limit 60 xcrun simctl ui "$device" content_size large || return 1
  fi
  local dark="welcome speak clip teach recordings settings"
  ((full)) && dark="$dark models model compare-names"
  limit 60 xcrun simctl ui "$device" appearance dark || return 1
  for screen in $dark; do
    shot $screen-dark -show $screen || return 1
  done
}

# The newest installed device type matching each pattern that the current runtime can create:
# small, large, small tablet, large tablet. The small phone and the large tablet take the full set.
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
  full=0
  [[ $pattern == "iPhone SE"* || $pattern == "iPad Pro"* ]] && full=1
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
echo "Took $((SECONDS / 60)) minutes"
