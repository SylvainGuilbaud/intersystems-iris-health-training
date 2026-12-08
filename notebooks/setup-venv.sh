#!/usr/bin/env bash
# Creates .venv at the root of the repo with the driver the notebooks need (iris.connect).
# Python 3.9 to 3.13 required (the driver crashes on 3.14). Usage: notebooks/setup-venv.sh [python3.12]
set -euo pipefail
cd "$(dirname "$0")/.."
PY="${1:-$(command -v python3.12 || command -v python3.13 || command -v python3.11 || command -v python3.10 || true)}"
[ -n "$PY" ] || { echo "No Python 3.9-3.13 found: pass one as argument" >&2; exit 1; }
"$PY" -m venv .venv
.venv/bin/pip install --quiet --upgrade pip
.venv/bin/pip install --quiet -r notebooks/requirements.txt
echo "OK: .venv ($(.venv/bin/python -V)). In VS Code / Jupyter, choose the kernel '.venv'."
