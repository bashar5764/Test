#!/usr/bin/env python3
"""Verify Android boot.img v0 header geometry for Xiaomi Poco F1 (beryllium ABL)."""

import gzip
import io
import os
import struct
import subprocess
import sys
import tempfile

ANDROID_MAGIC = b"ANDROID!"
FDT_MAGIC = b"\xd0\x0d\xfe\xed"
MAX_RECOVERY_BYTES = 64 * 1024 * 1024

EXPECTED = {
    "kernel_addr": 0x00008000,
    "ramdisk_addr": 0x01000000,
    "tags_addr": 0x00000100,
    "page_size": 4096,
    "header_version": 0,
}


def verify_bootimg(path: str) -> None:
    if not os.path.isfile(path):
        raise AssertionError(f"Boot image not found: {path}")

    size = os.path.getsize(path)
    if size > MAX_RECOVERY_BYTES:
        raise AssertionError(
            f"{path}: size {size} exceeds 64 MiB recovery partition limit ({MAX_RECOVERY_BYTES})"
        )

    with open(path, "rb") as f:
        header = f.read(4096)

    if len(header) < 1632:
        raise AssertionError(f"{path}: truncated boot image header ({len(header)} bytes)")

    magic = header[0:8]
    if magic != ANDROID_MAGIC:
        raise AssertionError(f"{path}: invalid magic {magic!r}, expected {ANDROID_MAGIC!r}")

    (
        kernel_size,
        kernel_addr,
        ramdisk_size,
        ramdisk_addr,
        _second_size,
        _second_addr,
        tags_addr,
        page_size,
        header_version,
        _os_version,
    ) = struct.unpack("<10I", header[8:48])

    cmdline = header[64 : 64 + 512].split(b"\x00", 1)[0].decode("ascii", errors="replace")

    checks = {
        "kernel_addr": kernel_addr,
        "ramdisk_addr": ramdisk_addr,
        "tags_addr": tags_addr,
        "page_size": page_size,
        "header_version": header_version,
    }
    for key, actual in checks.items():
        expected = EXPECTED[key]
        if actual != expected:
            raise AssertionError(
                f"{path}: {key} mismatch: got 0x{actual:x} ({actual}), expected 0x{expected:x} ({expected})"
            )

    if kernel_size == 0:
        raise AssertionError(f"{path}: kernel_size is 0")
    if ramdisk_size == 0:
        raise AssertionError(f"{path}: ramdisk_size is 0")
    if "root=LABEL=ARCH_ROOT" not in cmdline:
        raise AssertionError(f"{path}: cmdline missing 'root=LABEL=ARCH_ROOT': {cmdline!r}")

    # Verify kernel payload is gzipped Image followed by appended FDT DTB (0xd00dfeed)
    with open(path, "rb") as f:
        f.seek(page_size)
        kernel_blob = f.read(kernel_size)

    if not kernel_blob.startswith(b"\x1f\x8b"):
        raise AssertionError(f"{path}: kernel payload does not start with gzip magic")

    # Decompress gzip stream cleanly and check trailing appended DTB magic
    fdt_pos = kernel_blob.rfind(FDT_MAGIC)
    if fdt_pos <= 0:
        raise AssertionError(f"{path}: appended FDT DTB magic (0xd00dfeed) not found in kernel payload")

    with gzip.GzipFile(fileobj=io.BytesIO(kernel_blob[:fdt_pos]), mode="rb") as gz:
        decompressed = gz.read(64)
        if not decompressed:
            raise AssertionError(f"{path}: gzipped kernel payload decompressed to empty")

    print(
        f"[PASS] {path}: size={size}B, v{header_version}, page={page_size}, "
        f"k=0x{kernel_addr:x}, rd=0x{ramdisk_addr:x}, tags=0x{tags_addr:x}, "
        f"dtb_offset={fdt_pos}, cmdline='{cmdline}'"
    )


def run_synthetic_test() -> None:
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    build_bootimg = os.path.join(repo_root, "scripts", "build-bootimg.sh")

    with tempfile.TemporaryDirectory() as tmp:
        fake_kernel = os.path.join(tmp, "Image")
        with open(fake_kernel, "wb") as f:
            f.write(b"ARM64_TEST_KERNEL_IMAGE" * 512)

        for panel in ("tianma", "ebbg"):
            dtb_path = os.path.join(tmp, f"sdm845-xiaomi-beryllium-{panel}.dtb")
            # Minimal valid FDT header magic + dummy payload
            with open(dtb_path, "wb") as f:
                f.write(FDT_MAGIC + struct.pack(">I", 64) + (b"\x00" * 56))

        out_dir = os.path.join(tmp, "out")
        subprocess.run(
            [
                build_bootimg,
                "--kernel",
                fake_kernel,
                "--dtb-dir",
                tmp,
                "--minimal-initramfs",
                "--out-dir",
                out_dir,
            ],
            check=True,
        )

        verify_bootimg(os.path.join(out_dir, "boot-tianma.img"))
        verify_bootimg(os.path.join(out_dir, "boot-ebbg.img"))


def main() -> int:
    args = sys.argv[1:]
    if not args or args == ["--synthetic"]:
        run_synthetic_test()
        return 0

    for img_path in args:
        verify_bootimg(img_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
