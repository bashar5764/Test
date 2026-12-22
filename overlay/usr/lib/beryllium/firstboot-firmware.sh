#!/usr/bin/env bash
set -euo pipefail

STAMP="/var/lib/beryllium/.firmware-extracted"
mkdir -p "$(dirname "${STAMP}")"

if [[ -f "/usr/lib/firmware/qcom/sdm845/beryllium/a630_zap.mbn" ]] || \
   [[ -f "/usr/lib/firmware/updates/qcom/sdm845/beryllium/a630_zap.mbn" ]]; then
  echo "beryllium-firstboot-firmware: Proprietary firmware already present."
  touch "${STAMP}"
  exit 0
fi

if ! command -v droid-juicer >/dev/null 2>&1; then
  echo "beryllium-firstboot-firmware: droid-juicer not installed; stage firmware offline or install droid-juicer." >&2
  exit 0
fi

echo "beryllium-firstboot-firmware: Running droid-juicer to extract firmware from Android partitions..."
if droid-juicer; then
  touch "${STAMP}"
  # Symlink /usr/lib/firmware/updates/qcom/sdm845/beryllium if kernel searches Xiaomi/beryllium
  if [[ -d "/usr/lib/firmware/updates/qcom/sdm845/beryllium" ]] && \
     [[ ! -e "/usr/lib/firmware/updates/qcom/sdm845/Xiaomi/beryllium" ]]; then
    mkdir -p "/usr/lib/firmware/updates/qcom/sdm845/Xiaomi"
    ln -s ../beryllium "/usr/lib/firmware/updates/qcom/sdm845/Xiaomi/beryllium"
  fi
  echo "beryllium-firstboot-firmware: Firmware extracted successfully; rebooting once to load all subsystems..."
  sync
  systemctl reboot --no-block
else
  echo "beryllium-firstboot-firmware: droid-juicer returned non-zero; check journalctl -u beryllium-firstboot-firmware." >&2
fi
