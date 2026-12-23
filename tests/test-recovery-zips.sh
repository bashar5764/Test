#!/usr/bin/env bash
set -euo pipefail

# Automated verification & sandboxed mock-TWRP execution harness for
# scripts/build-flashable-zip.sh (boot-only, full ROM, and uninstall-restore zips).

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

mkdir -p "${TMP}/in" "${TMP}/out" "${TMP}/mock/bin" "${TMP}/mock/sdcard" "${TMP}/mock/work"

# 1. Create synthetic Tianma & EBBG boot images + synthetic rootfs.img.xz
dd if=/dev/urandom of="${TMP}/in/boot-tianma.img" bs=1024 count=256 status=none
dd if=/dev/urandom of="${TMP}/in/boot-ebbg.img" bs=1024 count=256 status=none
dd if=/dev/urandom of="${TMP}/in/rootfs.img" bs=1024 count=512 status=none
xz -c "${TMP}/in/rootfs.img" > "${TMP}/in/rootfs.img.xz"

TIANMA_SHA="$(sha256sum "${TMP}/in/boot-tianma.img" | awk '{print $1}')"
EBBG_SHA="$(sha256sum "${TMP}/in/boot-ebbg.img" | awk '{print $1}')"
ROOTFS_SHA="$(sha256sum "${TMP}/in/rootfs.img" | awk '{print $1}')"

# 2. Build all three flashable recovery zips
UI=phosh "${ROOT_DIR}/scripts/build-flashable-zip.sh" \
  --boot-tianma "${TMP}/in/boot-tianma.img" \
  --boot-ebbg "${TMP}/in/boot-ebbg.img" \
  --rootfs-xz "${TMP}/in/rootfs.img.xz" \
  --out-dir "${TMP}/out"

BOOT_ZIP="${TMP}/out/archlinuxarm-beryllium-boot-recovery-installer.zip"
FULL_ZIP="${TMP}/out/archlinuxarm-beryllium-phosh-full-recovery-installer.zip"
UNINSTALL_ZIP="${TMP}/out/archlinuxarm-beryllium-uninstall-restore-recovery.zip"

for z in "${BOOT_ZIP}" "${FULL_ZIP}" "${UNINSTALL_ZIP}"; do
  [[ -f "${z}" ]] || { echo "FAIL: Missing zip ${z}" >&2; exit 1; }
  unzip -tq "${z}"
  zip_list="$(unzip -l "${z}")"
  grep -q "META-INF/com/google/android/update-binary" <<< "${zip_list}"
  grep -q "META-INF/com/google/android/updater-script" <<< "${zip_list}"

  # Strict POSIX sh lint on update-binary (BusyBox ash compatibility)
  ub="${TMP}/mock/ub-$(basename "${z}").sh"
  unzip -p "${z}" META-INF/com/google/android/update-binary > "${ub}"
  sh -n "${ub}"
  if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -s sh "${ub}"
  fi
done
echo "[PASS] All 3 recovery zips passed unzip -t, sh -n, and POSIX shellcheck -s sh."

# Helper to run a zip's update-binary in a sandboxed mock TWRP environment
run_mock_twrp() {
  local zip_path="$1"
  local mock_device="$2"
  local mock_cmdline="$3"
  local mock_rec="$4"
  local mock_backup="$5"
  local mock_root="${6:-}"

  cat > "${TMP}/mock/bin/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.product.device|ro.build.product) echo "${mock_device}" ;;
  *) echo "" ;;
esac
EOF
  chmod +x "${TMP}/mock/bin/getprop"
  printf '%s\n' "${mock_cmdline}" > "${TMP}/mock/cmdline"

  local ub="${TMP}/mock/run-update-binary.sh"
  unzip -p "${zip_path}" META-INF/com/google/android/update-binary > "${ub}"
  chmod +x "${ub}"

  BERYLLIUM_RECOVERY_DEV="${mock_rec}" \
  BERYLLIUM_BACKUP_PATH="${mock_backup}" \
  BERYLLIUM_CMDLINE_FILE="${TMP}/mock/cmdline" \
  BERYLLIUM_DRM_SYSFS_DIR="${TMP}/mock/empty-drm" \
  BERYLLIUM_DT_COMPAT_FILE="${TMP}/mock/empty-dt" \
  BERYLLIUM_GETPROP_BIN="${TMP}/mock/bin/getprop" \
  BERYLLIUM_TARGET_ROOT_DEV="${mock_root}" \
  BERYLLIUM_TMPDIR="${TMP}/mock/work/ub" \
    sh "${ub}" 3 1 "${zip_path}"
}

# Create mock stock recovery partition (512 KiB)
dd if=/dev/urandom of="${TMP}/mock/orig-recovery.img" bs=1024 count=512 status=none
ORIG_REC_SHA="$(sha256sum "${TMP}/mock/orig-recovery.img" | awk '{print $1}')"

# Test A: Wrong device ('dipper') MUST abort without modifying recovery
cp "${TMP}/mock/orig-recovery.img" "${TMP}/mock/rec-dev.img"
if run_mock_twrp "${BOOT_ZIP}" "dipper" "msm_drm.dsi_display0=dsi_nt36672a_fhd_video_display:" \
     "${TMP}/mock/rec-dev.img" "${TMP}/mock/sdcard/backup.img" >/dev/null 2>&1; then
  echo "FAIL: Boot zip did NOT abort on wrong device 'dipper'!" >&2
  exit 1
fi
[[ "$(sha256sum "${TMP}/mock/rec-dev.img" | awk '{print $1}')" == "${ORIG_REC_SHA}" ]] || {
  echo "FAIL: Mock recovery was modified despite device mismatch!" >&2; exit 1;
}
echo "[PASS] Mock TWRP rejected wrong device ('dipper') safely."

# Test B: Tianma panel auto-detection + backup + flash + SHA-256 read-back
cp "${TMP}/mock/orig-recovery.img" "${TMP}/mock/rec-dev.img"
rm -f "${TMP}/mock/sdcard/backup.img" "${TMP}/mock/sdcard/backup.img.sha256"
run_mock_twrp "${BOOT_ZIP}" "beryllium" "androidboot.hardware=qcom msm_drm.dsi_display0=dsi_nt36672a_fhd_video_display:" \
  "${TMP}/mock/rec-dev.img" "${TMP}/mock/sdcard/backup.img" >/dev/null
[[ -f "${TMP}/mock/sdcard/backup.img" ]] || { echo "FAIL: Recovery backup not created!" >&2; exit 1; }
[[ "$(sha256sum "${TMP}/mock/sdcard/backup.img" | awk '{print $1}')" == "${ORIG_REC_SHA}" ]] || {
  echo "FAIL: Backup SHA does not match original recovery!" >&2; exit 1;
}
[[ "$(head -c 262144 "${TMP}/mock/rec-dev.img" | sha256sum | awk '{print $1}')" == "${TIANMA_SHA}" ]] || {
  echo "FAIL: Written recovery does not match boot-tianma.img!" >&2; exit 1;
}
echo "[PASS] Mock TWRP Tianma auto-detect, backup, and SHA-256 read-back succeeded."

# Test C: EBBG panel auto-detection + flash
cp "${TMP}/mock/orig-recovery.img" "${TMP}/mock/rec-dev.img"
run_mock_twrp "${BOOT_ZIP}" "beryllium" "androidboot.hardware=qcom msm_drm.dsi_display0=dsi_ft8719_fhd_video_display:" \
  "${TMP}/mock/rec-dev.img" "${TMP}/mock/sdcard/backup.img" >/dev/null
[[ "$(head -c 262144 "${TMP}/mock/rec-dev.img" | sha256sum | awk '{print $1}')" == "${EBBG_SHA}" ]] || {
  echo "FAIL: Written recovery does not match boot-ebbg.img!" >&2; exit 1;
}
echo "[PASS] Mock TWRP EBBG auto-detect and SHA-256 read-back succeeded."

# Test D: Full all-in-one ROM zip (rootfs streaming + boot flash)
cp "${TMP}/mock/orig-recovery.img" "${TMP}/mock/rec-dev.img"
: > "${TMP}/mock/sdcard-dev.img"
run_mock_twrp "${FULL_ZIP}" "beryllium" "androidboot.hardware=qcom msm_drm.dsi_display0=dsi_nt36672a_fhd_video_display:" \
  "${TMP}/mock/rec-dev.img" "${TMP}/mock/sdcard/backup.img" "${TMP}/mock/sdcard-dev.img" >/dev/null
[[ "$(sha256sum "${TMP}/mock/sdcard-dev.img" | awk '{print $1}')" == "${ROOTFS_SHA}" ]] || {
  echo "FAIL: Streamed rootfs does not match source rootfs.img!" >&2; exit 1;
}
[[ "$(head -c 262144 "${TMP}/mock/rec-dev.img" | sha256sum | awk '{print $1}')" == "${TIANMA_SHA}" ]] || {
  echo "FAIL: Full ROM zip did not flash boot-tianma.img!" >&2; exit 1;
}
echo "[PASS] Mock TWRP Full ROM zip streamed rootfs and flashed boot-tianma.img identically."

# Test E: One-flash Uninstall / Restore zip restores original recovery byte-for-byte
run_mock_twrp "${UNINSTALL_ZIP}" "beryllium" "" \
  "${TMP}/mock/rec-dev.img" "${TMP}/mock/sdcard/backup.img" >/dev/null
[[ "$(sha256sum "${TMP}/mock/rec-dev.img" | awk '{print $1}')" == "${ORIG_REC_SHA}" ]] || {
  echo "FAIL: Uninstall zip did not restore original recovery identically!" >&2; exit 1;
}
echo "[PASS] Mock TWRP Uninstall/Restore zip restored original recovery cleanly."
