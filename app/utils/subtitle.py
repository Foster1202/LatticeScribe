from __future__ import annotations

import html
import math
import textwrap
from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from typing import Any, Literal


TimestampFormat = Literal["srt", "vtt"]


@dataclass(frozen=True)
class SubtitleSegment:
    start: float
    end: float
    text: str


def segments_to_srt(
    segments: Iterable[Any],
    *,
    max_line_chars: int = 42,
    max_lines: int = 2,
) -> str:
    """Convert Whisper-style transcription segments into an SRT document."""
    blocks: list[str] = []
    for index, segment in enumerate(_normalize_segments(segments), start=1):
        text = _wrap_text(segment.text, max_line_chars=max_line_chars, max_lines=max_lines)
        blocks.append(
            "\n".join(
                [
                    str(index),
                    f"{_format_timestamp(segment.start, 'srt')} --> {_format_timestamp(segment.end, 'srt')}",
                    text,
                ]
            )
        )
    return "\n\n".join(blocks) + ("\n" if blocks else "")


def segments_to_vtt(
    segments: Iterable[Any],
    *,
    max_line_chars: int = 42,
    max_lines: int = 2,
) -> str:
    """Convert Whisper-style transcription segments into a WebVTT document."""
    blocks = ["WEBVTT"]
    for segment in _normalize_segments(segments):
        text = html.escape(
            _wrap_text(segment.text, max_line_chars=max_line_chars, max_lines=max_lines),
            quote=False,
        )
        blocks.append(
            "\n".join(
                [
                    f"{_format_timestamp(segment.start, 'vtt')} --> {_format_timestamp(segment.end, 'vtt')}",
                    text,
                ]
            )
        )
    return "\n\n".join(blocks) + "\n"


def _normalize_segments(segments: Iterable[Any]) -> list[SubtitleSegment]:
    normalized: list[SubtitleSegment] = []
    for raw in segments:
        start = _get_segment_value(raw, "start")
        end = _get_segment_value(raw, "end")
        text = _get_segment_value(raw, "text")

        if start is None or end is None:
            raise ValueError("Subtitle segment must include start and end timestamps")

        normalized.append(
            SubtitleSegment(
                start=max(0.0, float(start)),
                end=max(float(start), float(end)),
                text=str(text or "").strip(),
            )
        )
    return normalized


def _get_segment_value(segment: Any, key: str) -> Any:
    if isinstance(segment, Mapping):
        return segment.get(key)
    return getattr(segment, key, None)


def _format_timestamp(seconds: float, output_format: TimestampFormat) -> str:
    if seconds < 0 or math.isnan(seconds) or math.isinf(seconds):
        seconds = 0.0

    total_milliseconds = int(round(seconds * 1000))
    milliseconds = total_milliseconds % 1000
    total_seconds = total_milliseconds // 1000
    secs = total_seconds % 60
    total_minutes = total_seconds // 60
    minutes = total_minutes % 60
    hours = total_minutes // 60
    separator = "," if output_format == "srt" else "."
    return f"{hours:02}:{minutes:02}:{secs:02}{separator}{milliseconds:03}"


def _wrap_text(text: str, *, max_line_chars: int, max_lines: int) -> str:
    cleaned = " ".join(text.split())
    if not cleaned:
        return ""

    wrapped = textwrap.wrap(
        cleaned,
        width=max_line_chars,
        break_long_words=False,
        break_on_hyphens=False,
    )
    if max_lines > 0 and len(wrapped) > max_lines:
        head = wrapped[: max_lines - 1]
        tail = " ".join(wrapped[max_lines - 1 :])
        wrapped = [*head, tail]

    return "\n".join(wrapped)
