# Hardware Support Matrix — Xiaomi Poco F1 (`beryllium` / SDM845)

Target kernel: `sdm845-mainline` (`sdm845-6.18.2-r0` default) on Arch Linux ARM (`aarch64`).

| Subsystem | Hardware / Driver | Status | Notes |
| --- | --- | --- | --- |
| **SoC / CPU** | Qualcomm SDM845 (4×A55 + 4×A75) | Working | Full SMP, cpufreq, thermal/LMh |
| **Display (Tianma)** | `panel-novatek-nt36672a` + MSM DRM | Working | Requires `CONFIG_REGULATOR_QCOM_REFGEN=y` + `boot-tianma.img` |
| **Display (EBBG)** | `panel-ebbg-ft8719` + MSM DRM | Working | Requires `CONFIG_REGULATOR_QCOM_REFGEN=y` + `boot-ebbg.img` |
| **Touchscreen** | `novatek-nvt-ts` / `edt-ft5x06` | Working | Matched to panel DTB |
| **3D GPU** | Adreno 630 (`msm` + Mesa Freedreno/Vulkan) | Working | Needs `a630_zap.mbn` + `linux-firmware-qcom` |
| **UFS Storage** | Qualcomm UFS (`ufshcd-qcom`, 4K-native) | Working | Rootfs formatted with 4K blocks (`mkfs.ext4 -b 4096`) |
| **MicroSD Slot** | `sdhci-msm` | Working | Unified `root=LABEL=ARCH_ROOT` |
| **Wi-Fi** | WCN3990 (`ath10k_snoc`) | Working | Patched to `WOR0_WORLD` (`0x60`) for full 5 GHz midband; random MAC per boot |
| **Bluetooth** | WCN3990 (`hci_uart` / `btqca`) | Working | DT patch sets `local-bd-address` so `hci0` initializes cleanly |
| **Audio (Headphones / Earpiece)** | WCD9340 + ADSP + PipeWire + UCM2 | Working | Requires `beryllium-ucm` + `adsp.mbn` |
| **Audio (Speaker)** | TAS2559 (`snd-soc-tas2559`) | Partial | Works via `tas2559_uCDSP.bin`, quieter than Android (no mainline VBoost) |
| **USB Gadget / SSH** | DWC3 OTG + ConfigFS RNDIS | Working | Exposes `172.16.42.1` + DHCP + SSH |
| **USB Charging / Battery** | PMI8998 Fuel Gauge | Working | Battery percentage & charging status supported |
| **Cellular / Calls / SMS / Data** | SDM845 Modem + `qrtr`/`rmtfs`/`pd-mapper`/`tqftpserv` + `ModemManager` + `callaudiod` | Partial / Working | Requires `modem.mbn`/`mba.mbn`/`ipa_fws.mbn`; VoLTE carrier support varies |
| **Sensors** | Accelerometer / Gyro / Proximity (`iio-sensor-proxy`) | Partial | Needs `slpi.mbn` + sensor configs extracted by `droid-juicer` |
| **Haptics & Notification LED** | `qcom-spmi-haptics` + `leds-qcom-lpg` + `feedbackd` | Working | Configured via `90-beryllium.rules` |
| **Camera** | `qcom-camss` + `libcamera` + `pipewire-libcamera` | Experimental | Plumbing & kernel drivers enabled; mainline ISP/tuning remains WIP |
| **Fingerprint Scanner** | Goodix/FPC (Qualcomm TEE) | Unsupported | Locked behind proprietary TrustZone TA on mainline |

## Verification Commands on Device
```bash
# GPU & Wayland
eglinfo -B | head -n 20
# Audio sinks & UCM
pactl list cards short && wpctl status
# Wi-Fi & Bluetooth
nmcli device status && bluetoothctl show
# Modem & Qualcomm daemons
systemctl status qrtr-ns rmtfs pd-mapper tqftpserv ModemManager
mmcli -L
# Sensors & experimental camera
monitor-sensor
cam --list
```
