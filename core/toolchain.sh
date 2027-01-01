#!/bin/bash
# Put the pinned Blood compiler into core/.toolchain, checked against its published SHA-256.
set -euo pipefail
cd "$(dirname "$0")"

version=0.0.30
sha256=302e8fa1c7cdf15822870f8c4577eb7fd1f4796f06beedba6f545f2ac55007ed
[[ "$(uname -sm)" == "Darwin arm64" ]] || { echo "The core is built on Apple Silicon Macs." >&2; exit 1; }
[[ -x .toolchain/blood && "$(cat .toolchain/.version 2>/dev/null)" == "$version" ]] && exit 0

archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl -fsSL --proto '=https' --retry 3 -o "$archive" \
  "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-macos-arm64.tar.gz"
echo "$sha256  $archive" | shasum -a 256 -c - >/dev/null
[[ ! -d .toolchain ]] || chmod -R u+w .toolchain  # The compiler's standard library is read-only.
rm -rf .toolchain
mkdir .toolchain
tar -xzf "$archive" -C .toolchain
echo "$version" > .toolchain/.version
