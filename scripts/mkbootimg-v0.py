#!/usr/bin/env python3
"""Self-contained AOSP Android Boot Image Header v0 packer for Xiaomi Poco F1 (beryllium).

Provides a zero-dependency implementation of `mkbootimg` header v0 (avoiding the broken
Ubuntu 24.04 `mkbootimg` package missing the `gki` Python module) with exact AOSP v0
header layout, SHA-1 ID digest, os_version/os_patch_level encoding, and page alignment.
"""

import argparse
import hashlib
import struct
import sys

BOOT_MAGIC = b"ANDROID!"
BOOT_NAME_SIZE = 16
BOOT_ARGS_SIZE = 512
BOOT_EXTRA_ARGS_SIZE = 1024


def parse_int(val: str) -> int:
    return int(val, 0)


def encode_os_version(version_str: str) -> int:
    if not version_str:
        return 0
    parts = [int(p) for p in version_str.split(".")]
    while len(parts) < 3:
        parts.append(0)
    a, b, c = parts[0], parts[1], parts[2]
    if not (0 <= a < 128 and 0 <= b < 128 and 0 <= c < 128):
        raise ValueError(f"Invalid os_version: {version_str}")
    return (a << 14) | (b << 7) | c


def encode_os_patch_level(patch_str: str) -> int:
    if not patch_str:
        return 0
    parts = patch_str.split("-")
    if len(parts) < 2:
        raise ValueError(f"Invalid os_patch_level (expected YYYY-MM): {patch_str}")
    year = int(parts[0]) - 2000
    month = int(parts[1])
    if not (0 <= year < 128 and 1 <= month <= 12):
        raise ValueError(f"Invalid os_patch_level: {patch_str}")
    return (year << 4) | month


def pad_to_page(data: bytes, page_size: int) -> bytes:
    rem = len(data) % page_size
    if rem == 0:
        return data
    return data + (b"\x00" * (page_size - rem))


def main() -> int:
    parser = argparse.ArgumentParser(description="Pack an AOSP header v0 Android boot image")
    parser.add_argument("--kernel", required=True)
    parser.add_argument("--ramdisk", required=True)
    parser.add_argument("--second", default=None)
    parser.add_argument("--base", type=parse_int, default=0x10000000)
    parser.add_argument("--kernel_offset", type=parse_int, default=0x00008000)
    parser.add_argument("--ramdisk_offset", type=parse_int, default=0x01000000)
    parser.add_argument("--second_offset", type=parse_int, default=0x00F00000)
    parser.add_argument("--tags_offset", type=parse_int, default=0x00000100)
    parser.add_argument("--pagesize", type=parse_int, default=4096)
    parser.add_argument("--header_version", type=parse_int, default=0)
    parser.add_argument("--os_version", default="")
    parser.add_argument("--os_patch_level", default="")
    parser.add_argument("--board", default="")
    parser.add_argument("--cmdline", default="")
    parser.add_argument("-o", "--output", required=True)
    args = parser.parse_args()

    if args.header_version != 0:
        raise ValueError("mkbootimg-v0.py only supports --header_version 0 (required by beryllium ABL)")

    with open(args.kernel, "rb") as f:
        kernel_data = f.read()
    with open(args.ramdisk, "rb") as f:
        ramdisk_data = f.read()
    second_data = b""
    if args.second:
        with open(args.second, "rb") as f:
            second_data = f.read()

    kernel_addr = args.base + args.kernel_offset
    ramdisk_addr = args.base + args.ramdisk_offset
    second_addr = args.base + args.second_offset
    tags_addr = args.base + args.tags_offset

    os_ver_word = (encode_os_version(args.os_version) << 11) | encode_os_patch_level(args.os_patch_level)

    board_bytes = args.board.encode("ascii")
    if len(board_bytes) >= BOOT_NAME_SIZE:
        raise ValueError("board name too long")
    board_bytes = board_bytes.ljust(BOOT_NAME_SIZE, b"\x00")

    cmdline_bytes = args.cmdline.encode("ascii")
    if len(cmdline_bytes) >= BOOT_ARGS_SIZE + BOOT_EXTRA_ARGS_SIZE:
        raise ValueError("cmdline too long")
    cmdline_main = cmdline_bytes[: BOOT_ARGS_SIZE - 1].ljust(BOOT_ARGS_SIZE, b"\x00")
    cmdline_extra = cmdline_bytes[BOOT_ARGS_SIZE - 1 :].ljust(BOOT_EXTRA_ARGS_SIZE, b"\x00")

    # Standard AOSP v0 SHA-1 ID digest
    sha = hashlib.sha1()
    sha.update(kernel_data)
    sha.update(struct.pack("<I", len(kernel_data)))
    sha.update(ramdisk_data)
    sha.update(struct.pack("<I", len(ramdisk_data)))
    sha.update(second_data)
    sha.update(struct.pack("<I", len(second_data)))
    digest = sha.digest().ljust(32, b"\x00")

    header = bytearray()
    header += BOOT_MAGIC
    header += struct.pack(
        "<10I",
        len(kernel_data),
        kernel_addr,
        len(ramdisk_data),
        ramdisk_addr,
        len(second_data),
        second_addr,
        tags_addr,
        args.pagesize,
        0,  # header_version = 0
        os_ver_word,
    )
    header += board_bytes
    header += cmdline_main
    header += digest
    header += cmdline_extra

    out = bytearray()
    out += pad_to_page(bytes(header), args.pagesize)
    out += pad_to_page(kernel_data, args.pagesize)
    out += pad_to_page(ramdisk_data, args.pagesize)
    if second_data:
        out += pad_to_page(second_data, args.pagesize)

    with open(args.output, "wb") as f:
        f.write(out)

    return 0


if __name__ == "__main__":
    sys.exit(main())
