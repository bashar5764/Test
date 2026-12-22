#!/usr/bin/env bash
set -euo pipefail

# Read-only calculator & TWRP parted command generator for carving an internal
# UFS 'linux' partition out of Poco F1's 'userdata' partition for dual-boot.
# This script NEVER modifies your phone directly — it prints verified parted
# commands for you to review and run inside TWRP after backing up Android data.

USERDATA_START_GB="${1:-}"
USERDATA_END_GB="${2:-}"
LINUX_SIZE_GB="${3:-16}"

usage() {
  cat <<EOF
Usage: $0 <userdata-start-GB> <userdata-end-GB> [linux-size-GB]

Example (64 GB Poco F1 where userdata is 8.59GB .. 59.1GB, allocating 16 GB for Linux):
  $0 8.59 59.10 16

Before running this calculator, inspect your phone's exact UFS GPT table in TWRP:
  fastboot boot twrp-beryllium.img
  adb shell
  parted /dev/block/sda unit GB print

Note: Poco F1 UFS /dev/block/sda uses 4096-byte logical sectors.
      BACK UP ALL ANDROID DATA BEFORE MODIFYING GPT PARTITIONS!
EOF
}

if [[ -z "${USERDATA_START_GB}" || -z "${USERDATA_END_GB}" ]]; then
  usage
  exit 1
fi

python3 - "${USERDATA_START_GB}" "${USERDATA_END_GB}" "${LINUX_SIZE_GB}" <<'PY'
import sys

start = float(sys.argv[1])
end = float(sys.argv[2])
linux_gb = float(sys.argv[3])

total = end - start
if total <= linux_gb + 8.0:
    print(f"ERROR: userdata ({total:.2f} GB) is too small to safely carve {linux_gb:.2f} GB while keeping >= 8 GB for Android.", file=sys.stderr)
    sys.exit(1)

split_point = end - linux_gb
print("=== Xiaomi Poco F1 (beryllium) UFS Dual-Boot Partition Plan ===")
print(f"Original userdata : {start:.2f}GB -> {end:.2f}GB ({total:.2f} GB)")
print(f"New Android data  : {start:.2f}GB -> {split_point:.2f}GB ({split_point - start:.2f} GB)")
print(f"New Linux rootfs  : {split_point:.2f}GB -> {end:.2f}GB ({linux_gb:.2f} GB)")
print()
print("Run these commands inside TWRP (`adb shell`) ONLY AFTER backing up Android:")
print("  # 1. Verify userdata partition number (usually 21 on Poco F1 /dev/block/sda)")
print("  parted /dev/block/sda unit GB print")
print()
print("  # 2. Replace <N> with your userdata partition number and <N+1> with next free number:")
print("  parted /dev/block/sda rm <N>")
print(f"  parted /dev/block/sda mkpart userdata ext4 {start:.2f}GB {split_point:.2f}GB")
print(f"  parted /dev/block/sda mkpart linux ext4 {split_point:.2f}GB {end:.2f}GB")
print("  parted /dev/block/sda name <N> userdata")
print("  parted /dev/block/sda name <N+1> linux")
print("  parted /dev/block/sda unit GB print")
print()
print("  # 3. Format the new Android userdata partition in TWRP (Wipe -> Format Data)")
print("  # 4. Reboot to fastboot and flash Arch Linux ARM:")
print("  ./scripts/flash-device.sh --panel <tianma|ebbg> --ufs-partition linux")
PY
