#!/usr/bin/env python3
"""Fail early when the isolated arm64 MLX runtime is incomplete or unsafe."""

from __future__ import annotations

import importlib.metadata
import os
from pathlib import Path


EXPECTED = {
    "certifi": "2026.5.20",
    "mlx": "0.31.2",
    "mlx-metal": "0.31.2",
    "mlx-whisper": "0.4.3",
    "numba": "0.65.1",
    "tiktoken": "0.13.0",
}


def main() -> int:
    for distribution, expected in EXPECTED.items():
        actual = importlib.metadata.version(distribution)
        if actual != expected:
            raise RuntimeError(f"Expected {distribution} {expected}, found {actual}")

    import certifi
    import mlx.core as mx
    import numba
    import numpy as np
    import tiktoken
    from mlx_whisper import timing

    ca_bundle = Path(certifi.where())
    if not ca_bundle.is_file() or ca_bundle.stat().st_size < 100_000:
        raise RuntimeError(f"certifi CA bundle is missing or implausibly small: {ca_bundle}")
    if tiktoken.get_encoding("gpt2").n_vocab < 50_000:
        raise RuntimeError("tiktoken gpt2 registry did not load correctly")
    if not hasattr(mx, "array"):
        raise RuntimeError("MLX core did not import correctly")

    # This is the actual parallel JIT function used for mlx-whisper word
    # timing. Proving it under workqueue allows omppool to be excluded without
    # introducing a hidden libomp/Homebrew dependency.
    if os.environ.get("NUMBA_THREADING_LAYER") != "workqueue":
        raise RuntimeError("NUMBA_THREADING_LAYER must be pinned to workqueue")
    result = timing.dtw_cpu(np.array([[1.0, 3.0], [2.0, 1.0]], dtype=np.float32))
    if result.shape != (2, 2):
        raise RuntimeError(f"Unexpected mlx-whisper timing result shape: {result.shape}")
    if numba.threading_layer() != "workqueue":
        raise RuntimeError(f"Numba selected {numba.threading_layer()!r}, not workqueue")

    try:
        import torch  # noqa: F401
    except ModuleNotFoundError:
        pass
    else:
        raise RuntimeError("Torch must not be installed in the arm64 MLX build environment")

    print("Isolated runtime verified: certifi, tiktoken, MLX, mlx-whisper timing/workqueue, no Torch")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
