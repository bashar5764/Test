#!/usr/bin/env bash
set -euo pipefail

# Register QEMU aarch64 binfmt_misc handler inside privileged container if not already active
if [[ -d /proc/sys/fs/binfmt_misc ]]; then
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
fi

exec "$@"
