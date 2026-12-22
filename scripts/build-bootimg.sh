#!/usr/bin/env bash
set -euo pipefail

# Builds Android boot images (boot-tianma.img and boot-ebbg.img) matching the
# exact Qualcomm ABL v0 geometry required by the Xiaomi Poco F1 recovery/boot slots.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

KERNEL_IMAGE="${BUILD_DIR}/kernel-out/Image"
DTB_DIR="${BUILD_DIR}/kernel-out"
INITRAMFS="${BUILD_DIR}/kernel-out/initramfs-linux-beryllium.img"
PANELS="tianma ebbg"
ALLOW_MINIMAL_INITRAMFS="no"
MAX_RECOVERY_BYTES=$((64 * 1024 * 1024))

usage() {
  cat <<EOF
Usage: $0 [options]
  --kernel <path>           Path to arm64 Image (default: build/kernel-out/Image)
  --dtb-dir <dir>           Directory containing sdm845-xiaomi-beryllium-{tianma,ebbg}.dtb
  --initramfs <path>        Path to initramfs cpio image
  --minimal-initramfs       Generate a minimal placeholder cpio initramfs if none exists
  --panels "<list>"         Space-separated panel list (default: "tianma ebbg")
  --out-dir <dir>           Output directory (default: out/)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kernel) KERNEL_IMAGE="$2"; shift 2 ;;
    --dtb-dir) DTB_DIR="$2"; shift 2 ;;
    --initramfs) INITRAMFS="$2"; shift 2 ;;
    --minimal-initramfs) ALLOW_MINIMAL_INITRAMFS="yes"; shift ;;
    --panels) PANELS="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

# Locate working mkbootimg (Ubuntu 24.04's packaged mkbootimg may fail with missing 'gki' module)
MKBOOTIMG_BIN=""
if command -v mkbootimg >/dev/null 2>&1 && mkbootimg --help >/dev/null 2>&1; then
  MKBOOTIMG_BIN="mkbootimg"
elif [[ -x "${SCRIPT_DIR}/mkbootimg-v0.py" ]]; then
  MKBOOTIMG_BIN="${SCRIPT_DIR}/mkbootimg-v0.py"
else
  die "No working mkbootimg found (and ${SCRIPT_DIR}/mkbootimg-v0.py missing)."
fi

require_cmd gzip
[[ -f "${KERNEL_IMAGE}" ]] || die "Kernel Image not found: ${KERNEL_IMAGE}"

mkdir -p "${OUT_DIR}"
TMP_WORK="$(mktemp -d)"
trap 'rm -rf "${TMP_WORK}"' EXIT

if [[ ! -f "${INITRAMFS}" ]]; then
  if [[ "${ALLOW_MINIMAL_INITRAMFS}" == "yes" ]]; then
    warn "Initramfs not found at ${INITRAMFS}; creating minimal gzip cpio stub."
    mkdir -p "${TMP_WORK}/initrd"
    printf 'beryllium-minimal-initrd\n' > "${TMP_WORK}/initrd/README"
    (cd "${TMP_WORK}/initrd" && find . | cpio -o -H newc --quiet | gzip -9 > "${TMP_WORK}/initramfs-minimal.img")
    INITRAMFS="${TMP_WORK}/initramfs-minimal.img"
  else
    die "Initramfs not found at ${INITRAMFS}. Run build-rootfs.sh first or pass --minimal-initramfs."
  fi
fi

CMDLINE="root=LABEL=${ROOTFS_LABEL} rw rootwait console=tty0 video=efifb:off pd_ignore_unused clk_ignore_unused"

log "Compressing kernel Image with gzip -9..."
gzip -9 -c "${KERNEL_IMAGE}" > "${TMP_WORK}/Image.gz"

for panel in ${PANELS}; do
  dtb_path="${DTB_DIR}/sdm845-xiaomi-beryllium-${panel}.dtb"
  [[ -f "${dtb_path}" ]] || die "DTB not found for panel '${panel}': ${dtb_path}"

  cat "${TMP_WORK}/Image.gz" "${dtb_path}" > "${TMP_WORK}/Image.gz-${panel}.dtb"
  out_img="${OUT_DIR}/boot-${panel}.img"

  log "Packing ${out_img} (panel=${panel}, header_version=0, pagesize=4096)..."
  "${MKBOOTIMG_BIN}" \
    --kernel "${TMP_WORK}/Image.gz-${panel}.dtb" \
    --ramdisk "${INITRAMFS}" \
    --base 0x00000000 \
    --kernel_offset 0x00008000 \
    --ramdisk_offset 0x01000000 \
    --tags_offset 0x00000100 \
    --pagesize 4096 \
    --header_version 0 \
    --os_version "${OS_VERSION}" \
    --os_patch_level "${OS_PATCH_LEVEL}" \
    --cmdline "${CMDLINE}" \
    -o "${out_img}"

  img_size="$(stat -c %s "${out_img}")"
  if (( img_size > MAX_RECOVERY_BYTES )); then
    die "${out_img} size (${img_size} bytes) exceeds 64 MiB Poco F1 recovery partition limit!"
  fi
  log "Built ${out_img} (${img_size} bytes / $((img_size / 1024 / 1024)) MiB)."
done
