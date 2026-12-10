# 待办

## A51-001：Windows 只读盘点

运行 `Collect-DeviceInventory.ps1`，取得 GPT、BitLocker、ESP、UEFI 和恢复信息。

## A51-002：Book S Linux 实机日志

采集 DMI、ACPI、DT、DRM、触控、音频、Wi-Fi、蓝牙、USB Role、RTC、NVMe
和 `/sys/class/udc`。

## A51-003：GooglebookOS 来源固定

记录 GooglebookOS 主仓、mica 依赖、6.18 内核源码和所有私有输入哈希。

## A51-004：Book S 6.18 DTS 移植

以 Book S DTS 为硬件定义，逐项移植到 GooglebookOS 6.18 内核树。

## A51-005：a51 payload

生成 `A51Nat/start.efi`、`A51Res/start.efi`、内核、DTB 和 initramfs，并替换
所有 `SQ2` 路径和 `sq2.*` 参数。

## A51-006：显示和输入

验证 DSI、DPU、Mesa Turnip、QTI HWC、i2c-hid 和键盘。

## A51-007：USB Device/ADB

验证 DWC3 Peripheral、UDC、ConfigFS、adbd、充电和休眠。

## A51-008：音频和无线

验证 WCD9340/SLIMbus、SoundWire、扬声器、麦克风、Wi-Fi 和蓝牙。

## A51-009：镜像生成

生成 Book S profile 的 5 分区 `.img`、`.img.gz`、manifest 和 SHA-256。

## A51-010：外置盘启动

使用独立 USB 盘完成启动、显示、ADB、救援和重启回归。

## A51-011：单盘 dry-run

由 `Plan-SingleDiskDualBoot.ps1` 验证现有空间、Windows ESP 只读性和计划范围。

## A51-012：备份与恢复演练

验证 Windows ESP、GPT、BCD、BitLocker 恢复密钥和救援介质。

## A51-013：内部双系统

只在 A51-010 至 A51-012 全部通过后开放写入。

