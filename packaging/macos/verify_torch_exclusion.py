#!/usr/bin/env python3
"""Prove that the packaged MLX-Whisper path does not import Torch.

mlx-whisper 0.4.3 declares Torch as an installation dependency, but the only
module importing it is a conversion/compatibility implementation named
``torch_whisper.py``. LatticeScribe invokes ``mlx_whisper.transcribe`` and
``mlx_whisper.load_models``. This check fails the build if a future package
version introduces another Torch import or references that compatibility
module from the active package graph.
"""

from __future__ import annotations

import ast
import importlib.metadata
import importlib.util
from pathlib import Path


EXPECTED_VERSION = "0.4.3"
ALLOWED_TORCH_IMPORTER = "torch_whisper.py"


def imported_roots(path: Path) -> set[str]:
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    roots: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            roots.update(alias.name.split(".", 1)[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module:
            roots.add(node.module.split(".", 1)[0])
    return roots


def references_torch_compatibility_module(path: Path) -> bool:
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            if any(alias.name.endswith("torch_whisper") for alias in node.names):
                return True
        elif isinstance(node, ast.ImportFrom):
            if (node.module or "").endswith("torch_whisper"):
                return True
            if any(alias.name == "torch_whisper" for alias in node.names):
                return True
    return False


def main() -> int:
    version = importlib.metadata.version("mlx-whisper")
    if version != EXPECTED_VERSION:
        raise RuntimeError(
            f"Expected mlx-whisper {EXPECTED_VERSION}, found {version}; "
            "re-audit Torch usage before changing the packaging lock."
        )

    spec = importlib.util.find_spec("mlx_whisper")
    if spec is None or not spec.submodule_search_locations:
        raise RuntimeError("mlx_whisper package directory is unavailable.")
    package_dir = Path(next(iter(spec.submodule_search_locations))).resolve()

    torch_importers = []
    compatibility_references = []
    for module_path in sorted(package_dir.glob("*.py")):
        if "torch" in imported_roots(module_path):
            torch_importers.append(module_path.name)
        if module_path.name != ALLOWED_TORCH_IMPORTER and references_torch_compatibility_module(
            module_path
        ):
            compatibility_references.append(module_path.name)

    if torch_importers != [ALLOWED_TORCH_IMPORTER]:
        raise RuntimeError(
            "Torch exclusion is no longer proven; importing modules: "
            + ", ".join(torch_importers or ["none"])
        )
    if compatibility_references:
        raise RuntimeError(
            "Active mlx_whisper modules reference torch_whisper.py: "
            + ", ".join(compatibility_references)
        )

    print(
        "Torch exclusion verified: mlx-whisper 0.4.3 imports Torch only from "
        "unreferenced torch_whisper.py."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
