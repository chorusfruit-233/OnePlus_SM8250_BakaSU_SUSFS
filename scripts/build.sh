#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=${1:?Usage: scripts/build.sh WORK_DIRECTORY}
work=$(cd "$work" && pwd)
kernel="$work/kernel/msm-4.19"
out="$work/out"
profile="$root/configs/sm8250.json"
defconfig=$(jq -er .kernel.defconfig "$profile")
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
install -D -m 0644 "$module_certificate" "$out/$trusted_keys"
# Match the stock configuration used for the vendor module ABI.
"$kernel/scripts/config" --file "$out/.config" \
    --disable CONFIG_DEBUG_FS --disable CONFIG_COMPAT_VDSO \
    --set-str CONFIG_SYSTEM_TRUSTED_KEYS "$trusted_keys"
kernel_make olddefconfig

for option in ARM64 ARCH_KONA DEFAULT_SECURITY_SELINUX BUILD_ARM64_UNCOMPRESSED_KERNEL \
              MODULE_SIG_FORCE MODVERSIONS; do
    if ! grep -qx "CONFIG_${option}=y" "$out/.config"; then
        printf 'Required built-in option missing: CONFIG_%s\n' "$option" >&2
        exit 1
    fi
done
kernel_make headers_install INSTALL_HDR_PATH="$out/usr"
# Generate the headers shared with SELinux before building vendor drivers.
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

test -s "$out/arch/arm64/boot/Image"

artifacts="$work/artifacts"
package="OnePlus-8T-KB2000-14.0.0.602-Boot-Control-AK3.zip"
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
    printf 'build_profile=boot-control\n'
    printf 'ak3_payload=Image\n'
    clang --version
} > "$artifacts/build-info.txt"
(cd "$artifacts" && sha256sum "$package" kernel.config source-revisions.json build-info.txt > SHA256SUMS)
