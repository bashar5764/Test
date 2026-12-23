# [ROM][MAINLINE LINUX][DUAL-BOOT][BERYLLIUM] Arch Linux ARM (Phosh) for Xiaomi Poco F1

```
/*
 * Your warranty is now void (bootloader unlock required).
 * This ROM uses recovery-slot dual-boot + microSD storage so Android stays untouched,
 * but you are still responsible for backing up your data before flashing anything.
 */
```

## Overview
Native mainline **Arch Linux ARM (`aarch64`)** running **Linux 6.18.2 (`sdm845-mainline`)** with **Phosh** on the **Xiaomi Poco F1 (`beryllium`)** — supporting **both Tianma (`nt36672a`) and EBBG (`ft8719`)** panels, automatic on-device firmware extraction via `droid-juicer`, and **100% non-destructive dual-boot** alongside your existing Android ROM.

- **Device:** Xiaomi Poco F1 / Pocophone F1 (`beryllium`, Snapdragon 845)
- **OS:** Arch Linux ARM (`aarch64`) + DanctNIX Mobile Repo
- **Desktop Environment:** Phosh (`phoc` Wayland compositor + `stevia` OSK + `greetd`)
- **Kernel:** `sdm845-mainline` (`sdm845-6.18.2-r0`, GPLv2 source linked below)
- **Status:** Daily-Driver Candidate (automated build, unit, boot-geometry & recovery-zip verified; physical RF/call feedback welcome)

---

## What Works
- Dual-boot via `recovery` slot (Normal Power = Android, Vol-Up + Power = Arch Linux ARM)
- Display & touch for both **Tianma** and **EBBG** panels + Freedreno GPU hardware acceleration (OpenGL ES & Vulkan)
- Wi-Fi (2.4 GHz & 5 GHz via `ath10k` + `NetworkManager` + `systemd-resolved`)
- Bluetooth (`bluez`, audio + HID)
- Cellular modem, LTE data, SMS (`Chatty`), and Voice Calls (`Calls` + `ModemManager` + `qrtr`/`rmtfs`/`pd-mapper`/`tqftpserv` + `callaudiod`)
- Audio via PipeWire + WirePlumber + Poco F1 UCM2 profiles (3.5 mm jack, earpiece, speaker, microphone)
- Sensors (`iio-sensor-proxy` accelerometer/gyro/proximity) & haptics (`feedbackd`)
- Automatic first-boot firmware extraction (`droid-juicer`) + filesystem auto-resize + ZRAM swap
- Built-in `beryllium-doctor` diagnostic/self-heal CLI + USB-RNDIS SSH recovery (`ssh alarm@172.16.42.1`)
- Daily-driver Phosh apps: Calls, Chatty (SMS), Firefox, Contacts, Clocks, Calculator, Files (Nautilus), Image Viewer (Loupe), Text Editor, Settings, Console

## Known Limitations (Honest Mainline SDM845 Status)
- **Loudspeaker volume:** Lower than stock MIUI because mainline TAS2559 driver lacks VBoost amplifier calibration. Earpiece and 3.5 mm headphones work at normal volume.
- **Fingerprint sensor:** Unsupported on mainline Linux.
- **Camera:** Experimental via `libcamera` / `pipewire-libcamera` (not yet daily-driver quality).
- **Wi-Fi MAC address:** Randomized on boot; occasional Wi-Fi/modem idle drops can be recovered with `sudo beryllium-doctor --fix`.
- **Proprietary firmware:** Never redistributed in the ROM image; automatically extracted from your phone's own Android partitions on first boot via `droid-juicer`.

---

## Downloads & Verification
All ready-to-flash images, TWRP/OrangeFox recovery zips, and verified `SHA256SUMS` are hosted on GitHub Releases:

- **Latest Release:** https://github.com/bashar5764/Test/releases/latest
- **Included Files:**
  - `archlinuxarm-beryllium-phosh-full-recovery-installer.zip` — All-in-one TWRP/OrangeFox flashable ROM zip (auto-detects panel, backs up recovery, writes rootfs to microSD/ARCH_ROOT)
  - `archlinuxarm-beryllium-boot-recovery-installer.zip` — Lightweight (~60 MB) TWRP/OrangeFox dual-boot kernel zip
  - `archlinuxarm-beryllium-uninstall-restore-recovery.zip` — One-flash rollback zip restoring your backed-up recovery
  - `archlinuxarm-beryllium-phosh.img.xz` — Compressed 4K-ext4 microSD image (flashes directly in BalenaEtcher or PC installer)
  - `archlinuxarm-beryllium-phosh.simg.xz` — Compressed Android sparse image for carved UFS partitions
  - `boot-tianma.img` & `boot-ebbg.img` — Individual ABL v0 boot images
  - `SHA256SUMS` — Verify downloads with `sha256sum -c SHA256SUMS`

---

## Installation (Zero-Knowledge Friendly)
Full step-by-step instructions: **[Beginner Installation Guide](https://github.com/bashar5764/Test/blob/main/docs/BEGINNER_INSTALL_GUIDE.md)**

1. **Easiest (PC Installer):** Download repo -> double-click `INSTALL-WINDOWS.bat` (Windows) or run `./installer/install.sh` (Linux/macOS).
2. **Phone-Only (TWRP / OrangeFox):** Insert an 8 GB+ microSD card -> flash `archlinuxarm-beryllium-phosh-full-recovery-installer.zip` -> Reboot to Recovery (Vol-Up + Power).
3. **Default Login:** User `alarm` / PIN `123456` — **change immediately** via `passwd` in Console!

---

## Source Code & Credits (GPLv2 Compliance)
- **Build System, Overlay, Installers & PKGBUILDs:** https://github.com/bashar5764/Test
- **Mainline Kernel Source (`sdm845-mainline`):** https://gitlab.com/sdm845-mainline/linux (`sdm845-6.18.2-r0`)
- **Credits:** SDM845 Mainline kernel maintainers, postmarketOS & Mobian (`droid-juicer`), DanctNIX Mobile Arch Linux, Arch Linux ARM, Phosh & GNOME teams, TWRP & OrangeFox teams.
