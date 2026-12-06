#!/usr/bin/env bash
set -euo pipefail

destination=${1:?Usage: scripts/install-pahole.sh TOOL_DIRECTORY}
mkdir -p "$destination/bin"
destination=$(cd "$destination" && pwd)

extract_package() {
    local path=$1 digest=$2 package="$destination/${1##*/}"
    curl -fsSL --retry 3 "https://deb.debian.org/debian/pool/main/$path" -o "$package"
    printf '%s  %s\n' "$digest" "$package" | sha256sum --check --status
    dpkg-deb -x "$package" "$destination"
}

# Keep pahole's libbpf alongside it and out of the kernel build's other tools.
extract_package libb/libbpf/libbpf1_1.5.0-3_amd64.deb \
    04c96ead3024888d80d08c8d08cc8cf4589f4614627acc69519f87ffb5adc1c2
extract_package d/dwarves/pahole_1.30-1_amd64.deb \
    08b8b559ab1707dc146880d329f1e96f011788a18d6d3dc7159accd488ae2712

cat > "$destination/bin/pahole" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export LD_LIBRARY_PATH="$root/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$root/usr/bin/pahole" "$@"
WRAPPER
chmod +x "$destination/bin/pahole"
"$destination/bin/pahole" --btf_features=var,float --version
