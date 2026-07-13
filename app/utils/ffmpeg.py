from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path


class FFmpegError(RuntimeError):
    """Raised when FFmpeg audio extraction fails."""


def find_ffmpeg_binary(configured_path: str | Path | None = None) -> str:
    """Resolve FFmpeg by explicit path, desktop env, frozen bundle, then PATH."""
    if configured_path:
        return _validated_binary(configured_path, "Configured")

    desktop_path = os.getenv("LATTICESCRIBE_FFMPEG_PATH")
    if desktop_path:
        return _validated_binary(desktop_path, "Desktop")

    for bundled in _frozen_ffmpeg_candidates():
        if bundled.is_file() and os.access(bundled, os.X_OK):
            return str(bundled)

    binary = shutil.which("ffmpeg")
    if binary:
        return binary

    raise FFmpegError(
        "FFmpeg binary was not found. Install FFmpeg or provide an explicit path."
    )


def _validated_binary(path: str | Path, label: str) -> str:
    binary = Path(path).expanduser()
    if not binary.is_file():
        raise FFmpegError(f"{label} FFmpeg binary does not exist: {binary}")
    if not os.access(binary, os.X_OK):
        raise FFmpegError(f"{label} FFmpeg binary is not executable: {binary}")
    return str(binary)


def _frozen_ffmpeg_candidates() -> list[Path]:
    if not getattr(sys, "frozen", False):
        return []
    candidates: list[Path] = []
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        root = Path(meipass)
        candidates.extend((root / "ffmpeg" / "ffmpeg", root / "ffmpeg"))
    executable = Path(sys.executable).resolve()
    for parent in executable.parents:
        if parent.name == "Resources":
            candidates.append(parent / "ffmpeg" / "ffmpeg")
            break
    if len(executable.parents) >= 3:
        candidates.append(executable.parents[2] / "ffmpeg" / "ffmpeg")
    return candidates


def extract_audio_to_wav(
    input_path: str | Path,
    output_path: str | Path,
    *,
    ffmpeg_path: str | Path | None = None,
    overwrite: bool = True,
    timeout_seconds: int | float | None = None,
) -> Path:
    """Extract an input media file to 16 kHz mono signed 16-bit PCM WAV.

    This function intentionally works with filesystem paths because uploaded
    files should be persisted to a controlled temporary location before media
    processing begins.
    """
    source = Path(input_path).expanduser()
    if not source.is_file():
        raise FFmpegError(f"Input media file does not exist: {source}")

    destination = Path(output_path).expanduser()
    destination.parent.mkdir(parents=True, exist_ok=True)

    if destination.exists() and not overwrite:
        raise FFmpegError(f"Output WAV already exists: {destination}")

    ffmpeg = find_ffmpeg_binary(ffmpeg_path)
    command = [
        ffmpeg,
        "-hide_banner",
        "-loglevel",
        "error",
        "-y" if overwrite else "-n",
        "-i",
        str(source),
        "-vn",
        "-ac",
        "1",
        "-ar",
        "16000",
        "-sample_fmt",
        "s16",
        "-c:a",
        "pcm_s16le",
        str(destination),
    ]

    try:
        completed = subprocess.run(
            command,
            check=False,
            capture_output=True,
            text=True,
            timeout=timeout_seconds,
        )
    except subprocess.TimeoutExpired as exc:
        raise FFmpegError(
            f"FFmpeg timed out after {timeout_seconds} seconds while processing {source}"
        ) from exc
    except OSError as exc:
        raise FFmpegError(f"Unable to execute FFmpeg: {exc}") from exc

    if completed.returncode != 0:
        message = completed.stderr.strip() or completed.stdout.strip()
        raise FFmpegError(f"FFmpeg failed for {source}: {message}")

    if not destination.is_file():
        raise FFmpegError(f"FFmpeg completed without creating output: {destination}")

    return destination
