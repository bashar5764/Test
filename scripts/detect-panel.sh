#!/usr/bin/env bash
set -euo pipefail

# Identifies whether an attached Xiaomi Poco F1 (beryllium) has a Tianma (nt36672a)
# or EBBG (ft8719) display/touchscreen panel so the user flashes the right boot image.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

usage() {
  cat <<EOF
Usage: $0 [--manual]

Detects your Xiaomi Poco F1 display panel variant (Tianma vs EBBG) over ADB
(while booted in Android with USB Debugging enabled, or in TWRP recovery).

Options:
  --manual   Print manual detection commands without querying ADB
EOF
}

print_manual_guide() {
  cat <<'EOF'
Manual Panel Identification (Xiaomi Poco F1 / beryllium)
========================================================
Method 1 — From Android (no root required, via Termux or adb shell):
  cat /proc/cmdline | tr ' ' '\n' | grep dsi_display

  Look for:
    * "tianma" or "nt36672a" -> Your panel is TIANMA -> flash: out/boot-tianma.img
    * "ebbg"   or "ft8719"   -> Your panel is EBBG   -> flash: out/boot-ebbg.img

Method 2 — From Android Settings (CIT hardware menu):
  Dial *#*#6484#*#* -> Version Information -> LCM / TP vendor:
    * tianma / novatek / nt36672 -> flash: out/boot-tianma.img
    * ebbg / focaltech / ft8719  -> flash: out/boot-ebbg.img

Method 3 — Safe trial with fastboot boot (non-destructive):
  fastboot boot out/boot-tianma.img
  If display/touchscreen stays blank, reboot to fastboot and run:
  fastboot boot out/boot-ebbg.img
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ "${1:-}" == "--manual" ]]; then
  print_manual_guide
  exit 0
fi

require_cmd adb

log "Waiting for Poco F1 over ADB (Android USB debugging or TWRP)..."
if ! adb get-state >/dev/null 2>&1; then
  warn "No ADB device detected."
  print_manual_guide
  exit 1
fi

CMDLINE="$(adb shell cat /proc/cmdline 2>/dev/null || true)"
if [[ "${CMDLINE}" =~ ebbg|ft8719 ]]; then
  log "Detected panel variant: EBBG (ft8719)"
  echo "  -> Use boot image: out/boot-ebbg.img"
elif [[ "${CMDLINE}" =~ tianma|nt36672 ]]; then
  log "Detected panel variant: TIANMA (nt36672a)"
  echo "  -> Use boot image: out/boot-tianma.img"
else
  warn "Could not identify panel from /proc/cmdline."
  echo "Raw cmdline snippet:"
  printf '%s\n' "${CMDLINE}" | tr ' ' '\n' | grep -iE 'dsi|panel|lcd|touch' || true
  echo ""
  print_manual_guide
  exit 1
fi
