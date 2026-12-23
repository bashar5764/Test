#!/usr/bin/env bash
set -euo pipefail

STAMP="/var/lib/beryllium/.firmware-extracted"
ATTEMPTS_FILE="/var/lib/beryllium/.firmware-attempts"
MAX_ATTEMPTS=2
mkdir -p "$(dirname "${STAMP}")"

ensure_xiaomi_symlink() {
  local base
  for base in /usr/lib/firmware/updates/qcom/sdm845 /usr/lib/firmware/qcom/sdm845; do
    if [[ -d "${base}/beryllium" && ! -e "${base}/Xiaomi/beryllium" ]]; then
      mkdir -p "${base}/Xiaomi"
      ln -s ../beryllium "${base}/Xiaomi/beryllium"
    fi
  done
}

if [[ -f "/usr/lib/firmware/qcom/sdm845/beryllium/a630_zap.mbn" ]] || \
   [[ -f "/usr/lib/firmware/updates/qcom/sdm845/beryllium/a630_zap.mbn" ]]; then
  echo "beryllium-firstboot-firmware: Proprietary firmware already present."
  ensure_xiaomi_symlink
  touch "${STAMP}"
  exit 0
fi

ATTEMPTS=0
if [[ -f "${ATTEMPTS_FILE}" ]]; then
  ATTEMPTS="$(cat "${ATTEMPTS_FILE}" 2>/dev/null || echo 0)"
fi
if (( ATTEMPTS >= MAX_ATTEMPTS )); then
  echo "beryllium-firstboot-firmware: Reached max attempts (${MAX_ATTEMPTS}); skipping to avoid reboot loop. Run 'sudo beryllium-doctor --fix' manually." >&2
  exit 0
fi
echo $((ATTEMPTS + 1)) > "${ATTEMPTS_FILE}"

if ! command -v droid-juicer >/dev/null 2>&1; then
  echo "beryllium-firstboot-firmware: droid-juicer not installed; stage firmware offline or install droid-juicer." >&2
  exit 0
fi

echo "beryllium-firstboot-firmware: Running droid-juicer to extract firmware from Android partitions..."
if droid-juicer; then
  ensure_xiaomi_symlink
  if [[ -f "/usr/lib/firmware/qcom/sdm845/beryllium/a630_zap.mbn" ]] || \
     [[ -f "/usr/lib/firmware/updates/qcom/sdm845/beryllium/a630_zap.mbn" ]]; then
    touch "${STAMP}"
    echo "beryllium-firstboot-firmware: Firmware extracted successfully; rebooting once to load all subsystems..."
    sync
    systemctl reboot --no-block
  else
    echo "beryllium-firstboot-firmware: droid-juicer exited 0 but a630_zap.mbn not found; check 'beryllium-doctor'." >&2
  fi
else
  echo "beryllium-firstboot-firmware: droid-juicer returned non-zero; check journalctl -u beryllium-firstboot-firmware." >&2
fi
