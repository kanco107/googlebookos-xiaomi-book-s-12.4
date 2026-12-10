# GooglebookOS 到 Xiaomi Book S 的适配设计

## 1. 为什么选 GooglebookOS

GooglebookOS 当前固定在：

```text
https://github.com/lhf1a/googlebookos_surface_pro_x
f1f7a0c1ef6dc2737b447563132b741647c7f98b
```

它已经提供原项目尚未完成的产品级基础：

- Android 17 mica 用户态。
- Linux 6.18.60 内核和匹配模块/initramfs。
- UEFI 自定义 GRUB 和 EFI payload。
- 5 分区整盘镜像和首次启动 userdata 扩容。
- QTI Display/HWC/Gralloc、Mesa Turnip、OMX/Codec2。
- OTA、ADB 升级、救援入口和同盘双启动工具。
- 固定哈希构建、隐私清理和镜像清单。

这些都是 Book S 可复用的产品能力。Surface Pro X 的板级实现则必须隔离。

## 2. 基线策略

第一阶段：

```text
GooglebookOS Android 17
+ GooglebookOS Linux 6.18.60 内核 ABI
+ Book S linux-a51 DTS/驱动差异
+ a51 设备路由与 HAL overlay
```

不在第一阶段直接把产品内核换成 `linux-a51` 7.3。原因：

- GooglebookOS 的 Android 模块、HAL、Vulkan、Venus 和休眠补丁按 6.18 ABI 构建。
- 直接替换内核会让所有树外模块和私有库失去 ABI 保证。
- 先把 Book S 板级支持移植到 6.18，才能把“板级问题”和“内核升级问题”分开。

`linux-a51` 继续作为 Book S 硬件事实和补丁来源，而不是直接以整棵 7.3 树替换
GooglebookOS 产品内核。

## 3. 组件复用矩阵

| GooglebookOS 组件 | Book S 处理 | 原因 |
|---|---|---|
| Android 17 system/vendor/super | 复用产品框架，替换 Book S HAL 和固件 | Android 产品层与 SoC 家族兼容 |
| GRUB/EFI 启动框架 | 复用，参数化设备 ID 和 payload | 启动方式与 Surface 板级解耦 |
| `SQ2Nat` / `SQ2Res` 载荷路径 | 改为 `A51Nat` / `A51Res` | 去除 Surface 专属命名 |
| SMBIOS SQ1/SQ2 路由 | 新增 TIMI `TM2133` / Xiaomi Book 12.4 路由 | 目标机不是 Surface |
| `sc8180x-surface-pro-x.dtb` | 替换为 Book S DTB | 面板、触控、音频和 EC 不同 |
| Mesa Turnip | 复用，验证 Adreno 680 OPP/GPU 补丁 | A680 与 A685 不同 |
| QTI Display/HWC | 复用架构，重写 Book S DSI 拓扑 | Surface 使用 eDP/IPTS |
| QTI Gralloc/Mapper | 复用 SC8180X 公共路径 | SoC 级兼容 |
| Venus/OMX/Codec2 | 复用接口，重新验证 Book S IRIS1 固件 | 固件和 SMMU/电源域不同 |
| 音频 HAL/策略 | 重写为 WCD9340 + SLIMbus/SoundWire | Surface 音频拓扑不同 |
| 触控 | 改为 i2c-hid，移除 IPTSd | Book S 不使用 Surface IPTS |
| 传感器 | 复用 SLPI/QRTR 模型，替换注册表 | 硬件型号和 registry 不同 |
| Wi-Fi/蓝牙 | 复用 AIDL 结构，替换固件和 MAC 策略 | 无线模组不同 |
| Surface EC/Aggregator | 不迁移 | Book S 没有同名 EC |
| Surface 摄像头/IR/LTE | 首批禁用 | 与目标设备无关 |
| OTA/镜像工具 | 复用，改为 5 分区和 a51 profile | 产品机制可保留 |
| Windows 同盘安装器 | 重写安全门和 ESP 策略 | 原脚本会缩小 C:、可写 Windows ESP |

## 4. Book S 必须重写的部分

### 4.1 启动

目标启动链：

```text
UEFI
  -> A51ESP /EFI/BOOT/BOOTAA64.EFI
  -> GRUB
  -> chainloader /EFI/A51Nat/start.efi
  -> GooglebookOS 6.18 Image
  -> sc8180x-xiaomi-book-12.4.dtb
  -> a51 initramfs
  -> Android first-stage init
```

GRUB 参数必须使用通用或 a51 名称：

```text
gbos.device=a51
gbos.storage=nvme
gbos.payload=a51
gbos.rescue=0
```

在板级代码稳定前可以保留兼容别名，但最终交付不得要求 `sq2.*`。

### 4.2 图形

- DSI 面板时序以 Book S DTS 为准。
- 保留 `msm`、DPU、Mesa Turnip 和 QTI HWC 架构。
- 删除 Surface eDP、IPTS 和 A685 专属频率。
- 先在 1920x1200 或设备原生分辨率下验证 SDR 合成和触控。

### 4.3 音频

- Book S：WCD9340、SLIMbus、SoundWire、内置扬声器和麦克风。
- 不复用 Surface Histen、WSA8830、Surface 麦克风阵列参数。
- 先实现扬声器与耳机，再实现麦克风和蓝牙音频。

### 4.4 输入

- 屏幕触控为 i2c-hid。
- 键盘/触控板走 HID。
- 移除 IPTSd、Surface 触控校准和手写笔私有链路。
- 保留通用 Android Input、IDC 和旋转策略。

### 4.5 USB/ADB

`linux-a51` 当前把两个 DWC3 固定为 Host。GooglebookOS Surface 的 USB ADB
路径不能证明 Book S 也能用。

验收必须覆盖：

- `/sys/class/udc` 出现节点。
- ConfigFS Gadget 能绑定。
- adbd 能出现。
- 插拔、休眠和充电无回归。

### 4.6 视频

GooglebookOS 的 Venus/OMX 代码可复用，但必须替换为 Book S IRIS1 固件和
电源/SMMU 配置。顺序：

1. Linux V4L2 M2M `/dev/video*`。
2. Android Codec2 组件枚举。
3. 实际硬件解码。
4. 暂停、恢复和 s2idle 回归。

## 5. 设备 profile

项目配置位于
`profiles/xiaomi-book-s-a51.json`，它至少定义：

- 设备 DMI 匹配。
- 内核、DTB 和 initramfs 路径。
- 独立 Android ESP 名称和 EFI 路径。
- 必需的 GooglebookOS 分区名。
- Windows 保留策略。
- 直接 UEFI 启动策略。

安装器和镜像构建器必须从 profile 读取，不得新增第二个未受控的硬编码面。

## 6. 分阶段验收

### G0：基线

- 固定 GooglebookOS、Book S 内核和固件来源。
- 完整设备清单和 GPT 备份。
- 明确不可复用组件。

### G1：外置启动

- Book S DTB 和内核能在 GooglebookOS 启动链下启动。
- 串口/屏幕/ADB 至少有一种日志通道。

### G2：Android 最小系统

- init、servicemanager、zygote、system_server。
- USB ADB 或网络 ADB。

### G3：可用界面

- 显示、触控、GPU、亮度和电源键。

### G4：基础外设

- Wi-Fi、蓝牙、音频、电池、USB Host、存储和传感器。

### G5：更新和恢复

- OTA、救援 payload、卸载和 Windows 回退。

### G6：内部单盘双系统

- 仅使用现有连续未分配空间。
- Windows ESP 只读。
- Windows 默认启动。
- 实机完成断电/升级/卸载恢复测试。

