# OnePlus 8T KB2000 启动对照包

为国行一加 8T 的 `KB2000_14.0.0.602(CN01C20P01)` 排查开机动画后黑屏。对照包采用与 CI #19 相同的 OnePlusOSS `.200` 源码、Clang、原厂模块证书及 976 个符号版本检查，仅应用构建修正和原厂模块 ABI 所需的网络补丁。

构建启用 SELinux 和强制模块签名校验。对照测试隔离 BakaSU、SUSFS、Baseband Guard、HybridMount、Mihomo eBPF 和 Droidspaces／systemd 回移。

从 [GitHub Actions](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS/actions/workflows/build.yml?query=branch%3Akb2000-boot-control) 下载 `OnePlus-SM8250-AnyKernel3` 附件。解压后取 `*-Boot-Control-AK3.zip`，用同目录的 `SHA256SUMS` 校验。AnyKernel3 替换当前槽位的 boot 内核，沿用原厂 ramdisk 和 DTB。

本地构建依赖与 CI #19 相同，构建步骤如下。

```bash
scripts/install-clang.sh build/clang
export PATH="$PWD/build/clang/bin:$PATH"
scripts/prepare-sources.sh build
scripts/build.sh build
```

产物保存在 `build/artifacts/`，包含安装包、内核配置、源码版本和校验值。
