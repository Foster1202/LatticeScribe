from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import urlopen

from app.api.endpoints import _subtitle_download_filename, download_subtitle
from app.core.tasks import TaskStatus, create_task, update_task
from desktop.backend_entry import BackendInstanceLock, reserve_loopback_socket
from desktop.runtime_paths import clean_stale_work_directories


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]


class RuntimePathTests(unittest.TestCase):
    def test_stale_cleanup_preserves_recent_and_non_directory_entries(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            old = root / "old-task"
            recent = root / "recent-task"
            old.mkdir()
            recent.mkdir()
            marker = root / "keep.txt"
            marker.write_text("keep", encoding="utf-8")
            old_time = time.time() - 1000
            os.utime(old, (old_time, old_time))

            removed = clean_stale_work_directories(
                root, older_than_seconds=100, now=time.time()
            )

            self.assertEqual(removed, [old])
            self.assertFalse(old.exists())
            self.assertTrue(recent.exists())
            self.assertTrue(marker.exists())

    def test_instance_lock_rejects_a_duplicate(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "backend.lock"
            first = BackendInstanceLock(path)
            second = BackendInstanceLock(path)
            first.acquire()
            try:
                with self.assertRaisesRegex(RuntimeError, "already running"):
                    second.acquire()
            finally:
                first.release()

    def test_reserved_socket_is_loopback_and_ephemeral(self) -> None:
        listener, port = reserve_loopback_socket()
        try:
            self.assertEqual(listener.getsockname()[0], "127.0.0.1")
            self.assertGreater(port, 0)
        finally:
            listener.close()


class SubtitleFilenameTests(unittest.TestCase):
    def test_filename_uses_media_stem_and_removes_paths_and_unsafe_characters(
        self,
    ) -> None:
        task = {
            "metadata": {
                "original_filename": r"C:\private\訪談 : final?.m4a",
            }
        }

        filename = _subtitle_download_filename(task, "srt")

        self.assertEqual(filename, "訪談 final.srt")
        self.assertNotIn("private", filename)

    def test_filename_handles_empty_unicode_space_and_long_inputs(self) -> None:
        empty = {"metadata": {"original_filename": "../\x00?.mp3"}}
        self.assertEqual(
            _subtitle_download_filename(empty, "vtt"),
            "LatticeScribe-Subtitles.vtt",
        )

        long_stem = "會議 notes " + ("x" * 300)
        filename = _subtitle_download_filename(
            {"metadata": {"original_filename": f"{long_stem}.wav"}},
            "srt",
        )
        self.assertTrue(filename.startswith("會議 notes "))
        self.assertTrue(filename.endswith(".srt"))
        self.assertLessEqual(len(filename.removesuffix(".srt")), 120)

    def test_download_response_exposes_meaningful_native_browser_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            task = create_task(
                metadata={
                    "original_filename": "會議 notes final.mp4",
                    "work_dir": temporary,
                }
            )
            task_id = task["task_id"]
            update_task(
                task_id,
                status=TaskStatus.COMPLETED,
                progress=100,
                result={
                    "segments": [
                        {"start": 0.0, "end": 1.0, "text": "Hello world"}
                    ]
                },
            )

            response = asyncio.run(download_subtitle(task_id, "vtt"))

            self.assertEqual(response.filename, "會議 notes final.vtt")
            self.assertIn("filename*=utf-8''", response.headers["content-disposition"])
            subtitle_path = Path(response.path)
            self.assertTrue(subtitle_path.is_file())
            self.assertTrue(
                subtitle_path.read_text(encoding="utf-8").startswith("WEBVTT")
            )


class DesktopBackendSmokeTests(unittest.TestCase):
    def _fixture(self, root: Path) -> tuple[dict[str, str], Path, Path]:
        long_component = "long-path-" + ("x" * 120)
        fixture_root = root / "Unicode 工作 space" / long_component
        frontend = fixture_root / "frontend build"
        assets = frontend / "assets"
        assets.mkdir(parents=True)
        (frontend / "index.html").write_text(
            "<!doctype html><title>Desktop fixture</title>", encoding="utf-8"
        )
        (assets / "app.js").write_text(
            "window.desktopFixture = true;", encoding="utf-8"
        )
        (frontend / "logo image.txt").write_text("static fixture", encoding="utf-8")

        working_directory = fixture_root / "outside repository cwd"
        working_directory.mkdir(parents=True)
        log_file = fixture_root / "logs with spaces" / "desktop 測試.log"
        environment = os.environ.copy()
        for inherited in (
            "LATTICESCRIBE_FFMPEG_PATH",
            "LATTICESCRIBE_RESOURCES_DIR",
            "PYTHONWARNINGS",
        ):
            environment.pop(inherited, None)
        environment.update(
            {
                "PYTHONPATH": str(REPOSITORY_ROOT),
                "LATTICESCRIBE_FRONTEND_DIR": str(frontend),
                "LATTICESCRIBE_APP_SUPPORT_DIR": str(
                    fixture_root / "application support"
                ),
                "LATTICESCRIBE_MODELS_DIR": str(fixture_root / "models 模型"),
                "LATTICESCRIBE_CACHE_DIR": str(fixture_root / "cache 空間"),
                "LATTICESCRIBE_WORK_DIR": str(fixture_root / "work items"),
                "LATTICESCRIBE_LOG_DIR": str(log_file.parent),
                "LATTICESCRIBE_LOG_FILE": str(log_file),
                "LATTICESCRIBE_PARENT_PID": str(os.getpid()),
                "PATH": "/usr/bin:/bin",
            }
        )
        return environment, working_directory, log_file

    def _spawn(
        self,
        environment: dict[str, str],
        working_directory: Path,
    ) -> subprocess.Popen[str]:
        return subprocess.Popen(
            [
                sys.executable,
                "-m",
                "desktop.backend_entry",
                "--startup-timeout",
                "10",
            ],
            cwd=working_directory,
            env=environment,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )

    def _read_event(self, process: subprocess.Popen[str]) -> dict[str, object]:
        assert process.stdout is not None
        line = process.stdout.readline()
        if not line:
            assert process.stderr is not None
            self.fail(
                "Backend exited without a readiness event: "
                f"returncode={process.poll()} stderr={process.stderr.read()}"
            )
        return json.loads(line)

    def _close_process_pipes(self, process: subprocess.Popen[str]) -> tuple[str, str]:
        stdout_remainder = process.stdout.read() if process.stdout is not None else ""
        stderr = process.stderr.read() if process.stderr is not None else ""
        if process.stdout is not None:
            process.stdout.close()
        if process.stderr is not None:
            process.stderr.close()
        return stdout_remainder, stderr

    def _terminate(self, process: subprocess.Popen[str]) -> tuple[str, str]:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)
        return self._close_process_pipes(process)

    def test_backend_routes_and_sigterm_from_outside_repository(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment, cwd, log_file = self._fixture(Path(temporary))
            process = self._spawn(environment, cwd)
            pid = process.pid
            try:
                event = self._read_event(process)
                self.assertEqual(event["event"], "ready", event)
                self.assertEqual(event["host"], "127.0.0.1")
                port = int(event["port"])
                self.assertGreater(port, 0)
                base = f"http://127.0.0.1:{port}"

                with urlopen(f"{base}/health", timeout=5) as response:
                    self.assertEqual(json.load(response), {"status": "ok"})
                with urlopen(f"{base}/api/models", timeout=5) as response:
                    self.assertIn("models", json.load(response))
                with urlopen(f"{base}/", timeout=5) as response:
                    self.assertIn("Desktop fixture", response.read().decode("utf-8"))
                with urlopen(f"{base}/assets/app.js", timeout=5) as response:
                    self.assertIn(
                        "desktopFixture", response.read().decode("utf-8")
                    )
                with urlopen(
                    f"{base}/{quote('logo image.txt')}", timeout=5
                ) as response:
                    self.assertEqual(response.read().decode("utf-8"), "static fixture")
                with urlopen(f"{base}/nested/react/route", timeout=5) as response:
                    self.assertIn("Desktop fixture", response.read().decode("utf-8"))
                try:
                    urlopen(f"{base}/api/does-not-exist", timeout=5)
                except HTTPError as error:
                    self.assertEqual(error.code, 404)
                    self.assertEqual(json.load(error), {"detail": "Not Found"})
                    error.close()
                else:
                    self.fail("An unknown /api route must return 404, not the SPA")

                self.assertIsNone(process.poll())
                process.terminate()
                process.wait(timeout=10)
                self.assertEqual(process.returncode, 0)
            finally:
                self._terminate(process)

            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)
            self.assertTrue(log_file.is_file())
            log_text = log_file.read_text(encoding="utf-8")
            self.assertIn("Backend ready on loopback port", log_text)
            self.assertIn("Finished server process", log_text)

    def test_backend_exits_cleanly_when_native_parent_is_gone(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment, cwd, log_file = self._fixture(Path(temporary))
            environment["LATTICESCRIBE_PARENT_PID"] = "99999999"
            process = self._spawn(environment, cwd)
            pid = process.pid
            try:
                event = self._read_event(process)
                self.assertEqual(event["event"], "ready", event)
                process.wait(timeout=5)
                self.assertEqual(process.returncode, 0)
            finally:
                self._terminate(process)

            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)
            self.assertIn(
                "Native parent process exited; stopping backend",
                log_file.read_text(encoding="utf-8"),
            )

    def test_second_backend_is_rejected_without_disturbing_first(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment, cwd, _log_file = self._fixture(Path(temporary))
            first = self._spawn(environment, cwd)
            second: subprocess.Popen[str] | None = None
            try:
                ready = self._read_event(first)
                self.assertEqual(ready["event"], "ready", ready)

                second = self._spawn(environment, cwd)
                error = self._read_event(second)
                second.wait(timeout=5)
                self.assertEqual(second.returncode, 1)
                self.assertEqual(
                    error,
                    {
                        "event": "error",
                        "summary": (
                            "Another LatticeScribe backend instance is already "
                            "running."
                        ),
                    },
                )
                self.assertNotIn(str(cwd), json.dumps(error))
                self.assertIsNone(first.poll())
            finally:
                if second is not None:
                    self._terminate(second)
                self._terminate(first)
            self.assertEqual(first.returncode, 0)

    def test_startup_error_hides_paths_but_keeps_diagnostics_in_log(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            environment, cwd, log_file = self._fixture(Path(temporary))
            sensitive_path = cwd / "Private Person" / "missing ffmpeg"
            environment["LATTICESCRIBE_FFMPEG_PATH"] = str(sensitive_path)
            process = self._spawn(environment, cwd)
            try:
                error = self._read_event(process)
                process.wait(timeout=5)
                self.assertEqual(process.returncode, 1)
                self.assertEqual(
                    error,
                    {
                        "event": "error",
                        "summary": (
                            "The local service could not start. Open Logs for details."
                        ),
                    },
                )
                self.assertNotIn(str(sensitive_path), json.dumps(error))
            finally:
                self._terminate(process)

            self.assertIn(
                str(sensitive_path),
                log_file.read_text(encoding="utf-8"),
            )


if __name__ == "__main__":
    unittest.main()
