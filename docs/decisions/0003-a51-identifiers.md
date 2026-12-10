# ADR 0003：a51 设备标识与路径

日期：2026-12-10

状态：接受

## 决策

最终 Book S 产品不得硬编码 Surface 标识。使用：

```text
设备代号：a51
EFI 分区：A51ESP
正常 payload：/EFI/A51Nat/start.efi
救援 payload：/EFI/A51Res/start.efi
内核参数：gbos.device=a51 gbos.storage=nvme gbos.payload=a51
```

兼容期可在内部构建脚本中做 token 映射，但发布镜像和 GPT 名称不得依赖
`SQ2PROBE`、`SQ2Nat`、`SQ2Res` 或 `sq2.*`。

## 原因

- 避免 Book S 被误识别为 Surface。
- 便于同一构建器支持多个 SC8180X 设备。
- 让启动、镜像、安装和卸载工具使用同一 profile。

## 后果

- GooglebookOS 的 SMBIOS 路由、GRUB、payload stage、manifest 和测试都要参数化。
- `linux-a51` 与 GooglebookOS 的补丁必须能按设备 profile 选择。

