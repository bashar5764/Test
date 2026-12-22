#!/usr/bin/env bash
set -euo pipefail

# On-device helper to repack /boot/boot-beryllium.img after pacman kernel updates
# and optionally flash it to the recovery partition for dual-boot.

PANEL="${1:-auto}"
FLASH="${2:-no}"

detect_running_panel() {
  if [[ -r /proc/device-tree/compatible ]]; then
    local compat
    compat="$(tr '\0' ' ' < /proc/device-tree/compatible)"
    if [[ "${compat}" == *"beryllium-ebbg"* ]]; then
      echo "ebbg"
      return 0
    elif [[ "${compat}" == *"beryllium-tianma"* ]] || [[ "${compat}" == *"xiaomi,beryllium"* ]]; then
      echo "tianma"
      return 0
    fi
  fi
  return 1
}

if [[ "${PANEL}" == "auto" ]]; then
  PANEL="$(detect_running_panel || true)"
  if [[ -z "${PANEL}" ]]; then
    echo "ERROR: Could not auto-detect panel from /proc/device-tree/compatible." >&2
    echo "Usage: $0 <tianma|ebbg> [--flash-recovery]" >&2
    exit 1
  fi
fi

KERNEL="/boot/Image-beryllium"
DTB="/boot/dtbs/qcom/sdm845-xiaomi-beryllium-${PANEL}.dtb"
INITRD="/boot/initramfs-linux-beryllium.img"
OUT_IMG="/boot/boot-${PANEL}.img"
MAX_BYTES=$((64 * 1024 * 1024))

for f in "${KERNEL}" "${DTB}" "${INITRD}"; do
  if [[ ! -f "${f}" ]]; then
    echo "ERROR: Required file missing: ${f}" >&2
    exit 1
  fi
done

MKBOOTIMG_BIN=""
if command -v mkbootimg >/dev/null 2>&1 && mkbootimg --help >/dev/null 2>&1; then
  MKBOOTIMG_BIN="mkbootimg"
elif [[ -x /usr/lib/beryllium/mkbootimg-v0.py ]]; then
  MKBOOTIMG_BIN="/usr/lib/beryllium/mkbootimg-v0.py"
else
  echo "ERROR: No working mkbootimg found." >&2
  exit 1
fi

TMPDIR="$(mktemp -d)"
trap 'rm -rf "${TMPDIR}"' EXIT

gzip -9 -c "${KERNEL}" > "${TMPDIR}/Image.gz"
cat "${TMPDIR}/Image.gz" "${DTB}" > "${TMPDIR}/Image.gz-dtb"

"${MKBOOTIMG_BIN}" \
  --kernel "${TMPDIR}/Image.gz-dtb" \
  --ramdisk "${INITRD}" \
  --base 0x00000000 \
  --kernel_offset 0x00008000 \
  --ramdisk_offset 0x01000000 \
  --tags_offset 0x00000100 \
  --pagesize 4096 \
  --header_version 0 \
  --os_version 12.0.0 \
  --os_patch_level 2026-12 \
  --cmdline "root=LABEL=ARCH_ROOT rw rootwait console=tty0 video=efifb:off pd_ignore_unused clk_ignore_unused" \
  -o "${OUT_IMG}"

SIZE="$(stat -c %s "${OUT_IMG}")"
if (( SIZE > MAX_BYTES )); then
  echo "ERROR: ${OUT_IMG} is ${SIZE} bytes, exceeding 64 MiB recovery partition limit!" >&2
  exit 1
fi

echo "Generated ${OUT_IMG} (${SIZE} bytes, panel=${PANEL})."

if [[ "${FLASH}" == "--flash-recovery" ]]; then
  REC_DEV="/dev/disk/by-partlabel/recovery"
  if [[ ! -b "${REC_DEV}" ]]; then
    echo "ERROR: Recovery block device ${REC_DEV} not found." >&2
    exit 1
  fi
  echo "Flashing ${OUT_IMG} to ${REC_DEV} (Android boot partition untouched)..."
  dd if="${OUT_IMG}" of="${REC_DEV}" bs=4M conv=fsync status=progress
  sync
  echo "Done. Reboot holding Vol-Up + Power to boot updated Arch Linux ARM kernel."
fi
