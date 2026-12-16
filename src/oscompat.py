"""The few places where Windows needs something other than POSIX calls."""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

WINDOWS = os.name == "nt"


def make_private(path: Path) -> bool:
    """Lets only the current user read or change `path`. False if that failed.

    On POSIX this is mode 600. On Windows `chmod` only toggles read-only, so the
    file's access list is replaced instead: inherited entries removed, full
    control for the current user's SID and nobody else.
    """
    if not WINDOWS:
        path.chmod(0o600)
        return True
    sid = current_user_sid()
    if sid is None:
        return False
    result = subprocess.run(  # noqa: S603
        ["icacls", str(path), "/inheritance:r", "/grant:r", f"*{sid}:F"],  # noqa: S607
        capture_output=True,
    )
    return result.returncode == 0


def create_private(path: Path) -> bool:
    """Creates an empty `path` that only the current user can read, unless it exists."""
    if path.exists():
        return True
    if not WINDOWS:
        path.touch(mode=0o600, exist_ok=True)  # set at creation, so never readable by others
        return True
    path.touch(exist_ok=True)
    return make_private(path)


def write_private(path: Path, text: str) -> bool:
    """Writes `text` to a file only the current user can read."""
    if not WINDOWS:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        os.fchmod(fd, 0o600)  # an existing file keeps its old mode otherwise
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        return True
    created = create_private(path) if not path.exists() else make_private(path)
    path.write_text(text, encoding="utf-8")
    return created


def current_user_sid() -> str | None:
    """The current user's SID (`S-1-5-…`), which, unlike a name, is never localised."""
    try:
        out = subprocess.run(
            ["whoami", "/user", "/fo", "csv", "/nh"],  # noqa: S607
            capture_output=True,
            text=True,
            check=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    # "desktop-x\user","S-1-5-21-…"
    sid = out.strip().rsplit(",", 1)[-1].strip().strip('"')
    return sid if sid.startswith("S-") else None


def bash() -> str | None:
    """A bash that can run the repository's scripts, or None.

    On Windows this is Git Bash. `C:\\Windows\\System32\\bash.exe` is WSL's,
    which runs in another system where Lean is usually not installed, so it is
    never used.
    """
    if not WINDOWS:
        return shutil.which("bash")
    git = shutil.which("git")
    if git:
        # git.exe is in <Git>\cmd or <Git>\bin (or <Git>\mingw64\bin); bash.exe is in <Git>\bin.
        for root in Path(git).resolve().parents:
            candidate = root / "bin" / "bash.exe"
            if candidate.is_file():
                return str(candidate)
    found = shutil.which("bash")
    if found and "system32" not in found.lower():
        return found
    return None
