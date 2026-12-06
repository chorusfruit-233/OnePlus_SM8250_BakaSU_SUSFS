#!/usr/bin/env python3
"""Repack synthetic boot v2 images with the pinned AnyKernel3 tools."""

import argparse
import gzip
import os
from pathlib import Path
import re
import shlex
import shutil
import struct
import subprocess
import tempfile


def run(command, directory, env=None):
    result = subprocess.run(command, cwd=directory, env=env, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)


def align(data, size):
    return data + bytes(-len(data) % size)


def dtb(compatible):
    value = compatible.encode() + b"\0"
    strings = b"compatible\0#address-cells\0#size-cells\0"
    tree = (struct.pack(">I4sIII", 1, bytes(4), 3, len(value), 0) + align(value, 4)
            + struct.pack(">IIIIIIIIII", 3, 4, 11, 2, 3, 4, 26, 2, 2, 9))
    header = struct.pack(">10I", 0xd00dfeed, 56 + len(tree) + len(strings),
                         56, 56 + len(tree), 40, 17, 16, 0, len(strings), len(tree))
    return header + bytes(16) + tree + strings


def boot_image(kernel, ramdisk, device_tree):
    header = struct.pack("<8s10I16s512s32s1024sIQIIQ", b"ANDROID!", len(kernel),
                         0x80008000, len(ramdisk), 0x81000000, 0, 0, 0x80000100,
                         4096, 2, 0, b"kebab", b"fixture=preserve", bytes(32),
                         bytes(1024), 0, 0, 1660, len(device_tree), 0x81f00000)
    image = b"".join(align(part, 4096) for part in (header, kernel, ramdisk, device_tree))
    return image + bytes(256 * 1024 - len(image))


def cpio_symlink():
    def entry(name, data, mode):
        name += b"\0"
        fields = (1, mode, 1000, 2000, 1, 123456, len(data), 0, 0, 0, 0, len(name), 0)
        header = b"070701" + b"".join(f"{field:08x}".encode() for field in fields)
        return align(header + name, 4) + align(data, 4)

    return entry(b"init", b"system/bin/init", 0o120777) + entry(b"TRAILER!!!", b"", 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("anykernel", type=Path, help="pinned AnyKernel3 checkout")
    args = parser.parse_args()
    builder = Path(__file__).resolve().parents[1]
    source = args.anykernel.resolve()
    emulator = os.environ.get("QEMU_ARM") or shutil.which("qemu-arm")
    if not emulator:
        parser.error("qemu-arm is required")
    magiskboot = [emulator, str(source / "tools/magiskboot")]
    core = (source / "tools/ak3-core.sh").read_text()
    # Restrict flash operations to copies of the synthetic images.
    mocks = r"""
setup_ak() { BLOCK=$AKHOME/partition.img; CUSTOMDD=bs=1048576; }
blockdev() { return 0; }
dd() {
  case " $* " in *" if=/dev/zero "*) return 0;; esac
  command dd "$@";
}
unpack_ramdisk() { echo 'Unexpected ramdisk extraction' >&2; exit 1; }
repack_ramdisk() { echo 'Unexpected ramdisk rebuild' >&2; exit 1; }
setup_ak;
"""
    core, substitutions = re.subn(r"\nsetup_ak;\s*$", lambda _: "\n" + mocks, core)
    assert substitutions == 1, "AK3 setup entry point changed"
    archive = cpio_symlink()
    device_tree = dtb("fixture,boot-device-tree")
    appended_tree = dtb("fixture,appended-device-tree")
    # The payload is always a raw ARM64 Image. AK3 should reuse the ROM layout.
    replacement = bytes(56) + b"ARM\x64" + bytes(4) + b"replacement kernel" * 100

    with tempfile.TemporaryDirectory(prefix="sm8250-ak3-") as temp:
        for compression in ("raw", "gzip", "lz4_legacy"):
            work = Path(temp) / compression
            tools = work / "tools"
            tools.mkdir(parents=True)
            (tools / "ak3-core.sh").write_text(core)
            wrapper = tools / "magiskboot"
            wrapper.write_text("#!/bin/sh\nexec " + shlex.join(magiskboot) + ' "$@"\n')
            wrapper.chmod(0o755)
            (work / "Image").write_bytes(replacement)
            shutil.copyfile(builder / "ak3/anykernel.sh", work / "anykernel.sh")
            original_kernel = b"original kernel" * 100
            extra = b""
            if compression == "gzip":
                original_kernel = gzip.compress(original_kernel)
                extra = appended_tree
            elif compression == "lz4_legacy":
                (work / "original").write_bytes(original_kernel)
                run([*magiskboot, "compress=lz4_legacy", "original", "kernel.lz4"], work)
                original_kernel = (work / "kernel.lz4").read_bytes()
            original = boot_image(original_kernel + extra, gzip.compress(archive), device_tree)
            (work / "partition.img").write_bytes(original)
            environment = dict(os.environ, AKHOME=str(work), OUTFD="1",
                               PATH=str(tools) + os.pathsep + os.environ["PATH"])
            run(["bash", "anykernel.sh"], work, environment)
            rebuilt = (work / "partition.img").read_bytes()
            assert rebuilt != original
            assert struct.unpack_from("<I", rebuilt, 40)[0] == 2
            assert rebuilt[64:576] == original[64:576], "kernel cmdline changed"
            if compression != "raw":
                assert rebuilt[4096:4098] == original_kernel[:2], "kernel compression changed"
            verify = work / "verify"
            verify.mkdir()
            run([*magiskboot, "unpack", "../partition.img"], verify)
            assert (verify / "kernel").read_bytes() == replacement
            assert (verify / "ramdisk.cpio").read_bytes() == archive
            assert (verify / "dtb").read_bytes() == device_tree
            if extra:
                assert (verify / "kernel_dtb").read_bytes() == extra
            print(f"PASS: boot v2 {compression}, kernel replaced and ramdisk/DTB preserved")


if __name__ == "__main__":
    main()
