from __future__ import annotations

import gc
import importlib
import importlib.util
import logging
import platform
import shutil
import subprocess
from collections.abc import Iterable, Mapping
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Literal


BackendName = Literal["mlx-whisper", "faster-whisper"]
DeviceName = Literal["mlx", "cuda", "cpu"]
Quantization = Literal["int8", "float16"]

SUPPORTED_QUANTIZATIONS: frozenset[str] = frozenset({"int8", "float16"})
DEFAULT_MODEL_SIZE = "base"
LOGGER = logging.getLogger(__name__)

MLX_MODEL_REPOS: dict[str, str] = {
    "tiny": "mlx-community/whisper-tiny-mlx",
    "tiny.en": "mlx-community/whisper-tiny.en-mlx",
    "base": "mlx-community/whisper-base-mlx",
    "base.en": "mlx-community/whisper-base.en-mlx",
    "small": "mlx-community/whisper-small-mlx",
    "small.en": "mlx-community/whisper-small.en-mlx",
    "medium": "mlx-community/whisper-medium-mlx",
    "medium.en": "mlx-community/whisper-medium.en-mlx",
    "large": "mlx-community/whisper-large-v3-mlx",
    "large-v2": "mlx-community/whisper-large-v2-mlx",
    "large-v3": "mlx-community/whisper-large-v3-mlx",
    "large-v3-turbo": "mlx-community/whisper-large-v3-turbo",
    "turbo": "mlx-community/whisper-large-v3-turbo",
}


class WhisperEngineError(RuntimeError):
    """Base error raised by the unified Whisper engine wrapper."""


class EngineDependencyError(WhisperEngineError):
    """Raised when the routed backend is unavailable or cannot be imported."""


class ModelLoadError(WhisperEngineError):
    """Raised when model loading fails."""


@dataclass(frozen=True)
class HardwareProfile:
    system: str
    machine: str
    processor: str
    is_apple_silicon: bool
    mlx_available: bool
    faster_whisper_available: bool
    cuda_available: bool
    cuda_device_count: int
    selected_backend: BackendName | None
    selected_device: DeviceName | None
    routing_reason: str

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass(frozen=True)
class TranscriptionSegment:
    start: float
    end: float
    text: str

    def to_dict(self) -> dict[str, float | str]:
        return {"start": self.start, "end": self.end, "text": self.text}


class WhisperEngine:
    """Route transcription to MLX on Apple Silicon or faster-whisper elsewhere."""

    def __init__(
        self,
        *,
        model_size: str = DEFAULT_MODEL_SIZE,
        quantization: Quantization | None = None,
        beam_size: int = 5,
        cpu_threads: int = 0,
        download_root: str | Path | None = None,
        local_files_only: bool = False,
    ) -> None:
        self.hardware = detect_hardware()
        if self.hardware.selected_backend is None or self.hardware.selected_device is None:
            raise EngineDependencyError(self.hardware.routing_reason)

        self.backend: BackendName = self.hardware.selected_backend
        self.device: DeviceName = self.hardware.selected_device
        self.model_size = model_size
        self.quantization = self._resolve_quantization(quantization)
        self.beam_size = beam_size
        self.cpu_threads = cpu_threads
        self.download_root = Path(download_root).expanduser() if download_root else None
        self.local_files_only = local_files_only

        self._model: Any | None = None
        self._loaded_model_size: str | None = None
        self._loaded_model_id: str | None = None
        self._loaded_quantization: Quantization | None = None
        self._mlx_module: Any | None = None
        self._mlx_transcribe_module: Any | None = None
        self._mlx_core_module: Any | None = None

    @property
    def is_loaded(self) -> bool:
        return self._model is not None

    def hardware_info(self) -> dict[str, Any]:
        """Return detected hardware and selected backend details for API use."""
        return self.hardware.to_dict()

    def load_model(
        self,
        model_size: str | None = None,
        quantization: Quantization | None = None,
    ) -> None:
        """Load the requested model into RAM/VRAM if it is not already loaded."""
        requested_model_size = model_size or self.model_size
        requested_quantization = self._validate_quantization(
            quantization or self.quantization
        )
        model_id = self._resolve_model_identifier(requested_model_size)

        if (
            self.is_loaded
            and self._loaded_model_size == requested_model_size
            and self._loaded_quantization == requested_quantization
        ):
            return

        self.unload_model()

        try:
            if self.backend == "mlx-whisper":
                self._load_mlx_model(model_id, requested_quantization)
            else:
                self._load_faster_whisper_model(model_id, requested_quantization)
        except WhisperEngineError:
            raise
        except Exception as exc:
            raise ModelLoadError(
                f"Failed to load {self.backend} model '{requested_model_size}' "
                f"with quantization '{requested_quantization}': {exc}"
            ) from exc

        self.model_size = requested_model_size
        self.quantization = requested_quantization
        self._loaded_model_size = requested_model_size
        self._loaded_model_id = model_id
        self._loaded_quantization = requested_quantization

    def unload_model(self) -> None:
        """Release loaded model references and ask the backend to clear caches."""
        if self.backend == "faster-whisper" and self._model is not None:
            _unload_faster_whisper_model(self._model)

        if self._mlx_transcribe_module is not None:
            holder = getattr(self._mlx_transcribe_module, "ModelHolder", None)
            if holder is not None:
                holder.model = None
                holder.model_path = None

        self._model = None
        self._loaded_model_size = None
        self._loaded_model_id = None
        self._loaded_quantization = None
        gc.collect()

        if self._mlx_core_module is not None:
            clear_cache = getattr(self._mlx_core_module, "clear_cache", None)
            if callable(clear_cache):
                clear_cache()
            metal = getattr(self._mlx_core_module, "metal", None)
            metal_clear_cache = getattr(metal, "clear_cache", None)
            if callable(metal_clear_cache):
                metal_clear_cache()

    def transcribe(
        self,
        audio_path: str | Path,
        model_size: str | None = None,
        language: str | None = "auto",
        initial_prompt: str | None = None,
    ) -> list[dict[str, float | str]]:
        """Transcribe an audio file and return normalized timestamped segments."""
        source = Path(audio_path).expanduser()
        if not source.is_file():
            raise WhisperEngineError(f"Audio file does not exist: {source}")

        requested_model_size = model_size or self.model_size
        if not self.is_loaded or self._loaded_model_size != requested_model_size:
            self.load_model(requested_model_size)

        language_arg = _normalize_language(language)

        try:
            if self.backend == "mlx-whisper":
                raw_segments = self._transcribe_with_mlx(
                    source,
                    language_arg,
                    initial_prompt,
                )
            else:
                raw_segments = self._transcribe_with_faster_whisper(
                    source,
                    language_arg,
                    initial_prompt,
                )
        except WhisperEngineError:
            raise
        except Exception as exc:
            raise WhisperEngineError(f"Transcription failed for {source}: {exc}") from exc

        return [segment.to_dict() for segment in _normalize_segments(raw_segments)]

    def _resolve_quantization(self, quantization: Quantization | None) -> Quantization:
        if quantization is not None:
            return self._validate_quantization(quantization)
        if self.backend == "faster-whisper" and self.device == "cpu":
            return "int8"
        return "float16"

    def _validate_quantization(self, quantization: str) -> Quantization:
        if quantization not in SUPPORTED_QUANTIZATIONS:
            choices = ", ".join(sorted(SUPPORTED_QUANTIZATIONS))
            raise ValueError(f"Unsupported quantization '{quantization}'. Use: {choices}.")
        return quantization  # type: ignore[return-value]

    def _resolve_model_identifier(self, model_size: str) -> str:
        if self.backend != "mlx-whisper":
            return model_size
        model_path = Path(model_size).expanduser()
        if model_path.exists() or "/" in model_size:
            return str(model_path) if model_path.exists() else model_size
        return MLX_MODEL_REPOS.get(model_size, model_size)

    def _load_mlx_model(self, model_id: str, quantization: Quantization) -> None:
        mlx_module = _import_required(
            "mlx_whisper",
            "Install mlx-whisper on Apple Silicon with `pip install mlx-whisper`.",
        )
        transcribe_module = _import_required(
            "mlx_whisper.transcribe",
            "Install mlx-whisper on Apple Silicon with `pip install mlx-whisper`.",
        )
        load_models_module = _import_required(
            "mlx_whisper.load_models",
            "Install mlx-whisper on Apple Silicon with `pip install mlx-whisper`.",
        )
        mlx_core = _import_required(
            "mlx.core",
            "Install MLX on Apple Silicon with `pip install mlx`.",
        )

        # mlx-whisper honors quantized checkpoint metadata when the selected
        # model repo/path contains it; otherwise dtype controls fp16/fp32 load.
        dtype = mlx_core.float16 if quantization in {"float16", "int8"} else mlx_core.float32
        model = load_models_module.load_model(model_id, dtype=dtype)

        holder = getattr(transcribe_module, "ModelHolder", None)
        if holder is not None:
            holder.model = model
            holder.model_path = model_id

        self._mlx_module = mlx_module
        self._mlx_transcribe_module = transcribe_module
        self._mlx_core_module = mlx_core
        self._model = model

    def _load_faster_whisper_model(
        self,
        model_id: str,
        quantization: Quantization,
    ) -> None:
        faster_whisper = _import_required(
            "faster_whisper",
            "Install faster-whisper with `pip install faster-whisper`.",
        )
        whisper_model = getattr(faster_whisper, "WhisperModel", None)
        if whisper_model is None:
            raise EngineDependencyError(
                "The faster_whisper package does not expose WhisperModel."
            )

        self._model = whisper_model(
            model_id,
            device=self.device,
            compute_type=quantization,
            cpu_threads=self.cpu_threads,
            download_root=str(self.download_root) if self.download_root else None,
            local_files_only=self.local_files_only,
        )

    def _transcribe_with_mlx(
        self,
        source: Path,
        language: str | None,
        initial_prompt: str | None,
    ) -> Iterable[Any]:
        if self._mlx_module is None or self._loaded_model_id is None:
            raise ModelLoadError("mlx-whisper model is not loaded.")
        result = self._mlx_module.transcribe(
            str(source),
            path_or_hf_repo=self._loaded_model_id,
            language=language,
            initial_prompt=initial_prompt,
            fp16=self.quantization in {"float16", "int8"},
            verbose=None,
        )
        if not isinstance(result, Mapping):
            raise WhisperEngineError("mlx-whisper returned an unexpected result shape.")
        return result.get("segments", [])

    def _transcribe_with_faster_whisper(
        self,
        source: Path,
        language: str | None,
        initial_prompt: str | None,
    ) -> Iterable[Any]:
        if self._model is None:
            raise ModelLoadError("faster-whisper model is not loaded.")
        segments, _info = self._model.transcribe(
            str(source),
            language=language,
            initial_prompt=initial_prompt,
            beam_size=self.beam_size,
        )
        return list(segments)


def detect_hardware() -> HardwareProfile:
    """Detect host OS, optional backend packages, and preferred route."""
    system = platform.system()
    machine = platform.machine()
    processor = platform.processor()
    normalized_machine = machine.lower()
    is_apple_silicon = system == "Darwin" and normalized_machine in {
        "arm64",
        "aarch64",
    }

    mlx_available = _module_available("mlx_whisper")
    faster_whisper_available = _module_available("faster_whisper")
    cuda_device_count = _detect_cuda_device_count()
    cuda_available = cuda_device_count > 0

    selected_backend: BackendName | None = None
    selected_device: DeviceName | None = None

    if is_apple_silicon and mlx_available:
        selected_backend = "mlx-whisper"
        selected_device = "mlx"
        routing_reason = "Apple Silicon macOS detected; routing to mlx-whisper."
    elif faster_whisper_available:
        selected_backend = "faster-whisper"
        selected_device = "cuda" if cuda_available else "cpu"
        if cuda_available:
            routing_reason = (
                "CUDA-capable device detected; routing to faster-whisper on CUDA."
            )
        else:
            routing_reason = "Routing to faster-whisper CPU fallback."
    elif is_apple_silicon:
        routing_reason = (
            "Apple Silicon macOS detected, but mlx-whisper is not installed. "
            "Install it with `pip install mlx-whisper`."
        )
    else:
        routing_reason = (
            "faster-whisper is not installed. Install it with "
            "`pip install faster-whisper` for Linux, Windows, or CPU fallback."
        )

    return HardwareProfile(
        system=system,
        machine=machine,
        processor=processor,
        is_apple_silicon=is_apple_silicon,
        mlx_available=mlx_available,
        faster_whisper_available=faster_whisper_available,
        cuda_available=cuda_available,
        cuda_device_count=cuda_device_count,
        selected_backend=selected_backend,
        selected_device=selected_device,
        routing_reason=routing_reason,
    )


def _detect_cuda_device_count() -> int:
    if _module_available("ctranslate2"):
        try:
            ctranslate2 = importlib.import_module("ctranslate2")
            return int(ctranslate2.get_cuda_device_count())
        except Exception:
            pass

    nvidia_smi = shutil.which("nvidia-smi")
    if not nvidia_smi:
        return 0

    try:
        completed = subprocess.run(
            [nvidia_smi, "-L"],
            check=False,
            capture_output=True,
            text=True,
            timeout=2,
        )
    except (OSError, subprocess.TimeoutExpired):
        return 0

    if completed.returncode != 0:
        return 0
    return sum(1 for line in completed.stdout.splitlines() if line.strip())


def _module_available(module_name: str) -> bool:
    try:
        return importlib.util.find_spec(module_name) is not None
    except (ImportError, ValueError):
        return False


def _import_required(module_name: str, install_hint: str) -> Any:
    try:
        return importlib.import_module(module_name)
    except ImportError as exc:
        LOGGER.exception("Unable to import transcription runtime module %s", module_name)
        raise EngineDependencyError(f"Unable to import {module_name}. {install_hint}") from exc


def _unload_faster_whisper_model(model: Any) -> None:
    for candidate in (model, getattr(model, "model", None)):
        unload_model = getattr(candidate, "unload_model", None)
        if callable(unload_model):
            try:
                unload_model()
            except Exception:
                pass
            return


def _normalize_language(language: str | None) -> str | None:
    if language is None:
        return None
    cleaned = language.strip()
    if not cleaned or cleaned.lower() == "auto":
        return None
    if cleaned.lower() in {"zh-cn", "zh-tw"}:
        return "zh"
    return cleaned


def _normalize_segments(segments: Iterable[Any]) -> list[TranscriptionSegment]:
    normalized: list[TranscriptionSegment] = []
    for raw in segments:
        start = _get_segment_value(raw, "start")
        end = _get_segment_value(raw, "end")
        text = _get_segment_value(raw, "text")
        if start is None or end is None:
            raise WhisperEngineError(
                "Transcription segment must include start and end timestamps."
            )

        start_seconds = max(0.0, float(start))
        end_seconds = max(start_seconds, float(end))
        normalized.append(
            TranscriptionSegment(
                start=start_seconds,
                end=end_seconds,
                text=str(text or "").strip(),
            )
        )
    return normalized


def _get_segment_value(segment: Any, key: str) -> Any:
    if isinstance(segment, Mapping):
        return segment.get(key)
    return getattr(segment, key, None)
