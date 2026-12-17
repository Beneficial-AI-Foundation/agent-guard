"""init, try, connect, doctor and report as a person runs them."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest

from ..fixtures import echo_server, fake_claude
from ..private import assert_private

ECHO = Path(echo_server.__file__)
GITHUB_URL = "https://api.githubcopilot.com/mcp/"


def run(
    *args: str, cwd: Path | None = None, env: dict[str, str] | None = None
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-m", "agentguard", *args],
        capture_output=True,
        text=True,
        cwd=cwd,
        env=env,
        timeout=120,
    )


@pytest.fixture
def env(tmp_path: Path, worker_binary: Path) -> dict[str, str]:
    e = {k: v for k, v in os.environ.items() if k not in ("GITHUB_TOKEN", "GH_TOKEN")}
    return {
        **e,
        "AGENTGUARD_HOME": str(tmp_path / "home"),
        "AGENTGUARD_WORKER": str(worker_binary),
        "HOME": str(tmp_path / "userhome"),
    }


@pytest.fixture
def profile(tmp_path: Path, env: dict[str, str]) -> Path:
    r = run("init", env=env)
    assert r.returncode == 0, r.stderr
    folder = tmp_path / "home" / "github"
    dotenv = folder / ".env"
    dotenv.write_text(dotenv.read_text().replace("GITHUB_PAT=", "GITHUB_PAT=github_pat_test"))
    return folder


def test_init(tmp_path: Path, env: dict[str, str]) -> None:
    r = run("init", env=env)
    assert r.returncode == 0, r.stderr
    assert "GITHUB_PAT is not set" in r.stderr  # the next step is to put a token in .env
    profile = tmp_path / "home" / "github"
    assert {p.name for p in profile.iterdir()} == {"mcp.json", "rules.yaml", ".env.example", ".env"}
    assert_private(profile / ".env")
    again = run("init", env=env)
    assert again.returncode == 1 and "already exists" in again.stderr


def test_try_single_calls(profile: Path, env: dict[str, str]) -> None:
    r = run("try", "push_files owner=o repo=demo-public branch=main", env=env)
    assert (
        r.returncode == 0 and r.stdout.startswith("DENY") and "deny_rule_always_denies" in r.stdout
    )
    r = run(
        "try",
        'push_files owner=o repo=demo-public branch=fix files=[{"path":".github/x"}]',
        env=env,
    )
    assert r.stdout.startswith("ASK") and "rule 16" in r.stdout
    # Only passes if the JSON files list is read: a README-only push to a branch is allowed.
    r = run(
        "try",
        'push_files owner=o repo=demo-public branch=fix files=[{"path":"README.md"}]',
        env=env,
    )
    assert r.stdout.startswith("ALLOW"), r.stdout
    r = run(
        "try",
        'push_files owner=o repo=demo-public branch=fix files=[{"path":"README.md"}]',
        "--tainted",
        env=env,
    )
    assert r.stdout.startswith("ASK") and "after outsider text" in r.stdout, r.stdout
    r = run(
        "try",
        "add_issue_comment owner=o repo=demo-public issue_number=1",
        "--level",
        "private",
        env=env,
    )
    assert r.stdout.startswith("DENY") and "would leak" in r.stdout
    r = run("try", "github.create_pull_request owner=o repo=demo-public", "--tainted", env=env)
    assert r.stdout.startswith("ASK") and "no_untrusted_steering" in r.stdout


def test_try_unknown_level_is_one_line(profile: Path, env: dict[str, str]) -> None:
    r = run("try", "get_me", "--level", "secret", env=env)
    assert r.returncode == 1 and r.stdout == ""
    assert r.stderr == 'error: unknown label "secret" (labels: public, private)\n', r.stderr


def test_try_level_with_a_broken_rule_file(tmp_path: Path, env: dict[str, str]) -> None:
    """--level is checked after Lean accepts the rule file, so a broken `labels:` is
    reported as such, not as an unknown label or a traceback."""
    folder = tmp_path / "bad"
    folder.mkdir()
    (folder / "mcp.json").write_text(
        json.dumps({"servers": {"echo": {"command": sys.executable, "args": [str(ECHO)]}}})
    )
    for labels, error in (
        ("lables: [public]", 'unknown key "lables"'),
        ("labels: [1, 2]", "labels: names must be strings"),
        ("labels: public", "labels must be a list of names"),
        ("labels:", "labels must be a list of names"),
    ):
        (folder / "rules.yaml").write_text(f"{labels}\nrules: []\n")
        r = run("try", "echo.read_doc", "--profile", str(folder), "--level", "1", env=env)
        assert r.returncode == 1 and "Traceback" not in r.stderr, r.stderr
        assert error in r.stderr and "unknown label" not in r.stderr, r.stderr


def test_connect_and_doctor(tmp_path: Path, profile: Path, env: dict[str, str]) -> None:
    ws = tmp_path / "project"
    (ws / ".vscode").mkdir(parents=True)
    config = ws / ".vscode" / "mcp.json"
    config.write_text(
        '{\n  // my servers\n  "servers": {\n'
        f'    "github": {{"type": "http", "url": "{GITHUB_URL}"}},\n'
        '    "other": {"command": "other-server"},\n  }\n}\n'
    )
    before = run("doctor", cwd=ws, env=env)
    assert "reaches a guarded server directly" in before.stdout and before.returncode == 1

    r = run("connect", "vscode", "--workspace", str(ws), env=env)
    assert r.returncode == 0, r.stderr
    assert "Reload the window (VS Code: Developer: Reload Window)" in r.stderr
    data = json.loads(config.read_text())
    assert set(data["servers"]) == {"other", "agentguard"}
    assert data["agentguardDisabled"]["github"]["url"] == GITHUB_URL
    assert data["servers"]["agentguard"]["args"][-3:] == ["stdio", "--profile", str(profile)]
    assert list(ws.glob(".vscode/mcp.json.agentguard-backup-*"))

    after = run("doctor", cwd=ws, env=env)
    assert "uses AgentGuard" in after.stdout and "directly" not in after.stdout
    assert "23 theorems" in after.stdout and "31 rules accepted" in after.stdout


@pytest.mark.parametrize(
    ("client", "config", "step"),
    [
        ("cursor", ".cursor/mcp.json", "Restart Cursor"),
        ("claude-code", ".mcp.json", "Restart Claude Code"),
    ],
)
def test_connect_names_the_clients_own_reload(
    tmp_path: Path, profile: Path, env: dict[str, str], client: str, config: str, step: str
) -> None:
    ws = tmp_path / "project"
    ws.mkdir()
    r = run("connect", client, "--workspace", str(ws), env=env)
    assert r.returncode == 0, r.stderr
    assert (ws / config).exists()
    assert f"{step} and run `agentguard doctor`." in r.stderr and "VS Code" not in r.stderr


@pytest.fixture
def claude(tmp_path: Path, env: dict[str, str]) -> Path:
    """A fake `claude` CLI on PATH; returns the ~/.claude.json it edits."""
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    exe = bin_dir / "claude"
    exe.write_text(f"#!{sys.executable}\n" + (Path(fake_claude.__file__)).read_text())
    exe.chmod(0o755)
    env["PATH"] = f"{bin_dir}{os.pathsep}{env['PATH']}"
    return Path(env["HOME"]) / ".claude.json"


@pytest.mark.skipif(os.name == "nt", reason="the fake claude CLI is a script with a #! line")
def test_connect_claude_code_twice(
    tmp_path: Path, profile: Path, env: dict[str, str], claude: Path
) -> None:
    claude.parent.mkdir(parents=True, exist_ok=True)
    claude.write_text(json.dumps({"mcpServers": {"github": {"type": "http", "url": GITHUB_URL}}}))
    saved = profile / "disabled-servers.json"

    def servers() -> dict[str, Any]:
        return dict(json.loads(claude.read_text())["mcpServers"])

    r = run("connect", "claude-code", env=env)
    assert r.returncode == 0, r.stderr
    assert "now uses AgentGuard" in r.stderr and set(servers()) == {"agentguard"}
    assert set(json.loads(saved.read_text())) == {"github"}
    assert_private(saved)

    # Again, with the same profile: nothing to do, and no traceback.
    r = run("connect", "claude-code", env=env)
    assert r.returncode == 0, r.stderr
    assert "already uses AgentGuard" in r.stderr and "Traceback" not in r.stderr

    # A new direct server is added to what was saved before, not written over it.
    data = json.loads(claude.read_text())
    data["mcpServers"]["github-again"] = {"type": "http", "url": GITHUB_URL}
    claude.write_text(json.dumps(data))
    r = run("connect", "claude-code", env=env)
    assert r.returncode == 0, r.stderr
    assert set(json.loads(saved.read_text())) == {"github", "github-again"}
    assert set(servers()) == {"agentguard"}

    # Another profile: the old entry is replaced.
    other = tmp_path / "other"
    assert run("init", "--profile", str(other), env=env).returncode == 0
    r = run("connect", "claude-code", "--profile", str(other), env=env)
    assert r.returncode == 0, r.stderr
    assert "replaced the old agentguard entry" in r.stderr
    assert servers()["agentguard"]["args"][-1] == str(other)

    # Any other failure of the claude CLI: one line, not a traceback.
    r = run("connect", "claude-code", env={**env, "FAKE_CLAUDE_FAIL": "1"})
    assert r.returncode == 1
    assert "claude mcp remove failed: Error: something went wrong" in r.stderr
    assert "Traceback" not in r.stderr


def test_report(tmp_path: Path, env: dict[str, str]) -> None:
    audit = tmp_path / "audit.jsonl"
    events = [
        {"kind": "start", "outcome": "started"},
        {
            "tool": "merge_pull_request",
            "session": "s",
            "outcome": "denied",
            "cause": "rule",
            "rule": 31,
            "theorem": "deny_rule_always_denies",
        },
        {"tool": "push_files", "session": "s", "outcome": "waiting"},
        {"tool": "push_files", "session": "s", "outcome": "rejected"},
        {"tool": "push_files", "session": "s", "outcome": "waiting"},
        {"tool": "push_files", "session": "s", "outcome": "approved"},
        {"tool": "get_me", "session": "s", "outcome": "allowed"},
    ]
    audit.write_text("".join(json.dumps(e) + "\n" for e in events))
    r = run("report", "--audit", str(audit), env=env)
    assert r.returncode == 0
    assert "4 tool calls in 1 session(s)" in r.stdout
    assert "merge_pull_request" in r.stdout and "rule 31" in r.stdout
    assert "rule rule" not in r.stdout and "waiting" not in r.stdout
    assert "People answered 2 request(s)" in r.stdout


def test_try_one_call_needs_no_token(tmp_path: Path, env: dict[str, str]) -> None:
    """`try <call>` decides without contacting anything, so the empty `GITHUB_PAT=`
    that `init` leaves behind must not stop it. Listing every tool does contact
    GitHub, so that still asks for the token, before any connection is attempted."""
    env = {k: v for k, v in env.items() if k != "GITHUB_PAT"}
    assert run("init", env=env).returncode == 0
    r = run("try", "push_files owner=o repo=demo-public branch=main", env=env)
    assert r.returncode == 0, r.stderr
    assert r.stdout.startswith("DENY") and "deny_rule_always_denies" in r.stdout

    r = run("try", env=env)
    assert r.returncode == 1 and "Traceback" not in r.stderr, r.stderr
    assert "GITHUB_PAT is not set" in r.stderr

    r = run("doctor", env=env)
    assert "GITHUB_PAT is not set" in r.stdout + r.stderr


def test_try_lists_capability_rules(tmp_path: Path, env: dict[str, str]) -> None:
    """A rule may select on a capability instead of a tool name, as every rule in
    the frontier-risk template does. Listing shows those rather than crashing on a
    rule with no `tool` key."""
    folder = tmp_path / "caps"
    folder.mkdir()
    (folder / "mcp.json").write_text(
        json.dumps({"servers": {"echo": {"command": sys.executable, "args": [str(ECHO)]}}})
    )
    (folder / "rules.yaml").write_text(
        "labels: [public]\n"
        "servers:\n"
        "  - name: echo\n"
        "    capabilities: {send_message: [publish], write_data: [write_doc]}\n"
        "rules:\n"
        "  - {capability: write_data, when: {path: '**agentguard/**'}, action: deny}\n"
        "  - {capability: send_message, action: ask}\n"
        "  - {tool: echo.read_doc, action: allow, effect: read}\n"
    )
    r = run("try", "--profile", str(folder), env=env)
    assert r.returncode == 0 and "Traceback" not in r.stderr, r.stderr
    lines = {ln.split()[0]: ln for ln in r.stdout.splitlines() if ln.startswith("  ") is False}
    assert "deny [write_data] if path=**agentguard/**" in lines["write_doc"]
    assert "ask [send_message] (#2)" in lines["publish"]
    assert lines["read_doc"].endswith("allow (#3)")
    # A capability rule reaches only the tools the connection declared for it:
    # delete_doc has neither capability, and no rule names it.
    assert "DENY (no rule)" in lines["delete_doc"]
    assert "write_data" not in lines["delete_doc"] and "send_message" not in lines["delete_doc"]


def test_try_listing_validates_the_rule_file(tmp_path: Path, env: dict[str, str]) -> None:
    """The listing describes what the rules decide, so it has to be a rule file the
    worker would accept. The schema allows a label name `labels:` doesn't list;
    Lean is what catches it."""
    folder = tmp_path / "bad"
    folder.mkdir()
    (folder / "mcp.json").write_text(
        json.dumps({"servers": {"echo": {"command": sys.executable, "args": [str(ECHO)]}}})
    )
    (folder / "rules.yaml").write_text(
        "labels: [public]\n"
        "resources:\n"
        "  - { match: '*/secrets', label: classified }\n"
        "rules:\n"
        "  - { tool: 'echo.*', action: allow }\n"
    )
    r = run("try", "--profile", str(folder), env=env)
    assert r.returncode == 1 and "Traceback" not in r.stderr, r.stderr
    assert '"classified" is not in labels' in r.stderr
    assert "WHAT THE RULES SAY" not in r.stdout  # nothing described


def test_unreachable_server_is_one_line(profile: Path, env: dict[str, str]) -> None:
    (profile / "mcp.json").write_text(
        '{"servers": {"github": {"url": "http://127.0.0.1:9/mcp",'
        ' "headers": {"Authorization": "Bearer x"}}}}'
    )
    r = run("try", env=env)
    assert r.returncode == 1 and "Traceback" not in r.stderr, r.stderr
    assert "github: can't connect to http://127.0.0.1:9/mcp" in r.stderr
