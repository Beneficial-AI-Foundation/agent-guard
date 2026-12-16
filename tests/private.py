"""Checks that a file only its owner can read, on POSIX and on Windows."""

from __future__ import annotations

import getpass
import os
import subprocess
from pathlib import Path


def assert_private(path: Path) -> None:
    if os.name != "nt":
        assert oct(path.stat().st_mode & 0o777) == "0o600"
        return
    # icacls prints one "NAME:(RIGHTS)" entry per line, "(I)" for an inherited one.
    icacls = ["icacls", str(path)]
    out = subprocess.run(icacls, capture_output=True, text=True, check=True).stdout
    entries = [line.replace(str(path), "").strip() for line in out.splitlines() if ":(" in line]
    assert len(entries) == 1, entries
    assert "(I)" not in entries[0] and getpass.getuser().lower() in entries[0].lower(), entries
