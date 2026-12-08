#!/usr/bin/env bash
# Fetch iroh-c-ffi at the pinned commit, build it with our pinned lockfile,
# and copy the static library to iroh/raw/lib/ where the Odin bindings expect it.
# Needs: git, cargo (Rust 1.91+).
set -euo pipefail

IROH_C_FFI_REPO="https://github.com/n0-computer/iroh-c-ffi"
IROH_C_FFI_REV="013d896"   # v0.101.0. Keep in sync with iroh/raw/raw.odin.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/.build/iroh-c-ffi"
OUT="$ROOT/iroh/raw/lib"

# Upstream's own lockfile at this commit resolves iroh 1.0.2, which predates
# the iroh 1.1.0 security fixes. This one resolves iroh 1.6.0 (same 1.x API).
# Drop it once https://github.com/n0-computer/iroh-c-ffi/pull/90 is merged.
LOCKFILE="$ROOT/scripts/iroh-c-ffi.Cargo.lock"

if [ ! -d "$SRC/.git" ]; then
  git clone "$IROH_C_FFI_REPO" "$SRC"
fi
git -C "$SRC" fetch --quiet origin
git -C "$SRC" checkout --quiet --force "$IROH_C_FFI_REV"
cp "$LOCKFILE" "$SRC/Cargo.lock"

(cd "$SRC" && cargo build --release --lib --locked)

mkdir -p "$OUT"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) cp "$SRC/target/release/iroh_c_ffi.lib" "$OUT/" ;;
  *)                    cp "$SRC/target/release/libiroh_c_ffi.a" "$OUT/" ;;
esac
echo "Built iroh-c-ffi $IROH_C_FFI_REV (iroh 1.6.0) -> $OUT"
