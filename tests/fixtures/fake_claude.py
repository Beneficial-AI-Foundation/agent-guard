"""A stand-in for the `claude` CLI's `mcp add-json` / `mcp remove -s user`, which
keep user-scope servers in ~/.claude.json and refuse to add a name that exists,
as the real one does. FAKE_CLAUDE_FAIL=1 makes every command fail."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path


def main(argv: list[str]) -> int:
    if os.environ.get("FAKE_CLAUDE_FAIL"):
        print("Error: something went wrong", file=sys.stderr)
        return 1
    config = Path.home() / ".claude.json"
    data = json.loads(config.read_text()) if config.exists() else {}
    servers = data.setdefault("mcpServers", {})
    match argv:
        case ["mcp", "add-json", "-s", "user", name, entry]:
            if name in servers:
                print(f"MCP server {name} already exists in user config", file=sys.stderr)
                return 1
            servers[name] = json.loads(entry)
        case ["mcp", "remove", "-s", "user", name]:
            if name not in servers:
                print(f'No user-scoped MCP server found with name: "{name}"', file=sys.stderr)
                return 1
            del servers[name]
        case _:
            print(f"fake claude: unexpected {argv}", file=sys.stderr)
            return 2
    config.write_text(json.dumps(data, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
