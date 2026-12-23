# Arch Linux ARM Mainline ROM for Xiaomi Poco F1 (`beryllium`)

A polished, reproducible **Arch Linux ARM (`aarch64`) + Phosh** mainline Linux custom ROM (`sdm845-mainline` 6.18.2) for the **Xiaomi Poco F1 (`beryllium` / Snapdragon 845)** — featuring **non-destructive dual-boot**, **zero-knowledge PC installers**, **TWRP/OrangeFox flashable recovery zips**, and **ready-to-flash binaries on GitHub Releases**.

> **Safe Dual-Boot Promise:** Android's `boot`, `system`, `vendor`, and `userdata` partitions are **never touched**.
> - **Press Power normally** → boots **Android**
> - **Hold Volume Up + Power** → boots **Arch Linux ARM (Phosh)**

---

## Ready-to-Flash Downloads (No Building Required!)

Download prebuilt, SHA-256 verified ROM images and TWRP/OrangeFox recovery zips directly from **[GitHub Releases](https://github.com/bashar5764/Test/releases/latest)**:

| File | Purpose |
|---|---|
| `archlinuxarm-beryllium-phosh-full-recovery-installer.zip` | **All-in-One TWRP / OrangeFox Zip** — auto-detects Tianma/EBBG panel, backs up recovery, installs rootfs to microSD/ARCH_ROOT & flashes dual-boot kernel |
| `archlinuxarm-beryllium-boot-recovery-installer.zip` | **Fast Boot-Only TWRP / OrangeFox Zip (~60 MB)** — if you flashed your microSD card via BalenaEtcher |
| `archlinuxarm-beryllium-uninstall-restore-recovery.zip` | **One-Flash Rollback Zip** — restores your original backed-up recovery |
| `archlinuxarm-beryllium-phosh.img.xz` | Compressed 4K-ext4 microSD rootfs (flashes directly in BalenaEtcher or our PC installer) |
| `archlinuxarm-beryllium-phosh.simg.xz` | Compressed Android sparse rootfs for advanced internal UFS dual-boot |
| `boot-tianma.img` / `boot-ebbg.img` | Individual ABL v0 boot images (Tianma `nt36672a` & EBBG `ft8719`) |
| `SHA256SUMS` | Checksums for verifying every download (`sha256sum -c SHA256SUMS`) |

---

## Real Screenshots (Live `aarch64` QEMU VM Captures)

> **Transparency Note:** Every image below is a genuine, unmodified framebuffer capture from our built `archlinuxarm-beryllium-phosh.img` ROM booting live inside `qemu-system-aarch64` (`virtio-gpu` at Poco F1 portrait aspect ratio `720×1440`, 2x Phosh scale), plus real terminal output from our PC installer and TWRP recovery zip test harness. Regenerate anytime with `make vm-screenshots`.

### Core Phosh Shell & Daily-Driver Apps

| Lock Screen & Welcome | Passcode Keypad | Home & App Grid | Quick Settings |
| :---: | :---: | :---: | :---: |
| ![Lock Screen](docs/screenshots/01-lockscreen.png) | ![Passcode Keypad](docs/screenshots/01b-passcode-keypad.png) | ![Home & App Grid](docs/screenshots/02-home-app-grid.png) | ![Quick Settings](docs/screenshots/03-quick-settings.png) |

| Console (`beryllium-doctor`) | Settings (Mobile) | Calls Dialer | Chatty (SMS / Matrix) |
| :---: | :---: | :---: | :---: |
| ![Console beryllium-doctor](docs/screenshots/04-console-doctor.png) | ![GNOME Settings](docs/screenshots/05-settings.png) | ![GNOME Calls](docs/screenshots/06-calls-dialer.png) | ![Chatty SMS](docs/screenshots/07-chatty-sms.png) |

| Firefox Mobile | Files (Nautilus) | Phosh Mobile Settings | Contacts |
| :---: | :---: | :---: | :---: |
| ![Firefox Mobile](docs/screenshots/08-firefox-mobile.png) | ![Files Nautilus](docs/screenshots/09-files-nautilus.png) | ![Phosh Mobile Settings](docs/screenshots/10-mobile-settings.png) | ![GNOME Contacts](docs/screenshots/11-contacts.png) |

<details>
<summary><b>More Daily-Driver Apps &amp; Installer / Recovery Captures (Click to expand)</b></summary>

#### Additional Preinstalled Mobile Apps

| Clocks | Calculator | Text Editor | Image Viewer (Loupe) |
| :---: | :---: | :---: | :---: |
| ![GNOME Clocks](docs/screenshots/12-clocks.png) | ![GNOME Calculator](docs/screenshots/13-calculator.png) | ![GNOME Text Editor](docs/screenshots/14-text-editor.png) | ![Image Viewer Loupe](docs/screenshots/15-image-viewer.png) |

#### Zero-Knowledge PC Installer & TWRP Recovery Zip Verification

![Zero-Knowledge PC Installer](docs/screenshots/16-pc-installer.png)

![TWRP Recovery Zip Verification Harness](docs/screenshots/17-twrp-recovery-harness.png)

</details>

---

## Foolproof Zero-Knowledge Installation

Read the full step-by-step **[Beginner Installation Guide](docs/BEGINNER_INSTALL_GUIDE.md)**, or pick your method:

### Method 1: Guided One-Click PC Installer (Recommended)
- **Windows 10/11:** Download/extract this repo and double-click **[`INSTALL-WINDOWS.bat`](INSTALL-WINDOWS.bat)** (auto-downloads Google `fastboot`/`adb`, verifies checksums, checks `beryllium` & unlocked bootloader).
- **Linux / macOS:**
  ```bash
  ./installer/install.sh
  ```

### Method 2: Phone-Only via TWRP / OrangeFox Recovery
1. Insert a blank **8 GB+ microSD card** into your Poco F1.
2. Flash **`archlinuxarm-beryllium-phosh-full-recovery-installer.zip`** in TWRP/OrangeFox.
3. Reboot holding **Volume Up + Power**.

### Default Login, Diagnostics & USB Recovery SSH
- **User:** `alarm` / **Default PIN:** `123456` — **change immediately** with `passwd` in Console!
- **Hardware Health Check & Self-Heal:** Run `beryllium-doctor` (or `sudo beryllium-doctor --fix`) in Console anytime.
- **Emergency USB-SSH Recovery:** Plug phone into any PC via USB-C and run:
  ```bash
  ssh alarm@172.16.42.1
  ```

---

## Key Features
- **Mainline SDM845 Kernel (`sdm845-6.18.2-r0`):** Freedreno Adreno 630 3D GPU (OpenGL ES & Vulkan), WCN3990 Bluetooth BD address fix, USB DWC3 OTG, and ath10k world regdomain.
- **Dual-Panel Auto-Detection:** Supports both **Tianma (`nt36672a`)** and **EBBG (`ft8719`)** panels automatically in TWRP zips and ADB detection.
- **Daily-Driver Phosh Suite:** Phosh + Phoc + Stevia OSK + Greetd + Calls, Chatty (SMS), Firefox, Contacts, Clocks, Calculator, Files (Nautilus), Image Viewer (Loupe), Text Editor, Settings, Console, `htop`, and `tmux`.
- **Hardened Boot & Stability:** Masks `systemd-networkd-wait-online` & `NetworkManager-wait-online` (eliminating 120s offline boot stalls), enables `systemd-resolved`, generates a clean CA trust store, configures ZRAM swap, exports `XDG_CURRENT_DESKTOP=Phosh:GNOME` for Settings/desktop portals, and guards `droid-juicer` first-boot firmware extraction against reboot loops.
- **Zero Proprietary Blobs in Git:** Firmware is automatically extracted on first boot via `droid-juicer` (or staged offline with `./scripts/extract-firmware.sh`).

---

## Building from Source (Developers)

```bash
# 1. Optional: customize defaults
cp config/build.env.example config/build.env

# 2. Build the reproducible x86_64 -> aarch64 Docker toolchain
make docker-build

# 3. Run automated verification checks (lint, manifests, bootimg geometry, mock-TWRP zip tests)
make test

# 4. Build kernel, Arch packages, Phosh rootfs, boot images, and complete GitHub Release bundle
make all UI=phosh
make release-bundle UI=phosh
make audit UI=phosh

# 5. Optional: Boot the built ROM in a real qemu-system-aarch64 VM (smoke test or re-capture screenshots)
make vm-smoke
make vm-screenshots
```

---

## Documentation
- **[Beginner Foolproof Installation Guide](docs/BEGINNER_INSTALL_GUIDE.md)** — Start here!
- **[On-Device Hardware Verification Checklist](docs/HARDWARE_TEST_CHECKLIST.md)** — Test every feature on your physical Poco F1
- **[Hardware Support Matrix & Known Caveats](docs/HARDWARE_STATUS.md)** — Honest working vs. known limitations
- **[Advanced Dual-Boot Guide (MicroSD & Internal UFS)](docs/DUAL_BOOT_INSTALL.md)**
- **[Firmware Extraction & `droid-juicer` Guide](docs/FIRMWARE.md)**
- **[XDA Developers Release Thread Template](docs/XDA_THREAD_TEMPLATE.md)**
