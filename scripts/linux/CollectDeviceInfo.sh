#!/usr/bin/env bash

set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PROJECT_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)"
STAMP="$(date -u +%Y%m%d-%H%M%S)"
OUT_DIR="${1:-$PROJECT_ROOT/artifacts/linux-info-$STAMP}"

mkdir -p "$OUT_DIR"

if [ "$(id -u)" -ne 0 ]; then
    printf 'WARNING: run with sudo to collect complete dmesg and firmware data.\n' >&2
fi

record() {
    name="$1"
    shift
    {
        printf '$'
        printf ' %s' "$@"
        printf '\n\n'
        "$@"
    } >"$OUT_DIR/$name.txt" 2>&1 || true
}

record_shell() {
    name="$1"
    command="$2"
    {
        printf '$ %s\n\n' "$command"
        sh -c "$command"
    } >"$OUT_DIR/$name.txt" 2>&1 || true
}

record uname uname -a
record os-release cat /etc/os-release
record cmdline cat /proc/cmdline
record cpuinfo cat /proc/cpuinfo
record meminfo cat /proc/meminfo
record dmi-host find /sys/class/dmi/id -maxdepth 1 -type f -print -exec cat {} \;
record acpi-tables find /sys/firmware/acpi/tables -maxdepth 2 -type f -print
record lsblk lsblk -o NAME,SIZE,FSTYPE,PARTTYPE,PARTLABEL,UUID,MOUNTPOINTS
record parted parted -l
record blkid blkid
record findmnt findmnt
record lspci lspci -nn
record lsusb lsusb
record modules cat /proc/modules
record firmware-list find /lib/firmware -maxdepth 5 -type f
record dev-tree find /proc/device-tree -maxdepth 4 -print
record dev-dri find /dev/dri -maxdepth 1 -print
record dev-video find /dev -maxdepth 1 -name 'video*' -print
record dev-rtc find /dev -maxdepth 1 -name 'rtc*' -print
record dev-udc find /sys/class/udc -maxdepth 2 -print
record usb-roles find /sys/class/usb_role -maxdepth 3 -type f -print
record typec-class find /sys/class/typec -maxdepth 3 -print
record power-supply find /sys/class/power_supply -maxdepth 2 -type f -print
record thermal find /sys/class/thermal -maxdepth 2 -type f -print
record block-by-name find /dev/block/by-name -maxdepth 1 -type l -print
record disk-by-partlabel find /dev/disk/by-partlabel -maxdepth 1 -type l -print
record efi-runtime ls -la /sys/firmware/efi 2>/dev/null
record efi-vars find /sys/firmware/efi/efivars -maxdepth 1 -type f -print

if command -v dtc >/dev/null 2>&1 && [ -d /sys/firmware/devicetree/base ]; then
    dtc -I fs -O dts -o "$OUT_DIR/live-devicetree.dts" \
        /sys/firmware/devicetree/base \
        2>"$OUT_DIR/live-devicetree-dtc.err" || true
fi

record_shell dmesg "dmesg"
record_shell journal-kernel "journalctl -k --no-pager"
record_shell rtc-status \
    'for r in /sys/class/rtc/rtc*; do [ -e "$r" ] || continue; echo "== $r =="; cat "$r/name" "$r/date" "$r/time" "$r/since_epoch" 2>/dev/null; done'
record_shell video-status \
    'for v in /sys/class/video4linux/video*; do [ -e "$v" ] || continue; echo "== $v =="; cat "$v/name" 2>/dev/null; done'
record_shell drm-status \
    'for d in /sys/class/drm/card* /sys/class/drm/renderD*; do [ -e "$d" ] || continue; echo "== $d =="; readlink -f "$d"; done'
record_shell usb-status \
    'for u in /sys/class/udc/*; do [ -e "$u" ] || continue; echo "== $u =="; cat "$u/state" "$u/current_speed" "$u/maximum_speed" 2>/dev/null; done; for r in /sys/class/usb_role/*; do [ -e "$r" ] || continue; echo "== $r =="; cat "$r/role" 2>/dev/null; done'

tar -czf "$OUT_DIR.tar.gz" -C "$(dirname "$OUT_DIR")" "$(basename "$OUT_DIR")"
printf '%s\n' "$OUT_DIR.tar.gz"

