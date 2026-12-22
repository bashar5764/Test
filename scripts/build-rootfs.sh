#!/usr/bin/env bash
set -euo pipefail

# Assembles the Arch Linux ARM aarch64 rootfs for Xiaomi Poco F1 (beryllium),
# configures DanctNIX + local beryllium packages, installs the requested mobile UI,
# generates initramfs via mkinitcpio, and packs a 4K-block ext4 image labeled ARCH_ROOT.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd curl
require_cmd mkfs.ext4
require_cmd truncate

if [[ "$(id -u)" -ne 0 ]]; then
  die "build-rootfs.sh must run as root (inside the Docker builder container)."
fi

case "${UI}" in
  phosh|plasma-mobile|sxmo|headless) ;;
  *) die "Unsupported UI='${UI}'. Choose one of: phosh, plasma-mobile, sxmo, headless" ;;
esac

ROOTFS_DIR="${WORK_DIR}/rootfs-${UI}"
TARBALL="${WORK_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"
QEMU_BIN="$(command -v qemu-aarch64-static || true)"
[[ -n "${QEMU_BIN}" ]] || die "qemu-aarch64-static not found."
[[ -f "${PKG_REPO_DIR}/beryllium.db.tar.gz" ]] || die "Local package repo missing. Run scripts/build-packages.sh first."

mkdir -p "${WORK_DIR}" "${OUT_DIR}" "${BUILD_DIR}/kernel-out"

if [[ ! -f "${TARBALL}" ]]; then
  log "Downloading Arch Linux ARM aarch64 tarball..."
  curl -fsSL --retry 3 "${ALARM_TARBALL_URL}" -o "${TARBALL}"
fi

cleanup() {
  for mnt in "${ROOTFS_DIR}/pkg-repo" "${ROOTFS_DIR}/dev/pts" "${ROOTFS_DIR}/dev" "${ROOTFS_DIR}/sys" "${ROOTFS_DIR}/proc"; do
    if mountpoint -q "${mnt}" 2>/dev/null; then
      umount -lf "${mnt}" || true
    fi
  done
}
trap cleanup EXIT

rm -rf "${ROOTFS_DIR}"
mkdir -p "${ROOTFS_DIR}"
log "Extracting base Arch Linux ARM rootfs into ${ROOTFS_DIR}..."
bsdtar -xpf "${TARBALL}" -C "${ROOTFS_DIR}" || tar --numeric-owner -xpf "${TARBALL}" -C "${ROOTFS_DIR}"

cp "${QEMU_BIN}" "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
cp /etc/resolv.conf "${ROOTFS_DIR}/etc/resolv.conf"

# Configure DanctNIX mobile repo + local beryllium repo in pacman.conf
cat >> "${ROOTFS_DIR}/etc/pacman.conf" <<EOF

[danctnix]
Server = ${DANCTNIX_REPO_URL}

[beryllium]
SigLevel = Optional TrustAll
Server = file:///pkg-repo
EOF

mkdir -p "${ROOTFS_DIR}/pkg-repo"
mount --bind "${PKG_REPO_DIR}" "${ROOTFS_DIR}/pkg-repo"
mount -t proc proc "${ROOTFS_DIR}/proc"
mount -t sysfs sys "${ROOTFS_DIR}/sys"
mount --bind /dev "${ROOTFS_DIR}/dev"
mount --bind /dev/pts "${ROOTFS_DIR}/dev/pts"

# Select UI package list & display manager service
UI_PACKAGES=()
UI_SERVICE=""
case "${UI}" in
  phosh)
    UI_PACKAGES=(
      phosh phoc phosh-osk-stevia phosh-mobile-settings phosh-ui-meta
      calls chatty gnome-console gnome-control-center firefox
    )
    UI_SERVICE="phosh.service"
    ;;
  plasma-mobile)
    UI_PACKAGES=(
      plasma-mobile plasma-nm maliit-keyboard plasma-dialer
      spacebar angelfish konsole sddm
    )
    UI_SERVICE="sddm.service"
    ;;
  sxmo)
    UI_PACKAGES=(
      sxmo-ui-meta sxmo-utils sxmo-utils-sway sxmo-sway sxmo-settings foot greetd
    )
    UI_SERVICE="greetd.service"
    ;;
  headless)
    UI_PACKAGES=(tmux htop vim)
    UI_SERVICE=""
    ;;
esac

CORE_PACKAGES=(
  linux-beryllium
  beryllium-ucm
  beryllium-config
  beryllium-firmware
  qrtr
  rmtfs
  pd-mapper
  tqftpserv
  droid-juicer
  pil-squasher
  mesa
  vulkan-freedreno
  linux-firmware-qcom
  linux-firmware-atheros
  networkmanager
  bluez
  bluez-utils
  pipewire
  pipewire-alsa
  pipewire-pulse
  wireplumber
  modemmanager
  callaudiod
  iio-sensor-proxy
  feedbackd
  feedbackd-device-themes
  libcamera
  pipewire-libcamera
  v4l-utils
  openssh
  dnsmasq
  sudo
  zram-generator
  e2fsprogs
  mkinitcpio
  android-tools
)

log "Installing Arch Linux ARM + DanctNIX + beryllium packages (UI=${UI})..."
chroot "${ROOTFS_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin HOME=/root /bin/bash -euo pipefail -c "
  pacman-key --init
  pacman-key --populate archlinuxarm

  # Bootstrap DanctNIX keyring before full sync
  curl -fsSL https://archmobile.mirror.danctnix.org/danctnix/aarch64/danctnix-keyring-2-1-any.pkg.tar.xz -o /tmp/danctnix-keyring.pkg.tar.xz
  pacman -U --noconfirm /tmp/danctnix-keyring.pkg.tar.xz
  rm -f /tmp/danctnix-keyring.pkg.tar.xz
  pacman-key --populate danctnix

  # Replace generic ALARM kernel with mainline linux-beryllium
  pacman -Rdd --noconfirm linux-aarch64 || true

  pacman -Syu --noconfirm --needed ${CORE_PACKAGES[*]} ${UI_PACKAGES[*]}

  # Configure hostname, locale, and fstab (LABEL=ARCH_ROOT works on microSD & UFS)
  echo '${DEFAULT_HOSTNAME}' > /etc/hostname
  sed -i 's/^#en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
  locale-gen
  echo 'LANG=en_US.UTF-8' > /etc/locale.conf
  cat > /etc/fstab <<FSTAB
LABEL=${ROOTFS_LABEL}  /  ext4  defaults,noatime,errors=remount-ro  0  1
FSTAB

  # Configure default user with wheel/video/audio/dialout/input access
  id -u '${DEFAULT_USER}' >/dev/null 2>&1 || useradd -m -G wheel,video,audio,input,uucp '${DEFAULT_USER}'
  usermod -aG wheel,video,audio,input,uucp '${DEFAULT_USER}'
  echo '${DEFAULT_USER}:${DEFAULT_PASS}' | chpasswd
  echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/wheel
  chmod 0440 /etc/sudoers.d/wheel

  # Enable core, Qualcomm modem, sensor, dual-boot first-boot, and UI services
  systemctl enable \
    NetworkManager.service \
    bluetooth.service \
    sshd.service \
    ModemManager.service \
    qrtr-ns.service \
    rmtfs.service \
    pd-mapper.service \
    tqftpserv.service \
    iio-sensor-proxy.service \
    beryllium-usb-gadget.service \
    beryllium-resize-rootfs.service \
    beryllium-firstboot-firmware.service || true

  if [[ -n '${UI_SERVICE}' ]]; then
    systemctl enable '${UI_SERVICE}' || true
  fi

  # Generate compact initramfs for recovery boot.img
  mkinitcpio -p linux-beryllium

  # Clean pacman cache to keep image lean
  pacman -Scc --noconfirm
"

# Export generated initramfs for scripts/build-bootimg.sh
cp "${ROOTFS_DIR}/boot/initramfs-linux-beryllium.img" "${BUILD_DIR}/kernel-out/initramfs-linux-beryllium.img"

# Remove build-only [beryllium] local file:// repo entry and qemu binary from target image
sed -i '/^\[beryllium\]/,+2d' "${ROOTFS_DIR}/etc/pacman.conf"
rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"

cleanup
trap - EXIT

OUT_RAW="${OUT_DIR}/archlinuxarm-beryllium-${UI}.img"
log "Creating 4K-block ext4 rootfs image (${ROOTFS_SIZE_MB} MiB, LABEL=${ROOTFS_LABEL}) -> ${OUT_RAW}..."
rm -f "${OUT_RAW}"
truncate -s "${ROOTFS_SIZE_MB}M" "${OUT_RAW}"
mkfs.ext4 -F -b 4096 -L "${ROOTFS_LABEL}" -O "^metadata_csum_seed" -d "${ROOTFS_DIR}" "${OUT_RAW}"

if command -v img2simg >/dev/null 2>&1; then
  OUT_SPARSE="${OUT_DIR}/archlinuxarm-beryllium-${UI}.simg"
  log "Generating Android sparse image for fastboot -> ${OUT_SPARSE}..."
  img2simg "${OUT_RAW}" "${OUT_SPARSE}"
fi

log "Rootfs assembly complete -> ${OUT_RAW}"
ls -lh "${OUT_RAW}"
