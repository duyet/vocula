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
  local name=$1 screen=$2 pid welcomed=YES
  [[ $screen != welcome ]] || welcomed=NO
  shift 2
  .build/debug/Vocula -show "$screen" -welcomed "$welcomed" "$@" &
  pid=$!
  if [[ $screen == welcome ]]; then sleep 20; else sleep 12; fi  # When its own words are being heard.
  kill -0 "$pid" || { echo "The app quit ($name)"; exit 1; }
  screencapture -x "$out/$name.png" || echo "::warning::no picture of the Mac screen"
  kill "$pid"
  wait "$pid" 2>/dev/null || true
}

models="models models-first models-states model model-unmeasured cleanup"
compare="compare compare-making compare-blind compare-names compare-few"
for screen in welcome speak voice options playing clip teach recordings read new settings update update-model $models $compare; do shot $screen $screen; done
for screen in welcome voice clip teach recordings settings update models model compare-names; do shot $screen-dark $screen -dark YES; done
ls "$out"
