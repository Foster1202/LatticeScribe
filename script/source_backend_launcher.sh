#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOURCES_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SOURCE_ROOT_FILE="$RESOURCES_DIR/dev-source-root.txt"

if [[ ! -f "$SOURCE_ROOT_FILE" ]]; then
  echo '{"event":"error","summary":"The development source root is missing."}' >&2
  exit 1
fi

SOURCE_ROOT="$(/usr/bin/sed -n '1p' "$SOURCE_ROOT_FILE")"
PYTHON_BIN="${LATTICESCRIBE_PYTHON:-$SOURCE_ROOT/.venv/bin/python}"

if [[ ! -x "$PYTHON_BIN" ]]; then
  echo '{"event":"error","summary":"The development Python environment is unavailable."}' >&2
  exit 1
fi

cd "$SOURCE_ROOT"
exec "$PYTHON_BIN" -m desktop.backend_entry "$@"
