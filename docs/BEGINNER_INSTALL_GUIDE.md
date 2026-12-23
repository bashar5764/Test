# Beginner's Foolproof Installation Guide — Arch Linux ARM on Xiaomi Poco F1 (`beryllium`)

This guide is written for **first-time users with zero Linux or Android SDK knowledge**.

## Safety Promise (Dual-Boot Design)
- **Your Android system and personal data are NEVER erased or modified.**
- Arch Linux ARM boots from your **recovery slot** (`recovery` partition) and lives on your **microSD card**.
- **Press Power normally** -> Boots your existing **Android**.
- **Hold Volume Up + Power** -> Boots **Arch Linux ARM (Phosh)**.
- You can remove Arch Linux at any time in 30 seconds by restoring your original recovery.

---

## Before You Start (3 Prerequisites)

1. **Device check:** Confirm your phone is a **Xiaomi Poco F1 / Pocophone F1** (codename `beryllium`).
2. **Unlocked Bootloader:** Your Poco F1 bootloader must be unlocked via Xiaomi's official Mi Unlock tool.
3. **microSD Card (8 GB or larger, Class 10 / UHS-I recommended):** Everything on this microSD card will be replaced with Arch Linux ARM. Back up any photos/files on the SD card first.
4. **Charge your phone to at least 50%** and use a reliable **USB data cable** (on Windows, plug into a **USB 2.0** port — Xiaomi fastboot can disconnect on some USB 3.0 ports).

---

## Choose Your Installation Method

- **Method A (Easiest — Recommended for Everyone):** Guided One-Click PC Installer (Windows / Linux / macOS) — automatically downloads `fastboot`, verifies checksums, and walks you through every click.
- **Method B (No PC Needed if you have TWRP / OrangeFox):** Flashable Recovery `.zip` directly on your phone.

---

## Method A: Guided One-Click PC Installer (Recommended)

### On Windows 10 / 11
1. Download or clone this repository (click **Code -> Download ZIP** on GitHub and extract it).
2. Double-click **`INSTALL-WINDOWS.bat`**.
3. Choose **Option 1 (Full Dual-Boot Install)**.
4. The installer automatically:
   - Downloads official Google Android `adb` / `fastboot` tools.
   - Downloads the latest verified `archlinuxarm-beryllium-phosh.img.xz` from GitHub Releases and checks its SHA-256 checksum.
   - Opens the folder with the image so you can flash it to your microSD card with [BalenaEtcher](https://etcher.balena.io/) (just select the `.img.xz` file directly — no unzipping needed!).
   - Helps you check your screen panel (**Tianma** vs **EBBG**):
     - On Android, dial `*#*#6484#*#*` -> **1. Check version info** -> **LCM information**.
     - `nt36672a` / `tianma` = **Tianma**; `ft8719` / `ebbg` = **EBBG**.
   - Verifies your phone is a `beryllium` with an unlocked bootloader.
   - Flashes `boot-<panel>.img` to `recovery` (leaving Android completely untouched).

> **Tip (Zero-Risk Test):** Pick **Option 2 (Zero-Risk Test Boot)** first to boot Arch Linux once over USB without flashing anything to your phone!

### On Linux or macOS
1. Open Terminal in this repository folder and run:
   ```bash
   ./installer/install.sh
   ```
2. Follow the numbered prompts (Option 1 for Full Install, Option 2 for Zero-Risk Test Boot).

![Guided PC Installer output](screenshots/16-pc-installer.png)

---

## Method B: TWRP / OrangeFox Flashable Recovery Zip (Phone-Only)

If you already have **TWRP** or **OrangeFox** recovery installed on your Poco F1:

### Option B1: All-in-One Recovery Zip (Flashes Rootfs + Dual-Boot Kernel)
1. Download **`archlinuxarm-beryllium-phosh-full-recovery-installer.zip`** from the [GitHub Releases](https://github.com/bashar5764/Test/releases/latest) page onto your phone's internal storage (`/sdcard/Download`).
2. Insert your blank **8 GB+ microSD card** into the Poco F1.
3. Boot into TWRP/OrangeFox (**Volume Up + Power**).
4. Tap **Install** -> pick `archlinuxarm-beryllium-phosh-full-recovery-installer.zip` -> **Swipe to Confirm Flash**.
5. Wait 2–5 minutes while the installer automatically:
   - Verifies your phone is `beryllium`.
   - Auto-detects your **Tianma** or **EBBG** screen panel.
   - Streams Arch Linux ARM onto your microSD card.
   - Saves a backup of your current TWRP/OrangeFox recovery to `/sdcard/beryllium-recovery-backup.img`.
   - Flashes the matching Arch Linux boot image to `recovery` and verifies it via SHA-256 read-back.
6. Tap **Reboot -> Recovery** (or power off and hold **Volume Up + Power**) to boot Arch Linux ARM!

### Option B2: Fast Boot-Only Recovery Zip (~60 MB)
If you already flashed `archlinuxarm-beryllium-phosh.img.xz` to your microSD card using BalenaEtcher on a PC, flash the smaller **`archlinuxarm-beryllium-boot-recovery-installer.zip`** in TWRP/OrangeFox instead! It finishes in ~5 seconds.

> **Panel Override Tip:** If your custom recovery ever fails to auto-detect your panel, simply rename the zip to include `tianma` or `ebbg` in the filename (e.g., `beryllium-tianma-installer.zip`) and flash again.

![Verified TWRP Recovery Zip Installer output](screenshots/17-twrp-recovery-harness.png)

---

## First Boot & Securing Your Phone

1. Power off your Poco F1, then hold **Volume Up + Power** until the **POCO** logo appears, then release.
2. **Wait ~2 minutes on the very first boot:**
   - The system automatically expands your microSD filesystem to use the full card.
   - `droid-juicer` automatically extracts your Poco F1's own GPU/Wi-Fi/Modem/Audio firmware from your Android partitions and **reboots once** so all hardware comes up cleanly.
   - Hold **Volume Up + Power** on that automatic reboot to enter Arch Linux ARM (if you don't hold Volume Up, it boots Android safely — just reboot holding Volume Up + Power again).
3. On the **Phosh lock screen**, swipe up and enter the default PIN: **`123456`**.
4. **Immediately change your password/PIN:** Open the **Console** app and run:
   ```bash
   passwd
   ```
5. Check all hardware subsystems anytime by running:
   ```bash
   beryllium-doctor
   ```

### What You'll See on First Boot *(Captured live from our ROM in an `aarch64` QEMU VM)*

| 1. Lock Screen & Welcome | 2. Enter PIN (`123456`) | 3. Phosh Home Grid | 4. Run `beryllium-doctor` |
| :---: | :---: | :---: | :---: |
| ![Lock Screen](screenshots/01-lockscreen.png) | ![Passcode Keypad](screenshots/01b-passcode-keypad.png) | ![Home Grid](screenshots/02-home-app-grid.png) | ![beryllium-doctor](screenshots/04-console-doctor.png) |

---

## How to Uninstall / Restore Original Recovery

- **Via TWRP/OrangeFox (if booted via `fastboot boot twrp.img`):** Flash **`archlinuxarm-beryllium-uninstall-restore-recovery.zip`** — it automatically restores `/sdcard/beryllium-recovery-backup.img` with checksum verification!
- **Via PC Installer:** Run `./installer/install.sh --mode restore` (or `INSTALL-WINDOWS.bat` -> Option 4) and select your stock or TWRP recovery `.img`.
- Remove or reformat your microSD card. Android was never touched.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Screen stays black after flashing | Wrong panel (`tianma` vs `ebbg`) selected | Boot Fastboot (**Vol-Down + Power**) and flash the other `boot-<panel>.img`. Cannot brick! |
| Phone boots back into Android instead of Arch | Volume Up wasn't held long enough, or MIUI overwrote recovery | Hold **Vol-Up + Power** until the POCO logo appears. After flashing in Fastboot, hold **Vol-Up + Power** directly instead of booting MIUI first. |
| Windows doesn't see phone in Fastboot | Missing driver or USB 3.0 quirk | Plug into a **USB 2.0** port and install the official Google USB Driver via Windows Device Manager. |
| Wi-Fi or Modem missing after first boot | First-boot firmware reboot didn't complete | Open Console (or USB-SSH: `ssh alarm@172.16.42.1`) and run `sudo beryllium-doctor --fix`, then reboot. |
| Need emergency shell access if screen fails | USB RNDIS recovery network is always active | Plug USB cable into your PC -> connect via `ssh alarm@172.16.42.1` (password `123456`). |
