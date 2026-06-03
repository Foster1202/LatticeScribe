import { FileAudio, FileVideo, UploadCloud, X } from "lucide-react";
import { useRef, useState } from "react";

interface FileDropzoneProps {
  file: File | null;
  disabled: boolean;
  onFileSelected: (file: File) => void;
  onClear: () => void;
}

function formatFileSize(bytes: number): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  const units = ["KB", "MB", "GB"];
  let size = bytes / 1024;
  let unitIndex = 0;
  while (size >= 1024 && unitIndex < units.length - 1) {
    size /= 1024;
    unitIndex += 1;
  }
  return `${size.toFixed(size >= 10 ? 1 : 2)} ${units[unitIndex]}`;
}

function mediaIcon(file: File) {
  if (file.type.startsWith("video/")) {
    return FileVideo;
  }
  return FileAudio;
}

export function FileDropzone({
  file,
  disabled,
  onFileSelected,
  onClear,
}: FileDropzoneProps) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [isDragging, setIsDragging] = useState(false);
  const Icon = file ? mediaIcon(file) : UploadCloud;

  function handleFiles(files: FileList | null) {
    const selected = files?.[0];
    if (selected) {
      onFileSelected(selected);
    }
  }

  return (
    <section className="rounded-lg border border-white/70 bg-white/78 p-4 shadow-soft shadow-stone-200/60 backdrop-blur-xl sm:p-5">
      <div
        role="button"
        tabIndex={0}
        onClick={() => inputRef.current?.click()}
        onKeyDown={(event) => {
          if (event.key === "Enter" || event.key === " ") {
            inputRef.current?.click();
          }
        }}
        onDragOver={(event) => {
          event.preventDefault();
          if (!disabled) {
            setIsDragging(true);
          }
        }}
        onDragLeave={() => setIsDragging(false)}
        onDrop={(event) => {
          event.preventDefault();
          setIsDragging(false);
          if (!disabled) {
            handleFiles(event.dataTransfer.files);
          }
        }}
        className={`relative grid min-h-[320px] cursor-pointer place-items-center rounded-lg border-2 border-dashed p-6 text-center transition ${
          isDragging
            ? "border-teal-500 bg-teal-50"
            : "border-stone-200 bg-stone-50/75 hover:border-teal-300 hover:bg-teal-50/60"
        } ${disabled ? "cursor-not-allowed opacity-65" : ""}`}
      >
        <input
          ref={inputRef}
          type="file"
          accept="audio/*,video/*"
          className="sr-only"
          disabled={disabled}
          onChange={(event) => handleFiles(event.target.files)}
        />

        <div className="flex max-w-xl flex-col items-center">
          <div className="grid h-20 w-20 place-items-center rounded-lg bg-white text-teal-700 shadow-sm ring-1 ring-stone-200">
            <Icon className="h-9 w-9" aria-hidden="true" />
          </div>

          {file ? (
            <div className="mt-5 w-full">
              <div className="mx-auto flex max-w-lg items-center justify-between gap-3 rounded-lg border border-stone-200 bg-white p-3 text-left shadow-sm">
                <div className="min-w-0">
                  <p className="truncate text-sm font-semibold text-[#172033]">
                    {file.name}
                  </p>
                  <p className="mt-1 text-xs text-stone-500">
                    {formatFileSize(file.size)} {file.type ? `- ${file.type}` : ""}
                  </p>
                </div>
                <button
                  type="button"
                  className="grid h-9 w-9 shrink-0 place-items-center rounded-lg border border-stone-200 text-stone-500 transition hover:border-rose-300 hover:text-rose-700"
                  onClick={(event) => {
                    event.stopPropagation();
                    onClear();
                  }}
                  title="Remove selected file"
                  aria-label="Remove selected file"
                >
                  <X className="h-4 w-4" aria-hidden="true" />
                </button>
              </div>
              <p className="mt-4 text-sm font-medium text-stone-600">
                Ready for local transcription
              </p>
            </div>
          ) : (
            <div className="mt-5">
              <p className="text-lg font-semibold text-[#172033]">
                Drop audio or video here
              </p>
              <p className="mt-2 text-sm text-stone-500">
                MP3, WAV, M4A, MP4, MOV, MKV, and other FFmpeg-readable media
              </p>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}
