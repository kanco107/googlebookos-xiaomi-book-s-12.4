# ADR 0001：GooglebookOS 产品基线

日期：2026-12-10

状态：接受

## 决策

Android 产品层以 GooglebookOS 固定提交
`f1f7a0c1ef6dc2737b447563132b741647c7f98b` 为基线。

首轮保持 GooglebookOS 的 Linux 6.18.60 内核 ABI，Book S 板级支持从
`linux-a51` 移植。

## 原因

- 避免重新维护 crDroid 设备树、Android Boot Image v2 装载器和 OTA。
- GooglebookOS 已有 Android 17 桌面、UEFI、HAL、恢复和镜像管线。
- 树外模块与 HAL 已按 6.18 ABI 构建，整树替换内核会扩大故障面。

## 后果

- 需要维护 Book S 到 GooglebookOS 的内核补丁队列。
- Surface 专属组件必须全部参数化或删除。
- `linux-a51` 7.3 不作为第一轮产品内核。

