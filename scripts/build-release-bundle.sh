#!/usr/bin/env bash
set -euo pipefail

# Packages ready-to-flash GitHub Release assets into out/release/:
#   - boot-tianma.img & boot-ebbg.img
#   - archlinuxarm-beryllium-${UI}.img.xz  (raw 4K-ext4 for microSD / BalenaEtcher / PC installer)
#   - archlinuxarm-beryllium-${UI}.simg.xz (Android sparse image for fastboot / carved UFS partition)
#   - archlinuxarm-beryllium-boot-recovery-installer.zip
#   - archlinuxarm-beryllium-${UI}-full-recovery-installer.zip
#   - archlinuxarm-beryllium-uninstall-restore-recovery.zip
#   - SHA256SUMS (verified across every release asset)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd xz
require_cmd sha256sum
require_cmd python3
require_cmd unzip

RELEASE_DIR="${OUT_DIR}/release"
RAW_IMG="${OUT_DIR}/archlinuxarm-beryllium-${UI}.img"
SPARSE_IMG="${OUT_DIR}/archlinuxarm-beryllium-${UI}.simg"
BOOT_TIANMA="${OUT_DIR}/boot-tianma.img"
BOOT_EBBG="${OUT_DIR}/boot-ebbg.img"
XZ_LEVEL="${XZ_LEVEL:-1}"
FORCE_RECOMPRESS="${FORCE_RECOMPRESS:-0}"
MAX_GH_BYTES=2097152000

for f in "${RAW_IMG}" "${BOOT_TIANMA}" "${BOOT_EBBG}"; do
  [[ -f "${f}" ]] || die "Required build artifact missing: ${f}"
done

mkdir -p "${RELEASE_DIR}"
rm -f "${RELEASE_DIR}/SHA256SUMS" "${RELEASE_DIR}"/*.part

log "Copying boot images into ${RELEASE_DIR}..."
cp -f "${BOOT_TIANMA}" "${RELEASE_DIR}/boot-tianma.img"
cp -f "${BOOT_EBBG}" "${RELEASE_DIR}/boot-ebbg.img"

RAW_XZ="${RELEASE_DIR}/archlinuxarm-beryllium-${UI}.img.xz"
if [[ "${FORCE_RECOMPRESS}" != "1" && -s "${RAW_XZ}" && "${RAW_XZ}" -nt "${RAW_IMG}" ]]; then
  log "Reusing existing ${RAW_XZ} ($(du -h "${RAW_XZ}" | awk '{print $1}'))"
else
  log "Compressing raw rootfs image with xz -T0 -${XZ_LEVEL} -> ${RAW_XZ}..."
  xz -T0 "-${XZ_LEVEL}" -c "${RAW_IMG}" > "${RAW_XZ}.part"
  mv -f "${RAW_XZ}.part" "${RAW_XZ}"
  xz -t "${RAW_XZ}"
  log "Verified ${RAW_XZ} ($(du -h "${RAW_XZ}" | awk '{print $1}'))"
fi

if [[ -f "${SPARSE_IMG}" ]]; then
  SPARSE_XZ="${RELEASE_DIR}/archlinuxarm-beryllium-${UI}.simg.xz"
  if [[ "${FORCE_RECOMPRESS}" != "1" && -s "${SPARSE_XZ}" && "${SPARSE_XZ}" -nt "${SPARSE_IMG}" ]]; then
    log "Reusing existing ${SPARSE_XZ} ($(du -h "${SPARSE_XZ}" | awk '{print $1}'))"
  else
    log "Compressing sparse UFS rootfs image with xz -T0 -${XZ_LEVEL} -> ${SPARSE_XZ}..."
    xz -T0 "-${XZ_LEVEL}" -c "${SPARSE_IMG}" > "${SPARSE_XZ}.part"
    mv -f "${SPARSE_XZ}.part" "${SPARSE_XZ}"
    xz -t "${SPARSE_XZ}"
    log "Verified ${SPARSE_XZ} ($(du -h "${SPARSE_XZ}" | awk '{print $1}'))"
  fi
fi

log "Building TWRP / OrangeFox flashable recovery zips..."
"${SCRIPT_DIR}/build-flashable-zip.sh" \
  --boot-tianma "${RELEASE_DIR}/boot-tianma.img" \
  --boot-ebbg "${RELEASE_DIR}/boot-ebbg.img" \
  --rootfs-xz "${RAW_XZ}" \
  --out-dir "${RELEASE_DIR}"

log "Enforcing GitHub Releases asset size limit (< 2 GiB per file)..."
for asset in "${RELEASE_DIR}"/*; do
  [[ -f "${asset}" ]] || continue
  sz="$(stat -c %s "${asset}")"
  if (( sz > MAX_GH_BYTES )); then
    die "Release asset $(basename "${asset}") is ${sz} bytes (> 2 GiB GitHub Releases limit)!"
  fi
done

log "Generating and verifying ${RELEASE_DIR}/SHA256SUMS..."
(
  cd "${RELEASE_DIR}"
  SUM_FILES=(
    "boot-tianma.img"
    "boot-ebbg.img"
    "archlinuxarm-beryllium-${UI}.img.xz"
  )
  if [[ -f "archlinuxarm-beryllium-${UI}.simg.xz" ]]; then
    SUM_FILES+=("archlinuxarm-beryllium-${UI}.simg.xz")
  fi
  SUM_FILES+=(
    "archlinuxarm-beryllium-boot-recovery-installer.zip"
    "archlinuxarm-beryllium-${UI}-full-recovery-installer.zip"
    "archlinuxarm-beryllium-uninstall-restore-recovery.zip"
  )
  sha256sum "${SUM_FILES[@]}" > SHA256SUMS
  sha256sum -c SHA256SUMS
)

log "Release bundle ready in ${RELEASE_DIR}:"
ls -lh "${RELEASE_DIR}"
