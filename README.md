# OnePlus SM8250 BakaSU + SUSFS

一加 8T 国行 KB2000（`kebab`）的 SM8250 内核构建仓库。使用 OnePlusOSS 为 `KB2000_14.0.0.200(CN01)` 公布的 [Linux 4.19.157 内核](https://github.com/OnePlusOSS/android_kernel_oneplus_sm8250/tree/67044c3ea013a5cc5256e1d2276e20f9696cb034) 和 [配套设备树及厂商模块源码](https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8250/tree/9a872cb6843aedc3255511a6c60711d129adee85)。构建从官方 `vendor/kona-perf_defconfig` 开始。

| 组件 | 接入方式 |
| --- | --- |
| BakaSU | 固定到 `main` 的指定提交，使用 SUSFS inline hooks 和 4.19 SELinux 接口 |
| SUSFS | v2.4.0，基于 NonGKI 的 4.19 补丁适配 SM8250 |
| Baseband Guard（BBG） | 内建，使用 4.19 的 `security_initcall` 注册，沿用上游分区保护默认值 |
| HybridMount | 内建 VFS 后端，使用 hm1 keyring 协议 |
| Droidspaces | 对照 v7.3.0 启用命名空间、cgroup、NAT、nftables、macvlan 和容器文件系统 |
| systemd | 回移 4.19 所缺的接口，目标为容器内 systemd 258–262 |
| Mihomo eBPF | 沿用原厂的 cgroup 地址钩子和报文重写，回移 TC socket lookup、`bpf_sk_assign` 和 hash/LRU map 原子取删 |

源码提交与 Android Clang 版本记录在 [configs/sm8250.json](configs/sm8250.json)。SUSFS 和接入补丁随仓库保存，其他组件在准备源码时按记录的提交获取。更新任一来源后可用同一构建流程复验。

## AnyKernel3 刷机包

从 [GitHub Actions](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS/actions/workflows/build.yml) 下载 `OnePlus-SM8250-AnyKernel3` 构建附件，里面的 `*-AK3.zip` 是安装包。同目录的 `SHA256SUMS` 用于校验安装包和构建记录。安装包的源码目标是 KB2000，AnyKernel3 检查一加 8T 的设备标识。

安装器通过 AnyKernel3 替换当前 A/B 槽位的 boot 内核，沿用 ROM 的 ramdisk、设备树和内核压缩格式。CI 用合成 boot v2 镜像验证重打包。构建保留原厂的模块签名强制验证和 `MODVERSIONS`。公开源码的构建使用独立签名密钥。实际 ROM 上的真机启动、厂商模块加载和容器启动仍需验证。

## Droidspaces 与 systemd

使用 [Droidspaces v7.3.0](https://github.com/ravindu644/Droidspaces-OSS/releases/tag/v7.3.0) 进行设备检查。4.19 仍走 Droidspaces 的旧挂载接口回退。WALT 保留，容器支持 CPU 绑核以及进程数、内存和 swap 限制，CFS CPU 百分比限额不可用。

systemd 回移来自 [droidspaces-backports 的 4.19 系列](https://github.com/Droidspaces/droidspaces-backports/tree/be24159e5cc264b4491f5416d8efd9504031c42b/kernel-4.19-series)。适配包含 `CLONE_PIDFD`、`waitid(P_PIDFD)`、`SO_BINDTOIFINDEX`、`statx` 挂载信息、`utimensat` 的 `AT_EMPTY_PATH`、`faccessat2`、`close_range` 和 rtnetlink nexthop 的兼容处理。原有 Qualcomm UART 时钟 ioctl 编号沿用上游。

## Mihomo eBPF

以 [liuran001/mihomo 的指定提交](https://github.com/liuran001/mihomo/tree/574c6db4a5dbbb16a262ce382c78fce7d5c5a780) 为移植目标。配置启用 cgroup BPF、ARM64 JIT 和 TC BPF，`bpf()` 默认要求 `CAP_SYS_ADMIN`。

## 本地构建

在 Linux x86_64 上使用 Git、curl、jq、GCC 交叉工具链（AArch64 和 ARM）、make、bc、bison、flex、zip、unzip、libelf／OpenSSL 开发头文件。首次使用空的构建目录。

```bash
scripts/install-clang.sh build/clang
export PATH="$PWD/build/clang/bin:$PATH"
scripts/prepare-sources.sh build
scripts/build.sh build
```

产物在 `build/artifacts/`，包括安装包、内核配置、源码版本记录和 SHA-256 校验文件。

## 上游源码

- [BakaSU](https://github.com/Baka-SU/BakaSU)
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) 与 [NonGKI 4.19 移植](https://github.com/JackA1ltman/NonGKI_Kernel_Build_2nd)
- [Baseband Guard](https://github.com/vc-teahouse/Baseband-guard)
- [HybridMount](https://github.com/Hybrid-Mount/meta-hybrid_mount)
