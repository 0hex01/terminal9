#!/usr/bin/python3
"""Verify Terminal9 session authentication without invoking real sudo."""
import importlib.util
from pathlib import Path
from unittest.mock import Mock, patch


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "terminal9_session_auth", ROOT / "network" / "session-auth.py")
auth = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(auth)

with patch.object(auth.os, "geteuid", return_value=1000), \
     patch.object(auth.subprocess, "run", return_value=Mock(returncode=0)) as run:
    auth.verify("9sandbox")
    run.assert_called_once()
    assert run.call_args.args[0] == [
        auth.SUDO, "-n", "--", "/usr/bin/id", "-u"]

calls = [
    Mock(returncode=1),
    Mock(returncode=0, stderr=""),
]
with patch.object(auth.os, "geteuid", return_value=1000), \
     patch.object(auth.subprocess, "run", side_effect=calls) as run:
    auth.verify("9vm")
assert run.call_count == 2
probe, verify = [call.args[0] for call in run.call_args_list]
assert probe == [auth.SUDO, "-n", "--", "/usr/bin/id", "-u"]
assert verify[:2] == [auth.SUDO, "-p"]
assert verify[-3:] == ["--", "/usr/bin/id", "-u"]
assert "Terminal9:" in verify[2]
assert "-A" not in verify
assert "SUDO_ASKPASS" not in run.call_args_list[1].kwargs.get("env", {})

with patch.object(auth.os, "geteuid", return_value=1000), \
     patch.object(auth.subprocess, "run",
                  side_effect=[Mock(returncode=1), Mock(returncode=1, stderr="bad password")]) as run:
    try:
        auth.verify("9ram")
        raise AssertionError("rejected password must fail")
    except RuntimeError as exc:
        assert "password verification failed" in str(exc)
    assert run.call_count == 2

print("PASS: protected session checks honor cached tickets and prompt on the terminal")
