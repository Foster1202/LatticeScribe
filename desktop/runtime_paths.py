from __future__ import annotations

import os
import shutil
import sys
import time
from dataclasses import dataclass
from pathlib import Path


APP_NAME = "LatticeScribe"
STALE_WORK_AGE_SECONDS = 7 * 24 * 60 * 60


def _configured_path(name: str, fallback: Path) -> Path:
    value = os.getenv(name)
    return Path(value).expanduser() if value else fallback


def _resource_candidates(relative_path: str) -> list[Path]:
    relative = Path(relative_path)
    candidates: list[Path] = []

    bundle_resources = os.getenv("LATTICESCRIBE_RESOURCES_DIR")
    if bundle_resources:
        candidates.append(Path(bundle_resources).expanduser() / relative)

    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        candidates.append(Path(meipass) / relative)

    if getattr(sys, "frozen", False):
        executable = Path(sys.executable).resolve()
        for parent in executable.parents:
            if parent.name == "Resources":
                candidates.append(parent / relative)
                break
        # PyInstaller onedir executable convention used by this project:
        # Resources/backend/latticescribe_backend/latticescribe_backend
        if len(executable.parents) >= 3:
            candidates.append(executable.parents[2] / relative)

    source_root = Path(__file__).resolve().parents[1]
    candidates.append(source_root / relative)
    return candidates


def find_bundled_resource(relative_path: str) -> Path | None:
    """Return the first existing explicit/frozen/source resource candidate."""
    for candidate in _resource_candidates(relative_path):
        if candidate.exists():
            return candidate.resolve()
    return None


@dataclass(frozen=True)
class RuntimePaths:
    app_support: Path
    models: Path
    cache: Path
    work: Path
    logs: Path
    log_file: Path
    frontend: Path | None
    ffmpeg: Path | None

    @classmethod
    def from_environment(cls) -> "RuntimePaths":
        home = Path.home()
        app_support = _configured_path(
            "LATTICESCRIBE_APP_SUPPORT_DIR",
            home / "Library" / "Application Support" / APP_NAME,
        )
        models = _configured_path(
            "LATTICESCRIBE_MODELS_DIR",
            _configured_path("LATTICESCRIBE_MODEL_DIR", app_support / "Models"),
        )
        cache = _configured_path(
            "LATTICESCRIBE_CACHE_DIR",
            home / "Library" / "Caches" / APP_NAME,
        )
        work = _configured_path("LATTICESCRIBE_WORK_DIR", cache / "Work")
        logs = _configured_path(
            "LATTICESCRIBE_LOG_DIR",
            home / "Library" / "Logs" / APP_NAME,
        )
        log_file = _configured_path(
            "LATTICESCRIBE_LOG_FILE", logs / "LatticeScribe.log"
        )

        frontend_value = os.getenv("LATTICESCRIBE_FRONTEND_DIR")
        frontend = (
            Path(frontend_value).expanduser()
            if frontend_value
            else find_bundled_resource("frontend")
        )
        ffmpeg_value = os.getenv("LATTICESCRIBE_FFMPEG_PATH")
        ffmpeg = (
            Path(ffmpeg_value).expanduser()
            if ffmpeg_value
            else find_bundled_resource("ffmpeg/ffmpeg")
        )

        return cls(
            app_support=app_support,
            models=models,
            cache=cache,
            work=work,
            logs=logs,
            log_file=log_file,
            frontend=frontend,
            ffmpeg=ffmpeg,
        )

    def prepare(self) -> None:
        for directory in (
            self.app_support,
            self.models,
            self.cache,
            self.work,
            self.logs,
            self.log_file.parent,
        ):
            directory.mkdir(parents=True, exist_ok=True)

        if self.frontend is None or not (self.frontend / "index.html").is_file():
            raise RuntimeError(
                "Desktop frontend assets are missing. Rebuild the application bundle."
            )
        if self.ffmpeg is not None:
            if not self.ffmpeg.is_file():
                raise RuntimeError(f"Bundled FFmpeg is missing: {self.ffmpeg}")
            if not os.access(self.ffmpeg, os.X_OK):
                raise RuntimeError(f"Bundled FFmpeg is not executable: {self.ffmpeg}")

    def apply_environment(self) -> None:
        """Apply defaults before importing the existing FastAPI application."""
        environment = {
            "LATTICESCRIBE_DESKTOP_MODE": "1",
            "LATTICESCRIBE_APP_SUPPORT_DIR": str(self.app_support),
            "LATTICESCRIBE_MODELS_DIR": str(self.models),
            "LATTICESCRIBE_MODEL_DIR": str(self.models),
            "LATTICESCRIBE_CACHE_DIR": str(self.cache),
            "LATTICESCRIBE_WORK_DIR": str(self.work),
            "LATTICESCRIBE_LOG_DIR": str(self.logs),
            "LATTICESCRIBE_LOG_FILE": str(self.log_file),
            "LATTICESCRIBE_FRONTEND_DIR": str(self.frontend),
            "TRANSCRIPTION_WORK_DIR": str(self.work),
            "TRANSCRIPTION_MODEL_REGISTRY_PATH": str(
                self.app_support / "models.json"
            ),
            "HF_HOME": str(self.models / "HuggingFace"),
            "HUGGINGFACE_HUB_CACHE": str(self.models / "HuggingFace" / "hub"),
            "XDG_CACHE_HOME": str(self.cache),
            # The packaged sidecar excludes OpenMP/TBB threading pools and libomp.
            # Override any inherited development-shell choice deterministically.
            "NUMBA_THREADING_LAYER": "workqueue",
        }
        if self.ffmpeg is not None:
            environment["LATTICESCRIBE_FFMPEG_PATH"] = str(self.ffmpeg)
            # mlx-whisper currently invokes a literal `ffmpeg` subprocess.
            # Prepending the bundle directory keeps that call self-contained.
            existing_path = os.getenv("PATH", "/usr/bin:/bin")
            environment["PATH"] = f"{self.ffmpeg.parent}:{existing_path}"

        for key, value in environment.items():
            os.environ[key] = value


def clean_stale_work_directories(
    work_directory: Path,
    *,
    older_than_seconds: int = STALE_WORK_AGE_SECONDS,
    now: float | None = None,
) -> list[Path]:
    """Remove only old child task directories; never delete the work root."""
    if older_than_seconds < 0 or not work_directory.is_dir():
        return []
    cutoff = (time.time() if now is None else now) - older_than_seconds
    removed: list[Path] = []
    for child in work_directory.iterdir():
        try:
            if child.is_symlink() or not child.is_dir() or child.stat().st_mtime >= cutoff:
                continue
            shutil.rmtree(child)
            removed.append(child)
        except OSError:
            # Cleanup is deliberately best effort; startup must remain available.
            continue
    return removed
