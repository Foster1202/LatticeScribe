#!/usr/bin/env python3
"""Collect deterministic notices for every production npm package in package-lock."""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
import re
import shutil


NOTICE_NAME = re.compile(r"^(licen[cs]e|copying|notice|copyright)(\..*)?$", re.IGNORECASE)
EMBEDDED_LICENSE_MARKERS = (
    "permission is hereby granted",
    "apache license",
    "isc license",
    "redistribution and use in source and binary forms",
    "mozilla public license",
)


def safe(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "_", value).strip("_")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("frontend", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    frontend = args.frontend.resolve()
    output = args.output.resolve()
    lock_path = frontend / "package-lock.json"
    if not lock_path.is_file() or not (frontend / "node_modules").is_dir():
        raise RuntimeError("package-lock.json and installed node_modules are required")

    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    if lock.get("lockfileVersion") != 3 or not isinstance(lock.get("packages"), dict):
        raise RuntimeError("expected npm package-lock v3")

    if output.exists():
        shutil.rmtree(output)
    package_output = output / "Packages"
    package_output.mkdir(parents=True)
    rows: list[tuple[str, str, str, str]] = []

    for lock_name, locked in sorted(lock["packages"].items()):
        if not lock_name or locked.get("dev") is True or not lock_name.startswith("node_modules/"):
            continue
        package_dir = frontend / lock_name
        package_json_path = package_dir / "package.json"
        if not package_json_path.is_file():
            raise RuntimeError(f"production package is not installed: {lock_name}")
        package_json = json.loads(package_json_path.read_text(encoding="utf-8"))
        name = package_json.get("name") or lock_name.removeprefix("node_modules/")
        version = str(package_json.get("version") or locked.get("version") or "unknown")
        if version != str(locked.get("version")):
            raise RuntimeError(f"installed version differs from package-lock for {name}")
        license_expression = str(package_json.get("license") or locked.get("license") or "UNDECLARED")
        destination = package_output / f"{safe(name)}-{safe(version)}"
        destination.mkdir()
        shutil.copyfile(package_json_path, destination / "package.json")

        notices: list[str] = []
        for candidate in sorted(package_dir.iterdir(), key=lambda path: path.name.lower()):
            if candidate.is_file() and NOTICE_NAME.match(candidate.name):
                shutil.copyfile(candidate, destination / candidate.name)
                notices.append(candidate.name)

        # Two historical TooTallNate packages publish their complete MIT text
        # at the end of README.md instead of as a separate LICENSE file.
        if not notices:
            readme = next(
                (path for path in sorted(package_dir.glob("README*")) if path.is_file()),
                None,
            )
            if readme is not None:
                readme_text = readme.read_text(encoding="utf-8", errors="replace")
                if any(marker in readme_text.lower() for marker in EMBEDDED_LICENSE_MARKERS):
                    shutil.copyfile(readme, destination / "LICENSE-from-README.md")
                    notices.append("LICENSE-from-README.md")

        embedded = package_json.get("licenseText") or package_json.get("license_text")
        if not notices and isinstance(embedded, str) and embedded.strip():
            (destination / "LICENSE-from-package.json.txt").write_text(embedded.strip() + "\n", encoding="utf-8")
            notices.append("LICENSE-from-package.json.txt")
        if not notices:
            raise RuntimeError(
                f"production package {name}@{version} declares {license_expression} "
                "but supplies no LICENSE/COPYING/NOTICE or embedded license text"
            )
        rows.append((name, version, license_expression, ",".join(notices)))

    manifest = output / "FRONTEND_LICENSE_MANIFEST.tsv"
    with manifest.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(("package", "version", "declared_license", "notice_files"))
        writer.writerows(rows)
    print(f"Collected {len(rows)} production frontend package notices in {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
