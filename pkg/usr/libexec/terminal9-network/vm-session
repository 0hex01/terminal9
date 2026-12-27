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

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from vm_provision import (
    cloud_config,
    download_verified_image,
    ensure_cloud_image,
    fetch,
    guest_payload_path,
    network_config,
    prepare_base,
    qemu_accel,
    qemu_base_args,
    require_tool,
    vm_data_dir,
    CONTROL_CODES,
    CONTROL_PORT,
    CPUS,
    DISK_NAME,
    DISK_SIZE,
    GUEST_CONTROL,
    GUEST_DESKTOP_SETUP,
    GUEST_DESKTOP_UNIT,
    GUEST_HELP,
    GUEST_T9_INSTALL,
    GUI_INSTANCE_ID,
    GUI_PREPARED_NAME,
    IMAGE_NAME,
    IMAGE_ROOT,
    INSTANCE_ID,
    LEGACY_DISK_NAME,
    MEMORY_MB,
    PAUSE_REQUEST,
    PAUSE_TAG,
    PREPARED_NAME,
    READY_MARKER,
    SECRET_ID,
    STATE_FILE,
    SUSPENDED_MARKER,
    VENDOR_BIN)


_PRELAUNCH_PHASES = frozenset(("prelaunch", "inmigrate"))
_MIGRATE_FAILED = frozenset(("failed", "cancelled"))

def _check_encrypted_disk(disk, key_file):
    info = json.loads(subprocess.check_output([
        require_tool("qemu-img"), "info", "--output=json", "-f", "qcow2", disk,
    ]))
    details = info.get("format-specific", {}).get("data", {})
    if not info.get("encrypted") or details.get("encrypt", {}).get("format") != "luks":
        raise RuntimeError("Terminal9 requires a LUKS-encrypted QCOW2 disk.")
    subprocess.run([
        require_tool("qemu-img"), "check", "--object",
        f"secret,id={SECRET_ID},file={key_file}", "--image-opts",
        f"driver=qcow2,file.filename={disk},encrypt.key-secret={SECRET_ID}",
    ], check=True, stdout=subprocess.DEVNULL)


def _encrypt_legacy_disk(legacy, encrypted, workspace, key_file):
    if os.path.exists(os.path.join(workspace, SUSPENDED_MARKER)):
        raise RuntimeError(
            "this legacy VM has an older suspended-state marker; resume it before encrypting")
    vm_message("Terminal9: encrypting this legacy VM disk; the original remains as an "
               "unencrypted backup.")
    with tempfile.TemporaryDirectory(prefix=".terminal9-encrypt-", dir=workspace) as temp:
        migrated = os.path.join(temp, DISK_NAME)
        subprocess.run([
            require_tool("qemu-img"), "convert", "-p", "--object",
            f"secret,id={SECRET_ID},file={key_file}", "-f", "qcow2", "-O", "qcow2",
            "-o", f"encrypt.format=luks,encrypt.key-secret={SECRET_ID}",
            legacy, migrated,
        ], check=True)
        _check_encrypted_disk(migrated, key_file)
        os.chmod(migrated, 0o600)
        os.replace(migrated, encrypted)
    vm_message("Terminal9: encrypted VM is ready. Remove the plaintext backup only "
               "after confirming this copy works.")


def create_overlay(prepared, workspace, key_file):
    os.makedirs(workspace, mode=0o700, exist_ok=True)
    os.chmod(workspace, 0o700)
    disk = os.path.join(workspace, DISK_NAME)
    legacy = os.path.join(workspace, LEGACY_DISK_NAME)
    if os.path.isfile(disk):
        return disk
    if os.path.isfile(legacy):
        _encrypt_legacy_disk(legacy, disk, workspace, key_file)
        return disk
    with tempfile.TemporaryDirectory(prefix=".terminal9-disk-", dir=workspace) as temp:
        created = os.path.join(temp, DISK_NAME)
        subprocess.run([
            require_tool("qemu-img"), "create", "--object",
            f"secret,id={SECRET_ID},file={key_file}", "-f", "qcow2",
            "-o", f"encrypt.format=luks,encrypt.key-secret={SECRET_ID}",
            "-F", "qcow2", "-b", prepared, created, DISK_SIZE,
        ], check=True)
        _check_encrypted_disk(created, key_file)
        os.chmod(created, 0o600)
        os.replace(created, disk)
    return disk


def control_bridge(control_socket, pane_socket, stop):
    deadline = time.monotonic() + 20
    while not stop.is_set() and not os.path.exists(control_socket):  # 9eval: poll while socket appears
        if time.monotonic() >= deadline:
            return
        time.sleep(0.05)
    if stop.is_set():
        return
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as guest:
            guest.settimeout(1)
            guest.connect(control_socket)
            pending = bytearray()
            while not stop.is_set():
                try:
                    data = guest.recv(256)
                except socket.timeout:
                    continue
                if not data:
                    return
                pending.extend(data)
                while b"\n" in pending:
                    raw, _, tail = pending.partition(b"\n")
                    pending = bytearray(tail)
                    code = CONTROL_CODES.get(raw.decode("ascii", errors="ignore").strip())
                    if not code:
                        reply = "Unknown Terminal9 VM control command"
                    else:
                        try:
                            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as pane:
                                pane.settimeout(300)
                                pane.connect(pane_socket)
                                pane.sendall(code)
                                reply = pane.recv(256).decode(errors="replace")
                        except OSError as exc:
                            reply = f"Terminal9 host control failed: {exc}"
                    guest.sendall(reply.replace("\n", " ").encode() + b"\n")
    except OSError:
        return


def qmp_response(reader):
    while line := reader.readline():
        response = json.loads(line)  # 9eval: per-response decode
        if "error" in response:
            raise RuntimeError(f"QEMU monitor error: {response['error']}")
        if "return" in response:
            return response["return"]
    raise RuntimeError("QEMU monitor closed before replying")


def qmp_call(qmp_socket, command, arguments=None):
    deadline = time.monotonic() + 5
    while True:
        monitor = None
        try:
            monitor = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            monitor.settimeout(3)
            monitor.connect(qmp_socket)
            break
        except OSError:
            if monitor is not None:
                monitor.close()
            if time.monotonic() >= deadline:
                raise
            time.sleep(0.1)

    with monitor, monitor.makefile("r", encoding="utf-8") as reader:
        greeting = json.loads(reader.readline())
        if "QMP" not in greeting:
            raise RuntimeError("QEMU monitor returned an invalid greeting")
        monitor.sendall(b'{"execute":"qmp_capabilities"}\r\n')
        qmp_response(reader)
        request = {"execute": command}
        if arguments is not None:
            request["arguments"] = arguments
        monitor.sendall(json.dumps(request).encode("utf-8") + b"\r\n")
        return qmp_response(reader)


def qmp_hmp(qmp_socket, command_line, ignore_missing=False):
    result = qmp_call(qmp_socket, "human-monitor-command",
                      {"command-line": command_line})
    if isinstance(result, str) and result.lower().startswith("error"):
        if ignore_missing and ("not found" in result.lower() or
                               "does not exist" in result.lower()):
            return result
        raise RuntimeError(f"QEMU monitor command failed: {result}")
    return result


def request_guest_powerdown(qmp_socket):
    qmp_call(qmp_socket, "system_powerdown")


def write_state_marker(workspace, name, content):
    path = os.path.join(workspace, name)
    fd, temporary = tempfile.mkstemp(prefix=".terminal9-state-", dir=workspace)
    try:
        with os.fdopen(fd, "w", encoding="ascii") as marker:
            marker.write(content)
            marker.flush()
            os.fsync(marker.fileno())
        os.replace(temporary, path)
        directory_fd = os.open(workspace, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def _disk_key(workspace):
    for name in (DISK_NAME, LEGACY_DISK_NAME):
        try:
            st = os.stat(os.path.join(workspace, name))  # 9eval: per-name stat
            return (st.st_dev, st.st_ino)
        except OSError:
            continue
    return None


def find_pause_request(workspace, disk_key):
    """The pane writes the pause-request file inside the VM workspace, and a
    9save (or 9vmpause's own name dialog) may have renamed that directory
    while the VM is running. Match the workspace by its disk's inode so a
    rename cannot hide the request."""
    direct = os.path.join(workspace, PAUSE_REQUEST)
    if os.path.isfile(direct):
        return direct
    if disk_key is None:
        return None
    root = os.path.dirname(workspace)
    try:
        names = os.listdir(root)
    except OSError:
        return None
    for name in names:
        request = os.path.join(root, name, PAUSE_REQUEST)
        if os.path.isfile(request) and _disk_key(os.path.join(root, name)) == disk_key:  # 9eval: per-dir request check
            return request
    return None


def read_suspended_state(workspace):
    marker = os.path.join(workspace, SUSPENDED_MARKER)
    if not os.path.isfile(marker):
        return None
    try:
        state = json.loads(Path(marker).read_text(encoding="ascii"))
        if (state.get("version") != 2 or state.get("tag") != PAUSE_TAG or
                state.get("accel") not in ("kvm", "tcg") or
                not os.path.isfile(os.path.join(workspace, STATE_FILE))):
            raise RuntimeError("saved VM state marker is invalid")
        return state
    except (OSError, ValueError, AttributeError) as exc:
        raise RuntimeError(f"could not read saved VM state marker: {exc}") from exc


def state_crypto_uri(action, workspace, key_file):
    helper = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                          "vm-state-crypt.py")
    if not os.path.isfile(helper):
        helper = "/usr/libexec/terminal9-network/vm-state-crypt"
    command = [
        "/usr/bin/python3", "-I", helper, action, "--key-file", key_file,
        "--path", os.path.join(workspace, STATE_FILE),
    ]
    return "exec:" + shlex.join(command)


def resume_suspended_vm(process, qmp_socket, workspace, state):
    marker = os.path.join(workspace, SUSPENDED_MARKER)
    try:
        deadline = time.monotonic() + 600
        while True:
            if process.poll() is not None:
                raise RuntimeError("QEMU exited before loading the saved VM state")
            status = qmp_call(qmp_socket, "query-status")
            if status.get("status") not in _PRELAUNCH_PHASES:
                break
            if time.monotonic() >= deadline:
                raise RuntimeError("timed out loading the saved VM state")
            time.sleep(0.1)
        if not status.get("running"):
            qmp_call(qmp_socket, "cont")
        os.unlink(marker)
        os.unlink(os.path.join(workspace, STATE_FILE))
        vm_message("Terminal9: resumed the paused VM state.")
    except (OSError, RuntimeError, ValueError) as exc:
        try:
            qmp_call(qmp_socket, "quit")
        except (OSError, RuntimeError, ValueError):
            process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
        raise RuntimeError(f"could not resume paused VM state: {exc}") from exc


def wait_for_migration(qmp_socket, process, timeout=600):
    deadline = time.monotonic() + timeout
    while True:
        if process.poll() is not None:
            raise RuntimeError("QEMU exited while saving VM state")
        status = qmp_call(qmp_socket, "query-migrate")
        phase = status.get("status")
        if phase == "completed":
            return
        if phase in _MIGRATE_FAILED:
            raise RuntimeError(status.get("error-desc") or
                               f"QEMU migration {phase}")
        if time.monotonic() >= deadline:
            raise RuntimeError("timed out saving VM state")
        time.sleep(0.25)


def pause_vm(process, qmp_socket, workspace, accel_mode, key_file):
    request = os.path.join(workspace, PAUSE_REQUEST)
    try:
        os.unlink(request)
        qmp_call(qmp_socket, "stop")
        marker_data = json.dumps({
            "version": 2, "tag": PAUSE_TAG, "accel": accel_mode,
        }) + "\n"
        write_state_marker(workspace, SUSPENDED_MARKER, marker_data)
        qmp_call(qmp_socket, "migrate", {
            "uri": state_crypto_uri("encrypt", workspace, key_file),
        })
        wait_for_migration(qmp_socket, process)
    except (OSError, RuntimeError, ValueError) as exc:
        try:
            qmp_call(qmp_socket, "migrate_cancel")
        except (OSError, RuntimeError, ValueError):
            pass
        try:
            qmp_call(qmp_socket, "cont")
        except (OSError, RuntimeError, ValueError):
            pass
        for name in (SUSPENDED_MARKER, STATE_FILE):
            try:
                os.unlink(os.path.join(workspace, name))
            except OSError:
                pass
        vm_message(f"Terminal9 VM: pause failed; VM remains active: {exc}")
        return False

    try:
        qmp_call(qmp_socket, "quit")
    except (OSError, RuntimeError, ValueError):
        pass
    try:
        process.wait(timeout=15)
    except subprocess.TimeoutExpired:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
    vm_message("Terminal9: VM state saved; use 9vmopen to resume.")
    return True


def vm_message(message):
    try:
        print(message, file=sys.stderr, flush=True)
    except OSError:
        pass


def _helper_path(source_name, installed_name):
    local = os.path.join(os.path.dirname(os.path.abspath(__file__)), source_name)
    if os.path.isfile(local):
        return local
    installed = os.path.join("/usr/libexec/terminal9-network", installed_name)
    if os.path.isfile(installed):
        return installed
    raise RuntimeError(f"Terminal9 helper is missing: {installed_name}")


def _root_owned_key_helper():
    candidates = (
        "/usr/libexec/terminal9-network/vm-key-helper",
        os.path.join(os.path.dirname(os.path.abspath(__file__)),
                     "vm-key-helper.py"),
    )
    for candidate in candidates:
        try:
            info = os.stat(candidate, follow_symlinks=False)  # 9eval: per-candidate stat
        except OSError:
            continue
        if (stat.S_ISREG(info.st_mode) and info.st_uid == 0 and
                not (info.st_mode & 0o022)):
            return candidate
    raise RuntimeError("a root-owned VM key helper is missing; reinstall Terminal9")


def unlock_vm_key():
    helper = _root_owned_key_helper()
    askpass = _helper_path("askpass.py", "askpass")
    env = os.environ.copy()
    env["SUDO_ASKPASS"] = askpass
    env["TERMINAL9_ASKPASS_TITLE"] = "Unlock Terminal9 VM"
    env["TERMINAL9_ASKPASS_NOTICE"] = (
        "sudo releases the VM's root-owned encryption key; Terminal9 does not store your password.")
    prompt = "Enter the password required by sudo to unlock the VM disk:"
    try:
        # Kodachi permits passwordless true. Probe the exact command whose
        # authorization matters and discard all output from this check.
        probe = subprocess.run(
            ["/usr/bin/sudo", "-n", "-k", "--", helper, "export-key"],
            env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, timeout=15,
        )
        if probe.returncode == 0:
            raise RuntimeError("sudo does not require a password here; Terminal9 cannot verify one")
        result = subprocess.run(
            ["/usr/bin/sudo", "-A", "-k", "-p", prompt, "--", helper, "export-key"],
            env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, timeout=180,
        )
    finally:
        cleared = subprocess.run(
            ["/usr/bin/sudo", "-k"], stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15,
        )
        if cleared.returncode != 0:
            raise RuntimeError("could not clear the sudo timestamp after VM unlock")
    if result.returncode != 0:
        detail = result.stderr.decode(errors="replace").strip()
        raise RuntimeError(detail or "sudo could not unlock the VM disk")
    key = result.stdout
    if len(key) != 64 or any(c not in b"0123456789abcdef" for c in key):
        raise RuntimeError("sudo returned an invalid VM disk key")
    fd, key_file = tempfile.mkstemp(prefix="terminal9-vm-key-", dir="/dev/shm")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "wb") as output:
            output.write(key)
            output.flush()
            os.fsync(output.fileno())
    except BaseException:
        try:
            os.unlink(key_file)
        except OSError:
            pass
        raise
    return key_file


def clear_vm_key(key_file):
    try:
        os.unlink(key_file)
    except OSError:
        pass


def stop_qemu_cleanly(process, qmp_socket):
    if process.poll() is not None:
        return process.returncode
    try:
        request_guest_powerdown(qmp_socket)
    except (OSError, RuntimeError, ValueError) as exc:
        vm_message(f"Terminal9 VM: graceful shutdown request failed: {exc}")
    try:
        return process.wait(timeout=45)
    except subprocess.TimeoutExpired:
        vm_message("Terminal9 VM: guest did not power off; stopping QEMU.")
        process.terminate()
        try:
            return process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            return process.wait()


def arrange_kodachi_windows(qemu_pid):
    # Match the launching Terminal9 instance and its guest by PID. Titles
    # change during boot and several unrelated VM windows may be visible.
    import gi
    gi.require_version("Gdk", "3.0")
    gi.require_version("Wnck", "3.0")
    from gi.repository import Gdk, GLib, Wnck

    owner = int(os.environ["TERM9_OWNER"])
    display = Gdk.Display.get_default()
    screen = Wnck.Screen.get_default()
    if not display or not screen:
        return
    fields = (Wnck.WindowMoveResizeMask.X | Wnck.WindowMoveResizeMask.Y |
              Wnck.WindowMoveResizeMask.WIDTH | Wnck.WindowMoveResizeMask.HEIGHT)
    deadline = time.monotonic() + 5
    ready_at = None
    while time.monotonic() < deadline:
        GLib.MainContext.default().iteration(False)
        screen.force_update()
        windows = {w.get_pid(): w for w in screen.get_windows()
                   if w.get_window_type() == Wnck.WindowType.NORMAL}
        host = windows.get(owner)
        guest = windows.get(qemu_pid)
        if host and guest:
            x, y, width, height = host.get_geometry()
            area = display.get_monitor_at_point(x + width // 2, y + height // 2).get_workarea()
            if host.is_fullscreen():
                host.set_fullscreen(False)
            if host.is_maximized():
                host.unmaximize()
            if host.is_minimized():
                host.unminimize(Gdk.CURRENT_TIME)
            # Let the window manager publish frame extents and process
            # unmaximize before requesting the final outer rectangles.
            if ready_at is None:
                ready_at = time.monotonic() + 0.35
            if time.monotonic() < ready_at:
                time.sleep(0.05)
                continue
            gap = 12
            left = (area.width - gap) * 2 // 5
            host.set_geometry(Wnck.WindowGravity.CURRENT, fields,
                              area.x, area.y, left, area.height)
            guest.set_geometry(Wnck.WindowGravity.CURRENT, fields, area.x + left + gap,
                               area.y, area.width - left - gap, area.height)
            display.flush()
            return
        time.sleep(0.1)


def show_original_shell(pane_socket):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as pane:
        pane.settimeout(10)
        pane.connect(pane_socket)
        pane.sendall(b"H")
        reply = os.fsdecode(pane.recv(4096))
    return reply if reply.startswith("/") and reply.endswith(".vm") else None


def start_host_shell():
    # Reuse the VM pane's UI endpoint for save/pause, but request the normal
    # shell network policy from the broker before running interactive code.
    launcher = _helper_path("launch.py", "launch")
    resources = Path(os.environ.get("TERMINAL9_RESOURCE_ROOT") or "/usr/share/terminal9")
    env = os.environ.copy()
    env.pop("TERMINAL9_VM_DIR", None)
    env["TERMINAL9_KODACHI_HOST"] = "1"
    print("Kodachi is running in QEMU. Host shell: 9save, 9vmpause, or exit to shut down.",
          flush=True)
    return subprocess.Popen([
        "/usr/bin/python3", "-I", launcher, "/bin/bash", "--rcfile",
        str(resources / "terminal9.bashrc"), "-i",
    ], env=env, pass_fds=(3,))


def close_host_shell(shell):
    if shell is None or shell.poll() is not None:
        return
    shell.send_signal(signal.SIGHUP)
    try:
        shell.wait(timeout=3)
    except subprocess.TimeoutExpired:
        shell.kill()
        shell.wait()


def run_vm_with_key(key_file, gui=False):
    for tool in ("qemu-img", "qemu-system-x86_64"):
        require_tool(tool)
    workspace = os.environ.get("TERMINAL9_VM_DIR")
    if not workspace:
        raise RuntimeError("VM workspace is missing; start this session with 9vm")
    workspace = os.path.realpath(workspace)
    vm_root = os.path.realpath(os.path.join(
        os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share"),
        "terminal9", "vms",
    ))
    if os.path.commonpath((workspace, vm_root)) != vm_root:
        raise RuntimeError("refusing a VM workspace outside Terminal9's VM data directory")
    profile = Path(workspace, "sandbox.conf")
    kodachi = profile.is_file() and "guest=kodachi" in profile.read_text().splitlines()
    if kodachi:
        config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
        runner = config / "terminal9/plugins/9vm-kodachi.py"
        if not runner.is_file():
            raise RuntimeError("Install the 9vm-kodachi plugin before opening this VM")
        plugin = runpy.run_path(str(runner))
        if "prepare_workspace" not in plugin:
            raise RuntimeError("Update the 9vm-kodachi plugin to use VM commands")
        iso = plugin["prepare_workspace"](Path(workspace), key_file, GUEST_CONTROL, gui)
        if not iso:
            return 1
        disk = os.path.join(workspace, DISK_NAME)
        _check_encrypted_disk(disk, key_file)
    else:
        prepared = prepare_base(vm_data_dir(), gui=gui)
        disk = create_overlay(prepared, workspace, key_file)
    disk_key = _disk_key(workspace)
    suspended_state = read_suspended_state(workspace)
    suspended = suspended_state is not None
    accel_mode = (suspended_state["accel"] if suspended else
                  ("kvm" if os.access("/dev/kvm", os.R_OK | os.W_OK) else "tcg"))
    stale = find_pause_request(workspace, disk_key)
    if stale:
        os.unlink(stale)
    runtime = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
    bridge_dir = tempfile.mkdtemp(prefix="t9vm-", dir=runtime)
    os.chmod(bridge_dir, 0o700)
    control_socket = os.path.join(bridge_dir, "control.sock")
    qmp_socket = os.path.join(bridge_dir, "qmp.sock")
    pane_socket = os.environ.get("TERMINAL9_PANE_SOCKET")
    if not pane_socket:
        raise RuntimeError("VM pane is missing its host-control endpoint")
    stop = threading.Event()
    bridge = threading.Thread(
        target=control_bridge, args=(control_socket, pane_socket, stop), daemon=True)
    incoming = (state_crypto_uri("decrypt", workspace, key_file)
                if suspended else None)
    # QEMU reopens the drive during migration. Its working directory follows
    # the workspace when 9save or 9vmpause renames it while the VM runs.
    if kodachi:
        try:
            command = plugin["workspace_command"](iso, Path(bridge_dir), gui, accel_mode,
                                                   os.path.basename(disk), key_file, incoming)
        except BaseException:
            shutil.rmtree(bridge_dir, ignore_errors=True)
            raise
    else:
        command = qemu_base_args("terminal9-vm", os.path.basename(disk), accel_mode=accel_mode,
                                 key_file=key_file, incoming=incoming, gui=gui,
                                 payload=(guest_payload_path() if gui else None))
    command.extend([
        "-qmp", f"unix:{qmp_socket},server=on,wait=off",
        "-device", "virtio-serial-pci",
        "-chardev", f"socket,id=t9control,path={control_socket},server=on,wait=off",
        "-device", "virtserialport,chardev=t9control,name=org.terminal9.control",
    ])
    print(("Terminal9: starting Kodachi" if kodachi else "Terminal9: starting a Debian VM") +
          (" with a graphical display window" if gui else " (headless)") +
          "; type exit to shut it down.", flush=True)
    if gui and not kodachi:
        print("Terminal9: display console login — root / toor "
              "(the serial console in this pane needs no login)", flush=True)
    shutdown_requested = threading.Event()
    def request_shutdown(_signum, _frame):
        shutdown_requested.set()

    previous_handlers = {}
    for signum in (signal.SIGHUP, signal.SIGTERM):
        previous_handlers[signum] = signal.signal(signum, request_shutdown)
    process = None
    shell = None
    host_marker = None
    if kodachi and gui:
        # Keep the serial hardware for migration compatibility. The PTY
        # belongs entirely to Bash while the guest uses the GTK display.
        command[command.index("-serial") + 1] = "null"
        command[command.index("-display") + 1] = "gtk,zoom-to-fit=on"
        # No login on the unused serial port. Its getty has a shutdown hook.
        boot = command.index("-append") + 1
        command[boot] = command[boot].replace(" systemd.wants=serial-getty@ttyS0.service", "")
        previous_handlers[signal.SIGINT] = signal.signal(signal.SIGINT, lambda *_: None)
    bridge.start()
    try:
        if kodachi and gui:
            process = subprocess.Popen(command, cwd=workspace, start_new_session=True,
                                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
        elif kodachi:
            process = plugin["start_console"](command, workspace, suspended)
        else:
            process = subprocess.Popen(command, cwd=workspace, start_new_session=True)
        if suspended:
            resume_suspended_vm(process, qmp_socket, workspace, suspended_state)
            # A restored serial session may already be idle at its prompt.
            if not (kodachi and gui) and sys.stdout.isatty():
                print("\033]666;vte.ext.terminal9.vmready=1\033\\", end="", flush=True)
        if kodachi and gui:
            if os.environ.get("TERM9_OWNER") and os.environ.get("DISPLAY"):
                try:
                    arrange_kodachi_windows(process.pid)
                except (ImportError, ValueError, RuntimeError, AttributeError) as exc:
                    vm_message(f"Terminal9: could not arrange VM windows: {exc}")
            host_marker = show_original_shell(pane_socket)
            if not host_marker:
                shell = start_host_shell()
        pause_pending_since = None
        while process.poll() is None:
            if host_marker and not os.path.exists(host_marker):  # 9eval: supervise loop checks pane state
                return stop_qemu_cleanly(process, qmp_socket)
            if shell is not None and shell.poll() is not None:
                return stop_qemu_cleanly(process, qmp_socket)
            if shutdown_requested.wait(0.25) or not os.path.exists(pane_socket):  # 9eval: supervise loop checks pane state
                return stop_qemu_cleanly(process, qmp_socket)
            request = find_pause_request(workspace, disk_key)
            if request:
                if pause_pending_since is None:
                    pause_pending_since = time.monotonic()
                elif time.monotonic() - pause_pending_since >= 0.5:
                    if pause_vm(process, qmp_socket, os.path.dirname(request),
                                accel_mode, key_file):
                        return process.returncode
                    if sys.stdout.isatty():
                        print("\033]666;vte.ext.terminal9.pausefailed!\033\\", end="", flush=True)
                    pause_pending_since = None
            else:
                pause_pending_since = None
        return process.returncode
    finally:
        close_host_shell(shell)
        if process is not None and process.poll() is None:
            stop_qemu_cleanly(process, qmp_socket)
        stop.set()
        bridge.join(timeout=2)
        shutil.rmtree(bridge_dir, ignore_errors=True)
        for signum, handler in previous_handlers.items():
            signal.signal(signum, handler)


def run_vm(gui=False):
    key_file = unlock_vm_key()
    try:
        return run_vm_with_key(key_file, gui=gui)
    finally:
        clear_vm_key(key_file)


def main():
    try:
        if sys.argv[1:] == ["--prefetch-image"]:
            ensure_cloud_image(vm_data_dir())
            print("Debian VM cloud image is ready.", flush=True)
            return
        if sys.argv[1:] == ["--gui"]:
            raise SystemExit(run_vm(gui=True))
        if len(sys.argv) != 1:
            raise RuntimeError("usage: vm-session.py [--prefetch-image|--gui]")
        raise SystemExit(run_vm())
    except (OSError, subprocess.SubprocessError, RuntimeError) as exc:
        print(f"Terminal9 VM: {exc}", file=sys.stderr, flush=True)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
