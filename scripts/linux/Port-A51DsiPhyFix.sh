#!/usr/bin/env bash
# Book S DSI PLL fix: the SC8180X DSI PHY needs the digital top (DIGTOP)
# powered up together with PLL_SHUTDOWNB deassertion, otherwise the VCO never
# locks ("DSI PLL(0) lock failed, status=0x00000000") and the panel never gets
# a valid video stream (white backlight, then black once msm bails out).
#
# linux-a51 carries this in drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c; 6.18.60
# only toggles PLL_SHUTDOWNB.  This script ports the two register updates and
# records them in the kernel tree git history.
#
# Usage: bash scripts/linux/Port-A51DsiPhyFix.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
K="${KDIR:-$WORK/kernel/linux-6.18.60}"
F="$K/drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c"

[ -f "$F" ] || { echo "ERROR: missing $F"; exit 1; }

cd "$K"

echo "== patch $F =="
python3 - "$F" <<'PY'
import sys

path = sys.argv[1]
src = open(path).read()

DISABLE_OLD = "\tdata &= ~DSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB;"
DISABLE_NEW = ("\tdata &= ~(DSI_7nm_PHY_CMN_CTRL_0_DIGTOP_PWRDN_B |\n"
               "\t\t  DSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB);")
ENABLE_OLD = "\tdata |= DSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB;"
ENABLE_NEW = ("\tdata |= DSI_7nm_PHY_CMN_CTRL_0_DIGTOP_PWRDN_B |\n"
              "\t\tDSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB;")

changed = False
for old, new, name in ((DISABLE_OLD, DISABLE_NEW, "disable_pll_bias"),
                       (ENABLE_OLD, ENABLE_NEW, "enable_pll_bias")):
    if new.split("\n")[0].strip() and new in src:
        print(f"  already applied: {name}")
        continue
    count = src.count(old)
    if count != 1:
        raise SystemExit(f"ERROR: expected exactly one '{name}' occurrence, found {count}")
    src = src.replace(old, new)
    print(f"  patched: {name}")
    changed = True

if changed:
    open(path, "w").write(src)
PY

echo "== verify =="
grep -n -A3 "DIGTOP_PWRDN_B |" "$F" | head -12

echo "== commit =="
git add drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c
if git diff --cached --quiet; then
  echo "nothing to commit"
else
  git commit -q -m "drm/msm/dsi: power up DIGTOP with the DSI 7nm PLL on a51" \
    -m "The SC8180X DSI PHY does not lock the VCO unless DIGTOP_PWRDN_B is" \
    -m "deasserted together with PLL_SHUTDOWNB. Symptom without it:" \
    -m "  DSI PLL(0) lock failed, status=0x00000000 -> panel gets no stream" \
    -m "(white backlight, then black when msm tears the pipeline down)." \
    -m "Ported from linux-a51 61e80c87ac36 (dsi_phy_7nm.c)."
fi
git log --oneline -3
