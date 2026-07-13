#!/usr/bin/env python3
"""Audit a PyInstaller onedir sidecar before it enters the application."""

from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import stat
import subprocess


MODEL_PATTERNS = (
    "*.safetensors",
    "pytorch_model*.bin",
    "ggml*.bin",
    "weights.npz",
    "*.ckpt",
)
FORBIDDEN_PATH_PARTS = ("torch", "torchaudio", "torchvision", "node_modules", ".venv")
FORBIDDEN_DEPENDENCIES = (
    "/opt/homebrew",
    "/usr/local",
    "/Users/",
    "/Library/Frameworks/Python.framework",
)


def run(*command: str) -> str:
    return subprocess.run(command, check=True, text=True, capture_output=True).stdout


def is_macho(path: Path) -> bool:
    return "Mach-O" in run("/usr/bin/file", "-b", str(path))


def fail(message: str) -> None:
    raise RuntimeError(message)


def macho_dependencies(path: Path) -> str:
    """Return only otool dependency rows, excluding its absolute file header."""
    output = run("/usr/bin/otool", "-L", str(path))
    return "\n".join(output.splitlines()[1:])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("backend", type=Path)
    parser.add_argument("--architecture", default="arm64")
    parser.add_argument("--deployment-target", default="26.0")
    args = parser.parse_args()

    backend = args.backend.resolve()
    internal = backend / "_internal"
    executable = backend / "latticescribe_backend"
    if not executable.is_file() or not executable.stat().st_mode & stat.S_IXUSR:
        fail(f"Backend executable is missing or not executable: {executable}")

    required_files = (
        internal / "certifi" / "cacert.pem",
        internal / "mlx" / "core.cpython-312-darwin.so",
        internal / "mlx" / "lib" / "libmlx.dylib",
        internal / "mlx" / "lib" / "mlx.metallib",
        internal / "mlx_whisper" / "assets" / "mel_filters.npz",
        internal / "mlx_whisper" / "assets" / "gpt2.tiktoken",
        internal / "mlx_whisper" / "assets" / "multilingual.tiktoken",
    )
    for required in required_files:
        if not required.is_file():
            fail(f"Required packaged resource is missing: {required.relative_to(backend)}")
    if not list((internal / "tiktoken").glob("_tiktoken*.so")):
        fail("Required tiktoken native extension is missing")

    for path in backend.rglob("*"):
        lowered_parts = {part.lower() for part in path.parts}
        if lowered_parts.intersection(FORBIDDEN_PATH_PARTS):
            fail(f"Forbidden runtime content was collected: {path}")
    for pattern in MODEL_PATTERNS:
        model = next(backend.rglob(pattern), None)
        if model is not None:
            fail(f"Model weight was unexpectedly collected: {model}")

    # PyInstaller can still collect Numba's omppool extension via its own
    # hook. It is safe to remove only after the pre-build timing proof selected
    # workqueue and only when no other Mach-O requires libomp.
    omppools = list(backend.rglob("omppool*.so"))
    tbbpools = list(backend.rglob("tbbpool*.so"))
    openmp_users: list[Path] = []
    machos: list[Path] = []
    for candidate in backend.rglob("*"):
        if not candidate.is_file() or candidate.is_symlink() or not is_macho(candidate):
            continue
        machos.append(candidate)
        dependencies = macho_dependencies(candidate)
        if "libomp" in dependencies.lower():
            openmp_users.append(candidate)
    if openmp_users and set(openmp_users) != set(omppools):
        fail("A non-omppool Mach-O unexpectedly requires libomp: " + ", ".join(map(str, openmp_users)))
    for omppool in omppools:
        omppool.unlink()
    for tbbpool in tbbpools:
        tbbpool.unlink()

    # Remove a collected libomp only after proving it has no remaining user.
    for candidate in list(backend.rglob("libomp*.dylib")):
        candidate.unlink()

    machos = []
    minimums: set[str] = set()
    for candidate in backend.rglob("*"):
        if not candidate.is_file() or candidate.is_symlink() or not is_macho(candidate):
            continue
        machos.append(candidate)
        arches = run("/usr/bin/lipo", "-archs", str(candidate)).strip()
        if arches != args.architecture:
            fail(f"Unexpected architecture in {candidate}: {arches}")
        dependencies = macho_dependencies(candidate)
        if any(prefix in dependencies for prefix in FORBIDDEN_DEPENDENCIES):
            fail(f"Non-relocatable dependency in {candidate}:\n{dependencies}")
        if "libomp" in dependencies.lower():
            fail(f"OpenMP dependency remained after omppool removal: {candidate}")
        build = run("/usr/bin/xcrun", "vtool", "-show-build", str(candidate))
        for line in build.splitlines():
            if line.strip().startswith("minos "):
                minimums.add(line.split()[-1])
    if not machos:
        fail("No Mach-O files were found in the backend")

    print(f"Backend bundle verified: {len(machos)} {args.architecture} Mach-O files")
    print(f"Deployment targets found: {', '.join(sorted(minimums))}; app target {args.deployment_target}")
    print("Resources verified: certifi CA, tiktoken, MLX dylib/metallib, mlx-whisper tokenizer/filter assets")
    if list(backend.rglob("omppool*.so")) or list(backend.rglob("tbbpool*.so")):
        fail("Numba omppool/tbbpool extensions remained after removal")
    print("Exclusions verified: Torch, model weights, omppool/tbbpool/libomp, Homebrew and developer paths")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
