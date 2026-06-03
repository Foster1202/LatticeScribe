import {
  Captions,
  Clapperboard,
  Download,
  FileAudio,
  FileText,
  Layers,
} from "lucide-react";
import { mediaPreviewUrl, subtitleDownloadUrl } from "../lib/api";
import { useEffect, useState } from "react";
import type { TranscriptionSegment, TranscriptionTask } from "../types/api";

interface ResultsPanelProps {
  task: TranscriptionTask;
  mediaFile: File | null;
  mediaUrl: string | null;
  onReset: () => void;
}

function formatTimestamp(seconds: number): string {
  const totalMilliseconds = Math.max(0, Math.round(seconds * 1000));
  const hours = Math.floor(totalMilliseconds / 3_600_000);
  const minutes = Math.floor((totalMilliseconds % 3_600_000) / 60_000);
  const wholeSeconds = Math.floor((totalMilliseconds % 60_000) / 1000);
  const milliseconds = totalMilliseconds % 1000;

  return [
    String(hours).padStart(2, "0"),
    String(minutes).padStart(2, "0"),
    String(wholeSeconds).padStart(2, "0"),
  ].join(":") + `,${String(milliseconds).padStart(3, "0")}`;
}

function timestampRange(segment: TranscriptionSegment): string {
  return `${formatTimestamp(segment.start)} --> ${formatTimestamp(segment.end)}`;
}

function mediaKind(file: File | null): "audio" | "video" | "unknown" {
  if (!file) {
    return "unknown";
  }
  if (file.type.startsWith("audio/")) {
    return "audio";
  }
  if (file.type.startsWith("video/")) {
    return "video";
  }

  const extension = file.name.split(".").pop()?.toLowerCase();
  if (extension && ["mp3", "wav", "m4a", "aac", "flac", "ogg"].includes(extension)) {
    return "audio";
  }
  if (extension && ["mp4", "mov", "mkv", "webm", "avi"].includes(extension)) {
    return "video";
  }
  return "unknown";
}

export function ResultsPanel({
  task,
  mediaFile,
  mediaUrl,
  onReset,
}: ResultsPanelProps) {
  const result = task.result;
  const segments = result?.segments ?? [];
  const kind = mediaKind(mediaFile);
  const [useExtractedAudioPreview, setUseExtractedAudioPreview] = useState(false);

  useEffect(() => {
    setUseExtractedAudioPreview(false);
  }, [mediaUrl, task.task_id]);

  const fallbackAudioUrl = mediaPreviewUrl(task.task_id);
  const showExtractedAudioPreview =
    useExtractedAudioPreview || !mediaUrl || !mediaFile;

  return (
    <section className="rounded-lg border border-white/70 bg-white/84 p-5 shadow-soft shadow-stone-200/60 backdrop-blur-xl">
      <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
        <div className="flex min-w-0 items-start gap-3">
          <div className="grid h-11 w-11 shrink-0 place-items-center rounded-lg bg-emerald-50 text-emerald-700">
            <Captions className="h-5 w-5" aria-hidden="true" />
          </div>
          <div className="min-w-0">
            <h2 className="text-xl font-semibold text-[#172033]">Transcription Complete</h2>
            <p className="mt-1 text-sm text-stone-500">
              {result?.segment_count ?? 0} segments generated on {result?.device ?? "local"}.
            </p>
          </div>
        </div>

        <div className="flex flex-wrap gap-2">
          <a
            href={subtitleDownloadUrl(task.task_id, "srt")}
            className="inline-flex h-11 items-center gap-2 rounded-lg bg-[#172033] px-4 text-sm font-semibold text-white shadow-sm transition hover:bg-[#22304c]"
          >
            <Download className="h-4 w-4" aria-hidden="true" />
            Download SRT
          </a>
          <a
            href={subtitleDownloadUrl(task.task_id, "vtt")}
            className="inline-flex h-11 items-center gap-2 rounded-lg border border-teal-200 bg-teal-50 px-4 text-sm font-semibold text-teal-800 transition hover:border-teal-300 hover:bg-teal-100"
          >
            <Download className="h-4 w-4" aria-hidden="true" />
            Download VTT
          </a>
          <button
            type="button"
            onClick={onReset}
            className="inline-flex h-11 items-center gap-2 rounded-lg border border-stone-200 bg-white px-4 text-sm font-semibold text-stone-700 transition hover:border-stone-300 hover:bg-stone-50"
          >
            <FileText className="h-4 w-4" aria-hidden="true" />
            New Task
          </button>
        </div>
      </div>

      <div className="mt-5 grid gap-3 sm:grid-cols-3">
        <div className="rounded-lg border border-stone-200 bg-stone-50 p-3">
          <p className="text-xs font-medium uppercase text-stone-500">Model</p>
          <p className="mt-1 text-sm font-semibold text-stone-800">
            {result?.model_label || result?.model_size || "-"}
          </p>
          {result?.model_source ? (
            <p className="mt-1 truncate text-xs text-stone-500">
              {result.model_source}
            </p>
          ) : null}
        </div>
        <div className="rounded-lg border border-stone-200 bg-stone-50 p-3">
          <p className="text-xs font-medium uppercase text-stone-500">Backend</p>
          <p className="mt-1 text-sm font-semibold text-stone-800">
            {result?.backend || "-"}
          </p>
        </div>
        <div className="rounded-lg border border-stone-200 bg-stone-50 p-3">
          <p className="text-xs font-medium uppercase text-stone-500">Quantization</p>
          <p className="mt-1 text-sm font-semibold text-stone-800">
            {result?.quantization || "-"}
          </p>
        </div>
      </div>

      <div className="mt-5 rounded-lg border border-stone-200 bg-[#fbfbfd] p-4">
        <div className="mb-3 flex items-center gap-2 text-sm font-semibold text-stone-700">
          {kind === "audio" ? (
            <FileAudio className="h-4 w-4 text-teal-700" aria-hidden="true" />
          ) : (
            <Clapperboard className="h-4 w-4 text-teal-700" aria-hidden="true" />
          )}
          <span>Media Preview</span>
        </div>

        {showExtractedAudioPreview ? (
          <div className="overflow-hidden rounded-lg border border-stone-200 bg-white">
            <div className="border-b border-stone-200 bg-amber-50 px-3 py-2">
              <p className="text-xs font-medium text-amber-800">
                Original preview is not supported by this browser. Playing extracted
                transcription audio instead.
              </p>
            </div>
            <audio
              className="w-full p-3"
              src={fallbackAudioUrl}
              controls
              preload="metadata"
            >
              <track kind="captions" />
            </audio>
            <div className="border-t border-stone-200 px-3 py-2">
              <p className="truncate text-xs font-medium text-stone-600">
                {mediaFile?.name || `${task.task_id}-preview.wav`}
              </p>
            </div>
          </div>
        ) : mediaUrl && mediaFile ? (
          <div className="overflow-hidden rounded-lg border border-stone-200 bg-white">
            {kind === "audio" ? (
              <audio
                className="w-full p-3"
                src={mediaUrl}
                controls
                preload="metadata"
                onError={() => setUseExtractedAudioPreview(true)}
              >
                <track kind="captions" />
              </audio>
            ) : (
              <video
                className="max-h-[420px] w-full bg-black"
                src={mediaUrl}
                controls
                preload="metadata"
                onError={() => setUseExtractedAudioPreview(true)}
                onLoadedMetadata={(event) => {
                  const video = event.currentTarget;
                  if (video.videoWidth === 0 && video.videoHeight === 0) {
                    setUseExtractedAudioPreview(true);
                  }
                }}
              >
                <track kind="captions" />
              </video>
            )}
            <div className="border-t border-stone-200 px-3 py-2">
              <p className="truncate text-xs font-medium text-stone-600">
                {mediaFile.name}
              </p>
            </div>
          </div>
        ) : (
          <p className="rounded-lg border border-stone-200 bg-white p-3 text-sm text-stone-500">
            Media preview is unavailable for this task.
          </p>
        )}
      </div>

      <div className="mt-5 rounded-lg border border-stone-200 bg-[#fbfbfd] p-4">
        <div className="mb-3 flex items-center gap-2 text-sm font-semibold text-stone-700">
          <Layers className="h-4 w-4 text-indigo-600" aria-hidden="true" />
          <span>Transcript Preview</span>
        </div>
        {segments.length > 0 ? (
          <div className="max-h-72 overflow-auto rounded-lg border border-stone-200 bg-white">
            {segments.map((segment, index) => (
              <div
                key={`${segment.start}-${segment.end}-${index}`}
                className="grid gap-2 border-b border-stone-100 p-3 last:border-b-0 sm:grid-cols-[190px_1fr]"
              >
                <span className="font-mono text-xs font-semibold text-teal-700">
                  {timestampRange(segment)}
                </span>
                <p className="whitespace-pre-wrap text-sm leading-6 text-stone-700">
                  {segment.text || "[No speech]"}
                </p>
              </div>
            ))}
          </div>
        ) : (
          <p className="rounded-lg border border-stone-200 bg-white p-3 text-sm text-stone-500">
            No transcript text was returned for this task.
          </p>
        )}
      </div>
    </section>
  );
}
