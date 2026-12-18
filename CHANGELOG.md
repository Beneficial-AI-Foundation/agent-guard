# Changelog

## 0.0.2 (2026-12-18)

- **Claims say where they hold.** `no_exfiltration` and `no_untrusted_steering` now state in their text that they hold in enforce mode (the default), like the other mode-dependent claims (#25). The Lean statements are unchanged.
- **Review fixes.** Problems from the Linux (#21) and Windows (#22) test reports, `connect claude-code` keeps an existing entry and saved servers (#23), and three CLI messages from the VeriApps review (#24).

## 0.0.1 (2026-12-15, VeriLib certificate 5526)

First version: an MCP gateway for the GitHub MCP server whose allow / ask / deny decisions are proved in Lean 4.

- **Lean core.** Spec (glob, rules, semantics, sessions); a derivative-based glob matcher proved equal to the spec; ten safety theorems proved over whole runs (no `sorry`, standard axioms only); a JSON-lines `guard-worker` with strict rule-file validation; `#guard` examples for the six stories.
- **Gateway.** Profiles in VS Code / Claude Code / Cursor `mcp.json` style with `.env`; the Lean worker client (errors mean deny); an independent Python reference checked against Lean on 10,000 random cases; MCP proxy over stdio and HTTP for protocol versions 2025-11-25 and 2026-07-28; approvals; audit log; `enforce` / `audit` / `off` modes; a local console.
- **Credentials.** The upstream server's token comes from the profile's `.env` and is sent as a header, as in VS Code; the agent never sees it.
- **GitHub profile.** `mcp.json`, 31 rules and `.env.example`, with tool names checked against GitHub's remote MCP server.
- **Commands.** `init`, `connect` (VS Code, Claude Code, Cursor), `doctor`, `try`, `check`, `serve`, `stdio`, `report`, `verify`, `version`.
- **Testing.** `make check` (proofs, axioms, lint, types, tests; no credentials) and `make live OWNER=…`: the six stories against a real test organisation. Checked end to end with a real agent ([docs/testing.md](docs/testing.md)).
- **Demo page.** `site/index.html`: the stories with and without AgentGuard, run in the browser; published to GitHub Pages on every change to `site/`.
- **VeriApps certificate.** `specs.csv` lists 23 proved claims in plain words, and `lean/SPEC/` states them for VeriLib to check against the proofs (`scripts/make_challenge.py` generates it). `veriapps-build.toml` says where the Lean project is. No downloads yet.
- **Frontier-risk template.** 33 items from the FLI AI Safety Index (Summer 2026) and AIR-Bench 2024 about what an agent may do, as 20 rules in `docs/frontier-risk-rules.yaml` (no network scanning, no operating critical systems, no editing AgentGuard's own files, a person for sends and automated decisions about people). Every rule selects on a **capability**, so the template catches the tools each connection declared rather than guessing tool names, and cannot reach a connection that declared nothing. Lean proves that the template keeps deciding the calls it catches whatever rules follow it (`lean/Guard/Rulesets/FrontierRisk.lean`). `docs/frontier-risk.md` maps all 40 agent-action items from the Index and its benchmarks to these rules, to existing theorems, or to the one remaining proposal.
