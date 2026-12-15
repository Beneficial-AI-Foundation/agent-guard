#!/usr/bin/env bash
# Build the Lean core with warnings as errors, then check axioms.
# Fails on any `sorry`, `native_decide`, or non-standard axiom in Guard.*.
set -euo pipefail
cd "$(dirname "$0")/../lean"

lake build --wfail
lake build GuardTest --wfail
lake build check-axioms --wfail
lake exe check-axioms
# The built checker also runs on its own, from anywhere: not only through `lake exe`,
# which sets LEAN_PATH, and not only inside the project, where elan picks its Lean.
checker="$PWD/.lake/build/bin/check-axioms"
(cd "$(mktemp -d)" && env -u LEAN_PATH "$checker" > /dev/null)
lake exe guard-worker --info
