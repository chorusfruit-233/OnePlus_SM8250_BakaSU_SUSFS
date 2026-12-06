#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ak3_source=${1:?Usage: scripts/package-ak3.sh ANYKERNEL3 IMAGE OUTPUT_ZIP}
kernel_image=${2:?Kernel Image path is required}
output_zip=$(realpath -m "${3:?Output ZIP path is required}")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

test -s "$ak3_source/LICENSE"
test -d "$ak3_source/META-INF"
test -d "$ak3_source/tools"
test -s "$kernel_image"
if [[ $(od -An -tx1 -j56 -N4 "$kernel_image" | tr -d ' \n') != 41524d64 ]]; then
    echo 'AnyKernel3 requires an uncompressed ARM64 Image' >&2
    exit 1
fi

mkdir "$stage/payload"
cp -a "$ak3_source/META-INF" "$ak3_source/tools" "$stage/payload/"
install -m 0644 "$ak3_source/LICENSE" "$stage/payload/LICENSE"
install -m 0755 "$root/ak3/anykernel.sh" "$stage/payload/anykernel.sh"
install -m 0644 "$kernel_image" "$stage/payload/Image"
(cd "$stage/payload" && zip -qr "$stage/anykernel.zip" .)
unzip -tq "$stage/anykernel.zip"
mv -f "$stage/anykernel.zip" "$output_zip"
