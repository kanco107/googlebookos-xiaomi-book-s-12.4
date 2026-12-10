# 参考社区项目地址

本文件单独维护项目地址、固定提交和用途。除特别注明外，代码不进入本仓库。

## 1. 核心产品

| 项目 | 地址 | 固定版本 | 用途 |
|---|---|---|---|
| GooglebookOS Surface Pro X | <https://github.com/lhf1a/googlebookos_surface_pro_x> | `f1f7a0c1ef6dc2737b447563132b741647c7f98b` | Android 17、Linux 6.18、GRUB/EFI、镜像、OTA、双启动 |
| GooglebookOS Releases | <https://github.com/lhf1a/googlebookos_surface_pro_x/releases> | 使用前记录 tag | 参考镜像、更新日志和发布结构 |
| GooglebookOS Image Downloads | <https://drive.google.com/drive/folders/1uVAA6UnydSyUHQAO8Y5rTm8SxZ62Zykr> | 使用前记录版本和哈希 | Surface 镜像样本，不用于 Book S 直刷 |

## 2. Book S 与 SC8180X

| 项目 | 地址 | 固定版本 | 用途 |
|---|---|---|---|
| linux-a51 | <https://github.com/CerteKim/linux-a51> | `61e80c87ac362012d0f5d0663eebe32468aa6091` | Book S 内核、DTS、DSI、音频、USB、RTC |
| zcc-aur | <https://github.com/CerteKim/zcc-aur> | `7f12c4e7e3974c8fcbef0af0b71f2f40bb56cc2a` | Linux 7.3 补丁、配置、固件和用户态 |
| iris-vaapi-sc8180 | <https://github.com/CerteKim/iris-vaapi-sc8180> | `f9781312a272ba6fe2e33dc4661619e8c4fa053c` | IRIS1 V4L2 M2M 与 VA-API |
| aarch64-firmware | <https://github.com/CerteKim/aarch64-firmware> | `37727cab0f0aa7d84150d1d80f9844dd833e9f76` | Book S 固件提取 |
| Surface Pro X SQ2 Linux | <https://github.com/robertijtsma/surface-pro-x-sq2-linux> | `2bd83c43cf87847c80e1aa912b92a3c01ba7cc17` | SC8180X 通用 A680、DPU、Venus、QRTR 补丁 |
| linux-mibooks12.4 | <https://github.com/bigsaltyfishes/linux-mibooks12.4> | 使用前记录 HEAD | Book S 内核交叉对比 |
| spx-linux | <https://github.com/tawheedmm/spx-linux> | `0a77423e28dc7dc5564643398281270ffb145ddb` | SQ1 上游补丁、固件提取和 Waydroid |
| linux-surface Surface Pro X | <https://github.com/linux-surface/surface-pro-x> | 使用前记录 HEAD | 长期状态、固件和社区入口 |
| linux-msm SC8180X 状态 | <https://linux-msm.github.io/mainline-status/soc/sc8180x> | 使用前记录日期 | 上游能力核对 |
| aarch64-laptops issue 88 | <https://github.com/aarch64-laptops/build/issues/88> | 使用前记录日期 | Book S 早期启动问题 |
| SoMainline 文档 | <https://github.com/SoMainline/docs.somainline.org> | 使用前记录 HEAD | SC8180X 启动参考 |

## 3. Android 用户态与主线驱动参考

| 项目 | 地址 | 固定版本 | 用途 |
|---|---|---|---|
| gaokun-android | <https://github.com/gaokun3-dev/gaokun-android> | `92f116e857488da17deb419db470866ba52e8e5d` | 主线 Linux Android 设备树、HAL 和构建参考 |
| LineageOS mainline QCOM | <https://github.com/LineageOS/android_hardware_mainline_qcom> | 使用前记录 HEAD | pd-mapper、rmtfs、qrtr 和标准 HAL |
| LineageOS mainline hardware | <https://github.com/LineageOS/android_hardware_mainline> | 使用前记录 HEAD | 主线硬件抽象参考 |
| LineageOS V4L2 Codec2 | <https://github.com/LineageOS/android_external_v4l2_codec2> | 使用前记录 HEAD | V4L2 M2M Codec2 |
| linux-msm hexagonrpc | <https://github.com/linux-msm/hexagonrpc> | `435ed1cd68e20f8a9fe4871233ed1f8ce7ccf9e8` | 传感器 DSP 文件服务 |
| pd-mapper | <https://github.com/linux-msm/pd-mapper> | 使用前记录 HEAD | 高通保护域映射 |
| rmtfs | <https://github.com/linux-msm/rmtfs> | 使用前记录 HEAD | 高通远程文件系统 |

## 4. 专项

| 项目 | 地址 | 固定版本 | 用途 |
|---|---|---|---|
| ra9530-mainline | <https://github.com/CerteKim/ra9530-mainline> | `caf8a25543f01e9dc4f411c6521912066198fbab` | 磁吸笔充电和在位检测 |
| qebspil-stdpas | <https://github.com/CerteKim/qebspil-stdpas> | `e9c1d42132e590cf89169743eeb9104585699483` | UEFI 阶段提前启动 DSP |
| nabu-iris | <https://github.com/CFM880/nabu-iris> | 使用前记录 HEAD | 通用 Iris/Venus 驱动参考 |
| iris-vaapi | <https://github.com/CFM880/iris-vaapi> | 使用前记录 HEAD | VA-API 与 DMA-BUF/P010 |
| grub-image-aarch64 | <https://github.com/linux-surface/grub-image-aarch64> | 使用前记录 HEAD | ARM64 GRUB 救援启动 |

## 5. Windows 驱动和固件来源

| 项目 | 地址 | 用途 |
|---|---|---|
| Qualcomm Reference Drivers | <https://github.com/WOA-Project/Qualcomm-Reference-Drivers> | Qualcomm Windows 驱动参考 |
| SC8180x drivers | <https://github.com/zhangjunapk/SC8180x-drivers> | SC8180X 驱动对比 |
| Xiaomi Book S drivers | <https://github.com/Wapitiii/xiaomi-book-s-12-4-drivers> | Book S Windows 驱动 |
| Xiaomi Book S China drivers | <https://github.com/SunsetMkt/xiaomi-book-s-12-4-drivers-china> | 国行驱动交叉核对 |

固件只应从用户自己的 Windows 驱动包提取，记录来源、版本、大小、SHA-256 和
再分发许可。

