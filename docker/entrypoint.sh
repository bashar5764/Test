#!/usr/bin/env bash
set -euo pipefail

# Register QEMU aarch64 binfmt handler inside privileged container if available
if [[ -d /proc/sys/fs/binfmt_misc ]]; then
  if ! mountpoint -q /proc/sys/fs/binfmt_misc 2>/dev/null; then
    mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
  fi
  if command -v update-binfmts >/dev/null 2>&1; then
    update-binfmts --enable qemu-aarch64 2>/dev/null || true
  fi
fi

exec "$@"
