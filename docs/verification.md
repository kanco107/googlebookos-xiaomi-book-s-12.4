# 验证记录

日期：2026-12-10

## 原交付物

两个归档均与 `HANDOFF-MANIFEST.json` 一致：

```text
book-s-android.zip
615166b8154e1f6b1a3bf7f157bbc81e7a9b7edffac43df779d1cbb8e6b66f6f

book-s-android.tar.gz
ca947ec5aefee7c268019cc6b2cbabd65f2e10765a7e08d06e43ae1c736eba44
```

原项目结构校验：

```text
Project structure validation passed.
Required files: 39
Validated XML files: 4
```

三个 `ref-*` 目录缺失是交接包清单规定的预期排除项。

## 新项目

```text
Project validation passed.
Required files: 23
JSON files: 3
Audited original files: 62
Read-only Windows scripts: 2
```

## GPT 校验器

使用 Python 标准库测试：

```text
3 tests passed
- raw GPT image
- gzip-compressed GPT image
- corrupt partition-entry CRC rejection
- a51 profile partition requirements
```

## 当前 Windows 主机只读盘点

可读取：

```text
SystemProductName: Xiaomi Book 12.4
BaseBoardProduct:  TM2133
Administrator:     false
```

权限受限：

```text
Get-Disk
Get-Partition
Get-Volume
BitLocker
Secure Boot
bcdedit firmware
```

规划器输出：

```text
recommendation: blocked
destructive_operations: []
```

未执行任何分区、卷、EFI、BCD 或 Secure Boot 修改。

