#!/bin/bash
# Save pictures of the Mac app's screens to app/build/screenshots-mac. Fails if the app does not stay
# running. Needs the engine running, with a voice that has a recording. The clips on screen are
# spoken by macOS, so no model is downloaded.
set -euo pipefail
cd "$(dirname "$0")"

out="$PWD/build/screenshots-mac"
mkdir -p "$out"
swift build

shot() { # file name, screen, more launch arguments
  local name=$1 screen=$2 pid
  shift 2
  .build/debug/Vocula -show "$screen" "$@" &
  pid=$!
  sleep 12
  kill -0 "$pid" || { echo "The app quit ($name)"; exit 1; }
  screencapture -x "$out/$name.png" || echo "::warning::no picture of the Mac screen"
  kill "$pid"
  wait "$pid" 2>/dev/null || true
}

for screen in speak options playing clip teach read new settings; do shot $screen $screen; done
for screen in clip teach settings; do shot $screen-dark $screen -dark YES; done
ls "$out"
