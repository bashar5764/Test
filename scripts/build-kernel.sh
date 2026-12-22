#!/usr/bin/env bash
set -euo pipefail

# Cross-compiles mainline sdm845 Linux kernel, modules, and both Tianma & EBBG DTBs
# for Xiaomi Poco F1 (beryllium).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd git
require_cmd make
require_cmd aarch64-linux-gnu-gcc
require_cmd dtc
require_cmd curl

LINUX_SRC="${BUILD_DIR}/linux"
KERNEL_OUT="${BUILD_DIR}/kernel-out"
KBUILD_OBJ="${BUILD_DIR}/linux-obj"

mkdir -p "${BUILD_DIR}" "${KERNEL_OUT}" "${KBUILD_OBJ}"

if [[ ! -d "${LINUX_SRC}/.git" ]]; then
  log "Cloning ${KERNEL_REPO} at tag ${KERNEL_TAG} (shallow)..."
  git clone --depth 1 --branch "${KERNEL_TAG}" "${KERNEL_REPO}" "${LINUX_SRC}"
else
  log "Using existing kernel source at ${LINUX_SRC}..."
  current_tag="$(git -C "${LINUX_SRC}" describe --tags --exact-match 2>/dev/null || true)"
  if [[ "${current_tag}" != "${KERNEL_TAG}" ]]; then
    log "Fetching tag ${KERNEL_TAG}..."
    git -C "${LINUX_SRC}" fetch --depth 1 origin "refs/tags/${KERNEL_TAG}:refs/tags/${KERNEL_TAG}"
    git -C "${LINUX_SRC}" checkout --force "${KERNEL_TAG}"
  fi
fi

# Apply beryllium patch queue idempotently
for patch_file in "${ROOT_DIR}"/patches/linux/*.patch; do
  [[ -f "${patch_file}" ]] || continue
  patch_name="$(basename "${patch_file}")"
  if patch -d "${LINUX_SRC}" -p1 --dry-run --reverse --silent < "${patch_file}" >/dev/null 2>&1; then
    log "Patch already applied: ${patch_name}"
  elif patch -d "${LINUX_SRC}" -p1 --dry-run --silent < "${patch_file}" >/dev/null 2>&1; then
    log "Applying patch: ${patch_name}"
    patch -d "${LINUX_SRC}" -p1 < "${patch_file}"
  else
    die "Patch failed to apply cleanly against ${KERNEL_TAG}: ${patch_name}"
  fi
done

MAKE_COMMON=(
  -C "${LINUX_SRC}"
  "O=${KBUILD_OBJ}"
  "ARCH=arm64"
  "CROSS_COMPILE=aarch64-linux-gnu-"
  "-j${JOBS}"
)

if [[ ! -f "${KBUILD_OBJ}/.config" || "${FORCE_RECONFIG:-0}" == "1" ]]; then
  if [[ -f "${LINUX_SRC}/arch/arm64/configs/sdm845.config" ]]; then
    log "Configuring kernel from defconfig + in-tree sdm845.config..."
    make "${MAKE_COMMON[@]}" defconfig sdm845.config
  else
    warn "In-tree sdm845.config not found; falling back to arm64 defconfig."
    make "${MAKE_COMMON[@]}" defconfig
  fi

  log "Merging ${ROOT_DIR}/config/kernel/beryllium.fragment..."
  KCONFIG_CONFIG="${KBUILD_OBJ}/.config" \
    ARCH=arm64 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    "${LINUX_SRC}/scripts/kconfig/merge_config.sh" \
    -m -O "${KBUILD_OBJ}" \
    "${KBUILD_OBJ}/.config" \
    "${ROOT_DIR}/config/kernel/beryllium.fragment"

  make "${MAKE_COMMON[@]}" olddefconfig
else
  log "Reusing existing kernel .config at ${KBUILD_OBJ}/.config (set FORCE_RECONFIG=1 to regenerate)."
fi

log "Building arm64 Image and Tianma/EBBG DTBs (-j${JOBS})..."
make "${MAKE_COMMON[@]}" \
  Image \
  qcom/sdm845-xiaomi-beryllium-tianma.dtb \
  qcom/sdm845-xiaomi-beryllium-ebbg.dtb

log "Building kernel modules (-j${JOBS})..."
make "${MAKE_COMMON[@]}" modules

KVER="$(make -s -C "${LINUX_SRC}" "O=${KBUILD_OBJ}" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease)"
log "Kernel release: ${KVER}"

rm -rf "${KERNEL_OUT}/modules"
mkdir -p "${KERNEL_OUT}/modules"

make "${MAKE_COMMON[@]}" INSTALL_MOD_PATH="${KERNEL_OUT}/modules" INSTALL_MOD_STRIP=1 modules_install

cp "${KBUILD_OBJ}/arch/arm64/boot/Image" "${KERNEL_OUT}/Image"
cp "${KBUILD_OBJ}/arch/arm64/boot/dts/qcom/sdm845-xiaomi-beryllium-tianma.dtb" "${KERNEL_OUT}/"
cp "${KBUILD_OBJ}/arch/arm64/boot/dts/qcom/sdm845-xiaomi-beryllium-ebbg.dtb" "${KERNEL_OUT}/"
cp "${KBUILD_OBJ}/.config" "${KERNEL_OUT}/kernel.config"
printf '%s\n' "${KVER}" > "${KERNEL_OUT}/kernel.release"

log "Kernel build complete -> ${KERNEL_OUT}"
ls -lh "${KERNEL_OUT}/Image" "${KERNEL_OUT}"/sdm845-xiaomi-beryllium-*.dtb
