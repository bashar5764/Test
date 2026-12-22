#!/usr/bin/env bash
set -euo pipefail

# Extracts and squashes proprietary Qualcomm/Xiaomi Poco F1 (beryllium) firmware blobs
# into gitignored firmware/lib/firmware/ using either:
#   --from-adb            Pull from an attached Poco F1 (Android root or TWRP)
#   --from-zip <zipfile>  Extract from a stock MIUI/LineageOS firmware or ROM zip
#   --verify              Verify staged firmware directory against required manifest

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

MODE=""
ZIP_PATH=""
OUT_FW="${FIRMWARE_DIR}/lib/firmware"

# Required firmware outputs matching overlay/usr/share/droid-juicer/configs/xiaomi,beryllium.toml
REQUIRED_FILES=(
  "qcom/sdm845/beryllium/a630_zap.mbn"
  "qcom/sdm845/beryllium/ipa_fws.mbn"
  "qcom/sdm845/beryllium/adsp.mbn"
  "qcom/sdm845/beryllium/adspr.jsn"
  "qcom/sdm845/beryllium/adspua.jsn"
  "qcom/sdm845/beryllium/cdsp.mbn"
  "qcom/sdm845/beryllium/cdspr.jsn"
  "qcom/sdm845/beryllium/mba.mbn"
  "qcom/sdm845/beryllium/modem.mbn"
  "qcom/sdm845/beryllium/modemr.jsn"
  "qcom/sdm845/beryllium/modemuw.jsn"
  "qcom/sdm845/beryllium/slpi.mbn"
  "qcom/sdm845/beryllium/slpir.jsn"
  "qcom/sdm845/beryllium/slpius.jsn"
  "qcom/sdm845/beryllium/venus.mbn"
  "qcom/sdm845/beryllium/wlanmdsp.mbn"
  "tas2559_uCDSP.bin"
  "qca/beryllium/crnv21.bin"
  "qca/crbtfw21.tlv"
)

usage() {
  cat <<EOF
Usage: $0 [--from-adb | --from-zip <path> | --verify] [--out <dir>]

Options:
  --from-adb           Extract firmware from a connected Poco F1 via adb (root/TWRP)
  --from-zip <path>    Extract firmware from a MIUI/LineageOS zip (NON-HLOS.bin, BTFM.bin, vendor.img)
  --verify             Verify all required firmware files exist in staging directory
  --out <dir>          Output firmware directory (default: firmware/lib/firmware)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --from-adb) MODE="adb"; shift ;;
    --from-zip) MODE="zip"; ZIP_PATH="$2"; shift 2 ;;
    --verify) MODE="verify"; shift ;;
    --out) OUT_FW="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -n "${MODE}" ]] || { usage; exit 1; }

ensure_pil_squasher() {
  if command -v pil-squasher >/dev/null 2>&1; then
    PIL_SQUASHER_BIN="$(command -v pil-squasher)"
    return 0
  fi
  local tool_dir="${BUILD_DIR}/tools/pil-squasher"
  if [[ ! -x "${tool_dir}/pil-squasher" ]]; then
    require_cmd git
    require_cmd make
    require_cmd gcc
    log "Building pil-squasher into ${tool_dir}..."
    mkdir -p "${BUILD_DIR}/tools"
    git clone --depth 1 https://github.com/andersson/pil-squasher.git "${tool_dir}"
    make -C "${tool_dir}"
  fi
  PIL_SQUASHER_BIN="${tool_dir}/pil-squasher"
}

squash_mdt() {
  local mdt_file="$1"
  local out_mbn="$2"
  mkdir -p "$(dirname "${out_mbn}")"
  ensure_pil_squasher
  "${PIL_SQUASHER_BIN}" "${out_mbn}" "${mdt_file}"
}

verify_manifest() {
  local missing=0
  for rel in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "${OUT_FW}/${rel}" ]]; then
      warn "Missing firmware blob: ${OUT_FW}/${rel}"
      missing=$((missing + 1))
    fi
  done
  if (( missing > 0 )); then
    die "Firmware verification failed (${missing}/${#REQUIRED_FILES[@]} files missing)."
  fi
  log "All ${#REQUIRED_FILES[@]} required Xiaomi Poco F1 firmware blobs are present in ${OUT_FW}."
}

extract_from_adb() {
  require_cmd adb
  ensure_pil_squasher

  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT

  mkdir -p \
    "${OUT_FW}/qcom/sdm845/beryllium" \
    "${OUT_FW}/qca/beryllium" \
    "${tmp}/vendor" "${tmp}/modem" "${tmp}/bt"

  log "Checking ADB device..."
  adb wait-for-device

  log "Pulling vendor/firmware, modem/image, and bluetooth/image blobs via adb..."
  adb pull /vendor/firmware/. "${tmp}/vendor/" || die "Failed to pull /vendor/firmware (ensure root or mounted /vendor in TWRP)"
  adb pull /vendor/firmware_mnt/image/. "${tmp}/modem/" || adb pull /firmware/image/. "${tmp}/modem/" || die "Failed to pull modem firmware image directory"
  adb pull /vendor/bt_firmware/image/. "${tmp}/bt/" || adb pull /bt_firmware/image/. "${tmp}/bt/" || die "Failed to pull bluetooth firmware directory"

  # Squash split PIL (.mdt + .bXX) -> .mbn
  for name in a630_zap ipa_fws; do
    squash_mdt "${tmp}/vendor/${name}.mdt" "${OUT_FW}/qcom/sdm845/beryllium/${name}.mbn"
  done
  cp "${tmp}/vendor/tas2559_uCDSP.bin" "${OUT_FW}/tas2559_uCDSP.bin"

  for name in adsp cdsp modem slpi venus; do
    squash_mdt "${tmp}/modem/${name}.mdt" "${OUT_FW}/qcom/sdm845/beryllium/${name}.mbn"
  done
  for f in adspr.jsn adspua.jsn cdspr.jsn mba.mbn modemr.jsn modemuw.jsn slpir.jsn slpius.jsn wlanmdsp.mbn; do
    cp "${tmp}/modem/${f}" "${OUT_FW}/qcom/sdm845/beryllium/${f}"
  done

  cp "${tmp}/bt/crnv21.bin" "${OUT_FW}/qca/beryllium/crnv21.bin"
  cp "${tmp}/bt/crbtfw21.tlv" "${OUT_FW}/qca/crbtfw21.tlv"

  # Create Xiaomi/beryllium symlink for kernels referencing either path
  mkdir -p "${OUT_FW}/qcom/sdm845/Xiaomi"
  ln -sfn ../beryllium "${OUT_FW}/qcom/sdm845/Xiaomi/beryllium"

  verify_manifest
}

extract_from_zip() {
  [[ -f "${ZIP_PATH}" ]] || die "ZIP file not found: ${ZIP_PATH}"
  require_cmd unzip
  require_cmd mcopy
  ensure_pil_squasher

  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT

  mkdir -p \
    "${OUT_FW}/qcom/sdm845/beryllium" \
    "${OUT_FW}/qca/beryllium" \
    "${tmp}/zip" "${tmp}/modem" "${tmp}/bt" "${tmp}/vendor"

  log "Extracting partition images from ${ZIP_PATH}..."
  unzip -o -q "${ZIP_PATH}" -d "${tmp}/zip"

  local modem_img bt_img vendor_img
  modem_img="$(find "${tmp}/zip" -iname 'NON-HLOS.bin' -o -iname 'modem.img' | head -n 1 || true)"
  bt_img="$(find "${tmp}/zip" -iname 'BTFM.bin' -o -iname 'bluetooth.img' | head -n 1 || true)"
  vendor_img="$(find "${tmp}/zip" -iname 'vendor.img' -o -iname 'vendor.new.dat*' | head -n 1 || true)"

  [[ -n "${modem_img}" ]] || die "Could not locate NON-HLOS.bin / modem.img inside ${ZIP_PATH}"
  [[ -n "${bt_img}" ]] || die "Could not locate BTFM.bin / bluetooth.img inside ${ZIP_PATH}"

  log "Extracting FAT partition contents from ${modem_img} and ${bt_img}..."
  mcopy -s -n -i "${modem_img}" ::/image/* "${tmp}/modem/"
  mcopy -s -n -i "${bt_img}" ::/image/* "${tmp}/bt/"

  for name in adsp cdsp modem slpi venus; do
    squash_mdt "${tmp}/modem/${name}.mdt" "${OUT_FW}/qcom/sdm845/beryllium/${name}.mbn"
  done
  for f in adspr.jsn adspua.jsn cdspr.jsn mba.mbn modemr.jsn modemuw.jsn slpir.jsn slpius.jsn wlanmdsp.mbn; do
    cp "${tmp}/modem/${f}" "${OUT_FW}/qcom/sdm845/beryllium/${f}"
  done

  cp "${tmp}/bt/crnv21.bin" "${OUT_FW}/qca/beryllium/crnv21.bin"
  cp "${tmp}/bt/crbtfw21.tlv" "${OUT_FW}/qca/crbtfw21.tlv"

  if [[ -n "${vendor_img}" && "${vendor_img}" == *.img ]]; then
    require_cmd debugfs
    local raw_vendor="${tmp}/vendor.raw.img"
    if command -v simg2img >/dev/null 2>&1 && file "${vendor_img}" | grep -qi 'Android sparse'; then
      simg2img "${vendor_img}" "${raw_vendor}"
    else
      cp "${vendor_img}" "${raw_vendor}"
    fi
    log "Extracting vendor/firmware blobs from ${vendor_img} via debugfs..."
    debugfs -R "rdump /firmware ${tmp}/vendor" "${raw_vendor}" >/dev/null 2>&1 || \
      debugfs -R "rdump /vendor/firmware ${tmp}/vendor" "${raw_vendor}" >/dev/null 2>&1 || \
      warn "Could not automatically dump /firmware from vendor.img; extract a630_zap/ipa_fws/tas2559 manually or use --from-adb."

    local vfw_dir
    vfw_dir="$(find "${tmp}/vendor" -type f -name 'a630_zap.mdt' -printf '%h\n' | head -n 1 || true)"
    if [[ -n "${vfw_dir}" ]]; then
      for name in a630_zap ipa_fws; do
        squash_mdt "${vfw_dir}/${name}.mdt" "${OUT_FW}/qcom/sdm845/beryllium/${name}.mbn"
      done
      cp "${vfw_dir}/tas2559_uCDSP.bin" "${OUT_FW}/tas2559_uCDSP.bin"
    fi
  else
    warn "Unpacked vendor.img not present in zip (firmware-only zips omit vendor). Stage a630_zap.mbn, ipa_fws.mbn, and tas2559_uCDSP.bin via --from-adb or rely on droid-juicer on first boot."
  fi

  mkdir -p "${OUT_FW}/qcom/sdm845/Xiaomi"
  ln -sfn ../beryllium "${OUT_FW}/qcom/sdm845/Xiaomi/beryllium"

  verify_manifest
}

case "${MODE}" in
  adb) extract_from_adb ;;
  zip) extract_from_zip ;;
  verify) verify_manifest ;;
esac
