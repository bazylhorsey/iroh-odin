#!/usr/bin/env bash
# Build the native library if needed, then run all tests and compile the examples.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [ ! -f iroh/raw/lib/libiroh_c_ffi.a ] && [ ! -f iroh/raw/lib/iroh_c_ffi.lib ]; then
  ./scripts/build-ffi.sh
fi

odin version
odin test tests/raw  -vet -strict-style
odin test tests/iroh -vet -strict-style

mkdir -p .build/bin
odin build examples/hello -vet -strict-style -out:.build/bin/hello
odin build examples/echo  -vet -strict-style -out:.build/bin/echo
echo "All tests passed and examples built."
