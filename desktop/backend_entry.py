from __future__ import annotations

import argparse
import asyncio
from contextlib import contextmanager
import errno
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import signal
import socket
import sys
import threading
from typing import IO, Any

import uvicorn

if not getattr(sys, "frozen", False):
    source_root = Path(__file__).resolve().parents[1]
    if str(source_root) not in sys.path:
        sys.path.insert(0, str(source_root))

from desktop.runtime_paths import RuntimePaths, clean_stale_work_directories


LOGGER = logging.getLogger("latticescribe.desktop")
DEFAULT_STARTUP_TIMEOUT = 20.0
_SAFE_STARTUP_ERRORS = {
    "Another LatticeScribe backend instance is already running.",
    "Desktop frontend assets are missing. Rebuild the application bundle.",
    "LATTICESCRIBE_PARENT_PID must be an integer.",
    "The local service stopped during startup.",
}


class DesktopUvicornServer(uvicorn.Server):
    """Uvicorn server whose handled signals end as a clean sidecar exit."""

    @contextmanager
    def capture_signals(self):
        # Uvicorn 0.48 deliberately re-raises captured signals after its graceful
        # shutdown, which makes a supervised sidecar report `-SIGTERM`. The native
        # app needs the graceful shutdown without that process-level failure code.
        if threading.current_thread() is not threading.main_thread():
            yield
            return

        handled_signals = (signal.SIGINT, signal.SIGTERM)
        original_handlers = {
            handled_signal: signal.signal(handled_signal, self.handle_exit)
            for handled_signal in handled_signals
        }
        try:
            yield
        finally:
            for handled_signal, handler in original_handlers.items():
                signal.signal(handled_signal, handler)


class BackendInstanceLock:
    """Hold a non-blocking process lock for the lifetime of the sidecar."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self._handle: IO[str] | None = None

    def acquire(self) -> None:
        import fcntl

        self.path.parent.mkdir(parents=True, exist_ok=True)
        handle = self.path.open("a+", encoding="utf-8")
        try:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            handle.close()
            if exc.errno in {errno.EACCES, errno.EAGAIN}:
                raise RuntimeError(
                    "Another LatticeScribe backend instance is already running."
                ) from exc
            raise
        handle.seek(0)
        handle.truncate()
        handle.write(f"{os.getpid()}\n")
        handle.flush()
        self._handle = handle

    def release(self) -> None:
        if self._handle is None:
            return
        import fcntl

        try:
            fcntl.flock(self._handle.fileno(), fcntl.LOCK_UN)
        finally:
            self._handle.close()
            self._handle = None

    def __enter__(self) -> "BackendInstanceLock":
        self.acquire()
        return self

    def __exit__(self, *_args: object) -> None:
        self.release()


def reserve_loopback_socket() -> tuple[socket.socket, int]:
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(("127.0.0.1", 0))
    listener.listen(socket.SOMAXCONN)
    return listener, int(listener.getsockname()[1])


def parent_is_alive(parent_pid: int | None) -> bool:
    if parent_pid is None or parent_pid <= 1:
        return True
    try:
        os.kill(parent_pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def _parent_pid_from_environment() -> int | None:
    value = os.getenv("LATTICESCRIBE_PARENT_PID")
    if not value:
        return None
    try:
        return int(value)
    except ValueError as exc:
        raise RuntimeError("LATTICESCRIBE_PARENT_PID must be an integer.") from exc


def _configure_logging(log_file: Path) -> None:
    log_file.parent.mkdir(parents=True, exist_ok=True)
    formatter = logging.Formatter(
        "%(asctime)s %(levelname)s %(name)s: %(message)s",
        datefmt="%Y-%m-%dT%H:%M:%S%z",
    )
    handler = RotatingFileHandler(
        log_file,
        maxBytes=2 * 1024 * 1024,
        backupCount=3,
        encoding="utf-8",
    )
    handler.setFormatter(formatter)
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    root.handlers.clear()
    root.addHandler(handler)


def _emit_event(event: str, **payload: Any) -> None:
    print(json.dumps({"event": event, **payload}, separators=(",", ":")), flush=True)


def _public_error_summary(error: Exception) -> str:
    """Return a concise startup error that never discloses local file paths."""
    message = str(error)
    if message in _SAFE_STARTUP_ERRORS:
        return message
    if isinstance(error, TimeoutError):
        return "The local service timed out during startup."
    return "The local service could not start. Open Logs for details."


async def _watch_parent(server: uvicorn.Server, parent_pid: int | None) -> None:
    if parent_pid is None:
        return
    while not server.should_exit:
        await asyncio.sleep(1.0)
        if not parent_is_alive(parent_pid):
            LOGGER.warning("Native parent process exited; stopping backend")
            server.should_exit = True
            return


async def _serve(
    listener: socket.socket,
    port: int,
    *,
    startup_timeout: float,
    parent_pid: int | None,
    shutdown_requested: threading.Event,
) -> None:
    # Import only after runtime paths and the port-specific CORS origin are set.
    if shutdown_requested.is_set():
        return
    from app.main import app

    if shutdown_requested.is_set():
        return

    config = uvicorn.Config(
        app,
        host="127.0.0.1",
        port=port,
        loop="asyncio",
        http="h11",
        log_config=None,
        access_log=False,
        server_header=False,
        timeout_graceful_shutdown=8,
    )
    server = DesktopUvicornServer(config)
    server_task = asyncio.create_task(server.serve(sockets=[listener]))
    deadline = asyncio.get_running_loop().time() + startup_timeout

    while not server.started:
        if shutdown_requested.is_set():
            server.should_exit = True
        if server_task.done():
            await server_task
            if shutdown_requested.is_set():
                return
            raise RuntimeError("The local service stopped during startup.")
        if asyncio.get_running_loop().time() >= deadline:
            server.should_exit = True
            await server_task
            raise TimeoutError(
                f"The local service did not start within {startup_timeout:.0f} seconds."
            )
        await asyncio.sleep(0.05)

    if shutdown_requested.is_set():
        server.should_exit = True
        await server_task
        return

    _emit_event("ready", host="127.0.0.1", port=port)
    LOGGER.info("Backend ready on loopback port %s", port)
    parent_task = asyncio.create_task(_watch_parent(server, parent_pid))
    try:
        await server_task
    finally:
        parent_task.cancel()
        await asyncio.gather(parent_task, return_exceptions=True)


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Launch the LatticeScribe desktop backend")
    parser.add_argument(
        "--startup-timeout",
        type=float,
        default=DEFAULT_STARTUP_TIMEOUT,
        help="Maximum seconds to wait for Uvicorn startup.",
    )
    return parser


def run(argv: list[str] | None = None) -> int:
    args = _build_parser().parse_args(argv)
    listener: socket.socket | None = None
    shutdown_requested = threading.Event()
    original_sigterm_handler = signal.getsignal(signal.SIGTERM)

    def request_shutdown(_signum: int, _frame: object) -> None:
        shutdown_requested.set()

    signal.signal(signal.SIGTERM, request_shutdown)
    try:
        paths = RuntimePaths.from_environment()
        _configure_logging(paths.log_file)
        paths.prepare()
        paths.apply_environment()
        removed = clean_stale_work_directories(paths.work)
        if removed:
            LOGGER.info("Removed %d stale work directories", len(removed))
        if shutdown_requested.is_set():
            LOGGER.info("Shutdown requested during backend startup")
            return 0

        parent_pid = _parent_pid_from_environment()
        listener, port = reserve_loopback_socket()
        os.environ["TRANSCRIPTION_CORS_ORIGINS"] = f"http://127.0.0.1:{port}"
        instance_lock = BackendInstanceLock(paths.app_support / "backend.lock")
        with instance_lock:
            asyncio.run(
                _serve(
                    listener,
                    port,
                    startup_timeout=max(1.0, args.startup_timeout),
                    parent_pid=parent_pid,
                    shutdown_requested=shutdown_requested,
                )
            )
        return 0
    except KeyboardInterrupt:
        return 0
    except Exception as exc:
        LOGGER.exception("Desktop backend startup failed")
        _emit_event("error", summary=_public_error_summary(exc))
        return 1
    finally:
        if listener is not None:
            listener.close()
        signal.signal(signal.SIGTERM, original_sigterm_handler)


if __name__ == "__main__":
    raise SystemExit(run())
