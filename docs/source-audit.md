# 原 `book-s-android` 快照完整审计

审阅日期：2026-12-10

## 1. 完整性

交付物：

```text
book-s-android.zip
SHA-256 615166b8154e1f6b1a3bf7f157bbc81e7a9b7edffac43df779d1cbb8e6b66f6f

book-s-android.tar.gz
SHA-256 ca947ec5aefee7c268019cc6b2cbabd65f2e10765a7e08d06e43ae1c736eba44
```

本次校验 ZIP 与清单一致，并展开 ZIP 快照。快照包含 62 个文件。原项目
`scripts/validate-project.ps1` 的 39 个必需文件检查通过；三个 `ref-*`
参考目录按交付清单被排除，因此出现预期警告。

## 2. 总体结论

原项目最有价值的不是尚未实现的 crDroid 设备骨架，而是：

1. Book S 的硬件事实和安全边界。
2. `linux-a51`、`zcc-aur`、`iris-vaapi-sc8180` 的固定基线与差异分析。
3. 单盘 Windows alongside 的目标、停止条件和恢复要求。
4. 只读设备采集脚本与内核配置断言。

原项目不适合作为 GooglebookOS 的长期产品主线，原因：

- 目标是 crDroid 17 和独立 Android Boot Image v2 装载器。
- Android 设备树只是占位骨架。
- 自建 HAL、VINTF、A/B 和 OTA 工作量重复。
- GooglebookOS 已经提供 Android 17、UEFI GRUB、整盘镜像、OTA 和恢复模型。

新项目采用“GooglebookOS 产品 + Book S 板级适配”，保留原项目的安全和硬件
调研成果。

## 3. 逐文件审计

### 3.1 根目录文件（8）

| 文件 | 审阅结论 | 新项目处理 |
|---|---|---|
| `.gitattributes` | 统一 shell、DT、XML 和 PowerShell 行尾 | 继承并按新目录调整 |
| `.gitignore` | 排除参考仓库、构建、固件和诊断 | 继承并增加镜像、私有输入 |
| `AGENT_START_HERE.md` | 原接手顺序、安全红线和四类阻塞 | 重写为 GooglebookOS 接手流程 |
| `ANDROID_ROADMAP_AND_COMMUNITY_RESEARCH.md` | Book S 硬件、Surface/gaokun 参考和视频调研 | 保留社区结论，改由新迁移文档引用 |
| `DEVICE_STATUS_AND_ANDROID_REPORT.md` | 硬件确认、可行性、RTC 和 IRIS 分析 | 作为 Book S 板级事实来源 |
| `PROJECT_PLAN.md` | M0–M6、构建环境和风险 | 重建为 G0–G6 GooglebookOS 计划 |
| `README.md` | 原项目目标和 crDroid 路线 | 重写为 GooglebookOS 单盘双系统目标 |
| `STATUS.md` | 原 M1 状态和安全状态 | 重置为 G0 安全规划状态 |

### 3.2 Android 骨架（20）

| 文件 | 审阅结论 | 新项目处理 |
|---|---|---|
| `device/xiaomi/a51/AndroidBoard.mk` | 空骨架，等待预编译内核 | 由 GooglebookOS 构建/probe 方式替代 |
| `device/xiaomi/a51/AndroidProducts.mk` | `lineage_a51` lunch 目标 | 不直接迁移 |
| `device/xiaomi/a51/BoardConfig.mk` | crDroid 占位板级、`TARGET_NO_KERNEL` | 需改造为 GooglebookOS 配置，不复用 A/B 结论 |
| `device/xiaomi/a51/compatibility_matrix.xml` | 空设备兼容矩阵 | 以 GooglebookOS 实际 VINTF 为准 |
| `device/xiaomi/a51/device.mk` | 最小示例 HAL 和文件复制 | 只复用 a51 标识、fstab 目标和节点需求 |
| `device/xiaomi/a51/firmware/README.md` | 固件来源、哈希和再分发要求 | 继承为私有输入规则 |
| `device/xiaomi/a51/fstab.a51` | metadata/userdata/misc/boot/super 骨架 | 改为 GooglebookOS 5 分区布局 |
| `device/xiaomi/a51/init.a51.rc` | 最小 init 和 fstab | 由 GooglebookOS initramfs/overlay 注入替代 |
| `device/xiaomi/a51/init.a51.usb.rc` | ConfigFS ADB 骨架，UDC 未确认 | 作为 USB Device 调试验证清单 |
| `device/xiaomi/a51/lineage_a51.mk` | 产品、动态分区、Virtual A/B 占位 | 不迁移产品继承关系 |
| `device/xiaomi/a51/manifest.xml` | 仅兼容 level 占位 | 以 GooglebookOS manifest 和实际 HAL 为准 |
| `device/xiaomi/a51/permissions/tablet_core_hardware.xml` | 平板能力声明参考 | 可参考但需按实测裁剪 |
| `device/xiaomi/a51/prebuilt-kernel/README.md` | 产物和哈希要求 | 继承为内核发布规则 |
| `device/xiaomi/a51/README.md` | Book S Android 骨架边界 | 被新 profile 和迁移文档替代 |
| `device/xiaomi/a51/sepolicy/file_contexts` | DRM、块设备和 GPT 别名 | 复用节点清单思路，不直接复制策略 |
| `device/xiaomi/a51/sepolicy/genfs_contexts` | 空，等待实机 | 保留为待办 |
| `device/xiaomi/a51/sepolicy/property_contexts` | 空，等待服务 | 保留为待办 |
| `device/xiaomi/a51/sepolicy/service_contexts` | 空，等待服务 | 保留为待办 |
| `device/xiaomi/a51/ueventd.a51.rc` | DRM、FastRPC、V4L2 权限 | 可迁移权限需求 |
| `device/xiaomi/a51/vendorsetup.sh` | 已弃用 lunch 兼容脚本 | 不迁移 |

### 3.3 文档（13）

| 文件 | 审阅结论 | 新项目处理 |
|---|---|---|
| `docs/android-port-gap.md` | gaokun 到 Book S 的组件差异 | 可复用为硬件差异来源 |
| `docs/backlog.md` | Windows/Linux 采集、内核、USB、RTC、双系统待办 | 重排到新 backlog |
| `docs/boot-chain.md` | crDroid Boot Image v2 启动链 | 改为 GooglebookOS GRUB + EFI payload |
| `docs/bringup-log.md` | 原 M0/M2 静态骨架记录 | 作为历史，不当作实机完成 |
| `docs/build-environment.md` | AOSP 构建环境和外置盘边界 | 继续适用 |
| `docs/decisions/0001-project-baseline.md` | linux-a51/zcc-aur/gaokun 基线 | Linux 来源继续有效，Android 产品改为 GooglebookOS |
| `docs/decisions/0002-usb-device-mode.md` | DWC3 固定 Host，ADB 风险 | 继续作为 P0 验证项 |
| `docs/decisions/0003-windows-android-dual-boot.md` | 不缩小 Windows、独立 ESP、Windows 默认 | 升级为硬约束，但允许用户单独确认缩小 |
| `docs/hardware-matrix.md` | Linux/Android 能力与风险 | 迁移到新 gap 矩阵 |
| `docs/linux-kernel-validation-handoff.md` | 7.2/7.3、RTC、IRIS 验证流程 | 保留 Linux 板级验证方法 |
| `docs/reference-repositories.md` | 28 个左右社区仓库和固定提交 | 整理为独立 `REFERENCE_PROJECTS.md` |
| `docs/source-sync.md` | crDroid 17 同步 | 不再作为主线 |
| `docs/target-inventory.md` | TIMI TM2133、SC8180X、Windows 能力 | 作为设备识别基线 |

### 3.4 内核与 Android manifest（11）

| 文件 | 审阅结论 | 新项目处理 |
|---|---|---|
| `kernel/config/android-sc8180x.fragment` | Binder、BPF、F2FS、QRTR、DRM、USB 等断言 | 作为 GooglebookOS 6.18 配置对齐输入 |
| `kernel/experiments/README.md` | 单变量实验规则 | 继承 |
| `kernel/experiments/rtc/0001-use-uefi-rtc-info.patch` | UEFI RTCInfo 方案 | 保留候选，重新适配目标 DTS |
| `kernel/experiments/rtc/0002-allow-direct-rtc-set.patch` | 直接写 PMIC RTC 方案 | 保留为次选，需 Windows 时间回归 |
| `kernel/experiments/rtc/README.md` | 两方案风险和验收 | 继承 |
| `kernel/experiments/usb/a51-usb-prim-peripheral.dtso` | `usb_prim` Peripheral 测试 | 保留为 USB 调试实验 |
| `kernel/experiments/usb/a51-usb-sec-peripheral.dtso` | `usb_sec` Peripheral 测试 | 保留为 USB 调试实验 |
| `kernel/experiments/usb/README.md` | UDC、充电和 Host 回退要求 | 继承 |
| `kernel/patches/README.md` | 补丁分类、来源和顺序规则 | 继承 |
| `kernel/source.lock` | linux-a51 与 zcc-aur 固定提交 | 保留为板级来源锁 |
| `manifests/local_manifest_a51.xml` | crDroid 17 附加项目 | 不迁移主 manifest |

### 3.5 脚本（10）

| 文件 | 审阅结论 | 新项目处理 |
|---|---|---|
| `scripts/android/bootstrap-tree.sh` | 复制 crDroid 设备树 | 不迁移 |
| `scripts/handoff/export-project.ps1` | Git 工作树归档 | 新项目重新实现 |
| `scripts/kernel/build-android-kernel.sh` | 构建 Image/DTB 和哈希 | 复用思路，适配 GooglebookOS 6.18 |
| `scripts/kernel/check-config.sh` | 合并 fragment 并断言必需配置 | 复用思路 |
| `scripts/kernel/fetch-source.sh` | 固定提交拉取 | 复用思路，新增 GooglebookOS 锁 |
| `scripts/target/check-rtc.sh` | 只读 RTC 诊断 | 复用 |
| `scripts/target/check-usb-device.sh` | 只读 UDC/Type-C/Role 诊断 | 复用 |
| `scripts/target/collect-linux-info.sh` | Linux 硬件和分区采集 | 复用并扩展 GooglebookOS 信息 |
| `scripts/validate-project.ps1` | 文件、XML、fstab 和路径校验 | 新风项目重新实现 |
| `scripts/windows/collect-target-info.ps1` | 管理员只读 Windows 信息采集 | 复用并增加 BitLocker、Fast Startup、恢复能力 |

## 4. 必须纠正的原结论

1. `crdroidandroid/android` 分支名不能证明真实 Android API；必须按同步后的
   release config 与 VINTF 实际值定义。
2. Android 17 不应继续使用未经验证的 `PRODUCT_SHIPPING_API_LEVEL := 36` 占位。
3. `lineage_a51` 静态骨架不是可构建产品，不能作为迁移完成标准。
4. Linux VA-API 可用不等于 Android Codec2 或 MediaCodec 已完成。
5. USB Host 可用不等于 `/sys/class/udc` 和 ADB Device 模式可用。
6. 双系统不能只靠“Android 可启动”证明安全，必须通过 GPT、Windows ESP、
   BitLocker 和 UEFI 回退演练。

