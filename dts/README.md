# Xiaomi Book S 12.4 (`a51`) 最终生效设备树参考（Linux 6.18.60）

本目录保存由构建脚本自动生成、最终编入本机 `.dtb` 的生效设备树源码（GPL-2.0-only），方便开发者直接在线查阅硬件节点或协助适配 TF 卡（`&sdhc_2`）、触控笔（`renesas,ra9530`）等外设：

- `sc8180x-xiaomi-book-12.4.dts`：基于 `CerteKim/linux-a51` 并已应用全部 GooglebookOS 补丁的基础设备树（含背光平滑曲线、Venus 节点、双摄 `GC5035`/`S5K3L6` + `GT9769T`、WCD9340 音频、Himax 触控、Type-C DP 等）。
- `sc8180x-xiaomi-book-12.4-el2.dts`：默认 **ARM64 EL2 / KVM** 模式设备树（`#include "sc8180x-xiaomi-book-12.4.dts"`，含内部 NVMe `&pcie2` 4-cell `iommu-map`、`venus-sq2` 与 `qebspil` 预加载内存区）。

> 注：构建脚本在编译内核时仍以 `scripts/linux/Build-A51Kernel.sh` 与 `scripts/linux/Build-A51VenusAndEl2.sh` 的自动化补丁为准；此目录文件为对应最终产出快照。
