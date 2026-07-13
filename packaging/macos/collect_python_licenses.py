#!/usr/bin/env python3
"""Copy license texts from the isolated runtime environment into staging."""

from __future__ import annotations

import argparse
import csv
import importlib.metadata
from pathlib import Path
import shutil
import sys


# These are runtime distributions selected directly or transitively by the
# arm64 lock, plus PyInstaller because its bootloader is part of the output.
RUNTIME_DISTRIBUTIONS = (
    "annotated-doc",
    "annotated-types",
    "anyio",
    "certifi",
    "charset-normalizer",
    "click",
    "fastapi",
    "filelock",
    "fsspec",
    "h11",
    "hf-xet",
    "httpcore",
    "httpx",
    "huggingface-hub",
    "idna",
    "llvmlite",
    "markdown-it-py",
    "mdurl",
    "mlx",
    "mlx-metal",
    "mlx-whisper",
    "more-itertools",
    "numba",
    "numpy",
    "packaging",
    "pydantic",
    "pydantic-core",
    "Pygments",
    "python-multipart",
    "PyInstaller",
    "PyYAML",
    "regex",
    "requests",
    "rich",
    "scipy",
    "shellingham",
    "starlette",
    "tiktoken",
    "tqdm",
    "typer",
    "typing-extensions",
    "typing-inspection",
    "urllib3",
    "uvicorn",
)

LICENSE_PREFIXES = ("license", "copying", "notice", "copyright")


def safe_component(value: str) -> str:
    return "".join(character if character.isalnum() or character in "._-" else "_" for character in value)


def copy_distribution_licenses(name: str, output: Path) -> tuple[str, str, int]:
    distribution = importlib.metadata.distribution(name)
    canonical_name = distribution.metadata.get("Name") or name
    version = distribution.version
    license_expression = (
        distribution.metadata.get("License-Expression")
        or distribution.metadata.get("License")
        or "See copied upstream license text and package metadata"
    )
    destination = output / f"{safe_component(canonical_name)}-{safe_component(version)}"

    copied = 0
    for relative in distribution.files or ():
        source = Path(distribution.locate_file(relative)).resolve()
        basename = source.name.lower()
        if not basename.startswith(LICENSE_PREFIXES) or not source.is_file():
            continue
        # Preserve enough of the wheel-relative path to avoid overwriting the
        # many nested third-party license files in NumPy and SciPy wheels.
        relative_destination = Path(*[safe_component(part) for part in Path(relative).parts])
        target = destination / relative_destination
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        copied += 1

    return f"{canonical_name}=={version}", license_expression.replace("\n", " "), copied


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    package_output = output / "PythonPackages"
    package_output.mkdir(parents=True, exist_ok=True)

    python_license = Path(sys.base_prefix) / "lib" / f"python{sys.version_info.major}.{sys.version_info.minor}" / "LICENSE.txt"
    if not python_license.is_file():
        raise RuntimeError(f"PSF Python license text is missing: {python_license}")
    python_output = output / "Python"
    python_output.mkdir(parents=True, exist_ok=True)
    shutil.copy2(python_license, python_output / "LICENSE.txt")

    rows = []
    for name in RUNTIME_DISTRIBUTIONS:
        try:
            rows.append(copy_distribution_licenses(name, package_output))
        except importlib.metadata.PackageNotFoundError:
            # A constrained transitive dependency need not be selected on
            # every Python/platform combination.
            continue

    with (output / "PYTHON_LICENSE_MANIFEST.tsv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle, delimiter="\t")
        writer.writerow(("distribution", "declared_license", "copied_license_files"))
        writer.writerows(rows)

    missing = [distribution for distribution, _license, count in rows if count == 0]
    if missing:
        print(
            "Warning: installed wheels without a standalone license file: "
            + ", ".join(missing),
            file=sys.stderr,
        )
    print(f"Collected Python/runtime license texts in {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
