#!/usr/bin/env bash
# Book S single-slice Video-mode DSC fix:
#   The Xiaomi Book S 12.4 panel (csot,pnc357db1-4) is driven over single DSI0
#   with all 1600 pixels in 1 DSC slice (dsc->slice_count == 1).
#   In 6.18.60 without this fix:
#     1. dpu_encoder.c allocates topology->num_dsc = 2 whenever catalog has >=2
#        DSC blocks, mismatching the 1-slice panel geometry.
#     2. dpu_encoder_phys_vid.c + dpu_hw_intf.c program the video active data
#        window without dce_bytes_per_line/3, causing DSI FIFO/timeout errors
#        ("dsi_err_worker: status=5") and a black screen after msmdrmfb binds.
#     3. dsi_host.c should keep wide_bus disabled for video-mode DSC.
#
# Ported from linux-a51 (61e80c87ac36).
#
# Usage: bash scripts/linux/Port-A51DscFix.sh
set -euo pipefail

WORK="${WORK:-$HOME/work/a51}"
K="${KDIR:-$WORK/kernel/linux-6.18.60}"

cd "$K"

echo "== patch DPU/DSI single-slice Video-mode DSC =="
python3 - "$K" <<'PY'
import os, sys

K = sys.argv[1]

def patch_file(rel, replacements):
    path = os.path.join(K, rel)
    src = open(path).read()
    changed = False
    for name, old, new in replacements:
        if new in src:
            print(f"  already applied: {rel} ({name})")
            continue
        cnt = src.count(old)
        if cnt != 1:
            raise SystemExit(f"ERROR: {rel} ({name}): expected 1 match, found {cnt}")
        src = src.replace(old, new)
        print(f"  patched: {rel} ({name})")
        changed = True
    if changed:
        open(path, "w").write(src)

# 1. dpu_encoder.c: 1 DSC block when num_intf == 1 && slice_count == 1
patch_file("drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c", [
    (
        "single_slice_num_dsc",
        "\t\tif (topology->num_intf >= 2 || dpu_kms->catalog->dsc_count >= 2)\n"
        "\t\t\ttopology->num_dsc = 2;",
        "\t\t/* Single-interface panels with one DSC slice need one DSC block. */\n"
        "\t\tif (topology->num_intf == 1 && dsc->slice_count == 1)\n"
        "\t\t\ttopology->num_dsc = 1;\n"
        "\t\telse if (topology->num_intf >= 2 || dpu_kms->catalog->dsc_count >= 2)\n"
        "\t\t\ttopology->num_dsc = 2;",
    ),
])

# 2. dpu_hw_intf.h: add dce_bytes_per_line field
patch_file("drivers/gpu/drm/msm/disp/dpu1/dpu_hw_intf.h", [
    (
        "dce_bytes_per_line",
        "\tbool wide_bus_en;\n"
        "\tbool compression_en;\n"
        "};",
        "\tbool wide_bus_en;\n"
        "\tbool compression_en;\n"
        "\tu32 dce_bytes_per_line;\n"
        "};",
    ),
])

# 3. dpu_encoder_phys_vid.c: compute dce_bytes_per_line & DIV_ROUND_UP width
patch_file("drivers/gpu/drm/msm/disp/dpu1/dpu_encoder_phys_vid.c", [
    (
        "include_msm_dsc_helper",
        '#include "disp/msm_disp_snapshot.h"\n',
        '#include "disp/msm_disp_snapshot.h"\n'
        '#include "msm_dsc_helper.h"\n',
    ),
    (
        "dsc_timing_width_and_bytes",
        "\t\ttiming->width = timing->width * drm_dsc_get_bpp_int(dsc) /\n"
        "\t\t\t\t(dsc->bits_per_component * 3);\n"
        "\t\ttiming->xres = timing->width;\n",
        "\t\ttiming->width = DIV_ROUND_UP(timing->width *\n"
        "\t\t\t\tdrm_dsc_get_bpp_int(dsc),\n"
        "\t\t\t\tdsc->bits_per_component * 3);\n"
        "\t\ttiming->xres = timing->width;\n"
        "\t\ttiming->dce_bytes_per_line = msm_dsc_get_bytes_per_line(dsc);\n",
    ),
])

# 4. dpu_hw_intf.c: adjust data_width for compressed DSI stream
patch_file("drivers/gpu/drm/msm/disp/dpu1/dpu_hw_intf.c", [
    (
        "dsc_data_width",
        "\tif (p->wide_bus_en && !dp_intf)\n"
        "\t\tdata_width = p->width >> 1;\n",
        "\tif (p->compression_en && !dp_intf) {\n"
        "\t\tif (p->wide_bus_en)\n"
        "\t\t\tdata_width = DIV_ROUND_UP(p->dce_bytes_per_line, 6);\n"
        "\t\telse\n"
        "\t\t\tdata_width = DIV_ROUND_UP(p->dce_bytes_per_line, 3);\n"
        "\t} else if (p->wide_bus_en && !dp_intf) {\n"
        "\t\tdata_width = p->width >> 1;\n"
        "\t}\n",
    ),
])

# 5. dsi_host.c: keep wide_bus off for video-mode DSC
patch_file("drivers/gpu/drm/msm/dsi/dsi_host.c", [
    (
        "video_mode_no_wide_bus",
        "bool msm_dsi_host_is_wide_bus_enabled(struct mipi_dsi_host *host)\n"
        "{\n"
        "\tstruct msm_dsi_host *msm_host = to_msm_dsi_host(host);\n"
        "\n"
        "\treturn msm_host->dsc &&\n",
        "bool msm_dsi_host_is_wide_bus_enabled(struct mipi_dsi_host *host)\n"
        "{\n"
        "\tstruct msm_dsi_host *msm_host = to_msm_dsi_host(host);\n"
        "\n"
        "\tif (msm_host->mode_flags & MIPI_DSI_MODE_VIDEO)\n"
        "\t\treturn false;\n"
        "\n"
        "\treturn msm_host->dsc &&\n",
    ),
])
PY

echo "== commit =="
git add \
  drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c \
  drivers/gpu/drm/msm/disp/dpu1/dpu_hw_intf.h \
  drivers/gpu/drm/msm/disp/dpu1/dpu_encoder_phys_vid.c \
  drivers/gpu/drm/msm/disp/dpu1/dpu_hw_intf.c \
  drivers/gpu/drm/msm/dsi/dsi_host.c

if git diff --cached --quiet; then
  echo "nothing to commit"
else
  git commit -q -m "drm/msm/dpu: fix single-slice video-mode DSC for Book S a51" \
    -m "Book S 12.4 (csot,pnc357db1-4) uses single DSI0 with 1 DSC slice (1600px)." \
    -m "Without this fix, 6.18.60 allocates 2 DSC blocks and programs uncompressed" \
    -m "INTF data_width, causing dsi_err_worker: status=5 and a black screen." \
    -m "Ported from linux-a51 61e80c87ac36."
fi
git log --oneline -3
