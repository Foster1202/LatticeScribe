#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="${PROJECT_ROOT}/.venv"

if ! command -v ffmpeg >/dev/null 2>&1; then
  cat >&2 <<'EOF'
FFmpeg was not found on PATH.

Install it with your system package manager, then rerun this script:
  Debian/Ubuntu: sudo apt-get update && sudo apt-get install ffmpeg
  Fedora:        sudo dnf install ffmpeg
  Arch:          sudo pacman -S ffmpeg
EOF
  exit 1
fi

python3 -m venv "${VENV_DIR}"
"${VENV_DIR}/bin/python" -m pip install --upgrade pip wheel
"${VENV_DIR}/bin/python" -m pip install -r "${PROJECT_ROOT}/requirements.txt"

cat <<'EOF'

Linux/CUDA dependencies installed.

Activate the virtual environment:
  source .venv/bin/activate

Run the API server:
  uvicorn app.main:app --reload

FFmpeg is installed and available on PATH.
EOF
