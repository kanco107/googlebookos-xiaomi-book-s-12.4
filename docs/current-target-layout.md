# 当前目标机磁盘结论

采集日期：2026-12-10

## 采集条件

使用 Windows 管理员权限运行只读设备盘点及单盘规划：

```text
Collect-DeviceInventory.ps1 -BackupGpt
Plan-SingleDiskDualBoot.ps1 -Json
```

结果：

```text
管理员权限：True
采集错误：0
设备：Xiaomi Book 12.4
主板：TM2133
Secure Boot：Disabled
```

## 磁盘

| 项目 | 值 |
|---|---|
| 磁盘号 | `0` |
| 型号 | `SAMSUNG MZVLQ256HBJD-00B00` |
| 总线 | NVMe |
| 分区表 | GPT |
| 逻辑扇区 | 512 字节 |
| 总容量 | 256060514304 字节 / 238.47 GiB |
| Windows 启动盘 | 是 |

## 当前 GPT

| 序号 | 角色 | 起始偏移 | 大小 |
|---:|---|---:|---:|
| 1 | Windows ESP | 1048576 | 272629760 字节 / 260 MiB |
| 2 | Microsoft Reserved | 273678336 | 134217728 字节 / 128 MiB |
| 3 | Windows `C:` | 407896064 | 254578524160 字节 / 237.09 GiB |
| 4 | Windows Recovery | 254986420224 | 1073741824 字节 / 1 GiB |

当前没有可作为 Android 安装目标的连续未分配区。

## Windows 可用空间

| 项目 | 值 |
|---|---|
| BitLocker | FullyDecrypted / Protection Off |
| 原生可缩容上限 | 96914808832 字节 / 90.26 GiB |
| 缩容后 C: 最小支持大小 | 157663715328 字节 / 146.83 GiB |

结论：

```text
recommendation = requires-explicit-windows-shrink
```

要保留至少 32 GiB 给 GooglebookOS，必须单独批准 Windows 缩容。缩容前仍需：

1. 生成完整 Windows 可恢复备份。
2. 验证外置 Windows 救援启动介质。
3. 再次校验分区文件系统和 dirty bit。
4. 明确指定缩容量。
5. 验证 GooglebookOS 镜像已在 USB 盘启动。

## 已备份

管理员盘点已保存 GPT 主、备扇区副本和 SHA-256：

```text
gpt-primary-sector0-33.bin
gpt-backup-last34.bin
```

报告位于本机 `artifacts/host-inventory/`，该目录被 Git 忽略，避免公开设备标识。

## 未执行

- 未缩小 Windows。
- 未创建 Android 分区。
- 未格式化卷。
- 未写入 Windows ESP。
- 未修改 UEFI 启动项。
- 未修改 Secure Boot。

