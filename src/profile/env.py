"""`.env` files and `${VAR}` / `${env:VAR}` / `${input:id}` substitution, as in VS Code."""

from __future__ import annotations

import re
from collections.abc import Mapping
from pathlib import Path
from typing import Any

from ..errors import ProfileError

_LINE = re.compile(r"^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_.-]*)\s*=\s*(.*?)\s*$")
_VAR = re.compile(r"\$\{([^}]*)\}")


def parse_dotenv(text: str) -> dict[str, str]:
    """`KEY=value` lines; `#` comments; optional `export`; single or double quotes."""
    out: dict[str, str] = {}
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = _LINE.match(line)
        if not m:
            raise ProfileError(f".env line {n}: expected KEY=value")
        key, value = m.group(1), m.group(2)
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
            if raw.strip().split("=", 1)[1].strip().startswith('"'):
                value = value.replace("\\n", "\n").replace('\\"', '"')
        else:
            value = re.sub(r"\s+#.*$", "", value)
        out[key] = value
    return out


def load_dotenv(path: Path) -> dict[str, str]:
    if not path.exists():
        return {}
    return parse_dotenv(path.read_text(encoding="utf-8"))


def overlay(environ: Mapping[str, str], dotenv: Mapping[str, str]) -> dict[str, str]:
    """`dotenv` on top of `environ`, except that an empty value in `dotenv` does not
    hide a value from the environment. The profile template ships `GITHUB_PAT=`
    empty; a token exported in the shell should still be found."""
    out = dict(environ)
    for k, v in dotenv.items():
        if v or not out.get(k):
            out[k] = v
    return out


def substitute(
    value: str,
    env: Mapping[str, str],
    builtins: Mapping[str, str],
    missing: list[str] | None = None,
) -> str:
    """Replaces `${VAR}`, `${env:VAR}` and `${input:id}` from `env`, and VS Code
    variables like `${workspaceFolder}` from `builtins`. A missing or empty variable is an
    error — unless `missing` is given, in which case the problem is recorded there, the
    reference is left as it was, and the caller decides when it matters."""

    def unset(ref: str, message: str) -> str:
        if missing is None:
            raise ProfileError(message)
        if message not in missing:
            missing.append(message)
        return "${" + ref + "}"

    def repl(m: re.Match[str]) -> str:
        ref = m.group(1)
        if ref in builtins:
            return builtins[ref]
        kind, _, name = ref.partition(":")
        if not name:
            kind, name = "env", ref
        if kind == "env":
            if env.get(name):
                return env[name]
            return unset(ref, f"${{{ref}}}: {name} is not set (add it to the profile's .env)")
        if kind == "input":
            for candidate in (name, name.upper(), name.upper().replace("-", "_")):
                if candidate in env:
                    return env[candidate]
            return unset(
                ref, f"${{{ref}}}: AgentGuard can't prompt for inputs; add {name.upper()}=… to .env"
            )
        raise ProfileError(f"${{{ref}}}: unsupported variable")

    return _VAR.sub(repl, value)


def substitute_all(
    obj: Any,
    env: Mapping[str, str],
    builtins: Mapping[str, str],
    missing: list[str] | None = None,
) -> Any:
    """`substitute` applied to every string inside lists and dicts."""
    if isinstance(obj, str):
        return substitute(obj, env, builtins, missing)
    if isinstance(obj, list):
        return [substitute_all(x, env, builtins, missing) for x in obj]
    if isinstance(obj, dict):
        return {k: substitute_all(v, env, builtins, missing) for k, v in obj.items()}
    return obj
