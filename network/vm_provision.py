"""VM provisioning: image download/verify, cloud-init seeds, qemu args,
and base-image preparation for terminal9-3.9.3 vm-session."""
#!/usr/bin/python3 -I
"""Launch a headless Debian VM in a Terminal9 pane."""
import hashlib
import fcntl
import json
import os
from pathlib import Path
import re
import runpy
import selectors
import shlex
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import textwrap
import threading
import time
import urllib.request

IMAGE_NAME = "debian-13-genericcloud-amd64.qcow2"
IMAGE_ROOT = "https://cloud.debian.org/images/cloud/trixie/latest"
PREPARED_NAME = "terminal9-debian13-headless-v8.qcow2"
INSTANCE_ID = "terminal9-headless-v8"
GUI_PREPARED_NAME = "terminal9-debian13-desktop-v9.qcow2"
GUI_INSTANCE_ID = "terminal9-desktop-v9"
DISK_NAME = "terminal9-vm-encrypted.qcow2"
LEGACY_DISK_NAME = "terminal9-vm.qcow2"
DISK_SIZE = "24G"
MEMORY_MB = "4096"
CPUS = "2"
READY_MARKER = "TERMINAL9_VM_READY"
CONTROL_PORT = "/dev/virtio-ports/org.terminal9.control"
PAUSE_TAG = "terminal9-migration-v2"
PAUSE_REQUEST = ".terminal9-vmpause-request"
SUSPENDED_MARKER = ".terminal9-vm-suspended"
STATE_FILE = ".terminal9-vm-state.enc"
SECRET_ID = "terminal9-vm-key"

CONTROL_CODES = {
    "clear": b"C", "save": b"V", "open": b"O", "delete": b"D",
    "vm-open": b"Q", "vm-delete": b"X",
    "vm-pause": b"U", "vm-gui": b"G", "vm": b"M",
    "private-on": b"P", "private-off": b"p", "private-status": b"?",
}

GUEST_CONTROL = r"""#!/usr/bin/python3
import os
import sys

commands = {
    "9clear": {"": "clear"},
    "9save": {"": "save"},
    "9open": {"": "open"},
    "9delete": {"": "delete"},
    "9vmopen": {"": "vm-open"},
    "9vmdelete": {"": "vm-delete"},
    "9vmpause": {"": "vm-pause"},
    "9pause": {"": "vm-pause"},
    "vmpause": {"": "vm-pause"},
    "9vm-pause": {"": "vm-pause"},
    "9vm": {"": "vm", "gui": "vm-gui"},
    "9vm-gui": {"": "vm-gui"},
    "9private": {"on": "private-on", "off": "private-off",
                 "status": "private-status"},
}
# Pane-local commands act on the guest's own Terminal9 pane when run inside
# one (TERMINAL9_PANE_SOCKET is set there); on the serial console they reach
# the host pane through the virtio control bridge below.
pane_local = {"9clear", "9private"}
name = os.path.basename(sys.argv[0])
local = "/usr/bin/" + name
if name in pane_local and os.environ.get("TERMINAL9_PANE_SOCKET") \
        and os.path.exists(local):
    os.execv(local, [name] + sys.argv[1:])
args = commands.get(name)
action = sys.argv[1] if len(sys.argv) == 2 else ""
if args is None or action not in args or len(sys.argv) > 2:
    options = "|".join(arg for arg in args or {} if arg)
    sys.exit("Usage: " + name + (" " + options if options else ""))
fd = os.open("/dev/virtio-ports/org.terminal9.control", os.O_RDWR | os.O_NOCTTY)
try:
    os.write(fd, (args[action] + "\n").encode())
    response = bytearray()
    while not response.endswith(b"\n"):
        data = os.read(fd, 1)
        if not data:
            raise OSError("Terminal9 host-control channel closed")
        response.extend(data)
    print(response.decode(errors="replace").strip())
finally:
    os.close(fd)
"""

GUEST_HELP = r"""#!/bin/sh
cat <<'HELP'
Terminal9 VM commands — host side (control this VM from inside it)

  9save              Save this VM disk by name (name/overwrite dialog)
  9open              Open a different saved VM in the host pane
  9delete            Delete a saved VM disk after confirmation
  9vmopen            Open or resume a saved VM from a host pane
  9vmdelete          Permanently delete a saved VM disk
  9vmpause / 9pause  (also vmpause and 9vm-pause)
                     Name + snapshot this VM (RAM and device state) and
                     return the host pane to a regular shell; reopen with
                     9vmopen — paused VMs show (paused) in the open list
  9vm / 9vm-gui      This pane already runs a VM — no-op inside a guest
  9clear             Clear the screen (guest Terminal9 pane, or the host
                     pane from the serial console)
  9private on|off|status   Private output for the guest/host pane
  exit               Shut down the VM and return to a regular shell

Terminal9 inside the VM (GUI guests ship with Terminal9 installed)

  terminal9          Launch the guest's own Terminal9 — inside its panes
                     the usual commands work locally: 9history, 9paste,
                     9sandbox, 9netns, 9sandbox-net, 9ram, 9signed-*,
                     9gui, plus the shortcuts from the host 9help
  9apt / 9install    Sandbox package helpers (inside a guest sandbox)

  Consoles auto-login as terminal9 (passwordless sudo).
  Direct console login is also available as: root / toor
HELP
"""

# Provision from the seed CD. Reading a full archive through fw_cfg can
# take minutes, so reserve that fallback for upgrading a headless guest.
GUEST_T9_INSTALL = r"""#!/bin/sh
raw=/sys/firmware/qemu_fw_cfg/by_name/opt/terminal9.payload/raw
seed=/run/terminal9-seed
if [ ! -x /usr/bin/terminal9 ]; then
    mkdir -p "$seed"
    if mount -o ro /dev/disk/by-label/cidata "$seed" 2>/dev/null; then
        if [ -f "$seed/guest-payload.tar.gz" ]; then
            tar -xzf "$seed/guest-payload.tar.gz" -C / || exit 1
        fi
        umount "$seed"
    elif [ -f "$raw" ]; then
        tar -xzf "$raw" -C / || exit 1
    fi
    ldconfig 2>/dev/null || true
    if [ -f /usr/share/terminal9/guest-postinst ]; then
        sh /usr/share/terminal9/guest-postinst configure || true
    fi
fi
if [ ! -x /usr/bin/terminal9 ]; then
    install -d -m 0755 /etc/apt/keyrings
    curl -fsSL https://0hex01.github.io/0hex01-apt-repo/0hex01.gpg \
        -o /etc/apt/keyrings/0hex01.gpg && chmod 0644 /etc/apt/keyrings/0hex01.gpg
    printf 'deb [arch=amd64 signed-by=/etc/apt/keyrings/0hex01.gpg] https://0hex01.github.io/0hex01-apt-repo stable main\n' \
        > /etc/apt/sources.list.d/0hex01.list
    apt-get update
    apt-get install -y terminal9 || true
fi
"""

# Self-upgrade service: when the host launches this guest with a display
# (9vm-gui passes the opt/terminal9.gui fw_cfg flag) and no desktop
# manager is installed, provision XFCE + LightDM + Terminal9 once.
GUEST_DESKTOP_SETUP = r"""#!/bin/sh
flag=/sys/firmware/qemu_fw_cfg/by_name/opt/terminal9.gui/raw
[ -f "$flag" ] || exit 0
# Re-run whenever any part of the desktop stack is missing — the check
# is cheap and heals guests provisioned before a package was added.
# The Debian cloud kernel ships no DRM/GPU drivers at all, so a GUI
# guest also needs the standard kernel installed and booted.
need=0
for p in task-xfce-desktop lightdm xserver-xorg-video-all \
         xserver-xorg-input-libinput; do
    dpkg -s "$p" >/dev/null 2>&1 || need=1
done
uname -r | grep -q -- '-cloud-amd64$' && need=1
[ -x /usr/bin/terminal9 ] || need=1
[ "$need" = 1 ] || exit 0
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl ca-certificates task-xfce-desktop lightdm \
    xserver-xorg-video-all xserver-xorg-input-libinput linux-image-amd64 \
    libvte-2.91-0 libwebkit2gtk-4.1-0 libgnutls30t64 python3-gi \
    gir1.2-gtk-3.0 python3-cryptography python3-netfilterqueue nftables \
    iproute2 passt bubblewrap libcap2-bin
# Swap off the driverless cloud kernel; the running kernel keeps working
# until the reboot below. The debconf pre-answer is required — removing
# the running kernel otherwise defaults to abort.
for p in $(dpkg-query -W 'linux-image-*-cloud-amd64' 2>/dev/null | cut -f1); do
    for phase in prerm postrm; do echo "$p $p/$phase/removing-running-kernel boolean false" | debconf-set-selections; done
done
apt-get purge -y 'linux-image-*-cloud-amd64' || true
/usr/local/bin/terminal9-guest-install
systemctl set-default graphical.target
mkdir -p /etc/lightdm/lightdm.conf.d
printf '[Seat:*]\nautologin-user=terminal9\nautologin-user-timeout=0\n' \
    > /etc/lightdm/lightdm.conf.d/terminal9.conf
systemctl enable lightdm
if uname -r | grep -q -- '-cloud-amd64$'; then
    systemctl reboot
else
    systemctl start lightdm
fi
"""

GUEST_DESKTOP_UNIT = """[Unit]
Description=Terminal9 desktop self-setup for GUI launches
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
TimeoutStartSec=0
ExecStart=/usr/local/bin/terminal9-desktop-setup
"""


VENDOR_BIN = "/usr/libexec/terminal9/vendor/bin"


def require_tool(name):
    path = shutil.which(name) or os.path.join(VENDOR_BIN, name)
    if not os.path.isfile(path) or not os.access(path, os.X_OK):
        raise RuntimeError(f"required VM tool is missing: {name}")
    return path


def vm_data_dir():
    root = os.environ.get("XDG_DATA_HOME") or os.path.join(
        os.path.expanduser("~"), ".local", "share")
    path = os.path.abspath(os.path.join(root, "terminal9", "vm", "debian-13"))
    os.makedirs(path, mode=0o700, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def guest_payload_path():
    """Tarball of the installed Terminal9 payload, embedded into GUI guests
    over fw_cfg so they ship with Terminal9 preinstalled (version-matched
    to the host, no apt-repo round trip)."""
    here = os.path.dirname(os.path.realpath(__file__))
    for path in (
        os.path.join(here, "..", "..", "share", "terminal9",
                     "guest-payload.tar.gz"),                      # installed
        os.path.join(here, "..", "pkg", "usr", "share",
                     "terminal9", "guest-payload.tar.gz"),         # build tree
    ):
        path = os.path.realpath(path)
        if os.path.isfile(path):  # 9eval: per-candidate check
            return path
    return None


def fetch(url, destination):
    request = urllib.request.Request(url, headers={"User-Agent": "Terminal9/3.1 VM setup"})
    with urllib.request.urlopen(request, timeout=60) as response, open(destination, "wb") as output:
        shutil.copyfileobj(response, output, length=1024 * 1024)


def download_verified_image(target_dir):
    image = os.path.join(target_dir, IMAGE_NAME)
    if os.path.isfile(image) and os.path.getsize(image) > 100 * 1024 * 1024:
        return image

    with tempfile.TemporaryDirectory(prefix=".download-", dir=target_dir) as tmp:
        sums = os.path.join(tmp, "SHA512SUMS")
        partial = os.path.join(tmp, IMAGE_NAME)
        try:
            fetch(f"{IMAGE_ROOT}/SHA512SUMS", sums)
        except (OSError, ValueError) as exc:
            raise RuntimeError(f"could not fetch Debian checksum manifest: {exc}") from exc
        with open(sums, encoding="ascii") as handle:
            manifest = handle.read()
        match = re.search(
            rf"^([0-9a-fA-F]{{128}})\s+\*?{re.escape(IMAGE_NAME)}$",
            manifest, re.MULTILINE,
        )
        if not match:
            raise RuntimeError("Debian SHA512SUMS does not list the selected cloud image")
        expected = match.group(1).lower()
        print(f"Downloading Debian cloud image ({IMAGE_NAME}, about 330 MiB)...", flush=True)
        try:
            fetch(f"{IMAGE_ROOT}/{IMAGE_NAME}", partial)
        except (OSError, ValueError) as exc:
            raise RuntimeError(f"could not fetch the Debian cloud image: {exc}") from exc
        digest = hashlib.sha512()
        with open(partial, "rb") as image_file:
            for block in iter(lambda: image_file.read(1024 * 1024), b""):
                digest.update(block)
        if digest.hexdigest() != expected:
            raise RuntimeError("Debian cloud image SHA-512 verification failed")
        os.replace(partial, image)
    os.chmod(image, 0o600)
    return image


def ensure_cloud_image(target_dir):
    lock_path = os.path.join(target_dir, ".image-download.lock")
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        image = os.path.join(target_dir, IMAGE_NAME)
        if os.path.isfile(image) and os.path.getsize(image) > 100 * 1024 * 1024:
            print("Debian VM image is already cached.", flush=True)
            return image
        return download_verified_image(target_dir)
    finally:
        fcntl.flock(lock_fd, fcntl.LOCK_UN)
        os.close(lock_fd)


def cloud_config(gui=False):
    control = textwrap.indent(GUEST_CONTROL.strip(), "      ")
    help_text = textwrap.indent(GUEST_HELP.strip(), "      ")
    setup = textwrap.indent(GUEST_DESKTOP_SETUP.strip(), "      ")
    unit = textwrap.indent(GUEST_DESKTOP_UNIT.strip(), "      ")
    t9install = textwrap.indent(GUEST_T9_INSTALL.strip(), "      ")
    packages = ("""packages:
  - curl
  - ca-certificates
  - task-xfce-desktop
  - xserver-xorg-video-all
  - xserver-xorg-input-libinput
  - libvte-2.91-0
  - libwebkit2gtk-4.1-0
  - libgnutls30t64
  - python3-gi
  - gir1.2-gtk-3.0
  - python3-cryptography
  - python3-netfilterqueue
  - nftables
  - iproute2
  - passt
  - bubblewrap
  - libcap2-bin
""" if gui else "")
    lightdm = ("""  - path: /etc/lightdm/lightdm.conf.d/terminal9.conf
    permissions: '0644'
    content: |
      [Seat:*]
      autologin-user=terminal9
      autologin-user-timeout=0
""" if gui else "")
    # Install the kernel after XFCE has configured fonts. Otherwise the
    # Plymouth initramfs hook can run before fonts.conf exists.
    desktop_runcmd = ("""  - [bash, -lc, "DEBIAN_FRONTEND=noninteractive apt-get install -y linux-image-amd64"]
  - [systemctl, set-default, graphical.target]
  - [systemctl, enable, lightdm.service]
  - [bash, -lc, "for p in $(dpkg-query -W 'linux-image-*-cloud-amd64' 2>/dev/null | cut -f1); do echo \\\"$p $p/prerm/removing-running-kernel boolean false\\\" | debconf-set-selections; done; DEBIAN_FRONTEND=noninteractive apt-get purge -y 'linux-image-*-cloud-amd64' || true"]
  - [bash, -lc, "/usr/local/bin/terminal9-guest-install"]
""" if gui else "")
    ready = f"echo {READY_MARKER} >/dev/ttyS0"
    if gui:
        ready = ("if test -x /usr/bin/terminal9 && test -x /usr/sbin/lightdm "
                 "&& test -x /usr/bin/xfce4-session && ls /boot/initrd.img-*-amd64 "
                 "| grep -qv -- '-cloud-amd64$'; then " + ready +
                 "; else echo 'Terminal9 desktop provisioning incomplete' >/dev/ttyS0; fi")
    return f"""#cloud-config
disable_root: false
ssh_pwauth: false
chpasswd:
  list: |
    root:toor
  expire: false
hostname: terminal9-vm
package_update: true
apt:
  preserve_sources_list: true
{packages}
users:
  - default
  - name: terminal9
    groups: [adm, sudo]
    shell: /bin/bash
    lock_passwd: true
    sudo: ["ALL=(ALL) NOPASSWD:ALL"]
write_files:
  - path: /etc/systemd/system/serial-getty@ttyS0.service.d/terminal9.conf
    permissions: '0644'
    content: |
      [Service]
      ExecStart=
      ExecStart=-/sbin/agetty --autologin terminal9 --noclear %I 115200
  - path: /etc/systemd/system/getty@tty1.service.d/terminal9.conf
    permissions: '0644'
    content: |
      [Service]
      ExecStart=
      ExecStart=-/sbin/agetty --autologin terminal9 --noclear %I $TERM
{lightdm}
  - path: /etc/udev/rules.d/99-terminal9-vm-control.rules
    permissions: '0644'
    content: |
      SUBSYSTEM=="virtio-ports", GROUP="terminal9", MODE="0660"
  - path: /etc/apt/sources.list.d/debian.sources
    permissions: '0644'
    content: |
      Types: deb
      URIs: http://deb.debian.org/debian
      Suites: trixie trixie-updates
      Components: main contrib non-free non-free-firmware
      Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

      Types: deb
      URIs: http://security.debian.org/debian-security
      Suites: trixie-security
      Components: main contrib non-free non-free-firmware
      Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
  - path: /home/terminal9/.bash_logout
    owner: terminal9:terminal9
    defer: true
    permissions: '0600'
    content: |
      case "$(/usr/bin/tty 2>/dev/null)" in
        /dev/ttyS0|/dev/tty1) /usr/bin/sudo /usr/sbin/poweroff ;;
      esac
  - path: /home/terminal9/.bashrc
    owner: terminal9:terminal9
    defer: true
    append: true
    permissions: '0644'
    content: |
      if [[ $- == *i* ]]; then
        PS1='\\u@\\h:$PWD\\$ '
        if [ -z "$TERMINAL9_VM_WELCOME_SHOWN" ]; then
          export TERMINAL9_VM_WELCOME_SHOWN=1
          printf '\\nTerminal9 Debian VM\\nHome: %s\\n' "$HOME"
          printf 'Default folders: Documents Downloads Projects Workspace\\n'
          printf 'Run pwd and ls -la to inspect paths. Before installing packages, run: sudo apt update\\n\\n'
          ls -1 "$HOME"
        fi
      fi
  - path: /home/terminal9/README.txt
    owner: terminal9:terminal9
    defer: true
    permissions: '0644'
    content: |
      Terminal9 Debian VM

      Home directory: /home/terminal9
      Default folders: Documents, Downloads, Projects, Workspace
      The shell prompt displays the full current directory.

      Before installing packages, run:
        sudo apt update
        sudo apt install PACKAGE

      Inspect the current directory with pwd and ls -la. No host folders are mounted.
  - path: /usr/local/bin/terminal9-vm-control
    permissions: '0755'
    content: |
{control}
  - path: /usr/local/bin/9help
    permissions: '0755'
    content: |
{help_text}
  - path: /usr/local/bin/terminal9-desktop-setup
    permissions: '0755'
    content: |
{setup}
  - path: /usr/local/bin/terminal9-guest-install
    permissions: '0755'
    content: |
{t9install}
  - path: /etc/systemd/system/terminal9-desktop-setup.service
    permissions: '0644'
    content: |
{unit}
runcmd:
  - [systemctl, daemon-reload]
  - [systemctl, enable, serial-getty@ttyS0.service]
  - [systemctl, enable, getty@tty1.service]
  - [systemctl, enable, terminal9-desktop-setup.service]
  - [bash, -lc, "for c in 9clear 9save 9open 9delete 9vmopen 9vmdelete 9vmpause 9pause vmpause 9vm-pause 9vm 9vm-gui 9private; do ln -sf /usr/local/bin/terminal9-vm-control /usr/local/bin/$c; done"]
  - [bash, -lc, "udevadm control --reload-rules; udevadm trigger --subsystem-match=virtio-ports"]
  - [mkdir, -p, /home/terminal9/Documents, /home/terminal9/Downloads, /home/terminal9/Projects, /home/terminal9/Workspace]
  - [chown, -R, terminal9:terminal9, /home/terminal9]
{desktop_runcmd}  - [bash, -lc, "{ready}; sleep 1; /usr/sbin/poweroff"]
"""


def network_config():
    return """version: 2
renderer: networkd
ethernets:
  terminal9-uplink:
    match:
      name: "en*"
    dhcp4: true
    dhcp6: false
"""


def qemu_accel(mode=None):
    mode = mode or ("kvm" if os.access("/dev/kvm", os.R_OK | os.W_OK) else "tcg")
    if mode == "kvm":
        return ["-machine", "q35,accel=kvm", "-cpu", "host"]
    if mode == "tcg":
        return ["-machine", "q35,accel=tcg", "-cpu", "max"]
    raise RuntimeError("saved VM state has an unsupported QEMU accelerator")


def qemu_base_args(name, disk, seed=None, accel_mode=None, key_file=None,
                   incoming=None, gui=False, payload=None):
    args = [
        require_tool("qemu-system-x86_64"), *qemu_accel(accel_mode),
        "-m", MEMORY_MB, "-smp", CPUS, "-name", name,
    ]
    if key_file:
        args.extend(["-object", f"secret,id={SECRET_ID},file={key_file}"])
    drive = f"file={disk},if=virtio,format=qcow2,cache=none"
    if key_file:
        drive += f",encrypt.key-secret={SECRET_ID}"
    args.extend([
        "-drive", drive,
        "-nic", "user,model=virtio-net-pci,restrict=off",
        "-display", "gtk,grab-on-hover=on" if gui else "none",
        # USB tablet + virtio input devices give the GTK window absolute
        # pointer tracking (host mouse and trackpad alike) through two
        # independent paths; the default PS/2 mouse is relative and barely
        # usable there. virtio-vga gives the desktop proper resolution
        # modes via the guest's modesetting driver.
        *(["-vga", "none", "-device", "virtio-vga,xres=1280,yres=800",
           "-fw_cfg", "name=opt/terminal9.gui,string=1",
           "-device", "qemu-xhci", "-device", "usb-tablet",
           "-device", "virtio-tablet-pci",
           "-device", "virtio-keyboard-pci"] if gui else []),
        "-chardev", "stdio,id=serial0,signal=off",
        "-serial", "chardev:serial0", "-monitor", "none",
        # GUI guests reboot for real (the desktop self-upgrade swaps the
        # cloud kernel and needs a reboot); headless guests exit instead.
        *([] if gui else ["-no-reboot"]),
    ])
    if payload:
        args.extend(["-fw_cfg", f"name=opt/terminal9.payload,file={payload}"])
    if incoming:
        args.extend(["-incoming", incoming])
    if seed:
        args.extend(["-drive", f"file={seed},media=cdrom,readonly=on"])
    return args


def prepare_base(target_dir, gui=False):
    prepared = os.path.join(
        target_dir, GUI_PREPARED_NAME if gui else PREPARED_NAME)
    if os.path.isfile(prepared) and os.path.getsize(prepared) > 100 * 1024 * 1024:
        return prepared
    qemu_img = require_tool("qemu-img")
    iso_tool = require_tool("genisoimage")
    base = ensure_cloud_image(target_dir)
    with tempfile.TemporaryDirectory(prefix=".provision-", dir=target_dir) as tmp:
        overlay = os.path.join(tmp, "prepared.qcow2")
        seed = os.path.join(tmp, "seed.iso")
        user_data = os.path.join(tmp, "user-data")
        meta_data = os.path.join(tmp, "meta-data")
        net_data = os.path.join(tmp, "network-config")
        Path(user_data).write_text(cloud_config(gui), encoding="utf-8")
        Path(meta_data).write_text(
            f"instance-id: {GUI_INSTANCE_ID if gui else INSTANCE_ID}\n"
            "local-hostname: terminal9-vm\n",
            encoding="ascii",
        )
        Path(net_data).write_text(network_config(), encoding="ascii")
        payload = guest_payload_path() if gui else None
        subprocess.run([
            iso_tool, "-output", seed, "-volid", "cidata", "-joliet", "-rock",
            user_data, meta_data, net_data, *([payload] if payload else []),
        ], check=True, stdout=subprocess.DEVNULL)
        subprocess.run([
            qemu_img, "create", "-f", "qcow2", "-F", "qcow2", "-b", base,
            overlay, DISK_SIZE,
        ], check=True, stdout=subprocess.DEVNULL)
        command = qemu_base_args("terminal9-vm-provision", overlay, seed)
        process = subprocess.Popen(command, stdin=None, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True, bufsize=1)
        ready = False
        deadline = time.monotonic() + (1800 if gui else 600)
        try:
            if process.stdout is None:
                raise RuntimeError("qemu stdout pipe missing")
            selector = selectors.DefaultSelector()
            selector.register(process.stdout, selectors.EVENT_READ)
            while process.poll() is None and time.monotonic() < deadline:
                for key, _ in selector.select(timeout=1):
                    line = key.fileobj.readline()
                    if line:
                        sys.stdout.write(line)
                        sys.stdout.flush()
                        ready = ready or READY_MARKER in line
            selector.close()
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=10)
                raise RuntimeError("Debian VM provisioning timed out")
            if process.returncode != 0 or not ready:
                raise RuntimeError("Debian VM provisioning failed before the ready marker")
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
        subprocess.run([qemu_img, "check", overlay], check=True,
                       stdout=subprocess.DEVNULL)
        os.replace(overlay, prepared)
    os.chmod(prepared, 0o400)
    return prepared

