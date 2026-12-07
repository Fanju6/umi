# BakaSU for Xiaomi Mi 10 (umi)

适用于小米 10（`umi`）的 **LineageOS `24.0-20261129-NIGHTLY-umi`**（Android 17）。内核基于 LineageOS `6b34d2476532`，使用 Android Clang 22.0.2 构建。

## 镜像和管理器

- 从 [BakaSU 构建](https://github.com/Fanju6/umi/actions/workflows/bakasu-umi.yml) 下载成功运行的 `umi-LineageOS-24.0-20261129-BakaSU` 附件。附件包含 `boot.img`、`SHA256SUMS`、构建来源记录和镜像校验报告。
- 对应的 [官方 BakaSU Manager](https://github.com/Baka-SU/BakaSU/actions/runs/47750312555) 在 `Manager-release` 附件中。选择构建号 `35306` 的 `arm64-v8a-release.apk`。

刷入前保留当前 ROM 的 Boot 备份，并核对镜像 SHA-256。构建只替换该 ROM Boot 中的内核，校验 ramdisk、DTB、启动参数和 AVB 哈希。

## 真机验证

使用上述 ROM 的小米 10 已验证 Android 正常启动、主用户数据可解锁、SELinux 为 `Enforcing`。BakaSU Manager `v4.2.0-rc3` 显示「工作中」，管理器和内核的构建号及接口版本均为 `35306/6`。这次真机验证对应的 Boot SHA-256 为 `44592de8552280528db97c44868470af6752891d4afe621b68645e6ccbe7842a`。其他构建产物需要单独验证。

## 本地构建

在 Ubuntu 24.04 或 WSL 上运行以下命令。输出目录为 `.work/bakasu/dist/`。

```sh
sudo apt-get install bc bison cpio flex libssl-dev libelf-dev binutils-aarch64-linux-gnu binutils-arm-linux-gnueabi
bash scripts/build_bakasu_umi.sh
bash scripts/package_bakasu_umi.sh
```

构建参数在 [版本配置](config/bakasu-umi.env) 中。若使用同一 ROM 的已验证 Boot 备份，可向封装脚本传入工作目录、备份路径和对应 SHA-256。运行 `python3 -m unittest discover -s tests` 可检查镜像解析和校验逻辑。
