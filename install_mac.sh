#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="${PROJECT_ROOT}/.venv"

if ! command -v ffmpeg >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    echo "FFmpeg was not found on PATH. Installing with Homebrew..."
    brew install ffmpeg
  else
    cat >&2 <<'EOF'
FFmpeg was not found on PATH, and Homebrew is not installed.

Install Homebrew from:
  https://brew.sh

Then install FFmpeg:
  brew install ffmpeg
EOF
    exit 1
  fi
fi

python3 -m venv "${VENV_DIR}"
"${VENV_DIR}/bin/python" -m pip install --upgrade pip wheel
"${VENV_DIR}/bin/python" -m pip install -r "${PROJECT_ROOT}/requirements.txt"

cat <<'EOF'

macOS dependencies installed.

Activate the virtual environment:
  source .venv/bin/activate

Run the API server:
  uvicorn app.main:app --reload

FFmpeg is installed and available on PATH.
EOF
