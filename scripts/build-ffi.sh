#!/usr/bin/env bash
# Fetch iroh-c-ffi at the pinned commit, build it, and copy the static
# library to iroh/raw/lib/ where the Odin bindings expect it.
# Needs: git, cargo (Rust 1.85+).
set -euo pipefail

IROH_C_FFI_REPO="https://github.com/n0-computer/iroh-c-ffi"
IROH_C_FFI_REV="013d896"   # v0.101.0, iroh 1.0.0. Keep in sync with iroh/raw/raw.odin.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/.build/iroh-c-ffi"
OUT="$ROOT/iroh/raw/lib"

if [ ! -d "$SRC/.git" ]; then
  git clone "$IROH_C_FFI_REPO" "$SRC"
fi
git -C "$SRC" fetch --quiet origin
git -C "$SRC" checkout --quiet "$IROH_C_FFI_REV"

(cd "$SRC" && cargo build --release --lib)

mkdir -p "$OUT"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) cp "$SRC/target/release/iroh_c_ffi.lib" "$OUT/" ;;
  *)                    cp "$SRC/target/release/libiroh_c_ffi.a" "$OUT/" ;;
esac
echo "Built iroh-c-ffi $IROH_C_FFI_REV -> $OUT"
