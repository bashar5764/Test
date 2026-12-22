# Dual-Boot Installation Guide (Xiaomi Poco F1 / `beryllium`)

This guide walks through installing **Arch Linux ARM** alongside **Android** using **recovery-partition dual-boot**, keeping Android's `boot` partition untouched.

## Prerequisites
1. **Unlocked Bootloader** on your Xiaomi Poco F1 (`beryllium`).
2. `adb` and `fastboot` (`android-tools`) installed on your host PC.
3. Built artifacts in `out/` (`boot-tianma.img`, `boot-ebbg.img`, `archlinuxarm-beryllium-<ui>.img`).

---

## Step 1: Identify Your Display Panel (Tianma vs EBBG)

Connect your Poco F1 to your PC while booted into Android (with USB Debugging enabled) or TWRP, then run:

```bash
./scripts/detect-panel.sh
```

Or check manually on the phone without a PC:
```bash
./scripts/detect-panel.sh --manual
```

Note whether your device uses **`tianma`** (`out/boot-tianma.img`) or **`ebbg`** (`out/boot-ebbg.img`).

---

## Step 2: Test First on MicroSD Card (Recommended, Zero Internal Risk)

### 2.1 Prepare a single partition on your microSD card
Insert a microSD card (>= 8 GB, Class 10 / UHS-I recommended) into your PC, identify its device path (e.g., `/dev/sdX`), create a single Linux partition (`/dev/sdX1`), then run:

```bash
# Non-destructive trial: write rootfs to microSD, boot Linux once via fastboot (does NOT overwrite recovery yet)
sudo dd if=out/archlinuxarm-beryllium-phosh.img of=/dev/sdX1 bs=4M conv=fsync status=progress
sync
```

Insert the microSD card into the Poco F1, reboot into fastboot mode (**Volume Down + Power**), and test non-destructively:

```bash
./scripts/flash-device.sh --panel <tianma|ebbg> --test-boot
```

### 2.2 First-Boot Sequence
1. On first boot, `beryllium-resize-rootfs.service` automatically expands the `ext4` filesystem to fill the microSD partition.
2. If you did **not** stage offline firmware before building, `beryllium-firstboot-firmware.service` runs `droid-juicer` to copy and squash Qualcomm blobs read-only from your Android `vendor`, `modem`, `bluetooth`, `dsp`, and `persist` partitions, and **automatically reboots once**.
3. On boot #2 (or boot #1 if firmware was staged offline), your selected mobile UI (Phosh / Plasma Mobile / SXMO) starts with Freedreno 3D acceleration, Wi-Fi, Bluetooth, audio, and modem enabled.
4. For debugging anytime, connect USB-C to your PC and run `ssh alarm@172.16.42.1` (password `123456`).

### 2.3 Make Dual-Boot Permanent (Flash `recovery` Partition)
Once you've confirmed Arch Linux ARM boots cleanly, reboot to fastboot and flash the recovery slot:

```bash
./scripts/flash-device.sh --panel <tianma|ebbg> --recovery-only
```

- **Normal Power** → boots **Android**
- **Hold Volume Up + Power** → boots **Arch Linux ARM**
- **Need TWRP?** Reboot to fastboot and run `fastboot boot twrp-beryllium.img`.

---

## Step 3 (Optional): Move Rootfs to an Internal UFS Partition

> **WARNING**: Repartitioning internal UFS `userdata` can require formatting Android's `userdata`. **Back up all Android files before proceeding.**

1. Boot TWRP temporarily: `fastboot boot twrp-beryllium.img`
2. Inspect your exact UFS GPT layout:
   ```bash
   adb shell parted /dev/block/sda unit GB print
   ```
3. Generate verified partition split commands using our read-only helper:
   ```bash
   ./scripts/repartition-ufs-helper.sh <userdata-start-GB> <userdata-end-GB> 16
   ```
4. Apply the printed `parted` commands in TWRP, format Android `userdata` in TWRP if prompted, then reboot to fastboot and flash:
   ```bash
   ./scripts/flash-device.sh --panel <tianma|ebbg> --ufs-partition linux
   ```
5. Remove the microSD card (or change its label so there aren't two `ARCH_ROOT` partitions!). Hold **Volume Up + Power** to boot Arch Linux ARM from fast internal UFS storage.

---

## Upgrading the Kernel Inside Arch Linux ARM
When `pacman -Syu` upgrades `linux-beryllium`, the ALPM hook automatically repacks `/boot/boot-<panel>.img`. To write the new kernel to your dual-boot `recovery` slot directly from Arch Linux ARM:

```bash
sudo /usr/lib/beryllium/repack-bootimg.sh auto --flash-recovery
```
