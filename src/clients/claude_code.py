"""Claude Code: a project's .mcp.json, or user scope through the `claude` CLI
(its user config, ~/.claude.json, holds much more than MCP servers, so AgentGuard
doesn't edit it directly)."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path
from typing import Any

from ..errors import AgentGuardError

KEY = "mcpServers"
ENTRY = "agentguard"
#: What `connect` tells the person to do so the client reads the new config.
RELOAD = "Restart Claude Code"


def user_config() -> Path:
    return Path.home() / ".claude.json"


def workspace_config(folder: Path) -> Path:
    return folder / ".mcp.json"


def cli() -> str | None:
    return shutil.which("claude")


def add_user(entry: dict[str, Any]) -> None:
    run("mcp", "add-json", "-s", "user", ENTRY, json.dumps(entry))


def remove_user(name: str) -> None:
    run("mcp", "remove", "-s", "user", name)


def same_entry(current: dict[str, Any], entry: dict[str, Any]) -> bool:
    """The registered entry starts the same AgentGuard with the same profile."""
    return current.get("command") == entry["command"] and list(current.get("args", [])) == list(
        entry["args"]
    )


def run(*args: str) -> None:
    """Runs the claude CLI; a failure becomes one line, not a traceback."""
    exe = cli()
    if exe is None:
        raise AgentGuardError("the claude CLI isn't on PATH")
    r = subprocess.run([exe, *args], capture_output=True, text=True)  # noqa: S603
    if r.returncode != 0:
        why = (r.stderr.strip() or r.stdout.strip() or f"exit {r.returncode}").splitlines()[-1]
        raise AgentGuardError(f"claude {' '.join(args[:2])} failed: {why}")
