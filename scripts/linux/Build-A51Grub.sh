#!/usr/bin/env bash
# Cross-build GRUB for aarch64-efi on this x86_64 build host.
#
# The resulting grub-mkimage can produce EFI/BOOT/BOOTAA64.EFI for the Book S
# A51ESP partition (UEFI, Secure Boot disabled on the target).
#
# Build runs in-source: GRUB 2.12's out-of-tree build fails on a missing
# grub-core/extra_deps.lst rule, while the in-source build is what distros do.
#
# Usage: bash scripts/linux/Build-A51Grub.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
SRC="$WORK/src"
OUT="${OUT:-$WORK/out/grub}"
GRUB_VER="${GRUB_VER:-2.12}"
TARBALL="grub-$GRUB_VER.tar.xz"
URL="https://ftp.gnu.org/gnu/grub/$TARBALL"

mkdir -p "$SRC" "$OUT"
cd "$SRC"

echo "== 1. fetch GRUB $GRUB_VER =="
if [ ! -f "$TARBALL" ]; then
  curl -fL --retry 3 -o "$TARBALL.part" "$URL"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "sha256: $(sha256sum "$TARBALL" | awk '{print $1}')"

echo "== 2. unpack =="
SRCDIR="$SRC/grub-$GRUB_VER"
if [ ! -d "$SRCDIR" ]; then tar -C "$SRC" -xf "$TARBALL"; fi
cd "$SRCDIR"

echo "== 3. configure for aarch64-efi (in source tree) =="
TARGET_CC=aarch64-linux-gnu-gcc \
  TARGET_OBJCOPY=aarch64-linux-gnu-objcopy \
  TARGET_STRIP=aarch64-linux-gnu-strip \
  TARGET_NM=aarch64-linux-gnu-nm \
  TARGET_RANLIB=aarch64-linux-gnu-ranlib \
  ./configure \
    --target=aarch64-linux-gnu \
    --with-platform=efi \
    --disable-werror \
    --disable-grub-emu-usb \
    --disable-efiemu \
    --disable-grub-themes \
    --enable-grub-mkfont=no \
    --prefix="$OUT" > configure.log 2>&1 || { echo "configure failed"; tail -30 configure.log; exit 1; }

echo "== 4. build =="
# The 2.12 tarball omits grub-core/extra_deps.lst which grub-core/Makefile
# expects as an (optional) extra-dependency fragment; an empty file is valid.
[ -f grub-core/extra_deps.lst ] || : > grub-core/extra_deps.lst
make -j"$(nproc)" > build.log 2>&1 || { echo "make failed"; tail -40 build.log; exit 1; }
make install > install.log 2>&1 || true

echo "== 5. locate grub-mkimage =="
MKIMAGE="$SRCDIR/grub-mkimage"
ls -l "$MKIMAGE"
mkdir -p "$OUT"
cp -a "$SRCDIR/grub-core" "$OUT/grub-core"
cp -a "$MKIMAGE" "$OUT/grub-mkimage"
echo "GRUB arm64-efi build complete: $OUT"
ls "$OUT/grub-core" | head -5
