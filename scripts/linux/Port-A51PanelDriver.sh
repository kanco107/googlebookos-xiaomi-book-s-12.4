#!/usr/bin/env bash
# Port the Xiaomi Book S 12.4 DSI panel driver (CSOT PNC357DB1-4, Himax
# HX83121A family) from the linux-a51 tree into the GooglebookOS 6.18.60 tree.
#
# 6.18.60 has no panel-himax-hx83121a.c at all - the whole driver is added by
# the linux-a51 tree - so the port copies the file and registers it in the
# panel Kconfig/Makefile. Any API drift is fixed with small local edits that
# are recorded by the commit this script creates.
#
# Usage: bash scripts/linux/Port-A51PanelDriver.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
K="${KDIR:-$WORK/kernel/linux-6.18.60}"
REF="${REF:-$WORK/ref/linux-a51}"
PANELDIR="$K/drivers/gpu/drm/panel"
if [ -f "$REF/drivers/gpu/drm/panel/panel-himax-hx83121a.c" ]; then
  SRC="$REF/drivers/gpu/drm/panel/panel-himax-hx83121a.c"
else
  SRC="$WORK/ref/linux-a51-tree/drivers/gpu/drm/panel/panel-himax-hx83121a.c"
fi

cd "$K"

echo "== 1. copy driver source =="
[ -f "$SRC" ] || { echo "ERROR: missing $SRC"; exit 1; }
cp -v "$SRC" "$PANELDIR/panel-himax-hx83121a.c"

echo "== 2. Kconfig entry =="
KCONF="$PANELDIR/Kconfig"
if ! grep -q "config DRM_PANEL_HIMAX_HX83121A" "$KCONF"; then
  cat >> "$KCONF" <<'EOF'

config DRM_PANEL_HIMAX_HX83121A
	tristate "Himax HX83121A based DSI panels (Xiaomi Book S 12.4)"
	depends on OF
	depends on DRM_MIPI_DSI
	depends on BACKLIGHT_CLASS_DEVICE
	select DRM_DSC
	help
	  DSI panel driver for Himax HX83121A based panels, including the
	  CSOT PNC357DB1-4 found in the Xiaomi Book S 12.4 (a51). The panel
	  needs DSC (display stream compression) for its full resolution.

	  Say Y here if you have such a panel.
EOF
  echo "Kconfig entry added"
else
  echo "Kconfig entry already present"
fi

echo "== 3. Makefile entry =="
MK="$PANELDIR/Makefile"
if ! grep -q "panel-himax-hx83121a" "$MK"; then
  echo 'obj-$(CONFIG_DRM_PANEL_HIMAX_HX83121A) += panel-himax-hx83121a.o' >> "$MK"
  echo "Makefile entry added"
else
  echo "Makefile entry already present"
fi

echo "== 4. commit =="
git add drivers/gpu/drm/panel/panel-himax-hx83121a.c \
        drivers/gpu/drm/panel/Kconfig \
        drivers/gpu/drm/panel/Makefile
if git diff --cached --quiet; then
  echo "nothing to commit"
else
  git commit -q -m "drm/panel: add Himax HX83121A panel driver for Book S 12.4" \
    -m "Ported from linux-a51 61e80c87ac36; the CSOT PNC357DB1-4 panel of" \
    -m "the Xiaomi Book S 12.4 requires DSC and the ACPI/GPU0 init path." \
    -m "Local edits (if any) are limited to 6.18 API compatibility."
fi
git log --oneline -3
