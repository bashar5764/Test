---
name: custom-rom-release
description: >-
  Guides packaging, stability auditing, TWRP/OrangeFox flashable zip creation,
  zero-knowledge installer design, and GitHub Releases / XDA publishing for
  mainline Linux and custom ROM builds on Android devices (such as Xiaomi Poco F1 beryllium).
  Use this skill whenever preparing a ROM release, building recovery-flashable zips,
  debugging Linux-phone systemd/boot stability, or writing user installation docs.
---

# Custom ROM Packaging, Verification & Release Runbook

## 1. Linux-Mobile Rootfs Stability Audit Checklist
Before packaging any release image, verify all of the following inside the target rootfs:
1. **No networkd boot hang:** Disable `systemd-networkd.service` / `systemd-networkd.socket` and mask both `systemd-networkd-wait-online.service` and `NetworkManager-wait-online.service` so offline boots never stall for 120 seconds.
2. **Working DNS:** Enable `systemd-resolved.service` whenever `/etc/resolv.conf` symlinks to `/run/systemd/resolve/stub-resolv.conf`.
3. **Clean CA trust store:** Unmount any read-only host CA bind mount before running `update-ca-trust` inside the chroot; verify `/etc/ssl/certs/ca-certificates.crt` is non-empty and contains valid PEM certificates.
4. **USB recovery channel:** Keep USB gadget RNDIS (`172.16.42.1`) and `sshd.service` enabled independently of the display stack.
5. **Boot-loop protection:** Guard first-boot firmware extractors (`droid-juicer`) with a max-attempt counter and verify expected firmware paths match the compiled DTB `firmware-name` strings.
6. **Filesystem integrity:** Run `e2fsck -fn` on the final ext4 image and `systemd-analyze verify` on enabled units.

## 2. TWRP / OrangeFox Shell Flashable Zip Rules
1. Include both `META-INF/com/google/android/update-binary` (executable POSIX `sh` script) and a stub `META-INF/com/google/android/updater-script`.
2. **Strict BusyBox `ash` compatibility:** Validate `update-binary` with `sh -n` and `shellcheck -s sh` (zero bashisms). Never rely on `mount -o loop` inside TWRP.
3. **Mandatory safety guards before any write:**
   - Assert exact device codename (`getprop ro.product.device` / `ro.build.product`).
   - Auto-detect hardware variants (e.g., Tianma `nt36672a` vs EBBG `ft8719` from `/proc/cmdline` or filename override) and abort safely if unknown.
   - Back up the target partition (`recovery`) to `/sdcard/` with a `.sha256` file before overwriting.
   - Verify embedded payload SHA-256 before writing, and verify partition read-back SHA-256 after `dd` (auto-restoring backup on mismatch).
4. **Always ship a rollback zip** that restores the saved backup with checksum verification.
5. Store pre-compressed `.xz` payloads uncompressed inside the zip (`zip -0`) so recovery streams directly via `unzip -p | xzcat | dd`.

## 3. Zero-Knowledge Installer UX Standards
- Auto-download official Google Android `platform-tools` (`adb`/`fastboot`) if missing.
- Verify `SHA256SUMS` automatically before flashing.
- Check `fastboot getvar product` and `fastboot getvar unlocked` before touching any partition.
- Refuse internal OS disks when writing microSD cards; offer a non-destructive `fastboot boot` dry run first.
- Document common platform pitfalls (Windows USB 2.0 port for Xiaomi fastboot, Google USB Driver, exact hardware button combos, MIUI overwriting recovery on normal boot).

## 4. GitHub Releases & XDA Publishing Rules
- **Never commit files >100 MB to git.** Publish all ready-to-flash `.img.xz`, `.simg.xz`, `boot-*.img`, TWRP `.zip` files, and `SHA256SUMS` on **GitHub Releases** (enforce every asset strictly `< 2 GiB`).
- Validate every release asset before upload (`xz -t`, `unzip -t`, `sha256sum -c SHA256SUMS`).
- Never commit or redistribute proprietary vendor firmware blobs.
- Publish transparent **What Works / Known Issues**, direct download links + checksums, step-by-step install + uninstall instructions, changelog, and GPLv2 kernel source links (see `docs/XDA_THREAD_TEMPLATE.md`).
