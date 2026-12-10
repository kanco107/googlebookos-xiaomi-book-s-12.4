# 接手说明

## 1. 项目来源

本项目由 `book-s-android-20261210-001145.zip` 的完整快照重新立项。

原始交付物校验：

```text
ZIP SHA-256:
615166b8154e1f6b1a3bf7f157bbc81e7a9b7edffac43df779d1cbb8e6b66f6f
```

原项目 39 个必需结构文件校验通过。完整的 62 文件审阅结果见
[docs/source-audit.md](docs/source-audit.md)。

## 2. 目标变化

原目标：

```text
crDroid 17 + 自建设备树 + 独立 Android Boot Image v2 装载器
```

新目标：

```text
GooglebookOS Android 17 产品
+ GooglebookOS GRUB/EFI 和整盘镜像
+ Book S a51 设备配置与 6.18 内核板级移植
+ 单盘保留 Windows 的直接 EFI 双系统
```

## 3. 决策顺序

1. 先固定 GooglebookOS 产品 ABI。
2. 在 GooglebookOS 6.18 内核树上移植 Book S DTS、时钟、电源、DSI、
   WCD9340/SLIMbus、Adreno 680 和 USB 差异。
3. 用 Book S 专属 profile 取代 Surface 的 SMBIOS、DTB、panel 和 HAL 路由。
4. 从外置盘验证 Android 启动、显示、触控、ADB 和恢复入口。
5. 最后才允许规划内部 NVMe 写入。

## 4. 禁止事项

- 不刷 Surface Pro X 镜像。
- 不把 `sc8280xp`、Huawei `gaokun3` 或 Surface Pro X 的 DTS 当作 Book S DTS。
- 不在未备份 BitLocker 恢复密钥、Windows ESP、GPT 和 UEFI 项时写盘。
- 不自动缩小 Windows 卷。
- 不向 Windows ESP 写 GRUB。
- 不修改或删除 Windows Boot Manager。
- 不执行 GooglebookOS 同盘脚本中的默认“安装到 Windows ESP”分支。
- 不在 Android 通过外置盘启动验证前写内部 NVMe。
- 不把厂商固件（GPU zap/SQE/GMU、ADSP/SLPI、venus 等）提交进公开仓库；
  它们只在用户本机提取并放到 U 盘 `/A51/firmware/` 做验证。

## 5. 当前进度与下一批工作

**当前阶段：G1 实机 bring-up 进行中。**

已完成并**实机验证**：

- 从 U 盘启动到 GRUB → 内核 → initramfs 控制台（simpledrm/EFI framebuffer）；
- USB 主机（xHCI、U 盘 `sda1`、USB 键盘）、SDHCI、PCIe/NVMe 初始化正常；
- 分阶段证据自动落盘（`a51-evidence-00-boot` / `01-after-panel` / `02-after-msm`）；
- 构建链闭环：内核 `6.18.60-a51-android1+`、1409 个模块、两个 DTB
  （正常 + GPU 关闭）、GRUB arm64-efi、17 模块 initramfs、1 GiB `A51ESP` 镜像。

已定位并修复、**待实机验证**：

- v4 实测显示卡在 `DSI PLL(0) lock failed, status=0x00000000`；根因是 6.18 的
  `dsi_phy_7nm.c` 上电 PLL 时没有清 `DIGTOP_PWRDN_B`。v5 镜像已带修复。

已知未解决：

- GPU（Adreno 680）缺 `a640_zap.mdt` / `a680_sqe.fw` / `a680_gmu.bin`；
- 剩余板级补丁：`qcom,sc8180x-slpi-pas`、`videocc-sc8180x`、
  `xiaomi,book-12.4` ubwc、Book S sndcard；
- USB Device/UDC/ADB、触控、音频、Wi-Fi/蓝牙、传感器；
- Android 用户态与整盘镜像（需独立大构建机）。

下一批工作按顺序（详细命令见 [docs/a51-kernel-bringup.md](docs/a51-kernel-bringup.md)
的 §8）：

1. **验证 v5 显示**：写 `artifacts/images/a51-usb.img`（Rufus DD 模式）→ Book S
   启动 → 菜单 1（msm + 面板）→ 再菜单 2（GPU 关闭）；每次取回 U 盘上的
   `a51-evidence-*` 与 `dmesg-after-msm.txt`。
2. **判读**：确认不再有 `DSI PLL lock failed`；确认 msm 是否走到 GPU 阶段、
   是否报 `Direct firmware load for qcom/a640_zap.mdt failed` 等。
3. **GPU 固件**：从 Book S 本机 Windows 驱动包提取上述三个文件，放
   U 盘 `/A51/firmware/qcom/` 后重启菜单 1，无需重编镜像。
4. 逐个小补丁移植剩余板级支持，每个补丁一次实机验证。
5. 外置启动完整验收（显示、触控、ADB、音频、电源）后，才规划 Android 整盘
   镜像与内部 NVMe 安装；安装前仍需 ESP/BitLocker/GPT/启动项备份与救援盘验证。

## 6. 关键文件

| 路径 | 用途 |
|---|---|
| `STATUS.md` | 当前阶段、产物哈希、实机记录、阻塞项（先读） |
| `docs/a51-kernel-bringup.md` | 本轮构建/移植全流程、根因分析、测试与下一步清单 |
| `profiles/xiaomi-book-s-a51.json` | Book S 适配参数、构建与启动策略 |
| `scripts/linux/*.sh` | a51 构建流水线（依赖 → 源码 → 面板/DSI 移植 → 内核 → GRUB → initramfs → 镜像） |
| `scripts/linux/initramfs/` | initramfs 的 `/init`、`rcS`、`inittab`（证据分阶段、固件 drop-in） |
| `scripts/windows/Verify-A51Usb.ps1` | 只读校验 U 盘镜像布局（GPT/`A51ESP`/文件大小） |
| `scripts/windows/Plan-SingleDiskDualBoot.ps1` | 只读单盘双系统可行性规划 |
| `scripts/verify_image.py` | `.img` / `.img.gz` GPT 校验 |
| `artifacts/images/` | 最新 U 盘镜像、ESP 树、MANIFEST（git 忽略） |
| `artifacts/host-inventory/` | 实机证据与分析（git 忽略） |
| `docs/googlebookos-adaptation.md` | GooglebookOS 组件复用/重写矩阵 |
| `docs/single-disk-dualboot.md` | 单盘分区、UEFI 和回退设计 |
| `REFERENCE_PROJECTS.md` | 单独维护的社区项目地址 |

