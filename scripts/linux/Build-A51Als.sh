#!/usr/bin/env bash
# Build Xiaomi Book S 12.4 (a51) SLPI Ambient Light Sensor (STK3A5X) bridge:
#   - a51_als_bridge.ko : virtual IIO device named "spx-tcs3430"
#   - a51-als-feeder    : static ARM64 daemon reading SLPI SSC "ambient_light"
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/../../.." && pwd)"
WORK="${WORK:-$HOME/work/a51}"
KDIR="${KDIR:-$WORK/kernel/linux-6.18.60}"
OUT="${OUT:-$WORK/out/als}"
SPX_SENS="$REPO/references/googlebookos_surface_pro_x/probe/sensors"

mkdir -p "$OUT" "$WORK/build/als-mod"
cp -f "$SCRIPT_DIR/als/a51_als_bridge.c" "$SCRIPT_DIR/als/Makefile" "$WORK/build/als-mod/"

echo "== 1. Build a51_als_bridge.ko against $KDIR =="
make -C "$KDIR" ARCH=arm64 LLVM=1 M="$WORK/build/als-mod" modules
llvm-strip --strip-unneeded "$WORK/build/als-mod/a51_als_bridge.ko"
cp -v "$WORK/build/als-mod/a51_als_bridge.ko" "$OUT/a51_als_bridge.ko"

echo "== 2. Build static ARM64 a51-als-feeder =="
aarch64-linux-gnu-g++ -std=c++17 -O2 -Wall -Wextra -static \
  -I"$SCRIPT_DIR/als" -I"$SPX_SENS" \
  "$SCRIPT_DIR/als/a51-als-feeder.cpp" \
  "$SCRIPT_DIR/als/a51-ssc.cpp" \
  "$SPX_SENS/spx-lux.cpp" \
  -o "$OUT/a51-als-feeder"
aarch64-linux-gnu-strip "$OUT/a51-als-feeder"
file "$OUT/a51_als_bridge.ko" "$OUT/a51-als-feeder"
ls -lh "$OUT/a51_als_bridge.ko" "$OUT/a51-als-feeder"
