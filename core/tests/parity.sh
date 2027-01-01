#!/bin/bash
# Compare the Blood core with the app's Swift. Needs core/build.sh to have run.
set -euo pipefail
cd "$(dirname "$0")/.."
swiftc -O -target arm64-apple-macosx14.4 -I ../app/CVoculaCore -parse-as-library \
  ../app/Sources/Shared/Meter.swift tests/parity.swift build/libvocula_core.a -o build/parity
build/parity
