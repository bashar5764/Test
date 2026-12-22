#!/usr/bin/env bash
set -euo pipefail

# Safe flashing helper for Xiaomi Poco F1 (beryllium) recovery-partition dual-boot.
# Always verifies fastboot product == "beryllium" and NEVER touches Android's boot partition.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

PANEL=""
ACTION=""
SD_DEV=""
UFS_PART=""
ROOTFS_IMG=""

usage() {
  cat <<EOF
Usage: $0 --panel <tianma|ebbg> <action> [options]

Actions (choose one):
  --test-boot                  Non-destructive test: 'fastboot boot out/boot-<panel>.img' (flashes NOTHING)
  --recovery-only              Flash out/boot-<panel>.img to recovery slot (Android boot untouched)
  --sdcard <block-dev>         Write rootfs to microSD partition (e.g. /dev/sdX1) + flash recovery slot
  --ufs-partition <part-name>  Flash sparse rootfs to carved UFS partition + flash recovery slot

Options:
  --panel <tianma|ebbg>        Required: Poco F1 display panel variant (run scripts/detect-panel.sh)
  --rootfs <path>              Path to rootfs image (default: out/archlinuxarm-beryllium-\${UI}.img)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --panel) PANEL="$2"; shift 2 ;;
    --test-boot) ACTION="test-boot"; shift ;;
    --recovery-only) ACTION="recovery-only"; shift ;;
    --sdcard) ACTION="sdcard"; SD_DEV="$2"; shift 2 ;;
    --ufs-partition) ACTION="ufs"; UFS_PART="$2"; shift 2 ;;
    --rootfs) ROOTFS_IMG="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ "${PANEL}" == "tianma" || "${PANEL}" == "ebbg" ]] || die "--panel must be 'tianma' or 'ebbg'."
[[ -n "${ACTION}" ]] || { usage; exit 1; }

BOOT_IMG="${OUT_DIR}/boot-${PANEL}.img"
[[ -f "${BOOT_IMG}" ]] || die "Boot image not found: ${BOOT_IMG}"

verify_beryllium_fastboot() {
  require_cmd fastboot
  local product
  product="$(fastboot getvar product 2>&1 | awk -F': ' '/product:/{print $2}' | tr -d '\r\n' || true)"
  if [[ "${product}" != "beryllium" ]]; then
    die "Connected fastboot device is '${product:-unknown}', NOT 'beryllium'. Aborting for safety."
  fi
  log "Verified fastboot target device: beryllium"
}

case "${ACTION}" in
  test-boot)
    verify_beryllium_fastboot
    log "Non-destructively booting ${BOOT_IMG} via fastboot boot..."
    fastboot boot "${BOOT_IMG}"
    ;;

  recovery-only)
    verify_beryllium_fastboot
    log "Flashing ${BOOT_IMG} to 'recovery' partition (Android 'boot' partition is NOT modified)..."
    fastboot flash recovery "${BOOT_IMG}"
    log "Done! Power on normally for Android, or hold Vol-Up + Power for Arch Linux ARM."
    ;;

  sdcard)
    [[ -b "${SD_DEV}" ]] || die "Block device not found: ${SD_DEV}"
    ROOTFS_IMG="${ROOTFS_IMG:-${OUT_DIR}/archlinuxarm-beryllium-${UI}.img}"
    [[ -f "${ROOTFS_IMG}" ]] || die "Rootfs image not found: ${ROOTFS_IMG}"

    # Safety check: refuse to overwrite host root disk
    if findmnt -n -o SOURCE / | grep -q "^${SD_DEV}"; then
      die "Refusing to write to host root filesystem device ${SD_DEV}!"
    fi

    echo "About to write ${ROOTFS_IMG} to ${SD_DEV} (ALL DATA ON ${SD_DEV} WILL BE ERASED)."
    read -r -p "Type YES to continue: " confirm
    [[ "${confirm}" == "YES" ]] || die "Aborted by user."

    log "Unmounting ${SD_DEV} if mounted..."
    umount "${SD_DEV}" 2>/dev/null || true
    log "Writing rootfs image to ${SD_DEV}..."
    dd if="${ROOTFS_IMG}" of="${SD_DEV}" bs=4M conv=fsync status=progress
    sync

    verify_beryllium_fastboot
    log "Flashing ${BOOT_IMG} to 'recovery' partition..."
    fastboot flash recovery "${BOOT_IMG}"
    log "Done! Insert the microSD card into your Poco F1 and hold Vol-Up + Power to boot Arch Linux ARM."
    ;;

  ufs)
    [[ -n "${UFS_PART}" ]] || die "--ufs-partition requires a partition name (e.g. linux)."
    case "${UFS_PART}" in
      boot|system|vendor|modem|persist|userdata|xbl|abl|tz)
        die "Refusing to flash Linux rootfs onto critical Android partition '${UFS_PART}'!"
        ;;
    esac
    ROOTFS_IMG="${ROOTFS_IMG:-${OUT_DIR}/archlinuxarm-beryllium-${UI}.simg}"
    [[ -f "${ROOTFS_IMG}" ]] || die "Sparse rootfs image not found: ${ROOTFS_IMG}"

    verify_beryllium_fastboot
    echo "About to flash ${ROOTFS_IMG} to UFS partition '${UFS_PART}' and ${BOOT_IMG} to 'recovery'."
    read -r -p "Type YES to continue: " confirm
    [[ "${confirm}" == "YES" ]] || die "Aborted by user."

    fastboot flash "${UFS_PART}" "${ROOTFS_IMG}"
    fastboot flash recovery "${BOOT_IMG}"
    log "Done! Hold Vol-Up + Power to boot Arch Linux ARM, or normal Power for Android."
    ;;
esac
