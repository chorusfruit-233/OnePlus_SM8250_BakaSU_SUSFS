# OnePlus SM8250 BakaSU + SUSFS

一加 8T 国行 KB2000 的测试分支。以 toraidl 的默认分支 `bpf-5.15-backport`、Linux **4.19.325** 和 `vendor/kona-perf_defconfig` 为基线。分支名中的 5.15 指 BPF 回移来源。[toraidl 内核源码](https://github.com/toraidl/android_kernel_oneplus_sm8250/tree/302ad90819725ae7040524e75c293b493b4b751c)

此包内建 WLAN、音频和 RMNET 驱动，包含 `KB2000_14.0.0.602(CN01C20P01)` 原厂公开模块证书。内核强制校验模块的签名与符号版本。附件的 `kb2000-14.0.0.602-module-abi.tsv` 记录此内核和外置原厂驱动之间仍存在的符号版本差异。

| 组件 | 接入方式 |
| --- | --- |
| BakaSU | 基于 `main` 的已验证提交，使用 SUSFS inline hooks 和 4.19 SELinux 接口 |
| SUSFS | v2.4.0，基于 NonGKI 的 4.19 补丁适配 SM8250 |
| Baseband Guard（BBG） | 内建，加入厂商内核已有的 LSM 列表，沿用上游分区保护默认值 |
| HybridMount | 内建 VFS 后端，使用 hm1 keyring 协议 |
| Droidspaces | 对照 v7.3.0 启用命名空间、cgroup、NAT、nftables、macvlan 和容器文件系统 |
| systemd | 回移 4.19 所缺的接口，目标为容器内 systemd 258–262 |

源码提交与 Android Clang 版本记录在 [configs/sm8250.json](configs/sm8250.json)。SUSFS 和接入补丁随仓库保存，其他组件在准备源码时按记录的提交获取。更新任一来源后可用同一构建流程复验。

## AnyKernel3 刷机包

从 GitHub Actions 下载 `OnePlus-SM8250-AnyKernel3` 构建附件，里面的 `*-AK3.zip` 是安装包，同目录的 `SHA256SUMS` 用于校验。设备检查针对一加 8T（`kebab`）。[GitHub Actions](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS/actions/workflows/build.yml?query=branch%3Akb2000-toraidl)

安装器通过 AnyKernel3 替换当前 A/B 槽位的 boot 内核，沿用 ROM 的 ramdisk、设备树和内核压缩格式。CI 用合成 boot v2 镜像验证重打包。真机启动、厂商模块兼容性和容器启动需要在实际 ROM 上验证。

## Droidspaces 与 systemd

使用 [Droidspaces v7.3.0](https://github.com/ravindu644/Droidspaces-OSS/releases/tag/v7.3.0) 进行设备检查。4.19 仍走 Droidspaces 的旧挂载接口回退。WALT 保留，容器支持 CPU 绑核以及进程数、内存和 swap 限制，CFS CPU 百分比限额不可用。

systemd 回移来自 [droidspaces-backports 的 4.19 系列](https://github.com/Droidspaces/droidspaces-backports/tree/be24159e5cc264b4491f5416d8efd9504031c42b/kernel-4.19-series)。适配包含 `statx` 挂载信息、`utimensat` 的 `AT_EMPTY_PATH`、`faccessat2`、`close_range` 和 rtnetlink nexthop 的兼容处理。原有 Qualcomm UART 时钟 ioctl 编号沿用上游。

## 本地构建

在 Linux x86_64 上使用 Git、curl、jq、GCC 交叉工具链（AArch64 和 ARM）、make、bc、bison、flex、zip、unzip、libelf／OpenSSL 开发头文件以及支持 `--btf_features` 的 pahole。CI 使用固定版本的 pahole，Ubuntu 24.04 可通过下面的脚本安装，运行依赖 `libdw1t64`。首次使用空的构建目录。

```bash
scripts/install-clang.sh build/clang
scripts/install-pahole.sh build/pahole
export PATH="$PWD/build/clang/bin:$PWD/build/pahole/bin:$PATH"
scripts/prepare-sources.sh build
scripts/build.sh build
```

产物在 `build/artifacts/`。构建沿用原厂设备配置和既有 BPF 回移，补选一加相机组件以满足 VL53L1 对 CCI 的链接依赖。

## 上游源码

- [BakaSU](https://github.com/Baka-SU/BakaSU)
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) 与 [NonGKI 4.19 移植](https://github.com/JackA1ltman/NonGKI_Kernel_Build_2nd)
- [Baseband Guard](https://github.com/vc-teahouse/Baseband-guard)
- [HybridMount](https://github.com/Hybrid-Mount/meta-hybrid_mount)
