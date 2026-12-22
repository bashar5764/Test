# Arch Linux ARM Mainline Port for Xiaomi Poco F1 (`beryllium`)

A reproducible Dockerized build pipeline, Arch Linux ARM (`aarch64`) package suite, and recovery-partition dual-boot toolkit for running **mainline Linux (`sdm845-mainline`) + Arch Linux ARM** alongside Android on the **Xiaomi Poco F1 (`beryllium` / Snapdragon 845)**.

## Key Features
- **Mainline SDM845 Kernel**: Cross-compiles `gitlab.com/sdm845-mainline/linux` (pinned to `sdm845-6.18.2-r0`, overridable via `KERNEL_TAG`) with Freedreno Adreno 630 3D GPU acceleration and Poco F1 fixes (WCN3990 Bluetooth BD address, USB DWC3 OTG, ath10k world regdomain).
- **Dual-Panel Support**: Builds both `out/boot-tianma.img` (`nt36672a`) and `out/boot-ebbg.img` (`ft8719`) sharing a single unified rootfs, plus `./scripts/detect-panel.sh` to identify your device's panel.
- **Recovery-Partition Dual-Boot**: Leaves Android's `boot` partition untouched:
  - **Power** → boots **Android**
  - **Volume Up + Power** → boots **Arch Linux ARM**
  - Need TWRP? Run `fastboot boot twrp.img` anytime.
- **Unified Storage (`LABEL=ARCH_ROOT`)**: 4K-block `ext4` rootfs with first-boot auto-resize works identically on **either** a microSD card **or** a carved internal UFS partition.
- **Configurable Mobile UI**: Choose `UI=phosh` (default), `UI=plasma-mobile`, `UI=sxmo`, or `UI=headless`.
- **Full Hardware Stack**: Display/Touch, Freedreno 3D GPU, Wi-Fi/BT, PipeWire + Poco F1 ALSA UCM2 audio, battery/thermal, USB gadget SSH (`172.16.42.1`), Qualcomm telephony stack (`qrtr`, `rmtfs`, `pd-mapper`, `tqftpserv`, `ModemManager`, `callaudiod`), sensors/haptics (`iio-sensor-proxy`, `feedbackd`), and experimental `libcamera` plumbing.
- **Dual-Layer Firmware**: Never commits proprietary Xiaomi/Qualcomm blobs to git — extract offline via `./scripts/extract-firmware.sh` **or** let `droid-juicer` extract automatically on first boot from your phone's untouched Android partitions.

## Quick Start

```bash
# 1. Optional: copy and customize build defaults
cp config/build.env.example config/build.env

# 2. Build the reproducible Docker toolchain container
make docker-build

# 3. Run automated verification checks
make test

# 4. Build kernel, Arch packages, rootfs (UI=phosh|plasma-mobile|sxmo|headless), and dual-panel boot images
make all UI=phosh
```

Output artifacts are placed in `out/`:
- `out/boot-tianma.img` — Boot image for Poco F1 with Tianma (`nt36672a`) panel
- `out/boot-ebbg.img` — Boot image for Poco F1 with EBBG (`ft8719`) panel
- `out/archlinuxarm-beryllium-<ui>.img` — Raw 4K-block `ext4` rootfs (`LABEL=ARCH_ROOT`)
- `out/archlinuxarm-beryllium-<ui>.simg` — Android sparse rootfs image for `fastboot flash`
- `out/SHA256SUMS`

## Default Login & USB Recovery SSH
- **User**: `alarm` / **Password**: `123456` (change immediately via `passwd` on first login!)
- **USB Gadget SSH**: Plug the Poco F1 into a PC over USB-C and connect via:
  ```bash
  ssh alarm@172.16.42.1
  ```

## Documentation
- [Dual-Boot Installation Guide (MicroSD & Internal UFS)](docs/DUAL_BOOT_INSTALL.md)
- [Firmware Extraction & `droid-juicer` Guide](docs/FIRMWARE.md)
- [Hardware Support Matrix & Known Caveats](docs/HARDWARE_STATUS.md)
