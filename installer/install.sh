#!/usr/bin/env bash
set -euo pipefail

# Foolproof Guided Installer for Arch Linux ARM (Mainline) on Xiaomi Poco F1 (beryllium)
# Supports Linux and macOS. Automatically downloads Android platform-tools (adb/fastboot)
# and verified release assets from GitHub Releases if not already present locally.
# NEVER modifies Android's boot, system, vendor, or userdata partitions.

REPO="${BERYLLIUM_REPO:-bashar5764/Test}"
RELEASE_BASE_URL="${BERYLLIUM_RELEASE_URL:-https://github.com/${REPO}/releases/latest/download}"
UI="${UI:-phosh}"
CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/beryllium-arch-installer"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
LOCAL_RELEASE_DIR="${REPO_ROOT}/out/release"

ADB_BIN=""
FASTBOOT_BIN=""
PANEL=""
MODE=""
RESTORE_IMG=""

log()  { printf '\n\033[1;32m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\n\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
err()  { printf '\n\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
  cat <<EOF
Arch Linux ARM for Xiaomi Poco F1 (beryllium) — Guided Installer (Linux/macOS)

Usage: ./installer/install.sh [options]

Options:
  --mode <interactive|full|test-boot|recovery-only|restore>
                               Run a specific mode (default: interactive menu)
  --panel <tianma|ebbg>        Specify display panel explicitly (otherwise auto-detected)
  --restore-recovery <imgfile> Path to original recovery backup image for --mode restore
  --check-env                  Check OS, curl/xz/sha256 tools and exit without flashing
  -h, --help                   Show this help message

Examples:
  ./installer/install.sh
  ./installer/install.sh --mode test-boot
  ./installer/install.sh --mode restore --restore-recovery ~/beryllium-recovery-backup.img
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --panel) PANEL="$2"; shift 2 ;;
    --restore-recovery) RESTORE_IMG="$2"; shift 2 ;;
    --check-env) MODE="check-env"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1 (run with --help)" ;;
  esac
done

detect_os() {
  case "$(uname -s)" in
    Linux*)  echo "linux" ;;
    Darwin*) echo "darwin" ;;
    *) die "Unsupported OS: $(uname -s). On Windows, double-click INSTALL-WINDOWS.bat instead." ;;
  esac
}

OS_NAME="$(detect_os)"

sha256_file() {
  local f="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "${f}" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "${f}" | awk '{print $1}'
  else
    die "Neither sha256sum nor shasum found."
  fi
}

check_host_tools() {
  local missing=()
  for cmd in curl unzip xz; do
    command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
  done
  if (( ${#missing[@]} > 0 )); then
    die "Missing required tool(s): ${missing[*]}. Please install them with your package manager and re-run."
  fi
}

ensure_platform_tools() {
  if command -v fastboot >/dev/null 2>&1 && command -v adb >/dev/null 2>&1; then
    FASTBOOT_BIN="$(command -v fastboot)"
    ADB_BIN="$(command -v adb)"
    log "Using system adb/fastboot: ${FASTBOOT_BIN}"
    return 0
  fi

  local pt_dir="${CACHE_DIR}/platform-tools"
  if [[ -x "${pt_dir}/fastboot" && -x "${pt_dir}/adb" ]]; then
    FASTBOOT_BIN="${pt_dir}/fastboot"
    ADB_BIN="${pt_dir}/adb"
    log "Using cached Google Android platform-tools: ${FASTBOOT_BIN}"
    return 0
  fi

  mkdir -p "${CACHE_DIR}"
  local zip_url="https://dl.google.com/android/repository/platform-tools-latest-${OS_NAME}.zip"
  local zip_path="${CACHE_DIR}/platform-tools-${OS_NAME}.zip"
  log "Downloading official Google Android platform-tools (${OS_NAME})..."
  curl -fL --retry 3 --progress-bar "${zip_url}" -o "${zip_path}"
  rm -rf "${pt_dir}"
  unzip -oq "${zip_path}" -d "${CACHE_DIR}"
  rm -f "${zip_path}"
  [[ -x "${pt_dir}/fastboot" ]] || die "Failed to extract fastboot from Google platform-tools."
  FASTBOOT_BIN="${pt_dir}/fastboot"
  ADB_BIN="${pt_dir}/adb"
  log "Downloaded platform-tools ready."
}

ensure_asset() {
  local filename="$1"
  local target=""

  if [[ -f "${LOCAL_RELEASE_DIR}/${filename}" ]]; then
    target="${LOCAL_RELEASE_DIR}/${filename}"
  elif [[ -f "${REPO_ROOT}/out/${filename}" ]]; then
    target="${REPO_ROOT}/out/${filename}"
  else
    mkdir -p "${CACHE_DIR}/downloads"
    target="${CACHE_DIR}/downloads/${filename}"
    if [[ ! -f "${target}" ]]; then
      log "Downloading ${filename} from GitHub Releases (${REPO})..."
      curl -fL --retry 3 --progress-bar "${RELEASE_BASE_URL}/${filename}" -o "${target}.part"
      mv "${target}.part" "${target}"
    else
      log "Using cached download: ${target}"
    fi
  fi

  echo "${target}"
}

verify_asset_checksum() {
  local filepath="$1"
  local filename
  filename="$(basename "${filepath}")"
  local sums_file
  sums_file="$(ensure_asset "SHA256SUMS")"

  local expected actual
  expected="$(awk -v f="${filename}" '$2 == f || $2 == ("*" f) {print $1; exit}' "${sums_file}")"
  if [[ -z "${expected}" ]]; then
    warn "No entry for ${filename} in SHA256SUMS; skipping checksum match."
    return 0
  fi
  actual="$(sha256_file "${filepath}")"
  if [[ "${actual}" != "${expected}" ]]; then
    err "Checksum mismatch for ${filename}!"
    err "  Expected: ${expected}"
    err "  Actual:   ${actual}"
    if [[ "${filepath}" == "${CACHE_DIR}/downloads/"* ]]; then
      rm -f "${filepath}"
      err "Removed corrupted cached download. Re-run the installer to download cleanly."
    fi
    exit 1
  fi
  log "SHA-256 verified for ${filename}."
}

detect_panel_interactive() {
  if [[ "${PANEL}" == "tianma" || "${PANEL}" == "ebbg" ]]; then
    log "Using requested display panel: ${PANEL}"
    return 0
  fi

  # Try automatic detection over ADB if device is currently in Android or TWRP
  if [[ -n "${ADB_BIN}" ]] && "${ADB_BIN}" get-state >/dev/null 2>&1; then
    log "ADB device detected — reading display panel automatically..."
    local cmdline
    cmdline="$("${ADB_BIN}" shell cat /proc/cmdline 2>/dev/null || true)"
    if [[ "${cmdline}" == *"ft8719"* || "${cmdline}" == *"ebbg"* ]]; then
      PANEL="ebbg"
      log "Auto-detected panel: EBBG (FocalTech FT8719)"
      return 0
    elif [[ "${cmdline}" == *"nt36672a"* || "${cmdline}" == *"tianma"* ]]; then
      PANEL="tianma"
      log "Auto-detected panel: Tianma (Novatek NT36672A)"
      return 0
    fi
  fi

  echo ""
  echo "================================================================"
  echo " Step: Identify your Poco F1 Display Panel (Tianma vs EBBG)"
  echo "================================================================"
  echo "Poco F1 phones shipped with two different screens. Picking the wrong"
  echo "one won't brick your phone — it just stays blank until you flash the other."
  echo ""
  echo "How to check in 10 seconds on Android (no PC needed):"
  echo "  Option A: Dial  *#*#6484#*#*  -> '1. Check version info' -> 'LCM information'"
  echo "            - 'nt36672a' or 'tianma' -> Choose 1 (Tianma)"
  echo "            - 'ft8719' or 'ebbg'     -> Choose 2 (EBBG)"
  echo "  Option B: Connect phone in Android (USB Debugging ON) or TWRP and press 3 to retry auto-detect."
  echo ""
  while true; do
    read -r -p "Select your screen panel [1=Tianma, 2=EBBG, 3=Retry ADB auto-detect]: " choice
    case "${choice}" in
      1) PANEL="tianma"; return 0 ;;
      2) PANEL="ebbg"; return 0 ;;
      3)
        if "${ADB_BIN}" get-state >/dev/null 2>&1; then
          local cmdline
          cmdline="$("${ADB_BIN}" shell cat /proc/cmdline 2>/dev/null || true)"
          if [[ "${cmdline}" == *"ft8719"* || "${cmdline}" == *"ebbg"* ]]; then
            PANEL="ebbg"; log "Auto-detected panel: EBBG"; return 0
          elif [[ "${cmdline}" == *"nt36672a"* || "${cmdline}" == *"tianma"* ]]; then
            PANEL="tianma"; log "Auto-detected panel: Tianma"; return 0
          fi
        fi
        warn "Could not auto-detect via ADB yet. Make sure USB Debugging is enabled or pick 1/2."
        ;;
      *) echo "Please enter 1, 2, or 3." ;;
    esac
  done
}

wait_for_beryllium_fastboot() {
  echo ""
  echo "================================================================"
  echo " Connect your Poco F1 in FASTBOOT mode:"
  echo "   1. Power off your phone completely."
  echo "   2. Hold  VOLUME DOWN + POWER  until the FASTBOOT screen appears."
  echo "   3. Plug it into your computer with a USB data cable."
  echo "      (Tip: Use a USB 2.0 port if your phone doesn't appear.)"
  echo "================================================================"

  while true; do
    if "${FASTBOOT_BIN}" devices | grep -q 'fastboot'; then
      break
    fi
    read -r -p "Waiting for Fastboot device... Press ENTER once connected (or Ctrl+C to quit): " _
  done

  local product unlocked
  product="$("${FASTBOOT_BIN}" getvar product 2>&1 | awk -F': ' '/product:/{print $2}' | tr -d '\r\n' || true)"
  if [[ "${product}" != "beryllium" ]]; then
    die "SAFETY ABORT: Connected device is '${product:-unknown}', NOT 'beryllium' (Xiaomi Poco F1)!"
  fi
  log "Verified connected device: Xiaomi Poco F1 (beryllium)"

  unlocked="$("${FASTBOOT_BIN}" getvar unlocked 2>&1 | awk -F': ' '/unlocked:/{print $2}' | tr -d '\r\n' || true)"
  if [[ "${unlocked}" != "yes" ]]; then
    die "Your Poco F1 bootloader appears LOCKED (unlocked=${unlocked:-unknown}). You must unlock the bootloader via Xiaomi Mi Unlock before installing Arch Linux ARM."
  fi
  log "Verified bootloader status: UNLOCKED"
}

flash_microsd_interactive() {
  local rootfs_xz
  rootfs_xz="$(ensure_asset "archlinuxarm-beryllium-${UI}.img.xz")"
  verify_asset_checksum "${rootfs_xz}"

  echo ""
  echo "================================================================"
  echo " Step: Flash Arch Linux ARM to your microSD Card (8 GB+ required)"
  echo "================================================================"
  echo "Insert your microSD card into your computer's card reader now."
  read -r -p "Press ENTER to scan removable drives (or type 'skip' if you already flashed it with BalenaEtcher): " skip_sd
  if [[ "${skip_sd}" == "skip" ]]; then
    log "Skipping microSD write as requested."
    return 0
  fi

  local sd_dev=""
  if [[ "${OS_NAME}" == "linux" ]]; then
    echo ""
    echo "Detected removable external drives:"
    lsblk -dn -o PATH,SIZE,MODEL,TRAN,RM | awk '$5 == "1" || $4 == "usb" || $4 == "mmc" {print "  " $0}'
    echo ""
    read -r -p "Enter the EXACT removable device path (example: /dev/sdb or /dev/mmcblk0): " sd_dev
    [[ -b "${sd_dev}" ]] || die "Device not found: ${sd_dev}"

    # Refuse OS root disk
    local root_src root_pk
    root_src="$(findmnt -n -o SOURCE /)"
    root_pk="$(lsblk -no PKNAME "${root_src}" 2>/dev/null || true)"
    if [[ "${sd_dev}" == "${root_src}" || "${sd_dev}" == "/dev/${root_pk}" ]]; then
      die "SAFETY ABORT: ${sd_dev} is your computer's OS disk!"
    fi

    echo ""
    warn "ALL DATA ON ${sd_dev} WILL BE PERMANENTLY ERASED!"
    read -r -p "Type YES (all caps) to flash Arch Linux ARM onto ${sd_dev}: " confirm
    [[ "${confirm}" == "YES" ]] || die "Aborted safely by user."

    log "Unmounting any mounted partitions on ${sd_dev}..."
    for p in "${sd_dev}"*; do
      umount "${p}" 2>/dev/null || sudo umount "${p}" 2>/dev/null || true
    done

    log "Writing Arch Linux ARM rootfs to ${sd_dev} (takes 2-5 minutes)..."
    if [[ -w "${sd_dev}" ]]; then
      xz -dc "${rootfs_xz}" | dd of="${sd_dev}" bs=4M conv=fsync status=progress
    else
      xz -dc "${rootfs_xz}" | sudo dd of="${sd_dev}" bs=4M conv=fsync status=progress
    fi
    sync
    log "microSD card written and synced! You may now safely remove it and insert it into your Poco F1."
  else
    echo ""
    echo "Detected external drives (macOS):"
    diskutil list external
    echo ""
    read -r -p "Enter the external disk identifier (example: /dev/disk2): " sd_dev
    [[ "${sd_dev}" == /dev/disk* ]] || die "Invalid disk path: ${sd_dev}"
    [[ "${sd_dev}" != "/dev/disk0" && "${sd_dev}" != "/dev/disk1" ]] || die "SAFETY ABORT: Refusing internal disk ${sd_dev}!"

    warn "ALL DATA ON ${sd_dev} WILL BE PERMANENTLY ERASED!"
    read -r -p "Type YES (all caps) to flash Arch Linux ARM onto ${sd_dev}: " confirm
    [[ "${confirm}" == "YES" ]] || die "Aborted safely by user."

    diskutil unmountDisk "${sd_dev}"
    local raw_dev="${sd_dev/\/dev\/disk/\/dev\/rdisk}"
    log "Writing Arch Linux ARM rootfs to ${raw_dev} (requires sudo password)..."
    xz -dc "${rootfs_xz}" | sudo dd of="${raw_dev}" bs=4m
    sync
    diskutil eject "${sd_dev}" || true
    log "microSD card written and ejected! Insert it into your Poco F1 now."
  fi
}

run_test_boot() {
  detect_panel_interactive
  local boot_img
  boot_img="$(ensure_asset "boot-${PANEL}.img")"
  verify_asset_checksum "${boot_img}"
  wait_for_beryllium_fastboot

  log "Starting ZERO-RISK temporary test boot (nothing is flashed to your phone)..."
  "${FASTBOOT_BIN}" boot "${boot_img}"
  log "Test boot sent! Your Poco F1 should start Arch Linux ARM now. Rebooting normally returns straight to Android."
}

run_flash_recovery() {
  detect_panel_interactive
  local boot_img
  boot_img="$(ensure_asset "boot-${PANEL}.img")"
  verify_asset_checksum "${boot_img}"
  wait_for_beryllium_fastboot

  echo ""
  echo "Ready to flash ${boot_img} to your Poco F1's 'recovery' partition."
  echo "  - Android's 'boot' and 'userdata' partitions are NEVER modified."
  echo "  - Normal Power button  -> Android"
  echo "  - Hold Vol-Up + Power  -> Arch Linux ARM"
  read -r -p "Type YES to flash the dual-boot recovery slot: " confirm
  [[ "${confirm}" == "YES" ]] || die "Aborted safely by user."

  "${FASTBOOT_BIN}" flash recovery "${boot_img}"
  echo ""
  log "ALL DONE! Your Poco F1 is now dual-boot ready:"
  echo "  1. Make sure your flashed microSD card is inserted in the phone."
  echo "  2. Hold  VOLUME UP + POWER  until the POCO logo appears to boot Arch Linux ARM!"
  echo "     (First boot extracts firmware automatically and reboots once — wait ~2 minutes.)"
  echo "  3. Default login PIN/password: 123456 (change it via 'passwd' in Console)."
  echo "  4. To boot Android anytime: just press Power normally."
}

run_restore_recovery() {
  if [[ -z "${RESTORE_IMG}" ]]; then
    read -r -p "Enter path to your original stock/TWRP recovery .img file: " RESTORE_IMG
  fi
  [[ -f "${RESTORE_IMG}" ]] || die "Recovery image file not found: ${RESTORE_IMG}"
  wait_for_beryllium_fastboot
  read -r -p "Type YES to restore ${RESTORE_IMG} to the 'recovery' partition: " confirm
  [[ "${confirm}" == "YES" ]] || die "Aborted safely by user."
  "${FASTBOOT_BIN}" flash recovery "${RESTORE_IMG}"
  log "Original recovery restored! Arch Linux ARM dual-boot has been cleanly removed."
}

# --- Entrypoint ---
check_host_tools
if [[ "${MODE}" == "check-env" ]]; then
  log "Environment check passed (OS=${OS_NAME}, curl/unzip/xz available)."
  exit 0
fi

echo "=================================================================="
echo "   Arch Linux ARM (Mainline) — Xiaomi Poco F1 (beryllium)"
echo "   Foolproof Dual-Boot Installer (Android Stays 100% Untouched)"
echo "=================================================================="

ensure_platform_tools

if [[ -z "${MODE}" || "${MODE}" == "interactive" ]]; then
  echo ""
  echo "Choose what you want to do:"
  echo "  1) Full Dual-Boot Install (Flash microSD + Flash Dual-Boot Recovery) [Recommended]"
  echo "  2) Zero-Risk Test Boot (Try Arch Linux via USB without flashing anything)"
  echo "  3) Flash Dual-Boot Boot Image Only (I already flashed my microSD card)"
  echo "  4) Uninstall Arch Linux (Restore my stock/TWRP recovery image)"
  echo ""
  read -r -p "Enter choice [1-4]: " menu_choice
  case "${menu_choice}" in
    1) MODE="full" ;;
    2) MODE="test-boot" ;;
    3) MODE="recovery-only" ;;
    4) MODE="restore" ;;
    *) die "Invalid choice." ;;
  esac
fi

case "${MODE}" in
  full)
    flash_microsd_interactive
    run_flash_recovery
    ;;
  test-boot)
    run_test_boot
    ;;
  recovery-only)
    run_flash_recovery
    ;;
  restore)
    run_restore_recovery
    ;;
  *)
    die "Unknown mode: ${MODE}"
    ;;
esac
