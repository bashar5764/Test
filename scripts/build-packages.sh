#!/usr/bin/env bash
set -euo pipefail

# Builds in-repo Arch Linux ARM PKGBUILDs inside an aarch64 Arch Linux ARM chroot
# (via qemu-aarch64-static) and publishes a local pacman repository in pkg-repo/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd curl
require_cmd tar

if [[ "$(id -u)" -ne 0 ]]; then
  die "build-packages.sh must run as root (inside the Docker builder container)."
fi

CHROOT_DIR="${WORK_DIR}/pkgbuild-chroot"
TARBALL="${WORK_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"
QEMU_BIN="$(command -v qemu-aarch64-static || true)"
[[ -n "${QEMU_BIN}" ]] || die "qemu-aarch64-static is required to build aarch64 packages on x86_64."

mkdir -p "${WORK_DIR}" "${PKG_REPO_DIR}"

if [[ ! -f "${TARBALL}" ]]; then
  log "Downloading Arch Linux ARM aarch64 rootfs tarball..."
  curl -fsSL --retry 3 "${ALARM_TARBALL_URL}" -o "${TARBALL}"
fi

cleanup() {
  for mnt in "${CHROOT_DIR}/src" "${CHROOT_DIR}/pkg-repo" "${CHROOT_DIR}/dev/pts" "${CHROOT_DIR}/dev" "${CHROOT_DIR}/sys" "${CHROOT_DIR}/proc"; do
    if mountpoint -q "${mnt}" 2>/dev/null; then
      umount -lf "${mnt}" || true
    fi
  done
}
trap cleanup EXIT

if [[ ! -f "${CHROOT_DIR}/etc/arch-release" ]]; then
  rm -rf "${CHROOT_DIR}"
  mkdir -p "${CHROOT_DIR}"
  log "Extracting Arch Linux ARM chroot for package building..."
  bsdtar -xpf "${TARBALL}" -C "${CHROOT_DIR}" || tar --numeric-owner -xpf "${TARBALL}" -C "${CHROOT_DIR}"
fi

cp "${QEMU_BIN}" "${CHROOT_DIR}/usr/bin/qemu-aarch64-static"
cp /etc/resolv.conf "${CHROOT_DIR}/etc/resolv.conf"

mkdir -p "${CHROOT_DIR}/src" "${CHROOT_DIR}/pkg-repo"
mount --bind "${ROOT_DIR}" "${CHROOT_DIR}/src"
mount --bind "${PKG_REPO_DIR}" "${CHROOT_DIR}/pkg-repo"
mount -t proc proc "${CHROOT_DIR}/proc"
mount -t sysfs sys "${CHROOT_DIR}/sys"
mount --bind /dev "${CHROOT_DIR}/dev"
mount --bind /dev/pts "${CHROOT_DIR}/dev/pts"

# Build order matters: qrtr must be installed before rmtfs/pd-mapper/tqftpserv
BUILD_ORDER=(
  qrtr
  rmtfs
  pd-mapper
  tqftpserv
  pil-squasher
  droid-juicer
  beryllium-ucm
  beryllium-config
  beryllium-firmware
  linux-beryllium
)

log "Bootstrapping build dependencies inside aarch64 chroot..."
chroot "${CHROOT_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin HOME=/root /bin/bash -euo pipefail -c '
  pacman-key --init
  pacman-key --populate archlinuxarm
  pacman -Syu --noconfirm --needed base-devel git meson ninja pkgconf rust cargo zstd bc bison dtc flex openssl python
  id -u builder >/dev/null 2>&1 || useradd -m builder
  echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
  chmod 0440 /etc/sudoers.d/builder
'

for pkg in "${BUILD_ORDER[@]}"; do
  log "Building package: ${pkg}..."
  chroot "${CHROOT_DIR}" /usr/bin/env -i \
    PATH=/usr/bin:/bin \
    BERYLLIUM_OVERLAY_DIR=/src/overlay \
    BERYLLIUM_FIRMWARE_DIR=/src/firmware/lib/firmware \
    BERYLLIUM_KERNEL_OUT=/src/build/kernel-out \
    KERNEL_TAG="${KERNEL_TAG}" \
    /bin/bash -euo pipefail -c "
      rm -rf /tmp/build-${pkg}
      cp -a /src/packages/${pkg} /tmp/build-${pkg}
      chown -R builder:builder /tmp/build-${pkg}
      cd /tmp/build-${pkg}
      su -s /bin/bash builder -c 'makepkg -s --noconfirm --needed'
      cp -f /tmp/build-${pkg}/*.pkg.tar.* /pkg-repo/
      if [[ '${pkg}' == 'qrtr' ]]; then
        pacman -U --noconfirm /tmp/build-${pkg}/*.pkg.tar.*
      fi
    "
done

log "Generating local pacman repository database in ${PKG_REPO_DIR}..."
chroot "${CHROOT_DIR}" /usr/bin/env -i PATH=/usr/bin:/bin /bin/bash -euo pipefail -c '
  repo-add /pkg-repo/beryllium.db.tar.gz /pkg-repo/*.pkg.tar.*
'

log "Local Arch Linux ARM package repository ready at ${PKG_REPO_DIR}."
