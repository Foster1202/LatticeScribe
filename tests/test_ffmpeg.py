from __future__ import annotations

import os
from pathlib import Path
import stat
import sys
import tempfile
import unittest
from unittest.mock import patch

from app.utils.ffmpeg import FFmpegError, find_ffmpeg_binary


def _executable(path: Path) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class FFmpegResolverTests(unittest.TestCase):
    def test_explicit_path_has_highest_precedence(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            explicit = _executable(Path(temporary) / "explicit")
            environment = _executable(Path(temporary) / "environment")
            with patch.dict(
                os.environ,
                {"LATTICESCRIBE_FFMPEG_PATH": str(environment)},
                clear=False,
            ):
                self.assertEqual(find_ffmpeg_binary(explicit), str(explicit))

    def test_desktop_environment_precedes_path(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment = _executable(Path(temporary) / "ffmpeg")
            with patch.dict(
                os.environ,
                {"LATTICESCRIBE_FFMPEG_PATH": str(environment)},
                clear=False,
            ), patch("app.utils.ffmpeg.shutil.which", return_value="/path/ffmpeg"):
                self.assertEqual(find_ffmpeg_binary(), str(environment))

    def test_frozen_resource_precedes_system_path(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            bundled = _executable(root / "ffmpeg" / "ffmpeg")
            with patch.dict(os.environ, {}, clear=True), patch.object(
                sys, "frozen", True, create=True
            ), patch.object(sys, "_MEIPASS", str(root), create=True), patch(
                "app.utils.ffmpeg.shutil.which", return_value="/path/ffmpeg"
            ):
                self.assertEqual(find_ffmpeg_binary(), str(bundled))

    def test_configured_binary_must_be_executable(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            binary = Path(temporary) / "ffmpeg"
            binary.write_text("not executable", encoding="utf-8")
            with self.assertRaisesRegex(FFmpegError, "not executable"):
                find_ffmpeg_binary(binary)


if __name__ == "__main__":
    unittest.main()
