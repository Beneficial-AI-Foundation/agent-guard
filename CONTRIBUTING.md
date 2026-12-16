# Contributing

## Four rules that keep AgentGuard clean

1. **Every verdict comes from `lean/`.** Nothing in `src/` decides allow, ask or deny. A missing answer or an error from Lean means deny.
2. **A change to the rule language starts in `lean/Guard/Spec/`.** `Impl/`, `Proofs/`, `src/monitor/reference.py`, the schema and `docs/rules.md` change in the same PR.
3. **GitHub appears only in `src/templates/github/`, `tests/live/` and `scripts/setup_test_repos.sh`.**
4. **A new connection is a new template folder**, not new gateway code.

## Before you open a PR

```bash
make check     # proofs + axiom check + ruff + mypy + pytest
```

If the change touches the gateway or the GitHub rules, also run the real-GitHub stories (`make live OWNER=…`, see [docs/testing.md](docs/testing.md)).

CI runs the same checks and blocks the merge if any fail. `lake build --wfail` treats Lean warnings as errors, and `check-axioms` rejects `sorry`, `native_decide` and any axiom other than `propext`, `Classical.choice` and `Quot.sound`.

## Layout notes

- `src/` **is** the `agentguard` package (setuptools `package-dir`). There is no `src/agentguard/` folder; code inside uses relative imports.
- Each new Python subpackage must be added to `[tool.setuptools] packages` in `pyproject.toml`. A test fails if one is missing.
- Static tools (mypy, Pylance/pyright) resolve `agentguard` through the `.typing/agentguard → ../src` symlink, because they can't follow setuptools' editable import hook. On Windows, Git checks symlinks out as plain files unless they are enabled: turn on Developer Mode, run `git config core.symlinks true`, then `git checkout -- .typing/agentguard`. A test fails until it is a link.
- Files that can hold secrets (`.env`, `audit.jsonl`, `disabled-servers.json`) go through `oscompat`: `chmod` does nothing on Windows, so there the file's access list is set instead.
- Lean module files are UpperCamelCase (`Guard/Spec/Rules.lean`), following Lean convention. Python stays lowercase.
- `specs.csv` lists the claims on AgentGuard's VeriApps certificate: one proved theorem per row, with what it says in plain words. `lean/SPEC/` states the same claims for VeriLib to check, and is generated. After changing `specs.csv`, a claimed theorem's statement, `Spec/Session.lean`, `Spec/Safety.lean` or the frontier-risk rules, run `python3 scripts/make_challenge.py`; a test fails if it is out of date. Leave out theorems that no rule file can reach yet (`kill_switch`, `stopped_sticky`).
- Lean 4 without Mathlib. Glob matching and argument lookup are written and proved by hand.
