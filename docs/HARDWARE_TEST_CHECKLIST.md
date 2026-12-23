# Physical Hardware Verification Checklist — Xiaomi Poco F1 (`beryllium`)

Because automated CI/VM builds cannot test physical RF radios, touchscreens, or speakers, use this checklist on your physical Poco F1 after flashing to verify daily-driver health.

Run `beryllium-doctor` in Console (or over USB-SSH via `ssh alarm@172.16.42.1`) first and save a report with `beryllium-doctor --report` if anything fails.

| # | Subsystem | Test Procedure | Expected Result | Status |
|---|---|---|---|---|
| 1 | **Dual-Boot Safety** | Normal Power button -> boot; reboot holding Vol-Up + Power | Normal Power boots Android untouched; Vol-Up + Power boots Arch Linux ARM | [ ] |
| 2 | **Display & Touch** | Unlock Phosh lock screen (`123456`), swipe app drawer, test brightness slider | Smooth 60 Hz Freedreno display, accurate touch, backlight adjusts | [ ] |
| 3 | **First-Boot Auto-Setup** | Check `df -h /` and `beryllium-doctor` after first boot | Rootfs expanded to full microSD/partition; all 12 core firmware blobs `[PASS]` | [ ] |
| 4 | **Boot Speed & Systemd** | Run `systemd-analyze` and `systemctl --failed` | Zero failed units; no 120s networkd-wait-online stall | [ ] |
| 5 | **HTTPS & Package Manager** | Run `curl -I https://archlinuxarm.org` and `sudo pacman -Sy` | Clean TLS handshake (valid CA bundle) and repo sync succeeds | [ ] |
| 6 | **Wi-Fi (ath10k)** | Connect to 2.4 GHz & 5 GHz Wi-Fi in Settings; browse web in Firefox | Connects reliably, DNS resolves immediately via `systemd-resolved` | [ ] |
| 7 | **Bluetooth** | Pair Bluetooth headphones/speaker in Settings | Scans, pairs, and routes A2DP audio | [ ] |
| 8 | **Cellular Modem, SMS & Calls** | Insert SIM; check `mmcli -L`, send/receive SMS in Chatty, place call in Calls | SIM detected, LTE/4G data connects, voice audio routes to earpiece/mic | [ ] |
| 9 | **Audio (PipeWire + UCM)** | Play audio over earpiece, bottom speaker, and 3.5 mm headphone jack | Clear headphone/earpiece audio (note: speaker is quieter on mainline due to TAS2559 VBoost limit) | [ ] |
| 10 | **Charging & Battery** | Plug USB-C charger; check battery % and charging icon | Battery % reports accurately and charges normally | [ ] |
| 11 | **Sensors & Auto-Rotate** | Rotate phone; check screen rotation & proximity sensor during call | `iio-sensor-proxy` rotates display cleanly | [ ] |
| 12 | **USB-SSH Recovery** | Connect phone via USB-C to PC; run `ssh alarm@172.16.42.1` | Host receives `172.16.42.x` IP via DHCP and SSH connects | [ ] |
| 13 | **Sleep / Wake Stability** | Press Power button to suspend for 5+ min, then press Power to wake | Wakes cleanly without display freeze or Wi-Fi drop | [ ] |
| 14 | **Rollback / Uninstall** | Flash `uninstall-restore-recovery.zip` or run installer `--mode restore` | Original TWRP/stock recovery restored cleanly | [ ] |

## Reporting Issues
If any test fails, run:
```bash
beryllium-doctor --report
```
and attach `/tmp/beryllium-doctor-report-*.txt` when opening an issue on [bashar5764/Test](https://github.com/bashar5764/Test/issues).
