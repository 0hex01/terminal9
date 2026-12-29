#!/usr/bin/python3 -I
"""Require a fresh sudo password check before entering a protected session."""
import os
import subprocess
import sys


SUDO = "/usr/bin/sudo"
ALLOWED_SESSIONS = {"9ram", "9vm", "9sandbox"}



def verify(session):
    if session not in ALLOWED_SESSIONS:
        raise ValueError("unknown Terminal9 session")
    if os.geteuid() == 0:
        raise RuntimeError("cannot verify a user password while Terminal9 runs as root")

    env = os.environ.copy()
    prompt = f"Terminal9: enter the password required by sudo to start a {session} session: "

    # Cached credentials (9passwordx / sudo timestamp) satisfy verification
    # without prompting.
    probe = subprocess.run(
        [SUDO, "-n", "--", "/usr/bin/id", "-u"],
        env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, timeout=15,
    )
    if probe.returncode == 0:
        return

    # The password is entered on this pane's terminal (/dev/tty), never a GUI
    # helper, so the sudo timestamp it writes feeds the shared 9passwordx cache.
    result = subprocess.run(
        [SUDO, "-p", prompt, "--", "/usr/bin/id", "-u"],
        env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE, text=True, timeout=180,
    )
    if result.returncode != 0:
        detail = result.stderr.strip() if result.stderr else "password prompt canceled or rejected"
        raise RuntimeError(f"password verification failed: {detail}")


def main():
    if len(sys.argv) != 2:
        print("Usage: session-auth.py 9ram|9vm|9sandbox", file=sys.stderr)
        return 2
    try:
        verify(sys.argv[1])
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as exc:
        print(f"Terminal9: {exc}", file=sys.stderr)
        return 1
    print("Terminal9: password verified; the sudo ticket is shared with this pane.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
