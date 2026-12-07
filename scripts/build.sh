#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=${1:?Usage: scripts/build.sh WORK_DIRECTORY}
work=$(cd "$work" && pwd)
kernel="$work/kernel/msm-4.19"
out="$work/out"
profile="$root/configs/sm8250.json"
defconfig=$(jq -er .kernel.defconfig "$profile")
fragment="$root/$(jq -er .mihomo.config "$profile")"
module_certificate="$root/configs/kb2000-14.0.0.602-module-signing.pem"
module_versions="$root/configs/kb2000-14.0.0.602-module-crcs.txt"
trusted_keys="certs/${module_certificate##*/}"
jobs=${JOBS:-$(nproc)}

test -s "$work/source-revisions.json"
test -d "$kernel/.git"
kernel_make() {
    make -C "$kernel" O="$out" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
        CROSS_COMPILE_COMPAT=arm-linux-gnueabi- CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
        BRAND_SHOW_FLAG=oneplus CC=clang LD=ld.lld LOCALVERSION=+ "$@"
}

kernel_make "$defconfig"
"$kernel/scripts/kconfig/merge_config.sh" -m -O "$out" "$out/.config" "$fragment"
install -D -m 0644 "$module_certificate" "$out/$trusted_keys"
# Match the production KB2000 driver ABI while enabling the kernel integrations.
"$kernel/scripts/config" --file "$out/.config" \
    --enable CONFIG_KSU --enable CONFIG_KSU_SUSFS \
    --disable CONFIG_KSU_MANUAL_HOOK --disable CONFIG_KSU_TRACEPOINT_HOOK \
    --enable CONFIG_KEYS --enable CONFIG_HYBRIDMOUNT --enable CONFIG_BBG \
    --disable CONFIG_DEBUG_FS --disable CONFIG_COMPAT_VDSO \
    --set-str CONFIG_SYSTEM_TRUSTED_KEYS "$trusted_keys"
kernel_make olddefconfig

while IFS= read -r setting; do
    if ! grep -Fqx "$setting" "$out/.config"; then
        printf 'Required eBPF config is missing %s\n' "$setting" >&2
        exit 1
    fi
done < <(sed -n '/^CONFIG_.*=/p; /^# CONFIG_.* is not set$/p' "$fragment")
for option in ARM64 ARCH_KONA DEFAULT_SECURITY_SELINUX KSU KSU_SUSFS KSU_SUSFS_SUS_PATH \
              KSU_SUSFS_SUS_MOUNT HYBRIDMOUNT KEYS BBG \
              BUILD_ARM64_UNCOMPRESSED_KERNEL MODULE_SIG_FORCE MODVERSIONS; do
    if ! grep -qx "CONFIG_${option}=y" "$out/.config"; then
        printf 'Required built-in option missing: CONFIG_%s\n' "$option" >&2
        exit 1
    fi
done
kernel_make headers_install INSTALL_HDR_PATH="$out/usr"
# Generate compile.h for BakaSU and the headers shared with SELinux.
kernel_make -j"$jobs" init/ security/selinux/
kernel_make -j"$jobs" Image

cmp "$out/certs/x509_certificate_list" <(openssl x509 -in "$module_certificate" -outform DER)
test -s "$out/Module.symvers"
test -s "$module_versions"
awk '
    NR == FNR && $3 == "vmlinux" { version[$2] = substr($1, 3); next }
    NR == FNR { next }
    version[$2] != $1 {
        if (++errors <= 30)
            printf "Vendor module ABI mismatch for %s: expected %s, got %s\n", \
                $2, $1, ($2 in version ? version[$2] : "missing") > "/dev/stderr"
    }
    END {
        if (errors) {
            printf "%d vendor module symbol versions differ\n", errors > "/dev/stderr"
            exit 1
        }
    }
' "$out/Module.symvers" "$module_versions"

# Verify the built-in components and the new ARM64 syscall handlers.
symbols=$(aarch64-linux-gnu-nm --defined-only "$out/vmlinux" | awk 'NF == 3 {print $3}')
for name in kernelsu_init ksu_preinit_runner_start ksu_preinit_runner_end \
            susfs_init __initcall_bbg_initsecurity hm_key_type \
            __arm64_sys_close_range __arm64_sys_faccessat2 \
            bpf_sk_assign_proto bpf_skc_lookup_tcp_proto htab_map_lookup_and_delete_elem; do
    if ! grep -Eq "^${name}(\.[[:alnum:]_]+)*$" <<< "$symbols"; then
        printf 'Expected symbol missing from vmlinux: %s\n' "$name" >&2
        exit 1
    fi
done
test -s "$out/drivers/kernelsu/preinit/runner.elf"
test -s "$out/arch/arm64/boot/Image"

artifacts="$work/artifacts"
package="OnePlus-8T-KB2000-14.0.0.602-Module-ABI-test-AK3.zip"
mkdir -p "$artifacts"
"$root/scripts/package-ak3.sh" "$work/anykernel3" "$out/arch/arm64/boot/Image" "$artifacts/$package"
install -m 0644 "$out/.config" "$artifacts/kernel.config"
install -m 0644 "$work/source-revisions.json" "$artifacts/"
{
    printf 'defconfig=%s\n' "$defconfig"
    printf 'kernel_release=%s\n' "$(cat "$out/include/config/kernel.release")"
    printf 'builder=%s\n' "$(git -C "$root" rev-parse HEAD)"
    printf 'official_firmware_source=%s\n' "$(jq -er .kernel.firmware "$profile")"
    printf 'vendor_module_firmware=%s\n' 'KB2000_14.0.0.602(CN01C20P01)'
    printf 'vendor_module_certificate_sha256=%s\n' "$(sha256sum "$out/certs/x509_certificate_list" | cut -d ' ' -f 1)"
    printf 'vendor_module_export_versions=%s\n' "$(wc -l < "$module_versions")"
    printf 'mihomo=%s\n' "$(jq -er .mihomo.commit "$profile")"
    printf 'systemd_backport_target=%s\n' "$(jq -er .systemd_backports.systemd_versions "$profile")"
    printf 'ak3_payload=Image\n'
    clang --version
} > "$artifacts/build-info.txt"
(cd "$artifacts" && sha256sum "$package" kernel.config source-revisions.json build-info.txt > SHA256SUMS)
