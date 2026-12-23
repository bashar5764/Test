#!/usr/bin/env bash
set -euo pipefail

# Repeatable QEMU aarch64 VM Boot Smoke Test & Real Screenshot Capture Harness
# Boots an isolated copy of out/archlinuxarm-beryllium-phosh.img using an Arch Linux ARM
# generic virt kernel + virtio-gpu at 720x1440 (2x Phosh mobile scale), verifies live
# systemd + Phosh + Stevia + PipeWire runtime health, and captures genuine PNG screenshots
# into docs/screenshots/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_cmd qemu-system-aarch64
require_cmd python3
require_cmd sshpass
require_cmd ssh

ROOTFS_IMG="${OUT_DIR}/archlinuxarm-beryllium-${UI}.img"
SCREENSHOT_DIR="${ROOT_DIR}/docs/screenshots"
WORK_VM_DIR="${BERYLLIUM_VM_WORKDIR:-/tmp/beryllium-vm-test}"
MON_SOCK="/tmp/beryllium-qemu-mon-$$.sock"
SSH_PORT="${BERYLLIUM_VM_SSH_PORT:-2222}"
SMOKE_ONLY=0
QEMU_PID=""

usage() {
  cat <<'EOF'
Usage: scripts/capture-vm-screenshots.sh [options]

Options:
  --rootfs <path>      Path to built rootfs .img (default: out/archlinuxarm-beryllium-phosh.img)
  --out-dir <dir>      Output directory for PNGs (default: docs/screenshots)
  --work-dir <dir>     Scratch directory for VM disk/kernel (default: /tmp/beryllium-vm-test)
  --smoke-only         Boot VM, assert systemd/Phosh/wallpaper/groups health, and exit without capturing apps
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rootfs) ROOTFS_IMG="$2"; shift 2 ;;
    --out-dir) SCREENSHOT_DIR="$2"; shift 2 ;;
    --work-dir) WORK_VM_DIR="$2"; shift 2 ;;
    --smoke-only) SMOKE_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -f "${ROOTFS_IMG}" ]] || die "Rootfs image not found: ${ROOTFS_IMG}"

cleanup() {
  if [[ -n "${QEMU_PID}" ]] && kill -0 "${QEMU_PID}" 2>/dev/null; then
    kill "${QEMU_PID}" 2>/dev/null || true
    wait "${QEMU_PID}" 2>/dev/null || true
  fi
  rm -f "${MON_SOCK}"
}
trap cleanup EXIT

mkdir -p "${WORK_VM_DIR}" "${SCREENSHOT_DIR}"

# 1. Prepare Arch Linux ARM generic virt kernel/initrd/modules (for QEMU virtio-gpu/virtio-blk)
VIRT_DIR="${WORK_VM_DIR}/virt-kernel"
if [[ ! -f "${VIRT_DIR}/boot/Image" || ! -f "${VIRT_DIR}/boot/initramfs-linux.img" ]]; then
  TARBALL="${WORK_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"
  if [[ ! -f "${TARBALL}" ]]; then
    TARBALL="${WORK_VM_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"
    log "Downloading Arch Linux ARM tarball for QEMU virt kernel..."
    curl -fsSL --retry 3 "${ALARM_TARBALL_URL}" -o "${TARBALL}"
  fi
  mkdir -p "${VIRT_DIR}"
  log "Extracting generic aarch64 virt kernel + virtio modules..."
  tar -xzf "${TARBALL}" -C "${VIRT_DIR}" ./boot ./usr/lib/modules
fi

KMOD_VER="$(find "${VIRT_DIR}/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | head -n 1)"
[[ -n "${KMOD_VER}" ]] || die "Could not find virt kernel modules directory in ${VIRT_DIR}/usr/lib/modules"

# 2. Clone rootfs into an isolated VM disk and inject ONLY the temporary virt kernel modules
#    and a temporary [output:Virtual-1] 720x1440 @ scale=2 section in phoc.ini for VM display geometry.
VM_DISK="${WORK_VM_DIR}/vm-rootfs.img"
log "Preparing isolated VM copy of ${ROOTFS_IMG} -> ${VM_DISK} (original image untouched)..."
cp --sparse=always "${ROOTFS_IMG}" "${VM_DISK}"

docker run --rm --privileged \
  -v "${WORK_VM_DIR}:/vm" \
  beryllium-arch-builder:latest bash -euo pipefail -c "
    mkdir -p /mnt/vm
    mount -o loop /vm/vm-rootfs.img /mnt/vm
    trap 'umount /mnt/vm' EXIT
    cp -a '/vm/virt-kernel/usr/lib/modules/${KMOD_VER}' /mnt/vm/usr/lib/modules/
    if ! grep -q '^\[output:Virtual-1\]' /mnt/vm/etc/phosh/phoc.ini 2>/dev/null; then
      mkdir -p /mnt/vm/etc/phosh
      cat >> /mnt/vm/etc/phosh/phoc.ini <<'PHOC'

[output:Virtual-1]
mode = 720x1440
scale = 2
PHOC
    fi
  "

# 3. Boot our real ROM inside qemu-system-aarch64
SERIAL_LOG="${WORK_VM_DIR}/serial.log"
STDERR_LOG="${WORK_VM_DIR}/qemu-stderr.log"
rm -f "${MON_SOCK}" "${SERIAL_LOG}" "${STDERR_LOG}"

log "Booting Arch Linux ARM Phosh ROM inside qemu-system-aarch64 (720x1440 @ 2x virtio-gpu)..."
qemu-system-aarch64 \
  -M virt \
  -cpu max,pauth-impdef=on \
  -smp 4 \
  -m 3072 \
  -kernel "${VIRT_DIR}/boot/Image" \
  -initrd "${VIRT_DIR}/boot/initramfs-linux.img" \
  -append "root=LABEL=ARCH_ROOT rw rootwait console=ttyAMA0,115200" \
  -drive "file=${VM_DISK},format=raw,if=virtio" \
  -device virtio-gpu-pci,xres=720,yres=1440 \
  -device virtio-keyboard-pci \
  -device virtio-tablet-pci \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22" \
  -device virtio-net-pci,netdev=net0,romfile="" \
  -display none \
  -monitor "unix:${MON_SOCK},server,nowait" \
  -serial "file:${SERIAL_LOG}" \
  2>"${STDERR_LOG}" &
QEMU_PID=$!

vm_ssh() {
  sshpass -p "${DEFAULT_PASS}" ssh \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o LogLevel=ERROR \
    -o ConnectTimeout=5 \
    -p "${SSH_PORT}" "${DEFAULT_USER}@127.0.0.1" "$@"
}

log "Waiting for VM SSH readiness on 127.0.0.1:${SSH_PORT}..."
READY=0
for _ in $(seq 1 60); do
  if ! kill -0 "${QEMU_PID}" 2>/dev/null; then
    cat "${STDERR_LOG}" >&2 || true
    die "QEMU exited unexpectedly during boot!"
  fi
  if vm_ssh 'echo SSH_READY' 2>/dev/null | grep -q SSH_READY; then
    READY=1
    break
  fi
  sleep 4
done
[[ "${READY}" == "1" ]] || die "Timed out waiting for VM SSH after 240s."
log "VM SSH connected!"

log "Waiting for Phosh shell & Stevia OSK to finish starting..."
PHOSH_UP=0
for _ in $(seq 1 45); do
  if vm_ssh 'journalctl -b --no-pager | grep -q "Phosh ready" && pgrep -x phosh >/dev/null' 2>/dev/null; then
    PHOSH_UP=1
    break
  fi
  sleep 4
done
[[ "${PHOSH_UP}" == "1" ]] || die "Timed out waiting for Phosh ready!"
sleep 6
log "Phosh is live and ready!"

# 4. Run live VM runtime health assertions
log "Running live VM runtime audit assertions..."
# shellcheck disable=SC2016
vm_ssh '
  set -euo pipefail
  echo "Kernel: $(uname -a)"
  echo "Groups: $(id -Gn)"
  id -Gn | tr " " "\n" | grep -qx network
  id -Gn | tr " " "\n" | grep -qx rfkill
  for svc in NetworkManager systemd-resolved ModemManager greetd sshd; do
    test "$(systemctl is-active "${svc}.service")" = "active"
  done
  for usvc in pipewire pipewire-pulse wireplumber; do
    test "$(systemctl --user is-active "${usvc}.service")" = "active"
  done
  if journalctl -b --no-pager | grep -q "Failed to load background image"; then
    echo "FAIL: Phosh failed to load wallpaper!" >&2
    exit 1
  fi
  PHOSH_PID="$(pgrep -x phosh | head -n 1)"
  if ! tr "\0" "\n" < "/proc/${PHOSH_PID}/environ" | grep -q "^XDG_CURRENT_DESKTOP=.*Phosh"; then
    echo "FAIL: XDG_CURRENT_DESKTOP missing from live Phosh process environment!" >&2
    exit 1
  fi
  NON_QCOM_FAILED="$(systemctl --failed --no-legend --no-pager | grep -Ev "pd-mapper|rmtfs" || true)"
  if [[ -n "${NON_QCOM_FAILED}" ]]; then
    echo "FAIL: Unexpected failed system units:" >&2
    echo "${NON_QCOM_FAILED}" >&2
    exit 1
  fi
  USER_FAILED="$(systemctl --user --failed --no-legend --no-pager || true)"
  if [[ -n "${USER_FAILED}" ]]; then
    echo "FAIL: Failed user units:" >&2
    echo "${USER_FAILED}" >&2
    exit 1
  fi
  echo "[PASS] Live VM runtime audit passed (Phosh, Stevia, PipeWire, NetworkManager, wallpaper, XDG_CURRENT_DESKTOP, groups)."
'

if [[ "${SMOKE_ONLY}" == "1" ]]; then
  log "Smoke-only VM test passed!"
  exit 0
fi

# 5. Capture genuine Phosh UI & daily-driver app screenshots via QEMU monitor screendump
log "Capturing real Phosh UI and daily-driver app screenshots into ${SCREENSHOT_DIR}..."
python3 - "${MON_SOCK}" "${SCREENSHOT_DIR}" "${WORK_VM_DIR}" "${SSH_PORT}" "${DEFAULT_USER}" "${DEFAULT_PASS}" <<'PY'
import os, socket, subprocess, sys, time
from PIL import Image, ImageChops, ImageStat

mon_sock, out_dir, work_dir, ssh_port, user, password = sys.argv[1:7]

def qmp_send(cmd, wait=0.4):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(mon_sock)
    s.settimeout(2.0)
    try:
        s.recv(4096)
    except Exception:
        pass
    s.sendall((cmd + "\n").encode())
    time.sleep(wait)
    s.close()

def vm_exec(cmd, background=False):
    full = cmd
    if background:
        full = (
            "export WAYLAND_DISPLAY=wayland-0 "
            "XDG_RUNTIME_DIR=/run/user/1000 "
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
            "XDG_CURRENT_DESKTOP=Phosh:GNOME "
            "XDG_SESSION_DESKTOP=phosh "
            "XDG_SESSION_TYPE=wayland "
            "GDK_DISABLE=vulkan,gl "
            "GSK_RENDERER=cairo; "
            f"nohup {cmd} >/tmp/vm-app.log 2>&1 </dev/null &"
        )
    subprocess.run(
        [
            "sshpass", "-p", password, "ssh",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "LogLevel=ERROR",
            "-p", ssh_port, f"{user}@127.0.0.1", full,
        ],
        check=False,
    )

def dump_img(name):
    ppm = os.path.join(work_dir, name)
    qmp_send(f"screendump {ppm}", wait=0.9)
    return Image.open(ppm).convert("RGB")

def save_png(img, filename):
    png = os.path.join(out_dir, filename)
    img.save(png, "PNG", optimize=True)
    print(f"[CAPTURED] {png} ({img.size[0]}x{img.size[1]})", flush=True)

def viewport_diff(a, b, box=(0, 80, 720, 1400)):
    diff = ImageChops.difference(a.crop(box), b.crop(box))
    return sum(ImageStat.Stat(diff).mean) / 3.0

def close_apps():
    vm_exec(
        "pkill -9 -f '[k]gx|[g]nome-console|[g]nome-control-center|[g]nome-calls|[c]hatty|"
        "[f]irefox|[G]eckoMain|[W]eb Content|[h]ttp.server|[n]autilus|[p]hosh-mobile-settings|"
        "[g]nome-contacts|[g]nome-clocks|[g]nome-calculator|[g]nome-text-editor|[l]oupe' 2>/dev/null || true"
    )
    time.sleep(2.5)

# 1) Lock Screen (wake lock screen so clock, wallpaper, and first-boot welcome notification show)
qmp_send("sendkey shift", wait=2.5)
save_png(dump_img("lock.ppm"), "01-lockscreen.png")

# 2) Passcode Keypad
qmp_send("sendkey spc", wait=2.5)
save_png(dump_img("keypad.ppm"), "01b-passcode-keypad.png")

# 3) Unlock with default PIN (clear leading space from spc first)
for _ in range(4):
    qmp_send("sendkey backspace", wait=0.2)
for ch in password:
    qmp_send(f"sendkey {ch}", wait=0.25)
qmp_send("sendkey ret", wait=6.0)

img_home = dump_img("home.ppm")
save_png(img_home, "02-home-app-grid.png")

# Capture an empty desktop reference (toggle Overview off and back on)
qmp_send("sendkey meta_l-s", wait=2.0)
img_empty = dump_img("empty.ppm")
qmp_send("sendkey meta_l-s", wait=2.0)

# 4) Quick Settings Drawer (Super+M)
qmp_send("sendkey meta_l-m", wait=3.0)
save_png(dump_img("qs.ppm"), "03-quick-settings.png")
qmp_send("sendkey esc", wait=2.0)

def capture_app(filename, launch_cmd, timeout=90, extra_wait=3.0):
    close_apps()
    vm_exec(launch_cmd, background=True)
    for t in range(4, timeout + 1, 3):
        time.sleep(3.0)
        cur = dump_img("probe.ppm")
        d_home = viewport_diff(cur, img_home)
        d_empty = viewport_diff(cur, img_empty)
        if d_home > 10.0 and d_empty > 10.0:
            time.sleep(extra_wait)
            final = dump_img("final.ppm")
            save_png(final, filename)
            close_apps()
            return
    raise RuntimeError(f"Timed out waiting for {filename} ({launch_cmd})")

# 5-15) Daily-driver mobile apps
capture_app(
    "04-console-doctor.png",
    "kgx --title='beryllium-doctor' -e bash -lc 'beryllium-doctor || true; echo; sleep 120'",
)
capture_app("05-settings.png", "gnome-control-center network")
capture_app("06-calls-dialer.png", "gnome-calls")
capture_app("07-chatty-sms.png", "chatty")

# 8) Firefox Mobile rendering an offline localhost status page
close_apps()
vm_exec(r"""
rm -rf "$HOME/ff-demo" "$HOME/www-demo"
mkdir -p "$HOME/ff-demo" "$HOME/www-demo"
cat > "$HOME/www-demo/index.html" <<'HTML'
<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Arch Linux ARM — Poco F1</title>
  <style>
    body{font-family:sans-serif;background:#0f172a;color:#f8fafc;margin:0;padding:18px}
    .hero{background:linear-gradient(135deg,#1d4ed8,#0f766e);border-radius:16px;padding:18px;margin-bottom:14px}
    h1{font-size:21px;margin:0 0 6px;color:#ffffff}
    .sub{font-size:13px;color:#dbeafe;margin:0 0 10px}
    .badge{display:inline-block;background:rgba(15,23,42,.55);color:#7dd3fc;padding:4px 9px;border-radius:999px;font-size:11px;margin:0 5px 5px 0;font-weight:700}
    .card{background:#1e293b;border-radius:14px;padding:14px 16px;margin-bottom:12px;border:1px solid #334155}
    h2{font-size:15px;margin:0 0 8px;color:#38bdf8}
    ul{margin:0;padding-left:18px}
    li{font-size:13px;line-height:1.5;color:#e2e8f0;margin-bottom:4px}
    code{background:#0f172a;padding:2px 6px;border-radius:6px;color:#93c5fd;font-size:12px}
  </style>
</head>
<body>
  <div class="hero">
    <h1>Arch Linux ARM on Poco F1</h1>
    <p class="sub">Mainline Linux 6.18.2 (SDM845) + Phosh Wayland</p>
    <span class="badge">Tianma &amp; EBBG</span>
    <span class="badge">Adreno 630</span>
    <span class="badge">Dual-Boot Safe</span>
  </div>
  <div class="card">
    <h2>Daily-Driver Ready</h2>
    <ul>
      <li><b>Non-destructive dual-boot</b> from recovery slot</li>
      <li><b>Calls, Chatty SMS, Firefox, Files, Clocks, Contacts</b></li>
      <li><b>PipeWire + WirePlumber</b> with Poco F1 UCM2 audio</li>
      <li><b>Self-healing diagnostics:</b> <code>beryllium-doctor</code></li>
      <li><b>Emergency USB-SSH:</b> <code>ssh alarm@172.16.42.1</code></li>
    </ul>
  </div>
</body>
</html>
HTML
cat > "$HOME/ff-demo/user.js" <<'JS'
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("browser.startup.page", 1);
user_pref("browser.startup.homepage", "http://127.0.0.1:8765/");
user_pref("trailhead.firstrun.didSeeAboutWelcome", true);
user_pref("datareporting.policy.firstRunURL", "");
user_pref("browser.tabs.remote.autostart", false);
user_pref("fission.autostart", false);
user_pref("gfx.webrender.software", true);
user_pref("layers.acceleration.disabled", true);
user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
JS
""")
vm_exec("nohup python3 -m http.server 8765 --bind 127.0.0.1 --directory \"$HOME/www-demo\" >/tmp/www.log 2>&1 </dev/null &")
time.sleep(1.5)
vm_exec("MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_CONTENT_SANDBOX=1 firefox --no-remote --profile \"$HOME/ff-demo\" http://127.0.0.1:8765/", background=True)
ff_ok = False
for t in range(15, 200, 5):
    time.sleep(5.0)
    cur = dump_img("ff-probe.ppm")
    vs_home = viewport_diff(cur, img_home)
    body_std = sum(ImageStat.Stat(cur.crop((40, 280, 680, 1300))).stddev) / 3.0
    if vs_home > 20.0 and body_std > 18.0:
        time.sleep(5.0)
        save_png(dump_img("ff-final.ppm"), "08-firefox-mobile.png")
        ff_ok = True
        break
close_apps()
vm_exec("rm -rf \"$HOME/ff-demo\" \"$HOME/www-demo\"")
if not ff_ok:
    raise RuntimeError("Timed out waiting for Firefox page content paint")

capture_app("09-files-nautilus.png", "nautilus /home/alarm")
capture_app("10-mobile-settings.png", "phosh-mobile-settings")
capture_app("11-contacts.png", "gnome-contacts")
capture_app("12-clocks.png", "gnome-clocks")
capture_app("13-calculator.png", "gnome-calculator")
capture_app("14-text-editor.png", "gnome-text-editor /etc/os-release")
capture_app("15-image-viewer.png", "loupe /usr/share/backgrounds/gnome/blobs-d.svg")
PY

# 6. Capture crisp terminal screenshots from REAL execution output of PC installer & mock-TWRP recovery flasher
log "Capturing real PC installer & mock-TWRP recovery flasher terminal screenshots..."
python3 - "${ROOT_DIR}" "${SCREENSHOT_DIR}" <<'PY'
import os, re, subprocess, sys
from PIL import Image, ImageDraw, ImageFont

root_dir, out_dir = sys.argv[1:3]
ansi_re = re.compile(r"\x1b\[[0-9;]*m")

def find_mono_font(size):
    for p in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
        "/usr/share/fonts/truetype/ubuntu/UbuntuMono-R.ttf",
    ):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()

def render_terminal(title, command_line, lines, out_path):
    font = find_mono_font(16)
    title_font = find_mono_font(15)
    pad_x, pad_y = 24, 20
    header_h = 40
    line_h = 22
    max_cols = max([len(l) for l in lines] + [len(command_line) + 6, 84])
    width = min(max(920, max_cols * 10 + pad_x * 2), 1240)
    height = header_h + pad_y * 2 + (len(lines) + 2) * line_h

    img = Image.new("RGB", (width, height), (17, 24, 39))
    draw = ImageDraw.Draw(img)

    draw.rectangle([(0, 0), (width, header_h)], fill=(31, 41, 55))
    draw.ellipse([(16, 13), (28, 25)], fill=(239, 68, 68))
    draw.ellipse([(36, 13), (48, 25)], fill=(245, 158, 11))
    draw.ellipse([(56, 13), (68, 25)], fill=(34, 197, 94))
    draw.text((88, 11), title, fill=(229, 231, 235), font=title_font)

    y = header_h + pad_y
    draw.text((pad_x, y), f"$ {command_line}", fill=(56, 189, 248), font=font)
    y += line_h + 6

    for raw in lines:
        line = raw[:118]
        color = (229, 231, 235)
        if "[PASS]" in line or "[OK]" in line or "SUCCESS" in line or "Environment check passed" in line:
            color = (74, 222, 128)
        elif "[WARN]" in line:
            color = (250, 204, 21)
        elif "ERROR" in line or "[FAIL]" in line:
            color = (248, 113, 113)
        elif line.startswith("===") or line.startswith("Options:") or line.startswith("Examples:"):
            color = (147, 197, 253)
        draw.text((pad_x, y), line, fill=color, font=font)
        y += line_h

    img.save(out_path, "PNG", optimize=True)
    print(f"[CAPTURED] {out_path} ({width}x{height})", flush=True)

p1 = subprocess.run(
    ["bash", "-lc", f"cd '{root_dir}' && ./installer/install.sh --check-env && echo && ./installer/install.sh --help"],
    capture_output=True, text=True, check=True,
)
lines1 = [ansi_re.sub("", l) for l in p1.stdout.splitlines()]
render_terminal(
    "Zero-Knowledge Guided Installer (installer/install.sh)",
    "./installer/install.sh --check-env && ./installer/install.sh --help",
    lines1,
    os.path.join(out_dir, "16-pc-installer.png"),
)

p2 = subprocess.run(
    ["bash", "-lc", f"cd '{root_dir}' && ./tests/test-recovery-zips.sh"],
    capture_output=True, text=True, check=True,
)
lines2 = [ansi_re.sub("", l) for l in (p2.stdout + p2.stderr).splitlines()]
render_terminal(
    "TWRP / OrangeFox Recovery Zip Verification Harness (tests/test-recovery-zips.sh)",
    "./tests/test-recovery-zips.sh",
    lines2,
    os.path.join(out_dir, "17-twrp-recovery-harness.png"),
)
PY

if command -v optipng >/dev/null 2>&1; then
  log "Optimizing PNG sizes with optipng -o2..."
  optipng -quiet -o2 "${SCREENSHOT_DIR}"/*.png
fi

log "All VM screenshots captured and optimized in ${SCREENSHOT_DIR}:"
ls -lh "${SCREENSHOT_DIR}"
