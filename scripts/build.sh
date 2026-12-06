#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=${1:?Usage: scripts/build.sh WORK_DIRECTORY}
work=$(cd "$work" && pwd)
kernel="$work/kernel"
out="$work/out"
defconfig=$(jq -er .kernel.defconfig "$root/configs/sm8250.json")
jobs=${JOBS:-$(nproc)}

test -s "$work/source-revisions.json"
test -d "$kernel/.git"
kernel_make() {
    make -C "$kernel" O="$out" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
        CROSS_COMPILE_COMPAT=arm-linux-gnueabi- CC=clang LD=ld.lld LOCALVERSION= "$@"
}

kernel_make "$defconfig"
lsm=$(sed -n 's/^CONFIG_LSM="\(.*\)"$/\1/p' "$out/.config")
test -n "$lsm"
case ",$lsm," in
    *,baseband_guard,*) ;;
    *) lsm="$lsm,baseband_guard" ;;
esac
"$kernel/scripts/config" --file "$out/.config" \
    --enable CONFIG_KSU --enable CONFIG_KSU_SUSFS \
    --disable CONFIG_KSU_MANUAL_HOOK --disable CONFIG_KSU_TRACEPOINT_HOOK \
    --enable CONFIG_KEYS --enable CONFIG_HYBRIDMOUNT --enable CONFIG_BBG \
    --enable CONFIG_TECHPACK_CAMERA_ONEPLUS --disable CONFIG_TECHPACK_CAMERA_OPPO \
    --set-str CONFIG_LSM "$lsm"
kernel_make olddefconfig

for option in ARM64 ARCH_KONA SECURITY_SELINUX KSU KSU_SUSFS KSU_SUSFS_SUS_PATH \
              KSU_SUSFS_SUS_MOUNT HYBRIDMOUNT KEYS BBG TECHPACK_CAMERA_ONEPLUS; do
    if ! grep -qx "CONFIG_${option}=y" "$out/.config"; then
        printf 'Required built-in option missing: CONFIG_%s\n' "$option" >&2
        exit 1
    fi
done
lsm=$(sed -n 's/^CONFIG_LSM="\(.*\)"$/\1/p' "$out/.config")
if [[ ",$lsm," != *,baseband_guard,* ]]; then
    echo 'Baseband Guard missing from the active LSM order' >&2
    exit 1
fi
if grep -qx 'CONFIG_DEBUG_INFO_BTF=y' "$out/.config"; then
    if ! pahole --btf_features=var,float --version; then
        echo 'BTF needs pahole with --btf_features support. Use scripts/install-pahole.sh.' >&2
        exit 1
    fi
fi
kernel_make headers_install INSTALL_HDR_PATH="$out/usr"
# Baseband Guard and BakaSU both include generated SELinux headers.
kernel_make -j"$jobs" security/selinux/
kernel_make -j"$jobs" Image

# Compile-time config checks alone do not show that each component was linked.
symbols=$(aarch64-linux-gnu-nm --defined-only "$out/vmlinux" | awk 'NF == 3 {print $3}')
for name in kernelsu_init ksu_preinit_runner_start ksu_preinit_runner_end \
            susfs_init __lsm_baseband_guard hm_key_type; do
    if ! grep -qx "$name" <<< "$symbols"; then
        printf 'Expected symbol missing from vmlinux: %s\n' "$name" >&2
        exit 1
    fi
done
test -s "$out/drivers/kernelsu/preinit/runner.elf"
test -s "$out/arch/arm64/boot/Image"

artifacts="$work/artifacts"
mkdir -p "$artifacts"
gzip -n -c "$out/arch/arm64/boot/Image" > "$artifacts/Image.gz"
install -m 0644 "$out/.config" "$artifacts/kernel.config"
install -m 0644 "$work/source-revisions.json" "$artifacts/"
{
    printf 'defconfig=%s\n' "$defconfig"
    printf 'kernel_release=%s\n' "$(cat "$out/include/config/kernel.release")"
    printf 'builder=%s\n' "$(git -C "$root" rev-parse HEAD)"
    clang --version
} > "$artifacts/build-info.txt"
(cd "$artifacts" && sha256sum Image.gz kernel.config source-revisions.json build-info.txt > SHA256SUMS)
