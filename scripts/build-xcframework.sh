#!/bin/bash
# Builds build/CTinyASR.xcframework(.zip) from dkaraush/tinyasr: iOS device, iOS simulator (arm64 + x86_64) and
# macOS (arm64 + x86_64) static libraries with the C headers as module `CTinyASR`.
#
#   TINYASR_COMMIT  tinyasr commit to build (default below)
#   RUST_TARGETS    space-separated subset of the targets, for a quicker local build (default: all)
#   NO_RUSTUP=1     don't call rustup (when the standard libraries come from elsewhere, e.g. RUSTFLAGS=--sysroot)
set -euo pipefail
TINYASR_COMMIT="${TINYASR_COMMIT:-c2e03f26442ab2e4b9e14c3919a85eede2f86d84}"
ALL_TARGETS="aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin"
TARGETS="${RUST_TARGETS:-$ALL_TARGETS}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build"
SRC="$WORK/tinyasr"
OUT="$WORK/CTinyASR.xcframework"
export IPHONEOS_DEPLOYMENT_TARGET=17.0 MACOSX_DEPLOYMENT_TARGET=13.0
mkdir -p "$WORK"

# Sources only: the repository also holds ~2 GB of models.
if [ "$(cat "$SRC/.commit" 2>/dev/null)" != "$TINYASR_COMMIT" ]; then
  rm -rf "$SRC"
  git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$SRC"
  git -C "$SRC" sparse-checkout set --no-cone /src /include /Cargo.toml /LICENSE
  git -C "$SRC" checkout -q "$TINYASR_COMMIT"
  echo "$TINYASR_COMMIT" > "$SRC/.commit"
fi

[ "${NO_RUSTUP:-}" = 1 ] || rustup target add $TARGETS
rustc --version
for t in $TARGETS; do
  echo "== $t"
  (cd "$SRC" && cargo build -q --release --features c-api --target "$t")
done

lib() { echo "$SRC/target/$1/release/libtinyasr.a"; }
has() { [[ " $TARGETS " == *" $1 "* ]]; }
# One library per platform: merge the architectures of the simulator and of macOS.
merge() { # out, targets...
  local out=$1; shift; local libs=()
  for t in "$@"; do has "$t" && libs+=("$(lib "$t")"); done
  [ ${#libs[@]} -gt 0 ] || return 1
  mkdir -p "$(dirname "$out")"; lipo -create "${libs[@]}" -output "$out"
}

HEADERS="$WORK/headers"
rm -rf "$HEADERS" "$OUT" "$WORK/lib"; mkdir -p "$HEADERS"
cp "$SRC/include/tinyasr.h" "$SRC/include/tinylid.h" "$ROOT/support/module.modulemap" "$HEADERS/"
args=()
merge "$WORK/lib/ios/libtinyasr.a" aarch64-apple-ios && args+=(-library "$WORK/lib/ios/libtinyasr.a" -headers "$HEADERS")
merge "$WORK/lib/ios-simulator/libtinyasr.a" aarch64-apple-ios-sim x86_64-apple-ios && args+=(-library "$WORK/lib/ios-simulator/libtinyasr.a" -headers "$HEADERS")
merge "$WORK/lib/macos/libtinyasr.a" aarch64-apple-darwin x86_64-apple-darwin && args+=(-library "$WORK/lib/macos/libtinyasr.a" -headers "$HEADERS")
xcodebuild -create-xcframework "${args[@]}" -output "$OUT"
cp "$SRC/LICENSE" "$OUT/LICENSE-tinyasr.txt"

(cd "$WORK" && rm -f CTinyASR.xcframework.zip && ditto -c -k --sequesterRsrc --keepParent CTinyASR.xcframework CTinyASR.xcframework.zip)
CHECKSUM=$(swift package --package-path "$ROOT" compute-checksum "$WORK/CTinyASR.xcframework.zip")
echo "$CHECKSUM" > "$WORK/CTinyASR.xcframework.zip.sha256"
echo "built $OUT"
echo "checksum $CHECKSUM"
