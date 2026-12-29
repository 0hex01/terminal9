#!/usr/bin/python3
"""Synthetic sudo for the disposable desktop test mount namespace ONLY."""
import os
from pathlib import Path
import subprocess
import sys

mapping = Path("/proc/self/uid_map").read_text().split()
assert os.getuid() == 0 and len(mapping)==3 and int(mapping[1])>0
args = sys.argv[1:]
if args[0] == "-n":
    sys.exit(1)  # no cached ticket in the test
sep = args.index("--")
assert args[0] == "-p"
cmd = args[sep+1:]
assert cmd[0] == "/usr/libexec/terminal9-network/approve"
# Like real sudo, the prompt and password use the controlling terminal.
with open("/dev/tty", "r+b", buffering=0) as tty:
    tty.write(args[1].encode())
    reply = tty.readline()
if reply != b"fixture-only\n":
    sys.exit(1)
os.execv(cmd[0], cmd)
