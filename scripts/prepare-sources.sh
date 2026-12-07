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
    local component=$1 checkout=$2 depth=$3 repository revision
    repository=$(read_config ".$component.repository")
    revision=$(read_config ".$component.commit")
    if [[ -e "$checkout" ]]; then
        printf 'Source checkout already exists: %s\n' "$checkout" >&2
        return 1
    fi
    if [[ "$depth" == shallow ]]; then
        git init -q "$checkout"
        git -C "$checkout" remote add origin "$repository"
        git -C "$checkout" fetch --depth=1 origin "$revision"
    else
        # BakaSU derives its driver version from Git history and annotated tags.
        git clone --no-checkout "$repository" "$checkout"
        git -C "$checkout" cat-file -e "$revision^{commit}" ||
            git -C "$checkout" fetch origin "$revision"
    fi
    git -C "$checkout" checkout --detach "$revision"
    test "$(git -C "$checkout" rev-parse HEAD)" = "$revision"
}

apply_patch() {
    local checkout=$1 patch=$2
    git -C "$checkout" apply --check "$root/patches/$patch"
    git -C "$checkout" apply --whitespace=nowarn "$root/patches/$patch"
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

fetch_source kernel "$kernel" shallow
fetch_source kernel_modules "$work/official-modules" shallow
apply_patch "$work/official-modules" oneplus-modules-4.19.patch
commit_adaptation "$work/official-modules" 'Adapt OnePlus vendor driver prototypes' .
# OnePlus publishes the two halves of this kernel with Android tree paths.
ln -s official-modules/vendor "$work/vendor"
cp -a "$work/official-modules/kernel/msm-4.19/techpack/." "$kernel/techpack/"
fetch_source bakasu "$kernel/KernelSU" full
fetch_source baseband_guard "$kernel/Baseband-guard" full
fetch_source hybridmount "$work/hybridmount" shallow
fetch_source anykernel3 "$work/anykernel3" shallow

apply_patch "$kernel/KernelSU" bakasu-compat.patch
commit_adaptation "$kernel/KernelSU" 'Adapt BakaSU for OnePlus SM8250' kernel
apply_patch "$kernel/Baseband-guard" bbg-4.19.patch
commit_adaptation "$kernel/Baseband-guard" 'Register Baseband Guard with legacy SELinux' baseband_guard.c
ln -s ../KernelSU/kernel "$kernel/drivers/kernelsu"
ln -s ../Baseband-guard "$kernel/security/baseband-guard"
hybrid_path=$(read_config .hybridmount.path)
mkdir "$kernel/fs/hybridmount"
cp -a "$work/hybridmount/$hybrid_path/." "$kernel/fs/hybridmount/"

apply_patch "$kernel" "$(read_config .mihomo.patch)"
apply_patch "$kernel" susfs-4.19.patch
apply_patch "$kernel" sm8250-integration.patch
apply_patch "$kernel" hybridmount-4.19.patch
apply_patch "$kernel" "$(read_config .systemd_backports.patch)"
apply_patch "$kernel" kb2000-stock-module-abi.patch

# Keep nested sources out of the prepared kernel's tree. Their upstream and
# prepared SHAs are recorded separately in source-revisions.json.
printf '\n/KernelSU/\n/Baseband-guard/\n' >> "$kernel/.git/info/exclude"
commit_adaptation "$kernel" 'Integrate the SM8250 kernel components' .

jq -n \
    --arg kernel "$(git -C "$kernel" rev-parse HEAD)" \
    --arg kernel_modules "$(git -C "$work/official-modules" rev-parse HEAD)" \
    --arg bakasu "$(git -C "$kernel/KernelSU" rev-parse HEAD)" \
    --arg bbg "$(git -C "$kernel/Baseband-guard" rev-parse HEAD)" \
    --slurpfile sources "$config" \
    '{sources: $sources[0], prepared: {kernel: $kernel, kernel_modules: $kernel_modules, bakasu: $bakasu, baseband_guard: $bbg}}' \
    > "$work/source-revisions.json"
