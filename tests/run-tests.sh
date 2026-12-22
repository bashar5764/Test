#!/usr/bin/env bash
set -euo pipefail

# Master verification test suite for Xiaomi Poco F1 Arch Linux ARM port

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== 1. Checking shell script syntax & shellcheck ==="
mapfile -t SHELL_SCRIPTS < <(find "${ROOT_DIR}/scripts" "${ROOT_DIR}/overlay/usr/lib/beryllium" "${ROOT_DIR}/docker" "${ROOT_DIR}/tests" -type f -name '*.sh' | sort)
for s in "${SHELL_SCRIPTS[@]}"; do
  bash -n "${s}"
done
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -x -P SCRIPTDIR "${SHELL_SCRIPTS[@]}"
  echo "[PASS] shellcheck passed on ${#SHELL_SCRIPTS[@]} scripts."
else
  echo "[WARN] shellcheck not installed; ran bash -n syntax check only."
fi

echo "=== 2. Validating Arch Linux ARM PKGBUILDs ==="
"${ROOT_DIR}/tests/test-pkgbuilds.sh"

echo "=== 3. Validating firmware manifests (droid-juicer TOML <-> extract-firmware.sh) ==="
"${ROOT_DIR}/tests/test-firmware-manifest.sh"

echo "=== 4. Testing Android boot.img v0 ABL geometry (synthetic build) ==="
python3 "${ROOT_DIR}/tests/test-bootimg-geometry.py" --synthetic

echo "=== 5. Testing helper CLI tools (detect-panel --manual & repartition-ufs-helper) ==="
"${ROOT_DIR}/scripts/detect-panel.sh" --manual | grep -q "boot-tianma.img"
"${ROOT_DIR}/scripts/detect-panel.sh" --manual | grep -q "boot-ebbg.img"
"${ROOT_DIR}/scripts/repartition-ufs-helper.sh" 8.59 59.10 16 | grep -q "mkpart linux ext4 43.10GB 59.10GB"
echo "[PASS] Helper CLI checks passed."

echo "=== ALL AUTOMATED TESTS PASSED ==="
