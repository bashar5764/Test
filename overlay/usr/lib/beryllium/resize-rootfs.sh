#!/usr/bin/env bash
set -euo pipefail

STAMP="/var/lib/beryllium/.rootfs-resized"
mkdir -p "$(dirname "${STAMP}")"

ROOT_DEV="$(findmnt -n -o SOURCE / || true)"
if [[ -z "${ROOT_DEV}" || ! -b "${ROOT_DEV}" ]]; then
  echo "beryllium-resize-rootfs: Unable to resolve root block device (${ROOT_DEV})." >&2
  exit 0
fi

echo "beryllium-resize-rootfs: Expanding ext4 filesystem on ${ROOT_DEV}..."
resize2fs "${ROOT_DEV}"
touch "${STAMP}"
echo "beryllium-resize-rootfs: Done."
