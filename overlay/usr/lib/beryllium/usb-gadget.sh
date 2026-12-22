#!/usr/bin/env bash
set -euo pipefail

GADGET_DIR="/sys/kernel/config/usb_gadget/beryllium"
USB_IP="172.16.42.1"
USB_MASK="24"
DHCP_RANGE="172.16.42.2,172.16.42.20,12h"
DNSMASQ_PID="/run/beryllium-usb-dnsmasq.pid"

start_gadget() {
  modprobe libcomposite || true

  if ! mountpoint -q /sys/kernel/config; then
    mount -t configfs none /sys/kernel/config || true
  fi

  local udc
  udc="$(find /sys/class/udc -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | head -n 1 || true)"
  if [[ -z "${udc}" ]]; then
    echo "beryllium-usb-gadget: No UDC controller found; skipping." >&2
    exit 0
  fi

  mkdir -p "${GADGET_DIR}"
  echo 0x1d6b > "${GADGET_DIR}/idVendor"   # Linux Foundation
  echo 0x0104 > "${GADGET_DIR}/idProduct"  # Multifunction Composite Gadget
  echo 0x0100 > "${GADGET_DIR}/bcdDevice"
  echo 0x0200 > "${GADGET_DIR}/bcdUSB"

  mkdir -p "${GADGET_DIR}/strings/0x409"
  echo "beryllium-arch" > "${GADGET_DIR}/strings/0x409/serialnumber"
  echo "Xiaomi" > "${GADGET_DIR}/strings/0x409/manufacturer"
  echo "Poco F1 Arch Linux ARM" > "${GADGET_DIR}/strings/0x409/product"

  mkdir -p "${GADGET_DIR}/configs/c.1/strings/0x409"
  echo "RNDIS+ECM Network" > "${GADGET_DIR}/configs/c.1/strings/0x409/configuration"
  echo 500 > "${GADGET_DIR}/configs/c.1/MaxPower"

  # Prefer RNDIS for broadest Linux/Windows/macOS compatibility
  mkdir -p "${GADGET_DIR}/functions/rndis.usb0"
  echo "02:f1:be:84:50:10" > "${GADGET_DIR}/functions/rndis.usb0/dev_addr"
  echo "02:f1:be:84:50:11" > "${GADGET_DIR}/functions/rndis.usb0/host_addr"

  if [[ ! -L "${GADGET_DIR}/configs/c.1/rndis.usb0" ]]; then
    ln -s "${GADGET_DIR}/functions/rndis.usb0" "${GADGET_DIR}/configs/c.1/rndis.usb0"
  fi

  echo "${udc}" > "${GADGET_DIR}/UDC"

  # Wait briefly for usb0 interface
  for _ in $(seq 1 20); do
    if ip link show usb0 >/dev/null 2>&1; then
      break
    fi
    sleep 0.2
  done

  if ip link show usb0 >/dev/null 2>&1; then
    ip addr replace "${USB_IP}/${USB_MASK}" dev usb0
    ip link set usb0 up

    if command -v dnsmasq >/dev/null 2>&1; then
      dnsmasq \
        --interface=usb0 \
        --bind-interfaces \
        --port=0 \
        --dhcp-range="${DHCP_RANGE}" \
        --dhcp-option=3 \
        --dhcp-option=6 \
        --pid-file="${DNSMASQ_PID}" || true
    fi
  fi
}

stop_gadget() {
  if [[ -f "${DNSMASQ_PID}" ]]; then
    kill "$(cat "${DNSMASQ_PID}")" 2>/dev/null || true
    rm -f "${DNSMASQ_PID}"
  fi
  if [[ -f "${GADGET_DIR}/UDC" ]]; then
    echo "" > "${GADGET_DIR}/UDC" || true
  fi
  rm -f "${GADGET_DIR}/configs/c.1/rndis.usb0" || true
  rmdir "${GADGET_DIR}/configs/c.1/strings/0x409" 2>/dev/null || true
  rmdir "${GADGET_DIR}/configs/c.1" 2>/dev/null || true
  rmdir "${GADGET_DIR}/functions/rndis.usb0" 2>/dev/null || true
  rmdir "${GADGET_DIR}/strings/0x409" 2>/dev/null || true
  rmdir "${GADGET_DIR}" 2>/dev/null || true
}

case "${1:-start}" in
  start) start_gadget ;;
  stop) stop_gadget ;;
  *)
    echo "Usage: $0 {start|stop}" >&2
    exit 1
    ;;
esac
