#!/usr/bin/env bash
set -euo pipefail

# Verifies droid-juicer TOML configs are valid, consistent between Tianma & EBBG,
# and match the offline extraction manifest in scripts/extract-firmware.sh.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "${ROOT_DIR}" <<'PY'
import os
import re
import sys
import tomllib

root = sys.argv[1]
tianma_toml = os.path.join(root, "overlay/usr/share/droid-juicer/configs/xiaomi,beryllium.toml")
ebbg_toml = os.path.join(root, "overlay/usr/share/droid-juicer/configs/xiaomi,beryllium-ebbg.toml")
extract_sh = os.path.join(root, "scripts/extract-firmware.sh")

with open(tianma_toml, "rb") as f:
    t_cfg = tomllib.load(f)
with open(ebbg_toml, "rb") as f:
    e_cfg = tomllib.load(f)

assert t_cfg == e_cfg, "xiaomi,beryllium.toml and xiaomi,beryllium-ebbg.toml diverged!"

expected_from_toml = set()
for entry in t_cfg["juicer"]["firmware"]:
    dest = entry.get("destination", "")
    for item in entry["files"]:
        name = item["name"]
        if name.endswith(".mdt"):
            name = name[:-4] + ".mbn"
        rel = f"{dest}/{name}" if dest else name
        expected_from_toml.add(rel)

with open(extract_sh, "r", encoding="utf-8") as f:
    content = f.read()

m = re.search(r"REQUIRED_FILES=\((.*?)\)", content, re.S)
assert m, "Could not locate REQUIRED_FILES array in scripts/extract-firmware.sh"
listed = set(re.findall(r'"([^"]+)"', m.group(1)))

missing_in_script = expected_from_toml - listed
extra_in_script = listed - expected_from_toml
assert not missing_in_script, f"Files in droid-juicer TOML missing from extract-firmware.sh: {missing_in_script}"
assert not extra_in_script, f"Extra files in extract-firmware.sh not in droid-juicer TOML: {extra_in_script}"

print(f"[PASS] Firmware manifests verified ({len(listed)} firmware blobs consistent across TOMLs and extract-firmware.sh)")
PY
