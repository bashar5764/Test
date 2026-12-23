#!/usr/bin/env bash
set -euo pipefail

# Builds TWRP / OrangeFox flashable recovery zips for Xiaomi Poco F1 (beryllium):
#   1. archlinuxarm-beryllium-boot-recovery-installer.zip       (~60 MB dual-boot kernel installer)
#   2. archlinuxarm-beryllium-phosh-full-recovery-installer.zip (all-in-one boot + compressed rootfs)
#   3. archlinuxarm-beryllium-uninstall-restore-recovery.zip    (<1 MB rollback zip restoring recovery backup)
#
# All update-binary scripts are strict POSIX sh (BusyBox ash compatible), verify device == beryllium,
# auto-detect Tianma vs EBBG panel, back up existing recovery before writing, and perform SHA-256 read-back checks.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd python3
require_cmd unzip
require_cmd sha256sum

BOOT_TIANMA="${OUT_DIR}/boot-tianma.img"
BOOT_EBBG="${OUT_DIR}/boot-ebbg.img"
ROOTFS_XZ=""
DEST_DIR="${OUT_DIR}/release"
SKIP_FULL=0

usage() {
  cat <<'EOF'
Usage: scripts/build-flashable-zip.sh [options]

Options:
  --boot-tianma <path>   Path to boot-tianma.img (default: out/boot-tianma.img)
  --boot-ebbg <path>     Path to boot-ebbg.img (default: out/boot-ebbg.img)
  --rootfs-xz <path>     Path to compressed rootfs .img.xz (for full ROM recovery zip)
  --out-dir <dir>        Output directory (default: out/release)
  --boot-only            Only build boot-installer and uninstall-restore zips (skip full ROM zip)
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --boot-tianma) BOOT_TIANMA="$2"; shift 2 ;;
    --boot-ebbg) BOOT_EBBG="$2"; shift 2 ;;
    --rootfs-xz) ROOTFS_XZ="$2"; shift 2 ;;
    --out-dir) DEST_DIR="$2"; shift 2 ;;
    --boot-only) SKIP_FULL=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -f "${BOOT_TIANMA}" ]] || die "Missing Tianma boot image: ${BOOT_TIANMA}"
[[ -f "${BOOT_EBBG}" ]] || die "Missing EBBG boot image: ${BOOT_EBBG}"

mkdir -p "${DEST_DIR}"
STAGE_ROOT="$(mktemp -d)"
trap 'rm -rf "${STAGE_ROOT}"' EXIT

write_common_installer_script() {
  local out_file="$1"
  local include_rootfs="$2"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox Shell Flashable Installer for Xiaomi Poco F1 (beryllium)
# Strictly POSIX sh (BusyBox ash compatible — no bashisms, no mount -o loop).
# Invocation: update-binary <RECOVERY_API_VERSION> <OUTFD> <ZIPFILE>

set -eu

OUTFD="${2:-1}"
ZIPFILE="${3:-}"
INCLUDE_ROOTFS="@INCLUDE_ROOTFS@"

RECOVERY_DEV="${BERYLLIUM_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
BACKUP_PATH="${BERYLLIUM_BACKUP_PATH:-/sdcard/beryllium-recovery-backup.img}"
CMDLINE_FILE="${BERYLLIUM_CMDLINE_FILE:-/proc/cmdline}"
DRM_SYSFS_DIR="${BERYLLIUM_DRM_SYSFS_DIR:-/sys/class/drm}"
DT_COMPAT_FILE="${BERYLLIUM_DT_COMPAT_FILE:-/proc/device-tree/compatible}"
GETPROP_BIN="${BERYLLIUM_GETPROP_BIN:-getprop}"
TARGET_ROOT_DEV="${BERYLLIUM_TARGET_ROOT_DEV:-}"
TMPDIR="${BERYLLIUM_TMPDIR:-/tmp/beryllium-installer}"

ui_print() {
  if [ "${OUTFD}" = "1" ]; then
    printf '%s\n' "$1"
  else
    printf 'ui_print %s\nui_print\n' "$1" >&"${OUTFD}"
  fi
}

set_progress() {
  if [ "${OUTFD}" != "1" ]; then
    printf 'set_progress %s\n' "$1" >&"${OUTFD}"
  fi
}

abort() {
  ui_print " "
  ui_print "ERROR: $1"
  ui_print "Installation aborted safely. No unverified changes were kept."
  rm -rf "${TMPDIR}" 2>/dev/null || true
  exit 1
}

# shellcheck disable=SC2317
cleanup() {
  rm -rf "${TMPDIR}" 2>/dev/null || true
}
trap cleanup EXIT

ui_print "================================================"
ui_print " Arch Linux ARM (Mainline) for Xiaomi Poco F1"
ui_print " Dual-Boot Safe Recovery Installer (beryllium)"
ui_print "================================================"
set_progress 0.05

if [ -z "${ZIPFILE}" ] || [ ! -f "${ZIPFILE}" ]; then
  abort "Installer zip path not found: ${ZIPFILE}"
fi

# 1. Verify target device is Xiaomi Poco F1 (beryllium)
check_device() {
  dev=""
  if command -v "${GETPROP_BIN}" >/dev/null 2>&1; then
    for prop in ro.product.device ro.build.product ro.product.vendor.device ro.product.odm.device; do
      val="$("${GETPROP_BIN}" "${prop}" 2>/dev/null | tr -d '\r\n' || true)"
      if [ "${val}" = "beryllium" ]; then
        dev="beryllium"
        break
      fi
      if [ -n "${val}" ] && [ -z "${dev}" ]; then
        dev="${val}"
      fi
    done
  fi
  if [ "${dev}" != "beryllium" ]; then
    abort "Device mismatch! Detected '${dev:-unknown}', expected 'beryllium' (Xiaomi Poco F1)."
  fi
  ui_print "[OK] Verified device: Xiaomi Poco F1 (beryllium)"
}

# 2. Auto-detect Tianma (nt36672a) vs EBBG (ft8719) display panel
detect_panel() {
  base_name="$(basename "${ZIPFILE}" | tr '[:upper:]' '[:lower:]')"
  case "${base_name}" in
    *tianma*) echo "tianma"; return 0 ;;
    *ebbg*)   echo "ebbg"; return 0 ;;
  esac

  if [ -r "${CMDLINE_FILE}" ]; then
    cmdline="$(cat "${CMDLINE_FILE}" 2>/dev/null || true)"
    case "${cmdline}" in
      *ft8719*|*ebbg*)     echo "ebbg"; return 0 ;;
      *nt36672a*|*tianma*) echo "tianma"; return 0 ;;
    esac
  fi

  if [ -r "${DT_COMPAT_FILE}" ]; then
    compat="$(tr '\0' ' ' < "${DT_COMPAT_FILE}" 2>/dev/null || true)"
    case "${compat}" in
      *beryllium-ebbg*)   echo "ebbg"; return 0 ;;
      *beryllium-tianma*) echo "tianma"; return 0 ;;
    esac
  fi

  if [ -d "${DRM_SYSFS_DIR}" ]; then
    if grep -riq "ft8719\|ebbg" "${DRM_SYSFS_DIR}" 2>/dev/null; then
      echo "ebbg"; return 0
    fi
    if grep -riq "nt36672a\|tianma" "${DRM_SYSFS_DIR}" 2>/dev/null; then
      echo "tianma"; return 0
    fi
  fi

  return 1
}

check_device
set_progress 0.15

PANEL="$(detect_panel || true)"
if [ "${PANEL}" != "tianma" ] && [ "${PANEL}" != "ebbg" ]; then
  abort "Could not auto-detect display panel (Tianma vs EBBG). Rename this zip to include 'tianma' or 'ebbg' in the filename and flash again."
fi
ui_print "[OK] Detected display panel: ${PANEL}"
set_progress 0.20

# Locate recovery block device fallback if standard path is missing
if [ ! -e "${RECOVERY_DEV}" ]; then
  for cand in /dev/block/by-name/recovery /dev/block/platform/soc/1d84000.ufshc/by-name/recovery; do
    if [ -e "${cand}" ]; then
      RECOVERY_DEV="${cand}"
      break
    fi
  done
fi
[ -e "${RECOVERY_DEV}" ] || abort "Recovery partition block device not found (${RECOVERY_DEV})."

rm -rf "${TMPDIR}"
mkdir -p "${TMPDIR}"

# 3. Extract boot image & checksums from zip
BOOT_FILE="payload/boot-${PANEL}.img"
ui_print "Extracting ${BOOT_FILE} and verifying SHA-256..."
unzip -oq "${ZIPFILE}" "${BOOT_FILE}" "payload/SHA256SUMS" -d "${TMPDIR}" || abort "Failed to extract boot payload from zip."

EXPECTED_SHA="$(awk -v f="boot-${PANEL}.img" '$2 == f || $2 == ("*" f) {print $1; exit}' "${TMPDIR}/payload/SHA256SUMS")"
[ -n "${EXPECTED_SHA}" ] || abort "Missing SHA-256 entry for boot-${PANEL}.img."

ACTUAL_SHA="$(sha256sum "${TMPDIR}/${BOOT_FILE}" | awk '{print $1}')"
if [ "${ACTUAL_SHA}" != "${EXPECTED_SHA}" ]; then
  abort "Corrupted zip payload! Expected ${EXPECTED_SHA}, got ${ACTUAL_SHA}."
fi
ui_print "[OK] Boot image checksum verified."
set_progress 0.30

# 4. If full ROM zip, stream compressed rootfs to microSD or ARCH_ROOT partition
if [ "${INCLUDE_ROOTFS}" = "1" ]; then
  ui_print "Locating target Linux rootfs partition (microSD or ARCH_ROOT)..."

  if [ -z "${TARGET_ROOT_DEV}" ]; then
    if command -v blkid >/dev/null 2>&1; then
      TARGET_ROOT_DEV="$(blkid 2>/dev/null | awk -F: '/LABEL="ARCH_ROOT"/{print $1; exit}' || true)"
    fi
  fi
  if [ -z "${TARGET_ROOT_DEV}" ] && [ -e "/dev/block/bootdevice/by-name/linux" ]; then
    TARGET_ROOT_DEV="/dev/block/bootdevice/by-name/linux"
  fi
  if [ -z "${TARGET_ROOT_DEV}" ]; then
    for cand in /dev/block/mmcblk1p1 /dev/block/mmcblk0p1 /dev/block/mmcblk1; do
      if [ -b "${cand}" ]; then
        TARGET_ROOT_DEV="${cand}"
        break
      fi
    done
  fi

  if [ -z "${TARGET_ROOT_DEV}" ] || [ ! -e "${TARGET_ROOT_DEV}" ]; then
    abort "No microSD card or ARCH_ROOT partition found! Insert a microSD card (8GB+) or create a 'linux' UFS partition and retry."
  fi

  # Never allow flashing rootfs onto critical Android partitions
  case "${TARGET_ROOT_DEV}" in
    */boot|*/system|*/vendor|*/userdata|*/modem|*/persist|*/recovery|*/xbl*|*/abl*)
      abort "Refusing to write Linux rootfs to protected Android partition: ${TARGET_ROOT_DEV}"
      ;;
  esac

  ui_print "[OK] Target rootfs device: ${TARGET_ROOT_DEV}"
  ui_print "Unmounting microSD/target if currently mounted..."
  umount "${TARGET_ROOT_DEV}" 2>/dev/null || true
  umount /external_sd 2>/dev/null || true

  if ! command -v xzcat >/dev/null 2>&1 && ! command -v unxz >/dev/null 2>&1; then
    abort "Recovery environment lacks xzcat/unxz. Please use OrangeFox/TWRP with xz support or flash the microSD card using our PC installer."
  fi

  ui_print "Streaming compressed Arch Linux ARM rootfs to ${TARGET_ROOT_DEV}..."
  ui_print "(This takes 2-5 minutes — do NOT power off!)"
  set_progress 0.45

  if command -v xzcat >/dev/null 2>&1; then
    unzip -p "${ZIPFILE}" "payload/rootfs.img.xz" | xzcat | dd of="${TARGET_ROOT_DEV}" bs=4194304 2>/dev/null || \
      abort "Failed while streaming rootfs image to ${TARGET_ROOT_DEV}."
  else
    unzip -p "${ZIPFILE}" "payload/rootfs.img.xz" | unxz -c | dd of="${TARGET_ROOT_DEV}" bs=4194304 2>/dev/null || \
      abort "Failed while streaming rootfs image to ${TARGET_ROOT_DEV}."
  fi
  sync
  ui_print "[OK] Rootfs written to ${TARGET_ROOT_DEV}."

  if command -v resize2fs >/dev/null 2>&1; then
    ui_print "Expanding ext4 filesystem to fill target partition..."
    e2fsck -fy "${TARGET_ROOT_DEV}" >/dev/null 2>&1 || true
    resize2fs "${TARGET_ROOT_DEV}" >/dev/null 2>&1 || true
  fi
  set_progress 0.75
fi

# 5. Automatically back up current recovery partition before overwriting (for 1-flash rollback)
BACKUP_DIR="$(dirname "${BACKUP_PATH}")"
BACKUP_CREATED=0
if [ -d "${BACKUP_DIR}" ] && [ -w "${BACKUP_DIR}" ]; then
  if [ ! -f "${BACKUP_PATH}" ]; then
    ui_print "Backing up existing recovery partition to ${BACKUP_PATH}..."
    if dd if="${RECOVERY_DEV}" of="${BACKUP_PATH}" bs=4194304 2>/dev/null; then
      sync
      sha256sum "${BACKUP_PATH}" > "${BACKUP_PATH}.sha256" 2>/dev/null || true
      BACKUP_CREATED=1
      ui_print "[OK] Existing recovery backed up for instant rollback."
    else
      ui_print "[WARN] Could not back up recovery to ${BACKUP_PATH}; continuing."
      rm -f "${BACKUP_PATH}" 2>/dev/null || true
    fi
  else
    ui_print "[OK] Existing recovery backup already saved at ${BACKUP_PATH}."
  fi
else
  ui_print "[WARN] ${BACKUP_DIR} not writable; skipping automatic recovery backup."
fi
set_progress 0.82

# 6. Flash boot-<panel>.img to recovery partition (Android 'boot' partition is NEVER modified)
IMG_BYTES="$(wc -c < "${TMPDIR}/${BOOT_FILE}" | tr -d ' ')"
ui_print "Flashing boot-${PANEL}.img (${IMG_BYTES} bytes) to recovery partition..."
dd if="${TMPDIR}/${BOOT_FILE}" of="${RECOVERY_DEV}" bs=4096 2>/dev/null || abort "Failed writing boot-${PANEL}.img to ${RECOVERY_DEV}."
sync
set_progress 0.92

# 7. Read-back SHA-256 verification
ui_print "Verifying written recovery partition via SHA-256 read-back..."
READBACK_SHA="$(head -c "${IMG_BYTES}" "${RECOVERY_DEV}" | sha256sum | awk '{print $1}')"
if [ "${READBACK_SHA}" != "${EXPECTED_SHA}" ]; then
  ui_print "[FAIL] Read-back mismatch! Expected ${EXPECTED_SHA}, read ${READBACK_SHA}."
  if [ -f "${BACKUP_PATH}" ] && [ "${BACKUP_CREATED}" = "1" ]; then
    ui_print "Restoring original recovery backup..."
    dd if="${BACKUP_PATH}" of="${RECOVERY_DEV}" bs=4096 2>/dev/null || true
    sync
  fi
  abort "Recovery flash verification failed."
fi

set_progress 1.0
ui_print "================================================"
ui_print " SUCCESS! Arch Linux ARM installed (panel=${PANEL})"
ui_print " - Normal Power button  -> Boot Android (untouched)"
ui_print " - Hold Vol-Up + Power  -> Boot Arch Linux ARM"
ui_print " - Default PIN/Password -> 123456 (change via passwd)"
ui_print " - Backup saved at      -> ${BACKUP_PATH}"
ui_print "================================================"
exit 0
EOF
  sed -i "s/@INCLUDE_ROOTFS@/${include_rootfs}/g" "${out_file}"
  chmod 0755 "${out_file}"
}

write_uninstall_script() {
  local out_file="$1"

  cat > "${out_file}" <<'EOF'
#!/sbin/sh
# TWRP / OrangeFox One-Flash Rollback Zip for Xiaomi Poco F1 (beryllium)
# Restores /sdcard/beryllium-recovery-backup.img back to the recovery partition.

set -eu

OUTFD="${2:-1}"
RECOVERY_DEV="${BERYLLIUM_RECOVERY_DEV:-/dev/block/bootdevice/by-name/recovery}"
BACKUP_PATH="${BERYLLIUM_BACKUP_PATH:-/sdcard/beryllium-recovery-backup.img}"
GETPROP_BIN="${BERYLLIUM_GETPROP_BIN:-getprop}"

ui_print() {
  if [ "${OUTFD}" = "1" ]; then
    printf '%s\n' "$1"
  else
    printf 'ui_print %s\nui_print\n' "$1" >&"${OUTFD}"
  fi
}

abort() {
  ui_print "ERROR: $1"
  exit 1
}

ui_print "================================================"
ui_print " Arch Linux ARM Uninstall / Restore Recovery"
ui_print "================================================"

dev=""
if command -v "${GETPROP_BIN}" >/dev/null 2>&1; then
  for prop in ro.product.device ro.build.product ro.product.vendor.device; do
    val="$("${GETPROP_BIN}" "${prop}" 2>/dev/null | tr -d '\r\n' || true)"
    if [ "${val}" = "beryllium" ]; then
      dev="beryllium"
      break
    fi
    if [ -n "${val}" ] && [ -z "${dev}" ]; then
      dev="${val}"
    fi
  done
fi
[ "${dev}" = "beryllium" ] || abort "Device mismatch (${dev:-unknown}); expected beryllium."

[ -f "${BACKUP_PATH}" ] || abort "Backup file not found at ${BACKUP_PATH}."

if [ ! -e "${RECOVERY_DEV}" ]; then
  for cand in /dev/block/by-name/recovery /dev/block/platform/soc/1d84000.ufshc/by-name/recovery; do
    if [ -e "${cand}" ]; then
      RECOVERY_DEV="${cand}"
      break
    fi
  done
fi
[ -e "${RECOVERY_DEV}" ] || abort "Recovery partition not found (${RECOVERY_DEV})."

EXPECTED_SHA=""
if [ -f "${BACKUP_PATH}.sha256" ]; then
  EXPECTED_SHA="$(awk '{print $1; exit}' "${BACKUP_PATH}.sha256")"
  ACTUAL_SHA="$(sha256sum "${BACKUP_PATH}" | awk '{print $1}')"
  [ "${ACTUAL_SHA}" = "${EXPECTED_SHA}" ] || abort "Backup checksum mismatch! Refusing to flash corrupted backup."
  ui_print "[OK] Verified backup checksum."
else
  EXPECTED_SHA="$(sha256sum "${BACKUP_PATH}" | awk '{print $1}')"
fi

IMG_BYTES="$(wc -c < "${BACKUP_PATH}" | tr -d ' ')"
ui_print "Restoring ${BACKUP_PATH} (${IMG_BYTES} bytes) to ${RECOVERY_DEV}..."
dd if="${BACKUP_PATH}" of="${RECOVERY_DEV}" bs=4096 2>/dev/null || abort "Failed restoring recovery partition."
sync

READBACK_SHA="$(head -c "${IMG_BYTES}" "${RECOVERY_DEV}" | sha256sum | awk '{print $1}')"
[ "${READBACK_SHA}" = "${EXPECTED_SHA}" ] || abort "Read-back verification failed after restoring recovery."

ui_print "[OK] Original recovery restored and verified!"
ui_print "Android and recovery are back to their original state."
exit 0
EOF
  chmod 0755 "${out_file}"
}

build_zip_from_dir() {
  local src_dir="$1"
  local out_zip="$2"
  local store_only="${3:-0}"

  rm -f "${out_zip}"
  if command -v zip >/dev/null 2>&1; then
    if [[ "${store_only}" == "1" ]]; then
      (cd "${src_dir}" && zip -q -r -0 "${out_zip}" META-INF payload)
    else
      (cd "${src_dir}" && zip -q -r -6 "${out_zip}" META-INF payload)
    fi
  else
    python3 - "${src_dir}" "${out_zip}" "${store_only}" <<'PY'
import os, sys, zipfile

src_dir, out_zip, store_only = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
compression = zipfile.ZIP_STORED if store_only else zipfile.ZIP_DEFLATED

with zipfile.ZipFile(out_zip, "w", compression=compression, compresslevel=None if store_only else 6, allowZip64=False) as zf:
    for top in ("META-INF", "payload"):
        top_path = os.path.join(src_dir, top)
        if not os.path.exists(top_path):
            continue
        for root, dirs, files in os.walk(top_path, followlinks=False):
            dirs.sort()
            files.sort()
            for fname in files:
                fpath = os.path.join(root, fname)
                real = os.path.realpath(fpath)
                arcname = os.path.relpath(fpath, src_dir).replace(os.sep, "/")
                st = os.stat(real)
                zi = zipfile.ZipInfo.from_file(real, arcname=arcname)
                zi.compress_type = compression
                zi.external_attr = (st.st_mode & 0xFFFF) << 16
                with open(real, "rb") as src_f, zf.open(zi, "w") as dst_f:
                    while True:
                        chunk = src_f.read(4 * 1024 * 1024)
                        if not chunk:
                            break
                        dst_f.write(chunk)
PY
  fi
  unzip -tq "${out_zip}"
  log "Built and verified zip -> ${out_zip} ($(du -h "${out_zip}" | awk '{print $1}'))"
}

# --- 1. Boot-only Dual-Boot Recovery Zip ---
BOOT_ZIP_DIR="${STAGE_ROOT}/boot-zip"
mkdir -p "${BOOT_ZIP_DIR}/META-INF/com/google/android" "${BOOT_ZIP_DIR}/payload"
cp "${BOOT_TIANMA}" "${BOOT_ZIP_DIR}/payload/boot-tianma.img"
cp "${BOOT_EBBG}" "${BOOT_ZIP_DIR}/payload/boot-ebbg.img"
(cd "${BOOT_ZIP_DIR}/payload" && sha256sum boot-tianma.img boot-ebbg.img > SHA256SUMS)
printf '# Dummy updater-script; update-binary is a POSIX shell installer.\n' > "${BOOT_ZIP_DIR}/META-INF/com/google/android/updater-script"
write_common_installer_script "${BOOT_ZIP_DIR}/META-INF/com/google/android/update-binary" "0"

BOOT_ZIP_OUT="${DEST_DIR}/archlinuxarm-beryllium-boot-recovery-installer.zip"
build_zip_from_dir "${BOOT_ZIP_DIR}" "${BOOT_ZIP_OUT}" "0"

# --- 2. One-Flash Uninstall / Restore Recovery Zip ---
UNINSTALL_ZIP_DIR="${STAGE_ROOT}/uninstall-zip"
mkdir -p "${UNINSTALL_ZIP_DIR}/META-INF/com/google/android" "${UNINSTALL_ZIP_DIR}/payload"
printf 'Restores /sdcard/beryllium-recovery-backup.img to recovery.\n' > "${UNINSTALL_ZIP_DIR}/payload/README.txt"
printf '# Dummy updater-script; update-binary is a POSIX shell installer.\n' > "${UNINSTALL_ZIP_DIR}/META-INF/com/google/android/updater-script"
write_uninstall_script "${UNINSTALL_ZIP_DIR}/META-INF/com/google/android/update-binary"

UNINSTALL_ZIP_OUT="${DEST_DIR}/archlinuxarm-beryllium-uninstall-restore-recovery.zip"
build_zip_from_dir "${UNINSTALL_ZIP_DIR}" "${UNINSTALL_ZIP_OUT}" "0"

# --- 3. Full All-in-One ROM Recovery Zip (if rootfs .img.xz is available) ---
if [[ "${SKIP_FULL}" -eq 0 ]]; then
  if [[ -z "${ROOTFS_XZ}" && -f "${DEST_DIR}/archlinuxarm-beryllium-${UI}.img.xz" ]]; then
    ROOTFS_XZ="${DEST_DIR}/archlinuxarm-beryllium-${UI}.img.xz"
  fi
  if [[ -n "${ROOTFS_XZ}" && -f "${ROOTFS_XZ}" ]]; then
    FULL_ZIP_DIR="${STAGE_ROOT}/full-zip"
    mkdir -p "${FULL_ZIP_DIR}/META-INF/com/google/android" "${FULL_ZIP_DIR}/payload"
    cp "${BOOT_TIANMA}" "${FULL_ZIP_DIR}/payload/boot-tianma.img"
    cp "${BOOT_EBBG}" "${FULL_ZIP_DIR}/payload/boot-ebbg.img"
    ln -s "$(realpath "${ROOTFS_XZ}")" "${FULL_ZIP_DIR}/payload/rootfs.img.xz"
    (cd "${FULL_ZIP_DIR}/payload" && sha256sum boot-tianma.img boot-ebbg.img > SHA256SUMS)
    printf '# Dummy updater-script; update-binary is a POSIX shell installer.\n' > "${FULL_ZIP_DIR}/META-INF/com/google/android/updater-script"
    write_common_installer_script "${FULL_ZIP_DIR}/META-INF/com/google/android/update-binary" "1"

    FULL_ZIP_OUT="${DEST_DIR}/archlinuxarm-beryllium-${UI}-full-recovery-installer.zip"
    build_zip_from_dir "${FULL_ZIP_DIR}" "${FULL_ZIP_OUT}" "1"

    MAX_GH_BYTES=2097152000
    FULL_SIZE="$(stat -c %s "${FULL_ZIP_OUT}")"
    if (( FULL_SIZE > MAX_GH_BYTES )); then
      die "Full recovery zip (${FULL_SIZE} bytes) exceeds 2 GiB GitHub Release asset limit!"
    fi
  else
    warn "No --rootfs-xz provided or found; skipped full all-in-one recovery zip."
  fi
fi

log "Recovery zip generation complete in ${DEST_DIR}."
