#!/usr/bin/env python3
"""Write the VeriApps Challenge (lean/SPEC/) from specs.csv and the Lean sources.

    python3 scripts/make_challenge.py           # regenerate
    python3 scripts/make_challenge.py --check   # fail if a generated file is out of date

The Challenge is what VeriLib certifies: each theorem named in specs.csv, with its statement
taken from the Lean source, its description as the docstring, and `sorry` for a proof. Lean's
comparator then checks that `Guard` proves exactly these statements from the standard axioms.

The safety statements, the session model and the frontier-risk rules are copied to
SPEC/Challenge/Definitions/, so the certificate shows them; only their imports change. What
they build on (rules, patterns, first match wins) is imported from Guard.Spec.Semantics: the
comparator cannot match a copy of it, because Lean puts the module's name into helper
definitions it generates there. Nothing under lean/SPEC/ is written by hand, and no Lake
library builds it.
"""

from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LEAN = ROOT / "lean"
SPEC = LEAN / "SPEC"
HEADER = ["Folder", "Topic", "Description", "Lean name"]

SAFETY = "Guard.Spec.Safety"
FRONTIER = "Guard.Rulesets.FrontierRisk"
#: Modules copied whole, and the library modules the copies may import.
COPIED = ["Guard.Spec.Session", SAFETY]
IMPORTED = ["Guard.Spec.Semantics", "Guard.Impl.Glob"]
#: Namespace of a claim -> (the module that proves it, the module with its definitions).
PROVED_IN = {
    "Guard": ("Guard.Proofs.Safety", SAFETY),
    "Guard.FrontierRisk": (FRONTIER, FRONTIER),
}


def source(module: str) -> str:
    return (LEAN / (module.replace(".", "/") + ".lean")).read_text(encoding="utf-8")


def copied(module: str) -> str:
    """The Challenge's name for a library module: its copy, if there is one."""
    return module if module in IMPORTED else f"Challenge.Definitions.{module}"


def definitions() -> dict[str, str]:
    """Challenge module -> text, for every copied definition file."""
    out = {}
    for module in COPIED:
        text = source(module)
        for imported in re.findall(r"^import (\S+)$", text, re.M):
            if imported not in COPIED + IMPORTED:
                raise SystemExit(f"{module} imports {imported}: add it to COPIED or IMPORTED")
        out[copied(module)] = re.sub(
            r"^import (\S+)$", lambda m: f"import {copied(m[1])}", text, flags=re.M
        )
    # The template's rules only: the rest of that file is theorems about them.
    section = r"^/-! ## The rules -/\n.*?(?=^/-! ## General facts)"
    rules = re.search(section, source(FRONTIER), re.M | re.S)
    if not rules:
        raise SystemExit(f"{FRONTIER}: the section `The rules` has moved")
    out[copied(FRONTIER)] = (
        f"import {copied('Guard.Spec.Session')}\n\nnamespace Guard.FrontierRisk\n\nopen Guard\n\n"
        f"{rules[0]}end Guard.FrontierRisk\n"
    )
    return out


def statement(name: str) -> str:
    """`theorem <name> … : <type>`, as written where it is proved."""
    namespace, _, short = name.rpartition(".")
    if namespace not in PROVED_IN:
        raise SystemExit(f"specs.csv: {name}: unknown namespace")
    module = PROVED_IN[namespace][0]
    found = re.findall(rf"^(theorem {re.escape(short)}\b.*?) :=\s", source(module), re.M | re.S)
    if len(found) != 1:
        raise SystemExit(f"specs.csv: {name}: {len(found)} theorems of that name in {module}")
    return str(found[0])


def claims() -> dict[str, str]:
    """Challenge module -> text, one file per topic of specs.csv."""
    out: dict[str, str] = {}
    category = topic = ""
    topics: dict[tuple[str, str], list[tuple[str, str]]] = {}
    with (ROOT / "specs.csv").open(encoding="utf-8", newline="") as f:
        rows = list(csv.reader(f))
    if rows[0] != HEADER:
        raise SystemExit(f"specs.csv: the header is not {HEADER}")
    for folder, subtopic, description, name in rows[1:]:
        if folder:
            category = folder
        elif subtopic:
            topic = subtopic
        else:
            topics.setdefault((category, topic), []).append((name, description))
    for (folder, subtopic), specs in topics.items():
        (namespace,) = {name.rpartition(".")[0] for name, _ in specs}
        body = "".join(f"/-- {text} -/\n{statement(name)} := sorry\n\n" for name, text in specs)
        module = f"Challenge.{folder}.{subtopic.replace(' ', '_')}"
        opened = "open Guard\n\n" if namespace != "Guard" else ""
        out[module] = (
            f"import {copied(PROVED_IN[namespace][1])}\n\n"
            f"namespace {namespace}\n\n{opened}{body}end {namespace}\n"
        )
    return out


def files() -> dict[Path, str]:
    stated = claims()
    modules = {
        "Challenge": "".join(f"import {m}\n" for m in stated),
        **stated,
        **definitions(),
    }
    return {SPEC / (m.replace(".", "/") + ".lean"): text for m, text in modules.items()}


def stale() -> list[Path]:
    """Generated files that are missing, out of date or no longer wanted."""
    want = files()
    old = [p for p, text in want.items() if not p.is_file() or p.read_text("utf-8") != text]
    return old + [p for p in SPEC.rglob("*") if p.is_file() and p not in want]


def main() -> int:
    if sys.argv[1:] == ["--check"]:
        for path in stale():
            print(f"{path.relative_to(ROOT)} is out of date: run scripts/make_challenge.py")
        return 1 if stale() else 0
    want = files()
    for path in stale():
        if path in want:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(want[path], encoding="utf-8")
        else:
            path.unlink()
    print(f"{sum(text.count(' := sorry') for text in want.values())} claims in lean/SPEC/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
