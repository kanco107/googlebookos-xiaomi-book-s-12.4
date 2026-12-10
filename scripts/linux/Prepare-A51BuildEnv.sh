#!/usr/bin/env bash
# Prepare the x86_64 Ubuntu (WSL) build host for the Xiaomi Book S a51
# GooglebookOS kernel + EFI boot bundle build.
#
# Run from Windows:
#   wsl -d Ubuntu -- bash scripts/linux/Prepare-A51BuildEnv.sh
# The caller must have a valid sudo timestamp (e.g. `sudo -v`) or pass the
# password on stdin with `sudo -S`.
#
# The script is idempotent: it only installs missing packages and prints a
# verification table at the end.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

PKGS=(
  # base toolchain / kernel build
  build-essential bc bison flex libssl-dev libelf-dev
  zstd xz-utils lz4 cpio kmod rsync unzip file pv jq git
  # device tree + image assembly
  device-tree-compiler dosfstools mtools e2fsprogs uuid-runtime gdisk parted fdisk
  # arm64 cross compile (kernel uses LLVM=1, but binutils/gcc are used by GRUB
  # and for the static aarch64 busybox initramfs)
  clang lld llvm gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu
  libc6-dev-arm64-cross linux-libc-dev-arm64-cross
  # GRUB cross build for arm64-efi
  autoconf automake gettext help2man texinfo pkg-config libfreetype-dev
  # bring-up initramfs
  busybox-static
  # misc
  python3 python3-pip python3-venv ca-certificates curl wget
)

echo "== apt update =="
apt-get update -qq

echo "== install missing packages =="
MISSING=()
for p in "${PKGS[@]}"; do
  if ! dpkg -s "$p" >/dev/null 2>&1; then MISSING+=("$p"); fi
done
if [ ${#MISSING[@]} -gt 0 ]; then
  echo "installing: ${MISSING[*]}"
  apt-get install -y -qq --no-install-recommends "${MISSING[@]}"
else
  echo "all packages already installed"
fi

echo
echo "== verification =="
for t in clang ld.lld llvm-ar llvm-objcopy aarch64-linux-gnu-gcc aarch64-linux-gnu-objcopy \
         dtc mkfs.vfat mcopy sgdisk partprobe cpio zstd xz busybox grub-mkimage \
         autoconf automake make python3 git; do
  printf '%-28s ' "$t"
  if command -v "$t" >/dev/null 2>&1; then command -v "$t"; else echo "MISSING"; fi
done

echo
echo "== versions =="
clang --version | head -1
aarch64-linux-gnu-gcc --version | head -1 || true
dtc --version || true
echo "== done =="
