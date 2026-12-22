# Proprietary Firmware Guide (Xiaomi Poco F1 / `beryllium`)

Proprietary Qualcomm and Xiaomi firmware binaries are **never committed to this repository** (`firmware/` is gitignored). Two clean, reproducible methods are supported:

## Option 1: Automatic First-Boot Extraction (`droid-juicer`) — Zero Host Effort
Because this port dual-boots alongside Android, your Poco F1's original `vendor`, `modem`, `bluetooth`, `dsp`, and `persist` partitions remain intact on internal UFS storage.

1. Build and flash Arch Linux ARM normally (no offline blobs needed).
2. On first boot, `beryllium-firstboot-firmware.service` detects missing blobs, runs `droid-juicer` using `/usr/share/droid-juicer/configs/xiaomi,beryllium*.toml`, squashes the split `.mdt`/`.bXX` files into `/usr/lib/firmware/updates/`, and reboots once automatically.
3. On boot #2, GPU 3D, Wi-Fi, Bluetooth, Audio, Modem, and Sensors initialize normally.

## Option 2: Offline Extraction Before Building (`scripts/extract-firmware.sh`)
If you prefer all firmware pre-baked into the rootfs so everything works on boot #1 without a first-boot reboot:

### From an attached Poco F1 (rooted Android or TWRP)
```bash
./scripts/extract-firmware.sh --from-adb
```

### From a stock MIUI / LineageOS ROM or firmware zip
```bash
./scripts/extract-firmware.sh --from-zip /path/to/miui_POCOF1Global.zip
```

### Verify staged blobs
```bash
./scripts/extract-firmware.sh --verify
```

## Required Firmware Manifest
All paths below live under `/usr/lib/firmware/` (or `/usr/lib/firmware/updates/` when extracted by `droid-juicer`):

| Source Android Partition | Origin Path | Target Linux Firmware Path | Subsystem |
| --- | --- | --- | --- |
| `vendor` | `firmware/a630_zap.mdt` (+ `.bXX`) | `qcom/sdm845/beryllium/a630_zap.mbn` | Adreno 630 GPU ZAP shader |
| `vendor` | `firmware/ipa_fws.mdt` (+ `.bXX`) | `qcom/sdm845/beryllium/ipa_fws.mbn` | Qualcomm IPA modem offload |
| `vendor` | `firmware/tas2559_uCDSP.bin` | `tas2559_uCDSP.bin` | TAS2559 speaker amp DSP |
| `modem` | `image/adsp.mdt`, `adspr.jsn`, `adspua.jsn` | `qcom/sdm845/beryllium/adsp.mbn`, `*.jsn` | ADSP audio DSP |
| `modem` | `image/cdsp.mdt`, `cdspr.jsn` | `qcom/sdm845/beryllium/cdsp.mbn`, `cdspr.jsn` | Compute DSP |
| `modem` | `image/mba.mbn`, `modem.mdt`, `modemr.jsn`, `modemuw.jsn` | `qcom/sdm845/beryllium/mba.mbn`, `modem.mbn`, `*.jsn` | Cellular modem |
| `modem` | `image/slpi.mdt`, `slpir.jsn`, `slpius.jsn` | `qcom/sdm845/beryllium/slpi.mbn`, `*.jsn` | Sensor Low Power Island |
| `modem` | `image/venus.mdt` | `qcom/sdm845/beryllium/venus.mbn` | Venus HW video codec |
| `modem` | `image/wlanmdsp.mbn` | `qcom/sdm845/beryllium/wlanmdsp.mbn` | WCN3990 Wi-Fi DSP |
| `bluetooth` | `image/crnv21.bin` | `qca/beryllium/crnv21.bin` | WCN3990 BT NVM |
| `bluetooth` | `image/crbtfw21.tlv` | `qca/crbtfw21.tlv` | WCN3990 BT firmware |

Redistributable firmware (`a630_sqe.fw`, `a630_gmu.bin`, `ath10k/WCN3990/hw1.0/board-2.bin`) is installed directly from official Arch Linux ARM `linux-firmware-qcom` and `linux-firmware-atheros` packages.
