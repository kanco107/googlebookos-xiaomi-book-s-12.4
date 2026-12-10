# 单盘 Windows + GooglebookOS 安全设计

## 1. 目标

一块内部 NVMe 同时保留：

- 原 Windows 启动分区。
- 原 Windows 系统卷。
- 原 Windows Recovery/WinRE 和厂商分区。
- 原 Windows ESP。
- 新增 GooglebookOS。

“不破坏现有 Windows 文件”按以下可验证条件定义：

1. Windows 分区起点、大小和 Partition GUID 不变。
2. Windows ESP 内容哈希不变。
3. Windows Boot Manager 存在且优先。
4. BitLocker 恢复密钥已导出。
5. 修改前有 GPT 和关键卷备份。
6. Android 失败不会阻止进入 Windows。

## 2. 首选分区方案

优先选择磁盘尾部或现有连续未分配空间：

```text
[ Windows ESP ][ MSR ][ Windows C: ][ Recovery ][ existing free gap ]
                                                     ├─ A51ESP   1 GiB
                                                     ├─ super    镜像固定大小
                                                     ├─ metadata 64 MiB
                                                     ├─ misc     4 MiB
                                                     └─ userdata 剩余空间
```

规则：

- 不移动任何 Windows 分区。
- 不删除现有 Recovery 分区。
- 不把 Android 分区插入 Windows C: 与 Recovery 之间，除非用户明确接受且恢复流程已演练。
- `userdata` 必须是物理位置最后的分区，便于首次启动扩展。

建议总空间：

- 最低 32 GiB。
- 推荐 48–64 GiB。
- 空间不足时停止，不静默缩小 C:。

## 3. 缩小 C: 的例外

某些设备没有可用未分配空间。此时 Windows 原生 `Resize-Partition` 可以安全
缩小 NTFS 文件系统，但这不是无风险操作。

必须满足：

1. 用户单独确认缩小值。
2. BitLocker 恢复密钥已导出。
3. 文件系统健康，无待处理 dirty bit。
4. `Get-PartitionSupportedSize` 显示目标大小可行。
5. 修改前记录 C: 的 Offset、Size、GUID 和 BitLocker 状态。
6. 缩小后不移动 C: 的起点。
7. 安装失败时允许把释放空间重新扩回 C:。

本项目当前只提供规划，不提供自动缩小执行。

## 4. Windows ESP 策略

默认：

```text
Windows ESP = read-only
```

Windows ESP 只用于枚举其 FAT UUID 和确认 `bootmgfw.efi` 存在。GooglebookOS
GRUB、内核、initramfs 和配置全部写入 `A51ESP`。

禁止：

- 覆盖 `EFI/Microsoft/Boot/bootmgfw.efi`。
- 写入 `EFI/GooglebookOS` GRUB shim。
- 修改 ESP 文件系统。
- 把 Android BOOTAA64.EFI 放到 Windows ESP。

## 5. UEFI 启动项

新增一个直接指向 `A51ESP` 的 UEFI 项：

```text
Description: GooglebookOS on Xiaomi Book S
Device:      A51ESP
Path:        \EFI\BOOT\BOOTAA64.EFI
```

Windows Boot Manager：

- 不删除。
- 不重命名。
- 不覆盖。
- 保持 UEFI 显示顺序第一。

GooglebookOS 内部 GRUB 菜单提供：

1. GooglebookOS a51
2. Windows
3. GooglebookOS rescue
4. Reboot
5. Power off

## 6. 修改前备份

必须保存到外置介质：

- 完整系统镜像或至少 Windows 系统卷备份。
- BitLocker recovery key。
- Windows ESP 文件清单、文件内容哈希和 FAT UUID。
- 完整 GPT：主 GPT 头、分区项、备份 GPT。
- `Get-Disk`、`Get-Partition`、`Get-Volume`。
- `bcdedit /enum firmware`。
- Secure Boot 状态。
- `reagentc /info` 和恢复分区位置。
- 当前 UEFI 启动顺序。

## 7. 写入状态机

未来执行器必须按以下状态推进：

```text
COLLECT
  -> BACKUP_VERIFIED
  -> IMAGE_VERIFIED
  -> PLAN_REVIEWED
  -> WINDOWS_QUIESCED
  -> PARTITIONS_COMMITTED
  -> PAYLOAD_WRITTEN
  -> EFI_REGISTERED
  -> WINDOWS_BOOT_TESTED
  -> ANDROID_BOOT_TESTED
  -> RECOVERY_TESTED
```

每个状态都应有独立日志。任一步失败必须停止，不能“继续尝试修复”扩大写入。

## 8. 停止条件

出现以下任一情况立即停止：

- 目标盘不是 GPT。
- 逻辑扇区不是 512 字节。
- Windows 系统卷与目标盘不匹配。
- 没有 BitLocker 恢复密钥。
- Windows ESP 无法只读枚举。
- 现有 GPT 备份失败。
- 现有未分配空间不足且用户未批准缩小。
- 镜像 GPT/CRC/分区名/哈希校验失败。
- 目标分区范围与任何 Windows 分区重叠。
- Windows Boot Manager 在写入前已不健康。
- 没有可启动 Windows 的独立救援介质。

## 9. 卸载

卸载只允许：

1. 删除 `A51ESP`、`super`、`metadata`、`misc` 和 `userdata`。
2. 删除本项目新增的 UEFI NVRAM 项。
3. 保持 Windows Boot Manager 和 Windows ESP 不变。
4. 不自动扩展 C:；是否扩回由用户在磁盘管理中确认。

卸载后必须验证 Windows 启动，再决定是否回收未分配空间。

