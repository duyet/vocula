#!/bin/bash
# Say which TestFlight secrets are missing. Prints "ready=true" or "ready=false" for
# $GITHUB_OUTPUT. Never prints a value.
set -euo pipefail
missing=()
for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8; do
  [[ -n "${!name:-}" ]] || missing+=("$name")
done
if ((${#missing[@]} == 0)); then
  echo "ready=true"
else
  echo "ready=false"
  message="Nothing was uploaded to TestFlight. Missing repository secrets: ${missing[*]}. See docs/testflight.md."
  echo "::warning::$message" >&2
  echo "$message" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi
