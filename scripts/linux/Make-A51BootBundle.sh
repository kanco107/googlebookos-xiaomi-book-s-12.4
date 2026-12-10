#!/usr/bin/env bash
# Assemble the a51 UEFI boot bundle and a ready-to-write USB disk image:
#
#   A51ESP (FAT32, GPT partition name "A51ESP")
#   ├── /EFI/BOOT/BOOTAA64.EFI      GRUB arm64-efi, a51 search logic embedded
#   ├── /EFI/BOOT/grub.cfg          a51 menu (bring-up / rescue / power off)
#   └── /A51/
#       ├── Image                   GooglebookOS 6.18.60 a51 kernel
#       ├── sc8180x-xiaomi-book-12.4.dtb
#       ├── initramfs.cpio.gz       bring-up initramfs (busybox shell + evidence)
#       ├── CMDLINE.txt
#       └── A51-IMAGE.txt           profile marker
#
# Nothing here touches any internal disk: the output is a plain .img file plus
# a directory tree, both on the D: drive.
#
# Usage: bash scripts/linux/Make-A51BootBundle.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
OUT="${OUT:-$WORK/out/bundle}"
KERNEL_OUT="${KERNEL_OUT:-$WORK/out/kernel}"
INITRAMFS="${INITRAMFS:-$WORK/out/initramfs/initramfs.cpio.gz}"
GRUB_BLD="${GRUB_BLD:-$WORK/out/grub}"
IMG_SIZE_MB="${IMG_SIZE_MB:-1024}"
ESP_MB="${ESP_MB:-900}"
DTB_NAME="sc8180x-xiaomi-book-12.4.dtb"
MARKER="A51-IMAGE.txt"

: "${KERNEL_OUT:?}"
[ -f "$KERNEL_OUT/Image" ] || { echo "ERROR: missing $KERNEL_OUT/Image (run Build-A51Kernel.sh)"; exit 1; }
[ -f "$KERNEL_OUT/$DTB_NAME" ] || { echo "ERROR: missing $KERNEL_OUT/$DTB_NAME"; exit 1; }
[ -f "$INITRAMFS" ] || { echo "ERROR: missing $INITRAMFS (run Build-A51Initramfs.sh)"; exit 1; }
[ -x "$GRUB_BLD/grub-mkimage" ] || { echo "ERROR: missing $GRUB_BLD/grub-mkimage (run Build-A51Grub.sh)"; exit 1; }

rm -rf "$OUT"
ESP="$OUT/esp"
mkdir -p "$ESP/EFI/BOOT" "$ESP/A51" "$OUT/meta"

CMDLINE="gbos.device=a51 gbos.storage=usb gbos.payload=a51 gbos.rescue=0 clk_ignore_unused pd_ignore_unused console=tty0 loglevel=7 ignore_loglevel panic=0 printk.devkmsg=on"

echo "== 1. copy payload =="
cp "$KERNEL_OUT/Image" "$ESP/A51/Image"
cp "$KERNEL_OUT/$DTB_NAME" "$ESP/A51/$DTB_NAME"
DTB2_NAME="${DTB_NAME%.dtb}-nogpu.dtb"
if [ -f "$KERNEL_OUT/$DTB2_NAME" ]; then
  cp "$KERNEL_OUT/$DTB2_NAME" "$ESP/A51/$DTB2_NAME"
else
  echo "WARN: $DTB2_NAME missing - GPU-disabled boot entry will be omitted"
  DTB2_NAME=""
fi
cp "$INITRAMFS" "$ESP/A51/initramfs.cpio.gz"
echo "$CMDLINE" > "$ESP/A51/CMDLINE.txt"

# Firmware drop-in: files placed here are copied to /lib/firmware by the
# initramfs before the display modules load, so a firmware extraction on the
# Book S can be tested by dropping the file onto the FAT32 ESP - no rebuild.
mkdir -p "$ESP/A51/firmware"
cat > "$ESP/A51/firmware/README.txt" <<'EOF'
Optional firmware drop-in.

Files placed under A51/firmware/ are copied to /lib/firmware by the a51
bring-up initramfs before msm/panel are loaded. Directories are preserved, so
the layout mirrors /lib/firmware, for example:

  A51/firmware/qcom/a650_zap.mbn
  A51/firmware/qcom/sc8180x/venus.mbn

The files must come from a firmware source the user is allowed to use (for
example an extraction from the Book S Windows driver package on the user's own
device). They are never part of the public image.
EOF

cat > "$ESP/$MARKER" <<EOF
profile: xiaomi-book-s-a51
payload: GooglebookOS 6.18.60 + linux-a51 Book S device tree
built: $(date -u +%Y-%m-%dT%H:%M:%SZ)
kernel_sha256: $(sha256sum "$ESP/A51/Image" | awk '{print $1}')
dtb_sha256: $(sha256sum "$ESP/A51/$DTB_NAME" | awk '{print $1}')
initramfs_sha256: $(sha256sum "$ESP/A51/initramfs.cpio.gz" | awk '{print $1}')
EOF

echo "== 2. grub.cfg =="
cat > "$ESP/EFI/BOOT/grub.cfg" <<EOF
insmod part_gpt
insmod part_msdos
insmod fat
insmod gzio
insmod search
set timeout=10
set default=0

menuentry '1. GooglebookOS a51 bring-up (6.18.60, msm + Book S panel)' --id gbos-a51-bringup {
    search --no-floppy --set=root --file /$MARKER
    devicetree /A51/$DTB_NAME
    linux /A51/Image $CMDLINE
    initrd /A51/initramfs.cpio.gz
}

menuentry '2. GooglebookOS a51 bring-up (msm + panel, GPU disabled)' --id gbos-a51-nogpu {
    search --no-floppy --set=root --file /$MARKER
    devicetree /A51/${DTB_NAME%.dtb}-nogpu.dtb
    linux /A51/Image $CMDLINE
    initrd /A51/initramfs.cpio.gz
}

menuentry '3. GooglebookOS a51 bring-up (no msm, EFI framebuffer console)' --id gbos-a51-nomsm {
    search --no-floppy --set=root --file /$MARKER
    devicetree /A51/$DTB_NAME
    linux /A51/Image $CMDLINE a51.no_msm
    initrd /A51/initramfs.cpio.gz
}

menuentry '4. GooglebookOS a51 rescue shell (earlycon, no msm)' --id gbos-a51-rescue {
    search --no-floppy --set=root --file /$MARKER
    devicetree /A51/$DTB_NAME
    linux /A51/Image gbos.device=a51 gbos.storage=usb gbos.payload=a51 gbos.rescue=1 clk_ignore_unused pd_ignore_unused earlycon loglevel=8 ignore_loglevel panic=0 efi=novamap a51.no_msm
    initrd /A51/initramfs.cpio.gz
}

menuentry '5. Windows Boot Manager' --id win {
    insmod part_gpt
    insmod fat
    search --no-floppy --file --set=root /EFI/Microsoft/Boot/bootmgfw.efi
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}

menuentry '6. Power off' { halt }
menuentry '7. Reboot' { reboot }
EOF

echo "== 3. BOOTAA64.EFI (GRUB standalone) =="
cat > "$OUT/meta/embed.cfg" <<'EOF'
search --no-floppy --file --set=esp /EFI/BOOT/grub.cfg
if [ -n "$esp" ]; then
  set root=$esp
  set prefix=($esp)/EFI/BOOT
fi
normal
EOF
MODULES="normal search search_fs_file search_fs_uuid search_label part_gpt part_msdos fat ext2 exfat configfile linux fdt efi_gop all_video gfxterm gfxmenu font video terminal test echo true sleep reboot halt gzio"
"$GRUB_BLD/grub-mkimage" -d "$GRUB_BLD/grub-core" -O arm64-efi \
  -p /EFI/BOOT -c "$OUT/meta/embed.cfg" -o "$ESP/EFI/BOOT/BOOTAA64.EFI" $MODULES
ls -l "$ESP/EFI/BOOT/BOOTAA64.EFI"
file "$ESP/EFI/BOOT/BOOTAA64.EFI" || true

echo "== 4. FAT32 ESP image =="
ESPIMG="$OUT/meta/a51esp.vfat"
dd if=/dev/zero of="$ESPIMG" bs=1M count="$ESP_MB" status=none
mkfs.vfat -F 32 -n A51ESP "$ESPIMG" >/dev/null
mcopy -i "$ESPIMG" -s "$ESP"/* ::/
mdir -i "$ESPIMG" ::/ | head -20

echo "== 5. GPT disk image =="
IMG="$OUT/a51-usb.img"
truncate -s "$((IMG_SIZE_MB))M" "$IMG"
sgdisk -o "$IMG" >/dev/null
sgdisk -n "1:2048:+${ESP_MB}M" -t 1:ef00 -c 1:A51ESP "$IMG" >/dev/null
dd if="$ESPIMG" of="$IMG" bs=1M seek=1 conv=notrunc status=none
sync
sgdisk -p "$IMG"

echo "== 6. manifest =="
{
  echo "profile=xiaomi-book-s-a51"
  echo "image=$IMG"
  echo "image_bytes=$(stat -c %s "$IMG")"
  echo "image_sha256=$(sha256sum "$IMG" | awk '{print $1}')"
  echo "esp_image_sha256=$(sha256sum "$ESPIMG" | awk '{print $1}')"
  echo "kernel=$(sha256sum "$ESP/A51/Image" | awk '{print $1}')"
  echo "dtb=$(sha256sum "$ESP/A51/$DTB_NAME" | awk '{print $1}')"
  echo "initramfs=$(sha256sum "$ESP/A51/initramfs.cpio.gz" | awk '{print $1}')"
  echo "bootaa64=$(sha256sum "$ESP/EFI/BOOT/BOOTAA64.EFI" | awk '{print $1}')"
} | tee "$OUT/meta/MANIFEST.txt"

echo
echo "bundle ready:"
ls -lh "$IMG" "$ESPIMG"
echo "ESP tree: $ESP"
