"""The Windows branches run here with `subprocess` and the file system faked;
CI runs on Ubuntu, so these are the only checks they get there."""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path
from typing import Any

import pytest

from agentguard import cli, oscompat

from ..private import assert_private

SID = "S-1-5-21-1004336348-1177238915-682003330-1001"


def test_write_private_tightens_an_existing_file(tmp_path: Path) -> None:
    f = tmp_path / "disabled-servers.json"
    f.write_text("old")
    f.chmod(0o644)
    assert oscompat.write_private(f, "new")
    assert f.read_text() == "new"
    assert_private(f)


def test_create_private_leaves_an_existing_file_alone(tmp_path: Path) -> None:
    f = tmp_path / "audit.jsonl"
    f.write_text("kept\n")
    assert oscompat.create_private(f)
    assert f.read_text() == "kept\n"


class FakeWindows:
    """Records the commands run, and answers `whoami` like Windows does."""

    def __init__(self, whoami: str = f'"desktop-1\\ann","{SID}"\r\n', icacls: int = 0) -> None:
        self.calls: list[list[str]] = []
        self.whoami = whoami
        self.icacls = icacls

    def run(self, cmd: list[str], **kw: Any) -> subprocess.CompletedProcess[str]:
        self.calls.append(cmd)
        if cmd[0] == "whoami":
            return subprocess.CompletedProcess(cmd, 0, stdout=self.whoami)
        return subprocess.CompletedProcess(cmd, self.icacls)


@pytest.fixture
def windows(monkeypatch: pytest.MonkeyPatch) -> FakeWindows:
    fake = FakeWindows()
    monkeypatch.setattr(oscompat, "WINDOWS", True)
    monkeypatch.setattr(subprocess, "run", fake.run)
    return fake


def test_windows_replaces_the_access_list(windows: FakeWindows, tmp_path: Path) -> None:
    f = tmp_path / ".env"
    f.write_text("GITHUB_PAT=")
    assert oscompat.make_private(f)
    assert windows.calls[-1] == ["icacls", str(f), "/inheritance:r", "/grant:r", f"*{SID}:F"]


def test_windows_reports_failure(windows: FakeWindows, tmp_path: Path) -> None:
    windows.icacls = 5
    assert not oscompat.make_private(tmp_path)
    windows.whoami = "Access is denied."
    assert not oscompat.make_private(tmp_path)
    assert windows.calls[-1][0] == "whoami"  # no icacls without a SID


def test_windows_writes_then_protects(windows: FakeWindows, tmp_path: Path) -> None:
    f = tmp_path / "disabled-servers.json"
    assert oscompat.write_private(f, "{}")
    assert f.read_text() == "{}"
    assert windows.calls[-1][:2] == ["icacls", str(f)]


def test_git_bash_not_wsl(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    git = tmp_path / "Git" / "cmd" / "git.exe"
    bash = tmp_path / "Git" / "bin" / "bash.exe"
    for p in (git, bash):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.touch()
    wsl = r"C:\Windows\System32\bash.exe"
    found = {"git": str(git), "bash": wsl}
    monkeypatch.setattr(oscompat, "WINDOWS", True)
    monkeypatch.setattr(shutil, "which", found.get)
    assert oscompat.bash() == str(bash)
    del found["git"]
    assert oscompat.bash() is None  # only WSL's bash: not used


def test_verify_runs_the_script_through_bash(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    calls: list[list[str]] = []

    def call(cmd: list[str]) -> int:
        calls.append(cmd)
        return 0

    monkeypatch.setattr(shutil, "which", lambda name: f"/usr/bin/{name}")
    monkeypatch.setattr(oscompat, "bash", lambda: r"C:\Git\bin\bash.exe")
    monkeypatch.setattr(subprocess, "call", call)
    assert cli.main(["verify"]) == 0
    assert calls[0][0] == r"C:\Git\bin\bash.exe" and calls[0][1].endswith("check_proofs.sh")

    monkeypatch.setattr(oscompat, "WINDOWS", True)
    monkeypatch.setattr(oscompat, "bash", lambda: None)
    assert cli.main(["verify"]) == 2
    assert "Git Bash" in capsys.readouterr().err
