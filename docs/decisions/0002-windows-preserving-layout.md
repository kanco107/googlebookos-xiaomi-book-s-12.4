# ADR 0002：Windows 保留型单盘布局

日期：2026-12-10

状态：接受

## 决策

单盘安装优先使用现有连续未分配空间。Windows 分区不移动，Windows ESP
保持只读，Windows Boot Manager 保持 UEFI 默认第一。

## 缩小例外

如果设备没有足够的未分配空间，可以规划 Windows 原生卷缩小，但必须由用户
单独确认，不允许安装器自动执行。

## 原因

- 仅追加分区对 Windows 文件系统影响最小。
- 不移动 Windows 分区可避免 GPT 范围、Recovery 和 BitLocker 联动风险。
- Windows ESP 是 Windows 更新的重要启动资产。
- Windows 默认启动能在 Android 失败时保底。

## 后果

- 需要先在 Windows 端做只读可行性规划。
- 没有空间时必须停止。
- Android ESP 必须是独立分区。
- 安装器不能复用 GooglebookOS 默认的 Windows ESP shim 路径。

