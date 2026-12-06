# OnePlus SM8250 BakaSU + SUSFS

一加 8T／9R 的 SM8250 内核构建仓库。首轮适配以 [toraidl 的原厂 ColorOS／OxygenOS 内核树](https://github.com/toraidl/android_kernel_oneplus_sm8250/tree/bpf-5.15-backport) 为基线，使用其默认分支 `bpf-5.15-backport`、Linux **4.19.325** 和 `vendor/kona-perf_defconfig`。分支名中的 5.15 指 BPF 回移来源。

| 组件 | 接入方式 |
| --- | --- |
| BakaSU | 基于 `main` 的已验证提交，使用 SUSFS inline hooks 和 4.19 SELinux 接口 |
| SUSFS | v2.4.0，基于 NonGKI 的 4.19 补丁适配 SM8250 |
| Baseband Guard（BBG） | 内建，加入厂商内核已有的 LSM 列表，沿用上游分区保护默认值 |
| HybridMount | 内建 VFS 后端，使用 hm1 keyring 协议 |

源码提交与 Android Clang 版本记录在 [configs/sm8250.json](configs/sm8250.json)。SUSFS 和接入补丁随仓库保存，其他组件在准备源码时按记录的提交获取。更新任一来源后可用同一构建流程复验。

## 构建产物

[GitHub Actions](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS/actions/workflows/build.yml) 编译 `Image` 并检查四个组件及 BakaSU preinit 是否链接。构建附件含 `Image.gz`、配置、源码提交和 SHA-256 校验文件。首轮产物用于内核编译验证，真机启动、原厂 vendor 模块兼容性和刷机打包待实测。

## 本地构建

在 Linux x86_64 上使用 Git、curl、jq、GCC 交叉工具链（AArch64 和 ARM）、make、bc、bison、flex、libelf／OpenSSL 开发头文件以及支持 `--btf_features` 的 pahole。CI 使用固定版本的 pahole，Ubuntu 24.04 可通过下面的脚本安装，运行依赖 `libdw1t64`。首次使用空的构建目录。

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
