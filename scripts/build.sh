#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=${1:?Usage: scripts/build.sh WORK_DIRECTORY}
work=$(cd "$work" && pwd)
kernel="$work/kernel"
out="$work/out"
profile="$root/configs/sm8250.json"
defconfig=$(jq -er .kernel.defconfig "$profile")
droidspaces_config="$root/$(jq -er .droidspaces.config "$profile")"
jobs=${JOBS:-$(nproc)}

test -s "$work/source-revisions.json"
test -d "$kernel/.git"
kernel_make() {
    make -C "$kernel" O="$out" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
        CROSS_COMPILE_COMPAT=arm-linux-gnueabi- CC=clang LD=ld.lld LOCALVERSION= "$@"
}

kernel_make "$defconfig"
"$kernel/scripts/kconfig/merge_config.sh" -m -O "$out" "$out/.config" "$droidspaces_config"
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

while IFS= read -r setting; do
    if ! grep -Fqx "$setting" "$out/.config"; then
        printf 'Droidspaces config is missing %s\n' "$setting" >&2
        exit 1
    fi
done < <(sed -n '/^CONFIG_.*=/p; /^# CONFIG_.* is not set$/p' "$droidspaces_config")
if grep -qx 'CONFIG_ANDROID_PARANOID_NETWORK=y' "$out/.config"; then
    echo 'Android paranoid networking conflicts with container networking' >&2
    exit 1
fi
for option in ARM64 ARCH_KONA SECURITY_SELINUX KSU KSU_SUSFS KSU_SUSFS_SUS_PATH \
              KSU_SUSFS_SUS_MOUNT HYBRIDMOUNT KEYS BBG TECHPACK_CAMERA_ONEPLUS \
              BUILD_ARM64_UNCOMPRESSED_KERNEL; do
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

# Verify the built-in components and the new ARM64 syscall handlers.
symbols=$(aarch64-linux-gnu-nm --defined-only "$out/vmlinux" | awk 'NF == 3 {print $3}')
for name in kernelsu_init ksu_preinit_runner_start ksu_preinit_runner_end \
            susfs_init __lsm_baseband_guard hm_key_type \
            __arm64_sys_close_range __arm64_sys_faccessat2; do
    if ! grep -qx "$name" <<< "$symbols"; then
        printf 'Expected symbol missing from vmlinux: %s\n' "$name" >&2
        exit 1
    fi
done
test -s "$out/drivers/kernelsu/preinit/runner.elf"
test -s "$out/arch/arm64/boot/Image"

artifacts="$work/artifacts"
package="OnePlus-8T-9R-BakaSU-SUSFS-Droidspaces-$(jq -er .droidspaces.ref "$profile")-AK3.zip"
mkdir -p "$artifacts"
"$root/scripts/package-ak3.sh" "$work/anykernel3" "$out/arch/arm64/boot/Image" "$artifacts/$package"
install -m 0644 "$out/.config" "$artifacts/kernel.config"
install -m 0644 "$work/source-revisions.json" "$artifacts/"
{
    printf 'defconfig=%s\n' "$defconfig"
    printf 'kernel_release=%s\n' "$(cat "$out/include/config/kernel.release")"
    printf 'builder=%s\n' "$(git -C "$root" rev-parse HEAD)"
    printf 'droidspaces=%s\n' "$(jq -er .droidspaces.ref "$profile")"
    printf 'systemd_backport_target=%s\n' "$(jq -er .systemd_backports.systemd_versions "$profile")"
    printf 'ak3_payload=Image\n'
    clang --version
} > "$artifacts/build-info.txt"
(cd "$artifacts" && sha256sum "$package" kernel.config source-revisions.json build-info.txt > SHA256SUMS)
