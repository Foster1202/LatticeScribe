from __future__ import annotations

import copy
from datetime import datetime, timezone
from enum import Enum
from threading import Lock
from typing import Any
from uuid import uuid4


class TaskStatus(str, Enum):
    PENDING = "PENDING"
    PROCESSING = "PROCESSING"
    COMPLETED = "COMPLETED"
    FAILED = "FAILED"


_TASKS: dict[str, dict[str, Any]] = {}
_TASKS_LOCK = Lock()


def create_task(*, metadata: dict[str, Any] | None = None) -> dict[str, Any]:
    """Create an in-memory transcription task and return an API-safe snapshot."""
    now = _utc_now()
    task_id = uuid4().hex
    task = {
        "task_id": task_id,
        "status": TaskStatus.PENDING.value,
        "progress": 0,
        "message": "Task queued.",
        "result": None,
        "error": None,
        "created_at": now,
        "updated_at": now,
        "metadata": metadata or {},
    }
    with _TASKS_LOCK:
        _TASKS[task_id] = task
    return _snapshot(task, include_internal=False)


def get_task(
    task_id: str,
    *,
    include_internal: bool = False,
) -> dict[str, Any] | None:
    """Return a task snapshot, or None when the task id is unknown."""
    with _TASKS_LOCK:
        task = _TASKS.get(task_id)
        if task is None:
            return None
        return _snapshot(task, include_internal=include_internal)


def update_task(
    task_id: str,
    *,
    status: TaskStatus | str | None = None,
    progress: int | None = None,
    message: str | None = None,
    result: dict[str, Any] | None = None,
    error: str | None = None,
    metadata: dict[str, Any] | None = None,
) -> dict[str, Any] | None:
    """Patch an existing task and return an API-safe snapshot."""
    with _TASKS_LOCK:
        task = _TASKS.get(task_id)
        if task is None:
            return None

        if status is not None:
            task["status"] = _status_value(status)
        if progress is not None:
            task["progress"] = max(0, min(100, int(progress)))
        if message is not None:
            task["message"] = message
        if result is not None:
            task["result"] = result
        if error is not None:
            task["error"] = error
        if metadata is not None:
            task.setdefault("metadata", {}).update(metadata)

        task["updated_at"] = _utc_now()
        return _snapshot(task, include_internal=False)


def fail_task(task_id: str, error: str) -> dict[str, Any] | None:
    """Mark a task as failed without discarding its last progress value."""
    return update_task(
        task_id,
        status=TaskStatus.FAILED,
        message="Task failed.",
        error=error,
    )


def _snapshot(task: dict[str, Any], *, include_internal: bool) -> dict[str, Any]:
    snapshot = copy.deepcopy(task)
    if not include_internal:
        snapshot.pop("metadata", None)
    return snapshot


def _status_value(status: TaskStatus | str) -> str:
    if isinstance(status, TaskStatus):
        return status.value
    return str(status)


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()
