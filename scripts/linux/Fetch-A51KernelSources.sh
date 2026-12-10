#!/usr/bin/env bash
# Fetch and prepare the reproducible kernel source base for the
# Xiaomi Book S (a51) GooglebookOS port:
#
#   official Linux 6.18.60 (kernel.org, pinned sha256)
#     + GooglebookOS Surface baseline patch (reference checkout, pinned sha256)
#       => GooglebookOS 6.18.60 Android kernel base
#   + Book S device tree sources from CerteKim/linux-a51 (pinned commit)
#
# Everything is written under the WSL native filesystem, which lives on the
# D: drive (ext4.vhdx was moved to D:\WSL\Ubuntu), so the C: drive is not used.
#
# Prerequisites: Run-PrepareBuildEnv (clang/lld/git/curl) installed.
# Usage:
#   bash /mnt/d/.../scripts/linux/Fetch-A51KernelSources.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
SRC="$WORK/src"
KERNEL_TARBALL="linux-6.18.60.tar.xz"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v6.x/$KERNEL_TARBALL"
KERNEL_SHA256="3c2f44ef6acc021a7ad444d9a2e6ec1ef488ff09368793d0004a6080f69d621e"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
REF_DIR="$REPO_DIR/references/googlebookos_surface_pro_x"
PATCH="$REF_DIR/patches/kernel-6.18-surface-baseline.patch"
PATCH_SHA256="32d2dc55dcd64c8b89114be1b2dcb2dd67340f5c27f02406aae060fb811f7125"

LXA51_URL="https://github.com/CerteKim/linux-a51"
LXA51_COMMIT="61e80c87ac362012d0f5d0663eebe32468aa6091"

mkdir -p "$SRC" "$WORK/kernel" "$WORK/ref"

sha256_of() { sha256sum "$1" | awk '{print $1}'; }

echo "== 1. Linux 6.18.60 tarball =="
if [ -f "$SRC/$KERNEL_TARBALL" ] && [ "$(sha256_of "$SRC/$KERNEL_TARBALL")" = "$KERNEL_SHA256" ]; then
  echo "already present and pinned: $SRC/$KERNEL_TARBALL"
else
  curl -fL --retry 3 --continue-at - -o "$SRC/$KERNEL_TARBALL.part" "$KERNEL_URL"
  got="$(sha256_of "$SRC/$KERNEL_TARBALL.part")"
  if [ "$got" != "$KERNEL_SHA256" ]; then
    echo "ERROR: kernel sha256 mismatch: $got" >&2
    exit 1
  fi
  mv "$SRC/$KERNEL_TARBALL.part" "$SRC/$KERNEL_TARBALL"
  echo "downloaded and verified"
fi

echo "== 2. baseline patch =="
if [ ! -f "$PATCH" ]; then
  echo "ERROR: missing $PATCH" >&2
  exit 1
fi
if [ "$(sha256_of "$PATCH")" != "$PATCH_SHA256" ]; then
  echo "ERROR: patch sha256 mismatch" >&2
  exit 1
fi
echo "verified: $PATCH"

echo "== 3. extract kernel tree =="
KDIR="$WORK/kernel/linux-6.18.60"
if [ -d "$KDIR" ]; then
  echo "tree already extracted: $KDIR"
else
  tar -C "$WORK/kernel" -xf "$SRC/$KERNEL_TARBALL"
fi

echo "== 4. git baseline + apply GooglebookOS patch =="
cd "$KDIR"
if [ ! -d .git ]; then
  git init -q .
  git config user.name  "a51-port"
  git config user.email "a51-port@localhost"
  git add -A
  git commit -q -m "linux-6.18.60 pristine (kernel.org sha256 verified)" \
    -m "tarball sha256: $KERNEL_SHA256"
fi
# NOTE: do not pipe `git log` into `grep -q` here - with `set -o pipefail`
# grep exiting early sends SIGPIPE to git (status 141) and the patch would be
# re-applied on top of an already patched tree.
LOG_SUBJECTS="$(git log --format=%s -n 5)"
case "$LOG_SUBJECTS" in
*"googlebookos baseline patch"*) PATCH_APPLIED=1 ;;
*) PATCH_APPLIED=0 ;;
esac
if [ "$PATCH_APPLIED" -eq 0 ]; then
  git apply --index "$PATCH"
  git commit -q -m "googlebookos baseline patch (surface 6.18 baseline)" \
    -m "patch sha256: $PATCH_SHA256"
fi
git log --oneline | head -3

echo "== 5. linux-a51 device tree source =="
# Only arch/arm64/boot/dts/qcom plus the a51 helper scripts are needed.
# git-over-TLS to github is flaky on this host, so codeload tarball is the
# primary path; a git clone is attempted first only when it is already present.
R="$WORK/ref/linux-a51"
DTS_TARBALL="$SRC/linux-a51-$LXA51_COMMIT.tar.gz"
if [ -d "$R/arch/arm64/boot/dts/qcom" ]; then
  echo "device tree sources already present: $R/arch/arm64/boot/dts/qcom"
else
  if [ ! -f "$DTS_TARBALL" ]; then
    curl -fL --retry 5 --continue-at - \
      -o "$DTS_TARBALL.part" \
      "https://codeload.github.com/CerteKim/linux-a51/tar.gz/$LXA51_COMMIT"
    mv "$DTS_TARBALL.part" "$DTS_TARBALL"
  fi
  echo "tarball: $(sha256sum "$DTS_TARBALL" | awk '{print $1}')"
  rm -rf "$R"
  mkdir -p "$R"
  tar -C "$R" -xzf "$DTS_TARBALL" --strip-components=1 \
      --wildcards '*/arch/arm64/boot/dts/qcom/*' \
      '*/drivers/gpu/drm/panel/panel-himax-hx83121a.c'
  echo "$LXA51_COMMIT" > "$R/COMMIT.txt"
fi
if [ ! -f "$R/drivers/gpu/drm/panel/panel-himax-hx83121a.c" ] && [ -f "$DTS_TARBALL" ]; then
  tar -C "$R" -xzf "$DTS_TARBALL" --strip-components=1 \
      --wildcards '*/drivers/gpu/drm/panel/panel-himax-hx83121a.c'
fi
echo "linux-a51 device tree commit: $(cat "$R/COMMIT.txt" 2>/dev/null || echo unknown)"
ls "$R/arch/arm64/boot/dts/qcom/" | grep -i -E 'sc8180x.*(xiaomi|a51|book)' || true

echo
echo "== ready =="
echo "kernel tree : $KDIR"
echo "linux-a51   : $R"
echo "sources     : $SRC"
