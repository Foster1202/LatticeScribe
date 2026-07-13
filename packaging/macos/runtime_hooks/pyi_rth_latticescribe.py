"""Small frozen-runtime defaults applied before desktop.backend_entry runs."""

import os


os.environ.setdefault("PYTHONNOUSERSITE", "1")
os.environ.setdefault("PYTHONDONTWRITEBYTECODE", "1")
# mlx-whisper's word-timing path uses Numba parallel JIT code. Pin Numba's
# built-in workqueue backend so the sidecar never attempts to load libomp.
# Force this invariant even when a parent process has an incompatible value.
# omppool/tbbpool are intentionally absent from the packaged runtime.
os.environ["NUMBA_THREADING_LAYER"] = "workqueue"
