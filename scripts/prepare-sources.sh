#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
config="$root/configs/sm8250.json"
work=${1:?Usage: scripts/prepare-sources.sh WORK_DIRECTORY}
mkdir -p "$work"
work=$(cd "$work" && pwd)
kernel="$work/kernel/msm-4.19"

read_config() {
    jq -er "$1" "$config"
}

fetch_source() {
    local component=$1 checkout=$2 repository revision
    repository=$(read_config ".$component.repository")
    revision=$(read_config ".$component.commit")
    if [[ -e "$checkout" ]]; then
        printf 'Source checkout already exists: %s\n' "$checkout" >&2
        return 1
    fi
    git init -q "$checkout"
    git -C "$checkout" remote add origin "$repository"
    git -C "$checkout" fetch --depth=1 origin "$revision"
    git -C "$checkout" checkout --detach "$revision"
    test "$(git -C "$checkout" rev-parse HEAD)" = "$revision"
}

apply_patch() {
    local checkout=$1 patch=$2
    shift 2
    git -C "$checkout" apply --check "$@" "$root/patches/$patch"
    git -C "$checkout" apply --whitespace=nowarn "$@" "$root/patches/$patch"
}

commit_adaptation() {
    local checkout=$1 message=$2 date
    shift 2
    date=$(git -C "$checkout" show -s --format=%aI HEAD)
    git -C "$checkout" add -- "$@"
    GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" \
        git -C "$checkout" -c user.name="SM8250 Kernel Builder" \
            -c user.email="kernel-builder@localhost" commit -q -m "$message"
}

fetch_source kernel "$kernel"
fetch_source kernel_modules "$work/official-modules"
apply_patch "$work/official-modules" oneplus-modules-4.19.patch
commit_adaptation "$work/official-modules" 'Adapt OnePlus vendor driver prototypes' .
# OnePlus publishes the two halves of this kernel with Android tree paths.
ln -s official-modules/vendor "$work/vendor"
cp -a "$work/official-modules/kernel/msm-4.19/techpack/." "$kernel/techpack/"
fetch_source anykernel3 "$work/anykernel3"

# The control uses the same build fixes and network types as the full kernel.
apply_patch "$kernel" sm8250-integration.patch \
    --include=OplusKernelEnvConfig.mk \
    --include=arch/arm64/kernel/vmlinux.lds.S
apply_patch "$kernel" kb2000-stock-module-abi.patch \
    --include=include/net/dst_ops.h --include=include/net/sock.h \
    --include=net/ipv4/route.c --include=net/ipv6/route.c \
    --include=net/decnet/dn_route.c --include=net/xfrm/xfrm_policy.c
commit_adaptation "$kernel" 'Prepare the official OnePlus boot control' .

jq -n \
    --arg kernel "$(git -C "$kernel" rev-parse HEAD)" \
    --arg kernel_modules "$(git -C "$work/official-modules" rev-parse HEAD)" \
    --slurpfile sources "$config" \
    '{sources: ($sources[0] | {kernel, kernel_modules, anykernel3, clang}),
      prepared: {kernel: $kernel, kernel_modules: $kernel_modules}}' \
    > "$work/source-revisions.json"
