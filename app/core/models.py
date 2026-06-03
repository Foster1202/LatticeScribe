from __future__ import annotations

import json
import os
import re
import sys
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
from threading import Lock
from typing import Any, Literal


ModelSource = Literal["builtin", "local_path", "api", "direct"]

BUILTIN_MODELS = ("tiny", "base", "small", "medium", "large-v3")
_APP_DATA_DIRNAME = "latticescribe"
_APP_DATA_DISPLAY_NAME = "LatticeScribe"


def _default_registry_path() -> Path:
    """Return a stable default outside the system temp directory."""
    # Saved selectors can contain machine-local paths, so prefer per-user app data
    # over a project file while still surviving backend restarts and temp cleanup.
    if sys.platform == "darwin":
        return (
            Path.home()
            / "Library"
            / "Application Support"
            / _APP_DATA_DISPLAY_NAME
            / "models.json"
        )

    if os.name == "nt":
        appdata = os.getenv("APPDATA")
        if appdata:
            return Path(appdata) / _APP_DATA_DISPLAY_NAME / "models.json"

    xdg_data_home = os.getenv("XDG_DATA_HOME")
    if xdg_data_home:
        return Path(xdg_data_home).expanduser() / _APP_DATA_DIRNAME / "models.json"

    return Path.home() / ".local" / "share" / _APP_DATA_DIRNAME / "models.json"


def _configured_registry_path() -> Path:
    override = os.getenv("TRANSCRIPTION_MODEL_REGISTRY_PATH")
    if override is not None:
        return Path(override).expanduser()
    return _default_registry_path()


_REGISTRY_LOCK = Lock()
_REGISTRY_PATH = _configured_registry_path()


class ModelRegistryError(ValueError):
    """Raised when a model registry operation is invalid."""


@dataclass(frozen=True)
class ModelRecord:
    name: str
    label: str
    source: ModelSource
    model_reference: str
    resolved_model: str
    description: str | None
    builtin: bool
    created_at: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


def registry_path() -> Path:
    return _REGISTRY_PATH


def list_model_records() -> list[dict[str, Any]]:
    """Return built-in and imported model records."""
    return [record.to_dict() for record in [*_builtin_records(), *_read_registry()]]


def import_model_reference(
    *,
    model_reference: str,
    source: Literal["local_path", "api"],
    name: str | None = None,
    description: str | None = None,
) -> dict[str, Any]:
    """Register a local model path or external backend model identifier."""
    cleaned_reference = model_reference.strip()
    if not cleaned_reference:
        raise ModelRegistryError("Model reference is required.")

    if source == "local_path":
        resolved_reference = _resolve_local_model_path(cleaned_reference)
        default_name_source = Path(resolved_reference).name
    elif source == "api":
        resolved_reference = cleaned_reference
        default_name_source = cleaned_reference.rsplit("/", maxsplit=1)[-1]
    else:
        raise ModelRegistryError("Unsupported model source.")

    label = (name or default_name_source).strip()
    model_name = _slugify(label)
    if not model_name:
        raise ModelRegistryError("Model name must contain letters or numbers.")
    if model_name in BUILTIN_MODELS:
        raise ModelRegistryError(f"'{model_name}' is a built-in model name.")

    record = ModelRecord(
        name=model_name,
        label=label,
        source=source,
        model_reference=cleaned_reference,
        resolved_model=resolved_reference,
        description=(description or "").strip() or None,
        builtin=False,
        created_at=_utc_now(),
    )

    with _REGISTRY_LOCK:
        records = [item for item in _read_registry_unlocked() if item.name != model_name]
        records.append(record)
        _write_registry_unlocked(records)

    return record.to_dict()


def delete_imported_model(name: str) -> bool:
    """Remove an imported model record by registry name."""
    model_name = _slugify(name)
    if model_name in BUILTIN_MODELS:
        raise ModelRegistryError("Built-in models cannot be deleted.")

    with _REGISTRY_LOCK:
        records = _read_registry_unlocked()
        remaining = [record for record in records if record.name != model_name]
        if len(remaining) == len(records):
            return False
        _write_registry_unlocked(remaining)
        return True


def resolve_model_reference(model_name_or_reference: str) -> dict[str, Any]:
    """Resolve a built-in/imported model name or pass through a direct reference."""
    cleaned = model_name_or_reference.strip()
    if not cleaned:
        cleaned = "base"

    for record in _builtin_records():
        if cleaned == record.name:
            return record.to_dict()

    requested_name = _slugify(cleaned)
    for record in _read_registry():
        if cleaned == record.name or requested_name == record.name:
            return record.to_dict()

    return ModelRecord(
        name=cleaned,
        label=cleaned,
        source="direct",
        model_reference=cleaned,
        resolved_model=cleaned,
        description="Direct model reference supplied with the transcription request.",
        builtin=False,
    ).to_dict()


def _builtin_records() -> list[ModelRecord]:
    return [
        ModelRecord(
            name=model_name,
            label=_label_for_builtin(model_name),
            source="builtin",
            model_reference=model_name,
            resolved_model=model_name,
            description="Built-in Whisper model selector.",
            builtin=True,
        )
        for model_name in BUILTIN_MODELS
    ]


def _read_registry() -> list[ModelRecord]:
    with _REGISTRY_LOCK:
        return _read_registry_unlocked()


def _read_registry_unlocked() -> list[ModelRecord]:
    if not _REGISTRY_PATH.exists():
        return []

    try:
        payload = json.loads(_REGISTRY_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ModelRegistryError(f"Unable to read model registry: {exc}") from exc

    records = payload.get("models", [])
    if not isinstance(records, list):
        raise ModelRegistryError("Model registry is malformed.")

    parsed: list[ModelRecord] = []
    for raw in records:
        if not isinstance(raw, dict):
            continue
        try:
            parsed.append(
                ModelRecord(
                    name=str(raw["name"]),
                    label=str(raw.get("label") or raw["name"]),
                    source=raw.get("source", "api"),
                    model_reference=str(raw["model_reference"]),
                    resolved_model=str(raw["resolved_model"]),
                    description=raw.get("description"),
                    builtin=False,
                    created_at=raw.get("created_at"),
                )
            )
        except (KeyError, TypeError, ValueError):
            continue
    return parsed


def _write_registry_unlocked(records: list[ModelRecord]) -> None:
    _REGISTRY_PATH.parent.mkdir(parents=True, exist_ok=True)
    payload = {"models": [record.to_dict() for record in records]}
    _REGISTRY_PATH.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def _resolve_local_model_path(model_reference: str) -> str:
    path = Path(model_reference).expanduser()
    if not path.is_absolute():
        path = Path.cwd() / path
    resolved = path.resolve()
    if not resolved.exists():
        raise ModelRegistryError(f"Local model path does not exist: {resolved}")
    return str(resolved)


def _slugify(value: str) -> str:
    lowered = value.strip().lower()
    slug = re.sub(r"[^a-z0-9._-]+", "-", lowered)
    return slug.strip("-._")


def _label_for_builtin(model_name: str) -> str:
    return model_name.replace("-", " ").replace(".", " ").title()


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()
