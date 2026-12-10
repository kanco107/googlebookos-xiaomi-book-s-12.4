# 项目级工作约束

本项目目标是为 Xiaomi Book S 12.4 适配 GooglebookOS，并在单块内部 NVMe
上实现保留 Windows 的双系统。

## 硬约束

1. Windows Boot Manager 必须保留，并默认优先启动 Windows。
2. Windows ESP 默认为只读；不得向其中安装 GRUB、内核或 Android 文件。
3. 不移动、重排、重新格式化或重新创建 Windows 分区。
4. 分区安装只使用安装前已经存在的连续未分配空间。
5. 如果必须缩小 Windows 系统卷，安装器必须停止并要求单独确认；不得自动缩小。
6. 未完成整盘镜像、BitLocker 恢复密钥、Windows ESP、分区表和 UEFI 启动项备份前，不得写盘。
7. GooglebookOS 的 Surface Pro X DTB、驱动和用户空间配置不得直接用于 Book S。
8. 固件、Android donor、签名密钥和个人诊断数据不得提交。

## 当前授权边界

本仓库当前只实现审计、规划、配置和只读检查。分区、格式化、写 EFI 启动项和
刷写固件的执行代码必须在镜像验证和实机日志评审后单独加入。

