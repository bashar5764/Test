#!/usr/bin/env bash
# Shared configuration loader and logging helpers for Poco F1 Arch Linux ARM builder

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-${ROOT_DIR}/build}"
OUT_DIR="${OUT_DIR:-${ROOT_DIR}/out}"
WORK_DIR="${WORK_DIR:-${ROOT_DIR}/work}"
PKG_REPO_DIR="${PKG_REPO_DIR:-${ROOT_DIR}/pkg-repo}"
FIRMWARE_DIR="${FIRMWARE_DIR:-${ROOT_DIR}/firmware}"

# Capture caller environment overrides before sourcing defaults
_OVERRIDE_KERNEL_REPO="${KERNEL_REPO:-}"
_OVERRIDE_KERNEL_TAG="${KERNEL_TAG:-}"
_OVERRIDE_UI="${UI:-}"
_OVERRIDE_ROOTFS_LABEL="${ROOTFS_LABEL:-}"
_OVERRIDE_ROOTFS_SIZE_MB="${ROOTFS_SIZE_MB:-}"
_OVERRIDE_JOBS="${JOBS:-}"

# shellcheck source=../config/build.env.example
source "${ROOT_DIR}/config/build.env.example"
if [[ -f "${ROOT_DIR}/config/build.env" ]]; then
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/config/build.env"
fi

[[ -n "${_OVERRIDE_KERNEL_REPO}" ]] && KERNEL_REPO="${_OVERRIDE_KERNEL_REPO}"
[[ -n "${_OVERRIDE_KERNEL_TAG}" ]] && KERNEL_TAG="${_OVERRIDE_KERNEL_TAG}"
[[ -n "${_OVERRIDE_UI}" ]] && UI="${_OVERRIDE_UI}"
[[ -n "${_OVERRIDE_ROOTFS_LABEL}" ]] && ROOTFS_LABEL="${_OVERRIDE_ROOTFS_LABEL}"
[[ -n "${_OVERRIDE_ROOTFS_SIZE_MB}" ]] && ROOTFS_SIZE_MB="${_OVERRIDE_ROOTFS_SIZE_MB}"
[[ -n "${_OVERRIDE_JOBS}" ]] && JOBS="${_OVERRIDE_JOBS}"

if [[ -z "${JOBS}" ]]; then
  JOBS="$(nproc)"
fi

log() {
  printf '[beryllium][%s] %s\n' "$(date -u +%H:%M:%S)" "$*"
}

warn() {
  printf '[beryllium][WARN] %s\n' "$*" >&2
}

die() {
  printf '[beryllium][ERROR] %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  local cmd="$1"
  command -v "${cmd}" >/dev/null 2>&1 || die "Required command not found: ${cmd}"
}

ensure_qemu_binfmt() {
  if [[ ! -d /proc/sys/fs/binfmt_misc ]]; then
    return 0
  fi
  if ! mountpoint -q /proc/sys/fs/binfmt_misc 2>/dev/null; then
    mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
  fi
  if [[ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 && -w /proc/sys/fs/binfmt_misc/register ]]; then
    if [[ -f /usr/lib/binfmt.d/qemu-aarch64.conf ]]; then
      while IFS= read -r line; do
        [[ -z "${line}" || "${line}" == \#* ]] && continue
        printf '%s\n' "${line}" > /proc/sys/fs/binfmt_misc/register 2>/dev/null || true
      done < /usr/lib/binfmt.d/qemu-aarch64.conf
    elif [[ -x /usr/bin/qemu-aarch64-static ]]; then
      printf '%s\n' ':qemu-aarch64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-aarch64-static:OCF' \
        > /proc/sys/fs/binfmt_misc/register 2>/dev/null || true
    fi
  fi
}
