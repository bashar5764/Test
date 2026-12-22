#!/usr/bin/env bash
set -euo pipefail

# Validates syntax and required metadata fields across all in-repo Arch Linux ARM PKGBUILDs.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
count=0

for pkgbuild in "${ROOT_DIR}"/packages/*/PKGBUILD; do
  [[ -f "${pkgbuild}" ]] || continue
  count=$((count + 1))

  bash -n "${pkgbuild}"

  for field in '^pkgname=' '^pkgver=' '^pkgrel=' '^arch=' '^package\(\)'; do
    if ! grep -Eq "${field}" "${pkgbuild}"; then
      echo "[FAIL] ${pkgbuild} missing required field matching: ${field}" >&2
      exit 1
    fi
  done

  echo "[PASS] ${pkgbuild}"
done

if (( count == 0 )); then
  echo "[FAIL] No PKGBUILDs found under packages/" >&2
  exit 1
fi

echo "[PASS] Validated ${count} Arch Linux ARM PKGBUILDs."
