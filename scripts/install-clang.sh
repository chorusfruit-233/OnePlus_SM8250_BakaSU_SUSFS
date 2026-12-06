#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
config="$root/configs/sm8250.json"
destination=${1:?Usage: scripts/install-clang.sh TOOLCHAIN_DIRECTORY}
repository=$(jq -er .clang.repository "$config")
revision=$(jq -er .clang.commit "$config")
path=$(jq -er .clang.path "$config")
mkdir -p "$destination"
curl -fsSL --retry 3 "$repository/+archive/$revision/$path.tar.gz" |
    tar -xz -C "$destination" bin lib64 AndroidVersion.txt
"$destination/bin/clang" --version
