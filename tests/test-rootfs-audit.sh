#!/usr/bin/env bash
set -euo pipefail

# Deep stability audit of the assembled Arch Linux ARM rootfs and final 4K-ext4 image
# for Xiaomi Poco F1 (beryllium). Runs inside the Docker builder container.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../scripts/common.sh
source "${SCRIPT_DIR}/../scripts/common.sh"

ROOTFS_DIR="${WORK_DIR}/rootfs-${UI}"
OUT_RAW="${OUT_DIR}/archlinuxarm-beryllium-${UI}.img"

[[ -d "${ROOTFS_DIR}/etc" ]] || die "Rootfs directory not found: ${ROOTFS_DIR}"
[[ -f "${OUT_RAW}" ]] || die "Built rootfs image not found: ${OUT_RAW}"

echo "=== Deep Stability Audit for Xiaomi Poco F1 Arch Linux ARM (UI=${UI}) ==="

# 1. Verify networkd boot-stall services are masked and disabled
for masked_unit in systemd-networkd-wait-online.service NetworkManager-wait-online.service; do
  target="$(readlink "${ROOTFS_DIR}/etc/systemd/system/${masked_unit}" 2>/dev/null || true)"
  if [[ "${target}" != "/dev/null" ]]; then
    die "Expected ${masked_unit} to be masked (-> /dev/null), got '${target:-not masked}'!"
  fi
done
if [[ -L "${ROOTFS_DIR}/etc/systemd/system/multi-user.target.wants/systemd-networkd.service" ]] || \
   [[ -L "${ROOTFS_DIR}/etc/systemd/system/sockets.target.wants/systemd-networkd.socket" ]]; then
  die "systemd-networkd should be disabled so it does not conflict with NetworkManager!"
fi
echo "[PASS] Offline boot-stall services masked and systemd-networkd disabled."

# 2. Verify all required daily-driver, DNS, Qualcomm, and recovery services are enabled
REQUIRED_ENABLED=(
  "multi-user.target.wants/NetworkManager.service"
  "sysinit.target.wants/systemd-resolved.service"
  "bluetooth.target.wants/bluetooth.service"
  "multi-user.target.wants/sshd.service"
  "multi-user.target.wants/ModemManager.service"
  "multi-user.target.wants/qrtr-ns.service"
  "multi-user.target.wants/rmtfs.service"
  "multi-user.target.wants/pd-mapper.service"
  "multi-user.target.wants/tqftpserv.service"
  "multi-user.target.wants/beryllium-usb-gadget.service"
  "multi-user.target.wants/beryllium-resize-rootfs.service"
  "multi-user.target.wants/beryllium-firstboot-firmware.service"
)
for rel in "${REQUIRED_ENABLED[@]}"; do
  if [[ ! -L "${ROOTFS_DIR}/etc/systemd/system/${rel}" ]]; then
    die "Required systemd unit not enabled: ${rel}"
  fi
done
if [[ "${UI}" == "phosh" ]]; then
  [[ -L "${ROOTFS_DIR}/etc/systemd/system/display-manager.service" ]] || die "display-manager.service (greetd) not enabled!"
  grep -q 'XDG_CURRENT_DESKTOP=Phosh:GNOME.*phosh-session' "${ROOTFS_DIR}/etc/greetd/config.toml" || die "greetd config missing XDG_CURRENT_DESKTOP=Phosh:GNOME phosh-session!"
  grep -q 'XDG_CURRENT_DESKTOP=.*Phosh:GNOME' "${ROOTFS_DIR}/etc/profile.d/beryllium-wayland.sh" || die "beryllium-wayland.sh missing XDG_CURRENT_DESKTOP=Phosh:GNOME!"
fi
echo "[PASS] All required systemd services and display manager config verified."

# 3. Verify clean CA trust store (catches p11-kit chroot CA bind-mount bugs)
CA_BUNDLE="${ROOTFS_DIR}/etc/ca-certificates/extracted/tls-ca-bundle.pem"
[[ -s "${CA_BUNDLE}" ]] || die "CA bundle missing or empty: ${CA_BUNDLE}"
grep -q "BEGIN CERTIFICATE" "${CA_BUNDLE}" || die "CA bundle does not contain valid PEM certificates!"
[[ -L "${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt" ]] || die "/etc/ssl/certs/ca-certificates.crt symlink missing!"
echo "[PASS] System CA certificate bundle is clean and non-empty ($(stat -c %s "${CA_BUNDLE}") bytes)."

# 4. Verify target cleanliness (no build-only leftovers)
[[ ! -e "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static" ]] || die "Build-only qemu-aarch64-static left inside target rootfs!"
if grep -q '^DisableSandbox' "${ROOTFS_DIR}/etc/pacman.conf"; then
  die "Build-only DisableSandbox left in target /etc/pacman.conf!"
fi
if grep -q '^\[beryllium\]' "${ROOTFS_DIR}/etc/pacman.conf"; then
  die "Local file:///pkg-repo [beryllium] stanza left in target /etc/pacman.conf!"
fi
grep -q "LABEL=${ROOTFS_LABEL}" "${ROOTFS_DIR}/etc/fstab" || die "/etc/fstab missing LABEL=${ROOTFS_LABEL}!"
[[ "$(readlink "${ROOTFS_DIR}/etc/resolv.conf")" == "/run/systemd/resolve/stub-resolv.conf" ]] || die "/etc/resolv.conf symlink mismatch!"
echo "[PASS] Target rootfs hygiene verified (no build-only leftovers)."

# 5. Verify daily-driver binaries, diagnostic CLI, kernel, DTBs & initramfs contents
REQUIRED_BINS=(
  /usr/bin/beryllium-doctor
  /usr/lib/beryllium/usb-gadget.sh
  /usr/lib/beryllium/resize-rootfs.sh
  /usr/lib/beryllium/firstboot-firmware.sh
  /usr/lib/beryllium/firstboot-welcome.sh
  /usr/lib/beryllium/repack-bootimg.sh
  /usr/bin/droid-juicer
  /usr/bin/pil-squasher
  /usr/bin/nmcli
  /usr/bin/mmcli
)
if [[ "${UI}" == "phosh" ]]; then
  REQUIRED_BINS+=(
    /usr/bin/phosh-session
    /usr/bin/phoc
    /usr/bin/gnome-calls
    /usr/bin/chatty
    /usr/bin/firefox
    /usr/bin/gnome-contacts
    /usr/bin/gnome-clocks
    /usr/bin/gnome-calculator
    /usr/bin/nautilus
    /usr/bin/loupe
    /usr/bin/notify-send
  )
fi
for b in "${REQUIRED_BINS[@]}"; do
  [[ -x "${ROOTFS_DIR}${b}" ]] || die "Missing executable in rootfs: ${b}"
done
if [[ "${UI}" == "phosh" ]]; then
  [[ -f "${ROOTFS_DIR}/usr/share/backgrounds/gnome/blobs-d.svg" ]] || die "Missing gnome-backgrounds wallpaper blobs-d.svg!"
  [[ -f "${ROOTFS_DIR}/usr/share/glib-2.0/schemas/90_beryllium.gschema.override" ]] || die "Missing 90_beryllium.gschema.override!"
fi
grep -E '^network:.*\balarm\b' "${ROOTFS_DIR}/etc/group" >/dev/null || die "Default user alarm missing from 'network' group!"
grep -E '^rfkill:.*\balarm\b' "${ROOTFS_DIR}/etc/group" >/dev/null || die "Default user alarm missing from 'rfkill' group!"
[[ -f "${ROOTFS_DIR}/boot/Image-beryllium" ]] || die "Missing kernel /boot/Image-beryllium"
[[ -f "${ROOTFS_DIR}/boot/dtbs/qcom/sdm845-xiaomi-beryllium-tianma.dtb" ]] || die "Missing Tianma DTB"
[[ -f "${ROOTFS_DIR}/boot/dtbs/qcom/sdm845-xiaomi-beryllium-ebbg.dtb" ]] || die "Missing EBBG DTB"
[[ -s "${ROOTFS_DIR}/boot/initramfs-linux-beryllium.img" ]] || die "Missing initramfs-linux-beryllium.img"
echo "[PASS] All daily-driver binaries, beryllium-doctor, kernel, and dual-panel DTBs present."

# 6. Verify systemd units & beryllium-doctor inside aarch64 chroot via QEMU
QEMU_BIN="$(command -v qemu-aarch64-static || true)"
if [[ -n "${QEMU_BIN}" && "$(id -u)" -eq 0 ]]; then
  ensure_qemu_binfmt
  cp "${QEMU_BIN}" "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
  trap 'rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"' EXIT

  chroot "${ROOTFS_DIR}" /usr/bin/beryllium-doctor --help >/dev/null
  chroot "${ROOTFS_DIR}" /usr/bin/systemd-analyze verify \
    /etc/systemd/system/beryllium-usb-gadget.service \
    /etc/systemd/system/beryllium-resize-rootfs.service \
    /etc/systemd/system/beryllium-firstboot-firmware.service

  rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
  trap - EXIT
  echo "[PASS] aarch64 QEMU verification passed (beryllium-doctor --help & systemd-analyze verify)."
fi

# 7. Verify ext4 filesystem integrity, 4K block size, and ARCH_ROOT label
e2fsck -fn "${OUT_RAW}"
TUNE_OUT="$(tune2fs -l "${OUT_RAW}")"
echo "${TUNE_OUT}" | grep -q "Block size:.*4096" || die "Rootfs image block size is NOT 4096!"
echo "${TUNE_OUT}" | grep -q "Filesystem volume name:.*${ROOTFS_LABEL}" || die "Rootfs image label is NOT ${ROOTFS_LABEL}!"
echo "[PASS] Final 4K-ext4 image passed e2fsck -fn and label=${ROOTFS_LABEL} checks."

echo "=== DEEP ROOTFS STABILITY AUDIT PASSED ==="
