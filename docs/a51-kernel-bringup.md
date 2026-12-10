# a51 内核与启动包 bring-up（G1 进行中）

**最后更新：2026-12-10 19:00（Asia/Shanghai）**

## 0. 当前一页结论（接手先读这里）

| 项目 | 状态 |
|---|---|
| 从 U 盘启动到 GRUB | ✅ 已实机验证 |
| 内核启动 + initramfs + 控制台 | ✅ 已实机验证（simpledrm/EFI framebuffer） |
| USB 主机（U 盘、键盘） | ✅ 已实机验证（修复见 §5.4） |
| 证据自动落盘到 U 盘 | ✅ 已实机验证（`a51-evidence-*`、`usb-ok.txt`） |
| DSI 面板点亮 | ❌ v4 实测 `DSI PLL(0) lock failed`；根因已定位并修复（§5.3），**v5 镜像尚未实机验证** |
| GPU（Adreno 680） | ⏸ 缺厂商固件（zap/SQE/GMU），公开镜像没有；已有固件 drop-in 机制 |
| 内部 NVMe / Windows | ✅ 未做任何写操作 |

**下一步动作**：把 `artifacts/images/a51-usb.img`（v5，sha256 见 §2）写入 U 盘，
先用菜单 1、再用菜单 2 实机验证，回收 `a51-evidence-*` 目录，然后按 §8 的任务清单推进。

## 1. 目标与范围

在 GooglebookOS 6.18.60 产品内核基线上，为 Xiaomi Book S 12.4（a51 / SC8180X）
产出可启动的内核、设备树和 UEFI 启动包，并完成板级 bring-up。最终部署形态仍是
"内部 NVMe 保留 Windows + 独立 A51ESP 启动 GooglebookOS"，见
`docs/single-disk-dualboot.md`。

本轮**不包含**：Android 用户态/整盘镜像、内部 NVMe 写入、UEFI 启动项注册。

## 2. 产物与哈希（v5，已构建，未实机验证）

构建产物都在 D 盘：WSL 内 `~/work/a51/out/`，Windows 可直接访问的副本在
`googlebook-os/project/artifacts/images/`。

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `a51-usb.img`（1 GiB GPT，单 FAT32 分区 `A51ESP`） | 1,073,741,824 | `6280886d465be5d2d75bf3bd5612f674c828e38496b8773289ea16b54281b0cf` |
| `Image`（`6.18.60-a51-android1+`） | 41,331,200 | `958c1c3bb5cc48b0ef628582f107df901e30639008263d1842bcc1a81bad1783` |
| `sc8180x-xiaomi-book-12.4.dtb` | 93,673 | `e6c6b1c61ea247df3d6a3c37fbc80fcff9e1bd883ecbfdfcf75f578c349962ec` |
| `sc8180x-xiaomi-book-12.4-nogpu.dtb`（GPU 关闭变体） | 93,677 | `32aaea627d1d6400846945bd995ce99b68068ba74f9c7c25af4d637ebe5543fa` |
| `initramfs.cpio.gz`（busybox + 17 个模块） | 15,205,143 | `5330b89348ca8e0d1c923726024ca4462391a744f5d898d079ac245780b261b9` |
| `BOOTAA64.EFI`（GRUB 2.12 arm64-efi） | 864,256 | `4394c2b7ef2f6a19bc3c6343ecfbc33340ce23dd9d43a0f4609d577304da6db8` |

完整清单：`artifacts/images/MANIFEST.txt`；ESP 目录树：`artifacts/images/esp/`。

模块总量 1409 个（`out/kernel/modules/`，1.2 GiB），initramfs 只带显示栈和 USB
PHY 共 17 个。

## 3. 构建环境

- 构建主机：x86_64 WSL Ubuntu 26.04.1 LTS；WSL 资源上限
  12 vCPU / 10 GiB 内存 / 8 GiB swap（`%USERPROFILE%\.wslconfig`）。
- **所有大文件都在 D 盘**：WSL 的 `ext4.vhdx` 已迁到 `D:\WSL\Ubuntu`，
  构建树在 `~/work/a51`（约 12 GiB），Windows 侧 C 盘不落构建文件。
- 工具链：clang 21.1.8 + LLVM=1（内核）、aarch64-linux-gnu-gcc 15.2
  （GRUB / busybox 交叉构建）、dtc 1.7.2、mtools、sgdisk、grub 2.12 源自建。
- 依赖安装脚本：`scripts/linux/Prepare-A51BuildEnv.sh`（需 sudo，幂等）。

WSL 内目录约定：

```text
~/work/a51/src/       内核 tarball、linux-a51 tarball、grub/busybox 源码
~/work/a51/kernel/    linux-6.18.60 构建树（含 git 基线与移植提交）
~/work/a51/ref/       linux-a51 设备树/参考树（只读参考）
~/work/a51/out/       kernel/ initramfs/ grub/ bundle/（产物）
~/work/a51/build/     busybox/initramfs 临时构建目录
```

## 4. 构建流水线（按顺序）

```bash
sudo bash scripts/linux/Prepare-A51BuildEnv.sh      # 0. 一次性依赖
bash scripts/linux/Fetch-A51KernelSources.sh        # 1. 内核基线 + 设备树（sha256 固定）
bash scripts/linux/Port-A51PanelDriver.sh           # 2. Book S 面板驱动
bash scripts/linux/Port-A51DsiPhyFix.sh             # 3. DSI PLL DIGTOP 修复
bash scripts/linux/Build-A51Kernel.sh               # 4. Image + 两个 DTB + 全部模块
bash scripts/linux/Build-A51Grub.sh                 # 5. GRUB arm64-efi
bash scripts/linux/Build-A51Initramfs.sh            # 6. busybox + 17 模块 initramfs
bash scripts/linux/Make-A51BootBundle.sh            # 7. A51ESP + a51-usb.img
```

说明：

- `Fetch-A51KernelSources.sh` 在内核树内建 git：pristine 6.18.60 → GooglebookOS
  补丁 → 板级 DT → 面板驱动 → DSI 修复，每步一个提交（`git log` 可复核）。
- `Build-A51Kernel.sh` 每次会重新同步 `scripts/linux` 里记录的板级 DT 文件
  （覆盖内核树里被手工改动的副本），并生成 GPU 关闭的 DTB 变体；`CONFIG_LOCALVERSION_AUTO`
  已关闭，release 固定为 `6.18.60-a51-android1+`，**只改 DT/驱动时不需要重编
  全部模块**。
- 只要改动发生在 initramfs 脚本（`scripts/linux/initramfs/`）：重跑第 6、7 步即可
  （约 1 分钟），不需要动内核。
- 内核代码改动：重跑第 3、4 步（msm/驱动在模块里，重编后重跑 6、7 步把新模块
  打进 initramfs）。
- 所有脚本都幂等，可重复执行。

## 5. 已完成的板级移植与修复

### 5.1 设备树：用 linux-a51 的 Book S 基线替换 Surface 版 SoC dtsi

GooglebookOS 自带的 `sc8180x.dtsi` / `sc8180x-pmics.dtsi` 是 Surface 版（含
Surface EL2 属性，并把 slimbus/apr/sound 放在 SoC 级 dtsi）。Book S 板级 DTS
自己定义了这些节点，因此必须整组替换，否则出现 label 找不到/重复节点。

- 来源：`CerteKim/linux-a51` @ `61e80c87ac362012d0f5d0663eebe32468aa6091`
- 内核树提交：`141df5f66 arm64: dts: qcom: add Xiaomi Book S 12.4 (a51) board`

### 5.2 Book S 面板驱动（新移植，6.18 中原本不存在）

- 文件：`drivers/gpu/drm/panel/panel-himax-hx83121a.c`（925 行，来自 linux-a51）
- 6.18.60 没有这个驱动，整份搬入并登记 `DRM_PANEL_HIMAX_HX83121A=m`；
  驱动在 6.18 上**零改动编译通过**。
- Book S 面板：`csot,pnc357db1-4`，4 lane DSI，必须开 DSC，LPG PWM 调光。
- DT 侧 `display_panel` / `mdss_dsi0` / `mdss_dsi0_phy` 已随 a51 dtsi 一起进来
  （`vdds-supply`、`refgen`、`vdd1/vddi/vdd`）。
- 内核树提交：`fdbe75628 drm/panel: add Himax HX83121A panel driver for Book S 12.4`

### 5.3 DSI PHY PLL 修复（v4 实测白屏→黑屏的根因）

v4 实机 dmesg：

```text
[    4.106903] DSI PLL(0) lock failed, status=0x00000000
[    4.111991] PLL(0) lock failed
[    4.113968] ------------[ cut here ]------------
[    4.115912] dsi0_phy_pll_out_dsiclk already disabled
```

根因：6.18 的 `drivers/gpu/drm/msm/dsi/phy/dsi_phy_7nm.c` 在上电 PLL 时只清
`PLL_SHUTDOWNB`；linux-a51 额外清 **`DIGTOP_PWRDN_B`**（数字顶层电源）。
少了这一步，SC8180X 的 DSI VCO 永远锁不住 → 面板先白（上电/背光）后黑（msm 放弃）。

修复（`scripts/linux/Port-A51DsiPhyFix.sh`，内核树提交见 `git log`）：

```c
/* dsi_pll_disable_pll_bias() */
data &= ~(DSI_7nm_PHY_CMN_CTRL_0_DIGTOP_PWRDN_B |
          DSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB);

/* dsi_pll_enable_pll_bias() */
data |= DSI_7nm_PHY_CMN_CTRL_0_DIGTOP_PWRDN_B |
        DSI_7nm_PHY_CMN_CTRL_0_PLL_SHUTDOWNB;
```

**v5 镜像已包含该修复，尚未在实机确认 PLL 是否锁上。**

### 5.4 USB 主机：DWC3/XHCI 内置、PHY 是模块（v1–v3 拿不到证据的原因）

- 配置事实：`CONFIG_USB_DWC3=y`、`USB_XHCI_HCD=y`、`USB_STORAGE=y`、
  `SCSI=y`、`BLK_DEV_SD=y`、`VFAT_FS=y`、NLS 内置；但
  `CONFIG_PHY_QCOM_QMP_COMBO=m`、`PHY_QCOM_USB_SNPS_FEMTO_V2=m`、
  `REGULATOR_QCOM_REFGEN=m`。
- 早期 initramfs 只打显示模块 → dwc3 等不到 PHY → 没有 `/dev/sda` → 证据
  写不进 U 盘（表现为"U 盘上没有 a51-evidence 目录"）。
- 修复：initramfs 额外打入 `typec`、`phy-qcom-qmp-combo`、
  `phy-qcom-snps-femto-v2`、`qcom-refgen-regulator`，并在挂载前 `modprobe`、
  重试挂载 4 次；成功后在 ESP 根目录写 `usb-ok.txt`。
- v4 实测确认：xhci 两个控制器起来、SanDisk `sda1` 枚举、USB 键盘可用。

### 5.5 GPU 关闭的 DTB 变体

Book S Adreno 680 的 catalog 条目在 GooglebookOS 基线里已存在（chip id
`0x06080001`），但 GPU 需要三类**不公开**固件：

| 固件 | 作用 | 来源 |
|---|---|---|
| `qcom/a640_zap.mdt`（含 `.bXX` 分段） | zap shader，TZ 校验，必须匹配本机签名 | Book S 本机 Windows 驱动包 |
| `qcom/a680_sqe.fw` | GPU SQE 微码 | 同上 / linux-firmware（需匹配） |
| `qcom/a680_gmu.bin` | GMU 固件 | 同上 |

因此 `Build-A51Kernel.sh` 会额外生成 `sc8180x-xiaomi-book-12.4-nogpu.dts`
（`&gpu { status = "disabled"; }`），GRUB 菜单第 2 项用它启动，用于在**没有
GPU 固件**的情况下先验证 DPU + DSI + 面板链路。GPU 后续再单独处理。

### 5.6 KernelSU 关闭

GooglebookOS 公开基线只有 `drivers/kernelsu` 源码，真正的 kernel hook 集成在
私有 `external-sources.tar.gz` 里；缺 hook 时 `drivers/kernelsu/Kbuild` 直接
`*** No hooks were defined` 中止。bring-up 内核因此关闭 `CONFIG_KSU` /
`CONFIG_KSU_MANUAL_HOOK`（不影响板级与 Android 用户态 ABI）。

## 6. initramfs 首启逻辑（`scripts/linux/initramfs/`）

`init`（busybox PID1 初始化）→ `/etc/init.d/rcS`：

1. 加载 USB 主机 PHY 模块（`typec`、`phy-qcom-qmp-combo`、
   `phy-qcom-snps-femto-v2`、`qcom-refgen-regulator`），`mdev -s`，重试挂载
   U 盘 ESP 最多 4 次；成功后写 `usb-ok.txt`；
2. 若 ESP 上有 `/A51/firmware/`，按原目录结构拷到 `/lib/firmware`
   （固件热替换，不用重编镜像）；
3. **先写基线证据** `a51-evidence-00-boot/`（dmesg、cmdline、DTB、DRM 状态、
   PCI/USB/MMC/中断/固件列表/modules）；
4. 加载面板模块 → 写 `a51-evidence-01-after-panel/`；
5. 后台 `modprobe msm`，前台等 25 秒；超时就 `sysrq w/t` dump 阻塞任务栈，
   写 `a51-evidence-02-after-msm-timeout/`；正常返回则写
   `a51-evidence-02-after-msm/`，并把 `dmesg-after-msm.txt`、`msm-load.log`
   写到 ESP 根目录；
6. 在 tty0 上开交互 shell（USB ESP 保持在 `/mnt/usb`）。

启动项带 `a51.no_msm` 时跳过第 4、5 步（保底控制台）。
**任何一步卡死，之前的证据已经在 U 盘上了**——这是排查的关键机制。

## 7. 实机验收记录

### 2026-12-10 v4（含 USB PHY 修复，未含 DSI PLL 修复）

- 现象：GRUB 菜单正常 → 内核日志 → **白屏一段时间 → 黑屏**。
- 证据已归档：`artifacts/host-inventory/20261210-book-s-usb/`
  （`a51-evidence-00-boot/`、`01-after-panel/`、`02-after-msm/`、
  `dmesg-after-msm.txt`、`usb-ok.txt`；分析结论见该目录 `ANALYSIS.md`）。
- 结论：
  - USB 主机、usb-storage、USB 键盘、SD 卡控制器、NVMe/PCIe 均正常；
  - msm 加载到 DSI PHY 时 PLL 锁失败（§5.3），面板未初始化完成 → 黑屏；
  - 无 panic、无 OOM，内核与 initramfs 本身健康。

已知"看起来吓人但无害"的日志：

- `gcc_sdcc2_apps_clk_src: rcg didn't update its configuration` +
  `clk-rcg2.c` WARNING：`sdhc_2` 无卡时设置速率触发，可忽略（后续可禁用
  sdhc_2 减少噪音）；
- `Fixed dependency cycle(s)`：显示/USB 组件的 DT 图依赖，正常；
- `psci: [Firmware Bug]: failed to set PC mode: -3`：固件限制，正常。

## 8. 下一步任务清单（按顺序，接手 agent 从这里开始）

1. **实机验证 v5**：写 `artifacts/images/a51-usb.img`（Rufus DD 模式）到 U 盘，
   Book S 启动：先菜单 **1**（msm + 面板），再菜单 **2**（GPU 关闭）；
   每次测完长按关机取 U 盘。
2. **判读证据**（重点 `a51-evidence-02-after-msm/dmesg.txt`）：
   - 是否还有 `DSI PLL(0) lock failed`；
   - `msm` 是否绑定到 GPU 阶段、是否出现
     `Direct firmware load for qcom/a640_zap.mdt failed` /
     `a680_sqe.fw` / `a680_gmu.bin`；
   - 是否出现 `msm_dpu` / `dsi` 的新错误。
3. **GPU 固件**（预期下一阻塞点）：从 Book S 本机 Windows 驱动包
   （`C:\Windows\System32\DriverStore\FileRepository\qcdx8180*` 一类）提取
   `a640_zap.mdt`(含 `.bXX` 分段)、`a680_sqe.fw`、`a680_gmu.bin`，
   放到 U 盘 `/A51/firmware/qcom/`，重启菜单 1 验证，**无需重编镜像**。
4. **剩余板级小补丁**（从 linux-a51 移植）：`qcom,sc8180x-slpi-pas`
   （`qcom_q6v5_pas.c`）、`qcom,sc8180x-videocc`（`videocc-sm8150.c`）、
   `xiaomi,book-12.4` ubwc（`ubwc_config.c`）、Book S sndcard
   （`sound/soc/qcom/sdm845.c`）。逐个小补丁 + 一次实机验证。
5. **外设**：USB Device/UDC/ADB（`kernel/experiments/usb` dtso 方案，见
   原 `book-s-android` 文档）、触控（i2c-hid）、音频（WCD9340/SLIMbus）、
   Wi-Fi/蓝牙、传感器。
6. **Android 用户态与整盘镜像**：需要独立 x86_64 构建机（32–64 GiB 内存、
   500 GiB+ 原生 SSD），见 `docs/googlebookos-adaptation.md` 与
   `docs/single-disk-dualboot.md`；内部 NVMe 写入必须等外置启动完整验收后。

## 9. 实机测试操作要点

### 9.1 写盘

- Rufus 选择 `a51-usb.img` → **DD 镜像模式**；此时"分区类型/目标系统"变灰是
  正常现象（镜像自带 GPT + `A51ESP`），不要切到 ISO 模式。
- 或把 `artifacts/images/esp/` 内容拷到 FAT32 U 盘根目录（需出现
  `\EFI\BOOT\BOOTAA64.EFI` 与 `\A51\`）。
- 写盘前备份 U 盘数据；写盘后**不要**再在 Windows 磁盘管理里格式化/改分区。

### 9.2 进 UEFI 启动菜单

Windows 设置 → 系统 → 恢复 → 高级启动 → UEFI 固件设置；或开机连按 `F12`
（备选 `Volume Down + Power`）。选 USB 设备。**不要动 Secure Boot 与其他设置。**

### 9.3 读 U 盘证据（Windows 侧技巧）

`A51ESP` 分区类型是 EFI System Partition（EF00），Windows **不会给它盘符**，
资源管理器看不到。两种读法：

1. PowerShell 只用卷路径（只读，无需管理员）：

   ```powershell
   $v = Get-Volume | Where-Object { $_.FileSystemLabel -eq 'A51ESP' }
   Get-ChildItem -LiteralPath $v.Path -Force
   ```

2. 或运行 `scripts/windows/Verify-A51Usb.ps1` 做布局校验（只读）。

把证据拷到 `artifacts/host-inventory/<日期>-book-s-usb/`（该目录被 git 忽略）。

## 10. 安全边界（不变）

- 未对内部 NVMe 做任何写操作，未创建/缩小/移动任何分区。
- 未写 Windows ESP，未新增/删除/重排 UEFI 启动项，未修改 Secure Boot。
- 镜像、构建树与证据全部在 D 盘与 U 盘上。
- 所有分区、ESP、启动项、固件写入动作都必须由用户单独确认后才执行。
