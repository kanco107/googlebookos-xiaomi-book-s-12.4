#!/usr/bin/env bash
# Build the a51 bring-up initramfs: static aarch64 busybox + the first-boot
# script that finds the a51 ESP on USB storage, optionally applies a firmware
# drop-in, loads the DRM display stack (msm + Book S panel) and persists
# evidence (dmesg, DT, DRM/USB/PCI state) back onto the ESP.
#
# The shell scripts that become /init, /etc/init.d/rcS and /etc/inittab live
# next to this script under initramfs/ so they can be reviewed and edited
# without touching the build logic.
#
# Usage: bash scripts/linux/Build-A51Initramfs.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HOME/work/a51}"
SRC="$WORK/src"
BLD="$WORK/build/busybox"
ROOT="$WORK/build/initramfs-root"
OUT="${OUT:-$WORK/out/initramfs}"
KERNEL_OUT="${KERNEL_OUT:-$WORK/out/kernel}"
MODSTAGE="${MODSTAGE:-$KERNEL_OUT/modules}"
ASSETS="$HERE/initramfs"
BB_VER="${BB_VER:-1.37.0}"
TARBALL="busybox-$BB_VER.tar.bz2"
URL="https://busybox.net/downloads/$TARBALL"
CROSS="aarch64-linux-gnu-"

mkdir -p "$SRC" "$OUT" "$WORK/build"
cd "$SRC"

echo "== 1. fetch busybox $BB_VER =="
if [ ! -f "$TARBALL" ]; then
  curl -fL --retry 3 -o "$TARBALL.part" "$URL"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "sha256: $(sha256sum "$TARBALL" | awk '{print $1}')"

echo "== 2. cross build static aarch64 busybox =="
SRCDIR="$SRC/busybox-$BB_VER"
if [ ! -d "$SRCDIR" ]; then tar -C "$SRC" -xf "$TARBALL"; fi
rm -rf "$BLD"; cp -a "$SRCDIR" "$BLD"
cd "$BLD"
make ARCH=arm64 CROSS_COMPILE="$CROSS" defconfig >/dev/null
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
sed -i 's/^CONFIG_TC=y/# CONFIG_TC is not set/' .config
sed -i 's/^CONFIG_TC=n/# CONFIG_TC is not set/' .config
# x86 SHA-NI hardware acceleration breaks the aarch64 cross build
sed -i 's/^CONFIG_SHA1_HWACCEL=y/# CONFIG_SHA1_HWACCEL is not set/' .config
sed -i 's/^CONFIG_SHA256_HWACCEL=y/# CONFIG_SHA256_HWACCEL is not set/' .config
sed -i 's/^CONFIG_FEATURE_WTMP=y/# CONFIG_FEATURE_WTMP is not set/' .config
make ARCH=arm64 CROSS_COMPILE="$CROSS" -j"$(nproc)" > build.log 2>&1 || {
  echo "busybox build failed"; tail -30 build.log; exit 1; }
file busybox

echo "== 3. assemble rootfs =="
rm -rf "$ROOT"
mkdir -p "$ROOT"/{bin,sbin,etc/init.d,proc,sys,dev,run,tmp,root,mnt/usb,var/log,lib/firmware}
make ARCH=arm64 CROSS_COMPILE="$CROSS" CONFIG_PREFIX="$ROOT" install >/dev/null
cp -f busybox "$ROOT/bin/busybox"
cp -f "$ASSETS/init" "$ROOT/init"
cp -f "$ASSETS/rcS" "$ROOT/etc/init.d/rcS"
cp -f "$ASSETS/inittab" "$ROOT/etc/inittab"
chmod +x "$ROOT/init" "$ROOT/etc/init.d/rcS" "$ROOT/bin/busybox"
ln -sf /bin/busybox "$ROOT/bin/sh"

echo "== 4. stage DRM/MSM modules into the initramfs =="
KREL="${KREL:-$(cat "$KERNEL_OUT/kernelrelease" 2>/dev/null || true)}"
if [ -n "$KREL" ] && [ -d "$MODSTAGE/lib/modules/$KREL" ]; then
  python3 - "$MODSTAGE/lib/modules/$KREL" "$ROOT/lib/modules/$KREL" <<'PY'
import os, sys, shutil
kdir, ddir = sys.argv[1], sys.argv[2]
dep = os.path.join(kdir, 'modules.dep')

def modname(path):
    base = os.path.basename(path)
    for suf in ('.ko', '.ko.xz', '.ko.zst', '.ko.gz', '.ko.lz4'):
        if base.endswith(suf):
            return base[:-len(suf)]
    return base

full, entries = {}, {}
for line in open(dep):
    line = line.strip()
    if not line or ':' not in line:
        continue
    mod, deps = line.split(':', 1)
    mod = mod.strip()
    name = modname(mod)
    full[name] = mod
    entries[name] = [modname(os.path.basename(d)) for d in deps.split()]

want = [
    # display + backlight stack
    'msm', 'panel-himax-hx83121a', 'leds-qcom-lpg',
    # USB host stack: dwc3/xhci are built-in but their PHYs are modules, and
    # without them the USB stick never enumerates (no /dev/sda -> no evidence)
    'typec', 'phy-qcom-qmp-combo', 'phy-qcom-snps-femto-v2',
    'qcom-refgen-regulator',
]
seen, queue = set(), list(want)
while queue:
    name = queue.pop()
    if name in seen or name not in full:
        continue
    seen.add(name)
    queue.extend(entries.get(name, []))

os.makedirs(ddir, exist_ok=True)
total = 0
for name in sorted(seen):
    src = os.path.join(kdir, full[name])
    dst = os.path.join(ddir, full[name])
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)
    total += os.path.getsize(src)
print(f"staged {len(seen)} modules ({total/1048576:.1f} MiB) into initramfs")
PY
  depmod -b "$ROOT" "$KREL" 2>/dev/null || true
  echo "module tree: $(find "$ROOT/lib/modules" -name '*.ko*' | wc -l) modules"
else
  echo "WARN: no kernel modules staged (KREL='${KREL:-}', MODSTAGE='$MODSTAGE')"
  echo "      display will stay on the EFI framebuffer console"
fi

echo "== 5. pack cpio.gz =="
cd "$ROOT"
find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$OUT/initramfs.cpio.gz"
ls -lh "$OUT/initramfs.cpio.gz"
echo "initramfs ready: $OUT/initramfs.cpio.gz"
