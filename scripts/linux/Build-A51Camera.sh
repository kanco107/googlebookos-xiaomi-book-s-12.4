#!/usr/bin/env bash
# Build Xiaomi Book S 12.4 (a51) SC8180X camera kernel modules:
#   1. qcom_spmi-regulator.ko (Book S camera LDOs: L1A/L2A/L10A/L14A/L17A)
#   2. camcc-sc8180x.ko, i2c-qcom-cci.ko, v4l2-cci.ko
#   3. qcom-camss.ko + videobuf2-dma-sg.ko (with GooglebookOS SC8180X CAMSS patches)
#   4. a51-gc5035.ko (Front 5MP) & a51-s5k3l6.ko (Rear 13MP) if present in scripts/linux/camera/
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/../../.." && pwd)"
REF="$REPO/references/googlebookos_surface_pro_x"
WORK="${WORK:-$HOME/work/a51}"
KDIR="${KDIR:-$WORK/kernel/linux-6.18.60}"
COUT="$WORK/out/camera"
CWORK="$WORK/build/camera-a51"

rm -rf "$CWORK"
mkdir -p "$CWORK/core" "$CWORK/camss" "$COUT"

echo "== 1. Build Book S camera core modules (SPMI LDOs, CAMCC, CCI, v4l2-cci) =="
cp "$KDIR/drivers/clk/qcom/camcc-sc8180x.c" \
   "$KDIR/drivers/i2c/busses/i2c-qcom-cci.c" \
   "$KDIR/drivers/media/v4l2-core/v4l2-cci.c" \
   "$CWORK/core/"

python3 - "$KDIR/drivers/regulator/qcom_spmi-regulator.c" "$CWORK/core/qcom_spmi-regulator.c" <<'PY'
import sys
from pathlib import Path
s = Path(sys.argv[1]).read_text()
marker = "static const struct of_device_id qcom_spmi_regulator_match[] = {"
assert s.count(marker) == 1, "match table not found in qcom_spmi-regulator.c"
table = """/* Xiaomi Book S 12.4 (a51) + SPX camera-only SPMI LDO table on PMIC A (pmic@1). */
static const struct spmi_regulator_data a51_camera_regulators[] = {
\t{ "l1",  0x4000, "vdd_l1" },
\t{ "l2",  0x4100, "vdd_l2" },
\t{ "l10", 0x4900, "vdd_l10" },
\t{ "l14", 0x4d00, "vdd_l14" },
\t{ "l17", 0x5000, "vdd_l17" },
\t{ }
};
"""
s = s.replace(
    marker,
    table + marker + '\n\t{ .compatible = "xiaomi,a51-camera-spmi-regulators", .data = a51_camera_regulators },',
    1,
)
Path(sys.argv[2]).write_text(s)
PY

cat > "$CWORK/core/Makefile" <<MK
obj-m += qcom_spmi-regulator.o camcc-sc8180x.o i2c-qcom-cci.o v4l2-cci.o
CFLAGS_v4l2-cci.o += -DCONFIG_V4L2_CCI_I2C=1
ccflags-y += -I$KDIR/drivers/clk/qcom
MK

# Include custom Book S sensor drivers if present
if [ -d "$SCRIPT_DIR/camera" ]; then
  for src in "$SCRIPT_DIR/camera"/*.c; do
    [ -f "$src" ] || continue
    base="$(basename "$src")"
    cp "$src" "$CWORK/core/$base"
    echo "obj-m += ${base%.c}.o" >> "$CWORK/core/Makefile"
  done
  for hdr in "$SCRIPT_DIR/camera"/*.h; do
    [ -f "$hdr" ] || continue
    cp "$hdr" "$CWORK/core/"
  done
fi

make -C "$KDIR" ARCH=arm64 LLVM=1 M="$CWORK/core" -j"$(nproc)" modules

echo "== 2. Build SC8180X qcom-camss.ko + videobuf2-dma-sg.ko =="
cp "$KDIR"/drivers/media/platform/qcom/camss/*.[ch] "$CWORK/camss/"
cp "$KDIR/drivers/media/common/videobuf2/videobuf2-dma-sg.c" "$CWORK/camss/"
sed 's/obj-$(CONFIG_VIDEO_QCOM_CAMSS)/obj-m/' "$KDIR/drivers/media/platform/qcom/camss/Makefile" > "$CWORK/camss/Makefile"
printf '\nobj-m += videobuf2-dma-sg.o\n' >> "$CWORK/camss/Makefile"
patch --batch --forward -d "$CWORK/camss" -p1 < "$REF/patches/camera/0003-camss-sc8180x-initial.patch"
patch --batch --forward -d "$CWORK/camss" -p1 < "$REF/patches/camera/0007-camss-balanced-s-stream-unwind.patch"
patch --batch --forward -d "$CWORK/camss" -p1 < "$REF/patches/camera/0009-camss-privacy-leds-vfe-lite-fifo.patch"
python3 - "$CWORK/camss/camss.c" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
old_bound = """\tcsiphy->cfg.csi2 = &csd->interface.csi2;
\tsubdev->host_priv = csiphy;

\treturn 0;"""
new_bound = """\tcsiphy->cfg.csi2 = &csd->interface.csi2;
\tsubdev->host_priv = csiphy;
\t{
\t\tstruct media_entity *input = &csiphy->subdev.entity;
\t\tstruct media_entity *sensor = &subdev->entity;
\t\tunsigned int i;
\t\tint ret;
\t\tfor (i = 0; i < sensor->num_pads; i++) {
\t\t\tif (sensor->pads[i].flags & MEDIA_PAD_FL_SOURCE)
\t\t\t\tbreak;
\t\t}
\t\tif (i < sensor->num_pads &&
\t\t    !media_entity_find_link(&sensor->pads[i], &input->pads[MSM_CSIPHY_PAD_SINK])) {
\t\t\tret = media_create_pad_link(sensor, i, input,
\t\t\t\t\t\t    MSM_CSIPHY_PAD_SINK,
\t\t\t\t\t\t    MEDIA_LNK_FL_IMMUTABLE | MEDIA_LNK_FL_ENABLED);
\t\t\tif (ret < 0)
\t\t\t\tcamss_link_err(camss, sensor->name, input->name, ret);
\t\t}
\t\tv4l2_device_register_subdev_nodes(&camss->v4l2_dev);
\t}

\treturn 0;"""
assert old_bound in s, "camss_subdev_notifier_bound anchor not found"
s = s.replace(old_bound, new_bound, 1)
old_link = """\t\tret = media_create_pad_link(sensor, i, input,
\t\t\t\t\t    MSM_CSIPHY_PAD_SINK,
\t\t\t\t\t    MEDIA_LNK_FL_IMMUTABLE | MEDIA_LNK_FL_ENABLED);"""
new_link = """\t\tif (media_entity_find_link(&sensor->pads[i], &input->pads[MSM_CSIPHY_PAD_SINK]))
\t\t\tcontinue;
\t\tret = media_create_pad_link(sensor, i, input,
\t\t\t\t\t    MSM_CSIPHY_PAD_SINK,
\t\t\t\t\t    MEDIA_LNK_FL_IMMUTABLE | MEDIA_LNK_FL_ENABLED);"""
assert old_link in s, "camss_subdev_notifier_complete link anchor not found"
s = s.replace(old_link, new_link, 1)
p.write_text(s)
print("Patched camss.c: link & register /dev/v4l-subdev* immediately on each bound sensor")
PY
python3 - "$CWORK/camss/camss-vfe.c" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
inc_anchor = '#include "camss.h"\n'
assert inc_anchor in s, "camss.h anchor not found in camss-vfe.c"
s = s.replace(
    inc_anchor,
    inc_anchor
    + "#include <linux/dma-mapping.h>\n"
    + "#include <linux/highmem.h>\n"
    + "#include <linux/math64.h>\n"
    + "#include <linux/scatterlist.h>\n"
    + "#include <media/videobuf2-dma-sg.h>\n"
    + "extern void a51_s5k3l6_af_feed(u32 sharpness, u32 luma);\n"
    + "static void a51_vfe_sample_af(struct vfe_device *vfe, struct vfe_line *line, struct camss_buffer *buf)\n"
    + "{\n"
    + "\tstruct sg_table *sgt;\n"
    + "\tstruct scatterlist *sg;\n"
    + "\tunsigned int psize, next_pos, step, pos = 0, i, pages = 0;\n"
    + "\tu64 sharp_sq = 0, luma_sum = 0;\n"
    + "\tu32 pairs = 0, avg_luma, norm_sharp;\n"
    + "\tif (line->video_out.active_fmt.fmt.pix_mp.pixelformat != V4L2_PIX_FMT_SGRBG10P)\n"
    + "\t\treturn;\n"
    + "\tsgt = vb2_dma_sg_plane_desc(&buf->vb.vb2_buf, 0);\n"
    + "\tif (!sgt || !sgt->sgl)\n"
    + "\t\treturn;\n"
    + "\tpsize = vb2_plane_size(&buf->vb.vb2_buf, 0);\n"
    + "\tnext_pos = psize / 3;\n"
    + "\tstep = max_t(unsigned int, PAGE_SIZE, (psize / 3) / 16);\n"
    + "\tfor_each_sg(sgt->sgl, sg, sgt->nents, i) {\n"
    + "\t\tif (pos + sg->length > next_pos) {\n"
    + "\t\t\tunsigned int len = min_t(unsigned int, PAGE_SIZE, sg->length);\n"
    + "\t\t\tconst u8 *v;\n"
    + "\t\t\tunsigned int k;\n"
    + "\t\t\tdma_sync_single_for_cpu(vfe->camss->dev, sg_dma_address(sg), len, DMA_FROM_DEVICE);\n"
    + "\t\t\tv = kmap_local_page(sg_page(sg));\n"
    + "\t\t\tfor (k = 0; k + 5 < len; k += 5) {\n"
    + "\t\t\t\tint d1 = abs((int)v[k + 2] - (int)v[k]);\n"
    + "\t\t\t\tint d2 = abs((int)v[k + 3] - (int)v[k + 1]);\n"
    + "\t\t\t\tif (d1 > 4)\n"
    + "\t\t\t\t\tsharp_sq += (u64)d1 * (u64)d1;\n"
    + "\t\t\t\tif (d2 > 4)\n"
    + "\t\t\t\t\tsharp_sq += (u64)d2 * (u64)d2;\n"
    + "\t\t\t\tluma_sum += (u32)v[k] + v[k + 1] + v[k + 2] + v[k + 3];\n"
    + "\t\t\t\tpairs += 2;\n"
    + "\t\t\t}\n"
    + "\t\t\tkunmap_local(v);\n"
    + "\t\t\tnext_pos += step;\n"
    + "\t\t\tif (++pages >= 16)\n"
    + "\t\t\t\tbreak;\n"
    + "\t\t}\n"
    + "\t\tpos += sg->length;\n"
    + "\t}\n"
    + "\tif (pairs) {\n"
    + "\t\tavg_luma = (u32)div64_u64(luma_sum, (u64)pairs * 2ULL);\n"
    + "\t\tif (avg_luma < 8)\n"
    + "\t\t\tavg_luma = 8;\n"
    + "\t\tnorm_sharp = (u32)div64_u64(sharp_sq * 100000ULL, (u64)pairs * (u64)avg_luma * (u64)avg_luma);\n"
    + "\t\ta51_s5k3l6_af_feed(norm_sharp, avg_luma);\n"
    + "\t}\n"
    + "}\n",
    1,
)
done_anchor = "\tif (ready_buf != VFE_DUMMY_BUF)\n\t\tvb2_buffer_done(&ready_buf->vb.vb2_buf, VB2_BUF_STATE_DONE);\n"
assert done_anchor in s, "vb2_buffer_done anchor not found in camss-vfe.c"
s = s.replace(
    done_anchor,
    "\tif (ready_buf != VFE_DUMMY_BUF) {\n"
    "\t\ta51_vfe_sample_af(vfe, line, ready_buf);\n"
    "\t\tvb2_buffer_done(&ready_buf->vb.vb2_buf, VB2_BUF_STATE_DONE);\n"
    "\t}\n",
    1,
)
p.write_text(s)
print("Patched camss-vfe.c: feed center-page RAW10 sharpness/luma to Book S GT9769T CDAF")
PY
make -C "$KDIR" ARCH=arm64 LLVM=1 KBUILD_EXTRA_SYMBOLS="$CWORK/core/Module.symvers" M="$CWORK/camss" -j"$(nproc)" modules

echo "== 3. Strip & stage built camera modules to $COUT =="
for ko in "$CWORK/core"/*.ko "$CWORK/camss"/*.ko; do
  [ -f "$ko" ] || continue
  llvm-strip --strip-unneeded "$ko"
  cp -v "$ko" "$COUT/"
done
ls -lh "$COUT"
