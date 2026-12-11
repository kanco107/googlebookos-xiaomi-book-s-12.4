#!/usr/bin/env bash
# Build Xiaomi Book S 12.4 (a51) ARM64 UEFI Touch Graphical Dual-Boot Menu (a51-bootmenu.efi)
# Reuses the gnu-efi ARM64 toolchain already built in $WORK/build/slbounce-a51.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$HOME/work/a51}"
GNUEFI="$WORK/build/slbounce-a51/external/gnu-efi"
BWORK="$WORK/build/bootmenu-a51"
EOUT="$WORK/out/el2"
SRC="$SCRIPT_DIR/bootmenu/a51_bootmenu.c"

[ -f "$GNUEFI/aarch64/lib/libefi.a" ] || { echo "Run Build-A51VenusAndEl2.sh first to build gnu-efi"; exit 1; }
mkdir -p "$BWORK" "$EOUT"

echo "== Build a51-bootmenu.efi (ARM64 UEFI Touch Boot Picker) =="
aarch64-linux-gnu-gcc \
  -I"$GNUEFI/inc" -I"$GNUEFI/inc/aarch64" -I"$GNUEFI/inc/protocol" \
  -fpic -fshort-wchar -fno-stack-protector -ffreestanding -O2 \
  -DCONFIG_aarch64 -D__MAKEWITH_GNUEFI -DGNU_EFI_USE_MS_ABI -mstrict-align \
  -c "$SRC" -o "$BWORK/a51_bootmenu.o"

aarch64-linux-gnu-gcc \
  -Wl,--defsym=EFI_SUBSYSTEM=10 \
  -Wl,--no-wchar-size-warning -e efi_main -s -Wl,-Bsymbolic -nostdlib -shared \
  -L"$GNUEFI/aarch64/lib" -L"$GNUEFI/aarch64/gnuefi" \
  "$GNUEFI/aarch64/gnuefi/crt0-efi-aarch64.o" "$BWORK/a51_bootmenu.o" \
  -o "$BWORK/a51-bootmenu.so" \
  -lefi -lgnuefi -T "$GNUEFI/gnuefi/elf_aarch64_efi.lds"

aarch64-linux-gnu-objcopy \
  -j .text -j .sdata -j .data -j .dynamic -j .dynsym -j .rel* -j .rela* -j .reloc -j .eh_frame \
  -O binary "$BWORK/a51-bootmenu.so" "$EOUT/a51-bootmenu.efi"

ls -lh "$EOUT/a51-bootmenu.efi"
echo "BOOTMENU_BUILD_DONE"
