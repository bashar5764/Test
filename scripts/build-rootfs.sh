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

STAGE="all"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stage) STAGE="$2"; shift 2 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

case "${STAGE}" in
  all|core|finalize) ;;
  *) die "Unsupported --stage '${STAGE}'. Choose one of: all, core, finalize" ;;
esac

case "${UI}" in
  phosh|plasma-mobile|sxmo|headless) ;;
  *) die "Unsupported UI='${UI}'. Choose one of: phosh, plasma-mobile, sxmo, headless" ;;
esac

ROOTFS_DIR="${WORK_DIR}/rootfs-${UI}"
TARBALL="${WORK_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"
QEMU_BIN="$(command -v qemu-aarch64-static || true)"
[[ -n "${QEMU_BIN}" ]] || die "qemu-aarch64-static not found."
ensure_qemu_binfmt
[[ -f "${PKG_REPO_DIR}/beryllium.db.tar.gz" ]] || die "Local package repo missing. Run scripts/build-packages.sh first."

mkdir -p "${WORK_DIR}" "${OUT_DIR}" "${BUILD_DIR}/kernel-out" "${WORK_DIR}/pacman-cache"

if [[ ! -f "${TARBALL}" ]]; then
  log "Downloading Arch Linux ARM aarch64 tarball..."
  curl -fsSL --retry 3 "${ALARM_TARBALL_URL}" -o "${TARBALL}"
fi

cleanup() {
  for mnt in \
    "${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt" \
    "${ROOTFS_DIR}/etc/ca-certificates/extracted/tls-ca-bundle.pem" \
    "${ROOTFS_DIR}/var/cache/pacman/pkg" \
    "${ROOTFS_DIR}/pkg-repo" \
    "${ROOTFS_DIR}/dev/pts" \
    "${ROOTFS_DIR}/dev" \
    "${ROOTFS_DIR}/sys" \
    "${ROOTFS_DIR}/proc"; do
    if mountpoint -q "${mnt}" 2>/dev/null; then
      umount -lf "${mnt}" || true
    fi
  done
}
trap cleanup EXIT

if [[ "${STAGE}" != "finalize" ]]; then
  rm -rf "${ROOTFS_DIR}"
  mkdir -p "${ROOTFS_DIR}"
  log "Extracting base Arch Linux ARM rootfs into ${ROOTFS_DIR}..."
  bsdtar -xpf "${TARBALL}" -C "${ROOTFS_DIR}" || tar --numeric-owner -xpf "${TARBALL}" -C "${ROOTFS_DIR}"

  cp "${QEMU_BIN}" "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
  rm -f "${ROOTFS_DIR}/etc/resolv.conf"
  cp -L /etc/resolv.conf "${ROOTFS_DIR}/etc/resolv.conf"

  # Configure DanctNIX mobile repo + local beryllium repo in pacman.conf
  cat >> "${ROOTFS_DIR}/etc/pacman.conf" <<EOF

[danctnix]
Server = ${DANCTNIX_REPO_URL}

[beryllium]
SigLevel = Optional TrustAll
Server = file:///pkg-repo
EOF
else
  [[ -f "${ROOTFS_DIR}/etc/arch-release" ]] || die "Rootfs not initialized at ${ROOTFS_DIR}; run --stage core first."
  cp "${QEMU_BIN}" "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
  rm -f "${ROOTFS_DIR}/etc/resolv.conf"
  cp -L /etc/resolv.conf "${ROOTFS_DIR}/etc/resolv.conf"
fi

mkdir -p "${ROOTFS_DIR}/pkg-repo" "${ROOTFS_DIR}/var/cache/pacman/pkg"
mount --bind "${PKG_REPO_DIR}" "${ROOTFS_DIR}/pkg-repo"
mount --bind "${WORK_DIR}/pacman-cache" "${ROOTFS_DIR}/var/cache/pacman/pkg"
mount -t proc proc "${ROOTFS_DIR}/proc"
mount -t sysfs sys "${ROOTFS_DIR}/sys"
mount --bind /dev "${ROOTFS_DIR}/dev"
mount --bind /dev/pts "${ROOTFS_DIR}/dev/pts"
if [[ -f /etc/ssl/certs/ca-certificates.crt ]]; then
  if [[ -f "${ROOTFS_DIR}/etc/ca-certificates/extracted/tls-ca-bundle.pem" ]]; then
    mount --bind -o ro /etc/ssl/certs/ca-certificates.crt "${ROOTFS_DIR}/etc/ca-certificates/extracted/tls-ca-bundle.pem"
  elif [[ -f "${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt" ]]; then
    mount --bind -o ro /etc/ssl/certs/ca-certificates.crt "${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt"
  fi
fi

# Select UI package list & display manager service
UI_PACKAGES=()
UI_SERVICE=""
case "${UI}" in
  phosh)
    UI_PACKAGES=(
      phosh phoc stevia phosh-mobile-settings greetd gnome-backgrounds
      gnome-calls chatty gnome-console gnome-control-center firefox
      gnome-contacts gnome-clocks gnome-calculator nautilus loupe
      gnome-text-editor libnotify xdg-desktop-portal-gtk htop tmux
    )
    UI_SERVICE="greetd.service"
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
  pipewire-jack
  wireplumber
  noto-fonts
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

if [[ "${STAGE}" == "all" || "${STAGE}" == "core" ]]; then
  log "Stage 1: Installing Arch Linux ARM base + Qualcomm/beryllium core packages..."
  chroot "${ROOTFS_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin HOME=/root /bin/bash -euo pipefail -c "
    grep -q '^DisableSandbox' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
    sed -i 's/^CheckSpace/#CheckSpace/' /etc/pacman.conf
    pacman-key --init
    pacman-key --populate archlinuxarm

    # Bootstrap DanctNIX keyring before full sync
    curl -fsSL https://archmobile.mirror.danctnix.org/danctnix/aarch64/danctnix-keyring-2-1-any.pkg.tar.xz -o /tmp/danctnix-keyring.pkg.tar.xz
    pacman -U --noconfirm /tmp/danctnix-keyring.pkg.tar.xz
    rm -f /tmp/danctnix-keyring.pkg.tar.xz
    pacman-key --populate danctnix

    # Replace generic ALARM kernel & unused desktop firmware packages with lean beryllium equivalents
    pacman -Rdd --noconfirm linux-aarch64 linux-firmware \
      linux-firmware-amdgpu linux-firmware-broadcom linux-firmware-cirrus \
      linux-firmware-intel linux-firmware-mediatek linux-firmware-nvidia \
      linux-firmware-other linux-firmware-radeon linux-firmware-realtek 2>/dev/null || true

    pacman -Syu --noconfirm --needed ${CORE_PACKAGES[*]}
  "
  if [[ "${STAGE}" == "core" ]]; then
    log "Stage 1 (core) complete -> ${ROOTFS_DIR}"
    exit 0
  fi
fi

log "Stage 2: Installing UI (${UI}), configuring services, and generating mkinitcpio initramfs..."
chroot "${ROOTFS_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin HOME=/root /bin/bash -euo pipefail -c "
  grep -q '^DisableSandbox' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
  sed -i 's/^CheckSpace/#CheckSpace/' /etc/pacman.conf
  if ! grep -q '^\[beryllium\]' /etc/pacman.conf; then
    printf '\n[beryllium]\nSigLevel = Optional TrustAll\nServer = file:///pkg-repo\n' >> /etc/pacman.conf
  fi
  pacman -Sy --noconfirm --needed beryllium-config beryllium-ucm ${UI_PACKAGES[*]}

  # Configure hostname, locale, and fstab (LABEL=ARCH_ROOT works on microSD & UFS)
  echo '${DEFAULT_HOSTNAME}' > /etc/hostname
  sed -i 's/^#en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
  locale-gen
  echo 'LANG=en_US.UTF-8' > /etc/locale.conf
  cat > /etc/fstab <<FSTAB
LABEL=${ROOTFS_LABEL}  /  ext4  defaults,noatime,errors=remount-ro  0  1
FSTAB

  # Configure default user with wheel/video/audio/dialout/input/network/rfkill access
  id -u '${DEFAULT_USER}' >/dev/null 2>&1 || useradd -m -G wheel,video,audio,input,uucp,network,rfkill '${DEFAULT_USER}'
  usermod -aG wheel,video,audio,input,uucp,network,rfkill '${DEFAULT_USER}'
  echo '${DEFAULT_USER}:${DEFAULT_PASS}' | chpasswd
  echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/wheel
  chmod 0440 /etc/sudoers.d/wheel

  # Prevent systemd-networkd from conflicting with NetworkManager or hanging boot for 120s
  systemctl disable \
    systemd-networkd.service \
    systemd-networkd.socket \
    systemd-networkd-wait-online.service \
    NetworkManager-wait-online.service 2>/dev/null || true
  systemctl mask \
    systemd-networkd-wait-online.service \
    NetworkManager-wait-online.service 2>/dev/null || true

  # Enable core, DNS, Qualcomm modem, sensor, dual-boot first-boot, and UI services
  systemctl enable \
    NetworkManager.service \
    systemd-resolved.service \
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
    beryllium-firstboot-firmware.service

  if [[ -n '${UI_SERVICE}' ]]; then
    systemctl enable '${UI_SERVICE}'
  fi

  if command -v glib-compile-schemas >/dev/null 2>&1; then
    glib-compile-schemas /usr/share/glib-2.0/schemas
  fi

  # Generate compact initramfs for recovery boot.img
  mkinitcpio -p linux-beryllium
"

# Unmount read-only host CA bind mount before regenerating target CA trust store cleanly
for ca_mnt in \
  "${ROOTFS_DIR}/etc/ssl/certs/ca-certificates.crt" \
  "${ROOTFS_DIR}/etc/ca-certificates/extracted/tls-ca-bundle.pem"; do
  if mountpoint -q "${ca_mnt}" 2>/dev/null; then
    umount -lf "${ca_mnt}" || true
  fi
done

log "Regenerating clean target CA trust store (update-ca-trust)..."
chroot "${ROOTFS_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin HOME=/root /bin/bash -euo pipefail -c "
  update-ca-trust
  rm -rf /tmp/* /var/tmp/*
"

if [[ "${UI}" == "phosh" ]]; then
  mkdir -p "${ROOTFS_DIR}/etc/greetd"
  cat > "${ROOTFS_DIR}/etc/greetd/config.toml" <<GREETD
[terminal]
vt = 7

[default_session]
command = "env XDG_CURRENT_DESKTOP=Phosh:GNOME XDG_SESSION_DESKTOP=phosh XDG_SESSION_TYPE=wayland phosh-session"
user = "${DEFAULT_USER}"
GREETD
fi

# Export generated initramfs for scripts/build-bootimg.sh
cp "${ROOTFS_DIR}/boot/initramfs-linux-beryllium.img" "${BUILD_DIR}/kernel-out/initramfs-linux-beryllium.img"

# Remove build-only settings, local file:// repo entry, and qemu binary from target image
sed -i '/^DisableSandbox$/d' "${ROOTFS_DIR}/etc/pacman.conf"
sed -i 's/^#CheckSpace/CheckSpace/' "${ROOTFS_DIR}/etc/pacman.conf"
sed -i '/^\[beryllium\]/,+2d' "${ROOTFS_DIR}/etc/pacman.conf"
ln -sf /run/systemd/resolve/stub-resolv.conf "${ROOTFS_DIR}/etc/resolv.conf"
rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"

cleanup
trap - EXIT

ACTUAL_MB="$(du -sm "${ROOTFS_DIR}" | awk '{print $1}')"
MIN_IMG_MB=$((ACTUAL_MB + 768))
IMG_SIZE_MB="${ROOTFS_SIZE_MB}"
if (( IMG_SIZE_MB < MIN_IMG_MB )); then
  IMG_SIZE_MB="${MIN_IMG_MB}"
fi

OUT_RAW="${OUT_DIR}/archlinuxarm-beryllium-${UI}.img"
log "Creating 4K-block ext4 rootfs image (${IMG_SIZE_MB} MiB for ${ACTUAL_MB} MiB rootfs, LABEL=${ROOTFS_LABEL}) -> ${OUT_RAW}..."
rm -f "${OUT_RAW}"
truncate -s "${IMG_SIZE_MB}M" "${OUT_RAW}"
mkfs.ext4 -F -b 4096 -L "${ROOTFS_LABEL}" -O "^metadata_csum_seed" -d "${ROOTFS_DIR}" "${OUT_RAW}"

if command -v img2simg >/dev/null 2>&1; then
  OUT_SPARSE="${OUT_DIR}/archlinuxarm-beryllium-${UI}.simg"
  log "Generating Android sparse image for fastboot -> ${OUT_SPARSE}..."
  img2simg "${OUT_RAW}" "${OUT_SPARSE}"
fi

log "Rootfs assembly complete -> ${OUT_RAW}"
ls -lh "${OUT_RAW}"
