# 社区项目筛选结论

## 第一层：直接主依赖

1. `lhf1a/googlebookos_surface_pro_x`
   - 新项目唯一 Android 产品基线。
   - 复用用户态、GRUB/EFI、整盘镜像、OTA 和恢复。
   - 不直接复用 Surface DTB 和硬件 HAL。

2. `CerteKim/linux-a51`
   - Xiaomi Book S 的硬件事实来源。
   - 提供 SC8180X Book S DTS 和 Linux 7.3 板级支持。
   - 首轮需要移植到 GooglebookOS 6.18 ABI。

3. `CerteKim/zcc-aur`
   - 固件、补丁、ALSA、触控、传感器和 IRIS 输入清单。
   - 不直接安装到 Android。

4. `CerteKim/iris-vaapi-sc8180`
   - 视频解码第一候选。
   - 只复用 V4L2 M2M 和固件接口，不复用 Linux VA-API 用户态。

## 第二层：解决具体缺口

- `surface-pro-x-sq2-linux`：SC8180X A680、DPU、Venus、QRTR 和休眠补丁。
- `gaokun-android`：主线 Linux Android 的 HAL、Vendor、SELinux 和构建结构。
- `linux-mibooks12.4`：Book S 内核差异交叉检查。
- `spx-linux`：SQ1 上游补丁、固件提取和 Waydroid 过渡验证。
- `linux-surface/surface-pro-x`：长期状态、GRUB 和恢复经验。
- `linux-msm`：主线能力、PD mapper、rmtfs 和 QRTR 服务。
- `LineageOS/android_external_v4l2_codec2`：V4L2 Codec2。

## 第三层：专项或备用

- `ra9530-mainline`：磁吸笔充电。
- `qebspil-stdpas`：UEFI 阶段启动 DSP。
- `CFM880/nabu-iris`、`CFM880/iris-vaapi`：Iris/Venus 通用实现。
- `linux-surface/grub-image-aarch64`：ARM64 GRUB 救援。
- WOA/Xiaomi Windows 驱动仓库：仅用于提取用户自有固件。

## 不应作为主线的项目

- 直接把 Surface Pro X 整盘镜像刷入 Book S。
- 直接使用 `sc8280xp` 或 `gaokun3` DTS。
- 依赖 Hyper-V Android VM 的 Snapdragon X 双系统方案。
- 停在旧平台或仓库近乎空白的个人实验分支。

## 选择原则

一个仓库只有同时满足以下条件才进入主线：

1. 目标硬件或 SoC 与 SC8180X 有明确可比性。
2. 能被固定到提交。
3. 能拆分为通用 SoC、Book S 板级和设备专属三层。
4. 许可证允许集成。
5. 有可复现构建或可验证的镜像/探针。

