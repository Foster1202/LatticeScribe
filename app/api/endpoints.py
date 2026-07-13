from __future__ import annotations

import json
import logging
import os
import re
import tempfile
from pathlib import Path
from threading import Lock
from typing import Any, Literal
import unicodedata

from fastapi import (
    APIRouter,
    BackgroundTasks,
    File,
    Form,
    HTTPException,
    Query,
    Response,
    UploadFile,
    status,
)
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from app.core.engine import (
    DEFAULT_MODEL_SIZE,
    SUPPORTED_QUANTIZATIONS,
    Quantization,
    WhisperEngine,
    WhisperEngineError,
    detect_hardware,
)
from app.core.models import (
    ModelRegistryError,
    delete_imported_model,
    import_model_reference,
    list_model_records,
    registry_path,
    resolve_model_reference,
)
from app.core.tasks import TaskStatus, create_task, fail_task, get_task, update_task
from app.utils.ffmpeg import FFmpegError, extract_audio_to_wav
from app.utils.subtitle import segments_to_srt, segments_to_vtt


router = APIRouter(prefix="/api", tags=["api"])
LOGGER = logging.getLogger(__name__)

_CHUNK_SIZE = 1024 * 1024
_PROCESSING_LOCK = Lock()
_MAX_SUBTITLE_STEM_LENGTH = 120
_UNSAFE_FILENAME_CHARACTERS = frozenset('<>:"/\\|?*')
_WORK_DIR = Path(
    os.getenv(
        "TRANSCRIPTION_WORK_DIR",
        str(Path(tempfile.gettempdir()) / "latticescribe_api"),
    )
).expanduser()

CHINESE_INITIAL_PROMPTS = {
    "zh-tw": "这是一篇繁體中文的內容，使用台灣習慣用語、標點符號與字體。",
    "zh-cn": "这是一篇简体中文的内容，使用中国大陆习惯用语、标点符号与字体。",
}


class ModelImportRequest(BaseModel):
    model_reference: str = Field(
        min_length=1,
        description="Local model path or backend model identifier/repo id.",
    )
    source: Literal["local_path", "api"] = Field(
        default="local_path",
        description="Use local_path for manually imported files, api for backend IDs.",
    )
    name: str | None = Field(
        default=None,
        description="Optional saved selector name. Defaults to a slug from the reference.",
    )
    description: str | None = None


@router.get("/hardware")
async def hardware() -> dict[str, Any]:
    """Return the detected hardware profile and selected transcription route."""
    return detect_hardware().to_dict()


@router.get("/models")
async def models() -> dict[str, Any]:
    """Return built-in and imported model selectors."""
    try:
        model_records = list_model_records()
    except ModelRegistryError as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc

    return {
        "models": model_records,
        "registry_path": str(registry_path()),
    }


@router.post("/models/import", status_code=status.HTTP_201_CREATED)
async def import_model(payload: ModelImportRequest) -> dict[str, Any]:
    """Register a local model path or external backend model id."""
    try:
        model = import_model_reference(
            model_reference=payload.model_reference,
            source=payload.source,
            name=payload.name,
            description=payload.description,
        )
    except ModelRegistryError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    return model


@router.delete("/models/{model_name}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_model(model_name: str) -> Response:
    """Remove an imported model selector."""
    try:
        deleted = delete_imported_model(model_name)
    except ModelRegistryError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc
    if not deleted:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Unknown imported model: {model_name}",
        )
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/transcribe", status_code=status.HTTP_202_ACCEPTED)
async def transcribe(
    background_tasks: BackgroundTasks,
    file: UploadFile = File(...),
    model_size: str = Form(DEFAULT_MODEL_SIZE),
    language: str = Form("auto"),
    quantization: str | None = Form(None),
    initial_prompt: str | None = Form(None),
) -> dict[str, str]:
    """Persist an upload and enqueue local transcription in a background task."""
    normalized_model_size = model_size.strip() or DEFAULT_MODEL_SIZE
    normalized_language = (language or "auto").strip() or "auto"
    normalized_quantization = _normalize_quantization(quantization)
    normalized_initial_prompt = _normalize_initial_prompt(
        initial_prompt,
        normalized_language,
    )
    try:
        model_selection = resolve_model_reference(normalized_model_size)
    except ModelRegistryError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(exc),
        ) from exc
    resolved_model = str(model_selection["resolved_model"])

    task = create_task(
        metadata={
            "original_filename": file.filename,
            "content_type": file.content_type,
            "model_size": normalized_model_size,
            "resolved_model": resolved_model,
            "model_selection": model_selection,
            "language": normalized_language,
            "quantization": normalized_quantization,
            "initial_prompt": normalized_initial_prompt,
        }
    )
    task_id = task["task_id"]
    task_dir = _WORK_DIR / task_id
    input_path = _upload_path(task_dir, file.filename)

    try:
        await _save_upload_file(file, input_path)
    except HTTPException as exc:
        fail_task(task_id, str(exc.detail))
        raise
    except OSError as exc:
        fail_task(task_id, f"Unable to save upload: {exc}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to save uploaded file.",
        ) from exc
    finally:
        await file.close()

    update_task(
        task_id,
        metadata={
            "work_dir": str(task_dir),
            "input_path": str(input_path),
        },
    )
    background_tasks.add_task(
        process_transcription_task,
        task_id,
        normalized_model_size,
        resolved_model,
        model_selection,
        normalized_language,
        normalized_quantization,
        normalized_initial_prompt,
    )

    return {
        "task_id": task_id,
        "status": TaskStatus.PENDING.value,
        "status_url": f"/api/tasks/{task_id}",
    }


@router.get("/tasks/{task_id}")
async def task_status(task_id: str) -> dict[str, Any]:
    """Return current task status, progress, errors, and completed results."""
    task = get_task(task_id)
    if task is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Unknown task id: {task_id}",
        )
    return task


@router.get("/download/{task_id}")
async def download_subtitle(
    task_id: str,
    output_format: str = Query("srt", alias="format"),
) -> FileResponse:
    """Generate and return a completed task's SRT or WebVTT subtitle file."""
    normalized_format = output_format.lower().strip()
    if normalized_format not in {"srt", "vtt"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Unsupported subtitle format. Use 'srt' or 'vtt'.",
        )

    task = get_task(task_id, include_internal=True)
    if task is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Unknown task id: {task_id}",
        )
    if task["status"] == TaskStatus.FAILED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=task.get("error") or "Task failed.",
        )
    if task["status"] != TaskStatus.COMPLETED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Task is not complete. Current status: {task['status']}.",
        )

    segments = _load_segments(task)
    subtitle_path = _write_subtitle_file(task_id, task, normalized_format, segments)
    media_type = "application/x-subrip" if normalized_format == "srt" else "text/vtt"
    return FileResponse(
        path=subtitle_path,
        media_type=media_type,
        filename=_subtitle_download_filename(task, normalized_format),
    )


@router.get("/media/{task_id}")
async def media_preview(
    task_id: str,
    kind: Literal["audio"] = Query("audio"),
) -> FileResponse:
    """Return a browser-playable media preview artifact for a completed task."""
    task = get_task(task_id, include_internal=True)
    if task is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Unknown task id: {task_id}",
        )
    if task["status"] == TaskStatus.FAILED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=task.get("error") or "Task failed.",
        )
    if task["status"] != TaskStatus.COMPLETED.value:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Task is not complete. Current status: {task['status']}.",
        )

    metadata = task.get("metadata") or {}
    audio_path = metadata.get("audio_path")
    if kind == "audio" and audio_path:
        path = Path(audio_path)
        if path.is_file():
            return FileResponse(
                path=path,
                media_type="audio/wav",
                filename=f"{task_id}-preview.wav",
            )

    raise HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail="Preview media is unavailable for this task.",
    )


def process_transcription_task(
    task_id: str,
    model_size: str,
    resolved_model: str,
    model_selection: dict[str, Any],
    language: str,
    quantization: Quantization | None,
    initial_prompt: str | None,
) -> None:
    """Background worker for the upload -> WAV -> Whisper -> segments workflow."""
    task = get_task(task_id, include_internal=True)
    if task is None:
        return

    engine: WhisperEngine | None = None

    try:
        metadata = task.get("metadata") or {}
        input_path = Path(metadata["input_path"])
        task_dir = Path(metadata["work_dir"])
        audio_path = task_dir / "audio.wav"
        segments_path = task_dir / "segments.json"

        update_task(
            task_id,
            status=TaskStatus.PROCESSING,
            progress=5,
            message="Waiting for transcription worker.",
        )
        with _PROCESSING_LOCK:
            update_task(
                task_id,
                status=TaskStatus.PROCESSING,
                progress=15,
                message="Extracting audio.",
            )
            extract_audio_to_wav(input_path, audio_path)
            update_task(
                task_id,
                progress=35,
                message="Loading model and transcribing audio.",
                metadata={"audio_path": str(audio_path)},
            )
            engine = WhisperEngine(model_size=resolved_model, quantization=quantization)
            segments = engine.transcribe(
                audio_path,
                model_size=resolved_model,
                language=language,
                initial_prompt=initial_prompt,
            )
            update_task(
                task_id,
                progress=85,
                message="Saving transcription results.",
            )
            _write_segments_file(segments_path, segments)

            result = {
                "model_size": model_size,
                "model_label": model_selection.get("label") or model_size,
                "model_source": model_selection.get("source") or "direct",
                "model_reference": model_selection.get("model_reference") or model_size,
                "resolved_model": resolved_model,
                "language": language,
                "quantization": quantization or engine.quantization,
                "initial_prompt": initial_prompt,
                "backend": engine.backend,
                "device": engine.device,
                "segment_count": len(segments),
                "segments": segments,
                "available_formats": ["srt", "vtt"],
            }
            update_task(
                task_id,
                status=TaskStatus.COMPLETED,
                progress=100,
                message="Task completed.",
                result=result,
                metadata={"segments_path": str(segments_path)},
            )
    except (FFmpegError, WhisperEngineError, ValueError, OSError) as exc:
        LOGGER.exception("Transcription task %s failed", task_id)
        fail_task(task_id, str(exc))
    except Exception as exc:  # Defensive guard so background failures are visible.
        LOGGER.exception("Transcription task %s failed unexpectedly", task_id)
        fail_task(task_id, f"Unexpected transcription failure: {exc}")
    finally:
        if engine is not None:
            try:
                engine.unload_model()
            except WhisperEngineError:
                pass


def _normalize_quantization(quantization: str | None) -> Quantization | None:
    if quantization is None:
        return None
    cleaned = quantization.strip()
    if not cleaned:
        return None
    if cleaned not in SUPPORTED_QUANTIZATIONS:
        choices = ", ".join(sorted(SUPPORTED_QUANTIZATIONS))
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Unsupported quantization '{cleaned}'. Use: {choices}.",
        )
    return cleaned  # type: ignore[return-value]


def _normalize_initial_prompt(
    initial_prompt: str | None,
    language: str,
) -> str | None:
    cleaned = (initial_prompt or "").strip()
    if cleaned:
        return cleaned
    return CHINESE_INITIAL_PROMPTS.get(language.lower())


async def _save_upload_file(upload: UploadFile, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    bytes_written = 0
    with destination.open("wb") as buffer:
        while True:
            chunk = await upload.read(_CHUNK_SIZE)
            if not chunk:
                break
            bytes_written += len(chunk)
            buffer.write(chunk)

    if bytes_written == 0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file is empty.",
        )


def _upload_path(task_dir: Path, filename: str | None) -> Path:
    suffix = Path(filename or "").suffix.lower()
    if not suffix or len(suffix) > 16:
        suffix = ".media"
    return task_dir / f"input{suffix}"


def _subtitle_download_filename(task: dict[str, Any], output_format: str) -> str:
    """Build a safe Save Panel/browser filename from the uploaded media name."""
    original = (task.get("metadata") or {}).get("original_filename")
    raw_name = original if isinstance(original, str) else ""
    # Treat both POSIX and Windows separators as untrusted path components.
    leaf_name = raw_name.replace("\\", "/").rsplit("/", 1)[-1]
    stem = unicodedata.normalize("NFKC", Path(leaf_name).stem)
    sanitized = "".join(
        " "
        if character in _UNSAFE_FILENAME_CHARACTERS
        or unicodedata.category(character).startswith("C")
        else character
        for character in stem
    )
    sanitized = re.sub(r"\s+", " ", sanitized).strip(" .")
    sanitized = sanitized[:_MAX_SUBTITLE_STEM_LENGTH].rstrip(" .")
    if not sanitized:
        sanitized = "LatticeScribe-Subtitles"
    return f"{sanitized}.{output_format}"


def _write_segments_file(path: Path, segments: list[dict[str, float | str]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps({"segments": segments}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def _load_segments(task: dict[str, Any]) -> list[dict[str, Any]]:
    result = task.get("result") or {}
    segments = result.get("segments")
    if isinstance(segments, list):
        return segments

    segments_path = (task.get("metadata") or {}).get("segments_path")
    if segments_path:
        try:
            payload = json.loads(Path(segments_path).read_text(encoding="utf-8"))
        except OSError as exc:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Unable to read saved transcription results: {exc}",
            ) from exc
        saved_segments = payload.get("segments")
        if isinstance(saved_segments, list):
            return saved_segments

    raise HTTPException(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        detail="Completed task is missing transcription segments.",
    )


def _write_subtitle_file(
    task_id: str,
    task: dict[str, Any],
    output_format: str,
    segments: list[dict[str, Any]],
) -> Path:
    metadata = task.get("metadata") or {}
    task_dir = Path(metadata.get("work_dir") or (_WORK_DIR / task_id))
    task_dir.mkdir(parents=True, exist_ok=True)

    subtitle_path = task_dir / f"transcript.{output_format}"
    if output_format == "srt":
        content = segments_to_srt(segments)
    else:
        content = segments_to_vtt(segments)
    subtitle_path.write_text(content, encoding="utf-8")

    artifact_paths = dict(metadata.get("artifact_paths") or {})
    artifact_paths[output_format] = str(subtitle_path)
    update_task(task_id, metadata={"artifact_paths": artifact_paths})
    return subtitle_path
