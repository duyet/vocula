#!/bin/bash
# CI: use the newest released Xcode on the runner. App Store Connect wants Xcode 27 or later from April 2027.
set -euo pipefail
# Betas have a word in their name. A link can point at one, so links are left out.
app=$(find /Applications -maxdepth 1 -type d -name 'Xcode_*.app' | grep -E '/Xcode_[0-9.]+\.app$' | sort -V | tail -1 || true)
[[ "$app" =~ Xcode_([0-9]+) && ${BASH_REMATCH[1]} -ge 27 ]] || {
  echo "::error::No released Xcode 27 or later here"
  ls -d /Applications/Xcode*
  exit 1
}
sudo xcode-select -s "$app/Contents/Developer"
xcodebuild -version
sw_vers -productVersion
