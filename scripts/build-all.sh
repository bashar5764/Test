#!/usr/bin/env bash
set -euo pipefail

# End-to-end orchestrator: kernel -> local Arch packages -> rootfs -> dual-panel boot images -> checksums

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

log "Starting full Poco F1 Arch Linux ARM build (KERNEL_TAG=${KERNEL_TAG}, UI=${UI})..."

"${SCRIPT_DIR}/build-kernel.sh"
"${SCRIPT_DIR}/build-packages.sh"
"${SCRIPT_DIR}/build-rootfs.sh"
"${SCRIPT_DIR}/build-bootimg.sh"

log "Generating SHA256SUMS in ${OUT_DIR}..."
(
  cd "${OUT_DIR}"
  sha256sum boot-tianma.img boot-ebbg.img "archlinuxarm-beryllium-${UI}.img" > SHA256SUMS
  if [[ -f "archlinuxarm-beryllium-${UI}.simg" ]]; then
    sha256sum "archlinuxarm-beryllium-${UI}.simg" >> SHA256SUMS
  fi
)

log "Build complete! Artifacts in ${OUT_DIR}:"
ls -lh "${OUT_DIR}"
