#!/bin/bash
# Build the Blood core into core/build: a static library for the Mac app, a dynamic one for the
# engine, and the C header both follow. Uses the pinned compiler; BLOOD names another one.
set -euo pipefail
cd "$(dirname "$0")"

if [[ -z "${BLOOD:-}" ]]; then
  ./toolchain.sh
  BLOOD="$PWD/.toolchain/blood"
fi
export BLOOD_TOOLCHAIN=local  # Never fetch another version on the way.
export MACOSX_DEPLOYMENT_TARGET=14.4  # The oldest macOS the compiler accepts.
export BLOOD_JOBS="${JOBS:-4}"

mkdir -p build
"$BLOOD" check
"$BLOOD" build --emit staticlib --emit-header build/vocula_core.h -o build/libvocula_core.a
"$BLOOD" build --emit cdylib -o build/libvocula_core.dylib

header=../app/Sources/CVoculaCore/include/vocula_core.h
if [[ -d "$(dirname "$header")" ]] && ! cmp -s build/vocula_core.h "$header"; then
  cp build/vocula_core.h "$header"
  echo "Updated $header: commit it."
fi
