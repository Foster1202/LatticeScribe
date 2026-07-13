# -*- mode: python ; coding: utf-8 -*-
"""Reproducible arm64 PyInstaller onedir build for the desktop sidecar."""

from pathlib import Path

from PyInstaller.utils.hooks import (
    collect_data_files,
    collect_dynamic_libs,
    copy_metadata,
)


REPOSITORY_ROOT = Path(SPECPATH).resolve().parents[1]
HOOKS = Path(SPECPATH).resolve() / "hooks"
RUNTIME_HOOKS = Path(SPECPATH).resolve() / "runtime_hooks"


# Only runtime data is copied. Model weights and frontend assets deliberately
# stay outside this sidecar and are embedded separately in the .app Resources.
datas = []
datas += collect_data_files(
    "mlx_whisper",
    includes=["assets/*.npz", "assets/*.tiktoken"],
)
datas += collect_data_files(
    "mlx",
    includes=["lib/*.metallib"],
    include_py_files=False,
)

for distribution in (
    "fastapi",
    "uvicorn",
    "pydantic",
    "python-multipart",
    "mlx",
    "mlx-metal",
    "mlx-whisper",
    "huggingface-hub",
    "numpy",
    "numba",
    "llvmlite",
    "scipy",
    "tiktoken",
):
    datas += copy_metadata(distribution)


# Treat MLX dylibs as binaries so PyInstaller analyzes and rewrites their
# Mach-O dependencies. The .metallib above remains ordinary resource data.
binaries = collect_dynamic_libs("mlx", destdir="mlx/lib")


# app.core.engine loads the selected backend through importlib, so these
# modules must be explicit. Uvicorn selects its protocol and loop modules at
# runtime. The hooks directory provides narrow package-specific data rules.
hiddenimports = [
    "app.main",
    "app.api.endpoints",
    "app.core.engine",
    "app.core.models",
    "app.core.tasks",
    "app.utils.ffmpeg",
    "app.utils.subtitle",
    "desktop.runtime_paths",
    "uvicorn.logging",
    "uvicorn.lifespan.on",
    "uvicorn.loops.asyncio",
    "uvicorn.protocols.http.h11_impl",
    "python_multipart.multipart",
    "mlx.core",
    # Imported by the MLX native extension during module initialization; the
    # import is invisible to PyInstaller's static analysis.
    "mlx._reprlib_fix",
    "mlx.nn",
    "mlx.utils",
    "mlx_whisper.audio",
    "mlx_whisper.decoding",
    "mlx_whisper.load_models",
    "mlx_whisper.timing",
    "mlx_whisper.tokenizer",
    "mlx_whisper.transcribe",
    "mlx_whisper.whisper",
    "huggingface_hub",
    "numba",
    "scipy.signal",
    "tiktoken_ext.openai_public",
]


# This target is intentionally Apple-Silicon-specific. faster-whisper and
# CTranslate2 are the non-MLX route for other architectures. Torch is used
# only by mlx_whisper/torch_whisper.py, which is neither imported by the MLX
# path nor collected; verify_torch_exclusion.py makes this an audited build
# invariant before PyInstaller runs.
excludes = [
    "torch",
    "torchaudio",
    "torchvision",
    "mlx_whisper.torch_whisper",
    "faster_whisper",
    "ctranslate2",
    "tensorflow",
    "matplotlib",
    "IPython",
    "pytest",
    "tkinter",
    "PyQt5",
    "PyQt6",
    # The runtime hook forces Numba's built-in workqueue backend. The build
    # executes mlx_whisper.timing under workqueue before excluding OpenMP.
    "numba.np.ufunc.omppool",
    "numba.np.ufunc.tbbpool",
]


a = Analysis(
    [str(REPOSITORY_ROOT / "desktop" / "backend_entry.py")],
    pathex=[str(REPOSITORY_ROOT)],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[str(HOOKS)],
    hooksconfig={},
    runtime_hooks=[str(RUNTIME_HOOKS / "pyi_rth_latticescribe.py")],
    excludes=excludes,
    noarchive=False,
    optimize=1,
)

pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="latticescribe_backend",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=True,
    argv_emulation=False,
    target_arch="arm64",
    codesign_identity=None,
    entitlements_file=None,
)

coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,
    upx_exclude=[],
    name="latticescribe_backend",
)
