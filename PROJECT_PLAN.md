# 项目计划

## 目标

在 Xiaomi Book S 12.4 上以 GooglebookOS 为基础构建 Android 17 系统，并在
同一块内部 NVMe 上保留 Windows，Windows 作为默认系统且 Windows ESP 不写
Android 文件。

## 里程碑

### G0：基线与安全

验收：

- 原项目 62 文件完整审阅。
- GooglebookOS、linux-a51、zcc-aur 来源固定。
- 目标 profile、社区项目清单和单盘设计建立。
- 只读设备清单和规划工具可运行。

### G1：Book S 内核板级移植

验收：

- GooglebookOS 6.18.60 可加载 Book S DTB。
- 屏幕、触控、NVMe、USB、Wi-Fi、音频、电池和传感器至少可获得启动日志。
- 保存 DMI、ACPI、DT、DRM、USB Role、RTC 和 NVMe 日志。

### G2：外置 GooglebookOS

验收：

- 从 USB 盘进入 GRUB。
- Android first-stage 和 second-stage init 可运行。
- 至少有一种 ADB/串口/SSH 调试入口。

### G3：最小可用 Android

验收：

- SurfaceFlinger/HWC、触控和键盘可用。
- Wi-Fi 和基础电源可用。
- 能从救援入口恢复。

### G4：GooglebookOS 产品化

验收：

- 整盘镜像、清单、哈希和 `userdata` 扩容可用。
- OTA 保留数据可用。
- 从外置盘重复验证。

### G5：单盘安装器

验收：

- 目标盘 GPT、Windows、BitLocker 和 ESP 只读审计。
- 只使用现有连续未分配空间。
- 直接 EFI 项指向 A51ESP。
- Windows ESP 哈希前后一致。
- 安装、卸载和恢复 dry-run 通过。

### G6：实机双系统

验收：

- Windows 原有分区起点、大小和 GUID 不变。
- Windows ESP 哈希不变。
- Windows Boot Manager 默认第一。
- Windows 和 GooglebookOS 可连续启动。
- Android 故障不影响 Windows。
- 卸载后 Windows 正常。

## 技术路线

1. GooglebookOS Android 17 作为产品层。
2. GooglebookOS 6.18.60 作为首轮内核 ABI。
3. 从 linux-a51 移植 Book S DTS 和板级驱动。
4. 以 a51 profile 参数化 DTB、payload、SMBIOS 和分区名。
5. 先外置盘，后内部盘。
6. 安装器先只读规划，最后单独开放写入。

## 风险

| 风险 | 处理 |
|---|---|
| Surface 与 Book S 硬件差异 | 保持独立 DTB、HAL overlay 和 profile |
| 6.18 与 Book S 7.3 补丁差异 | 先移植板级最小集，不做整树替换 |
| USB ADB 不可用 | 屏幕/串口/网络调试并行准备 |
| 私有固件不可分发 | 用户本机只读提取并记录哈希 |
| 写盘损坏 Windows | GPT/ESP/BitLocker 备份和独立救援盘 |
| 安装器误写 Windows ESP | 禁止 shim 模式，直接 EFI 项 |
| Android 启动失败 | Windows 默认、独立 rescue、可卸载 |

## 当前进度（2026-12-10）

- G0：完成。
- G1（Book S 内核板级移植）：构建链闭环，实机已完成"U 盘 → GRUB → 内核 →
  initramfs 控制台 + USB/SDHCI/PCIe 初始化 + 证据落盘"；DSI 面板 PLL 修复已
  进入 v5 镜像，待实机确认显示；GPU 缺厂商固件（zap/SQE/GMU）。
- G2 及以后（外置 Android、最小可用、镜像、单盘双系统）：未开始。

详细的产物哈希、根因分析、实机记录与下一步任务清单见
[STATUS.md](STATUS.md) 与 [docs/a51-kernel-bringup.md](docs/a51-kernel-bringup.md)。

